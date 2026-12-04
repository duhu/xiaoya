import AppKit
import Combine
import SwiftUI

// MARK: - Responsive Native Liquid Glass Clock Widget (Digital / Flip / Swiss-Braun Analog)

struct NativeGlassClockWidget: View {
    let now: Date
    let accent: Color
    let clockStyle: String // "digital" | "flip" | "analog"
    let surface: String    // "glass" | "clear"
    let showSeconds: Bool
    let width: CGFloat
    let height: CGFloat
    let onUpdateSettings: ((_ clockStyle: String, _ surface: String, _ showSeconds: Bool) -> Void)?

    @State private var isHovered = false
    @State private var showStylePopover = false

    init(
        now: Date,
        accent: Color,
        clockStyle: String,
        surface: String,
        showSeconds: Bool = false,
        width: CGFloat,
        height: CGFloat,
        onUpdateSettings: ((_ clockStyle: String, _ surface: String, _ showSeconds: Bool) -> Void)? = nil
    ) {
        self.now = now
        self.accent = accent
        self.clockStyle = clockStyle
        self.surface = surface
        self.showSeconds = showSeconds
        self.width = width
        self.height = height
        self.onUpdateSettings = onUpdateSettings
    }

    private var isClear: Bool { surface == "clear" }

    var body: some View {
        let base = ZStack(alignment: .topTrailing) {
            Group {
                switch clockStyle {
                case "analog":
                    analogFace
                case "flip":
                    flipFace
                default:
                    digitalFace
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if onUpdateSettings != nil {
                Button {
                    showStylePopover.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isClear ? Color.white.opacity(0.92) : .secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            (isClear ? Color.black.opacity(0.28) : Color.primary.opacity(0.08)),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .padding(10)
                .opacity(isHovered || showStylePopover ? 1 : 0)
                .animation(.easeInOut(duration: 0.16), value: isHovered || showStylePopover)
                .popover(isPresented: $showStylePopover, arrowEdge: .bottom) {
                    clockStylePopover
                }
                .help("时钟样式设置")
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }

        if isClear {
            base.shadow(color: .black.opacity(0.26), radius: 10, y: 3)
        } else {
            base.xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    // MARK: 1. StandBy / Cadran Editorial Digital Face

    private var digitalFace: some View {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let hh = String(format: "%02d", comps.hour ?? 0)
        let mm = String(format: "%02d", comps.minute ?? 0)
        let ss = String(format: "%02d", comps.second ?? 0)
        let colonOpacity = ((comps.second ?? 0) % 2 == 0) ? 0.92 : 0.34
        let isCompact = height < 140 || width < 215
        let timeFontSize = max(30, min(width * (showSeconds ? 0.19 : 0.235), height * (isCompact ? 0.48 : 0.38), 86))
        let primaryColor: Color = isClear ? .white : .primary
        let secondaryColor: Color = isClear ? Color.white.opacity(0.82) : .secondary

        return VStack(alignment: .leading, spacing: isCompact ? 4 : 8) {
            if !isCompact {
                HStack(spacing: 6) {
                    Image(systemName: periodSymbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isClear ? Color.white.opacity(0.9) : accent)
                    Text(greetingText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                    Spacer(minLength: 20)
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(hh)
                    .font(.system(size: timeFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.25), value: hh)
                Text(":")
                    .font(.system(size: timeFontSize * 0.92, weight: .bold, design: .rounded))
                    .opacity(colonOpacity)
                    .animation(.easeInOut(duration: 0.35), value: colonOpacity)
                    .offset(y: -timeFontSize * 0.05)
                Text(mm)
                    .font(.system(size: timeFontSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.25), value: mm)

                if showSeconds {
                    Text(ss)
                        .font(.system(size: max(13, timeFontSize * 0.34), weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(secondaryColor)
                        .padding(.leading, 4)
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(primaryColor)
            .lineLimit(1)
            .minimumScaleFactor(0.6)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(now.formatted(.dateTime.month().day().weekday(.wide)))
                        .font(.system(size: isCompact ? 11 : 12.5, weight: .medium))
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !isCompact && width >= 220 {
                        Text("\(Int(dayProgress * 100))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(secondaryColor.opacity(0.75))
                    }
                }

                if !isCompact {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(isClear ? Color.white.opacity(0.22) : Color.primary.opacity(0.09))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [accent.opacity(0.75), accent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, g.size.width * dayProgress))
                        }
                    }
                    .frame(height: 3.5)
                }
            }
        }
        .padding(isCompact ? 14 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 2. Liquid Glass Split-Flap Flip Clock Face

    private var flipFace: some View {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let hh = String(format: "%02d", comps.hour ?? 0)
        let mm = String(format: "%02d", comps.minute ?? 0)
        let ss = String(format: "%02d", comps.second ?? 0)
        let isCompact = height < 145 || width < 220
        let tileH = max(56, min(height - (isCompact ? 34 : 54), (width - 42) * 0.48, 128))
        let tileW = max(58, min((width - (showSeconds ? 76 : 44)) * 0.5, tileH * 1.12))
        let digitSize = max(26, min(tileH * 0.62, tileW * 0.58))
        let secondaryColor: Color = isClear ? Color.white.opacity(0.84) : .secondary

        return VStack(spacing: isCompact ? 6 : 10) {
            HStack(spacing: isCompact ? 7 : 10) {
                flipTile(text: hh, width: tileW, height: tileH, fontSize: digitSize)
                flipTile(text: mm, width: tileW, height: tileH, fontSize: digitSize)
                if showSeconds && width >= 220 {
                    flipTile(
                        text: ss,
                        width: max(32, tileW * 0.44),
                        height: max(36, tileH * 0.52),
                        fontSize: max(14, digitSize * 0.44)
                    )
                }
            }

            HStack(spacing: 6) {
                Text(now.formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.system(size: isCompact ? 10.5 : 12, weight: .semibold))
                    .foregroundStyle(secondaryColor)
                if !isCompact {
                    Text("·")
                        .foregroundStyle(secondaryColor.opacity(0.6))
                    Text(greetingText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                }
            }
        }
        .padding(isCompact ? 10 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func flipTile(text: String, width: CGFloat, height: CGFloat, fontSize: CGFloat) -> some View {
        let radius = max(10, height * 0.17)
        let topFill = isClear ? Color.black.opacity(0.36) : Color.primary.opacity(0.085)
        let botFill = isClear ? Color.black.opacity(0.46) : Color.primary.opacity(0.125)
        let border = isClear ? Color.white.opacity(0.24) : Color.white.opacity(0.45)

        return ZStack {
            VStack(spacing: 0) {
                Rectangle().fill(topFill)
                Rectangle().fill(botFill)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 5, y: 2)

            Text(text)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isClear ? .white : .primary)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.34, dampingFraction: 0.78), value: text)

            // Mechanical split-flap center hinge line & side pins
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(isClear ? Color.white.opacity(0.35) : Color.primary.opacity(0.22))
                    .frame(width: 3, height: 8)
                Rectangle()
                    .fill(Color.black.opacity(isClear ? 0.42 : 0.16))
                    .frame(height: 1.4)
                RoundedRectangle(cornerRadius: 1)
                    .fill(isClear ? Color.white.opacity(0.35) : Color.primary.opacity(0.22))
                    .frame(width: 3, height: 8)
            }
            .padding(.horizontal, 2)
        }
        .frame(width: width, height: height)
    }

    // MARK: 3. Swiss Railway / Braun Minimalist Analog Face (30fps Sweeping Second Hand)

    private var analogFace: some View {
        let dialSize = max(78, min(width - (width >= 245 ? 116 : 26), height - 24))
        let showSideColumn = width >= 245

        return TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let liveDate = timeline.date
            let cal = Calendar.current
            let comps = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: liveDate)
            let sec = Double(comps.second ?? 0) + Double(comps.nanosecond ?? 0) / 1_000_000_000.0
            let minVal = Double(comps.minute ?? 0) + sec / 60.0
            let hourVal = Double((comps.hour ?? 0) % 12) + minVal / 60.0

            HStack(spacing: 16) {
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = min(size.width, size.height) / 2 - 4
                    let ink: Color = isClear ? .white : .primary

                    // Subtle recessed dial face & outer ring
                    let faceCircle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                    context.fill(
                        faceCircle,
                        with: .color(isClear ? Color.black.opacity(0.24) : Color.primary.opacity(0.04))
                    )
                    context.stroke(faceCircle, with: .color(ink.opacity(0.22)), lineWidth: 1.3)

                    // 60 minute ticks + 12 bold hour markers
                    for i in 0..<60 {
                        let angle = (Double(i) / 60.0) * 2.0 * .pi - .pi / 2.0
                        let isHour = (i % 5 == 0)
                        let isQuarter = (i % 15 == 0)
                        let tickLen: CGFloat = isQuarter ? radius * 0.14 : (isHour ? radius * 0.10 : radius * 0.045)
                        let outerR = radius - 3
                        let innerR = outerR - tickLen
                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * innerR, y: center.y + CGFloat(sin(angle)) * innerR))
                        tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * outerR, y: center.y + CGFloat(sin(angle)) * outerR))
                        context.stroke(
                            tick,
                            with: .color(ink.opacity(isQuarter ? 0.90 : (isHour ? 0.68 : 0.24))),
                            style: StrokeStyle(lineWidth: isQuarter ? 2.2 : (isHour ? 1.5 : 0.9), lineCap: .round)
                        )
                    }

                    // Subtle cardinal numerals on larger dials
                    if radius >= 50 {
                        let numR = radius * 0.72
                        let font = Font.system(size: max(9, radius * 0.17), weight: .semibold, design: .rounded)
                        for (label, idx) in [("12", 0), ("3", 3), ("6", 6), ("9", 9)] {
                            let angle = (Double(idx) / 12.0) * 2.0 * .pi - .pi / 2.0
                            let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * numR, y: center.y + CGFloat(sin(angle)) * numR)
                            context.draw(Text(label).font(font).foregroundStyle(ink.opacity(0.55)), at: pt)
                        }
                    }

                    // Hour hand
                    let hourAngle = (hourVal / 12.0) * 2.0 * .pi - .pi / 2.0
                    var hourHand = Path()
                    hourHand.move(to: CGPoint(x: center.x - CGFloat(cos(hourAngle)) * radius * 0.12, y: center.y - CGFloat(sin(hourAngle)) * radius * 0.12))
                    hourHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(hourAngle)) * radius * 0.50, y: center.y + CGFloat(sin(hourAngle)) * radius * 0.50))
                    context.stroke(hourHand, with: .color(ink), style: StrokeStyle(lineWidth: max(2.8, radius * 0.068), lineCap: .round))

                    // Minute hand
                    let minAngle = (minVal / 60.0) * 2.0 * .pi - .pi / 2.0
                    var minHand = Path()
                    minHand.move(to: CGPoint(x: center.x - CGFloat(cos(minAngle)) * radius * 0.15, y: center.y - CGFloat(sin(minAngle)) * radius * 0.15))
                    minHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(minAngle)) * radius * 0.74, y: center.y + CGFloat(sin(minAngle)) * radius * 0.74))
                    context.stroke(minHand, with: .color(ink.opacity(0.92)), style: StrokeStyle(lineWidth: max(2.0, radius * 0.046), lineCap: .round))

                    // Signature Swiss Railway / Braun sweeping second hand with lollipop tip
                    let secAngle = (sec / 60.0) * 2.0 * .pi - .pi / 2.0
                    var secHand = Path()
                    secHand.move(to: CGPoint(x: center.x - CGFloat(cos(secAngle)) * radius * 0.22, y: center.y - CGFloat(sin(secAngle)) * radius * 0.22))
                    secHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(secAngle)) * radius * 0.80, y: center.y + CGFloat(sin(secAngle)) * radius * 0.80))
                    context.stroke(secHand, with: .color(accent), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

                    let tipPt = CGPoint(x: center.x + CGFloat(cos(secAngle)) * radius * 0.66, y: center.y + CGFloat(sin(secAngle)) * radius * 0.66)
                    let lollipopR = max(2.2, radius * 0.055)
                    context.fill(
                        Path(ellipseIn: CGRect(x: tipPt.x - lollipopR, y: tipPt.y - lollipopR, width: lollipopR * 2, height: lollipopR * 2)),
                        with: .color(accent)
                    )

                    // Center jewel cap
                    let capR: CGFloat = 3.6
                    context.fill(Path(ellipseIn: CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)), with: .color(accent))
                    context.fill(Path(ellipseIn: CGRect(x: center.x - 1.4, y: center.y - 1.4, width: 2.8, height: 2.8)), with: .color(.white))
                }
                .frame(width: dialSize, height: dialSize)

                if showSideColumn {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: periodSymbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isClear ? Color.white.opacity(0.9) : accent)
                            Text(greetingText)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                                .lineLimit(1)
                        }

                        Text(liveDate.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(isClear ? .white : .primary)
                            .monospacedDigit()

                        Text(liveDate.formatted(.dateTime.month().day().weekday(.abbreviated)))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isClear ? Color.white.opacity(0.82) : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(14)
        }
    }

    private var clockStylePopover: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("时钟外观")
                .font(.system(size: 12.5, weight: .bold))

            VStack(alignment: .leading, spacing: 6) {
                Text("表盘样式")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    styleChip("极简数字", active: clockStyle == "digital") {
                        onUpdateSettings?("digital", surface, showSeconds)
                    }
                    styleChip("翻页钟", active: clockStyle == "flip") {
                        onUpdateSettings?("flip", surface, showSeconds)
                    }
                    styleChip("机械表盘", active: clockStyle == "analog") {
                        onUpdateSettings?("analog", surface, showSeconds)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("材质质感")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    styleChip("液态玻璃", active: surface != "clear") {
                        onUpdateSettings?(clockStyle, "glass", showSeconds)
                    }
                    styleChip("悬浮透明", active: surface == "clear") {
                        onUpdateSettings?(clockStyle, "clear", showSeconds)
                    }
                }
            }

            if clockStyle != "analog" {
                Toggle(isOn: Binding(
                    get: { showSeconds },
                    set: { next in onUpdateSettings?(clockStyle, surface, next) }
                )) {
                    Text("显示秒数")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
        .padding(13)
        .frame(width: 224)
    }

    private func styleChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(active ? accent.opacity(0.22) : Color.primary.opacity(0.07), in: Capsule())
            .overlay(Capsule().stroke(active ? accent : Color.clear, lineWidth: 1.2))
    }

    private var dayProgress: Double {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: now)
        let mins = Double((comps.hour ?? 0) * 60 + (comps.minute ?? 0))
        return min(1.0, max(0.02, mins / 1440.0))
    }

    private var periodSymbol: String {
        let hour = Calendar.current.component(.hour, from: now)
        switch hour {
        case 5..<11: return "sunrise.fill"
        case 11..<17: return "sun.max.fill"
        case 17..<20: return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: now)
        switch hour {
        case 5..<12: return "早安，开启专注"
        case 12..<14: return "午间小憩护眼"
        case 14..<18: return "下午保持节奏"
        default: return "晚上轻松收尾"
        }
    }
}

