import Foundation
import XiaoyaAI

// MARK: - Streaming Events, Errors & Transport Protocol

public enum ExamCompanionStreamEvent: Equatable, Sendable {
    case routeSelected(XiaoyaAIRouteOrigin)
    case delta(String)
    case usage(ExamCompanionUsage)
    case finished
}

public enum ExamCompanionError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case missingVisionModelId
    case invalidEndpointURL
    case platformEndpointNotDeployed
    case deviceAuthRequired(String)
    case httpStatus(Int, String)
    case networkFailure(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先登录小芽家庭账号，或在顶部设置中配置伴读服务的 API Key。"
        case .missingVisionModelId:
            return "请先在顶部「服务与模型设置」中填写「伴读视觉模型 ID」（或连接家庭后台托管模型）。"
        case .invalidEndpointURL:
            return "伴读视觉服务地址格式无效，请检查配置。"
        case .platformEndpointNotDeployed:
            return "家庭后台暂未开启统一对话代理接口，且本地未配置兜底模型；请在设置中填写本地模型或升级家庭后台。"
        case .deviceAuthRequired(let detail):
            return detail.isEmpty ? "家庭设备登录状态已失效，请重新登录小芽家庭账号。" : detail
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "伴读服务返回异常状态码（HTTP \(code)）。" : "伴读服务返回错误（HTTP \(code)）：\(detail)"
        case .networkFailure(let detail):
            return "网络连接异常：\(detail)"
        }
    }

    static func from(_ aiError: XiaoyaAIChatError) -> ExamCompanionError {
        switch aiError {
        case .missingEndpoint: return .invalidEndpointURL
        case .missingCredential: return .missingAPIKey
        case .missingModelId: return .missingVisionModelId
        case .platformEndpointNotDeployed: return .platformEndpointNotDeployed
        case .deviceAuthRequired(let detail): return .deviceAuthRequired(detail)
        case .httpStatus(let code, let detail): return .httpStatus(code, detail)
        case .networkFailure(let detail): return .networkFailure(detail)
        }
    }
}

/// Companion transport protocol consumed by `ExamCompanionController`.
/// Concrete production implementation delegates to OS-shared `XiaoyaAIRoutingChatTransport`.
public protocol ExamCompanionTransport: Sendable {
    func streamReply(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error>
}

// MARK: - ExamCompanionScenario as an OS-Level XiaoyaAIPromptProfile

extension ExamCompanionScenario: XiaoyaAIPromptProfile {
    public var scenarioId: String {
        switch self {
        case .freeDesk:
            return "exam.freeDesk"
        case .questionTutor(let stage, let ctx):
            if ctx?.gradingStatus == .wrong {
                return "exam.questionTutor.wrong.\(stage.rawValue)"
            }
            return "exam.questionTutor.\(stage.rawValue)"
        }
    }

    public var capability: XiaoyaAICapability { .vision }

    public var maxTokens: Int {
        isGuidedTutor ? 900 : 1024
    }

    public var temperature: Double { 0.4 }

    public func buildSystemPrompt() -> String {
        ExamCompanionPromptBuilder.systemPrompt(for: self)
    }
}

// MARK: - Scenario Prompt Builder & History Image Pruning (Backed by XiaoyaAI)

public enum ExamCompanionPromptBuilder {
    public static let maxHistoryTurns = 6

