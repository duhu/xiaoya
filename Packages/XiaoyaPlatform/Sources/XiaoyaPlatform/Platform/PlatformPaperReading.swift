import Foundation

// MARK: - Unified Learning Resources & Paper-Guided Reading Wire Models (v2)

public struct PlatformResourcePDFSummary: Codable, Equatable, Sendable {
    public let filename: String
    public let pageCount: Int
    public let byteSize: Int
    public let revision: String
    public let previewAllowed: Bool?

    public init(
        filename: String,
        pageCount: Int,
        byteSize: Int = 0,
        revision: String,
        previewAllowed: Bool? = nil
    ) {
        self.filename = filename
        self.pageCount = pageCount
        self.byteSize = byteSize
        self.revision = revision
        self.previewAllowed = previewAllowed
    }
}

public struct PlatformResourceMediaSummary: Codable, Equatable, Sendable {
    public let lessonCount: Int
    public let imageCount: Int
    public let audioCount: Int
    public let videoCount: Int

    public init(lessonCount: Int = 0, imageCount: Int = 0, audioCount: Int = 0, videoCount: Int = 0) {
        self.lessonCount = lessonCount
        self.imageCount = imageCount
        self.audioCount = audioCount
        self.videoCount = videoCount
    }
}

public struct PlatformLearningLibraryFacets: Codable, Equatable, Sendable {
    public let subjects: [String]
    public let folders: [String]

    public init(subjects: [String] = [], folders: [String] = []) {
        self.subjects = subjects
        self.folders = folders
    }
}

public struct PlatformLearningResourceItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let author: String
    public let gradeTerm: String
    public let description: String
    public let resourceType: String
    public let readingMode: String
    public let allowFullPreview: Bool
    public let subject: String
    public let folder: String
    public let editionLabel: String
    public let chapterCount: Int
    public let itemCount: Int
    public let lessonCount: Int
    public let originalPDF: PlatformResourcePDFSummary?
    public let mediaSummary: PlatformResourceMediaSummary?
    public let updatedAt: Int?

    public var isPaperGuided: Bool {
        resourceType == "book" && readingMode == "paper_guided"
    }

    public var isChapterBook: Bool {
        resourceType == "book" && readingMode != "paper_guided"
    }

    public init(
        id: String,
        title: String,
        author: String = "",
        gradeTerm: String = "",
        description: String = "",
        resourceType: String = "book",
        readingMode: String = "chapter",
        allowFullPreview: Bool = true,
        subject: String = "",
        folder: String = "",
        editionLabel: String = "",
        chapterCount: Int = 0,
        itemCount: Int = 0,
        lessonCount: Int = 0,
        originalPDF: PlatformResourcePDFSummary? = nil,
        mediaSummary: PlatformResourceMediaSummary? = nil,
        updatedAt: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.gradeTerm = gradeTerm
        self.description = description
        self.resourceType = resourceType
        self.readingMode = readingMode
        self.allowFullPreview = allowFullPreview
        self.subject = subject
        self.folder = folder
        self.editionLabel = editionLabel
        self.chapterCount = chapterCount
        self.itemCount = itemCount
        self.lessonCount = lessonCount
        self.originalPDF = originalPDF
        self.mediaSummary = mediaSummary
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, author, gradeTerm, description, resourceType, readingMode
        case allowFullPreview, subject, folder, editionLabel, chapterCount, itemCount
        case lessonCount, originalPDF, mediaSummary, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        gradeTerm = try c.decodeIfPresent(String.self, forKey: .gradeTerm) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        resourceType = try c.decodeIfPresent(String.self, forKey: .resourceType) ?? "book"
        readingMode = try c.decodeIfPresent(String.self, forKey: .readingMode) ?? "chapter"
        allowFullPreview = try c.decodeIfPresent(Bool.self, forKey: .allowFullPreview) ?? true
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? ""
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
        editionLabel = try c.decodeIfPresent(String.self, forKey: .editionLabel) ?? ""
        chapterCount = try c.decodeIfPresent(Int.self, forKey: .chapterCount) ?? 0
        itemCount = try c.decodeIfPresent(Int.self, forKey: .itemCount) ?? 0
        lessonCount = try c.decodeIfPresent(Int.self, forKey: .lessonCount) ?? 0
        originalPDF = try c.decodeIfPresent(PlatformResourcePDFSummary.self, forKey: .originalPDF)
        mediaSummary = try c.decodeIfPresent(PlatformResourceMediaSummary.self, forKey: .mediaSummary)
        updatedAt = try c.decodeIfPresent(Int.self, forKey: .updatedAt)
    }
}

