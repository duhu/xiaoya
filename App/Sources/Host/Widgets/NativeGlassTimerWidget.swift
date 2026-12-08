import AppKit
import Combine
import SwiftUI

@MainActor
struct NativeGlassTimerWidget: View {
    @ObservedObject var focusService: FocusSessionService
    @ObservedObject private var companion: FocusCompanion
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

    @State private var customMinutesInput: String
    @State private var customTagDraft: String = ""
    @State private var selectedSegmentId: UUID? = nil
    @State private var showGoalPopover = false
    @State private var showCompanionPopover = false
    @State private var isEditingCustomMinutes = false
    @State private var isStartButtonHovered = false
    @State private var didSeedInitialPreferences = false
    @FocusState private var isCustomMinutesFocused: Bool

    private let durationPresets = [10, 15, 20, 30, 45]
    private let goalPresets = ["专注学习", "语文", "数学", "英语", "阅读", "作业", "练琴", "科学"]

    init(
        focusService: FocusSessionService = XiaoyaOSKernel.shared.focus,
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
        onOpenLittleForest: (() -> Void)? = nil
    ) {
        self.focusService = focusService
        self.companion = focusService.companion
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
        _customMinutesInput = State(initialValue: String(focusService.screen == .setup ? clamped : focusService.focusMinutes))
    }

    private var timerMode: FocusTimerMode { focusService.timerMode }
    private var focusMinutes: Int { focusService.focusMinutes }
    private var focusTag: String { focusService.focusTag }
    private var currentState: FocusClockState { focusService.currentState }
    private var lastRecord: FocusSessionRecord? { focusService.lastRecord }
    private var todayStats: (rounds: Int, energy: Int) { (focusService.todayRounds, focusService.todayEnergy) }
    private var targetMs: Double { focusService.targetMs }

    private var isCustomMinutesInvalid: Bool {
        guard timerMode == .countdown else { return false }
        let trimmed = customMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = Int(trimmed) else { return true }
        return parsed < 1 || parsed > 120
    }

