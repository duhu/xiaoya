import AppKit
import Foundation
import XiaoyaAI

// MARK: - Platform Question Bank Client (/api/v1/device/question-bank/*)

public enum ExamPlatformQuestionBankError: LocalizedError, Sendable {
    case notConfigured
    case invalidURL
    case httpStatus(Int, String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "未连接到家庭题库服务。"
        case .invalidURL:
            return "家庭题库服务地址无效。"
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "家庭题库请求失败（HTTP \(code)）。" : "家庭题库请求失败（HTTP \(code)）：\(detail)"
        case .decodingFailed(let detail):
            return "家庭题库数据解析失败：\(detail)"
        }
    }
}

private final class ExamQBNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Authenticated device client for XiaoyaPlatform `/api/v1/device/question-bank/*`.
/// Zero third-party dependencies; strictly rejects HTTP redirects and validates asset paths before caching locally.
public actor ExamPlatformQuestionBankClient {
    public let baseURL: URL
    private let authorization: String
    private let session: URLSession
    private let delegate = ExamQBNoRedirectDelegate()

    private var inFlightAssets: [String: Task<NSImage?, Never>] = [:]

    public init(baseURL: URL, authorization: String, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.authorization = authorization
        if let session {
            self.session = session
        } else {
            let cfg = XiaoyaPlatformHTTP.ephemeralConfiguration(for: baseURL)
            cfg.timeoutIntervalForRequest = 15
            cfg.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        }
    }

    public static func fromEnvironment(
        _ env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment()
    ) -> ExamPlatformQuestionBankClient? {
        guard let cfg = XiaoyaAIHelperEnvironment.loadPlatformQuestionBankConfig(from: env) else {
            return nil
        }
        return ExamPlatformQuestionBankClient(baseURL: cfg.baseURL, authorization: cfg.authorization)
    }

    // MARK: - API Calls

    public func fetchBooks() async throws -> [ExamPlatformBook] {
        let data = try await sendGET(path: "books", queryItems: [])
        return try Self.decodeBooks(from: data)
    }

    public func fetchNodes(bookId: String) async throws -> [ExamPlatformBookNode] {
        let escaped = bookId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bookId
        let data = try await sendGET(path: "books/\(escaped)/nodes", queryItems: [])
        return try Self.decodeNodes(from: data)
    }

    public func fetchTaxonomy() async throws -> ExamPlatformTaxonomy {
        let data = try await sendGET(path: "taxonomy", queryItems: [])
        return try Self.decodeTaxonomy(from: data)
    }

    /// Fetches all visible questions from the family platform (paginated in 200-item chunks)
    /// and merges active backend math mistakes (`/api/v1/device/math/mistakes`).
    public func fetchAllQuestions(includeUnpracticedWorkbook: Bool = true) async throws -> [ExamBankQuestion] {
        async let mistakesTask: [ExamPlatformMathMistake] = (try? await fetchMathMistakes()) ?? []
        let pageSize = 200
        var offset = 0
        var collected: [ExamBankQuestion] = []
        var totalExpected = Int.max

        while collected.count < totalExpected {
            let data = try await sendGET(
                path: "questions",
                queryItems: [
                    URLQueryItem(name: "includeUnpracticedWorkbook", value: includeUnpracticedWorkbook ? "true" : "false"),
                    URLQueryItem(name: "limit", value: String(pageSize)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ]
            )
            let page = try Self.decodeQuestionPage(from: data)
            totalExpected = page.total
            collected.append(contentsOf: page.questions)
            if page.questions.count < pageSize {
                break
            }
            offset += page.questions.count
            if offset > 10_000 { break } // safety ceiling
        }
        let mistakes = await mistakesTask
        return ExamUnifiedQuestionBankMerger.mergeMathMistakes(into: collected, mistakes: mistakes)
    }

    /// Fetches per-child math mistakes from `/api/v1/device/math/mistakes`.
    /// Returns an empty array on older backends where the route is not yet deployed (HTTP 404).
    public func fetchMathMistakes() async throws -> [ExamPlatformMathMistake] {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw ExamPlatformQuestionBankError.invalidURL
        }
        comps.path = "/api/v1/device/math/mistakes"
        comps.query = nil
        comps.fragment = nil
        guard let url = comps.url, XiaoyaAIHelperEnvironment.isValidHTTPURL(url) else {
            throw ExamPlatformQuestionBankError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(authorization, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 {
            return []
        }
        try validateResponse(response, data: data)
        return try Self.decodeMathMistakes(from: data)
    }

    /// Infers the subject label (`"数学"` / `"语文"` / `"英语"`) when the upstream OCR/extractor omits it.
    public static func inferSubject(explicit: String?, stem: String, title: String) -> String {
        let trimmed = explicit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { return trimmed }
        let combined = "\(title) \(stem)"
        if title.contains("语文") || ["拼音", "组词", "古诗", "阅读理解", "造句", "看拼音", "加点字", "自然段"].contains(where: { combined.contains($0) }) {
            return "语文"
        }
        if title.contains("英语") {
            return "英语"
        }
        let latinCount = stem.unicodeScalars.filter { ("A"..."Z").contains($0) || ("a"..."z").contains($0) }.count
        let hanCount = stem.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        if latinCount > 0 && latinCount >= hanCount * 2 && (latinCount + hanCount) >= 8 {
            return "英语"
        }
        if title.contains("数学")
            || ["×", "÷", "=", ">", "<", "○", "□", "厘米", "千克", "千米", "应用题", "竖式", "估算", "余数", "周长", "面积", "计算"]
                .contains(where: { combined.contains($0) }) {
            return "数学"
        }
        let hasDigits = stem.unicodeScalars.contains { ("0"..."9").contains($0) }
        if hasDigits && ["元", "角", "分", "倍", "克", "米"].contains(where: { stem.contains($0) }) {
            return "数学"
        }
        return ""
    }

    /// Syncs graded homework questions back to `/api/v1/device/question-bank/sync-grading`.
    /// Gracefully returns an empty response on older backends (HTTP 404).
    @discardableResult
    public func syncGrading(
        sheetId: String,
        sheetTitle: String,
        examDate: String,
        subject: String,
        gradeStage: String,
        items: [ExamPlatformSyncGradingItem]
    ) async throws -> ExamPlatformSyncGradingResponse {
        guard !items.isEmpty else {
            return ExamPlatformSyncGradingResponse(syncedCount: 0, synced: [])
        }
        let body = ExamPlatformSyncGradingPayload(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            examDate: examDate,
            subject: subject,
            gradeStage: gradeStage,
            items: items
        )
        let data = try JSONEncoder().encode(body)
        let url = try buildURL(path: "sync-grading", queryItems: [])
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(authorization, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = data
        let (respData, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode == 404 {
            return ExamPlatformSyncGradingResponse(syncedCount: 0, synced: [])
        }
        try validateResponse(response, data: respData)
        return try JSONDecoder().decode(ExamPlatformSyncGradingResponse.self, from: respData)
    }

    /// Metadata edits must never create a practice attempt or change grading.
    public func updateMistakeReason(questionId: String, reason: String?) async throws -> ExamBankQuestion {
        let edit = try Self.reasonUpdate(questionId: questionId, reason: reason)
        let data = try await sendPOST(path: edit.path, body: edit.body)
        return try Self.decodeSingleQuestion(from: data)
    }

    static func reasonUpdate(questionId: String, reason: String?) throws -> (path: String, body: Data) {
        guard questionId.range(of: #"^[A-Za-z0-9._:-]{1,120}$"#, options: .regularExpression) != nil,
              questionId != ".", questionId != ".." else {
            throw ExamPlatformQuestionBankError.invalidURL
        }
        let body = try JSONEncoder().encode(["mistakeReason": reason ?? ""])
        return ("questions/\(questionId)/mistake-reason", body)
    }

    /// Submits a practice / grading / mastery update for a question back to `/api/v1/device/question-bank/questions/{id}/attempts`.
    @discardableResult
    public func recordAttempt(
        questionId: String,
        gradingStatus: String,
        masteryStatus: String? = nil,
        mistakeReason: String? = nil,
        gradedBy: String = "parent_manual"
    ) async throws -> ExamBankQuestion {
        let escaped = questionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? questionId
        var body: [String: Any] = [
            "gradingStatus": gradingStatus,
            "gradedBy": gradedBy,
        ]
        if let masteryStatus { body["masteryStatus"] = masteryStatus }
        if let mistakeReason { body["mistakeReason"] = mistakeReason }
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        let data = try await sendPOST(path: "questions/\(escaped)/attempts", body: bodyData)
        return try Self.decodeSingleQuestion(from: data)
    }

    /// Lazily fetches a remote question-bank asset (`assets/<prefix>/<filename>`) and caches it locally in `store`.
    /// Returns immediately from local disk/memory cache when already present.
    @discardableResult
    public func ensureCachedAsset(
        relativePath: String,
        store: ExamQuestionBankStore = .shared
    ) async -> NSImage? {
        if let cached = store.loadNSImage(relativePath: relativePath) {
            return cached
        }
        guard ExamQuestionBankStore.isValidContentAddressedAssetPath(relativePath) else {
            return nil
        }
        if let existingTask = inFlightAssets[relativePath] {
            return await existingTask.value
        }

        let task = Task<NSImage?, Never> {
            let parts = relativePath.split(separator: "/").map(String.init)
            let subPath: String
            if parts.count == 3 && parts[0] == "assets" {
                subPath = "assets/\(parts[1])/\(parts[2])"
            } else if parts.count == 2 {
                subPath = "assets/\(parts[0])/\(parts[1])"
            } else {
                return nil
            }
            do {
                let data = try await sendGET(path: subPath, queryItems: [])
                return try store.saveCachedRemoteAsset(data, relativePath: relativePath)
            } catch {
                return nil
            }
        }
        inFlightAssets[relativePath] = task
        let img = await task.value
        inFlightAssets.removeValue(forKey: relativePath)
        return img
    }

    /// Pre-fetches all referenced figures & solution diagrams for a batch of questions (used before A4 PDF export or tutor handoff).
    public func prefetchAssets(
        for questions: [ExamBankQuestion],
        store: ExamQuestionBankStore = .shared
    ) async {
        var paths: [String] = []
        var seen: Set<String> = []
        for q in questions {
            for p in q.allAssetRelativePaths where seen.insert(p).inserted {
                if store.loadNSImage(relativePath: p) == nil {
                    paths.append(p)
                }
            }
        }
        guard !paths.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            var index = 0
            let maxConcurrent = 6
            while index < min(maxConcurrent, paths.count) {
                let path = paths[index]
                index += 1
                group.addTask {
                    _ = await self.ensureCachedAsset(relativePath: path, store: store)
                }
            }
            while await group.next() != nil {
                if index < paths.count {
                    let path = paths[index]
                    index += 1
                    group.addTask {
                        _ = await self.ensureCachedAsset(relativePath: path, store: store)
                    }
                }
            }
        }
    }

    // MARK: - HTTP Transport

    private func buildURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        let baseStr = baseURL.absoluteString.hasSuffix("/")
            ? baseURL.absoluteString
            : baseURL.absoluteString + "/"
        guard let target = URL(string: path, relativeTo: URL(string: baseStr))?.absoluteURL,
              var comps = URLComponents(url: target, resolvingAgainstBaseURL: false) else {
            throw ExamPlatformQuestionBankError.invalidURL
        }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        guard let finalURL = comps.url, XiaoyaAIHelperEnvironment.isValidHTTPURL(finalURL) else {
            throw ExamPlatformQuestionBankError.invalidURL
        }
        return finalURL
    }

    private func sendGET(path: String, queryItems: [URLQueryItem]) async throws -> Data {
        let url = try buildURL(path: path, queryItems: queryItems)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(authorization, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        try validateResponse(response, data: data)
        return data
    }

    private func sendPOST(path: String, body: Data) async throws -> Data {
        let url = try buildURL(path: path, queryItems: [])
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(authorization, forHTTPHeaderField: "Authorization")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body
        let (data, response) = try await session.data(for: req)
        try validateResponse(response, data: data)
        return data
    }

    private func validateResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ExamPlatformQuestionBankError.httpStatus(0, "无效的 HTTP 响应。")
        }
        guard (200..<300).contains(http.statusCode) else {
            var msg = ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = obj["error"] as? [String: Any],
               let text = err["message"] as? String {
                msg = text
            }
            throw ExamPlatformQuestionBankError.httpStatus(http.statusCode, msg)
        }
    }

    // MARK: - Pure JSON Decoders (Unit-Testable)

    public static func decodeBooks(from data: Data) throws -> [ExamPlatformBook] {
        struct Wrapper: Decodable { let books: [ExamPlatformBook] }
        do {
            return try JSONDecoder().decode(Wrapper.self, from: data).books
        } catch {
            throw ExamPlatformQuestionBankError.decodingFailed(error.localizedDescription)
        }
    }

    public static func decodeNodes(from data: Data) throws -> [ExamPlatformBookNode] {
        struct Wrapper: Decodable { let nodes: [ExamPlatformBookNode] }
        do {
            return try JSONDecoder().decode(Wrapper.self, from: data).nodes
        } catch {
            throw ExamPlatformQuestionBankError.decodingFailed(error.localizedDescription)
        }
    }

    public static func decodeTaxonomy(from data: Data) throws -> ExamPlatformTaxonomy {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExamPlatformQuestionBankError.decodingFailed("taxonomy root is not an object")
        }
        let decoder = JSONDecoder()
        let kpList: [ExamPlatformTaxonomyNode]
        if let rawKPs = root["knowledgePoints"] {
            let d = try JSONSerialization.data(withJSONObject: rawKPs)
            kpList = (try? decoder.decode([ExamPlatformTaxonomyNode].self, from: d)) ?? []
        } else {
            kpList = []
        }
        let typeList: [ExamPlatformQuestionType]
        if let rawTypes = root["questionTypes"] {
            let d = try JSONSerialization.data(withJSONObject: rawTypes)
            typeList = (try? decoder.decode([ExamPlatformQuestionType].self, from: d)) ?? []
        } else {
            typeList = []
        }
        return ExamPlatformTaxonomy(knowledgePoints: kpList, questionTypes: typeList)
    }

    public struct DecodedQuestionPage: Sendable {
        public let total: Int
        public let questions: [ExamBankQuestion]
    }

    public static func decodeQuestionPage(from data: Data) throws -> DecodedQuestionPage {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExamPlatformQuestionBankError.decodingFailed("questions response is not an object")
        }
        let total = (root["total"] as? Int) ?? 0
        let rawList = (root["questions"] as? [[String: Any]]) ?? []
        let parsed = rawList.compactMap { decodeQuestionDict($0) }
        return DecodedQuestionPage(total: total, questions: parsed)
    }

    public static func decodeSingleQuestion(from data: Data) throws -> ExamBankQuestion {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ExamPlatformQuestionBankError.decodingFailed("question response is not an object")
        }
        let dict = (root["question"] as? [String: Any]) ?? root
        guard let parsed = decodeQuestionDict(dict) else {
            throw ExamPlatformQuestionBankError.decodingFailed("missing required question fields")
        }
        return parsed
    }

    private static func decodeQuestionDict(_ d: [String: Any]) -> ExamBankQuestion? {
        guard let id = d["id"] as? String,
              let sheetId = d["sheetId"] as? String,
              let stem = d["stem"] as? String else {
            return nil
        }

        let decoder = JSONDecoder()
        func decodeField<T: Decodable>(_ key: String, as type: T.Type) -> T? {
            guard let val = d[key], !(val is NSNull),
                  JSONSerialization.isValidJSONObject(val),
                  let bytes = try? JSONSerialization.data(withJSONObject: val) else {
                return nil
            }
            return try? decoder.decode(type, from: bytes)
        }

        let options = (d["options"] as? [String]) ?? []
        let figures = decodeField("figures", as: [ExamBankFigureAsset].self) ?? []
        let answerMarks = decodeField("answerMarks", as: [ExamAnswerMark].self) ?? []
        let structured = decodeField("structured", as: ExamStructuredQuestion.self)
        let questionBounds = decodeField("questionBounds", as: ExamNormalizedBox.self)
        let continuationBounds = decodeField("continuationBounds", as: ExamNormalizedBox.self)
        let knowledgePoints = decodeField("knowledgePoints", as: [ExamKnowledgePointTag].self) ?? []

        let simHash: UInt64? = (d["textSimHash"] as? String).flatMap { ExamQuestionFingerprint.decodeUInt64Hex($0) }
        let dHashes: [UInt64] = ((d["figureDHashes"] as? [String]) ?? []).compactMap {
            ExamQuestionFingerprint.decodeUInt64Hex($0)
        }

        let gradingRaw = d["latestGradingStatus"] as? String
        let gradingStatus = gradingRaw.flatMap { ExamGradingStatus(rawValue: $0) }
        let masteryRaw = (d["masteryStatus"] as? String) ?? "normal"
        let masteryStatus = ExamMasteryStatus(rawValue: masteryRaw) ?? .normal
        let sourceKindRaw = (d["sourceKind"] as? String) ?? "workbook_canonical"
        let sourceKind = ExamQuestionSourceKind(rawValue: sourceKindRaw) ?? .workbookCanonical
        let itemRoleRaw = (d["itemRole"] as? String) ?? "exercise"
        let itemRole = ExamQuestionItemRole(rawValue: itemRoleRaw) ?? .exercise

        let isoFormatter = ISO8601DateFormatter()
        let createdAt = (d["createdAt"] as? String).flatMap { isoFormatter.date(from: $0) } ?? Date()
        let updatedAt = (d["updatedAt"] as? String).flatMap { isoFormatter.date(from: $0) } ?? createdAt

        let qTags = (d["questionTags"] as? [String]) ?? []
        let pTags = (d["tags"] as? [String]) ?? []
        var mergedTags = pTags
        for t in qTags where !mergedTags.contains(t) { mergedTags.append(t) }

        return ExamBankQuestion(
            id: id,
            sheetId: sheetId,
            sheetTitle: (d["sheetTitle"] as? String) ?? "",
            examDate: (d["examDate"] as? String) ?? "",
            orderIndex: (d["orderIndex"] as? Int) ?? 0,
            displayNumber: (d["displayNumber"] as? String) ?? "",
            subject: (d["subject"] as? String) ?? "",
            gradeStage: (d["gradeStage"] as? String) ?? "",
            questionType: (d["questionType"] as? String) ?? "题目",
            stem: stem,
            options: options,
            passageId: d["passageId"] as? String,
            passageTitle: d["passageTitle"] as? String,
            passageContent: d["passageContent"] as? String,
            questionBounds: questionBounds,
            continuationBounds: continuationBounds,
            rawCropAssetPath: d["rawCropAssetPath"] as? String,
            preprocessedPagePath: nil,
            figures: figures,
            answerSummary: d["answerSummary"] as? String,
            solution: d["solution"] as? String,
            ocrRawJSON: nil,
            structured: structured,
            canonicalHash: d["canonicalHash"] as? String,
            textSimHash: simHash,
            figureDHashes: dHashes,
            latestGradingStatus: gradingStatus,
            answerMarks: answerMarks,
            masteryStatus: masteryStatus,
            wrongCount: (d["wrongCount"] as? Int) ?? 0,
            practiceCount: (d["practiceCount"] as? Int) ?? 0,
            mistakeReason: d["mistakeReason"] as? String,
            tags: mergedTags,
            userEdited: false,
            revision: (d["revision"] as? Int) ?? 1,
            sourceKind: sourceKind,
            bookId: d["bookId"] as? String,
            bookNodeId: d["bookNodeId"] as? String,
            itemRole: itemRole,
            difficultyTier: d["difficultyTier"] as? Int,
            qaStatus: d["qaStatus"] as? String,
            questionTypeCode: d["questionTypeCode"] as? String,
            questionTypeLabel: d["questionTypeLabel"] as? String,
            knowledgePoints: knowledgePoints,
            remoteQuestionId: id,
            localQuestionId: nil,
            matchedCanonicalWorkbook: false,
            createdAt: createdAt,
            updatedAt: updatedAt,
            attempts: []
        )
    }

    static func decodeMathMistakes(from data: Data) throws -> [ExamPlatformMathMistake] {
        struct Envelope: Decodable {
            let mistakes: [ExamPlatformMathMistake]
        }
        return try JSONDecoder().decode(Envelope.self, from: data).mistakes
    }
}

