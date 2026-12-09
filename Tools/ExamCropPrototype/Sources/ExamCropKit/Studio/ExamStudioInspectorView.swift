import AppKit
import CoreGraphics
import SwiftUI

/// Right Workspace Panel for v1 (`切题与批改`).
/// Cleanly separated from `ExamStudioStageView` so future modules (e.g., AI tutor / finger-reading /
/// circle-to-ask) can swap into this right-hand slot without modifying the Desk Stage.
public struct ExamStudioInspectorView: View {
    @ObservedObject var coordinator: ExamStudioCoordinator
    let onOpenPrintPreview: () -> Void
    let onAskCompanionForQuestion: ((ExamStudioSheet, ExamExtractedQuestion, ExamExtractedPassage?) -> Void)?

    private static let figureImageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    @State private var editStemBuffer: String = ""
    @State private var editOptionsBuffer: String = ""

    public init(
        coordinator: ExamStudioCoordinator,
        onOpenPrintPreview: @escaping () -> Void,
        onAskCompanionForQuestion: ((ExamStudioSheet, ExamExtractedQuestion, ExamExtractedPassage?) -> Void)? = nil
    ) {
        self.coordinator = coordinator
        self.onOpenPrintPreview = onOpenPrintPreview
        self.onAskCompanionForQuestion = onAskCompanionForQuestion
    }

    public var body: some View {
        VStack(spacing: 0) {
            inspectorHeader
            Divider()
                .overlay(XiaoyaStudioPalette.sageBorder.opacity(0.6))

            if let sheet = coordinator.activeSheet {
                sheetContent(sheet)
            } else {
                emptyWorkbenchGuide
            }
        }
        .background(XiaoyaStudioPalette.cardSurface)
    }

    // MARK: - Header

    private var inspectorHeader: some View {
        HStack(spacing: 10) {
            if let sheet = coordinator.activeSheet {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(sheet.title)
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                            .lineLimit(1)
                        if let subj = sheet.extractedDoc?.subjectName, !subj.isEmpty {
                            Text(subj)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(XiaoyaStudioPalette.forestLight, in: Capsule())
                        }
                    }
                    if let doc = sheet.extractedDoc {
                        let wrongCount = doc.questions.filter { $0.gradingStatus == .wrong }.count
                        Text("共 \(doc.questions.count) 题 · 已选 \(doc.questions.filter(\.isIncluded).count) 题打印\(wrongCount > 0 ? " · 错题 \(wrongCount)" : "")")
                            .font(.caption2)
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(XiaoyaStudioPalette.forestLight)
                            .frame(width: 34, height: 34)
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("作业批改与整理")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                        Text("拍照自动切题 · 按需批改 · 排版打印")
                            .font(.caption2)
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    }
                }
            }

            Spacer()

