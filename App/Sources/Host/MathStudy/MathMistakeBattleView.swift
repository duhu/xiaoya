import ExamCropKit
import SwiftUI
import XiaoyaCore
import XiaoyaUI

@MainActor
struct MathMistakeBattleView: View {
    @ObservedObject var controller: MathStudyController
    let accent: Color
    let onOpenSocraticTutor: ((ExamCompanionQuestionContext) -> Void)?

    @State private var filter: MistakeFilter = .due
    @State private var selectedId: String?
    @State private var revealSolution: Bool = false
    @State private var revealOldWrong: Bool = false
    @State private var variantInput: String = ""
    @State private var variantChecked: Bool = false
    @State private var variantPassed: Bool = false
    @State private var pitfallNoteText: String = ""
    @FocusState private var isVariantFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    private enum MistakeFilter: String, CaseIterable {
        case due = "今日待灭"
        case active = "全部未掌握"
        case mastered = "已掌握"
        case all = "全部"
    }

    private let fallbackFeynmanChips: [String] = [
        "先划运算顺序，不从左往右抢跑",
        "竖式对齐数位，标上进位角标和退位红点",
        "遇到 0 或不够商 1，先填 0 占位",
        "圈出单位和关键词，算完再估算查一遍",
    ]

    private var filteredMistakes: [MathNotebookItem] {
        let all = controller.mistakes
        switch filter {
        case .due:
            let due = all.filter(\.isDueNow)
            return due.isEmpty ? all.filter { $0.mastery < 3 } : due
        case .active:
            return all.filter { $0.mastery < 3 }
        case .mastered:
            return all.filter { $0.mastery >= 3 }
        case .all:
            return all
        }
    }

    private var selectedMistake: MathNotebookItem? {
        if let sid = selectedId, let found = filteredMistakes.first(where: { $0.id == sid }) {
            return found
        }
        return filteredMistakes.first
    }

