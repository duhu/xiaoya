import Foundation
import WebKit
import XiaoyaCore

/// Bridges `WKScriptMessageHandlerWithReply` to `XiaoyaCore.BridgeRouter` with strict origin,
/// frame, WebView identity, and single-reply guarantees.
@MainActor
public final class BridgeGateway: NSObject, WKScriptMessageHandlerWithReply {
    private weak var expectedWebView: WKWebView?
    private let containerKind: ContainerKind
    private let policy: NavigationPolicyConfig?
    private let epoch: UInt64
    private let router: BridgeRouter
    private let onEffects: @MainActor ([CoordinatorEffect]) -> Void
    private var isInvalidated: Bool = false

    public init(
        containerKind: ContainerKind,
        policy: NavigationPolicyConfig? = nil,
        epoch: UInt64,
        router: BridgeRouter,
        onEffects: @escaping @MainActor ([CoordinatorEffect]) -> Void
    ) {
        self.containerKind = containerKind
        self.policy = policy
        self.epoch = epoch
        self.router = router
        self.onEffects = onEffects
        super.init()
    }

    public func bind(webView: WKWebView) {
        self.expectedWebView = webView
    }

    public func invalidate() {
        self.isInvalidated = true
        self.expectedWebView = nil
    }

    public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard !isInvalidated else {
            return (encodeReply(.failure(requestId: "", code: .staleSession)), nil)
        }
        guard message.name == XiaoyaCoreInfo.bridgeChannelName else {
            return (encodeReply(.failure(requestId: "", code: .forbidden)), nil)
        }
        guard let expectedWebView, message.webView === expectedWebView else {
            return (encodeReply(.failure(requestId: "", code: .forbidden)), nil)
        }

        let isMainFrame = message.frameInfo.isMainFrame
        let securityOrigin = message.frameInfo.securityOrigin
        let rawOriginScheme = securityOrigin.protocol.lowercased()
        let rawOriginHost = securityOrigin.host.lowercased()
        let rawOriginPort = securityOrigin.port

        let originScheme: String
        let originHost: String
        if containerKind == .controlledApp,
           let policy,
           let expectedPort = policy.expectedPort,
           let appId = policy.appId {
            guard rawOriginScheme == policy.expectedScheme,
                  rawOriginHost == policy.expectedHost,
                  rawOriginPort == expectedPort else {
                return (encodeReply(.failure(requestId: "", code: .forbidden, message: "Loopback origin mismatch")), nil)
            }
            originScheme = XiaoyaCoreInfo.appScheme
            originHost = appId
        } else {
            originScheme = rawOriginScheme
            originHost = rawOriginHost
        }

        guard JSONSerialization.isValidJSONObject(message.body) else {
            return (encodeReply(.failure(requestId: "", code: .badRequest, message: "Body must be JSON object")), nil)
        }

        let rawData: Data
        do {
            rawData = try JSONSerialization.data(withJSONObject: message.body, options: [])
        } catch {
            return (encodeReply(.failure(requestId: "", code: .badRequest, message: "Invalid JSON payload")), nil)
        }

        let requestId = (message.body as? [String: Any])?["requestId"] as? String ?? ""
        guard rawData.count <= XiaoyaCoreInfo.maxBridgePayloadBytes else {
            let replyID = requestId.utf8.prefix(129).count <= 128 ? requestId : ""
            return (encodeReply(.failure(requestId: replyID, code: .payloadTooLarge)), nil)
        }

        let request: BridgeRequest
        do {
            request = try JSONDecoder().decode(BridgeRequest.self, from: rawData)
        } catch {
            return (encodeReply(.failure(requestId: requestId, code: .badRequest, message: "Invalid BridgeRequest schema")), nil)
        }

        let context = BridgeCallContext(
            containerKind: containerKind,
            isMainFrame: isMainFrame,
            originScheme: originScheme,
            originHost: originHost,
            epoch: epoch,
            payloadByteCount: rawData.count
        )

        let outcome = await router.route(request: request, context: context)
        if !isInvalidated && !outcome.effects.isEmpty {
            onEffects(outcome.effects)
        }
        return (encodeReply(outcome.reply), nil)
    }

    /// Type-safe host-to-page event delivery without JS string interpolation.
    public static func dispatchHostEvent(
        to webView: WKWebView,
        payload: [String: Any]
    ) {
        let script = """
        if (typeof window.__xiaoyaHostDispatch === 'function') {
            window.__xiaoyaHostDispatch(payload);
        }
        """
        webView.callAsyncJavaScript(
            script,
            arguments: ["payload": payload],
            in: nil,
            in: .page
        ) { _ in }
    }

    private func encodeReply(_ reply: BridgeReply) -> Any {
        guard
            let data = try? JSONEncoder().encode(reply),
            let obj = try? JSONSerialization.jsonObject(with: data, options: [])
        else {
            return [
                "requestId": reply.requestId,
                "ok": false,
                "error": ["code": BridgeErrorCode.internalError.rawValue]
            ]
        }
        return obj
    }
}
