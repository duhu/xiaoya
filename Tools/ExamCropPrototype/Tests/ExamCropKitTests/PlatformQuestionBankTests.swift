import CoreGraphics
import Foundation
import Testing
import XiaoyaAI
@testable import ExamCropKit

@Test
func platformQuestionBankEnvConfigLoadsExplicitOrDerivesFromModelsURL() {
    let explicit = XiaoyaAIHelperEnvironment.loadPlatformQuestionBankConfig(from: [
        XiaoyaAIHelperEnvironment.questionBankBaseURLKey: "http://10.0.0.5:8087/api/v1/device/question-bank",
        XiaoyaAIHelperEnvironment.chatAuthKey: "Bearer dev-token-1",
    ])
    #expect(explicit?.baseURL.absoluteString == "http://10.0.0.5:8087/api/v1/device/question-bank")
    #expect(explicit?.authorization == "Bearer dev-token-1")

    let derived = XiaoyaAIHelperEnvironment.loadPlatformQuestionBankConfig(from: [
        XiaoyaAIHelperEnvironment.modelsURLKey: "http://10.181.117.201:8087/api/v1/device/models",
        XiaoyaAIHelperEnvironment.chatAuthKey: "Bearer dev-token-2",
    ])
    #expect(derived?.baseURL.absoluteString == "http://10.181.117.201:8087/api/v1/device/question-bank")
    #expect(derived?.authorization == "Bearer dev-token-2")

    let missingAuth = XiaoyaAIHelperEnvironment.loadPlatformQuestionBankConfig(from: [
        XiaoyaAIHelperEnvironment.modelsURLKey: "http://10.181.117.201:8087/api/v1/device/models",
    ])
    #expect(missingAuth == nil)
}

