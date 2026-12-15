import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Parent PIN Sheet (Unified XiaoyaUI Liquid Glass + Morning Paper)

@MainActor
private struct ParentPinSheetView: View {
    let verifier: ParentPinVerifier
    let authRecord: ParentAuthRecord?
    let allowDevFallback: Bool
    let accent: Color
    let onAuthenticated: () -> Void
    let onCancel: () -> Void

    @State private var pinText = ""
    @State private var errorMessage = ""
    @State private var isVerifying = false
    @FocusState private var isPinFocused: Bool

    private var canSubmit: Bool {
        ((authRecord != nil) || allowDevFallback) && !isVerifying && !pinText.isEmpty
    }

    private var hintText: String {
        if authRecord != nil {
            return "请输入家长 PIN 进行本机安全验证"
        } else if allowDevFallback {
            return "未检测到家长 PIN，当前开发模式允许使用临时 PIN：2468"
        } else {
            return "尚未配置家长 PIN，请重启小芽完成首次图形化引导设置。"
        }
    }

    var body: some View {
        ZStack {
            ParentSheetBackdrop()

            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(accent.opacity(0.13))
                        .frame(width: 38, height: 38)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(accent)
                }

                VStack(spacing: 5) {
                    Text("验证家长身份")
                        .font(XiaoyaType.rounded(19, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(hintText)
                        .font(.system(size: 14))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    SecureField("输入家长 PIN", text: $pinText)
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.rounded(15, weight: .medium))
                        .focused($isPinFocused)
                        .onSubmit { submitUnlock() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(XiaoyaPalette.cardSurface.opacity(0.92), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        isPinFocused ? accent.opacity(0.65) : XiaoyaPalette.strongHairline,
                        lineWidth: isPinFocused ? 1.4 : 1.0
                    )
                )

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(isVerifying ? XiaoyaPalette.secondaryInk : XiaoyaPalette.statusCoral)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }

                HStack(spacing: 10) {
                    Button {
                        pinText = ""
                        onCancel()
                    } label: {
                        Text("取消")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    .keyboardShortcut(.cancelAction)

                    Button {
                        submitUnlock()
                    } label: {
                        HStack(spacing: 6) {
                            if isVerifying {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isVerifying ? "验证中…" : "解锁")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(!canSubmit)
                }
                .padding(.top, 2)
            }
            .padding(24)
        }
        .frame(width: 420, height: 312)
        .onAppear {
            isPinFocused = true
        }
    }

    private func submitUnlock() {
        guard canSubmit else { return }
        let entered = pinText
        if authRecord == nil, allowDevFallback {
            if entered == "2468" {
                pinText = ""
                onAuthenticated()
            } else {
                errorMessage = "调试 PIN 不正确（请使用 2468）"
                pinText = ""
            }
            return
        }

        isVerifying = true
        errorMessage = "正在验证家长 PIN…"
        Task { @MainActor in
            do {
                let outcome = try await verifier.verify(pin: entered, against: authRecord)
                isVerifying = false
                switch outcome {
                case .authenticated:
                    pinText = ""
                    onAuthenticated()
                case let .invalidPin(failedCount, lockoutSeconds):
                    if let lock = lockoutSeconds {
                        errorMessage = "PIN 不正确（累计 \(failedCount) 次），已锁定 \(lock) 秒"
                    } else {
                        errorMessage = "PIN 不正确（累计 \(failedCount) 次），请重试"
                    }
                    pinText = ""
                    isPinFocused = true
                case let .lockedOut(remainingSeconds):
                    errorMessage = "错误次数过多，请在 \(remainingSeconds) 秒后再试"
                    pinText = ""
                case .notConfigured:
                    errorMessage = "尚未配置家长 PIN，请重启完成首次设置"
                }
            } catch {
                isVerifying = false
                errorMessage = "验证异常：\(error.localizedDescription)"
            }
        }
    }
}

@MainActor
final class ParentPinSheetController: NSViewController {
    private let verifier: ParentPinVerifier
    private let authRecord: ParentAuthRecord?
    private let allowDevFallback: Bool
    private let accent: Color
    private let onAuthenticated: () -> Void
    private let onCancel: () -> Void

    init(
        verifier: ParentPinVerifier,
        authRecord: ParentAuthRecord?,
        allowDevFallback: Bool,
        accent: Color = Color(red: 0.078, green: 0.467, blue: 0.345),
        onAuthenticated: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.verifier = verifier
        self.authRecord = authRecord
        self.allowDevFallback = allowDevFallback
        self.accent = accent
        self.onAuthenticated = onAuthenticated
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let hosting = NSHostingController(
            rootView: ParentPinSheetView(
                verifier: verifier,
                authRecord: authRecord,
                allowDevFallback: allowDevFallback,
                accent: accent,
                onAuthenticated: onAuthenticated,
                onCancel: onCancel
            )
            .environment(\.xiaoyaParentAccent, accent)
        )
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 420, height: 312)
        self.view = hosting.view
    }
}

// MARK: - Unified Parent Control Center (家长控制中心)

struct ParentSystemDiagnostics: Equatable {
    let runModeText: String
    let policySourceText: String
    let pinStatusText: String
    let launchAgentStatusText: String
    let screenCount: Int
    let guiSessionId: String
    let policyDiagnostic: String?
    let registrationDiagnostics: [String]
    let desktopDiagnostic: String?
    let loopbackEndpoints: [(appId: String, port: UInt16)]