public struct PlatformLearningLibraryResponse: Codable, Equatable, Sendable {
    public let books: [PlatformLearningResourceItem]
    public let facets: PlatformLearningLibraryFacets

    public init(books: [PlatformLearningResourceItem] = [], facets: PlatformLearningLibraryFacets = .init()) {
        self.books = books
        self.facets = facets
    }

    private enum CodingKeys: String, CodingKey { case books, facets }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        books = try c.decodeIfPresent([PlatformLearningResourceItem].self, forKey: .books) ?? []
        facets = try c.decodeIfPresent(PlatformLearningLibraryFacets.self, forKey: .facets) ?? .init()
    }
}

public struct PlatformResourceHeader: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let author: String
    public let gradeTerm: String
    public let description: String
    public let resourceType: String
    public let readingMode: String
    public let allowFullPreview: Bool
    public let subject: String
    public let folder: String
    public let externalKey: String
    public let editionLabel: String
    public let bodyPageStart: Int?
    public let bodyPageEnd: Int?
    public let defaultEstimatedMinutes: Int
    public let reviewMaxQuestions: Int
    public let reviewMaxWords: Int
    public let annotationReminder: Bool
    public let originalPDF: PlatformResourcePDFSummary?

    public init(
        id: String,
        title: String,
        author: String = "",
        gradeTerm: String = "",
        description: String = "",
        resourceType: String = "book",
        readingMode: String = "paper_guided",
        allowFullPreview: Bool = true,
        subject: String = "",
        folder: String = "",
        externalKey: String = "",
        editionLabel: String = "",
        bodyPageStart: Int? = nil,
        bodyPageEnd: Int? = nil,
        defaultEstimatedMinutes: Int = 20,
        reviewMaxQuestions: Int = 2,
        reviewMaxWords: Int = 2,
        annotationReminder: Bool = true,
        originalPDF: PlatformResourcePDFSummary? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.gradeTerm = gradeTerm
        self.description = description
        self.resourceType = resourceType
        self.readingMode = readingMode
        self.allowFullPreview = allowFullPreview
        self.subject = subject
        self.folder = folder
        self.externalKey = externalKey
        self.editionLabel = editionLabel
        self.bodyPageStart = bodyPageStart
        self.bodyPageEnd = bodyPageEnd
        self.defaultEstimatedMinutes = defaultEstimatedMinutes
        self.reviewMaxQuestions = reviewMaxQuestions
        self.reviewMaxWords = reviewMaxWords
        self.annotationReminder = annotationReminder
        self.originalPDF = originalPDF
    }
}

public struct PlatformLessonPart: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let type: String
    public let pageStart: Int
    public let pageEnd: Int
    public let timeOffsetSeconds: Int
    public let hint: String

    public var typeDisplayName: String {
        switch type {
        case "intro": return "导读"
        case "guided": return "带读"
        case "self": return "自读"
        case "preview": return "预读"
        default: return type
        }
    }

    public var pageRangeText: String {
        pageStart == pageEnd ? "第 \(pageStart) 页" : "第 \(pageStart)–\(pageEnd) 页"
    }

    public init(
        id: String,
        type: String,
        pageStart: Int,
        pageEnd: Int,
        timeOffsetSeconds: Int = 0,
        hint: String = ""
    ) {
        self.id = id
        self.type = type
        self.pageStart = pageStart
        self.pageEnd = pageEnd
        self.timeOffsetSeconds = timeOffsetSeconds
        self.hint = hint
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, pageStart, pageEnd, timeOffsetSeconds, hint
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "guided"
        pageStart = try c.decode(Int.self, forKey: .pageStart)
        pageEnd = try c.decode(Int.self, forKey: .pageEnd)
        timeOffsetSeconds = try c.decodeIfPresent(Int.self, forKey: .timeOffsetSeconds) ?? 0
        hint = try c.decodeIfPresent(String.self, forKey: .hint) ?? ""
    }
}

