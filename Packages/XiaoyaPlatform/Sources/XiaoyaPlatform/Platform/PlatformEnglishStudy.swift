import Foundation
import XiaoyaCore

// MARK: - Wire DTOs for 小芽英语 (/api/v1/device/english/*)

public struct EnglishPosEntry: Codable, Equatable, Sendable {
    public let pos: String
    public let zh: String

    public init(pos: String = "", zh: String) {
        self.pos = pos
        self.zh = zh
    }
}

public struct EnglishPhonicsTip: Codable, Equatable, Sendable, Hashable {
    public let part: String
    public let ipa: String
    public let tip: String
    public let audioUrl: String?
    public let audioIpa: String?

    public init(
        part: String = "",
        ipa: String = "",
        tip: String,
        audioUrl: String? = nil,
        audioIpa: String? = nil
    ) {
        self.part = part
        self.ipa = ipa
        self.tip = tip
        self.audioUrl = audioUrl
        self.audioIpa = audioIpa
    }

    public var playableAudioUrl: String? {
        guard let raw = audioUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasPrefix("/api/v1/device/english/phonics/") else {
            return nil
        }
        return raw
    }
}

public struct EnglishWordItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let word: String
    public let normalizedWord: String
    public let sourceType: String
    public let sourceLabel: String
    public let tagBook: String
    public let tagUnit: String
    public let tagLesson: String
    public let phoneticUs: String
    public let posList: [EnglishPosEntry]
    public let zhSummary: String
    public let syllables: String
    public let pronunciationChunks: [String]
    public let phonics: [EnglishPhonicsTip]
    public let structureHint: String
    public let mnemonicHint: String
    public let imageAssetPath: String
    public let imageUrl: String
    public let exampleEn: String
    public let exampleZh: String
    public let enrichmentStatus: String
    public let status: String
    public let masteryLevel: String?
    public let curveTrack: String?
    public let wrongEbbinghausDone: Int?
    public let recognitionCount: Int?
    public let recognitionWrongCount: Int?
    public let pinnedDay: String?
    public let isCustomAdded: Bool?
    public let dictationCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let correctStreak: Int
    public let familiarSkimmed: Bool
    public let srsStage: Int
    public let nextReviewDay: String
    public let plannedDay: String?
    public let plannedBucket: String?
    public let plannedReason: String?
    public let plannedSlotTitle: String?
    public let plannedIsOverdue: Bool?

    // Keep the selected textbook sense separate from the child's shared progress ID.
    public fileprivate(set) var sourceEntryID: String? = nil
    public var selectionID: String { sourceEntryID ?? id }

    public var needsMistakeReview: Bool {
        status == "wrong" || (curveTrack == "wrong" && status != "mastered" && status != "ignored")
    }

    public var isThreeSkills: Bool {
        masteryLevel == "three_skills"
    }

    public var masteryLevelLabel: String {
        isThreeSkills ? "三会 · 听读认" : "四会 · 默写"
    }

    public var primaryPos: String {
        posList.first?.pos ?? ""
    }

    public var statusLabel: String {
        switch status {
        case "mastered": return "已会"
        case "wrong": return "错误"
        case "learning": return "待巩固"
        default: return "新学"
        }
    }

    public var displayChunks: [String] {
        let cleaned = pronunciationChunks.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if !cleaned.isEmpty { return cleaned }
        let split = syllables.split(separator: "·").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return split.isEmpty ? [word] : split
    }

    public var tagSummary: String {
        [tagBook, tagUnit, tagLesson].filter { !$0.isEmpty }.joined(separator: " / ")
    }
}

public struct EnglishUnitLessonRef: Codable, Equatable, Sendable, Hashable {
    public let unit: String
    public let lesson: String?

    public init(unit: String, lesson: String? = nil) {
        self.unit = unit
        self.lesson = lesson
    }
}

public struct EnglishPlanScope: Codable, Equatable, Sendable {
    public let book: String?
    public let units: [String]?
    public let lessons: [String]?
    public let unitLessons: [EnglishUnitLessonRef]?
    public let groups: [EnglishPlanScope]?
    public let wordIds: [String]?
    public let orderMode: String?
    public let limit: Int?
    public let onlyWrong: Bool?
    public let includeMastered: Bool?

    public init(
        book: String? = nil,
        units: [String]? = nil,
        lessons: [String]? = nil,
        unitLessons: [EnglishUnitLessonRef]? = nil,
        groups: [EnglishPlanScope]? = nil,
        wordIds: [String]? = nil,
        orderMode: String? = nil,
        limit: Int? = nil,
        onlyWrong: Bool? = nil,
        includeMastered: Bool? = nil
    ) {
        self.book = book
        self.units = units
        self.lessons = lessons
        self.unitLessons = unitLessons
        self.groups = groups
        self.wordIds = wordIds
        self.orderMode = orderMode
        self.limit = limit
        self.onlyWrong = onlyWrong
        self.includeMastered = includeMastered
    }
}

public struct EnglishWordbookUnitSummary: Codable, Equatable, Identifiable, Sendable {
    public let unitTag: String
    public let label: String?
    public let count: Int
    public let builtinCount: Int?
    public let customCount: Int?
    public var id: String { unitTag }
}

public struct EnglishWordbookCategory: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let sortOrder: Int?
    public let isBuiltin: Bool?

    public init(id: String, name: String, sortOrder: Int? = nil, isBuiltin: Bool? = nil) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.isBuiltin = isBuiltin
    }
}

public struct EnglishWordbookSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let code: String
    public let title: String
    public let level: String
    public let tier: String?
    public let categoryId: String?
    public let categoryName: String?
    public let isPinned: Bool?
    public let isHidden: Bool?
    public let sortOrder: Int?
    public let coverColor: String?
    public let masteredCount: Int?
    public let description: String
    public let wordCount: Int
    public let builtinWordCount: Int?
    public let customAddedCount: Int?
    public let isPublic: Bool?
    public let units: [EnglishWordbookUnitSummary]?

    public var effectiveIsPinned: Bool {
        if let isPinned { return isPinned }
        return tier == "primary"
    }

    public var effectiveIsHidden: Bool {
        isHidden ?? false
    }

    public var isCustomBook: Bool {
        isPublic == false || level.uppercased() == "CUSTOM"
    }

    public var effectiveCategoryName: String {
        let trimmed = (categoryName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return isCustomBook ? "家庭自建" : "词库"
    }

    public var effectiveMasteredCount: Int {
        min(wordCount, max(0, masteredCount ?? 0))
    }

    public var masteryRatio: Double {
        guard wordCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(effectiveMasteredCount) / Double(wordCount)))
    }

    public var shortCoverBadge: String {
        if code.hasPrefix("CUSTOM_") {
            return String(title.prefix(3))
        }
        return String(code.prefix(6))
    }

    public var shortLevelLabel: String {
        if isCustomBook { return "自建" }
        switch level.uppercased() {
        case "PRIMARY": return "小学"
        case "JUNIOR": return "初中"
        case "SENIOR": return "高中"
        case "KET": return "A2"
        case "PET": return "B1"
        case "FCE": return "B2"
        case "CET4": return "四级"
        case "CET6": return "六级"
        case "ACADEMIC": return "学术"
        case "IELTS": return "雅思"
        case "TOEFL": return "托福"
        default: return level
        }
    }
}