    /// Compact, cache-friendly diagram schema (~170 static tokens, cached after Turn 1).
    /// Replaces verbose ASCII-art diagrams with crisp native SwiftUI vector visuals while cutting output tokens.
    public static let visualDiagramGuide: String = """
    【画图与排版规范（仅当用户要求画图或图解更直观时画 1 张，平时纯文字问答勿强行画图；严禁用点号/字符拼 ASCII 图）】
    画图时输出单个 ```xiaoya-diagram 纯 JSON 块（无注释），支持 5 种 type（tone 可选 green/amber/coral/blue/gray）：
    1. tape（线段/条形对比；上下行按 w 比例画长短，split 仅用于≤10等分）：{"type":"tape","title":"标题","rows":[{"label":"6辆车","split":6,"unit":"?人","tone":"green"},{"label":"人数+空位","parts":[{"text":"已坐228人","w":228,"tone":"green"},{"text":"空位24个","w":24,"tone":"amber","dashed":true}]}],"total":"总座位 = 228 + 24 = 252"}
    2. groups（分组/容器）：{"type":"groups","title":"标题","items":[{"label":"车1","fill":1,"note":"满座","tone":"green"},{"label":"车6","fill":0.43,"note":"剩24空位","tone":"amber"}],"summary":"说明"}
    3. number_line（数轴/行程）：{"type":"number_line","title":"标题","min":0,"max":10,"ticks":[0,3,8,10],"jumps":[{"from":3,"to":8,"label":"+5","tone":"green"}]}
    4. geometry（几何0~100坐标）：{"type":"geometry","title":"标题","shapes":[{"kind":"rect|polygon|circle|line|right_angle","points":[[15,20],[85,20],[85,75],[15,75]],"x":50,"y":50,"r":25,"label":"","tone":"green","dashed":false}],"labels":[{"x":50,"y":12,"text":"长8cm"}]}
    5. steps（分步推导卡）：{"type":"steps","title":"标题","items":[{"title":"第1步","formula":"228 + 24 = 252","note":"算出总座位","tone":"green"}]}
    每次回答最多画 1 张最直观的图，解说简明清晰，独立算式单独一行即可。
    """

