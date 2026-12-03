import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Parent PIN Sheet (Native AppKit)

/// Native AppKit modal sheet for parent PIN authentication backed by `ParentPinVerifier` (PBKDF2 + SQLite lockout).
@MainActor
final class ParentPinSheetController: NSViewController {
    private let verifier: ParentPinVerifier
    private let authRecord: ParentAuthRecord?
    private let allowDevFallback: Bool
    private let onAuthenticated: () -> Void
    private let onCancel: () -> Void

    private let pinField = NSSecureTextField()
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let unlockButton = NSButton(title: "解锁", target: nil, action: nil)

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
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 220))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "家长验证 · 小芽控制中心")
        title.font = .systemFont(ofSize: 17, weight: .bold)

        let hintText: String
        if authRecord != nil {
            hintText = "请输入管理员配置的家长 PIN（PBKDF2 离线校验 + 递增防爆破）"
        } else if allowDevFallback {
            hintText = "未检测到管理员 parent-auth.json，当前 --dev 模式允许临时调试 PIN：2468"
        } else {
            hintText = "尚未配置管理员家长 PIN，请先在管理员账户运行 Ops/set-parent-pin.sh"
        }
        let hint = NSTextField(wrappingLabelWithString: hintText)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor

        pinField.placeholderString = "输入家长 PIN"
        pinField.translatesAutoresizingMaskIntoConstraints = false
        pinField.widthAnchor.constraint(equalToConstant: 368).isActive = true

        errorLabel.font = .systemFont(ofSize: 12)
        errorLabel.textColor = .systemRed

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 10

        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(handleCancel))
        cancelBtn.keyEquivalent = "\u{1b}"

        unlockButton.target = self
        unlockButton.action = #selector(handleUnlock)
        unlockButton.keyEquivalent = "\r"
        unlockButton.bezelStyle = .rounded
        unlockButton.isEnabled = (authRecord != nil) || allowDevFallback

        buttons.addArrangedSubview(cancelBtn)
        buttons.addArrangedSubview(unlockButton)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(hint)
        stack.addArrangedSubview(pinField)
        stack.addArrangedSubview(errorLabel)
        stack.addArrangedSubview(buttons)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 22)
        ])
        self.view = root
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(pinField)
    }

    @objc private func handleUnlock() {
        let entered = pinField.stringValue
        pinField.stringValue = ""

        if authRecord == nil && allowDevFallback {
            if entered == "2468" {
                onAuthenticated()
            } else {
                errorLabel.stringValue = "调试 PIN 不正确（默认 2468）。"
            }
            return
        }

        unlockButton.isEnabled = false
        errorLabel.stringValue = "正在校验…"
        let record = authRecord
        let verifier = self.verifier

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let outcome = try await verifier.verify(pin: entered, against: record)
                self.unlockButton.isEnabled = true
                switch outcome {
                case .authenticated:
                    self.errorLabel.stringValue = ""
                    self.onAuthenticated()
                case let .invalidPin(failedCount, lockoutSeconds):
                    if let lockoutSeconds {
                        self.errorLabel.stringValue = "PIN 不正确（累计 \(failedCount) 次），请等待 \(lockoutSeconds) 秒后重试。"
                    } else {
                        self.errorLabel.stringValue = "PIN 不正确（已失败 \(failedCount) 次）。"
                    }
                case let .lockedOut(remainingSeconds):
                    self.errorLabel.stringValue = "尝试过于频繁，请 \(remainingSeconds) 秒后再试。"
                case .notConfigured:
                    self.errorLabel.stringValue = "未配置有效家长凭证，请在管理员账户初始化。"
                }
            } catch {
                self.unlockButton.isEnabled = true
                self.errorLabel.stringValue = "校验过程异常，请重试。"
            }
        }
    }

    @objc private func handleCancel() {
        pinField.stringValue = ""
        onCancel()
    }
}

// MARK: - Parent Settings Center & App Market Models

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
    case market = "应用市场"
    case installed = "已装应用"
    case aiPrompt = "AI 开发提示词"
    case settings = "系统与安全"
    case diagnostics = "运行诊断"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .market: return "square.grid.2x2.fill"
        case .installed: return "app.badge.checkmark.fill"
        case .aiPrompt: return "sparkles"
        case .settings: return "gearshape.2.fill"
        case .diagnostics: return "waveform.path.ecg"
        }
    }
}

