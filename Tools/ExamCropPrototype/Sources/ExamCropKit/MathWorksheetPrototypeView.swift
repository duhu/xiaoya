import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// An isolated worksheet session. Only print preferences survive closing the view.
public struct MathWorksheetPrototypeView: View {
    public typealias LibraryLoader = @Sendable () async throws -> MathWorksheetSource
    private let loadLibrary: LibraryLoader?

    public init(loadLibrary: LibraryLoader? = nil) {
        self.loadLibrary = loadLibrary
    }

    public var body: some View {
        WorksheetBrowser(loadLibrary: loadLibrary)
    }

    static func pageHTML(hasLibrary: Bool = false) throws -> String {
        func read(_ file: String) throws -> String {
            guard let url = Bundle.module.url(forResource: file, withExtension: nil, subdirectory: "MathWorksheet") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try String(contentsOf: url, encoding: .utf8)
        }

        // The navigation delegate cannot block subresource requests (images, CSS, fetch).
        let head = """
        <head>
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'">
        """
        var html = try read("index.html")
        if hasLibrary {
            html = html.replacingOccurrences(of: "<main id=\"picker\">", with: "<main id=\"picker\" data-library>")
        }
        guard let range = html.range(of: "<head>") else { throw CocoaError(.fileReadCorruptFile) }
        html.replaceSubrange(range, with: head)
        for (token, file) in [("STYLE", "style.css"), ("PAPER", "paper.js"), ("APP", "app.js")] {
            guard let range = html.range(of: "/*WORKSHEET_\(token)*/") else { throw CocoaError(.fileReadCorruptFile) }
            html.replaceSubrange(range, with: try read(file))
        }
        return html
    }
}

