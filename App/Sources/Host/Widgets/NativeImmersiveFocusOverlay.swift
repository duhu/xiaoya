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
            if let responder = event.window?.firstResponder {
                if let inputClient = responder as? NSTextInputClient, inputClient.hasMarkedText() {
                    return event
                }
                if responder is NSTextView, event.keyCode != 53 {
                    return event
                }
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
    @ObservedObject var dabingVoice: DabingVoiceController
    @Binding var showHanziHelper: Bool
    @ObservedObject var hanzi: HanziController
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
    @State private var isHanziTriggerHovered: Bool = false
    @State private var isHanziSearchFocused: Bool = false

    @State private var hudHideTask: Task<Void, Never>?
    @State private var transientLabelTask: Task<Void, Never>?
    @State private var overtimePulseTask: Task<Void, Never>?
    @State private var hanziAutoHideTask: Task<Void, Never>?

    init(
        focusService: FocusSessionService,
        dabing: DabingCompanionService,
        dabingVoice: DabingVoiceController,
        showHanziHelper: Binding<Bool>,
        hanzi: HanziController
    ) {
        self.focusService = focusService
        self.companion = focusService.companion
        self.dabing = dabing
        self.dabingVoice = dabingVoice
        self._showHanziHelper = showHanziHelper
        self.hanzi = hanzi
    }

    private var isFocusRunning: Bool { focusService.isImmersiveActive }
    private var isRestRunning: Bool { focusService.isRestImmersiveActive }
    private var isImmersiveHanziOpen: Bool { isFocusRunning && showHanziHelper }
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

                    // 3. Center hero stage (Focus Clock OR Split Focus + Dark Hanzi OR Rest Countdown OR Idle StandBy Clock)
                    if isFocusRunning {
                        let splitMaxWidth = min(max(760, geo.size.width - 72), 1260)
                        let splitSpacing: CGFloat = 28
                        let panelWidth = min(660, max(440, (splitMaxWidth - splitSpacing) * 0.58))
                        let panelHeight = min(max(396, geo.size.height - 204), 564)
                        let clockColumnWidth = isImmersiveHanziOpen
                            ? max(260, splitMaxWidth - panelWidth - splitSpacing)
                            : geo.size.width

                        HStack(alignment: .center, spacing: isImmersiveHanziOpen ? splitSpacing : 0) {
                            centerFocusClockStage(
                                size: CGSize(width: clockColumnWidth, height: geo.size.height),
                                digits: digits,
                                segments: liveSegments,
                                elapsedMs: elapsedMs,
                                isOvertime: isOvertime,
                                nowSec: nowSec,
                                isCompactSplit: isImmersiveHanziOpen
                            )
                            .frame(width: clockColumnWidth)

                            if isImmersiveHanziOpen {
                                ImmersiveDarkHanziPanel(
                                    hanzi: hanzi,
                                    isSearchFocused: $isHanziSearchFocused,
                                    onUserInteraction: {
                                        refreshHanziAutoHideTimer()
                                    },
                                    onClose: {
                                        closeImmersiveHanzi()
                                    }
                                )
                                .frame(width: panelWidth, height: panelHeight)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                        }
                        .offset(y: isImmersiveHanziOpen ? (geo.size.height < 780 ? -16 : -6) : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.34), value: isImmersiveHanziOpen)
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

                    // 3.5. Ghosted weak "问生字" trigger + subtle Dabing voice feedback whisper pill
                    if isFocusRunning && !showHanziHelper {
                        VStack {
                            Spacer(minLength: 0)
                            ghostedHanziTriggerButton
                                .padding(.bottom, 108)
                        }
                        .transition(.opacity)
                        .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.28), value: showHanziHelper)

                        immersiveDabingVoiceWhisperOverlay(nowSec: nowSec)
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
                    .allowsHitTesting(hudEffectiveVisible)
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
            refreshHanziAutoHideTimer()
        }
        .onDisappear {
            keyMonitor.stop()
            hudHideTask?.cancel()
            transientLabelTask?.cancel()
            overtimePulseTask?.cancel()
            hanziAutoHideTask?.cancel()
        }
        .onChange(of: showHanziHelper) { _, isOpen in
            if isOpen {
                isHanziTriggerHovered = false
            } else {
                isHanziSearchFocused = false
            }
            refreshHanziAutoHideTimer()
        }
        .onChange(of: hanzi.currentChar?.char) { _, _ in
            refreshHanziAutoHideTimer()
        }
        .onChange(of: hanzi.selectedIndex) { _, _ in
            refreshHanziAutoHideTimer()
        }
        .onChange(of: hanzi.isCapturePendingOrActive) { _, _ in
            refreshHanziAutoHideTimer()
        }
        .onChange(of: hanzi.isRecording) { _, _ in
            refreshHanziAutoHideTimer()
        }
        .onChange(of: hanzi.isBusy) { _, _ in
            refreshHanziAutoHideTimer()
        }
        .onChange(of: isHanziSearchFocused) { _, _ in
            refreshHanziAutoHideTimer()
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
        nowSec: Double,
        isCompactSplit: Bool = false
    ) -> some View {
        let hasHours = digits.hours != nil
        let clockFontSize: CGFloat = {
            if isCompactSplit {
                let widthFactor: CGFloat = hasHours ? 0.145 : 0.215
                let minFont: CGFloat = hasHours ? 58 : 72
                let maxFont: CGFloat = hasHours ? 112 : 136
                return min(max(minFont, min(size.width * widthFactor, size.height * 0.22)), maxFont)
            }
            let widthFactor: CGFloat = hasHours ? 0.122 : 0.165
            return min(max(78, min(size.width * widthFactor, size.height * 0.28)), hasHours ? 148 : 184)
        }()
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
        let threadWidth = isCompactSplit
            ? min(220, max(136, size.width * 0.48))
            : min(264, max(168, size.width * 0.23))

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
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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
            .lineLimit(1)
            .minimumScaleFactor(0.75)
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

            Text("轻点时间切换专注/走神 · 1/2/3 切换状态 · H 问生字 · Esc 收起")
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

    // MARK: - 3.5. Ghosted Weak "问生字" Trigger

    private var ghostedHanziTriggerButton: some View {
        let targetOpacity: Double = hudEffectiveVisible
            ? (isHanziTriggerHovered ? 0.90 : 0.50)
            : (isHanziTriggerHovered ? 0.85 : 0.22)

        return Button {
            withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.34)) {
                showHanziHelper = true
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 14.5, weight: .medium))
                Text("问生字")
                    .font(.system(size: 14.5, weight: .medium, design: .rounded))
            }
            .foregroundStyle(Color.white.opacity(0.86))
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(
                Color.white.opacity(isHanziTriggerHovered ? 0.11 : 0.055),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    Color.white.opacity(isHanziTriggerHovered ? 0.24 : 0.12),
                    lineWidth: 0.9
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
        .opacity(targetOpacity)
        .allowsHitTesting(true)
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.26), value: isHanziTriggerHovered)
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.36), value: hudEffectiveVisible)
        .onHover { hovering in
            isHanziTriggerHovered = hovering
        }
        .help("沉浸暗场查生字笔顺与结构（快捷键 H）")
    }

    // MARK: - 3.6. Low-Luminance Immersive Dabing Voice Whisper Feedback

    private var sanitizedDabingWhisperSpeech: String? {
        guard let raw = dabing.speechText else { return nil }
        let cleaned = XiaoyaTextSanitizer.clean(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    @ViewBuilder
    private func immersiveDabingVoiceWhisperOverlay(nowSec: Double) -> some View {
        let isListening = dabingVoice.state == .preparing || dabingVoice.state == .listening
        let isThinking = dabingVoice.state == .transcribing || dabingVoice.state == .thinking
        let speechText = (!isListening && !isThinking) ? sanitizedDabingWhisperSpeech : nil
        let isVisible = isListening || isThinking || speechText != nil

        if isVisible {
            let mintDot = FocusClockState.focus.immersiveDotColor
            let pulseWave = reduceMotion ? 0.78 : (0.48 + 0.50 * (0.5 + 0.5 * sin(nowSec * (2.0 * .pi / 1.4))))
            let bottomOffset = shouldShowDimDabingSilhouette
                ? max(124, dabing.effectiveCanvasHeight * 0.72 + 24)
                : 112

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)

                    HStack(spacing: 8) {
                        if isListening {
                            Circle()
                                .fill(mintDot.opacity(pulseWave))
                                .frame(width: 6.5, height: 6.5)
                                .shadow(color: mintDot.opacity(pulseWave * 0.65), radius: 5)

                            Text("正在听你说…")
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.84))

                            HStack(spacing: 2.5) {
                                ForEach(0..<3, id: \.self) { idx in
                                    let base = CGFloat(idx == 1 ? 1.0 : 0.72)
                                    let level = min(1, max(0.12, dabingVoice.micLevel * base))
                                    Capsule()
                                        .fill(mintDot.opacity(0.75))
                                        .frame(width: 2.5, height: 4 + 9 * level)
                                }
                            }
                            .frame(height: 14)

                            Text("松手发送")
                                .font(.system(size: 13, weight: .regular, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.58))
                        } else if isThinking {
                            Circle()
                                .fill(mintDot.opacity(pulseWave))
                                .frame(width: 6, height: 6)

                            Text("大饼正在理解…")
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.82))
                        } else if let speech = speechText {
                            Circle()
                                .fill(Color.white.opacity(0.58))
                                .frame(width: 5.5, height: 5.5)

                            Text(speech)
                                .font(.system(size: 13.5, weight: .regular, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.78))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Color(red: 0.08, green: 0.10, blue: 0.10).opacity(0.88),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(
                                isListening ? mintDot.opacity(0.28) : Color.white.opacity(0.12),
                                lineWidth: 0.85
                            )
                    )
                    .shadow(color: Color.black.opacity(0.32), radius: 12, y: 6)
                    .frame(maxWidth: 300, alignment: .trailing)
                    .padding(.trailing, 28)
                    .padding(.bottom, bottomOffset)
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .offset(y: 4)))
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.22), value: dabingVoice.state)
            .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.22), value: speechText)
        }
    }

    private func closeImmersiveHanzi() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        isHanziSearchFocused = false
        withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.34)) {
            showHanziHelper = false
        }
    }

    private func refreshHanziAutoHideTimer() {
        hanziAutoHideTask?.cancel()
        hanziAutoHideTask = nil
        guard isImmersiveHanziOpen else { return }
        guard !hanzi.isCapturePendingOrActive && !hanzi.isRecording && !hanzi.isBusy && !isHanziSearchFocused else { return }
        hanziAutoHideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled else { return }
            guard isImmersiveHanziOpen,
                  !hanzi.isCapturePendingOrActive,
                  !hanzi.isRecording,
                  !hanzi.isBusy,
                  !isHanziSearchFocused else { return }
            closeImmersiveHanzi()
        }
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
            let isTypingInTextField = (NSApp.keyWindow?.firstResponder is NSTextView)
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
                if showHanziHelper {
                    if isHanziSearchFocused || isTypingInTextField {
                        isHanziSearchFocused = false
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        return true
                    }
                    closeImmersiveHanzi()
                } else if showCompanionPopover {
                    showCompanionPopover = false
                } else {
                    focusService.minimizeImmersive()
                }
                return true
            case 4: // H
                guard !isTypingInTextField else { return false }
                if showHanziHelper {
                    closeImmersiveHanzi()
                } else {
                    withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.34)) {
                        showHanziHelper = true
                    }
                }
                return true
            case 49: // Space
                guard !isTypingInTextField else { return false }
                focusService.toggleFocusDistractedQuickly()
                return true
            case 18: // 1
                guard !isTypingInTextField else { return false }
                focusService.switchState(to: .focus)
                return true
            case 19: // 2
                guard !isTypingInTextField else { return false }
                focusService.switchState(to: .distracted)
                return true
            case 20: // 3
                guard !isTypingInTextField else { return false }
                focusService.switchState(to: .interrupted)
                return true
            default:
                return false
            }
        }
        keyMonitor.start()
    }
}

