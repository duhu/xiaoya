import Foundation

public enum SuspendReason: String, Sendable, Equatable {
    case screenLocked
    case sessionResignedActive
    case systemSleep
    case restBreak
}

public struct ParentAuthGrant: Sendable, Equatable {
    public let grantId: UUID
    public let issuedAt: Date
    public let expiresAt: Date
    public let guiSessionId: UInt32

    public init(
        grantId: UUID = UUID(),
        issuedAt: Date,
        expiresAt: Date,
        guiSessionId: UInt32
    ) {
        self.grantId = grantId
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.guiSessionId = guiSessionId
    }

    public func isValid(at date: Date) -> Bool {
        date < expiresAt
    }
}

public struct RecoveryFailure: Sendable, Equatable {
    public let code: String
    public let summary: String
    public let occurredAt: Date
    public let canRetry: Bool

    public init(code: String, summary: String, occurredAt: Date, canRetry: Bool = true) {
        self.code = code
        self.summary = summary
        self.occurredAt = occurredAt
        self.canRetry = canRetry
    }
}

public enum ReturnTarget: Sendable, Equatable {
    case home(homeEpoch: UInt64)
    case recovery(failure: RecoveryFailure)
}

public enum LifecycleState: Sendable, Equatable {
    case booting(homeEpoch: UInt64, startedAt: Date)
    case home(homeEpoch: UInt64)
    case suspended(previous: ReturnTarget, reason: SuspendReason)
    case parentAuthenticating(returnTo: ReturnTarget)
    case parentConsole(grant: ParentAuthGrant, returnTo: ReturnTarget)
    case enteringMaintenance(operationId: UUID, grant: ParentAuthGrant, returnTo: ReturnTarget)
    case recovery(failure: RecoveryFailure)
}

public enum CoordinatorEvent: Sendable, Equatable {
    case appDidFinishLaunching
    case enterRecoveryMode(failure: RecoveryFailure)
    case homeReady(epoch: UInt64)
    case sessionSuspended(reason: SuspendReason)
    case sessionResumed
    case parentUnlockRequested
    case parentAuthSucceeded(grant: ParentAuthGrant)
    case parentAuthCancelledOrFailed
    case parentGrantExpired(grantId: UUID)
    case parentResumeLearningRequested
    case parentExitToDesktopRequested(operationId: UUID)
    case maintenanceConfirmed(operationId: UUID)
    case maintenanceFailedOrUnknown(operationId: UUID, message: String)
    case recoveryRetryRequested
}

public enum PetEventType: String, Sendable, Codable, Equatable, CaseIterable {
    case focusStarted = "focus.started"
    case focusCompleted = "focus.completed"
    case focusInterrupted = "focus.interrupted"
    case taskCompleted = "task.completed"
    case milestoneAchieved = "milestone.achieved"
    case breakSuggested = "break.suggested"
    case encourage = "encourage"
    case snackReward = "snack.reward"
    case playInvite = "play.invite"
}

public enum PetEventPriority: String, Sendable, Codable, Equatable {
    case low
    case normal
    case high
}

public struct PetCompanionEvent: Sendable, Codable, Equatable {
    public let sourceAppId: String
    public let event: PetEventType
    public let message: String?
    public let rewardXp: Int?
    public let priority: PetEventPriority

    public init(
        sourceAppId: String,
        event: PetEventType,
        message: String? = nil,
        rewardXp: Int? = nil,
        priority: PetEventPriority = .normal
    ) {
        self.sourceAppId = sourceAppId
        self.event = event
        self.message = message
        self.rewardXp = rewardXp
        self.priority = priority
    }
}

public enum CoordinatorEffect: Sendable, Equatable {
    case mountNativeBootScreen
    case mountNativeHome(epoch: UInt64)
    case notifySupervisorReady
    case refreshHomeStatus(epoch: UInt64)
    case showParentAuthSheet
    case showParentConsole(grant: ParentAuthGrant)
    case dismissParentUI
    case requestSupervisorMaintenance(operationId: UUID)
    case restoreSystemUIAndTerminate
    case showNativeRecoveryScreen(failure: RecoveryFailure)
    case reportDiagnostic(code: String, message: String)
}

