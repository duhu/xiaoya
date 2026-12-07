import AppKit
import SwiftUI
import UniformTypeIdentifiers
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
                        .font(.system(size: 12))
                        .foregroundStyle(ParentTheme.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 12.5))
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
                        .font(.system(size: 12, weight: .medium))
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
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ParentTheme.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .xiaoyaLiquidGlass(in: Capsule(), interactive: true)

                    Button {
                        submitUnlock()
                    } label: {
                        HStack(spacing: 6) {
                            if isVerifying {
                                ProgressView().controlSize(.small)
                            }
                            Text(isVerifying ? "正在校验…" : "解锁")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(canSubmit ? ParentTheme.accent : ParentTheme.accent.opacity(0.45), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
                }
            }
            .padding(24)
        }
        .frame(width: 420, height: 276)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isPinFocused = true
            }
        }
    }

    private func submitUnlock() {
        let entered = pinText
        pinText = ""
        guard !entered.isEmpty else { return }

        if authRecord == nil && allowDevFallback {
            if entered == "2468" {
                errorMessage = ""
                onAuthenticated()
            } else {
                errorMessage = "调试 PIN 不正确（默认 2468）。"
            }
            return
        }

        isVerifying = true
        errorMessage = "正在校验…"
        let record = authRecord
        let verifier = self.verifier

        Task { @MainActor in
            do {
                let outcome = try await verifier.verify(pin: entered, against: record)
                isVerifying = false
                switch outcome {
                case .authenticated:
                    errorMessage = ""
                    onAuthenticated()
                case let .invalidPin(failedCount, lockoutSeconds):
                    if let lockoutSeconds {
                        errorMessage = "PIN 不正确（累计 \(failedCount) 次），请等待 \(lockoutSeconds) 秒后重试。"
                    } else {
                        errorMessage = "PIN 不正确（已失败 \(failedCount) 次）。"
                    }
                case let .lockedOut(remainingSeconds):
                    errorMessage = "尝试过于频繁，请 \(remainingSeconds) 秒后再试。"
                case .notConfigured:
                    errorMessage = "未配置有效家长凭证，请在管理员账户初始化。"
                }
            } catch {
                isVerifying = false
                errorMessage = "校验过程异常，请重试。"
            }
        }
    }
}

/// Native modal sheet for parent PIN authentication backed by `ParentPinVerifier` (PBKDF2 + SQLite lockout).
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
        hosting.view.frame = NSRect(x: 0, y: 0, width: 420, height: 276)
        self.view = hosting.view
    }
}

// MARK: - Parent Settings Center Models

struct ManagedAppRowModel: Identifiable, Equatable {
    let id: String
    let name: String
    let version: String
    let category: AppCategory
    let iconFileURL: URL?
    let sourceLabel: String
    let isEnabled: Bool
    let isInstalled: Bool
    let isBundled: Bool
    let hasRollback: Bool
    let supportsDesktopWidgetManifest: Bool
    let allowDesktopWidget: Bool
    let capabilities: [Capability]
    let connectOrigins: [String]
    let loopbackPort: UInt16?
    let widgetSizeSummary: String?
}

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

enum ParentCenterTab: String, CaseIterable, Identifiable {
    case apps = "应用管理"
    case models = "模型管理"
    case system = "系统管理"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .apps: return "square.grid.2x2.fill"
        case .models: return "cpu.fill"
        case .system: return "gearshape.2.fill"
        }
    }
}

enum ParentSystemSubTab: String, CaseIterable, Identifiable {
    case deviceSecurity = "设备与安全"
    case diagnostics = "运行诊断"
    case developer = "开发者工具"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .deviceSecurity: return "lock.shield.fill"
        case .diagnostics: return "waveform.path.ecg"
        case .developer: return "wrench.and.screwdriver.fill"
        }
    }
}

@MainActor
final class ParentCenterViewModel: ObservableObject {
    @Published var selectedTab: ParentCenterTab = .apps
    @Published var selectedSystemSubTab: ParentSystemSubTab = .deviceSecurity
    @Published var searchText: String = ""
    @Published var selectedCategory: String = "all"
    @Published var selectedAppDetailId: String?
    @Published var noticeBanner: String?
    @Published var noticeIsError: Bool = false

    @Published var managedApps: [ManagedAppRowModel]
    @Published var diagnostics: ParentSystemDiagnostics
    @Published var feedURL: String
    @Published var feedMarketName: String?
    @Published var feedItems: [AppMarketCatalogItem] = []
    @Published var isFetchingFeed: Bool = false
    @Published var downloadingItemId: String?
    @Published var promptOptions = XiaoyaAgentPromptOptions()
    @Published var justCopiedPrompt: Bool = false

