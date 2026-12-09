import Foundation

// MARK: - Unified Capabilities & Message Primitives

/// Platform-wide AI capability categories aligned with `/admin/models`.
public enum XiaoyaAICapability: String, Codable, CaseIterable, Equatable, Sendable {
    case vision
    case llm
    case ocr
    case speechASR
    case tts
}

public enum XiaoyaAIRole: String, Codable, Equatable, Sendable {
    case system
    case user
    case assistant
}

public enum XiaoyaAIContentPart: Equatable, Sendable {
    case text(String)
    case imageJPEG(Data, detail: String? = nil)
    case imageURL(String, detail: String? = nil)
}

public struct XiaoyaAIMessage: Equatable, Sendable {
    public let role: XiaoyaAIRole
    public let parts: [XiaoyaAIContentPart]

    public init(role: XiaoyaAIRole, parts: [XiaoyaAIContentPart]) {
        self.role = role
        self.parts = parts
    }

    public init(role: XiaoyaAIRole, text: String) {
        self.role = role
        self.parts = [.text(text)]
    }
}

public struct XiaoyaAIUsage: Equatable, Sendable {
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

public enum XiaoyaAIStreamEvent: Equatable, Sendable {
    case delta(String)
    case usage(XiaoyaAIUsage)
    case finished
}

public enum XiaoyaAIRouteOrigin: String, Equatable, Sendable {
    case platformManaged
    case directOpenAI
    case fallbackDirectOpenAI
}

public enum XiaoyaAIChatError: LocalizedError, Equatable, Sendable {
    case missingEndpoint
    case missingCredential
    case missingModelId
    case platformEndpointNotDeployed
    case deviceAuthRequired(String)
    case httpStatus(Int, String)
    case networkFailure(String)

    public var errorDescription: String? {
        switch self {
        case .missingEndpoint:
            return "未配置可用的对话服务地址，请检查家庭后台连接或本地模型设置。"
        case .missingCredential:
            return "尚未配置模型服务 API Key，或家庭设备尚未登录配对。"
        case .missingModelId:
            return "请先填写要使用的视觉/对话模型 ID（或切换至家庭后台托管模式）。"
        case .platformEndpointNotDeployed:
            return "家庭后台暂未开启统一对话代理接口（/api/v1/device/models/chat/completions）。"
        case .deviceAuthRequired(let detail):
            return detail.isEmpty ? "家庭设备登录状态已失效，请重新登录小芽家庭账号。" : detail
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "模型服务返回异常状态码（HTTP \(code)）。" : "模型服务返回错误（HTTP \(code)）：\(detail)"
        case .networkFailure(let detail):
            return "网络连接异常：\(detail)"
        }
    }
}

// MARK: - OS-Level Scenario Profile & Shared Guardrails

/// Every desktop OS scene (free desk Q&A, single-question tutor, hanzi helper, reading companion,
/// parent paper review, etc.) implements a lightweight `XiaoyaAIPromptProfile` instead of hardcoding
/// transport or vendor details.
public protocol XiaoyaAIPromptProfile: Sendable {
    var scenarioId: String { get }
    var capability: XiaoyaAICapability { get }
    var maxTokens: Int { get }
    var temperature: Double { get }
    func buildSystemPrompt() -> String
}

/// Composable OS-wide guardrails reused across XiaoyaLauncher and helper tools.
public enum XiaoyaAIFoundationGuardrails {
    public static let visionAntiHallucinationAndFormatting = """
    【通用基础规范】
    1. 【严格防编造】你只能依据当前对话中真实附带的桌面/试卷图片与文字上下文作答；若未附带任何图片而用户询问画面内容，请如实友好提示打开摄像头或导入试卷，严禁凭空编造题目或虚构画面内容。
    2. 【图像约定】当消息附带 2 张图时，图 1 是带红框标注的整页上下文，图 2 是红框区域的高清局部特写；当附带 1 张整页图时，直接观察完整桌面/试卷画面。
    3. 【自然可读排版】严禁输出任何原始 LaTeX 代码（禁止出现 $、\\frac、\\times、\\div 等符号），统一使用自然中文数学符号（×、÷、=、○、（））。
    """

    public static let textOnlyChildSafeFormatting = """
    【通用基础规范】
    1. 【实事求是】依据用户给出的真实上下文作答，不虚构未提供的事实或题目内容。
    2. 【自然可读排版】面向中小学生与家长使用清晰、友善的中文表达，严禁输出原始 LaTeX 代码（统一使用自然数学符号 ×、÷、=、○、（））。
    """
}

// MARK: - Request & Transport Protocol

public struct XiaoyaAIChatRequest: Equatable, Sendable {
    public let capability: XiaoyaAICapability
    public let scenarioId: String
    public let messages: [XiaoyaAIMessage]
    /// Optional explicit model ID. When `nil` or empty under `platformManaged`, the platform routes via `/admin/models` default.
    public let modelId: String?
    public let temperature: Double
    public let maxTokens: Int
    public let metadata: [String: String]

    public init(
        capability: XiaoyaAICapability,
        scenarioId: String,
        messages: [XiaoyaAIMessage],
        modelId: String? = nil,
        temperature: Double = 0.4,
        maxTokens: Int = 640,
        metadata: [String: String] = [:]
    ) {
        self.capability = capability
        self.scenarioId = scenarioId
        self.messages = messages
        self.modelId = modelId
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.metadata = metadata
    }
}

public protocol XiaoyaAIChatTransport: Sendable {
    func streamChat(_ request: XiaoyaAIChatRequest) -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error>
}

// MARK: - Endpoint Configuration & Secure Helper Environment Handoff

public enum XiaoyaAIEndpointConfig: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// Authenticated XiaoyaPlatform device proxy (`POST /api/v1/device/models/chat/completions`),
    /// backed by family `/admin/models` routing with zero client-side vendor API keys.
    case platformManaged(
        chatCompletionsURL: URL,
        authorization: String,
        modelsRegistryURL: URL? = nil
    )

