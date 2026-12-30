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

public struct ChineseStudyPageStats: Codable, Equatable, Sendable {
    public var totalChars: Int
    public var gridIssueCount: Int
    public var structureIssueCount: Int
    public var mainStrokeIssueCount: Int
    public var neatnessIssueCount: Int
    public var summaryLine: String

    public init(
        totalChars: Int = 0,
        gridIssueCount: Int = 0,
        structureIssueCount: Int = 0,
        mainStrokeIssueCount: Int = 0,
        neatnessIssueCount: Int = 0,
        summaryLine: String = ""
    ) {
        self.totalChars = totalChars
        self.gridIssueCount = gridIssueCount
        self.structureIssueCount = structureIssueCount
        self.mainStrokeIssueCount = mainStrokeIssueCount
        self.neatnessIssueCount = neatnessIssueCount
        self.summaryLine = summaryLine
    }

    enum CodingKeys: String, CodingKey {
        case totalChars, gridIssueCount, structureIssueCount, mainStrokeIssueCount, neatnessIssueCount, summaryLine
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalChars = try c.decodeIfPresent(Int.self, forKey: .totalChars) ?? 0
        gridIssueCount = try c.decodeIfPresent(Int.self, forKey: .gridIssueCount) ?? 0
        structureIssueCount = try c.decodeIfPresent(Int.self, forKey: .structureIssueCount) ?? 0
        mainStrokeIssueCount = try c.decodeIfPresent(Int.self, forKey: .mainStrokeIssueCount) ?? 0
        neatnessIssueCount = try c.decodeIfPresent(Int.self, forKey: .neatnessIssueCount) ?? 0
        summaryLine = try c.decodeIfPresent(String.self, forKey: .summaryLine) ?? ""
    }
}

public struct ChineseStudyDeductionAnnotation: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "deduction-\(index)" }
    public var index: Int
    public var label: String
    public var location: String?
    public var dimension: String
    public var deduct: Int
    public var note: String
    public var bbox: [Double]?

    public init(
        index: Int,
        label: String = "",
        location: String? = nil,
        dimension: String = "grid",
        deduct: Int = 1,
        note: String = "",
        bbox: [Double]? = nil
    ) {
        self.index = index
        self.label = label
        self.location = location
        self.dimension = dimension
        self.deduct = deduct
        self.note = note
        self.bbox = bbox
    }

    enum CodingKeys: String, CodingKey {
        case index, label, location, dimension, deduct, note, bbox
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 1
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        location = try c.decodeIfPresent(String.self, forKey: .location)
        dimension = try c.decodeIfPresent(String.self, forKey: .dimension) ?? "grid"
        deduct = try c.decodeIfPresent(Int.self, forKey: .deduct) ?? 1
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        bbox = try c.decodeIfPresent([Double].self, forKey: .bbox)
    }
}

public struct ChineseStudyTomorrowGoalOption: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var dimension: String
    public var dimensionName: String
    public var title: String
    public var targetRule: String
    public var strictnessLevel: Int

    public init(
        id: String,
        dimension: String = "grid",
        dimensionName: String = "占格",
        title: String = "",
        targetRule: String = "",
        strictnessLevel: Int = 2
    ) {
        self.id = id
        self.dimension = dimension
        self.dimensionName = dimensionName
        self.title = title
        self.targetRule = targetRule
        self.strictnessLevel = strictnessLevel
    }

    enum CodingKeys: String, CodingKey {
        case id, dimension, dimensionName, title, targetRule, strictnessLevel
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        dimension = try c.decodeIfPresent(String.self, forKey: .dimension) ?? "grid"
        dimensionName = try c.decodeIfPresent(String.self, forKey: .dimensionName) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        targetRule = try c.decodeIfPresent(String.self, forKey: .targetRule) ?? ""
        strictnessLevel = try c.decodeIfPresent(Int.self, forKey: .strictnessLevel) ?? 2
    }
}