    private var copiedResetTask: Task<Void, Never>?

    let grant: ParentAuthGrant
    let showDevControls: Bool
    let installedAppsFolderURL: URL
    let feedClient: AppMarketFeedClient
    let platformPairingClient: PlatformPairingClient
    let updateController: LauncherUpdateController
    let pinSource: ParentAuthSource
    let isAdminPolicyLocked: Bool
    let kioskEnabledByDefault: Bool

    let onInstallOrUpdateLocal: () -> Void
    let onInstallDownloadedPackage: (URL) -> Void
    let onToggleAppEnabled: (String, Bool) -> Void
    let onToggleAppDesktopWidget: (String, Bool) -> Void
    let onRollbackApp: (String) -> Void
    let onUninstallApp: (String) -> Void
    let onToggleOffline: () -> Void
    let onSimulateFailure: () -> Void
    let onRegisterLaunchAgent: () -> Void
    let onOpenLoginSettings: () -> Void
    let onChangeUserPin: (String) throws -> Void
    let onToggleKioskDefault: (Bool) throws -> Void
    let onPrepareInstallExit: @MainActor () -> Void
    let onResumeLearning: () -> Void
    let onExitToDesktop: () -> Void

    init(
        grant: ParentAuthGrant,
        managedApps: [ManagedAppRowModel],
        diagnostics: ParentSystemDiagnostics,
        noticeText: String?,
        showDevControls: Bool,
        installedAppsFolderURL: URL,
        feedClient: AppMarketFeedClient,
        platformPairingClient: PlatformPairingClient,
        updateController: LauncherUpdateController,
        pinSource: ParentAuthSource,
        isAdminPolicyLocked: Bool,
        kioskEnabledByDefault: Bool,
        onInstallOrUpdateLocal: @escaping () -> Void,
        onInstallDownloadedPackage: @escaping (URL) -> Void,
        onToggleAppEnabled: @escaping (String, Bool) -> Void,
        onToggleAppDesktopWidget: @escaping (String, Bool) -> Void,
        onRollbackApp: @escaping (String) -> Void,
        onUninstallApp: @escaping (String) -> Void,
        onToggleOffline: @escaping () -> Void,
        onSimulateFailure: @escaping () -> Void,
        onRegisterLaunchAgent: @escaping () -> Void,
        onOpenLoginSettings: @escaping () -> Void,
        onChangeUserPin: @escaping (String) throws -> Void,
        onToggleKioskDefault: @escaping (Bool) throws -> Void,
        onPrepareInstallExit: @escaping @MainActor () -> Void,
        onResumeLearning: @escaping () -> Void,
        onExitToDesktop: @escaping () -> Void
    ) {
        self.grant = grant
        self.managedApps = managedApps
        self.diagnostics = diagnostics
        self.noticeBanner = noticeText
        self.showDevControls = showDevControls
        self.installedAppsFolderURL = installedAppsFolderURL
        self.feedClient = feedClient
        self.platformPairingClient = platformPairingClient
        self.updateController = updateController
        self.pinSource = pinSource
        self.isAdminPolicyLocked = isAdminPolicyLocked
        self.kioskEnabledByDefault = kioskEnabledByDefault
        self.feedURL = feedClient.loadConfig().feedURL
        self.onInstallOrUpdateLocal = onInstallOrUpdateLocal
        self.onInstallDownloadedPackage = onInstallDownloadedPackage
        self.onToggleAppEnabled = onToggleAppEnabled
        self.onToggleAppDesktopWidget = onToggleAppDesktopWidget
        self.onRollbackApp = onRollbackApp
        self.onUninstallApp = onUninstallApp
        self.onToggleOffline = onToggleOffline
        self.onSimulateFailure = onSimulateFailure
        self.onRegisterLaunchAgent = onRegisterLaunchAgent
        self.onOpenLoginSettings = onOpenLoginSettings
        self.onChangeUserPin = onChangeUserPin
        self.onToggleKioskDefault = onToggleKioskDefault
        self.onPrepareInstallExit = onPrepareInstallExit
        self.onResumeLearning = onResumeLearning
        self.onExitToDesktop = onExitToDesktop
    }

    var visibleSystemSubTabs: [ParentSystemSubTab] {
        showDevControls
            ? [.deviceSecurity, .diagnostics, .developer]
            : [.deviceSecurity, .diagnostics]
    }

    func update(
        managedApps: [ManagedAppRowModel],
        diagnostics: ParentSystemDiagnostics,
        notice: String? = nil,
        isError: Bool = false
    ) {
        self.managedApps = managedApps
        self.diagnostics = diagnostics
        if let notice {
            self.noticeBanner = notice
            self.noticeIsError = isError
        }
    }

