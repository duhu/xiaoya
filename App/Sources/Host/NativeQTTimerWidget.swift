import AppKit
import Combine
import SwiftUI

// MARK: - Native Skeuomorphic Dual-Dial Learning Timer (QT-TIMER)

/// 拟物双盘学习计时器（左：儿童认表 12/24 小时教学模拟钟；右：60 分钟可视扇形倒计时旋钮；顶部：小鸡公仔 + 实体双黄键）。
/// 100% 原生 SwiftUI + Canvas 绘制，针对 macOS 键鼠/触控板优化了拖拽、点选与悬停快捷栏交互。
struct NativeQTTimerWidget: View {
    let accent: Color
    let initialAlarmEnabled: Bool
    let width: CGFloat
    let height: CGFloat
    let onPersistAlarmEnabled: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.xiaoyaDesktopStageActive) private var isDesktopStageActive

    // Timer state
    @State private var remainingSeconds: Double = 0
    @State private var totalSetSeconds: Double = 0
    @State private var isRunning = false
    @State private var isRinging = false
    @State private var alarmEnabled: Bool

    // Drag & interaction state
    @State private var isDraggingDial = false
    @State private var dragMinutesPreview: Int? = nil
    @State private var lastDragMinutes: Int? = nil
    @State private var isWidgetHovered = false
    @State private var isKnobHovered = false

    // Tactile top buttons & figurine animation state
    @State private var leftButtonPressed = false
    @State private var rightButtonPressed = false
    @State private var chickBouncePhase = false
    @State private var chickBlinking = false
    @State private var chickBubbleText: String? = nil
    @State private var bubbleDismissTask: Task<Void, Never>?
    @State private var chimeTickCounter = 0

    private let timerTicker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    private let blinkTicker = Timer.publish(every: 4.2, on: .main, in: .common).autoconnect()

    init(
        accent: Color,
        initialAlarmEnabled: Bool = true,
        width: CGFloat,
        height: CGFloat,
        onPersistAlarmEnabled: @escaping (Bool) -> Void = { _ in }
    ) {
        self.accent = accent
        self.initialAlarmEnabled = initialAlarmEnabled
        self.width = width
        self.height = height
        self.onPersistAlarmEnabled = onPersistAlarmEnabled
        _alarmEnabled = State(initialValue: initialAlarmEnabled)
    }

    private var displayedRemainingSeconds: Double {
        if let preview = dragMinutesPreview {
            return Double(preview) * 60.0
        }
        return remainingSeconds
    }

    private var formattedCountdown: String {
        let secs = max(0, Int(ceil(displayedRemainingSeconds)))
        let m = secs / 60
        let s = secs % 60
        return String(format: "%02d:%02d", m, s)
    }

    var body: some View {
        GeometryReader { proxy in
            let availW = max(180, proxy.size.width)
            let availH = max(120, proxy.size.height)

            // Reserve top space for chick figurine + physical buttons (18% of body height)
            // Keep body aspect ratio faithful to reference (~1.72 : 1)
            let targetTotalAspect: CGFloat = 1.50
            let fittedW = min(availW - 8, (availH - 8) * targetTotalAspect)
            let fittedH = fittedW / targetTotalAspect
            let topHeadroom = fittedH * 0.205
            let bodyW = fittedW
            let bodyH = fittedH - topHeadroom
            let scaleFactor = bodyW / 360.0

            ZStack {
                VStack(spacing: 0) {
                    // Top physical buttons + cute chick figurine sitting on rim
                    topHardwareAssembly(bodyWidth: bodyW, headroom: topHeadroom, scale: scaleFactor)
                        .frame(width: bodyW, height: topHeadroom)
                        .zIndex(2)

                    // Main molded plastic body with dual dials
                    mainBody(width: bodyW, height: bodyH, scale: scaleFactor)
                        .frame(width: bodyW, height: bodyH)
                        .zIndex(3)
                }
                .frame(width: bodyW, height: fittedH)
                .overlay(alignment: .top) {
                    if let bubble = chickBubbleText {
                        Text(bubble)
                            .font(.system(size: max(13, 13.5 * scaleFactor), weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(red: 0.22, green: 0.17, blue: 0.08))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(Color(red: 1.0, green: 0.98, blue: 0.90))
                                    .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
                            )
                            .overlay(
                                Capsule()
                                    .stroke(Color(red: 0.98, green: 0.78, blue: 0.24).opacity(0.75), lineWidth: 1)
                            )
                            .offset(y: -14 * scaleFactor)
                            .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .bottom)))
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if isWidgetHovered || isRinging {
                        hoverControlBar(scale: scaleFactor)
                            .padding(.bottom, max(2, 4 * scaleFactor))
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                    isWidgetHovered = hovering
                }
            }
        }
        .onReceive(timerTicker) { _ in
            handleTick()
        }
        .onReceive(blinkTicker) { _ in
            guard isDesktopStageActive, !reduceMotion else { return }
            chickBlinking = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                chickBlinking = false
            }
        }
    }

    // MARK: - Top Physical Buttons & Chick Figurine

    private func topHardwareAssembly(bodyWidth: CGFloat, headroom: CGFloat, scale: CGFloat) -> some View {
        let buttonW = 46 * scale
        let buttonH = 14 * scale
        let chickSize = headroom * 1.18

        return HStack(alignment: .bottom, spacing: 10 * scale) {
            // Left Yellow Button: Alarm Sound Switch (pops up when ON, pressed down when muted)
            Button {
                toggleAlarmSwitch()
            } label: {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.84, blue: 0.26),
                                    Color(red: 0.96, green: 0.69, blue: 0.12),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                                .stroke(Color.white.opacity(0.55), lineWidth: 0.8)
                        )
                        .frame(width: buttonW, height: buttonH)
                        .offset(y: (leftButtonPressed ? 5 : (alarmEnabled ? 1 : 4.5)) * scale)
                        .shadow(color: .black.opacity(0.14), radius: 2, y: 1)

                    if isWidgetHovered {
                        Image(systemName: alarmEnabled ? "bell.fill" : "bell.slash.fill")
                            .font(.system(size: max(8.5, 9 * scale), weight: .bold))
                            .foregroundStyle(alarmEnabled ? Color(red: 0.62, green: 0.36, blue: 0.02) : .secondary)
                            .offset(y: -buttonH - 2 * scale)
                    }
                }
                .frame(width: buttonW + 8 * scale, height: headroom, alignment: .bottom)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in leftButtonPressed = true }
                    .onEnded { _ in leftButtonPressed = false }
            )
            .animation(XiaoyaMotion.press, value: leftButtonPressed)
            .animation(XiaoyaMotion.micro, value: alarmEnabled)
            .help(alarmEnabled ? "闹铃开关：已开启（点按静音）" : "闹铃开关：已静音（点按开启）")

            // Center Cute Yellow Chick Figurine ("27" Eggshell Cap)
            Button {
                handleChickTapped()
            } label: {
                CuteChickFigurineView(
                    isBlinking: chickBlinking,
                    isRinging: isRinging,
                    isRunning: isRunning
                )
                .frame(width: chickSize * 1.05, height: chickSize)
                .offset(y: (isRinging ? (chickBouncePhase ? -5 : 1) : (chickBouncePhase ? -3 : 2)) * scale)
                .scaleEffect(chickBouncePhase ? 1.05 : 1.0, anchor: .bottom)
                .animation(XiaoyaMotion.playful, value: chickBouncePhase)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help("点一点小黄鸡查看计时提示")

            // Right Yellow Button: Silence Alarm / Pause-Resume
            Button {
                handleRightTopButton()
            } label: {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.84, blue: 0.26),
                                    Color(red: 0.96, green: 0.69, blue: 0.12),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                                .stroke(isRinging ? Color.white : Color.white.opacity(0.55), lineWidth: isRinging ? 1.6 : 0.8)
                        )
                        .frame(width: buttonW, height: buttonH)
                        .offset(y: (rightButtonPressed ? 5.5 : (isRinging && chickBouncePhase ? -1 : 1.5)) * scale)
                        .shadow(
                            color: isRinging ? Color.orange.opacity(0.65) : .black.opacity(0.14),
                            radius: isRinging ? 7 : 2,
                            y: 1
                        )

                    if isWidgetHovered || isRinging {
                        Image(systemName: isRinging ? "bell.and.waves.left.and.right.fill" : (isRunning ? "pause.fill" : "play.fill"))
                            .font(.system(size: max(8.5, 9 * scale), weight: .bold))
                            .foregroundStyle(isRinging ? Color.orange : Color(red: 0.62, green: 0.36, blue: 0.02))
                            .offset(y: -buttonH - 2 * scale)
                    }
                }
                .frame(width: buttonW + 8 * scale, height: headroom, alignment: .bottom)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in rightButtonPressed = true }
                    .onEnded { _ in rightButtonPressed = false }
            )
            .animation(XiaoyaMotion.press, value: rightButtonPressed)
            .help(isRinging ? "关闭倒计时警报" : (isRunning ? "暂停倒计时" : "继续 / 启动倒计时"))
        }
        .offset(y: 4 * scale)
    }

    // MARK: - Main Molded Plastic Body & Dual Dials

    private func mainBody(width: CGFloat, height: CGFloat, scale: CGFloat) -> some View {
        let outerRadius = height * 0.455
        let dialDiameter = height * 0.78
        let dialGap = width - dialDiameter * 2
        let sideInset = max(12 * scale, dialGap * 0.25)

        return ZStack {
            // Outer molded glossy white shell
            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.995, green: 0.995, blue: 0.99),
                            Color(red: 0.96, green: 0.958, blue: 0.945),
                            Color(red: 0.91, green: 0.905, blue: 0.89),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.95), Color.black.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: max(1.2, 1.8 * scale)
                        )
                )
                .overlay(
                    // Subtle glossy rim highlight along top edge
                    RoundedRectangle(cornerRadius: outerRadius - 3 * scale, style: .continuous)
                        .stroke(Color.white.opacity(0.72), lineWidth: 2 * scale)
                        .blur(radius: 1.5 * scale)
                        .padding(3 * scale)
                        .mask(
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                )
                .shadow(color: .black.opacity(0.20), radius: 14 * scale, y: 7 * scale)
                .shadow(color: .black.opacity(0.08), radius: 3 * scale, y: 1.5 * scale)

            // Recessed infinity/peanut-shaped inner bezel
            PeanutBevelShape(dialDiameter: dialDiameter + 12 * scale, sideInset: sideInset - 6 * scale)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.89, green: 0.875, blue: 0.855),
                            Color(red: 0.96, green: 0.95, blue: 0.935),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    PeanutBevelShape(dialDiameter: dialDiameter + 12 * scale, sideInset: sideInset - 6 * scale)
                        .stroke(Color.black.opacity(0.07), lineWidth: 1)
                )

            // Dual Dials
            HStack(spacing: 0) {
                // LEFT DIAL: Children's Teaching Analog Clock
                TimelineView(.animation(minimumInterval: 1.0, paused: !isDesktopStageActive)) { timeline in
                    TeachingAnalogClockDial(
                        date: timeline.date,
                        targetFinishDate: (isRunning || remainingSeconds > 0)
                            ? timeline.date.addingTimeInterval(displayedRemainingSeconds)
                            : nil,
                        scale: scale
                    )
                    .frame(width: dialDiameter, height: dialDiameter)
                }

                Spacer(minLength: 0)

                // RIGHT DIAL: 60-Minute Visual Countdown Timer + 3D Yellow Knob
                countdownDial(diameter: dialDiameter, scale: scale)
                    .frame(width: dialDiameter, height: dialDiameter)
            }
            .padding(.horizontal, sideInset)

            // Bottom center embossed wordmark: QT-TIMER
            VStack {
                Spacer()
                Text("QT-TIMER")
                    .font(.system(size: max(9, 13.5 * scale), weight: .black, design: .rounded))
                    .italic()
                    .tracking(0.8 * scale)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Color(red: 0.96, green: 0.76, blue: 0.16),
                                Color(red: 0.89, green: 0.64, blue: 0.08),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .white.opacity(0.85), radius: 0.5, y: 0.8)
                    .padding(.bottom, max(4, 7 * scale))
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Right Countdown Dial (Visual Sector + Curved Keep Learning + 3D Yellow Knob)

    private func countdownDial(diameter: CGFloat, scale: CGFloat) -> some View {
        let minutesFloat = min(60.0, max(0.0, displayedRemainingSeconds / 60.0))
        let knobSize = diameter * 0.305

        return ZStack {
            // Crisp white recessed dial face
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.995, green: 0.992, blue: 0.985),
                            Color(red: 0.955, green: 0.948, blue: 0.935),
                        ],
                        center: .center,
                        startRadius: diameter * 0.08,
                        endRadius: diameter * 0.52
                    )
                )
                .overlay(
                    Circle()
                        .stroke(Color.black.opacity(0.08), lineWidth: 1)
                )

            // Visual Amber-Gold Sector Disc + Ticks + Numerals + Keep Learning
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2

                // 1. Visual Countdown Sector (0 -> minutesFloat clockwise from 12 o'clock)
                if minutesFloat > 0.01 {
                    let startAngle = Angle.degrees(-90)
                    let endAngle = Angle.degrees(-90 + (minutesFloat / 60.0) * 360.0)
                    var sector = Path()
                    sector.move(to: center)
                    sector.addArc(
                        center: center,
                        radius: radius * 0.76,
                        startAngle: startAngle,
                        endAngle: endAngle,
                        clockwise: false
                    )
                    sector.closeSubpath()

                    let sectorGradient = Gradient(colors: [
                        Color(red: 1.0, green: 0.77, blue: 0.14),
                        Color(red: 0.97, green: 0.65, blue: 0.06),
                    ])
                    context.fill(
                        sector,
                        with: .radialGradient(
                            sectorGradient,
                            center: center,
                            startRadius: radius * 0.14,
                            endRadius: radius * 0.78
                        )
                    )
                }

                // 2. 60 Radial Minute Ticks
                for i in 0..<60 {
                    let isMajor = (i % 5 == 0)
                    let angleRad = (Double(i) * 6.0 - 90.0) * .pi / 180.0
                    let outerR = radius * 0.75
                    let innerR = radius * (isMajor ? 0.645 : 0.69)
                    let p1 = CGPoint(x: center.x + CGFloat(cos(angleRad)) * innerR, y: center.y + CGFloat(sin(angleRad)) * innerR)
                    let p2 = CGPoint(x: center.x + CGFloat(cos(angleRad)) * outerR, y: center.y + CGFloat(sin(angleRad)) * outerR)
                    var tick = Path()
                    tick.move(to: p1)
                    tick.addLine(to: p2)
                    context.stroke(
                        tick,
                        with: .color(Color(red: 0.18, green: 0.18, blue: 0.20).opacity(isMajor ? 0.90 : 0.62)),
                        style: StrokeStyle(lineWidth: (isMajor ? 1.7 : 0.95) * scale, lineCap: .round)
                    )
                }

                // 3. Minute Labels: 0, 5, 10 ... 55
                let labelR = radius * 0.865
                let fontSize = max(7.5, 9.6 * scale)
                for step in stride(from: 0, to: 60, by: 5) {
                    let angleRad = (Double(step) * 6.0 - 90.0) * .pi / 180.0
                    let pt = CGPoint(
                        x: center.x + CGFloat(cos(angleRad)) * labelR,
                        y: center.y + CGFloat(sin(angleRad)) * labelR
                    )
                    let text = Text("\(step)")
                        .font(.system(size: fontSize, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.16, green: 0.16, blue: 0.18))
                    context.draw(text, at: pt, anchor: .center)
                }

                // 4. Tiny clockwise arrow next to "0"
                let arrowAngleStart = Angle.degrees(-79)
                let arrowAngleEnd = Angle.degrees(-67)
                var arrowArc = Path()
                arrowArc.addArc(center: center, radius: labelR, startAngle: arrowAngleStart, endAngle: arrowAngleEnd, clockwise: false)
                context.stroke(
                    arrowArc,
                    with: .color(Color(red: 0.85, green: 0.58, blue: 0.06)),
                    style: StrokeStyle(lineWidth: max(1.0, 1.3 * scale), lineCap: .round)
                )

                // 5. Curved Colorful "Keep Learning" along bottom inner arc
                drawCurvedKeepLearning(in: &context, center: center, radius: radius * 0.505, scale: scale)
            }
            .allowsHitTesting(false)

            // Ringing warm pulse ring
            if isRinging {
                Circle()
                    .stroke(Color.orange.opacity(chickBouncePhase ? 0.72 : 0.18), lineWidth: 3 * scale)
                    .padding(2)
                    .animation(.easeInOut(duration: 0.45), value: chickBouncePhase)
                    .allowsHitTesting(false)
            }

            // Center 3D Glossy Yellow Knob
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 1.0, green: 0.91, blue: 0.44),
                                Color(red: 1.0, green: 0.77, blue: 0.14),
                                Color(red: 0.90, green: 0.58, blue: 0.04),
                            ],
                            center: UnitPoint(x: 0.34, y: 0.28),
                            startRadius: 2,
                            endRadius: knobSize * 0.62
                        )
                    )
                    .frame(width: knobSize, height: knobSize)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(isKnobHovered || isDraggingDial ? 0.85 : 0.50), lineWidth: 1.3)
                    )
                    .shadow(
                        color: Color(red: 0.55, green: 0.35, blue: 0.0).opacity(isDraggingDial ? 0.38 : 0.28),
                        radius: isDraggingDial ? 8 * scale : 5 * scale,
                        y: 3 * scale
                    )

                // Subtle rotating indicator dot on the knob rim
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: max(3.5, 4.5 * scale), height: max(3.5, 4.5 * scale))
                    .offset(y: -knobSize * 0.33)
                    .rotationEffect(.degrees((minutesFloat / 60.0) * 360.0))
            }
            .scaleEffect(isDraggingDial ? 1.06 : (isKnobHovered ? 1.04 : 1.0))
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isKnobHovered)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: isDraggingDial)
            .allowsHitTesting(false)

            // Floating minute badge while dragging the knob/dial
            if let previewMin = dragMinutesPreview {
                Text(previewMin == 0 ? "归零" : "\(previewMin) 分钟")
                    .font(.system(size: max(13, 13.5 * scale), weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(red: 0.90, green: 0.56, blue: 0.04), in: Capsule())
                    .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                    .offset(y: -knobSize * 0.82)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        .xiaoyaPointerHover { hovering in
            isKnobHovered = hovering
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if isRinging {
                        silenceAlarm()
                    }
                    let center = CGPoint(x: diameter / 2, y: diameter / 2)
                    let dx = value.location.x - center.x
                    let dy = value.location.y - center.y
                    let dist = hypot(dx, dy)

                    // If user is simply tapping right on the very center of the knob without dragging
                    if !isDraggingDial && dist < knobSize * 0.36 && hypot(value.translation.width, value.translation.height) < 5 {
                        return
                    }

                    isDraggingDial = true
                    // Angle clockwise from 12 o'clock (0..360)
                    var deg = atan2(dy, dx) * 180.0 / .pi + 90.0
                    if deg < 0 { deg += 360.0 }
                    var candidate = Int(round(deg / 6.0))
                    if candidate == 0 && deg > 180 { candidate = 60 }

                    // Prevent accidental wrap-around across 0/60 boundary during continuous drag
                    if let prev = lastDragMinutes {
                        if prev >= 50 && candidate <= 10 {
                            candidate = 60
                        } else if prev <= 10 && candidate >= 50 {
                            candidate = 0
                        }
                    }

                    candidate = max(0, min(60, candidate))
                    lastDragMinutes = candidate
                    dragMinutesPreview = candidate
                }
                .onEnded { value in
                    defer {
                        isDraggingDial = false
                        lastDragMinutes = nil
                        dragMinutesPreview = nil
                    }
                    if let setMin = dragMinutesPreview {
                        applyDuration(minutes: setMin, autoStart: setMin > 0)
                    } else {
                        // Short tap on center knob toggles pause/resume (or starts 15m if idle)
                        let travel = hypot(value.translation.width, value.translation.height)
                        if travel < 5 {
                            if isRinging {
                                silenceAlarm()
                            } else if remainingSeconds > 0 {
                                isRunning.toggle()
                                showChickBubble(isRunning ? "继续加油！" : "先暂停一下～")
                            } else {
                                applyDuration(minutes: 15, autoStart: true)
                            }
                        }
                    }
                }
        )
    }

    private func drawCurvedKeepLearning(in context: inout GraphicsContext, center: CGPoint, radius: CGFloat, scale: CGFloat) {
        let chars: [(Character, Color)] = [
            ("K", Color(red: 0.78, green: 0.16, blue: 0.18)),
            ("e", Color(red: 0.88, green: 0.62, blue: 0.10)),
            ("e", Color(red: 0.24, green: 0.64, blue: 0.38)),
            ("p", Color(red: 0.22, green: 0.56, blue: 0.72)),
            (" ", .clear),
            ("L", Color(red: 0.78, green: 0.16, blue: 0.18)),
            ("e", Color(red: 0.88, green: 0.62, blue: 0.10)),
            ("a", Color(red: 0.24, green: 0.64, blue: 0.38)),
            ("r", Color(red: 0.22, green: 0.56, blue: 0.72)),
            ("n", Color(red: 0.90, green: 0.45, blue: 0.14)),
            ("i", Color(red: 0.48, green: 0.34, blue: 0.74)),
            ("n", Color(red: 0.82, green: 0.28, blue: 0.44)),
            ("g", Color(red: 0.22, green: 0.56, blue: 0.72)),
        ]
        let totalSpanDeg = 104.0
        let startDeg = 142.0 // bottom-left reading rightwards to bottom-right (38 deg)
        let stepDeg = totalSpanDeg / Double(max(1, chars.count - 1))
        let fontSize = max(6.8, 8.8 * scale)

        for (idx, pair) in chars.enumerated() {
            guard pair.0 != " " else { continue }
            let deg = startDeg - Double(idx) * stepDeg
            let rad = deg * .pi / 180.0
            let pt = CGPoint(
                x: center.x + CGFloat(cos(rad)) * radius,
                y: center.y + CGFloat(sin(rad)) * radius
            )
            context.drawLayer { layerCtx in
                layerCtx.translateBy(x: pt.x, y: pt.y)
                layerCtx.rotate(by: .degrees(deg - 90.0))
                let outline = Text(String(pair.0))
                    .font(.system(size: fontSize, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.18, green: 0.16, blue: 0.16))
                let fill = Text(String(pair.0))
                    .font(.system(size: fontSize, weight: .black, design: .rounded))
                    .foregroundStyle(pair.1)
                layerCtx.draw(outline, at: CGPoint(x: 0.6, y: 0.6), anchor: .center)
                layerCtx.draw(fill, at: .zero, anchor: .center)
            }
        }
    }

    // MARK: - Desktop Hover Quick Control Bar

    private func hoverControlBar(scale: CGFloat) -> some View {
        HStack(spacing: 5) {
            if isRinging {
                Button {
                    silenceAlarm()
                } label: {
                    Label("关闭闹铃", systemImage: "bell.slash.fill")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: .orange, isSelected: true, shape: Capsule()))
            } else if remainingSeconds > 0 {
                Text(formattedCountdown)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.56, green: 0.34, blue: 0.02))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(red: 1.0, green: 0.88, blue: 0.52).opacity(0.6), in: Capsule())

                Button {
                    isRunning.toggle()
                } label: {
                    Image(systemName: isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule()))
                .help(isRunning ? "暂停" : "继续")

                Button {
                    let next = min(3600, remainingSeconds + 300)
                    remainingSeconds = next
                    totalSetSeconds = max(totalSetSeconds, next)
                } label: {
                    Text("+5分")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule()))

                Button {
                    resetTimer()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13.5, weight: .bold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: .red, shape: Capsule()))
                .help("归零")
            } else {
                ForEach([5, 15, 25, 45], id: \.self) { mins in
                    Button {
                        applyDuration(minutes: mins, autoStart: true)
                    } label: {
                        Text("\(mins)分")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(XiaoyaChipButtonStyle(accent: Color(red: 0.92, green: 0.60, blue: 0.05), shape: Capsule()))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.65), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }

    // MARK: - Actions & Timer Engine

    private func applyDuration(minutes: Int, autoStart: Bool) {
        isRinging = false
        chimeTickCounter = 0
        let secs = Double(max(0, min(60, minutes))) * 60.0
        remainingSeconds = secs
        totalSetSeconds = secs
        isRunning = autoStart && secs > 0
        if minutes > 0 {
            showChickBubble("设定 \(minutes) 分钟，开始啦！")
        } else {
            showChickBubble("已归零～")
        }
    }

    private func resetTimer() {
        isRunning = false
        isRinging = false
        remainingSeconds = 0
        totalSetSeconds = 0
        chimeTickCounter = 0
    }

    private func toggleAlarmSwitch() {
        alarmEnabled.toggle()
        onPersistAlarmEnabled(alarmEnabled)
        showChickBubble(alarmEnabled ? "闹铃已开启" : "闹铃已静音")
    }

    private func handleRightTopButton() {
        if isRinging {
            silenceAlarm()
            return
        }
        if remainingSeconds > 0 {
            isRunning.toggle()
            showChickBubble(isRunning ? "倒计时继续！" : "倒计时已暂停")
        } else {
            showChickBubble("转动右边黄旋钮设定时间～")
        }
    }

    private func silenceAlarm() {
        isRinging = false
        chimeTickCounter = 0
        chickBouncePhase = false
        showChickBubble("真棒！休息一下看看远处吧")
    }

    private func handleChickTapped() {
        chickBouncePhase = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            if !isRinging {
                chickBouncePhase = false
            }
        }
        if isRinging {
            silenceAlarm()
        } else if isRunning {
            let mins = Int(ceil(remainingSeconds / 60.0))
            showChickBubble("加油！还剩约 \(mins) 分钟～")
        } else if remainingSeconds > 0 {
            showChickBubble("已暂停，按右边黄键继续！")
        } else {
            showChickBubble("转一转右边黄旋钮开始计时吧～")
        }
    }

    private func showChickBubble(_ text: String) {
        bubbleDismissTask?.cancel()
        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
            chickBubbleText = text
        }
        bubbleDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                chickBubbleText = nil
            }
        }
    }

    private func handleTick() {
        if isRunning && !isDraggingDial {
            if remainingSeconds > 0.25 {
                remainingSeconds = max(0, remainingSeconds - 0.25)
            } else {
                remainingSeconds = 0
                isRunning = false
                isRinging = true
                chimeTickCounter = 0
                showChickBubble("时间到啦！按右边黄键关闭")
                playGentleChime()
            }
        }

        if isRinging {
            chickBouncePhase.toggle()
            chimeTickCounter += 1
            // Play a gentle chime every 2.5s (10 ticks of 0.25s), up to 6 chimes
            if chimeTickCounter % 10 == 0 && chimeTickCounter <= 60 {
                playGentleChime()
            }
        }
    }

    private func playGentleChime() {
        guard alarmEnabled else { return }
        if let sound = NSSound(named: NSSound.Name("Glass")) ?? NSSound(named: NSSound.Name("Ping")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}

// MARK: - Left Dial: Children's Teaching Analog Clock (12h Color Blocks + 24h Inner + 0..59 Outer)

private struct TeachingAnalogClockDial: View {
    let date: Date
    let targetFinishDate: Date?
    let scale: CGFloat

    private let hourColors: [Color] = [
        Color(red: 0.76, green: 0.12, blue: 0.15), // 12 - crimson red
        Color(red: 0.84, green: 0.60, blue: 0.22), // 1 - warm ochre
        Color(red: 0.44, green: 0.66, blue: 0.75), // 2 - sky slate blue
        Color(red: 0.76, green: 0.12, blue: 0.15), // 3 - crimson red
        Color(red: 0.36, green: 0.68, blue: 0.68), // 4 - teal
        Color(red: 0.84, green: 0.60, blue: 0.22), // 5 - warm ochre
        Color(red: 0.76, green: 0.12, blue: 0.15), // 6 - crimson red
        Color(red: 0.84, green: 0.60, blue: 0.22), // 7 - warm ochre
        Color(red: 0.44, green: 0.66, blue: 0.75), // 8 - sky slate blue
        Color(red: 0.76, green: 0.12, blue: 0.15), // 9 - crimson red
        Color(red: 0.44, green: 0.66, blue: 0.75), // 10 - sky slate blue
        Color(red: 0.84, green: 0.60, blue: 0.22), // 11 - warm ochre
    ]

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2

            // 1. White clock face base
            let faceRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: faceRect), with: .color(Color(red: 0.99, green: 0.985, blue: 0.975)))
            context.stroke(Path(ellipseIn: faceRect), with: .color(Color.black.opacity(0.08)), lineWidth: 1)

            // 2. 12 Colorful Hour Sector Blocks (between 0.56R and 0.84R)
            let outerBlockR = radius * 0.855
            let innerBlockR = radius * 0.585
            for idx in 0..<12 {
                let isCardinal = (idx % 3 == 0)
                let centerDeg = Double(idx) * 30.0 - 90.0
                let halfSpan = isCardinal ? 11.5 : 13.0
                let startA = Angle.degrees(centerDeg - halfSpan)
                let endA = Angle.degrees(centerDeg + halfSpan)

                var wedge = Path()
                wedge.addArc(center: center, radius: outerBlockR, startAngle: startA, endAngle: endA, clockwise: false)
                wedge.addArc(center: center, radius: innerBlockR, startAngle: endA, endAngle: startA, clockwise: true)
                wedge.closeSubpath()

                context.fill(wedge, with: .color(hourColors[idx]))

                // White bold hour numeral (12, 1..11)
                let labelNum = idx == 0 ? 12 : idx
                let midR = (outerBlockR + innerBlockR) * 0.5
                let rad = centerDeg * .pi / 180.0
                let pt = CGPoint(x: center.x + CGFloat(cos(rad)) * midR, y: center.y + CGFloat(sin(rad)) * midR)
                let numText = Text("\(labelNum)")
                    .font(.system(size: max(8.5, 13.0 * scale), weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                context.draw(numText, at: pt, anchor: .center)
            }

            // 3. Outer 0..59 Minute Numbers
            let showAllMinutes = (radius >= 56)
            let minLabelR = radius * 0.925
            let minFontSize = max(4.2, 5.2 * scale)
            for m in 0..<60 {
                if !showAllMinutes && m % 5 != 0 { continue }
                let rad = (Double(m) * 6.0 - 90.0) * .pi / 180.0
                let pt = CGPoint(x: center.x + CGFloat(cos(rad)) * minLabelR, y: center.y + CGFloat(sin(rad)) * minLabelR)
                let t = Text("\(m)")
                    .font(.system(size: showAllMinutes ? minFontSize : max(5.5, 6.2 * scale), weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.20, green: 0.20, blue: 0.22))
                context.draw(t, at: pt, anchor: .center)
            }

            // 4. Inner 60 colorful minute ticks + 24-hour numerals (13..24)
            for m in 0..<60 {
                let isHourTick = (m % 5 == 0)
                let rad = (Double(m) * 6.0 - 90.0) * .pi / 180.0
                let rOuter = radius * 0.56
                let rInner = radius * (isHourTick ? 0.49 : 0.525)
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rInner, y: center.y + CGFloat(sin(rad)) * rInner))
                tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rOuter, y: center.y + CGFloat(sin(rad)) * rOuter))
                let sectorIdx = ((m + 2) / 5) % 12
                context.stroke(
                    tick,
                    with: .color(isHourTick ? hourColors[sectorIdx] : Color.black.opacity(0.28)),
                    style: StrokeStyle(lineWidth: (isHourTick ? 1.5 : 0.7) * scale, lineCap: .round)
                )
            }

            if radius >= 48 {
                let innerNumR = radius * 0.415
                let innerFontSize = max(5.2, 6.4 * scale)
                for idx in 0..<12 {
                    let h24 = idx == 0 ? 24 : (12 + idx)
                    let rad = (Double(idx) * 30.0 - 90.0) * .pi / 180.0
                    let pt = CGPoint(x: center.x + CGFloat(cos(rad)) * innerNumR, y: center.y + CGFloat(sin(rad)) * innerNumR)
                    let t = Text("\(h24)")
                        .font(.system(size: innerFontSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 0.25, green: 0.25, blue: 0.28))
                    context.draw(t, at: pt, anchor: .center)
                }
            }

            // 5. Clock Hands (Target Pointer, Hour, Minute, Second)
            let cal = Calendar.current
            let comps = cal.dateComponents([.hour, .minute, .second], from: date)
            let h = Double(comps.hour ?? 0).truncatingRemainder(dividingBy: 12.0)
            let m = Double(comps.minute ?? 0)
            let s = Double(comps.second ?? 0)

            // Target Finish Minute Pointer (silver-gray needle showing when countdown finishes)
            if let finishDate = targetFinishDate {
                let fComps = cal.dateComponents([.minute, .second], from: finishDate)
                let fm = Double(fComps.minute ?? 0) + Double(fComps.second ?? 0) / 60.0
                drawHand(
                    in: &context,
                    center: center,
                    angleDeg: fm * 6.0 - 90.0,
                    length: radius * 0.64,
                    tail: radius * 0.10,
                    width: max(1.4, 1.8 * scale),
                    color: Color(red: 0.42, green: 0.44, blue: 0.48)
                )
            }

            // Hour Hand (chunky warm yellow)
            let hourDeg = (h + m / 60.0) * 30.0 - 90.0
            drawHand(
                in: &context,
                center: center,
                angleDeg: hourDeg,
                length: radius * 0.46,
                tail: radius * 0.08,
                width: max(4.2, 6.2 * scale),
                color: Color(red: 0.98, green: 0.78, blue: 0.14)
            )

            // Minute Hand (longer sleek yellow)
            let minDeg = (m + s / 60.0) * 6.0 - 90.0
            drawHand(
                in: &context,
                center: center,
                angleDeg: minDeg,
                length: radius * 0.70,
                tail: radius * 0.12,
                width: max(2.8, 4.0 * scale),
                color: Color(red: 0.98, green: 0.78, blue: 0.14)
            )

            // Second Hand (crisp graphite needle)
            let secDeg = s * 6.0 - 90.0
            drawHand(
                in: &context,
                center: center,
                angleDeg: secDeg,
                length: radius * 0.78,
                tail: radius * 0.18,
                width: max(1.0, 1.3 * scale),
                color: Color(red: 0.25, green: 0.25, blue: 0.28)
            )

            // Center metallic silver cap
            let capR = max(4.0, 6.0 * scale)
            let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
            context.fill(Path(ellipseIn: capRect), with: .color(Color(red: 0.78, green: 0.80, blue: 0.82)))
            context.stroke(Path(ellipseIn: capRect), with: .color(Color.black.opacity(0.20)), lineWidth: 0.8)
        }
    }

    private func drawHand(
        in context: inout GraphicsContext,
        center: CGPoint,
        angleDeg: Double,
        length: CGFloat,
        tail: CGFloat,
        width: CGFloat,
        color: Color
    ) {
        let rad = angleDeg * .pi / 180.0
        let cosA = CGFloat(cos(rad))
        let sinA = CGFloat(sin(rad))
        let start = CGPoint(x: center.x - cosA * tail, y: center.y - sinA * tail)
        let end = CGPoint(x: center.x + cosA * length, y: center.y + sinA * length)

        var shadowPath = Path()
        shadowPath.move(to: CGPoint(x: start.x, y: start.y + 1.2))
        shadowPath.addLine(to: CGPoint(x: end.x, y: end.y + 1.2))
        context.stroke(shadowPath, with: .color(.black.opacity(0.14)), style: StrokeStyle(lineWidth: width, lineCap: .round))

        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

// MARK: - Cute Chick Figurine with "27" Eggshell Cap

private struct CuteChickFigurineView: View {
    let isBlinking: Bool
    let isRinging: Bool
    let isRunning: Bool

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let cx = w * 0.5
            let headR = min(w, h) * 0.36
            let headCY = h * 0.62

            // Plump yellow head
            let headRect = CGRect(x: cx - headR, y: headCY - headR, width: headR * 2, height: headR * 1.92)
            let headGrad = Gradient(colors: [
                Color(red: 1.0, green: 0.93, blue: 0.32),
                Color(red: 0.96, green: 0.82, blue: 0.12),
            ])
            context.fill(
                Path(ellipseIn: headRect),
                with: .radialGradient(
                    headGrad,
                    center: CGPoint(x: cx - headR * 0.25, y: headCY - headR * 0.2),
                    startRadius: 2,
                    endRadius: headR * 1.25
                )
            )

            // White cracked eggshell cap on top
            var cap = Path()
            cap.move(to: CGPoint(x: cx - headR * 0.94, y: headCY - headR * 0.18))
            cap.addCurve(
                to: CGPoint(x: cx + headR * 0.94, y: headCY - headR * 0.18),
                control1: CGPoint(x: cx - headR * 0.72, y: headCY - headR * 1.48),
                control2: CGPoint(x: cx + headR * 0.72, y: headCY - headR * 1.48)
            )
            // Zigzag cute crack edge
            cap.addLine(to: CGPoint(x: cx + headR * 0.48, y: headCY - headR * 0.42))
            cap.addLine(to: CGPoint(x: cx, y: headCY - headR * 0.62))
            cap.addLine(to: CGPoint(x: cx - headR * 0.48, y: headCY - headR * 0.42))
            cap.closeSubpath()

            context.fill(
                cap,
                with: .linearGradient(
                    Gradient(colors: [.white, Color(red: 0.94, green: 0.93, blue: 0.91)]),
                    startPoint: CGPoint(x: cx, y: headCY - headR * 1.2),
                    endPoint: CGPoint(x: cx, y: headCY - headR * 0.2)
                )
            )
            context.stroke(cap, with: .color(.black.opacity(0.08)), lineWidth: 0.8)

            // "27" on eggshell cap
            let num = Text("27")
                .font(.system(size: max(6.5, headR * 0.46), weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.92, green: 0.44, blue: 0.10))
            context.draw(num, at: CGPoint(x: cx, y: headCY - headR * 0.84), anchor: .center)

            // Eyes
            let eyeOffsetX = headR * 0.30
            let eyeY = headCY - headR * 0.08
            let eyeR = max(1.8, headR * 0.145)
            for dir in [-1.0, 1.0] {
                let ex = cx + CGFloat(dir) * eyeOffsetX
                if isBlinking {
                    var blinkLine = Path()
                    blinkLine.move(to: CGPoint(x: ex - eyeR, y: eyeY))
                    blinkLine.addLine(to: CGPoint(x: ex + eyeR, y: eyeY))
                    context.stroke(blinkLine, with: .color(.black), style: StrokeStyle(lineWidth: max(1.2, eyeR * 0.65), lineCap: .round))
                } else {
                    context.fill(
                        Path(ellipseIn: CGRect(x: ex - eyeR, y: eyeY - eyeR, width: eyeR * 2, height: eyeR * 2)),
                        with: .color(Color(red: 0.12, green: 0.10, blue: 0.10))
                    )
                    // Specular catchlight
                    let hl = eyeR * 0.42
                    context.fill(
                        Path(ellipseIn: CGRect(x: ex - eyeR * 0.45, y: eyeY - eyeR * 0.55, width: hl, height: hl)),
                        with: .color(.white)
                    )
                }
            }

            // Cute orange duck/chick beak
            let beakW = headR * 0.54
            let beakH = headR * 0.36
            let beakRect = CGRect(x: cx - beakW / 2, y: headCY + headR * 0.12, width: beakW, height: beakH)
            context.fill(
                Path(roundedRect: beakRect, cornerRadius: beakH * 0.45),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.98, green: 0.56, blue: 0.12), Color(red: 0.90, green: 0.42, blue: 0.08)]),
                    startPoint: CGPoint(x: cx, y: beakRect.minY),
                    endPoint: CGPoint(x: cx, y: beakRect.maxY)
                )
            )
            // Subtle mouth line
            var mouthLine = Path()
            mouthLine.move(to: CGPoint(x: beakRect.minX + beakW * 0.18, y: beakRect.midY))
            mouthLine.addLine(to: CGPoint(x: beakRect.maxX - beakW * 0.18, y: beakRect.midY))
            context.stroke(mouthLine, with: .color(Color(red: 0.62, green: 0.24, blue: 0.04).opacity(0.65)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))

            // Two chubby yellow paws resting on the top rim
            let pawR = headR * 0.34
            let pawY = headCY + headR * 0.72
            for dir in [-1.0, 1.0] {
                let px = cx + CGFloat(dir) * headR * 0.72
                let pawRect = CGRect(x: px - pawR, y: pawY - pawR * 0.8, width: pawR * 2, height: pawR * 1.55)
                context.fill(
                    Path(ellipseIn: pawRect),
                    with: .radialGradient(
                        headGrad,
                        center: CGPoint(x: px - pawR * 0.2, y: pawY - pawR * 0.2),
                        startRadius: 1,
                        endRadius: pawR * 1.2
                    )
                )
            }
        }
    }
}

