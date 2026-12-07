import SwiftUI

// MARK: - Parent Control Center Card + Interactive Key-Capture Config Sheet

@MainActor
struct ParentKeypadSectionView: View {
    @ObservedObject var manager: QuickKeypadManager
    let availableApps: [QuickKeypadAppOption]

    @State private var showConfigSheet = false

    private let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
    private let ink = Color(red: 0.10, green: 0.18, blue: 0.15)
    private let muted = Color(red: 0.36, green: 0.44, blue: 0.41)

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: Connection & device status
            HStack(spacing: 10) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ink)
                    Text(statusSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()

                if manager.config.device == nil, let suggested = manager.connectedKeyboards.first {
                    Button {
                        manager.bindDevice(suggested)
                        if !manager.permissionStatus.isGranted {
                            manager.requestInputMonitoringPermission()
                        }
                    } label: {
                        Text("一键绑定")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    manager.refreshPermissionStatus()
                    showConfigSheet = true
                } label: {
                    Text("配置键位…")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.78), in: Capsule())
                        .overlay(Capsule().stroke(Color.black.opacity(0.10)))
                        .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if manager.config.device != nil {
                Divider().opacity(0.5).padding(.leading, 16)

                HStack(spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { manager.config.enabled },
                        set: { manager.setEnabled($0) }
                    )) {
                        Text("启用全局快捷小键盘（已配置 \(manager.config.bindings.count) 个键）")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ink)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }

            if !manager.permissionStatus.isGranted {
                Divider().opacity(0.5).padding(.leading, 16)
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Text("需授予「输入监控」权限以独占捕获 USB 小键盘（不干扰主键盘打字）")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("请求授权") {
                        manager.requestInputMonitoringPermission()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("系统设置") {
                        manager.openInputMonitoringSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            } else if let error = manager.seizeErrorMessage {
                Divider().opacity(0.5).padding(.leading, 16)
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.system(size: 11.5))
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
        .onAppear {
            manager.refreshPermissionStatus()
        }
        .sheet(isPresented: $showConfigSheet) {
            QuickKeypadConfigSheet(manager: manager, availableApps: availableApps)
        }
    }

    private var statusDotColor: Color {
        guard manager.config.device != nil else {
            return manager.connectedKeyboards.isEmpty ? muted.opacity(0.45) : .orange
        }
        if !manager.config.enabled { return muted.opacity(0.45) }
        if !manager.permissionStatus.isGranted || manager.seizeErrorMessage != nil { return .orange }
        return manager.isBoundDeviceConnected ? accent : .orange
    }

    private var statusTitle: String {
        if let bound = manager.config.device {
            if !manager.config.enabled {
                return "已暂停 · \(bound.productName)"
            }
            return manager.isBoundDeviceConnected
                ? "已连接 · \(bound.productName)"
                : "未插入 · \(bound.productName)"
        }
        if let first = manager.connectedKeyboards.first {
            return "检测到外接键盘 · \(first.productName)"
        }
        return "尚未绑定外接小键盘"
    }

    private var statusSubtitle: String {
        if let bound = manager.config.device {
            let roller = manager.config.captureConsumerRoller ? "滚轮已接管" : "滚轮保留系统音量"
            return "\(bound.hexSummary) · \(manager.captureMode.displayLabel) · \(roller)"
        }
        if let first = manager.connectedKeyboards.first {
            return "\(first.hexSummary) · 点击「一键绑定」启用 K810 快捷控制"
        }
        return "插入 USB 小键盘后可绑定为小芽实体控制台"
    }
}

// MARK: - Interactive Key-Capture Configuration Sheet

@MainActor
struct QuickKeypadConfigSheet: View {
    @ObservedObject var manager: QuickKeypadManager
    let availableApps: [QuickKeypadAppOption]

    @Environment(\.dismiss) private var dismiss
    @State private var capturingTargetId: UUID? = nil
    @State private var capturingNewBinding = false

    private let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
    private let ink = Color(red: 0.10, green: 0.18, blue: 0.15)
    private let muted = Color(red: 0.36, green: 0.44, blue: 0.41)
    private let border = Color.black.opacity(0.08)

