import SwiftUI
import XiaoyaCore
import XiaoyaUI

// MARK: - 6. 单词拼写 (Full Keyboard Spelling)

struct EnglishFullSpellingView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    var body: some View {
        if let card = training.currentCard {
            let targetChars = Array(card.word.trimmingCharacters(in: .whitespacesAndNewlines))
            let typedChars = Array(training.spellTyped)
            let eval = training.spellEvaluation

            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    if !card.primaryPos.isEmpty {
                        Text(card.primaryPos)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(accent.opacity(0.11), in: Capsule())
                    }
                    Text(card.zhSummary.isEmpty ? "听音拼写英文单词" : card.zhSummary)
                        .font(XiaoyaType.rounded(30, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        Button {
                            training.replayCurrentAudio()
                        } label: {
                            Label("听美音 (Cmd+R)", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                        Button {
                            training.spellShowFirstLetter.toggle()
                        } label: {
                            Label(training.spellShowFirstLetter ? "首字母提示：开" : "首字母提示：关", systemImage: "lightbulb")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: training.spellShowFirstLetter, compact: true))
                    }
                }
                .padding(.top, 6)

                // Keycap Letter Slots
                FlowWrapLayout(spacing: 8, lineSpacing: 10) {
                    ForEach(Array(targetChars.enumerated()), id: \.offset) { idx, expectedChar in
                        if expectedChar == " " {
                            Spacer().frame(width: 18, height: 48)
                        } else {
                            let typed: Character? = idx < typedChars.count ? typedChars[idx] : nil
                            let isCurrentCursor = eval == nil && idx == typedChars.count
                            let ghostFirst = eval == nil && typed == nil && idx == 0 && training.spellShowFirstLetter
                            let slotMatch: Bool? = eval.flatMap { idx < $0.slotMatches.count ? $0.slotMatches[idx] : false }

                            let bg: Color = {
                                if let match = slotMatch {
                                    return match ? accent.opacity(0.14) : XiaoyaPalette.statusCoral.opacity(0.12)
                                }
                                return isCurrentCursor ? accent.opacity(0.08) : XiaoyaPalette.warmPaper
                            }()
                            let border: Color = {
                                if let match = slotMatch {
                                    return match ? accent : XiaoyaPalette.statusCoral
                                }
                                return isCurrentCursor ? accent : XiaoyaPalette.strongHairline
                            }()
                            let fg: Color = {
                                if let match = slotMatch {
                                    return match ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral
                                }
                                if ghostFirst { return XiaoyaPalette.tertiaryInk.opacity(0.75) }
                                return XiaoyaPalette.ink
                            }()

                            Text(typed.map(String.init) ?? (ghostFirst ? String(expectedChar) : ""))
                                .font(XiaoyaType.mono(26, weight: .bold))
                                .foregroundStyle(fg)
                                .frame(width: 44, height: 52)
                                .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(border, lineWidth: isCurrentCursor ? 2 : 1)
                                )
                        }
                    }
                }
                .padding(.vertical, 6)

                if let eval {
                    VStack(spacing: 6) {
                        if eval.isExactMatch {
                            Text(training.spellHintUsed ? "拼对了！（使用了字母提示）" : "完全正确，拼得真准！")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        } else {
                            HStack(spacing: 8) {
                                Text("正确拼写：")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                Text(eval.expectedWord)
                                    .font(XiaoyaType.mono(20, weight: .bold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                if card.chunks.count > 1 {
                                    Text("(\(card.chunks.joined(separator: "·")))")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                            }
                        }
                    }
                } else {
                    Text("直接在键盘上敲字母拼写，按 Backspace 修改")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }

                HStack(spacing: 12) {
                    if let eval {
                        if !eval.isExactMatch {
                            Button("重拼一遍 (Shift+Enter)") {
                                training.retryCurrentSpellFull()
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        }
                        Button {
                            training.submitOrAdvanceSpellFull()
                        } label: {
                            Text(training.currentIndex < training.queue.count - 1 ? "下一题 (Enter)" : "查看成绩 (Enter)")
                                .frame(minWidth: 150)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    } else {
                        Button("提示一字母 (Tab)") {
                            training.revealSpellHintLetter()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            training.submitOrAdvanceSpellFull()
                        } label: {
                            Text("提交拼写 (Enter)")
                                .frame(minWidth: 150)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(training.spellTyped.isEmpty)
                    }
                }
            }
        }
    }
}

// MARK: - 7. 组合拼写 (Phonics Syllable Block Assembly)

struct EnglishChunkSpellingView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let card = training.currentCard, let puzzle = training.chunkPuzzle {
            let result = training.chunkResult

            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    if !card.primaryPos.isEmpty {
                        Text(card.primaryPos)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(accent.opacity(0.11), in: Capsule())
                    }
                    Text(card.zhSummary.isEmpty ? "请把音节块拼成完整单词" : card.zhSummary)
                        .font(XiaoyaType.rounded(30, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .multilineTextAlignment(.center)
                    Button {
                        training.replayCurrentAudio()
                    } label: {
                        Label("听美音 (R)", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .padding(.top, 4)

                // Assembly Tray (Placed Syllable Blocks)
                HStack(spacing: 8) {
                    ForEach(0..<puzzle.targetChunks.count, id: \.self) { slotIdx in
                        if slotIdx < training.placedTileIds.count,
                           let tile = puzzle.shuffledTiles.first(where: { $0.id == training.placedTileIds[slotIdx] }) {
                            let bg: Color = {
                                if let res = result {
                                    return res ? accent.opacity(0.15) : XiaoyaPalette.statusCoral.opacity(0.12)
                                }
                                return accent.opacity(0.11)
                            }()
                            let border: Color = {
                                if let res = result {
                                    return res ? accent : XiaoyaPalette.statusCoral
                                }
                                return accent.opacity(0.55)
                            }()
                            let fg: Color = {
                                if let res = result {
                                    return res ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral
                                }
                                return XiaoyaAccentContrast(accent).onPaper
                            }()

                            Button {
                                training.tapChunkTile(id: tile.id)
                            } label: {
                                Text(tile.text)
                                    .font(XiaoyaType.rounded(24, weight: .bold))
                                    .foregroundStyle(fg)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 10)
                                    .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(border, lineWidth: 1.5)
                                    )
                            }
                            .buttonStyle(EnglishTrainingHoverStyle())
                            .disabled(result != nil)
                            .transition(.scale.combined(with: .opacity))
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(XiaoyaPalette.warmPaper)
                                .frame(minWidth: 68, maxWidth: 94, minHeight: 50, maxHeight: 50)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(XiaoyaPalette.strongHairline, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                )
                        }
                    }
                }
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: training.placedTileIds)

                XiaoyaHairlineDivider()

                // Selectable Block Bank (Stable 1..N Numbering)
                FlowWrapLayout(spacing: 10, lineSpacing: 10) {
                    ForEach(Array(puzzle.shuffledTiles.enumerated()), id: \.element.id) { idx, tile in
                        let placed = training.placedTileIds.contains(tile.id)
                        Button {
                            training.tapChunkTile(id: tile.id)
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(XiaoyaType.mono(XiaoyaType.floor, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    .frame(width: 22, height: 22)
                                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                Text(tile.text)
                                    .font(XiaoyaType.rounded(22, weight: .bold))
                                    .foregroundStyle(placed ? XiaoyaPalette.tertiaryInk : XiaoyaPalette.ink)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .background(
                                placed ? XiaoyaPalette.subtleSurface.opacity(0.6) : XiaoyaPalette.warmPaper,
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(placed ? XiaoyaPalette.hairline : XiaoyaPalette.strongHairline, lineWidth: 1)
                            )
                            .opacity(placed ? 0.42 : 1.0)
                        }
                        .buttonStyle(EnglishTrainingHoverStyle())
                        .disabled(placed || result != nil)
                    }
                }

                // Bottom Action / Feedback Row
                HStack(spacing: 12) {
                    if let res = result {
                        HStack(spacing: 8) {
                            Image(systemName: res ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(res ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral)
                            Text(res ? "积木拼好啦！\(card.word)" : "正确拼写：\(card.word)（\(puzzle.targetChunks.joined(separator: " · "))）")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(res ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                        }
                        Spacer()
                        Button {
                            training.advanceToNext()
                        } label: {
                            Text(training.currentIndex < training.queue.count - 1 ? "下一题 (Space)" : "查看成绩 (Space)")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    } else {
                        Button("撤回一块 (Backspace)") {
                            training.undoLastChunkTile()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        .disabled(training.placedTileIds.isEmpty)
                    }
                }
            }
        }
    }
}

// MARK: - 8. 填空拼写 (Cloze Letter Completion)

struct EnglishClozeSpellingView: View {
    @ObservedObject var study: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    var body: some View {
        if let card = training.currentCard {
            let result = training.clozeResult

            VStack(spacing: 22) {
                VStack(spacing: 8) {
                    if !card.primaryPos.isEmpty {
                        Text(card.primaryPos)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(accent.opacity(0.11), in: Capsule())
                    }
                    Text(card.zhSummary.isEmpty ? "补全空缺的字母" : card.zhSummary)
                        .font(XiaoyaType.rounded(30, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .multilineTextAlignment(.center)
                    Button {
                        training.replayCurrentAudio()
                    } label: {
                        Label("听美音 (Cmd+R)", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .padding(.top, 4)

                // Inline Fixed + Blank Letter Ribbon
                FlowWrapLayout(spacing: 6, lineSpacing: 10) {
                    ForEach(training.clozeSlots) { slot in
                        if !slot.isBlank {
                            if slot.expected == " " {
                                Spacer().frame(width: 16, height: 50)
                            } else {
                                Text(String(slot.expected))
                                    .font(XiaoyaType.mono(30, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                    .frame(minWidth: 26, minHeight: 50)
                            }
                        } else {
                            let order = slot.blankOrder ?? 0
                            let typed = training.clozeAnswers[order]
                            let isActive = result == nil && training.clozeActiveBlankOrder == order
                            let isExact = typed.map {
                                String($0).caseInsensitiveCompare(String(slot.expected)) == .orderedSame
                            } ?? false

                            let bg: Color = {
                                if result != nil {
                                    return isExact ? accent.opacity(0.14) : XiaoyaPalette.statusCoral.opacity(0.12)
                                }
                                return isActive ? accent.opacity(0.10) : XiaoyaPalette.warmPaper
                            }()
                            let border: Color = {
                                if result != nil {
                                    return isExact ? accent : XiaoyaPalette.statusCoral
                                }
                                return isActive ? accent : XiaoyaPalette.strongHairline
                            }()
                            let fg: Color = {
                                if result != nil {
                                    return isExact ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral
                                }
                                return XiaoyaAccentContrast(accent).onPaper
                            }()

                            Button {
                                if result == nil {
                                    training.clozeActiveBlankOrder = order
                                }
                            } label: {
                                Text(typed.map(String.init) ?? "")
                                    .font(XiaoyaType.mono(28, weight: .bold))
                                    .foregroundStyle(fg)
                                    .frame(width: 44, height: 52)
                                    .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(border, lineWidth: isActive ? 2 : 1.2)
                                    )
                            }
                            .buttonStyle(EnglishTrainingHoverStyle())
                            .disabled(result != nil)
                        }
                    }
                }
                .padding(.vertical, 10)

                if let res = result {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: res ? "checkmark.circle.fill" : "info.circle.fill")
                                .foregroundStyle(res ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral)
                            Text(res ? "填空全对！\(card.word)" : "正确单词：\(card.word)")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(res ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
                        }
                        Spacer()
                        Button {
                            training.submitOrAdvanceCloze()
                        } label: {
                            Text(training.currentIndex < training.queue.count - 1 ? "下一题 (Enter)" : "查看成绩 (Enter)")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    }
                } else {
                    HStack(spacing: 12) {
                        Button("提示当前空 (Tab)") {
                            training.revealClozeHint()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button("提交核对 (Enter)") {
                            training.submitOrAdvanceCloze()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(training.clozeAnswers.isEmpty)
                    }
                }
            }
        }
    }
}

// MARK: - Lightweight Centered Wrapping Flow Layout (macOS 15 SwiftUI Layout)

struct FlowWrapLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 680
        var lineWidth: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if lineWidth > 0 && lineWidth + spacing + size.width > maxWidth {
                maxUsedWidth = max(maxUsedWidth, lineWidth)
                totalHeight += lineHeight + lineSpacing
                lineWidth = size.width
                lineHeight = size.height
            } else {
                lineWidth = lineWidth == 0 ? size.width : lineWidth + spacing + size.width
                lineHeight = max(lineHeight, size.height)
            }
        }
        maxUsedWidth = max(maxUsedWidth, lineWidth)
        totalHeight += lineHeight
        return CGSize(width: min(maxWidth, maxUsedWidth), height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var rows: [[(LayoutSubview, CGSize)]] = [[]]
        var currentWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].isEmpty && currentWidth + spacing + size.width > bounds.width {
                rows.append([(subview, size)])
                currentWidth = size.width
            } else {
                rows[rows.count - 1].append((subview, size))
                currentWidth = currentWidth == 0 ? size.width : currentWidth + spacing + size.width
            }
        }

        var y = bounds.minY
        for row in rows {
            let rowHeight = row.map(\.1.height).max() ?? 0
            let rowWidth = row.reduce(0) { $0 + $1.1.width } + CGFloat(max(0, row.count - 1)) * spacing
            var x = bounds.minX + max(0, (bounds.width - rowWidth) / 2)
            for (subview, size) in row {
                let yOffset = (rowHeight - size.height) / 2
                subview.place(at: CGPoint(x: x, y: y + yOffset), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight + lineSpacing
        }
    }
}
