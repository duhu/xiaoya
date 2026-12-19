import Foundation

// MARK: - OpenAI-Compatible SSE Parser (Unit-Testable)

public enum XiaoyaAISSEParser {
    /// Parses a single SSE line. Throws `XiaoyaAIChatError.httpStatus` if the server emits an in-band JSON error frame.
    public static func parseLineOrThrow(_ rawLine: String) throws -> [XiaoyaAIStreamEvent] {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return [] }
        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty { return [] }
        if payload == "[DONE]" { return [.finished] }

        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        if let errMsg = extractErrorMessage(from: json) {
            throw XiaoyaAIChatError.httpStatus(200, errMsg)
        }

        var events: [XiaoyaAIStreamEvent] = []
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
                let serverCost = (usage["estimated_cost_yuan"] as? Double) ?? 0
                events.append(.usage(XiaoyaAIUsage(
                    promptTokens: prompt,
                    completionTokens: completion,
                    totalTokens: total,
                    estimatedCostYuan: max(0, serverCost)
                )))
            }
        }
        return events
    }

    public static func parseLine(_ rawLine: String) -> [XiaoyaAIStreamEvent] {
        (try? parseLineOrThrow(rawLine)) ?? []
    }

    /// Extracts human-readable error messages from OpenAI / DashScope / XiaoyaPlatform JSON error bodies.
    public static func extractErrorMessage(from json: [String: Any]) -> String? {
        if let errObj = json["error"] as? [String: Any],
           let msg = errObj["message"] as? String, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return msg.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let errStr = json["error"] as? String, !errStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return errStr.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let msg = json["message"] as? String,
           json["choices"] == nil,
           !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return msg.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    static func extractErrorSnippet(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = extractErrorMessage(from: json) {
            return msg
        }
        let raw = String(decoding: data.prefix(280), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return raw
    }
}

// MARK: - OpenAI-Compatible Wire Builder (Unit-Testable)

public enum XiaoyaAIWireBuilder {
    public static func encodeMessages(_ messages: [XiaoyaAIMessage]) -> [[String: Any]] {
        messages.map { msg in
            if msg.parts.count == 1, case .text(let text) = msg.parts[0] {
                return ["role": msg.role.rawValue, "content": text]
            }
            let encodedParts: [[String: Any]] = msg.parts.map { part in
                switch part {
                case .text(let text):
                    return ["type": "text", "text": text]
                case .imageJPEG(let data, let detail):
                    var imgObj: [String: Any] = [
                        "url": "data:image/jpeg;base64,\(data.base64EncodedString())"
                    ]
                    if let detail, !detail.isEmpty { imgObj["detail"] = detail }
                    return ["type": "image_url", "image_url": imgObj]
                case .imageURL(let url, let detail):
                    var imgObj: [String: Any] = ["url": url]
                    if let detail, !detail.isEmpty { imgObj["detail"] = detail }
                    return ["type": "image_url", "image_url": imgObj]
                }
            }
            return ["role": msg.role.rawValue, "content": encodedParts]
        }
    }

    public static func buildURLRequest(
        chatRequest: XiaoyaAIChatRequest,
        endpoint: XiaoyaAIEndpointConfig
    ) throws -> URLRequest {
        let url: URL
        let authHeader: String
        let effectiveModelId: String
        let isPlatform: Bool

        switch endpoint {
        case .platformManaged(let chatURL, let authorization, _):
            guard XiaoyaAIHelperEnvironment.isValidHTTPURL(chatURL) else {
                throw XiaoyaAIChatError.missingEndpoint
            }
            let cleanAuth = authorization.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanAuth.isEmpty else { throw XiaoyaAIChatError.missingCredential }
            url = chatURL
            authHeader = cleanAuth
            effectiveModelId = chatRequest.modelId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            isPlatform = true

        case .directOpenAI(let chatURL, let apiKey, let configuredModelId):
            guard XiaoyaAIHelperEnvironment.isValidHTTPURL(chatURL) else {
                throw XiaoyaAIChatError.missingEndpoint
            }
            let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty else { throw XiaoyaAIChatError.missingCredential }
            let chosenModel = (chatRequest.modelId?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? configuredModelId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !chosenModel.isEmpty else { throw XiaoyaAIChatError.missingModelId }
            if chatURL.host?.contains("dashscope.aliyuncs.com") == true,
               cleanKey.hasPrefix("LTAI") {
                throw XiaoyaAIChatError.httpStatus(
                    401,
                    "当前填入的是阿里云 AccessKey（LTAI 开头）；百炼多模态接口需使用 sk- 开头的「百炼 API-KEY」（百炼控制台 → API-KEY 管理）。"
                )
            }
            url = chatURL
            authHeader = "Bearer \(cleanKey)"
            effectiveModelId = chosenModel
            isPlatform = false
        }

        var payload: [String: Any] = [
            "messages": encodeMessages(chatRequest.messages),
            "stream": true,
            "stream_options": ["include_usage": true],
            "temperature": chatRequest.temperature,
            "max_tokens": chatRequest.maxTokens,
        ]
        if !effectiveModelId.isEmpty {
            payload["model"] = effectiveModelId
        }
        if isPlatform {
            payload["capability"] = chatRequest.capability.rawValue
            payload["scenario"] = chatRequest.scenarioId
            if let pid = chatRequest.profileId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
                payload["profileId"] = pid
            }
            if !chatRequest.metadata.isEmpty {
                payload["metadata"] = chatRequest.metadata
            }
        } else if url.host?.contains("volces.com") == true,
                  effectiveModelId.lowercased().contains("seed") {
            // Keep hybrid-reasoning Ark Seed models snappy (<2s TTFT) for interactive tutoring
            payload["thinking"] = ["type": "disabled"]
        }

        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if isPlatform {
            req.setValue(chatRequest.capability.rawValue, forHTTPHeaderField: "X-Xiaoya-Capability")
            req.setValue(chatRequest.scenarioId, forHTTPHeaderField: "X-Xiaoya-Scenario")
            if let pid = chatRequest.profileId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
                req.setValue(pid, forHTTPHeaderField: "X-Xiaoya-Model-Profile")
            }
        }
        req.httpBody = bodyData
        return req
    }
}