public struct PlatformResourceUnit: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let bookId: String
    public let itemKind: String
    public let itemNo: Int
    public let lessonNo: Int?
    public let title: String
    public let durationSeconds: Int
    public let summary: String
    public let parts: [PlatformLessonPart]
    public let file: PlatformReadingMediaInfo?
    public let audio: PlatformReadingMediaInfo?
    public let video: PlatformReadingMediaInfo?

    public init(
        id: String,
        bookId: String,
        itemKind: String,
        itemNo: Int,
        lessonNo: Int? = nil,
        title: String,
        durationSeconds: Int = 0,
        summary: String = "",
        parts: [PlatformLessonPart] = [],
        file: PlatformReadingMediaInfo? = nil,
        audio: PlatformReadingMediaInfo? = nil,
        video: PlatformReadingMediaInfo? = nil
    ) {
        self.id = id
        self.bookId = bookId
        self.itemKind = itemKind
        self.itemNo = itemNo
        self.lessonNo = lessonNo
        self.title = title
        self.durationSeconds = durationSeconds
        self.summary = summary
        self.parts = parts
        self.file = file
        self.audio = audio
        self.video = video
    }

    private enum CodingKeys: String, CodingKey {
        case id, bookId, itemKind, itemNo, lessonNo, title, durationSeconds, summary, parts, file, audio, video
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bookId = try c.decodeIfPresent(String.self, forKey: .bookId) ?? ""
        itemKind = try c.decode(String.self, forKey: .itemKind)
        itemNo = try c.decode(Int.self, forKey: .itemNo)
        lessonNo = try c.decodeIfPresent(Int.self, forKey: .lessonNo)
        title = try c.decode(String.self, forKey: .title)
        durationSeconds = try c.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        parts = try c.decodeIfPresent([PlatformLessonPart].self, forKey: .parts) ?? []
        file = try c.decodeIfPresent(PlatformReadingMediaInfo.self, forKey: .file)
        audio = try c.decodeIfPresent(PlatformReadingMediaInfo.self, forKey: .audio)
        video = try c.decodeIfPresent(PlatformReadingMediaInfo.self, forKey: .video)
    }
}

public struct PlatformPaperBookmark: Codable, Equatable, Sendable {
    public let page: Int
    public let note: String
    public let logId: String?
    public let createdAt: Int?

    public init(page: Int, note: String = "", logId: String? = nil, createdAt: Int? = nil) {
        self.page = page
        self.note = note
        self.logId = logId
        self.createdAt = createdAt
    }
}

public struct PlatformPaperGap: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(lessonItemId)-\(partId)" }
    public let lessonItemId: String
    public let lessonNo: Int
    public let lessonTitle: String
    public let partId: String
    public let partType: String
    public let pageStart: Int
    public let pageEnd: Int
    public let missingPages: [Int]
    public let missingRangeText: String
}

public struct PlatformPaperSourcePage: Codable, Hashable, Sendable {
    public let printed: Int
    public let pdf: Int

    public init(printed: Int, pdf: Int) {
        self.printed = printed
        self.pdf = pdf
    }
}

public struct PlatformPaperQuestion: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let pageStart: Int
    public let pageEnd: Int
    public let predictUntilPage: Int?
    public let type: String
    public let prompt: String
    public let options: [String]
    public let correctIndex: Int?
    public let explanation: String?
    public let excerpt: String?
    public let sourcePages: [PlatformPaperSourcePage]?

    public var isPrediction: Bool { predictUntilPage != nil }

    public init(
        id: String,
        pageStart: Int,
        pageEnd: Int,
        predictUntilPage: Int? = nil,
        type: String = "single_choice",
        prompt: String,
        options: [String],
        correctIndex: Int? = nil,
        explanation: String? = nil,
        excerpt: String? = nil,
        sourcePages: [PlatformPaperSourcePage]? = nil
    ) {
        self.id = id
        self.pageStart = pageStart
        self.pageEnd = pageEnd
        self.predictUntilPage = predictUntilPage
        self.type = type
        self.prompt = prompt
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.excerpt = excerpt
        self.sourcePages = sourcePages
    }
}

