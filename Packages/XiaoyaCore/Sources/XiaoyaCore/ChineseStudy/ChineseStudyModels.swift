import Foundation

/// Timezone-safe Gregorian calendar day (`YYYY-MM-DD`) used by Ebbinghaus and lesson scheduling.
public struct StudyDay: Codable, Equatable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(_ rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.parseComponents(trimmed) != nil else { return nil }
        self.rawValue = trimmed
    }

    public init(year: Int, month: Int, day: Int) {
        self.rawValue = String(format: "%04d-%02d-%02d", year, month, day)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let day = StudyDay(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid StudyDay format: \(raw)"
            )
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }

    public static func < (lhs: StudyDay, rhs: StudyDay) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public func addingDays(_ days: Int) -> StudyDay {
        guard let date = Self.utcDate(from: rawValue),
              let shifted = Self.utcCalendar.date(byAdding: .day, value: days, to: date) else {
            return self
        }
        let comps = Self.utcCalendar.dateComponents([.year, .month, .day], from: shifted)
        return StudyDay(year: comps.year ?? 2026, month: comps.month ?? 1, day: comps.day ?? 1)
    }

    /// Number of calendar days `self` is ahead of `other` (positive when `self > other`).
    public func daysSince(_ other: StudyDay) -> Int {
        guard let lhs = Self.utcDate(from: rawValue),
              let rhs = Self.utcDate(from: other.rawValue) else {
            return 0
        }
        return Self.utcCalendar.dateComponents([.day], from: rhs, to: lhs).day ?? 0
    }

    /// ISO weekday (1 = Monday ... 7 = Sunday).
    public var isoWeekday: Int {
        guard let date = Self.utcDate(from: rawValue) else { return 1 }
        let greg = Self.utcCalendar.component(.weekday, from: date) // 1 = Sun, 2 = Mon ... 7 = Sat
        return greg == 1 ? 7 : greg - 1
    }

    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }()

    private static func parseComponents(_ s: String) -> (Int, Int, Int)? {
        let parts = s.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12
        guard let date = utcCalendar.date(from: comps) else { return nil }
        let verified = utcCalendar.dateComponents([.year, .month, .day], from: date)
        guard verified.year == y, verified.month == m, verified.day == d else { return nil }
        return (y, m, d)
    }

    private static func utcDate(from raw: String) -> Date? {
        guard let (y, m, d) = parseComponents(raw) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12
        return utcCalendar.date(from: comps)
    }
}

public enum DictationWordSource: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case dictationError = "dictation_error"
    case homeworkPinyin = "homework_pinyin"
    case hanziLookup = "hanzi_lookup"
    case lessonImport = "lesson_import"
    case readingBook = "reading_book"

    public var priorityWeight: Int {
        switch self {
        case .dictationError: return 3
        case .homeworkPinyin, .readingBook: return 2
        case .hanziLookup: return 1
        case .lessonImport: return 1
        }
    }
}

public enum DictationWordStatus: String, Codable, Equatable, Sendable {
    case active
    case mastered
    case ignored
}

public enum WrongResetPolicy: String, Codable, Equatable, Sendable {
    case resetToZero = "reset_to_zero"
    case stepBackTwo = "step_back_2"
}

public enum DictationAdvanceMode: String, Codable, Equatable, Sendable {
    case manual
    case auto
}

public enum DictationPromptBucket: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case pinned = "pinned"
    case lesson = "lesson"
    case errorReview = "error_review"
    case weeklyRollover = "weekly_rollover"
    case lookupIntake = "lookup_intake"

    public var displayTitle: String {
        switch self {
        case .pinned: return "家长指定"
        case .lesson: return "课本新词"
        case .errorReview: return "默错回滚"
        case .weeklyRollover: return "每周回滚"
        case .lookupIntake: return "查字/手录"
        }
    }

    public var symbolName: String {
        switch self {
        case .pinned: return "pin.fill"
        case .lesson: return "book.closed.fill"
        case .errorReview: return "arrow.counterclockwise.circle.fill"
        case .weeklyRollover: return "calendar.badge.clock"
        case .lookupIntake: return "character.magnifyingglass"
        }
    }
}