public struct EnglishWordbooksResponse: Codable, Equatable, Sendable {
    public let wordbooks: [EnglishWordbookSummary]
    public let categories: [EnglishWordbookCategory]?
}

public struct EnglishWordbookEntryItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let wordId: String?
    public let bookId: String
    public let bookCode: String
    public let unitTag: String
    public let lessonTag: String
    public let sortOrder: Int
    public let word: String
    public let normalizedWord: String
    public let phoneticUs: String
    public let posList: [EnglishPosEntry]
    public let zhSummary: String
    public let syllables: String
    public let pronunciationChunks: [String]
    public let phonics: [EnglishPhonicsTip]
    public let structureHint: String
    public let mnemonicHint: String
    public let imageAssetPath: String
    public let imageUrl: String
    public let exampleEn: String
    public let exampleZh: String
    public let inPersonal: Bool
    public let personalWordId: String?
    public let masteryLevel: String?
    public let curveTrack: String?
    public let wrongEbbinghausDone: Int?
    public let isCustomAdded: Bool?
    public let status: String?
    public let dictationCount: Int?
    public let correctCount: Int?
    public let wrongCount: Int?
    public let correctStreak: Int?
    public let recognitionCount: Int?
    public let recognitionWrongCount: Int?
    public let srsStage: Int?
    public let pinnedDay: String?
    public let familiarSkimmed: Bool?
    public let nextReviewDay: String?
    public let plannedDay: String?
    public let plannedBucket: String?
    public let plannedReason: String?
    public let plannedSlotTitle: String?
    public let plannedIsOverdue: Bool?

    public var asWordItem: EnglishWordItem {
        let resolvedId = (personalWordId?.isEmpty == false) ? personalWordId! : ((wordId?.isEmpty == false) ? wordId! : id)
        var item = EnglishWordItem(
            id: resolvedId,
            word: word,
            normalizedWord: normalizedWord,
            sourceType: (isCustomAdded == true) ? "custom" : "wordbook",
            sourceLabel: bookCode,
            tagBook: bookCode,
            tagUnit: unitTag,
            tagLesson: lessonTag,
            phoneticUs: phoneticUs,
            posList: posList,
            zhSummary: zhSummary,
            syllables: syllables,
            pronunciationChunks: pronunciationChunks,
            phonics: phonics,
            structureHint: structureHint,
            mnemonicHint: mnemonicHint,
            imageAssetPath: imageAssetPath,
            imageUrl: imageUrl,
            exampleEn: exampleEn,
            exampleZh: exampleZh,
            enrichmentStatus: "ready",
            status: status ?? "new",
            masteryLevel: masteryLevel ?? "four_skills",
            curveTrack: curveTrack,
            wrongEbbinghausDone: wrongEbbinghausDone,
            recognitionCount: recognitionCount,
            recognitionWrongCount: recognitionWrongCount,
            pinnedDay: pinnedDay,
            isCustomAdded: isCustomAdded,
            dictationCount: dictationCount ?? 0,
            correctCount: correctCount ?? 0,
            wrongCount: wrongCount ?? 0,
            correctStreak: correctStreak ?? 0,
            familiarSkimmed: familiarSkimmed ?? false,
            srsStage: srsStage ?? 0,
            nextReviewDay: nextReviewDay ?? "",
            plannedDay: plannedDay,
            plannedBucket: plannedBucket,
            plannedReason: plannedReason,
            plannedSlotTitle: plannedSlotTitle,
            plannedIsOverdue: plannedIsOverdue
        )
        item.sourceEntryID = id
        return item
    }
}

public struct EnglishWordbookEntriesResponse: Codable, Equatable, Sendable {
    public let total: Int
    public let customCount: Int?
    public let limit: Int
    public let offset: Int
    public let entries: [EnglishWordbookEntryItem]
}

public struct EnglishDictationPlan: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let planKind: String
    public let scope: EnglishPlanScope?
    public let weekdays: [Int]
    public let dailyCount: Int
    public let promptMode: String
    public let scheduledDay: String
    public let status: String
    public let matchedCount: Int?
    public let poolCount: Int?
    public let previewWords: [String]?
    public let completedToday: Bool?
}

public struct EnglishReviewPlan: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let scheduledDay: String
    public let scope: EnglishPlanScope?
    public let mode: String
    public let promptMode: String
    public let status: String
    public let matchedCount: Int?
    public let poolCount: Int?
    public let previewWords: [String]?
    public let completedToday: Bool?
}

public enum EnglishSidebarShortcut: Identifiable, Equatable, Sendable {
    case mistakes
    case book(EnglishWordbookSummary)

    public var id: String {
        switch self {
        case .mistakes: return "mistakes"
        case let .book(book): return "BOOK:" + book.id
        }
    }

    public var title: String {
        switch self {
        case .mistakes: return "错题本"
        case let .book(book): return book.title
        }
    }

    public static func choices(in books: [EnglishWordbookSummary]) -> [Self] {
        [.mistakes] + books.filter { !$0.effectiveIsHidden }.map(Self.book)
    }

    public static func resolve(_ keys: [String], in books: [EnglishWordbookSummary]) -> [Self] {
        let available = choices(in: books)
        var seen = Set<String>()
        return keys.compactMap { key in
            guard seen.insert(key).inserted else { return nil }
            return available.first { $0.id == key }
        }
    }
}

public struct EnglishSettings: Codable, Equatable, Sendable {
    public let ebbinghausIntervals: [Int]
    public let dailyReviewLimit: Int
    public let wrongResetPolicy: String
    public let masteryRule: String
    public let defaultPromptMode: String
    public let ttsRate: Double
    public let ttsRepeats: Int
    public let lookupAutoAdd: Bool
    public let homeworkSyncEnabled: Bool

    public var sidebarShortcuts: [String]? = nil

