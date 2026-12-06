import AppKit
import SwiftUI

struct DialCountdown {
    enum Phase: Equatable {
        case ready
        case running(ContinuousClock.Instant)
        case paused(Duration)
        case finished
    }

    private(set) var minutes = 15
    private(set) var phase: Phase = .ready

    var deadline: ContinuousClock.Instant? {
        guard case let .running(deadline) = phase else { return nil }
        return deadline
    }

    var canSetDuration: Bool { phase == .ready || phase == .finished }

    mutating func setMinutes(_ value: Int) {
        guard canSetDuration else { return }
        minutes = min(60, max(1, value))
        phase = .ready
    }

    func remaining(at now: ContinuousClock.Instant) -> Duration {
        switch phase {
        case .ready: .seconds(minutes * 60)
        case let .running(deadline): max(.zero, now.duration(to: deadline))
        case let .paused(remaining): remaining
        case .finished: .zero
        }
    }

    /// Returns true when this press discovers that the deadline has already passed.
    mutating func press(at now: ContinuousClock.Instant) -> Bool {
        switch phase {
        case .ready, .finished:
            phase = .running(now.advanced(by: .seconds(minutes * 60)))
        case .running:
            if finishIfDue(at: now) { return true }
            phase = .paused(remaining(at: now))
        case let .paused(remaining):
            phase = .running(now.advanced(by: remaining))
        }
        return false
    }

    mutating func finishIfDue(at now: ContinuousClock.Instant) -> Bool {
        guard let deadline, now >= deadline else { return false }
        phase = .finished
        return true
    }

    mutating func reset() {
        phase = .ready
    }
}

@MainActor
struct NativeDialCountdownWidget: View {
    let width: CGFloat
    let height: CGFloat

    @State private var countdown = DialCountdown()
    @State private var turn: DialTurn?
    @GestureState private var isTurning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let clock = ContinuousClock()

    var body: some View {
        let dial = DialGeometry(size: max(1, min(width - 12, height - 12, 384)))

        ZStack(alignment: .topLeading) {
            DialHousing()
                .accessibilityHidden(true)

            TimelineView(.animation(minimumInterval: 0.25, paused: countdown.deadline == nil)) { _ in
                let remaining = countdown.remaining(at: clock.now).components
                let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
                let fraction = seconds / 3600

                ZStack(alignment: .topLeading) {
                    DialFace(fraction: fraction)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    knob(dial, seconds: Int(ceil(seconds)), fraction: fraction)
                        .position(dial.center)

                    durationControl(dial)

                    Text(status)
                        .font(.system(size: dial.scale * 11, weight: .semibold))
                        .foregroundStyle(DialPalette.ink)
                        .padding(.horizontal, dial.scale * 7)
                        .padding(.vertical, dial.scale * 3)
                        .background(.white.opacity(0.76), in: Capsule())
                        .position(dial.point(x: 125, y: 161))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .frame(width: dial.size, height: dial.size)
            }

            Button("复位倒计时", systemImage: "arrow.counterclockwise") {
                countdown.reset()
            }
            .buttonStyle(DialResetButtonStyle(scale: dial.scale, reduceMotion: reduceMotion))
            .disabled(countdown.phase == .ready)
            .help("复位到设定时长")
            .position(dial.point(x: 130, y: 16))
        }
        .frame(width: dial.size, height: dial.size)
        .coordinateSpace(name: DialGeometry.coordinateSpace)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("旋钮倒计时")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: countdown.deadline) { [deadline = countdown.deadline] in
            guard let deadline else { return }
            do {
                try await clock.sleep(until: deadline)
                if !Task.isCancelled, countdown.deadline == deadline, countdown.finishIfDue(at: clock.now) {
                    NSSound.beep()
                }
            } catch {
                // Pausing, resetting or removing the widget cancels the previous deadline.
            }
        }
    }

    private var status: String {
        switch countdown.phase {
        case .ready: "拖转设时"
        case .running: "计时中"
        case .paused: "已暂停"
        case .finished: "时间到"
        }
    }

    private var knobAction: (label: String, symbol: String) {
        switch countdown.phase {
        case .ready: ("开始倒计时", "play.fill")
        case .running: ("暂停倒计时", "pause.fill")
        case .paused: ("继续倒计时", "play.fill")
        case .finished: ("再计一次", "checkmark")
        }
    }

