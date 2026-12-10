import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Post-Focus Rest Prompt Overlay (Centered Liquid Glass Modal)

/// 每一轮专注结束后主动浮现的居中询问卡片：
/// 精简呈现本轮专注战绩，让孩子一键选定 5 / 10 / 15 / 20 分钟或自定义休息闹钟，
/// 也可直接再来一轮或结束今天的学习。
@MainActor
struct NativeFocusRestPromptOverlay: View {
    @ObservedObject var focusService: FocusSessionService
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedMinutes: Int
    @State private var isEditingCustom: Bool = false
    @State private var customInput: String = ""
    @FocusState private var isCustomFocused: Bool

    init(focusService: FocusSessionService, accent: Color) {
        self.focusService = focusService
        self.accent = accent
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

    var body: some View {
        ZStack {
            // Subtle dimming backdrop (clicking outside dismisses to desktop review)
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    focusService.dismissRestPrompt()
                }

            VStack(alignment: .leading, spacing: 18) {
                // Header: quiet completion badge + close button
                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(accent.opacity(0.12))
                            .frame(width: 28, height: 28)
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(accent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("本轮专注完成")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(XiaoyaPalette.ink)
                        if let record = focusService.lastRecord {
                            Text(summarySubtitle(for: record))
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    Button {
                        focusService.dismissRestPrompt()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .frame(width: 30, height: 30)
                            .background(XiaoyaPalette.ink.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("关闭回到桌面（Esc）")
                }

                // Compact session metric strip
                if let record = focusService.lastRecord {
                    HStack(spacing: 8) {
                        metricBadge(
                            symbol: "clock.fill",
                            label: "有效专注",
                            value: FocusClockEngine.formatDurationChinese(record.totals.focusMs)
                        )
                        metricBadge(
                            symbol: "sparkles",
                            label: "专注度",
                            value: "\(record.totals.focusPercent)%"
                        )
                        if record.energyCells > 0 {
                            metricBadge(
                                symbol: "bolt.fill",
                                label: "小树能量",
                                value: "+\(record.energyCells) 格"
                            )
                        }
                    }
                }

                Divider()
                    .overlay(XiaoyaPalette.hairline)

                // Rest question + duration presets
                VStack(alignment: .leading, spacing: 11) {
                    Text("要不要休息几分钟再回来继续学习？")
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.ink)

                    Text("定好休息闹钟后，时间到了会有轻柔铃声和大饼叫你回来。")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)

                    HStack(spacing: 7) {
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
                                    .font(.system(size: 12.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .foregroundStyle(isSelected ? accent : XiaoyaPalette.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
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
                            HStack(spacing: 3) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("自定义")
                                    .font(.system(size: 12, weight: isEditingCustom ? .bold : .medium, design: .rounded))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isEditingCustom ? accent : XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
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
                        HStack(spacing: 8) {
                            Text("自定义休息时长")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)

                            TextField("5", text: $customInput)
                                .textFieldStyle(.plain)
                                .focused($isCustomFocused)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                                .foregroundStyle(isCustomInvalid ? FocusClockPalette.inputInvalid : XiaoyaPalette.ink)
                                .frame(width: 58)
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
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(isCustomInvalid ? FocusClockPalette.inputInvalid : XiaoyaPalette.secondaryInk)

                            Spacer(minLength: 0)
                        }
                        .padding(.top, 2)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                // Bottom actions: 1 full-width primary CTA + 2 balanced neutral secondary buttons
                VStack(spacing: 9) {
                    Button {
                        startSelectedRest()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 11.5, weight: .semibold))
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
                            focusService.dismissRestPrompt()
                            focusService.start()
                        } label: {
                            Text("直接再来一轮")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            focusService.dismissRestPrompt()
                        } label: {
                            Text("今天就到这儿")
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    }
                }
                .padding(.top, 2)
            }
            .padding(22)
            .frame(width: 452)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(red: 0.992, green: 0.988, blue: 0.976).opacity(0.76))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 28, y: 12)
        }
        .onAppear {
            selectedMinutes = focusService.restMinutes
            if !FocusRestAlarmRules.presetMinutes.contains(selectedMinutes) {
                isEditingCustom = true
                customInput = String(selectedMinutes)
            }
        }
    }

    private func startSelectedRest() {
        guard !isCustomInvalid else { return }
        focusService.startRest(minutes: effectiveMinutes, persistPreference: true)
    }

    private func summarySubtitle(for record: FocusSessionRecord) -> String {
        let modeSuffix = record.timerMode == .countUp ? " · 正计时" : ""
        let cleanGoal = record.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanGoal.isEmpty || cleanGoal == "专注学习" {
            return "已完成一轮专注\(modeSuffix)"
        }
        return "\(cleanGoal)\(modeSuffix)"
    }

    private func metricBadge(symbol: String, label: String, value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(accent.opacity(0.85))
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.ink)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8)
        )
    }
}

// MARK: - Rest Complete Wake-Up Alarm Overlay (Centered High-Priority Liquid Glass Modal)

/// 休息闹钟时间到后自动置顶弹出的唤回浮层：
/// 配合三音风铃 + 大饼语音唤回，提供「开始下一轮专注」「再歇 3 分钟」「先不学了」与一键静音。
@MainActor
struct NativeFocusRestAlarmOverlay: View {
    @ObservedObject var focusService: FocusSessionService
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseActive = false

    private var nextFocusDescriptor: String {
        if focusService.timerMode == .countUp {
            return "正计时"
        }
        return "\(focusService.focusMinutes) 分钟"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(spacing: 18) {
                // Top utility row: quiet ringing status + mute button
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(focusService.restAlarmMuted ? XiaoyaPalette.tertiaryInk : accent)
                            .frame(width: 6, height: 6)
                        Text(focusService.restAlarmMuted ? "提醒已静音" : "休息闹钟提醒中")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    Spacer(minLength: 8)

                    if !focusService.restAlarmMuted {
                        Button {
                            focusService.muteRestAlarm()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "speaker.slash.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("先静音")
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                            }
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(XiaoyaPalette.ink.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }

                // Center calm wake-up icon + message (compact 28pt glyph, no oversized medallion)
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
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.ink)

                    Text("喝口水、坐端正，准备好就回来继续下一轮学习吧。")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 4)

                // Action controls: 1 primary CTA + 2 secondary options
                VStack(spacing: 9) {
                    Button {
                        focusService.returnToFocusFromRest()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("开始下一轮专注（\(nextFocusDescriptor)）")
                                .monospacedDigit()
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
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text("再歇 \(FocusRestAlarmRules.snoozeMinutes) 分钟")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            focusService.cancelRest()
                        } label: {
                            Text("先不学了")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        .keyboardShortcut(.escape, modifiers: [])
                    }
                }
            }
            .padding(24)
            .frame(width: 400)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(red: 0.992, green: 0.988, blue: 0.976).opacity(0.80))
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
