import Darwin
import Foundation
import XiaoyaCore
import XiaoyaPlatform

/// Serializes launch attempts, XPC replies and the supervisor state machine.
final class SupervisorEngine: NSObject, NSXPCListenerDelegate, XiaoyaSupervisorXPCProtocol, @unchecked Sendable {
    private struct LaunchAttempt {
        let token: String
        let recoveryMode: Bool
        var pid: pid_t?
        var reportedReadyPID: pid_t?
        var attachedExisting = false

        var isReady: Bool { pid != nil && reportedReadyPID == pid }
    }

    private let serialQueue = DispatchQueue(label: "cn.pang.xiaoya.supervisor.engine")
    private var stateMachine = SupervisorStateMachine()
    private let maintenanceStore: MaintenanceStateFileStore
    private let adminStore: AdminPolicyStore
    private let launcher: ProcessLauncher
    private let guiSessionId = GuiSessionIdentifier.currentSessionId()
    private let trust: SigningTrustResolution
    private let bootReadyTimeoutSeconds: TimeInterval

    private var listener: NSXPCListener?
    private var launchAttempt: LaunchAttempt?
    private var stoppingLauncher: (pid: pid_t, deadline: DispatchTime)?
    private var processExitMonitor: (any DispatchSourceProcess)?
    private var bootTimer: DispatchWorkItem?
    private var retryTimer: DispatchWorkItem?
    private var overrideTimer: DispatchSourceTimer?
    private var isAdminOverridePaused = false

    init(
        appBundleURL: URL,
        maintenanceStore: MaintenanceStateFileStore,
        adminStore: AdminPolicyStore = AdminPolicyStore(),
        trust: SigningTrustResolution = CodeSignVerifier.resolvePeerTrust(),
        bootReadyTimeoutSeconds: TimeInterval = 15
    ) {
        self.maintenanceStore = maintenanceStore
        self.adminStore = adminStore
        self.trust = trust
        self.bootReadyTimeoutSeconds = bootReadyTimeoutSeconds
        self.launcher = ProcessLauncher(appBundleURL: appBundleURL, trust: trust)
        super.init()
    }

