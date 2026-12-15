import AppKit
import Combine
import SwiftUI
import XiaoyaCore

@MainActor
struct NativeGlassTimerWidget: View {
    @ObservedObject var focusService: FocusSessionService
    @ObservedObject var homeworkController: NativeHomeworkController
    @ObservedObject private var companion: FocusCompanion
    @ObservedObject private var dabingVoice: DabingVoiceController
    let accent: Color
    let initialMode: String
    let initialMinutes: Int
    let initialShortBreakMinutes: Int
    let initialLongBreakMinutes: Int
    let initialFocusTag: String
    let externalFocusRequest: NativeTimerFocusRequest?
    let width: CGFloat
    let height: CGFloat
    let onPersistPreferences: (String, Int, Int, Int, String) -> Void
    let onOpenLittleForest: (() -> Void)?
    let onMarkHomeworkCompleted: ((String) -> Void)?

    @Environment(\.xiaoyaDesktopStageActive) private var isDesktopStageActive
    @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
    @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass

    @State private var customMinutesInput: String
    @State private var customTagDraft: String = ""
    @State private var selectedSegmentId: UUID? = nil
    @State private var hoveredSegmentId: UUID? = nil
    @State private var selectedRestMinutes: Int = FocusRestAlarmRules.defaultMinutes
    @State private var isEditingCustomRest: Bool = false
    @State private var customRestInput: String = ""
    @State private var showGoalPopover = false
    @State private var showCompanionPopover = false
    @State private var isEditingCustomMinutes = false
    @State private var isSetupDigitsHovered = false
    @State private var didSeedInitialPreferences = false
    @FocusState private var isCustomMinutesFocused: Bool
    @FocusState private var isCustomRestFocused: Bool

    private let durationPresets = [10, 15, 20, 30, 45]
    private let goalPresets = ["专注学习", "语文", "数学", "英语", "阅读", "作业", "练琴", "科学"]

    init(
        focusService: FocusSessionService = XiaoyaOSKernel.shared.focus,
        homeworkController: NativeHomeworkController,
        dabingVoice: DabingVoiceController = XiaoyaOSKernel.shared.dabingVoice,
        accent: Color,
        initialMode: String,
        initialMinutes: Int,
        initialShortBreakMinutes: Int = 5,
        initialLongBreakMinutes: Int = 15,
        initialFocusTag: String = "专注学习",
        externalFocusRequest: NativeTimerFocusRequest? = nil,
        width: CGFloat,
        height: CGFloat,
        onPersistPreferences: @escaping (String, Int, Int, Int, String) -> Void,
        onOpenLittleForest: (() -> Void)? = nil,
        onMarkHomeworkCompleted: ((String) -> Void)? = nil
    ) {
        self.focusService = focusService
        self.homeworkController = homeworkController
        self.companion = focusService.companion
        self.dabingVoice = dabingVoice
        self.accent = accent
        self.initialMode = initialMode
        let clamped = max(1, min(120, initialMinutes))
        self.initialMinutes = clamped
        self.initialShortBreakMinutes = max(1, min(30, initialShortBreakMinutes))
        self.initialLongBreakMinutes = max(5, min(45, initialLongBreakMinutes))
        self.initialFocusTag = initialFocusTag
        self.externalFocusRequest = externalFocusRequest
        self.width = width
        self.height = height
        self.onPersistPreferences = onPersistPreferences
        self.onOpenLittleForest = onOpenLittleForest
        self.onMarkHomeworkCompleted = onMarkHomeworkCompleted
        let resolvedInitialMode = FocusTimerMode(persistedMode: initialMode)
        let seedMinutes = resolvedInitialMode == .alarm
            ? focusService.restMinutes
            : (focusService.screen == .setup ? clamped : focusService.focusMinutes)
        _customMinutesInput = State(initialValue: String(seedMinutes))
        _selectedRestMinutes = State(initialValue: focusService.restMinutes)
    }

    private var timerMode: FocusTimerMode { focusService.timerMode }
    private var focusMinutes: Int { focusService.focusMinutes }
    private var restMinutes: Int { focusService.restMinutes }
    private var focusTag: String { focusService.focusTag }
    private var currentState: FocusClockState { focusService.currentState }
    private var lastRecord: FocusSessionRecord? { focusService.lastRecord }
    private var todayStats: (rounds: Int, energy: Int) { (focusService.todayRounds, focusService.todayEnergy) }
    private var targetMs: Double { focusService.targetMs }

    private var activeSetupMinMinutes: Int {
        timerMode == .alarm ? FocusRestAlarmRules.minMinutes : 1
    }

    private var activeSetupMaxMinutes: Int {
        timerMode == .alarm ? FocusRestAlarmRules.maxMinutes : 120
    }

    private var activeSetupMinutes: Int {
        timerMode == .alarm ? restMinutes : focusMinutes
    }

    private var isCustomMinutesInvalid: Bool {
        guard timerMode == .countdown || timerMode == .alarm else { return false }
        let trimmed = customMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = Int(trimmed) else { return true }
        return parsed < activeSetupMinMinutes || parsed > activeSetupMaxMinutes
    }

    var body: some View {
        XiaoyaWidgetCardShell(surface: .glass) {
            Group {
                switch focusService.screen {
                case .setup:
                    setupScreen
                case .active:
                    activeScreen
                case .review:
                    reviewScreen
                case .resting:
                    restingScreen
                case .restComplete:
                    restCompleteScreen
                }
            }
        }
        .frame(width: width, height: height)
        .background(
            GeometryReader { geo in
                let frame = geo.frame(in: .named("desktopRoot"))
                Color.clear
                    .onAppear {
                        XiaoyaOSKernel.shared.environment.publishFocusCardFrame(frame)
                    }
                    .onChange(of: frame) { _, newFrame in
                        XiaoyaOSKernel.shared.environment.publishFocusCardFrame(newFrame)
                    }
            }
        )
        .onDisappear {
            XiaoyaOSKernel.shared.environment.clearFocusCardFrame()
        }
        .onAppear {
            if !didSeedInitialPreferences {
                didSeedInitialPreferences = true
                if focusService.screen == .setup {
                    focusService.timerMode = FocusTimerMode(persistedMode: initialMode)
                    focusService.focusMinutes = initialMinutes
                    focusService.focusTag = initialFocusTag.isEmpty ? "专注学习" : initialFocusTag
                }
                customMinutesInput = String(focusService.timerMode == .alarm ? focusService.restMinutes : focusService.focusMinutes)
            }
        }
        .onChange(of: focusService.focusMinutes) { _, newMins in
            guard focusService.timerMode != .alarm else { return }
            let nextText = String(newMins)
            if customMinutesInput != nextText {
                customMinutesInput = nextText
            }
        }
        .onChange(of: focusService.restMinutes) { _, newMins in
            guard focusService.timerMode == .alarm else { return }
            let nextText = String(newMins)
            if customMinutesInput != nextText {
                customMinutesInput = nextText
            }
        }
        .onChange(of: focusService.timerMode) { _, newMode in
            if isEditingCustomMinutes {
                isEditingCustomMinutes = false
                isCustomMinutesFocused = false
            }
            let synced = newMode == .alarm ? focusService.restMinutes : focusService.focusMinutes
            let nextText = String(synced)
            if customMinutesInput != nextText {
                customMinutesInput = nextText
            }
        }
        .onChange(of: focusService.screen) { _, nextScreen in
            if nextScreen == .review {
                selectedSegmentId = nil
                selectedRestMinutes = focusService.restMinutes
                if FocusRestAlarmRules.presetMinutes.contains(selectedRestMinutes) {
                    isEditingCustomRest = false
                    customRestInput = ""
                } else {
                    isEditingCustomRest = true
                    customRestInput = String(selectedRestMinutes)
                }
            }
        }
        .onChange(of: externalFocusRequest) { _, req in
            guard let req else { return }
            let trimmed = req.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanTitle = trimmed.isEmpty ? "专注学习" : String(trimmed.prefix(16))
            focusService.focusTag = cleanTitle
            if let mins = req.minutes, mins >= 1, mins <= 120 {
                focusService.timerMode = .countdown
                focusService.focusMinutes = mins
                customMinutesInput = String(mins)
            }
            persistPrefs()
            startSession()
        }
    }

