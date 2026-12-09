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
    var statusNotice: String = ""
}

/// Three-column Exam Workbench:
/// - Left: LAN QR scan-cast receiver (Android/iOS zero-install shooting, live camera preview & multi-page queue)
/// - Center: Interactive original exam canvas with fast 0.9s Aliyun OCR / local Vision question boxes + draggable figure boxes
/// - Right: AI handwriting-free structured questions, inline editor & multi-page combined A4 PDF / Markdown export
public struct ExamCropView: View {
    private let initialFile: URL?
    private let revealExportsInFinder: Bool

    @StateObject private var castSession = ExamCastSession()
    @State private var sheets: [ExamSheetItem] = []
    @State private var activeSheetId: UUID?
    @State private var selectedRegionId: UUID?
    @State private var selectedQuestionId: String?
    @State private var editingPassageId: String?

    @State private var showLeftCastPane = true
    @State private var showOriginalBoxes = true
    @State private var showFigureBoxes = true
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

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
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
        }
        .onReceive(NotificationCenter.default.publisher(for: .examCropDidReceiveExternalFiles)) { _ in
            for url in ExamExternalFileInbox.shared.drain() {
                addSheetFromFile(url)
            }
        }
        .task {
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
                sheets.removeAll()
                activeSheetId = nil
                selectedRegionId = nil
                selectedQuestionId = nil
                editingPassageId = nil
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
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showLeftCastPane.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
            }
            .help(showLeftCastPane ? "隐藏左侧扫码投屏栏" : "显示左侧扫码投屏栏")

            Image(systemName: "sparkles.rectangle.stack")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)
            Text("试卷拍切工作台").font(.headline)

            // Compact live cast indicator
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

            Spacer()

            if let sheet = activeSheet, sheet.isCutting || sheet.isExtractingAI || sheet.isExtractingSingleRegion || isLoadingImage {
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
                Menu {
                    Button("并行重识当前页（切原图框 + AI 净题）", systemImage: "arrow.triangle.2.circlepath") {
                        runParallelExtraction(for: sheet.id)
                    }
                    Divider()
                    Button("仅云端切原图（阿里云教育 OCR）", systemImage: "bolt.horizontal.circle") {
                        let allowRectify = sheet.extractedDoc == nil && !sheet.isExtractingAI && !sheet.isExtractingSingleRegion
                        runCutRegions(for: sheet.id, preferCloud: true, allowPerspectiveRectification: allowRectify)
                    }
                    .disabled(!ExamVLMExtractor.isConfigured)
                    Button("仅本地离线切原图（Vision OCR）", systemImage: "desktopcomputer") {
                        let allowRectify = sheet.extractedDoc == nil && !sheet.isExtractingAI && !sheet.isExtractingSingleRegion
                        runCutRegions(for: sheet.id, preferCloud: false, allowPerspectiveRectification: allowRectify)
                    }
                    Divider()
                    Button("仅重新 AI 净题提取（整页）", systemImage: "sparkles") {
                        runAIExtraction(for: sheet.id)
                    }
                    .disabled(!ExamVLMExtractor.isConfigured)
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
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func busyLabel(for sheet: ExamSheetItem) -> String {
        if isLoadingImage { return "正在载入试卷…" }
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

                    if sheet.isExtractingAI || sheet.isExtractingSingleRegion {
                        ProgressView().controlSize(.mini)
                    } else if totalAI > 0 {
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

            Button {
                rotateActiveSheetClockwise(sheetIdx: sheetIdx)
            } label: {
                Image(systemName: "rotate.right")
            }
            .buttonStyle(.borderless)
            .help("顺时针旋转 90° 并重新识别")
            .disabled(sheet.isCutting || sheet.isExtractingAI)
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

                if ExamVLMExtractor.isConfigured {
                    Button("只提此题净题", systemImage: "sparkles") {
                        runSingleRegionAIExtraction(region: region, sheetId: sheet.id)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .disabled(sheet.isExtractingSingleRegion)
                    .help("只裁出这道题的原图送给 AI 去手写，约 2 秒且极省 Token")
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
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AI 结构化净题（已去手写）").font(.headline)
                            Text("\(doc.modelName) · \(String(format: "%.1f", Double(doc.durationMs) / 1000.0)) 秒 · 本页 \(selectedCount)/\(doc.questions.count) 题")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(selectedCount == doc.questions.count ? "全不选" : "全选") {
                            let target = selectedCount != doc.questions.count
                            for i in 0..<(sheets[sheetIdx].extractedDoc?.questions.count ?? 0) {
                                sheets[sheetIdx].extractedDoc?.questions[i].isIncluded = target
                            }
                        }
                        .controlSize(.small)
                    }

                    Divider()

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

                                ForEach(doc.questions.indices, id: \.self) { qIdx in
                                    cleanQuestionCard(sheetIdx: sheetIdx, qIdx: qIdx)
                                        .id(doc.questions[qIdx].id)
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
                    VStack(spacing: 12) {
                        Image(systemName: hasError ? "exclamationmark.triangle.fill" : "sparkles")
                            .font(.system(size: 30))
                            .foregroundStyle(hasError ? Color.orange : Color.accentColor)
                        Text(hasError ? "AI 净题提取失败" : (ExamVLMExtractor.isConfigured ? "准备提取纯净题目" : "尚未连接视觉模型"))
                            .font(.headline)
                        Text(
                            hasError
                                ? (sheet.extractError ?? "")
                                : (ExamVLMExtractor.isConfigured
                                    ? "可点击下方提取整页净题，或在中栏选中单个题框后点「只提此题净题」。"
                                    : "从小芽学习桌面打开本工具并在后台「模型管理」启用视觉模型后，即可自动去手写提题。")
                        )
                        .font(.caption)
                        .foregroundStyle(hasError ? .primary : .secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)

                        if ExamVLMExtractor.isConfigured {
                            Button(hasError ? "重试 AI 净题" : "开始 AI 整页净题", systemImage: "sparkles") {
                                runAIExtraction(for: sheet.id)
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
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())

                    if passage != nil {
                        Text("含材料")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(q.plainText(passage: passage), forType: .string)
                        sheets[sheetIdx].statusNotice = "已复制「\(q.displayHeader)」纯文本到剪贴板。"
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("复制本题纯文本")
                }

                if isSelected {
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
                    Text(q.stem)
                        .font(.system(size: 12.5))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isSelected {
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
                } else if !q.options.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(q.options.enumerated()), id: \.offset) { _, opt in
                            Text(opt)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 8)
                }

                if !q.figureBoxes.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(q.figureBoxes.indices, id: \.self) { fIdx in
                                if let fig = ExamDocumentExporter.cropFigurePreview(q.figureBoxes[fIdx], from: sheet.page) {
                                    ZStack(alignment: .topTrailing) {
                                        Image(decorative: fig, scale: 1)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxHeight: 92)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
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

                if isSelected {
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
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? Color.accentColor.opacity(0.65) : Color.clear, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                selectQuestionAndSyncRegion(q, in: sheet)
            }
        )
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
        editingPassageId = nil
        if let sheet = sheets.first(where: { $0.id == id }) {
            selectedRegionId = sheet.regions.first?.id
            selectedQuestionId = sheet.extractedDoc?.questions.first?.id
        }
    }

    private func removeSheet(id: UUID) {
        sheets.removeAll { $0.id == id }
        if activeSheetId == id {
            activeSheetId = sheets.last?.id
            selectedRegionId = activeSheet?.regions.first?.id
            selectedQuestionId = activeSheet?.extractedDoc?.questions.first?.id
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
                selectedRegionId = nil
                selectedQuestionId = nil
                runParallelExtraction(for: item.id)
            } catch {
                globalMessage = error.localizedDescription
            }
        }
    }

    private func runParallelExtraction(for sheetId: UUID) {
        let willRunAI = ExamVLMExtractor.isConfigured
        runCutRegions(for: sheetId, preferCloud: willRunAI, allowPerspectiveRectification: !willRunAI)
        if willRunAI {
            runAIExtraction(for: sheetId)
        }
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
