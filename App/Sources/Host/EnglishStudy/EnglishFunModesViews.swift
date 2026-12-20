import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

// MARK: - 1. 连击闯关挑战入口（无错 5 连击暴击星 + 错词 Boss 词）

struct EnglishChallengeHubView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    private struct ChallengeOption: Identifiable {
        let kind: EnglishTrainingKind
        let title: String
        let desc: String
        let symbol: String
        var id: String { kind.rawValue }
    }

    private let options: [ChallengeOption] = [
        ChallengeOption(
            kind: .listenToZh,
            title: "听音连击擂台",
            desc: "听真人美音秒选中文，练耳力与反应",
            symbol: "headphones"
        ),
        ChallengeOption(
            kind: .enToZh,
            title: "看英速认闯关",
            desc: "英文词义四选一，轻松冲刺 5 连击",
            symbol: "bolt.fill"
        ),
        ChallengeOption(
            kind: .spellChunks,
            title: "音节积木冲刺",
            desc: "把拆好的音节块拼成完整单词",
            symbol: "square.grid.2x2"
        ),
        ChallengeOption(
            kind: .spellCloze,
            title: "字母填空挑战",
            desc: "补全关键字母，攻克易错拼写",
            symbol: "character.cursor.ibeam"
        ),
    ]

    private var bossPreviewWords: [EnglishWordItem] {
        Array(controller.words.filter { $0.status == "wrong" || $0.status == "learning" }.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header banner
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    Text("连击闯关挑战")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Spacer()
                    EnglishSourcePickerButton(
                        study: controller,
                        training: controller.training,
                        accent: accent,
                        reloadOnSelect: false
                    )
                }
                Text("每局 10 词、轻松 2 分钟：连续答对 5 题立即点亮暴击星（额外 +1 颗真星星，单轮最多 3 颗），不设焦虑倒计时。")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                if !bossPreviewWords.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.statusAmber)
                        Text("待挑战 Boss 词（历史错词）：\(bossPreviewWords.map(\.word).joined(separator: " · "))")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(1)
                    }
                    .padding(.top, 2)
                } else {
                    Text("当前没有历史错词，本轮将从「\(controller.training.source.label)」抽取 10 个单词发起连击。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .xiaoyaPaperCard(cornerRadius: 20, padding: 24)

            // 4 challenge mode cards
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                ForEach(options) { opt in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: opt.symbol)
                                .font(XiaoyaType.rounded(20, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                .frame(width: 40, height: 40)
                                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(opt.title)
                                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text(opt.desc)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .lineLimit(2)
                            }
                        }

                        Button {
                            controller.launchChallenge(kind: opt.kind)
                        } label: {
                            Label("开始挑战", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(
                            XiaoyaSecondaryButtonStyle(accent: accent, emphasized: opt.kind == .listenToZh)
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
                }
            }
        }
    }
}

// MARK: - 2. 单元寻宝三连关地图（识词 → 拼搭 → 默写 + 通关盖章）

struct EnglishQuestMapView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    private var questBooks: [EnglishWordbookSummary] {
        let primaryOrder = ["PU5", "PET", "KET"]
        let primaries = primaryOrder.compactMap { code in
            controller.wordbooks.first(where: { $0.code == code })
        }
        return primaries.isEmpty ? controller.wordbooks : primaries
    }

    private var activeBook: EnglishWordbookSummary? {
        if let selected = questBooks.first(where: { $0.code == controller.selectedQuestBookCode }) {
            return selected
        }
        return questBooks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let book = activeBook {
                let units = book.units ?? []
                let cleared = controller.clearedQuestUnitsCount(for: book)

                // Book switcher + progress header
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "map.fill")
                                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            Text("单元寻宝三连关")
                                .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        Spacer()
                        Text("已通关 \(cleared) / \(units.count) 单元")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    }

                    if questBooks.count > 1 {
                        HStack(spacing: 8) {
                            ForEach(questBooks) { qb in
                                let active = qb.code == book.code
                                Button {
                                    controller.selectedQuestBookCode = qb.code
                                } label: {
                                    Text("\(qb.title)（\(controller.clearedQuestUnitsCount(for: qb))/\((qb.units ?? []).count)）")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .foregroundStyle(active ? Color.white : XiaoyaPalette.secondaryInk)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(active ? accent : XiaoyaPalette.subtleSurface, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    XiaoyaProgressTrack(
                        value: Double(cleared),
                        total: Double(max(1, units.count)),
                        accent: accent
                    )

                    Text("每个单元只需通关 3 个短关（识词 → 音节拼搭 → 纸上默写），即可点亮金星通关章，并同步累积真星星与守护兽卡。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .xiaoyaPaperCard(cornerRadius: 20, padding: 22)

                // Unit stepping-stone rows
                VStack(spacing: 12) {
                    ForEach(units) { unit in
                        let stamps = controller.questStamps(bookCode: book.code, unitTag: unit.unitTag)
                        let allDone = stamps.count == 3

                        HStack(alignment: .center, spacing: 16) {
                            // Unit badge
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(unit.unitTag)
                                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                    if allDone {
                                        Label("通关", systemImage: "seal.fill")
                                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.statusAmber)
                                    }
                                }
                                if let title = unit.label, !title.isEmpty {
                                    Text(title)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .lineLimit(1)
                                }
                                Text("\(unit.count) 词 · 已过 \(stamps.count)/3 关")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .monospacedDigit()
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                            .frame(width: 190, alignment: .leading)

                            Spacer(minLength: 8)

                            // 3 connected stage buttons
                            HStack(spacing: 8) {
                                stageButton(book: book, unit: unit, stage: 1, title: "1 识词", symbol: "text.magnifyingglass", cleared: stamps.contains(1))
                                Image(systemName: "chevron.right")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                stageButton(book: book, unit: unit, stage: 2, title: "2 拼搭", symbol: "square.grid.2x2", cleared: stamps.contains(2))
                                Image(systemName: "chevron.right")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                stageButton(book: book, unit: unit, stage: 3, title: "3 默写", symbol: "pencil.and.outline", cleared: stamps.contains(3))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xiaoyaPaperCard(cornerRadius: 16, padding: 18)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "map")
                        .font(XiaoyaType.rounded(28, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("暂时没有加载到教材词书，请先点右上角「刷新」试试。")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 64)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
            }
        }
    }

    private func stageButton(
        book: EnglishWordbookSummary,
        unit: EnglishWordbookUnitSummary,
        stage: Int,
        title: String,
        symbol: String,
        cleared: Bool
    ) -> some View {
        Button {
            controller.launchQuestStage(book: book, unit: unit, stage: stage)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: cleared ? "checkmark.circle.fill" : symbol)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(cleared ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(cleared ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                cleared ? accent.opacity(0.14) : XiaoyaPalette.subtleSurface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(cleared ? accent.opacity(0.45) : XiaoyaPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
