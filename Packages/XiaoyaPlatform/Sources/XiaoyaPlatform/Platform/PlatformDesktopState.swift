import Foundation
import XiaoyaCore

struct ManagedDesktopConfiguration: Codable, Sendable {
    let schemaVersion: Int
    let allowDesktopEditing: Bool
    var layout: DesktopLayout
    let dock: DesktopDockConfig

    enum Rejection: String, Error {
        case unsupportedSchema = "UNSUPPORTED_SCHEMA"
        case invalidLayout = "INVALID_LAYOUT"
        case assetMissing = "ASSET_MISSING"
        case localPolicyDenied = "LOCAL_POLICY_DENIED"
    }

    static func decode(snapshot: PlatformDesktopSnapshot) throws -> Self {
        guard let json = snapshot.configJSON,
              let envelope = try? JSONDecoder().decode([String: JSONValue].self, from: Data(json.utf8)),
              envelope["schemaVersion"]?.intValue == 1 else {
            throw Rejection.unsupportedSchema
        }
        guard var configuration = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)),
              configuration.dock.isValid else {
            throw Rejection.invalidLayout
        }
        guard case .preset = configuration.layout.wallpaper else { throw Rejection.assetMissing }
        configuration.layout = configuration.layout.removingDuplicateLiveApps()
        do {
            try DesktopLayoutValidator.validate(configuration.layout)
        } catch {
            throw Rejection.invalidLayout
        }
        return configuration
    }

    func validateApps(enabled: Set<String>, live: Set<String>) throws {
        for widget in layout.widgets {
            guard let appId = widget.settings["appId"]?.stringValue else { continue }
            if widget.type == "live-app" && !live.contains(appId) {
                throw Rejection.localPolicyDenied
            }
            if (widget.type == "app-summary" || (widget.type == "app-shortcuts" && widget.settings["mode"] == .string("single"))),
               !enabled.contains(appId) {
                throw Rejection.localPolicyDenied
            }
        }
    }
}

struct PlatformDesktopReceipt: Codable, Equatable, Sendable {
    enum Result: String, Codable, Sendable {
        case deferred, applied, failed
    }

    let receiptId: String
    let revision: Int64
    let result: Result
    let configDigest: String?
    let launcherVersion: String
    let reasonCode: String?
    let occurredAt: String

    init(revision: Int64, result: Result, configDigest: String?, launcherVersion: String, reasonCode: String? = nil) {
        receiptId = "rc_" + UUID().uuidString.lowercased()
        self.revision = revision
        self.result = result
        self.configDigest = configDigest
        self.launcherVersion = launcherVersion
        self.reasonCode = reasonCode
        occurredAt = ISO8601DateFormatter().string(from: Date())
    }
}

struct PlatformDesktopEdit: Codable, Sendable {
    struct Content: Codable, Sendable {
        let editId: String
        let layout: DesktopLayout
        let dock: DesktopDockConfig
    }

    enum Status: String, Codable {
        case queued, conflict, blocked, invalid
    }

    let baseETag: String
    let content: Content
    var status: Status
}

struct PlatformDesktopState: Codable, Sendable {
    let deviceId: String
    var effective: PlatformDesktopSnapshot?
    var latestResult: PlatformDesktopReceipt?
    var receipts: [PlatformDesktopReceipt] = []
    var edit: PlatformDesktopEdit?
}

struct PlatformDesktopPresentation: Sendable {
    let configuration: ManagedDesktopConfiguration?
    let managed: Bool
    let canEdit: Bool
    let baseETag: String?
    let localEdit: PlatformDesktopEdit?

    var fields: [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "managed": .bool(managed), "allowDesktopEditing": .bool(canEdit),
            "baseETag": baseETag.map(JSONValue.string) ?? .null,
        ]
        if let configuration {
            fields["dock"] = configuration.dock.jsonValue
        }
        if let edit = localEdit {
            fields["localDraft"] = .object([
                "layout": edit.content.layout.jsonValue, "dock": edit.content.dock.jsonValue,
                "status": .string(edit.status.rawValue),
            ])
        }
        return fields
    }
}