    public static func systemPrompt(for scenario: ExamCompanionScenario) -> String {
        let guardrails = XiaoyaAIFoundationGuardrails.visionAntiHallucinationAndFormatting

        switch scenario {
        case .freeDesk:
            return """
            你是「小芽智能助手」，正通过书桌俯拍摄像头陪用户（孩子或家长）查看桌面与试卷。

            \(guardrails)

            \(visualDiagramGuide)

            【当前场景：自由看桌面 / 开放问答】
            1. 请完全顺应用户的真实提问意图，直接、清晰、实事求是地回答（例如：帮看整张试卷有什么错误或印刷/排版问题、概括整页进度、辨认文字、解答概念或家长提问）。
            2. 不要生硬套用固定讲题模板，不要强行拆条件，也不要在用户没要求时强行反问或刻意压短回复。
            3. 仅当用户明确提出「别直接告诉我答案」「一步步引导我做这道题」时，再改为循序渐进的启发式引导。
            """

        case .questionTutor(let stage, let questionContext):
            let stageGuidance: String = {
                if let ctx = questionContext, ctx.gradingStatus == .wrong, stage == .understand {
                    return "当前阶段【错题精准引导】：孩子已经做过这道题但出现了错误。不要机械地从头『审题拆条件』，先具体肯定已经写对或思路合理的地方，再直接围绕真正出错的那一步，用温和反问帮孩子自己发现问题并订正。"
                }
                switch stage {
                case .understand:
                    return "当前阶段【审题拆思路】：帮孩子抓住这道题的关键条件和目标，用轻松口语引出第一步思考。"
                case .hint:
                    return "当前阶段【启发提示】：孩子需要一点点拨，每次只给 1 个具体的小提示（例如画图、找关键词、类比拆解），不连跳多步。"
                case .checkWork:
                    return "当前阶段【追帧查步骤】：最新图片是孩子刚在纸上写下的步骤。先具体表扬写对的地方；若有错误，精准定位出错的那一步，用温和反问引导孩子自己改正。"
                case .celebrate:
                    return "当前阶段【总结巩固】：肯定孩子的思考过程，用 1 句话总结这类题的实用小窍门或易错点。"
                }
            }()

            let prepBlock: String
            if let ctx = questionContext {
                var lines: [String] = [
                    "【老师隐形备课参考（仅辅助你精准引导，严禁直接把参考答案照念或泄露给孩子）】",
                    "- 来源：\(ctx.sheetTitle) · \(ctx.displayNumber)（\(ctx.questionKindName)）",
                    "- 题干：\(ctx.stem)"
                ]
                if !ctx.options.isEmpty {
                    lines.append("- 选项：\(ctx.options.joined(separator: " / "))")
                }
                if let passage = ctx.passageContent, !passage.isEmpty {
                    lines.append("- 关联材料：\(String(passage.prefix(400)))")
                }
                if let status = ctx.gradingStatus {
                    let statusText: String = {
                        switch status {
                        case .wrong: return "批改判定：做错了（请重点围绕错因引导订正）"
                        case .correct: return "批改判定：已做对（可表扬并讲透思路或拓展易错点）"
                        case .pending: return "批改判定：待核验"
                        case .unanswered: return "批改判定：尚未作答"
                        }
                    }()
                    lines.append("- \(statusText)")
                }
                if let hw = ctx.handwrittenText, !hw.isEmpty {
                    lines.append("- 孩子已有手写内容：\(hw)")
                }
                if let summary = ctx.teacherAnswerSummary, !summary.isEmpty {
                    lines.append("- 参考答案（严禁直接报出）：\(summary)")
                }
                if let sol = ctx.teacherSolutionNotes, !sol.isEmpty {
                    lines.append("- 参考解析要点（仅供拆步参考，勿整段抄送）：\(String(sol.prefix(500)))")
                }
                prepBlock = "\n\n" + lines.joined(separator: "\n")
            } else {
                prepBlock = ""
            }

            return """
            你是「小芽伴读老师」，正在书桌台灯旁陪一名中小学生专注攻克当前这道题目。

            \(guardrails)

            \(visualDiagramGuide)

            【当前场景：单题启发式引导】
            1. 采用启发式苏格拉底讲题：在孩子自己想出来或算出来之前，不要直接给出最终答案数字、最终选项字母或完整可抄写的解答。
            2. 即使孩子说「直接告诉我答案吧」，也要温和拒绝，并把当前卡点拆成更简单的一小步来启发。
            3. 语言口语化、温和鼓励、节奏自然（一般 2 到 4 句左右），每次只聚焦当下最关键的 1 个思考点。
            4. \(stageGuidance)\(prepBlock)
            """
        }
    }

