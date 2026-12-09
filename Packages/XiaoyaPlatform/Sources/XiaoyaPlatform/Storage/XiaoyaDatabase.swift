import Foundation
import GRDB

public final class XiaoyaDatabase: Sendable {
    public let writer: any DatabaseWriter

    /// Opens the persistent WAL SQLite database (default: ~/Library/Application Support/XiaoyaLauncher/xiaoya.sqlite).
    public static func openPersistent(at fileURL: URL? = nil) throws -> XiaoyaDatabase {
        let targetURL: URL
        if let fileURL {
            targetURL = fileURL
        } else {
            let appSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let dir = appSupport.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            targetURL = dir.appendingPathComponent("xiaoya.sqlite")
        }

        var config = Configuration()
        config.foreignKeysEnabled = true
        config.busyMode = .timeout(5.0)
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA synchronous = NORMAL")
        }
        let pool = try DatabasePool(path: targetURL.path, configuration: config)
        return try XiaoyaDatabase(writer: pool)
    }

    /// Opens an isolated in-memory SQLite database for fast automated integration tests.
    public static func openInMemory() throws -> XiaoyaDatabase {
        var config = Configuration()
        config.foreignKeysEnabled = true
        let queue = try DatabaseQueue(configuration: config)
        return try XiaoyaDatabase(writer: queue)
    }

    private init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    public static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.execute(sql: """
                CREATE TABLE task_snapshots (
                    task_id          TEXT PRIMARY KEY,
                    title            TEXT NOT NULL,
                    subject          TEXT NOT NULL,
                    app_id           TEXT,
                    status           TEXT NOT NULL,
                    server_revision  INTEGER NOT NULL DEFAULT 0,
                    payload_json     TEXT NOT NULL,
                    synced_at_ms     INTEGER NOT NULL
                );

                CREATE TABLE progress_checkpoints (
                    checkpoint_key   TEXT PRIMARY KEY,
                    app_id           TEXT NOT NULL,
                    task_id          TEXT,
                    app_version      TEXT NOT NULL,
                    local_revision   INTEGER NOT NULL,
                    checkpoint_json  TEXT NOT NULL,
                    sync_state       TEXT NOT NULL,
                    updated_at_ms    INTEGER NOT NULL
                );

                CREATE TABLE sync_outbox (
                    seq              INTEGER PRIMARY KEY AUTOINCREMENT,
                    event_id         TEXT NOT NULL UNIQUE,
                    event_type       TEXT NOT NULL,
                    aggregate_key    TEXT NOT NULL,
                    app_id           TEXT NOT NULL,
                    task_id          TEXT,
                    app_version      TEXT NOT NULL,
                    payload_json     TEXT NOT NULL,
                    occurred_at_ms   INTEGER NOT NULL,
                    retry_count      INTEGER NOT NULL DEFAULT 0,
                    next_retry_at_ms INTEGER NOT NULL DEFAULT 0,
                    status           TEXT NOT NULL DEFAULT 'pending',
                    last_error       TEXT
                );
                CREATE INDEX idx_outbox_pending ON sync_outbox(status, next_retry_at_ms, seq);

                CREATE TABLE content_cache_index (
                    content_id       TEXT NOT NULL,
                    version          TEXT NOT NULL,
                    sha256           TEXT NOT NULL,
                    relative_path    TEXT NOT NULL,
                    size_bytes       INTEGER NOT NULL,
                    pinned           INTEGER NOT NULL DEFAULT 0,
                    last_used_at_ms  INTEGER NOT NULL,
                    PRIMARY KEY (content_id, version)
                );

                CREATE TABLE auth_rate_limit (
                    id               INTEGER PRIMARY KEY CHECK (id = 1),
                    failed_count     INTEGER NOT NULL DEFAULT 0,
                    locked_until_ms  INTEGER NOT NULL DEFAULT 0,
                    updated_at_ms    INTEGER NOT NULL
                );
                """)
        }
        migrator.registerMigration("v2_app_documents") { db in
            try db.execute(sql: """
                CREATE TABLE app_documents (
                    app_id           TEXT PRIMARY KEY,
                    revision         INTEGER NOT NULL DEFAULT 1,
                    payload_json     TEXT NOT NULL,
                    updated_at_ms    INTEGER NOT NULL
                );

                CREATE TABLE app_summaries (
                    app_id           TEXT PRIMARY KEY,
                    title            TEXT NOT NULL,
                    subtitle         TEXT,
                    badge            TEXT,
                    tone             TEXT NOT NULL DEFAULT 'neutral',
                    progress_current INTEGER,
                    progress_total   INTEGER,
                    clock_mode       TEXT,
                    clock_target_ms  INTEGER,
                    clock_label      TEXT,
                    updated_at_ms    INTEGER NOT NULL
                );
                """)
        }
        migrator.registerMigration("v3_native_growth_and_study") { db in
            try db.execute(sql: """
                CREATE TABLE native_growth_state (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    snapshot BLOB NOT NULL
                );

                CREATE TABLE native_growth_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );

                CREATE TABLE native_study_progress (
                    app_id TEXT PRIMARY KEY,
                    cache BLOB NOT NULL
                );

                CREATE TABLE native_study_local_rewards (
                    event_id TEXT PRIMARY KEY,
                    payload BLOB NOT NULL,
                    consumed INTEGER NOT NULL DEFAULT 0
                );
                """)
        }
        migrator.registerMigration("v4_hanzi_lookup_outbox") { db in
            try db.execute(sql: """
                CREATE TABLE hanzi_lookup_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );
                CREATE INDEX hanzi_lookup_outbox_owner ON hanzi_lookup_outbox (owner_key, sequence);
                """)
        }
        migrator.registerMigration("v5_chinese_study") { db in
            try db.execute(sql: """
                CREATE TABLE chinese_study_snapshot (
                    owner_key TEXT PRIMARY KEY,
                    payload BLOB NOT NULL,
                    updated_at_ms INTEGER NOT NULL
                );

                CREATE TABLE chinese_study_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );
                CREATE INDEX chinese_study_outbox_owner ON chinese_study_outbox (owner_key, sequence);
                """)
        }
        return migrator
    }
}
