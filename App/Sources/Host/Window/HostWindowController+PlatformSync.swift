import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func startPlatformDesktopSync() {
        guard let sync = platformDesktopSync, persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.attachPlatformSync(sync)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        platformSyncTask?.cancel()
        platformWakeTask?.cancel()
        let currentRegistry = registry
        platformSyncTask = Task {
            await sync.updateAppPolicy(currentRegistry)
            await sync.run(launcherVersion: version)
        }
        platformWakeTask = Task { @MainActor in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                await sync.refreshConnection()
            }
        }
    }

    func startPlatformAppSync() {
        guard persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.hanzi.attachPairing(platformPairingClient)
        XiaoyaOSKernel.shared.englishWord.attachPairing(platformPairingClient)
        let sync = PlatformAppSync(
            pairing: platformPairingClient,
            hostVersion: installedAppManager.hostVersion,
            isAlreadyInstalled: { [weak self] deployment in
                guard let self else { return false }
                return self.installedAppManager.hasCommittedManagedInstallation(
                    appId: deployment.appId,
                    version: deployment.version,
                    deploymentId: deployment.deploymentId
                )
            },
            install: { [weak self] deployment, package in
                await self?.applyManagedApp(deployment, package: package)
            }
        )
        platformAppSyncTask?.cancel()
        platformAppSyncTask = Task { await sync.run() }
        platformStudySyncTask?.cancel()
        let pairing = platformPairingClient
        platformStudySyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if await pairing.syncPendingStudyProgress() {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                }
                if await pairing.syncPendingChineseStudy() {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                    await self?.homeworkController.refresh()
                }
                await pairing.syncPendingHanziLookups()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    func applyManagedApp(
        _ deployment: PlatformAppDeployment, package: URL
    ) async -> Result<Void, PlatformAppInstallFailure>? {
        guard !Task.isCancelled, !appInstallInProgress else { return nil }
        appInstallInProgress = true
        defer { appInstallInProgress = false }

        if !installedAppManager.hasCommittedManagedInstallation(
            appId: deployment.appId, version: deployment.version, deploymentId: deployment.deploymentId
        ) {
            let inspection: StagedAppInspection
            do {
                inspection = try installedAppManager.inspectPackage(at: package, existingAppLookup: { id in
                    self.registry.app(id: id)
                })
            } catch {
                return .failure(.invalidPackage)
            }
            defer { installedAppManager.discardStaged(inspection) }
            guard inspection.manifest.id == deployment.appId,
                  inspection.manifest.version == deployment.version else { return .failure(.packageMismatch) }
            if case .downgrade = inspection.changeKind { return .failure(.downgradeDenied) }
            if let installed = installedAppManager.installedVersion(appId: deployment.appId).flatMap(SemVer.init(parsing:)),
               let requested = SemVer(parsing: deployment.version), installed > requested {
                return .failure(.downgradeDenied)
            }
            guard !Task.isCancelled else { return nil }
            do {
                stopRunningInstances(forAppId: deployment.appId)
                try installedAppManager.commitInstall(inspection, managedInstallId: deployment.deploymentId)
            } catch {
                return .failure(.installFailed)
            }
        }

        let reloaded = await reloadInstalledAppsRuntime(
            notice: "后台已安装 \(deployment.appId) v\(deployment.version)。"
        )
        guard reloaded, registry.app(id: deployment.appId)?.manifest.version == deployment.version else {
            return .failure(.runtimeReloadFailed)
        }
        return .success(())
    }

    func dispatchPlatformDesktopChanged() {
        Task { @MainActor [weak self] in
            await self?.loadGlassDesktopLayout()
            self?.dispatchStatusChangedToHome()
        }
    }

    func startBackgroundSyncLoop() {
        syncLoopTask?.cancel()
        syncLoopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, !Task.isCancelled else { break }
                let drain = await self.syncCoordinator.drainReadyEvents()
                await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                if !drain.ackedEventIds.isEmpty || !drain.quarantinedEventIds.isEmpty {
                    self.dispatchStatusChangedToHome()
                }
            }
        }
    }

    func dispatchStatusChangedToHome(epoch: UInt64? = nil) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let payload = await self.bridgeService.launcherStatusPayload()
            self.glassDesktopViewModel?.applyStatusPayload(payload)
        }
    }
}
