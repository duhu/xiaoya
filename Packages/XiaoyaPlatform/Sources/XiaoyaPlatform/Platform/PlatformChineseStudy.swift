import Foundation
import XiaoyaAI
import XiaoyaCore

/// Remote response payload for `GET /api/v1/device/chinese-study/today?date=YYYY-MM-DD`.
public struct PlatformChineseStudyTodayResponse: Codable, Equatable, Sendable {
    public let snapshot: ChineseStudyLocalSnapshot
    public var dictationPrompts: [TodayDictationPrompt]? = nil
    public let activePests: [PlatformGrowthPestDTO]?
    public let activeTomorrowGoal: ChineseStudyActiveTomorrowGoal?
}

public struct PlatformChineseStudyTomorrowGoalResponse: Codable, Equatable, Sendable {
    public let checkId: String
    public let day: String
    public let selectedTomorrowGoal: ChineseStudyTomorrowGoalOption
}

public struct PlatformChineseStudyWordExtractResponse: Codable, Equatable, Sendable {
    public let candidates: [ChineseStudyExtractedWordCandidate]
}

public struct PlatformChineseStudyAddWordsResponse: Codable, Equatable, Sendable {
    public let count: Int
    public let words: [DictationWord]?
}

public struct PlatformChineseStudyWordResponse: Codable, Equatable, Sendable {
    public let word: DictationWord
}

public struct PlatformChineseStudyDeleteWordResponse: Codable, Equatable, Sendable {
    public let deletedId: String
    public let text: String
}

public struct PlatformChineseStudyBatchActionResponse: Codable, Equatable, Sendable {
    public let action: String
    public let count: Int
    public let words: [DictationWord]?
    public let deletedIds: [String]?
}

// MARK: - Transparent Dictation Calendar DTOs

public struct PlatformDictationCalendarMissedLesson: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let lessonNo: Int
    public let textbookLessonNo: Int?
    public let displayLabel: String?
    public let title: String
    public let scheduledDay: String
    public let mode: String
    public let wordCount: Int
    public let pinyinCount: Int
    public let polyphoneCount: Int

    public var resolvedLabel: String {
        if let lbl = displayLabel, !lbl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return lbl
        }
        if let tb = textbookLessonNo {
            return title.isEmpty ? "第\(tb)课" : "第\(tb)课《\(title)》"
        }
        return title.isEmpty ? "第\(lessonNo)课" : title
    }
}

public struct PlatformDictationCalendarRulesSummary: Codable, Equatable, Sendable {
    public let ebbinghausIntervalsDays: [Int]
    public let totalRounds: Int
    public let totalSpanDays: Int
    public let dailyReviewLimit: Int
    public let dailyLookupLimit: Int
    public let weeklyRolloverWeekday: Int
    public let weeklyRolloverLabel: String
    public let wrongResetPolicy: String
    public let lessonCorrectEnterPool: Bool
}

public struct PlatformDictationCalendarPoolOverview: Codable, Equatable, Sendable {
    public let totalWords: Int
    public let vocabWords: Int?
    public let pinyinWords: Int?
    public let polyphoneWords: Int?
    public let activeWords: Int
    public let masteredWords: Int
    public let totalActiveErrors: Int
    public let dueErrorsToday: Int
    public let deferredErrorsToday: Int
    public let totalLookupBacklog: Int
    public let dueLookupsToday: Int
    public let deferredLookupsToday: Int
    public let pinnedTodayCount: Int
    public let pinnedCarryoverCount: Int
    public let missedLessons: [PlatformDictationCalendarMissedLesson]
    public let rulesSummary: PlatformDictationCalendarRulesSummary
    public let algorithmNotes: [String]
}

public struct PlatformDictationCalendarLessonRef: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let lessonNo: Int
    public let textbookLessonNo: Int?
    public let displayLabel: String?
    public let title: String
    public let mode: String
    public let status: String
    public let isMissed: Bool
    public let wordCount: Int
    public let pinyinCount: Int
    public let polyphoneCount: Int

    public var resolvedLabel: String {
        if let lbl = displayLabel, !lbl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return lbl
        }
        if let tb = textbookLessonNo {
            return title.isEmpty ? "第\(tb)课" : "第\(tb)课《\(title)》"
        }
        return title.isEmpty ? "第\(lessonNo)课" : "第\(lessonNo)课《\(title)》"
    }
}

public struct PlatformDictationCalendarActualLesson: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let lessonNo: Int
    public let textbookLessonNo: Int?
    public let displayLabel: String?
    public let title: String

    public var resolvedLabel: String {
        if let lbl = displayLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !lbl.isEmpty {
            return lbl
        }
        if let tb = textbookLessonNo {
            return "第\(tb)课"
        }
        return "第\(lessonNo)课"
    }
}

public struct PlatformDictationCalendarActualSession: Codable, Equatable, Identifiable, Sendable {
    public var id: String { sessionId }
    public let sessionId: String
    public let time: String
    public let kind: String
    public let track: String
    public let trackLabel: String
    public let lessonIds: [String]
    public let lessonLabels: [String]
    public let totalCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let accuracy: Double?

    enum CodingKeys: String, CodingKey {
        case sessionId, time, kind, track, trackLabel, lessonIds, lessonLabels
        case totalCount, correctCount, wrongCount, accuracy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "combined"
        track = try c.decodeIfPresent(String.self, forKey: .track) ?? "calendar"
        trackLabel = try c.decodeIfPresent(String.self, forKey: .trackLabel) ?? "默写"
        lessonIds = try c.decodeIfPresent([String].self, forKey: .lessonIds) ?? []
        lessonLabels = try c.decodeIfPresent([String].self, forKey: .lessonLabels) ?? []
        totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? 0
        wrongCount = try c.decodeIfPresent(Int.self, forKey: .wrongCount) ?? 0
        accuracy = try c.decodeIfPresent(Double.self, forKey: .accuracy)
    }
}

public struct PlatformDictationCalendarWordSchedule: Codable, Equatable, Sendable {
    public let plannedDay: String?
    public let bucket: String
    public let reason: String
    public let lessonId: String?
    public let lessonLabel: String?
    public let isOverdue: Bool

    enum CodingKeys: String, CodingKey {
        case plannedDay, bucket, reason, lessonId, lessonLabel, isOverdue
    }

    public init(
        plannedDay: String?,
        bucket: String,
        reason: String,
        lessonId: String? = nil,
        lessonLabel: String? = nil,
        isOverdue: Bool = false
    ) {
        self.plannedDay = plannedDay
        self.bucket = bucket
        self.reason = reason
        self.lessonId = lessonId
        self.lessonLabel = lessonLabel
        self.isOverdue = isOverdue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plannedDay = try c.decodeIfPresent(String.self, forKey: .plannedDay)
        bucket = try c.decodeIfPresent(String.self, forKey: .bucket) ?? ""
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        lessonId = try c.decodeIfPresent(String.self, forKey: .lessonId)
        lessonLabel = try c.decodeIfPresent(String.self, forKey: .lessonLabel)
        isOverdue = try c.decodeIfPresent(Bool.self, forKey: .isOverdue) ?? false
    }
}

public struct PlatformDictationCalendarActualItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { text }
    public let text: String
    public let isWrong: Bool
    public let prevStage: Int?
    public let nextStage: Int?
    public let nextReviewDay: String?
    public let isExercise: Bool
    public let lessonLabel: String?
}

public struct PlatformDictationCalendarActualSummary: Codable, Equatable, Sendable {
    public let sessionCount: Int
    public let totalCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let accuracy: Double?
    public let lessons: [PlatformDictationCalendarActualLesson]?
    public let sessions: [PlatformDictationCalendarActualSession]?
    public let items: [PlatformDictationCalendarActualItem]
}

