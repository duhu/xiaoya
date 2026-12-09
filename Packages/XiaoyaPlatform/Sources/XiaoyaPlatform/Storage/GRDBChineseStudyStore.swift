import Foundation
import GRDB
import XiaoyaCore

// MARK: - Shared Wire & Offline Cache Models (Aligned with Migration 017 Contract)

public struct ChineseStudyBestChar: Codable, Equatable, Sendable {
    public var char: String
    public var tag: String
    public var reason: String

    public init(char: String, tag: String = "占格稳", reason: String = "") {
        self.char = char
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
    public var photoURLs: [String]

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
        self.photoURLs = photoURLs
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

    public init(
        sessionId: String,
        day: StudyDay,
        lessonIds: [String],
        attempts: [ChineseStudyDictationAttemptPayload]
    ) {
        self.sessionId = sessionId
        self.day = day
        self.lessonIds = lessonIds
        self.attempts = attempts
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
