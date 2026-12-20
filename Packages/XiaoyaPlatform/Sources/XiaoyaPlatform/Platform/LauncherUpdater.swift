import CryptoKit
import Foundation

public struct LauncherReleaseManifest: Codable, Equatable, Sendable {
    public let available: Bool
    public let version: String
    public let build: Int
    public let minimumMacOS: String?
    public let mandatory: Bool?
    public let releaseNotes: String?
    public let sha256: String
    public let byteSize: Int64
    public let ed25519Signature: String?
    public let downloadPath: String
    public let publishedAt: String?

    public init(
        available: Bool = true,
        version: String,
        build: Int,
        minimumMacOS: String? = nil,
        mandatory: Bool? = false,
        releaseNotes: String? = nil,
        sha256: String,
        byteSize: Int64,
        ed25519Signature: String? = nil,
        downloadPath: String,
        publishedAt: String? = nil
    ) {
        self.available = available
        self.version = version
        self.build = build
        self.minimumMacOS = minimumMacOS
        self.mandatory = mandatory
        self.releaseNotes = releaseNotes
        self.sha256 = sha256
        self.byteSize = byteSize
        self.ed25519Signature = ed25519Signature
        self.downloadPath = downloadPath
        self.publishedAt = publishedAt
    }
}

public enum LauncherUpdateTrustLevel: String, Equatable, Sendable {
    case ed25519Verified
    case sha256OnlyUnpinned
}

public enum LauncherUpdateCheckResult: Equatable, Sendable {
    case notPaired
    case upToDate
    case available(LauncherReleaseManifest, trustLevel: LauncherUpdateTrustLevel)
}

public struct StagedLauncherUpdate: Equatable, Sendable {
    public let manifest: LauncherReleaseManifest
    public let stagingDirectory: URL
    public let appBundleURL: URL
    public let trustLevel: LauncherUpdateTrustLevel
}

public enum LauncherUpdateError: LocalizedError, Equatable, Sendable {
    case notPaired
    case invalidManifest(String)
    case missingSignature
    case invalidSignature
    case unsupportedMacOS(required: String)
    case downloadFailed(String)
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case sizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch
    case extractionFailed(String)
    case invalidBundle(String)
    case codeSignatureInvalid(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notPaired:
            return "请先登录小芽家庭账号后再检查更新。"
        case let .invalidManifest(reason):
            return "更新清单无效：\(reason)"
        case .missingSignature:
            return "更新包缺少 Ed25519 发布签名，已拒绝安装。"
        case .invalidSignature:
            return "更新包 Ed25519 签名校验失败，已拒绝安装。"
        case let .unsupportedMacOS(required):
            return "新版本需要 macOS \(required) 或更高版本。"
        case let .downloadFailed(reason):
            return "下载更新包失败：\(reason)"
        case let .insufficientDiskSpace(requiredBytes, availableBytes):
            let requiredText = Self.formatByteCount(requiredBytes)
            let availableText = Self.formatByteCount(max(0, availableBytes))
            return "设备磁盘空间不足：本次更新至少需要约 \(requiredText) 可用空间，当前仅剩 \(availableText)。已自动清理小芽临时缓存，仍不足以完成更新，请先清理设备磁盘空间（如废纸篓、下载目录）后再重试。"
        case let .sizeMismatch(expected, actual):
            return "更新包大小不匹配（预期 \(expected) 字节，实际 \(actual) 字节）。"
        case .checksumMismatch:
            return "更新包 SHA-256 校验失败，文件可能已损坏。"
        case let .extractionFailed(reason):
            return "解压更新包失败：\(reason)"
        case let .invalidBundle(reason):
            return "更新包内容校验未通过：\(reason)"
        case let .codeSignatureInvalid(reason):
            return "更新包代码签名校验未通过：\(reason)"
        case let .installFailed(reason):
            return "安装更新失败：\(reason)"
        }
    }

    private static func formatByteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }
}

public enum LauncherVersionComparator {
    public static func numericComponents(of version: String) -> [Int] {
        let core = version.split(separator: "-", maxSplits: 1).first.map(String.init) ?? version
        return core.split(separator: ".").map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
    }

    public static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        let a = numericComponents(of: lhs)
        let b = numericComponents(of: rhs)
        let count = max(a.count, b.count)
        for idx in 0..<count {
            let av = idx < a.count ? a[idx] : 0
            let bv = idx < b.count ? b[idx] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }

    public static func isNewer(
        candidateVersion: String,
        candidateBuild: Int,
        thanCurrentVersion currentVersion: String,
        currentBuild: Int
    ) -> Bool {
        let cmp = compareVersions(candidateVersion, currentVersion)
        if cmp != 0 { return cmp > 0 }
        return candidateBuild > currentBuild
    }

    public static func meetsMinimumOS(_ minimum: String?, current: OperatingSystemVersion) -> Bool {
        guard let minimum, !minimum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return true
        }
        let currentStr = "\(current.majorVersion).\(current.minorVersion).\(current.patchVersion)"
        return compareVersions(currentStr, minimum) >= 0
    }
}

