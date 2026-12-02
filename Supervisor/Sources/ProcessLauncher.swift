import AppKit
import Foundation
import XiaoyaCore
import XiaoyaPlatform

/// Launches the signed single-instance `XiaoyaLauncher.app` and observes its termination.
final class ProcessLauncher: @unchecked Sendable {
    let appBundleURL: URL
    let requiredTeamId: String?
    private var onLauncherExited: (@Sendable () -> Void)?
    private var terminationObserver: NSObjectProtocol?

    init(
        appBundleURL: URL,
        requiredTeamId: String? = nil
    ) {
        self.appBundleURL = appBundleURL
        self.requiredTeamId = requiredTeamId
    }

    func setOnLauncherExited(_ handler: @escaping @Sendable () -> Void) {
        self.onLauncherExited = handler
    }

    static func resolveEnclosingAppURL() -> URL {
        if let idx = CommandLine.arguments.firstIndex(of: "--app-path"),
           idx + 1 < CommandLine.arguments.count {
            return URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
        }
        // When embedded inside XiaoyaLauncher.app/Contents/MacOS/XiaoyaSupervisor,
        // climb up 3 levels to reach XiaoyaLauncher.app.
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.resolvingSymlinksInPath()
        let candidate = execURL
            .deletingLastPathComponent() // MacOS
            .deletingLastPathComponent() // Contents
            .deletingLastPathComponent() // XiaoyaLauncher.app
        if candidate.pathExtension == "app" && FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        return URL(fileURLWithPath: XiaoyaSupervisorConstants.installedAppPath, isDirectory: true)
    }

    func startObservingTermination() {
        guard terminationObserver == nil else { return }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard
                let self,
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                app.bundleIdentifier == XiaoyaSupervisorConstants.launcherBundleId
            else {
                return
            }
            self.onLauncherExited?()
        }
    }

    func stopObservingTermination() {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
    }

    func isLauncherRunning() -> Bool {
        let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: XiaoyaSupervisorConstants.launcherBundleId
        )
        return running.contains { !$0.isTerminated }
    }

    /// Validates static code signature and opens a single instance of `XiaoyaLauncher.app`.
    func launch(launchToken: String, recoveryMode: Bool, completion: @escaping @Sendable (Bool, String?) -> Void) {
        if isLauncherRunning() {
            completion(true, nil)
            return
        }

        do {
            _ = try CodeSignVerifier.verifyStaticBundle(
                at: appBundleURL,
                expectedBundleId: XiaoyaSupervisorConstants.launcherBundleId,
                requiredTeamId: requiredTeamId,
                requireStrictValidation: requiredTeamId != nil
            )
        } catch {
            completion(false, "Signature validation failed for \(appBundleURL.path): \(error)")
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        var args = ["--kiosk", "--supervised"]
        if recoveryMode {
            args.append("--recovery")
        }
        config.arguments = args
        config.environment = [
            XiaoyaSupervisorConstants.launchTokenEnvKey: launchToken
        ]

        NSWorkspace.shared.openApplication(at: appBundleURL, configuration: config) { runningApp, error in
            if let error {
                completion(false, error.localizedDescription)
            } else if runningApp != nil {
                completion(true, nil)
            } else {
                completion(false, "openApplication returned nil without error")
            }
        }
    }
}
