import Foundation
import GRDB
import XiaoyaCore

public final class GRDBProgressStore: ProgressStoreProtocol, Sendable {
    private let database: XiaoyaDatabase
    private let clock: any ClockProviding

    public init(database: XiaoyaDatabase, clock: any ClockProviding = SystemClock()) {
        self.database = database
        self.clock = clock
    }

    public func checkpoint(appId: String, taskId: String?) async throws -> ProgressCheckpoint? {
        let key = ProgressCheckpoint.key(appId: appId, taskId: taskId)
        return try await database.writer.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT app_id, task_id, app_version, local_revision, checkpoint_json, sync_state, updated_at_ms
                    FROM progress_checkpoints
                    WHERE checkpoint_key = ?
                    """,
                arguments: [key]
            ) else {
                return nil
            }
            let cpJSON: String = row["checkpoint_json"]
            let cpDict = (try? JSONDecoder().decode([String: JSONValue].self, from: Data(cpJSON.utf8))) ?? [:]
            let syncRaw: String = row["sync_state"]
            let updatedMs: Int64 = row["updated_at_ms"]
            return ProgressCheckpoint(
                appId: row["app_id"],
                taskId: row["task_id"],
                appVersion: row["app_version"],
                localRevision: row["local_revision"],
                checkpoint: cpDict,
                syncState: SyncState(rawValue: syncRaw) ?? .localSaved,
                updatedAt: Date(timeIntervalSince1970: Double(updatedMs) / 1000.0)
            )
        }
    }

    public func pendingOutboxCount() async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM sync_outbox WHERE status = 'pending'"
            ) ?? 0
        }
    }

    public func saveProgressAtomically(
        appId: String,
        taskId: String?,
        appVersion: String,
        checkpoint: [String: JSONValue]
    ) async throws -> (checkpoint: ProgressCheckpoint, event: OutboxEvent) {
        let now = clock.now()
        let nowMs = Int64(now.timeIntervalSince1970 * 1000.0)
        let key = ProgressCheckpoint.key(appId: appId, taskId: taskId)
        let checkpointData = try JSONEncoder().encode(checkpoint)
        let checkpointJSON = String(decoding: checkpointData, as: UTF8.self)
        let eventId = UUID().uuidString

        return try await database.writer.write { db in
            let currentRev = try Int.fetchOne(
                db,
                sql: "SELECT local_revision FROM progress_checkpoints WHERE checkpoint_key = ?",
                arguments: [key]
            ) ?? 0
            let nextRev = currentRev + 1

            try db.execute(
                sql: """
                    INSERT INTO progress_checkpoints
                        (checkpoint_key, app_id, task_id, app_version, local_revision, checkpoint_json, sync_state, updated_at_ms)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(checkpoint_key) DO UPDATE SET
                        app_version = excluded.app_version,
                        local_revision = excluded.local_revision,
                        checkpoint_json = excluded.checkpoint_json,
                        sync_state = excluded.sync_state,
                        updated_at_ms = excluded.updated_at_ms
                    """,
                arguments: [
                    key, appId, taskId, appVersion, nextRev, checkpointJSON,
                    SyncState.localSaved.rawValue, nowMs
                ]
            )

            let payload: [String: JSONValue] = [
                "localRevision": .number(Double(nextRev)),
                "checkpoint": .object(checkpoint)
            ]
            let payloadData = try JSONEncoder().encode(payload)
            let payloadJSON = String(decoding: payloadData, as: UTF8.self)

            try db.execute(
                sql: """
                    INSERT INTO sync_outbox
                        (event_id, event_type, aggregate_key, app_id, task_id, app_version, payload_json, occurred_at_ms, retry_count, next_retry_at_ms, status)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 'pending')
                    """,
                arguments: [
                    eventId,
                    OutboxEventType.progressSaved.rawValue,
                    key,
                    appId,
                    taskId,
                    appVersion,
                    payloadJSON,
                    nowMs,
                    nowMs
                ]
            )
            let seq = db.lastInsertedRowID

            let savedCP = ProgressCheckpoint(
                appId: appId,
                taskId: taskId,
                appVersion: appVersion,
                localRevision: nextRev,
                checkpoint: checkpoint,
                syncState: .localSaved,
                updatedAt: now
            )
            let event = OutboxEvent(
                seq: seq,
                eventId: eventId,
                eventType: .progressSaved,
                aggregateKey: key,
                appId: appId,
                taskId: taskId,
                appVersion: appVersion,
                payload: payload,
                occurredAt: now
            )
            return (savedCP, event)
        }
    }

    public func recordTaskCompletedAtomically(
        appId: String,
        taskId: String?,
        appVersion: String,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> OutboxEvent {
        let now = clock.now()
        let nowMs = Int64(now.timeIntervalSince1970 * 1000.0)
        let key = ProgressCheckpoint.key(appId: appId, taskId: taskId)
        let eventId = UUID().uuidString

        let payload: [String: JSONValue] = [
            "durationSec": .number(Double(durationSec)),
            "summary": .object(summary)
        ]
        let payloadData = try JSONEncoder().encode(payload)
        let payloadJSON = String(decoding: payloadData, as: UTF8.self)

        return try await database.writer.write { db in
            // Preserve existing checkpoint_json intact; only mark sync_state as local_saved until outbox drains.
            try db.execute(
                sql: """
                    UPDATE progress_checkpoints
                    SET sync_state = ?
                    WHERE checkpoint_key = ? AND sync_state = ?
                    """,
                arguments: [SyncState.localSaved.rawValue, key, SyncState.synced.rawValue]
            )

            try db.execute(
                sql: """
                    INSERT INTO sync_outbox
                        (event_id, event_type, aggregate_key, app_id, task_id, app_version, payload_json, occurred_at_ms, retry_count, next_retry_at_ms, status)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 'pending')
                    """,
                arguments: [
                    eventId,
                    OutboxEventType.taskCompleted.rawValue,
                    key,
                    appId,
                    taskId,
                    appVersion,
                    payloadJSON,
                    nowMs,
                    nowMs
                ]
            )
            let seq = db.lastInsertedRowID

            return OutboxEvent(
                seq: seq,
                eventId: eventId,
                eventType: .taskCompleted,
                aggregateKey: key,
                appId: appId,
                taskId: taskId,
                appVersion: appVersion,
                payload: payload,
                occurredAt: now
            )
        }
    }

    public func nextReadyEventsPerAggregate() async throws -> [OutboxEvent] {
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000.0)
        return try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT seq, event_id, event_type, aggregate_key, app_id, task_id, app_version,
                           payload_json, occurred_at_ms, retry_count, next_retry_at_ms, status, last_error
                    FROM sync_outbox
                    WHERE status = 'pending'
                    ORDER BY seq ASC
                    """
            )
            var firstByAggregate: [String: Row] = [:]
            for row in rows {
                let agg: String = row["aggregate_key"]
                if firstByAggregate[agg] == nil {
                    firstByAggregate[agg] = row
                }
            }
            var ready: [OutboxEvent] = []
            for row in firstByAggregate.values {
                let nextRetryMs: Int64 = row["next_retry_at_ms"]
                guard nextRetryMs <= nowMs else { continue }
                let payloadJSON: String = row["payload_json"]
                let payload = (try? JSONDecoder().decode([String: JSONValue].self, from: Data(payloadJSON.utf8))) ?? [:]
                let typeRaw: String = row["event_type"]
                let statusRaw: String = row["status"]
                let occurredMs: Int64 = row["occurred_at_ms"]
                ready.append(OutboxEvent(
                    seq: row["seq"],
                    eventId: row["event_id"],
                    eventType: OutboxEventType(rawValue: typeRaw) ?? .progressSaved,
                    aggregateKey: row["aggregate_key"],
                    appId: row["app_id"],
                    taskId: row["task_id"],
                    appVersion: row["app_version"],
                    payload: payload,
                    occurredAt: Date(timeIntervalSince1970: Double(occurredMs) / 1000.0),
                    retryCount: row["retry_count"],
                    nextRetryAt: Date(timeIntervalSince1970: Double(nextRetryMs) / 1000.0),
                    status: OutboxStatus(rawValue: statusRaw) ?? .pending,
                    lastError: row["last_error"]
                ))
            }
            return ready.sorted { $0.seq < $1.seq }
        }
    }

    public func markAcked(eventId: String) async throws {
        try await database.writer.write { db in
            guard let aggregateKey = try String.fetchOne(
                db,
                sql: "SELECT aggregate_key FROM sync_outbox WHERE event_id = ?",
                arguments: [eventId]
            ) else {
                return
            }
            try db.execute(
                sql: "UPDATE sync_outbox SET status = 'acked' WHERE event_id = ?",
                arguments: [eventId]
            )
            let remaining = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM sync_outbox WHERE aggregate_key = ? AND status = 'pending'",
                arguments: [aggregateKey]
            ) ?? 0
            if remaining == 0 {
                try db.execute(
                    sql: "UPDATE progress_checkpoints SET sync_state = ? WHERE checkpoint_key = ?",
                    arguments: [SyncState.synced.rawValue, aggregateKey]
                )
            }
        }
    }

    public func markTransientFailure(eventId: String, error: String, backoffSeconds: TimeInterval) async throws {
        let nextMs = Int64(clock.now().addingTimeInterval(backoffSeconds).timeIntervalSince1970 * 1000.0)
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE sync_outbox
                    SET retry_count = retry_count + 1,
                        next_retry_at_ms = ?,
                        last_error = ?
                    WHERE event_id = ?
                    """,
                arguments: [nextMs, error, eventId]
            )
        }
    }

    public func markPermanentFailure(eventId: String, error: String) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE sync_outbox
                    SET status = 'failed_permanent',
                        last_error = ?
                    WHERE event_id = ?
                    """,
                arguments: [error, eventId]
            )
        }
    }

    public func saveTaskSnapshots(_ tasks: [RemoteTaskDTO]) async throws {
        let nowMs = Int64(clock.now().timeIntervalSince1970 * 1000.0)
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM task_snapshots")
            for task in tasks {
                let data = try JSONEncoder().encode(task)
                let json = String(decoding: data, as: UTF8.self)
                try db.execute(
                    sql: """
                        INSERT INTO task_snapshots
                            (task_id, title, subject, app_id, status, server_revision, payload_json, synced_at_ms)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        task.taskId, task.title, task.subject, task.appId,
                        task.status, task.revision, json, nowMs
                    ]
                )
            }
        }
    }

    public func loadTaskSnapshots() async throws -> [RemoteTaskDTO] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT task_id, title, subject, app_id, status, server_revision
                    FROM task_snapshots
                    ORDER BY task_id ASC
                    """
            )
            return rows.map { row in
                RemoteTaskDTO(
                    taskId: row["task_id"],
                    title: row["title"],
                    subject: row["subject"],
                    appId: row["app_id"],
                    status: row["status"],
                    revision: row["server_revision"]
                )
            }
        }
    }
}
