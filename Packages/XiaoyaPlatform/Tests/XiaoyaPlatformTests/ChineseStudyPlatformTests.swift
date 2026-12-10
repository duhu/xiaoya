import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

private final class InMemoryPairingPersistence: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func load() throws -> Data? {
        lock.withLock { data }
    }

    func save(_ data: Data) throws {
        lock.withLock { self.data = data }
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func modify<R>(_ body: (inout Value) -> R) -> R {
        lock.withLock { body(&value) }
    }

    var current: Value {
        lock.withLock { value }
    }
}

@Suite("Chinese Study GRDB Offline Cache & PlatformPairingClient Sync")
struct ChineseStudyPlatformTests {
    private let today = StudyDay(year: 2026, month: 12, day: 9)

    @Test("GRDBChineseStudyStore persists snapshots and FIFO outbox inside shared XiaoyaDatabase")
    func grdbSnapshotAndOutboxPersistence() throws {
        let db = try XiaoyaDatabase.openInMemory()
        let store = GRDBChineseStudyStore(database: db)

        let snapshot = ChineseStudyLocalSnapshot(
            day: today,
            words: [
                DictationWord(id: "w1", text: "暴风雨", pinyin: "bào fēng yǔ", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 2)
            ]
        )
        try store.saveSnapshot(snapshot, ownerKey: "local")
        let loaded = try store.loadSnapshot(ownerKey: "local")
        #expect(loaded == snapshot)

        let payload1 = try JSONEncoder().encode(ChineseStudyYesterdayFixPayload(recordId: "hc1", day: today))
        let payload2 = try JSONEncoder().encode(
            ChineseStudyDictationSessionPayload(
                sessionId: "sess-1",
                day: today,
                lessonIds: ["l11"],
                attempts: [ChineseStudyDictationAttemptPayload(text: "暴风雨", isWrong: false)]
            )
        )
        try store.enqueue(ChineseStudyOutboxItem(eventId: "e1", kind: .completeYesterdayFix, payload: payload1), ownerKey: "local")
        try store.enqueue(ChineseStudyOutboxItem(eventId: "e2", kind: .submitDictationSession, payload: payload2), ownerKey: "local")

        let pending = try store.pendingOutbox(ownerKey: "local")
        #expect(pending.map(\.eventId) == ["e1", "e2"])

        try store.acknowledge(eventIds: ["e1"], ownerKey: "local")
        let remaining = try store.pendingOutbox(ownerKey: "local")
        #expect(remaining.map(\.eventId) == ["e2"])
    }

