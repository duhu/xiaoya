import Foundation

public enum AppType: String, Sendable, Codable, Equatable {
    case web
    case native
}

public enum AppCategory: String, Sendable, Codable, Equatable {
    case core
    case textbook
    case training
    case creative
    case ai
    case reference
}

public enum OfflineSupport: String, Sendable, Codable, Equatable {
    case bundled
    case cached
    case onlineOnly
}

public enum AppEntry: Sendable, Codable, Equatable {
    case bundled(path: String)
    case https(url: URL, allowedOrigins: [String], allowPathPrefixes: [String]?)
    case native(bundleId: String, teamId: String, installPath: String)

    private enum CodingKeys: String, CodingKey {
        case kind, path, url, allowedOrigins, allowPathPrefixes, bundleId, teamId, installPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "bundled":
            let path = try container.decode(String.self, forKey: .path)
            self = .bundled(path: path)
        case "https":
            let url = try container.decode(URL.self, forKey: .url)
            let origins = try container.decode([String].self, forKey: .allowedOrigins)
            let prefixes = try container.decodeIfPresent([String].self, forKey: .allowPathPrefixes)
            self = .https(url: url, allowedOrigins: origins, allowPathPrefixes: prefixes)
        case "native":
            let bundleId = try container.decode(String.self, forKey: .bundleId)
            let teamId = try container.decode(String.self, forKey: .teamId)
            let installPath = try container.decode(String.self, forKey: .installPath)
            self = .native(bundleId: bundleId, teamId: teamId, installPath: installPath)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unsupported entry kind: \(kind)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .bundled(path):
            try container.encode("bundled", forKey: .kind)
            try container.encode(path, forKey: .path)
        case let .https(url, origins, prefixes):
            try container.encode("https", forKey: .kind)
            try container.encode(url, forKey: .url)
            try container.encode(origins, forKey: .allowedOrigins)
            try container.encodeIfPresent(prefixes, forKey: .allowPathPrefixes)
        case let .native(bundleId, teamId, installPath):
            try container.encode("native", forKey: .kind)
            try container.encode(bundleId, forKey: .bundleId)
            try container.encode(teamId, forKey: .teamId)
            try container.encode(installPath, forKey: .installPath)
        }
    }
}

public struct LearningAppManifest: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public let id: String
    public let name: String
    public let version: String
    public let type: AppType
    public let category: AppCategory
    public let icon: String
    public let entry: AppEntry
    public let capabilities: Set<Capability>
    public let offline: OfflineSupport

    public init(
        schemaVersion: Int = 1,
        id: String,
        name: String,
        version: String,
        type: AppType,
        category: AppCategory,
        icon: String,
        entry: AppEntry,
        capabilities: Set<Capability>,
        offline: OfflineSupport
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.version = version
        self.type = type
        self.category = category
        self.icon = icon
        self.entry = entry
        self.capabilities = capabilities
        self.offline = offline
    }
}

public struct RegisteredApp: Sendable, Equatable {
    public let manifest: LearningAppManifest
    public let parsedVersion: SemVer
    public let containerKind: ContainerKind
    public let entryURL: URL
    public let iconRelativePath: String
    public let allowedOrigins: Set<NormalizedOrigin>
    public let allowPathPrefixes: [String]?
    public let effectiveCapabilities: Set<Capability>
}

public struct RegistrationDiagnostic: Sendable, Equatable {
    public let appId: String?
    public let code: String
    public let message: String
}

public struct AppRegistry: Sendable {
    public private(set) var appsById: [String: RegisteredApp] = [:]
    public private(set) var diagnostics: [RegistrationDiagnostic] = []

    private static let allowedIconExtensions: Set<String> = ["png", "svg", "webp"]
    private static let allowedEntryExtensions: Set<String> = ["html", "htm"]

    public init() {}

    public var enabledApps: [RegisteredApp] {
        appsById.values.sorted { $0.manifest.id < $1.manifest.id }
    }

    public func app(id: String) -> RegisteredApp? {
        appsById[id]
    }

