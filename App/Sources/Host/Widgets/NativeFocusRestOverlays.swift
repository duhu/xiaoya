import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Shared Hands-Free Voice Reply Strip (Used by Completion & Rest Wake-Up Cards)

@MainActor
struct FocusHandsFreeVoicePill: View {
    @ObservedObject var dabingVoice: DabingVoiceController
    let accent: Color
    let context: FocusVoiceReplyContext

    var body: some View {
        switch dabingVoice.followUpState {
        case .awaitingSpeechEnd:
            HStack(spacing: 5) {
                Image(systemName: "waveform")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text("大饼提问中…")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent.opacity(0.08), in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.22), lineWidth: 0.8))

        case let .listening(remainingSeconds, speechDetected):
            HStack(spacing: 6) {
                liveLevelBars(level: dabingVoice.micLevel, active: speechDetected)
                Text(speechDetected ? "正在听你说…" : "正在听 · \(remainingSeconds)s")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                Button {
                    dabingVoice.cancelFollowUpListening()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .frame(width: 22, height: 22)
                        .background(XiaoyaPalette.ink.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("停止语音收音")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(accent.opacity(0.11), in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.34), lineWidth: 0.9))

        case .recognizing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.78)
                Text("识别中…")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accent.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(accent.opacity(0.24), lineWidth: 0.8))

        case .idle, .feedback:
            Button {
                XiaoyaOSKernel.shared.startManualFocusVoiceReply(context: context)
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(isFeedback ? "再说一遍" : "语音回答")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
            }
            .buttonStyle(FocusVoiceReplyPillStyle(accent: accent))
            .help("开启 10 秒免按语音收音，直接说出你的选择")
        }
    }

    private var isFeedback: Bool {
        if case .feedback = dabingVoice.followUpState { return true }
        return false
    }

    private func liveLevelBars(level: CGFloat, active: Bool) -> some View {
        let clamped = min(1.0, max(0.18, level * 1.45 + (active ? 0.25 : 0.08)))
        return HStack(spacing: 2) {
            Capsule()
                .fill(accent)
                .frame(width: 2.2, height: max(4, 11 * clamped * 0.72))
            Capsule()
                .fill(accent)
                .frame(width: 2.2, height: max(5, 12 * clamped))
            Capsule()
                .fill(accent)
                .frame(width: 2.2, height: max(4, 11 * clamped * 0.80))
        }
        .frame(height: 12)
        .animation(.easeOut(duration: 0.09), value: level)
    }
}

private struct FocusVoiceReplyPillStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent)
    }

    private struct BodyView: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let accent: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isHovered ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                .padding(.horizontal, 10.5)
                .padding(.vertical, 5)
                .contentShape(Capsule())
                .xiaoyaLiquidGlass(
                    in: Capsule(),
                    tint: configuration.isPressed
                        ? accent.opacity(0.22)
                        : (isHovered ? accent.opacity(0.14) : Color.white.opacity(0.26)),
                    interactive: true
                )
                .overlay(
                    Capsule().strokeBorder(
                        isHovered ? accent.opacity(0.40) : Color.white.opacity(0.62),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
                )
                .shadow(
                    color: (isHovered ? accent : Color.black).opacity(isHovered ? 0.12 : 0.03),
                    radius: isHovered ? 6 : 2,
                    y: isHovered ? 2 : 1
                )
                .scaleEffect(!reduceMotion ? (configuration.isPressed ? 0.955 : (isHovered ? 1.025 : 1.0)) : 1.0)
                .offset(y: !reduceMotion ? (configuration.isPressed ? 0.4 : (isHovered ? -0.6 : 0)) : 0)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover { isHovered = $0 }
        }
    }
}

// MARK: - Unified Post-Focus Completion & Rest Decision Overlay (Enlarged Single Card)

