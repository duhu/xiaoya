import AppKit
import OSLog

/// Launches the bundled tool without loading its UI or image-processing code into the desktop.
@MainActor
final class ExamCropTool {
    private let bundleIdentifier = "cn.pang.xiaoya.exam-crop"
    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "exam-crop")
    private var application: NSRunningApplication?
    private var terminationObserver: NSObjectProtocol?
    private var isLaunching = false
    private var isShuttingDown = false

    func open(inKiosk: Bool, onFailure: @escaping (String) -> Void) {
        guard !isLaunching, !isShuttingDown else { return }
        if let application, !application.isTerminated {
            if !application.activate(options: [.activateAllWindows]) {
                onFailure("暂时无法切换到试卷逐题切图，请重试。")
            }
            return
        }
        clearApplication()

        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/XiaoyaExamCrop.app", directoryHint: .isDirectory)
        guard let tool = Bundle(url: url), tool.bundleIdentifier == bundleIdentifier,
              let executable = tool.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            onFailure("此安装包缺少试卷逐题切图组件。")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = false
        configuration.addsToRecentItems = false
        configuration.arguments = ["--xiaoya-host-pid=\(ProcessInfo.processInfo.processIdentifier)"]
        if inKiosk { configuration.arguments.append("--xiaoya-kiosk") }
        isLaunching = true
        Task { [self] in
            defer { isLaunching = false }
            let closedPrevious = await closePreviousInstances(at: url)
            guard !isShuttingDown else { return }
            guard closedPrevious else {
                onFailure("上一个试卷切图窗口还在退出，请稍后重试。")
                return
            }
            do {
                let opened = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                if isShuttingDown {
                    opened.terminate()
                    return
                }
                application = opened
                let workspace = NSWorkspace.shared.notificationCenter
                terminationObserver = workspace.addObserver(
                    forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
                ) { [weak self] notice in
                    let exited = notice.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    guard exited == opened else { return }
                    Task { @MainActor in
                        guard let self, self.application == opened else { return }
                        self.clearApplication()
                        if inKiosk { NSApp.activate() }
                    }
                }
                if opened.isTerminated {
                    clearApplication()
                    if inKiosk { NSApp.activate() }
                    onFailure("试卷逐题切图已退出，可以重新打开。")
                }
            } catch {
                logger.error("Unable to launch exam crop: \(error.localizedDescription, privacy: .public)")
                if !isShuttingDown { onFailure("试卷逐题切图暂时无法打开，请重试。") }
            }
        }
    }

    func stop() {
        isShuttingDown = true
        application?.terminate()
        clearApplication()
    }

    private func closePreviousInstances(at url: URL) async -> Bool {
        let installedURL = url.resolvingSymlinksInPath()
        let previous = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath() == installedURL
        }
        for app in previous { app.terminate() }

        let deadline = ContinuousClock.now + .seconds(3)
        while previous.contains(where: { !$0.isTerminated }) {
            guard !isShuttingDown, ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    private func clearApplication() {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
        application = nil
    }
}
