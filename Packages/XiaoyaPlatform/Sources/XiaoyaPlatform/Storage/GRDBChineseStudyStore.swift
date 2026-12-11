import Foundation
import GRDB
import XiaoyaCore

// MARK: - Shared Wire & Offline Cache Models (Aligned with Migration 017 Contract)

public struct ChineseStudyFirstImpression: Codable, Equatable, Sendable {
    public var tier: String
    public var summary: String

    public init(tier: String = "3分档", summary: String = "") {
        self.tier = tier
        self.summary = summary
    }
}

public struct ChineseStudyBestChar: Codable, Equatable, Sendable {
    public var char: String
    public var location: String?
    public var bbox: [Double]?
    public var tag: String
    public var reason: String

    public init(char: String, location: String? = nil, bbox: [Double]? = nil, tag: String = "占格稳", reason: String = "") {
        self.char = char
        self.location = location
        self.bbox = bbox
        self.tag = tag
        self.reason = reason
    }
}

public struct ChineseStudyYesterdayFixState: Codable, Equatable, Sendable {
    public let recordId: String
    public let fixChar: HandwritingFixChar
    public var practicedToday: Bool

    public init(recordId: String, fixChar: HandwritingFixChar, practicedToday: Bool = false) {
        self.recordId = recordId
        self.fixChar = fixChar
        self.practicedToday = practicedToday
    }
}

public struct ChineseStudyAIFeedback: Codable, Equatable, Sendable {
    public var firstImpression: ChineseStudyFirstImpression?
    public var dimensionChecks: [String: [Bool]]
    public var dimensionTags: [String: String]
    public var dimensionComments: [String: String]
    public var bestChars: [ChineseStudyBestChar]
    public var suggestedFixChar: HandwritingFixChar?
    public var parentTip: String
    public var overallComment: String
    public var anchorCountUsed: Int

    public init(
        firstImpression: ChineseStudyFirstImpression? = nil,
        dimensionChecks: [String: [Bool]] = [:],
        dimensionTags: [String: String] = [:],
        dimensionComments: [String: String] = [:],
        bestChars: [ChineseStudyBestChar] = [],
        suggestedFixChar: HandwritingFixChar? = nil,
        parentTip: String = "",
        overallComment: String = "",
        anchorCountUsed: Int = 0
    ) {
        self.firstImpression = firstImpression
        self.dimensionChecks = dimensionChecks
        self.dimensionTags = dimensionTags
        self.dimensionComments = dimensionComments
        self.bestChars = bestChars
        self.suggestedFixChar = suggestedFixChar
        self.parentTip = parentTip
        self.overallComment = overallComment
        self.anchorCountUsed = anchorCountUsed
    }

    enum CodingKeys: String, CodingKey {
        case firstImpression, dimensionChecks, dimensionTags, dimensionComments, bestChars, suggestedFixChar, parentTip, overallComment, anchorCountUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstImpression = try c.decodeIfPresent(ChineseStudyFirstImpression.self, forKey: .firstImpression)
        dimensionChecks = try c.decodeIfPresent([String: [Bool]].self, forKey: .dimensionChecks) ?? [:]
        dimensionTags = try c.decodeIfPresent([String: String].self, forKey: .dimensionTags) ?? [:]
        dimensionComments = try c.decodeIfPresent([String: String].self, forKey: .dimensionComments) ?? [:]
        bestChars = try c.decodeIfPresent([ChineseStudyBestChar].self, forKey: .bestChars) ?? []
        suggestedFixChar = try c.decodeIfPresent(HandwritingFixChar.self, forKey: .suggestedFixChar)
        parentTip = try c.decodeIfPresent(String.self, forKey: .parentTip) ?? ""
        overallComment = try c.decodeIfPresent(String.self, forKey: .overallComment) ?? ""
        anchorCountUsed = try c.decodeIfPresent(Int.self, forKey: .anchorCountUsed) ?? 0
    }
}

