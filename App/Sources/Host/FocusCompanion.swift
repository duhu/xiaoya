import AppKit
import AVFoundation
import Combine
import CoreImage
import ImageIO
import XiaoyaPlatform

@MainActor
final class FocusCompanion: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var status = ""
    @Published private(set) var previewSession: AVCaptureSession?

    private var platform: PlatformDesktopSync?
    private var scope: PlatformGrowthScope?
    private var camera: FocusCompanionCamera?
    private var observationTask: Task<Void, Never>?
    private var sleepObservers: Set<AnyCancellable> = []

    init() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in self?.stop() }
                }
                .store(in: &sleepObservers)
        }
    }

    func attach(_ platform: PlatformDesktopSync) {
        stop()
        self.platform = platform
    }

    func updateScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        stop()
        self.scope = scope
    }

    func start() {
        guard !isEnabled else { return }
        guard let platform, let scope else {
            status = "请先登录小芽家庭账号。"
            return
        }
        let camera = FocusCompanionCamera()
        self.camera = camera
        isEnabled = true
        status = "正在检查本地视觉模型…"
        observationTask = Task { [weak self] in
            defer { camera.stop() }
            do {
                try await platform.prepareFocusObservation(for: scope)
                try Task.checkCancellation()
                self?.status = "正在启动相机…"
                try await camera.start()
                try Task.checkCancellation()
                self?.previewSession = camera.session
                self?.status = "正在观察…"

                var missedFrames = 0
                while self != nil && !Task.isCancelled {
                    try await Task.sleep(for: .seconds(5))
                    guard let frame = await camera.takeFrame() else {
                        missedFrames += 1
                        if missedFrames == 3 { throw FocusCompanionCamera.Failure.noFrame }
                        continue
                    }
                    missedFrames = 0
                    try Task.checkCancellation()
                    do {
                        let result = try await platform.observeFocusFrame(frame, for: scope)
                        try Task.checkCancellation()
                        self?.status = Self.hint(for: result)
                    } catch {
                        try Task.checkCancellation()
                        guard Self.isRecoverable(error) else { throw error }
                        self?.status = "暂未收到观察结果，正在重试…"
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.stop()
                if case PlatformPairingError.rejected(let code, let message) = error {
                    self?.status = code == "NOT_FOUND" ? "请更新小芽后台以使用伴学观察。" : message
                } else if let error = error as? FocusCompanionCamera.Failure {
                    self?.status = error.localizedDescription
                } else if !(error is CancellationError) {
                    self?.status = "暂未收到观察结果，请检查后台连接后重试。"
                }
            }
        }
    }

    func stop() {
        observationTask?.cancel()
        observationTask = nil
        previewSession = nil
        camera?.stop()
        camera = nil
        isEnabled = false
        status = ""
    }

    private static func isRecoverable(_ error: any Error) -> Bool {
        if error is URLError || error is DecodingError { return true }
        switch error as? PlatformPairingError {
        case .invalidResponse, .rejected(code: "FOCUS_VISION_UNAVAILABLE", message: _),
             .rejected(code: "DATABASE_UNAVAILABLE", message: _):
            return true
        default:
            return false
        }
    }

    private static func hint(for result: PlatformDesktopSync.FocusObservation) -> String {
        guard result.confidence >= 0.55, result.state != .unclear else { return "暂未看清画面" }
        switch result.state {
        case .focus: return result.observation
        case .distracted: return "可能分心 · \(result.observation)"
        case .interrupted: return "可能需要暂停 · \(result.observation)"
        case .unclear: return "暂未看清画面"
        }
    }
}

/// Like the iPad companion camera, retains only the latest reduced JPEG in memory.
private final class FocusCompanionCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Failure: LocalizedError {
        case denied, unavailable, noFrame

        var errorDescription: String? {
            switch self {
            case .denied: return "请在系统设置中允许小芽使用相机。"
            case .unavailable: return "当前相机无法启动。"
            case .noFrame: return "相机暂未收到画面。"
            }
        }
    }

    private let queue = DispatchQueue(label: "cn.pang.xiaoya.focus-companion.camera")
    let session = AVCaptureSession()
    private let context = CIContext()
    private var latest: Data?
    private var lastFrame = Date.distantPast
    private var stopped = false

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Failure.denied }
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard !self.stopped else { throw CancellationError() }
                    try self.configure()
                    self.session.startRunning()
                    guard self.session.isRunning else { throw Failure.unavailable }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async {
            guard !self.stopped else { return }
            self.stopped = true
            self.session.stopRunning()
            self.latest = nil
        }
    }

    func takeFrame() async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                let frame = self.latest
                self.latest = nil
                continuation.resume(returning: frame)
            }
        }
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { throw Failure.unavailable }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.unavailable }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        session.addInput(input)
        session.addOutput(output)
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !stopped, Date.now.timeIntervalSince(lastFrame) >= 1.5,
              let pixels = sampleBuffer.imageBuffer else { return }
        lastFrame = .now
        let image = CIImage(cvPixelBuffer: pixels)
        let scale = min(1, 640 / max(image.extent.width, image.extent.height))
        let resized = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        latest = context.jpegRepresentation(
            of: resized, colorSpace: CGColorSpaceCreateDeviceRGB(),
            options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.68]
        )
    }
}
