import AppKit
import Combine
import SwiftUI

// MARK: - Responsive Native Liquid Glass Widgets

struct NativeGlassClockWidget: View {
    let now: Date
    let accent: Color
    let clockStyle: String
    let surface: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let isClear = (surface == "clear")
        let cardContent = Group {
            if clockStyle == "analog" {
                analogContent(isClear: isClear)
            } else {
                digitalContent(isClear: isClear)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        if isClear {
            cardContent
                .shadow(color: .black.opacity(0.28), radius: 10, y: 3)
        } else {
            cardContent
                .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func digitalContent(isClear: Bool) -> some View {
        let isCompact = height < 145 || width < 210
        let timeFontSize = max(28, min(width * 0.24, height * (isCompact ? 0.50 : 0.36), 88))

        return VStack(alignment: .leading, spacing: isCompact ? 3 : 6) {
            if !isCompact {
                Text(greetingText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                    .lineLimit(1)
            }

            Text(now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                .font(.system(size: timeFontSize, weight: .bold, design: .rounded))
                .foregroundStyle(isClear ? .white : .primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(now.formatted(.dateTime.month().day().weekday(.wide)))
                .font(.system(size: isCompact ? 11.5 : 13, weight: .medium))
                .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                .lineLimit(1)
        }
        .padding(isCompact ? 14 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func analogContent(isClear: Bool) -> some View {
        let dialSize = max(72, min(width, height) - 30)
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .second], from: now)
        let sec = Double(comps.second ?? 0)
        let minVal = Double(comps.minute ?? 0) + sec / 60.0
        let hourVal = Double((comps.hour ?? 0) % 12) + minVal / 60.0

        return HStack(spacing: 14) {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 4
                let strokeColor: Color = isClear ? .white : .primary

                let outer = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.stroke(outer, with: .color(strokeColor.opacity(0.24)), lineWidth: 1.5)

                for i in 0..<12 {
                    let angle = (Double(i) / 12.0) * 2.0 * .pi - .pi / 2.0
                    let isQuarter = (i % 3 == 0)
                    let innerR = radius - (isQuarter ? 9 : 5)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * innerR, y: center.y + CGFloat(sin(angle)) * innerR))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * (radius - 2), y: center.y + CGFloat(sin(angle)) * (radius - 2)))
                    context.stroke(tick, with: .color(strokeColor.opacity(isQuarter ? 0.85 : 0.4)), lineWidth: isQuarter ? 2 : 1.2)
                }

                let hourAngle = (hourVal / 12.0) * 2.0 * .pi - .pi / 2.0
                var hourHand = Path()
                hourHand.move(to: center)
                hourHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(hourAngle)) * radius * 0.52, y: center.y + CGFloat(sin(hourAngle)) * radius * 0.52))
                context.stroke(hourHand, with: .color(strokeColor), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

                let minAngle = (minVal / 60.0) * 2.0 * .pi - .pi / 2.0
                var minHand = Path()
                minHand.move(to: center)
                minHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(minAngle)) * radius * 0.74, y: center.y + CGFloat(sin(minAngle)) * radius * 0.74))
                context.stroke(minHand, with: .color(strokeColor.opacity(0.9)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                let secAngle = (sec / 60.0) * 2.0 * .pi - .pi / 2.0
                var secHand = Path()
                secHand.move(to: center)
                secHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(secAngle)) * radius * 0.82, y: center.y + CGFloat(sin(secAngle)) * radius * 0.82))
                context.stroke(secHand, with: .color(accent), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

                let pin = Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7))
                context.fill(pin, with: .color(accent))
            }
            .frame(width: dialSize, height: dialSize)

            if width >= 250 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greetingText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                        .lineLimit(1)
                    Text(now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(isClear ? .white : .primary)
                        .monospacedDigit()
                    Text(now.formatted(.dateTime.month().day().weekday(.abbreviated)))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isClear ? Color.white.opacity(0.82) : .secondary)
                }
            }
        }
        .padding(14)
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: now)
        switch hour {
        case 5..<12: return "早安，开始今天的专注"
        case 12..<14: return "午间小憩，注意护眼"
        case 14..<18: return "下午好，保持节奏"
        default: return "晚上好，轻松收尾"
        }
    }
}

struct NativeGlassTimerWidget: View {
    let accent: Color
    let initialMode: String
    let initialMinutes: Int
    let width: CGFloat
    let height: CGFloat
    let onPersistPreferences: (String, Int) -> Void
    let onFocusStateChanged: ((Bool) -> Void)?
    let onFocusCompleted: (() -> Void)?

    @State private var mode: String
    @State private var timerMinutes: Int
    @State private var remainingSec: Int
    @State private var elapsedSec: Int = 0
    @State private var isRunning = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let presetMinutes = [5, 10, 15, 25, 45]

    init(
        accent: Color,
        initialMode: String,
        initialMinutes: Int,
        width: CGFloat,
        height: CGFloat,
        onPersistPreferences: @escaping (String, Int) -> Void,
        onFocusStateChanged: ((Bool) -> Void)? = nil,
        onFocusCompleted: (() -> Void)? = nil
    ) {
        self.accent = accent
        self.initialMode = initialMode
        let clampedMinutes = max(1, min(180, initialMinutes))
        self.initialMinutes = clampedMinutes
        self.width = width
        self.height = height
        self.onPersistPreferences = onPersistPreferences
        self.onFocusStateChanged = onFocusStateChanged
        self.onFocusCompleted = onFocusCompleted
        _mode = State(initialValue: initialMode == "stopwatch" ? "stopwatch" : "countdown")
        _timerMinutes = State(initialValue: clampedMinutes)
        _remainingSec = State(initialValue: clampedMinutes * 60)
    }

