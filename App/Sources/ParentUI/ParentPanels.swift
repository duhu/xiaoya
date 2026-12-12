import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Parent PIN Sheet (Native SwiftUI + Liquid Glass)

@MainActor
private struct ParentPinSheetView: View {
    let verifier: ParentPinVerifier
    let authRecord: ParentAuthRecord?
    let allowDevFallback: Bool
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
            return "请输入家长 PIN（PBKDF2 离线校验 + 防爆破）"
        } else if allowDevFallback {
            return "未检测到家长 PIN，当前 --dev 模式允许临时调试 PIN：2468"
        } else {
            return "尚未配置家长 PIN，请重启小芽完成首次图形化引导设置。"
        }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(ParentTheme.accent.opacity(0.04))
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(ParentTheme.accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(ParentTheme.accent)
                }
                .xiaoyaLiquidGlass(in: Circle())

                VStack(spacing: 5) {
                    Text("家长验证 · 小芽控制中心")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                    Text(hintText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(ParentTheme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 13.5))
                        .foregroundStyle(ParentTheme.muted)
                    SecureField("输入家长 PIN", text: $pinText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .focused($isPinFocused)
                        .onSubmit { submitUnlock() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.76), in: Capsule())
                .overlay(Capsule().stroke(isPinFocused ? ParentTheme.accent.opacity(0.65) : ParentTheme.border, lineWidth: 1.2))

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(isVerifying ? ParentTheme.muted : .red)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }

                HStack(spacing: 10) {
                    Button {
                        pinText = ""
                        onCancel()
                    } label: {
                        Text("取消")
                            .font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.72), in: Capsule())
                            .overlay(Capsule().stroke(ParentTheme.border))
                            .foregroundStyle(ParentTheme.ink)
                    }
                    .buttonStyle(.plain)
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
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            canSubmit ? ParentTheme.accent : ParentTheme.accent.opacity(0.45),
                            in: Capsule()
                        )
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                }
                .padding(.top, 2)
            }
            .padding(24)
        }
        .frame(width: 400, height: 294)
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
        errorMessage = "正在离线校验 PBKDF2 摘要…"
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
    private let onAuthenticated: () -> Void
    private let onCancel: () -> Void

    init(
        verifier: ParentPinVerifier,
        authRecord: ParentAuthRecord?,
        allowDevFallback: Bool,
        onAuthenticated: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.verifier = verifier
        self.authRecord = authRecord
        self.allowDevFallback = allowDevFallback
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
                onAuthenticated: onAuthenticated,
                onCancel: onCancel
            )
        )
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 400, height: 294)
        self.view = hosting.view
    }
}

// MARK: - Streamlined Single-Page Device Control Center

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

    let grant: ParentAuthGrant
    let showDevControls: Bool
    let platformPairingClient: PlatformPairingClient
    let updateController: LauncherUpdateController
    let quickKeypadManager: QuickKeypadManager
    let logiPopMouseMonitor: LogiPopMousePTTMonitor
    let castManager: CastSessionManager
    let availableKeypadApps: [QuickKeypadAppOption]
    let pinSource: ParentAuthSource
    let isAdminPolicyLocked: Bool
    let kioskEnabledByDefault: Bool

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

