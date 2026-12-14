import Foundation

// MARK: - Reading Library & Daily Reading Plan Wire Models

public struct PlatformReadingBookInfo: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let author: String
    public let gradeTerm: String
    public let chapterCount: Int?

    public init(id: String, title: String, author: String = "", gradeTerm: String = "", chapterCount: Int? = nil) {
        self.id = id
        self.title = title
        self.author = author
        self.gradeTerm = gradeTerm
        self.chapterCount = chapterCount
    }
}

public struct PlatformReadingMediaInfo: Codable, Equatable, Sendable {
    public let available: Bool
    public let url: String?
    public let mime: String?
    public let byteSize: Int?
    public let filename: String?

    public init(
        available: Bool,
        url: String? = nil,
        mime: String? = nil,
        byteSize: Int? = nil,
        filename: String? = nil
    ) {
        self.available = available
        self.url = url
        self.mime = mime
        self.byteSize = byteSize
        self.filename = filename
    }
}

public struct PlatformReadingWord: Codable, Equatable, Sendable, Identifiable {
    public var id: String { text }
    public let text: String
    public let pinyin: String
    public let kind: String
    public let meaning: String
    public let example: String
    public var inWordBank: Bool

    public init(
        text: String,
        pinyin: String = "",
        kind: String = "vocab",
        meaning: String = "",
        example: String = "",
        inWordBank: Bool = false
    ) {
        self.text = text
        self.pinyin = pinyin
        self.kind = kind
        self.meaning = meaning
        self.example = example
        self.inWordBank = inWordBank
    }

    public var kindDisplayName: String {
        switch kind {
        case "good_phrase": return "好词"
        case "idiom": return "成语"
        default: return "生字词"
        }
    }
}

public struct PlatformReadingQuestion: Codable, Equatable, Sendable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let type: String
    public let prompt: String
    public let options: [String]
    public let correctIndex: Int
    public let explanation: String
    public let excerpt: String

    public init(
        index: Int,
        type: String,
        prompt: String,
        options: [String],
        correctIndex: Int,
        explanation: String = "",
        excerpt: String = ""
    ) {
        self.index = index
        self.type = type
        self.prompt = prompt
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.excerpt = excerpt
    }

    public var isTrueFalse: Bool {
        type == "true_false"
    }
}

/// Version-bound references only. Paths and the full book never leave the family service.
public struct PlatformReadingSourcePage: Codable, Hashable, Sendable {
    public let questionIndex: Int
    public let printed: Int
    public let pdf: Int
    public let revision: String
}

public struct PlatformReadingChapter: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let chapterNo: Int
    public let title: String
    public let pageRange: String
    public let estimatedMinutes: Int
    public let summary: String
    public let excerpt: String
    public let audio: PlatformReadingMediaInfo
    public let video: PlatformReadingMediaInfo
    public var words: [PlatformReadingWord]
    public let questions: [PlatformReadingQuestion]
    public let sourcePages: [PlatformReadingSourcePage]?

    public init(
        id: String,
        chapterNo: Int,
        title: String,
        pageRange: String = "",
        estimatedMinutes: Int = 15,
        summary: String = "",
        excerpt: String = "",
        audio: PlatformReadingMediaInfo = PlatformReadingMediaInfo(available: false),
        video: PlatformReadingMediaInfo = PlatformReadingMediaInfo(available: false),
        words: [PlatformReadingWord] = [],
        questions: [PlatformReadingQuestion] = [],
        sourcePages: [PlatformReadingSourcePage]? = nil
    ) {
        self.id = id
        self.chapterNo = chapterNo
        self.title = title
        self.pageRange = pageRange
        self.estimatedMinutes = estimatedMinutes
        self.summary = summary
        self.excerpt = excerpt
        self.audio = audio
        self.video = video
        self.words = words
        self.questions = questions
        self.sourcePages = sourcePages
    }
}

public struct PlatformReadingSessionSummary: Codable, Equatable, Sendable {
    public let sessionId: String
    public let totalQuestions: Int
    public let correctCount: Int
    public let durationSeconds: Int
    public let completedAt: Int

    public init(
        sessionId: String,
        totalQuestions: Int,
        correctCount: Int,
        durationSeconds: Int,
        completedAt: Int
    ) {
        self.sessionId = sessionId
        self.totalQuestions = totalQuestions
        self.correctCount = correctCount
        self.durationSeconds = durationSeconds
        self.completedAt = completedAt
    }
}

public struct PlatformReadingUpcomingItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String { scheduleId }
    public let scheduleId: String
    public let scheduledDay: String
    public let bookTitle: String
    public let chapterNo: Int
    public let chapterTitle: String
    public let pageRange: String

    public init(
        scheduleId: String,
        scheduledDay: String,
        bookTitle: String,
        chapterNo: Int,
        chapterTitle: String,
        pageRange: String = ""
    ) {
        self.scheduleId = scheduleId
        self.scheduledDay = scheduledDay
        self.bookTitle = bookTitle
        self.chapterNo = chapterNo
        self.chapterTitle = chapterTitle
        self.pageRange = pageRange
    }
}

public struct PlatformReadingTodayResponse: Codable, Equatable, Sendable {
    public let day: String
    public let scheduled: Bool
    public let scheduleId: String?
    public let taskId: String?
    public let status: String?
    public let book: PlatformReadingBookInfo?
    public var chapter: PlatformReadingChapter?
    public let session: PlatformReadingSessionSummary?
    public let upcoming: [PlatformReadingUpcomingItem]

    /// Two assignments of the same chapter may be read on the same day.
    public var submissionID: String? {
        guard scheduled, !day.isEmpty, let scheduleId, let chapter else { return nil }
        return "rd-\(day)-\(scheduleId)-\(chapter.id)"
    }

    public init(
        day: String,
        scheduled: Bool,
        scheduleId: String? = nil,
        taskId: String? = nil,
        status: String? = nil,
        book: PlatformReadingBookInfo? = nil,
        chapter: PlatformReadingChapter? = nil,
        session: PlatformReadingSessionSummary? = nil,
        upcoming: [PlatformReadingUpcomingItem] = []
    ) {
        self.day = day
        self.scheduled = scheduled
        self.scheduleId = scheduleId
        self.taskId = taskId
        self.status = status
        self.book = book
        self.chapter = chapter
        self.session = session
        self.upcoming = upcoming
    }
}

public struct PlatformReadingAnswerInput: Codable, Equatable, Sendable {
    public let questionIndex: Int
    public let selectedIndex: Int
    public let isCorrect: Bool

    public init(questionIndex: Int, selectedIndex: Int, isCorrect: Bool) {
        self.questionIndex = questionIndex
        self.selectedIndex = selectedIndex
        self.isCorrect = isCorrect
    }
}

/// A draft never grades or submits on selection. The child must reach the check screen first.
public struct PlatformReadingQuizDraft: Equatable, Sendable {
    public let questions: [PlatformReadingQuestion]
    public private(set) var selections: [Int: Int] = [:]
    public private(set) var position = 0
    public private(set) var isChecking = false
    public private(set) var editingFromCheck = false

    public init(questions: [PlatformReadingQuestion] = []) {
        self.questions = questions
    }

    public var current: PlatformReadingQuestion? {
        questions.indices.contains(position) ? questions[position] : nil
    }

    public var canAdvance: Bool {
        guard let question = current else { return false }
        return !isChecking && selections[question.index] != nil
    }

    public var goesToCheck: Bool { editingFromCheck || position + 1 == questions.count }

    public mutating func choose(questionIndex: Int, optionIndex: Int) {
        guard !isChecking, let q = current, q.index == questionIndex,
              q.options.indices.contains(optionIndex) else { return }
        selections[q.index] = optionIndex
    }

    public mutating func advance() {
        guard canAdvance else { return }
        if goesToCheck {
            guard selections.count == questions.count else { return }
            isChecking = true
            editingFromCheck = false
        } else {
            position += 1
        }
    }

    public mutating func back() {
        if isChecking {
            isChecking = false
            position = max(questions.count - 1, 0)
        } else if editingFromCheck {
            editingFromCheck = false
            isChecking = true
        } else {
            position = max(0, position - 1)
        }
    }

    public mutating func edit(at index: Int) {
        guard isChecking, questions.indices.contains(index) else { return }
        position = index
        editingFromCheck = true
        isChecking = false
    }

    public var checkedAnswers: [PlatformReadingAnswerInput]? {
        guard isChecking, !questions.isEmpty, selections.count == questions.count else { return nil }
        return questions.compactMap { q in
            guard let selected = selections[q.index] else { return nil }
            return PlatformReadingAnswerInput(questionIndex: q.index, selectedIndex: selected,
                                              isCorrect: selected == q.correctIndex)
        }
    }
}

