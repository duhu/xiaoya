import Foundation

public enum JSONValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let num = try? container.decode(Double.self) {
            self = .number(num)
        } else if let str = try? container.decode(String.self) {
            self = .string(str)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid JSONValue")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(v): try container.encode(v)
        case let .number(v): try container.encode(v)
        case let .string(v): try container.encode(v)
        case let .array(v): try container.encode(v)
        case let .object(v): try container.encode(v)
        }
    }

    public var stringValue: String? {
        if case let .string(s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        guard case let .number(n) = self, n.isFinite, n.rounded() == n else {
            return nil
        }
        return Int(exactly: n)
    }

    public var objectValue: [String: JSONValue]? {
        if case let .object(o) = self { return o }
        return nil
    }
}

public enum BridgeErrorCode: String, Sendable, Codable, Equatable {
    case badRequest = "BAD_REQUEST"
    case unsupportedVersion = "UNSUPPORTED_VERSION"
    case forbidden = "FORBIDDEN"
    case staleSession = "STALE_SESSION"
    case rateLimited = "RATE_LIMITED"
    case payloadTooLarge = "PAYLOAD_TOO_LARGE"
    case notFound = "NOT_FOUND"
    case unavailable = "UNAVAILABLE"
    case internalError = "INTERNAL_ERROR"
}

public struct BridgeRequest: Sendable, Codable, Equatable {
    public let v: Int
    public let requestId: String
    public let method: String
    public let params: [String: JSONValue]

    public init(v: Int = 1, requestId: String, method: String, params: [String: JSONValue] = [:]) {
        self.v = v
        self.requestId = requestId
        self.method = method
        self.params = params
    }
}

public struct BridgeErrorPayload: Sendable, Codable, Equatable {
    public let code: BridgeErrorCode
    public let message: String?

    public init(code: BridgeErrorCode, message: String? = nil) {
        self.code = code
        self.message = message
    }
}

public struct BridgeReply: Sendable, Codable, Equatable {
    public let requestId: String
    public let ok: Bool
    public let result: JSONValue?
    public let error: BridgeErrorPayload?

    public static func success(requestId: String, result: JSONValue) -> BridgeReply {
        BridgeReply(requestId: requestId, ok: true, result: result, error: nil)
    }

    public static func failure(
        requestId: String,
        code: BridgeErrorCode,
        message: String? = nil
    ) -> BridgeReply {
        BridgeReply(requestId: requestId, ok: false, result: nil, error: .init(code: code, message: message))
    }
}

public struct BridgeCallContext: Sendable, Equatable {
    public let containerKind: ContainerKind
    public let isMainFrame: Bool
    public let originScheme: String
    public let originHost: String
    public let epoch: UInt64
    public let payloadByteCount: Int

    public init(
        containerKind: ContainerKind,
        isMainFrame: Bool,
        originScheme: String,
        originHost: String,
        epoch: UInt64,
        payloadByteCount: Int
    ) {
        self.containerKind = containerKind
        self.isMainFrame = isMainFrame
        self.originScheme = originScheme
        self.originHost = originHost
        self.epoch = epoch
        self.payloadByteCount = payloadByteCount
    }
}

public protocol BridgeServiceDelegate: Sendable {
    func launcherStatusPayload() async -> JSONValue
    func learningContextPayload(for session: ActiveAppSession) async -> JSONValue
    func saveProgress(
        for session: ActiveAppSession,
        checkpoint: [String: JSONValue],
        clientRevision: Int
    ) async throws -> (savedRevision: Int, synced: Bool)
    func finishTask(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> String
}

public struct RateLimitRule: Sendable {
    public let maxRequests: Int
    public let windowSeconds: TimeInterval