public struct PlatformDictationCalendarDayCounts: Codable, Equatable, Sendable {
    public let total: Int
    public let pinned: Int
    public let lesson: Int
    public let errorReview: Int
    public let weeklyRollover: Int
    public let lookupIntake: Int
    public let deferredErrors: Int
    public let deferredLookups: Int
}

public struct PlatformDictationCalendarEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(bucket)|\(text)" }
    public let wordId: String?
    public let text: String
    public let pinyin: String
    public let coreChar: String?
    public let bucket: String
    public let reason: String
    public let nextIfCorrectDay: String?
    public let nextIfCorrectLabel: String
    public let lessonId: String?
    public let lessonTag: String
    public let unitTag: String
    public let gradeTerm: String
    public let sources: [String]
    public let status: String
    public let srsStage: Int
    public let totalStages: Int
    public let wrongCount: Int
    public let nextReviewDay: String?
    public let pinnedDay: String?
    public let overdueDays: Int
    public let isReview: Bool
    public let isPinned: Bool
    public let isSupplement: Bool
    public let isPest: Bool
    public let isExercise: Bool
    public let isProjected: Bool

    enum CodingKeys: String, CodingKey {
        case wordId = "id"
        case text, pinyin, coreChar, bucket, reason, nextIfCorrectDay, nextIfCorrectLabel
        case lessonId, lessonTag, unitTag, gradeTerm, sources, status, srsStage, totalStages
        case wrongCount, nextReviewDay, pinnedDay, overdueDays
        case isReview, isPinned, isSupplement, isPest, isExercise, isProjected
    }
}

public struct PlatformDictationCalendarBuckets: Codable, Equatable, Sendable {
    public let pinned: [PlatformDictationCalendarEntry]
    public let lesson: [PlatformDictationCalendarEntry]
    public let errorReview: [PlatformDictationCalendarEntry]
    public let weeklyRollover: [PlatformDictationCalendarEntry]
    public let lookupIntake: [PlatformDictationCalendarEntry]
}

public struct PlatformDictationCalendarDay: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let weekday: Int
    public let isPast: Bool
    public let isToday: Bool
    public let isFuture: Bool
    public let isSkipped: Bool?
    public let isWeeklyRolloverDay: Bool
    public let isProjected: Bool
    public let lessons: [PlatformDictationCalendarLessonRef]
    public let actual: PlatformDictationCalendarActualSummary?
    public let counts: PlatformDictationCalendarDayCounts
    public let buckets: PlatformDictationCalendarBuckets
    public let deferredErrors: [PlatformDictationCalendarEntry]
    public let deferredLookups: [PlatformDictationCalendarEntry]

    public var isSkippedDay: Bool { isSkipped == true }
}

public struct PlatformDictationCalendarResponse: Codable, Equatable, Sendable {
    public let today: String
    public let startDay: String
    public let endDay: String
    public let daysCount: Int
    public let poolOverview: PlatformDictationCalendarPoolOverview
    public let days: [PlatformDictationCalendarDay]
    public let wordSchedule: [String: PlatformDictationCalendarWordSchedule]?
}

public struct PlatformChineseStudyWordCreateEntry: Encodable, Equatable, Sendable {
    public let text: String
    public let pinyin: String?
    public let contextWord: String?
    public let tip: String?
    public let gradeTerm: String?
    public let unitTag: String?
    public let lessonTag: String?
    public let wordKind: String?
    public let confusableGroup: String?
    public let lessonId: String?

    public init(
        text: String,
        pinyin: String? = nil,
        contextWord: String? = nil,
        tip: String? = nil,
        gradeTerm: String? = nil,
        unitTag: String? = nil,
        lessonTag: String? = nil,
        wordKind: String? = nil,
        confusableGroup: String? = nil,
        lessonId: String? = nil
    ) {
        self.text = text
        self.pinyin = pinyin
        self.contextWord = contextWord
        self.tip = tip
        self.gradeTerm = gradeTerm
        self.unitTag = unitTag
        self.lessonTag = lessonTag
        self.wordKind = wordKind
        self.confusableGroup = confusableGroup
        self.lessonId = lessonId
    }
}

public struct PlatformChineseStudyWordPatchRequest: Encodable, Equatable, Sendable {
    public var action: String?
    public var day: String?
    public var text: String?
    public var pinyin: String?
    public var contextWord: String?
    public var tip: String?
    public var gradeTerm: String?
    public var unitTag: String?
    public var lessonTag: String?
    public var wordKind: String?
    public var confusableGroup: String?
    public var status: String?
    public var srsStage: Int?
    public var nextReviewDay: String?
    public var pinnedDay: String?

    public init(
        action: String? = nil,
        day: String? = nil,
        text: String? = nil,
        pinyin: String? = nil,
        contextWord: String? = nil,
        tip: String? = nil,
        gradeTerm: String? = nil,
        unitTag: String? = nil,
        lessonTag: String? = nil,
        wordKind: String? = nil,
        confusableGroup: String? = nil,
        status: String? = nil,
        srsStage: Int? = nil,
        nextReviewDay: String? = nil,
        pinnedDay: String? = nil
    ) {
        self.action = action
        self.day = day
        self.text = text
        self.pinyin = pinyin
        self.contextWord = contextWord
        self.tip = tip
        self.gradeTerm = gradeTerm
        self.unitTag = unitTag
        self.lessonTag = lessonTag
        self.wordKind = wordKind
        self.confusableGroup = confusableGroup
        self.status = status
        self.srsStage = srsStage
        self.nextReviewDay = nextReviewDay
        self.pinnedDay = pinnedDay
    }
}

public struct PlatformChineseStudySubmitReceiptResponse: Codable, Equatable, Sendable {
    public let growthReward: ChineseStudyGrowthRewardReceipt?
}

public struct PlatformChineseStudyPhotoUploadResponse: Codable, Equatable, Sendable {
    public let photoId: String
    public let url: String
}

struct DictationPhotoRequest: Encodable {
    let imageBase64: String
    let imagesBase64: [String]?
    let targetWords: [String]
    let exercises: [DictationExercise]

    init(imageBase64: String, targetWords: [String], exercises: [DictationExercise]) {
        self.imageBase64 = imageBase64
        self.imagesBase64 = nil
        self.targetWords = targetWords
        self.exercises = exercises
    }

    init(imagesData: [Data], targetWords: [String], exercises: [DictationExercise]) {
        let encoded = imagesData.map { $0.base64EncodedString() }
        self.imageBase64 = encoded.first ?? ""
        self.imagesBase64 = encoded.count > 1 ? encoded : nil
        self.targetWords = targetWords
        self.exercises = exercises
    }
}

extension ChineseStudyDictationAIGradeResponse {
    /// Reject partial or duplicate results before applying any marks to the visible sheet.
    public func validatedMarks(targetWords: [String], exercises: [DictationExercise]) throws -> [String: Bool] {
        let keys = Set(targetWords + exercises.map(\.text))
        guard Set(items.map(\.text)) == keys, items.count == keys.count else {
            throw PlatformPairingError.rejected(code: "INCOMPLETE_GRADING", message: "平台未返回全部题型，请手动核对。")
        }
        return Dictionary(uniqueKeysWithValues: items.filter { !$0.requiresConfirmation }.map { ($0.text, !$0.isWrong) })
    }
}

extension PlatformPairingClient {
    public static let localChineseStudyOwnerKey = "local"

    public func currentChineseStudyOwnerKey() -> String {
        if let binding = try? deviceBinding() {
            return binding.growthScope.ownerKey
        }
        return Self.localChineseStudyOwnerKey
    }

    public func loadChineseStudySnapshot(ownerKey: String? = nil) throws -> ChineseStudyLocalSnapshot? {
        guard let store = chineseStudyStore else { return nil }
        let key = ownerKey ?? currentChineseStudyOwnerKey()
        return try store.loadSnapshot(ownerKey: key)
    }