    /// Direct OpenAI-compatible vendor endpoint (e.g. DashScope / Volcengine Ark / local Ollama).
    case directOpenAI(
        chatCompletionsURL: URL,
        apiKey: String,
        modelId: String
    )

    public var isPlatformManaged: Bool {
        if case .platformManaged = self { return true }
        return false
    }

    /// Always redacts credentials so accidental logging never leaks device tokens or API keys.
    public var description: String {
        switch self {
        case .platformManaged(let url, _, let modelsURL):
            return "platformManaged(url: \(url.absoluteString), auth: <redacted>, modelsURL: \(modelsURL?.absoluteString ?? "nil"))"
        case .directOpenAI(let url, _, let modelId):
            return "directOpenAI(url: \(url.absoluteString), apiKey: <redacted>, modelId: \(modelId))"
        }
    }

    public var debugDescription: String { description }
}

/// Standard environment variable names used by `XiaoyaLauncher` to securely hand off
/// authenticated platform AI proxy credentials to sandboxed helpers (never argv, never persisted).
public enum XiaoyaAIHelperEnvironment {
    public static let chatURLKey = "XIAOYA_PLATFORM_CHAT_URL"
    public static let chatAuthKey = "XIAOYA_PLATFORM_CHAT_AUTH"
    public static let modelsURLKey = "XIAOYA_PLATFORM_MODELS_URL"
    public static let asrURLKey = "XIAOYA_PLATFORM_ASR_URL"
    public static let ttsURLKey = "XIAOYA_PLATFORM_TTS_URL"
    public static let questionBankBaseURLKey = "XIAOYA_PLATFORM_QB_BASE_URL"

    public static func makeEnvironment(
        chatURL: URL,
        authorization: String,
        modelsURL: URL? = nil,
        asrURL: URL? = nil,
        ttsURL: URL? = nil,
        questionBankBaseURL: URL? = nil
    ) -> [String: String] {
        var env: [String: String] = [
            chatURLKey: chatURL.absoluteString,
            chatAuthKey: authorization,
        ]
        if let modelsURL {
            env[modelsURLKey] = modelsURL.absoluteString
        }
        if let asrURL {
            env[asrURLKey] = asrURL.absoluteString
        }
        if let ttsURL {
            env[ttsURLKey] = ttsURL.absoluteString
        }
        if let questionBankBaseURL {
            env[questionBankBaseURLKey] = questionBankBaseURL.absoluteString
        }
        return env
    }

    public static func isValidHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    public static func loadPlatformConfig(
        from env: [String: String] = ProcessInfo.processInfo.environment
    ) -> XiaoyaAIEndpointConfig? {
        guard let rawURL = env[chatURLKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty,
              let url = URL(string: rawURL),
              isValidHTTPURL(url),
              let auth = env[chatAuthKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !auth.isEmpty else {
            return nil
        }
        let modelsURL = env[modelsURLKey]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { raw -> URL? in
                guard !raw.isEmpty, let parsed = URL(string: raw), isValidHTTPURL(parsed) else { return nil }
                return parsed
            }
        return .platformManaged(
            chatCompletionsURL: url,
            authorization: auth,
            modelsRegistryURL: modelsURL
        )
    }

    public static func loadPlatformSpeechConfig(
        from env: [String: String] = ProcessInfo.processInfo.environment
    ) -> XiaoyaAISpeechEndpointConfig? {
        guard let rawASR = env[asrURLKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let rawTTS = env[ttsURLKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawASR.isEmpty, !rawTTS.isEmpty,
              let asrURL = URL(string: rawASR), isValidHTTPURL(asrURL),
              let ttsURL = URL(string: rawTTS), isValidHTTPURL(ttsURL),
              let auth = env[chatAuthKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !auth.isEmpty else {
            return nil
        }
        return XiaoyaAISpeechEndpointConfig(
            transcriptionsURL: asrURL,
            ttsURL: ttsURL,
            authorization: auth
        )
    }

    /// Loads authenticated `/api/v1/device/question-bank` base URL & device Bearer token for helper tools.
    /// Reads `XIAOYA_PLATFORM_QB_BASE_URL` when explicitly provided, or safely derives it from
    /// `XIAOYA_PLATFORM_MODELS_URL` / `XIAOYA_PLATFORM_CHAT_URL` on the same family server origin.
    public static func loadPlatformQuestionBankConfig(
        from env: [String: String] = ProcessInfo.processInfo.environment
    ) -> (baseURL: URL, authorization: String)? {
        guard let auth = env[chatAuthKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !auth.isEmpty else {
            return nil
        }
        if let rawQB = env[questionBankBaseURLKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawQB.isEmpty,
           let qbURL = URL(string: rawQB),
           isValidHTTPURL(qbURL) {
            return (qbURL, auth)
        }
        for key in [modelsURLKey, chatURLKey] {
            if let raw = env[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let parsed = URL(string: raw),
               isValidHTTPURL(parsed),
               var comps = URLComponents(url: parsed, resolvingAgainstBaseURL: false) {
                comps.path = "/api/v1/device/question-bank"
                comps.query = nil
                comps.fragment = nil
                if let derived = comps.url, isValidHTTPURL(derived) {
                    return (derived, auth)
                }
            }
        }
        return nil
    }
}