public enum LauncherUpdateSignatureVerifier {
    public static func canonicalPayload(
        version: String,
        build: Int,
        sha256: String,
        byteSize: Int64
    ) -> Data {
        let text = "xiaoya-launcher-release-v1\n\(version)\n\(build)\n\(sha256.lowercased())\n\(byteSize)\n"
        return Data(text.utf8)
    }

    public static func verify(
        manifest: LauncherReleaseManifest,
        pinnedPublicKeyBase64: String?
    ) throws -> LauncherUpdateTrustLevel {
        let trimmedKey = pinnedPublicKeyBase64?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedKey.isEmpty {
            return .sha256OnlyUnpinned
        }
        guard let rawKey = Data(base64Encoded: trimmedKey),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else {
            throw LauncherUpdateError.invalidSignature
        }
        guard let sigB64 = manifest.ed25519Signature?.trimmingCharacters(in: .whitespacesAndNewlines),
              !sigB64.isEmpty else {
            throw LauncherUpdateError.missingSignature
        }
        guard let signature = Data(base64Encoded: sigB64) else {
            throw LauncherUpdateError.invalidSignature
        }
        let payload = canonicalPayload(
            version: manifest.version,
            build: manifest.build,
            sha256: manifest.sha256,
            byteSize: manifest.byteSize
        )
        guard publicKey.isValidSignature(signature, for: payload) else {
            throw LauncherUpdateError.invalidSignature
        }
        return .ed25519Verified
    }
}