public struct DictationRules: Codable, Equatable, Sendable {
    public var ebbinghausIntervalsDays: [Int]
    public var dailyReviewLimit: Int
    public var dailyLookupLimit: Int
    public var weeklyRolloverWeekday: Int
    public var dailyTargetMin: Int
    public var dailyTargetMax: Int
    public var wrongResetPolicy: WrongResetPolicy
    public var hanziAutoImport: Bool
    public var hanziMinLookupCount: Int
    public var lessonCorrectEnterPool: Bool
    public var eveningRetestNewErrors: Bool
    public var dictationAdvanceMode: DictationAdvanceMode
    public var pauseBaseSec: Int
    public var pausePerCharSec: Int
    public var playbackRepeats: Int
    public var playbackRate: Double
    public var playbackContext: Bool
    public var homeworkSyncDictation: Bool
    public var homeworkSyncHandwriting: Bool

    public static let lightweightThreeRoundIntervals = [1, 3, 7]
    public static let standardEbbinghausIntervals = [1, 2, 4, 7, 15, 30]
    public static let sprintThreeWeekIntervals = [1, 2, 3, 5, 8, 14]
    public static let gentleIntervals = [1, 3, 7, 15, 30]

    public init(
        ebbinghausIntervalsDays: [Int] = DictationRules.lightweightThreeRoundIntervals,
        dailyReviewLimit: Int = 25,
        dailyLookupLimit: Int = 10,
        weeklyRolloverWeekday: Int = 7,
        dailyTargetMin: Int = 10,
        dailyTargetMax: Int = 20,
        wrongResetPolicy: WrongResetPolicy = .resetToZero,
        hanziAutoImport: Bool = true,
        hanziMinLookupCount: Int = 1,
        lessonCorrectEnterPool: Bool = false,
        eveningRetestNewErrors: Bool = false,
        dictationAdvanceMode: DictationAdvanceMode = .manual,
        pauseBaseSec: Int = 4,
        pausePerCharSec: Int = 3,
        playbackRepeats: Int = 2,
        playbackRate: Double = 0.9,
        playbackContext: Bool = true,
        homeworkSyncDictation: Bool = true,
        homeworkSyncHandwriting: Bool = true
    ) {
        self.ebbinghausIntervalsDays = ebbinghausIntervalsDays
        self.dailyReviewLimit = dailyReviewLimit
        self.dailyLookupLimit = dailyLookupLimit
        self.weeklyRolloverWeekday = weeklyRolloverWeekday
        self.dailyTargetMin = dailyTargetMin
        self.dailyTargetMax = dailyTargetMax
        self.wrongResetPolicy = wrongResetPolicy
        self.hanziAutoImport = hanziAutoImport
        self.hanziMinLookupCount = hanziMinLookupCount
        self.lessonCorrectEnterPool = lessonCorrectEnterPool
        self.eveningRetestNewErrors = eveningRetestNewErrors
        self.dictationAdvanceMode = dictationAdvanceMode
        self.pauseBaseSec = pauseBaseSec
        self.pausePerCharSec = pausePerCharSec
        self.playbackRepeats = playbackRepeats
        self.playbackRate = playbackRate
        self.playbackContext = playbackContext
        self.homeworkSyncDictation = homeworkSyncDictation
        self.homeworkSyncHandwriting = homeworkSyncHandwriting
    }

    enum CodingKeys: String, CodingKey {
        case ebbinghausIntervalsDays, dailyReviewLimit, dailyLookupLimit, weeklyRolloverWeekday
        case dailyTargetMin, dailyTargetMax
        case wrongResetPolicy, hanziAutoImport, hanziMinLookupCount, lessonCorrectEnterPool
        case eveningRetestNewErrors, dictationAdvanceMode, pauseBaseSec, pausePerCharSec
        case playbackRepeats, playbackRate, playbackContext, homeworkSyncDictation, homeworkSyncHandwriting
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ebbinghausIntervalsDays = try c.decodeIfPresent([Int].self, forKey: .ebbinghausIntervalsDays) ?? Self.lightweightThreeRoundIntervals
        dailyReviewLimit = try c.decodeIfPresent(Int.self, forKey: .dailyReviewLimit) ?? 25
        dailyLookupLimit = try c.decodeIfPresent(Int.self, forKey: .dailyLookupLimit) ?? 10
        weeklyRolloverWeekday = try c.decodeIfPresent(Int.self, forKey: .weeklyRolloverWeekday) ?? 7
        dailyTargetMin = try c.decodeIfPresent(Int.self, forKey: .dailyTargetMin) ?? 10
        dailyTargetMax = try c.decodeIfPresent(Int.self, forKey: .dailyTargetMax) ?? 20
        wrongResetPolicy = try c.decodeIfPresent(WrongResetPolicy.self, forKey: .wrongResetPolicy) ?? .resetToZero
        hanziAutoImport = try c.decodeIfPresent(Bool.self, forKey: .hanziAutoImport) ?? true
        hanziMinLookupCount = try c.decodeIfPresent(Int.self, forKey: .hanziMinLookupCount) ?? 1
        lessonCorrectEnterPool = try c.decodeIfPresent(Bool.self, forKey: .lessonCorrectEnterPool) ?? false
        eveningRetestNewErrors = try c.decodeIfPresent(Bool.self, forKey: .eveningRetestNewErrors) ?? false
        dictationAdvanceMode = try c.decodeIfPresent(DictationAdvanceMode.self, forKey: .dictationAdvanceMode) ?? .manual
        pauseBaseSec = try c.decodeIfPresent(Int.self, forKey: .pauseBaseSec) ?? 4
        pausePerCharSec = try c.decodeIfPresent(Int.self, forKey: .pausePerCharSec) ?? 3
        playbackRepeats = try c.decodeIfPresent(Int.self, forKey: .playbackRepeats) ?? 2
        playbackRate = try c.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 0.9
        playbackContext = try c.decodeIfPresent(Bool.self, forKey: .playbackContext) ?? true
        homeworkSyncDictation = try c.decodeIfPresent(Bool.self, forKey: .homeworkSyncDictation) ?? true
        homeworkSyncHandwriting = try c.decodeIfPresent(Bool.self, forKey: .homeworkSyncHandwriting) ?? true
    }

