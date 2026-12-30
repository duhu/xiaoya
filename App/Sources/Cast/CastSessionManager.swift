import AppKit
import Combine
import Foundation

// MARK: - Unified Cast Session Manager (Independent Coordinator)

/// 小芽无线投屏统一协调器：管理多协议接收源、AirPlay 后台常驻广播、局域网二维码、画面旋转/适配、截屏与进程回收。
@MainActor
final class CastSessionManager: ObservableObject {
    static let shared = CastSessionManager()
    static let airPlayAlwaysOnDefaultsKey = "CastAirPlayAlwaysOn"

    @Published var selectedSource: CastSourceKind = .androidLAN
    @Published var sessionState: CastSessionState = .idle
    @Published private(set) var airPlayAlwaysOn: Bool
    @Published private(set) var airPlayState: CastSessionState = .idle
    @Published var airPlayAvailability: CastEngineAvailability
    @Published var scrcpyAvailability: CastEngineAvailability

    // LAN receiver state & QR code
    @Published var lanServerRunning = false
    @Published var lanURLString: String = ""
    @Published var lanQRCodeImage: NSImage? = nil

    // Rendered frame & viewing controls
    @Published var currentFrame: NSImage? = nil
    @Published var rotationDegrees: Double = 0
    @Published var aspectMode: CastAspectMode = .fit
    @Published var statusToast: String? = nil

    private let lanServer = CastLANReceiverServer()
    private let airPlayProvider = AirPlayCastProvider(receiverName: "小芽学习屏")
    private let scrcpyProvider = ScrcpyCastProvider()
    private var isReceiverWindowActive = false
    private var lanAddress = "127.0.0.1"
    private var activeLANSession: UUID?
    private var frameCountWindow = 0
    private var lastFpsSample = Date()
    private var toastTask: Task<Void, Never>?

    // AirPlay background recovery state
    private let maxAirPlayAutoRestarts = 3
    private let airPlayRetryDelays: [TimeInterval] = [2.0, 5.0, 10.0]
    private let airPlayStableRunThreshold: TimeInterval = 30.0
    private var airPlayRestartAttempts = 0
    private var airPlayStartedAt: Date?
    private var airPlayRestartTask: Task<Void, Never>?
    private var airPlayWakeTask: Task<Void, Never>?
    private var workspaceWakeObserver: NSObjectProtocol?

    var airPlayReceiverName: String {
        airPlayProvider.receiverName
    }

    var airPlayVideoController: AirPlayNativeVideoController {
        airPlayProvider.videoController
    }

    var isAnyCastStreaming: Bool {
        sessionState.isStreaming || airPlayState.isStreaming
    }

    var isAirPlayListeningOrActive: Bool {
        airPlayState.isListeningOrActive
    }

    var airPlayStatusSummary: String {
        guard airPlayAvailability.isInstalled else {
            return "未检测到内置 AirPlay 引擎"
        }
        switch airPlayState {
        case let .streaming(stream):
            return "投屏中 · \(stream.deviceName)"
        case .listening:
            return airPlayAlwaysOn
                ? "后台广播中 · \(airPlayReceiverName)"
                : "临时广播中 · \(airPlayReceiverName)"
        case let .connecting(name):
            return "正在连接 \(name)…"
        case let .recovering(attempt, maxAttempts):
            return "正在恢复广播（第 \(attempt)/\(maxAttempts) 次）"
        case let .error(message):
            return message
        case .idle:
            return airPlayAlwaysOn
                ? "已开启 · 等待广播就绪"
                : "未开启 · 仅投屏窗内临时使用"
        }
    }

    private init() {
        self.airPlayAlwaysOn = UserDefaults.standard.bool(forKey: Self.airPlayAlwaysOnDefaultsKey)
        self.airPlayAvailability = airPlayProvider.checkAvailability()
        self.scrcpyAvailability = scrcpyProvider.checkAvailability()
        setupCallbacks()
        refreshLANEndpoint()
    }

