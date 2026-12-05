import Foundation

public enum ContainerKind: String, Sendable, Codable, Equatable {
    case launcherHome
    case controlledApp
    case thirdPartyWeb
}

public enum SuspendReason: String, Sendable, Equatable {
    case screenLocked
    case sessionResignedActive
    case systemSleep
    case restBreak
}

public struct ActiveAppSession: Sendable, Equatable {
    public let appSessionId: UUID
    public let epoch: UInt64
    public let appId: String
    public let appVersion: String
    public let taskId: String?
    public let containerKind: ContainerKind
    public let grantedCapabilities: Set<Capability>
    public let startedAt: Date
    public let recoveryAttempts: Int

    public init(
        appSessionId: UUID = UUID(),
        epoch: UInt64,
        appId: String,
        appVersion: String,
        taskId: String? = nil,
        containerKind: ContainerKind,
        grantedCapabilities: Set<Capability>,
        startedAt: Date,
        recoveryAttempts: Int = 0
    ) {
        self.appSessionId = appSessionId
        self.epoch = epoch
        self.appId = appId
        self.appVersion = appVersion
        self.taskId = taskId
        self.containerKind = containerKind
        self.grantedCapabilities = grantedCapabilities
        self.startedAt = startedAt
        self.recoveryAttempts = recoveryAttempts
    }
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
    case runningApp(session: ActiveAppSession, homeEpoch: UInt64)
    case recovery(failure: RecoveryFailure)
}

public enum LifecycleState: Sendable, Equatable {
    case booting(homeEpoch: UInt64, startedAt: Date, homeRecoveryAttempts: Int)
    case home(homeEpoch: UInt64)
    case loadingApp(session: ActiveAppSession, homeEpoch: UInt64)
    case runningApp(session: ActiveAppSession, homeEpoch: UInt64)
    case suspended(previous: ReturnTarget, reason: SuspendReason)
    case parentAuthenticating(returnTo: ReturnTarget)
    case parentConsole(grant: ParentAuthGrant, returnTo: ReturnTarget)
    case enteringMaintenance(operationId: UUID, grant: ParentAuthGrant, returnTo: ReturnTarget)
    case recovery(failure: RecoveryFailure)
}

public enum HostAppLifecycleEvent: Sendable, Equatable {
    case resume(appSessionId: UUID)
    case suspend(appSessionId: UUID, reason: String)
    case willClose(appSessionId: UUID, deadlineMs: Int)
}

public struct EmbeddedWidgetFrame: Sendable, Codable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let cornerRadius: Double

    public init(x: Double, y: Double, width: Double, height: Double, cornerRadius: Double = 22) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }
}

public struct EmbeddedWidgetSlotSpec: Sendable, Equatable {
    public let widgetId: String
    public let app: RegisteredApp
    public let frame: EmbeddedWidgetFrame

    public init(widgetId: String, app: RegisteredApp, frame: EmbeddedWidgetFrame) {
        self.widgetId = widgetId
        self.app = app
        self.frame = frame
    }
}

public struct DesktopFocusTarget: Sendable, Equatable {
    public let widgetId: String
    public let frame: EmbeddedWidgetFrame
}

public enum CoordinatorEvent: Sendable, Equatable {
    case appDidFinishLaunching
    case enterRecoveryMode(failure: RecoveryFailure)
    case homeReady(epoch: UInt64)
    case homeBootTimedOut(epoch: UInt64)
    case openAppRequested(app: RegisteredApp, taskId: String?)
    case syncEmbeddedWidgets(visible: Bool, slots: [EmbeddedWidgetSlotSpec])
    case embeddedWidgetInteracted(epoch: UInt64)
    case clearDesktopActivity(epochs: [UInt64])
    case expandEmbeddedWidget(widgetId: String)
    case appReady(epoch: UInt64)
    case appLoadFailed(epoch: UInt64, reason: String)
    case returnHomeRequested
    case appCloseGraceExpired(epoch: UInt64)
    case webContentTerminated(kind: ContainerKind, epoch: UInt64)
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

public struct GrowthBridgeEvent: Sendable, Codable, Equatable {
    public let sourceAppId: String
    public let kind: String
    public let minutes: Int
    public let energy: Int
    public let stars: Int
    public let note: String?
    public let completionId: String?

