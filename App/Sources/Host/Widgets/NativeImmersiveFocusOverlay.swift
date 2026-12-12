import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Local Keyboard Shortcut Monitor for Dark Stage (Focus + StandBy Clock)

@MainActor
private final class ImmersiveFocusKeyMonitor: ObservableObject {
    private nonisolated(unsafe) var monitor: Any?
    var onKey: ((UInt16) -> Bool)?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty else { return event }
            if event.window?.attachedSheet != nil { return event }
            if let responder = event.window?.firstResponder, responder is NSTextView {
                return event
            }
            if self.onKey?(event.keyCode) == true {
                return nil
            }
            return event
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

// MARK: - Unified Full-Screen Dark Stage (Immersive Focus Countdown / Count-Up + Idle StandBy Clock)

/// 全屏暗场舞台：统一承载「专注走时（倒计时 / 正计时）」与「空闲待机大时钟」。
/// 专注走时下通过 5px 微光点、数字微色温漂移、2pt 丝线和大饼三态动作（趴下/抬头/站起）做极轻状态表达；
/// 空闲待机下以同款低对比度大时钟安静报时，大饼角落打盹，并可无缝一键切入倒计时或正计时。
@MainActor
struct NativeImmersiveFocusOverlay: View {
    @ObservedObject var focusService: FocusSessionService
    @ObservedObject private var companion: FocusCompanion
    @ObservedObject var dabing: DabingCompanionService
    @ObservedObject private var weatherService = DesktopWeatherService.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @StateObject private var keyMonitor = ImmersiveFocusKeyMonitor()
    @State private var isHudVisible: Bool = true
    @State private var isHoveringControls: Bool = false
    @State private var showCompanionPopover: Bool = false
    @State private var showTransientStateLabel: Bool = false
    @State private var overtimeGlowBoost: Bool = false
    @State private var lastPointerPoint: CGPoint? = nil
    @State private var dabingPostureChangedAt: Date? = nil

    @State private var hudHideTask: Task<Void, Never>?
    @State private var transientLabelTask: Task<Void, Never>?
    @State private var overtimePulseTask: Task<Void, Never>?

    init(
        focusService: FocusSessionService,
        dabing: DabingCompanionService
    ) {
        self.focusService = focusService
        self.companion = focusService.companion
        self.dabing = dabing
    }

    private var isFocusRunning: Bool { focusService.isImmersiveActive }
    private var isRestRunning: Bool { focusService.isRestImmersiveActive }
    private var isCountUp: Bool { focusService.timerMode == .countUp }
    private var currentState: FocusClockState { focusService.currentState }
    private var targetMs: Double { focusService.targetMs }
    private var hudEffectiveVisible: Bool { isHudVisible || showCompanionPopover }

    private var shouldShowDimDabingSilhouette: Bool {
        dabing.profile.visible && dabing.profile.settings.focusBehavior != .hide
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
                let nowSec = timeline.date.timeIntervalSinceReferenceDate
                let elapsedMs = isFocusRunning ? focusService.currentElapsedMs() : 0
                let isOvertime = isFocusRunning && !isCountUp && elapsedMs >= targetMs
                let liveSegments = isFocusRunning ? focusService.buildLiveSegments(elapsedMs: elapsedMs) : []
                let restRemainingMs = isRestRunning ? focusService.currentRestRemainingMs(now: timeline.date) : 0
                let restProgress = isRestRunning ? focusService.currentRestProgress(now: timeline.date) : 0
                let digits: FocusClockDigits = {
                    if isRestRunning {
                        return FocusClockEngine.splitCountdown(remainingMs: restRemainingMs)
                    }
                    if !isFocusRunning {
                        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: timeline.date)
                        return FocusClockDigits(
                            prefix: "",
                            hours: String(format: "%02d", comps.hour ?? 0),
                            minutes: String(format: "%02d", comps.minute ?? 0),
                            seconds: String(format: "%02d", comps.second ?? 0)
                        )
                    }
                    if isCountUp {
                        return FocusClockEngine.splitCountUp(elapsedMs: elapsedMs)
                    }
                    return isOvertime
                        ? FocusClockEngine.splitOvertime(overtimeMs: elapsedMs - targetMs)
                        : FocusClockEngine.splitCountdown(remainingMs: targetMs - elapsedMs)
                }()