    public init(maxRequests: Int, windowSeconds: TimeInterval) {
        self.maxRequests = maxRequests
        self.windowSeconds = windowSeconds
    }
}

public actor BridgeRouter {
    private let coordinator: AppSessionCoordinator
    private let registry: AppRegistry
    private let delegate: any BridgeServiceDelegate
    private let clock: any ClockProviding
    private var rateHistory: [String: [Date]] = [:]
    private var taskCompletionByEpoch: [UInt64: Task<String, any Error>] = [:]

    private static let rateRules: [String: RateLimitRule] = [
        "launcher.getStatus": .init(maxRequests: 5, windowSeconds: 1.0),
        "launcher.openApp": .init(maxRequests: 2, windowSeconds: 1.0),
        "launcher.requestParentUnlock": .init(maxRequests: 1, windowSeconds: 2.0),
        "learning.getContext": .init(maxRequests: 5, windowSeconds: 1.0),
        "learning.saveProgress": .init(maxRequests: 2, windowSeconds: 1.0),
        "learning.finishTask": .init(maxRequests: 2, windowSeconds: 1.0)
    ]

    public init(
        coordinator: AppSessionCoordinator,
        registry: AppRegistry,
        delegate: any BridgeServiceDelegate,
        clock: any ClockProviding = SystemClock()
    ) {
        self.coordinator = coordinator
        self.registry = registry
        self.delegate = delegate
        self.clock = clock
    }

    public func route(
        request: BridgeRequest,
        context: BridgeCallContext
    ) async -> (reply: BridgeReply, effects: [CoordinatorEffect]) {
        // 1. Third-party web containers and subframes are never allowed to call Bridge.
        guard context.containerKind != .thirdPartyWeb, context.isMainFrame else {
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Bridge forbidden"), [])
        }

        // 2. Protocol version and payload size checks.
        guard request.v == XiaoyaCoreInfo.contractVersion else {
            return (.failure(requestId: request.requestId, code: .unsupportedVersion), [])
        }
        guard !request.requestId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (.failure(requestId: request.requestId, code: .badRequest, message: "Missing requestId"), [])
        }
        guard context.payloadByteCount <= XiaoyaCoreInfo.maxBridgePayloadBytes else {
            return (.failure(requestId: request.requestId, code: .payloadTooLarge), [])
        }

        // 3. Rate limit check per (container + epoch + method).
        if let rule = Self.rateRules[request.method] {
            let bucketKey = "\(context.containerKind.rawValue):\(context.epoch):\(request.method)"
            let now = clock.now()
            let cutoff = now.addingTimeInterval(-rule.windowSeconds)
            var timestamps = (rateHistory[bucketKey] ?? []).filter { $0 > cutoff }
            if timestamps.count >= rule.maxRequests {
                rateHistory[bucketKey] = timestamps
                return (.failure(requestId: request.requestId, code: .rateLimited), [])
            }
            timestamps.append(now)
            rateHistory[bucketKey] = timestamps
        }

        // 4. Container-specific origin + session + method dispatch.
        switch context.containerKind {
        case .launcherHome:
            return await routeHomeMethod(request: request, context: context)
        case .controlledApp:
            return await routeControlledAppMethod(request: request, context: context)
        case .thirdPartyWeb:
            return (.failure(requestId: request.requestId, code: .forbidden), [])
        }
    }

