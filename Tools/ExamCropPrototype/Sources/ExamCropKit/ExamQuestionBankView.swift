import AppKit
import SwiftUI
import XiaoyaAI

struct ExamQuestionBankView: View {
    let store: ExamQuestionBankStore
    let platformClient: ExamPlatformQuestionBankClient?
    let revealExportsInFinder: Bool
    let isVolcMarkConfigured: Bool
    let refreshToken: Int
    let onStatsChanged: (ExamBankStats) -> Void
    let onUsageRecorded: ((Int, Int, Int, Double) -> Void)?
    let onSendToTutor: ((ExamBankQuestion, CGImage?) -> Void)?

    @State private var stats: ExamBankStats = .empty
    @State private var allMergedQuestions: [ExamBankQuestion] = []
    @State private var questions: [ExamBankQuestion] = []
    @State private var books: [ExamPlatformBook] = []
    @State private var nodesByBook: [String: [ExamPlatformBookNode]] = [:]
    @State private var taxonomy: ExamPlatformTaxonomy = .empty
    @State private var assetRevision: Int = 0
    @State private var isLoadingAssets = false
    @State private var isPreparingExport = false
    @State private var refresh = ExamBankRefresh()
    private var isLoading: Bool { refresh.isLoading }
    @State private var isGradingInBank = false
    @State private var enlargeRawCrop = false
    @State private var noticeMessage = ""

    init(
        store: ExamQuestionBankStore,
        session: ExamBankSession,
        platformClient: ExamPlatformQuestionBankClient? = ExamPlatformQuestionBankClient.fromEnvironment(),
        revealExportsInFinder: Bool,
        isVolcMarkConfigured: Bool,
        refreshToken: Int,
        onStatsChanged: @escaping (ExamBankStats) -> Void,
        onUsageRecorded: ((Int, Int, Int, Double) -> Void)? = nil,
        onSendToTutor: ((ExamBankQuestion, CGImage?) -> Void)? = nil
    ) {
        self.store = store
        self.session = session
        self.platformClient = platformClient
        self.revealExportsInFinder = revealExportsInFinder
        self.isVolcMarkConfigured = isVolcMarkConfigured
        self.refreshToken = refreshToken
        self.onStatsChanged = onStatsChanged
        self.onUsageRecorded = onUsageRecorded
        self.onSendToTutor = onSendToTutor
    }

    // Drafts live only in the edit sheet until saved.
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

    private var allBookNodes: [ExamPlatformBookNode] {
        books.flatMap { nodesByBook[$0.id] ?? [] }
    }

    private var visibleBooks: [ExamPlatformBook] {
        guard let subj = filter.subject, !subj.isEmpty else { return books }
        return books.filter { $0.subject.isEmpty || $0.subject == subj }
    }

    private var visibleTaxonomyKPs: [ExamPlatformTaxonomyNode] {
        let base = taxonomy.knowledgePoints.filter { $0.questionCount > 0 }
        guard let subj = filter.subject, !subj.isEmpty else { return base }
        return base.filter { $0.subject.isEmpty || $0.subject == subj }
    }