    public func saveChineseStudySnapshot(_ snapshot: ChineseStudyLocalSnapshot, ownerKey: String? = nil) throws {
        guard let store = chineseStudyStore else { return }
        let key = ownerKey ?? currentChineseStudyOwnerKey()
        try store.saveSnapshot(snapshot, ownerKey: key)
    }

    /// The controller must not show a completed sheet until this write commits.
    public nonisolated func persistChineseDictation(_ payload: ChineseStudyDictationSessionPayload, ownerKey: String) throws {
        try persistStudyAction(ChineseStudyOutboxItem(eventId: "dict-" + payload.sessionId,
            kind: .submitDictationSession, payload: try JSONEncoder().encode(payload)), ownerKey: ownerKey)
    }

    public nonisolated func persistStudyAction(_ item: ChineseStudyOutboxItem, ownerKey: String) throws {
        guard let store = chineseStudyStore else {
            throw PlatformPairingError.rejected(code: "LOCAL_STORE_UNAVAILABLE", message: "本机学习记录暂时不可写")
        }
        try store.enqueue(item, ownerKey: ownerKey)
    }

    public func firstRejectedStudyAction(scope: PlatformGrowthScope) throws -> (eventId: String, reason: String)? {
        guard try deviceBinding()?.growthScope == scope else { throw CancellationError() }
        return try chineseStudyStore?.firstRejected(ownerKey: scope.ownerKey)
    }

    public func flushChineseDictation(sessionId: String, scope: PlatformGrowthScope, retry: Bool = false) async throws
        -> (state: ChineseStudyDeliveryState, reward: ChineseStudyGrowthRewardReceipt?) {
        try await flushStudyAction(key: "dict-" + sessionId, scope: scope, retry: retry)
    }

    public func flushStudyAction(key: String, scope: PlatformGrowthScope, retry: Bool = false) async throws
        -> (state: ChineseStudyDeliveryState, reward: ChineseStudyGrowthRewardReceipt?) {
        guard let store = chineseStudyStore, try deviceBinding()?.growthScope == scope else { throw CancellationError() }
        if retry { try store.setRejection(nil, eventId: key, ownerKey: scope.ownerKey) }
        let (_, reward) = await drainChineseStudy(receiptFor: key)
        guard try deviceBinding()?.growthScope == scope else { throw CancellationError() }
        return (try store.deliveryState(eventId: key, ownerKey: scope.ownerKey), reward)
    }

    public func enqueueChineseStudyAction(_ item: ChineseStudyOutboxItem, ownerKey: String? = nil) throws {
        try persistStudyAction(item, ownerKey: ownerKey ?? currentChineseStudyOwnerKey())
    }

    /// Pulls today's synced Chinese study snapshot from `/api/v1/device/chinese-study/today?date=...`.
    /// Returns `nil` when the paired platform has not yet deployed migration 017 (`404 NOT_FOUND`)
    /// so the native kid UI smoothly continues with its offline GRDB snapshot.
    public func fetchChineseStudyToday(
        day: StudyDay,
        scope: PlatformGrowthScope
    ) async throws -> ChineseStudyLocalSnapshot? {
        try await fetchChineseStudyTodayDetail(day: day, scope: scope)?.snapshot
    }

