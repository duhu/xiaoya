import Foundation

// MARK: - Math Study Domain Models & Wire DTOs

public enum MathStudyTrack: String, Codable, CaseIterable, Sendable, Identifiable {
    case foundation
    case g3s1
    case g3s2Preview = "g3s2_preview"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .foundation: return "地基补强 · 百以内加减"
        case .g3s1: return "三上收口 · 混合运算与乘除"
        case .g3s2Preview: return "三下预习 · 新苏教版 2026 春"
        }
    }

    public var shortLabel: String {
        switch self {
        case .foundation: return "地基补强"
        case .g3s1: return "三上收口"
        case .g3s2Preview: return "三下预习"
        }
    }
}

public enum MathPracticeMode: String, Codable, Sendable {
    case todayWarmup = "today_warmup"
    case skillDrill = "skill_drill"
    case monsterHunt = "monster_hunt"
    case doctorCheck = "doctor_check"
    case timedSprint = "timed_sprint"
    case previewLesson = "preview_lesson"
    case paperDrill = "paper_drill"
    case paperReview = "paper_review"

    public var displayTitle: String {
        switch self {
        case .todayWarmup: return "今日过程拆解热身"
        case .skillDrill: return "专项过程拆解"
        case .monsterHunt: return "小怪兽错点围剿"
        case .doctorCheck: return "算式小医生找茬"
        case .timedSprint: return "8 分钟口算达人冲刺"
        case .previewLesson: return "三下预习微课"
        case .paperDrill: return "纸质靶向计算单"
        case .paperReview: return "纸单错题回炉拆解"
        }
    }
}

public enum MathInteractionKind: String, Codable, Sendable {
    case addSubSplit = "add_sub_split"
    case mulDivBox = "mul_div_box"
    case mul2x2BoxVertical = "mul2x2_box_vertical"
    case mixedUnderline = "mixed_underline"
    case verticalGrid = "vertical_grid"
    case doctorFix = "doctor_fix"
    case quickCalc = "quick_calc"
    case barModel = "bar_model"
    case cycleCalendar = "cycle_calendar"
    case rectSquare = "rect_square"
    case fractionVisual = "fraction_visual"
}

// MARK: - Today Snapshot DTOs

public struct MathStudySummary: Codable, Equatable, Sendable {
    public let todaySessionsDone: Int
    public let todayQuestionsDone: Int
    public let todayCorrectCount: Int
    public let todayDurationMs: Int
    public let activeMonstersCount: Int
    public let dueMonstersCount: Int
    public let defeatedMonstersCount: Int
    public let dueMistakesCount: Int
    public let overallMastery: Int
}

public struct MathProgressCardInfo: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let subject: String
    public let points: Int?
    public let goal: Int?
    public let earned: Int
    public let targetMinutes: Int?
    public let minQuestions: Int?
}

public struct MathCardsSummary: Codable, Equatable, Sendable {
    public let oralCheckedToday: Bool
    public let oralCard: MathProgressCardInfo
    public let speedCard: MathProgressCardInfo
    public let fixCard: MathProgressCardInfo
}

public struct MathSkillItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let track: String
    public let trackLabel: String
    public let title: String
    public let subtitle: String
    public let defaultInteraction: String
    public let sortOrder: Int
    public let available: Bool
    public let previewUnit: String
    public let scaffoldLevel: Int
    public let masteryScore: Int
    public let attemptsCount: Int
    public let correctCount: Int
    public let accuracy: Double
    public let cleanStreak: Int
    public let avgElapsedMs: Int
    public let lastPracticedDay: String?

    public var scaffoldBadgeText: String {
        switch scaffoldLevel {
        case 1: return "L1 扶着走"
        case 2: return "L2 半扶走"
        default: return "L3 独立算"
        }
    }
}

public struct MathErrorMonster: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let errorCode: String
    public let monsterName: String
    public let shortLabel: String
    public let description: String
    public let prescription: String
    public let skillId: String
    public let skillTitle: String
    public let patternKey: String
    public let sampleExpression: String
    public let hitCount: Int
    public let streakClean: Int
    public let streakGoal: Int
    public let scaffoldLevel: Int
    public let status: String
    public let dueNow: Bool
    public let nextReviewMs: Int64
    public let lastCleanDay: String?

    public var isActive: Bool { status == "active" }
}

public struct MathAwardedCardNotice: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(cardId)-\(kind ?? "award")-\(reason)" }
    public let cardId: String
    public let subject: String
    public let name: String
    public let kind: String?
    public let quantity: Int?
    public let reason: String
    public let firstLight: Bool?
}

