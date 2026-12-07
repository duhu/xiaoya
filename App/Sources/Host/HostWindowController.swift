import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

@MainActor
private final class EmbeddedWidgetHostView: NSView {
    let webView: WKWebView
    let expandButton: NSButton
    private let glassBackdropView: NSView
    private let expandBackdropView: NSView
    private var trackingAreaRef: NSTrackingArea?
    private var hoverRevealEnabled = true
    private var isPointerInside = false

    init(webView: WKWebView, expandButton: NSButton) {
        self.webView = webView
        self.expandButton = expandButton
        self.glassBackdropView = NativeGlassFactory.makeSurfaceView(cornerRadius: 24)
        self.expandBackdropView = NativeGlassFactory.makeSurfaceView(cornerRadius: 15)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = true

        glassBackdropView.translatesAutoresizingMaskIntoConstraints = true
        glassBackdropView.autoresizingMask = [.width, .height]
        glassBackdropView.frame = bounds
        addSubview(glassBackdropView)

        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.width, .height]
        webView.frame = bounds
        addSubview(webView)

        expandBackdropView.translatesAutoresizingMaskIntoConstraints = true
        expandBackdropView.autoresizingMask = [.minXMargin, .minYMargin]
        expandBackdropView.alphaValue = 0
        expandBackdropView.isHidden = true
        addSubview(expandBackdropView)

        expandButton.translatesAutoresizingMaskIntoConstraints = true
        expandButton.autoresizingMask = [.minXMargin, .minYMargin]
        expandButton.alphaValue = 0
        expandButton.isHidden = true
        addSubview(expandButton)
        positionExpandButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setGlassBackdropEnabled(_ enabled: Bool, cornerRadius: CGFloat) {
        glassBackdropView.isHidden = !enabled
        if #available(macOS 26.0, *), let glass = glassBackdropView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
        } else {
            glassBackdropView.layer?.cornerRadius = cornerRadius
        }
        webView.setValue(!enabled, forKey: "drawsBackground")
    }

    override func layout() {
        super.layout()
        glassBackdropView.frame = bounds
        webView.frame = bounds
        positionExpandButton()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isPointerInside = true
        updateExpandButtonVisibility(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isPointerInside = false
        updateExpandButtonVisibility(animated: true)
    }

    func setHoverRevealEnabled(_ enabled: Bool) {
        hoverRevealEnabled = enabled
        if !enabled || isHidden {
            isPointerInside = false
        } else if let window {
            let loc = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            isPointerInside = bounds.contains(loc)
        }
        updateExpandButtonVisibility(animated: false)
    }

    private func positionExpandButton() {
        let btnSize: CGFloat = 30
        let inset: CGFloat = 10
        let rect = NSRect(
            x: bounds.width - btnSize - inset,
            y: bounds.height - btnSize - inset,
            width: btnSize,
            height: btnSize
        )
        expandBackdropView.frame = rect
        expandButton.frame = rect
    }

    private func updateExpandButtonVisibility(animated: Bool) {
        let shouldShow = hoverRevealEnabled && isPointerInside && !isHidden
        if shouldShow {
            expandBackdropView.isHidden = false
            expandButton.isHidden = false
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.16
                    expandBackdropView.animator().alphaValue = 1
                    expandButton.animator().alphaValue = 1
                }
            } else {
                expandBackdropView.alphaValue = 1
                expandButton.alphaValue = 1
            }
        } else {
            if animated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.18
                    expandBackdropView.animator().alphaValue = 0
                    expandButton.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if !(self.hoverRevealEnabled && self.isPointerInside && !self.isHidden) {
                            self.expandBackdropView.isHidden = true
                            self.expandButton.isHidden = true
                        }
                    }
                })
            } else {
                expandBackdropView.alphaValue = 0
                expandBackdropView.isHidden = true
                expandButton.alphaValue = 0
                expandButton.isHidden = true
            }
        }
    }
}

@MainActor
final class HostWindowController: NSWindowController {
    struct LaunchConfiguration {
        let isKioskMode: Bool
        let isDevFeaturesEnabled: Bool
        let isGlassPreview: Bool
        let isSupervised: Bool
        let startInRecoveryMode: Bool
        let adminStore: AdminPolicyStore
        let assetsLayout: BundledAssetsLayout
        let loadedRegistry: LoadedRegistryBundle?
    }

    private let isKioskMode: Bool
    private let isDevFeaturesEnabled: Bool
    private let isGlassPreview: Bool
    private let isSupervised: Bool
    private let startInRecoveryMode: Bool
    private let onAuthorizeTermination: () -> Void
    private let coordinator = AppSessionCoordinator()
    private let activeAppTracker = ActiveAppTracker()
    private let database: XiaoyaDatabase
    private let persistentDatabaseError: String?
    private let progressStore: any ProgressStoreProtocol
    private let documentStore: any AppDocumentStoreProtocol
    private let desktopStore: any DesktopStoreProtocol
    private let fileDesktopStore: FileDesktopStore?
    private let syncCoordinator: OutboxSyncCoordinator
    private let adminStore: AdminPolicyStore
    private let assetsLayout: BundledAssetsLayout
    private let installedAppManager = InstalledAppManager()
    private let marketFeedClient = AppMarketFeedClient()
    private let platformPairingClient: PlatformPairingClient
    private let pinVerifier: ParentPinVerifier
    private let launchAgentManager = LaunchAgentServiceManager()
    private let supervisorClient: any SupervisorClientProtocol
    private let backend: MockLearningBackend
    private var registry = AppRegistry()
    private var bundledAppIds: Set<String> = []
    private var installedAppIds: Set<String> = []
    private var discoveredApps: [DiscoveredAppEntry] = []
    private var activeParentCenterVM: ParentCenterViewModel?
    private var effectivePolicy = LauncherPolicy(apps: [:])
    private var policySource: ResolvedPolicyResult.PolicySource = .bundledDefault
    private var policyDiagnostic: String?
    private var bridgeService: LauncherBridgeService!
    private var router: BridgeRouter!
    private var schemeHandler: XiaoyaSchemeHandler!
    private var loopbackServer: LoopbackAppServer!
    private var kioskController: KioskController!
    private var lastParentNotice: String?

    private let contentHost = NSView()
    private let simulatedAppWindow = SimulatedAppWindowHostView(frame: .zero)
    private let webContainerArea = NSView()
    private let desktopFocusOverlay = DesktopFocusOverlayView(frame: .zero)
    private let bootOverlay = NSTextField(labelWithString: "正在启动小芽学习桌面…")

    private var homeContainer: MountedWebContainer?
    private var glassDesktopViewModel: NativeDesktopViewModel?
    private var glassPreviewHostingView: NSHostingView<LiquidGlassDesktopPrototypeView>?
    private var appContainer: MountedWebContainer?
    private var appContainerEpoch: UInt64?
    private var activeAppWindowSession: ActiveAppSession?
    private var isAppWindowMinimized: Bool = false
    private var embeddedContainers: [String: MountedWebContainer] = [:]
    private var embeddedHostViews: [String: EmbeddedWidgetHostView] = [:]
    private var embeddedEpochs: [String: UInt64] = [:]
    private var embeddedFrames: [String: EmbeddedWidgetFrame] = [:]
    private var embeddedAppIds: [String: String] = [:]
    private var latestDesktopFocusRevision: UInt64 = 0
    private var lastDesktopInteractionEpoch: UInt64?
    private var lastEmbeddedVisible: Bool = true
    private var expandedWidgetId: String?
    private var closingContainers: [UInt64: MountedWebContainer] = [:]
    private var recoveryController: NativeRecoveryViewController?
    private var activeSheetWindow: NSWindow?
    private var bootTimeoutTask: Task<Void, Never>?
    private var syncLoopTask: Task<Void, Never>?
    private var platformDesktopSync: PlatformDesktopSync?
    private var platformSyncTask: Task<Void, Never>?
    private var platformAppSyncTask: Task<Void, Never>?
    private var platformStudySyncTask: Task<Void, Never>?
    private var platformWakeTask: Task<Void, Never>?
    private var parentGrantExpiryTask: Task<Void, Never>?
    private var appInstallInProgress = false
    private let examCropTool = ExamCropTool()
    private let nativeDock = NativeDockApplications()
    private var nativeDockReturnPending = false

    static func resolveLaunchConfiguration(arguments: [String]) -> LaunchConfiguration {
        let adminStore = resolveAdminPolicyStore(arguments: arguments)
        let layout = resolveBundledAssetsLayout(arguments: arguments)
        let appManager = InstalledAppManager()
        appManager.cleanupStaleStaging()
        let loaded = try? BundledRegistryLoader.load(
            layout: layout,
            adminStore: adminStore,
            installedAppManager: appManager
        )

        let forceWebHome = arguments.contains("--web-home")
        let defaultNativeGlass: Bool = {
            if #available(macOS 26.0, *) { return true }
            return false
        }()
        #if DEBUG
        let isKioskMode = arguments.contains("--kiosk")
        let isDevFeaturesEnabled = !isKioskMode
        let isGlassPreview = !forceWebHome && (arguments.contains("--glass-preview") || defaultNativeGlass)
        #else
        let isKioskMode = arguments.contains("--kiosk") || (loaded?.policy.kioskEnabledByDefault ?? true)
        let isDevFeaturesEnabled = false
        let isGlassPreview = !forceWebHome && defaultNativeGlass
        #endif

        return LaunchConfiguration(
            isKioskMode: isKioskMode,
            isDevFeaturesEnabled: isDevFeaturesEnabled,
            isGlassPreview: isGlassPreview,
            isSupervised: arguments.contains("--supervised"),
            startInRecoveryMode: arguments.contains("--recovery"),
            adminStore: adminStore,
            assetsLayout: layout,
            loadedRegistry: loaded
        )
    }