    public func fetchChineseStudyTodayDetail(
        day: StudyDay,
        scope: PlatformGrowthScope
    ) async throws -> PlatformChineseStudyTodayResponse? {
        guard let binding = try deviceBinding(), binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "chinese-study/today")
        guard var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw PlatformPairingError.invalidAddress
        }
        components.queryItems = [URLQueryItem(name: "date", value: day.rawValue)]
        request.url = components.url

        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode == 404 {
            return nil
        }
        if response.statusCode != 200 {
            let error = Self.decodeError(data)
            if error.needsNewPairing { try invalidateBinding(binding) }
            throw error
        }
        let decoded = try JSONDecoder().decode(PlatformChineseStudyTodayResponse.self, from: data)
        var merged = decoded.snapshot
        merged.dictationPrompts = decoded.dictationPrompts ?? merged.dictationPrompts
        if let store = chineseStudyStore {
            let ownerKey = binding.growthScope.ownerKey
            // Preserve any locally added words still queued in the offline outbox so they are never silently wiped.
            if let pending = try? store.pendingOutbox(ownerKey: ownerKey, limit: 50) {
                let pendingAddWordItems = pending.filter { $0.kind == .addWords }
                if !pendingAddWordItems.isEmpty {
                    let decoder = JSONDecoder()
                    var existingTexts = Set(merged.words.map(\.text))
                    for item in pendingAddWordItems {
                        if let payload = try? decoder.decode(ChineseStudyAddWordsPayload.self, from: item.payload) {
                            for token in payload.words where !token.isEmpty && !existingTexts.contains(token) {
                                existingTexts.insert(token)
                                merged.words.append(DictationWord(
                                    id: "dw_pending_\(UUID().uuidString.prefix(8).lowercased())",
                                    text: token,
                                    sources: [.homeworkPinyin],
                                    status: .active,
                                    srsStage: 0,
                                    nextReviewDay: day
                                ))
                            }
                        }
                    }
                }
            }
            try? store.saveSnapshot(merged, ownerKey: ownerKey)
        }
        return PlatformChineseStudyTodayResponse(
            snapshot: merged,
            dictationPrompts: merged.dictationPrompts,
            activePests: decoded.activePests,
            activeTomorrowGoal: decoded.activeTomorrowGoal
        )
    }

    /// Drains queued Chinese study actions in FIFO order inside the shared 8-second `platformStudySyncTask`.
    /// Returns `true` when at least one action was accepted by the platform (signaling growth hydration).
    @discardableResult
    public func syncPendingChineseStudy() async -> Bool {
        await drainChineseStudy(receiptFor: nil).0
    }

    private func drainChineseStudy(receiptFor eventId: String?) async -> (Bool, ChineseStudyGrowthRewardReceipt?) {
        guard let store = chineseStudyStore else { return (false, nil) }
        if chineseStudySyncInFlight {
            guard let eventId else { return (false, nil) }
            while chineseStudySyncInFlight {
                await withCheckedContinuation { continuation in
                    chineseStudyDrainWaiters.append(continuation)
                }
            }
            if let cached = chineseStudyRecentReceipts.removeValue(forKey: eventId) {
                return (true, cached)
            }
            if let owner = try? deviceBinding()?.growthScope.ownerKey,
               (try? store.deliveryState(eventId: eventId, ownerKey: owner)) == .confirmed {
                return (true, nil)
            }
        }
        guard let binding = try? deviceBinding() else { return (false, nil) }
        chineseStudySyncInFlight = true
        defer {
            chineseStudySyncInFlight = false
            let waiters = chineseStudyDrainWaiters
            chineseStudyDrainWaiters.removeAll()
            for waiter in waiters {
                waiter.resume()
            }
        }

        let owner = binding.growthScope.ownerKey
        var syncedAny = false
        var receipt: ChineseStudyGrowthRewardReceipt?
        do {
            while !Task.isCancelled, try deviceBinding() == binding {
                let pending = try store.pendingOutbox(ownerKey: owner, limit: 20)
                guard !pending.isEmpty else { return (syncedAny, receipt) }

                for item in pending {
                    guard !Task.isCancelled, try deviceBinding() == binding else { return (syncedAny, receipt) }
                    let path: String
                    switch item.kind {
                    case .completeYesterdayFix:
                        path = "chinese-study/yesterday-fix/complete"
                    case .submitDictationSession:
                        path = "chinese-study/dictation/sessions"
                    case .submitHandwritingCheck:
                        path = "chinese-study/handwriting/checks"
                    case .addWords:
                        path = "chinese-study/words"
                    }

                    var upload = binding.request(path: path)
                    upload.httpMethod = "POST"
                    upload.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    upload.setValue(item.eventId, forHTTPHeaderField: "Idempotency-Key")
                    upload.httpBody = item.payload

                    let (data, response) = try await performRawRequest(upload)
                    guard try deviceBinding() == binding else { return (syncedAny, receipt) }

                    if (200...299).contains(response.statusCode) {
                        try store.acknowledge(eventIds: [item.eventId], ownerKey: owner)
                        syncedAny = true
                        if let parsed = (try? JSONDecoder().decode(PlatformChineseStudySubmitReceiptResponse.self, from: data))?.growthReward {
                            if item.eventId == eventId {
                                receipt = parsed
                            } else {
                                if chineseStudyRecentReceipts.count >= 32 {
                                    chineseStudyRecentReceipts.removeAll()
                                }
                                chineseStudyRecentReceipts[item.eventId] = parsed
                            }
                        }
                    } else if [400, 404, 409, 413, 422].contains(response.statusCode) {
                        let error = Self.decodeError(data)
                        if response.statusCode == 404, case let .rejected(code, _) = error, code == "NOT_FOUND" {
                            return (syncedAny, receipt) // Route not yet deployed.
                        }
                        try store.setRejection("HTTP \(response.statusCode) · \(error.localizedDescription)",
                                               eventId: item.eventId, ownerKey: owner)
                    } else {
                        if Self.decodeError(data).needsNewPairing {
                            try invalidateBinding(binding)
                        }
                        return (syncedAny, receipt)
                    }
                }
            }
        } catch {
            // Keep queued items persisted in XiaoyaDatabase for automatic retry when online.
        }
        return (syncedAny, receipt)
    }

    // MARK: - 小芽语文 v2 AI & Device Word Entry Endpoints

    public func addChineseStudyWords(
        words: [String],
        day: StudyDay,
        note: String = "孩子端录入",
        source: String = "homework_pinyin",
        eventId: String = UUID().uuidString
    ) async throws -> Int {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct Req: Encodable { let words: [String]; let day: String; let note: String; let source: String }
        var req = binding.request(path: "chinese-study/words")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(eventId, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(Req(words: words, day: day.rawValue, note: note, source: source))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudyAddWordsResponse.self, from: data).count) ?? words.count
    }

    public func addChineseStudyParentWords(
        rawText: String = "",
        entries: [PlatformChineseStudyWordCreateEntry] = [],
        source: String = "lesson_import",
        day: StudyDay,
        pinToday: Bool = false,
        gradeTerm: String = "",
        unitTag: String = "",
        lessonTag: String = "",
        wordKind: String = "vocab",
        lessonId: String? = nil,
        note: String = "家长词库录入",
        eventId: String = UUID().uuidString,
        expectedScope: PlatformGrowthScope? = nil
    ) async throws -> PlatformChineseStudyAddWordsResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard expectedScope == nil || expectedScope == binding.growthScope else { throw CancellationError() }
        struct Req: Encodable {
            let rawText: String
            let words: [PlatformChineseStudyWordCreateEntry]
            let source: String
            let day: String
            let pinToday: Bool
            let gradeTerm: String
            let unitTag: String
            let lessonTag: String
            let wordKind: String
            let lessonId: String?
            let note: String
        }
        var req = binding.request(path: "chinese-study/words")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(eventId, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(Req(
            rawText: rawText,
            words: entries,
            source: source,
            day: day.rawValue,
            pinToday: pinToday,
            gradeTerm: gradeTerm,
            unitTag: unitTag,
            lessonTag: lessonTag,
            wordKind: wordKind,
            lessonId: lessonId,
            note: note
        ))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyAddWordsResponse.self, from: data)
    }

    public func updateChineseStudyWord(
        wordId: String,
        patch: PlatformChineseStudyWordPatchRequest
    ) async throws -> DictationWord {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let encodedId = wordId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? wordId
        var req = binding.request(path: "chinese-study/words/\(encodedId)")
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(patch)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyWordResponse.self, from: data).word
    }

    public func updateChineseStudyLesson(
        lessonId: String,
        scheduledDay: String? = nil,
        status: String? = nil
    ) async throws -> DictationLesson {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct PatchPayload: Encodable {
            let scheduledDay: String?
            let status: String?
        }
        struct LessonResp: Decodable {
            let lesson: DictationLesson
        }
        let encodedId = lessonId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? lessonId
        var req = binding.request(path: "chinese-study/lessons/\(encodedId)")
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(PatchPayload(scheduledDay: scheduledDay, status: status))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(LessonResp.self, from: data).lesson
    }

    public func deleteChineseStudyWord(wordId: String) async throws -> PlatformChineseStudyDeleteWordResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let encodedId = wordId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? wordId
        var req = binding.request(path: "chinese-study/words/\(encodedId)")
        req.httpMethod = "DELETE"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyDeleteWordResponse.self, from: data)
    }

    public func batchActionChineseStudyWords(
        action: String,
        wordIds: [String],
        day: StudyDay
    ) async throws -> PlatformChineseStudyBatchActionResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct Req: Encodable { let action: String; let wordIds: [String]; let day: String }
        var req = binding.request(path: "chinese-study/words/batch-action")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Req(action: action, wordIds: wordIds, day: day.rawValue))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyBatchActionResponse.self, from: data)
    }

    public func extractChineseStudyWords(
        imageData: Data,
        mimeType: String = "image/jpeg"
    ) async throws -> [ChineseStudyExtractedWordCandidate] {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/words/extract-from-image")
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 85
        req.httpBody = imageData
        let (data, response) = try await performAIRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyWordExtractResponse.self, from: data).candidates
    }

    public func aiGradeChineseDictation(
        imageData: Data,
        targetWords: [String],
        exercises: [DictationExercise] = []
    ) async throws -> ChineseStudyDictationAIGradeResponse {
        try await aiGradeChineseDictation(imagesData: [imageData], targetWords: targetWords, exercises: exercises)
    }

    public func aiGradeChineseDictation(
        imagesData: [Data],
        targetWords: [String],
        exercises: [DictationExercise] = []
    ) async throws -> ChineseStudyDictationAIGradeResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !imagesData.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_STUDY_IMAGE", message: "请至少提供 1 页默写纸照片。")
        }
        var req = binding.request(path: "chinese-study/dictation/ai-grade")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = imagesData.count > 1 ? 130 : 90
        req.httpBody = try JSONEncoder().encode(DictationPhotoRequest(
            imagesData: imagesData,
            targetWords: targetWords, exercises: exercises
        ))
        let (data, response) = try await performAIRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseStudyDictationAIGradeResponse.self, from: data)
    }

    public func uploadChineseHandwritingPhoto(
        checkId: String,
        day: StudyDay,
        imageData: Data,
        mimeType: String = "image/jpeg"
    ) async throws -> String {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/photos")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [
                URLQueryItem(name: "checkId", value: checkId),
                URLQueryItem(name: "date", value: day.rawValue),
            ]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.httpBody = imageData
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyPhotoUploadResponse.self, from: data).url
    }

    public func aiScoreChineseHandwriting(
        checkId: String,
        day: StudyDay,
        imageData: Data,
        mimeType: String = "image/jpeg",
        paperType: String = ""
    ) async throws -> ChineseStudyHandwritingAIScoreResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/ai-score")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var items = [
                URLQueryItem(name: "checkId", value: checkId),
                URLQueryItem(name: "date", value: day.rawValue),
            ]
            if !paperType.isEmpty {
                items.append(URLQueryItem(name: "paperType", value: paperType))
            }
            comps.queryItems = items
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 85
        req.httpBody = imageData
        let (data, response) = try await performAIRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseStudyHandwritingAIScoreResponse.self, from: data)
    }

    public func selectChineseTomorrowGoal(
        checkId: String,
        day: StudyDay,
        goal: ChineseStudyTomorrowGoalOption
    ) async throws -> PlatformChineseStudyTomorrowGoalResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct Req: Encodable {
            let checkId: String
            let day: String
            let goal: ChineseStudyTomorrowGoalOption
        }
        var req = binding.request(path: "chinese-study/handwriting/tomorrow-goal")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Req(checkId: checkId, day: day.rawValue, goal: goal))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyTomorrowGoalResponse.self, from: data)
    }

    public func fetchChineseDictationCalendar(
        startDay: StudyDay? = nil,
        days: Int = 28,
        today: StudyDay? = nil
    ) async throws -> PlatformDictationCalendarResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/dictation/calendar")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var items = [URLQueryItem(name: "days", value: String(days))]
            if let startDay { items.append(URLQueryItem(name: "startDay", value: startDay.rawValue)) }
            if let today { items.append(URLQueryItem(name: "today", value: today.rawValue)) }
            comps.queryItems = items
            req.url = comps.url
        }
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformDictationCalendarResponse.self, from: data)
    }

    public func fetchChineseHandwritingProgress(
        days: Int = 21,
        endDay: StudyDay
    ) async throws -> ChineseStudyHandwritingProgressResponse? {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/progress")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [
                URLQueryItem(name: "days", value: String(days)),
                URLQueryItem(name: "endDay", value: endDay.rawValue),
            ]
            req.url = comps.url
        }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        if response.statusCode == 404 { return nil }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseStudyHandwritingProgressResponse.self, from: data)
    }

    /// Submits a dictation session directly online to get the immediate Growth Engine v4 reward receipt.
    public func submitChineseDictationSessionDirect(
        _ payload: ChineseStudyDictationSessionPayload,
        idempotencyKey: String
    ) async throws -> ChineseStudyGrowthRewardReceipt? {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/dictation/sessions")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudySubmitReceiptResponse.self, from: data))?.growthReward
    }

    public func syncChineseCurriculumCatalog(day: String? = nil) async throws {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/curriculum/sync")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: String] = [:]
        if let day { body["day"] = day }
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    public func shiftChineseLessons(
        fromDay: String,
        days: Int = 1,
        action: String? = nil
    ) async throws {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/lessons/shift")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct ShiftBody: Encodable {
            let fromDay: String
            let days: Int
            let action: String?
        }
        req.httpBody = try JSONEncoder().encode(
            ShiftBody(fromDay: fromDay, days: days, action: action)
        )
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    public func rebalanceChineseLessons(
        startDay: String,
        deadlineDay: String,
        maxLessonNo: Int? = nil,
        dryRun: Bool = false
    ) async throws {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/lessons/rebalance")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct RebalanceBody: Encodable {
            let startDay: String
            let deadlineDay: String
            let maxLessonNo: Int?
            let dryRun: Bool
        }
        req.httpBody = try JSONEncoder().encode(
            RebalanceBody(startDay: startDay, deadlineDay: deadlineDay, maxLessonNo: maxLessonNo, dryRun: dryRun)
        )
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    /// Fetches the latest authoritative Growth Engine v4 snapshot immediately after a study submission.
    public func fetchGrowthSnapshot(scope: PlatformGrowthScope) async throws -> PlatformGrowthSnapshot? {
        guard let binding = try deviceBinding(), binding.growthScope == scope else { return nil }
        let req = binding.request(path: "growth")
        let (data, response) = try await performRawRequest(req)
        guard response.statusCode == 200 else { return nil }
        return try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: data)
    }

    /// Directly redeems a parent real-world wish gift with an Idempotency-Key and returns the authoritative snapshot.
    public func redeemGrowthGift(
        giftId: String,
        idempotencyKey: String,
        scope: PlatformGrowthScope,
        cardCost: Int? = nil
    ) async throws -> PlatformGrowthGiftRedeemResponse {
        guard let binding = try deviceBinding(), binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let encodedId = giftId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? giftId
        var req = binding.request(path: "growth/gifts/\(encodedId)/redeem")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        if let cardCost {
            req.setValue(String(cardCost), forHTTPHeaderField: "X-Xiaoya-Card-Cost")
        }
        req.httpBody = Data("{}".utf8)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformGrowthGiftRedeemResponse.self, from: data)
    }

    /// Submits a handwriting check directly online to get the immediate Growth Engine v4 reward receipt.
    public func submitChineseHandwritingCheckDirect(
        _ payload: ChineseStudyHandwritingCheckPayload,
        idempotencyKey: String
    ) async throws -> ChineseStudyGrowthRewardReceipt? {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/checks")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudySubmitReceiptResponse.self, from: data))?.growthReward
    }

    // MARK: - Mandatory Recitation & Poetry Writing APIs

    public func fetchChineseRecitations(day: StudyDay) async throws -> ChineseRecitationDeviceSnapshot {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/recitations")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [URLQueryItem(name: "date", value: day.rawValue)]
            req.url = comps.url
        }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseRecitationDeviceSnapshot.self, from: data)
    }

    public func submitChineseRecitationSession(
        _ payload: ChineseRecitationSessionRequest
    ) async throws -> ChineseRecitationSessionResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/recitations/sessions")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseRecitationSessionResponse.self, from: data)
    }
}