    private func knob(_ dial: DialGeometry, seconds: Int, fraction: Double) -> some View {
        let time = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        let action = knobAction
        return Button {
            if countdown.press(at: clock.now) { NSSound.beep() }
        } label: {
            ZStack {
                DialKnob(fraction: fraction)

                VStack(spacing: 2 * dial.scale) {
                    Image(systemName: action.symbol)
                        .font(.system(size: 9 * dial.scale, weight: .bold))
                        .foregroundStyle(DialPalette.accent)

                    Text(time)
                        .font(.system(size: 20 * dial.scale, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DialPalette.ink)
                }
            }
            .frame(width: dial.scale * 74, height: dial.scale * 74)
            .contentShape(Circle())
        }
        .buttonStyle(DialPressStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(action.label)
        .accessibilityValue("\(status)，\(seconds / 60) 分 \(seconds % 60) 秒")
        .help(action.label)
        .onKeyPress(.leftArrow) { adjustMinutes(by: -1) }
        .onKeyPress(.rightArrow) { adjustMinutes(by: 1) }
    }

    private func adjustMinutes(by change: Int) -> KeyPress.Result {
        guard countdown.canSetDuration else { return .ignored }
        countdown.setMinutes(countdown.minutes + change)
        return .handled
    }

    private func durationControl(_ dial: DialGeometry) -> some View {
        let size = dial.scale * 176
        return DialAdjustmentArea()
            .fill(.clear, style: FillStyle(eoFill: true))
            .contentShape(DialAdjustmentArea(), eoFill: true)
            .frame(width: size, height: size)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(DialGeometry.coordinateSpace))
                    .updating($isTurning) { _, turning, _ in turning = true }
                    .onChanged { value in
                        guard countdown.canSetDuration else { return }
                        var movement = turn ?? DialTurn(
                            minutes: Double(countdown.minutes), angle: dial.angle(at: value.startLocation)
                        )
                        movement.rotate(to: dial.angle(at: value.location))
                        countdown.setMinutes(Int(movement.minutes.rounded()))
                        turn = movement
                    }
                    .exclusively(before: SpatialTapGesture(coordinateSpace: .named(DialGeometry.coordinateSpace))
                        .onEnded { value in
                            guard let angle = dial.angle(at: value.location) else { return }
                            let clockwise = angle < 0 ? angle + 2 * .pi : angle
                            let mark = Int((clockwise * 30 / .pi).rounded())
                            countdown.setMinutes(mark == 0 ? 60 : mark)
                        }
                    )
            )
            .onChange(of: isTurning) { _, turning in
                if !turning { turn = nil }
            }
            .allowsHitTesting(countdown.canSetDuration)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("设定倒计时时长")
            .accessibilityValue("\(countdown.minutes) 分钟")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: _ = adjustMinutes(by: 1)
                case .decrement: _ = adjustMinutes(by: -1)
                @unknown default: break
                }
            }
            .accessibilityHidden(!countdown.canSetDuration)
            .position(dial.center)
    }
}

struct DialTurn {
    var minutes: Double
    var angle: Double?

    mutating func rotate(to nextAngle: Double?) {
        if let angle, let nextAngle {
            let delta = nextAngle - angle
            let shortestAngle = atan2(sin(delta), cos(delta))
            minutes = min(60, max(1, minutes + shortestAngle * 30 / .pi))
        }
        angle = nextAngle
    }
}

private struct DialGeometry {
    static let coordinateSpace = "dialCountdown"
    static let canvasSize: CGFloat = 256
    static let center = CGPoint(x: 125, y: 117)

    let size: CGFloat

    var scale: CGFloat { size / Self.canvasSize }
    var center: CGPoint { point(x: Self.center.x, y: Self.center.y) }

    func point(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(x: x * scale, y: y * scale)
    }

    func angle(at location: CGPoint) -> Double? {
        let x = location.x - center.x
        let y = center.y - location.y
        guard hypot(x, y) >= 32 * scale else { return nil }
        return atan2(Double(x), Double(y))
    }
}

private struct DialAdjustmentArea: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path(ellipseIn: rect)
        path.addPath(dialCircle(center: center, radius: rect.width * 32 / 176))
        return path
    }
}

private enum DialPalette {
    static let ink = Color(red: 0.13, green: 0.22, blue: 0.12)
    static let accent = Color(red: 0.25, green: 0.40, blue: 0.13)
    static let cream = Color(red: 1, green: 0.99, blue: 0.83)
    static let yellowGreen = Color(red: 0.79, green: 0.85, blue: 0.43)
    static let moss = Color(red: 0.38, green: 0.52, blue: 0.18)
    static let pine = Color(red: 0.19, green: 0.34, blue: 0.12)
}

