import Foundation

public enum XiaoyaCoreInfo {
    public static let contractVersion: Int = 1
    public static let policySchemaVersion: Int = 1
    public static let desktopLayoutSchemaVersion: Int = 1
    public static var launcherVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

public protocol ClockProviding: Sendable {
    func now() -> Date
}

public struct SystemClock: ClockProviding {
    public init() {}
    public func now() -> Date { Date() }
}