public struct PlatformPaperWord: Codable, Equatable, Sendable, Identifiable {
    public var id: String { rawId ?? text }
    public let rawId: String?
    public let pageStart: Int?
    public let pageEnd: Int?
    public let text: String
    public let pinyin: String
    public let kind: String
    public let meaning: String
    public let example: String
    public var inWordBank: Bool

    private enum CodingKeys: String, CodingKey {
        case rawId = "id"
        case pageStart, pageEnd, text, pinyin, kind, meaning, example, inWordBank
    }

    public init(
        rawId: String? = nil,
        pageStart: Int? = nil,
        pageEnd: Int? = nil,
        text: String,
        pinyin: String = "",
        kind: String = "vocab",
        meaning: String = "",
        example: String = "",
        inWordBank: Bool = false
    ) {
        self.rawId = rawId
        self.pageStart = pageStart
        self.pageEnd = pageEnd
        self.text = text
        self.pinyin = pinyin
        self.kind = kind
        self.meaning = meaning
        self.example = example
        self.inWordBank = inWordBank
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rawId = try c.decodeIfPresent(String.self, forKey: .rawId)
        pageStart = try c.decodeIfPresent(Int.self, forKey: .pageStart)
        pageEnd = try c.decodeIfPresent(Int.self, forKey: .pageEnd)
        text = try c.decode(String.self, forKey: .text)
        pinyin = try c.decodeIfPresent(String.self, forKey: .pinyin) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "vocab"
        meaning = try c.decodeIfPresent(String.self, forKey: .meaning) ?? ""
        example = try c.decodeIfPresent(String.self, forKey: .example) ?? ""
        inWordBank = try c.decodeIfPresent(Bool.self, forKey: .inWordBank) ?? false
    }
}

public struct PlatformPaperSnapshot: Codable, Equatable, Sendable {
    public let questions: [PlatformPaperQuestion]
    public var words: [PlatformPaperWord]
    public let annotationHint: String

    public init(questions: [PlatformPaperQuestion] = [], words: [PlatformPaperWord] = [], annotationHint: String = "") {
        self.questions = questions
        self.words = words
        self.annotationHint = annotationHint
    }
}

public struct PlatformPaperAnswerRecord: Codable, Equatable, Sendable {
    public let questionId: String
    public let selectedIndex: Int
    public let isCorrect: Bool
}

public struct PlatformPaperLog: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let bookId: String
    public let bookTitle: String?
    public let lessonItemId: String?
    public let scheduleId: String?
    public let logDay: String
    public let mode: String
    public let pages: [Int]
    public let pageRangeText: String
    public let repeatPageCount: Int
    public let usedAudio: Bool
    public let usedVideo: Bool
    public let durationSeconds: Int
    public let bookmarkPage: Int?
    public let bookmarkNote: String
    public let pdfRevision: String?
    public var snapshot: PlatformPaperSnapshot
    public let reviewStatus: String
    public let answers: [PlatformPaperAnswerRecord]
    public let totalQuestions: Int
    public let correctCount: Int
    public let addedWords: [String]
    public let completedSchedule: Bool
    public let reviewedAt: Int?
    public let createdAt: Int
    public let updatedAt: Int

    public var isPendingReview: Bool { reviewStatus == "pending_review" }
    public var isReviewed: Bool { reviewStatus == "completed" }
}

public struct PlatformPaperBookProgress: Codable, Equatable, Sendable {
    public let bookId: String
    public let coveredPages: [Int]
    public let coveredPageCount: Int
    public let coveredRangeText: String
    public let maxCoveredPage: Int
    public let bodyPageStart: Int?
    public let bodyPageEnd: Int?
    public let bodyTotalPages: Int
    public let bodyCoveredCount: Int
    public let totalRepeatReads: Int
    public let logCount: Int
    public let uncoveredGaps: [PlatformPaperGap]
    public let activeBookmark: PlatformPaperBookmark?
    public let pendingReviewLogs: [PlatformPaperLog]
    public let recentLogs: [PlatformPaperLog]
}