    // MARK: - 1. Setup Screen (全新极简通透 Liquid Glass 设计：倒计时 / 正计时 + 纤细大数字 + 一键暗场起手)

    private func goalSymbol(for tag: String) -> String {
        switch tag {
        case "专注学习": return "sparkles"
        case "语文": return "book.closed.fill"
        case "数学": return "function"
        case "英语": return "textformat.abc"
        case "阅读": return "book.fill"
        case "作业": return "pencil.and.list.clipboard"
        case "练琴": return "music.note"
        case "科学": return "atom"
        default: return "tag.fill"
        }
    }

    private var hasExplicitCustomGoal: Bool {
        let trimmed = focusTag.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed != "专注学习"
    }

    private var setupScreen: some View {
        let isWide = width >= 390 && height >= 205
        let isCompact = !isWide && (height < 190 || width < 230)

        return unifiedSetupLayout(compact: isCompact, wide: isWide)
            .onChange(of: isCustomMinutesFocused) { _, focused in
                if !focused && isEditingCustomMinutes {
                    commitInlineCustomMinutes()
                }
            }
    }

    private func unifiedSetupLayout(compact: Bool, wide: Bool) -> some View {
        VStack(spacing: compact ? 6 : 10) {
            // Top Whisper Row: clean mode toggle + optional implicit goal badge or today rounds
            HStack(spacing: 8) {
                if hasExplicitCustomGoal && timerMode != .alarm {
                    implicitGoalBadge(compact: compact)
                } else if todayStats.rounds > 0 && (wide || width >= 310) {
                    todayWhisperBadge
                }
                Spacer(minLength: 4)
                modeSegmentedPill(compact: compact)
            }
            .animation(.snappy(duration: 0.2), value: timerMode)
            .animation(.snappy(duration: 0.18), value: focusTag)

            Spacer(minLength: 0)

            // Center Hero Stage (breathes directly on Liquid Glass)
            heroSetupStage(compact: compact, wide: wide)
                .animation(.snappy(duration: 0.2), value: timerMode)

            Spacer(minLength: 0)

            // Bottom Action Row
            setupBottomBar(compact: compact, wide: wide)
                .animation(.snappy(duration: 0.2), value: timerMode)
        }
        .padding(.horizontal, compact ? 12 : (wide ? 22 : 16))
        .padding(.vertical, compact ? 11 : 14)
    }