private final class WorksheetWebView: WKWebView {
    var worksheetEnabled = true
    var previewVisible = false

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.removeAllItems()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard worksheetEnabled else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if previewVisible, !isHiddenOrHasHiddenAncestor, event.charactersIgnoringModifiers?.lowercased() == "z",
           flags == .command || flags == [.command, .shift] {
            callAsyncJavaScript(
                "window.worksheet.historyStep(redo)", arguments: ["redo": flags.contains(.shift)], in: nil, in: .page
            )
            return true
        }
        if flags == .command,
           event.charactersIgnoringModifiers?.lowercased() == "p",
           !isHiddenOrHasHiddenAncestor {
            if !event.isARepeat { printView(nil) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func printView(_ sender: Any?) {
        guard worksheetEnabled else { return }
        callAsyncJavaScript("window.worksheet.print()", in: nil, in: .page)
    }
}

private struct WorksheetBrowser: NSViewRepresentable {
    let loadLibrary: MathWorksheetPrototypeView.LibraryLoader?
    func makeCoordinator() -> Coordinator { Coordinator(loadLibrary: loadLibrary) }

    func makeNSView(context: Context) -> WorksheetWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(context.coordinator, name: "worksheet")
        let web = WorksheetWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        context.coordinator.web = web
        do {
            web.loadHTMLString(try MathWorksheetPrototypeView.pageHTML(hasLibrary: loadLibrary != nil), baseURL: nil)
        } catch {
            web.loadHTMLString("<p>组卷页面资源缺失，请重新安装小芽数学。</p>", baseURL: nil)
        }
        return web
    }

    func updateNSView(_ web: WorksheetWebView, context: Context) {
        // The desktop can minimize this view without dismantling it.
        web.worksheetEnabled = context.environment.isEnabled
        if !web.worksheetEnabled { context.coordinator.cancelJob() }
    }

    static func dismantleNSView(_ web: WorksheetWebView, coordinator: Coordinator) {
        coordinator.web = nil
        coordinator.cancelJob()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "worksheet")
        web.navigationDelegate = nil
        web.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let preferencesKey = "XiaoyaMath.worksheet.printPreferences.v1"
        private let loadLibrary: MathWorksheetPrototypeView.LibraryLoader?
        weak var web: WorksheetWebView?
        private var ready = false
        private var job: Task<Void, Never>?
        private var loadingLibrary = false
        private var resolveFigures: (@Sendable ([String]) async throws -> String)?
        private weak var panel: NSSavePanel?
        private var printResult: CheckedContinuation<Bool, Never>?

        init(loadLibrary: MathWorksheetPrototypeView.LibraryLoader?) {
            self.loadLibrary = loadLibrary
        }

        func cancelJob() {
            job?.cancel()
            panel?.cancel(nil)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            let initial = !ready && action.navigationType == .other &&
                action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == "about:blank"
            decisionHandler(initial ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard web === webView, !ready else { return }
            ready = true
            if let json = UserDefaults.standard.string(forKey: preferencesKey) {
                webView.callAsyncJavaScript(
                    "window.worksheet.preferences(JSON.parse(json))",
                    arguments: ["json": json], in: nil, in: .page
                )
            }
            if loadLibrary != nil {
                webView.callAsyncJavaScript("window.worksheet.openLibrary()", in: nil, in: .page)
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard ready, message.frameInfo.isMainFrame, let web, message.webView === web,
                  let request = message.body as? [String: String], let action = request["action"] else { return }
            if action == "preview" {
                web.previewVisible = request["visible"] == "true"
                return
            }
            if action == "prefs" {
                if let json = request["json"], json.utf8.count <= 8192,
                   (try? JSONSerialization.jsonObject(with: Data(json.utf8))) is [String: Any] {
                    UserDefaults.standard.set(json, forKey: preferencesKey)
                }
                return
            }
            if action == "cancelLibrary" {
                if loadingLibrary { job?.cancel() }
                return
            }
            guard job == nil else { return }
            loadingLibrary = action == "library" || action == "figures"
            job = Task { [weak self, weak web] in
                guard let self, let web else { return }
                defer {
                    self.job = nil
                    self.loadingLibrary = false
                }
                let result: String
                do {
                    try Task.checkCancellation()
                    guard web.worksheetEnabled else { throw CancellationError() }
                    result = try await self.perform(action, request: request, web: web)
                } catch is CancellationError {
                    result = ""
                } catch {
                    result = error.localizedDescription
                }
                guard self.web === web else { return }
                web.callAsyncJavaScript(
                    "window.worksheet.finish(message)",
                    arguments: ["message": Task.isCancelled ? "" : result], in: nil, in: .page
                )
            }
        }

        private func perform(_ action: String, request: [String: String], web: WKWebView) async throws -> String {
            guard let window = web.window else { throw CancellationError() }
            if action == "library", let loadLibrary {
                resolveFigures = nil
                let source = try await loadLibrary()
                try Task.checkCancellation()
                guard web.window === window, self.web === web else { throw CancellationError() }
                _ = try await web.callAsyncJavaScript(
                    "window.worksheet.load(JSON.parse(json))", arguments: ["json": source.json], contentWorld: .page
                )
                resolveFigures = source.resolveFigures
                return ""
            }
            if action == "figures" {
                guard let resolveFigures, let raw = request["ids"], raw.utf8.count <= 2_000_000,
                      let ids = try? JSONDecoder().decode([String].self, from: Data(raw.utf8)),
                      (1...20_000).contains(ids.count) else {
                    return "题图暂时不可用，请刷新题库重试。"
                }
                let json = try await resolveFigures(ids)
                try Task.checkCancellation()
                guard web.window === window, self.web === web else { throw CancellationError() }
                _ = try await web.callAsyncJavaScript(
                    "window.worksheet.receiveFigures(JSON.parse(json))", arguments: ["json": json], contentWorld: .page
                )
                return ""
            }
            if action == "choose" {
                let open = NSOpenPanel()
                open.title = "选择小学错题本文件夹"
                open.message = "仅读取数学错题用于本次组卷，原文件保持不变。"
                open.prompt = "载入错题"
                open.canChooseFiles = false
                open.canChooseDirectories = true
                open.allowsMultipleSelection = false
                open.canCreateDirectories = false
                open.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
                let folder = try await chooseURL(open, window: window)
                let json = try await Self.loadFolder(folder)
                try Task.checkCancellation()
                guard web.window === window else { throw CancellationError() }
                _ = try await web.callAsyncJavaScript(
                    "window.worksheet.load(JSON.parse(json))", arguments: ["json": json], contentWorld: .page
                )
                resolveFigures = nil
                return "已载入所选文件夹中的数学错题"
            }

            guard ["html", "link", "pdf", "print"].contains(action), let html = request["html"], !html.isEmpty else {
                return "缺少试卷内容，请重新生成预览。"
            }
            let name = (request["name"] ?? "").components(separatedBy: CharacterSet(charactersIn: "/:\n\r"))
                .joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = name.isEmpty ? "数学错题练习" : name
            let isHTML = action == "html" || action == "link"
            let data = isHTML ? Data(html.utf8) : try await MathWorksheetPDF.render(html: html)
            try Task.checkCancellation()
            guard web.window === window else { throw CancellationError() }
            if action == "print" {
                return await printPDF(data, title: title, window: window)
            }

            let save = NSSavePanel()
            save.allowedContentTypes = [isHTML ? .html : .pdf]
            save.nameFieldStringValue = title + (isHTML ? ".html" : ".pdf")
            if action == "link" {
                save.prompt = "保存并复制链接"
                save.message = "链接仅在本机有效。移动或删除文件后，原链接会失效。"
            }
            save.canCreateDirectories = true
            let url = try await chooseURL(save, window: window)
            try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                try data.write(to: url, options: .atomic)
            }.value
            if action == "link" {
                try Task.checkCancellation()
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                return pasteboard.setString(url.absoluteString, forType: .string)
                    ? "已复制本机链接，可粘贴到浏览器地址栏打印。"
                    : "已保存试卷，但无法复制链接。"
            }
            return "已保存「\(url.lastPathComponent)」"
        }

        private nonisolated static func loadFolder(_ folder: URL) async throws -> String {
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            return try MathWorksheetSource.load(folder: folder).json
        }

        private func chooseURL(_ panel: NSSavePanel, window: NSWindow) async throws -> URL {
            self.panel = panel
            defer { self.panel = nil }
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else {
                throw CancellationError()
            }
            try Task.checkCancellation()
            return url
        }

        private func printPDF(_ data: Data, title: String, window: NSWindow) async -> String {
            let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
            info.paperSize = NSSize(width: 210 * 72 / 25.4, height: 297 * 72 / 25.4)
            info.orientation = .portrait
            info.scalingFactor = 1
            info.leftMargin = 0
            info.rightMargin = 0
            info.topMargin = 0
            info.bottomMargin = 0
            info.isHorizontallyCentered = true
            info.isVerticallyCentered = true
            guard let document = PDFDocument(data: data), document.pageCount > 0,
                  let operation = document.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else {
                return "无法打开打印面板，请先保存 PDF。"
            }
            operation.jobTitle = title
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            let success = await withCheckedContinuation { continuation in
                printResult = continuation
                operation.runModal(for: window, delegate: self, didRun: #selector(printEnded), contextInfo: nil)
            }
            return success ? "已提交打印任务" : ""
        }

        @objc private func printEnded(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
            printResult?.resume(returning: success)
            printResult = nil
        }
    }
}