@MainActor
final class ParentCenterViewModel: ObservableObject {
    @Published var selectedTab: ParentCenterTab = .market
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
        self.onResumeLearning = onResumeLearning
        self.onExitToDesktop = onExitToDesktop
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
            noticeBanner = "请先填写应用源 JSON 地址（如 http://bam.home:8090/apps-feed.json）。"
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

    func copyAgentPromptToClipboard(fromMarketShortcut: Bool = false) {
        let prompt = generatedAgentPrompt
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(prompt, forType: .string)

        justCopiedPrompt = true
        noticeIsError = false
        noticeBanner = fromMarketShortcut
            ? "已复制「小芽外部 Agent 应用开发提示词」（约 \(prompt.count) 字），可直接发给任意 AI Agent；也可切到左侧「AI 开发提示词」自定义需求。"
            : "已复制「小芽外部 Agent 应用开发提示词」（约 \(prompt.count) 字）到剪贴板，发给其他 AI Agent 即可按规范开发并打包 .xiaoyaapp。"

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
        panel.nameFieldStringValue = "xiaoya-agent-app-prompt.md"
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

// MARK: - SwiftUI Parent Settings Center & App Market View

private enum ParentTheme {
    static let canvas = Color(red: 0.965, green: 0.972, blue: 0.958)
    static let sidebar = Color(red: 0.933, green: 0.953, blue: 0.940)
    static let card = Color.white
    static let accent = Color(red: 0.043, green: 0.431, blue: 0.310)
    static let accentSoft = Color(red: 0.882, green: 0.957, blue: 0.922)
    static let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    static let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    static let border = Color(red: 0.078, green: 0.208, blue: 0.176).opacity(0.09)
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
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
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
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .stroke(ParentTheme.border, lineWidth: 1)
        )
    }
}