public struct MathRecentSession: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let mode: String
    public let skillId: String?
    public let day: String
    public let totalCount: Int
    public let correctCount: Int
    public let accuracy: Double
    public let durationMs: Int
    public let defeatedMonstersCount: Int
    public let cardsAwarded: [MathAwardedCardNotice]
    public let completedMs: Int64?
}

public struct MathPendingPaperBatch: Codable, Equatable, Identifiable, Sendable {
    public var id: String { sessionId }
    public let sessionId: String
    public let batchCode: String
    public let day: String
    public let totalCount: Int
    public let targetSeconds: Int
    public let reminders: [String]
    public let createdMs: Int64
}

public struct MathStudyTodaySnapshot: Codable, Equatable, Sendable {
    public let day: String
    public let childId: String
    public let summary: MathStudySummary
    public let cards: MathCardsSummary
    public let skills: [MathSkillItem]
    public let monsters: [MathErrorMonster]
    public let recentSessions: [MathRecentSession]
    public let pendingPaperBatches: [MathPendingPaperBatch]?
    public let topWeakPoints: [MathWeakPointSummary]?
    public let pendingWeakPacks: [MathPendingWeakPack]?

    public var activeMonsters: [MathErrorMonster] {
        monsters.filter(\.isActive)
    }

    public var defeatedMonsters: [MathErrorMonster] {
        monsters.filter { !$0.isActive }
    }
}

// MARK: - Interactive Prompt DTOs

public struct MathScaffoldStep: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(label)-\(expr)" }
    public let label: String
    public let expr: String
    public let expected: String
    public let hint: String?
}

public struct MathAddSubStrategy: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let summary: String
    public let steps: [MathScaffoldStep]
}

public struct MathPlaceChunk: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(label)-\(expr)" }
    public let label: String
    public let expr: String
    public let expected: String
    public let isZeroPlaceholder: Bool
}

public struct MathMixedCandidate: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let isCorrect: Bool
    public let feedback: String
}

public struct MathVerticalStep: Codable, Equatable, Identifiable, Sendable {
    public var id: Int { column }
    public let column: Int
    public let label: String
    public let expr: String
    public let digit: String
    public let carryOut: Int
}

public struct MathDoctorStep: Codable, Equatable, Identifiable, Sendable {
    public var id: Int { index }
    public let index: Int
    public let title: String
    public let content: String
    public let isBug: Bool
}

public struct MathCarryInfo: Codable, Equatable, Sendable {
    public let toPlace: Int
    public let value: Int
}

public struct MathBarModelInfo: Codable, Equatable, Sendable {
    public let totalLabel: String
    public let totalUnknown: Bool
    public let partALabel: String
    public let partAUnknown: Bool
    public let partBLabel: String
    public let partBUnknown: Bool
}

public struct MathItemPrompt: Codable, Equatable, Sendable {
    // Common
    public let headline: String?
    public let expression: String?
    public let op: String?
    public let a: Int?
    public let b: Int?
    public let finalExpected: String?
    public let expectedAnswer: String?
    public let tip: String?
    public let skillTitle: String?
    public let story: String?
    public let hint: String?

    // add_sub_split
    public let variant: String?
    public let strategies: [MathAddSubStrategy]?
    public let terms: [String]?
    public let ops: [String]?
    public let friendIndices: [Int]?
    public let friendHint: String?
    public let steps: [MathScaffoldStep]?

    // mul_div_box
    public let chunks: [MathPlaceChunk]?
    public let mergeExpr: String?

    // mul2x2_box_vertical
    public let bTensDigit: Int?
    public let bTensVal: Int?
    public let bOnes: Int?
    public let partOnesExpr: String?
    public let partOnesExpected: String?
    public let partTensExpr: String?
    public let partTensExpected: String?
    public let partTensShifted: String?
    public let finalAddCarries: [MathCarryInfo]?
    public let alignmentTip: String?

    // mixed_underline
    public let ruleHint: String?
    public let candidates: [MathMixedCandidate]?
    public let step1Expr: String?
    public let step1Expected: String?
    public let rewritePrefix: String?
    public let rewriteSuffix: String?
    public let step2Expr: String?

    // vertical_grid
    public let top: Int?
    public let bottom: Int?
    public let answer: Int?
    public let columns: Int?
    public let requireCarryMark: Bool?
    public let carryValue: Int?
    public let carryColumnIndex: Int?
    public let requireBorrowMark: Bool?
    public let verticalSteps: [MathVerticalStep]?

    // doctor_fix
    public let targetErrorCode: String?
    public let doctorSteps: [MathDoctorStep]?
    public let bugIndex: Int?
    public let bugExplanation: String?

    // G3S2 bar_model
    public let bar: MathBarModelInfo?
    public let equationHint: String?