    public func sanitized() -> DictationRules {
        var copy = self
        let validIntervals = ebbinghausIntervalsDays.filter { $0 > 0 }
        copy.ebbinghausIntervalsDays = validIntervals.isEmpty ? Self.lightweightThreeRoundIntervals : validIntervals
        copy.dailyReviewLimit = max(0, min(200, dailyReviewLimit))
        copy.dailyLookupLimit = max(0, min(100, dailyLookupLimit))
        copy.weeklyRolloverWeekday = max(0, min(7, weeklyRolloverWeekday))
        copy.dailyTargetMin = max(5, min(30, dailyTargetMin))
        copy.dailyTargetMax = max(copy.dailyTargetMin, min(40, dailyTargetMax))
        copy.hanziMinLookupCount = max(1, min(10, hanziMinLookupCount))
        copy.pauseBaseSec = max(1, min(30, pauseBaseSec))
        copy.pausePerCharSec = max(1, min(15, pausePerCharSec))
        copy.playbackRepeats = max(1, min(5, playbackRepeats))
        copy.playbackRate = min(1.5, max(0.5, playbackRate))
        return copy
    }
}

public struct DictationWord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var text: String
    public var coreChar: String?
    public var pinyin: String
    public var contextWord: String
    public var tip: String
    public var lessonId: String?
    public var gradeTerm: String
    public var unitTag: String
    public var lessonTag: String
    public var wordKind: String
    public var confusableGroup: String
    public var exercise: DictationExercise?
    public var sources: [DictationWordSource]
    public var status: DictationWordStatus
    public var srsStage: Int
    public var nextReviewDay: StudyDay?
    public var pinnedDay: StudyDay?
    public var lastAdvancedDay: StudyDay?
    public var wrongCount: Int
    public var correctStreak: Int
    public var lastWrongDay: StudyDay?

    enum CodingKeys: String, CodingKey {
        case id, text, coreChar, pinyin, contextWord, tip, lessonId
        case gradeTerm, unitTag, lessonTag, wordKind, confusableGroup
        case exercise, sources, status, srsStage, nextReviewDay, pinnedDay
        case lastAdvancedDay, wrongCount, correctStreak, lastWrongDay
    }

    public init(
        id: String,
        text: String,
        coreChar: String? = nil,
        pinyin: String = "",
        contextWord: String = "",
        tip: String = "",
        lessonId: String? = nil,
        gradeTerm: String = "",
        unitTag: String = "",
        lessonTag: String = "",
        wordKind: String = "vocab",
        confusableGroup: String = "",
        sources: [DictationWordSource] = [.dictationError],
        status: DictationWordStatus = .active,
        srsStage: Int = 0,
        nextReviewDay: StudyDay? = nil,
        pinnedDay: StudyDay? = nil,
        lastAdvancedDay: StudyDay? = nil,
        wrongCount: Int = 0,
        correctStreak: Int = 0,
        lastWrongDay: StudyDay? = nil
    ) {
        self.id = id
        self.text = text
        self.coreChar = coreChar
        self.pinyin = pinyin
        self.contextWord = contextWord
        self.tip = tip
        self.lessonId = lessonId
        self.gradeTerm = gradeTerm
        self.unitTag = unitTag
        self.lessonTag = lessonTag
        self.wordKind = wordKind
        self.confusableGroup = confusableGroup
        self.sources = sources
        self.status = status
        self.srsStage = srsStage
        self.nextReviewDay = nextReviewDay
        self.pinnedDay = pinnedDay
        self.lastAdvancedDay = lastAdvancedDay
        self.wrongCount = wrongCount
        self.correctStreak = correctStreak
        self.lastWrongDay = lastWrongDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        coreChar = try c.decodeIfPresent(String.self, forKey: .coreChar)
        pinyin = try c.decodeIfPresent(String.self, forKey: .pinyin) ?? ""
        contextWord = try c.decodeIfPresent(String.self, forKey: .contextWord) ?? ""
        tip = try c.decodeIfPresent(String.self, forKey: .tip) ?? ""
        lessonId = try c.decodeIfPresent(String.self, forKey: .lessonId)
        gradeTerm = try c.decodeIfPresent(String.self, forKey: .gradeTerm) ?? ""
        unitTag = try c.decodeIfPresent(String.self, forKey: .unitTag) ?? ""
        lessonTag = try c.decodeIfPresent(String.self, forKey: .lessonTag) ?? ""
        wordKind = try c.decodeIfPresent(String.self, forKey: .wordKind) ?? "vocab"
        confusableGroup = try c.decodeIfPresent(String.self, forKey: .confusableGroup) ?? ""
        exercise = try c.decodeIfPresent(DictationExercise.self, forKey: .exercise)
        sources = try c.decodeIfPresent([DictationWordSource].self, forKey: .sources) ?? []
        status = try c.decodeIfPresent(DictationWordStatus.self, forKey: .status) ?? .active
        srsStage = try c.decodeIfPresent(Int.self, forKey: .srsStage) ?? 0
        nextReviewDay = try c.decodeIfPresent(StudyDay.self, forKey: .nextReviewDay)
        pinnedDay = try c.decodeIfPresent(StudyDay.self, forKey: .pinnedDay)
        lastAdvancedDay = try c.decodeIfPresent(StudyDay.self, forKey: .lastAdvancedDay)
        wrongCount = try c.decodeIfPresent(Int.self, forKey: .wrongCount) ?? 0
        correctStreak = try c.decodeIfPresent(Int.self, forKey: .correctStreak) ?? 0
        lastWrongDay = try c.decodeIfPresent(StudyDay.self, forKey: .lastWrongDay)
    }

    public var maxSourceWeight: Int {
        sources.map(\.priorityWeight).max() ?? 1
    }

    public var displaySource: DictationWordDisplaySource {
        if wrongCount > 0 || sources.contains(.dictationError) {
            return .error
        }
        if sources.contains(.hanziLookup) {
            return .lookup
        }
        return .lesson
    }
}