public actor LauncherUpdateClient {
    public typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    public typealias FileDownloader = @Sendable (URLRequest, @escaping @Sendable (Double) -> Void) async throws -> (URL, HTTPURLResponse)
    public typealias CodeSignValidator = @Sendable (URL, String?) throws -> Void
    public typealias AvailableDiskSpaceProvider = @Sendable (URL) -> Int64?

    private static let maxPackageBytes: Int64 = 512 * 1024 * 1024
    private static let downloadSpaceHeadroomBytes: Int64 = 80 * 1024 * 1024
    private static let extractionSpaceHeadroomBytes: Int64 = 64 * 1024 * 1024

    private let pairing: PlatformPairingClient
    private let stagingRoot: URL
    private let reclaimableDirectories: [URL]
    private let dataLoader: DataLoader
    private let fileDownloader: FileDownloader
    private let codeSignValidator: CodeSignValidator
    private let availableDiskSpaceProvider: AvailableDiskSpaceProvider

    public init(
        pairing: PlatformPairingClient,
        stagingRoot: URL? = nil,
        reclaimableDirectories: [URL]? = nil,
        dataLoader: DataLoader? = nil,
        fileDownloader: FileDownloader? = nil,
        codeSignValidator: CodeSignValidator? = nil,
        availableDiskSpaceProvider: AvailableDiskSpaceProvider? = nil
    ) {
        self.pairing = pairing
        if let stagingRoot {
            self.stagingRoot = stagingRoot
            self.reclaimableDirectories = reclaimableDirectories ?? []
        } else {
            self.stagingRoot = XiaoyaAppEnvironment.cachesDirectory.appendingPathComponent("Updates", isDirectory: true)
            self.reclaimableDirectories = reclaimableDirectories ?? Self.defaultReclaimableDirectories()
        }
        self.dataLoader = dataLoader ?? Self.defaultDataLoader
        self.fileDownloader = fileDownloader ?? Self.defaultFileDownloader
        self.codeSignValidator = codeSignValidator ?? Self.defaultCodeSignValidator
        self.availableDiskSpaceProvider = availableDiskSpaceProvider ?? Self.defaultAvailableDiskSpace
    }

    public static func defaultReclaimableDirectories(
        cachesDirectory: URL = XiaoyaAppEnvironment.cachesDirectory,
        userDataDirectory: URL = XiaoyaAppEnvironment.userDataDirectory
    ) -> [URL] {
        [
            LauncherUpdateInstaller.defaultBackupAppURL(userDataDirectory: userDataDirectory),
            cachesDirectory.appendingPathComponent("LearningFilePDFs", isDirectory: true),
            cachesDirectory.appendingPathComponent("ReadingPDFs", isDirectory: true),
            cachesDirectory.appendingPathComponent("LearningFileThumbs", isDirectory: true),
        ]
    }

    public static func requiredBytesForDownloadAndStage(zipByteSize: Int64) -> Int64 {
        let clamped = max(0, zipByteSize)
        return clamped * 5 + downloadSpaceHeadroomBytes
    }

    public static func requiredBytesForExtraction(zipByteSize: Int64) -> Int64 {
        let clamped = max(0, zipByteSize)
        return clamped * 4 + extractionSpaceHeadroomBytes
    }

    public func checkForUpdate(
        currentVersion: String,
        currentBuild: Int,
        arch: String = LauncherUpdateClient.currentArchitecture(),
        currentOSVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        pinnedPublicKeyBase64: String? = nil
    ) async throws -> LauncherUpdateCheckResult {
        guard let binding = try await pairing.deviceBinding() else {
            return .notPaired
        }
        var request = binding.request(path: "launcher-release")
        if let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = [
                URLQueryItem(name: "currentVersion", value: currentVersion),
                URLQueryItem(name: "currentBuild", value: String(currentBuild)),
                URLQueryItem(name: "arch", value: arch),
            ]
            request.url = components.url
        }
        request.timeoutInterval = 15

        let (data, response) = try await dataLoader(request)
        if response.statusCode == 204 || response.statusCode == 404 {
            return .upToDate
        }
        if response.statusCode == 401 || Self.responseNeedsNewPairing(data) {
            try? await pairing.invalidateBinding(binding)
            return .notPaired
        }
        guard (200...299).contains(response.statusCode) else {
            throw LauncherUpdateError.downloadFailed("HTTP \(response.statusCode)")
        }
        if data.isEmpty {
            return .upToDate
        }

        // Handle minimal {"available": false} payloads cleanly without requiring all fields.
        struct AvailabilityProbe: Decodable { let available: Bool? }
        if let probe = try? JSONDecoder().decode(AvailabilityProbe.self, from: data), probe.available == false {
            return .upToDate
        }

        let manifest: LauncherReleaseManifest
        do {
            manifest = try JSONDecoder().decode(LauncherReleaseManifest.self, from: data)
        } catch {
            throw LauncherUpdateError.invalidManifest(error.localizedDescription)
        }

        guard manifest.available else { return .upToDate }
        try validateManifestFields(manifest, currentOSVersion: currentOSVersion)
        guard LauncherVersionComparator.isNewer(
            candidateVersion: manifest.version,
            candidateBuild: manifest.build,
            thanCurrentVersion: currentVersion,
            currentBuild: currentBuild
        ) else {
            return .upToDate
        }

        let trustLevel = try LauncherUpdateSignatureVerifier.verify(
            manifest: manifest,
            pinnedPublicKeyBase64: pinnedPublicKeyBase64
        )
        return .available(manifest, trustLevel: trustLevel)
    }

    public func downloadAndStage(
        manifest: LauncherReleaseManifest,
        expectedBundleIdentifier: String,
        currentVersion: String,
        currentBuild: Int,
        requiredTeamIdentifier: String? = nil,
        pinnedPublicKeyBase64: String? = nil,
        onManifestRefreshed: (@Sendable (LauncherReleaseManifest) -> Void)? = nil,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> StagedLauncherUpdate {
        try await downloadAndStageInternal(
            manifest: manifest,
            expectedBundleIdentifier: expectedBundleIdentifier,
            currentVersion: currentVersion,
            currentBuild: currentBuild,
            requiredTeamIdentifier: requiredTeamIdentifier,
            pinnedPublicKeyBase64: pinnedPublicKeyBase64,
            allowStaleRefresh: true,
            onManifestRefreshed: onManifestRefreshed,
            onProgress: onProgress
        )
    }

    private func downloadAndStageInternal(
        manifest: LauncherReleaseManifest,
        expectedBundleIdentifier: String,
        currentVersion: String,
        currentBuild: Int,
        requiredTeamIdentifier: String? = nil,
        pinnedPublicKeyBase64: String? = nil,
        allowStaleRefresh: Bool,
        onManifestRefreshed: (@Sendable (LauncherReleaseManifest) -> Void)?,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> StagedLauncherUpdate {
        guard let binding = try await pairing.deviceBinding() else {
            throw LauncherUpdateError.notPaired
        }
        try validateManifestFields(manifest, currentOSVersion: ProcessInfo.processInfo.operatingSystemVersion)
        guard LauncherVersionComparator.isNewer(
            candidateVersion: manifest.version,
            candidateBuild: manifest.build,
            thanCurrentVersion: currentVersion,
            currentBuild: currentBuild
        ) else {
            throw LauncherUpdateError.invalidManifest("目标版本不高于当前版本。")
        }
        let trustLevel = try LauncherUpdateSignatureVerifier.verify(
            manifest: manifest,
            pinnedPublicKeyBase64: pinnedPublicKeyBase64
        )

        let cleanPath = try sanitizeRelativeDevicePath(manifest.downloadPath)
        var request = binding.request(path: cleanPath)
        request.timeoutInterval = 300

        let fm = FileManager.default
        try? fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        let downloadRequiredBytes = Self.requiredBytesForDownloadAndStage(zipByteSize: manifest.byteSize)
        try ensureDiskSpace(requiredBytes: downloadRequiredBytes)

        let (tempFileURL, response) = try await downloadWithTransientRetry(
            request: request,
            requiredBytes: downloadRequiredBytes,
            onProgress: onProgress
        )
        defer { try? FileManager.default.removeItem(at: tempFileURL) }

        if response.statusCode == 401 {
            try? await pairing.invalidateBinding(binding)
            throw LauncherUpdateError.notPaired
        }
        if response.statusCode == 404, allowStaleRefresh {
            let refreshed = try await checkForUpdate(
                currentVersion: currentVersion,
                currentBuild: currentBuild,
                pinnedPublicKeyBase64: pinnedPublicKeyBase64
            )
            switch refreshed {
            case let .available(latestManifest, _):
                if latestManifest.version != manifest.version
                    || latestManifest.build != manifest.build
                    || latestManifest.downloadPath != manifest.downloadPath {
                    onManifestRefreshed?(latestManifest)
                    return try await downloadAndStageInternal(
                        manifest: latestManifest,
                        expectedBundleIdentifier: expectedBundleIdentifier,
                        currentVersion: currentVersion,
                        currentBuild: currentBuild,
                        requiredTeamIdentifier: requiredTeamIdentifier,
                        pinnedPublicKeyBase64: pinnedPublicKeyBase64,
                        allowStaleRefresh: false,
                        onManifestRefreshed: onManifestRefreshed,
                        onProgress: onProgress
                    )
                }
            case .notPaired:
                throw LauncherUpdateError.notPaired
            case .upToDate:
                throw LauncherUpdateError.downloadFailed("服务器上的旧更新包已过期，当前已是最新版本。")
            }
        }
        guard (200...299).contains(response.statusCode) else {
            throw LauncherUpdateError.downloadFailed("HTTP \(response.statusCode)")
        }

        let (actualSize, actualSHA) = try computeSizeAndSHA256(of: tempFileURL)
        guard actualSize == manifest.byteSize else {
            throw LauncherUpdateError.sizeMismatch(expected: manifest.byteSize, actual: actualSize)
        }
        guard actualSHA.lowercased() == manifest.sha256.lowercased() else {
            throw LauncherUpdateError.checksumMismatch
        }

        try fm.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        let extractionRequiredBytes = Self.requiredBytesForExtraction(zipByteSize: manifest.byteSize)
        try ensureDiskSpace(requiredBytes: extractionRequiredBytes)

        let workDir = stagingRoot.appendingPathComponent("stage-\(UUID().uuidString)", isDirectory: true)
        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        do {
            try runTool(
                "/usr/bin/ditto",
                arguments: ["-x", "-k", tempFileURL.path, extractDir.path],
                requiredBytesOnNoSpace: extractionRequiredBytes
            )
            let appURL = try locateSingleAppBundle(in: extractDir)
            try validateExtractedAppBundle(
                at: appURL,
                expectedBundleIdentifier: expectedBundleIdentifier,
                expectedVersion: manifest.version,
                expectedBuild: manifest.build
            )
            // Strip quarantine attribute before verification/install.
            _ = try? runTool("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", appURL.path])
            try codeSignValidator(appURL, requiredTeamIdentifier)
            return StagedLauncherUpdate(
                manifest: manifest,
                stagingDirectory: workDir,
                appBundleURL: appURL,
                trustLevel: trustLevel
            )
        } catch {
            try? fm.removeItem(at: workDir)
            throw error
        }
    }

    public func bindingIdentityStream() async -> AsyncStream<String?> {
        let updates = try? await pairing.bindingUpdates()
        return AsyncStream<String?>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            guard let updates else {
                continuation.finish()
                return
            }
            let forwarder = Task {
                for await binding in updates {
                    if let binding {
                        continuation.yield("\(binding.url.absoluteString)|\(binding.identity.deviceId)")
                    } else {
                        continuation.yield(nil)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                forwarder.cancel()
            }
        }
    }

    public func cleanupStaleStagingDirectories() {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: stagingRoot, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries where entry.lastPathComponent.hasPrefix("stage-") {
            try? fm.removeItem(at: entry)
        }
    }

    private func cleanupStaleTemporaryUpdateDownloads(olderThan age: TimeInterval = 600) {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        guard let entries = try? fm.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let cutoff = Date().addingTimeInterval(-age)
        for entry in entries {
            let name = entry.lastPathComponent
            guard name.hasPrefix("xiaoya-update-") && name.hasSuffix(".zip") else { continue }
            let mtime = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if mtime < cutoff {
                try? fm.removeItem(at: entry)
            }
        }
    }

    private func ensureDiskSpace(requiredBytes: Int64) throws {
        cleanupStaleStagingDirectories()
        cleanupStaleTemporaryUpdateDownloads()

        guard var available = availableDiskSpaceProvider(stagingRoot) else {
            return
        }
        if available >= requiredBytes {
            return
        }

        LauncherUpdateInstaller.appendLog("low disk space before update: available=\(available) required=\(requiredBytes), reclaiming caches")
        let fm = FileManager.default
        for target in reclaimableDirectories {
            guard fm.fileExists(atPath: target.path) else { continue }
            reclaimStorage(at: target, fileManager: fm)
            if let refreshed = availableDiskSpaceProvider(stagingRoot) {
                available = refreshed
                if available >= requiredBytes {
                    LauncherUpdateInstaller.appendLog("disk space recovered after reclaiming \(target.lastPathComponent): available=\(available)")
                    return
                }
            }
        }

        if let finalAvailable = availableDiskSpaceProvider(stagingRoot) {
            available = finalAvailable
        }
        if available < requiredBytes {
            LauncherUpdateInstaller.appendLog("insufficient disk space after reclaim: available=\(available) required=\(requiredBytes)")
            throw LauncherUpdateError.insufficientDiskSpace(
                requiredBytes: requiredBytes,
                availableBytes: max(0, available)
            )
        }
    }

    private func reclaimStorage(at url: URL, fileManager fm: FileManager) {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if !isDir.boolValue || url.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
            try? fm.removeItem(at: url)
            return
        }
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
            return
        }
        for child in children {
            try? fm.removeItem(at: child)
        }
    }

    internal static func defaultAvailableDiskSpace(at url: URL) -> Int64? {
        let fm = FileManager.default
        var probe = url
        while !fm.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            probe = parent
        }
        guard let values = try? probe.resourceValues(forKeys: [
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]) else {
            return nil
        }
        if let immediate = values.volumeAvailableCapacity {
            return Int64(immediate)
        }
        if let important = values.volumeAvailableCapacityForImportantUsage {
            return important
        }
        return nil
    }

    private func validateManifestFields(
        _ manifest: LauncherReleaseManifest,
        currentOSVersion: OperatingSystemVersion
    ) throws {
        guard !manifest.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LauncherUpdateError.invalidManifest("版本号为空。")
        }
        guard manifest.build > 0 else {
            throw LauncherUpdateError.invalidManifest("构建号无效。")
        }
        guard manifest.byteSize > 0, manifest.byteSize <= Self.maxPackageBytes else {
            throw LauncherUpdateError.invalidManifest("更新包大小超出允许范围。")
        }
        let hex = manifest.sha256.lowercased()
        guard hex.count == 64, hex.allSatisfy({ $0.isHexDigit }) else {
            throw LauncherUpdateError.invalidManifest("SHA-256 格式无效。")
        }
        _ = try sanitizeRelativeDevicePath(manifest.downloadPath)
        guard LauncherVersionComparator.meetsMinimumOS(manifest.minimumMacOS, current: currentOSVersion) else {
            throw LauncherUpdateError.unsupportedMacOS(required: manifest.minimumMacOS ?? "15.0")
        }
    }

    private func sanitizeRelativeDevicePath(_ rawPath: String) throws -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("://"),
              !trimmed.hasPrefix("/"),
              !trimmed.contains(".."),
              !trimmed.contains("\\") else {
            throw LauncherUpdateError.invalidManifest("downloadPath 非法。")
        }
        return trimmed
    }

    private func computeSizeAndSHA256(of fileURL: URL) throws -> (Int64, String) {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        var total: Int64 = 0
        while true {
            let chunk = try handle.read(upToCount: 256 * 1024) ?? Data()
            if chunk.isEmpty { break }
            total += Int64(chunk.count)
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (total, digest)
    }

    private func locateSingleAppBundle(in root: URL) throws -> URL {
        let fm = FileManager.default
        let topEntries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var found: [URL] = []
        for entry in topEntries {
            if entry.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                found.append(entry)
            } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let nested = (try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                found.append(contentsOf: nested.filter { $0.pathExtension.caseInsensitiveCompare("app") == .orderedSame })
            }
        }
        guard found.count == 1, let appURL = found.first else {
            throw LauncherUpdateError.invalidBundle("压缩包内必须且只能包含一个 XiaoyaLauncher.app。")
        }
        return appURL
    }

    private func validateExtractedAppBundle(
        at appURL: URL,
        expectedBundleIdentifier: String,
        expectedVersion: String,
        expectedBuild: Int
    ) throws {
        guard let bundle = Bundle(url: appURL),
              bundle.bundleIdentifier == expectedBundleIdentifier else {
            throw LauncherUpdateError.invalidBundle("应用 Bundle Identifier 不匹配。")
        }
        guard let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw LauncherUpdateError.invalidBundle("缺少可执行文件。")
        }
        let bundleVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let bundleBuild = Int(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        guard bundleVersion == expectedVersion, bundleBuild == expectedBuild else {
            throw LauncherUpdateError.invalidBundle("包内版本 (\(bundleVersion) / \(bundleBuild)) 与清单 (\(expectedVersion) / \(expectedBuild)) 不一致。")
        }
    }

    fileprivate static func readPipeConcurrently(_ pipe: Pipe, during process: Process) throws -> Data {
        let box = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        try process.run()
        process.waitUntilExit()
        group.wait()
        return box.data
    }

    private final class DataBox: @unchecked Sendable {
        var data = Data()
    }

    private func runTool(
        _ launchPath: String,
        arguments: [String],
        requiredBytesOnNoSpace: Int64? = nil
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        let errData = try Self.readPipeConcurrently(stderr, during: process)
        guard process.terminationStatus == 0 else {
            let detail = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(process.terminationStatus)"
            if Self.isOutOfDiskSpaceMessage(detail) {
                let required = requiredBytesOnNoSpace ?? Self.extractionSpaceHeadroomBytes
                let available = availableDiskSpaceProvider(stagingRoot) ?? 0
                throw LauncherUpdateError.insufficientDiskSpace(
                    requiredBytes: required,
                    availableBytes: max(0, available)
                )
            }
            throw LauncherUpdateError.extractionFailed(detail)
        }
    }

    public static func currentArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "universal"
        #endif
    }

    private static let secureDataSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoPlatformRedirects(), delegateQueue: nil)
    }()

    private static func responseNeedsNewPairing(_ data: Data) -> Bool {
        guard let envelope = try? JSONDecoder().decode(PlatformPairingClient.ErrorEnvelope.self, from: data) else {
            return false
        }
        return PlatformPairingError.rejected(code: envelope.error.code, message: envelope.error.message).needsNewPairing
    }

    private static func defaultDataLoader(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await secureDataSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LauncherUpdateError.downloadFailed("响应格式异常")
        }
        return (data, http)
    }

    private func downloadWithTransientRetry(
        request: URLRequest,
        requiredBytes: Int64,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, HTTPURLResponse) {
        let maxAttempts = 3
        var lastError: Error?
        for attempt in 1...maxAttempts {
            do {
                return try await fileDownloader(request, onProgress)
            } catch {
                lastError = error
                guard attempt < maxAttempts, Self.isTransientDownloadError(error) else {
                    throw wrapDownloadError(error, requiredBytes: requiredBytes)
                }
                onProgress(0)
                try await Task.sleep(nanoseconds: UInt64(attempt) * 1_000_000_000)
            }
        }
        throw wrapDownloadError(
            lastError ?? LauncherUpdateError.downloadFailed("下载中断"),
            requiredBytes: requiredBytes
        )
    }

    private func wrapDownloadError(_ error: Error, requiredBytes: Int64) -> Error {
        if error is LauncherUpdateError || error is CancellationError {
            return error
        }
        if Self.isOutOfDiskSpaceError(error) {
            let available = availableDiskSpaceProvider(stagingRoot) ?? 0
            return LauncherUpdateError.insufficientDiskSpace(
                requiredBytes: requiredBytes,
                availableBytes: max(0, available)
            )
        }
        return LauncherUpdateError.downloadFailed(error.localizedDescription)
    }

    internal static func isOutOfDiskSpaceMessage(_ detail: String) -> Bool {
        detail.localizedCaseInsensitiveContains("no space left on device")
            || detail.localizedCaseInsensitiveContains("enospc")
    }

    internal static func isOutOfDiskSpaceError(_ error: Error) -> Bool {
        if let posix = error as? POSIXError, posix.code == .ENOSPC {
            return true
        }
        if let cocoa = error as? CocoaError, cocoa.code == .fileWriteOutOfSpace {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC) {
            return true
        }
        if nsError.domain == NSCocoaErrorDomain && nsError.code == CocoaError.fileWriteOutOfSpace.rawValue {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            return isOutOfDiskSpaceError(underlying)
        }
        return isOutOfDiskSpaceMessage(nsError.localizedDescription)
    }

    internal static func isTransientDownloadError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .networkConnectionLost,
                 .timedOut,
                 .cannotConnectToHost,
                 .notConnectedToInternet,
                 .cannotFindHost,
                 .dnsLookupFailed,
                 .internationalRoamingOff,
                 .dataNotAllowed:
                return true
            default:
                return false
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            let code = URLError.Code(rawValue: nsError.code)
            return code == .networkConnectionLost
                || code == .timedOut
                || code == .cannotConnectToHost
                || code == .notConnectedToInternet
                || code == .cannotFindHost
                || code == .dnsLookupFailed
        }
        return false
    }

    private static func defaultFileDownloader(
        _ request: URLRequest,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, HTTPURLResponse) {
        final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
            let onProgress: @Sendable (Double) -> Void
            let continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>
            private var settled = false
            private let lock = NSLock()

            init(
                onProgress: @escaping @Sendable (Double) -> Void,
                continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>
            ) {
                self.onProgress = onProgress
                self.continuation = continuation
            }

            private func finish(_ result: Result<(URL, HTTPURLResponse), Error>) {
                let shouldResume = lock.withLock { () -> Bool in
                    guard !settled else { return false }
                    settled = true
                    return true
                }
                guard shouldResume else { return }
                continuation.resume(with: result)
            }

            func urlSession(
                _ session: URLSession,
                task: URLSessionTask,
                willPerformHTTPRedirection response: HTTPURLResponse,
                newRequest request: URLRequest,
                completionHandler: @escaping @Sendable (URLRequest?) -> Void
            ) {
                // Never follow HTTP redirects to prevent leaking Bearer device credentials.
                completionHandler(nil)
            }

            func urlSession(
                _ session: URLSession,
                downloadTask: URLSessionDownloadTask,
                didWriteData bytesWritten: Int64,
                totalBytesWritten: Int64,
                totalBytesExpectedToWrite: Int64
            ) {
                guard totalBytesExpectedToWrite > 0 else { return }
                let ratio = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
                onProgress(ratio)
            }

            func urlSession(
                _ session: URLSession,
                downloadTask: URLSessionDownloadTask,
                didFinishDownloadingTo location: URL
            ) {
                guard let http = downloadTask.response as? HTTPURLResponse else {
                    finish(.failure(LauncherUpdateError.downloadFailed("响应格式异常")))
                    return
                }
                let copyURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("xiaoya-update-\(UUID().uuidString).zip")
                do {
                    do {
                        try FileManager.default.moveItem(at: location, to: copyURL)
                    } catch {
                        try FileManager.default.copyItem(at: location, to: copyURL)
                    }
                    onProgress(1.0)
                    finish(.success((copyURL, http)))
                } catch {
                    finish(.failure(error))
                }
            }

            func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
                if let error {
                    finish(.failure(error))
                }
            }
        }

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = DownloadDelegate(onProgress: onProgress, continuation: continuation)
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.urlCache = nil
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 600
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: request)
            task.resume()
            session.finishTasksAndInvalidate()
        }
    }

    private static func defaultCodeSignValidator(_ appURL: URL, requiredTeamIdentifier: String?) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["--verify", "--deep", "--strict", appURL.path]
        let stderr = Pipe()
        process.standardError = stderr
        let errData = try readPipeConcurrently(stderr, during: process)
        guard process.terminationStatus == 0 else {
            let detail = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "codesign failed"
            throw LauncherUpdateError.codeSignatureInvalid(detail)
        }
        if let team = requiredTeamIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !team.isEmpty {
            let infoProc = Process()
            infoProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            infoProc.arguments = ["-dv", appURL.path]
            let infoErr = Pipe()
            infoProc.standardError = infoErr
            let infoData = try readPipeConcurrently(infoErr, during: infoProc)
            let output = String(data: infoData, encoding: .utf8) ?? ""
            guard output.contains("TeamIdentifier=\(team)") else {
                throw LauncherUpdateError.codeSignatureInvalid("TeamIdentifier 与要求 (\(team)) 不匹配。")
            }
        }
    }
}