    public init(
        sourceAppId: String,
        kind: String,
        minutes: Int = 0,
        energy: Int = 0,
        stars: Int = 0,
        note: String? = nil,
        completionId: String? = nil
    ) {
        self.sourceAppId = sourceAppId
        self.kind = kind
        self.minutes = minutes
        self.energy = energy
        self.stars = stars
        self.note = note
        self.completionId = completionId
    }
}

public enum CoordinatorEffect: Sendable, Equatable {
    case mountNativeBootScreen
    case loadHomeWebView(epoch: UInt64, url: URL)
    case notifySupervisorReady
    case refreshHomeStatus(epoch: UInt64)
    case mountAppWebView(session: ActiveAppSession, entryURL: URL)
    case mountEmbeddedAppWebView(widgetId: String, session: ActiveAppSession, entryURL: URL, frame: EmbeddedWidgetFrame, visible: Bool)
    case updateEmbeddedAppWebViewFrame(widgetId: String, frame: EmbeddedWidgetFrame, visible: Bool)
    case updateDesktopFocus(target: DesktopFocusTarget?, revision: UInt64)
    case promoteEmbeddedWidgetToFullscreen(widgetId: String, session: ActiveAppSession)
    case demoteFullscreenAppToEmbeddedWidget(widgetId: String, session: ActiveAppSession)
    case sendLifecycleEventToApp(epoch: UInt64, event: HostAppLifecycleEvent)
    case retireAppWebViewAfterGrace(epoch: UInt64, graceMilliseconds: Int)
    case destroyAppWebView(epoch: UInt64)
    case pruneSessionBridgeState(epoch: UInt64)
    case showParentAuthSheet
    case showParentConsole(grant: ParentAuthGrant)
    case dismissParentUI
    case requestSupervisorMaintenance(operationId: UUID)
    case restoreSystemUIAndTerminate
    case showNativeRecoveryScreen(failure: RecoveryFailure)
    case reportDiagnostic(code: String, message: String)
    case petEvent(PetCompanionEvent)
    case growthEvent(GrowthBridgeEvent)
}

public actor AppSessionCoordinator {
    public static let defaultCloseGraceMilliseconds: Int = 200

    private struct ClosingSessionEntry: Sendable {
        let session: ActiveAppSession
        let expiresAt: Date
    }

    public private(set) var state: LifecycleState
    private var nextEpoch: UInt64 = 0
    private var activeAppRegistryEntry: [UInt64: RegisteredApp] = [:]
    private var embeddedSessions: [String: ActiveAppSession] = [:]
    private var embeddedFrames: [String: EmbeddedWidgetFrame] = [:]
    private var embeddedDesktopVisible = false
    private var activeDesktopEpochs: [UInt64] = []
    private var desktopInteractionOrder: [UInt64] = []
    private var desktopFocusRevision: UInt64 = 0
    private var expandedWidgetId: String?
    private var closingSessions: [UInt64: ClosingSessionEntry] = [:]
    private var homeNeedsReloadOnReturn: Bool = false
    private let closeGraceMilliseconds: Int
    private let clock: any ClockProviding

    public func activeEmbeddedWidgetIds() -> [String] {
        embeddedSessions.keys.sorted()
    }

    public func isEmbeddedWidgetExpanded(_ widgetId: String) -> Bool {
        expandedWidgetId == widgetId
    }

    public init(
        clock: any ClockProviding = SystemClock(),
        closeGraceMilliseconds: Int = AppSessionCoordinator.defaultCloseGraceMilliseconds
    ) {
        self.clock = clock
        self.closeGraceMilliseconds = closeGraceMilliseconds
        self.state = .booting(homeEpoch: 0, startedAt: clock.now(), homeRecoveryAttempts: 0)
    }

    private func allocateEpoch() -> UInt64 {
        nextEpoch &+= 1
        return nextEpoch
    }

    public func currentHomeEpoch() -> UInt64? {
        switch state {
        case let .booting(homeEpoch, _, _): return homeEpoch
        case let .home(homeEpoch): return homeEpoch
        case let .loadingApp(_, homeEpoch): return homeEpoch
        case let .runningApp(_, homeEpoch): return homeEpoch
        case let .suspended(prev, _):
            switch prev {
            case let .home(e): return e
            case let .runningApp(_, e): return e
            case .recovery: return nil
            }
        case let .parentAuthenticating(ret),
             let .parentConsole(_, ret),
             let .enteringMaintenance(_, _, ret):
            switch ret {
            case let .home(e): return e
            case let .runningApp(_, e): return e
            case .recovery: return nil
            }
        case .recovery:
            return nil
        }
    }

    public func validateHomeEpoch(_ epoch: UInt64) -> Bool {
        switch state {
        case let .booting(homeEpoch, _, _),
             let .home(homeEpoch):
            return homeEpoch == epoch && epoch > 0
        default:
            return false
        }
    }

    public func validateParentGrant(grantId: UUID) -> Bool {
        guard case let .parentConsole(activeGrant, _) = state else { return false }
        return activeGrant.grantId == grantId && activeGrant.isValid(at: clock.now())
    }

    /// Authorizes a parent management mutation against the active grant ID, current state, and clock.
    /// If the matching active grant has expired, automatically revokes the console and returns dismiss effects.
    public func authorizeParentAction(grantId: UUID) -> (allowed: Bool, effects: [CoordinatorEffect]) {
        guard case let .parentConsole(activeGrant, returnTo) = state else {
            return (false, [])
        }
        guard activeGrant.grantId == grantId else {
            return (false, [])
        }
        guard activeGrant.isValid(at: clock.now()) else {
            let effects = restore(returnTo: returnTo, dismissParent: true)
            return (false, effects + desktopFocusChange(from: nil))
        }
        return (true, [])
    }

    public func validateActiveAppSession(epoch: UInt64) -> ActiveAppSession? {
        switch state {
        case let .loadingApp(session, _),
             let .runningApp(session, _):
            return session.epoch == epoch ? session : nil
        case .home:
            return embeddedSessions.values.first { $0.epoch == epoch }
        default:
            return nil
        }
    }

    public func desktopActivitySession(epoch: UInt64) -> ActiveAppSession? {
        embeddedSessions.values.first { $0.epoch == epoch } ?? validateActiveAppSession(epoch: epoch)
    }

    public func setDesktopActivity(epoch: UInt64, active: Bool) -> (tracked: Bool, effects: [CoordinatorEffect])? {
        guard desktopActivitySession(epoch: epoch) != nil else { return nil }
        guard embeddedSessions.values.contains(where: { $0.epoch == epoch }) else { return (false, []) }
        let previous = currentDesktopFocus()
        if active {
            if !activeDesktopEpochs.contains(epoch) { activeDesktopEpochs.append(epoch) }
        } else {
            activeDesktopEpochs.removeAll { $0 == epoch }
        }
        return (true, desktopFocusChange(from: previous))
    }

    private func currentDesktopFocus() -> DesktopFocusTarget? {
        guard case .home = state, embeddedDesktopVisible else { return nil }
        let active = Set(activeDesktopEpochs)
        var candidates: [UInt64: DesktopFocusTarget] = [:]
        for (widgetId, session) in embeddedSessions where active.contains(session.epoch) {
            guard let frame = embeddedFrames[widgetId], frame.width >= 24, frame.height >= 24 else { continue }
            candidates[session.epoch] = DesktopFocusTarget(widgetId: widgetId, frame: frame)
        }
        return desktopInteractionOrder.reversed().compactMap { candidates[$0] }.first
            ?? activeDesktopEpochs.reversed().compactMap { candidates[$0] }.first
    }

    private func desktopFocusChange(from previous: DesktopFocusTarget?) -> [CoordinatorEffect] {
        let current = currentDesktopFocus()
        guard current != previous else { return [] }
        desktopFocusRevision &+= 1
        return [.updateDesktopFocus(target: current, revision: desktopFocusRevision)]
    }

    private func removeDesktopActivity(epoch: UInt64) {
        activeDesktopEpochs.removeAll { $0 == epoch }
        desktopInteractionOrder.removeAll { $0 == epoch }
    }

    /// Validates sessions allowed to write a final checkpoint/completion, including the bounded
    /// background grace window right after `returnHomeRequested`.
    public func validateWritableAppSession(epoch: UInt64, consumeCloseGrace: Bool = false) -> ActiveAppSession? {
        if let active = validateActiveAppSession(epoch: epoch) {
            return active
        }
        if let closing = closingSessions[epoch] {
            if clock.now() < closing.expiresAt {
                if consumeCloseGrace {
                    closingSessions.removeValue(forKey: epoch)
                }
                return closing.session
            } else {
                closingSessions.removeValue(forKey: epoch)
            }
        }
        return nil
    }

    @discardableResult
    public func handle(_ event: CoordinatorEvent) -> [CoordinatorEffect] {
        let previous = currentDesktopFocus()
        let effects = handleEvent(event)
        return effects + desktopFocusChange(from: previous)
    }

    private func handleEvent(_ event: CoordinatorEvent) -> [CoordinatorEffect] {
        switch event {
        case .appDidFinishLaunching:
            homeNeedsReloadOnReturn = false
            let epoch = allocateEpoch()
            state = .booting(homeEpoch: epoch, startedAt: clock.now(), homeRecoveryAttempts: 0)
            return [
                .mountNativeBootScreen,
                .loadHomeWebView(epoch: epoch, url: XiaoyaCoreInfo.homeEntryURL())
            ]

        case let .enterRecoveryMode(failure):
            homeNeedsReloadOnReturn = false
            closingSessions.removeAll()
            activeAppRegistryEntry.removeAll()
            expandedWidgetId = nil
            var effects = teardownAllEmbeddedSessions()
            state = .recovery(failure: failure)
            effects.append(.showNativeRecoveryScreen(failure: failure))
            return effects

        case let .homeReady(epoch):
            guard case let .booting(currentEpoch, _, _) = state, currentEpoch == epoch else {
                return []
            }
            homeNeedsReloadOnReturn = false
            state = .home(homeEpoch: epoch)
            return [.notifySupervisorReady]

        case let .homeBootTimedOut(epoch):
            guard case let .booting(currentEpoch, _, _) = state, currentEpoch == epoch else {
                return []
            }
            let failure = RecoveryFailure(
                code: "HOME_BOOT_TIMEOUT",
                summary: "Launcher home failed to become ready before timeout.",
                occurredAt: clock.now(),
                canRetry: true
            )
            state = .recovery(failure: failure)
            return [.showNativeRecoveryScreen(failure: failure)]

        case let .openAppRequested(app, taskId):
            switch state {
            case let .home(homeEpoch):
                let epoch = allocateEpoch()
                let session = ActiveAppSession(
                    epoch: epoch,
                    appId: app.manifest.id,
                    appVersion: app.manifest.version,
                    taskId: taskId,
                    containerKind: app.containerKind,
                    grantedCapabilities: app.effectiveCapabilities,
                    startedAt: clock.now(),
                    recoveryAttempts: 0
                )
                activeAppRegistryEntry[epoch] = app
                state = .loadingApp(session: session, homeEpoch: homeEpoch)
                return [.mountAppWebView(session: session, entryURL: app.entryURL)]

            case let .loadingApp(existing, _) where existing.appId == app.manifest.id && existing.taskId == taskId:
                // Coalesce duplicate rapid taps for the same app/task.
                return []

            case let .runningApp(existing, _) where existing.appId == app.manifest.id && existing.taskId == taskId:
                return []

            default:
                return []
            }

        case let .syncEmbeddedWidgets(visible, slots):
            guard case .home = state else { return [] }
            embeddedDesktopVisible = visible
            var effects: [CoordinatorEffect] = []

            var validSlots: [EmbeddedWidgetSlotSpec] = []
            var seenWidgetIds: Set<String> = []
            for slot in slots {
                guard validSlots.count < DesktopLayout.maxLiveAppWidgets else { break }
                guard seenWidgetIds.insert(slot.widgetId).inserted else { continue }
                guard slot.app.supportsDesktopWidget, slot.app.desktopWidgetEntryURL != nil else { continue }
                validSlots.append(slot)
            }

            let targetByWidgetId = Dictionary(uniqueKeysWithValues: validSlots.map { ($0.widgetId, $0) })

            // Retire removed or app-changed embedded sessions with bounded close grace.
            for widgetId in embeddedSessions.keys.sorted() {
                guard let existing = embeddedSessions[widgetId] else { continue }
                if let replacement = targetByWidgetId[widgetId], replacement.app.manifest.id == existing.appId {
                    continue
                }
                embeddedSessions.removeValue(forKey: widgetId)
                embeddedFrames.removeValue(forKey: widgetId)
                removeDesktopActivity(epoch: existing.epoch)
                activeAppRegistryEntry.removeValue(forKey: existing.epoch)
                if closeGraceMilliseconds > 0 {
                    let expires = clock.now().addingTimeInterval(Double(closeGraceMilliseconds) / 1000.0)
                    closingSessions[existing.epoch] = ClosingSessionEntry(session: existing, expiresAt: expires)
                    effects.append(.sendLifecycleEventToApp(
                        epoch: existing.epoch,
                        event: .willClose(appSessionId: existing.appSessionId, deadlineMs: closeGraceMilliseconds)
                    ))
                    effects.append(.retireAppWebViewAfterGrace(
                        epoch: existing.epoch,
                        graceMilliseconds: closeGraceMilliseconds
                    ))
                } else {
                    effects.append(.destroyAppWebView(epoch: existing.epoch))
                    effects.append(.pruneSessionBridgeState(epoch: existing.epoch))
                }
            }

            // Mount new or update existing embedded sessions.
            for slot in validSlots {
                if embeddedSessions[slot.widgetId] != nil {
                    embeddedFrames[slot.widgetId] = slot.frame
                    effects.append(.updateEmbeddedAppWebViewFrame(
                        widgetId: slot.widgetId,
                        frame: slot.frame,
                        visible: visible
                    ))
                } else if let entryURL = slot.app.desktopWidgetEntryURL {
                    let epoch = allocateEpoch()
                    let session = ActiveAppSession(
                        epoch: epoch,
                        appId: slot.app.manifest.id,
                        appVersion: slot.app.manifest.version,
                        taskId: nil,
                        containerKind: .controlledApp,
                        grantedCapabilities: slot.app.effectiveCapabilities,
                        startedAt: clock.now(),
                        recoveryAttempts: 0
                    )
                    embeddedSessions[slot.widgetId] = session
                    embeddedFrames[slot.widgetId] = slot.frame
                    activeAppRegistryEntry[epoch] = slot.app
                    effects.append(.mountEmbeddedAppWebView(
                        widgetId: slot.widgetId,
                        session: session,
                        entryURL: entryURL,
                        frame: slot.frame,
                        visible: visible
                    ))
                }
            }
            return effects

        case let .embeddedWidgetInteracted(epoch):
            guard case .home = state, embeddedDesktopVisible,
                  embeddedSessions.values.contains(where: { $0.epoch == epoch }) else { return [] }
            desktopInteractionOrder.removeAll { $0 == epoch }
            desktopInteractionOrder.append(epoch)
            return []

        case let .clearDesktopActivity(epochs):
            for epoch in epochs { removeDesktopActivity(epoch: epoch) }
            return []

        case let .expandEmbeddedWidget(widgetId):
            guard case let .home(homeEpoch) = state, let session = embeddedSessions[widgetId] else {
                return []
            }
            expandedWidgetId = widgetId
            state = .runningApp(session: session, homeEpoch: homeEpoch)
            return [.promoteEmbeddedWidgetToFullscreen(widgetId: widgetId, session: session)]

        case let .appReady(epoch):
            if case let .loadingApp(session, homeEpoch) = state, session.epoch == epoch {
                state = .runningApp(session: session, homeEpoch: homeEpoch)
                return [.sendLifecycleEventToApp(epoch: epoch, event: .resume(appSessionId: session.appSessionId))]
            }
            if case .home = state, let embedded = embeddedSessions.values.first(where: { $0.epoch == epoch }) {
                return [.sendLifecycleEventToApp(epoch: epoch, event: .resume(appSessionId: embedded.appSessionId))]
            }
            return []

        case let .appLoadFailed(epoch, reason):
            guard case let .loadingApp(session, homeEpoch) = state, session.epoch == epoch else {
                return []
            }
            activeAppRegistryEntry.removeValue(forKey: epoch)
            var effects: [CoordinatorEffect] = [
                .destroyAppWebView(epoch: epoch),
                .pruneSessionBridgeState(epoch: epoch),
                .reportDiagnostic(code: "APP_LOAD_FAILED", message: "\(session.appId): \(reason)")
            ]
            effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
            return effects

        case .returnHomeRequested:
            switch state {
            case let .loadingApp(session, homeEpoch):
                activeAppRegistryEntry.removeValue(forKey: session.epoch)
                var effects: [CoordinatorEffect] = [
                    .destroyAppWebView(epoch: session.epoch),
                    .pruneSessionBridgeState(epoch: session.epoch)
                ]
                effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
                return effects

            case let .runningApp(session, homeEpoch):
                if let widgetId = expandedWidgetId, embeddedSessions[widgetId]?.epoch == session.epoch {
                    expandedWidgetId = nil
                    var effects: [CoordinatorEffect] = [
                        .demoteFullscreenAppToEmbeddedWidget(widgetId: widgetId, session: session)
                    ]
                    effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
                    return effects
                }
                activeAppRegistryEntry.removeValue(forKey: session.epoch)
                var effects: [CoordinatorEffect] = []
                if session.containerKind == .controlledApp && closeGraceMilliseconds > 0 {
                    let expires = clock.now().addingTimeInterval(Double(closeGraceMilliseconds) / 1000.0)
                    closingSessions[session.epoch] = ClosingSessionEntry(session: session, expiresAt: expires)
                    effects.append(.sendLifecycleEventToApp(
                        epoch: session.epoch,
                        event: .willClose(appSessionId: session.appSessionId, deadlineMs: closeGraceMilliseconds)
                    ))
                    effects.append(.retireAppWebViewAfterGrace(
                        epoch: session.epoch,
                        graceMilliseconds: closeGraceMilliseconds
                    ))
                } else {
                    effects.append(.destroyAppWebView(epoch: session.epoch))
                    effects.append(.pruneSessionBridgeState(epoch: session.epoch))
                }
                effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
                return effects

            case .home:
                return []

            default:
                return []
            }

        case let .appCloseGraceExpired(epoch):
            closingSessions.removeValue(forKey: epoch)
            return [.pruneSessionBridgeState(epoch: epoch)]

        case let .webContentTerminated(kind, epoch):
            switch (kind, state) {
            case (.launcherHome, let .booting(homeEpoch, _, attempts)) where homeEpoch == epoch:
                return handleHomeProcessTermination(attempts: attempts)

            case (.launcherHome, let .home(homeEpoch)) where homeEpoch == epoch:
                return handleHomeProcessTermination(attempts: 0)

            case (.launcherHome, _) where currentHomeEpoch() == epoch:
                // Home WebContent died in the background while an app, parent sheet, or suspension was active.
                homeNeedsReloadOnReturn = true
                return [
                    .reportDiagnostic(
                        code: "HOME_BG_PROCESS_TERMINATED",
                        message: "Background home WebContent terminated; scheduled reload upon returning home"
                    )
                ]

            case (.controlledApp, let .loadingApp(session, homeEpoch)) where session.epoch == epoch,
                 (.controlledApp, let .runningApp(session, homeEpoch)) where session.epoch == epoch,
                 (.thirdPartyWeb, let .loadingApp(session, homeEpoch)) where session.epoch == epoch,
                 (.thirdPartyWeb, let .runningApp(session, homeEpoch)) where session.epoch == epoch:
                if let widgetId = expandedWidgetId, embeddedSessions[widgetId]?.epoch == epoch {
                    expandedWidgetId = nil
                    embeddedSessions.removeValue(forKey: widgetId)
                    embeddedFrames.removeValue(forKey: widgetId)
                    removeDesktopActivity(epoch: epoch)
                    activeAppRegistryEntry.removeValue(forKey: epoch)
                    var effects: [CoordinatorEffect] = [
                        .destroyAppWebView(epoch: epoch),
                        .pruneSessionBridgeState(epoch: epoch),
                        .reportDiagnostic(
                            code: "EMBEDDED_WIDGET_CRASHED",
                            message: "Expanded desktop widget \(session.appId) terminated; returned to home"
                        )
                    ]
                    effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
                    return effects
                }
                let app = activeAppRegistryEntry.removeValue(forKey: epoch)
                if session.recoveryAttempts < 1, let app {
                    let newEpoch = allocateEpoch()
                    let rebuilt = ActiveAppSession(
                        epoch: newEpoch,
                        appId: session.appId,
                        appVersion: session.appVersion,
                        taskId: session.taskId,
                        containerKind: session.containerKind,
                        grantedCapabilities: session.grantedCapabilities,
                        startedAt: clock.now(),
                        recoveryAttempts: session.recoveryAttempts + 1
                    )
                    activeAppRegistryEntry[newEpoch] = app
                    state = .loadingApp(session: rebuilt, homeEpoch: homeEpoch)
                    return [
                        .destroyAppWebView(epoch: epoch),
                        .pruneSessionBridgeState(epoch: epoch),
                        .reportDiagnostic(code: "APP_PROCESS_REBUILD", message: "Rebuilding \(session.appId) once"),
                        .mountAppWebView(session: rebuilt, entryURL: app.entryURL)
                    ]
                } else {
                    var effects: [CoordinatorEffect] = [
                        .destroyAppWebView(epoch: epoch),
                        .pruneSessionBridgeState(epoch: epoch),
                        .reportDiagnostic(
                            code: "APP_PROCESS_CRASHED",
                            message: "\(session.appId) crashed repeatedly; returned to home"
                        )
                    ]
                    effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
                    return effects
                }

            default:
                if let (widgetId, embedded) = embeddedSessions.first(where: { $0.value.epoch == epoch }) {
                    embeddedSessions.removeValue(forKey: widgetId)
                    embeddedFrames.removeValue(forKey: widgetId)
                    removeDesktopActivity(epoch: epoch)
                    activeAppRegistryEntry.removeValue(forKey: epoch)
                    return [
                        .destroyAppWebView(epoch: epoch),
                        .pruneSessionBridgeState(epoch: epoch),
                        .reportDiagnostic(
                            code: "EMBEDDED_WIDGET_CRASHED",
                            message: "Desktop widget \(embedded.appId) terminated"
                        )
                    ]
                }
                let hadClosing = closingSessions.removeValue(forKey: epoch) != nil
                return hadClosing ? [.pruneSessionBridgeState(epoch: epoch)] : []
            }

        case let .sessionSuspended(reason):
            switch state {
            case let .booting(homeEpoch, _, _):
                homeNeedsReloadOnReturn = true
                state = .suspended(previous: .home(homeEpoch: homeEpoch), reason: reason)
                return []

            case let .home(homeEpoch):
                state = .suspended(previous: .home(homeEpoch: homeEpoch), reason: reason)
                return embeddedSessions.values
                    .sorted { $0.epoch < $1.epoch }
                    .map {
                        .sendLifecycleEventToApp(
                            epoch: $0.epoch,
                            event: .suspend(appSessionId: $0.appSessionId, reason: reason.rawValue)
                        )
                    }

            case let .loadingApp(session, homeEpoch):
                // Cancel half-loaded app so it cannot finish loading behind a locked screen.
                activeAppRegistryEntry.removeValue(forKey: session.epoch)
                state = .suspended(previous: .home(homeEpoch: homeEpoch), reason: reason)
                return [.destroyAppWebView(epoch: session.epoch), .pruneSessionBridgeState(epoch: session.epoch)]

            case let .runningApp(session, homeEpoch):
                state = .suspended(
                    previous: .runningApp(session: session, homeEpoch: homeEpoch),
                    reason: reason
                )
                return [
                    .sendLifecycleEventToApp(
                        epoch: session.epoch,
                        event: .suspend(appSessionId: session.appSessionId, reason: reason.rawValue)
                    )
                ]

            case let .parentAuthenticating(returnTo),
                 let .parentConsole(_, returnTo):
                // Any lock / account switch immediately revokes parent auth state.
                state = .suspended(previous: returnTo, reason: reason)
                return [.dismissParentUI]

            default:
                return []
            }

        case .sessionResumed:
            guard case let .suspended(previous, _) = state else { return [] }
            switch previous {
            case let .home(homeEpoch):
                var effects = transitionToHomeOrReload(homeEpoch: homeEpoch)
                if case .home = state {
                    effects.append(contentsOf: embeddedSessions.values
                        .sorted { $0.epoch < $1.epoch }
                        .map { .sendLifecycleEventToApp(epoch: $0.epoch, event: .resume(appSessionId: $0.appSessionId)) })
                }
                return effects
            case let .runningApp(session, homeEpoch):
                state = .runningApp(session: session, homeEpoch: homeEpoch)
                return [.sendLifecycleEventToApp(epoch: session.epoch, event: .resume(appSessionId: session.appSessionId))]
            case let .recovery(failure):
                state = .recovery(failure: failure)
                return [.showNativeRecoveryScreen(failure: failure)]
            }

        case .parentUnlockRequested:
            switch state {
            case let .booting(homeEpoch, _, _):
                // Allow parent unlock even if home is still booting; reload home if cancelled/resumed.
                homeNeedsReloadOnReturn = true
                state = .parentAuthenticating(returnTo: .home(homeEpoch: homeEpoch))
                return [.showParentAuthSheet]
            case let .home(homeEpoch):
                state = .parentAuthenticating(returnTo: .home(homeEpoch: homeEpoch))
                return [.showParentAuthSheet]
            case let .loadingApp(session, homeEpoch):
                // Cancel hung/in-progress app load so parent can always unlock from the toolbar.
                activeAppRegistryEntry.removeValue(forKey: session.epoch)
                state = .parentAuthenticating(returnTo: .home(homeEpoch: homeEpoch))
                return [
                    .destroyAppWebView(epoch: session.epoch),
                    .pruneSessionBridgeState(epoch: session.epoch),
                    .showParentAuthSheet
                ]
            case let .runningApp(session, homeEpoch):
                state = .parentAuthenticating(
                    returnTo: .runningApp(session: session, homeEpoch: homeEpoch)
                )
                return [.showParentAuthSheet]
            case let .recovery(failure):
                state = .parentAuthenticating(returnTo: .recovery(failure: failure))
                return [.showParentAuthSheet]
            case .parentAuthenticating, .parentConsole:
                // Deduplicate repeated requests while panel is already visible.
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
            guard case let .enteringMaintenance(pendingId, _, returnTo) = state, pendingId == operationId else {
                return []
            }
            closingSessions.removeAll()
            expandedWidgetId = nil
            var effects: [CoordinatorEffect] = [.dismissParentUI]
            effects.append(contentsOf: teardownAllEmbeddedSessions())
            if case let .runningApp(session, _) = returnTo {
                activeAppRegistryEntry.removeValue(forKey: session.epoch)
                if !effects.contains(.destroyAppWebView(epoch: session.epoch)) {
                    effects.append(.destroyAppWebView(epoch: session.epoch))
                    effects.append(.pruneSessionBridgeState(epoch: session.epoch))
                }
            }
            effects.append(.restoreSystemUIAndTerminate)
            return effects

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
            state = .booting(homeEpoch: epoch, startedAt: clock.now(), homeRecoveryAttempts: 0)
            return [
                .mountNativeBootScreen,
                .loadHomeWebView(epoch: epoch, url: XiaoyaCoreInfo.homeEntryURL())
            ]
        }
    }

    private func teardownAllEmbeddedSessions() -> [CoordinatorEffect] {
        let sessions = embeddedSessions.values.sorted { $0.epoch < $1.epoch }
        embeddedSessions.removeAll()
        embeddedFrames.removeAll()
        embeddedDesktopVisible = false
        activeDesktopEpochs.removeAll()
        desktopInteractionOrder.removeAll()
        var effects: [CoordinatorEffect] = []
        for session in sessions {
            activeAppRegistryEntry.removeValue(forKey: session.epoch)
            effects.append(.destroyAppWebView(epoch: session.epoch))
            effects.append(.pruneSessionBridgeState(epoch: session.epoch))
        }
        return effects
    }

    private func transitionToHomeOrReload(homeEpoch: UInt64) -> [CoordinatorEffect] {
        if homeNeedsReloadOnReturn || homeEpoch == 0 {
            homeNeedsReloadOnReturn = false
            expandedWidgetId = nil
            var effects = teardownAllEmbeddedSessions()
            let newEpoch = allocateEpoch()
            state = .booting(homeEpoch: newEpoch, startedAt: clock.now(), homeRecoveryAttempts: 0)
            effects.append(.mountNativeBootScreen)
            effects.append(.loadHomeWebView(epoch: newEpoch, url: XiaoyaCoreInfo.homeEntryURL()))
            return effects
        }
        state = .home(homeEpoch: homeEpoch)
        return [.refreshHomeStatus(epoch: homeEpoch)]
    }

    private func handleHomeProcessTermination(attempts: Int) -> [CoordinatorEffect] {
        embeddedDesktopVisible = false
        if attempts < 1 {
            let newEpoch = allocateEpoch()
            state = .booting(
                homeEpoch: newEpoch,
                startedAt: clock.now(),
                homeRecoveryAttempts: attempts + 1
            )
            return [
                .reportDiagnostic(code: "HOME_PROCESS_REBUILD", message: "Rebuilding launcher home once"),
                .loadHomeWebView(epoch: newEpoch, url: XiaoyaCoreInfo.homeEntryURL())
            ]
        } else {
            let failure = RecoveryFailure(
                code: "HOME_PROCESS_CRASHED",
                summary: "Launcher home WebContent crashed repeatedly.",
                occurredAt: clock.now(),
                canRetry: true
            )
            state = .recovery(failure: failure)
            return teardownAllEmbeddedSessions() + [.showNativeRecoveryScreen(failure: failure)]
        }
    }

    private func restore(returnTo: ReturnTarget, dismissParent: Bool) -> [CoordinatorEffect] {
        var effects: [CoordinatorEffect] = dismissParent ? [.dismissParentUI] : []
        switch returnTo {
        case let .home(homeEpoch):
            effects.append(contentsOf: transitionToHomeOrReload(homeEpoch: homeEpoch))
        case let .runningApp(session, homeEpoch):
            state = .runningApp(session: session, homeEpoch: homeEpoch)
        case let .recovery(failure):
            state = .recovery(failure: failure)
            effects.append(.showNativeRecoveryScreen(failure: failure))
        }
        return effects
    }
}
