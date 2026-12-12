import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Live A4 Worksheet Print & Export Preview Modal

struct ExamWorksheetPreviewSheet: View {
    let sheets: [ExamDocumentExporter.ExportSheetInput]
    let bankAccent: Color?
    let revealExportsInFinder: Bool
    let onExportComplete: (String) -> Void
    let onDismiss: () -> Void

    @State private var options: ExamWorksheetOptions
    @State private var renderedPDFData: Data?
    @State private var pageCount: Int = 1
    @State private var isRendering = false
    @State private var errorMessage: String?
    @State private var renderTask: Task<Void, Never>?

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
            title: defaultTitle.isEmpty ? "错题重做练习卷" : defaultTitle
        ))
    }

    private var totalQuestionCount: Int {
        sheets.reduce(0) { $0 + $1.document.questions.filter(\.isIncluded).count }
    }

    private var totalFigureCount: Int {
        sheets.reduce(0) { acc, sheet in
            acc + sheet.document.questions.filter(\.isIncluded).reduce(0) { $0 + $1.figureBoxes.count }
        }
    }

    var body: some View {
        Group {
            if let bankAccent {
                bankPreview(accent: bankAccent)
                    .examBankPaper(accent: bankAccent)
                    .frame(width: 980, height: 660)
            } else {
                studioPreview
            }
        }
        .onAppear { scheduleRender(immediate: true) }
        .onChange(of: options) { _, _ in scheduleRender(immediate: false) }
        .onDisappear { renderTask?.cancel() }
    }

    // Reuse the renderer and output actions. The standalone grading workbench keeps its own chrome.
    private func bankPreview(accent: Color) -> some View {
        XiaoyaOverlayShell(
            title: "A4 试卷预览", symbol: "doc.richtext", accent: accent,
            maxWidth: .infinity, maxHeight: .infinity, isFullscreen: true, stagePadding: 0,
            onClose: onDismiss
        ) {
            Text(isRendering ? "正在排版…" : "\(totalQuestionCount) 道题 · \(totalFigureCount) 张配图 · \(pageCount) 页")
                .font(XiaoyaType.system(XiaoyaType.subhead)).foregroundStyle(XiaoyaPalette.secondaryInk)
        } trailing: {
            EmptyView()
        } content: {
            HStack(spacing: 0) {
                ZStack {
                    XiaoyaPalette.subtleSurface
                    if let data = renderedPDFData {
                        WorksheetPDFKitView(data: data, paper: true)
                    } else if errorMessage == nil {
                        Text("正在生成试卷…").foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
                XiaoyaHairlineDivider(vertical: true)
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 13) {
                            Text("试卷抬头").font(XiaoyaType.system(XiaoyaType.sectionTitle, weight: .semibold))
                            TextField("练习卷标题", text: $options.title)
                                .textFieldStyle(.plain).padding(9)
                                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(XiaoyaPalette.strongHairline))
                            bankCheck("显示姓名、日期、用时和星级", $options.showHeaderInfoLine, accent)
                            XiaoyaHairlineDivider()
                            Text("版式与题号").font(XiaoyaType.system(XiaoyaType.sectionTitle, weight: .semibold))
                            bankChoice("书写留白", $options.density)
                            bankChoice("题目顺序", $options.grouping)
                            bankCheck("自动重编题号", $options.renumberSequentially, accent)
                            if options.renumberSequentially {
                                bankCheck("保留原卷题号", $options.showOriginalNumberBadge, accent)
                            }
                            if totalFigureCount > 0 {
                                XiaoyaHairlineDivider()
                                Text("配图").font(XiaoyaType.system(XiaoyaType.sectionTitle, weight: .semibold))
                                bankChoice("处理方式", $options.figureOptions.mode)
                                bankCheck("过滤红笔批改痕迹", $options.figureOptions.removeRedInk, accent)
                                bankCheck("裁去多余白边", $options.figureOptions.autoTrimWhiteMargins, accent)
                                    .disabled(options.figureOptions.mode == .original)
                            }
                        }
                        .padding(18)
                    }
                    XiaoyaHairlineDivider()
                    VStack(spacing: 10) {
                        if let errorMessage {
                            Text(XiaoyaTextSanitizer.clean(errorMessage))
                                .font(XiaoyaType.system(XiaoyaType.caption)).foregroundStyle(XiaoyaPalette.statusCoral)
                        }
                        HStack(spacing: 10) {
                            Button("保存 PDF", action: savePDFToDisk)
                                .disabled(renderedPDFData == nil || isRendering)
                            Button("导出 Markdown", action: exportMarkdownBundle)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        Button(action: printCurrentPDF) {
                            Label("打印试卷", systemImage: "printer").frame(maxWidth: .infinity)
                        }
                        .keyboardShortcut("p", modifiers: .command)
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(renderedPDFData == nil || isRendering)
                    }
                    .padding(14)
                }
                .frame(width: 326)
                .background(XiaoyaPalette.cardSurface.opacity(0.76))
            }
        } overlayLayer: {
            EmptyView()
        }
    }

    private func bankChoice<Choice>(_ label: String, _ selection: Binding<Choice>) -> some View
    where Choice: CaseIterable & Hashable & RawRepresentable, Choice.RawValue == String {
        HStack {
            Text(label).foregroundStyle(XiaoyaPalette.secondaryInk)
            Spacer()
            Menu {
                ForEach(Array(Choice.allCases), id: \.self) { item in
                    Button {
                        selection.wrappedValue = item
                    } label: {
                        if item == selection.wrappedValue { Label(item.rawValue, systemImage: "checkmark") }
                        else { Text(item.rawValue) }
                    }
                }
            } label: {
                Text(selection.wrappedValue.rawValue).font(XiaoyaType.system(XiaoyaType.body))
            }
            .menuStyle(.borderlessButton).fixedSize().xiaoyaPointerHover()
            .accessibilityLabel("\(label)，\(selection.wrappedValue.rawValue)")
        }
    }

    private func bankCheck(_ label: String, _ value: Binding<Bool>, _ accent: Color) -> some View {
        Button {
            value.wrappedValue.toggle()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: value.wrappedValue ? "checkmark.square.fill" : "square")
                    .foregroundStyle(value.wrappedValue ? Color.accentColor : XiaoyaPalette.secondaryInk)
                Text(label)
                Spacer()
            }.padding(.vertical, 3)
        }
        .accessibilityValue(value.wrappedValue ? "已选择" : "未选择")
        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: accent, baseFillOpacity: 0))
    }


    private var studioPreview: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                Image(systemName: "doc.richtext")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("错题练习卷 · 排版预览与打印")
                        .font(.headline)
                    Text("已精选 \(totalQuestionCount) 道错题 · 含 \(totalFigureCount) 张配图 · A4 共 \(pageCount) 页")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isRendering {
                    HStack(spacing: 5) {
                        ProgressView().controlSize(.small)
                        Text("正在排版…").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("关闭") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            HStack(spacing: 0) {
                // Left: Live A4 PDF Preview
                ZStack {
                    Color(nsColor: .underPageBackgroundColor)
                    if let data = renderedPDFData {
                        WorksheetPDFKitView(data: data)
                    } else if let errorMessage {
                        VStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ProgressView("正在生成 A4 练习卷预览…")
                    }
                }
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Right: Controls & Print/Save Actions
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 16) {
                            // 1. Title & Header
                            VStack(alignment: .leading, spacing: 6) {
                                Text("试卷抬头").font(.subheadline.weight(.bold))
                                TextField("输入练习卷标题", text: $options.title)
                                    .textFieldStyle(.roundedBorder)
                                Toggle("顶部显示姓名 / 日期 / 用时 / 星级栏", isOn: $options.showHeaderInfoLine)
                                    .font(.caption)
                            }

                            Divider()

                            // 2. Density & Restructuring
                            VStack(alignment: .leading, spacing: 8) {
                                Text("版式与重组").font(.subheadline.weight(.bold))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("字号与书写留白").font(.caption).foregroundStyle(.secondary)
                                    Picker("", selection: $options.density) {
                                        ForEach(ExamWorksheetDensity.allCases) { d in
                                            Text(d.rawValue).tag(d)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .labelsHidden()
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("题目排列方式").font(.caption).foregroundStyle(.secondary)
                                    Picker("", selection: $options.grouping) {
                                        ForEach(ExamWorksheetGrouping.allCases) { g in
                                            Text(g.rawValue).tag(g)
                                        }
                                    }
                                    .pickerStyle(.segmented)
                                    .labelsHidden()
                                }

                                Toggle("自动重编题号（1, 2, 3…）", isOn: $options.renumberSequentially)
                                    .font(.caption)

                                if options.renumberSequentially {
                                    Toggle("在题号旁保留 [原第X题] 溯源标注", isOn: $options.showOriginalNumberBadge)
                                        .font(.caption)
                                        .padding(.leading, 16)
                                }
                            }

                            Divider()

                            // 3. Figure Print Cleaning
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("配图白底净化").font(.subheadline.weight(.bold))
                                    Spacer()
                                    Text("\(totalFigureCount) 张")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Picker("", selection: $options.figureOptions.mode) {
                                    ForEach(ExamFigureCleanMode.allCases) { m in
                                        Text(m.rawValue).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()

                                Toggle("过滤老师红笔批改痕迹（适合数轴/几何图）", isOn: $options.figureOptions.removeRedInk)
                                    .font(.caption)

                                Toggle("自动裁去配图多余白边", isOn: $options.figureOptions.autoTrimWhiteMargins)
                                    .font(.caption)
                                    .disabled(options.figureOptions.mode == .original)

                                Text("默认「彩色净白底」会自动漂白手机拍出来的灰黄纸底，让插图无补丁感融入白纸；窄图自动左文右图并排省纸。")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(16)
                    }

                    Divider()

                    // Bottom Action Bar
                    VStack(spacing: 8) {
                        Button {
                            printCurrentPDF()
                        } label: {
                            Label("直接打印 (⌘P)", systemImage: "printer.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut("p", modifiers: .command)
                        .disabled(renderedPDFData == nil)

                        HStack(spacing: 8) {
                            Button {
                                savePDFToDisk()
                            } label: {
                                Label("保存 PDF", systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(renderedPDFData == nil)

                            Button {
                                exportMarkdownBundle()
                            } label: {
                                Label("导出 Markdown", systemImage: "doc.text")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(14)
                    .background(.bar)
                }
                .frame(width: 310)
            }
        }
        .frame(width: 960, height: 700)
    }

    // MARK: - Live Asynchronous Rendering

    private func scheduleRender(immediate: Bool) {
        renderTask?.cancel()
        let currentOptions = options
        let currentSheets = sheets
        isRendering = true
        errorMessage = nil

        renderTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
            }
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    try ExamWorksheetRenderer.renderPDFData(sheets: currentSheets, options: currentOptions)
                }.value
                guard !Task.isCancelled else { return }
                renderedPDFData = data
                pageCount = PDFDocument(data: data)?.pageCount ?? 1
                isRendering = false
            } catch {
                guard !Task.isCancelled else { return }
                renderedPDFData = nil
                pageCount = 0
                errorMessage = error.localizedDescription
                isRendering = false
            }
        }
    }

    // MARK: - Print & Export Actions

    private func printCurrentPDF() {
        guard let data = renderedPDFData, let doc = PDFDocument(data: data) else { return }
        let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4
        printInfo.topMargin = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin = 0
        printInfo.rightMargin = 0
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        guard let op = doc.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: true) else {
            return
        }
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    private func savePDFToDisk() {
        guard let data = renderedPDFData else { return }
        let panel = NSSavePanel()
        if bankAccent != nil { panel.appearance = NSAppearance(named: .aqua) }
        panel.allowedContentTypes = [.pdf]
        let base = options.title.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = "\(base.isEmpty ? "错题重做练习卷" : base).pdf"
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
            let safeBase = base.isEmpty ? "错题重做练习卷" : base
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

private struct WorksheetPDFKitView: NSViewRepresentable {
    let data: Data
    var paper = false

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = paper ? NSColor(XiaoyaPalette.stagePaperBottom) : .underPageBackgroundColor
        view.document = PDFDocument(data: data)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        let previousPageIndex = nsView.currentPage.flatMap { nsView.document?.index(for: $0) } ?? 0
        let newDoc = PDFDocument(data: data)
        nsView.document = newDoc
        if let newDoc, previousPageIndex < newDoc.pageCount, let targetPage = newDoc.page(at: previousPageIndex) {
            nsView.go(to: targetPage)
        }
    }
}
