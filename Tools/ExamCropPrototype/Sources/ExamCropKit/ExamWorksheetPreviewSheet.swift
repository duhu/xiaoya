import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Unified Interactive A4 Worksheet Preview & Print Modal (Backend Parity)

struct ExamWorksheetPreviewSheet: View {
    let sheets: [ExamDocumentExporter.ExportSheetInput]
    let bankAccent: Color?
    let revealExportsInFinder: Bool
    let onExportComplete: (String) -> Void
    let onDismiss: () -> Void

    @State private var options: ExamWorksheetOptions
    @State private var previewPages: [ExamA4PreviewPage] = []
    @State private var renderedPDFData: Data?
    @State private var isRendering = false
    @State private var showSettingsBar = false
    @State private var errorMessage: String?
    @State private var renderTask: Task<Void, Never>?
    @State private var dragTargetId: String?

    init(
        sheets: [ExamDocumentExporter.ExportSheetInput],
        defaultTitle: String,
        bankAccent: Color? = nil,
        revealExportsInFinder: Bool,
        onExportComplete: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.bankAccent = bankAccent
        self.sheets = sheets
        self.revealExportsInFinder = revealExportsInFinder
        self.onExportComplete = onExportComplete
        self.onDismiss = onDismiss
        _options = State(initialValue: ExamWorksheetOptions(
            title: defaultTitle.isEmpty ? "数学错题练习" : defaultTitle
        ))
    }

    private var accentColor: Color {
        bankAccent ?? XiaoyaStudioPalette.forestAccent
    }

    private var pageCount: Int {
        max(1, previewPages.count)
    }

