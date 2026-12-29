import Foundation
import GRDB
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

@Suite("SQLite WAL, AdminPolicyStore & PBKDF2 PIN")
struct StorageAndSecurityTests {
    @Test("XiaoyaDatabase v6 migration drops legacy web-app tables cleanly")
    func databaseDropsLegacyWebAppTables() throws {
        let db = try XiaoyaDatabase.openInMemory()
        let tables: [String] = try db.writer.read { conn in
            try String.fetchAll(conn, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        }
        for dropped in [
            "app_documents", "app_summaries", "progress_checkpoints", "sync_outbox",
            "content_cache_index", "task_snapshots", "native_study_progress", "native_study_local_rewards"
        ] {
            #expect(!tables.contains(dropped))
        }
        for retained in [
            "auth_rate_limit", "native_growth_state", "native_growth_outbox",
            "hanzi_lookup_outbox", "chinese_study_snapshot", "chinese_study_outbox"
        ] {
            #expect(tables.contains(retained))
        }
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

        do {
            let db = try XiaoyaDatabase.openPersistent(at: dbFile)
            let verifier = ParentPinVerifier(database: db, clock: clock)

            #expect(try await verifier.verify(pin: "000000", against: record) == .invalidPin(failedCount: 1, lockoutSeconds: nil))
            #expect(try await verifier.verify(pin: "111111", against: record) == .invalidPin(failedCount: 2, lockoutSeconds: nil))
            #expect(try await verifier.verify(pin: "222222", against: record) == .invalidPin(failedCount: 3, lockoutSeconds: 10))
        }

        let db2 = try XiaoyaDatabase.openPersistent(at: dbFile)
        let verifier2 = ParentPinVerifier(database: db2, clock: clock)

        let locked = try await verifier2.verify(pin: "839201", against: record)
        if case let .lockedOut(remaining) = locked {
            #expect(remaining == 10)
        } else {
            Issue.record("Expected lockedOut after restart, got \(locked)")
        }

        clock.advance(by: 11)
        #expect(try await verifier2.verify(pin: "839201", against: record) == .authenticated)
        #expect(try await verifier2.currentRateLimit().failedCount == 0)
    }

    @Test("AdminPolicyStore prefers admin policy.json and fails closed on corrupt policy")
    func adminPolicyStorePrecedence() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("xiaoya-admin-\(UUID().uuidString)", isDirectory: true)
        let adminDir = base.appendingPathComponent("admin", isDirectory: true)
        try fm.createDirectory(at: adminDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let bundledPolicyURL = base.appendingPathComponent("DefaultPolicy.json")
        let bundled = LauncherPolicy(kioskEnabledByDefault: false, parentGrantTtlSeconds: 240)
        try JSONEncoder().encode(bundled).write(to: bundledPolicyURL)

        let store = AdminPolicyStore(adminDirectory: adminDir)

        let res1 = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(res1.source == .bundledDefault)
        #expect(res1.policy.kioskEnabledByDefault == false)
        #expect(res1.policy.parentGrantTtlSeconds == 240)

        let adminPolicy = LauncherPolicy(kioskEnabledByDefault: true, parentGrantTtlSeconds: 120)
        try JSONEncoder().encode(adminPolicy).write(to: store.policyFileURL)

        let res2 = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(res2.source == .adminDirectory)
        #expect(res2.policy.kioskEnabledByDefault == true)
        #expect(res2.policy.parentGrantTtlSeconds == 120)

        try Data(#"{"schemaVersion":2}"#.utf8).write(to: store.policyFileURL)
        let invalid = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(invalid.source == .adminCorruptFailClosed)
        #expect(invalid.policy.kioskEnabledByDefault == true)
        try Data("invalid JSON".utf8).write(to: store.policyFileURL)
        let corrupt = try store.loadEffectivePolicy(fallbackBundledURL: bundledPolicyURL)
        #expect(corrupt.source == .adminCorruptFailClosed)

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

    @Test("Debug builds isolate storage, admin policy, OTA updates, and Supervisor from Release")
    func debugBuildIsolationInvariants() {
        #expect(XiaoyaAppEnvironment.isDebugBuild == true)
        #expect(XiaoyaAppEnvironment.appSupportDirectoryName == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.userDataDirectory.lastPathComponent == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.pairingDirectory.path.hasSuffix("/XiaoyaLauncher-Debug/FamilyDevice"))
        #expect(XiaoyaAppEnvironment.cachesDirectory.lastPathComponent == "XiaoyaLauncher-Debug")
        #expect(XiaoyaAppEnvironment.allowsSystemAdminPolicy == false)
        #expect(XiaoyaAppEnvironment.allowsProductionAutoUpdate == false)
        #expect(XiaoyaAppEnvironment.allowsSupervisorIntegration == false)
        #expect(XiaoyaAppEnvironment.environmentBadgeText == "DEV")

        let defaultAdmin = AdminPolicyStore()
        #expect(defaultAdmin.adminDirectory.path.contains("XiaoyaLauncher-Debug"))
        #expect(defaultAdmin.adminDirectory.standardizedFileURL != AdminPolicyStore.defaultAdminDirectory.standardizedFileURL)
    }
}