    var body: some View {
        Group {
            switch focusService.screen {
            case .setup:
                setupScreen
            case .active:
                activeScreen
            case .review:
                reviewScreen
            }
        }
        .frame(width: width, height: height)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                customMinutesInput = String(focusService.focusMinutes)
            }
        }
        .onChange(of: focusService.focusMinutes) { _, newMins in
            let nextText = String(newMins)
            if customMinutesInput != nextText {
                customMinutesInput = nextText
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

    private var displayedGoalTags: [String] {
        if goalPresets.contains(focusTag) {
            return goalPresets
        }
        return [focusTag] + goalPresets
    }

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

    private var setupScreen: some View {
        let isWide = width >= 390 && height >= 205
        let isCompact = !isWide && (height < 190 || width < 230)

        return Group {
            if isWide {
                wideSetupLayout
            } else {
                verticalSetupLayout(compact: isCompact)
            }
        }
        .onChange(of: isCustomMinutesFocused) { _, focused in
            if !focused && isEditingCustomMinutes {
                commitInlineCustomMinutes()
            }
        }
    }

    private func verticalSetupLayout(compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 10) {
            // Top Whisper Row: Goal picker pill + Countdown/CountUp segmented capsule
            HStack(spacing: 6) {
                goalSelectorButton(compact: compact)
                Spacer(minLength: 4)
                modeSegmentedPill(compact: compact)
            }

            Spacer(minLength: 0)

            // Center Hero Stage (no nested white box — breathes directly on Liquid Glass)
            heroSetupStage(compact: compact, wide: false)

            Spacer(minLength: 0)

            // Bottom Action Row
            setupBottomBar(compact: compact, wide: false)
        }
        .padding(.horizontal, compact ? 12 : 16)
        .padding(.vertical, compact ? 11 : 14)
    }

    private var wideSetupLayout: some View {
        HStack(spacing: 16) {
            // Left: Mode toggle + Hero digits + Presets + Start CTA
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    modeSegmentedPill(compact: false)
                    Spacer(minLength: 4)
                    if todayStats.rounds > 0 {
                        todayWhisperBadge
                    }
                }

                Spacer(minLength: 0)

                heroSetupStage(compact: false, wide: true)

                Spacer(minLength: 0)

                startFocusCTAButton(compact: false, wide: true)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(FocusClockPalette.ink.opacity(0.08))
                .frame(width: 1)
                .padding(.vertical, 6)

            // Right: Quiet borderless 2-column 1-tap goal picker
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: goalSymbol(for: focusTag))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FocusClockPalette.muted)
                    Text("专注目标")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(FocusClockPalette.muted)
                    Spacer(minLength: 0)
                }

                wideGoalGrid
                Spacer(minLength: 0)
            }
            .frame(width: max(144, min(width * 0.39, 198)))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func goalSelectorButton(compact: Bool) -> some View {
        Button {
            customTagDraft = ""
            showGoalPopover.toggle()
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: goalSymbol(for: focusTag))
                    .font(.system(size: compact ? 9.5 : 10, weight: .semibold))
                    .foregroundStyle(FocusClockState.focus.textColor.opacity(0.88))
                Text(focusTag)
                    .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(FocusClockPalette.muted.opacity(0.75))
            }
            .padding(.horizontal, compact ? 8 : 9.5)
            .padding(.vertical, compact ? 4 : 5)
            .background(Color.white.opacity(0.36), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .help("切换专注目标")
        .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
            goalPickerPopover
        }
    }

    private func modeSegmentedPill(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(FocusTimerMode.allCases, id: \.self) { mode in
                let selected = (timerMode == mode)
                Button {
                    if isEditingCustomMinutes {
                        commitInlineCustomMinutes()
                    }
                    withAnimation(.snappy(duration: 0.22)) {
                        focusService.timerMode = mode
                    }
                    persistPrefs()
                } label: {
                    Text(mode.label)
                        .font(.system(size: compact ? 10 : 10.5, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? FocusClockPalette.ink : FocusClockPalette.muted)
                        .padding(.horizontal, compact ? 7.5 : 9)
                        .padding(.vertical, compact ? 3.5 : 4.5)
                        .background(
                            selected ? Color.white.opacity(0.76) : Color.clear,
                            in: Capsule()
                        )
                        .shadow(color: .black.opacity(selected ? 0.05 : 0), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(FocusClockPalette.ink.opacity(0.06), in: Capsule())
    }

    private var todayWhisperBadge: some View {
        HStack(spacing: 3.5) {
            Circle()
                .fill(FocusClockState.focus.arcColor.opacity(0.85))
                .frame(width: 5, height: 5)
            Text("今日 \(todayStats.rounds) 轮")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)
        }
    }

    private func heroSetupStage(compact: Bool, wide: Bool) -> some View {
        let presets = compact ? [10, 20, 30, 45] : durationPresets
        let digitSize: CGFloat = {
            if compact { return 34 }
            if wide { return min(56, max(44, height * 0.24)) }
            return min(54, max(38, min(width * 0.17, height * 0.24)))
        }()

        return VStack(spacing: compact ? 6 : 10) {
            if timerMode == .countdown {
                HStack(spacing: compact ? 10 : 16) {
                    durationStepButton(systemName: "minus", disabled: focusMinutes <= 1, compact: compact) {
                        adjustFocusMinutes(by: -5)
                    }
                    .help("减少 5 分钟")

                    if isEditingCustomMinutes {
                        inlineCustomMinutesEditor(compact: compact)
                    } else {
                        Button {
                            customMinutesInput = String(focusMinutes)
                            withAnimation(.snappy(duration: 0.18)) {
                                isEditingCustomMinutes = true
                            }
                            DispatchQueue.main.async {
                                isCustomMinutesFocused = true
                            }
                        } label: {
                            Text(String(format: "%02d:00", focusMinutes))
                                .font(.system(size: digitSize, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .tracking(-digitSize * 0.02)
                                .foregroundStyle(FocusClockPalette.ink)
                                .contentTransition(.numericText())
                                .animation(.snappy(duration: 0.22), value: focusMinutes)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(minWidth: compact ? 96 : 132)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("点击自定义分钟数 (1–120)")
                    }

                    durationStepButton(systemName: "plus", disabled: focusMinutes >= 120, compact: compact) {
                        adjustFocusMinutes(by: 5)
                    }
                    .help("增加 5 分钟")
                }

                if isEditingCustomMinutes && isCustomMinutesInvalid {
                    Text("请输入 1–120 之间的分钟数")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FocusClockPalette.inputInvalid)
                } else if height >= 165 {
                    // Whisper-quiet duration preset numbers
                    HStack(spacing: compact ? 3 : 5) {
                        ForEach(presets, id: \.self) { mins in
                            let selected = (focusMinutes == mins && !isCustomMinutesInvalid)
                            Button {
                                selectDuration(mins)
                            } label: {
                                Text("\(mins)")
                                    .font(.system(size: compact ? 10.5 : 11.5, weight: selected ? .semibold : .regular, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? FocusClockPalette.ink : FocusClockPalette.muted.opacity(0.85))
                                    .frame(minWidth: compact ? 28 : 34)
                                    .padding(.vertical, compact ? 3.5 : 4.5)
                                    .background(
                                        selected ? Color.white.opacity(0.68) : Color.clear,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().stroke(
                                            selected ? FocusClockPalette.ink.opacity(0.12) : Color.clear,
                                            lineWidth: 0.8
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } else {
                // Count-Up (正计时) Serene Hero
                VStack(spacing: compact ? 4 : 8) {
                    Text("00:00")
                        .font(.system(size: digitSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .tracking(-digitSize * 0.02)
                        .foregroundStyle(FocusClockPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text("不限时长 · 随时结束并复盘")
                        .font(.system(size: compact ? 10 : 11, weight: .regular))
                        .foregroundStyle(FocusClockPalette.muted.opacity(0.88))
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func inlineCustomMinutesEditor(compact: Bool) -> some View {
        HStack(spacing: 5) {
            TextField("25", text: $customMinutesInput)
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
                    let filtered = String(newValue.filter(\.isNumber).prefix(3))
                    if filtered != newValue {
                        customMinutesInput = filtered
                        return
                    }
                    if let parsed = Int(filtered), parsed >= 1, parsed <= 120 {
                        focusService.focusMinutes = parsed
                        persistPrefs()
                    }
                }
                .onSubmit {
                    commitInlineCustomMinutes()
                }

            Text("分")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)

            Button {
                commitInlineCustomMinutes()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(
                        isCustomMinutesInvalid ? FocusClockPalette.muted.opacity(0.45) : FocusClockPalette.ink.opacity(0.86),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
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
        let size: CGFloat = compact ? 26 : 30
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold))
                .foregroundStyle(disabled ? FocusClockPalette.muted.opacity(0.32) : FocusClockPalette.ink.opacity(0.76))
                .frame(width: size, height: size)
                .background(Color.white.opacity(disabled ? 0.16 : 0.42), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(disabled ? 0.2 : 0.55), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func setupBottomBar(compact: Bool, wide: Bool) -> some View {
        HStack(spacing: 8) {
            if !compact && !wide && todayStats.rounds > 0 && width >= 275 {
                todayWhisperBadge
            }

            startFocusCTAButton(compact: compact, wide: wide)
        }
    }

    private func startFocusCTAButton(compact: Bool, wide: Bool) -> some View {
        let title: String = {
            if timerMode == .countUp {
                return compact ? "开始正计时" : "沉浸正计时"
            }
            return compact ? "开始专注" : "进入沉浸专注"
        }()

        return Button {
            if isEditingCustomMinutes {
                commitInlineCustomMinutes()
            }
            startSession()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 12 : 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white.opacity(0.94))
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 7.5 : 9.5)
            .background(
                Color(red: 0.082, green: 0.145, blue: 0.132).opacity(isStartButtonHovered ? 0.94 : 0.86),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(isStartButtonHovered ? 0.18 : 0.11), radius: isStartButtonHovered ? 8 : 5, y: 2)
            .scaleEffect(isStartButtonHovered ? 1.01 : 1.0)
            .animation(.easeOut(duration: 0.16), value: isStartButtonHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isStartButtonHovered = hovering
        }
        .disabled(isEditingCustomMinutes && isCustomMinutesInvalid)
        .opacity((isEditingCustomMinutes && isCustomMinutesInvalid) ? 0.48 : 1)
    }

    private var wideGoalGrid: some View {
        let gridTags = Array(displayedGoalTags.prefix(7))
        let columns = [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]

        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(gridTags, id: \.self) { tag in
                let selected = (focusTag == tag)
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        focusService.focusTag = tag
                    }
                    persistPrefs()
                } label: {
                    Text(tag)
                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? FocusClockPalette.ink : FocusClockPalette.inkSoft.opacity(0.82))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .background(
                            selected ? Color.white.opacity(0.70) : Color.white.opacity(0.24),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(
                                    selected ? FocusClockPalette.ink.opacity(0.16) : Color.white.opacity(0.32),
                                    lineWidth: 0.8
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                customTagDraft = ""
                showGoalPopover.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .semibold))
                    Text("自定义")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(FocusClockPalette.muted)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(FocusClockPalette.muted.opacity(0.28), style: StrokeStyle(lineWidth: 0.85, dash: [3, 2.5]))
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showGoalPopover, arrowEdge: .leading) {
                goalPickerPopover
            }
        }
    }

    private func selectDuration(_ mins: Int) {
        let clamped = max(1, min(120, mins))
        withAnimation(.snappy(duration: 0.2)) {
            focusService.focusMinutes = clamped
            customMinutesInput = String(clamped)
            isEditingCustomMinutes = false
            isCustomMinutesFocused = false
        }
        persistPrefs()
    }

    private func adjustFocusMinutes(by delta: Int) {
        if isEditingCustomMinutes {
            commitInlineCustomMinutes()
        }
        let current = focusMinutes
        let next: Int
        if delta > 0 {
            let remainder = current % 5
            next = remainder == 0 ? current + 5 : current + (5 - remainder)
        } else {
            let remainder = current % 5
            next = remainder == 0 ? current - 5 : current - remainder
        }
        selectDuration(max(1, min(120, next)))
    }

    private func commitInlineCustomMinutes() {
        let trimmed = customMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Int(trimmed), parsed >= 1, parsed <= 120 {
            focusService.focusMinutes = parsed
            customMinutesInput = String(parsed)
            persistPrefs()
        } else {
            customMinutesInput = String(focusMinutes)
        }
        withAnimation(.snappy(duration: 0.18)) {
            isEditingCustomMinutes = false
            isCustomMinutesFocused = false
        }
    }

    // MARK: - 2. Active Focus Screen (收起回桌面时的精简走时卡片 + 一键回到全屏暗场沉浸)

    private var activeScreen: some View {
        let isCompact = height < 200 || width < 245

        return TimelineView(.animation(minimumInterval: focusService.isImmersivePresented ? 1.0 : 0.25)) { _ in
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
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.42), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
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
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(width >= 265 ? "回到沉浸" : "沉浸")
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 4.5)
                        .background(Color(red: 0.082, green: 0.145, blue: 0.132).opacity(0.88), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("展开全屏暗场沉浸走时")
                }

                Spacer(minLength: 0)

                VStack(spacing: isCompact ? 5 : 8) {
                    Text(clockText)
                        .font(.system(size: digitFontSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isOvertime && currentState == .focus ? FocusClockPalette.overtimeText : FocusClockPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            toggleFocusDistractedQuickly()
                        }
                        .help("轻点时间快速切换 专注中 / 走神了")

                    HStack(spacing: 5.5) {
                        Circle()
                            .fill(accentTint)
                            .frame(width: 5.5, height: 5.5)
                        Text(isOvertime && currentState == .focus ? "已达目标 · 继续走时" : currentState.label)
                            .font(.system(size: isCompact ? 10.5 : 11.5, weight: .medium))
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
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(companion.isEnabled ? FocusClockState.focus.textColor : FocusClockPalette.muted)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                companion.isEnabled ? FocusClockState.focus.pillBackground : Color.white.opacity(0.36),
                in: Capsule()
            )
        }
        .buttonStyle(.plain)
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
                            let color = (!isCountUp && seg.startMs >= targetMs)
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
                                .font(.system(size: compact ? 10.5 : 11, weight: active ? .bold : .medium))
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
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 2)

            Button {
                finishSessionAndReview()
            } label: {
                Text(isOvertime ? "结束保存" : (width < 275 ? "结束" : "结束本轮"))
                    .font(.system(size: compact ? 10.5 : 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .padding(.horizontal, compact ? 9 : 11)
                    .padding(.vertical, compact ? 5 : 6)
                    .background(
                        isOvertime
                            ? FocusClockPalette.overtimeText
                            : Color(red: 0.082, green: 0.145, blue: 0.132).opacity(0.88),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .help("结束本轮并查看专注复盘")

            Button {
                abortAndResetToSetup()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.muted)
                    .frame(width: compact ? 25 : 27, height: compact ? 25 : 27)
                    .background(Color.white.opacity(0.36), in: Circle())
            }
            .buttonStyle(.plain)
            .help("放弃本轮并返回设置")
        }
    }

    // MARK: - 3. Review Screen (通透彩虹复盘条 + 点击分片解读 + 能量格 + 再来一轮)

    private var reviewScreen: some View {
        let isTiny = height < 148 || width < 225
        let isCompact = height < 210 || width < 285
        let showPraise = height >= 245 && width >= 285
        let showLegend = height >= 148
        let showMetricSub = height >= 148
        let outerPadH: CGFloat = isTiny ? 10 : (isCompact ? 12 : 16)
        let outerPadV: CGFloat = isTiny ? 8 : (isCompact ? 10 : 14)
        let vSpacing: CGFloat = isTiny ? 5 : (isCompact ? 6 : 10)

        return Group {
            if let record = lastRecord {
                let inspected = record.segments.first(where: { $0.id == selectedSegmentId })
                VStack(alignment: .leading, spacing: vSpacing) {
                    // Header
                    HStack(spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("本轮完成")
                                .font(.system(size: isTiny ? 12 : 14, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.ink)
                                .fixedSize(horizontal: true, vertical: false)
                            Text("· \(record.goal)\(record.timerMode == .countUp ? "（正计时）" : "")")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(FocusClockPalette.muted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 3) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: isCompact ? 9 : 9.5, weight: .bold))
                            Text("+\(record.energyCells) 格")
                                .font(.system(size: isCompact ? 10 : 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(FocusClockState.focus.textColor)
                        .padding(.horizontal, isCompact ? 7 : 9)
                        .padding(.vertical, isCompact ? 2.5 : 3.5)
                        .background(FocusClockState.focus.pillBackground.opacity(0.88), in: Capsule())
                    }

                    // Interactive 3-color rainbow segment bar
                    VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                        GeometryReader { geo in
                            let total = max(1.0, record.totals.totalMs)
                            let barH: CGFloat = isCompact ? 8 : 11
                            HStack(spacing: 1.5) {
                                ForEach(record.segments) { seg in
                                    let segW = max(5, geo.size.width * (seg.durationMs / total))
                                    let isSelected = (seg.id == selectedSegmentId)
                                    Button {
                                        selectedSegmentId = (selectedSegmentId == seg.id) ? nil : seg.id
                                    } label: {
                                        RoundedRectangle(cornerRadius: isCompact ? 3 : 4, style: .continuous)
                                            .fill(seg.state.rainbowColor.opacity(0.9))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: isCompact ? 3 : 4, style: .continuous)
                                                    .stroke(isSelected ? FocusClockPalette.ink : Color.clear, lineWidth: 1.4)
                                            )
                                            .frame(width: segW, height: isSelected ? barH + 2 : barH)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                        .frame(height: isCompact ? 11 : 14)

                        if showLegend {
                            if let seg = inspected {
                                let minuteIndex = max(1, Int(floor(seg.startMs / 60_000.0)) + 1)
                                Text("第 \(minuteIndex) 分钟左右：\(seg.state.label)（持续 \(FocusClockEngine.formatDurationChinese(seg.durationMs))）")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(seg.state.textColor)
                                    .lineLimit(1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(seg.state.pillBackground.opacity(0.85), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            } else {
                                HStack(spacing: isCompact ? 8 : 10) {
                                    rainbowLegendDot(state: .focus)
                                    rainbowLegendDot(state: .distracted)
                                    rainbowLegendDot(state: .interrupted)
                                    Spacer(minLength: 0)
                                    if width >= 290 {
                                        Text("点击色块看详情")
                                            .font(.system(size: 9.5, weight: .regular))
                                            .foregroundStyle(FocusClockPalette.muted.opacity(0.82))
                                    }
                                }
                            }
                        }
                    }

                    // 3-Column Metrics Summary
                    HStack(spacing: isCompact ? 5 : 7) {
                        reviewMetricTile(
                            title: "有效专注",
                            value: FocusClockEngine.formatDurationMMSS(record.totals.focusMs),
                            sub: showMetricSub ? "\(record.totals.focusPercent)%" : nil,
                            tint: FocusClockState.focus.textColor,
                            compact: isCompact
                        )
                        reviewMetricTile(
                            title: "最长连续",
                            value: FocusClockEngine.formatDurationMMSS(record.totals.longestFocusMs),
                            sub: showMetricSub ? "单段最高" : nil,
                            tint: FocusClockPalette.ink,
                            compact: isCompact
                        )
                        reviewMetricTile(
                            title: "走神次数",
                            value: "\(record.totals.distractionCount) 次",
                            sub: showMetricSub ? (record.totals.distractionCount == 0 ? "全程稳稳" : "已拉回") : nil,
                            tint: record.totals.distractionCount == 0 ? FocusClockState.focus.textColor : FocusClockState.distracted.textColor,
                            compact: isCompact
                        )
                    }

                    if showPraise {
                        Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(FocusClockPalette.inkSoft.opacity(0.88))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)

                    // Bottom Action Buttons
                    HStack(spacing: isCompact ? 5 : 7) {
                        Button {
                            startSession()
                        } label: {
                            HStack(spacing: 4) {
                                if !isTiny {
                                    Image(systemName: "moon.stars.fill")
                                        .font(.system(size: isCompact ? 9.5 : 10.5, weight: .semibold))
                                }
                                Text(isTiny ? "重来" : "再来一轮")
                                    .font(.system(size: isCompact ? 11 : 12, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white.opacity(0.94))
                            .padding(.horizontal, isCompact ? 8 : 12)
                            .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                            .frame(maxWidth: .infinity)
                            .background(Color(red: 0.082, green: 0.145, blue: 0.132).opacity(0.88), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        if let onOpenLittleForest {
                            Button {
                                onOpenLittleForest()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "tree.fill")
                                        .font(.system(size: isCompact ? 10 : 11, weight: .semibold))
                                    Text(isTiny ? "小森林" : "去小森林")
                                        .font(.system(size: isCompact ? 11 : 11.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(FocusClockState.focus.textColor)
                                .padding(.horizontal, isTiny ? 7 : (isCompact ? 9 : 11))
                                .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                                .background(FocusClockState.focus.pillBackground.opacity(0.88), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            focusService.screen = .setup
                        } label: {
                            Text("返回")
                                .font(.system(size: isCompact ? 11 : 11.5, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(FocusClockPalette.inkSoft)
                                .padding(.horizontal, isTiny ? 7 : (isCompact ? 9 : 11))
                                .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                                .background(Color.white.opacity(0.42), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, outerPadH)
                .padding(.vertical, outerPadV)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                setupScreen
            }
        }
    }

    private func rainbowLegendDot(state: FocusClockState) -> some View {
        HStack(spacing: 4) {
            Circle().fill(state.rainbowColor).frame(width: 5.5, height: 5.5)
            Text(state.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)
        }
    }

    private func reviewMetricTile(
        title: String,
        value: String,
        sub: String?,
        tint: Color,
        compact: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: compact ? 1.5 : 2) {
            Text(title)
                .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted)
                .lineLimit(1)
            Text(value)
                .font(.system(size: compact ? 13 : 14.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let sub {
                Text(sub)
                    .font(.system(size: compact ? 9 : 9.5, weight: .regular))
                    .foregroundStyle(FocusClockPalette.muted.opacity(0.82))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 5 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.32), in: RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous))
    }

    // MARK: - Goal Picker Popover

    private var goalPickerPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本轮专注目标")
                .font(.system(size: 12.5, weight: .bold))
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
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? FocusClockPalette.chipActiveText : FocusClockPalette.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        selected ? FocusClockPalette.chipActiveBg : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(selected ? FocusClockPalette.chipActiveText : Color.clear, lineWidth: 1.2)
                    )
                }
            }

            HStack(spacing: 6) {
                TextField("自定义目标，如：背古诗…", text: $customTagDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onSubmit { applyCustomTag() }

                Button("确定") {
                    applyCustomTag()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(Color(red: 0.082, green: 0.145, blue: 0.132), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        selectedSegmentId = nil
        focusService.start()
    }

    private func toggleFocusDistractedQuickly() {
        focusService.toggleFocusDistractedQuickly()
    }

    private func switchFocusState(to nextState: FocusClockState) {
        focusService.switchState(to: nextState)
    }

    private func finishSessionAndReview() {
        selectedSegmentId = nil
        _ = focusService.finishAndReview()
    }

    private func abortAndResetToSetup() {
        focusService.abort()
    }

    private func persistPrefs() {
        onPersistPreferences(focusService.timerMode.rawValue, focusService.focusMinutes, initialShortBreakMinutes, initialLongBreakMinutes, focusService.focusTag)
    }
}
