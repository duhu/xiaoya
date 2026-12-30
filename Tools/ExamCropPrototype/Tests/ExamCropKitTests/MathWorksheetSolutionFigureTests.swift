import AppKit
import PDFKit
import Testing
import WebKit
@testable import ExamCropKit

@MainActor
struct MathWorksheetSolutionFigureTests {
    private func renderer() async throws -> WKWebView {
        _ = NSApplication.shared
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1060, height: 740), configuration: config)
        let url = try #require(Bundle.module.url(forResource: "paper.js", withExtension: nil, subdirectory: "MathWorksheet"))
        let script = try String(contentsOf: url, encoding: .utf8)
        web.loadHTMLString("""
            <!doctype html><script>
            \(script)
            function picture(color, width = 200, height = 200) {
              const canvas = document.createElement('canvas');
              canvas.width = width;
              canvas.height = height;
              const ctx = canvas.getContext('2d');
              ctx.fillStyle = color;
              ctx.fillRect(0, 0, width, height);
              return canvas.toDataURL();
            }
            </script><body></body>
            """, baseURL: nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while web.isLoading {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(25))
        }
        return web
    }

    @Test func printsDiagramsOnlyWithAnswersAndChecksTheirHeight() async throws {
        let web = try await renderer()
        let result = try await web.callAsyncJavaScript("""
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

    @Test func keepsFigureEditsBoundedAndIndependentAcrossLayouts() async throws {
        let web = try await renderer()
        let result = try await web.callAsyncJavaScript("""
            const m = {id:'private-id', question:'题目', figureScale:0.25, reasons:[],
              figures:[picture('black',200,100),picture('blue',20,300)], solutionFigures:[picture('red',80,40)]};
            const key = (kind, i = 0) => JSON.stringify([m.id, kind, i]);
            const edits = new Map([[key('question'), {width:60,left:70,top:8}],
              [key('question',1), {width:95,left:20,top:0}], [key('solution'), {width:25,left:15,top:4}]]);
            async function mount(cols, answerPos, overrides, items = [m]) {
              const opts = {showQ:true, showA:true, answerPos, image:'保持图片', cols};
              const {pages, cls, error} = await Paper.layout(items, opts, new Map(), '测试', overrides);
              if (error) throw Error(error);
              const root = document.createElement('div');
              root.id = 'pages';
              root.className = cls;
              root.append(...pages);
              document.body.replaceChildren(root);
              return root;
            }
            const initial = await mount('双栏','after');
            const [first, tall, solution] = initial.querySelectorAll('img');
            const original = Paper.serialize(initial,'测试',true);
            const keys = [...edits.keys()].every((key,i) => initial.querySelectorAll('img')[i].dataset.figureKey === key);
            const untouched = first.style.maxWidth === '25%' && !first.style.width && !solution.style.marginLeft;
            initial.style.transform = 'scale(0.63)';
            const bounds = Paper.limitFigure(first,{width:-1,left:-8,top:200});
            const minimum = bounds.width === 8 && bounds.left === 0 && bounds.top === 64;
            for (const img of [first,tall,solution]) Paper.applyFigure(img, edits.get(img.dataset.figureKey));
            const live = [...initial.querySelectorAll('img')].map(img => img.style.cssText);
            const edited = await mount('双栏','after',edits);
            const [a,b,c] = edited.querySelectorAll('img');
            const matchesLive = [a,b,c].every((img,i) => img.style.cssText === live[i]);
            const rect = el => el.getBoundingClientRect();
            const bounded = Math.abs(rect(a).right - rect(a.parentElement).right) < 0.1 &&
              Math.abs((rect(a).width-2) - 2*(rect(a).height-2)) < 0.1 &&
              Math.abs(rect(b).height - 95*96/25.4) < 1 &&
              rect(a).top >= rect(a.previousElementSibling).bottom + 8*96/25.4 &&
              rect(b).top >= rect(a).bottom && rect(b.nextElementSibling).top >= rect(b).bottom;
            const geometry = root => [...root.querySelectorAll('img')].map(img =>
              [img.offsetLeft,img.offsetTop,img.offsetWidth,img.offsetHeight].join(',')).join(';');
            const expected = geometry(edited);
            const html = Paper.serialize(edited,'测试',true);
            const saved = new DOMParser().parseFromString(html,'text/html').querySelector('#pages');
            document.body.replaceChildren(saved);
            await Promise.all([...saved.querySelectorAll('img')].map(img => img.decode()));
            const roundTrip = expected === geometry(saved);
            const second = {id:'second', question:'另一题', figures:[], reasons:[]};
            const moved = await mount('单栏','end',edits,[second,m]);
            const follows = moved.querySelector('.ansblock img').style.marginLeft === '15%' &&
              moved.querySelectorAll('.q')[1].querySelector('img').style.width === '60%';
            const restored = original === Paper.serialize(await mount('双栏','after',new Map()),'测试',true);
            return {keys, untouched, minimum, matchesLive, bounded, roundTrip, follows, restored};
            """, contentWorld: .page)
        let checks = try #require(result as? [String: Bool])
        for (label, success) in checks { #expect(success, "\(label)") }
    }

    @Test func repaginatesBeforeExportAndRemovesEditingControls() async throws {
        let web = try await renderer()
        let result = try await web.callAsyncJavaScript("""
            const items = [1,2,3].map(i => ({id:'private-' + i, question:'题目' + i, figures:[picture('red',40,20)]}));
            const opts = {showQ:true, showA:false, cols:'单栏', image:'保持图片'};
            const edits = new Map(items.map(m => [JSON.stringify([m.id,'question',0]),{width:100,left:0,top:35}]));
            const before = await Paper.layout(items,opts,new Map(),'合成题');
            const after = await Paper.layout(items,opts,new Map(),'合成题',edits);
            if (before.pages.length !== 1 || after.error) throw Error('Unexpected sheet layout');
            const root = document.createElement('div');
            root.id = 'pages';
            root.className = after.cls + ' editing';
            root.append(...after.pages);
            const img = root.querySelector('img');
            img.classList.add('editing');
            img.title = 'EDIT';
            img.insertAdjacentHTML('afterend','<button class="figure-handle">EDIT</button>');
            return [Paper.serialize(root,'测试',true), Paper.serialize(root,'测试',false)];
            """, contentWorld: .page)
        let exports = try #require(result as? [String])
        for html in exports {
            #expect(!html.contains("private-"))
            #expect(!html.contains("EDIT"))
            #expect(!html.contains("editing"))
            #expect(!html.contains("data-figure-key"))
        }
        let data = try await MathWorksheetPDF.render(html: try #require(exports.last))
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 3)
    }
}
