import CoreGraphics
import Foundation
import WebKit

/// Renders the already paginated, self-contained worksheet. WebKit captures one
/// CSS page at a time so system print margins cannot change the column breaks.
@MainActor
enum MathWorksheetPDF {
    static func render(html: String) async throws -> Data {
        try Task.checkCancellation()
        let job = try Job(viewport: CGSize(width: 794, height: 1123))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                job.start(html, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor in job.finish(error: CancellationError()) }
        }
    }

    @MainActor
    private final class Job: NSObject, WKNavigationDelegate {
        private let webView: WKWebView
        private let buffer = NSMutableData()
        private let pdf: CGContext
        private let a4: CGRect
        private var completion: CheckedContinuation<Data, Error>?
        private var timeout: Task<Void, Never>?
        private var rectangles: [CGRect] = []

        init(viewport: CGSize) throws {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            webView = WKWebView(frame: CGRect(origin: .zero, size: viewport), configuration: config)
            var box = CGRect(x: 0, y: 0, width: 210 * 72 / 25.4, height: 297 * 72 / 25.4)
            a4 = box
            guard let consumer = CGDataConsumer(data: buffer as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
                throw ExamCropError.exportFailed("A4 PDF（初始化失败）")
            }
            pdf = context
            super.init()
        }

        func start(_ html: String, continuation: CheckedContinuation<Data, Error>) {
            completion = continuation
            timeout = Task {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                finish(error: ExamCropError.exportFailed("A4 PDF（排版超时）"))
            }
            webView.navigationDelegate = self
            let policy = """
            <!doctype html><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; base-uri 'none'; form-action 'none'">
            """
            if webView.loadHTMLString(policy + html, baseURL: nil) == nil {
                finish(error: ExamCropError.exportFailed("试卷页面"))
            }
        }

        func finish(error: Error? = nil) {
            guard let completion else { return }
            self.completion = nil
            timeout?.cancel()
            timeout = nil
            webView.navigationDelegate = nil
            webView.stopLoading()
            pdf.closePDF()
            if let error {
                completion.resume(throwing: error)
            } else {
                completion.resume(returning: buffer as Data)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            let local = action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == "about:blank"
            decisionHandler(local ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            finish(error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            finish(error: error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            finish(error: ExamCropError.exportFailed("A4 PDF（排版进程已停止）"))
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Only this app-supplied measurement script runs, in an isolated world.
            let measure = """
            const pages = [...document.querySelectorAll('#pages > .page')];
            if (!pages.length) return '没有可打印的页面';
            for (const img of document.images) {
              img.loading = 'eager';
              if (!img.src.startsWith('data:image/')) return '题图未嵌入';
            }
            try { await Promise.all([...document.images].map(img => img.decode())); }
            catch { return '题图读取失败'; }
            await document.fonts.ready;
            const rects = [];
            for (const page of pages) {
              const r = page.getBoundingClientRect();
              if (Math.abs(r.width - 210*96/25.4) > 1 || Math.abs(r.height - 297*96/25.4) > 1)
                return '第 ' + (rects.length+1) + ' 页不是 A4 尺寸';
              const bottom = page.querySelector('.pfoot')?.getBoundingClientRect().top ?? r.bottom;
              const clipped = [...page.querySelectorAll('.hdr, .passage, .q, .ansblock')].some(block =>
                block.getBoundingClientRect().bottom > bottom || block.scrollWidth > block.clientWidth + 1);
              if (clipped || page.scrollWidth > page.clientWidth+1 || page.scrollHeight > page.clientHeight+1)
                return '第 ' + (rects.length+1) + ' 页内容溢出';
              rects.push([r.left + scrollX, r.top + scrollY, r.width, r.height]);
            }
            return rects;
            """
            webView.callAsyncJavaScript(measure, arguments: [:], in: nil, in: .defaultClient) { [weak self] result in
                guard let self, completion != nil else { return }
                do {
                    let value = try result.get()
                    guard let rows = value as? [[Double]], !rows.isEmpty, rows.allSatisfy({ $0.count == 4 }) else {
                        let reason = value as? String ?? "无法读取页面"
                        throw ExamCropError.exportFailed("A4 PDF（\(reason)）")
                    }
                    rectangles = rows.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
                    capture(0)
                } catch {
                    finish(error: error)
                }
            }
        }

        private func capture(_ index: Int) {
            guard index < rectangles.count else { return finish() }
            let config = WKPDFConfiguration()
            config.rect = rectangles[index]
            webView.createPDF(configuration: config) { [weak self] result in
                guard let self, completion != nil else { return }
                do {
                    let data = try result.get()
                    guard let provider = CGDataProvider(data: data as CFData),
                          let document = CGPDFDocument(provider), document.numberOfPages == 1,
                          let page = document.page(at: 1), !page.getBoxRect(.mediaBox).isEmpty else {
                        throw ExamCropError.exportFailed("A4 PDF 第 \(index + 1) 页")
                    }
                    pdf.beginPDFPage(nil)
                    pdf.concatenate(page.getDrawingTransform(.mediaBox, rect: a4, rotate: 0, preserveAspectRatio: true))
                    pdf.drawPDFPage(page)
                    pdf.endPDFPage()
                    capture(index + 1)
                } catch {
                    finish(error: error)
                }
            }
        }
    }
}
