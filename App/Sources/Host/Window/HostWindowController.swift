import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

@MainActor
final class HostWindowController: NSWindowController {
    struct LaunchConfiguration {
        let isKioskMode: Bool
        let isDevFeaturesEnabled: Bool
        let isSupervised: Bool
        let startInRecoveryMode: Bool
        let needsInitialSetup: Bool
        let adminStore: AdminPolicyStore
        let assetsLayout: BundledAssetsLayout
        let loadedRegistry: LoadedRegistryBundle?
    }

    var isKioskMode: Bool
    let isDevFeaturesEnabled: Bool
    let isSupervised: Bool
    let startInRecoveryMode: Bool
    var needsInitialSetup: Bool
    let onAuthorizeTermination: () -> Void
    let onKioskModeChanged: (Bool) -> Void
    let coordinator = AppSessionCoordinator()
    let activeAppTracker = ActiveAppTracker()
    let database: XiaoyaDatabase
    let persistentDatabaseError: String?
    let progressStore: any ProgressStoreProtocol
    let documentStore: any AppDocumentStoreProtocol
    let desktopStore: any DesktopStoreProtocol
    let fileDesktopStore: FileDesktopStore?
    let syncCoordinator: OutboxSyncCoordinator
    let adminStore: AdminPolicyStore
    let assetsLayout: BundledAssetsLayout
    let installedAppManager = InstalledAppManager()
    let platformPairingClient: PlatformPairingClient
    let windowManager = XiaoyaWindowManager()
    lazy var homeworkController = NativeHomeworkController(pairing: platformPairingClient)
    lazy var chineseStudyController: ChineseStudyController = {
        let controller = ChineseStudyController(pairing: platformPairingClient, homework: homeworkController)
        controller.requestParentPinAuth = { [weak self] completion in
            guard let self else {
                completion(false)
                return
            }
            self.requestParentPinUnlock(completion: completion)
        }
        return controller
    }()
    lazy var englishStudyController = EnglishStudyController(pairing: platformPairingClient, homework: homeworkController)
    lazy var learningResourcesController: LearningResourcesController = {
        let controller = LearningResourcesController(pairing: platformPairingClient, homework: homeworkController)
        controller.requestParentPinAuth = { [weak self] completion in
            guard let self else {
                completion(false)
                return
            }
            self.requestParentPinUnlock(completion: completion)
        }
        return controller
    }()
    let updateController: LauncherUpdateController
    let pinVerifier: ParentPinVerifier
    let launchAgentManager = LaunchAgentServiceManager()
    let supervisorClient: any SupervisorClientProtocol
    let backend: MockLearningBackend
    var registry = AppRegistry()
    var bundledAppIds: Set<String> = []
    var installedAppIds: Set<String> = []
    var discoveredApps: [DiscoveredAppEntry] = []
    var activeParentCenterVM: ParentCenterViewModel?
    var effectivePolicy = LauncherPolicy(apps: [:])
    var policySource: ResolvedPolicyResult.PolicySource = .bundledDefault
    var policyDiagnostic: String?
    var bridgeService: LauncherBridgeService!
    var router: BridgeRouter!
    var schemeHandler: XiaoyaSchemeHandler!
    var loopbackServer: LoopbackAppServer!
    var kioskController: KioskController!
    var lastParentNotice: String?

    let contentHost = NSView()
    let webAppBridge = XiaoyaWebAppStageBridge()
    let webContainerArea = NSView()
    let desktopFocusOverlay = DesktopFocusOverlayView(frame: .zero)
    let bootOverlay = NSTextField(labelWithString: "正在启动小芽学习桌面…")

    var glassDesktopViewModel: NativeDesktopViewModel?
    var glassPreviewHostingView: NSHostingView<LiquidGlassDesktopPrototypeView>?
    var appContainer: MountedWebContainer?
    var appContainerEpoch: UInt64?
    var activeAppWindowSession: ActiveAppSession?
    var isAppWindowMinimized: Bool = false
    var embeddedContainers: [String: MountedWebContainer] = [:]
    var embeddedHostViews: [String: EmbeddedWidgetHostView] = [:]
    var embeddedEpochs: [String: UInt64] = [:]
    var embeddedFrames: [String: EmbeddedWidgetFrame] = [:]
    var embeddedAppIds: [String: String] = [:]
    var latestDesktopFocusRevision: UInt64 = 0
    var lastDesktopInteractionEpoch: UInt64?
    var lastEmbeddedVisible: Bool = true
    var expandedWidgetId: String?
    var closingContainers: [UInt64: MountedWebContainer] = [:]
    var recoveryController: NativeRecoveryViewController?
    var activeSheetWindow: NSWindow?
    var bootTimeoutTask: Task<Void, Never>?
    var syncLoopTask: Task<Void, Never>?
    var platformDesktopSync: PlatformDesktopSync?
    var platformSyncTask: Task<Void, Never>?
    var platformAppSyncTask: Task<Void, Never>?
    var platformStudySyncTask: Task<Void, Never>?
    var platformWakeTask: Task<Void, Never>?
    var parentGrantExpiryTask: Task<Void, Never>?
    var appInstallInProgress = false
    enum PopMousePTTTarget {
        case examCrop
        case hanzi
        case englishWord
        case dabing
    }

    let examCropController = ExamCropWindowController()
    let nativeDock = NativeDockApplications()
    let quickKeypad = QuickKeypadManager()
    let logiPopMousePTT = LogiPopMousePTTMonitor()
    var activePopMousePTTTarget: PopMousePTTTarget?
    var logiPopMouseReadyCancellable: AnyCancellable?
    var activeVoiceHotkeyTarget: PopMousePTTTarget?
    var dabingHotkeyMonitors: [Any] = []
    var dabingResignObserver: NSObjectProtocol?
    var isDabingHotkeyHeld = false
    var nativeDockReturnPending = false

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

