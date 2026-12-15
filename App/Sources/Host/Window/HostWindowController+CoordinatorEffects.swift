import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func apply(effects: [CoordinatorEffect]) {
        for effect in effects {
            switch effect {
            case .mountNativeBootScreen:
                removeRecoveryScreen()
                hideSimulatedAppWindow(clearSession: true)
                bootOverlay.isHidden = false
                bootOverlay.stringValue = "正在启动小芽学习桌面…"

            case let .loadHomeWebView(epoch, _):
                if glassPreviewHostingView != nil { Task { await platformDesktopSync?.homeClosed() } }
                glassPreviewHostingView?.removeFromSuperview()
                glassPreviewHostingView = nil
                hideSimulatedAppWindow(clearSession: true)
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

            case .notifySupervisorReady:
                bootTimeoutTask?.cancel()
                bootOverlay.isHidden = true
                removeRecoveryScreen()
                setHomeSurfaceHidden(false)
                let launchToken = ProcessInfo.processInfo.environment[XiaoyaSupervisorConstants.launchTokenEnvKey] ?? ""
                let shouldResumePostUpdate = ProcessInfo.processInfo.arguments.contains("--post-update-resume-supervision")
                if isSupervised || launchAgentManager.status() == .enabled {
                    let client = self.supervisorClient
                    Task {
                        _ = await client.reportLauncherReady(launchToken: launchToken)
                        if shouldResumePostUpdate {
                            _ = await client.resumeLearning(operationId: UUID().uuidString)
                        }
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
                if requiresAdminParentPin {
                    presentParentPinSheet(
                        onAuthenticated: { [weak self] grant in
                            guard let self else { return }
                            Task { @MainActor in
                                let res = await self.coordinator.handle(.parentAuthSucceeded(grant: grant))
                                self.apply(effects: res)
                            }
                        },
                        onCancel: { [weak self] in
                            guard let self else { return }
                            Task { @MainActor in
                                let res = await self.coordinator.handle(.parentAuthCancelledOrFailed)
                                self.apply(effects: res)
                            }
                        }
                    )
                } else {
                    dismissActiveSheet()
                    let grant = makeImmediateParentGrant()
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let res = await self.coordinator.handle(.parentAuthSucceeded(grant: grant))
                        self.apply(effects: res)
                    }
                }

            case let .showParentConsole(grant):
                let notice = lastParentNotice
                lastParentNotice = nil
                if let existingVM = activeParentCenterVM, activeSheetWindow != nil {
                    existingVM.update(
                        syncedAppsCount: discoveredApps.count,
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice
                    )
                    break
                }
                dismissActiveSheet()
                let authState = adminStore.loadParentAuthState()
                let vm = ParentCenterViewModel(
                    grant: grant,
                    syncedAppsCount: discoveredApps.count,
                    diagnostics: buildSystemDiagnostics(),
                    noticeText: notice,
                    showDevControls: isDevFeaturesEnabled,
                    platformPairingClient: platformPairingClient,
                    updateController: updateController,
                    quickKeypadManager: quickKeypad,
                    logiPopMouseMonitor: logiPopMousePTT,
                    castManager: CastSessionManager.shared,
                    availableKeypadApps: availableKeypadAppOptions(),
                    pinSource: authState.source,
                    isAdminPolicyLocked: adminStore.hasAdminPolicyFile,
                    kioskEnabledByDefault: adminStore.hasAdminPolicyFile
                        ? effectivePolicy.kioskEnabledByDefault
                        : (adminStore.loadUserLaunchPreferences()?.kioskEnabledByDefault ?? isKioskMode),
                    onInstallOrUpdateLocal: { [weak self] in
                        self?.handleInstallOrUpdateLocalApp(grant: grant)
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
                                syncedAppsCount: self.discoveredApps.count,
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
                                syncedAppsCount: self.discoveredApps.count,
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
                                syncedAppsCount: self.discoveredApps.count,
                                diagnostics: self.buildSystemDiagnostics(),
                                notice: "注册失败：\(error.localizedDescription)",
                                isError: true
                            )
                        }
                    },
                    onOpenLoginSettings: { [weak self] in
                        self?.launchAgentManager.openLoginItemsSettings()
                    },
                    onChangeUserPin: { [weak self] newPin in
                        guard let self else { return }
                        try self.saveUserPin(newPin)
                    },
                    onToggleKioskDefault: { [weak self] enabled in
                        guard let self else { return }
                        try self.applyUserKioskPreference(enabled)
                    },
                    onPauseSupervision: { [weak self] in
                        await self?.pauseSupervisionForLauncherUpdate() ?? false
                    },
                    onResumeSupervision: { [weak self] in
                        await self?.resumeSupervisionAfterLauncherUpdate()
                    },
                    onPrepareInstallExit: { [weak self] in
                        self?.prepareLauncherInstallExit()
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
                        if self.activeSheetWindow != nil,
                           case let .parentConsole(grant, _) = await self.coordinator.state {
                            self.apply(effects: [.showParentConsole(grant: grant)])
                        } else {
                            let notice = self.lastParentNotice ?? "未收到监督进程确认，未能退出学习模式"
                            self.lastParentNotice = nil
                            _ = await self.coordinator.handle(.parentResumeLearningRequested)
                            self.glassDesktopViewModel?.showNotice(notice, isError: true)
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

    private var requiresAdminParentPin: Bool {
        adminStore.hasAdminPolicyFile || adminStore.loadParentAuthState().source == .admin
    }

    func requestParentPinUnlock(completion: @escaping @MainActor (Bool) -> Void) {
        presentParentPinSheet(
            onAuthenticated: { _ in completion(true) },
            onCancel: { completion(false) }
        )
    }

    private func presentParentPinSheet(
        onAuthenticated: @escaping @MainActor (ParentAuthGrant) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        dismissActiveSheet()
        let record = adminStore.loadParentAuthRecord()
        let vc = ParentPinSheetController(
            verifier: pinVerifier,
            authRecord: record,
            allowDevFallback: isDevFeaturesEnabled,
            onAuthenticated: { [weak self] in
                guard let self else { return }
                self.dismissActiveSheet()
                let grant = self.makeImmediateParentGrant()
                onAuthenticated(grant)
            },
            onCancel: { [weak self] in
                guard let self else { return }
                self.dismissActiveSheet()
                onCancel()
            }
        )
        presentSheet(vc)
    }

    func makeImmediateParentGrant() -> ParentAuthGrant {
        let now = Date()
        let ttlSeconds = TimeInterval(effectivePolicy.parentGrantTtlSeconds)
        return ParentAuthGrant(
            issuedAt: now,
            expiresAt: now.addingTimeInterval(ttlSeconds),
            guiSessionId: GuiSessionIdentifier.currentSessionId()
        )
    }

    func pauseSupervisionForLauncherUpdate() async -> Bool {
        guard isSupervised || launchAgentManager.status() == .enabled else {
            return false
        }
        let outcome = await supervisorClient.enterMaintenanceWithConfirmation(
            operationId: UUID().uuidString,
            reason: "launcher_update"
        )
        if case .confirmed = outcome {
            return true
        }
        return false
    }

    func resumeSupervisionAfterLauncherUpdate() async {
        _ = await supervisorClient.resumeLearning(operationId: UUID().uuidString)
    }

    func prepareLauncherInstallExit() {
        dismissActiveSheet()
        kioskController.deactivateAndRestore()
        closeLearningTools()
        onAuthorizeTermination()
    }

    func installAvailableLauncherUpdate() {
        updateController.downloadAndInstall(
            onPauseSupervision: { [weak self] in
                await self?.pauseSupervisionForLauncherUpdate() ?? false
            },
            onResumeSupervision: { [weak self] in
                await self?.resumeSupervisionAfterLauncherUpdate()
            },
            onBeforeExit: { [weak self] in
                self?.prepareLauncherInstallExit()
            }
        )
    }

    func requestDirectExitToDesktop() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let currentState = await self.coordinator.state
            switch currentState {
            case .enteringMaintenance:
                return
            case .parentConsole:
                let opId = UUID()
                let exitEffects = await self.coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
                if !exitEffects.isEmpty {
                    self.apply(effects: exitEffects)
                }
                return
            default:
                break
            }

            let unlockEffects = await self.coordinator.handle(.parentUnlockRequested)
            let nonAuthEffects = unlockEffects.filter { effect in
                if case .showParentAuthSheet = effect { return false }
                return true
            }
            if !nonAuthEffects.isEmpty {
                self.apply(effects: nonAuthEffects)
            }

            guard case .parentAuthenticating = await self.coordinator.state else {
                return
            }

            if self.requiresAdminParentPin {
                self.presentParentPinSheet(
                    onAuthenticated: { [weak self] grant in
                        guard let self else { return }
                        Task { @MainActor in
                            _ = await self.coordinator.handle(.parentAuthSucceeded(grant: grant))
                            let opId = UUID()
                            let exitEffects = await self.coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
                            if !exitEffects.isEmpty {
                                self.apply(effects: exitEffects)
                            }
                        }
                    },
                    onCancel: { [weak self] in
                        guard let self else { return }
                        Task { @MainActor in
                            let res = await self.coordinator.handle(.parentAuthCancelledOrFailed)
                            self.apply(effects: res)
                        }
                    }
                )
            } else {
                let grant = self.makeImmediateParentGrant()
                _ = await self.coordinator.handle(.parentAuthSucceeded(grant: grant))
                let opId = UUID()
                let exitEffects = await self.coordinator.handle(.parentExitToDesktopRequested(operationId: opId))
                if !exitEffects.isEmpty {
                    self.apply(effects: exitEffects)
                }
            }
        }
    }
}
