import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Fullscreen Gift Redemption Celebration Stage (Bursting Gift + Fireworks + Sunburst + Cheering Dabing)

@MainActor
struct GiftCelebrationOverlayView: View {
    let event: GiftCelebrationEvent
    @ObservedObject var dabing: DabingCompanionService
    let accent: Color
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var badgePopped = false
    @State private var startDate = Date()
    @State private var isHoveringCard = false
    @State private var autoDismissTask: Task<Void, Never>?

    private var accentInk: Color { XiaoyaAccentContrast(accent).onPaper }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Soft warm translucent scrim
                Color.black.opacity(appeared ? 0.42 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }

                // Luminous golden radial stage glow
                RadialGradient(
                    colors: [
                        Color(red: 1.00, green: 0.89, blue: 0.52).opacity(appeared ? 0.44 : 0.0),
                        accent.opacity(appeared ? 0.18 : 0.0),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 24,
                    endRadius: min(proxy.size.width, proxy.size.height) * 0.60
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                // Fullscreen 60fps sunburst + fireworks + starburst confetti canvas
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                        GiftFireworksCanvas(elapsed: elapsed, accent: accent)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // Center celebration showcase: Cheering Dabing + Bursting Gift Emblem + Luminous Prize Card
                VStack(spacing: -14) {
                    celebrationHeroStage
                        .zIndex(2)

                    celebrationPrizeCard
                        .zIndex(1)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: 580)
                .scaleEffect(appeared ? 1.0 : (reduceMotion ? 1.0 : 0.82))
                .opacity(appeared ? 1.0 : 0.0)
                .onHover { hovering in
                    isHoveringCard = hovering
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onExitCommand {
            onDismiss()
        }
        .onAppear {
            startDate = Date()
            playCelebrationChime()
            withAnimation(XiaoyaMotion.resolve(.spring(response: 0.42, dampingFraction: 0.72), reduceMotion: reduceMotion)) {
                appeared = true
            }
            withAnimation(XiaoyaMotion.resolve(.spring(response: 0.56, dampingFraction: 0.62).delay(0.08), reduceMotion: reduceMotion)) {
                badgePopped = true
            }
            startAutoDismissTimer()
        }
        .onDisappear {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        }
    }

    // MARK: - Hero Stage (Gift Emblem + Cheering Dabing)

    private var celebrationHeroStage: some View {
        let displaySettings: DabingPetSettings = {
            var s = dabing.profile.settings
            s.scalePreset = .standard
            return s
        }()

        return HStack(alignment: .bottom, spacing: 10) {
            // Bursting Golden Gift Emblem
            ZStack {
                // Expanding golden halo ring
                Circle()
                    .stroke(
                        Color(red: 1.0, green: 0.86, blue: 0.42).opacity(badgePopped ? 0.0 : 0.85),
                        lineWidth: badgePopped ? 2 : 8
                    )
                    .frame(width: badgePopped ? 148 : 66, height: badgePopped ? 148 : 66)
                    .animation(.easeOut(duration: 0.9), value: badgePopped)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 1.0, green: 0.94, blue: 0.68).opacity(0.95),
                                Color(red: 0.98, green: 0.76, blue: 0.28).opacity(0.92),
                            ],
                            center: .topLeading,
                            startRadius: 6,
                            endRadius: 56
                        )
                    )
                    .frame(width: 84, height: 84)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 2.5))
                    .shadow(color: Color(red: 0.95, green: 0.68, blue: 0.14).opacity(0.45), radius: 18, y: 8)

                emblemIcon
                    .scaleEffect(badgePopped ? 1.0 : 0.4)
            }
            .frame(width: 112, height: 112)
            .offset(y: -14)

            // Cheering Dabing Sprite
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                DabingSpriteCanvas(
                    timeSec: timeline.date.timeIntervalSinceReferenceDate,
                    mode: .happy,
                    fetchPhase: .idle,
                    focusActive: false,
                    isPerchedOnFocus: false,
                    settings: displaySettings,
                    scarf: dabing.scarfStyle,
                    outfitId: dabing.profile.outfitId,
                    flipX: false,
                    isDragging: false,
                    dragSwingAngle: 0,
                    landingBounceAge: nil,
                    pawSwatAge: nil,
                    lookOffset: .zero,
                    actionElapsed: 0,
                    snackFlight: nil,
                    particles: [],
                    voiceVisualState: dabing.voiceVisualState,
                    voiceLevel: dabing.voiceLevel,
                    activeFestival: XiaoyaSeasonalTheme.shared.activeFestival
                )
                .frame(width: 176, height: 146)
                .scaleEffect(1.16)
            }
        }
        .frame(height: 158)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var emblemIcon: some View {
        switch event.kind {
        case .wishGift:
            Image(systemName: "gift.fill")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(Color(red: 0.56, green: 0.28, blue: 0.04))
        case .outfit(let outfitId):
            XiaoyaOutfitGlyph(outfitId: outfitId)
                .foregroundStyle(Color(red: 0.56, green: 0.28, blue: 0.04))
                .scaleEffect(1.65)
        case .scarf(let scarfId):
            let scarf = ForestScarfOption.resolve(scarfId)
            Circle()
                .fill(LinearGradient(colors: [scarf.lightColor, scarf.mainColor], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Color.white, lineWidth: 3))
        }
    }

    // MARK: - Prize Card

    private var celebrationPrizeCard: some View {
        VStack(spacing: 16) {
            // Eyebrow pill
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .bold))
                Text("兑换成功")
                    .font(XiaoyaType.rounded(15, weight: .bold))
            }
            .foregroundStyle(accentInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(accent.opacity(0.12), in: Capsule())

            // Big Prize Title
            Text(event.title)
                .font(XiaoyaType.rounded(30, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            // Cost spent pill
            Text(event.costLabel)
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(XiaoyaPalette.subtleSurface, in: Capsule())

            // Joyful subtitle
            Text(event.subtitle)
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.top, 2)

            // Single Primary CTA
            Button {
                onDismiss()
            } label: {
                Label("太开心啦！", systemImage: "sparkles")
                    .font(XiaoyaType.rounded(17, weight: .bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .padding(.top, 6)
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(red: 0.99, green: 0.99, blue: 0.97).opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.95), Color(red: 0.98, green: 0.84, blue: 0.44).opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
        )
        .shadow(color: .black.opacity(0.22), radius: 34, y: 16)
    }

    private func playCelebrationChime() {
        NSSound(named: NSSound.Name("Hero"))?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
    }

    private func startAutoDismissTimer() {
        autoDismissTask?.cancel()
        autoDismissTask = Task { @MainActor in
            var idle = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if isHoveringCard {
                    idle = 0
                } else {
                    idle += 1
                    if idle >= 10 {
                        onDismiss()
                        return
                    }
                }
            }
        }
    }
}

