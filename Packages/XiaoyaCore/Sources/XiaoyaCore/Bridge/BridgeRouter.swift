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
    case conflict = "CONFLICT"
    case unavailable = "UNAVAILABLE"
    case internalError = "INTERNAL_ERROR"
}

public struct BridgeRequest: Sendable, Codable, Equatable {
    public let v: Int
    public let requestId: String
    public let method: String
    public let params: [String: JSONValue]

    public init(
        v: Int = XiaoyaCoreInfo.bridgeProtocolVersion,
        requestId: String,
        method: String,
        params: [String: JSONValue] = [:]
    ) {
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

public enum StudyProgressOperation: String, Sendable {
    case read, save, sync

    public static let appIDs: Set<String> = ["homework-2", "vocab-trainer", "chinese-dictation"]
}

public enum NativeDockCommand: Equatable, Sendable {
    case list
    case add
    case remove(UUID)
    case open(UUID)
    case enableWindowTracking
}

public protocol BridgeServiceDelegate: Sendable {
    func launcherStatusPayload() async -> JSONValue
    func desktopPayload() async -> JSONValue
    func saveDesktop(layout: DesktopLayout) async throws -> DesktopLayout
    func saveDesktop(layout: DesktopLayout, dock: DesktopDockConfig?, baseETag: String?) async throws -> JSONValue
    func setDesktopEditing(_ editing: Bool, baseETag: String?) async throws
    func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue
    func pickWallpaper() async throws -> PickedWallpaperAsset?
    func discardStagedWallpapers(assetIds: [String]?) async -> Int
    func toggleTask(taskId: String, completed: Bool) async throws -> String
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
    func appDocumentPayload(for session: ActiveAppSession) async throws -> JSONValue
    func updateStudyProgress(
        for session: ActiveAppSession, operation: StudyProgressOperation, scope: String?, entries: [JSONValue], completionId: String?
    ) async throws -> JSONValue
    func syncStudyProgress(for session: ActiveAppSession, scope: String?, entries: [JSONValue]) async throws -> JSONValue
    func saveAppDocument(
        for session: ActiveAppSession,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult
    func publishAppSummary(
        for session: ActiveAppSession,
        summary: AppSummaryInput?
    ) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64)
    func petStatePayload() async -> JSONValue
    func growthSummaryPayload() async -> JSONValue
    func focusStatePayload() async -> JSONValue
}

private struct BridgeStudyProgressUnavailable: Error {}

public extension BridgeServiceDelegate {
    func saveDesktop(layout: DesktopLayout, dock: DesktopDockConfig?, baseETag: String?) async throws -> JSONValue {
        let saved = try await saveDesktop(layout: layout)
        return .object(["saved": .bool(true), "layout": saved.jsonValue])
    }

    func updateStudyProgress(
        for session: ActiveAppSession, operation: StudyProgressOperation, scope: String?, entries: [JSONValue], completionId: String?
    ) async throws -> JSONValue {
        throw BridgeStudyProgressUnavailable()
    }

    func syncStudyProgress(for session: ActiveAppSession, scope: String?, entries: [JSONValue]) async throws -> JSONValue {
        .object(["scope": .null, "synced": .bool(false)])
    }

    func setDesktopEditing(_ editing: Bool, baseETag: String?) async throws {}

    func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
        .object(["available": .bool(false)])
    }

    func petStatePayload() async -> JSONValue {
        .object([
            "visible": .bool(true),
            "mode": .string("rest"),
            "bondLevel": .number(1),
            "bondTitle": .string("暖心小伴"),
            "scarfId": .string("classic"),
            "accessory": .string("none")
        ])
    }

    func growthSummaryPayload() async -> JSONValue {
        .object([
            "starBalance": .number(0),
            "totalEnergy": .number(0),
            "totalSessions": .number(0),
            "totalFocusMinutes": .number(0),
            "streakDays": .number(0),
            "treeCount": .number(1),
            "ripeFruitCount": .number(0)
        ])
    }

    func focusStatePayload() async -> JSONValue {
        .object([
            "active": .bool(false),
            "state": .string("idle"),
            "goal": .string("专注学习"),
            "targetMinutes": .number(25),
            "elapsedSeconds": .number(0),
            "todayRounds": .number(0),
            "todayEnergy": .number(0)
        ])
    }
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
    private var registry: AppRegistry
    private let delegate: any BridgeServiceDelegate
    private let clock: any ClockProviding
    private var rateHistory: [String: [Date]] = [:]
    private var petEventLastAcceptedAt: [String: Date] = [:]
    private var taskCompletionByEpoch: [UInt64: Task<String, any Error>] = [:]
    private var isWallpaperPickerActive: Bool = false

    private static let petEventThrottleSeconds: TimeInterval = 3.0
    private static let maxPetMessageLength: Int = 80

    private static let rateRules: [String: RateLimitRule] = [
        "launcher.getStatus": .init(maxRequests: 5, windowSeconds: 1.0),
        "launcher.openApp": .init(maxRequests: 2, windowSeconds: 1.0),
        "launcher.nativeDock": .init(maxRequests: 6, windowSeconds: 1.0),
        "launcher.requestParentUnlock": .init(maxRequests: 1, windowSeconds: 2.0),
        "launcher.getDesktop": .init(maxRequests: 5, windowSeconds: 1.0),
        "launcher.saveDesktop": .init(maxRequests: 2, windowSeconds: 1.0),
        "launcher.setDesktopEditing": .init(maxRequests: 6, windowSeconds: 1.0),
        "launcher.pickWallpaper": .init(maxRequests: 1, windowSeconds: 2.0),
        "launcher.discardStagedWallpapers": .init(maxRequests: 2, windowSeconds: 1.0),
        "launcher.toggleTask": .init(maxRequests: 6, windowSeconds: 1.0),
        "launcher.syncLiveWidgets": .init(maxRequests: 60, windowSeconds: 1.0),
        "launcher.expandLiveWidget": .init(maxRequests: 2, windowSeconds: 1.0),
        "learning.getContext": .init(maxRequests: 5, windowSeconds: 1.0),
        "learning.saveProgress": .init(maxRequests: 2, windowSeconds: 1.0),
        "learning.finishTask": .init(maxRequests: 2, windowSeconds: 1.0),
        "app.setDesktopActivity": .init(maxRequests: 8, windowSeconds: 1.0),
        "app.getDocument": .init(maxRequests: 5, windowSeconds: 1.0),
        "app.studyProgress": .init(maxRequests: 20, windowSeconds: 1.0),
        "app.syncStudyProgress": .init(maxRequests: 6, windowSeconds: 1.0),
        "app.saveDocument": .init(maxRequests: 4, windowSeconds: 1.0),
        "app.publishSummary": .init(maxRequests: 4, windowSeconds: 1.0),
        "pet.emitEvent": .init(maxRequests: 5, windowSeconds: 1.0),
        "pet.getState": .init(maxRequests: 5, windowSeconds: 1.0),
        "growth.emit": .init(maxRequests: 4, windowSeconds: 1.0),
        "growth.getSummary": .init(maxRequests: 5, windowSeconds: 1.0),
        "focus.getState": .init(maxRequests: 5, windowSeconds: 1.0)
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

    public func updateRegistry(_ newRegistry: AppRegistry) {
        self.registry = newRegistry
    }

    internal var trackedRateBucketCount: Int {
        rateHistory.count
    }

    internal var trackedCompletionCount: Int {
        taskCompletionByEpoch.count
    }

    /// Reclaims per-session rate-limit buckets and completion deduplication entries once a session
    /// has permanently closed (after its close-grace window expires or immediate teardown).
    public func pruneClosedSession(epoch: UInt64) {
        let marker = ":\(epoch):"
        rateHistory = rateHistory.filter { !$0.key.contains(marker) }
        taskCompletionByEpoch.removeValue(forKey: epoch)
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
        guard request.v == XiaoyaCoreInfo.bridgeProtocolVersion else {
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
            return (
                .success(
                    requestId: request.requestId,
                    result: .object([
                        "serverTimeMs": .number(nowMs),
                        "bridgeVersion": .number(Double(XiaoyaCoreInfo.bridgeProtocolVersion))
                    ])
                ),
                effects
            )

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

        case "launcher.nativeDock":
            let command: NativeDockCommand
            switch request.params["action"]?.stringValue {
            case "list": command = .list
            case "add": command = .add
            case "enableWindowTracking": command = .enableWindowTracking
            case let action? where action == "open" || action == "remove":
                guard let value = request.params["id"]?.stringValue, let id = UUID(uuidString: value) else {
                    return (.failure(requestId: request.requestId, code: .badRequest), [])
                }
                command = action == "open" ? .open(id) : .remove(id)
            default:
                return (.failure(requestId: request.requestId, code: .badRequest), [])
            }
            do {
                let result = try await delegate.performNativeDockCommand(command)
                return (.success(requestId: request.requestId, result: result), [])
            } catch let error as DesktopPreferenceError {
                return (.failure(requestId: request.requestId, code: error.bridgeCode, message: error.localizedDescription), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .unavailable, message: error.localizedDescription), [])
            }

        case "launcher.requestParentUnlock":
            let effects = await coordinator.handle(.parentUnlockRequested)
            return (.success(requestId: request.requestId, result: .object(["presented": .bool(true)])), effects)

        case "launcher.getDesktop":
            let payload = await delegate.desktopPayload()
            return (.success(requestId: request.requestId, result: payload), [])

        case "launcher.saveDesktop":
            guard let rawLayout = request.params["layout"], let layout = DesktopLayout.from(json: rawLayout) else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid desktop layout payload"), [])
            }
            do {
                try DesktopLayoutValidator.validate(layout)
                let dock: DesktopDockConfig?
                if let rawDock = request.params["dock"] {
                    guard let parsed = DesktopDockConfig.from(json: rawDock) else {
                        return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid dock payload"), [])
                    }
                    dock = parsed
                } else {
                    dock = nil
                }
                let saved = try await delegate.saveDesktop(
                    layout: layout, dock: dock, baseETag: request.params["baseETag"]?.stringValue
                )
                return (.success(requestId: request.requestId, result: saved), [])
            } catch let error as DesktopPreferenceError {
                return (.failure(requestId: request.requestId, code: error.bridgeCode, message: error.localizedDescription), [])
            } catch let validationError as DesktopLayoutValidationError {
                return (.failure(requestId: request.requestId, code: .badRequest, message: validationError.localizedDescription), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Desktop save failed"), [])
            }

        case "launcher.setDesktopEditing":
            guard case let .bool(editing) = request.params["editing"] else {
                return (.failure(requestId: request.requestId, code: .badRequest), [])
            }
            do {
                try await delegate.setDesktopEditing(editing, baseETag: request.params["baseETag"]?.stringValue)
                return (.success(requestId: request.requestId, result: .object(["editing": .bool(editing)])), [])
            } catch let error as DesktopPreferenceError {
                return (.failure(requestId: request.requestId, code: error.bridgeCode, message: error.localizedDescription), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError), [])
            }

        case "launcher.pickWallpaper":
            guard !isWallpaperPickerActive else {
                return (.failure(requestId: request.requestId, code: .unavailable, message: "Wallpaper picker already active"), [])
            }
            isWallpaperPickerActive = true
            defer { isWallpaperPickerActive = false }
            do {
                let picked = try await delegate.pickWallpaper()
                guard await coordinator.validateHomeEpoch(context.epoch) else {
                    if let picked {
                        _ = await delegate.discardStagedWallpapers(assetIds: [picked.id])
                    }
                    return (.failure(requestId: request.requestId, code: .staleSession), [])
                }
                if let picked {
                    return (
                        .success(
                            requestId: request.requestId,
                            result: .object([
                                "cancelled": .bool(false),
                                "asset": picked.jsonValue
                            ])
                        ),
                        []
                    )
                } else {
                    return (.success(requestId: request.requestId, result: .object(["cancelled": .bool(true)])), [])
                }
            } catch let validationError as DesktopLayoutValidationError {
                return (.failure(requestId: request.requestId, code: .badRequest, message: validationError.localizedDescription), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: error.localizedDescription), [])
            }

        case "launcher.discardStagedWallpapers":
            let assetIds: [String]?
            if let raw = request.params["assetIds"] {
                if case .null = raw {
                    assetIds = nil
                } else if case let .array(items) = raw {
                    var parsed: [String] = []
                    for item in items {
                        guard let id = item.stringValue, DesktopLayoutValidator.isValidAssetId(id) else {
                            return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid assetId"), [])
                        }
                        parsed.append(id)
                    }
                    assetIds = parsed
                } else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "assetIds must be an array"), [])
                }
            } else {
                assetIds = nil
            }
            let discarded = await delegate.discardStagedWallpapers(assetIds: assetIds)
            return (.success(requestId: request.requestId, result: .object(["discardedCount": .number(Double(discarded))])), [])

        case "launcher.toggleTask":
            guard
                let taskId = request.params["taskId"]?.stringValue,
                !taskId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                case let .bool(completed)? = request.params["completed"]
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "taskId and completed are required"), [])
            }
            do {
                let status = try await delegate.toggleTask(taskId: taskId, completed: completed)
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "taskId": .string(taskId),
                            "status": .string(status)
                        ])
                    ),
                    []
                )
            } catch {
                return (.failure(requestId: request.requestId, code: .notFound, message: "Task not found"), [])
            }

        case "launcher.syncLiveWidgets":
            guard case let .bool(visible)? = request.params["visible"],
                  case let .array(rawSlots)? = request.params["slots"]
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "visible and slots are required"), [])
            }
            var parsedSlots: [EmbeddedWidgetSlotSpec] = []
            var appIds: Set<String> = []
            for item in rawSlots.prefix(DesktopLayout.maxWidgets) {
                if parsedSlots.count == DesktopLayout.maxLiveAppWidgets { break }
                guard let obj = item.objectValue,
                      let widgetId = obj["widgetId"]?.stringValue,
                      DesktopLayoutValidator.isValidWidgetIdentifier(widgetId),
                      let appId = obj["appId"]?.stringValue,
                      let app = registry.app(id: appId),
                      app.supportsDesktopWidget,
                      case let .number(x)? = obj["x"], x.isFinite,
                      case let .number(y)? = obj["y"], y.isFinite,
                      case let .number(width)? = obj["width"], width.isFinite, width >= 0,
                      case let .number(height)? = obj["height"], height.isFinite, height >= 0
                else {
                    continue
                }
                guard appIds.insert(appId).inserted else { continue }
                let radius: Double
                if case let .number(r)? = obj["cornerRadius"], r.isFinite, r >= 0 {
                    radius = r
                } else {
                    radius = 20
                }
                parsedSlots.append(EmbeddedWidgetSlotSpec(
                    widgetId: widgetId,
                    app: app,
                    frame: EmbeddedWidgetFrame(x: x, y: y, width: width, height: height, cornerRadius: radius)
                ))
            }
            let effects = await coordinator.handle(.syncEmbeddedWidgets(visible: visible, slots: parsedSlots))
            let activeIds = await coordinator.activeEmbeddedWidgetIds().map(JSONValue.string)
            return (
                .success(requestId: request.requestId, result: .object(["activeWidgetIds": .array(activeIds)])),
                effects
            )

        case "launcher.expandLiveWidget":
            guard let widgetId = request.params["widgetId"]?.stringValue,
                  DesktopLayoutValidator.isValidWidgetIdentifier(widgetId)
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid widgetId"), [])
            }
            let effects = await coordinator.handle(.expandEmbeddedWidget(widgetId: widgetId))
            guard !effects.isEmpty else {
                return (.failure(requestId: request.requestId, code: .notFound, message: "Live widget not active"), [])
            }
            return (.success(requestId: request.requestId, result: .object(["expanded": .bool(true)])), effects)

        default:
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Method not allowed for home"), [])
        }
    }

    private func routeControlledAppMethod(
        request: BridgeRequest,
        context: BridgeCallContext
    ) async -> (BridgeReply, [CoordinatorEffect]) {
        let isGraceWriteMethod = (
            request.method == "learning.saveProgress" ||
            request.method == "learning.finishTask" ||
            request.method == "app.saveDocument" ||
            request.method == "app.syncStudyProgress" ||
            request.method == "app.studyProgress" ||
            request.method == "app.publishSummary" ||
            request.method == "pet.emitEvent" ||
            request.method == "growth.emit"
        )
        let resolvedSession: ActiveAppSession?
        if request.method == "app.setDesktopActivity" {
            resolvedSession = await coordinator.desktopActivitySession(epoch: context.epoch)
        } else if isGraceWriteMethod {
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
            let nowMs = Double(Int64(clock.now().timeIntervalSince1970 * 1000))
            return (
                .success(
                    requestId: request.requestId,
                    result: .object([
                        "appSessionId": .string(session.appSessionId.uuidString),
                        "grantedCapabilities": .array(caps),
                        "serverTimeMs": .number(nowMs)
                    ])
                ),
                effects
            )

        case "app.setDesktopActivity":
            guard case let .bool(active)? = request.params["active"] else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "active must be a boolean"), [])
            }
            guard let activity = await coordinator.setDesktopActivity(epoch: session.epoch, active: active) else {
                return (.failure(requestId: request.requestId, code: .staleSession), [])
            }
            return (
                .success(requestId: request.requestId, result: .object(["tracked": .bool(activity.tracked)])),
                activity.effects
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
                let (eventId, isFirstRecord) = try await recordCompletion(for: session, summary: summary, durationSec: durationSec)
                var effects: [CoordinatorEffect] = []
                if isFirstRecord {
                    let taskTitle = summary["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let msg: String?
                    if let taskTitle, !taskTitle.isEmpty {
                        msg = "完成「\(String(taskTitle.prefix(24)))」啦！大饼为你鼓掌～"
                    } else {
                        msg = nil
                    }
                    effects.append(.petEvent(PetCompanionEvent(
                        sourceAppId: session.appId,
                        event: .taskCompleted,
                        message: msg,
                        rewardXp: 4,
                        priority: .high
                    )))
                }
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "eventId": .string(eventId),
                            "recorded": .bool(true)
                        ])
                    ),
                    effects
                )
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Finish failed"), [])
            }

        case "app.studyProgress":
            guard session.grantedCapabilities.contains(.appStorageRW),
                  StudyProgressOperation.appIDs.contains(session.appId) else {
                return (.failure(requestId: request.requestId, code: .forbidden), [])
            }
            guard let rawOperation = request.params["operation"]?.stringValue,
                  let operation = StudyProgressOperation(rawValue: rawOperation),
                  case let .array(entries) = request.params["entries"], entries.count <= 40 else {
                return (.failure(requestId: request.requestId, code: .badRequest), [])
            }
            let completionId: String?
            if let value = request.params["completionId"] {
                guard operation == .save, let id = value.stringValue,
                      id.range(of: "^[A-Za-z0-9_-]{1,80}$", options: .regularExpression) != nil else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid completionId"), [])
                }
                completionId = id
            } else {
                completionId = nil
            }
            do {
                let payload = try await delegate.updateStudyProgress(
                    for: session, operation: operation, scope: request.params["scope"]?.stringValue,
                    entries: entries, completionId: completionId
                )
                return (.success(requestId: request.requestId, result: payload), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .unavailable, message: "Study progress unavailable"), [])
            }

        case "app.syncStudyProgress":
            guard session.grantedCapabilities.contains(.appStorageRW),
                  StudyProgressOperation.appIDs.contains(session.appId) else {
                return (.failure(requestId: request.requestId, code: .forbidden), [])
            }
            guard case let .array(entries) = request.params["entries"], entries.count <= 40 else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid study entries"), [])
            }
            do {
                let payload = try await delegate.syncStudyProgress(
                    for: session, scope: request.params["scope"]?.stringValue, entries: entries
                )
                return (.success(requestId: request.requestId, result: payload), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .unavailable, message: "Study progress unavailable"), [])
            }

        case "app.getDocument":
            guard session.grantedCapabilities.contains(.appStorageRW) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability app.storage.rw"), [])
            }
            do {
                let payload = try await delegate.appDocumentPayload(for: session)
                return (.success(requestId: request.requestId, result: payload), [])
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Load document failed"), [])
            }

        case "app.saveDocument":
            guard session.grantedCapabilities.contains(.appStorageRW) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability app.storage.rw"), [])
            }
            guard let document = request.params["document"]?.objectValue else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "document must be a JSON object"), [])
            }
            let expectedRevision: Int?
            if let rawRev = request.params["expectedRevision"] {
                if case .null = rawRev {
                    expectedRevision = nil
                } else if let rev = rawRev.intValue, rev >= 0 {
                    expectedRevision = rev
                } else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "expectedRevision must be a non-negative integer"), [])
                }
            } else {
                expectedRevision = nil
            }

            let summaryUpdate: AppSummaryUpdate
            if let rawSummary = request.params["summary"] {
                guard session.grantedCapabilities.contains(.appSummaryPublish) else {
                    return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability app.summary.publish"), [])
                }
                if case .null = rawSummary {
                    summaryUpdate = .clear
                } else {
                    do {
                        let parsed = try AppSummaryValidator.parseAndValidate(from: rawSummary)
                        summaryUpdate = .upsert(parsed)
                    } catch let err as AppDocumentError {
                        return (.failure(requestId: request.requestId, code: .badRequest, message: err.localizedDescription), [])
                    } catch {
                        return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid summary"), [])
                    }
                }
            } else {
                summaryUpdate = .unchanged
            }

            guard await coordinator.validateWritableAppSession(epoch: session.epoch, consumeCloseGrace: true) != nil else {
                return (.failure(requestId: request.requestId, code: .staleSession), [])
            }

            do {
                let saved = try await delegate.saveAppDocument(
                    for: session,
                    document: document,
                    expectedRevision: expectedRevision,
                    summaryUpdate: summaryUpdate
                )
                var effects: [CoordinatorEffect] = []
                if document["dabingSync"] != nil, let homeEpoch = await coordinator.currentHomeEpoch() {
                    effects.append(.refreshHomeStatus(epoch: homeEpoch))
                }
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "savedRevision": .number(Double(saved.savedRevision)),
                            "updatedAtMs": .number(Double(saved.updatedAtMs)),
                            "summary": saved.summary?.jsonValue ?? .null
                        ])
                    ),
                    effects
                )
            } catch let err as AppDocumentError {
                switch err {
                case .revisionConflict:
                    return (.failure(requestId: request.requestId, code: .conflict, message: err.localizedDescription), [])
                case .invalidSummary:
                    return (.failure(requestId: request.requestId, code: .badRequest, message: err.localizedDescription), [])
                }
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Save document failed"), [])
            }

        case "app.publishSummary":
            guard session.grantedCapabilities.contains(.appSummaryPublish) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability app.summary.publish"), [])
            }
            guard let rawSummary = request.params["summary"] else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "summary param is required"), [])
            }
            let summaryInput: AppSummaryInput?
            if case .null = rawSummary {
                summaryInput = nil
            } else {
                do {
                    summaryInput = try AppSummaryValidator.parseAndValidate(from: rawSummary)
                } catch let err as AppDocumentError {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: err.localizedDescription), [])
                } catch {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid summary"), [])
                }
            }

            guard await coordinator.validateWritableAppSession(epoch: session.epoch, consumeCloseGrace: true) != nil else {
                return (.failure(requestId: request.requestId, code: .staleSession), [])
            }

            do {
                let published = try await delegate.publishAppSummary(for: session, summary: summaryInput)
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "summary": published.summary?.jsonValue ?? .null,
                            "updatedAtMs": .number(Double(published.updatedAtMs))
                        ])
                    ),
                    []
                )
            } catch {
                return (.failure(requestId: request.requestId, code: .internalError, message: "Publish summary failed"), [])
            }

        case "pet.emitEvent":
            guard let rawEvent = request.params["event"]?.stringValue,
                  let petEventType = PetEventType(rawValue: rawEvent)
            else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid pet event type"), [])
            }
            let parsedMessage: String?
            if let rawMessage = request.params["message"] {
                if case .null = rawMessage {
                    parsedMessage = nil
                } else if let s = rawMessage.stringValue {
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    parsedMessage = trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maxPetMessageLength))
                } else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "message must be a string"), [])
                }
            } else {
                parsedMessage = nil
            }
            let parsedRewardXp: Int?
            if let rawXp = request.params["rewardXp"] {
                if case .null = rawXp {
                    parsedRewardXp = nil
                } else if let xp = rawXp.intValue {
                    parsedRewardXp = min(5, max(0, xp))
                } else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "rewardXp must be an integer"), [])
                }
            } else {
                parsedRewardXp = nil
            }
            let parsedPriority: PetEventPriority
            if let rawPriority = request.params["priority"] {
                if case .null = rawPriority {
                    parsedPriority = .normal
                } else if let s = rawPriority.stringValue, let p = PetEventPriority(rawValue: s) {
                    parsedPriority = p
                } else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid priority"), [])
                }
            } else {
                parsedPriority = .normal
            }

            // Throttle per appId (3s window) unless focus lifecycle transition
            let now = clock.now()
            let isFocusTransition = (petEventType == .focusStarted || petEventType == .focusCompleted || petEventType == .focusInterrupted)
            if !isFocusTransition,
               let last = petEventLastAcceptedAt[session.appId],
               now.timeIntervalSince(last) < Self.petEventThrottleSeconds {
                return (
                    .success(
                        requestId: request.requestId,
                        result: .object([
                            "accepted": .bool(false),
                            "throttled": .bool(true)
                        ])
                    ),
                    []
                )
            }
            petEventLastAcceptedAt[session.appId] = now
            let companionEvent = PetCompanionEvent(
                sourceAppId: session.appId,
                event: petEventType,
                message: parsedMessage,
                rewardXp: parsedRewardXp,
                priority: parsedPriority
            )
            return (
                .success(
                    requestId: request.requestId,
                    result: .object([
                        "accepted": .bool(true),
                        "throttled": .bool(false)
                    ])
                ),
                [.petEvent(companionEvent)]
            )

        case "pet.getState":
            let statePayload = await delegate.petStatePayload()
            return (.success(requestId: request.requestId, result: statePayload), [])

        case "growth.emit":
            guard session.grantedCapabilities.contains(.growthEmit) else {
                return (.failure(requestId: request.requestId, code: .forbidden, message: "Missing capability growth.emit"), [])
            }
            let rawKind = request.params["kind"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let kind = (rawKind?.isEmpty == false) ? String(rawKind!.prefix(32)) : "app_growth"
            let minutes = min(180, max(0, request.params["minutes"]?.intValue ?? 0))
            let energy = min(60, max(0, request.params["energy"]?.intValue ?? 0))
            let stars = min(10, max(0, request.params["stars"]?.intValue ?? 0))
            let note: String?
            if let rawNote = request.params["note"]?.stringValue {
                let trimmed = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
                note = trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maxPetMessageLength))
            } else {
                note = nil
            }
            guard minutes > 0 || energy > 0 || stars > 0 else {
                return (.failure(requestId: request.requestId, code: .badRequest, message: "At least one of minutes, energy, or stars must be positive"), [])
            }
            let completionId: String?
            if let value = request.params["completionId"] {
                guard StudyProgressOperation.appIDs.contains(session.appId),
                      let key = value.stringValue,
                      key.range(of: "^[A-Za-z0-9_-]{1,80}$", options: .regularExpression) != nil else {
                    return (.failure(requestId: request.requestId, code: .badRequest, message: "Invalid completionId"), [])
                }
                completionId = key
            } else {
                completionId = nil
            }
            let growthEv = GrowthBridgeEvent(
                sourceAppId: session.appId,
                kind: kind,
                minutes: minutes,
                energy: energy,
                stars: stars,
                note: note,
                completionId: completionId
            )
            return (
                .success(
                    requestId: request.requestId,
                    result: .object([
                        "accepted": .bool(true),
                        "energy": .number(Double(energy)),
                        "stars": .number(Double(stars))
                    ])
                ),
                [.growthEvent(growthEv)]
            )

        case "growth.getSummary":
            let summaryPayload = await delegate.growthSummaryPayload()
            return (.success(requestId: request.requestId, result: summaryPayload), [])

        case "focus.getState":
            let focusPayload = await delegate.focusStatePayload()
            return (.success(requestId: request.requestId, result: focusPayload), [])

        default:
            return (.failure(requestId: request.requestId, code: .forbidden, message: "Method not allowed for app"), [])
        }
    }

    private func recordCompletion(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> (eventId: String, isFirstRecord: Bool) {
        if let existing = taskCompletionByEpoch[session.epoch] {
            return (try await existing.value, false)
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
        return (try await task.value, true)
    }
}