    private func routeHomeMethod(
        request: BridgeRequest,
        context: BridgeCallContext
    ) async -> (BridgeReply, [CoordinatorEffect]) {
        guard
            context.originScheme == XiaoyaCoreInfo.launcherScheme,
            context.originHost == XiaoyaCoreInfo.launcherHost
        else {
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Origin mismatch"), [])
        }

        let isValidHome = await coordinator.validateHomeEpoch(context.epoch)
        guard isValidHome else {
            return (.failure(requestId: request.requestId, code: .staleSession), [])
        }

        switch request.method {
        case "launcher.ready":
            let effects = await coordinator.handle(.homeReady(epoch: context.epoch))
            let nowMs = Double(Int64(clock.now().timeIntervalSince1970 * 1000))
            return (.success(requestId: request.requestId, result: .object(["serverTimeMs": .number(nowMs)])), effects)

        case "launcher.getStatus":
            let status = await delegate.launcherStatusPayload()
            return (.success(requestId: request.requestId, result: status), [])

        case "launcher.openApp":
            guard let appId = request.params["appId"]?.stringValue, AppRegistry.isValidAppId(appId) else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid appId"), [])
            }
            guard let app = registry.app(id: appId) else {
                return (.failure(requestId: request.requestId, code: .notFound, message: "Unknown or disabled app"), [])
            }
            let taskId = request.params["taskId"]?.stringValue
            let effects = await coordinator.handle(.openAppRequested(app: app, taskId: taskId))
            return (.success(requestId: request.requestId, result: .object(["accepted": .bool(true)])), effects)

        case "launcher.requestParentUnlock":
            let effects = await coordinator.handle(.parentUnlockRequested)
            return (.success(requestId: request.requestId, result: .object(["presented": .bool(true)])), effects)

        default:
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Method not allowed for home"), [])
        }
    }

    private func routeControlledAppMethod(
        request: BridgeRequest,
        context: BridgeCallContext
    ) async -> (BridgeReply, [CoordinatorEffect]) {
        let isGraceWriteMethod = (request.method == "learning.saveProgress" || request.method == "learning.finishTask")
        let resolvedSession: ActiveAppSession?
        if isGraceWriteMethod {
            resolvedSession = await coordinator.validateWritableAppSession(epoch: context.epoch)
        } else {
            resolvedSession = await coordinator.validateActiveAppSession(epoch: context.epoch)
        }
        guard let session = resolvedSession else {
            return (.failure(requestId: request.requestId, code: .staleSession), [])
        }
        guard
            context.originScheme == XiaoyaCoreInfo.appScheme,
            context.originHost == session.appId
        else {
            return (.failure(requestId: request.requestId, code: .forbidden, message: "App origin mismatch"), [])
        }

        switch request.method {
        case "app.ready":
            guard request.params["sdkVersion"]?.stringValue != nil else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Missing sdkVersion"), [])
            }
            let effects = await coordinator.handle(.appReady(epoch: context.epoch))
            let caps = session.grantedCapabilities.map(\.rawValue).sorted().map(JSONValue.string)
            return (
                .success(
                    requestId: request.requestId,
                    result: .object([
                        "appSessionId": .string(session.appSessionId.uuidString),
                        "grantedCapabilities": .array(caps)
                    ])
                ),
                effects
            )

        case "learning.getContext":
            guard session.grantedCapabilities.contains(.learningContextRead) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability"), [])
            }
            let payload = await delegate.learningContextPayload(for: session)
            return (.success(requestId: request.requestId, result: payload), [])

        case "learning.saveProgress":
            guard session.grantedCapabilities.contains(.learningProgressWrite) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability"), [])
            }
            guard
                let checkpoint = request.params["checkpoint"]?.objectValue,
                let clientRevision = request.params["clientRevision"]?.intValue,
                clientRevision >= 0
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid progress params"), [])
            }
            guard await coordinator.validateWritableAppSession(epoch: session.epoch, consumeCloseGrace: true) != nil else {
                return (.failure(requestId: request.requestId, code: .staleSession), [])
            }
            do {
                let res = try await delegate.saveProgress(
                    for: session,
                    checkpoint: checkpoint,
                    clientRevision: clientRevision
                )
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "savedRevision": .number(Double(res.savedRevision)),
                            "synced": .bool(res.synced)
                        ])
                    ),
                    []
                )
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Save failed"), [])
            }

        case "learning.finishTask":
            guard session.grantedCapabilities.contains(.learningTaskComplete) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability"), [])
            }
            guard
                let summary = request.params["summary"]?.objectValue,
                let durationSec = request.params["durationSec"]?.intValue,
                durationSec >= 0
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid finishTask params"), [])
            }
            guard await coordinator.validateWritableAppSession(epoch: session.epoch, consumeCloseGrace: true) != nil else {
                return (.failure(requestId: request.requestId, code: .staleSession), [])
            }
            do {
                let eventId = try await recordCompletion(for: session, summary: summary, durationSec: durationSec)
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "eventId": .string(eventId),
                            "recorded": .bool(true)
                        ])
                    ),
                    []
                )
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Finish failed"), [])
            }

        default:
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Method not allowed for app"), [])
        }
    }

    private func recordCompletion(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> String {
        if let existing = taskCompletionByEpoch[session.epoch] {
            return try await existing.value
        }
        let task = Task {
            do {
                return try await delegate.finishTask(for: session, summary: summary, durationSec: durationSec)
            } catch {
                taskCompletionByEpoch.removeValue(forKey: session.epoch)
                throw error
            }
        }
        taskCompletionByEpoch[session.epoch] = task
        return try await task.value
    }
}
