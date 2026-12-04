import Foundation

public enum Capability: String, Sendable, Codable, Hashable, CaseIterable {
    case learningContextRead = "learning.context.read"
    case learningProgressWrite = "learning.progress.write"
    case learningTaskComplete = "learning.task.complete"
    case appStorageRW = "app.storage.rw"
    case appSummaryPublish = "app.summary.publish"
    case growthEmit = "growth.emit"
    case mediaAudioOutput = "media.audio.output"
    case mediaMicCapture = "media.mic.capture"
    case mediaCameraCapture = "media.camera.capture"
    case nativeCameraVision = "native.camera.vision"
    case nativeSpeechInput = "native.speech.input"
}

public struct AppPolicyRule: Sendable, Codable, Equatable {
    public let enabled: Bool
    public let minVersion: String?
    public let allowedCapabilities: Set<Capability>
    public let allowDesktopWidget: Bool
    public let allowedConnectOrigins: [String]

    private enum CodingKeys: String, CodingKey {
        case enabled
        case minVersion
        case allowedCapabilities
        case allowDesktopWidget
        case allowedConnectOrigins
    }

    public init(
        enabled: Bool,
        minVersion: String? = nil,
        allowedCapabilities: Set<Capability> = [],
        allowDesktopWidget: Bool = false,
        allowedConnectOrigins: [String] = []
    ) {
        self.enabled = enabled
        self.minVersion = minVersion
        self.allowedCapabilities = allowedCapabilities
        self.allowDesktopWidget = allowDesktopWidget
        self.allowedConnectOrigins = allowedConnectOrigins
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decode(Bool.self, forKey: .enabled)
        self.minVersion = try container.decodeIfPresent(String.self, forKey: .minVersion)
        self.allowedCapabilities = try container.decode(Set<Capability>.self, forKey: .allowedCapabilities)
        self.allowDesktopWidget = try container.decodeIfPresent(Bool.self, forKey: .allowDesktopWidget) ?? false
        self.allowedConnectOrigins = try container.decodeIfPresent([String].self, forKey: .allowedConnectOrigins) ?? []
    }
}

public struct LauncherPolicy: Sendable, Codable, Equatable {
    public static let minGrantTtlSeconds = 60
    public static let maxGrantTtlSeconds = 1800
    public static let defaultGrantTtlSeconds = 300

    public let schemaVersion: Int
    public let kioskEnabledByDefault: Bool
    public let parentGrantTtlSeconds: Int
    public let apps: [String: AppPolicyRule]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case kioskEnabledByDefault
        case parentGrantTtlSeconds
        case apps
    }

    public init(
        schemaVersion: Int = 1,
        kioskEnabledByDefault: Bool = true,
        parentGrantTtlSeconds: Int = LauncherPolicy.defaultGrantTtlSeconds,
        apps: [String: AppPolicyRule]
    ) {
        self.schemaVersion = schemaVersion
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.parentGrantTtlSeconds = min(
            max(parentGrantTtlSeconds, Self.minGrantTtlSeconds),
            Self.maxGrantTtlSeconds
        )
        self.apps = apps
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let kioskEnabledByDefault = try container.decodeIfPresent(Bool.self, forKey: .kioskEnabledByDefault) ?? true
        let ttl = try container.decodeIfPresent(Int.self, forKey: .parentGrantTtlSeconds) ?? Self.defaultGrantTtlSeconds
        guard (Self.minGrantTtlSeconds...Self.maxGrantTtlSeconds).contains(ttl) else {
            throw DecodingError.dataCorruptedError(
                forKey: .parentGrantTtlSeconds,
                in: container,
                debugDescription: "parentGrantTtlSeconds must be within \(Self.minGrantTtlSeconds)...\(Self.maxGrantTtlSeconds), got \(ttl)"
            )
        }
        let apps = try container.decode([String: AppPolicyRule].self, forKey: .apps)
        self.schemaVersion = schemaVersion
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.parentGrantTtlSeconds = ttl
        self.apps = apps
    }
}

public struct PolicyEngine: Sendable {
    public let policy: LauncherPolicy
    public let hostSupportedCapabilities: Set<Capability>

    public static let defaultHostCapabilities: Set<Capability> = [
        .learningContextRead,
        .learningProgressWrite,
        .learningTaskComplete,
        .appStorageRW,
        .appSummaryPublish,
        .growthEmit,
        .mediaAudioOutput,
        .mediaMicCapture,
        .mediaCameraCapture
    ]

    public static let defaultM0HostCapabilities: Set<Capability> = defaultHostCapabilities

    public init(
        policy: LauncherPolicy,
        hostSupportedCapabilities: Set<Capability> = PolicyEngine.defaultHostCapabilities
    ) {
        self.policy = policy
        self.hostSupportedCapabilities = hostSupportedCapabilities
    }

    public func isAppEnabled(id: String, version: SemVer) -> Bool {
        guard policy.schemaVersion == XiaoyaCoreInfo.policySchemaVersion else {
            return false
        }
        guard let rule = policy.apps[id], rule.enabled else {
            return false
        }
        if let minRaw = rule.minVersion {
            guard let minVer = SemVer(parsing: minRaw) else {
                return false
            }
            return version >= minVer
        }
        return true
    }

    public func effectiveCapabilities(
        forAppId appId: String,
        requested: Set<Capability>
    ) -> Set<Capability> {
        guard let rule = policy.apps[appId], rule.enabled else {
            return []
        }
        return requested
            .intersection(rule.allowedCapabilities)
            .intersection(hostSupportedCapabilities)
    }

    public func isDesktopWidgetAllowed(forAppId appId: String) -> Bool {
        guard let rule = policy.apps[appId], rule.enabled else {
            return false
        }
        return rule.allowDesktopWidget
    }

    public func effectiveConnectOrigins(
        forAppId appId: String,
        requested: [String]
    ) -> [String] {
        guard let rule = policy.apps[appId], rule.enabled else {
            return []
        }
        let policySet = Set(rule.allowedConnectOrigins.compactMap(Self.normalizeConnectOrigin))
        let requestedSet = Set(requested.compactMap(Self.normalizeConnectOrigin))
        return requestedSet.intersection(policySet).sorted()
    }

    /// Strict origin normalizer for controlled app `connect-src` (http/https/ws/wss, no userinfo/path/query/fragment).
    public static func normalizeConnectOrigin(_ raw: String) -> String? {
        guard let comps = URLComponents(string: raw),
              let scheme = comps.scheme?.lowercased(),
              ["http", "https", "ws", "wss"].contains(scheme),
              let host = comps.host?.lowercased(),
              !host.isEmpty,
              comps.user == nil,
              comps.password == nil,
              comps.path.isEmpty,
              comps.query == nil,
              comps.fragment == nil
        else {
            return nil
        }
        let defaultPort: Int = (scheme == "https" || scheme == "wss") ? 443 : 80
        let port = comps.port ?? defaultPort
        if port == defaultPort {
            return "\(scheme)://\(host)"
        }
        return "\(scheme)://\(host):\(port)"
    }
}
