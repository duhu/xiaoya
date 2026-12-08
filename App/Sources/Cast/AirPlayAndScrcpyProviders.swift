import AppKit
import Darwin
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

// MARK: - AirPlay Receiver Provider (Phase 2 Native Helper + Legacy UxPlay Fallback)

/// 独立进程封装 `XiaoyaAirPlayHelper`（零 GStreamer，仅协议栈）作为 iPad / iPhone AirPlay 接收引擎，
/// 经由私有本地 Unix Socket 将解密后的 H.264/HEVC 与 AAC-ELD/ALAC/PCM 实时送入宿主原生 VideoToolbox + AudioToolbox 内嵌渲染。
/// 若仅检测到旧版 `uxplay`，则自动兼容降级为 Phase 1 独立播放窗模式。
@MainActor
final class AirPlayCastProvider: CastProviderProtocol {
    let kind: CastSourceKind = .airPlay
    let receiverName: String

    let videoController = AirPlayNativeVideoController()
    private let audioPlayer = AirPlayNativeAudioPlayer()

    private var process: Process?
    private var outputPipe: Pipe?
    private var activeSocketServer: AirPlayUnixSocketServer?
    private var activeMode: EngineMode = .none

    // Live stream telemetry (MainActor)
    private var activeClientName: String = "iPad / iPhone"
    private var activeStreamStartedAt: Date?
    private var activeResolutionText: String = "AirPlay HD"
    private var lastReportedFPS: Int = 60

    private enum EngineMode {
        case none
        case nativeHelper
        case legacyUxPlay
    }

    var isRunning: Bool {
        process?.isRunning == true
    }

    var isUsingNativeHelper: Bool {
        activeMode == .nativeHelper
    }

    var onStateChanged: ((CastSessionState) -> Void)?
    var onUnexpectedExit: ((Int32) -> Void)?

    init(receiverName: String = "小芽学习屏") {
        self.receiverName = receiverName
        setupVideoCallbacks()
    }

    private func setupVideoCallbacks() {
        videoController.onTelemetryUpdate = { [weak self] width, height, fps in
            Task { @MainActor [weak self] in
                guard let self, self.activeMode == .nativeHelper else { return }
                if self.activeStreamStartedAt == nil {
                    self.activeStreamStartedAt = Date()
                }
                if width > 0, height > 0 {
                    self.activeResolutionText = "\(width)×\(height)"
                }
                self.lastReportedFPS = fps
                self.emitNativeStreamingState()
            }
        }
    }

