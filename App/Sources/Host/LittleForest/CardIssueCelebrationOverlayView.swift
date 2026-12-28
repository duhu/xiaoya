import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Fullscreen 3D Holographic Guardian Card Reveal Ceremony

@MainActor
struct CardIssueCelebrationOverlayView: View {
    let event: CardIssueCelebrationEvent
    @ObservedObject var dabing: DabingCompanionService
    let accent: Color
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stageAppeared = false
    @State private var cardEntered = false
    @State private var flipAngle: Double = 0
    @State private var revealed = false
    @State private var badgePopped = false
    @State private var fanSpread = false
    @State private var infoAppeared = false
    @State private var startDate = Date()
    @State private var hoverPoint: CGPoint? = nil
    @State private var ceremonyTask: Task<Void, Never>? = nil

    private var accentInk: Color { XiaoyaAccentContrast(accent).onPaper }

    private static let flipMoment: Double = 0.66
    private static let cardWidth: CGFloat = 252
    private static let cardHeight: CGFloat = 378

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Cosmic deep-sapphire backdrop scrim
                Color(red: 0.035, green: 0.055, blue: 0.135)
                    .opacity(stageAppeared ? 0.80 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if revealed { onDismiss() }
                    }

                // Luminous celestial nebula radial glow
                RadialGradient(
                    colors: [
                        Color(red: 1.00, green: 0.86, blue: 0.44).opacity(revealed ? 0.46 : (stageAppeared ? 0.24 : 0.0)),
                        accent.opacity(revealed ? 0.20 : 0.08),
                        Color(red: 0.12, green: 0.16, blue: 0.36).opacity(stageAppeared ? 0.30 : 0.0),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: min(proxy.size.width, proxy.size.height) * 0.66
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                // Fullscreen 60fps summoning rings + shockwave + fireworks + stardust + confetti
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                        CardCeremonyCanvas(
                            elapsed: elapsed,
                            flipMoment: Self.flipMoment,
                            firstLight: event.firstLight,
                            accent: accent
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // Main Showcase Stage
                let wideLayout = proxy.size.width >= 900
                Group {
                    if wideLayout {
                        HStack(alignment: .center, spacing: 42) {
                            heroCardColumn
                            celebrationInfoColumn
                                .frame(maxWidth: 420)
                        }
                    } else {
                        VStack(spacing: 22) {
                            heroCardColumn
                            celebrationInfoColumn
                                .frame(maxWidth: 460)
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 24)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onExitCommand {
            onDismiss()
        }
        .onAppear {
            runCeremony()
        }
        .onDisappear {
            ceremonyTask?.cancel()
            ceremonyTask = nil
        }
    }

    // MARK: - Hero 3D Card Stage

    private var heroCardColumn: some View {
        VStack(spacing: 14) {
            if event.firstLight {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .bold))
                    Text("新守护兽图鉴点亮")
                        .font(XiaoyaType.rounded(15, weight: .bold))
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundStyle(Color(red: 0.34, green: 0.18, blue: 0.02))
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 1.00, green: 0.94, blue: 0.66),
                            Color(red: 0.98, green: 0.78, blue: 0.28),
                            Color(red: 1.00, green: 0.91, blue: 0.56),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
                .overlay(Capsule().stroke(Color.white.opacity(0.88), lineWidth: 1.4))
                .shadow(color: Color(red: 1.0, green: 0.80, blue: 0.24).opacity(0.55), radius: 16, y: 4)
                .scaleEffect(badgePopped ? 1.0 : 0.6)
                .opacity(badgePopped ? 1.0 : 0.0)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                let tilt = interactiveTiltAngles()
                let floatY: CGFloat = (!reduceMotion && revealed) ? CGFloat(sin(elapsed * 2.1) * 5.0) : 0
                let sweepPhase = reduceMotion ? -1.0 : ((elapsed - Self.flipMoment).truncatingRemainder(dividingBy: 3.0)) / 3.0
                let companionCount = min(max(0, event.quantity - 1), 4)

                ZStack {
                    // Golden sacred aura behind the card
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.88, blue: 0.45).opacity(revealed ? 0.58 : 0.30),
                                    Color(red: 0.98, green: 0.64, blue: 0.22).opacity(revealed ? 0.24 : 0.08),
                                    Color.clear,
                                ],
                                center: .center,
                                startRadius: 20,
                                endRadius: 210
                            )
                        )
                        .frame(width: Self.cardWidth + 110, height: Self.cardHeight + 110)
                        .allowsHitTesting(false)

                    // Multi-card fanned deck copies when issuing quantity > 1
                    if companionCount > 0 {
                        ForEach(0..<companionCount, id: \.self) { idx in
                            let fanAngles: [Double] = companionCount == 1
                                ? [11]
                                : (companionCount == 2 ? [-11, 11]
                                   : (companionCount == 3 ? [-15, 9, 17] : [-18, -9, 9, 18]))
                            let angle = fanAngles[idx]
                            let offsetX = CGFloat(angle) * 2.4
                            let offsetY = abs(CGFloat(angle)) * 0.55
                            cardFrontFace(sweepPhase: -1.0, isCompanion: true)
                                .frame(width: Self.cardWidth * 0.90, height: Self.cardHeight * 0.90)
                                .opacity(fanSpread ? 0.82 : 0.0)
                                .offset(x: fanSpread ? offsetX : 0, y: fanSpread ? offsetY : 12)
                                .rotationEffect(.degrees(fanSpread ? angle : 0))
                                .shadow(color: Color(red: 1.0, green: 0.80, blue: 0.28).opacity(0.28), radius: 14, y: 8)
                        }
                    }

                    // Primary 3D Flipping Hero Card
                    ZStack {
                        // Ornate Card Back (visible for flipAngle < 90)
                        GuardianCardBackView(width: Self.cardWidth, height: Self.cardHeight)
                            .rotation3DEffect(.degrees(flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                            .opacity(flipAngle < 90 ? 1.0 : 0.0)

                        // Luminous Guardian Card Front (visible for flipAngle >= 90)
                        cardFrontFace(sweepPhase: sweepPhase, isCompanion: false)
                            .rotation3DEffect(.degrees(flipAngle - 180), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                            .opacity(flipAngle >= 90 ? 1.0 : 0.0)
                    }
                    .frame(width: Self.cardWidth, height: Self.cardHeight)
                    .rotation3DEffect(.degrees(tilt.x), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                    .rotation3DEffect(.degrees(tilt.y), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                    .scaleEffect(cardScale(elapsed: elapsed))
                    .offset(y: cardEntered ? floatY : 96)
                    .opacity(cardEntered ? 1.0 : 0.0)
                    .onContinuousHover { phase in
                        guard revealed, !reduceMotion else { return }
                        switch phase {
                        case .active(let location):
                            hoverPoint = location
                        case .ended:
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) {
                                hoverPoint = nil
                            }
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        quantityEmblem
                            .offset(x: 20, y: -16)
                            .scaleEffect(badgePopped ? 1.0 : 0.25)
                            .opacity(badgePopped ? 1.0 : 0.0)
                    }
                }
                .frame(width: Self.cardWidth + 96, height: Self.cardHeight + 48)
            }

            Text(revealed ? "移动鼠标轻倾卡面，欣赏全息星辉流光" : "正在召唤守护兽...")
                .font(XiaoyaType.rounded(13.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.76))
        }
    }

    private func cardScale(elapsed: Double) -> CGFloat {
        if !cardEntered { return 0.55 }
        if reduceMotion { return 1.0 }
        if !revealed {
            // Subtle energetic charge pulse before flip
            let charge = min(1.0, elapsed / Self.flipMoment)
            return CGFloat(0.92 + charge * 0.08)
        }
        let sinceFlip = max(0, elapsed - Self.flipMoment)
        if sinceFlip < 0.28 {
            let p = sinceFlip / 0.28
            return CGFloat(1.0 + sin(p * .pi) * 0.10)
        }
        return hoverPoint != nil ? 1.03 : 1.0
    }

    private func interactiveTiltAngles() -> (x: Double, y: Double) {
        guard revealed, !reduceMotion, let pt = hoverPoint else { return (0, 0) }
        let nx = max(-1.0, min(1.0, (Double(pt.x) / Double(Self.cardWidth)) * 2.0 - 1.0))
        let ny = max(-1.0, min(1.0, (Double(pt.y) / Double(Self.cardHeight)) * 2.0 - 1.0))
        return (x: -ny * 9.5, y: nx * 11.5)
    }

    private func cardFrontFace(sweepPhase: Double, isCompanion: Bool) -> some View {
        let cornerRadius = Self.cardWidth * 0.062
        return ZStack {
            if let img = ForestCardAlbum.image(for: event.cardId) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.20, blue: 0.44), Color(red: 0.07, green: 0.11, blue: 0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 12) {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(Color(red: 1.0, green: 0.86, blue: 0.42))
                    Text(XiaoyaTextSanitizer.clean(event.cardName))
                        .font(XiaoyaType.rounded(26, weight: .bold))
                        .foregroundStyle(.white)
                }
            }

            if !isCompanion {
                // Periodic + hover-reactive diagonal holographic prism sheen
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let hoverOffset: CGFloat = {
                        guard let pt = hoverPoint else { return 0 }
                        return (pt.x / max(1, w) - 0.5) * w * 0.95
                    }()
                    let sweepActive = sweepPhase >= 0 && sweepPhase < 0.45
                    let sweepX: CGFloat = sweepActive
                        ? CGFloat((sweepPhase / 0.45) * 2.6 - 1.3) * w
                        : (hoverPoint != nil ? hoverOffset : -w * 2.2)

                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color(red: 1.0, green: 0.95, blue: 0.65).opacity(0.08),
                            Color(red: 0.55, green: 0.92, blue: 1.00).opacity(0.28),
                            Color.white.opacity(0.46),
                            Color(red: 1.0, green: 0.82, blue: 0.94).opacity(0.26),
                            Color(red: 1.0, green: 0.90, blue: 0.48).opacity(0.14),
                            Color.clear,
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: w * 0.78, height: h * 1.65)
                    .rotationEffect(.degrees(22))
                    .offset(x: sweepX, y: -h * 0.25)
                    .blendMode(.plusLighter)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 1.00, green: 0.96, blue: 0.78),
                            Color(red: 0.98, green: 0.76, blue: 0.24),
                            Color.white.opacity(0.90),
                            Color(red: 0.92, green: 0.65, blue: 0.16),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isCompanion ? 1.5 : 2.6
                )
        )
        .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.30).opacity(isCompanion ? 0.20 : 0.52), radius: isCompanion ? 10 : 28, y: 12)
        .shadow(color: Color.black.opacity(0.42), radius: 22, y: 14)
    }

    private var quantityEmblem: some View {
        HStack(spacing: 3) {
            Text("+\(event.quantity)")
                .font(XiaoyaType.rounded(22, weight: .black))
                .monospacedDigit()
            Text("张")
                .font(XiaoyaType.rounded(14, weight: .bold))
        }
        .foregroundStyle(Color(red: 0.36, green: 0.18, blue: 0.02))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.95, blue: 0.66),
                    Color(red: 0.98, green: 0.74, blue: 0.22),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: Capsule()
        )
        .overlay(Capsule().stroke(Color.white.opacity(0.92), lineWidth: 2))
        .shadow(color: Color(red: 0.96, green: 0.68, blue: 0.14).opacity(0.60), radius: 14, y: 5)
    }

    // MARK: - Cheering Dabing & Celebration Info Card

    private var celebrationInfoColumn: some View {
        let displaySettings: DabingPetSettings = {
            var s = dabing.profile.settings
            s.scalePreset = .standard
            return s
        }()

        return VStack(spacing: -18) {
            // Cheering Dabing perched joyfully atop the award card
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
                    voiceLevel: dabing.voiceLevel
                )
                .frame(width: 172, height: 140)
                .scaleEffect(1.12)
            }
            .zIndex(2)
            .allowsHitTesting(false)

            VStack(spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: event.firstLight ? "crown.fill" : "sparkles")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(event.firstLight ? "首次点亮守护兽！" : "守护兽卡发放成功！")
                        .font(XiaoyaType.rounded(15, weight: .bold))
                }
                .foregroundStyle(accentInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(accent.opacity(0.13), in: Capsule())

                VStack(spacing: 5) {
                    Text(XiaoyaTextSanitizer.clean(event.cardName))
                        .font(XiaoyaType.rounded(30, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(XiaoyaTextSanitizer.clean(event.subject))
                        .font(XiaoyaType.rounded(15.5, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                // Reason / Exam Score Highlight
                VStack(spacing: 5) {
                    if let examSubject = event.examSubject, let scoreStr = event.formattedExamScore {
                        HStack(spacing: 6) {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color(red: 0.86, green: 0.56, blue: 0.08))
                            Text("\(XiaoyaTextSanitizer.clean(examSubject))考试 \(scoreStr) 分")
                                .font(XiaoyaType.rounded(16, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 7)
                        .background(Color(red: 1.0, green: 0.94, blue: 0.78), in: Capsule())
                    } else if !event.reason.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(event.reason))
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    }

                    if !event.note.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(event.note))
                            .font(XiaoyaType.rounded(13.5))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Wallet & Collection Stats Strip
                HStack(spacing: 18) {
                    statMetric(title: "本次获得", value: "+\(event.quantity)", unit: "张", highlight: true)
                    Divider().frame(height: 28)
                    statMetric(title: "该卡累计", value: "\(event.newEarned)", unit: "张", highlight: false)
                    Divider().frame(height: 28)
                    statMetric(title: "当前可用", value: "\(event.newAvailable)", unit: "张", highlight: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(XiaoyaPalette.subtleSurface.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button {
                    onDismiss()
                } label: {
                    Label("收进卡册！", systemImage: "sparkles")
                        .font(XiaoyaType.rounded(17, weight: .bold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 4)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .padding(.top, 2)
            }
            .padding(.horizontal, 30)
            .padding(.top, 28)
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(red: 0.99, green: 0.99, blue: 0.97).opacity(0.96))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), Color(red: 0.98, green: 0.84, blue: 0.42).opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.6
                    )
            )
            .shadow(color: .black.opacity(0.28), radius: 32, y: 16)
            .zIndex(1)
        }
        .scaleEffect(infoAppeared ? 1.0 : (reduceMotion ? 1.0 : 0.86))
        .opacity(infoAppeared ? 1.0 : 0.0)
        .offset(y: infoAppeared ? 0 : (reduceMotion ? 0 : 22))
    }

    private func statMetric(title: String, value: String, unit: String, highlight: Bool) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(XiaoyaType.rounded(13, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(XiaoyaType.rounded(19, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(highlight ? accentInk : XiaoyaPalette.ink)
                Text(unit)
                    .font(XiaoyaType.rounded(13, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Choreography & Audio

    private func runCeremony() {
        startDate = Date()
        if reduceMotion {
            stageAppeared = true
            cardEntered = true
            flipAngle = 180
            revealed = true
            fanSpread = true
            badgePopped = true
            infoAppeared = true
            NSSound(named: NSSound.Name("Hero"))?.play()
            return
        }

        NSSound(named: NSSound.Name("Ping"))?.play()
        withAnimation(.easeOut(duration: 0.30)) {
            stageAppeared = true
        }
        withAnimation(.spring(response: 0.50, dampingFraction: 0.74)) {
            cardEntered = true
        }

        ceremonyTask?.cancel()
        ceremonyTask = Task { @MainActor in
            // Anticipation wind-up before flip
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) {
                flipAngle = -16
            }

            // Dramatic 3D 180-degree flip & shockwave reveal
            try? await Task.sleep(for: .milliseconds(210))
            guard !Task.isCancelled else { return }
            NSSound(named: NSSound.Name("Hero"))?.play()
            withAnimation(.spring(response: 0.62, dampingFraction: 0.68)) {
                flipAngle = 180
                revealed = true
            }

            // Companion deck unfurl + +N badge + celebratory chime
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            NSSound(named: NSSound.Name("Glass"))?.play()
            withAnimation(.spring(response: 0.52, dampingFraction: 0.66)) {
                fanSpread = true
                badgePopped = true
            }

            // Right-side Dabing + award info entrance
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.76)) {
                infoAppeared = true
            }
        }
    }
}

// MARK: - Ornate Celestial Card Back (Shown Before 3D Flip)

private struct GuardianCardBackView: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let radius = width * 0.062
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.12, blue: 0.30),
                    Color(red: 0.12, green: 0.20, blue: 0.46),
                    Color(red: 0.06, green: 0.10, blue: 0.26),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Celestial compass circles
            Circle()
                .stroke(Color(red: 0.98, green: 0.84, blue: 0.44).opacity(0.32), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .frame(width: width * 0.74, height: width * 0.74)

            Circle()
                .stroke(Color(red: 1.00, green: 0.90, blue: 0.56).opacity(0.55), lineWidth: 2)
                .frame(width: width * 0.52, height: width * 0.52)

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 1.00, green: 0.93, blue: 0.64),
                                    Color(red: 0.94, green: 0.70, blue: 0.20),
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: 38
                            )
                        )
                        .frame(width: 68, height: 68)
                        .shadow(color: Color(red: 1.0, green: 0.84, blue: 0.34).opacity(0.65), radius: 16)

                    Image(systemName: "sparkles")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color(red: 0.14, green: 0.18, blue: 0.42))
                }

                Text("星芽守护兽")
                    .font(XiaoyaType.rounded(18, weight: .bold))
                    .foregroundStyle(Color(red: 1.00, green: 0.92, blue: 0.64))
                    .tracking(2.5)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius - 7, style: .continuous)
                .stroke(Color(red: 0.98, green: 0.84, blue: 0.44).opacity(0.55), lineWidth: 1.2)
                .padding(8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.94, blue: 0.70), Color(red: 0.92, green: 0.68, blue: 0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.8
                )
        )
        .shadow(color: Color(red: 0.98, green: 0.78, blue: 0.28).opacity(0.42), radius: 24, y: 10)
    }
}