/// 专注结束后的唯一整合结算大卡片（合并原桌面复盘卡与休息询问卡）：
/// 上半区展示完整彩虹专注复盘与三项指标；下半区衔接休息时长选择与大饼 10 秒免按语音回答。
@MainActor
struct NativeFocusRestPromptOverlay: View {
    @ObservedObject var focusService: FocusSessionService
    @ObservedObject var homeworkController: NativeHomeworkController
    @ObservedObject var dabingVoice: DabingVoiceController
    let accent: Color
    let onOpenLittleForest: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedMinutes: Int
    @State private var selectedSegmentId: UUID? = nil
    @State private var completedInOverlayRecordId: UUID? = nil
    @State private var isEditingCustom: Bool = false
    @State private var customInput: String = ""
    @FocusState private var isCustomFocused: Bool

    init(
        focusService: FocusSessionService,
        homeworkController: NativeHomeworkController,
        dabingVoice: DabingVoiceController = XiaoyaOSKernel.shared.dabingVoice,
        accent: Color,
        onOpenLittleForest: (() -> Void)? = nil
    ) {
        self.focusService = focusService
        self.homeworkController = homeworkController
        self.dabingVoice = dabingVoice
        self.accent = accent
        self.onOpenLittleForest = onOpenLittleForest
        _selectedMinutes = State(initialValue: focusService.restMinutes)
    }

    private var parsedCustomMinutes: Int? {
        FocusRestAlarmRules.parseCustomMinutes(customInput)
    }

    private var effectiveMinutes: Int {
        if isEditingCustom {
            return parsedCustomMinutes ?? selectedMinutes
        }
        return selectedMinutes
    }

    private var isCustomInvalid: Bool {
        isEditingCustom && parsedCustomMinutes == nil
    }

