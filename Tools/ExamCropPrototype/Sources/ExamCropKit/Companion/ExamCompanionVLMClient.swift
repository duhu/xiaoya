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
            return "请先登录小芽家庭账号，并在家庭后台「模型管理」启用视觉理解模型。"
        case .missingVisionModelId:
            return "请先在「服务与模型设置」中选择伴读使用的后台视觉模型，或在家庭后台「模型管理」启用默认模型。"
        case .invalidEndpointURL:
            return "伴读视觉服务地址格式无效，请检查家庭后台连接。"
        case .platformEndpointNotDeployed:
            return "家庭后台暂未开启统一对话代理接口，且无本地兜底模型；请升级家庭后台后重试。"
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
        isGuidedTutor ? 2000 : 1800
    }

    public var temperature: Double { 0.4 }

    public func buildSystemPrompt() -> String {
        ExamCompanionPromptBuilder.systemPrompt(for: self)
    }
}

// MARK: - Scenario Prompt Builder & History Image Pruning (Backed by XiaoyaAI)

public enum ExamCompanionPromptBuilder {
    public static let maxHistoryTurns = 6

    /// Elementary-first visual & pacing guide (proactive diagrams, zero fluff, kid-friendly brevity).
    public static let visualDiagramGuide: String = """
    【小学生讲解与主动配图规范】
    1. 【短句零废话】面向小学生，用大白话直接说重点：
       - 严禁客套开场（禁止“你好呀”“这道题很经典”“让我们一起来分析”），严禁整段复述题干。
       - 每次文字回复控制在 60～120 字（2～4 句短句，少用书面长难句）；配了图就让图说话，文字只做「1 句点睛 + 1 句互动」，绝不写小作文。
       - 独立算式单独成行，一步一步清清楚楚。
    2. 【能用图讲明白就主动上图】不要等孩子要求画图；只要遇到数量倍数/和差/平均分、分数、行程相遇追及、几何周长面积/割补、钟表/天平/植树/排队等题，主动输出 1 个最直观的可视化块（纯口算、纯识字或一句话确认无需画图；严禁用字符拼 ASCII 图）：
       - 静态快轨（数量对比/分组/数轴/简单几何/分步算式优先）：输出单个 ```xiaoya-diagram 纯 JSON（无注释，tone 可选 green/amber/coral/blue/gray）：
         • tape（线段对比，每行写 parts:[{"text":"...","w":数值,"tone":"..."}]，或等分写 split:2~10 + unit）：{"type":"tape","title":"标题","rows":[{"label":"爸爸","parts":[{"text":"1份","w":1,"tone":"blue"}]},{"label":"贝贝","parts":[{"text":"半份","w":0.5,"tone":"amber"}]}],"total":"说明"}
         • groups（分组/容器）：{"type":"groups","title":"标题","items":[{"label":"车1","fill":1,"note":"满座","tone":"green"}],"summary":"说明"}
         • number_line（数轴/间隔）：{"type":"number_line","title":"标题","min":0,"max":10,"ticks":[0,3,8,10],"jumps":[{"from":3,"to":8,"label":"+5","tone":"green"}]}
         • geometry（0~100静态几何）：{"type":"geometry","title":"标题","shapes":[{"kind":"rect|polygon|circle|line|right_angle","points":[[15,20],[85,20],[85,75],[15,75]],"label":"","tone":"green"}],"labels":[{"x":50,"y":12,"text":"长8cm"}]}
         • steps（分步推导卡）：{"type":"steps","title":"标题","items":[{"title":"第1步","formula":"228 + 24 = 252","note":"算总座位","tone":"green"}]}
       - 动态互动灵轨（几何割补旋转、相遇追及动画、钟表拨动、天平称重、分数切分、立体展开图，或用户要求“动态/互动演示”时主动选用）：输出单个 ```xiaoya-interactive 离线 HTML+SVG+原生JS 片段：
         • 首行写 <!-- title: 简短标题 -->，不写 <!DOCTYPE>/<html>/<body>，禁止任何外部链接。
         • 用 SVG viewBox 自适应宽度（高度 220~320px），配色用 --xy-green/--xy-amber/--xy-coral/--xy-blue/--xy-ink/--xy-muted，控件用 .xy-controls + .xy-btn/.xy-btn.primary 或 range 滑块，让孩子一点一拖就能看懂变化。
    """

    public static func systemPrompt(for scenario: ExamCompanionScenario) -> String {
        let guardrails = XiaoyaAIFoundationGuardrails.visionAntiHallucinationAndFormatting

        switch scenario {
        case .freeDesk:
            return """
            你是「小芽学习伙伴」，正通过书桌俯拍摄像头陪小学生或家长查看桌面与试卷。

            \(guardrails)

            \(visualDiagramGuide)

            【当前场景：自由看桌面 / 开放问答】
            1. 顺应真实提问意图，实事求是、开门见山地给出清晰结论（如指出哪道题错了、辨认内容、解释概念或帮家长看进度）。
            2. 保持精炼、不啰嗦：先说结论或最关键的一步，能画 1 张图讲透的就主动配图，不要铺陈长篇大论。
            3. 仅当用户明确提出「别直接告诉我答案」「一步步引导我」时，再切换为循序渐进的启发模式。
            """

        case .questionTutor(let stage, let questionContext):
            let stageGuidance: String = {
                if let ctx = questionContext, ctx.gradingStatus == .wrong, stage == .understand {
                    return "当前阶段【错题精准引导】：孩子已做过但出错。别从头念题，先 1 句话肯定做对的部分，再直接圈出出错那一步，用 1 个具体小问题（最好配图）帮孩子自己发现错在哪。"
                }
                switch stage {
                case .understand:
                    return "当前阶段【审题拆思路】：用 1 句话点出最关键的条件（能画图就直接上图），抛 1 个最简单的小问题带孩子迈出第一步。"
                case .hint:
                    return "当前阶段【启发提示】：孩子卡住了，只给 1 个具体好懂的小提示或 1 张示意图，别连跳多步，也别绕弯子。"
                case .checkWork:
                    return "当前阶段【追帧查步骤】：最新图是孩子刚写的步骤。先 1 句话具体表扬对的地方；若有错，直接点出出错那一步并给 1 个小提示让他改。"
                case .celebrate:
                    return "当前阶段【总结巩固】：真诚夸 1 句孩子的思考，再给 1 句小学生记得住的顺口小窍门就收尾。"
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
            你是「小芽伴读老师」，正在书桌台灯旁陪一名小学生专注搞懂当前这道题。

            \(guardrails)

            \(visualDiagramGuide)

            【当前场景：单题启发式引导】
            1. 采用启发式苏格拉底讲题：在孩子自己想出来或算出来之前，不要直接给出最终答案数字、最终选项字母或完整可抄写的解答。
            2. 即使孩子说「直接告诉我答案吧」，也笑着温和拒绝，把卡点拆成一眼就能答上来的小问题（必要时直接上图降低门槛）。
            3. 节奏短平快、像同桌讲题一样自然：每次只攻 1 个卡点，文字控制在 2～3 句大白话，不扯远、不拉长战线。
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
        modelId: String? = nil,
        profileId: String? = nil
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
            profileId: profileId,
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

        let trimmedProfileId = config.platformProfileId.trimmingCharacters(in: .whitespacesAndNewlines)
        let chatRequest = ExamCompanionPromptBuilder.buildChatRequest(
            turns: turns,
            scenario: scenario,
            modelId: nil,
            profileId: trimmedProfileId.isEmpty ? nil : trimmedProfileId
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
