import AppKit
import SwiftUI
import UniformTypeIdentifiers

public extension Notification.Name {
    /// Posted by the helper app delegate when macOS delivers external image file URLs (e.g. from host Cast handoff).
    static let examCropDidReceiveExternalFiles = Notification.Name("cn.pang.xiaoya.exam-crop.didReceiveExternalFiles")
}

/// Buffers incoming external file URLs so cold-launch `application(_:open:)` calls before SwiftUI subscribes are never lost.
@MainActor
public final class ExamExternalFileInbox {
    public static let shared = ExamExternalFileInbox()
    private var pending: [URL] = []

    public func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pending.append(contentsOf: urls)
        NotificationCenter.default.post(name: .examCropDidReceiveExternalFiles, object: nil)
    }

    public func drain() -> [URL] {
        let items = pending
        pending.removeAll()
        return items
    }
}

private enum WorkbenchTab: String, CaseIterable, Identifiable {
    case workbench = "拍切工作台"
    case bank = "我的题库"

    var id: String { rawValue }
}

private enum QuestionListFilter: String, CaseIterable {
    case all = "全部"
    case wrongOnly = "错题"
    case correctOnly = "正确"
}

private struct ExamSheetItem: Identifiable {
    let id = UUID()
    var title: String
    var sourceURL: URL?
    var page: ExamCropPage
    var regions: [ExamRegion] = []
    var cutSourceLabel: String?
    var isCutting = false
    var extractedDoc: ExamExtractedDocument?
    var extractError: String?
    var isExtractingAI = false
    var isExtractingSingleRegion = false
    var isVolcMarking = false
    var volcProgressText: String?
    var gradingQuestionIds: Set<String> = []
    var bankSheetId: String?
    var bankQuestionIdBySourceId: [String: String] = [:]
    var savedToBankCount: Int = 0
    var statusNotice: String = ""
}

/// Three-column Exam Workbench:
/// - Left: LAN QR scan-cast receiver (Android/iOS zero-install shooting, live camera preview & multi-page queue)
/// - Center: Interactive original exam canvas with fast 0.9s Aliyun OCR / local Vision question boxes + draggable figure boxes
/// - Right: AI handwriting-free structured questions, inline editor & multi-page combined A4 PDF / Markdown export
public struct ExamCropView: View {
    private let initialFile: URL?
    private let revealExportsInFinder: Bool
    private let bankStore = ExamQuestionBankStore.shared

    @StateObject private var castSession = ExamCastSession()
    @State private var activeTab: WorkbenchTab = .workbench
    @State private var bankStats: ExamBankStats = .empty
    @State private var bankRefreshToken = 0
    @State private var sessionPromptTokens: Int = 0
    @State private var sessionCompletionTokens: Int = 0
    @State private var sessionTotalTokens: Int = 0
    @State private var sessionEstimatedCostYuan: Double = 0
    @State private var sheets: [ExamSheetItem] = []
    @State private var activeSheetId: UUID?
    @State private var selectedRegionId: UUID?
    @State private var selectedQuestionId: String?
    @State private var editingQuestionId: String?
    @State private var editingPassageId: String?
    @State private var questionFilter: QuestionListFilter = .all
    @State private var expandedSolutionIds: Set<String> = []
    @State private var volcMarkTasks: [UUID: Task<Void, Never>] = [:]

    @State private var showLeftCastPane = true
    @State private var showOriginalBoxes = true
    @State private var showFigureBoxes = true
    @State private var showAnswerMarks = true
    @State private var volcConfig = ExamVolcMarkClient.loadSavedConfig()
    @State private var volcCrossJudgeEnabled = ExamVolcMarkClient.defaultCrossJudgeEnabled
    @State private var showVolcConfigPopover = false
    @State private var revealVolcAPIKey = false
    @State private var showQRPopover = false
    @State private var showPrintPreview = false
    @State private var showClearAllConfirmation = false

    @State private var isPicking = false
    @State private var isLoadingImage = false
    @State private var isExporting = false
    @State private var isDropTargeted = false
    @State private var globalMessage = ""

    public init(initialFile: URL? = nil, revealExportsInFinder: Bool = true) {
        self.initialFile = initialFile
        self.revealExportsInFinder = revealExportsInFinder
    }

    private var activeSheetIndex: Int? {
        guard let activeSheetId else { return sheets.indices.first }
        return sheets.firstIndex(where: { $0.id == activeSheetId })
    }

    private var activeSheet: ExamSheetItem? {
        guard let idx = activeSheetIndex else { return nil }
        return sheets[idx]
    }

    private var totalIncludedQuestionsCount: Int {
        sheets.reduce(0) { acc, sheet in
            acc + (sheet.extractedDoc?.questions.filter(\.isIncluded).count ?? 0)
        }
    }

    private var includedSheetsCount: Int {
        sheets.filter { ($0.extractedDoc?.questions.contains(where: \.isIncluded) ?? false) }.count
    }

    private var isAnyExportableCleanReady: Bool {
        totalIncludedQuestionsCount > 0
    }

    private var isVolcCutActive: Bool {
        _ = volcConfig
        return ExamVolcMarkClient.isCutConfigured
    }

    private var isVolcMarkActive: Bool {
        _ = volcConfig
        return ExamVolcMarkClient.isMarkConfigured
    }

