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
    @State private var variantInput: String = ""
    @State private var variantChecked: Bool = false
    @State private var variantPassed: Bool = false
    @State private var selectedFeynmanNote: String?
    @FocusState private var isVariantFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    private enum MistakeFilter: String, CaseIterable {
        case due = "今日待灭"
        case active = "全部未掌握"
        case mastered = "已掌握"
        case all = "全部"
    }

    private let feynmanChips: [String] = [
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
                        .frame(minWidth: 280, idealWidth: 330, maxWidth: 400, maxHeight: .infinity)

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
        }
        .onChange(of: selectedMistake?.id) { _, _ in
            resetItemLocalState()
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

            let dueCount = controller.mistakes.filter(\.isDueNow).count
            Text("到期 \(dueCount) 题 · 共 \(controller.mistakes.count) 题")
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            Button {
                controller.refreshMistakes()
            } label: {
                Label("刷新错题", systemImage: "arrow.clockwise")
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
                    Button {
                        selectedId = item.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.topic.isEmpty ? "数学错题" : item.topic)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                    .foregroundStyle(isSelected ? contrast.onPaper : XiaoyaPalette.secondaryInk)
                                    .lineLimit(1)
                                Spacer()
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
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Step 1: Original Mistake Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text(mistake.topic.isEmpty ? "原题复盘" : mistake.topic)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.11), in: Capsule())

                        if let reasons = mistake.reasons, !reasons.isEmpty {
                            ForEach(reasons.prefix(3), id: \.self) { reason in
                                Text(reason)
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Capsule())
                            }
                        }
                        Spacer()
                    }

                    Text(mistake.question)
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    if let wrongAns = mistake.myAnswer, !wrongAns.isEmpty {
                        Text("当时写成了：\(wrongAns)")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    }

                    HStack(spacing: 10) {
                        if let onOpenSocraticTutor {
                            Button {
                                let ctx = ExamCompanionQuestionContext(
                                    sheetId: UUID(),
                                    sheetTitle: mistake.source.isEmpty ? "数学错题本" : mistake.source,
                                    questionId: mistake.id,
                                    displayNumber: mistake.questionNo?.isEmpty == false ? "第 \(mistake.questionNo!) 题" : "这道错题",
                                    questionKindName: mistake.topic.isEmpty ? "数学错题" : mistake.topic,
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
                        VStack(alignment: .leading, spacing: 6) {
                            Text("参考答案：\(mistake.answer)")
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(contrast.onPaper)
                            if let sol = mistake.solution, !sol.isEmpty, sol != mistake.answer {
                                Text(sol)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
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

                // Step 3: Feynman Pitfall Summary & Mastery Stamp
                VStack(alignment: .leading, spacing: 12) {
                    Text("小老师费曼总结：点一句记住这道题的防坑口诀")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                        ForEach(feynmanChips, id: \.self) { chip in
                            let chosen = selectedFeynmanNote == chip
                            Button {
                                selectedFeynmanNote = chosen ? nil : chip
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

                    Divider().overlay(XiaoyaPalette.hairline)

                    HStack(spacing: 10) {
                        Button {
                            controller.reviewMistake(mistake, result: "good")
                        } label: {
                            Label(variantPassed ? "变式已过关 · 彻底消灭" : "彻底掌握（消灭错题）", systemImage: "checkmark.seal.fill")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(controller.isSubmitting)

                        Button("还有点模糊") {
                            controller.reviewMistake(mistake, result: "fuzzy")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                        .disabled(controller.isSubmitting)

                        Button("明天再练") {
                            controller.reviewMistake(mistake, result: "again")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        .disabled(controller.isSubmitting)

                        Spacer()
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
            }
            .padding(.bottom, 16)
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
                        Text(variantPassed ? "太厉害了！同款变式一次做对，说明真的懂了！" : "差一点！变式正解是 \(variant.expectedAnswer)")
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
            Text("在小芽作业台批改试卷，或在家长后台记录错题后，都会自动同步到这里进行变式验真与苏格拉底讲题。")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private func checkVariant(_ variant: MathVerifiedVariantResponse) {
        variantChecked = true
        variantPassed = MathScaffoldHelpers.answersMatch(variantInput, expected: variant.expectedAnswer)
    }

    private func resetItemLocalState() {
        revealSolution = false
        variantInput = ""
        variantChecked = false
        variantPassed = false
        selectedFeynmanNote = nil
    }
}