// MARK: - 60fps Ceremony VFX Canvas (Summon Ring + Shockwave + Fireworks + Stardust + Confetti)

private struct CardCeremonyCanvas: View {
    let elapsed: Double
    let flipMoment: Double
    let firstLight: Bool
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
        BurstSpec(delay: 0.02, cxRatio: 0.36, cyRatio: 0.48, count: 40, maxRadius: 310, seed: 13),
        BurstSpec(delay: 0.16, cxRatio: 0.66, cyRatio: 0.34, count: 28, maxRadius: 230, seed: 29),
        BurstSpec(delay: 0.34, cxRatio: 0.20, cyRatio: 0.26, count: 26, maxRadius: 210, seed: 47),
        BurstSpec(delay: 0.52, cxRatio: 0.80, cyRatio: 0.56, count: 26, maxRadius: 220, seed: 61),
        BurstSpec(delay: 0.85, cxRatio: 0.50, cyRatio: 0.22, count: 32, maxRadius: 250, seed: 83),
        BurstSpec(delay: 1.25, cxRatio: 0.28, cyRatio: 0.68, count: 22, maxRadius: 190, seed: 101),
        BurstSpec(delay: 1.65, cxRatio: 0.72, cyRatio: 0.28, count: 28, maxRadius: 230, seed: 127),
    ]

    private static let palette: [Color] = [
        Color(red: 1.00, green: 0.82, blue: 0.26), // imperial gold
        Color(red: 0.99, green: 0.44, blue: 0.32), // koi vermilion
        Color(red: 0.30, green: 0.84, blue: 0.66), // jade sprout
        Color(red: 0.42, green: 0.74, blue: 1.00), // celestial sky
        Color(red: 1.00, green: 0.66, blue: 0.80), // blossom pink
        Color(red: 1.00, green: 0.94, blue: 0.64), // pale starlight
        Color(red: 0.76, green: 0.58, blue: 1.00), // mystic violet
    ]

    var body: some View {
        Canvas { ctx, size in
            let focal = CGPoint(x: size.width >= 900 ? size.width * 0.35 : size.width * 0.50, y: size.height * 0.48)
            drawSummoningSpiral(in: &ctx, focal: focal)
            drawShockwaveAndRays(in: &ctx, size: size, focal: focal)
            drawFireworks(in: &ctx, size: size)
            drawRisingStardust(in: &ctx, size: size, focal: focal)
            drawConfetti(in: &ctx, size: size)
        }
    }

    private func drawSummoningSpiral(in ctx: inout GraphicsContext, focal: CGPoint) {
        guard elapsed < flipMoment + 0.35 else { return }
        let p = min(1.0, elapsed / flipMoment)
        let fadeOut = elapsed > flipMoment ? max(0.0, 1.0 - (elapsed - flipMoment) / 0.35) : 1.0

        // Contracting sacred magic ring
        let ringRadius = CGFloat(240.0 - p * 95.0)
        let ringRect = CGRect(x: focal.x - ringRadius, y: focal.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)
        ctx.stroke(
            Path(ellipseIn: ringRect),
            with: .color(Color(red: 1.0, green: 0.88, blue: 0.48).opacity(0.45 * p * fadeOut)),
            style: StrokeStyle(lineWidth: 2.2, dash: [10, 8], dashPhase: CGFloat(-elapsed * 120))
        )

        // 16 converging golden energy motes
        for i in 0..<16 {
            let baseA = Double(i) * (2.0 * .pi / 16.0) + elapsed * 3.4
            let dist = (280.0 * (1.0 - p * 0.72)) + sin(Double(i) * 1.7) * 28.0
            let pt = CGPoint(x: focal.x + CGFloat(cos(baseA) * dist), y: focal.y + CGFloat(sin(baseA) * dist))
            let r = CGFloat(3.5 + p * 3.5)
            ctx.fill(starPath(center: pt, radius: r), with: .color(Color(red: 1.0, green: 0.92, blue: 0.62).opacity(0.85 * fadeOut)))
        }
    }

    private func drawShockwaveAndRays(in ctx: inout GraphicsContext, size: CGSize, focal: CGPoint) {
        let rt = elapsed - flipMoment
        guard rt > 0 else { return }

        // Rotating celestial sunburst rays
        let maxDim = max(size.width, size.height)
        let rayFade = min(1.0, rt / 0.32) * max(0.36, 1.0 - rt * 0.03)
        let rayCount = firstLight ? 18 : 14
        let baseAngle = rt * 0.16
        for i in 0..<rayCount {
            let a0 = baseAngle + Double(i) * (2.0 * .pi / Double(rayCount))
            let a1 = a0 + (.pi / Double(rayCount)) * 0.56
            var wedge = Path()
            wedge.move(to: focal)
            wedge.addLine(to: CGPoint(x: focal.x + CGFloat(cos(a0)) * maxDim, y: focal.y + CGFloat(sin(a0)) * maxDim))
            wedge.addLine(to: CGPoint(x: focal.x + CGFloat(cos(a1)) * maxDim, y: focal.y + CGFloat(sin(a1)) * maxDim))
            wedge.closeSubpath()
            let opacity = (firstLight ? 0.095 : 0.068) * rayFade
            ctx.fill(wedge, with: .color(Color(red: 1.0, green: 0.90, blue: 0.54).opacity(opacity)))
        }

        // Twin expanding impact shockwaves right at card reveal
        for (idx, delay) in [0.0, 0.14].enumerated() {
            let st = rt - delay
            guard st > 0, st < 1.15 else { continue }
            let p = st / 1.15
            let ease = 1.0 - pow(1.0 - p, 3.0)
            let radius = CGFloat(60.0 + ease * (idx == 0 ? 480.0 : 340.0))
            let rect = CGRect(x: focal.x - radius, y: focal.y - radius, width: radius * 2, height: radius * 2)
            let alpha = (1.0 - p) * (idx == 0 ? 0.72 : 0.48)
            ctx.stroke(
                Path(ellipseIn: rect),
                with: .color(Color(red: 1.0, green: 0.92, blue: 0.60).opacity(alpha)),
                lineWidth: CGFloat((1.0 - p) * 6.5 + 1.2)
            )
        }

        // Brief radial white-gold flash at reveal
        if rt < 0.42 {
            let flashP = 1.0 - rt / 0.42
            let flashR = CGFloat(240 + rt * 420)
            let flashRect = CGRect(x: focal.x - flashR, y: focal.y - flashR, width: flashR * 2, height: flashR * 2)
            ctx.fill(
                Path(ellipseIn: flashRect),
                with: .color(Color(red: 1.0, green: 0.96, blue: 0.80).opacity(flashP * flashP * 0.34))
            )
        }
    }

    private func drawFireworks(in ctx: inout GraphicsContext, size: CGSize) {
        let rt = elapsed - flipMoment
        guard rt > 0 else { return }

        for burst in Self.bursts {
            let bt = rt - burst.delay
            guard bt > 0, bt < 2.3 else { continue }
            let progress = bt / 2.3
            let ease = 1.0 - pow(1.0 - min(1.0, bt / 0.92), 3.0)
            let fade = max(0.0, 1.0 - max(0.0, (progress - 0.30) / 0.70))
            let origin = CGPoint(x: size.width * burst.cxRatio, y: size.height * burst.cyRatio)

            for i in 0..<burst.count {
                let h1 = hash(burst.seed * 131 + i * 17)
                let h2 = hash(burst.seed * 97 + i * 31)
                let angle = (Double(i) / Double(burst.count)) * 2.0 * .pi + (h1 - 0.5) * 0.28
                let dist = burst.maxRadius * (0.52 + h2 * 0.58) * ease
                let gravity = 84.0 * bt * bt
                let px = origin.x + CGFloat(cos(angle) * dist)
                let py = origin.y + CGFloat(sin(angle) * dist + gravity)
                let color = Self.palette[(burst.seed + i) % Self.palette.count]
                let sparkSize = CGFloat((4.5 + h1 * 5.0) * (0.55 + 0.45 * fade))

                let prevDist = max(0, dist - 22.0 * (1.0 - progress))
                let tx = origin.x + CGFloat(cos(angle) * prevDist)
                let ty = origin.y + CGFloat(sin(angle) * prevDist + gravity * 0.92)
                var trail = Path()
                trail.move(to: CGPoint(x: tx, y: ty))
                trail.addLine(to: CGPoint(x: px, y: py))
                ctx.stroke(trail, with: .color(color.opacity(fade * 0.55)), style: StrokeStyle(lineWidth: sparkSize * 0.40, lineCap: .round))

                if i % 3 == 0 {
                    ctx.fill(starPath(center: CGPoint(x: px, y: py), radius: sparkSize * 1.2), with: .color(color.opacity(fade)))
                } else {
                    let dotRect = CGRect(x: px - sparkSize * 0.5, y: py - sparkSize * 0.5, width: sparkSize, height: sparkSize)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(color.opacity(fade)))
                }
            }
        }
    }

    private func drawRisingStardust(in ctx: inout GraphicsContext, size: CGSize, focal: CGPoint) {
        let rt = elapsed - flipMoment
        guard rt > 0 else { return }
        let appear = min(1.0, rt / 0.45)

        for i in 0..<32 {
            let h1 = hash(i * 59 + 11)
            let h2 = hash(i * 83 + 23)
            let h3 = hash(i * 107 + 37)
            let spanH = Double(size.height) * 0.85
            let rawRise = (rt * (46.0 + h2 * 52.0) + h1 * spanH).truncatingRemainder(dividingBy: spanH)
            let y = CGFloat(Double(size.height) * 0.92 - rawRise)
            let spread = (h1 - 0.5) * 440.0
            let drift = sin(rt * (1.8 + h3 * 2.0) + h2 * 6.28) * 24.0
            let x = focal.x + CGFloat(spread + drift)
            let twinkle = 0.35 + 0.65 * abs(sin(rt * (2.6 + h3 * 3.4) + h1 * 6.28))
            let edgeFade = min(1.0, rawRise / 90.0) * min(1.0, (spanH - rawRise) / 110.0)
            let r = CGFloat(3.0 + h2 * 5.0)
            let color = i % 4 == 0 ? Color.white : Color(red: 1.0, green: 0.90, blue: 0.52)
            ctx.fill(starPath(center: CGPoint(x: x, y: y), radius: r), with: .color(color.opacity(appear * twinkle * edgeFade * 0.85)))
        }
    }

    private func drawConfetti(in ctx: inout GraphicsContext, size: CGSize) {
        let rt = elapsed - flipMoment
        guard rt > 0 else { return }
        let rainFade = min(1.0, rt / 0.35)
        let count = firstLight ? 72 : 54

        for i in 0..<count {
            let h1 = hash(i * 43 + 7)
            let h2 = hash(i * 67 + 19)
            let h3 = hash(i * 89 + 29)
            let startDelay = h1 * 1.1
            let t = rt - startDelay
            guard t > 0 else { continue }
            let fallSpeed = 115.0 + h2 * 130.0
            let totalH = Double(size.height) + 120.0
            let rawY = (t * fallSpeed).truncatingRemainder(dividingBy: totalH)
            let y = CGFloat(rawY - 60.0)
            let sway = sin(t * (2.1 + h3 * 2.4) + h1 * 6.28) * (24.0 + h2 * 26.0)
            let x = CGFloat(h1 * Double(size.width) + sway)
            let rot = Angle.radians(t * (2.4 + h2 * 4.2) + h3 * 6.28)
            let flip = CGFloat(0.35 + 0.65 * abs(cos(t * (3.2 + h3 * 2.6))))
            let w: CGFloat = CGFloat(7.5 + h3 * 6.0)
            let h: CGFloat = CGFloat(4.2 + h2 * 3.5) * flip
            let color = (i % 8 == 0) ? accent : Self.palette[i % Self.palette.count]
            let yFade = 1.0 - (Double(y) / Double(size.height)) * 0.25
            let alpha = rainFade * 0.88 * max(0.0, min(1.0, yFade))

            ctx.drawLayer { layer in
                layer.translateBy(x: x, y: y)
                layer.rotate(by: rot)
                let rect = CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h)
                layer.fill(Path(roundedRect: rect, cornerRadius: 1.6), with: .color(color.opacity(alpha)))
            }
        }
    }

    private func hash(_ n: Int) -> Double {
        let x = sin(Double(n) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }

    private func starPath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        let inner = radius * 0.36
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
