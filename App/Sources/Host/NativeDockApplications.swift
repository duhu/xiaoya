import AppKit
import ApplicationServices
import Combine
import UniformTypeIdentifiers
import XiaoyaCore

struct NativeDockShortcut: Codable, Identifiable {
    let id: UUID
    let name: String
    let bundleIdentifier: String
    let bookmark: Data

    func applicationURL() -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              let bundle = Bundle(url: url), bundle.bundleIdentifier == bundleIdentifier,
              let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            return nil
        }
        return url
    }
}

@MainActor
final class NativeDockApplications: ObservableObject {
    private static let storageKey = "xiaoya.nativeDockApplications.v1"
    @Published private(set) var shortcuts: [NativeDockShortcut]
    @Published private(set) var activeShortcutID: UUID?

    private let defaults: UserDefaults
    private var icons: [UUID: NSImage] = [:]
    private var iconDataURLs: [UUID: String] = [:]
    private var isOpening = false
    private var trackedApplication: NSRunningApplication?
    private var terminationObservation: NSKeyValueObservation?
    private var windowTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcuts = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([NativeDockShortcut].self, from: $0) } ?? []
    }

    func icon(for shortcut: NativeDockShortcut) -> NSImage {
        if let icon = icons[shortcut.id] { return icon }
        let icon = shortcut.applicationURL().map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .applicationBundle)
        icons[shortcut.id] = icon
        return icon
    }

    func payload(notice: String? = nil) -> JSONValue {
        var payload: [String: JSONValue] = [
            "available": .bool(true),
            "canTrackWindows": .bool(AXIsProcessTrusted()),
            "apps": .array(shortcuts.map { shortcut in
                var item: [String: JSONValue] = ["id": .string(shortcut.id.uuidString), "name": .string(shortcut.name)]
                if let icon = iconDataURL(for: shortcut) { item["iconDataUrl"] = .string(icon) }
                return .object(item)
            }),
        ]
        if let notice { payload["notice"] = .string(notice) }
        return .object(payload)
    }

    func chooseApplications(in window: NSWindow) async -> [URL] {
        guard window.attachedSheet == nil else { return [] }
        let panel = NSOpenPanel()
        panel.title = "添加本机应用"
        panel.prompt = "添加到 Dock"
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        return await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { result in
                continuation.resume(returning: result == .OK ? panel.urls : [])
            }
        }
    }

    func add(_ urls: [URL]) throws -> String? {
        guard !urls.isEmpty else { return nil }
        var updated = shortcuts
        var rejected = 0
        let hostURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
        for chosenURL in urls {
            let url = chosenURL.resolvingSymlinksInPath()
            guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame,
                  url != hostURL, !url.path.hasPrefix(hostURL.path + "/"),
                  let bundle = Bundle(url: url), let bundleIdentifier = bundle.bundleIdentifier,
                  bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
                  bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true,
                  let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path),
                  let bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil,
                                                       relativeTo: nil) else {
                rejected += 1
                continue
            }
            guard !updated.contains(where: { $0.bundleIdentifier == bundleIdentifier }) else { continue }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            updated.append(NativeDockShortcut(id: UUID(), name: name, bundleIdentifier: bundleIdentifier, bookmark: bookmark))
        }
        let added = updated.count - shortcuts.count
        if added == 0 {
            if rejected > 0 { throw NativeDockError.invalidApplication }
            return "所选应用已在 Dock 中"
        }
        try save(updated)
        if !AXIsProcessTrusted() { requestWindowTracking() }
        return rejected == 0 ? "已添加 \(added) 个本机应用" : "已添加 \(added) 个应用，\(rejected) 个无法添加"
    }

    func remove(_ id: UUID) throws {
        try save(shortcuts.filter { $0.id != id })
        icons[id] = nil
        iconDataURLs[id] = nil
    }

    func requestWindowTracking() {
        // The SDK imports kAXTrustedCheckOptionPrompt as mutable C global state.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func open(_ id: UUID, onReturn: @escaping @MainActor () -> Void) async throws {
        guard !isOpening else { throw NativeDockError.launchInProgress }
        guard let shortcut = shortcuts.first(where: { $0.id == id }), let url = shortcut.applicationURL() else {
            throw NativeDockError.missingApplication
        }
        isOpening = true
        defer { isOpening = false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.allowsRunningApplicationSubstitution = false
        let application = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        stopTracking()
        trackedApplication = application
        activeShortcutID = id
        terminationObservation = application.observe(\.isTerminated, options: [.initial, .new]) { [weak self] app, _ in
            guard app.isTerminated else { return }
            Task { @MainActor [weak self] in self?.finishTracking(app, onReturn: onReturn) }
        }
        if AXIsProcessTrusted() { watchWindows(of: application, onReturn: onReturn) }
    }

    func stopTracking() {
        terminationObservation?.invalidate()
        terminationObservation = nil
        windowTask?.cancel()
        windowTask = nil
        trackedApplication = nil
        activeShortcutID = nil
    }

    private func finishTracking(_ application: NSRunningApplication, onReturn: @MainActor () -> Void) {
        guard trackedApplication == application else { return }
        stopTracking()
        onReturn()
    }

    private func watchWindows(of application: NSRunningApplication, onReturn: @escaping @MainActor () -> Void) {
        let pid = application.processIdentifier
        windowTask = Task { [weak self] in
            var sawWindow = false
            var emptySamples = 0
            while !Task.isCancelled {
                let count = await Task.detached(priority: .utility) { Self.windowCount(for: pid) }.value
                guard !Task.isCancelled else { return }
                if let count, count > 0 { sawWindow = true }
                emptySamples = sawWindow && count == 0 ? emptySamples + 1 : 0
                // Require consecutive samples so a replacement window can finish opening.
                if emptySamples == 2 {
                    self?.finishTracking(application, onReturn: onReturn)
                    return
                }
                try? await Task.sleep(for: .milliseconds(350))
            }
        }
    }

    nonisolated private static func windowCount(for pid: pid_t) -> Int? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var count: CFIndex = 0
        let result = AXUIElementGetAttributeValueCount(element, kAXWindowsAttribute as CFString, &count)
        switch result {
        case .success: return count
        case .noValue: return 0
        default: return nil
        }
    }

    private func save(_ updated: [NativeDockShortcut]) throws {
        defaults.set(try JSONEncoder().encode(updated), forKey: Self.storageKey)
        shortcuts = updated
    }

    private func iconDataURL(for shortcut: NativeDockShortcut) -> String? {
        if let dataURL = iconDataURLs[shortcut.id] { return dataURL }
        let icon = icon(for: shortcut)
        let thumbnail = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            icon.draw(in: rect)
            return true
        }
        guard let tiff = thumbnail.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let dataURL = "data:image/png;base64," + png.base64EncodedString()
        iconDataURLs[shortcut.id] = dataURL
        return dataURL
    }
}

private enum NativeDockError: LocalizedError {
    case invalidApplication, missingApplication, launchInProgress

    var errorDescription: String? {
        switch self {
        case .invalidApplication: "请选择可打开的 macOS 应用（.app）。"
        case .missingApplication: "找不到这款应用。请在编辑模式中移除后重新添加。"
        case .launchInProgress: "正在打开应用，请稍等。"
        }
    }
}
