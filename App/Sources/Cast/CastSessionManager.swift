import AppKit
import Combine
import Foundation

// MARK: - Unified Cast Session Manager (Independent Coordinator)

/// 小芽无线投屏统一协调器：管理多协议接收源、局域网二维码、画面旋转/适配、截屏与进程回收。
@MainActor
final class CastSessionManager: ObservableObject {
    static let shared = CastSessionManager()

    @Published var selectedSource: CastSourceKind = .androidLAN
    @Published var sessionState: CastSessionState = .idle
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
    private var frameCountWindow = 0
    private var lastFpsSample = Date()
    private var toastTask: Task<Void, Never>?

    private init() {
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

        lanServer.onFrameReceived = { [weak self] data, deviceName in
            guard let image = NSImage(data: data) else { return }
            let pxW = Int(image.representations.first?.pixelsWide ?? Int(image.size.width))
            let pxH = Int(image.representations.first?.pixelsHigh ?? Int(image.size.height))
            Task { @MainActor [weak self] in
                guard let self, self.isReceiverWindowActive, self.selectedSource == .androidLAN else { return }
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

        lanServer.onClientDisconnected = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isReceiverWindowActive, self.selectedSource == .androidLAN else { return }
                self.currentFrame = nil
                self.sessionState = self.lanServerRunning
                    ? .listening(endpointHint: self.lanURLString)
                    : .idle
                self.showToast("手机已断开投屏")
            }
        }

        airPlayProvider.onStateChanged = { [weak self] state in
            guard let self, self.isReceiverWindowActive, self.selectedSource == .airPlay else { return }
            self.sessionState = state
        }

        scrcpyProvider.onStateChanged = { [weak self] state in
            guard let self, self.isReceiverWindowActive, self.selectedSource == .adbScrcpy else { return }
            self.sessionState = state
        }
    }

    // MARK: - Lifecycle

    func activateReceiverWindow() {
        isReceiverWindowActive = true
        refreshAvailability()
        refreshLANEndpoint()
        if selectedSource == .androidLAN {
            startActiveEngine()
        } else if selectedSource == .airPlay && airPlayAvailability.isInstalled && !sessionState.isListeningOrActive {
            airPlayProvider.startListening()
        }
    }

    func selectSource(_ kind: CastSourceKind) {
        guard isReceiverWindowActive, selectedSource != kind else { return }
        stopExternalEngines()
        lanServer.stop()
        lanServerRunning = false
        currentFrame = nil
        rotationDegrees = 0
        sessionState = .idle
        selectedSource = kind
        refreshAvailability()
        switch kind {
        case .androidLAN:
            startActiveEngine()
        case .airPlay:
            if airPlayAvailability.isInstalled {
                airPlayProvider.startListening()
            }
        case .adbScrcpy:
            break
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
            airPlayProvider.startListening()
        case .adbScrcpy:
            scrcpyProvider.startListening()
        }
    }

    func disconnectCurrentStream() {
        currentFrame = nil
        rotationDegrees = 0
        switch selectedSource {
        case .androidLAN:
            sessionState = lanServerRunning ? .listening(endpointHint: lanURLString) : .idle
        case .airPlay:
            airPlayProvider.stopListening()
        case .adbScrcpy:
            scrcpyProvider.stopListening()
        }
        showToast("已断开当前投屏")
    }

    func shutdownAll() {
        isReceiverWindowActive = false
        stopExternalEngines()
        lanServer.stop()
        lanServerRunning = false
        currentFrame = nil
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
    }

    func copyCurrentFrameToClipboard() {
        guard let image = currentFrame else { return }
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
