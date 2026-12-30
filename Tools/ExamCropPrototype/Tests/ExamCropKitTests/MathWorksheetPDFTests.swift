import AppKit
import PDFKit
import Testing
@testable import ExamCropKit

@MainActor
@Suite(.serialized)
struct MathWorksheetPDFTests {
    private func worksheet(_ contents: String) -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
        <style>
        body { margin: 0; font: 20px "PingFang SC", sans-serif; }
        .page { position: relative; width: 210mm; height: 297mm; overflow: hidden; }
        .footer { position: absolute; bottom: 6mm; }
        </style></head><body><div id="pages">\(contents)</div></body></html>
        """
    }

    @Test func preservesA4BoxesAndChineseTextOnEachPage() async throws {
        _ = NSApplication.shared
        let labels = ["口算练习", "应用问题", "几何图形", "参考答案"]
        let pages = labels.map { label in
            """
            <div class="page"><div>\(label)</div>
            <img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=">
            <div class="footer">\(label)结束</div></div>
            """
        }.joined()
        let html = worksheet(pages + "<script>document.body.replaceChildren()</script>")
        let data = try await MathWorksheetPDF.render(html: html)
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == labels.count)
        for (index, label) in labels.enumerated() {
            let page = try #require(document.page(at: index))
            let box = page.bounds(for: .mediaBox)
            #expect(abs(box.width - 595.276) < 0.02)
            #expect(abs(box.height - 841.890) < 0.02)
            // PDFKit can map a shared glyph to the Kangxi radical (e.g. ⼝ vs 口).
            let text = try #require(page.string).precomposedStringWithCompatibilityMapping
            #expect(text.components(separatedBy: label).count == 3)
            try #require(text.contains("\(label)结束"))
            let first = page.characterBounds(at: 0)
            let last = page.characterBounds(at: (text as NSString).range(of: "结束").location)
            #expect(first.midY > box.height - 30 && first.midY < box.height)
            #expect(last.midY > 10 && last.midY < 50)
            for other in labels where other != label {
                #expect(!text.contains(other))
            }
        }
    }

    @Test func rejectsBrokenOrClippedSheets() async {
        _ = NSApplication.shared
        for content in [
            "",
            #"<div class="page" style="width:180mm">错误尺寸</div>"#,
            #"<div class="page"><img src="about:blank"></div>"#,
            #"<div class="page"><img src="data:image/png;base64,broken"></div>"#,
            #"<div class="page"><div class="q" style="height:295mm">答题区</div><div class="pfoot footer">页脚</div></div>"#,
            #"<div class="page"><div style="height:310mm">溢出</div></div>"#
        ] {
            await #expect(throws: ExamCropError.self) {
                _ = try await MathWorksheetPDF.render(html: worksheet(content))
            }
        }
    }

    @Test func respondsToCancellation() async {
        _ = NSApplication.shared
        let task = Task {
            try await MathWorksheetPDF.render(html: worksheet(#"<div class="page">取消打印</div>"#))
        }
        await Task.yield()
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }
}