public enum DictationWordDisplaySource: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case error = "错词"
    case lookup = "查词"
    case lesson = "课内"
}

/// Unified, answer-safe presentation summary of where a dictation word came from.
/// Never includes target characters or lesson article titles so it stays safe to show while masked.
public struct DictationWordSourceSummary: Equatable, Sendable {
    public let category: DictationWordDisplaySource
    public let badgeLabel: String
    public let detailLabel: String
    public let lessonNo: Int?
    public let wrongCount: Int
    public let isReview: Bool
    public let isPest: Bool

    public init(
        category: DictationWordDisplaySource,
        badgeLabel: String,
        detailLabel: String,
        lessonNo: Int?,
        wrongCount: Int,
        isReview: Bool,
        isPest: Bool
    ) {
        self.category = category
        self.badgeLabel = badgeLabel
        self.detailLabel = detailLabel
        self.lessonNo = lessonNo
        self.wrongCount = wrongCount
        self.isReview = isReview
        self.isPest = isPest
    }

    public var prefixedDetailLabel: String {
        "来源：\(detailLabel)"
    }

    public static func resolve(
        poolWord: DictationWord?,
        lesson: DictationLesson?,
        isReview: Bool = false,
        isPest: Bool = false
    ) -> Self {
        let category = poolWord?.displaySource ?? .lesson
        let wrongCount = poolWord?.wrongCount ?? 0
        let sources = poolWord?.sources ?? (lesson != nil ? [.lessonImport] : [])
        let lessonNo = (lesson?.textbookLessonNo ?? lesson?.lessonNo).flatMap { $0 > 0 ? $0 : nil }
        let lessonShortTag: String? = {
            if let tb = lesson?.textbookLessonNo, tb > 0 { return "第\(tb)课" }
            if let dl = lesson?.displayLabel.trimmingCharacters(in: .whitespacesAndNewlines), !dl.isEmpty { return dl }
            return lessonNo.map { "第\($0)课" }
        }()
        let hasLessonRef = lesson != nil || poolWord?.lessonId != nil || sources.contains(.lessonImport)

        let badgeLabel: String = {
            switch category {
            case .error:
                return wrongCount > 0 ? "错词 · 错\(wrongCount)" : "错词"
            case .lookup:
                return "查词"
            case .lesson:
                return category.rawValue
            }
        }()

        let detailLabel: String = {
            switch category {
            case .error:
                let countPart = wrongCount > 0 ? "（错 \(wrongCount) 次）" : ""
                let lessonPart = lessonShortTag.map { " · \($0)" } ?? ""
                return "默写错词\(countPart)\(lessonPart)"
            case .lookup:
                if let lessonShortTag {
                    return "问生字查词 · \(lessonShortTag)"
                }
                return hasLessonRef ? "问生字查词（课内词）" : "问生字查词"
            case .lesson:
                let reviewSuffix = isReview ? " · 复习" : ""
                if let lessonShortTag {
                    return "课内 · \(lessonShortTag)\(reviewSuffix)"
                }
                if sources.contains(.readingBook) && !sources.contains(.lessonImport) {
                    return "伴读生词\(reviewSuffix)"
                }
                if sources.contains(.homeworkPinyin) && !sources.contains(.lessonImport) && poolWord?.lessonId == nil {
                    return "自主录入\(reviewSuffix)"
                }
                return "课内词库\(reviewSuffix)"
            }
        }()

        return Self(
            category: category,
            badgeLabel: badgeLabel,
            detailLabel: detailLabel,
            lessonNo: lessonNo,
            wrongCount: wrongCount,
            isReview: isReview,
            isPest: isPest
        )
    }
}

