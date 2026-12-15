import Combine
import Foundation
import XiaoyaCore

// MARK: - Window Lifecycle & Close Confirmation Protocol

struct XiaoyaWindowCloseConfirmation: Equatable, Sendable {
    let title: String
    let message: String
    let confirmButtonTitle: String
    let minimizeButtonTitle: String?

    init(
        title: String,
        message: String,
        confirmButtonTitle: String = "关闭应用",
        minimizeButtonTitle: String? = "先收起到程序坞"
    ) {
        self.title = title
        self.message = message
        self.confirmButtonTitle = confirmButtonTitle
        self.minimizeButtonTitle = minimizeButtonTitle
    }
}

/// Implemented by native controllers or Web container adapters managed by `XiaoyaWindowManager`.
@MainActor
protocol XiaoyaWindowLifecycleDelegate: AnyObject {
    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool)
    func windowDidEnterBackground(reason: XiaoyaBackgroundReason)
    func windowReleaseResources(_ resources: XiaoyaResourceClaims)
    func windowWillTerminate(reason: XiaoyaTerminationReason)
    func windowHandleEscapeKey() -> Bool
    func windowCloseConfirmation() -> XiaoyaWindowCloseConfirmation?
}

extension XiaoyaWindowLifecycleDelegate {
    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {}
    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {}
    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {}
    func windowWillTerminate(reason: XiaoyaTerminationReason) {}
    func windowHandleEscapeKey() -> Bool { false }
    func windowCloseConfirmation() -> XiaoyaWindowCloseConfirmation? { nil }
}

// MARK: - Window Frame Persistence Store

@MainActor
enum XiaoyaWindowFrameStore {
    private static let storageKey = "xiaoya.windowManager.savedFrames.v1"

    static func loadAll() -> [String: XiaoyaWindowRect] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: XiaoyaWindowRect].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveAll(_ frames: [String: XiaoyaWindowRect]) {
        if let encoded = try? JSONEncoder().encode(frames) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}

// MARK: - OS-Level Desktop Window Manager Runtime

/// Runtime `@MainActor` coordinator wrapping `XiaoyaWindowKernel`.
/// Owns window lifecycle dispatch, hardware/media resource arbitration, idle TTL background eviction,
/// safe-bounded window frame persistence, and the single desktop coordination signal.
@MainActor
final class XiaoyaWindowManager: ObservableObject {
    private struct WeakDelegateBox {
        weak var value: (any XiaoyaWindowLifecycleDelegate)?
    }

    private var kernel: XiaoyaWindowKernel
    private var delegates: [String: WeakDelegateBox] = [:]
    private var ttlSweepTask: Task<Void, Never>?
    private let clockMs: () -> Double

    @Published private(set) var descriptors: [String: XiaoyaAppDescriptor]
    @Published private(set) var sessions: [String: XiaoyaWindowSession]
    @Published private(set) var coordination: XiaoyaDesktopCoordination
    @Published private(set) var savedFrames: [String: XiaoyaWindowRect]
    @Published private(set) var sidebarCollapsedByApp: [String: Bool] = [:]

    /// Optional hook for external/legacy bridges (e.g., Web container teardown or Dock notification).
    var onEffectObserved: ((XiaoyaWindowEffect) -> Void)?