// MARK: - Mature Mac Pomodoro & Focus Timer Widget (Session / Flow / FocusKit Inspired)

private enum PomodoroPhase: Equatable {
    case focus
    case shortBreak
    case longBreak

    var title: String {
        switch self {
        case .focus: return "专注中"
        case .shortBreak: return "短休放松"
        case .longBreak: return "长休充电"
        }
    }

    var idleTitle: String {
        switch self {
        case .focus: return "准备专注"
        case .shortBreak: return "准备短休"
        case .longBreak: return "准备长休"
        }
    }

    var isBreak: Bool { self != .focus }
}

private enum DailyPomodoroCounter {
    private static let dateKey = "xiaoya.nativePomodoro.date"
    private static let countKey = "xiaoya.nativePomodoro.count"

    static func todayCount() -> Int {
        let today = currentKey()
        guard UserDefaults.standard.string(forKey: dateKey) == today else { return 0 }
        return UserDefaults.standard.integer(forKey: countKey)
    }

    @discardableResult
    static func increment() -> Int {
        let today = currentKey()
        let next = (UserDefaults.standard.string(forKey: dateKey) == today
                    ? UserDefaults.standard.integer(forKey: countKey) : 0) + 1
        UserDefaults.standard.set(today, forKey: dateKey)
        UserDefaults.standard.set(next, forKey: countKey)
        return next
    }

