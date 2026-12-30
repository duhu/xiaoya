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
          {"id":"a","questionId":"q1","subject":"数学","grade":"三年级","term":"上册","question":"书本题"},
          {"id":"b","subject":"数学","question":"未标年级的手录题","missingFigure":true}
        ]}
        """.utf8)
        let page = Data("""
        {"questions":[
          {"id":"q1","subject":"数学","stem":"原题","masteryStatus":"reviewing"},
          {"id":"q2","subject":"数学","stem":"部分正确题","latestGradingStatus":"partial"},
          {"id":"q3","subject":"英语","stem":"Choose the correct answer.","masteryStatus":"mastered"},
          {"id":"q4","subject":"语文","stem":"阅读下面的短文。","figures":[{"cleanAssetPath":"assets/aa/\(String(repeating:"a",count:64)).png"}]}
        ]}
        """.utf8)
        let library = try await MathWorksheetSource.loadLibrary(data: data, workbenchPages: [page]) { _ in
            throw CancellationError()
        }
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
            const count = () => document.querySelectorAll('.card').length;
            const all = count()===5 && $('#counter strong').textContent === '0' && $('#generate').disabled && $('#historyButton').hidden &&
              $('#list').textContent.includes('题图不完整') && !$('#library').hidden;
            $('#origins [data-library="错题"]').click();
            const byDesk = count()===3 &&
                $('#list').textContent.includes('部分正确题') && $('#list').textContent.includes('书本题');
            $('#origins [data-library="家庭错题本"]').click();
            const byFamily = count()===2 &&
                !$('#list').textContent.includes('部分正确题') && $('#list').textContent.includes('手录题');
            $('#origins [data-library="作业台题库"]').click();
            const selectSubject = subject => {
              $('[data-menu=subject]').click();
              $('[data-filter=subject][data-value="'+subject+'"]').click();
              $('#done').click();
            };
            selectSubject('英语');
            const english = count()===1 && $('.card').textContent.includes('已掌握');
            $('#all').click();
            selectSubject('语文');
            const chinese = count()===1 && !$('#all').checked && !!$('[data-fetch]');
            $('.card input').click();
            $('#origins [data-library="已选"]').click();
            selectSubject('英语');
            $('#clear').click();
            const mixed = count()===2 && $('#counter strong').textContent==='2';
            $('#generate').click();
            const loading = !$('#busy').hidden;
            window.worksheet.receiveFigures([{
              id:'workbench:q4',figures:[document.createElement('canvas').toDataURL()],solutionFigures:[]
            }]);
            window.worksheet.finish('');
            for (let i=0; i<200 && $('[data-output=pdf]').disabled; i++) await new Promise(r=>setTimeout(r,10));
            const paper = !$('#preview').hidden && !!$('#pages img') &&
              $('#summary').textContent.includes('综合') && document.querySelectorAll('#pages .q').length===2;
            $('#back').click();
            $('#clearSelected').click();
            const cleared = $('#generate').disabled;
            $('#library').click();
            window.worksheet.finish('网络错误');
            const failed = empty() && $('#list').textContent.includes('网络错误') && !$('#picker').inert;
            const familyOnly = JSON.parse(json);
            familyOnly.workbenchAvailable = false;
            familyOnly.items = familyOnly.items.filter(m => m.libraries.includes('家庭错题本'));
            window.worksheet.load(familyOnly);
            const fallback = count()===2 && !$('#origins [data-library="作业台题库"]') &&
              $('#origins [aria-pressed=true]').dataset.library==='家庭错题本';
            $('#library').click();
            window.worksheet.load({name:'家庭题库',library:true,items:[],batches:[]});
            window.worksheet.finish('');
            const noItems = empty() && $('#list').textContent.includes('暂无题目');
            $('#demo').click();
            return {initial,cancelled,all,byDesk,byFamily,english,chinese,mixed,loading,paper,cleared,failed,fallback,noItems,
              demo:$('#source').textContent.includes('演示题')};
            """, arguments: ["json": library.json], contentWorld: .page)
        let stages = try #require(result as? [String: Bool])
        for (stage, passed) in stages {
            #expect(passed, "Failed worksheet transition: \(stage)")
        }
        #expect(bridge.messages["library"] != nil)
        #expect(bridge.messages["cancelLibrary"] != nil)
        #expect(bridge.messages["figures"]?["ids"] == #"["workbench:q4"]"#)
    }

    @Test func printEditorUndoesImageAlignmentAndResizingWithoutLeakingControls() async throws {
        _ = NSApplication.shared
        let bridge = Bridge()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(bridge, name: "worksheet")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 970, height: 650), configuration: config)
        defer { config.userContentController.removeScriptMessageHandler(forName: "worksheet") }
        web.loadHTMLString(try MathWorksheetPrototypeView.pageHTML(), baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while web.isLoading {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(25))
        }
        let result = try await web.callAsyncJavaScript("""
            const $ = s => document.querySelector(s), img = () => $('#pages .q img');
            async function act(action) {
              if (typeof action === 'string') $(action).click();
              else action();
              for (let i=0; i<200; i++) {
                if (!$('[data-output=pdf]').disabled && img()) return;
                await new Promise(resolve=>setTimeout(resolve,10));
              }
              throw Error('No preview');
            }
            const canvas = document.createElement('canvas');
            canvas.width=154; canvas.height=80;
            const payload=JSON.parse(json);
            payload.items[0].figures=[canvas.toDataURL()];
            window.worksheet.load(payload);
            window.worksheet.preferences({image:'保持图片'});
            await act('#generate');
            const original=img().offsetWidth;
            img().dispatchEvent(new FocusEvent('focusin',{bubbles:true}));
            await act('[data-figure=smaller]');
            const smaller=img().offsetWidth;
            await act('[data-figure=center]');
            const centered=()=>Math.abs(img().getBoundingClientRect().left+img().getBoundingClientRect().width/2-
              img().parentElement.getBoundingClientRect().left-img().parentElement.getBoundingClientRect().width/2)<1;
            const aligned=centered();
            await act('#undo');
            const unaligned=!centered() && img().offsetWidth===smaller;
            await act(()=>window.worksheet.historyStep(false));
            const restored=img().offsetWidth===original && $('#undo').disabled;
            await act('#redo');
            await act('#redo');
            await act('[data-figure=reset]');
            const reset=img().offsetWidth===original && !centered();
            await act('#undo');
            await act('[data-option="单栏"]');
            const resized=centered() && $('#redo').disabled;
            $('[data-output=html]').click();
            return original>smaller && aligned && unaligned && restored && reset && resized;
            """, arguments: ["json":try fixture()], contentWorld: .page)
        #expect(result as? Bool == true)
        let saved = try #require(bridge.messages["html"]?["html"])
        #expect(saved.contains("margin-left:"))
        #expect(!saved.contains("data-figure-key"))
        #expect(!saved.contains("figureHandle"))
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
