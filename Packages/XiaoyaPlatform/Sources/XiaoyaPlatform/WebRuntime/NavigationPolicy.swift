import AVFoundation
import Foundation
import WebKit
import XiaoyaCore

public struct NavigationPolicyConfig: Sendable, Equatable {
    public let containerKind: ContainerKind
    public let appId: String?
    public let expectedScheme: String
    public let expectedHost: String
    public let expectedPort: Int?
    public let allowedHTTPSOrigins: Set<NormalizedOrigin>
    public let allowPathPrefixes: [String]?
    public let allowedMediaCaptureCapabilities: Set<Capability>

    public static func launcherHome() -> NavigationPolicyConfig {
        NavigationPolicyConfig(
            containerKind: .launcherHome,
            appId: nil,
            expectedScheme: XiaoyaCoreInfo.launcherScheme,
            expectedHost: XiaoyaCoreInfo.launcherHost,
            expectedPort: nil,
            allowedHTTPSOrigins: [],
            allowPathPrefixes: nil,
            allowedMediaCaptureCapabilities: []
        )
    }

    public static func controlledApp(
        appId: String,
        allowedMediaCaptureCapabilities: Set<Capability> = []
    ) -> NavigationPolicyConfig {
        let normalizedId = appId.lowercased()
        return NavigationPolicyConfig(
            containerKind: .controlledApp,
            appId: normalizedId,
            expectedScheme: XiaoyaCoreInfo.appScheme,
            expectedHost: normalizedId,
            expectedPort: nil,
            allowedHTTPSOrigins: [],
            allowPathPrefixes: nil,
            allowedMediaCaptureCapabilities: allowedMediaCaptureCapabilities
        )
    }

    public static func controlledAppLoopback(
        appId: String,
        port: UInt16,
        allowedMediaCaptureCapabilities: Set<Capability> = []
    ) -> NavigationPolicyConfig {
        NavigationPolicyConfig(
            containerKind: .controlledApp,
            appId: appId.lowercased(),
            expectedScheme: "http",
            expectedHost: "127.0.0.1",
            expectedPort: Int(port),
            allowedHTTPSOrigins: [],
            allowPathPrefixes: nil,
            allowedMediaCaptureCapabilities: allowedMediaCaptureCapabilities
        )
    }

    public static func thirdPartyWeb(
        allowedOrigins: Set<NormalizedOrigin>,
        allowPathPrefixes: [String]? = nil
    ) -> NavigationPolicyConfig {
        NavigationPolicyConfig(
            containerKind: .thirdPartyWeb,
            appId: nil,
            expectedScheme: "https",
            expectedHost: "",
            expectedPort: nil,
            allowedHTTPSOrigins: allowedOrigins,
            allowPathPrefixes: allowPathPrefixes,
            allowedMediaCaptureCapabilities: []
        )
    }
}

public enum NavigationDecision: Sendable, Equatable {
    case allow
    case deny(reason: String)
}

/// Pure testable navigation rule evaluator.
public enum NavigationDecisionEvaluator {
    public static func evaluate(
        url: URL?,
        isMainFrame: Bool,
        policy: NavigationPolicyConfig
    ) -> NavigationDecision {
        guard let url, let scheme = url.scheme?.lowercased() else {
            return .deny(reason: "Missing URL or scheme")
        }

        // Reject dangerous / external schemes unconditionally.
        let blockedSchemes: Set<String> = ["file", "javascript", "tel", "mailto", "itms-apps", "data"]
        if blockedSchemes.contains(scheme) {
            return .deny(reason: "Blocked scheme: \(scheme)")
        }

        switch policy.containerKind {
        case .launcherHome, .controlledApp:
            guard isMainFrame else {
                return .deny(reason: "Subframes are disallowed in first-party containers")
            }
            guard scheme == policy.expectedScheme else {
                return .deny(reason: "Unexpected scheme '\(scheme)'")
            }
            guard url.host?.lowercased() == policy.expectedHost else {
                return .deny(reason: "Unexpected host '\(url.host ?? "")'")
            }
            if let expectedPort = policy.expectedPort {
                guard url.port == expectedPort else {
                    return .deny(reason: "Unexpected port '\(url.port.map(String.init) ?? "none")'")
                }
            }
            return .allow

        case .thirdPartyWeb:
            guard let origin = NormalizedOrigin(url: url, requireHTTPS: true) else {
                return .deny(reason: "Non-HTTPS or invalid URL")
            }
            guard policy.allowedHTTPSOrigins.contains(origin) else {
                return .deny(reason: "Origin \(origin) not in allowedOrigins")
            }
            let normalizedPath = url.path.isEmpty ? "/" : url.path
            guard PathSanitizer.normalizedURLPathSegments(normalizedPath) != nil else {
                return .deny(reason: "Invalid or traversal URL path")
            }
            if let prefixes = policy.allowPathPrefixes {
                guard PathSanitizer.urlPath(normalizedPath, matchesAllowedPrefixes: prefixes) else {
                    return .deny(reason: "Path '\(normalizedPath)' not in allowPathPrefixes")
                }
            }
            return .allow
        }
    }