public enum DictationEventSource: String, Codable, Equatable, Sendable {
    case dictationError = "dictation_error"
    case homeworkPinyin = "homework_pinyin"
    case hanziLookup = "hanzi_lookup"
    case lessonImport = "lesson_import"
    case parentOverrideWrong = "parent_override_wrong"
}

public struct DictationWordEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let wordId: String
    public let eventDay: StudyDay
    public let sourceType: DictationEventSource
    public let note: String
    public let refSessionId: String?

    public init(
        id: String,
        wordId: String,
        eventDay: StudyDay,
        sourceType: DictationEventSource,
        note: String = "",
        refSessionId: String? = nil
    ) {
        self.id = id
        self.wordId = wordId
        self.eventDay = eventDay
        self.sourceType = sourceType
        self.note = note
        self.refSessionId = refSessionId
    }
}

public enum DictationLessonMode: String, Codable, Equatable, Sendable {
    case wordList = "word_list"
    case checkinOnly = "checkin_only"
}

public enum DictationLessonStatus: String, Codable, Equatable, Sendable {
    case pending
    case completed
    case skipped
}

public struct LessonWordEntry: Codable, Equatable, Sendable {
    public let text: String
    public let isSupplement: Bool

    public init(text: String, isSupplement: Bool = false) {
        self.text = text
        self.isSupplement = isSupplement
    }
}

public struct LessonPinyinItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(char)|\(word)" }
    public var char: String
    public var word: String
    public var pinyin: String

    public init(char: String, word: String, pinyin: String) {
        self.char = char
        self.word = word
        self.pinyin = pinyin
    }
}

public struct LessonPolyphoneReading: Codable, Equatable, Identifiable, Sendable {
    public var id: String { pinyin }
    public var pinyin: String
    public var words: [String]

    public init(pinyin: String, words: [String]) {
        self.pinyin = pinyin
        self.words = words
    }
}

public struct LessonPolyphoneItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { char }
    public var char: String
    public var readings: [LessonPolyphoneReading]
    public var sentence: String
    public var answers: [String]

    public init(char: String, readings: [LessonPolyphoneReading], sentence: String, answers: [String]) {
        self.char = char
        self.readings = readings
        self.sentence = sentence
        self.answers = answers
    }
}

public enum DictationPolyphoneMode: String, Codable, Equatable, Sendable {
    case sentence
    case charAndWords
}

/// A typed question survives a retry, offline sync and review even after its lesson changes.
/// The readable text is also the review pool key. Keep it in sync with dictation.exercise_text.
public enum DictationExercise: Codable, Equatable, Sendable {
    case pinyin(item: LessonPinyinItem)
    case polyphone(item: LessonPolyphoneItem, mode: DictationPolyphoneMode)