    init(
        launchConfig: LaunchConfiguration,
        onAuthorizeTermination: @escaping () -> Void = {}
    ) {
        self.isKioskMode = launchConfig.isKioskMode
        self.isDevFeaturesEnabled = launchConfig.isDevFeaturesEnabled
        self.isGlassPreview = launchConfig.isGlassPreview
        self.isSupervised = launchConfig.isSupervised
        self.startInRecoveryMode = launchConfig.startInRecoveryMode
        self.onAuthorizeTermination = onAuthorizeTermination
        self.adminStore = launchConfig.adminStore
        self.assetsLayout = launchConfig.assetsLayout
        self.supervisorClient = SupervisorXPCClient()

        do {
            self.database = try XiaoyaDatabase.openPersistent()
            self.persistentDatabaseError = nil
        } catch {
            NSLog("[XiaoyaLauncher] Persistent SQLite unavailable: %@", error.localizedDescription)
            self.persistentDatabaseError = error.localizedDescription
            self.database = try! XiaoyaDatabase.openInMemory()
        }

        self.platformPairingClient = PlatformPairingClient(
            studyDatabase: persistentDatabaseError == nil ? database : nil
        )
        self.progressStore = GRDBProgressStore(database: self.database)
        self.documentStore = GRDBAppDocumentStore(database: self.database)
        if let fileStore = try? FileDesktopStore() {
            self.fileDesktopStore = fileStore
            self.desktopStore = fileStore
        } else {
            self.fileDesktopStore = nil
            self.desktopStore = InMemoryDesktopStore()
        }
        self.pinVerifier = ParentPinVerifier(database: self.database)
        self.backend = MockLearningBackend(health: .online, tasks: [])
        self.syncCoordinator = OutboxSyncCoordinator(store: self.progressStore, backend: self.backend)

        let styleMask: NSWindow.StyleMask = launchConfig.isKioskMode
            ? [.borderless]
            : [.titled, .closable, .miniaturizable, .resizable]
        let initialRect = launchConfig.isKioskMode
            ? (NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            : NSRect(x: 120, y: 120, width: 1180, height: 760)
        let window = KioskWindow(contentRect: initialRect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = launchConfig.isKioskMode ? "XiaoyaLauncher" : "XiaoyaLauncher (Dev)"
        window.minSize = NSSize(width: 900, height: 600)
        window.collectionBehavior = [.fullScreenNone]
        super.init(window: window)
        if persistentDatabaseError == nil {
            XiaoyaOSKernel.shared.growth.attachGrowthStore(GRDBGrowthStore(database: database))
        }
        window.onInteraction = { [weak self] event in self?.recordDesktopInteraction(event) }

        self.kioskController = KioskController(
            isKioskMode: launchConfig.isKioskMode,
            primaryWindow: window,
            onSuspend: { [weak self] reason in
                Task { @MainActor in
                    guard let self else { return }
                    if reason == .screenLocked { XiaoyaOSKernel.shared.focus.companion.stop() }
                    let effects = await self.coordinator.handle(.sessionSuspended(reason: reason))
                    self.apply(effects: effects)
                }
            },
            onResume: { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    let effects = await self.coordinator.handle(.sessionResumed)
                    self.apply(effects: effects)
                    if self.nativeDockReturnPending { self.returnFromNativeDockApp() }
                }
            }
        )

        configureLayout()
        bootstrapRuntime(layout: launchConfig.assetsLayout, preloaded: launchConfig.loadedRegistry)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func start() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        kioskController.activate()
        startBackgroundSyncLoop()
        startPlatformDesktopSync()
        startPlatformAppSync()

        Task { @MainActor in
            if let dbErr = persistentDatabaseError {
                let failure = RecoveryFailure(
                    code: "DATABASE_OPEN_FAILED",
                    summary: "本地学习数据库无法打开（\(dbErr)），为防止学习进度丢失已暂停进入桌面，请联系家长检查磁盘空间与目录权限。",
                    occurredAt: Date(),
                    canRetry: false
                )
                let effects = await coordinator.handle(.enterRecoveryMode(failure: failure))
                apply(effects: effects)
                return
            }
            if startInRecoveryMode {
                let failure = RecoveryFailure(
                    code: "SUPERVISOR_RECOVERY_MODE",
                    summary: "XiaoyaSupervisor 检测到多次异常退出，已切换至原生恢复界面等待家长处理。",
                    occurredAt: Date(),
                    canRetry: true
                )
                let effects = await coordinator.handle(.enterRecoveryMode(failure: failure))
                apply(effects: effects)
                return
            }
            let effects = await coordinator.handle(.appDidFinishLaunching)
            apply(effects: effects)
        }
    }

    private static func resolveAdminPolicyStore(arguments: [String]) -> AdminPolicyStore {
        #if DEBUG
        if let idx = arguments.firstIndex(of: "--admin-dir"),
           idx + 1 < arguments.count {
            let dir = URL(fileURLWithPath: arguments[idx + 1], isDirectory: true)
            return AdminPolicyStore(adminDirectory: dir)
        }
        #endif
        return AdminPolicyStore()
    }

    func closeLearningTools() {
        examCropTool.stop()
        nativeDock.stopTracking()
    }

    private static func resolveBundledAssetsLayout(arguments: [String]) -> BundledAssetsLayout {
        #if DEBUG
        if let idx = arguments.firstIndex(of: "--assets-root"),
           idx + 1 < arguments.count {
            let root = URL(fileURLWithPath: arguments[idx + 1], isDirectory: true)
            return BundledAssetsLayout(
                launcherRoot: root.appendingPathComponent("Launcher", isDirectory: true),
                appsRoot: root.appendingPathComponent("Apps", isDirectory: true),
                defaultPolicyURL: root.deletingLastPathComponent().appendingPathComponent("DefaultPolicy.json")
            )
        }
        #endif
        let resURL = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let bundled = resURL.appendingPathComponent("BundledWeb", isDirectory: true)
        return BundledAssetsLayout(
            launcherRoot: bundled.appendingPathComponent("Launcher", isDirectory: true),
            appsRoot: bundled.appendingPathComponent("Apps", isDirectory: true),
            defaultPolicyURL: resURL.appendingPathComponent("DefaultPolicy.json")
        )
    }

    private func configureLayout() {
        guard let window else { return }
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = contentHost

        webContainerArea.translatesAutoresizingMaskIntoConstraints = false
        webContainerArea.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWebContainerAreaFrameChanged),
            name: NSView.frameDidChangeNotification,
            object: webContainerArea
        )
        bootOverlay.font = .systemFont(ofSize: 18, weight: .medium)
        bootOverlay.alignment = .center
        bootOverlay.translatesAutoresizingMaskIntoConstraints = false

        simulatedAppWindow.translatesAutoresizingMaskIntoConstraints = true
        simulatedAppWindow.isHidden = true
        simulatedAppWindow.model.canMinimize = isGlassPreview
        simulatedAppWindow.onCloseRequested = { [weak self] in
            self?.handleCloseAppWindow()
        }
        simulatedAppWindow.onMinimizeRequested = { [weak self] in
            self?.handleMinimizeAppWindow()
        }
        simulatedAppWindow.onReloadRequested = { [weak self] in
            self?.handleReloadAppWindow()
        }

        contentHost.addSubview(webContainerArea)
        contentHost.addSubview(bootOverlay)
        mountFill(desktopFocusOverlay, inside: webContainerArea)
        webContainerArea.addSubview(simulatedAppWindow, positioned: .above, relativeTo: desktopFocusOverlay)

