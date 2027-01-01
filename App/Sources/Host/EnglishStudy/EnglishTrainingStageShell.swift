import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

// MARK: - Unified Training Stage Shell (Top Bar + Paper Card + Combo + Summary + Keyboard Monitor)

struct EnglishTrainingStageShell: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var keyDownMonitor: Any?
    @State private var keyUpMonitor: Any?
    @State private var revealedStars: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            topControlBar

            switch training.phase {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在准备本轮单词…")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 72)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 26)

            case let .creationFailed(message):
                VStack(spacing: 14) {
                    Text("本轮尚未开始")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    Text(message)
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                    Button("重试本轮") { training.retryCreation() }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 26)

            case let .empty(message):
                VStack(spacing: 14) {
                    Image(systemName: training.activeKind.symbol)
                        .font(XiaoyaType.rounded(26, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text(message)
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button("去词库选书") {
                            study.screen = .cards
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button("重新加载") {
                            Task { await training.restartRound() }
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 26)

            case .active:
                activeStageCard
                keyboardHintStrip

            case let .completed(summary):
                summaryCard(summary)
                keyboardHintStrip
            }
        }
        .onAppear { installKeyMonitors() }
        .onDisappear { removeKeyMonitors() }
    }

    // MARK: - Top Control Bar

    private var topControlBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(training.customSessionTitle ?? training.activeKind.title)
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(training.activeKind.dimensionLabel)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.12), in: Capsule())
                }
                Text(training.activeKind.subtitle)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            Spacer(minLength: 10)

            HStack(spacing: 8) {
                if training.isFixedActivitySession {
                    let fixedCount = training.queue.isEmpty ? training.availableTargetCount : training.queue.count
                    if fixedCount > 0 {
                        Text("本轮 \(fixedCount) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    }
                } else {
                    sourceMenuPicker
                    if !training.isChallengeMode {
                        roundSizePicker
                    }
                }

                Button {
                    training.soundEffectsEnabled.toggle()
                } label: {
                    Image(systemName: training.soundEffectsEnabled ? "speaker.wave.2" : "speaker.slash")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .help(training.soundEffectsEnabled ? "关闭答题音效" : "开启答题音效")

                Button {
                    Task { await training.restartRound() }
                } label: {
                    Label(
                        training.isFixedActivitySession ? "重做本轮" : "换一组",
                        systemImage: training.isFixedActivitySession ? "arrow.counterclockwise" : "shuffle"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
    }

    private var sourceMenuPicker: some View {
        EnglishSourcePickerButton(
            study: study,
            training: training,
            accent: accent,
            reloadOnSelect: true
        )
    }

    private var roundSizePicker: some View {
        HStack(spacing: 2) {
            ForEach([10, 20, 0], id: \.self) { count in
                let active = training.roundSize == count
                Button {
                    Task { await training.changeRoundSize(count) }
                } label: {
                    let allLabel = training.availableTargetCount > 200 ? "最多 200 词"
                        : (training.availableTargetCount > 0 ? "全部(\(training.availableTargetCount))" : "全部")
                    Text(count == 0 ? allLabel : "\(count)词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: active ? .semibold : .medium))
                        .monospacedDigit()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                        .background(active ? XiaoyaPalette.cardSurface : .clear, in: Capsule())
                }
                .buttonStyle(EnglishTrainingHoverStyle())
            }
        }
        .padding(3)
        .background(XiaoyaPalette.subtleSurface, in: Capsule())
    }

    // MARK: - Active Stage Card

    private var activeStageCard: some View {
        VStack(spacing: 18) {
            HStack(alignment: .center, spacing: 10) {
                Text("第 \(training.currentIndex + 1) / \(max(1, training.queue.count)) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                if training.excludedThreeSkillsCount > 0 {
                    Text("已排除 \(training.excludedThreeSkillsCount) 个三会词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                }

                if let combo = training.comboBannerText {
                    HStack(spacing: 4) {
                        Image(systemName: training.currentStreak >= 5 ? "sparkles" : "flame.fill")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        Text(combo)
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.14), in: Capsule())
                    .transition(.scale.combined(with: .opacity))
                    .id("combo-\(training.comboPulseId)")
                }

                if training.currentCardIsBoss {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        Text("Boss 词")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                    }
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(XiaoyaPalette.statusAmber.opacity(0.14), in: Capsule())
                }

                if training.comboBonusTriggered {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        Text("5 连击暴击星 +1")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                    }
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(XiaoyaPalette.statusAmber.opacity(0.14), in: Capsule())
                } else if training.isChallengeMode {
                    Text("连击 \(min(training.currentStreak, 5))/5")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "timer")
                        .font(XiaoyaType.rounded(17, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    Text(formatEnglishTrainingDuration(training.elapsedSeconds))
                        .font(XiaoyaType.mono(20, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .background(accent.opacity(0.11), in: Capsule())

                let doneToday = training.todayCount(for: training.activeKind)
                HStack(spacing: 4) {
                    Image(systemName: doneToday >= training.activeKind.dailyGoal ? "checkmark.circle.fill" : "flag")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(doneToday >= training.activeKind.dailyGoal ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.tertiaryInk)
                    Text("今日 \(doneToday)/\(training.activeKind.dailyGoal) 轮")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            }
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: training.currentStreak)

            XiaoyaProgressTrack(value: training.progressFraction, total: 1, accent: accent)

            Group {
                switch training.activeKind {
                case .selfCheck:
                    EnglishSelfCheckStageView(study: study, training: training, accent: accent)
                case .speedListen:
                    EnglishSpeedListenStageView(study: study, training: training, accent: accent)
                case .enToZh, .zhToEn, .listenToZh, .listenToEn:
                    EnglishChoiceTrainingView(study: study, training: training, accent: accent)
                case .spellFull:
                    EnglishFullSpellingView(study: study, training: training, accent: accent)
                case .spellChunks:
                    EnglishChunkSpellingView(study: study, training: training, accent: accent)
                case .spellCloze:
                    EnglishClozeSpellingView(study: study, training: training, accent: accent)
                case .speakCloze:
                    EnglishSpeakingClozeView(study: study, training: training, accent: accent)
                }
            }
            .modifier(EnglishTrainingShakeModifier(trigger: reduceMotion ? 0 : training.wrongShakeId))
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    // MARK: - Celebration Summary Card

    private func timingComparisonStrip(_ cmp: EnglishTrainingTimingComparison, recent: [Int]) -> some View {
        let trendText = recent.map(formatEnglishTrainingDuration).joined(separator: " → ")
        let deltaView: (text: String, color: Color) = {
            guard let delta = cmp.deltaFromPreviousSec else {
                return ("已记录第 1 轮，下轮完成可对比提速", XiaoyaPalette.secondaryInk)
            }
            if delta < 0 {
                return ("比上轮快 \(abs(delta)) 秒", XiaoyaAccentContrast(accent).onPaper)
            } else if delta > 0 {
                return ("比上轮慢 \(delta) 秒", XiaoyaPalette.statusAmber)
            } else {
                return ("与上轮用时持平", XiaoyaPalette.secondaryInk)
            }
        }()

        return HStack(spacing: 10) {
            Image(systemName: cmp.isNewBest ? "bolt.fill" : "timer")
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                .foregroundStyle(cmp.isNewBest ? XiaoyaPalette.statusAmber : XiaoyaAccentContrast(accent).onPaper)

            Text(deltaView.text)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(deltaView.color)

            if cmp.isNewBest {
                Text("新纪录")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(XiaoyaPalette.statusAmber.opacity(0.14), in: Capsule())
            }

            Text("· 最佳 \(formatEnglishTrainingDuration(cmp.bestSec))")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .monospacedDigit()
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            if recent.count >= 2 {
                Text("· 近期 \(trendText)")
                    .font(XiaoyaType.mono(XiaoyaType.floor, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(accent.opacity(0.06), in: Capsule())
    }

    private func summaryCard(_ summary: EnglishTrainingRoundSummary) -> some View {
        VStack(spacing: 20) {
            HStack(spacing: 10) {
                ForEach(1...3, id: \.self) { starIndex in
                    let lit = starIndex <= revealedStars
                    Image(systemName: lit ? "star.fill" : "star")
                        .font(XiaoyaType.rounded(34, weight: .bold))
                        .foregroundStyle(lit ? XiaoyaPalette.statusAmber : XiaoyaPalette.strongHairline)
                        .scaleEffect(lit ? 1.0 : 0.82)
                        .animation(
                            reduceMotion ? .none : .spring(response: 0.36, dampingFraction: 0.56),
                            value: lit
                        )
                }
            }
            .onAppear {
                revealedStars = 0
                if reduceMotion {
                    revealedStars = summary.stars
                } else {
                    for s in 1...summary.stars {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(120 * s))
                            revealedStars = s
                        }
                    }
                }
            }

            VStack(spacing: 6) {
                Text(summary.encouragement)
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .multilineTextAlignment(.center)
                Text("本轮 \(summary.total) 词 · 正确 \(summary.correct) 词（\(summary.accuracyPercent)%）· 最高连对 \(summary.maxStreak) · 用时 \(formatEnglishTrainingDuration(summary.durationSec))")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if let cmp = training.lastRoundComparison {
                    timingComparisonStrip(cmp, recent: training.lastRoundRecentDurations)
                }
                if training.isChallengeMode && !training.bossWordIds.isEmpty {
                    Text("本轮击败 Boss 错词 \(training.defeatedBossCount) / \(training.bossWordIds.count) 个")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                }
            }

            if let reward = training.lastReward, reward.hasVisibleReward {
                EnglishRewardStripView(reward: reward, accent: accent)
            } else if summary.total < 5 {
                Text("再多练几题：每轮满 5 题就能领真星星与「虹音鹦鹉」卡片进度")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }

            if !summary.wrongCards.isEmpty {
                XiaoyaHairlineDivider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("本轮需要加强（\(summary.wrongCards.count) 词，已记入错词本）")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    VStack(spacing: 0) {
                        ForEach(Array(summary.wrongCards.enumerated()), id: \.element.id) { idx, card in
                            HStack(spacing: 12) {
                                EnglishWordWithSyllablesView(
                                    word: card.word,
                                    chunks: card.chunks,
                                    accent: accent,
                                    wordFontSize: XiaoyaType.body,
                                    syllableSize: .mini
                                )
                                if !card.phoneticUs.isEmpty {
                                    Text(card.phoneticUs)
                                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                                Text("\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary)")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    study.speakWord(card.word)
                                } label: {
                                    Image(systemName: "speaker.wave.2")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                            .padding(.vertical, 8)
                            if idx < summary.wrongCards.count - 1 {
                                XiaoyaHairlineDivider()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            let inTodayStudy = study.activeStudyActivity != nil
            let nextActivity = study.nextTodayStudyActivityAfterCurrent
            HStack(spacing: 12) {
                if inTodayStudy {
                    Button("再来一轮") {
                        Task { await training.restartRound() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                    if !summary.wrongCards.isEmpty {
                        Button {
                            Task { await training.practiceWrongCards(summary.wrongCards) }
                        } label: {
                            Label("只练这 \(summary.wrongCards.count) 个词", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                    }

                    if let nextActivity {
                        Button {
                            Task { await study.startStudyActivity(nextActivity) }
                        } label: {
                            let labelText: String = {
                                if study.isLaunchingStudyActivity { return "正在进入…" }
                                if nextActivity.stepKey == study.activeStudyActivity?.stepKey {
                                    return "继续：\(nextActivity.title)（剩\(nextActivity.remainingCount)词） (Enter)"
                                }
                                return "下一项：\(nextActivity.title) (Enter)"
                            }()
                            Label(labelText, systemImage: "arrow.right")
                                .lineLimit(1)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(study.isLaunchingStudyActivity)
                    } else {
                        Button {
                            study.screen = .today
                        } label: {
                            Label("返回今日学习 (Enter)", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }
                } else if !summary.wrongCards.isEmpty {
                    Button("再来新一轮") {
                        Task { await training.restartRound() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                    Button {
                        Task { await training.practiceWrongCards(summary.wrongCards) }
                    } label: {
                        Label("只练这 \(summary.wrongCards.count) 个词", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                } else {
                    Button {
                        Task { await training.restartRound() }
                    } label: {
                        Label("再来一轮 (Enter)", systemImage: "sparkles")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    // MARK: - Keyboard Hint Strip

    private var keyboardHintStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
            Text(training.activeKind.keyboardHint)
                .font(XiaoyaType.rounded(XiaoyaType.floor))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Local Keyboard Monitor

    private func installKeyMonitors() {
        if keyDownMonitor == nil {
            keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak study, weak training] event in
                guard let study, let training else { return event }
                guard case .training = study.screen else { return event }
                let handled = MainActor.assumeIsolated {
                    training.handleKeyDown(event)
                }
                return handled ? nil : event
            }
        }
        if keyUpMonitor == nil {
            keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak study, weak training] event in
                guard let study, let training else { return event }
                guard case .training = study.screen else { return event }
                let handled = MainActor.assumeIsolated {
                    training.handleKeyUp(event)
                }
                return handled ? nil : event
            }
        }
    }

    private func removeKeyMonitors() {
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
            keyDownMonitor = nil
        }
        if let monitor = keyUpMonitor {
            NSEvent.removeMonitor(monitor)
            keyUpMonitor = nil
        }
    }
}

// MARK: - Shared Subtle Hover & Shake Modifiers

struct EnglishTrainingHoverStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : (hovered ? 1.01 : 1.0))
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.13), value: hovered)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .xiaoyaPointerHover { hovered = $0 }
    }
}

private struct EnglishTrainingShakeModifier: ViewModifier {
    let trigger: Int
    @State private var offsetX: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offsetX)
            .onChange(of: trigger) { _, newValue in
                guard newValue > 0 else { return }
                withAnimation(.easeInOut(duration: 0.06)) { offsetX = -7 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.easeInOut(duration: 0.06)) { offsetX = 7 }
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.easeInOut(duration: 0.06)) { offsetX = -4 }
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) { offsetX = 0 }
                }
            }
    }
}

struct EnglishRewardStripView: View {
    let reward: EnglishSessionReward
    let accent: Color

    var body: some View {
        VStack(spacing: 8) {
            if reward.stars > 0 || reward.energy > 0 || reward.fertilizer > 0 {
                HStack(spacing: 12) {
                    if reward.stars > 0 {
                        Label("+\(reward.stars) 颗星星", systemImage: "star.fill")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.statusAmber)
                    }
                    if reward.energy > 0 {
                        Label("+\(reward.energy) 能量", systemImage: "sparkles")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    }
                    if reward.fertilizer > 0 {
                        Label("+\(reward.fertilizer) 袋肥料", systemImage: "leaf.fill")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    }
                    if reward.fixedWrongCount > 0 {
                        Text("订正旧错词 \(reward.fixedWrongCount) 个")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    if (reward.comboBonusStars ?? 0) > 0 {
                        Text("含 5 连击暴击星 +\(reward.comboBonusStars ?? 0)")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.statusAmber)
                    }
                }
            } else if reward.cappedToday {
                Text("今日英语星星已拿满，继续练习也能巩固记忆")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            if !reward.cardUpdates.isEmpty {
                ParentFlowLayout(spacing: 8, rowSpacing: 6) {
                    ForEach(reward.cardUpdates) { card in
                        let gotNew = card.issued > 0
                        HStack(spacing: 5) {
                            Image(systemName: gotNew ? "seal.fill" : "square.stack.3d.up.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(gotNew ? XiaoyaPalette.statusAmber : accent)
                            Text(gotNew ? "集得「\(card.name)」×\(card.issued)" : "\(card.name) \(card.points)/\(card.goal)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            (gotNew ? XiaoyaPalette.statusAmber : accent).opacity(0.11),
                            in: Capsule()
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Two-Column Popover Wordbook & Unit Picker (Zero Hover-Slip Submenus)

struct EnglishSourcePickerButton: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color
    var reloadOnSelect: Bool = true

    @State private var isPresented: Bool = false
    @State private var selectedBookId: String? = nil
    @State private var multiSelectMode: Bool = false
    @State private var pendingSources: [EnglishTrainingSource] = []

    private var activeWordbookPool: [EnglishWordbookSummary] {
        study.visibleWordbooks.isEmpty ? study.wordbooks : study.visibleWordbooks
    }

    private var customWordbooks: [EnglishWordbookSummary] {
        activeWordbookPool.filter { $0.level == "CUSTOM" || $0.isPublic == false }
    }

    private var publicWordbooks: [EnglishWordbookSummary] {
        activeWordbookPool.filter { !($0.level == "CUSTOM" || $0.isPublic == false) }
    }

    private var activePreviewBook: EnglishWordbookSummary? {
        if let id = selectedBookId, let found = study.wordbooks.first(where: { $0.id == id }) {
            return found
        }
        if case let .wordbook(bookId, _, _, _) = training.source,
           let found = study.wordbooks.first(where: { $0.id == bookId }) {
            return found
        }
        return customWordbooks.first ?? publicWordbooks.first ?? study.wordbooks.first
    }

    var body: some View {
        Button {
            if case let .wordbook(bookId, _, _, _) = training.source {
                selectedBookId = bookId
                multiSelectMode = false
                pendingSources = []
            } else if case let .merged(sources) = training.source {
                multiSelectMode = true
                pendingSources = sources
                if let firstBook = sources.first(where: {
                    if case .wordbook = $0 { return true }
                    return false
                }), case let .wordbook(bookId, _, _, _) = firstBook {
                    selectedBookId = bookId
                } else {
                    selectedBookId = customWordbooks.first?.id ?? study.wordbooks.first?.id
                }
            } else {
                multiSelectMode = false
                pendingSources = []
                selectedBookId = customWordbooks.first?.id ?? study.wordbooks.first?.id
            }
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "books.vertical")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                Text(training.source.label)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .foregroundStyle(XiaoyaPalette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(XiaoyaPalette.cardSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1))
        }
        .buttonStyle(EnglishTrainingHoverStyle())
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            popoverContent
        }
    }

    private var popoverContent: some View {
        VStack(spacing: 0) {
            // Top toggle bar for optional multi-source merge
            HStack(spacing: 8) {
                Text(multiSelectMode ? "勾选多个词本/单元，合并去重开练" : "选择词源（也可多选合并）")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
                Button {
                    multiSelectMode.toggle()
                    if multiSelectMode && pendingSources.isEmpty {
                        if case let .merged(existing) = training.source {
                            pendingSources = existing
                        } else if case .wordbook = training.source {
                            pendingSources = [training.source]
                        }
                    }
                } label: {
                    Text(multiSelectMode ? "切回单选" : "多选合并")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(multiSelectMode ? .white : XiaoyaAccentContrast(accent).onPaper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(multiSelectMode ? accent : accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(EnglishTrainingHoverStyle())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(XiaoyaPalette.cardSurface)

            XiaoyaHairlineDivider()

            HStack(alignment: .top, spacing: 0) {
                // Left Column: Quick Scopes + Custom Wordbooks + Public Wordbooks
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        quickRow(title: "智能推荐（错词优先）", subtitle: "个人词池不足 5 词自动补词", source: .smartDue)
                        if study.wrongOrLearningCount > 0 {
                            quickRow(title: "仅错词本", subtitle: "\(study.wrongOrLearningCount) 词", source: .wrongOnly)
                        }
                        if study.lookupWordCount > 0 {
                            quickRow(title: "随手查词本", subtitle: "\(study.lookupWordCount) 词", source: .lookup)
                        }

                        if !customWordbooks.isEmpty {
                            XiaoyaHairlineDivider()
                                .padding(.vertical, 4)
                            Text("我的自定义词本")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 2)

                            ForEach(customWordbooks) { wb in
                                wordbookLeftRow(wb)
                            }
                        }

                        if !publicWordbooks.isEmpty {
                            XiaoyaHairlineDivider()
                                .padding(.vertical, 4)
                            Text("教材词库（点选右侧挑单元）")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 2)

                            ForEach(publicWordbooks) { wb in
                                wordbookLeftRow(wb)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(width: 268)

                Rectangle()
                    .fill(XiaoyaPalette.hairline)
                    .frame(width: 1)

                // Right Column: Units / Topics for Focused Wordbook
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let book = activePreviewBook {
                            Text(book.title)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 4)

                            let wholeTarget = EnglishTrainingSource.wordbook(bookId: book.id, bookCode: book.code, title: book.title, unitTag: "")
                            unitOptionRow(
                                title: "全书随机",
                                countText: "\(book.wordCount) 词",
                                selected: isSourceHighlighted(wholeTarget)
                            ) {
                                handleSourceTap(wholeTarget)
                            }

                            if let units = book.units, !units.isEmpty {
                                XiaoyaHairlineDivider()
                                    .padding(.vertical, 4)
                                ForEach(units) { u in
                                    let target = EnglishTrainingSource.wordbook(bookId: book.id, bookCode: book.code, title: book.title, unitTag: u.unitTag)
                                    unitOptionRow(
                                        title: u.unitTag.isEmpty ? "未分组" : u.unitTag,
                                        countText: "\(u.count) 词",
                                        selected: isSourceHighlighted(target)
                                    ) {
                                        handleSourceTap(target)
                                    }
                                }
                            }
                        } else {
                            Text("暂无可用词库")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                .padding(12)
                        }
                    }
                    .padding(10)
                }
                .frame(width: 230)
            }
            .frame(height: 356)

            if multiSelectMode {
                XiaoyaHairlineDivider()
                HStack(spacing: 8) {
                    Text(pendingSources.isEmpty ? "请勾选至少 1 个词本或单元" : "已选 \(pendingSources.count) 项")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    if !pendingSources.isEmpty {
                        Button("清空") {
                            pendingSources.removeAll()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    Button("合并开练") {
                        let next: EnglishTrainingSource = pendingSources.count == 1 ? pendingSources[0] : .merged(sources: pendingSources)
                        applySource(next)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(pendingSources.isEmpty)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(XiaoyaPalette.cardSurface)
            }
        }
        .background(XiaoyaPalette.cardSurface)
    }

    private func wordbookLeftRow(_ wb: EnglishWordbookSummary) -> some View {
        let focused = activePreviewBook?.id == wb.id
        let isCustom = wb.level == "CUSTOM" || wb.isPublic == false
        return Button {
            if let units = wb.units, !units.isEmpty {
                selectedBookId = wb.id
            } else {
                handleSourceTap(.wordbook(bookId: wb.id, bookCode: wb.code, title: wb.title, unitTag: ""))
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(wb.title)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: focused ? .semibold : .medium))
                            .foregroundStyle(focused ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                            .lineLimit(1)
                        if isCustom {
                            Text("自定义")
                                .font(XiaoyaType.rounded(9, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(accent.opacity(0.14), in: Capsule())
                        }
                    }
                    Text("\(wb.wordCount) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
                Spacer(minLength: 4)
                if let units = wb.units, !units.isEmpty {
                    Image(systemName: "chevron.right")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(focused ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.tertiaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(focused ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EnglishTrainingHoverStyle())
    }

    private func quickRow(title: String, subtitle: String, source: EnglishTrainingSource) -> some View {
        let selected = isSourceHighlighted(source)
        return Button {
            handleSourceTap(source)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                    Text(subtitle)
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EnglishTrainingHoverStyle())
    }

    private func unitOptionRow(title: String, countText: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                    .lineLimit(1)
                Spacer()
                Text(countText)
                    .font(XiaoyaType.rounded(XiaoyaType.floor))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                if selected {
                    Image(systemName: "checkmark")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EnglishTrainingHoverStyle())
    }

    private func isSourceHighlighted(_ candidate: EnglishTrainingSource) -> Bool {
        if multiSelectMode {
            return pendingSources.contains(candidate)
        }
        return training.source == candidate
    }

    private func handleSourceTap(_ candidate: EnglishTrainingSource) {
        if multiSelectMode {
            if let idx = pendingSources.firstIndex(of: candidate) {
                pendingSources.remove(at: idx)
            } else {
                pendingSources.append(candidate)
            }
        } else {
            applySource(candidate)
        }
    }

    private func applySource(_ next: EnglishTrainingSource) {
        isPresented = false
        if reloadOnSelect {
            Task { await training.changeSource(next) }
        } else {
            training.source = next
        }
    }
}

struct EnglishTrainingSyncStatus: View {
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    var body: some View {
        if training.pendingCount > 0 || training.syncError != nil {
            HStack(spacing: 12) {
                if training.syncing { ProgressView().controlSize(.small) }
                Text(training.syncing ? "正在保存 \(training.pendingCount) 轮训练…" : "有 \(training.pendingCount) 轮训练待同步")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                if let error = training.syncError {
                    Text(error).lineLimit(2).foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                if !training.syncing && training.pendingCount > 0 {
                    Button("重试同步") { training.syncPending() }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }
            .padding(12)
            .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
