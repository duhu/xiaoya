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
    4. 【严禁暴露思考过程】只输出给孩子或家长看的最终中文回复，严禁在正文中输出「思考过程：」「Thinking Process:」、<think> 标签、英文自我推理或内心草稿。
    """

    public static let textOnlyChildSafeFormatting = """
    【通用基础规范】
    1. 【实事求是】依据用户给出的真实上下文作答，不虚构未提供的事实或题目内容。
    2. 【自然可读排版】面向中小学生与家长使用清晰、友善的中文表达，严禁输出原始 LaTeX 代码（统一使用自然数学符号 ×、÷、=、○、（））。
    3. 【严禁暴露思考过程】只输出最终中文回复，严禁输出「思考过程：」「Thinking Process:」、<think> 标签或英文自我推理草稿。
    """
}

// MARK: - Streaming & Static Reasoning Leak Sanitizer (OS-Wide Defense in Depth)

/// Strips leaked chain-of-thought traces (`<think>...</think>`, `思考过程：\n...`, `Thinking Process:\n...`)
/// that some reasoning/multimodal models occasionally spill into `delta.content`.
/// Safe for real-time token streaming (zero delay for normal replies; suppresses leaked CoT before UI/TTS).
public struct XiaoyaAIReasoningStreamFilter: Sendable {
    private enum Mode: Sendable {
        case probingStart
        case passThrough
        case insideThinkTag
        case insidePlainThinking
    }

    private var mode: Mode = .probingStart
    private var buffer: String = ""
    private var plainLineBuffer: String = ""
    private var skippedPlainReasoningLines: Int = 0
    private var sawChinesePlainReasoning: Bool = false
    private var detectedLeak: Bool = false

    public init() {}

    /// True while currently suppressing a `<think>` block or leaked plain-text reasoning header.
    public var isSuppressingReasoning: Bool {
        mode == .insideThinkTag || mode == .insidePlainThinking
    }

    /// True if any leaked reasoning block/header was detected during this stream.
    public var didStripReasoning: Bool {
        detectedLeak
    }

    public mutating func push(_ chunk: String) -> String {
        guard !chunk.isEmpty else { return "" }
        switch mode {
        case .probingStart:
            buffer += chunk
            return processProbe()
        case .passThrough:
            buffer += chunk
            return processPassThrough()
        case .insideThinkTag:
            buffer += chunk
            return processThinkTag()
        case .insidePlainThinking:
            plainLineBuffer += chunk
            return processPlainThinking(isEOF: false)
        }
    }

    public mutating func flush() -> String {
        switch mode {
        case .probingStart:
            let rem = buffer
            buffer = ""
            if Self.matchesPlainThinkingHeader(rem) != nil
                || Self.startsWithThinkOpen(rem)
                || Self.isBareThinkingHeaderOnly(rem) {
                detectedLeak = true
                return ""
            }
            return rem
        case .passThrough:
            let rem = buffer
            buffer = ""
            return rem
        case .insideThinkTag:
            buffer = ""
            return ""
        case .insidePlainThinking:
            let out = processPlainThinking(isEOF: true)
            plainLineBuffer = ""
            return out
        }
    }

    /// One-shot cleanup for completed or persisted assistant text.
    public static func sanitize(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        var filter = XiaoyaAIReasoningStreamFilter()
        var out = filter.push(raw)
        out += filter.flush()
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Internal State Machine

    private mutating func processProbe() -> String {
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ""
        }

        let openRange = buffer.range(of: "<think>", options: .caseInsensitive)
        let closeRange = buffer.range(of: "</think>", options: .caseInsensitive)

        // 1a. Bare `</think>` (prefilled `<think>` where completion begins with reasoning and closes without opening tag)
        if let closeRange, openRange == nil || closeRange.lowerBound < openRange!.lowerBound {
            var rest = String(buffer[closeRange.upperBound...])
            while rest.first == "\n" || rest.first == "\r" {
                rest.removeFirst()
            }
            buffer = rest
            detectedLeak = true
            mode = .passThrough
            return processPassThrough()
        }

        // 1b. Check `<think>` tag at start
        if let range = openRange {
            let prefix = String(buffer[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            buffer = String(buffer[range.upperBound...])
            detectedLeak = true
            mode = .insideThinkTag
            return prefix + processThinkTag()
        }

        // 2. Check plain-text thinking header at start (e.g. "思考过程：\n", "思考过程：先看...", "Thinking Process:\n")
        if let afterHeader = Self.matchesPlainThinkingHeader(buffer) {
            detectedLeak = true
            buffer = ""
            plainLineBuffer = afterHeader
            mode = .insidePlainThinking
            return processPlainThinking(isEOF: false)
        }

        // 3. Could the current buffer still become a thinking prefix as more tokens arrive?
        if Self.couldStillBeThinkingPrefix(trimmed) && buffer.count < 36 {
            return ""
        }

        // Definitely normal user-facing text -> switch to zero-latency passThrough!
        mode = .passThrough
        return processPassThrough()
    }

    private mutating func processPassThrough() -> String {
        var out = ""
        while true {
            let openRange = buffer.range(of: "<think>", options: .caseInsensitive)
            let closeRange = buffer.range(of: "</think>", options: .caseInsensitive)

            // Handle bare `</think>` appearing in passThrough (e.g. long prefilled thinking before `</think>`)
            if let closeRange, openRange == nil || closeRange.lowerBound < openRange!.lowerBound {
                var rest = String(buffer[closeRange.upperBound...])
                while rest.first == "\n" || rest.first == "\r" {
                    rest.removeFirst()
                }
                buffer = rest
                detectedLeak = true
                continue
            }

            if let openRange {
                out += String(buffer[..<openRange.lowerBound])
                buffer = String(buffer[openRange.upperBound...])
                detectedLeak = true
                mode = .insideThinkTag
                out += processThinkTag()
                return out
            }
            // Hold trailing partial `<think>` or `</think>` characters across chunk boundaries
            let holdLen = Self.trailingPartialThinkTagLength(buffer)
            if holdLen > 0 {
                let splitIdx = buffer.index(buffer.endIndex, offsetBy: -holdLen)
                out += String(buffer[..<splitIdx])
                buffer = String(buffer[splitIdx...])
            } else {
                out += buffer
                buffer = ""
            }
            return out
        }
    }

    private mutating func processThinkTag() -> String {
        guard let closeRange = buffer.range(of: "</think>", options: .caseInsensitive) else {
            // Keep only last 8 chars in case `</think>` splits across chunks
            if buffer.count > 8 {
                buffer = String(buffer.suffix(8))
            }
            return ""
        }
        var rest = String(buffer[closeRange.upperBound...])
        while rest.first == "\n" || rest.first == "\r" {
            rest.removeFirst()
        }
        buffer = rest
        mode = .passThrough
        return processPassThrough()
    }

    private mutating func processPlainThinking(isEOF: Bool) -> String {
        var out = ""
        while true {
            guard let nlIdx = plainLineBuffer.firstIndex(of: "\n") else {
                if isEOF {
                    let rem = plainLineBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    plainLineBuffer = ""
                    if !rem.isEmpty {
                        if let afterAnswer = Self.stripExplicitAnswerMarker(rem) {
                            mode = .passThrough
                            out += afterAnswer
                        } else if !sawChinesePlainReasoning
                            && !Self.isPlainReasoningLine(rem)
                            && Self.isClearlyFinalChineseReply(rem, afterLines: skippedPlainReasoningLines) {
                            mode = .passThrough
                            out += rem
                        }
                    }
                }
                return out
            }
            let line = String(plainLineBuffer[..<nlIdx])
            let rest = String(plainLineBuffer[plainLineBuffer.index(after: nlIdx)...])
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                plainLineBuffer = rest
                continue
            }

            // Explicit answer marker switches straight back to passThrough!
            if let afterAnswer = Self.stripExplicitAnswerMarker(trimmed) {
                mode = .passThrough
                buffer = afterAnswer.isEmpty ? rest : (afterAnswer + "\n" + rest)
                plainLineBuffer = ""
                return out + processPassThrough()
            }

            // Horizontal rule after reasoning lines transitions into final reply
            if skippedPlainReasoningLines >= 1 && (trimmed == "---" || trimmed == "***") {
                mode = .passThrough
                buffer = rest
                plainLineBuffer = ""
                return out + processPassThrough()
            }

            // Fenced diagram / interactive block transitions straight into final reply
            if trimmed.hasPrefix("```") {
                mode = .passThrough
                buffer = line + "\n" + rest
                plainLineBuffer = ""
                return out + processPassThrough()
            }

            // Do not prematurely exit on numbered/bulleted reasoning lines, Chinese reasoning meta-lines,
            // or once Chinese plain-thinking has begun (wait for explicit answer marker / `---`).
            if !sawChinesePlainReasoning
                && !Self.isPlainReasoningLine(trimmed)
                && Self.isClearlyFinalChineseReply(trimmed, afterLines: skippedPlainReasoningLines) {
                mode = .passThrough
                buffer = line + "\n" + rest
                plainLineBuffer = ""
                return out + processPassThrough()
            }

            if Self.containsCJK(trimmed) && !Self.isPredominantlyASCIIProse(trimmed) {
                sawChinesePlainReasoning = true
            }
            skippedPlainReasoningLines += 1
            plainLineBuffer = rest
        }
    }

    private static let plainHeaders: [String] = [
        "思考过程：", "思考过程:", "【思考过程】", "**思考过程：**", "**思考过程:**", "**思考过程**",
        "### 思考过程", "## 思考过程",
        "推理过程：", "推理过程:", "【推理过程】", "**推理过程：**", "**推理过程:**", "**推理过程**",
        "### 推理过程", "## 推理过程",
        "thinking process:", "thinking process：", "thought process:", "reasoning:", "reasoning：",
        "internal reasoning:", "chain of thought:"
    ]

    private static let explicitPunctuatedChineseHeaders: Set<String> = [
        "思考过程：", "思考过程:", "【思考过程】", "**思考过程：**", "**思考过程:**",
        "推理过程：", "推理过程:", "【推理过程】", "**推理过程：**", "**推理过程:**"
    ]

    private static func matchesPlainThinkingHeader(_ text: String) -> String? {
        let leadingTrimmed = text.drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
        let lower = leadingTrimmed.lowercased()
        for header in plainHeaders {
            if lower.hasPrefix(header) {
                let after = leadingTrimmed.dropFirst(header.count)
                if after.first == "\n" || after.first == "\r" {
                    return String(after.drop(while: { $0 == "\n" || $0 == "\r" }))
                }
                let trimmedAfter = after.trimmingCharacters(in: .whitespaces)
                if Self.explicitPunctuatedChineseHeaders.contains(header) {
                    if trimmedAfter.isEmpty {
                        return nil // wait for next token
                    }
                    return String(trimmedAfter)
                }
                if header.hasSuffix(":") || header.hasSuffix("：") || header.hasSuffix("】") || header.hasSuffix("**") {
                    if trimmedAfter.isEmpty {
                        return nil // wait for next token to see if newline/English follows
                    }
                    if Self.isPredominantlyASCIIProse(trimmedAfter) {
                        return String(trimmedAfter)
                    }
                }
            }
        }
        return nil
    }

    private static func isBareThinkingHeaderOnly(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return plainHeaders.contains(lower)
    }

    private static func startsWithThinkOpen(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("<think>")
    }

    private static func couldStillBeThinkingPrefix(_ trimmed: String) -> Bool {
        let lower = trimmed.lowercased()
        if "<think>".hasPrefix(lower) || "</think>".hasPrefix(lower) { return true }
        for header in plainHeaders {
            if header.hasPrefix(lower) || lower.hasPrefix(header) {
                return true
            }
        }
        return false
    }

    private static func trailingPartialThinkTagLength(_ text: String) -> Int {
        let lower = text.lowercased()
        var maxHold = 0
        for tag in ["<think>", "</think>"] {
            for len in stride(from: min(tag.count - 1, lower.count), through: 1, by: -1) {
                if lower.hasSuffix(String(tag.prefix(len))) {
                    maxHold = max(maxHold, len)
                    break
                }
            }
        }
        return maxHold
    }

    private static func stripExplicitAnswerMarker(_ line: String) -> String? {
        let markers = [
            "最终回复：", "最终回复:", "正式回复：", "正式回复:", "回复：", "回复:",
            "回答：", "回答:", "给孩子的回复：", "给孩子的回复:",
            "最终答案：", "最终答案:", "答案：", "答案:",
            "final answer:", "final response:", "answer:", "response:"
        ]
        let cleaned = line.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
        let lower = cleaned.lowercased()
        for m in markers {
            if lower.hasPrefix(m) {
                return String(cleaned.dropFirst(m.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private static func isPlainReasoningLine(_ trimmed: String) -> Bool {
        if trimmed.isEmpty { return true }
        // Bulleted reasoning lines (-, *, •, ·)
        if trimmed.hasPrefix("-") || trimmed.hasPrefix("*") || trimmed.hasPrefix("•") || trimmed.hasPrefix("·") {
            return true
        }
        // Strip optional leading markdown markers (#, *, >, brackets, spaces)
        let unwrapped = trimmed.drop(while: {
            $0 == "#" || $0 == "*" || $0 == ">" || $0 == " " || $0 == "\t" || $0 == "【" || $0 == "「"
        })
        // Numbered reasoning lines (1., 2., 1、, 2), (1), （1）)
        let afterOpenParen = unwrapped.first == "(" || unwrapped.first == "（" ? unwrapped.dropFirst() : unwrapped
        var digitsCount = 0
        var idx = afterOpenParen.startIndex
        while idx < afterOpenParen.endIndex, afterOpenParen[idx].isASCII && afterOpenParen[idx].isNumber {
            digitsCount += 1
            idx = afterOpenParen.index(after: idx)
        }
        if digitsCount > 0, idx < afterOpenParen.endIndex {
            let sep = afterOpenParen[idx]
            if sep == "." || sep == "、" || sep == ")" || sep == "）" || sep == ":" || sep == "：" {
                return true
            }
        }
        // Chinese reasoning meta-lines
        let metaPrefixes = [
            "先看", "分析", "步骤", "检查", "注意", "验证", "题目要求", "计算", "所以"
        ]
        for prefix in metaPrefixes {
            if unwrapped.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    private static func isPredominantlyASCIIProse(_ text: String) -> Bool {
        var latinCount = 0
        var cjkCount = 0
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                cjkCount += 1
            } else if (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value) {
                latinCount += 1
            }
        }
        return latinCount >= 6 && latinCount > cjkCount * 2
    }

    private static func isClearlyFinalChineseReply(_ line: String, afterLines: Int) -> Bool {
        if line.hasPrefix("```") { return true }
        guard afterLines >= 1 else { return false }
        var latinCount = 0
        var cjkCount = 0
        for scalar in line.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value) {
                cjkCount += 1
            } else if (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value) {
                latinCount += 1
            }
        }
        // Final Chinese reply: either a pure Chinese opener ("好嘞！" / "第一步：") with zero Latin letters,
        // or substantial CJK prose with minimal inline symbols/letters.
        return (cjkCount >= 2 && latinCount == 0) || (cjkCount >= 6 && latinCount <= 4)
    }
}

// MARK: - Request & Transport Protocol

public struct XiaoyaAIChatRequest: Equatable, Sendable {
    public let capability: XiaoyaAICapability
    public let scenarioId: String
    public let messages: [XiaoyaAIMessage]
    /// Optional explicit model ID. When `nil` or empty under `platformManaged`, the platform routes via `/admin/models` default.
    public let modelId: String?
    /// Optional backend model registry profile ID selected by the user for `platformManaged` routing.
    public let profileId: String?
    public let temperature: Double
    public let maxTokens: Int
    public let metadata: [String: String]

    public init(
        capability: XiaoyaAICapability,
        scenarioId: String,
        messages: [XiaoyaAIMessage],
        modelId: String? = nil,
        profileId: String? = nil,
        temperature: Double = 0.4,
        maxTokens: Int = 640,
        metadata: [String: String] = [:]
    ) {
        self.capability = capability
        self.scenarioId = scenarioId
        self.messages = messages
        self.modelId = modelId
        self.profileId = profileId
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

    private final class OverrideBox: @unchecked Sendable {
        let lock = NSLock()
        var values: [String: String] = [:]
    }

    private static let inProcessOverrides = OverrideBox()

    /// Updates in-memory host credentials for in-process tools (e.g. embedded ExamCropKit)
    /// without touching process `setenv` or persisting tokens to disk.
    public static func setInProcessEnvironment(_ env: [String: String]) {
        inProcessOverrides.lock.lock()
        inProcessOverrides.values = env
        inProcessOverrides.lock.unlock()
    }

    public static func clearInProcessEnvironment() {
        inProcessOverrides.lock.lock()
        inProcessOverrides.values = [:]
        inProcessOverrides.lock.unlock()
    }

    /// Merges process environment with in-process host overrides (overrides win).
    public static func effectiveEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        inProcessOverrides.lock.lock()
        let overrides = inProcessOverrides.values
        inProcessOverrides.lock.unlock()
        guard !overrides.isEmpty else { return base }
        return base.merging(overrides) { _, override in override }
    }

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
        from env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment()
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
        from env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment()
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
        from env: [String: String] = XiaoyaAIHelperEnvironment.effectiveEnvironment()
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

// MARK: - Platform Model Registry Snapshot & Client (/api/v1/device/models)

public struct XiaoyaPlatformModelProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let capability: String
    public let deployment: String
    public let provider: String
    public let modelId: String
    public let isEnabled: Bool
    public let isDefaultForCapability: Bool
    public let hasAPIKey: Bool?

    public init(
        id: String,
        name: String,
        capability: String,
        deployment: String = "external",
        provider: String = "",
        modelId: String = "",
        isEnabled: Bool = true,
        isDefaultForCapability: Bool = false,
        hasAPIKey: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.capability = capability
        self.deployment = deployment
        self.provider = provider
        self.modelId = modelId
        self.isEnabled = isEnabled
        self.isDefaultForCapability = isDefaultForCapability
        self.hasAPIKey = hasAPIKey
    }
}

public struct XiaoyaPlatformModelSnapshot: Codable, Equatable, Sendable {
    public let revision: Int
    public let profiles: [XiaoyaPlatformModelProfile]

    public init(revision: Int, profiles: [XiaoyaPlatformModelProfile]) {
        self.revision = revision
        self.profiles = profiles
    }
}

private final class XiaoyaModelRegistryNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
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

public enum XiaoyaPlatformModelRegistryClient {
    public static func modelsURL(from endpoint: XiaoyaAIEndpointConfig) -> URL? {
        guard case let .platformManaged(chatURL, _, modelsRegistryURL) = endpoint else {
            return nil
        }
        if let modelsRegistryURL, XiaoyaAIHelperEnvironment.isValidHTTPURL(modelsRegistryURL) {
            return modelsRegistryURL
        }
        guard var comps = URLComponents(url: chatURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.path = "/api/v1/device/models"
        comps.query = nil
        comps.fragment = nil
        guard let url = comps.url, XiaoyaAIHelperEnvironment.isValidHTTPURL(url) else {
            return nil
        }
        return url
    }

    public static func fetchSnapshot(
        endpoint: XiaoyaAIEndpointConfig? = nil
    ) async throws -> XiaoyaPlatformModelSnapshot {
        let resolved = endpoint ?? XiaoyaAIHelperEnvironment.loadPlatformConfig()
        guard let resolved,
              case let .platformManaged(_, authorization, _) = resolved,
              let url = modelsURL(from: resolved) else {
            throw XiaoyaAIChatError.missingEndpoint
        }
        let cleanAuth = authorization.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanAuth.isEmpty else {
            throw XiaoyaAIChatError.missingCredential
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue(cleanAuth, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let cfg = XiaoyaPlatformHTTP.ephemeralConfiguration(for: url)
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 12
        let delegate = XiaoyaModelRegistryNoRedirectDelegate()
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw XiaoyaAIChatError.networkFailure("未收到有效 HTTP 响应")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw XiaoyaAIChatError.deviceAuthRequired("家庭设备登录状态已失效，请重新登录小芽家庭账号。")
        }
        if http.statusCode != 200 {
            throw XiaoyaAIChatError.httpStatus(http.statusCode, "读取后台模型列表失败")
        }
        return try JSONDecoder().decode(XiaoyaPlatformModelSnapshot.self, from: data)
    }
}
