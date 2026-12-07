import Foundation

public enum FocusCompanionCameraFailure: LocalizedError, Equatable, Sendable {
    case denied
    case unavailable
    case noFrame

    public var errorDescription: String? {
        switch self {
        case .denied: return "请在系统设置中允许小芽使用相机。"
        case .unavailable: return "当前相机无法启动。"
        case .noFrame: return "相机暂未收到画面。"
        }
    }
}

public protocol FocusCompanionCameraDriver: AnyObject, Sendable {
    func start() async throws
    func stop()
    func takeFrame() async -> Data?
}

public protocol FocusCompanionObservationBackend: Sendable {
    func prepareFocusObservation(for scope: PlatformGrowthScope) async throws
    func observeFocusFrame(_ jpeg: Data, for scope: PlatformGrowthScope) async throws -> PlatformDesktopSync.FocusObservation
}

extension PlatformDesktopSync: FocusCompanionObservationBackend {}

public enum FocusCompanionPolicy {
    public static let minimumConfidence: Double = 0.55
    public static let maxConsecutiveMissedFrames: Int = 3

    public static func isRecoverable(_ error: any Error) -> Bool {
        if error is URLError || error is DecodingError { return true }
        switch error as? PlatformPairingError {
        case .invalidResponse, .rejected(code: "FOCUS_VISION_UNAVAILABLE", message: _),
             .rejected(code: "DATABASE_UNAVAILABLE", message: _):
            return true
        default:
            return false
        }
    }

    public static func hint(for result: PlatformDesktopSync.FocusObservation) -> String {
        guard result.confidence >= minimumConfidence, result.state != .unclear else { return "暂未看清画面" }
        switch result.state {
        case .focus: return result.observation
        case .distracted: return "可能分心 · \(result.observation)"
        case .interrupted: return "可能需要暂停 · \(result.observation)"
        case .unclear: return "暂未看清画面"
        }
    }

    public static func failureStatus(for error: any Error) -> String? {
        if case PlatformPairingError.rejected(let code, let message) = error {
            return code == "NOT_FOUND" ? "请更新小芽后台以使用伴学观察。" : message
        }
        if let cameraError = error as? FocusCompanionCameraFailure {
            return cameraError.localizedDescription
        }
        if error is CancellationError {
            return nil
        }
        return "暂未收到观察结果，请检查后台连接后重试。"
    }
}

@MainActor
public final class FocusCompanionStateMachine {
    public private(set) var isEnabled = false {
        didSet { onChange?() }
    }
    public private(set) var status = "" {
        didSet { onChange?() }
    }
    public private(set) var activeCamera: (any FocusCompanionCameraDriver)? {
        didSet { onChange?() }
    }

    public var onChange: (@MainActor () -> Void)?

    private var backend: (any FocusCompanionObservationBackend)?
    private var scope: PlatformGrowthScope?
    private var camera: (any FocusCompanionCameraDriver)?
    private var observationTask: Task<Void, Never>?
    private let cameraFactory: @MainActor () -> any FocusCompanionCameraDriver
    private let sampleInterval: Duration

    public init(
        sampleInterval: Duration = .seconds(5),
        cameraFactory: @escaping @MainActor () -> any FocusCompanionCameraDriver
    ) {
        self.sampleInterval = sampleInterval
        self.cameraFactory = cameraFactory
    }

    public func attach(_ backend: any FocusCompanionObservationBackend) {
        stop()
        self.backend = backend
    }

    public func updateScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        stop()
        self.scope = scope
    }

    public func start() {
        guard !isEnabled else { return }
        guard let backend, let scope else {
            status = "请先登录小芽家庭账号。"
            return
        }
        let camera = cameraFactory()
        let interval = sampleInterval
        self.camera = camera
        isEnabled = true
        status = "正在检查本地视觉模型…"
        observationTask = Task { [weak self] in
            defer { camera.stop() }
            do {
                try await backend.prepareFocusObservation(for: scope)
                try Task.checkCancellation()
                self?.status = "正在启动相机…"
                try await camera.start()
                try Task.checkCancellation()
                self?.activeCamera = camera
                self?.status = "正在观察…"

                var missedFrames = 0
                while self != nil && !Task.isCancelled {
                    try await Task.sleep(for: interval)
                    try Task.checkCancellation()
                    guard let frame = await camera.takeFrame() else {
                        missedFrames += 1
                        if missedFrames >= FocusCompanionPolicy.maxConsecutiveMissedFrames {
                            throw FocusCompanionCameraFailure.noFrame
                        }
                        continue
                    }
                    missedFrames = 0
                    try Task.checkCancellation()
                    do {
                        let result = try await backend.observeFocusFrame(frame, for: scope)
                        try Task.checkCancellation()
                        self?.status = FocusCompanionPolicy.hint(for: result)
                    } catch {
                        try Task.checkCancellation()
                        guard FocusCompanionPolicy.isRecoverable(error) else { throw error }
                        self?.status = "暂未收到观察结果，正在重试…"
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.stop()
                if let message = FocusCompanionPolicy.failureStatus(for: error) {
                    self?.status = message
                }
            }
        }
    }

    public func stop() {
        observationTask?.cancel()
        observationTask = nil
        activeCamera = nil
        camera?.stop()
        camera = nil
        isEnabled = false
        status = ""
    }
}