private struct DialHousing: View {
    var body: some View {
        Canvas { context, size in
            let scale = size.width / DialGeometry.canvasSize
            var drawing = context
            drawing.scaleBy(x: scale, y: scale)

            let feet = Path { path in
                path.addRoundedRect(in: CGRect(x: 44, y: 207, width: 43, height: 32), cornerSize: CGSize(width: 14, height: 14))
                path.addRoundedRect(in: CGRect(x: 166, y: 207, width: 43, height: 32), cornerSize: CGSize(width: 14, height: 14))
            }
            drawing.drawLayer { layer in
                layer.addFilter(.shadow(color: DialPalette.ink.opacity(0.32), radius: 8, x: 2, y: 6))
                layer.fill(feet, with: .linearGradient(
                    Gradient(colors: [DialPalette.cream, DialPalette.yellowGreen, DialPalette.moss]),
                    startPoint: CGPoint(x: 76, y: 209), endPoint: CGPoint(x: 78, y: 242)
                ))
            }

            let shell = Path(ellipseIn: CGRect(x: 20, y: 13, width: 218, height: 218))
            drawing.drawLayer { layer in
                layer.addFilter(.shadow(color: DialPalette.ink.opacity(0.3), radius: 7, x: 3, y: 6))
                layer.fill(shell, with: .linearGradient(
                    Gradient(colors: [DialPalette.yellowGreen, Color(red: 0.53, green: 0.68, blue: 0.24), DialPalette.pine]),
                    startPoint: CGPoint(x: 67, y: 16), endPoint: CGPoint(x: 203, y: 232)
                ))
            }
            drawing.stroke(shell, with: .color(DialPalette.pine.opacity(0.45)), lineWidth: 1)

            let rim = dialCircle(center: DialGeometry.center, radius: 100)
            drawing.fill(rim, with: .linearGradient(
                Gradient(stops: [
                    .init(color: DialPalette.cream, location: 0),
                    .init(color: Color(red: 0.95, green: 0.96, blue: 0.70), location: 0.42),
                    .init(color: DialPalette.yellowGreen, location: 0.75),
                    .init(color: DialPalette.moss, location: 1),
                ]),
                startPoint: CGPoint(x: 74, y: 25), endPoint: CGPoint(x: 169, y: 214)
            ))
            drawing.stroke(rim, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.92), DialPalette.pine.opacity(0.48)]),
                startPoint: CGPoint(x: 60, y: 30), endPoint: CGPoint(x: 187, y: 218)
            ), lineWidth: 1.4)

            let collar = dialCircle(center: DialGeometry.center, radius: 90)
            drawing.fill(collar, with: .linearGradient(
                Gradient(colors: [DialPalette.pine, DialPalette.moss, DialPalette.cream]),
                startPoint: CGPoint(x: 99, y: 24), endPoint: CGPoint(x: 156, y: 210)
            ))

            let socketRim = Path(roundedRect: CGRect(x: 97, y: 12, width: 66, height: 17), cornerRadius: 8.5)
            drawing.fill(socketRim, with: .linearGradient(
                Gradient(colors: [DialPalette.moss, DialPalette.pine, DialPalette.yellowGreen]),
                startPoint: CGPoint(x: 130, y: 12), endPoint: CGPoint(x: 130, y: 30)
            ))
            let socket = Path(roundedRect: CGRect(x: 100, y: 12.5, width: 60, height: 13.5), cornerRadius: 6.75)
            drawing.fill(socket, with: .color(DialPalette.pine))
        }
    }
}

private struct DialFace: View {
    let fraction: Double

