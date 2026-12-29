import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func apply(effects: [CoordinatorEffect]) {
        for effect in effects {
            switch effect {
            case .mountNativeBootScreen:
                removeRecoveryScreen()
                bootOverlay.isHidden = false
                bootOverlay.stringValue = "正在启动小芽学习桌面…"

            case let .mountNativeHome(epoch):
                if glassPreviewHostingView != nil { Task { await platformDesktopSync?.homeClosed() } }
                glassPreviewHostingView?.removeFromSuperview()
                glassPreviewHostingView = nil
                let vm = glassDesktopViewModel ?? NativeDesktopViewModel(
                    wallpapersDirectory: fileDesktopStore?.wallpapersDirectory,
                    stagedWallpapersDirectory: fileDesktopStore?.stagedWallpapersDirectory
                )
                glassDesktopViewModel = vm
                let hosting = NSHostingView(rootView: makeGlassPreviewRootView(viewModel: vm))
                glassPreviewHostingView = hosting
                mountFill(hosting, inside: stageContainerView, positioned: .below)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.loadGlassDesktopLayout()
                    self.dispatchStatusChangedToHome()
                    let res = await self.coordinator.handle(.homeReady(epoch: epoch))
                    self.apply(effects: res)
                }

            case .notifySupervisorReady:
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
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice
                    )
                    break
                }
                dismissActiveSheet()
                let authState = adminStore.loadParentAuthState()
                let vm = ParentCenterViewModel(
                    grant: grant,
                    accent: currentDesktopAccent,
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
                    onSimulateFailure: { [weak self] in
                        guard let self else { return }
                        self.dismissActiveSheet()
                        Task { @MainActor in
                            _ = await self.coordinator.handle(.parentResumeLearningRequested)
                            let failure = RecoveryFailure(
                                code: "DEV_SIMULATED_RECOVERY",
                                summary: "开发模式触发的原生恢复演练页面。",
                                occurredAt: Date(),
                                canRetry: true
                            )
                            let res = await self.coordinator.handle(.enterRecoveryMode(failure: failure))
                            self.apply(effects: res)
                        }
                    },
                    onRegisterLaunchAgent: { [weak self] in
                        guard let self else { return }
                        do {
                            try self.launchAgentManager.register()
                            let status = self.launchAgentManager.status()
                            self.activeParentCenterVM?.update(
                                diagnostics: self.buildSystemDiagnostics(),
                                notice: "已请求注册登录守护，当前状态：\(ParentLocalizedStatus.launchAgentLabel(status.rawValue))"
                            )
                            let client = self.supervisorClient
                            let token = ProcessInfo.processInfo.environment[XiaoyaSupervisorConstants.launchTokenEnvKey] ?? ""
                            Task {
                                _ = await client.reportLauncherReady(launchToken: token)
                            }
                        } catch {
                            self.activeParentCenterVM?.update(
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
                        self.activeParentCenterVM?.update(
                            diagnostics: self.buildSystemDiagnostics()
                        )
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
                platformStudySyncTask?.cancel()
                platformWakeTask?.cancel()
                kioskController.deactivateAndRestore()
                onAuthorizeTermination()
                NSApp.terminate(nil)

            case let .showNativeRecoveryScreen(failure):
                bootOverlay.isHidden = true
                glassPreviewHostingView?.removeFromSuperview()
                glassPreviewHostingView = nil
                Task { await platformDesktopSync?.homeClosed() }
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
            accent: currentDesktopAccent,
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
