import AppKit
import SwiftUI

// MARK: - Floating Liquid Glass Dabing Overlay (Clean Desktop + Right-Click Floating Menu)

/// Tight entity-silhouette hit shape so Dabing only responds to hover, left-click, drag, and right-click
/// on his actual plush body rather than transparent margins around the sprite canvas.
private struct DabingEntityHitShape: Shape {
    let mode: DabingPetMode
    let anglePreference: DabingAnglePreference

    func path(in rect: CGRect) -> Path {
        let isCurled = (mode == .sleep) || ((mode == .rest || mode == .curious) && anglePreference == .curled)
        let isSide = (mode == .patrol || mode == .play || mode == .drink || mode == .stretch
            || ((mode == .rest || mode == .curious) && anglePreference == .side))
        if isCurled {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.14,
                y: rect.height * 0.44,
                width: rect.width * 0.72,
                height: rect.height * 0.48
            ))
        } else if isSide {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.16,
                y: rect.height * 0.22,
                width: rect.width * 0.68,
                height: rect.height * 0.70
            ))
        } else {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.23,
                y: rect.height * 0.18,
                width: rect.width * 0.54,
                height: rect.height * 0.74
            ))
        }
    }
}

@MainActor
struct NativeDabingPetOverlay: View {
    @ObservedObject var controller: NativeDabingPetController
    @ObservedObject var voice: DabingVoiceController = XiaoyaOSKernel.shared.dabingVoice
    @ObservedObject private var seasonalTheme = XiaoyaSeasonalTheme.shared
    let isEditingDesktop: Bool
    var isHiddenForLittleForest: Bool = false
    var isSteppedAsideForApp: Bool = false
    var homeworkAvoidanceRightWidth: CGFloat = 0
    let accent: Color
    let primaryInk: Color
    let onOpenDabingShop: () -> Void

    @StateObject private var rightClickMonitor = DesktopEntityRightClickMonitor()
    @State private var isDragging = false
    @State private var liveDragDelta: CGSize = .zero
    @State private var lastDragTranslationX: CGFloat = 0
    @State private var lastDragTimestamp: Date = Date()
    @State private var isMicHovered = false
    @State private var isMicPressed = false
    @State private var micHoverGraceActive = false
    @State private var micHideTask: Task<Void, Never>? = nil

    private var shouldStepAside: Bool {
        isSteppedAsideForApp && !controller.isTransitioningForest
    }

