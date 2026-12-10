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
    public let diagnosticMessage: String?

    public enum PolicySource: String, Sendable, Equatable {
        case adminDirectory = "admin_directory"
        case adminCorruptFailClosed = "admin_corrupt_fail_closed"
        case bundledDefault = "bundled_default"
    }

    public init(
        policy: LauncherPolicy,
        source: PolicySource,
        diagnosticMessage: String? = nil
    ) {
        self.policy = policy
        self.source = source
        self.diagnosticMessage = diagnosticMessage
    }
}

public enum ParentAuthSource: String, Sendable, Equatable {
    case admin
    case user
    case none
}

public struct UserLaunchPreferences: Codable, Sendable, Equatable {
    public var kioskEnabledByDefault: Bool

    public init(kioskEnabledByDefault: Bool) {
        self.kioskEnabledByDefault = kioskEnabledByDefault
    }
}

/// Reads administrator-managed policy and parent PIN verification material from a
/// child-read-only directory (default: `/Library/Application Support/XiaoyaLauncher/`),
/// with optional user-space fallback (`~/Library/Application Support/XiaoyaLauncher/`)
/// for drag-installed single/family Mac setups without terminal scripts.
public struct AdminPolicyStore: Sendable {
    public static let defaultAdminDirectory = URL(
        fileURLWithPath: "/Library/Application Support/XiaoyaLauncher",
        isDirectory: true
    )

    public static var defaultUserDirectory: URL {
        XiaoyaAppEnvironment.userDataDirectory
    }

    public let adminDirectory: URL
    public let userDirectory: URL?

    public init(
        adminDirectory: URL = AdminPolicyStore.defaultAdminDirectory,
        userDirectory: URL? = nil
    ) {
        let isDefaultSystemAdmin = adminDirectory.standardizedFileURL == Self.defaultAdminDirectory.standardizedFileURL
        if isDefaultSystemAdmin && !XiaoyaAppEnvironment.allowsSystemAdminPolicy {
            // Debug isolation: never read or touch production /Library/Application Support/XiaoyaLauncher/
            let isolated = userDirectory ?? Self.defaultUserDirectory
            self.adminDirectory = isolated
            self.userDirectory = isolated
        } else {
            self.adminDirectory = adminDirectory
            if let userDirectory {
                self.userDirectory = userDirectory
            } else if isDefaultSystemAdmin {
                self.userDirectory = Self.defaultUserDirectory
            } else {
                self.userDirectory = nil
            }
        }
    }

    public var policyFileURL: URL {
        adminDirectory.appendingPathComponent("policy.json")
    }

    public var hasAdminPolicyFile: Bool {
        FileManager.default.fileExists(atPath: policyFileURL.path)
    }

    public var parentAuthFileURL: URL {
        adminDirectory.appendingPathComponent("parent-auth.json")
    }

    public var userParentAuthFileURL: URL? {
        userDirectory?.appendingPathComponent("parent-auth.json")
    }

    public var userLaunchPreferencesFileURL: URL? {
        userDirectory?.appendingPathComponent("launch-preferences.json")
    }

    public var maintenanceOverrideFileURL: URL {
        adminDirectory.appendingPathComponent("maintenance-override.json")
    }

    public func loadEffectivePolicy(fallbackBundledURL: URL) throws -> ResolvedPolicyResult {
        if FileManager.default.fileExists(atPath: policyFileURL.path) {
            do {
                let adminData = try Data(contentsOf: policyFileURL)
                let adminPolicy = try JSONDecoder().decode(LauncherPolicy.self, from: adminData)
                guard adminPolicy.schemaVersion == XiaoyaCoreInfo.contractVersion else {
                    return failClosedResult(
                        reason: "Unsupported schemaVersion \(adminPolicy.schemaVersion) in \(policyFileURL.path)"
                    )
                }
                return ResolvedPolicyResult(policy: adminPolicy, source: .adminDirectory)
            } catch {
                // Fail-closed: never fall back to a permissive bundled policy when an admin policy.json exists.
                return failClosedResult(
                    reason: "Failed to parse \(policyFileURL.path): \(error.localizedDescription)"
                )
            }
        }
        let bundledData = try Data(contentsOf: fallbackBundledURL)
        let bundledPolicy = try JSONDecoder().decode(LauncherPolicy.self, from: bundledData)
        return ResolvedPolicyResult(policy: bundledPolicy, source: .bundledDefault)
    }

    private func failClosedResult(reason: String) -> ResolvedPolicyResult {
        let lockedPolicy = LauncherPolicy(
            schemaVersion: XiaoyaCoreInfo.contractVersion,
            kioskEnabledByDefault: true,
            parentGrantTtlSeconds: LauncherPolicy.defaultGrantTtlSeconds,
            apps: [:]
        )
        return ResolvedPolicyResult(
            policy: lockedPolicy,
            source: .adminCorruptFailClosed,
            diagnosticMessage: reason
        )
    }

    public func loadParentAuthState() -> (record: ParentAuthRecord?, source: ParentAuthSource) {
        if let adminRecord = decodeValidParentAuthRecord(at: parentAuthFileURL) {
            return (adminRecord, .admin)
        }
        if let userURL = userParentAuthFileURL, let userRecord = decodeValidParentAuthRecord(at: userURL) {
            return (userRecord, .user)
        }
        return (nil, .none)
    }

    public func loadParentAuthRecord() -> ParentAuthRecord? {
        loadParentAuthState().record
    }

    public func saveUserParentAuthRecord(_ record: ParentAuthRecord) throws {
        guard let dir = userDirectory, let target = userParentAuthFileURL else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(record)
        data.append(0x0A)
        let temp = dir.appendingPathComponent(".parent-auth.\(UUID().uuidString).tmp")
        try data.write(to: temp, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }

    public func loadUserLaunchPreferences() -> UserLaunchPreferences? {
        guard let url = userLaunchPreferencesFileURL,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(UserLaunchPreferences.self, from: data)
    }

    public func saveUserLaunchPreferences(_ preferences: UserLaunchPreferences) throws {
        guard let dir = userDirectory, let target = userLaunchPreferencesFileURL else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(preferences)
        data.append(0x0A)
        let temp = dir.appendingPathComponent(".launch-prefs.\(UUID().uuidString).tmp")
        try data.write(to: temp, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        _ = try FileManager.default.replaceItemAt(target, withItemAt: temp)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }

    private func decodeValidParentAuthRecord(at url: URL) -> ParentAuthRecord? {
        guard
            let data = try? Data(contentsOf: url),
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