public struct ExamPlatformMathMistake: Decodable, Equatable, Sendable {
    public let id: String
    public let subject: String
    public let grade: String?
    public let term: String?
    public let topic: String?
    public let source: String?
    public let pageNo: Int?
    public let questionNo: String?
    public let question: String
    public let myAnswer: String?
    public let answer: String?
    public let solution: String?
    public let reasons: [String]?
    public let tags: [String]?
    public let mastery: Int?
    public let createdAt: Int64?
    public let wrongCount: Int?
    public let reviewCount: Int?
    public let questionId: String?
    public let bookId: String?
    public let bookNodeId: String?
    public let sheetId: String?
    public let sheetTitle: String?
    public let questionType: String?
    public let questionTypeCode: String?
    public let difficultyTier: Int?
    public let subNumber: Int?
    public let figureAssetPaths: [String]?
    public let solutionFigureAssetPaths: [String]?
    public let answerShotAssetPath: String?

    public init(
        id: String,
        subject: String = "数学",
        grade: String? = nil,
        term: String? = nil,
        topic: String? = nil,
        source: String? = nil,
        pageNo: Int? = nil,
        questionNo: String? = nil,
        question: String,
        myAnswer: String? = nil,
        answer: String? = nil,
        solution: String? = nil,
        reasons: [String]? = nil,
        tags: [String]? = nil,
        mastery: Int? = 0,
        createdAt: Int64? = nil,
        wrongCount: Int? = 0,
        reviewCount: Int? = 0,
        questionId: String? = nil,
        bookId: String? = nil,
        bookNodeId: String? = nil,
        sheetId: String? = nil,
        sheetTitle: String? = nil,
        questionType: String? = nil,
        questionTypeCode: String? = nil,
        difficultyTier: Int? = nil,
        subNumber: Int? = 0,
        figureAssetPaths: [String]? = nil,
        solutionFigureAssetPaths: [String]? = nil,
        answerShotAssetPath: String? = nil
    ) {
        self.id = id
        self.subject = subject
        self.grade = grade
        self.term = term
        self.topic = topic
        self.source = source
        self.pageNo = pageNo
        self.questionNo = questionNo
        self.question = question
        self.myAnswer = myAnswer
        self.answer = answer
        self.solution = solution
        self.reasons = reasons
        self.tags = tags
        self.mastery = mastery
        self.createdAt = createdAt
        self.wrongCount = wrongCount
        self.reviewCount = reviewCount
        self.questionId = questionId
        self.bookId = bookId
        self.bookNodeId = bookNodeId
        self.sheetId = sheetId
        self.sheetTitle = sheetTitle
        self.questionType = questionType
        self.questionTypeCode = questionTypeCode
        self.difficultyTier = difficultyTier
        self.subNumber = subNumber
        self.figureAssetPaths = figureAssetPaths
        self.solutionFigureAssetPaths = solutionFigureAssetPaths
        self.answerShotAssetPath = answerShotAssetPath
    }
}

