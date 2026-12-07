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
