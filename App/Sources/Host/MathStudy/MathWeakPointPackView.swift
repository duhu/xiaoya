import ExamCropKit
import SwiftUI
import XiaoyaCore
import XiaoyaUI

/// Interactive 3-Stage Weak-Point Targeted Mastery Pack runner:
/// Stage 1: Retest original mistakes (with hidden previous wrong answer & full original figures)
/// Stage 2: Fresh unpracticed same-KP questions from local workbook bank
/// Stage 3: Python-AST-verified / deterministic variants
/// Finishes with anti-fake-mastery staged progression & persisted pitfall note.
@MainActor
struct MathWeakPointPackView: View {
    @ObservedObject var controller: MathStudyController
    let pack: MathWeakPackResponse
    let accent: Color
    let onOpenSocraticTutor: ((ExamCompanionQuestionContext) -> Void)?

    @State private var currentIndex: Int = 0
    @State private var numericInput: String = ""
    @State private var isChecked: Bool = false
    @State private var currentPassed: Bool = false
    @State private var showSolution: Bool = false
    @State private var showOldWrong: Bool = false
    @State private var recorded: [MathWeakPackSubmitItem] = []
    @State private var pitfallNote: String = ""
    @FocusState private var isAnswerFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var items: [MathWeakPackItem] { pack.items ?? [] }

    private var currentItem: MathWeakPackItem? {
        guard currentIndex >= 0, currentIndex < items.count else { return nil }
        return items[currentIndex]
    }

