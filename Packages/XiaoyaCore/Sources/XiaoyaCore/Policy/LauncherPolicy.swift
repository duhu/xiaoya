import Foundation

public struct LauncherPolicy: Sendable, Codable, Equatable {
    public static let minGrantTtlSeconds = 60
    public static let maxGrantTtlSeconds = 1800
    public static let defaultGrantTtlSeconds = 300

    public let schemaVersion: Int
    public let kioskEnabledByDefault: Bool
    public let parentGrantTtlSeconds: Int

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case kioskEnabledByDefault
        case parentGrantTtlSeconds
    }

    public init(
        schemaVersion: Int = 1,
        kioskEnabledByDefault: Bool = true,
        parentGrantTtlSeconds: Int = LauncherPolicy.defaultGrantTtlSeconds
    ) {
        self.schemaVersion = schemaVersion
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.parentGrantTtlSeconds = min(
            max(parentGrantTtlSeconds, Self.minGrantTtlSeconds),
            Self.maxGrantTtlSeconds
        )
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
        self.schemaVersion = schemaVersion
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.parentGrantTtlSeconds = ttl
    }
}
