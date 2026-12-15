import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func stopRunningInstances(forAppId appId: String) {
        let matchingWidgetIds = embeddedAppIds.compactMap { $0.value == appId ? $0.key : nil }
        let epochs = matchingWidgetIds.compactMap { embeddedEpochs[$0] }
        for widgetId in matchingWidgetIds {
            if let container = embeddedContainers.removeValue(forKey: widgetId) {
                container.teardown()
            }
            if let hostView = embeddedHostViews.removeValue(forKey: widgetId) {
                hostView.removeFromSuperview()
            }
            embeddedEpochs.removeValue(forKey: widgetId)
            embeddedFrames.removeValue(forKey: widgetId)
            embeddedAppIds.removeValue(forKey: widgetId)
            if expandedWidgetId == widgetId {
                expandedWidgetId = nil
                teardownWebAppStage(clearSession: true)
                setHomeSurfaceHidden(false)
            }
        }
        activeAppTracker.setEmbeddedAppIds(Set(embeddedAppIds.values))
        loopbackServer?.stop(appId: appId)
        if !epochs.isEmpty {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let effects = await coordinator.handle(.clearDesktopActivity(epochs: epochs))
                apply(effects: effects)
            }
        }
    }

    func verifyParentGrantOrDismiss(_ grant: ParentAuthGrant) async -> Bool {
        let result = await coordinator.authorizeParentAction(grantId: grant.grantId)
        if !result.effects.isEmpty {
            apply(effects: result.effects)
        }
        return result.allowed
    }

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

    @discardableResult
    func reloadInstalledAppsRuntime(
        reopenParentConsole grant: ParentAuthGrant? = nil,
        notice: String? = nil
    ) async -> Bool {
        do {
            let loaded = try BundledRegistryLoader.load(
                layout: assetsLayout,
                adminStore: adminStore,
                installedAppManager: installedAppManager
            )
            self.registry = loaded.registry
            self.bundledAppIds = loaded.bundledAppIds
            self.installedAppIds = loaded.installedAppIds
            self.discoveredApps = loaded.discoveredApps
            self.effectivePolicy = loaded.policy
            self.policySource = loaded.policySource
            self.policyDiagnostic = loaded.policyDiagnostic

            let updatedServer = buildAssetServer(layout: assetsLayout, appRoots: loaded.appRootsById)
            schemeHandler.updateServer(updatedServer)
            loopbackServer.updateAssetServer(updatedServer)
            await bridgeService.updateRegistry(loaded.registry)
            await router.updateRegistry(loaded.registry)
            glassDesktopViewModel?.apps = discoveredApps
            windowManager.syncWebApps(discoveredApps.map(\.manifest))

            dispatchStatusChangedToHome()
            if let grant {
                guard await coordinator.validateParentGrant(grantId: grant.grantId) else { return true }
                if let vm = activeParentCenterVM, vm.grant.grantId == grant.grantId {
                    vm.update(
                        syncedAppsCount: discoveredApps.count,
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice,
                        isError: false
                    )
                }
            } else if let vm = activeParentCenterVM,
                      await coordinator.validateParentGrant(grantId: vm.grant.grantId) {
                vm.update(
                    syncedAppsCount: discoveredApps.count,
                    diagnostics: buildSystemDiagnostics(),
                    notice: notice,
                    isError: false
                )
            }
            return true
        } catch {
            if let grant, !(await coordinator.validateParentGrant(grantId: grant.grantId)) {
                return false
            }
            if let vm = activeParentCenterVM,
               grant == nil || vm.grant.grantId == grant?.grantId {
                vm.update(
                    syncedAppsCount: discoveredApps.count,
                    diagnostics: buildSystemDiagnostics(),
                    notice: "重载应用目录失败：\(error.localizedDescription)",
                    isError: true
                )
            }
            return false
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
        let endpoints = loopbackServer.activeEndpointsSnapshot()
            .sorted { $0.key < $1.key }
            .map { (appId: $0.key, port: $0.value) }
        return ParentSystemDiagnostics(
            runModeText: "\(isKioskMode ? "Kiosk 全屏学习模式" : "普通窗口模式")\(isSupervised ? "（受监督）" : "")",
            policySourceText: policySource.rawValue,
            pinStatusText: pinText,
            launchAgentStatusText: launchAgentManager.status().rawValue,
            screenCount: NSScreen.screens.count,
            guiSessionId: "\(GuiSessionIdentifier.currentSessionId())",
            policyDiagnostic: policyDiagnostic,
            registrationDiagnostics: registry.diagnostics.map { "[\($0.code)] \($0.appId ?? "-")：\($0.message)" },
            desktopDiagnostic: fileDesktopStore?.latestRecoveryDiagnosticSnapshot(),
            loopbackEndpoints: endpoints
        )
    }

    func inspectAndInstallPackage(at selectedURL: URL, cleanupSourceAfter: Bool = false, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            defer {
                if cleanupSourceAfter {
                    try? FileManager.default.removeItem(at: selectedURL)
                }
            }
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            guard !self.appInstallInProgress else {
                _ = await self.presentAlertAsync(title: "正在安装应用，请稍后再试", message: "")
                return
            }
            self.appInstallInProgress = true
            defer { self.appInstallInProgress = false }

            let inspection: StagedAppInspection
            do {
                inspection = try self.installedAppManager.inspectPackage(
                    at: selectedURL,
                    existingAppLookup: { [weak self] id in self?.registry.app(id: id) }
                )
            } catch {
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                _ = await self.presentAlertAsync(
                    title: "应用包校验未通过",
                    message: error.localizedDescription,
                    style: .warning
                )
                return
            }

            let m = inspection.manifest
            let actionDesc: String
            switch inspection.changeKind {
            case .freshInstall:
                actionDesc = "新安装（v\(m.version)）"
            case let .upgrade(from):
                actionDesc = "升级版本（v\(from) → v\(m.version)，自动保留学习数据并备份旧版可回滚）"
            case let .reinstallSameVersion(ver):
                actionDesc = "同版本覆盖重装（v\(ver)）"
            case let .downgrade(from):
                actionDesc = "版本回退（v\(from) → v\(m.version)）"
            }

            let capsText = m.capabilities.isEmpty
                ? "无额外敏感权限（仅本地独立运行）"
                : m.capabilities.map(\.rawValue).sorted().joined(separator: "、")
            let originsText = m.connectOrigins.isEmpty
                ? "纯离线运行（无外联域名）"
                : m.connectOrigins.joined(separator: "、")
            let widgetText = (m.desktopWidget?.enabled == true) ? "支持桌面实时运行卡片" : "仅全屏打开"

            var detail = """
            应用名称：\(m.name) (\(m.id))
            变更类型：\(actionDesc)
            文件数量：\(inspection.fileCount) 个（已通过 CSP / 路径安全 / 扩展名白名单校验）
            桌面形态：\(widgetText)
            申请能力：\(capsText)
            外联白名单：\(originsText)
            """
            if !inspection.addedCapabilities.isEmpty {
                let added = inspection.addedCapabilities.map(\.rawValue).sorted().joined(separator: "、")
                detail += "\n[注意] 新增权限：\(added)"
            }
            if !inspection.addedConnectOrigins.isEmpty {
                detail += "\n[注意] 新增外联域名：\(inspection.addedConnectOrigins.joined(separator: "、"))"
            }

            let response = await self.presentAlertAsync(
                title: "家长权限审批：确认安装/更新「\(m.name)」？",
                message: detail,
                style: .informational,
                buttons: ["确认安装并生效", "取消"]
            )
            guard response == .alertFirstButtonReturn else {
                self.installedAppManager.discardStaged(inspection)
                return
            }

            // Re-verify parent grant after the modal approval dialog in case it expired during review.
            guard await self.verifyParentGrantOrDismiss(grant) else {
                self.installedAppManager.discardStaged(inspection)
                return
            }

            do {
                self.stopRunningInstances(forAppId: m.id)
                try self.installedAppManager.commitInstall(inspection)
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "已生效：\(m.name) (v\(m.version))，桌面目录已实时刷新。"
                )
            } catch {
                self.installedAppManager.discardStaged(inspection)
                _ = await self.presentAlertAsync(title: "安装失败", message: error.localizedDescription, style: .critical)
            }
        }
    }

    func presentAlertAsync(
        title: String,
        message: String,
        style: NSAlert.Style = .informational,
        buttons: [String] = ["好"]
    ) async -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        for buttonTitle in buttons {
            alert.addButton(withTitle: buttonTitle)
        }
        if let targetWindow = activeSheetWindow ?? window {
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: targetWindow) { response in
                    continuation.resume(returning: response)
                }
            }
        }
        return alert.runModal()
    }

    func handleInstallOrUpdateLocalApp(grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let panel = NSOpenPanel()
            panel.title = "选择要安装或更新的小芽应用（目录 / .zip / .xiaoyaapp）"
            panel.message = "支持外部构建好的应用文件夹，或打包好的 .zip / .xiaoyaapp 单文件应用包。"
            panel.prompt = "校验并预览权限"
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            var types: [UTType] = [.folder, .zip]
            if let xiaoyaPkg = UTType(filenameExtension: "xiaoyaapp") {
                types.append(xiaoyaPkg)
            }
            panel.allowedContentTypes = types

            let response: NSApplication.ModalResponse
            if let targetWindow = self.activeSheetWindow ?? self.window {
                response = await withCheckedContinuation { continuation in
                    panel.beginSheetModal(for: targetWindow) { modalResponse in
                        continuation.resume(returning: modalResponse)
                    }
                }
            } else {
                response = panel.runModal()
            }
            guard response == .OK, let selectedURL = panel.url else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            self.inspectAndInstallPackage(at: selectedURL, cleanupSourceAfter: false, grant: grant)
        }
    }
}