    func checkAvailability() -> CastEngineAvailability {
        let nativeHelperPath = CastExternalBinaryLocator.bundledURL(executableName: "XiaoyaAirPlayHelper").path
        if FileManager.default.isExecutableFile(atPath: nativeHelperPath) {
            return CastEngineAvailability(
                isInstalled: true,
                binaryPath: nativeHelperPath,
                installCommand: nil,
                summary: "原生内嵌 AirPlay 接收引擎已就绪（VideoToolbox 硬解）"
            )
        }
        if let bin = CastExternalBinaryLocator.find(executableName: "uxplay") {
            return CastEngineAvailability(
                isInstalled: true,
                binaryPath: bin,
                installCommand: nil,
                summary: "AirPlay 接收引擎已就绪（兼容模式）"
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

        if binaryPath == CastExternalBinaryLocator.bundledURL(executableName: "XiaoyaAirPlayHelper").path {
            startNativeHelper(binaryPath: binaryPath)
        } else {
            startLegacyUxPlay(binaryPath: binaryPath)
        }
    }

    func stopListening() {
        let proc = process
        process = nil
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        outputPipe = nil
        activeSocketServer?.stop()
        activeSocketServer = nil
        videoController.flush(clearLatestFrame: true)
        audioPlayer.stop()
        resetTelemetry()
        activeMode = .none

        if let proc, proc.isRunning {
            let pid = proc.processIdentifier
            proc.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                if proc.isRunning {
                    Darwin.kill(pid, SIGKILL)
                }
            }
        }
        onStateChanged?(.idle)
    }

    // MARK: - Phase 2 Native Helper Launch & IPC Handling

    private func makeSafeUnixSocketPath() -> String {
        let suffix = "xyap-\(UUID().uuidString.prefix(12)).sock"
        let candidate = NSTemporaryDirectory() + suffix
        if candidate.utf8.count <= 96 {
            return candidate
        }
        return "/tmp/" + suffix
    }

    private func startNativeHelper(binaryPath: String) {
        let socketPath = makeSafeUnixSocketPath()
        let server = AirPlayUnixSocketServer(socketPath: socketPath)
        server.onPacket = { [weak self, weak server] header, payload in
            guard let self, let server, server.isActive else { return }
            self.handleNativePacket(header: header, payload: payload, from: server)
        }
        server.onClosed = { [weak self, weak server] in
            Task { @MainActor [weak self, weak server] in
                guard let self, let server, self.activeSocketServer === server, self.activeMode == .nativeHelper else { return }
                self.videoController.flush(clearLatestFrame: true)
                self.audioPlayer.stop()
            }
        }

        do {
            try server.start()
        } catch {
            onStateChanged?(.error("创建 AirPlay 本地通道失败：\(error.localizedDescription)"))
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        var arguments = [
            "--name", receiverName,
            "--device-id", receiverDeviceID(),
            "--socket", socketPath,
            "--width", "1920",
            "--height", "1080",
            "--fps", "60"
        ]
        if let keyfile = persistentKeyfilePath() {
            arguments += ["--keyfile", keyfile]
        }
        proc.arguments = arguments

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        outputPipe = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            NSLog("[XiaoyaAirPlayHelper] %@", line.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        proc.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                guard let self, self.process === terminated else { return }
                self.outputPipe?.fileHandleForReading.readabilityHandler = nil
                self.outputPipe = nil
                self.process = nil
                self.activeSocketServer?.stop()
                self.activeSocketServer = nil
                self.videoController.flush(clearLatestFrame: true)
                self.audioPlayer.stop()
                self.resetTelemetry()
                self.activeMode = .none

                let status = terminated.terminationStatus
                if status == 0 {
                    self.onStateChanged?(.idle)
                } else {
                    self.onStateChanged?(.error("AirPlay 原生接收引擎已退出（\(status)）"))
                }
                self.onUnexpectedExit?(status)
            }
        }

        do {
            try proc.run()
            process = proc
            activeSocketServer = server
            activeMode = .nativeHelper
            onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            outputPipe = nil
            server.stop()
            activeMode = .none
            onStateChanged?(.error("启动 AirPlay 原生接收引擎失败：\(error.localizedDescription)"))
        }
    }

    private nonisolated func handleNativePacket(header: XiaoyaAirPlayPacketHeader, payload: Data, from server: AirPlayUnixSocketServer) {
        switch header.type {
        case .videoFrame:
            videoController.enqueueAnnexBFrame(payload, codec: header.codec)
        case .audioPacket:
            audioPlayer.enqueueAudioPacket(payload, codec: header.codec)
        case .volume:
            guard payload.count >= 4 else { return }
            let b = [UInt8](payload.prefix(4))
            let bits = UInt32(b[0])
                | (UInt32(b[1]) << 8)
                | (UInt32(b[2]) << 16)
                | (UInt32(b[3]) << 24)
            audioPlayer.setVolumeDb(Float(bitPattern: bits))
        case .videoFlush:
            videoController.flush(clearLatestFrame: false)
        case .videoReset:
            videoController.flush(clearLatestFrame: true)
        case .audioFlush:
            audioPlayer.flush()
        case .eventJSON:
            guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  let event = object["event"] as? String
            else { return }
            let name = object["name"] as? String
            let width = object["width"] as? Double
            let height = object["height"] as? Double
            Task { @MainActor [weak self, weak server] in
                guard let self, let server, self.activeSocketServer === server else { return }
                self.handleNativeEvent(event: event, clientName: name, width: width, height: height)
            }
        }
    }

    private func handleNativeEvent(event: String, clientName: String?, width: Double?, height: Double?) {
        guard activeMode == .nativeHelper else { return }
        switch event {
        case "listening":
            if activeStreamStartedAt == nil {
                onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
            }
        case "client_connected":
            let displayName = (clientName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "iPad / iPhone"
            activeClientName = displayName
            activeStreamStartedAt = activeStreamStartedAt ?? Date()
            emitNativeStreamingState()
        case "video_size":
            if let width, let height, width > 0, height > 0 {
                activeResolutionText = "\(Int(round(width)))×\(Int(round(height)))"
                if activeStreamStartedAt != nil {
                    emitNativeStreamingState()
                }
            }
        case "client_disconnected":
            videoController.flush(clearLatestFrame: true)
            audioPlayer.stop()
            resetTelemetry()
            onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
        default:
            break
        }
    }

    private func emitNativeStreamingState() {
        let stream = CastActiveStream(
            source: .airPlay,
            deviceName: activeClientName,
            startedAt: activeStreamStartedAt ?? Date(),
            resolutionText: activeResolutionText,
            fps: lastReportedFPS
        )
        onStateChanged?(.streaming(stream))
    }

    private func resetTelemetry() {
        activeClientName = "iPad / iPhone"
        activeStreamStartedAt = nil
        activeResolutionText = "AirPlay HD"
        lastReportedFPS = 60
    }

    private func persistentKeyfilePath() -> String? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("airplay-ed25519.pem").path
    }

    // MARK: - Legacy Phase 1 UxPlay Fallback

    private func startLegacyUxPlay(binaryPath: String) {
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
                self.activeMode = .none
                let status = terminated.terminationStatus
                if status == 0 {
                    self.onStateChanged?(.idle)
                } else {
                    self.onStateChanged?(.error("AirPlay 接收引擎已退出（\(status)）"))
                }
                self.onUnexpectedExit?(status)
            }
        }