    var selectedDetailApp: ManagedAppRowModel? {
        guard let id = selectedAppDetailId else { return nil }
        return managedApps.first { $0.id == id }
    }

    var filteredApps: [ManagedAppRowModel] {
        managedApps.filter { app in
            let matchesCat = selectedCategory == "all" || app.category.rawValue == selectedCategory
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty
                || app.name.lowercased().contains(q)
                || app.id.lowercased().contains(q)
            return matchesCat && matchesQuery
        }
    }

    func fetchRemoteFeed() {
        let trimmed = feedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            noticeBanner = "请先填写应用源 JSON 地址（如 http://127.0.0.1:8788/market-feed.json）。"
            noticeIsError = true
            return
        }
        try? feedClient.saveConfig(AppMarketFeedConfig(feedURL: trimmed))
        isFetchingFeed = true
        noticeBanner = nil

        let client = feedClient
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let doc = try await client.fetchFeed(from: trimmed)
                self.isFetchingFeed = false
                self.feedMarketName = doc.marketName
                self.feedItems = doc.apps
                self.noticeBanner = "已同步应用源「\(doc.marketName ?? "自定义源")」，共发现 \(doc.apps.count) 款应用。"
                self.noticeIsError = false
            } catch {
                self.isFetchingFeed = false
                self.noticeBanner = error.localizedDescription
                self.noticeIsError = true
            }
        }
    }

    func downloadAndInspectFeedItem(_ item: AppMarketCatalogItem) {
        guard grant.isValid(at: Date()) else {
            noticeBanner = "家长授权已到期，请重新解锁后再安装应用。"
            noticeIsError = true
            return
        }
        downloadingItemId = item.id
        let client = feedClient
        Task { @MainActor [weak self] in
            do {
                let pkgURL = try await client.downloadPackage(for: item)
                guard let self else {
                    try? FileManager.default.removeItem(at: pkgURL)
                    return
                }
                self.downloadingItemId = nil
                guard self.grant.isValid(at: Date()) else {
                    try? FileManager.default.removeItem(at: pkgURL)
                    return
                }
                self.onInstallDownloadedPackage(pkgURL)
            } catch {
                guard let self else { return }
                self.downloadingItemId = nil
                self.noticeBanner = error.localizedDescription
                self.noticeIsError = true
            }
        }
    }

    func revealInstalledFolderInFinder() {
        try? FileManager.default.createDirectory(at: installedAppsFolderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(installedAppsFolderURL)
    }

    var generatedAgentPrompt: String {
        XiaoyaAgentPromptBuilder.build(options: promptOptions)
    }

    func copyAgentPromptToClipboard() {
        let prompt = generatedAgentPrompt
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(prompt, forType: .string)

        justCopiedPrompt = true
        noticeIsError = false
        noticeBanner = "已复制「小芽外部 Agent 应用开发提示词 v1.2」（约 \(prompt.count) 字）到剪贴板。"

        copiedResetTask?.cancel()
        copiedResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.justCopiedPrompt = false
        }
    }

    func saveAgentPromptToMarkdown() {
        let panel = NSSavePanel()
        panel.title = "导出小芽 Agent 应用开发提示词"
        panel.nameFieldStringValue = "xiaoya-agent-app-prompt-v1.2.md"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try generatedAgentPrompt.write(to: url, atomically: true, encoding: .utf8)
                noticeIsError = false
                noticeBanner = "已导出开发提示词到：\(url.lastPathComponent)"
            } catch {
                noticeIsError = true
                noticeBanner = "导出失败：\(error.localizedDescription)"
            }
        }
    }

    func applyLocalTestFeedPreset() {
        feedURL = "http://127.0.0.1:8788/market-feed.json"
        fetchRemoteFeed()
    }
}

// MARK: - SwiftUI Parent Settings Center View (macOS Settings Inset-Grouped Style)

private enum ParentTheme {
    static let groupSurface = Color.white.opacity(0.68)
    static let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    static let accentSoft = Color(red: 0.865, green: 0.952, blue: 0.916)
    static let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    static let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    static let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.09)
}

private func categoryDisplayName(_ raw: String) -> String {
    switch raw {
    case "all": return "全部"
    case "core": return "核心学习"
    case "training": return "专项训练"
    case "textbook": return "电子课本"
    case "creative": return "创作探索"
    case "ai": return "智能伴学"
    case "reference": return "参考词典"
    default: return raw
    }
}