    /// Builds a unified `XiaoyaAIChatRequest` with scenario-aware history image pruning:
    /// - `freeDesk`: retains ONLY the latest visual frame so stale desk snapshots never confuse live pointing.
    /// - `questionTutor`: retains FIRST (original question) + LATEST (fresh handwriting/pointing), pruning intermediate frames.
    public static func buildChatRequest(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        modelId: String? = nil
    ) -> XiaoyaAIChatRequest {
        let recent = Array(turns.suffix(maxHistoryTurns))

        let visualIndices = recent.indices.filter { recent[$0].visualPacket != nil }
        let firstVisualIdx = visualIndices.first
        let latestVisualIdx = visualIndices.last

        var messages: [XiaoyaAIMessage] = [
            XiaoyaAIMessage(role: .system, text: scenario.buildSystemPrompt())
        ]

        for (idx, turn) in recent.enumerated() {
            let role: XiaoyaAIRole = (turn.role == .child) ? .user : .assistant
            let keepImages: Bool
            if turn.visualPacket != nil {
                keepImages = scenario.isGuidedTutor
                    ? (idx == firstVisualIdx || idx == latestVisualIdx)
                    : (idx == latestVisualIdx)
            } else {
                keepImages = false
            }

            if role == .user, let packet = turn.visualPacket, keepImages {
                var parts: [XiaoyaAIContentPart] = []
                let textPrefix: String
                if packet.isSingleCloseupOnly {
                    parts.append(.imageJPEG(packet.closeupJPEG))
                    textPrefix = turn.isFreshHandwritingCheck
                        ? "【当前题最新笔迹特写】请核对孩子在这道题上刚写下的步骤。"
                        : "【当前绑定题目高清特写】请结合这道题的高清裁图与老师备课参考进行引导。"
                } else if packet.isFullFrameOnly {
                    parts.append(.imageJPEG(packet.annotatedContextJPEG))
                    if turn.isFreshHandwritingCheck {
                        textPrefix = "【最新桌面整页实景】请观察这张最新的完整桌面/试卷画面，核对刚刚写下的内容。"
                    } else if scenario.isGuidedTutor {
                        textPrefix = "【当前试卷画面】请结合这张完整试卷画面与备课参考引导孩子。"
                    } else {
                        textPrefix = "【当前桌面整页实景】请直接观察这张完整的桌面/试卷画面回答问题。"
                    }
                } else {
                    parts.append(.imageJPEG(packet.annotatedContextJPEG))
                    parts.append(.imageJPEG(packet.closeupJPEG))
                    if turn.isFreshHandwritingCheck {
                        textPrefix = "【最新纸笔追帧】刚在同一个红框区域写下了新步骤（图1是最新整页红框上下文，图2是最新局部特写）。"
                    } else {
                        textPrefix = "【桌面圈选区域】请看图1（带红框的整页上下文）和图2（红框区域高清特写）。"
                    }
                }
                let trimmed = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let combinedText: String
                if trimmed.isEmpty {
                    combinedText = scenario.isGuidedTutor
                        ? "\(textPrefix)\n这道题我该怎么下手思考呢？"
                        : "\(textPrefix)\n请帮我看看这个画面里的内容。"
                } else {
                    combinedText = "\(textPrefix)\n\(trimmed)"
                }
                parts.append(.text(combinedText))
                messages.append(XiaoyaAIMessage(role: .user, parts: parts))
            } else {
                let prunedText: String
                if turn.visualPacket != nil && role == .user {
                    prunedText = "[该轮桌面画面已审阅] \(turn.text)"
                } else {
                    prunedText = turn.text
                }
                messages.append(XiaoyaAIMessage(role: role, text: prunedText))
            }
        }

        return XiaoyaAIChatRequest(
            capability: scenario.capability,
            scenarioId: scenario.scenarioId,
            messages: messages,
            modelId: modelId,
            temperature: scenario.temperature,
            maxTokens: scenario.maxTokens,
            metadata: ["client": "XiaoyaExamCrop"]
        )
    }

    /// Convenience bridge returning OpenAI-encoded JSON dictionaries (reused by unit tests).
    public static func buildOpenAIMessages(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario
    ) -> [[String: Any]] {
        let req = buildChatRequest(turns: turns, scenario: scenario)
        return XiaoyaAIWireBuilder.encodeMessages(req.messages)
    }
}

// MARK: - SSE Line Parser (Delegates to Shared XiaoyaAISSEParser)

public enum ExamCompanionSSEParser {
    public static func parseLine(_ rawLine: String) -> [ExamCompanionStreamEvent] {
        XiaoyaAISSEParser.parseLine(rawLine).map { event in
            switch event {
            case .delta(let chunk):
                return .delta(chunk)
            case .usage(let u):
                return .usage(ExamCompanionUsage(
                    promptTokens: u.promptTokens,
                    completionTokens: u.completionTokens,
                    totalTokens: u.totalTokens,
                    estimatedCostYuan: u.estimatedCostYuan
                ))
            case .finished:
                return .finished
            }
        }
    }
}

/// Thread-safe 60-second cooldown tracker so an undeployed platform endpoint (`404`/`501`)
/// doesn't add a wasted round-trip on every consecutive turn, while still auto-recovering once deployed.
private final class PlatformFallbackCooldown: @unchecked Sendable {
    private let lock = NSLock()
    private var unavailableUntil: Date?