public struct ExamPlatformSyncGradingItem: Encodable, Equatable, Sendable {
    public let questionId: String?
    public let localQuestionId: String?
    public let canonicalHash: String?
    public let displayNumber: String
    public let questionType: String
    public let stem: String
    public let options: [String]
    public let answerSummary: String?
    public let solution: String?
    public let subject: String
    public let gradeStage: String
    public let gradingStatus: String
    public let handwrittenText: String?
    public let mistakeReason: String?
    public let gradedBy: String
    public let answerMarks: [ExamAnswerMark]
    public let sourceCropImageBase64: String?

    public init(
        questionId: String? = nil,
        localQuestionId: String? = nil,
        canonicalHash: String? = nil,
        displayNumber: String = "",
        questionType: String = "题目",
        stem: String,
        options: [String] = [],
        answerSummary: String? = nil,
        solution: String? = nil,
        subject: String = "",
        gradeStage: String = "",
        gradingStatus: String,
        handwrittenText: String? = nil,
        mistakeReason: String? = nil,
        gradedBy: String = "device_sync",
        answerMarks: [ExamAnswerMark] = [],
        sourceCropImageBase64: String? = nil
    ) {
        self.questionId = questionId
        self.localQuestionId = localQuestionId
        self.canonicalHash = canonicalHash
        self.displayNumber = displayNumber
        self.questionType = questionType
        self.stem = stem
        self.options = options
        self.answerSummary = answerSummary
        self.solution = solution
        self.subject = subject
        self.gradeStage = gradeStage
        self.gradingStatus = gradingStatus
        self.handwrittenText = handwrittenText
        self.mistakeReason = mistakeReason
        self.gradedBy = gradedBy
        self.answerMarks = answerMarks
        self.sourceCropImageBase64 = sourceCropImageBase64
    }
}

