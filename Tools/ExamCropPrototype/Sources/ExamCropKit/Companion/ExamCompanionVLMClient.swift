import Foundation

// MARK: - Streaming Events, Errors & Transport Protocol

public enum ExamCompanionStreamEvent: Equatable, Sendable {
    case delta(String)
    case usage(ExamCompanionUsage)
    case finished
}

public enum ExamCompanionError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case missingVisionModelId
    case invalidEndpointURL
    case httpStatus(Int, String)
    case networkFailure(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "请先在顶部配置识别服务的 API Key。"
        case .missingVisionModelId:
            return "请先在顶部「识别与批改服务配置」中填写「伴读视觉模型 ID」（例如视觉推理接入点或视觉模型名）。"
        case .invalidEndpointURL:
            return "伴读视觉服务地址格式无效，请检查配置。"
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "伴读服务返回异常状态码（HTTP \(code)）。" : "伴读服务返回错误（HTTP \(code)）：\(detail)"
        case .networkFailure(let detail):
            return "网络连接异常：\(detail)"
        }
    }
}

/// Abstract multimodal chat transport — decoupled from any single pedagogical prompt.
/// Step B can lift this protocol into `XiaoyaPlatform` to back all desktop OS AI scenes via `admin/models`.
public protocol ExamCompanionTransport: Sendable {
    func streamReply(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error>
}

// MARK: - Foundation Prompt Guardrails & Pluggable Scenario Profiles (Unit-Testable)

public enum ExamCompanionPromptBuilder {
    public static let maxHistoryTurns = 8

    /// Shared OS-level safety & formatting guardrails applied across ALL desktop AI scenarios.
    private static let foundationGuardrails = """
    【通用基础规范】
    1. 【严格防编造】你只能依据当前对话中真实附带的桌面/试卷图片与文字上下文作答；若未附带任何图片而用户询问画面内容，请如实友好提示打开摄像头或导入试卷，严禁凭空编造题目或虚构画面内容。
    2. 【图像约定】当消息附带 2 张图时，图 1 是带红框标注的整页上下文，图 2 是红框区域的高清局部特写；当附带 1 张整页图时，直接观察完整桌面/试卷画面。
    3. 【自然可读排版】严禁输出任何原始 LaTeX 代码（禁止出现 $、\\frac、\\times、\\div 等符号），统一使用自然中文数学符号（×、÷、=、○、（））。
    """

    public static func systemPrompt(for scenario: ExamCompanionScenario) -> String {
        switch scenario {
        case .freeDesk:
            return """
            你是「小芽智能助手」，正通过书桌俯拍摄像头陪用户（孩子或家长）查看桌面与试卷。

            \(foundationGuardrails)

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

            \(foundationGuardrails)

            【当前场景：单题启发式引导】
            1. 采用启发式苏格拉底讲题：在孩子自己想出来或算出来之前，不要直接给出最终答案数字、最终选项字母或完整可抄写的解答。
            2. 即使孩子说「直接告诉我答案吧」，也要温和拒绝，并把当前卡点拆成更简单的一小步来启发。
            3. 语言口语化、温和鼓励、节奏自然（一般 2 到 4 句左右），每次只聚焦当下最关键的 1 个思考点。
            4. \(stageGuidance)\(prepBlock)
            """
        }
    }

    /// Builds OpenAI-compatible multimodal chat messages with automatic image pruning:
    /// retains images only on the FIRST visual turn and LATEST visual turn,
    /// replacing older intermediate images with concise text markers so multi-turn token cost never snowballs.
    public static func buildOpenAIMessages(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario
    ) -> [[String: Any]] {
        let recent = Array(turns.suffix(maxHistoryTurns))

        let visualIndices = recent.indices.filter { recent[$0].visualPacket != nil }
        let firstVisualIdx = visualIndices.first
        let latestVisualIdx = visualIndices.last

        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt(for: scenario)]
        ]

        for (idx, turn) in recent.enumerated() {
            let role = (turn.role == .child) ? "user" : "assistant"
            // In `freeDesk` mode, keep ONLY the latest frame so stale desk snapshots never confuse live pointing/updates.
            // In `questionTutor` mode, keep FIRST (original problem) + LATEST (fresh handwriting/pointing) while pruning middle frames.
            let keepImages: Bool
            if turn.visualPacket != nil {
                if scenario.isGuidedTutor {
                    keepImages = (idx == firstVisualIdx || idx == latestVisualIdx)
                } else {
                    keepImages = (idx == latestVisualIdx)
                }
            } else {
                keepImages = false
            }

            if role == "user", let packet = turn.visualPacket, keepImages {
                let contextDataURL = "data:image/jpeg;base64,\(packet.annotatedContextJPEG.base64EncodedString())"
                var contentParts: [[String: Any]] = [
                    ["type": "image_url", "image_url": ["url": contextDataURL]]
                ]
                let textPrefix: String
                if packet.isFullFrameOnly {
                    if turn.isFreshHandwritingCheck {
                        textPrefix = "【最新桌面整页实景】请观察这张最新的完整桌面/试卷画面，核对刚刚写下的内容。"
                    } else if scenario.isGuidedTutor {
                        textPrefix = "【当前试卷画面】请结合这张完整试卷画面与备课参考引导孩子。"
                    } else {
                        textPrefix = "【当前桌面整页实景】请直接观察这张完整的桌面/试卷画面回答问题。"
                    }
                } else {
                    let closeupDataURL = "data:image/jpeg;base64,\(packet.closeupJPEG.base64EncodedString())"
                    contentParts.append(["type": "image_url", "image_url": ["url": closeupDataURL]])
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
                contentParts.append(["type": "text", "text": combinedText])
                messages.append(["role": "user", "content": contentParts])
            } else {
                let prunedText: String
                if turn.visualPacket != nil && role == "user" {
                    prunedText = "[该轮桌面画面已审阅] \(turn.text)"
                } else {
                    prunedText = turn.text
                }
                messages.append(["role": role, "content": prunedText])
            }
        }
        return messages
    }
}

