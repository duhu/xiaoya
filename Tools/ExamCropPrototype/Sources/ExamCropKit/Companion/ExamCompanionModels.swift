import CoreGraphics
import Foundation
import XiaoyaAI

// MARK: - Right-Panel Mode Switcher

public enum ExamStudioRightMode: String, CaseIterable, Identifiable, Sendable {
    case companionTutor = "伴读答疑"
    case cutAndGrade = "作业批改"

    public var id: String { rawValue }
}

// MARK: - Socratic Pedagogy Stage & Turn Models

public enum ExamSocraticStage: String, Codable, Equatable, Sendable {
    case understand
    case hint
    case checkWork
    case celebrate

    public var displayName: String {
        switch self {
        case .understand: return "审题拆条件"
        case .hint: return "启发提示"
        case .checkWork: return "追帧查步骤"
        case .celebrate: return "总结巩固"
        }
    }
}

public enum ExamCompanionTurnRole: String, Codable, Equatable, Sendable {
    case child
    case tutor
}

/// Structured question context handed off from「作业批改」to「伴读答疑」.
/// Gives the guided tutor exact problem text, student work, and private grading notes without spoiling answers.
public struct ExamCompanionQuestionContext: Equatable, Sendable {
    public let sheetId: UUID
    public let sheetTitle: String
    public let questionId: String
    public let displayNumber: String
    public let questionKindName: String
    public let stem: String
    public let options: [String]
    public let passageContent: String?
    public let gradingStatus: ExamGradingStatus?
    public let handwrittenText: String?
    public let teacherSolutionNotes: String?
    public let teacherAnswerSummary: String?
    public let normalizedBox: CGRect?

    public init(
        sheetId: UUID,
        sheetTitle: String,
        questionId: String,
        displayNumber: String,
        questionKindName: String,
        stem: String,
        options: [String] = [],
        passageContent: String? = nil,
        gradingStatus: ExamGradingStatus? = nil,
        handwrittenText: String? = nil,
        teacherSolutionNotes: String? = nil,
        teacherAnswerSummary: String? = nil,
        normalizedBox: CGRect? = nil
    ) {
        self.sheetId = sheetId
        self.sheetTitle = sheetTitle
        self.questionId = questionId
        self.displayNumber = displayNumber
        self.questionKindName = questionKindName
        self.stem = stem
        self.options = options
        self.passageContent = passageContent
        self.gradingStatus = gradingStatus
        self.handwrittenText = handwrittenText
        self.teacherSolutionNotes = teacherSolutionNotes
        self.teacherAnswerSummary = teacherAnswerSummary
        self.normalizedBox = normalizedBox
    }

    public var badgeTitle: String {
        switch gradingStatus {
        case .wrong: return "错题订正"
        case .correct: return "已对巩固"
        case .pending: return "待确认"
        case .unanswered, .none: return "单题引导"
        }
    }
}

/// Pluggable scenario profile decoupling the foundational multimodal LLM client
/// from per-scene assistant/pedagogical behavior across the Xiaoya OS ecosystem.
public enum ExamCompanionScenario: Equatable, Sendable {
    /// Open-ended desk/paper visual Q&A: answer directly, naturally, and honestly without forced Socratic templates.
    case freeDesk
    /// Focused single-question guided tutoring (from an extracted question card or explicit guided-help action).
    case questionTutor(stage: ExamSocraticStage, context: ExamCompanionQuestionContext?)

    public var isGuidedTutor: Bool {
        if case .questionTutor = self { return true }
        return false
    }

    public var turnBadgeLabel: String? {
        switch self {
        case .freeDesk:
            return nil
        case .questionTutor(let stage, let context):
            if context?.gradingStatus == .wrong && stage == .understand {
                return "错题引导"
            }
            return stage.displayName
        }
    }
}

/// Captures a selected region on either the live desk camera or an inspected original sheet.
/// Coordinates are normalized (0...1) in top-left origin space of the upright post-calibration frame.
public struct ExamCompanionVisualAnchor: Identifiable, Sendable {
    public let id: UUID
    public let normalizedRect: CGRect
    public let pointerPoint: CGPoint?
    public let sourceDescription: String
    public let capturedAt: Date
    public let fullImage: CGImage
    public let packaged: ExamCompanionVisualPacket