@Test
func platformQuestionBankDecodesBooksNodesTaxonomyAndQuestions() throws {
    let booksJSON = Data("""
    {"books":[{"id":"book_sj_3a","title":"5星学霸·数学三上（SJ）","publisher":"经纶","edition":"SJ","subject":"数学","gradeStage":"三年级","semester":"上","nodeCount":74,"questionCount":678}]}
    """.utf8)
    let books = try ExamPlatformQuestionBankClient.decodeBooks(from: booksJSON)
    #expect(books.count == 1)
    #expect(books[0].title == "5星学霸·数学三上（SJ）")
    #expect(books[0].questionCount == 678)

    let nodesJSON = Data("""
    {"nodes":[
      {"id":"u1","bookId":"book_sj_3a","parentId":null,"nodeType":"unit","sortOrder":1,"title":"第一单元 混合运算","questionCount":0},
      {"id":"u1_l1","bookId":"book_sj_3a","parentId":"u1","nodeType":"lesson","sortOrder":1,"title":"1 不含括号的两步混合运算","questionCount":15}
    ]}
    """.utf8)
    let nodes = try ExamPlatformQuestionBankClient.decodeNodes(from: nodesJSON)
    #expect(nodes.count == 2)
    #expect(nodes[1].parentId == "u1")

    let taxJSON = Data("""
    {
      "knowledgePoints":[
        {"id":"kp_root","code":"math.g3s1.u01","name":"混合运算","parentId":null,"subject":"数学","gradeStage":"小学三年级上","curriculum":"苏教版","sortOrder":10,"questionCount":76},
        {"id":"kp_child","code":"math.g3s1.u01.mix","name":"乘加乘减","parentId":"kp_root","subject":"数学","gradeStage":"小学三年级上","curriculum":"苏教版","sortOrder":11,"questionCount":30}
      ],
      "questionTypes":[{"code":"calculation","label":"计算题","questionCount":180}]
    }
    """.utf8)
    let tax = try ExamPlatformQuestionBankClient.decodeTaxonomy(from: taxJSON)
    #expect(tax.knowledgePoints.count == 2)
    #expect(tax.knowledgePoints[0].level == 1)
    #expect(tax.knowledgePoints[1].level == 2)
    #expect(tax.questionTypes.first?.code == "calculation")
    #expect(tax.questionTypes.first?.count == 180)

    let figHash = String(repeating: "a", count: 64)
    let qJSON = Data("""
    {
      "total": 1,
      "limit": 200,
      "offset": 0,
      "questions": [{
        "id": "xueba_3a_u1_l1_q01",
        "sheetId": "sheet_u1_l1",
        "sheetTitle": "第一单元 1 不含括号的两步混合运算",
        "examDate": "2026-12-09",
        "orderIndex": 0,
        "displayNumber": "1",
        "subject": "数学",
        "gradeStage": "三年级",
        "questionType": "计算题",
        "questionTypeCode": "calc",
        "questionTypeLabel": "计算题",
        "knowledgePoints": [{"id":"kp_child","code":"math.g3s1.u01.mix","name":"乘加乘减","parentId":"kp_root","weight":"primary","source":"auto"}],
        "stem": "小明买了3本笔记本，每本6元，又买了一支5元的钢笔，一共花了多少元？",
        "options": [],
        "figures": [{"id":"f1","box":{"x1":0,"y1":0,"x2":1,"y2":1},"cleanAssetPath":"assets/aa/\(figHash).jpg"}],
        "answerSummary": "23元",
        "solution": "先算笔记本3×6=18元，再加钢笔5元，18+5=23元。",
        "canonicalHash": "7ce9f32601dac1f862f5245479c677c39f593f082008816ebb871a1a2d5aa215",
        "textSimHash": "cb19e2c2f84d37e0",
        "figureDHashes": ["232323333361a2a2"],
        "sourceKind": "workbook_canonical",
        "bookId": "book_sj_3a",
        "bookNodeId": "u1_l1",
        "itemRole": "exercise",
        "difficultyTier": 2,
        "masteryStatus": "normal",
        "wrongCount": 0,
        "practiceCount": 0,
        "tags": [],
        "questionTags": ["同步练习"],
        "revision": 1,
        "createdAt": "2026-12-09T07:37:42Z",
        "updatedAt": "2026-12-09T07:37:42Z"
      }]
    }
    """.utf8)
    let page = try ExamPlatformQuestionBankClient.decodeQuestionPage(from: qJSON)
    #expect(page.total == 1)
    #expect(page.questions.count == 1)
    let q = page.questions[0]
    #expect(q.id == "xueba_3a_u1_l1_q01")
    #expect(q.remoteQuestionId == "xueba_3a_u1_l1_q01")
    #expect(q.knowledgePoints.first?.name == "乘加乘减")
    #expect(q.allAssetRelativePaths == ["assets/aa/\(figHash).jpg"])
    #expect(q.toExtractedQuestion().figureAssetPaths == ["assets/aa/\(figHash).jpg"])
}

