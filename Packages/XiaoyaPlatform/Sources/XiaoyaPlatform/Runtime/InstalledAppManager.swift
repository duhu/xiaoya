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
    case archiveExtractionFailed(String)
    case missingManifest
    case invalidManifest(String)
    case unsupportedEntryKind(String)
    case complianceViolation([String])
    case rollbackUnavailable(String)
    case fileOperationFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidPackagePath(msg): return msg
        case let .archiveExtractionFailed(msg): return "解压应用包失败：\(msg)"
        case .missingManifest: return "应用包中缺少 manifest.json。"
        case let .invalidManifest(msg): return "manifest.json 校验失败：\(msg)"
        case let .unsupportedEntryKind(msg): return msg
        case let .complianceViolation(items): return "应用未通过小芽安全合规检查：\n• " + items.joined(separator: "\n• ")
        case let .rollbackUnavailable(appId): return "未找到应用 \(appId) 的可回滚版本。"
        case let .fileOperationFailed(msg): return "文件操作失败：\(msg)"
        }
    }
}

public struct InstalledAppPolicyFile: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public var apps: [String: AppPolicyRule]

    public init(schemaVersion: Int = XiaoyaCoreInfo.policySchemaVersion, apps: [String: AppPolicyRule] = [:]) {
        self.schemaVersion = schemaVersion
        self.apps = apps
    }
}

/// Manages local installation, atomic updates with rollback snapshots, compliance gating,
/// and uninstallation for parent-approved apps under `~/Library/Application Support/XiaoyaLauncher/`.
public struct InstalledAppManager: Sendable {
    public let storageRoot: URL

