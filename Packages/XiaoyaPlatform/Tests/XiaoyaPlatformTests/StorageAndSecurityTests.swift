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

    @Test("Concurrent PIN attempts share a lockout and a newer credential invalidates it")
    func pinLimitIsAtomicAndResetsWhenRotated() async throws {
        let clock = PlatformTestClock()
        let database = try XiaoyaDatabase.openInMemory()
        let first = ParentPinVerifier(database: database, clock: clock)
        let second = ParentPinVerifier(database: database, clock: clock)
        let record = try #require(ParentPinVerifier.makeRecord(pin: "initial-fixture", iterations: 100_000, now: clock.now()))
        // 43 Chinese characters occupy 129 bytes and must never reach PBKDF2.
        let longPIN = String(repeating: "字", count: 43)
        #expect(ParentPinVerifier.makeRecord(pin: longPIN, iterations: 100_000) == nil)
        async let attemptOne = first.verify(pin: "wrong-one", against: record)
        async let attemptTwo = second.verify(pin: "wrong-two", against: record)
        async let attemptThree = first.verify(pin: longPIN, against: record)
        async let attemptFour = second.verify(pin: "wrong-four", against: record)
        let outcomes = try await [attemptOne, attemptTwo, attemptThree, attemptFour]
        #expect(outcomes.contains(.invalidPin(failedCount: 1, lockoutSeconds: nil)))
        #expect(outcomes.contains(.invalidPin(failedCount: 2, lockoutSeconds: nil)))
        #expect(outcomes.contains(.invalidPin(failedCount: 3, lockoutSeconds: 10)))
        #expect(outcomes.contains(.lockedOut(remainingSeconds: 10)))
        clock.advance(by: 1)
        let reset = try #require(ParentPinVerifier.makeRecord(pin: "rotated-fixture", iterations: 100_000, now: clock.now()))
        #expect(try await second.verify(pin: "rotated-fixture", against: reset) == .authenticated)
        #expect(try await first.currentRateLimit().failedCount == 0)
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

    @Test("Debug builds isolate storage, admin policy, OTA updates, and Supervisor from Release")
    func debugBuildIsolationInvariants() {
        #expect(XiaoyaAppEnvironment.isDebugBuild == true)
        #expect(XiaoyaAppEnvironment.appSupportDirectoryName == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.userDataDirectory.lastPathComponent == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.pairingDirectory.path.hasSuffix("/XiaoyaLauncher-Debug/FamilyDevice"))
        #expect(XiaoyaAppEnvironment.studyCacheDirectory.path.hasSuffix("/XiaoyaLauncher-Debug/StudyProgress"))
        #expect(XiaoyaAppEnvironment.cachesDirectory.lastPathComponent == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.allowsSystemAdminPolicy == false)
        #expect(XiaoyaAppEnvironment.allowsProductionAutoUpdate == false)
        #expect(XiaoyaAppEnvironment.allowsSupervisorIntegration == false)
        #expect(XiaoyaAppEnvironment.environmentBadgeText == "DEV")
        #expect(InstalledAppManager.defaultStorageRoot.lastPathComponent == "XiaoyaLauncher-Debug")

        // Default AdminPolicyStore() in Debug must never touch system-level /Library/Application Support/XiaoyaLauncher/
        let defaultAdmin = AdminPolicyStore()
        #expect(defaultAdmin.adminDirectory.path.contains("XiaoyaLauncher-Debug"))
        #expect(defaultAdmin.adminDirectory.standardizedFileURL != AdminPolicyStore.defaultAdminDirectory.standardizedFileURL)
    }
}