// MARK: - Low-Luminance Dark Glass Hanzi Panel for Immersive Focus Split-Stage

@MainActor
private struct ImmersiveDarkHanziPanel: View {
    @ObservedObject var hanzi: HanziController
    @Binding var isSearchFocused: Bool
    let onUserInteraction: () -> Void
    let onClose: () -> Void

    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0
    @State private var jumpStep: Int? = nil
    @State private var highlightMainStroke: Bool = false
    @State private var presentationToken: UUID? = nil
    @FocusState private var searchFieldFocused: Bool

    private let panelFill = Color(red: 0.075, green: 0.090, blue: 0.096).opacity(0.92)
    private let panelBorder = Color.white.opacity(0.11)
    private let mintAccent = Color(red: 0.34, green: 0.86, blue: 0.64)
    private let secondaryDotColor = Color(red: 0.88, green: 0.90, blue: 0.88).opacity(0.86)
    private let mainStrokeAccent = Color(red: 0.95, green: 0.56, blue: 0.42)

    private var activeGlyph: HanziRenderedGlyph? {
        hanzi.currentChar.map { HanziGlyphRenderCache.shared.glyph(for: $0) }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 12) {
                topBar

                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)

                if let glyph = activeGlyph, !glyph.outlines.isEmpty {
                    dualMatCore(glyph: glyph)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    darkEmptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let item = hanzi.currentChar {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 1)

                    compactInfoRow(item: item)
                }

