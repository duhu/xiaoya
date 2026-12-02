import Darwin
import Foundation
import XiaoyaCore
import XiaoyaPlatform

/// Coordinates `SupervisorStateMachine`, XPC service listener (with code-signing peer verification),
/// single-instance launcher lifecycle, boot timeout, and backoff retries.
final class SupervisorEngine: NSObject, NSXPCListenerDelegate, XiaoyaSupervisorXPCProtocol, @unchecked Sendable {
    private let serialQueue = DispatchQueue(label: "cn.pang.xiaoya.supervisor.engine")
    private var stateMachine = SupervisorStateMachine()
    private let maintenanceStore: MaintenanceStateFileStore
    private let adminStore: AdminPolicyStore
    private let launcher: ProcessLauncher
    private let guiSessionId: UInt32
    private let requiredTeamId: String?
    private let bootReadyTimeoutSeconds: TimeInterval

    private var listener: NSXPCListener?
    private var currentLaunchToken: String?
    private var bootTimer: DispatchWorkItem?
    private var retryTimer: DispatchWorkItem?

    init(
        appBundleURL: URL,
        maintenanceStore: MaintenanceStateFileStore,
        adminStore: AdminPolicyStore = AdminPolicyStore(),
        requiredTeamId: String? = nil,
        bootReadyTimeoutSeconds: TimeInterval = 15.0
    ) {
        self.maintenanceStore = maintenanceStore
        self.adminStore = adminStore
        self.guiSessionId = GuiSessionIdentifier.currentSessionId()
        self.requiredTeamId = requiredTeamId
        self.bootReadyTimeoutSeconds = bootReadyTimeoutSeconds

        self.launcher = ProcessLauncher(
            appBundleURL: appBundleURL,
            requiredTeamId: requiredTeamId
        )
        super.init()
        self.launcher.setOnLauncherExited { [weak self] in
            self?.handleLauncherExited()
        }
    }

    func start() {
        let listener = NSXPCListener(machServiceName: XiaoyaSupervisorConstants.machServiceName)
        listener.delegate = self
        self.listener = listener
        listener.resume()

        launcher.startObservingTermination()

        serialQueue.async { [weak self] in
            guard let self else { return }
            if self.adminStore.hasAdminMaintenanceOverride() {
                NSLog("[XiaoyaSupervisor] Admin maintenance-override.json detected; pausing supervision.")
                let effects = self.stateMachine.handle(.enterMaintenanceRequested(
                    operationId: "admin-override",
                    reason: "admin_override_file",
                    currentGuiSessionId: self.guiSessionId
                ))
                self.execute(effects: effects)
                return
            }

            let persisted = self.maintenanceStore.load()
            let effects = self.stateMachine.handle(.supervisorStarted(
                currentGuiSessionId: self.guiSessionId,
                persistedMaintenance: persisted
            ))
            self.execute(effects: effects)
        }
    }

    func stop() {
        launcher.stopObservingTermination()
        listener?.invalidate()
        serialQueue.sync {
            bootTimer?.cancel()
            retryTimer?.cancel()
        }
    }

    // MARK: - NSXPCListenerDelegate

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        // 1. Must be same GUI user UID.
        guard newConnection.effectiveUserIdentifier == getuid() else {
            NSLog("[XiaoyaSupervisor] Rejected XPC connection from mismatched UID %u", newConnection.effectiveUserIdentifier)
            return false
        }

