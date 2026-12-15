import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Bridge Between HostWindowController Web Containers and XiaoyaWindowShell

@MainActor
final class XiaoyaWebAppStageBridge: ObservableObject, XiaoyaWindowLifecycleDelegate {
    @Published private(set) var unifiedAppId: String?
    @Published private(set) var rawAppId: String?
    @Published private(set) var title: String = ""
    @Published private(set) var hostedView: NSView?
    @Published private(set) var isExpandedWidget: Bool = false
    @Published private(set) var mountToken = UUID()

    var onReloadRequested: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onRestoredFromBackground: (() -> Void)?
    var onEnteredBackground: (() -> Void)?
    var onTerminated: ((String) -> Void)?

    func mount(
        rawAppId: String,
        title: String,
        view: NSView,
        isExpandedWidget: Bool
    ) {
        self.rawAppId = rawAppId
        self.unifiedAppId = XiaoyaBuiltInAppID.webApp(id: rawAppId)
        self.title = title
        self.hostedView = view
        self.isExpandedWidget = isExpandedWidget
        self.mountToken = UUID()
    }

    func clear() {
        hostedView?.removeFromSuperview()
        hostedView = nil
        unifiedAppId = nil
        rawAppId = nil
        title = ""
        isExpandedWidget = false
        mountToken = UUID()
    }

    // MARK: - XiaoyaWindowLifecycleDelegate

    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        if restoredFromBackground {
            onRestoredFromBackground?()
        }
    }

    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        onEnteredBackground?()
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        guard let exitingRawId = rawAppId else { return }
        onTerminated?(exitingRawId)
    }
}

// MARK: - NSViewRepresentable Wrapper for Controlled WKWebView / Expanded Embedded Widget

struct XiaoyaHostedNSViewContainer: NSViewRepresentable {
    let hostedView: NSView?
    let mountToken: UUID

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: .zero)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        attachHostedView(to: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        attachHostedView(to: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        for sub in nsView.subviews {
            sub.removeFromSuperview()
        }
    }

    private func attachHostedView(to container: NSView) {
        guard let view = hostedView else {
            for sub in container.subviews {
                sub.removeFromSuperview()
            }
            return
        }
        if view.superview !== container {
            for sub in container.subviews where sub !== view {
                sub.removeFromSuperview()
            }
            view.removeFromSuperview()
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = [.width, .height]
            view.frame = container.bounds
            view.isHidden = false
            container.addSubview(view)
        } else if view.frame != container.bounds {
            view.frame = container.bounds
        }
    }
}

// MARK: - Unified Liquid Glass Shell for Web Plugin & Third-Party Web Apps

@MainActor
struct XiaoyaManagedWebAppOverlay: View {
    @ObservedObject var bridge: XiaoyaWebAppStageBridge
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let appId = bridge.unifiedAppId {
            let descriptor = windowManager.descriptor(for: appId)
            let baseSpec = descriptor?.geometry ?? XiaoyaWindowGeometrySpec()
            let spec = bridge.isExpandedWidget
                ? XiaoyaWindowGeometrySpec(
                    defaultWidth: baseSpec.defaultWidth,
                    defaultHeight: baseSpec.defaultHeight,
                    minWidth: baseSpec.minWidth,
                    minHeight: baseSpec.minHeight,
                    allowsResize: baseSpec.allowsResize,
                    allowsFullscreen: baseSpec.allowsFullscreen,
                    allowsMinimize: false,
                    prefersFullscreenInitially: baseSpec.prefersFullscreenInitially,
                    usesSidebarByDefault: false
                )
                : baseSpec
            let isFullscreen = windowManager.session(for: appId)?.isFullscreen ?? false

            XiaoyaWindowShell(
                appId: appId,
                title: bridge.title.isEmpty ? (descriptor?.title ?? appId) : bridge.title,
                subtitle: bridge.isExpandedWidget ? "桌面组件展开" : nil,
                symbol: "globe",
                accent: accent,
                geometrySpec: spec,
                isFullscreen: isFullscreen,
                usePaperStage: false,
                stagePadding: 0,
                savedRect: windowManager.savedFrames[appId],
                onCommitRect: { rect in
                    windowManager.commitFrame(rect, forAppId: appId)
                },
                onCenterReset: {
                    windowManager.centerAndResetFrame(forAppId: appId)
                },
                onMinimize: {
                    bridge.onMinimizeRequested?()
                },
                onToggleFullscreen: {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                        windowManager.toggleFullscreen(appId: appId)
                    }
                },
                onClose: {
                    bridge.onCloseRequested?()
                },
                headerTrailing: {
                    Button {
                        bridge.onReloadRequested?()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: XiaoyaPalette.secondaryInk, circular: true))
                    .help("重新加载页面")
                },
                content: {
                    XiaoyaHostedNSViewContainer(
                        hostedView: bridge.hostedView,
                        mountToken: bridge.mountToken
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            )
            .onExitCommand {
                bridge.onCloseRequested?()
            }
        }
    }
}
