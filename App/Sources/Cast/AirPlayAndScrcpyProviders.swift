import Foundation

// MARK: - Binary Locator Utility

enum CastExternalBinaryLocator {
    static func bundledURL(executableName: String) -> URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(executableName)")
    }

    /// 按 随包 Helpers → Apple Silicon Homebrew → Intel Homebrew → 系统 PATH 顺序查找外部引擎。
    static func find(executableName: String) -> String? {
        let candidates = [
            bundledURL(executableName: executableName).path,
            "/opt/homebrew/bin/\(executableName)",
            "/usr/local/bin/\(executableName)",
            "/usr/bin/\(executableName)"
        ]

        let fm = FileManager.default
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }
}

// MARK: - AirPlay Receiver Provider (UxPlay Child Process)

/// 独立进程封装 `uxplay` 作为 iPad / iPhone AirPlay 屏幕镜像接收引擎。
/// 进程隔离保证解码器异常退出不影响小芽主桌面，宿主退出时自动回收子进程。
@MainActor
final class AirPlayCastProvider: CastProviderProtocol {
    let kind: CastSourceKind = .airPlay
    let receiverName: String

    private var process: Process?
    private var outputPipe: Pipe?

    var onStateChanged: ((CastSessionState) -> Void)?

    init(receiverName: String = "小芽学习屏") {
        self.receiverName = receiverName
    }

    func checkAvailability() -> CastEngineAvailability {
        if let bin = CastExternalBinaryLocator.find(executableName: "uxplay") {
            return CastEngineAvailability(
                isInstalled: true,
                binaryPath: bin,
                installCommand: nil,
                summary: "AirPlay 接收引擎已就绪"
            )
        }
        return CastEngineAvailability(
            isInstalled: false,
            binaryPath: nil,
            installCommand: nil,
            summary: "请使用内置 AirPlay 接收引擎的小芽安装包"
        )
    }

    func startListening() {
        guard process == nil else { return }
        let availability = checkAvailability()
        guard let binaryPath = availability.binaryPath else {
            onStateChanged?(.error(availability.summary))
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        var arguments = ["-n", receiverName, "-nh", "-nc"]
        if binaryPath == CastExternalBinaryLocator.bundledURL(executableName: "uxplay").path {
            arguments += ["-rc", "/dev/null", "-m", receiverDeviceID()]
            let contents = Bundle.main.bundleURL.appendingPathComponent("Contents")
            var environment = ProcessInfo.processInfo.environment
            environment["GST_PLUGIN_SYSTEM_PATH_1_0"] = contents.appendingPathComponent(
                "Frameworks/AirPlay/plugins"
            ).path
            environment["GST_PLUGIN_PATH_1_0"] = ""
            environment["GST_PLUGIN_SCANNER_1_0"] = contents.appendingPathComponent(
                "Helpers/gst-plugin-scanner"
            ).path
            #if arch(arm64)
            let architecture = "arm64"
            #else
            let architecture = "x86_64"
            #endif
            if let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                environment["GST_REGISTRY_1_0"] = cache.appendingPathComponent(
                    "XiaoyaLauncher/AirPlay/registry-\(architecture).bin"
                ).path
            }
            proc.environment = environment
        }
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        outputPipe = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self, weak proc] handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self, weak proc] in
                guard let self, let proc, self.process === proc else { return }
                self.parseUxPlayOutput(line)
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                guard let self, self.process === terminated else { return }
                self.outputPipe?.fileHandleForReading.readabilityHandler = nil
                self.outputPipe = nil
                self.process = nil
                if terminated.terminationStatus == 0 {
                    self.onStateChanged?(.idle)
                } else {
                    self.onStateChanged?(.error("AirPlay 接收引擎已退出（\(terminated.terminationStatus)）"))
                }
            }
        }

        do {
            try proc.run()
            process = proc
            onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            outputPipe = nil
            onStateChanged?(.error("启动 AirPlay 接收引擎失败：\(error.localizedDescription)"))
        }
    }

    func stopListening() {
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        outputPipe = nil
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        onStateChanged?(.idle)
    }

    private func receiverDeviceID() -> String {
        let defaults = UserDefaults.standard
        let key = "AirPlayReceiverDeviceID"
        if let deviceID = defaults.string(forKey: key) {
            return deviceID
        }
        let bytes = UUID().uuid
        let deviceID = String(
            format: "02:%02X:%02X:%02X:%02X:%02X", bytes.0, bytes.1, bytes.2, bytes.3, bytes.4
        )
        defaults.set(deviceID, forKey: key)
        return deviceID
    }

    private func parseUxPlayOutput(_ text: String) {
        let lower = text.lowercased()
        if lower.contains("raop_rtp_mirror") || lower.contains("begin video") || lower.contains("client connected") {
            let stream = CastActiveStream(
                source: .airPlay,
                deviceName: "iPad / iPhone",
                startedAt: Date(),
                resolutionText: "AirPlay HD",
                fps: 60
            )
            onStateChanged?(.streaming(stream))
        } else if lower.contains("connection closed") || lower.contains("client disconnected") {
            onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
        }
    }
}

// MARK: - Android Scrcpy Full-Screen Mirror Provider

/// 独立进程封装 `scrcpy` + `adb`，支持 Android 手机 60fps 无线整屏镜像与鼠标反控。
@MainActor
final class ScrcpyCastProvider: CastProviderProtocol {
    let kind: CastSourceKind = .adbScrcpy

    private var process: Process?
    var onStateChanged: ((CastSessionState) -> Void)?

    func checkAvailability() -> CastEngineAvailability {
        let scrcpy = CastExternalBinaryLocator.find(executableName: "scrcpy")
        let adb = CastExternalBinaryLocator.find(executableName: "adb")
        if let scrcpy, adb != nil {
            return CastEngineAvailability(
                isInstalled: true,
                binaryPath: scrcpy,
                installCommand: nil,
                summary: "Scrcpy 高刷镜像引擎已就绪"
            )
        }
        return CastEngineAvailability(
            isInstalled: false,
            binaryPath: nil,
            installCommand: "brew install scrcpy android-platform-tools",
            summary: "安装 Scrcpy 后支持 Android 60fps 整屏镜像与大屏鼠标反控"
        )
    }

    func startListening() {
        guard process == nil else { return }
        let availability = checkAvailability()
        guard let scrcpyPath = availability.binaryPath else {
            onStateChanged?(.error("请先安装 Scrcpy：brew install scrcpy android-platform-tools"))
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: scrcpyPath)
        proc.arguments = ["--window-title", "小芽 · Android 投屏", "--stay-awake", "--max-size", "1600"]

        proc.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                guard let self, self.process === terminated else { return }
                self.process = nil
                self.onStateChanged?(.idle)
            }
        }

        do {
            try proc.run()
            process = proc
            let stream = CastActiveStream(
                source: .adbScrcpy,
                deviceName: "Android 手机 (Scrcpy)",
                startedAt: Date(),
                resolutionText: "1080p",
                fps: 60
            )
            onStateChanged?(.streaming(stream))
        } catch {
            onStateChanged?(.error("启动 Scrcpy 失败：\(error.localizedDescription)"))
        }
    }

    func stopListening() {
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        onStateChanged?(.idle)
    }
}