    public static let defaultValue = EnglishSettings(
        ebbinghausIntervals: [1, 2, 4, 7, 15, 30],
        dailyReviewLimit: 20,
        wrongResetPolicy: "reset_to_zero",
        masteryRule: "ebbinghaus_7",
        defaultPromptMode: "zh",
        ttsRate: 0.9,
        ttsRepeats: 2,
        lookupAutoAdd: true,
        homeworkSyncEnabled: true
    )
}

public struct EnglishTodayCounts: Codable, Equatable, Sendable {
    public let new: Int
    public let learning: Int
    public let wrong: Int
    public let mastered: Int
    public let total: Int
    public let due: Int

    public static let empty = EnglishTodayCounts(new: 0, learning: 0, wrong: 0, mastered: 0, total: 0, due: 0)
}

public struct EnglishSession: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let sessionDay: String
    public let kind: String
    public let planId: String?
    public let promptMode: String
    public let wordIds: [String]
    public let totalCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let durationSec: Int
    public let status: String
}

public struct EnglishTodaySnapshot: Codable, Equatable, Sendable {
    public let day: String
    public let counts: EnglishTodayCounts
    public let dueWords: [EnglishWordItem]
    public let threeSkillsDueWords: [EnglishWordItem]?
    public let calendarToday: EnglishCalendarDay?
    public let studyActivities: [EnglishStudyActivity]?
    public let studySummary: EnglishStudySummary?
    public let calendarMissedSlots: [EnglishCalendarMissedSlot]?
    public let wrongWords: [EnglishWordItem]?
    public let todayPlans: [EnglishDictationPlan]
    public let includesLegacyPlanActivities: Bool?
    public let todayReviewPlans: [EnglishReviewPlan]
    public let upcomingReviewPlans: [EnglishReviewPlan]
    public let wordbooks: [EnglishWordbookSummary]?
    public let wordbookCategories: [EnglishWordbookCategory]?
    public let sessions: [EnglishSession]
    public let settings: EnglishSettings
}

public struct EnglishTextbookPlacement: Codable, Equatable, Identifiable, Sendable {
    public let bookId: String
    public let bookCode: String
    public let bookTitle: String
    public let level: String
    public let tier: String
    public let unitTag: String
    public let unitLabel: String
    public let lessonTag: String
    public let lessonLabel: String
    public let locationLabel: String

    public var id: String {
        "\(bookId)|\(unitTag)|\(lessonTag)"
    }
}

public struct EnglishExampleSentence: Codable, Equatable, Identifiable, Sendable {
    public let en: String
    public let zh: String
    public let source: String
    public let sourceLabel: String
    public let scene: String?

    public var id: String {
        "\(source)|\(en.lowercased())"
    }

    public init(en: String, zh: String, source: String, sourceLabel: String, scene: String? = nil) {
        self.en = en
        self.zh = zh
        self.source = source
        self.sourceLabel = sourceLabel
        self.scene = scene
    }
}

public struct EnglishLookupCandidate: Codable, Equatable, Identifiable, Sendable {
    public let word: String
    public let normalizedWord: String
    public let phoneticUs: String
    public let primaryPos: String
    public let zhSummary: String
    public let inWordbook: Bool

    public var id: String { normalizedWord }
}

public struct EnglishLookupExamplesResponse: Codable, Equatable, Sendable {
    public let word: String
    public let examples: [EnglishExampleSentence]
    public let cached: Bool
    public let unavailable: Bool?
    public let message: String?
}

public struct EnglishLookupResponse: Codable, Equatable, Sendable {
    public let word: EnglishWordItem
    public let isNew: Bool
    public let saved: Bool
    public let queryMode: String?
    public let resolvedQuery: String?
    public let textbooks: [EnglishTextbookPlacement]?
    public let libraryExamples: [EnglishExampleSentence]?
    public let aiExamples: [EnglishExampleSentence]?
    public let candidates: [EnglishLookupCandidate]?
}

public struct EnglishCalendarWordPage: Decodable, Sendable {
    public struct Entry: Decodable, Identifiable, Hashable, Sendable {
        public let id: String
        public let word: String
        public let normalizedWord: String
        public let zhSummary: String
        public let masteryLevel: String
        public let source: String
    }

    public let entries: [Entry]
    public let total: Int
}

public struct EnglishWordsResponse: Codable, Equatable, Sendable {
    public let words: [EnglishWordItem]
}

public struct EnglishWordSingleResponse: Codable, Equatable, Sendable {
    public let word: EnglishWordItem
}

public struct EnglishQuizOption: Codable, Equatable, Identifiable, Sendable {
    public let wordId: String
    public let word: String
    public let pos: String
    public let zh: String

    public var id: String { wordId }
}

public struct EnglishQuizQuestion: Codable, Equatable, Identifiable, Sendable {
    public let wordId: String
    public let word: String
    public let phoneticUs: String
    public let zhSummary: String
    public let options: [EnglishQuizOption]

    public var id: String { wordId }
}

public struct EnglishSessionCreateResponse: Codable, Equatable, Sendable {
    public let session: EnglishSession
    public let words: [EnglishWordItem]
    public let questions: [EnglishQuizQuestion]?
    public let wordIdMap: [String: String]?
}

public struct EnglishSessionSubmitItem: Codable, Equatable, Sendable {
    public let wordId: String
    public let result: String
    public let selectedOption: String?
    public let attempts: Int?
    public let failedTranscripts: [String]?

    public init(
        wordId: String,
        result: String,
        selectedOption: String? = nil,
        attempts: Int? = nil,
        failedTranscripts: [String]? = nil
    ) {
        self.wordId = wordId
        self.result = result
        self.selectedOption = selectedOption
        self.attempts = attempts
        self.failedTranscripts = failedTranscripts
    }
}

public struct EnglishCardRewardUpdate: Codable, Equatable, Sendable, Identifiable {
    public let cardId: String
    public let name: String
    public let subject: String
    public let points: Int
    public let goal: Int
    public let issued: Int

    public var id: String { cardId }
}

public struct EnglishSessionReward: Codable, Equatable, Sendable {
    public let qualified: Bool
    public let duplicate: Bool
    public let cappedToday: Bool
    public let stars: Int
    public let energy: Int
    public let fertilizer: Int
    public let minutes: Int
    public let fixedWrongCount: Int
    public let comboBonusStars: Int?
    public let cardUpdates: [EnglishCardRewardUpdate]

    public init(
        qualified: Bool,
        duplicate: Bool,
        cappedToday: Bool,
        stars: Int,
        energy: Int,
        fertilizer: Int = 0,
        minutes: Int,
        fixedWrongCount: Int,
        comboBonusStars: Int? = nil,
        cardUpdates: [EnglishCardRewardUpdate]
    ) {
        self.qualified = qualified
        self.duplicate = duplicate
        self.cappedToday = cappedToday
        self.stars = stars
        self.energy = energy
        self.fertilizer = fertilizer
        self.minutes = minutes
        self.fixedWrongCount = fixedWrongCount
        self.comboBonusStars = comboBonusStars
        self.cardUpdates = cardUpdates
    }

