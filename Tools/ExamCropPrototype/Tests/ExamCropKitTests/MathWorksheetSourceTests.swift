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
