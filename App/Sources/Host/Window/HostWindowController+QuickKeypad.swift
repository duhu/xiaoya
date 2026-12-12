import AppKit
import Combine
import Foundation
import XiaoyaAI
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
        wireDabingVoiceDesktopHooks()
        startDabingVoiceHotkey()
        startLogiPopMousePTT()
    }

    func startLogiPopMousePTT() {
        logiPopMouseReadyCancellable?.cancel()
        XiaoyaOSKernel.shared.hanzi.isMousePTTReady = logiPopMousePTT.isReady
        logiPopMouseReadyCancellable = logiPopMousePTT.$isReady
            .removeDuplicates()
            .sink { ready in
                Task { @MainActor in
                    XiaoyaOSKernel.shared.hanzi.isMousePTTReady = ready
                }
            }
        logiPopMousePTT.onButtonDown = { [weak self] in
            self?.handlePopMousePTTDown()
        }
        logiPopMousePTT.onButtonUp = { [weak self] in
            self?.handlePopMousePTTUp()
        }
        logiPopMousePTT.onButtonCancel = { [weak self] in
            self?.handlePopMousePTTCancel()
        }
        logiPopMousePTT.start()
    }

    private func handlePopMousePTTDown() {
        guard !quickKeypad.isPausedForParentUI else { return }
        let frontmostId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if frontmostId == "cn.pang.xiaoya.exam-crop" && examCropTool.isRunning {
            activePopMousePTTTarget = .examCrop
            DistributedNotificationCenter.default().postNotificationName(
                XiaoyaHardwareVoicePTT.downNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        } else if frontmostId == Bundle.main.bundleIdentifier && XiaoyaOSKernel.shared.hanzi.isOverlayPresented {
            activePopMousePTTTarget = .hanzi
            XiaoyaOSKernel.shared.hanzi.beginHoldToTalk()
        } else if frontmostId == Bundle.main.bundleIdentifier {
            activePopMousePTTTarget = .dabing
            XiaoyaOSKernel.shared.dabingVoice.beginHoldToTalk(source: .keypad)
        }
    }

    private func handlePopMousePTTUp() {
        guard let target = activePopMousePTTTarget else { return }
        activePopMousePTTTarget = nil
        switch target {
        case .examCrop:
            DistributedNotificationCenter.default().postNotificationName(
                XiaoyaHardwareVoicePTT.upNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        case .hanzi:
            XiaoyaOSKernel.shared.hanzi.endHoldToTalk()
        case .dabing:
            XiaoyaOSKernel.shared.dabingVoice.endHoldToTalk()
        }
    }

    private func handlePopMousePTTCancel() {
        guard let target = activePopMousePTTTarget else { return }
        activePopMousePTTTarget = nil
        switch target {
        case .examCrop:
            DistributedNotificationCenter.default().postNotificationName(
                XiaoyaHardwareVoicePTT.cancelNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        case .hanzi:
            XiaoyaOSKernel.shared.hanzi.endHoldToTalk(forceCancel: true)
        case .dabing:
            XiaoyaOSKernel.shared.dabingVoice.endHoldToTalk(forceCancel: true)
        }
    }

    func wireDabingVoiceDesktopHooks() {
        XiaoyaOSKernel.shared.dabingVoice.desktopHooks = DabingVoiceDesktopHooks(
            openHanziHelper: { [weak self] in
                guard let self else { return }
                self.bringXiaoyaFrontForKeypad()
                if self.isForegroundAppWindowVisible {
                    self.handleMinimizeAppWindow()
                }
                self.glassDesktopViewModel?.sendOverlayCommand(.openHanziHelper)
            },
            setLittleForestOpen: { [weak self] open in
                guard let self else { return }
                self.bringXiaoyaFrontForKeypad()
                if open && self.isForegroundAppWindowVisible {
                    self.handleMinimizeAppWindow()
                }
                self.glassDesktopViewModel?.sendOverlayCommand(open ? .openLittleForest : .closeLittleForest)
            },
            openAppByIdOrKeyword: { [weak self] appId, keyword in
                guard let self else { return false }
                let options = self.availableKeypadAppOptions()
                if let appId, options.contains(where: { $0.appId == appId }) {
                    self.openKeypadTargetApp(appId: appId)
                    return true
                }
                if let keyword {
                    let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !needle.isEmpty {
                        if needle.contains("作业台") || needle.contains("错题") || needle.contains("切图") {
                            self.handleQuickKeypadActionDown(.openExamCrop)
                            return true
                        }
                        if let matched = options.first(where: {
                            $0.title.lowercased().contains(needle) || $0.appId.lowercased().contains(needle)
                        }) {
                            self.openKeypadTargetApp(appId: matched.appId)
                            return true
                        }
                    }
                }
                return false
            },
            availableAppsProvider: { [weak self] in
                guard let self else { return [] }
                return self.availableKeypadAppOptions().map {
                    PlatformDabingAppDescriptor(id: $0.appId, name: $0.title)
                }
            },
            isHomeworkAvailable: { [weak self] in
                self?.homeworkController.isAvailable ?? false
            },
            pendingHomeworksProvider: { [weak self] in
                guard let self else { return [] }
                return self.homeworkController.paperTasks.map {
                    PlatformDabingHomeworkItem(id: $0.id, subject: $0.subject, title: $0.body)
                }
            },
            addDictationWords: { [weak self] words in
                guard let self else { return 0 }
                let added = await self.chineseStudyController.addWordsFromKid(words, note: "大饼语音加入")
                self.glassDesktopViewModel?.showNotice("大饼已加默写词：\(words.prefix(4).joined(separator: "、"))")
                return added
            },
            addHomework: { [weak self] subject, title in
                guard let self else { return }
                try await self.homeworkController.add(id: UUID().uuidString, title: title, subject: subject)
                self.glassDesktopViewModel?.showNotice("大饼已记作业：\(subject) · \(title)")
            },
            completeHomeworkByKeyword: { [weak self] keyword in
                guard let self else { return nil }
                let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !needle.isEmpty else { return nil }
                let tasks = self.homeworkController.paperTasks
                let matched = tasks.first { task in
                    let combined = "\(task.subject)\(task.body)".lowercased()
                    return combined.contains(needle)
                        || task.body.lowercased().contains(needle)
                        || needle.contains(task.body.lowercased())
                } ?? tasks.first { task in
                    let subj = task.subject.lowercased()
                    return !subj.isEmpty && needle.contains(subj)
                }
                guard let matched else { return nil }
                self.homeworkController.scheduleComplete(id: matched.id) { [weak self] error in
                    self?.glassDesktopViewModel?.showNotice(error, isError: true)
                }
                return matched.title
            },
            stageSizeProvider: { [weak self] in
                if let size = self?.contentHost.bounds.size, size.width > 200, size.height > 200 {
                    return size
                }
                return XiaoyaOSKernel.shared.dabing.currentStageSize
            }
        )
    }

    func startDabingVoiceHotkey() {
        stopDabingVoiceHotkey()
        let keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // ESC cancels an active voice capture regardless of settings/overlay changes mid-hold.
            if event.keyCode == 53, self.isDabingHotkeyHeld {
                self.endVoiceHotkeyHold(forceCancel: true)
                return nil
            }
            let hanziOverlayActive = XiaoyaOSKernel.shared.hanzi.isOverlayPresented
            let settings = XiaoyaOSKernel.shared.dabing.profile.settings
            guard hanziOverlayActive || (settings.enableVoiceInteraction && settings.enableVoiceHotkey) else {
                return event
            }
            // Spacebar (keyCode 49) + Option (without Command/Control)
            let mods = event.modifierFlags.intersection([.option, .command, .control, .shift])
            guard event.keyCode == 49, mods == .option else {
                return event
            }
            // Yield when a text input field currently has focus.
            if let responder = self.window?.firstResponder, responder is NSTextView {
                return event
            }
            if !self.isDabingHotkeyHeld && !event.isARepeat {
                self.isDabingHotkeyHeld = true
                if hanziOverlayActive {
                    self.activeVoiceHotkeyTarget = .hanzi
                    XiaoyaOSKernel.shared.hanzi.beginHoldToTalk()
                } else {
                    self.activeVoiceHotkeyTarget = .dabing
                    XiaoyaOSKernel.shared.dabingVoice.beginHoldToTalk(source: .hotkey)
                }
            }
            return nil
        }
        let keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            guard let self, self.isDabingHotkeyHeld, event.keyCode == 49 else { return event }
            self.endVoiceHotkeyHold(forceCancel: false)
            return nil
        }
        let flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self, self.isDabingHotkeyHeld else { return event }
            if !event.modifierFlags.contains(.option) {
                self.endVoiceHotkeyHold(forceCancel: false)
            }
            return event
        }
        dabingHotkeyMonitors = [keyDownMonitor, keyUpMonitor, flagsMonitor].compactMap { $0 }
        dabingResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isDabingHotkeyHeld else { return }
                self.endVoiceHotkeyHold(forceCancel: true)
            }
        }
    }

    private func endVoiceHotkeyHold(forceCancel: Bool) {
        guard isDabingHotkeyHeld || activeVoiceHotkeyTarget != nil else { return }
        isDabingHotkeyHeld = false
        let target = activeVoiceHotkeyTarget ?? .dabing
        activeVoiceHotkeyTarget = nil
        switch target {
        case .hanzi:
            XiaoyaOSKernel.shared.hanzi.endHoldToTalk(forceCancel: forceCancel)
        case .dabing:
            XiaoyaOSKernel.shared.dabingVoice.endHoldToTalk(forceCancel: forceCancel)
        case .examCrop:
            break
        }
    }

    func stopDabingVoiceHotkey() {
        for monitor in dabingHotkeyMonitors {
            NSEvent.removeMonitor(monitor)
        }
        dabingHotkeyMonitors.removeAll()
        if let observer = dabingResignObserver {
            NotificationCenter.default.removeObserver(observer)
            dabingResignObserver = nil
        }
        isDabingHotkeyHeld = false
        activeVoiceHotkeyTarget = nil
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

        case .holdToTalkDabing:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            XiaoyaOSKernel.shared.dabingVoice.beginHoldToTalk(source: .keypad)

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

        case .finishFocusSession:
            let focus = XiaoyaOSKernel.shared.focus
            if focus.screen == .active {
                bringXiaoyaFrontForKeypad()
                if isForegroundAppWindowVisible {
                    handleMinimizeAppWindow()
                }
                _ = focus.finishAndReview()
            } else {
                glassDesktopViewModel?.showNotice("当前尚未开始专注计时")
            }

        case .toggleImmersiveFocus:
            let focus = XiaoyaOSKernel.shared.focus
            if focus.screen == .active {
                bringXiaoyaFrontForKeypad()
                if focus.isImmersivePresented {
                    focus.minimizeImmersive()
                } else {
                    if isForegroundAppWindowVisible {
                        handleMinimizeAppWindow()
                    }
                    focus.presentImmersive()
                }
            } else if focus.screen == .resting {
                bringXiaoyaFrontForKeypad()
                if focus.isRestImmersivePresented {
                    focus.minimizeRestImmersive()
                } else {
                    if isForegroundAppWindowVisible {
                        handleMinimizeAppWindow()
                    }
                    focus.presentRestImmersive()
                }
            } else {
                bringXiaoyaFrontForKeypad()
                focus.start()
            }

        case .toggleStandbyClock:
            let focus = XiaoyaOSKernel.shared.focus
            if focus.isStandbyClockPresented {
                focus.dismissStandbyClock()
            } else {
                bringXiaoyaFrontForKeypad()
                if isForegroundAppWindowVisible {
                    handleMinimizeAppWindow()
                }
                focus.presentStandbyClock()
            }

        case .toggleHanziHelper:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleHanziHelper)

        case .toggleChineseStudy:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleChineseStudy)

        case .toggleCastReceiver:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleCastReceiver)

        case .toggleLittleForest:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleLittleForest)

        case .toggleFootprints:
            bringXiaoyaFrontForKeypad()
            if isForegroundAppWindowVisible {
                handleMinimizeAppWindow()
            }
            glassDesktopViewModel?.sendOverlayCommand(.toggleFootprints)

        case .openExamCrop:
            bringXiaoyaFrontForKeypad()
            Task { @MainActor [weak self] in
                guard let self else { return }
                let creds = await self.platformDesktopSync?.helperExamExtractCredentials()
                let aiCreds = await self.platformDesktopSync?.helperAIChatCredentials()
                let speechCreds = await self.platformDesktopSync?.helperSpeechCredentials()
                self.examCropTool.open(
                    inKiosk: self.isKioskMode,
                    examExtractCredentials: creds,
                    aiChatCredentials: aiCreds,
                    speechCredentials: speechCreds
                ) { [weak self] message in
                    self?.glassDesktopViewModel?.showNotice(message, isError: true)
                }
            }

        case .interactDabing:
            bringXiaoyaFrontForKeypad()
            let dabing = XiaoyaOSKernel.shared.dabing
            if !dabing.profile.visible {
                dabing.toggleVisible()
            }
            dabing.reactToDesktopTreeEvent(message: "收到快捷键召唤！我们一起专注学习吧！", xpGain: 1, moodGain: 4)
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
        switch action {
        case .holdToAskHanzi:
            XiaoyaOSKernel.shared.hanzi.endHoldToTalk()
        case .holdToTalkDabing:
            XiaoyaOSKernel.shared.dabingVoice.endHoldToTalk()
        default:
            break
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