    private enum CodingKeys: String, CodingKey {
        case qualified, duplicate, cappedToday, stars, energy, fertilizer, minutes
        case fixedWrongCount, comboBonusStars, cardUpdates
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        qualified = try c.decode(Bool.self, forKey: .qualified)
        duplicate = try c.decode(Bool.self, forKey: .duplicate)
        cappedToday = try c.decode(Bool.self, forKey: .cappedToday)
        stars = try c.decode(Int.self, forKey: .stars)
        energy = try c.decode(Int.self, forKey: .energy)
        fertilizer = try c.decodeIfPresent(Int.self, forKey: .fertilizer) ?? 0
        minutes = try c.decode(Int.self, forKey: .minutes)
        fixedWrongCount = try c.decode(Int.self, forKey: .fixedWrongCount)
        comboBonusStars = try c.decodeIfPresent(Int.self, forKey: .comboBonusStars)
        cardUpdates = try c.decodeIfPresent([EnglishCardRewardUpdate].self, forKey: .cardUpdates) ?? []
    }

    public var hasVisibleReward: Bool {
        stars > 0 || energy > 0 || fertilizer > 0 || !cardUpdates.isEmpty || cappedToday
    }
}

public struct EnglishSessionSubmitResponse: Codable, Equatable, Sendable {
    public let session: EnglishSession
    public let newlyMastered: Int?
    public let alreadyCompleted: Bool
    public let reward: EnglishSessionReward?
}

public struct EnglishTTSResponse: Sendable {
    public let audioData: Data
    public let mimeType: String
    public let playbackSpeed: Float
    public let voiceId: String?
    public let isFailover: Bool

    public init(
        audioData: Data,
        mimeType: String,
        playbackSpeed: Float,
        voiceId: String? = nil,
        isFailover: Bool = false
    ) {
        self.audioData = audioData
        self.mimeType = mimeType
        self.playbackSpeed = playbackSpeed
        self.voiceId = voiceId
        self.isFailover = isFailover
    }
}

public struct EnglishMistakeBatchAddResponse: Decodable, Sendable {
    public let wordIds: [String]
    public let addedCount: Int
    public let createdCount: Int
}

public enum EnglishMistakeChange: Sendable {
    case add(word: String, meaning: String, level: String)
    case edit(id: String, word: String, meaning: String)
    case remove(id: String)

    var fields: [String: String] {
        switch self {
        case let .add(word, meaning, level):
            ["action": "add", "word": word, "zhSummary": meaning, "masteryLevel": level]
        case let .edit(id, word, meaning):
            ["action": "edit", "wordId": id, "word": word, "zhSummary": meaning]
        case let .remove(id):
            ["action": "remove", "wordId": id]
        }
    }
}

// MARK: - PlatformPairingClient Endpoints

extension PlatformPairingClient {
    public func englishSidebarShortcuts(adding: [String] = [], removing: [String] = []) async throws -> [String] {
        struct Changes: Encodable { let add: [String]; let remove: [String] }
        struct Response: Decodable { let settings: EnglishSettings }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/settings")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if !adding.isEmpty || !removing.isEmpty {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(Changes(add: adding, remove: removing))
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard response.statusCode == 200 else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(Response.self, from: data).settings.sidebarShortcuts ?? []
    }

    public func saveEnglishMistake(_ change: EnglishMistakeChange) async throws -> String {
        struct Response: Decodable { let wordId: String }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/mistakes")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(change.fields)
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard response.statusCode == 200 else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(Response.self, from: data).wordId
    }

