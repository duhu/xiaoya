import SwiftUI
import XiaoyaCore
import XiaoyaUI

// MARK: - 3/4/5/6. 四选一专项 (英文选义 / 中文选词 / 听音选义 / 听音选词)

struct EnglishChoiceTrainingView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        if let question = training.currentChoiceQuestion {
            let answered = training.selectedChoiceOptionId != nil
            let pickedRight = question.options.first(where: { $0.id == training.selectedChoiceOptionId })?.isCorrect ?? false

            VStack(spacing: 22) {
                promptSection(question: question, answered: answered)

                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(question.options.enumerated()), id: \.element.id) { idx, opt in
                        choiceOptionCard(index: idx + 1, option: opt, answered: answered)
                    }
                }

                if answered {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: pickedRight ? "checkmark.circle.fill" : "info.circle.fill")
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                .foregroundStyle(pickedRight ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral)
                            if pickedRight {
                                Text("回答正确！")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            } else {
                                let answerText: String = {
                                    switch training.activeKind {
                                    case .zhToEn:
                                        return question.card.word
                                    case .listenToEn:
                                        return question.card.zhSummary.isEmpty
                                            ? question.card.word
                                            : "\(question.card.word)（\(question.card.zhSummary)）"
                                    default:
                                        return "\(question.card.primaryPos) \(question.card.zhSummary)"
                                    }
                                }()
                                Text("正确答案：\(answerText)")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                            if !pickedRight && question.card.chunks.count > 1 {
                                Text("· \(question.card.chunks.joined(separator: "·"))")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }

                        Spacer()

                        Button {
                            training.advanceToNext()
                        } label: {
                            Text(training.currentIndex < training.queue.count - 1 ? "下一题 (Space)" : "查看成绩 (Space)")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    }
                    .padding(.top, 4)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.16), value: answered)
        }
    }

    @ViewBuilder
    private func promptSection(question: EnglishTrainingChoiceQuestion, answered: Bool) -> some View {
        let card = question.card
        VStack(spacing: 10) {
            switch training.activeKind {
            case .enToZh:
                Text(card.word)
                    .font(XiaoyaType.rounded(40, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                if card.chunks.count > 1 {
                    EnglishPhonicsSyllableBlocksView(
                        chunks: card.chunks,
                        accent: accent,
                        size: .regular,
                        showSeparator: true,
                        onTapChunk: { _ in training.replayCurrentAudio() }
                    )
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
                        Label("美音 (R)", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

            case .zhToEn:
                if !card.primaryPos.isEmpty {
                    Text(card.primaryPos)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.11), in: Capsule())
                }
                Text(card.zhSummary.isEmpty ? "请选择对应英文单词" : card.zhSummary)
                    .font(XiaoyaType.rounded(32, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .multilineTextAlignment(.center)
                if answered {
                    VStack(spacing: 8) {
                        EnglishWordWithSyllablesView(
                            word: card.word,
                            chunks: card.chunks,
                            accent: accent,
                            wordFontSize: 28,
                            syllableSize: .compact,
                            alignment: .center,
                            onTapChunk: { _ in training.replayCurrentAudio() }
                        )
                        HStack(spacing: 8) {
                            if !card.phoneticUs.isEmpty {
                                Text(card.phoneticUs)
                                    .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            Button {
                                training.replayCurrentAudio()
                            } label: {
                                Label("听发音 (R)", systemImage: "speaker.wave.2")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }
                } else {
                    Text("选出对应的英文单词")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }

            case .listenToZh, .listenToEn:
                let isPickEn = training.activeKind == .listenToEn
                if answered {
                    Text(card.word)
                        .font(XiaoyaType.rounded(36, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    if card.chunks.count > 1 {
                        EnglishPhonicsSyllableBlocksView(
                            chunks: card.chunks,
                            accent: accent,
                            size: .regular,
                            showSeparator: true,
                            onTapChunk: { _ in training.replayCurrentAudio() }
                        )
                    }
                    HStack(spacing: 8) {
                        if !card.phoneticUs.isEmpty {
                            Text(card.phoneticUs)
                                .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        if isPickEn && !card.zhSummary.isEmpty {
                            Text("\(card.primaryPos)\(card.primaryPos.isEmpty ? "" : " ")\(card.zhSummary)")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                } else {
                    Text(isPickEn ? "仔细听美式发音，选出对应英文单词" : "仔细听美式发音，选出对应中文")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                HStack(spacing: 10) {
                    Button {
                        training.replayCurrentAudio(slow: false)
                    } label: {
                        Label(study.isSpeaking ? "正在播放…" : "播放美音 (R)", systemImage: "speaker.wave.2.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !answered))

                    Button {
                        training.replayCurrentAudio(slow: true)
                    } label: {
                        Label("慢速 0.7x (S)", systemImage: "tortoise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

            default:
                EmptyView()
            }
        }
        .padding(.vertical, 10)
    }

    private func choiceOptionCard(index: Int, option: EnglishTrainingChoiceOption, answered: Bool) -> some View {
        let selected = training.selectedChoiceOptionId == option.id
        let isRight = option.isCorrect

        let bg: Color = !answered
            ? XiaoyaPalette.warmPaper
            : (isRight ? accent.opacity(0.14) : (selected ? XiaoyaPalette.statusCoral.opacity(0.12) : XiaoyaPalette.warmPaper.opacity(0.65)))
        let fg: Color = !answered
            ? XiaoyaPalette.ink
            : (isRight ? XiaoyaAccentContrast(accent).onPaper : (selected ? XiaoyaPalette.statusCoral : XiaoyaPalette.tertiaryInk))
        let border: Color = !answered
            ? XiaoyaPalette.strongHairline
            : (isRight ? accent : (selected ? XiaoyaPalette.statusCoral : XiaoyaPalette.hairline))

        let showsEnglishWord = training.activeKind == .zhToEn || training.activeKind == .listenToEn
        let displayText: String = showsEnglishWord
            ? option.word
            : "\(option.pos)\(option.pos.isEmpty ? "" : " ")\(option.zh)"

        return Button {
            training.selectChoice(option: option)
        } label: {
            HStack(spacing: 12) {
                Text("\(index)")
                    .font(XiaoyaType.mono(XiaoyaType.caption, weight: .bold))
                    .foregroundStyle(answered && isRight ? XiaoyaAccentContrast(accent).onFill : XiaoyaPalette.secondaryInk)
                    .frame(width: 26, height: 26)
                    .background(
                        answered && isRight ? accent : XiaoyaPalette.cardSurface,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(answered && isRight ? accent : XiaoyaPalette.hairline, lineWidth: 1)
                    )

                Text(displayText)
                    .font(XiaoyaType.rounded(showsEnglishWord ? 19 : XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(fg)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                Spacer(minLength: 4)

                if answered && isRight {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                } else if answered && selected {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(border, lineWidth: answered && (isRight || selected) ? 1.5 : 1)
            )
        }
        .buttonStyle(EnglishTrainingHoverStyle())
        .disabled(answered)
    }
}