private struct ExamPlatformSyncGradingPayload: Encodable, Sendable {
    let sheetId: String
    let sheetTitle: String
    let examDate: String
    let subject: String
    let gradeStage: String
    let items: [ExamPlatformSyncGradingItem]
}

public struct ExamPlatformSyncGradingResult: Decodable, Equatable, Sendable {
    public let localQuestionId: String?
    public let questionId: String
    public let gradingStatus: String
    public let masteryStatus: String
}

public struct ExamPlatformSyncGradingResponse: Decodable, Equatable, Sendable {
    public let syncedCount: Int
    public let synced: [ExamPlatformSyncGradingResult]

    public init(syncedCount: Int, synced: [ExamPlatformSyncGradingResult]) {
        self.syncedCount = syncedCount
        self.synced = synced
    }
}

// MARK: - Unified Question Bank Merger (Canonical Enrichment + Fingerprint Deduplication)

public enum ExamUnifiedQuestionBankMerger {
    /// Merges local scanned questions and backend platform questions into ONE unified, deduplicated list.
    ///
    /// When a local scanned question matches a canonical backend workbook question (by `id`, exact `canonicalHash`,
    /// or `ExamQuestionFingerprint.match` fuzzy SimHash + figure dHash):
    /// - Uses the crystal-clear **backend canonical** stem, structured layout, high-res clean figures,
    ///   authoritative answer & explanation, book/unit taxonomy, and knowledge points;
    /// - Preserves the kid's **local scan** handwritten crop (`rawCropAssetPath`), page bounds,
    ///   and merges practice/mastery/wrong-count/mistake-reason progress from both sides!
    public static func merge(
        local: [ExamBankQuestion],
        remote: [ExamBankQuestion]
    ) -> [ExamBankQuestion] {
        guard !remote.isEmpty else {
            return local.map { q in
                var copy = q
                if copy.localQuestionId == nil { copy.localQuestionId = q.id }
                return copy
            }
        }
        guard !local.isEmpty else {
            return remote.map { q in
                var copy = q
                if copy.remoteQuestionId == nil { copy.remoteQuestionId = q.id }
                return copy
            }
        }

        // Index remote questions by id, canonicalHash, and precomputed fingerprints
        var remoteByIndex: [ExamBankQuestion] = remote.map { q in
            var copy = q
            if copy.remoteQuestionId == nil { copy.remoteQuestionId = q.id }
            return copy
        }
        var indexById: [String: Int] = [:]
        var indexByHash: [String: Int] = [:]
        var remoteFPs: [ExamQuestionFingerprint] = []
        remoteFPs.reserveCapacity(remoteByIndex.count)

        for (idx, rq) in remoteByIndex.enumerated() {
            indexById[rq.id] = idx
            if let hash = rq.canonicalHash, !hash.isEmpty, indexByHash[hash] == nil {
                indexByHash[hash] = idx
            }
            remoteFPs.append(
                ExamQuestionFingerprint(
                    stem: rq.stem,
                    options: rq.options,
                    storedCanonicalHash: rq.canonicalHash,
                    storedSimHash: rq.textSimHash,
                    storedFigureDHashes: rq.figureDHashes
                )
            )
        }

        var matchedRemoteIndices: Set<Int> = []
        var unmatchedLocal: [ExamBankQuestion] = []

        for lq in local {
            let localFP = ExamQuestionFingerprint(
                stem: lq.stem,
                options: lq.options,
                storedCanonicalHash: lq.canonicalHash,
                storedSimHash: lq.textSimHash,
                storedFigureDHashes: lq.figureDHashes
            )

            var matchedIdx: Int?
            if let exactIdIdx = indexById[lq.id] {
                matchedIdx = exactIdIdx
            } else if let hash = lq.canonicalHash, !hash.isEmpty, let exactHashIdx = indexByHash[hash] {
                matchedIdx = exactHashIdx
            } else if let exactComputedIdx = indexByHash[localFP.canonicalHash] {
                matchedIdx = exactComputedIdx
            } else {
                var bestScore: Double = 0
                var bestIdx: Int?
                for (idx, rfp) in remoteFPs.enumerated() {
                    let res = ExamQuestionFingerprint.match(localFP, rfp)
                    if res.isMatch && res.score > bestScore {
                        bestScore = res.score
                        bestIdx = idx
                    }
                }
                matchedIdx = bestIdx
            }

            if let idx = matchedIdx {
                matchedRemoteIndices.insert(idx)
                remoteByIndex[idx] = enrichCanonical(remote: remoteByIndex[idx], withLocal: lq)
            } else {
                var localCopy = lq
                localCopy.localQuestionId = lq.id
                unmatchedLocal.append(localCopy)
            }
        }

        // Order: matched/practiced items and local scans surface cleanly alongside canonical items;
        // keep unmatched local scans first (most recent kid work), followed by matched/unmatched remote items in curriculum order.
        let matchedRemote = remoteByIndex.enumerated().filter { matchedRemoteIndices.contains($0.offset) }.map(\.element)
        let pureRemote = remoteByIndex.enumerated().filter { !matchedRemoteIndices.contains($0.offset) }.map(\.element)
        return matchedRemote + unmatchedLocal + pureRemote
    }

