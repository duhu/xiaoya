import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Offline Outbox & Supervisor StateMachine")
struct SyncAndSupervisorTests {
    @Test("Outbox enforces per-aggregate ordering, isolates permanent 4xx, and dedups on backend")
    func outboxOrderingAndIdempotency() async throws {
        let clock = MutableTestClock()
        let store = InMemoryProgressStore(clock: clock)
        let backend = MockLearningBackend(health: .online)

        let first = await store.saveProgressAtomically(
            appId: "demo-hello",
            taskId: "t1",
            appVersion: "1.0.0",
            checkpoint: ["page": .number(1)]
        )
        let second = await store.saveProgressAtomically(
            appId: "demo-hello",
            taskId: "t1",
            appVersion: "1.0.0",
            checkpoint: ["page": .number(2)]
        )

        // Only earliest pending event per aggregate is released
        let batch1 = await store.nextReadyEventsPerAggregate()
        #expect(batch1.map(\.eventId) == [first.event.eventId])

        // Backend idempotency: submitting same eventId twice only records once
        let ack1 = try await backend.submitOutboxEvent(first.event)
        let ack1Dup = try await backend.submitOutboxEvent(first.event)
        #expect(ack1.accepted == true)
        #expect(ack1Dup.conflictResolution == "duplicate_ignored")
        #expect(await backend.receivedEvents.count == 1)

        // Permanent error quarantines event 1 so event 2 is unblocked
        await store.markPermanentFailure(eventId: first.event.eventId, error: "400 bad schema")
        let batch2 = await store.nextReadyEventsPerAggregate()
        #expect(batch2.map(\.eventId) == [second.event.eventId])

        _ = try await backend.submitOutboxEvent(second.event)
        await store.markAcked(eventId: second.event.eventId)
        #expect(await store.pendingOutboxCount() == 0)
        #expect(await store.checkpoint(appId: "demo-hello", taskId: "t1")?.syncState == .synced)
    }

    @Test("Supervisor handles maintenance persistence across same session vs new login session")
    func supervisorMaintenanceAndSessionBinding() {
        let clock = MutableTestClock()
        var sup = SupervisorStateMachine(clock: clock)

        // Fresh login launches app
        let startEffects = sup.handle(.supervisorStarted(currentGuiSessionId: 500, persistedMaintenance: nil))
        #expect(startEffects == [.launchMainApp(recoveryMode: false)])
        #expect(sup.state == .learning)

        // Parent enters maintenance -> persisted; subsequent app exit does NOT relaunch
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

        // Duplicate enterMaintenance with same operationId is idempotent
        #expect(sup.handle(.enterMaintenanceRequested(
            operationId: "op-1",
            reason: "parent_exit",
            currentGuiSessionId: 500
        )).isEmpty)

        // Supervisor restart in SAME GUI session (500) preserves maintenance
        var supSameSession = SupervisorStateMachine(clock: clock)
        let sameEffects = supSameSession.handle(.supervisorStarted(
            currentGuiSessionId: 500,
            persistedMaintenance: record
        ))
        #expect(sameEffects.isEmpty)
        #expect(supSameSession.state == .maintenance)

        // Supervisor restart in NEW GUI session (501 after logout/login) invalidates maintenance and launches app
        var supNewSession = SupervisorStateMachine(clock: clock)
        let newEffects = supNewSession.handle(.supervisorStarted(
            currentGuiSessionId: 501,
            persistedMaintenance: record
        ))
        #expect(newEffects == [.persistMaintenance(nil), .launchMainApp(recoveryMode: false)])
        #expect(supNewSession.state == .learning)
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

        // 4th failure exceeds backoff ceiling -> enters recovery and stops aggressive loop
        let finalEffects = sup.handle(.launcherProcessExited(unexpected: true))
        #expect(sup.state == .recovery)
        #expect(finalEffects.first == .launchMainApp(recoveryMode: true))
        #expect(sup.handle(.launcherProcessExited(unexpected: true)).isEmpty)

        // Parent explicitly resuming learning clears failure count
        let resume = sup.handle(.resumeLearningRequested(operationId: "resume-1"))
        #expect(sup.state == .learning)
        #expect(sup.failureCount == 0)
        #expect(resume == [.persistMaintenance(nil), .launchMainApp(recoveryMode: false)])
    }
}