    private func implicitGoalBadge(compact: Bool) -> some View {
        HStack(spacing: 4.5) {
            Image(systemName: goalSymbol(for: focusTag))
                .font(.system(size: compact ? 13 : 13.5, weight: .semibold))
                .foregroundStyle(FocusClockState.focus.textColor.opacity(0.88))
            Text(focusTag)
                .font(.system(size: compact ? 13.5 : 14, weight: .semibold))
                .foregroundStyle(widgetPrimaryInk)
                .lineLimit(1)
            Button {
                focusService.focusTag = "专注学习"
                persistPrefs()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(widgetSecondaryInk.opacity(0.85))
            }
            .buttonStyle(FocusTactileButtonStyle())
            .help("清除当前事项标签")
        }
        .padding(.horizontal, compact ? 8 : 9.5)
        .padding(.vertical, compact ? 4 : 5)
        .background(isDarkGlass ? Color.white.opacity(0.14) : Color.white.opacity(0.36), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(isDarkGlass ? 0.24 : 0.45), lineWidth: 0.8))
    }

    private func modeSegmentedPill(compact: Bool) -> some View {
        let tight = compact || width < 310
        return HStack(spacing: tight ? 1.5 : 2) {
            ForEach(FocusTimerMode.allCases, id: \.self) { mode in
                let selected = (timerMode == mode)
                Button {
                    switchTimerMode(to: mode)
                } label: {
                    Text(mode.label)
                        .font(.system(size: tight ? 13 : 14, weight: selected ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(selected ? (isDarkGlass ? XiaoyaPalette.ink : widgetPrimaryInk) : widgetSecondaryInk.opacity(0.86))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, tight ? 8.5 : 11)
                        .padding(.vertical, compact ? 4.5 : 6)
                        .background(
                            selected ? Color.white.opacity(0.88) : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: .black.opacity(selected ? 0.06 : 0), radius: 2.5, y: 1)
                }
                .buttonStyle(FocusTactileButtonStyle(hoverScale: 1.02))
            }
        }
        .padding(3)
        .background(widgetPrimaryInk.opacity(isDarkGlass ? 0.14 : 0.07), in: Capsule())
    }

    private func switchTimerMode(to mode: FocusTimerMode) {
        guard mode != focusService.timerMode else { return }
        if isEditingCustomMinutes {
            commitInlineCustomMinutes()
        }
        focusService.timerMode = mode
        customMinutesInput = String(mode == .alarm ? focusService.restMinutes : focusService.focusMinutes)
        persistPrefs()
    }

    private var todayWhisperBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(FocusClockState.focus.arcColor.opacity(0.92))
                .frame(width: 7, height: 7)
            Text("今日 \(todayStats.rounds) 轮")
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(widgetSecondaryInk)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(widgetPrimaryInk.opacity(isDarkGlass ? 0.12 : 0.05), in: Capsule())
    }

    private func heroSetupStage(compact: Bool, wide: Bool) -> some View {
        let isAlarmMode = (timerMode == .alarm)
        let presets = isAlarmMode
            ? FocusRestAlarmRules.presetMinutes
            : (compact ? [10, 20, 30, 45] : durationPresets)
        let displayedMinutes = activeSetupMinutes
        let digitSize: CGFloat = {
            if compact { return 42 }
            if wide { return min(68, max(52, height * 0.27)) }
            return min(62, max(46, min(width * 0.19, height * 0.26)))
        }()

        return VStack(spacing: compact ? 8 : 14) {
            if timerMode == .countdown || timerMode == .alarm {
                HStack(spacing: compact ? 10 : 16) {
                    durationStepButton(
                        systemName: "minus",
                        disabled: displayedMinutes <= activeSetupMinMinutes,
                        compact: compact
                    ) {
                        adjustActiveSetupMinutes(by: -5)
                    }
                    .help("减少 5 分钟")

                    if isEditingCustomMinutes {
                        inlineCustomMinutesEditor(compact: compact)
                    } else {
                        Button {
                            customMinutesInput = String(displayedMinutes)
                            withAnimation(.snappy(duration: 0.18)) {
                                isEditingCustomMinutes = true
                            }
                            DispatchQueue.main.async {
                                isCustomMinutesFocused = true
                            }
                        } label: {
                            Text(String(format: "%02d:00", displayedMinutes))
                                .font(.system(size: digitSize, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .tracking(-digitSize * 0.02)
                                .foregroundStyle(widgetPrimaryInk)
                                .contentTransition(.numericText())
                                .animation(.snappy(duration: 0.22), value: displayedMinutes)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 2)
                                .frame(minWidth: compact ? 96 : 132)
                                .background(
                                    Color.white.opacity(isSetupDigitsHovered ? (isDarkGlass ? 0.16 : 0.42) : 0.0),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(
                                            widgetPrimaryInk.opacity(isSetupDigitsHovered ? 0.16 : 0.0),
                                            lineWidth: 0.85
                                        )
                                )
                                .animation(.easeOut(duration: 0.16), value: isSetupDigitsHovered)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover { isSetupDigitsHovered = $0 }
                        .help(isAlarmMode ? "点击自定义分钟数 (1–60)" : "点击自定义分钟数 (1–120)")
                    }

                    durationStepButton(
                        systemName: "plus",
                        disabled: displayedMinutes >= activeSetupMaxMinutes,
                        compact: compact
                    ) {
                        adjustActiveSetupMinutes(by: 5)
                    }
                    .help("增加 5 分钟")
                }

                if isEditingCustomMinutes && isCustomMinutesInvalid {
                    Text(isAlarmMode ? "请输入 1–60 之间的分钟数" : "请输入 1–120 之间的分钟数")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(FocusClockPalette.inputInvalid)
                } else if height >= 165 {
                    // Crisp, effortless 60cm-readable duration preset pills
                    HStack(spacing: compact ? 5 : 8) {
                        ForEach(presets, id: \.self) { mins in
                            let selected = (displayedMinutes == mins && !isCustomMinutesInvalid)
                            Button {
                                if isAlarmMode {
                                    selectAlarmDuration(mins)
                                } else {
                                    selectDuration(mins)
                                }
                            } label: {
                                Text("\(mins)分")
                                    .font(.system(size: compact ? 14 : 15.5, weight: selected ? .bold : .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .frame(minWidth: compact ? 42 : 50)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, compact ? 5.5 : 7)
                            }
                            .buttonStyle(FocusSelectableCapsuleStyle(selected: selected, accent: accent))
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } else {
                // Count-Up (正计时) Serene Hero
                VStack(spacing: compact ? 6 : 10) {
                    Text("00:00")
                        .font(.system(size: digitSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .tracking(-digitSize * 0.02)
                        .foregroundStyle(widgetPrimaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text("不限时长 · 随时结束并复盘")
                        .font(.system(size: compact ? 13.5 : 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(widgetSecondaryInk)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func inlineCustomMinutesEditor(compact: Bool) -> some View {
        let isAlarmMode = (timerMode == .alarm)
        return HStack(spacing: 5) {
            TextField(isAlarmMode ? "5" : "25", text: $customMinutesInput)
                .textFieldStyle(.plain)
                .focused($isCustomMinutesFocused)
                .font(.system(size: compact ? 20 : 26, weight: .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ink)
                .multilineTextAlignment(.center)
                .frame(width: compact ? 52 : 66)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ink.opacity(0.28),
                            lineWidth: 1.2
                        )
                )
                .onChange(of: customMinutesInput) { _, newValue in
                    let maxDigits = isAlarmMode ? 2 : 3
                    let filtered = String(newValue.filter(\.isNumber).prefix(maxDigits))
                    if filtered != newValue {
                        customMinutesInput = filtered
                        return
                    }
                    if let parsed = Int(filtered), parsed >= activeSetupMinMinutes, parsed <= activeSetupMaxMinutes {
                        if isAlarmMode {
                            focusService.restMinutes = parsed
                        } else {
                            focusService.focusMinutes = parsed
                        }
                        persistPrefs()
                    }
                }
                .onSubmit {
                    commitInlineCustomMinutes()
                }

            Text("分")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)

            Button {
                commitInlineCustomMinutes()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(
                        isCustomMinutesInvalid ? FocusClockPalette.muted.opacity(0.45) : FocusClockPalette.ink.opacity(0.86),
                        in: Circle()
                    )
            }
            .buttonStyle(FocusTactileButtonStyle())
            .disabled(isCustomMinutesInvalid)
        }
        .frame(minWidth: compact ? 104 : 132)
    }

    private func durationStepButton(
        systemName: String,
        disabled: Bool,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let size: CGFloat = compact ? 32 : 38
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: compact ? 13.5 : 15, weight: .bold))
                .foregroundStyle(disabled ? FocusClockPalette.muted.opacity(0.35) : FocusClockPalette.ink.opacity(0.86))
                .frame(width: size, height: size)
        }
        .buttonStyle(FocusLiquidGlassCircleButtonStyle(accent: accent))
        .disabled(disabled)
    }

    private func setupBottomBar(compact: Bool, wide: Bool) -> some View {
        HStack(spacing: 8) {
            startFocusCTAButton(compact: compact, wide: wide)
                .frame(maxWidth: wide ? 340 : .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private func startFocusCTAButton(compact: Bool, wide: Bool) -> some View {
        let iconName: String = (timerMode == .alarm) ? "bell.fill" : "moon.stars.fill"
        let title: String = {
            switch timerMode {
            case .alarm:
                return "启动闹钟"
            case .countUp:
                return compact ? "开始正计时" : "沉浸正计时"
            case .countdown:
                return compact ? "开始专注" : "进入沉浸专注"
            }
        }()

        return Button {
            if isEditingCustomMinutes {
                commitInlineCustomMinutes()
            }
            if timerMode == .alarm {
                guard !isCustomMinutesInvalid else { return }
                focusService.startRest(minutes: focusService.restMinutes, persistPreference: true)
            } else {
                startSession()
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: iconName)
                    .font(.system(size: compact ? 14 : 15.5, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 15 : 16.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
            }
        .foregroundStyle(XiaoyaAccentContrast(accent).onFill)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 9.5 : 11.5)
        }
        .buttonStyle(FocusLiquidGlassPrimaryCTAStyle(tint: accent, compact: compact, customPadding: true))
        .disabled(isEditingCustomMinutes && isCustomMinutesInvalid)
        .opacity((isEditingCustomMinutes && isCustomMinutesInvalid) ? 0.48 : 1)
    }

    private func selectDuration(_ mins: Int) {
        let clamped = max(1, min(120, mins))
        focusService.focusMinutes = clamped
        customMinutesInput = String(clamped)
        isEditingCustomMinutes = false
        isCustomMinutesFocused = false
        persistPrefs()
    }

    private func selectAlarmDuration(_ mins: Int) {
        let clamped = FocusRestAlarmRules.clampedMinutes(mins)
        focusService.restMinutes = clamped
        customMinutesInput = String(clamped)
        isEditingCustomMinutes = false
        isCustomMinutesFocused = false
        persistPrefs()
    }

    private func adjustActiveSetupMinutes(by delta: Int) {
        if isEditingCustomMinutes {
            commitInlineCustomMinutes()
        }
        let current = activeSetupMinutes
        let next: Int
        if delta > 0 {
            let remainder = current % 5
            next = remainder == 0 ? current + 5 : current + (5 - remainder)
        } else {
            let remainder = current % 5
            next = remainder == 0 ? current - 5 : current - remainder
        }
        if timerMode == .alarm {
            selectAlarmDuration(FocusRestAlarmRules.clampedMinutes(next))
        } else {
            selectDuration(max(1, min(120, next)))
        }
    }

    private func commitInlineCustomMinutes() {
        let trimmed = customMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Int(trimmed), parsed >= activeSetupMinMinutes, parsed <= activeSetupMaxMinutes {
            if timerMode == .alarm {
                focusService.restMinutes = parsed
            } else {
                focusService.focusMinutes = parsed
            }
            customMinutesInput = String(parsed)
            persistPrefs()
        } else {
            customMinutesInput = String(activeSetupMinutes)
        }
        withAnimation(.snappy(duration: 0.18)) {
            isEditingCustomMinutes = false
            isCustomMinutesFocused = false
        }
    }

    // MARK: - 2. Active Focus Screen (收起回桌面时的精简走时卡片 + 一键回到全屏暗场沉浸)

    private var activeScreen: some View {
        let isCompact = height < 200 || width < 245

        return TimelineView(.animation(minimumInterval: focusService.isImmersivePresented ? 1.0 : 0.25, paused: !isDesktopStageActive)) { _ in
            let elapsedMs = currentElapsedMs()
            let isCountUp = (timerMode == .countUp)
            let isOvertime = !isCountUp && elapsedMs >= targetMs
            let liveSegments = buildLiveSegments(elapsedMs: elapsedMs)
            let clockText: String = {
                if isCountUp {
                    return FocusClockEngine.formatCountUp(elapsedMs: elapsedMs)
                }
                return isOvertime
                    ? FocusClockEngine.formatOvertime(overtimeMs: elapsedMs - targetMs)
                    : FocusClockEngine.formatCountdown(remainingMs: targetMs - elapsedMs)
            }()
            let digitFontSize: CGFloat = isCompact
                ? 30
                : max(36, min(width * 0.16, height * 0.22, 56))
            let accentTint = isOvertime && currentState == .focus
                ? FocusClockPalette.overtimeArc
                : currentState.arcColor

            VStack(spacing: isCompact ? 7 : 10) {
                HStack(spacing: 6) {
                    Button {
                        customTagDraft = ""
                        showGoalPopover.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(accentTint)
                                .frame(width: 6, height: 6)
                            Text(focusTag)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.42), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 0.8))
                    }
                    .buttonStyle(FocusTactileButtonStyle())
                    .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
                        goalPickerPopover
                    }

                    Spacer(minLength: 4)

                    companionButton(showTitle: false)

                    Button {
                        focusService.presentImmersive()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(width >= 265 ? "回到沉浸" : "沉浸")
                                .font(.system(size: 13.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(XiaoyaAccentContrast(accent).onFill)
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 4.5)
                        .background(accent.opacity(0.92), in: Capsule())
                    }
                    .buttonStyle(FocusTactileButtonStyle())
                    .help("展开全屏暗场沉浸走时")
                }

                Spacer(minLength: 0)

                VStack(spacing: isCompact ? 5 : 8) {
                    Text(clockText)
                        .font(.system(size: digitFontSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isOvertime && currentState == .focus ? FocusClockPalette.overtimeText : widgetPrimaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            toggleFocusDistractedQuickly()
                        }
                        .xiaoyaPointerHover()
                        .help("轻点时间快速切换 专注中 / 走神了")

                    HStack(spacing: 5.5) {
                        Circle()
                            .fill(accentTint)
                            .frame(width: 5.5, height: 5.5)
                        Text(isOvertime && currentState == .focus ? "已达目标 · 继续走时" : currentState.label)
                            .font(.system(size: isCompact ? 13.5 : 14, weight: .medium))
                            .foregroundStyle(isOvertime && currentState == .focus ? FocusClockPalette.overtimeNoteText : currentState.textColor)
                    }

                    if height >= 165 {
                        minimalActiveProgressBar(
                            segments: liveSegments,
                            elapsedMs: elapsedMs,
                            isCountUp: isCountUp
                        )
                        .frame(maxWidth: min(240, max(120, width - 56)))
                        .padding(.top, isCompact ? 2 : 4)
                    }
                }
                .frame(maxWidth: .infinity)

                Spacer(minLength: 0)

                activeControlDock(isOvertime: isOvertime, compact: isCompact)
            }
            .padding(.horizontal, isCompact ? 12 : 16)
            .padding(.vertical, isCompact ? 11 : 14)
        }
    }

    private func companionButton(showTitle: Bool) -> some View {
        Button {
            showCompanionPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: companion.isEnabled ? "camera.fill" : "camera")
                if showTitle { Text("伴学观察") }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(companion.isEnabled ? FocusClockState.focus.textColor : FocusClockPalette.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                companion.isEnabled ? FocusClockState.focus.pillBackground : Color.white.opacity(0.36),
                in: Capsule()
            )
        }
        .buttonStyle(FocusTactileButtonStyle())
        .accessibilityLabel(companion.isEnabled ? "伴学观察已开启" : "伴学观察")
        .help(companion.status.isEmpty ? "伴学观察" : companion.status)
        .popover(isPresented: $showCompanionPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("伴学观察").font(.headline)
                Text("开启后，相机会间隔取样，由小芽后台的本地视觉模型在内存中分析画面。计时状态由你手动切换。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !companion.status.isEmpty {
                    Text(companion.status).font(.callout)
                }
                Button(companion.isEnabled ? "停止观察" : "开启观察") {
                    if companion.isEnabled {
                        companion.stop()
                    } else if focusService.screen == .active {
                        companion.start()
                    }
                }
            }
            .padding(14)
            .frame(width: 244)
        }
    }

    private func minimalActiveProgressBar(
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isCountUp: Bool
    ) -> some View {
        let denom = isCountUp ? max(1.0, elapsedMs) : max(targetMs, max(1.0, elapsedMs))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FocusClockPalette.ink.opacity(0.08))

                HStack(spacing: 0) {
                    ForEach(segments) { seg in
                        let frac = max(0, seg.durationMs / denom)
                        let segW = geo.size.width * frac
                        if segW > 0.4 {
                            let color = (!isCountUp && seg.state == .focus && seg.startMs >= targetMs)
                                ? FocusClockPalette.overtimeArc
                                : seg.state.arcColor.opacity(0.82)
                            Rectangle()
                                .fill(color)
                                .frame(width: segW)
                        }
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 3.0)
    }

    private func activeControlDock(isOvertime: Bool, compact: Bool) -> some View {
        let showShortStateLabels = width < 320

        return HStack(spacing: compact ? 5 : 6) {
            HStack(spacing: 4) {
                ForEach(FocusClockState.allCases, id: \.self) { st in
                    let active = (currentState == st)
                    Button {
                        switchFocusState(to: st)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(st.arcColor)
                                .frame(width: 5.5, height: 5.5)
                            Text(showShortStateLabels ? st.shortLabel : st.label)
                                .font(.system(size: compact ? 13.5 : 14, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? st.textColor : FocusClockPalette.inkSoft.opacity(0.78))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, compact ? 6.5 : 8.5)
                        .padding(.vertical, compact ? 5 : 6)
                        .background(
                            active ? st.pillBackground.opacity(0.92) : Color.white.opacity(0.32),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                active ? st.pillBorder : Color.white.opacity(0.38),
                                lineWidth: active ? 1.1 : 0.75
                            )
                        )
                    }
                    .buttonStyle(FocusTactileButtonStyle())
                }
            }

            Spacer(minLength: 2)

            Button {
                finishSessionAndReview()
            } label: {
                Text(isOvertime ? "结束保存" : (width < 275 ? "结束" : "结束本轮"))
                    .font(.system(size: compact ? 13.5 : 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.horizontal, compact ? 9 : 11)
                    .padding(.vertical, compact ? 5 : 6)
                    .background(
                        isOvertime
                            ? FocusClockPalette.overtimeText
                            : accent.opacity(0.92),
                        in: Capsule()
                    )
            }
            .buttonStyle(FocusTactileButtonStyle())
            .help("结束本轮并查看专注复盘")

            Button {
                abortAndResetToSetup()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.muted)
                    .frame(width: compact ? 25 : 27, height: compact ? 25 : 27)
                    .background(Color.white.opacity(0.36), in: Circle())
            }
            .buttonStyle(FocusTactileButtonStyle(hoverScale: 1.06))
            .help("放弃本轮并返回设置")
        }
    }

    // MARK: - 3. In-Place Unified Completion, Review, Rest & Voice Screen

    private var parsedCustomRestMinutes: Int? {
        FocusRestAlarmRules.parseCustomMinutes(customRestInput)
    }

    private var effectiveRestMinutes: Int {
        if isEditingCustomRest {
            return parsedCustomRestMinutes ?? selectedRestMinutes
        }
        return selectedRestMinutes
    }

    private var isCustomRestInvalid: Bool {
        isEditingCustomRest && parsedCustomRestMinutes == nil
    }

    private var reviewVoiceCaption: String {
        switch dabingVoice.followUpState {
        case .awaitingSpeechEnd:
            return "大饼说完会自动听你回答 10 秒，也可以直接点击下方按钮"
        case let .listening(_, speechDetected):
            return speechDetected
                ? "听到你说话啦，说完停一下会自动执行…"
                : "可直接说「休息 5 分钟」「再来一轮」或「不学了」"
        case .recognizing:
            return "正在理解你的回答…"
        case let .feedback(msg):
            return msg
        case .idle:
            return "定好休息闹钟后，时间到了会有清脆铃声和大饼叫你回来"
        }
    }

    private var resolvedMarkHomeworkCompleted: ((String) -> Void)? {
        onMarkHomeworkCompleted ?? focusService.onMarkHomeworkCompleted
    }

    private var reviewScreen: some View {
        Group {
            if let record = lastRecord {
                let isCompact = height < 350 || width < 420
                VStack(alignment: .leading, spacing: isCompact ? 9 : 11) {
                    // Zone 1: Focus Review Summary (Header + Glass Rainbow Track + 3 Metrics + Praise)
                    VStack(alignment: .leading, spacing: isCompact ? 6.5 : 8) {
                        reviewHeaderRow(record: record, compact: isCompact)
                        reviewRainbowSection(record: record, compact: isCompact)
                        reviewMetricsRow(record: record, compact: isCompact)

                        if let hwId = record.homeworkTaskId, let markComplete = resolvedMarkHomeworkCompleted {
                            let isDone = !homeworkController.isTaskPending(id: hwId)
                            HStack(spacing: 8) {
                                if height >= 330 {
                                    Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                                        .font(.system(size: 13.5, weight: .regular))
                                        .foregroundStyle(FocusClockPalette.inkSoft.opacity(0.86))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button {
                                    guard !isDone else { return }
                                    markComplete(hwId)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isDone ? "checkmark.circle.fill" : "checkmark.circle")
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text(isDone ? "已打钩" : "标记这项作业已完成")
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(isDone ? FocusClockState.focus.textColor : FocusClockPalette.ink)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        isDone
                                            ? FocusClockState.focus.pillBackground.opacity(0.95)
                                            : Color.white.opacity(0.68),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            isDone ? FocusClockState.focus.pillBorder : FocusClockPalette.ink.opacity(0.14),
                                            lineWidth: 0.9
                                        )
                                    )
                                }
                                .buttonStyle(FocusTactileButtonStyle())
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                                .disabled(isDone)
                                .help(isDone ? "已将这项作业标记为已完成" : "将这项关联作业标记为已完成")
                            }
                        } else if height >= 330 {
                            Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(FocusClockPalette.inkSoft.opacity(0.86))
                                .lineLimit(1)
                        }
                    }

                    // Zone 2: Compact Rest Duration & Voice Card
                    reviewRestDecisionPanel(compact: isCompact)

                    // Zone 3: Unified Single-Row Action Bar (去休息 X 分钟 / 继续专注 / 结束了)
                    reviewUnifiedActionRow(compact: isCompact)
                }
                .padding(.horizontal, isCompact ? 14 : 20)
                .padding(.vertical, isCompact ? 12 : 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                setupScreen
            }
        }
    }

    private func reviewHeaderRow(record: FocusSessionRecord, compact: Bool) -> some View {
        let cleanGoal = record.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let goalSuffix: String = {
            let hasCustomGoal = !cleanGoal.isEmpty && cleanGoal != "专注学习"
            if hasCustomGoal && record.timerMode == .countUp { return " · \(cleanGoal)（正计时）" }
            if hasCustomGoal { return " · \(cleanGoal)" }
            if record.timerMode == .countUp { return " · 正计时" }
            return ""
        }()

        return HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("本轮完成")
                    .font(.system(size: compact ? 14.5 : 16.5, weight: .bold, design: .rounded))
                    .foregroundStyle(FocusClockPalette.ink)
                    .fixedSize(horizontal: true, vertical: false)
                if !goalSuffix.isEmpty {
                    Text(goalSuffix)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(FocusClockPalette.muted)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 3.5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("+\(record.energyCells) 格")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(FocusClockState.focus.textColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(FocusClockState.focus.pillBackground.opacity(0.92), in: Capsule())

            Button {
                focusService.dismissRestPrompt()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.muted)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(FocusLiquidGlassCircleButtonStyle(accent: accent))
            .help("关闭复盘并返回专注设置")
        }
    }

    private func reviewRainbowSection(record: FocusSessionRecord, compact: Bool) -> some View {
        let activeSegId = hoveredSegmentId ?? selectedSegmentId
        let inspected = record.segments.first(where: { $0.id == activeSegId })
        let trackHeight: CGFloat = compact ? 14 : 16
        let hasMultipleSegments = record.segments.count > 1

        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { geo in
                let innerWidth = max(1, geo.size.width - 4)
                let total = max(1.0, record.totals.totalMs)
                let segGap: CGFloat = hasMultipleSegments ? 2.0 : 0
                let totalGap = segGap * CGFloat(max(0, record.segments.count - 1))
                let usableWidth = max(1, innerWidth - totalGap)

                ZStack(alignment: .leading) {
                    // Recessed glass track well
                    Capsule()
                        .fill(FocusClockPalette.ink.opacity(0.065))
                        .overlay(
                            Capsule()
                                .strokeBorder(FocusClockPalette.ink.opacity(0.09), lineWidth: 0.75)
                        )
                        .shadow(color: Color.white.opacity(0.65), radius: 0.5, y: 0.75)

                    HStack(spacing: segGap) {
                        ForEach(record.segments) { seg in
                            let frac = max(0, seg.durationMs / total)
                            let segW = max(hasMultipleSegments ? 6 : innerWidth, usableWidth * frac)
                            let isSelected = (seg.id == selectedSegmentId)
                            let isHovered = (seg.id == hoveredSegmentId)
                            let isEmphasized = isSelected || isHovered
                            let segShape = RoundedRectangle(cornerRadius: hasMultipleSegments ? 4.5 : (trackHeight - 4) / 2, style: .continuous)

                            Button {
                                withAnimation(.snappy(duration: 0.16)) {
                                    selectedSegmentId = (selectedSegmentId == seg.id) ? nil : seg.id
                                }
                            } label: {
                                ZStack {
                                    segShape
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    seg.state.rainbowColor.opacity(isEmphasized ? 1.0 : 0.92),
                                                    seg.state.rainbowColor.opacity(isEmphasized ? 0.90 : 0.78),
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )

                                    // Top liquid-glass specular sheen
                                    segShape
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color.white.opacity(isEmphasized ? 0.44 : 0.28),
                                                    Color.white.opacity(0.04),
                                                    Color.black.opacity(0.06),
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )

                                    segShape
                                        .strokeBorder(
                                            isSelected
                                                ? FocusClockPalette.ink.opacity(0.55)
                                                : (isHovered ? Color.white.opacity(0.82) : Color.white.opacity(0.22)),
                                            lineWidth: isEmphasized ? 1.15 : 0.65
                                        )
                                }
                                .frame(width: segW, height: trackHeight - 4)
                                .shadow(
                                    color: seg.state.rainbowColor.opacity(isEmphasized ? 0.35 : 0.14),
                                    radius: isEmphasized ? 4 : 1.5,
                                    y: 1
                                )
                                .animation(.easeOut(duration: 0.14), value: isEmphasized)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(2)
                    .clipShape(Capsule())
                }
                .contentShape(Capsule())
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case let .active(location):
                        let clampedX = max(0, min(innerWidth, location.x - 2))
                        var cursorX: CGFloat = 0
                        var matchedId: UUID?
                        for seg in record.segments {
                            let frac = max(0, seg.durationMs / total)
                            let w = max(hasMultipleSegments ? 6 : innerWidth, usableWidth * frac)
                            if clampedX <= cursorX + w + segGap * 0.5 {
                                matchedId = seg.id
                                break
                            }
                            cursorX += w + segGap
                        }
                        let resolved = matchedId ?? record.segments.last?.id
                        if hoveredSegmentId != resolved {
                            hoveredSegmentId = resolved
                        }
                    case .ended:
                        if hoveredSegmentId != nil {
                            hoveredSegmentId = nil
                        }
                    }
                }
                .xiaoyaPointerHover()
            }
            .frame(height: trackHeight)

            // Fixed-height 22pt caption slot prevents vertical layout shift / hover flicker
            ZStack(alignment: .leading) {
                if let seg = inspected {
                    let minuteIndex = max(1, Int(floor(seg.startMs / 60_000.0)) + 1)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(seg.state.rainbowColor)
                            .frame(width: 6, height: 6)
                        Text("第 \(minuteIndex) 分钟左右 · \(seg.state.label) · 持续 \(FocusClockEngine.formatDurationChinese(seg.durationMs))")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(seg.state.textColor)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3)
                    .background(seg.state.pillBackground.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(seg.state.rainbowColor.opacity(0.24), lineWidth: 0.7))
                    .transition(.opacity)
                } else {
                    HStack(spacing: 10) {
                        rainbowLegendDot(state: .focus)
                        rainbowLegendDot(state: .distracted)
                        rainbowLegendDot(state: .interrupted)
                        Spacer(minLength: 0)
                        Text("悬停或点击色块看详情")
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(FocusClockPalette.muted.opacity(0.82))
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: 22, alignment: .leading)
            .animation(.easeOut(duration: 0.14), value: activeSegId)
        }
    }

    private func reviewMetricsRow(record: FocusSessionRecord, compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            reviewMetricTile(
                title: "有效专注",
                value: FocusClockEngine.formatDurationMMSS(record.totals.focusMs),
                sub: "\(record.totals.focusPercent)%",
                tint: FocusClockState.focus.textColor,
                compact: compact
            )
            reviewMetricTile(
                title: "最长连续",
                value: FocusClockEngine.formatDurationMMSS(record.totals.longestFocusMs),
                sub: "单段最高",
                tint: FocusClockPalette.ink,
                compact: compact
            )
            reviewMetricTile(
                title: "走神次数",
                value: "\(record.totals.distractionCount) 次",
                sub: record.totals.distractionCount == 0 ? "全程稳稳" : "已拉回",
                tint: record.totals.distractionCount == 0 ? FocusClockState.focus.textColor : FocusClockState.distracted.textColor,
                compact: compact
            )
        }
    }

    private func reviewRestDecisionPanel(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 8.5) {
            // Panel Header: Rest question + Dabing 10s voice reply pill
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("要不要休息几分钟再回来？")
                        .font(.system(size: compact ? 15 : 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(FocusClockPalette.ink)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                FocusHandsFreeVoicePill(
                    dabingVoice: dabingVoice,
                    accent: accent,
                    context: .postFocusRestPrompt
                )
            }

            Text(reviewVoiceCaption)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(FocusClockPalette.muted)
                .lineLimit(1)

            // Duration Selection Row (with tactile hover/press feedback)
            HStack(spacing: 6) {
                ForEach(FocusRestAlarmRules.presetMinutes, id: \.self) { mins in
                    let isSelected = !isEditingCustomRest && selectedRestMinutes == mins
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            isEditingCustomRest = false
                            isCustomRestFocused = false
                            selectedRestMinutes = mins
                        }
                    } label: {
                        Text("\(mins) 分")
                            .font(.system(size: 15, weight: isSelected ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                    }
                    .buttonStyle(FocusRestDurationChipStyle(selected: isSelected, accent: accent))
                }

                if isEditingCustomRest {
                    inlineCustomRestField
                } else {
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            isEditingCustomRest = true
                            customRestInput = String(selectedRestMinutes)
                        }
                        DispatchQueue.main.async {
                            isCustomRestFocused = true
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("自定义")
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                    }
                    .buttonStyle(FocusRestDurationChipStyle(selected: false, accent: accent))
                }
            }
        }
        .padding(.horizontal, compact ? 11 : 14)
        .padding(.vertical, compact ? 9 : 11)
        .background(Color.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(FocusClockPalette.ink.opacity(0.08), lineWidth: 0.85)
        )
        .shadow(color: Color.black.opacity(0.025), radius: 5, y: 1.5)
    }

    private var inlineCustomRestField: some View {
        HStack(spacing: 4) {
            TextField("5", text: $customRestInput)
                .textFieldStyle(.plain)
                .focused($isCustomRestFocused)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .foregroundStyle(isCustomRestInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ink)
                .frame(width: 40)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isCustomRestInvalid ? FocusClockPalette.inputInvalid : accent.opacity(0.50),
                            lineWidth: 1.15
                        )
                )
                .onChange(of: customRestInput) { _, newValue in
                    let digitsOnly = String(newValue.filter(\.isNumber).prefix(2))
                    if digitsOnly != newValue {
                        customRestInput = digitsOnly
                        return
                    }
                    if let parsed = FocusRestAlarmRules.parseCustomMinutes(digitsOnly) {
                        selectedRestMinutes = parsed
                    }
                }
                .onSubmit {
                    if !isCustomRestInvalid {
                        focusService.startRest(minutes: effectiveRestMinutes, persistPreference: true)
                    }
                }

            Text("分")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isCustomRestInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func reviewUnifiedActionRow(compact: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                guard !isCustomRestInvalid else { return }
                focusService.startRest(minutes: effectiveRestMinutes, persistPreference: true)
            } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("去休息 \(effectiveRestMinutes) 分钟")
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(FocusLiquidGlassPrimaryCTAStyle(tint: accent, compact: compact))
            .disabled(isCustomRestInvalid)

            Button {
                continueFocusFromReview()
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("继续专注")
                        .lineLimit(1)
                }
                .padding(.horizontal, compact ? 2 : 6)
            }
            .buttonStyle(FocusLiquidGlassSecondaryStyle(accent: accent, compact: compact))
            .fixedSize(horizontal: true, vertical: false)

            Button {
                focusService.dismissRestPrompt()
            } label: {
                Text("结束了")
                    .lineLimit(1)
                    .padding(.horizontal, compact ? 2 : 6)
            }
            .buttonStyle(FocusLiquidGlassSecondaryStyle(accent: accent, compact: compact))
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func rainbowLegendDot(state: FocusClockState) -> some View {
        HStack(spacing: 4) {
            Circle().fill(state.rainbowColor).frame(width: 5.5, height: 5.5)
            Text(state.label)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)
        }
    }

    private func reviewMetricTile(
        title: String,
        value: String,
        sub: String,
        tint: Color,
        compact: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)
                .lineLimit(1)
            Text(value)
                .font(.system(size: compact ? 14 : 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(FocusClockPalette.muted.opacity(0.82))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 11)
        .padding(.vertical, compact ? 6 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.42), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - 4. Resting Alarm Screen (收起回桌面时的休息闹钟走时卡)

    private var restingScreen: some View {
        let isCompact = height < 200 || width < 245

        return TimelineView(.animation(minimumInterval: focusService.isRestImmersivePresented ? 1.0 : 0.25, paused: !isDesktopStageActive)) { timeline in
            let remainingMs = focusService.currentRestRemainingMs(now: timeline.date)
            let progress = focusService.currentRestProgress(now: timeline.date)
            let clockText = FocusClockEngine.formatCountdown(remainingMs: remainingMs)
            let digitFontSize: CGFloat = isCompact
                ? 30
                : max(36, min(width * 0.16, height * 0.22, 56))

            VStack(spacing: isCompact ? 7 : 10) {
                restHeaderRow

                Spacer(minLength: 0)

                VStack(spacing: isCompact ? 5 : 8) {
                    Text(clockText)
                        .font(.system(size: digitFontSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(widgetPrimaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    Text("看看远处 · 时间到会自动响铃提醒")
                        .font(.system(size: isCompact ? 13.5 : 14, weight: .medium))
                        .foregroundStyle(FocusClockPalette.restText.opacity(0.86))
                        .lineLimit(1)

                    if height >= 165 {
                        minimalRestProgressBar(progress: progress)
                            .frame(maxWidth: min(240, max(120, width - 56)))
                            .padding(.top, isCompact ? 2 : 4)
                    }
                }
                .frame(maxWidth: .infinity)

                Spacer(minLength: 0)

                restControlDock(compact: isCompact)
            }
            .padding(.horizontal, isCompact ? 12 : 16)
            .padding(.vertical, isCompact ? 11 : 14)
        }
    }

    private var restHeaderRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(FocusClockPalette.restAccent)
                    .frame(width: 6, height: 6)
                Text("休息闹钟")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.restText)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(FocusClockPalette.restPillBg.opacity(0.92), in: Capsule())
            .overlay(Capsule().stroke(FocusClockPalette.restPillBorder, lineWidth: 0.8))

            Spacer(minLength: 4)

            Button {
                focusService.presentRestImmersive()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                    Text(width >= 265 ? "大屏休息" : "大屏")
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.94))
                .padding(.horizontal, 9.5)
                .padding(.vertical, 4.5)
                .background(FocusClockPalette.restAccent.opacity(0.92), in: Capsule())
            }
            .buttonStyle(FocusTactileButtonStyle())
            .help("展开全屏暗场大字休息倒计时")
        }
    }

    private func minimalRestProgressBar(progress: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FocusClockPalette.ink.opacity(0.08))
                Capsule()
                    .fill(FocusClockPalette.restAccent.opacity(0.84))
                    .frame(width: max(4, geo.size.width * CGFloat(progress)))
            }
        }
        .frame(height: 3.0)
    }

    private func restControlDock(compact: Bool) -> some View {
        let spacing: CGFloat = compact ? 5 : 7
        let fontSize: CGFloat = compact ? 13 : 13.5
        let padV: CGFloat = compact ? 5 : 6.5
        let cancelSize: CGFloat = compact ? 28 : 30
        let snoozeMins = FocusRestAlarmRules.snoozeMinutes

        return HStack(spacing: spacing) {
            Button {
                focusService.extendRest(byMinutes: snoozeMins)
            } label: {
                Text("+\(snoozeMins) 分")
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .padding(.horizontal, compact ? 2 : 4)
            }
            .buttonStyle(FocusLiquidGlassSecondaryStyle(accent: FocusClockPalette.restAccent, compact: true))
            .help("多休息 \(snoozeMins) 分钟")

            Button {
                focusService.returnToFocusFromRest()
            } label: {
                Text(width < 260 ? "继续学" : "提前回来学习")
                    .font(.system(size: fontSize, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, compact ? 8 : 11)
                    .padding(.vertical, padV)
            }
            .buttonStyle(FocusLiquidGlassPrimaryCTAStyle(tint: accent, compact: compact, customPadding: true))

            Button {
                focusService.cancelRest()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.muted)
                    .frame(width: cancelSize, height: cancelSize)
            }
            .buttonStyle(FocusLiquidGlassCircleButtonStyle(accent: FocusClockPalette.restAccent))
            .help("结束休息并返回设置")
        }
    }

    // MARK: - 5. Rest Complete Card (休息到点时的组件占位态)

    private var restCompleteScreen: some View {
        let isCompact = height < 200 || width < 245

        return VStack(spacing: isCompact ? 8 : 12) {
            Spacer(minLength: 0)

            Image(systemName: "bell.badge.fill")
                .font(.system(size: isCompact ? 20 : 24, weight: .semibold))
                .foregroundStyle(FocusClockPalette.restAccent)

            Text("休息时间到啦")
                .font(.system(size: isCompact ? 14 : 16, weight: .bold, design: .rounded))
                .foregroundStyle(widgetPrimaryInk)

            Text("准备好就回来继续学习吧")
                .font(.system(size: isCompact ? 13.5 : 14, weight: .medium))
                .foregroundStyle(widgetSecondaryInk)
                .lineLimit(1)

            Spacer(minLength: 0)

            HStack(spacing: 7) {
                Button {
                    focusService.returnToFocusFromRest()
                } label: {
                    Text("开始下一轮")
                        .font(.system(size: isCompact ? 14 : 15, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onFill)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, isCompact ? 6 : 7.5)
                        .background(accent.opacity(0.94), in: Capsule())
                }
                .buttonStyle(FocusTactileButtonStyle())

                Button {
                    focusService.extendRest(byMinutes: FocusRestAlarmRules.snoozeMinutes)
                } label: {
                    Text("再歇 \(FocusRestAlarmRules.snoozeMinutes) 分")
                        .font(.system(size: isCompact ? 13.5 : 14, weight: .medium))
                        .foregroundStyle(widgetSecondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, isCompact ? 6 : 7.5)
                        .background(isDarkGlass ? Color.white.opacity(0.14) : Color.white.opacity(0.46), in: Capsule())
                }
                .buttonStyle(FocusTactileButtonStyle())
            }
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, isCompact ? 11 : 14)
    }

    // MARK: - Goal Picker Popover

    private var goalPickerPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本轮专注目标")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(FocusClockPalette.ink)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(goalPresets, id: \.self) { tag in
                    let selected = (focusTag == tag)
                    Button(tag) {
                        focusService.focusTag = tag
                        showGoalPopover = false
                        persistPrefs()
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(selected ? XiaoyaAccentContrast(accent).onMaterial : FocusClockPalette.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        selected ? accent.opacity(0.16) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(selected ? accent : Color.clear, lineWidth: 1.2)
                    )
                }
            }

            HStack(spacing: 6) {
                TextField("自定义目标，如：背古诗…", text: $customTagDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit { applyCustomTag() }

                Button("确定") {
                    applyCustomTag()
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(XiaoyaAccentContrast(accent).onFill)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .disabled(customTagDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(12)
        .frame(width: 264)
    }

    private func applyCustomTag() {
        let clean = customTagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        focusService.focusTag = String(clean.prefix(16))
        customTagDraft = ""
        showGoalPopover = false
        persistPrefs()
    }

    // MARK: - Session State Machine (Unified with XiaoyaOSKernel.shared.focus)

    private func currentElapsedMs() -> Double {
        focusService.currentElapsedMs()
    }

    private func buildLiveSegments(elapsedMs: Double) -> [FocusSessionSegment] {
        focusService.buildLiveSegments(elapsedMs: elapsedMs)
    }

    private func startSession() {
        guard !isCustomMinutesInvalid else { return }
        focusService.start()
    }

    private func continueFocusFromReview() {
        guard !isCustomMinutesInvalid else { return }
        focusService.start(homeworkTaskId: focusService.pendingLastHomeworkTaskId)
    }

    private func toggleFocusDistractedQuickly() {
        focusService.toggleFocusDistractedQuickly()
    }

    private func switchFocusState(to nextState: FocusClockState) {
        focusService.switchState(to: nextState)
    }

    private func finishSessionAndReview() {
        _ = focusService.finishAndReview()
    }

    private func abortAndResetToSetup() {
        focusService.abort()
    }

    private func persistPrefs() {
        onPersistPreferences(focusService.timerMode.rawValue, focusService.focusMinutes, focusService.restMinutes, initialLongBreakMinutes, focusService.focusTag)
    }
}

// MARK: - Tactile Liquid Glass Button Styles for Focus Timer Widget

private struct FocusLiquidGlassPrimaryCTAStyle: ButtonStyle {
    let tint: Color
    var compact: Bool = false
    var customPadding: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, tint: tint, compact: compact, customPadding: customPadding)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let tint: Color
        let compact: Bool
        let customPadding: Bool
        @State private var isHovered = false

        private var scale: CGFloat {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.965 }
            if isHovered { return 1.018 }
            return 1.0
        }

        private var yOffset: CGFloat {
            guard !reduceMotion, isEnabled else { return 0 }
            if configuration.isPressed { return 0.4 }
            if isHovered { return -0.7 }
            return 0
        }

        @ViewBuilder
        var body: some View {
            let content = configuration.label
                .font(.system(size: compact ? 15 : 16, weight: .semibold, design: .rounded))
                .foregroundStyle(XiaoyaAccentContrast(tint).onFill)
                .padding(.horizontal, customPadding ? 0 : (compact ? 13 : 16))
                .padding(.vertical, customPadding ? 0 : (compact ? 6.5 : 8.5))
                .contentShape(Capsule())

            Group {
                if #available(macOS 26.0, *) {
                    content
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            tint.opacity(isHovered ? 0.80 : 0.74),
                                            tint.opacity(isHovered ? 0.68 : 0.62),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                        .xiaoyaLiquidGlass(
                            in: Capsule(),
                            tint: tint.opacity(configuration.isPressed ? 0.62 : (isHovered ? 0.50 : 0.38)),
                            interactive: true
                        )
                } else {
                    content
                        .background(
                            LinearGradient(
                                colors: [tint.opacity(isHovered ? 0.96 : 0.92), tint.opacity(0.84)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: Capsule()
                        )
                }
            }
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.50 : 0.36),
                                Color.white.opacity(0.08),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            )
            .shadow(
                color: tint.opacity(isEnabled ? (isHovered ? 0.30 : 0.18) : 0),
                radius: isHovered ? 10 : 6,
                y: isHovered ? 3.5 : 2
            )
            .scaleEffect(scale)
            .offset(y: yOffset)
            .opacity(isEnabled ? 1 : 0.44)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

private struct FocusLiquidGlassSecondaryStyle: ButtonStyle {
    let accent: Color
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent, compact: compact)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
        @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
        let configuration: Configuration
        let accent: Color
        let compact: Bool
        @State private var isHovered = false

        private var glassTint: Color {
            if configuration.isPressed { return accent.opacity(0.18) }
            if isHovered { return accent.opacity(0.10) }
            return Color.white.opacity(0.32)
        }

        private var scale: CGFloat {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.96 }
            if isHovered { return 1.022 }
            return 1.0
        }

        private var yOffset: CGFloat {
            guard !reduceMotion, isEnabled else { return 0 }
            if configuration.isPressed { return 0.4 }
            if isHovered { return -0.7 }
            return 0
        }

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 15 : 16, weight: .semibold, design: .rounded))
                .foregroundStyle(isHovered ? widgetPrimaryInk : widgetSecondaryInk)
                .padding(.horizontal, compact ? 11 : 14)
                .padding(.vertical, compact ? 6.5 : 8.5)
                .contentShape(Capsule())
                .xiaoyaLiquidGlass(in: Capsule(), tint: glassTint, interactive: true)
                .overlay(
                    Capsule()
                        .fill(Color.white.opacity(isHovered && !configuration.isPressed ? 0.16 : 0.0))
                        .allowsHitTesting(false)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? 0.92 : 0.68),
                                    FocusClockPalette.ink.opacity(isHovered ? 0.12 : 0.06),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: Color.black.opacity(isEnabled ? (isHovered ? 0.09 : 0.035) : 0),
                    radius: isHovered ? 8 : 3,
                    y: isHovered ? 2.5 : 1
                )
                .scaleEffect(scale)
                .offset(y: yOffset)
                .opacity(isEnabled ? 1 : 0.44)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

private struct FocusLiquidGlassCircleButtonStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let accent: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .contentShape(Circle())
                .xiaoyaLiquidGlass(
                    in: Circle(),
                    tint: configuration.isPressed
                        ? accent.opacity(0.18)
                        : (isHovered ? Color.white.opacity(0.45) : Color.white.opacity(0.24)),
                    interactive: true
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            Color.white.opacity(isHovered ? 0.90 : 0.60),
                            lineWidth: 0.85
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: Color.black.opacity(isEnabled && isHovered ? 0.09 : 0.025),
                    radius: isHovered ? 6 : 2,
                    y: isHovered ? 2 : 1
                )
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.92 : (isHovered ? 1.06 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.42)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

private struct FocusTactileButtonStyle: ButtonStyle {
    var hoverScale: CGFloat = 1.03
    var pressScale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, hoverScale: hoverScale, pressScale: pressScale)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let hoverScale: CGFloat
        let pressScale: CGFloat
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .brightness(isEnabled && isHovered ? 0.035 : 0)
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? pressScale : (isHovered ? hoverScale : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.45)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

private struct FocusSelectableCapsuleStyle: ButtonStyle {
    let selected: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, selected: selected, accent: accent)
    }

    private struct BodyView: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
        @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
        @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass
        let configuration: Configuration
        let selected: Bool
        let accent: Color
        @State private var isHovered = false

        var body: some View {
            Group {
                if selected || isHovered {
                    configuration.label
                        .foregroundStyle(selected ? (isDarkGlass ? accent : XiaoyaAccentContrast(accent).onPaper) : widgetPrimaryInk)
                        .contentShape(Capsule())
                        .xiaoyaLiquidGlass(
                            in: Capsule(),
                            tint: selected ? Color.white.opacity(isDarkGlass ? 0.24 : 0.46) : Color.white.opacity(isDarkGlass ? 0.14 : 0.24),
                            interactive: true
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                selected ? accent.opacity(0.45) : Color.white.opacity(isDarkGlass ? 0.30 : 0.65),
                                lineWidth: 0.85
                            )
                            .allowsHitTesting(false)
                        )
                } else {
                    configuration.label
                        .foregroundStyle(widgetSecondaryInk)
                        .background(widgetPrimaryInk.opacity(isDarkGlass ? 0.12 : 0.055), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(widgetPrimaryInk.opacity(isDarkGlass ? 0.18 : 0.09), lineWidth: 0.75)
                                .allowsHitTesting(false)
                        )
                        .contentShape(Capsule())
                }
            }
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.94 : 1.0)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .xiaoyaPointerHover { isHovered = $0 }
        }
    }
}