// MARK: - SSE Line Parser (Unit-Testable)

public enum ExamCompanionSSEParser {
    public static func parseLine(_ rawLine: String) -> [ExamCompanionStreamEvent] {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return [] }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty { return [] }
        if payload == "[DONE]" { return [.finished] }

        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var events: [ExamCompanionStreamEvent] = []
        if let choices = json["choices"] as? [[String: Any]],
           let first = choices.first,
           let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String,
           !content.isEmpty {
            events.append(.delta(content))
        }

        if let usage = json["usage"] as? [String: Any] {
            let prompt = (usage["prompt_tokens"] as? Int) ?? 0
            let completion = (usage["completion_tokens"] as? Int) ?? 0
            let total = (usage["total_tokens"] as? Int) ?? (prompt + completion)
            if total > 0 || prompt > 0 || completion > 0 {
                // Conservative ballpark estimate (~¥0.003 / 1K input, ~¥0.009 / 1K output for Ark Vision Pro)
                let est = Double(prompt) * 0.000003 + Double(completion) * 0.000009
                events.append(.usage(ExamCompanionUsage(
                    promptTokens: prompt,
                    completionTokens: completion,
                    totalTokens: total,
                    estimatedCostYuan: est
                )))
            }
        }
        return events
    }
}

// MARK: - Ark Direct OpenAI-Compatible SSE Transport

public struct ArkDirectCompanionTransport: ExamCompanionTransport {
    public init() {}

    public func streamReply(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let cleanKey = config.effectiveAPIKey(fallback: apiKey)
                    guard !cleanKey.isEmpty else {
                        throw ExamCompanionError.missingAPIKey
                    }
                    let modelId = config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !modelId.isEmpty else {
                        throw ExamCompanionError.missingVisionModelId
                    }
                    guard let endpoint = config.resolvedChatCompletionsURL else {
                        throw ExamCompanionError.invalidEndpointURL
                    }
                    if endpoint.host?.contains("dashscope.aliyuncs.com") == true,
                       cleanKey.hasPrefix("LTAI") {
                        throw ExamCompanionError.httpStatus(
                            401,
                            "当前填入的是阿里云 AccessKey（LTAI 开头）；百炼多模态接口需使用 sk- 开头的「百炼 API-KEY」（百炼控制台 → API-KEY 管理）。"
                        )
                    }

                    let messages = ExamCompanionPromptBuilder.buildOpenAIMessages(
                        turns: turns,
                        scenario: scenario
                    )
                    var payload: [String: Any] = [
                        "model": modelId,
                        "messages": messages,
                        "stream": true,
                        "stream_options": ["include_usage": true],
                        "temperature": 0.4,
                        "max_tokens": scenario.isGuidedTutor ? 480 : 1024,
                    ]
                    // Keep hybrid-reasoning Ark Seed 1.6 models snappy (<2s TTFT) for interactive kid tutoring
                    if (endpoint.host?.contains("volces.com") == true),
                       modelId.lowercased().contains("seed") {
                        payload["thinking"] = ["type": "disabled"]
                    }
                    let bodyData = try JSONSerialization.data(withJSONObject: payload)

                    var req = URLRequest(url: endpoint)
                    req.httpMethod = "POST"
                    req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    req.httpBody = bodyData

                    let sessionCfg = URLSessionConfiguration.ephemeral
                    sessionCfg.httpShouldSetCookies = false
                    sessionCfg.urlCache = nil
                    sessionCfg.timeoutIntervalForRequest = 45
                    sessionCfg.timeoutIntervalForResource = 120
                    let session = URLSession(configuration: sessionCfg)
                    defer { session.invalidateAndCancel() }

                    let (bytes, response) = try await session.bytes(for: req)
                    guard let http = response as? HTTPURLResponse else {
                        throw ExamCompanionError.networkFailure("未收到有效 HTTP 响应")
                    }
                    guard (200...299).contains(http.statusCode) else {
                        var errSnippet = ""
                        for try await line in bytes.lines {
                            errSnippet += line
                            if errSnippet.count >= 240 { break }
                        }
                        throw ExamCompanionError.httpStatus(http.statusCode, errSnippet)
                    }

                    var emittedFinish = false
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        let events = ExamCompanionSSEParser.parseLine(line)
                        for event in events {
                            if event == .finished { emittedFinish = true }
                            continuation.yield(event)
                        }
                    }
                    if !emittedFinish && !Task.isCancelled {
                        continuation.yield(.finished)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let compErr as ExamCompanionError {
                    continuation.finish(throwing: compErr)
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
