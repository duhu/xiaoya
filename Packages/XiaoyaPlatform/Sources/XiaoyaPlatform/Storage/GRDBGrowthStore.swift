import Foundation
import GRDB

public struct QueuedGrowthEvent: Identifiable, Codable, Equatable, Sendable {
    public let eventId: String
    public let kind: String
    public let sourceAppId: String
    public let createdAt: String
    public let scope: PlatformGrowthScope?
    public let payload: [String: String]

    public var id: String { eventId }

    public init(
        eventId: String = UUID().uuidString.lowercased(), kind: String, sourceAppId: String,
        createdAt: String = ISO8601DateFormatter().string(from: Date()), scope: PlatformGrowthScope?,
        payload: [String: String]
    ) {
        self.eventId = eventId
        self.kind = kind
        self.sourceAppId = sourceAppId
        self.createdAt = createdAt
        self.scope = scope
        self.payload = payload
    }
}

public struct GRDBGrowthStore: Sendable {
    private let database: XiaoyaDatabase

    public init(database: XiaoyaDatabase) {
        self.database = database
    }

    public func loadOrMigrate(snapshot: Data, events: [QueuedGrowthEvent]) throws -> Data {
        try database.writer.write { db in
            if let saved = try Data.fetchOne(db, sql: "SELECT snapshot FROM native_growth_state WHERE id = 1") {
                return saved
            }
            try Self.writeSnapshot(snapshot, db: db)
            for event in events {
                try Self.writeEvent(event, db: db)
            }
            return snapshot
        }
    }

    @discardableResult
    public func save(snapshot: Data, event: QueuedGrowthEvent? = nil) throws -> Bool {
        try database.writer.write { db in
            if let event, try !Self.writeEvent(event, db: db) { return false }
            try Self.writeSnapshot(snapshot, db: db)
            return true
        }
    }

    public func adoptLegacyDeviceQueue(for scope: PlatformGrowthScope) throws {
        guard scope.ownerKey != scope.legacyOwnerKey else { return }
        try database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE OR IGNORE native_growth_outbox SET owner_key = ? WHERE owner_key = ?
                    """,
                arguments: [scope.ownerKey, scope.legacyOwnerKey]
            )
            // Entries ignored by the update already exist in the verified account queue.
            try db.execute(sql: "DELETE FROM native_growth_outbox WHERE owner_key = ?", arguments: [scope.legacyOwnerKey])
        }
    }

    public func pending(for scope: PlatformGrowthScope, limit: Int) throws -> [QueuedGrowthEvent] {
        try database.writer.read { db in
            let rows = try Data.fetchAll(
                db,
                sql: "SELECT payload FROM native_growth_outbox WHERE owner_key IN (?, ?) ORDER BY sequence LIMIT ?",
                arguments: [scope.ownerKey, scope.legacyOwnerKey, limit]
            )
            return try rows.map { try JSONDecoder().decode(QueuedGrowthEvent.self, from: $0) }
        }
    }

    public func acknowledge(_ ids: Set<String>, scope: PlatformGrowthScope) throws {
        try database.writer.write { db in
            for id in ids {
                try db.execute(
                    sql: "DELETE FROM native_growth_outbox WHERE owner_key IN (?, ?) AND event_id = ?",
                    arguments: [scope.ownerKey, scope.legacyOwnerKey, id]
                )
            }
        }
    }

    public func nextLocalStudyReward() throws -> QueuedGrowthEvent? {
        try database.writer.read { db in
            let payload = try Data.fetchOne(
                db, sql: "SELECT payload FROM native_study_local_rewards WHERE consumed = 0 ORDER BY rowid LIMIT 1"
            )
            return try payload.map { try JSONDecoder().decode(QueuedGrowthEvent.self, from: $0) }
        }
    }

    public func applyLocalStudyReward(_ id: String, snapshot: Data) throws -> Bool {
        try database.writer.write { db in
            try db.execute(
                sql: "UPDATE native_study_local_rewards SET consumed = 1 WHERE event_id = ? AND consumed = 0",
                arguments: [id]
            )
            guard db.changesCount == 1 else { return false }
            try Self.writeSnapshot(snapshot, db: db)
            return true
        }
    }

    private static func writeSnapshot(_ snapshot: Data, db: Database) throws {
        try db.execute(
            sql: "INSERT INTO native_growth_state VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET snapshot = excluded.snapshot",
            arguments: [snapshot]
        )
    }

    @discardableResult
    private static func writeEvent(_ event: QueuedGrowthEvent, db: Database) throws -> Bool {
        try db.execute(
            sql: "INSERT OR IGNORE INTO native_growth_outbox (owner_key, event_id, payload) VALUES (?, ?, ?)",
            arguments: [event.scope?.ownerKey ?? "device-local", event.eventId, try JSONEncoder().encode(event)]
        )
        return db.changesCount == 1
    }
}