    public func batchAddEnglishMistakes(
        wordIds: [String] = [],
        lines: String = "",
        masteryLevel: String = "four_skills",
        autoEnrich: Bool = true
    ) async throws -> EnglishMistakeBatchAddResponse {
        struct Body: Encodable {
            let action: String
            let wordIds: [String]
            let lines: String
            let masteryLevel: String
            let autoEnrich: Bool
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/mistakes")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(
                action: "batch_add",
                wordIds: wordIds,
                lines: lines,
                masteryLevel: masteryLevel,
                autoEnrich: autoEnrich
            )
        )
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard response.statusCode == 200 else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishMistakeBatchAddResponse.self, from: data)
    }

    public func fetchEnglishToday(day: String? = nil) async throws -> EnglishTodaySnapshot {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/today")
        if let day, !day.isEmpty,
           var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            components.queryItems = [URLQueryItem(name: "date", value: day)]
            request.url = components.url
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishTodaySnapshot.self, from: data)
    }

    public func searchEnglishCalendarWords(query: String, offset: Int) async throws -> EnglishCalendarWordPage {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/calendar/words")
        if var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            components.queryItems = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            request.url = components.url
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishCalendarWordPage.self, from: data)
    }

    public func fetchEnglishWords(
        book: String = "",
        unit: String = "",
        lesson: String = "",
        status: String = "",
        query: String = ""
    ) async throws -> [EnglishWordItem] {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/words")
        if var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var items: [URLQueryItem] = []
            if !book.isEmpty { items.append(URLQueryItem(name: "book", value: book)) }
            if !unit.isEmpty { items.append(URLQueryItem(name: "unit", value: unit)) }
            if !lesson.isEmpty { items.append(URLQueryItem(name: "lesson", value: lesson)) }
            if !status.isEmpty { items.append(URLQueryItem(name: "status", value: status)) }
            if !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
            if !items.isEmpty { components.queryItems = items }
            request.url = components.url
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordsResponse.self, from: data).words
    }

    public func fetchEnglishWordbookCatalog() async throws -> EnglishWordbooksResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let request = binding.request(path: "english/wordbooks")
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbooksResponse.self, from: data)
    }

    public func fetchEnglishWordbooks() async throws -> [EnglishWordbookSummary] {
        try await fetchEnglishWordbookCatalog().wordbooks
    }

    public func fetchEnglishWordbookEntries(
        bookId: String,
        unit: String = "",
        query: String = "",
        masteryLevel: String = "",
        customOnly: Bool = false,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> EnglishWordbookEntriesResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/wordbooks/\(bookId)/entries")
        if var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var items: [URLQueryItem] = [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset)),
            ]
            if !unit.isEmpty { items.append(URLQueryItem(name: "unit", value: unit)) }
            if !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
            if !masteryLevel.isEmpty { items.append(URLQueryItem(name: "masteryLevel", value: masteryLevel)) }
            if customOnly { items.append(URLQueryItem(name: "customOnly", value: "1")) }
            components.queryItems = items
            request.url = components.url
        }
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbookEntriesResponse.self, from: data)
    }

    public func lookupEnglishWord(_ word: String, save: Bool? = nil) async throws -> EnglishLookupResponse {
        struct Body: Encodable {
            let word: String
            let save: Bool?
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/lookup")
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(word: word, save: save))
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishLookupResponse.self, from: data)
    }

    public func generateEnglishLookupExamples(
        word: String,
        zhSummary: String = "",
        posList: [EnglishPosEntry] = [],
        existingExamples: [String] = [],
        refresh: Bool = false
    ) async throws -> EnglishLookupExamplesResponse {
        struct Body: Encodable {
            let word: String
            let zhSummary: String
            let posList: [EnglishPosEntry]
            let existingExamples: [String]
            let refresh: Bool
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/lookup/examples")
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(
                word: word,
                zhSummary: zhSummary,
                posList: posList,
                existingExamples: existingExamples,
                refresh: refresh
            )
        )
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishLookupExamplesResponse.self, from: data)
    }

    public func setEnglishWordSkimmed(wordId: String, skimmed: Bool) async throws -> EnglishWordItem {
        struct Body: Encodable { let skimmed: Bool }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/words/\(wordId)/skim")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(skimmed: skimmed))
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordSingleResponse.self, from: data).word
    }

    public func createEnglishSession(
        kind: String,
        planId: String? = nil,
        reviewPlanId: String? = nil,
        promptMode: String = "zh",
        wordIds: [String]? = nil,
        scope: EnglishPlanScope? = nil,
        sessionDay: String? = nil,
        planContext: String? = nil,
        clientSessionId: String? = nil,
        sourceSessionId: String? = nil
    ) async throws -> EnglishSessionCreateResponse {
        struct Body: Encodable {
            let kind: String
            let planId: String?
            let reviewPlanId: String?
            let promptMode: String
            let wordIds: [String]?
            let scope: EnglishPlanScope?
            let sessionDay: String?
            let planContext: String?
            let clientSessionId: String?
            let sourceSessionId: String?
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/sessions")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(
                kind: kind,
                planId: planId,
                reviewPlanId: reviewPlanId,
                promptMode: promptMode,
                wordIds: wordIds,
                scope: scope,
                sessionDay: sessionDay,
                planContext: planContext,
                clientSessionId: clientSessionId,
                sourceSessionId: sourceSessionId
            )
        )
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 201 && response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishSessionCreateResponse.self, from: data)
    }

    public func submitEnglishSession(
        sessionId: String,
        items: [EnglishSessionSubmitItem],
        durationSec: Int = 0,
        maxStreak: Int? = nil,
        photoIds: [String]? = nil
    ) async throws -> EnglishSessionSubmitResponse {
        struct Body: Encodable {
            let items: [EnglishSessionSubmitItem]
            let durationSec: Int
            let maxStreak: Int?
            let photoIds: [String]?
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "english/sessions/\(sessionId)/submit")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(items: items, durationSec: durationSec, maxStreak: maxStreak, photoIds: photoIds))
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishSessionSubmitResponse.self, from: data)
    }

    public func fetchEnglishAssetData(assetUrlPath: String) async throws -> Data {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let prefix = "/api/v1/device/"
        let rel = assetUrlPath.hasPrefix(prefix) ? String(assetUrlPath.dropFirst(prefix.count)) : assetUrlPath
        let request = binding.request(path: rel)
        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard response.statusCode == 200, !data.isEmpty else {
            throw PlatformPairingError.invalidResponse
        }
        return data
    }

    public func synthesizeEnglishSpeech(text: String, speed: Double = 0.9, voiceProfile: String = "english_us") async throws -> EnglishTTSResponse {
        struct Body: Encodable {
            let text: String
            let voiceProfile: String
            let style: String
            let format: String
            let speed: Double
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "models/speech/tts")
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(text: text, voiceProfile: voiceProfile, style: "clear", format: "wav", speed: speed)
        )
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard response.statusCode == 200, !data.isEmpty else {
            throw Self.decodeError(data)
        }
        let mime = response.mimeType ?? response.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg"
        let speedHeader = response.value(forHTTPHeaderField: "X-Xiaoya-TTS-Speed").flatMap(Float.init) ?? Float(speed)
        let voiceId = response.value(forHTTPHeaderField: "X-Xiaoya-Voice-Id")
        let isFailover = response.value(forHTTPHeaderField: "X-Xiaoya-TTS-Failover") == "1"
        return EnglishTTSResponse(
            audioData: data,
            mimeType: mime,
            playbackSpeed: min(1.3, max(0.7, speedHeader)),
            voiceId: voiceId,
            isFailover: isFailover
        )
    }

    public func gradeEnglishDictationFromImages(
        imagesData: [Data],
        targetWords: [EnglishDictationAIGradeTarget]
    ) async throws -> EnglishDictationAIGradeResponse {
        struct Body: Encodable {
            let imagesBase64: [String]
            let targetWords: [EnglishDictationAIGradeTarget]
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !imagesData.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_STUDY_IMAGE", message: "请至少提供 1 页英语默写纸照片。")
        }
        var request = binding.request(path: "english/dictation/ai-grade")
        request.httpMethod = "POST"
        request.timeoutInterval = imagesData.count > 1 ? 130 : 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(
                imagesBase64: imagesData.map { $0.base64EncodedString() },
                targetWords: targetWords
            )
        )
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishDictationAIGradeResponse.self, from: data)
    }

    public func extractEnglishWordsFromImages(
        imagesData: [Data]
    ) async throws -> EnglishWordExtractResponse {
        struct Body: Encodable {
            let imagesBase64: [String]
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !imagesData.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_STUDY_IMAGE", message: "请至少提供 1 张包含英语词汇的照片。")
        }
        var request = binding.request(path: "english/words/extract-from-image")
        request.httpMethod = "POST"
        request.timeoutInterval = imagesData.count > 1 ? 130 : 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            Body(imagesBase64: imagesData.map { $0.base64EncodedString() })
        )
        let (data, response) = try await performAIRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordExtractResponse.self, from: data)
    }

    // MARK: - v2 English Wordbank, Mastery Level & Calendar APIs

    public func importEnglishWords(
        tagBook: String,
        tagUnit: String,
        lines: String,
        masteryLevel: String = "four_skills",
        addToDay: String? = nil
    ) async throws -> EnglishWordImportResponse {
        struct Body: Encodable {
            let sourceType: String
            let tagBook: String
            let tagUnit: String
            let lines: String
            let masteryLevel: String
            let addToDay: String?
            let autoEnrich: Bool
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/words/import")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(
                sourceType: "custom",
                tagBook: tagBook,
                tagUnit: tagUnit,
                lines: lines,
                masteryLevel: masteryLevel,
                addToDay: addToDay,
                autoEnrich: true
            )
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordImportResponse.self, from: data)
    }

    public struct EnglishWordbookCreateResponse: Decodable, Sendable {
        public let wordbook: EnglishWordbookSummary
    }

    public struct EnglishWordbookAppendResponse: Decodable, Sendable {
        public let wordbook: EnglishWordbookSummary?
        public let addedCount: Int
        public let updatedCount: Int
        public let createdCount: Int
    }

    public func createCustomEnglishWordbook(
        title: String,
        description: String = "",
        categoryId: String? = nil,
        isPinned: Bool? = nil,
        coverColor: String? = nil
    ) async throws -> EnglishWordbookSummary {
        struct Body: Encodable {
            let title: String
            let description: String
            let categoryId: String?
            let isPinned: Bool?
            let coverColor: String?
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(
                title: title,
                description: description,
                categoryId: categoryId,
                isPinned: isPinned,
                coverColor: coverColor
            )
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbookCreateResponse.self, from: data).wordbook
    }

    public func updateEnglishWordbookMeta(
        bookId: String,
        title: String? = nil,
        description: String? = nil,
        categoryId: String? = nil,
        isPinned: Bool? = nil,
        isHidden: Bool? = nil,
        sortOrder: Int? = nil,
        coverColor: String? = nil
    ) async throws -> EnglishWordbookSummary {
        struct Body: Encodable {
            let title: String?
            let description: String?
            let categoryId: String?
            let isPinned: Bool?
            let isHidden: Bool?
            let sortOrder: Int?
            let coverColor: String?
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks/\(bookId)")
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(
                title: title,
                description: description,
                categoryId: categoryId,
                isPinned: isPinned,
                isHidden: isHidden,
                sortOrder: sortOrder,
                coverColor: coverColor
            )
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbookCreateResponse.self, from: data).wordbook
    }

    public func reorderEnglishWordbooks(bookIds: [String]) async throws -> [EnglishWordbookSummary] {
        struct Body: Encodable {
            let bookIds: [String]
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks/reorder")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Body(bookIds: bookIds))
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbooksResponse.self, from: data).wordbooks
    }

    public func saveEnglishWordbookCategories(
        _ categories: [(id: String, name: String)]
    ) async throws -> EnglishWordbooksResponse {
        struct CatItem: Encodable {
            let id: String
            let name: String
        }
        struct Body: Encodable {
            let categories: [CatItem]
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks/categories")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(categories: categories.map { CatItem(id: $0.id, name: $0.name) })
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbooksResponse.self, from: data)
    }

    public func deleteCustomEnglishWordbook(bookId: String) async throws {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks/\(bookId)")
        req.httpMethod = "DELETE"
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    public func appendEnglishWordbookEntries(
        bookId: String,
        tagUnit: String,
        lines: String,
        masteryLevel: String = "four_skills",
        addToDay: String? = nil,
        autoEnrich: Bool = true
    ) async throws -> EnglishWordbookAppendResponse {
        struct Body: Encodable {
            let tagUnit: String
            let lines: String
            let masteryLevel: String
            let addToDay: String?
            let autoEnrich: Bool
            let syncToMyWords: Bool
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/wordbooks/\(bookId)/entries")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(
                tagUnit: tagUnit,
                lines: lines,
                masteryLevel: masteryLevel,
                addToDay: addToDay,
                autoEnrich: autoEnrich,
                syncToMyWords: true
            )
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishWordbookAppendResponse.self, from: data)
    }

    public func setEnglishWordsMasteryLevel(
        wordIds: [String] = [],
        bookCode: String = "",
        words: [String] = [],
        masteryLevel: String
    ) async throws {
        struct Body: Encodable {
            let wordIds: [String]
            let bookCode: String
            let words: [String]
            let masteryLevel: String
        }
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/words/mastery-level")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(
            Body(wordIds: wordIds, bookCode: bookCode, words: words, masteryLevel: masteryLevel)
        )
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    public func fetchEnglishCalendar(startDay: String? = nil, days: Int = 28) async throws -> EnglishCalendarResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/calendar")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            var q = [URLQueryItem(name: "days", value: String(days))]
            if let startDay, !startDay.isEmpty {
                q.append(URLQueryItem(name: "startDay", value: startDay))
            }
            comps.queryItems = q
            req.url = comps.url
        }
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishCalendarResponse.self, from: data)
    }

    public func createEnglishBatchPlan(_ request: EnglishBatchPlanRequest) async throws -> EnglishBatchPlanResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/calendar/batch-plan")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(request)
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishBatchPlanResponse.self, from: data)
    }

    public func mutateEnglishCalendar(_ payload: EnglishCalendarMutateRequest) async throws {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/calendar/mutate")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
    }

    public func startEnglishFirstLearn(_ payload: EnglishFirstLearnRequest) async throws -> EnglishFirstLearnResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "english/study/start-first-learn")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard try deviceBinding() == binding else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(EnglishFirstLearnResponse.self, from: data)
    }
}

