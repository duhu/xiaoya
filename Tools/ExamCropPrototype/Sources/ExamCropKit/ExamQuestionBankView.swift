import AppKit
import SwiftUI

struct ExamQuestionBankView: View {
    let store: ExamQuestionBankStore
    let revealExportsInFinder: Bool
    let isVolcMarkConfigured: Bool
    let refreshToken: Int
    let onStatsChanged: (ExamBankStats) -> Void
    let onUsageRecorded: ((Int, Int, Int, Double) -> Void)?

    @State private var stats: ExamBankStats = .empty
    @State private var filter = ExamBankFilter()
    @State private var questions: [ExamBankQuestion] = []
    @State private var selectedQuestionId: String?
    @State private var checkedQuestionIds: Set<String> = []
    @State private var isLoading = false
    @State private var isEditing = false
    @State private var isGradingInBank = false
    @State private var enlargeRawCrop = false
    @State private var noticeMessage = ""

    // Inline editor buffers
    @State private var editNumber = ""
    @State private var editType = ""
    @State private var editStem = ""
    @State private var editOptions: [String] = []
    @State private var editAnswerSummary = ""
    @State private var editSolution = ""

    // Cross-sheet A4 Print Preview sheet
    @State private var exportSheets: [ExamDocumentExporter.ExportSheetInput] = []
    @State private var showExportPreview = false

    private let mistakeReasonPresets = ["计算粗心", "审题漏条件", "概念不清", "公式不熟", "书写不规范", "步骤遗漏"]

    private var selectedQuestion: ExamBankQuestion? {
        guard let selectedQuestionId else { return questions.first }
        return questions.first(where: { $0.id == selectedQuestionId })
    }

    private var checkedQuestions: [ExamBankQuestion] {
        questions.filter { checkedQuestionIds.contains($0.id) }
    }