public struct ChineseStudyActiveTomorrowGoal: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var dimension: String
    public var dimensionName: String
    public var title: String
    public var targetRule: String
    public var strictnessLevel: Int
    public var selectedDay: String

    public init(
        id: String,
        dimension: String = "grid",
        dimensionName: String = "占格",
        title: String = "",
        targetRule: String = "",
        strictnessLevel: Int = 2,
        selectedDay: String = ""
    ) {
        self.id = id
        self.dimension = dimension
        self.dimensionName = dimensionName
        self.title = title
        self.targetRule = targetRule
        self.strictnessLevel = strictnessLevel
        self.selectedDay = selectedDay
    }

    enum CodingKeys: String, CodingKey {
        case id, dimension, dimensionName, title, targetRule, strictnessLevel, selectedDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        dimension = try c.decodeIfPresent(String.self, forKey: .dimension) ?? "grid"
        dimensionName = try c.decodeIfPresent(String.self, forKey: .dimensionName) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        targetRule = try c.decodeIfPresent(String.self, forKey: .targetRule) ?? ""
        strictnessLevel = try c.decodeIfPresent(Int.self, forKey: .strictnessLevel) ?? 2
        selectedDay = try c.decodeIfPresent(String.self, forKey: .selectedDay) ?? ""
    }
}

public struct ChineseStudyPreviousGoalCheck: Codable, Equatable, Sendable {
    public var goalTitle: String
    public var dimension: String
    public var achieved: Bool
    public var comment: String

    public init(goalTitle: String = "", dimension: String = "", achieved: Bool = false, comment: String = "") {
        self.goalTitle = goalTitle
        self.dimension = dimension
        self.achieved = achieved
        self.comment = comment
    }

    enum CodingKeys: String, CodingKey {
        case goalTitle, dimension, achieved, comment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goalTitle = try c.decodeIfPresent(String.self, forKey: .goalTitle) ?? ""
        dimension = try c.decodeIfPresent(String.self, forKey: .dimension) ?? ""
        achieved = try c.decodeIfPresent(Bool.self, forKey: .achieved) ?? false
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
    }
}

public struct ChineseStudyWeeklyWindow: Codable, Equatable, Sendable {
    public var startDay: String
    public var endDay: String
    public var checkCount: Int

    public init(startDay: String = "", endDay: String = "", checkCount: Int = 0) {
        self.startDay = startDay
        self.endDay = endDay
        self.checkCount = checkCount
    }

    enum CodingKeys: String, CodingKey {
        case startDay, endDay, checkCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startDay = try c.decodeIfPresent(String.self, forKey: .startDay) ?? ""
        endDay = try c.decodeIfPresent(String.self, forKey: .endDay) ?? ""
        checkCount = try c.decodeIfPresent(Int.self, forKey: .checkCount) ?? 0
    }
}

public struct ChineseStudyWeeklyComparison: Codable, Equatable, Sendable {
    public var isReadyForReview: Bool
    public var daySpan: Int
    public var recentWindow: ChineseStudyWeeklyWindow
    public var priorWindow: ChineseStudyWeeklyWindow
    public var recentAverages: [String: Double]?
    public var priorAverages: [String: Double]?
    public var recentTotalAverage: Double?
    public var priorTotalAverage: Double?
    public var totalDelta: Double?
    public var dimensionDeltas: [String: Double]
    public var improvedDimensions: [String]
    public var needsAttentionDimensions: [String]
    public var goalsChosenCount: Int

    public init(
        isReadyForReview: Bool = false,
        daySpan: Int = 7,
        recentWindow: ChineseStudyWeeklyWindow = ChineseStudyWeeklyWindow(),
        priorWindow: ChineseStudyWeeklyWindow = ChineseStudyWeeklyWindow(),
        recentAverages: [String: Double]? = nil,
        priorAverages: [String: Double]? = nil,
        recentTotalAverage: Double? = nil,
        priorTotalAverage: Double? = nil,
        totalDelta: Double? = nil,
        dimensionDeltas: [String: Double] = [:],
        improvedDimensions: [String] = [],
        needsAttentionDimensions: [String] = [],
        goalsChosenCount: Int = 0
    ) {
        self.isReadyForReview = isReadyForReview
        self.daySpan = daySpan
        self.recentWindow = recentWindow
        self.priorWindow = priorWindow
        self.recentAverages = recentAverages
        self.priorAverages = priorAverages
        self.recentTotalAverage = recentTotalAverage
        self.priorTotalAverage = priorTotalAverage
        self.totalDelta = totalDelta
        self.dimensionDeltas = dimensionDeltas
        self.improvedDimensions = improvedDimensions
        self.needsAttentionDimensions = needsAttentionDimensions
        self.goalsChosenCount = goalsChosenCount
    }