    private func setupCallbacks() {
        lanServer.onStateChanged = { [weak self] running, message in
            Task { @MainActor [weak self] in
                guard let self, self.isReceiverWindowActive, self.selectedSource == .androidLAN else { return }
                self.lanServerRunning = running
                if !self.sessionState.isStreaming {
                    self.sessionState = running ? .listening(endpointHint: self.lanURLString) : .error(message)
                }
            }
        }

        lanServer.onFrameReceived = { [weak self] data, deviceName, session in
            guard let image = NSImage(data: data) else { return }
            let pxW = Int(image.representations.first?.pixelsWide ?? Int(image.size.width))
            let pxH = Int(image.representations.first?.pixelsHigh ?? Int(image.size.height))
            Task { @MainActor [weak self] in
                guard let self, self.isReceiverWindowActive, self.selectedSource == .androidLAN else { return }
                guard self.lanServer.isCurrentSession(session) else { return }
                if self.activeLANSession != session {
                    self.activeLANSession = session
                    self.frameCountWindow = 0
                    self.lastFpsSample = Date()
                    self.sessionState = .listening(endpointHint: self.lanURLString)
                }
                self.currentFrame = image
                self.frameCountWindow += 1
                let now = Date()
                let elapsed = now.timeIntervalSince(self.lastFpsSample)
                var measuredFPS: Int? = nil
                if elapsed >= 1.0 {
                    measuredFPS = max(1, Int(round(Double(self.frameCountWindow) / elapsed)))
                    self.frameCountWindow = 0
                    self.lastFpsSample = now
                } else if case let .streaming(prev) = self.sessionState {
                    measuredFPS = prev.fps
                }
                let stream = CastActiveStream(
                    source: .androidLAN,
                    deviceName: deviceName,
                    startedAt: {
                        if case let .streaming(prev) = self.sessionState { return prev.startedAt }
                        return now
                    }(),
                    resolutionText: "\(pxW)×\(pxH)",
                    fps: measuredFPS
                )
                self.sessionState = .streaming(stream)
            }
        }

        lanServer.onClientDisconnected = { [weak self] session in
            Task { @MainActor [weak self] in
                guard let self, self.isReceiverWindowActive, self.selectedSource == .androidLAN else { return }
                guard self.activeLANSession == session else { return }
                self.activeLANSession = nil
                self.currentFrame = nil
                self.sessionState = self.lanServerRunning
                    ? .listening(endpointHint: self.lanURLString)
                    : .idle
                self.showToast("手机已断开投屏")
            }
        }

        airPlayProvider.onStateChanged = { [weak self] state in
            guard let self else { return }
            self.airPlayState = state
            if self.isReceiverWindowActive, self.selectedSource == .airPlay {
                self.sessionState = state
            }
        }

        airPlayProvider.onUnexpectedExit = { [weak self] exitCode in
            self?.handleAirPlayUnexpectedExit(status: exitCode)
        }

        scrcpyProvider.onStateChanged = { [weak self] state in
            guard let self, self.isReceiverWindowActive, self.selectedSource == .adbScrcpy else { return }
            self.sessionState = state
        }
    }

    // MARK: - Background AirPlay Lifecycle

    func startBackgroundServicesIfNeeded() {
        registerWakeObserverIfNeeded()
        refreshAvailability()
        guard airPlayAlwaysOn, airPlayAvailability.isInstalled else { return }
        guard !airPlayProvider.isRunning, airPlayRestartTask == nil else { return }
        airPlayRestartAttempts = 0
        startAirPlayProvider()
    }

    func setAirPlayAlwaysOn(_ enabled: Bool) {
        refreshAvailability()
        if enabled {
            guard airPlayAvailability.isInstalled else {
                airPlayAlwaysOn = false
                UserDefaults.standard.set(false, forKey: Self.airPlayAlwaysOnDefaultsKey)
                airPlayState = .error(airPlayAvailability.summary)
                syncAirPlayStateIfSelected()
                return
            }
            airPlayAlwaysOn = true
            UserDefaults.standard.set(true, forKey: Self.airPlayAlwaysOnDefaultsKey)
            registerWakeObserverIfNeeded()
            cancelAirPlayRecoveryTasks()
            airPlayRestartAttempts = 0
            if !airPlayProvider.isRunning {
                startAirPlayProvider()
            }
            syncAirPlayStateIfSelected()
        } else {
            airPlayAlwaysOn = false
            UserDefaults.standard.set(false, forKey: Self.airPlayAlwaysOnDefaultsKey)
            cancelAirPlayRecoveryTasks()
            airPlayRestartAttempts = 0
            airPlayStartedAt = nil
            airPlayProvider.stopListening()
            syncAirPlayStateIfSelected()
        }
    }

    func restartAirPlayAlwaysOn() {
        refreshAvailability()
        guard airPlayAvailability.isInstalled else {
            airPlayState = .error(airPlayAvailability.summary)
            syncAirPlayStateIfSelected()
            return
        }
        cancelAirPlayRecoveryTasks()
        airPlayRestartAttempts = 0
        airPlayProvider.stopListening()
        startAirPlayProvider()
        syncAirPlayStateIfSelected()
    }