    public var text: String {
        switch self {
        case .pinyin(let item): return "注音·\(item.word)（\(item.char)）"
        case .polyphone(let item, .sentence): return "语境·\(item.char)·\(item.sentence)"
        case .polyphone(let item, .charAndWords): return "组词·\(item.char)"
        }
    }

    public var answer: String {
        switch self {
        case .pinyin(let item): return item.pinyin
        case .polyphone(let item, .sentence): return item.answers.joined(separator: "、")
        case .polyphone(let item, .charAndWords):
            return item.readings.map { "\($0.pinyin) \($0.words.joined(separator: "、"))" }.joined(separator: "  ")
        }
    }
}

public struct DictationPolyphoneQuestion: Equatable, Identifiable, Sendable {
    public let item: LessonPolyphoneItem
    public var mode: DictationPolyphoneMode
    public var exercise: DictationExercise { .polyphone(item: item, mode: mode) }
    public var id: String { exercise.text }

    public init(item: LessonPolyphoneItem, mode: DictationPolyphoneMode = .sentence) {
        self.item = item
        self.mode = mode
    }
}

public struct DictationWorkout: Equatable, Sendable {
    public var words: [TodayDictationPrompt] = []
    public var pinyin: [LessonPinyinItem] = []
    public var polyphones: [DictationPolyphoneQuestion] = []
    public var reviewExerciseKeys: Set<String> = []
    public var pinnedExerciseKeys: Set<String> = []
    public var count: Int { words.count + pinyin.count + polyphones.count }
    public var reviewWordCount: Int { words.filter(\.isReview).count }
    public var pinnedWordCount: Int { words.filter(\.isPinned).count }
    public var totalPinnedCount: Int { pinnedWordCount + pinnedExerciseKeys.count }
    public var totalReviewCount: Int { reviewWordCount + reviewExerciseKeys.count }
    public var totalLessonCount: Int { max(0, count - totalReviewCount) }

    public init() {}

    public mutating func append(_ exercise: DictationExercise, isReview: Bool = false, isPinned: Bool = false) {
        switch exercise {
        case .pinyin(let item): pinyin.append(item)
        case .polyphone(let item, let mode): polyphones.append(.init(item: item, mode: mode))
        }
        if isReview {
            reviewExerciseKeys.insert(exercise.text)
        }
        if isPinned {
            pinnedExerciseKeys.insert(exercise.text)
        }
    }

    public static func replay(_ items: [DictationSessionItem], wrongOnly: Bool) -> Self {
        var workout = Self()
        for item in items where !wrongOnly || item.kidWrong || item.parentOverrideWrong {
            if let exercise = item.exercise {
                workout.append(exercise)
            } else {
                workout.words.append(.init(text: item.text, poolWordId: item.wordId))
            }
        }
        return workout
    }
}

public struct DictationLesson: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var lessonNo: Int
    public var textbookLessonNo: Int?
    public var unitNo: Int?
    public var lessonKind: String
    public var displayLabel: String
    public var title: String
    public var scheduledDay: StudyDay
    public var mode: DictationLessonMode
    public var sourceBook: String
    public var words: [LessonWordEntry]
    public var pinyinItems: [LessonPinyinItem]
    public var polyphoneItems: [LessonPolyphoneItem]
    public var status: DictationLessonStatus
    public var completedDay: StudyDay?

    enum CodingKeys: String, CodingKey {
        case id, lessonNo, textbookLessonNo, unitNo, lessonKind, displayLabel, title, scheduledDay, mode, sourceBook, words, pinyinItems, polyphoneItems, status, completedDay
    }

    public init(
        id: String,
        lessonNo: Int,
        textbookLessonNo: Int? = nil,
        unitNo: Int? = nil,
        lessonKind: String = "textbook",
        displayLabel: String = "",
        title: String,
        scheduledDay: StudyDay,
        mode: DictationLessonMode = .wordList,
        sourceBook: String = "",
        words: [LessonWordEntry] = [],
        pinyinItems: [LessonPinyinItem] = [],
        polyphoneItems: [LessonPolyphoneItem] = [],
        status: DictationLessonStatus = .pending,
        completedDay: StudyDay? = nil
    ) {
        self.id = id
        self.lessonNo = lessonNo
        self.textbookLessonNo = textbookLessonNo
        self.unitNo = unitNo
        self.lessonKind = lessonKind
        self.displayLabel = displayLabel
        self.title = title
        self.scheduledDay = scheduledDay
        self.mode = mode
        self.sourceBook = sourceBook
        self.words = words
        self.pinyinItems = pinyinItems
        self.polyphoneItems = polyphoneItems
        self.status = status
        self.completedDay = completedDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        lessonNo = try c.decode(Int.self, forKey: .lessonNo)
        textbookLessonNo = try c.decodeIfPresent(Int.self, forKey: .textbookLessonNo)
        unitNo = try c.decodeIfPresent(Int.self, forKey: .unitNo)
        lessonKind = try c.decodeIfPresent(String.self, forKey: .lessonKind) ?? "textbook"
        displayLabel = try c.decodeIfPresent(String.self, forKey: .displayLabel) ?? ""
        title = try c.decode(String.self, forKey: .title)
        scheduledDay = try c.decode(StudyDay.self, forKey: .scheduledDay)
        mode = try c.decodeIfPresent(DictationLessonMode.self, forKey: .mode) ?? .wordList
        sourceBook = try c.decodeIfPresent(String.self, forKey: .sourceBook) ?? ""
        words = try c.decodeIfPresent([LessonWordEntry].self, forKey: .words) ?? []
        pinyinItems = try c.decodeIfPresent([LessonPinyinItem].self, forKey: .pinyinItems) ?? []
        polyphoneItems = try c.decodeIfPresent([LessonPolyphoneItem].self, forKey: .polyphoneItems) ?? []
        status = try c.decodeIfPresent(DictationLessonStatus.self, forKey: .status) ?? .pending
        completedDay = try c.decodeIfPresent(StudyDay.self, forKey: .completedDay)
    }
}

