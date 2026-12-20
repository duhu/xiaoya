import Foundation
import GRDB

public enum HanziLookupSource: String, Codable, Sendable {
    case text
    case voice
}

struct HanziLookupEvent: Codable, Sendable {
    let eventId: String
    let character: String
    let source: HanziLookupSource
    let lookedUpAtMs: Int64
    let suggestedWord: String?

    init(
        eventId: String,
        character: String,
        source: HanziLookupSource,
        lookedUpAtMs: Int64,
        suggestedWord: String? = nil
    ) {
        self.eventId = eventId
        self.character = character
        self.source = source
        self.lookedUpAtMs = lookedUpAtMs
        self.suggestedWord = suggestedWord
    }
}

struct GRDBHanziLookupStore: Sendable {
    let database: XiaoyaDatabase

    func enqueue(_ event: HanziLookupEvent, owner: String) throws {
        let data = try JSONEncoder().encode(event)
        try database.writer.write { db in
            try db.execute(
                sql: "INSERT INTO hanzi_lookup_outbox (owner_key, event_id, payload) VALUES (?, ?, ?)",
                arguments: [owner, event.eventId, data]
            )
        }
    }

    func pending(owner: String) throws -> [HanziLookupEvent] {
        try database.writer.read { db in
            try Data.fetchAll(
                db, sql: "SELECT payload FROM hanzi_lookup_outbox WHERE owner_key = ? ORDER BY sequence LIMIT 100",
                arguments: [owner]
            ).map { try JSONDecoder().decode(HanziLookupEvent.self, from: $0) }
        }
    }

    func acknowledge(_ ids: [String], owner: String) throws {
        try database.writer.write { db in
            for id in ids {
                try db.execute(
                    sql: "DELETE FROM hanzi_lookup_outbox WHERE owner_key = ? AND event_id = ?",
                    arguments: [owner, id]
                )
            }
        }
    }
}
