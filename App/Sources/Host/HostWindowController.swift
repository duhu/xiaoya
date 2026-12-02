import AppKit
import WebKit
import XiaoyaCore
import XiaoyaPlatform

@MainActor
final class HostWindowController: NSWindowController {
    private let isKioskMode: Bool
    private let isSupervised: Bool
    private let startInRecoveryMode: Bool
    private let coordinator = AppSessionCoordinator()
    private let activeAppTracker = ActiveAppTracker()
    private let database: XiaoyaDatabase
    private let progressStore: any ProgressStoreProtocol
    private let adminStore: AdminPolicyStore
    private let pinVerifier: ParentPinVerifier
    private let launchAgentManager = LaunchAgentServiceManager()
    private let supervisorClient: any SupervisorClientProtocol
    private let backend: MockLearningBackend
    private var registry = AppRegistry()
    private var policySource: ResolvedPolicyResult.PolicySource = .bundledDefault
    private var router: BridgeRouter!
    private var schemeHandler: XiaoyaSchemeHandler!
    private var kioskController: KioskController!
    private var lastParentNotice: String?

    private let contentHost = NSView()
    private let appToolbar = NSView()
    private let appTitleLabel = NSTextField(labelWithString: "")
    private let webContainerArea = NSView()
    private let bootOverlay = NSTextField(labelWithString: "正在启动小芽学习桌面…")

    private var toolbarHeightConstraint: NSLayoutConstraint!
    private var homeContainer: MountedWebContainer?
    private var appContainer: MountedWebContainer?
    private var recoveryController: NativeRecoveryViewController?
    private var activeSheetWindow: NSWindow?
    private var bootTimeoutTask: Task<Void, Never>?

