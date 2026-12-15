import SwiftUI
import XiaoyaPlatform

@MainActor
struct ParentUpdateSectionView: View {
    @ObservedObject var updateController: LauncherUpdateController
    let onPauseSupervision: @MainActor () async -> Bool
    let onResumeSupervision: @MainActor () async -> Void
    let onPrepareInstallExit: @MainActor () -> Void

    @Environment(\.xiaoyaParentAccent) private var accent

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("当前版本")
                            .font(.system(size: 14.5))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Text("v\(updateController.currentVersion) (Build \(updateController.currentBuild))")
                            .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(XiaoyaPalette.ink)
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(statusColor)
                }
                Spacer()
                Button {
                    Task { await updateController.checkForUpdates(userInitiated: true) }
                } label: {
                    HStack(spacing: 5) {
                        if case .checking = updateController.state {
                            ProgressView().controlSize(.mini)
                        }
                        Text(XiaoyaAppEnvironment.allowsProductionAutoUpdate ? "检查更新" : "开发版已关闭更新")
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .disabled(isBusy || !XiaoyaAppEnvironment.allowsProductionAutoUpdate)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if let manifest = activeManifest {
                XiaoyaHairlineDivider().padding(.leading, 16)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("新版本 v\(manifest.version) (Build \(manifest.build))")
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        trustBadge
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: manifest.byteSize, countStyle: .file))
                            .font(.system(size: 13.5, design: .monospaced))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    if let notes = manifest.releaseNotes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.system(size: 14))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if case let .downloading(_, progress) = updateController.state {
                        VStack(alignment: .leading, spacing: 6) {
                            XiaoyaProgressTrack(value: progress, total: 1.0, accent: accent, height: 5)
                            Text("正在下载更新包… \(Int((progress * 100).rounded()))%")
                                .font(.system(size: 13.5))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    } else if case .verifying = updateController.state {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在校验安装包完整性与官方签名…")
                                .font(.system(size: 14))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    } else if case .installing = updateController.state {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在安装更新并重启小芽学习桌面…")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(accent)
                        }
                    } else {
                        HStack {
                            Spacer()
                            Button("下载并重启更新") {
                                updateController.downloadAndInstall(
                                    onPauseSupervision: onPauseSupervision,
                                    onResumeSupervision: onResumeSupervision,
                                    onBeforeExit: onPrepareInstallExit
                                )
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
        }
    }

    private var activeManifest: LauncherReleaseManifest? {
        switch updateController.state {
        case let .available(m, _), let .downloading(m, _), let .verifying(m), let .installing(m):
            return m
        default:
            return updateController.lastManifest
        }
    }

    private var isBusy: Bool {
        switch updateController.state {
        case .checking, .downloading, .verifying, .installing: return true
        default: return false
        }
    }

    private var statusSubtitle: String {
        switch updateController.state {
        case .idle:
            return "通过已登录的小芽家庭后台自动检查新版本"
        case .checking:
            return "正在向家庭后台查询最新版本…"
        case .notPaired:
            return "尚未登录家庭账号，登录后可在线检查与一键更新"
        case .upToDate:
            return "当前已是最新版本"
        case let .available(manifest, _):
            return "发现可用新版本 v\(manifest.version)，建议空闲时点击更新"
        case .downloading:
            return "正在下载更新包…"
        case .verifying:
            return "正在校验更新包完整性与官方签名…"
        case .installing:
            return "正在替换应用并自动重启…"
        case let .failed(message):
            return message
        }
    }

    private var statusColor: Color {
        switch updateController.state {
        case .failed: return XiaoyaPalette.statusCoral
        case .available, .installing: return XiaoyaAccentContrast(accent).onPaper
        default: return XiaoyaPalette.secondaryInk
        }
    }

    @ViewBuilder
    private var trustBadge: some View {
        let trust = updateController.lastTrustLevel
        let isSigned = trust == .ed25519Verified
        Text(isSigned ? "官方签名已验证" : "完整性校验")
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 3)
            .background(
                (isSigned ? accent : XiaoyaPalette.statusAmber).opacity(0.14),
                in: Capsule()
            )
            .foregroundStyle(isSigned ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusAmber)
    }
}

