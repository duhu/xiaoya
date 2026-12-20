import SwiftUI
import XiaoyaCore
import XiaoyaUI

// MARK: - 1. 单词自检 (Self Check Flashcard)

struct EnglishSelfCheckStageView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    var body: some View {
        if let card = training.currentCard {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    Text(card.word)
                        .font(XiaoyaType.rounded(44, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    if card.chunks.count > 1 {
                        Text(card.chunks.joined(separator: " · "))
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.10), in: Capsule())
                    }

                    HStack(spacing: 10) {
                        if !card.phoneticUs.isEmpty {
                            Text(card.phoneticUs)
                                .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        Button {
                            training.replayCurrentAudio()
                        } label: {
                            Label("发音 (R)", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
                .padding(.top, 12)

                if training.selfCheckRevealed {
                    XiaoyaHairlineDivider()

                    VStack(spacing: 10) {
                        Text("\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary.isEmpty ? "暂无中文释义" : card.zhSummary)")
                            .font(XiaoyaType.rounded(24, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .multilineTextAlignment(.center)

                        if !card.exampleEn.isEmpty {
                            VStack(spacing: 4) {
                                Text(card.exampleEn)
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                    .multilineTextAlignment(.center)
                                if !card.exampleZh.isEmpty {
                                    Text(card.exampleZh)
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 4)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    Text("想一想它的中文意思，按 Space 可偷看释义")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .padding(.vertical, 24)
                }

                HStack(spacing: 14) {
                    if !training.selfCheckRevealed {
                        Button {
                            training.selfCheckDontKnow()
                        } label: {
                            Label("不认识 (2)", systemImage: "questionmark.circle")
                                .frame(minWidth: 140)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            training.selfCheckKnow()
                        } label: {
                            Label("认识 (1)", systemImage: "checkmark")
                                .frame(minWidth: 160)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    } else {
                        Button {
                            training.replayCurrentAudio()
                        } label: {
                            Label("再听一遍 (R)", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            training.selfCheckSpaceAction()
                        } label: {
                            Label(
                                training.currentIndex < training.queue.count - 1 ? "下一个 (Space)" : "完成本轮 (Space)",
                                systemImage: "arrow.right"
                            )
                            .frame(minWidth: 160)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }
                }
                .padding(.top, 6)
            }
            .animation(.easeOut(duration: 0.18), value: training.selfCheckRevealed)
        }
    }
}

// MARK: - 2. 单词速听 (Hands-Free Speed Listening Player)

struct EnglishSpeedListenStageView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let card = training.currentCard {
            let isHidden = training.speedBlindMode && !training.speedPeekRevealed
            let isFlagged = training.speedFlaggedIds.contains(card.id)

            VStack(spacing: 22) {
                // Live acoustic wave bar strip
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { idx in
                        let heights: [CGFloat] = [10, 18, 28, 34, 24, 16, 12]
                        let active = training.speedIsPlaying || study.isSpeaking
                        Capsule()
                            .fill(active ? accent : XiaoyaPalette.strongHairline)
                            .frame(width: 5, height: active ? heights[idx] : 10)
                            .animation(
                                reduceMotion ? .none : (active
                                    ? .easeInOut(duration: 0.42 + Double(idx) * 0.06).repeatForever(autoreverses: true)
                                    : .easeOut(duration: 0.2)),
                                value: active
                            )
                    }
                }
                .frame(height: 36)
                .padding(.top, 6)

                // Word Display or Blindfold Cover
                if isHidden {
                    Button {
                        training.speedPeekRevealed = true
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "ear.and.waveform")
                                .font(XiaoyaType.rounded(28, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            Text("盲听模式中 · 点击或按 H 揭晓单词")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        .frame(maxWidth: 460)
                        .padding(.vertical, 26)
                        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(XiaoyaPalette.strongHairline, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                        )
                    }
                    .buttonStyle(EnglishTrainingHoverStyle())
                } else {
                    VStack(spacing: 8) {
                        Text(card.word)
                            .font(XiaoyaType.rounded(44, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        if card.chunks.count > 1 {
                            Text(card.chunks.joined(separator: " · "))
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .background(accent.opacity(0.10), in: Capsule())
                        }
                        if !card.phoneticUs.isEmpty {
                            Text(card.phoneticUs)
                                .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                        Text("\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary)")
                            .font(XiaoyaType.rounded(22, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.top, 2)
                    }
                    .padding(.vertical, 10)
                }

                // Primary Playback Row
                HStack(spacing: 14) {
                    Button {
                        training.stepSpeedListen(delta: -1)
                    } label: {
                        Image(systemName: "backward.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    .disabled(training.currentIndex == 0)
                    .help("上一词 (←)")

                    Button {
                        training.toggleSpeedPlay()
                    } label: {
                        Label(
                            training.speedIsPlaying ? "暂停速听 (Space)" : "开始连播 (Space)",
                            systemImage: training.speedIsPlaying ? "pause.fill" : "play.fill"
                        )
                        .frame(minWidth: 180)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))

                    Button {
                        training.stepSpeedListen(delta: 1)
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    .disabled(training.currentIndex >= training.queue.count - 1)
                    .help("下一词 (→)")
                }

                XiaoyaHairlineDivider()

                // Compact Controls Row
                HStack(spacing: 10) {
                    // Speed pills
                    HStack(spacing: 3) {
                        ForEach([0.8, 1.0, 1.2], id: \.self) { rate in
                            let active = abs(training.speedRate - rate) < 0.05
                            Button {
                                training.speedRate = rate
                            } label: {
                                Text(String(format: "%.1fx", rate))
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

                    Button {
                        training.speedEnRepeats = training.speedEnRepeats == 1 ? 2 : 1
                    } label: {
                        Text("美音 \(training.speedEnRepeats) 遍")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    Button {
                        training.speedSpeakZh.toggle()
                    } label: {
                        Label(training.speedSpeakZh ? "播中文" : "纯英文", systemImage: training.speedSpeakZh ? "text.bubble" : "waveform")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.speedSpeakZh, compact: true))

                    Button {
                        training.toggleSpeedBlindMode()
                    } label: {
                        Label(training.speedBlindMode ? "盲听已开 (H)" : "盲听 (H)", systemImage: training.speedBlindMode ? "eye.slash" : "eye")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.speedBlindMode, compact: true))

                    Spacer()

                    Button {
                        training.toggleSpeedFlagCurrent()
                    } label: {
                        Label(isFlagged ? "已标不熟 (S)" : "标不熟 (S)", systemImage: isFlagged ? "bookmark.fill" : "bookmark")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: isFlagged, compact: true))

                    Button("结束本轮") {
                        training.finishRound()
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }
        }
    }
}