public struct PlatformPaperScheduleItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let bookId: String
    public let bookTitle: String
    public let lessonItemId: String?
    public let lessonNo: Int?
    public let lessonTitle: String
    public let scheduledDay: String
    public let targetPartIds: [String]
    public let targetPageRange: String
    public let estimatedMinutes: Int
    public let status: String
    public let taskId: String
    public let completedAt: Int?
    public let book: PlatformResourceHeader?
    public let lesson: PlatformResourceUnit?
    public let activeBookmark: PlatformPaperBookmark?
    public let coveredPages: [Int]?
    public let coveredRangeText: String?
    public let logs: [PlatformPaperLog]?

    public var isCompleted: Bool { status == "completed" }
}

public struct PlatformLearningResourceDetailResponse: Decodable, Equatable, Sendable {
    public let resource: PlatformResourceHeader
    public let originalPDF: PlatformResourcePDFSummary?
    public let items: [PlatformResourceUnit]
    public let lessons: [PlatformResourceUnit]?
    public let progress: PlatformPaperBookProgress?
    public let schedules: [PlatformPaperScheduleItem]?
    public let chapters: [PlatformReadingChapterSummary]?
}

public struct PlatformPaperTodayResponse: Codable, Equatable, Sendable {
    public let day: String
    public let scheduled: Bool
    public let schedules: [PlatformPaperScheduleItem]
    public let pendingReviewLogs: [PlatformPaperLog]
    public let upcoming: [PlatformPaperScheduleItem]
}

public struct PlatformPaperLogCreateRequest: Codable, Equatable, Sendable {
    public let logId: String
    public let day: String
    public let bookId: String
    public let lessonItemId: String?
    public let scheduleId: String?
    public let pages: [Int]
    public let mode: String
    public let usedAudio: Bool
    public let usedVideo: Bool
    public let durationSeconds: Int
    public let bookmarkPage: Int?
    public let bookmarkNote: String?
    public let clearBookmark: Bool

    public init(
        logId: String,
        day: String,
        bookId: String,
        lessonItemId: String? = nil,
        scheduleId: String? = nil,
        pages: [Int],
        mode: String = "guided",
        usedAudio: Bool = false,
        usedVideo: Bool = false,
        durationSeconds: Int = 0,
        bookmarkPage: Int? = nil,
        bookmarkNote: String? = nil,
        clearBookmark: Bool = false
    ) {
        self.logId = logId
        self.day = day
        self.bookId = bookId
        self.lessonItemId = lessonItemId
        self.scheduleId = scheduleId
        self.pages = pages
        self.mode = mode
        self.usedAudio = usedAudio
        self.usedVideo = usedVideo
        self.durationSeconds = durationSeconds
        self.bookmarkPage = bookmarkPage
        self.bookmarkNote = bookmarkNote
        self.clearBookmark = clearBookmark
    }
}

public struct PlatformPaperLogCreateResponse: Codable, Equatable, Sendable {
    public let log: PlatformPaperLog
    public let idempotent: Bool
}

public struct PlatformPaperAnswerInput: Codable, Equatable, Sendable {
    public let questionId: String
    public let selectedIndex: Int

    public init(questionId: String, selectedIndex: Int) {
        self.questionId = questionId
        self.selectedIndex = selectedIndex
    }
}

public struct PlatformPaperReviewSubmitRequest: Codable, Equatable, Sendable {
    public let submitId: String
    public let answers: [PlatformPaperAnswerInput]
    public let addedWords: [String]
    public let completeSchedule: Bool

    public init(
        submitId: String,
        answers: [PlatformPaperAnswerInput],
        addedWords: [String] = [],
        completeSchedule: Bool
    ) {
        self.submitId = submitId
        self.answers = answers
        self.addedWords = addedWords
        self.completeSchedule = completeSchedule
    }
}

public struct PlatformPaperReviewSubmitResponse: Codable, Equatable, Sendable {
    public let log: PlatformPaperLog
    public let idempotent: Bool
    public let growthReward: PlatformReadingGrowthReward
    public let homeworkCompleted: Bool
    public let bonusGranted: PlatformReadingBonusGranted?
}

// MARK: - PlatformPairingClient v2 Learning Resources & Paper Reading APIs