    private var isCustomized: Bool {
        !options.customQuestionOrder.isEmpty || !options.extraHeightMmByQuestionId.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            if showSettingsBar {
                settingsDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            Divider()
            previewStage
        }
        .frame(minWidth: 960, idealWidth: 1080, minHeight: 680, idealHeight: 780)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            rebuildPreviewAndSchedulePDF(immediate: true)
        }
        .onChange(of: options) { _, _ in
            rebuildPreviewAndSchedulePDF(immediate: false)
        }
        .onDisappear {
            renderTask?.cancel()
        }
    }

    // MARK: - Top Toolbar (Matches Backend math.html #pdfPreview .pdf-bar)

    private var topToolbar: some View {
        HStack(spacing: 10) {
            Text(isRendering
                 ? "正在排版…"
                 : "A4 预览 · \(pageCount) 页 · 拖动换序 · 拖底边改题高")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                .lineLimit(1)

            Spacer()

            if isCustomized {
                Button("重置排版") {
                    options.customQuestionOrder = []
                    options.extraHeightMmByQuestionId = [:]
                }
                .font(.system(size: 13))
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accentColor, compact: true))
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showSettingsBar.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text("预览设置")
                    Image(systemName: showSettingsBar ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13))
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accentColor, compact: true))

            Button("保存 PDF", action: savePDFToDisk)
                .font(.system(size: 13))
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accentColor, compact: true))
                .disabled(renderedPDFData == nil || isRendering)

            Button(action: printCurrentPDF) {
                Label("打印试卷", systemImage: "printer")
                    .font(.system(size: 13, weight: .semibold))
            }
            .keyboardShortcut("p", modifiers: .command)
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accentColor, compact: true))
            .disabled(renderedPDFData == nil || isRendering)

            Button("关闭", action: onDismiss)
                .keyboardShortcut(.cancelAction)
                .font(.system(size: 13))
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accentColor, compact: true))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(XiaoyaPalette.cardSurface.opacity(0.92))
    }

    // MARK: - Collapsible Settings Bar (Matches Backend math.js renderPdfSettings)

    private var settingsDrawer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                settingLabel("试卷抬头")
                TextField("练习卷标题", text: $options.title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .frame(maxWidth: 320)
                Spacer()
                Button("导出 Markdown", action: exportMarkdownBundle)
                    .font(.system(size: 13))
                    .buttonStyle(.borderless)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .xiaoyaPointerHover()
            }

            HStack(spacing: 18) {
                HStack(spacing: 8) {
                    settingLabel("显示内容")
                    settingTogglePill("题目", isOn: showQuestionsBinding)
                    settingTogglePill("答案", isOn: $options.showAnswers)
                }

                HStack(spacing: 8) {
                    settingLabel("答案位置")
                    ForEach(ExamWorksheetAnswerPosition.allCases) { pos in
                        settingOptionPill(
                            pos.rawValue,
                            selected: options.answerPosition == pos,
                            disabled: !options.showAnswers
                        ) {
                            options.answerPosition = pos
                        }
                    }
                }
            }

            HStack(spacing: 18) {
                HStack(spacing: 8) {
                    settingLabel("题目间距")
                    ForEach(ExamWorksheetGap.allCases) { gap in
                        settingOptionPill(gap.rawValue, selected: options.questionGap == gap) {
                            options.questionGap = gap
                        }
                    }
                }

                HStack(spacing: 8) {
                    settingLabel("排列方式")
                    ForEach(ExamWorksheetColumns.allCases) { col in
                        settingOptionPill(col.rawValue, selected: options.columns == col) {
                            options.columns = col
                        }
                    }
                }

                HStack(spacing: 8) {
                    settingLabel("字号大小")
                    ForEach(ExamWorksheetFontScale.allCases) { scale in
                        settingOptionPill(scale.rawValue, selected: options.fontScale == scale) {
                            options.fontScale = scale
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(XiaoyaPalette.subtleSurface)
    }

    private var showQuestionsBinding: Binding<Bool> {
        Binding(
            get: { options.showQuestions },
            set: { next in
                if !next && !options.showAnswers {
                    options.showAnswers = true
                }
                options.showQuestions = next
            }
        )
    }

    private func settingLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
            .frame(width: 60, alignment: .leading)
    }

    private func settingOptionPill(
        _ title: String,
        selected: Bool,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? accentColor : XiaoyaStudioPalette.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    selected ? accentColor.opacity(0.12) : XiaoyaPalette.cardSurface,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(selected ? accentColor.opacity(0.45) : XiaoyaPalette.strongHairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .xiaoyaPointerHover()
    }

    private func settingTogglePill(_ title: String, isOn: Binding<Bool>) -> some View {
        settingOptionPill(title, selected: isOn.wrappedValue) {
            isOn.wrappedValue.toggle()
        }
    }

    // MARK: - Interactive A4 Canvas (Drag to Reorder + Drag Bottom Handle to Resize)

    private var previewStage: some View {
        ZStack {
            XiaoyaPalette.subtleSurface
            if let errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 26))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    Text(XiaoyaTextSanitizer.clean(errorMessage))
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                }
            } else if previewPages.isEmpty {
                ProgressView("正在生成 A4 预览…")
                    .font(.system(size: 13))
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 20) {
                        ForEach(previewPages) { page in
                            a4SheetView(page)
                        }
                    }
                    .padding(.vertical, 22)
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func a4SheetView(_ page: ExamA4PreviewPage) -> some View {
        let sheetW: CGFloat = 760
        let scale = sheetW / 595.28 // 210mm in pt
        let sheetH = sheetW * (297.0 / 210.0)
        let marginPt = (14.0 * 72.0 / 25.4) * scale
        let colGapPt = (9.0 * 72.0 / 25.4) * scale
        let headerHPt = (12.0 * 72.0 / 25.4) * scale
        let headerGapPt = (5.0 * 72.0 / 25.4) * scale
        let mmPx = (72.0 / 25.4) * scale

        return VStack(alignment: .leading, spacing: 0) {
            // Sheet header
            VStack(alignment: .leading, spacing: 4) {
                Text("\(page.headerTitle)   /   共 \(page.totalQuestions) 题")
                    .font(.system(size: 14 * scale, weight: .semibold))
                    .foregroundStyle(Color(red: 25/255, green: 42/255, blue: 56/255))
                Spacer(minLength: 0)
                Rectangle()
                    .fill(Color(red: 172/255, green: 187/255, blue: 201/255))
                    .frame(height: 1)
            }
            .frame(height: headerHPt)
            .padding(.bottom, headerGapPt)

            // Body columns
            HStack(alignment: .top, spacing: options.columns == .double ? colGapPt : 0) {
                columnView(
                    items: options.columns == .double ? page.leftColumn : (page.leftColumn + page.rightColumn),
                    mmPx: mmPx,
                    scale: scale
                )
                .frame(maxWidth: .infinity, alignment: .topLeading)

                if options.columns == .double {
                    columnView(
                        items: page.rightColumn,
                        mmPx: mmPx,
                        scale: scale
                    )
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            // Running page folio
            Text("第 \(page.pageNumber) 页 / 共 \(pageCount) 页")
                .font(.system(size: 10 * scale))
                .foregroundStyle(Color(red: 94/255, green: 113/255, blue: 129/255))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 6)
        }
        .padding(marginPt)
        .frame(width: sheetW, height: sheetH, alignment: .top)
        .background(Color.white)
        .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 3)
        .overlay(
            Rectangle()
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
        )
    }

    private func columnView(items: [ExamA4PreviewItem], mmPx: CGFloat, scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                A4InteractiveQuestionBlock(
                    item: item,
                    fontSizePt: options.fontScale.bodyPt * scale,
                    sourceFontSizePt: 10.0 * scale,
                    mmPx: mmPx,
                    isDropTarget: dragTargetId == item.questionId && !item.isAnswerBlock,
                    accent: accentColor,
                    onResizeExtraMm: { nextMm in
                        let clamped = max(0, min(120, nextMm))
                        if clamped <= 0.5 {
                            options.extraHeightMmByQuestionId.removeValue(forKey: item.questionId)
                        } else {
                            options.extraHeightMmByQuestionId[item.questionId] = clamped.rounded()
                        }
                    },
                    onResetExtraMm: {
                        options.extraHeightMmByQuestionId.removeValue(forKey: item.questionId)
                    }
                )
                .modifier(A4DragReorderModifier(
                    enabled: !item.isAnswerBlock,
                    itemId: item.questionId,
                    onTargetChanged: { active in
                        if active {
                            dragTargetId = item.questionId
                        } else if dragTargetId == item.questionId {
                            dragTargetId = nil
                        }
                    },
                    onDropId: { sourceId in
                        reorderQuestion(from: sourceId, beforeOrAt: item.questionId)
                        dragTargetId = nil
                    }
                ))
            }
        }
    }

    private func reorderQuestion(from sourceId: String, beforeOrAt targetId: String) {
        guard sourceId != targetId else { return }
        var currentOrder = currentOrderedQuestionIds()
        guard let fromIdx = currentOrder.firstIndex(of: sourceId),
              let toIdx = currentOrder.firstIndex(of: targetId) else {
            return
        }
        let moved = currentOrder.remove(at: fromIdx)
        currentOrder.insert(moved, at: toIdx)
        options.customQuestionOrder = currentOrder
    }

    private func currentOrderedQuestionIds() -> [String] {
        var ids: [String] = []
        var seen: Set<String> = []
        for page in previewPages where !page.isAnswerSection {
            for item in page.leftColumn + page.rightColumn {
                if seen.insert(item.questionId).inserted {
                    ids.append(item.questionId)
                }
            }
        }
        if ids.isEmpty {
            for sheet in sheets {
                for q in sheet.document.questions where q.isIncluded && seen.insert(q.id).inserted {
                    ids.append(q.id)
                }
            }
        }
        return ids
    }

    // MARK: - Live Preview & PDF Rendering

    private func rebuildPreviewAndSchedulePDF(immediate: Bool) {
        renderTask?.cancel()
        let currentSheets = sheets
        let currentOptions = options
        errorMessage = nil
        previewPages = ExamWorksheetRenderer.buildA4PreviewPages(sheets: currentSheets, options: currentOptions)
        isRendering = true

        renderTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if Task.isCancelled { return }
            }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try ExamWorksheetRenderer.renderPDFData(sheets: currentSheets, options: currentOptions)
                }.value
                if Task.isCancelled { return }
                await MainActor.run {
                    renderedPDFData = data
                    isRendering = false
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isRendering = false
                }
            }
        }
    }

    // MARK: - Print / Save PDF / Export Markdown

    private func printCurrentPDF() {
        guard let data = renderedPDFData, let doc = PDFDocument(data: data) else { return }
        let printInfo = NSPrintInfo.shared.copy() as! NSPrintInfo
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89)
        printInfo.topMargin = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin = 0
        printInfo.rightMargin = 0
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true
        if let op = doc.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: false) {
            op.showsPrintPanel = true
            op.showsProgressPanel = true
            if let window = NSApp.keyWindow {
                op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
            } else {
                op.run()
            }
        }
    }

    private func savePDFToDisk() {
        guard let data = renderedPDFData else { return }
        let panel = NSSavePanel()
        if bankAccent != nil { panel.appearance = NSAppearance(named: .aqua) }
        panel.allowedContentTypes = [.pdf]
        let base = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(base.isEmpty ? "数学错题练习" : base).pdf"
        panel.canCreateDirectories = true
        panel.begin { result in
            guard result == .OK, let targetURL = panel.url else { return }
            do {
                let accessed = targetURL.startAccessingSecurityScopedResource()
                defer { if accessed { targetURL.stopAccessingSecurityScopedResource() } }
                try data.write(to: targetURL, options: .atomic)
                onExportComplete("已保存「\(targetURL.lastPathComponent)」。")
                if revealExportsInFinder {
                    NSWorkspace.shared.activateFileViewerSelecting([targetURL])
                }
                onDismiss()
            } catch {
                errorMessage = "保存 PDF 失败：\(error.localizedDescription)"
            }
        }
    }

    private func exportMarkdownBundle() {
        let panel = NSOpenPanel()
        if bankAccent != nil { panel.appearance = NSAppearance(named: .aqua) }
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "导出 Markdown 到此处"
        panel.begin { result in
            guard result == .OK, let directory = panel.url else { return }
            let currentSheets = sheets
            let figOpts = options.figureOptions
            let base = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeBase = base.isEmpty ? "数学错题练习" : base
            Task {
                do {
                    let target = try await Task.detached(priority: .userInitiated) {
                        let accessed = directory.startAccessingSecurityScopedResource()
                        defer { if accessed { directory.stopAccessingSecurityScopedResource() } }
                        return try ExamDocumentExporter.exportCombinedMarkdownBundle(
                            sheets: currentSheets,
                            to: directory,
                            basename: safeBase,
                            figureOptions: figOpts
                        )
                    }.value
                    onExportComplete("已导出「\(target.lastPathComponent)」。")
                    if revealExportsInFinder {
                        NSWorkspace.shared.activateFileViewerSelecting([target])
                    }
                    onDismiss()
                } catch {
                    errorMessage = "导出 Markdown 失败：\(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - Interactive Question Block (Hover Highlight + Bottom Resize Handle)

private struct A4InteractiveQuestionBlock: View {
    let item: ExamA4PreviewItem
    let fontSizePt: CGFloat
    let sourceFontSizePt: CGFloat
    let mmPx: CGFloat
    let isDropTarget: Bool
    let accent: Color
    let onResizeExtraMm: (Double) -> Void
    let onResetExtraMm: () -> Void

    @State private var isHovered = false
    @State private var isResizing = false
    @State private var liveExtraMm: Double?
    @State private var dragStartMm: Double?

    private var displayedExtraMm: Double {
        liveExtraMm ?? item.extraHeightMm
    }

    private var displayedBottomPadding: CGFloat {
        let baseMm = item.bottomGapMm - item.extraHeightMm
        return CGFloat(max(2.0, baseMm + displayedExtraMm)) * mmPx
    }

    var body: some View {
        let ink = Color(red: 25/255, green: 42/255, blue: 56/255)
        let muted = Color(red: 94/255, green: 113/255, blue: 129/255)
        let ansBlue = Color(red: 38/255, green: 77/255, blue: 115/255)

        VStack(alignment: .leading, spacing: 3) {
            Text(item.sourceLabel)
                .font(.system(size: sourceFontSizePt))
                .foregroundStyle(muted)

            Text(item.bodyText)
                .font(.custom("Songti SC", size: fontSizePt))
                .foregroundStyle(item.isAnswerBlock ? ansBlue : ink)
                .lineSpacing(fontSizePt * 0.4)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(Array(item.figures.enumerated()), id: \.offset) { _, fig in
                Image(decorative: fig, scale: 1.0)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 65.0 * mmPx)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 2)
            }

            if let ans = item.answerText, !ans.isEmpty {
                Text("参考答案  \(ans)")
                    .font(.custom("Songti SC", size: fontSizePt))
                    .foregroundStyle(ansBlue)
                    .lineSpacing(fontSizePt * 0.4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, displayedBottomPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHovered && !item.isAnswerBlock ? Color(red: 241/255, green: 248/255, blue: 255/255) : Color.clear)
        .overlay(alignment: .top) {
            if isDropTarget {
                Rectangle()
                    .fill(accent)
                    .frame(height: 2)
            }
        }
        .overlay(alignment: .bottom) {
            if item.showsResizeHandle {
                ZStack(alignment: .trailing) {
                    Rectangle()
                        .fill(Color.clear)
                        .frame(height: 12)
                        .overlay {
                            Capsule()
                                .fill(isResizing ? accent : Color(red: 137/255, green: 164/255, blue: 189/255))
                                .frame(width: 44, height: 3)
                        }
                    if isResizing || displayedExtraMm > 0.5 {
                        Text("+\(Int(displayedExtraMm.rounded())) mm")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ansBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(red: 232/255, green: 242/255, blue: 252/255), in: RoundedRectangle(cornerRadius: 4))
                            .offset(y: -12)
                    }
                }
                .opacity(isHovered || isResizing ? 1 : 0)
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering {
                        NSCursor.resizeUpDown.push()
                    } else {
                        NSCursor.pop()
                    }
                }
                .onTapGesture(count: 2) {
                    liveExtraMm = nil
                    dragStartMm = nil
                    onResetExtraMm()
                }
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if dragStartMm == nil {
                                dragStartMm = item.extraHeightMm
                                isResizing = true
                            }
                            let start = dragStartMm ?? item.extraHeightMm
                            let deltaMm = Double(value.translation.height / max(0.1, mmPx))
                            liveExtraMm = max(0, min(120, start + deltaMm))
                        }
                        .onEnded { _ in
                            let finalMm = liveExtraMm ?? item.extraHeightMm
                            isResizing = false
                            dragStartMm = nil
                            liveExtraMm = nil
                            onResizeExtraMm(finalMm)
                        }
                )
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct A4DragReorderModifier: ViewModifier {
    let enabled: Bool
    let itemId: String
    let onTargetChanged: (Bool) -> Void
    let onDropId: (String) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable(itemId)
                .dropDestination(for: String.self) { items, _ in
                    guard let sourceId = items.first else { return false }
                    onDropId(sourceId)
                    return true
                } isTargeted: { targeted in
                    onTargetChanged(targeted)
                }
        } else {
            content
        }
    }
}
