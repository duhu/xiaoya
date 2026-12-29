import AppKit
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func startPlatformDesktopSync() {
        guard let sync = platformDesktopSync, persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.attachPlatformSync(sync)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        platformSyncTask?.cancel()
        platformWakeTask?.cancel()
        platformSyncTask = Task {
            await sync.run(launcherVersion: version)
        }
        platformWakeTask = Task { @MainActor in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                await sync.refreshConnection()
            }
        }
    }

    func startPlatformStudySync() {
        guard persistentDatabaseError == nil, !startInRecoveryMode else { return }
        XiaoyaOSKernel.shared.hanzi.attachPairing(platformPairingClient)
        XiaoyaOSKernel.shared.englishWord.attachPairing(platformPairingClient)
        platformStudySyncTask?.cancel()
        let pairing = platformPairingClient
        platformStudySyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if await pairing.syncPendingChineseStudy() {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                    await self?.homeworkController.refresh()
                }
                await pairing.syncPendingHanziLookups()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    func dispatchPlatformDesktopChanged() {
        Task { @MainActor [weak self] in
            await self?.loadGlassDesktopLayout()
            self?.dispatchStatusChangedToHome()
        }
    }

    func startBackgroundSyncLoop() {
        syncLoopTask?.cancel()
        syncLoopTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { break }
                await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
            }
        }
    }

    func dispatchStatusChangedToHome(epoch: UInt64? = nil) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let payload = await self.desktopService.launcherStatusPayload()
            self.glassDesktopViewModel?.applyStatusPayload(payload)
        }
    }
}
