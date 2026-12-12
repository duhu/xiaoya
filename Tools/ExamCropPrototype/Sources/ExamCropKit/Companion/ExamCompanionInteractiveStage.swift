import AppKit
import SwiftUI
import WebKit

// MARK: - Interactive Stage Model (Sandboxed Offline HTML/SVG/JS Teaching Demo)

public struct ExamInteractiveStageModel: Equatable, Sendable {
    public let title: String
    public let htmlBody: String
    public let initialHeight: CGFloat

    public init(title: String, htmlBody: String, initialHeight: CGFloat = 280) {
        self.title = title
        self.htmlBody = htmlBody
        self.initialHeight = min(520, max(160, initialHeight))
    }
}

// MARK: - Pure HTML Sanitizer & Sandboxed Document Builder (Unit-Testable)

public enum ExamInteractiveStageBuilder {
    /// Parses raw fenced `xiaoya-interactive` code into a clean `ExamInteractiveStageModel`.
    public static func parse(_ raw: String) -> ExamInteractiveStageModel? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        let hasVisualMarkup = lower.contains("<svg")
            || lower.contains("<canvas")
            || lower.contains("<div")
            || lower.contains("<button")
            || lower.contains("<input")
            || lower.contains("<script")
        guard hasVisualMarkup else { return nil }

        let title = extractTitle(from: trimmed) ?? "互动演示画板"
        let cleanedBody = sanitizeFragment(trimmed)
        guard !cleanedBody.isEmpty else { return nil }

