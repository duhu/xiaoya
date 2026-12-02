import AppKit
import XiaoyaCore
import XiaoyaPlatform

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
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 410, height: 210))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "家长验证（原生面板）")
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
        pinField.widthAnchor.constraint(equalToConstant: 356).isActive = true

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

struct ManagedAppRowModel {
    let id: String
    let name: String
    let version: String
    let sourceLabel: String
    let isInstalled: Bool
    let hasRollback: Bool
}

@MainActor
final class ParentConsoleSheetController: NSViewController {
    private let grant: ParentAuthGrant
    private let summaryText: String
    private let noticeText: String?
    private let managedApps: [ManagedAppRowModel]
    private let showDevControls: Bool
    private let onInstallOrUpdateApp: () -> Void
    private let onRollbackApp: (String) -> Void
    private let onUninstallApp: (String) -> Void
    private let onToggleOffline: () -> Void
    private let onSimulateFailure: () -> Void
    private let onRegisterLaunchAgent: () -> Void
    private let onOpenLoginSettings: () -> Void
    private let onResumeLearning: () -> Void
    private let onExitToDesktop: () -> Void

    init(
        grant: ParentAuthGrant,
        summaryText: String,
        noticeText: String? = nil,
        managedApps: [ManagedAppRowModel] = [],
        showDevControls: Bool,
        onInstallOrUpdateApp: @escaping () -> Void = {},
        onRollbackApp: @escaping (String) -> Void = { _ in },
        onUninstallApp: @escaping (String) -> Void = { _ in },
        onToggleOffline: @escaping () -> Void,
        onSimulateFailure: @escaping () -> Void,
        onRegisterLaunchAgent: @escaping () -> Void,
        onOpenLoginSettings: @escaping () -> Void,
        onResumeLearning: @escaping () -> Void,
        onExitToDesktop: @escaping () -> Void
    ) {
        self.grant = grant
        self.summaryText = summaryText
        self.noticeText = noticeText
        self.managedApps = managedApps
        self.showDevControls = showDevControls
        self.onInstallOrUpdateApp = onInstallOrUpdateApp
        self.onRollbackApp = onRollbackApp
        self.onUninstallApp = onUninstallApp
        self.onToggleOffline = onToggleOffline
        self.onSimulateFailure = onSimulateFailure
        self.onRegisterLaunchAgent = onRegisterLaunchAgent
        self.onOpenLoginSettings = onOpenLoginSettings
        self.onResumeLearning = onResumeLearning
        self.onExitToDesktop = onExitToDesktop
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 520))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "家长管理面板（授权有效至 \(grant.expiresAt.formatted(date: .omitted, time: .shortened))）")
        title.font = .systemFont(ofSize: 16, weight: .bold)

        let info = NSTextField(wrappingLabelWithString: summaryText)
        info.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        info.textColor = .secondaryLabelColor

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(info)

        if let noticeText, !noticeText.isEmpty {
            let notice = NSTextField(wrappingLabelWithString: noticeText)
            notice.font = .systemFont(ofSize: 12, weight: .semibold)
            notice.textColor = .systemGreen
            stack.addArrangedSubview(notice)
        }

        // App Package Management Section
        let appsHeader = NSStackView()
        appsHeader.orientation = .horizontal
        appsHeader.alignment = .centerY
        appsHeader.distribution = .fill
        appsHeader.translatesAutoresizingMaskIntoConstraints = false

        let appsTitle = NSTextField(labelWithString: "学习应用管理（支持文件夹 / .zip / .xiaoyaapp 热安装与升级）")
        appsTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let installBtn = NSButton(title: "安装 / 更新应用…", target: self, action: #selector(handleInstallOrUpdate))
        installBtn.bezelStyle = .rounded

        appsHeader.addArrangedSubview(appsTitle)
        appsHeader.addArrangedSubview(spacer)
        appsHeader.addArrangedSubview(installBtn)
        stack.addArrangedSubview(appsHeader)
        appsHeader.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.drawsBackground = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.heightAnchor.constraint(equalToConstant: 150).isActive = true

        let listStack = NSStackView()
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 6
        listStack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        listStack.translatesAutoresizingMaskIntoConstraints = false

        if managedApps.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "暂无已注册学习应用")
            emptyLabel.font = .systemFont(ofSize: 12)
            emptyLabel.textColor = .secondaryLabelColor
            listStack.addArrangedSubview(emptyLabel)
        } else {
            for app in managedApps {
                let row = NSStackView()
                row.orientation = .horizontal
                row.alignment = .centerY
                row.spacing = 8
                row.translatesAutoresizingMaskIntoConstraints = false

                let label = NSTextField(
                    labelWithString: "\(app.name) (\(app.id)) · v\(app.version) · [\(app.sourceLabel)]"
                )
                label.font = .systemFont(ofSize: 12)
                label.lineBreakMode = .byTruncatingMiddle
                row.addArrangedSubview(label)

                let rowSpacer = NSView()
                rowSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
                row.addArrangedSubview(rowSpacer)

                if app.hasRollback {
                    let rbBtn = NSButton(title: "回滚", target: self, action: #selector(handleRollback(_:)))
                    rbBtn.identifier = NSUserInterfaceItemIdentifier(app.id)
                    rbBtn.controlSize = .small
                    row.addArrangedSubview(rbBtn)
                }

                if app.isInstalled {
                    let rmBtn = NSButton(title: "卸载", target: self, action: #selector(handleUninstall(_:)))
                    rmBtn.identifier = NSUserInterfaceItemIdentifier(app.id)
                    rmBtn.controlSize = .small
                    row.addArrangedSubview(rmBtn)
                }

                listStack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -20).isActive = true
            }
        }

        let clipDoc = NSView()
        clipDoc.translatesAutoresizingMaskIntoConstraints = false
        clipDoc.addSubview(listStack)
        NSLayoutConstraint.activate([
            listStack.topAnchor.constraint(equalTo: clipDoc.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: clipDoc.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: clipDoc.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: clipDoc.bottomAnchor)
        ])
        scrollView.documentView = clipDoc
        clipDoc.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
        stack.addArrangedSubview(scrollView)
        scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let agentRow = NSStackView()
        agentRow.orientation = .horizontal
        agentRow.spacing = 10
        agentRow.addArrangedSubview(NSButton(title: "注册登录监督 (SMAppService)", target: self, action: #selector(handleRegisterAgent)))
        agentRow.addArrangedSubview(NSButton(title: "打开系统登录项设置", target: self, action: #selector(handleOpenLoginSettings)))

        let actionRow = NSStackView()
        actionRow.orientation = .horizontal
        actionRow.spacing = 10
        let resumeBtn = NSButton(title: "返回学习模式", target: self, action: #selector(handleResume))
        resumeBtn.keyEquivalent = "\r"
        let exitBtn = NSButton(title: "退出学习模式（进入维护）", target: self, action: #selector(handleExit))
        actionRow.addArrangedSubview(resumeBtn)
        actionRow.addArrangedSubview(exitBtn)

        stack.addArrangedSubview(agentRow)
        if showDevControls {
            let devRow = NSStackView()
            devRow.orientation = .horizontal
            devRow.spacing = 10
            devRow.addArrangedSubview(NSButton(title: "切换模拟在线/离线", target: self, action: #selector(handleToggleOffline)))
            devRow.addArrangedSubview(NSButton(title: "模拟故障恢复页", target: self, action: #selector(handleSimulateFailure)))
            stack.addArrangedSubview(devRow)
        }
        stack.addArrangedSubview(actionRow)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -20)
        ])
        self.view = root
    }

    @objc private func handleInstallOrUpdate() { onInstallOrUpdateApp() }
    @objc private func handleRollback(_ sender: NSButton) {
        if let appId = sender.identifier?.rawValue { onRollbackApp(appId) }
    }
    @objc private func handleUninstall(_ sender: NSButton) {
        if let appId = sender.identifier?.rawValue { onUninstallApp(appId) }
    }
    @objc private func handleToggleOffline() { onToggleOffline() }
    @objc private func handleSimulateFailure() { onSimulateFailure() }
    @objc private func handleRegisterAgent() { onRegisterLaunchAgent() }
    @objc private func handleOpenLoginSettings() { onOpenLoginSettings() }
    @objc private func handleResume() { onResumeLearning() }
    @objc private func handleExit() { onExitToDesktop() }
}
