import Foundation

public enum XiaoyaCoreInfo {
    public static let contractVersion: Int = 1
    public static let manifestSchemaVersion: Int = 1
    public static let policySchemaVersion: Int = 1
    public static let desktopLayoutSchemaVersion: Int = 1
    public static let bridgeProtocolVersion: Int = 2
    public static var launcherVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
    public static let launcherScheme: String = "xiaoya-launcher"
    public static let launcherHost: String = "home"
    public static let appScheme: String = "xiaoya-app"
    public static let bridgeChannelName: String = "xiaoyaBridge"
    public static let maxBridgePayloadBytes: Int = 256 * 1024

    public static func homeEntryURL(path: String = "index.html") -> URL {
        URL(string: "\(launcherScheme)://\(launcherHost)/\(path)")!
    }

    public static func bundledAppEntryURL(appId: String, path: String) -> URL? {
        URL(string: "\(appScheme)://\(appId)/\(path)")
    }
}

public protocol ClockProviding: Sendable {
    func now() -> Date
}

public struct SystemClock: ClockProviding {
    public init() {}
    public func now() -> Date { Date() }
}

public struct SemVer: Sendable, Equatable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    public init?(parsing raw: String) {
        let parts = raw.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard core.count == 3 else { return nil }
        guard
            let maj = Self.parseNonLeadingZeroInt(core[0]),
            let min = Self.parseNonLeadingZeroInt(core[1]),
            let pat = Self.parseNonLeadingZeroInt(core[2])
        else {
            return nil
        }
        if parts.count == 2 {
            let pre = String(parts[1])
            guard !pre.isEmpty, pre.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }) else {
                return nil
            }
            self.prerelease = pre
        } else {
            self.prerelease = nil
        }
        self.major = maj
        self.minor = min
        self.patch = pat
    }

    private static func parseNonLeadingZeroInt(_ slice: Substring) -> Int? {
        guard !slice.isEmpty else { return nil }
        if slice.count > 1 && slice.first == "0" { return nil }
        guard slice.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(slice)
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil): return false
        case (_?, nil): return true
        case (nil, _?): return false
        case let (l?, r?): return l < r
        }
    }
}
