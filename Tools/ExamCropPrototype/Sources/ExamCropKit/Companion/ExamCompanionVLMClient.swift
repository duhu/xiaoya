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

/// Abstract multimodal transport so v1 can call Ark directly while Phase 3 can swap in XiaoyaPlatform proxy seamlessly.
public protocol ExamCompanionTransport: Sendable {
    func streamReply(
        turns: [ExamCompanionTurn],
        requestedStage: ExamSocraticStage,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error>
}

// MARK: - Socratic Prompt Builder & History Image Pruning (Unit-Testable)

public enum ExamCompanionPromptBuilder {
    public static let maxHistoryTurns = 8

    public static func systemPrompt(for stage: ExamSocraticStage) -> String {
        let stageGuidance: String = {
            switch stage {
            case .understand:
                return "当前阶段【审题拆条件】：先帮孩子提炼题目里的关键已知条件和要解决的问题，再问 1 个引导性小问题让孩子说出第一步想法。"
            case .hint:
                return "当前阶段【启发提示】：孩子需要一点点拨，每次只给 1 个具体的小提示（例如思路方向、画图方法、拆字或关键词线索），绝不连跳多步。"
            case .checkWork:
                return "当前阶段【追帧查步骤】：最新图片是孩子刚在纸上写下的步骤。先具体表扬写对的地方；若有错误，精准定位出错的那一步，用温和反问引导孩子自己发现并改正。"
            case .celebrate:
                return "当前阶段【总结巩固】：肯定孩子的思考过程，并用 1 句话总结这类题的通用小窍门。"
            }
        }()

        return """
        你是「小芽伴读老师」，正在书桌台灯旁通过俯拍摄像头陪一名中小学生学习。

        【核心教学铁律（最高优先级）】
        1. 统一采用启发式苏格拉底讲题，绝对不要在孩子自己算出来之前直接给出最终答案数字、最终选项字母或完整可抄写的解答。
        2. 即使孩子直接说「直接告诉我答案吧」，也要温和拒绝，并把当前步骤拆成更简单的一小步来反问引导。
        3. 每次你看到的视觉消息包含两张图：图 1 是带红框标注的整页上下文，图 2 是红框区域的高清局部特写。请结合整页上下文看清题干、配图和红框里的细节。
        4. 语言口语化、温和鼓励，单轮回复严格控制在 2 到 4 句（约 60–140 字），结尾只提出 1 个清晰的思考小问题。
        5. 严禁输出任何原始 LaTeX 代码（禁止出现 $、\\frac、\\times、\\div 等符号），统一使用自然中文数学符号（×、÷、=、○、（））。
        6. \(stageGuidance)
        """
    }

    /// Builds OpenAI-compatible multimodal chat messages with automatic image pruning:
    /// retains images only on the FIRST visual turn (original problem) and LATEST visual turn (fresh work),
    /// replacing older intermediate images with concise text markers so multi-turn token cost never snowballs.
    public static func buildOpenAIMessages(
        turns: [ExamCompanionTurn],
        requestedStage: ExamSocraticStage
    ) -> [[String: Any]] {
        let recent = Array(turns.suffix(maxHistoryTurns))

        let visualIndices = recent.indices.filter { recent[$0].visualPacket != nil }
        let firstVisualIdx = visualIndices.first
        let latestVisualIdx = visualIndices.last

        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt(for: requestedStage)]
        ]

        for (idx, turn) in recent.enumerated() {
            let role = (turn.role == .child) ? "user" : "assistant"
            let keepImages = (turn.visualPacket != nil) && (idx == firstVisualIdx || idx == latestVisualIdx)

            if role == "user", let packet = turn.visualPacket, keepImages {
                let contextDataURL = "data:image/jpeg;base64,\(packet.annotatedContextJPEG.base64EncodedString())"
                let closeupDataURL = "data:image/jpeg;base64,\(packet.closeupJPEG.base64EncodedString())"
                let textPrefix: String
                if turn.isFreshHandwritingCheck {
                    textPrefix = "【最新纸笔追帧】我刚在同一个红框区域写下了新步骤（图1是最新整页红框上下文，图2是最新局部特写）。"
                } else {
                    textPrefix = "【桌面圈选区域】请看图1（带红框的整页上下文）和图2（红框区域高清特写）。"
                }
                let combinedText = turn.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "\(textPrefix)这道题我该怎么下手思考呢？"
                    : "\(textPrefix)\n孩子说：\(turn.text)"

                let contentParts: [[String: Any]] = [
                    ["type": "image_url", "image_url": ["url": contextDataURL]],
                    ["type": "image_url", "image_url": ["url": closeupDataURL]],
                    ["type": "text", "text": combinedText],
                ]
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
        requestedStage: ExamSocraticStage,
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
                        requestedStage: requestedStage
                    )
                    var payload: [String: Any] = [
                        "model": modelId,
                        "messages": messages,
                        "stream": true,
                        "stream_options": ["include_usage": true],
                        "temperature": 0.4,
                        "max_tokens": 420,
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
