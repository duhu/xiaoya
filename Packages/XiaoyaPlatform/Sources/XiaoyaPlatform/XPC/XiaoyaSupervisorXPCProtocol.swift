import Darwin
import Foundation
import Security
import XiaoyaCore

public enum XiaoyaSupervisorConstants {
    public static let launcherBundleId = "cn.pang.xiaoya.launcher"
    public static let supervisorBundleId = "cn.pang.xiaoya.supervisor"
    public static let agentPlistName = "cn.pang.xiaoya.supervisor.plist"
    public static let machServiceName = "cn.pang.xiaoya.supervisor.xpc"
    public static let installedAppPath = "/Applications/XiaoyaLauncher.app"
    public static let launchTokenEnvKey = "XIAOYA_LAUNCH_TOKEN"
}

@objc public protocol XiaoyaSupervisorXPCProtocol {
    /// Called by XiaoyaLauncher once its home WebView reports `launcher.ready`.
    func reportLauncherReady(
        launchToken: String,
        reply: @escaping @Sendable (_ ok: Bool, _ errorCode: String?) -> Void
    )

    /// Called after native parent PIN verification to pause relaunching in the current GUI session.
    func requestEnterMaintenance(
        operationId: String,
        reason: String,
        reply: @escaping @Sendable (_ confirmed: Bool, _ state: String, _ errorCode: String?) -> Void
    )

    /// Queries authoritative state for `operationId` when `requestEnterMaintenance` times out or disconnects.
    func queryMaintenanceStatus(
        operationId: String,
        reply: @escaping @Sendable (_ isMaintenance: Bool, _ confirmedOperationId: String?, _ state: String) -> Void
    )

    /// Resumes learning supervision and clears accumulated crash/failure counts.
    func requestResumeLearning(
        operationId: String,
        reply: @escaping @Sendable (_ confirmed: Bool, _ errorCode: String?) -> Void
    )

    /// Returns a UTF-8 JSON snapshot of `SupervisorDiagnosticsDTO`.
    func getDiagnostics(
        reply: @escaping @Sendable (_ jsonUTF8: Data) -> Void
    )
}

public struct SupervisorDiagnosticsDTO: Sendable, Codable, Equatable {
    public let state: String
    public let failureCount: Int
    public let guiSessionId: UInt32
    public let launcherInstalledPath: String
    public let maintenanceOperationId: String?
    public let updatedAt: String

    public init(
        state: String,
        failureCount: Int,
        guiSessionId: UInt32,
        launcherInstalledPath: String,
        maintenanceOperationId: String?,
        updatedAt: String
    ) {
        self.state = state
        self.failureCount = failureCount
        self.guiSessionId = guiSessionId
        self.launcherInstalledPath = launcherInstalledPath
        self.maintenanceOperationId = maintenanceOperationId
        self.updatedAt = updatedAt
    }
}

/// Returns the current macOS audit session ID (unique per GUI login session; changes on logout/login).
public enum GuiSessionIdentifier {
    public static func currentSessionId() -> UInt32 {
        var sessionId: SecuritySessionId = 0
        // SecuritySessionId.max is Security's callerSecuritySession selector.
        if SessionGetInfo(SecuritySessionId.max, &sessionId, nil) == errSecSuccess, sessionId != 0 {
            return sessionId
        }
        var info = auditinfo_addr_t()
        if getaudit_addr(&info, Int32(MemoryLayout<auditinfo_addr_t>.size)) == 0, info.ai_asid > 0 {
            return UInt32(info.ai_asid)
        }
        return 0
    }
}

/// Persists `MaintenanceRecord` atomically in the child user's Application Support directory so
/// `XiaoyaSupervisor` preserves maintenance state if it restarts within the SAME GUI login session,
/// while invalidating it automatically upon logout/login (`guiSessionId` mismatch).
public struct MaintenanceStateFileStore: Sendable {
    public let fileURL: URL

    public static func defaultURL() throws -> URL {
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
        return dir.appendingPathComponent("supervisor-maintenance.json")
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() -> MaintenanceRecord? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(MaintenanceRecord.self, from: data)
    }

    public func save(_ record: MaintenanceRecord?) throws {
        let fm = FileManager.default
        if let record {
            let parent = fileURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder().encode(record)
            let tmp = parent.appendingPathComponent(".\(fileURL.lastPathComponent).tmp-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: tmp) }
            try data.write(to: tmp, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
            _ = try fm.replaceItemAt(fileURL, withItemAt: tmp)
        } else {
            if fm.fileExists(atPath: fileURL.path) {
                try fm.removeItem(at: fileURL)
            }
        }
    }
}
