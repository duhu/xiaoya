import Foundation
import XiaoyaCore

public enum AppInstallChangeKind: Sendable, Equatable {
    case freshInstall
    case upgrade(from: String)
    case reinstallSameVersion(String)
    case downgrade(from: String)
}

public struct StagedAppInspection: Sendable {
    public let stagedDirectory: URL
    public let manifest: LearningAppManifest
    public let changeKind: AppInstallChangeKind
    public let previousCapabilities: Set<Capability>
    public let previousConnectOrigins: [String]
    public let addedCapabilities: Set<Capability>
    public let addedConnectOrigins: [String]
    public let fileCount: Int
}

public enum AppInstallError: Error, LocalizedError, Sendable {
    case invalidPackagePath(String)
    case invalidAppId(String)
    case archiveExtractionFailed(String)
    case missingManifest
    case invalidManifest(String)
    case unsupportedEntryKind(String)
    case complianceViolation([String])
    case rollbackUnavailable(String)
    case rollbackRequiresApproval(appId: String, addedCapabilities: Set<Capability>, addedConnectOrigins: [String])
    case fileOperationFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidPackagePath(msg): return msg
        case let .invalidAppId(appId): return "不合法的 appId：\(appId)"
        case let .archiveExtractionFailed(msg): return "解压应用包失败：\(msg)"
        case .missingManifest: return "应用包中缺少 manifest.json。"
        case let .invalidManifest(msg): return "manifest.json 校验失败：\(msg)"
        case let .unsupportedEntryKind(msg): return msg
        case let .complianceViolation(items): return "应用未通过小芽安全合规检查：\n• " + items.joined(separator: "\n• ")
        case let .rollbackUnavailable(appId): return "未找到应用 \(appId) 的可回滚版本。"
        case let .rollbackRequiresApproval(appId, caps, origins):
            let capDesc = caps.map(\.rawValue).sorted().joined(separator: "、")
            let originDesc = origins.joined(separator: "、")
            var parts: [String] = []
            if !capDesc.isEmpty { parts.append("能力：\(capDesc)") }
            if !originDesc.isEmpty { parts.append("外联：\(originDesc)") }
            return "旧版备份 \(appId) 缺少授权快照，恢复运行需要家长重新审批新增权限（\(parts.joined(separator: "；"))）。"
        case let .fileOperationFailed(msg): return "文件操作失败：\(msg)"
        }
    }
}

public struct RollbackAuthSnapshot: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public let appId: String
    public let version: String?
    public let rule: AppPolicyRule

    public init(
        schemaVersion: Int = XiaoyaCoreInfo.policySchemaVersion,
        appId: String,
        version: String? = nil,
        rule: AppPolicyRule
    ) {
        self.schemaVersion = schemaVersion
        self.appId = appId
        self.version = version
        self.rule = rule
    }
}

public struct InstalledAppPolicyFile: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public var apps: [String: AppPolicyRule]
    var managedInstallIds: [String: String]?

    public init(schemaVersion: Int = XiaoyaCoreInfo.policySchemaVersion, apps: [String: AppPolicyRule] = [:]) {
        self.schemaVersion = schemaVersion
        self.apps = apps
    }
}

/// Manages local installation, atomic updates with rollback snapshots, compliance gating,
/// and uninstallation for parent-approved apps under `~/Library/Application Support/XiaoyaLauncher/`.
public struct InstalledAppManager: Sendable {
    public let storageRoot: URL
    public let hostVersion: String