public enum LauncherUpdateInstaller {
    public static func defaultLogFileURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/XiaoyaLauncher", isDirectory: true)
            .appendingPathComponent("updater.log", isDirectory: false)
    }

    public static func appendLog(_ message: String, logURL: URL = defaultLogFileURL()) {
        let fm = FileManager.default
        let dir = logURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = Data("[\(stamp)] \(message)\n".utf8)
        if fm.fileExists(atPath: logURL.path), let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: logURL, options: .atomic)
        }
    }

    public static func makeSwapScript(
        pid: Int32,
        stagedAppPath: String,
        targetAppPath: String,
        backupAppPath: String,
        stagingDirPath: String,
        launchUID: uid_t = getuid(),
        relaunchArguments: [String] = [],
        logFilePath: String? = nil
    ) -> String {
        func shQuote(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let openArgsSuffix: String
        if relaunchArguments.isEmpty {
            openArgsSuffix = ""
        } else {
            openArgsSuffix = " --args " + relaunchArguments.map(shQuote).joined(separator: " ")
        }
        let resolvedLog = logFilePath ?? defaultLogFileURL().path
        return """
        #!/bin/sh
        set -eu
        LOG=\(shQuote(resolvedLog))
        mkdir -p "$(dirname "$LOG")" 2>/dev/null || true
        if touch "$LOG" 2>/dev/null; then
          exec >>"$LOG" 2>&1
        fi
        echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] swap start pid=\(pid) uid=$(id -u) target=\(targetAppPath)"
        trap 'code=$?; echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] swap exit code=$code"; rm -f "$0"' EXIT
        PID=\(pid)
        LAUNCH_UID=\(launchUID)
        STAGED=\(shQuote(stagedAppPath))
        TARGET=\(shQuote(targetAppPath))
        BACKUP=\(shQuote(backupAppPath))
        STAGE_DIR=\(shQuote(stagingDirPath))
        LEGACY_BACKUP="$(dirname "$TARGET")/XiaoyaLauncher.previous.app"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 150 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        if kill -0 "$PID" 2>/dev/null; then
          echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] warning: old pid $PID still alive after 15s"
        else
          echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] old pid $PID exited after ${i} ticks"
        fi

        if [ ! -d "$STAGED" ]; then
          echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] error: staged app missing at $STAGED"
          exit 2
        fi

        if [ "$TARGET" != "$BACKUP" ] && [ -d "$TARGET" ]; then
          mkdir -p "$(dirname "$BACKUP")"
          chflags -R nouchg "$BACKUP" 2>/dev/null || true
          rm -rf "$BACKUP"
          mv "$TARGET" "$BACKUP"
          echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] backed up target to $BACKUP"
        elif [ -d "$TARGET" ]; then
          chflags -R nouchg "$TARGET" 2>/dev/null || true
          rm -rf "$TARGET"
        fi
        if ! mv "$STAGED" "$TARGET"; then
          echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] error: mv staged->target failed, rolling back"
          if [ "$TARGET" != "$BACKUP" ] && [ ! -e "$TARGET" ] && [ -d "$BACKUP" ]; then
            mv "$BACKUP" "$TARGET"
          fi
          exit 1
        fi
        echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] moved staged app into $TARGET"
        if [ "$LEGACY_BACKUP" != "$TARGET" ] && [ "$LEGACY_BACKUP" != "$BACKUP" ] && [ -d "$LEGACY_BACKUP" ]; then
          rm -rf "$LEGACY_BACKUP" 2>/dev/null || true
        fi
        rm -rf "$STAGE_DIR" 2>/dev/null || true
        if [ "$(id -u)" -eq 0 ] && [ "$LAUNCH_UID" -ne 0 ]; then
          chown -R "$LAUNCH_UID" "$(dirname "$BACKUP")" 2>/dev/null || true
          chown "$LAUNCH_UID" "$LOG" 2>/dev/null || true
          /bin/launchctl asuser "$LAUNCH_UID" /usr/bin/open -n "$TARGET"\(openArgsSuffix)
        else
          /usr/bin/open -n "$TARGET"\(openArgsSuffix)
        fi
        echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] open launched successfully"
        """
    }

    /// Stores the single-machine recovery backup outside `/Applications` so Spotlight & Launchpad
    /// never index a duplicate "小芽学习桌面" app bundle.
    public static func defaultBackupAppURL(
        userDataDirectory: URL = XiaoyaAppEnvironment.userDataDirectory
    ) -> URL {
        userDataDirectory
            .appendingPathComponent("Backups", isDirectory: true)
            .appendingPathComponent("XiaoyaLauncher.previous.app", isDirectory: true)
    }

    public static func installAndRelaunch(
        staged: StagedLauncherUpdate,
        targetBundleURL: URL = Bundle.main.bundleURL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        launchUID: uid_t = getuid(),
        relaunchArguments: [String] = []
    ) throws {
        let resolvedTarget = targetBundleURL.resolvingSymlinksInPath()
        guard resolvedTarget.pathExtension.caseInsensitiveCompare("app") == .orderedSame else {
            throw LauncherUpdateError.installFailed("当前不是从 .app 应用包运行，无法原地替换。")
        }
        let parentDir = resolvedTarget.deletingLastPathComponent()
        let backupURL = defaultBackupAppURL()
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-apply-update-\(UUID().uuidString).sh")
        let script = makeSwapScript(
            pid: currentPID,
            stagedAppPath: staged.appBundleURL.path,
            targetAppPath: resolvedTarget.path,
            backupAppPath: backupURL.path,
            stagingDirPath: staged.stagingDirectory.path,
            launchUID: launchUID,
            relaunchArguments: relaunchArguments
        )
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        let fm = FileManager.default
        let logURL = defaultLogFileURL()
        let isWritable = fm.isWritableFile(atPath: parentDir.path) && fm.isWritableFile(atPath: resolvedTarget.path)
        appendLog("installAndRelaunch start target=\(resolvedTarget.path) staged=\(staged.appBundleURL.path) pid=\(currentPID) writable=\(isWritable)", logURL: logURL)
        if isWritable {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/sh")
            proc.arguments = [scriptURL.path]
            try proc.run()
            appendLog("spawned direct /bin/sh swap script \(scriptURL.path)", logURL: logURL)
        } else {
            // Standard macOS Touch ID / password elevation without opening Terminal.
            let escaped = scriptURL.path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let escapedLog = logURL.path
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            let appleScript = "do shell script \"/bin/sh \\\"\(escaped)\\\" >>\\\"\(escapedLog)\\\" 2>&1 </dev/null &\" with administrator privileges"
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", appleScript]
            let errPipe = Pipe()
            proc.standardError = errPipe
            let errData = try LauncherUpdateClient.readPipeConcurrently(errPipe, during: proc)
            guard proc.terminationStatus == 0 else {
                try? fm.removeItem(at: scriptURL)
                let detail = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "用户取消或授权失败"
                appendLog("osascript failed status=\(proc.terminationStatus) detail=\(detail)", logURL: logURL)
                throw LauncherUpdateError.installFailed(detail)
            }
            appendLog("spawned elevated swap script via osascript \(scriptURL.path)", logURL: logURL)
        }
    }

    public static func installAndRelaunchAsync(
        staged: StagedLauncherUpdate,
        targetBundleURL: URL = Bundle.main.bundleURL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        launchUID: uid_t = getuid(),
        relaunchArguments: [String] = []
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            try installAndRelaunch(
                staged: staged,
                targetBundleURL: targetBundleURL,
                currentPID: currentPID,
                launchUID: launchUID,
                relaunchArguments: relaunchArguments
            )
        }.value
    }
}