    // G3S2 cycle_calendar
    public let cycleTokens: [String]?
    public let period: Int?
    public let targetIndex: Int?
    public let quotientExpected: String?
    public let remainderExpected: String?
    public let remainderTip: String?
    public let targetPosExpected: String?
    public let targetLabel: String?
    public let year: Int?
    public let month: Int?
    public let monthDaysExpected: String?
    public let monthTip: String?

    // G3S2 rect_square
    public let shape: String?
    public let mode: String?
    public let length: Int?
    public let width: Int?
    public let perimeter: Int?

    // G3S2 fraction_visual
    public let denom: Int?
    public let n1: Int?
    public let n2: Int?

    private enum CodingKeys: String, CodingKey {
        case headline, expression, op, a, b, finalExpected, expectedAnswer, tip, skillTitle, story, hint
        case variant, strategies, terms, ops, friendIndices, friendHint, steps
        case chunks, mergeExpr
        case bTensDigit, bTensVal, bOnes, partOnesExpr, partOnesExpected
        case partTensExpr, partTensExpected, partTensShifted, finalAddCarries, alignmentTip
        case ruleHint, candidates, step1Expr, step1Expected, rewritePrefix, rewriteSuffix, step2Expr
        case top, bottom, answer, columns, requireCarryMark, carryValue, carryColumnIndex, requireBorrowMark
        case targetErrorCode, bugIndex, bugExplanation
        case bar, equationHint
        case cycleTokens, period, targetIndex, quotientExpected, remainderExpected, remainderTip, targetPosExpected, targetLabel
        case year, month, monthDaysExpected, monthTip
        case shape, mode, length, width, perimeter
        case denom, n1, n2
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        headline = try c.decodeIfPresent(String.self, forKey: .headline)
        expression = try c.decodeIfPresent(String.self, forKey: .expression)
        op = try c.decodeIfPresent(String.self, forKey: .op)
        a = try c.decodeIfPresent(Int.self, forKey: .a)
        b = try c.decodeIfPresent(Int.self, forKey: .b)
        finalExpected = try c.decodeIfPresent(String.self, forKey: .finalExpected)
        expectedAnswer = try c.decodeIfPresent(String.self, forKey: .expectedAnswer)
        tip = try c.decodeIfPresent(String.self, forKey: .tip)
        skillTitle = try c.decodeIfPresent(String.self, forKey: .skillTitle)
        story = try c.decodeIfPresent(String.self, forKey: .story)
        hint = try c.decodeIfPresent(String.self, forKey: .hint)

        variant = try c.decodeIfPresent(String.self, forKey: .variant)
        strategies = try c.decodeIfPresent([MathAddSubStrategy].self, forKey: .strategies)
        terms = try c.decodeIfPresent([String].self, forKey: .terms)
        ops = try c.decodeIfPresent([String].self, forKey: .ops)
        friendIndices = try c.decodeIfPresent([Int].self, forKey: .friendIndices)
        friendHint = try c.decodeIfPresent(String.self, forKey: .friendHint)

        // "steps" is polymorphic across add_sub_split/rect_square, vertical_grid, and doctor_fix
        steps = try? c.decodeIfPresent([MathScaffoldStep].self, forKey: .steps)
        verticalSteps = try? c.decodeIfPresent([MathVerticalStep].self, forKey: .steps)
        doctorSteps = try? c.decodeIfPresent([MathDoctorStep].self, forKey: .steps)

        chunks = try c.decodeIfPresent([MathPlaceChunk].self, forKey: .chunks)
        mergeExpr = try c.decodeIfPresent(String.self, forKey: .mergeExpr)

        bTensDigit = try c.decodeIfPresent(Int.self, forKey: .bTensDigit)
        bTensVal = try c.decodeIfPresent(Int.self, forKey: .bTensVal)
        bOnes = try c.decodeIfPresent(Int.self, forKey: .bOnes)
        partOnesExpr = try c.decodeIfPresent(String.self, forKey: .partOnesExpr)
        partOnesExpected = try c.decodeIfPresent(String.self, forKey: .partOnesExpected)
        partTensExpr = try c.decodeIfPresent(String.self, forKey: .partTensExpr)
        partTensExpected = try c.decodeIfPresent(String.self, forKey: .partTensExpected)
        partTensShifted = try c.decodeIfPresent(String.self, forKey: .partTensShifted)
        finalAddCarries = try c.decodeIfPresent([MathCarryInfo].self, forKey: .finalAddCarries)
        alignmentTip = try c.decodeIfPresent(String.self, forKey: .alignmentTip)

