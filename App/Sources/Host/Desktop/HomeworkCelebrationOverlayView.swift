import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Fullscreen Homework All-Clear Celebration Stage (Fireworks + Confetti + Dabing Cheer + Praise Card)

@MainActor
struct HomeworkCelebrationOverlayView: View {
    let state: HomeworkAllClearCelebrationState
    @ObservedObject var dabing: DabingCompanionService
    @ObservedObject var dabingVoice: DabingVoiceController
    let accent: Color
    let onReplayVoice: () -> Void
    let onOpenArchive: () -> Void
    let onOpenLittleForest: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var startDate = Date()
    @State private var isHoveringCard = false
    @State private var idleElapsedSeconds = 0
    @State private var autoDismissTask: Task<Void, Never>?

    private var record: HomeworkPraiseRecord { state.record }
    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Soft warm-dusk translucent scrim (keeps desktop depth visible)
                Color.black.opacity(appeared ? 0.34 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }

                // Golden ambient radial glow behind center-stage Dabing & card
                RadialGradient(
                    colors: [
                        Color(red: 1.00, green: 0.88, blue: 0.56).opacity(appeared ? 0.36 : 0.0),
                        accent.opacity(appeared ? 0.14 : 0.0),
                        Color.clear,
                    ],
                    center: .center,
                    startRadius: 30,
                    endRadius: min(proxy.size.width, proxy.size.height) * 0.55
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                // Multi-layer fullscreen fireworks & falling confetti ribbons
                if !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                        let t = max(0, timeline.date.timeIntervalSince(startDate))
                        FullscreenCelebrationCanvas(elapsed: t, accent: accent)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // Center-stage Dabing cheer + Luminous Liquid Glass Reward & Praise Card
                VStack(spacing: -18) {
                    celebrationDabingStage
                        .zIndex(2)

                    celebrationCard
                        .zIndex(1)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: 660)
                .scaleEffect(appeared ? 1.0 : (reduceMotion ? 1.0 : 0.88))
                .opacity(appeared ? 1.0 : 0.0)
                .onHover { hovering in
                    isHoveringCard = hovering
                    if hovering {
                        idleElapsedSeconds = 0
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onAppear {
            startDate = Date()
            withAnimation(XiaoyaMotion.resolve(.spring(response: 0.46, dampingFraction: 0.76), reduceMotion: reduceMotion)) {
                appeared = true
            }
            startAutoDismissLoop()
        }
        .onDisappear {
            autoDismissTask?.cancel()
            autoDismissTask = nil
        }
    }

    // MARK: - Center-Stage Cheering Dabing

    private var celebrationDabingStage: some View {
        let displaySettings: DabingPetSettings = {
            var s = dabing.profile.settings
            s.scalePreset = .standard
            return s
        }()

        return ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.92, blue: 0.64).opacity(0.65),
                            Color(red: 1.0, green: 0.92, blue: 0.64).opacity(0.0),
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 96
                    )
                )
                .frame(width: 192, height: 192)
                .allowsHitTesting(false)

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
                .frame(width: 200, height: 164)
                .scaleEffect(1.24)
            }
        }
        .frame(height: 184)
        .allowsHitTesting(false)
    }

    // MARK: - Luminous Liquid Glass Celebration Card

    private var celebrationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            celebrationHeader
            celebrationHeadline
            rewardStrip
            praiseWarmPaperCard
            if !record.tasks.isEmpty {
                completedTasksStrip
            }
            celebrationActionBar
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(XiaoyaPalette.luminousStageGradient)
        )
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(XiaoyaPalette.specularRim, lineWidth: 1.1)
                .allowsHitTesting(false)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 32, y: 14)
    }

    private var celebrationHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: record.isEarlyFinish ? "bolt.circle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 14, weight: .bold))
                Text(
                    record.isEarlyFinish
                        ? "提前通关达人 · \(record.deadlineTime) 前完成"
                        : (state.isReplay ? "作业全部通关" : "今日作业全部通关")
                )
                    .font(XiaoyaType.rounded(13.5, weight: .bold))
            }
            .foregroundStyle(contrast.onPaper)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(accent.opacity(0.14), in: Capsule())

            if state.isReplay {
                Text("庆典回放 · \(record.day)")
                    .font(XiaoyaType.rounded(13, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())
            }

            if record.isPreview {
                Text("预览体验")
                    .font(XiaoyaType.rounded(13, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
            }

            Spacer(minLength: 8)

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .frame(width: 32, height: 32)
                    .background(XiaoyaPalette.subtleSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .help("关闭庆典（Esc）")
            .keyboardShortcut(.escape, modifiers: [])
        }
    }

    private var celebrationHeadline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(
                state.isReplay
                    ? "太棒啦！这天 \(record.tasks.count) 项作业全部清零"
                    : "太棒啦！今日 \(record.tasks.count) 项作业全部清零"
            )
                .font(XiaoyaType.rounded(24, weight: .heavy))
                .foregroundStyle(XiaoyaPalette.ink)

            Text(subtitleLine)
                .font(XiaoyaType.rounded(14.5, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
    }

    private var praiseWarmPaperCard: some View {
        let isSpeaking = dabingVoice.state == .speaking
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(Color(red: 0.78, green: 0.48, blue: 0.08))
                Text("大饼的通关夸夸")
                    .font(XiaoyaType.rounded(14.5, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                Spacer()

                Button {
                    idleElapsedSeconds = 0
                    onReplayVoice()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isSpeaking ? "waveform" : "speaker.wave.2.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(isSpeaking ? "正在播报" : "再听一遍")
                            .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    }
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }

            Text(record.praiseText)
                .font(XiaoyaType.rounded(16.5, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(red: 0.86, green: 0.68, blue: 0.34).opacity(0.35), lineWidth: 1.0)
        )
    }

    private var celebrationActionBar: some View {
        HStack(spacing: 10) {
            if !state.isReplay {
                Button {
                    onOpenArchive()
                } label: {
                    Label("通关日记", systemImage: "book.closed")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
            }

            Button {
                onOpenLittleForest()
            } label: {
                Label("去小森林", systemImage: "tree")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

            Spacer(minLength: 8)

            Button {
                onDismiss()
            } label: {
                Label(state.isReplay ? "关闭回放" : "开心收下", systemImage: "checkmark")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
    }

    private var subtitleLine: String {
        var parts: [String] = []
        if record.effectiveMinutes > 0 {
            parts.append("合计学习约 \(record.effectiveMinutes) 分钟")
        }
        if record.streakDays >= 2 {
            parts.append("已连续坚持 \(record.streakDays) 天")
        }
        parts.append("已存入大饼通关日记")
        return parts.joined(separator: " · ")
    }

    private var rewardStrip: some View {
        let hasStarBonus = record.bonusStars > 0
        let hasDabingBonus = record.dabingBonusXp > 0
        let hasTreeBonus = record.treeBonusEnergy > 0

        return HStack(spacing: 0) {
            if hasStarBonus {
                let starDetail: String = {
                    if record.allDoneStars > 0 && record.earlyStars > 0 {
                        return "全清 +\(record.allDoneStars) · 提前 +\(record.earlyStars)"
                    }
                    return "平台通关奖励"
                }()
                rewardMetricCell(
                    symbol: "star.fill",
                    symbolColor: Color(red: 0.88, green: 0.58, blue: 0.10),
                    value: "+\(record.bonusStars) 颗星星",
                    caption: starDetail
                )
            }

            if hasDabingBonus {
                if hasStarBonus {
                    XiaoyaHairlineDivider(vertical: true, inset: 4).frame(height: 36)
                }
                let lvText = state.dabingLeveledUpTo.map { "升至 Lv.\($0) · 状态回满" } ?? "心情精力回满 · 送零食"
                rewardMetricCell(
                    symbol: "heart.fill",
                    symbolColor: Color(red: 0.85, green: 0.36, blue: 0.48),
                    value: "大饼亲密 +\(record.dabingBonusXp)",
                    caption: lvText
                )
            }

            if hasTreeBonus {
                if hasStarBonus || hasDabingBonus {
                    XiaoyaHairlineDivider(vertical: true, inset: 4).frame(height: 36)
                }
                rewardMetricCell(
                    symbol: "leaf.fill",
                    symbolColor: accent,
                    value: "小树能量 +\(record.treeBonusEnergy)",
                    caption: record.isPreview ? "预览示例加成" : "今日首次全清加餐"
                )
            }

            if !hasStarBonus && !hasDabingBonus && !hasTreeBonus {
                rewardMetricCell(
                    symbol: "sparkles",
                    symbolColor: accent,
                    value: "今日再一次通关",
                    caption: "已更新今日通关日记"
                )
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.9)
        )
    }

    private func rewardMetricCell(symbol: String, symbolColor: Color, value: String, caption: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(symbolColor)
                .frame(width: 30, height: 30)
                .background(symbolColor.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 1.5) {
                Text(value)
                    .font(XiaoyaType.rounded(15.5, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .lineLimit(1)
                Text(caption)
                    .font(XiaoyaType.rounded(13, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    private var completedTasksStrip: some View {
        let visible = Array(record.tasks.prefix(4))
        let overflow = max(0, record.tasks.count - visible.count)

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(visible) { task in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(HomeworkSubjectStyle.color(for: task.subject))
                            .frame(width: 6, height: 6)
                        Text(task.displayLabel)
                            .font(XiaoyaType.rounded(13.5, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())
                }
                if overflow > 0 {
                    Text("+\(overflow) 项")
                        .font(XiaoyaType.rounded(13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                }
            }
        }
    }

    // MARK: - Idle Auto-Dismiss Loop (16s when not hovering or speaking)

    private func startAutoDismissLoop() {
        autoDismissTask?.cancel()
        idleElapsedSeconds = 0
        autoDismissTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if isHoveringCard || dabingVoice.state == .speaking {
                    idleElapsedSeconds = 0
                } else {
                    idleElapsedSeconds += 1
                    if idleElapsedSeconds >= 16 {
                        onDismiss()
                        return
                    }
                }
            }
        }
    }
}

// MARK: - 60fps Fullscreen Fireworks & Confetti Canvas (Zero Emoji, GPU-Friendly)

private struct FullscreenCelebrationCanvas: View {
    let elapsed: TimeInterval
    let accent: Color

    private struct FireworkShell {
        let startTime: Double
        let duration: Double
        let centerFrac: CGPoint
        let radius: CGFloat
        let primaryColor: Color
        let secondaryColor: Color
        let rayCount: Int
    }

    private struct ConfettiPiece {
        let xFrac: Double
        let delay: Double
        let fallSpeed: Double
        let swayAmp: Double
        let swayFreq: Double
        let width: CGFloat
        let height: CGFloat
        let spinSpeed: Double
        let isStar: Bool
        let colorIndex: Int
    }

    private var paletteColors: [Color] {
        [
            Color(red: 0.96, green: 0.72, blue: 0.16),
            Color(red: 0.90, green: 0.44, blue: 0.24),
            accent,
            Color(red: 0.22, green: 0.62, blue: 0.86),
            Color(red: 0.66, green: 0.48, blue: 0.84),
            Color(red: 0.22, green: 0.72, blue: 0.50),
        ]
    }

    private var shells: [FireworkShell] {
        [
            FireworkShell(startTime: 0.04, duration: 1.8, centerFrac: CGPoint(x: 0.22, y: 0.24), radius: 165, primaryColor: Color(red: 0.98, green: 0.76, blue: 0.18), secondaryColor: Color(red: 0.92, green: 0.44, blue: 0.26), rayCount: 24),
            FireworkShell(startTime: 0.28, duration: 1.9, centerFrac: CGPoint(x: 0.78, y: 0.22), radius: 175, primaryColor: accent, secondaryColor: Color(red: 0.98, green: 0.82, blue: 0.30), rayCount: 26),
            FireworkShell(startTime: 0.58, duration: 2.0, centerFrac: CGPoint(x: 0.50, y: 0.16), radius: 195, primaryColor: Color(red: 0.96, green: 0.52, blue: 0.32), secondaryColor: Color(red: 0.28, green: 0.68, blue: 0.90), rayCount: 28),
            FireworkShell(startTime: 1.05, duration: 2.0, centerFrac: CGPoint(x: 0.16, y: 0.50), radius: 140, primaryColor: Color(red: 0.68, green: 0.52, blue: 0.88), secondaryColor: Color(red: 0.98, green: 0.78, blue: 0.24), rayCount: 20),
            FireworkShell(startTime: 1.35, duration: 2.0, centerFrac: CGPoint(x: 0.84, y: 0.48), radius: 145, primaryColor: Color(red: 0.24, green: 0.74, blue: 0.54), secondaryColor: Color(red: 0.98, green: 0.76, blue: 0.20), rayCount: 20),
            FireworkShell(startTime: 2.20, duration: 2.1, centerFrac: CGPoint(x: 0.30, y: 0.20), radius: 160, primaryColor: Color(red: 0.98, green: 0.76, blue: 0.20), secondaryColor: accent, rayCount: 24),
            FireworkShell(startTime: 2.65, duration: 2.1, centerFrac: CGPoint(x: 0.70, y: 0.24), radius: 160, primaryColor: Color(red: 0.90, green: 0.46, blue: 0.36), secondaryColor: Color(red: 0.98, green: 0.84, blue: 0.36), rayCount: 24),
        ]
    }

    private static let confettiPieces: [ConfettiPiece] = (0..<76).map { idx in
        let h1 = Double((idx &* 73 &+ 19) % 100) / 100.0
        let h2 = Double((idx &* 41 &+ 7) % 100) / 100.0
        let h3 = Double((idx &* 59 &+ 31) % 100) / 100.0
        return ConfettiPiece(
            xFrac: 0.04 + h1 * 0.92,
            delay: Double(idx % 18) * 0.14 + h2 * 0.18,
            fallSpeed: 110 + h3 * 135,
            swayAmp: 16 + h2 * 28,
            swayFreq: 2.0 + h1 * 2.4,
            width: CGFloat(7 + (idx % 4) * 2),
            height: CGFloat(12 + (idx % 3) * 4),
            spinSpeed: 2.6 + h3 * 3.8,
            isStar: idx % 5 == 0,
            colorIndex: idx
        )
    }

    var body: some View {
        let colors = paletteColors
        Canvas { ctx, size in
            // 1. Multi-burst Fireworks with luminous spark trails
            for shell in shells {
                let local = elapsed - shell.startTime
                guard local >= 0 && local <= shell.duration else { continue }
                let p = local / shell.duration
                let ease = 1.0 - pow(1.0 - p, 2.4)
                let fade = p < 0.70 ? 1.0 : max(0.0, (1.0 - p) / 0.30)
                let center = CGPoint(x: size.width * shell.centerFrac.x, y: size.height * shell.centerFrac.y)

                // Soft bloom ring
                if p < 0.45 {
                    let ringP = p / 0.45
                    let ringR = shell.radius * CGFloat(0.2 + 0.7 * ringP)
                    let ringPath = Path(ellipseIn: CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2))
                    ctx.stroke(ringPath, with: .color(shell.primaryColor.opacity(0.32 * (1.0 - ringP))), lineWidth: 2.2)
                }

                for i in 0..<shell.rayCount {
                    let frac = Double(i) / Double(shell.rayCount)
                    let angle = frac * 2.0 * .pi + (i.isMultiple(of: 2) ? 0.08 : -0.06)
                    let radialScale = 0.72 + Double((i * 29) % 10) * 0.032
                    let dist = shell.radius * CGFloat(ease * radialScale)
                    let gravity = CGFloat(42.0 * p * p)
                    let tip = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * dist,
                        y: center.y + CGFloat(sin(angle)) * dist + gravity
                    )
                    let tailDist = max(0, dist - CGFloat(24.0 * (1.0 - p * 0.5)))
                    let tail = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * tailDist,
                        y: center.y + CGFloat(sin(angle)) * tailDist + gravity * 0.72
                    )
                    let rayColor = i.isMultiple(of: 2) ? shell.primaryColor : shell.secondaryColor
                    var ray = Path()
                    ray.move(to: tail)
                    ray.addLine(to: tip)
                    ctx.stroke(
                        ray,
                        with: .color(rayColor.opacity(0.88 * fade)),
                        style: StrokeStyle(lineWidth: i.isMultiple(of: 3) ? 2.8 : 2.0, lineCap: .round)
                    )

                    let sparkleR: CGFloat = i.isMultiple(of: 3) ? 3.2 : 2.2
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tip.x - sparkleR, y: tip.y - sparkleR, width: sparkleR * 2, height: sparkleR * 2)),
                        with: .color(Color.white.opacity(0.92 * fade))
                    )
                }
            }

            // 2. Drifting Confetti Ribbons & Star Sparkles
            let totalConfettiWindow = 7.5
            if elapsed < totalConfettiWindow {
                let globalFade = elapsed < 5.6 ? 1.0 : max(0.0, (totalConfettiWindow - elapsed) / 1.9)
                for piece in Self.confettiPieces {
                    let t = elapsed - piece.delay
                    guard t > 0 else { continue }
                    let y = -30.0 + t * piece.fallSpeed
                    guard y < Double(size.height) + 40 else { continue }
                    let x = Double(size.width) * piece.xFrac + sin(t * piece.swayFreq) * piece.swayAmp
                    let color = colors[piece.colorIndex % colors.count].opacity(0.86 * globalFade)

                    var pCtx = ctx
                    pCtx.translateBy(x: x, y: y)
                    pCtx.rotate(by: .radians(t * piece.spinSpeed))
                    let flip = CGFloat(0.35 + 0.65 * abs(cos(t * piece.spinSpeed * 0.8)))
                    pCtx.scaleBy(x: 1.0, y: flip)

                    if piece.isStar {
                        let s = piece.width * 0.85
                        var diamond = Path()
                        diamond.move(to: CGPoint(x: 0, y: -s))
                        diamond.addLine(to: CGPoint(x: s * 0.42, y: -s * 0.42))
                        diamond.addLine(to: CGPoint(x: s, y: 0))
                        diamond.addLine(to: CGPoint(x: s * 0.42, y: s * 0.42))
                        diamond.addLine(to: CGPoint(x: 0, y: s))
                        diamond.addLine(to: CGPoint(x: -s * 0.42, y: s * 0.42))
                        diamond.addLine(to: CGPoint(x: -s, y: 0))
                        diamond.addLine(to: CGPoint(x: -s * 0.42, y: -s * 0.42))
                        diamond.closeSubpath()
                        pCtx.fill(diamond, with: .color(color))
                    } else {
                        let rect = CGRect(x: -piece.width * 0.5, y: -piece.height * 0.5, width: piece.width, height: piece.height)
                        pCtx.fill(Path(roundedRect: rect, cornerRadius: 2.2), with: .color(color))
                    }
                }
            }
        }
    }
}
