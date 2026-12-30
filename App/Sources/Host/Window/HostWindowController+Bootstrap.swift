import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

extension HostWindowController {
    func configureLayout() {
        guard let window else { return }
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = contentHost

        stageContainerView.translatesAutoresizingMaskIntoConstraints = false
        bootOverlay.font = .systemFont(ofSize: 18, weight: .medium)
        bootOverlay.alignment = .center
        bootOverlay.translatesAutoresizingMaskIntoConstraints = false

        contentHost.addSubview(stageContainerView)
        contentHost.addSubview(bootOverlay)

        NSLayoutConstraint.activate([
            stageContainerView.topAnchor.constraint(equalTo: contentHost.topAnchor),
            stageContainerView.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            stageContainerView.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            stageContainerView.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),

            bootOverlay.centerXAnchor.constraint(equalTo: stageContainerView.centerXAnchor),
            bootOverlay.centerYAnchor.constraint(equalTo: stageContainerView.centerYAnchor)
        ])
    }

    func bootstrapRuntime(policyResult: ResolvedPolicyResult?) {
        if let loaded = policyResult ?? (try? adminStore.loadEffectivePolicy(fallbackBundledURL: Self.resolveDefaultPolicyURL())) {
            self.effectivePolicy = loaded.policy
            self.policySource = loaded.source
            self.policyDiagnostic = loaded.diagnosticMessage
            if let diag = loaded.diagnosticMessage {
                NSLog("[XiaoyaLauncher][POLICY_FAIL_CLOSED] %@", diag)
            }
        }

        if let fileDesktopStore {
            platformDesktopSync = PlatformDesktopSync(
                pairing: platformPairingClient,
                rootDirectory: fileDesktopStore.rootDirectory,
                onChange: { [weak self] in
                    await self?.dispatchPlatformDesktopChanged()
                },
                onRemoteCommand: { command in
                    await MainActor.run {
                        XiaoyaOSKernel.shared.handleRemoteCommand(command)
                    }
                },
                onGrowthScopeChanged: { [weak self] scope in
                    await MainActor.run {
                        XiaoyaOSKernel.shared.handleGrowthScopeChanged(scope)
                        self?.homeworkController.setScope(scope)
                        self?.chineseStudyController.setScope(scope)
                        self?.mathStudyController.setScope(scope)
                        self?.englishStudyController.setScope(scope)
                        self?.learningResourcesController.setScope(scope)
                    }
                }
            )
        }

        self.desktopService = NativeDesktopService(
            desktopStore: self.desktopStore,
            platformDesktopSync: platformDesktopSync,
            nativeDockHandler: { [weak self] command in
                guard let self else { return .object(["available": .bool(false)]) }
                return try await self.performNativeDockCommand(command)
            }
        )
    }
}
