import SceneKit
import SwiftUI
import XiaoyaUI

/// 由 SwiftUI 的时间线驱动独立场景，窗口失活或被面板遮住时停止采样。
private struct PetStage: NSViewRepresentable {
    let input: DabingMotion.Input
    let time: Double

    final class Stage: SCNView {
        let rig = DabingRig()
        var motion = DabingMotion()

        override var isOpaque: Bool { false }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Stage {
        let view = Stage(frame: .zero)
        view.backgroundColor = .clear
        view.scene = view.rig.scene
        view.pointOfView = view.rig.camera
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.isPlaying = false
        return view
    }

    func updateNSView(_ view: Stage, context: Context) {
        view.rig.pose(view.motion.update(time: time, input: input))
        view.needsDisplay = true
    }
}

struct DabingPetView: View {
    let session: IslandSession
    var celebrating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    var body: some View {
        let covered = session.panel == .cutters || session.panel == .wordMap || session.panel == .map || session.panel == .pause || session.resultsVisible
        let paused = !active || (!celebrating && covered)
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 1 / 30, paused: paused)) { tick in
            let input = session.motionInput(now: tick.date, celebrating: celebrating, reduced: reduceMotion)
            ZStack(alignment: .bottom) {
                Ellipse().fill(.black.opacity(0.18)).frame(height: 10).blur(radius: 5)
                    .padding(.horizontal, 24).padding(.bottom, 3)
                if DabingRig.modelAvailable {
                    PetStage(input: input, time: ProcessInfo.processInfo.systemUptime)
                        .allowsHitTesting(false)
                } else {
                    IslandArt.dabing.resizable().scaledToFit()
                }
            }
            .overlay(alignment: .topTrailing) {
                if input.petAge < 1.6 && !input.celebrating {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(Color.island(0xFF4867))
                        .shadow(color: .white, radius: 2)
                        .offset(y: reduceMotion ? 0 : -input.petAge * 18)
                        .opacity(min(1, max(0, 3 - 2 * input.petAge)))
                } else if input.celebrating {
                    Image(systemName: "sparkles").font(.system(size: 25, weight: .heavy))
                        .foregroundStyle(Color.island(0xFFEF71)).shadow(color: .orange, radius: 2)
                        .offset(x: 3, y: 10)
                } else if input.idle >= DabingMotion.sleepDelay {
                    Image(systemName: "zzz").font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white).shadow(color: .deepSea, radius: 2)
                        .offset(y: reduceMotion ? 0 : sin(input.idle * 1.75) * 3)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("大饼")
    }
}

struct PetCloud: View {
    let session: IslandSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Button { session.pet() } label: {
                ZStack(alignment: .bottom) {
                    ZStack(alignment: .bottom) {
                        Capsule().frame(width: side, height: side * 0.13)
                        ForEach(0..<5, id: \.self) { i in
                            Circle().frame(width: side * (i.isMultiple(of: 2) ? 0.23 : 0.3))
                                .offset(x: CGFloat(i - 2) * side * 0.20)
                        }
                    }
                    .foregroundStyle(.white)
                    .compositingGroup()
                    .shadow(color: Color.island(0xACE1F5), radius: 0, y: 4)
                    .shadow(color: .deepSea.opacity(0.20), radius: 6, y: 6)
                    DabingPetView(session: session)
                        .frame(width: side * 0.92, height: side * 0.92)
                        .padding(.bottom, side * 0.095)
                }
                .contentShape(Rectangle())
                .scaleEffect(hovering && !reduceMotion ? 1.04 : 1)
                .animation(XiaoyaMotion.micro, value: hovering)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover { hovering = $0 }
            .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in session.pet() })
            .help("摸摸大饼")
            .accessibilityLabel("摸摸大饼")
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}