    public init(
        id: UUID = UUID(),
        normalizedRect: CGRect,
        pointerPoint: CGPoint? = nil,
        sourceDescription: String,
        capturedAt: Date = Date(),
        fullImage: CGImage,
        packaged: ExamCompanionVisualPacket
    ) {
        self.id = id
        self.normalizedRect = Self.clampSelectionRect(normalizedRect)
        self.pointerPoint = pointerPoint
        self.sourceDescription = sourceDescription
        self.capturedAt = capturedAt
        self.fullImage = fullImage
        self.packaged = packaged
    }

    public static func clampSelectionRect(_ rect: CGRect) -> CGRect {
        let minSpan: CGFloat = 0.04
        if rect.minX >= 0 && rect.minY >= 0 && rect.maxX <= 1 && rect.maxY <= 1
            && rect.width >= minSpan && rect.height >= minSpan {
            return rect
        }
        let x1 = max(0, min(1 - minSpan, rect.minX))
        let y1 = max(0, min(1 - minSpan, rect.minY))
        let x2 = max(x1 + minSpan, min(1, rect.maxX))
        let y2 = max(y1 + minSpan, min(1, rect.maxY))
        return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
    }

    /// Computes a clamped normalized bounding box from a freehand lasso stroke (in normalized 0...1 top-left coordinates).
    public static func boundingRect(fromNormalizedLasso points: [CGPoint]) -> CGRect? {
        guard points.count >= 2 else { return nil }
        var minX: CGFloat = 1
        var minY: CGFloat = 1
        var maxX: CGFloat = 0
        var maxY: CGFloat = 0
        for p in points {
            let cx = max(0, min(1, p.x))
            let cy = max(0, min(1, p.y))
            if cx < minX { minX = cx }
            if cy < minY { minY = cy }
            if cx > maxX { maxX = cx }
            if cy > maxY { maxY = cy }
        }
        let raw = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard raw.width >= 0.02 || raw.height >= 0.02 else { return nil }
        // Add subtle 1.5% breathing margin around freehand strokes
        let padded = raw.insetBy(dx: -0.015, dy: -0.015)
        return clampSelectionRect(padded)
    }
}

/// Visual payload sent on demand to the multimodal Companion.
/// Supports three cost-optimized modes:
/// - Focused region dual mode (`!isFullFrameOnly && !isSingleCloseupOnly`): compact full-page red-box context (`<=640px`) + sharp close-up (`<=960px`).
/// - Bound-question single-closeup mode (`isSingleCloseupOnly == true`): single sharp question crop (`<=896px`) when structured stem context is already known (~70% token savings).
/// - Direct full-desk mode (`isFullFrameOnly == true`): single clean full-page image (`<=1024px`) for open-ended desk Q&A.
public struct ExamCompanionVisualPacket: Sendable {
    public let isFullFrameOnly: Bool
    public let isSingleCloseupOnly: Bool
    /// Annotated full-page context JPEG (`<=640px`) OR clean full-desk JPEG (`<=1024px`); empty when `isSingleCloseupOnly == true`.
    public let annotatedContextJPEG: Data
    public let contextSize: CGSize
    /// High-resolution cropped close-up JPEG (`<=960px` or `<=896px`); empty when `isFullFrameOnly == true`.
    public let closeupJPEG: Data
    public let closeupSize: CGSize
    /// Lightweight preview image shown in the chat bubble / anchor header.
    public let closeupPreview: CGImage
    /// Fast 16x16 luma fingerprint of the source frame used to skip redundant re-uploads when live camera desk hasn't moved.
    public let visualFingerprint: [UInt8]

    public init(
        isFullFrameOnly: Bool = false,
        isSingleCloseupOnly: Bool = false,
        annotatedContextJPEG: Data,
        contextSize: CGSize,
        closeupJPEG: Data,
        closeupSize: CGSize,
        closeupPreview: CGImage,
        visualFingerprint: [UInt8] = []
    ) {
        self.isFullFrameOnly = isFullFrameOnly
        self.isSingleCloseupOnly = isSingleCloseupOnly
        self.annotatedContextJPEG = annotatedContextJPEG
        self.contextSize = contextSize
        self.closeupJPEG = closeupJPEG
        self.closeupSize = closeupSize
        self.closeupPreview = closeupPreview
        self.visualFingerprint = visualFingerprint
    }
}

public struct ExamCompanionTurn: Identifiable, Sendable {
    public let id: UUID
    public let role: ExamCompanionTurnRole
    public var text: String
    public let stage: ExamSocraticStage
    public let scenarioBadgeLabel: String?
    public let isGuidedTutor: Bool
    public let createdAt: Date
    public let isFreshHandwritingCheck: Bool
    public let visualPacket: ExamCompanionVisualPacket?
    public var isStreaming: Bool