@Test
func unifiedMergerEnrichesMatchedLocalScanWithCanonicalWorkbookContentWhilePreservingHandwriting() {
    let sharedStem = "小明买了3本笔记本，每本6元，又买了一支5元的钢笔，一共花了多少元？"
    let fp = ExamQuestionFingerprint(stem: sharedStem)
    let cleanFigPath = "assets/ab/\(String(repeating: "b", count: 64)).jpg"
    let rawHandwrittenPath = "assets/cd/\(String(repeating: "c", count: 64)).jpg"

    let remoteCanonical = ExamBankQuestion(
        id: "xueba_3a_u1_l1_q01",
        sheetId: "sheet_u1_l1",
        sheetTitle: "第一单元 混合运算",
        examDate: "2026-12-09",
        orderIndex: 0,
        displayNumber: "1",
        subject: "数学",
        gradeStage: "三年级",
        questionType: "应用题",
        stem: sharedStem,
        options: [],
        passageId: nil,
        passageTitle: nil,
        passageContent: nil,
        questionBounds: nil,
        continuationBounds: nil,
        rawCropAssetPath: nil,
        preprocessedPagePath: nil,
        figures: [ExamBankFigureAsset(id: "fig1", box: ExamNormalizedBox(x1: 0, y1: 0, x2: 1, y2: 1), cleanAssetPath: cleanFigPath)],
        answerSummary: "23元",
        solution: "权威解析：3×6+5=23（元）。",
        ocrRawJSON: nil,
        structured: nil,
        canonicalHash: fp.canonicalHash,
        textSimHash: fp.textSimHash,
        figureDHashes: [],
        latestGradingStatus: nil,
        answerMarks: [],
        masteryStatus: .normal,
        wrongCount: 0,
        practiceCount: 0,
        mistakeReason: nil,
        tags: [],
        userEdited: false,
        revision: 1,
        sourceKind: .workbookCanonical,
        bookId: "book_sj_3a",
        bookNodeId: "u1_l1",
        itemRole: .exercise,
        difficultyTier: 2,
        qaStatus: "approved",
        questionTypeCode: "word_problem",
        questionTypeLabel: "解决问题",
        knowledgePoints: [ExamKnowledgePointTag(id: "kp1", code: "MATH.MIX", name: "混合运算")],
        remoteQuestionId: "xueba_3a_u1_l1_q01",
        localQuestionId: nil,
        matchedCanonicalWorkbook: false,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
        attempts: []
    )

    // Local scan of the exact same question (with slight OCR punctuation drift, no solution, but has kid's handwritten crop & wrong status!)
    let localScan = ExamBankQuestion(
        id: "local-scan-1",
        sheetId: "local-sheet-1",
        sheetTitle: "高拍第 1 页",
        examDate: "2026-12-09",
        orderIndex: 0,
        displayNumber: "1",
        subject: "数学",
        gradeStage: "三年级",
        questionType: "题目",
        stem: "1. 小明买了 3 本笔记本,每本 6 元,又买了一支 5 元的钢笔,一共花了多少元?",
        options: [],
        passageId: nil,
        passageTitle: nil,
        passageContent: nil,
        questionBounds: nil,
        continuationBounds: nil,
        rawCropAssetPath: rawHandwrittenPath,
        preprocessedPagePath: nil,
        figures: [],
        answerSummary: nil,
        solution: nil,
        ocrRawJSON: nil,
        structured: nil,
        canonicalHash: nil,
        textSimHash: nil,
        figureDHashes: [],
        latestGradingStatus: .wrong,
        answerMarks: [],
        masteryStatus: .wrongActive,
        wrongCount: 2,
        practiceCount: 1,
        mistakeReason: "计算粗心",
        tags: ["期中复习"],
        userEdited: false,
        revision: 1,
        createdAt: Date(timeIntervalSince1970: 1_700_000_500),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_500),
        attempts: []
    )

    // Unmatched local question (different subject)
    let localChinese = ExamBankQuestion(
        id: "local-scan-cn",
        sheetId: "local-sheet-2",
        sheetTitle: "语文默写卷",
        examDate: "2026-12-09",
        orderIndex: 0,
        displayNumber: "2",
        subject: "语文",
        gradeStage: "三年级",
        questionType: "填空题",
        stem: "请写出《山行》的后两句诗，并解释「霜叶红于二月花」的意思。",
        options: [],
        passageId: nil,
        passageTitle: nil,
        passageContent: nil,
        questionBounds: nil,
        continuationBounds: nil,
        rawCropAssetPath: nil,
        preprocessedPagePath: nil,
        figures: [],
        answerSummary: nil,
        solution: nil,
        ocrRawJSON: nil,
        structured: nil,
        canonicalHash: nil,
        textSimHash: nil,
        figureDHashes: [],
        latestGradingStatus: nil,
        answerMarks: [],
        masteryStatus: .normal,
        wrongCount: 0,
        practiceCount: 0,
        mistakeReason: nil,
        tags: [],
        userEdited: false,
        revision: 1,
        createdAt: Date(timeIntervalSince1970: 1_700_000_600),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_600),
        attempts: []
    )

    let merged = ExamUnifiedQuestionBankMerger.merge(local: [localScan, localChinese], remote: [remoteCanonical])
    #expect(merged.count == 2) // deduplicated into 1 enriched math + 1 chinese

    let enriched = merged.first { $0.id == "xueba_3a_u1_l1_q01" }
    #expect(enriched != nil)
    #expect(enriched?.matchedCanonicalWorkbook == true)
    #expect(enriched?.remoteQuestionId == "xueba_3a_u1_l1_q01")
    #expect(enriched?.localQuestionId == "local-scan-1")
    // Crystal-clear backend content retained:
    #expect(enriched?.figures.first?.cleanAssetPath == cleanFigPath)
    #expect(enriched?.answerSummary == "23元")
    #expect(enriched?.solution == "权威解析：3×6+5=23（元）。")
    #expect(enriched?.knowledgePoints.first?.name == "混合运算")
    // Kid's local handwritten crop & progress preserved:
    #expect(enriched?.rawCropAssetPath == rawHandwrittenPath)
    #expect(enriched?.latestGradingStatus == ExamGradingStatus.wrong)
    #expect(enriched?.masteryStatus == ExamMasteryStatus.wrongActive)
    #expect(enriched?.wrongCount == 2)
    #expect(enriched?.mistakeReason == "计算粗心")

    // Curriculum filtering works across subjects, chapters (expanding unit -> section), and knowledge point subtrees
    let nodes = [
        ExamPlatformBookNode(id: "u1", bookId: "book_sj_3a", parentId: nil, nodeType: "unit", sortOrder: 1, title: "第一单元"),
        ExamPlatformBookNode(id: "u1_l1", bookId: "book_sj_3a", parentId: "u1", nodeType: "lesson", sortOrder: 1, title: "第1课时"),
    ]
    let byUnit = ExamUnifiedQuestionBankMerger.filter(
        questions: merged,
        using: ExamBankFilter(subject: "数学", bookNodeId: "u1"),
        nodes: nodes
    )
    #expect(byUnit.map { $0.id } == ["xueba_3a_u1_l1_q01"])

    let byChinese = ExamUnifiedQuestionBankMerger.filter(
        questions: merged,
        using: ExamBankFilter(subject: "语文")
    )
    #expect(byChinese.map { $0.id } == ["local-scan-cn"])
}

