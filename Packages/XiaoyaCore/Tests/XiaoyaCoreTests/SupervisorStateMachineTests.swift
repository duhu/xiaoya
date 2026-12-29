import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Supervisor StateMachine")
struct SupervisorStateMachineTests {
    @Test("Failed maintenance writes preserve state and only the matching operation can be confirmed")
    func maintenanceConfirmationRequiresPersistence() throws {
        enum DiskError: Error { case writeFailed }
        var supervisor = SupervisorStateMachine()
        let request = SupervisorEvent.enterMaintenanceRequested(
            operationId: "request-1", reason: "parent_exit", currentGuiSessionId: 55
        )
        #expect(throws: DiskError.writeFailed) {
            try supervisor.handle(request, persistMaintenance: { _ in throw DiskError.writeFailed })
        }
        #expect(supervisor.state == .learning)
        #expect(!supervisor.queryMaintenance(operationId: "request-1").isMaintenance)

        var saved: MaintenanceRecord?
        let effects = try supervisor.handle(request) { saved = $0 }
        #expect(effects.isEmpty)
        #expect(saved?.guiSessionId == 55 && saved?.operationId == "request-1")
        #expect(supervisor.queryMaintenance(operationId: "request-1").isMaintenance)
        #expect(!supervisor.queryMaintenance(operationId: "different").isMaintenance)
        #expect(try supervisor.handle(request, persistMaintenance: { _ in throw DiskError.writeFailed }).isEmpty)

        #expect(throws: DiskError.writeFailed) {
            try supervisor.handle(.resumeLearningRequested(operationId: "resume"), persistMaintenance: { _ in
                throw DiskError.writeFailed
            })
        }
        #expect(supervisor.queryMaintenance(operationId: "request-1").isMaintenance)
    }

    @Test("A timed-out process that cannot be stopped leaves supervision in recovery")
    func stopsRetryingIfOldProcessCannotExit() {
        var supervisor = SupervisorStateMachine()
        _ = supervisor.handle(.launcherBootTimedOut(launchToken: "attempt"))
        let effects = supervisor.handle(.stalledLauncherCouldNotTerminate)
        #expect(effects == [.notifyAdminInterventionRequired(reason: "Timed-out Launcher could not be stopped")])
        #expect(supervisor.state == .recovery)
        #expect(supervisor.handle(.retryTimerFired).isEmpty)
    }

    @Test("Supervisor handles maintenance persistence across same session vs new login session")
    func supervisorMaintenanceAndSessionBinding() {
        let clock = MutableTestClock()
        var sup = SupervisorStateMachine(clock: clock)

        let startEffects = sup.handle(.supervisorStarted(currentGuiSessionId: 500, persistedMaintenance: nil))
        #expect(startEffects == [.launchMainApp(recoveryMode: false)])
        #expect(sup.state == .learning)

        let maintEffects = sup.handle(.enterMaintenanceRequested(
            operationId: "op-1",
            reason: "parent_exit",
            currentGuiSessionId: 500
        ))
        guard case let .persistMaintenance(record?) = maintEffects.first else {
            Issue.record("Expected persistMaintenance")
            return
        }
        #expect(sup.state == .maintenance)
        #expect(sup.handle(.launcherProcessExited(unexpected: false)).isEmpty)

        #expect(sup.handle(.enterMaintenanceRequested(
            operationId: "op-1",
            reason: "parent_exit",
            currentGuiSessionId: 500
        )).isEmpty)

        var supSameSession = SupervisorStateMachine(clock: clock)
        let sameEffects = supSameSession.handle(.supervisorStarted(
            currentGuiSessionId: 500,
            persistedMaintenance: record
        ))
        #expect(sameEffects.isEmpty)
        #expect(supSameSession.state == .maintenance)

        var supNewSession = SupervisorStateMachine(clock: clock)
        let newEffects = supNewSession.handle(.supervisorStarted(
            currentGuiSessionId: 501,
            persistedMaintenance: record
        ))
        #expect(newEffects == [.persistMaintenance(nil), .launchMainApp(recoveryMode: false)])
        #expect(supNewSession.state == .learning)

        var supervisorWithoutSessionID = SupervisorStateMachine(clock: clock)
        let unboundRecord = MaintenanceRecord(guiSessionId: 0, operationId: "unbound", reason: "parent_exit", enteredAt: clock.now())
        #expect(supervisorWithoutSessionID.handle(.supervisorStarted(currentGuiSessionId: 0, persistedMaintenance: unboundRecord))
            == [.persistMaintenance(nil), .launchMainApp(recoveryMode: false)])
    }

    @Test("Supervisor applies 1/2/4s backoff then enters recovery mode on 4th failure")
    func supervisorBackoffAndRecovery() {
        var sup = SupervisorStateMachine(clock: MutableTestClock())
        _ = sup.handle(.supervisorStarted(currentGuiSessionId: 600, persistedMaintenance: nil))

        #expect(sup.handle(.launcherProcessExited(unexpected: true)) == [.scheduleRetryTimer(delaySeconds: 1.0)])
        #expect(sup.state == .recovering)
        #expect(sup.handle(.retryTimerFired) == [.launchMainApp(recoveryMode: false)])

        #expect(sup.handle(.launcherBootTimedOut(launchToken: "t1")) == [.scheduleRetryTimer(delaySeconds: 2.0)])
        #expect(sup.handle(.launcherProcessExited(unexpected: true)) == [.scheduleRetryTimer(delaySeconds: 4.0)])

        let finalEffects = sup.handle(.launcherProcessExited(unexpected: true))
        #expect(sup.state == .recovery)
        #expect(finalEffects.first == .launchMainApp(recoveryMode: true))
        #expect(sup.handle(.launcherProcessExited(unexpected: true)).isEmpty)

        let resume = sup.handle(.resumeLearningRequested(operationId: "resume-1"))
        #expect(sup.state == .learning)
        #expect(sup.failureCount == 0)
        #expect(resume == [.persistMaintenance(nil), .launchMainApp(recoveryMode: false)])
    }
}
