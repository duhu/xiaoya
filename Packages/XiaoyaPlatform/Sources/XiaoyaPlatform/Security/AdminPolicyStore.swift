import Foundation
import XiaoyaCore

public struct ParentAuthRecord: Sendable, Codable, Equatable {
    public static let expectedAlgorithm = "pbkdf2-hmac-sha256"
    public static let defaultIterations = 310_000
    public static let minimumIterations = 100_000

    public let version: Int
    public let algorithm: String
    public let iterations: Int
    public let saltBase64: String
    public let hashBase64: String
    public let updatedAt: String

    public init(
        version: Int = 1,
        algorithm: String = ParentAuthRecord.expectedAlgorithm,
        iterations: Int = ParentAuthRecord.defaultIterations,
        saltBase64: String,
        hashBase64: String,
        updatedAt: String
    ) {
        self.version = version
        self.algorithm = algorithm
        self.iterations = iterations
        self.saltBase64 = saltBase64
        self.hashBase64 = hashBase64
        self.updatedAt = updatedAt
    }
}

public struct ResolvedPolicyResult: Sendable {
    public let policy: LauncherPolicy
    public let source: PolicySource

    public enum PolicySource: String, Sendable {
        case adminDirectory = "admin_directory"
        case bundledDefault = "bundled_default"
    }
}

/// Reads administrator-managed policy and parent PIN verification material from a
/// child-read-only directory (default: `/Library/Application Support/XiaoyaLauncher/`).
public struct AdminPolicyStore: Sendable {
    public static let defaultAdminDirectory = URL(
        fileURLWithPath: "/Library/Application Support/XiaoyaLauncher",
        isDirectory: true
    )

    public let adminDirectory: URL

    public init(adminDirectory: URL = AdminPolicyStore.defaultAdminDirectory) {
        self.adminDirectory = adminDirectory
    }

    public var policyFileURL: URL {
        adminDirectory.appendingPathComponent("policy.json")
    }

    public var parentAuthFileURL: URL {
        adminDirectory.appendingPathComponent("parent-auth.json")
    }

    public var maintenanceOverrideFileURL: URL {
        adminDirectory.appendingPathComponent("maintenance-override.json")
    }

    public func loadEffectivePolicy(fallbackBundledURL: URL) throws -> ResolvedPolicyResult {
        if let adminData = try? Data(contentsOf: policyFileURL),
           let adminPolicy = try? JSONDecoder().decode(LauncherPolicy.self, from: adminData),
           adminPolicy.schemaVersion == XiaoyaCoreInfo.contractVersion {
            return ResolvedPolicyResult(policy: adminPolicy, source: .adminDirectory)
        }
        let bundledData = try Data(contentsOf: fallbackBundledURL)
        let bundledPolicy = try JSONDecoder().decode(LauncherPolicy.self, from: bundledData)
        return ResolvedPolicyResult(policy: bundledPolicy, source: .bundledDefault)
    }

    public func loadParentAuthRecord() -> ParentAuthRecord? {
        guard
            let data = try? Data(contentsOf: parentAuthFileURL),
            let record = try? JSONDecoder().decode(ParentAuthRecord.self, from: data),
            record.version == 1,
            record.algorithm == ParentAuthRecord.expectedAlgorithm,
            record.iterations >= ParentAuthRecord.minimumIterations,
            Data(base64Encoded: record.saltBase64)?.count ?? 0 >= 16,
            Data(base64Encoded: record.hashBase64)?.count == 32
        else {
            return nil
        }
        return record
    }

    public func hasAdminMaintenanceOverride() -> Bool {
        FileManager.default.fileExists(atPath: maintenanceOverrideFileURL.path)
    }
}
