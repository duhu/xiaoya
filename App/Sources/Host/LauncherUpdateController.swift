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
    private var activeActionTask: Task<Void, Never>?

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
        activeActionTask?.cancel()
        activeActionTask = nil
    }

    func checkForUpdates(userInitiated: Bool) async {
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
            self.state = .downloading(manifest, progress: 0)
            do {
                let staged = try await self.client.downloadAndStage(
                    manifest: manifest,
                    expectedBundleIdentifier: self.bundleIdentifier,
                    currentVersion: self.currentVersion,
                    currentBuild: self.currentBuild,
                    requiredTeamIdentifier: self.requiredTeamIdentifier,
                    pinnedPublicKeyBase64: self.pinnedPublicKeyBase64,
                    onProgress: { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            if progress >= 0.995 {
                                self.state = .verifying(manifest)
                            } else {
                                self.state = .downloading(manifest, progress: progress)
                            }
                        }
                    }
                )
                self.state = .installing(manifest)
                try LauncherUpdateInstaller.installAndRelaunch(staged: staged)
                onBeforeExit()
                NSApp.terminate(nil)
            } catch {
                self.state = .failed(error.localizedDescription)
            }
        }
    }
}
