import AppKit
import Combine
import SwiftUI

// MARK: - Responsive Native Liquid Glass Clock Widget (Digital / Flip / Swiss-Braun Analog)

struct NativeGlassClockWidget: View {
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
        accent: Color,
        clockStyle: String,
        surface: String,
        showSeconds: Bool = false,
        width: CGFloat,
        height: CGFloat,
        onUpdateSettings: ((_ clockStyle: String, _ surface: String, _ showSeconds: Bool) -> Void)? = nil
    ) {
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
                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                        flipFace(at: timeline.date)
                    }
                default:
                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                        digitalFace(at: timeline.date)
                    }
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

    private func digitalFace(at date: Date) -> some View {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let hh = String(format: "%02d", comps.hour ?? 0)
        let mm = String(format: "%02d", comps.minute ?? 0)
        let ss = String(format: "%02d", comps.second ?? 0)
        let colonOpacity = ((comps.second ?? 0) % 2 == 0) ? 0.92 : 0.34
        let isCompact = height < 140 || width < 215
        let timeFontSize = max(30, min(width * (showSeconds ? 0.19 : 0.235), height * (isCompact ? 0.48 : 0.38), 86))
        let primaryColor: Color = isClear ? .white : .primary
        let secondaryColor: Color = isClear ? Color.white.opacity(0.82) : .secondary
        let progress = dayProgress(at: date)

        return VStack(alignment: .leading, spacing: isCompact ? 4 : 8) {
            if !isCompact {
                HStack(spacing: 6) {
                    Image(systemName: periodSymbol(at: date))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isClear ? Color.white.opacity(0.9) : accent)
                    Text(greetingText(at: date))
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
                    Text(date.formatted(.dateTime.month().day().weekday(.wide)))
                        .font(.system(size: isCompact ? 11 : 12.5, weight: .medium))
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !isCompact && width >= 220 {
                        Text("\(Int(progress * 100))%")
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
                                .frame(width: max(6, g.size.width * progress))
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

    private func flipFace(at date: Date) -> some View {
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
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
                Text(date.formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.system(size: isCompact ? 10.5 : 12, weight: .semibold))
                    .foregroundStyle(secondaryColor)
                if !isCompact {
                    Text("·")
                        .foregroundStyle(secondaryColor.opacity(0.6))
                    Text(greetingText(at: date))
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
                            Image(systemName: periodSymbol(at: liveDate))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isClear ? Color.white.opacity(0.9) : accent)
                            Text(greetingText(at: liveDate))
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

    private func dayProgress(at date: Date) -> Double {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let mins = Double((comps.hour ?? 0) * 60 + (comps.minute ?? 0))
        return min(1.0, max(0.02, mins / 1440.0))
    }

    private func periodSymbol(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<11: return "sunrise.fill"
        case 11..<17: return "sun.max.fill"
        case 17..<20: return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }

    private func greetingText(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<12: return "早安，开启专注"
        case 12..<14: return "午间小憩护眼"
        case 14..<18: return "下午保持节奏"
        default: return "晚上轻松收尾"
        }
    }
}

// MARK: - Xiaomi Growth Native Focus Clock (小米成长同款专注时钟)

enum FocusClockState: Int, CaseIterable, Codable, Equatable, Sendable {
    case focus = 0
    case distracted = 1
    case interrupted = 2

    var label: String {
        switch self {
        case .focus: return "专注中"
        case .distracted: return "走神了"
        case .interrupted: return "等一下"
        }
    }

    var shortLabel: String {
        switch self {
        case .focus: return "专注"
        case .distracted: return "走神"
        case .interrupted: return "等一下"
        }
    }

    var arcColor: Color {
        switch self {
        case .focus: return Color(red: 0.063, green: 0.725, blue: 0.506)      // #10B981
        case .distracted: return Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
        case .interrupted: return Color(red: 0.055, green: 0.647, blue: 0.914) // #0EA5E9
        }
    }

    var rainbowColor: Color {
        switch self {
        case .focus: return Color(red: 0.063, green: 0.725, blue: 0.506)      // #10B981
        case .distracted: return Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
        case .interrupted: return Color(red: 0.220, green: 0.741, blue: 0.973) // #38BDF8
        }
    }

    var textColor: Color {
        switch self {
        case .focus: return Color(red: 0.043, green: 0.431, blue: 0.310)      // #0B6E4F
        case .distracted: return Color(red: 0.706, green: 0.325, blue: 0.035) // #B45309
        case .interrupted: return Color(red: 0.012, green: 0.412, blue: 0.631) // #0369A1
        }
    }

    var pillBackground: Color {
        switch self {
        case .focus: return Color(red: 0.886, green: 0.961, blue: 0.918)      // #E2F5EA
        case .distracted: return Color(red: 0.992, green: 0.941, blue: 0.847) // #FDF0D8
        case .interrupted: return Color(red: 0.906, green: 0.941, blue: 0.984) // #E7F0FB
        }
    }

    var pillBorder: Color {
        switch self {
        case .focus: return Color(red: 0.031, green: 0.482, blue: 0.345, opacity: 0.28)
        case .distracted: return Color(red: 0.706, green: 0.325, blue: 0.035, opacity: 0.28)
        case .interrupted: return Color(red: 0.012, green: 0.412, blue: 0.631, opacity: 0.28)
        }
    }
}

private enum FocusClockPalette {
    static let ink = Color(red: 0.078, green: 0.208, blue: 0.176)         // #14352D
    static let inkSoft = Color(red: 0.122, green: 0.278, blue: 0.231)     // #1F473B
    static let muted = Color(red: 0.357, green: 0.455, blue: 0.412)       // #5B7469
    static let ctaStart = Color(red: 0.043, green: 0.541, blue: 0.384)    // #0B8A62
    static let ctaEnd = Color(red: 0.027, green: 0.424, blue: 0.302)      // #076C4D
    static let chipActiveBg = Color(red: 0.886, green: 0.949, blue: 0.910) // #E2F2E8
    static let chipActiveText = Color(red: 0.043, green: 0.431, blue: 0.310) // #0B6E4F
    static let inputBorder = Color(red: 0.604, green: 0.749, blue: 0.659) // #9ABFA8
    static let inputInvalid = Color(red: 0.671, green: 0.349, blue: 0.251) // #AB5940
    static let overtimeArc = Color(red: 0.839, green: 0.392, blue: 0.180) // #D6642E
    static let overtimeText = Color(red: 0.651, green: 0.275, blue: 0.145) // #A64625
    static let overtimeTrack = Color(red: 0.851, green: 0.467, blue: 0.024, opacity: 0.18)
    static let overtimeNoteBg = Color(red: 0.992, green: 0.941, blue: 0.847) // #FDF0D8
    static let overtimeNoteText = Color(red: 0.706, green: 0.325, blue: 0.035) // #B45309
}

private enum FocusClockScreen: Equatable {
    case setup
    case active
    case review
}

private struct FocusClockSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    let startMs: Double
    let endMs: Double
    let state: FocusClockState

    init(id: UUID = UUID(), startMs: Double, endMs: Double, state: FocusClockState) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.state = state
    }

    var durationMs: Double { max(0, endMs - startMs) }
}

private struct FocusClockTotals: Equatable, Sendable {
    let focusMs: Double
    let distractedMs: Double
    let interruptedMs: Double
    let totalMs: Double
    let longestFocusMs: Double
    let distractionCount: Int

    var focusPercent: Int {
        guard totalMs > 1 else { return 100 }
        return Int(round(min(1.0, max(0.0, focusMs / totalMs)) * 100.0))
    }
}

private struct FocusClockSessionRecord: Equatable, Sendable {
    let goal: String
    let targetMinutes: Int
    let segments: [FocusClockSegment]
    let totals: FocusClockTotals
    let energyCells: Int
}

private enum FocusClockEngine {
    static let misTapMergeMs: Double = 3_000.0
    static let maxEnergyBuckets = 60
    static let bucketMs: Double = 60_000.0
    static let minBucketMs: Double = 25_000.0

    static func summarize(segments: [FocusClockSegment]) -> FocusClockTotals {
        var focusMs = 0.0
        var distractedMs = 0.0
        var interruptedMs = 0.0
        var longestFocusMs = 0.0
        var distractionCount = 0

        for seg in segments {
            let dur = seg.durationMs
            guard dur > 0 else { continue }
            switch seg.state {
            case .focus:
                focusMs += dur
                if dur > longestFocusMs { longestFocusMs = dur }
            case .distracted:
                distractedMs += dur
                distractionCount += 1
            case .interrupted:
                interruptedMs += dur
            }
        }
        let totalMs = focusMs + distractedMs + interruptedMs
        return FocusClockTotals(
            focusMs: focusMs,
            distractedMs: distractedMs,
            interruptedMs: interruptedMs,
            totalMs: totalMs,
            longestFocusMs: longestFocusMs,
            distractionCount: distractionCount
        )
    }

    static func computeEnergyCells(segments: [FocusClockSegment], totalMs: Double) -> Int {
        guard totalMs > 0 else { return 0 }
        let bucketCount = min(maxEnergyBuckets, Int(ceil(totalMs / bucketMs)))
        var earned = 0
        for idx in 0..<bucketCount {
            let bStart = Double(idx) * bucketMs
            let bEnd = min(totalMs, bStart + bucketMs)
            guard (bEnd - bStart) >= minBucketMs else { continue }
            var f = 0.0
            var d = 0.0
            var i = 0.0
            for seg in segments {
                let overlap = min(seg.endMs, bEnd) - max(seg.startMs, bStart)
                guard overlap > 0 else { continue }
                switch seg.state {
                case .focus: f += overlap
                case .distracted: d += overlap
                case .interrupted: i += overlap
                }
            }
            if f > 0 && f >= d && f >= i {
                earned += 1
            }
        }
        return earned
    }

    static func formatCountdown(remainingMs: Double) -> String {
        let totalSec = max(0, Int(ceil(remainingMs / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatOvertime(overtimeMs: Double) -> String {
        let totalSec = max(0, Int(floor(overtimeMs / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "+%02d:%02d", mins, secs)
    }

    static func formatDurationMMSS(_ ms: Double) -> String {
        let totalSec = max(0, Int(floor(ms / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatDurationChinese(_ ms: Double) -> String {
        let totalSec = max(0, Int(round(ms / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        if mins == 0 {
            return "\(secs) 秒"
        }
        if secs == 0 {
            return "\(mins) 分"
        }
        return "\(mins) 分 \(secs) 秒"
    }

    static func praiseMessage(for totals: FocusClockTotals, energyCells: Int) -> String {
        let pct = totals.focusPercent
        if totals.totalMs < 30_000 {
            return "热身完成！下一次试着多坚持几分钟，就能收获满满的能量格啦～"
        }
        if pct >= 85 {
            return "太稳啦！有效专注高达 \(pct)%，收获 \(energyCells) 格能量，继续保持这个节奏！"
        }
        if pct >= 65 {
            return "很棒的自我觉察！走神时能及时发现并拉回专注，就是超厉害的成长！"
        }
        return "坚持完这一轮已经很不错啦！下次可以先设个短一点的时长，慢慢进入状态～"
    }
}

private enum DailyFocusClockStats {
    private static let dateKey = "xiaoya.nativeFocusClock.date"
    private static let roundsKey = "xiaoya.nativeFocusClock.rounds"
    private static let energyKey = "xiaoya.nativeFocusClock.energy"

    static func loadToday() -> (rounds: Int, energy: Int) {
        let today = currentKey()
        guard UserDefaults.standard.string(forKey: dateKey) == today else { return (0, 0) }
        return (
            UserDefaults.standard.integer(forKey: roundsKey),
            UserDefaults.standard.integer(forKey: energyKey)
        )
    }

    @discardableResult
    static func record(energyCells: Int) -> (rounds: Int, energy: Int) {
        let today = currentKey()
        let prev = loadToday()
        let nextRounds = prev.rounds + 1
        let nextEnergy = prev.energy + max(0, energyCells)
        UserDefaults.standard.set(today, forKey: dateKey)
        UserDefaults.standard.set(nextRounds, forKey: roundsKey)
        UserDefaults.standard.set(nextEnergy, forKey: energyKey)
        return (nextRounds, nextEnergy)
    }

    private static func currentKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

struct NativeTimerFocusRequest: Equatable, Sendable {
    let id: UUID
    let title: String
    let minutes: Int?

    init(id: UUID = UUID(), title: String, minutes: Int? = nil) {
        self.id = id
        self.title = title
        self.minutes = minutes
    }
}

struct NativeGlassTimerWidget: View {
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
    let onFocusStateChanged: ((Bool, String) -> Void)?
    let onFocusCompleted: ((String, Int) -> Void)?
    let onBreakStarted: ((Int) -> Void)?
    let onFocusPhaseChanged: ((Int, String) -> Void)?
    let onOpenLittleForest: (() -> Void)?

    @State private var screen: FocusClockScreen = .setup
    @State private var focusMinutes: Int
    @State private var customMinutesInput: String
    @State private var focusTag: String
    @State private var customTagDraft: String = ""
    @State private var soundEnabled: Bool = true

    // Active monotonic session state
    @State private var sessionStartUptime: TimeInterval = 0
    @State private var currentState: FocusClockState = .focus
    @State private var segmentStartMs: Double = 0
    @State private var closedSegments: [FocusClockSegment] = []
    @State private var overtimeNotified: Bool = false

    // Review state
    @State private var lastRecord: FocusClockSessionRecord? = nil
    @State private var selectedSegmentId: UUID? = nil

    // Today counters & popovers
    @State private var todayStats: (rounds: Int, energy: Int) = DailyFocusClockStats.loadToday()
    @State private var showGoalPopover = false

    private let durationPresets = [10, 20, 30, 40]
    private let goalPresets = ["专注学习", "语文", "数学", "英语", "阅读", "作业", "练琴", "科学"]

    init(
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
        onFocusStateChanged: ((Bool, String) -> Void)? = nil,
        onFocusCompleted: ((String, Int) -> Void)? = nil,
        onBreakStarted: ((Int) -> Void)? = nil,
        onFocusPhaseChanged: ((Int, String) -> Void)? = nil,
        onOpenLittleForest: (() -> Void)? = nil
    ) {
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
        self.onFocusStateChanged = onFocusStateChanged
        self.onFocusCompleted = onFocusCompleted
        self.onBreakStarted = onBreakStarted
        self.onFocusPhaseChanged = onFocusPhaseChanged
        self.onOpenLittleForest = onOpenLittleForest

        _focusMinutes = State(initialValue: clamped)
        _customMinutesInput = State(initialValue: String(clamped))
        _focusTag = State(initialValue: initialFocusTag.isEmpty ? "专注学习" : initialFocusTag)
    }

    private var targetMs: Double {
        Double(max(1, focusMinutes)) * 60_000.0
    }

    private var isCustomMinutesInvalid: Bool {
        let trimmed = customMinutesInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = Int(trimmed) else { return true }
        return parsed < 1 || parsed > 120
    }

    var body: some View {
        Group {
            switch screen {
            case .setup:
                setupScreen
            case .active:
                activeScreen
            case .review:
                reviewScreen
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: externalFocusRequest) { _, req in
            guard let req else { return }
            let trimmed = req.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanTitle = trimmed.isEmpty ? "专注学习" : String(trimmed.prefix(16))
            focusTag = cleanTitle
            if let mins = req.minutes, mins >= 1, mins <= 120 {
                focusMinutes = mins
                customMinutesInput = String(mins)
            }
            persistPrefs()
            startSession()
        }
        .task(id: screen == .active) {
            guard screen == .active else { return }
            while screen == .active && !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(450))
                } catch {
                    break
                }
                guard screen == .active && !Task.isCancelled else { break }
                if !overtimeNotified && currentElapsedMs() >= targetMs {
                    overtimeNotified = true
                    playGentleChime()
                }
            }
        }
    }

    // MARK: - 1. Setup Screen (目标 + 10/20/30/40 分 + 自定义时长 + 开始按钮)

    private var setupScreen: some View {
        let isCompact = height < 235 || width < 245

        return VStack(alignment: .leading, spacing: isCompact ? 8 : 12) {
            // Header row
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(FocusClockState.focus.arcColor)
                        .frame(width: 7.5, height: 7.5)
                    Text("开始专注")
                        .font(.system(size: isCompact ? 13 : 14.5, weight: .bold))
                        .foregroundStyle(FocusClockPalette.ink)
                }

                Spacer(minLength: 4)

                if todayStats.rounds > 0 && width >= 230 {
                    Text("今日 \(todayStats.rounds) 轮 · \(todayStats.energy) 格")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(FocusClockState.focus.textColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(FocusClockState.focus.pillBackground, in: Capsule())
                }

                Button {
                    soundEnabled.toggle()
                } label: {
                    Image(systemName: soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FocusClockPalette.muted)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help(soundEnabled ? "已开启到点轻提示音" : "提示音已静音")
            }

            // Goal selector pill
            HStack(spacing: 8) {
                Text("目标")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(FocusClockPalette.muted)

                Button {
                    customTagDraft = ""
                    showGoalPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Text(focusTag)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FocusClockPalette.ink)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(FocusClockPalette.muted)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.55), in: Capsule())
                    .overlay(Capsule().stroke(FocusClockPalette.inputBorder.opacity(0.65), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showGoalPopover, arrowEdge: .bottom) {
                    goalPickerPopover
                }

                Spacer(minLength: 0)
            }

            Spacer(minLength: 0)

            // Duration presets + custom numeric input
            VStack(alignment: .leading, spacing: isCompact ? 6 : 8) {
                HStack {
                    Text("专注时长")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(FocusClockPalette.muted)
                    Spacer()
                    if !isCompact {
                        Text("1–120 分钟")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FocusClockPalette.muted.opacity(0.8))
                    }
                }

                HStack(spacing: 6) {
                    ForEach(durationPresets, id: \.self) { mins in
                        let selected = (focusMinutes == mins && !isCustomMinutesInvalid)
                        Button {
                            focusMinutes = mins
                            customMinutesInput = String(mins)
                            persistPrefs()
                        } label: {
                            Text("\(mins)分")
                                .font(.system(size: isCompact ? 11.5 : 12, weight: .bold, design: .rounded))
                                .foregroundStyle(selected ? FocusClockPalette.chipActiveText : FocusClockPalette.inkSoft)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, isCompact ? 6 : 8)
                                .background(
                                    selected ? FocusClockPalette.chipActiveBg : Color.white.opacity(0.42),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(
                                            selected ? FocusClockPalette.chipActiveText : Color.primary.opacity(0.10),
                                            lineWidth: selected ? 1.4 : 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Custom input row
                HStack(spacing: 7) {
                    Text("自定义")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FocusClockPalette.muted)

                    TextField("25", text: $customMinutesInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.ink)
                        .multilineTextAlignment(.center)
                        .frame(width: 54)
                        .padding(.vertical, 4.5)
                        .background(Color.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(
                                    isCustomMinutesInvalid ? FocusClockPalette.inputInvalid : FocusClockPalette.inputBorder,
                                    lineWidth: 1.25
                                )
                        )
                        .onChange(of: customMinutesInput) { _, newValue in
                            let filtered = newValue.filter(\.isNumber)
                            if filtered != newValue {
                                customMinutesInput = String(filtered.prefix(3))
                                return
                            }
                            if let parsed = Int(filtered), parsed >= 1, parsed <= 120 {
                                focusMinutes = parsed
                                persistPrefs()
                            }
                        }
                        .onSubmit {
                            if !isCustomMinutesInvalid {
                                startSession()
                            }
                        }

                    Text("分钟")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(FocusClockPalette.muted)

                    Spacer(minLength: 0)

                    if isCustomMinutesInvalid {
                        Text("请输入 1–120")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(FocusClockPalette.inputInvalid)
                    }
                }
            }

            Spacer(minLength: 0)

            // Full-width Xiaomi Growth green gradient CTA
            Button {
                startSession()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("开始 \(focusMinutes) 分钟")
                        .font(.system(size: isCompact ? 12.5 : 13.5, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, isCompact ? 8.5 : 10.5)
                .background(
                    LinearGradient(
                        colors: [FocusClockPalette.ctaStart, FocusClockPalette.ctaEnd],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )
                .shadow(color: FocusClockPalette.ctaEnd.opacity(0.28), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(isCustomMinutesInvalid)
            .opacity(isCustomMinutesInvalid ? 0.5 : 1)
        }
        .padding(isCompact ? 13 : 16)
    }

    // MARK: - 2. Active Focus Screen (三态圆环 + 轻触切换 + 实时统计 + 三色进度条 + 底部操控栏)

    private var activeScreen: some View {
        let isWide = width >= 380 && height >= 210
        let isCompact = height < 225 || width < 235

        return TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let elapsedMs = currentElapsedMs()
            let isOvertime = elapsedMs >= targetMs
            let liveSegments = buildLiveSegments(elapsedMs: elapsedMs)
            let totals = FocusClockEngine.summarize(segments: liveSegments)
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

    private func focusRingInteractive(
        segments: [FocusClockSegment],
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
        segments: [FocusClockSegment],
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

    private func liveStatsCard(totals: FocusClockTotals, isOvertime: Bool) -> some View {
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

    private func compactLiveStatsStrip(totals: FocusClockTotals) -> some View {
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
        segments: [FocusClockSegment],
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
        let isCompact = height < 235 || width < 245

        return Group {
            if let record = lastRecord {
                let inspected = record.segments.first(where: { $0.id == selectedSegmentId })
                VStack(alignment: .leading, spacing: isCompact ? 7 : 10) {
                    // Celebration header
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("本轮完成！")
                                .font(.system(size: isCompact ? 13 : 14.5, weight: .bold))
                                .foregroundStyle(FocusClockPalette.ink)
                            Text("目标：\(record.goal)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("+\(record.energyCells) 格能量")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(FocusClockState.focus.textColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(FocusClockState.focus.pillBackground, in: Capsule())
                        .overlay(Capsule().stroke(FocusClockState.focus.pillBorder, lineWidth: 1))
                    }

                    // Interactive 3-color rainbow segment bar
                    VStack(alignment: .leading, spacing: 5) {
                        GeometryReader { geo in
                            let total = max(1.0, record.totals.totalMs)
                            HStack(spacing: 1.5) {
                                ForEach(record.segments) { seg in
                                    let segW = max(5, geo.size.width * (seg.durationMs / total))
                                    let isSelected = (seg.id == selectedSegmentId)
                                    Button {
                                        selectedSegmentId = (selectedSegmentId == seg.id) ? nil : seg.id
                                    } label: {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(seg.state.rainbowColor)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .stroke(isSelected ? FocusClockPalette.ink : Color.clear, lineWidth: 1.8)
                                            )
                                            .frame(width: segW, height: isSelected ? 17 : 14)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                        .frame(height: 18)

                        if let seg = inspected {
                            let minuteIndex = max(1, Int(floor(seg.startMs / 60_000.0)) + 1)
                            Text("第 \(minuteIndex) 分钟左右：\(seg.state.label)（持续 \(FocusClockEngine.formatDurationChinese(seg.durationMs))）")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(seg.state.textColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(seg.state.pillBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            HStack(spacing: 10) {
                                rainbowLegendDot(state: .focus)
                                rainbowLegendDot(state: .distracted)
                                rainbowLegendDot(state: .interrupted)
                                Spacer(minLength: 0)
                                if width >= 270 {
                                    Text("点击色块看详情")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(FocusClockPalette.muted)
                                }
                            }
                        }
                    }

                    // 3-Column Metrics Summary
                    HStack(spacing: 7) {
                        reviewMetricTile(
                            title: "有效专注",
                            value: FocusClockEngine.formatDurationMMSS(record.totals.focusMs),
                            sub: "\(record.totals.focusPercent)%",
                            tint: FocusClockState.focus.textColor
                        )
                        reviewMetricTile(
                            title: "最长连续",
                            value: FocusClockEngine.formatDurationMMSS(record.totals.longestFocusMs),
                            sub: "单段最高",
                            tint: FocusClockPalette.ink
                        )
                        reviewMetricTile(
                            title: "走神次数",
                            value: "\(record.totals.distractionCount) 次",
                            sub: record.totals.distractionCount == 0 ? "全程稳稳" : "已拉回",
                            tint: record.totals.distractionCount == 0 ? FocusClockState.focus.textColor : FocusClockState.distracted.textColor
                        )
                    }

                    if !isCompact {
                        Text(FocusClockEngine.praiseMessage(for: record.totals, energyCells: record.energyCells))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FocusClockPalette.inkSoft)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)

                    // Bottom Action Buttons
                    HStack(spacing: 7) {
                        Button {
                            startSession()
                        } label: {
                            Label("再来一轮", systemImage: "arrow.clockwise")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, isCompact ? 7 : 9)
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
                                Label("去小森林", systemImage: "tree.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(FocusClockState.focus.textColor)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, isCompact ? 7 : 9)
                                    .background(FocusClockState.focus.pillBackground, in: Capsule())
                                    .overlay(Capsule().stroke(FocusClockState.focus.pillBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            screen = .setup
                        } label: {
                            Text("返回")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(FocusClockPalette.inkSoft)
                                .padding(.horizontal, 11)
                                .padding(.vertical, isCompact ? 7 : 9)
                                .background(Color.white.opacity(0.50), in: Capsule())
                                .overlay(Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(isCompact ? 12 : 16)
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

    private func reviewMetricTile(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(FocusClockPalette.muted)
            Text(value)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(sub)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FocusClockPalette.muted.opacity(0.85))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.46), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        focusTag = tag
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
        focusTag = String(clean.prefix(16))
        customTagDraft = ""
        showGoalPopover = false
        persistPrefs()
    }

    // MARK: - Session State Machine (1:1 engine.js semantics)

    private func currentElapsedMs() -> Double {
        guard screen == .active else { return 0 }
        return max(0, (ProcessInfo.processInfo.systemUptime - sessionStartUptime) * 1000.0)
    }

    private func buildLiveSegments(elapsedMs: Double) -> [FocusClockSegment] {
        var result = closedSegments
        if elapsedMs > segmentStartMs {
            result.append(FocusClockSegment(startMs: segmentStartMs, endMs: elapsedMs, state: currentState))
        }
        return result
    }

    private func startSession() {
        guard !isCustomMinutesInvalid else { return }
        sessionStartUptime = ProcessInfo.processInfo.systemUptime
        currentState = .focus
        segmentStartMs = 0
        closedSegments = []
        overtimeNotified = false
        selectedSegmentId = nil
        screen = .active
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        onFocusStateChanged?(true, focusTag)
        onFocusPhaseChanged?(FocusClockState.focus.rawValue, focusTag)
    }

    private func toggleFocusDistractedQuickly() {
        let next: FocusClockState = (currentState == .focus) ? .distracted : .focus
        switchFocusState(to: next)
    }

    private func switchFocusState(to nextState: FocusClockState) {
        guard screen == .active, nextState != currentState else { return }
        let endMs = currentElapsedMs()

        // < 3s mis-tap merge rule (identical to Web/apps/focus-timer/engine.js)
        if (endMs - segmentStartMs) < FocusClockEngine.misTapMergeMs && !closedSegments.isEmpty {
            if let prev = closedSegments.last, prev.state == nextState {
                closedSegments.removeLast()
                segmentStartMs = prev.startMs
            }
            // Otherwise absorb the < 3s flicker by keeping segmentStartMs unchanged
        } else if endMs > segmentStartMs {
            closedSegments.append(FocusClockSegment(startMs: segmentStartMs, endMs: endMs, state: currentState))
            segmentStartMs = endMs
        }

        currentState = nextState
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        onFocusPhaseChanged?(nextState.rawValue, focusTag)
    }

    private func finishSessionAndReview() {
        let endMs = currentElapsedMs()
        let finalSegments = buildLiveSegments(elapsedMs: endMs)
        let totals = FocusClockEngine.summarize(segments: finalSegments)
        let energyCells = FocusClockEngine.computeEnergyCells(segments: finalSegments, totalMs: totals.totalMs)

        let record = FocusClockSessionRecord(
            goal: focusTag,
            targetMinutes: focusMinutes,
            segments: finalSegments,
            totals: totals,
            energyCells: energyCells
        )
        lastRecord = record
        selectedSegmentId = nil
        screen = .review

        if totals.totalMs >= 10_000 {
            todayStats = DailyFocusClockStats.record(energyCells: energyCells)
        }
        playGentleChime()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)

        let effectiveMins = max(1, Int(round(totals.focusMs / 60_000.0)))
        onFocusStateChanged?(false, focusTag)
        if totals.focusMs >= 30_000 {
            onFocusCompleted?(focusTag, effectiveMins)
        }
    }

    private func abortAndResetToSetup() {
        screen = .setup
        closedSegments = []
        segmentStartMs = 0
        currentState = .focus
        overtimeNotified = false
        onFocusStateChanged?(false, focusTag)
    }

    private func playGentleChime() {
        guard soundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name("Glass")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func persistPrefs() {
        onPersistPreferences("focus-clock", focusMinutes, initialShortBreakMinutes, initialLongBreakMinutes, focusTag)
    }
}

// MARK: - Daily Local Quick-Tasks Store (Auto-Resets Each Day)

private struct LocalQuickTask: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var title: String
    var subject: String
    var completed: Bool
}

private enum DailyLocalTasksStore {
    private static let dateKey = "xiaoya.nativeTodayTasks.localDate"
    private static let itemsKey = "xiaoya.nativeTodayTasks.localItems"

    static func load() -> [LocalQuickTask] {
        let today = todayKey()
        guard UserDefaults.standard.string(forKey: dateKey) == today,
              let data = UserDefaults.standard.data(forKey: itemsKey),
              let decoded = try? JSONDecoder().decode([LocalQuickTask].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ items: [LocalQuickTask]) {
        UserDefaults.standard.set(todayKey(), forKey: dateKey)
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: itemsKey)
        }
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

// MARK: - Redesigned Liquid Glass Today Tasks Widget (Filter + Local Quick-Add + Pomodoro Handoff)

struct NativeGlassTodayTasksWidget: View {
    private struct DisplayTask: Identifiable, Equatable {
        let id: String
        let title: String
        let subject: String
        let completed: Bool
        let appId: String?
        let isLocal: Bool
    }

    let tasks: [NativeTaskItem]
    let accent: Color
    let onToggleTask: (String, Bool) -> Void
    let onLocalTaskCompleted: ((String) -> Void)?
    let onAllTasksCompleted: (() -> Void)?
    let onStartFocusForTask: ((String) -> Void)?
    let onOpenApp: (String, String?) -> Void

    @State private var localTasks: [LocalQuickTask] = DailyLocalTasksStore.load()
    @State private var selectedSubject: String = "全部"
    @State private var isAddingLocalTask: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftSubject: String = "自建"
    @State private var hoveredTaskId: String? = nil

    private let quickSubjects = ["自建", "语文", "数学", "英语", "阅读"]

    init(
        tasks: [NativeTaskItem],
        accent: Color,
        onToggleTask: @escaping (String, Bool) -> Void,
        onLocalTaskCompleted: ((String) -> Void)? = nil,
        onAllTasksCompleted: (() -> Void)? = nil,
        onStartFocusForTask: ((String) -> Void)? = nil,
        onOpenApp: @escaping (String, String?) -> Void
    ) {
        self.tasks = tasks
        self.accent = accent
        self.onToggleTask = onToggleTask
        self.onLocalTaskCompleted = onLocalTaskCompleted
        self.onAllTasksCompleted = onAllTasksCompleted
        self.onStartFocusForTask = onStartFocusForTask
        self.onOpenApp = onOpenApp
    }

    private var mergedTasks: [DisplayTask] {
        let remote = tasks.map {
            DisplayTask(id: $0.id, title: $0.title, subject: $0.subject, completed: $0.completed, appId: $0.appId, isLocal: false)
        }
        let local = localTasks.map {
            DisplayTask(id: $0.id, title: $0.title, subject: $0.subject, completed: $0.completed, appId: nil, isLocal: true)
        }
        let all = remote + local
        return all.filter { !$0.completed } + all.filter { $0.completed }
    }

    private var availableSubjects: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for t in mergedTasks {
            if seen.insert(t.subject).inserted {
                list.append(t.subject)
            }
        }
        return list
    }

    private var filteredTasks: [DisplayTask] {
        guard selectedSubject != "全部", availableSubjects.contains(selectedSubject) else {
            return mergedTasks
        }
        return mergedTasks.filter { $0.subject == selectedSubject }
    }

    var body: some View {
        let all = mergedTasks
        let doneCount = all.filter(\.completed).count
        let totalCount = all.count
        let progress = totalCount == 0 ? 0.0 : Double(doneCount) / Double(totalCount)
        let isAllClear = totalCount > 0 && doneCount == totalCount

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.12), lineWidth: 2.6)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(isAllClear ? Color.green : accent, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.25), value: progress)
                    Image(systemName: isAllClear ? "checkmark" : "checklist")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(isAllClear ? Color.green : accent)
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text("今日学习任务")
                        .font(.system(size: 13.5, weight: .bold))
                    if totalCount > 0 {
                        Text(isAllClear ? "全部完成啦，真棒！" : "还剩 \(totalCount - doneCount) 项待完成")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(isAllClear ? Color.green : .secondary)
                    }
                }

                Spacer(minLength: 4)

                Text("\(doneCount)/\(totalCount)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(isAllClear ? Color.green : .secondary)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background((isAllClear ? Color.green : Color.primary).opacity(0.10), in: Capsule())

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        isAddingLocalTask.toggle()
                    }
                } label: {
                    Image(systemName: isAddingLocalTask ? "xmark" : "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isAddingLocalTask ? .secondary : accent)
                        .frame(width: 24, height: 24)
                        .background((isAddingLocalTask ? Color.primary : accent).opacity(0.13), in: Circle())
                }
                .buttonStyle(.plain)
                .help(isAddingLocalTask ? "收起添加栏" : "快速记一条今日任务")
            }

            if isAddingLocalTask {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        TextField("输入今日小目标，如：口算 20 题…", text: $draftTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .onSubmit { commitLocalTask() }

                        Button("添加") {
                            commitLocalTask()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? accent.opacity(0.4) : accent,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 5) {
                        ForEach(quickSubjects, id: \.self) { subj in
                            let active = (draftSubject == subj)
                            let col = subjectColor(subj)
                            Button(subj) {
                                draftSubject = subj
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(active ? col.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(active ? col : .secondary)
                        }
                    }
                }
                .padding(9)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if availableSubjects.count >= 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        filterPill("全部")
                        ForEach(availableSubjects, id: \.self) { subj in
                            filterPill(subj)
                        }
                    }
                }
            }

            if filteredTasks.isEmpty {
                Spacer(minLength: 4)
                VStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 22))
                        .foregroundStyle(accent.opacity(0.85))
                    Text("今日暂无待办学习任务")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isAddingLocalTask = true
                        }
                    } label: {
                        Label("记一条小目标", systemImage: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(accent.opacity(0.16), in: Capsule())
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        if isAllClear {
                            HStack(spacing: 7) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(.green)
                                Text("今日学习任务全部通关！")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.green)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        ForEach(filteredTasks) { task in
                            taskRow(task)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func filterPill(_ title: String) -> some View {
        let active = (selectedSubject == title)
        let tint = title == "全部" ? accent : subjectColor(title)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedSubject = title
            }
        } label: {
            HStack(spacing: 4) {
                if title != "全部" {
                    Circle().fill(tint).frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(active ? tint.opacity(0.20) : Color.primary.opacity(0.06), in: Capsule())
            .foregroundStyle(active ? tint : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func taskRow(_ task: DisplayTask) -> some View {
        let subjColor = subjectColor(task.subject)
        let isHovered = (hoveredTaskId == task.id)

        return HStack(spacing: 9) {
            Button {
                handleToggle(task)
            } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(task.completed ? Color.green : subjColor.opacity(0.75))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .strikethrough(task.completed)
                    .foregroundStyle(task.completed ? .secondary : .primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Circle()
                        .fill(subjColor)
                        .frame(width: 5, height: 5)
                    Text(task.subject)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            if !task.completed {
                if let appId = task.appId {
                    if let onStartFocusForTask {
                        Button {
                            onStartFocusForTask(task.title)
                        } label: {
                            Image(systemName: "timer")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(accent.opacity(0.14), in: Circle())
                                .foregroundStyle(accent)
                        }
                        .buttonStyle(.plain)
                        .help("用桌面番茄钟专注这项任务")
                    }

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
                } else if let onStartFocusForTask {
                    Button {
                        onStartFocusForTask(task.title)
                    } label: {
                        Label("去专注", systemImage: "play.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.16), in: Capsule())
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                    .help("用桌面番茄钟开始这项任务")
                }
            }

            if task.isLocal && isHovered {
                Button {
                    deleteLocalTask(id: task.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help("删除这条自建任务")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(
            Color.primary.opacity(isHovered ? 0.08 : 0.048),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .onHover { inside in
            hoveredTaskId = inside ? task.id : (hoveredTaskId == task.id ? nil : hoveredTaskId)
        }
    }

    private func handleToggle(_ task: DisplayTask) {
        let nextCompleted = !task.completed
        let remainingBefore = mergedTasks.filter { !$0.completed }.count

        if task.isLocal {
            if let idx = localTasks.firstIndex(where: { $0.id == task.id }) {
                localTasks[idx].completed = nextCompleted
                DailyLocalTasksStore.save(localTasks)
            }
            if nextCompleted {
                if remainingBefore == 1 {
                    onAllTasksCompleted?()
                } else {
                    onLocalTaskCompleted?(task.title)
                }
            }
        } else {
            onToggleTask(task.id, nextCompleted)
            if nextCompleted && remainingBefore == 1 {
                onAllTasksCompleted?()
            }
        }
    }

    private func commitLocalTask() {
        let clean = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let newTask = LocalQuickTask(
            id: "local-\(UUID().uuidString.prefix(8).lowercased())",
            title: String(clean.prefix(36)),
            subject: draftSubject,
            completed: false
        )
        localTasks.insert(newTask, at: 0)
        DailyLocalTasksStore.save(localTasks)
        draftTitle = ""
        withAnimation(.snappy(duration: 0.2)) {
            isAddingLocalTask = false
        }
    }

    private func deleteLocalTask(id: String) {
        localTasks.removeAll { $0.id == id }
        DailyLocalTasksStore.save(localTasks)
    }

    private func subjectColor(_ subject: String) -> Color {
        switch subject {
        case "语文": return Color(red: 0.85, green: 0.36, blue: 0.26)
        case "数学": return Color(red: 0.14, green: 0.48, blue: 0.84)
        case "英语": return Color(red: 0.52, green: 0.34, blue: 0.82)
        case "阅读": return Color(red: 0.10, green: 0.62, blue: 0.45)
        default: return accent
        }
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