    init(
        descriptors: [XiaoyaAppDescriptor] = XiaoyaBuiltInAppCatalog.all,
        clockMs: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000.0 }
    ) {
        let initialKernel = XiaoyaWindowKernel(descriptors: descriptors)
        self.kernel = initialKernel
        self.clockMs = clockMs
        self.descriptors = initialKernel.descriptors
        self.sessions = initialKernel.sessions
        self.coordination = initialKernel.desktopCoordination
        self.savedFrames = XiaoyaWindowFrameStore.loadAll()
    }

    deinit {
        ttlSweepTask?.cancel()
    }

    // MARK: - Registration & Delegate Binding

    func register(_ descriptor: XiaoyaAppDescriptor) {
        kernel.register(descriptor)
        syncPublishedState()
    }

    func unregister(appId: String) {
        let effects = kernel.unregister(appId: appId)
        syncPublishedState()
        execute(effects)
        delegates.removeValue(forKey: appId)
    }

    /// Synchronizes dynamically discovered Web plugin manifests into the unified app catalog.
    func syncWebApps(_ manifests: [LearningAppManifest]) {
        let incomingIds = Set(manifests.map { XiaoyaBuiltInAppID.webApp(id: $0.id) })
        let staleWebIds = kernel.descriptors.values
            .filter { $0.runtimeKind == .webInStage && !incomingIds.contains($0.id) }
            .map(\.id)

        var effects: [XiaoyaWindowEffect] = []
        for staleId in staleWebIds {
            effects.append(contentsOf: kernel.unregister(appId: staleId))
        }
        for manifest in manifests {
            kernel.register(XiaoyaBuiltInAppCatalog.makeWebAppDescriptor(from: manifest))
        }
        syncPublishedState()
        execute(effects)
        for staleId in staleWebIds {
            delegates.removeValue(forKey: staleId)
        }
    }

    func attachDelegate(_ delegate: any XiaoyaWindowLifecycleDelegate, forAppId appId: String) {
        delegates[appId] = WeakDelegateBox(value: delegate)
    }

    func detachDelegate(forAppId appId: String) {
        delegates.removeValue(forKey: appId)
    }

    func descriptor(for appId: String) -> XiaoyaAppDescriptor? {
        descriptors[appId]
    }

    func session(for appId: String) -> XiaoyaWindowSession? {
        sessions[appId]
    }

    // MARK: - Window Lifecycle Commands

    func launch(appId: String, route: String? = nil) {
        let effects = kernel.launch(appId: appId, route: route, nowMs: clockMs())
        syncPublishedState()
        execute(effects)
    }

    func toggle(appId: String, route: String? = nil) {
        if sessions[appId]?.phase == .active {
            close(appId: appId)
        } else {
            launch(appId: appId, route: route)
        }
    }

    func minimize(appId: String) {
        let effects = kernel.minimize(appId: appId, nowMs: clockMs())
        syncPublishedState()
        execute(effects)
    }

    func close(appId: String) {
        let effects = kernel.close(appId: appId)
        syncPublishedState()
        execute(effects)
    }

    func closeConfirmation(forAppId appId: String) -> XiaoyaWindowCloseConfirmation? {
        delegates[appId]?.value?.windowCloseConfirmation()
    }

    func setFullscreen(appId: String, isFullscreen: Bool) {
        guard kernel.setFullscreen(appId: appId, isFullscreen: isFullscreen) else { return }
        syncPublishedState()
    }

    func toggleFullscreen(appId: String) {
        let current = sessions[appId]?.isFullscreen ?? false
        setFullscreen(appId: appId, isFullscreen: !current)
    }

    func setStreamingActive(appId: String, isStreaming: Bool) {
        let effects = kernel.setStreamingActive(appId: appId, isStreaming: isStreaming, nowMs: clockMs())
        syncPublishedState()
        execute(effects)
    }

    func handleSystemEvent(_ event: XiaoyaSystemSuspensionEvent) {
        let effects = kernel.handleSystemEvent(event, nowMs: clockMs())
        syncPublishedState()
        execute(effects)
    }

    /// Routes Esc to the topmost foreground window (utility overlay first, then primary window).
    @discardableResult
    func handleEscapeKey() -> Bool {
        if let utilityId = coordination.activeUtilityAppId {
            if delegates[utilityId]?.value?.windowHandleEscapeKey() == true {
                return true
            }
            close(appId: utilityId)
            return true
        }
        if let primaryId = coordination.activePrimaryAppId {
            if delegates[primaryId]?.value?.windowHandleEscapeKey() == true {
                return true
            }
            close(appId: primaryId)
            return true
        }
        return false
    }

    // MARK: - Safe-Bounded Geometry & Sidebar Preferences

    func resolvedFrame(
        forAppId appId: String,
        in containerSize: CGSize
    ) -> XiaoyaWindowRect {
        let spec = descriptors[appId]?.geometry ?? XiaoyaWindowGeometrySpec()
        let stage = XiaoyaWindowGeometryEngine.safeStageBounds(
            containerSize: XiaoyaWindowSize(width: Double(containerSize.width), height: Double(containerSize.height))
        )
        if let saved = savedFrames[appId] {
            return XiaoyaWindowGeometryEngine.clampedRect(saved, spec: spec, stageBounds: stage)
        }
        return XiaoyaWindowGeometryEngine.defaultCenteredRect(spec: spec, stageBounds: stage)
    }

    func commitFrame(_ rect: XiaoyaWindowRect, forAppId appId: String) {
        savedFrames[appId] = rect
        XiaoyaWindowFrameStore.saveAll(savedFrames)
    }

    func centerAndResetFrame(forAppId appId: String) {
        guard savedFrames.removeValue(forKey: appId) != nil else { return }
        XiaoyaWindowFrameStore.saveAll(savedFrames)
    }

    func isSidebarCollapsed(forAppId appId: String) -> Bool {
        sidebarCollapsedByApp[appId] ?? false
    }

    func setSidebarCollapsed(_ collapsed: Bool, forAppId appId: String) {
        sidebarCollapsedByApp[appId] = collapsed
    }

    func toggleSidebar(forAppId appId: String) {
        sidebarCollapsedByApp[appId] = !isSidebarCollapsed(forAppId: appId)
    }

    // MARK: - Effect Execution & Idle TTL Scheduler

    private func syncPublishedState() {
        descriptors = kernel.descriptors
        sessions = kernel.sessions
        coordination = kernel.desktopCoordination
    }

    private func execute(_ effects: [XiaoyaWindowEffect]) {
        for effect in effects {
            switch effect {
            case let .activate(appId, route, restoredFromBackground):
                delegates[appId]?.value?.windowDidBecomeActive(
                    route: route,
                    restoredFromBackground: restoredFromBackground
                )

            case let .enterBackground(appId, reason):
                delegates[appId]?.value?.windowDidEnterBackground(reason: reason)

            case let .releaseResources(appId, resources):
                delegates[appId]?.value?.windowReleaseResources(resources)

            case let .terminate(appId, reason):
                delegates[appId]?.value?.windowWillTerminate(reason: reason)

            case let .scheduleTTLCheck(deadlineMs):
                scheduleTTLSweep(deadlineMs: deadlineMs)

            case .cancelTTLCheck:
                ttlSweepTask?.cancel()
                ttlSweepTask = nil
            }
            onEffectObserved?(effect)
        }
    }

    private func scheduleTTLSweep(deadlineMs: Double) {
        ttlSweepTask?.cancel()
        let delayMs = max(50.0, deadlineMs - clockMs())
        ttlSweepTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int64(delayMs)))
            guard let self, !Task.isCancelled else { return }
            let effects = self.kernel.sweepExpiredBackgroundSessions(nowMs: self.clockMs())
            self.syncPublishedState()
            self.execute(effects)
        }
    }
}