    enum CodingKeys: String, CodingKey {
        case isReadyForReview, daySpan, recentWindow, priorWindow, recentAverages, priorAverages
        case recentTotalAverage, priorTotalAverage, totalDelta, dimensionDeltas
        case improvedDimensions, needsAttentionDimensions, goalsChosenCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isReadyForReview = try c.decodeIfPresent(Bool.self, forKey: .isReadyForReview) ?? false
        daySpan = try c.decodeIfPresent(Int.self, forKey: .daySpan) ?? 7
        recentWindow = try c.decodeIfPresent(ChineseStudyWeeklyWindow.self, forKey: .recentWindow) ?? ChineseStudyWeeklyWindow()
        priorWindow = try c.decodeIfPresent(ChineseStudyWeeklyWindow.self, forKey: .priorWindow) ?? ChineseStudyWeeklyWindow()
        recentAverages = try c.decodeIfPresent([String: Double].self, forKey: .recentAverages)
        priorAverages = try c.decodeIfPresent([String: Double].self, forKey: .priorAverages)
        recentTotalAverage = try c.decodeIfPresent(Double.self, forKey: .recentTotalAverage)
        priorTotalAverage = try c.decodeIfPresent(Double.self, forKey: .priorTotalAverage)
        totalDelta = try c.decodeIfPresent(Double.self, forKey: .totalDelta)
        dimensionDeltas = try c.decodeIfPresent([String: Double].self, forKey: .dimensionDeltas) ?? [:]
        improvedDimensions = try c.decodeIfPresent([String].self, forKey: .improvedDimensions) ?? []
        needsAttentionDimensions = try c.decodeIfPresent([String].self, forKey: .needsAttentionDimensions) ?? []
        goalsChosenCount = try c.decodeIfPresent(Int.self, forKey: .goalsChosenCount) ?? 0
    }
}

public struct ChineseStudyHandwritingProgressResponse: Codable, Equatable, Sendable {
    public let startDay: String
    public let endDay: String
    public let weekStartDay: String
    public let weeklyComparison: ChineseStudyWeeklyComparison?

    enum CodingKeys: String, CodingKey {
        case startDay, endDay, weekStartDay, weeklyComparison
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startDay = try c.decodeIfPresent(String.self, forKey: .startDay) ?? ""
        endDay = try c.decodeIfPresent(String.self, forKey: .endDay) ?? ""
        weekStartDay = try c.decodeIfPresent(String.self, forKey: .weekStartDay) ?? ""
        weeklyComparison = try c.decodeIfPresent(ChineseStudyWeeklyComparison.self, forKey: .weeklyComparison)
    }
}

public struct ChineseStudyAIFeedback: Codable, Equatable, Sendable {
    public var firstImpression: ChineseStudyFirstImpression?
    public var paperType: String
    public var tianzigeAlignMode: String
    public var pageStats: ChineseStudyPageStats?
    public var dimensionChecks: [String: [Bool]]
    public var dimensionTags: [String: String]
    public var dimensionComments: [String: String]
    public var deductionAnnotations: [ChineseStudyDeductionAnnotation]
    public var bestChars: [ChineseStudyBestChar]
    public var suggestedFixChar: HandwritingFixChar?
    public var nextFocusOneLiner: String
    public var tomorrowGoalOptions: [ChineseStudyTomorrowGoalOption]
    public var previousGoalCheck: ChineseStudyPreviousGoalCheck?
    public var parentTip: String
    public var overallComment: String
    public var anchorCountUsed: Int