                if hanzi.isStatusError, !hanzi.statusText.isEmpty {
                    darkStatusErrorStrip(hanzi.statusText)
                }

                bottomRow
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(panelFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(panelBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 28, y: 12)

            if hanzi.isRecording {
                darkRecordingOverlay
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: hanzi.isRecording)
        .task(id: playbackNonce) {
            await runStrokeAnimation()
        }
        .task(id: hanzi.currentChar.map { $0.char + ":" + $0.pinyin }) {
            await hanzi.improveCurrentWords()
        }
        .onChange(of: hanzi.currentChar?.char) { _, _ in
            replay(from: nil)
            onUserInteraction()
        }
        .onChange(of: searchFieldFocused) { _, focused in
            isSearchFocused = focused
        }
        .onChange(of: isSearchFocused) { _, focused in
            if searchFieldFocused != focused {
                searchFieldFocused = focused
            }
        }
        .onAppear {
            if let existing = presentationToken {
                hanzi.unregisterPresentation(existing)
            }
            presentationToken = hanzi.registerPresentation()
            onUserInteraction()
        }
        .onDisappear {
            if let token = presentationToken {
                presentationToken = nil
                hanzi.unregisterPresentation(token)
            }
            isSearchFocused = false
            hanzi.endHoldToTalk(forceCancel: true)
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            if let chars = hanzi.lastResult?.chars, chars.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(chars.enumerated()), id: \.offset) { idx, item in
                            let active = idx == hanzi.selectedIndex
                            Button {
                                resignSearchFocusIfNeeded()
                                hanzi.selectedIndex = idx
                                replay(from: nil)
                                onUserInteraction()
                            } label: {
                                Text(item.char)
                                    .font(.custom("STKaiti", size: 16).weight(.bold))
                                    .foregroundStyle(active ? mintAccent : Color.white.opacity(0.72))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        active
                                            ? mintAccent.opacity(0.18)
                                            : Color.white.opacity(0.06),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(
                                            active ? mintAccent.opacity(0.45) : Color.white.opacity(0.10),
                                            lineWidth: 0.9
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                }
                .frame(maxWidth: 210)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(mintAccent.opacity(0.85))
                    Text("问生字")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.82))
                }
                .fixedSize()
            }

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.58))

                TextField(
                    "",
                    text: $hanzi.queryInput,
                    prompt: Text("输入字或拼音…").foregroundStyle(Color.white.opacity(0.56))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.88))
                .focused($searchFieldFocused)
                .onSubmit {
                    let q = hanzi.queryInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    hanzi.lookupText(q)
                    resignSearchFocusIfNeeded()
                    onUserInteraction()
                }

                if !hanzi.queryInput.isEmpty {
                    Button {
                        hanzi.queryInput = ""
                        onUserInteraction()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14.5))
                            .foregroundStyle(Color.white.opacity(0.58))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
            .background(Color.white.opacity(0.07), in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    searchFieldFocused ? mintAccent.opacity(0.42) : Color.white.opacity(0.11),
                    lineWidth: 0.9
                )
            )
            .frame(maxWidth: .infinity)

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.07), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help("收起问生字（Esc）")
        }
    }

    // MARK: - Unified Dual-Mat Core (Stroke Order + Structure Side-by-Side)

    private func dualMatCore(glyph: HanziRenderedGlyph) -> some View {
        let analysis = HanziGlyphRenderCache.shared.structureAnalysis(for: glyph)
        let total = glyph.outlines.count
        let currentIdx = min(max(step, 0), max(0, total - 1))

        return GeometryReader { coreGeo in
            let spacing: CGFloat = 14
            let leftWidth = max(180, (coreGeo.size.width - spacing) * 0.55)
            let rightWidth = max(150, coreGeo.size.width - spacing - leftWidth)
            let structureMatSide = min(rightWidth, max(88, min(180, coreGeo.size.height - 152)))

            HStack(alignment: .top, spacing: spacing) {
                // Left (~55%): Dynamic Stroke Order Mat + Compact Step Strip
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("第 \(currentIdx + 1)/\(total) 笔")
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundStyle(mintAccent)

                        Spacer(minLength: 4)

                        Button {
                            resignSearchFocusIfNeeded()
                            replay(from: nil)
                            onUserInteraction()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("重播")
                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            }
                            .foregroundStyle(Color.white.opacity(0.80))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.07), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                        .help("从第 1 笔重新播放")

                        HStack(spacing: 4) {
                            darkStepNavButton(
                                systemImage: "chevron.left",
                                help: "上一笔",
                                disabled: currentIdx <= 0
                            ) {
                                resignSearchFocusIfNeeded()
                                replay(from: max(0, currentIdx - 1))
                                onUserInteraction()
                            }

                            darkStepNavButton(
                                systemImage: "chevron.right",
                                help: "下一笔",
                                disabled: currentIdx >= total - 1
                            ) {
                                resignSearchFocusIfNeeded()
                                replay(from: min(total - 1, currentIdx + 1))
                                onUserInteraction()
                            }
                        }
                    }

                    GeometryReader { matArea in
                        let side = min(matArea.size.width, matArea.size.height)
                        Button {
                            resignSearchFocusIfNeeded()
                            replay(from: nil)
                            onUserInteraction()
                        } label: {
                            TimelineView(.animation(paused: strokeStart == nil)) { tick in
                                HanziWritingMatView(
                                    glyph: glyph,
                                    step: step,
                                    progress: strokeProgress(at: tick.date),
                                    appearance: .darkImmersive
                                )
                            }
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                        .help("轻点米字格重播笔顺")
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    HanziCompactStepStripView(
                        glyph: glyph,
                        active: step,
                        appearance: .darkImmersive
                    ) { idx in
                        resignSearchFocusIfNeeded()
                        replay(from: idx)
                        onUserInteraction()
                    }
                }
                .frame(width: leftWidth, height: coreGeo.size.height)

                // Right (~45%): Static Structure Breakdown + Component Legend + Teaching Tip
                VStack(alignment: .leading, spacing: 8) {
                    HanziVisualDiagramView(
                        glyph: glyph,
                        gridKind: .mi,
                        mode: .structure(
                            analysis: analysis,
                            showRegions: true,
                            showGuides: true,
                            highlightMainStroke: highlightMainStroke
                        ),
                        appearance: .darkImmersive
                    )
                    .frame(width: structureMatSide, height: structureMatSide)
                    .frame(maxWidth: .infinity, alignment: .center)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(analysis.components) { comp in
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(comp.role == .radical ? mintAccent : secondaryDotColor)
                                        .frame(width: 7.5, height: 7.5)
                                    Text(comp.label)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.84))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    if !analysis.ratioBadges.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(analysis.ratioBadges.prefix(2), id: \.self) { badge in
                                    Text(badge)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundStyle(mintAccent)
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(mintAccent.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }

                    Text(analysis.teachingTip)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        resignSearchFocusIfNeeded()
                        withAnimation(.easeInOut(duration: 0.14)) {
                            highlightMainStroke.toggle()
                        }
                        onUserInteraction()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: highlightMainStroke ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 13, weight: .semibold))
                            Text("高亮主笔")
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        }
                        .foregroundStyle(highlightMainStroke ? mainStrokeAccent : Color.white.opacity(0.68))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            highlightMainStroke ? mainStrokeAccent.opacity(0.16) : Color.white.opacity(0.06),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                highlightMainStroke ? mainStrokeAccent.opacity(0.45) : Color.white.opacity(0.12),
                                lineWidth: 0.8
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()

                    Spacer(minLength: 0)
                }
                .frame(width: rightWidth, height: coreGeo.size.height, alignment: .topLeading)
            }
        }
        .clipped()
    }

    private func darkStepNavButton(
        systemImage: String,
        help: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(disabled ? Color.white.opacity(0.24) : Color.white.opacity(0.80))
                .frame(width: 28, height: 26)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .xiaoyaPointerHover(enabled: !disabled)
        .help(help)
    }

    // MARK: - Serene Dark Empty State

    private var darkEmptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "character.book.closed")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(mintAccent.opacity(0.55))

            Text("想查哪个字？")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.88))

            Text(
                hanzi.isMousePTTReady
                    ? "按住鼠标语音键直接问，或在上方输入汉字/拼音"
                    : "按住下方按钮说话，或在上方输入汉字/拼音"
            )
            .font(.system(size: 14.5, weight: .regular))
            .foregroundStyle(Color.white.opacity(0.62))
            .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                darkExamplePill("蝴蝶的蝶怎么写")
                darkExamplePill("温暖两个字怎么写")
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 16)
    }

    private func darkExamplePill(_ text: String) -> some View {
        Button {
            resignSearchFocusIfNeeded()
            hanzi.queryInput = text
            hanzi.lookupText(text)
            onUserInteraction()
        } label: {
            Text("「\(text)」")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.80))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.07), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 0.9))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    // MARK: - Compact Info Row (Pinyin + Metadata + Silent Word Pills)

    private func compactInfoRow(item: HanziCharData) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(item.pinyin.isEmpty ? item.char : item.pinyin)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(mintAccent)
                .lineLimit(1)
                .fixedSize()

            Text(item.metadataSummary)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.65))
                .lineLimit(1)
                .layoutPriority(1)

            Spacer(minLength: 6)

            if !item.words.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.words.prefix(4), id: \.self) { word in
                            Text(word)
                                .font(.custom("STKaiti", size: 15).weight(.bold))
                                .foregroundStyle(Color.white.opacity(0.84))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Color.white.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                                )
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Dark Amber Status Error Strip

    private func darkStatusErrorStrip(_ message: String) -> some View {
        let amber = Color(red: 0.96, green: 0.72, blue: 0.36)
        return HStack(spacing: 7) {
            Circle()
                .fill(amber)
                .frame(width: 6, height: 6)

            Text(message)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(amber.opacity(0.95))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(amber.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(amber.opacity(0.26), lineWidth: 0.85)
        )
        .transition(.opacity)
    }

    // MARK: - Bottom Hold-to-Talk Row

    private var bottomRow: some View {
        let title: String = {
            if hanzi.isBusy { return "正在识别并查找标准笔顺…" }
            if !hanzi.isRecording {
                return hanzi.isMousePTTReady ? "按住继续问生字（支持鼠标语音键）" : "按住继续问生字"
            }
            return hanzi.isCancelZone ? "松开取消提问" : "松开立即查笔顺"
        }()

        let fillColor: Color = hanzi.isCancelZone
            ? Color(red: 0.42, green: 0.17, blue: 0.14).opacity(0.92)
            : Color(red: 0.11, green: 0.34, blue: 0.26).opacity(0.88)

        let borderColor: Color = hanzi.isCancelZone
            ? mainStrokeAccent.opacity(0.50)
            : mintAccent.opacity(0.34)

        return HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white.opacity(0.90))
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(fillColor, in: Capsule())
            .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.9))
            .contentShape(Capsule())
            .xiaoyaPointerHover(enabled: !hanzi.isBusy)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard !hanzi.isBusy else { return }
                        if !hanzi.isRecording {
                            resignSearchFocusIfNeeded()
                            hanzi.beginHoldToTalk()
                        }
                        hanzi.updateHoldCancelZone(value.translation.height < -80)
                    }
                    .onEnded { _ in
                        hanzi.endHoldToTalk()
                        onUserInteraction()
                    }
            )

            Text("45 秒无操作自动收起")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.56))
                .fixedSize()
        }
    }

    // MARK: - Low-Luminance Dark Recording Overlay

    private var darkRecordingOverlay: some View {
        let pulseTint = hanzi.isCancelZone
            ? Color(red: 0.82, green: 0.38, blue: 0.28)
            : Color(red: 0.24, green: 0.68, blue: 0.50)
        let cardFill = hanzi.isCancelZone
            ? Color(red: 0.19, green: 0.09, blue: 0.08).opacity(0.96)
            : Color(red: 0.07, green: 0.14, blue: 0.12).opacity(0.96)

        return ZStack {
            Color(red: 0.04, green: 0.06, blue: 0.06).opacity(0.70)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(pulseTint.opacity(0.14))
                        .frame(width: 82 + 38 * hanzi.micLevel, height: 82 + 38 * hanzi.micLevel)
                    Circle()
                        .fill(pulseTint.opacity(0.24))
                        .frame(width: 68 + 20 * hanzi.micLevel, height: 68 + 20 * hanzi.micLevel)
                    Circle()
                        .fill(pulseTint.opacity(0.85))
                        .frame(width: 58, height: 58)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                }
                .frame(height: 98)

                Text(hanzi.isCancelZone ? "松开取消" : "正在听你说…")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.92))

                Text(hanzi.isCancelZone ? "向下移回继续说话" : "松手立即查笔顺 · 上滑取消")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.66))
            }
            .frame(width: 268, height: 210)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(pulseTint.opacity(0.32), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.40), radius: 18, y: 8)
        }
    }

    // MARK: - Focus & Stroke Animation Loop

    private func resignSearchFocusIfNeeded() {
        if searchFieldFocused {
            searchFieldFocused = false
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private func replay(from index: Int?) {
        jumpStep = index
        step = index ?? 0
        strokeStart = nil
        playbackNonce &+= 1
    }

    private func strokeProgress(at date: Date) -> CGFloat {
        guard let strokeStart else { return 1 }
        let t = min(1, max(0, date.timeIntervalSince(strokeStart) / 0.74))
        return 0.5 - 0.5 * cos(.pi * t)
    }

    private func runStrokeAnimation() async {
        guard let glyph = activeGlyph, !glyph.outlines.isEmpty else { return }
        let steps = jumpStep.map { [$0] } ?? Array(glyph.outlines.indices)
        do {
            repeat {
                for idx in steps {
                    try Task.checkCancellation()
                    step = idx
                    strokeStart = .now
                    try await Task.sleep(for: .milliseconds(740))
                    strokeStart = nil
                    if jumpStep == nil {
                        try await Task.sleep(for: .milliseconds(220))
                    }
                }
                if jumpStep == nil {
                    try await Task.sleep(for: .milliseconds(1500))
                }
            } while jumpStep == nil && !Task.isCancelled
        } catch {}
    }
}
