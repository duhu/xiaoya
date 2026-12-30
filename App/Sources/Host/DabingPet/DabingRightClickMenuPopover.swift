import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Shared desktop popover and courtyard panel

@MainActor
struct DabingPetMenu: View {
    @ObservedObject var controller: NativeDabingPetController
    @ObservedObject var growth: LittleForestStore
    let accent: Color
    var yard: LittleForestYardSim? = nil
    var maxHeight: CGFloat = 530
    let onOpenShop: () -> Void
    let onDismiss: () -> Void
    @ObservedObject private var seasonalTheme = XiaoyaSeasonalTheme.shared
    @State private var pendingAccessory: DabingAccessory?

    #if DEBUG
    @ObservedObject private var voiceController = XiaoyaOSKernel.shared.dabingVoice
    @State private var debugVoiceText: String = ""
    #endif

    private var s: DabingPetSettings { controller.profile.settings }
    private var contrast: Color { XiaoyaAccentContrast(accent).onFill }
    private var textAccent: Color { XiaoyaAccentContrast(accent).onPaper }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text("大饼")
                    .font(.system(size: 18, weight: .bold))
                let bond = controller.bondInfo
                Text("Lv.\(bond.level) · \(bond.title)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(textAccent)
                Spacer(minLength: 0)
                if yard == nil {
                    Text(controller.mode.displayLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭大饼菜单")
                .xiaoyaPointerHover()
            }
            HStack(spacing: 0) {
                ForEach(DabingMenuTab.allCases, id: \.self) { tab in
                    let active = controller.menuTab == tab
                    Button {
                        controller.menuTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 29)
                            .foregroundStyle(active ? contrast : Color.primary)
                            .background(active ? accent : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .xiaoyaPointerHover()
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))

            Group {
                switch controller.menuTab {
                case .care: actionsTabContent
                case .wardrobe: wardrobeContent
                case .settings: settingsTabContent
                }
            }
            .id(controller.menuTab)
            .frame(height: max(92, min(maxHeight - 109, preferredPageHeight)))
        }
        .padding(14)
        .frame(width: 336)
        .alert("换下当前的套装？", isPresented: Binding(
            get: { pendingAccessory != nil },
            set: { if !$0 { pendingAccessory = nil } }
        ), presenting: pendingAccessory) { accessory in
            Button("取消", role: .cancel) {}
            Button("换下套装") { controller.selectAccessory(accessory) }
        } message: { accessory in
            Text("戴上「\(accessory.label)」需要先换下「\(outfitName)」。套装仍会保留在衣橱里。")
        }
    }

    private var preferredPageHeight: CGFloat {
        switch controller.menuTab {
        case .care: yard == nil ? 266 : 329
        case .wardrobe:
            growth.snapshot.unlockedOutfits.count > 3 || growth.snapshot.unlockedScarves.count > 7 ? 411 : 368
        case .settings: 420
        }
    }

    private func run(_ action: DabingAction) {
        onDismiss()
        controller.performMenuAction(action, yard: yard)
    }

    private var actionsTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    miniMeter("心情", value: controller.profile.mood, color: XiaoyaPalette.statusCoral)
                    miniMeter("精力", value: controller.profile.energy, color: accent)
                }
                HStack(spacing: 16) {
                    miniMeter("水分", value: controller.profile.hydration, color: .blue)
                    miniMeter("蓬松", value: controller.profile.fluff, color: .orange)
                }
                Text(controller.isCheckedInToday
                     ? "今日已打卡 · 连续 \(controller.profile.streakDays) 天"
                     : "今日未打卡 · 点「打卡」领亲密奖励")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(DabingAction.care, id: \.self) { action in
                        let active = controller.isActive(action, yard: yard)
                        let item = action.label(active: active)
                        actionTile(item.text, symbol: item.icon, highlight: action == .checkIn && !active) {
                            run(action)
                        }
                    }
                }
                HStack(spacing: 6) {
                    ForEach(DabingAction.tricks, id: \.self) { action in
                        let item = action.label(active: false)
                        Button { run(action) } label: {
                            Label(item.text, systemImage: item.icon)
                                .font(.system(size: 13.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 31)
                                .background(accent.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
                if yard != nil {
                    sectionTitle("在小院里")
                    DabingFlowLayout(horizontalSpacing: 5) {
                        ForEach(DabingAction.yard, id: \.self) { action in
                            let item = action.label(active: controller.isActive(action, yard: yard))
                            optionChip(item.text, selected: false) { run(action) }
                        }
                    }
                }
            }
            .padding(.horizontal, 1)
        }
    }

    private var currentLook: DabingResolvedLook {
        DabingLookResolver.resolve(
            outfitId: controller.profile.outfitId, accessory: s.accessory, focusActive: controller.focusActive,
            focusBehavior: s.focusBehavior, activeFestival: seasonalTheme.activeFestival,
            suppressHolidayCap: s.suppressHolidayCap
        )
    }

    private var outfitName: String {
        if currentLook.showFestiveMiniCap { return "节日小帽" }
        return growth.snapshot.outfitCatalog.first { $0.id == currentLook.outfitId }?.name ?? "自然小毛发"
    }

    private var wardrobeContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                wardrobePreview
                let allOutfits = growth.snapshot.outfitCatalog.filter { $0.id != "none" }
                let owned = allOutfits.filter { growth.snapshot.unlockedOutfits.contains($0.id) }
                sectionTitle("已拥有的套装", "\(owned.count) / \(allOutfits.count)")
                DabingFlowLayout {
                    optionChip("不穿", selected: currentLook.outfitId == "none" && !currentLook.showFestiveMiniCap) {
                        guard currentLook.outfitId != "none" || currentLook.showFestiveMiniCap else { return }
                        _ = controller.selectOutfit("none")
                    }
                    ForEach(owned) { outfit in
                        optionChip(outfit.name, selected: currentLook.outfitId == outfit.id) {
                            guard currentLook.outfitId != outfit.id else { return }
                            if controller.selectOutfit(outfit.id) { yard?.reactEnergyPulse() }
                        }
                    }
                }
                sectionTitle("围巾", controller.scarfStyle.name)
                DabingFlowLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                    ForEach(DabingScarfStyle.all.filter { $0.id == "classic" || growth.snapshot.unlockedScarves.contains($0.id) }) { style in
                        scarfButton(style)
                    }
                }
                sectionTitle("配饰", currentLook.accessory.label)
                DabingFlowLayout {
                    ForEach(DabingAccessory.allCases) { accessory in
                        optionChip(accessory.label, selected: currentLook.accessory == accessory) {
                            chooseAccessory(accessory)
                        }
                    }
                }
                Divider()
                Button {
                    onDismiss()
                    onOpenShop()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bag")
                        Text("去礼物商城换装扮")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(textAccent)
                    .frame(minHeight: 25)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
            .padding(.horizontal, 1)
        }
        .disabled(growth.cardPurchaseInFlight)
    }

    private var wardrobePreview: some View {
        HStack(spacing: 5) {
            DabingSpriteCanvas(
                timeSec: 1, mode: .rest, fetchPhase: .idle, focusActive: controller.focusActive,
                settings: previewSettings, scarf: controller.scarfStyle, outfitId: currentLook.outfitId,
                flipX: false, isDragging: false, dragSwingAngle: 0, landingBounceAge: nil, pawSwatAge: nil,
                lookOffset: .zero, actionElapsed: 0, snackFlight: nil, particles: [],
                activeFestival: seasonalTheme.activeFestival
            )
            .frame(width: NativeDabingPetController.baseCanvasWidth, height: NativeDabingPetController.baseCanvasHeight)
            .scaleEffect(0.55)
            .frame(width: 108, height: 88)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("正在穿戴")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Text(outfitName)
                    .font(.system(size: 15, weight: .semibold))
                Text("\(controller.scarfStyle.name)围巾 · \(currentLook.accessory == .none ? "无配饰" : currentLook.accessory.label)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
        }
        .padding(.trailing, 5)
        .background(
            LinearGradient(colors: [accent.opacity(0.10), Color.orange.opacity(0.10)], startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 13)
        )
    }

    private var previewSettings: DabingPetSettings {
        var settings = s
        settings.scalePreset = .standard
        settings.anglePreference = DabingPetSettings().anglePreference
        return settings
    }

    private func chooseAccessory(_ accessory: DabingAccessory) {
        if accessory == .none, currentLook.accessory == .none, !currentLook.showFestiveMiniCap { return }
        if accessory == .none || accessory == .glasses || currentLook.outfitId == "none" {
            controller.selectAccessory(accessory)
        } else {
            pendingAccessory = accessory
        }
    }

    private func scarfButton(_ style: DabingScarfStyle) -> some View {
        let active = controller.profile.scarfId == style.id
        return Button {
            guard !active else { return }
            if controller.selectScarf(style) { yard?.reactScarf(.resolve(style.id)) }
        } label: {
            Circle()
                .fill(style.main)
                .frame(width: 24, height: 24)
                .overlay {
                    if active {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(XiaoyaAccentContrast(style.main).onFill)
                    }
                }
                .padding(3)
                .overlay(Circle().stroke(active ? style.main : Color.clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.name + "围巾")
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(style.name)
        .xiaoyaPointerHover()
    }

    private func sectionTitle(_ title: String, _ detail: String = "") -> some View {
        HStack {
            Text(title).font(.system(size: 14, weight: .semibold))
            Spacer()
            if !detail.isEmpty {
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    private var settingsTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                let visibility = DabingAction.hide.label(active: controller.profile.visible)
                Button { run(.hide) } label: {
                    Label(visibility.text, systemImage: visibility.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(accent.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                Text("体型、待机视角、活动范围与专注陪伴在桌面生效。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                settingChipRow(title: "体型大小") {
                    ForEach(DabingScalePreset.allCases) { item in
                        optionChip(item.label, selected: s.scalePreset == item) {
                            controller.updateSettings { $0.scalePreset = item }
                        }
                    }
                }

                settingChipRow(title: "待机视角") {
                    ForEach(DabingAnglePreference.allCases) { item in
                        optionChip(item.label, selected: s.anglePreference == item) {
                            controller.updateSettings { $0.anglePreference = item }
                        }
                    }
                }

                settingChipRow(title: "活动范围") {
                    ForEach(DabingRoamZone.allCases) { item in
                        optionChip(item.label, selected: s.roamZone == item) {
                            controller.updateSettings { $0.roamZone = item }
                        }
                    }
                }

                settingChipRow(title: "移动速度") {
                    ForEach(DabingMoveSpeed.allCases) { item in
                        optionChip(item.label, selected: s.moveSpeed == item) {
                            controller.updateSettings { $0.moveSpeed = item }
                        }
                    }
                }

                settingChipRow(title: "自主活跃度") {
                    ForEach(DabingActivityLevel.allCases) { item in
                        optionChip(item.label, selected: s.activityLevel == item) {
                            controller.updateSettings { $0.activityLevel = item }
                        }
                    }
                }

                settingChipRow(title: "对话气泡") {
                    ForEach(DabingSpeechMode.allCases) { item in
                        optionChip(item.label, selected: s.speechMode == item) {
                            controller.updateSettings { $0.speechMode = item }
                        }
                    }
                }

                settingChipRow(title: "专注期陪伴") {
                    ForEach(DabingFocusBehavior.allCases) { item in
                        optionChip(item.label, selected: s.focusBehavior == item) {
                            controller.updateSettings { $0.focusBehavior = item }
                        }
                    }
                }

                settingChipRow(title: "护眼与喝水提醒") {
                    ForEach(DabingReminderInterval.allCases) { item in
                        optionChip(item.label, selected: s.reminderInterval == item) {
                            controller.updateSettings { $0.reminderInterval = item }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Text("生命感与交互体验")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)

                    toggleRow("昼夜作息感知（夜晚自动静眠）", isOn: Binding(
                        get: { s.enableCircadianRhythm },
                        set: { v in controller.updateSettings { $0.enableCircadianRhythm = v } }
                    ))
                    toggleRow("拎起晃动与落地弹性", isOn: Binding(
                        get: { s.enablePhysics },
                        set: { v in controller.updateSettings { $0.enablePhysics = v } }
                    ))
                    toggleRow("眼神与头部跟随鼠标", isOn: Binding(
                        get: { s.enableEyeTracking },
                        set: { v in controller.updateSettings { $0.enableEyeTracking = v } }
                    ))
                    toggleRow("鼠标轻蹭头顶撸毛", isOn: Binding(
                        get: { s.enableHoverPetting },
                        set: { v in controller.updateSettings { $0.enableHoverPetting = v } }
                    ))
                    toggleRow("爱心 / 星星 / 足迹粒子", isOn: Binding(
                        get: { s.enableParticles },
                        set: { v in controller.updateSettings { $0.enableParticles = v } }
                    ))
                    toggleRow("触控板轻触感反馈", isOn: Binding(
                        get: { s.enableHaptics },
                        set: { v in controller.updateSettings { $0.enableHaptics = v } }
                    ))
                    toggleRow("大饼语音互动（悬停显示语音钮）", isOn: Binding(
                        get: { s.enableVoiceInteraction },
                        set: { v in controller.updateSettings { $0.enableVoiceInteraction = v } }
                    ))
                    toggleRow("Option + 空格按住和大饼说话", isOn: Binding(
                        get: { s.enableVoiceHotkey },
                        set: { v in controller.updateSettings { $0.enableVoiceHotkey = v } }
                    ))
                }

                HStack {
                    Spacer()
                    Button("恢复默认设置") {
                        controller.resetSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onMaterial)
                }

                #if DEBUG
                Divider()
                debugVoiceTestSection
                #endif
            }
            .padding(.trailing, 2)
        }

    }

    #if DEBUG
    private var debugVoiceTestSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("语音交互调试（仅 Debug）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(debugVoiceStateLabel)
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
            }

            HStack(spacing: 6) {
                TextField("输入模拟语音，如：专注20分钟数学", text: $debugVoiceText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))
                    .onSubmit { submitDebugVoiceText() }
                Button("发送") {
                    submitDebugVoiceText()
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .controlSize(.small)
                .disabled(debugVoiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            let samples = ["蝴蝶的蝶怎么写", "记一条数学作业口算20题", "今天还有什么作业", "扔毛线球"]
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                ForEach(samples, id: \.self) { sample in
                    Button {
                        onDismiss()
                        voiceController.submitTextUtterance(sample)
                    } label: {
                        Text(sample)
                            .font(.system(size: 13.5, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Button {
                    onDismiss()
                    voiceController.debugPreviewSpeakingWithBundledVoice()
                } label: {
                    Label("试播原声与嘴部动效", systemImage: "waveform")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onMaterial)
                }
                .buttonStyle(.plain)

                Button {
                    onDismiss()
                    let today = PlatformHomeworkTask.localDay()
                    let sampleTasks = [
                        HomeworkCompletedTaskSummary(id: "dbg-1", subject: "数学", title: "口算 20 题", estimatedMinutes: 15, actualMinutes: 12),
                        HomeworkCompletedTaskSummary(id: "dbg-2", subject: "语文", title: "抄写词语两遍", estimatedMinutes: 20, actualMinutes: 18),
                        HomeworkCompletedTaskSummary(id: "dbg-3", subject: "英语", title: "跟读课文两遍", estimatedMinutes: 15, actualMinutes: 14),
                    ]
                    let input = HomeworkPendingAllClearInput(
                        day: today,
                        tasks: sampleTasks,
                        allDoneStars: 2,
                        earlyStars: 1,
                        bonusStars: 3,
                        deadlineTime: "21:00",
                        isEarlyFinish: true,
                        streakDays: 5,
                        isPreview: true
                    )
                    Task { @MainActor in
                        await XiaoyaOSKernel.shared.homeworkPraise.triggerCelebration(for: input, isOverlayBlockingDesktop: false)
                    }
                } label: {
                    Label("试看全屏通关庆典", systemImage: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onMaterial)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var debugVoiceStateLabel: String {
        switch voiceController.state {
        case .idle: return "idle"
        case .preparing: return "preparing"
        case .listening: return "listening"
        case .transcribing: return "asr"
        case .thinking: return "thinking"
        case .speaking: return "speaking"
        }
    }

    private func submitDebugVoiceText() {
        let trimmed = debugVoiceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        debugVoiceText = ""
        onDismiss()
        voiceController.submitTextUtterance(trimmed)
    }
    #endif

    private func miniMeter(_ label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(round(value)))")
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(color).frame(width: g.size.width * min(1, max(0, value / 100)))
                }
            }
            .frame(height: 5)
        }
    }

    private func actionTile(_ title: String, symbol: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(highlight ? contrast : textAccent)
                    .frame(height: 22)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(highlight ? contrast : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                highlight ? accent : accent.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func settingChipRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.secondary)
            DabingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                content()
            }
        }
    }

    private func optionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    selected ? accent.opacity(0.22) : Color.primary.opacity(0.07),
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(selected ? accent : Color.clear, lineWidth: 1.2)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .xiaoyaPointerHover()
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }
}

private struct DabingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentRowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + horizontalSpacing + size.width > maxWidth {
                usedWidth = max(usedWidth, currentX)
                totalHeight += currentRowHeight + verticalSpacing
                currentX = size.width
                currentRowHeight = size.height
            } else {
                currentX = currentX == 0 ? size.width : currentX + horizontalSpacing + size.width
                currentRowHeight = max(currentRowHeight, size.height)
            }
        }
        usedWidth = max(usedWidth, currentX)
        totalHeight += currentRowHeight
        let resolvedWidth = maxWidth.isFinite ? maxWidth : usedWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var currentX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty && currentX + horizontalSpacing + size.width > bounds.width {
                rows.append([(subview, size)])
                currentX = size.width
            } else {
                rows[rows.count - 1].append((subview, size))
                currentX = currentX == 0 ? size.width : currentX + horizontalSpacing + size.width
            }
        }

        var y = bounds.minY
        for row in rows {
            let rowHeight = row.map(\.1.height).max() ?? 0
            var x = bounds.minX
            for (subview, size) in row {
                subview.place(
                    at: CGPoint(x: x, y: y + (rowHeight - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + horizontalSpacing
            }
            y += rowHeight + verticalSpacing
        }
    }
}