public struct PlatformReadingSessionRequest: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: String
    public let scheduleId: String?
    public let bookId: String
    public let chapterId: String
    public let usedAudio: Bool
    public let usedVideo: Bool
    public let durationSeconds: Int
    public let answers: [PlatformReadingAnswerInput]
    public let addedWords: [String]

    public init(
        sessionId: String,
        day: String,
        scheduleId: String?,
        bookId: String,
        chapterId: String,
        usedAudio: Bool,
        usedVideo: Bool,
        durationSeconds: Int,
        answers: [PlatformReadingAnswerInput],
        addedWords: [String]
    ) {
        self.sessionId = sessionId
        self.day = day
        self.scheduleId = scheduleId
        self.bookId = bookId
        self.chapterId = chapterId
        self.usedAudio = usedAudio
        self.usedVideo = usedVideo
        self.durationSeconds = durationSeconds
        self.answers = answers
        self.addedWords = addedWords
    }
}

public struct PlatformReadingSessionRecord: Codable, Equatable, Sendable {
    public let id: String
    public let sessionDay: String
    public let totalQuestions: Int
    public let correctCount: Int
    public let durationSeconds: Int
    public let usedAudio: Bool
    public let usedVideo: Bool
    public let createdAt: Int
}

public struct PlatformReadingGrowthReward: Codable, Equatable, Sendable {
    public let qualified: Bool
    public let duplicate: Bool
    public let energy: Int
    public let stars: Int
}

public struct PlatformReadingBonusGranted: Codable, Equatable, Sendable {
    public let allDoneStars: Int
    public let earlyStars: Int
    public let totalBonusStars: Int
    public let deadlineTime: String?
}

public struct PlatformReadingSessionResponse: Codable, Equatable, Sendable {
    public let session: PlatformReadingSessionRecord
    public let idempotent: Bool
    public let growthReward: PlatformReadingGrowthReward
    public let homeworkCompleted: Bool
    public let bonusGranted: PlatformReadingBonusGranted?
}

public struct PlatformReadingAddWordRequest: Codable, Equatable, Sendable {
    public let text: String
    public let pinyin: String
    public let meaning: String
    public let bookTitle: String
    public let chapterTitle: String
    public let day: String

    public init(
        text: String,
        pinyin: String = "",
        meaning: String = "",
        bookTitle: String = "",
        chapterTitle: String = "",
        day: String
    ) {
        self.text = text
        self.pinyin = pinyin
        self.meaning = meaning
        self.bookTitle = bookTitle
        self.chapterTitle = chapterTitle
        self.day = day
    }
}

public struct PlatformReadingAddWordResponse: Codable, Equatable, Sendable {
    public let alreadyExists: Bool

    public init(alreadyExists: Bool) {
        self.alreadyExists = alreadyExists
    }
}

// MARK: - Read-only family library

public struct PlatformReadingChapterSummary: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let chapterNo: Int
    public let title: String
    public let pageRange: String
    public let hasAudio: Bool
    public let hasVideo: Bool
}

public enum PlatformReadingLibraryRoute: Hashable, Sendable {
    case books
    case contents(bookId: String)
    case chapter(bookId: String, chapterId: String)

    public var parent: Self? {
        switch self {
        case .books: nil
        case .contents: .books
        case .chapter(let bookId, _): .contents(bookId: bookId)
        }
    }

    fileprivate var query: [URLQueryItem] {
        switch self {
        case .books: []
        case .contents(let id): [URLQueryItem(name: "bookId", value: id)]
        case .chapter(let bookId, let chapterId):
            [URLQueryItem(name: "bookId", value: bookId), URLQueryItem(name: "chapterId", value: chapterId)]
        }
    }
}

public enum PlatformReadingLibraryPage: Equatable, Sendable {
    case books([PlatformReadingBookInfo])
    case contents(PlatformReadingBookInfo, [PlatformReadingChapterSummary])
    case chapter(PlatformReadingBookInfo, PlatformReadingChapter)
}

// MARK: - PlatformPairingClient Reading APIs

