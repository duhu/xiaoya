import Foundation

public struct MaintenanceRecord: Sendable, Codable, Equatable {
    public let guiSessionId: UInt32
    public let operationId: String
    public let reason: String
    public let enteredAt: Date

    public init(guiSessionId: UInt32, operationId: String, reason: String, enteredAt: Date) {
        self.guiSessionId = guiSessionId
        self.operationId = operationId
        self.reason = reason
        self.enteredAt = enteredAt
    }
}

public enum SupervisorState: String, Sendable, Codable, Equatable {
    case learning
    case maintenance
    case recovering
    case recovery
}

public enum SupervisorEvent: Sendable, Equatable {
    case supervisorStarted(currentGuiSessionId: UInt32, persistedMaintenance: MaintenanceRecord?)
    case launcherReportedReady(launchToken: String)
    case launcherBootTimedOut(launchToken: String)
    case stalledLauncherCouldNotTerminate
    case launcherProcessExited(unexpected: Bool)
    case enterMaintenanceRequested(operationId: String, reason: String, currentGuiSessionId: UInt32)
    case resumeLearningRequested(operationId: String)
    case retryTimerFired
}

public enum SupervisorEffect: Sendable, Equatable {
    case launchMainApp(recoveryMode: Bool)
    case scheduleRetryTimer(delaySeconds: TimeInterval)
    case persistMaintenance(MaintenanceRecord?)
    case notifyAdminInterventionRequired(reason: String)
}

public struct SupervisorStateMachine: Sendable {
    public static let defaultBackoffSeconds: [TimeInterval] = [1.0, 2.0, 4.0]

    public private(set) var state: SupervisorState = .learning
    public private(set) var failureCount: Int = 0
    public private(set) var maintenanceRecord: MaintenanceRecord?
    private let backoffSeconds: [TimeInterval]
    private let clock: any ClockProviding

    public init(
        backoffSeconds: [TimeInterval] = SupervisorStateMachine.defaultBackoffSeconds,
        clock: any ClockProviding = SystemClock()
    ) {
        self.backoffSeconds = backoffSeconds
        self.clock = clock
    }

    @discardableResult
    public mutating func handle(_ event: SupervisorEvent) -> [SupervisorEffect] {
        switch event {
        case let .supervisorStarted(currentGuiSessionId, persisted):
            if let persisted, currentGuiSessionId != 0, persisted.guiSessionId == currentGuiSessionId {
                // Same GUI login session: stay in maintenance without relaunching.
                state = .maintenance
                maintenanceRecord = persisted
                return []
            } else {
                // New login session invalidates stale maintenance records.
                state = .learning
                failureCount = 0
                maintenanceRecord = nil
                var effects: [SupervisorEffect] = []
                if persisted != nil {
                    effects.append(.persistMaintenance(nil))
                }
                effects.append(.launchMainApp(recoveryMode: false))
                return effects
            }

        case .launcherReportedReady:
            if state == .learning || state == .recovering {
                state = .learning
                failureCount = 0
            }
            return []

        case .launcherBootTimedOut:
            guard state == .learning || state == .recovering else { return [] }
            return handleLauncherFailure(reason: "Launcher did not report ready before timeout")

        case .stalledLauncherCouldNotTerminate:
            guard state == .recovering || state == .recovery else { return [] }
            state = .recovery
            return [.notifyAdminInterventionRequired(reason: "Timed-out Launcher could not be stopped")]

        case .launcherProcessExited:
            switch state {
            case .maintenance:
                // Expected parent-authorized exit: never relaunch.
                return []
            case .recovery:
                // Already stopped aggressive foreground relaunching.
                return []
            case .learning, .recovering:
                return handleLauncherFailure(reason: "Launcher exited unexpectedly during learning")
            }

        case let .enterMaintenanceRequested(operationId, reason, currentGuiSessionId):
            if state == .maintenance, let existing = maintenanceRecord, existing.operationId == operationId {
                // Idempotent confirmation for retried XPC requests.
                return []
            }
            let record = MaintenanceRecord(
                guiSessionId: currentGuiSessionId,
                operationId: operationId,
                reason: reason,
                enteredAt: clock.now()
            )
            state = .maintenance
            maintenanceRecord = record
            return [.persistMaintenance(record)]

        case .resumeLearningRequested:
            state = .learning
            failureCount = 0
            maintenanceRecord = nil
            return [
                .persistMaintenance(nil),
                .launchMainApp(recoveryMode: false)
            ]

        case .retryTimerFired:
            guard state == .recovering else { return [] }
            return [.launchMainApp(recoveryMode: false)]
        }
    }

    /// Publishes a maintenance transition only after its record is durable.
    public mutating func handle(
        _ event: SupervisorEvent,
        persistMaintenance: (MaintenanceRecord?) throws -> Void
    ) throws -> [SupervisorEffect] {
        var proposed = self
        let effects = proposed.handle(event)
        var remaining: [SupervisorEffect] = []
        for effect in effects {
            if case let .persistMaintenance(record) = effect {
                try persistMaintenance(record)
            } else {
                remaining.append(effect)
            }
        }
        self = proposed
        return remaining
    }

    public func queryMaintenance(operationId: String) -> (isMaintenance: Bool, confirmedOperationId: String?, state: SupervisorState) {
        let confirmed = maintenanceRecord?.operationId
        let matches = state == .maintenance && confirmed == operationId
        return (matches, confirmed, state)
    }

    private mutating func handleLauncherFailure(reason: String) -> [SupervisorEffect] {
        failureCount += 1
        if failureCount <= backoffSeconds.count {
            state = .recovering
            let delay = backoffSeconds[failureCount - 1]
            return [.scheduleRetryTimer(delaySeconds: delay)]
        } else {
            state = .recovery
            return [
                .launchMainApp(recoveryMode: true),
                .notifyAdminInterventionRequired(reason: reason)
            ]
        }
    }
}