    public static var defaultStorageRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
    }

    public init(storageRoot: URL = InstalledAppManager.defaultStorageRoot, hostVersion: String = XiaoyaCoreInfo.launcherVersion) {
        self.storageRoot = storageRoot
        self.hostVersion = hostVersion
    }

    public var installedAppsRoot: URL {
        storageRoot.appendingPathComponent("InstalledApps", isDirectory: true)
    }

    public var rollbackRoot: URL {
        installedAppsRoot.appendingPathComponent(".rollback", isDirectory: true)
    }

    public var stagingRoot: URL {
        installedAppsRoot.appendingPathComponent(".staging", isDirectory: true)
    }

    public var installedPolicyURL: URL {
        storageRoot.appendingPathComponent("installed-apps-policy.json")
    }

    public func isInstalled(appId: String) -> Bool {
        guard let dir = try? validatedDirectChild(appId: appId, under: installedAppsRoot) else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
    }

    public func hasRollback(appId: String) -> Bool {
        guard let dir = try? validatedDirectChild(appId: appId, under: rollbackRoot) else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
    }

    public func rollbackAuthSnapshotURL(for appId: String) throws -> URL {
        guard Self.isValidAppId(appId) else {
            throw AppInstallError.invalidAppId(appId)
        }
        let parent = rollbackRoot.standardizedFileURL
        let file = parent.appendingPathComponent("\(appId).auth.json", isDirectory: false).standardizedFileURL
        guard file.deletingLastPathComponent().path == parent.path else {
            throw AppInstallError.invalidAppId(appId)
        }
        return file
    }

    private func validatedDirectChild(appId: String, under parent: URL) throws -> URL {
        guard Self.isValidAppId(appId) else {
            throw AppInstallError.invalidAppId(appId)
        }
        let parentStd = parent.standardizedFileURL
        let child = parentStd.appendingPathComponent(appId, isDirectory: true).standardizedFileURL
        guard child.deletingLastPathComponent().path == parentStd.path,
              child.lastPathComponent == appId else {
            throw AppInstallError.invalidAppId(appId)
        }
        return child
    }

    private func loadRollbackAuthSnapshot(appId: String) -> RollbackAuthSnapshot? {
        guard let url = try? rollbackAuthSnapshotURL(for: appId),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(RollbackAuthSnapshot.self, from: data),
              decoded.schemaVersion == XiaoyaCoreInfo.policySchemaVersion,
              decoded.appId == appId else {
            return nil
        }
        return decoded
    }

    private func saveRollbackAuthSnapshot(_ snapshot: RollbackAuthSnapshot) throws {
        let url = try rollbackAuthSnapshotURL(for: snapshot.appId)
        try FileManager.default.createDirectory(at: rollbackRoot, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    private func decodeManifestVersion(in appDir: URL) -> LearningAppManifest? {
        guard let safe = try? PathSanitizer.resolveStrict(relativePath: "manifest.json", within: appDir),
              let data = try? Data(contentsOf: safe) else {
            return nil
        }
        return try? JSONDecoder().decode(LearningAppManifest.self, from: data)
    }

    public func loadInstalledPolicyRules() -> [String: AppPolicyRule] {
        loadInstalledPolicyFile().apps
    }

    private func loadInstalledPolicyFile() -> InstalledAppPolicyFile {
        guard FileManager.default.fileExists(atPath: installedPolicyURL.path),
              let data = try? Data(contentsOf: installedPolicyURL),
              let decoded = try? JSONDecoder().decode(InstalledAppPolicyFile.self, from: data),
              decoded.schemaVersion == XiaoyaCoreInfo.policySchemaVersion else {
            return InstalledAppPolicyFile()
        }
        return decoded
    }

    public func saveInstalledPolicyRules(_ rules: [String: AppPolicyRule]) throws {
        var policy = loadInstalledPolicyFile()
        policy.apps = rules
        policy.managedInstallIds = policy.managedInstallIds?.filter { rules[$0.key] != nil }
        try saveInstalledPolicyFile(policy)
    }

    private func saveInstalledPolicyFile(_ policy: InstalledAppPolicyFile) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = try encoder.encode(policy)
        try payload.write(to: installedPolicyURL, options: .atomic)
    }

    public func hasCommittedManagedInstallation(appId: String, version: String, deploymentId: String) -> Bool {
        loadInstalledPolicyFile().managedInstallIds?[appId] == deploymentId && installedVersion(appId: appId) == version
    }

    public func installedVersion(appId: String) -> String? {
        guard let target = try? validatedDirectChild(appId: appId, under: installedAppsRoot) else { return nil }
        return decodeManifestVersion(in: target)?.version
    }

    public func setPolicyOverride(appId: String, rule: AppPolicyRule) throws {
        guard Self.isValidAppId(appId) else { throw AppInstallError.invalidAppId(appId) }
        var rules = loadInstalledPolicyRules()
        rules[appId] = rule
        try saveInstalledPolicyRules(rules)
    }

    public func removePolicyOverride(appId: String) throws {
        guard Self.isValidAppId(appId) else { throw AppInstallError.invalidAppId(appId) }
        var rules = loadInstalledPolicyRules()
        if rules.removeValue(forKey: appId) != nil {
            try saveInstalledPolicyRules(rules)
        }
    }

    public func cleanupStaleStaging() {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: stagingRoot, includingPropertiesForKeys: nil) else { return }
        for item in entries {
            try? fm.removeItem(at: item)
        }
    }

    public func discardStaged(_ inspection: StagedAppInspection) {
        try? FileManager.default.removeItem(at: inspection.stagedDirectory)
    }

    /// Unpacks or copies a local folder / `.zip` / `.xiaoyaapp` package into staging,
    /// runs strict manifest + path + extension + CSP compliance checks, and summarizes permission deltas.
    public func inspectPackage(
        at sourceURL: URL,
        existingApp: RegisteredApp? = nil,
        existingAppLookup: ((String) -> RegisteredApp?)? = nil
    ) throws -> StagedAppInspection {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else {
            throw AppInstallError.invalidPackagePath("路径不存在：\(sourceURL.path)")
        }

        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        let workDir = stagingRoot.appendingPathComponent("stage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)

        var keepWorkDir = false
        defer {
            if !keepWorkDir {
                try? fm.removeItem(at: workDir)
            }
        }

        let contentRoot: URL
        if isDir.boolValue {
            let copied = workDir.appendingPathComponent("app", isDirectory: true)
            try copyDirectorySafely(from: sourceURL, to: copied)
            contentRoot = copied
        } else {
            let ext = sourceURL.pathExtension.lowercased()
            guard ext == "zip" || ext == "xiaoyaapp" else {
                throw AppInstallError.invalidPackagePath("仅支持选择应用文件夹、.zip 或 .xiaoyaapp 应用包。")
            }
            let unpacked = workDir.appendingPathComponent("unpacked", isDirectory: true)
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            try extractZipArchive(sourceURL, into: unpacked)
            contentRoot = resolveExtractedAppRoot(in: unpacked)
        }

        let manifestURL = contentRoot.appendingPathComponent("manifest.json")
        guard fm.fileExists(atPath: manifestURL.path) else {
            throw AppInstallError.missingManifest
        }

        let manifest: LearningAppManifest
        do {
            let safeManifest = try PathSanitizer.resolveStrict(relativePath: "manifest.json", within: contentRoot)
            manifest = try JSONDecoder().decode(LearningAppManifest.self, from: Data(contentsOf: safeManifest))
        } catch {
            throw AppInstallError.invalidManifest(error.localizedDescription)
        }

        guard manifest.schemaVersion == XiaoyaCoreInfo.contractVersion else {
            throw AppInstallError.invalidManifest("不支持的 schemaVersion：\(manifest.schemaVersion)")
        }
        if let issue = manifest.hostCompatibilityIssue(currentVersion: hostVersion) {
            throw AppInstallError.invalidManifest(issue.message)
        }
        guard Self.isValidAppId(manifest.id) else {
            throw AppInstallError.invalidManifest("不合法的 appId：\(manifest.id)")
        }
        guard let newSemVer = SemVer(parsing: manifest.version) else {
            throw AppInstallError.invalidManifest("不合法的 SemVer 版本号：\(manifest.version)")
        }
        guard manifest.type == .web, case let .bundled(entryPath) = manifest.entry else {
            throw AppInstallError.unsupportedEntryKind("本地安装包仅支持 type=web 且 entry.kind=bundled 的受控 Web 应用。")
        }

        var violations: [String] = []

        validateRequiredRegularFile(
            relativePath: manifest.icon,
            within: contentRoot,
            allowedExtensions: ["svg", "png", "webp"],
            label: "图标文件",
            violations: &violations
        )

        validateRequiredRegularFile(
            relativePath: entryPath,
            within: contentRoot,
            allowedExtensions: ["html", "htm"],
            label: "入口页面",
            violations: &violations
        )

        if let widgetEntry = manifest.desktopWidget?.entryPath {
            validateRequiredRegularFile(
                relativePath: widgetEntry,
                within: contentRoot,
                allowedExtensions: ["html", "htm"],
                label: "桌面组件入口页面",
                violations: &violations
            )
        }

        let allowedExts = Set(SchemeAssetServer.mimeTypes.keys)
        let scannedCount = try scanDirectoryCompliance(
            root: contentRoot,
            allowedExtensions: allowedExts,
            violations: &violations
        )

        if !violations.isEmpty {
            throw AppInstallError.complianceViolation(violations)
        }

        // Move normalized contentRoot into a clean top-level staging directory so commitInstall is a single atomic move.
        let finalStaged = stagingRoot.appendingPathComponent("ready-\(manifest.id)-\(UUID().uuidString)", isDirectory: true)
        try fm.moveItem(at: contentRoot, to: finalStaged)
        try? fm.removeItem(at: workDir)
        keepWorkDir = true

        let resolvedExisting = existingApp ?? existingAppLookup?(manifest.id)
        let changeKind: AppInstallChangeKind
        let prevCaps: Set<Capability>
        let prevOrigins: [String]
        if let existing = resolvedExisting {
            let oldVer = existing.manifest.version
            if let oldSemVer = SemVer(parsing: oldVer) {
                if newSemVer > oldSemVer {
                    changeKind = .upgrade(from: oldVer)
                } else if newSemVer == oldSemVer {
                    changeKind = .reinstallSameVersion(oldVer)
                } else {
                    changeKind = .downgrade(from: oldVer)
                }
            } else {
                changeKind = .upgrade(from: oldVer)
            }
            prevCaps = existing.effectiveCapabilities
            prevOrigins = existing.effectiveConnectOrigins
        } else {
            changeKind = .freshInstall
            prevCaps = []
            prevOrigins = []
        }

        let requestedCaps = Set(manifest.capabilities)
        let requestedOrigins = manifest.connectOrigins
        let prevOriginSet = Set(prevOrigins)

        return StagedAppInspection(
            stagedDirectory: finalStaged,
            manifest: manifest,
            changeKind: changeKind,
            previousCapabilities: prevCaps,
            previousConnectOrigins: prevOrigins,
            addedCapabilities: requestedCaps.subtracting(prevCaps),
            addedConnectOrigins: requestedOrigins.filter { !prevOriginSet.contains($0) },
            fileCount: scannedCount
        )
    }

    /// Atomically commits a verified staged package into `InstalledApps/<appId>` (archiving prior installed copy
    /// and its granted authorization snapshot for rollback) and updates `installed-apps-policy.json`.
    public func commitInstall(
        _ inspection: StagedAppInspection,
        allowDesktopWidget: Bool? = nil,
        approvedCapabilities: Set<Capability>? = nil,
        approvedConnectOrigins: [String]? = nil,
        managedInstallId: String? = nil
    ) throws {
        let fm = FileManager.default
        let appId = inspection.manifest.id
        let targetDir = try validatedDirectChild(appId: appId, under: installedAppsRoot)
        let rollbackDir = try validatedDirectChild(appId: appId, under: rollbackRoot)
        let rollbackAuthURL = try rollbackAuthSnapshotURL(for: appId)

        try fm.createDirectory(at: installedAppsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: rollbackRoot, withIntermediateDirectories: true)

        var policy = loadInstalledPolicyFile()
        let previousRule = policy.apps[appId]
        let previousManifest = fm.fileExists(atPath: targetDir.path) ? decodeManifestVersion(in: targetDir) : nil
        let priorRollbackAuthData = try? Data(contentsOf: rollbackAuthURL)
        var priorRollbackBackupDir: URL?
        let hadExistingInstall = fm.fileExists(atPath: targetDir.path)

        if hadExistingInstall {
            if fm.fileExists(atPath: rollbackDir.path) {
                try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
                let backup = stagingRoot.appendingPathComponent("old-rb-\(appId)-\(UUID().uuidString)", isDirectory: true)
                try fm.moveItem(at: rollbackDir, to: backup)
                priorRollbackBackupDir = backup
            }
            try fm.moveItem(at: targetDir, to: rollbackDir)
        }

        let restoreOnFailure: () -> Void = {
            if hadExistingInstall {
                if fm.fileExists(atPath: targetDir.path) {
                    try? fm.moveItem(at: targetDir, to: inspection.stagedDirectory)
                }
                if fm.fileExists(atPath: rollbackDir.path) {
                    try? fm.moveItem(at: rollbackDir, to: targetDir)
                }
                if let backup = priorRollbackBackupDir, fm.fileExists(atPath: backup.path) {
                    try? fm.moveItem(at: backup, to: rollbackDir)
                }
                if let priorAuth = priorRollbackAuthData {
                    try? priorAuth.write(to: rollbackAuthURL, options: .atomic)
                } else {
                    try? fm.removeItem(at: rollbackAuthURL)
                }
            } else if fm.fileExists(atPath: targetDir.path) {
                try? fm.moveItem(at: targetDir, to: inspection.stagedDirectory)
            }
        }

        do {
            try fm.moveItem(at: inspection.stagedDirectory, to: targetDir)

            if hadExistingInstall {
                let savedRule = previousRule ?? AppPolicyRule(
                    enabled: true,
                    minVersion: nil,
                    allowedCapabilities: previousManifest?.capabilities ?? [],
                    allowDesktopWidget: previousManifest?.desktopWidget?.enabled == true,
                    allowedConnectOrigins: previousManifest?.connectOrigins ?? []
                )
                try saveRollbackAuthSnapshot(RollbackAuthSnapshot(
                    appId: appId,
                    version: previousManifest?.version,
                    rule: savedRule
                ))
            }

            let finalWidget = allowDesktopWidget ?? (inspection.manifest.desktopWidget?.enabled == true)
            let finalCaps = approvedCapabilities ?? Set(inspection.manifest.capabilities)
            let finalOrigins = approvedConnectOrigins ?? inspection.manifest.connectOrigins
            policy.apps[appId] = AppPolicyRule(
                enabled: true,
                minVersion: nil,
                allowedCapabilities: finalCaps,
                allowDesktopWidget: finalWidget,
                allowedConnectOrigins: finalOrigins
            )
            var managedInstallIds = policy.managedInstallIds ?? [:]
            managedInstallIds[appId] = managedInstallId
            policy.managedInstallIds = managedInstallIds.isEmpty ? nil : managedInstallIds
            try saveInstalledPolicyFile(policy)

            if let backup = priorRollbackBackupDir {
                try? fm.removeItem(at: backup)
            }
        } catch {
            restoreOnFailure()
            throw AppInstallError.fileOperationFailed(error.localizedDescription)
        }
    }

    /// Swaps `.rollback/<appId>` back into `InstalledApps/<appId>` and atomically restores its saved
    /// authorization snapshot (respecting any later parent disable/widget revocation).
    /// When a legacy rollback backup lacks an auth snapshot and requires additional capabilities/origins
    /// beyond the current rule, throws `.rollbackRequiresApproval` unless `approveLegacyEscalation` is true.
    public func rollback(appId: String, approveLegacyEscalation: Bool = false) throws {
        let fm = FileManager.default
        let targetDir = try validatedDirectChild(appId: appId, under: installedAppsRoot)
        let rollbackDir = try validatedDirectChild(appId: appId, under: rollbackRoot)
        let rollbackAuthURL = try rollbackAuthSnapshotURL(for: appId)

        var rbIsDir: ObjCBool = false
        guard fm.fileExists(atPath: rollbackDir.path, isDirectory: &rbIsDir), rbIsDir.boolValue else {
            throw AppInstallError.rollbackUnavailable(appId)
        }

        let rollbackManifest = decodeManifestVersion(in: rollbackDir)
        if let issue = rollbackManifest?.hostCompatibilityIssue(currentVersion: hostVersion) {
            throw AppInstallError.invalidManifest(issue.message)
        }
        let currentManifest = fm.fileExists(atPath: targetDir.path) ? decodeManifestVersion(in: targetDir) : nil
        var policy = loadInstalledPolicyFile()
        let currentRule = policy.apps[appId]
        let savedSnapshot = loadRollbackAuthSnapshot(appId: appId)

        let restoredRule: AppPolicyRule
        if let saved = savedSnapshot {
            let manifestCaps = rollbackManifest?.capabilities ?? saved.rule.allowedCapabilities
            let manifestOrigins = Set(rollbackManifest?.connectOrigins ?? saved.rule.allowedConnectOrigins)
            let restoredCaps = saved.rule.allowedCapabilities.intersection(manifestCaps)
            let restoredOrigins = saved.rule.allowedConnectOrigins.filter { manifestOrigins.contains($0) }
            // Preserve later parent disablement / widget revocation decisions
            let effectiveEnabled = (currentRule?.enabled ?? true) && saved.rule.enabled
            let effectiveWidget = (currentRule?.allowDesktopWidget ?? true) && saved.rule.allowDesktopWidget
            restoredRule = AppPolicyRule(
                enabled: effectiveEnabled,
                minVersion: currentRule?.minVersion ?? saved.rule.minVersion,
                allowedCapabilities: restoredCaps,
                allowDesktopWidget: effectiveWidget,
                allowedConnectOrigins: restoredOrigins
            )
        } else {
            let rbCaps = rollbackManifest?.capabilities ?? []
            let rbOrigins = rollbackManifest?.connectOrigins ?? []
            let curCaps = currentRule?.allowedCapabilities ?? []
            let curOrigins = Set(currentRule?.allowedConnectOrigins ?? [])
            let addedCaps = rbCaps.subtracting(curCaps)
            let addedOrigins = rbOrigins.filter { !curOrigins.contains($0) }
            if (!addedCaps.isEmpty || !addedOrigins.isEmpty) && !approveLegacyEscalation {
                throw AppInstallError.rollbackRequiresApproval(
                    appId: appId,
                    addedCapabilities: addedCaps,
                    addedConnectOrigins: addedOrigins
                )
            }
            restoredRule = AppPolicyRule(
                enabled: currentRule?.enabled ?? true,
                minVersion: currentRule?.minVersion,
                allowedCapabilities: rbCaps,
                allowDesktopWidget: (currentRule?.allowDesktopWidget ?? true) && (rollbackManifest?.desktopWidget?.enabled == true),
                allowedConnectOrigins: rbOrigins
            )
        }

        let priorAuthData = try? Data(contentsOf: rollbackAuthURL)
        let hadCurrentTarget = fm.fileExists(atPath: targetDir.path)
        let tempSwap = stagingRoot.appendingPathComponent("swap-\(appId)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)

        if hadCurrentTarget {
            try fm.moveItem(at: targetDir, to: tempSwap)
        }

        let revertSwap: () -> Void = {
            if fm.fileExists(atPath: targetDir.path) && !fm.fileExists(atPath: rollbackDir.path) {
                try? fm.moveItem(at: targetDir, to: rollbackDir)
            } else if fm.fileExists(atPath: targetDir.path) && fm.fileExists(atPath: rollbackDir.path) {
                // Both already swapped; swap them back
                let tmpBack = self.stagingRoot.appendingPathComponent("revert-\(appId)-\(UUID().uuidString)", isDirectory: true)
                try? fm.moveItem(at: rollbackDir, to: tmpBack)
                try? fm.moveItem(at: targetDir, to: rollbackDir)
                try? fm.moveItem(at: tmpBack, to: targetDir)
            }
            if hadCurrentTarget && !fm.fileExists(atPath: targetDir.path) && fm.fileExists(atPath: tempSwap.path) {
                try? fm.moveItem(at: tempSwap, to: targetDir)
            }
            if let priorAuthData {
                try? priorAuthData.write(to: rollbackAuthURL, options: .atomic)
            } else {
                try? fm.removeItem(at: rollbackAuthURL)
            }
        }

        do {
            try fm.moveItem(at: rollbackDir, to: targetDir)
            if hadCurrentTarget && fm.fileExists(atPath: tempSwap.path) {
                try fm.moveItem(at: tempSwap, to: rollbackDir)
            }

            if let currentRule {
                try saveRollbackAuthSnapshot(RollbackAuthSnapshot(
                    appId: appId,
                    version: currentManifest?.version,
                    rule: currentRule
                ))
            } else if let currentManifest {
                try saveRollbackAuthSnapshot(RollbackAuthSnapshot(
                    appId: appId,
                    version: currentManifest.version,
                    rule: AppPolicyRule(
                        enabled: true,
                        minVersion: nil,
                        allowedCapabilities: currentManifest.capabilities,
                        allowDesktopWidget: currentManifest.desktopWidget?.enabled == true,
                        allowedConnectOrigins: currentManifest.connectOrigins
                    )
                ))
            } else {
                try? fm.removeItem(at: rollbackAuthURL)
            }

            policy.apps[appId] = restoredRule
            policy.managedInstallIds?[appId] = nil
            try saveInstalledPolicyFile(policy)
        } catch {
            revertSwap()
            throw AppInstallError.fileOperationFailed(error.localizedDescription)
        }
    }

    /// Removes the installed package, rollback snapshot, rollback auth snapshot, and installed policy entry for `appId`.
    @discardableResult
    public func uninstall(appId: String) throws -> Bool {
        let fm = FileManager.default
        let targetDir = try validatedDirectChild(appId: appId, under: installedAppsRoot)
        let rollbackDir = try validatedDirectChild(appId: appId, under: rollbackRoot)
        let rollbackAuthURL = try rollbackAuthSnapshotURL(for: appId)
        var removedAny = false

        if fm.fileExists(atPath: targetDir.path) {
            try fm.removeItem(at: targetDir)
            removedAny = true
        }
        if fm.fileExists(atPath: rollbackDir.path) {
            try fm.removeItem(at: rollbackDir)
            removedAny = true
        }
        if fm.fileExists(atPath: rollbackAuthURL.path) {
            try fm.removeItem(at: rollbackAuthURL)
            removedAny = true
        }

        var rules = loadInstalledPolicyRules()
        if rules.removeValue(forKey: appId) != nil {
            try saveInstalledPolicyRules(rules)
            removedAny = true
        }
        return removedAny
    }

    private func validateRequiredRegularFile(
        relativePath: String,
        within root: URL,
        allowedExtensions: Set<String>,
        label: String,
        violations: inout [String]
    ) {
        let fm = FileManager.default
        do {
            let resolved = try PathSanitizer.resolveStrict(
                relativePath: relativePath,
                within: root,
                allowedExtensions: allowedExtensions
            )
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir),
                  !isDir.boolValue,
                  fm.isReadableFile(atPath: resolved.path) else {
                violations.append("\(label)不存在或不是可读普通文件：\(relativePath)")
                return
            }
        } catch {
            violations.append("\(label)路径无效或缺失：\(relativePath)")
        }
    }

    private func copyDirectorySafely(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let sourceReal = source.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = sourceReal.path.hasSuffix("/") ? sourceReal.path : sourceReal.path + "/"
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        guard let enumerator = fm.enumerator(
            at: sourceReal,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw AppInstallError.fileOperationFailed("无法遍历目录：\(source.path)")
        }

        for case let itemURL as URL in enumerator {
            let values = try itemURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let resolved = itemURL.resolvingSymlinksInPath().standardizedFileURL
            if values.isSymbolicLink == true {
                guard resolved.path.hasPrefix(rootPrefix) else {
                    throw AppInstallError.complianceViolation(["禁止指向应用目录外部的符号链接：\(itemURL.lastPathComponent)"])
                }
            }
            let standardizedItem = itemURL.standardizedFileURL.path
            guard standardizedItem.hasPrefix(rootPrefix) else { continue }
            let relPath = String(standardizedItem.dropFirst(rootPrefix.count))
            if relPath.isEmpty { continue }
            let destURL = destination.appendingPathComponent(relPath)
            if values.isDirectory == true {
                try fm.createDirectory(at: destURL, withIntermediateDirectories: true)
            } else {
                try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: itemURL, to: destURL)
            }
        }
    }

    private static let maxPackageBytes = 32 * 1024 * 1024
    private static let maxExpandedBytes = 96 * 1024 * 1024
    private static let maxArchiveEntries = 1024

    private func extractZipArchive(_ zipURL: URL, into destination: URL) throws {
        let fm = FileManager.default
        let attributes = try fm.attributesOfItem(atPath: zipURL.path)
        let archiveSize = (attributes[.size] as? NSNumber)?.intValue ?? -1
        guard archiveSize > 0, archiveSize <= Self.maxPackageBytes else {
            throw AppInstallError.archiveExtractionFailed("应用包大小须在 32 MiB 以内。")
        }
        let archiveData = try Data(contentsOf: zipURL)
        guard archiveData.count == archiveSize else {
            throw AppInstallError.archiveExtractionFailed("读取应用包失败。")
        }
        try SafeZipExtractor.extract(
            archiveData: archiveData,
            into: destination,
            maxEntries: Self.maxArchiveEntries,
            maxExpandedBytes: Self.maxExpandedBytes
        )
    }

    private func resolveExtractedAppRoot(in unpackedDir: URL) -> URL {
        let fm = FileManager.default
        let directManifest = unpackedDir.appendingPathComponent("manifest.json")
        if fm.fileExists(atPath: directManifest.path) {
            return unpackedDir
        }
        let children = (try? fm.contentsOfDirectory(
            at: unpackedDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter { $0.lastPathComponent != "__MACOSX" } ?? []

        if children.count == 1,
           (try? children[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
           fm.fileExists(atPath: children[0].appendingPathComponent("manifest.json").path) {
            return children[0]
        }
        return unpackedDir
    }

    private func scanDirectoryCompliance(
        root: URL,
        allowedExtensions: Set<String>,
        violations: inout [String]
    ) throws -> Int {
        let fm = FileManager.default
        let rootReal = root.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootReal.path.hasSuffix("/") ? rootReal.path : rootReal.path + "/"
        var fileCount = 0

        guard let enumerator = fm.enumerator(
            at: rootReal,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return 0
        }

        for case let fileURL as URL in enumerator {
            let name = fileURL.lastPathComponent
            if name == ".DS_Store" || name == "__MACOSX" { continue }
            let values = try fileURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                let target = fileURL.resolvingSymlinksInPath().standardizedFileURL
                if !target.path.hasPrefix(rootPrefix) {
                    violations.append("符号链接越界：\(name)")
                    continue
                }
            }
            if values.isDirectory == true { continue }
            fileCount += 1

            let standardizedPath = fileURL.standardizedFileURL.path
            let relPath = standardizedPath.hasPrefix(rootPrefix)
                ? String(standardizedPath.dropFirst(rootPrefix.count))
                : name
            let ext = fileURL.pathExtension.lowercased()
            if !allowedExtensions.contains(ext) {
                violations.append("不允许的文件扩展名：\(relPath)")
                continue
            }

            if ext == "html" || ext == "htm" {
                if let html = try? String(contentsOf: fileURL, encoding: .utf8) {
                    checkHtmlCSP(html: html, relPath: relPath, root: rootReal, violations: &violations)
                }
            } else if ext == "css" {
                if let css = try? String(contentsOf: fileURL, encoding: .utf8) {
                    checkCssExternalRefs(css: css, relPath: relPath, violations: &violations)
                }
            }
        }

        return fileCount
    }

    private func checkHtmlCSP(html: String, relPath: String, root: URL, violations: inout [String]) {
        let stripped = Self.replacingMatches(in: html, pattern: "<!--[\\s\\S]*?-->", with: "")

        // 1. Disallow non-empty inline executable <script> and validate bundled <script src>
        if let scriptRegex = try? NSRegularExpression(pattern: "<script\\b([^>]*)>([\\s\\S]*?)</script>", options: [.caseInsensitive]) {
            let ns = stripped as NSString
            for match in scriptRegex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                let body = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let srcValue = Self.extractAttributeValue(named: "src", from: attrs)
                let isJson = attrs.range(of: "\\btype\\s*=\\s*[\"']application/(ld\\+)?json[\"']", options: [.regularExpression, .caseInsensitive]) != nil
                if srcValue == nil && !isJson && !body.isEmpty {
                    violations.append("\(relPath) 包含内联 <script> 代码块（会被严格 CSP 拦截）")
                }
                if let srcValue {
                    validateBundledAssetReference(
                        rawValue: srcValue,
                        tagLabel: "<script src>",
                        htmlRelPath: relPath,
                        root: root,
                        violations: &violations
                    )
                }
            }
        }

        // 2. Disallow inline on*= handlers and javascript: links
        if let tagRegex = try? NSRegularExpression(pattern: "<[a-zA-Z][a-zA-Z0-9-]*\\b([^>]*?)>", options: []) {
            let ns = stripped as NSString
            var reportedInlineEvent = false
            var reportedJavaScriptURL = false
            for match in tagRegex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                if !reportedInlineEvent,
                   attrs.range(of: "(?:^|[\\s\"'/])on[a-z]{2,}\\s*=", options: [.regularExpression, .caseInsensitive]) != nil {
                    violations.append("\(relPath) 包含内联事件属性（on*=），请改用 addEventListener")
                    reportedInlineEvent = true
                }
                if !reportedJavaScriptURL,
                   attrs.range(of: "\\b(href|src)\\s*=\\s*(?:[\"']\\s*javascript:|javascript:)", options: [.regularExpression, .caseInsensitive]) != nil {
                    violations.append("\(relPath) 禁止使用 javascript: 伪协议链接")
                    reportedJavaScriptURL = true
                }
            }
        }

        // 3. Validate bundled <link href> (reject external/protocol-relative URLs and missing files)
        if let linkRegex = try? NSRegularExpression(pattern: "<link\\b([^>]*)>", options: [.caseInsensitive]) {
            let ns = stripped as NSString
            for match in linkRegex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                if let hrefValue = Self.extractAttributeValue(named: "href", from: attrs) {
                    validateBundledAssetReference(
                        rawValue: hrefValue,
                        tagLabel: "<link href>",
                        htmlRelPath: relPath,
                        root: root,
                        violations: &violations
                    )
                }
            }
        }
    }

    private func validateBundledAssetReference(
        rawValue: String,
        tagLabel: String,
        htmlRelPath: String,
        root: URL,
        violations: inout [String]
    ) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            violations.append("\(htmlRelPath) 中的 \(tagLabel) 不能为空")
            return
        }
        if trimmed.range(of: "^(?:https?:)?//", options: [.regularExpression, .caseInsensitive]) != nil {
            violations.append("\(htmlRelPath) 禁止通过 \(tagLabel) 引用外网资源，请随包内置")
            return
        }
        if trimmed.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil {
            violations.append("\(htmlRelPath) 中的 \(tagLabel) 须使用包内相对路径：\(trimmed)")
            return
        }
        let pathOnly = trimmed.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? trimmed
        let decoded = pathOnly.removingPercentEncoding ?? pathOnly
        guard !decoded.isEmpty, !decoded.hasPrefix("/") else {
            violations.append("\(htmlRelPath) 中的 \(tagLabel) 须使用包内相对路径：\(trimmed)")
            return
        }

        let parentDir = (htmlRelPath as NSString).deletingLastPathComponent
        let combined = parentDir.isEmpty ? decoded : (parentDir as NSString).appendingPathComponent(decoded)
        guard let resolved = try? PathSanitizer.resolveStrict(relativePath: combined, within: root) else {
            violations.append("\(htmlRelPath) 中的 \(tagLabel) 路径无效或越界：\(trimmed)")
            return
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir), !isDir.boolValue else {
            violations.append("\(htmlRelPath) 缺少随包资源：\(decoded)")
            return
        }
    }

    private static func extractAttributeValue(named attribute: String, from attrs: String) -> String? {
        let pattern = "(?:^|[\\s\"'/])\(attribute)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'=<>`]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = attrs as NSString
        guard let match = regex.firstMatch(in: attrs, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for group in 1...3 {
            let range = match.range(at: group)
            if range.location != NSNotFound {
                return ns.substring(with: range)
            }
        }
        return nil
    }

    private func checkCssExternalRefs(css: String, relPath: String, violations: inout [String]) {
        let stripped = Self.replacingMatches(in: css, pattern: "/\\*[\\s\\S]*?\\*/", with: "")
        if stripped.range(of: "@import\\s+(?:url\\(\\s*)?[\"']?(?:https?:)?//", options: [.regularExpression, .caseInsensitive]) != nil {
            violations.append("\(relPath) 禁止通过 @import 引用外网样式")
        }
        if stripped.range(of: "url\\(\\s*[\"']?(?:https?:)?//", options: [.regularExpression, .caseInsensitive]) != nil {
            violations.append("\(relPath) 禁止在 url() 中引用外网资源")
        }
    }

    private static func replacingMatches(in input: String, pattern: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return input }
        let range = NSRange(location: 0, length: (input as NSString).length)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: replacement)
    }

    private static func isValidAppId(_ id: String) -> Bool {
        id.range(of: "^[a-z0-9][a-z0-9-]{1,62}$", options: .regularExpression) != nil
    }
}
