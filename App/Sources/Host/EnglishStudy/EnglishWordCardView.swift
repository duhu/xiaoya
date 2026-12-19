import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct EnglishWordCardView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    private let syllableTones: [(bg: Color, ink: Color, bar: Color)] = [
        (Color(red: 0.92, green: 0.96, blue: 0.94), Color(red: 0.11, green: 0.31, blue: 0.24), Color(red: 0.42, green: 0.70, blue: 0.59)),
        (Color(red: 0.92, green: 0.95, blue: 0.99), Color(red: 0.12, green: 0.28, blue: 0.46), Color(red: 0.42, green: 0.65, blue: 0.87)),
        (Color(red: 1.00, green: 0.96, blue: 0.90), Color(red: 0.49, green: 0.29, blue: 0.07), Color(red: 0.89, green: 0.65, blue: 0.33)),
        (Color(red: 0.95, green: 0.93, blue: 0.98), Color(red: 0.29, green: 0.20, blue: 0.47), Color(red: 0.62, green: 0.51, blue: 0.84)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if controller.words.isEmpty {
                emptyState
            } else if let word = controller.selectedWord {
                wordStrip
                mainCard(word)
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("「认识 · 斩」仅跳过认读展示，不会直接标为「已会」，仍须通过纸上默写验证。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            }
        }
        .onAppear {
            if let word = controller.selectedWord {
                controller.loadImageIfNeeded(for: word)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "books.vertical")
                .font(XiaoyaType.rounded(26, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Text("词库里还没有单词")
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)
            Text("请先在家长后台「学习资源 → 英语词库」批量导入，或回到今日学习随手查词。")
                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 24)
    }

    private var wordStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(controller.words) { item in
                    let isSelected = item.id == controller.selectedWord?.id
                    let dotColor: Color = item.status == "wrong"
                        ? XiaoyaPalette.statusCoral
                        : item.status == "learning" ? XiaoyaPalette.statusAmber : accent
                    Button {
                        controller.selectWord(item)
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(dotColor).frame(width: 6, height: 6)
                            Text(item.word)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: isSelected ? .semibold : .medium))
                            if item.familiarSkimmed {
                                Text("斩")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .foregroundStyle(isSelected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                        .background(isSelected ? accent.opacity(0.12) : XiaoyaPalette.cardSurface, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(isSelected ? accent.opacity(0.35) : XiaoyaPalette.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(PlainHoverButtonStyle())
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func mainCard(_ word: EnglishWordItem) -> some View {
        HStack(alignment: .top, spacing: 24) {
            // Left: Phonics Syllables + Audio + Meaning + Example
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    statusChip(word)
                    if !word.sourceLabel.isEmpty {
                        Text("\(word.sourceLabel)\(word.tagSummary.isEmpty ? "" : " · \(word.tagSummary)")")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    }
                    Spacer()
                }

                syllableRow(word)

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if !word.phoneticUs.isEmpty {
                        Text(word.phoneticUs)
                            .font(XiaoyaType.mono(XiaoyaType.body, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Text("\(word.primaryPos)\(word.primaryPos.isEmpty ? "" : " ")\(word.zhSummary.isEmpty ? "待补充释义" : word.zhSummary)")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }

                HStack(spacing: 10) {
                    Button {
                        controller.speakWord(word.word)
                    } label: {
                        Label("美音朗读", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))

                    Button {
                        controller.speakSyllables(for: word)
                    } label: {
                        Label(controller.isSpeaking && controller.activeSyllableIndex != nil ? "慢读中" : "音节慢读", systemImage: "textformat.abc")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: controller.activeSyllableIndex != nil))

                    Button {
                        Task { await controller.toggleSkim(for: word) }
                    } label: {
                        Label(word.familiarSkimmed ? "取消斩" : "认识 · 斩", systemImage: "bolt")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

                XiaoyaHairlineDivider()

                if !word.phonics.isEmpty || !word.structureHint.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if !word.phonics.isEmpty {
                            Text("自然拼读规律")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            HStack(spacing: 8) {
                                ForEach(word.phonics, id: \.self) { tip in
                                    Text(tip.tip)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        if !word.structureHint.isEmpty {
                            Text("结构拆解：\(word.structureHint)")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                }

                if !word.exampleEn.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("语境例句")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text(word.exampleEn)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.ink)
                        if !word.exampleZh.isEmpty {
                            Text(word.exampleZh)
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            XiaoyaHairlineDivider(vertical: true)

            // Right: Mnemonic Illustration & Hint
            VStack(alignment: .leading, spacing: 14) {
                Text("联想记忆插画")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(XiaoyaPalette.warmPaper)
                    if let nsImage = controller.wordImages[word.imageUrl] {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "photo")
                                .font(XiaoyaType.rounded(24, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            Text(word.word)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                }
                .frame(height: 196)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if !word.mnemonicHint.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("记忆口诀")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text(word.mnemonicHint)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.ink)
                    }
                }

                Spacer(minLength: 8)
                XiaoyaHairlineDivider()

                Text("默写 \(word.dictationCount) 次 · 错 \(word.wrongCount) 次 · 连对 \(word.correctStreak) 次")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                HStack(spacing: 8) {
                    Button {
                        controller.stepWord(offset: -1)
                    } label: {
                        Label("上一个", systemImage: "chevron.left")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    Button {
                        controller.stepWord(offset: 1)
                    } label: {
                        Label("下一个", systemImage: "chevron.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }
            .frame(width: 286, alignment: .leading)
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 26)
    }

    private func syllableRow(_ word: EnglishWordItem) -> some View {
        let chunks = word.displayChunks
        return HStack(spacing: 8) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { idx, part in
                let tone = syllableTones[idx % syllableTones.count]
                let isSpeaking = controller.activeSyllableIndex == idx
                Text(part)
                    .font(XiaoyaType.rounded(30, weight: .bold))
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(tone.bg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isSpeaking ? accent : tone.bar)
                            .frame(height: 3)
                            .padding(.horizontal, 6)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(isSpeaking ? accent : .clear, lineWidth: 2)
                    )
                    .scaleEffect(isSpeaking ? 1.06 : 1.0)
                    .offset(y: isSpeaking ? -3 : 0)
                    .animation(.easeOut(duration: 0.18), value: isSpeaking)
                if idx < chunks.count - 1 {
                    Text("·")
                        .font(XiaoyaType.rounded(22, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
    }

    private func statusChip(_ word: EnglishWordItem) -> some View {
        let color: Color = word.status == "wrong"
            ? XiaoyaPalette.statusCoral
            : word.status == "learning" ? XiaoyaPalette.statusAmber : accent
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(word.statusLabel)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(color.opacity(0.11), in: Capsule())
    }
}

private struct PlainHoverButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : (hovered ? 1.02 : 1.0))
            .animation(.easeOut(duration: 0.14), value: hovered)
            .xiaoyaPointerHover { hovered = $0 }
    }
}
