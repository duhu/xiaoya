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
                hideSimulatedAppWindow(clearSession: true)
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

            dispatchStatusChangedToHome()
            if let grant {
                guard await coordinator.validateParentGrant(grantId: grant.grantId) else { return true }
                if let vm = activeParentCenterVM, vm.grant.grantId == grant.grantId {
                    vm.update(
                        managedApps: buildManagedAppRows(),
                        diagnostics: buildSystemDiagnostics(),
                        notice: notice,
                        isError: false
                    )
                }
            } else if let vm = activeParentCenterVM,
                      await coordinator.validateParentGrant(grantId: vm.grant.grantId) {
                vm.update(
                    managedApps: buildManagedAppRows(),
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
                    managedApps: buildManagedAppRows(),
                    diagnostics: buildSystemDiagnostics(),
                    notice: "重载应用目录失败：\(error.localizedDescription)",
                    isError: true
                )
            }
            return false
        }
    }

    func buildSystemDiagnostics() -> ParentSystemDiagnostics {
        let hasAdminPin = adminStore.loadParentAuthRecord() != nil
        let endpoints = loopbackServer.activeEndpointsSnapshot()
            .sorted { $0.key < $1.key }
            .map { (appId: $0.key, port: $0.value) }
        return ParentSystemDiagnostics(
            runModeText: "\(isKioskMode ? "Kiosk 全屏学习模式" : "Dev 普通窗口模式")\(isSupervised ? "（受监督）" : "")",
            policySourceText: policySource.rawValue,
            pinStatusText: hasAdminPin
                ? "已配置管理员 PBKDF2 凭证"
                : (isDevFeaturesEnabled ? "未配置（Dev 模式调试 PIN: 2468）" : "未配置（需管理员初始化）"),
            launchAgentStatusText: launchAgentManager.status().rawValue,
            screenCount: NSScreen.screens.count,
            guiSessionId: "\(GuiSessionIdentifier.currentSessionId())",
            policyDiagnostic: policyDiagnostic,
            registrationDiagnostics: registry.diagnostics.map { "[\($0.code)] \($0.appId ?? "-")：\($0.message)" },
            desktopDiagnostic: fileDesktopStore?.latestRecoveryDiagnosticSnapshot(),
            loopbackEndpoints: endpoints
        )
    }

    func buildManagedAppRows() -> [ManagedAppRowModel] {
        let ports = loopbackServer.activeEndpointsSnapshot()
        return discoveredApps.map { entry in
            let id = entry.id
            let sourceLabel: String
            if entry.isInstalled && entry.isBundled {
                sourceLabel = "已升级覆盖内置"
            } else if entry.isInstalled {
                sourceLabel = "已安装"
            } else {
                sourceLabel = "系统内置"
            }
            let widgetSizeSummary: String? = entry.manifest.desktopWidget.flatMap { spec in
                guard spec.enabled else { return nil }
                return "默认 \(spec.defaultColSpan)×\(spec.defaultRowSpan)（最小 \(spec.minColSpan)×\(spec.minRowSpan)）"
            }
            return ManagedAppRowModel(
                id: id,
                name: entry.manifest.name,
                version: entry.manifest.version,
                category: entry.manifest.category,
                iconFileURL: entry.iconFileURL,
                sourceLabel: sourceLabel,
                isEnabled: entry.isEnabled,
                isInstalled: entry.isInstalled,
                isBundled: entry.isBundled,
                hasRollback: installedAppManager.hasRollback(appId: id),
                supportsDesktopWidgetManifest: entry.manifest.desktopWidget?.enabled == true,
                allowDesktopWidget: entry.allowDesktopWidget,
                capabilities: entry.effectiveCapabilities.sorted { $0.rawValue < $1.rawValue },
                connectOrigins: entry.effectiveConnectOrigins,
                loopbackPort: ports[id],
                widgetSizeSummary: widgetSizeSummary
            )
        }
    }

    func handleToggleAppPolicy(appId: String, enabled: Bool?, allowDesktopWidget: Bool?, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            guard let entry = self.discoveredApps.first(where: { $0.id == appId }) else { return }
            let existingRule = self.effectivePolicy.apps[appId]
            let nextEnabled = enabled ?? (existingRule?.enabled ?? entry.isEnabled)
            let nextWidget = allowDesktopWidget ?? (existingRule?.allowDesktopWidget ?? entry.allowDesktopWidget)
            let updatedRule = AppPolicyRule(
                enabled: nextEnabled,
                minVersion: existingRule?.minVersion,
                allowedCapabilities: existingRule?.allowedCapabilities ?? entry.manifest.capabilities,
                allowDesktopWidget: nextWidget,
                allowedConnectOrigins: existingRule?.allowedConnectOrigins ?? entry.manifest.connectOrigins
            )
            do {
                try self.installedAppManager.setPolicyOverride(appId: appId, rule: updatedRule)
                if !nextEnabled || !nextWidget {
                    self.stopRunningInstances(forAppId: appId)
                }
                let statusDesc = nextEnabled
                    ? (nextWidget ? "已启用并允许桌面实时运行" : "已启用（仅全屏打开）")
                    : "已停用（已从儿童端隐藏）"
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "「\(entry.manifest.name)」\(statusDesc)"
                )
            } catch {
                self.activeParentCenterVM?.update(
                    managedApps: self.buildManagedAppRows(),
                    diagnostics: self.buildSystemDiagnostics(),
                    notice: "更新策略失败：\(error.localizedDescription)",
                    isError: true
                )
            }
        }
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
                _ = self.presentAlert(title: "正在安装应用，请稍后再试", message: "")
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
                _ = self.presentAlert(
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
                detail += "\n⚠ 新增权限：\(added)"
            }
            if !inspection.addedConnectOrigins.isEmpty {
                detail += "\n⚠ 新增外联域名：\(inspection.addedConnectOrigins.joined(separator: "、"))"
            }

            let response = self.presentAlert(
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
                _ = self.presentAlert(title: "安装失败", message: error.localizedDescription, style: .critical)
            }
        }
    }

    func presentAlert(
        title: String,
        message: String,
        style: NSAlert.Style = .informational,
        buttons: [String] = ["好"]
    ) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        for title in buttons {
            alert.addButton(withTitle: title)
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

            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            self.inspectAndInstallPackage(at: selectedURL, cleanupSourceAfter: false, grant: grant)
        }
    }

    func handleRollbackInstalledApp(appId: String, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let confirm = self.presentAlert(
                title: "回滚应用「\(appId)」？",
                message: "将切回更新前备份的上一版本，学习数据保持不变。",
                style: .informational,
                buttons: ["确认回滚", "取消"]
            )
            guard confirm == .alertFirstButtonReturn else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            do {
                self.stopRunningInstances(forAppId: appId)
                try self.installedAppManager.rollback(appId: appId)
                await self.reloadInstalledAppsRuntime(
                    reopenParentConsole: grant,
                    notice: "已将 \(appId) 回滚至上一版本，桌面已实时刷新。"
                )
            } catch let AppInstallError.rollbackRequiresApproval(_, addedCaps, addedOrigins) {
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                var detail = "该旧版备份缺少历史授权快照，恢复后需要授予以下权限：\n"
                if !addedCaps.isEmpty {
                    detail += "• 能力：\(addedCaps.map(\.rawValue).sorted().joined(separator: "、"))\n"
                }
                if !addedOrigins.isEmpty {
                    detail += "• 外联：\(addedOrigins.joined(separator: "、"))\n"
                }
                let approve = self.presentAlert(
                    title: "家长权限审批：恢复「\(appId)」旧版权限？",
                    message: detail,
                    style: .warning,
                    buttons: ["批准并完成回滚", "取消"]
                )
                guard approve == .alertFirstButtonReturn else { return }
                guard await self.verifyParentGrantOrDismiss(grant) else { return }
                do {
                    try self.installedAppManager.rollback(appId: appId, approveLegacyEscalation: true)
                    await self.reloadInstalledAppsRuntime(
                        reopenParentConsole: grant,
                        notice: "已批准权限并将 \(appId) 回滚至上一版本，桌面已实时刷新。"
                    )
                } catch {
                    _ = self.presentAlert(title: "回滚失败", message: error.localizedDescription, style: .warning)
                }
            } catch {
                _ = self.presentAlert(title: "回滚失败", message: error.localizedDescription, style: .warning)
            }
        }
    }

    func handleUninstallInstalledApp(appId: String, grant: ParentAuthGrant) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }

            let isOverride = self.bundledAppIds.contains(appId)
            let tip = isOverride
                ? "该应用同时存在系统内置版，卸载后将恢复为系统内置版本。"
                : "卸载后桌面将移除该应用入口。"
            let response = self.presentAlert(
                title: "卸载应用「\(appId)」",
                message: "\(tip)\n请选择是否同时清理该应用的本地学习数据（localStorage / IndexedDB / SQLite 文档）：",
                style: .warning,
                buttons: ["仅卸载（保留学习数据）", "彻底卸载并清除数据", "取消"]
            )
            guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
            guard await self.verifyParentGrantOrDismiss(grant) else { return }
            let wipeData = (response == .alertSecondButtonReturn)

            do {
                self.stopRunningInstances(forAppId: appId)
                _ = try self.installedAppManager.uninstall(appId: appId)
                if wipeData {
                    try? await self.documentStore.deleteAppData(appId: appId)
                    try? await self.platformPairingClient.clearStudyProgress(appId: appId)
                    let storeId = AppDataStoreIdentity.uuid(forAppId: appId)
                    try? await WKWebsiteDataStore.remove(forIdentifier: storeId)
                }
                let msg = wipeData
                    ? "已彻底卸载 \(appId) 并清除其本地数据，桌面已实时刷新。"
                    : "已卸载 \(appId)（学习数据已保留），桌面已实时刷新。"
                await self.reloadInstalledAppsRuntime(reopenParentConsole: grant, notice: msg)
            } catch {
                _ = self.presentAlert(title: "卸载失败", message: error.localizedDescription, style: .critical)
            }
        }
    }
}