public actor AppSessionCoordinator {
    public private(set) var state: LifecycleState
    private var nextEpoch: UInt64 = 0
    private var homeNeedsReloadOnReturn: Bool = false
    private let clock: any ClockProviding

    public init(clock: any ClockProviding = SystemClock()) {
        self.clock = clock
        self.state = .booting(homeEpoch: 0, startedAt: clock.now())
    }

    private func allocateEpoch() -> UInt64 {
        nextEpoch &+= 1
        return nextEpoch
    }

    public func currentHomeEpoch() -> UInt64? {
        switch state {
        case let .booting(homeEpoch, _),
             let .home(homeEpoch):
            return homeEpoch
        case let .suspended(prev, _):
            switch prev {
            case let .home(e): return e
            case .recovery: return nil
            }
        case let .parentAuthenticating(ret),
             let .parentConsole(_, ret),
             let .enteringMaintenance(_, _, ret):
            switch ret {
            case let .home(e): return e
            case .recovery: return nil
            }
        case .recovery:
            return nil
        }
    }

    public func validateParentGrant(grantId: UUID) -> Bool {
        guard case let .parentConsole(activeGrant, _) = state else { return false }
        return activeGrant.grantId == grantId && activeGrant.isValid(at: clock.now())
    }

    public func authorizeParentAction(grantId: UUID) -> (allowed: Bool, effects: [CoordinatorEffect]) {
        guard case let .parentConsole(activeGrant, returnTo) = state else {
            return (false, [])
        }
        guard activeGrant.grantId == grantId else {
            return (false, [])
        }
        guard activeGrant.isValid(at: clock.now()) else {
            return (false, restore(returnTo: returnTo, dismissParent: true))
        }
        return (true, [])
    }

    @discardableResult
    public func handle(_ event: CoordinatorEvent) -> [CoordinatorEffect] {
        switch event {
        case .appDidFinishLaunching:
            homeNeedsReloadOnReturn = false
            let epoch = allocateEpoch()
            state = .booting(homeEpoch: epoch, startedAt: clock.now())
            return [
                .mountNativeBootScreen,
                .mountNativeHome(epoch: epoch)
            ]

        case let .enterRecoveryMode(failure):
            homeNeedsReloadOnReturn = false
            state = .recovery(failure: failure)
            return [.showNativeRecoveryScreen(failure: failure)]

        case let .homeReady(epoch):
            guard case let .booting(currentEpoch, _) = state, currentEpoch == epoch else {
                return []
            }
            homeNeedsReloadOnReturn = false
            state = .home(homeEpoch: epoch)
            return [.notifySupervisorReady]

        case let .sessionSuspended(reason):
            switch state {
            case let .booting(homeEpoch, _):
                homeNeedsReloadOnReturn = true
                state = .suspended(previous: .home(homeEpoch: homeEpoch), reason: reason)
                return []
            case let .home(homeEpoch):
                state = .suspended(previous: .home(homeEpoch: homeEpoch), reason: reason)
                return []
            case let .parentAuthenticating(returnTo),
                 let .parentConsole(_, returnTo):
                state = .suspended(previous: returnTo, reason: reason)
                return [.dismissParentUI]
            default:
                return []
            }

        case .sessionResumed:
            guard case let .suspended(previous, _) = state else { return [] }
            switch previous {
            case let .home(homeEpoch):
                return transitionToHomeOrReload(homeEpoch: homeEpoch)
            case let .recovery(failure):
                state = .recovery(failure: failure)
                return [.showNativeRecoveryScreen(failure: failure)]
            }

        case .parentUnlockRequested:
            switch state {
            case let .booting(homeEpoch, _):
                homeNeedsReloadOnReturn = true
                state = .parentAuthenticating(returnTo: .home(homeEpoch: homeEpoch))
                return [.showParentAuthSheet]
            case let .home(homeEpoch):
                state = .parentAuthenticating(returnTo: .home(homeEpoch: homeEpoch))
                return [.showParentAuthSheet]
            case let .recovery(failure):
                state = .parentAuthenticating(returnTo: .recovery(failure: failure))
                return [.showParentAuthSheet]
            case .parentAuthenticating, .parentConsole:
                return []
            default:
                return []
            }

        case let .parentAuthSucceeded(grant):
            guard case let .parentAuthenticating(returnTo) = state else { return [] }
            guard grant.isValid(at: clock.now()) else {
                return restore(returnTo: returnTo, dismissParent: true)
            }
            state = .parentConsole(grant: grant, returnTo: returnTo)
            return [.showParentConsole(grant: grant)]

        case .parentAuthCancelledOrFailed:
            guard case let .parentAuthenticating(returnTo) = state else { return [] }
            return restore(returnTo: returnTo, dismissParent: true)

        case let .parentGrantExpired(grantId):
            guard case let .parentConsole(activeGrant, returnTo) = state,
                  activeGrant.grantId == grantId,
                  !activeGrant.isValid(at: clock.now()) else {
                return []
            }
            return restore(returnTo: returnTo, dismissParent: true)

        case .parentResumeLearningRequested:
            guard case let .parentConsole(_, returnTo) = state else { return [] }
            return restore(returnTo: returnTo, dismissParent: true)

        case let .parentExitToDesktopRequested(operationId):
            guard case let .parentConsole(grant, returnTo) = state else { return [] }
            guard grant.isValid(at: clock.now()) else {
                return restore(returnTo: returnTo, dismissParent: true)
            }
            state = .enteringMaintenance(operationId: operationId, grant: grant, returnTo: returnTo)
            return [.requestSupervisorMaintenance(operationId: operationId)]

        case let .maintenanceConfirmed(operationId):
            guard case let .enteringMaintenance(pendingId, _, _) = state, pendingId == operationId else {
                return []
            }
            return [.dismissParentUI, .restoreSystemUIAndTerminate]

        case let .maintenanceFailedOrUnknown(operationId, message):
            guard case let .enteringMaintenance(pendingId, grant, returnTo) = state, pendingId == operationId else {
                return []
            }
            guard grant.isValid(at: clock.now()) else {
                return restore(returnTo: returnTo, dismissParent: true)
            }
            state = .parentConsole(grant: grant, returnTo: returnTo)
            return [.reportDiagnostic(code: "MAINTENANCE_UNCONFIRMED", message: message)]

        case .recoveryRetryRequested:
            guard case .recovery = state else { return [] }
            homeNeedsReloadOnReturn = false
            let epoch = allocateEpoch()
            state = .booting(homeEpoch: epoch, startedAt: clock.now())
            return [
                .mountNativeBootScreen,
                .mountNativeHome(epoch: epoch)
            ]
        }
    }

    private func transitionToHomeOrReload(homeEpoch: UInt64) -> [CoordinatorEffect] {
        if homeNeedsReloadOnReturn || homeEpoch == 0 {
            homeNeedsReloadOnReturn = false
            let newEpoch = allocateEpoch()
            state = .booting(homeEpoch: newEpoch, startedAt: clock.now())
            return [
                .mountNativeBootScreen,
                .mountNativeHome(epoch: newEpoch)
            ]
        }
        state = .home(homeEpoch: homeEpoch)
        return [.refreshHomeStatus(epoch: homeEpoch)]
    }

    private func restore(returnTo: ReturnTarget, dismissParent: Bool) -> [CoordinatorEffect] {
        var effects: [CoordinatorEffect] = dismissParent ? [.dismissParentUI] : []
        switch returnTo {
        case let .home(homeEpoch):
            effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
        case let .recovery(failure):
            state = .recovery(failure: failure)
            effects.append(.showNativeRecoveryScreen(failure: failure))
        }
        return effects
    }
}