/// Refuses all HTTP redirects so Authorization headers and child study images can never be redirected to another origin.
private final class XiaoyaAINoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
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

// MARK: - Concrete OpenAI-Compatible SSE Streaming Transport

public struct XiaoyaAIOpenAIChatTransport: XiaoyaAIChatTransport {
    public let endpoint: XiaoyaAIEndpointConfig
    public let requestTimeoutSeconds: TimeInterval
    public let resourceTimeoutSeconds: TimeInterval
    private let customProtocolClasses: [AnyClass]?

    public init(
        endpoint: XiaoyaAIEndpointConfig,
        requestTimeoutSeconds: TimeInterval = 45,
        resourceTimeoutSeconds: TimeInterval = 120,
        protocolClasses: [AnyClass]? = nil
    ) {
        self.endpoint = endpoint
        self.requestTimeoutSeconds = requestTimeoutSeconds
        self.resourceTimeoutSeconds = resourceTimeoutSeconds
        self.customProtocolClasses = protocolClasses
    }

    public func streamChat(_ request: XiaoyaAIChatRequest) -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
        let endpoint = self.endpoint
        let reqTimeout = self.requestTimeoutSeconds
        let resTimeout = self.resourceTimeoutSeconds
        let customProtocols = self.customProtocolClasses

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try XiaoyaAIWireBuilder.buildURLRequest(
                        chatRequest: request,
                        endpoint: endpoint
                    )
                    let sessionCfg = XiaoyaPlatformHTTP.ephemeralConfiguration(for: urlRequest.url)
                    sessionCfg.httpShouldSetCookies = false
                    sessionCfg.urlCache = nil
                    sessionCfg.timeoutIntervalForRequest = reqTimeout
                    sessionCfg.timeoutIntervalForResource = resTimeout
                    if let customProtocols {
                        sessionCfg.protocolClasses = customProtocols
                    }
                    let delegate = XiaoyaAINoRedirectDelegate()
                    let session = URLSession(configuration: sessionCfg, delegate: delegate, delegateQueue: nil)
                    defer { session.invalidateAndCancel() }

                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else {
                        throw XiaoyaAIChatError.networkFailure("未收到有效 HTTP 响应")
                    }

                    guard (200...299).contains(http.statusCode) else {
                        // Read bounded raw bytes (max 4 KB) so newline-free HTML error pages can never spike memory.
                        var errData = Data()
                        errData.reserveCapacity(512)
                        for try await byte in bytes {
                            errData.append(byte)
                            if errData.count >= 4096 { break }
                        }
                        let errSnippet = XiaoyaAISSEParser.extractErrorSnippet(from: errData)
                        if endpoint.isPlatformManaged {
                            let isDeployedRoute = http.value(forHTTPHeaderField: "X-Xiaoya-Route") == "chat-completions"
                            if http.statusCode == 501 || (http.statusCode == 404 && !isDeployedRoute) {
                                throw XiaoyaAIChatError.platformEndpointNotDeployed
                            }
                            if http.statusCode == 401 {
                                throw XiaoyaAIChatError.deviceAuthRequired(errSnippet)
                            }
                        }
                        throw XiaoyaAIChatError.httpStatus(http.statusCode, errSnippet)
                    }