    var issueCount: Int {
        registrationDiagnostics.count
            + (policyDiagnostic == nil ? 0 : 1)
            + (desktopDiagnostic == nil ? 0 : 1)
    }

    static func == (lhs: ParentSystemDiagnostics, rhs: ParentSystemDiagnostics) -> Bool {
        lhs.runModeText == rhs.runModeText &&
        lhs.policySourceText == rhs.policySourceText &&
        lhs.pinStatusText == rhs.pinStatusText &&
        lhs.launchAgentStatusText == rhs.launchAgentStatusText &&
        lhs.screenCount == rhs.screenCount &&
        lhs.guiSessionId == rhs.guiSessionId &&
        lhs.policyDiagnostic == rhs.policyDiagnostic &&
        lhs.registrationDiagnostics == rhs.registrationDiagnostics &&
        lhs.desktopDiagnostic == rhs.desktopDiagnostic &&
        lhs.loopbackEndpoints.map(\.appId) == rhs.loopbackEndpoints.map(\.appId) &&
        lhs.loopbackEndpoints.map(\.port) == rhs.loopbackEndpoints.map(\.port)
    }
}

@MainActor
final class ParentCenterViewModel: ObservableObject {
    @Published var diagnostics: ParentSystemDiagnostics
    @Published var syncedAppsCount: Int
    @Published var noticeBanner: String?
    @Published var noticeIsError: Bool = false
    @Published var pinSource: ParentAuthSource
    @Published var kioskEnabledByDefault: Bool

    let grant: ParentAuthGrant
    let accent: Color
    let showDevControls: Bool
    let platformPairingClient: PlatformPairingClient
    let updateController: LauncherUpdateController
    let quickKeypadManager: QuickKeypadManager
    let logiPopMouseMonitor: LogiPopMousePTTMonitor
    let castManager: CastSessionManager
    let availableKeypadApps: [QuickKeypadAppOption]
    let isAdminPolicyLocked: Bool

    let onInstallOrUpdateLocal: () -> Void
    let onToggleOffline: () -> Void
    let onSimulateFailure: () -> Void
    let onRegisterLaunchAgent: () -> Void
    let onOpenLoginSettings: () -> Void
    let onChangeUserPin: (String) throws -> Void
    let onToggleKioskDefault: (Bool) throws -> Void
    let onPauseSupervision: @MainActor () async -> Bool
    let onResumeSupervision: @MainActor () async -> Void
    let onPrepareInstallExit: @MainActor () -> Void
    let onResumeLearning: () -> Void
    let onExitToDesktop: () -> Void

