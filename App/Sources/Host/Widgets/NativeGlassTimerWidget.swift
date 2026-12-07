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

    private var screen: FocusSessionScreen { focusService.screen }
    private var focusMinutes: Int { focusService.focusMinutes }
    private var focusTag: String { focusService.focusTag }
    private var soundEnabled: Bool { focusService.soundEnabled }
    private var currentState: FocusClockState { focusService.currentState }
    private var lastRecord: FocusSessionRecord? { focusService.lastRecord }
    private var todayStats: (rounds: Int, energy: Int) { (focusService.todayRounds, focusService.todayEnergy) }
    private var targetMs: Double { focusService.targetMs }

    private var isCustomMinutesInvalid: Bool {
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
                focusService.focusMinutes = mins
                customMinutesInput = String(mins)
            }
            persistPrefs()
            startSession()
        }
    }

    // MARK: - 1. Setup Screen (重新设计：大数字步进器 + 一键时长胶囊 + 一键目标栏 + 宽/标准/紧凑自适应)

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
        let isCompact = !isWide && (height < 235 || width < 250)

        return Group {
            if isWide {
                wideSetupLayout
            } else if isCompact {
                compactSetupLayout
            } else {
                standardSetupLayout
            }
        }
        .onChange(of: isCustomMinutesFocused) { _, focused in
            if !focused && isEditingCustomMinutes {
                commitInlineCustomMinutes()
            }
        }
    }

    // Standard vertical layout
    private var standardSetupLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            setupHeader(compact: false, showInlineGoalPill: false)

            goalHorizontalStrip

            heroDurationStage(compact: false, wide: false)
                .frame(maxHeight: .infinity)

            startFocusCTAButton(compact: false, includeGoalName: width >= 275)
        }
        .padding(15)
    }

    // Wide two-column layout
    private var wideSetupLayout: some View {
        HStack(spacing: 14) {
            // Left: Hero duration dial + quick presets + start CTA
            VStack(spacing: 10) {
                heroDurationStage(compact: false, wide: true)
                    .frame(maxHeight: .infinity)

                startFocusCTAButton(compact: false, includeGoalName: true)
            }
            .frame(maxWidth: .infinity)

            // Right: Header + 2-column 1-tap goal grid
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(FocusClockState.focus.arcColor)
                            .frame(width: 7, height: 7)
                        Text("专注目标")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(FocusClockPalette.ink)
                    }
                    Spacer(minLength: 4)
                    setupStatusBadge(compact: true)
                }

                wideGoalGrid
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(width: max(154, min(width * 0.43, 212)))
            .padding(11)
            .background(Color.white.opacity(0.34), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
            )
        }
        .padding(14)
    }

    // Compact layout for small widget sizes
    private var compactSetupLayout: some View {
        VStack(alignment: .leading, spacing: 7) {
            setupHeader(compact: true, showInlineGoalPill: true)

            heroDurationStage(compact: true, wide: false)
                .frame(maxHeight: .infinity)

            startFocusCTAButton(compact: true, includeGoalName: false)
        }
        .padding(11)
    }

    private func setupHeader(compact: Bool, showInlineGoalPill: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 5.5) {
                Circle()
                    .fill(FocusClockState.focus.arcColor)
                    .frame(width: compact ? 6.5 : 7.5, height: compact ? 6.5 : 7.5)
                Text("专注时钟")
                    .font(.system(size: compact ? 12.5 : 14, weight: .bold))
                    .foregroundStyle(FocusClockPalette.ink)
            }

            Spacer(minLength: 4)

            if showInlineGoalPill {
                Button {
                    customTagDraft = ""
                    showGoalPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: goalSymbol(for: focusTag))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(FocusClockState.focus.textColor)
                        Text(focusTag)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FocusClockPalette.ink)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(FocusClockPalette.muted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.58), in: Capsule())
                    .overlay(Capsule().stroke(FocusClockPalette.inputBorder.opacity(0.6), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
                    goalPickerPopover
                }
            } else {
                setupStatusBadge(compact: compact)
            }
        }
    }

    @ViewBuilder
    private func setupStatusBadge(compact: Bool) -> some View {
        if todayStats.rounds > 0 {
            HStack(spacing: 3.5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 9, weight: .bold))
                Text(compact ? "\(todayStats.rounds)轮·\(todayStats.energy)格" : "今日 \(todayStats.rounds) 轮 · \(todayStats.energy) 格")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(FocusClockState.focus.textColor)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(FocusClockState.focus.pillBackground, in: Capsule())
        } else if !compact && width >= 255 {
            HStack(spacing: 3.5) {
                Image(systemName: "speaker.slash.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text("静音专注")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(FocusClockPalette.muted)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.45), in: Capsule())
        }
    }

    // 1-Tap Horizontal Goal Chip Strip (Standard mode)
    private var goalHorizontalStrip: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5.5) {
                    ForEach(displayedGoalTags, id: \.self) { tag in
                        let selected = (focusTag == tag)
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                focusService.focusTag = tag
                            }
                            persistPrefs()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: goalSymbol(for: tag))
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(tag)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? FocusClockPalette.chipActiveText : FocusClockPalette.inkSoft)
                            .padding(.horizontal, 9.5)
                            .padding(.vertical, 5)
                            .background(
                                selected ? FocusClockPalette.chipActiveBg : Color.white.opacity(0.44),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    selected ? FocusClockPalette.chipActiveText.opacity(0.75) : Color.white.opacity(0.55),
                                    lineWidth: selected ? 1.2 : 0.9
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollIndicators(.hidden)

            Button {
                customTagDraft = ""
                showGoalPopover.toggle()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(FocusClockPalette.inkSoft)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.52), in: Circle())
                    .overlay(Circle().stroke(FocusClockPalette.inputBorder.opacity(0.55), lineWidth: 0.9))
            }
            .buttonStyle(.plain)
            .help("自定义专注目标")
            .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
                goalPickerPopover
            }
        }
    }

    // 2-Column 1-Tap Goal Grid (Wide mode)
    private var wideGoalGrid: some View {
        let gridTags = Array(displayedGoalTags.prefix(7))
        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(gridTags, id: \.self) { tag in
                let selected = (focusTag == tag)
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        focusService.focusTag = tag
                    }
                    persistPrefs()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: goalSymbol(for: tag))
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(tag)
                            .font(.system(size: 11, weight: selected ? .bold : .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(selected ? FocusClockPalette.chipActiveText : FocusClockPalette.inkSoft)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6.5)
                    .background(
                        selected ? FocusClockPalette.chipActiveBg : Color.white.opacity(0.50),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(
                                selected ? FocusClockPalette.chipActiveText.opacity(0.75) : Color.primary.opacity(0.06),
                                lineWidth: selected ? 1.25 : 0.8
                            )
                    )
                }
                .buttonStyle(.plain)
            }

            Button {
                customTagDraft = ""
                showGoalPopover.toggle()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("自定义")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(FocusClockPalette.muted)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .padding(.vertical, 6.5)
                .background(Color.white.opacity(0.32), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(FocusClockPalette.inputBorder.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showGoalPopover, arrowEdge: .leading) {
                goalPickerPopover
            }
        }
    }

    // Hero Duration Stage: Tactile − / 25:00 / + stepper + 1-tap quick duration pills
    private func heroDurationStage(compact: Bool, wide: Bool) -> some View {
        let presets = compact ? [10, 20, 30, 45] : durationPresets
        let timeFontSize: CGFloat = compact ? 28 : (wide ? 38 : (height >= 290 ? 40 : 34))

        return VStack(spacing: compact ? 7 : 10) {
            Spacer(minLength: 0)

            // Main tactile stepper row
            HStack(spacing: compact ? 10 : 14) {
                durationStepButton(systemName: "minus", disabled: focusMinutes <= 1, compact: compact) {
                    adjustFocusMinutes(by: -5)
                }
                .help("减少 5 分钟")

                if isEditingCustomMinutes {
                    HStack(spacing: 5) {
                        TextField("25", text: $customMinutesInput)
                            .textFieldStyle(.plain)
                            .focused($isCustomMinutesFocused)
                            .font(.system(size: compact ? 20 : 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ink)
                            .multilineTextAlignment(.center)
                            .frame(width: compact ? 52 : 64)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(
                                        isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ctaStart,
                                        lineWidth: 1.5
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
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(FocusClockPalette.muted)

                        Button {
                            commitInlineCustomMinutes()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(
                                    isCustomMinutesInvalid ? FocusClockPalette.muted.opacity(0.5) : FocusClockPalette.ctaStart,
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(isCustomMinutesInvalid)
                    }
                    .frame(minWidth: compact ? 104 : 126)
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
                        VStack(spacing: compact ? 0 : 2) {
                            Text(String(format: "%02d:00", focusMinutes))
                                .font(.system(size: timeFontSize, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FocusClockPalette.ink)
                                .contentTransition(.numericText())
                                .animation(.snappy(duration: 0.22), value: focusMinutes)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            if !compact {
                                Text("点时间自定义 · 1–120 分")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(FocusClockPalette.muted.opacity(0.82))
                            }
                        }
                        .frame(minWidth: compact ? 92 : 126)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("点击输入自定义分钟数 (1–120)")
                }

                durationStepButton(systemName: "plus", disabled: focusMinutes >= 120, compact: compact) {
                    adjustFocusMinutes(by: 5)
                }
                .help("增加 5 分钟")
            }

            if isEditingCustomMinutes && isCustomMinutesInvalid {
                Text("请输入 1 到 120 之间的分钟数")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.inputInvalid)
            }

            // 1-Tap Quick Duration Segmented Pills
            HStack(spacing: 4) {
                ForEach(presets, id: \.self) { mins in
                    let selected = (focusMinutes == mins && !isCustomMinutesInvalid)
                    Button {
                        selectDuration(mins)
                    } label: {
                        Text("\(mins)分")
                            .font(.system(size: compact ? 10.5 : 11.5, weight: selected ? .bold : .semibold, design: .rounded))
                            .foregroundStyle(selected ? FocusClockPalette.chipActiveText : FocusClockPalette.inkSoft.opacity(0.88))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, compact ? 4.5 : 5.5)
                            .background(
                                selected ? FocusClockPalette.chipActiveBg : Color.clear,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    selected ? FocusClockPalette.chipActiveText.opacity(0.55) : Color.clear,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.white.opacity(0.38), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 0.9))

            Spacer(minLength: 0)
        }
        .padding(.horizontal, compact ? 9 : 12)
        .padding(.vertical, compact ? 7 : 10)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.34), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.55), lineWidth: 1)
        )
    }

    private func durationStepButton(
        systemName: String,
        disabled: Bool,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let size: CGFloat = compact ? 28 : 34
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: compact ? 11.5 : 13, weight: .bold))
                .foregroundStyle(disabled ? FocusClockPalette.muted.opacity(0.4) : FocusClockPalette.ink)
                .frame(width: size, height: size)
                .background(Color.white.opacity(disabled ? 0.30 : 0.72), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.75), lineWidth: 1))
                .shadow(color: .black.opacity(disabled ? 0 : 0.06), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func startFocusCTAButton(compact: Bool, includeGoalName: Bool) -> some View {
        let labelText = includeGoalName
            ? "开始专注 · \(focusMinutes) 分钟"
            : "开始 \(focusMinutes) 分钟"

        return Button {
            if isEditingCustomMinutes {
                commitInlineCustomMinutes()
            }
            startSession()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .bold))
                Text(labelText)
                    .font(.system(size: compact ? 12.5 : 13.5, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 8 : 10.5)
            .background(
                LinearGradient(
                    colors: [FocusClockPalette.ctaStart, FocusClockPalette.ctaEnd],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .brightness(isStartButtonHovered ? 0.04 : 0)
            .shadow(color: FocusClockPalette.ctaEnd.opacity(isStartButtonHovered ? 0.36 : 0.26), radius: isStartButtonHovered ? 10 : 7, y: 3)
            .scaleEffect(isStartButtonHovered ? 1.01 : 1.0)
            .animation(.easeOut(duration: 0.16), value: isStartButtonHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isStartButtonHovered = hovering
        }
        .disabled(isEditingCustomMinutes && isCustomMinutesInvalid)
        .opacity((isEditingCustomMinutes && isCustomMinutesInvalid) ? 0.5 : 1)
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

    // MARK: - 2. Active Focus Screen (三态圆环 + 轻触切换 + 实时统计 + 三色进度条 + 底部操控栏)

    private var activeScreen: some View {
        let isWide = width >= 380 && height >= 210
        let isCompact = height < 225 || width < 235

        return TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let elapsedMs = currentElapsedMs()
            let isOvertime = elapsedMs >= targetMs
            let liveSegments = buildLiveSegments(elapsedMs: elapsedMs)
            let totals = FocusSessionService.summarize(segments: liveSegments)
            let clockText = isOvertime
                ? FocusClockEngine.formatOvertime(overtimeMs: elapsedMs - targetMs)
                : FocusClockEngine.formatCountdown(remainingMs: targetMs - elapsedMs)
            let ringDiameter: CGFloat = isWide
                ? max(112, min(width * 0.44, height - 118, 184))
                : max(88, min(width - 48, height - (height >= 285 ? 158 : 114), 178))

            VStack(spacing: isCompact ? 6 : 9) {
                // Top Header: Goal pill with live dot + wall clock
                HStack(spacing: 6) {
                    Button {
                        customTagDraft = ""
                        showGoalPopover.toggle()
                    } label: {
                        HStack(spacing: 5.5) {
                            Circle()
                                .fill(isOvertime ? FocusClockPalette.overtimeArc : currentState.arcColor)
                                .frame(width: 7, height: 7)
                            Text(focusTag)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(FocusClockPalette.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            (isOvertime ? FocusClockPalette.overtimeNoteBg : currentState.pillBackground).opacity(0.9),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                isOvertime ? FocusClockPalette.overtimeArc.opacity(0.32) : currentState.pillBorder,
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
                        goalPickerPopover
                    }

                    Spacer(minLength: 4)

                    if !isWide && !isCompact {
                        Text("有效 \(totals.focusPercent)%")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(FocusClockState.focus.textColor)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(FocusClockState.focus.pillBackground.opacity(0.85), in: Capsule())
                    }

                    companionButton(showTitle: width >= 320)

                    Text(timeline.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(FocusClockPalette.muted)
                }

                // Center Ring + Live Stats Card
                if isWide {
                    HStack(spacing: 14) {
                        focusRingInteractive(
                            segments: liveSegments,
                            elapsedMs: elapsedMs,
                            isOvertime: isOvertime,
                            clockText: clockText,
                            diameter: ringDiameter,
                            compact: false
                        )
                        liveStatsCard(totals: totals, isOvertime: isOvertime)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(maxHeight: .infinity)
                } else if isCompact {
                    HStack(spacing: 10) {
                        focusRingInteractive(
                            segments: liveSegments,
                            elapsedMs: elapsedMs,
                            isOvertime: isOvertime,
                            clockText: clockText,
                            diameter: 68,
                            compact: true
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(clockText)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isOvertime ? FocusClockPalette.overtimeText : FocusClockPalette.ink)
                            HStack(spacing: 5) {
                                Text(isOvertime ? "超时继续" : currentState.label)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(isOvertime ? FocusClockPalette.overtimeNoteText : currentState.textColor)
                                Text("· 有效 \(totals.focusPercent)%")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FocusClockPalette.muted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                    focusRingInteractive(
                        segments: liveSegments,
                        elapsedMs: elapsedMs,
                        isOvertime: isOvertime,
                        clockText: clockText,
                        diameter: ringDiameter,
                        compact: false
                    )
                    Spacer(minLength: 0)

                    if height >= 310 {
                        compactLiveStatsStrip(totals: totals)
                    }
                }

                // Live 3-color horizontal progress bar
                if height >= 260 && width >= 225 {
                    liveThreeColorBar(
                        segments: liveSegments,
                        elapsedMs: elapsedMs,
                        isOvertime: isOvertime,
                        showHintText: width >= 300
                    )
                }

                // Floating bottom control dock
                activeControlDock(isOvertime: isOvertime, compact: isCompact)
            }
            .padding(isCompact ? 11 : 14)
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
                companion.isEnabled ? FocusClockState.focus.pillBackground : Color.white.opacity(0.4),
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

    private func focusRingInteractive(
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isOvertime: Bool,
        clockText: String,
        diameter: CGFloat,
        compact: Bool
    ) -> some View {
        ZStack {
            focusRingCanvas(
                segments: segments,
                elapsedMs: elapsedMs,
                isOvertime: isOvertime,
                compact: compact
            )

            if compact {
                Image(systemName: currentState == .focus ? "flame.fill" : (currentState == .distracted ? "sparkles" : "pause.fill"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isOvertime ? FocusClockPalette.overtimeArc : currentState.arcColor)
            } else {
                VStack(spacing: diameter >= 145 ? 4 : 2) {
                    // State pill badge
                    HStack(spacing: 4) {
                        Circle()
                            .fill(isOvertime ? FocusClockPalette.overtimeArc : currentState.arcColor)
                            .frame(width: 5.5, height: 5.5)
                        Text(isOvertime ? "已达目标" : currentState.label)
                            .font(.system(size: diameter >= 145 ? 10.5 : 9.5, weight: .bold))
                            .foregroundStyle(isOvertime ? FocusClockPalette.overtimeNoteText : currentState.textColor)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(
                        isOvertime ? FocusClockPalette.overtimeNoteBg : currentState.pillBackground,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(
                            isOvertime ? FocusClockPalette.overtimeArc.opacity(0.28) : currentState.pillBorder,
                            lineWidth: 0.9
                        )
                    )

                    Text(clockText)
                        .font(.system(size: max(20, min(diameter * 0.245, 36)), weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isOvertime ? FocusClockPalette.overtimeText : FocusClockPalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if diameter >= 126 {
                        Text(isOvertime ? "点下方结束保存" : "轻触圆环切换")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(FocusClockPalette.muted.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, diameter * 0.14)
            }
        }
        .frame(width: diameter, height: diameter)
        .contentShape(Circle())
        .onTapGesture {
            toggleFocusDistractedQuickly()
        }
        .help("轻触圆环快速切换 专注中 / 走神了")
    }

    private func focusRingCanvas(
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isOvertime: Bool,
        compact: Bool
    ) -> some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = side * 0.428
            let trackW = max(compact ? 4.5 : 6.0, side * 0.041)
            let arcW = max(compact ? 4.2 : 5.6, side * 0.039)
            let glowTint = isOvertime ? FocusClockPalette.overtimeArc : currentState.arcColor

            // Soft inner radial state glow
            let circleRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            let circlePath = Path(ellipseIn: circleRect)
            ctx.fill(
                circlePath,
                with: .radialGradient(
                    Gradient(colors: [glowTint.opacity(0.13), Color.white.opacity(0.02)]),
                    center: center,
                    startRadius: 2,
                    endRadius: r
                )
            )

            // Base circular track
            let trackColor = isOvertime
                ? FocusClockPalette.overtimeTrack
                : Color(red: 0.078, green: 0.208, blue: 0.176, opacity: 0.10)
            ctx.stroke(circlePath, with: .color(trackColor), lineWidth: trackW)

            // 60 watch-face dial ticks at r * 0.892
            if !compact {
                let tickR = r * 0.892
                for i in 0..<60 {
                    let a = (Double(i) / 60.0) * 2.0 * .pi - .pi / 2.0
                    let isMajor = (i % 5 == 0)
                    let dotR: CGFloat = isMajor ? 1.8 : 0.72
                    let pt = CGPoint(x: center.x + CGFloat(cos(a)) * tickR, y: center.y + CGFloat(sin(a)) * tickR)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(Color(red: 0.078, green: 0.208, blue: 0.176, opacity: isMajor ? 0.16 : 0.09))
                    )
                }
            }

            // Multi-color segmented arcs starting at -pi/2
            let denom = max(targetMs, max(1.0, elapsedMs))
            for seg in segments {
                let startFrac = seg.startMs / denom
                let endFrac = seg.endMs / denom
                guard endFrac > startFrac + 0.0005 else { continue }
                let startA = -Double.pi / 2.0 + startFrac * 2.0 * Double.pi
                let endA = -Double.pi / 2.0 + endFrac * 2.0 * Double.pi

                // If segment crosses targetMs into overtime, tint the overtime portion terracotta
                if seg.endMs > targetMs && seg.startMs < targetMs {
                    let splitA = -Double.pi / 2.0 + (targetMs / denom) * 2.0 * Double.pi
                    var preArc = Path()
                    preArc.addArc(center: center, radius: r, startAngle: .radians(startA), endAngle: .radians(splitA), clockwise: false)
                    ctx.stroke(preArc, with: .color(seg.state.arcColor), style: StrokeStyle(lineWidth: arcW, lineCap: .round))

                    var postArc = Path()
                    postArc.addArc(center: center, radius: r, startAngle: .radians(splitA), endAngle: .radians(endA), clockwise: false)
                    ctx.stroke(postArc, with: .color(FocusClockPalette.overtimeArc), style: StrokeStyle(lineWidth: arcW, lineCap: .round))
                } else {
                    var arc = Path()
                    arc.addArc(center: center, radius: r, startAngle: .radians(startA), endAngle: .radians(endA), clockwise: false)
                    let segColor = (seg.startMs >= targetMs) ? FocusClockPalette.overtimeArc : seg.state.arcColor
                    ctx.stroke(arc, with: .color(segColor), style: StrokeStyle(lineWidth: arcW, lineCap: .round))
                }
            }

            // 3-layer glowing leading knob at headA
            if !compact && elapsedMs > 120 {
                let headFrac = min(1.0, elapsedMs / max(1.0, targetMs))
                let headA = headFrac * 2.0 * Double.pi - Double.pi / 2.0
                let kx = center.x + CGFloat(cos(headA)) * r
                let ky = center.y + CGFloat(sin(headA)) * r
                let knobTint = isOvertime ? FocusClockPalette.overtimeArc : currentState.arcColor

                let outerR = arcW * 1.05
                let midR = arcW * 0.74
                let innerR = arcW * 0.36
                ctx.fill(Path(ellipseIn: CGRect(x: kx - outerR, y: ky - outerR, width: outerR * 2, height: outerR * 2)), with: .color(Color.white.opacity(0.45)))
                ctx.fill(Path(ellipseIn: CGRect(x: kx - midR, y: ky - midR, width: midR * 2, height: midR * 2)), with: .color(knobTint))
                ctx.fill(Path(ellipseIn: CGRect(x: kx - innerR, y: ky - innerR, width: innerR * 2, height: innerR * 2)), with: .color(.white))
            }
        }
    }

    private func liveStatsCard(totals: FocusSessionTotals, isOvertime: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本轮实时状态")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(FocusClockPalette.muted)
                Spacer()
                Text("\(totals.focusPercent)%")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(FocusClockState.focus.textColor)
            }

            statMetricRow(
                state: .focus,
                label: "有效专注",
                value: FocusClockEngine.formatDurationMMSS(totals.focusMs)
            )
            statMetricRow(
                state: .distracted,
                label: "走神了",
                value: FocusClockEngine.formatDurationMMSS(totals.distractedMs)
            )
            statMetricRow(
                state: .interrupted,
                label: "等一下",
                value: FocusClockEngine.formatDurationMMSS(totals.interruptedMs)
            )

            if isOvertime {
                Text("已达成目标时长，可随时点「结束并保存」进入复盘")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.overtimeNoteText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(FocusClockPalette.overtimeNoteBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(11)
        .background(Color.white.opacity(0.46), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.white.opacity(0.55), lineWidth: 1)
        )
    }

    private func statMetricRow(state: FocusClockState, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.arcColor)
                .frame(width: 6.5, height: 6.5)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(FocusClockPalette.inkSoft)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(state.textColor)
        }
    }

    private func compactLiveStatsStrip(totals: FocusSessionTotals) -> some View {
        HStack(spacing: 8) {
            compactStatPill(state: .focus, text: FocusClockEngine.formatDurationMMSS(totals.focusMs))
            compactStatPill(state: .distracted, text: FocusClockEngine.formatDurationMMSS(totals.distractedMs))
            compactStatPill(state: .interrupted, text: FocusClockEngine.formatDurationMMSS(totals.interruptedMs))
        }
    }

    private func compactStatPill(state: FocusClockState, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(state.arcColor).frame(width: 5.5, height: 5.5)
            Text(text)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(state.textColor)
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3.5)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.45), in: Capsule())
    }

    private func liveThreeColorBar(
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isOvertime: Bool,
        showHintText: Bool
    ) -> some View {
        let denom = max(targetMs, max(1.0, elapsedMs))
        return VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(red: 0.078, green: 0.208, blue: 0.176, opacity: 0.09))

                    HStack(spacing: 0) {
                        ForEach(segments) { seg in
                            let frac = max(0, seg.durationMs / denom)
                            let segW = geo.size.width * frac
                            if segW > 0.4 {
                                Rectangle()
                                    .fill(seg.startMs >= targetMs ? FocusClockPalette.overtimeArc : seg.state.arcColor)
                                    .frame(width: segW)
                            }
                        }
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 9)

            HStack {
                Text("00:00")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FocusClockPalette.muted)
                Spacer(minLength: 4)
                if showHintText {
                    Text(isOvertime ? "已超时，继续专注中" : "轻触圆环快速切换 专注中 / 走神了")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(FocusClockPalette.muted.opacity(0.85))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                Text(String(format: "%02d:00", focusMinutes))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FocusClockPalette.muted)
            }
        }
    }

    private func activeControlDock(isOvertime: Bool, compact: Bool) -> some View {
        let showShortStateLabels = width < 320

        return HStack(spacing: compact ? 5 : 6) {
            // 3-state selector pills
            HStack(spacing: 4) {
                ForEach(FocusClockState.allCases, id: \.self) { st in
                    let active = (currentState == st)
                    Button {
                        switchFocusState(to: st)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(st.arcColor)
                                .frame(width: 6, height: 6)
                            Text(showShortStateLabels ? st.shortLabel : st.label)
                                .font(.system(size: compact ? 10.5 : 11, weight: .bold))
                                .foregroundStyle(active ? st.textColor : FocusClockPalette.inkSoft.opacity(0.82))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, compact ? 6.5 : 8.5)
                        .padding(.vertical, compact ? 5.5 : 6.5)
                        .background(
                            active ? st.pillBackground : Color.white.opacity(0.36),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                active ? st.pillBorder : Color.primary.opacity(0.08),
                                lineWidth: active ? 1.25 : 0.8
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 2)

            // Finish round / Save CTA
            Button {
                finishSessionAndReview()
            } label: {
                Text(isOvertime ? "结束并保存" : (width < 275 ? "结束" : "结束本轮"))
                    .font(.system(size: compact ? 10.5 : 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, compact ? 9 : 11)
                    .padding(.vertical, compact ? 5.5 : 6.5)
                    .background(
                        isOvertime ? FocusClockPalette.overtimeText : FocusClockPalette.ctaEnd,
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .help("结束本轮并查看专注复盘")

            // Reset button
            Button {
                abortAndResetToSetup()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(FocusClockPalette.muted)
                    .frame(width: compact ? 26 : 28, height: compact ? 26 : 28)
                    .background(Color.white.opacity(0.45), in: Circle())
            }
            .buttonStyle(.plain)
            .help("放弃本轮并返回设置")
        }
    }

    // MARK: - 3. Review Screen (彩虹复盘条 + 点击分片解读 + 能量格 + 再来一轮)

    private var reviewScreen: some View {
        let isTiny = height < 148 || width < 225
        let isCompact = height < 210 || width < 285
        let showPraise = height >= 245 && width >= 285
        let showLegend = height >= 148
        let showMetricSub = height >= 148
        let outerPadH: CGFloat = isTiny ? 9 : (isCompact ? 11 : 15)
        let outerPadV: CGFloat = isTiny ? 7 : (isCompact ? 9 : 13)
        let vSpacing: CGFloat = isTiny ? 4 : (isCompact ? 5 : 9)

        return Group {
            if let record = lastRecord {
                let inspected = record.segments.first(where: { $0.id == selectedSegmentId })
                VStack(alignment: .leading, spacing: vSpacing) {
                    // Celebration header
                    HStack(spacing: 6) {
                        if isCompact {
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text("本轮完成")
                                    .font(.system(size: isTiny ? 12 : 13, weight: .bold))
                                    .foregroundStyle(FocusClockPalette.ink)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text("· \(record.goal)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FocusClockPalette.muted)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        } else {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("本轮完成！")
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(FocusClockPalette.ink)
                                Text("目标：\(record.goal)")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(FocusClockPalette.muted)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }

                        HStack(spacing: 3) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: isCompact ? 9.5 : 10, weight: .bold))
                            Text("+\(record.energyCells) 格能量")
                                .font(.system(size: isCompact ? 10 : 11, weight: .bold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(FocusClockState.focus.textColor)
                        .padding(.horizontal, isCompact ? 7 : 9)
                        .padding(.vertical, isCompact ? 2.5 : 4)
                        .background(FocusClockState.focus.pillBackground, in: Capsule())
                        .overlay(Capsule().stroke(FocusClockState.focus.pillBorder, lineWidth: 1))
                    }

                    // Interactive 3-color rainbow segment bar
                    VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                        GeometryReader { geo in
                            let total = max(1.0, record.totals.totalMs)
                            let barH: CGFloat = isCompact ? 10 : 14
                            HStack(spacing: 1.5) {
                                ForEach(record.segments) { seg in
                                    let segW = max(5, geo.size.width * (seg.durationMs / total))
                                    let isSelected = (seg.id == selectedSegmentId)
                                    Button {
                                        selectedSegmentId = (selectedSegmentId == seg.id) ? nil : seg.id
                                    } label: {
                                        RoundedRectangle(cornerRadius: isCompact ? 3 : 4, style: .continuous)
                                            .fill(seg.state.rainbowColor)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: isCompact ? 3 : 4, style: .continuous)
                                                    .stroke(isSelected ? FocusClockPalette.ink : Color.clear, lineWidth: 1.5)
                                            )
                                            .frame(width: segW, height: isSelected ? barH + 2 : barH)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                        .frame(height: isCompact ? 12 : 17)

                        if showLegend {
                            if let seg = inspected {
                                let minuteIndex = max(1, Int(floor(seg.startMs / 60_000.0)) + 1)
                                Text("第 \(minuteIndex) 分钟左右：\(seg.state.label)（持续 \(FocusClockEngine.formatDurationChinese(seg.durationMs))）")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(seg.state.textColor)
                                    .lineLimit(1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(seg.state.pillBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            } else {
                                HStack(spacing: isCompact ? 8 : 10) {
                                    rainbowLegendDot(state: .focus)
                                    rainbowLegendDot(state: .distracted)
                                    rainbowLegendDot(state: .interrupted)
                                    Spacer(minLength: 0)
                                    if width >= 290 {
                                        Text("点击色块看详情")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(FocusClockPalette.muted)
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
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FocusClockPalette.inkSoft)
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
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: isCompact ? 10 : 11, weight: .bold))
                                }
                                Text(isTiny ? "重来" : "再来一轮")
                                    .font(.system(size: isCompact ? 11 : 12, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, isCompact ? 8 : 12)
                            .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                            .frame(maxWidth: .infinity)
                            .background(
                                LinearGradient(
                                    colors: [FocusClockPalette.ctaStart, FocusClockPalette.ctaEnd],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)

                        if let onOpenLittleForest {
                            Button {
                                onOpenLittleForest()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "tree.fill")
                                        .font(.system(size: isCompact ? 10 : 11, weight: .bold))
                                    Text(isTiny ? "小森林" : "去小森林")
                                        .font(.system(size: isCompact ? 11 : 11.5, weight: .bold))
                                        .lineLimit(1)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(FocusClockState.focus.textColor)
                                .padding(.horizontal, isTiny ? 7 : (isCompact ? 9 : 11))
                                .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                                .background(FocusClockState.focus.pillBackground, in: Capsule())
                                .overlay(Capsule().stroke(FocusClockState.focus.pillBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            focusService.screen = .setup
                        } label: {
                            Text("返回")
                                .font(.system(size: isCompact ? 11 : 11.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(FocusClockPalette.inkSoft)
                                .padding(.horizontal, isTiny ? 7 : (isCompact ? 9 : 11))
                                .padding(.vertical, isTiny ? 5 : (isCompact ? 6 : 8))
                                .background(Color.white.opacity(0.50), in: Capsule())
                                .overlay(Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1))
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
            Circle().fill(state.rainbowColor).frame(width: 6, height: 6)
            Text(state.label)
                .font(.system(size: 10, weight: .semibold))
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
                .font(.system(size: compact ? 9.5 : 10, weight: .semibold))
                .foregroundStyle(FocusClockPalette.muted)
                .lineLimit(1)
            Text(value)
                .font(.system(size: compact ? 12.5 : 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let sub {
                Text(sub)
                    .font(.system(size: compact ? 9 : 9.5, weight: .medium))
                    .foregroundStyle(FocusClockPalette.muted.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 4.5 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.46), in: RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous))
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
                .background(FocusClockPalette.ctaStart, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        onPersistPreferences("focus-clock", focusService.focusMinutes, initialShortBreakMinutes, initialLongBreakMinutes, focusService.focusTag)
    }
}