private struct ParentCenterView: View {
    @ObservedObject var vm: ParentCenterViewModel
    @State private var showFeedConfig: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailCanvas
        }
        .frame(width: 940, height: 640)
        .background(ParentTheme.canvas)
    }

    // MARK: Left Sidebar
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
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    Text("授权至 \(vm.grant.expiresAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(ParentTheme.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 18)

            VStack(spacing: 4) {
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
                    .background(ParentTheme.accent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
        .background(ParentTheme.sidebar)
    }

    private func sidebarRow(_ tab: ParentCenterTab) -> some View {
        let isSelected = vm.selectedTab == tab
        let badgeCount: Int? = {
            switch tab {
            case .installed: return vm.managedApps.count
            case .diagnostics:
                let issues = vm.diagnostics.registrationDiagnostics.count
                    + (vm.diagnostics.policyDiagnostic == nil ? 0 : 1)
                    + (vm.diagnostics.desktopDiagnostic == nil ? 0 : 1)
                return issues > 0 ? issues : nil
            default: return nil
            }
        }()

        return Button {
            vm.selectedTab = tab
            vm.selectedAppDetailId = nil
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                    .foregroundStyle(isSelected ? ParentTheme.accent : ParentTheme.muted)
                Text(tab.rawValue)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? ParentTheme.ink : ParentTheme.ink.opacity(0.85))
                Spacer()
                if let count = badgeCount {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(isSelected ? ParentTheme.accent.opacity(0.14) : Color.black.opacity(0.06))
                        .foregroundStyle(tab == .diagnostics ? Color.orange : ParentTheme.accent)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.white : Color.clear)
                    .shadow(color: isSelected ? Color.black.opacity(0.05) : .clear, radius: 4, y: 1)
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
                        .foregroundStyle(vm.noticeIsError ? Color.orange : ParentTheme.accent)
                    Text(notice)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(ParentTheme.ink)
                    Spacer()
                    Button {
                        vm.noticeBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ParentTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(vm.noticeIsError ? Color.orange.opacity(0.12) : ParentTheme.accentSoft)
                Divider()
            }

            if let detailApp = vm.selectedDetailApp {
                appDetailView(detailApp)
            } else {
                switch vm.selectedTab {
                case .market: marketView
                case .installed: installedAppsView
                case .aiPrompt: aiPromptView
                case .settings: settingsView
                case .diagnostics: diagnosticsView
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Tab 1 - App Market
    private var marketView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Hero Banner
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("APP MARKET")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(1.1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.18))
                                .clipShape(Capsule())
                            Text("零重启热加载 · 安全沙箱隔离")
                                .font(.system(size: 11.5))
                                .opacity(0.88)
                        }
                        Text("小芽学习应用市场")
                            .font(.system(size: 22, weight: .bold))
                        Text("导入外部 Agent 或开发者构建的应用目录 / .xiaoyaapp / .zip，自动完成 CSP、路径与权限体检，家长审批后立即可用。")
                            .font(.system(size: 12.5))
                            .opacity(0.92)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(.white)

                    Spacer(minLength: 10)

                    VStack(spacing: 8) {
                        Button(action: vm.onInstallOrUpdateLocal) {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.app.fill")
                                Text("导入本地应用包…")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.white)
                            .foregroundStyle(ParentTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.copyAgentPromptToClipboard(fromMarketShortcut: true)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: vm.justCopiedPrompt ? "checkmark.circle.fill" : "sparkles")
                                    .font(.system(size: 11))
                                Text(vm.justCopiedPrompt ? "已复制开发提示词" : "一键复制 Agent 提示词")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.18))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showFeedConfig.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "globe")
                                    .font(.system(size: 11))
                                Text(showFeedConfig ? "收起在线应用源" : "配置在线 / 局域网源")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(.white.opacity(0.92))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.043, green: 0.431, blue: 0.310), Color(red: 0.067, green: 0.569, blue: 0.408)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Optional Remote/LAN App Source Config
                if showFeedConfig {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("远程 / 局域网应用源（market-feed.json）")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ParentTheme.ink)
                            Spacer()
                            Button {
                                vm.applyLocalTestFeedPreset()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "bolt.horizontal.circle.fill")
                                        .font(.system(size: 11))
                                    Text("填入本机测试源并同步")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(ParentTheme.accentSoft)
                                .foregroundStyle(ParentTheme.accent)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(vm.isFetchingFeed)
                        }
                        HStack(spacing: 10) {
                            TextField("例如：http://127.0.0.1:8788/market-feed.json", text: $vm.feedURL)
                                .textFieldStyle(.roundedBorder)
                            Button {
                                vm.fetchRemoteFeed()
                            } label: {
                                if vm.isFetchingFeed {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("同步清单")
                                }
                            }
                            .disabled(vm.isFetchingFeed)
                        }
                        Text("下载安装包时自动校验 SHA-256，并在安装前仍经过家长权限审批与 CSP 门禁。本机调试可运行 node Ops/market-feed.mjs serve。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParentTheme.muted)
                    }
                    .padding(14)
                    .background(ParentTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ParentTheme.border))
                }

                // Remote Feed Shelf (when loaded)
                if !vm.feedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("在线应用源：\(vm.feedMarketName ?? "发现新应用")")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                            ForEach(vm.feedItems) { item in
                                feedItemCard(item)
                            }
                        }
                    }
                }

                // Search & Category Filter Bar
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(ParentTheme.muted)
                        TextField("搜索应用名称或 ID…", text: $vm.searchText)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(ParentTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ParentTheme.border))
                    .frame(width: 220)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(["all", "core", "training", "textbook", "creative", "reference"], id: \.self) { cat in
                                let active = vm.selectedCategory == cat
                                Button {
                                    vm.selectedCategory = cat
                                } label: {
                                    Text(categoryDisplayName(cat))
                                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(active ? ParentTheme.accent : ParentTheme.card)
                                        .foregroundStyle(active ? .white : ParentTheme.ink)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(active ? Color.clear : ParentTheme.border))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // App Cards Grid
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("本机收录应用（\(vm.filteredApps.count)）")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        Spacer()
                        Text("点击卡片查看权限详情、更新或管理桌面形态")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParentTheme.muted)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                        ForEach(vm.filteredApps) { app in
                            marketAppCard(app)
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private func marketAppCard(_ app: ManagedAppRowModel) -> some View {
        Button {
            vm.selectedAppDetailId = app.id
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    AppIconThumb(iconURL: app.iconFileURL, name: app.name, size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(app.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                                .lineLimit(1)
                            if !app.isEnabled {
                                Text("已停用")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.gray.opacity(0.16))
                                    .foregroundStyle(.secondary)
                                    .clipShape(Capsule())
                            }
                        }
                        Text("\(app.id) · v\(app.version)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(ParentTheme.muted)
                        HStack(spacing: 6) {
                            pillTag(categoryDisplayName(app.category.rawValue), tint: ParentTheme.accent)
                            pillTag(app.sourceLabel, tint: app.isInstalled ? .blue : ParentTheme.muted)
                            if app.allowDesktopWidget {
                                pillTag("桌面实时", tint: Color(red: 0.06, green: 0.52, blue: 0.35))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }

                Divider()

                HStack {
                    Text("权限 \(app.capabilities.count) 项 · 外联 \(app.connectOrigins.count) 源")
                        .font(.system(size: 11.5))
                        .foregroundStyle(ParentTheme.muted)
                    Spacer()
                    Text("管理与详情 ›")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ParentTheme.accent)
                }
            }
            .padding(14)
            .background(ParentTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))
            .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private func feedItemCard(_ item: AppMarketCatalogItem) -> some View {
        let existing = vm.managedApps.first { $0.id == item.id }
        let actionTitle: String = {
            guard let existing else { return "获取安装" }
            if existing.version == item.version { return "重装 v\(item.version)" }
            return "升级到 v\(item.version)"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)
                    Text("\(item.id) · v\(item.version)\(item.author.map { " · \($0)" } ?? "")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(ParentTheme.muted)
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
                            .background(ParentTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
                .disabled(vm.downloadingItemId != nil)
            }
            Text(item.summary)
                .font(.system(size: 12))
                .foregroundStyle(ParentTheme.muted)
                .lineLimit(2)

            HStack(spacing: 6) {
                pillTag(categoryDisplayName(item.category), tint: ParentTheme.accent)
                if item.supportsDesktopWidget {
                    pillTag("桌面实时", tint: Color(red: 0.06, green: 0.52, blue: 0.35))
                }
                if let sha = item.sha256, !sha.isEmpty {
                    pillTag("SHA-256 校验", tint: .blue)
                }
                Spacer()
                if let bytes = item.sizeBytes, bytes > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(ParentTheme.muted)
                }
            }
        }
        .padding(14)
        .background(ParentTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.accent.opacity(0.25)))
    }

    // MARK: App Detail Inspector
    private func appDetailView(_ app: ManagedAppRowModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button {
                    vm.selectedAppDetailId = nil
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                        Text("返回列表")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.accent)
                }
                .buttonStyle(.plain)

                // Header Card
                HStack(spacing: 16) {
                    AppIconThumb(iconURL: app.iconFileURL, name: app.name, size: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(app.name)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        Text("\(app.id) · 版本 v\(app.version) · \(app.sourceLabel)")
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(ParentTheme.muted)
                        HStack(spacing: 8) {
                            pillTag(categoryDisplayName(app.category.rawValue), tint: ParentTheme.accent)
                            if let sizeText = app.widgetSizeSummary {
                                pillTag("桌面格位 \(sizeText)", tint: .blue)
                            }
                            if let port = app.loopbackPort {
                                pillTag("安全端口 127.0.0.1:\(port)", tint: .green)
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        Button(action: vm.onInstallOrUpdateLocal) {
                            Text("导入新版本更新…")
                                .font(.system(size: 12.5, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(ParentTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 8) {
                            if app.hasRollback {
                                Button("回滚上一版") { vm.onRollbackApp(app.id) }
                                    .controlSize(.small)
                            }
                            if app.isInstalled {
                                Button("卸载应用", role: .destructive) { vm.onUninstallApp(app.id) }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(18)
                .background(ParentTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))

                // Quick Policy Switches
                VStack(alignment: .leading, spacing: 12) {
                    Text("儿童端权限与桌面策略")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ParentTheme.ink)

                    Toggle(isOn: Binding(
                        get: { app.isEnabled },
                        set: { vm.onToggleAppEnabled(app.id, $0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("在儿童学习桌面启用此应用")
                                .font(.system(size: 13.5, weight: .medium))
                            Text("停用后将从儿童端工具栏隐藏，已保存的学习数据不会被删除。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(ParentTheme.muted)
                        }
                    }
                    .toggleStyle(.switch)

                    if app.supportsDesktopWidgetManifest {
                        Divider()
                        Toggle(isOn: Binding(
                            get: { app.allowDesktopWidget },
                            set: { vm.onToggleAppDesktopWidget(app.id, $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("允许作为桌面实时运行卡片（Live Widget）")
                                    .font(.system(size: 13.5, weight: .medium))
                                Text("开启后可直接嵌在学习桌面上完整交互，并支持 0ms 全屏展开。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(ParentTheme.muted)
                            }
                        }
                        .toggleStyle(.switch)
                        .disabled(!app.isEnabled)
                    }
                }
                .padding(16)
                .background(ParentTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))

                // Capabilities & Connect Origins
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("已授予能力（\(app.capabilities.count)）")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        if app.capabilities.isEmpty {
                            Text("无额外敏感权限（纯本地隔离运行）")
                                .font(.system(size: 12))
                                .foregroundStyle(ParentTheme.muted)
                        } else {
                            ForEach(app.capabilities, id: \.self) { cap in
                                let info = capabilityDisplayName(cap)
                                HStack(spacing: 8) {
                                    Image(systemName: info.symbol)
                                        .font(.system(size: 12))
                                        .foregroundStyle(ParentTheme.accent)
                                        .frame(width: 18)
                                    Text(info.title)
                                        .font(.system(size: 12.5))
                                    Spacer()
                                    Text(cap.rawValue)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(ParentTheme.muted)
                                }
                            }
                        }
                    }
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ParentTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("网络外联白名单（\(app.connectOrigins.count)）")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        if app.connectOrigins.isEmpty {
                            Text("纯离线运行（CSP 禁止一切外部网络请求）")
                                .font(.system(size: 12))
                                .foregroundStyle(ParentTheme.muted)
                        } else {
                            ForEach(app.connectOrigins, id: \.self) { origin in
                                HStack(spacing: 6) {
                                    Image(systemName: "network")
                                        .font(.system(size: 11))
                                        .foregroundStyle(ParentTheme.accent)
                                    Text(origin)
                                        .font(.system(size: 12, design: .monospaced))
                                }
                            }
                        }
                    }
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ParentTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))
                }
            }
            .padding(22)
        }
    }

    // MARK: Tab 2 - Installed Apps Manager
    private var installedAppsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已装应用与权限开关")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(ParentTheme.ink)
                        Text("实时控制应用启停、桌面实时运行权限、版本回滚与数据清理，改动即时生效。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ParentTheme.muted)
                    }
                    Spacer()
                    Button("打开安装目录") { vm.revealInstalledFolderInFinder() }
                        .controlSize(.regular)
                    Button(action: vm.onInstallOrUpdateLocal) {
                        Label("安装 / 更新…", systemImage: "plus")
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(ParentTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 10) {
                    ForEach(vm.managedApps) { app in
                        HStack(spacing: 12) {
                            AppIconThumb(iconURL: app.iconFileURL, name: app.name, size: 42)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(app.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(ParentTheme.ink)
                                    Text("v\(app.version)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(ParentTheme.muted)
                                    pillTag(app.sourceLabel, tint: app.isInstalled ? .blue : ParentTheme.muted)
                                }
                                Text(app.id)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(ParentTheme.muted)
                            }
                            Spacer()

                            if app.supportsDesktopWidgetManifest {
                                Toggle("桌面运行", isOn: Binding(
                                    get: { app.allowDesktopWidget },
                                    set: { vm.onToggleAppDesktopWidget(app.id, $0) }
                                ))
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .disabled(!app.isEnabled)
                            }

                            Toggle("启用", isOn: Binding(
                                get: { app.isEnabled },
                                set: { vm.onToggleAppEnabled(app.id, $0) }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Button("详情") { vm.selectedAppDetailId = app.id }
                                .controlSize(.small)

                            if app.hasRollback {
                                Button("回滚") { vm.onRollbackApp(app.id) }
                                    .controlSize(.small)
                            }
                            if app.isInstalled {
                                Button("卸载", role: .destructive) { vm.onUninstallApp(app.id) }
                                    .controlSize(.small)
                            }
                        }
                        .padding(14)
                        .background(ParentTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ParentTheme.border))
                    }
                }
            }
            .padding(22)
        }
    }

    // MARK: Tab 3 - External AI Agent App Development Prompt Studio
    private var aiPromptView: some View {
        let promptText = vm.generatedAgentPrompt

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("AI 共创 · 外部 Agent 应用开发提示词")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                            pillTag("自包含规范 v1.1", tint: ParentTheme.accent)
                        }
                        Text("一键复制发给 Claude Code / Cursor / Codex / Gemini 等任意 AI Agent，无需小芽源码即可按规范独立开发并打包出可直接导入的 .xiaoyaapp 应用。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ParentTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button {
                        vm.copyAgentPromptToClipboard()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: vm.justCopiedPrompt ? "checkmark.circle.fill" : "doc.on.doc.fill")
                                .font(.system(size: 13))
                            Text(vm.justCopiedPrompt ? "已复制到剪贴板" : "一键复制提示词")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(vm.justCopiedPrompt ? Color(red: 0.06, green: 0.56, blue: 0.36) : ParentTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // Quick Customizer Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("定制本次开发要求（选填，留空则自动带通用需求占位符）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ParentTheme.ink)
                        Spacer()
                        Button("恢复默认") {
                            vm.promptOptions = XiaoyaAgentPromptOptions()
                        }
                        .controlSize(.small)
                        Button("导出为 .md…") {
                            vm.saveAgentPromptToMarkdown()
                        }
                        .controlSize(.small)
                    }

                    TextField(
                        "例如：做一个小学三年级英语单词听写与闪卡小工具，支持语音朗读、拼写打卡和每日 10 词目标…",
                        text: $vm.promptOptions.appIdea,
                        axis: .vertical
                    )
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)

                    HStack(spacing: 12) {
                        Text("接入档位：")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(ParentTheme.muted)
                        Picker("", selection: $vm.promptOptions.tier) {
                            ForEach(XiaoyaAgentPromptTier.allCases) { tier in
                                Text(tier.displayName).tag(tier)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    HStack(spacing: 14) {
                        Toggle("桌面实时卡片", isOn: $vm.promptOptions.includeDesktopWidget)
                            .toggleStyle(.checkbox)
                        Toggle("音频/语音播放", isOn: $vm.promptOptions.includeAudioOutput)
                            .toggleStyle(.checkbox)
                        if vm.promptOptions.tier == .full {
                            Toggle("SQLite 存储与摘要卡 (Bridge v2)", isOn: $vm.promptOptions.includeBridgeStorageAndSummary)
                                .toggleStyle(.checkbox)
                        }
                        Toggle("麦克风 / 摄像头", isOn: $vm.promptOptions.includeMediaCapture)
                            .toggleStyle(.checkbox)
                    }
                    .font(.system(size: 12))
                }
                .padding(16)
                .background(ParentTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))

                // Live Prompt Preview Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "text.document")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.accent)
                            Text("完整提示词实时预览")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(ParentTheme.ink)
                        }
                        Spacer()
                        Text("约 \(promptText.count) 字符 · 已涵盖 manifest / CSP / 排版 / Bridge v2 / .xiaoyaapp 打包")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParentTheme.muted)
                    }

                    ScrollView {
                        Text(promptText)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(ParentTheme.ink.opacity(0.92))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(12)
                    }
                    .frame(height: 290)
                    .background(Color(red: 0.968, green: 0.976, blue: 0.964))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ParentTheme.border))
                }
                .padding(16)
                .background(ParentTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))
            }
            .padding(22)
        }
    }

    // MARK: Tab 4 - System & Security Settings
    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("系统与家长安全设置")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)

                settingsCard(title: "开机守护与登录监督（SMAppService）", symbol: "lock.shield.fill") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("当前监督状态：\(vm.diagnostics.launchAgentStatusText)")
                                .font(.system(size: 13.5, weight: .medium))
                            Text("开启后可防止学习端异常退出，并由守护进程保障 Kiosk 学习模式。")
                                .font(.system(size: 12))
                                .foregroundStyle(ParentTheme.muted)
                        }
                        Spacer()
                        Button("注册登录监督", action: vm.onRegisterLaunchAgent)
                        Button("系统登录项设置", action: vm.onOpenLoginSettings)
                    }
                }

                settingsCard(title: "桌面陪伴宠物 · 大饼", symbol: "pawprint.fill") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("大饼已入驻学习桌面角落，支持摸头互动、玩毛线球、喂零食、更换 7 款针织围巾，并在专注计时期间自动进入安静伴学打盹。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ParentTheme.muted)
                        Text("提示：可在学习桌面直接悬停或右键大饼进行互动与显示/隐藏切换。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(ParentTheme.accent)
                    }
                }

                if vm.showDevControls {
                    settingsCard(title: "管理后台配对", symbol: "link") {
                        PlatformPairingView(client: vm.platformPairingClient)
                    }

                    settingsCard(title: "开发者联调工具（仅 Debug / --dev 模式）", symbol: "wrench.and.screwdriver.fill") {
                        HStack(spacing: 10) {
                            Button("切换模拟在线 / 离线", action: vm.onToggleOffline)
                            Button("模拟故障恢复页", action: vm.onSimulateFailure)
                            Button("在 Finder 查看 InstalledApps", action: vm.revealInstalledFolderInFinder)
                        }
                    }
                }

                settingsCard(title: "维护与退出", symbol: "power") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("退出学习模式将解除 Kiosk 锁定并进入维护状态。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.muted)
                        }
                        Spacer()
                        Button("退出学习模式（进入维护）", role: .destructive, action: vm.onExitToDesktop)
                    }
                }
            }
            .padding(22)
        }
    }

    // MARK: Tab 4 - Diagnostics
    private var diagnosticsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("运行状态与安全诊断")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)

                settingsCard(title: "宿主环境概览", symbol: "cpu") {
                    VStack(spacing: 8) {
                        diagRow("运行模式", vm.diagnostics.runModeText)
                        Divider()
                        diagRow("策略来源", vm.diagnostics.policySourceText)
                        Divider()
                        diagRow("家长 PIN 状态", vm.diagnostics.pinStatusText)
                        Divider()
                        diagRow("登录监督状态", vm.diagnostics.launchAgentStatusText)
                        Divider()
                        diagRow("显示器 / GUI 会话", "\(vm.diagnostics.screenCount) 块屏幕 · 会话 \(vm.diagnostics.guiSessionId)")
                    }
                }

                settingsCard(title: "本地 Loopback 安全上下文端口（isSecureContext: true）", symbol: "lock.laptopcomputer") {
                    if vm.diagnostics.loopbackEndpoints.isEmpty {
                        Text("当前暂无活跃受控应用端口（打开或挂载桌面实时应用后自动按 appId 分配独立端口）。")
                            .font(.system(size: 12))
                            .foregroundStyle(ParentTheme.muted)
                    } else {
                        VStack(spacing: 8) {
                            ForEach(vm.diagnostics.loopbackEndpoints, id: \.appId) { ep in
                                HStack {
                                    Text(ep.appId)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                    Spacer()
                                    Text("http://127.0.0.1:\(ep.port)")
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(ParentTheme.accent)
                                    pillTag("HttpOnly Cookie 门禁", tint: .green)
                                }
                            }
                        }
                    }
                }

                settingsCard(title: "诊断告警", symbol: "stethoscope") {
                    let allNotes = [vm.diagnostics.policyDiagnostic, vm.diagnostics.desktopDiagnostic].compactMap { $0 }
                        + vm.diagnostics.registrationDiagnostics
                    if allNotes.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(ParentTheme.accent)
                            Text("所有应用注册、策略与桌面布局校验健康，无异常告警。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(ParentTheme.ink)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(allNotes, id: \.self) { note in
                                Text("• \(note)")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private func settingsCard<Content: View>(title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ParentTheme.accent)
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ParentTheme.ink)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ParentTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ParentTheme.border))
    }

    private func diagRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 12.5))
                .foregroundStyle(ParentTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(ParentTheme.ink)
        }
    }

    private func pillTag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.12))
            .foregroundStyle(tint)
            .clipShape(Capsule())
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
        hosting.view.frame = NSRect(x: 0, y: 0, width: 940, height: 640)
        self.view = hosting.view
    }
}