    init(
        grant: ParentAuthGrant,
        accent: Color = Color(red: 0.078, green: 0.467, blue: 0.345),
        syncedAppsCount: Int,
        diagnostics: ParentSystemDiagnostics,
        noticeText: String?,
        showDevControls: Bool,
        platformPairingClient: PlatformPairingClient,
        updateController: LauncherUpdateController,
        quickKeypadManager: QuickKeypadManager,
        logiPopMouseMonitor: LogiPopMousePTTMonitor,
        castManager: CastSessionManager,
        availableKeypadApps: [QuickKeypadAppOption],
        pinSource: ParentAuthSource,
        isAdminPolicyLocked: Bool,
        kioskEnabledByDefault: Bool,
        onInstallOrUpdateLocal: @escaping () -> Void,
        onToggleOffline: @escaping () -> Void,
        onSimulateFailure: @escaping () -> Void,
        onRegisterLaunchAgent: @escaping () -> Void,
        onOpenLoginSettings: @escaping () -> Void,
        onChangeUserPin: @escaping (String) throws -> Void,
        onToggleKioskDefault: @escaping (Bool) throws -> Void,
        onPauseSupervision: @escaping @MainActor () async -> Bool,
        onResumeSupervision: @escaping @MainActor () async -> Void,
        onPrepareInstallExit: @escaping @MainActor () -> Void,
        onResumeLearning: @escaping () -> Void,
        onExitToDesktop: @escaping () -> Void
    ) {
        self.grant = grant
        self.accent = accent
        self.syncedAppsCount = syncedAppsCount
        self.diagnostics = diagnostics
        self.noticeBanner = noticeText
        self.showDevControls = showDevControls
        self.platformPairingClient = platformPairingClient
        self.updateController = updateController
        self.quickKeypadManager = quickKeypadManager
        self.logiPopMouseMonitor = logiPopMouseMonitor
        self.castManager = castManager
        self.availableKeypadApps = availableKeypadApps
        self.pinSource = pinSource
        self.isAdminPolicyLocked = isAdminPolicyLocked
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.onInstallOrUpdateLocal = onInstallOrUpdateLocal
        self.onToggleOffline = onToggleOffline
        self.onSimulateFailure = onSimulateFailure
        self.onRegisterLaunchAgent = onRegisterLaunchAgent
        self.onOpenLoginSettings = onOpenLoginSettings
        self.onChangeUserPin = onChangeUserPin
        self.onToggleKioskDefault = onToggleKioskDefault
        self.onPauseSupervision = onPauseSupervision
        self.onResumeSupervision = onResumeSupervision
        self.onPrepareInstallExit = onPrepareInstallExit
        self.onResumeLearning = onResumeLearning
        self.onExitToDesktop = onExitToDesktop
    }

    func update(
        syncedAppsCount: Int,
        diagnostics: ParentSystemDiagnostics,
        notice: String? = nil,
        isError: Bool = false
    ) {
        self.syncedAppsCount = syncedAppsCount
        self.diagnostics = diagnostics
        if let notice {
            self.noticeBanner = notice
            self.noticeIsError = isError
        }
    }
}

private enum ParentCenterTab: String, CaseIterable, Identifiable {
    case general
    case shortcuts
    case peripherals
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "常规"
        case .shortcuts: return "快捷键"
        case .peripherals: return "外设与投屏"
        case .system: return "系统与守护"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .shortcuts: return "command"
        case .peripherals: return "computermouse"
        case .system: return "shield"
        }
    }
}

@MainActor
private struct ParentCenterView: View {
    @ObservedObject var vm: ParentCenterViewModel
    @State private var selectedTab: ParentCenterTab = .general
    @State private var showDiagnostics = false
    @State private var confirmExitPending = false
    @State private var confirmExitResetTask: Task<Void, Never>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { vm.accent }

    private var needsMouseInputMonitoring: Bool {
        vm.logiPopMouseMonitor.isEnabled && !vm.logiPopMouseMonitor.hasInputMonitoringPermission
    }

    var body: some View {
        ZStack {
            ParentSheetBackdrop()

            VStack(spacing: 0) {
                headerBar

                if let notice = vm.noticeBanner, !notice.isEmpty {
                    noticeBannerView(notice)
                }

                XiaoyaHairlineDivider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selectedTab {
                        case .general:
                            generalTabContent
                        case .shortcuts:
                            ParentShortcutsTabView(
                                manager: vm.quickKeypadManager,
                                availableApps: vm.availableKeypadApps
                            )
                        case .peripherals:
                            peripheralsTabContent
                        case .system:
                            systemTabContent
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                }

                XiaoyaHairlineDivider()
                footerActionBar
            }
        }
        .frame(width: 860, height: 680)
        .environment(\.xiaoyaParentAccent, accent)
        .onExitCommand {
            guard !vm.quickKeypadManager.isCapturingKey else { return }
            vm.onResumeLearning()
        }
        .onDisappear {
            confirmExitResetTask?.cancel()
            confirmExitResetTask = nil
        }
    }