            if let sheet = coordinator.activeSheet {
                HStack(spacing: 4) {
                    ForEach(ExamStudioQuestionFilter.allCases) { f in
                        Button(f.rawValue) {
                            coordinator.questionFilter = f
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(XiaoyaStudioChipButtonStyle(isSelected: coordinator.questionFilter == f))
                    }
                }

                if coordinator.isMarkReady {
                    Button {
                        coordinator.retryRecognition(for: sheet.id, fullPageGrade: true)
                    } label: {
                        Label("整页批改", systemImage: "checkmark.seal")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle())
                    .disabled(sheet.status.isBusy)
                }

                Menu {
                    Button("重新智能切题", systemImage: "scissors") {
                        coordinator.retryRecognition(for: sheet.id, fullPageGrade: false)
                    }
                    if coordinator.isMarkReady {
                        Button("整页批改与解析", systemImage: "checkmark.seal") {
                            coordinator.retryRecognition(for: sheet.id, fullPageGrade: true)
                        }
                    }
                    Divider()
                    Button("查看本页原图", systemImage: "doc.viewfinder") {
                        coordinator.stageMode = .inspectSheet(sheet.id)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline)
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(sheet.status.isBusy)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Sheet Questions List

    @ViewBuilder
    private func sheetContent(_ sheet: ExamStudioSheet) -> some View {
        switch sheet.status {
        case .idle:
            VStack(spacing: 12) {
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 32))
                    .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                Text("试卷已载入，尚未切题批改")
                    .font(.headline)
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                Text("在「伴读答疑」传图不会自动消耗切题/批改额度，现在可以按需开始识别。")
                    .font(.caption)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                HStack(spacing: 10) {
                    Button("开始智能切题") {
                        coordinator.retryRecognition(for: sheet.id, fullPageGrade: false)
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle(compact: false))
                    if coordinator.isMarkReady {
                        Button("整页批改与解析") {
                            coordinator.retryRecognition(for: sheet.id, fullPageGrade: true)
                        }
                        .buttonStyle(XiaoyaStudioChipButtonStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

        case .queued, .cutting, .grading:
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(sheet.status == .grading ? "正在逐题批改并生成解析…" : (sheet.status == .queued ? "已在后台队列等待切题…" : "正在去畸变、逐题切分与提取配图…"))
                    .font(.subheadline.weight(.medium))
                Text("您可以继续在左侧拍摄下一页，当前页识别完成后会自动存入题库。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)
                Text("识别未能完成")
                    .font(.headline)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
                Button("重新识别本页") {
                    coordinator.retryRecognition(for: sheet.id, fullPageGrade: false)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)

        case .ready:
            if let doc = sheet.extractedDoc, !doc.questions.isEmpty {
                let filtered = filteredQuestions(in: doc)
                let passageMap = Dictionary(doc.passages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.title2)
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary.opacity(0.6))
                        Text("当前筛选条件下暂无题目")
                            .font(.subheadline)
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        Button("显示全部题目") {
                            coordinator.questionFilter = .all
                        }
                        .buttonStyle(XiaoyaStudioChipButtonStyle())
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, question in
                                    questionCard(
                                        sheet: sheet,
                                        question: question,
                                        fallbackIndex: idx + 1,
                                        passage: question.passageId.flatMap { passageMap[$0] }
                                    )
                                    .id(question.id)
                                }
                            }
                            .padding(16)
                        }
                        .onChange(of: coordinator.selectedQuestionId) { _, newId in
                            guard let newId else { return }
                            withAnimation(XiaoyaStudioMotion.micro) {
                                scrollProxy.scrollTo(newId, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text(sheet.regions.isEmpty ? "本页尚未提取到结构化题目" : "已离线切出 \(sheet.regions.count) 个原图题框")
                        .font(.subheadline.weight(.medium))
                    Text("配置识别服务后可自动提取纯净电子题干、清洗配图并存入题库。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("查看本页原图") {
                        coordinator.stageMode = .inspectSheet(sheet.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            }
        }
    }

    // MARK: - Question Card

    private func questionCard(
        sheet: ExamStudioSheet,
        question: ExamExtractedQuestion,
        fallbackIndex: Int,
        passage: ExamExtractedPassage?
    ) -> some View {
        let isSelected = coordinator.selectedQuestionId == question.id
        let isEditing = coordinator.editingQuestionId == question.id
        let isGrading = sheet.gradingQuestionIds.contains(question.id)
        let structured = question.resolvedStructured(passage: passage)
        let figureImages = croppedFigureImages(for: question, sheetId: sheet.id, from: sheet.page)
        let hasSolution = (question.solution?.isEmpty == false) || (question.answerSummary?.isEmpty == false)
        let isExpanded = coordinator.expandedSolutionIds.contains(question.id)

        return VStack(alignment: .leading, spacing: 9) {
            // Card header row
            HStack(spacing: 7) {
                Button {
                    coordinator.toggleQuestionIncluded(sheetId: sheet.id, questionId: question.id)
                } label: {
                    Image(systemName: question.isIncluded ? "checkmark.square.fill" : "square")
                        .foregroundStyle(question.isIncluded ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .help("勾选加入 A4 错题重做卷")

                Text("第 \(question.number.isEmpty ? "\(fallbackIndex)" : question.number) 题")
                    .font(.subheadline.weight(.bold))

                Text(structured.questionKind.displayName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                if let status = question.gradingStatus {
                    gradingPill(status)
                }

                Spacer()

                // Quick manual mark wrong / right
                HStack(spacing: 4) {
                    Button {
                        coordinator.setManualGrading(sheetId: sheet.id, questionId: question.id, status: .wrong)
                    } label: {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(question.gradingStatus == .wrong ? .red : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("标记为错题")

                    Button {
                        coordinator.setManualGrading(sheetId: sheet.id, questionId: question.id, status: .correct)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(question.gradingStatus == .correct ? .green : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("标记为已掌握/正确")
                }

                // One-click handoff to guided Socratic tutoring for this specific extracted question
                if let onAskCompanionForQuestion {
                    let isWrong = question.gradingStatus == .wrong
                    Button {
                        onAskCompanionForQuestion(sheet, question, passage)
                    } label: {
                        Label(isWrong ? "引导订正" : "问小芽", systemImage: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle(
                        accent: isWrong ? XiaoyaStudioPalette.coralRed : XiaoyaStudioPalette.forestAccent,
                        compact: true
                    ))
                    .help(isWrong ? "带着这道错题和诊断上下文，让小芽引导孩子自己订正" : "带着这道题的题干与原图进入引导式伴读")
                }

                // Single-question on-demand AI grade/solution
                if coordinator.isMarkReady {
                    Button {
                        coordinator.gradeSingleQuestion(sheetId: sheet.id, questionId: question.id)
                    } label: {
                        if isGrading {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini)
                                Text("批改中")
                                    .font(.caption2)
                            }
                        } else {
                            Label(hasSolution ? "重批" : "批改/解析", systemImage: "checkmark.seal")
                                .font(.caption2.weight(.medium))
                        }
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle())
                    .disabled(isGrading)
                }

                Button {
                    if isEditing {
                        coordinator.editingQuestionId = nil
                    } else {
                        editStemBuffer = question.stem
                        editOptionsBuffer = question.options.joined(separator: "\n")
                        coordinator.editingQuestionId = question.id
                    }
                } label: {
                    Image(systemName: isEditing ? "xmark" : "pencil")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help(isEditing ? "取消编辑" : "编辑题干")
            }

            // Body: Inline editor OR unified structured stem view
            if isEditing {
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $editStemBuffer)
                        .font(.system(size: 12.5))
                        .frame(minHeight: 84, maxHeight: 160)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                    if !question.options.isEmpty || !editOptionsBuffer.isEmpty {
                        Text("选项（每行一项）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $editOptionsBuffer)
                            .font(.system(size: 12))
                            .frame(minHeight: 54, maxHeight: 96)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                    }
                    HStack {
                        Spacer()
                        Button("取消") {
                            coordinator.editingQuestionId = nil
                        }
                        .controlSize(.small)
                        Button("保存修改") {
                            let opts = editOptionsBuffer
                                .components(separatedBy: .newlines)
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                            coordinator.updateQuestionStem(sheetId: sheet.id, questionId: question.id, newStem: editStemBuffer, newOptions: opts)
                            coordinator.editingQuestionId = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            } else {
                ExamStructuredStemView(
                    structured: structured,
                    figureImages: figureImages,
                    compact: false
                )
            }

            // Collapsible Reference Answer & Solution
            if hasSolution, let sol = structured.solution {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            if isExpanded {
                                coordinator.expandedSolutionIds.remove(question.id)
                            } else {
                                coordinator.expandedSolutionIds.insert(question.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                            Text("参考答案与解析")
                                .font(.caption.weight(.semibold))
                            if !isExpanded, let concise = sol.conciseAnswer, !concise.isEmpty {
                                Text(concise)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .foregroundStyle(.indigo)
                    }
                    .buttonStyle(.plain)

                    if isExpanded {
                        ExamStructuredSolutionView(solution: sol, showConciseAnswer: true, compact: true)
                    }
                }
            }
        }
        .padding(14)
        .background(XiaoyaStudioPalette.cardSoftSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(
                    isSelected ? XiaoyaStudioPalette.forestAccent : (question.gradingStatus == .wrong ? XiaoyaStudioPalette.coralRed.opacity(0.45) : XiaoyaStudioPalette.sageBorder),
                    lineWidth: isSelected ? 1.8 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            coordinator.selectedQuestionId = question.id
        }
    }

    private func gradingPill(_ status: ExamGradingStatus) -> some View {
        let color: Color = {
            switch status {
            case .correct: return XiaoyaStudioPalette.forestAccent
            case .wrong: return XiaoyaStudioPalette.coralRed
            case .pending: return XiaoyaStudioPalette.warmAmber
            case .unanswered: return XiaoyaStudioPalette.inkSecondary
            }
        }()
        return Text(status.studioDisplayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var emptyWorkbenchGuide: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(XiaoyaStudioPalette.forestLight)
                    .frame(width: 60, height: 60)
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 25))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
            }
            VStack(spacing: 5) {
                Text("放入试卷或作业，开始极速批改")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                Text("支持连续翻页拍摄、按需单题批改与 A4 错题卷打印")
                    .font(.caption)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                guideStep("1", "将整页试卷放进左侧镜头视野，按空格键即可连拍入队")
                guideStep("2", "后台自动去畸变、逐题切分与清洗配图，不打断翻页")
                guideStep("3", "点击单题「批改/解析」或一键「排版打印」输出出版级 A4 卷")
            }
            .frame(maxWidth: 330, alignment: .leading)
            .padding(16)
            .background(XiaoyaStudioPalette.cardSoftSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func guideStep(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(num)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                .frame(width: 20, height: 20)
                .background(XiaoyaStudioPalette.forestLight, in: Circle())
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary.opacity(0.88))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func filteredQuestions(in doc: ExamExtractedDocument) -> [ExamExtractedQuestion] {
        switch coordinator.questionFilter {
        case .all: return doc.questions
        case .wrongOnly: return doc.questions.filter { $0.gradingStatus == .wrong }
        case .correctOnly: return doc.questions.filter { $0.gradingStatus == .correct }
        }
    }

    private func croppedFigureImages(for question: ExamExtractedQuestion, sheetId: UUID, from page: ExamCropPage) -> [NSImage] {
        guard !question.figureBoxes.isEmpty else { return [] }
        let src = page.previewImage
        return question.figureBoxes.enumerated().compactMap { idx, box in
            let key = "\(sheetId.uuidString)_\(question.id)_\(idx)_\(Int(box.x1 * 1000))_\(Int(box.y1 * 1000))_\(Int(box.x2 * 1000))_\(Int(box.y2 * 1000))" as NSString
            if let cached = Self.figureImageCache.object(forKey: key) {
                return cached
            }
            guard let cropped = ExamDocumentExporter.cropFigure(box, from: src) else { return nil }
            let cleaned = ExamFigureCleaner.clean(
                cropped,
                options: ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: true)
            )
            let img = NSImage(cgImage: cleaned, size: NSSize(width: cleaned.width, height: cleaned.height))
            Self.figureImageCache.setObject(img, forKey: key)
            return img
        }
    }
}
