import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func loadGlassDesktopLayout() async {
        guard let vm = glassDesktopViewModel else { return }
        let payload = await bridgeService.desktopPayload()
        vm.applyLoadedPayload(payload)
    }

    func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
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

    func checkNativeDockEditContext() throws {
        guard isHomeSurfaceVisible, kioskController.canRestoreForeground,
              let viewModel = glassDesktopViewModel, viewModel.canEdit, viewModel.isEditing else {
            throw DesktopPreferenceError.editingDisabled
        }
    }

    func returnFromNativeDockApp() {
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

    func makeGlassPreviewRootView(viewModel: NativeDesktopViewModel) -> LiquidGlassDesktopPrototypeView {
        windowManager.attachDelegate(chineseStudyController, forAppId: XiaoyaBuiltInAppID.chineseStudy)
        windowManager.attachDelegate(englishStudyController, forAppId: XiaoyaBuiltInAppID.englishStudy)
        windowManager.attachDelegate(learningResourcesController, forAppId: XiaoyaBuiltInAppID.learningResources)
        windowManager.attachDelegate(XiaoyaOSKernel.shared.hanzi, forAppId: XiaoyaBuiltInAppID.hanziHelper)
        windowManager.attachDelegate(XiaoyaOSKernel.shared.englishWord, forAppId: XiaoyaBuiltInAppID.englishWordHelper)
        windowManager.attachDelegate(CastSessionManager.shared, forAppId: XiaoyaBuiltInAppID.castReceiver)
        windowManager.attachDelegate(XiaoyaOSKernel.shared.homeworkPraise, forAppId: XiaoyaBuiltInAppID.praiseArchive)
        windowManager.attachDelegate(examCropController, forAppId: XiaoyaBuiltInAppID.examCrop)
        return LiquidGlassDesktopPrototypeView(
            viewModel: viewModel,
            windowManager: windowManager,
            webAppBridge: webAppBridge,
            nativeDock: nativeDock,
            updateController: updateController,
            homework: homeworkController,
            chineseStudy: chineseStudyController,
            englishStudy: englishStudyController,
            learningResources: learningResourcesController,
            examCropController: examCropController,
            revealExamExportsInFinder: !isKioskMode,
            allowsHomeworkMotionPreview: isDevFeaturesEnabled && !isKioskMode,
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
            onRequestParentPin: { [weak self] completion in
                guard let self else {
                    completion(false)
                    return
                }
                self.requestParentPinUnlock(completion: completion)
            },
            onInstallLauncherUpdate: { [weak self] in
                self?.installAvailableLauncherUpdate()
            },
            onExitLearningMode: { [weak self] in
                self?.requestDirectExitToDesktop()
            },
            onOpenExamCrop: { [weak self] in
                guard let self else { return }
                self.openInProcessExamCrop(castImage: nil)
            },
            onSendCastImageToExamCrop: { [weak self] image in
                guard let self else { return }
                self.openInProcessExamCrop(castImage: image)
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
            onSaveLayout: { [weak self] layout, silent in
                guard let self else { return }
                Task { @MainActor [weak self] in
                    guard let self, let vm = self.glassDesktopViewModel else { return }
                    do {
                        let dock: DesktopDockConfig? = vm.isManaged ? vm.dockConfig : nil
                        let etag: String? = vm.isManaged ? vm.baseETag : nil
                        let result = try await self.bridgeService.saveDesktop(layout: layout, dock: dock, baseETag: etag)
                        if let savedJSON = result.objectValue?["layout"],
                           let savedLayout = DesktopLayout.from(json: savedJSON) {
                            let normalized = NativeDesktopViewModel.ensureGridLayout(savedLayout)
                            if vm.layout != normalized {
                                vm.layout = normalized
                            }
                        }
                        if !silent {
                            if case let .bool(queued)? = result.objectValue?["queued"], queued {
                                vm.showNotice("桌面布局已排队同步")
                            } else {
                                vm.showNotice("桌面布局已保存")
                            }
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

    func openInProcessExamCrop(castImage: NSImage?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let creds = await self.platformDesktopSync?.helperExamExtractCredentials()
            let aiCreds = await self.platformDesktopSync?.helperAIChatCredentials()
            let speechCreds = await self.platformDesktopSync?.helperSpeechCredentials()
            self.examCropController.syncCredentials(
                examExtractCredentials: creds,
                aiChatCredentials: aiCreds,
                speechCredentials: speechCreds
            )
            if let castImage {
                if !self.examCropController.enqueueCastImage(castImage) {
                    self.glassDesktopViewModel?.showNotice("无法编码当前投屏画面，请重试。", isError: true)
                    return
                }
            }
            self.windowManager.launch(appId: XiaoyaBuiltInAppID.examCrop)
        }
    }

    @objc func handleParentButton() {
        Task { @MainActor in
            let res = await coordinator.handle(.parentUnlockRequested)
            apply(effects: res)
        }
    }
}
