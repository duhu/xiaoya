import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExamCropKit

struct MathWorksheetSourceTests {
    private actor ImageLoader {
        var requests: [String] = []
        func load(_ path: String, bytes: Data?) throws -> Data {
            requests.append(path)
            guard let bytes else { throw URLError(.fileDoesNotExist) }
            return bytes
        }
    }

    private func libraryData(_ records: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["childId": "fixture-child", "mistakes": records])
    }

    private func workbenchPage(_ records: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["questions": records, "total": records.count])
    }

    @Test func mergedLibraryFavorsEditedWholesAndRetainsPartsAndManualEntries() async throws {
        let family = try libraryData([
            ["id": "m1", "subject": "数学", "questionId": "q1", "question": "家庭修订",
             "source": "原卷", "answer": "修订答案", "revision": 3],
            ["id": "m2", "subject": "数学", "questionId": "q1", "question": "第一小问", "subNumber": 1],
            ["id": "m3", "subject": "数学", "questionId": "q2", "question": "第二小问", "subNumber": 2],
            ["id": "m4", "subject": "数学", "question": "相同题干"],
            ["id": "m5", "subject": "数学", "question": "家庭留存", "questionId": "q3", "mastery": 3]
        ])
        let page = try workbenchPage([
            ["id": "q1", "subject": "数学", "stem": "作业台原题", "latestGradingStatus": "wrong"],
            ["id": "q2", "subject": "数学", "stem": "相同题干", "latestGradingStatus": "partial"],
            ["id": "q3", "subject": "数学", "stem": "掌握", "latestGradingStatus": "wrong", "masteryStatus": "mastered"]
        ])
        let snapshot = try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [page, page]) { _ in
            Issue.record("Unexpected asset fetch")
            return Data()
        }
        let result = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        #expect(result["notice"] == nil)
        #expect(result["name"] as? String == "综合题库")
        #expect(result["workbenchAvailable"] as? Bool == true)
        let items = try #require(result["items"] as? [[String: Any]])
        try #require(items.count == 6)
        #expect(items.compactMap { $0["id"] as? String } == ["m1", "m2", "m3", "m4", "m5", "workbench:q2"])
        #expect(items[0]["libraries"] as? [String] == ["家庭错题本", "作业台"])
        #expect(items[0]["source"] as? String == "原卷")
        #expect(items[0]["question"] as? String == "家庭修订")
        #expect(items[0]["answer"] as? String == "修订答案")
        #expect(items[0]["revision"] as? Int == 3)
        #expect(items[1...3].allSatisfy { $0["libraries"] as? [String] == ["家庭错题本"] })
        #expect(items[4]["libraries"] as? [String] == ["家庭错题本", "作业台"])
        #expect(items[4]["studyStatus"] as? String == "已掌握")
        #expect(items.allSatisfy { $0["isMistake"] as? Bool == true })
        #expect(items[5]["libraries"] as? [String] == ["作业台"])
        #expect(items[5]["subNumber"] as? Int == 0)
        #expect(items[5]["questionId"] as? String == "q2")
        #expect(items[5]["question"] as? String == "相同题干")
        #expect(!snapshot.json.contains("作业台原题"))
    }

    @Test func workbenchKeepsAllSubjectsAndDistinguishesReviewFromUnpracticed() async throws {
        let family = try libraryData([])
        let first = try workbenchPage([
            ["id": "a", "subject": "数学", "stem": "甲", "masteryStatus": "wrong_active"],
            ["id": "b", "subject": "数学", "stem": "乙", "masteryStatus": "reviewing", "latestGradingStatus": "correct"],
            ["id": "c", "subject": "数学", "stem": "丙", "masteryStatus": "normal", "latestGradingStatus": "wrong"],
            ["id": "d", "subject": "数学", "stem": "丁", "masteryStatus": "normal", "latestGradingStatus": "partial"],
            ["id": "e", "subject": "数学", "stem": "已对", "latestGradingStatus": "correct", "wrongCount": 1],
            ["id": "f", "subject": "数学", "stem": "未练", "latestGradingStatus": "ungraded"],
            ["id": "g", "subject": "英语", "stem": "非数学", "masteryStatus": "wrong_active"],
            ["id": "h", "subject": "数学", "stem": "往期", "latestGradingStatus": "partial", "progressRevision": 1],
            ["id": "i", "subject": "数学", "stem": "已掌握", "latestGradingStatus": "partial", "masteryStatus": "mastered"],
            ["id": "j", "subject": " 语文 ", "stem": "甲", "passageTitle": "课文", "passageContent": "读一读",
             "options": ["一", "二"], "practiceCount": 0],
            ["id": "k", "subject": "  ", "stem": "甲"],
            ["id": "l", "stem": "", "passageContent": "补全句子", "options": ["AB", "CD"]]
        ])
        let second = try workbenchPage([
            ["id": "h", "subject": "数学", "stem": "已掌握", "masteryStatus": "mastered", "progressRevision": 2],
            ["id": "c", "subject": "数学", "stem": "新题干", "latestGradingStatus": "wrong", "revision": 2]
        ])
        let snapshot = try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [first, second, first]) { _ in Data() }
        let result = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        let items = try #require(result["items"] as? [[String: Any]])
        try #require(items.count == 12)
        #expect(items.compactMap { $0["questionId"] as? String } == Array("abcdefghijkl").map(String.init))
        #expect(items.compactMap { $0["question"] as? String } == [
            "甲", "乙", "新题干", "丁", "已对", "未练", "非数学", "已掌握", "已掌握", "课文\n读一读\n甲\n一\n二", "甲", "补全句子\nAB\nCD"
        ])
        #expect(items.compactMap { $0["studyStatus"] as? String } == [
            "待复习", "待巩固", "待复习", "待复习", "已答对", "未批改", "待复习", "已掌握", "已掌握", "未练习", "未练习", "未练习"
        ])
        #expect(items.filter { $0["isMistake"] as? Bool == true }.compactMap { $0["questionId"] as? String }
                == ["a", "b", "c", "d", "g"])
        #expect(items[6]["subject"] as? String == "英语")
        #expect(items[9]["subject"] as? String == "语文")
        #expect(items[10]["subject"] as? String == "未分类")
        #expect(items[11]["subject"] as? String == "未分类")
        #expect(items.allSatisfy { $0["libraries"] as? [String] == ["作业台"] })
        #expect(snapshot.resolveFigures == nil)
        let fallback = try await MathWorksheetSource.loadLibrary(data: family, notice: "已显示家庭错题") { _ in Data() }
        let partial = try #require(JSONSerialization.jsonObject(with: Data(fallback.json.utf8)) as? [String: Any])
        #expect(partial["notice"] as? String == "已显示家庭错题")
        await #expect(throws: (any Error).self) {
            try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [Data("{}".utf8)]) { _ in Data() }
        }
        let retained = try libraryData([["id":"retained", "subject":"数学", "question":"保留这道题"]])
        let familyOnly = try await MathWorksheetSource.loadLibrary(
            data: retained, workbenchPages: [first, Data("{}".utf8)]
        ) { _ in Data() }
        #expect(familyOnly.json.contains("只展示家庭错题本"))
        let fallbackData = try #require(JSONSerialization.jsonObject(with: Data(familyOnly.json.utf8)) as? [String: Any])
        #expect(fallbackData["workbenchAvailable"] as? Bool == false)
        #expect(fallbackData["name"] as? String == "家庭题库")
        #expect(familyOnly.json.contains("保留这道题"))
        #expect(!familyOnly.json.contains("workbench:a"))
    }

    @Test func workbenchConvertsPrintFieldsAndLoadsOnlyCleanAssets() async throws {
        let loader = ImageLoader()
        let png = try picture(.png, side: 3)
        let jpg = try picture(.jpeg, side: 5)
        let question = try #require(Data(base64Encoded: String(png.split(separator: ",")[1])))
        let solution = try #require(Data(base64Encoded: String(jpg.split(separator: ",")[1])))
        let diagram = "aa/" + String(repeating: "aa", count: 32) + ".png"
        let key = "assets/bb/" + String(repeating: "bb", count: 32) + ".jpg"
        let raw = "cc/" + String(repeating: "cc", count: 32) + ".png"
        let page = try workbenchPage([
            ["id": "w1", "subject": "数学", "stem": "选一选", "options": ["A. 2", "B. 3"],
             "passageContent": "读材料", "gradeStage": "小学三年级上册", "sheetTitle": "第一单元",
             "bookId": "book_xuebax3a_sj", "displayNumber": "5", "sourceProvenance": ["main": [["pdfPage": 21]]],
             "questionTags": ["长度", "估算"], "tags": ["估算", " 复习 "], "mistakeReason": "单位错误",
             "createdAt": "2024-01-01T00:00:00.125Z", "answerSummary": "A", "solution": "解答",
             "latestGradingStatus": "partial", "figures": [["cleanAssetPath": diagram], ["cleanAssetPath": "assets/" + diagram]],
             "structured": ["solution": ["blocks": [["type": "text", "assetPath": raw], ["type": "figure", "assetPath": key]]]]],
            ["id": "w2", "subject": "数学", "stem": "计算", "sheetTitle": "单元卷", "gradeStage": "三年级下",
             "knowledgePoints": [["name": "运算"]], "solution": "10", "examDate": "2024-01-01",
             "sourceProvenance": ["main": [["printedPage": 3]]], "masteryStatus": "wrong_active",
             "figures": [["cleanAssetPath": "assets/" + raw], ["cleanAssetPath": "https://example.invalid/photo"], [:]],
             "structured": ["solution": ["blocks": [["type": "figure"]]]]],
            ["id": "w3", "subject": "数学", "stem": "未练", "rawCropAssetPath": raw, "latestGradingStatus": "ungraded"]
        ])
        let snapshot = try await MathWorksheetSource.loadLibrary(data: libraryData([]), workbenchPages: [page]) { path in
            try await loader.load(path, bytes: ["assets/" + diagram: question, key: solution][path])
        }
        #expect(await loader.requests == ["assets/" + diagram, key])
        let result = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        let items = try #require(result["items"] as? [[String: Any]])
        try #require(items.count == 3)
        let first = items[0]
        #expect(first["grade"] as? String == "三年级")
        #expect(first["term"] as? String == "上册")
        #expect(first["book"] as? String == "《学霸》")
        #expect(first["source"] as? String == "《学霸》")
        #expect(first["topic"] as? String == "第一单元")
        #expect(first["questionNo"] as? String == "5")
        #expect(first["pageNo"] as? Int == 12)
        #expect(first["question"] as? String == "读材料\n选一选\nA. 2\nB. 3")
        #expect(first["answer"] as? String == "A")
        #expect(first["tags"] as? [String] == ["长度", "估算", "复习"])
        #expect(first["reasons"] as? [String] == ["单位错误"])
        #expect(first["createdAt"] as? Int64 == 1_704_067_200_125)
        #expect(first["figures"] as? [String] == [png])
        #expect(first["solutionFigures"] as? [String] == [jpg])
        #expect(first["deferredFigures"] as? Bool == false)
        #expect(first["missingFigure"] as? Bool == false)
        #expect(first["missingSolutionFigure"] as? Bool == false)
        let second = items[1]
        #expect(second["term"] as? String == "下册")
        #expect(second["topic"] as? String == "运算")
        #expect(second["source"] as? String == "单元卷")
        #expect(second["pageNo"] as? Int == 3)
        #expect(second["answer"] as? String == "10")
        #expect(second["createdAt"] as? Int64 == 1_704_038_400_000)
        #expect(second["figures"] as? [String] == [])
        #expect(second["missingFigure"] as? Bool == true)
        #expect(second["missingSolutionFigure"] as? Bool == true)
        #expect(!snapshot.json.contains("example.invalid"))
        #expect(!snapshot.json.contains("assets/"))
    }

    @Test func onlyLoadsSelectedDeferredDiagramsAndNeverAcceptsPathsFromWebKit() async throws {
        let loader = ImageLoader()
        let png = try picture(.png, side: 4)
        let bytes = try #require(Data(base64Encoded: String(png.split(separator: ",")[1])))
        func key(_ pair: String) -> String { "assets/\(pair)/" + String(repeating: pair, count: 32) + ".png" }
        let early = key("aa"), later = key("bb"), answer = key("cc"), raw = key("dd"), photo = key("ee")
        let family = try libraryData([
            ["id": "family", "subject": "数学", "question": "错题", "answerShotAssetPath": photo,
             "figureAssetPaths": [early]]
        ])
        let page = try workbenchPage([
            ["id": "a", "subject": "语文", "stem": "题目", "figures": [["cleanAssetPath": later]],
             "structured": ["solution": ["blocks": [["type": "figure", "assetPath": answer]]]]],
            ["id": "b", "subject": "英语", "stem": "题目", "latestGradingStatus": "correct",
             "figures": [["cleanAssetPath": later], ["cleanAssetPath": raw], ["cleanAssetPath": photo],
                         ["cleanAssetPath": "https://example.invalid/image"], ["cleanAssetPath": "../photo"]]],
            ["id": "c", "subject": "数学", "stem": "错题", "latestGradingStatus": "wrong",
             "figures": [["cleanAssetPath": early]], "rawCropAssetPath": String(raw.dropFirst("assets/".count))],
            ["id": "d", "subject": "数学", "stem": "附解答图", "masteryStatus": "mastered", "answerSummary": "见解答图",
             "structured": ["solution": ["blocks": [["type": "figure", "assetPath": answer]]]]]
        ])
        let snapshot = try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [page]) { path in
            try await loader.load(path, bytes: bytes)
        }
        #expect(await loader.requests == [early])
        let payload = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        let items = try #require(payload["items"] as? [[String: Any]])
        try #require(items.count == 5)
        #expect(items.compactMap { $0["deferredFigures"] as? Bool } == [false, true, true, false, true])
        #expect(items.compactMap { $0["hasQuestionFigure"] as? Bool } == [true, true, true, true, false])
        #expect(items.compactMap { $0["hasSolutionFigure"] as? Bool } == [false, true, false, false, true])
        #expect(items[1]["figures"] as? [String] == [])
        #expect(items[1]["solutionFigures"] as? [String] == [])
        #expect(items[3]["figures"] as? [String] == [png])
        #expect(items[4]["missingSolutionFigure"] as? Bool == false)
        #expect(!snapshot.json.contains("example.invalid"))
        #expect(!snapshot.json.contains(String(repeating: "bb", count: 32)))
        let resolve = try #require(snapshot.resolveFigures)
        #expect(try await resolve(["unknown", "family", raw, answer, "workbench:c"]) == "[]")
        let limited = try await resolve(["workbench:b", "workbench:b", photo])
        #expect(await loader.requests == [early, later])
        let one = try #require(JSONSerialization.jsonObject(with: Data(limited.utf8)) as? [[String: Any]])
        #expect(one.count == 1)
        #expect(one.first?["figures"] as? [String] == [png])
        #expect(one.first?["missingFigure"] as? Bool == true)
        let selected = try await resolve(["workbench:d", "workbench:a"])
        #expect(await loader.requests == [early, later, answer, later])
        let results = try #require(JSONSerialization.jsonObject(with: Data(selected.utf8)) as? [[String: Any]])
        #expect(results.compactMap { $0["id"] as? String } == ["workbench:d", "workbench:a"])
        #expect(results.allSatisfy { $0["missingSolutionFigure"] as? Bool == false && $0["solutionFigures"] as? [String] == [png] })
        #expect(results.last?["figures"] as? [String] == [png])
        #expect(!selected.contains(String(repeating: "cc", count: 32)))
        let keys: Set<String> = ["id", "figures", "solutionFigures", "missingFigure", "missingSolutionFigure"]
        #expect(results.allSatisfy { Set($0.keys) == keys })
    }

    @Test func deferredLoadsValidateImagesAndPropagateCancellation() async throws {
        let key = "assets/ab/" + String(repeating: "ab", count: 32) + ".jpg"
        let page = try workbenchPage([["id": "q", "subject": "英语", "stem": "题目", "figures": [["cleanAssetPath": key]]]])
        let family = try libraryData([])
        let bad = try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [page]) { _ in Data([0]) }
        let resolve = try #require(bad.resolveFigures)
        let bytes = try await resolve(["workbench:q"])
        let result = try #require(JSONSerialization.jsonObject(with: Data(bytes.utf8)) as? [[String: Any]])
        #expect(result.first?["missingFigure"] as? Bool == true)
        #expect(result.first?["figures"] as? [String] == [])
        let stopped = try await MathWorksheetSource.loadLibrary(data: family, workbenchPages: [page]) { _ in
            throw URLError(.cancelled)
        }
        let cancelled = try #require(stopped.resolveFigures)
        await #expect(throws: CancellationError.self) { try await cancelled(["workbench:q"]) }
    }

    @Test func fullPaginatedBankCountsWholesOnceAndResetsImageLimitPerSelection() async throws {
        let loader = ImageLoader()
        let originals: [[String: Any]] = (0..<692).map { index in
            let path = "assets/00/" + String(format: "%064d", index) + ".png"
            return ["id": "q\(index)", "subject": index < 678 ? "数学" : "语文", "stem": "同名题",
                    "figures": [["cleanAssetPath": path]]]
        }
        let pages = try stride(from: 0, to: originals.count, by: 200).map { offset in
            try workbenchPage(Array(originals.dropFirst(offset).prefix(200)))
        }
        let records: [[String: Any]] = (0..<24).map { index in
            ["id": "m\(index)", "subject": "数学", "questionId": "q\(index)",
             "subNumber": index < 11 ? 0 : 1, "question": "已修订"]
        }
        let source = try await MathWorksheetSource.loadLibrary(data: libraryData(records), workbenchPages: pages) { path in
            try await loader.load(path, bytes: nil)
        }
        let payload = try #require(JSONSerialization.jsonObject(with: Data(source.json.utf8)) as? [String: Any])
        let rows = try #require(payload["items"] as? [[String: Any]])
        #expect(rows.count == 705)
        #expect(rows.filter { $0["isMistake"] as? Bool == true }.count == 24)
        #expect(rows.filter { $0["subject"] as? String == "语文" }.count == 14)
        #expect(rows.filter { ($0["libraries"] as? [String])?.contains("作业台") == true }.count == 692)
        #expect(rows.filter { ($0["libraries"] as? [String])?.count == 2 }.count == 11)
        #expect(await loader.requests.isEmpty)
        let resolve = try #require(source.resolveFigures)
        let ids = rows.filter { $0["deferredFigures"] as? Bool == true }.compactMap { $0["id"] as? String }
        try #require(ids.count == 681)
        let first = try await resolve(Array(ids.prefix(513)))
        let batch = try #require(JSONSerialization.jsonObject(with: Data(first.utf8)) as? [[String: Any]])
        #expect(batch.count == 513)
        #expect(batch.allSatisfy { $0["missingFigure"] as? Bool == true })
        #expect(await loader.requests.count == 512)
        _ = try await resolve([ids[512]])
        #expect(await loader.requests.count == 513)
    }

    @Test func libraryUsesMistakeIDsAndEditedPartsWithoutReturningPrivateFields() async throws {
        let records: [[String: Any]] = [
            ["id": "m1", "subject": "数学", "questionId": "parent", "question": "原题", "revision": 2],
            ["id": "m2", "subject": "数学", "questionId": "parent", "subNumber": 2, "questionNo": "3(2)",
             "question": "第二小问", "answer": "6", "stem": "未修订", "solution": "解法", "revision": 4],
            ["id": "m2", "subject": "数学", "questionId": "parent", "question": "未修订", "revision": 1],
            ["id": "m3", "subject": "数学", "question": "手动添加", "answerShot": "private-photo"],
            ["id": "m4", "subject": "语文", "question": "非数学"],
            ["id": "m5", "subject": "数学", "question": "示例", "sample": true]
        ]
        let snapshot = try await MathWorksheetSource.loadLibrary(data: libraryData(records)) { _ in
            Issue.record("Unexpected asset fetch")
            return Data()
        }
        let result = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        #expect(result["library"] as? Bool == true)
        #expect(result["name"] as? String == "家庭题库")
        #expect((result["batches"] as? [Any])?.isEmpty == true)
        let items = try #require(result["items"] as? [[String: Any]])
        #expect(items.compactMap { $0["id"] as? String } == ["m1", "m2", "m3"])
        let part = try #require(items.first { $0["id"] as? String == "m2" })
        #expect(part["subNumber"] as? Int == 2)
        #expect(part["questionId"] as? String == "parent")
        #expect(part["revision"] as? Int == 4)
        #expect(part["question"] as? String == "第二小问")
        #expect(part["answer"] as? String == "6")
        #expect(!snapshot.json.contains("未修订"))
        #expect(!snapshot.json.contains("private-photo"))
        #expect(!snapshot.json.contains("fixture-child"))
    }

    @Test func libraryDeduplicatesVerifiedFiguresAndFlagsMissingAssetsPerItem() async throws {
        let loader = ImageLoader()
        let question = try picture(.png, side: 3)
        let solution = try picture(.jpeg, side: 5)
        let shot = try picture(.png, side: 2)
        let png = try #require(Data(base64Encoded: String(question.split(separator: ",")[1])))
        let jpeg = try #require(Data(base64Encoded: String(solution.split(separator: ",")[1])))
        let diagram = "assets/aa/" + String(repeating: "aa", count: 32) + ".png"
        let key = "assets/bb/" + String(repeating: "bb", count: 32) + ".jpg"
        let unavailable = "assets/cc/" + String(repeating: "cc", count: 32) + ".png"
        let photo = "assets/dd/" + String(repeating: "dd", count: 32) + ".jpg"
        let bad = "assets/ee/" + String(repeating: "ee", count: 32) + ".png"
        let records: [[String: Any]] = [
            ["id": "1", "subject": "数学", "question": "画图", "answer": "见解答图",
             "figures": ["/api/v1/admin/question-bank/" + diagram, question], "figureScale": 0.55,
             "solutionFigures": ["/api/v1/admin/question-bank/" + key],
             "figureAssetPaths": [diagram, diagram], "solutionFigureAssetPaths": [key]],
            ["id": "2", "subject": "数学", "question": "作图", "figures": [shot], "answerShot": shot,
             "figureAssetPaths": [diagram, unavailable, photo, "https://example.invalid/photo", "../private"],
             "solutionFigureAssetPaths": [bad, unavailable]],
            ["id": "3", "subject": "数学", "question": "手写题", "figures": [question], "answerShotAssetPath": photo,
             "solutionFigures": [solution], "missingSolutionFigure": true]
        ]
        let snapshot = try await MathWorksheetSource.loadLibrary(data: libraryData(records)) { path in
            let data = [diagram: png, key: jpeg, bad: Data([0])][path]
            return try await loader.load(path, bytes: data)
        }
        let requests = await loader.requests
        #expect(requests.sorted() == [diagram, key, unavailable, bad].sorted())
        let result = try #require(JSONSerialization.jsonObject(with: Data(snapshot.json.utf8)) as? [String: Any])
        let items = try #require(result["items"] as? [[String: Any]])
        try #require(items.count == 3)
        #expect(items[0]["figures"] as? [String] == [question])
        #expect(items[0]["solutionFigures"] as? [String] == [solution])
        #expect(items[0]["missingFigure"] as? Bool == false)
        #expect(items[0]["missingSolutionFigure"] as? Bool == false)
        #expect(items[1]["figures"] as? [String] == [question])
        #expect(items[1]["missingFigure"] as? Bool == true)
        #expect(items[1]["missingSolutionFigure"] as? Bool == true)
        #expect(items[2]["figures"] as? [String] == [question])
        #expect(items[2]["solutionFigures"] as? [String] == [solution])
        #expect(items[2]["missingSolutionFigure"] as? Bool == true)
        #expect(!snapshot.json.contains("example.invalid"))
        #expect(!snapshot.json.contains("assets"))
    }

    @Test func libraryAllowsNoQuestionsAndPropagatesCancellation() async throws {
        let empty = try await MathWorksheetSource.loadLibrary(data: libraryData([])) { _ in Data() }
        let object = try #require(JSONSerialization.jsonObject(with: Data(empty.json.utf8)) as? [String: Any])
        #expect((object["items"] as? [Any])?.isEmpty == true)
        let data = try libraryData([
            ["id": "q", "subject": "数学", "question": "测试",
             "figureAssetPaths": ["assets/ab/" + String(repeating: "ab", count: 32) + ".jpg"]]
        ])
        await #expect(throws: CancellationError.self) {
            try await MathWorksheetSource.loadLibrary(data: data) { _ in throw CancellationError() }
        }
        await #expect(throws: CancellationError.self) {
            try await MathWorksheetSource.loadLibrary(data: data) { _ in throw URLError(.cancelled) }
        }
    }

    private func withPackage(_ test: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appending(path: "db/mistakes"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try test(directory)
    }

    private func write(_ object: [String: Any], to file: URL) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: file)
    }

    private func picture(_ type: UTType, side: Int) throws -> String {
        let context = try #require(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let data = NSMutableData()
        let output = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(output))
        return "data:\(try #require(type.preferredMIMEType));base64,\(data.base64EncodedString())"
    }

    private func payload(_ folder: URL) throws -> [String: Any] {
        let json = try MathWorksheetSource.load(folder: folder).json
        return try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    @Test func readsAllBatchesInOrderFromAnySupportedFolder() throws {
        try withPackage { root in
            let mistakes = root.appending(path: "db/mistakes")
            let exports = root.appending(path: "db/exports")
            try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: false)
            for id in ["a", "b", "sample", "other"] {
                try write([
                    "id": "override", "subject": id == "other" ? "语文" : "数学", "sample": id == "sample",
                    "question": "1 + 1 = ( )", "questionNo": "1(2)", "createdAt": 1_700_000_000_000
                ], to: mistakes.appending(path: id + ".json"))
            }
            for index in 0..<25 {
                try write(["at": 1_700_000_000_000 + index, "ids": ["b", "other", "sample", "a"]],
                          to: exports.appending(path: "\(index).json"))
            }
            try write(["at": 123, "ids": ["other"]], to: exports.appending(path: "other.json"))
            let result = try payload(root)
            #expect(result["name"] as? String == root.lastPathComponent)
            let questions = try #require(result["items"] as? [[String: Any]])
            #expect(questions.compactMap { $0["id"] as? String } == ["a", "b"])
            #expect(questions.first?["questionNo"] as? String == "1(2)")
            let batches = try #require(result["batches"] as? [[String: Any]])
            #expect(batches.count == 25)
            #expect(batches.first?["at"] as? Int == 1_700_000_000_024)
            #expect(batches.allSatisfy { $0["ids"] as? [String] == ["b", "a"] })
            let expected = try MathWorksheetSource.load(folder: root).json
            #expect(try MathWorksheetSource.load(folder: mistakes).json == expected)
            #expect(try MathWorksheetSource.load(folder: root.appending(path: "db")).json == expected)
        }
    }

    @Test func keepsOnlyVerifiedQuestionPicturesAndLeavesOriginalUntouched() throws {
        try withPackage { root in
            let png = try picture(.png, side: 3)
            let jpeg = try picture(.jpeg, side: 4)
            let answer = try picture(.png, side: 2)
            let file = root.appending(path: "db/mistakes/first.json")
            try write([
                "subject": "数学", "question": "看图填空", "answerShot": answer,
                "figures": ["https://example.invalid/q.jpg", "../../other.png", png, answer, jpeg],
                "figureScale": 0.55, "privateNote": "do not copy"
            ], to: file)
            let original = try Data(contentsOf: file)
            let result = try payload(root)
            let items = try #require(result["items"] as? [[String: Any]])
            #expect(items.first?["figures"] as? [String] == [png, jpeg])
            #expect(items.first?["figureScale"] as? Double == 0.55)
            #expect(items.first?["answerShot"] == nil)
            #expect(items.first?["privateNote"] == nil)
            #expect((result["batches"] as? [Any])?.isEmpty == true)
            #expect(try Data(contentsOf: file) == original)
        }
    }

    @Test func skipsLinkedFilesAndRejectsLinkedCollections() throws {
        try withPackage { root in
            let directory = root.appending(path: "db/mistakes")
            let file = directory.appending(path: "real.json")
            try write(["subject": "数学", "question": "2 + 3 = ( )"], to: file)
            try FileManager.default.createSymbolicLink(at: directory.appending(path: "copy.json"), withDestinationURL: file)
            let result = try payload(root)
            #expect((result["items"] as? [Any])?.count == 1)
            try FileManager.default.createSymbolicLink(at: root.appending(path: "db/exports"), withDestinationURL: directory)
            #expect(throws: (any Error).self) { try MathWorksheetSource.load(folder: root) }
        }
    }

    @Test func rejectsMissingOrDamagedDataAndOversizedDocuments() throws {
        try withPackage { root in
            #expect(throws: (any Error).self) { try MathWorksheetSource.load(folder: root) }
            let file = root.appending(path: "db/mistakes/broken.json")
            try Data("{".utf8).write(to: file)
            #expect(throws: (any Error).self) { try MathWorksheetSource.load(folder: root) }
            try write(["subject": "数学", "question": "1+1", "figures": ["data:image/png;base64,AAAA"]], to: file)
            #expect(throws: (any Error).self) { try MathWorksheetSource.load(folder: root) }
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 8 * 1024 * 1024 + 1)
            try handle.close()
            do {
                _ = try MathWorksheetSource.load(folder: root)
                Issue.record("An oversized document must be rejected before decoding.")
            } catch {
                #expect(error.localizedDescription.contains("8 MB"))
            }
        }
    }
}