    var body: some View {
        VStack(spacing: 14) {
            filterBar

            if controller.isLoadingMistakes && controller.mistakes.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在同步数学错题本…")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredMistakes.isEmpty {
                emptyState
            } else {
                HSplitView {
                    leftMistakeList
                        .frame(minWidth: 280, idealWidth: 336, maxWidth: 410, maxHeight: .infinity)

                    if let mistake = selectedMistake {
                        rightBattleStage(mistake)
                            .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if controller.mistakes.isEmpty {
                controller.refreshMistakes()
            }
            if controller.weakPoints == nil {
                controller.refreshWeakPoints()
            }
            if let m = selectedMistake {
                syncLocalNote(for: m)
            }
        }
        .onChange(of: selectedMistake?.id) { _, _ in
            resetItemLocalState()
            if let m = selectedMistake {
                syncLocalNote(for: m)
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            ForEach(MistakeFilter.allCases, id: \.self) { f in
                Button(f.rawValue) {
                    filter = f
                    selectedId = nil
                }
                .buttonStyle(
                    XiaoyaSecondaryButtonStyle(
                        accent: accent,
                        emphasized: filter == f,
                        compact: true
                    )
                )
            }

            Spacer()

            let wpCount = controller.weakPoints?.totalWeakPointsCount ?? 0
            Button {
                controller.openWeakPointsPicker()
            } label: {
                Label(
                    wpCount > 0 ? "按薄弱点定制练习（\(wpCount)）" : "按薄弱点定制练习",
                    systemImage: "target"
                )
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))

            let dueCount = controller.mistakes.filter(\.isDueNow).count
            Text("到期 \(dueCount) 题 · 共 \(controller.mistakes.count) 题")
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            Button {
                controller.refreshMistakes()
                controller.refreshWeakPoints()
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 12)
    }

    private var leftMistakeList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                ForEach(filteredMistakes) { item in
                    let isSelected = selectedMistake?.id == item.id
                    let hasFigures = (item.figureAssetPaths?.isEmpty == false)
                    Button {
                        selectedId = item.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.displayKnowledgePoint)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                    .foregroundStyle(isSelected ? contrast.onPaper : XiaoyaPalette.secondaryInk)
                                    .lineLimit(1)
                                Spacer()
                                if hasFigures {
                                    Image(systemName: "photo")
                                        .font(XiaoyaType.rounded(13, weight: .medium))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                                Text(item.statusLabel)
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(item.mastery >= 3 ? contrast.onPaper : XiaoyaPalette.statusAmber)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        (item.mastery >= 3 ? accent : XiaoyaPalette.statusAmber).opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                            Text(item.question)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)

                            if !item.source.isEmpty || (item.pageNo ?? 0) > 0 {
                                let pageText = (item.pageNo ?? 0) > 0 ? "第 \(item.pageNo ?? 0) 页" : ""
                                Text("\(item.source) \(pageText) \(item.questionNo ?? "")".trimmingCharacters(in: .whitespaces))
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    .lineLimit(1)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isSelected ? accent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? accent : XiaoyaPalette.hairline, lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 12)
    }

    private func rightBattleStage(_ mistake: MathNotebookItem) -> some View {
        let tips = (mistake.suggestedPitfallTips?.isEmpty == false)
            ? (mistake.suggestedPitfallTips ?? fallbackFeynmanChips)
            : fallbackFeynmanChips

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Step 1: Original Mistake Card (with fine-grained KP, original figures & collapsible old answer)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(mistake.displayKnowledgePoint)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.11), in: Capsule())

                        if let reasons = mistake.reasons, !reasons.isEmpty {
                            ForEach(reasons.prefix(2), id: \.self) { reason in
                                Text(reason)
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Capsule())
                            }
                        }

                        Spacer()

                        if let kpId = mistake.knowledgePointId, !kpId.isEmpty {
                            Button {
                                controller.startWeakPointPack(dimension: "kp", targetKey: kpId, delivery: "screen", count: 6)
                            } label: {
                                Label("练此薄弱点专题", systemImage: "target")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                            .disabled(controller.isCreatingWeakPack)
                        }
                    }

                    // Staged Mastery Stepper Strip
                    masteryStepperRow(mistake.mastery)

                    if let savedNote = mistake.pitfallNote, !savedNote.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text("你上次留下的防坑提醒：\(savedNote)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaPalette.statusAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Text(mistake.question)
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    // Original Question Figures (solves table/diagram/geometry review blindspot)
                    if let figPaths = mistake.figureAssetPaths, !figPaths.isEmpty {
                        MathAssetImageGallery(
                            controller: controller,
                            paths: figPaths,
                            caption: "原题配图（点击放大查看清晰原图）",
                            accent: accent
                        )
                    }

                    // Collapsible previous handwritten wrong answer comparison
                    let hasWrongInfo = (mistake.myAnswer?.isEmpty == false) || (mistake.answerShotAssetPath?.isEmpty == false)
                    if hasWrongInfo {
                        Button {
                            revealOldWrong.toggle()
                        } label: {
                            Label(
                                revealOldWrong ? "收起当时错答对比" : "看看我当时是怎么写错的",
                                systemImage: revealOldWrong ? "eye.slash" : "clock.arrow.circlepath"
                            )
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                        if revealOldWrong {
                            VStack(alignment: .leading, spacing: 8) {
                                if let wrongAns = mistake.myAnswer, !wrongAns.isEmpty {
                                    Text("当时写成了：\(wrongAns)")
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.statusCoral)
                                }
                                if let shot = mistake.answerShotAssetPath, !shot.isEmpty {
                                    MathAssetImageGallery(
                                        controller: controller,
                                        paths: [shot],
                                        caption: "当时手写错答截图",
                                        accent: accent
                                    )
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(XiaoyaPalette.statusCoral.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    // Action row
                    HStack(spacing: 10) {
                        if let onOpenSocraticTutor {
                            Button {
                                let ctx = ExamCompanionQuestionContext(
                                    sheetId: UUID(),
                                    sheetTitle: mistake.source.isEmpty ? "数学错题本" : mistake.source,
                                    questionId: mistake.id,
                                    displayNumber: mistake.questionNo?.isEmpty == false ? "第 \(mistake.questionNo!) 题" : "这道错题",
                                    questionKindName: mistake.displayKnowledgePoint,
                                    stem: mistake.question,
                                    options: [],
                                    passageContent: nil,
                                    gradingStatus: .wrong,
                                    handwrittenText: mistake.myAnswer,
                                    teacherSolutionNotes: mistake.solution,
                                    teacherAnswerSummary: mistake.answer,
                                    normalizedBox: nil
                                )
                                onOpenSocraticTutor(ctx)
                            } label: {
                                Label("请小芽苏格拉底讲一讲", systemImage: "sparkles")
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        }

                        if let sid = mistake.mappedSkillId, !sid.isEmpty {
                            Button {
                                controller.startSession(mode: .skillDrill, skillId: sid, count: 6, scaffoldLevel: 1)
                            } label: {
                                Label("拆解计算步骤", systemImage: "puzzlepiece.extension")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }

                        Button {
                            revealSolution.toggle()
                        } label: {
                            Label(revealSolution ? "收起参考解析" : "看参考解析", systemImage: revealSolution ? "eye.slash" : "eye")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                        Button {
                            variantInput = ""
                            variantChecked = false
                            variantPassed = false
                            controller.generateVariant(for: mistake.id)
                        } label: {
                            if controller.isLoadingVariant {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("正在出变式并验算…")
                                }
                            } else {
                                Label("出同款变式验真", systemImage: "wand.and.stars")
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(controller.isLoadingVariant)
                    }

                    if revealSolution {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("参考答案：\(mistake.answer)")
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(contrast.onPaper)
                            if let sol = mistake.solution, !sol.isEmpty, sol != mistake.answer {
                                Text(sol)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let solFigs = mistake.solutionFigureAssetPaths, !solFigs.isEmpty {
                                MathAssetImageGallery(
                                    controller: controller,
                                    paths: solFigs,
                                    caption: "参考解答图（点击可放大）",
                                    accent: accent
                                )
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 18)

                // Step 2: Python-Verified Variant Card
                if let variant = controller.activeVariant, variant.mistakeId == mistake.id {
                    variantVerificationCard(variant)
                }

                // Step 3: Dynamic Feynman Pitfall Note & Honest Staged Mastery Progression
                VStack(alignment: .leading, spacing: 12) {
                    Text("小老师费曼防坑备忘（点选或自写，下次复习自动提醒你）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], spacing: 8) {
                        ForEach(tips, id: \.self) { chip in
                            let chosen = pitfallNoteText == chip
                            Button {
                                pitfallNoteText = chosen ? "" : chip
                            } label: {
                                Text(chip)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(chosen ? contrast.onPaper : XiaoyaPalette.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(
                                        chosen ? accent.opacity(0.12) : XiaoyaPalette.subtleSurface,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(chosen ? accent : XiaoyaPalette.hairline, lineWidth: 1.2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    TextField("写一句属于自己的防坑口诀，会永久保存在这道题里…", text: $pitfallNoteText)
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))

                    Divider().overlay(XiaoyaPalette.hairline)

                    stagedReviewControls(mistake)
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
            }
            .padding(.bottom, 16)
        }
    }

    private func masteryStepperRow(_ mastery: Int) -> some View {
        let stages = [
            (0, "Lv.0 待重做"),
            (1, "Lv.1 初过关 (+2天)"),
            (2, "Lv.2 变式过关 (+7天)"),
            (3, "Lv.3 彻底消灭"),
        ]
        return HStack(spacing: 8) {
            ForEach(stages, id: \.0) { level, title in
                let reached = mastery >= level
                HStack(spacing: 5) {
                    Circle()
                        .fill(reached ? accent : XiaoyaPalette.strongHairline)
                        .frame(width: 8, height: 8)
                    Text(title)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: reached ? .bold : .medium))
                        .foregroundStyle(reached ? contrast.onPaper : XiaoyaPalette.tertiaryInk)
                }
                if level < 3 {
                    Rectangle()
                        .fill(mastery > level ? accent.opacity(0.6) : XiaoyaPalette.hairline)
                        .frame(height: 1.5)
                        .frame(maxWidth: 28)
                }
            }
            Spacer()
        }
    }

    private func stagedReviewControls(_ mistake: MathNotebookItem) -> some View {
        let trimmedNote = pitfallNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteArg: String? = trimmedNote.isEmpty ? nil : trimmedNote

        return VStack(alignment: .leading, spacing: 8) {
            if !variantPassed && mistake.mastery >= 1 && mistake.mastery < 3 {
                Text("防假掌握提示：当前已在 Lv.\(mistake.mastery)，先点击上方「出同款变式验真」并独立做对，即可继续升级直到彻底消灭！")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
            }

            HStack(spacing: 10) {
                if variantPassed {
                    let nextTitle = mistake.mastery >= 2
                        ? "跨日终检通过 · 彻底消灭"
                        : "变式已过关 · 升至 Lv.\(min(3, mistake.mastery + 1))"
                    Button {
                        controller.reviewMistake(
                            mistake,
                            result: "good",
                            variantPassed: true,
                            originalSolved: true,
                            pitfallNote: noteArg
                        )
                    } label: {
                        Label(nextTitle, systemImage: "checkmark.seal.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(controller.isSubmitting)
                } else if mistake.mastery == 0 {
                    Button {
                        controller.reviewMistake(
                            mistake,
                            result: "good",
                            variantPassed: false,
                            originalSolved: true,
                            pitfallNote: noteArg
                        )
                    } label: {
                        Label("已弄懂 · 记为 Lv.1 初过关（+2天复查）", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(controller.isSubmitting)
                } else if mistake.mastery < 3 {
                    Button {
                        variantInput = ""
                        variantChecked = false
                        variantPassed = false
                        controller.generateVariant(for: mistake.id)
                    } label: {
                        Label("先做同款变式验真升级", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(controller.isLoadingVariant)
                }

                Button("还有点模糊") {
                    controller.reviewMistake(mistake, result: "fuzzy", pitfallNote: noteArg)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                .disabled(controller.isSubmitting)

                Button("明天再练") {
                    controller.reviewMistake(mistake, result: "again", pitfallNote: noteArg)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                .disabled(controller.isSubmitting)

                Spacer()
            }
        }
    }

    private func variantVerificationCard(_ variant: MathVerifiedVariantResponse) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("举一反三 · 同款变式验真", systemImage: "wand.and.stars")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(contrast.onPaper)
                Spacer()
                Text(variant.source == "ai_verified" ? "AI 出题 · Python 验算通过" : "规则确定性变式")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.11), in: Capsule())
            }

            Text(variant.stem)
                .font(XiaoyaType.rounded(19, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
                .fixedSize(horizontal: false, vertical: true)

            Text(variant.trapReminder)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                .foregroundStyle(XiaoyaPalette.statusAmber)

            HStack(spacing: 10) {
                Text("你的答案：")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                TextField("填得数", text: Binding(
                    get: { variantInput },
                    set: { variantInput = MathScaffoldHelpers.sanitizeDigits($0) }
                ))
                .textFieldStyle(.plain)
                .font(XiaoyaType.mono(22, weight: .bold))
                .multilineTextAlignment(.center)
                .frame(width: 112)
                .padding(.vertical, 8)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.6))
                .focused($isVariantFocused)
                .onSubmit { checkVariant(variant) }

                Button("检验答案") {
                    checkVariant(variant)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                .disabled(variantInput.isEmpty)
            }

            if variantChecked {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: variantPassed ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(variantPassed ? contrast.onPaper : XiaoyaPalette.statusCoral)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(variantPassed ? "太厉害了！同款变式一次做对，可以点击下方升级掌握度！" : "差一点！变式正解是 \(variant.expectedAnswer)")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text(variant.solution)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (variantPassed ? accent : XiaoyaPalette.statusAmber).opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18, borderColor: accent.opacity(0.32))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.shield.fill")
                .font(XiaoyaType.rounded(36, weight: .semibold))
                .foregroundStyle(contrast.onPaper)
            Text("当前筛选下没有待消灭的数学错题")
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
            Text("在小芽作业台批改试卷，或在家长后台记录错题后，都会自动按薄弱知识点聚类并生成定制练习。")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Button {
                controller.openWeakPointsPicker()
            } label: {
                Label("查看薄弱点定制练习", systemImage: "target")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private func checkVariant(_ variant: MathVerifiedVariantResponse) {
        variantChecked = true
        variantPassed = MathScaffoldHelpers.answersMatch(variantInput, expected: variant.expectedAnswer)
    }

    private func syncLocalNote(for mistake: MathNotebookItem) {
        pitfallNoteText = mistake.pitfallNote ?? ""
    }

    private func resetItemLocalState() {
        revealSolution = false
        revealOldWrong = false
        variantInput = ""
        variantChecked = false
        variantPassed = false
    }
}