    var body: some View {
        if let report = controller.activeWeakPackReport {
            completionReportView(report)
        } else if let item = currentItem {
            activeQuestionView(item)
                .onAppear {
                    if pitfallNote.isEmpty, let saved = pack.savedPitfallNote {
                        pitfallNote = saved
                    }
                    if item.checkable {
                        isAnswerFocused = true
                    }
                }
        } else {
            VStack(spacing: 12) {
                Text("当前薄弱点练习包为空")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                Button("返回小芽数学") {
                    controller.exitPractice()
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func activeQuestionView(_ item: MathWeakPackItem) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Header & 3-stage progress bar
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Text(pack.targetName)
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)

                        Text("第 \(currentIndex + 1) / \(items.count) 题")
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())

                        Spacer()

                        if let sid = pack.mappedSkillId, !sid.isEmpty {
                            Button {
                                controller.startSession(mode: .skillDrill, skillId: sid, count: 6, scaffoldLevel: 1)
                            } label: {
                                Label("先做过程拆解脚手架", systemImage: "puzzlepiece.extension")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }

                    // Progress dots
                    HStack(spacing: 6) {
                        ForEach(0 ..< items.count, id: \.self) { idx in
                            let done = idx < recorded.count
                            let passed = done ? recorded[idx].selfPassed : false
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(
                                    done
                                        ? (passed ? accent : XiaoyaPalette.statusCoral)
                                        : (idx == currentIndex ? accent.opacity(0.45) : XiaoyaPalette.strongHairline)
                                )
                                .frame(height: 7)
                        }
                    }

                    if let saved = pack.savedPitfallNote, !saved.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text("你上次给自己的防坑提醒：\(saved)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaPalette.statusAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 16)

                // Question Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text(item.stageLabel)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())

                        Text(item.sourceLabel)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)

                        Spacer()

                        if let onOpenSocraticTutor {
                            Button {
                                let ctx = ExamCompanionQuestionContext(
                                    sheetId: UUID(),
                                    sheetTitle: pack.targetName,
                                    questionId: item.sourceQuestionId ?? item.sourceMistakeId ?? item.id,
                                    displayNumber: "第 \(currentIndex + 1) 题",
                                    questionKindName: pack.targetName,
                                    stem: item.stem,
                                    options: item.options ?? [],
                                    passageContent: nil,
                                    gradingStatus: .wrong,
                                    handwrittenText: item.previousWrongAnswer,
                                    teacherSolutionNotes: item.solution,
                                    teacherAnswerSummary: item.expectedAnswer,
                                    normalizedBox: nil
                                )
                                onOpenSocraticTutor(ctx)
                            } label: {
                                Label("请小芽苏格拉底讲一讲", systemImage: "sparkles")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }

                    Text(item.stem)
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    if let figPaths = item.figureAssetPaths, !figPaths.isEmpty {
                        MathAssetImageGallery(
                            controller: controller,
                            paths: figPaths,
                            caption: "原题配图（点击可放大）",
                            accent: accent
                        )
                    }

                    if !item.trapReminder.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "lightbulb.fill")
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text(item.trapReminder)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }

                    Divider().overlay(XiaoyaPalette.hairline)

                    // Answer Area
                    if item.checkable {
                        checkableAnswerSection(item)
                    } else {
                        openEndedAnswerSection(item)
                    }

                    // Solution + Old Wrong Comparison (after check or reveal)
                    if isChecked || showSolution {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                if isChecked {
                                    Image(systemName: currentPassed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .foregroundStyle(currentPassed ? contrast.onPaper : XiaoyaPalette.statusCoral)
                                    Text(currentPassed ? "太棒了！这道题独立过关！" : "差一点！对照解析看清卡壳步骤：")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                } else {
                                    Text("参考解析")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                }
                            }

                            if !item.expectedAnswer.isEmpty {
                                Text("参考答案：\(item.expectedAnswer)")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                    .foregroundStyle(contrast.onPaper)
                            }
                            if !item.solution.isEmpty && item.solution != item.expectedAnswer {
                                Text(item.solution)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if let solFigs = item.solutionFigureAssetPaths, !solFigs.isEmpty {
                                MathAssetImageGallery(
                                    controller: controller,
                                    paths: solFigs,
                                    caption: "参考解答图（点击可放大）",
                                    accent: accent
                                )
                            }

                            if let oldWrong = item.previousWrongAnswer, !oldWrong.isEmpty || item.answerShotAssetPath != nil {
                                Button {
                                    showOldWrong.toggle()
                                } label: {
                                    Label(
                                        showOldWrong ? "收起上次错答对比" : "看看上次是怎么写错的",
                                        systemImage: showOldWrong ? "eye.slash" : "eye"
                                    )
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                                if showOldWrong {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if !oldWrong.isEmpty {
                                            Text("上次写成了：\(oldWrong)")
                                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                                .foregroundStyle(XiaoyaPalette.statusCoral)
                                        }
                                        if let shot = item.answerShotAssetPath, !shot.isEmpty {
                                            MathAssetImageGallery(
                                                controller: controller,
                                                paths: [shot],
                                                caption: "当时手写错答截图",
                                                accent: accent
                                            )
                                        }
                                    }
                                    .padding(10)
                                    .background(XiaoyaPalette.statusCoral.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // On last item after checking: let child save a pitfall reminder before submitting
                    if isChecked && currentIndex == items.count - 1 {
                        pitfallNotePicker
                    }

                    if isChecked {
                        HStack {
                            Spacer()
                            Button {
                                advanceOrSubmit(item)
                            } label: {
                                if controller.isSubmitting {
                                    HStack(spacing: 6) {
                                        ProgressView().controlSize(.small)
                                        Text("正在结算过关进度…")
                                    }
                                } else {
                                    Label(
                                        currentIndex + 1 < items.count ? "下一题" : "提交并结算过关进度",
                                        systemImage: currentIndex + 1 < items.count ? "arrow.right" : "checkmark.seal.fill"
                                    )
                                }
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                            .disabled(controller.isSubmitting)
                        }
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }
            .padding(.bottom, 20)
        }
    }

    private func checkableAnswerSection(_ item: MathWeakPackItem) -> some View {
        HStack(spacing: 12) {
            Text("你的答案：")
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)

            TextField("先在草稿纸算好再填", text: Binding(
                get: { numericInput },
                set: { numericInput = MathScaffoldHelpers.sanitizeDigits($0) }
            ))
            .textFieldStyle(.plain)
            .font(XiaoyaType.mono(22, weight: .bold))
            .multilineTextAlignment(.center)
            .frame(width: 140)
            .padding(.vertical, 9)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.6))
            .focused($isAnswerFocused)
            .disabled(isChecked)
            .onSubmit {
                if !isChecked && !numericInput.isEmpty {
                    checkNumeric(item)
                }
            }

            if !isChecked {
                Button("提交检验") {
                    checkNumeric(item)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(numericInput.isEmpty)
            }
        }
    }

    private func openEndedAnswerSection(_ item: MathWeakPackItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("这道题含多问或图文步骤，请先在草稿纸独立写出完整算式与答案，再点击核对解析：")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            HStack(spacing: 10) {
                if !showSolution && !isChecked {
                    Button {
                        showSolution = true
                    } label: {
                        Label("算好了，核对参考解析", systemImage: "eye")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                } else if !isChecked {
                    Button {
                        currentPassed = true
                        isChecked = true
                    } label: {
                        Label("我独立算对了", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))

                    Button {
                        currentPassed = false
                        isChecked = true
                    } label: {
                        Label("有卡壳 / 算错了", systemImage: "xmark.circle")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                }
            }
        }
    }

    private var pitfallNotePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("记一句本专题防坑备忘（下次练这个薄弱点时自动提醒你）")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            if let tips = pack.suggestedTips, !tips.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8)], spacing: 8) {
                    ForEach(tips, id: \.self) { tip in
                        let selected = pitfallNote == tip
                        Button {
                            pitfallNote = tip
                        } label: {
                            Text(tip)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(selected ? contrast.onPaper : XiaoyaPalette.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    selected ? accent.opacity(0.12) : XiaoyaPalette.subtleSurface,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? accent : XiaoyaPalette.hairline, lineWidth: 1.2)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            TextField("也可以自己写一句防坑口诀…", text: $pitfallNote)
                .textFieldStyle(.plain)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
        .padding(14)
        .background(XiaoyaPalette.subtleSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func completionReportView(_ report: MathWeakPackSubmitResponse) -> some View {
        let pct = Int((report.accuracy * 100).rounded())
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("薄弱点专题过关报告")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                .foregroundStyle(contrast.onPaper)
                            Text(report.targetName)
                                .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(report.passedCount) / \(report.totalCount) 题过关")
                                .font(XiaoyaType.rounded(22, weight: .bold))
                                .foregroundStyle(pct >= 80 ? contrast.onPaper : XiaoyaPalette.statusAmber)
                            Text("正确率 \(pct)%")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }

                    if !report.cardsAwarded.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text("已获得守护兽卡进度：\(report.cardsAwarded.map(\.name).joined(separator: "、"))")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)

                if !report.advancedMistakes.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("原错题掌握度变化（分级真过关）")
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)

                        ForEach(report.advancedMistakes) { adv in
                            HStack(spacing: 10) {
                                Image(systemName: adv.newMastery > adv.previousMastery ? "arrow.up.circle.fill" : "exclamationmark.circle.fill")
                                    .foregroundStyle(adv.newMastery > adv.previousMastery ? contrast.onPaper : XiaoyaPalette.statusCoral)
                                Text("Lv.\(adv.previousMastery) → Lv.\(adv.newMastery)")
                                    .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text(adv.message)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                Spacer()
                            }
                            .padding(12)
                            .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
                }

                // Detailed items
                VStack(alignment: .leading, spacing: 8) {
                    Text("逐题过关明细")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    ForEach(report.items) { gi in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: gi.isPassed ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(gi.isPassed ? contrast.onPaper : XiaoyaPalette.statusCoral)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(gi.stageLabel) · \(gi.sourceLabel)")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                Text(gi.stem)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Text("正解：\(gi.expectedAnswer)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(contrast.onPaper)
                        }
                        .padding(12)
                        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 18)

                // Next action bar
                HStack(spacing: 10) {
                    if let sid = report.mappedSkillId, !sid.isEmpty {
                        Button {
                            controller.startSession(mode: .skillDrill, skillId: sid, count: 6, scaffoldLevel: 1)
                        } label: {
                            Label("去过程拆解营补步骤", systemImage: "puzzlepiece.extension")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))

                        Button {
                            controller.startWeakPointPack(dimension: "kp", targetKey: report.targetKey, delivery: "paper", count: 12)
                        } label: {
                            Label("打印本专题 A4 计算单", systemImage: "printer")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    }

                    Button {
                        controller.exitPractice()
                        controller.openWeakPointsPicker()
                    } label: {
                        Label("再挑一个薄弱点", systemImage: "target")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                    Spacer()

                    Button("完成返回") {
                        controller.exitPractice()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            }
            .padding(.bottom, 20)
        }
    }

    private func checkNumeric(_ item: MathWeakPackItem) {
        let expected = item.checkableAnswer ?? item.expectedAnswer
        currentPassed = MathScaffoldHelpers.answersMatch(numericInput, expected: expected)
        isChecked = true
        showSolution = true
    }

    private func advanceOrSubmit(_ item: MathWeakPackItem) {
        let entry = MathWeakPackSubmitItem(
            itemId: item.id,
            childAnswer: item.checkable ? numericInput : (currentPassed ? item.expectedAnswer : ""),
            selfPassed: currentPassed
        )
        let updated = recorded + [entry]
        recorded = updated
        if currentIndex + 1 < items.count {
            currentIndex += 1
            numericInput = ""
            isChecked = false
            currentPassed = false
            showSolution = false
            showOldWrong = false
            if items[currentIndex].checkable {
                isAnswerFocused = true
            }
        } else if let packId = pack.packId {
            let trimmedNote = pitfallNote.trimmingCharacters(in: .whitespacesAndNewlines)
            controller.submitWeakPointPack(
                packId: packId,
                results: updated,
                pitfallNote: trimmedNote.isEmpty ? nil : trimmedNote
            )
        }
    }
}