    private var isVolcAnyActive: Bool {
        isVolcCutActive || isVolcMarkActive
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if activeTab == .bank {
                ExamQuestionBankView(
                    store: bankStore,
                    revealExportsInFinder: revealExportsInFinder,
                    isVolcMarkConfigured: isVolcMarkActive,
                    refreshToken: bankRefreshToken,
                    onStatsChanged: { updated in bankStats = updated },
                    onUsageRecorded: { pTok, cTok, tTok, cost in
                        recordSessionUsage(promptTokens: pTok, completionTokens: cTok, totalTokens: tTok, costYuan: cost)
                    }
                )
            } else {
                HSplitView {
                    if showLeftCastPane {
                        leftCastAndPagesPane
                            .frame(minWidth: 230, idealWidth: 268, maxWidth: 320, maxHeight: .infinity)
                    }

                    centerCanvasPane
                        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)

                    rightCleanQuestionsPane
                        .frame(minWidth: 330, idealWidth: 390, maxWidth: 480, maxHeight: .infinity)
                }
            }
            Divider()
            bottomStatusBar
        }
        .frame(minWidth: 1020, minHeight: 620)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                    .background(Color.accentColor.opacity(0.08))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    addSheetFromFile(url)
                }
            case .failure(let error):
                globalMessage = error.localizedDescription
            }
        }
        .onAppear {
            castSession.onPhotoCaptured = { data, deviceName in
                let pageNum = sheets.count + 1
                addSheetFromData(data, title: "\(deviceName) · 第 \(pageNum) 页")
            }
            castSession.start()
        }
        .onDisappear {
            castSession.stop()
            for task in volcMarkTasks.values { task.cancel() }
            volcMarkTasks.removeAll()
        }
        .onReceive(NotificationCenter.default.publisher(for: .examCropDidReceiveExternalFiles)) { _ in
            for url in ExamExternalFileInbox.shared.drain() {
                addSheetFromFile(url)
            }
        }
        .task {
            if let loadedStats = try? await bankStore.loadStats() {
                bankStats = loadedStats
            }
            if sheets.isEmpty, let initialFile {
                addSheetFromFile(initialFile)
            }
            for url in ExamExternalFileInbox.shared.drain() {
                addSheetFromFile(url)
            }
        }
        .alert("清空本轮所有试卷页？", isPresented: $showClearAllConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认清空", role: .destructive) {
                for task in volcMarkTasks.values { task.cancel() }
                volcMarkTasks.removeAll()
                sheets.removeAll()
                activeSheetId = nil
                selectedRegionId = nil
                selectedQuestionId = nil
                editingQuestionId = nil
                editingPassageId = nil
                questionFilter = .all
                expandedSolutionIds.removeAll()
            }
        } message: {
            Text("当前共 \(sheets.count) 页试卷及已编辑的题框、净题内容将被移除，且无法撤销。")
        }
        .sheet(isPresented: $showPrintPreview) {
            let exportInputs: [ExamDocumentExporter.ExportSheetInput] = sheets.compactMap { sheet in
                guard let doc = sheet.extractedDoc, doc.questions.contains(where: \.isIncluded) else { return nil }
                return ExamDocumentExporter.ExportSheetInput(title: sheet.title, page: sheet.page, document: doc)
            }
            let defaultTitle: String = {
                if exportInputs.count == 1, let first = exportInputs.first?.title, !first.isEmpty {
                    return "\(first) · 错题重做练习卷"
                }
                return "错题重做练习卷"
            }()
            ExamWorksheetPreviewSheet(
                sheets: exportInputs,
                defaultTitle: defaultTitle,
                revealExportsInFinder: revealExportsInFinder,
                onExportComplete: { msg in globalMessage = msg },
                onDismiss: { showPrintPreview = false }
            )
        }
    }

    // MARK: - Top Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            if activeTab == .workbench {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showLeftCastPane.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(showLeftCastPane ? "隐藏左侧扫码投屏栏" : "显示左侧扫码投屏栏")
            }

            Image(systemName: "sparkles.rectangle.stack")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)

            // Primary Mode Switcher: Scan/Crop Workbench vs My Question Bank
            HStack(spacing: 2) {
                tabButton(.workbench, title: "拍切工作台", icon: "scissors")
                tabButton(
                    .bank,
                    title: bankStats.totalQuestions > 0 ? "我的题库 (\(bankStats.totalQuestions))" : "我的题库",
                    icon: "books.vertical"
                )
            }
            .padding(2)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Compact live cast indicator
            if activeTab == .workbench {
                Button {
                    showQRPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(castSession.livePreviewImage != nil ? Color.red : (castSession.isRunning ? Color.green : Color.orange))
                            .frame(width: 7, height: 7)
                        Text(castSession.isRunning ? "手机扫码就绪" : "扫码未就绪")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showQRPopover, arrowEdge: .bottom) {
                    qrPopoverContent
                }
            }

            // Recognition & grading service config popover
            Button {
                volcConfig = ExamVolcMarkClient.loadSavedConfig()
                showVolcConfigPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(isVolcAnyActive ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                    Text(
                        isVolcAnyActive
                            ? (volcConfig.defaultMode == .fullMark && isVolcMarkActive ? "整页批改" : "智能切题")
                            : "配置识别服务"
                    )
                    .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    (isVolcAnyActive ? Color.green.opacity(0.10) : Color.primary.opacity(0.06)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .help("配置智能切题与单题/整页批改服务")
            .popover(isPresented: $showVolcConfigPopover, arrowEdge: .bottom) {
                volcConfigPopoverContent
            }

            Spacer()

            if activeTab == .workbench {
                if let sheet = activeSheet, sheet.isCutting || sheet.isExtractingAI || sheet.isExtractingSingleRegion || sheet.isVolcMarking || isLoadingImage {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(busyLabel(for: sheet))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if isExporting {
                    ProgressView().controlSize(.small).accessibilityLabel("正在导出")
                }

                Button("粘贴", systemImage: "doc.on.clipboard") {
                    pasteImageFromClipboard()
                }
                .keyboardShortcut("v", modifiers: .command)
                .disabled(isExporting)
                .help("从剪贴板粘贴试卷图片 (⌘V)")

                Button("打开照片", systemImage: "folder") { isPicking = true }
                    .disabled(isExporting)

                if let sheet = activeSheet {
                    if isVolcMarkActive {
                        Button {
                            runVolcHomeworkMark(for: sheet.id)
                        } label: {
                            Label("整页批改", systemImage: "checkmark.seal")
                        }
                        .disabled(sheet.isVolcMarking || isExporting)
                        .help("对本页所有题目判对错并生成参考答案与解析")
                    }

                    Menu {
                        if isVolcCutActive {
                            Button("智能切题（快速）", systemImage: "scissors") {
                                runVolcCut(for: sheet.id)
                            }
                        }
                        if isVolcMarkActive {
                            Button("整页批改（判对错 + 解析）", systemImage: "checkmark.seal") {
                                runVolcHomeworkMark(for: sheet.id)
                            }
                            Toggle("整页批改开启跨栏续题", isOn: $volcCrossJudgeEnabled)
                        }
                        if isVolcAnyActive {
                            Divider()
                        }
                        Button("本地离线切原图（Vision OCR）", systemImage: "desktopcomputer") {
                            let allowRectify = sheet.extractedDoc == nil && !sheet.isExtractingAI && !sheet.isExtractingSingleRegion
                            runCutRegions(for: sheet.id, preferCloud: false, allowPerspectiveRectification: allowRectify)
                        }
                        if ExamVLMExtractor.isConfigured {
                            Divider()
                            Button("后台并行重识（阿里云 OCR + VLM 净题）", systemImage: "arrow.triangle.2.circlepath") {
                                runLegacyParallelExtraction(for: sheet.id)
                            }
                            Button("仅阿里云 OCR 切原图", systemImage: "bolt.horizontal.circle") {
                                let allowRectify = sheet.extractedDoc == nil && !sheet.isExtractingAI && !sheet.isExtractingSingleRegion
                                runCutRegions(for: sheet.id, preferCloud: true, allowPerspectiveRectification: allowRectify)
                            }
                            Button("仅重新 VLM 净题提取（整页）", systemImage: "sparkles") {
                                runAIExtraction(for: sheet.id)
                            }
                        }
                    } label: {
                        Label("重新识别", systemImage: "arrow.clockwise")
                    }
                    .disabled(isExporting)
                }

                Button {
                    showPrintPreview = true
                } label: {
                    Label(
                        totalIncludedQuestionsCount > 0 ? "排版打印 (\(totalIncludedQuestionsCount)题)" : "排版打印",
                        systemImage: "printer"
                    )
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!isAnyExportableCleanReady || isExporting)
                .help("预览 A4 错题卷排版、调整配图白底净化并直接打印或保存 PDF (⌘P)")

                Menu {
                    Button("排版预览与打印 (A4 PDF)…", systemImage: "doc.richtext") {
                        showPrintPreview = true
                    }
                    .disabled(!isAnyExportableCleanReady)

                    let mdTitle = includedSheetsCount > 1
                        ? "直接导出 Markdown + 净化配图（\(includedSheetsCount) 页共 \(totalIncludedQuestionsCount) 题）"
                        : "直接导出 Markdown + 净化配图文件夹"
                    Button(mdTitle, systemImage: "doc.text") {
                        exportCleanDocuments(asPDF: false)
                    }
                    .disabled(!isAnyExportableCleanReady)

                    Divider()

                    Button("导出当前页原图切题 (PNG)", systemImage: "photo.on.rectangle.angled") {
                        exportActiveOriginalPNGs()
                    }
                    .disabled((activeSheet?.regions.isEmpty ?? true))
                } label: {
                    Label("更多导出", systemImage: "square.and.arrow.up")
                }
                .disabled((!isAnyExportableCleanReady && (activeSheet?.regions.isEmpty ?? true)) || isExporting)
            } else {
                Button("去拍新试卷", systemImage: "plus.viewfinder") {
                    activeTab = .workbench
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func tabButton(_ tab: WorkbenchTab, title: String, icon: String) -> some View {
        let selected = (activeTab == tab)
        return Button {
            activeTab = tab
            if tab == .bank {
                bankRefreshToken += 1
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func busyLabel(for sheet: ExamSheetItem) -> String {
        if isLoadingImage { return "正在载入试卷…" }
        if sheet.isVolcMarking { return sheet.volcProgressText ?? "智能批改中…" }
        if sheet.isExtractingSingleRegion { return "正在单题 AI 净题…" }
        if sheet.isCutting && sheet.isExtractingAI { return "并行切框 + AI 净题中…" }
        if sheet.isCutting { return "正在极速切题框…" }
        if sheet.isExtractingAI { return "AI 正在去手写提题…" }
        return "处理中…"
    }

    private var qrPopoverContent: some View {
        VStack(spacing: 10) {
            Text("手机微信 / 浏览器扫码拍卷")
                .font(.headline)
            if let qr = castSession.qrCodeImage {
                Image(nsImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 210, height: 210)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
            }
            Text(castSession.lanURLString)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            HStack {
                Button("复制地址") {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(castSession.lanURLString, forType: .string)
                    globalMessage = "已复制局域网拍卷地址。"
                }
                Button("刷新二维码") {
                    castSession.refresh()
                }
            }
            .controlSize(.small)
        }
        .padding(16)
        .frame(width: 270)
    }

    private var volcConfigPopoverContent: some View {
        let hasKey = !volcConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasBot = !volcConfig.botId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("识别与批改服务配置", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                if isVolcAnyActive {
                    Text(isVolcMarkActive ? "切题+批改就绪" : "智能切题就绪")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API Key（必填 · 解锁智能切题）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if revealVolcAPIKey {
                        TextField("粘贴 API Key", text: $volcConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                    } else {
                        SecureField("粘贴 API Key", text: $volcConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                    }
                    Button {
                        revealVolcAPIKey.toggle()
                    } label: {
                        Image(systemName: revealVolcAPIKey ? "eye.slash" : "eye")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(revealVolcAPIKey ? "隐藏 API Key" : "显示 API Key")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Bot ID（选填 · 解锁单题/整页批改）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("例如：7662576113400022566", text: $volcConfig.botId)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("默认进图模式")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("", selection: $volcConfig.defaultMode) {
                    ForEach(ExamVolcDefaultMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!hasBot)
            }

            Toggle("进图自动识别", isOn: $volcConfig.enabled)
                .font(.caption)

            if hasBot {
                Toggle("整页批改开启跨栏续题（双栏试卷开启）", isOn: $volcConfig.enableCrossJudge)
                    .font(.caption)
            }

            Text("默认「智能切题」快速完成去畸变、分题、去手写净题与配图提取；需要判分或讲解时，可按需点击单题「批改/解析」或顶部「整页批改」。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("清除", role: .destructive) {
                    ExamVolcMarkClient.clearSavedConfig()
                    volcConfig = ExamVolcMarkClient.loadSavedConfig()
                    volcCrossJudgeEnabled = ExamVolcMarkClient.defaultCrossJudgeEnabled
                    globalMessage = "已清除本机服务配置。"
                }
                .controlSize(.small)

                Spacer()

                Button("保存") {
                    if !hasBot { volcConfig.defaultMode = .cutFirst }
                    ExamVolcMarkClient.saveConfig(volcConfig)
                    volcConfig = ExamVolcMarkClient.loadSavedConfig()
                    volcCrossJudgeEnabled = volcConfig.enableCrossJudge
                    showVolcConfigPopover = false
                    globalMessage = volcConfig.isCutReady ? "已保存识别服务配置，拖入或打开试卷即可识别。" : "已保存配置（当前未启用自动运行）。"
                }
                .controlSize(.small)
                .disabled(!hasKey)

                if let sheet = activeSheet {
                    Button(volcConfig.defaultMode == .fullMark && hasBot ? "保存并整页批改" : "保存并切当前页") {
                        volcConfig.enabled = true
                        if !hasBot { volcConfig.defaultMode = .cutFirst }
                        ExamVolcMarkClient.saveConfig(volcConfig)
                        volcConfig = ExamVolcMarkClient.loadSavedConfig()
                        volcCrossJudgeEnabled = volcConfig.enableCrossJudge
                        showVolcConfigPopover = false
                        if volcConfig.defaultMode == .fullMark && hasBot {
                            runVolcHomeworkMark(for: sheet.id)
                        } else {
                            runVolcCut(for: sheet.id)
                        }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasKey)
                }
            }
        }
        .padding(16)
        .frame(width: 375)
    }

    // MARK: - Left Column: Mobile Scan-Cast Receiver + Multi-Page Sheet Queue

    private var leftCastAndPagesPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top section: Live camera preview OR compact QR card
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("手机扫码拍卷", systemImage: "qrcode.viewfinder")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button {
                        castSession.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新局域网地址与二维码")
                }

                if let live = castSession.livePreviewImage {
                    VStack(spacing: 8) {
                        Image(nsImage: live)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 190)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(alignment: .topLeading) {
                                Text("LIVE")
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.red, in: Capsule())
                                    .padding(6)
                            }
                        Button {
                            castSession.captureLiveFrame()
                        } label: {
                            Label("定格并并行识别", systemImage: "camera.aperture")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                } else {
                    VStack(spacing: 8) {
                        if let qr = castSession.qrCodeImage {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: sheets.isEmpty ? 156 : 124, height: sheets.isEmpty ? 156 : 124)
                                .padding(8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                                .onTapGesture { showQRPopover = true }
                                .help("点击放大二维码")
                        }
                        Text(castSession.statusText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Button {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(castSession.lanURLString, forType: .string)
                            globalMessage = "已复制扫码拍卷地址。"
                        } label: {
                            HStack(spacing: 4) {
                                Text(castSession.lanURLString)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 9.5))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.05), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Divider()

            // Bottom section: Multi-page captured sheets queue
            HStack {
                Text("本轮试卷页（\(sheets.count)）")
                    .font(.subheadline.weight(.bold))
                Spacer()
                if sheets.count > 1 {
                    Button("清空") {
                        showClearAllConfirmation = true
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }

            if sheets.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("手机扫码连拍正反多页，或拖入 / 粘贴照片，页面会自动排在这里并支持合并导出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(Array(sheets.enumerated()), id: \.element.id) { idx, sheet in
                            sheetThumbnailCard(index: idx, sheet: sheet)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if !globalMessage.isEmpty {
                Text(globalMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sheetThumbnailCard(index: Int, sheet: ExamSheetItem) -> some View {
        let isActive = (sheet.id == activeSheet?.id)
        let includedCount = sheet.extractedDoc?.questions.filter(\.isIncluded).count ?? 0
        let totalAI = sheet.extractedDoc?.questions.count ?? 0

        return HStack(spacing: 8) {
            Image(decorative: sheet.page.previewImage, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    Text("P\(index + 1)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(isActive ? Color.accentColor : Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                        .padding(2)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(sheet.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 4) {
                    if sheet.isCutting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("\(sheet.regions.count) 框")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.blue.opacity(0.10), in: Capsule())
                    }

                    if sheet.isExtractingAI || sheet.isExtractingSingleRegion || sheet.isVolcMarking {
                        ProgressView().controlSize(.mini)
                    } else if totalAI > 0 {
                        let wrongCount = sheet.extractedDoc?.questions.filter { $0.gradingStatus == .wrong }.count ?? 0
                        if wrongCount > 0 {
                            Text("\(wrongCount) 错题")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.red.opacity(0.12), in: Capsule())
                        }
                        Text("\(includedCount)/\(totalAI) 净题")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.12), in: Capsule())
                    } else if sheet.extractError != nil {
                        Text("AI 失败")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.orange)
                    }
                }
            }

            Spacer(minLength: 2)

            Button {
                removeSheet(id: sheet.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("移除此页")
        }
        .padding(7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isActive ? Color.accentColor.opacity(0.7) : Color.clear, lineWidth: 1.2)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectSheet(sheet.id)
        }
    }

    // MARK: - Center Column: Original Exam Image + Draggable OCR Question Boxes + Figure Boxes

    private var centerCanvasPane: some View {
        Group {
            if let sheetIdx = activeSheetIndex {
                let sheet = sheets[sheetIdx]
                VStack(spacing: 0) {
                    centerCanvasHeader(sheetIdx: sheetIdx, sheet: sheet)
                    Divider()
                    GeometryReader { geometry in
                        let available = CGSize(width: max(1, geometry.size.width - 28), height: max(1, geometry.size.height - 28))
                        let image = sheet.page.previewImage
                        let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
                        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)

                        ZStack(alignment: .topLeading) {
                            Image(decorative: image, scale: 1)
                                .resizable()
                                .frame(width: size.width, height: size.height)
                                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)

                            // Original question bounding boxes (Aliyun 0.9s OCR / local Vision)
                            if showOriginalBoxes {
                                ForEach(sheets[sheetIdx].regions.indices, id: \.self) { rIdx in
                                    let region = sheets[sheetIdx].regions[rIdx]
                                    let isSelected = (selectedRegionId == region.id)
                                    let boundsBinding = Binding<CGRect>(
                                        get: {
                                            guard sheets.indices.contains(sheetIdx),
                                                  sheets[sheetIdx].regions.indices.contains(rIdx) else { return .zero }
                                            return sheets[sheetIdx].regions[rIdx].bounds
                                        },
                                        set: { next in
                                            guard sheets.indices.contains(sheetIdx),
                                                  sheets[sheetIdx].regions.indices.contains(rIdx) else { return }
                                            sheets[sheetIdx].regions[rIdx].bounds = next
                                        }
                                    )
                                    ExamCropFrame(
                                        bounds: boundsBinding,
                                        title: region.displayTitle,
                                        needsReview: region.needsReview,
                                        kind: region.kind,
                                        canvas: size,
                                        isSelected: isSelected
                                    ) {
                                        selectRegionAndSyncQuestion(region, in: sheets[sheetIdx])
                                    }

                                    if region.continuationBounds != nil {
                                        let contBinding = Binding<CGRect>(
                                            get: {
                                                guard sheets.indices.contains(sheetIdx),
                                                      sheets[sheetIdx].regions.indices.contains(rIdx),
                                                      let cont = sheets[sheetIdx].regions[rIdx].continuationBounds else { return .zero }
                                                return cont
                                            },
                                            set: { next in
                                                guard sheets.indices.contains(sheetIdx),
                                                      sheets[sheetIdx].regions.indices.contains(rIdx) else { return }
                                                sheets[sheetIdx].regions[rIdx].continuationBounds = next
                                            }
                                        )
                                        ExamCropFrame(
                                            bounds: contBinding,
                                            title: "\(region.displayTitle) 续题",
                                            needsReview: region.needsReview,
                                            kind: region.kind,
                                            canvas: size,
                                            isSelected: isSelected
                                        ) {
                                            selectRegionAndSyncQuestion(region, in: sheets[sheetIdx])
                                        }
                                    }
                                }
                            }

                            // AI figure crop boxes (teal)
                            if showFigureBoxes, let doc = sheets[sheetIdx].extractedDoc {
                                ForEach(doc.questions.indices, id: \.self) { qIdx in
                                    let q = doc.questions[qIdx]
                                    let isSelectedQ = (q.id == selectedQuestionId)
                                    ForEach(q.figureBoxes.indices, id: \.self) { fIdx in
                                        let figBinding = Binding<CGRect>(
                                            get: {
                                                guard sheets.indices.contains(sheetIdx),
                                                      let d = sheets[sheetIdx].extractedDoc,
                                                      d.questions.indices.contains(qIdx),
                                                      d.questions[qIdx].figureBoxes.indices.contains(fIdx) else { return .zero }
                                                return d.questions[qIdx].figureBoxes[fIdx].cgRect
                                            },
                                            set: { nextRect in
                                                guard sheets.indices.contains(sheetIdx),
                                                      sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true,
                                                      sheets[sheetIdx].extractedDoc?.questions[qIdx].figureBoxes.indices.contains(fIdx) == true else { return }
                                                sheets[sheetIdx].extractedDoc?.questions[qIdx].figureBoxes[fIdx] = ExamNormalizedBox(rect: nextRect)
                                            }
                                        )
                                        ExamCropFrame(
                                            bounds: figBinding,
                                            title: "\(q.displayHeader) 配图\(fIdx + 1)",
                                            needsReview: false,
                                            kind: .readingPassage,
                                            canvas: size,
                                            isSelected: isSelectedQ
                                        ) {
                                            selectQuestionAndSyncRegion(q, in: sheets[sheetIdx])
                                        }
                                    }
                                }
                            }

                            // Handwritten grading marks (green ✓ / red ✗ from Volcengine Homework Correction)
                            if showAnswerMarks, let doc = sheets[sheetIdx].extractedDoc {
                                ForEach(doc.questions) { q in
                                    ForEach(q.answerMarks) { mark in
                                        let rect = mark.box.cgRect
                                        let w = max(14, rect.width * size.width)
                                        let h = max(14, rect.height * size.height)
                                        let color: Color = mark.isCorrect ? .green : .red
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(color.opacity(0.10))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .stroke(color.opacity(0.85), lineWidth: 1.5)
                                            )
                                            .overlay(alignment: .topTrailing) {
                                                Image(systemName: mark.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(.white, color)
                                                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                                    .offset(x: 8, y: -8)
                                            }
                                            .frame(width: w, height: h)
                                            .position(x: rect.midX * size.width, y: rect.midY * size.height)
                                            .onTapGesture {
                                                selectQuestionAndSyncRegion(q, in: sheets[sheetIdx])
                                            }
                                    }
                                }
                            }
                        }
                        .frame(width: size.width, height: size.height)
                        .coordinateSpace(name: "exam-crop-canvas")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Color(nsColor: .underPageBackgroundColor))

                    Divider()
                    centerSelectedRegionBar(sheetIdx: sheetIdx, sheet: sheet)
                }
            } else {
                emptyCenterPlaceholder
            }
        }
    }

    private func centerCanvasHeader(sheetIdx: Int, sheet: ExamSheetItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("原图题框 · \(sheet.title)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(sheet.cutSourceLabel ?? (sheet.isCutting ? "正在识别原图题框…" : "等待识别"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Toggle(isOn: $showOriginalBoxes) {
                Text("原图框 (\(sheet.regions.count))")
                    .font(.caption)
            }
            .toggleStyle(.checkbox)

            let figCount = sheet.extractedDoc?.questions.reduce(0) { $0 + $1.figureBoxes.count } ?? 0
            Toggle(isOn: $showFigureBoxes) {
                Text("配图框 (\(figCount))")
                    .font(.caption)
            }
            .toggleStyle(.checkbox)

            let markCount = sheet.extractedDoc?.questions.reduce(0) { $0 + $1.answerMarks.count } ?? 0
            if markCount > 0 {
                Toggle(isOn: $showAnswerMarks) {
                    Text("批改标 (\(markCount))")
                        .font(.caption)
                }
                .toggleStyle(.checkbox)
            }

            Button {
                rotateActiveSheetClockwise(sheetIdx: sheetIdx)
            } label: {
                Image(systemName: "rotate.right")
            }
            .buttonStyle(.borderless)
            .help("顺时针旋转 90° 并重新识别")
            .disabled(sheet.isCutting || sheet.isExtractingAI || sheet.isVolcMarking)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func centerSelectedRegionBar(sheetIdx: Int, sheet: ExamSheetItem) -> some View {
        HStack(spacing: 8) {
            Button("添加题框", systemImage: "plus") {
                addRegion(to: sheetIdx)
            }
            .controlSize(.small)

            if let rIdx = sheet.regions.firstIndex(where: { $0.id == selectedRegionId }) {
                let region = sheet.regions[rIdx]
                Divider().frame(height: 14)

                Stepper("第 \(region.number) 题", value: Binding(
                    get: {
                        guard sheets.indices.contains(sheetIdx),
                              sheets[sheetIdx].regions.indices.contains(rIdx) else { return 1 }
                        return sheets[sheetIdx].regions[rIdx].number
                    },
                    set: { next in
                        guard sheets.indices.contains(sheetIdx),
                              sheets[sheetIdx].regions.indices.contains(rIdx) else { return }
                        sheets[sheetIdx].regions[rIdx].number = next
                    }
                ), in: 0...999)
                .controlSize(.small)

                if isVolcMarkActive {
                    Button("单题批改/解析", systemImage: "checkmark.seal") {
                        runSingleRegionVolcMark(region: region, sheetId: sheet.id)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(sheet.isVolcMarking)
                    .help("仅裁出本题进行智能批改与解析")
                } else if ExamVLMExtractor.isConfigured {
                    Button("只提此题净题", systemImage: "sparkles") {
                        runSingleRegionAIExtraction(region: region, sheetId: sheet.id)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(sheet.isExtractingSingleRegion)
                    .help("只裁出这道题的原图送给 AI 去手写")
                }

                Button(region.continuationBounds == nil ? "加续题框" : "删续题框") {
                    toggleContinuation(for: rIdx, in: sheetIdx)
                }
                .controlSize(.small)

                Button(role: .destructive) {
                    sheets[sheetIdx].regions.remove(at: rIdx)
                    selectedRegionId = sheets[sheetIdx].regions.first?.id
                } label: {
                    Image(systemName: "trash")
                }
                .controlSize(.small)
                .help("删除选中题框")
            } else {
                Text("点击画布上的题框可微调、单题 AI 提题或双向定位右栏净题")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var emptyCenterPlaceholder: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.viewfinder")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.tint)
            Text("手机扫码拍卷，或拖入 / 粘贴试卷照片")
                .font(.title3.weight(.semibold))
            Text("手机扫左侧二维码拍完即传：中栏 0.9 秒自动切出精准原图题框，右栏同步 AI 去手写提取纯净题目，支持连拍多页合并导出 A4 错题卷。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 10) {
                Button("打开照片", systemImage: "folder") { isPicking = true }
                    .buttonStyle(.borderedProminent)
                Button("粘贴剪贴板图片 (⌘V)", systemImage: "doc.on.clipboard") {
                    pasteImageFromClipboard()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    // MARK: - Right Column: AI Clean Structured Questions

    private var rightCleanQuestionsPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let sheetIdx = activeSheetIndex {
                let sheet = sheets[sheetIdx]
                if let doc = sheet.extractedDoc {
                    let selectedCount = doc.questions.filter(\.isIncluded).count
                    let correctCount = doc.questions.filter { $0.gradingStatus == .correct }.count
                    let wrongCount = doc.questions.filter { $0.gradingStatus == .wrong }.count
                    let hasGrading = doc.questions.contains { $0.gradingStatus != nil }

                    VStack(alignment: .leading, spacing: 8) {
                        // Row 1: Title + Subject Pill + Selection Actions (never clipped)
                        HStack(spacing: 6) {
                            Text(hasGrading ? "作业批改与净题" : "AI 结构化净题")
                                .font(.headline)
                                .lineLimit(1)
                            if let subject = doc.subjectName {
                                let tag = [doc.departmentName, subject].compactMap { $0 }.joined(separator: "·")
                                Text(tag)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                                    .fixedSize()
                            }
                            Spacer(minLength: 4)
                            if wrongCount > 0 {
                                Button("只选错题") {
                                    for i in 0..<(sheets[sheetIdx].extractedDoc?.questions.count ?? 0) {
                                        let isWrong = sheets[sheetIdx].extractedDoc?.questions[i].gradingStatus == .wrong
                                        sheets[sheetIdx].extractedDoc?.questions[i].isIncluded = isWrong
                                    }
                                }
                                .controlSize(.small)
                                .fixedSize()
                            }
                            Button(selectedCount == doc.questions.count ? "全不选" : "全选") {
                                let target = selectedCount != doc.questions.count
                                for i in 0..<(sheets[sheetIdx].extractedDoc?.questions.count ?? 0) {
                                    sheets[sheetIdx].extractedDoc?.questions[i].isIncluded = target
                                }
                            }
                            .controlSize(.small)
                            .fixedSize()
                        }

                        // Row 2: Filter Pills (when graded) + Compact Timing/Token Stats
                        HStack(spacing: 6) {
                            if hasGrading {
                                filterPill(.all, label: "全部 \(doc.questions.count)", tint: .accentColor)
                                filterPill(.wrongOnly, label: "错 \(wrongCount)", tint: .red)
                                filterPill(.correctOnly, label: "对 \(correctCount)", tint: .green)
                            } else {
                                Text("\(doc.modelName) · 已选 \(selectedCount)/\(doc.questions.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(String(format: "%.1fs", Double(doc.durationMs) / 1000.0))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Divider()

                    let visibleIndices: [Int] = doc.questions.indices.filter { idx in
                        guard hasGrading else { return true }
                        switch questionFilter {
                        case .all: return true
                        case .wrongOnly: return doc.questions[idx].gradingStatus == .wrong
                        case .correctOnly: return doc.questions[idx].gradingStatus == .correct
                        }
                    }

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 10) {
                                if !doc.passages.isEmpty {
                                    ForEach(doc.passages.indices, id: \.self) { pIdx in
                                        let passage = doc.passages[pIdx]
                                        let isEditingPassage = (editingPassageId == passage.id)
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Label(
                                                    passage.title.isEmpty ? "共享阅读材料" : "阅读材料 · \(passage.title)",
                                                    systemImage: "doc.text"
                                                )
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.teal)
                                                Spacer()
                                                Button(isEditingPassage ? "完成" : "编辑") {
                                                    editingPassageId = isEditingPassage ? nil : passage.id
                                                }
                                                .font(.caption2)
                                                .buttonStyle(.borderless)
                                                .foregroundStyle(.teal)
                                            }
                                            if isEditingPassage {
                                                TextField("材料标题（可选）", text: Binding(
                                                    get: {
                                                        guard sheets.indices.contains(sheetIdx),
                                                              sheets[sheetIdx].extractedDoc?.passages.indices.contains(pIdx) == true else { return "" }
                                                        return sheets[sheetIdx].extractedDoc?.passages[pIdx].title ?? ""
                                                    },
                                                    set: { next in
                                                        guard sheets.indices.contains(sheetIdx),
                                                              sheets[sheetIdx].extractedDoc?.passages.indices.contains(pIdx) == true else { return }
                                                        sheets[sheetIdx].extractedDoc?.passages[pIdx].title = next
                                                    }
                                                ))
                                                .textFieldStyle(.roundedBorder)
                                                .font(.caption)

                                                TextEditor(text: Binding(
                                                    get: {
                                                        guard sheets.indices.contains(sheetIdx),
                                                              sheets[sheetIdx].extractedDoc?.passages.indices.contains(pIdx) == true else { return "" }
                                                        return sheets[sheetIdx].extractedDoc?.passages[pIdx].content ?? ""
                                                    },
                                                    set: { next in
                                                        guard sheets.indices.contains(sheetIdx),
                                                              sheets[sheetIdx].extractedDoc?.passages.indices.contains(pIdx) == true else { return }
                                                        sheets[sheetIdx].extractedDoc?.passages[pIdx].content = next
                                                    }
                                                ))
                                                .font(.caption)
                                                .frame(minHeight: 72, maxHeight: 180)
                                                .scrollContentBackground(.hidden)
                                                .padding(6)
                                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                            } else {
                                                Text(passage.content)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(4)
                                            }
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if !isEditingPassage {
                                                editingPassageId = passage.id
                                            }
                                        }
                                    }
                                }

                                if visibleIndices.isEmpty {
                                    VStack(spacing: 6) {
                                        Text(questionFilter == .wrongOnly ? "本页没有错题 🎉" : "当前筛选下暂无题目")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.secondary)
                                        Button("查看全部题目") {
                                            questionFilter = .all
                                        }
                                        .controlSize(.small)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 32)
                                } else {
                                    ForEach(visibleIndices, id: \.self) { qIdx in
                                        cleanQuestionCard(sheetIdx: sheetIdx, qIdx: qIdx)
                                            .id(doc.questions[qIdx].id)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .onChange(of: selectedQuestionId) { _, nextId in
                            if let nextId {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    proxy.scrollTo(nextId, anchor: .center)
                                }
                            }
                        }
                    }

                    if !sheet.statusNotice.isEmpty {
                        Text(sheet.statusNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                } else if sheet.isVolcMarking {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(sheet.volcProgressText ?? "正在提交智能批改任务…")
                            .font(.subheadline.weight(.medium))
                        Text("提交后将自动去畸变并切出原图题框，随后逐题回显手写批改结果与解析。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else if sheet.isExtractingAI || sheet.isExtractingSingleRegion {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(sheet.isExtractingSingleRegion ? "正在单题去手写提取…" : "正在用后台视觉模型去手写提取整页题目…")
                            .font(.subheadline.weight(.medium))
                        Text("通常需要 5–10 秒；此时你已经可以先在中栏检查或微调 0.9 秒切出的原图题框。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    let hasError = !(sheet.extractError ?? "").isEmpty
                    let canRunVolcCut = isVolcCutActive
                    let canRunVolcMark = isVolcMarkActive
                    let canRunVLM = ExamVLMExtractor.isConfigured
                    VStack(spacing: 12) {
                        Image(systemName: hasError ? "exclamationmark.triangle.fill" : (canRunVolcCut ? "scissors" : "sparkles"))
                            .font(.system(size: 30))
                            .foregroundStyle(hasError ? Color.orange : Color.accentColor)
                        Text(hasError ? (canRunVolcCut ? "切题或批改失败" : "AI 净题提取失败") : ((canRunVolcCut || canRunVLM) ? "准备提取纯净题目" : "尚未配置识别服务"))
                            .font(.headline)
                        Text(
                            hasError
                                ? (sheet.extractError ?? "")
                                : (canRunVolcCut
                                    ? "点击「智能切题」快速提取净题与配图，或按需对单题/整页发起批改与解析。"
                                    : (canRunVLM
                                        ? "可点击下方提取整页净题，或在中栏选中单个题框后点「只提此题净题」。"
                                        : "点击顶部「配置识别服务」填入 API Key 即可开启智能切题与净题。"))
                        )
                        .font(.caption)
                        .foregroundStyle(hasError ? .primary : .secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)

                        if canRunVolcCut {
                            HStack(spacing: 8) {
                                Button(hasError ? "重试智能切题" : "智能切题", systemImage: "scissors") {
                                    runVolcCut(for: sheet.id)
                                }
                                .buttonStyle(.borderedProminent)

                                if canRunVolcMark {
                                    Button("整页批改", systemImage: "checkmark.seal") {
                                        runVolcHomeworkMark(for: sheet.id)
                                    }
                                }
                            }
                        } else if canRunVLM {
                            Button(hasError ? "重试 AI 净题" : "开始 AI 整页净题", systemImage: "sparkles") {
                                runAIExtraction(for: sheet.id)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("配置识别服务", systemImage: "slider.horizontal.3") {
                                volcConfig = ExamVolcMarkClient.loadSavedConfig()
                                showVolcConfigPopover = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("AI 结构化净题区")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("试卷传入后，这里会自动呈现去掉学生手写与红笔批改的纯净题目、共享阅读材料与高精度配图。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            }
        }
        .padding(14)
    }

    private func cleanQuestionCard(sheetIdx: Int, qIdx: Int) -> some View {
        guard sheets.indices.contains(sheetIdx),
              let doc = sheets[sheetIdx].extractedDoc,
              doc.questions.indices.contains(qIdx) else { return AnyView(EmptyView()) }
        let sheet = sheets[sheetIdx]
        let q = doc.questions[qIdx]
        let isSelected = (selectedQuestionId == q.id)
        let isEditing = (editingQuestionId == q.id)
        let passage = q.passageId.flatMap { pid in doc.passages.first { $0.id == pid } }

        return AnyView(
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Toggle("", isOn: Binding(
                        get: {
                            guard sheets.indices.contains(sheetIdx),
                                  sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return true }
                            return sheets[sheetIdx].extractedDoc?.questions[qIdx].isIncluded ?? true
                        },
                        set: { next in
                            guard sheets.indices.contains(sheetIdx),
                                  sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return }
                            sheets[sheetIdx].extractedDoc?.questions[qIdx].isIncluded = next
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)

                    Text(q.displayHeader)
                        .font(.subheadline.weight(.bold))

                    Text(q.type)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())

                    if let status = q.gradingStatus {
                        gradingBadge(for: status)
                    } else if sheet.gradingQuestionIds.contains(q.id) {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text("批改中")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(spacing: 4) {
                            Button {
                                markWorkbenchQuestionManually(sheetIdx: sheetIdx, qIdx: qIdx, status: .correct)
                            } label: {
                                Image(systemName: "checkmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                            .buttonStyle(.borderless)
                            .help("手动标为做对（免费，同步入题库）")

                            Button {
                                markWorkbenchQuestionManually(sheetIdx: sheetIdx, qIdx: qIdx, status: .wrong)
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .help("手动标为错题（免费，自动收入错题本）")

                            if isVolcMarkActive {
                                Button {
                                    runSingleQuestionVolcMark(questionId: q.id, sheetId: sheet.id)
                                } label: {
                                    Label("批改/解析", systemImage: "checkmark.seal")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.indigo)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.indigo.opacity(0.10), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("仅对本题调用智能批改与解析")
                            }
                        }
                    }

                    if passage != nil {
                        Text("含材料")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }

                    Spacer(minLength: 4)

                    Button {
                        if isEditing {
                            editingQuestionId = nil
                            syncWorkbenchQuestionEditToBank(sheetIdx: sheetIdx, qIdx: qIdx)
                        } else {
                            selectQuestionAndSyncRegion(q, in: sheet)
                            editingQuestionId = q.id
                        }
                    } label: {
                        if isEditing {
                            Text("完成")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        } else {
                            Image(systemName: "pencil")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                    .help(isEditing ? "完成编辑" : "编辑题号、题干与选项")

                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(q.plainText(passage: passage), forType: .string)
                        sheets[sheetIdx].statusNotice = "已复制「\(q.displayHeader)」纯文本到剪贴板。"
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("复制本题纯文本")
                }

                if isEditing {
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            Text("题号")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TextField("1", text: Binding(
                                get: {
                                    guard sheets.indices.contains(sheetIdx),
                                          sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return "" }
                                    return sheets[sheetIdx].extractedDoc?.questions[qIdx].number ?? ""
                                },
                                set: { next in
                                    guard sheets.indices.contains(sheetIdx),
                                          sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return }
                                    sheets[sheetIdx].extractedDoc?.questions[qIdx].number = next
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .frame(width: 54)
                        }

                        HStack(spacing: 4) {
                            Text("题型")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TextField("题目", text: Binding(
                                get: {
                                    guard sheets.indices.contains(sheetIdx),
                                          sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return "" }
                                    return sheets[sheetIdx].extractedDoc?.questions[qIdx].type ?? ""
                                },
                                set: { next in
                                    guard sheets.indices.contains(sheetIdx),
                                          sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return }
                                    sheets[sheetIdx].extractedDoc?.questions[qIdx].type = next
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                            .frame(width: 88)
                        }

                        Menu {
                            ForEach(["选择题", "填空题", "计算题", "判断题", "阅读理解", "应用题", "解答题", "简答题"], id: \.self) { preset in
                                Button(preset) {
                                    if sheets.indices.contains(sheetIdx),
                                       sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true {
                                        sheets[sheetIdx].extractedDoc?.questions[qIdx].type = preset
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "chevron.down.circle")
                                .font(.caption)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("快速选择常用题型")

                        Spacer()
                    }

                    TextEditor(text: Binding(
                        get: {
                            guard sheets.indices.contains(sheetIdx),
                                  sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return "" }
                            return sheets[sheetIdx].extractedDoc?.questions[qIdx].stem ?? ""
                        },
                        set: { next in
                            guard sheets.indices.contains(sheetIdx),
                                  sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return }
                            sheets[sheetIdx].extractedDoc?.questions[qIdx].stem = next
                        }
                    ))
                    .font(.system(size: 12.5))
                    .frame(minHeight: 54, maxHeight: 120)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                } else {
                    let structured = q.resolvedStructured(passage: passage)
                    let figureImages: [NSImage] = q.figureBoxes.compactMap { figBox -> NSImage? in
                        guard let rawFig = ExamDocumentExporter.cropFigurePreview(figBox, from: sheet.page) else { return nil }
                        let cacheKey = "\(sheet.id.uuidString)_\(Int(figBox.x1 * 1000))_\(Int(figBox.y1 * 1000))_\(Int(figBox.x2 * 1000))_\(Int(figBox.y2 * 1000))"
                        let cleaned = ExamFigureCleaner.cleanPreviewCached(cacheKey: cacheKey, image: rawFig)
                        return NSImage(cgImage: cleaned, size: NSSize(width: cleaned.width, height: cleaned.height))
                    }
                    ExamStructuredStemView(structured: structured, figureImages: figureImages, compact: true)
                }

                if isEditing {
                    if !q.options.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(q.options.indices, id: \.self) { optIdx in
                                HStack(spacing: 6) {
                                    TextField("选项", text: Binding(
                                        get: {
                                            guard sheets.indices.contains(sheetIdx),
                                                  let doc = sheets[sheetIdx].extractedDoc,
                                                  doc.questions.indices.contains(qIdx),
                                                  doc.questions[qIdx].options.indices.contains(optIdx) else { return "" }
                                            return doc.questions[qIdx].options[optIdx]
                                        },
                                        set: { next in
                                            guard sheets.indices.contains(sheetIdx),
                                                  sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true,
                                                  sheets[sheetIdx].extractedDoc?.questions[qIdx].options.indices.contains(optIdx) == true else { return }
                                            sheets[sheetIdx].extractedDoc?.questions[qIdx].options[optIdx] = next
                                        }
                                    ))
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))

                                    Button {
                                        if sheets.indices.contains(sheetIdx),
                                           sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true,
                                           sheets[sheetIdx].extractedDoc?.questions[qIdx].options.indices.contains(optIdx) == true {
                                            sheets[sheetIdx].extractedDoc?.questions[qIdx].options.remove(at: optIdx)
                                        }
                                    } label: {
                                        Image(systemName: "minus.circle")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("删除此选项")
                                }
                            }
                        }
                        .padding(.leading, 4)
                    }

                    if !q.figureBoxes.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(q.figureBoxes.indices, id: \.self) { fIdx in
                                    let figBox = q.figureBoxes[fIdx]
                                    if let rawFig = ExamDocumentExporter.cropFigurePreview(figBox, from: sheet.page) {
                                        let cacheKey = "\(sheet.id.uuidString)_\(Int(figBox.x1 * 1000))_\(Int(figBox.y1 * 1000))_\(Int(figBox.x2 * 1000))_\(Int(figBox.y2 * 1000))"
                                        let fig = ExamFigureCleaner.cleanPreviewCached(cacheKey: cacheKey, image: rawFig)
                                        ZStack(alignment: .topTrailing) {
                                            Image(decorative: fig, scale: 1)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(maxHeight: 84)
                                                .padding(4)
                                                .background(Color.white, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                                                )
                                            Button {
                                                if sheets.indices.contains(sheetIdx),
                                                   sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true,
                                                   sheets[sheetIdx].extractedDoc?.questions[qIdx].figureBoxes.indices.contains(fIdx) == true {
                                                    sheets[sheetIdx].extractedDoc?.questions[qIdx].figureBoxes.remove(at: fIdx)
                                                }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(.white, .red)
                                            }
                                            .buttonStyle(.plain)
                                            .padding(2)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if isEditing {
                    HStack(spacing: 8) {
                        Button("添加配图框", systemImage: "photo.badge.plus") {
                            let defaultBox = q.questionBox ?? ExamNormalizedBox(x1: 0.45, y1: 0.25, x2: 0.85, y2: 0.45)
                            if sheets.indices.contains(sheetIdx),
                               sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true {
                                sheets[sheetIdx].extractedDoc?.questions[qIdx].figureBoxes.append(defaultBox)
                                showFigureBoxes = true
                            }
                        }
                        .controlSize(.small)

                        Button("添加选项", systemImage: "list.bullet.indent") {
                            if sheets.indices.contains(sheetIdx),
                               sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true {
                                let nextIndex = sheets[sheetIdx].extractedDoc?.questions[qIdx].options.count ?? 0
                                let letters = ["A", "B", "C", "D", "E", "F"]
                                let prefix = nextIndex < letters.count ? "\(letters[nextIndex]). " : "\(nextIndex + 1). "
                                sheets[sheetIdx].extractedDoc?.questions[qIdx].options.append(prefix)
                            }
                        }
                        .controlSize(.small)

                        Spacer()
                    }
                }

                if (q.answerSummary != nil && !(q.answerSummary ?? "").isEmpty) || (q.solution != nil && !(q.solution ?? "").isEmpty) {
                    let isExpanded = expandedSolutionIds.contains(q.id)
                    Divider().opacity(0.5)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if let summary = q.answerSummary, !summary.isEmpty {
                                Text("参考答案")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.indigo)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.indigo.opacity(0.10), in: Capsule())
                                Text(summary)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .textSelection(.enabled)
                            }
                            Spacer(minLength: 4)
                            if let solution = q.solution, !solution.isEmpty {
                                Button {
                                    if isExpanded {
                                        expandedSolutionIds.remove(q.id)
                                    } else {
                                        expandedSolutionIds.insert(q.id)
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(isExpanded ? "收起解析" : "解析")
                                            .font(.caption.weight(.medium))
                                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .foregroundStyle(.indigo)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if isExpanded {
                            let structuredSol = q.resolvedStructured(passage: passage).solution
                            if let structuredSol, !structuredSol.blocks.isEmpty {
                                ExamStructuredSolutionView(solution: structuredSol, showConciseAnswer: false, compact: true)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.indigo.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            } else if let solution = q.solution, !solution.isEmpty {
                                Text(solution)
                                    .font(.system(size: 12))
                                    .lineSpacing(3)
                                    .foregroundStyle(.primary.opacity(0.86))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.indigo.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.06) : (q.gradingStatus == .wrong ? Color.red.opacity(0.04) : Color(nsColor: .controlBackgroundColor)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isSelected ? Color.accentColor.opacity(0.65) : (q.gradingStatus == .wrong ? Color.red.opacity(0.32) : Color.primary.opacity(0.08)), lineWidth: isSelected ? 1.4 : 0.8)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                selectQuestionAndSyncRegion(q, in: sheet)
            }
        )
    }

    @ViewBuilder
    private func filterPill(_ filter: QuestionListFilter, label: String, tint: Color) -> some View {
        let active = (questionFilter == filter)
        Button {
            questionFilter = filter
        } label: {
            Text(label)
                .font(.caption2.weight(active ? .bold : .medium))
                .foregroundStyle(active ? .white : tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(active ? tint : tint.opacity(0.11), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: - Bottom Status Bar (Exclusive Home for Token Usage & Estimated Cost)

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            if let sheet = activeSheet, !sheet.statusNotice.isEmpty, activeTab == .workbench {
                Text(sheet.statusNotice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if !globalMessage.isEmpty {
                Text(globalMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(bankStats.totalQuestions > 0 ? "本地题库共 \(bankStats.totalQuestions) 题（错题 \(bankStats.wrongActiveCount)）" : "就绪")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                if let doc = activeSheet?.extractedDoc, activeTab == .workbench {
                    let pageTok = doc.totalTokens ?? 0
                    let pageCost = doc.estimatedCostYuan ?? 0
                    if pageTok > 0 || pageCost > 0 {
                        Text(formatUsageSummary(prefix: "本页", prompt: doc.promptTokens ?? 0, completion: doc.completionTokens ?? 0, total: pageTok, costYuan: pageCost))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if sessionTotalTokens > 0 || sessionEstimatedCostYuan > 0 {
                    if let doc = activeSheet?.extractedDoc, activeTab == .workbench,
                       ((doc.totalTokens ?? 0) > 0 || (doc.estimatedCostYuan ?? 0) > 0) {
                        Divider().frame(height: 10)
                    }
                    Text(formatUsageSummary(prefix: "本次会话", prompt: sessionPromptTokens, completion: sessionCompletionTokens, total: sessionTotalTokens, costYuan: sessionEstimatedCostYuan))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if activeTab == .bank || activeSheet?.extractedDoc == nil {
                    Text("Token: 0 · 预估成本 ¥0.000")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private func formatUsageSummary(prefix: String, prompt: Int, completion: Int, total: Int, costYuan: Double) -> String {
        if total > 0 {
            return String(format: "%@ Token: %d（输入 %d / 输出 %d）· 预估成本 ¥%.3f", prefix, total, prompt, completion, costYuan)
        }
        return String(format: "%@ Token: 0 · 预估成本 ¥%.3f", prefix, costYuan)
    }

    private func recordSessionUsage(promptTokens: Int, completionTokens: Int, totalTokens: Int, costYuan: Double) {
        sessionPromptTokens += max(0, promptTokens)
        sessionCompletionTokens += max(0, completionTokens)
        sessionTotalTokens += max(0, totalTokens)
        sessionEstimatedCostYuan += max(0, costYuan)
    }

    // MARK: - Bidirectional Selection Sync (Center <-> Right)

    private func selectRegionAndSyncQuestion(_ region: ExamRegion, in sheet: ExamSheetItem) {
        selectedRegionId = region.id
        if let doc = sheet.extractedDoc,
           let idx = ExamRegionMatcher.matchQuestionIndex(for: region, in: doc.questions, allRegions: sheet.regions) {
            selectedQuestionId = doc.questions[idx].id
        }
    }

    private func selectQuestionAndSyncRegion(_ question: ExamExtractedQuestion, in sheet: ExamSheetItem) {
        selectedQuestionId = question.id
        let allQuestions = sheet.extractedDoc?.questions ?? []
        if let idx = ExamRegionMatcher.matchRegionIndex(for: question, in: sheet.regions, allQuestions: allQuestions) {
            selectedRegionId = sheet.regions[idx].id
        }
    }

    private func selectSheet(_ id: UUID) {
        activeSheetId = id
        editingQuestionId = nil
        editingPassageId = nil
        questionFilter = .all
        if let sheet = sheets.first(where: { $0.id == id }) {
            selectedRegionId = sheet.regions.first?.id
            selectedQuestionId = sheet.extractedDoc?.questions.first?.id
        }
    }

    private func removeSheet(id: UUID) {
        volcMarkTasks[id]?.cancel()
        volcMarkTasks.removeValue(forKey: id)
        sheets.removeAll { $0.id == id }
        if activeSheetId == id {
            activeSheetId = sheets.last?.id
            selectedRegionId = activeSheet?.regions.first?.id
            selectedQuestionId = activeSheet?.extractedDoc?.questions.first?.id
        }
    }

    @ViewBuilder
    private func gradingBadge(for status: ExamGradingStatus) -> some View {
        switch status {
        case .correct:
            Label("正确", systemImage: "checkmark.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.12), in: Capsule())
        case .wrong:
            Label("错题", systemImage: "xmark.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.12), in: Capsule())
        case .unanswered:
            Text("未作答")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.07), in: Capsule())
        case .pending:
            Text("批改中")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.12), in: Capsule())
        }
    }

    // MARK: - Sheet Loading & Parallel Extraction Pipeline

    private func addSheetFromFile(_ url: URL) {
        isLoadingImage = true
        globalMessage = ""
        Task {
            defer { isLoadingImage = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    return try ExamCropDetector.loadFast(url)
                }.value
                let title = url.deletingPathExtension().lastPathComponent
                let item = ExamSheetItem(title: title, sourceURL: url, page: loaded)
                sheets.append(item)
                activeSheetId = item.id
                activeTab = .workbench
                selectedRegionId = nil
                selectedQuestionId = nil
                runParallelExtraction(for: item.id)
            } catch {
                globalMessage = error.localizedDescription
            }
        }
    }

    private func addSheetFromData(_ data: Data, title: String) {
        isLoadingImage = true
        globalMessage = ""
        Task {
            defer { isLoadingImage = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try ExamCropDetector.loadFast(data: data)
                }.value
                let item = ExamSheetItem(title: title, sourceURL: nil, page: loaded)
                sheets.append(item)
                activeSheetId = item.id
                activeTab = .workbench
                selectedRegionId = nil
                selectedQuestionId = nil
                runParallelExtraction(for: item.id)
            } catch {
                globalMessage = error.localizedDescription
            }
        }
    }

    private func runParallelExtraction(for sheetId: UUID) {
        if ExamVolcMarkClient.isCutConfigured {
            if ExamVolcMarkClient.preferredDefaultMode == .fullMark && ExamVolcMarkClient.isMarkConfigured {
                runVolcHomeworkMark(for: sheetId)
            } else {
                runVolcCut(for: sheetId)
            }
            return
        }
        runLegacyParallelExtraction(for: sheetId)
    }

    private func runLegacyParallelExtraction(for sheetId: UUID) {
        volcMarkTasks[sheetId]?.cancel()
        volcMarkTasks.removeValue(forKey: sheetId)
        let willRunAI = ExamVLMExtractor.isConfigured
        runCutRegions(for: sheetId, preferCloud: willRunAI, allowPerspectiveRectification: !willRunAI)
        if willRunAI {
            runAIExtraction(for: sheetId)
        }
    }

    /// Cost-optimal default pipeline: calls synchronous Volcengine `EduQuestionCut` (¥0.10/page)
    /// to get dewarped image + question boxes + clean printed OCR + figures in one shot.
    private func runVolcCut(for sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        volcMarkTasks[sheetId]?.cancel()
        sheets[idx].isVolcMarking = true
        sheets[idx].volcProgressText = "正在智能切题…"
        sheets[idx].extractError = nil
        sheets[idx].statusNotice = ""
        let pageSnapshot = sheets[idx].page

        let task = Task { @MainActor in
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].isVolcMarking = false
                    sheets[i].volcProgressText = nil
                }
                volcMarkTasks.removeValue(forKey: sheetId)
            }
            do {
                let output = try await ExamVolcMarkClient.cutExam(from: pageSnapshot)
                guard let i = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                sheets[i].page = output.page
                sheets[i].regions = output.regions
                sheets[i].extractedDoc = output.document
                recordSessionUsage(promptTokens: 0, completionTokens: 0, totalTokens: 0, costYuan: output.estimatedCostYuan)
                let sec = Double(output.document.durationMs) / 1000.0
                sheets[i].cutSourceLabel = String(format: "智能切题 · %.2f 秒 · %d 题", sec, output.regions.count)
                sheets[i].statusNotice = isVolcMarkActive
                    ? "切题完成，可勾选题目直接组卷，或按需点击单题「批改/解析」。"
                    : "切题完成。配置 Bot ID 后可按需开启单题或整页批改。"
                if activeSheetId == sheetId {
                    selectedRegionId = output.regions.first?.id
                    selectedQuestionId = output.document.questions.first?.id
                }
                autoSaveSheetToBank(sheetId: sheetId)
            } catch is CancellationError {
                // Cancelled cleanly
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].extractError = error.localizedDescription
                    sheets[i].cutSourceLabel = "智能切题失败"
                }
            }
        }
        volcMarkTasks[sheetId] = task
    }

    /// Cost-optimal on-demand grading: grades ONLY one selected question (~¥0.06) and maps its marks back to the full page.
    private func runSingleQuestionVolcMark(questionId: String, sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }),
              let doc = sheets[idx].extractedDoc,
              let qIdx = doc.questions.firstIndex(where: { $0.id == questionId }),
              !sheets[idx].gradingQuestionIds.contains(questionId) else { return }

        let q = doc.questions[qIdx]
        let region: ExamRegion
        if let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: sheets[idx].regions, allQuestions: doc.questions) {
            region = sheets[idx].regions[rIdx]
        } else if let box = q.questionBox {
            region = ExamRegion(number: ExamRegionMatcher.leadingQuestionNumber(from: q.number) ?? (qIdx + 1), bounds: box.cgRect)
        } else {
            sheets[idx].statusNotice = "找不到本题对应的原图题框，无法单题批改。"
            return
        }
        executeSingleVolcMark(region: region, targetQuestionId: questionId, sheetId: sheetId)
    }

    private func runSingleRegionVolcMark(region: ExamRegion, sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        let matchedQId: String? = {
            guard let doc = sheets[idx].extractedDoc,
                  let qIdx = ExamRegionMatcher.matchQuestionIndex(for: region, in: doc.questions, allRegions: sheets[idx].regions) else {
                return nil
            }
            return doc.questions[qIdx].id
        }()
        executeSingleVolcMark(region: region, targetQuestionId: matchedQId, sheetId: sheetId)
    }

    private func executeSingleVolcMark(region: ExamRegion, targetQuestionId: String?, sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        let trackingId = targetQuestionId ?? "region_\(region.id.uuidString)"
        guard !sheets[idx].gradingQuestionIds.contains(trackingId) else { return }
        sheets[idx].gradingQuestionIds.insert(trackingId)
        let pageSnapshot = sheets[idx].page

        Task { @MainActor in
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].gradingQuestionIds.remove(trackingId)
                }
            }
            do {
                let output = try await ExamVolcMarkClient.markSingleQuestion(region: region, from: pageSnapshot)
                guard let i = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                if var existing = sheets[i].extractedDoc {
                    let qIdx: Int?
                    if let targetQuestionId {
                        qIdx = existing.questions.firstIndex(where: { $0.id == targetQuestionId })
                    } else {
                        qIdx = ExamRegionMatcher.matchQuestionIndex(for: region, in: existing.questions, allRegions: sheets[i].regions)
                    }
                    if let qIdx {
                        existing.questions[qIdx].gradingStatus = output.gradingStatus
                        existing.questions[qIdx].answerMarks = output.answerMarks
                        existing.questions[qIdx].answerSummary = output.answerSummary
                        existing.questions[qIdx].solution = output.solution
                        if existing.questions[qIdx].stem.isEmpty || existing.questions[qIdx].stem == "（看图作答）" {
                            if !output.fallbackStem.isEmpty {
                                existing.questions[qIdx].stem = output.fallbackStem
                            }
                            if existing.questions[qIdx].options.isEmpty && !output.fallbackOptions.isEmpty {
                                existing.questions[qIdx].options = output.fallbackOptions
                            }
                        }
                        existing.questions[qIdx].structured = ExamQuestionStructurer.structure(question: existing.questions[qIdx])
                        if output.solution != nil {
                            expandedSolutionIds.insert(existing.questions[qIdx].id)
                        }
                        selectedQuestionId = existing.questions[qIdx].id
                    } else {
                        let newQ = ExamExtractedQuestion(
                            id: "volc_single_\(region.number)_\(UUID().uuidString.prefix(6))",
                            number: "\(region.number)",
                            type: "题目",
                            stem: output.fallbackStem.isEmpty ? "（看图作答）" : output.fallbackStem,
                            options: output.fallbackOptions,
                            questionBox: ExamNormalizedBox(rect: region.bounds),
                            gradingStatus: output.gradingStatus,
                            answerMarks: output.answerMarks,
                            answerSummary: output.answerSummary,
                            solution: output.solution
                        )
                        existing.questions.append(newQ)
                        if output.solution != nil { expandedSolutionIds.insert(newQ.id) }
                        selectedQuestionId = newQ.id
                    }
                    existing.promptTokens = (existing.promptTokens ?? 0) + output.promptTokens
                    existing.completionTokens = (existing.completionTokens ?? 0) + output.completionTokens
                    existing.totalTokens = (existing.totalTokens ?? 0) + output.totalTokens
                    existing.estimatedCostYuan = (existing.estimatedCostYuan ?? 0) + output.estimatedCostYuan
                    sheets[i].extractedDoc = existing
                } else {
                    let newQ = ExamExtractedQuestion(
                        id: "volc_single_\(region.number)_\(UUID().uuidString.prefix(6))",
                        number: "\(region.number)",
                        type: "题目",
                        stem: output.fallbackStem.isEmpty ? "（看图作答）" : output.fallbackStem,
                        options: output.fallbackOptions,
                        questionBox: ExamNormalizedBox(rect: region.bounds),
                        gradingStatus: output.gradingStatus,
                        answerMarks: output.answerMarks,
                        answerSummary: output.answerSummary,
                        solution: output.solution
                    )
                    sheets[i].extractedDoc = ExamExtractedDocument(
                        modelName: "单题批改",
                        modelId: "HomeWorkMarkSingle",
                        durationMs: output.durationMs,
                        passages: [],
                        questions: [newQ],
                        promptTokens: output.promptTokens,
                        completionTokens: output.completionTokens,
                        totalTokens: output.totalTokens,
                        estimatedCostYuan: output.estimatedCostYuan
                    )
                    if output.solution != nil { expandedSolutionIds.insert(newQ.id) }
                    selectedQuestionId = newQ.id
                }
                recordSessionUsage(
                    promptTokens: output.promptTokens,
                    completionTokens: output.completionTokens,
                    totalTokens: output.totalTokens,
                    costYuan: output.estimatedCostYuan
                )
                sheets[i].statusNotice = String(
                    format: "已完成第 %d 题批改与解析（%.1f 秒），已同步入题库。",
                    region.number,
                    Double(output.durationMs) / 1000.0
                )
                autoSaveSheetToBank(sheetId: sheetId)
            } catch is CancellationError {
                // Cancelled cleanly
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].statusNotice = "单题批改失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func runVolcHomeworkMark(for sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        volcMarkTasks[sheetId]?.cancel()
        sheets[idx].isVolcMarking = true
        sheets[idx].volcProgressText = "正在提交智能批改…"
        sheets[idx].extractError = nil
        sheets[idx].statusNotice = ""
        let pageSnapshot = sheets[idx].page
        let crossJudge = volcCrossJudgeEnabled

        let task = Task { @MainActor in
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].isVolcMarking = false
                    sheets[i].volcProgressText = nil
                }
                volcMarkTasks.removeValue(forKey: sheetId)
            }
            do {
                _ = try await ExamVolcMarkClient.markExam(
                    from: pageSnapshot,
                    enableCrossJudge: crossJudge,
                    onProgress: { progress in
                        guard let i = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                        sheets[i].page = progress.page
                        sheets[i].regions = progress.regions
                        sheets[i].extractedDoc = progress.document
                        let elapsedSec = Double(progress.document.durationMs) / 1000.0
                        if progress.isComplete {
                            recordSessionUsage(
                                promptTokens: progress.document.promptTokens ?? 0,
                                completionTokens: progress.document.completionTokens ?? 0,
                                totalTokens: progress.document.totalTokens ?? 0,
                                costYuan: progress.document.estimatedCostYuan ?? 0
                            )
                            let wrongCount = progress.document.questions.filter { $0.gradingStatus == .wrong }.count
                            let correctCount = progress.document.questions.filter { $0.gradingStatus == .correct }.count
                            sheets[i].cutSourceLabel = String(
                                format: "整页批改 · %.1f 秒 · 对 %d / 错 %d",
                                elapsedSec, correctCount, wrongCount
                            )
                            if wrongCount > 0 {
                                sheets[i].statusNotice = "批改完成并自动入题库，已自动勾选 \(wrongCount) 道错题。"
                            } else {
                                sheets[i].statusNotice = "批改完成并自动入题库（未发现错题，已全选本页题目）。"
                            }
                            autoSaveSheetToBank(sheetId: sheetId)
                        } else {
                            let total = max(progress.totalCount, progress.regions.count)
                            sheets[i].volcProgressText = total > 0
                                ? "智能批改中（\(progress.finishedCount)/\(total) 题）…"
                                : "智能批改中…"
                            sheets[i].cutSourceLabel = total > 0
                                ? "已切出 \(total) 题 · 批改中（\(progress.finishedCount)/\(total)）…"
                                : "去畸变与切题完成 · 批改中…"
                        }
                        if activeSheetId == sheetId {
                            if selectedRegionId == nil {
                                selectedRegionId = progress.regions.first?.id
                            }
                            if selectedQuestionId == nil {
                                selectedQuestionId = progress.document.questions.first?.id
                            }
                        }
                    }
                )
            } catch is CancellationError {
                // Cancelled cleanly by sheet removal / rotation / manual re-run
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].extractError = error.localizedDescription
                    sheets[i].cutSourceLabel = "整页批改失败"
                }
            }
        }
        volcMarkTasks[sheetId] = task
    }

    private func runCutRegions(for sheetId: UUID, preferCloud: Bool, allowPerspectiveRectification: Bool = true) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }), !sheets[idx].isCutting else { return }
        sheets[idx].isCutting = true
        let pageSnapshot = sheets[idx].page

        Task {
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].isCutting = false
                }
            }
            if preferCloud && ExamVLMExtractor.isConfigured {
                do {
                    let cloud = try await ExamVLMExtractor.cutRegions(from: pageSnapshot)
                    let mapped = cloud.examRegions
                    if !mapped.isEmpty {
                        if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                            sheets[i].regions = mapped
                            sheets[i].cutSourceLabel = String(format: "%@ · %.2f 秒", cloud.modelName, Double(cloud.durationMs) / 1000.0)
                            if activeSheetId == sheetId && selectedRegionId == nil {
                                selectedRegionId = mapped.first?.id
                            }
                        }
                        return
                    }
                } catch ExamCloudCutError.notConfigured {
                    // Silently fall back to local Vision OCR when cloud OCR is not configured
                } catch {
                    if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                        sheets[i].statusNotice = "云端教育 OCR 暂不可用，已自动切换为本地离线识别。"
                    }
                }
            }

            let canRectifyNow: Bool = {
                guard allowPerspectiveRectification,
                      let i = sheets.firstIndex(where: { $0.id == sheetId }) else { return false }
                let s = sheets[i]
                return s.extractedDoc == nil && !s.isExtractingAI && !s.isExtractingSingleRegion
            }()

            do {
                let scanned = try await Task.detached(priority: .userInitiated) {
                    try ExamCropDetector.scan(
                        existing: pageSnapshot,
                        allowPerspectiveRectification: canRectifyNow
                    )
                }.value
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    let aiAppearedDuringScan = sheets[i].extractedDoc != nil
                        || sheets[i].isExtractingAI
                        || sheets[i].isExtractingSingleRegion
                    if scanned.didRectifyPerspective == pageSnapshot.didRectifyPerspective || !aiAppearedDuringScan {
                        sheets[i].page = scanned
                        sheets[i].regions = scanned.regions
                        sheets[i].cutSourceLabel = String(format: "本地 Vision OCR · %.2f 秒", scanned.elapsed)
                        if activeSheetId == sheetId && selectedRegionId == nil {
                            selectedRegionId = scanned.regions.first?.id
                        }
                    } else {
                        // AI extraction started on the unrectified image while offline scan rectified it;
                        // re-scan in the original coordinate space so boxes and figures stay aligned.
                        let aligned = try await Task.detached(priority: .userInitiated) {
                            try ExamCropDetector.scan(
                                existing: pageSnapshot,
                                allowPerspectiveRectification: false
                            )
                        }.value
                        if let j = sheets.firstIndex(where: { $0.id == sheetId }) {
                            sheets[j].page = aligned
                            sheets[j].regions = aligned.regions
                            sheets[j].cutSourceLabel = String(format: "本地 Vision OCR · %.2f 秒", aligned.elapsed)
                            if activeSheetId == sheetId && selectedRegionId == nil {
                                selectedRegionId = aligned.regions.first?.id
                            }
                        }
                    }
                }
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].cutSourceLabel = "本地识别失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func runAIExtraction(for sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }), !sheets[idx].isExtractingAI else { return }
        sheets[idx].isExtractingAI = true
        sheets[idx].extractError = nil
        let pageSnapshot = sheets[idx].page

        Task {
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].isExtractingAI = false
                }
            }
            do {
                let doc = try await ExamVLMExtractor.extract(from: pageSnapshot)
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].extractedDoc = doc
                    if activeSheetId == sheetId {
                        selectedQuestionId = doc.questions.first?.id
                    }
                    if doc.questions.isEmpty {
                        sheets[i].extractError = "视觉模型未提取到题目，可点中栏题框使用「只提此题净题」或导出原图 PNG。"
                    } else {
                        autoSaveSheetToBank(sheetId: sheetId)
                    }
                }
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].extractError = error.localizedDescription
                }
            }
        }
    }

    private func runSingleRegionAIExtraction(region: ExamRegion, sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }), !sheets[idx].isExtractingSingleRegion else { return }
        sheets[idx].isExtractingSingleRegion = true
        sheets[idx].extractError = nil
        let pageSnapshot = sheets[idx].page

        Task {
            defer {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].isExtractingSingleRegion = false
                }
            }
            do {
                let partial = try await ExamVLMExtractor.extractSingleRegion(region, from: pageSnapshot)
                guard let i = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                if let existing = sheets[i].extractedDoc {
                    sheets[i].extractedDoc = ExamRegionMatcher.mergeSingleRegionExtraction(
                        existing: existing,
                        partial: partial,
                        for: region,
                        allRegions: sheets[i].regions
                    )
                } else {
                    sheets[i].extractedDoc = partial
                }
                if let firstId = partial.questions.first?.id {
                    selectedQuestionId = firstId
                }
                sheets[i].statusNotice = String(
                    format: "已单题提取第 %d 题（%.1f 秒）。",
                    region.number,
                    Double(partial.durationMs) / 1000.0
                )
            } catch {
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].statusNotice = "单题提取失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func rotateActiveSheetClockwise(sheetIdx: Int) {
        guard sheets.indices.contains(sheetIdx) else { return }
        let sheetId = sheets[sheetIdx].id
        volcMarkTasks[sheetId]?.cancel()
        volcMarkTasks.removeValue(forKey: sheetId)
        let pageSnapshot = sheets[sheetIdx].page
        isLoadingImage = true
        Task {
            defer { isLoadingImage = false }
            do {
                let rotatedPage = try await Task.detached(priority: .userInitiated) { () throws -> ExamCropPage in
                    guard let data = ExamVLMExtractor.rotateClockwiseJPEGData(from: pageSnapshot) else {
                        throw ExamVLMError.encodingFailed
                    }
                    return try ExamCropDetector.loadFast(data: data)
                }.value
                if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                    sheets[i].page = rotatedPage
                    sheets[i].regions = []
                    sheets[i].extractedDoc = nil
                    sheets[i].extractError = nil
                    selectedRegionId = nil
                    selectedQuestionId = nil
                    runParallelExtraction(for: sheetId)
                }
            } catch {
                globalMessage = "旋转失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Region Editing, Paste & Drop

    private func addRegion(to sheetIdx: Int) {
        guard sheets.indices.contains(sheetIdx) else { return }
        let number = (sheets[sheetIdx].regions.map(\.number).max() ?? 0) + 1
        let region = ExamRegion(number: number, bounds: CGRect(x: 0.16, y: 0.16, width: 0.42, height: 0.24), needsReview: true)
        sheets[sheetIdx].regions.append(region)
        selectedRegionId = region.id
        showOriginalBoxes = true
    }

    private func toggleContinuation(for regionIdx: Int, in sheetIdx: Int) {
        guard sheets.indices.contains(sheetIdx), sheets[sheetIdx].regions.indices.contains(regionIdx) else { return }
        if sheets[sheetIdx].regions[regionIdx].continuationBounds != nil {
            sheets[sheetIdx].regions[regionIdx].continuationBounds = nil
        } else {
            let b = sheets[sheetIdx].regions[regionIdx].bounds
            let x = b.midX < 0.5 ? 0.54 : 0.10
            sheets[sheetIdx].regions[regionIdx].continuationBounds = CGRect(x: x, y: 0.08, width: 0.36, height: 0.24)
            sheets[sheetIdx].regions[regionIdx].needsReview = true
        }
    }

    private func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let imageFiles = urls.filter { url in
                guard url.isFileURL else { return false }
                if let type = UTType(filenameExtension: url.pathExtension) {
                    return type.conforms(to: .image)
                }
                return true
            }
            if !imageFiles.isEmpty {
                for url in imageFiles { addSheetFromFile(url) }
                return
            }
        }
        let nextNum = sheets.count + 1
        if let png = pb.data(forType: .png) {
            addSheetFromData(png, title: "剪贴板 · 第 \(nextNum) 页")
            return
        }
        if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            addSheetFromData(png, title: "剪贴板 · 第 \(nextNum) 页")
            return
        }
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            addSheetFromData(png, title: "剪贴板 · 第 \(nextNum) 页")
            return
        }
        globalMessage = "剪贴板里没有找到图片。"
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in addSheetFromFile(url) }
                }
                accepted = true
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        let nextNum = sheets.count + 1
                        addSheetFromData(data, title: "拖入试卷 · 第 \(nextNum) 页")
                    }
                }
                accepted = true
            }
        }
        return accepted
    }

    // MARK: - Automatic Question Bank Persistence

    private func autoSaveSheetToBank(sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }),
              let doc = sheets[idx].extractedDoc,
              !doc.questions.isEmpty else { return }
        let bankSheetId = sheets[idx].bankSheetId ?? sheets[idx].id.uuidString
        let title = sheets[idx].title
        let pageSnapshot = sheets[idx].page
        let regionsSnapshot = sheets[idx].regions
        let existingMap = sheets[idx].bankQuestionIdBySourceId

        Task {
            do {
                let result = try await bankStore.saveScannedSheet(
                    sheetId: bankSheetId,
                    title: title,
                    page: pageSnapshot,
                    regions: regionsSnapshot,
                    document: doc,
                    existingQuestionIdBySourceId: existingMap
                )
                let latestStats = try await bankStore.loadStats()
                await MainActor.run {
                    if let i = sheets.firstIndex(where: { $0.id == sheetId }) {
                        sheets[i].bankSheetId = result.sheetId
                        sheets[i].bankQuestionIdBySourceId = result.questionIdBySourceId
                        sheets[i].savedToBankCount = result.savedCount
                        if result.isReusedSheet && result.insertedCount == 0 {
                            sheets[i].statusNotice = "同张原图已自动匹配题库，\(result.mergedCount) 题原地更新（无重复）"
                        } else if result.isReshootSheet && result.insertedCount == 0 {
                            sheets[i].statusNotice = "已识别为同卷重拍，\(result.mergedCount) 题已合并并追加新一次作答记录"
                        } else if result.mergedCount > 0 {
                            sheets[i].statusNotice = "已自动入库：新增 \(result.insertedCount) 题，\(result.mergedCount) 题已自动去重合并"
                        }
                    }
                    bankStats = latestStats
                    bankRefreshToken += 1
                }
            } catch {
                await MainActor.run {
                    globalMessage = "自动入库失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func markWorkbenchQuestionManually(sheetIdx: Int, qIdx: Int, status: ExamGradingStatus) {
        guard sheets.indices.contains(sheetIdx),
              sheets[sheetIdx].extractedDoc?.questions.indices.contains(qIdx) == true else { return }
        sheets[sheetIdx].extractedDoc?.questions[qIdx].gradingStatus = status
        let q = sheets[sheetIdx].extractedDoc!.questions[qIdx]
        let sheetId = sheets[sheetIdx].id
        if let bankQId = sheets[sheetIdx].bankQuestionIdBySourceId[q.id] {
            Task {
                try? await bankStore.updateQuestionGrading(
                    questionId: bankQId,
                    gradingStatus: status,
                    answerMarks: q.answerMarks,
                    answerSummary: q.answerSummary,
                    solution: q.solution,
                    gradedBy: "parent_manual"
                )
                if let latestStats = try? await bankStore.loadStats() {
                    await MainActor.run {
                        bankStats = latestStats
                        bankRefreshToken += 1
                    }
                }
            }
        } else {
            autoSaveSheetToBank(sheetId: sheetId)
        }
    }

    private func syncWorkbenchQuestionEditToBank(sheetIdx: Int, qIdx: Int) {
        guard sheets.indices.contains(sheetIdx),
              let doc = sheets[sheetIdx].extractedDoc,
              doc.questions.indices.contains(qIdx) else { return }
        let updated = doc.questions[qIdx]
        let passage = updated.passageId.flatMap { pid in doc.passages.first(where: { $0.id == pid }) }
        sheets[sheetIdx].extractedDoc?.questions[qIdx].structured = ExamQuestionStructurer.structure(
            question: updated,
            passage: passage,
            source: .userEdited
        )
        let q = sheets[sheetIdx].extractedDoc?.questions[qIdx] ?? updated
        guard let bankQId = sheets[sheetIdx].bankQuestionIdBySourceId[q.id] else {
            autoSaveSheetToBank(sheetId: sheets[sheetIdx].id)
            return
        }
        Task {
            try? await bankStore.updateQuestionEdits(
                questionId: bankQId,
                displayNumber: q.number,
                questionType: q.type,
                stem: q.stem,
                options: q.options,
                answerSummary: q.answerSummary,
                solution: q.solution,
                mistakeReason: nil,
                tags: []
            )
            await MainActor.run { bankRefreshToken += 1 }
        }
    }

    // MARK: - Exporters (Multi-Page Combined Clean PDF/MD + Active Page Original PNGs)

    private func exportCleanDocuments(asPDF: Bool) {
        let exportInputs: [ExamDocumentExporter.ExportSheetInput] = sheets.compactMap { sheet in
            guard let doc = sheet.extractedDoc, doc.questions.contains(where: \.isIncluded) else { return nil }
            return ExamDocumentExporter.ExportSheetInput(title: sheet.title, page: sheet.page, document: doc)
        }
        guard !exportInputs.isEmpty, !isExporting else { return }
        let basename = exportInputs.count == 1 ? (exportInputs.first?.title ?? "试卷") : "多页试卷合集"

        isExporting = true
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = asPDF ? "导出 A4 PDF 到此处" : "导出 Markdown 到此处"
        panel.begin { result in
            guard result == .OK, let directory = panel.url else {
                isExporting = false
                return
            }
            Task {
                defer { isExporting = false }
                do {
                    let target = try await Task.detached(priority: .userInitiated) {
                        let accessed = directory.startAccessingSecurityScopedResource()
                        defer { if accessed { directory.stopAccessingSecurityScopedResource() } }
                        return asPDF
                            ? try ExamDocumentExporter.exportCombinedPrintableA4PDF(sheets: exportInputs, to: directory, basename: basename)
                            : try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: exportInputs, to: directory, basename: basename)
                    }.value
                    globalMessage = "已导出「\(target.lastPathComponent)」。"
                    if revealExportsInFinder { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                } catch {
                    globalMessage = error.localizedDescription
                }
            }
        }
    }

    private func exportActiveOriginalPNGs() {
        guard let sheet = activeSheet, !sheet.regions.isEmpty, !isExporting else { return }
        isExporting = true
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "导出原图 PNG 到此处"
        panel.begin { result in
            guard result == .OK, let directory = panel.url else {
                isExporting = false
                return
            }
            let ordered = sheet.regions
            let pageSnapshot = sheet.page
            let basename = sheet.title
            Task {
                defer { isExporting = false }
                do {
                    let target = try await Task.detached(priority: .userInitiated) {
                        let accessed = directory.startAccessingSecurityScopedResource()
                        defer { if accessed { directory.stopAccessingSecurityScopedResource() } }
                        return try pageSnapshot.export(ordered, to: directory, basename: basename)
                    }.value
                    globalMessage = "已导出 \(ordered.count) 张原图 PNG 到「\(target.lastPathComponent)」。"
                    if revealExportsInFinder { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                } catch {
                    globalMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct ExamCropFrame: View {
    @Binding var bounds: CGRect
    let title: String
    let needsReview: Bool
    let kind: ExamRegionKind
    let canvas: CGSize
    let isSelected: Bool
    let choose: () -> Void
    @State private var dragStart: CGRect?

    var body: some View {
        let width = bounds.width * canvas.width
        let height = bounds.height * canvas.height
        let color: Color = needsReview ? .orange : (kind == .readingPassage ? .teal : .accentColor)
        Rectangle()
            .fill(color.opacity(isSelected ? 0.14 : 0.04))
            .overlay(Rectangle().strokeBorder(color, lineWidth: isSelected ? 2.2 : 1.1))
            .contentShape(Rectangle())
            .gesture(drag())
            .onTapGesture(perform: choose)
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .foregroundStyle(.white)
                    .background(color, in: RoundedRectangle(cornerRadius: 4))
                    .offset(x: 7, y: bounds.minY < 0.04 ? 4 : -15)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                if isSelected { handle(color, leading: true) }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected { handle(color, leading: false) }
            }
            .frame(width: width, height: height)
            .position(x: bounds.midX * canvas.width, y: bounds.midY * canvas.height)
    }

    private func handle(_ color: Color, leading: Bool) -> some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(.white, lineWidth: 1))
            .frame(width: 14, height: 14)
            .padding(3)
            .contentShape(Rectangle())
            .highPriorityGesture(drag(resizeFromLeading: leading))
    }

    private func drag(resizeFromLeading: Bool? = nil) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("exam-crop-canvas"))
            .onChanged { value in
                if dragStart == nil {
                    choose()
                    dragStart = bounds
                }
                guard let start = dragStart else { return }
                let x = value.translation.width / canvas.width
                let y = value.translation.height / canvas.height
                switch resizeFromLeading {
                case true?:
                    let left = min(start.maxX - 0.035, max(0, start.minX + x))
                    let top = min(start.maxY - 0.035, max(0, start.minY + y))
                    bounds = CGRect(x: left, y: top, width: start.maxX - left, height: start.maxY - top)
                case false?:
                    let right = min(1, max(start.minX + 0.035, start.maxX + x))
                    let bottom = min(1, max(start.minY + 0.035, start.maxY + y))
                    bounds = CGRect(x: start.minX, y: start.minY, width: right - start.minX, height: bottom - start.minY)
                case nil:
                    bounds.origin.x = min(1 - start.width, max(0, start.minX + x))
                    bounds.origin.y = min(1 - start.height, max(0, start.minY + y))
                }
            }
            .onEnded { _ in dragStart = nil }
    }
}
