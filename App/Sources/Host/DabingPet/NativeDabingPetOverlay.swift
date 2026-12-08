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
    let isEditingDesktop: Bool
    var isHiddenForLittleForest: Bool = false
    var isSteppedAsideForApp: Bool = false
    var homeworkAvoidanceRightWidth: CGFloat = 0
    let accent: Color
    let primaryInk: Color

    @StateObject private var rightClickMonitor = DesktopEntityRightClickMonitor()
    @State private var isDragging = false
    @State private var liveDragDelta: CGSize = .zero
    @State private var lastDragTranslationX: CGFloat = 0
    @State private var lastDragTimestamp: Date = Date()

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
                        weakController.showMenuPopover.toggle()
                    }
                    rightClickMonitor.start()
                }
                .onChange(of: shouldStepAside) { _, steppedAside in
                    if steppedAside {
                        controller.showMenuPopover = false
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
                    }
                }
                .onDisappear {
                    rightClickMonitor.stop()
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
        let accessoryHeadroom: CGFloat = (acc == .sprout || acc == .sleepCap || acc == .bow) ? 12 : 0
        return max(8, baseClearance - accessoryHeadroom) * sf
    }

    private func petCluster(stageSize: CGSize, maxFromRight: Double, maxFromBottom: Double) -> some View {
        let cw = controller.effectiveCanvasWidth
        let ch = controller.effectiveCanvasHeight

        return VStack(spacing: 0) {
            if let speech = controller.speechText, !speech.isEmpty {
                Text(speech)
                    .font(.system(size: 12, weight: .semibold))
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
                    particles: controller.particles
                )
                .frame(width: cw, height: ch)
                .contentShape(DabingEntityHitShape(mode: controller.mode, anglePreference: controller.profile.settings.anglePreference))
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let pt):
                        controller.isHovered = true
                        rightClickMonitor.isTargetHovered = true
                        controller.handleCanvasHoverMove(localPoint: pt, canvasSize: CGSize(width: cw, height: ch))
                    case .ended:
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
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
                    DabingRightClickMenuPopover(
                        controller: controller,
                        stageSize: stageSize,
                        accent: accent
                    )
                }
            }
        }
    }
}
