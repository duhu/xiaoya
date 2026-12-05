import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("Durable growth and study transactions")
struct GrowthTransactionTests {
    @Test("Migration retains more than 200 events and a new device can drain the same account")
    func growthBacklogSurvives() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "xiaoya-growth-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appending(path: "growth.sqlite")
        let database = try XiaoyaDatabase.openPersistent(at: path)
        let store = GRDBGrowthStore(database: database)
        let url = try #require(URL(string: "http://127.0.0.1:8087"))
        let legacy = PlatformGrowthScope(serviceURL: url, deviceId: "old")
        let first = PlatformGrowthScope(serviceURL: url, deviceId: "old", studyScope: "ida")
        let second = PlatformGrowthScope(serviceURL: url, deviceId: "new", studyScope: "ida")
        let other = PlatformGrowthScope(serviceURL: url, deviceId: "new", studyScope: "idb")
        let snapshot = Data("fixture-snapshot".utf8)
        let events = (1...245).map {
            QueuedGrowthEvent(
                eventId: "fixture-" + String($0), kind: "focus_session", sourceAppId: "os.focus",
                scope: legacy, payload: ["minutes": "20"]
            )
        }
        #expect(try store.loadOrMigrate(snapshot: snapshot, events: events) == snapshot)
        try store.adoptLegacyDeviceQueue(for: first)
        let reopened = GRDBGrowthStore(database: try XiaoyaDatabase.openPersistent(at: path))
        #expect(try reopened.pending(for: other, limit: 1).isEmpty)
        let firstBatch = try reopened.pending(for: second, limit: 40)
        #expect(firstBatch.map(\.id) == Array(events.prefix(40)).map(\.id))
        try reopened.acknowledge(Set(firstBatch.map(\.id)), scope: second)
        #expect(try reopened.pending(for: second, limit: 300).count == 205)
        #expect(try reopened.loadOrMigrate(snapshot: Data(), events: events) == snapshot)
        #expect(try reopened.pending(for: second, limit: 300).count == 205)
    }

    @Test("Growth event and snapshot commit together")
    func growthSnapshotRollsBack() throws {
        let database = try XiaoyaDatabase.openInMemory()
        let store = GRDBGrowthStore(database: database)
        let snapshot = Data("previous".utf8)
        _ = try store.loadOrMigrate(snapshot: snapshot, events: [])
        try database.writer.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail_event BEFORE INSERT ON native_growth_outbox
                BEGIN SELECT RAISE(ABORT, 'test-only transaction failure'); END;
                """)
        }
        let event = QueuedGrowthEvent(kind: "focus_session", sourceAppId: "os.focus", scope: nil, payload: ["minutes": "20"])
        #expect(throws: (any Error).self) { try store.save(snapshot: Data("next".utf8), event: event) }
        #expect(try store.loadOrMigrate(snapshot: Data(), events: []) == snapshot)
    }

    @Test("A guest completion durably queues one local reward without a second bridge call")
    func guestRewardOutlivesClient() async throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: "xiaoya-study-\(UUID())")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let path = temp.appending(path: "data.sqlite")
        let database = try XiaoyaDatabase.openPersistent(at: path)
        let pairing = PlatformPairingClient(
            persistence: TestDeviceSession(), studyCacheDirectory: temp, studyDatabase: database
        ) { _ in throw URLError(.notConnectedToInternet) }
        try await completeTask(pairing, scope: nil)

        let reopened = GRDBGrowthStore(database: try XiaoyaDatabase.openPersistent(at: path))
        let reward = try #require(try reopened.nextLocalStudyReward())
        #expect(reward.payload["energy"] == "4")
        #expect(reward.payload["stars"] == "1")
        let snapshot = Data("reward-applied".utf8)
        #expect(try reopened.applyLocalStudyReward(reward.id, snapshot: snapshot))
        #expect(try !reopened.applyLocalStudyReward(reward.id, snapshot: Data()))
        try await completeTask(pairing, scope: nil)
        #expect(try reopened.nextLocalStudyReward() == nil)
    }

    @Test("A restarted client retries the same completion until a reward receipt arrives")
    func completionSurvivesAndRequiresReceipt() async throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: "xiaoya-study-\(UUID())")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        let path = temp.appending(path: "data.sqlite")
        let identity = """
            {"deviceId":"old","deviceName":"Test Mac","pairedAt":"2026-12-05T12:00:00Z","studyScope":"test-study"}
            """
        let session = TestDeviceSession()
        let offline = PlatformPairingClient(
            persistence: session, studyCacheDirectory: temp, studyDatabase: try XiaoyaDatabase.openPersistent(at: path)
        ) { request in
            let endpoint = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: endpoint, statusCode: 201, httpVersion: nil, headerFields: nil))
            return (Data(identity.utf8), response)
        }
        _ = try await offline.login(address: "http://127.0.0.1:8087", username: "parent", password: "fixture",
                                    deviceName: "Test Mac", launcherVersion: "1.0.2")
        try await completeTask(offline, scope: "test-study")

        let transport = CompletionFixture(entry: Self.finishedTask)
        let restarted = PlatformPairingClient(
            persistence: session, studyCacheDirectory: temp, studyDatabase: try XiaoyaDatabase.openPersistent(at: path)
        ) { try await transport.response(for: $0) }
        #expect(await restarted.syncPendingStudyProgress() == false)
        let waiting = try await restarted.updateStudyProgress(appId: "homework-2", operation: .read, scope: nil, entries: [])
        #expect(waiting.objectValue?["pending"] == .number(1))
        #expect(await restarted.syncPendingStudyProgress())
        let after = try await restarted.updateStudyProgress(appId: "homework-2", operation: .read, scope: nil, entries: [])
        #expect(after.objectValue?["pending"] == .number(0))
        let attempts = await transport.attempts
        #expect(attempts.count == 2)
        #expect(attempts.first == attempts.last)
    }

    private static let finishedTask: JSONValue = .object([
        "id": .string("task-one"), "title": .string("读书"), "subject": .string("阅读"), "done": .bool(true)
    ])

    private func completeTask(_ client: PlatformPairingClient, scope: String?) async throws {
        let saved = try await client.updateStudyProgress(
            appId: "homework-2", operation: .save, scope: scope, entries: [Self.finishedTask], completionId: "task-one"
        )
        #expect(saved.objectValue?["saved"] == .bool(true))
    }
}

private final class TestDeviceSession: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Data?

    func load() -> Data? { lock.withLock { value } }
    func save(_ data: Data) { lock.withLock { value = data } }
}

private actor CompletionFixture {
    private let entry: JSONValue
    private(set) var attempts: [[String: JSONValue]] = []

    init(entry: JSONValue) { self.entry = entry }

    func response(for request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let body = try #require(request.httpBody)
        let payload = try JSONDecoder().decode([String: JSONValue].self, from: body)
        #expect(payload["completions"]?.objectValue?["task-one"]?.stringValue != nil)
        attempts.append(payload)
        let endpoint = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: endpoint, statusCode: 200, httpVersion: nil, headerFields: nil))
        var data: [String: JSONValue] = ["entries": .array([entry])]
        if attempts.count > 1 { data["rewardReceipts"] = .array([.string("task-one")]) }
        return (try JSONEncoder().encode(data), response)
    }
}
