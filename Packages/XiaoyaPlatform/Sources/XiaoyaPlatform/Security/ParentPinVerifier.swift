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
public final class ParentPinVerifier: Sendable {
    private let database: XiaoyaDatabase
    private let clock: any ClockProviding

    /// Escalating lockout seconds starting at the 3rd consecutive failure.
    public static let lockoutScheduleSeconds: [Int] = [10, 30, 120, 300]
    public static let failuresBeforeLockout: Int = 3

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
        guard iterations >= ParentAuthRecord.minimumIterations, !pin.isEmpty, salt.count >= 16 else {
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
                UInt32(iterations),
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
        iso.formatOptions = [.withInternetDateTime]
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
        try await database.writer.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT failed_count, locked_until_ms FROM auth_rate_limit WHERE id = 1"
            ) else {
                return AuthRateLimitSnapshot(failedCount: 0, lockedUntil: nil)
            }
            let failed: Int = row["failed_count"]
            let lockedMs: Int64 = row["locked_until_ms"]
            let lockedDate = lockedMs > 0 ? Date(timeIntervalSince1970: Double(lockedMs) / 1000.0) : nil
            return AuthRateLimitSnapshot(failedCount: failed, lockedUntil: lockedDate)
        }
    }

    public func verify(pin: String, against record: ParentAuthRecord?) async throws -> ParentAuthOutcome {
        guard let record else {
            return .notConfigured
        }
        guard
            let salt = Data(base64Encoded: record.saltBase64),
            let expectedHash = Data(base64Encoded: record.hashBase64)
        else {
            return .notConfigured
        }

        let now = clock.now()
        let snapshot = try await currentRateLimit()
        if let lockedUntil = snapshot.lockedUntil, lockedUntil > now {
            let remaining = Int(ceil(lockedUntil.timeIntervalSince(now)))
            return .lockedOut(remainingSeconds: max(1, remaining))
        }

        let candidateHash = Self.derivePBKDF2SHA256(
            pin: pin,
            salt: salt,
            iterations: record.iterations,
            keyLength: expectedHash.count
        )
        let isMatch = candidateHash.map { Self.constantTimeEqual($0, expectedHash) } ?? false

        if isMatch {
            try await persistRateLimit(failedCount: 0, lockedUntil: nil, now: now)
            return .authenticated
        }

        let newFailed = snapshot.failedCount + 1
        var lockoutSec: Int? = nil
        var lockedUntil: Date? = nil
        if newFailed >= Self.failuresBeforeLockout {
            let idx = min(newFailed - Self.failuresBeforeLockout, Self.lockoutScheduleSeconds.count - 1)
            let sec = Self.lockoutScheduleSeconds[idx]
            lockoutSec = sec
            lockedUntil = now.addingTimeInterval(TimeInterval(sec))
        }
        try await persistRateLimit(failedCount: newFailed, lockedUntil: lockedUntil, now: now)
        return .invalidPin(failedCount: newFailed, lockoutSeconds: lockoutSec)
    }

    private func persistRateLimit(failedCount: Int, lockedUntil: Date?, now: Date) async throws {
        let nowMs = Int64(now.timeIntervalSince1970 * 1000.0)
        let lockedMs = lockedUntil.map { Int64($0.timeIntervalSince1970 * 1000.0) } ?? 0
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO auth_rate_limit (id, failed_count, locked_until_ms, updated_at_ms)
                    VALUES (1, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        failed_count = excluded.failed_count,
                        locked_until_ms = excluded.locked_until_ms,
                        updated_at_ms = excluded.updated_at_ms
                    """,
                arguments: [failedCount, lockedMs, nowMs]
            )
        }
    }
}