// MARK: - 60fps Sunburst + Multi-Wave Fireworks + Confetti Canvas

private struct GiftFireworksCanvas: View {
    let elapsed: Double
    let accent: Color

    private struct BurstSpec {
        let delay: Double
        let cxRatio: Double
        let cyRatio: Double
        let count: Int
        let maxRadius: Double
        let seed: Int
    }

    private static let bursts: [BurstSpec] = [
        BurstSpec(delay: 0.00, cxRatio: 0.50, cyRatio: 0.42, count: 34, maxRadius: 280, seed: 11),
        BurstSpec(delay: 0.24, cxRatio: 0.24, cyRatio: 0.30, count: 24, maxRadius: 210, seed: 23),
        BurstSpec(delay: 0.42, cxRatio: 0.76, cyRatio: 0.28, count: 24, maxRadius: 210, seed: 37),
        BurstSpec(delay: 0.78, cxRatio: 0.32, cyRatio: 0.62, count: 20, maxRadius: 190, seed: 53),
        BurstSpec(delay: 1.05, cxRatio: 0.72, cyRatio: 0.58, count: 22, maxRadius: 200, seed: 71),
        BurstSpec(delay: 1.55, cxRatio: 0.50, cyRatio: 0.26, count: 28, maxRadius: 240, seed: 89),
    ]

    private static let palette: [Color] = [
        Color(red: 1.00, green: 0.78, blue: 0.24), // warm gold
        Color(red: 0.98, green: 0.47, blue: 0.36), // coral blossom
        Color(red: 0.26, green: 0.78, blue: 0.62), // fresh jade
        Color(red: 0.40, green: 0.68, blue: 0.98), // sky blue
        Color(red: 0.99, green: 0.64, blue: 0.76), // peach pink
        Color(red: 1.00, green: 0.92, blue: 0.56), // pale gold
    ]

    var body: some View {
        Canvas { ctx, size in
            drawRays(in: &ctx, size: size)
            drawFireworks(in: &ctx, size: size)
            drawConfetti(in: &ctx, size: size)
        }
    }