    private static func enrichCanonical(
        remote: ExamBankQuestion,
        withLocal local: ExamBankQuestion
    ) -> ExamBankQuestion {
        var merged = remote
        merged.remoteQuestionId = remote.id
        merged.localQuestionId = local.id
        merged.matchedCanonicalWorkbook = true

        // Keep crystal-clear backend figures when present; otherwise fall back to local figures
        if merged.figures.isEmpty && !local.figures.isEmpty {
            merged.figures = local.figures
        }
        // Keep authoritative backend answer & solution; fall back to local only if backend lacks them
        if (merged.answerSummary ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.answerSummary = local.answerSummary
        }
        if (merged.solution ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.solution = local.solution
        }

        // Preserve kid's original handwritten photo & page coordinates from local scan!
        if let raw = local.rawCropAssetPath, !raw.isEmpty {
            merged.rawCropAssetPath = raw
        }
        if let page = local.preprocessedPagePath, !page.isEmpty {
            merged.preprocessedPagePath = page
        }
        if merged.questionBounds == nil {
            merged.questionBounds = local.questionBounds
        }
        if merged.continuationBounds == nil {
            merged.continuationBounds = local.continuationBounds
        }

        // Merge practice & mastery history without losing either side's progress
        merged.wrongCount = max(remote.wrongCount, local.wrongCount)
        merged.practiceCount = max(remote.practiceCount, local.practiceCount)
        if merged.answerMarks.isEmpty && !local.answerMarks.isEmpty {
            merged.answerMarks = local.answerMarks
        }
        if (merged.mistakeReason ?? "").isEmpty, let reason = local.mistakeReason, !reason.isEmpty {
            merged.mistakeReason = reason
        }
        for tag in local.tags where !merged.tags.contains(tag) {
            merged.tags.append(tag)
        }
        if remote.latestGradingStatus == nil && local.latestGradingStatus != nil {
            merged.latestGradingStatus = local.latestGradingStatus
        } else if local.updatedAt > remote.updatedAt, let localGrade = local.latestGradingStatus {
            merged.latestGradingStatus = localGrade
        }
        if remote.masteryStatus == .normal && local.masteryStatus != .normal {
            merged.masteryStatus = local.masteryStatus
        } else if local.updatedAt > remote.updatedAt && local.masteryStatus != .normal {
            merged.masteryStatus = local.masteryStatus
        }
        if local.updatedAt > merged.updatedAt {
            merged.updatedAt = local.updatedAt
        }
        return merged
    }