private struct FocusRestDurationChipStyle: ButtonStyle {
    let selected: Bool
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, selected: selected, accent: accent)
    }

    private struct BodyView: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let selected: Bool
        let accent: Color
        @State private var isHovered = false

        private var chipShape: RoundedRectangle {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
        }

        private var glassTint: Color {
            if selected {
                return accent.opacity(configuration.isPressed ? 0.26 : (isHovered ? 0.20 : 0.14))
            }
            if configuration.isPressed {
                return accent.opacity(0.16)
            }
            return isHovered ? accent.opacity(0.08) : Color.white.opacity(0.26)
        }

        var body: some View {
            configuration.label
                .foregroundStyle(selected ? XiaoyaAccentContrast(accent).onPaper : (isHovered ? FocusClockPalette.ink : FocusClockPalette.inkSoft))
                .contentShape(chipShape)
                .xiaoyaLiquidGlass(in: chipShape, tint: glassTint, interactive: true)
                .overlay(
                    chipShape
                        .fill(Color.white.opacity(isHovered && !configuration.isPressed ? 0.14 : 0.0))
                        .allowsHitTesting(false)
                )
                .overlay(
                    chipShape
                        .strokeBorder(
                            selected
                                ? accent.opacity(isHovered ? 0.62 : 0.48)
                                : (isHovered ? Color.white.opacity(0.88) : Color.white.opacity(0.56)),
                            lineWidth: selected ? 1.2 : 0.85
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: (selected ? accent : Color.black).opacity(isHovered ? 0.11 : (selected ? 0.06 : 0.025)),
                    radius: isHovered ? 6 : 2.5,
                    y: isHovered ? 2 : 1
                )
                .scaleEffect(!reduceMotion ? (configuration.isPressed ? 0.955 : (isHovered ? 1.02 : 1.0)) : 1.0)
                .offset(y: !reduceMotion ? (configuration.isPressed ? 0.4 : (isHovered ? -0.5 : 0)) : 0)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover { isHovered = $0 }
        }
    }
}