extension PlatformPairingClient {
    public func fetchReadingPage(chapterID: String, page: PlatformReadingSourcePage) async throws -> Data {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "reading/page")
        request.url = request.url?.appending(queryItems: [
            URLQueryItem(name: "chapterId", value: chapterID),
            URLQueryItem(name: "revision", value: page.revision),
            URLQueryItem(name: "questionIndex", value: String(page.questionIndex)),
            URLQueryItem(name: "pdf", value: String(page.pdf)),
        ])
        let (data, response) = try await performRawRequest(request)
        guard response.statusCode == 200 else {
            let error = Self.decodeError(data)
            if error.needsNewPairing { try? invalidateBinding(binding) }
            throw error
        }
        guard try deviceBinding() == binding, response.mimeType == "application/pdf",
              data.count <= 24 * 1024 * 1024, data.starts(with: "%PDF-".utf8) else {
            throw PlatformPairingError.invalidResponse
        }
        return data
    }

    public func fetchReadingLibrary(_ route: PlatformReadingLibraryRoute) async throws -> PlatformReadingLibraryPage {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "reading/library")
        if !route.query.isEmpty {
            request.url = request.url?.appending(queryItems: route.query)
        }
        let (data, response) = try await performRawRequest(request)
        guard (200...299).contains(response.statusCode) else {
            let error = Self.decodeError(data)
            if error.needsNewPairing { try? invalidateBinding(binding) }
            if case .books = route, response.statusCode == 404 {
                throw PlatformPairingError.rejected(code: "LIBRARY_UNAVAILABLE", message: "请家长更新家庭后台后再打开书库。")
            }
            throw error
        }
        let decoder = JSONDecoder()
        switch route {
        case .books:
            struct Shelf: Decodable { let books: [PlatformReadingBookInfo] }
            return .books(try decoder.decode(Shelf.self, from: data).books)
        case .contents(let bookId):
            struct Contents: Decodable {
                let book: PlatformReadingBookInfo
                let chapters: [PlatformReadingChapterSummary]
            }
            let page = try decoder.decode(Contents.self, from: data)
            if page.book.id == bookId { return .contents(page.book, page.chapters) }
        case .chapter(let bookId, let chapterId):
            struct Detail: Decodable {
                let book: PlatformReadingBookInfo
                let chapter: PlatformReadingChapter
            }
            let page = try decoder.decode(Detail.self, from: data)
            if page.book.id == bookId && page.chapter.id == chapterId { return .chapter(page.book, page.chapter) }
        }
        throw PlatformPairingError.rejected(code: "READING_LIBRARY_CHANGED", message: "书库内容已更新，请重新选书。")
    }

    public func fetchReadingToday(day: String? = nil, taskId: String? = nil) async throws -> PlatformReadingTodayResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/today")
        var query: [URLQueryItem] = []
        if let day, !day.isEmpty { query.append(URLQueryItem(name: "date", value: day)) }
        if let taskId { query.append(URLQueryItem(name: "taskId", value: taskId)) }
        if !query.isEmpty {
            guard let url = req.url else { throw PlatformPairingError.invalidAddress }
            req.url = url.appending(queryItems: query)
        }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        let page = try JSONDecoder().decode(PlatformReadingTodayResponse.self, from: data)
        // Older servers ignore taskId. Never open a different assignment silently.
        if let taskId, page.taskId != taskId || page.submissionID == nil || (day != nil && page.day != day) {
            throw PlatformPairingError.rejected(
                code: "READING_SCHEDULE_CHANGED", message: "无法确认所选阅读任务，请刷新作业或更新家庭后台。"
            )
        }
        return page
    }

    public func submitReadingSession(
        _ payload: PlatformReadingSessionRequest
    ) async throws -> PlatformReadingSessionResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/sessions")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformReadingSessionResponse.self, from: data)
    }

    public func addReadingWord(
        _ payload: PlatformReadingAddWordRequest
    ) async throws -> PlatformReadingAddWordResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "reading/words/add")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformReadingAddWordResponse.self, from: data)
    }

    public func resolveReadingMediaURL(_ relativeOrAbsolutePath: String) -> URL? {
        if let direct = URL(string: relativeOrAbsolutePath), direct.scheme != nil {
            return direct
        }
        guard let creds = activeDeviceRelayCredentials() else { return nil }
        return URL(string: relativeOrAbsolutePath, relativeTo: creds.baseURL)?.absoluteURL
    }
}
