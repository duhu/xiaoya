import Foundation
import Testing
@testable import XiaoyaCore
@testable import XiaoyaPlatform

final class PlatformTestClock: ClockProviding, @unchecked Sendable {
    private var current: Date
    init(start: Date = Date(timeIntervalSince1970: 1_764_650_000)) {
        self.current = start
    }
    func now() -> Date { current }
    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

@Suite("M1 GRDB SQLite WAL, AdminPolicyStore & PBKDF2 PIN")
struct StorageAndSecurityTests {
    @Test("GRDBProgressStore persists checkpoints, ordered Outbox, permanent 4xx isolation, and survives reopen")
    func grdbPersistenceAndOutboxOrdering() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-grdb-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let dbFile = dir.appendingPathComponent("xiaoya.sqlite")
        let clock = PlatformTestClock()

        // First process run: write two checkpoints and task snapshots
        let firstEventId: String
        let secondEventId: String
        do {
            let db = try XiaoyaDatabase.openPersistent(at: dbFile)
            let store = GRDBProgressStore(database: db, clock: clock)

            try await store.saveTaskSnapshots([
                RemoteTaskDTO(taskId: "hw-1", title: "数学口算", subject: "数学", appId: "demo-hello", status: "pending", revision: 2)
            ])

            let s1 = try await store.saveProgressAtomically(
                appId: "demo-hello",
                taskId: "hw-1",
                appVersion: "1.0.0",
                checkpoint: ["step": .number(1)]
            )
            let s2 = try await store.saveProgressAtomically(
                appId: "demo-hello",
                taskId: "hw-1",
                appVersion: "1.0.0",
                checkpoint: ["step": .number(2)]
            )
            firstEventId = s1.event.eventId
            secondEventId = s2.event.eventId
            #expect(s2.checkpoint.localRevision == 2)
            #expect(try await store.pendingOutboxCount() == 2)
        }

        // Reopen database (simulating app restart while offline)
        let db2 = try XiaoyaDatabase.openPersistent(at: dbFile)
        let store2 = GRDBProgressStore(database: db2, clock: clock)

        let tasks = try await store2.loadTaskSnapshots()
        #expect(tasks.count == 1)
        #expect(tasks.first?.taskId == "hw-1")

        let restoredCP = try await store2.checkpoint(appId: "demo-hello", taskId: "hw-1")
        #expect(restoredCP?.localRevision == 2)
        #expect(restoredCP?.syncState == .localSaved)

        // Only first pending event is emitted for hw-1
        let batch1 = try await store2.nextReadyEventsPerAggregate()
        #expect(batch1.map(\.eventId) == [firstEventId])

        // Transient failure backs off event 1
        try await store2.markTransientFailure(eventId: firstEventId, error: "503", backoffSeconds: 30)
        #expect(try await store2.nextReadyEventsPerAggregate().isEmpty)

        clock.advance(by: 31)
        #expect(try await store2.nextReadyEventsPerAggregate().map(\.eventId) == [firstEventId])

        // Permanent 4xx quarantines event 1 and unblocks event 2
        try await store2.markPermanentFailure(eventId: firstEventId, error: "400 invalid")
        let batch2 = try await store2.nextReadyEventsPerAggregate()
        #expect(batch2.map(\.eventId) == [secondEventId])

        try await store2.markAcked(eventId: secondEventId)
        #expect(try await store2.pendingOutboxCount() == 0)
        #expect(try await store2.checkpoint(appId: "demo-hello", taskId: "hw-1")?.syncState == .synced)
    }

    @Test("ParentPinVerifier enforces PBKDF2 verification and persistent escalating lockout across restarts")
    func parentPinPBKDF2AndPersistentLockout() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-pin-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let dbFile = dir.appendingPathComponent("xiaoya.sqlite")
        let clock = PlatformTestClock()
        let record = try #require(ParentPinVerifier.makeRecord(pin: "839201", iterations: 100_000, now: clock.now()))

        // 3 consecutive wrong PINs trigger 10s lockout
        do {
            let db = try XiaoyaDatabase.openPersistent(at: dbFile)
            let verifier = ParentPinVerifier(database: db, clock: clock)

            #expect(try await verifier.verify(pin: "000000", against: record) == .invalidPin(failedCount: 1, lockoutSeconds: nil))
            #expect(try await verifier.verify(pin: "111111", against: record) == .invalidPin(failedCount: 2, lockoutSeconds: nil))
            #expect(try await verifier.verify(pin: "222222", against: record) == .invalidPin(failedCount: 3, lockoutSeconds: 10))
        }

