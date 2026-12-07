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

    private let machine: FocusCompanionStateMachine
    private var sleepObservers: Set<AnyCancellable> = []

    init() {
        self.machine = FocusCompanionStateMachine {
            FocusCompanionCamera()
        }
        self.machine.onChange = { [weak self] in
            guard let self else { return }
            self.isEnabled = self.machine.isEnabled
            self.status = self.machine.status
            self.previewSession = (self.machine.activeCamera as? FocusCompanionCamera)?.session
        }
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
        machine.attach(platform)
    }

    func updateScope(_ scope: PlatformGrowthScope?) {
        machine.updateScope(scope)
    }

    func start() {
        machine.start()
    }

    func stop() {
        machine.stop()
    }
}

/// Like the iPad companion camera, retains only the latest reduced JPEG in memory.
private final class FocusCompanionCamera: NSObject, FocusCompanionCameraDriver, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "cn.pang.xiaoya.focus-companion.camera")
    let session = AVCaptureSession()
    private let context = CIContext()
    private var latest: Data?
    private var lastFrame = Date.distantPast
    private var stopped = false

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw FocusCompanionCameraFailure.denied }
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard !self.stopped else { throw CancellationError() }
                    try self.configure()
                    self.session.startRunning()
                    guard self.session.isRunning else { throw FocusCompanionCameraFailure.unavailable }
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
              let input = try? AVCaptureDeviceInput(device: device) else { throw FocusCompanionCameraFailure.unavailable }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { throw FocusCompanionCameraFailure.unavailable }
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