    private static func currentKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

struct NativeGlassTimerWidget: View {
    let accent: Color
    let initialMode: String
    let initialMinutes: Int
    let initialShortBreakMinutes: Int
    let initialLongBreakMinutes: Int
    let initialFocusTag: String
    let width: CGFloat
    let height: CGFloat
    let onPersistPreferences: (String, Int, Int, Int, String) -> Void
    let onFocusStateChanged: ((Bool, String) -> Void)?
    let onFocusCompleted: ((String, Int) -> Void)?
    let onBreakStarted: ((Int) -> Void)?

    @State private var mode: String // "pomodoro" | "countdown" | "stopwatch"
    @State private var phase: PomodoroPhase = .focus
    @State private var focusMinutes: Int
    @State private var shortBreakMinutes: Int
    @State private var longBreakMinutes: Int
    @State private var focusTag: String
    @State private var autoStartBreak: Bool = false
    @State private var soundEnabled: Bool = true

    @State private var remainingSec: Int
    @State private var elapsedSec: Int = 0
    @State private var overtimeSec: Int = 0
    @State private var isRunning = false
    @State private var isOvertime = false
    @State private var cycleCompletedCount: Int = 0 // 0...4 within current cycle
    @State private var todayCompletedCount: Int = DailyPomodoroCounter.todayCount()