// MARK: - Recitation Library Wire Models

public enum ChineseRecitationCategory: String, Codable, CaseIterable, Sendable {
    case poem
    case classical
    case passage
    case proverb

    public var displayName: String {
        switch self {
        case .poem: return "古诗"
        case .classical: return "文言文"
        case .passage: return "课文"
        case .proverb: return "日积月累"
        }
    }
}

public struct ChineseRecitationAnnotation: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(term)|\(meaning)|\(isTextbook)" }
    public let term: String
    public let meaning: String
    public let isTextbook: Bool

    public init(term: String, meaning: String, isTextbook: Bool = false) {
        self.term = term
        self.meaning = meaning
        self.isTextbook = isTextbook
    }

    private enum CodingKeys: String, CodingKey {
        case term, meaning, isTextbook
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.term = try container.decode(String.self, forKey: .term)
        self.meaning = try container.decode(String.self, forKey: .meaning)
        self.isTextbook = try container.decodeIfPresent(Bool.self, forKey: .isTextbook) ?? false
    }
}

public struct ChineseRecitationItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let titlePinyin: String
    public let author: String
    public let category: ChineseRecitationCategory
    public let gradeTerm: String
    public let unitTag: String
    public let lessonTag: String
    public let bodyLines: [String]
    public let clozeLines: [String]
    public let annotations: [ChineseRecitationAnnotation]
    public let translation: String
    public var status: String
    public var srsStage: Int
    public var nextReviewDay: String?
    public var lastReviewedDay: String?
    public var reviewCount: Int

    public init(
        id: String,
        title: String,
        titlePinyin: String = "",
        author: String = "",
        category: ChineseRecitationCategory = .poem,
        gradeTerm: String = "",
        unitTag: String = "",
        lessonTag: String = "",
        bodyLines: [String],
        clozeLines: [String] = [],
        annotations: [ChineseRecitationAnnotation] = [],
        translation: String = "",
        status: String = "active",
        srsStage: Int = 0,
        nextReviewDay: String? = nil,
        lastReviewedDay: String? = nil,
        reviewCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.titlePinyin = titlePinyin
        self.author = author
        self.category = category
        self.gradeTerm = gradeTerm
        self.unitTag = unitTag
        self.lessonTag = lessonTag
        self.bodyLines = bodyLines
        self.clozeLines = clozeLines
        self.annotations = annotations
        self.translation = translation
        self.status = status
        self.srsStage = srsStage
        self.nextReviewDay = nextReviewDay
        self.lastReviewedDay = lastReviewedDay
        self.reviewCount = reviewCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, titlePinyin, author, category, gradeTerm, unitTag, lessonTag
        case bodyLines, clozeLines, annotations, translation, status, srsStage
        case nextReviewDay, lastReviewedDay, reviewCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        titlePinyin = try c.decodeIfPresent(String.self, forKey: .titlePinyin) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        category = try c.decodeIfPresent(ChineseRecitationCategory.self, forKey: .category) ?? .poem
        gradeTerm = try c.decodeIfPresent(String.self, forKey: .gradeTerm) ?? ""
        unitTag = try c.decodeIfPresent(String.self, forKey: .unitTag) ?? ""
        lessonTag = try c.decodeIfPresent(String.self, forKey: .lessonTag) ?? ""
        bodyLines = try c.decodeIfPresent([String].self, forKey: .bodyLines) ?? []
        clozeLines = try c.decodeIfPresent([String].self, forKey: .clozeLines) ?? []
        annotations = try c.decodeIfPresent([ChineseRecitationAnnotation].self, forKey: .annotations) ?? []
        translation = try c.decodeIfPresent(String.self, forKey: .translation) ?? ""
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
        srsStage = try c.decodeIfPresent(Int.self, forKey: .srsStage) ?? 0
        nextReviewDay = try c.decodeIfPresent(String.self, forKey: .nextReviewDay)
        lastReviewedDay = try c.decodeIfPresent(String.self, forKey: .lastReviewedDay)
        reviewCount = try c.decodeIfPresent(Int.self, forKey: .reviewCount) ?? 0
    }

    public var hasTextbookAnnotations: Bool {
        annotations.contains(where: \.isTextbook)
    }

    /// Core title with trailing editorial parenthetical notes (e.g. `（第2自然段）`) stripped,
    /// matching `resolvedTitlePinyin` syllable count for title dictation slots.
    public var dictationTitleBase: String {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned
            .components(separatedBy: CharacterSet(charactersIn: "（("))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? cleaned
        return base.isEmpty ? cleaned : base
    }

    public var resolvedTitlePinyin: String {
        let trimmed = titlePinyin.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return Self.fallbackTitlePinyin(for: title)
    }

    public static func fallbackTitlePinyin(for rawTitle: String) -> String {
        let cleaned = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        let overrides: [String: String] = [
            "鹿柴": "lù zhài",
            "山行": "shān xíng",
            "望洞庭": "wàng dòng tíng",
            "夜书所见": "yè shū suǒ jiàn",
            "舟夜书所见": "zhōu yè shū suǒ jiàn",
            "所见": "suǒ jiàn",
            "早发白帝城": "zǎo fā bái dì chéng",
            "望天门山": "wàng tiān mén shān",
            "饮湖上初晴后雨": "yǐn hú shàng chū qíng hòu yǔ",
            "采莲曲": "cǎi lián qǔ",
            "司马光": "sī mǎ guāng",
        ]
        if let hit = overrides[cleaned] { return hit }
        let base = cleaned
            .components(separatedBy: CharacterSet(charactersIn: "（("))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? cleaned
        if let hit = overrides[base] { return hit }
        let mutable = NSMutableString(string: base.isEmpty ? cleaned : base)
        CFStringTransform(mutable, nil, kCFStringTransformMandarinLatin, false)
        return (mutable as String)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

public struct ChineseRecitationDeviceSnapshot: Codable, Equatable, Sendable {
    public let day: String
    public let items: [ChineseRecitationItem]
    public let dueItemIds: [String]
    public let completedTodayIds: [String]

    public init(day: String, items: [ChineseRecitationItem], dueItemIds: [String], completedTodayIds: [String]) {
        self.day = day
        self.items = items
        self.dueItemIds = dueItemIds
        self.completedTodayIds = completedTodayIds
    }
}

public struct ChineseRecitationSessionRequest: Codable, Equatable, Sendable {
    public let sessionId: String
    public let itemId: String
    public let day: String
    public let mode: String
    public let missedIndices: [Int]
    public let missedTitle: Bool
    public let missedAuthor: Bool
    public let missedAnnotationIndices: [Int]
    public let annotationTotal: Int

    public init(
        itemId: String,
        day: String,
        mode: String,
        missedIndices: [Int],
        missedTitle: Bool = false,
        missedAuthor: Bool = false,
        missedAnnotationIndices: [Int] = [],
        annotationTotal: Int = 0,
        sessionId: String = UUID().uuidString
    ) {
        self.sessionId = sessionId
        self.itemId = itemId
        self.day = day
        self.mode = mode
        self.missedIndices = missedIndices
        self.missedTitle = missedTitle
        self.missedAuthor = missedAuthor
        self.missedAnnotationIndices = missedAnnotationIndices
        self.annotationTotal = annotationTotal
    }
}

public struct ChineseRecitationSessionResponse: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: String
    public let mode: String
    public let totalLines: Int
    public let correctLines: Int
    public let missedIndices: [Int]
    public let missedTitle: Bool
    public let missedAuthor: Bool
    public let missedAnnotationIndices: [Int]
    public let annotationTotal: Int
    public let totalItems: Int
    public let correctItems: Int
    public let item: ChineseRecitationItem
    public let reward: ChineseStudyGrowthRewardReceipt?

    private enum CodingKeys: String, CodingKey {
        case sessionId, day, mode, totalLines, correctLines, missedIndices
        case missedTitle, missedAuthor, missedAnnotationIndices, annotationTotal
        case totalItems, correctItems, item, reward
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        day = try c.decode(String.self, forKey: .day)
        mode = try c.decode(String.self, forKey: .mode)
        totalLines = try c.decode(Int.self, forKey: .totalLines)
        correctLines = try c.decode(Int.self, forKey: .correctLines)
        missedIndices = try c.decodeIfPresent([Int].self, forKey: .missedIndices) ?? []
        missedTitle = try c.decodeIfPresent(Bool.self, forKey: .missedTitle) ?? false
        missedAuthor = try c.decodeIfPresent(Bool.self, forKey: .missedAuthor) ?? false
        missedAnnotationIndices = try c.decodeIfPresent([Int].self, forKey: .missedAnnotationIndices) ?? []
        annotationTotal = try c.decodeIfPresent(Int.self, forKey: .annotationTotal) ?? 0
        totalItems = try c.decodeIfPresent(Int.self, forKey: .totalItems) ?? totalLines
        correctItems = try c.decodeIfPresent(Int.self, forKey: .correctItems) ?? correctLines
        item = try c.decode(ChineseRecitationItem.self, forKey: .item)
        reward = try c.decodeIfPresent(ChineseStudyGrowthRewardReceipt.self, forKey: .reward)
    }
}