    /// Enriches platform workbook questions with active backend `math_mistakes` entries:
    /// - Whole-question links (`questionId != nil && subNumber == 0`) update the matching row in place (no duplicate cards).
    /// - Sub-question links (`subNumber > 0`) and manual entries (`questionId == nil`) append as distinct `mm:<id>` entries.
    public static func mergeMathMistakes(
        into questions: [ExamBankQuestion],
        mistakes: [ExamPlatformMathMistake]
    ) -> [ExamBankQuestion] {
        guard !mistakes.isEmpty else { return questions }
        var result = questions
        var indexById: [String: Int] = [:]
        for (idx, q) in result.enumerated() {
            indexById[q.id] = idx
        }

        func mastery(from level: Int?) -> ExamMasteryStatus {
            switch level ?? 0 {
            case 3...: return .mastered
            case 1...2: return .reviewing
            default: return .wrongActive
            }
        }

        func grading(from level: Int?) -> ExamGradingStatus {
            (level ?? 0) >= 3 ? .correct : .wrong
        }

        func reasonString(from list: [String]?) -> String? {
            let joined = (list ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "、")
            return joined.isEmpty ? nil : joined
        }

        for m in mistakes {
            let subNo = m.subNumber ?? 0
            let nextMastery = mastery(from: m.mastery)
            let nextGrading = grading(from: m.mastery)
            let nextReason = reasonString(from: m.reasons)
            let nextTags = (m.tags ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let nextWrong = max(1, m.wrongCount ?? 1)
            let createdDate = m.createdAt.map { Date(timeIntervalSince1970: Double($0) / 1000.0) } ?? Date()

            if let qid = m.questionId, !qid.isEmpty, subNo == 0, let idx = indexById[qid] {
                var q = result[idx]
                q.masteryStatus = nextMastery
                q.latestGradingStatus = nextGrading
                q.wrongCount = max(q.wrongCount, nextWrong)
                if let nextReason { q.mistakeReason = nextReason }
                if let ans = m.answer?.trimmingCharacters(in: .whitespacesAndNewlines), !ans.isEmpty {
                    q.answerSummary = ans
                }
                if let sol = m.solution?.trimmingCharacters(in: .whitespacesAndNewlines), !sol.isEmpty {
                    q.solution = sol
                }
                if let shot = m.answerShotAssetPath, !shot.isEmpty, (q.rawCropAssetPath ?? "").isEmpty {
                    q.rawCropAssetPath = shot
                }
                for tag in nextTags where !q.tags.contains(tag) {
                    q.tags.append(tag)
                }
                if q.updatedAt < createdDate { q.updatedAt = createdDate }
                result[idx] = q
                continue
            }

            let sourceTitle: String = {
                if let sheetTitle = m.sheetTitle, !sheetTitle.isEmpty { return sheetTitle }
                let parts = [m.source ?? "", m.pageNo.flatMap { $0 > 0 ? "p\($0)" : nil } ?? ""].filter { !$0.isEmpty }
                return parts.isEmpty ? (m.topic ?? "数学错题本") : parts.joined(separator: " · ")
            }()
            let figs: [ExamBankFigureAsset] = (m.figureAssetPaths ?? []).enumerated().map { idx, path in
                ExamBankFigureAsset(
                    id: "\(m.id)_fig_\(idx)",
                    box: ExamNormalizedBox(x1: 0, y1: 0, x2: 1, y2: 1),
                    cleanAssetPath: path
                )
            }
            let effectiveAnswer = m.answer?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveSolution = m.solution?.trimmingCharacters(in: .whitespacesAndNewlines)
            let synthetic = ExamBankQuestion(
                id: "mm:\(m.id)",
                sheetId: m.sheetId ?? "math_mistakes",
                sheetTitle: sourceTitle,
                examDate: "",
                orderIndex: m.pageNo ?? 0,
                displayNumber: m.questionNo ?? "",
                subject: m.subject.isEmpty ? "数学" : m.subject,
                gradeStage: (m.grade ?? "") + (m.term ?? ""),
                questionType: m.questionType ?? "题目",
                stem: m.question,
                options: [],
                rawCropAssetPath: m.answerShotAssetPath,
                figures: figs,
                answerSummary: effectiveAnswer?.isEmpty == false ? effectiveAnswer : nil,
                solution: effectiveSolution?.isEmpty == false ? effectiveSolution : effectiveAnswer,
                figureDHashes: [],
                latestGradingStatus: nextGrading,
                answerMarks: [],
                masteryStatus: nextMastery,
                wrongCount: nextWrong,
                practiceCount: m.reviewCount ?? 0,
                mistakeReason: nextReason,
                tags: nextTags,
                userEdited: false,
                revision: 1,
                sourceKind: m.questionId == nil ? .studentScan : .workbookCanonical,
                bookId: m.bookId,
                bookNodeId: m.bookNodeId,
                difficultyTier: m.difficultyTier,
                questionTypeCode: m.questionTypeCode,
                questionTypeLabel: m.questionType,
                remoteQuestionId: m.questionId,
                localQuestionId: nil,
                matchedCanonicalWorkbook: m.questionId != nil,
                createdAt: createdDate,
                updatedAt: createdDate,
                attempts: []
            )
            result.append(synthetic)
        }
        return result
    }

    /// Computes aggregate stats for the unified bank list (matching `ExamBankStats`).
    public static func computeStats(for questions: [ExamBankQuestion]) -> ExamBankStats {
        var wrongActive = 0
        var correct = 0
        var ungraded = 0
        var mastered = 0
        var sheetIds: Set<String> = []
        var subjects: Set<String> = []

        for q in questions {
            sheetIds.insert(q.sheetId)
            let subj = q.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            if !subj.isEmpty { subjects.insert(subj) }

            if q.masteryStatus == .mastered {
                mastered += 1
            }
            if q.masteryStatus == .wrongActive || q.masteryStatus == .reviewing || q.latestGradingStatus == .wrong {
                wrongActive += 1
            } else if q.latestGradingStatus == .correct {
                correct += 1
            } else {
                ungraded += 1
            }
        }

        return ExamBankStats(
            totalQuestions: questions.count,
            wrongActiveCount: wrongActive,
            correctCount: correct,
            ungradedCount: ungraded,
            masteredCount: mastered,
            sheetCount: sheetIds.count,
            subjects: subjects.sorted()
        )
    }

    /// Filters unified questions by status, subject, chapter/node, knowledge point subtree, question type, and keyword.
    public static func filter(
        questions: [ExamBankQuestion],
        using filter: ExamBankFilter,
        nodes: [ExamPlatformBookNode] = [],
        taxonomyNodes: [ExamPlatformTaxonomyNode] = []
    ) -> [ExamBankQuestion] {
        // Expand selected chapter node to include its child section nodes
        var matchingNodeIds: Set<String>?
        if let nodeId = filter.bookNodeId, !nodeId.isEmpty {
            var ids: Set<String> = [nodeId]
            var frontier = [nodeId]
            while !frontier.isEmpty {
                let current = frontier.removeFirst()
                for n in nodes where n.parentId == current && ids.insert(n.id).inserted {
                    frontier.append(n.id)
                }
            }
            matchingNodeIds = ids
        }

        // Expand selected knowledge point to include descendants
        var matchingKPIds: Set<String>?
        if let kpId = filter.knowledgePointId, !kpId.isEmpty {
            var ids: Set<String> = [kpId]
            var frontier = [kpId]
            while !frontier.isEmpty {
                let current = frontier.removeFirst()
                for n in taxonomyNodes where n.parentId == current && ids.insert(n.id).inserted {
                    frontier.append(n.id)
                }
            }
            matchingKPIds = ids
        }

        let needle = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return questions.filter { q in
            switch filter.gradingFilter {
            case .all:
                break
            case .wrongActive:
                let isWrong = q.masteryStatus == .wrongActive
                    || q.masteryStatus == .reviewing
                    || q.latestGradingStatus == .wrong
                if !isWrong { return false }
            case .ungraded:
                let isUngraded = q.latestGradingStatus == nil || q.latestGradingStatus == .pending || q.latestGradingStatus == .unanswered
                if !isUngraded || q.masteryStatus == .wrongActive || q.masteryStatus == .mastered { return false }
            case .correct:
                if q.latestGradingStatus != .correct { return false }
            case .mastered:
                if q.masteryStatus != .mastered { return false }
            }

            if let subj = filter.subject, !subj.isEmpty, q.subject != subj {
                return false
            }
            if let bookId = filter.bookId, !bookId.isEmpty, q.bookId != bookId {
                return false
            }
            if let nodeIds = matchingNodeIds {
                guard let qNode = q.bookNodeId, nodeIds.contains(qNode) else { return false }
            }
            if let kpIds = matchingKPIds {
                let hasKP = q.knowledgePoints.contains { kpIds.contains($0.id) }
                if !hasKP { return false }
            }
            if let typeCode = filter.questionTypeCode, !typeCode.isEmpty {
                if q.questionTypeCode != typeCode && q.questionType != typeCode {
                    return false
                }
            }
            if let tier = filter.difficultyTier, q.difficultyTier != tier {
                return false
            }
            if !needle.isEmpty {
                let inStem = q.stem.lowercased().contains(needle)
                let inSol = (q.solution ?? "").lowercased().contains(needle)
                let inAns = (q.answerSummary ?? "").lowercased().contains(needle)
                let inTitle = q.sheetTitle.lowercased().contains(needle)
                let inKP = q.knowledgePoints.contains { $0.name.lowercased().contains(needle) }
                if !(inStem || inSol || inAns || inTitle || inKP) {
                    return false
                }
            }
            return true
        }
    }
}