    @State private var showSettingsPopover = false
    @State private var showTagPopover = false

    private let cyclesBeforeLongBreak = 4
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let countdownPresets = [5, 10, 15, 25, 45]
    private let tagPresets = ["专注学习", "语文", "数学", "英语", "阅读", "作业"]

    init(
        accent: Color,
        initialMode: String,
        initialMinutes: Int,
        initialShortBreakMinutes: Int = 5,
        initialLongBreakMinutes: Int = 15,
        initialFocusTag: String = "专注学习",
        width: CGFloat,
        height: CGFloat,
        onPersistPreferences: @escaping (String, Int, Int, Int, String) -> Void,
        onFocusStateChanged: ((Bool, String) -> Void)? = nil,
        onFocusCompleted: ((String, Int) -> Void)? = nil,
        onBreakStarted: ((Int) -> Void)? = nil
    ) {
        self.accent = accent
        self.initialMode = initialMode
        let clampedFocus = max(1, min(120, initialMinutes))
        let clampedShort = max(1, min(30, initialShortBreakMinutes))
        let clampedLong = max(5, min(45, initialLongBreakMinutes))
        self.initialMinutes = clampedFocus
        self.initialShortBreakMinutes = clampedShort
        self.initialLongBreakMinutes = clampedLong
        self.initialFocusTag = initialFocusTag
        self.width = width
        self.height = height
        self.onPersistPreferences = onPersistPreferences
        self.onFocusStateChanged = onFocusStateChanged
        self.onFocusCompleted = onFocusCompleted
        self.onBreakStarted = onBreakStarted

        let normalizedMode: String = (initialMode == "countdown" || initialMode == "stopwatch") ? initialMode : "pomodoro"
        _mode = State(initialValue: normalizedMode)
        _focusMinutes = State(initialValue: clampedFocus)
        _shortBreakMinutes = State(initialValue: clampedShort)
        _longBreakMinutes = State(initialValue: clampedLong)
        _focusTag = State(initialValue: initialFocusTag.isEmpty ? "专注学习" : initialFocusTag)
        _remainingSec = State(initialValue: clampedFocus * 60)
    }

    private var isPomodoro: Bool { mode == "pomodoro" }
    private var isStopwatch: Bool { mode == "stopwatch" }