public struct ChineseRecitationAIGradeAnnotationTarget: Codable, Equatable, Sendable {
    public let index: Int
    public let term: String
    public let meaning: String

    public init(index: Int, term: String, meaning: String) {
        self.index = index
        self.term = term
        self.meaning = meaning
    }
}

public struct ChineseRecitationAIGradeItem: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let section: String
    public let index: Int
    public let label: String
    public let term: String
    public let expected: String
    public let recognizedText: String
    public let isWrong: Bool
    public let needsReview: Bool?
    public var requiresConfirmation: Bool {
        needsReview == true || ["missing", "unverified", "unmatched"].contains(errorType)
    }
    public let errorType: String
    public let reason: String
    public let pageIndex: Int?
    public let bbox: [Double]?

    public init(
        id: String,
        section: String,
        index: Int = 0,
        label: String = "",
        term: String = "",
        expected: String = "",
        recognizedText: String = "",
        isWrong: Bool = false,
        errorType: String = "correct",
        reason: String = "",
        pageIndex: Int? = nil,
        bbox: [Double]? = nil,
        needsReview: Bool? = nil
    ) {
        self.id = id
        self.section = section
        self.index = index
        self.label = label
        self.term = term
        self.expected = expected
        self.recognizedText = recognizedText
        self.isWrong = isWrong
        self.errorType = errorType
        self.reason = reason
        self.pageIndex = pageIndex
        self.bbox = bbox
        self.needsReview = needsReview
    }

    private enum CodingKeys: String, CodingKey {
        case id, section, index, label, term, expected, recognizedText, isWrong, errorType, reason, pageIndex, bbox, needsReview
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        section = try c.decodeIfPresent(String.self, forKey: .section) ?? "body"
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        term = try c.decodeIfPresent(String.self, forKey: .term) ?? ""
        expected = try c.decodeIfPresent(String.self, forKey: .expected) ?? ""
        recognizedText = try c.decodeIfPresent(String.self, forKey: .recognizedText) ?? ""
        let verdict = try c.decodeIfPresent(Bool.self, forKey: .isWrong)
        isWrong = verdict ?? false
        needsReview = verdict == nil ? true : try c.decodeIfPresent(Bool.self, forKey: .needsReview)
        errorType = try c.decodeIfPresent(String.self, forKey: .errorType) ?? (isWrong ? "wrong_char" : "correct")
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        pageIndex = try c.decodeIfPresent(Int.self, forKey: .pageIndex)
        bbox = try c.decodeIfPresent([Double].self, forKey: .bbox)
    }
}