    func start() {
        launcher.startObservingTermination { [weak self] pid in
            self?.handleLauncherExited(pid: pid)
        }
        serialQueue.async { [weak self] in
            guard let self else { return }
            if !self.pauseIfAdminOverrideActive() {
                self.restoreSupervision()
            }
            let timer = DispatchSource.makeTimerSource(queue: self.serialQueue)
            timer.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2), leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.checkAdminOverride() }
            self.overrideTimer = timer
            timer.resume()
        }
        let listener = NSXPCListener(machServiceName: XiaoyaSupervisorConstants.machServiceName)
        listener.delegate = self
        self.listener = listener
        listener.resume()
    }

    func stop() {
        launcher.stopObservingTermination()
        listener?.invalidate()
        serialQueue.sync {
            cancelLaunchTimers()
            processExitMonitor?.cancel()
            processExitMonitor = nil
            overrideTimer?.cancel()
            overrideTimer = nil
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        guard newConnection.effectiveUserIdentifier == getuid() else { return false }
        guard let requirement = CodeSignVerifier.xpcRequirementString(
            bundleIdentifier: XiaoyaSupervisorConstants.launcherBundleId,
            trust: trust
        ) else {
            NSLog("[XiaoyaSupervisor] Refusing XPC connections from an untrusted Release build")
            return false
        }
        newConnection.setCodeSigningRequirement(requirement)
        newConnection.exportedInterface = NSXPCInterface(with: XiaoyaSupervisorXPCProtocol.self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }

    func reportLauncherReady(
        launchToken: String,
        reply: @escaping @Sendable (Bool, String?) -> Void
    ) {
        let senderPID = NSXPCConnection.current()?.processIdentifier
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, "UNAVAILABLE")
                return
            }
            guard var attempt = self.launchAttempt, let senderPID,
                  attempt.pid == nil || attempt.pid == senderPID,
                  attempt.attachedExisting || launchToken == attempt.token
            else {
                reply(false, "STALE_LAUNCH_TOKEN")
                return
            }
            attempt.reportedReadyPID = senderPID
            self.launchAttempt = attempt
            self.updateReadiness(for: attempt)
            reply(true, nil)
        }
    }

    func requestEnterMaintenance(
        operationId: String,
        reason: String,
        reply: @escaping @Sendable (Bool, String, String?) -> Void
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
            guard self.guiSessionId != 0 else {
                reply(false, self.stateMachine.state.rawValue, "GUI_SESSION_UNAVAILABLE")
                return
            }
            do {
                let effects = try self.stateMachine.handle(.enterMaintenanceRequested(
                    operationId: operationId,
                    reason: reason,
                    currentGuiSessionId: self.guiSessionId
                ), persistMaintenance: self.maintenanceStore.save)
                self.cancelLaunchTimers()
                self.execute(effects)
                reply(true, self.stateMachine.state.rawValue, nil)
            } catch {
                NSLog("[XiaoyaSupervisor] Could not persist maintenance state: %@", error.localizedDescription)
                reply(false, self.stateMachine.state.rawValue, "MAINTENANCE_WRITE_FAILED")
            }
        }
    }

    func queryMaintenanceStatus(
        operationId: String,
        reply: @escaping @Sendable (Bool, String?, String) -> Void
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
        reply: @escaping @Sendable (Bool, String?) -> Void
    ) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(false, "UNAVAILABLE")
                return
            }
            guard !self.pauseIfAdminOverrideActive() else {
                reply(false, "ADMIN_OVERRIDE_ACTIVE")
                return
            }
            do {
                let effects = try self.stateMachine.handle(
                    .resumeLearningRequested(operationId: operationId),
                    persistMaintenance: self.maintenanceStore.save
                )
                self.cancelLaunchTimers()
                self.execute(effects)
                reply(true, nil)
            } catch {
                NSLog("[XiaoyaSupervisor] Could not clear maintenance state: %@", error.localizedDescription)
                reply(false, "MAINTENANCE_WRITE_FAILED")
            }
        }
    }

    func getDiagnostics(reply: @escaping @Sendable (Data) -> Void) {
        serialQueue.async { [weak self] in
            guard let self else {
                reply(Data("{}".utf8))
                return
            }
            let dto = SupervisorDiagnosticsDTO(
                state: self.isAdminOverridePaused ? "administrator_paused" : self.stateMachine.state.rawValue,
                failureCount: self.stateMachine.failureCount,
                guiSessionId: self.guiSessionId,
                launcherInstalledPath: self.launcher.appBundleURL.path,
                maintenanceOperationId: self.stateMachine.maintenanceRecord?.operationId,
                updatedAt: ISO8601DateFormatter().string(from: Date())
            )
            reply((try? JSONEncoder().encode(dto)) ?? Data("{}".utf8))
        }
    }

    private func cancelLaunchTimers() {
        bootTimer?.cancel()
        bootTimer = nil
        retryTimer?.cancel()
        retryTimer = nil
    }

    /// Administrator pause is separate from a parent's persisted leave-to-desktop operation.
    private func pauseIfAdminOverrideActive() -> Bool {
        if isAdminOverridePaused { return true }
        guard adminStore.hasAdminMaintenanceOverride() else { return false }
        isAdminOverridePaused = true
        cancelLaunchTimers()
        NSLog("[XiaoyaSupervisor] Administrator paused supervision")
        return true
    }

    private func checkAdminOverride() {
        if adminStore.hasAdminMaintenanceOverride() {
            _ = pauseIfAdminOverrideActive()
        } else if isAdminOverridePaused {
            isAdminOverridePaused = false
            NSLog("[XiaoyaSupervisor] Administrator pause removed")
            restoreSupervision()
        }
    }

    private func restoreSupervision() {
        var record = maintenanceStore.load()
        // Earlier builds persisted a synthetic parent operation for the administrator override.
        if record?.operationId == "admin-override", record?.reason == "admin_override_file" {
            persistMaintenance(nil)
            record = nil
        }
        let effects = stateMachine.handle(.supervisorStarted(
            currentGuiSessionId: guiSessionId,
            persistedMaintenance: record
        ))
        execute(effects)
    }

    private func handleLauncherExited(pid: pid_t) {
        serialQueue.async { [weak self] in
            guard let self else { return }
            if self.stoppingLauncher?.pid == pid {
                self.stoppingLauncher = nil
                self.processExitMonitor?.cancel()
                self.processExitMonitor = nil
                return
            }
            guard self.launchAttempt?.pid == pid else { return }
            self.launchAttempt = nil
            self.processExitMonitor?.cancel()
            self.processExitMonitor = nil
            self.bootTimer?.cancel()
            self.bootTimer = nil
            guard !self.pauseIfAdminOverrideActive() else { return }
            self.execute(self.stateMachine.handle(.launcherProcessExited(unexpected: true)))
        }
    }

    private func execute(_ effects: [SupervisorEffect]) {
        for effect in effects {
            switch effect {
            case let .persistMaintenance(record):
                persistMaintenance(record)
            case let .launchMainApp(recoveryMode):
                startLauncher(recoveryMode: recoveryMode)
            case let .scheduleRetryTimer(delay):
                scheduleRetry(after: delay) { engine in
                    engine.execute(engine.stateMachine.handle(.retryTimerFired))
                }
            case let .notifyAdminInterventionRequired(reason):
                NSLog("[XiaoyaSupervisor] RECOVERY MODE: %@. Switch to the administrator account to repair or roll back.", reason)
            }
        }
    }

    private func persistMaintenance(_ record: MaintenanceRecord?) {
        do {
            try maintenanceStore.save(record)
        } catch {
            NSLog("[XiaoyaSupervisor] Could not update obsolete maintenance record: %@", error.localizedDescription)
        }
    }

    private func startLauncher(recoveryMode: Bool) {
        guard !pauseIfAdminOverrideActive(), stateMachine.state != .maintenance else { return }
        if let stoppingLauncher {
            if launcher.isRunning(pid: stoppingLauncher.pid) {
                guard DispatchTime.now() < stoppingLauncher.deadline else {
                    execute(stateMachine.handle(.stalledLauncherCouldNotTerminate))
                    return
                }
                scheduleRetry(after: 0.2) { engine in engine.startLauncher(recoveryMode: recoveryMode) }
                return
            }
            self.stoppingLauncher = nil
        }
        if let existing = launchAttempt {
            if existing.pid == nil { return }  // NSWorkspace's launch is in flight.
            if let pid = existing.pid, launcher.isRunning(pid: pid) {
                updateReadiness(for: existing)
                return
            }
        }
        let token = UUID().uuidString
        launchAttempt = LaunchAttempt(token: token, recoveryMode: recoveryMode)
        launcher.launch(launchToken: token, recoveryMode: recoveryMode) { [weak self] result in
            guard let self else { return }
            self.serialQueue.async { self.finishLaunch(result, token: token) }
        }
    }

    private func finishLaunch(_ result: LauncherStartResult, token: String) {
        guard var attempt = launchAttempt, attempt.token == token else { return }
        switch result {
        case let .attachedExisting(pid):
            attempt.pid = pid
            attempt.attachedExisting = true
            attempt.reportedReadyPID = pid
        case let .launchedNew(pid):
            attempt.pid = pid
        case let .failed(message):
            NSLog("[XiaoyaSupervisor] Launcher startup failed: %@", message)
            launchAttempt = nil
            guard !pauseIfAdminOverrideActive() else { return }
            execute(stateMachine.handle(.launcherBootTimedOut(launchToken: token)))
            return
        }

        // Termination may have arrived before NSWorkspace returned the launched process.
        guard let pid = attempt.pid, launcher.isRunning(pid: pid) else {
            launchAttempt = nil
            guard !pauseIfAdminOverrideActive() else { return }
            execute(stateMachine.handle(.launcherProcessExited(unexpected: true)))
            return
        }
        launchAttempt = attempt
        processExitMonitor?.cancel()
        processExitMonitor = launcher.observeProcessExit(pid: pid, queue: serialQueue) { [weak self] pid in
            self?.handleLauncherExited(pid: pid)
        }
        if !launcher.isRunning(pid: pid) {
            handleLauncherExited(pid: pid)
            return
        }
        updateReadiness(for: attempt)
    }

    private func updateReadiness(for attempt: LaunchAttempt) {
        guard !pauseIfAdminOverrideActive(), stateMachine.state != .maintenance, attempt.pid != nil else { return }
        if attempt.isReady {
            bootTimer?.cancel()
            bootTimer = nil
            execute(stateMachine.handle(.launcherReportedReady(launchToken: attempt.token)))
        } else if !attempt.recoveryMode && bootTimer == nil {
            scheduleBootTimeout(token: attempt.token)
        }
    }

    private func scheduleBootTimeout(token: String) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.pauseIfAdminOverrideActive(),
                  let attempt = self.launchAttempt, attempt.token == token,
                  !attempt.isReady, let pid = attempt.pid
            else { return }
            self.bootTimer = nil
            self.launchAttempt = nil
            // The forced exit is part of this failure, so its notification must not count again.
            self.stoppingLauncher = (pid, .now() + .seconds(3))
            if !self.launcher.terminateRunningLauncher(pid: pid), self.launcher.isRunning(pid: pid) {
                NSLog("[XiaoyaSupervisor] Could not stop timed-out Launcher pid %d", pid)
            }
            self.execute(self.stateMachine.handle(.launcherBootTimedOut(launchToken: token)))
        }
        bootTimer = work
        serialQueue.asyncAfter(deadline: .now() + bootReadyTimeoutSeconds, execute: work)
    }

    private func scheduleRetry(after delay: TimeInterval, action: @escaping @Sendable (SupervisorEngine) -> Void) {
        retryTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.pauseIfAdminOverrideActive() else { return }
            self.retryTimer = nil
            action(self)
        }
        retryTimer = work
        serialQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
