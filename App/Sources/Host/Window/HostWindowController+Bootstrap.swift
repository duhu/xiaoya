import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func configureLayout() {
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

        webAppBridge.onCloseRequested = { [weak self] in
            self?.handleCloseAppWindow()
        }
        webAppBridge.onMinimizeRequested = { [weak self] in
            self?.handleMinimizeAppWindow()
        }
        webAppBridge.onReloadRequested = { [weak self] in
            self?.handleReloadAppWindow()
        }
        webAppBridge.onEnteredBackground = { [weak self] in
            self?.applyWebAppBackgrounded()
        }
        webAppBridge.onRestoredFromBackground = { [weak self] in
            self?.applyWebAppRestored()
        }
        webAppBridge.onTerminated = { [weak self] rawAppId in
            guard let self, self.activeAppWindowSession?.appId == rawAppId else { return }
            self.handleBackHome()
        }

        contentHost.addSubview(webContainerArea)
        contentHost.addSubview(bootOverlay)
        mountFill(desktopFocusOverlay, inside: webContainerArea)

        NSLayoutConstraint.activate([
            webContainerArea.topAnchor.constraint(equalTo: contentHost.topAnchor),
            webContainerArea.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            webContainerArea.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            webContainerArea.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),

            bootOverlay.centerXAnchor.constraint(equalTo: webContainerArea.centerXAnchor),
            bootOverlay.centerYAnchor.constraint(equalTo: webContainerArea.centerYAnchor)
        ])
    }

    func bootstrapRuntime(layout: BundledAssetsLayout, preloaded: LoadedRegistryBundle?) {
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
            windowManager.syncWebApps(loaded.discoveredApps.map(\.manifest))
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
                onGrowthScopeChanged: { [weak self] scope in
                    await MainActor.run {
                        XiaoyaOSKernel.shared.handleGrowthScopeChanged(scope)
                        self?.homeworkController.setScope(scope)
                        self?.chineseStudyController.setScope(scope)
                        self?.englishStudyController.setScope(scope)
                        self?.learningResourcesController.setScope(scope)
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

    func buildAssetServer(layout: BundledAssetsLayout, appRoots: [String: URL]) -> SchemeAssetServer {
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
}