    public mutating func recordDiagnostic(appId: String?, code: String, message: String) {
        diagnostics.append(.init(appId: appId, code: code, message: message))
    }

    @discardableResult
    public mutating func register(
        manifest: LearningAppManifest,
        policyEngine: PolicyEngine,
        assetRoot: URL? = nil,
        allowNativeApps: Bool = false
    ) -> Bool {
        guard manifest.schemaVersion == XiaoyaCoreInfo.manifestSchemaVersion else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "UNSUPPORTED_SCHEMA",
                message: "Unsupported schemaVersion \(manifest.schemaVersion)"
            ))
            return false
        }

        guard Self.isValidAppId(manifest.id) else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "INVALID_APP_ID",
                message: "Invalid app id '\(manifest.id)'"
            ))
            return false
        }

        guard appsById[manifest.id] == nil else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "DUPLICATE_APP_ID",
                message: "Duplicate app id '\(manifest.id)'"
            ))
            return false
        }

        guard !manifest.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              manifest.name.count <= 40 else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "INVALID_APP_NAME",
                message: "App name must be 1...40 non-empty characters"
            ))
            return false
        }

        guard let parsedVersion = SemVer(parsing: manifest.version) else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "INVALID_VERSION",
                message: "Invalid SemVer '\(manifest.version)'"
            ))
            return false
        }

        guard policyEngine.isAppEnabled(id: manifest.id, version: parsedVersion) else {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "DISABLED_BY_POLICY",
                message: "App '\(manifest.id)' is not enabled or below policy minVersion"
            ))
            return false
        }

        let cleanIcon: String
        do {
            if let assetRoot {
                let iconURL = try PathSanitizer.resolveStrict(
                    relativePath: manifest.icon,
                    within: assetRoot,
                    allowedExtensions: Self.allowedIconExtensions
                )
                guard Self.isReadableAsset(iconURL) else {
                    recordDiagnostic(appId: manifest.id, code: "ICON_UNAVAILABLE", message: "Icon is missing or unreadable")
                    return false
                }
            }
            cleanIcon = try PathSanitizer.validateRelativePath(
                manifest.icon,
                allowedExtensions: Self.allowedIconExtensions
            )
        } catch {
            diagnostics.append(.init(
                appId: manifest.id,
                code: "INVALID_ICON_PATH",
                message: "Icon path rejected: \(error)"
            ))
            return false
        }

        switch (manifest.type, manifest.entry) {
        case (.web, let .bundled(path)):
            let cleanEntry: String
            do {
                if let assetRoot {
                    let entryURL = try PathSanitizer.resolveStrict(
                        relativePath: path,
                        within: assetRoot,
                        allowedExtensions: Self.allowedEntryExtensions
                    )
                    guard Self.isReadableAsset(entryURL) else {
                        recordDiagnostic(appId: manifest.id, code: "ENTRY_UNAVAILABLE", message: "Bundled entry is missing or unreadable")
                        return false
                    }
                }
                cleanEntry = try PathSanitizer.validateRelativePath(
                    path,
                    allowedExtensions: Self.allowedEntryExtensions
                )
            } catch {
                diagnostics.append(.init(
                    appId: manifest.id,
                    code: "INVALID_ENTRY_PATH",
                    message: "Bundled entry path rejected: \(error)"
                ))
                return false
            }

            guard let url = XiaoyaCoreInfo.bundledAppEntryURL(appId: manifest.id, path: cleanEntry) else {
                diagnostics.append(.init(
                    appId: manifest.id,
                    code: "INVALID_ENTRY_URL",
                    message: "Could not build scheme URL for '\(manifest.id)'"
                ))
                return false
            }

            let effective = policyEngine.effectiveCapabilities(
                forAppId: manifest.id,
                requested: manifest.capabilities
            )
            appsById[manifest.id] = RegisteredApp(
                manifest: manifest,
                parsedVersion: parsedVersion,
                containerKind: .controlledApp,
                entryURL: url,
                iconRelativePath: cleanIcon,
                allowedOrigins: [],
                allowPathPrefixes: nil,
                effectiveCapabilities: effective
            )
            return true

        case (.web, let .https(url, rawOrigins, rawPathPrefixes)):
            guard let entryOrigin = NormalizedOrigin(url: url, requireHTTPS: true) else {
                diagnostics.append(.init(
                    appId: manifest.id,
                    code: "INVALID_HTTPS_ENTRY",
                    message: "HTTPS entry URL must use https without userinfo"
                ))
                return false
            }
            var origins: Set<NormalizedOrigin> = []
            for raw in rawOrigins {
                guard let parsed = NormalizedOrigin(originString: raw, requireHTTPS: true) else {
                    diagnostics.append(.init(
                        appId: manifest.id,
                        code: "INVALID_ALLOWED_ORIGIN",
                        message: "Invalid allowed origin '\(raw)'"
                    ))
                    return false
                }
                origins.insert(parsed)
            }
            guard origins.contains(entryOrigin) else {
                diagnostics.append(.init(
                    appId: manifest.id,
                    code: "ENTRY_ORIGIN_NOT_ALLOWED",
                    message: "Entry origin \(entryOrigin) not in allowedOrigins"
                ))
                return false
            }

            if let rawPathPrefixes {
                guard !rawPathPrefixes.isEmpty else {
                    diagnostics.append(.init(
                        appId: manifest.id,
                        code: "INVALID_PATH_PREFIX",
                        message: "allowPathPrefixes must not be empty when specified"
                    ))
                    return false
                }
                for prefix in rawPathPrefixes {
                    guard prefix.hasPrefix("/"), PathSanitizer.normalizedURLPathSegments(prefix) != nil else {
                        diagnostics.append(.init(
                            appId: manifest.id,
                            code: "INVALID_PATH_PREFIX",
                            message: "Invalid path prefix '\(prefix)'"
                        ))
                        return false
                    }
                }
                guard PathSanitizer.urlPath(url.path, matchesAllowedPrefixes: rawPathPrefixes) else {
                    diagnostics.append(.init(
                        appId: manifest.id,
                        code: "ENTRY_PATH_NOT_ALLOWED",
                        message: "Entry URL path '\(url.path)' does not match allowPathPrefixes"
                    ))
                    return false
                }
            }

            // Third-party HTTPS sites never receive JS Bridge capabilities.
            appsById[manifest.id] = RegisteredApp(
                manifest: manifest,
                parsedVersion: parsedVersion,
                containerKind: .thirdPartyWeb,
                entryURL: url,
                iconRelativePath: cleanIcon,
                allowedOrigins: origins,
                allowPathPrefixes: rawPathPrefixes,
                effectiveCapabilities: []
            )
            return true

        case (.native, .native):
            guard allowNativeApps else {
                diagnostics.append(.init(
                    appId: manifest.id,
                    code: "NATIVE_APPS_DISABLED",
                    message: "Native apps are disabled in current phase"
                ))
                return false
            }
            diagnostics.append(.init(
                appId: manifest.id,
                code: "NATIVE_NOT_IMPLEMENTED",
                message: "Native app handoff is deferred to M4"
            ))
            return false

        default:
            diagnostics.append(.init(
                appId: manifest.id,
                code: "ENTRY_TYPE_MISMATCH",
                message: "Manifest type does not match entry kind"
            ))
            return false
        }
    }

    public static func isValidAppId(_ id: String) -> Bool {
        guard (2...63).contains(id.count) else { return false }
        guard let first = id.first, first.isASCII && (first.isLowercase || first.isNumber) else {
            return false
        }
        return id.allSatisfy { ch in
            ch.isASCII && (ch.isLowercase || ch.isNumber || ch == "-")
        }
    }

    private static func isReadableAsset(_ url: URL) -> Bool {
        let attributes = try? url.resourceValues(forKeys: [.isRegularFileKey])
        return attributes?.isRegularFile == true && FileManager.default.isReadableFile(atPath: url.path)
    }
}