    var body: some View {
        Canvas { context, size in
            let scale = size.width / DialGeometry.canvasSize
            var drawing = context
            drawing.scaleBy(x: scale, y: scale)
            let center = DialGeometry.center
            let face = dialCircle(center: center, radius: 87.8)
            drawing.fill(face, with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 0.995, blue: 0.952), Color(red: 0.91, green: 0.92, blue: 0.83)]),
                startPoint: CGPoint(x: 90, y: 36), endPoint: CGPoint(x: 156, y: 205)
            ))
            drawing.stroke(face, with: .linearGradient(
                Gradient(colors: [DialPalette.pine.opacity(0.38), .white.opacity(0.82)]),
                startPoint: CGPoint(x: 92, y: 28), endPoint: CGPoint(x: 158, y: 206)
            ), lineWidth: 1.2)

            let progress = Path { path in
                if fraction >= 1 {
                    path.addPath(dialCircle(center: center, radius: 66.5))
                } else if fraction > 0 {
                    path.move(to: center)
                    path.addArc(center: center, radius: 66.5, startAngle: .degrees(-90),
                                endAngle: .degrees(fraction * 360 - 90), clockwise: false)
                    path.closeSubpath()
                }
            }
            drawing.fill(progress, with: .linearGradient(
                Gradient(colors: [Color(red: 0.75, green: 0.86, blue: 0.50), Color(red: 0.51, green: 0.70, blue: 0.29)]),
                startPoint: CGPoint(x: 94, y: 52), endPoint: CGPoint(x: 156, y: 181)
            ))
            drawing.stroke(progress, with: .color(DialPalette.accent.opacity(0.25)), lineWidth: 0.75)

            var minorTicks = Path()
            var majorTicks = Path()
            for minute in 0..<60 {
                let fraction = Double(minute) / 60
                let outer = dialPoint(center: center, radius: 66, fraction: fraction)
                if minute.isMultiple(of: 5) {
                    majorTicks.move(to: dialPoint(center: center, radius: 57, fraction: fraction))
                    majorTicks.addLine(to: outer)
                } else {
                    minorTicks.move(to: dialPoint(center: center, radius: 62.5, fraction: fraction))
                    minorTicks.addLine(to: outer)
                }
            }
            drawing.stroke(minorTicks, with: .color(DialPalette.ink.opacity(0.66)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            drawing.stroke(majorTicks, with: .color(DialPalette.ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

            let quarterMarks: [Int: Color] = [
                0: Color(red: 0.82, green: 0.77, blue: 0.89),
                15: Color(red: 0.96, green: 0.75, blue: 0.46),
                30: Color(red: 0.94, green: 0.86, blue: 0.50),
                45: Color(red: 0.72, green: 0.82, blue: 0.56),
            ]
            for minute in stride(from: 0, to: 60, by: 5) {
                let position = dialPoint(center: center, radius: 77, fraction: Double(minute) / 60)
                if let color = quarterMarks[minute] {
                    drawing.fill(dialCircle(center: position, radius: 9), with: .color(color))
                }
                drawing.draw(
                    Text(String(minute))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(DialPalette.ink),
                    at: position
                )
            }
        }
    }
}

private struct DialKnob: View {
    let fraction: Double

    var body: some View {
        Canvas { context, size in
            var drawing = context
            let scale = size.width / 74
            drawing.scaleBy(x: scale, y: scale)
            let center = CGPoint(x: 37, y: 36)
            let grip = dialCircle(center: CGPoint(x: 38.1, y: 38), radius: 36)
            drawing.drawLayer { layer in
                layer.addFilter(.shadow(color: DialPalette.ink.opacity(0.42), radius: 4, x: 2.5, y: 4))
                layer.fill(grip, with: .linearGradient(
                    Gradient(colors: [DialPalette.cream, DialPalette.yellowGreen, DialPalette.moss]),
                    startPoint: CGPoint(x: 20, y: 5), endPoint: CGPoint(x: 57, y: 68)
                ))
            }

            var ridges = Path()
            for ridge in 0..<36 {
                let angle = Double(ridge) / 36 + fraction
                ridges.move(to: dialPoint(center: center, radius: 32.5, fraction: angle))
                ridges.addLine(to: dialPoint(center: center, radius: 35.3, fraction: angle))
            }
            drawing.stroke(ridges, with: .color(DialPalette.accent.opacity(0.38)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))

            let crown = dialCircle(center: center, radius: 32.5)
            drawing.fill(crown, with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 1, blue: 0.91), DialPalette.cream, DialPalette.yellowGreen]),
                startPoint: CGPoint(x: 20, y: 8), endPoint: CGPoint(x: 54, y: 70)
            ))
            drawing.stroke(crown, with: .linearGradient(
                Gradient(colors: [.white, DialPalette.moss.opacity(0.66)]),
                startPoint: CGPoint(x: 21, y: 7), endPoint: CGPoint(x: 57, y: 65)
            ), lineWidth: 1.15)

            let pointer = Path { path in
                path.move(to: dialPoint(center: center, radius: 28.5, fraction: fraction))
                path.addLine(to: dialPoint(center: center, radius: 34.5, fraction: fraction))
            }
            drawing.stroke(pointer, with: .color(DialPalette.accent), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
    }
}

private struct DialPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct DialResetButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    let scale: CGFloat
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed

        ZStack {
            Capsule()
                .fill(.linearGradient(
                    colors: [DialPalette.yellowGreen, DialPalette.moss, DialPalette.pine],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: 55 * scale, height: 20 * scale)
                .offset(y: 2 * scale)
                .shadow(color: DialPalette.pine.opacity(0.44), radius: 1.5 * scale, x: 0, y: scale)

            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: 11 * scale, weight: .bold))
                .foregroundStyle(DialPalette.ink.opacity(isEnabled ? 1 : 0.57))
                .frame(width: 54 * scale, height: 17 * scale)
                .background {
                    Capsule()
                        .fill(.linearGradient(
                            colors: [DialPalette.cream, DialPalette.yellowGreen],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .strokeBorder(.white.opacity(0.52), lineWidth: 0.75 * scale)
                        .brightness(isPressed ? -0.07 : 0)
                }
                .offset(y: (isPressed && !reduceMotion ? 1 : -2) * scale)
        }
        .frame(width: 70 * scale, height: 35 * scale)
        .contentShape(Rectangle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isPressed)
    }
}

private func dialCircle(center: CGPoint, radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
}

private func dialPoint(center: CGPoint, radius: CGFloat, fraction: Double) -> CGPoint {
    let angle = fraction * 2 * .pi
    return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
}