public struct TodayDictationPrompt: Codable, Equatable, Sendable {
    public let isLessonAssignment: Bool?
    public let exercise: DictationExercise?
    public let text: String
    public let poolWordId: String?
    public let lessonId: String?
    public let isSupplement: Bool
    public let isReview: Bool
    public let isPinned: Bool
    public let bucket: DictationPromptBucket
    public let reason: String

    public init(
        text: String,
        poolWordId: String? = nil,
        lessonId: String? = nil,
        isSupplement: Bool = false,
        isReview: Bool = false,
        isPinned: Bool = false,
        bucket: DictationPromptBucket? = nil,
        reason: String = "",
        exercise: DictationExercise? = nil,
        isLessonAssignment: Bool? = nil
    ) {
        self.isLessonAssignment = isLessonAssignment
        self.exercise = exercise
        self.text = text
        self.poolWordId = poolWordId
        self.lessonId = lessonId
        self.isSupplement = isSupplement
        self.isReview = isReview
        self.isPinned = isPinned
        self.bucket = bucket ?? (isPinned ? .pinned : (isReview ? .errorReview : .lesson))
        self.reason = reason
    }
}

public struct DictationAttemptInput: Codable, Equatable, Sendable {
    public let exercise: DictationExercise?
    public let text: String
    public let isWrong: Bool
    public let lessonId: String?

    public init(text: String, isWrong: Bool, lessonId: String? = nil, exercise: DictationExercise? = nil) {
        self.exercise = exercise
        self.text = exercise?.text ?? text
        self.isWrong = isWrong
        self.lessonId = lessonId
    }
}

public struct DictationSessionItem: Codable, Equatable, Sendable {
    public var exercise: DictationExercise?
    public let wordId: String?
    public let text: String
    public var kidWrong: Bool
    public var parentOverrideWrong: Bool
    public let prevStage: Int?
    public var nextStage: Int?
    public var nextReviewDay: StudyDay?
    public let advancedToday: Bool

    public init(
        wordId: String?,
        text: String,
        kidWrong: Bool,
        parentOverrideWrong: Bool = false,
        prevStage: Int?,
        nextStage: Int?,
        nextReviewDay: StudyDay?,
        advancedToday: Bool
    ) {
        self.wordId = wordId
        self.text = text
        self.kidWrong = kidWrong
        self.parentOverrideWrong = parentOverrideWrong
        self.prevStage = prevStage
        self.nextStage = nextStage
        self.nextReviewDay = nextReviewDay
        self.advancedToday = advancedToday
    }
}

// MARK: - Handwriting 25-Point Models

public enum HomeworkTypeTag: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case copy
    case exam
    case workbook
}

