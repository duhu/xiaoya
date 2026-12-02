import Foundation

public enum Capability: String, Sendable, Codable, Hashable, CaseIterable {
    case learningContextRead = "learning.context.read"
    case learningProgressWrite = "learning.progress.write"
    case learningTaskComplete = "learning.task.complete"
    case mediaAudioOutput = "media.audio.output"
    case nativeCameraVision = "native.camera.vision"
    case nativeSpeechInput = "native.speech.input"
}

public struct AppPolicyRule: Sendable, Codable, Equatable {
    public let enabled: Bool
    public let minVersion: String?
    public let allowedCapabilities: Set<Capability>

    public init(
        enabled: Bool,
        minVersion: String? = nil,
        allowedCapabilities: Set<Capability> = []
    ) {
        self.enabled = enabled
        self.minVersion = minVersion
        self.allowedCapabilities = allowedCapabilities
    }
}

public struct LauncherPolicy: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public let kioskEnabledByDefault: Bool
    public let parentGrantTtlSeconds: Int
    public let apps: [String: AppPolicyRule]

    public init(
        schemaVersion: Int = 1,
        kioskEnabledByDefault: Bool = true,
        parentGrantTtlSeconds: Int = 300,
        apps: [String: AppPolicyRule]
    ) {
        self.schemaVersion = schemaVersion
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.parentGrantTtlSeconds = parentGrantTtlSeconds
        self.apps = apps
    }
}

public struct PolicyEngine: Sendable {
    public let policy: LauncherPolicy
    public let hostSupportedCapabilities: Set<Capability>

    public static let defaultM0HostCapabilities: Set<Capability> = [
        .learningContextRead,
        .learningProgressWrite,
        .learningTaskComplete,
        .mediaAudioOutput
    ]

    public init(
        policy: LauncherPolicy,
        hostSupportedCapabilities: Set<Capability> = PolicyEngine.defaultM0HostCapabilities
    ) {
        self.policy = policy
        self.hostSupportedCapabilities = hostSupportedCapabilities
    }

    public func isAppEnabled(id: String, version: SemVer) -> Bool {
        guard policy.schemaVersion == XiaoyaCoreInfo.contractVersion else {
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
}