// MARK: - Molded Peanut / Infinity Inner Bevel Shape

private struct PeanutBevelShape: Shape {
    let dialDiameter: CGFloat
    let sideInset: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = dialDiameter / 2
        let leftCenter = CGPoint(x: sideInset + r, y: rect.midY)
        let rightCenter = CGPoint(x: rect.width - sideInset - r, y: rect.midY)
        let waistInset = r * 0.52

        var p = Path()
        // Left circle arc (from top-right ~-55 deg counterclockwise around left side to bottom-right ~+55 deg)
        let joinAngle = 52.0
        p.addArc(
            center: leftCenter,
            radius: r,
            startAngle: .degrees(-joinAngle),
            endAngle: .degrees(joinAngle),
            clockwise: true
        )
        // Bottom smooth concave bridge to right circle
        let bottomRightJoin = CGPoint(
            x: rightCenter.x - cos(joinAngle * .pi / 180.0) * r,
            y: rightCenter.y + sin(joinAngle * .pi / 180.0) * r
        )
        p.addQuadCurve(
            to: bottomRightJoin,
            control: CGPoint(x: rect.midX, y: rect.midY + waistInset)
        )
        // Right circle arc (from bottom-left ~128 deg counterclockwise around right side to top-left ~-128 deg)
        p.addArc(
            center: rightCenter,
            radius: r,
            startAngle: .degrees(180 - joinAngle),
            endAngle: .degrees(-(180 - joinAngle)),
            clockwise: true
        )
        // Top smooth concave bridge back to left circle
        let topLeftJoin = CGPoint(
            x: leftCenter.x + cos(joinAngle * .pi / 180.0) * r,
            y: leftCenter.y - sin(joinAngle * .pi / 180.0) * r
        )
        p.addQuadCurve(
            to: topLeftJoin,
            control: CGPoint(x: rect.midX, y: rect.midY - waistInset)
        )
        p.closeSubpath()
        return p
    }
}