        ruleHint = try c.decodeIfPresent(String.self, forKey: .ruleHint)
        candidates = try c.decodeIfPresent([MathMixedCandidate].self, forKey: .candidates)
        step1Expr = try c.decodeIfPresent(String.self, forKey: .step1Expr)
        step1Expected = try c.decodeIfPresent(String.self, forKey: .step1Expected)
        rewritePrefix = try c.decodeIfPresent(String.self, forKey: .rewritePrefix)
        rewriteSuffix = try c.decodeIfPresent(String.self, forKey: .rewriteSuffix)
        step2Expr = try c.decodeIfPresent(String.self, forKey: .step2Expr)

        top = try c.decodeIfPresent(Int.self, forKey: .top)
        bottom = try c.decodeIfPresent(Int.self, forKey: .bottom)
        answer = try c.decodeIfPresent(Int.self, forKey: .answer)
        columns = try c.decodeIfPresent(Int.self, forKey: .columns)
        requireCarryMark = try c.decodeIfPresent(Bool.self, forKey: .requireCarryMark)
        carryValue = try c.decodeIfPresent(Int.self, forKey: .carryValue)
        carryColumnIndex = try c.decodeIfPresent(Int.self, forKey: .carryColumnIndex)
        requireBorrowMark = try c.decodeIfPresent(Bool.self, forKey: .requireBorrowMark)

        targetErrorCode = try c.decodeIfPresent(String.self, forKey: .targetErrorCode)
        bugIndex = try c.decodeIfPresent(Int.self, forKey: .bugIndex)
        bugExplanation = try c.decodeIfPresent(String.self, forKey: .bugExplanation)

        bar = try c.decodeIfPresent(MathBarModelInfo.self, forKey: .bar)
        equationHint = try c.decodeIfPresent(String.self, forKey: .equationHint)

        cycleTokens = try c.decodeIfPresent([String].self, forKey: .cycleTokens)
        period = try c.decodeIfPresent(Int.self, forKey: .period)
        targetIndex = try c.decodeIfPresent(Int.self, forKey: .targetIndex)
        quotientExpected = try c.decodeIfPresent(String.self, forKey: .quotientExpected)
        remainderExpected = try c.decodeIfPresent(String.self, forKey: .remainderExpected)
        remainderTip = try c.decodeIfPresent(String.self, forKey: .remainderTip)
        targetPosExpected = try c.decodeIfPresent(String.self, forKey: .targetPosExpected)
        targetLabel = try c.decodeIfPresent(String.self, forKey: .targetLabel)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        month = try c.decodeIfPresent(Int.self, forKey: .month)
        monthDaysExpected = try c.decodeIfPresent(String.self, forKey: .monthDaysExpected)
        monthTip = try c.decodeIfPresent(String.self, forKey: .monthTip)

        shape = try c.decodeIfPresent(String.self, forKey: .shape)
        mode = try c.decodeIfPresent(String.self, forKey: .mode)
        length = try c.decodeIfPresent(Int.self, forKey: .length)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        perimeter = try c.decodeIfPresent(Int.self, forKey: .perimeter)