    public init(
        firstImpression: ChineseStudyFirstImpression? = nil,
        paperType: String = "",
        tianzigeAlignMode: String = "",
        pageStats: ChineseStudyPageStats? = nil,
        dimensionChecks: [String: [Bool]] = [:],
        dimensionTags: [String: String] = [:],
        dimensionComments: [String: String] = [:],
        deductionAnnotations: [ChineseStudyDeductionAnnotation] = [],
        bestChars: [ChineseStudyBestChar] = [],
        suggestedFixChar: HandwritingFixChar? = nil,
        nextFocusOneLiner: String = "",
        tomorrowGoalOptions: [ChineseStudyTomorrowGoalOption] = [],
        previousGoalCheck: ChineseStudyPreviousGoalCheck? = nil,
        parentTip: String = "",
        overallComment: String = "",
        anchorCountUsed: Int = 0
    ) {
        self.firstImpression = firstImpression
        self.paperType = paperType
        self.tianzigeAlignMode = tianzigeAlignMode
        self.pageStats = pageStats
        self.dimensionChecks = dimensionChecks
        self.dimensionTags = dimensionTags
        self.dimensionComments = dimensionComments
        self.deductionAnnotations = deductionAnnotations
        self.bestChars = bestChars
        self.suggestedFixChar = suggestedFixChar
        self.nextFocusOneLiner = nextFocusOneLiner
        self.tomorrowGoalOptions = tomorrowGoalOptions
        self.previousGoalCheck = previousGoalCheck
        self.parentTip = parentTip
        self.overallComment = overallComment
        self.anchorCountUsed = anchorCountUsed
    }

    enum CodingKeys: String, CodingKey {
        case firstImpression, paperType, tianzigeAlignMode, pageStats
        case dimensionChecks, dimensionTags, dimensionComments
        case deductionAnnotations, bestChars, suggestedFixChar
        case nextFocusOneLiner, tomorrowGoalOptions, previousGoalCheck
        case parentTip, overallComment, anchorCountUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstImpression = try c.decodeIfPresent(ChineseStudyFirstImpression.self, forKey: .firstImpression)
        paperType = try c.decodeIfPresent(String.self, forKey: .paperType) ?? ""
        tianzigeAlignMode = try c.decodeIfPresent(String.self, forKey: .tianzigeAlignMode) ?? ""
        pageStats = try c.decodeIfPresent(ChineseStudyPageStats.self, forKey: .pageStats)
        dimensionChecks = try c.decodeIfPresent([String: [Bool]].self, forKey: .dimensionChecks) ?? [:]
        dimensionTags = try c.decodeIfPresent([String: String].self, forKey: .dimensionTags) ?? [:]
        dimensionComments = try c.decodeIfPresent([String: String].self, forKey: .dimensionComments) ?? [:]
        deductionAnnotations = try c.decodeIfPresent([ChineseStudyDeductionAnnotation].self, forKey: .deductionAnnotations) ?? []
        bestChars = try c.decodeIfPresent([ChineseStudyBestChar].self, forKey: .bestChars) ?? []
        suggestedFixChar = try c.decodeIfPresent(HandwritingFixChar.self, forKey: .suggestedFixChar)
        nextFocusOneLiner = try c.decodeIfPresent(String.self, forKey: .nextFocusOneLiner) ?? ""
        tomorrowGoalOptions = try c.decodeIfPresent([ChineseStudyTomorrowGoalOption].self, forKey: .tomorrowGoalOptions) ?? []
        previousGoalCheck = try c.decodeIfPresent(ChineseStudyPreviousGoalCheck.self, forKey: .previousGoalCheck)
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
    public let pageIndex: Int?
    public let bbox: [Double]?
    public let crossedOut: String?
    public let rechecked: Bool?
    public let needsReview: Bool?
    public var requiresConfirmation: Bool {
        needsReview == true || ["unmatched", "unverified", "needs_review", "missing"].contains(errorType)
    }

