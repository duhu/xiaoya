import CryptoKit
import Foundation

public enum AppDisplayMode: String, Sendable, Equatable, Codable {
    case widget
    case fullscreen
}

/// Deterministic, per-app persistent WKWebsiteDataStore identifier generator.
/// Each controlled app gets its own isolated persistent WebKit store so external
/// web apps keep localStorage/IndexedDB across restarts without code changes.
public enum AppDataStoreIdentity {
    private static let namespacePrefix = "xiaoya.controlled-app.datastore.v1:"

    public static func uuid(forAppId appId: String) -> UUID {
        let normalized = appId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data((namespacePrefix + normalized).utf8))
        var bytes = Array(digest.prefix(16))
        // Set RFC 4122 version 5 & variant bits for a well-formed deterministic UUID.
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: tuple)
    }
}

/// Generates host-injected DOM attributes & CSS custom properties so any controlled web app
/// (with or without @xiaoya/bridge-sdk) knows its current display mode and corner safe insets.
public enum HostDisplayModeScript {
    public static func bootstrapScriptSource(
        mode: AppDisplayMode,
        cornerRadius: Double
    ) -> String {
        let modeLiteral = mode.rawValue
        let topInset = mode == .widget ? 44 : 0
        let rightInset = mode == .widget ? 44 : 0
        let radius = max(0, Int(cornerRadius.rounded()))
        let glassFlag = mode == .widget ? "1" : "0"
        return """
        (function() {
          var apply = function() {
            var root = document.documentElement;
            if (!root) return;
            root.dataset.xiaoyaMode = "\(modeLiteral)";
            root.dataset.xiaoyaGlass = "\(glassFlag)";
            root.style.setProperty("--xiaoya-mode", "\(modeLiteral)");
            root.style.setProperty("--xiaoya-glass-host", "\(glassFlag)");
            root.style.setProperty("--xiaoya-corner-inset-top", "\(topInset)px");
            root.style.setProperty("--xiaoya-corner-inset-right", "\(rightInset)px");
            root.style.setProperty("--xiaoya-widget-radius", "\(radius)px");
            if (!document.getElementById("__xiaoya-host-native-polish")) {
              var st = document.createElement("style");
              st.id = "__xiaoya-host-native-polish";
              st.textContent = [
                "html, body { -webkit-font-smoothing: antialiased; -webkit-tap-highlight-color: transparent; }",
                "html[data-xiaoya-mode='widget'] ::-webkit-scrollbar { width: 6px; height: 6px; }",
                "html[data-xiaoya-mode='widget'] ::-webkit-scrollbar-track { background: transparent; }",
                "html[data-xiaoya-mode='widget'] ::-webkit-scrollbar-thumb { background: rgba(20, 42, 34, 0.22); border-radius: 999px; }",
                "html[data-xiaoya-mode='widget'] ::-webkit-scrollbar-thumb:hover { background: rgba(20, 42, 34, 0.36); }"
              ].join("\\n");
              (document.head || root).appendChild(st);
            }
          };
          apply();
          if (document.readyState === "loading") {
            document.addEventListener("DOMContentLoaded", apply, { once: true });
          }
        })();
        """
    }

    public static func updateScriptSource(
        mode: AppDisplayMode,
        cornerRadius: Double
    ) -> String {
        let modeLiteral = mode.rawValue
        let topInset = mode == .widget ? 44 : 0
        let rightInset = mode == .widget ? 44 : 0
        let radius = max(0, Int(cornerRadius.rounded()))
        let glassFlag = mode == .widget ? "1" : "0"
        return """
        (function() {
          var root = document.documentElement;
          if (root) {
            root.dataset.xiaoyaMode = "\(modeLiteral)";
            root.dataset.xiaoyaGlass = "\(glassFlag)";
            root.style.setProperty("--xiaoya-mode", "\(modeLiteral)");
            root.style.setProperty("--xiaoya-glass-host", "\(glassFlag)");
            root.style.setProperty("--xiaoya-corner-inset-top", "\(topInset)px");
            root.style.setProperty("--xiaoya-corner-inset-right", "\(rightInset)px");
            root.style.setProperty("--xiaoya-widget-radius", "\(radius)px");
          }
          try {
            window.dispatchEvent(new CustomEvent("xiaoya:displaymodechange", {
              detail: { mode: "\(modeLiteral)", cornerRadius: \(radius), glassHost: \(glassFlag == "1" ? "true" : "false") }
            }));
          } catch (_) {}
          try {
            if (typeof window.__xiaoyaHostDispatch === "function") {
              window.__xiaoyaHostDispatch({
                type: "lifecycle.displayModeChanged",
                mode: "\(modeLiteral)",
                cornerRadius: \(radius)
              });
            }
          } catch (_) {}
        })();
        """
    }
}
