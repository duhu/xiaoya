import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Right-Click Floating Menu Popover (Actions + Care Status + Settings)

@MainActor
struct DabingRightClickMenuPopover: View {
    @ObservedObject var controller: NativeDabingPetController
    @ObservedObject private var growth = XiaoyaOSKernel.shared.growth
    @ObservedObject private var praiseService = XiaoyaOSKernel.shared.homeworkPraise
    let stageSize: CGSize
    let accent: Color

    #if DEBUG
    @ObservedObject private var voiceController = XiaoyaOSKernel.shared.dabingVoice
    @State private var debugVoiceText: String = ""
    #endif

    private var s: DabingPetSettings { controller.profile.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header + Tab Switcher
            HStack(spacing: 8) {
                let bond = controller.bondInfo
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("大饼 · \(controller.mode.displayLabel)")
                            .font(.system(size: 13, weight: .bold))
                        Text("Lv.\(bond.level) \(bond.title)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: Capsule())
                    }
                    Text(controller.isCheckedInToday
                         ? "今日已打卡 · 连续 \(controller.profile.streakDays) 天 · 轻蹭头顶可撸毛"
                         : "今日未打卡 · 点「打卡」领亲密奖励")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            // Segmented Tab Bar
            HStack(spacing: 6) {
                tabButton("互动与照料", index: 0)
                tabButton("宠物设置", index: 1)
            }

            Divider()

            if controller.menuTab == 0 {
                actionsTabContent
            } else {
                settingsTabContent
            }
        }
        .padding(14)
        .frame(width: 332)
    }

    private func tabButton(_ title: String, index: Int) -> some View {
        let active = controller.menuTab == index
        return Button {
            controller.menuTab = index
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(active ? accent.opacity(0.20) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(active ? accent : Color.clear, lineWidth: 1.2)
                )
        }
        .buttonStyle(.plain)
    }

    private var actionsTabContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 11) {
                // 4 Care Meters
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    miniMeter("心情", value: controller.profile.mood, color: Color(red: 0.89, green: 0.42, blue: 0.55))
                    miniMeter("精力", value: controller.profile.energy, color: Color(red: 0.06, green: 0.72, blue: 0.50))
                    miniMeter("水分", value: controller.profile.hydration, color: Color(red: 0.01, green: 0.52, blue: 0.78))
                    miniMeter("蓬松", value: controller.profile.fluff, color: Color(red: 0.85, green: 0.47, blue: 0.02))
                }

                // Action Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                    actionTile(
                        controller.isCheckedInToday ? "已打卡" : "打卡",
                        symbol: "checkmark.seal.fill",
                        highlight: !controller.isCheckedInToday
                    ) {
                        controller.showMenuPopover = false
                        controller.performDailyCheckIn()
                    }
                    actionTile(
                        controller.mode == .patrol ? "停下" : "散步",
                        symbol: "figure.walk"
                    ) {
                        controller.showMenuPopover = false
                        controller.togglePatrol(stageSize: stageSize)
                    }
                    actionTile("玩球", symbol: "circle.dotted.circle") {
                        controller.showMenuPopover = false
                        controller.throwYarnBall(stageSize: stageSize)
                    }
                    actionTile("零食", symbol: "birthday.cake.fill") {
                        controller.showMenuPopover = false
                        controller.feedSnack()
                    }
                    actionTile("喝水", symbol: "drop.fill") {
                        controller.showMenuPopover = false
                        controller.drinkWater()
                    }
                    actionTile("梳毛", symbol: "sparkles") {
                        controller.showMenuPopover = false
                        controller.groomCoat()
                    }
                    actionTile(
                        controller.mode == .sleep ? "叫醒" : "打盹",
                        symbol: controller.mode == .sleep ? "sun.max.fill" : "moon.zzz.fill"
                    ) {
                        controller.showMenuPopover = false
                        controller.toggleSleep()
                    }
                    actionTile("收起", symbol: "eye.slash") {
                        controller.showMenuPopover = false
                        controller.toggleVisible()
                    }
                }

                Button {
                    controller.showMenuPopover = false
                    praiseService.openArchive()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(accent)
                        Text("大饼通关日记")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(praiseService.records.isEmpty ? "暂无记录" : "\(praiseService.records.count) 篇")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()

                Divider()

                // Inline Scarf Picker (auto-wraps cleanly as more scarves are added)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("围巾装扮")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(controller.scarfStyle.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    DabingFlowLayout(horizontalSpacing: 10, verticalSpacing: 8) {
                        ForEach(DabingScarfStyle.all) { style in
                            let active = style.id == controller.profile.scarfId
                            Button {
                                controller.selectScarf(style)
                            } label: {
                                Circle()
                                    .fill(style.main)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle().stroke(active ? Color.primary : Color.white.opacity(0.65), lineWidth: active ? 2.4 : 1)
                                    )
                                    .shadow(color: active ? style.main.opacity(0.45) : .clear, radius: 4)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help(style.name)
                        }
                    }
                }

                // Inline Outfit Picker (filters out duplicate "none" catalog entry and wraps cleanly)
                let unlockedOutfits = growth.snapshot.outfitCatalog.filter {
                    $0.id != "none" && growth.snapshot.unlockedOutfits.contains($0.id)
                }
                if !unlockedOutfits.isEmpty || controller.profile.outfitId != "none" {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("节日套装")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            let currentOutfitName = unlockedOutfits.first(where: { $0.id == controller.profile.outfitId })?.name ?? "无"
                            Text(currentOutfitName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        DabingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                            optionChip("无", selected: controller.profile.outfitId == "none") {
                                controller.selectOutfit("none")
                            }
                            ForEach(unlockedOutfits) { outfit in
                                let shortName: String = switch outfit.id {
                                case "santa_suit": "圣诞帽"
                                case "winter_cape": "冬日斗篷"
                                case "star_crown": "星光皇冠"
                                case "newyear_tophat": "元旦礼帽"
                                case "fortune_tang": "福运唐装"
                                case "spring_lion": "醒狮贺岁"
                                default: outfit.name
                                }
                                optionChip(shortName, selected: controller.profile.outfitId == outfit.id) {
                                    controller.selectOutfit(outfit.id)
                                }
                            }
                        }
                    }
                }

                // Inline Head Accessory Picker (wraps cleanly and reflects active headwear state)
                let effectiveAccessory: DabingAccessory = (
                    DabingLookResolver.outfitsSuppressingHeadwear.contains(controller.profile.outfitId) && s.accessory != .glasses
                ) ? .none : s.accessory
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("头饰配饰")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(effectiveAccessory.label)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    DabingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                        ForEach(DabingAccessory.allCases) { acc in
                            optionChip(acc.label, selected: effectiveAccessory == acc) {
                                controller.selectAccessory(acc)
                            }
                        }
                    }
                }
            }
            .padding(.trailing, 2)
        }
        .frame(maxHeight: 460)
    }

    private var settingsTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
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
        .frame(maxHeight: 390)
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
                        controller.showMenuPopover = false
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
                    controller.showMenuPopover = false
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
                    controller.showMenuPopover = false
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
                        await praiseService.triggerCelebration(for: input, isOverlayBlockingDesktop: false)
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
        controller.showMenuPopover = false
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
                    .font(.system(size: 13.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(highlight ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                highlight ? accent : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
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
                .padding(.horizontal, 10)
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
