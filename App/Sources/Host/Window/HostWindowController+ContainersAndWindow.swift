import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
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
        mountFill(vc.view, inside: stageContainerView)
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
        quickKeypad.isPausedForParentUI = true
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
        quickKeypad.cancelKeyCapture()
        quickKeypad.isPausedForParentUI = false
    }

    var isHomeSurfaceVisible: Bool {
        glassPreviewHostingView?.isHidden == false
    }

    func setHomeSurfaceHidden(_ hidden: Bool) {
        glassPreviewHostingView?.isHidden = hidden
    }
}