        denom = try c.decodeIfPresent(Int.self, forKey: .denom)
        n1 = try c.decodeIfPresent(Int.self, forKey: .n1)
        n2 = try c.decodeIfPresent(Int.self, forKey: .n2)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(headline, forKey: .headline)
        try c.encodeIfPresent(expression, forKey: .expression)
        try c.encodeIfPresent(op, forKey: .op)
        try c.encodeIfPresent(a, forKey: .a)
        try c.encodeIfPresent(b, forKey: .b)
        try c.encodeIfPresent(finalExpected, forKey: .finalExpected)
        try c.encodeIfPresent(expectedAnswer, forKey: .expectedAnswer)
        try c.encodeIfPresent(tip, forKey: .tip)
        try c.encodeIfPresent(skillTitle, forKey: .skillTitle)
        try c.encodeIfPresent(story, forKey: .story)
        try c.encodeIfPresent(hint, forKey: .hint)
        try c.encodeIfPresent(variant, forKey: .variant)
        try c.encodeIfPresent(strategies, forKey: .strategies)
        try c.encodeIfPresent(terms, forKey: .terms)
        try c.encodeIfPresent(ops, forKey: .ops)
        try c.encodeIfPresent(friendIndices, forKey: .friendIndices)
        try c.encodeIfPresent(friendHint, forKey: .friendHint)
        if let steps { try c.encode(steps, forKey: .steps) }
        else if let verticalSteps { try c.encode(verticalSteps, forKey: .steps) }
        else if let doctorSteps { try c.encode(doctorSteps, forKey: .steps) }
        try c.encodeIfPresent(chunks, forKey: .chunks)
        try c.encodeIfPresent(mergeExpr, forKey: .mergeExpr)
        try c.encodeIfPresent(bTensDigit, forKey: .bTensDigit)
        try c.encodeIfPresent(bTensVal, forKey: .bTensVal)
        try c.encodeIfPresent(bOnes, forKey: .bOnes)
        try c.encodeIfPresent(partOnesExpr, forKey: .partOnesExpr)
        try c.encodeIfPresent(partOnesExpected, forKey: .partOnesExpected)
        try c.encodeIfPresent(partTensExpr, forKey: .partTensExpr)
        try c.encodeIfPresent(partTensExpected, forKey: .partTensExpected)
        try c.encodeIfPresent(partTensShifted, forKey: .partTensShifted)
        try c.encodeIfPresent(finalAddCarries, forKey: .finalAddCarries)
        try c.encodeIfPresent(alignmentTip, forKey: .alignmentTip)
        try c.encodeIfPresent(ruleHint, forKey: .ruleHint)
        try c.encodeIfPresent(candidates, forKey: .candidates)
        try c.encodeIfPresent(step1Expr, forKey: .step1Expr)
        try c.encodeIfPresent(step1Expected, forKey: .step1Expected)
        try c.encodeIfPresent(rewritePrefix, forKey: .rewritePrefix)
        try c.encodeIfPresent(rewriteSuffix, forKey: .rewriteSuffix)
        try c.encodeIfPresent(step2Expr, forKey: .step2Expr)
        try c.encodeIfPresent(top, forKey: .top)
        try c.encodeIfPresent(bottom, forKey: .bottom)
        try c.encodeIfPresent(answer, forKey: .answer)
        try c.encodeIfPresent(columns, forKey: .columns)
        try c.encodeIfPresent(requireCarryMark, forKey: .requireCarryMark)
        try c.encodeIfPresent(carryValue, forKey: .carryValue)
        try c.encodeIfPresent(carryColumnIndex, forKey: .carryColumnIndex)
        try c.encodeIfPresent(requireBorrowMark, forKey: .requireBorrowMark)
        try c.encodeIfPresent(targetErrorCode, forKey: .targetErrorCode)
        try c.encodeIfPresent(bugIndex, forKey: .bugIndex)
        try c.encodeIfPresent(bugExplanation, forKey: .bugExplanation)
        try c.encodeIfPresent(bar, forKey: .bar)
        try c.encodeIfPresent(equationHint, forKey: .equationHint)
        try c.encodeIfPresent(cycleTokens, forKey: .cycleTokens)
        try c.encodeIfPresent(period, forKey: .period)
        try c.encodeIfPresent(targetIndex, forKey: .targetIndex)
        try c.encodeIfPresent(quotientExpected, forKey: .quotientExpected)
        try c.encodeIfPresent(remainderExpected, forKey: .remainderExpected)
        try c.encodeIfPresent(remainderTip, forKey: .remainderTip)
        try c.encodeIfPresent(targetPosExpected, forKey: .targetPosExpected)
        try c.encodeIfPresent(targetLabel, forKey: .targetLabel)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(month, forKey: .month)
        try c.encodeIfPresent(monthDaysExpected, forKey: .monthDaysExpected)
        try c.encodeIfPresent(monthTip, forKey: .monthTip)
        try c.encodeIfPresent(shape, forKey: .shape)
        try c.encodeIfPresent(mode, forKey: .mode)
        try c.encodeIfPresent(length, forKey: .length)
        try c.encodeIfPresent(width, forKey: .width)
        try c.encodeIfPresent(perimeter, forKey: .perimeter)
        try c.encodeIfPresent(denom, forKey: .denom)
        try c.encodeIfPresent(n1, forKey: .n1)
        try c.encodeIfPresent(n2, forKey: .n2)
    }
}

public struct MathCalcItemPayload: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let index: Int
    public let skillId: String
    public let skillTitle: String
    public let interactionKind: String
    public let scaffoldLevel: Int
    public let sourceMonsterId: String?
    public let expression: String
    public let prompt: MathItemPrompt
    public let layoutStyle: String?
    public let answerKey: String?

    public var resolvedKind: MathInteractionKind {
        MathInteractionKind(rawValue: interactionKind) ?? .quickCalc
    }

    public var resolvedLayoutStyle: String {
        layoutStyle ?? "oral"
    }
}

public struct MathCalcSessionPayload: Codable, Equatable, Sendable {
    public let sessionId: String
    public let mode: String
    public let skillId: String?
    public let scaffoldLevel: Int
    public let targetSeconds: Int
    public let day: String
    public let totalCount: Int
    public let deliveryKind: String?
    public let batchCode: String?
    public let reminders: [String]?
    public let items: [MathCalcItemPayload]

    public var resolvedMode: MathPracticeMode {
        MathPracticeMode(rawValue: mode) ?? .todayWarmup
    }