    var body: some View {
        GeometryReader { proxy in
            if controller.profile.visible && !controller.isHiddenForFocus && (!isHiddenForLittleForest || controller.isTransitioningForest) {
                let sf = controller.profile.settings.scalePreset.factor
                let cw = controller.effectiveCanvasWidth
                let ch = controller.effectiveCanvasHeight
                let maxFromRight = max(20.0, Double(proxy.size.width - cw - 20))
                let maxFromBottom = max(86.0, Double(proxy.size.height - ch - 64))
                let baseEffectiveRight: Double = {
                    if controller.isTransitioningForest, let foot = controller.forestCurrentFootPoint {
                        return Double(proxy.size.width - foot.x - cw * 0.5)
                    }
                    if controller.isUsingFocusPerchPosition, let foot = controller.focusPerchFootPoint {
                        return Double(proxy.size.width - foot.x - cw * 0.5)
                    }
                    return min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(liveDragDelta.width)))
                }()
                let dynamicHomeworkLane: Double = {
                    guard homeworkAvoidanceRightWidth > 0,
                          !controller.isTransitioningForest,
                          !controller.isUsingFocusPerchPosition,
                          !isDragging else {
                        return 0
                    }
                    let laneWidth = Double(NativeHomeworkMotionPreview.towerWidth(for: proxy.size.width)) + 30.0
                    let targetRight = min(maxFromRight, laneWidth)
                    return max(0, targetRight - baseEffectiveRight)
                }()
                let effectiveRight = baseEffectiveRight
                let effectiveBottom: Double = {
                    if controller.isTransitioningForest, let foot = controller.forestCurrentFootPoint {
                        return Double(proxy.size.height - foot.y - 18.0 * sf)
                    }
                    if controller.isUsingFocusPerchPosition, let foot = controller.focusPerchFootPoint {
                        return Double(proxy.size.height - foot.y - 18.0 * sf)
                    }
                    return min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(liveDragDelta.height)))
                }()

                ZStack(alignment: .bottomTrailing) {
                    Color.clear

                    if controller.mode == .play && !controller.isTransitioningForest && !shouldStepAside, let ball = controller.yarnBall {
                        StageYarnBallView(ball: ball, scarf: controller.scarfStyle) {
                            controller.throwYarnBall(stageSize: proxy.size)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                        .opacity(isEditingDesktop ? 0.35 : 1.0)
                        .allowsHitTesting(!isEditingDesktop)
                    }

                    petCluster(
                        stageSize: proxy.size,
                        maxFromRight: maxFromRight,
                        maxFromBottom: maxFromBottom
                    )
                    .offset(x: -CGFloat(effectiveRight) + (shouldStepAside ? 72 : 0), y: -CGFloat(effectiveBottom))
                    .opacity(shouldStepAside ? 0.0 : (isEditingDesktop ? 0.35 : 1.0))
                    .animation(nil, value: effectiveRight)
                    .animation(nil, value: effectiveBottom)
                    .animation(.easeInOut(duration: 0.24), value: shouldStepAside)
                    .offset(x: -CGFloat(dynamicHomeworkLane))
                    .animation(.easeInOut(duration: 0.36), value: dynamicHomeworkLane)
                    .allowsHitTesting(!isEditingDesktop && !controller.isTransitioningForest && !shouldStepAside)
                }
                .coordinateSpace(name: "dabingStage")
                .onAppear {
                    DabingPetEventBus.shared.attach(controller)
                    rightClickMonitor.onRightClick = { [weak weakController = controller] in
                        guard let weakController, !isEditingDesktop, !shouldStepAside else { return }
                        if !weakController.showMenuPopover { weakController.menuTab = .care }
                        weakController.showMenuPopover.toggle()
                    }
                    rightClickMonitor.start()
                }
                .onChange(of: shouldStepAside) { _, steppedAside in
                    if steppedAside {
                        controller.showMenuPopover = false
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
                        cancelMicHoldIfActive()
                    }
                }
                .onChange(of: showVoiceMicPill) { _, visible in
                    if !visible {
                        cancelMicHoldIfActive()
                    }
                }
                .onDisappear {
                    rightClickMonitor.stop()
                    cancelMicHoldIfActive()
                }
            }
        }
    }

    private var speechBubbleDownOffset: CGFloat {
        let sf = controller.profile.settings.scalePreset.factor
        let baseClearance: CGFloat = {
            if controller.mode == .happy {
                return 26
            }
            if controller.mode == .sleep || ((controller.mode == .rest || controller.mode == .curious) && controller.profile.settings.anglePreference == .curled) {
                return 72
            }
            if controller.mode == .stretch {
                return 66
            }
            return 42
        }()
        let acc = controller.profile.settings.accessory
        let outfit = controller.profile.outfitId
        let hasTallOutfit = (outfit == "newyear_tophat" || outfit == "spring_lion" || outfit == "santa_suit" || outfit == "star_crown" || outfit == "fortune_tang")
        let accessoryHeadroom: CGFloat = hasTallOutfit
            ? 16
            : ((acc == .sprout || acc == .sleepCap || acc == .bow || acc == .lanternPin || acc == .starHeadband || acc == .plumBlossom) ? 14 : 0)
        return max(6, baseClearance - accessoryHeadroom) * sf
    }

    private var showVoiceMicPill: Bool {
        controller.profile.settings.enableVoiceInteraction
            && !isEditingDesktop
            && !isDragging
            && !controller.isTransitioningForest
            && !shouldStepAside
            && (controller.isHovered || isMicHovered || micHoverGraceActive || isMicPressed || voice.state.isBusy)
    }

    private func refreshMicHoverGrace() {
        micHideTask?.cancel()
        if controller.isHovered || isMicHovered || isMicPressed {
            micHoverGraceActive = true
        } else {
            micHideTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled else { return }
                if !controller.isHovered && !isMicHovered && !isMicPressed {
                    micHoverGraceActive = false
                }
            }
        }
    }

    private func cancelMicHoldIfActive() {
        micHideTask?.cancel()
        micHideTask = nil
        micHoverGraceActive = false
        isMicHovered = false
        if isMicPressed {
            isMicPressed = false
            voice.endHoldToTalk(forceCancel: true)
        }
    }

    private func petCluster(stageSize: CGSize, maxFromRight: Double, maxFromBottom: Double) -> some View {
        let cw = controller.effectiveCanvasWidth
        let ch = controller.effectiveCanvasHeight

        return VStack(spacing: 0) {
            if voice.state == .listening || voice.state == .preparing {
                voiceListeningBubble
                    .offset(y: speechBubbleDownOffset)
                    .animation(.easeInOut(duration: 0.2), value: speechBubbleDownOffset)
                    .allowsHitTesting(false)
                    .zIndex(12)
            } else if voice.state == .transcribing || voice.state == .thinking {
                voiceThinkingBubble
                    .offset(y: speechBubbleDownOffset)
                    .animation(.easeInOut(duration: 0.2), value: speechBubbleDownOffset)
                    .allowsHitTesting(false)
                    .zIndex(12)
            } else if let speech = controller.speechText, !speech.isEmpty {
                Text(speech)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 224)
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .offset(y: speechBubbleDownOffset)
                    .animation(.easeInOut(duration: 0.22), value: speechBubbleDownOffset)
                    .allowsHitTesting(false)
                    .zIndex(10)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let displayFlipX: Bool = {
                    if let forestFlip = controller.forestVisualFlipX {
                        return forestFlip
                    }
                    if let perchFlip = controller.focusPerchFlipX {
                        return perchFlip
                    }
                    if isDragging && abs(liveDragDelta.width) > 10 {
                        return liveDragDelta.width < 0
                    }
                    return controller.profile.flipX
                }()

                DabingSpriteCanvas(
                    timeSec: timeline.date.timeIntervalSinceReferenceDate,
                    mode: controller.mode,
                    fetchPhase: controller.fetchPhase,
                    focusActive: controller.focusActive,
                    isPerchedOnFocus: controller.isPerchedOnFocusCard,
                    settings: controller.profile.settings,
                    scarf: controller.scarfStyle,
                    outfitId: controller.profile.outfitId,
                    flipX: displayFlipX,
                    isDragging: isDragging,
                    forestWalkPhase: controller.isTransitioningForest ? (controller.forestWalkPhase ?? 0.0) : nil,
                    forestDrawScale: controller.isTransitioningForest ? controller.forestDrawScale : nil,
                    dragSwingAngle: controller.dragSwingAngle,
                    landingBounceAge: controller.landingBounceAge,
                    pawSwatAge: controller.pawSwatAge,
                    lookOffset: controller.smoothLook,
                    actionElapsed: controller.currentActionElapsed,
                    snackFlight: controller.snackFlight,
                    particles: controller.particles,
                    voiceVisualState: controller.voiceVisualState,
                    voiceLevel: controller.voiceLevel,
                    activeFestival: seasonalTheme.activeFestival,
                    trick: controller.trick
                )
                .frame(width: cw, height: ch)
                .contentShape(DabingEntityHitShape(mode: controller.mode, anglePreference: controller.profile.settings.anglePreference))
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let pt):
                        controller.isHovered = true
                        rightClickMonitor.isTargetHovered = true
                        refreshMicHoverGrace()
                        controller.handleCanvasHoverMove(localPoint: pt, canvasSize: CGSize(width: cw, height: ch))
                    case .ended:
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
                        refreshMicHoverGrace()
                        controller.handleCanvasHoverExit()
                    }
                }
                .onChange(of: timeline.date) { _, newDate in
                    controller.stepAnimation(now: newDate, stageSize: stageSize, isDragging: isDragging)
                }
                .onTapGesture {
                    controller.handleTapOnPet(stageSize: stageSize)
                }
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .named("dabingStage"))
                        .onChanged { value in
                            let now = Date()
                            if !isDragging {
                                isDragging = true
                                lastDragTranslationX = value.translation.width
                                lastDragTimestamp = now
                                controller.beginDragLift()
                            } else {
                                let dx = Double(value.translation.width - lastDragTranslationX)
                                let dt = now.timeIntervalSince(lastDragTimestamp)
                                controller.updateDragVelocity(dx: dx, dt: dt)
                                lastDragTranslationX = value.translation.width
                                lastDragTimestamp = now
                            }
                            liveDragDelta = value.translation
                        }
                        .onEnded { value in
                            let finalRight = min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(value.translation.width)))
                            let finalBottom = min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(value.translation.height)))
                            let facingLeft: Bool? = abs(value.translation.width) > 10 ? (value.translation.width < 0) : nil
                            liveDragDelta = .zero
                            lastDragTranslationX = 0
                            isDragging = false
                            controller.commitDragPosition(
                                offsetFromRight: finalRight,
                                offsetFromBottom: finalBottom,
                                facingLeft: facingLeft
                            )
                        }
                )
                .popover(isPresented: $controller.showMenuPopover, arrowEdge: .top) {
                    DabingPetMenu(
                        controller: controller,
                        growth: XiaoyaOSKernel.shared.growth,
                        accent: accent,
                        onOpenShop: onOpenDabingShop,
                        onDismiss: { controller.showMenuPopover = false }
                    )
                }
                .overlay(alignment: .bottomTrailing) {
                    if showVoiceMicPill {
                        voiceHoldPill
                            .padding(.trailing, 20)
                            .padding(.bottom, 12)
                            .transition(.opacity.combined(with: .scale(scale: 0.88)))
                            .zIndex(15)
                    }
                }
                .animation(XiaoyaMotion.micro, value: showVoiceMicPill)
            }
        }
    }

    private var voiceListeningBubble: some View {
        let level = Double(voice.micLevel)
        let tint: Color = voice.isCancelZone ? .orange : accent
        return HStack(spacing: 7) {
            Image(systemName: voice.isCancelZone ? "xmark.circle.fill" : "mic.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
            Text(voice.isCancelZone ? "松手取消" : "大饼在听…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(voice.isCancelZone ? .orange : primaryInk)
            if !voice.isCancelZone {
                HStack(spacing: 2.5) {
                    ForEach(0..<4, id: \.self) { idx in
                        let weight = [0.55, 1.0, 0.82, 0.45][idx]
                        Capsule()
                            .fill(accent)
                            .frame(width: 2.5, height: max(4, CGFloat(4 + level * 12 * weight)))
                    }
                }
                .frame(height: 16)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .xiaoyaLiquidGlass(in: Capsule())
    }

    private var voiceThinkingBubble: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.mini)
            Text(voice.state == .transcribing ? "正在听清…" : "大饼在想…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(primaryInk)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .xiaoyaLiquidGlass(in: Capsule())
    }

    private var voiceHoldPill: some View {
        let isRecording = voice.state == .listening || voice.state == .preparing
        let isSpeaking = voice.state == .speaking
        let pillAccent: Color = voice.isCancelZone ? .orange : accent
        let symbolName: String = {
            if voice.isCancelZone { return "xmark" }
            if isRecording { return "waveform" }
            if isSpeaking { return "speaker.wave.2.fill" }
            return "mic.fill"
        }()

        return HStack(spacing: 4) {
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .bold))
            if isRecording {
                Text(voice.isCancelZone ? "松手取消" : "松开发送")
                    .font(.system(size: 13.5, weight: .semibold))
            } else if isMicHovered {
                Text("按住说话")
                    .font(.system(size: 13.5, weight: .semibold))
            }
        }
        .foregroundStyle(isRecording ? Color.white : primaryInk)
        .padding(.horizontal, (isRecording || isMicHovered) ? 10 : 8)
        .padding(.vertical, 6)
        .background {
            if isRecording {
                Capsule().fill(pillAccent)
            } else {
                Capsule().fill(.clear).xiaoyaLiquidGlass(in: Capsule())
            }
        }
        .overlay(
            Capsule()
                .stroke(isRecording ? pillAccent.opacity(0.6) : pillAccent.opacity(isMicHovered ? 0.45 : 0.22), lineWidth: 1)
        )
        .scaleEffect(isMicPressed ? 0.94 : (isMicHovered ? 1.04 : 1.0))
        .animation(XiaoyaMotion.press, value: isMicPressed)
        .onHover { hovering in
            isMicHovered = hovering
            refreshMicHoverGrace()
        }
        .onDisappear {
            if isMicPressed {
                isMicPressed = false
                voice.endHoldToTalk(forceCancel: true)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isMicPressed {
                        isMicPressed = true
                        refreshMicHoverGrace()
                        voice.beginHoldToTalk(source: .petButton)
                    }
                    let dist = hypot(value.translation.width, value.translation.height)
                    voice.updateCancelZone(dist > 56)
                }
                .onEnded { _ in
                    isMicPressed = false
                    refreshMicHoverGrace()
                    voice.endHoldToTalk()
                }
        )
        .help("按住和大饼说话，拖出按钮范围松手取消")
    }
}