        NSLayoutConstraint.activate([
            webContainerArea.topAnchor.constraint(equalTo: contentHost.topAnchor),
            webContainerArea.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            webContainerArea.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            webContainerArea.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),

            bootOverlay.centerXAnchor.constraint(equalTo: webContainerArea.centerXAnchor),
            bootOverlay.centerYAnchor.constraint(equalTo: webContainerArea.centerYAnchor)
        ])
    }

    private func bootstrapRuntime(layout: BundledAssetsLayout, preloaded: LoadedRegistryBundle?) {
        var appRoots: [String: URL] = [:]
        if let loaded = preloaded ?? (try? BundledRegistryLoader.load(
            layout: layout,
            adminStore: adminStore,
            installedAppManager: installedAppManager
        )) {
            self.registry = loaded.registry
            self.bundledAppIds = loaded.bundledAppIds
            self.installedAppIds = loaded.installedAppIds
            self.discoveredApps = loaded.discoveredApps
            self.effectivePolicy = loaded.policy
            self.policySource = loaded.policySource
            self.policyDiagnostic = loaded.policyDiagnostic
            appRoots = loaded.appRootsById
            if let diag = loaded.policyDiagnostic {
                NSLog("[XiaoyaLauncher][POLICY_FAIL_CLOSED] %@", diag)
            }
        }

        let server = buildAssetServer(layout: layout, appRoots: appRoots)
        self.schemeHandler = XiaoyaSchemeHandler(server: server)
        self.loopbackServer = LoopbackAppServer(assetServer: server)

        if let fileDesktopStore {
            platformDesktopSync = PlatformDesktopSync(
                pairing: platformPairingClient,
                rootDirectory: fileDesktopStore.rootDirectory,
                onChange: { [weak self] in
                    await self?.dispatchPlatformDesktopChanged()
                },
                onRemoteCommand: { command in
                    await MainActor.run {
                        XiaoyaOSKernel.shared.handleRemoteCommand(command)
                    }
                },
                onGrowthScopeChanged: { scope in
                    await MainActor.run {
                        XiaoyaOSKernel.shared.handleGrowthScopeChanged(scope)
                    }
                }
            )
        }

        let service = LauncherBridgeService(
            registry: self.registry,
            store: self.progressStore,
            backend: self.backend,
            syncCoordinator: self.syncCoordinator,
            documentStore: self.documentStore,
            desktopStore: self.desktopStore,
            platformDesktopSync: platformDesktopSync,
            platformPairing: platformPairingClient,
            studyProgressDidChange: { local, confirmedReward in
                if local {
                    await MainActor.run { XiaoyaOSKernel.shared.growth.consumeLocalStudyRewards() }
                }
                if confirmedReward {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                }
            },
            wallpaperPicker: { [weak self] in
                guard let self else { return nil }
                return try await self.presentWallpaperPicker()
            },
            nativeDockHandler: { [weak self] command in
                guard let self else { return .object(["available": .bool(false)]) }
                return try await self.performNativeDockCommand(command)
            },
            petStateProvider: {
                await MainActor.run {
                    DabingPetEventBus.shared.currentStateSnapshot()
                }
            },
            growthSummaryProvider: {
                await MainActor.run {
                    XiaoyaOSKernel.shared.growthSummaryJSON()
                }
            },
            focusStateProvider: {
                await MainActor.run {
                    XiaoyaOSKernel.shared.focusStateJSON()
                }
            }
        )
        self.bridgeService = service
        self.router = BridgeRouter(
            coordinator: self.coordinator,
            registry: self.registry,
            delegate: service
        )
    }

    private func buildAssetServer(layout: BundledAssetsLayout, appRoots: [String: URL]) -> SchemeAssetServer {
        let tracker = self.activeAppTracker
        let resolver = StaticAssetRootResolver(
            homeRoot: layout.launcherRoot,
            appRootsById: appRoots,
            isAppAllowed: { tracker.isAppAllowed($0) }
        )
        let connectOriginsByAppId = Dictionary(
            uniqueKeysWithValues: registry.enabledApps.map { ($0.manifest.id, $0.effectiveConnectOrigins) }
        )
        return SchemeAssetServer(
            resolver: resolver,
            iconRootsById: appRoots,
            wallpapersRoot: fileDesktopStore?.wallpapersDirectory,
            connectOriginsByAppId: connectOriginsByAppId
        )
    }

    private func stopRunningInstances(forAppId appId: String) {
        let matchingWidgetIds = embeddedAppIds.compactMap { $0.value == appId ? $0.key : nil }
        let epochs = matchingWidgetIds.compactMap { embeddedEpochs[$0] }
        for widgetId in matchingWidgetIds {
            if let container = embeddedContainers.removeValue(forKey: widgetId) {
                container.teardown()
            }
            if let hostView = embeddedHostViews.removeValue(forKey: widgetId) {
                hostView.removeFromSuperview()
            }
            embeddedEpochs.removeValue(forKey: widgetId)
            embeddedFrames.removeValue(forKey: widgetId)
            embeddedAppIds.removeValue(forKey: widgetId)
            if expandedWidgetId == widgetId {
                expandedWidgetId = nil
                hideSimulatedAppWindow(clearSession: true)
                setHomeSurfaceHidden(false)
            }
        }
        activeAppTracker.setEmbeddedAppIds(Set(embeddedAppIds.values))
        loopbackServer?.stop(appId: appId)
        if !epochs.isEmpty {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let effects = await coordinator.handle(.clearDesktopActivity(epochs: epochs))
                apply(effects: effects)
            }
        }
    }

    private func verifyParentGrantOrDismiss(_ grant: ParentAuthGrant) async -> Bool {
        let result = await coordinator.authorizeParentAction(grantId: grant.grantId)
        if !result.effects.isEmpty {
            apply(effects: result.effects)
        }
        return result.allowed
    }

    private func scheduleParentGrantExpiry(for grant: ParentAuthGrant) {
        parentGrantExpiryTask?.cancel()
        let remaining = max(0, grant.expiresAt.timeIntervalSinceNow)
        let grantId = grant.grantId
        parentGrantExpiryTask = Task { @MainActor [weak self] in
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining + 0.05))
            }
            guard let self, !Task.isCancelled else { return }
            let effects = await self.coordinator.handle(.parentGrantExpired(grantId: grantId))
            if !effects.isEmpty {
                self.apply(effects: effects)
            }
        }
    }

    @discardableResult
    private func reloadInstalledAppsRuntime(
        reopenParentConsole grant: ParentAuthGrant? = nil,
        notice: String? = nil
    ) async -> Bool {
        do {
            let loaded = try BundledRegistryLoader.load(
                layout: assetsLayout,
                adminStore: adminStore,
                installedAppManager: installedAppManager
            )
            self.registry = loaded.registry
            self.bundledAppIds = loaded.bundledAppIds
            self.installedAppIds = loaded.installedAppIds
            self.discoveredApps = loaded.discoveredApps
            self.effectivePolicy = loaded.policy
            self.policySource = loaded.policySource
            self.policyDiagnostic = loaded.policyDiagnostic

            let updatedServer = buildAssetServer(layout: assetsLayout, appRoots: loaded.appRootsById)
            schemeHandler.updateServer(updatedServer)
            loopbackServer.updateAssetServer(updatedServer)
            await bridgeService.updateRegistry(loaded.registry)
            await router.updateRegistry(loaded.registry)
            glassDesktopViewModel?.apps = discoveredApps

            dispatchStatusChangedToHome()
            if let grant {
                guard await coordinator.validateParentGrant(grantId: grant.grantId) else { return true }
                if let vm = activeParentCenterVM, vm.grant.grantId == grant.grantId {
                    vm.update(
                        managedApps: buildManagedAppRows(),
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice,
                        isError: false
                    )
                }
            } else if let vm = activeParentCenterVM,
                      await coordinator.validateParentGrant(grantId: vm.grant.grantId) {
                vm.update(
                    managedApps: buildManagedAppRows(),
                    diagnostics: buildSystemDiagnostics(),
                    notice: notice,
                    isError: false
                )
            }
            return true
        } catch {
            if let grant, !(await coordinator.validateParentGrant(grantId: grant.grantId)) {
                return false
            }
            if let vm = activeParentCenterVM,
               grant == nil || vm.grant.grantId == grant?.grantId {
                vm.update(
                    managedApps: buildManagedAppRows(),
                    diagnostics: buildSystemDiagnostics(),
                    notice: "重载应用目录失败：\(error.localizedDescription)",
                    isError: true
                )
            }
            return false
        }
    }

    private func buildSystemDiagnostics() -> ParentSystemDiagnostics {
        let hasAdminPin = adminStore.loadParentAuthRecord() != nil
        let endpoints = loopbackServer.activeEndpointsSnapshot()
            .sorted { $0.key < $1.key }
            .map { (appId: $0.key, port: $0.value) }
        return ParentSystemDiagnostics(
            runModeText: "\(isKioskMode ? "Kiosk 全屏学习模式" : "Dev 普通窗口模式")\(isSupervised ? "（受监督）" : "")",
            policySourceText: policySource.rawValue,
            pinStatusText: hasAdminPin
                ? "已配置管理员 PBKDF2 凭证"
                : (isDevFeaturesEnabled ? "未配置（Dev 模式调试 PIN: 2468）" : "未配置（需管理员初始化）"),
            launchAgentStatusText: launchAgentManager.status().rawValue,
            screenCount: NSScreen.screens.count,
            guiSessionId: "\(GuiSessionIdentifier.currentSessionId())",
            policyDiagnostic: policyDiagnostic,
            registrationDiagnostics: registry.diagnostics.map { "[\($0.code)] \($0.appId ?? "-")：\($0.message)" },
            desktopDiagnostic: fileDesktopStore?.latestRecoveryDiagnosticSnapshot(),
            loopbackEndpoints: endpoints
        )
    }

    private func buildManagedAppRows() -> [ManagedAppRowModel] {
        let ports = loopbackServer.activeEndpointsSnapshot()
        return discoveredApps.map { entry in
            let id = entry.id
            let sourceLabel: String
            if entry.isInstalled && entry.isBundled {
                sourceLabel = "已升级覆盖内置"
            } else if entry.isInstalled {
                sourceLabel = "已安装"
            } else {
                sourceLabel = "系统内置"
            }
            let widgetSizeSummary: String? = entry.manifest.desktopWidget.flatMap { spec in
                guard spec.enabled else { return nil }
                return "默认 \(spec.defaultColSpan)×\(spec.defaultRowSpan)（最小 \(spec.minColSpan)×\(spec.minRowSpan)）"
            }
            return ManagedAppRowModel(
                id: id,
                name: entry.manifest.name,
                version: entry.manifest.version,
                category: entry.manifest.category,
                iconFileURL: entry.iconFileURL,
                sourceLabel: sourceLabel,
                isEnabled: entry.isEnabled,
                isInstalled: entry.isInstalled,
                isBundled: entry.isBundled,
                hasRollback: installedAppManager.hasRollback(appId: id),
                supportsDesktopWidgetManifest: entry.manifest.desktopWidget?.enabled == true,
                allowDesktopWidget: entry.allowDesktopWidget,
                capabilities: entry.effectiveCapabilities.sorted { $0.rawValue < $1.rawValue },
                connectOrigins: entry.effectiveConnectOrigins,
                loopbackPort: ports[id],
                widgetSizeSummary: widgetSizeSummary
            )
        }
    }

    private func handleToggleAppPolicy(appId: String, enabled: Bool?, allowDesktopWidget: Bool?, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            guard let entry = self.discoveredApps.first(where: { $0.id == appId }) else { return }
            let existingRule = self.effectivePolicy.apps[appId]
            let nextEnabled = enabled ?? (existingRule?.enabled ?? entry.isEnabled)
            let nextWidget = allowDesktopWidget ?? (existingRule?.allowDesktopWidget ?? entry.allowDesktopWidget)
            let updatedRule = AppPolicyRule(
                enabled: nextEnabled,
                minVersion: existingRule?.minVersion,
                allowedCapabilities: existingRule?.allowedCapabilities ?? entry.manifest.capabilities,
                allowDesktopWidget: nextWidget,
                allowedConnectOrigins: existingRule?.allowedConnectOrigins ?? entry.manifest.connectOrigins
            )
            do {
                try self.installedAppManager.setPolicyOverride(appId: appId, rule: updatedRule)
                if !nextEnabled || !nextWidget {
                    self.stopRunningInstances(forAppId: appId)
                }
                let statusDesc = nextEnabled
                    ? (nextWidget ? "已启用并允许桌面实时运行" : "已启用（仅全屏打开）")
                    : "已停用（已从儿童端隐藏）"
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "「\(entry.manifest.name)」\(statusDesc)"
                )
            } catch {
                self.activeParentCenterVM?.update(
                    managedApps: self.buildManagedAppRows(),
                    diagnostics: self.buildSystemDiagnostics(),
                    notice: "更新策略失败：\(error.localizedDescription)",
                    isError: true
                )
            }
        }
    }

    private func inspectAndInstallPackage(at selectedURL: URL, cleanupSourceAfter: Bool = false, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            defer {
                if cleanupSourceAfter {
                    try? FileManager.default.removeItem(at: selectedURL)
                }
            }
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            guard !self.appInstallInProgress else {
                _ = self.presentAlert(title: "正在安装应用，请稍后再试", message: "")
                return
            }
            self.appInstallInProgress = true
            defer { self.appInstallInProgress = false }

            let inspection: StagedAppInspection
            do {
                inspection = try self.installedAppManager.inspectPackage(
                    at: selectedURL,
                    existingAppLookup: { [weak self] id in self?.registry.app(id: id) }
                )
            } catch {
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                _ = self.presentAlert(
                    title: "应用包校验未通过",
                    message: error.localizedDescription,
                    style: .warning
                )
                return
            }

            let m = inspection.manifest
            let actionDesc: String
            switch inspection.changeKind {
            case .freshInstall:
                actionDesc = "新安装（v\(m.version)）"
            case let .upgrade(from):
                actionDesc = "升级版本（v\(from) → v\(m.version)，自动保留学习数据并备份旧版可回滚）"
            case let .reinstallSameVersion(ver):
                actionDesc = "同版本覆盖重装（v\(ver)）"
            case let .downgrade(from):
                actionDesc = "版本回退（v\(from) → v\(m.version)）"
            }

            let capsText = m.capabilities.isEmpty
                ? "无额外敏感权限（仅本地独立运行）"
                : m.capabilities.map(\.rawValue).sorted().joined(separator: "、")
            let originsText = m.connectOrigins.isEmpty
                ? "纯离线运行（无外联域名）"
                : m.connectOrigins.joined(separator: "、")
            let widgetText = (m.desktopWidget?.enabled == true) ? "支持桌面实时运行卡片" : "仅全屏打开"

            var detail = """
            应用名称：\(m.name) (\(m.id))
            变更类型：\(actionDesc)
            文件数量：\(inspection.fileCount) 个（已通过 CSP / 路径安全 / 扩展名白名单校验）
            桌面形态：\(widgetText)
            申请能力：\(capsText)
            外联白名单：\(originsText)
            """
            if !inspection.addedCapabilities.isEmpty {
                let added = inspection.addedCapabilities.map(\.rawValue).sorted().joined(separator: "、")
                detail += "\n⚠ 新增权限：\(added)"
            }
            if !inspection.addedConnectOrigins.isEmpty {
                detail += "\n⚠ 新增外联域名：\(inspection.addedConnectOrigins.joined(separator: "、"))"
            }

            let response = self.presentAlert(
                title: "家长权限审批：确认安装/更新「\(m.name)」？",
                message: detail,
                style: .informational,
                buttons: ["确认安装并生效", "取消"]
            )
            guard response == .alertFirstButtonReturn else {
                self.installedAppManager.discardStaged(inspection)
                return
            }

            // Re-verify parent grant after the modal approval dialog in case it expired during review.
            guard await self.verifyParentGrantOrDismiss(grant) else {
                self.installedAppManager.discardStaged(inspection)
                return
            }

            do {
                self.stopRunningInstances(forAppId: m.id)
                try self.installedAppManager.commitInstall(inspection)
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "已生效：\(m.name) (v\(m.version))，桌面目录已实时刷新。"
                )
            } catch {
                self.installedAppManager.discardStaged(inspection)
                _ = self.presentAlert(title: "安装失败", message: error.localizedDescription, style: .critical)
            }
        }
    }

    private func presentAlert(
        title: String,
        message: String,
        style: NSAlert.Style = .informational,
        buttons: [String] = ["好"]
    ) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        for title in buttons {
            alert.addButton(withTitle: title)
        }
        return alert.runModal()
    }

    private func handleInstallOrUpdateLocalApp(grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let panel = NSOpenPanel()
            panel.title = "选择要安装或更新的小芽应用（目录 / .zip / .xiaoyaapp）"
            panel.message = "支持外部构建好的应用文件夹，或打包好的 .zip / .xiaoyaapp 单文件应用包。"
            panel.prompt = "校验并预览权限"
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            var types: [UTType] = [.folder, .zip]
            if let xiaoyaPkg = UTType(filenameExtension: "xiaoyaapp") {
                types.append(xiaoyaPkg)
            }
            panel.allowedContentTypes = types

            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            self.inspectAndInstallPackage(at: selectedURL, cleanupSourceAfter: false, grant: grant)
        }
    }

    private func handleRollbackInstalledApp(appId: String, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let confirm = self.presentAlert(
                title: "回滚应用「\(appId)」？",
                message: "将切回更新前备份的上一版本，学习数据保持不变。",
                style: .informational,
                buttons: ["确认回滚", "取消"]
            )
            guard confirm == .alertFirstButtonReturn else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            do {
                self.stopRunningInstances(forAppId: appId)
                try self.installedAppManager.rollback(appId: appId)
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "已将 \(appId) 回滚至上一版本，桌面已实时刷新。"
                )
            } catch let AppInstallError.rollbackRequiresApproval(_, addedCaps, addedOrigins) {
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                var detail = "该旧版备份缺少历史授权快照，恢复后需要授予以下权限：\n"
                if !addedCaps.isEmpty {
                    detail += "• 能力：\(addedCaps.map(\.rawValue).sorted().joined(separator: "、"))\n"
                }
                if !addedOrigins.isEmpty {
                    detail += "• 外联：\(addedOrigins.joined(separator: "、"))\n"
                }
                let approve = self.presentAlert(
                    title: "家长权限审批：恢复「\(appId)」旧版权限？",
                    message: detail,
                    style: .warning,
                    buttons: ["批准并完成回滚", "取消"]
                )
                guard approve == .alertFirstButtonReturn else { return }
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                do {
                    try self.installedAppManager.rollback(appId: appId, approveLegacyEscalation: true)
                    await self.reloadInstalledAppsRuntime(
                        reopenParentConsole: grant,
                        notice: "已批准权限并将 \(appId) 回滚至上一版本，桌面已实时刷新。"
                    )
                } catch {
                    _ = self.presentAlert(title: "回滚失败", message: error.localizedDescription, style: .warning)
                }
            } catch {
                _ = self.presentAlert(title: "回滚失败", message: error.localizedDescription, style: .warning)
            }
        }
    }

    private func handleUninstallInstalledApp(appId: String, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let isOverride = self.bundledAppIds.contains(appId)
            let tip = isOverride
                ? "该应用同时存在系统内置版，卸载后将恢复为系统内置版本。"
                : "卸载后桌面将移除该应用入口。"
            let response = self.presentAlert(
                title: "卸载应用「\(appId)」",
                message: "\(tip)\n请选择是否同时清理该应用的本地学习数据（localStorage / IndexedDB / SQLite 文档）：",
                style: .warning,
                buttons: ["仅卸载（保留学习数据）", "彻底卸载并清除数据", "取消"]
            )
            guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            let wipeData = (response == .alertSecondButtonReturn)

            do {
                self.stopRunningInstances(forAppId: appId)
                _ = try self.installedAppManager.uninstall(appId: appId)
                if wipeData {
                    try? await self.documentStore.deleteAppData(appId: appId)
                    try? await self.platformPairingClient.clearStudyProgress(appId: appId)
                    let storeId = AppDataStoreIdentity.uuid(forAppId: appId)
                    try? await WKWebsiteDataStore.remove(forIdentifier: storeId)
                }
                let msg = wipeData
                    ? "已彻底卸载 \(appId) 并清除其本地数据，桌面已实时刷新。"
                    : "已卸载 \(appId)（学习数据已保留），桌面已实时刷新。"
                await self.reloadInstalledAppsRuntime(reopenParentConsole: grant, notice: msg)
            } catch {
                _ = self.presentAlert(title: "卸载失败", message: error.localizedDescription, style: .critical)
            }
        }
    }

    private func startPlatformDesktopSync() {
        guard let sync = platformDesktopSync, persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.attachPlatformSync(sync)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        platformSyncTask?.cancel()
        platformWakeTask?.cancel()
        let currentRegistry = registry
        platformSyncTask = Task {
            await sync.updateAppPolicy(currentRegistry)
            await sync.run(launcherVersion: version)
        }
        platformWakeTask = Task { @MainActor in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                await sync.refreshConnection()
            }
        }
    }

    private func startPlatformAppSync() {
        guard persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.hanzi.attachPairing(platformPairingClient)
        let sync = PlatformAppSync(pairing: platformPairingClient, hostVersion: installedAppManager.hostVersion) { [weak self] deployment, package in
            await self?.applyManagedApp(deployment, package: package)
        }
        platformAppSyncTask?.cancel()
        platformAppSyncTask = Task { await sync.run() }
        platformStudySyncTask?.cancel()
        let pairing = platformPairingClient
        platformStudySyncTask = Task { @MainActor in
            while !Task.isCancelled {
                if await pairing.syncPendingStudyProgress() {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                }
                await pairing.syncPendingHanziLookups()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func applyManagedApp(
        _ deployment: PlatformAppDeployment, package: URL
    ) async -> Result<Void, PlatformAppInstallFailure>? {
        guard !Task.isCancelled, !appInstallInProgress else { return nil }
        appInstallInProgress = true
        defer { appInstallInProgress = false }

        if !installedAppManager.hasCommittedManagedInstallation(
            appId: deployment.appId, version: deployment.version, deploymentId: deployment.deploymentId
        ) {
            let inspection: StagedAppInspection
            do {
                inspection = try installedAppManager.inspectPackage(at: package, existingAppLookup: { id in
                    self.registry.app(id: id)
                })
            } catch {
                return .failure(.invalidPackage)
            }
            defer { installedAppManager.discardStaged(inspection) }
            guard inspection.manifest.id == deployment.appId,
                  inspection.manifest.version == deployment.version else { return .failure(.packageMismatch) }
            if case .downgrade = inspection.changeKind { return .failure(.downgradeDenied) }
            if let installed = installedAppManager.installedVersion(appId: deployment.appId).flatMap(SemVer.init(parsing:)),
               let requested = SemVer(parsing: deployment.version), installed > requested {
                return .failure(.downgradeDenied)
            }
            guard !Task.isCancelled else { return nil }
            do {
                stopRunningInstances(forAppId: deployment.appId)
                try installedAppManager.commitInstall(inspection, managedInstallId: deployment.deploymentId)
            } catch {
                return .failure(.installFailed)
            }
        }

        let reloaded = await reloadInstalledAppsRuntime(
            notice: "后台已安装 \(deployment.appId) v\(deployment.version)。"
        )
        guard reloaded, registry.app(id: deployment.appId)?.manifest.version == deployment.version else {
            return .failure(.runtimeReloadFailed)
        }
        return .success(())
    }

    private func dispatchPlatformDesktopChanged() {
        if isGlassPreview {
            Task { @MainActor [weak self] in
                await self?.loadGlassDesktopLayout()
                self?.dispatchStatusChangedToHome()
            }
            return
        }
        dispatchStatusChangedToHome()
        guard let webView = homeContainer?.webView, !webView.isHidden else { return }
        BridgeGateway.dispatchHostEvent(to: webView, payload: ["type": "desktop.changed"])
    }

    private func startBackgroundSyncLoop() {
        syncLoopTask?.cancel()
        syncLoopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled else { break }
                let drain = await self.syncCoordinator.drainReadyEvents()
                await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                if !drain.ackedEventIds.isEmpty || !drain.quarantinedEventIds.isEmpty {
                    self.dispatchStatusChangedToHome()
                }
            }
        }
    }

    private func dispatchStatusChangedToHome(epoch: UInt64? = nil) {
        if isGlassPreview {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let payload = await self.bridgeService.launcherStatusPayload()
                self.glassDesktopViewModel?.applyStatusPayload(payload)
            }
            return
        }
        guard let homeWebView = homeContainer?.webView else { return }
        Task { @MainActor [weak self, weak homeWebView] in
            guard let self, let homeWebView else { return }
            let health = await self.backend.checkHealth()
            let isPaired = await self.platformDesktopSync?.hasActiveBinding() ?? false
            let isPlatformOnline = await self.platformDesktopSync?.isConnectedToPlatform() ?? false
            let effectiveOnline = isPaired ? (health == .online && isPlatformOnline) : (health == .online)
            let pending = (try? await self.progressStore.pendingOutboxCount()) ?? 0
            // The page follows this event with a Bridge request that requires the active home session.
            guard case let .home(activeEpoch) = await self.coordinator.state,
                  epoch == nil || epoch == activeEpoch,
                  self.homeContainer?.webView === homeWebView,
                  !homeWebView.isHidden else { return }
            BridgeGateway.dispatchHostEvent(
                to: homeWebView,
                payload: [
                    "type": "status.changed",
                    "online": effectiveOnline,
                    "pendingSyncCount": pending
                ]
            )
        }
    }

    private func teardownAllClosingContainers() {
        for (_, container) in closingContainers {
            container.teardown()
        }
        closingContainers.removeAll()
    }

    private func teardownAllEmbeddedContainers() {
        for (_, container) in embeddedContainers {
            container.teardown()
        }
        for (_, hostView) in embeddedHostViews {
            hostView.removeFromSuperview()
        }
        embeddedContainers.removeAll()
        embeddedHostViews.removeAll()
        embeddedEpochs.removeAll()
        embeddedFrames.removeAll()
        embeddedAppIds.removeAll()
        expandedWidgetId = nil
        activeAppTracker.setEmbeddedAppIds([])
    }

    private func makeEmbeddedExpandButton(widgetId: String) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        button.isBordered = false
        button.title = ""
        button.toolTip = "全屏展开"
        button.identifier = NSUserInterfaceItemIdentifier(widgetId)
        button.target = self
        button.action = #selector(handleExpandEmbeddedWidget(_:))
        if let symbol = NSImage(
            systemSymbolName: "arrow.up.left.and.arrow.down.right",
            accessibilityDescription: "全屏展开"
        )?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) {
            button.image = symbol
            button.imagePosition = .imageOnly
        } else {
            button.title = "↗"
            button.font = .systemFont(ofSize: 13, weight: .semibold)
        }
        button.contentTintColor = NSColor.labelColor.withAlphaComponent(0.88)
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.layer?.cornerRadius = 15
        button.translatesAutoresizingMaskIntoConstraints = true
        return button
    }

    @objc private func handleExpandEmbeddedWidget(_ sender: NSButton) {
        guard let widgetId = sender.identifier?.rawValue, !widgetId.isEmpty else { return }
        Task { @MainActor in
            let res = await coordinator.handle(.expandEmbeddedWidget(widgetId: widgetId))
            apply(effects: res)
        }
    }

    private func nsRect(for frame: EmbeddedWidgetFrame) -> NSRect {
        let areaHeight = webContainerArea.bounds.height
        return NSRect(
            x: CGFloat(frame.x),
            y: areaHeight - CGFloat(frame.y + frame.height),
            width: CGFloat(frame.width),
            height: CGFloat(frame.height)
        )
    }

    private func applyEmbeddedFrame(widgetId: String, visible: Bool) {
        guard expandedWidgetId != widgetId,
              let hostView = embeddedHostViews[widgetId],
              let frame = embeddedFrames[widgetId] else { return }
        hostView.autoresizingMask = []
        let targetRect = nsRect(for: frame)
        hostView.frame = targetRect
        hostView.layer?.cornerRadius = CGFloat(frame.cornerRadius)
        hostView.layer?.masksToBounds = true
        hostView.setGlassBackdropEnabled(true, cornerRadius: CGFloat(frame.cornerRadius))
        let hasUsableSize = frame.width >= 24 && frame.height >= 24
        let isForegroundAppBlocking = isForegroundAppWindowVisible
        let hidden = !visible || !hasUsableSize || isForegroundAppBlocking
        hostView.isHidden = hidden
        hostView.setHoverRevealEnabled(!hidden)
    }

    private func recordDesktopInteraction(_ event: NSEvent) {
        guard isHomeSurfaceVisible, let window else { return }
        let widget = embeddedHostViews.first { _, hostView in
            guard !hostView.isHidden else { return false }
            if event.type == .keyDown {
                return (window.firstResponder as? NSView)?.isDescendant(of: hostView) == true
            }
            return hostView.bounds.contains(hostView.convert(event.locationInWindow, from: nil))
        }
        guard let widget, let epoch = embeddedEpochs[widget.key], epoch != lastDesktopInteractionEpoch else { return }
        lastDesktopInteractionEpoch = epoch
        Task { @MainActor [weak self] in
            guard let self else { return }
            let effects = await coordinator.handle(.embeddedWidgetInteracted(epoch: epoch))
            apply(effects: effects)
        }
    }

    private func applyDesktopFocus(target: DesktopFocusTarget?, revision: UInt64) {
        guard revision > latestDesktopFocusRevision else { return }
        latestDesktopFocusRevision = revision
        let onDesktop = isHomeSurfaceVisible && !isForegroundAppWindowVisible
        guard onDesktop, let target, embeddedHostViews[target.widgetId]?.isHidden == false else {
            desktopFocusOverlay.show(aperture: nil, cornerRadius: 0, animated: onDesktop)
            return
        }
        let frame = target.frame
        desktopFocusOverlay.show(
            aperture: CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height),
            cornerRadius: frame.cornerRadius
        )
    }

    private func resolveControlledAppTarget(
        appId: String,
        entryURL: URL,
        capabilities: Set<Capability>
    ) -> (policy: NavigationPolicyConfig, loadURL: URL, authCookie: HTTPCookie?) {
        if let endpoint = try? loopbackServer.ensureEndpoint(forAppId: appId),
           let cookie = endpoint.makeHTTPCookie() {
            let path = entryURL.path.isEmpty ? "/index.html" : entryURL.path
            return (
                policy: .controlledAppLoopback(
                    appId: appId,
                    port: endpoint.port,
                    allowedMediaCaptureCapabilities: capabilities
                ),
                loadURL: endpoint.entryURL(path: path),
                authCookie: cookie
            )
        }
        return (
            policy: .controlledApp(appId: appId, allowedMediaCaptureCapabilities: capabilities),
            loadURL: entryURL,
            authCookie: nil
        )
    }

    private func loadWebView(_ webView: WKWebView, url: URL, authCookie: HTTPCookie?) {
        if let authCookie {
            Task { @MainActor [weak webView] in
                guard let webView else { return }
                await webView.configuration.websiteDataStore.httpCookieStore.setCookie(authCookie)
                guard webView.superview != nil else { return }
                webView.load(URLRequest(url: url))
            }
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    private func setAllEmbeddedContainersVisible(_ visible: Bool) {
        for widgetId in embeddedContainers.keys {
            applyEmbeddedFrame(widgetId: widgetId, visible: visible)
        }
    }

    private func apply(effects: [CoordinatorEffect]) {
        for effect in effects {
            switch effect {
            case .mountNativeBootScreen:
                removeRecoveryScreen()
                hideSimulatedAppWindow(clearSession: true)
                bootOverlay.isHidden = false
                bootOverlay.stringValue = "正在启动小芽学习桌面…"

            case let .loadHomeWebView(epoch, url):
                if homeContainer != nil { Task { await platformDesktopSync?.homeClosed() } }
                homeContainer?.teardown()
                homeContainer = nil
                glassPreviewHostingView?.removeFromSuperview()
                glassPreviewHostingView = nil
                hideSimulatedAppWindow(clearSession: true)
                if isGlassPreview {
                    let vm = glassDesktopViewModel ?? NativeDesktopViewModel(
                        apps: discoveredApps,
                        wallpapersDirectory: fileDesktopStore?.wallpapersDirectory,
                        stagedWallpapersDirectory: fileDesktopStore?.stagedWallpapersDirectory
                    )
                    vm.apps = discoveredApps
                    glassDesktopViewModel = vm
                    let hosting = NSHostingView(rootView: makeGlassPreviewRootView(viewModel: vm))
                    glassPreviewHostingView = hosting
                    mountFill(hosting, inside: webContainerArea, positioned: .below)
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        await self.loadGlassDesktopLayout()
                        self.dispatchStatusChangedToHome()
                        let res = await self.coordinator.handle(.homeReady(epoch: epoch))
                        self.apply(effects: res)
                        self.glassDesktopViewModel?.requestEmbeddedSync()
                    }
                    break
                }
                let container = WebContainerFactory.makeContainer(
                    policy: .launcherHome(),
                    epoch: epoch,
                    schemeHandler: schemeHandler,
                    router: router,
                    isDevMode: isDevFeaturesEnabled,
                    onEffects: { [weak self] eff in self?.apply(effects: eff) },
                    onProcessTerminated: { [weak self] kind, ep in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.webContentTerminated(kind: kind, epoch: ep))
                            self.apply(effects: res)
                        }
                    },
                    onNavigationFailed: { [weak self] _, ep, _ in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.homeBootTimedOut(epoch: ep))
                            self.apply(effects: res)
                        }
                    }
                )
                homeContainer = container
                mountFill(container.webView, inside: webContainerArea, positioned: .below)
                container.webView.isHidden = true
                container.webView.load(URLRequest(url: url))

                bootTimeoutTask?.cancel()
                bootTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(8))
                    guard let self, !Task.isCancelled else { return }
                    let res = await self.coordinator.handle(.homeBootTimedOut(epoch: epoch))
                    self.apply(effects: res)
                }

            case .notifySupervisorReady:
                bootTimeoutTask?.cancel()
                bootOverlay.isHidden = true
                removeRecoveryScreen()
                setHomeSurfaceHidden(false)
                let launchToken = ProcessInfo.processInfo.environment[XiaoyaSupervisorConstants.launchTokenEnvKey] ?? ""
                if isSupervised || launchAgentManager.status() == .enabled {
                    let client = self.supervisorClient
                    Task {
                        _ = await client.reportLauncherReady(launchToken: launchToken)
                    }
                }

            case let .refreshHomeStatus(epoch):
                dispatchStatusChangedToHome(epoch: epoch)
                dispatchPlatformDesktopChanged()

            case let .mountAppWebView(session, entryURL):
                appContainer?.teardown()
                appContainer = nil
                appContainerEpoch = session.epoch
                activeAppTracker.setActiveAppId(session.appId)
                setAllEmbeddedContainersVisible(false)
                let registered = registry.app(id: session.appId)
                let resolvedTarget: (policy: NavigationPolicyConfig, loadURL: URL, authCookie: HTTPCookie?) = {
                    switch session.containerKind {
                    case .controlledApp:
                        return resolveControlledAppTarget(
                            appId: session.appId,
                            entryURL: entryURL,
                            capabilities: registered?.effectiveCapabilities ?? []
                        )
                    case .thirdPartyWeb:
                        return (
                            policy: .thirdPartyWeb(
                                allowedOrigins: registered?.allowedOrigins ?? [],
                                allowPathPrefixes: registered?.allowPathPrefixes
                            ),
                            loadURL: entryURL,
                            authCookie: nil
                        )
                    case .launcherHome:
                        return (policy: .launcherHome(), loadURL: entryURL, authCookie: nil)
                    }
                }()

                let container = WebContainerFactory.makeContainer(
                    policy: resolvedTarget.policy,
                    epoch: session.epoch,
                    schemeHandler: schemeHandler,
                    router: router,
                    isDevMode: isDevFeaturesEnabled,
                    onEffects: { [weak self] eff in self?.apply(effects: eff) },
                    onProcessTerminated: { [weak self] kind, ep in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.webContentTerminated(kind: kind, epoch: ep))
                            self.apply(effects: res)
                        }
                    },
                    onNavigationFailed: { [weak self] _, ep, reason in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.appLoadFailed(epoch: ep, reason: reason))
                            self.apply(effects: res)
                        }
                    },
                    onThirdPartyFinished: { [weak self] ep in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.appReady(epoch: ep))
                            self.apply(effects: res)
                        }
                    }
                )
                appContainer = container
                activeAppWindowSession = session
                isAppWindowMinimized = false
                glassDesktopViewModel?.activeAppWindowId = session.appId
                glassDesktopViewModel?.isAppWindowMinimized = false
                if !isGlassPreview {
                    setHomeSurfaceHidden(true)
                }
                let discovered = discoveredApps.first { $0.id == session.appId }
                simulatedAppWindow.configure(
                    appId: session.appId,
                    title: registered?.manifest.name ?? session.appId,
                    iconURL: discovered?.iconFileURL,
                    spec: registered?.manifest.window,
                    stageBounds: webContainerArea.bounds
                )
                simulatedAppWindow.mountContentView(container.webView)
                simulatedAppWindow.alphaValue = 0
                simulatedAppWindow.isHidden = false
                webContainerArea.addSubview(simulatedAppWindow, positioned: .above, relativeTo: desktopFocusOverlay)
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    simulatedAppWindow.animator().alphaValue = 1
                }
                loadWebView(container.webView, url: resolvedTarget.loadURL, authCookie: resolvedTarget.authCookie)

            case let .mountEmbeddedAppWebView(widgetId, session, entryURL, frame, visible):
                if let old = embeddedContainers.removeValue(forKey: widgetId) {
                    old.teardown()
                }
                if let oldHost = embeddedHostViews.removeValue(forKey: widgetId) {
                    oldHost.removeFromSuperview()
                }
                lastEmbeddedVisible = visible
                embeddedEpochs[widgetId] = session.epoch
                embeddedFrames[widgetId] = frame
                embeddedAppIds[widgetId] = session.appId
                activeAppTracker.setEmbeddedAppIds(Set(embeddedAppIds.values))

                let embeddedCaps = registry.app(id: session.appId)?.effectiveCapabilities ?? []
                let embeddedTarget = resolveControlledAppTarget(
                    appId: session.appId,
                    entryURL: entryURL,
                    capabilities: embeddedCaps
                )
                let container = WebContainerFactory.makeContainer(
                    policy: embeddedTarget.policy,
                    epoch: session.epoch,
                    schemeHandler: schemeHandler,
                    router: router,
                    isDevMode: isDevFeaturesEnabled,
                    initialDisplayMode: .widget,
                    initialCornerRadius: frame.cornerRadius,
                    onEffects: { [weak self] eff in self?.apply(effects: eff) },
                    onProcessTerminated: { [weak self] kind, ep in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.webContentTerminated(kind: kind, epoch: ep))
                            self.apply(effects: res)
                        }
                    },
                    onNavigationFailed: { [weak self] _, ep, _ in
                        Task { @MainActor in
                            guard let self else { return }
                            let res = await self.coordinator.handle(.webContentTerminated(kind: .controlledApp, epoch: ep))
                            self.apply(effects: res)
                        }
                    }
                )
                embeddedContainers[widgetId] = container
                let expandBtn = makeEmbeddedExpandButton(widgetId: widgetId)
                let hostView = EmbeddedWidgetHostView(webView: container.webView, expandButton: expandBtn)
                embeddedHostViews[widgetId] = hostView
                webContainerArea.addSubview(hostView, positioned: .below, relativeTo: desktopFocusOverlay)
                applyEmbeddedFrame(widgetId: widgetId, visible: visible)
                loadWebView(container.webView, url: embeddedTarget.loadURL, authCookie: embeddedTarget.authCookie)

            case let .updateEmbeddedAppWebViewFrame(widgetId, frame, visible):
                lastEmbeddedVisible = visible
                embeddedFrames[widgetId] = frame
                applyEmbeddedFrame(widgetId: widgetId, visible: visible)

            case let .updateDesktopFocus(target, revision):
                applyDesktopFocus(target: target, revision: revision)

            case let .promoteEmbeddedWidgetToFullscreen(widgetId, session):
                guard let container = embeddedContainers[widgetId],
                      let hostView = embeddedHostViews[widgetId] else { break }
                expandedWidgetId = widgetId
                activeAppWindowSession = session
                isAppWindowMinimized = false
                glassDesktopViewModel?.activeAppWindowId = session.appId
                glassDesktopViewModel?.isAppWindowMinimized = false
                if !isGlassPreview {
                    setHomeSurfaceHidden(true)
                }
                for (otherId, otherHost) in embeddedHostViews where otherId != widgetId {
                    otherHost.isHidden = true
                    otherHost.setHoverRevealEnabled(false)
                }
                let registered = registry.app(id: session.appId)
                let discovered = discoveredApps.first { $0.id == session.appId }
                simulatedAppWindow.configure(
                    appId: session.appId,
                    title: registered?.manifest.name ?? session.appId,
                    iconURL: discovered?.iconFileURL,
                    spec: registered?.manifest.window,
                    stageBounds: webContainerArea.bounds
                )
                hostView.setHoverRevealEnabled(false)
                hostView.setGlassBackdropEnabled(false, cornerRadius: 0)
                hostView.isHidden = false
                simulatedAppWindow.mountContentView(hostView)
                simulatedAppWindow.alphaValue = 0
                simulatedAppWindow.isHidden = false
                webContainerArea.addSubview(simulatedAppWindow, positioned: .above, relativeTo: desktopFocusOverlay)
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    simulatedAppWindow.animator().alphaValue = 1
                }
                container.webView.evaluateJavaScript(
                    HostDisplayModeScript.updateScriptSource(mode: .fullscreen, cornerRadius: 0),
                    completionHandler: nil
                )

            case let .demoteFullscreenAppToEmbeddedWidget(widgetId, _):
                expandedWidgetId = nil
                hideSimulatedAppWindow(clearSession: true)
                setHomeSurfaceHidden(false)
                if let hostView = embeddedHostViews[widgetId], let frame = embeddedFrames[widgetId] {
                    let targetRect = nsRect(for: frame)
                    let radius = CGFloat(frame.cornerRadius)
                    hostView.removeFromSuperview()
                    webContainerArea.addSubview(hostView, positioned: .below, relativeTo: desktopFocusOverlay)
                    hostView.autoresizingMask = []
                    hostView.setGlassBackdropEnabled(true, cornerRadius: radius)
                    hostView.isHidden = !lastEmbeddedVisible
                    hostView.setHoverRevealEnabled(lastEmbeddedVisible)
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.22
                        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        hostView.animator().frame = targetRect
                        hostView.layer?.cornerRadius = radius
                    }
                }
                for otherId in embeddedContainers.keys where otherId != widgetId {
                    applyEmbeddedFrame(widgetId: otherId, visible: lastEmbeddedVisible)
                }
                glassDesktopViewModel?.requestEmbeddedSync()
                if let container = embeddedContainers[widgetId] {
                    let radius = embeddedFrames[widgetId]?.cornerRadius ?? 22
                    container.webView.evaluateJavaScript(
                        HostDisplayModeScript.updateScriptSource(mode: .widget, cornerRadius: radius),
                        completionHandler: nil
                    )
                }

            case let .sendLifecycleEventToApp(epoch, event):
                let targetWebView: WKWebView? = {
                    if appContainerEpoch == epoch {
                        return appContainer?.webView
                    }
                    if let (widgetId, _) = embeddedEpochs.first(where: { $0.value == epoch }) {
                        return embeddedContainers[widgetId]?.webView
                    }
                    return closingContainers[epoch]?.webView
                }()
                if let webView = targetWebView {
                    let payload: [String: Any]
                    switch event {
                    case let .resume(appSessionId):
                        payload = [
                            "type": "lifecycle.resume",
                            "appSessionId": appSessionId.uuidString
                        ]
                    case let .suspend(appSessionId, reason):
                        payload = [
                            "type": "lifecycle.suspend",
                            "appSessionId": appSessionId.uuidString,
                            "reason": reason
                        ]
                    case let .willClose(appSessionId, deadlineMs):
                        payload = [
                            "type": "lifecycle.willClose",
                            "appSessionId": appSessionId.uuidString,
                            "deadlineMs": deadlineMs
                        ]
                    }
                    BridgeGateway.dispatchHostEvent(to: webView, payload: payload)
                }

            case let .retireAppWebViewAfterGrace(epoch, graceMilliseconds):
                // Immediate 0ms visual switch back to Launcher Home while allowing bounded background flush.
                if appContainerEpoch == epoch, let retiring = appContainer {
                    retiring.webView.isHidden = true
                    closingContainers[epoch] = retiring
                    appContainer = nil
                    appContainerEpoch = nil
                    activeAppTracker.setActiveAppId(nil)
                    hideSimulatedAppWindow(clearSession: true)
                    setHomeSurfaceHidden(false)
                    setAllEmbeddedContainersVisible(lastEmbeddedVisible)
                    glassDesktopViewModel?.requestEmbeddedSync()
                } else if let (widgetId, _) = embeddedEpochs.first(where: { $0.value == epoch }),
                          let retiring = embeddedContainers.removeValue(forKey: widgetId) {
                    embeddedEpochs.removeValue(forKey: widgetId)
                    embeddedFrames.removeValue(forKey: widgetId)
                    embeddedAppIds.removeValue(forKey: widgetId)
                    activeAppTracker.setEmbeddedAppIds(Set(embeddedAppIds.values))
                    retiring.webView.isHidden = true
                    closingContainers[epoch] = retiring
                }

                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(graceMilliseconds))
                    guard let self else { return }
                    let graceEffects = await self.coordinator.handle(.appCloseGraceExpired(epoch: epoch))
                    self.apply(effects: graceEffects)
                    if let expired = self.closingContainers.removeValue(forKey: epoch) {
                        expired.teardown()
                        self.dispatchStatusChangedToHome()
                    }
                }

            case let .destroyAppWebView(epoch):
                if appContainerEpoch == epoch {
                    appContainer?.teardown()
                    appContainer = nil
                    appContainerEpoch = nil
                    activeAppTracker.setActiveAppId(nil)
                    hideSimulatedAppWindow(clearSession: true)
                    setHomeSurfaceHidden(false)
                    setAllEmbeddedContainersVisible(lastEmbeddedVisible)
                    glassDesktopViewModel?.requestEmbeddedSync()
                }
                if let (widgetId, _) = embeddedEpochs.first(where: { $0.value == epoch }) {
                    embeddedEpochs.removeValue(forKey: widgetId)
                    embeddedFrames.removeValue(forKey: widgetId)
                    embeddedAppIds.removeValue(forKey: widgetId)
                    activeAppTracker.setEmbeddedAppIds(Set(embeddedAppIds.values))
                    if let container = embeddedContainers.removeValue(forKey: widgetId) {
                        container.teardown()
                    }
                    if let hostView = embeddedHostViews.removeValue(forKey: widgetId) {
                        hostView.removeFromSuperview()
                    }
                    if expandedWidgetId == widgetId {
                        expandedWidgetId = nil
                        hideSimulatedAppWindow(clearSession: true)
                        setHomeSurfaceHidden(false)
                        setAllEmbeddedContainersVisible(lastEmbeddedVisible)
                        glassDesktopViewModel?.requestEmbeddedSync()
                    }
                }
                if let closing = closingContainers.removeValue(forKey: epoch) {
                    closing.teardown()
                }

            case let .pruneSessionBridgeState(epoch):
                let bridgeRouter = self.router
                Task {
                    await bridgeRouter?.pruneClosedSession(epoch: epoch)
                }

            case .showParentAuthSheet:
                dismissActiveSheet()
                let record = adminStore.loadParentAuthRecord()
                let ttlSeconds = TimeInterval(effectivePolicy.parentGrantTtlSeconds)
                let vc = ParentPinSheetController(
                    verifier: pinVerifier,
                    authRecord: record,
                    allowDevFallback: isDevFeaturesEnabled,
                    onAuthenticated: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        let now = Date()
                        let grant = ParentAuthGrant(
                            issuedAt: now,
                            expiresAt: now.addingTimeInterval(ttlSeconds),
                            guiSessionId: GuiSessionIdentifier.currentSessionId()
                        )
                        Task { @MainActor in
                            let res = await self.coordinator.handle(.parentAuthSucceeded(grant: grant))
                            self.apply(effects: res)
                        }
                    },
                    onCancel: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        Task { @MainActor in
                            let res = await self.coordinator.handle(.parentAuthCancelledOrFailed)
                            self.apply(effects: res)
                        }
                    }
                )
                presentSheet(vc)

            case let .showParentConsole(grant):
                let notice = lastParentNotice
                lastParentNotice = nil
                if let existingVM = activeParentCenterVM, activeSheetWindow != nil {
                    existingVM.update(
                        managedApps: buildManagedAppRows(),
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice
                    )
                    break
                }
                dismissActiveSheet()
                let vm = ParentCenterViewModel(
                    grant: grant,
                    managedApps: buildManagedAppRows(),
                    diagnostics: buildSystemDiagnostics(),
                    noticeText: notice,
                    showDevControls: isDevFeaturesEnabled,
                    installedAppsFolderURL: installedAppManager.installedAppsRoot,
                    feedClient: marketFeedClient,
                    platformPairingClient: platformPairingClient,
                    onInstallOrUpdateLocal: { [weak self] in
                        self?.handleInstallOrUpdateLocalApp(grant: grant)
                    },
                    onInstallDownloadedPackage: { [weak self] tempURL in
                        self?.inspectAndInstallPackage(at: tempURL, cleanupSourceAfter: true, grant: grant)
                    },
                    onToggleAppEnabled: { [weak self] appId, enabled in
                        self?.handleToggleAppPolicy(appId: appId, enabled: enabled, allowDesktopWidget: nil, grant: grant)
                    },
                    onToggleAppDesktopWidget: { [weak self] appId, allowWidget in
                        self?.handleToggleAppPolicy(appId: appId, enabled: nil, allowDesktopWidget: allowWidget, grant: grant)
                    },
                    onRollbackApp: { [weak self] appId in
                        self?.handleRollbackInstalledApp(appId: appId, grant: grant)
                    },
                    onUninstallApp: { [weak self] appId in
                        self?.handleUninstallInstalledApp(appId: appId, grant: grant)
                    },
                    onToggleOffline: { [weak self] in
                        guard let self else { return }
                        Task { @MainActor in
                            let current = await self.backend.checkHealth()
                            let nextHealth: BackendHealth = (current == .online) ? .offline : .online
                            await self.backend.setHealth(nextHealth)
                            if nextHealth == .online {
                                _ = await self.syncCoordinator.drainReadyEvents()
                            }
                            self.dispatchStatusChangedToHome()
                            self.activeParentCenterVM?.update(
                                managedApps: self.buildManagedAppRows(),
                                diagnostics: self.buildSystemDiagnostics(),
                                notice: nextHealth == .online ? "已切换为模拟在线状态" : "已切换为模拟离线状态"
                            )
                        }
                    },
                    onSimulateFailure: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        Task { @MainActor in
                            _ = await self.coordinator.handle(.parentResumeLearningRequested)
                            if let ep = await self.coordinator.currentHomeEpoch() {
                                let r1 = await self.coordinator.handle(.webContentTerminated(kind: .launcherHome, epoch: ep))
                                self.apply(effects: r1)
                                if let ep2 = await self.coordinator.currentHomeEpoch() {
                                    let r2 = await self.coordinator.handle(.webContentTerminated(kind: .launcherHome, epoch: ep2))
                                    self.apply(effects: r2)
                                }
                            }
                        }
                    },
                    onRegisterLaunchAgent: { [weak self] in
                        guard let self else { return }
                        do {
                            try self.launchAgentManager.register()
                            let status = self.launchAgentManager.status()
                            self.activeParentCenterVM?.update(
                                managedApps: self.buildManagedAppRows(),
                                diagnostics: self.buildSystemDiagnostics(),
                                notice: "已请求注册 LaunchAgent，当前状态：\(status.rawValue)"
                            )
                            let client = self.supervisorClient
                            let token = ProcessInfo.processInfo.environment[XiaoyaSupervisorConstants.launchTokenEnvKey] ?? ""
                            Task {
                                _ = await client.reportLauncherReady(launchToken: token)
                            }
                        } catch {
                            self.activeParentCenterVM?.update(
                                managedApps: self.buildManagedAppRows(),
                                diagnostics: self.buildSystemDiagnostics(),
                                notice: "注册失败：\(error.localizedDescription)",
                                isError: true
                            )
                        }
                    },
                    onOpenLoginSettings: { [weak self] in
                        self?.launchAgentManager.openLoginItemsSettings()
                    },
                    onResumeLearning: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        Task { @MainActor in
                            if self.isSupervised || self.launchAgentManager.status() == .enabled {
                                let resumed = await self.supervisorClient.resumeLearning(operationId: UUID().uuidString)
                                if !resumed {
                                    if case let .parentConsole(currentGrant, _) = await self.coordinator.state {
                                        self.lastParentNotice = "监督进程未确认恢复学习模式，请重试或检查管理员暂停状态。"
                                        self.apply(effects: [.showParentConsole(grant: currentGrant)])
                                    }
                                    return
                                }
                            }
                            let res = await self.coordinator.handle(.parentResumeLearningRequested)
                            self.apply(effects: res)
                        }
                    },
                    onExitToDesktop: { [weak self] in
                        guard let self else { return }
                        let opId = UUID()
                        Task { @MainActor in
                            let res = await self.coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
                            self.apply(effects: res)
                        }
                    }
                )
                activeParentCenterVM = vm
                scheduleParentGrantExpiry(for: grant)
                let vc = ParentConsoleSheetController(viewModel: vm)
                presentSheet(vc)

            case .dismissParentUI:
                dismissActiveSheet()

            case let .requestSupervisorMaintenance(operationId):
                let requiresSupervisorAck = isSupervised || (launchAgentManager.status() == .enabled)
                if !requiresSupervisorAck {
                    Task { @MainActor in
                        let res = await self.coordinator.handle(.maintenanceConfirmed(operationId: operationId))
                        self.apply(effects: res)
                    }
                } else {
                    let client = self.supervisorClient
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let outcome = await client.enterMaintenanceWithConfirmation(
                            operationId: operationId.uuidString,
                            reason: "parent_exit"
                        )
                        switch outcome {
                        case .confirmed:
                            let res = await self.coordinator.handle(.maintenanceConfirmed(operationId: operationId))
                            self.apply(effects: res)
                        case let .rejected(code):
                            self.lastParentNotice = "监督进程拒绝进入维护态（\(code)），未退出学习模式。"
                            let res = await self.coordinator.handle(.maintenanceFailedOrUnknown(operationId: operationId, message: code))
                            self.apply(effects: res)
                        case let .unreachableOrUnknown(msg):
                            self.lastParentNotice = "未收到监督进程确认：\(msg)"
                            let res = await self.coordinator.handle(.maintenanceFailedOrUnknown(operationId: operationId, message: msg))
                            self.apply(effects: res)
                        }
                    }
                }

            case .restoreSystemUIAndTerminate:
                syncLoopTask?.cancel()
                platformSyncTask?.cancel()
                platformAppSyncTask?.cancel()
                platformStudySyncTask?.cancel()
                platformWakeTask?.cancel()
                teardownAllEmbeddedContainers()
                teardownAllClosingContainers()
                loopbackServer?.stopAll()
                kioskController.deactivateAndRestore()
                onAuthorizeTermination()
                NSApp.terminate(nil)

            case let .showNativeRecoveryScreen(failure):
                bootTimeoutTask?.cancel()
                bootOverlay.isHidden = true
                homeContainer?.teardown()
                homeContainer = nil
                glassPreviewHostingView?.removeFromSuperview()
                glassPreviewHostingView = nil
                Task { await platformDesktopSync?.homeClosed() }
                appContainer?.teardown()
                appContainer = nil
                appContainerEpoch = nil
                teardownAllEmbeddedContainers()
                teardownAllClosingContainers()
                activeAppTracker.setActiveAppId(nil)
                hideSimulatedAppWindow(clearSession: true)
                mountRecoveryScreen(failure: failure)

            case let .reportDiagnostic(code, message):
                NSLog("[XiaoyaLauncher][%@] %@", code, message)
                if code == "MAINTENANCE_UNCONFIRMED" {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case let .parentConsole(grant, _) = await self.coordinator.state {
                            self.apply(effects: [.showParentConsole(grant: grant)])
                        }
                    }
                }

            case let .petEvent(petEvent):
                DabingPetEventBus.shared.emit(petEvent)

            case let .growthEvent(growthEvent):
                XiaoyaOSKernel.shared.handleExternalGrowthEvent(
                    sourceAppId: growthEvent.sourceAppId,
                    kind: growthEvent.kind,
                    minutes: growthEvent.minutes,
                    energy: growthEvent.energy,
                    stars: growthEvent.stars,
                    note: growthEvent.note,
                    completionId: growthEvent.completionId
                )
            }
        }
    }

    private func mountFill(_ child: NSView, inside parent: NSView, positioned: NSWindow.OrderingMode = .above) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child, positioned: positioned, relativeTo: nil)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    private func mountRecoveryScreen(failure: RecoveryFailure) {
        removeRecoveryScreen()
        let vc = NativeRecoveryViewController(
            failure: failure,
            onRetry: { [weak self] in
                guard let self else { return }
                Task { @MainActor in
                    let res = await self.coordinator.handle(.recoveryRetryRequested)
                    self.apply(effects: res)
                }
            },
            onParentUnlock: { [weak self] in
                guard let self else { return }
                Task { @MainActor in
                    let res = await self.coordinator.handle(.parentUnlockRequested)
                    self.apply(effects: res)
                }
            }
        )
        recoveryController = vc
        mountFill(vc.view, inside: webContainerArea)
    }

    private func removeRecoveryScreen() {
        recoveryController?.view.removeFromSuperview()
        recoveryController = nil
    }

    private func presentWallpaperPicker() async throws -> PickedWallpaperAsset? {
        guard let hostWindow = window, let fileDesktopStore else { return nil }
        let selectedURL: URL? = await withCheckedContinuation { continuation in
            let panel = NSOpenPanel()
            panel.title = "选择学习桌面壁纸"
            panel.message = "支持 JPEG、PNG、WebP 图片（不超过 15 MB，最大 8K 分辨率）"
            panel.prompt = "预览壁纸"
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.allowedContentTypes = [.jpeg, .png, .webP]
            panel.beginSheetModal(for: hostWindow) { response in
                if response == .OK {
                    continuation.resume(returning: panel.url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        guard let selectedURL else { return nil }
        return try await fileDesktopStore.stageWallpaper(from: selectedURL)
    }

    private func presentSheet(_ viewController: NSViewController) {
        guard let hostWindow = window else { return }
        let sheetWindow = NSWindow(contentViewController: viewController)
        sheetWindow.styleMask = [.titled]
        sheetWindow.isOpaque = false
        sheetWindow.backgroundColor = .clear
        activeSheetWindow = sheetWindow
        hostWindow.beginSheet(sheetWindow, completionHandler: nil)
    }

    private func dismissActiveSheet() {
        parentGrantExpiryTask?.cancel()
        parentGrantExpiryTask = nil
        activeParentCenterVM = nil
        guard let hostWindow = window, let sheet = activeSheetWindow else { return }
        hostWindow.endSheet(sheet)
        activeSheetWindow = nil
    }

    private var isForegroundAppWindowVisible: Bool {
        (appContainer != nil && !isAppWindowMinimized) || (expandedWidgetId != nil)
    }

    private func hideSimulatedAppWindow(clearSession: Bool) {
        simulatedAppWindow.isHidden = true
        simulatedAppWindow.alphaValue = 1
        if clearSession {
            simulatedAppWindow.clearMountedContent()
            activeAppWindowSession = nil
            isAppWindowMinimized = false
            glassDesktopViewModel?.activeAppWindowId = nil
            glassDesktopViewModel?.isAppWindowMinimized = false
        }
    }

    private func handleCloseAppWindow() {
        if expandedWidgetId != nil {
            handleBackHome()
            return
        }
        if let appId = activeAppWindowSession?.appId,
           let reg = registry.app(id: appId),
           reg.manifest.window?.confirmOnClose == .whenActive {
            let buttons = isGlassPreview ? ["先收起到程序坞", "关掉应用", "继续使用"] : ["关掉应用", "继续使用"]
            let response = presentAlert(
                title: "确定关掉「\(reg.manifest.name)」吗？",
                message: isGlassPreview ? "如果想先回桌面，可以收起应用，让它继续运行。" : "也可以继续使用应用。",
                style: .informational,
                buttons: buttons
            )
            if isGlassPreview && response == .alertFirstButtonReturn {
                handleMinimizeAppWindow()
                return
            }
            let closeResponse: NSApplication.ModalResponse = isGlassPreview ? .alertSecondButtonReturn : .alertFirstButtonReturn
            guard response == closeResponse else { return }
        }
        handleBackHome()
    }

    private func handleMinimizeAppWindow() {
        guard isGlassPreview else { return }
        if expandedWidgetId != nil {
            handleBackHome()
            return
        }
        guard appContainer != nil, !isAppWindowMinimized else { return }
        isAppWindowMinimized = true
        glassDesktopViewModel?.isAppWindowMinimized = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            simulatedAppWindow.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isAppWindowMinimized else { return }
                self.simulatedAppWindow.isHidden = true
                self.simulatedAppWindow.alphaValue = 1
            }
        })
        dispatchAppWindowEvent("window.minimized")
        setHomeSurfaceHidden(false)
        setAllEmbeddedContainersVisible(lastEmbeddedVisible)
        glassDesktopViewModel?.requestEmbeddedSync()
    }

    private func restoreMinimizedAppWindow() {
        guard appContainer != nil, isAppWindowMinimized else { return }
        isAppWindowMinimized = false
        glassDesktopViewModel?.isAppWindowMinimized = false
        setAllEmbeddedContainersVisible(false)
        if !isGlassPreview {
            setHomeSurfaceHidden(true)
        }
        simulatedAppWindow.handleStageBoundsChanged(webContainerArea.bounds)
        simulatedAppWindow.alphaValue = 0
        simulatedAppWindow.isHidden = false
        webContainerArea.addSubview(simulatedAppWindow, positioned: .above, relativeTo: desktopFocusOverlay)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            simulatedAppWindow.animator().alphaValue = 1
        }
        dispatchAppWindowEvent("window.restored")
    }

    private func dispatchAppWindowEvent(_ type: String) {
        guard let webView = appContainer?.webView, let session = activeAppWindowSession else { return }
        BridgeGateway.dispatchHostEvent(to: webView, payload: [
            "type": type,
            "appSessionId": session.appSessionId.uuidString,
        ])
    }

    private func handleReloadAppWindow() {
        if let widgetId = expandedWidgetId, let container = embeddedContainers[widgetId] {
            container.webView.reload()
            return
        }
        appContainer?.webView.reload()
    }

    @objc private func handleWebContainerAreaFrameChanged() {
        if !simulatedAppWindow.isHidden {
            simulatedAppWindow.handleStageBoundsChanged(webContainerArea.bounds)
        }
        guard !isForegroundAppWindowVisible else { return }
        setAllEmbeddedContainersVisible(lastEmbeddedVisible)
    }

    @objc private func handleBackHome() {
        Task { @MainActor in
            let res = await coordinator.handle(.returnHomeRequested)
            apply(effects: res)
        }
    }

    private var isHomeSurfaceVisible: Bool {
        (homeContainer?.webView.isHidden == false) || (glassPreviewHostingView?.isHidden == false)
    }

    private func setHomeSurfaceHidden(_ hidden: Bool) {
        homeContainer?.webView.isHidden = hidden
        glassPreviewHostingView?.isHidden = hidden
    }

    private func loadGlassDesktopLayout() async {
        guard let vm = glassDesktopViewModel else { return }
        let payload = await bridgeService.desktopPayload()
        vm.applyLoadedPayload(payload)
    }

    private func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
        switch command {
        case .list:
            return nativeDock.payload()
        case .open(let id):
            guard isHomeSurfaceVisible else { throw DesktopPreferenceError.invalid }
            try await nativeDock.open(id) { [weak self] in self?.returnFromNativeDockApp() }
            if isForegroundAppWindowVisible { handleMinimizeAppWindow() }
        case .add:
            try checkNativeDockEditContext()
            guard let window else { throw DesktopPreferenceError.invalid }
            let urls = await nativeDock.chooseApplications(in: window)
            guard !urls.isEmpty else { return nativeDock.payload() }
            guard await bridgeService.allowsDesktopEditing() else { throw DesktopPreferenceError.editingDisabled }
            try checkNativeDockEditContext()
            return nativeDock.payload(notice: try nativeDock.add(urls))
        case .remove(let id):
            try checkNativeDockEditContext()
            try nativeDock.remove(id)
        case .enableWindowTracking:
            try checkNativeDockEditContext()
            nativeDock.requestWindowTracking()
            return nativeDock.payload(notice: "关窗返回需要「隐私与安全性 → 辅助功能」允许小芽")
        }
        return nativeDock.payload()
    }

    private func checkNativeDockEditContext() throws {
        guard isHomeSurfaceVisible, kioskController.canRestoreForeground else {
            throw DesktopPreferenceError.editingDisabled
        }
        if isGlassPreview {
            guard let viewModel = glassDesktopViewModel, viewModel.canEdit, viewModel.isEditing else {
                throw DesktopPreferenceError.editingDisabled
            }
        }
    }

    private func returnFromNativeDockApp() {
        nativeDockReturnPending = !kioskController.canRestoreForeground
        guard !nativeDockReturnPending, let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        guard !NSApp.isActive else { return }
        NSApp.activate()
        if !NSApp.isActive {
            // Launch Services can activate the existing desktop while the third-party app is still running.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.allowsRunningApplicationSubstitution = false
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration, completionHandler: nil)
        }
    }

    private func makeGlassPreviewRootView(viewModel: NativeDesktopViewModel) -> LiquidGlassDesktopPrototypeView {
        LiquidGlassDesktopPrototypeView(
            viewModel: viewModel,
            nativeDock: nativeDock,
            onOpenApp: { [weak self] appId, taskId in
                guard let self, let app = self.registry.app(id: appId) else { return }
                if self.activeAppWindowSession?.appId == appId && self.isAppWindowMinimized && taskId == nil {
                    self.restoreMinimizedAppWindow()
                    return
                }
                Task { @MainActor in
                    let res = await self.coordinator.handle(.openAppRequested(app: app, taskId: taskId))
                    self.apply(effects: res)
                }
            },
            onOpenParent: { [weak self] in
                self?.handleParentButton()
            },
            onOpenExamCrop: { [weak self, weak viewModel] in
                guard let self else { return }
                examCropTool.open(inKiosk: isKioskMode) { message in
                    viewModel?.showNotice(message, isError: true)
                }
            },
            onNativeDockCommand: { [weak self, weak viewModel] command in
                Task { @MainActor in
                    guard let self else { return }
                    do {
                        let result = try await self.bridgeService.performNativeDockCommand(command)
                        if let notice = result.objectValue?["notice"]?.stringValue { viewModel?.showNotice(notice) }
                    } catch {
                        viewModel?.showNotice(error.localizedDescription, isError: true)
                    }
                }
            },
            onSaveLayout: { [weak self] layout in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self, let vm = self.glassDesktopViewModel else { return }
                    do {
                        let dock: DesktopDockConfig? = vm.isManaged ? vm.dockConfig : nil
                        let etag: String? = vm.isManaged ? vm.baseETag : nil
                        let result = try await self.bridgeService.saveDesktop(layout: layout, dock: dock, baseETag: etag)
                        if let savedJSON = result.objectValue?["layout"],
                           let savedLayout = DesktopLayout.from(json: savedJSON) {
                            vm.layout = NativeDesktopViewModel.ensureGridLayout(savedLayout)
                        }
                        if case let .bool(queued)? = result.objectValue?["queued"], queued {
                            vm.showNotice("桌面布局已排队同步")
                        } else {
                            vm.showNotice("桌面布局已保存")
                        }
                    } catch {
                        vm.showNotice("保存失败：\(error.localizedDescription)", isError: true)
                        await self.loadGlassDesktopLayout()
                    }
                }
            },
            onSetEditing: { [weak self] editing in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self, let vm = self.glassDesktopViewModel, vm.isManaged else { return }
                    do {
                        try await self.bridgeService.setDesktopEditing(editing, baseETag: vm.baseETag)
                    } catch {
                        vm.isEditing = false
                        vm.showNotice(error.localizedDescription, isError: true)
                    }
                }
            },
            onPickWallpaper: { [weak self] in
                guard let self, let fileStore = self.fileDesktopStore else { return nil }
                do {
                    guard let picked = try await self.presentWallpaperPicker() else { return nil }
                    let stagedURL = fileStore.stagedWallpapersDirectory.appendingPathComponent("\(picked.id).\(picked.ext)")
                    let localDir = fileStore.rootDirectory.appendingPathComponent("local-theme-wallpaper", isDirectory: true)
                    let fm = FileManager.default
                    try fm.createDirectory(at: localDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                    if let existing = try? fm.contentsOfDirectory(at: localDir, includingPropertiesForKeys: nil) {
                        for file in existing { try? fm.removeItem(at: file) }
                    }
                    let destURL = localDir.appendingPathComponent("custom-wallpaper-\(picked.id).\(picked.ext)")
                    try fm.copyItem(at: stagedURL, to: destURL)
                    _ = await fileStore.discardStagedWallpapers(assetIds: [picked.id])
                    return destURL
                } catch {
                    self.glassDesktopViewModel?.showNotice("壁纸选择失败：\(error.localizedDescription)", isError: true)
                    return nil
                }
            },
            onToggleTask: { [weak self] taskId, completed in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    do {
                        _ = try await self.bridgeService.toggleTask(taskId: taskId, completed: completed)
                        self.dispatchStatusChangedToHome()
                    } catch {
                        self.glassDesktopViewModel?.showNotice("更新任务失败：\(error.localizedDescription)", isError: true)
                    }
                }
            },
            onSyncEmbeddedWidgets: { [weak self] visible, requests in
                guard let self else { return }
                let slots: [EmbeddedWidgetSlotSpec] = requests.compactMap { req in
                    guard let app = self.registry.app(id: req.appId) else { return nil }
                    return EmbeddedWidgetSlotSpec(widgetId: req.widgetId, app: app, frame: req.frame)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let res = await self.coordinator.handle(.syncEmbeddedWidgets(visible: visible, slots: slots))
                    self.apply(effects: res)
                }
            }
        )
    }

    @objc private func handleParentButton() {
        Task { @MainActor in
            let res = await coordinator.handle(.parentUnlockRequested)
            apply(effects: res)
        }
    }
}