    private var isStopwatch: Bool { mode == "stopwatch" }

    var body: some View {
        let total = max(1, timerMinutes * 60)
        let isFinished = !isStopwatch && remainingSec == 0
        let progress: Double = isStopwatch
            ? Double(elapsedSec % 60) / 60.0
            : (remainingSec == 0 ? 1.0 : Double(remainingSec) / Double(total))
        let displaySec = isStopwatch ? elapsedSec : remainingSec
        let isCompact = height < 245 || width < 225
        let ringDiameter = max(72, min(width - 48, height - 134, 168))

        VStack(spacing: isCompact ? 7 : 10) {
            HStack(spacing: 4) {
                modeChip("倒计时", target: "countdown")
                modeChip("正计时", target: "stopwatch")
            }
            .padding(3)
            .background(Color.primary.opacity(0.07), in: Capsule())

            if isCompact {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatClock(displaySec))
                            .font(.system(size: max(22, min(width * 0.15, 34)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(statusLabel(isFinished: isFinished))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isFinished ? .orange : .secondary)
                    }
                    Spacer(minLength: 4)
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .tint(isFinished ? .orange : accent)
                        .scaleEffect(0.85)
                }
            } else {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.12), lineWidth: 7.5)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            isFinished ? Color.orange : accent,
                            style: StrokeStyle(lineWidth: 7.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: progress)

                    VStack(spacing: 2) {
                        Text(formatClock(displaySec))
                            .font(.system(size: max(20, min(ringDiameter * 0.24, 36)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(statusLabel(isFinished: isFinished))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isFinished ? .orange : .secondary)
                    }
                }
                .frame(width: ringDiameter, height: ringDiameter)
            }

            if !isStopwatch && width >= 220 {
                if isRunning || (remainingSec < total && !isFinished) {
                    HStack(spacing: 8) {
                        extendChip("+1分", deltaMinutes: 1)
                        extendChip("+5分", deltaMinutes: 5)
                    }
                } else {
                    HStack(spacing: 4) {
                        ForEach(presetMinutes, id: \.self) { mins in
                            presetChip(mins)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    if !isStopwatch && remainingSec == 0 {
                        remainingSec = timerMinutes * 60
                    }
                    isRunning.toggle()
                } label: {
                    Label(
                        primaryActionTitle(isFinished: isFinished, total: total),
                        systemImage: isRunning ? "pause.fill" : "play.fill"
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, isCompact ? 6 : 8)
                    .background(isFinished ? Color.orange : accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    isRunning = false
                    if isStopwatch {
                        elapsedSec = 0
                    } else {
                        remainingSec = timerMinutes * 60
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: isCompact ? 28 : 32, height: isCompact ? 28 : 32)
                        .background(Color.primary.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isResetDisabled(total: total))
                .opacity(isResetDisabled(total: total) ? 0.45 : 1)
            }
        }
        .padding(isCompact ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: isRunning) { _, running in
            onFocusStateChanged?(running)
        }
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if isStopwatch {
                elapsedSec += 1
            } else if remainingSec > 0 {
                remainingSec -= 1
                if remainingSec == 0 {
                    isRunning = false
                    NSSound.beep()
                    onFocusCompleted?()
                }
            }
        }
    }

    private func modeChip(_ title: String, target: String) -> some View {
        Button(title) {
            guard mode != target else { return }
            isRunning = false
            mode = target
            onPersistPreferences(mode, timerMinutes)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(mode == target ? accent.opacity(0.24) : Color.clear, in: Capsule())
    }

    private func presetChip(_ mins: Int) -> some View {
        Button("\(mins)分") {
            timerMinutes = mins
            remainingSec = mins * 60
            isRunning = false
            onPersistPreferences(mode, mins)
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            timerMinutes == mins ? accent.opacity(0.24) : Color.primary.opacity(0.08),
            in: Capsule()
        )
    }

    private func extendChip(_ label: String, deltaMinutes: Int) -> some View {
        Button(label) {
            let next = min(720, timerMinutes + deltaMinutes)
            let added = next - timerMinutes
            timerMinutes = next
            remainingSec += added * 60
        }
        .buttonStyle(.plain)
        .font(.system(size: 11.5, weight: .semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(accent.opacity(0.22), in: Capsule())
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

    private func statusLabel(isFinished: Bool) -> String {
        if isStopwatch {
            return isRunning ? "正计时进行中" : (elapsedSec > 0 ? "已暂停" : "自由计时")
        }
        return isRunning ? "专注进行中" : (isFinished ? "时间到啦" : "\(timerMinutes) 分钟倒计时")
    }

    private func primaryActionTitle(isFinished: Bool, total: Int) -> String {
        if isRunning { return "暂停" }
        if isStopwatch { return elapsedSec > 0 ? "继续" : "开始" }
        if isFinished { return "再来一次" }
        return remainingSec < total ? "继续" : "开始"
    }

    private func isResetDisabled(total: Int) -> Bool {
        if isStopwatch { return !isRunning && elapsedSec == 0 }
        return !isRunning && remainingSec == total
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