    @ViewBuilder
    private var generalTabContent: some View {
        ParentSectionCard(title: "家庭账号") {
            PlatformPairingView(client: vm.platformPairingClient)
        }

        ParentSectionCard(title: "版本与在线更新") {
            ParentUpdateSectionView(
                updateController: vm.updateController,
                onPauseSupervision: vm.onPauseSupervision,
                onResumeSupervision: vm.onResumeSupervision,
                onPrepareInstallExit: vm.onPrepareInstallExit
            )
        }

        ParentSectionCard(title: "家长 PIN 与启动显示") {
            ParentPinAndModeSectionView(
                pinSource: $vm.pinSource,
                isAdminPolicyLocked: vm.isAdminPolicyLocked,
                kioskEnabledByDefault: $vm.kioskEnabledByDefault,
                onChangeUserPin: vm.onChangeUserPin,
                onToggleKioskDefault: vm.onToggleKioskDefault
            )
        }
    }

    @ViewBuilder
    private var peripheralsTabContent: some View {
        if needsMouseInputMonitoring {
            ParentInputMonitoringBanner(
                title: "外设全局响应需要「输入监控」权限",
                message: "在「隐私与安全性 → 输入监控」勾选小芽后，全局键盘快捷键与语音鼠标按键即可自动生效。",
                onRequestPermission: {
                    vm.quickKeypadManager.requestInputMonitoringPermission()
                    vm.logiPopMouseMonitor.refreshStatus()
                },
                onOpenSettings: {
                    vm.quickKeypadManager.openInputMonitoringSettings()
                }
            )
        }

        ParentSectionCard(title: "语音鼠标（Logi POP Mouse）") {
            ParentPopMouseSectionView(
                monitor: vm.logiPopMouseMonitor,
                showPermissionBanner: false
            )
        }

        ParentSectionCard(title: "无线投屏（AirPlay）") {
            ParentAirPlaySectionView(castManager: vm.castManager)
        }
    }