        // 2. Enforce kernel-verified audit_token code signing requirement via public Foundation API.
        let req = CodeSignVerifier.xpcRequirementString(
            bundleIdentifier: XiaoyaSupervisorConstants.launcherBundleId,
            teamIdentifier: requiredTeamId
        )
        newConnection.setCodeSigningRequirement(req)
        newConnection.exportedInterface = NSXPCInterface(with: XiaoyaSupervisorXPCProtocol.self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    // MARK: - XiaoyaSupervisorXPCProtocol

    func reportLauncherReady(
        launchToken: String,
        reply: @escaping (_ ok: Bool, _ errorCode: String?) -> Void
    ) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, "UNAVAILABLE")
                return
            }
            // Accept matching launchToken or initial ready when launcher was started externally.
            if let expected = self.currentLaunchToken, !launchToken.isEmpty, launchToken != expected {
                reply(false, "STALE_LAUNCH_TOKEN")
                return
            }
            self.bootTimer?.cancel()
            self.bootTimer = nil
            let effects = self.stateMachine.handle(.launcherReportedReady(launchToken: launchToken))
            self.execute(effects: effects)
            reply(true, nil)
        }
    }

    func requestEnterMaintenance(
        operationId: String,
        reason: String,
        reply: @escaping (_ confirmed: Bool, _ state: String, _ errorCode: String?) -> Void
    ) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, "unknown", "UNAVAILABLE")
                return
            }
            guard !operationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                reply(false, self.stateMachine.state.rawValue, "BAD_REQUEST")
                return
            }
            self.bootTimer?.cancel()
            self.retryTimer?.cancel()
            let effects = self.stateMachine.handle(.enterMaintenanceRequested(
                operationId: operationId,
                reason: reason,
                currentGuiSessionId: self.guiSessionId
            ))
            self.execute(effects: effects)
            reply(true, self.stateMachine.state.rawValue, nil)
        }
    }

    func queryMaintenanceStatus(
        operationId: String,
        reply: @escaping (_ isMaintenance: Bool, _ confirmedOperationId: String?, _ state: String) -> Void
    ) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, nil, "unknown")
                return
            }
            let status = self.stateMachine.queryMaintenance(operationId: operationId)
            reply(status.isMaintenance, status.confirmedOperationId, status.state.rawValue)
        }
    }

    func requestResumeLearning(
        operationId: String,
        reply: @escaping (_ confirmed: Bool, _ errorCode: String?) -> Void
    ) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, "UNAVAILABLE")
                return
            }
            let effects = self.stateMachine.handle(.resumeLearningRequested(operationId: operationId))
            self.execute(effects: effects)
            reply(true, nil)
        }
    }

    func getDiagnostics(reply: @escaping (_ jsonUTF8: Data) -> Void) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(Data("{}".utf8))
                return
            }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            let dto = SupervisorDiagnosticsDTO(
                state: self.stateMachine.state.rawValue,
                failureCount: self.stateMachine.failureCount,
                guiSessionId: self.guiSessionId,
                launcherInstalledPath: self.launcher.appBundleURL.path,
                maintenanceOperationId: self.stateMachine.maintenanceRecord?.operationId,
                updatedAt: iso.string(from: Date())
            )
            let data = (try? JSONEncoder().encode(dto)) ?? Data("{}".utf8)
            reply(data)
        }
    }

    // MARK: - Internal Lifecycle

    private func handleLauncherExited() {
        serialQueue.async { [weak self] in
            guard let self else { return }
            self.bootTimer?.cancel()
            self.bootTimer = nil
            if self.adminStore.hasAdminMaintenanceOverride() {
                return
            }
            let effects = self.stateMachine.handle(.launcherProcessExited(unexpected: true))
            self.execute(effects: effects)
        }
    }

    private func execute(effects: [SupervisorEffect]) {
        for effect in effects {
            switch effect {
            case let .persistMaintenance(record):
                do {
                    try maintenanceStore.save(record)
                } catch {
                    NSLog("[XiaoyaSupervisor] Failed to persist maintenance record: %@", error.localizedDescription)
                }

            case let .launchMainApp(recoveryMode):
                guard !adminStore.hasAdminMaintenanceOverride() else { continue }
                let token = UUID().uuidString
                currentLaunchToken = token
                scheduleBootTimeout(token: token)
                launcher.launch(launchToken: token, recoveryMode: recoveryMode) { [weak self] ok, errMsg in
                    guard let self, !ok else { return }
                    NSLog("[XiaoyaSupervisor] Failed to launch XiaoyaLauncher: %@", errMsg ?? "unknown")
                    self.serialQueue.async {
                        self.bootTimer?.cancel()
                        let next = self.stateMachine.handle(.launcherBootTimedOut(launchToken: token))
                        self.execute(effects: next)
                    }
                }

            case let .scheduleRetryTimer(delaySeconds):
                retryTimer?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    let next = self.stateMachine.handle(.retryTimerFired)
                    self.execute(effects: next)
                }
                retryTimer = work
                serialQueue.asyncAfter(deadline: .now() + delaySeconds, execute: work)

            case let .notifyAdminInterventionRequired(reason):
                NSLog("[XiaoyaSupervisor] RECOVERY MODE: repeated launcher failures (%@). Switch to administrator account to repair or roll back.", reason)
            }
        }
    }

    private func scheduleBootTimeout(token: String) {
        bootTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentLaunchToken == token else { return }
            let next = self.stateMachine.handle(.launcherBootTimedOut(launchToken: token))
            self.execute(effects: next)
        }
        bootTimer = work
        serialQueue.asyncAfter(deadline: .now() + bootReadyTimeoutSeconds, execute: work)
    }
}
