import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - 15-Day Final Exam Dictation & Recitation Sprint Challenge

@MainActor
struct ChineseFinalSprintView: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let tertiary = XiaoyaPalette.tertiaryInk
    private let warmAmber = XiaoyaPalette.statusAmber

    private var levels: [ChineseFinalSprintLevel] {
        ChineseFinalSprintCatalog.allLevels
    }

    private var selectedLevel: ChineseFinalSprintLevel {
        ChineseFinalSprintCatalog.level(for: controller.selectedFinalSprintDay) ?? levels[0]
    }

    private var wordGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 146, maximum: 210), spacing: 10, alignment: .top)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sprintProgressHeader

            HStack(alignment: .top, spacing: 14) {
                stageMapColumn
                    .frame(width: 404)
                    .frame(maxHeight: .infinity, alignment: .top)

                levelWorkbenchColumn(level: selectedLevel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 1. Top Unboxed Progress Strip

    private var sprintProgressHeader: some View {
        let cleared = controller.finalSprintClearedCount
        let total = levels.count
        let nextDay = controller.nextUnclearedFinalSprintDay

        return HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.12))
                        .frame(width: 28, height: 28)
                    Image(systemName: cleared >= total ? "trophy.fill" : "flag.checkered")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("期末默写闯关 15 天")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text(cleared >= total ? "15 关全部通关，你是期末默写大赢家" : "每天一关 · 词语听写联动错词回滚 + 诗文名句背默")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 6) {
                    Text("总进度")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(muted)
                    Text("\(cleared) / \(total) 关")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(cleared >= total ? accent : ink)
                        .monospacedDigit()
                }
                XiaoyaProgressTrack(value: Double(cleared), total: Double(total), accent: accent, height: 5)
                    .frame(width: 180)
            }

            if cleared < total && controller.selectedFinalSprintDay != nextDay {
                Button {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                        controller.selectedFinalSprintDay = nextDay
                    }
                } label: {
                    Label("定位第 \(nextDay) 关", systemImage: "scope")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 2. Left 3x5 Stage Map Column

    private var stageMapColumn: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("闯关地图")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("共 \(ChineseFinalSprintCatalog.totalWordCount) 词 · 15 篇背默")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            }

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(levels) { level in
                        stageMapCard(level: level)
                    }
                }
                .padding(.vertical, 1)
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 12) {
                statusLegend(symbol: "checkmark.circle.fill", tint: accent, label: "已通关")
                statusLegend(symbol: "circle.lefthalf.filled", tint: warmAmber, label: "进行中")
                statusLegend(symbol: "circle", tint: tertiary, label: "待闯关")
                Spacer()
            }
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func stageMapCard(level: ChineseFinalSprintLevel) -> some View {
        let prog = controller.finalSprintProgress(for: level.day)
        let isSelected = controller.selectedFinalSprintDay == level.day

        let bg: Color = {
            if isSelected { return accent.opacity(0.11) }
            if prog.isCleared { return accent.opacity(0.05) }
            return XiaoyaPalette.subtleSurface.opacity(0.62)
        }()

        let border: Color = {
            if isSelected { return accent }
            if prog.isCleared { return accent.opacity(0.32) }
            return Color.clear
        }()

        return Button {
            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                controller.selectedFinalSprintDay = level.day
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text("第\(level.day)天")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected || prog.isCleared ? accent : muted)
                    Spacer(minLength: 2)
                    if prog.isCleared {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(accent)
                    } else if prog.isPartial {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(warmAmber)
                    } else {
                        Image(systemName: level.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? accent : muted.opacity(0.75))
                    }
                }

                Text(level.name)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Circle()
                        .fill(prog.wordsDone ? accent : tertiary.opacity(0.45))
                        .frame(width: 5.5, height: 5.5)
                    Circle()
                        .fill(prog.recitationDone ? accent : tertiary.opacity(0.45))
                        .frame(width: 5.5, height: 5.5)
                    Text(level.recitation.shortLabel)
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(bg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(border, lineWidth: isSelected ? 1.6 : 1)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func statusLegend(symbol: String, tint: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    // MARK: - 3. Right Selected Level Workbench

    private func levelWorkbenchColumn(level: ChineseFinalSprintLevel) -> some View {
        let prog = controller.finalSprintProgress(for: level.day)
        let matchedRecitation = controller.matchingRecitationItem(for: level)

        return VStack(alignment: .leading, spacing: 12) {
            // Level Header + Single Primary CTA
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.11))
                        .frame(width: 28, height: 28)
                    Image(systemName: level.symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("第 \(level.day) 天 · \(level.name)")
                            .font(.system(size: 18.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                        if prog.isCleared {
                            statusTag("已通关", tint: accent)
                        } else if prog.isPartial {
                            statusTag("进行中", tint: warmAmber)
                        } else {
                            statusTag("待闯关", tint: muted)
                        }
                        if prog.parentSigned {
                            statusTag("家长已签章", tint: accent)
                        }
                    }

                    Text("\(level.wordCountLabel) · \(level.recitation.shortLabel)（点击词块可听读音，听写错词自动进回滚池）")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button {
                    controller.startFinalSprintDictation(day: level.day)
                } label: {
                    Label(prog.wordsDone ? "再测本关词语" : "开始本关听写", systemImage: "play.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
            }

            XiaoyaHairlineDivider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 22) {
                    // Section 1: Words Dictation
                    wordsSection(level: level, progress: prog)

                    // Section 2: Recitation / Quotes / Four-Season Words
                    recitationSection(level: level, progress: prog, matchedItem: matchedRecitation)
                }
                .padding(.vertical, 4)
                .padding(.trailing, 6)
            }

            XiaoyaHairlineDivider()

            // Footer: Parent Signature + Prev / Next Level
            levelFooterBar(level: level, progress: prog)
        }
        .padding(18)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func wordsSection(level: ChineseFinalSprintLevel, progress: ChineseFinalSprintDayProgress) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(progress.wordsDone ? accent : warmAmber)
                    .frame(width: 7.5, height: 7.5)
                Text("本关词语默写")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text("\(level.words.count)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(muted)

                if let c = progress.wordsLastCorrect, let t = progress.wordsLastTotal, t > 0 {
                    Text("最近对 \(c)/\(t)")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(c == t ? accent : muted)
                }

                Spacer(minLength: 8)

                Button {
                    controller.toggleFinalSprintWordsDone(day: level.day)
                } label: {
                    Label(
                        progress.wordsDone ? "词语已打卡" : "手动打卡",
                        systemImage: progress.wordsDone ? "checkmark.circle.fill" : "circle"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: progress.wordsDone, compact: true))
            }

            if let split = level.idiomStartIndex, split > 0, split < level.words.count {
                let basicWords = Array(level.words.prefix(split))
                let idioms = Array(level.words.suffix(level.words.count - split))

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("基础词语 · \(basicWords.count)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                        wordTilesGrid(words: basicWords)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("重点成语 · \(idioms.count)")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                        wordTilesGrid(words: idioms)
                    }
                }
            } else {
                wordTilesGrid(words: level.words)
            }
        }
    }

    private func wordTilesGrid(words: [String]) -> some View {
        LazyVGrid(columns: wordGridColumns, alignment: .leading, spacing: 10) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                let py = controller.resolvedPinyin(for: word)
                Button {
                    controller.speakPlainText(word)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(word)
                            .font(.custom("STKaiti", size: 19).weight(.bold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                        Text(py.isEmpty ? " " : py)
                            .font(.system(size: 13, weight: .regular, design: .rounded))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        XiaoyaPalette.subtleSurface.opacity(0.68),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("点击朗读「\(word)」")
            }
        }
    }

    private func recitationSection(
        level: ChineseFinalSprintLevel,
        progress: ChineseFinalSprintDayProgress,
        matchedItem: ChineseRecitationItem?
    ) -> some View {
        let rec = level.recitation

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(progress.recitationDone ? accent : warmAmber)
                    .frame(width: 7.5, height: 7.5)
                Text("本关背默")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(rec.shortLabel)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)
                Text("· \(rec.author)")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Button {
                    let spoken = ([rec.title, rec.author] + rec.lines).joined(separator: "。")
                    controller.speakPlainText(spoken)
                } label: {
                    Label("听一遍", systemImage: "speaker.wave.2")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                if !rec.dictationWords.isEmpty {
                    Button {
                        controller.startFinalSprintDictation(day: level.day, seasonWordsOnly: true)
                    } label: {
                        Label("听写四季词", systemImage: "pencil.and.outline")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

                if matchedItem != nil {
                    Button {
                        controller.openFinalSprintRecitation(day: level.day, startWrite: true)
                    } label: {
                        Label("去背默批改", systemImage: "text.book.closed")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !progress.recitationDone, compact: true))
                }

                Button {
                    controller.toggleFinalSprintRecitationDone(day: level.day)
                } label: {
                    Label(
                        progress.recitationDone ? "已背会" : "标记已背",
                        systemImage: progress.recitationDone ? "checkmark.circle.fill" : "circle"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: progress.recitationDone, compact: true))
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(rec.title)
                        .font(rec.isVerse ? .custom("STKaiti", size: 19).weight(.bold) : .system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text(rec.author)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(muted)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(rec.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(rec.isVerse ? .custom("STKaiti", size: 18).weight(.medium) : .system(size: 14.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.subtleSurface.opacity(0.68), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func levelFooterBar(level: ChineseFinalSprintLevel, progress: ChineseFinalSprintDayProgress) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: progress.parentSigned ? "checkmark.seal.fill" : "signature")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(progress.parentSigned ? accent : muted)
                if progress.parentSigned {
                    Text("家长已签章通关" + (progress.parentSignedDay.map { " · \($0)" } ?? ""))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                } else {
                    Text("完成本关词语与背默后，可由家长签章确认")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                }
            }

            Spacer(minLength: 6)

            Button {
                controller.toggleFinalSprintParentSign(day: level.day)
            } label: {
                Label(
                    progress.parentSigned ? "撤销签章" : "家长签章通关",
                    systemImage: progress.parentSigned ? "arrow.uturn.backward" : "seal"
                )
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !progress.parentSigned && progress.wordsDone && progress.recitationDone, compact: true))

            HStack(spacing: 6) {
                Button {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                        controller.selectedFinalSprintDay = max(1, level.day - 1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                .disabled(level.day <= 1)
                .help("上一关")

                Button {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                        controller.selectedFinalSprintDay = min(levels.count, level.day + 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                .disabled(level.day >= levels.count)
                .help("下一关")
            }
        }
    }

    private func statusTag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(tint.opacity(0.10), in: Capsule())
    }
}