    enum CodingKeys: String, CodingKey {
        case text, isWrong, recognizedText, errorType, reason, pageIndex, bbox, crossedOut, rechecked, needsReview
    }

    public init(
        text: String,
        isWrong: Bool,
        recognizedText: String = "",
        errorType: String = "correct",
        reason: String = "",
        pageIndex: Int? = nil,
        bbox: [Double]? = nil,
        crossedOut: String? = nil,
        rechecked: Bool? = nil,
        needsReview: Bool? = nil
    ) {
        self.id = UUID().uuidString
        self.text = text
        self.isWrong = isWrong
        self.recognizedText = recognizedText
        self.errorType = errorType
        self.reason = reason
        self.pageIndex = pageIndex
        self.bbox = bbox
        self.crossedOut = crossedOut
        self.rechecked = rechecked
        self.needsReview = needsReview
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID().uuidString
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        let verdict = try c.decodeIfPresent(Bool.self, forKey: .isWrong)
        isWrong = verdict ?? false
        needsReview = verdict == nil ? true : try c.decodeIfPresent(Bool.self, forKey: .needsReview)
        recognizedText = try c.decodeIfPresent(String.self, forKey: .recognizedText) ?? ""
        errorType = try c.decodeIfPresent(String.self, forKey: .errorType) ?? (isWrong ? "wrong_char" : "correct")
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        pageIndex = try c.decodeIfPresent(Int.self, forKey: .pageIndex)
        bbox = try c.decodeIfPresent([Double].self, forKey: .bbox)
        crossedOut = try c.decodeIfPresent(String.self, forKey: .crossedOut)
        rechecked = try c.decodeIfPresent(Bool.self, forKey: .rechecked)
    }
}

public struct ChineseStudyDictationAIGradeResponse: Codable, Equatable, Sendable {
    public let items: [ChineseStudyDictationAIGradeItem]
    public let totalCount: Int
    public let wrongCount: Int
    public let correctCount: Int
    public let overallComment: String
    public let modelName: String?
    public let modelId: String?
    public let photoIds: [String]?

    enum CodingKeys: String, CodingKey {
        case items, totalCount, wrongCount, correctCount, overallComment, modelName, modelId, photoIds
    }

    public init(
        items: [ChineseStudyDictationAIGradeItem],
        totalCount: Int,
        wrongCount: Int,
        correctCount: Int,
        overallComment: String,
        modelName: String? = nil,
        modelId: String? = nil,
        photoIds: [String]? = nil
    ) {
        self.items = items
        self.totalCount = totalCount
        self.wrongCount = wrongCount
        self.correctCount = correctCount
        self.overallComment = overallComment
        self.modelName = modelName
        self.modelId = modelId
        self.photoIds = photoIds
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
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
        modelId = try c.decodeIfPresent(String.self, forKey: .modelId)
        photoIds = try c.decodeIfPresent([String].self, forKey: .photoIds)
    }
}

public struct ChineseStudyHandwritingAIScoreResponse: Codable, Equatable, Sendable {
    public let firstImpression: ChineseStudyFirstImpression?
    public let paperType: String
    public let tianzigeAlignMode: String
    public let pageStats: ChineseStudyPageStats?
    public let aiScores: HandwritingScores
    public let aiTotal: Int
    public let fivePointScale: Double
    public let dimensionChecks: [String: [Bool]]
    public let dimensionTags: [String: String]
    public let dimensionComments: [String: String]
    public let deductionAnnotations: [ChineseStudyDeductionAnnotation]
    public let bestChars: [ChineseStudyBestChar]
    public let suggestedFixChar: HandwritingFixChar?
    public let nextFocusOneLiner: String
    public let tomorrowGoalOptions: [ChineseStudyTomorrowGoalOption]
    public let previousGoalCheck: ChineseStudyPreviousGoalCheck?
    public let parentTip: String
    public let overallComment: String
    public let anchorCountUsed: Int

