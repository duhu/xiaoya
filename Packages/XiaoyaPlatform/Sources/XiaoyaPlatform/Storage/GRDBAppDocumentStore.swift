import Foundation
import GRDB
import XiaoyaCore

public actor GRDBAppDocumentStore: AppDocumentStoreProtocol {
    private let database: XiaoyaDatabase
    private let clock: any ClockProviding

    public init(database: XiaoyaDatabase, clock: any ClockProviding = SystemClock()) {
        self.database = database
        self.clock = clock
    }

    public func loadDocumentAndSummary(appId: String) async throws -> AppDocumentSnapshot {
        try await database.writer.read { db in
            let doc = try Self.fetchDocument(db: db, appId: appId)
            let summary = try Self.fetchSummary(db: db, appId: appId)
            return AppDocumentSnapshot(appId: appId, document: doc, summary: summary)
        }
    }

    public func saveDocumentAtomically(
        appId: String,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult {
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000)
        let payloadData = try JSONEncoder().encode(document)
        let payloadJSON = String(decoding: payloadData, as: UTF8.self)

        return try await database.writer.write { db in
            let currentRevision = try Int.fetchOne(
                db,
                sql: "SELECT revision FROM app_documents WHERE app_id = ?",
                arguments: [appId]
            ) ?? 0

            if let expectedRevision, expectedRevision != currentRevision {
                throw AppDocumentError.revisionConflict(expected: expectedRevision, actual: currentRevision)
            }

            let nextRevision = currentRevision + 1
            try db.execute(
                sql: """
                INSERT INTO app_documents (app_id, revision, payload_json, updated_at_ms)
                VALUES (?, ?, ?, ?)
                ON CONFLICT(app_id) DO UPDATE SET
                    revision = excluded.revision,
                    payload_json = excluded.payload_json,
                    updated_at_ms = excluded.updated_at_ms
                """,
                arguments: [appId, nextRevision, payloadJSON, nowMs]
            )

            switch summaryUpdate {
            case .unchanged:
                break
            case .clear:
                try db.execute(sql: "DELETE FROM app_summaries WHERE app_id = ?", arguments: [appId])
            case let .upsert(input):
                try Self.upsertSummary(db: db, appId: appId, input: input, updatedAtMs: nowMs)
            }

            let latestSummary = try Self.fetchSummary(db: db, appId: appId)
            return AppDocumentSaveResult(
                savedRevision: nextRevision,
                updatedAtMs: nowMs,
                summary: latestSummary
            )
        }
    }

    public func publishSummary(
        appId: String,
        summary: AppSummaryInput?
    ) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64) {
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000)
        return try await database.writer.write { db in
            if let input = summary {
                try Self.upsertSummary(db: db, appId: appId, input: input, updatedAtMs: nowMs)
                let record = try Self.fetchSummary(db: db, appId: appId)
                return (record, nowMs)
            } else {
                try db.execute(sql: "DELETE FROM app_summaries WHERE app_id = ?", arguments: [appId])
                return (nil, nowMs)
            }
        }
    }

    public func loadSummaries(forAppIds appIds: [String]) async throws -> [String: AppSummaryRecord] {
        guard !appIds.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let placeholders = Array(repeating: "?", count: appIds.count).joined(separator: ", ")
            let rows = try Row.fetchAll(
                db,
                sql: """
                SELECT app_id, title, subtitle, badge, tone,
                       progress_current, progress_total,
                       clock_mode, clock_target_ms, clock_label, updated_at_ms
                FROM app_summaries
                WHERE app_id IN (\(placeholders))
                """,
                arguments: StatementArguments(appIds)
            )
            var result: [String: AppSummaryRecord] = [:]
            for row in rows {
                if let record = Self.decodeSummary(row: row) {
                    result[record.appId] = record
                }
            }
            return result
        }
    }

    public func deleteAppData(appId: String) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM app_documents WHERE app_id = ?", arguments: [appId])
            try db.execute(sql: "DELETE FROM app_summaries WHERE app_id = ?", arguments: [appId])
        }
    }

    private static func fetchDocument(db: Database, appId: String) throws -> AppDocumentRecord? {
        guard let row = try Row.fetchOne(
            db,
            sql: "SELECT app_id, revision, payload_json, updated_at_ms FROM app_documents WHERE app_id = ?",
            arguments: [appId]
        ) else {
            return nil
        }
        let payloadJSON: String = row["payload_json"]
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: Data(payloadJSON.utf8))
        return AppDocumentRecord(
            appId: row["app_id"],
            revision: row["revision"],
            document: decoded,
            updatedAtMs: row["updated_at_ms"]
        )
    }

    private static func fetchSummary(db: Database, appId: String) throws -> AppSummaryRecord? {
        guard let row = try Row.fetchOne(
            db,
            sql: """
            SELECT app_id, title, subtitle, badge, tone,
                   progress_current, progress_total,
                   clock_mode, clock_target_ms, clock_label, updated_at_ms
            FROM app_summaries
            WHERE app_id = ?
            """,
            arguments: [appId]
        ) else {
            return nil
        }
        return decodeSummary(row: row)
    }

    private static func upsertSummary(
        db: Database,
        appId: String,
        input: AppSummaryInput,
        updatedAtMs: Int64
    ) throws {
        try db.execute(
            sql: """
            INSERT INTO app_summaries (
                app_id, title, subtitle, badge, tone,
                progress_current, progress_total,
                clock_mode, clock_target_ms, clock_label, updated_at_ms
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(app_id) DO UPDATE SET
                title = excluded.title,
                subtitle = excluded.subtitle,
                badge = excluded.badge,
                tone = excluded.tone,
                progress_current = excluded.progress_current,
                progress_total = excluded.progress_total,
                clock_mode = excluded.clock_mode,
                clock_target_ms = excluded.clock_target_ms,
                clock_label = excluded.clock_label,
                updated_at_ms = excluded.updated_at_ms
            """,
            arguments: [
                appId,
                input.title,
                input.subtitle,
                input.badge,
                input.tone.rawValue,
                input.progress?.current,
                input.progress?.total,
                input.clockAnchor?.mode.rawValue,
                input.clockAnchor?.targetEpochMs,
                input.clockAnchor?.label,
                updatedAtMs
            ]
        )
    }

    private static func decodeSummary(row: Row) -> AppSummaryRecord? {
        let appId: String = row["app_id"]
        let title: String = row["title"]
        let subtitle: String? = row["subtitle"]
        let badge: String? = row["badge"]
        let rawTone: String = row["tone"]
        let tone = SummaryTone(rawValue: rawTone) ?? .neutral

        let progress: SummaryProgress?
        if let cur: Int = row["progress_current"], let total: Int = row["progress_total"], total > 0, cur >= 0, cur <= total {
            progress = SummaryProgress(current: cur, total: total)
        } else {
            progress = nil
        }

        let clockAnchor: SummaryClockAnchor?
        if
            let modeStr: String = row["clock_mode"],
            let mode = SummaryClockMode(rawValue: modeStr),
            let targetMs: Int64 = row["clock_target_ms"],
            targetMs > 0
        {
            clockAnchor = SummaryClockAnchor(mode: mode, targetEpochMs: targetMs, label: row["clock_label"])
        } else {
            clockAnchor = nil
        }

        return AppSummaryRecord(
            appId: appId,
            title: title,
            subtitle: subtitle,
            badge: badge,
            tone: tone,
            progress: progress,
            clockAnchor: clockAnchor,
            updatedAtMs: row["updated_at_ms"]
        )
    }
}