    private var voiceHelperCaption: String {
        switch dabingVoice.followUpState {
        case .awaitingSpeechEnd:
            return "大饼说完后会自动听你回答 10 秒，也可以直接点击下方按钮。"
        case let .listening(_, speechDetected):
            return speechDetected
                ? "听到你说话啦，说完停一下会自动执行…"
                : "可直接说「休息 5 分钟」「再来一轮」或「不学了」"
        case .recognizing:
            return "正在理解你的回答…"
        case let .feedback(message):
            return message
        case .idle:
            return "定好休息闹钟后，时间到了会有清脆铃声和大饼叫你回来。"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    focusService.dismissRestPrompt()
                }

            VStack(alignment: .leading, spacing: 18) {
                headerRow

                if let record = focusService.lastRecord {
                    reviewSection(record: record)
                }

                Divider()
                    .overlay(XiaoyaPalette.hairline)

                restAndVoiceSection

                bottomActionButtons
            }
            .padding(26)
            .frame(width: 552)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(Color(red: 0.992, green: 0.988, blue: 0.976).opacity(0.80))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.68), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.15), radius: 32, y: 14)
        }
        .onAppear {
            selectedSegmentId = nil
            completedInOverlayRecordId = nil
            selectedMinutes = focusService.restMinutes
            if !FocusRestAlarmRules.presetMinutes.contains(selectedMinutes) {
                isEditingCustom = true
                customInput = String(selectedMinutes)
            }
        }
        .onChange(of: focusService.lastRecord?.id) { _, _ in
            completedInOverlayRecordId = nil
        }
    }

    // MARK: - Top Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.opacity(0.12))
                    .frame(width: 28, height: 28)
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)
            }

            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("本轮专注完成")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundStyle(XiaoyaPalette.ink)
                if let record = focusService.lastRecord, let subtitle = goalSubtitle(for: record) {
                    Text(subtitle)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let record = focusService.lastRecord {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("+\(record.energyCells) 格")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(FocusClockState.focus.textColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(FocusClockState.focus.pillBackground.opacity(0.92), in: Capsule())
            }

            Button {
                focusService.dismissRestPrompt()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .frame(width: 30, height: 30)
                    .background(XiaoyaPalette.ink.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.escape, modifiers: [])
            .help("关闭回到桌面（Esc）")
        }
    }

    // MARK: - Complete Focus Review Section

    private func reviewSection(record: FocusSessionRecord) -> some View {
        let inspected = record.segments.first(where: { $0.id == selectedSegmentId })
        return VStack(alignment: .leading, spacing: 12) {
            // Interactive 3-color rainbow segment bar
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let total = max(1.0, record.totals.totalMs)
                    HStack(spacing: 2) {
                        ForEach(record.segments) { seg in
                            let segW = max(6, geo.size.width * (seg.durationMs / total))
                            let isSelected = (seg.id == selectedSegmentId)
                            Button {
                                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                    selectedSegmentId = (selectedSegmentId == seg.id) ? nil : seg.id
                                }
                            } label: {
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(seg.state.rainbowColor.opacity(0.90))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .stroke(isSelected ? XiaoyaPalette.ink : Color.clear, lineWidth: 1.5)
                                    )
                                    .frame(width: segW, height: isSelected ? 13 : 11)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .frame(height: 14)

                if let seg = inspected {
                    let minuteIndex = max(1, Int(floor(seg.startMs / 60_000.0)) + 1)
                    Text("第 \(minuteIndex) 分钟左右：\(seg.state.label)（持续 \(FocusClockEngine.formatDurationChinese(seg.durationMs))）")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(seg.state.textColor)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(seg.state.pillBackground.opacity(0.90), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    HStack(spacing: 12) {
                        legendDot(state: .focus)
                        legendDot(state: .distracted)
                        legendDot(state: .interrupted)
                        Spacer(minLength: 0)
                        Text("点击色块看详情")
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
            }

            // 3-Column Metrics Summary
            HStack(spacing: 10) {
                metricTile(
                    title: "有效专注",
                    value: FocusClockEngine.formatDurationMMSS(record.totals.focusMs),
                    sub: "\(record.totals.focusPercent)%",
                    tint: FocusClockState.focus.textColor
                )
                metricTile(
                    title: "最长连续",
                    value: FocusClockEngine.formatDurationMMSS(record.totals.longestFocusMs),
                    sub: "单段最高",
                    tint: XiaoyaPalette.ink
                )
                metricTile(
                    title: "走神次数",
                    value: "\(record.totals.distractionCount) 次",
                    sub: record.totals.distractionCount == 0 ? "全程稳稳" : "已及时拉回",
                    tint: record.totals.distractionCount == 0 ? FocusClockState.focus.textColor : FocusClockState.distracted.textColor
                )
            }

            // Encouraging Praise + Optional Linked Homework Quick-Complete Action
            if let hwId = record.homeworkTaskId,
               let markComplete = focusService.onMarkHomeworkCompleted,
               homeworkController.isTaskPending(id: hwId) || completedInOverlayRecordId == record.id {
                let isDone = !homeworkController.isTaskPending(id: hwId)
                HStack(alignment: .center, spacing: 10) {
                    Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 6)

                    Button {
                        guard !isDone else { return }
                        completedInOverlayRecordId = record.id
                        markComplete(hwId)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "checkmark.circle")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(isDone ? "已打钩" : "标记这项作业已完成")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isDone ? FocusClockState.focus.textColor : XiaoyaPalette.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            isDone
                                ? FocusClockState.focus.pillBackground.opacity(0.95)
                                : Color.white.opacity(0.74),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isDone ? FocusClockState.focus.pillBorder : XiaoyaPalette.hairline,
                                lineWidth: 0.9
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .disabled(isDone)
                    .help(isDone ? "已将这项作业标记为已完成" : "将这项关联作业标记为已完成")
                }
            } else {
                Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func legendDot(state: FocusClockState) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(state.rainbowColor)
                .frame(width: 6, height: 6)
            Text(state.label)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
    }

    private func metricTile(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Text(value)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(sub)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Rest Duration & Hands-Free Voice Section

    private var restAndVoiceSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 10) {
                Text("要不要休息几分钟再回来继续学习？")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 6)
                FocusHandsFreeVoicePill(
                    dabingVoice: dabingVoice,
                    accent: accent,
                    context: .postFocusRestPrompt
                )
            }

            Text(voiceHelperCaption)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                ForEach(FocusRestAlarmRules.presetMinutes, id: \.self) { mins in
                    let isSelected = !isEditingCustom && selectedMinutes == mins
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                            isEditingCustom = false
                            isCustomFocused = false
                            selectedMinutes = mins
                        }
                    } label: {
                        Text("\(mins) 分钟")
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background(
                                isSelected ? accent.opacity(0.11) : Color.white.opacity(0.72),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? accent.opacity(0.45) : XiaoyaPalette.hairline,
                                        lineWidth: isSelected ? 1.2 : 0.85
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }

                Button {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                        isEditingCustom.toggle()
                        if isEditingCustom {
                            customInput = String(selectedMinutes)
                            DispatchQueue.main.async {
                                isCustomFocused = true
                            }
                        } else {
                            isCustomFocused = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .semibold))
                        Text("自定义")
                            .font(.system(size: 15, weight: isEditingCustom ? .bold : .medium, design: .rounded))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(isEditingCustom ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8.5)
                    .background(
                        isEditingCustom ? accent.opacity(0.11) : Color.white.opacity(0.56),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isEditingCustom ? accent.opacity(0.45) : XiaoyaPalette.hairline,
                                lineWidth: isEditingCustom ? 1.2 : 0.85
                            )
                    )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }

            if isEditingCustom {
                customMinutesRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var customMinutesRow: some View {
        HStack(spacing: 8) {
            Text("自定义休息时长")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            TextField("5", text: $customInput)
                .textFieldStyle(.plain)
                .focused($isCustomFocused)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .foregroundStyle(isCustomInvalid ? FocusClockPalette.inputInvalid : XiaoyaPalette.ink)
                .frame(width: 60)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isCustomInvalid ? FocusClockPalette.inputInvalid : accent.opacity(0.38),
                            lineWidth: 1.1
                        )
                )
                .onChange(of: customInput) { _, newValue in
                    let digitsOnly = String(newValue.filter(\.isNumber).prefix(2))
                    if digitsOnly != newValue {
                        customInput = digitsOnly
                        return
                    }
                    if let parsed = FocusRestAlarmRules.parseCustomMinutes(digitsOnly) {
                        selectedMinutes = parsed
                    }
                }
                .onSubmit {
                    startSelectedRest()
                }

            Text("分钟（1–60）")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(isCustomInvalid ? FocusClockPalette.inputInvalid : XiaoyaPalette.secondaryInk)

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    // MARK: - Bottom Actions (1 Primary CTA + Balanced Secondary Row)

    private var bottomActionButtons: some View {
        VStack(spacing: 10) {
            Button {
                startSelectedRest()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("开始休息 · \(effectiveMinutes) 分钟")
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .disabled(isCustomInvalid)

            HStack(spacing: 9) {
                Button {
                    let nextHwId = focusService.pendingLastHomeworkTaskId
                    focusService.dismissRestPrompt()
                    focusService.start(homeworkTaskId: nextHwId)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("再来一轮")
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                if let onOpenLittleForest {
                    Button {
                        focusService.dismissRestPrompt()
                        onOpenLittleForest()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "tree.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("去小森林")
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                }

                Button {
                    focusService.dismissRestPrompt()
                } label: {
                    Text("回到桌面")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
            }
        }
        .padding(.top, 2)
    }

    private func startSelectedRest() {
        guard !isCustomInvalid else { return }
        focusService.startRest(minutes: effectiveMinutes, persistPreference: true)
    }

    private func goalSubtitle(for record: FocusSessionRecord) -> String? {
        let cleanGoal = record.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomGoal = !cleanGoal.isEmpty && cleanGoal != "专注学习"
        if hasCustomGoal && record.timerMode == .countUp {
            return "· \(cleanGoal)（正计时）"
        }
        if hasCustomGoal {
            return "· \(cleanGoal)"
        }
        if record.timerMode == .countUp {
            return "· 正计时"
        }
        return nil
    }
}

// MARK: - Rest Complete Wake-Up Alarm Overlay (Centered High-Priority Modal + Hands-Free Voice)

/// 休息闹钟时间到后自动置顶弹出的唤回浮层：
/// 配合三音风铃 + 大饼语音唤回 + 10 秒免按语音收音，提供「开始下一轮专注」「再歇 3 分钟」「先不学了」。
@MainActor
struct NativeFocusRestAlarmOverlay: View {
    @ObservedObject var focusService: FocusSessionService
    @ObservedObject var dabingVoice: DabingVoiceController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseActive = false

    init(
        focusService: FocusSessionService,
        dabingVoice: DabingVoiceController = XiaoyaOSKernel.shared.dabingVoice,
        accent: Color
    ) {
        self.focusService = focusService
        self.dabingVoice = dabingVoice
        self.accent = accent
    }

    private var nextFocusDescriptor: String {
        if focusService.timerMode == .countUp {
            return "正计时"
        }
        return "\(focusService.focusMinutes) 分钟"
    }

    private var wakeUpVoiceHint: String {
        switch dabingVoice.followUpState {
        case .awaitingSpeechEnd:
            return "大饼叫完你后会自动听你回答 10 秒…"
        case let .listening(_, speechDetected):
            return speechDetected
                ? "听到你说话啦，说完停一下会自动执行…"
                : "可直接说「开始下一轮」「再歇 3 分钟」或「先不学了」"
        case .recognizing:
            return "正在理解你的回答…"
        case let .feedback(msg):
            return msg
        case .idle:
            return "喝口水、坐端正，准备好就回来继续下一轮学习吧。"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(spacing: 18) {
                // Top utility row: quiet ringing status + voice pill + mute button
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(focusService.restAlarmMuted ? XiaoyaPalette.tertiaryInk : accent)
                            .frame(width: 6, height: 6)
                        Text(focusService.restAlarmMuted ? "提醒已静音" : "休息闹钟提醒中")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    Spacer(minLength: 6)

                    FocusHandsFreeVoicePill(
                        dabingVoice: dabingVoice,
                        accent: accent,
                        context: .restAlarmWakeUp
                    )

                    if !focusService.restAlarmMuted {
                        Button {
                            focusService.muteRestAlarm()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.slash.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("静音")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                            }
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 5)
                            .background(XiaoyaPalette.ink.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }

                // Center calm wake-up icon + message
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(accent.opacity(pulseActive ? 0.16 : 0.08))
                            .frame(width: 48, height: 48)
                            .scaleEffect(pulseActive ? 1.14 : 0.96)
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(accent)
                            .rotationEffect(.degrees(pulseActive ? 6 : -6))
                    }
                    .animation(
                        reduceMotion || focusService.restAlarmMuted
                            ? .default
                            : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                        value: pulseActive
                    )

                    Text("休息时间到啦")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.ink)

                    Text(wakeUpVoiceHint)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

                // Action controls: 1 primary CTA + 2 secondary options
                VStack(spacing: 9) {
                    Button {
                        focusService.returnToFocusFromRest()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("开始下一轮专注（\(nextFocusDescriptor)）")
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .keyboardShortcut(.return, modifiers: [])

                    HStack(spacing: 9) {
                        Button {
                            focusService.extendRest(byMinutes: FocusRestAlarmRules.snoozeMinutes)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus.circle")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("再歇 \(FocusRestAlarmRules.snoozeMinutes) 分钟")
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            focusService.cancelRest()
                        } label: {
                            Text("先不学了")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        .keyboardShortcut(.escape, modifiers: [])
                    }
                }
            }
            .padding(24)
            .frame(width: 444)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(red: 0.992, green: 0.988, blue: 0.976).opacity(0.82))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.68), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 32, y: 14)
        }
        .onAppear {
            if !reduceMotion && !focusService.restAlarmMuted {
                pulseActive = true
            }
        }
        .onChange(of: focusService.restAlarmMuted) { _, muted in
            if muted {
                pulseActive = false
            }
        }
    }
}