                ZStack {
                    // 1. Deep velvet dark backdrop + ultra-subtle state ambient glow
                    darkBackdropLayer(size: geo.size, isOvertime: isOvertime, nowSec: nowSec)

                    // 2. Optional ultra-dim Dabing corner silhouette
                    //    StandBy / Rest: curled asleep; Focus: curled/head-up/standing-up
                    if shouldShowDimDabingSilhouette {
                        dimDabingCornerSilhouette
                    }

                    // 3. Center hero stage (Focus Clock OR Rest Countdown OR Idle StandBy Clock)
                    if isFocusRunning {
                        centerFocusClockStage(
                            size: geo.size,
                            digits: digits,
                            segments: liveSegments,
                            elapsedMs: elapsedMs,
                            isOvertime: isOvertime,
                            nowSec: nowSec
                        )
                    } else if isRestRunning {
                        centerRestClockStage(
                            size: geo.size,
                            digits: digits,
                            progress: restProgress,
                            nowSec: nowSec
                        )
                    } else {
                        centerStandbyClockStage(
                            size: geo.size,
                            digits: digits,
                            date: timeline.date,
                            nowSec: nowSec
                        )
                    }

                    // 4. Auto-hiding whisper HUD (top bar + bottom minimal dock)
                    VStack(spacing: 0) {
                        if isFocusRunning {
                            topFocusWhisperBar(wallClockDate: timeline.date)
                                .padding(.top, 22)
                                .padding(.horizontal, 28)
                        } else if isRestRunning {
                            topRestWhisperBar(wallClockDate: timeline.date)
                                .padding(.top, 22)
                                .padding(.horizontal, 28)
                        } else {
                            topStandbyWhisperBar
                                .padding(.top, 22)
                                .padding(.horizontal, 28)
                        }

                        Spacer(minLength: 0)

                        if isFocusRunning {
                            bottomFocusWhisperDock(isOvertime: isOvertime)
                                .padding(.bottom, 26)
                                .padding(.horizontal, 24)
                        } else if isRestRunning {
                            bottomRestWhisperDock
                                .padding(.bottom, 26)
                                .padding(.horizontal, 24)
                        } else {
                            bottomStandbyWhisperDock
                                .padding(.bottom, 26)
                                .padding(.horizontal, 24)
                        }
                    }
                    .opacity(hudEffectiveVisible ? 1 : 0)
                    .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.42), value: hudEffectiveVisible)
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case let .active(pt):
                        if let prev = lastPointerPoint {
                            let dist = hypot(pt.x - prev.x, pt.y - prev.y)
                            if dist >= 3.5 {
                                lastPointerPoint = pt
                                revealHudAndScheduleHide(delaySeconds: 2.5)
                            }
                        } else {
                            lastPointerPoint = pt
                        }
                    case .ended:
                        lastPointerPoint = nil
                        if !isHoveringControls && !showCompanionPopover {
                            scheduleHudHide(delaySeconds: 1.6)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            revealHudAndScheduleHide(delaySeconds: 1.8)
            startKeyboardShortcuts()
            weatherService.ensureStarted()
        }
        .onDisappear {
            keyMonitor.stop()
            hudHideTask?.cancel()
            transientLabelTask?.cancel()
            overtimePulseTask?.cancel()
        }
        .onChange(of: focusService.currentState) { _, _ in
            guard isFocusRunning else { return }
            flashTransientStateLabel()
            dabingPostureChangedAt = Date()
        }
        .onChange(of: focusService.screen) { _, _ in
            dabingPostureChangedAt = Date()
            revealHudAndScheduleHide(delaySeconds: 1.8)
        }
        .onChange(of: focusService.overtimePulseNonce) { _, _ in
            triggerOvertimeGentleBreath()
        }
        .onChange(of: showCompanionPopover) { _, open in
            if open {
                hudHideTask?.cancel()
                isHudVisible = true
            } else {
                scheduleHudHide(delaySeconds: 2.2)
            }
        }
    }

    // MARK: - 1. Deep Dark Field Backdrop

    private func darkBackdropLayer(size: CGSize, isOvertime: Bool, nowSec: Double) -> some View {
        let baseGlow: Color = {
            if isRestRunning {
                return FocusClockPalette.immersiveRestGlow
            }
            if !isFocusRunning {
                return Color(red: 0.16, green: 0.34, blue: 0.40).opacity(0.32)
            }
            if isOvertime && currentState == .focus {
                return FocusClockPalette.immersiveOvertimeGlow
            }
            return currentState.immersiveAmbientGlowColor
        }()

        // Smooth meditative breathing wave (unclipped opacity + radius expansion)
        let breathWave: Double = {
            if reduceMotion { return 0.5 }
            if !isFocusRunning {
                return 0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 6.8))
            }
            switch currentState {
            case .focus:
                let period = isOvertime ? 5.6 : 6.4
                return 0.5 + 0.5 * sin(nowSec * (2.0 * .pi / period))
            case .distracted:
                return 0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 4.2))
            case .interrupted:
                return 0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 8.0))
            }
        }()

        let breatheOpacityFactor: Double = {
            if reduceMotion { return 0.72 }
            if !isFocusRunning {
                return 0.46 + 0.44 * breathWave
            }
            switch currentState {
            case .focus:
                return 0.48 + 0.46 * breathWave
            case .distracted:
                return 0.42 + 0.54 * breathWave
            case .interrupted:
                return 0.64 + 0.22 * breathWave
            }
        }()

        let breatheRadiusScale: CGFloat = {
            if reduceMotion { return 0.52 }
            if !isFocusRunning {
                return CGFloat(0.47 + 0.12 * breathWave)
            }
            switch currentState {
            case .focus:
                return CGFloat(0.48 + 0.12 * breathWave)
            case .distracted:
                return CGFloat(0.45 + 0.16 * breathWave)
            case .interrupted:
                return CGFloat(0.49 + 0.05 * breathWave)
            }
        }()

        let glowRadius = min(size.width, size.height) * (overtimeGlowBoost ? 0.68 : breatheRadiusScale)
        let effectiveStrength = overtimeGlowBoost ? 1.0 : breatheOpacityFactor

        return ZStack {
            FocusClockPalette.immersiveBackdrop.opacity(0.94)

            RadialGradient(
                stops: [
                    .init(color: baseGlow.opacity(effectiveStrength), location: 0.0),
                    .init(color: baseGlow.opacity(0.58 * effectiveStrength), location: 0.36),
                    .init(color: baseGlow.opacity(0.20 * effectiveStrength), location: 0.70),
                    .init(color: Color.clear, location: 1.0),
                ],
                center: .center,
                startRadius: 8,
                endRadius: max(200, glowRadius)
            )
            .animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.2), value: currentState)
            .animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.2), value: isOvertime)
            .animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.2), value: isFocusRunning)
            .animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.2), value: isRestRunning)
            .animation(.easeInOut(duration: reduceMotion ? 0.2 : 1.1), value: overtimeGlowBoost)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - 2. Optional Ultra-Dim Dabing Corner Silhouette (StandBy Sleep + Focus 3-State Postures)

    private var dimDabingCornerSilhouette: some View {
        let cw = dabing.effectiveCanvasWidth
        let ch = dabing.effectiveCanvasHeight

        let effectiveState: FocusClockState = isFocusRunning ? currentState : .focus
        // 待机 / 专注中 → 趴下；走神了 → 抬起头；等一下 → 站起来
        let poseMode: DabingPetMode = {
            switch effectiveState {
            case .focus: return .sleep
            case .distracted: return .curious
            case .interrupted: return .rest
            }
        }()
        let isStandingUp = (effectiveState == .interrupted)
        let isCurledOnSpot = !isStandingUp
        let poseFlipX = isStandingUp
        let poseLookOffset: CGPoint = {
            switch effectiveState {
            case .focus: return .zero
            case .distracted: return CGPoint(x: -0.38, y: -0.26)
            case .interrupted: return CGPoint(x: -0.28, y: -0.12)
            }
        }()
        let silhouetteOpacity: Double = {
            switch effectiveState {
            case .focus: return 0.16
            case .distracted: return 0.24
            case .interrupted: return 0.24
            }
        }()
        let silhouetteSaturation: Double = effectiveState == .focus ? 0.22 : 0.34
        let silhouetteBrightness: Double = effectiveState == .focus ? -0.18 : -0.12

        var poseSettings = dabing.profile.settings
        poseSettings.anglePreference = isStandingUp ? .side : .curled
        poseSettings.enableEyeTracking = true

        return VStack {
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    let bounceAge: Double? = {
                        guard !reduceMotion, let changedAt = dabingPostureChangedAt else { return nil }
                        let age = timeline.date.timeIntervalSince(changedAt)
                        return (age >= 0 && age < 0.65) ? age : nil
                    }()

                    DabingSpriteCanvas(
                        timeSec: timeline.date.timeIntervalSinceReferenceDate,
                        mode: poseMode,
                        fetchPhase: .idle,
                        focusActive: true,
                        isPerchedOnFocus: isCurledOnSpot,
                        settings: poseSettings,
                        scarf: dabing.scarfStyle,
                        outfitId: dabing.profile.outfitId,
                        flipX: poseFlipX,
                        isDragging: false,
                        forestWalkPhase: nil,
                        forestDrawScale: nil,
                        dragSwingAngle: 0,
                        landingBounceAge: bounceAge,
                        pawSwatAge: nil,
                        lookOffset: poseLookOffset,
                        actionElapsed: 0,
                        snackFlight: nil,
                        particles: []
                    )
                    .frame(width: cw, height: ch)
                }
                .scaleEffect(0.72, anchor: .bottomTrailing)
                .saturation(silhouetteSaturation)
                .brightness(silhouetteBrightness)
                .opacity(silhouetteOpacity)
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45), value: effectiveState)
                .padding(.trailing, 26)
                .padding(.bottom, 18)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 3A. Center Hero Stage — Focus Clock (Countdown & Count-Up)

    private func centerFocusClockStage(
        size: CGSize,
        digits: FocusClockDigits,
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isOvertime: Bool,
        nowSec: Double
    ) -> some View {
        let hasHours = digits.hours != nil
        let widthFactor: CGFloat = hasHours ? 0.122 : 0.165
        let clockFontSize = min(max(78, min(size.width * widthFactor, size.height * 0.28)), hasHours ? 148 : 184)
        let digitColor: Color = (isOvertime && currentState == .focus)
            ? FocusClockPalette.immersiveOvertimeDigit
            : currentState.immersiveDigitColor
        let dotColor: Color = (isOvertime && currentState == .focus)
            ? FocusClockPalette.immersiveOvertimeDot
            : currentState.immersiveDotColor

        let colonOpacity: Double = {
            if reduceMotion {
                return currentState == .interrupted ? 0.42 : 0.78
            }
            switch currentState {
            case .focus:
                return 0.62 + 0.24 * (0.5 + 0.5 * sin(nowSec * .pi))
            case .distracted:
                return 0.48 + 0.26 * (0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 4.6)))
            case .interrupted:
                return 0.38
            }
        }()

        let dotPulse: (opacity: Double, scale: CGFloat) = {
            if reduceMotion {
                return (currentState == .interrupted ? 0.48 : 0.58, 1.0)
            }
            switch currentState {
            case .focus:
                return (0.54, 1.0)
            case .distracted:
                let wave = 0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 4.6))
                return (0.34 + 0.40 * wave, CGFloat(0.92 + 0.16 * wave))
            case .interrupted:
                return (0.48, 1.0)
            }
        }()

        let stateWhisperText: String = {
            if isOvertime && currentState == .focus {
                return "已达目标"
            }
            return currentState.label
        }()

        let showMicroLabel = showTransientStateLabel || hudEffectiveVisible
        let threadWidth = min(264, max(168, size.width * 0.23))

        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if !digits.prefix.isEmpty {
                    Text(digits.prefix)
                        .font(.system(size: clockFontSize * 0.72, weight: .ultraLight, design: .rounded))
                        .padding(.trailing, clockFontSize * 0.03)
                }
                if let hours = digits.hours {
                    Text(hours)
                    Text(":")
                        .opacity(colonOpacity)
                        .padding(.horizontal, clockFontSize * 0.015)
                        .offset(y: -clockFontSize * 0.045)
                }
                Text(digits.minutes)
                Text(":")
                    .opacity(colonOpacity)
                    .padding(.horizontal, clockFontSize * 0.015)
                    .offset(y: -clockFontSize * 0.045)
                Text(digits.seconds)
            }
            .font(.system(size: clockFontSize, weight: .light, design: .rounded))
            .monospacedDigit()
            .tracking(-clockFontSize * 0.018)
            .foregroundStyle(digitColor)
            .shadow(
                color: dotColor.opacity(overtimeGlowBoost ? 0.32 : 0.06),
                radius: overtimeGlowBoost ? 28 : 14
            )
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.85), value: currentState)
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.85), value: isOvertime)
            .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.9), value: overtimeGlowBoost)
            .contentShape(Rectangle())
            .onTapGesture {
                focusService.toggleFocusDistractedQuickly()
            }
            .accessibilityLabel("专注时钟 \(digits.prefix)\(digits.hours.map { "\($0)小时" } ?? "")\(digits.minutes)分\(digits.seconds)秒，当前\(stateWhisperText)")
            .accessibilityHint("轻点切换专注中与走神了")

            // 5px ultra-subtle state micro-dot (text-free when silent)
            HStack(spacing: 7) {
                Circle()
                    .fill(dotColor.opacity(dotPulse.opacity))
                    .frame(width: 5, height: 5)
                    .scaleEffect(dotPulse.scale)
                    .shadow(color: dotColor.opacity(dotPulse.opacity * 0.75), radius: 5)

                if showMicroLabel {
                    Text(stateWhisperText)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(digitColor.opacity(0.62))
                        .transition(.opacity)
                }
            }
            .frame(height: 18)
            .padding(.top, 14)
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.45), value: showMicroLabel)
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.65), value: currentState)

            // 2pt breathing thread: countdown progress OR count-up live focus trajectory
            breathingProgressThread(
                segments: segments,
                elapsedMs: elapsedMs,
                isOvertime: isOvertime,
                isCountUpTrajectory: isCountUp,
                width: threadWidth,
                headColor: dotColor,
                nowSec: nowSec
            )
            .padding(.top, 18)
        }
        .offset(y: -8)
    }

    // MARK: - 3A-Rest. Center Hero Stage — Rest Alarm Countdown

    private func centerRestClockStage(
        size: CGSize,
        digits: FocusClockDigits,
        progress: Double,
        nowSec: Double
    ) -> some View {
        let clockFontSize = min(max(78, min(size.width * 0.165, size.height * 0.28)), 184)
        let digitColor = FocusClockPalette.immersiveRestDigit
        let dotColor = FocusClockPalette.immersiveRestDot
        let colonOpacity: Double = reduceMotion
            ? 0.72
            : (0.58 + 0.24 * (0.5 + 0.5 * sin(nowSec * .pi)))
        let dotBreath: Double = reduceMotion
            ? 0.65
            : (0.48 + 0.32 * (0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 5.4))))
        let threadWidth = min(264, max(168, size.width * 0.23))

        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(digits.minutes)
                Text(":")
                    .opacity(colonOpacity)
                    .padding(.horizontal, clockFontSize * 0.015)
                    .offset(y: -clockFontSize * 0.045)
                Text(digits.seconds)
            }
            .font(.system(size: clockFontSize, weight: .light, design: .rounded))
            .monospacedDigit()
            .tracking(-clockFontSize * 0.018)
            .foregroundStyle(digitColor)
            .shadow(color: dotColor.opacity(0.10), radius: 16)
            .accessibilityLabel("休息倒计时 \(digits.minutes)分\(digits.seconds)秒")

            HStack(spacing: 7) {
                Circle()
                    .fill(dotColor.opacity(dotBreath))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: dotColor.opacity(dotBreath * 0.8), radius: 5)
                Text("休息中 · 看看远处活动一下")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(digitColor.opacity(0.68))
            }
            .frame(height: 24)
            .padding(.top, 14)

            // 2pt calm rest progress thread
            Canvas { ctx, canvasSize in
                let trackH: CGFloat = 2.0
                let y = (canvasSize.height - trackH) * 0.5
                let trackRect = CGRect(x: 0, y: y, width: canvasSize.width, height: trackH)
                let trackPath = Path(roundedRect: trackRect, cornerRadius: 1)
                ctx.fill(trackPath, with: .color(Color.white.opacity(0.07)))

                let filledW = canvasSize.width * CGFloat(min(1.0, max(0.0, progress)))
                if filledW > 0.5 {
                    let fillRect = CGRect(x: 0, y: y, width: filledW, height: trackH)
                    ctx.fill(Path(roundedRect: fillRect, cornerRadius: 1), with: .color(FocusClockPalette.immersiveRestProgress))

                    let hy = canvasSize.height * 0.5
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: filledW - 3.2, y: hy - 3.2, width: 6.4, height: 6.4)),
                        with: .color(dotColor.opacity(0.32))
                    )
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: filledW - 1.5, y: hy - 1.5, width: 3.0, height: 3.0)),
                        with: .color(dotColor.opacity(0.75))
                    )
                }
            }
            .frame(width: threadWidth, height: 12)
            .padding(.top, 18)
        }
        .offset(y: -8)
        .contentShape(Rectangle())
        .onTapGesture {
            revealHudAndScheduleHide(delaySeconds: 3.0)
        }
    }

    // MARK: - 3B. Center Hero Stage — Idle StandBy Clock

    private func centerStandbyClockStage(
        size: CGSize,
        digits: FocusClockDigits,
        date: Date,
        nowSec: Double
    ) -> some View {
        let clockFontSize = min(max(82, min(size.width * 0.132, size.height * 0.27)), 156)
        let digitColor = Color(red: 0.90, green: 0.90, blue: 0.88).opacity(0.84)
        let secondsColor = Color(red: 0.90, green: 0.90, blue: 0.88).opacity(0.56)
        let colonOpacity: Double = reduceMotion
            ? 0.68
            : (0.52 + 0.26 * (0.5 + 0.5 * sin(nowSec * .pi)))
        let hourText = digits.hours ?? "00"

        return VStack(spacing: 0) {
            // Serene Chinese date + subtle weather centered above the big clock
            HStack(spacing: 10) {
                Text(FocusClockEngine.formatChineseDate(date, wideWeekday: true))
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(Color.white.opacity(0.42))

                if weatherService.isEnabled, let weather = weatherService.snapshot {
                    Text("·")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.24))

                    HStack(spacing: 5) {
                        Image(systemName: weather.symbolName)
                            .font(.system(size: 14.5, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.46))
                        Text("\(weather.conditionText) \(weather.temperatureC)°")
                            .font(.system(size: 15.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.42))
                    }
                    .transition(.opacity)
                }
            }
            .padding(.bottom, 8)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(hourText)
                Text(":")
                    .opacity(colonOpacity)
                    .padding(.horizontal, clockFontSize * 0.015)
                    .offset(y: -clockFontSize * 0.045)
                Text(digits.minutes)
                Text(":")
                    .foregroundStyle(secondsColor)
                    .opacity(colonOpacity)
                    .padding(.horizontal, clockFontSize * 0.015)
                    .offset(y: -clockFontSize * 0.045)
                Text(digits.seconds)
                    .foregroundStyle(secondsColor)
            }
            .font(.system(size: clockFontSize, weight: .light, design: .rounded))
            .monospacedDigit()
            .tracking(-clockFontSize * 0.018)
            .foregroundStyle(digitColor)
            .shadow(color: Color.white.opacity(0.05), radius: 16)
            .accessibilityLabel("当前时间 \(hourText)点\(digits.minutes)分\(digits.seconds)秒")
        }
        .offset(y: -10)
        .contentShape(Rectangle())
        .onTapGesture {
            revealHudAndScheduleHide(delaySeconds: 3.0)
        }
    }

    private func breathingProgressThread(
        segments: [FocusSessionSegment],
        elapsedMs: Double,
        isOvertime: Bool,
        isCountUpTrajectory: Bool,
        width: CGFloat,
        headColor: Color,
        nowSec: Double
    ) -> some View {
        let denom: Double = isCountUpTrajectory
            ? max(1.0, elapsedMs)
            : max(targetMs, max(1.0, elapsedMs))
        let headFrac: Double = isCountUpTrajectory
            ? (elapsedMs > 150 ? 1.0 : 0.0)
            : min(1.0, max(0.0, elapsedMs / denom))
        let rightBreath: Double = reduceMotion
            ? 0.65
            : (0.42 + 0.34 * (0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 3.6))))

        return Canvas { ctx, size in
            let trackH: CGFloat = 2.0
            let y = (size.height - trackH) * 0.5
            let trackRect = CGRect(x: 0, y: y, width: size.width, height: trackH)
            let trackPath = Path(roundedRect: trackRect, cornerRadius: 1)

            ctx.fill(trackPath, with: .color(Color.white.opacity(0.065)))

            ctx.drawLayer { layerCtx in
                layerCtx.clip(to: trackPath)
                for seg in segments {
                    let startX = size.width * CGFloat(max(0.0, seg.startMs / denom))
                    let endX = size.width * CGFloat(min(1.0, seg.endMs / denom))
                    guard endX > startX + 0.3 else { continue }

                    if !isCountUpTrajectory && seg.state == .focus && seg.endMs > targetMs && seg.startMs < targetMs {
                        let splitX = size.width * CGFloat(targetMs / denom)
                        let preRect = CGRect(x: startX, y: y, width: max(0, splitX - startX), height: trackH)
                        let postRect = CGRect(x: splitX, y: y, width: max(0, endX - splitX), height: trackH)
                        layerCtx.fill(Path(preRect), with: .color(seg.state.immersiveProgressColor))
                        layerCtx.fill(Path(postRect), with: .color(FocusClockPalette.immersiveOvertimeProgress))
                    } else {
                        let segColor = (!isCountUpTrajectory && seg.state == .focus && seg.startMs >= targetMs)
                            ? FocusClockPalette.immersiveOvertimeProgress
                            : seg.state.immersiveProgressColor
                        let rect = CGRect(x: startX, y: y, width: endX - startX, height: trackH)
                        layerCtx.fill(Path(rect), with: .color(segColor))
                    }
                }
            }

            if elapsedMs > 150 {
                let hx = size.width * CGFloat(headFrac)
                let hy = size.height * 0.5
                let haloR: CGFloat = overtimeGlowBoost ? 5.5 : (isCountUpTrajectory ? 3.8 : 3.2)
                let coreR: CGFloat = overtimeGlowBoost ? 2.1 : 1.5
                let haloOpacity = overtimeGlowBoost ? 0.55 : (isCountUpTrajectory ? 0.34 * rightBreath : 0.28)
                let coreOpacity = overtimeGlowBoost ? 0.92 : (isCountUpTrajectory ? rightBreath : 0.65)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: hx - haloR, y: hy - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .color(headColor.opacity(haloOpacity))
                )
                ctx.fill(
                    Path(ellipseIn: CGRect(x: hx - coreR, y: hy - coreR, width: coreR * 2, height: coreR * 2)),
                    with: .color(headColor.opacity(coreOpacity))
                )
            }
        }
        .frame(width: width, height: 12)
        .opacity(overtimeGlowBoost ? 1.0 : (isOvertime ? 0.88 : 0.80))
        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.9), value: overtimeGlowBoost)
    }

    // MARK: - 4A. Auto-Hiding Whisper HUD — Focus Mode

    private func topFocusWhisperBar(wallClockDate: Date) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(focusService.focusTag)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.42))
                    .lineLimit(1)

                Text("·")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.22))

                Text(isCountUp ? "正计时" : "\(focusService.focusMinutes) 分钟")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.32))

                Text("·")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.22))

                Text(wallClockDate.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.36))
            }

            Spacer(minLength: 8)

            Button {
                focusService.minimizeImmersive()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("收起回桌面")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.56))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .help("收起暗场返回桌面（计时继续，快捷键 Esc）")
        }
        .onHover { hovering in
            handleControlHover(hovering)
        }
    }

    private func bottomFocusWhisperDock(isOvertime: Bool) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(FocusClockState.allCases, id: \.self) { state in
                    let active = (currentState == state)
                    Button {
                        focusService.switchState(to: state)
                    } label: {
                        HStack(spacing: 5.5) {
                            Circle()
                                .fill(state.immersiveDotColor.opacity(active ? 0.92 : 0.42))
                                .frame(width: 5.5, height: 5.5)
                            Text(state.label)
                                .font(.system(size: 14, weight: active ? .semibold : .medium))
                                .foregroundStyle(Color.white.opacity(active ? 0.82 : 0.44))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            Color.white.opacity(active ? 0.11 : 0.0),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                active ? state.immersiveDotColor.opacity(0.28) : Color.clear,
                                lineWidth: 0.9
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 4)

                Button {
                    showCompanionPopover.toggle()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: companion.isEnabled ? "camera.fill" : "camera")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(
                                companion.isEnabled
                                    ? FocusClockState.focus.immersiveDotColor.opacity(0.86)
                                    : Color.white.opacity(0.46)
                            )
                            .frame(width: 30, height: 28)
                            .background(
                                Color.white.opacity(companion.isEnabled ? 0.09 : 0.0),
                                in: Circle()
                            )

                        if companion.isEnabled {
                            Circle()
                                .fill(FocusClockState.focus.immersiveDotColor.opacity(0.9))
                                .frame(width: 5, height: 5)
                                .offset(x: -3, y: 3)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(companion.isEnabled ? "伴学观察运行中（点击查看或停止）" : "伴学观察")
                .popover(isPresented: $showCompanionPopover, arrowEdge: .top) {
                    immersiveCompanionPopover
                }

                Button {
                    showCompanionPopover = false
                    focusService.finishAndReview()
                } label: {
                    Text(isOvertime ? "结束并保存" : "结束本轮")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            (isOvertime
                                ? FocusClockPalette.immersiveOvertimeDot.opacity(0.32)
                                : FocusClockState.focus.immersiveDotColor.opacity(0.24)),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                (isOvertime
                                    ? FocusClockPalette.immersiveOvertimeDot.opacity(0.45)
                                    : FocusClockState.focus.immersiveDotColor.opacity(0.36)),
                                lineWidth: 0.9
                            )
                        )
                }
                .buttonStyle(.plain)
                .help("结束本轮并亮回桌面查看复盘")

                Button {
                    showCompanionPopover = false
                    focusService.abort()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.42))
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.05), in: Circle())
                }
                .buttonStyle(.plain)
                .help("放弃本轮并返回桌面")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.055), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.85))
            .onHover { hovering in
                handleControlHover(hovering)
            }

            Text("轻点时间切换专注/走神 · 1/2/3 切换状态 · Esc 收起")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.24))
                .allowsHitTesting(false)
        }
    }

    // MARK: - 4A-Rest. Auto-Hiding Whisper HUD — Rest Alarm Mode

    private func topRestWhisperBar(wallClockDate: Date) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(FocusClockPalette.immersiveRestDot.opacity(0.72))

                Text("休息闹钟")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.46))

                Text("·")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.22))

                Text(wallClockDate.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.36))
            }

            Spacer(minLength: 8)

            Button {
                focusService.minimizeRestImmersive()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("收起回桌面")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.58))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .help("收起暗场返回桌面（休息闹钟继续走时，快捷键 Esc）")
        }
        .onHover { hovering in
            handleControlHover(hovering)
        }
    }

    private var bottomRestWhisperDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    focusService.extendRest(byMinutes: FocusRestAlarmRules.snoozeMinutes)
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: "plus")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("延长 \(FocusRestAlarmRules.snoozeMinutes) 分")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(Color.white.opacity(0.76))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.85))
                }
                .buttonStyle(.plain)
                .help("给当前休息闹钟多加 \(FocusRestAlarmRules.snoozeMinutes) 分钟")

                Button {
                    focusService.returnToFocusFromRest()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("提前回来学习")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(FocusClockPalette.immersiveRestDot.opacity(0.24), in: Capsule())
                    .overlay(
                        Capsule().stroke(FocusClockPalette.immersiveRestDot.opacity(0.38), lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)
                .help("结束休息并立即开始下一轮专注")

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 3)

                Button {
                    focusService.cancelRest()
                } label: {
                    Text("结束休息")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.50))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .help("关闭休息闹钟并返回桌面")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.055), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.85))
            .onHover { hovering in
                handleControlHover(hovering)
            }

            Text("时间到会自动响铃提醒回来学习 · 按 Esc 收起回桌面")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.26))
                .allowsHitTesting(false)
        }
    }

    // MARK: - 4B. Auto-Hiding Whisper HUD — Idle StandBy Clock

    private var topStandbyWhisperBar: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "moon.stars")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.34))
                Text("待机时钟")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.38))
            }

            Spacer(minLength: 8)

            Button {
                focusService.dismissStandbyClock()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sun.max")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("回到桌面")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.58))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .help("退出暗场待机时钟（快捷键 Esc）")
        }
        .onHover { hovering in
            handleControlHover(hovering)
        }
    }

    private var bottomStandbyWhisperDock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Button {
                    focusService.start(mode: .countdown)
                } label: {
                    HStack(spacing: 5.5) {
                        Image(systemName: "timer")
                            .font(.system(size: 14, weight: .semibold))
                        Text("倒计时 · \(focusService.focusMinutes) 分")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.84))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(FocusClockState.focus.immersiveDotColor.opacity(0.22), in: Capsule())
                    .overlay(
                        Capsule().stroke(FocusClockState.focus.immersiveDotColor.opacity(0.34), lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    focusService.start(mode: .countUp)
                } label: {
                    HStack(spacing: 5.5) {
                        Image(systemName: "stopwatch")
                            .font(.system(size: 14, weight: .semibold))
                        Text("开始正计时")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(Color.white.opacity(0.72))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.85))
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 3)

                Button {
                    focusService.dismissStandbyClock()
                } label: {
                    Text("退出")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.50))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.055), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.85))
            .onHover { hovering in
                handleControlHover(hovering)
            }

            Text("专注目标：\(focusService.focusTag) · 按 Esc 回到桌面")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.24))
                .allowsHitTesting(false)
        }
    }

    private var immersiveCompanionPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: companion.isEnabled ? "camera.fill" : "camera")
                    .font(.system(size: 15, weight: .semibold))
                Text("伴学观察")
                    .font(.system(size: 13, weight: .bold))
                Spacer(minLength: 0)
            }

            if companion.isEnabled {
                ZStack {
                    Color.black.opacity(0.92)
                    if let session = companion.previewSession {
                        FocusCompanionCameraPreview(session: session)
                            .accessibilityLabel("相机实时画面")
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                }
                .frame(height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text("开启后，相机会间隔取样并由本地视觉模型分析画面；沉浸模式下不常驻显示画面，减少分心。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !companion.status.isEmpty {
                Text(companion.status)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(companion.isEnabled ? "停止观察" : "开启观察") {
                if companion.isEnabled {
                    companion.stop()
                } else if focusService.screen == .active {
                    companion.start()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 248)
    }

    // MARK: - HUD & Feedback Scheduling

    private func handleControlHover(_ hovering: Bool) {
        isHoveringControls = hovering
        if hovering {
            hudHideTask?.cancel()
            isHudVisible = true
        } else if !showCompanionPopover {
            scheduleHudHide(delaySeconds: 2.0)
        }
    }

    private func revealHudAndScheduleHide(delaySeconds: Double) {
        if !isHudVisible {
            isHudVisible = true
        }
        guard !isHoveringControls && !showCompanionPopover else { return }
        scheduleHudHide(delaySeconds: delaySeconds)
    }

    private func scheduleHudHide(delaySeconds: Double) {
        hudHideTask?.cancel()
        hudHideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(delaySeconds * 1000)))
            guard !Task.isCancelled else { return }
            if !isHoveringControls && !showCompanionPopover {
                isHudVisible = false
            }
        }
    }

    private func flashTransientStateLabel() {
        transientLabelTask?.cancel()
        showTransientStateLabel = true
        transientLabelTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled else { return }
            showTransientStateLabel = false
        }
    }

    private func triggerOvertimeGentleBreath() {
        overtimePulseTask?.cancel()
        overtimeGlowBoost = true
        overtimePulseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            overtimeGlowBoost = false
        }
    }

    private func startKeyboardShortcuts() {
        keyMonitor.onKey = { [weak focusService] keyCode in
            guard let focusService, focusService.isDarkStagePresented else { return false }
            if focusService.isRestImmersiveActive {
                if keyCode == 53 { // Esc minimizes rest countdown to desktop
                    focusService.minimizeRestImmersive()
                    return true
                }
                return false
            }
            if !focusService.isImmersiveActive {
                if keyCode == 53 { // Esc exits StandBy clock
                    focusService.dismissStandbyClock()
                    return true
                }
                return false
            }
            switch keyCode {
            case 53: // Esc
                if showCompanionPopover {
                    showCompanionPopover = false
                } else {
                    focusService.minimizeImmersive()
                }
                return true
            case 49: // Space
                focusService.toggleFocusDistractedQuickly()
                return true
            case 18: // 1
                focusService.switchState(to: .focus)
                return true
            case 19: // 2
                focusService.switchState(to: .distracted)
                return true
            case 20: // 3
                focusService.switchState(to: .interrupted)
                return true
            default:
                return false
            }
        }
        keyMonitor.start()
    }
}
