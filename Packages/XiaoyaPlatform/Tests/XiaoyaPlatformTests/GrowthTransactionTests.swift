import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("Durable growth and study transactions")
struct GrowthTransactionTests {
    @Test("Queued focus sessions preserve the local study day")
    func focusStudyDay() throws {
        let instant = "2026-12-29T23:15:00Z"
        let date = try #require(ISO8601DateFormatter().date(from: instant))
        let old = PlatformGrowthSyncEvent(eventId: "1", kind: "focus_session", sourceAppId: "os.focus",
                                          createdAt: instant, payload: [:])
        #expect(old.payload["sessionDate"] == PlatformHomeworkTask.localDay(date))
        let known = PlatformGrowthSyncEvent(eventId: "2", kind: "focus_session", sourceAppId: "os.focus",
                                            createdAt: instant, payload: ["sessionDate": "2026-12-30"])
        #expect(known.payload["sessionDate"] == "2026-12-30")
    }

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
}

@Suite("Learning card snapshots")
struct LearningCardSnapshotTests {
    private let sample = """
        {
          "familyId":"demo",
          "learningCards":{
            "wallet":{"available":0,"locked":2,"spent":7,"earned":9,"manual":2,"opening":5,"auto":2},
            "catalog":[{"id":"001","name":"星海书鲸","subject":"阅读","description":"读完一章",
              "points":2,"earned":4,"bonusUsed":false,"round":{"on":true,"goal":3,"qty":1,"bonus":false}},
              {"id":"011","name":"金印灵猫","subject":"默写全对","description":"包含学校和在家默写全对，达标由家长手动发 1 张",
              "points":0,"earned":0,"bonusUsed":false,"manualOnly":true,"round":{"on":false,"goal":1,"qty":1,"bonus":false}}],
            "rules":{"001":{"on":false,"goal":5,"qty":2,"bonus":false},"011":{"on":false,"goal":1,"qty":1,"bonus":false}},
            "cardsOnly":true,"revision":3,"prices":{"scarf":2,"winter_cape":4}
          }
        }
        """

    @Test("Spending everything preserves the collection and the previous round")
    func cardProgress() throws {
        let snapshot = try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: Data(sample.utf8))
        let album = try #require(snapshot.learningCards)
        let whale = try #require(album.catalog.first)
        #expect(whale.isLit)
        #expect(!whale.isManualOnly)
        #expect(whale.remaining == 1)
        #expect(!album.isActive(whale))
        let cat = try #require(album.catalog.first(where: { $0.id == "011" }))
        #expect(cat.isManualOnly)
        #expect(!cat.isLit)
        #expect(album.wallet.available == 0)
        #expect(album.wallet.earned == album.wallet.spent + album.wallet.locked)
        #expect(album.price(for: "scarf") == 2)
        #expect(album.price(for: "unknown") == nil)
        let data = try JSONEncoder().encode(snapshot)
        #expect(try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: data).learningCards == album)
    }

    @Test("Legacy snapshots and collecting-only mode never offer card prices")
    func compatibility() throws {
        let legacy = try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: Data(#"{"familyId":"demo"}"#.utf8))
        #expect(legacy.learningCards == nil)
        let collecting = sample.replacingOccurrences(of: #""cardsOnly":true"#, with: #""cardsOnly":false"#)
        let snapshot = try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: Data(collecting.utf8))
        #expect(snapshot.learningCards?.price(for: "winter_cape") == nil)
    }

    @Test("A refused purchase returns the authoritative balance alongside accepted events")
    func receipt() throws {
        let body = """
        {"appliedEventIds":["study"],"skippedEventIds":["asset"],
         "eventErrors":{"asset":"INSUFFICIENT_CARDS"},"snapshot":\(sample)}
        """
        let receipt = try JSONDecoder().decode(PlatformGrowthSyncResponse.self, from: Data(body.utf8))
        #expect(receipt.snapshot?.learningCards?.wallet.available == 0)
        #expect(receipt.eventErrors?["asset"] == "INSUFFICIENT_CARDS")
        let old = Data(#"{"appliedEventIds":["study"],"skippedEventIds":[]}"#.utf8)
        #expect(try JSONDecoder().decode(PlatformGrowthSyncResponse.self, from: old).snapshot == nil)
    }

    @Test("Exam master card rules and manual issuance receipts decode and round-trip")
    func examMasterAndManualReceipt() throws {
        let payload = """
        {
          "duplicate":false,
          "issued":{
            "cardId":"014","name":"状元锦鲤","subject":"考试达人",
            "quantity":2,"reason":"数学考试 98 分","note":"单元测验满分冲刺",
            "examSubject":"数学","examScore":98,"firstLight":true,
            "newEarned":2,"newAvailable":11
          },
          "snapshot":{
            "familyId":"demo",
            "learningCards":{
              "wallet":{"available":11,"locked":0,"spent":0,"earned":11,"manual":2,"opening":5,"auto":4},
              "catalog":[
                {"id":"014","name":"状元锦鲤","subject":"考试达人",
                 "description":"每科考试达到 95 分及以上，达标可手动发卡",
                 "points":0,"earned":2,"bonusUsed":false,"manualOnly":true,"minScore":95,
                 "round":{"on":true,"goal":1,"qty":2,"bonus":false,"minScore":95,"description":""}}
              ],
              "rules":{"014":{"on":true,"goal":1,"qty":2,"bonus":false,"minScore":95,"description":""}},
              "cardsOnly":false,"revision":4,"prices":{"scarf":2}
            }
          }
        }
        """
        let decoded = try JSONDecoder().decode(PlatformManualCardIssueResponse.self, from: Data(payload.utf8))
        #expect(!decoded.duplicate)
        #expect(decoded.issued.cardId == "014")
        #expect(decoded.issued.name == "状元锦鲤")
        #expect(decoded.issued.quantity == 2)
        #expect(decoded.issued.examSubject == "数学")
        #expect(decoded.issued.examScore == 98)
        #expect(decoded.issued.firstLight)
        let album = try #require(decoded.snapshot.learningCards)
        let koi = try #require(album.catalog.first(where: { $0.id == "014" }))
        #expect(koi.isManualOnly)
        #expect(koi.requiredExamScore == 95)
        #expect(album.isActive(koi))
        #expect(koi.round.qty == 2)

        let req = PlatformManualCardIssueRequest(
            requestId: "req1234567890ab",
            cardId: "014",
            quantity: 3,
            reason: nil,
            note: "进步飞快",
            examSubject: "语文",
            examScore: 96.5
        )
        let encodedReq = try JSONEncoder().encode(req)
        #expect(try JSONDecoder().decode(PlatformManualCardIssueRequest.self, from: encodedReq) == req)
    }
}
