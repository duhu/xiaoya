import SwiftUI

// MARK: - Dedicated Inline Shortcuts Tab (Free Any Connected/Paired Keyboard)

@MainActor
struct ParentShortcutsTabView: View {
    @ObservedObject var manager: QuickKeypadManager
    let availableApps: [QuickKeypadAppOption]

    @State private var capturingTargetId: UUID? = nil
    @State private var capturingNewBinding = false

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    private let surface = Color.white.opacity(0.84)
    private let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.09)

    private var selectedDeviceIdBinding: Binding<String> {
        Binding(
            get: { manager.config.device?.id ?? "__all__" },
            set: { newId in
                if newId == "__all__" {
                    manager.bindDevice(nil)
                } else if let found = manager.connectedKeyboards.first(where: { $0.id == newId }) {
                    manager.bindDevice(found)
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. Scope & Enable Card
            sectionBlock(title: "快捷键与生效键盘") {
                VStack(spacing: 0) {
                    // Row 1: Master enable + status pill
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 7) {
                                Text("启用键盘快捷键")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(ink)
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(statusDotColor)
                                        .frame(width: 6, height: 6)
                                    Text(statusBadgeText)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(statusDotColor)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(statusDotColor.opacity(0.11), in: Capsule())
                            }
                            Text("支持 Mac 内置键盘、蓝牙键盘与 USB 外接键盘，打字时自动避让不冲突")
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { manager.config.enabled },
                            set: { manager.setEnabled($0) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .tint(accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider().opacity(0.5).padding(.leading, 16)

                    // Row 2: Keyboard scope selector (All Keyboards by default)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("生效键盘范围")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(ink)
                            Text(scopeSubtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                        }
                        Spacer()
                        Picker("", selection: selectedDeviceIdBinding) {
                            Text("全部已连接 / 配对键盘（推荐）").tag("__all__")
                            if !manager.connectedKeyboards.isEmpty {
                                Divider()
                                ForEach(manager.connectedKeyboards) { dev in
                                    Text("\(dev.productName)（\(dev.isBuiltIn ? "内置" : "外接")）")
                                        .tag(dev.id)
                                }
                            }
                            if let bound = manager.config.device,
                               !manager.connectedKeyboards.contains(where: { $0.id == bound.id }) {
                                Divider()
                                Text("\(bound.productName)（未连接）").tag(bound.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 230, alignment: .trailing)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9.5)

                    if manager.config.device != nil {
                        Divider().opacity(0.5).padding(.leading, 16)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("接管外接小键盘滚轮 / 媒体键")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(ink)
                                Text("关闭时保留系统音量调节；开启后可映射为专注时长 ±5 分钟")
                                    .font(.system(size: 13))
                                    .foregroundStyle(muted)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { manager.config.captureConsumerRoller },
                                set: { manager.setCaptureConsumerRoller($0) }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                            .tint(accent)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9.5)
                    }

                    if manager.config.enabled && !manager.permissionStatus.isGranted {
                        Divider().opacity(0.5).padding(.leading, 16)
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Image(systemName: "hand.raised.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.orange)
                                    Text("当前仅在小芽窗口内生效")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(ink)
                                }
                                Text("授权「输入监控」后，切到其他应用时也能全局响应快捷键。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(muted)
                            }
                            Spacer(minLength: 6)
                            Button("请求授权") {
                                manager.requestInputMonitoringPermission()
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(Color.white.opacity(0.84), in: Capsule())
                            .overlay(Capsule().strokeBorder(border, lineWidth: 0.85))
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()

                            Button("系统设置") {
                                manager.openInputMonitoringSettings()
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(accent.opacity(0.13), in: Capsule())
                            .overlay(Capsule().strokeBorder(accent.opacity(0.28), lineWidth: 0.85))
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.orange.opacity(0.055))
                    } else if let error = manager.seizeErrorMessage {
                        Divider().opacity(0.5).padding(.leading, 16)
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("重试") {
                                manager.reconfigureSeizeManager()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                    }
                }
            }

            // 2. Editable Shortcuts List (Inline — no nested modal sheet!)
            sectionBlock(
                title: "自定义快捷键（共 \(manager.config.bindings.count) 项 · 点击左侧键帽录入）",
                trailing: {
                    HStack(spacing: 8) {
                        Button("恢复推荐") {
                            cancelCapture()
                            manager.resetToDefaultUniversalBindings()
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Color.white.opacity(0.75), in: Capsule())
                        .overlay(Capsule().strokeBorder(border, lineWidth: 0.8))
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        Button {
                            startCaptureForNewBinding()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .bold))
                                Text(capturingNewBinding ? "等待按键…" : "新增快捷键")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(capturingNewBinding ? .blue : accent)
                            .padding(.horizontal, 10.5)
                            .padding(.vertical, 4.5)
                            .background((capturingNewBinding ? Color.blue : accent).opacity(0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder((capturingNewBinding ? Color.blue : accent).opacity(0.28), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
            ) {
                VStack(spacing: 0) {
                    if manager.isCapturingKey {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini)
                                Text("请按下任意快捷键（支持单键如 F5 / KP 1 或组合键如 ⌥1 / ⌘⇧F，按 ESC 取消）…")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.blue)
                                Spacer()
                                Button("取消") {
                                    cancelCapture()
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(ink)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Color.white.opacity(0.85), in: Capsule())
                                .overlay(Capsule().strokeBorder(border, lineWidth: 0.8))
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                            if let hint = manager.keyCaptureHint {
                                HStack(spacing: 5) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.orange)
                                    Text(hint)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.blue.opacity(0.075))
                        Divider().opacity(0.45)
                    }

                    if manager.config.bindings.isEmpty {
                        Text("暂无自定义快捷键，点击右上角「新增快捷键」或「恢复推荐」快速配置。")
                            .font(.system(size: 13.5))
                            .foregroundStyle(muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                    } else {
                        ForEach(Array(manager.config.bindings.enumerated()), id: \.element.id) { idx, item in
                            let isRebinding = capturingTargetId == item.id
                            HStack(spacing: 10) {
                                Button {
                                    startCaptureForExisting(item)
                                } label: {
                                    Text(isRebinding ? "请按键…" : item.key.displayLabel)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(isRebinding ? .white : ink)
                                        .frame(minWidth: 96)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5.5)
                                        .background(
                                            isRebinding ? Color.blue : accent.opacity(0.11),
                                            in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                                .strokeBorder(isRebinding ? Color.blue : accent.opacity(0.26), lineWidth: 0.85)
                                        )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .help("点击后在任意已连接键盘按下目标键或组合键")

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 13))
                                    .foregroundStyle(muted.opacity(0.65))

                                Picker("", selection: Binding(
                                    get: { item.action },
                                    set: { manager.updateBindingAction(id: item.id, action: $0) }
                                )) {
                                    ForEach(QuickKeypadActionCategory.allCases) { category in
                                        let items = QuickKeypadAction.choices(in: category, availableApps: availableApps)
                                        Section(category.title) {
                                            ForEach(items, id: \.self) { choice in
                                                Label(choice.displayName, systemImage: choice.iconName)
                                                    .tag(choice)
                                            }
                                        }
                                    }
                                    if !allKnownChoices.contains(item.action) {
                                        Section("当前已选") {
                                            Label(item.action.displayName, systemImage: item.action.iconName)
                                                .tag(item.action)
                                        }
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    if capturingTargetId == item.id { cancelCapture() }
                                    manager.removeBinding(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundStyle(muted.opacity(0.75))
                                        .frame(width: 26, height: 26)
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .help("删除此快捷键")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7.5)

                            if idx < manager.config.bindings.count - 1 {
                                Divider().opacity(0.45).padding(.leading, 16)
                            }
                        }
                    }
                }
            }

            // 3. Built-in In-App Reference Strip
            sectionBlock(title: "页面内置快捷键（无需配置）") {
                HStack(spacing: 14) {
                    builtInShortcutChip(key: "⌘ K", label: "问生字面板")
                    builtInShortcutChip(key: "Esc", label: "关闭浮层 / 收起全屏专注与待机时钟")
                    builtInShortcutChip(key: "Enter", label: "闹钟响铃快速开始下一轮")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            manager.refreshPermissionStatus()
        }
        .onChange(of: manager.isCapturingKey) { _, capturing in
            if !capturing {
                capturingTargetId = nil
                capturingNewBinding = false
            }
        }
        .onDisappear {
            cancelCapture()
        }
    }

    private var allKnownChoices: [QuickKeypadAction] {
        QuickKeypadActionCategory.allCases.flatMap {
            QuickKeypadAction.choices(in: $0, availableApps: availableApps)
        }
    }

    private var statusDotColor: Color {
        if !manager.config.enabled { return muted.opacity(0.45) }
        if manager.seizeErrorMessage != nil { return .orange }
        if manager.config.device != nil {
            return manager.isBoundDeviceConnected ? accent : .orange
        }
        return manager.permissionStatus.isGranted ? accent : .blue
    }

    private var statusBadgeText: String {
        if !manager.config.enabled { return "已暂停" }
        if manager.seizeErrorMessage != nil { return "需检查" }
        if manager.config.device != nil {
            return manager.isBoundDeviceConnected ? "已连接" : "未连接"
        }
        return manager.permissionStatus.isGranted ? "全局生效" : "应用内生效"
    }

    private var scopeSubtitle: String {
        if let bound = manager.config.device {
            return "仅响应 \(bound.productName)（\(bound.hexSummary)）"
        }
        let count = manager.connectedKeyboards.count
        return count > 0
            ? "当前检测到 \(count) 台已连接键盘，全部可用"
            : "自动支持任意已连接或蓝牙配对键盘"
    }

    private func builtInShortcutChip(key: String, label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(muted)
                .lineLimit(1)
        }
    }

    private func startCaptureForExisting(_ binding: QuickKeypadBinding) {
        capturingNewBinding = false
        capturingTargetId = binding.id
        manager.beginKeyCapture { key in
            manager.upsertBinding(id: binding.id, key: key, action: binding.action)
            capturingTargetId = nil
        }
    }

    private func startCaptureForNewBinding() {
        capturingTargetId = nil
        capturingNewBinding = true
        let usedActions = Set(manager.config.bindings.map(\.action))
        let suggestedAction = QuickKeypadAction.builtInChoices.first(where: { !usedActions.contains($0) }) ?? .toggleFocusTimer
        manager.beginKeyCapture { key in
            manager.upsertBinding(key: key, action: suggestedAction)
            capturingNewBinding = false
        }
    }

    private func cancelCapture() {
        capturingTargetId = nil
        capturingNewBinding = false
        manager.cancelKeyCapture()
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        sectionBlock(title: title, trailing: { EmptyView() }, content: content)
    }

    @ViewBuilder
    private func sectionBlock<Trailing: View, Content: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            HStack {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(muted)
                    .padding(.leading, 16)
                Spacer()
                trailing()
            }
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(border))
        }
    }
}

// MARK: - Logi POP Mouse Voice Button Status & Permission Card

@MainActor
struct ParentPopMouseSectionView: View {
    @ObservedObject var monitor: LogiPopMousePTTMonitor
    var showPermissionBanner: Bool = true

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Connection & readiness status (aligned strictly on 16pt rail)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 7) {
                        Text(statusTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ink)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 6, height: 6)
                            Text(statusBadgeText)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(statusDotColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(statusDotColor.opacity(0.11), in: Capsule())
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()

                if showPermissionBanner && monitor.isEnabled && !monitor.hasInputMonitoringPermission {
                    Button("请求授权") {
                        monitor.requestInputMonitoringPermission()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("系统设置") {
                        monitor.openInputMonitoringSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .controlSize(.small)
                } else if monitor.isEnabled && monitor.hasInputMonitoringPermission && !monitor.isConnected {
                    Button("打开蓝牙") {
                        monitor.openBluetoothSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("刷新") {
                        monitor.refreshStatus()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else if monitor.isEnabled && monitor.hasInputMonitoringPermission && !monitor.isReady {
                    Button("重试") {
                        monitor.refreshStatus()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().opacity(0.5).padding(.leading, 16)

            // Row 2: Left-aligned Enable Toggle
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用顶部语音键按住说话")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(ink)
                    Text("蓝牙连接 Logi POP Mouse 后自动识别，无需安装 Logi Options+")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { monitor.isEnabled },
                    set: { monitor.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(accent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9.5)

            // Row 3: Live button test indicator (when enabled, permitted, and connected)
            if monitor.isEnabled && monitor.hasInputMonitoringPermission && monitor.isReady {
                Divider().opacity(0.5).padding(.leading, 16)
                HStack(spacing: 8) {
                    Image(systemName: monitor.isTopButtonPressed ? "mic.fill" : (monitor.lastTestPressedAt != nil ? "checkmark.circle.fill" : "computermouse.fill"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(monitor.isTopButtonPressed ? Color.white : accent)
                        .frame(width: 26, height: 26)
                        .background(
                            monitor.isTopButtonPressed ? accent : accent.opacity(0.12),
                            in: Circle()
                        )
                        .scaleEffect(monitor.isTopButtonPressed ? 1.12 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: monitor.isTopButtonPressed)

                    Text(liveTestText)
                        .font(.system(size: 13, weight: monitor.isTopButtonPressed ? .semibold : .regular))
                        .foregroundStyle(monitor.isTopButtonPressed ? accent : muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .onAppear {
            monitor.refreshStatus()
        }
    }

    private var statusDotColor: Color {
        if !monitor.isEnabled { return .gray.opacity(0.5) }
        if !monitor.hasInputMonitoringPermission { return .orange }
        if monitor.isReady { return .green }
        if monitor.isConnected { return .blue }
        return .gray.opacity(0.5)
    }

    private var statusBadgeText: String {
        if !monitor.isEnabled { return "已停用" }
        if !monitor.hasInputMonitoringPermission { return "待授权" }
        if monitor.isReady { return "已就绪" }
        if monitor.isConnected { return "连接中" }
        return "未连接"
    }

    private var statusTitle: String {
        if !monitor.isEnabled {
            return "已停用语音鼠标按键"
        }
        if !monitor.hasInputMonitoringPermission {
            return "等待「输入监控」权限"
        }
        if monitor.isReady {
            return "Logi POP Mouse 已就绪"
        }
        if monitor.isConnected {
            return "已检测到 Logi POP Mouse，正在激活顶部键…"
        }
        return "未检测到 Logi POP Mouse"
    }

    private var statusSubtitle: String {
        if !monitor.isEnabled {
            return "顶部自定义键已恢复罗技默认行为"
        }
        if !monitor.hasInputMonitoringPermission {
            return "完成上方「输入监控」授权后自动接管顶部语音键"
        }
        if monitor.isReady {
            return "小芽作业台按住向伴读提问；主桌面按住唤醒大饼语音"
        }
        if let err = monitor.lastErrorMessage {
            return err
        }
        if monitor.isConnected {
            return "请轻动鼠标或按一下顶部键唤醒蓝牙连接"
        }
        return "请在 macOS「蓝牙」中连上 Logi POP Mouse，连上即自动识别"
    }

    private var liveTestText: String {
        if monitor.isTopButtonPressed {
            return "正在按住顶部语音键 · 信号正常！"
        }
        if monitor.lastTestPressedAt != nil {
            return "按键测试通过 · 顶部语音键已正常工作"
        }
        return "现在可以按一下滚轮后方的顶部键测试连接（设置页打开期间不会误触发录音）"
    }
}
