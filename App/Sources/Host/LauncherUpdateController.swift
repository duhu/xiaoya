import AppKit
import Foundation
import XiaoyaPlatform

@MainActor
final class LauncherUpdateController: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case notPaired
        case upToDate(checkedAt: Date)
        case available(LauncherReleaseManifest, trustLevel: LauncherUpdateTrustLevel)
        case downloading(LauncherReleaseManifest, progress: Double)
        case verifying(LauncherReleaseManifest)
        case installing(LauncherReleaseManifest)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastManifest: LauncherReleaseManifest?
    @Published private(set) var lastTrustLevel: LauncherUpdateTrustLevel?

    let currentVersion: String
    let currentBuild: Int
    let bundleIdentifier: String
    let pinnedPublicKeyBase64: String?
    let requiredTeamIdentifier: String?

    private let client: LauncherUpdateClient
    private var backgroundTask: Task<Void, Never>?
    private var bindingObserverTask: Task<Void, Never>?
    private var activeActionTask: Task<Void, Never>?
    private var observedBindingToken: String?
    private var hasObservedInitialBinding = false

    var hasAvailableUpdate: Bool {
        if case .available = state { return true }
        return lastManifest != nil
    }

    var availableVersionSummary: String? {
        guard let manifest = lastManifest else { return nil }
        return "v\(manifest.version) (\(manifest.build))"
    }

    init(
        pairingClient: PlatformPairingClient,
        bundle: Bundle = .main
    ) {
        self.client = LauncherUpdateClient(pairing: pairingClient)
        self.currentVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        self.currentBuild = Int(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 1
        self.bundleIdentifier = bundle.bundleIdentifier ?? "cn.pang.xiaoya.launcher"
        let pubKey = (bundle.object(forInfoDictionaryKey: "XiaoyaUpdatePublicKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.pinnedPublicKeyBase64 = (pubKey?.isEmpty == false) ? pubKey : nil
        let team = (bundle.object(forInfoDictionaryKey: "XiaoyaRequiredTeamIdentifier") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.requiredTeamIdentifier = (team?.isEmpty == false) ? team : nil
    }

    func startBackgroundChecks() {
        guard XiaoyaAppEnvironment.allowsProductionAutoUpdate else {
            // Debug isolation: never auto-poll production OTA updates or replace Dev build
            state = .idle
            return
        }
        if bindingObserverTask == nil {
            bindingObserverTask = Task { [weak self] in
                guard let self else { return }
                let stream = await self.client.bindingIdentityStream()
                for await token in stream {
                    guard !Task.isCancelled else { break }
                    let isInitial = !self.hasObservedInitialBinding
                    self.hasObservedInitialBinding = true
                    guard isInitial || token != self.observedBindingToken else { continue }
                    self.observedBindingToken = token
                    guard !isInitial else { continue }
                    switch self.state {
                    case .downloading, .verifying, .installing:
                        continue
                    default:
                        break
                    }
                    self.lastManifest = nil
                    self.lastTrustLevel = nil
                    if token == nil {
                        self.state = .notPaired
                    } else {
                        self.state = .idle
                        await self.checkForUpdates(userInitiated: false)
                    }
                }
            }
        }
        guard backgroundTask == nil else { return }
        backgroundTask = Task { [weak self] in
            // Wait briefly after launch so pairing/desktop finish bootstrapping first.
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                await self?.checkForUpdates(userInitiated: false)
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
    }

    func stopBackgroundChecks() {
        backgroundTask?.cancel()
        backgroundTask = nil
        bindingObserverTask?.cancel()
        bindingObserverTask = nil
        activeActionTask?.cancel()
        activeActionTask = nil
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard XiaoyaAppEnvironment.allowsProductionAutoUpdate else {
            if userInitiated {
                state = .failed("当前为隔离开发版（\(XiaoyaAppEnvironment.debugBundleIdentifier)），已禁用正式在线更新。")
            }
            return
        }
        switch state {
        case .downloading, .verifying, .installing:
            return
        default:
            break
        }
        if userInitiated {
            state = .checking
        }
        do {
            let result = try await client.checkForUpdate(
                currentVersion: currentVersion,
                currentBuild: currentBuild,
                pinnedPublicKeyBase64: pinnedPublicKeyBase64
            )
            switch result {
            case .notPaired:
                lastManifest = nil
                lastTrustLevel = nil
                if userInitiated { state = .notPaired }
            case .upToDate:
                lastManifest = nil
                lastTrustLevel = nil
                if userInitiated { state = .upToDate(checkedAt: Date()) }
            case let .available(manifest, trustLevel):
                lastManifest = manifest
                lastTrustLevel = trustLevel
                state = .available(manifest, trustLevel: trustLevel)
            }
        } catch {
            if userInitiated {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func downloadAndInstall(
        onPauseSupervision: (@MainActor () async -> Bool)? = nil,
        onResumeSupervision: (@MainActor () async -> Void)? = nil,
        onBeforeExit: @escaping @MainActor () -> Void
    ) {
        guard let manifest = lastManifest else { return }
        switch state {
        case .downloading, .verifying, .installing:
            return
        default:
            break
        }
        activeActionTask?.cancel()
        activeActionTask = Task { [weak self] in
            guard let self else { return }
            LauncherUpdateInstaller.appendLog("downloadAndInstall start target=v\(manifest.version) (\(manifest.build)) current=v\(self.currentVersion) (\(self.currentBuild))")
            self.state = .downloading(manifest, progress: 0)
            var pausedSupervision = false
            do {
                let staged = try await self.client.downloadAndStage(
                    manifest: manifest,
                    expectedBundleIdentifier: self.bundleIdentifier,
                    currentVersion: self.currentVersion,
                    currentBuild: self.currentBuild,
                    requiredTeamIdentifier: self.requiredTeamIdentifier,
                    pinnedPublicKeyBase64: self.pinnedPublicKeyBase64,
                    onManifestRefreshed: { [weak self] refreshed in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.lastManifest = refreshed
                            self.state = .downloading(refreshed, progress: 0)
                        }
                    },
                    onProgress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let activeManifest = self.lastManifest ?? manifest
                            if progress >= 0.995 {
                                self.state = .verifying(activeManifest)
                            } else {
                                self.state = .downloading(activeManifest, progress: progress)
                            }
                        }
                    }
                )
                self.lastManifest = staged.manifest
                LauncherUpdateInstaller.appendLog("staged ok v\(staged.manifest.version) (\(staged.manifest.build)) path=\(staged.appBundleURL.path)")
                self.state = .installing(staged.manifest)
                if let onPauseSupervision {
                    pausedSupervision = await onPauseSupervision()
                    LauncherUpdateInstaller.appendLog("pauseSupervision finished paused=\(pausedSupervision)")
                }
                try await LauncherUpdateInstaller.installAndRelaunchAsync(
                    staged: staged,
                    relaunchArguments: pausedSupervision ? ["--post-update-resume-supervision"] : []
                )
                LauncherUpdateInstaller.appendLog("calling onBeforeExit and NSApp.terminate")
                onBeforeExit()
                NSApp.terminate(nil)
            } catch {
                LauncherUpdateInstaller.appendLog("update failed: \(error.localizedDescription)")
                if pausedSupervision {
                    await onResumeSupervision?()
                }
                self.state = .failed(error.localizedDescription)
            }
        }
    }
}