public struct ChineseStudyExtractedWordCandidate: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let pinyin: String
    public let contextWord: String
    public let confidence: Double

    enum CodingKeys: String, CodingKey {
        case text, pinyin, contextWord, confidence
    }

    public init(text: String, pinyin: String = "", contextWord: String = "", confidence: Double = 0.9) {
        self.id = UUID().uuidString
        self.text = text
        self.pinyin = pinyin
        self.contextWord = contextWord
        self.confidence = confidence
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID().uuidString
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        pinyin = try c.decodeIfPresent(String.self, forKey: .pinyin) ?? ""
        contextWord = try c.decodeIfPresent(String.self, forKey: .contextWord) ?? ""
        confidence = try c.decodeIfPresent(Double.self, forKey: .confidence) ?? 0.9
    }
}

public struct ChineseStudyDictationAIGradeItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let isWrong: Bool
    public let recognizedText: String
    public let errorType: String
    public let reason: String
    public let bbox: [Double]?

    enum CodingKeys: String, CodingKey {
        case text, isWrong, recognizedText, errorType, reason, bbox
    }

    public init(text: String, isWrong: Bool, recognizedText: String = "", errorType: String = "correct", reason: String = "", bbox: [Double]? = nil) {
        self.id = UUID().uuidString
        self.text = text
        self.isWrong = isWrong
        self.recognizedText = recognizedText
        self.errorType = errorType
        self.reason = reason
        self.bbox = bbox
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID().uuidString
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        isWrong = try c.decodeIfPresent(Bool.self, forKey: .isWrong) ?? false
        recognizedText = try c.decodeIfPresent(String.self, forKey: .recognizedText) ?? ""
        errorType = try c.decodeIfPresent(String.self, forKey: .errorType) ?? (isWrong ? "wrong_char" : "correct")
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        bbox = try c.decodeIfPresent([Double].self, forKey: .bbox)
    }
}

public struct ChineseStudyDictationAIGradeResponse: Codable, Equatable, Sendable {
    public let items: [ChineseStudyDictationAIGradeItem]
    public let totalCount: Int
    public let wrongCount: Int
    public let correctCount: Int
    public let overallComment: String

    enum CodingKeys: String, CodingKey {
        case items, totalCount, wrongCount, correctCount, overallComment
    }

    public init(items: [ChineseStudyDictationAIGradeItem], totalCount: Int, wrongCount: Int, correctCount: Int, overallComment: String) {
        self.items = items
        self.totalCount = totalCount
        self.wrongCount = wrongCount
        self.correctCount = correctCount
        self.overallComment = overallComment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedItems = try c.decodeIfPresent([ChineseStudyDictationAIGradeItem].self, forKey: .items) ?? []
        items = decodedItems
        totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount) ?? decodedItems.count
        let wrong = decodedItems.filter(\.isWrong).count
        wrongCount = try c.decodeIfPresent(Int.self, forKey: .wrongCount) ?? wrong
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? max(0, decodedItems.count - wrong)
        overallComment = try c.decodeIfPresent(String.self, forKey: .overallComment) ?? ""
    }
}

public struct ChineseStudyHandwritingAIScoreResponse: Codable, Equatable, Sendable {
    public let firstImpression: ChineseStudyFirstImpression?
    public let aiScores: HandwritingScores
    public let aiTotal: Int
    public let fivePointScale: Double
    public let dimensionChecks: [String: [Bool]]
    public let dimensionTags: [String: String]
    public let dimensionComments: [String: String]
    public let bestChars: [ChineseStudyBestChar]
    public let suggestedFixChar: HandwritingFixChar?
    public let parentTip: String
    public let overallComment: String
    public let anchorCountUsed: Int

    enum CodingKeys: String, CodingKey {
        case firstImpression, aiScores, aiTotal, fivePointScale, dimensionChecks, dimensionTags, dimensionComments, bestChars, suggestedFixChar, parentTip, overallComment, anchorCountUsed
    }

