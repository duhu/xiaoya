import AppKit
import Testing
import WebKit
@testable import ExamCropKit

@MainActor
struct MathWorksheetSolutionFigureTests {
    @Test func printsDiagramsOnlyWithAnswersAndChecksTheirHeight() async throws {
        _ = NSApplication.shared
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1060, height: 740), configuration: config)
        let url = try #require(Bundle.module.url(forResource: "paper.js", withExtension: nil, subdirectory: "MathWorksheet"))
        let script = try String(contentsOf: url, encoding: .utf8)
        web.loadHTMLString("<!doctype html><script>\(script)</script><body></body>", baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while web.isLoading {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(25))
        }
        let result = try await web.callAsyncJavaScript("""
            function picture(color) {
              const canvas = document.createElement('canvas');
              canvas.width = canvas.height = 200;
              const ctx = canvas.getContext('2d');
              ctx.fillStyle = color;
              ctx.fillRect(0, 0, 200, 200);
              return canvas.toDataURL();
            }
            const prompt = picture('black'), a = picture('red'), b = picture('blue');
            const item = {id:'1', question:'看图列式', figures:[prompt], solutionFigures:[a,b], reasons:[]};
            const defaults = {showQ:true, showA:true, answerPos:'end', image:'转文字', cols:'双栏'};
            async function sheet(options) {
              const {pages, cls, error} = await Paper.layout([item], {...defaults, ...options}, new Map(), '合成题');
              if (error) throw Error(error);
              const root = document.createElement('div');
              root.className = cls;
              root.replaceChildren(...pages);
              const html = Paper.serialize(root, '测试', true);
              const doc = new DOMParser().parseFromString(html, 'text/html');
              const diagrams = [...doc.querySelectorAll('img[alt="解答图"]')];
              if (options.showA === false) {
                return html.includes(prompt) && !html.includes(a) && !html.includes(b) ? '题图' : '错图';
              }
              if (diagrams.length !== 2 || diagrams[0].src !== a || diagrams[1].src !== b ||
                  html.includes(prompt) || !doc.body.textContent.includes('见解答图')) return '错图';
              return [...doc.querySelectorAll('.page')].map(page =>
                page.querySelector('.inline-ans img') ? '题后图' : page.querySelector('.ansblock img') ? '答案图' : '题目'
              ).join(',');
            }
            const overflow = await Paper.layout(
              [item, {...item, id:'2', solutionFigures:Array(7).fill(a)}], defaults, new Map(), '合成题');
            return {
              questions: await sheet({showA:false, image:'保持图片'}),
              inline: await sheet({answerPos:'after'}),
              end: await sheet({}),
              answers: await sheet({showQ:false, answerPos:'after', image:'保持图片'}),
              overflow: overflow.error
            };
            """, contentWorld: .page)
        let outputs = try #require(result as? [String: String])
        #expect(outputs["questions"] == "题图")
        #expect(outputs["inline"] == "题后图")
        #expect(outputs["end"] == "题目,答案图")
        #expect(outputs["answers"] == "答案图")
        #expect(outputs["overflow"]?.contains("第 2 题答案") == true)
    }
}