    enum CodingKeys: String, CodingKey {
        case firstImpression, paperType, tianzigeAlignMode, pageStats
        case aiScores, aiTotal, fivePointScale
        case dimensionChecks, dimensionTags, dimensionComments
        case deductionAnnotations, bestChars, suggestedFixChar
        case nextFocusOneLiner, tomorrowGoalOptions, previousGoalCheck
        case parentTip, overallComment, anchorCountUsed
    }

    public init(
        firstImpression: ChineseStudyFirstImpression? = nil,
        paperType: String = "",
        tianzigeAlignMode: String = "",
        pageStats: ChineseStudyPageStats? = nil,
        aiScores: HandwritingScores, aiTotal: Int, fivePointScale: Double,
        dimensionChecks: [String: [Bool]] = [:],
        dimensionTags: [String: String] = [:],
        dimensionComments: [String: String] = [:],
        deductionAnnotations: [ChineseStudyDeductionAnnotation] = [],
        bestChars: [ChineseStudyBestChar] = [],
        suggestedFixChar: HandwritingFixChar? = nil,
        nextFocusOneLiner: String = "",
        tomorrowGoalOptions: [ChineseStudyTomorrowGoalOption] = [],
        previousGoalCheck: ChineseStudyPreviousGoalCheck? = nil,
        parentTip: String = "",
        overallComment: String = "", anchorCountUsed: Int = 0
    ) {
        self.firstImpression = firstImpression
        self.paperType = paperType
        self.tianzigeAlignMode = tianzigeAlignMode
        self.pageStats = pageStats
        self.aiScores = aiScores
        self.aiTotal = aiTotal
        self.fivePointScale = fivePointScale
        self.dimensionChecks = dimensionChecks
        self.dimensionTags = dimensionTags
        self.dimensionComments = dimensionComments
        self.deductionAnnotations = deductionAnnotations
        self.bestChars = bestChars
        self.suggestedFixChar = suggestedFixChar
        self.nextFocusOneLiner = nextFocusOneLiner
        self.tomorrowGoalOptions = tomorrowGoalOptions
        self.previousGoalCheck = previousGoalCheck
        self.parentTip = parentTip
        self.overallComment = overallComment
        self.anchorCountUsed = anchorCountUsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstImpression = try c.decodeIfPresent(ChineseStudyFirstImpression.self, forKey: .firstImpression)
        paperType = try c.decodeIfPresent(String.self, forKey: .paperType) ?? ""
        tianzigeAlignMode = try c.decodeIfPresent(String.self, forKey: .tianzigeAlignMode) ?? ""
        pageStats = try c.decodeIfPresent(ChineseStudyPageStats.self, forKey: .pageStats)
        let decodedScores = try c.decodeIfPresent(HandwritingScores.self, forKey: .aiScores)
            ?? HandwritingScores(grid: 3, spacing: 3, structure: 3, mainStroke: 3, neatness: 3)
        aiScores = decodedScores
        aiTotal = try c.decodeIfPresent(Int.self, forKey: .aiTotal) ?? decodedScores.total
        fivePointScale = try c.decodeIfPresent(Double.self, forKey: .fivePointScale) ?? (Double(decodedScores.total) / 5.0)
        dimensionChecks = try c.decodeIfPresent([String: [Bool]].self, forKey: .dimensionChecks) ?? [:]
        dimensionTags = try c.decodeIfPresent([String: String].self, forKey: .dimensionTags) ?? [:]
        dimensionComments = try c.decodeIfPresent([String: String].self, forKey: .dimensionComments) ?? [:]
        deductionAnnotations = try c.decodeIfPresent([ChineseStudyDeductionAnnotation].self, forKey: .deductionAnnotations) ?? []
        bestChars = try c.decodeIfPresent([ChineseStudyBestChar].self, forKey: .bestChars) ?? []
        suggestedFixChar = try c.decodeIfPresent(HandwritingFixChar.self, forKey: .suggestedFixChar)
        nextFocusOneLiner = try c.decodeIfPresent(String.self, forKey: .nextFocusOneLiner) ?? ""
        tomorrowGoalOptions = try c.decodeIfPresent([ChineseStudyTomorrowGoalOption].self, forKey: .tomorrowGoalOptions) ?? []
        previousGoalCheck = try c.decodeIfPresent(ChineseStudyPreviousGoalCheck.self, forKey: .previousGoalCheck)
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
    public var paperType: String
    public var selectedTomorrowGoal: ChineseStudyTomorrowGoalOption?

    enum CodingKeys: String, CodingKey {
        case checkId, checkDay, homeworkTypes, selfScores, bestChars, kidFixChar
        case selfSubmitted, parentReviewed, parentTotal, parentNote
        case aiScores, aiTotal, aiFeedback, photoURLs, paperType, selectedTomorrowGoal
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
        photoURLs: [String] = [],
        paperType: String = "",
        selectedTomorrowGoal: ChineseStudyTomorrowGoalOption? = nil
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
        self.paperType = paperType
        self.selectedTomorrowGoal = selectedTomorrowGoal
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
        paperType = try c.decodeIfPresent(String.self, forKey: .paperType) ?? ""
        selectedTomorrowGoal = try c.decodeIfPresent(ChineseStudyTomorrowGoalOption.self, forKey: .selectedTomorrowGoal)
    }
}

public struct ChineseStudyTodaySessionState: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: StudyDay
    public var submitted: Bool
    public var lessonIds: [String]
    public var lessonLabels: [String]
    public var items: [DictationSessionItem]