    public init(
        firstImpression: ChineseStudyFirstImpression? = nil,
        aiScores: HandwritingScores, aiTotal: Int, fivePointScale: Double,
        dimensionChecks: [String: [Bool]] = [:],
        dimensionTags: [String: String] = [:],
        dimensionComments: [String: String] = [:], bestChars: [ChineseStudyBestChar] = [],
        suggestedFixChar: HandwritingFixChar? = nil, parentTip: String = "",
        overallComment: String = "", anchorCountUsed: Int = 0
    ) {
        self.firstImpression = firstImpression
        self.aiScores = aiScores
        self.aiTotal = aiTotal
        self.fivePointScale = fivePointScale
        self.dimensionChecks = dimensionChecks
        self.dimensionTags = dimensionTags
        self.dimensionComments = dimensionComments
        self.bestChars = bestChars
        self.suggestedFixChar = suggestedFixChar
        self.parentTip = parentTip
        self.overallComment = overallComment
        self.anchorCountUsed = anchorCountUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstImpression = try c.decodeIfPresent(ChineseStudyFirstImpression.self, forKey: .firstImpression)
        let decodedScores = try c.decodeIfPresent(HandwritingScores.self, forKey: .aiScores)
            ?? HandwritingScores(grid: 3, spacing: 3, structure: 3, mainStroke: 3, neatness: 3)
        aiScores = decodedScores
        aiTotal = try c.decodeIfPresent(Int.self, forKey: .aiTotal) ?? decodedScores.total
        fivePointScale = try c.decodeIfPresent(Double.self, forKey: .fivePointScale) ?? (Double(decodedScores.total) / 5.0)
        dimensionChecks = try c.decodeIfPresent([String: [Bool]].self, forKey: .dimensionChecks) ?? [:]
        dimensionTags = try c.decodeIfPresent([String: String].self, forKey: .dimensionTags) ?? [:]
        dimensionComments = try c.decodeIfPresent([String: String].self, forKey: .dimensionComments) ?? [:]
        bestChars = try c.decodeIfPresent([ChineseStudyBestChar].self, forKey: .bestChars) ?? []
        suggestedFixChar = try c.decodeIfPresent(HandwritingFixChar.self, forKey: .suggestedFixChar)
        parentTip = try c.decodeIfPresent(String.self, forKey: .parentTip) ?? ""
        overallComment = try c.decodeIfPresent(String.self, forKey: .overallComment) ?? ""
        anchorCountUsed = try c.decodeIfPresent(Int.self, forKey: .anchorCountUsed) ?? 0
    }
}

public struct ChineseStudyGrowthQuestUpdate: Codable, Equatable, Sendable {
    public let questId: String
    public let title: String
    public let currentValue: Int
    public let targetValue: Int
    public let justCompleted: Bool

    enum CodingKeys: String, CodingKey {
        case questId, title, currentValue, targetValue, justCompleted
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        questId = try c.decodeIfPresent(String.self, forKey: .questId) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        currentValue = try c.decodeIfPresent(Int.self, forKey: .currentValue) ?? 0
        targetValue = try c.decodeIfPresent(Int.self, forKey: .targetValue) ?? 1
        justCompleted = try c.decodeIfPresent(Bool.self, forKey: .justCompleted) ?? false
    }
}

public struct ChineseStudyGrowthRewardReceipt: Codable, Equatable, Sendable {
    public let qualified: Bool
    public let tier: String
    public let energy: Int
    public let stars: Int
    public let fertilizer: Int
    public let tickets: Int
    public let inviteComeback: Bool
    public let hydratedOrchard: Bool
    public let slowedByPests: Bool
    public let questUpdates: [ChineseStudyGrowthQuestUpdate]
    public let message: String
    public let fertilizerBalance: Int
    public let outfitTickets: Int

    enum CodingKeys: String, CodingKey {
        case qualified, tier, energy, stars, fertilizer, tickets, inviteComeback
        case hydratedOrchard, slowedByPests, questUpdates, message, fertilizerBalance, outfitTickets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        qualified = try c.decodeIfPresent(Bool.self, forKey: .qualified) ?? false
        tier = try c.decodeIfPresent(String.self, forKey: .tier) ?? "qualified"
        energy = try c.decodeIfPresent(Int.self, forKey: .energy) ?? 0
        stars = try c.decodeIfPresent(Int.self, forKey: .stars) ?? 0
        fertilizer = try c.decodeIfPresent(Int.self, forKey: .fertilizer) ?? 0
        tickets = try c.decodeIfPresent(Int.self, forKey: .tickets) ?? 0
        inviteComeback = try c.decodeIfPresent(Bool.self, forKey: .inviteComeback) ?? false
        hydratedOrchard = try c.decodeIfPresent(Bool.self, forKey: .hydratedOrchard) ?? false
        slowedByPests = try c.decodeIfPresent(Bool.self, forKey: .slowedByPests) ?? false
        questUpdates = try c.decodeIfPresent([ChineseStudyGrowthQuestUpdate].self, forKey: .questUpdates) ?? []
        message = try c.decodeIfPresent(String.self, forKey: .message) ?? ""
        fertilizerBalance = try c.decodeIfPresent(Int.self, forKey: .fertilizerBalance) ?? 0
        outfitTickets = try c.decodeIfPresent(Int.self, forKey: .outfitTickets) ?? 0
    }
}