private enum ParentTheme {
    static let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    static let accentSoft = Color(red: 0.078, green: 0.467, blue: 0.345).opacity(0.11)
    static let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    static let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    static let canvasBg = Color(red: 0.961, green: 0.969, blue: 0.965)
    static let groupSurface = Color.white.opacity(0.84)
    static let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.09)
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

    private var needsMouseInputMonitoring: Bool {
        vm.logiPopMouseMonitor.isEnabled && !vm.logiPopMouseMonitor.hasInputMonitoringPermission
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    ParentTheme.canvasBg,
                    Color(red: 0.942, green: 0.954, blue: 0.948)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                if let notice = vm.noticeBanner, !notice.isEmpty {
                    noticeBannerView(notice)
                }

                Divider().opacity(0.45)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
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
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                }

                Divider().opacity(0.45)
                footerActionBar
            }
        }
        .frame(width: 740, height: 636)
    }

    @ViewBuilder
    private var generalTabContent: some View {
        groupedSection(title: "家庭账号") {
            PlatformPairingView(client: vm.platformPairingClient)
        }

        groupedSection(title: "版本与在线更新") {
            ParentUpdateSectionView(
                updateController: vm.updateController,
                onPauseSupervision: vm.onPauseSupervision,
                onResumeSupervision: vm.onResumeSupervision,
                onPrepareInstallExit: vm.onPrepareInstallExit
            )
        }

        groupedSection(title: "启动与显示") {
            ParentPinAndModeSectionView(
                pinSource: vm.pinSource,
                isAdminPolicyLocked: vm.isAdminPolicyLocked,
                kioskEnabledByDefault: vm.kioskEnabledByDefault,
                onChangeUserPin: vm.onChangeUserPin,
                onToggleKioskDefault: vm.onToggleKioskDefault
            )
        }
    }

    @ViewBuilder
    private var peripheralsTabContent: some View {
        if needsMouseInputMonitoring {
            unifiedInputMonitoringBanner
        }

        groupedSection(title: "语音鼠标（Logi POP Mouse）") {
            ParentPopMouseSectionView(
                monitor: vm.logiPopMouseMonitor,
                showPermissionBanner: false
            )
        }

        groupedSection(title: "无线投屏（AirPlay）") {
            ParentAirPlaySectionView(castManager: vm.castManager)
        }
    }

    @ViewBuilder
    private var systemTabContent: some View {
        groupedSection(title: "开机与桌面守护") {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前监督状态")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(ParentTheme.ink)
                        Text("由 macOS 登录项守护进程保障学习桌面自启")
                            .font(.system(size: 13))
                            .foregroundStyle(ParentTheme.muted)
                    }
                    Spacer()
                    Text(vm.diagnostics.launchAgentStatusText)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().opacity(0.5).padding(.leading, 16)

                HStack(spacing: 10) {
                    Text("守护操作")
                        .font(.system(size: 13.5))
                        .foregroundStyle(ParentTheme.muted)
                    Spacer()
                    secondaryCapsuleButton("系统登录项设置", action: vm.onOpenLoginSettings)
                    Button(action: vm.onRegisterLaunchAgent) {
                        Text(XiaoyaAppEnvironment.allowsSupervisorIntegration ? "注册登录监督" : "开发版已禁用")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6.5)
                            .background(XiaoyaAppEnvironment.allowsSupervisorIntegration ? ParentTheme.accent : Color.gray.opacity(0.4), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover(enabled: XiaoyaAppEnvironment.allowsSupervisorIntegration)
                    .disabled(!XiaoyaAppEnvironment.allowsSupervisorIntegration)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }

        collapsibleDiagnosticsCard
    }

    private var unifiedInputMonitoringBanner: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("外设全局响应需要「输入监控」权限")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                }
                Text("在「隐私与安全性 → 输入监控」勾选小芽后，全局键盘快捷键与语音鼠标按键即可自动生效。")
                    .font(.system(size: 13))
                    .foregroundStyle(ParentTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            HStack(spacing: 6) {
                Button("请求授权") {
                    vm.quickKeypadManager.requestInputMonitoringPermission()
                    vm.logiPopMouseMonitor.refreshStatus()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ParentTheme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(ParentTheme.border, lineWidth: 0.85))
                .buttonStyle(.plain)
                .xiaoyaPointerHover()

                Button("系统设置") {
                    vm.quickKeypadManager.openInputMonitoringSettings()
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ParentTheme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(ParentTheme.accent.opacity(0.13), in: Capsule())
                .overlay(Capsule().strokeBorder(ParentTheme.accent.opacity(0.28), lineWidth: 0.85))
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.075), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.85)
        )
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(ParentTheme.accent.opacity(0.12))
                        .frame(width: 28, height: 28)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ParentTheme.accent)
                }
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("小芽设备中心")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    Text("已同步 \(vm.syncedAppsCount) 个应用 · v\(vm.updateController.currentVersion)")
                        .font(.system(size: 13))
                        .foregroundStyle(ParentTheme.muted)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // Segmented Pill Tabs
            HStack(spacing: 3) {
                ForEach(ParentCenterTab.allCases) { tab in
                    let isSelected = (selectedTab == tab)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 13, weight: .semibold))
                            Text(tab.title)
                                .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? ParentTheme.accent : ParentTheme.muted)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.white.opacity(0.95) : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: Color.black.opacity(isSelected ? 0.06 : 0), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.055), in: Capsule())

            Spacer(minLength: 8)

            Button(action: vm.onResumeLearning) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.muted)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.76), in: Circle())
                    .overlay(Circle().strokeBorder(ParentTheme.border, lineWidth: 0.85))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help("关闭并返回学习桌面")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private func noticeBannerView(_ notice: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: vm.noticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 13.5))
                .foregroundStyle(vm.noticeIsError ? Color.orange : ParentTheme.accent)
            Text(notice)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(ParentTheme.ink)
                .lineLimit(2)
            Spacer()
            Button {
                vm.noticeBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.muted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(vm.noticeIsError ? Color.orange.opacity(0.12) : ParentTheme.accentSoft.opacity(0.9))
        )
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
    }

    private var collapsibleDiagnosticsCard: some View {
        let allNotes = [vm.diagnostics.policyDiagnostic, vm.diagnostics.desktopDiagnostic].compactMap { $0 }
            + vm.diagnostics.registrationDiagnostics

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showDiagnostics.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(allNotes.isEmpty ? ParentTheme.muted : Color.orange)
                    Text(vm.showDevControls ? "运行诊断与开发联调" : "运行诊断信息")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ParentTheme.ink)
                    if !allNotes.isEmpty {
                        Text("\(allNotes.count) 项告警")
                            .font(.system(size: 13, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Image(systemName: showDiagnostics ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ParentTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDiagnostics {
                Divider().opacity(0.5).padding(.leading, 16)
                VStack(spacing: 0) {
                    if allNotes.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 13.5))
                                .foregroundStyle(ParentTheme.accent)
                            Text("应用注册、策略与桌面布局均正常。")
                                .font(.system(size: 13.5))
                                .foregroundStyle(ParentTheme.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(allNotes, id: \.self) { note in
                                Text("• \(note)")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }

                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("运行模式", vm.diagnostics.runModeText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("策略来源", vm.diagnostics.policySourceText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("显示器 / 会话", "\(vm.diagnostics.screenCount) 块屏幕 · \(vm.diagnostics.guiSessionId)")

                    if vm.showDevControls {
                        Divider().opacity(0.5).padding(.leading, 16)
                        HStack(spacing: 8) {
                            secondaryCapsuleButton("本地导入 .xiaoyaapp", action: vm.onInstallOrUpdateLocal)
                            secondaryCapsuleButton("切换在线 / 离线", action: vm.onToggleOffline)
                            secondaryCapsuleButton("模拟故障恢复", action: vm.onSimulateFailure)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                    }
                }
            }
        }
        .background(ParentTheme.groupSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))
    }

    private var footerActionBar: some View {
        HStack {
            Button(action: vm.onExitToDesktop) {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                    Text("退出学习模式")
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(Color(red: 0.78, green: 0.25, blue: 0.22))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.68), in: Capsule())
                .overlay(Capsule().strokeBorder(Color(red: 0.78, green: 0.25, blue: 0.22).opacity(0.24), lineWidth: 0.85))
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
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: ParentTheme.accent))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.50))
    }

    private func groupedSection<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(ParentTheme.muted)
                .padding(.leading, 16)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ParentTheme.groupSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))

            if let footer {
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(ParentTheme.muted.opacity(0.85))
                    .padding(.leading, 16)
            }
        }
    }

    private func groupedKeyValueRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13.5))
                .foregroundStyle(ParentTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(ParentTheme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9.5)
    }

    private func secondaryCapsuleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 13)
                .padding(.vertical, 6.5)
                .background(Color.white.opacity(0.75), in: Capsule())
                .overlay(Capsule().stroke(ParentTheme.border))
                .foregroundStyle(ParentTheme.ink)
        }
        .buttonStyle(.plain)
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
        hosting.view.frame = NSRect(x: 0, y: 0, width: 740, height: 636)
        self.view = hosting.view
    }
}