        return ExamInteractiveStageModel(title: title, htmlBody: cleanedBody)
    }

    /// Extracts optional title from `<!-- title: ... -->`, `<title>...</title>`, or `data-title="..."`.
    public static func extractTitle(from raw: String) -> String? {
        let patterns = [
            #"<!--\s*title\s*:\s*([^\n>]+?)\s*-->"#,
            #"<title[^>]*>([^<]+)</title>"#,
            #"data-title\s*=\s*"([^"]+)""#,
        ]
        let ns = raw as NSString
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                let candidate = ns.substring(with: match.range(at: 1))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    return String(candidate.prefix(36))
                }
            }
        }
        return nil
    }

    /// Strips outer document shells (`<html>`, `<head>`, `<body>`) and removes any external `<script src>` / `<link href>` tags.
    public static func sanitizeFragment(_ raw: String) -> String {
        var s = raw

        // Remove external scripts (both paired and unclosed) and stylesheets (strictly offline sandbox).
        s = s.replacingOccurrences(
            of: #"<script\b[^>]*\bsrc\s*=[^>]*>[\s\S]*?</script\s*>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        s = s.replacingOccurrences(
            of: #"<script\b[^>]*\bsrc\s*=[^>]*>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        s = s.replacingOccurrences(
            of: #"<link\b[^>]*\bhref\s*=[^>]*>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        // Strip outer shell tags while keeping inner <style>, HTML, <svg>, and inline <script>.
        s = s.replacingOccurrences(of: #"<!doctype[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</?html[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</?head[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</?body[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<title[^>]*>[\s\S]*?</title>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<meta\b[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])

        // Strip any truncated trailing `<script...` without closing `>`.
        s = s.replacingOccurrences(of: #"<script\b[^>]*$"#, with: "", options: [.regularExpression, .caseInsensitive])

        // Balance `<script>` / `</script>` tags so an unclosed `<script>` in model.htmlBody
        // can never swallow the trailing ResizeObserver script.
        s = balanceScriptTags(in: s)

        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func balanceScriptTags(in html: String) -> String {
        guard let tagRegex = try? NSRegularExpression(
            pattern: #"<script\b[^>]*>|</script\s*>"#,
            options: [.caseInsensitive]
        ) else {
            return html
        }
        let ns = html as NSString
        let matches = tagRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return html }

        var inScript = false
        var strayCloseRanges: [NSRange] = []
        for match in matches {
            let token = ns.substring(with: match.range).lowercased()
            if token.hasPrefix("</script") {
                if inScript {
                    inScript = false
                } else {
                    strayCloseRanges.append(match.range)
                }
            } else {
                if !inScript {
                    inScript = true
                }
            }
        }

        let mutable = NSMutableString(string: html)
        for range in strayCloseRanges.reversed() {
            mutable.deleteCharacters(in: range)
        }
        var balanced = mutable as String
        if inScript {
            balanced += "\n</script>"
        }
        return balanced
    }

    /// Wraps the fragment in a strict offline CSP HTML5 document styled with Xiaoya's Morning Paper & Dark Mode palette.
    public static func buildSandboxedDocument(for model: ExamInteractiveStageModel, isDarkMode: Bool) -> String {
        let paletteCSS: String
        if isDarkMode {
            paletteCSS = """
            --xy-bg: #18231e;
            --xy-card: #1f2d27;
            --xy-soft: #263630;
            --xy-ink: #eaf3ee;
            --xy-muted: #9db4a8;
            --xy-border: rgba(132, 184, 157, 0.28);
            --xy-green: #32b886;
            --xy-green-soft: rgba(50, 184, 134, 0.18);
            --xy-amber: #f0b34f;
            --xy-amber-soft: rgba(240, 179, 79, 0.18);
            --xy-coral: #ee6f57;
            --xy-coral-soft: rgba(238, 111, 87, 0.18);
            --xy-blue: #5ca4f2;
            --xy-blue-soft: rgba(92, 164, 242, 0.18);
            """
        } else {
            paletteCSS = """
            --xy-bg: #fbfcf9;
            --xy-card: #ffffff;
            --xy-soft: #f2f6f2;
            --xy-ink: #173b32;
            --xy-muted: #5b7268;
            --xy-border: rgba(34, 116, 86, 0.22);
            --xy-green: #1d7a58;
            --xy-green-soft: rgba(29, 122, 88, 0.12);
            --xy-amber: #c97a16;
            --xy-amber-soft: rgba(201, 122, 22, 0.14);
            --xy-coral: #d94f30;
            --xy-coral-soft: rgba(217, 79, 48, 0.13);
            --xy-blue: #276fc4;
            --xy-blue-soft: rgba(39, 111, 196, 0.13);
            """
        }

        return """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: blob:; font-src data:;">
        <style>
        :root {
        \(paletteCSS)
        }
        * { box-sizing: border-box; }
        html, body {
          margin: 0;
          padding: 0;
          background: transparent;
          color: var(--xy-ink);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Rounded", "PingFang SC", "Helvetica Neue", sans-serif;
          font-size: 13px;
          line-height: 1.45;
          overflow-x: hidden;
          -webkit-font-smoothing: antialiased;
          user-select: none;
        }
        #xy-root {
          width: 100%;
          padding: 6px 4px 8px 4px;
        }
        svg {
          max-width: 100%;
          height: auto;
          display: block;
          margin: 0 auto;
        }
        button, .xy-btn {
          appearance: none;
          border: 1px solid var(--xy-border);
          background: var(--xy-soft);
          color: var(--xy-ink);
          font: 600 13.5px/1 -apple-system, "PingFang SC", sans-serif;
          padding: 7px 12px;
          border-radius: 999px;
          cursor: pointer;
          transition: transform 0.12s ease, background 0.15s ease, border-color 0.15s ease;
        }
        button:hover, .xy-btn:hover {
          border-color: var(--xy-green);
          background: var(--xy-green-soft);
        }
        button:active, .xy-btn:active {
          transform: scale(0.97);
        }
        button.primary, .xy-btn.primary {
          background: var(--xy-green);
          color: #ffffff;
          border-color: var(--xy-green);
        }
        input[type="range"] {
          accent-color: var(--xy-green);
          cursor: pointer;
        }
        .xy-controls {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          justify-content: center;
          gap: 8px;
          margin-top: 8px;
        }
        .xy-pill {
          display: inline-flex;
          align-items: center;
          padding: 3px 9px;
          border-radius: 999px;
          font-size: 13.5px;
          font-weight: 600;
          background: var(--xy-green-soft);
          color: var(--xy-green);
        }
        </style>
        <script>
        (function() {
          function post(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xiaoyaStage) {
                window.webkit.messageHandlers.xiaoyaStage.postMessage(payload);
              }
            } catch (e) {}
          }
          window.xiaoya = {
            speak: function(text) { post({ type: "speak", text: String(text || "") }); },
            step: function(index, text) { post({ type: "step", index: Number(index || 0), text: String(text || "") }); }
          };
          window.addEventListener("error", function(ev) {
            post({ type: "error", message: String(ev && ev.message ? ev.message : "脚本运行异常") });
          });
          window.addEventListener("unhandledrejection", function(ev) {
            var reason = ev && ev.reason ? String(ev.reason) : "异步脚本异常";
            post({ type: "error", message: reason });
          });
        })();
        </script>
        </head>
        <body>
        <div id="xy-root">
        \(model.htmlBody)
        </div>
        <script>
        (function() {
          function post(payload) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xiaoyaStage) {
                window.webkit.messageHandlers.xiaoyaStage.postMessage(payload);
              }
            } catch (e) {}
          }
          var lastHeight = 0;
          function reportHeight() {
            var root = document.getElementById("xy-root");
            if (!root) return;
            var h = Math.ceil(root.getBoundingClientRect().height) + 4;
            if (h > 40 && Math.abs(h - lastHeight) >= 2) {
              lastHeight = h;
              post({ type: "resize", height: h });
            }
          }
          if (typeof ResizeObserver !== "undefined") {
            var ro = new ResizeObserver(function() { reportHeight(); });
            ro.observe(document.getElementById("xy-root"));
          }
          window.addEventListener("load", function() {
            reportHeight();
            setTimeout(reportHeight, 120);
            setTimeout(reportHeight, 360);
          });
          setTimeout(reportHeight, 60);
        })();
        </script>
        </body>
        </html>
        """
    }
}

// MARK: - Native SwiftUI Card Host for Sandboxed Interactive Demos

struct ExamInteractiveStageCardView: View {
    let model: ExamInteractiveStageModel

    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredHeight: CGFloat
    @State private var reloadNonce: Int = 0
    @State private var runtimeError: String? = nil
    @State private var showExpandedSheet: Bool = false

    init(model: ExamInteractiveStageModel) {
        self.model = model
        self._measuredHeight = State(initialValue: model.initialHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                Text(model.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("互动演示")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(XiaoyaStudioPalette.forestLight, in: Capsule())

                Button {
                    runtimeError = nil
                    reloadNonce &+= 1
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(XiaoyaStudioPalette.cardSoftSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .help("重置演示")

                Button {
                    showExpandedSheet = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(XiaoyaStudioPalette.cardSoftSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .help("放大查看互动演示")
            }

            if let runtimeError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.warmAmber)
                    Text("互动演示运行遇到小问题：\(runtimeError)")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaStudioPalette.warmAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            SandboxedInteractiveWebView(
                html: ExamInteractiveStageBuilder.buildSandboxedDocument(
                    for: model,
                    isDarkMode: colorScheme == .dark
                ),
                reloadNonce: reloadNonce,
                onResize: { height in
                    let clamped = min(520, max(160, height))
                    if abs(clamped - measuredHeight) >= 2 {
                        measuredHeight = clamped
                    }
                },
                onError: { msg in
                    runtimeError = msg
                }
            )
            .frame(height: measuredHeight)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.36), lineWidth: 1.15)
        )
        .sheet(isPresented: $showExpandedSheet) {
            expandedSheetView
        }
    }

    private var expandedSheetView: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                Text(model.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                Spacer()
                Button("关闭") {
                    showExpandedSheet = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            Divider()
            SandboxedInteractiveWebView(
                html: ExamInteractiveStageBuilder.buildSandboxedDocument(
                    for: model,
                    isDarkMode: colorScheme == .dark
                ),
                reloadNonce: reloadNonce,
                onResize: { _ in },
                onError: { _ in }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(18)
        .frame(width: 760, height: 520)
        .background(XiaoyaStudioPalette.cardSurface)
    }
}

// MARK: - Strict Offline WKWebView Wrapper

private struct SandboxedInteractiveWebView: NSViewRepresentable {
    let html: String
    let reloadNonce: Int
    let onResize: (CGFloat) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResize: onResize, onError: onError)
    }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "xiaoyaStage")

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false

        context.coordinator.lastHTML = html
        context.coordinator.lastNonce = reloadNonce
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onResize = onResize
        context.coordinator.onError = onError
        if context.coordinator.lastHTML != html || context.coordinator.lastNonce != reloadNonce {
            context.coordinator.lastHTML = html
            context.coordinator.lastNonce = reloadNonce
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "xiaoyaStage")
        webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onResize: (CGFloat) -> Void
        var onError: (String) -> Void
        var lastHTML: String = ""
        var lastNonce: Int = 0

        init(onResize: @escaping (CGFloat) -> Void, onError: @escaping (String) -> Void) {
            self.onResize = onResize
            self.onError = onError
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "xiaoyaStage",
                  let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else { return }
            switch type {
            case "resize":
                if let h = dict["height"] as? Double, h.isFinite, h > 40 {
                    DispatchQueue.main.async { [weak self] in
                        self?.onResize(CGFloat(h))
                    }
                } else if let h = dict["height"] as? Int, h > 40 {
                    DispatchQueue.main.async { [weak self] in
                        self?.onResize(CGFloat(h))
                    }
                }
            case "error":
                let msg = (dict["message"] as? String) ?? "脚本运行异常"
                DispatchQueue.main.async { [weak self] in
                    self?.onError(msg)
                }
            default:
                break
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            // Only allow initial local HTML load (`about:blank`); block all external links/redirects.
            if navigationAction.navigationType == .other,
               let url = navigationAction.request.url,
               url.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }
    }
}
