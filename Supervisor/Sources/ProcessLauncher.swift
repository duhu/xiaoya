import AppKit
import Foundation
import XiaoyaCore
import XiaoyaPlatform

enum LauncherStartResult: Sendable {
    case attachedExisting(pid_t)
    case launchedNew(pid_t)
    case failed(String)
}

/// Launches the signed single-instance `XiaoyaLauncher.app` and observes its termination.
final class ProcessLauncher: @unchecked Sendable {
    let appBundleURL: URL
    private let trust: SigningTrustResolution
    private var terminationObserver: NSObjectProtocol?

    init(appBundleURL: URL, trust: SigningTrustResolution) {
        self.appBundleURL = appBundleURL.standardizedFileURL.resolvingSymlinksInPath()
        self.trust = trust
    }

    static func resolveEnclosingAppURL() -> URL {
        #if DEBUG
        if let idx = CommandLine.arguments.firstIndex(of: "--app-path"),
           idx + 1 < CommandLine.arguments.count {
            return URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
        }
        #endif
        if let executable = Bundle.main.executableURL {
            let candidate = executable.standardizedFileURL.resolvingSymlinksInPath()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            if candidate.pathExtension == "app",
               Bundle(url: candidate)?.bundleIdentifier == XiaoyaSupervisorConstants.launcherBundleId {
                return candidate
            }
        }
        return URL(fileURLWithPath: XiaoyaSupervisorConstants.installedAppPath, isDirectory: true)
    }

    func startObservingTermination(onExit: @escaping @Sendable (pid_t) -> Void) {
        guard terminationObserver == nil else { return }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { note in
            guard
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                app.bundleIdentifier == XiaoyaSupervisorConstants.launcherBundleId
            else {
                return
            }
            onExit(app.processIdentifier)
        }
    }

    func stopObservingTermination() {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
    }

    func observeProcessExit(
        pid: pid_t,
        queue: DispatchQueue,
        onExit: @escaping @Sendable (pid_t) -> Void
    ) -> any DispatchSourceProcess {
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { onExit(pid) }
        source.resume()
        return source
    }

    func terminateRunningLauncher(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), verifyRunningApp(app) else {
            return false
        }
        return app.forceTerminate()
    }

    func isRunning(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return matchesInstalledApp(app)
    }

    /// Launches or attaches to a verified instance of the installed app.
    func launch(
        launchToken: String,
        recoveryMode: Bool,
        completion: @escaping @Sendable (LauncherStartResult) -> Void
    ) {
        do {
            _ = try CodeSignVerifier.verifyStaticBundle(
                at: appBundleURL,
                expectedBundleId: XiaoyaSupervisorConstants.launcherBundleId,
                trust: trust
            )
        } catch {
            completion(.failed("Signature validation failed for \(appBundleURL.path): \(error)"))
            return
        }

        let running = NSRunningApplication.runningApplications(withBundleIdentifier: XiaoyaSupervisorConstants.launcherBundleId)
        if let existing = running.first(where: verifyRunningApp) {
            completion(.attachedExisting(existing.processIdentifier))
            return
        }
        let requestTime = Date()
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
                completion(.failed(error.localizedDescription))
            } else if let runningApp, self.verifyRunningApp(runningApp) {
                let pid = runningApp.processIdentifier
                if let launchDate = runningApp.launchDate, launchDate < requestTime {
                    completion(.attachedExisting(pid))
                } else {
                    completion(.launchedNew(pid))
                }
            } else {
                completion(.failed("openApplication did not return a verified instance of the installed app"))
            }
        }
    }

    private func matchesInstalledApp(_ app: NSRunningApplication) -> Bool {
        !app.isTerminated &&
            app.bundleIdentifier == XiaoyaSupervisorConstants.launcherBundleId &&
            app.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path == appBundleURL.path
    }

    private func verifyRunningApp(_ app: NSRunningApplication) -> Bool {
        guard matchesInstalledApp(app) else { return false }
        do {
            try CodeSignVerifier.verifyRunningProcess(
                pid: app.processIdentifier,
                expectedBundleId: XiaoyaSupervisorConstants.launcherBundleId,
                trust: trust
            )
            return !app.isTerminated
        } catch {
            return false
        }
    }
}
