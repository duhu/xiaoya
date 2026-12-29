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
    @Test("Boot -> Home -> Ready notifies supervisor and ignores stale epochs")
    func bootAndHomeReady() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)

        let bootEffects = await coordinator.handle(.appDidFinishLaunching)
        #expect(bootEffects.count == 2)
        guard case let .mountNativeHome(homeEpoch) = bootEffects[1] else {
            Issue.record("Expected mountNativeHome effect")
            return
        }

        let stale = await coordinator.handle(.homeReady(epoch: homeEpoch + 99))
        #expect(stale.isEmpty)

        let readyEffects = await coordinator.handle(.homeReady(epoch: homeEpoch))
        #expect(readyEffects == [.notifySupervisorReady])
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))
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
        #expect(effects == [.mountNativeBootScreen, .mountNativeHome(epoch: 1)])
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
        #expect(effects.contains(.mountNativeHome(epoch: newEpoch)))
    }

    @Test("Locking screen revokes parent console; exit requires supervisor maintenance confirmation")
    func parentAuthRevocationAndMaintenanceExit() async {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .mountNativeHome(homeEpoch) = boot[1] else { return }
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))

        #expect(await coordinator.handle(.parentUnlockRequested) == [.showParentAuthSheet])
        let grant = ParentAuthGrant(
            issuedAt: clock.now(),
            expiresAt: clock.now().addingTimeInterval(300),
            guiSessionId: 101
        )
        #expect(await coordinator.handle(.parentAuthSucceeded(grant: grant)) == [.showParentConsole(grant: grant)])

        #expect(await coordinator.handle(.sessionSuspended(reason: .screenLocked)) == [.dismissParentUI])
        _ = await coordinator.handle(.sessionResumed)
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

        _ = await coordinator.handle(.parentUnlockRequested)
        _ = await coordinator.handle(.parentAuthSucceeded(grant: grant))

        let opId = UUID()
        let reqEffects = await coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
        #expect(reqEffects == [.requestSupervisorMaintenance(operationId: opId)])

        let failEffects = await coordinator.handle(.maintenanceFailedOrUnknown(operationId: opId, message: "timeout"))
        #expect(failEffects.count == 1)
        if case .parentConsole = await coordinator.state {
            // Expected
        } else {
            Issue.record("Must stay in parentConsole when maintenance confirmation fails")
        }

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

        _ = await coordinator.handle(.parentUnlockRequested)
        let grant1 = ParentAuthGrant(
            issuedAt: clock.now(),
            expiresAt: clock.now().addingTimeInterval(300),
            guiSessionId: 101
        )
        _ = await coordinator.handle(.parentAuthSucceeded(grant: grant1))

        let before = await coordinator.authorizeParentAction(grantId: grant1.grantId)
        #expect(before.allowed == true)
        #expect(before.effects.isEmpty)

        clock.advance(by: 301)
        let after = await coordinator.authorizeParentAction(grantId: grant1.grantId)
        #expect(after.allowed == false)
        #expect(after.effects == [.dismissParentUI, .refreshHomeStatus(epoch: homeEpoch)])
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))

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

        _ = await coordinator.handle(.parentResumeLearningRequested)
        let afterResume = await coordinator.authorizeParentAction(grantId: grant2.grantId)
        #expect(afterResume.allowed == false)
        #expect(await coordinator.state == .home(homeEpoch: homeEpoch))
    }
}
