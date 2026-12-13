import Foundation

/// Single source of truth for isolating Debug development builds from the installed Release app
/// (`AGENTS.md` §5: `cn.pang.xiaoya.launcher` vs `cn.pang.xiaoya.launcher.debug`).
///
/// In Debug builds:
/// - Uses dedicated Bundle ID (`cn.pang.xiaoya.launcher.debug`) and UserDefaults domain.
/// - Uses isolated user data directory (`~/Library/Application Support/XiaoyaLauncher-Debug/`)
///   and cache directory (`~/Library/Caches/XiaoyaLauncher-Debug/`).
/// - Never reads or modifies system-level `/Library/Application Support/XiaoyaLauncher/` admin policy/PIN.
/// - Disables production OTA auto-update polling and production Supervisor XPC / LoginItem registration.
public enum XiaoyaAppEnvironment {
    public static let releaseBundleIdentifier = "cn.pang.xiaoya.launcher"
    public static let debugBundleIdentifier = "cn.pang.xiaoya.launcher.debug"

    public static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.bundleIdentifier == debugBundleIdentifier
        #endif
    }

    public static var appSupportDirectoryName: String {
        isDebugBuild ? "XiaoyaLauncher-Debug" : "XiaoyaLauncher"
    }

    public static var userDataDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent(appSupportDirectoryName, isDirectory: true)
    }

    static var pairingDirectory: URL { userDataDirectory.appending(path: "FamilyDevice", directoryHint: .isDirectory) }
    static var studyCacheDirectory: URL { userDataDirectory.appending(path: "StudyProgress", directoryHint: .isDirectory) }

    public static var cachesDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(appSupportDirectoryName, isDirectory: true)
    }

    /// System-wide `/Library/Application Support/XiaoyaLauncher/` is reserved for Release builds.
    public static var allowsSystemAdminPolicy: Bool {
        !isDebugBuild
    }

    /// Production OTA auto-update checks and self-replacement are disabled in Debug builds.
    public static var allowsProductionAutoUpdate: Bool {
        !isDebugBuild
    }

    /// Production Supervisor MachService XPC and SMAppService LoginItem registration are disabled in Debug builds.
    public static var allowsSupervisorIntegration: Bool {
        !isDebugBuild
    }

    /// Short visual badge rendered in the desktop top bar when running the isolated Dev build.
    public static var environmentBadgeText: String? {
        isDebugBuild ? "DEV" : nil
    }
}