public struct EnglishWordImportResponse: Decodable, Sendable {
    public let createdCount: Int
    public let updatedCount: Int
}

public struct EnglishCalendarWordItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let word: String
    public let syllables: String
    public let pronunciationChunks: [String]
    public let phoneticUs: String
    public let zhSummary: String
    public let tagBook: String
    public let tagUnit: String
    public let masteryLevel: String
    public let status: String
    public let curveTrack: String
    public let srsStage: Int
    public let wrongEbbinghausDone: Int
    public let wrongTarget: Int
    public let wrongCount: Int
    public let nextReviewDay: String
    public let pinnedDay: String?
    public let bucket: String
    public let reason: String
    public let practiceMode: String?
    public let practiceModeLabel: String?

    public var isThreeSkills: Bool { masteryLevel == "three_skills" }
    public var displayChunks: [String] {
        let cleaned = pronunciationChunks.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return cleaned.isEmpty ? [word] : cleaned
    }
}

public struct EnglishCalendarDayCounts: Codable, Equatable, Sendable {
    public let total: Int
    public let fourSkills: Int
    public let threeSkills: Int
    public let pinned: Int
    public let newLearn: Int
    public let review: Int
    public let wrong: Int
    public let deferredWrong: Int
    public let deferredReview: Int
    public let missedSlots: Int?
    public let trainingSessions: Int?
}

