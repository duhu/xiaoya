import SwiftUI
import XiaoyaCore
import XiaoyaUI

// MARK: - 9. 读词填空 (Speaking Cloze + Local Qwen3-ASR)

struct EnglishSpeakingClozeView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let card = training.currentCard {
            let prompt = training.speakingPrompt ?? EnglishTrainingEngine.buildSpeakingClozePrompt(for: card)
            let passed = training.speakResult == true

            VStack(spacing: 22) {
                // Prompt Area: Sentence Cloze or Meaning + Phonetic fallback
                VStack(spacing: 12) {
                    if prompt.hasSentenceCloze {
                        sentenceClozeText(prompt: prompt, card: card, passed: passed)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)

                        if !prompt.sentenceZh.isEmpty {
                            Text(prompt.sentenceZh)
                                .font(XiaoyaType.rounded(XiaoyaType.body))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .multilineTextAlignment(.center)
                        }

                        HStack(spacing: 8) {
                            Text("提示：\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            if !card.phoneticUs.isEmpty {
                                Text(card.phoneticUs)
                                    .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                    } else {
                        Text("大声读出这个英文单词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)

                        Text("\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary.isEmpty ? card.word : card.zhSummary)")
                            .font(XiaoyaType.rounded(30, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 10) {
                            if passed {
                                Text(card.word)
                                    .font(XiaoyaType.rounded(28, weight: .bold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                if card.chunks.count > 1 {
                                    Text(card.chunks.joined(separator: " · "))
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 2)
                                        .background(accent.opacity(0.10), in: Capsule())
                                }
                            } else {
                                Text(String(repeating: "_ ", count: min(10, max(3, card.word.count))).trimmingCharacters(in: .whitespaces))
                                    .font(XiaoyaType.mono(22, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                            if !card.phoneticUs.isEmpty {
                                Text(card.phoneticUs)
                                    .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                    }
                }
                .padding(.top, 8)

                // Interactive Mic Pulse Ring
                ZStack {
                    if training.isRecordingSpeech && !reduceMotion {
                        Circle()
                            .fill(accent.opacity(0.14))
                            .frame(width: 96 + CGFloat(training.voiceLevel) * 44, height: 96 + CGFloat(training.voiceLevel) * 44)
                            .animation(.easeOut(duration: 0.1), value: training.voiceLevel)
                    }

                    Button {
                        training.toggleSpeakingRecording()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: training.isRecordingSpeech ? "waveform" : (passed ? "checkmark" : "mic.fill"))
                                .font(XiaoyaType.rounded(20, weight: .bold))
                            Text(micButtonLabel(passed: passed))
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(training.isTranscribingSpeech || passed)
                }
                .frame(height: 110)

                // Live Recognition Feedback
                VStack(spacing: 6) {
                    if !training.speakFeedbackMessage.isEmpty {
                        Text(training.speakFeedbackMessage)
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(
                                training.speakResult == true
                                    ? XiaoyaAccentContrast(accent).onPaper
                                    : (training.speakResult == false ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                            )
                            .multilineTextAlignment(.center)
                    } else {
                        Text("按住空格键说话，松开自动识别（也可以点击上方按钮）")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
                .frame(minHeight: 24)

                XiaoyaHairlineDivider()

                // Auxiliary Controls
                HStack(spacing: 10) {
                    Button {
                        training.replayCurrentAudio()
                    } label: {
                        Label("听单词示范 (R)", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    if prompt.hasSentenceCloze {
                        Button {
                            training.replayCurrentSentenceOrWord()
                        } label: {
                            Label("听完整例句", systemImage: "text.bubble")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }

                    Spacer()

                    if passed {
                        Button("下一题 (Enter)") {
                            training.advanceToNext()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    } else {
                        Button {
                            training.markSpeakClozeSelfPassed()
                        } label: {
                            Label("我已读准 (K)", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.speakMicUnavailable, compact: true))

                        Button("先跳过") {
                            training.skipSpeakClozeWord()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
            }
        }
    }

    private func micButtonLabel(passed: Bool) -> String {
        if passed { return "读得真棒！" }
        if training.isTranscribingSpeech { return "正在听辨…" }
        if training.isRecordingSpeech { return "正在录音，松开识别" }
        return "按住 Space 或点击说话"
    }

    private func sentenceClozeText(prompt: EnglishSpeakingClozePrompt, card: EnglishTrainingWordCard, passed: Bool) -> Text {
        let blankDisplay = passed ? prompt.matchedTargetInSentence : "  ______  "
        let before = Text(prompt.sentenceBefore)
            .font(XiaoyaType.rounded(24, weight: .semibold))
            .foregroundColor(XiaoyaPalette.ink)
        let middle = Text(blankDisplay)
            .font(XiaoyaType.rounded(26, weight: .bold))
            .foregroundColor(passed ? XiaoyaAccentContrast(accent).onPaper : accent)
            .underline(true, color: accent)
        let after = Text(prompt.sentenceAfter)
            .font(XiaoyaType.rounded(24, weight: .semibold))
            .foregroundColor(XiaoyaPalette.ink)
        return before + middle + after
    }
}
