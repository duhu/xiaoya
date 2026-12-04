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
        initialDisplayMode: AppDisplayMode = .fullscreen,
        initialCornerRadius: Double = 0,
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
            // Per-app isolated persistent WebKit store (macOS 14+) keyed strictly by logical appId
            // (never by "127.0.0.1") so apps stay isolated under both scheme and loopback runtimes.
            let storeKey = policy.appId ?? policy.expectedHost
            let storeId = AppDataStoreIdentity.uuid(forAppId: storeKey)
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeId)
            if policy.expectedScheme == XiaoyaCoreInfo.appScheme {
                config.setURLSchemeHandler(schemeHandler, forURLScheme: XiaoyaCoreInfo.appScheme)
            }
            let envScript = WKUserScript(
                source: HostDisplayModeScript.bootstrapScriptSource(
                    mode: initialDisplayMode,
                    cornerRadius: initialCornerRadius
                ),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            config.userContentController.addUserScript(envScript)
            let gw = BridgeGateway(
                containerKind: .controlledApp,
                policy: policy,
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
        if initialDisplayMode == .widget {
            webView.setValue(false, forKey: "drawsBackground")
        }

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