    enum CodingKeys: String, CodingKey {
        case sessionId, day, submitted, lessonIds, lessonLabels, items
    }

    public init(
        sessionId: String = UUID().uuidString,
        day: StudyDay,
        submitted: Bool = false,
        lessonIds: [String] = [],
        lessonLabels: [String] = [],
        items: [DictationSessionItem] = []
    ) {
        self.sessionId = sessionId
        self.day = day
        self.submitted = submitted
        self.lessonIds = lessonIds
        self.lessonLabels = lessonLabels
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try c.decode(String.self, forKey: .sessionId)
        day = try c.decode(StudyDay.self, forKey: .day)
        submitted = try c.decodeIfPresent(Bool.self, forKey: .submitted) ?? false
        lessonIds = try c.decodeIfPresent([String].self, forKey: .lessonIds) ?? []
        lessonLabels = try c.decodeIfPresent([String].self, forKey: .lessonLabels) ?? []
        items = try c.decodeIfPresent([DictationSessionItem].self, forKey: .items) ?? []
    }
}

/// Complete offline-first state persisted per `owner_key` inside the shared `XiaoyaDatabase`.
public struct ChineseStudyLocalSnapshot: Codable, Equatable, Sendable {
    public var day: StudyDay
    public var rules: DictationRules
    public var goal: HandwritingGoalConfig
    public var words: [DictationWord]
    public var exerciseReviews: [DictationWord]?
    /// nil means an older server or a different day. An empty array is an explicit rest day.
    public var dictationPrompts: [TodayDictationPrompt]?

    public var plannedWorkout: DictationWorkout? {
        guard let dictationPrompts else { return nil }
        var result = DictationWorkout()
        for prompt in dictationPrompts {
            if let exercise = prompt.exercise {
                result.append(exercise, isReview: prompt.isReview, isPinned: prompt.isPinned)
            } else {
                result.words.append(prompt)
            }
        }
        return result
    }