    public init(
        id: UUID = UUID(),
        role: ExamCompanionTurnRole,
        text: String,
        stage: ExamSocraticStage = .understand,
        scenarioBadgeLabel: String? = nil,
        isGuidedTutor: Bool = false,
        createdAt: Date = Date(),
        isFreshHandwritingCheck: Bool = false,
        visualPacket: ExamCompanionVisualPacket? = nil,
        isStreaming: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.stage = stage
        self.scenarioBadgeLabel = scenarioBadgeLabel
        self.isGuidedTutor = isGuidedTutor
        self.createdAt = createdAt
        self.isFreshHandwritingCheck = isFreshHandwritingCheck
        self.visualPacket = visualPacket
        self.isStreaming = isStreaming
    }
}

public struct ExamCompanionUsage: Equatable, Sendable {
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int
    public let estimatedCostYuan: Double

    public init(promptTokens: Int, completionTokens: Int, totalTokens: Int, estimatedCostYuan: Double = 0) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimatedCostYuan = estimatedCostYuan
    }
}

// MARK: - Companion Model Configuration (Persisted in UserDefaults)

public struct ExamCompanionConfig: Equatable, Sendable {
    /// When launched from paired `XiaoyaLauncher`, prefer family `/admin/models` managed proxy first.
    public var preferPlatformManaged: Bool
    /// Optional backend `/admin/models` profile ID selected for companion tutoring (empty = backend default).
    public var platformProfileId: String
    /// Multimodal VLM model or endpoint ID (e.g. `qwen3-vl-plus`, `doubao-1-5-vision-pro-32k-250115`, or `ep-...`).
    public var visionModelId: String
    /// Optional custom OpenAI-compatible chat completions base URL (defaults to Ark `/api/v3`).
    public var customBaseURL: String
    /// Optional independent API Key (e.g., DashScope `sk-...`). When empty, falls back to the main cut/mark API Key.
    public var customAPIKey: String

    public static let defaultBaseURL = "https://ark.cn-beijing.volces.com/api/v3"
    public static let dashScopeBaseURL = "https://dashscope.aliyuncs.com/compatible-mode/v1"

    private static let preferPlatformKey = "xiaoya.examStudio.companion.preferPlatformManaged.v1"
    private static let platformProfileIdKey = "xiaoya.examStudio.companion.platformProfileId.v1"
    private static let modelIdKey = "xiaoya.examStudio.companion.visionModelId.v1"
    private static let baseURLKey = "xiaoya.examStudio.companion.baseURL.v1"
    private static let apiKeyKey = "xiaoya.examStudio.companion.apiKey.v1"

    public init(
        preferPlatformManaged: Bool = true,
        platformProfileId: String = "",
        visionModelId: String = "",
        customBaseURL: String = "",
        customAPIKey: String = ""
    ) {
        self.preferPlatformManaged = preferPlatformManaged
        self.platformProfileId = platformProfileId
        self.visionModelId = visionModelId
        self.customBaseURL = customBaseURL
        self.customAPIKey = customAPIKey
    }

    public static func load(defaults: UserDefaults = .standard) -> ExamCompanionConfig {
        let preferPlatform: Bool
        if defaults.object(forKey: preferPlatformKey) == nil {
            preferPlatform = true
        } else {
            preferPlatform = defaults.bool(forKey: preferPlatformKey)
        }
        return ExamCompanionConfig(
            preferPlatformManaged: preferPlatform,
            platformProfileId: defaults.string(forKey: platformProfileIdKey) ?? "",
            visionModelId: defaults.string(forKey: modelIdKey) ?? "",
            customBaseURL: defaults.string(forKey: baseURLKey) ?? "",
            customAPIKey: defaults.string(forKey: apiKeyKey) ?? ""
        )
    }

    public func save(defaults: UserDefaults = .standard) {
        defaults.set(preferPlatformManaged, forKey: Self.preferPlatformKey)
        defaults.set(platformProfileId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.platformProfileIdKey)
        defaults.set(visionModelId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.modelIdKey)
        defaults.set(customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.baseURLKey)
        defaults.set(customAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.apiKeyKey)
    }

    public func effectiveAPIKey(fallback: String) -> String {
        let own = customAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        return fallback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var resolvedChatCompletionsURL: URL? {
        let raw = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        if !raw.isEmpty {
            base = raw
        } else if visionModelId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("qwen")
                    || customAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("sk-") {
            base = Self.dashScopeBaseURL
        } else {
            base = Self.defaultBaseURL
        }
        let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed + "/chat/completions")
    }
}