    private var allActionChoices: [QuickKeypadAction] {
        var choices = QuickKeypadAction.builtInChoices
        for app in availableApps {
            choices.append(.openSpecificApp(appId: app.appId, title: app.title))
        }
        return choices
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(accent.opacity(0.04))
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 12) {
                    Image(systemName: "keyboard.badge.ellipsis")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("外接快捷小键盘配置")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ink)
                        Text("仅独占选中的 USB 小键盘，完全不影响主键盘正常打字与输入 PIN。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    if let last = manager.lastPressedKey {
                        Text("刚按下：\(last.displayLabel)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                Divider().opacity(0.45)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 1. Permission banner if needed
                        if !manager.permissionStatus.isGranted {
                            HStack(spacing: 10) {
                                Image(systemName: "exclamationmark.shield.fill")
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("需要先开启「输入监控」权限")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(ink)
                                    Text("开启后可实时录入实体按键并在后台全局生效；如刚勾选，请点右侧「刷新状态」。")
                                        .font(.system(size: 11))
                                        .foregroundStyle(muted)
                                }
                                Spacer()
                                Button("打开设置") { manager.openInputMonitoringSettings() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(accent)
                                    .controlSize(.small)
                                Button("刷新状态") { manager.reconfigureSeizeManager() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            .padding(12)
                            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange.opacity(0.25)))
                        }

                        // 2. Device selection card
                        sectionBlock(title: "1. 选择要绑定的小键盘设备") {
                            VStack(spacing: 0) {
                                if manager.connectedKeyboards.isEmpty {
                                    Text("未检测到外接键盘，请插入 USB 小键盘。")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(muted)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(14)
                                } else {
                                    ForEach(Array(manager.connectedKeyboards.enumerated()), id: \.element.id) { idx, dev in
                                        let isSelected = manager.config.device?.matches(
                                            vendorID: dev.vendorID,
                                            productID: dev.productID
                                        ) ?? false
                                        HStack(spacing: 10) {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "keyboard")
                                                .foregroundStyle(isSelected ? accent : muted)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(dev.productName)
                                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                                    .foregroundStyle(ink)
                                                Text(dev.hexSummary)
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(muted)
                                            }
                                            Spacer()
                                            if isSelected {
                                                Button("解除绑定") {
                                                    manager.bindDevice(nil)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                            } else {
                                                Button("绑定此设备") {
                                                    manager.bindDevice(dev)
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .tint(accent)
                                                .controlSize(.small)
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)

                                        if idx < manager.connectedKeyboards.count - 1 {
                                            Divider().opacity(0.45).padding(.leading, 14)
                                        }
                                    }
                                }

                                Divider().opacity(0.45).padding(.leading, 14)

                                Toggle(isOn: Binding(
                                    get: { manager.config.captureConsumerRoller },
                                    set: { manager.setCaptureConsumerRoller($0) }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("接管右侧金属滚轮为小芽自定义操作")
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(ink)
                                        Text("关闭时（推荐）：金属滚轮继续原生调节 macOS 音量；开启后：可映射为「专注时长 ±5 分钟」等操作。")
                                            .font(.system(size: 11))
                                            .foregroundStyle(muted)
                                    }
                                }
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .tint(accent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }

                        // 3. Key bindings card
                        sectionBlock(
                            title: "2. 按键映射（点击左侧键帽可按实体键重录）",
                            trailing: {
                                Button {
                                    startCaptureForNewBinding()
                                } label: {
                                    Label(capturingNewBinding ? "等待按键中…" : "录入新按键", systemImage: "plus.circle.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(capturingNewBinding ? .blue : accent)
                                }
                                .buttonStyle(.plain)
                                .disabled(manager.config.device == nil || !manager.permissionStatus.isGranted)
                            }
                        ) {
                            VStack(spacing: 0) {
                                if manager.isCapturingKey {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text("请直接按下小键盘上的实体键（支持 12 个机械键、五向摇杆\(manager.config.captureConsumerRoller ? "及金属滚轮" : "")）…")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(.blue)
                                        Spacer()
                                        Button("取消") {
                                            cancelCapture()
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    .padding(12)
                                    .background(Color.blue.opacity(0.08))
                                    Divider().opacity(0.45)
                                }

                                if manager.config.bindings.isEmpty {
                                    Text("暂无按键映射，点击右上角「录入新按键」或下方「恢复 K810 默认键位」。")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(muted)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(14)
                                } else {
                                    ForEach(Array(manager.config.bindings.enumerated()), id: \.element.id) { idx, item in
                                        let isRebinding = capturingTargetId == item.id
                                        HStack(spacing: 10) {
                                            Button {
                                                startCaptureForExisting(item)
                                            } label: {
                                                Text(isRebinding ? "请按键…" : item.key.displayLabel)
                                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isRebinding ? .white : ink)
                                                    .frame(minWidth: 92)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(
                                                        isRebinding ? Color.blue : accent.opacity(0.14),
                                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    )
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                            .stroke(isRebinding ? Color.blue : accent.opacity(0.30))
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(manager.config.device == nil || !manager.permissionStatus.isGranted)
                                            .help("点击后按下小键盘实体键即可替换键位")

                                            Image(systemName: "arrow.right")
                                                .font(.system(size: 11))
                                                .foregroundStyle(muted.opacity(0.7))

                                            Picker("", selection: Binding(
                                                get: { item.action },
                                                set: { manager.updateBindingAction(id: item.id, action: $0) }
                                            )) {
                                                ForEach(choicesIncluding(item.action), id: \.self) { choice in
                                                    Label(choice.displayName, systemImage: choice.iconName)
                                                        .tag(choice)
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
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(Color.red.opacity(0.75))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)

                                        if idx < manager.config.bindings.count - 1 {
                                            Divider().opacity(0.45).padding(.leading, 14)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }

                Divider().opacity(0.45)

                // Footer
                HStack {
                    Button("恢复 K810 默认键位") {
                        cancelCapture()
                        manager.resetToDefaultK810Bindings()
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button("完成") {
                        cancelCapture()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .frame(width: 580, height: 600)
        .onDisappear {
            cancelCapture()
        }
    }

    private func choicesIncluding(_ current: QuickKeypadAction) -> [QuickKeypadAction] {
        var list = allActionChoices
        if !list.contains(current) {
            list.append(current)
        }
        return list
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
        manager.beginKeyCapture { key in
            manager.upsertBinding(key: key, action: .interactDabing)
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
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)
                Spacer()
                trailing()
            }
            content()
                .background(Color.white.opacity(0.76), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(border))
        }
    }
}