    var body: some View {
        HSplitView {
            leftFilterSidebar
                .frame(minWidth: 195, idealWidth: 220, maxWidth: 260, maxHeight: .infinity)

            centerQuestionList
                .frame(minWidth: 320, idealWidth: 390, maxWidth: 500, maxHeight: .infinity)

            rightDetailInspector
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task(id: refreshToken) {
            await reloadBank()
        }
        .onChange(of: filter) { _, _ in
            Task { await reloadQuestionsOnly() }
        }
        .sheet(isPresented: $showExportPreview) {
            ExamWorksheetPreviewSheet(
                sheets: exportSheets,
                defaultTitle: defaultExportTitle,
                revealExportsInFinder: revealExportsInFinder,
                onExportComplete: { msg in noticeMessage = msg },
                onDismiss: { showExportPreview = false }
            )
        }
    }

    private var defaultExportTitle: String {
        if let subject = filter.subject, !subject.isEmpty {
            return "\(subject) · 错题重做练习卷"
        }
        if filter.gradingFilter == .wrongActive {
            return "错题本精选重做卷"
        }
        return "题库精选练习卷"
    }

    // MARK: - Left Sidebar (Stats + Filters)

    private var leftFilterSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Compact stats summary grid
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("题库总览", systemImage: "books.vertical.fill")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button {
                        Task { await reloadBank() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新题库")
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    statTile(title: "总题数", value: "\(stats.totalQuestions)", tint: .accentColor)
                    statTile(title: "待攻克", value: "\(stats.wrongActiveCount)", tint: .red)
                    statTile(title: "已掌握", value: "\(stats.masteredCount)", tint: .green)
                    statTile(title: "试卷页", value: "\(stats.sheetCount)", tint: .secondary)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            // Grading / Mastery Status Filters
            VStack(alignment: .leading, spacing: 4) {
                Text("状态筛选")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                ForEach(ExamBankGradingFilter.allCases) { item in
                    let count = countForFilter(item)
                    sidebarFilterButton(
                        title: item.rawValue,
                        icon: iconForFilter(item),
                        count: count,
                        tint: tintForFilter(item),
                        isSelected: filter.gradingFilter == item
                    ) {
                        filter.gradingFilter = item
                    }
                }
            }

            Divider()

            // Subject Filter
            VStack(alignment: .leading, spacing: 4) {
                Text("学科分类")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        sidebarFilterButton(
                            title: "全部学科",
                            icon: "square.grid.2x2",
                            count: stats.totalQuestions,
                            tint: .accentColor,
                            isSelected: filter.subject == nil
                        ) {
                            filter.subject = nil
                        }

                        ForEach(stats.subjects, id: \.self) { subject in
                            sidebarFilterButton(
                                title: subject,
                                icon: "book.closed",
                                count: nil,
                                tint: .teal,
                                isSelected: filter.subject == subject
                            ) {
                                filter.subject = subject
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            if !noticeMessage.isEmpty {
                Text(noticeMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func statTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func sidebarFilterButton(
        title: String,
        icon: String,
        count: Int?,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(isSelected ? tint : .secondary)
                    .frame(width: 15)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                Spacer()
                if let count {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.12) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private func countForFilter(_ item: ExamBankGradingFilter) -> Int {
        switch item {
        case .all: return stats.totalQuestions
        case .wrongActive: return stats.wrongActiveCount
        case .ungraded: return stats.ungradedCount
        case .correct: return stats.correctCount
        case .mastered: return stats.masteredCount
        }
    }

    private func iconForFilter(_ item: ExamBankGradingFilter) -> String {
        switch item {
        case .all: return "tray.full"
        case .wrongActive: return "exclamationmark.circle"
        case .ungraded: return "questionmark.circle"
        case .correct: return "checkmark.circle"
        case .mastered: return "star.circle"
        }
    }

    private func tintForFilter(_ item: ExamBankGradingFilter) -> Color {
        switch item {
        case .all: return .accentColor
        case .wrongActive: return .red
        case .ungraded: return .orange
        case .correct: return .green
        case .mastered: return .indigo
        }
    }

    // MARK: - Center Column (Search + Batch Select + Question List)

    private var centerQuestionList: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("搜索题干、参考答案、错因、试卷名…", text: $filter.searchText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !filter.searchText.isEmpty {
                        Button {
                            filter.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                )

                HStack(spacing: 6) {
                    let allVisibleChecked = !questions.isEmpty && questions.allSatisfy { checkedQuestionIds.contains($0.id) }
                    Button(allVisibleChecked ? "取消全选" : "全选 (\(questions.count))") {
                        if allVisibleChecked {
                            for q in questions { checkedQuestionIds.remove(q.id) }
                        } else {
                            for q in questions { checkedQuestionIds.insert(q.id) }
                        }
                    }
                    .controlSize(.small)
                    .disabled(questions.isEmpty)

                    if !checkedQuestionIds.isEmpty {
                        Button("清空已选") {
                            checkedQuestionIds.removeAll()
                        }
                        .controlSize(.small)
                    }

                    Spacer()

                    Button {
                        openCrossSheetExport()
                    } label: {
                        Label(
                            checkedQuestions.isEmpty ? "跨卷组 A4 卷" : "组 A4 卷 (\(checkedQuestions.count)题)",
                            systemImage: "printer.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(checkedQuestions.isEmpty)
                    .help("将勾选的多页历史题目合并生成纯净 A4 重做练习卷")
                }
            }
            .padding(10)
            .background(.bar)

            Divider()

            if isLoading {
                ProgressView("正在加载题库…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if questions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(stats.totalQuestions == 0 ? "题库还是空的" : "当前筛选条件下没有题目")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text(
                        stats.totalQuestions == 0
                            ? "回到「拍切工作台」扫描或拖入试卷后，每一道题（对题、错题与原题手写过程）都会自动保存到这里。"
                            : "可以切换左侧状态/学科筛选或清空搜索词。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        ForEach(questions) { q in
                            bankQuestionRow(q)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.45))
    }

    private func bankQuestionRow(_ q: ExamBankQuestion) -> some View {
        let isSelected = (selectedQuestion?.id == q.id)
        let isChecked = checkedQuestionIds.contains(q.id)

        return HStack(alignment: .top, spacing: 8) {
            Toggle("", isOn: Binding(
                get: { isChecked },
                set: { next in
                    if next { checkedQuestionIds.insert(q.id) }
                    else { checkedQuestionIds.remove(q.id) }
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if !q.subject.isEmpty {
                        Text(q.subject)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }
                    Text(q.displayHeader)
                        .font(.caption.weight(.bold))
                    Text(q.questionType)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    bankStatusPill(for: q)
                }

                Text(q.stem)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                HStack(spacing: 8) {
                    Text("\(q.examDate) · \(q.sheetTitle)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if q.rawCropAssetPath != nil {
                        Image(systemName: "photo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help("已保存原题含手写截图")
                    }
                    if !q.figures.isEmpty {
                        Image(systemName: "square.on.square")
                            .font(.caption2)
                            .foregroundStyle(.teal)
                            .help("含 \(q.figures.count) 张净化配图")
                    }
                    if q.solution != nil || q.answerSummary != nil {
                        Image(systemName: "lightbulb.fill")
                            .font(.caption2)
                            .foregroundStyle(.indigo)
                            .help("含参考答案与解析")
                    }
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.70) : (q.masteryStatus == .wrongActive ? Color.red.opacity(0.28) : Color.primary.opacity(0.08)),
                    lineWidth: isSelected ? 1.4 : 0.8
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedQuestionId = q.id
            isEditing = false
            enlargeRawCrop = false
        }
    }

    @ViewBuilder
    private func bankStatusPill(for q: ExamBankQuestion) -> some View {
        if q.masteryStatus == .mastered {
            Label("已掌握", systemImage: "star.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.indigo)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.indigo.opacity(0.12), in: Capsule())
        } else if q.latestGradingStatus == .wrong || q.masteryStatus == .wrongActive {
            Label("错题", systemImage: "xmark.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.12), in: Capsule())
        } else if q.latestGradingStatus == .correct {
            Label("正确", systemImage: "checkmark.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.12), in: Capsule())
        } else {
            Text("未批改")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.12), in: Capsule())
        }
    }

    // MARK: - Right Detail Inspector (Original Handwritten Process + Clean Stem + Solution + Mastery)

    private var rightDetailInspector: some View {
        Group {
            if let q = selectedQuestion {
                VStack(spacing: 0) {
                    // Inspector Header
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(q.displayHeader)
                                    .font(.headline)
                                if !q.subject.isEmpty {
                                    Text([q.gradeStage, q.subject].filter { !$0.isEmpty }.joined(separator: "·"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.teal)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.teal.opacity(0.12), in: Capsule())
                                }
                                Text(q.questionType)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                bankStatusPill(for: q)
                            }
                            Text("来源：\(q.examDate) · \(q.sheetTitle)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Button {
                            if isEditing {
                                saveInlineEdits(for: q)
                            } else {
                                beginEditing(q)
                            }
                        } label: {
                            Label(isEditing ? "保存修改" : "编辑", systemImage: isEditing ? "checkmark" : "pencil")
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)

                        if isEditing {
                            Button("取消") {
                                isEditing = false
                            }
                            .controlSize(.small)
                        }

                        Button(role: .destructive) {
                            deleteQuestion(q)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                        .help("从题库归档移除本题")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.bar)

                    Divider()

                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 14) {
                            // 1. Preserved Original Question + Handwritten Process Image
                            if let rawPath = q.rawCropAssetPath, let rawImg = store.loadNSImage(relativePath: rawPath) {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Label("原题与手写过程（原卷保留）", systemImage: "doc.text.image")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Button(enlargeRawCrop ? "收起尺寸" : "放大查看") {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                enlargeRawCrop.toggle()
                                            }
                                        }
                                        .font(.caption2)
                                        .buttonStyle(.borderless)
                                    }
                                    Image(nsImage: rawImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: .infinity, maxHeight: enlargeRawCrop ? 520 : 210, alignment: .leading)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                                        )
                                        .onTapGesture {
                                            withAnimation(.easeInOut(duration: 0.16)) {
                                                enlargeRawCrop.toggle()
                                            }
                                        }
                                }
                                .padding(12)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }

                            // 2. Clean Question Stem + Options + Cleaned Figures
                            VStack(alignment: .leading, spacing: 8) {
                                Label("去手写净题与配图（用于重做组卷）", systemImage: "text.alignleft")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)

                                if isEditing, let passageContent = q.passageContent, !passageContent.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(q.passageTitle?.isEmpty == false ? "【\(q.passageTitle!)】" : "【共享阅读材料】")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.teal)
                                        Text(passageContent)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                    }
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                }

                                if isEditing {
                                    HStack(spacing: 8) {
                                        TextField("题号", text: $editNumber)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 64)
                                        TextField("题型", text: $editType)
                                            .textFieldStyle(.roundedBorder)
                                            .frame(width: 110)
                                        Spacer()
                                    }
                                    .font(.caption)

                                    TextEditor(text: $editStem)
                                        .font(.system(size: 13))
                                        .frame(minHeight: 72, maxHeight: 160)
                                        .scrollContentBackground(.hidden)
                                        .padding(6)
                                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))

                                    if !editOptions.isEmpty {
                                        VStack(alignment: .leading, spacing: 5) {
                                            ForEach(editOptions.indices, id: \.self) { idx in
                                                HStack {
                                                    TextField("选项", text: $editOptions[idx])
                                                        .textFieldStyle(.roundedBorder)
                                                        .font(.caption)
                                                    Button {
                                                        editOptions.remove(at: idx)
                                                    } label: {
                                                        Image(systemName: "minus.circle")
                                                            .foregroundStyle(.secondary)
                                                    }
                                                    .buttonStyle(.borderless)
                                                }
                                            }
                                        }
                                    }
                                    Button("添加选项", systemImage: "plus") {
                                        let letters = ["A", "B", "C", "D", "E", "F"]
                                        let p = editOptions.count < letters.count ? "\(letters[editOptions.count]). " : "\(editOptions.count + 1). "
                                        editOptions.append(p)
                                    }
                                    .controlSize(.small)
                                } else {
                                    let figImages = q.figures.compactMap { store.loadNSImage(relativePath: $0.cleanAssetPath) }
                                    ExamStructuredStemView(
                                        structured: q.resolvedStructured,
                                        figureImages: figImages,
                                        compact: false
                                    )
                                }

                                if isEditing && !q.figures.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 10) {
                                            ForEach(q.figures) { fig in
                                                if let img = store.loadNSImage(relativePath: fig.cleanAssetPath) {
                                                    Image(nsImage: img)
                                                        .resizable()
                                                        .scaledToFit()
                                                        .frame(maxHeight: 110)
                                                        .padding(6)
                                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8))
                                                        .overlay(
                                                            RoundedRectangle(cornerRadius: 8)
                                                                .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                                                        )
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                            // 3. Reference Answer & Solution (with On-Demand ¥0.06 AI Grading!)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Label("参考答案与解析", systemImage: "lightbulb.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.indigo)
                                    Spacer()
                                    if isGradingInBank {
                                        HStack(spacing: 4) {
                                            ProgressView().controlSize(.mini)
                                            Text("智能批改中…").font(.caption2).foregroundStyle(.secondary)
                                        }
                                    } else if isVolcMarkConfigured {
                                        Button {
                                            runOnDemandBankGrading(for: q)
                                        } label: {
                                            Label(
                                                (q.solution == nil && q.answerSummary == nil) ? "AI 批改 / 补解析" : "重新 AI 批改",
                                                systemImage: "checkmark.seal"
                                            )
                                        }
                                        .controlSize(.small)
                                    }
                                }

                                if isEditing {
                                    TextField("参考答案（如：2 或 C）", text: $editAnswerSummary)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.caption)
                                    TextEditor(text: $editSolution)
                                        .font(.system(size: 12.5))
                                        .frame(minHeight: 72, maxHeight: 160)
                                        .scrollContentBackground(.hidden)
                                        .padding(6)
                                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                                } else if let structuredSol = q.resolvedStructured.solution,
                                          (structuredSol.conciseAnswer != nil || !structuredSol.blocks.isEmpty) {
                                    ExamStructuredSolutionView(
                                        solution: structuredSol,
                                        showConciseAnswer: true,
                                        compact: false
                                    )
                                } else {
                                    Text("本题尚未批改，可点击右上角「AI 批改 / 补解析」获取判分与解析，或点击「编辑」手动补充答案。")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(12)
                            .background(Color.indigo.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                            // 4. Mastery Actions, Mistake Reasons & Attempt History
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Label("批改状态与复习掌握度", systemImage: "chart.line.uptrend.xyaxis")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("错 \(q.wrongCount) 次 · 重做 \(q.practiceCount) 次")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                HStack(spacing: 8) {
                                    Button("标为错题", systemImage: "xmark.circle") {
                                        markManualStatus(q, status: .wrong)
                                    }
                                    .controlSize(.small)
                                    .tint(.red)

                                    Button("标为做对", systemImage: "checkmark.circle") {
                                        markManualStatus(q, status: .correct)
                                    }
                                    .controlSize(.small)
                                    .tint(.green)

                                    Button("重做已掌握", systemImage: "star.fill") {
                                        recordRedo(q, isCorrect: true)
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.borderedProminent)
                                    .tint(.indigo)
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("错因标签（点击即保存）")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 6) {
                                        ForEach(mistakeReasonPresets, id: \.self) { preset in
                                            let active = (q.mistakeReason == preset)
                                            Button(preset) {
                                                updateMistakeReason(q, reason: active ? nil : preset)
                                            }
                                            .font(.caption2.weight(active ? .semibold : .regular))
                                            .foregroundStyle(active ? .white : .secondary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(active ? Color.orange : Color.primary.opacity(0.06), in: Capsule())
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }

                                if !q.attempts.isEmpty {
                                    Divider()
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("作答与重做轨迹")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        ForEach(q.attempts) { attempt in
                                            HStack(spacing: 6) {
                                                Text("第 \(attempt.attemptNo) 次")
                                                    .font(.caption2.weight(.bold))
                                                Text(attemptLabel(attempt))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text(attempt.attemptedAt.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .padding(14)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("选择左侧任意一道题查看详情")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func attemptLabel(_ attempt: ExamBankAttempt) -> String {
        let statusText: String
        switch attempt.gradingStatus {
        case "correct": statusText = "✓ 做对"
        case "wrong": statusText = "✗ 做错"
        case "unanswered": statusText = "未作答"
        default: statusText = "待批改"
        }
        let source = attempt.attemptNo == 1 ? "原卷扫描" : "错题重做"
        let reason = attempt.mistakeReason.map { " · \($0)" } ?? ""
        return "\(source) · \(statusText)\(reason)"
    }

    // MARK: - Actions

    private func reloadBank() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let loadedStats = try await store.loadStats()
            let loadedQuestions = try await store.queryQuestions(filter: filter)
            stats = loadedStats
            questions = loadedQuestions
            onStatsChanged(loadedStats)
            if selectedQuestionId == nil || !loadedQuestions.contains(where: { $0.id == selectedQuestionId }) {
                selectedQuestionId = loadedQuestions.first?.id
            }
        } catch {
            noticeMessage = error.localizedDescription
        }
    }

    private func reloadQuestionsOnly() async {
        do {
            let loadedQuestions = try await store.queryQuestions(filter: filter)
            questions = loadedQuestions
            if selectedQuestionId == nil || !loadedQuestions.contains(where: { $0.id == selectedQuestionId }) {
                selectedQuestionId = loadedQuestions.first?.id
            }
        } catch {
            noticeMessage = error.localizedDescription
        }
    }

    private func beginEditing(_ q: ExamBankQuestion) {
        editNumber = q.displayNumber
        editType = q.questionType
        editStem = q.stem
        editOptions = q.options
        editAnswerSummary = q.answerSummary ?? ""
        editSolution = q.solution ?? ""
        isEditing = true
    }

    private func saveInlineEdits(for q: ExamBankQuestion) {
        let num = editNumber
        let type = editType
        let stem = editStem
        let opts = editOptions
        let ans = editAnswerSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let sol = editSolution.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await store.updateQuestionEdits(
                    questionId: q.id,
                    displayNumber: num,
                    questionType: type,
                    stem: stem,
                    options: opts,
                    answerSummary: ans.isEmpty ? nil : ans,
                    solution: sol.isEmpty ? nil : sol,
                    mistakeReason: q.mistakeReason,
                    tags: q.tags
                )
                isEditing = false
                noticeMessage = "已保存修改到题库。"
                await reloadBank()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func markManualStatus(_ q: ExamBankQuestion, status: ExamGradingStatus) {
        Task {
            do {
                try await store.updateQuestionGrading(
                    questionId: q.id,
                    gradingStatus: status,
                    answerMarks: q.answerMarks,
                    answerSummary: q.answerSummary,
                    solution: q.solution,
                    gradedBy: "parent_manual"
                )
                noticeMessage = status == .wrong ? "已收入错题本。" : "已标为做对。"
                await reloadBank()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func recordRedo(_ q: ExamBankQuestion, isCorrect: Bool) {
        Task {
            do {
                try await store.recordRedoAttempt(questionId: q.id, isCorrect: isCorrect, mistakeReason: q.mistakeReason)
                noticeMessage = isCorrect ? "已记录重做并标为「已掌握」🎉" : "已记录本次重做错题。"
                await reloadBank()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func updateMistakeReason(_ q: ExamBankQuestion, reason: String?) {
        Task {
            do {
                try await store.updateQuestionEdits(
                    questionId: q.id,
                    displayNumber: q.displayNumber,
                    questionType: q.questionType,
                    stem: q.stem,
                    options: q.options,
                    answerSummary: q.answerSummary,
                    solution: q.solution,
                    mistakeReason: reason,
                    tags: q.tags
                )
                await reloadQuestionsOnly()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func deleteQuestion(_ q: ExamBankQuestion) {
        Task {
            do {
                try await store.deleteQuestion(id: q.id)
                checkedQuestionIds.remove(q.id)
                isEditing = false
                noticeMessage = "已从题库移除「\(q.displayHeader)」。"
                await reloadBank()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func runOnDemandBankGrading(for q: ExamBankQuestion) {
        guard !isGradingInBank else { return }
        isGradingInBank = true
        Task {
            defer { isGradingInBank = false }
            do {
                guard let page = try await store.loadPageForQuestion(q),
                      let region = q.toExamRegion() else {
                    noticeMessage = "原卷图片缺失，无法对本题进行 AI 批改。"
                    return
                }
                let out = try await ExamVolcMarkClient.markSingleQuestion(region: region, from: page)
                let costFen = Int((out.estimatedCostYuan * 100.0).rounded())
                try await store.updateQuestionGrading(
                    questionId: q.id,
                    gradingStatus: out.gradingStatus,
                    answerMarks: out.answerMarks,
                    answerSummary: out.answerSummary,
                    solution: out.solution,
                    gradedBy: "volc_single_mark",
                    additionalCostFen: costFen
                )
                onUsageRecorded?(out.promptTokens, out.completionTokens, out.totalTokens, out.estimatedCostYuan)
                noticeMessage = "已完成 AI 批改与解析，已自动更新到题库。"
                await reloadBank()
            } catch {
                noticeMessage = "AI 批改失败：\(error.localizedDescription)"
            }
        }
    }

    private func openCrossSheetExport() {
        let selected = checkedQuestions
        guard !selected.isEmpty else { return }
        Task {
            do {
                let inputs = try await store.buildExportInputs(for: selected)
                guard !inputs.isEmpty else { return }
                exportSheets = inputs
                showExportPreview = true
            } catch {
                noticeMessage = "组卷失败：\(error.localizedDescription)"
            }
        }
    }
}
