import Foundation
import WebKit
import XiaoyaCore

public struct MountedWebContainer {
    public let webView: WKWebView
    public let delegate: XiaoyaWebViewDelegate
    public let bridgeGateway: BridgeGateway?

    @MainActor
    public func teardown() {
        bridgeGateway?.invalidate()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
    }
}

@MainActor
public enum WebContainerFactory {
    public static func makeContainer(
        policy: NavigationPolicyConfig,
        epoch: UInt64,
        schemeHandler: XiaoyaSchemeHandler,
        router: BridgeRouter,
        isDevMode: Bool,
        onEffects: @escaping @MainActor ([CoordinatorEffect]) -> Void,
        onProcessTerminated: @escaping @MainActor (ContainerKind, UInt64) -> Void,
        onNavigationFailed: @escaping @MainActor (ContainerKind, UInt64, String) -> Void,
        onThirdPartyFinished: (@MainActor (UInt64) -> Void)? = nil
    ) -> MountedWebContainer {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        var gateway: BridgeGateway?
        switch policy.containerKind {
        case .launcherHome:
            config.websiteDataStore = .default()
            config.setURLSchemeHandler(schemeHandler, forURLScheme: XiaoyaCoreInfo.launcherScheme)
            let gw = BridgeGateway(
                containerKind: .launcherHome,
                epoch: epoch,
                router: router,
                onEffects: onEffects
            )
            config.userContentController.addScriptMessageHandler(gw, contentWorld: .page, name: XiaoyaCoreInfo.bridgeChannelName)
            gateway = gw

        case .controlledApp:
            // Isolated non-persistent WebKit store in M0; structured progress persists in native store.
            config.websiteDataStore = .nonPersistent()
            config.setURLSchemeHandler(schemeHandler, forURLScheme: XiaoyaCoreInfo.appScheme)
            let gw = BridgeGateway(
                containerKind: .controlledApp,
                epoch: epoch,
                router: router,
                onEffects: onEffects
            )
            config.userContentController.addScriptMessageHandler(gw, contentWorld: .page, name: XiaoyaCoreInfo.bridgeChannelName)
            gateway = gw

        case .thirdPartyWeb:
            // Physically NO Bridge handler and forced non-persistent store.
            config.websiteDataStore = .nonPersistent()
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = false
        webView.isInspectable = isDevMode && (policy.containerKind != .thirdPartyWeb)

        let delegate = XiaoyaWebViewDelegate(
            policy: policy,
            epoch: epoch,
            onProcessTerminated: onProcessTerminated,
            onNavigationFailed: onNavigationFailed,
            onThirdPartyFinished: onThirdPartyFinished
        )
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        gateway?.bind(webView: webView)

        return MountedWebContainer(webView: webView, delegate: delegate, bridgeGateway: gateway)
    }
}