    func disconnectAirPlayStream(showNotification: Bool = true) {
        cancelAirPlayRecoveryTasks()
        airPlayRestartAttempts = 0
        airPlayProvider.stopListening()
        if airPlayAlwaysOn && airPlayAvailability.isInstalled {
            airPlayRestartTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, !Task.isCancelled, self.airPlayAlwaysOn else { return }
                self.airPlayRestartTask = nil
                self.startAirPlayProvider()
            }
        }
        if showNotification {
            showToast("已断开当前 AirPlay 投屏")
        }
    }

    func stopTemporaryAirPlayBroadcast() {
        guard !airPlayAlwaysOn else { return }
        cancelAirPlayRecoveryTasks()
        airPlayRestartAttempts = 0
        airPlayStartedAt = nil
        airPlayProvider.stopListening()
        syncAirPlayStateIfSelected()
        showToast("已停止临时 AirPlay 广播")
    }

    // MARK: - Receiver Window Lifecycle

    func activateReceiverWindow() {
        isReceiverWindowActive = true
        refreshAvailability()
        refreshLANEndpoint()
        if airPlayState.isStreaming && selectedSource != .airPlay {
            selectedSource = .airPlay
        }
        switch selectedSource {
        case .androidLAN:
            startActiveEngine()
        case .airPlay:
            sessionState = airPlayState
            if airPlayAlwaysOn && airPlayAvailability.isInstalled && !airPlayProvider.isRunning && airPlayRestartTask == nil {
                startAirPlayProvider()
            }
        case .adbScrcpy:
            sessionState = .idle
        }
    }

    func deactivateReceiverWindow() {
        isReceiverWindowActive = false
        scrcpyProvider.stopListening()
        lanServer.stop()
        activeLANSession = nil
        lanServerRunning = false
        currentFrame = nil
        rotationDegrees = 0
        if !airPlayAlwaysOn {
            cancelAirPlayRecoveryTasks()
            airPlayStartedAt = nil
            airPlayProvider.stopListening()
        } else if airPlayState.isStreaming {
            // Avoid phantom audio playing in background after user closes cast window
            disconnectAirPlayStream(showNotification: false)
        }
        sessionState = (selectedSource == .airPlay) ? airPlayState : .idle
    }

    func selectSource(_ kind: CastSourceKind) {
        guard isReceiverWindowActive, selectedSource != kind else { return }
        scrcpyProvider.stopListening()
        lanServer.stop()
        activeLANSession = nil
        lanServerRunning = false
        if !airPlayAlwaysOn {
            cancelAirPlayRecoveryTasks()
            airPlayStartedAt = nil
            airPlayProvider.stopListening()
        } else if selectedSource == .airPlay && airPlayState.isStreaming {
            disconnectAirPlayStream(showNotification: false)
        }
        currentFrame = nil
        rotationDegrees = 0
        selectedSource = kind
        refreshAvailability()
        switch kind {
        case .androidLAN:
            sessionState = .idle
            startActiveEngine()
        case .airPlay:
            sessionState = airPlayState
            if airPlayAlwaysOn && airPlayAvailability.isInstalled && !airPlayProvider.isRunning && airPlayRestartTask == nil {
                startAirPlayProvider()
            }
        case .adbScrcpy:
            sessionState = .idle
        }
    }

    func startActiveEngine() {
        guard isReceiverWindowActive else { return }
        refreshAvailability()
        switch selectedSource {
        case .androidLAN:
            refreshLANEndpoint()
            lanServer.start(address: lanAddress)
            if !sessionState.isStreaming {
                sessionState = .listening(endpointHint: lanURLString)
            }
        case .airPlay:
            cancelAirPlayRecoveryTasks()
            airPlayRestartAttempts = 0
            startAirPlayProvider()
        case .adbScrcpy:
            scrcpyProvider.startListening()
        }
    }

    func disconnectCurrentStream() {
        currentFrame = nil
        rotationDegrees = 0
        switch selectedSource {
        case .androidLAN:
            lanServer.disconnect()
            activeLANSession = nil
            sessionState = lanServerRunning ? .listening(endpointHint: lanURLString) : .idle
            showToast("已断开当前投屏")
        case .airPlay:
            disconnectAirPlayStream()
        case .adbScrcpy:
            scrcpyProvider.stopListening()
            showToast("已断开当前投屏")
        }
    }

    func shutdownAll() {
        isReceiverWindowActive = false
        cancelAirPlayRecoveryTasks()
        unregisterWakeObserver()
        airPlayRestartAttempts = 0
        airPlayStartedAt = nil
        stopExternalEngines()
        lanServer.stop()
        activeLANSession = nil
        lanServerRunning = false
        currentFrame = nil
        airPlayState = .idle
        sessionState = .idle
    }

    func refreshAvailability() {
        airPlayAvailability = airPlayProvider.checkAvailability()
        scrcpyAvailability = scrcpyProvider.checkAvailability()
    }

    func refreshLANEndpoint() {
        let ip = CastLANNetworkHelper.primaryLANIPv4()
        if ip != lanAddress {
            lanAddress = ip
            lanServer.stop()
            lanServerRunning = false
        }
        let url = "http://\(ip):\(lanServer.listenPort)/cast"
        if lanURLString != url || lanQRCodeImage == nil {
            lanURLString = url
            lanQRCodeImage = CastLANNetworkHelper.makeQRCodeImage(from: url, size: 220)
        }
    }

    // MARK: - View Controls

    func rotateClockwise() {
        rotationDegrees = (rotationDegrees + 90).truncatingRemainder(dividingBy: 360)
    }

    func toggleAspectMode() {
        aspectMode = (aspectMode == .fit) ? .fill : .fit
        airPlayProvider.videoController.updateAspectMode(aspectMode)
    }

    func captureActiveFrameImage() -> NSImage? {
        if selectedSource == .airPlay && airPlayState.isStreaming {
            return airPlayProvider.videoController.captureSnapshotNSImage(rotationDegrees: rotationDegrees)
        }
        return currentFrame
    }

    func copyCurrentFrameToClipboard() {
        guard let image = captureActiveFrameImage() else {
            showToast("暂无可截取的画面")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        showToast("已截屏并复制到剪贴板")
    }

    func copyTextToClipboard(_ text: String, notice: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast(notice)
    }

    // MARK: - Internal AirPlay Recovery

    private func startAirPlayProvider() {
        airPlayStartedAt = Date()
        airPlayProvider.startListening()
        if !airPlayProvider.isRunning {
            airPlayStartedAt = nil
        }
    }

    private func syncAirPlayStateIfSelected() {
        if isReceiverWindowActive && selectedSource == .airPlay {
            sessionState = airPlayState
        }
    }

    private func handleAirPlayUnexpectedExit(status: Int32) {
        guard airPlayAlwaysOn else { return }
        if let startedAt = airPlayStartedAt,
           Date().timeIntervalSince(startedAt) >= airPlayStableRunThreshold {
            airPlayRestartAttempts = 0
        }
        airPlayStartedAt = nil

        guard airPlayRestartAttempts < maxAirPlayAutoRestarts else {
            let errState: CastSessionState = .error("AirPlay 广播连续异常退出（代码 \(status)），请手动重新开启")
            airPlayState = errState
            syncAirPlayStateIfSelected()
            return
        }

        let delay = airPlayRetryDelays[min(airPlayRestartAttempts, airPlayRetryDelays.count - 1)]
        airPlayRestartAttempts += 1
        let attempt = airPlayRestartAttempts
        airPlayState = .recovering(attempt: attempt, maxAttempts: maxAirPlayAutoRestarts)
        syncAirPlayStateIfSelected()

        airPlayRestartTask?.cancel()
        airPlayRestartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, self.airPlayAlwaysOn else { return }
            self.airPlayRestartTask = nil
            self.refreshAvailability()
            guard self.airPlayAvailability.isInstalled else {
                self.airPlayState = .error(self.airPlayAvailability.summary)
                self.syncAirPlayStateIfSelected()
                return
            }
            self.startAirPlayProvider()
        }
    }

    private func registerWakeObserverIfNeeded() {
        guard workspaceWakeObserver == nil else { return }
        workspaceWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemDidWake()
            }
        }
    }

    private func unregisterWakeObserver() {
        if let observer = workspaceWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceWakeObserver = nil
        }
    }

    private func handleSystemDidWake() {
        guard airPlayAlwaysOn else { return }
        airPlayWakeTask?.cancel()
        airPlayWakeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled, self.airPlayAlwaysOn else { return }
            self.airPlayWakeTask = nil
            self.refreshAvailability()
            guard self.airPlayAvailability.isInstalled else { return }
            if self.airPlayState.isStreaming && self.airPlayProvider.isRunning {
                return
            }
            self.airPlayRestartTask?.cancel()
            self.airPlayRestartTask = nil
            self.airPlayRestartAttempts = 0
            self.airPlayProvider.stopListening()
            self.startAirPlayProvider()
        }
    }

    private func cancelAirPlayRecoveryTasks() {
        airPlayRestartTask?.cancel()
        airPlayRestartTask = nil
        airPlayWakeTask?.cancel()
        airPlayWakeTask = nil
    }

    private func stopExternalEngines() {
        airPlayProvider.stopListening()
        scrcpyProvider.stopListening()
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        statusToast = text
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard let self, !Task.isCancelled else { return }
            self.statusToast = nil
        }
    }
}
