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
        #expect(outputs["overflow"]?.contains("单栏") == true)
        #expect(outputs["overflow"]?.contains("返回选题") == true)
    }

    @Test func labelsSubjectsAndSummarizesLargeUnitListsFromThePrintedSelection() async throws {
        let web = try await renderer()
        let result = try await web.callAsyncJavaScript("""
            const a = {id:'1', subject:'语文', topic:'阅读', question:'找出比喻句', answer:'第二句',
              isMistake:true, source:'阅读卷', questionNo:'第2题', reasons:[]};
            const b = {...a, id:'2', topic:'写作', isMistake:false, questionNo:'3'};
            const c = {...a, id:'3', subject:'数学', book:'练习册', pageNo:9, questionNo:'4'};
            async function print(items, showQ = true) {
              const options = {showQ, showA:true, answerPos:'end', cols:'双栏'};
              const {pages, error} = await Paper.layout(items, options, new Map(), '合成题');
              if (error) throw Error(error);
              const root = document.createElement('div');
              root.append(...pages);
              return {title:root.querySelector('h1').textContent, units:root.querySelector('.units').textContent,
                origins:[...root.querySelectorAll('.meta')].map(el => el.textContent),
                answerLabels:[...root.querySelectorAll('.ansblock b')].map(el => el.textContent)};
            }
            const mixed = await print([a,c]), answers = await print([c,b], false);
            const folder = await print([{...c,isMistake:undefined},{...c,id:'4',topic:'计算'}]);
            const many = await print(Array.from({length:45},(_,i)=>({...a, id:String(i),topic:'阅读专题'+i})));
            return {
              folder:folder.title === '错题练习' && folder.units === '单元：阅读、计算',
              mistakes:(await print([a])).title === '错题练习',
              practice:(await print([a,b])).title === '语文练习',
              mixed:mixed.title === '综合练习' && mixed.origins[0] === '1．语文 · 阅读卷 · 第2题' &&
                  mixed.origins[1] === '2．数学 · 练习册 · p9 · 第4题',
              answers:answers.title === '综合练习' && answers.answerLabels.join(',') === '1．（数学）,2．（语文）',
              summarized:many.origins.length === 45 && many.units.includes('45 个单元') && many.units.length < 60
            };
            """, contentWorld: .page)
        let checks = try #require(result as? [String: Bool])
        for (label, success) in checks { #expect(success, "\(label)") }
    }

    @Test func flowsLongReadingPassagesWithoutDuplicatingTheEditableQuestionOrItsFigures() async throws {
        let web = try await renderer()
        let result = try await web.callAsyncJavaScript(#"""
            const chinese = '小河从山间流下来，绕过古老的村庄，静静流入大海。'.repeat(72) +
              '\n作者描绘了什么？\nA. 河流\nB. 农田';
            const english = 'The river winds through a village and reaches the sea. '.repeat(72) +
              '\nWhere does it flow?\nA. To the sea     B. To the lake';
            const a = {id:'a', subject:'语文', question:chinese, answer:'选项甲', figures:[picture('red',90,50)]};
            const b = {id:'b', subject:'英语', question:english, answer:'Option A', solutionFigures:[picture('blue',80,40)]};
            const edits = new Map([[JSON.stringify(['a','question',0]), {width:30,left:10,top:5}]]);
            const options = {showQ:true, showA:true, answerPos:'after', image:'保持图片', size:'大号'};
            for (const cols of ['单栏', '双栏']) {
              const {pages, cls, error} = await Paper.layout([a,b], {...options,cols}, new Map(), '长文', edits);
              if (error) throw Error(error);
              const root = document.createElement('div');
              root.id = 'pages';
              root.className = cls;
              root.append(...pages);
              if (root.querySelectorAll('.q').length !== 2 || root.querySelectorAll('.space').length !== 2 ||
                  root.querySelectorAll('img').length !== 2 || root.querySelector('.q img').style.width !== '30%' ||
                  root.querySelectorAll('.inline-ans').length !== 2) throw Error('Repeated controls or images');
              for (const [index, original] of [chinese,english].entries()) {
                const parts = [...root.querySelectorAll('[data-index="'+index+'"] .text')];
                if (parts.length < 2 || parts.some(el => el.style.whiteSpace !== 'pre-wrap') ||
                    !parts.at(-1).closest('.q').querySelector('.meta').textContent.endsWith('（续）'))
                  throw Error('Missing continuation');
                const text = parts.map(el => [...el.childNodes].map(n => n.nodeName === 'BR' ? '\n' : n.textContent).join('')).join('');
                if (text !== original) throw Error('Lost passage text');
              }
              if (cols === '双栏') return Paper.serialize(root, '试卷', false);
            }
            """#, contentWorld: .page)
        let html = try #require(result as? String)
        let data = try await MathWorksheetPDF.render(html: html)
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount >= 3)
        #expect(pdf.string?.contains("Option A") == true)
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