public struct ChineseStudyHandwritingDraftState: Codable, Equatable, Sendable {
    public let checkId: String
    public let checkDay: StudyDay
    public var homeworkTypes: [HomeworkTypeTag]
    public var selfScores: HandwritingScores
    public var bestChars: [ChineseStudyBestChar]
    public var kidFixChar: HandwritingFixChar
    public var selfSubmitted: Bool
    public var parentReviewed: Bool
    public var parentTotal: Int?
    public var parentNote: String
    public var aiScores: HandwritingScores?
    public var aiTotal: Int?
    public var aiFeedback: ChineseStudyAIFeedback?
    public var photoURLs: [String]

    enum CodingKeys: String, CodingKey {
        case checkId, checkDay, homeworkTypes, selfScores, bestChars, kidFixChar
        case selfSubmitted, parentReviewed, parentTotal, parentNote
        case aiScores, aiTotal, aiFeedback, photoURLs
    }

    public init(
        checkId: String = UUID().uuidString,
        checkDay: StudyDay,
        homeworkTypes: [HomeworkTypeTag] = [.copy],
        selfScores: HandwritingScores = HandwritingScores(grid: 4, spacing: 4, structure: 3, mainStroke: 4, neatness: 4),
        bestChars: [ChineseStudyBestChar] = [
            ChineseStudyBestChar(char: "", tag: "占格稳"),
            ChineseStudyBestChar(char: "", tag: "结构对")
        ],
        kidFixChar: HandwritingFixChar = HandwritingFixChar(
            char: "",
            issueDimension: .structure,
            howToFix: "左偏旁收窄到 1/3，重心压中线",
            practiceCount: 3,
            tomorrowRule: "左右结构的字左边收窄到 1/3"
        ),
        selfSubmitted: Bool = false,
        parentReviewed: Bool = false,
        parentTotal: Int? = nil,
        parentNote: String = "",
        aiScores: HandwritingScores? = nil,
        aiTotal: Int? = nil,
        aiFeedback: ChineseStudyAIFeedback? = nil,
        photoURLs: [String] = []
    ) {
        self.checkId = checkId
        self.checkDay = checkDay
        self.homeworkTypes = homeworkTypes
        self.selfScores = selfScores
        self.bestChars = bestChars
        self.kidFixChar = kidFixChar
        self.selfSubmitted = selfSubmitted
        self.parentReviewed = parentReviewed
        self.parentTotal = parentTotal
        self.parentNote = parentNote
        self.aiScores = aiScores
        self.aiTotal = aiTotal
        self.aiFeedback = aiFeedback
        self.photoURLs = photoURLs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checkId = try c.decode(String.self, forKey: .checkId)
        checkDay = try c.decode(StudyDay.self, forKey: .checkDay)
        homeworkTypes = try c.decodeIfPresent([HomeworkTypeTag].self, forKey: .homeworkTypes) ?? [.copy]
        selfScores = try c.decode(HandwritingScores.self, forKey: .selfScores)
        bestChars = try c.decodeIfPresent([ChineseStudyBestChar].self, forKey: .bestChars) ?? []
        kidFixChar = try c.decode(HandwritingFixChar.self, forKey: .kidFixChar)
        selfSubmitted = try c.decodeIfPresent(Bool.self, forKey: .selfSubmitted) ?? false
        parentReviewed = try c.decodeIfPresent(Bool.self, forKey: .parentReviewed) ?? false
        parentTotal = try c.decodeIfPresent(Int.self, forKey: .parentTotal)
        parentNote = try c.decodeIfPresent(String.self, forKey: .parentNote) ?? ""
        aiScores = try c.decodeIfPresent(HandwritingScores.self, forKey: .aiScores)
        aiTotal = try c.decodeIfPresent(Int.self, forKey: .aiTotal)
        aiFeedback = try c.decodeIfPresent(ChineseStudyAIFeedback.self, forKey: .aiFeedback)
        photoURLs = try c.decodeIfPresent([String].self, forKey: .photoURLs) ?? []
    }
}

