import CommonCrypto
import Foundation
import GRDB
import Security
import XiaoyaCore

public enum ParentAuthOutcome: Sendable, Equatable {
    case authenticated
    case invalidPin(failedCount: Int, lockoutSeconds: Int?)
    case lockedOut(remainingSeconds: Int)
    case notConfigured
}

public struct AuthRateLimitSnapshot: Sendable, Equatable {
    public let failedCount: Int
    public let lockedUntil: Date?

    public init(failedCount: Int, lockedUntil: Date?) {
        self.failedCount = failedCount
        self.lockedUntil = lockedUntil
    }
}

/// PBKDF2-HMAC-SHA256 parent PIN creator/verifier with persistent brute-force lockout in SQLite.
public actor ParentPinVerifier {
    private let database: XiaoyaDatabase
    private let clock: any ClockProviding

    /// Escalating lockout seconds starting at the 3rd consecutive failure.
    public static let lockoutScheduleSeconds: [Int] = [10, 30, 120, 300]
    public static let failuresBeforeLockout: Int = 3
    public static let maxPINBytes = 128

    public init(database: XiaoyaDatabase, clock: any ClockProviding = SystemClock()) {
        self.database = database
        self.clock = clock
    }

    public static func derivePBKDF2SHA256(
        pin: String,
        salt: Data,
        iterations: Int,
        keyLength: Int = 32
    ) -> Data? {
        guard iterations >= ParentAuthRecord.minimumIterations, let rounds = UInt32(exactly: iterations),
              !pin.isEmpty, pin.utf8.prefix(maxPINBytes + 1).count <= maxPINBytes,
              salt.count >= 16, keyLength > 0 else {
            return nil
        }
        let passwordBytes = Array(pin.utf8)
        var derived = [UInt8](repeating: 0, count: keyLength)
        let status = salt.withUnsafeBytes { saltPtr in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                passwordBytes,
                passwordBytes.count,
                saltPtr.bindMemory(to: UInt8.self).baseAddress,
                salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                rounds,
                &derived,
                keyLength
            )
        }
        guard status == kCCSuccess else { return nil }
        return Data(derived)
    }

    public static func makeRecord(
        pin: String,
        iterations: Int = ParentAuthRecord.defaultIterations,
        now: Date = Date()
    ) -> ParentAuthRecord? {
        var saltBytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, saltBytes.count, &saltBytes) == errSecSuccess else {
            return nil
        }
        let salt = Data(saltBytes)
        guard let hash = derivePBKDF2SHA256(pin: pin, salt: salt, iterations: iterations) else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return ParentAuthRecord(
            version: 1,
            algorithm: ParentAuthRecord.expectedAlgorithm,
            iterations: iterations,
            saltBase64: salt.base64EncodedString(),
            hashBase64: hash.base64EncodedString(),
            updatedAt: iso.string(from: now)
        )
    }

    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= a ^ b
        }
        return diff == 0
    }

    public func currentRateLimit() async throws -> AuthRateLimitSnapshot {
        try await database.writer.read { try Self.readRateLimit($0).snapshot }
    }

    public func verify(pin: String, against record: ParentAuthRecord?) async throws -> ParentAuthOutcome {
        guard let record else {
            return .notConfigured
        }
        guard
            record.version == 1, record.algorithm == ParentAuthRecord.expectedAlgorithm,
            record.iterations >= ParentAuthRecord.minimumIterations, UInt32(exactly: record.iterations) != nil,
            let salt = Data(base64Encoded: record.saltBase64), salt.count >= 16,
            let expectedHash = Data(base64Encoded: record.hashBase64), expectedHash.count == 32
        else {
            return .notConfigured
        }

        let clock = self.clock
        let changedAt = Self.parseRecordDate(record.updatedAt)
        return try await database.writer.write { db in
            let now = clock.now()
            let stored = try Self.readRateLimit(db)
            let wasReset = changedAt.map { $0 > stored.updatedAt } ?? false
            let snapshot = wasReset ? AuthRateLimitSnapshot(failedCount: 0, lockedUntil: nil) : stored.snapshot
            if let lockedUntil = snapshot.lockedUntil, lockedUntil > now {
                let remaining = Int(ceil(lockedUntil.timeIntervalSince(now)))
                return .lockedOut(remainingSeconds: max(1, remaining))
            }

            let candidate = Self.derivePBKDF2SHA256(pin: pin, salt: salt, iterations: record.iterations)
            let persistedAt = max(now, changedAt ?? now)
            if let candidate, Self.constantTimeEqual(candidate, expectedHash) {
                try Self.persistRateLimit(db, failedCount: 0, lockedUntil: nil, updatedAt: persistedAt)
                return .authenticated
            }

            let failedCount = snapshot.failedCount + 1
            let lockoutSeconds = failedCount >= Self.failuresBeforeLockout
                ? Self.lockoutScheduleSeconds[min(failedCount - Self.failuresBeforeLockout, Self.lockoutScheduleSeconds.count - 1)]
                : nil
            let lockedUntil = lockoutSeconds.map { now.addingTimeInterval(TimeInterval($0)) }
            try Self.persistRateLimit(db, failedCount: failedCount, lockedUntil: lockedUntil, updatedAt: persistedAt)
            return .invalidPin(failedCount: failedCount, lockoutSeconds: lockoutSeconds)
        }
    }

    private static func readRateLimit(_ db: Database) throws -> (snapshot: AuthRateLimitSnapshot, updatedAt: Date) {
        guard let row = try Row.fetchOne(
            db, sql: "SELECT failed_count, locked_until_ms, updated_at_ms FROM auth_rate_limit WHERE id = 1"
        ) else {
            return (AuthRateLimitSnapshot(failedCount: 0, lockedUntil: nil), .distantPast)
        }
        let lockedMs: Int64 = row["locked_until_ms"]
        let updatedMs: Int64 = row["updated_at_ms"]
        let lockedUntil = lockedMs > 0 ? Date(timeIntervalSince1970: Double(lockedMs) / 1000) : nil
        return (AuthRateLimitSnapshot(failedCount: row["failed_count"], lockedUntil: lockedUntil),
                Date(timeIntervalSince1970: Double(updatedMs) / 1000))
    }

    private static func parseRecordDate(_ timestamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: timestamp) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: timestamp)
    }

    private static func persistRateLimit(
        _ db: Database, failedCount: Int, lockedUntil: Date?, updatedAt: Date
    ) throws {
        let updatedMs = Int64((updatedAt.timeIntervalSince1970 * 1000).rounded())
        let lockedMs = lockedUntil.map { Int64($0.timeIntervalSince1970 * 1000.0) } ?? 0
        try db.execute(
            sql: """
                INSERT INTO auth_rate_limit (id, failed_count, locked_until_ms, updated_at_ms)
                VALUES (1, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    failed_count = excluded.failed_count,
                    locked_until_ms = excluded.locked_until_ms,
                    updated_at_ms = excluded.updated_at_ms
                """,
            arguments: [failedCount, lockedMs, updatedMs]
        )
    }
}
