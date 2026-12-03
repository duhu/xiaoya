import Foundation
import Testing
@testable import XiaoyaCore

final class MutableTestClock: ClockProviding, @unchecked Sendable {
    private var current: Date
    init(start: Date = Date(timeIntervalSince1970: 1_764_648_000)) {
        self.current = start
    }
    func now() -> Date { current }
    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

@Suite("AppSessionCoordinator State Machine")
struct AppSessionCoordinatorTests {
    private func sampleApp() -> RegisteredApp {
        var registry = AppRegistry()
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "demo-hello": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.learningContextRead, .learningProgressWrite]
            )
        ]))
        let manifest = LearningAppManifest(
            id: "demo-hello",
            name: "演示工具",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.learningContextRead, .learningProgressWrite],
            offline: .bundled
        )
        _ = registry.register(manifest: manifest, policyEngine: policy)
        return registry.app(id: "demo-hello")!
    }

    @Test("Boot -> Home -> OpenApp (dedup) -> Ready -> ReturnHome (idempotent)")
    func happyPathAndIdempotency() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let app = sampleApp()

        let bootEffects = await coordinator.handle(.appDidFinishLaunching)
        #expect(bootEffects.count == 2)
        guard case let .loadHomeWebView(homeEpoch, _) = bootEffects[1] else {
            Issue.record("Expected loadHomeWebView effect")
            return
        }

        // Stale epoch ignored
        let stale = await coordinator.handle(.homeReady(epoch: homeEpoch + 99))
        #expect(stale.isEmpty)

        // Matching epoch enters home and notifies supervisor
        let readyEffects = await coordinator.handle(.homeReady(epoch: homeEpoch))
        #expect(readyEffects == [.notifySupervisorReady])
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        // Open app
        let openEffects = await coordinator.handle(.openAppRequested(app: app, taskId: "task-1"))
        guard case let .mountAppWebView(session, entryURL) = openEffects.first else {
            Issue.record("Expected mountAppWebView")
            return
        }
        #expect(entryURL.absoluteString == "xiaoya-app://demo-hello/index.html")
        #expect(session.epoch == homeEpoch + 1)

        // Duplicate open coalesced
        let dupEffects = await coordinator.handle(.openAppRequested(app: app, taskId: "task-1"))
        #expect(dupEffects.isEmpty)

        // App becomes ready
        let appReadyEffects = await coordinator.handle(.appReady(epoch: session.epoch))
        #expect(appReadyEffects == [
            .sendLifecycleEventToApp(epoch: session.epoch, event: .resume(appSessionId: session.appSessionId))
        ])

        // Return home sends typed willClose + retires app WebView after bounded 200ms grace window
        let retEffects = await coordinator.handle(.returnHomeRequested)
        #expect(retEffects == [
            .sendLifecycleEventToApp(
                epoch: session.epoch,
                event: .willClose(
                    appSessionId: session.appSessionId,
                    deadlineMs: AppSessionCoordinator.defaultCloseGraceMilliseconds
                )
            ),
            .retireAppWebViewAfterGrace(
                epoch: session.epoch,
                graceMilliseconds: AppSessionCoordinator.defaultCloseGraceMilliseconds
            ),
            .refreshHomeStatus(epoch: homeEpoch)
        ])
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        // Repeated returnHome is idempotent
        #expect(await coordinator.handle(.returnHomeRequested).isEmpty)
    }

    @Test("WebContent crash rebuilds once, second crash falls back cleanly")
    func webContentCrashRecovery() async {
        let coordinator = AppSessionCoordinator(clock: MutableTestClock())
        let app = sampleApp()

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else { return }
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))

        let open = await coordinator.handle(.openAppRequested(app: app, taskId: nil))
        guard case let .mountAppWebView(session1, _) = open.first else { return }

        // First app crash -> rebuild once with a new epoch
        let crash1 = await coordinator.handle(.webContentTerminated(kind: .controlledApp, epoch: session1.epoch))
        guard case let .mountAppWebView(session2, _) = crash1.last else {
            Issue.record("Expected single rebuild on first crash")
            return
        }
        #expect(session2.epoch > session1.epoch)
        #expect(session2.recoveryAttempts == 1)

        // Second app crash -> return to home without loop
        let crash2 = await coordinator.handle(.webContentTerminated(kind: .controlledApp, epoch: session2.epoch))
        #expect(crash2.contains(.destroyAppWebView(epoch: session2.epoch)))
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        // Home crash twice -> enters native recovery screen
        let homeCrash1 = await coordinator.handle(.webContentTerminated(kind: .launcherHome, epoch: homeEpoch))
        guard case let .loadHomeWebView(homeEpoch2, _) = homeCrash1.last else {
            Issue.record("Expected single home rebuild")
            return
        }
        let homeCrash2 = await coordinator.handle(.webContentTerminated(kind: .launcherHome, epoch: homeEpoch2))
        if case .recovery = await coordinator.state {
            #expect(homeCrash2.count == 1)
        } else {
            Issue.record("Expected native recovery state after repeated home crash")
        }
    }

    @Test("Native recovery startup supports parent unlock and retry")
    func nativeRecoveryStartup() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let failure = RecoveryFailure(code: "SUPERVISOR_RECOVERY_MODE", summary: "Startup failed", occurredAt: clock.now(), canRetry: true)
        #expect(await coordinator.handle(.enterRecoveryMode(failure: failure)) == [.showNativeRecoveryScreen(failure: failure)])
        #expect(await coordinator.handle(.parentUnlockRequested) == [.showParentAuthSheet])
        #expect(await coordinator.handle(.parentAuthCancelledOrFailed).contains(.showNativeRecoveryScreen(failure: failure)))
        let effects = await coordinator.handle(.recoveryRetryRequested)
        #expect(effects.first == .mountNativeBootScreen)
        #expect(effects.contains(.loadHomeWebView(epoch: 1, url: XiaoyaCoreInfo.homeEntryURL())))
    }

    @Test("Home is rebuilt after its WebContent terminates while a tool is active")
    func hiddenHomeCrashLoadsOnReturn() async throws {
        let coordinator = AppSessionCoordinator()
        _ = await coordinator.handle(.appDidFinishLaunching)
        let homeEpoch = try #require(await coordinator.currentHomeEpoch())
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))
        let opened = await coordinator.handle(.openAppRequested(app: sampleApp(), taskId: nil))
        guard case let .mountAppWebView(session, _) = opened.first else {
            Issue.record("Expected a tool view")
            return
        }
        _ = await coordinator.handle(.appReady(epoch: session.epoch))
        _ = await coordinator.handle(.webContentTerminated(kind: .launcherHome, epoch: homeEpoch))
        let returning = await coordinator.handle(.returnHomeRequested)
        let newHomeEpoch = try #require(await coordinator.currentHomeEpoch())
        #expect(newHomeEpoch != homeEpoch)
        #expect(returning.contains(.loadHomeWebView(epoch: newHomeEpoch, url: XiaoyaCoreInfo.homeEntryURL())))
    }

    @Test("Parent unlock cancels a loading tool and a screen lock dismisses the prompt")
    func unlockWhileToolLoads() async throws {
        let coordinator = AppSessionCoordinator()
        _ = await coordinator.handle(.appDidFinishLaunching)
        let homeEpoch = try #require(await coordinator.currentHomeEpoch())
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))
        let opened = await coordinator.handle(.openAppRequested(app: sampleApp(), taskId: nil))
        guard case let .mountAppWebView(session, _) = opened.first else {
            Issue.record("Expected a loading tool")
            return
        }
        #expect(await coordinator.handle(.parentUnlockRequested) == [
            .destroyAppWebView(epoch: session.epoch),
            .pruneSessionBridgeState(epoch: session.epoch),
            .showParentAuthSheet
        ])
        #expect(await coordinator.handle(.sessionSuspended(reason: .screenLocked)) == [.dismissParentUI])
        #expect(await coordinator.handle(.appReady(epoch: session.epoch)).isEmpty)
        _ = await coordinator.handle(.sessionResumed)
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))
    }

    @Test("Lock during home boot invalidates previous ready and restarts loading after unlock")
    func screenLockDuringHomeBoot() async throws {
        let coordinator = AppSessionCoordinator()
        _ = await coordinator.handle(.appDidFinishLaunching)
        let epoch = try #require(await coordinator.currentHomeEpoch())
        _ = await coordinator.handle(.sessionSuspended(reason: .screenLocked))
        #expect(await coordinator.handle(.homeReady(epoch: epoch)).isEmpty)
        let effects = await coordinator.handle(.sessionResumed)
        let newEpoch = try #require(await coordinator.currentHomeEpoch())
        #expect(newEpoch != epoch)
        #expect(effects.contains(.loadHomeWebView(epoch: newEpoch, url: XiaoyaCoreInfo.homeEntryURL())))
    }

    @Test("Locking screen revokes parent console; exit requires supervisor maintenance confirmation")
    func parentAuthRevocationAndMaintenanceExit() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else { return }
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))

        // Request unlock and succeed
        #expect(await coordinator.handle(.parentUnlockRequested) == [.showParentAuthSheet])
        let grant = ParentAuthGrant(
            issuedAt: clock.now(),
            expiresAt: clock.now().addingTimeInterval(300),
            guiSessionId: 101
        )
        #expect(await coordinator.handle(.parentAuthSucceeded(grant: grant)) == [.showParentConsole(grant: grant)])

        // Screen lock revokes parent console immediately
        #expect(await coordinator.handle(.sessionSuspended(reason: .screenLocked)) == [.dismissParentUI])
        _ = await coordinator.handle(.sessionResumed)
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        // Unlock again and test maintenance exit flow
        _ = await coordinator.handle(.parentUnlockRequested)
        _ = await coordinator.handle(.parentAuthSucceeded(grant: grant))

        let opId = UUID()
        let reqEffects = await coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
        #expect(reqEffects == [.requestSupervisorMaintenance(operationId: opId)])

        // Unknown/unconfirmed stays in parentConsole
        let failEffects = await coordinator.handle(.maintenanceFailedOrUnknown(operationId: opId, message: "timeout"))
        #expect(failEffects.count == 1)
        if case .parentConsole = await coordinator.state {
            // Expected
        } else {
            Issue.record("Must stay in parentConsole when maintenance confirmation fails")
        }

        // Retry and confirm
        let opId2 = UUID()
        _ = await coordinator.handle(.parentExitToDesktopRequested(operationId: opId2))
        let confirmEffects = await coordinator.handle(.maintenanceConfirmed(operationId: opId2))
        #expect(confirmEffects == [.dismissParentUI, .restoreSystemUIAndTerminate])
    }

    @Test("Parent grant expiration, return-to-learning, and stale grant IDs block mutations")
    func parentGrantExpiryAndStaleGrantAuthorization() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)

        _ = await coordinator.handle(.appDidFinishLaunching)
        let homeEpoch = await coordinator.currentHomeEpoch() ?? 1
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))

        // Unlock with grant1 valid for 300s
        _ = await coordinator.handle(.parentUnlockRequested)
        let grant1 = ParentAuthGrant(
            issuedAt: clock.now(),
            expiresAt: clock.now().addingTimeInterval(300),
            guiSessionId: 101
        )
        _ = await coordinator.handle(.parentAuthSucceeded(grant: grant1))

        // 1. Before expiry: authorized
        let before = await coordinator.authorizeParentAction(grantId: grant1.grantId)
        #expect(before.allowed == true)
        #expect(before.effects.isEmpty)

        // 2. After expiry: rejected AND automatically revokes console back to home
        clock.advance(by: 301)
        let after = await coordinator.authorizeParentAction(grantId: grant1.grantId)
        #expect(after.allowed == false)
        #expect(after.effects == [.dismissParentUI, .refreshHomeStatus(epoch: homeEpoch)])
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        // 3. Re-unlock with grant2; a late callback carrying grant1 MUST be rejected WITHOUT dismissing grant2
        _ = await coordinator.handle(.parentUnlockRequested)
        let grant2 = ParentAuthGrant(
            issuedAt: clock.now(),
            expiresAt: clock.now().addingTimeInterval(300),
            guiSessionId: 101
        )
        _ = await coordinator.handle(.parentAuthSucceeded(grant: grant2))

        let staleCallback = await coordinator.authorizeParentAction(grantId: grant1.grantId)
        #expect(staleCallback.allowed == false)
        #expect(staleCallback.effects.isEmpty)
        #expect(await coordinator.validateParentGrant(grantId: grant2.grantId) == true)

        // 4. Returning to learning mode invalidates grant2 immediately
        _ = await coordinator.handle(.parentResumeLearningRequested)
        let afterResume = await coordinator.authorizeParentAction(grantId: grant2.grantId)
        #expect(afterResume.allowed == false)
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))
    }
}