private func capabilityDisplayName(_ cap: Capability) -> (title: String, symbol: String) {
    switch cap {
    case .learningContextRead: return ("读取学习任务", "list.bullet.clipboard")
    case .learningProgressWrite: return ("保存学习进度", "square.and.arrow.down")
    case .learningTaskComplete: return ("标记任务完成", "checkmark.circle")
    case .appStorageRW: return ("私有数据存储", "internaldrive")
    case .appSummaryPublish: return ("桌面摘要卡片", "rectangle.text.below.rectangle")
    case .growthEmit: return ("上报成长记录", "sparkles")
    case .mediaAudioOutput: return ("音频与语音播放", "speaker.wave.2")
    case .mediaMicCapture: return ("麦克风采集", "mic")
    case .mediaCameraCapture: return ("摄像头采集", "camera")
    case .nativeCameraVision: return ("原生视觉分析", "eye")
    case .nativeSpeechInput: return ("原生语音输入", "waveform")
    }
}

private struct AppIconThumb: View {
    let iconURL: URL?
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(ParentTheme.accentSoft)
            if let iconURL, let nsImg = NSImage(contentsOf: iconURL) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.16)
            } else {
                Text(String(name.prefix(1)))
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(ParentTheme.accent)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .stroke(ParentTheme.border, lineWidth: 0.8)
        )
    }
}

private struct ParentCenterView: View {
    @ObservedObject var vm: ParentCenterViewModel
    @State private var showPromptPreview: Bool = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(ParentTheme.accent.opacity(0.03))
                .ignoresSafeArea()