public struct ChineseRecitationAIGradeResponse: Codable, Equatable, Sendable {
    public let items: [ChineseRecitationAIGradeItem]
    public let totalCount: Int
    public let wrongCount: Int
    public let correctCount: Int
    public let pageCount: Int
    public let overallComment: String

    private enum CodingKeys: String, CodingKey {
        case items, totalCount, wrongCount, correctCount, pageCount, overallComment
    }

    public init(
        items: [ChineseRecitationAIGradeItem],
        totalCount: Int,
        wrongCount: Int,
        correctCount: Int,
        pageCount: Int = 1,
        overallComment: String = ""
    ) {
        self.items = items
        self.totalCount = totalCount
        self.wrongCount = wrongCount
        self.correctCount = correctCount
        self.pageCount = pageCount
        self.overallComment = overallComment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([ChineseRecitationAIGradeItem].self, forKey: .items) ?? []
        totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount) ?? items.count
        wrongCount = try c.decodeIfPresent(Int.self, forKey: .wrongCount) ?? items.filter(\.isWrong).count
        correctCount = try c.decodeIfPresent(Int.self, forKey: .correctCount) ?? max(0, totalCount - wrongCount)
        pageCount = try c.decodeIfPresent(Int.self, forKey: .pageCount) ?? 1
        overallComment = try c.decodeIfPresent(String.self, forKey: .overallComment) ?? ""
    }
}

private struct RecitationPhotoGradeRequest: Encodable {
    let imageBase64: String
    let imagesBase64: [String]?
    let title: String
    let author: String
    let bodyLines: [String]
    let annotations: [ChineseRecitationAIGradeAnnotationTarget]

    init(
        imagesData: [Data],
        title: String,
        author: String,
        bodyLines: [String],
        annotations: [ChineseRecitationAIGradeAnnotationTarget]
    ) {
        let encoded = imagesData.map { $0.base64EncodedString() }
        self.imageBase64 = encoded.first ?? ""
        self.imagesBase64 = encoded.count > 1 ? encoded : nil
        self.title = title
        self.author = author
        self.bodyLines = bodyLines
        self.annotations = annotations
    }
}

// MARK: - Real-Time SSE Streaming Events for Chinese Photo Grading

public enum ChineseStudyAIStreamEvent: Equatable, Sendable {
    case stage(stage: String, label: String, progress: Double)
    case thinkingDelta(String)
    case firstImpression(ChineseStudyFirstImpression)
    case pageStats(ChineseStudyPageStats)
    case wordItem(ChineseStudyDictationAIGradeItem)
    case recitationItem(ChineseRecitationAIGradeItem)
    case handwritingDimension(dimension: String, score: Int, tag: String, checks: [Bool]?, comment: String)
    case deduction(ChineseStudyDeductionAnnotation)
    case bestChar(ChineseStudyBestChar)
    case fixChar(HandwritingFixChar)
    case tomorrowGoal(ChineseStudyTomorrowGoalOption)
    case previousGoalCheck(ChineseStudyPreviousGoalCheck)
    case parentTip(String)
    case wordCandidate(ChineseStudyExtractedWordCandidate)
}

private final class ChineseAIStreamNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private struct ChineseAIStageDTO: Decodable, Sendable { let stage: String; let label: String; let progress: Double }
private struct ChineseAIThinkingDTO: Decodable, Sendable { let delta: String }
private struct ChineseAIStreamErrorDTO: Decodable, Sendable { let code: String; let message: String }
private struct ChineseAIItemKindDTO: Decodable, Sendable { let kind: String }
private struct ChineseAIDimensionDTO: Decodable, Sendable { let dimension: String; let score: Int; let tag: String?; let checks: [Bool]?; let comment: String }
private struct ChineseAIParentTipDTO: Decodable, Sendable { let text: String }

private enum ChineseAIStreamSessionHook {
    static let lock = NSLock()
    nonisolated(unsafe) static var protocolClasses: [AnyClass]? = nil
}

extension PlatformPairingClient {
    static func setChineseAIStreamProtocolClassesForTesting(_ classes: [AnyClass]?) {
        ChineseAIStreamSessionHook.lock.withLock {
            ChineseAIStreamSessionHook.protocolClasses = classes
        }
    }

    public static let chineseAIStreamTimeoutForRequest: TimeInterval = 90
    public static let chineseAIStreamTimeoutForResource: TimeInterval = 180

    private static func makeChineseAIStreamSession(for url: URL?) -> URLSession {
        let config = XiaoyaPlatformHTTP.ephemeralConfiguration(for: url)
        config.timeoutIntervalForRequest = chineseAIStreamTimeoutForRequest
        config.timeoutIntervalForResource = chineseAIStreamTimeoutForResource
        config.httpShouldSetCookies = false
        config.urlCache = nil
        if let custom = ChineseAIStreamSessionHook.lock.withLock({ ChineseAIStreamSessionHook.protocolClasses }) {
            config.protocolClasses = custom + (config.protocolClasses ?? [])
        }
        return URLSession(configuration: config, delegate: ChineseAIStreamNoRedirectDelegate(), delegateQueue: nil)
    }

    public func streamExtractChineseStudyWords(
        imageData: Data,
        mimeType: String = "image/jpeg",
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> [ChineseStudyExtractedWordCandidate] {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/words/extract-from-image")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [URLQueryItem(name: "stream", value: "1")]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 100
        req.httpBody = imageData
        let response: PlatformChineseStudyWordExtractResponse = try await performChineseAIStream(
            request: req, binding: binding, onEvent: onEvent
        )
        return response.candidates
    }

    public func streamAIGradeChineseDictation(
        imageData: Data,
        targetWords: [String],
        exercises: [DictationExercise] = [],
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> ChineseStudyDictationAIGradeResponse {
        try await streamAIGradeChineseDictation(
            imagesData: [imageData],
            targetWords: targetWords,
            exercises: exercises,
            onEvent: onEvent
        )
    }

    public func streamAIGradeChineseDictation(
        imagesData: [Data],
        targetWords: [String],
        exercises: [DictationExercise] = [],
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> ChineseStudyDictationAIGradeResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !imagesData.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_STUDY_IMAGE", message: "请至少提供 1 页默写纸照片。")
        }
        var req = binding.request(path: "chinese-study/dictation/ai-grade")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [URLQueryItem(name: "stream", value: "1")]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = imagesData.count > 1 ? 150 : 110
        req.httpBody = try JSONEncoder().encode(DictationPhotoRequest(
            imagesData: imagesData,
            targetWords: targetWords, exercises: exercises
        ))
        return try await performChineseAIStream(request: req, binding: binding, onEvent: onEvent)
    }

    public func streamAIGradeChineseRecitation(
        imagesData: [Data],
        title: String,
        author: String,
        bodyLines: [String],
        annotations: [ChineseRecitationAIGradeAnnotationTarget],
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> ChineseRecitationAIGradeResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !imagesData.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_STUDY_IMAGE", message: "请至少提供 1 页默写纸照片。")
        }
        var req = binding.request(path: "chinese-study/recitations/ai-grade")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [URLQueryItem(name: "stream", value: "1")]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = imagesData.count > 1 ? 150 : 110
        req.httpBody = try JSONEncoder().encode(RecitationPhotoGradeRequest(
            imagesData: imagesData,
            title: title,
            author: author,
            bodyLines: bodyLines,
            annotations: annotations
        ))
        return try await performChineseAIStream(request: req, binding: binding, onEvent: onEvent)
    }

