import Foundation
import Testing
@testable import XiaoyaPlatform

private final class StubCompanionCamera: FocusCompanionCameraDriver, @unchecked Sendable {
    private let lock = NSLock()
    private var startResult: Result<Void, Error>
    private var frames: [Data?]
    private var suspendStartContinuation: CheckedContinuation<Void, Error>?
    private let shouldSuspendStart: Bool
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var takeCount = 0

    init(
        startResult: Result<Void, Error> = .success(()),
        frames: [Data?] = [],
        shouldSuspendStart: Bool = false
    ) {
        self.startResult = startResult
        self.frames = frames
        self.shouldSuspendStart = shouldSuspendStart
    }

    func start() async throws {
        lock.withLock { startCount += 1 }
        if shouldSuspendStart {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    lock.withLock { suspendStartContinuation = cont }
                }
            } onCancel: {
                let cont = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                    let c = suspendStartContinuation
                    suspendStartContinuation = nil
                    return c
                }
                cont?.resume(throwing: CancellationError())
            }
            return
        }
        try startResult.get()
    }

    func stop() {
        let cont = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            stopCount += 1
            let c = suspendStartContinuation
            suspendStartContinuation = nil
            return c
        }
        cont?.resume(throwing: CancellationError())
    }

    func takeFrame() async -> Data? {
        lock.withLock {
            takeCount += 1
            if frames.isEmpty { return nil }
            return frames.removeFirst()
        }
    }

    func snapshotCounts() -> (start: Int, stop: Int, take: Int) {
        lock.withLock { (startCount, stopCount, takeCount) }
    }
}

