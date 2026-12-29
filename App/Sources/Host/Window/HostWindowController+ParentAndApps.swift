import AppKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func scheduleParentGrantExpiry(for grant: ParentAuthGrant) {
        parentGrantExpiryTask?.cancel()
        let remaining = max(0, grant.expiresAt.timeIntervalSinceNow)
        let grantId = grant.grantId
        parentGrantExpiryTask = Task { @MainActor [weak self] in
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining + 0.05))
            }
            guard let self, !Task.isCancelled else { return }
            let effects = await self.coordinator.handle(.parentGrantExpired(grantId: grantId))
            if !effects.isEmpty {
                self.apply(effects: effects)
            }
        }
    }

    func buildSystemDiagnostics() -> ParentSystemDiagnostics {
        let authState = adminStore.loadParentAuthState()
        let pinText: String = {
            switch authState.source {
            case .admin: return "已配置（/Library 管理员策略）"
            case .user: return "已配置（本机家长 PIN）"
            case .none: return isDevFeaturesEnabled ? "未配置（开发模式调试 PIN: 2468）" : "未配置"
            }
        }()
        return ParentSystemDiagnostics(
            runModeText: "\(isKioskMode ? "Kiosk 全屏学习模式" : "普通窗口模式")\(isSupervised ? "（受监督）" : "")",
            policySourceText: policySource.rawValue,
            pinStatusText: pinText,
            launchAgentStatusText: launchAgentManager.status().rawValue,
            screenCount: NSScreen.screens.count,
            guiSessionId: "\(GuiSessionIdentifier.currentSessionId())",
            policyDiagnostic: policyDiagnostic,
            desktopDiagnostic: fileDesktopStore?.latestRecoveryDiagnosticSnapshot()
        )
    }
}