    private var currentPhaseTotalSec: Int {
        guard isPomodoro else { return max(1, focusMinutes * 60) }
        switch phase {
        case .focus: return max(1, focusMinutes * 60)
        case .shortBreak: return max(1, shortBreakMinutes * 60)
        case .longBreak: return max(1, longBreakMinutes * 60)
        }
    }

    private var phaseTint: Color {
        if isOvertime { return Color(red: 0.90, green: 0.45, blue: 0.16) }
        if isPomodoro && phase == .shortBreak { return Color(red: 0.08, green: 0.56, blue: 0.72) }
        if isPomodoro && phase == .longBreak { return Color(red: 0.25, green: 0.46, blue: 0.78) }
        return accent
    }

    var body: some View {
        let total = currentPhaseTotalSec
        let progress: Double = {
            if isStopwatch { return Double(elapsedSec % 60) / 60.0 }
            if isOvertime { return 1.0 }
            return Double(max(0, total - remainingSec)) / Double(total)
        }()
        let displaySec = isStopwatch ? elapsedSec : (isOvertime ? overtimeSec : remainingSec)
        let isCompact = height < 215 || width < 225
        let ringDiameter = max(84, min(width - 52, height - 118, 172))

        VStack(spacing: isCompact ? 7 : 10) {
            // Top bar: Goal/Phase pill + Cycle Dots + Settings gear
            HStack(spacing: 6) {
                if isPomodoro {
                    Button {
                        showTagPopover.toggle()
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(phaseTint)
                                .frame(width: 6.5, height: 6.5)
                            Text(phase.isBreak ? phase.title : focusTag)
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(phaseTint.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showTagPopover, arrowEdge: .bottom) {
                        focusTagPopover
                    }
                } else {
                    Text(isStopwatch ? "正计时" : "倒计时")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(phaseTint.opacity(0.14), in: Capsule())
                }

                Spacer(minLength: 4)

                if isPomodoro && width >= 225 {
                    pomodoroCycleDots
                }

                Button {
                    showSettingsPopover.toggle()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showSettingsPopover, arrowEdge: .bottom) {
                    timerSettingsPopover
                }
                .help("计时器模式与番茄钟设置")
            }

            // Center visual: Precision 60-tick radial dial or compact horizontal layout
            if isCompact {
                HStack(spacing: 12) {
                    ZStack {
                        precisionDialCanvas(progress: progress, tint: phaseTint, diameter: 56, compact: true)
                        Image(systemName: isOvertime ? "checkmark" : (phase.isBreak ? "cup.and.saucer.fill" : "flame.fill"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(phaseTint)
                    }
                    .frame(width: 56, height: 56)

                    VStack(alignment: .leading, spacing: 2) {
                        Text((isOvertime ? "+" : "") + formatClock(displaySec))
                            .font(.system(size: max(22, min(width * 0.14, 32)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isOvertime ? phaseTint : .primary)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                        Text(subtitleText)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Spacer(minLength: 0)
                ZStack {
                    precisionDialCanvas(progress: progress, tint: phaseTint, diameter: ringDiameter, compact: false)

                    VStack(spacing: 3) {
                        Text((isOvertime ? "+" : "") + formatClock(displaySec))
                            .font(.system(size: max(22, min(ringDiameter * 0.25, 38)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isOvertime ? phaseTint : .primary)
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.2), value: displaySec)

                        Text(subtitleText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isOvertime ? phaseTint : .secondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: ringDiameter, height: ringDiameter)
                Spacer(minLength: 0)
            }

            // Quick preset or +5m extension bar (only when there's vertical breathing room)
            if !isStopwatch && height >= 255 && width >= 225 {
                if isRunning || isOvertime || remainingSec < total {
                    HStack(spacing: 6) {
                        quickMiniChip("+1分") { extendCurrent(byMinutes: 1) }
                        quickMiniChip("+5分") { extendCurrent(byMinutes: 5) }
                        if isPomodoro && phase.isBreak {
                            quickMiniChip("跳过休息") { switchToNextPhase(autoRun: false) }
                        }
                    }
                } else if !isPomodoro {
                    HStack(spacing: 4) {
                        ForEach(countdownPresets, id: \.self) { mins in
                            Button("\(mins)分") {
                                focusMinutes = mins
                                remainingSec = mins * 60
                                isRunning = false
                                isOvertime = false
                                overtimeSec = 0
                                persistPrefs()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3.5)
                            .background(
                                focusMinutes == mins ? phaseTint.opacity(0.22) : Color.primary.opacity(0.07),
                                in: Capsule()
                            )
                        }
                    }
                }
            }

            // Bottom Action Bar
            HStack(spacing: 8) {
                if isOvertime && isPomodoro && !phase.isBreak {
                    Button {
                        beginScheduledBreak()
                    } label: {
                        let nextBreakMins = (cycleCompletedCount >= cyclesBeforeLongBreak) ? longBreakMinutes : shortBreakMinutes
                        Label("休息 \(nextBreakMins)分", systemImage: "cup.and.saucer.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, isCompact ? 6 : 8)
                            .background(Color(red: 0.08, green: 0.56, blue: 0.72), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        handlePrimaryButton()
                    } label: {
                        Label(primaryActionTitle(total: total), systemImage: primaryActionSymbol)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, isCompact ? 6 : 8)
                            .background(phaseTint, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }

                if isPomodoro && (isRunning || isOvertime || phase.isBreak) {
                    Button {
                        switchToNextPhase(autoRun: false)
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .frame(width: isCompact ? 28 : 32, height: isCompact ? 28 : 32)
                            .background(Color.primary.opacity(0.09), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(phase.isBreak ? "跳过休息，进入下一轮专注" : "直接切换至休息")
                }

                Button {
                    resetCurrentTimer()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: isCompact ? 28 : 32, height: isCompact ? 28 : 32)
                        .background(Color.primary.opacity(0.09), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isResetDisabled(total: total))
                .opacity(isResetDisabled(total: total) ? 0.4 : 1)
                .help("重置当前计时")
            }
        }
        .padding(isCompact ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: isRunning) { _, running in
            if !isPomodoro || !phase.isBreak {
                onFocusStateChanged?(running, focusTag)
            }
        }
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if isStopwatch {
                elapsedSec += 1
                return
            }
            if isOvertime {
                overtimeSec += 1
                return
            }
            if remainingSec > 0 {
                remainingSec -= 1
                if remainingSec == 0 {
                    handlePhaseFinished()
                }
            }
        }
    }

    // MARK: Precision 60-Tick Radial Progress Dial

    private func precisionDialCanvas(progress: Double, tint: Color, diameter: CGFloat, compact: Bool) -> some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let ringW: CGFloat = compact ? 5.5 : 8.0
            let radius = min(size.width, size.height) * 0.5 - ringW * 0.85

            // Ambient soft radial inner glow
            let innerCircle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            ctx.fill(
                innerCircle,
                with: .radialGradient(
                    Gradient(colors: [tint.opacity(isRunning ? 0.14 : 0.06), tint.opacity(0.01)]),
                    center: center,
                    startRadius: 2,
                    endRadius: radius
                )
            )

            // Base track
            ctx.stroke(innerCircle, with: .color(Color.primary.opacity(0.10)), lineWidth: ringW)

            // 60 subtle watch-face ticks on standard/large dials
            if !compact {
                let tickR = radius - ringW * 1.15
                for i in 0..<60 {
                    let a = (Double(i) / 60.0) * 2.0 * .pi - .pi / 2.0
                    let isMajor = (i % 5 == 0)
                    let dotR: CGFloat = isMajor ? 1.45 : 0.65
                    let pt = CGPoint(x: center.x + CGFloat(cos(a)) * tickR, y: center.y + CGFloat(sin(a)) * tickR)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(Color.primary.opacity(isMajor ? 0.22 : 0.10))
                    )
                }
            }

            // Active progress arc
            let clamped = min(1.0, max(0.0, progress))
            if clamped > 0.002 {
                let startA = -Double.pi / 2.0
                let endA = startA + clamped * 2.0 * Double.pi
                var arc = Path()
                arc.addArc(center: center, radius: radius, startAngle: .radians(startA), endAngle: .radians(endA), clockwise: false)
                ctx.stroke(arc, with: .color(tint), style: StrokeStyle(lineWidth: ringW, lineCap: .round))

                // Glowing leading knob
                if !compact {
                    let kx = center.x + CGFloat(cos(endA)) * radius
                    let ky = center.y + CGFloat(sin(endA)) * radius
                    ctx.fill(Path(ellipseIn: CGRect(x: kx - 7.5, y: ky - 7.5, width: 15, height: 15)), with: .color(tint.opacity(0.28)))
                    ctx.fill(Path(ellipseIn: CGRect(x: kx - 5.2, y: ky - 5.2, width: 10.4, height: 10.4)), with: .color(tint))
                    ctx.fill(Path(ellipseIn: CGRect(x: kx - 2.4, y: ky - 2.4, width: 4.8, height: 4.8)), with: .color(.white))
                }
            }
        }
    }

    private var pomodoroCycleDots: some View {
        HStack(spacing: 4) {
            ForEach(0..<cyclesBeforeLongBreak, id: \.self) { idx in
                let filled = idx < cycleCompletedCount
                let isCurrent = (idx == cycleCompletedCount && phase == .focus && isRunning)
                Circle()
                    .fill(filled ? phaseTint : (isCurrent ? phaseTint.opacity(0.45) : Color.primary.opacity(0.14)))
                    .frame(width: 6, height: 6)
            }
            if todayCompletedCount > 0 {
                Text("×\(todayCompletedCount)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
        }
        .help("本轮番茄进度 \(cycleCompletedCount)/\(cyclesBeforeLongBreak) · 今日累计完成 \(todayCompletedCount) 个")
    }

    private var focusTagPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("本轮专注目标")
                .font(.system(size: 12, weight: .bold))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(tagPresets, id: \.self) { tag in
                    let selected = (focusTag == tag)
                    Button(tag) {
                        focusTag = tag
                        showTagPopover = false
                        persistPrefs()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(selected ? accent.opacity(0.22) : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(selected ? accent : Color.clear, lineWidth: 1.2))
                }
            }
        }
        .padding(12)
        .frame(width: 224)
    }

    private var timerSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("计时器设置")
                .font(.system(size: 12.5, weight: .bold))

            // Mode switcher
            HStack(spacing: 5) {
                settingsChip("番茄钟", active: mode == "pomodoro") { switchMode("pomodoro") }
                settingsChip("倒计时", active: mode == "countdown") { switchMode("countdown") }
                settingsChip("正计时", active: mode == "stopwatch") { switchMode("stopwatch") }
            }

            if isPomodoro {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("快捷节奏")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        settingsChip("15/3 轻量", active: focusMinutes == 15 && shortBreakMinutes == 3) {
                            applyPomodoroPreset(focus: 15, shortBreak: 3, longBreak: 10)
                        }
                        settingsChip("25/5 经典", active: focusMinutes == 25 && shortBreakMinutes == 5) {
                            applyPomodoroPreset(focus: 25, shortBreak: 5, longBreak: 15)
                        }
                        settingsChip("45/10 深度", active: focusMinutes == 45 && shortBreakMinutes == 10) {
                            applyPomodoroPreset(focus: 45, shortBreak: 10, longBreak: 20)
                        }
                    }
                }

                stepperRow("专注时长", value: focusMinutes, unit: "分", range: 5...90, step: 5) { next in
                    focusMinutes = next
                    if phase == .focus && !isRunning { remainingSec = next * 60 }
                    persistPrefs()
                }
                stepperRow("短休时长", value: shortBreakMinutes, unit: "分", range: 1...20, step: 1) { next in
                    shortBreakMinutes = next
                    if phase == .shortBreak && !isRunning { remainingSec = next * 60 }
                    persistPrefs()
                }
                stepperRow("长休时长", value: longBreakMinutes, unit: "分", range: 5...40, step: 5) { next in
                    longBreakMinutes = next
                    if phase == .longBreak && !isRunning { remainingSec = next * 60 }
                    persistPrefs()
                }

                Toggle("专注结束自动进入休息", isOn: $autoStartBreak)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5, weight: .medium))
            }

            Toggle("结束轻提示音", isOn: $soundEnabled)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11.5, weight: .medium))
        }
        .padding(13)
        .frame(width: 248)
    }

    private func stepperRow(_ label: String, value: Int, unit: String, range: ClosedRange<Int>, step: Int, onChange: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
            Spacer()
            HStack(spacing: 8) {
                Button {
                    onChange(max(range.lowerBound, value - step))
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)

                Text("\(value) \(unit)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .frame(minWidth: 40)

                Button {
                    onChange(min(range.upperBound, value + step))
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func settingsChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5)
            .background(active ? accent.opacity(0.22) : Color.primary.opacity(0.07), in: Capsule())
            .overlay(Capsule().stroke(active ? accent : Color.clear, lineWidth: 1.2))
    }

    private func quickMiniChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(phaseTint.opacity(0.16), in: Capsule())
    }

    // MARK: Timer Engine Logic

    private func playGentleChime() {
        guard soundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name("Glass")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func handlePrimaryButton() {
        if isOvertime {
            // Stop overtime and reset for next round
            isRunning = false
            isOvertime = false
            overtimeSec = 0
            remainingSec = currentPhaseTotalSec
            return
        }
        if !isStopwatch && remainingSec == 0 {
            remainingSec = currentPhaseTotalSec
        }
        isRunning.toggle()
    }

    private func handlePhaseFinished() {
        playGentleChime()
        if !isPomodoro {
            isRunning = false
            isOvertime = true
            overtimeSec = 0
            onFocusCompleted?(focusTag, focusMinutes)
            return
        }

        if phase == .focus {
            todayCompletedCount = DailyPomodoroCounter.increment()
            cycleCompletedCount = min(cyclesBeforeLongBreak, cycleCompletedCount + 1)
            onFocusCompleted?(focusTag, focusMinutes)
            if autoStartBreak {
                beginScheduledBreak()
            } else {
                // Enter soft overtime display (paused or gentle count-up) so user sees completion clearly
                isOvertime = true
                overtimeSec = 0
            }
        } else {
            // Break finished -> ready for next focus round
            isRunning = false
            isOvertime = false
            overtimeSec = 0
            if phase == .longBreak {
                cycleCompletedCount = 0
            }
            phase = .focus
            remainingSec = focusMinutes * 60
        }
    }

    private func beginScheduledBreak() {
        isOvertime = false
        overtimeSec = 0
        if cycleCompletedCount >= cyclesBeforeLongBreak {
            phase = .longBreak
            remainingSec = longBreakMinutes * 60
            onBreakStarted?(longBreakMinutes)
        } else {
            phase = .shortBreak
            remainingSec = shortBreakMinutes * 60
            onBreakStarted?(shortBreakMinutes)
        }
        isRunning = true
    }

    private func switchToNextPhase(autoRun: Bool) {
        isRunning = false
        isOvertime = false
        overtimeSec = 0
        if phase == .focus {
            phase = (cycleCompletedCount >= cyclesBeforeLongBreak) ? .longBreak : .shortBreak
            remainingSec = currentPhaseTotalSec
            onBreakStarted?(phase == .longBreak ? longBreakMinutes : shortBreakMinutes)
        } else {
            if phase == .longBreak { cycleCompletedCount = 0 }
            phase = .focus
            remainingSec = focusMinutes * 60
        }
        isRunning = autoRun
    }

    private func extendCurrent(byMinutes delta: Int) {
        if isOvertime {
            isOvertime = false
            overtimeSec = 0
            remainingSec = delta * 60
            isRunning = true
        } else {
            remainingSec += delta * 60
        }
    }

    private func resetCurrentTimer() {
        isRunning = false
        isOvertime = false
        overtimeSec = 0
        if isStopwatch {
            elapsedSec = 0
        } else {
            remainingSec = currentPhaseTotalSec
        }
    }

    private func switchMode(_ target: String) {
        guard mode != target else { return }
        isRunning = false
        isOvertime = false
        overtimeSec = 0
        mode = target
        phase = .focus
        elapsedSec = 0
        remainingSec = focusMinutes * 60
        persistPrefs()
    }

    private func applyPomodoroPreset(focus: Int, shortBreak: Int, longBreak: Int) {
        focusMinutes = focus
        shortBreakMinutes = shortBreak
        longBreakMinutes = longBreak
        isRunning = false
        isOvertime = false
        overtimeSec = 0
        phase = .focus
        remainingSec = focus * 60
        persistPrefs()
    }

    private func persistPrefs() {
        onPersistPreferences(mode, focusMinutes, shortBreakMinutes, longBreakMinutes, focusTag)
    }

    private var subtitleText: String {
        if isStopwatch {
            return isRunning ? "正计时进行中" : (elapsedSec > 0 ? "已暂停" : "自由计时")
        }
        if isOvertime {
            return isPomodoro ? "专注达成 · 可开始休息" : "时间到啦"
        }
        if isPomodoro {
            return isRunning ? phase.title : phase.idleTitle
        }
        return isRunning ? "倒计时进行中" : "\(focusMinutes) 分钟倒计时"
    }

    private func primaryActionTitle(total: Int) -> String {
        if isOvertime { return "完成" }
        if isRunning { return "暂停" }
        if isStopwatch { return elapsedSec > 0 ? "继续" : "开始" }
        if isPomodoro && phase.isBreak {
            return remainingSec < total ? "继续休息" : "开始休息"
        }
        return remainingSec < total ? "继续" : "开始专注"
    }

    private var primaryActionSymbol: String {
        if isOvertime { return "checkmark" }
        return isRunning ? "pause.fill" : "play.fill"
    }

    private func isResetDisabled(total: Int) -> Bool {
        if isOvertime { return false }
        if isStopwatch { return !isRunning && elapsedSec == 0 }
        return !isRunning && remainingSec == total
    }

    private func formatClock(_ seconds: Int) -> String {
        let hrs = seconds / 3600
        let mins = (seconds % 3600) / 60
        let secs = seconds % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

struct NativeGlassTodayTasksWidget: View {
    let tasks: [NativeTaskItem]
    let accent: Color
    let onToggleTask: (String, Bool) -> Void
    let onOpenApp: (String, String?) -> Void

    var body: some View {
        let doneCount = tasks.filter(\.completed).count
        let progress = tasks.isEmpty ? 0.0 : Double(doneCount) / Double(tasks.count)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text("今日学习任务")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Text("\(doneCount)/\(tasks.count)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            if !tasks.isEmpty {
                GeometryReader { barProxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule()
                            .fill(accent)
                            .frame(width: barProxy.size.width * progress)
                            .animation(.easeInOut(duration: 0.25), value: progress)
                    }
                }
                .frame(height: 5)
            }

            if tasks.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 24))
                        .foregroundStyle(accent.opacity(0.8))
                    Text("今日暂无待办学习任务")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(tasks) { task in
                            HStack(spacing: 9) {
                                Button {
                                    onToggleTask(task.id, !task.completed)
                                } label: {
                                    Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(task.completed ? accent : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .strikethrough(task.completed)
                                        .foregroundStyle(task.completed ? .secondary : .primary)
                                        .lineLimit(1)
                                    Text(task.subject)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 4)

                                if let appId = task.appId, !task.completed {
                                    Button {
                                        onOpenApp(appId, task.id)
                                    } label: {
                                        Text("去学习")
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(accent.opacity(0.18), in: Capsule())
                                            .foregroundStyle(accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct NativeGlassLiveAppPlaceholder: View {
    let appName: String
    let iconURL: URL?
    let isEditing: Bool
    let accent: Color

    var body: some View {
        if isEditing {
            VStack(spacing: 10) {
                if let iconURL, let img = NSImage(contentsOf: iconURL) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    Image(systemName: "app.badge.checkmark.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(accent)
                }

                Text(appName)
                    .font(.system(size: 14, weight: .semibold))

                Text("拖拽移动或拖动右下角缩放")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