@Test
func cachedRemoteAssetPathValidationRejectsTraversalAndNonHex() {
    let validHex = String(repeating: "f", count: 64)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("assets/ff/\(validHex).jpg") == true)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("assets/0a/\(validHex).png") == true)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("../etc/passwd") == false)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("assets/FF/\(validHex).jpg") == false)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("assets/ff/short.jpg") == false)
    #expect(ExamQuestionBankStore.isValidContentAddressedAssetPath("assets/ff/\(validHex).svg") == false)
}

@Test
func editingMistakeReasonSendsOnlyMetadataToDedicatedEndpoint() throws {
    for reason in ["审题不清", nil] {
        let request = try ExamPlatformQuestionBankClient.reasonUpdate(questionId: "exam_q01", reason: reason)
        #expect(request.path == "questions/exam_q01/mistake-reason")
        let body = try JSONDecoder().decode([String: String].self, from: request.body)
        #expect(body == ["mistakeReason": reason ?? ""])
    }
}

@Test
func updateMistakeReasonNormalizesWhitespaceToNilWhilePreservingAssetsAndStructuredFields() async throws {
    let bankDir = FileManager.default.temporaryDirectory
        .appending(path: "exam-bank-reason-test-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: bankDir) }
    let store = ExamQuestionBankStore(baseDirectory: bankDir)

    let ctx = try #require(CGContext(
        data: nil,
        width: 200,
        height: 200,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    ctx.setFillColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1)
    ctx.fill(CGRect(x: 20, y: 20, width: 80, height: 80))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.1)

    let region = ExamRegion(number: 1, bounds: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.80))
    let doc = ExamExtractedDocument(
        modelName: "测试切题",
        modelId: "TestCut",
        durationMs: 500,
        passages: [],
        questions: [
            ExamExtractedQuestion(
                id: "q_reason_1",
                number: "1",
                type: "计算题",
                stem: "12 + 8 = ____",
                questionBox: ExamNormalizedBox(rect: region.bounds),
                figureBoxes: [ExamNormalizedBox(x1: 0.10, y1: 0.10, x2: 0.50, y2: 0.50)],
                handwrittenText: "19",
                ocrRawJSON: "{\"page_text\":\"1. 12 + 8 = 19\"}"
            ),
        ],
        subjectName: "数学",
        departmentName: "小学",
        estimatedCostYuan: 0.05
    )

    let saved = try await store.saveScannedSheet(
        sheetId: "sheet-reason-1",
        title: "错因测试卷",
        page: page,
        regions: [region],
        document: doc
    )
    let questionId = try #require(saved.questionIdBySourceId["q_reason_1"])
    let before = try #require(try await store.queryQuestions().first(where: { $0.id == questionId }))
    #expect(before.rawCropAssetPath != nil)
    #expect(before.figures.isEmpty == false)
    #expect(before.structured != nil)

    try await store.updateMistakeReason(questionId: questionId, reason: "  计算粗心 \n")
    let afterSet = try #require(try await store.queryQuestions().first(where: { $0.id == questionId }))
    #expect(afterSet.mistakeReason == "计算粗心")

    try await store.updateMistakeReason(questionId: questionId, reason: "   \n\t ")
    let afterClear = try #require(try await store.queryQuestions().first(where: { $0.id == questionId }))
    #expect(afterClear.mistakeReason == nil)
    #expect(afterClear.rawCropAssetPath == before.rawCropAssetPath)
    #expect(afterClear.figures == before.figures)
    #expect(afterClear.structured == before.structured)
    #expect(afterClear.stem == before.stem)
}