    public var scheduledWordLessons: [DictationLesson] {
        let eligible = lessons.filter { $0.mode == .wordList && $0.status == .pending }
        guard let dictationPrompts else {
            return eligible.filter { $0.scheduledDay == day }.sorted { ($0.lessonNo, $0.id) < ($1.lessonNo, $1.id) }
        }
        let byID = Dictionary(eligible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return dictationPrompts.compactMap { p in
            // Reviews can reference another lesson, but only a new lesson is assigned today.
            guard p.bucket == .lesson || p.isLessonAssignment == true,
                  let id = p.lessonId, seen.insert(id).inserted else { return nil }
            return byID[id]
        }
    }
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

public typealias ChineseStudyDictationAttemptPayload = DictationAttemptInput

public struct ChineseStudyDictationSessionPayload: Codable, Equatable, Sendable {
    public let sessionId: String
    public let day: StudyDay
    public let lessonIds: [String]
    public let attempts: [ChineseStudyDictationAttemptPayload]
    public let isComeback: Bool?
    public let sourceSessionId: String?
    public let kind: String?
    public let track: String?
    public let photoIds: [String]?
    public let aiGrading: ChineseStudyDictationAIGradeResponse?

    public init(
        sessionId: String,
        day: StudyDay,
        lessonIds: [String],
        attempts: [ChineseStudyDictationAttemptPayload],
        isComeback: Bool? = nil,
        sourceSessionId: String? = nil,
        kind: String? = nil,
        track: String? = nil,
        photoIds: [String]? = nil,
        aiGrading: ChineseStudyDictationAIGradeResponse? = nil
    ) {
        self.sessionId = sessionId
        self.day = day
        self.lessonIds = lessonIds
        self.attempts = attempts
        self.isComeback = isComeback
        self.sourceSessionId = sourceSessionId
        self.kind = kind
        self.track = track
        self.photoIds = photoIds
        self.aiGrading = aiGrading
    }
}

public struct ChineseStudyHandwritingCheckPayload: Codable, Equatable, Sendable {
    public let checkId: String
    public let day: StudyDay
    public let homeworkTypes: [HomeworkTypeTag]
    public let selfScores: HandwritingScores
    public let bestChars: [ChineseStudyBestChar]
    public let kidFixChar: HandwritingFixChar
    public let paperType: String?
    public let selectedTomorrowGoal: ChineseStudyTomorrowGoalOption?

    public init(
        checkId: String,
        day: StudyDay,
        homeworkTypes: [HomeworkTypeTag],
        selfScores: HandwritingScores,
        bestChars: [ChineseStudyBestChar],
        kidFixChar: HandwritingFixChar,
        paperType: String? = nil,
        selectedTomorrowGoal: ChineseStudyTomorrowGoalOption? = nil
    ) {
        self.checkId = checkId
        self.day = day
        self.homeworkTypes = homeworkTypes
        self.selfScores = selfScores
        self.bestChars = bestChars
        self.kidFixChar = kidFixChar
        self.paperType = paperType
        self.selectedTomorrowGoal = selectedTomorrowGoal
    }
}

public enum ChineseStudyDeliveryState: Sendable, Equatable {
    case pending
    case rejected(String)
    case confirmed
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
                        payload = excluded.payload, rejection = NULL
                    """,
                arguments: [ownerKey, item.eventId, item.kind.rawValue, item.payload]
            )
        }
    }

    /// Do not discard invalid submissions, or block the rest of the FIFO behind them.
    public func setRejection(_ reason: String?, eventId: String, ownerKey: String) throws {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE chinese_study_outbox SET rejection = ? WHERE owner_key = ? AND event_id = ?",
                arguments: [reason, ownerKey, eventId]
            )
        }
    }

    public func firstRejected(ownerKey: String) throws -> (eventId: String, reason: String)? {
        try database.writer.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT event_id, rejection FROM chinese_study_outbox
                WHERE owner_key = ? AND rejection IS NOT NULL ORDER BY sequence LIMIT 1
                """, arguments: [ownerKey]) else { return nil }
            return (row["event_id"], row["rejection"])
        }
    }

    public func deliveryState(eventId: String, ownerKey: String) throws -> ChineseStudyDeliveryState {
        try database.writer.read { db in
            guard let row = try Row.fetchOne(db,
                sql: "SELECT rejection FROM chinese_study_outbox WHERE owner_key = ? AND event_id = ?",
                arguments: [ownerKey, eventId]
            ) else { return .confirmed }
            if let message: String = row["rejection"] { return .rejected(message) }
            return .pending
        }
    }

    public func pendingOutbox(ownerKey: String, limit: Int = 50) throws -> [ChineseStudyOutboxItem] {
        try database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT event_id, kind, payload
                    FROM chinese_study_outbox
                    WHERE owner_key = ? AND rejection IS NULL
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
