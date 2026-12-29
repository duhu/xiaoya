import Foundation
import XiaoyaCore

/// Native desktop state and preference service backed by `FileDesktopStore` and `PlatformDesktopSync`.
public actor NativeDesktopService {
    private let desktopStore: any DesktopStoreProtocol
    private let platformDesktopSync: PlatformDesktopSync?
    private let nativeDockHandler: @Sendable (NativeDockCommand) async throws -> JSONValue

    public init(
        desktopStore: any DesktopStoreProtocol = InMemoryDesktopStore(),
        platformDesktopSync: PlatformDesktopSync? = nil,
        nativeDockHandler: @escaping @Sendable (NativeDockCommand) async throws -> JSONValue = { _ in
            .object(["available": .bool(false)])
        }
    ) {
        self.desktopStore = desktopStore
        self.platformDesktopSync = platformDesktopSync
        self.nativeDockHandler = nativeDockHandler
    }

    public func launcherStatusPayload() async -> JSONValue {
        let isPlatformPaired = await platformDesktopSync?.hasActiveBinding() ?? false
        let isPlatformConnected = await platformDesktopSync?.isConnectedToPlatform() ?? false
        let effectiveOnline = isPlatformPaired ? isPlatformConnected : true
        return .object([
            "online": .bool(effectiveOnline),
            "platformPaired": .bool(isPlatformPaired),
            "platformConnected": .bool(isPlatformConnected),
            "pendingSyncCount": .number(0),
        ])
    }

    public func desktopPayload() async -> JSONValue {
        let managed = await platformDesktopSync?.presentation()
        let loaded: DesktopLoadResult
        if let layout = managed?.configuration?.layout {
            loaded = DesktopLoadResult(layout: layout)
        } else {
            loaded = await desktopStore.loadDesktop()
        }
        var obj: [String: JSONValue] = [
            "layout": loaded.layout.jsonValue,
            "presets": .array(DesktopCatalog.presets.map(\.jsonValue)),
            "widgetCatalog": .array(DesktopCatalog.availableWidgets.map(\.jsonValue)),
            "recoveredFromCorruption": .bool(loaded.recoveredFromCorruption),
        ]
        if let diagnostic = loaded.recoveryDiagnostic {
            obj["recoveryDiagnostic"] = .string(diagnostic)
        }
        obj.merge(managed?.fields ?? [:]) { current, _ in current }
        return .object(obj)
    }

    public func saveDesktop(layout: DesktopLayout) async throws -> DesktopLayout {
        try await desktopStore.saveDesktop(layout)
    }

    public func saveDesktop(layout: DesktopLayout, dock: DesktopDockConfig?, baseETag: String?) async throws -> JSONValue {
        if let platformDesktopSync, await platformDesktopSync.presentation().managed {
            guard let dock, let baseETag else {
                if await !platformDesktopSync.presentation().canEdit { throw DesktopPreferenceError.editingDisabled }
                throw DesktopPreferenceError.conflict
            }
            return try await platformDesktopSync.savePreferences(layout: layout, dock: dock, baseETag: baseETag)
        }
        let saved = try await saveDesktop(layout: layout)
        return .object(["saved": .bool(true), "layout": saved.jsonValue])
    }

    public func setDesktopEditing(_ editing: Bool, baseETag: String?) async throws {
        try await platformDesktopSync?.setEditing(editing, baseETag: baseETag)
    }

    public func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
        switch command {
        case .add, .remove, .enableWindowTracking:
            guard await allowsDesktopEditing() else { throw DesktopPreferenceError.editingDisabled }
        case .list, .open:
            break
        }
        return try await nativeDockHandler(command)
    }

    public func allowsDesktopEditing() async -> Bool {
        await platformDesktopSync?.presentation().canEdit != false
    }
}
