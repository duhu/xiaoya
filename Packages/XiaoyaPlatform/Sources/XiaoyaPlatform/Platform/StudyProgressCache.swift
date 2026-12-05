import CryptoKit
import Foundation
import GRDB
import XiaoyaCore

struct StudyProgressCache: Codable {
    struct State: Codable {
        var records: [JSONValue] = []
        var pending: [JSONValue] = []
        var rewardTimes: [String: String]?
        var unshownConflicts: [JSONValue]?

        func completionReward(id: String, appId: String, at timestamp: String) -> QueuedGrowthEvent? {
            guard let entry = records.first(where: { Self.id($0) == id }),
                  let revision = Self.revision(entry, appId: appId) else { return nil }
            let minutes: Int
            let energy: Int
            switch appId {
            case "homework-2" where revision == 1:
                minutes = 10
                energy = 4
            case "vocab-trainer" where revision == 5:
                guard case let .array(answers) = entry.objectValue?["answers"] else { return nil }
                minutes = 8
                energy = max(3, answers.filter { $0 == .bool(true) }.count)
            case "chinese-dictation" where revision == 4:
                minutes = 8
                energy = 4
            default:
                return nil
            }
            let digest = SHA256.hash(data: Data("\(appId):\(id)".utf8))
            let eventId = "study-" + digest.map { String(format: "%02x", $0) }.joined()
            return QueuedGrowthEvent(
                eventId: eventId, kind: "app_growth", sourceAppId: appId, createdAt: timestamp,
                scope: nil, payload: ["minutes": String(minutes), "energy": String(energy), "stars": "1"]
            )
        }

        func completions(in entries: [JSONValue]) -> [String: String] {
            let ids = Set(entries.compactMap(Self.id))
            return (rewardTimes ?? [:]).filter { ids.contains($0.key) }
        }

        mutating func apply(_ entries: [JSONValue], appId: String, enqueue: Bool) {
            let entries = entries.filter { Self.revision($0, appId: appId) != nil && Self.id($0) != nil }
            records = Self.merge(records, entries, appId: appId)
            if enqueue {
                pending = Self.merge(pending, entries, appId: appId)
            }
        }

        mutating func receive(
            _ remote: [JSONValue], acknowledged: [JSONValue], rewardReceipts: Set<String>, appId: String
        ) {
            pending.removeAll { acknowledged.contains($0) }
            rewardTimes = rewardTimes?.filter { !rewardReceipts.contains($0.key) }
            records = Self.merge(remote, pending, appId: appId)
        }

        func response(
            scope: String?, saved: Bool = false, synced: Bool = false, conflicts: [JSONValue] = [],
            rewardReceipts: Set<String> = []
        ) -> JSONValue {
            .object([
                "scope": scope.map(JSONValue.string) ?? .null,
                "entries": .array(records),
                "pending": .number(Double(pending.count)),
                "saved": .bool(saved),
                "synced": .bool(synced),
                "conflicts": .array(conflicts),
                "rewardReceipts": .array(rewardReceipts.sorted().map(JSONValue.string))
            ])
        }

        private static func id(_ entry: JSONValue) -> String? {
            guard let id = entry.objectValue?["id"]?.stringValue,
                  id.range(of: "^[A-Za-z0-9_-]{1,80}$", options: .regularExpression) != nil else { return nil }
            return id
        }

        private static func revision(_ entry: JSONValue, appId: String) -> Int? {
            guard let value = entry.objectValue else { return nil }
            switch appId {
            case "homework-2":
                guard Set(value.keys) == ["id", "subject", "title", "done"],
                      let title = value["title"]?.stringValue, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      title.unicodeScalars.count <= 120,
                      let subject = value["subject"]?.stringValue, ["语文", "数学", "英语", "阅读"].contains(subject),
                      case let .bool(done) = value["done"] else { return nil }
                return done ? 1 : 0
            case "vocab-trainer":
                guard Set(value.keys) == ["id", "answers"],
                      case let .array(answers) = value["answers"], (1...5).contains(answers.count),
                      answers.allSatisfy({ $0 == .bool(true) || $0 == .bool(false) }) else { return nil }
                return answers.count
            case "chinese-dictation":
                guard Set(value.keys) == ["id", "step"],
                      let step = value["step"]?.intValue, (1...4).contains(step) else { return nil }
                return step
            default:
                return nil
            }
        }

        private static func merge(_ base: [JSONValue], _ updates: [JSONValue], appId: String) -> [JSONValue] {
            var merged = base
            var index: [String: Int] = [:]
            for (offset, entry) in base.enumerated() {
                if let id = Self.id(entry) { index[id] = offset }
            }
            for entry in updates {
                guard let id = Self.id(entry), let revision = Self.revision(entry, appId: appId) else { continue }
                guard let offset = index[id] else {
                    index[id] = merged.endIndex
                    merged.append(entry)
                    continue
                }
                let old = merged[offset]
                guard revision > (Self.revision(old, appId: appId) ?? -1) else { continue }
                if appId == "vocab-trainer",
                   case let .array(existing) = old.objectValue?["answers"],
                   case let .array(incoming) = entry.objectValue?["answers"] {
                    merged[offset] = .object(["id": .string(id), "answers": .array(existing + incoming.dropFirst(existing.count))])
                } else {
                    merged[offset] = entry
                }
            }
            return merged
        }
    }

    var states: [String: State] = [:]
    var adoptedLocal = false

    static func load(_ file: DeviceCredentialFile) throws -> Self {
        guard let data = try file.load() else { return Self() }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func save(_ file: DeviceCredentialFile) throws {
        try file.save(JSONEncoder().encode(self))
    }
}


struct GRDBStudyProgressStore: Sendable {
    let database: XiaoyaDatabase

    func load(appId: String, legacyFile: DeviceCredentialFile) throws -> StudyProgressCache {
        if let data = try database.writer.read({ db in
            try Data.fetchOne(db, sql: "SELECT cache FROM native_study_progress WHERE app_id = ?", arguments: [appId])
        }) {
            return try JSONDecoder().decode(StudyProgressCache.self, from: data)
        }
        let cache = try StudyProgressCache.load(legacyFile)
        try save(cache, appId: appId)
        return cache
    }

    func save(_ cache: StudyProgressCache, appId: String, localReward: QueuedGrowthEvent? = nil) throws {
        let data = try JSONEncoder().encode(cache)
        try database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO native_study_progress (app_id, cache) VALUES (?, ?)
                    ON CONFLICT(app_id) DO UPDATE SET cache = excluded.cache
                    """,
                arguments: [appId, data]
            )
            if let localReward {
                try db.execute(
                    sql: "INSERT OR IGNORE INTO native_study_local_rewards (event_id, payload) VALUES (?, ?)",
                    arguments: [localReward.eventId, try JSONEncoder().encode(localReward)]
                )
            }
        }
    }
}