        do {
            try proc.run()
            process = proc
            activeMode = .legacyUxPlay
            onStateChanged?(.listening(endpointHint: "AirPlay 名称「\(receiverName)」"))
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            outputPipe = nil
            activeMode = .none
            onStateChanged?(.error("启动 AirPlay 接收引擎失败：\(error.localizedDescription)"))
        }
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

// MARK: - Private Unix Domain Socket IPC Server (for XiaoyaAirPlayHelper)

private final class AirPlayUnixSocketServer: @unchecked Sendable {
    let socketPath: String
    private let ioQueue = DispatchQueue(label: "cn.pang.xiaoya.airplay.ipc", qos: .userInteractive)
    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var clientFD: Int32 = -1
    private var isStopped = false

    var onPacket: ((XiaoyaAirPlayPacketHeader, Data) -> Void)?
    var onClosed: (() -> Void)?

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !isStopped
    }

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    func start() throws {
        unlink(socketPath)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = socketPath.utf8CString
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else {
            Darwin.close(fd)
            throw POSIXError(.ENAMETOOLONG)
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { dst in
            pathBytes.withUnsafeBytes { src in
                dst.copyMemory(from: src)
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            let err = POSIXErrorCode(rawValue: errno) ?? .EIO
            Darwin.close(fd)
            throw POSIXError(err)
        }
        chmod(socketPath, 0o600)

        guard Darwin.listen(fd, 1) == 0 else {
            let err = POSIXErrorCode(rawValue: errno) ?? .EIO
            Darwin.close(fd)
            unlink(socketPath)
            throw POSIXError(err)
        }

        lock.lock()
        listenFD = fd
        isStopped = false
        lock.unlock()

        ioQueue.async { [weak self] in
            self?.acceptAndReadLoop(listenFD: fd)
        }
    }

    func stop() {
        lock.lock()
        isStopped = true
        let lfd = listenFD
        let cfd = clientFD
        listenFD = -1
        clientFD = -1
        lock.unlock()

        if cfd >= 0 {
            Darwin.shutdown(cfd, SHUT_RDWR)
            Darwin.close(cfd)
        }
        if lfd >= 0 {
            Darwin.shutdown(lfd, SHUT_RDWR)
            Darwin.close(lfd)
        }
        unlink(socketPath)
    }

    private func acceptAndReadLoop(listenFD: Int32) {
        let accepted = Darwin.accept(listenFD, nil, nil)
        guard accepted >= 0 else {
            onClosed?()
            return
        }

        var rcvBuf: Int32 = 2 * 1024 * 1024
        setsockopt(accepted, SOL_SOCKET, SO_RCVBUF, &rcvBuf, socklen_t(MemoryLayout<Int32>.size))

        lock.lock()
        if isStopped {
            lock.unlock()
            Darwin.close(accepted)
            return
        }
        clientFD = accepted
        lock.unlock()

        var headerBuf = [UInt8](repeating: 0, count: XiaoyaAirPlayPacketHeader.byteSize)
        while true {
            guard readExact(fd: accepted, into: &headerBuf, count: headerBuf.count) else {
                break
            }
            let header = headerBuf.withUnsafeBytes { XiaoyaAirPlayPacketHeader(bytes: $0) }
            guard let header else {
                NSLog("[XiaoyaCast][IPC] Invalid packet header magic, closing stream")
                break
            }

            var payload = Data()
            if header.payloadLength > 0 {
                let len = Int(header.payloadLength)
                payload = Data(count: len)
                let ok = payload.withUnsafeMutableBytes { raw -> Bool in
                    guard let base = raw.baseAddress else { return false }
                    return readExactRaw(fd: accepted, into: base, count: len)
                }
                guard ok else { break }
            }

            onPacket?(header, payload)
        }

        lock.lock()
        if clientFD == accepted {
            clientFD = -1
        }
        lock.unlock()
        Darwin.close(accepted)
        onClosed?()
    }

    private func readExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return false }
            return readExactRaw(fd: fd, into: base, count: count)
        }
    }

    private func readExactRaw(fd: Int32, into base: UnsafeMutableRawPointer, count: Int) -> Bool {
        var total = 0
        while total < count {
            let n = Darwin.read(fd, base.advanced(by: total), count - total)
            if n > 0 {
                total += n
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                return false
            }
        }
        return true
    }

    deinit {
        stop()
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
        let proc = process
        process = nil
        if let proc, proc.isRunning {
            proc.terminate()
        }
        onStateChanged?(.idle)
    }
}
