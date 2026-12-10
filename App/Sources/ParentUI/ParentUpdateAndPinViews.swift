import SwiftUI
import XiaoyaPlatform

@MainActor
struct ParentUpdateSectionView: View {
    @ObservedObject var updateController: LauncherUpdateController
    let onPauseSupervision: @MainActor () async -> Bool
    let onResumeSupervision: @MainActor () async -> Void
    let onPrepareInstallExit: @MainActor () -> Void

    private let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
    private let ink = Color(red: 0.10, green: 0.18, blue: 0.15)
    private let muted = Color(red: 0.36, green: 0.44, blue: 0.41)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("当前版本")
                            .font(.system(size: 13))
                            .foregroundStyle(muted)
                        Text("v\(updateController.currentVersion) (Build \(updateController.currentBuild))")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ink)
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 11.5))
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
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.05), in: Capsule())
                    .foregroundStyle(XiaoyaAppEnvironment.allowsProductionAutoUpdate ? ink : muted)
                }
                .buttonStyle(.plain)
                .disabled(isBusy || !XiaoyaAppEnvironment.allowsProductionAutoUpdate)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if let manifest = activeManifest {
                Divider().opacity(0.5).padding(.leading, 16)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("新版本 v\(manifest.version) (Build \(manifest.build))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ink)
                        trustBadge
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: manifest.byteSize, countStyle: .file))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(muted)
                    }

                    if let notes = manifest.releaseNotes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if case let .downloading(_, progress) = updateController.state {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: progress)
                                .tint(accent)
                            Text("正在下载更新包… \(Int((progress * 100).rounded()))%")
                                .font(.system(size: 11.5))
                                .foregroundStyle(muted)
                        }
                    } else if case .verifying = updateController.state {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在校验 SHA-256、Ed25519 签名与代码签名…")
                                .font(.system(size: 12))
                                .foregroundStyle(muted)
                        }
                    } else if case .installing = updateController.state {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("正在安装更新并重启小芽学习桌面…")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(accent)
                        }
                    } else {
                        HStack {
                            Spacer()
                            Button {
                                updateController.downloadAndInstall(
                                    onPauseSupervision: onPauseSupervision,
                                    onResumeSupervision: onResumeSupervision,
                                    onBeforeExit: onPrepareInstallExit
                                )
                            } label: {
                                Text("下载并重启更新")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(accent, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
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
            return "正在校验更新包完整性与签名…"
        case .installing:
            return "正在替换应用并自动重启…"
        case let .failed(message):
            return message
        }
    }

    private var statusColor: Color {
        switch updateController.state {
        case .failed: return .red
        case .available, .installing: return accent
        default: return muted
        }
    }

    @ViewBuilder
    private var trustBadge: some View {
        let trust = updateController.lastTrustLevel
        let isSigned = trust == .ed25519Verified
        Text(isSigned ? "Ed25519 + SHA-256" : "SHA-256 校验")
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                (isSigned ? accent : Color.orange).opacity(0.14),
                in: Capsule()
            )
            .foregroundStyle(isSigned ? accent : Color.orange)
    }
}

@MainActor
struct ParentPinAndModeSectionView: View {
    let pinSource: ParentAuthSource
    let isAdminPolicyLocked: Bool
    @State var kioskEnabledByDefault: Bool
    let onChangeUserPin: (String) throws -> Void
    let onToggleKioskDefault: (Bool) throws -> Void

    @State private var showPinEditor = false
    @State private var newPin1 = ""
    @State private var newPin2 = ""
    @State private var feedback = ""
    @State private var feedbackIsError = false

    private let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
    private let ink = Color(red: 0.10, green: 0.18, blue: 0.15)
    private let muted = Color(red: 0.36, green: 0.44, blue: 0.41)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("默认全屏学习模式（Kiosk）")
                        .font(.system(size: 13))
                        .foregroundStyle(ink)
                    Text(isAdminPolicyLocked ? "由 /Library 管理员策略锁定" : "切换后立即生效并记住偏好")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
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
                .labelsHidden()
                .disabled(isAdminPolicyLocked)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.5).padding(.leading, 16)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("家长解锁 PIN")
                        .font(.system(size: 13))
                        .foregroundStyle(ink)
                    Text(pinSourceDescription)
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer()
                if pinSource != .admin {
                    Button {
                        showPinEditor.toggle()
                        newPin1 = ""
                        newPin2 = ""
                    } label: {
                        Text(showPinEditor ? "取消" : (pinSource == .user ? "修改 PIN" : "设置 PIN"))
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.05), in: Capsule())
                            .foregroundStyle(ink)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if showPinEditor && pinSource != .admin {
                Divider().opacity(0.5).padding(.leading, 16)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        SecureField("输入新 PIN（至少 6 位）", text: $newPin1)
                            .textFieldStyle(.roundedBorder)
                        SecureField("再次确认", text: $newPin2)
                            .textFieldStyle(.roundedBorder)
                        Button("保存") {
                            saveNewPin()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .disabled(newPin1.count < 6 || newPin2.count < 6)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }

            if !feedback.isEmpty {
                Divider().opacity(0.5).padding(.leading, 16)
                HStack {
                    Text(feedback)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(feedbackIsError ? .red : accent)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
            }
        }
    }

    private var pinSourceDescription: String {
        switch pinSource {
        case .admin: return "已由管理员脚本写入 /Library（如需修改请使用管理员脚本）"
        case .user: return "已保存在当前用户配置目录（PBKDF2 加密）"
        case .none: return "尚未配置家长 PIN"
        }
    }

    private func saveNewPin() {
        guard newPin1.count >= 6 else {
            feedback = "PIN 至少需要 6 位字符"
            feedbackIsError = true
            return
        }
        guard newPin1 == newPin2 else {
            feedback = "两次输入的 PIN 不一致"
            feedbackIsError = true
            return
        }
        do {
            try onChangeUserPin(newPin1)
            showPinEditor = false
            newPin1 = ""
            newPin2 = ""
            feedback = "家长 PIN 已更新"
            feedbackIsError = false
        } catch {
            feedback = "更新 PIN 失败：\(error.localizedDescription)"
            feedbackIsError = true
        }
    }
}