public struct EnglishCalendarWordSchedule: Codable, Equatable, Sendable {
    public let plannedDay: String
    public let bucket: String
    public let reason: String
    public let slotId: String?
    public let slotTitle: String?
    public let isOverdue: Bool
    public let masteryLevel: String?
}

public struct EnglishCalendarSlotItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let batchId: String?
    public let title: String
    public let scheduledDay: String
    public let taskKind: String
    public let status: String
    public let isMissed: Bool
    public let wordCount: Int
    public let fourSkillsCount: Int
    public let threeSkillsCount: Int
    public let wordIds: [String]?
}

public struct EnglishCalendarReviewPlanBrief: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let scheduledDay: String
    public let mode: String
    public let promptMode: String
    public let status: String
}

public struct EnglishCalendarActualSession: Codable, Equatable, Identifiable, Sendable {
    public var id: String { sessionId }
    public let sessionId: String
    public let time: String
    public let kind: String
    public let kindLabel: String
    public let isFormal: Bool
    public let slotTitles: [String]?
    public let unitLabels: [String]?
    public let totalCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let accuracy: Double?
}

public struct EnglishCalendarActualItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { wordId }
    public let wordId: String
    public let word: String
    public let zhSummary: String
    public let masteryLevel: String
    public let isWrong: Bool
    public let unitLabel: String
    public let newStatus: String?
    public let nextReviewDay: String?
    public let kind: String?
}

public struct EnglishCalendarActualSummary: Codable, Equatable, Sendable {
    public let sessionCount: Int
    public let totalCount: Int
    public let correctCount: Int
    public let wrongCount: Int
    public let accuracy: Double?
    public let trainingSessionCount: Int?
    public let trainingTotalCount: Int?
    public let trainingCorrectCount: Int?
    public let trainingWrongCount: Int?
    public let unitLabels: [String]?
    public let slotTitles: [String]?
    public let sessions: [EnglishCalendarActualSession]?
    public let items: [EnglishCalendarActualItem]?
}

public struct EnglishStudyActivity: Codable, Equatable, Identifiable, Sendable {
    public var id: String { stepKey }
    public let stepKey: String
    public let mode: String
    public let sessionKind: String
    public let planId: String?
    public let reviewPlanId: String?
    public let promptMode: String?
    public let title: String
    public let subtitle: String
    public let status: String
    public let totalCount: Int
    public let completedCount: Int
    public let remainingCount: Int
    public let newCount: Int
    public let reviewCount: Int
    public let wrongCount: Int
    public let fourSkillsCount: Int
    public let threeSkillsCount: Int
    public let wordIds: [String]
    public let remainingWordIds: [String]
    public let previewWords: [String]

    public var isCompleted: Bool { status == "completed" }
}

public struct EnglishStudySummary: Codable, Equatable, Sendable {
    public let totalSteps: Int
    public let completedSteps: Int
    public let pendingSteps: Int
    public let allCompleted: Bool
}

public struct EnglishReviewModeCount: Codable, Equatable, Identifiable, Sendable {
    public var id: String { mode }
    public let mode: String
    public let label: String
    public let count: Int
}

public struct EnglishReviewScheduleDay: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let weekday: Int?
    public let newCount: Int?
    public let reviewCount: Int
    public let wrongCount: Int
    public let totalCount: Int
    public let modes: [EnglishReviewModeCount]
}

public struct EnglishFirstLearnRequest: Encodable, Sendable {
    public let wordIds: [String]?
    public let words: [String]?
    public let lines: String?
    public let bookCode: String?
    public let unitTag: String?
    public let masteryLevel: String?
    public let studyDay: String?
    public let title: String?
    public let mode: String
    public let resetToNew: Bool?

    public init(
        wordIds: [String]? = nil,
        words: [String]? = nil,
        lines: String? = nil,
        bookCode: String? = nil,
        unitTag: String? = nil,
        masteryLevel: String? = nil,
        studyDay: String? = nil,
        title: String? = nil,
        mode: String = "full_4step",
        resetToNew: Bool? = nil
    ) {
        self.wordIds = wordIds
        self.words = words
        self.lines = lines
        self.bookCode = bookCode
        self.unitTag = unitTag
        self.masteryLevel = masteryLevel
        self.studyDay = studyDay
        self.title = title
        self.mode = mode
        self.resetToNew = resetToNew
    }
}

public struct EnglishFirstLearnResponse: Decodable, Equatable, Sendable {
    public let restartedCount: Int?
    public let studyDay: String
    public let mode: String
    public let wordCount: Int
    public let fourSkillsCount: Int
    public let threeSkillsCount: Int
    public let wordIds: [String]
    public let studyActivities: [EnglishStudyActivity]
    public let studySummary: EnglishStudySummary
    public let reviewPreview: [EnglishReviewScheduleDay]
    public let homeworkTask: PlatformHomeworkTask?
}

public struct EnglishCalendarDay: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let weekday: Int
    public let isPast: Bool
    public let isToday: Bool
    public let isFuture: Bool
    public let isSkipped: Bool?
    public let slots: [EnglishCalendarSlotItem]?
    public let reviewPlans: [EnglishCalendarReviewPlanBrief]?
    public let actual: EnglishCalendarActualSummary?
    public let counts: EnglishCalendarDayCounts
    public let studyActivities: [EnglishStudyActivity]?
    public let studySummary: EnglishStudySummary?
    public let fourSkillsItems: [EnglishCalendarWordItem]
    public let threeSkillsItems: [EnglishCalendarWordItem]
    public let deferredWrong: [EnglishCalendarWordItem]
    public let deferredReview: [EnglishCalendarWordItem]

    public var isSkippedDay: Bool { isSkipped == true }
}

public struct EnglishCalendarMissedSlot: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let batchId: String?
    public let title: String
    public let scheduledDay: String
    public let wordCount: Int
    public let fourSkillsCount: Int?
    public let threeSkillsCount: Int?
    public let wordIds: [String]?
}

public struct EnglishCalendarBatchSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let startDay: String
    public let repeatMode: String
    public let dailyWordCount: Int
    public let pendingSlots: Int
    public let totalSlots: Int
}

public struct EnglishCalendarOverview: Codable, Equatable, Sendable {
    public let totalWords: Int
    public let fourSkillsWords: Int
    public let threeSkillsWords: Int
    public let wrongCurveWords: Int
    public let missedSlots: [EnglishCalendarMissedSlot]
    public let batches: [EnglishCalendarBatchSummary]?
    public let reviewIntervals: [Int]
    public let wrongIntervals: [Int]
    public let wrongRepeatTarget: Int
    public let dailyReviewLimit: Int
    public let dailyWrongLimit: Int
}

