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
                                    EnglishPhonicsSyllableBlocksView(
                                        chunks: card.chunks,
                                        accent: accent,
                                        size: .compact,
                                        showSeparator: true,
                                        onTapChunk: { _ in study.speakWord(card.word) }
                                    )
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

                // Progressive pronunciation coaching after 3+ failed attempts
                if training.speakGuidanceExpanded && !passed {
                    speakingGuidanceCard(for: card)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                XiaoyaHairlineDivider()

                // Auxiliary Controls
                HStack(spacing: 10) {
                    Button {
                        training.replayCurrentAudio()
                    } label: {
                        Label("听示范 (R)", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    Button {
                        training.replayCurrentAudio(slow: true)
                    } label: {
                        Label("慢速示范 (S)", systemImage: "tortoise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.speakGuidanceExpanded && !passed, compact: true))

                    if prompt.hasSentenceCloze {
                        Button {
                            training.replayCurrentSentenceOrWord()
                        } label: {
                            Label("听例句", systemImage: "text.bubble")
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
                            Label(training.speakGuidanceExpanded ? "跟读完，我读准了 (K)" : "我已读准 (K)", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.speakMicUnavailable || training.speakGuidanceExpanded, compact: true))

                        Button("先跳过") {
                            training.skipSpeakClozeWord()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
            }
            .animation(.easeOut(duration: 0.2), value: training.speakGuidanceExpanded)
        }
    }

    @ViewBuilder
    private func speakingGuidanceCard(for card: EnglishTrainingWordCard) -> some View {
        let guidance = EnglishTrainingEngine.buildSpeakingGuidance(for: card)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                    .foregroundStyle(accent)
                Text("小老师带你读")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(card.word)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                if !guidance.ipa.isEmpty {
                    Text(guidance.ipa)
                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    training.replayCurrentAudio(slow: true)
                } label: {
                    Label("慢读一遍", systemImage: "speaker.wave.1")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            if guidance.chunks.count > 1 {
                HStack(spacing: 8) {
                    Text("分拍读")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    EnglishPhonicsSyllableBlocksView(
                        chunks: guidance.chunks,
                        accent: accent,
                        size: .compact,
                        showSeparator: true,
                        onTapChunk: { _ in training.replayCurrentAudio(slow: true) }
                    )
                }
            }

            if !guidance.phonicsNotes.isEmpty {
                FlowWrapLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(guidance.phonicsNotes, id: \.self) { note in
                        HStack(spacing: 4) {
                            if !note.part.isEmpty {
                                Text(note.part)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            }
                            if !note.ipa.isEmpty {
                                Text(note.ipa)
                                    .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            if !note.tip.isEmpty {
                                Text(note.tip)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.08), in: Capsule())
                    }
                }
            }

            ForEach(guidance.mouthTips, id: \.self) { tip in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .foregroundStyle(accent)
                    Text(tip)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !guidance.structureHint.isEmpty {
                Text("记忆提示：\(guidance.structureHint)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(accent.opacity(0.24), lineWidth: 1)
        )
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