@Test
func platformGraderParsesPlainAndFencedJSONStatuses() {
    let fenced = """
    ```json
    {"gradingStatus":"wrong","handwrittenText":"19","answerSummary":"20","solution":"12+8=20"}
    ```
    """
    let parsedWrong = ExamPlatformGrader.parseGradingJSON(fenced)
    #expect(parsedWrong?.gradingStatus == .wrong)
    #expect(parsedWrong?.handwrittenText == "19")
    #expect(parsedWrong?.answerSummary == "20")
    #expect(parsedWrong?.solution == "12+8=20")

    let plainCorrect = #"{"gradingStatus":"correct","handwrittenText":"42","answerSummary":"42"}"#
    #expect(ExamPlatformGrader.parseGradingJSON(plainCorrect)?.gradingStatus == .correct)

    let blank = #"{"gradingStatus":"unanswered","handwrittenText":"","answerSummary":"10"}"#
    #expect(ExamPlatformGrader.parseGradingJSON(blank)?.gradingStatus == .unanswered)
    #expect(ExamPlatformGrader.parseGradingJSON(blank)?.handwrittenText == nil)

    let partial = #"{"gradingStatus":"partial","answerSummary":"5"}"#
    #expect(ExamPlatformGrader.parseGradingJSON(partial)?.gradingStatus == .wrong)

    let pending = #"结果如下：{"gradingStatus":"pending"}"#
    #expect(ExamPlatformGrader.parseGradingJSON(pending)?.gradingStatus == .pending)
}

@Test
func companionConfigPersistsPlatformProfileId() {
    let suite = "xiaoya.exam.profile.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    let saved = ExamCompanionConfig(
        preferPlatformManaged: true,
        platformProfileId: "  vision-alt  "
    )
    saved.save(defaults: defaults)
    let loaded = ExamCompanionConfig.load(defaults: defaults)
    #expect(loaded.preferPlatformManaged == true)
    #expect(loaded.platformProfileId == "vision-alt")
}

