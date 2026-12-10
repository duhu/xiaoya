import Foundation
import ServiceManagement
import XiaoyaCore

public enum LaunchAgentRegistrationState: String, Sendable, Equatable {
    case notRegistered = "not_registered"
    case enabled = "enabled"
    case requiresApproval = "requires_approval"
    case notFound = "not_found"
    case unknown = "unknown"
}

public enum MaintenanceRequestResult: Sendable, Equatable {
    case confirmed(state: String)
    case rejected(errorCode: String)
    case unreachableOrUnknown(message: String)
}

public protocol SupervisorClientProtocol: Sendable {
    func reportLauncherReady(launchToken: String) async -> Bool
    func enterMaintenanceWithConfirmation(operationId: String, reason: String) async -> MaintenanceRequestResult
    func resumeLearning(operationId: String) async -> Bool
    func fetchDiagnostics() async -> SupervisorDiagnosticsDTO?
}

/// Manages `SMAppService.agent` registration status for `XiaoyaSupervisor`.
public struct LaunchAgentServiceManager: Sendable {
    public let plistName: String

    public init(plistName: String = XiaoyaSupervisorConstants.agentPlistName) {
        self.plistName = plistName
    }

    public func status() -> LaunchAgentRegistrationState {
        guard XiaoyaAppEnvironment.allowsSupervisorIntegration else { return .notRegistered }
        let service = SMAppService.agent(plistName: plistName)
        switch service.status {
        case .notRegistered: return .notRegistered
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .unknown
        }
    }

    public func register() throws {
        guard XiaoyaAppEnvironment.allowsSupervisorIntegration else { return }
        let service = SMAppService.agent(plistName: plistName)
        try service.register()
    }

    public func unregister() async throws {
        guard XiaoyaAppEnvironment.allowsSupervisorIntegration else { return }
        let service = SMAppService.agent(plistName: plistName)
        try await service.unregister()
    }

    @MainActor
    public func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// Thread-safe XPC client connecting `XiaoyaLauncher.app` to `XiaoyaSupervisor` via MachService.
public final class SupervisorXPCClient: SupervisorClientProtocol, @unchecked Sendable {
    private let machServiceName: String
    private let trust: SigningTrustResolution
    private let timeoutSeconds: TimeInterval

    public init(
        machServiceName: String = XiaoyaSupervisorConstants.machServiceName,
        trust: SigningTrustResolution = CodeSignVerifier.resolvePeerTrust(),
        timeoutSeconds: TimeInterval = 3.0
    ) {
        self.machServiceName = machServiceName
        self.trust = trust
        self.timeoutSeconds = timeoutSeconds
    }

    private func makeUnresumedConnection() -> NSXPCConnection? {
        guard XiaoyaAppEnvironment.allowsSupervisorIntegration else {
            return nil
        }
        guard let req = CodeSignVerifier.xpcRequirementString(
            bundleIdentifier: XiaoyaSupervisorConstants.supervisorBundleId,
            trust: trust
        ) else {
            NSLog("[XiaoyaLauncher] Refusing XPC connection: untrusted Release signing configuration")
            return nil
        }
        let conn = NSXPCConnection(machServiceName: machServiceName, options: [])
        conn.remoteObjectInterface = NSXPCInterface(with: XiaoyaSupervisorXPCProtocol.self)
        conn.setCodeSigningRequirement(req)
        return conn
    }

    public func reportLauncherReady(launchToken: String) async -> Bool {
        await withXPC(defaultValue: false) { proxy, finish in
            proxy.reportLauncherReady(launchToken: launchToken) { ok, _ in
                finish(ok)
            }
        }
    }

    /// Requests maintenance mode; if XPC times out or drops mid-flight, automatically queries
    /// `queryMaintenanceStatus(operationId:)` once to avoid ambiguous state.
    public func enterMaintenanceWithConfirmation(operationId: String, reason: String) async -> MaintenanceRequestResult {
        let firstAttempt: MaintenanceRequestResult = await withXPC(
            defaultValue: .unreachableOrUnknown(message: "XPC timeout or disconnected")
        ) { proxy, finish in
            proxy.requestEnterMaintenance(operationId: operationId, reason: reason) { confirmed, state, errorCode in
                if confirmed, state == SupervisorState.maintenance.rawValue {
                    finish(.confirmed(state: state))
                } else {
                    finish(.rejected(errorCode: errorCode ?? "REJECTED"))
                }
            }
        }

        if case .unreachableOrUnknown = firstAttempt {
            // Query authoritative status for the same operationId before deciding.
            let queried: MaintenanceRequestResult = await withXPC(
                defaultValue: .unreachableOrUnknown(message: "监督进程未响应状态查询，请重试或切换管理员账户维护。")
            ) { proxy, finish in
                proxy.queryMaintenanceStatus(operationId: operationId) { isMaintenance, confirmedOperationId, state in
                    if isMaintenance, confirmedOperationId == operationId, state == SupervisorState.maintenance.rawValue {
                        finish(.confirmed(state: state))
                    } else {
                        finish(.unreachableOrUnknown(message: "监督进程当前状态为 \(state)，未确认进入维护态。"))
                    }
                }
            }
            return queried
        }

        return firstAttempt
    }

    public func resumeLearning(operationId: String) async -> Bool {
        await withXPC(defaultValue: false) { proxy, finish in
            proxy.requestResumeLearning(operationId: operationId) { confirmed, _ in
                finish(confirmed)
            }
        }
    }

    public func fetchDiagnostics() async -> SupervisorDiagnosticsDTO? {
        await withXPC(defaultValue: nil) { proxy, finish in
            proxy.getDiagnostics { data in
                let dto = try? JSONDecoder().decode(SupervisorDiagnosticsDTO.self, from: data)
                finish(dto)
            }
        }
    }

    private func withXPC<T: Sendable>(
        defaultValue: T,
        operation: @escaping @Sendable (any XiaoyaSupervisorXPCProtocol, @escaping @Sendable (T) -> Void) -> Void
    ) async -> T {
        guard let rawConn = makeUnresumedConnection() else {
            return defaultValue
        }
        nonisolated(unsafe) let conn = rawConn
        let timeout = self.timeoutSeconds

        return await withCheckedContinuation { continuation in
            let stateLock = NSLock()
            nonisolated(unsafe) var finished = false

            let complete: @Sendable (T) -> Void = { value in
                stateLock.lock()
                if finished {
                    stateLock.unlock()
                    return
                }
                finished = true
                stateLock.unlock()
                conn.invalidate()
                continuation.resume(returning: value)
            }

            // Configure handlers strictly BEFORE calling resume() per NSXPCConnection contract.
            conn.invalidationHandler = {
                complete(defaultValue)
            }
            conn.interruptionHandler = {
                complete(defaultValue)
            }
            conn.resume()

            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) {
                complete(defaultValue)
            }

            guard let proxy = conn.remoteObjectProxyWithErrorHandler({ _ in
                complete(defaultValue)
            }) as? any XiaoyaSupervisorXPCProtocol else {
                complete(defaultValue)
                return
            }

            operation(proxy, complete)
        }
    }
}