extension PlatformPairingClient {
    public func fetchLearningResources(
        resourceType: String? = nil,
        subject: String? = nil,
        folder: String? = nil
    ) async throws -> PlatformLearningLibraryResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/library")
        var query: [URLQueryItem] = []
        if let resourceType, !resourceType.isEmpty { query.append(.init(name: "resourceType", value: resourceType)) }
        if let subject, !subject.isEmpty { query.append(.init(name: "subject", value: subject)) }
        if let folder, !folder.isEmpty { query.append(.init(name: "folder", value: folder)) }
        if !query.isEmpty { req.url = req.url?.appending(queryItems: query) }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformLearningLibraryResponse.self, from: data)
    }

    public func fetchLearningResourceDetail(bookId: String) async throws -> PlatformLearningResourceDetailResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/resources/\(bookId)")
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformLearningResourceDetailResponse.self, from: data)
    }

    public func fetchPaperReadingToday(day: String? = nil, taskId: String? = nil) async throws -> PlatformPaperTodayResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/paper/today")
        var query: [URLQueryItem] = []
        if let day, !day.isEmpty { query.append(.init(name: "date", value: day)) }
        if let taskId, !taskId.isEmpty { query.append(.init(name: "taskId", value: taskId)) }
        if !query.isEmpty { req.url = req.url?.appending(queryItems: query) }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformPaperTodayResponse.self, from: data)
    }

    public func createPaperReadingLog(
        _ payload: PlatformPaperLogCreateRequest
    ) async throws -> PlatformPaperLogCreateResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/paper/logs")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformPaperLogCreateResponse.self, from: data)
    }

    public func submitPaperReadingReview(
        logId: String,
        request payload: PlatformPaperReviewSubmitRequest
    ) async throws -> PlatformPaperReviewSubmitResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/paper/logs/\(logId)/review")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformPaperReviewSubmitResponse.self, from: data)
    }

    /// Downloads (or returns locally cached) full original PDF file for native PDFKit reading.
    /// Backend strictly enforces `allowFullPreview == true` (returning 403 otherwise).
    public func fetchBookPDFFile(
        bookId: String,
        revision: String? = nil,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> URL {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }

        let cacheDir = XiaoyaAppEnvironment.cachesDirectory
            .appendingPathComponent("ReadingPDFs", isDirectory: true)
        let fm = FileManager.default
        let safeBook = Self.sanitizePDFCacheComponent(bookId)

        if let revision, !revision.isEmpty {
            let safeRev = Self.sanitizePDFCacheComponent(revision)
            let cachedURL = cacheDir.appendingPathComponent("\(safeBook)_\(safeRev).pdf")
            if Self.isValidCachedPDF(at: cachedURL) {
                try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: cachedURL.path)
                return cachedURL
            }
        }

        var req = binding.request(path: "reading/pdf")
        var query = [URLQueryItem(name: "bookId", value: bookId)]
        if let revision, !revision.isEmpty {
            query.append(.init(name: "revision", value: revision))
        }
        req.url = req.url?.appending(queryItems: query)

        let (tempURL, response) = try await performDownloadRequest(req, onProgress: onProgress)
        defer { try? fm.removeItem(at: tempURL) }

        guard response.statusCode == 200 else {
            let errData = (try? Data(contentsOf: tempURL)).map { $0.prefix(8192) } ?? Data()
            let err = Self.decodeError(Data(errData))
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }

        guard try deviceBinding() == binding,
              response.mimeType == "application/pdf",
              Self.isValidCachedPDF(at: tempURL) else {
            throw PlatformPairingError.invalidResponse
        }

        let headerRev = response.value(forHTTPHeaderField: "X-PDF-Revision")
        let effectiveRev = Self.sanitizePDFCacheComponent(
            (headerRev?.isEmpty == false ? headerRev : nil) ?? revision ?? UUID().uuidString
        )

        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let destination = cacheDir.appendingPathComponent("\(safeBook)_\(effectiveRev).pdf")

        // Remove stale revisions for this book before placing the new revision.
        if let existing = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
            let prefix = "\(safeBook)_"
            for url in existing where url.lastPathComponent.hasPrefix(prefix) && url != destination {
                try? fm.removeItem(at: url)
            }
        }

        try Self.placeCachedPDFAtomically(from: tempURL, to: destination)
        Self.prunePDFCacheDirectory(cacheDir, maxFiles: 12, maxTotalBytes: 450 * 1024 * 1024)
        return destination
    }

    static func placeCachedPDFAtomically(from tempURL: URL, to destination: URL) throws {
        let fm = FileManager.default
        let dir = destination.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let stagedURL = dir.appendingPathComponent(".staging-\(UUID().uuidString).pdf")
        defer { try? fm.removeItem(at: stagedURL) }

        try fm.moveItem(at: tempURL, to: stagedURL)
        try? fm.setAttributes([.posixPermissions: 0o600, .modificationDate: Date()], ofItemAtPath: stagedURL.path)

        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: stagedURL)
        } else {
            do {
                try fm.moveItem(at: stagedURL, to: destination)
            } catch let err as NSError
                where err.domain == NSCocoaErrorDomain && err.code == CocoaError.fileWriteFileExists.rawValue {
                // Concurrent download placed the same revision first; atomically replace or reuse if already valid.
                if isValidCachedPDF(at: destination) {
                    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
                } else {
                    _ = try fm.replaceItemAt(destination, withItemAt: stagedURL)
                }
            }
        }
        try? fm.setAttributes([.posixPermissions: 0o600, .modificationDate: Date()], ofItemAtPath: destination.path)
    }

    static func sanitizePDFCacheComponent(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-"
        }
        let s = String(String.UnicodeScalarView(filtered))
        return s.isEmpty ? "unknown" : String(s.prefix(64))
    }

    static func isValidCachedPDF(at url: URL) -> Bool {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size > 8, size <= 200 * 1024 * 1024,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 5) else { return false }
        return header.starts(with: "%PDF-".utf8)
    }

    static func prunePDFCacheDirectory(_ dir: URL, maxFiles: Int, maxTotalBytes: Int64) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        struct Entry {
            let url: URL
            let modified: Date
            let size: Int64
        }

        var entries: [Entry] = items.compactMap { url in
            guard url.pathExtension.lowercased() == "pdf",
                  let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                return nil
            }
            return Entry(
                url: url,
                modified: vals.contentModificationDate ?? .distantPast,
                size: Int64(vals.fileSize ?? 0)
            )
        }
        entries.sort { $0.modified > $1.modified }

        var totalBytes: Int64 = 0
        for (idx, entry) in entries.enumerated() {
            if idx < maxFiles && totalBytes + entry.size <= maxTotalBytes {
                totalBytes += entry.size
            } else {
                try? fm.removeItem(at: entry.url)
            }
        }
    }

    public func fetchBookPreviewPDFPage(
        bookId: String,
        pdfPage: Int,
        revision: String? = nil
    ) async throws -> Data {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/page")
        var query = [
            URLQueryItem(name: "bookId", value: bookId),
            URLQueryItem(name: "pdf", value: String(pdfPage)),
        ]
        if let revision, !revision.isEmpty {
            query.append(.init(name: "revision", value: revision))
        }
        req.url = req.url?.appending(queryItems: query)
        let (data, response) = try await performRawRequest(req)
        guard response.statusCode == 200 else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        guard try deviceBinding() == binding, response.mimeType == "application/pdf",
              data.count <= 24 * 1024 * 1024, data.starts(with: "%PDF-".utf8) else {
            throw PlatformPairingError.invalidResponse
        }
        return data
    }

    public func fetchPaperLogQuestionPDFPage(
        logId: String,
        questionId: String,
        revision: String,
        pdfPage: Int
    ) async throws -> Data {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/page")
        req.url = req.url?.appending(queryItems: [
            URLQueryItem(name: "logId", value: logId),
            URLQueryItem(name: "questionId", value: questionId),
            URLQueryItem(name: "revision", value: revision),
            URLQueryItem(name: "pdf", value: String(pdfPage)),
        ])
        let (data, response) = try await performRawRequest(req)
        guard response.statusCode == 200 else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        guard try deviceBinding() == binding, response.mimeType == "application/pdf",
              data.count <= 24 * 1024 * 1024, data.starts(with: "%PDF-".utf8) else {
            throw PlatformPairingError.invalidResponse
        }
        return data
    }

    public func fetchReadingMediaData(_ relativeOrAbsolutePath: String) async throws -> Data {
        guard let url = resolveReadingMediaURL(relativeOrAbsolutePath) else {
            throw PlatformPairingError.invalidAddress
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode), data.count <= 32 * 1024 * 1024 else {
            let err = Self.decodeError(data)
            throw err
        }
        return data
    }
}