    @Test("PlatformPairingClient drains Chinese study outbox with Idempotency-Key and tolerates 404 undeployed backend")
    func platformOutboxSyncAndGraceful404() async throws {
        let db = try XiaoyaDatabase.openInMemory()
        let persistence = InMemoryPairingPersistence()
        let statusBox = LockedBox<Int>(404)
        let receivedPaths = LockedBox<[String]>([])
        let receivedKeys = LockedBox<[String]>([])

        let client = PlatformPairingClient(
            persistence: persistence,
            studyDatabase: db,
            request: { req in
                let path = req.url?.path ?? ""
                if path.hasSuffix("/api/v1/device/login") {
                    let body = """
                    {"deviceId":"dev-1","deviceName":"Mac","pairedAt":"2026-12-09T00:00:00Z","studyScope":"fam-1"}
                    """.data(using: .utf8)!
                    let resp = HTTPURLResponse(url: req.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!
                    return (body, resp)
                }
                receivedPaths.modify { $0.append(path) }
                if let key = req.value(forHTTPHeaderField: "Idempotency-Key") {
                    receivedKeys.modify { $0.append(key) }
                }
                let code = statusBox.current
                let body = code == 404
                    ? #"{"error":{"code":"NOT_FOUND","message":"Not deployed"}}"#.data(using: .utf8)!
                    : #"{"ok":true}"#.data(using: .utf8)!
                let resp = HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                return (body, resp)
            }
        )

        _ = try await client.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "Mac",
            launcherVersion: "1.0.3"
        )
        let scope = PlatformGrowthScope(
            serviceURL: URL(string: "http://127.0.0.1:8087")!,
            deviceId: "dev-1",
            studyScope: "fam-1"
        )

        // 1. Undeployed backend (404) returns nil on fetch and preserves queued outbox items
        let fetched404 = try await client.fetchChineseStudyToday(day: today, scope: scope)
        #expect(fetched404 == nil)

        let fixPayload = try JSONEncoder().encode(ChineseStudyYesterdayFixPayload(recordId: "hc-0", day: today))
        try await client.enqueueChineseStudyAction(
            ChineseStudyOutboxItem(eventId: "evt-fix-1", kind: .completeYesterdayFix, payload: fixPayload)
        )

        let syncedWhile404 = await client.syncPendingChineseStudy()
        #expect(syncedWhile404 == false)
        let stillPending = try GRDBChineseStudyStore(database: db).pendingOutbox(ownerKey: scope.ownerKey)
        #expect(stillPending.count == 1)

        // 2. Once backend returns 200, outbox drains and acknowledges with Idempotency-Key
        statusBox.modify { $0 = 200 }
        let syncedNow = await client.syncPendingChineseStudy()
        #expect(syncedNow == true)
        #expect(receivedPaths.current.last?.hasSuffix("/api/v1/device/chinese-study/yesterday-fix/complete") == true)
        #expect(receivedKeys.current.last == "evt-fix-1")
        let afterDrain = try GRDBChineseStudyStore(database: db).pendingOutbox(ownerKey: scope.ownerKey)
        #expect(afterDrain.isEmpty)
    }

    @Test("Offline addWords outbox persists across fetch and defensive DTOs tolerate missing optional fields")
    func offlineAddWordsOutboxAndDefensiveDTODecoding() throws {
        // 1. Defensive decoding for sparse / null-heavy Growth v4 & AI grading payloads
        let sparseGiftJSON = #"{"id":"g1","title":"冰淇淋"}"#.data(using: .utf8)!
        let gift = try JSONDecoder().decode(PlatformGrowthGiftDTO.self, from: sparseGiftJSON)
        #expect(gift.id == "g1")
        #expect(gift.costType == "tickets")
        #expect(gift.isActive == true)

        let sparseRedemptionJSON = #"{"id":"r1","giftId":"g1","giftTitle":"冰淇淋","parentNote":null}"#.data(using: .utf8)!
        let redemption = try JSONDecoder().decode(PlatformGrowthGiftRedemptionDTO.self, from: sparseRedemptionJSON)
        #expect(redemption.status == "pending")
        #expect(redemption.parentNote == "")

        let sparseAIGradeJSON = #"{"items":[{"text":"蝴蝶","isWrong":false},{"text":"蝴蝶","isWrong":true}]}"#.data(using: .utf8)!
        let grade = try JSONDecoder().decode(ChineseStudyDictationAIGradeResponse.self, from: sparseAIGradeJSON)
        #expect(grade.items.count == 2)
        // Duplicate words from VLM receive distinct Identifiable UUIDs so SwiftUI ForEach never collides
        #expect(grade.items[0].id != grade.items[1].id)
        #expect(grade.wrongCount == 1)

        // 2. Offline .addWords outbox item round-trips cleanly through GRDBChineseStudyStore
        let db = try XiaoyaDatabase.openInMemory()
        let store = GRDBChineseStudyStore(database: db)
        let payload = try JSONEncoder().encode(
            ChineseStudyAddWordsPayload(words: ["和平", "温和"], day: StudyDay(year: 2026, month: 12, day: 10))
        )
        try store.enqueue(ChineseStudyOutboxItem(eventId: "add-1", kind: .addWords, payload: payload), ownerKey: "owner-1")
        let pending = try store.pendingOutbox(ownerKey: "owner-1")
        #expect(pending.count == 1)
        #expect(pending[0].kind == .addWords)
    }
}
