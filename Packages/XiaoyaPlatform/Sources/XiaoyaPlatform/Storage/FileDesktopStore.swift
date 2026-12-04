import Foundation
import ImageIO
import UniformTypeIdentifiers
import XiaoyaCore

public actor FileDesktopStore: DesktopStoreProtocol {
    public static let maxWallpaperFileBytes = 15 * 1024 * 1024
    public static let maxWallpaperWidth = 7680
    public static let maxWallpaperHeight = 4320
    public static let maxCorruptBackups = 5

    public nonisolated let rootDirectory: URL
    public nonisolated let wallpapersDirectory: URL
    public nonisolated let stagedWallpapersDirectory: URL
    public nonisolated let layoutFileURL: URL

    private let clock: any ClockProviding
    private let diagnosticLock = NSLock()
    private nonisolated(unsafe) var cachedRecoveryDiagnostic: String?
    private var recoveryDiagnosticMessage: String? {
        didSet {
            diagnosticLock.lock()
            cachedRecoveryDiagnostic = recoveryDiagnosticMessage
            diagnosticLock.unlock()
        }
    }

    public nonisolated func latestRecoveryDiagnosticSnapshot() -> String? {
        diagnosticLock.lock()
        defer { diagnosticLock.unlock() }
        return cachedRecoveryDiagnostic
    }

    public init(rootDirectory: URL? = nil, clock: any ClockProviding = SystemClock()) throws {
        let resolvedRoot: URL
        if let rootDirectory {
            resolvedRoot = rootDirectory
        } else {
            let appSupport = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            resolvedRoot = appSupport.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
        }

        let fm = FileManager.default
        let wallpapers = resolvedRoot.appendingPathComponent("wallpapers", isDirectory: true)
        let staged = wallpapers.appendingPathComponent("staged", isDirectory: true)
        try fm.createDirectory(at: resolvedRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: wallpapers, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: staged, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        self.rootDirectory = resolvedRoot
        self.wallpapersDirectory = wallpapers
        self.stagedWallpapersDirectory = staged
        self.layoutFileURL = resolvedRoot.appendingPathComponent("desktop-layout.json")
        self.clock = clock

        // Sweep any orphaned staged wallpaper files left behind by a prior unexpected termination.
        Self.removeDirectoryContents(at: staged)
    }

    public func loadDesktop(enabledAppIds: [String]) async -> DesktopLoadResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: layoutFileURL.path) else {
            return DesktopLoadResult(layout: DesktopCatalog.defaultLayout(enabledAppIds: enabledAppIds))
        }

        let rawData: Data
        do {
            rawData = try Data(contentsOf: layoutFileURL)
            let decoded = try JSONDecoder().decode(DesktopLayout.self, from: rawData).removingDuplicateLiveApps()
            // The launcher reflows older layouts before submitting a new save.
            try DesktopLayoutValidator.validate(decoded, allowLegacyRows: true)
            return normalizeLoadedWallpaper(decoded)
        } catch {
            let backupName = backupCorruptLayout(from: layoutFileURL)
            let notice = "检测到损坏的桌面配置，已恢复默认桌面（诊断备份：\(backupName ?? "无法写入备份")；原因：\(error.localizedDescription)）"
            recoveryDiagnosticMessage = notice
            return DesktopLoadResult(
                layout: DesktopCatalog.defaultLayout(enabledAppIds: enabledAppIds),
                recoveredFromCorruption: true,
                recoveryDiagnostic: notice
            )
        }
    }

    public func saveDesktop(_ layout: DesktopLayout) async throws -> DesktopLayout {
        try DesktopLayoutValidator.validate(layout)

        let fm = FileManager.default
        let normalizedLayout: DesktopLayout
        var referencedFileName: String?

        switch layout.wallpaper {
        case .preset:
            normalizedLayout = layout

        case let .custom(assetId, rawExt, _):
            let ext = rawExt.lowercased()
            let fileName = "\(assetId).\(ext)"
            let stagedURL = stagedWallpapersDirectory.appendingPathComponent(fileName)
            let committedURL = wallpapersDirectory.appendingPathComponent(fileName)

            if fm.fileExists(atPath: stagedURL.path) {
                if fm.fileExists(atPath: committedURL.path) {
                    _ = try fm.replaceItemAt(committedURL, withItemAt: stagedURL)
                } else {
                    try fm.moveItem(at: stagedURL, to: committedURL)
                }
            } else if !fm.fileExists(atPath: committedURL.path) {
                throw DesktopLayoutValidationError.invalidWallpaper("Referenced wallpaper asset '\(assetId)' is missing")
            }

            referencedFileName = fileName
            let url = "\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__wallpapers/\(fileName)"
            normalizedLayout = DesktopLayout(
                schemaVersion: layout.schemaVersion,
                columns: layout.columns,
                rows: layout.rows,
                wallpaper: .custom(assetId: assetId, ext: ext, url: url),
                wallpaperBackdrop: layout.wallpaperBackdrop,
                widgets: layout.widgets
            )
        }

        try writeLayoutAtomically(normalizedLayout)
        garbageCollectWallpapers(keepingFileName: referencedFileName)
        Self.removeDirectoryContents(at: stagedWallpapersDirectory)
        recoveryDiagnosticMessage = nil
        return normalizedLayout
    }

    /// Validates an image selected by the user via `NSOpenPanel` and copies it into `wallpapers/staged/`.
    public func stageWallpaper(from sourceURL: URL) async throws -> PickedWallpaperAsset {
        let fm = FileManager.default
        let resourceValues = try sourceURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard resourceValues.isRegularFile == true else {
            throw DesktopLayoutValidationError.invalidWallpaper("Selected wallpaper is not a regular file")
        }
        let fileSize = resourceValues.fileSize ?? 0
        guard fileSize > 0, fileSize <= Self.maxWallpaperFileBytes else {
            throw DesktopLayoutValidationError.invalidWallpaper("Wallpaper size must be within 15 MB")
        }

        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let uti = CGImageSourceGetType(source) as String?,
              let canonicalExt = Self.canonicalExtension(forUTI: uti) else {
            throw DesktopLayoutValidationError.invalidWallpaper("Only valid JPEG, PNG, or WebP images are supported")
        }

        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width >= 1, height >= 1,
              width <= Self.maxWallpaperWidth, height <= Self.maxWallpaperHeight else {
            throw DesktopLayoutValidationError.invalidWallpaper("Wallpaper dimensions exceed 7680x4320 or cannot be read")
        }

        // Verify the image actually decodes cleanly instead of trusting headers alone.
        let decodeOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOpts as CFDictionary) != nil else {
            throw DesktopLayoutValidationError.invalidWallpaper("Wallpaper image failed decoding verification")
        }

        let assetId = UUID().uuidString.lowercased()
        let fileName = "\(assetId).\(canonicalExt)"
        let destination = stagedWallpapersDirectory.appendingPathComponent(fileName)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: sourceURL, to: destination)

        let url = "\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__wallpapers/staged/\(fileName)"
        return PickedWallpaperAsset(id: assetId, ext: canonicalExt, url: url, width: width, height: height)
    }

    public func discardStagedWallpapers(assetIds: [String]?) async -> Int {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: stagedWallpapersDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        let filter = assetIds.map(Set.init)
        var removed = 0
        for file in entries {
            let stem = file.deletingPathExtension().lastPathComponent
            if let filter, !filter.contains(stem) { continue }
            if (try? fm.removeItem(at: file)) != nil {
                removed += 1
            }
        }
        return removed
    }

    public func lastRecoveryDiagnostic() async -> String? {
        recoveryDiagnosticMessage
    }

    private func normalizeLoadedWallpaper(_ layout: DesktopLayout) -> DesktopLoadResult {
        switch layout.wallpaper {
        case .preset:
            return DesktopLoadResult(layout: layout)
        case let .custom(assetId, rawExt, _):
            let ext = rawExt.lowercased()
            let fileName = "\(assetId).\(ext)"
            let committedURL = wallpapersDirectory.appendingPathComponent(fileName)
            if FileManager.default.isReadableFile(atPath: committedURL.path) {
                let url = "\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__wallpapers/\(fileName)"
                let hydrated = DesktopLayout(
                    schemaVersion: layout.schemaVersion,
                    columns: layout.columns,
                    rows: layout.rows,
                    wallpaper: .custom(assetId: assetId, ext: ext, url: url),
                    wallpaperBackdrop: layout.wallpaperBackdrop,
                    widgets: layout.widgets
                )
                return DesktopLoadResult(layout: hydrated)
            } else {
                let notice = "自定义壁纸文件（\(fileName)）缺失，已自动回退到默认背景，原有组件布局已保留。"
                recoveryDiagnosticMessage = notice
                let fallback = DesktopLayout(
                    schemaVersion: layout.schemaVersion,
                    columns: layout.columns,
                    rows: layout.rows,
                    wallpaper: .preset(id: DesktopCatalog.defaultPresetId),
                    wallpaperBackdrop: layout.wallpaperBackdrop,
                    widgets: layout.widgets
                )
                return DesktopLoadResult(
                    layout: fallback,
                    recoveredFromCorruption: true,
                    recoveryDiagnostic: notice
                )
            }
        }
    }

    private func writeLayoutAtomically(_ layout: DesktopLayout) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(layout)
        let tempURL = rootDirectory.appendingPathComponent(".desktop-layout.\(UUID().uuidString).tmp")
        try data.write(to: tempURL, options: [.atomic])
        if FileManager.default.fileExists(atPath: layoutFileURL.path) {
            _ = try FileManager.default.replaceItemAt(layoutFileURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: layoutFileURL)
        }
    }

    private func backupCorruptLayout(from url: URL) -> String? {
        let fm = FileManager.default
        let stamp = Int64(clock.now().timeIntervalSince1970 * 1000)
        let backupName = "desktop-layout.corrupt.\(stamp).json"
        let backupURL = rootDirectory.appendingPathComponent(backupName)
        do {
            if fm.fileExists(atPath: backupURL.path) {
                try fm.removeItem(at: backupURL)
            }
            try fm.copyItem(at: url, to: backupURL)
            pruneOldCorruptBackups()
            return backupName
        } catch {
            return nil
        }
    }

    private func pruneOldCorruptBackups() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }
        let backups = files
            .filter { $0.lastPathComponent.hasPrefix("desktop-layout.corrupt.") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        if backups.count > Self.maxCorruptBackups {
            for extra in backups.dropFirst(Self.maxCorruptBackups) {
                try? fm.removeItem(at: extra)
            }
        }
    }

    private func garbageCollectWallpapers(keepingFileName: String?) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: wallpapersDirectory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            if entry.lastPathComponent != keepingFileName {
                try? fm.removeItem(at: entry)
            }
        }
    }

    private static func removeDirectoryContents(at directory: URL) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: []
        ) else { return }
        for entry in entries {
            try? fm.removeItem(at: entry)
        }
    }

    private static func canonicalExtension(forUTI uti: String) -> String? {
        if uti == UTType.jpeg.identifier { return "jpg" }
        if uti == UTType.png.identifier { return "png" }
        if uti == UTType.webP.identifier { return "webp" }
        return nil
    }
}
