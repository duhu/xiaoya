import AppKit
import PDFKit
import Testing
import WebKit
@testable import ExamCropKit

@MainActor
struct MathWorksheetInteractionTests {
    /// Capture native requests without presenting a panel or touching user preferences.
    private final class Bridge: NSObject, WKScriptMessageHandler {
        var messages: [String: [String: String]] = [:]

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: String], let action = body["action"] {
                messages[action] = body
            }
        }
    }

    private func fixture() throws -> String {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in ["db/mistakes", "db/exports"] {
            try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        for i in 1...2 {
            let question = """
            {"subject":"数学","question":"题目\(i)","answer":"解答\(i)","pageNo":\(i),"myAnswer":"PRIVATE"}
            """
            try Data(question.utf8).write(to: root.appending(path: "db/mistakes/\(i).json"))
        }
        let history = #"{"at":1700000000000,"ids":["2","1"]}"#
        try Data(history.utf8).write(to: root.appending(path: "db/exports/history.json"))
        return try MathWorksheetSource.load(folder: root).json
    }

    @Test func libraryIncludesUnlabelledQuestionsAndNeverFallsBackToExamples() async throws {
        _ = NSApplication.shared
        let bridge = Bridge()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(bridge, name: "worksheet")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 720, height: 520), configuration: config)
        defer { config.userContentController.removeScriptMessageHandler(forName: "worksheet") }
        web.loadHTMLString(try MathWorksheetPrototypeView.pageHTML(hasLibrary: true), baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while web.isLoading {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(25))
        }
        let data = Data("""
        {"childId":"test","mistakes":[
          {"id":"a","subject":"数学","grade":"三年级","term":"上册","question":"书本题"},
          {"id":"b","subject":"数学","question":"未标年级的手录题","missingFigure":true}
        ]}
        """.utf8)
        let library = try await MathWorksheetSource.loadLibrary(data: data) { _ in throw CancellationError() }
        let result = try await web.callAsyncJavaScript("""
            const $ = s => document.querySelector(s);
            const empty = () => !$('.card') && $('#generate').disabled && !$('#source').textContent.includes('演示题');
            const initial = empty();
            window.worksheet.openLibrary();
            $('#cancelLibrary').click();
            window.worksheet.finish('');
            const cancelled = empty() && !$('#picker').inert && $('#busy').hidden && !$('#choose').disabled;
            $('#library').click();
            window.worksheet.load(JSON.parse(json));
            window.worksheet.finish('');
            const all = $('#counter strong').textContent === '2' && $('#historyButton').hidden &&
              $('#list').textContent.includes('题图不完整') && !$('#library').hidden;
            $('#library').click();
            window.worksheet.finish('网络错误');
            const failed = empty() && $('#list').textContent.includes('网络错误') && !$('#picker').inert;
            $('#library').click();
            window.worksheet.load({name:'家庭题库',library:true,items:[],batches:[]});
            window.worksheet.finish('');
            const noItems = empty() && $('#list').textContent.includes('还没有数学错题');
            $('#demo').click();
            return initial && cancelled && all && failed && noItems && $('#source').textContent.includes('演示题');
            """, arguments: ["json": library.json], contentWorld: .page)
        #expect(result as? Bool == true)
        #expect(bridge.messages["library"] != nil)
        #expect(bridge.messages["cancelLibrary"] != nil)
    }

    @Test func selectsLocalQuestionsAndExportsThePreview() async throws {
        _ = NSApplication.shared
        let bridge = Bridge()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(bridge, name: "worksheet")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1060, height: 740), configuration: config)
        defer { config.userContentController.removeScriptMessageHandler(forName: "worksheet") }

        func wait(_ stage: String, until condition: () async throws -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while try await !condition() {
                try #require(ContinuousClock.now < deadline, "Timed out waiting for \(stage)")
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        func run(_ script: String, arguments: [String: String] = [:]) async throws -> Bool {
            let prelude = "const $ = s => document.querySelector(s);"
            return try await web.callAsyncJavaScript(prelude + script, arguments: arguments, contentWorld: .page) as? Bool == true
        }

        web.loadHTMLString(try MathWorksheetPrototypeView.pageHTML(), baseURL: nil)
        try await wait("demo") { try await run("return !!window.worksheet && !!$('#list input:checked')") }
        #expect(try await run("$('#choose').click(); return $('#source').textContent.includes('演示题')"))
        try await wait("folder request") { bridge.messages["choose"] != nil }
        #expect(try await run("""
            window.worksheet.load(JSON.parse(json));
            window.worksheet.finish('');
            $('#list input').click();
            return $('#all').indeterminate && $('#counter strong').textContent === '1';
            """, arguments: ["json": try fixture()]))
        _ = try await run("$('#historyButton').click(); $('[data-batch]').click(); $('#generate').click()")
        try await wait("preview") { try await run("return !!$('#pages .q') && !$('[data-output=pdf]').disabled") }
        #expect(try await run("""
            const stems = [...document.querySelectorAll('#pages .text')].map(q => q.textContent);
            const onlyQuestions = !$('#pages .ansblock');
            $('[data-option=showA]').click();
            return onlyQuestions && stems.join() === '题目2,题目1';
            """))
        try await wait("answer page") { try await run("return !!$('#pages .ansblock') && !$('[data-output=pdf]').disabled") }
        _ = try await run("$('[data-output=pdf]').click()")
        try await wait("PDF request") { bridge.messages["pdf"] != nil }
        let html = try #require(bridge.messages["pdf"]?["html"])
        let data = try await MathWorksheetPDF.render(html: html)
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 2)
        #expect(pdf.page(at: 1)?.string?.contains("解答2") == true)

        _ = try await run("window.worksheet.finish(''); window.worksheet.print()")
        try await wait("print request") { bridge.messages["print"] != nil }
        #expect(bridge.messages["print"]?["html"] == html)
        _ = try await run("window.worksheet.finish(''); $('[data-output=html]').click()")
        try await wait("HTML request") { bridge.messages["html"] != nil }
        let standalone = try #require(bridge.messages["html"]?["html"])
        #expect(!standalone.contains("PRIVATE"))
        #expect(!standalone.contains("<script"))
        web.loadHTMLString(standalone, baseURL: nil)
        try await wait("standalone worksheet") { try await run("return !window.worksheet && !!$('#pages .ansblock')") }
        #expect(try await run("return $('#pages .text').textContent === '题目2' && $('#pages .page').offsetWidth === 794"))
    }
}