    public func streamAIScoreChineseHandwriting(
        checkId: String,
        day: StudyDay,
        imageData: Data,
        mimeType: String = "image/jpeg",
        paperType: String = "",
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> ChineseStudyHandwritingAIScoreResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/ai-score")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var items = [
                URLQueryItem(name: "checkId", value: checkId),
                URLQueryItem(name: "date", value: day.rawValue),
                URLQueryItem(name: "stream", value: "1"),
            ]
            if !paperType.isEmpty {
                items.append(URLQueryItem(name: "paperType", value: paperType))
            }
            comps.queryItems = items
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 100
        req.httpBody = imageData
        return try await performChineseAIStream(request: req, binding: binding, onEvent: onEvent)
    }

    private func performChineseAIStream<Result: Decodable & Sendable>(
        request: URLRequest,
        binding: PlatformDeviceBinding,
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> Result {
        let session = Self.makeChineseAIStreamSession(for: request.url)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformPairingError.invalidResponse
        }
        if !(200...299).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                guard body.count < 65_536 else { break }
                body.append(byte)
            }
            let err = Self.decodeError(body)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }

        let decoder = JSONDecoder()
        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if contentType.contains("application/json") {
            var body = Data()
            for try await byte in bytes {
                guard body.count < 512 * 1024 else { throw PlatformPairingError.invalidResponse }
                body.append(byte)
            }
            return try decoder.decode(Result.self, from: body)
        }

        var currentEvent = ""
        var dataLines: [String] = []
        var lineBuffer = Data()
        var finalResult: Result?

        for try await byte in bytes {
            try Task.checkCancellation()
            if byte != 0x0A {
                guard lineBuffer.count < 262_144 else { throw PlatformPairingError.invalidResponse }
                lineBuffer.append(byte)
                continue
            }
            if lineBuffer.last == 0x0D { lineBuffer.removeLast() }
            let line = String(data: lineBuffer, encoding: .utf8) ?? ""
            lineBuffer.removeAll(keepingCapacity: true)
            if line.isEmpty {
                if let decoded: Result = try await Self.dispatchChineseAIFrame(
                    event: currentEvent,
                    dataLines: dataLines,
                    decoder: decoder,
                    onEvent: onEvent
                ) {
                    finalResult = decoded
                }
                currentEvent = ""
                dataLines.removeAll(keepingCapacity: true)
                continue
            }
            if line.hasPrefix(":") { continue }
            if line.hasPrefix("event:") {
                currentEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                dataLines.append(line.dropFirst(5).trimmingCharacters(in: .whitespaces))
            }
        }
        if !lineBuffer.isEmpty {
            if lineBuffer.last == 0x0D { lineBuffer.removeLast() }
            let line = String(data: lineBuffer, encoding: .utf8) ?? ""
            lineBuffer.removeAll(keepingCapacity: true)
            if !line.hasPrefix(":") {
                if line.hasPrefix("event:") {
                    currentEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    dataLines.append(line.dropFirst(5).trimmingCharacters(in: .whitespaces))
                }
            }
        }
        if let decoded: Result = try await Self.dispatchChineseAIFrame(
            event: currentEvent,
            dataLines: dataLines,
            decoder: decoder,
            onEvent: onEvent
        ) {
            finalResult = decoded
        }
        guard let result = finalResult else {
            throw PlatformPairingError.invalidResponse
        }
        return result
    }

    private static func dispatchChineseAIFrame<Result: Decodable & Sendable>(
        event: String,
        dataLines: [String],
        decoder: JSONDecoder,
        onEvent: @escaping @Sendable (ChineseStudyAIStreamEvent) async -> Void
    ) async throws -> Result? {
        guard !dataLines.isEmpty else { return nil }
        let joined = dataLines.joined(separator: "\n")
        guard let payloadData = joined.data(using: .utf8) else { return nil }
        switch event {
        case "stage":
            if let dto = try? decoder.decode(ChineseAIStageDTO.self, from: payloadData) {
                await onEvent(.stage(stage: dto.stage, label: dto.label, progress: dto.progress))
            }
        case "thinking":
            if let dto = try? decoder.decode(ChineseAIThinkingDTO.self, from: payloadData), !dto.delta.isEmpty {
                await onEvent(.thinkingDelta(dto.delta))
            }
        case "item":
            if let kindDTO = try? decoder.decode(ChineseAIItemKindDTO.self, from: payloadData) {
                switch kindDTO.kind {
                case "firstImpression":
                    if let imp = try? decoder.decode(ChineseStudyFirstImpression.self, from: payloadData) {
                        await onEvent(.firstImpression(imp))
                    }
                case "pageStats":
                    if let stats = try? decoder.decode(ChineseStudyPageStats.self, from: payloadData) {
                        await onEvent(.pageStats(stats))
                    }
                case "word":
                    if let item = try? decoder.decode(ChineseStudyDictationAIGradeItem.self, from: payloadData) {
                        await onEvent(.wordItem(item))
                    }
                case "recitationItem":
                    if let item = try? decoder.decode(ChineseRecitationAIGradeItem.self, from: payloadData) {
                        await onEvent(.recitationItem(item))
                    }
                case "dimension":
                    if let dim = try? decoder.decode(ChineseAIDimensionDTO.self, from: payloadData) {
                        await onEvent(.handwritingDimension(dimension: dim.dimension, score: dim.score, tag: dim.tag ?? "", checks: dim.checks, comment: dim.comment))
                    }
                case "deduction":
                    if let ann = try? decoder.decode(ChineseStudyDeductionAnnotation.self, from: payloadData) {
                        await onEvent(.deduction(ann))
                    }
                case "bestChar":
                    if let best = try? decoder.decode(ChineseStudyBestChar.self, from: payloadData) {
                        await onEvent(.bestChar(best))
                    }
                case "fixChar":
                    if let fix = try? decoder.decode(HandwritingFixChar.self, from: payloadData) {
                        await onEvent(.fixChar(fix))
                    }
                case "tomorrowGoal":
                    if let goal = try? decoder.decode(ChineseStudyTomorrowGoalOption.self, from: payloadData) {
                        await onEvent(.tomorrowGoal(goal))
                    }
                case "previousGoalCheck":
                    if let check = try? decoder.decode(ChineseStudyPreviousGoalCheck.self, from: payloadData) {
                        await onEvent(.previousGoalCheck(check))
                    }
                case "parentTip":
                    if let tip = try? decoder.decode(ChineseAIParentTipDTO.self, from: payloadData), !tip.text.isEmpty {
                        await onEvent(.parentTip(tip.text))
                    }
                case "candidate":
                    if let cand = try? decoder.decode(ChineseStudyExtractedWordCandidate.self, from: payloadData) {
                        await onEvent(.wordCandidate(cand))
                    }
                default:
                    break
                }
            }
        case "error":
            if let err = try? decoder.decode(ChineseAIStreamErrorDTO.self, from: payloadData) {
                throw PlatformPairingError.rejected(code: err.code, message: err.message)
            }
            throw PlatformPairingError.invalidResponse
        case "result":
            return try decoder.decode(Result.self, from: payloadData)
        default:
            break
        }
        return nil
    }
}