@Test
func mergeMathMistakesEnrichesWholeAndAppendsSubAndManualEntries() {
    let workbookQ = ExamBankQuestion(
        id: "wb_q6",
        sheetId: "sheet_u6",
        sheetTitle: "第六单元",
        examDate: "",
        orderIndex: 6,
        displayNumber: "6",
        subject: "数学",
        gradeStage: "三年级上册",
        questionType: "解答题",
        stem: "跳羚与猎豹谁更快？",
        options: [],
        figures: [],
        figureDHashes: [],
        answerMarks: [],
        masteryStatus: .normal,
        wrongCount: 0,
        practiceCount: 0,
        tags: [],
        userEdited: false,
        revision: 1,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
        attempts: []
    )
    let mistakes: [ExamPlatformMathMistake] = [
        ExamPlatformMathMistake(
            id: "mm_whole",
            pageNo: 70,
            questionNo: "6",
            question: "跳羚与猎豹谁更快？",
            answer: "猎豹更快",
            reasons: ["概念没懂"],
            tags: ["估算"],
            mastery: 0,
            questionId: "wb_q6",
            bookId: "book_xuebax3a_sj",
            subNumber: 0,
            answerShotAssetPath: "assets/ab/\(String(repeating: "ab", count: 32)).jpg"
        ),
        ExamPlatformMathMistake(
            id: "mm_sub",
            pageNo: 70,
            questionNo: "7(2)",
            question: "橙汁倒进两个杯子",
            answer: "140 克",
            reasons: ["审题不清"],
            tags: ["倍数"],
            mastery: 1,
            questionId: "wb_q7",
            bookId: "book_xuebax3a_sj",
            subNumber: 2,
            figureAssetPaths: ["assets/cd/\(String(repeating: "cd", count: 32)).png"]
        ),
        ExamPlatformMathMistake(
            id: "mm_manual",
            questionNo: "1",
            question: "手动录入 2+3=?",
            answer: "5",
            mastery: 0,
            questionId: nil,
            subNumber: 0
        ),
    ]

    let merged = ExamUnifiedQuestionBankMerger.mergeMathMistakes(into: [workbookQ], mistakes: mistakes)
    #expect(merged.count == 3)
    let enriched = merged.first(where: { $0.id == "wb_q6" })
    #expect(enriched?.masteryStatus == .wrongActive)
    #expect(enriched?.latestGradingStatus == .wrong)
    #expect(enriched?.mistakeReason == "概念没懂")
    #expect(enriched?.answerSummary == "猎豹更快")
    #expect(enriched?.rawCropAssetPath?.hasPrefix("assets/ab/") == true)

    let sub = merged.first(where: { $0.id == "mm:mm_sub" })
    #expect(sub?.masteryStatus == .reviewing)
    #expect(sub?.displayNumber == "7(2)")
    #expect(sub?.figures.count == 1)

    let manual = merged.first(where: { $0.id == "mm:mm_manual" })
    #expect(manual?.stem == "手动录入 2+3=?")
    #expect(manual?.sourceKind == .studentScan)
}

@Test
func unifiedA4PreviewAndPDFRespectCustomOrderColumnsAndExtraHeight() throws {
    let ctx = try #require(CGContext(
        data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.05)
    let q1 = ExamExtractedQuestion(id: "q1", number: "1", type: "计算题", stem: "1+1=( )", answerSummary: "2")
    let q2 = ExamExtractedQuestion(id: "q2", number: "2", type: "应用题", stem: "2+3=( )", answerSummary: "5")
    let doc = ExamExtractedDocument(modelName: "测试", modelId: "test", durationMs: 10, passages: [], questions: [q1, q2])
    let input = ExamDocumentExporter.ExportSheetInput(title: "测试卷", page: page, document: doc)

    let optsDouble = ExamWorksheetOptions(
        title: "双栏错题卷",
        columns: .double,
        fontScale: .large,
        questionGap: .wide,
        showQuestions: true,
        showAnswers: true,
        answerPosition: .end,
        customQuestionOrder: ["q2", "q1"],
        extraHeightMmByQuestionId: ["q2": 25]
    )
    let previewDouble = ExamWorksheetRenderer.buildA4PreviewPages(sheets: [input], options: optsDouble)
    #expect(previewDouble.count == 2) // 1 question page + 1 answer page
    #expect(previewDouble[0].leftColumn.first?.questionId == "q2")
    #expect(previewDouble[0].leftColumn.first?.extraHeightMm == 25)
    let pdfDouble = try ExamWorksheetRenderer.renderPDFData(sheets: [input], options: optsDouble)
    #expect(pdfDouble.starts(with: Data("%PDF-".utf8)))

    var optsSingle = optsDouble
    optsSingle.columns = .single
    optsSingle.answerPosition = .after
    let previewSingle = ExamWorksheetRenderer.buildA4PreviewPages(sheets: [input], options: optsSingle)
    #expect(previewSingle.count == 1)
    #expect(previewSingle[0].rightColumn.isEmpty)
    #expect(previewSingle[0].leftColumn.first?.answerText == "5")
    let pdfSingle = try ExamWorksheetRenderer.renderPDFData(sheets: [input], options: optsSingle)
    #expect(pdfSingle.starts(with: Data("%PDF-".utf8)))
}