            HStack(spacing: 0) {
                sidebar
                    .padding(.leading, 12)
                    .padding(.vertical, 12)
                detailCanvas
            }
        }
        .frame(width: 960, height: 660)
    }

    // MARK: Left Floating Liquid Glass Sidebar
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(ParentTheme.accent)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text("小芽控制中心")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ParentTheme.ink)
                    Text("授权至 \(vm.grant.expiresAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(ParentTheme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 16)

            VStack(spacing: 5) {
                ForEach(ParentCenterTab.allCases) { tab in
                    sidebarRow(tab)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(spacing: 8) {
                Button(action: vm.onResumeLearning) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("返回学习桌面")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(ParentTheme.accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button(action: vm.onExitToDesktop) {
                    Text("退出学习模式（进入维护）")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
        .frame(width: 214)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), tint: Color.white.opacity(0.14))
    }

    private func sidebarRow(_ tab: ParentCenterTab) -> some View {
        let isSelected = vm.selectedTab == tab
        let badgeCount: Int? = {
            switch tab {
            case .apps:
                return vm.managedApps.count
            case .models:
                let count = XiaoyaOSKernel.shared.models.enabledCount
                return count > 0 ? count : nil
            case .system:
                let issues = vm.diagnostics.issueCount + (vm.updateController.hasAvailableUpdate ? 1 : 0)
                return issues > 0 ? issues : nil
            }
        }()

        return Button {
            vm.selectedTab = tab
            vm.selectedAppDetailId = nil
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 20)
                    .foregroundStyle(isSelected ? ParentTheme.accent : ParentTheme.muted)
                Text(tab.rawValue)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ParentTheme.ink : ParentTheme.ink.opacity(0.82))
                Spacer()
                if let count = badgeCount {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(isSelected ? ParentTheme.accent.opacity(0.16) : ParentTheme.ink.opacity(0.07))
                        .foregroundStyle(tab == .system ? Color.orange : ParentTheme.accent)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                Capsule()
                    .fill(isSelected ? Color.white.opacity(0.84) : Color.clear)
                    .shadow(color: isSelected ? Color.black.opacity(0.05) : .clear, radius: 5, y: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: Main Detail Canvas
    private var detailCanvas: some View {
        VStack(spacing: 0) {
            if let notice = vm.noticeBanner, !notice.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: vm.noticeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(vm.noticeIsError ? Color.orange : ParentTheme.accent)
                    Text(notice)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ParentTheme.ink)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        vm.noticeBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .semibold))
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
                .padding(.horizontal, 26)
                .padding(.top, 14)
            }

            if let detailApp = vm.selectedDetailApp {
                appDetailView(detailApp)
            } else {
                switch vm.selectedTab {
                case .apps: appsManagementView
                case .models: ParentModelManagementView(registry: XiaoyaOSKernel.shared.models)
                case .system: systemManagementView
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Tab 1 - Unified Apps Management
    private var appsManagementView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Unified Page Header
            HStack(alignment: .center, spacing: 14) {
                Text("应用管理")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(ParentTheme.muted)
                    TextField("搜索应用…", text: $vm.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(ParentTheme.groupSurface, in: Capsule())
                .overlay(Capsule().stroke(ParentTheme.border))
                .frame(width: 176)

                Button(action: vm.onInstallOrUpdateLocal) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("导入应用包…")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(ParentTheme.accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 14)

            // Subtle Category Filter Bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(["all", "core", "training", "textbook", "creative", "reference"], id: \.self) { cat in
                        let active = vm.selectedCategory == cat
                        Button {
                            vm.selectedCategory = cat
                        } label: {
                            Text(categoryDisplayName(cat))
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(active ? ParentTheme.accent.opacity(0.14) : Color.clear, in: Capsule())
                                .foregroundStyle(active ? ParentTheme.accent : ParentTheme.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 26)
            }
            .padding(.bottom, 12)

            Divider().opacity(0.45).padding(.horizontal, 26)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    groupedSection(
                        title: "已收录应用（\(vm.filteredApps.count)）",
                        footer: "点击应用行可管理桌面实时卡片、权限详情、版本更新或卸载。"
                    ) {
                        if vm.filteredApps.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 22))
                                    .foregroundStyle(ParentTheme.muted.opacity(0.55))
                                Text(vm.managedApps.isEmpty ? "尚未安装学习应用，可点击右上角「导入应用包…」添加。" : "没有匹配当前筛选条件的应用。")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(ParentTheme.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 34)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(vm.filteredApps.enumerated()), id: \.element.id) { idx, app in
                                    if idx > 0 {
                                        Divider().opacity(0.5).padding(.leading, 68)
                                    }
                                    cleanAppRow(app)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            }
        }
    }

    private func cleanAppRow(_ app: ManagedAppRowModel) -> some View {
        let subtitleParts: [String] = {
            var parts = [categoryDisplayName(app.category.rawValue), "v\(app.version)"]
            if app.allowDesktopWidget && app.isEnabled {
                parts.append("桌面实时")
            }
            if !app.isEnabled {
                parts.append("已停用")
            }
            return parts
        }()

        return HStack(spacing: 12) {
            Button {
                vm.selectedAppDetailId = app.id
            } label: {
                HStack(spacing: 12) {
                    AppIconThumb(iconURL: app.iconFileURL, name: app.name, size: 40)
                        .opacity(app.isEnabled ? 1 : 0.55)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(app.isEnabled ? ParentTheme.ink : ParentTheme.muted)
                            .lineLimit(1)
                        Text(subtitleParts.joined(separator: " · "))
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParentTheme.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Toggle("", isOn: Binding(
                get: { app.isEnabled },
                set: { vm.onToggleAppEnabled(app.id, $0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)

            Button {
                vm.selectedAppDetailId = app.id
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ParentTheme.muted.opacity(0.65))
                    .frame(width: 22, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: App Detail Inspector
    private func appDetailView(_ app: ManagedAppRowModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Back Navigation Header
            HStack {
                Button {
                    vm.selectedAppDetailId = nil
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("应用管理")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(ParentTheme.accent)
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 8) {
                    if app.hasRollback {
                        secondaryCapsuleButton("回滚上一版") { vm.onRollbackApp(app.id) }
                    }
                    if app.isInstalled {
                        Button {
                            vm.onUninstallApp(app.id)
                        } label: {
                            Text("卸载")
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.09), in: Capsule())
                                .foregroundStyle(Color.red.opacity(0.88))
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: vm.onInstallOrUpdateLocal) {
                        Text("导入更新…")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(ParentTheme.accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().opacity(0.45).padding(.horizontal, 26)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Identity Summary
                    HStack(spacing: 14) {
                        AppIconThumb(iconURL: app.iconFileURL, name: app.name, size: 54)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            Text("\(categoryDisplayName(app.category.rawValue)) · v\(app.version) · \(app.sourceLabel)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.muted)
                            Text(app.id)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(ParentTheme.muted.opacity(0.8))
                        }
                        Spacer()
                    }
                    .padding(.top, 2)

                    // Switches Section
                    groupedSection(title: "儿童端策略") {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("在学习桌面启用")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(ParentTheme.ink)
                                    Text("停用后从儿童端隐藏，已保存的学习进度不会丢失。")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(ParentTheme.muted)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { app.isEnabled },
                                    set: { vm.onToggleAppEnabled(app.id, $0) }
                                ))
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .controlSize(.small)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if app.supportsDesktopWidgetManifest {
                                Divider().opacity(0.5).padding(.leading, 16)
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("允许桌面实时卡片")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(ParentTheme.ink)
                                        Text("直接在学习桌面嵌卡交互，支持无重载全屏展开。")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(ParentTheme.muted)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { app.allowDesktopWidget },
                                        set: { vm.onToggleAppDesktopWidget(app.id, $0) }
                                    ))
                                    .toggleStyle(.switch)
                                    .labelsHidden()
                                    .controlSize(.small)
                                    .disabled(!app.isEnabled)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                        }
                    }

                    // Permissions Section
                    groupedSection(title: "已授予权限（\(app.capabilities.count)）") {
                        if app.capabilities.isEmpty {
                            Text("无额外敏感权限，仅纯本地隔离运行。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.muted)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(app.capabilities.enumerated()), id: \.element) { idx, cap in
                                    if idx > 0 {
                                        Divider().opacity(0.5).padding(.leading, 44)
                                    }
                                    let info = capabilityDisplayName(cap)
                                    HStack(spacing: 10) {
                                        Image(systemName: info.symbol)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(ParentTheme.accent)
                                            .frame(width: 18)
                                        Text(info.title)
                                            .font(.system(size: 13))
                                            .foregroundStyle(ParentTheme.ink)
                                        Spacer()
                                        Text(cap.rawValue)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(ParentTheme.muted.opacity(0.8))
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                    }

                    // Network Origins Section
                    groupedSection(title: "网络外联白名单（\(app.connectOrigins.count)）") {
                        if app.connectOrigins.isEmpty {
                            Text("纯离线运行，CSP 禁止外部网络请求。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.muted)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(app.connectOrigins.enumerated()), id: \.element) { idx, origin in
                                    if idx > 0 {
                                        Divider().opacity(0.5).padding(.leading, 16)
                                    }
                                    HStack(spacing: 8) {
                                        Image(systemName: "network")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(ParentTheme.accent)
                                        Text(origin)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(ParentTheme.ink)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            }
        }
    }

    // MARK: Tab 2 - System Management with Sub-Menu
    private var systemManagementView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Unified Page Header + Capsule Sub-Menu
            HStack(alignment: .center, spacing: 14) {
                Text("系统管理")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)

                Spacer()

                HStack(spacing: 3) {
                    ForEach(vm.visibleSystemSubTabs) { subTab in
                        systemSubTabButton(subTab)
                    }
                }
                .padding(3)
                .background(Color.white.opacity(0.42), in: Capsule())
                .overlay(Capsule().stroke(ParentTheme.border))
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider().opacity(0.45).padding(.horizontal, 26)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch vm.selectedSystemSubTab {
                    case .deviceSecurity:
                        deviceSecurityContent
                    case .diagnostics:
                        diagnosticsContent
                    case .developer:
                        if vm.showDevControls {
                            developerToolsContent
                        } else {
                            deviceSecurityContent
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
            }
        }
    }

    private func systemSubTabButton(_ subTab: ParentSystemSubTab) -> some View {
        let active = vm.selectedSystemSubTab == subTab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                vm.selectedSystemSubTab = subTab
            }
        } label: {
            HStack(spacing: 5) {
                Text(subTab.rawValue)
                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                if subTab == .diagnostics && vm.diagnostics.issueCount > 0 {
                    Text("\(vm.diagnostics.issueCount)")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(Color.orange)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(active ? Color.white.opacity(0.92) : Color.clear)
                    .shadow(color: active ? Color.black.opacity(0.05) : .clear, radius: 4, y: 1)
            )
            .foregroundStyle(active ? ParentTheme.accent : ParentTheme.muted)
        }
        .buttonStyle(.plain)
    }

    // MARK: System Sub-Tab 1 - Device & Security
    private var deviceSecurityContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            groupedSection(
                title: "版本与在线更新",
                footer: "更新包通过 SHA-256（与已配置的 Ed25519 发布公钥）及系统代码签名校验后原地替换并自动重启，旧版自动保留为 XiaoyaLauncher.previous.app 以便回滚。"
            ) {
                ParentUpdateSectionView(
                    updateController: vm.updateController,
                    onPrepareInstallExit: vm.onPrepareInstallExit
                )
            }

            groupedSection(
                title: "家长 PIN 与启动模式",
                footer: "默认在当前用户目录安全保存 PBKDF2 加密的家长 PIN；如系统存在 /Library 管理员配置，则以管理员策略为最高优先级。"
            ) {
                ParentPinAndModeSectionView(
                    pinSource: vm.pinSource,
                    isAdminPolicyLocked: vm.isAdminPolicyLocked,
                    kioskEnabledByDefault: vm.kioskEnabledByDefault,
                    onChangeUserPin: vm.onChangeUserPin,
                    onToggleKioskDefault: vm.onToggleKioskDefault
                )
            }

            groupedSection(
                title: "家庭账号",
                footer: "登录后，这台 Mac 会出现在设备列表中，并同步家庭的成长记录和学科进度。"
            ) {
                PlatformPairingView(client: vm.platformPairingClient)
            }

            groupedSection(
                title: "开机与桌面守护",
                footer: "由 macOS 登录项守护进程（SMAppService）保障学习端自启与防异常退出。"
            ) {
                VStack(spacing: 0) {
                    HStack {
                        Text("当前监督状态")
                            .font(.system(size: 13))
                            .foregroundStyle(ParentTheme.muted)
                        Spacer()
                        Text(vm.diagnostics.launchAgentStatusText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ParentTheme.ink)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    Divider().opacity(0.5).padding(.leading, 16)

                    HStack(spacing: 10) {
                        Text("守护操作")
                            .font(.system(size: 13))
                            .foregroundStyle(ParentTheme.muted)
                        Spacer()
                        secondaryCapsuleButton("系统登录项设置", action: vm.onOpenLoginSettings)
                        Button(action: vm.onRegisterLaunchAgent) {
                            Text("注册登录监督")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6)
                                .background(ParentTheme.accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
            }
        }
    }

    // MARK: System Sub-Tab 2 - Runtime Diagnostics
    private var diagnosticsContent: some View {
        let allNotes = [vm.diagnostics.policyDiagnostic, vm.diagnostics.desktopDiagnostic].compactMap { $0 }
            + vm.diagnostics.registrationDiagnostics

        return VStack(alignment: .leading, spacing: 22) {
            groupedSection(title: "健康检查") {
                if allNotes.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(ParentTheme.accent)
                        Text("应用注册、策略与桌面布局校验均正常，无异常告警。")
                            .font(.system(size: 13))
                            .foregroundStyle(ParentTheme.ink)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(allNotes, id: \.self) { note in
                            Text("• \(note)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
            }

            groupedSection(title: "宿主环境") {
                VStack(spacing: 0) {
                    groupedKeyValueRow("运行模式", vm.diagnostics.runModeText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("策略来源", vm.diagnostics.policySourceText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("家长 PIN 状态", vm.diagnostics.pinStatusText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("登录监督状态", vm.diagnostics.launchAgentStatusText)
                    Divider().opacity(0.5).padding(.leading, 16)
                    groupedKeyValueRow("显示器 / 会话", "\(vm.diagnostics.screenCount) 块屏幕 · \(vm.diagnostics.guiSessionId)")
                }
            }

            groupedSection(
                title: "本地安全上下文端口",
                footer: "每个活跃受控应用独立绑定 127.0.0.1 端口与 HttpOnly Cookie 门禁。"
            ) {
                if vm.diagnostics.loopbackEndpoints.isEmpty {
                    Text("当前暂无活跃受控应用端口。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(ParentTheme.muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(vm.diagnostics.loopbackEndpoints.enumerated()), id: \.element.appId) { idx, ep in
                            if idx > 0 {
                                Divider().opacity(0.5).padding(.leading, 16)
                            }
                            HStack {
                                Text(ep.appId)
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(ParentTheme.ink)
                                Spacer()
                                Text("http://127.0.0.1:\(ep.port)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(ParentTheme.accent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                        }
                    }
                }
            }
        }
    }

    // MARK: System Sub-Tab 3 - Developer Tools (Debug / --dev only)
    private var developerToolsContent: some View {
        let promptText = vm.generatedAgentPrompt

        return VStack(alignment: .leading, spacing: 22) {
            groupedSection(title: "联调快捷操作") {
                HStack(spacing: 10) {
                    secondaryCapsuleButton("切换在线 / 离线", action: vm.onToggleOffline)
                    secondaryCapsuleButton("模拟故障恢复页", action: vm.onSimulateFailure)
                    secondaryCapsuleButton("打开 InstalledApps 目录", action: vm.revealInstalledFolderInFinder)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }

            groupedSection(
                title: "本地 / 局域网测试应用源",
                footer: "可运行 node Ops/market-feed.mjs serve 启动本地测试源，下载安装包仍经过 SHA-256 与权限审批。"
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        TextField("http://127.0.0.1:8788/market-feed.json", text: $vm.feedURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(ParentTheme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(ParentTheme.border))

                        secondaryCapsuleButton("本机测试源", action: vm.applyLocalTestFeedPreset)
                            .disabled(vm.isFetchingFeed)

                        Button {
                            vm.fetchRemoteFeed()
                        } label: {
                            HStack(spacing: 4) {
                                if vm.isFetchingFeed {
                                    ProgressView().controlSize(.small)
                                }
                                Text("同步")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(ParentTheme.accent, in: Capsule())
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isFetchingFeed)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if !vm.feedItems.isEmpty {
                        Divider().opacity(0.5).padding(.leading, 16)
                        VStack(spacing: 0) {
                            ForEach(Array(vm.feedItems.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 {
                                    Divider().opacity(0.5).padding(.leading, 16)
                                }
                                feedItemRow(item)
                            }
                        }
                    }
                }
            }

            groupedSection(
                title: "外部 AI Agent 开发提示词（规范 v1.2）",
                footer: "包含 16pt 网格、Liquid Glass 透明融合、native-card.json 原生卡片与 .xiaoyaapp 打包规范。"
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    // Action row
                    HStack(spacing: 8) {
                        Text("约 \(promptText.count) 字符")
                            .font(.system(size: 12))
                            .foregroundStyle(ParentTheme.muted)
                        Spacer()
                        secondaryCapsuleButton("恢复默认") {
                            vm.promptOptions = XiaoyaAgentPromptOptions()
                        }
                        secondaryCapsuleButton("导出 .md…", action: vm.saveAgentPromptToMarkdown)
                        Button {
                            vm.copyAgentPromptToClipboard()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: vm.justCopiedPrompt ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(vm.justCopiedPrompt ? "已复制" : "复制提示词")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(vm.justCopiedPrompt ? Color(red: 0.06, green: 0.56, blue: 0.36) : ParentTheme.accent, in: Capsule())
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    Divider().opacity(0.5).padding(.leading, 16)

                    // Idea + Tier + Options
                    VStack(alignment: .leading, spacing: 12) {
                        TextField(
                            "选填本次应用需求，例如：小学三年级英语单词听写与闪卡小工具…",
                            text: $vm.promptOptions.appIdea,
                            axis: .vertical
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ParentTheme.ink)
                        .lineLimit(2...3)
                        .padding(10)
                        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(ParentTheme.border))

                        Picker("接入档位", selection: $vm.promptOptions.tier) {
                            ForEach(XiaoyaAgentPromptTier.allCases) { tier in
                                Text(tier.displayName).tag(tier)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                            Toggle("桌面实时卡片（Liquid Glass）", isOn: $vm.promptOptions.includeDesktopWidget)
                            Toggle("原生声明式卡片（native-card.json）", isOn: $vm.promptOptions.includeNativeCard)
                            Toggle("音频 / 语音播放", isOn: $vm.promptOptions.includeAudioOutput)
                            if vm.promptOptions.tier == .full {
                                Toggle("Bridge v2 存储与摘要", isOn: $vm.promptOptions.includeBridgeStorageAndSummary)
                            }
                            Toggle("麦克风 / 摄像头采集", isOn: $vm.promptOptions.includeMediaCapture)
                        }
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                        .foregroundStyle(ParentTheme.ink)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)

                    Divider().opacity(0.5).padding(.leading, 16)

                    // Collapsible Raw Preview
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showPromptPreview.toggle()
                        }
                    } label: {
                        HStack {
                            Text(showPromptPreview ? "收起完整提示词预览" : "展开完整提示词预览")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(ParentTheme.accent)
                            Spacer()
                            Image(systemName: showPromptPreview ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ParentTheme.muted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showPromptPreview {
                        ScrollView {
                            Text(promptText)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(ParentTheme.ink.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .padding(12)
                        }
                        .frame(height: 210)
                        .background(Color.white.opacity(0.55))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                    }
                }
            }
        }
    }

    private func feedItemRow(_ item: AppMarketCatalogItem) -> some View {
        let existing = vm.managedApps.first { $0.id == item.id }
        let actionTitle: String = {
            guard let existing else { return "安装" }
            if existing.version == item.version { return "重装" }
            return "升级到 v\(item.version)"
        }()

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(item.name) · v\(item.version)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.ink)
                Text(item.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParentTheme.muted)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                vm.downloadAndInspectFeedItem(item)
            } label: {
                if vm.downloadingItemId == item.id {
                    ProgressView().controlSize(.small)
                } else {
                    Text(actionTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(ParentTheme.accent, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .disabled(vm.downloadingItemId != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    // MARK: Shared macOS Inset-Grouped Components

    private func groupedSection<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ParentTheme.muted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ParentTheme.groupSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border, lineWidth: 0.8))

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ParentTheme.muted.opacity(0.85))
                    .padding(.horizontal, 4)
            }
        }
    }

    private func groupedKeyValueRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 13))
                .foregroundStyle(ParentTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ParentTheme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func secondaryCapsuleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.78), in: Capsule())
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
        hosting.view.frame = NSRect(x: 0, y: 0, width: 960, height: 660)
        self.view = hosting.view
    }
}