    private func drawRays(in ctx: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.46)
        let maxDim = max(size.width, size.height)
        let rayFade = min(1.0, elapsed / 0.35) * max(0.38, 1.0 - elapsed * 0.04)
        let rayCount = 14
        let baseAngle = elapsed * 0.18
        for i in 0..<rayCount {
            let a0 = baseAngle + Double(i) * (2.0 * .pi / Double(rayCount))
            let a1 = a0 + (.pi / Double(rayCount)) * 0.62
            var wedge = Path()
            wedge.move(to: center)
            wedge.addLine(to: CGPoint(x: center.x + CGFloat(cos(a0)) * maxDim, y: center.y + CGFloat(sin(a0)) * maxDim))
            wedge.addLine(to: CGPoint(x: center.x + CGFloat(cos(a1)) * maxDim, y: center.y + CGFloat(sin(a1)) * maxDim))
            wedge.closeSubpath()
            ctx.fill(wedge, with: .color(Color(red: 1.0, green: 0.92, blue: 0.62).opacity(0.065 * rayFade)))
        }
    }

    private func drawFireworks(in ctx: inout GraphicsContext, size: CGSize) {
        for burst in Self.bursts {
            let bt = elapsed - burst.delay
            guard bt > 0, bt < 2.2 else { continue }
            let progress = bt / 2.2
            let ease = 1.0 - pow(1.0 - min(1.0, bt / 0.95), 3.0)
            let fade = max(0.0, 1.0 - max(0.0, (progress - 0.32) / 0.68))
            let origin = CGPoint(x: size.width * burst.cxRatio, y: size.height * burst.cyRatio)

            if bt < 0.75 {
                let ringP = bt / 0.75
                let ringR = CGFloat(burst.maxRadius * 0.62 * ringP)
                let ringRect = CGRect(x: origin.x - ringR, y: origin.y - ringR, width: ringR * 2, height: ringR * 2)
                ctx.stroke(
                    Path(ellipseIn: ringRect),
                    with: .color(Color(red: 1.0, green: 0.88, blue: 0.50).opacity((1.0 - ringP) * 0.42)),
                    lineWidth: 2.2
                )
            }

            for i in 0..<burst.count {
                let h1 = hash(burst.seed * 131 + i * 17)
                let h2 = hash(burst.seed * 97 + i * 31)
                let angle = (Double(i) / Double(burst.count)) * 2.0 * .pi + (h1 - 0.5) * 0.28
                let speedFactor = 0.55 + h2 * 0.55
                let dist = burst.maxRadius * speedFactor * ease
                let gravity = 92.0 * bt * bt
                let px = origin.x + CGFloat(cos(angle) * dist)
                let py = origin.y + CGFloat(sin(angle) * dist + gravity)
                let color = Self.palette[(burst.seed + i) % Self.palette.count]
                let sparkSize = CGFloat((4.5 + h1 * 4.5) * (0.55 + 0.45 * fade))

                let prevDist = max(0, dist - 18.0 * (1.0 - progress))
                let tx = origin.x + CGFloat(cos(angle) * prevDist)
                let ty = origin.y + CGFloat(sin(angle) * prevDist + gravity * 0.92)
                var trail = Path()
                trail.move(to: CGPoint(x: tx, y: ty))
                trail.addLine(to: CGPoint(x: px, y: py))
                ctx.stroke(trail, with: .color(color.opacity(fade * 0.52)), style: StrokeStyle(lineWidth: sparkSize * 0.42, lineCap: .round))

                if i % 3 == 0 {
                    ctx.fill(starPath(center: CGPoint(x: px, y: py), radius: sparkSize * 1.15), with: .color(color.opacity(fade)))
                } else {
                    let dotRect = CGRect(x: px - sparkSize * 0.5, y: py - sparkSize * 0.5, width: sparkSize, height: sparkSize)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(color.opacity(fade)))
                }
            }
        }
    }

    private func drawConfetti(in ctx: inout GraphicsContext, size: CGSize) {
        let confettiCount = 56
        let rainFade = min(1.0, elapsed / 0.25)
        for i in 0..<confettiCount {
            let h1 = hash(i * 43 + 7)
            let h2 = hash(i * 67 + 19)
            let h3 = hash(i * 89 + 29)
            let startDelay = h1 * 1.2
            let t = elapsed - startDelay
            guard t > 0 else { continue }
            let fallSpeed = 125.0 + h2 * 135.0
            let totalH = Double(size.height) + 120.0
            let rawY = (t * fallSpeed).truncatingRemainder(dividingBy: totalH)
            let y = CGFloat(rawY - 60.0)
            let sway = sin(t * (2.2 + h3 * 2.5) + h1 * 6.28) * (24.0 + h2 * 26.0)
            let x = CGFloat(h1 * Double(size.width) + sway)
            let rot = Angle.radians(t * (2.5 + h2 * 4.0) + h3 * 6.28)
            let w: CGFloat = CGFloat(7.0 + h3 * 6.0)
            let h: CGFloat = CGFloat(4.0 + h2 * 3.5)
            let color = (i % 7 == 0) ? accent : Self.palette[i % Self.palette.count]
            let yFade = 1.0 - (Double(y) / Double(size.height)) * 0.28
            let alpha = rainFade * 0.85 * max(0.0, min(1.0, yFade))

            ctx.drawLayer { layer in
                layer.translateBy(x: x, y: y)
                layer.rotate(by: rot)
                let rect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                layer.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color.opacity(alpha)))
            }
        }
    }

    private func hash(_ n: Int) -> Double {
        let x = sin(Double(n) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }

    private func starPath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        let inner = radius * 0.45
        for i in 0..<8 {
            let a = Double(i) * (.pi / 4.0) - (.pi / 2.0)
            let r = (i % 2 == 0) ? radius : inner
            let pt = CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}