    public static var defaultStorageRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
    }

    public init(storageRoot: URL = InstalledAppManager.defaultStorageRoot) {
        self.storageRoot = storageRoot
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
        let dir = installedAppsRoot.appendingPathComponent(appId, isDirectory: true)
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
    }

    public func hasRollback(appId: String) -> Bool {
        let dir = rollbackRoot.appendingPathComponent(appId, isDirectory: true)
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
    }

    public func loadInstalledPolicyRules() -> [String: AppPolicyRule] {
        guard FileManager.default.fileExists(atPath: installedPolicyURL.path),
              let data = try? Data(contentsOf: installedPolicyURL),
              let decoded = try? JSONDecoder().decode(InstalledAppPolicyFile.self, from: data),
              decoded.schemaVersion == XiaoyaCoreInfo.policySchemaVersion else {
            return [:]
        }
        return decoded.apps
    }

    public func saveInstalledPolicyRules(_ rules: [String: AppPolicyRule]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = try encoder.encode(InstalledAppPolicyFile(apps: rules))
        try payload.write(to: installedPolicyURL, options: .atomic)
    }

    public func setPolicyOverride(appId: String, rule: AppPolicyRule) throws {
        var rules = loadInstalledPolicyRules()
        rules[appId] = rule
        try saveInstalledPolicyRules(rules)
    }

    public func removePolicyOverride(appId: String) throws {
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

        do {
            _ = try PathSanitizer.resolveStrict(
                relativePath: manifest.icon,
                within: contentRoot,
                allowedExtensions: ["svg", "png", "webp"]
            )
        } catch {
            violations.append("图标路径无效或缺失：\(manifest.icon)")
        }

        do {
            _ = try PathSanitizer.resolveStrict(
                relativePath: entryPath,
                within: contentRoot,
                allowedExtensions: ["html", "htm"]
            )
        } catch {
            violations.append("入口页面无效或缺失：\(entryPath)")
        }

        if let widgetEntry = manifest.desktopWidget?.entryPath {
            do {
                _ = try PathSanitizer.resolveStrict(
                    relativePath: widgetEntry,
                    within: contentRoot,
                    allowedExtensions: ["html", "htm"]
                )
            } catch {
                violations.append("桌面组件入口页面无效或缺失：\(widgetEntry)")
            }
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

    /// Atomically commits a verified staged package into `InstalledApps/<appId>` (archiving prior installed copy for rollback)
    /// and updates `installed-apps-policy.json`.
    public func commitInstall(
        _ inspection: StagedAppInspection,
        allowDesktopWidget: Bool? = nil,
        approvedCapabilities: Set<Capability>? = nil,
        approvedConnectOrigins: [String]? = nil
    ) throws {
        let fm = FileManager.default
        let appId = inspection.manifest.id
        try fm.createDirectory(at: installedAppsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: rollbackRoot, withIntermediateDirectories: true)

        let targetDir = installedAppsRoot.appendingPathComponent(appId, isDirectory: true)
        let rollbackDir = rollbackRoot.appendingPathComponent(appId, isDirectory: true)

        if fm.fileExists(atPath: targetDir.path) {
            if fm.fileExists(atPath: rollbackDir.path) {
                try fm.removeItem(at: rollbackDir)
            }
            try fm.moveItem(at: targetDir, to: rollbackDir)
        }

        do {
            try fm.moveItem(at: inspection.stagedDirectory, to: targetDir)
        } catch {
            // Restore rollback immediately if atomic move fails
            if !fm.fileExists(atPath: targetDir.path), fm.fileExists(atPath: rollbackDir.path) {
                try? fm.moveItem(at: rollbackDir, to: targetDir)
            }
            throw AppInstallError.fileOperationFailed(error.localizedDescription)
        }

        var rules = loadInstalledPolicyRules()
        let finalWidget = allowDesktopWidget ?? (inspection.manifest.desktopWidget?.enabled == true)
        let finalCaps = approvedCapabilities ?? Set(inspection.manifest.capabilities)
        let finalOrigins = approvedConnectOrigins ?? inspection.manifest.connectOrigins
        rules[appId] = AppPolicyRule(
            enabled: true,
            minVersion: nil,
            allowedCapabilities: finalCaps,
            allowDesktopWidget: finalWidget,
            allowedConnectOrigins: finalOrigins
        )
        try saveInstalledPolicyRules(rules)
    }

    /// Swaps `.rollback/<appId>` back into `InstalledApps/<appId>`.
    public func rollback(appId: String) throws {
        let fm = FileManager.default
        let targetDir = installedAppsRoot.appendingPathComponent(appId, isDirectory: true)
        let rollbackDir = rollbackRoot.appendingPathComponent(appId, isDirectory: true)
        guard fm.fileExists(atPath: rollbackDir.path) else {
            throw AppInstallError.rollbackUnavailable(appId)
        }

        let tempSwap = stagingRoot.appendingPathComponent("swap-\(appId)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        if fm.fileExists(atPath: targetDir.path) {
            try fm.moveItem(at: targetDir, to: tempSwap)
        }
        do {
            try fm.moveItem(at: rollbackDir, to: targetDir)
            if fm.fileExists(atPath: tempSwap.path) {
                try fm.moveItem(at: tempSwap, to: rollbackDir)
            }
        } catch {
            if !fm.fileExists(atPath: targetDir.path), fm.fileExists(atPath: tempSwap.path) {
                try? fm.moveItem(at: tempSwap, to: targetDir)
            }
            throw AppInstallError.fileOperationFailed(error.localizedDescription)
        }
    }

    /// Removes the installed package, rollback snapshot, and installed policy entry for `appId`.
    @discardableResult
    public func uninstall(appId: String) throws -> Bool {
        let fm = FileManager.default
        let targetDir = installedAppsRoot.appendingPathComponent(appId, isDirectory: true)
        let rollbackDir = rollbackRoot.appendingPathComponent(appId, isDirectory: true)
        var removedAny = false

        if fm.fileExists(atPath: targetDir.path) {
            try fm.removeItem(at: targetDir)
            removedAny = true
        }
        if fm.fileExists(atPath: rollbackDir.path) {
            try fm.removeItem(at: rollbackDir)
            removedAny = true
        }

        var rules = loadInstalledPolicyRules()
        if rules.removeValue(forKey: appId) != nil {
            try saveInstalledPolicyRules(rules)
            removedAny = true
        }
        return removedAny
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

    private func extractZipArchive(_ zipURL: URL, into destination: URL) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-xk", zipURL.path, destination.path]
        let stderrPipe = Pipe()
        proc.standardError = stderrPipe
        proc.standardOutput = Pipe()
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errText = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw AppInstallError.archiveExtractionFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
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
                    checkHtmlCSP(html: html, relPath: relPath, violations: &violations)
                }
            } else if ext == "css" {
                if let css = try? String(contentsOf: fileURL, encoding: .utf8) {
                    checkCssExternalRefs(css: css, relPath: relPath, violations: &violations)
                }
            }
        }

        return fileCount
    }

    private func checkHtmlCSP(html: String, relPath: String, violations: inout [String]) {
        let stripped = Self.replacingMatches(in: html, pattern: "<!--[\\s\\S]*?-->", with: "")

        // 1. Disallow non-empty inline executable <script>
        if let scriptRegex = try? NSRegularExpression(pattern: "<script\\b([^>]*)>([\\s\\S]*?)</script>", options: [.caseInsensitive]) {
            let ns = stripped as NSString
            for match in scriptRegex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                let body = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let hasSrc = attrs.range(of: "\\bsrc\\s*=", options: [.regularExpression, .caseInsensitive]) != nil
                let isJson = attrs.range(of: "\\btype\\s*=\\s*[\"']application/(ld\\+)?json[\"']", options: [.regularExpression, .caseInsensitive]) != nil
                if !hasSrc && !isJson && !body.isEmpty {
                    violations.append("\(relPath) 包含内联 <script> 代码块（会被严格 CSP 拦截）")
                }
                if attrs.range(of: "\\bsrc\\s*=\\s*[\"']\\s*https?://", options: [.regularExpression, .caseInsensitive]) != nil {
                    violations.append("\(relPath) 禁止引用外网 <script src=\"http(s)://...\">")
                }
            }
        }

        // 2. Disallow inline on*= handlers and javascript: links
        if let tagRegex = try? NSRegularExpression(pattern: "<[a-zA-Z][a-zA-Z0-9-]*\\b([^>]*?)>", options: []) {
            let ns = stripped as NSString
            for match in tagRegex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
                let attrs = ns.substring(with: match.range(at: 1))
                if attrs.range(of: "\\son[a-z]{2,}\\s*=", options: [.regularExpression, .caseInsensitive]) != nil {
                    violations.append("\(relPath) 包含内联事件属性（on*=），请改用 addEventListener")
                    break
                }
                if attrs.range(of: "\\b(href|src)\\s*=\\s*[\"']\\s*javascript:", options: [.regularExpression, .caseInsensitive]) != nil {
                    violations.append("\(relPath) 禁止使用 javascript: 伪协议链接")
                    break
                }
            }
        }

        // 3. Disallow external <link href="http(s)://...">
        if stripped.range(of: "<link\\b[^>]*\\bhref\\s*=\\s*[\"']\\s*https?://", options: [.regularExpression, .caseInsensitive]) != nil {
            violations.append("\(relPath) 禁止引用外网 <link> 资源，请随包内置")
        }
    }

    private func checkCssExternalRefs(css: String, relPath: String, violations: inout [String]) {
        let stripped = Self.replacingMatches(in: css, pattern: "/\\*[\\s\\S]*?\\*/", with: "")
        if stripped.range(of: "@import\\s+(?:url\\(\\s*)?[\"']?https?://", options: [.regularExpression, .caseInsensitive]) != nil {
            violations.append("\(relPath) 禁止通过 @import 引用外网样式")
        }
        if stripped.range(of: "url\\(\\s*[\"']?https?://", options: [.regularExpression, .caseInsensitive]) != nil {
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