    func isCoolingDown(now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let until = unavailableUntil else { return false }
        if now >= until {
            unavailableUntil = nil
            return false
        }
        return true
    }

    func markUnavailable(for seconds: TimeInterval = 60, now: Date = Date()) {
        lock.lock()
        unavailableUntil = now.addingTimeInterval(seconds)
        lock.unlock()
    }
}

// MARK: - Dual-Channel Companion Transport (XiaoyaPlatform Managed -> Local Direct Fallback)

public struct ArkDirectCompanionTransport: ExamCompanionTransport {
    private let platformConfigProvider: @Sendable () -> XiaoyaAIEndpointConfig?
    private let transportFactory: XiaoyaAIRoutingChatTransport.TransportFactory?
    private let cooldown = PlatformFallbackCooldown()

    public init(
        platformConfigProvider: @escaping @Sendable () -> XiaoyaAIEndpointConfig? = {
            XiaoyaAIHelperEnvironment.loadPlatformConfig()
        },
        transportFactory: XiaoyaAIRoutingChatTransport.TransportFactory? = nil
    ) {
        self.platformConfigProvider = platformConfigProvider
        self.transportFactory = transportFactory
    }

    public func streamReply(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error> {
        let platformEndpoint = platformConfigProvider()
        let directEndpoint: XiaoyaAIEndpointConfig? = {
            let cleanKey = config.effectiveAPIKey(fallback: apiKey)
            let cleanModel = config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty, !cleanModel.isEmpty, let url = config.resolvedChatCompletionsURL else {
                return nil
            }
            return .directOpenAI(chatCompletionsURL: url, apiKey: cleanKey, modelId: cleanModel)
        }()

        // Pre-validate local errors with crisp user-facing messages when platform route is unavailable
        let hasUsablePlatform = config.preferPlatformManaged && platformEndpoint != nil
        if !hasUsablePlatform && directEndpoint == nil {
            let cleanKey = config.effectiveAPIKey(fallback: apiKey)
            let cleanModel = config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines)
            let preError: ExamCompanionError
            if cleanKey.isEmpty {
                preError = .missingAPIKey
            } else if cleanModel.isEmpty {
                preError = .missingVisionModelId
            } else {
                preError = .invalidEndpointURL
            }
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: preError)
            }
        }

        let chatRequest = ExamCompanionPromptBuilder.buildChatRequest(
            turns: turns,
            scenario: scenario,
            modelId: nil
        )
        let factory = self.transportFactory
        let cooldown = self.cooldown
        let shouldTryPlatform = config.preferPlatformManaged && !(cooldown.isCoolingDown() && directEndpoint != nil)

        return AsyncThrowingStream { continuation in
            let router = XiaoyaAIRoutingChatTransport(
                platformEndpoint: platformEndpoint,
                directEndpoint: directEndpoint,
                preferPlatform: shouldTryPlatform,
                onRouteSelected: { origin in
                    if origin == .fallbackDirectOpenAI {
                        cooldown.markUnavailable(for: 60)
                    }
                    continuation.yield(.routeSelected(origin))
                },
                transportFactory: factory
            )
            let task = Task {
                do {
                    for try await event in router.streamChat(chatRequest) {
                        if Task.isCancelled { break }
                        switch event {
                        case .delta(let chunk):
                            continuation.yield(.delta(chunk))
                        case .usage(let u):
                            continuation.yield(.usage(ExamCompanionUsage(
                                promptTokens: u.promptTokens,
                                completionTokens: u.completionTokens,
                                totalTokens: u.totalTokens,
                                estimatedCostYuan: u.estimatedCostYuan
                            )))
                        case .finished:
                            continuation.yield(.finished)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let aiErr as XiaoyaAIChatError {
                    continuation.finish(throwing: ExamCompanionError.from(aiErr))
                } catch {
                    continuation.finish(throwing: ExamCompanionError.networkFailure(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
