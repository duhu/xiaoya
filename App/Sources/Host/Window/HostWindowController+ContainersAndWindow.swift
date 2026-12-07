import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func teardownAllClosingContainers() {
        for (_, container) in closingContainers {
            container.teardown()
        }
        closingContainers.removeAll()
    }

    func teardownAllEmbeddedContainers() {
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

    func makeEmbeddedExpandButton(widgetId: String) -> NSButton {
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

    @objc func handleExpandEmbeddedWidget(_ sender: NSButton) {
        guard let widgetId = sender.identifier?.rawValue, !widgetId.isEmpty else { return }
        Task { @MainActor in
            let res = await coordinator.handle(.expandEmbeddedWidget(widgetId: widgetId))
            apply(effects: res)
        }
    }

    func nsRect(for frame: EmbeddedWidgetFrame) -> NSRect {
        let areaHeight = webContainerArea.bounds.height
        return NSRect(
            x: CGFloat(frame.x),
            y: areaHeight - CGFloat(frame.y + frame.height),
            width: CGFloat(frame.width),
            height: CGFloat(frame.height)
        )
    }

    func applyEmbeddedFrame(widgetId: String, visible: Bool) {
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

    func recordDesktopInteraction(_ event: NSEvent) {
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

    func applyDesktopFocus(target: DesktopFocusTarget?, revision: UInt64) {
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

    func resolveControlledAppTarget(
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

    func loadWebView(_ webView: WKWebView, url: URL, authCookie: HTTPCookie?) {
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

    func setAllEmbeddedContainersVisible(_ visible: Bool) {
        for widgetId in embeddedContainers.keys {
            applyEmbeddedFrame(widgetId: widgetId, visible: visible)
        }
    }

    func mountFill(_ child: NSView, inside parent: NSView, positioned: NSWindow.OrderingMode = .above) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child, positioned: positioned, relativeTo: nil)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        ])
    }

    func mountRecoveryScreen(failure: RecoveryFailure) {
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

    func removeRecoveryScreen() {
        recoveryController?.view.removeFromSuperview()
        recoveryController = nil
    }

    func presentWallpaperPicker() async throws -> PickedWallpaperAsset? {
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

    func presentSheet(_ viewController: NSViewController) {
        guard let hostWindow = window else { return }
        let sheetWindow = NSWindow(contentViewController: viewController)
        sheetWindow.styleMask = [.titled]
        sheetWindow.isOpaque = false
        sheetWindow.backgroundColor = .clear
        activeSheetWindow = sheetWindow
        hostWindow.beginSheet(sheetWindow, completionHandler: nil)
    }

    func dismissActiveSheet() {
        parentGrantExpiryTask?.cancel()
        parentGrantExpiryTask = nil
        activeParentCenterVM = nil
        guard let hostWindow = window, let sheet = activeSheetWindow else { return }
        hostWindow.endSheet(sheet)
        activeSheetWindow = nil
    }

    var isForegroundAppWindowVisible: Bool {
        (appContainer != nil && !isAppWindowMinimized) || (expandedWidgetId != nil)
    }

    func hideSimulatedAppWindow(clearSession: Bool) {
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

    func handleCloseAppWindow() {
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

    func handleMinimizeAppWindow() {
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

    func restoreMinimizedAppWindow() {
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

    func dispatchAppWindowEvent(_ type: String) {
        guard let webView = appContainer?.webView, let session = activeAppWindowSession else { return }
        BridgeGateway.dispatchHostEvent(to: webView, payload: [
            "type": type,
            "appSessionId": session.appSessionId.uuidString,
        ])
    }

    func handleReloadAppWindow() {
        if let widgetId = expandedWidgetId, let container = embeddedContainers[widgetId] {
            container.webView.reload()
            return
        }
        appContainer?.webView.reload()
    }

    @objc func handleWebContainerAreaFrameChanged() {
        if !simulatedAppWindow.isHidden {
            simulatedAppWindow.handleStageBoundsChanged(webContainerArea.bounds)
        }
        guard !isForegroundAppWindowVisible else { return }
        setAllEmbeddedContainersVisible(lastEmbeddedVisible)
    }

    @objc func handleBackHome() {
        Task { @MainActor in
            let res = await coordinator.handle(.returnHomeRequested)
            apply(effects: res)
        }
    }

    var isHomeSurfaceVisible: Bool {
        (homeContainer?.webView.isHidden == false) || (glassPreviewHostingView?.isHidden == false)
    }

    func setHomeSurfaceHidden(_ hidden: Bool) {
        homeContainer?.webView.isHidden = hidden
        glassPreviewHostingView?.isHidden = hidden
    }
}