    init(
        isKioskMode: Bool,
        isSupervised: Bool = false,
        startInRecoveryMode: Bool = false
    ) {
        self.isKioskMode = isKioskMode
        self.isSupervised = isSupervised
        self.startInRecoveryMode = startInRecoveryMode
        self.adminStore = Self.resolveAdminPolicyStore()
        self.supervisorClient = SupervisorXPCClient(
            requiredTeamId: ProcessInfo.processInfo.environment["XIAOYA_REQUIRED_TEAM_ID"]
        )
        do {
            self.database = try XiaoyaDatabase.openPersistent()
        } catch {
            NSLog("[XiaoyaLauncher] Failed to open persistent SQLite, falling back to in-memory: %@", error.localizedDescription)
            self.database = try! XiaoyaDatabase.openInMemory()
        }
        self.progressStore = GRDBProgressStore(database: self.database)
        self.pinVerifier = ParentPinVerifier(database: self.database)
        self.backend = MockLearningBackend(
            health: .online,
            tasks: [
                RemoteTaskDTO(taskId: "task-warmup-1", title: "完成热身练习 5 步", subject: "综合", appId: "demo-hello", status: "pending", revision: 1),
                RemoteTaskDTO(taskId: "task-reading-2", title: "课外自由阅读 20 分钟", subject: "语文", appId: nil, status: "pending", revision: 1)
            ]
        )

        let styleMask: NSWindow.StyleMask = isKioskMode
            ? [.borderless]
            : [.titled, .closable, .miniaturizable, .resizable]
        let initialRect = isKioskMode
            ? (NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            : NSRect(x: 120, y: 120, width: 1180, height: 760)
        let window = KioskWindow(contentRect: initialRect, styleMask: styleMask, backing: .buffered, defer: false)
        window.title = isKioskMode ? "XiaoyaLauncher" : "XiaoyaLauncher (M2 Dev)"
        window.minSize = NSSize(width: 900, height: 600)
        window.collectionBehavior = [.fullScreenNone]
        super.init(window: window)

        self.kioskController = KioskController(
            isKioskMode: isKioskMode,
            primaryWindow: window,
            onSuspend: { [weak self] reason in
                Task { @MainActor in
                    guard let self else { return }
                    let effects = await self.coordinator.handle(.sessionSuspended(reason: reason))
                    self.apply(effects: effects)
                }
            },
            onResume: { [weak self] in
                Task { @MainActor in
                    guard let self else { return }
                    let effects = await self.coordinator.handle(.sessionResumed)
                    self.apply(effects: effects)
                }
            }
        )

        configureLayout()
        bootstrapRuntime()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func start() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        kioskController.activate()

        Task {
            if startInRecoveryMode {
                let failure = RecoveryFailure(
                    code: "SUPERVISOR_RECOVERY_MODE",
                    summary: "XiaoyaSupervisor 检测到多次异常退出，已切换至原生恢复界面等待家长处理。",
                    occurredAt: Date(),
                    canRetry: true
                )
                mountRecoveryScreen(failure: failure)
                bootOverlay.isHidden = true
                return
            }
            let effects = await coordinator.handle(.appDidFinishLaunching)
            apply(effects: effects)
        }
    }

    private static func resolveAdminPolicyStore() -> AdminPolicyStore {
        if let idx = CommandLine.arguments.firstIndex(of: "--admin-dir"),
           idx + 1 < CommandLine.arguments.count {
            let dir = URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
            return AdminPolicyStore(adminDirectory: dir)
        }
        return AdminPolicyStore()
    }

    private func configureLayout() {
        guard let window else { return }
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = contentHost

        appToolbar.wantsLayer = true
        appToolbar.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.21, blue: 0.18, alpha: 1).cgColor
        appToolbar.translatesAutoresizingMaskIntoConstraints = false

        let backBtn = NSButton(title: "← 返回首页", target: self, action: #selector(handleBackHome))
        backBtn.bezelStyle = .rounded
        backBtn.translatesAutoresizingMaskIntoConstraints = false

        appTitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        appTitleLabel.textColor = .white
        appTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        let parentBtn = NSButton(title: "家长入口", target: self, action: #selector(handleParentButton))
        parentBtn.bezelStyle = .rounded
        parentBtn.translatesAutoresizingMaskIntoConstraints = false

        appToolbar.addSubview(backBtn)
        appToolbar.addSubview(appTitleLabel)
        appToolbar.addSubview(parentBtn)

        webContainerArea.translatesAutoresizingMaskIntoConstraints = false
        bootOverlay.font = .systemFont(ofSize: 18, weight: .medium)
        bootOverlay.alignment = .center
        bootOverlay.translatesAutoresizingMaskIntoConstraints = false

        contentHost.addSubview(appToolbar)
        contentHost.addSubview(webContainerArea)
        contentHost.addSubview(bootOverlay)

        toolbarHeightConstraint = appToolbar.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            appToolbar.topAnchor.constraint(equalTo: contentHost.topAnchor),
            appToolbar.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            appToolbar.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            toolbarHeightConstraint,

            backBtn.leadingAnchor.constraint(equalTo: appToolbar.leadingAnchor, constant: 16),
            backBtn.centerYAnchor.constraint(equalTo: appToolbar.centerYAnchor),

            appTitleLabel.centerXAnchor.constraint(equalTo: appToolbar.centerXAnchor),
            appTitleLabel.centerYAnchor.constraint(equalTo: appToolbar.centerYAnchor),

            parentBtn.trailingAnchor.constraint(equalTo: appToolbar.trailingAnchor, constant: -16),
            parentBtn.centerYAnchor.constraint(equalTo: appToolbar.centerYAnchor),

            webContainerArea.topAnchor.constraint(equalTo: appToolbar.bottomAnchor),
            webContainerArea.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            webContainerArea.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            webContainerArea.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),

            bootOverlay.centerXAnchor.constraint(equalTo: webContainerArea.centerXAnchor),
            bootOverlay.centerYAnchor.constraint(equalTo: webContainerArea.centerYAnchor)
        ])
    }

    private func bootstrapRuntime() {
        let layout = resolveBundledAssetsLayout()
        var appRoots: [String: URL] = [:]
        if let loaded = try? BundledRegistryLoader.load(layout: layout, adminStore: adminStore) {
            self.registry = loaded.registry
            self.policySource = loaded.policySource
            appRoots = loaded.appRootsById
        }

        let tracker = self.activeAppTracker
        let resolver = StaticAssetRootResolver(
            homeRoot: layout.launcherRoot,
            appRootsById: appRoots,
            activeAppIdProvider: { tracker.currentAppId() }
        )
        let server = SchemeAssetServer(resolver: resolver, iconRootsById: appRoots)
        self.schemeHandler = XiaoyaSchemeHandler(server: server)

        let bridgeService = LauncherBridgeService(
            registry: self.registry,
            store: self.progressStore,
            backend: self.backend
        )
        self.router = BridgeRouter(
            coordinator: self.coordinator,
            registry: self.registry,
            delegate: bridgeService
        )
    }

    private func resolveBundledAssetsLayout() -> BundledAssetsLayout {
        if let idx = CommandLine.arguments.firstIndex(of: "--assets-root"),
           idx + 1 < CommandLine.arguments.count {
            let root = URL(fileURLWithPath: CommandLine.arguments[idx + 1], isDirectory: true)
            return BundledAssetsLayout(
                launcherRoot: root.appendingPathComponent("Launcher", isDirectory: true),
                appsRoot: root.appendingPathComponent("Apps", isDirectory: true),
                defaultPolicyURL: root.deletingLastPathComponent().appendingPathComponent("DefaultPolicy.json")
            )
        }
        let resURL = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let bundled = resURL.appendingPathComponent("BundledWeb", isDirectory: true)
        return BundledAssetsLayout(
            launcherRoot: bundled.appendingPathComponent("Launcher", isDirectory: true),
            appsRoot: bundled.appendingPathComponent("Apps", isDirectory: true),
            defaultPolicyURL: resURL.appendingPathComponent("DefaultPolicy.json")
        )
    }

    private func apply(effects: [CoordinatorEffect]) {
        for effect in effects {
            switch effect {
            case .mountNativeBootScreen:
                removeRecoveryScreen()
                bootOverlay.isHidden = false
                bootOverlay.stringValue = "正在启动小芽学习桌面…"

            case let .loadHomeWebView(epoch, url):
                homeContainer?.teardown()
                let container = WebContainerFactory.makeContainer(
                    policy: .launcherHome(),
                    epoch: epoch,
                    schemeHandler: schemeHandler,
                    router: router,
                    isDevMode: !isKioskMode,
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
                mountFill(container.webView, inside: webContainerArea)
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
                homeContainer?.webView.isHidden = false
                let launchToken = ProcessInfo.processInfo.environment[XiaoyaSupervisorConstants.launchTokenEnvKey] ?? ""
                if isSupervised || launchAgentManager.status() == .enabled {
                    let client = self.supervisorClient
                    Task {
                        _ = await client.reportLauncherReady(launchToken: launchToken)
                    }
                }

            case let .mountAppWebView(session, entryURL):
                appContainer?.teardown()
                activeAppTracker.setActiveAppId(session.appId)
                let policy: NavigationPolicyConfig = {
                    switch session.containerKind {
                    case .controlledApp:
                        return .controlledApp(appId: session.appId)
                    case .thirdPartyWeb:
                        let origins = registry.app(id: session.appId)?.allowedOrigins ?? []
                        return .thirdPartyWeb(allowedOrigins: origins)
                    case .launcherHome:
                        return .launcherHome()
                    }
                }()

                let container = WebContainerFactory.makeContainer(
                    policy: policy,
                    epoch: session.epoch,
                    schemeHandler: schemeHandler,
                    router: router,
                    isDevMode: !isKioskMode,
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
                homeContainer?.webView.isHidden = true
                appTitleLabel.stringValue = registry.app(id: session.appId)?.manifest.name ?? session.appId
                toolbarHeightConstraint.constant = 48
                mountFill(container.webView, inside: webContainerArea)
                container.webView.load(URLRequest(url: entryURL))

            case let .sendLifecycleEventToApp(_, event):
                if let webView = appContainer?.webView {
                    BridgeGateway.dispatchHostEvent(
                        to: webView,
                        payload: ["type": "lifecycle.\(event)"]
                    )
                }

            case .destroyAppWebView:
                appContainer?.teardown()
                appContainer = nil
                activeAppTracker.setActiveAppId(nil)
                toolbarHeightConstraint.constant = 0
                homeContainer?.webView.isHidden = false
                if let homeWebView = homeContainer?.webView {
                    BridgeGateway.dispatchHostEvent(
                        to: homeWebView,
                        payload: ["type": "status.changed"]
                    )
                }

            case .showParentAuthSheet:
                dismissActiveSheet()
                let record = adminStore.loadParentAuthRecord()
                let vc = ParentPinSheetController(
                    verifier: pinVerifier,
                    authRecord: record,
                    allowDevFallback: !isKioskMode,
                    onAuthenticated: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        let grant = ParentAuthGrant(
                            issuedAt: Date(),
                            expiresAt: Date().addingTimeInterval(300),
                            guiSessionId: 0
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
                dismissActiveSheet()
                let appNames = registry.enabledApps.map { "\($0.manifest.id) (v\($0.manifest.version))" }.joined(separator: ", ")
                let hasAdminPin = adminStore.loadParentAuthRecord() != nil
                let agentStatus = launchAgentManager.status()
                let summary = """
                运行模式：\(isKioskMode ? "Kiosk" : "Dev 普通窗口")\(isSupervised ? "（受监督）" : "")
                策略来源：\(policySource.rawValue)
                家长 PIN：\(hasAdminPin ? "已配置管理员 PBKDF2 凭证" : "未配置（仅 Dev 调试兜底）")
                登录监督 (SMAppService)：\(agentStatus.rawValue)
                已启用工具：\(appNames.isEmpty ? "无" : appNames)
                外接屏数量：\(NSScreen.screens.count) · GUI会话：\(GuiSessionIdentifier.currentSessionId())
                """
                let notice = lastParentNotice
                lastParentNotice = nil
                let vc = ParentConsoleSheetController(
                    grant: grant,
                    summaryText: summary,
                    noticeText: notice,
                    onToggleOffline: { [weak self] in
                        guard let self else { return }
                        Task { @MainActor in
                            let current = await self.backend.checkHealth()
                            await self.backend.setHealth(current == .online ? .offline : .online)
                            if let homeWebView = self.homeContainer?.webView {
                                BridgeGateway.dispatchHostEvent(to: homeWebView, payload: ["type": "status.changed"])
                            }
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
                            self.lastParentNotice = "已请求注册 LaunchAgent，当前状态：\(self.launchAgentManager.status().rawValue)"
                        } catch {
                            self.lastParentNotice = "注册失败：\(error.localizedDescription)"
                        }
                        self.apply(effects: [.showParentConsole(grant: grant)])
                    },
                    onOpenLoginSettings: { [weak self] in
                        self?.launchAgentManager.openLoginItemsSettings()
                    },
                    onResumeLearning: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        Task { @MainActor in
                            if self.isSupervised || self.launchAgentManager.status() == .enabled {
                                _ = await self.supervisorClient.resumeLearning(operationId: UUID().uuidString)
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
                kioskController.deactivateAndRestore()
                NSApp.terminate(nil)

            case let .showNativeRecoveryScreen(failure):
                bootTimeoutTask?.cancel()
                bootOverlay.isHidden = true
                homeContainer?.teardown()
                homeContainer = nil
                appContainer?.teardown()
                appContainer = nil
                toolbarHeightConstraint.constant = 0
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
            }
        }
    }

    private func mountFill(_ child: NSView, inside parent: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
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

    private func presentSheet(_ viewController: NSViewController) {
        guard let hostWindow = window else { return }
        let sheetWindow = NSWindow(contentViewController: viewController)
        sheetWindow.styleMask = [.titled]
        activeSheetWindow = sheetWindow
        hostWindow.beginSheet(sheetWindow, completionHandler: nil)
    }

    private func dismissActiveSheet() {
        guard let hostWindow = window, let sheet = activeSheetWindow else { return }
        hostWindow.endSheet(sheet)
        activeSheetWindow = nil
    }

    @objc private func handleBackHome() {
        Task { @MainActor in
            let res = await coordinator.handle(.returnHomeRequested)
            apply(effects: res)
        }
    }

    @objc private func handleParentButton() {
        Task { @MainActor in
            let res = await coordinator.handle(.parentUnlockRequested)
            apply(effects: res)
        }
    }
}