public struct ChineseStudyTodaySessionState: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: StudyDay
    public var submitted: Bool
    public var items: [DictationSessionItem]

    public init(sessionId: String = UUID().uuidString, day: StudyDay, submitted: Bool = false, items: [DictationSessionItem] = []) {
        self.sessionId = sessionId
        self.day = day
        self.submitted = submitted
        self.items = items
    }
}

/// Complete offline-first state persisted per `owner_key` inside the shared `XiaoyaDatabase`.
public struct ChineseStudyLocalSnapshot: Codable, Equatable, Sendable {
    public var day: StudyDay
    public var rules: DictationRules
    public var goal: HandwritingGoalConfig
    public var words: [DictationWord]
    public var lessons: [DictationLesson]
    public var yesterdayFix: ChineseStudyYesterdayFixState?
    public var todaySession: ChineseStudyTodaySessionState
    public var todayHandwriting: ChineseStudyHandwritingDraftState
    public var history: [HandwritingCheckRecord]
    public var practicedFixRecordIds: [String]

    public init(
        day: StudyDay,
        rules: DictationRules = DictationRules(),
        goal: HandwritingGoalConfig = HandwritingGoalConfig(),
        words: [DictationWord] = [],
        lessons: [DictationLesson] = [],
        yesterdayFix: ChineseStudyYesterdayFixState? = nil,
        todaySession: ChineseStudyTodaySessionState? = nil,
        todayHandwriting: ChineseStudyHandwritingDraftState? = nil,
        history: [HandwritingCheckRecord] = [],
        practicedFixRecordIds: [String] = []
    ) {
        self.day = day
        self.rules = rules
        self.goal = goal
        self.words = words
        self.lessons = lessons
        self.yesterdayFix = yesterdayFix
        self.todaySession = todaySession ?? ChineseStudyTodaySessionState(day: day)
        self.todayHandwriting = todayHandwriting ?? ChineseStudyHandwritingDraftState(checkDay: day)
        self.history = history
        self.practicedFixRecordIds = practicedFixRecordIds
    }
}

// MARK: - Outbox Action Payloads (Idempotent Sync to /api/v1/device/chinese-study/*)

public enum ChineseStudyOutboxKind: String, Codable, Equatable, Sendable {
    case completeYesterdayFix = "complete_yesterday_fix"
    case submitDictationSession = "submit_dictation_session"
    case submitHandwritingCheck = "submit_handwriting_check"
    case addWords = "add_words"
}

public struct ChineseStudyAddWordsPayload: Codable, Equatable, Sendable {
    public let words: [String]
    public let day: String
    public let note: String
    public let source: String

    public init(words: [String], day: StudyDay, note: String = "孩子端录入", source: String = "homework_pinyin") {
        self.words = words
        self.day = day.rawValue
        self.note = note
        self.source = source
    }
}

public struct ChineseStudyYesterdayFixPayload: Codable, Equatable, Sendable {
    public let recordId: String
    public let day: StudyDay

    public init(recordId: String, day: StudyDay) {
        self.recordId = recordId
        self.day = day
    }
}

public struct ChineseStudyDictationAttemptPayload: Codable, Equatable, Sendable {
    public let text: String
    public let isWrong: Bool
    public let lessonId: String?

    public init(text: String, isWrong: Bool, lessonId: String? = nil) {
        self.text = text
        self.isWrong = isWrong
        self.lessonId = lessonId
    }
}

public struct ChineseStudyDictationSessionPayload: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: StudyDay
    public let lessonIds: [String]
    public let attempts: [ChineseStudyDictationAttemptPayload]
    public let isComeback: Bool?

    public init(
        sessionId: String,
        day: StudyDay,
        lessonIds: [String],
        attempts: [ChineseStudyDictationAttemptPayload],
        isComeback: Bool? = nil
    ) {
        self.sessionId = sessionId
        self.day = day
        self.lessonIds = lessonIds
        self.attempts = attempts
        self.isComeback = isComeback
    }
}

