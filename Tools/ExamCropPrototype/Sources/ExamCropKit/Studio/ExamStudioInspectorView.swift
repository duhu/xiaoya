import AppKit
import CoreGraphics
import SwiftUI

/// Right Workspace Panel for v1 (`切题与批改`).
/// Cleanly separated from `ExamStudioStageView` so future modules (e.g., AI tutor / finger-reading /
/// circle-to-ask) can swap into this right-hand slot without modifying the Desk Stage.
public struct ExamStudioInspectorView: View {
    @ObservedObject var coordinator: ExamStudioCoordinator
    let onOpenPrintPreview: () -> Void

    private static let figureImageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    @State private var editStemBuffer: String = ""
    @State private var editOptionsBuffer: String = ""

    public init(
        coordinator: ExamStudioCoordinator,
        onOpenPrintPreview: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.onOpenPrintPreview = onOpenPrintPreview
    }

    public var body: some View {
        VStack(spacing: 0) {
            inspectorHeader
            Divider()

            if let sheet = coordinator.activeSheet {
                sheetContent(sheet)
            } else {
                emptyWorkbenchGuide
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Header

    private var inspectorHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let sheet = coordinator.activeSheet {
                    HStack(spacing: 6) {
                        Text(sheet.title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        if let subj = sheet.extractedDoc?.subjectName, !subj.isEmpty {
                            Text(subj)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.teal)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.teal.opacity(0.12), in: Capsule())
                        }
                    }
                } else {
                    Text("切题与批改")
                        .font(.subheadline.weight(.bold))
                }
            }

            Spacer()

            if let sheet = coordinator.activeSheet {
                // Filter pills
                Picker("", selection: $coordinator.questionFilter) {
                    ForEach(ExamStudioQuestionFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 156)

                if coordinator.isMarkReady {
                    Button {
                        coordinator.retryRecognition(for: sheet.id, fullPageGrade: true)
                    } label: {
                        Label("整页批改", systemImage: "checkmark.seal")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(sheet.status.isBusy)
                    .help("对本页全部题目判对错并生成参考答案与解析")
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
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(sheet.status.isBusy)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Sheet Questions List

    @ViewBuilder
    private func sheetContent(_ sheet: ExamStudioSheet) -> some View {
        switch sheet.status {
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

                VStack(spacing: 0) {
                    // Quick selection summary bar
                    HStack(spacing: 10) {
                        let includedCount = doc.questions.filter(\.isIncluded).count
                        let wrongCount = doc.questions.filter { $0.gradingStatus == .wrong }.count
                        Text("共 \(doc.questions.count) 题 · 已选 \(includedCount) 题打印")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if wrongCount > 0 {
                            Text("错题 \(wrongCount)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.red.opacity(0.10), in: Capsule())
                        }
                        Spacer()
                        Button {
                            onOpenPrintPreview()
                        } label: {
                            Label("排版打印 (\(coordinator.totalIncludedQuestionsCount)题)", systemImage: "printer")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!coordinator.canExportA4)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.025))

                    Divider()

                    if filtered.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.title2)
                                .foregroundStyle(.tertiary)
                            Text("当前筛选条件下暂无题目")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("显示全部题目") {
                                coordinator.questionFilter = .all
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollViewReader { scrollProxy in
                            ScrollView {
                                LazyVStack(spacing: 10) {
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
                                .padding(14)
                            }
                            .onChange(of: coordinator.selectedQuestionId) { _, newId in
                                guard let newId else { return }
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    scrollProxy.scrollTo(newId, anchor: .center)
                                }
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
                            Label(hasSolution ? "重批" : "批改/解析", systemImage: "sparkles")
                                .font(.caption2.weight(.medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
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
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor : (question.gradingStatus == .wrong ? Color.red.opacity(0.32) : Color.primary.opacity(0.08)),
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
            case .correct: return .green
            case .wrong: return .red
            case .pending: return .orange
            case .unanswered: return .secondary
            }
        }()
        return Text(status.studioDisplayName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var emptyWorkbenchGuide: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 38))
                .foregroundStyle(.tertiary)
            Text("固定机位连拍工作台已就绪")
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                guideStep("1", "将试卷或作业放在左侧摄像头视野内，确认绿框与清晰度提示")
                guideStep("2", "按 空格键 / 回车 / 脚踏板 触发拍摄，后台自动切题并存入题库")
                guideStep("3", "可连续翻页拍完一整叠试卷，右侧实时审题、按需批改或一键排版打印 A4 错题卷")
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(14)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func guideStep(_ num: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(num)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor, in: Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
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