    public var isPaperDrill: Bool {
        deliveryKind == "paper" || resolvedMode == .paperDrill
    }
}

// MARK: - Request & Report DTOs

public struct MathCreateSessionRequest: Encodable, Sendable {
    public let mode: String
    public let skillId: String?
    public let count: Int?
    public let scaffoldLevel: Int?
    public let monsterId: String?
    public let preset: String?
    public let sourceSessionId: String?
    public let day: String?

    public init(
        mode: MathPracticeMode,
        skillId: String? = nil,
        count: Int? = nil,
        scaffoldLevel: Int? = nil,
        monsterId: String? = nil,
        preset: String? = nil,
        sourceSessionId: String? = nil,
        day: String? = nil
    ) {
        self.mode = mode.rawValue
        self.skillId = skillId
        self.count = count
        self.scaffoldLevel = scaffoldLevel
        self.monsterId = monsterId
        self.preset = preset
        self.sourceSessionId = sourceSessionId
        self.day = day
    }
}

public struct MathSubmitItemResult: Encodable, Equatable, Sendable {
    public let itemId: String
    public let childAnswer: String
    public let elapsedMs: Int
    public let usedHint: Bool
    public let stepErrorsCount: Int
    public let stepErrorCode: String?

    public init(
        itemId: String,
        childAnswer: String,
        elapsedMs: Int,
        usedHint: Bool = false,
        stepErrorsCount: Int = 0,
        stepErrorCode: String? = nil
    ) {
        self.itemId = itemId
        self.childAnswer = childAnswer
        self.elapsedMs = max(0, elapsedMs)
        self.usedHint = usedHint
        self.stepErrorsCount = max(0, stepErrorsCount)
        self.stepErrorCode = stepErrorCode
    }
}

public struct MathSubmitSessionRequest: Encodable, Sendable {
    public let results: [MathSubmitItemResult]
    public let durationMs: Int

    public init(results: [MathSubmitItemResult], durationMs: Int) {
        self.results = results
        self.durationMs = max(0, durationMs)
    }
}

public struct MathItemDiagnostic: Codable, Equatable, Identifiable, Sendable {
    public var id: String { itemId }
    public let itemId: String
    public let index: Int
    public let skillId: String
    public let expression: String
    public let expectedAnswer: String
    public let childAnswer: String
    public let isCorrect: Bool
    public let usedHint: Bool
    public let stepErrorsCount: Int
    public let errorCode: String?
    public let monsterName: String?
    public let explanation: String?
    public let prescription: String?
    public let elapsedMs: Int
}

public struct MathPaperPhotoGradeRequest: Encodable, Sendable {
    public let images: [String]

    public init(images: [String]) {
        self.images = images
    }
}

public struct MathPaperRecognizedItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { itemId }
    public let itemId: String
    public let index: Int
    public let skillId: String
    public let expression: String
    public let expectedAnswer: String
    public let recognizedAnswer: String
    public let isCorrect: Bool
    public let needsReview: Bool
    public let scratchNote: String
    public let errorCode: String?
    public let monsterName: String?
    public let explanation: String?
}

public struct MathPaperPhotoGradeResponse: Codable, Equatable, Sendable {
    public let sessionId: String
    public let batchCode: String
    public let pageCount: Int
    public let durationMs: Int
    public let overallComment: String
    public let photoIds: [String]
    public let items: [MathPaperRecognizedItem]
}

public struct MathSessionSubmitResponse: Codable, Equatable, Sendable {
    public let sessionId: String
    public let mode: String
    public let day: String
    public let totalCount: Int
    public let correctCount: Int
    public let accuracy: Double
    public let durationMs: Int
    public let targetSeconds: Int
    public let items: [MathItemDiagnostic]
    public let capturedMonsters: [MathErrorMonster]
    public let defeatedMonsters: [MathErrorMonster]
    public let cardsAwarded: [MathAwardedCardNotice]
    public let completedHomeworkTitles: [String]?
    public let deliveryKind: String?
    public let batchCode: String?
    public let today: MathStudyTodaySnapshot
}

// MARK: - Phase 3 Mistake Battle, Weak-Point Clustering & Verified Variant DTOs