public struct ChineseStudyHandwritingCheckPayload: Codable, Equatable, Sendable {
    public let checkId: String
    public let day: StudyDay
    public let homeworkTypes: [HomeworkTypeTag]
    public let selfScores: HandwritingScores
    public let bestChars: [ChineseStudyBestChar]
    public let kidFixChar: HandwritingFixChar

    public init(
        checkId: String,
        day: StudyDay,
        homeworkTypes: [HomeworkTypeTag],
        selfScores: HandwritingScores,
        bestChars: [ChineseStudyBestChar],
        kidFixChar: HandwritingFixChar
    ) {
        self.checkId = checkId
        self.day = day
        self.homeworkTypes = homeworkTypes
        self.selfScores = selfScores
        self.bestChars = bestChars
        self.kidFixChar = kidFixChar
    }
}

public struct ChineseStudyOutboxItem: Codable, Equatable, Sendable {
    public let eventId: String
    public let kind: ChineseStudyOutboxKind
    public let payload: Data

    public init(eventId: String, kind: ChineseStudyOutboxKind, payload: Data) {
        self.eventId = eventId
        self.kind = kind
        self.payload = payload
    }
}

// MARK: - GRDB Store (Reuses Single Shared XiaoyaDatabase)

public struct GRDBChineseStudyStore: Sendable {
    public let database: XiaoyaDatabase

    public init(database: XiaoyaDatabase) {
        self.database = database
    }

    public func loadSnapshot(ownerKey: String) throws -> ChineseStudyLocalSnapshot? {
        try database.writer.read { db in
            guard let data = try Data.fetchOne(
                db,
                sql: "SELECT payload FROM chinese_study_snapshot WHERE owner_key = ?",
                arguments: [ownerKey]
            ) else { return nil }
            return try JSONDecoder().decode(ChineseStudyLocalSnapshot.self, from: data)
        }
    }

    public func saveSnapshot(_ snapshot: ChineseStudyLocalSnapshot, ownerKey: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws {
        let data = try JSONEncoder().encode(snapshot)
        try database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO chinese_study_snapshot (owner_key, payload, updated_at_ms)
                    VALUES (?, ?, ?)
                    ON CONFLICT(owner_key) DO UPDATE SET
                        payload = excluded.payload,
                        updated_at_ms = excluded.updated_at_ms
                    """,
                arguments: [ownerKey, data, nowMs]
            )
        }
    }

    public func enqueue(_ item: ChineseStudyOutboxItem, ownerKey: String) throws {
        try database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO chinese_study_outbox (owner_key, event_id, kind, payload)
                    VALUES (?, ?, ?, ?)
                    ON CONFLICT(owner_key, event_id) DO UPDATE SET
                        kind = excluded.kind,
                        payload = excluded.payload
                    """,
                arguments: [ownerKey, item.eventId, item.kind.rawValue, item.payload]
            )
        }
    }

    public func pendingOutbox(ownerKey: String, limit: Int = 50) throws -> [ChineseStudyOutboxItem] {
        try database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT event_id, kind, payload
                    FROM chinese_study_outbox
                    WHERE owner_key = ?
                    ORDER BY sequence ASC
                    LIMIT ?
                    """,
                arguments: [ownerKey, limit]
            )
            return rows.compactMap { row -> ChineseStudyOutboxItem? in
                guard let eventId: String = row["event_id"],
                      let kindRaw: String = row["kind"],
                      let kind = ChineseStudyOutboxKind(rawValue: kindRaw),
                      let payload: Data = row["payload"] else { return nil }
                return ChineseStudyOutboxItem(eventId: eventId, kind: kind, payload: payload)
            }
        }
    }

    public func acknowledge(eventIds: [String], ownerKey: String) throws {
        guard !eventIds.isEmpty else { return }
        try database.writer.write { db in
            for eventId in eventIds {
                try db.execute(
                    sql: "DELETE FROM chinese_study_outbox WHERE owner_key = ? AND event_id = ?",
                    arguments: [ownerKey, eventId]
                )
            }
        }
    }
}