public struct EnglishCalendarResponse: Codable, Equatable, Sendable {
    public let today: String
    public let startDay: String
    public let endDay: String
    public let daysCount: Int
    public let overview: EnglishCalendarOverview
    public let days: [EnglishCalendarDay]
    public let wordSchedule: [String: EnglishCalendarWordSchedule]?
}

public struct EnglishBatchPlanRequest: Encodable, Sendable {
    public let book: String
    public let units: [String]
    public let startDay: String
    public let repeatMode: String
    public let weekdays: [Int]
    public let intervalDays: Int
    public let dailyWordCount: Int
    public let skipMastered: Bool
    public let reviewIntervals: [Int]
    public let wrongIntervals: [Int]
    public let dryRun: Bool

    public init(
        book: String,
        units: [String],
        startDay: String,
        repeatMode: String,
        weekdays: [Int] = [1, 3, 5],
        intervalDays: Int = 2,
        dailyWordCount: Int = 10,
        skipMastered: Bool = true,
        reviewIntervals: [Int] = [1, 2, 4, 7, 15, 30],
        wrongIntervals: [Int] = [1, 2, 4, 7, 15, 30, 60],
        dryRun: Bool = false
    ) {
        self.book = book
        self.units = units
        self.startDay = startDay
        self.repeatMode = repeatMode
        self.weekdays = weekdays
        self.intervalDays = intervalDays
        self.dailyWordCount = dailyWordCount
        self.skipMastered = skipMastered
        self.reviewIntervals = reviewIntervals
        self.wrongIntervals = wrongIntervals
        self.dryRun = dryRun
    }
}

public struct EnglishBatchPlanSlotPreview: Decodable, Equatable, Identifiable, Sendable {
    public var id: String { "\(day)-\(slotOrder)" }
    public let day: String
    public let slotOrder: Int
    public let title: String
    public let words: [String]
    public let totalCount: Int
    public let fourSkillsCount: Int
    public let threeSkillsCount: Int
}

public struct EnglishBatchPlanResponse: Decodable, Equatable, Sendable {
    public let dryRun: Bool
    public let title: String
    public let totalWords: Int
    public let slotCount: Int
    public let skippedMasteredCount: Int?
    public let skippedStudiedCount: Int?
    public let skippedQueuedCount: Int?
    public let slots: [EnglishBatchPlanSlotPreview]
    public let reviewSchedule: [EnglishReviewScheduleDay]?
    public let reviewIntervals: [Int]?
}

public struct EnglishCalendarMutateRequest: Encodable, Sendable {
    public let action: String
    public let wordId: String?
    public let wordIds: [String]?
    public let day: String?
    public let fromDay: String?
    public let toDay: String?
    public let deltaDays: Int?
    public let slotId: String?
    public let batchId: String?
    public let cascade: Bool?
    public let includeOverdue: Bool?

    public init(
        action: String,
        wordId: String? = nil,
        wordIds: [String]? = nil,
        day: String? = nil,
        fromDay: String? = nil,
        toDay: String? = nil,
        deltaDays: Int? = nil,
        slotId: String? = nil,
        batchId: String? = nil,
        cascade: Bool? = nil,
        includeOverdue: Bool? = nil
    ) {
        self.action = action
        self.wordId = wordId
        self.wordIds = wordIds
        self.day = day
        self.fromDay = fromDay
        self.toDay = toDay
        self.deltaDays = deltaDays
        self.slotId = slotId
        self.batchId = batchId
        self.cascade = cascade
        self.includeOverdue = includeOverdue
    }
}

public struct EnglishDictationAIGradeTarget: Encodable, Sendable {
    public let id: String
    public let word: String
    public let zh: String

    public init(id: String, word: String, zh: String = "") {
        self.id = id
        self.word = word
        self.zh = zh
    }
}

public struct EnglishDictationAIGradeItem: Decodable, Identifiable, Sendable {
    public let id: String
    public let word: String
    public let recognizedText: String
    public let isWrong: Bool?
    public let needsReview: Bool?
    public let errorType: String
    public let reason: String
    public let pageIndex: Int?
    public let bbox: [Double]?
}

public struct EnglishDictationAIGradeResponse: Decodable, Sendable {
    public let items: [EnglishDictationAIGradeItem]
    public let overallComment: String
    public let pageCount: Int
    public let photoIds: [String]?
}

public struct EnglishExtractedWordCandidate: Decodable, Equatable, Identifiable, Sendable {
    public var id: String { normalizedWord.isEmpty ? word.lowercased() : normalizedWord }
    public let word: String
    public let normalizedWord: String
    public let zh: String
    public let pos: String
    public let phoneticUs: String
    public let masteryLevel: String
    public let confidence: Double
    public let alreadyInMyWords: Bool
    public let existingBooks: [String]

    private enum CodingKeys: String, CodingKey {
        case word, normalizedWord, zh, pos, phoneticUs, masteryLevel, confidence, alreadyInMyWords, existingBooks
    }

    public init(
        word: String,
        normalizedWord: String = "",
        zh: String = "",
        pos: String = "",
        phoneticUs: String = "",
        masteryLevel: String = "four_skills",
        confidence: Double = 0.9,
        alreadyInMyWords: Bool = false,
        existingBooks: [String] = []
    ) {
        self.word = word
        self.normalizedWord = normalizedWord.isEmpty ? word.lowercased() : normalizedWord
        self.zh = zh
        self.pos = pos
        self.phoneticUs = phoneticUs
        self.masteryLevel = masteryLevel
        self.confidence = confidence
        self.alreadyInMyWords = alreadyInMyWords
        self.existingBooks = existingBooks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let word = try c.decode(String.self, forKey: .word)
        self.word = word
        self.normalizedWord = (try? c.decode(String.self, forKey: .normalizedWord)) ?? word.lowercased()
        self.zh = (try? c.decode(String.self, forKey: .zh)) ?? ""
        self.pos = (try? c.decode(String.self, forKey: .pos)) ?? ""
        self.phoneticUs = (try? c.decode(String.self, forKey: .phoneticUs)) ?? ""
        self.masteryLevel = (try? c.decode(String.self, forKey: .masteryLevel)) ?? "four_skills"
        self.confidence = (try? c.decode(Double.self, forKey: .confidence)) ?? 0.9
        self.alreadyInMyWords = (try? c.decode(Bool.self, forKey: .alreadyInMyWords)) ?? false
        self.existingBooks = (try? c.decode([String].self, forKey: .existingBooks)) ?? []
    }
}

public struct EnglishWordExtractResponse: Decodable, Equatable, Sendable {
    public let candidates: [EnglishExtractedWordCandidate]
    public let pageCount: Int
    public let modelName: String?
    public let modelId: String?
    public let durationMs: Int?
}