@MainActor
struct ParentPinAndModeSectionView: View {
    @Binding var pinSource: ParentAuthSource
    let isAdminPolicyLocked: Bool
    @Binding var kioskEnabledByDefault: Bool
    let onChangeUserPin: (String) throws -> Void
    let onToggleKioskDefault: (Bool) throws -> Void

    @Environment(\.xiaoyaParentAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isEditingPin = false
    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var feedback = ""
    @State private var feedbackIsError = false

    private var pinStatusSubtitle: String {
        switch pinSource {
        case .admin:
            return "由系统管理员（/Library）策略托管，本机不可直接覆盖"
        case .user:
            return "已配置本机家长 PIN，可随时修改"
        case .none:
            return "尚未配置本机家长 PIN，建议立即设置至少 6 位 PIN"
        }
    }

    private var canSavePin: Bool {
        newPin.count >= 6 && confirmPin.count >= 6
    }

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Local Parent PIN Management
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("本机家长 PIN")
                        .font(XiaoyaType.rounded(15, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(pinStatusSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                if pinSource == .admin {
                    Text("管理员策略锁定")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                } else {
                    Button(isEditingPin ? "收起" : (pinSource == .user ? "修改 PIN" : "设置 PIN")) {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                            isEditingPin.toggle()
                            if !isEditingPin {
                                newPin = ""
                                confirmPin = ""
                            }
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: pinSource == .none, compact: true))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if isEditingPin && pinSource != .admin {
                XiaoyaHairlineDivider().padding(.leading, 16)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        SecureField("新 PIN（至少 6 位）", text: $newPin)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 14))
                        SecureField("再次输入确认", text: $confirmPin)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 14))
                            .onSubmit { saveNewPin() }
                    }
                    HStack(spacing: 8) {
                        Text("保存后立即生效，用于验证本机家长权限。")
                            .font(.system(size: 13))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                        Button("取消") {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                                isEditingPin = false
                                newPin = ""
                                confirmPin = ""
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                        Button("保存新 PIN") {
                            saveNewPin()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(!canSavePin)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(XiaoyaPalette.subtleSurface)
            }

            XiaoyaHairlineDivider().padding(.leading, 16)

            // Row 2: Default Kiosk Mode
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("默认全屏学习模式（Kiosk）")
                        .font(XiaoyaType.rounded(15, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(isAdminPolicyLocked ? "由 /Library 管理员策略锁定" : "切换后立即生效并记住偏好")
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { kioskEnabledByDefault },
                    set: { next in
                        do {
                            try onToggleKioskDefault(next)
                            kioskEnabledByDefault = next
                            feedback = next ? "已切换为全屏学习模式" : "已切换为普通窗口模式"
                            feedbackIsError = false
                        } catch {
                            feedback = error.localizedDescription
                            feedbackIsError = true
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(accent)
                .disabled(isAdminPolicyLocked)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if !feedback.isEmpty {
                XiaoyaHairlineDivider().padding(.leading, 16)
                HStack(spacing: 6) {
                    Image(systemName: feedbackIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(feedbackIsError ? XiaoyaPalette.statusCoral : accent)
                    Text(feedback)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(feedbackIsError ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func saveNewPin() {
        guard newPin.count >= 6 else {
            feedback = "家长 PIN 至少需要 6 位字符。"
            feedbackIsError = true
            return
        }
        guard newPin.utf8.count <= ParentPinVerifier.maxPINBytes else {
            feedback = "家长 PIN 长度不能超过 128 字节。"
            feedbackIsError = true
            return
        }
        guard newPin == confirmPin else {
            feedback = "两次输入的 PIN 不一致，请重新核对。"
            feedbackIsError = true
            return
        }
        do {
            try onChangeUserPin(newPin)
            pinSource = .user
            newPin = ""
            confirmPin = ""
            isEditingPin = false
            feedback = "本机家长 PIN 已更新"
            feedbackIsError = false
        } catch {
            feedback = "保存 PIN 失败：\(error.localizedDescription)"
            feedbackIsError = true
        }
    }
}
