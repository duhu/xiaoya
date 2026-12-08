import AppKit
import Foundation
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func startQuickKeypad() {
        quickKeypad.onActionDown = { [weak self] action in
            self?.handleQuickKeypadActionDown(action)
        }
        quickKeypad.onActionUp = { [weak self] action in
            self?.handleQuickKeypadActionUp(action)
        }
        quickKeypad.start()
    }

    func availableKeypadAppOptions() -> [QuickKeypadAppOption] {
        var options: [QuickKeypadAppOption] = []
        var seen = Set<String>()
        for app in registry.enabledApps {
            let id = app.manifest.id
            if seen.insert(id).inserted {
                options.append(QuickKeypadAppOption(appId: id, title: app.manifest.name))
            }
        }
        for native in nativeDock.shortcuts {
            let id = "native:\(native.id.uuidString)"
            if seen.insert(id).inserted {
                options.append(QuickKeypadAppOption(appId: id, title: "\(native.name)（本地应用）"))
            }
        }
        return options
    }

    private func bringXiaoyaFrontForKeypad() {
        returnFromNativeDockApp()
    }

    private func handleQuickKeypadActionDown(_ action: QuickKeypadAction) {
        switch action {
        case .holdToAskHanzi:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.openHanziHelper)
            XiaoyaOSKernel.shared.hanzi.beginHoldToTalk()

        case .returnToDesktop:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            examCropTool.closeWindow()
            glassDesktopViewModel?.sendOverlayCommand(.dismissAllOverlays)
            glassDesktopViewModel?.showNotice("已返回小芽学习桌面")

        case .toggleFocusTimer:
            let focus = XiaoyaOSKernel.shared.focus
            if focus.screen == .active {
                let nextState: FocusClockState = focus.currentState == .focus ? .interrupted : .focus
                focus.switchState(to: nextState)
                if !focus.isImmersivePresented {
                    glassDesktopViewModel?.showNotice(nextState == .focus ? "已继续专注计时" : "专注已暂停（等一下）")
                }
            } else {
                bringXiaoyaFrontForKeypad()
                focus.start()
            }

        case .toggleLittleForest:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleLittleForest)

        case .openExamCrop:
            bringXiaoyaFrontForKeypad()
            Task { @MainActor [weak self] in
                guard let self else { return }
                let creds = await self.platformDesktopSync?.helperExamExtractCredentials()
                self.examCropTool.open(inKiosk: self.isKioskMode, examExtractCredentials: creds) { [weak self] message in
                    self?.glassDesktopViewModel?.showNotice(message, isError: true)
                }
            }

        case .interactDabing:
            bringXiaoyaFrontForKeypad()
            let dabing = XiaoyaOSKernel.shared.dabing
            if !dabing.profile.visible {
                dabing.toggleVisible()
            }
            dabing.reactToDesktopTreeEvent(message: "收到小键盘召唤！我们一起专注学习吧！", xpGain: 1, moodGain: 4)
            dabing.visitDesktopTree(explicitCall: true)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)

        case .focusMinutesUp:
            adjustFocusMinutes(delta: 5)

        case .focusMinutesDown:
            adjustFocusMinutes(delta: -5)

        case let .openAppSlot(slot):
            let options = availableKeypadAppOptions()
            let index = slot - 1
            guard options.indices.contains(index) else {
                glassDesktopViewModel?.showNotice("第 \(slot) 个学习应用槽位暂无应用", isError: true)
                return
            }
            openKeypadTargetApp(appId: options[index].appId)

        case let .openSpecificApp(appId, _):
            openKeypadTargetApp(appId: appId)
        }
    }

    private func handleQuickKeypadActionUp(_ action: QuickKeypadAction) {
        if case .holdToAskHanzi = action {
            XiaoyaOSKernel.shared.hanzi.endHoldToTalk()
        }
    }

    private func adjustFocusMinutes(delta: Int) {
        let focus = XiaoyaOSKernel.shared.focus
        guard focus.screen != .active else {
            glassDesktopViewModel?.showNotice("专注进行中暂不调整目标时长")
            return
        }
        let next = min(120, max(5, focus.focusMinutes + delta))
        focus.focusMinutes = next
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        glassDesktopViewModel?.showNotice("专注目标时长：\(next) 分钟")
    }

    private func openKeypadTargetApp(appId: String) {
        XiaoyaOSKernel.shared.focus.minimizeImmersive()
        XiaoyaOSKernel.shared.focus.dismissStandbyClock()
        if appId.hasPrefix("native:") {
            let nativeIdStr = String(appId.dropFirst("native:".count))
            guard let nativeUUID = UUID(uuidString: nativeIdStr) else {
                glassDesktopViewModel?.showNotice("未找到对应本地应用", isError: true)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.bridgeService.performNativeDockCommand(.open(nativeUUID))
                } catch {
                    self.glassDesktopViewModel?.showNotice(error.localizedDescription, isError: true)
                }
            }
            return
        }
        bringXiaoyaFrontForKeypad()
        guard let app = registry.app(id: appId) else {
            glassDesktopViewModel?.showNotice("未找到对应学习应用", isError: true)
            return
        }
        if activeAppWindowSession?.appId == appId && isAppWindowMinimized {
            restoreMinimizedAppWindow()
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let res = await self.coordinator.handle(.openAppRequested(app: app, taskId: nil))
            self.apply(effects: res)
        }
    }
}