    @ViewBuilder
    private var systemTabContent: some View {
        ParentSectionCard(title: "开机与桌面守护") {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("当前监督状态")
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("由 macOS 登录项守护进程保障学习桌面自启")
                            .font(.system(size: 13.5))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                    Text(ParentLocalizedStatus.launchAgentLabel(vm.diagnostics.launchAgentStatusText))
                        .font(XiaoyaType.rounded(14, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                XiaoyaHairlineDivider().padding(.leading, 16)

                HStack(spacing: 10) {
                    Text("守护操作")
                        .font(.system(size: 14))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    Button("系统登录项设置", action: vm.onOpenLoginSettings)
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    Button(
                        XiaoyaAppEnvironment.allowsSupervisorIntegration ? "注册登录监督" : "开发版已禁用",
                        action: vm.onRegisterLaunchAgent
                    )
                    .buttonStyle(
                        XiaoyaSecondaryButtonStyle(
                            accent: accent,
                            emphasized: XiaoyaAppEnvironment.allowsSupervisorIntegration,
                            compact: true
                        )
                    )
                    .disabled(!XiaoyaAppEnvironment.allowsSupervisorIntegration)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }

        collapsibleDiagnosticsCard
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(accent.opacity(0.13))
                        .frame(width: 28, height: 28)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                }
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("家长控制中心")
                        .font(XiaoyaType.rounded(18, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("已同步 \(vm.syncedAppsCount) 个应用 · v\(vm.updateController.currentVersion)")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 10)

            // Segmented Pill Tabs
            HStack(spacing: 4) {
                ForEach(ParentCenterTab.allCases) { tab in
                    let isSelected = (selectedTab == tab)
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 5.5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(tab.title)
                                .font(XiaoyaType.rounded(14, weight: isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(
                            isSelected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk
                        )
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            isSelected ? XiaoyaPalette.cardSurface.opacity(0.98) : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: Color.black.opacity(isSelected ? 0.06 : 0), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
            .padding(3.5)
            .background(XiaoyaPalette.subtleSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.85))

            Spacer(minLength: 10)

            Button(action: vm.onResumeLearning) {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: XiaoyaPalette.secondaryInk, circular: true))
            .help("关闭并返回学习桌面 (Esc)")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private func noticeBannerView(_ notice: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: vm.noticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(vm.noticeIsError ? XiaoyaPalette.statusAmber : accent)
            Text(notice)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(XiaoyaPalette.ink)
                .lineLimit(2)
            Spacer()
            Button {
                vm.noticeBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(vm.noticeIsError ? XiaoyaPalette.statusAmber.opacity(0.12) : accent.opacity(0.10))
        )
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }

    private var collapsibleDiagnosticsCard: some View {
        let allNotes = [vm.diagnostics.policyDiagnostic, vm.diagnostics.desktopDiagnostic].compactMap { $0 }
            + vm.diagnostics.registrationDiagnostics

        return VStack(spacing: 0) {
            Button {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    showDiagnostics.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(allNotes.isEmpty ? XiaoyaPalette.secondaryInk : XiaoyaPalette.statusAmber)
                    Text(vm.showDevControls ? "运行诊断与开发联调" : "运行诊断信息")
                        .font(XiaoyaType.rounded(15, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    if !allNotes.isEmpty {
                        Text("\(allNotes.count) 项告警")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(XiaoyaPalette.statusAmber.opacity(0.16), in: Capsule())
                            .foregroundStyle(XiaoyaPalette.statusAmber)
                    }
                    Spacer()
                    Image(systemName: showDiagnostics ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            if showDiagnostics {
                XiaoyaHairlineDivider().padding(.leading, 16)
                VStack(spacing: 0) {
                    if allNotes.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(accent)
                            Text("应用注册、策略与桌面布局均正常。")
                                .font(.system(size: 14))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(allNotes, id: \.self) { note in
                                Text("• \(note)")
                                    .font(.system(size: 13.5, design: .monospaced))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                    }

                    XiaoyaHairlineDivider().padding(.leading, 16)
                    groupedKeyValueRow("运行模式", vm.diagnostics.runModeText)
                    XiaoyaHairlineDivider().padding(.leading, 16)
                    groupedKeyValueRow("家长 PIN 状态", vm.diagnostics.pinStatusText)
                    XiaoyaHairlineDivider().padding(.leading, 16)
                    groupedKeyValueRow("策略来源", ParentLocalizedStatus.policySourceLabel(vm.diagnostics.policySourceText))
                    XiaoyaHairlineDivider().padding(.leading, 16)
                    groupedKeyValueRow("显示器 / 会话", "\(vm.diagnostics.screenCount) 块屏幕 · \(vm.diagnostics.guiSessionId)")

                    if vm.showDevControls {
                        XiaoyaHairlineDivider().padding(.leading, 16)
                        HStack(spacing: 8) {
                            Button("本地导入 .xiaoyaapp", action: vm.onInstallOrUpdateLocal)
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            Button("切换在线 / 离线", action: vm.onToggleOffline)
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            Button("模拟故障恢复", action: vm.onSimulateFailure)
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
        }
        .background(XiaoyaPalette.cardSurface.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private var footerActionBar: some View {
        HStack {
            Button {
                if confirmExitPending {
                    confirmExitResetTask?.cancel()
                    confirmExitPending = false
                    vm.onExitToDesktop()
                } else {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                        confirmExitPending = true
                    }
                    confirmExitResetTask?.cancel()
                    confirmExitResetTask = Task { @MainActor in
                        try? await Task.sleep(for: .seconds(3))
                        guard !Task.isCancelled else { return }
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                            confirmExitPending = false
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: confirmExitPending ? "exclamationmark.triangle.fill" : "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(confirmExitPending ? "再次点击确认退出" : "退出学习模式")
                        .font(XiaoyaType.rounded(14, weight: confirmExitPending ? .bold : .medium))
                }
                .foregroundStyle(confirmExitPending ? Color.white : XiaoyaPalette.statusCoral)
                .padding(.horizontal, 14)
                .padding(.vertical, 7.5)
                .background(
                    confirmExitPending ? XiaoyaPalette.statusCoral : XiaoyaPalette.cardSurface.opacity(0.84),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        XiaoyaPalette.statusCoral.opacity(confirmExitPending ? 0.0 : 0.30),
                        lineWidth: 0.9
                    )
                )
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            Spacer()

            Button(action: vm.onResumeLearning) {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("返回学习桌面")
                }
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 13)
        .background(XiaoyaPalette.cardSurface.opacity(0.56))
    }

    private func groupedKeyValueRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(XiaoyaPalette.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - NSHostingController Wrapper

@MainActor
final class ParentConsoleSheetController: NSViewController {
    let viewModel: ParentCenterViewModel

    init(viewModel: ParentCenterViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let hosting = NSHostingController(rootView: ParentCenterView(vm: viewModel))
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 860, height: 680)
        self.view = hosting.view
    }
}