    private var defaultExportTitle: String {
        if let subject = checkedQuestions.first?.subject, !subject.isEmpty,
           checkedQuestions.allSatisfy({ $0.subject == subject }) {
            return "\(subject) · 错题重做练习卷"
        }
        if filter.gradingFilter == .wrongActive {
            return "错题本精选重做卷"
        }
        return "题库精选练习卷"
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
        case .wrongActive: return "bookmark"
        case .ungraded: return "questionmark.circle"
        case .correct: return "checkmark.circle"
        case .mastered: return "star.circle"
        }
    }

    @Bindable var session: ExamBankSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Field?
    private enum Field { case search, list }
    private enum Detail: Hashable { case original, solution, history }
    @State private var openDetails: Set<Detail> = []
    @State private var showDirectory = false
    @State private var showFilters = false
    @State private var showSelection = false
    @State private var confirmAll = false
    @State private var pendingRemoval: ExamBankQuestion?
    @State private var syncFailed = false
    @State private var assetRetry = 0
    @State private var editingQuestion: ExamBankQuestion?
    @State private var isSending = false
    @State private var editError = ""
    @State private var isSaving = false

    private var filter: ExamBankFilter { session.filter }
    private var composing: Bool { session.mode == .compose }
    private var accent: Color { session.accent }
    private let ink = XiaoyaPalette.ink
    private let secondary = XiaoyaPalette.secondaryInk
    private var rowStyle: XiaoyaMenuRowButtonStyle { .init(accent: accent, baseFillOpacity: 0) }
    private var motion: Animation { XiaoyaMotion.resolve(.easeInOut(duration: 0.18), reduceMotion: reduceMotion) }
    private var currentIndex: Int? { questions.firstIndex { $0.id == session.selectedID } }
    private var selectedQuestion: ExamBankQuestion? { currentIndex.map { questions[$0] } }
    private var checkedQuestions: [ExamBankQuestion] { session.worksheet(in: allMergedQuestions) }
    private var selectedInScope: Int { questions.count { session.checked.contains($0.id) } }
    private var rangeTitle: String {
        filter.gradingFilter == .all ? "全部题目" : filter.gradingFilter.rawValue
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = ExamBankLayout(width: proxy.size.width - 24, hidden: session.sidebarHidden)
            XiaoyaOverlayShell(
                title: "我的题库", symbol: "books.vertical", accent: accent,
                maxWidth: .infinity, maxHeight: .infinity, isFullscreen: true, stagePadding: 0,
                onClose: { dismiss() }
            ) {
                header(layout)
            } trailing: {
                searchField
            } content: {
                panes(layout)
            } overlayLayer: {
                EmptyView()
            }
        }
        .examBankPaper(accent: accent)
        .onChange(of: session.closeRequest) { _, _ in
            let hasChild = editingQuestion != nil || showExportPreview || pendingRemoval != nil || confirmAll
            let busy = isSaving || isPreparingExport || isGradingInBank || isSending
            if session.prepareForExit(hasChildSheet: hasChild, busy: busy) {
                dismiss()
            }
        }
        .task(id: refreshToken) { await reloadBank() }
        .onChange(of: session.filter) { _, _ in
            applyFilters(resetLimit: true)
        }
        .onChange(of: session.mode) { _, _ in showSelection = false }
        .onChange(of: session.selectedID) { _, _ in
            openDetails.removeAll()
            enlargeRawCrop = false
        }
        .task(id: AssetRequest(id: session.selectedID, retry: assetRetry)) {
            isLoadingAssets = false
            guard let q = selectedQuestion, let client = platformClient,
                  q.allAssetRelativePaths.contains(where: { store.loadNSImage(relativePath: $0) == nil }) else { return }
            isLoadingAssets = true
            await client.prefetchAssets(for: [q], store: store)
            guard !Task.isCancelled else { return }
            isLoadingAssets = false
            assetRevision &+= 1
        }
        .sheet(item: $editingQuestion) { q in editor(q).examBankPaper(accent: accent) }
        .sheet(item: $pendingRemoval) { q in
            bankConfirmation(
                title: "从本机题库移除这道题？",
                message: "将移除「\(clean(q.displayHeader))」的本机归档。家庭题库中的记录会保留。",
                actionLabel: "从本机移除", destructive: true, close: { pendingRemoval = nil }
            ) { deleteQuestion(q) }
        }
        .sheet(isPresented: $confirmAll) {
            bankConfirmation(
                title: "选择全部 \(questions.count) 道题？",
                message: "包含当前列表还未加载的题目，其他范围已选的题目也会保留。",
                actionLabel: "全部加入", close: { confirmAll = false }
            ) { session.select(questions, loadedOnly: false) }
        }
        .sheet(isPresented: $showExportPreview) {
            ExamWorksheetPreviewSheet(
                sheets: exportSheets, defaultTitle: defaultExportTitle, bankAccent: accent,
                revealExportsInFinder: revealExportsInFinder,
                onExportComplete: { noticeMessage = $0 },
                onDismiss: { showExportPreview = false }
            )
        }
    }

    // System alerts use the macOS accent even when the desktop has a different theme.
    private func bankConfirmation(
        title: String, message: String, actionLabel: String, destructive: Bool = false,
        close: @escaping () -> Void, action: @escaping () -> Void
    ) -> some View {
        XiaoyaOverlayShell(
            title: title, symbol: destructive ? "trash" : "checklist", accent: accent,
            isFullscreen: true, stagePadding: 18, onClose: close
        ) {
            EmptyView()
        } trailing: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: 18) {
                Text(message).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Spacer()
                    Button("取消", role: .cancel, action: close)
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    Button(actionLabel, role: destructive ? .destructive : nil) {
                        close()
                        action()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    .keyboardShortcut(destructive ? nil : .defaultAction)
                }
            }
        }
        .frame(width: 456, height: 216)
        .examBankPaper(accent: accent)
    }

    private struct AssetRequest: Equatable {
        var id: String?
        var retry: Int
    }

    private func clean(_ value: String) -> String { XiaoyaTextSanitizer.clean(value) }

    private func header(_ layout: ExamBankLayout) -> some View {
        HStack(spacing: 8) {
            Button {
                if layout.compact {
                    showDirectory.toggle()
                } else {
                    withAnimation(motion) { session.sidebarHidden.toggle() }
                }
            } label: {
                Image(systemName: "sidebar.left")
            }
            .buttonStyle(XiaoyaIconButtonStyle())
            .help("显示或隐藏题库目录")
            .accessibilityLabel("题库目录")
            .keyboardShortcut("s", modifiers: [.command, .control])
            .popover(isPresented: $showDirectory, arrowEdge: .bottom) {
                directory.frame(width: 280, height: 510).examBankPaper(accent: accent)
            }
            Spacer()
            XiaoyaSegmentedControl(
                items: ExamBankSession.Mode.allCases.map { mode in
                    XiaoyaSegmentItem(id: mode.rawValue, title: mode.rawValue,
                                      symbol: mode == .read ? "book" : "doc.on.doc")
                },
                selectedId: session.mode.rawValue,
                accent: accent
            ) { id in
                guard let mode = ExamBankSession.Mode(rawValue: id) else { return }
                withAnimation(motion) { session.mode = mode }
                focus = .list
            }
            Spacer()
        }
        .padding(.leading, 100)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Button { focus = .search } label: { Image(systemName: "magnifyingglass") }
                .keyboardShortcut("f", modifiers: .command)
                .accessibilityLabel("搜索题目")
                .buttonStyle(rowStyle)
            TextField("搜索题目", text: $session.filter.searchText)
                .textFieldStyle(.plain)
                .focused($focus, equals: .search)
                .onSubmit { focus = .list }
            if !filter.searchText.isEmpty {
                Button { session.filter.searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel("清除搜索")
                    .buttonStyle(rowStyle)
            }
        }
        .foregroundStyle(XiaoyaPalette.secondaryInk)
        .padding(.horizontal, 12)
        .frame(width: 210, height: 34)
        .background(.white.opacity(0.65), in: Capsule())
        .overlay(Capsule().stroke(XiaoyaPalette.strongHairline))
    }

    private func panes(_ layout: ExamBankLayout) -> some View {
        VStack(spacing: 0) {
            if syncFailed || !noticeMessage.isEmpty {
                HStack {
                    if syncFailed {
                        Text("家庭题库暂不可用，当前仅显示本机题目")
                        refreshButton
                    }
                    Spacer()
                    if !noticeMessage.isEmpty {
                        Text(clean(noticeMessage)).lineLimit(2)
                        Button { noticeMessage = "" } label: { Image(systemName: "xmark") }
                            .buttonStyle(XiaoyaIconButtonStyle())
                            .accessibilityLabel("关闭提示")
                    }
                }
                .font(XiaoyaType.system(XiaoyaType.subhead))
                .padding(.horizontal, 14).padding(.vertical, 4)
                Divider()
            }
            HStack(spacing: 0) {
                if layout.sidebar > 0 {
                    directory.frame(width: layout.sidebar)
                    Divider()
                }
                HSplitView {
                    questionList
                        .frame(minWidth: 300, idealWidth: layout.idealList, maxWidth: layout.maxList)
                    reader.frame(minWidth: 620, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .foregroundStyle(ink)
        .background(XiaoyaPalette.cardSurface.opacity(0.76))
    }

    // MARK: - Library

    private var refreshButton: some View {
        Button { Task { await reloadBank() } } label: {
            Image(systemName: "arrow.clockwise").frame(width: 28, height: 28)
        }
        .buttonStyle(rowStyle)
        .disabled(isLoading)
        .help("刷新题库")
        .accessibilityLabel("刷新题库")
    }

    private var directory: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    groupTitle("题库")
                    ForEach([ExamBankGradingFilter.all, .wrongActive, .mastered]) { status in
                        scopeRow(status == .all ? "全部题目" : status.rawValue,
                                 icon: iconForFilter(status), count: countForFilter(status),
                                 active: filter.gradingFilter == status) {
                            session.filter.gradingFilter = status
                        }
                    }
                    if !stats.subjects.isEmpty {
                        Divider().padding(.vertical, 10)
                        groupTitle("学科")
                        ForEach(stats.subjects, id: \.self) { subject in
                            scopeRow(subject, icon: subject == "数学" ? "plus.forwardslash.minus" : "book",
                                     count: allMergedQuestions.count { $0.subject == subject },
                                     active: filter.subject == subject) {
                                session.filter.subject = filter.subject == subject ? nil : subject
                                session.filter.bookId = nil
                                session.filter.bookNodeId = nil
                                session.filter.knowledgePointId = nil
                            }
                        }
                    }
                    if !visibleBooks.isEmpty {
                        Divider().padding(.vertical, 10)
                        groupTitle("教材")
                        ForEach(visibleBooks) { book in bookTree(book) }
                    }
                }
                .padding(12)
            }
            Divider()
            HStack {
                refreshButton
                Text(isLoading ? "正在加载" : (syncFailed || platformClient == nil ? "本机题库" : "已同步"))
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                Spacer()
                Text("\(stats.sheetCount) 章节 / 卷")
                    .font(XiaoyaType.system(XiaoyaType.caption))
            }
            .foregroundStyle(secondary)
            .padding(12)
        }
        .foregroundStyle(ink)
        .background(XiaoyaPalette.stagePaper.opacity(0.74))
        .background(.ultraThinMaterial)
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title).font(XiaoyaType.system(XiaoyaType.subhead, weight: .semibold))
            .foregroundStyle(secondary).padding(.horizontal, 9).padding(.vertical, 5)
    }

    private func scopeRow(_ text: String, icon: String? = nil, count: Int? = nil,
                          active: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).frame(width: 19) }
                Text(clean(text)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let count { Text("\(count)").monospacedDigit().font(XiaoyaType.system(XiaoyaType.caption)) }
            }
            .font(XiaoyaType.system(XiaoyaType.body, weight: active ? .semibold : .regular))
            .padding(.horizontal, 9).padding(.vertical, 8)
            .background(active ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 11))
        }
        .help(clean(text))
        .accessibilityAddTraits(active ? .isSelected : [])
        .buttonStyle(rowStyle)
    }

    private func bookTree(_ book: ExamPlatformBook) -> some View {
        let nodes = (nodesByBook[book.id] ?? []).sorted { $0.sortOrder < $1.sortOrder }
        let bookOpen = !session.collapsedBooks.contains(book.id)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                scopeRow(book.title, icon: "text.book.closed", active: filter.bookId == book.id && filter.bookNodeId == nil) {
                    session.filter.bookId = filter.bookId == book.id && filter.bookNodeId == nil ? nil : book.id
                    session.filter.bookNodeId = nil
                    session.collapsedBooks.remove(book.id)
                }
                if !nodes.isEmpty {
                    disclosureArrow(bookOpen, title: book.title) {
                        if bookOpen { session.collapsedBooks.insert(book.id) }
                        else { session.collapsedBooks.remove(book.id) }
                    }
                }
            }
            if bookOpen {
                ForEach(nodes.filter { $0.parentId == nil }) { unit in
                    let sections = nodes.filter { $0.parentId == unit.id }
                    let expanded = session.expandedUnits.contains(unit.id)
                    HStack(spacing: 0) {
                        if !sections.isEmpty {
                            disclosureArrow(expanded, title: unit.title) {
                                if expanded { session.expandedUnits.remove(unit.id) }
                                else { session.expandedUnits.insert(unit.id) }
                            }
                        }
                        chapterRow(unit)
                    }
                    if expanded {
                        ForEach(sections) { chapterRow($0).padding(.leading, 24) }
                    }
                }
            }
        }
    }

    private func chapterRow(_ node: ExamPlatformBookNode) -> some View {
        scopeRow(node.title, active: filter.bookNodeId == node.id) {
            session.filter.bookId = node.bookId
            session.filter.bookNodeId = filter.bookNodeId == node.id ? nil : node.id
            session.expandedUnits.insert(node.id)
        }
    }

    private func disclosureArrow(_ open: Bool, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: open ? "chevron.down" : "chevron.right")
                .font(XiaoyaType.system(13, weight: .medium)).frame(width: 24, height: 30)
        }
        .buttonStyle(rowStyle)
        .accessibilityLabel((open ? "收起" : "展开") + clean(title))
    }

    private var filtersPopover: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("筛选题目").font(XiaoyaType.system(18, weight: .semibold))
                Spacer()
                Button("重置") { session.filter = ExamBankFilter() }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
            }
            Picker("状态", selection: $session.filter.gradingFilter) {
                ForEach(ExamBankGradingFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            if !visibleTaxonomyKPs.isEmpty {
                Picker("知识点", selection: $session.filter.knowledgePointId) {
                    Text("全部知识点").tag(nil as String?)
                    ForEach(visibleTaxonomyKPs) { kp in
                        Text(String(repeating: "　", count: max(0, min(kp.level - 1, 2))) + clean(kp.name)).tag(Optional(kp.id))
                    }
                }
            }
            if !taxonomy.questionTypes.isEmpty {
                Picker("题型", selection: $session.filter.questionTypeCode) {
                    Text("全部题型").tag(nil as String?)
                    ForEach(taxonomy.questionTypes.filter { $0.count > 0 }) { type in
                        Text(clean(type.label)).tag(Optional(type.code))
                    }
                }
            }
            HStack {
                Text("\(questions.count) 道题").foregroundStyle(secondary)
                Spacer()
                Button("完成") { showFilters = false }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
        .pickerStyle(.menu).controlSize(.large)
        .padding(20).frame(width: 360)
    }

    private var appliedFilters: String {
        let chapter = allBookNodes.first { $0.id == filter.bookNodeId }?.title
            ?? books.first { $0.id == filter.bookId }?.title
        let kp = visibleTaxonomyKPs.first { $0.id == filter.knowledgePointId }?.name
        let type = taxonomy.questionTypes.first { $0.code == filter.questionTypeCode }?.label
        return clean([filter.subject, chapter, kp, type].compactMap { $0 }.joined(separator: " · "))
    }

    // MARK: - Results and worksheet selection

    private var questionList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("\(rangeTitle)  \(questions.count) 题")
                    .font(XiaoyaType.system(XiaoyaType.sectionTitle, weight: .bold)).lineLimit(1)
                Spacer(minLength: 0)
                if composing && !questions.isEmpty { selectAllControl }
                Button { showFilters.toggle() } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 28, height: 32)
                }
                .buttonStyle(rowStyle)
                .accessibilityLabel("筛选题目")
                .popover(isPresented: $showFilters) { filtersPopover.examBankPaper(accent: accent) }
            }
            .padding(.horizontal, 14).frame(height: 60)
            if !appliedFilters.isEmpty || !filter.searchText.isEmpty || filter.bookId != nil
                || filter.knowledgePointId != nil || filter.questionTypeCode != nil {
                HStack {
                    Text(appliedFilters.isEmpty ? "搜索结果" : appliedFilters)
                        .font(XiaoyaType.system(XiaoyaType.caption)).lineLimit(1).help(appliedFilters)
                    Spacer()
                    clearFilters
                }.padding(.horizontal, 14).padding(.bottom, 8)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(questions.prefix(session.displayLimit)) { q in
                            questionRow(q).id(q.id)
                            Divider().padding(.horizontal, 14)
                        }
                        if questions.count > session.displayLimit {
                            Button("加载更多（剩 \(questions.count - session.displayLimit) 题）") {
                                session.displayLimit += ExamBankSession.batchSize
                            }.buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true)).padding()
                        }
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .focused($focus, equals: .list)
                .onKeyPress(.upArrow) { step(-1); return .handled }
                .onKeyPress(.downArrow) { step(1); return .handled }
                .onKeyPress(.space) {
                    guard composing, let id = session.selectedID else { return .ignored }
                    session.toggle(id)
                    return .handled
                }
                .onChange(of: session.selectedID, initial: true) { _, next in
                    if let next { proxy.scrollTo(next) }
                }
                .onChange(of: questions.first?.id) { _, _ in
                    if let id = session.selectedID { proxy.scrollTo(id) }
                }
            }
        }
        .background(XiaoyaPalette.subtleSurface)
    }

    private var clearFilters: some View {
        Button("清除筛选") { session.filter = ExamBankFilter() }
            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
    }

    private var selectAllControl: some View {
        let count = selectedInScope
        let all = count == questions.count
        let symbol = all ? "checkmark.square.fill" : (count == 0 ? "square" : "minus.square.fill")
        return Menu {
            if !all {
                if questions.count > session.displayLimit {
                    Button("选中已加载的 \(session.displayLimit) 题") { session.select(questions, loadedOnly: true) }
                    Button("选中全部 \(questions.count) 题…") { confirmAll = true }
                } else {
                    Button("选中这 \(questions.count) 题") { session.select(questions, loadedOnly: false) }
                }
            }
            if count > 0 {
                Button("取消当前范围已选的 \(count) 题") { session.deselect(questions) }
            }
        } label: {
            Label(all ? "已全选" : "全选", systemImage: symbol)
                .font(XiaoyaType.system(XiaoyaType.subhead)).fixedSize()
        }
        .menuStyle(.borderlessButton).fixedSize().xiaoyaPointerHover()
        .accessibilityValue("当前范围已选 \(count) 题")
    }

    private func rowDate(_ date: String) -> String {
        let parts = date.split(separator: "-")
        if parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]) {
            return "\(month)月\(day)日"
        }
        return clean(date)
    }

    private func questionRow(_ q: ExamBankQuestion) -> some View {
        let active = session.selectedID == q.id
        let checked = session.checked.contains(q.id)
        let title = clean([q.subject, q.displayHeader].filter { !$0.isEmpty }.joined(separator: " · "))
        return HStack(alignment: .top, spacing: 5) {
            if composing {
                Button {
                    session.toggle(q.id)
                    focus = .list
                } label: {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 16)).foregroundStyle(checked ? Color.accentColor : secondary)
                        .frame(width: 24, height: 32)
                }
                .padding(.top, 5).buttonStyle(rowStyle)
                .accessibilityLabel("\(checked ? "移出" : "加入")试卷，\(title)")
            }
            Button {
                session.selectedID = q.id
                focus = .list
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(title).font(XiaoyaType.system(XiaoyaType.body, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(rowDate(q.examDate)).font(XiaoyaType.system(XiaoyaType.caption)).foregroundStyle(secondary)
                            .lineLimit(1)
                    }
                    Text(q.stem.isEmpty ? clean(q.sheetTitle) : ExamBankText.content(q.stem))
                        .lineLimit(2, reservesSpace: true)
                        .font(XiaoyaType.system(XiaoyaType.body)).lineSpacing(3)
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 13).padding(.horizontal, 6)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(active ? .isSelected : [])
            .buttonStyle(rowStyle)
        }
        .padding(.horizontal, 5)
        .background(active ? Color.accentColor.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            if active && focus == .list {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
    }

    private func step(_ delta: Int) { session.move(delta, in: questions) }

    private var worksheetBar: some View {
        let selected = checkedQuestions
        let outside = selected.count - selectedInScope
        let unavailable = session.checked.count - selected.count
        return HStack {
            Button { showSelection.toggle() } label: {
                HStack(spacing: 8) {
                    Label("已选 \(selected.count) 题", systemImage: "square.stack")
                    Image(systemName: "chevron.up").font(.system(size: 13))
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
            .disabled(session.checked.isEmpty)
            .popover(isPresented: $showSelection, arrowEdge: .top) {
                worksheetSelection(selected).examBankPaper(accent: accent)
            }
            if unavailable > 0 {
                Text("\(unavailable) 题离线不可用，刷新后再预览")
                    .font(XiaoyaType.system(XiaoyaType.caption)).foregroundStyle(secondary)
            } else if outside > 0 {
                Text("其中 \(outside) 题在筛选范围外")
                    .font(XiaoyaType.system(XiaoyaType.caption)).foregroundStyle(secondary)
            }
            Spacer()
            Button(action: openCrossSheetExport) {
                Label(isPreparingExport ? "准备配图…" : "预览 A4 试卷", systemImage: "doc.text")
            }
            .disabled(selected.isEmpty || isPreparingExport || unavailable > 0)
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
    }

    private func worksheetSelection(_ selected: [ExamBankQuestion]) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text("已选 \(selected.count) 题").font(XiaoyaType.system(18, weight: .semibold))
                Spacer()
                Button("清空已选") { session.clearSelection(); showSelection = false }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
            Divider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(selected) { q in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(clean("\(q.displayHeader) · \(q.sheetTitle)"))
                                    .font(XiaoyaType.system(XiaoyaType.caption)).foregroundStyle(secondary)
                                Text(ExamBankText.content(q.stem)).lineLimit(2)
                            }
                            Spacer()
                            Button {
                                session.remove(q.id)
                                if session.checked.isEmpty { showSelection = false }
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(XiaoyaIconButtonStyle())
                            .accessibilityLabel("移出试卷，\(clean(q.displayHeader))")
                        }
                        Divider()
                    }
                }
            }
        }
        .padding(18).frame(width: 390, height: 360)
    }

    // MARK: - Reader

    private var reader: some View {
        VStack(spacing: 0) {
            if let q = selectedQuestion, let index = currentIndex {
                readerHeader(q, index: index)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        questionContent(q)
                        detailRows(q)
                    }
                    .padding(.horizontal, 24).padding(.vertical, 16)
                    .frame(maxWidth: 940, alignment: .leading)
                }
                .id(q.id)
            } else if isLoading {
                Text("正在加载题库…").foregroundStyle(secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "books.vertical").font(.system(size: 24))
                    Text(allMergedQuestions.isEmpty ? "题库里还没有题目" : "没有匹配的题目")
                        .font(XiaoyaType.system(XiaoyaType.cardTitle, weight: .semibold))
                    if filter != ExamBankFilter() { clearFilters }
                    refreshButton
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            Group {
                if composing { worksheetBar }
                else if let q = selectedQuestion { readingBar(q) }
            }
            .padding(.horizontal, 22).frame(height: 76)
        }
    }

    private func readerHeader(_ q: ExamBankQuestion, index: Int) -> some View {
        HStack(spacing: 12) {
            Text(clean(q.displayHeader)).font(XiaoyaType.system(22, weight: .bold))
                .lineLimit(1).layoutPriority(1)
            Text(clean([q.subject, q.effectiveQuestionTypeLabel].filter { !$0.isEmpty }.joined(separator: " · ")))
                .font(XiaoyaType.system(XiaoyaType.body)).foregroundStyle(secondary).lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                turnButton(-1, disabled: index == 0)
                Text("\(index + 1) / \(questions.count)")
                    .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium)).monospacedDigit()
                turnButton(1, disabled: index + 1 == questions.count)
            }
            .padding(.horizontal, 4).padding(.vertical, 2).fixedSize()
            .overlay(Capsule().stroke(secondary.opacity(0.18)))
            Menu {
                Button("刷新题库", systemImage: "arrow.clockwise") { Task { await reloadBank() } }
                    .disabled(isLoading)
                if q.localQuestionId != nil {
                    Button("编辑本机题目", systemImage: "pencil") { beginEditing(q) }
                    Divider()
                    Button("从本机移除…", systemImage: "trash", role: .destructive) { pendingRemoval = q }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 16)).frame(width: 30, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("更多操作").xiaoyaPointerHover()
        }
        .padding(.horizontal, 22).frame(height: 60)
    }

    private func turnButton(_ delta: Int, disabled: Bool) -> some View {
        Button { step(delta); focus = .list } label: {
            Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
                .font(.system(size: 14, weight: .medium)).frame(width: 32, height: 28)
        }
        .buttonStyle(rowStyle).disabled(disabled)
        .accessibilityLabel(delta < 0 ? "上一题" : "下一题")
    }

    @ViewBuilder
    private func questionContent(_ q: ExamBankQuestion) -> some View {
        let _ = assetRevision
        let source = clean([q.sheetTitle, q.examDate].filter { !$0.isEmpty }.joined(separator: "  ·  "))
        let figures = q.figures.compactMap { store.loadNSImage(relativePath: $0.cleanAssetPath) }
        let structured = q.resolvedStructured
        if !source.isEmpty || q.matchedCanonicalWorkbook {
            HStack(spacing: 12) {
                Text(source).lineLimit(2).help(source)
                if q.matchedCanonicalWorkbook {
                    Label("已关联高清原题", systemImage: "link").fixedSize()
                }
            }
            .font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
        }
        if q.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let original = store.loadNSImage(relativePath: q.rawCropAssetPath) {
            rawImage(original)
        }
        ExamStructuredStemView(structured: structured, figureImages: figures, reading: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6).padding(.bottom, 10)
        if figures.count < q.figures.count {
            HStack {
                Text(isLoadingAssets ? "正在加载高清配图…" : "部分配图暂不可用")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                if !isLoadingAssets, platformClient != nil {
                    Button("重试") { assetRetry += 1 }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }
        }
    }

    private func rawImage(_ image: NSImage) -> some View {
        Button { withAnimation(motion) { enlargeRawCrop.toggle() } } label: {
            Image(nsImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: enlargeRawCrop ? 650 : 215)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(enlargeRawCrop ? "缩小原卷" : "放大原卷").buttonStyle(rowStyle)
    }

    private func detailRows(_ q: ExamBankQuestion) -> some View {
        VStack(spacing: 0) {
            if !q.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let raw = store.loadNSImage(relativePath: q.rawCropAssetPath) {
                disclosure(.original, title: "原卷与手写", icon: "doc.text.image") { rawImage(raw) }
            }
            disclosure(.solution, title: "答案与解析", icon: "book") {
                VStack(alignment: .leading, spacing: 12) {
                    if let solution = q.resolvedStructured.solution,
                       solution.conciseAnswer != nil || !solution.blocks.isEmpty {
                        ExamStructuredSolutionView(solution: solution, reading: true)
                    } else {
                        Text("这道题暂时没有参考答案。").foregroundStyle(secondary)
                    }
                    if isVolcMarkConfigured && q.localQuestionId != nil && q.preprocessedPagePath != nil {
                        Button(isGradingInBank ? "正在批改…" : "AI 批改与解析") { runOnDemandBankGrading(for: q) }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .disabled(isGradingInBank)
                    }
                }
            }
            if !composing {
                disclosure(.history, title: "错因与记录", icon: "list.bullet") { history(q) }
            }
            Divider()
        }
    }

    private func disclosure<Content: View>(_ key: Detail, title: String, icon: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        let open = openDetails.contains(key)
        return VStack(alignment: .leading, spacing: 0) {
            Divider()
            Button {
                withAnimation(motion) {
                    if open { openDetails.remove(key) } else { openDetails.insert(key) }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).frame(width: 20).foregroundStyle(secondary)
                    Text(title).font(XiaoyaType.system(16, weight: .medium))
                    Spacer()
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(secondary)
                }.padding(.horizontal, 8).frame(height: 50).contentShape(Rectangle())
            }.buttonStyle(rowStyle).accessibilityValue(open ? "已展开" : "已收起")
            if open { content().padding(.horizontal, 8).padding(.bottom, 16) }
        }
    }

    private func history(_ q: ExamBankQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近作答 · \(gradingLabel(q))　掌握状态 · \(q.masteryStatus.label)")
            Text("错 \(q.wrongCount) 次 · 重做 \(q.practiceCount) 次")
                .font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
            if !q.knowledgePoints.isEmpty {
                Text(clean(q.knowledgePoints.map(\.name).joined(separator: " · "))).foregroundStyle(secondary)
            }
            HStack {
                Button("标为错题") { markManualStatus(q, status: .wrong) }
                Button("标为做对") { markManualStatus(q, status: .correct) }
                Button("重做已掌握") { recordRedo(q, isCorrect: true) }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            Text("错因 · 再点一次可取消").font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], alignment: .leading) {
                ForEach(mistakeReasonPresets, id: \.self) { reason in
                    let active = q.mistakeReason == reason
                    Button {
                        updateMistakeReason(q, reason: active ? nil : reason)
                    } label: {
                        HStack(spacing: 4) {
                            if active { Image(systemName: "checkmark") }
                            Text(reason)
                        }
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, isActive: active, compact: true))
                }
            }
            ForEach(q.attempts) { attempt in
                HStack {
                    Text("第 \(attempt.attemptNo) 次")
                    Text(clean(attemptLabel(attempt)))
                    Spacer()
                    Text(attempt.attemptedAt.formatted(date: .abbreviated, time: .shortened))
                }.font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
            }
        }
    }

    private func readingBar(_ q: ExamBankQuestion) -> some View {
        HStack {
            if let reason = q.mistakeReason, !reason.isEmpty {
                Text("上次错因 · \(clean(reason))").lineLimit(1)
                    .font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
            } else {
                Text(statusLabel(q)).font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(secondary)
            }
            Spacer()
            if onSendToTutor != nil {
                Button { sendQuestionToTutor(q) } label: {
                    Label(isSending ? "准备讲题…" : "小芽讲题", systemImage: "waveform")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(isSending)
            }
        }
    }

    private func statusLabel(_ q: ExamBankQuestion) -> String {
        if q.masteryStatus != .normal { return q.masteryStatus.label }
        return gradingLabel(q)
    }

    private func gradingLabel(_ q: ExamBankQuestion) -> String {
        switch q.latestGradingStatus {
        case .correct: return "已做对"
        case .wrong: return "做错"
        case .unanswered: return "未作答"
        default: return "未批改"
        }
    }

    private func editor(_ q: ExamBankQuestion) -> some View {
        XiaoyaOverlayShell(
            title: "编辑本机题目", symbol: "pencil", accent: accent,
            maxWidth: .infinity, maxHeight: .infinity, isFullscreen: true, stagePadding: 16,
            onClose: { editingQuestion = nil }
        ) {
            EmptyView()
        } trailing: {
            Button("保存修改") { saveInlineEdits(for: q) }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                .disabled(editStem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if !editError.isEmpty { Text(clean(editError)).foregroundStyle(XiaoyaPalette.statusCoral) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            TextField("题号", text: $editNumber)
                            TextField("题型", text: $editType)
                        }
                        if let passage = q.passageContent { Text(ExamBankText.content(passage)).foregroundStyle(secondary) }
                        Text("题干")
                        TextEditor(text: $editStem).frame(minHeight: 110)
                        ForEach(editOptions.indices, id: \.self) { i in
                            HStack {
                                TextField("选项", text: $editOptions[i])
                                Button { editOptions.remove(at: i) } label: { Image(systemName: "minus.circle") }
                                    .accessibilityLabel("删除选项").buttonStyle(XiaoyaIconButtonStyle())
                            }
                        }
                        Button("添加选项") { editOptions.append("") }.buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        TextField("参考答案", text: $editAnswerSummary)
                        Text("解析")
                        TextEditor(text: $editSolution).frame(minHeight: 110)
                    }
                }
            }
        } overlayLayer: {
            EmptyView()
        }
        .frame(width: 660, height: 570).disabled(isSaving).interactiveDismissDisabled()
    }

    private func attemptLabel(_ attempt: ExamBankAttempt) -> String {
        let statusText: String
        switch attempt.gradingStatus {
        case "correct": statusText = "做对"
        case "wrong": statusText = "做错"
        case "unanswered": statusText = "未作答"
        default: statusText = "待批改"
        }
        let source = attempt.attemptNo == 1 ? "原卷扫描" : "错题重做"
        let reason = attempt.mistakeReason.map { " · \($0)" } ?? ""
        return "\(source) · \(statusText)\(reason)"
    }

    // MARK: - Actions

    private func reloadBank() async {
        guard !Task.isCancelled else { return }
        let request = refresh.begin()
        defer { refresh.finish(request) }
        var offline = false
        let localQuestions: [ExamBankQuestion]
        do {
            localQuestions = try await store.queryQuestions(filter: ExamBankFilter(includeUnpracticedWorkbook: true))
        } catch {
            guard refresh.accepts(request) else { return }
            noticeMessage = "本机题库读取失败，\(error.localizedDescription)"
            return
        }
        guard refresh.accepts(request) else { return }

        var remoteQuestions: [ExamBankQuestion] = []
        var loadedBooks: [ExamPlatformBook] = []
        var loadedNodesByBook: [String: [ExamPlatformBookNode]] = [:]
        var loadedTaxonomy: ExamPlatformTaxonomy = .empty

        if let client = platformClient {
            do {
                async let booksTask = client.fetchBooks()
                async let taxonomyTask = client.fetchTaxonomy()
                async let questionsTask = client.fetchAllQuestions(includeUnpracticedWorkbook: true)

                loadedBooks = try await booksTask
                loadedTaxonomy = try await taxonomyTask
                remoteQuestions = try await questionsTask

                for book in loadedBooks {
                    guard refresh.accepts(request) else { return }
                    if let bookNodes = try? await client.fetchNodes(bookId: book.id) {
                        loadedNodesByBook[book.id] = bookNodes
                    }
                }
            } catch {
                guard refresh.accepts(request) else { return }
                offline = true
            }
        }

        guard refresh.accepts(request) else { return }
        syncFailed = offline
        let merged = ExamUnifiedQuestionBankMerger.merge(local: localQuestions, remote: remoteQuestions)
        allMergedQuestions = merged
        assetRetry += 1
        session.reconcileBank(merged, complete: !offline)
        if offline {
            // Remote chapter filters cannot match local-only rows. Keep search, subject and status.
            session.filter.bookId = nil
            session.filter.bookNodeId = nil
            session.filter.knowledgePointId = nil
            session.filter.questionTypeCode = nil
        }
        books = loadedBooks
        nodesByBook = loadedNodesByBook
        taxonomy = loadedTaxonomy
        let computedStats = ExamUnifiedQuestionBankMerger.computeStats(for: merged)
        stats = computedStats
        onStatsChanged(computedStats)
        applyFilters()
    }

    private func applyFilters(resetLimit: Bool = false) {
        let filtered = ExamUnifiedQuestionBankMerger.filter(
            questions: allMergedQuestions,
            using: filter,
            nodes: allBookNodes,
            taxonomyNodes: taxonomy.knowledgePoints
        )
        questions = filtered
        session.reconcile(filtered, resetLimit: resetLimit)
    }

    private func replaceMergedQuestion(_ updated: ExamBankQuestion) {
        if let idx = allMergedQuestions.firstIndex(where: { $0.id == updated.id }) {
            allMergedQuestions[idx] = updated
        }
        let computedStats = ExamUnifiedQuestionBankMerger.computeStats(for: allMergedQuestions)
        stats = computedStats
        onStatsChanged(computedStats)
        applyFilters()
    }

    private func sendQuestionToTutor(_ q: ExamBankQuestion) {
        guard let onSendToTutor, !isSending else { return }
        isSending = true
        Task {
            defer { isSending = false }
            if let client = platformClient {
                await client.prefetchAssets(for: [q], store: store)
                assetRevision &+= 1
            }
            // Prefer kid's handwritten scan crop if present (so tutor sees what kid wrote + clean canonical text/answer/solution),
            // otherwise attach the first crystal-clear figure image if available.
            let visualImage: CGImage? = {
                if let rawPath = q.rawCropAssetPath,
                   let nsImg = store.loadNSImage(relativePath: rawPath) {
                    var rect = CGRect(origin: .zero, size: nsImg.size)
                    if let cg = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                        return cg
                    }
                }
                for fig in q.figures {
                    if let nsImg = store.loadNSImage(relativePath: fig.cleanAssetPath) {
                        var rect = CGRect(origin: .zero, size: nsImg.size)
                        if let cg = nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                            return cg
                        }
                    }
                }
                return nil
            }()
            guard session.selectedID == q.id, !composing else { return }
            onSendToTutor(q, visualImage)
        }
    }

    private func beginEditing(_ q: ExamBankQuestion) {
        editError = ""
        editNumber = q.displayNumber
        editType = q.questionType
        editStem = q.stem
        editOptions = q.options
        editAnswerSummary = q.answerSummary ?? ""
        editSolution = q.solution ?? ""
        editingQuestion = q
    }

    private func saveInlineEdits(for q: ExamBankQuestion) {
        guard let localId = q.localQuestionId else { return }
        let num = editNumber
        let type = editType
        let stem = editStem
        let opts = editOptions
        let ans = editAnswerSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let sol = editSolution.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.updateQuestionEdits(
                    questionId: localId,
                    displayNumber: num,
                    questionType: type,
                    stem: stem,
                    options: opts,
                    answerSummary: ans.isEmpty ? nil : ans,
                    solution: sol.isEmpty ? nil : sol,
                    mistakeReason: q.mistakeReason,
                    tags: q.tags
                )
                editingQuestion = nil
                noticeMessage = "已保存修改到题库。"
                await reloadBank()
            } catch {
                editError = error.localizedDescription
            }
        }
    }

    private func markManualStatus(_ q: ExamBankQuestion, status: ExamGradingStatus) {
        Task {
            do {
                var updated = q
                if let remoteId = q.remoteQuestionId, let client = platformClient {
                    let remoteUpdated = try await client.recordAttempt(
                        questionId: remoteId,
                        gradingStatus: status.rawValue,
                        masteryStatus: status == .wrong ? ExamMasteryStatus.wrongActive.rawValue : ExamMasteryStatus.normal.rawValue,
                        mistakeReason: q.mistakeReason,
                        gradedBy: "parent_manual"
                    )
                    updated.latestGradingStatus = remoteUpdated.latestGradingStatus
                    updated.masteryStatus = remoteUpdated.masteryStatus
                    updated.wrongCount = max(updated.wrongCount, remoteUpdated.wrongCount)
                    updated.practiceCount = max(updated.practiceCount, remoteUpdated.practiceCount)
                    updated.updatedAt = remoteUpdated.updatedAt
                }
                if let localId = q.localQuestionId {
                    try await store.updateQuestionGrading(
                        questionId: localId,
                        gradingStatus: status,
                        answerMarks: q.answerMarks,
                        answerSummary: q.answerSummary,
                        solution: q.solution,
                        gradedBy: "parent_manual"
                    )
                    if q.remoteQuestionId == nil {
                        updated.latestGradingStatus = status
                        updated.masteryStatus = (status == .wrong) ? .wrongActive : .normal
                        if status == .wrong { updated.wrongCount += 1 }
                    }
                }
                replaceMergedQuestion(updated)
                noticeMessage = status == .wrong ? "已收入错题本。" : "已标为做对。"
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func recordRedo(_ q: ExamBankQuestion, isCorrect: Bool) {
        Task {
            do {
                var updated = q
                if let remoteId = q.remoteQuestionId, let client = platformClient {
                    let remoteUpdated = try await client.recordAttempt(
                        questionId: remoteId,
                        gradingStatus: isCorrect ? "correct" : "wrong",
                        masteryStatus: isCorrect ? ExamMasteryStatus.mastered.rawValue : ExamMasteryStatus.wrongActive.rawValue,
                        mistakeReason: q.mistakeReason,
                        gradedBy: "redo_practice"
                    )
                    updated.latestGradingStatus = remoteUpdated.latestGradingStatus
                    updated.masteryStatus = remoteUpdated.masteryStatus
                    updated.wrongCount = max(updated.wrongCount, remoteUpdated.wrongCount)
                    updated.practiceCount = max(updated.practiceCount, remoteUpdated.practiceCount)
                    updated.updatedAt = remoteUpdated.updatedAt
                }
                if let localId = q.localQuestionId {
                    try await store.recordRedoAttempt(questionId: localId, isCorrect: isCorrect, mistakeReason: q.mistakeReason)
                    if q.remoteQuestionId == nil {
                        updated.latestGradingStatus = isCorrect ? .correct : .wrong
                        updated.masteryStatus = isCorrect ? .mastered : .wrongActive
                        updated.practiceCount += 1
                        if !isCorrect { updated.wrongCount += 1 }
                    }
                }
                replaceMergedQuestion(updated)
                noticeMessage = isCorrect ? "已记录重做并标为「已掌握」" : "已记录本次重做错题。"
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func updateMistakeReason(_ q: ExamBankQuestion, reason: String?) {
        Task {
            do {
                var updated = q
                updated.mistakeReason = reason
                if let remoteId = q.remoteQuestionId, let client = platformClient {
                    let remoteUpdated = try await client.updateMistakeReason(questionId: remoteId, reason: reason)
                    updated.mistakeReason = remoteUpdated.mistakeReason
                    updated.updatedAt = remoteUpdated.updatedAt
                }
                if let localId = q.localQuestionId {
                    try await store.updateMistakeReason(questionId: localId, reason: updated.mistakeReason)
                }
                replaceMergedQuestion(updated)
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func deleteQuestion(_ q: ExamBankQuestion) {
        guard let localId = q.localQuestionId else { return }
        Task {
            do {
                try await store.deleteQuestion(id: localId)
                session.remove(q.id)
                editingQuestion = nil
                noticeMessage = "已从本机题库移除「\(q.displayHeader)」。"
                await reloadBank()
            } catch {
                noticeMessage = error.localizedDescription
            }
        }
    }

    private func runOnDemandBankGrading(for q: ExamBankQuestion) {
        guard !isGradingInBank, let localId = q.localQuestionId else { return }
        isGradingInBank = true
        Task {
            defer { isGradingInBank = false }
            do {
                guard let page = try await store.loadPageForQuestion(q),
                      let region = q.toExamRegion() else {
                    noticeMessage = "原卷图片缺失，无法对本题进行 AI 批改。"
                    return
                }
                let preferPlatform = UserDefaults.standard.object(forKey: ExamStudioCoordinator.preferPlatformKey) == nil
                    ? true
                    : UserDefaults.standard.bool(forKey: ExamStudioCoordinator.preferPlatformKey)
                let visionProfileId = UserDefaults.standard.string(forKey: ExamStudioCoordinator.gradingVisionProfileKey) ?? ""
                let hasPlatformVision = XiaoyaAIHelperEnvironment.loadPlatformConfig() != nil
                let legacyMarkReady = ExamVolcMarkClient.isMarkConfigured
                var usedGradedBy = "volc_single_mark"
                func runPlatformBankGrading() async throws -> ExamVolcSingleMarkOutput {
                    let profiles = (try? await XiaoyaPlatformModelRegistryClient.fetchSnapshot().profiles) ?? []
                    switch ExamStudioCoordinator.resolvePlatformGradingTarget(
                        selectedProfileId: visionProfileId,
                        profiles: profiles
                    ) {
                    case .examMark(let markProfileId):
                        usedGradedBy = "platform_volc_mark"
                        return try await ExamVolcMarkClient.markSingleQuestionViaPlatform(
                            region: region,
                            from: page,
                            profileId: markProfileId
                        )
                    case .vision(let vlmProfileId):
                        usedGradedBy = "platform_single_mark"
                        return try await ExamPlatformGrader.gradeSingleQuestion(
                            region: region,
                            from: page,
                            printedStem: q.stem,
                            visionProfileId: vlmProfileId
                        )
                    }
                }
                let out: ExamVolcSingleMarkOutput
                if preferPlatform && hasPlatformVision {
                    do {
                        out = try await runPlatformBankGrading()
                    } catch where legacyMarkReady {
                        out = try await ExamVolcMarkClient.markSingleQuestion(region: region, from: page)
                    }
                } else if legacyMarkReady {
                    out = try await ExamVolcMarkClient.markSingleQuestion(region: region, from: page)
                } else {
                    out = try await runPlatformBankGrading()
                }
                let costFen = Int((out.estimatedCostYuan * 100.0).rounded())
                try await store.updateQuestionGrading(
                    questionId: localId,
                    gradingStatus: out.gradingStatus,
                    answerMarks: out.answerMarks,
                    answerSummary: out.answerSummary,
                    solution: out.solution,
                    gradedBy: usedGradedBy,
                    additionalCostFen: costFen
                )
                if let client = platformClient, out.gradingStatus == .correct || out.gradingStatus == .wrong {
                    let cropB64: String? = {
                        guard let cropped = page.crop(region),
                              let jpeg = ExamVLMExtractor.encodeUploadJPEG(from: cropped, maxEdge: 960, quality: 0.72) else {
                            return nil
                        }
                        return jpeg.base64EncodedString()
                    }()
                    let inferredSubj = ExamPlatformQuestionBankClient.inferSubject(
                        explicit: q.subject,
                        stem: q.stem,
                        title: q.sheetTitle
                    )
                    let syncItem = ExamPlatformSyncGradingItem(
                        questionId: q.remoteQuestionId,
                        localQuestionId: q.id,
                        canonicalHash: q.canonicalHash ?? ExamQuestionFingerprint(stem: q.stem, options: q.options).canonicalHash,
                        displayNumber: q.displayNumber,
                        questionType: q.questionType,
                        stem: q.stem,
                        options: q.options,
                        answerSummary: out.answerSummary ?? q.answerSummary,
                        solution: out.solution ?? q.solution,
                        subject: inferredSubj,
                        gradeStage: q.gradeStage,
                        gradingStatus: out.gradingStatus == .correct ? "correct" : "wrong",
                        handwrittenText: out.handwrittenText,
                        mistakeReason: q.mistakeReason,
                        gradedBy: "bank_single_mark",
                        answerMarks: out.answerMarks,
                        sourceCropImageBase64: cropB64
                    )
                    _ = try? await client.syncGrading(
                        sheetId: q.sheetId,
                        sheetTitle: q.sheetTitle,
                        examDate: q.examDate,
                        subject: inferredSubj,
                        gradeStage: q.gradeStage,
                        items: [syncItem]
                    )
                }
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
        guard !selected.isEmpty, selected.count == session.checked.count, !isPreparingExport else { return }
        isPreparingExport = true
        Task {
            defer { isPreparingExport = false }
            do {
                if let client = platformClient {
                    await client.prefetchAssets(for: selected, store: store)
                    assetRevision &+= 1
                }
                let inputs = try await store.buildExportInputs(for: selected)
                guard session.selectionOrder == selected.map(\.id), composing else { return }
                guard !inputs.isEmpty else {
                    noticeMessage = "没有可排版的题目，请重新选择。"
                    return
                }
                exportSheets = inputs
                showExportPreview = true
            } catch {
                noticeMessage = "组卷失败：\(error.localizedDescription)"
            }
        }
    }
}
