import AppKit
import Combine
import CryptoKit
import OSLog
import XiaoyaAI

/// Launches the bundled tool without loading its UI or image-processing code into the desktop.
@MainActor
final class ExamCropTool: ObservableObject {
    @Published private(set) var isToolRunning: Bool = false
    private let bundleIdentifier = "cn.pang.xiaoya.exam-crop"
    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "exam-crop")
    private var application: NSRunningApplication?
    private var launchedCredentialsFingerprint: String?
    private var terminationObserver: NSObjectProtocol?
    private var isLaunching = false
    private var isShuttingDown = false
    private var closeChannel: Notification.Name?
    private var closeOnLaunch = false

    /// Only the bank follows the desktop accent. Updating it must not restart a running worksheet.
    var bankAccentHex: String? {
        didSet {
            guard oldValue != bankAccentHex, let bankAccentHex, let application, !application.isTerminated else { return }
            sendBankAccent(bankAccentHex, to: application)
        }
    }

    private func sendBankAccent(_ hex: String, to app: NSRunningApplication) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("cn.pang.xiaoya.bank.accent.\(app.processIdentifier)"),
            object: hex, userInfo: nil, deliverImmediately: true
        )
    }

    /// Returns true if XiaoyaExamCrop (小芽作业台) is currently running.
    var isRunning: Bool {
        if let application, !application.isTerminated {
            return true
        }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    func open(
        inKiosk: Bool,
        examExtractCredentials: (url: URL, authorization: String)? = nil,
        aiChatCredentials: XiaoyaAIEndpointConfig? = nil,
        speechCredentials: XiaoyaAISpeechEndpointConfig? = nil,
        initialFile: URL? = nil,
        onFailure: @escaping (String) -> Void
    ) {
        guard !isLaunching, !isShuttingDown else { return }
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/XiaoyaExamCrop.app", directoryHint: .isDirectory)

        let incomingFingerprint = Self.credentialsFingerprint(
            examExtractCredentials: examExtractCredentials,
            aiChatCredentials: aiChatCredentials,
            speechCredentials: speechCredentials
        )
        if let application, !application.isTerminated {
            if launchedCredentialsFingerprint == incomingFingerprint {
                if let initialFile {
                    let openConfig = NSWorkspace.OpenConfiguration()
                    openConfig.activates = true
                    openConfig.addsToRecentItems = false
                    Task { @MainActor [self] in
                        do {
                            _ = try await NSWorkspace.shared.open([initialFile], withApplicationAt: url, configuration: openConfig)
                        } catch {
                            self.logger.error("Unable to forward cast image to exam crop: \(error.localizedDescription, privacy: .public)")
                            onFailure("无法将投屏图片发送到小芽作业台，请重试。")
                        }
                    }
                } else if !application.activate(options: [.activateAllWindows]) {
                    onFailure("暂时无法切换到小芽作业台，请重试。")
                }
                return
            }
            // Family account or device token changed since launch -> restart helper cleanly so stale tokens are never reused.
            requestClose(application)
        }
        if application?.isTerminated == true { clearApplication() }

        guard let tool = Bundle(url: url), tool.bundleIdentifier == bundleIdentifier,
              let executable = tool.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            onFailure("此安装包缺少小芽作业台组件。")
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.promptsUserIfNeeded = false
        configuration.addsToRecentItems = false
        configuration.arguments = ["--xiaoya-host-pid=\(ProcessInfo.processInfo.processIdentifier)"]
        if inKiosk { configuration.arguments.append("--xiaoya-kiosk") }
        var helperEnv: [String: String] = [:]
        let channel = Notification.Name("cn.pang.xiaoya.exam-crop.close.\(UUID().uuidString)")
        helperEnv["XIAOYA_EXAM_CLOSE_CHANNEL"] = channel.rawValue
        helperEnv["XIAOYA_BANK_ACCENT"] = bankAccentHex
        if let creds = examExtractCredentials {
            helperEnv["XIAOYA_EXAM_EXTRACT_URL"] = creds.url.absoluteString
            helperEnv["XIAOYA_EXAM_EXTRACT_AUTH"] = creds.authorization
        }
        if case let .platformManaged(chatURL, auth, modelsURL)? = aiChatCredentials {
            var qbURL: URL?
            if var comps = URLComponents(url: modelsURL ?? chatURL, resolvingAgainstBaseURL: false) {
                comps.path = "/api/v1/device/question-bank"
                comps.query = nil
                comps.fragment = nil
                qbURL = comps.url
            }
            for (k, v) in XiaoyaAIHelperEnvironment.makeEnvironment(
                chatURL: chatURL,
                authorization: auth,
                modelsURL: modelsURL,
                asrURL: speechCredentials?.transcriptionsURL,
                ttsURL: speechCredentials?.ttsURL,
                questionBankBaseURL: qbURL
            ) {
                helperEnv[k] = v
            }
        } else if let speech = speechCredentials {
            helperEnv[XiaoyaAIHelperEnvironment.asrURLKey] = speech.transcriptionsURL.absoluteString
            helperEnv[XiaoyaAIHelperEnvironment.ttsURLKey] = speech.ttsURL.absoluteString
            helperEnv[XiaoyaAIHelperEnvironment.chatAuthKey] = speech.authorization
        }
        if !helperEnv.isEmpty {
            configuration.environment = helperEnv
        }
        isLaunching = true
        Task { [self] in
            defer {
                isLaunching = false
                closeOnLaunch = false
            }
            let closedPrevious = await closePreviousInstances(at: url)
            guard !isShuttingDown else { return }
            guard closedPrevious else {
                onFailure("上一个小芽作业台窗口还在退出，请稍后重试。")
                return
            }
            clearApplication()
            do {
                let opened: NSRunningApplication
                if let initialFile {
                    opened = try await NSWorkspace.shared.open([initialFile], withApplicationAt: url, configuration: configuration)
                } else {
                    opened = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                }
                if isShuttingDown {
                    opened.terminate()
                    return
                }
                application = opened
                closeChannel = channel
                if let bankAccentHex { sendBankAccent(bankAccentHex, to: opened) }
                isToolRunning = !opened.isTerminated
                launchedCredentialsFingerprint = incomingFingerprint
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
                    onFailure("小芽作业台已退出，可以重新打开。")
                } else if closeOnLaunch {
                    opened.terminate()
                }
            } catch {
                logger.error("Unable to launch exam crop: \(error.localizedDescription, privacy: .public)")
                if !isShuttingDown { onFailure("小芽作业台暂时无法打开，请重试。") }
            }
        }
    }

    func openWithCastImage(
        _ image: NSImage,
        inKiosk: Bool,
        examExtractCredentials: (url: URL, authorization: String)? = nil,
        aiChatCredentials: XiaoyaAIEndpointConfig? = nil,
        speechCredentials: XiaoyaAISpeechEndpointConfig? = nil,
        onFailure: @escaping (String) -> Void
    ) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            onFailure("无法编码当前投屏画面，请重试。")
            return
        }
        let handoffDir = Self.handoffDirectory()
        do {
            try FileManager.default.createDirectory(at: handoffDir, withIntermediateDirectories: true)
            Self.pruneStaleHandoffFiles(in: handoffDir, keepNewest: 8, maxAge: 3600)
            let stamp = Int(Date().timeIntervalSince1970 * 1000)
            let fileURL = handoffDir.appending(path: "投屏试卷-\(stamp).png")
            try png.write(to: fileURL, options: .atomic)
            open(
                inKiosk: inKiosk,
                examExtractCredentials: examExtractCredentials,
                aiChatCredentials: aiChatCredentials,
                speechCredentials: speechCredentials,
                initialFile: fileURL,
                onFailure: onFailure
            )
        } catch {
            onFailure("无法暂存投屏图片：\(error.localizedDescription)")
        }
    }

    func closeWindow() {
        if isLaunching { closeOnLaunch = true }
        if let application { requestClose(application) }
    }

    private func requestClose(_ app: NSRunningApplication) {
        // The system quit event can be ignored while a SwiftUI sheet is attached.
        // Let the owning studio dismiss it and keep tracking the process until it exits.
        if let closeChannel, app == application, app.isFinishedLaunching {
            DistributedNotificationCenter.default().postNotificationName(
                closeChannel, object: nil, userInfo: nil, deliverImmediately: true
            )
        } else {
            app.terminate()
        }
    }

    func stop() {
        isShuttingDown = true
        closeWindow()
        Self.pruneStaleHandoffFiles(in: Self.handoffDirectory(), keepNewest: 0, maxAge: 60)
    }

    private static func handoffDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "xiaoya-cast-exam", directoryHint: .isDirectory)
    }

    private static func pruneStaleHandoffFiles(in directory: URL, keepNewest: Int, maxAge: TimeInterval) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let now = Date()
        let sorted = urls
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lDate > rDate
            }
        for (idx, fileURL) in sorted.enumerated() {
            let modDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if idx >= keepNewest || now.timeIntervalSince(modDate) > maxAge {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    private func closePreviousInstances(at url: URL) async -> Bool {
        let installedURL = url.resolvingSymlinksInPath()
        let previous = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter {
            !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath() == installedURL
        }
        for app in previous where app != application { app.terminate() }

        let deadline = ContinuousClock.now + .seconds(3)
        while previous.contains(where: { !$0.isTerminated }) {
            guard !isShuttingDown, ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    private static func credentialsFingerprint(
        examExtractCredentials: (url: URL, authorization: String)?,
        aiChatCredentials: XiaoyaAIEndpointConfig?,
        speechCredentials: XiaoyaAISpeechEndpointConfig?
    ) -> String {
        var material = ""
        if let extract = examExtractCredentials {
            material += "extract|\(extract.url.absoluteString)|\(extract.authorization)|"
        }
        if case let .platformManaged(chatURL, auth, modelsURL)? = aiChatCredentials {
            material += "chat|\(chatURL.absoluteString)|\(auth)|\(modelsURL?.absoluteString ?? "")|"
        }
        if let speech = speechCredentials {
            material += "speech|\(speech.transcriptionsURL.absoluteString)|\(speech.ttsURL.absoluteString)|\(speech.authorization)|"
        }
        if material.isEmpty { return "none" }
        let digest = SHA256.hash(data: Data(material.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func clearApplication() {
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
        application = nil
        closeChannel = nil
        isToolRunning = false
        launchedCredentialsFingerprint = nil
    }
}