private actor StubObservationBackend: FocusCompanionObservationBackend {
    var prepareResult: Result<Void, Error> = .success(())
    var observeOutcomes: [Result<PlatformDesktopSync.FocusObservation, Error>] = []
    private(set) var prepareCount = 0
    private(set) var observedFrames = 0

    init(
        prepareResult: Result<Void, Error> = .success(()),
        observeOutcomes: [Result<PlatformDesktopSync.FocusObservation, Error>] = []
    ) {
        self.prepareResult = prepareResult
        self.observeOutcomes = observeOutcomes
    }

    func prepareFocusObservation(for scope: PlatformGrowthScope) async throws {
        prepareCount += 1
        try prepareResult.get()
    }

    func observeFocusFrame(_ jpeg: Data, for scope: PlatformGrowthScope) async throws -> PlatformDesktopSync.FocusObservation {
        observedFrames += 1
        guard !observeOutcomes.isEmpty else {
            return .init(state: .focus, observation: "正在认真写作业", confidence: 0.9)
        }
        return try observeOutcomes.removeFirst().get()
    }
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now >= deadline { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

@Suite("FocusCompanion policy & state machine")
struct FocusCompanionTests {
    private let scopeA = PlatformGrowthScope(
        serviceURL: URL(string: "http://127.0.0.1:8087")!,
        deviceId: "dev_a",
        studyScope: "kid_1"
    )
    private let scopeB = PlatformGrowthScope(
        serviceURL: URL(string: "http://127.0.0.1:8087")!,
        deviceId: "dev_a",
        studyScope: "kid_2"
    )

    @Test("Policy formats observation hints and enforces 0.55 confidence threshold")
    func policyHintFormatting() {
        #expect(FocusCompanionPolicy.hint(for: .init(state: .focus, observation: "低头写字", confidence: 0.54)) == "暂未看清画面")
        #expect(FocusCompanionPolicy.hint(for: .init(state: .focus, observation: "低头写字", confidence: 0.55)) == "低头写字")
        #expect(FocusCompanionPolicy.hint(for: .init(state: .distracted, observation: "在看窗外", confidence: 0.80)) == "可能分心 · 在看窗外")
        #expect(FocusCompanionPolicy.hint(for: .init(state: .interrupted, observation: "离开座位", confidence: 0.90)) == "可能需要暂停 · 离开座位")
        #expect(FocusCompanionPolicy.hint(for: .init(state: .unclear, observation: "画面较暗", confidence: 0.99)) == "暂未看清画面")
    }

    @Test("Policy classifies recoverable vs fatal errors and maps user-facing status")
    func policyErrorClassification() {
        #expect(FocusCompanionPolicy.isRecoverable(URLError(.timedOut)))
        #expect(FocusCompanionPolicy.isRecoverable(DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad"))))
        #expect(FocusCompanionPolicy.isRecoverable(PlatformPairingError.invalidResponse))
        #expect(FocusCompanionPolicy.isRecoverable(PlatformPairingError.rejected(code: "FOCUS_VISION_UNAVAILABLE", message: "busy")))
        #expect(FocusCompanionPolicy.isRecoverable(PlatformPairingError.rejected(code: "DATABASE_UNAVAILABLE", message: "db")))

        #expect(!FocusCompanionPolicy.isRecoverable(PlatformPairingError.rejected(code: "NOT_FOUND", message: "404")))
        #expect(!FocusCompanionPolicy.isRecoverable(PlatformPairingError.rejected(code: "DEVICE_REVOKED", message: "revoked")))
        #expect(!FocusCompanionPolicy.isRecoverable(FocusCompanionCameraFailure.denied))

        #expect(FocusCompanionPolicy.failureStatus(for: PlatformPairingError.rejected(code: "NOT_FOUND", message: "missing")) == "请更新小芽后台以使用伴学观察。")
        #expect(FocusCompanionPolicy.failureStatus(for: PlatformPairingError.rejected(code: "DEVICE_REVOKED", message: "设备已解除配对")) == "设备已解除配对")
        #expect(FocusCompanionPolicy.failureStatus(for: FocusCompanionCameraFailure.denied) == "请在系统设置中允许小芽使用相机。")
        #expect(FocusCompanionPolicy.failureStatus(for: FocusCompanionCameraFailure.unavailable) == "当前相机无法启动。")
        #expect(FocusCompanionPolicy.failureStatus(for: FocusCompanionCameraFailure.noFrame) == "相机暂未收到画面。")
        #expect(FocusCompanionPolicy.failureStatus(for: CancellationError()) == nil)
        #expect(FocusCompanionPolicy.failureStatus(for: URLError(.cannotConnectToHost)) == "暂未收到观察结果，请检查后台连接后重试。")
    }

    @Test("Start requires attached backend and scope; duplicate start is idempotent")
    @MainActor
    func startGuardsAndScopeChanges() async {
        let camera = StubCompanionCamera(frames: [Data([1]), Data([2])])
        let backend = StubObservationBackend()
        let machine = FocusCompanionStateMachine(sampleInterval: .milliseconds(10)) { camera }

        // Missing backend & scope
        machine.start()
        #expect(!machine.isEnabled)
        #expect(machine.status == "请先登录小芽家庭账号。")

        // Attached backend without scope
        machine.attach(backend)
        machine.start()
        #expect(!machine.isEnabled)
        #expect(machine.status == "请先登录小芽家庭账号。")

        // Valid scope starts and activates preview camera
        machine.updateScope(scopeA)
        machine.start()
        #expect(machine.isEnabled)

        // Duplicate start while enabled is ignored
        machine.start()
        let becameReady = await waitUntil { machine.activeCamera != nil }
        #expect(becameReady)
        #expect(await backend.prepareCount == 1)

        // Updating to the exact same scope does not stop observation
        machine.updateScope(scopeA)
        #expect(machine.isEnabled)

        // Switching to a different scope stops cleanly
        machine.updateScope(scopeB)
        #expect(!machine.isEnabled)
        #expect(machine.activeCamera == nil)
        #expect(machine.status.isEmpty)
        #expect(camera.snapshotCounts().stop >= 1)
    }

    @Test("Missed frame streak tolerates 2 misses, resets on valid frame, and fails on 3 consecutive misses")
    @MainActor
    func missedFrameStreakBehavior() async {
        // nil, nil, valid (resets streak), nil, nil, nil (triggers noFrame)
        let camera = StubCompanionCamera(frames: [nil, nil, Data([0xFF]), nil, nil, nil])
        let backend = StubObservationBackend(observeOutcomes: [
            .success(.init(state: .focus, observation: "专注阅读中", confidence: 0.85))
        ])
        let machine = FocusCompanionStateMachine(sampleInterval: .milliseconds(5)) { camera }
        machine.attach(backend)
        machine.updateScope(scopeA)
        machine.start()

        let stoppedOnNoFrame = await waitUntil {
            !machine.isEnabled && machine.status == FocusCompanionCameraFailure.noFrame.localizedDescription
        }
        #expect(stoppedOnNoFrame)
        #expect(await backend.observedFrames == 1)
        #expect(machine.activeCamera == nil)
        #expect(camera.snapshotCounts().stop >= 1)
    }

    @Test("Recoverable observation errors retry and recover, while fatal errors stop observation")
    @MainActor
    func recoverableThenFatalObservationErrors() async {
        let camera = StubCompanionCamera(frames: [Data([1]), Data([2]), Data([3])])
        let backend = StubObservationBackend(observeOutcomes: [
            .failure(PlatformPairingError.rejected(code: "FOCUS_VISION_UNAVAILABLE", message: "reloading")),
            .success(.init(state: .distracted, observation: "在摆弄铅笔", confidence: 0.78)),
            .failure(PlatformPairingError.rejected(code: "NOT_FOUND", message: "not found"))
        ])
        let machine = FocusCompanionStateMachine(sampleInterval: .milliseconds(8)) { camera }
        var seenStatuses: [String] = []
        machine.onChange = {
            if seenStatuses.last != machine.status {
                seenStatuses.append(machine.status)
            }
        }
        machine.attach(backend)
        machine.updateScope(scopeA)
        machine.start()

        let stoppedOnFatal = await waitUntil {
            !machine.isEnabled && machine.status == "请更新小芽后台以使用伴学观察。"
        }
        #expect(stoppedOnFatal)
        #expect(seenStatuses.contains("暂未收到观察结果，正在重试…"))
        #expect(seenStatuses.contains("可能分心 · 在摆弄铅笔"))
        #expect(await backend.observedFrames == 3)
        #expect(camera.snapshotCounts().stop >= 1)
    }

    @Test("Camera permission denial surfaces clear prompt and cleans up state")
    @MainActor
    func cameraDeniedFailure() async {
        let camera = StubCompanionCamera(startResult: .failure(FocusCompanionCameraFailure.denied))
        let backend = StubObservationBackend()
        let machine = FocusCompanionStateMachine(sampleInterval: .milliseconds(10)) { camera }
        machine.attach(backend)
        machine.updateScope(scopeA)
        machine.start()

        let failed = await waitUntil {
            !machine.isEnabled && machine.status == "请在系统设置中允许小芽使用相机。"
        }
        #expect(failed)
        #expect(machine.activeCamera == nil)
        #expect(camera.snapshotCounts().stop >= 1)
    }

    @Test("Stopping mid-startup cancels cleanly without publishing preview or stale error")
    @MainActor
    func stopCancelsMidStartup() async {
        let camera = StubCompanionCamera(shouldSuspendStart: true)
        let backend = StubObservationBackend()
        let machine = FocusCompanionStateMachine(sampleInterval: .milliseconds(10)) { camera }
        machine.attach(backend)
        machine.updateScope(scopeA)
        machine.start()

        let reachedCameraStart = await waitUntil { camera.snapshotCounts().start == 1 }
        #expect(reachedCameraStart)

        // Simulate screen lock / user toggle off while camera is starting
        machine.stop()
        try? await Task.sleep(for: .milliseconds(30))

        #expect(!machine.isEnabled)
        #expect(machine.activeCamera == nil)
        #expect(machine.status.isEmpty)
        #expect(camera.snapshotCounts().stop >= 1)
    }
}