                    // Handle non-streaming application/json 200 responses (some gateways emit {"error":...} or single-shot choices)
                    let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
                    if contentType.contains("application/json") {
                        var jsonData = Data()
                        for try await byte in bytes {
                            jsonData.append(byte)
                            if jsonData.count >= 262_144 { break }
                        }
                        if let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                            if let errMsg = XiaoyaAISSEParser.extractErrorMessage(from: json) {
                                throw XiaoyaAIChatError.httpStatus(200, errMsg)
                            }
                            if let choices = json["choices"] as? [[String: Any]],
                               let first = choices.first,
                               let msg = first["message"] as? [String: Any],
                               let content = msg["content"] as? String,
                               !content.isEmpty {
                                continuation.yield(.delta(content))
                            }
                            if let usage = json["usage"] as? [String: Any] {
                                let prompt = (usage["prompt_tokens"] as? Int) ?? 0
                                let completion = (usage["completion_tokens"] as? Int) ?? 0
                                let total = (usage["total_tokens"] as? Int) ?? (prompt + completion)
                                if total > 0 || prompt > 0 || completion > 0 {
                                    let serverCost = (usage["estimated_cost_yuan"] as? Double) ?? 0
                                    continuation.yield(.usage(XiaoyaAIUsage(
                                        promptTokens: prompt,
                                        completionTokens: completion,
                                        totalTokens: total,
                                        estimatedCostYuan: max(0, serverCost)
                                    )))
                                }
                            }
                            continuation.yield(.finished)
                            continuation.finish()
                            return
                        }
                    }

                    var emittedFinish = false
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        let events = try XiaoyaAISSEParser.parseLineOrThrow(line)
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
                } catch let urlErr as URLError where urlErr.code == .cancelled || Task.isCancelled {
                    continuation.finish()
                } catch let aiErr as XiaoyaAIChatError {
                    continuation.finish(throwing: aiErr)
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: XiaoyaAIChatError.networkFailure(error.localizedDescription))
                    }
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

// MARK: - Dual-Channel Routing Transport (Platform Managed -> Transparent Direct Fallback)

/// Routes requests to `XiaoyaPlatform` managed proxy first when enabled and available,
/// transparently falling back to a local OpenAI-compatible direct endpoint when:
/// - the platform endpoint is not yet deployed (`404`/`501`), OR
/// - the platform host is unreachable / timed out before emitting any bytes (e.g., outside home LAN or macOS Local Network blocked).
/// Never masks `401` device auth revocation.
public struct XiaoyaAIRoutingChatTransport: XiaoyaAIChatTransport {
    public typealias TransportFactory = @Sendable (XiaoyaAIEndpointConfig) -> any XiaoyaAIChatTransport

    public let platformEndpoint: XiaoyaAIEndpointConfig?
    public let directEndpoint: XiaoyaAIEndpointConfig?
    public let preferPlatform: Bool
    public let onRouteSelected: (@Sendable (XiaoyaAIRouteOrigin) -> Void)?
    private let makeTransport: TransportFactory

    public init(
        platformEndpoint: XiaoyaAIEndpointConfig?,
        directEndpoint: XiaoyaAIEndpointConfig?,
        preferPlatform: Bool = true,
        onRouteSelected: (@Sendable (XiaoyaAIRouteOrigin) -> Void)? = nil,
        transportFactory: TransportFactory? = nil
    ) {
        self.platformEndpoint = platformEndpoint
        self.directEndpoint = directEndpoint
        self.preferPlatform = preferPlatform
        self.onRouteSelected = onRouteSelected
        let hasFallback = (directEndpoint != nil)
        self.makeTransport = transportFactory ?? { ep in
            // Use a 15s request timeout on platformManaged when a direct fallback is ready: enough for multimodal VLM TTFT while failing over quickly on LAN drops
            let reqTimeout: TimeInterval = (ep.isPlatformManaged && hasFallback) ? 15 : 45
            return XiaoyaAIOpenAIChatTransport(endpoint: ep, requestTimeoutSeconds: reqTimeout)
        }
    }

    public func streamChat(_ request: XiaoyaAIChatRequest) -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
        let platformEndpoint = self.platformEndpoint
        let directEndpoint = self.directEndpoint
        let preferPlatform = self.preferPlatform
        let onRouteSelected = self.onRouteSelected
        let makeTransport = self.makeTransport

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    if preferPlatform, let platformEndpoint {
                        onRouteSelected?(.platformManaged)
                        var emittedAny = false
                        do {
                            for try await event in makeTransport(platformEndpoint).streamChat(request) {
                                if Task.isCancelled { break }
                                emittedAny = true
                                continuation.yield(event)
                            }
                            continuation.finish()
                            return
                        } catch let aiErr as XiaoyaAIChatError {
                            let shouldFallback: Bool
                            switch aiErr {
                            case .platformEndpointNotDeployed, .networkFailure:
                                shouldFallback = !emittedAny && (directEndpoint != nil)
                            default:
                                shouldFallback = false
                            }
                            guard shouldFallback, let directEndpoint else {
                                throw aiErr
                            }
                            onRouteSelected?(.fallbackDirectOpenAI)
                            for try await event in makeTransport(directEndpoint).streamChat(request) {
                                if Task.isCancelled { break }
                                continuation.yield(event)
                            }
                            continuation.finish()
                            return
                        }
                    }

                    guard let directEndpoint else {
                        if let platformEndpoint {
                            onRouteSelected?(.platformManaged)
                            for try await event in makeTransport(platformEndpoint).streamChat(request) {
                                if Task.isCancelled { break }
                                continuation.yield(event)
                            }
                            continuation.finish()
                            return
                        }
                        throw XiaoyaAIChatError.missingCredential
                    }

                    onRouteSelected?(.directOpenAI)
                    for try await event in makeTransport(directEndpoint).streamChat(request) {
                        if Task.isCancelled { break }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
