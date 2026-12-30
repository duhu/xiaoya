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
            let dir = XiaoyaAppEnvironment.userDataDirectory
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
                CREATE TABLE IF NOT EXISTS auth_rate_limit (
                    id               INTEGER PRIMARY KEY CHECK (id = 1),
                    failed_count     INTEGER NOT NULL DEFAULT 0,
                    locked_until_ms  INTEGER NOT NULL DEFAULT 0,
                    updated_at_ms    INTEGER NOT NULL
                );
                """)
        }
        migrator.registerMigration("v2_app_documents") { _ in
            // Retired: web app document/summary tables are removed in v6_drop_legacy_web_app_tables.
        }
        migrator.registerMigration("v3_native_growth_and_study") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS native_growth_state (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    snapshot BLOB NOT NULL
                );

                CREATE TABLE IF NOT EXISTS native_growth_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );
                """)
        }
        migrator.registerMigration("v4_hanzi_lookup_outbox") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS hanzi_lookup_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );
                CREATE INDEX IF NOT EXISTS hanzi_lookup_outbox_owner ON hanzi_lookup_outbox (owner_key, sequence);
                """)
        }
        migrator.registerMigration("v5_chinese_study") { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS chinese_study_snapshot (
                    owner_key TEXT PRIMARY KEY,
                    payload BLOB NOT NULL,
                    updated_at_ms INTEGER NOT NULL
                );

                CREATE TABLE IF NOT EXISTS chinese_study_outbox (
                    sequence INTEGER PRIMARY KEY,
                    owner_key TEXT NOT NULL,
                    event_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    payload BLOB NOT NULL,
                    UNIQUE (owner_key, event_id)
                );
                CREATE INDEX IF NOT EXISTS chinese_study_outbox_owner ON chinese_study_outbox (owner_key, sequence);
                """)
        }
        migrator.registerMigration("v6_drop_legacy_web_app_tables") { db in
            try db.execute(sql: """
                DROP TABLE IF EXISTS app_documents;
                DROP TABLE IF EXISTS app_summaries;
                DROP TABLE IF EXISTS progress_checkpoints;
                DROP TABLE IF EXISTS sync_outbox;
                DROP TABLE IF EXISTS content_cache_index;
                DROP TABLE IF EXISTS task_snapshots;
                DROP TABLE IF EXISTS native_study_progress;
                DROP TABLE IF EXISTS native_study_local_rewards;
                """)
        }
        migrator.registerMigration("v7_chinese_study_delivery") { db in
            try db.execute(sql: "ALTER TABLE chinese_study_outbox ADD COLUMN rejection TEXT")
        }
        return migrator
    }
}