public struct MathNotebookItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let revision: Int
    public let topic: String
    public let source: String
    public let pageNo: Int?
    public let questionNo: String?
    public let question: String
    public let myAnswer: String?
    public let answer: String
    public let solution: String?
    public let reasons: [String]?
    public let tags: [String]?
    public let mastery: Int
    public let nextReviewAt: Int64?
    public let reviewCount: Int?
    public let correctCount: Int?
    public let wrongCount: Int?
    public let figureAssetPaths: [String]?
    public let solutionFigureAssetPaths: [String]?
    public let answerShotAssetPath: String?
    public let knowledgePointId: String?
    public let knowledgePointName: String?
    public let mappedSkillId: String?
    public let pitfallNote: String?
    public let lastStageDay: String?
    public let suggestedPitfallTips: [String]?

    public var isDueNow: Bool {
        guard mastery < 3 else { return false }
        guard let next = nextReviewAt, next > 0 else { return true }
        return next <= Int64(Date().timeIntervalSince1970 * 1000)
    }

    public var statusLabel: String {
        if mastery >= 3 { return "已掌握" }
        if mastery == 2 { return "Lv.2 待终检" }
        if mastery == 1 { return "Lv.1 巩固中" }
        return "Lv.0 待消灭"
    }

    public var displayKnowledgePoint: String {
        if let kp = knowledgePointName, !kp.isEmpty { return kp }
        return topic.isEmpty ? "数学错题" : topic
    }
}

public struct MathMistakeReviewOutcome: Codable, Equatable, Sendable {
    public let mistakeId: String
    public let previousMastery: Int
    public let newMastery: Int
    public let nextReviewAt: Int64?
    public let stageMessage: String
    public let cardAwarded: Bool
}

public struct MathDeviceNotebookResponse: Codable, Equatable, Sendable {
    public let childId: String
    public let mistakes: [MathNotebookItem]
    public let reviewOutcome: MathMistakeReviewOutcome?
}

public struct MathVerifiedVariantResponse: Codable, Equatable, Sendable {
    public let mistakeId: String
    public let stem: String
    public let expression: String
    public let expectedAnswer: String
    public let verifyExpr: String
    public let solution: String
    public let trapReminder: String
    public let source: String
    public let verifiedByPython: Bool
}

public struct MathMistakeReviewRequest: Encodable, Sendable {
    public let revision: Int
    public let result: String
    public let staged: Bool?
    public let variantPassed: Bool?
    public let originalSolved: Bool?
    public let pitfallNote: String?

    public init(
        revision: Int,
        result: String,
        staged: Bool? = nil,
        variantPassed: Bool? = nil,
        originalSolved: Bool? = nil,
        pitfallNote: String? = nil
    ) {
        self.revision = revision
        self.result = result
        self.staged = staged
        self.variantPassed = variantPassed
        self.originalSolved = originalSolved
        self.pitfallNote = pitfallNote
    }
}

// MARK: - Weak-Point Clustering & 3-Stage Targeted Mastery Pack DTOs

public struct MathPendingWeakPack: Codable, Equatable, Identifiable, Sendable {
    public var id: String { packId }
    public let packId: String
    public let dimension: String
    public let targetKey: String
    public let targetName: String
    public let routeKind: String?
    public let mappedSkillId: String?
    public let day: String
    public let totalCount: Int
    public let createdMs: Int64
}

public struct MathWeakPointSample: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let question: String
    public let mastery: Int
    public let source: String
    public let hasFigure: Bool
    public let myAnswer: String?
    public let reasons: [String]?
    public let figureAssetPaths: [String]?
    public let pageNo: Int?
    public let questionNo: String?
}

public struct MathWeakPointSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let gradeStage: String?
    public let totalWrongCount: Int
    public let mistakeCount: Int
    public let activeMistakeCount: Int
    public let dueMistakeCount: Int
    public let calcWrongCount: Int
    public let lastWrongAt: Int64
    public let mappedSkillId: String?
    public let availableBankCount: Int
    public let recommendedRoute: String
    public let savedPitfallNote: String?
    public let suggestedTips: [String]?
    public let sampleMistakes: [MathWeakPointSample]?

    public var supportsPaperCalcDrill: Bool {
        guard let sid = mappedSkillId else { return false }
        return !sid.isEmpty
    }
}

public struct MathErrorWeakPoint: Codable, Equatable, Identifiable, Sendable {
    public var id: String { errorCode }
    public let errorCode: String
    public let name: String
    public let shortLabel: String
    public let prescription: String
    public let totalWrongCount: Int
    public let activeMonsterId: String?
    public let mappedSkillId: String?
    public let streakClean: Int
    public let streakGoal: Int
    public let sampleExpression: String?
    public let isActive: Bool
}

public struct MathWeakPointsResponse: Codable, Equatable, Sendable {
    public let childId: String
    public let knowledgeWeakPoints: [MathWeakPointSummary]
    public let errorWeakPoints: [MathErrorWeakPoint]
    public let totalWeakPointsCount: Int
}

public struct MathCreateWeakPackRequest: Encodable, Sendable {
    public let dimension: String
    public let targetKey: String
    public let delivery: String
    public let count: Int?