        // Reopen database (simulating child rebooting app to bypass lockout) -> STILL locked out!
        let db2 = try XiaoyaDatabase.openPersistent(at: dbFile)
        let verifier2 = ParentPinVerifier(database: db2, clock: clock)

        // Even the correct PIN is rejected while locked out
        let locked = try await verifier2.verify(pin: "839201", against: record)
        if case let .lockedOut(remaining) = locked {
            #expect(remaining == 10)
        } else {
            Issue.record("Expected lockedOut after restart, got \(locked)")
        }

        // Advance past 10s -> correct PIN succeeds and resets failure counter
        clock.advance(by: 11)
        #expect(try await verifier2.verify(pin: "839201", against: record) == .authenticated)
        #expect(try await verifier2.currentRateLimit().failedCount == 0)
    }

    @Test("AdminPolicyStore prefers admin policy.json and loads parent-auth.json safely")
    func adminPolicyStorePrecedence() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("xiaoya-admin-\(UUID().uuidString)", isDirectory: true)
        let adminDir = base.appendingPathComponent("admin", isDirectory: true)
        try fm.createDirectory(at: adminDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let bundledPolicyURL = base.appendingPathComponent("DefaultPolicy.json")
        let bundled = LauncherPolicy(apps: ["demo-hello": AppPolicyRule(enabled: true, allowedCapabilities: [.learningContextRead])])
        try JSONEncoder().encode(bundled).write(to: bundledPolicyURL)

        let store = AdminPolicyStore(adminDirectory: adminDir)

        // Without admin policy.json -> uses bundled default
        let res1 = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(res1.source == .bundledDefault)
        #expect(res1.policy.apps["demo-hello"]?.enabled == true)

        // With admin policy.json -> overrides bundled default
        let adminPolicy = LauncherPolicy(apps: ["demo-hello": AppPolicyRule(enabled: false)])
        try JSONEncoder().encode(adminPolicy).write(to: store.policyFileURL)

        let res2 = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(res2.source == .adminDirectory)
        #expect(res2.policy.apps["demo-hello"]?.enabled == false)

        // A present but invalid administrator policy must never re-enable bundled apps.
        try Data(#"{"schemaVersion":2,"apps":{}}"#.utf8).write(to: store.policyFileURL)
        let invalid = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(invalid.source == .adminCorruptFailClosed)
        #expect(invalid.policy.apps.isEmpty)
        try Data("invalid JSON".utf8).write(to: store.policyFileURL)
        let corrupt = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(corrupt.source == .adminCorruptFailClosed)
        #expect(corrupt.policy.apps.isEmpty)

        // Parent auth record written & loaded
        let authRecord = try #require(ParentPinVerifier.makeRecord(pin: "654321", iterations: 100_000))
        try JSONEncoder().encode(authRecord).write(to: store.parentAuthFileURL)
        #expect(store.loadParentAuthRecord()?.hashBase64 == authRecord.hashBase64)
    }

    @Test("A persisted task completion retains its existing progress checkpoint")
    func taskCompletionPreservesCheckpoint() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-completion-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appendingPathComponent("completion.sqlite")
        let store = GRDBProgressStore(database: try XiaoyaDatabase.openPersistent(at: url))
        let progress = try await store.saveProgressAtomically(
            appId: "demo-hello", taskId: "task-1", appVersion: "1.0.0", checkpoint: ["page": .number(5)]
        )
        let persistedProgress = try #require(await store.checkpoint(appId: "demo-hello", taskId: "task-1"))
        let completion = try await store.recordTaskCompletedAtomically(
            appId: "demo-hello", taskId: "task-1", appVersion: "1.0.0", summary: ["finished": .bool(true)], durationSec: 30
        )

        let reopened = GRDBProgressStore(database: try XiaoyaDatabase.openPersistent(at: url))
        #expect(try await reopened.checkpoint(appId: "demo-hello", taskId: "task-1") == persistedProgress)
        #expect(try await reopened.nextReadyEventsPerAggregate().map(\.eventId) == [progress.event.eventId])
        try await reopened.markAcked(eventId: progress.event.eventId)
        let pending = try await reopened.nextReadyEventsPerAggregate()
        #expect(pending.map(\.eventId) == [completion.eventId])
        #expect(pending.first?.eventType == .taskCompleted)
    }
}