@Test
func inferSubjectAndSyncGradingItemEncoding() throws {
    #expect(ExamPlatformQuestionBankClient.inferSubject(explicit: "  数学 ", stem: "hello", title: "英语") == "数学")
    #expect(ExamPlatformQuestionBankClient.inferSubject(explicit: "", stem: "240÷6=40，求周长", title: "周末练习") == "数学")
    #expect(ExamPlatformQuestionBankClient.inferSubject(explicit: nil, stem: "小明花了 12 元", title: "错题本") == "数学")
    #expect(ExamPlatformQuestionBankClient.inferSubject(explicit: nil, stem: "看拼音写词语", title: "练习") == "语文")
    #expect(ExamPlatformQuestionBankClient.inferSubject(explicit: nil, stem: "Choose the right apple from the basket.", title: "Unit 3") == "英语")

    let item = ExamPlatformSyncGradingItem(
        questionId: nil,
        localQuestionId: "local_1",
        canonicalHash: "abc123",
        displayNumber: "5",
        questionType: "应用题",
        stem: "3×4=?",
        answerSummary: "12",
        subject: "数学",
        gradingStatus: "wrong",
        handwrittenText: "10",
        mistakeReason: "口诀记错",
        gradedBy: "single_mark",
        sourceCropImageBase64: "AAAA"
    )
    let encoded = try JSONEncoder().encode(item)
    let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(json["gradingStatus"] as? String == "wrong")
    #expect(json["handwrittenText"] as? String == "10")
    #expect(json["canonicalHash"] as? String == "abc123")
    #expect(json["sourceCropImageBase64"] as? String == "AAAA")
    #expect(json["mistakeReason"] as? String == "口诀记错")
}

@Test
func platformMarkURLsAndGradingTargetResolution() {
    let platform = XiaoyaAIEndpointConfig.platformManaged(
        chatCompletionsURL: URL(string: "http://127.0.0.1:8087/api/v1/device/models/chat/completions")!,
        authorization: "Bearer dev-token"
    )
    let urls = ExamVolcMarkClient.platformMarkURLs(from: platform)
    #expect(urls?.submit.absoluteString == "http://127.0.0.1:8087/api/v1/device/models/exam/mark/submit")
    #expect(urls?.query.absoluteString == "http://127.0.0.1:8087/api/v1/device/models/exam/mark/query")

    let direct = XiaoyaAIEndpointConfig.directOpenAI(
        chatCompletionsURL: URL(string: "https://example.com/v1/chat/completions")!,
        apiKey: "k",
        modelId: "m"
    )
    #expect(ExamVolcMarkClient.platformMarkURLs(from: direct) == nil)

    let markEnabled = XiaoyaPlatformModelProfile(
        id: "bot_1",
        name: "豆包作业批改",
        capability: "examMark",
        provider: "volcengine-ask-echo",
        modelId: "7662576113400022566",
        isEnabled: true,
        isDefaultForCapability: true
    )
    let markDisabled = XiaoyaPlatformModelProfile(
        id: "bot_off",
        name: "停用 Bot",
        capability: "examMark",
        isEnabled: false
    )
    let visionEnabled = XiaoyaPlatformModelProfile(
        id: "vlm_1",
        name: "阿里百炼",
        capability: "vision",
        modelId: "qwen4-35b-a3b",
        isEnabled: true,
        isDefaultForCapability: true
    )

    // Explicit selections
    #expect(ExamStudioCoordinator.resolvePlatformGradingTarget(
        selectedProfileId: "bot_1",
        profiles: [markEnabled, visionEnabled]
    ) == .examMark(profileId: "bot_1"))
    #expect(ExamStudioCoordinator.resolvePlatformGradingTarget(
        selectedProfileId: "vlm_1",
        profiles: [markEnabled, visionEnabled]
    ) == .vision(profileId: "vlm_1"))

    // Default prefers enabled examMark
    #expect(ExamStudioCoordinator.resolvePlatformGradingTarget(
        selectedProfileId: "",
        profiles: [markEnabled, visionEnabled]
    ) == .examMark(profileId: nil))

    // Disabled examMark is ignored and default falls back to vision
    #expect(ExamStudioCoordinator.resolvePlatformGradingTarget(
        selectedProfileId: "bot_off",
        profiles: [markDisabled, visionEnabled]
    ) == .vision(profileId: nil))
    #expect(ExamStudioCoordinator.resolvePlatformGradingTarget(
        selectedProfileId: "",
        profiles: [markDisabled, visionEnabled]
    ) == .vision(profileId: nil))
}