        let hasConfiguredPin = adminStore.loadParentAuthRecord() != nil
        let userKioskPref = adminStore.hasAdminPolicyFile ? nil : adminStore.loadUserLaunchPreferences()?.kioskEnabledByDefault

        #if DEBUG
        let needsInitialSetup = arguments.contains("--onboarding")
        let isKioskMode = arguments.contains("--kiosk")
        let isDevFeaturesEnabled = !isKioskMode
        #else
        let needsInitialSetup = !arguments.contains("--kiosk") && !hasConfiguredPin
        let isKioskMode = needsInitialSetup
            ? false
            : (arguments.contains("--kiosk") || (userKioskPref ?? loaded?.policy.kioskEnabledByDefault ?? true))
        let isDevFeaturesEnabled = false
        #endif

        return LaunchConfiguration(
            isKioskMode: isKioskMode,
            isDevFeaturesEnabled: isDevFeaturesEnabled,
            isSupervised: arguments.contains("--supervised"),
            startInRecoveryMode: arguments.contains("--recovery"),
            needsInitialSetup: needsInitialSetup,
            adminStore: adminStore,
            assetsLayout: layout,
            loadedRegistry: loaded
        )
    }

    init(
        launchConfig: LaunchConfiguration,
        onAuthorizeTermination: @escaping () -> Void = {},
        onKioskModeChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.isKioskMode = launchConfig.isKioskMode
        self.isDevFeaturesEnabled = launchConfig.isDevFeaturesEnabled
        self.isSupervised = launchConfig.isSupervised
        self.startInRecoveryMode = launchConfig.startInRecoveryMode
        self.needsInitialSetup = launchConfig.needsInitialSetup
        self.onAuthorizeTermination = onAuthorizeTermination
        self.onKioskModeChanged = onKioskModeChanged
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
        self.updateController = LauncherUpdateController(pairingClient: self.platformPairingClient)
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
        window.title = launchConfig.isDevFeaturesEnabled ? "XiaoyaLauncher (Dev)" : "XiaoyaLauncher"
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
                    if reason == .screenLocked {
                        XiaoyaOSKernel.shared.focus.companion.stop()
                        self.windowManager.handleSystemEvent(.screenLocked)
                    }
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
        updateController.startBackgroundChecks()
        startQuickKeypad()
        if !startInRecoveryMode && persistentDatabaseError == nil {
            CastSessionManager.shared.startBackgroundServicesIfNeeded()
        }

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
            if needsInitialSetup {
                presentInitialSetupSheet()
            }
        }
    }

    var currentDesktopAccent: Color {
        if let vm = glassDesktopViewModel {
            if vm.themePrefs.accentMode == "custom",
               let custom = Color(xiaoyaHex: vm.themePrefs.customAccentHex) {
                return custom
            }
            return NativeDesktopWallpaperPalette.resolve(for: vm.layout.wallpaper).accent
        }
        return Color(red: 0.078, green: 0.467, blue: 0.345)
    }

    func presentInitialSetupSheet() {
        let vc = InitialSetupSheetController(
            pairingClient: platformPairingClient,
            accent: currentDesktopAccent,
            onSavePinAndMode: { [weak self] pin, kioskEnabled in
                guard let self else { return }
                try self.saveUserPin(pin)
                try self.adminStore.saveUserLaunchPreferences(UserLaunchPreferences(kioskEnabledByDefault: kioskEnabled))
            },
            onFinish: { [weak self] kioskEnabled in
                guard let self else { return }
                self.needsInitialSetup = false
                self.dismissActiveSheet()
                if !self.adminStore.hasAdminPolicyFile {
                    self.isKioskMode = kioskEnabled
                    self.kioskController.setKioskMode(kioskEnabled)
                    self.onKioskModeChanged(kioskEnabled)
                }
                Task { [weak self] in
                    await self?.platformDesktopSync?.refreshConnection()
                    await self?.updateController.checkForUpdates(userInitiated: false)
                }
                self.glassDesktopViewModel?.showNotice("首次设置已完成，随时可从右上角控制中心进入家长控制中心")
            }
        )
        presentSheet(vc)
    }

    func saveUserPin(_ pin: String) throws {
        guard let record = ParentPinVerifier.makeRecord(pin: pin) else {
            throw ParentPinSaveError.invalidPin
        }
        try adminStore.saveUserParentAuthRecord(record)
    }

    func applyUserKioskPreference(_ enabled: Bool) throws {
        try adminStore.saveUserLaunchPreferences(UserLaunchPreferences(kioskEnabledByDefault: enabled))
        isKioskMode = enabled
        kioskController.setKioskMode(enabled)
        onKioskModeChanged(enabled)
    }

    static func resolveAdminPolicyStore(arguments: [String]) -> AdminPolicyStore {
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
        windowManager.handleSystemEvent(.learningModeExited)
        nativeDock.stopTracking()
        updateController.stopBackgroundChecks()
        quickKeypad.stop()
        logiPopMousePTT.stop()
        logiPopMouseReadyCancellable?.cancel()
        logiPopMouseReadyCancellable = nil
        stopDabingVoiceHotkey()
        chineseStudyController.cleanupOnClose()
        englishStudyController.cleanupOnClose()
        learningResourcesController.cleanupOnClose()
        XiaoyaOSKernel.shared.dabingVoice.cancelActiveInteraction()
    }

    static func resolveBundledAssetsLayout(arguments: [String]) -> BundledAssetsLayout {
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
}