    public init(dimension: String = "kp", targetKey: String, delivery: String = "screen", count: Int? = nil) {
        self.dimension = dimension
        self.targetKey = targetKey
        self.delivery = delivery
        self.count = count
    }
}

public struct MathWeakPackItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let index: Int
    public let stage: String
    public let stageLabel: String
    public let sourceMistakeId: String?
    public let sourceMistakeRevision: Int?
    public let sourceQuestionId: String?
    public let sourceLabel: String
    public let stem: String
    public let options: [String]?
    public let figureAssetPaths: [String]?
    public let solutionFigureAssetPaths: [String]?
    public let answerShotAssetPath: String?
    public let previousWrongAnswer: String?
    public let expectedAnswer: String
    public let checkable: Bool
    public let checkableAnswer: String?
    public let solution: String
    public let trapReminder: String
    public let originMastery: Int?
    public let verifySource: String?
}

public struct MathWeakPackResponse: Codable, Equatable, Sendable {
    public let delivery: String
    public let dimension: String?
    public let targetKey: String
    public let targetName: String
    public let routeKind: String?
    public let mappedSkillId: String?
    public let packId: String?
    public let savedPitfallNote: String?
    public let suggestedTips: [String]?
    public let day: String?
    public let totalCount: Int?
    public let items: [MathWeakPackItem]?
    public let paperSession: MathCalcSessionPayload?
}

public struct MathWeakPackSubmitItem: Encodable, Equatable, Sendable {
    public let itemId: String
    public let childAnswer: String
    public let selfPassed: Bool

    public init(itemId: String, childAnswer: String, selfPassed: Bool) {
        self.itemId = itemId
        self.childAnswer = childAnswer
        self.selfPassed = selfPassed
    }
}

public struct MathWeakPackSubmitRequest: Encodable, Sendable {
    public let results: [MathWeakPackSubmitItem]
    public let pitfallNote: String?

    public init(results: [MathWeakPackSubmitItem], pitfallNote: String? = nil) {
        self.results = results
        self.pitfallNote = pitfallNote
    }
}

public struct MathWeakPackGradedItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { itemId }
    public let itemId: String
    public let index: Int
    public let stage: String
    public let stageLabel: String
    public let sourceLabel: String
    public let stem: String
    public let childAnswer: String
    public let expectedAnswer: String
    public let isPassed: Bool
    public let sourceMistakeId: String?
    public let sourceQuestionId: String?
}

public struct MathWeakPackAdvancedMistake: Codable, Equatable, Identifiable, Sendable {
    public var id: String { mistakeId }
    public let mistakeId: String
    public let previousMastery: Int
    public let newMastery: Int
    public let message: String
}

public struct MathWeakPackSubmitResponse: Codable, Equatable, Sendable {
    public let packId: String
    public let targetKey: String
    public let targetName: String
    public let mappedSkillId: String?
    public let passedCount: Int
    public let totalCount: Int
    public let accuracy: Double
    public let items: [MathWeakPackGradedItem]
    public let advancedMistakes: [MathWeakPackAdvancedMistake]
    public let cardsAwarded: [MathAwardedCardNotice]
    public let completedHomeworkTitles: [String]?
    public let weakPoints: MathWeakPointsResponse
    public let today: MathStudyTodaySnapshot
}

// MARK: - Pure Helpers

public enum MathScaffoldHelpers {
    /// Normalizes a typed numeric string (trims whitespace, converts fullwidth digits).
    public static func sanitizeDigits(_ raw: String) -> String {
        var out = ""
        for ch in raw {
            if let scalar = ch.unicodeScalars.first {
                let v = scalar.value
                if v >= 0x30 && v <= 0x39 {
                    out.append(ch)
                } else if v >= 0xFF10 && v <= 0xFF19, let ascii = UnicodeScalar(v - 0xFF10 + 0x30) {
                    out.append(Character(ascii))
                }
            }
        }
        return out
    }

    public static func answersMatch(_ typed: String, expected: String) -> Bool {
        let a = sanitizeDigits(typed)
        let b = sanitizeDigits(expected)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if let ai = Int(a), let bi = Int(b) {
            return ai == bi
        }
        return a == b
    }

    public static func formatClock(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let m = clamped / 60
        let s = clamped % 60
        return String(format: "%02d:%02d", m, s)
    }

    public static func qualifiesForSpeedCard(
        mode: MathPracticeMode,
        totalCount: Int,
        correctCount: Int,
        durationMs: Int,
        usedAnyHint: Bool
    ) -> Bool {
        mode == .timedSprint
            && totalCount >= 20
            && correctCount == totalCount
            && !usedAnyHint
            && durationMs > 0
            && durationMs <= 480_000
    }
}