public enum HandwritingDimension: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case grid
    case spacing
    case structure
    case mainStroke = "main_stroke"
    case neatness

    public var displayName: String {
        switch self {
        case .grid: return "占格"
        case .spacing: return "字距"
        case .structure: return "结构"
        case .mainStroke: return "主笔"
        case .neatness: return "涂改"
        }
    }

    public var defaultRemedy: String {
        switch self {
        case .grid:
            return "「上留空、下贴线」田字格边界打卡：先用红笔描出底线，专练贴底线与占格 2/3。"
        case .spacing:
            return "「塞半个字」横线透气练法：写完一字轻点半格空位再落下一字，控制整排底齐。"
        case .structure:
            return "「遮一半看另一半」专项练法：遮右边练左偏旁收窄到 1/3，再练重心压竖中线。"
        case .mainStroke:
            return "「眯眼找最长笔」训练：每天挑 5 个字先标出主笔，书写时拉长主笔 20%。"
        case .neatness:
            return "「想 2 秒再落笔 + 单横线改错」洁净挑战：写错只许轻划一条横线，不许涂黑。"
        }
    }
}

public struct HandwritingScores: Codable, Equatable, Sendable {
    public var grid: Int
    public var spacing: Int
    public var structure: Int
    public var mainStroke: Int
    public var neatness: Int

    public init(grid: Int, spacing: Int, structure: Int, mainStroke: Int, neatness: Int) {
        self.grid = Self.clamp(grid)
        self.spacing = Self.clamp(spacing)
        self.structure = Self.clamp(structure)
        self.mainStroke = Self.clamp(mainStroke)
        self.neatness = Self.clamp(neatness)
    }

    public func score(for dimension: HandwritingDimension) -> Int {
        switch dimension {
        case .grid: return grid
        case .spacing: return spacing
        case .structure: return structure
        case .mainStroke: return mainStroke
        case .neatness: return neatness
        }
    }

    public var total: Int {
        grid + spacing + structure + mainStroke + neatness
    }

    public var fivePointScale: Double {
        (Double(total) / 5.0 * 10.0).rounded() / 10.0
    }

    private static func clamp(_ value: Int) -> Int {
        min(5, max(1, value))
    }
}

public struct HandwritingFixChar: Codable, Equatable, Sendable {
    public var char: String
    public var location: String?
    public var bbox: [Double]?
    public var issueDimension: HandwritingDimension
    public var guideType: String?
    public var currentProblem: String?
    public var howToFix: String
    public var practiceCount: Int
    public var tomorrowRule: String

    public init(
        char: String,
        location: String? = nil,
        bbox: [Double]? = nil,
        issueDimension: HandwritingDimension,
        guideType: String? = nil,
        currentProblem: String? = nil,
        howToFix: String,
        practiceCount: Int = 3,
        tomorrowRule: String
    ) {
        self.char = char
        self.location = location
        self.bbox = bbox
        self.issueDimension = issueDimension
        self.guideType = guideType
        self.currentProblem = currentProblem
        self.howToFix = howToFix
        self.practiceCount = max(1, min(10, practiceCount))
        self.tomorrowRule = tomorrowRule
    }
}

public struct HandwritingCheckRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let checkDay: StudyDay
    public var homeworkTypes: [HomeworkTypeTag]
    public var selfScores: HandwritingScores
    public var parentScores: HandwritingScores?
    public var kidFixChar: HandwritingFixChar?
    public var parentFixChar: HandwritingFixChar?

    public init(
        id: String,
        checkDay: StudyDay,
        homeworkTypes: [HomeworkTypeTag] = [.copy],
        selfScores: HandwritingScores,
        parentScores: HandwritingScores? = nil,
        kidFixChar: HandwritingFixChar? = nil,
        parentFixChar: HandwritingFixChar? = nil
    ) {
        self.id = id
        self.checkDay = checkDay
        self.homeworkTypes = homeworkTypes
        self.selfScores = selfScores
        self.parentScores = parentScores
        self.kidFixChar = kidFixChar
        self.parentFixChar = parentFixChar
    }

    public var effectiveScores: HandwritingScores {
        parentScores ?? selfScores
    }

    public var effectiveFixChar: HandwritingFixChar? {
        parentFixChar ?? kidFixChar
    }
}

public struct HandwritingGoalConfig: Codable, Equatable, Sendable {
    public var startScore: Double
    public var targetScore: Double
    public var weeks: Int
    public var calibrationMinAnchors: Int

    public init(
        startScore: Double = 12.0,
        targetScore: Double = 22.5,
        weeks: Int = 3,
        calibrationMinAnchors: Int = 5
    ) {
        self.startScore = startScore
        self.targetScore = targetScore
        self.weeks = max(1, min(12, weeks))
        self.calibrationMinAnchors = max(1, min(20, calibrationMinAnchors))
    }
}