    public static func evaluateMediaCapture(
        originScheme: String,
        originHost: String,
        originPort: Int? = nil,
        requestsCamera: Bool,
        requestsMicrophone: Bool,
        policy: NavigationPolicyConfig
    ) -> Bool {
        guard policy.containerKind == .controlledApp else {
            return false
        }
        guard originScheme.lowercased() == policy.expectedScheme,
              originHost.lowercased() == policy.expectedHost else {
            return false
        }
        if let expectedPort = policy.expectedPort {
            guard originPort == expectedPort else {
                return false
            }
        }
        guard requestsCamera || requestsMicrophone else {
            return false
        }
        if requestsCamera && !policy.allowedMediaCaptureCapabilities.contains(.mediaCameraCapture) {
            return false
        }
        if requestsMicrophone && !policy.allowedMediaCaptureCapabilities.contains(.mediaMicCapture) {
            return false
        }
        return true
    }

    public static func isIgnorableCancellationError(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }
}

@MainActor
public final class XiaoyaWebViewDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let policy: NavigationPolicyConfig
    private let epoch: UInt64
    private let onProcessTerminated: @MainActor (ContainerKind, UInt64) -> Void
    private let onNavigationFailed: @MainActor (ContainerKind, UInt64, String) -> Void
    private let onThirdPartyFinished: (@MainActor (UInt64) -> Void)?

    public init(
        policy: NavigationPolicyConfig,
        epoch: UInt64,
        onProcessTerminated: @escaping @MainActor (ContainerKind, UInt64) -> Void,
        onNavigationFailed: @escaping @MainActor (ContainerKind, UInt64, String) -> Void,
        onThirdPartyFinished: (@MainActor (UInt64) -> Void)? = nil
    ) {
        self.policy = policy
        self.epoch = epoch
        self.onProcessTerminated = onProcessTerminated
        self.onNavigationFailed = onNavigationFailed
        self.onThirdPartyFinished = onThirdPartyFinished
        super.init()
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        let isMain = navigationAction.targetFrame?.isMainFrame ?? true
        let decision = NavigationDecisionEvaluator.evaluate(
            url: navigationAction.request.url,
            isMainFrame: isMain,
            policy: policy
        )
        switch decision {
        case .allow:
            return .allow
        case .deny:
            return .cancel
        }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        // Block file downloads / unrenderable binary attachments.
        guard navigationResponse.canShowMIMEType else {
            return .cancel
        }
        let decision = NavigationDecisionEvaluator.evaluate(
            url: navigationResponse.response.url,
            isMainFrame: navigationResponse.isForMainFrame,
            policy: policy
        )
        switch decision {
        case .allow:
            return .allow
        case .deny:
            return .cancel
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if policy.containerKind == .thirdPartyWeb {
            onThirdPartyFinished?(epoch)
        }
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        guard !NavigationDecisionEvaluator.isIgnorableCancellationError(error) else { return }
        onNavigationFailed(policy.containerKind, epoch, error.localizedDescription)
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        guard !NavigationDecisionEvaluator.isIgnorableCancellationError(error) else { return }
        onNavigationFailed(policy.containerKind, epoch, error.localizedDescription)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onProcessTerminated(policy.containerKind, epoch)
    }

    // Disallow popups / target=_blank.
    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    // Disallow file upload dialogs by default.
    public func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        nil
    }

    // Gate camera/microphone capture from Web strictly by controlledApp effectiveCapabilities.
    public func webView(
        _ webView: WKWebView,
        decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo,
        type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        let requestsCamera: Bool
        let requestsMicrophone: Bool
        switch type {
        case .camera:
            requestsCamera = true
            requestsMicrophone = false
        case .microphone:
            requestsCamera = false
            requestsMicrophone = true
        case .cameraAndMicrophone:
            requestsCamera = true
            requestsMicrophone = true
        @unknown default:
            return .deny
        }

        let allowed = NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: origin.protocol,
            originHost: origin.host,
            originPort: origin.port == 0 ? nil : origin.port,
            requestsCamera: requestsCamera,
            requestsMicrophone: requestsMicrophone,
            policy: policy
        )
        guard allowed else {
            return .deny
        }

        // Ensure macOS TCC permission is requested on the host process before WebKit opens capture devices.
        if requestsCamera {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if !granted { return .deny }
            } else if status != .authorized {
                return .deny
            }
        }
        if requestsMicrophone {
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if !granted { return .deny }
            } else if status != .authorized {
                return .deny
            }
        }
        return .grant
    }
}
