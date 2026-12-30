import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaUI

@MainActor
struct MathPaperDrillView: View {
    @ObservedObject var controller: MathStudyController
    let accent: Color

    @State private var showAnswerKey: Bool = false
    @State private var pdfData: Data?
    @State private var isGradingMode: Bool = false

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        Group {
            if let paper = controller.activePaperSession {
                if isGradingMode {
                    MathPaperGradingWorkbench(
                        controller: controller,
                        session: paper,
                        accent: accent,
                        onBackToPreview: { isGradingMode = false }
                    )
                } else {
                    paperPreviewStage(paper)
                }
            } else {
                paperHubStage
            }
        }
        .onChange(of: controller.activePaperSession?.sessionId) { _, _ in
            isGradingMode = false
            showAnswerKey = false
            regeneratePDF()
        }
        .onChange(of: showAnswerKey) { _, _ in
            regeneratePDF()
        }
        .onAppear {
            if controller.activePaperSession != nil && pdfData == nil {
                regeneratePDF()
            }
        }
    }

    // MARK: - Hub: Choose Preset or Resume Pending Paper Batch

    private var paperHubStage: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("双轨纸笔计算单 · 打印手写 + 桌拍秒批 + 错题回流拆解")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("自动混入 40% 近期「小怪兽错点」变式题，页眉自带个人避坑提醒；写完放桌拍下拍照识别，答案由确定性引擎核对（零大模型算术幻觉），做错的题一键带回「过程拆解营」重练！")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .xiaoyaPaperCard(cornerRadius: 20, padding: 20)

                VStack(alignment: .leading, spacing: 12) {
                    Text("一键生成今日 A4 靶向计算单")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14)], spacing: 14) {
                        presetCard(
                            badge: "推荐 · 冲刺疾风算隼",
                            title: "今日靶向综合单（20 题）",
                            desc: "40% 小怪兽错点靶向 + 百以内加减 + 三上乘除脱式 + 三下预习，8 分钟全对自动发卡",
                            symbol: "sparkles",
                            emphasized: true
                        ) {
                            controller.createPaperDrill(preset: "balanced", count: 20)
                        }

                        presetCard(
                            badge: "地基补强",
                            title: "百以内进退位加减单（16 题）",
                            desc: "专注进位加、退位减、连加连减凑整，把最容易反复出错的简单口算练稳",
                            symbol: "plus.forwardslash.minus",
                            emphasized: false
                        ) {
                            controller.createPaperDrill(preset: "foundation_100", count: 16)
                        }

                        presetCard(
                            badge: "三上收口",
                            title: "三上竖式与脱式单（16 题）",
                            desc: "两三位数乘/除一位数（含进位与 0 占位）+ 混合运算脱式，自带对齐辅助格",
                            symbol: "list.number",
                            emphasized: false
                        ) {
                            controller.createPaperDrill(preset: "g3a_core", count: 16)
                        }

                        presetCard(
                            badge: "三下预习",
                            title: "两位数乘两位数预习单（12 题）",
                            desc: "进位加热身 + 两位数乘两位数竖式专练，配虚线数位对齐辅助格",
                            symbol: "square.grid.2x2",
                            emphasized: false
                        ) {
                            controller.createPaperDrill(preset: "g3b_mul2x2", count: 12)
                        }
                    }
                }

                let pending = controller.today?.pendingPaperBatches ?? []
                if !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("待批改的纸质计算单（\(pending.count) 份）")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)

                        VStack(spacing: 10) {
                            ForEach(pending) { batch in
                                HStack(spacing: 14) {
                                    Image(systemName: "doc.plaintext")
                                        .font(XiaoyaType.rounded(20, weight: .semibold))
                                        .foregroundStyle(contrast.onPaper)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("批次 \(batch.batchCode) · \(batch.totalCount) 题（\(batch.day)）")
                                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                            .foregroundStyle(XiaoyaPalette.ink)
                                        if let first = batch.reminders.first {
                                            Text(first)
                                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Button("预览 / 打印") {
                                        controller.openPendingPaperBatch(sessionId: batch.sessionId, openGradingDirectly: false)
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                                    Button("拍照批改") {
                                        controller.openPendingPaperBatch(sessionId: batch.sessionId, openGradingDirectly: true) {
                                            isGradingMode = true
                                        }
                                    }
                                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                }
                                .padding(14)
                                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .xiaoyaPaperCard(cornerRadius: 18, padding: 16)
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    // MARK: - Print Preview & Live Paper Timer

    private func paperPreviewStage(_ session: MathCalcSessionPayload) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Button {
                    controller.closeActivePaperSession()
                } label: {
                    Label("返回列表", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                VStack(alignment: .leading, spacing: 2) {
                    Text("批次 \(session.batchCode ?? "") · 共 \(session.totalCount) 题")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("打印手写后点击右侧「拍照批改」，错题自动回流拆解营")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer()

                // Live paper stopwatch
                Button {
                    controller.togglePaperTimer()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: controller.isPaperTimerRunning ? "pause.fill" : "play.fill")
                        Text(MathScaffoldHelpers.formatClock(seconds: controller.paperElapsedSeconds))
                            .font(XiaoyaType.mono(XiaoyaType.body, weight: .bold))
                        Text(controller.isPaperTimerRunning ? "计时中" : "开始计时")
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: controller.isPaperTimerRunning, compact: true))

                Toggle("核对答案", isOn: $showAnswerKey)
                    .toggleStyle(.checkbox)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))

                Button("存 PDF") {
                    if let pdfData {
                        MathCalcWorksheetRenderer.savePDFData(
                            pdfData,
                            suggestedName: "小芽计算单-\(session.batchCode ?? session.day).pdf"
                        )
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button {
                    if let pdfData {
                        MathCalcWorksheetRenderer.printPDFData(pdfData)
                    }
                } label: {
                    Label("打印", systemImage: "printer.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))

                Button {
                    controller.pausePaperTimer()
                    isGradingMode = true
                } label: {
                    Label("写好了，去拍照批改", systemImage: "camera.viewfinder")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 14)

            ZStack {
                if let pdfData {
                    MathCalcWorksheetPDFView(data: pdfData)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    ProgressView("正在排版 A4 靶向计算单…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .xiaoyaPaperCard(cornerRadius: 16, padding: 8)
        }
    }

    private func presetCard(
        badge: String,
        title: String,
        desc: String,
        symbol: String,
        emphasized: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(badge)
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(emphasized ? contrast.onPaper : XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background((emphasized ? accent : XiaoyaPalette.ink).opacity(0.09), in: Capsule())
                Spacer()
                Image(systemName: symbol)
                    .font(XiaoyaType.rounded(18, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
            }

            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            Text(desc)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action: action) {
                HStack {
                    Text("生成 A4 计算单")
                    Spacer()
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(
                emphasized
                    ? AnyButtonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    : AnyButtonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
            )
            .disabled(controller.isLoading)
        }
        .frame(maxWidth: .infinity, minHeight: 185, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18, borderColor: emphasized ? accent.opacity(0.30) : nil)
    }

    private func regeneratePDF() {
        guard let session = controller.activePaperSession else {
            pdfData = nil
            return
        }
        pdfData = MathCalcWorksheetRenderer.renderPDF(session: session, showAnswers: showAnswerKey)
    }
}

// MARK: - Type-Erased ButtonStyle Helper

private struct AnyButtonStyle: ButtonStyle {
    private let builder: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        builder = { config in AnyView(style.makeBody(configuration: config)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        builder(configuration)
    }
}

// MARK: - Desk Camera Capture + AI OCR + Deterministic Grading Workbench

@MainActor
private struct MathPaperGradingWorkbench: View {
    @ObservedObject var controller: MathStudyController
    let session: MathCalcSessionPayload
    let accent: Color
    let onBackToPreview: () -> Void

    @StateObject private var cameraEngine = ExamDeskCameraEngine()
    @State private var capturedDataURLs: [String] = []
    @State private var capturedThumbnails: [NSImage] = []
    @State private var editableAnswers: [String: String] = [:]
    @State private var recognizedLookup: [String: MathPaperRecognizedItem] = [:]
    @State private var localNotice: String?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    cameraEngine.stop()
                    onBackToPreview()
                } label: {
                    Label("返回打印预览", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                VStack(alignment: .leading, spacing: 2) {
                    Text("纸质计算单批改工作台 · 批次 \(session.batchCode ?? "")")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("桌拍识别手写数字后，由确定性规则引擎逐题核对与归因；任何单题都可随时点改。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer()

                Text("用时 \(MathScaffoldHelpers.formatClock(seconds: max(60, controller.paperElapsedSeconds)))")
                    .font(XiaoyaType.mono(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())

                Button {
                    submitConfirmedPaper()
                } label: {
                    Label("确认交卷并更新小怪兽", systemImage: "checkmark.seal.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                .disabled(controller.isSubmitting)
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 14)

            HSplitView {
                leftCameraPane
                    .frame(minWidth: 360, idealWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                rightAnswerCheckPane
                    .frame(minWidth: 420, idealWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            cameraEngine.startIfAuthorized()
            if editableAnswers.isEmpty {
                for item in session.items {
                    editableAnswers[item.id] = ""
                }
            }
        }
        .onDisappear {
            cameraEngine.stop()
        }
        .onChange(of: controller.paperGradeDraft) { _, draft in
            guard let draft else { return }
            var map: [String: MathPaperRecognizedItem] = [:]
            for item in draft.items {
                map[item.itemId] = item
                editableAnswers[item.itemId] = item.recognizedAnswer
            }
            recognizedLookup = map
        }
    }

    private var leftCameraPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("桌拍摄像头 / 选图")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button("选本机图片") { pickLocalImage() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                Button {
                    captureFromDeskCamera()
                } label: {
                    Label("拍下计算单", systemImage: "camera.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                .disabled(capturedDataURLs.count >= 2)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(XiaoyaPalette.ink.opacity(0.06))
                if let frame = cameraEngine.latestUprightFrameForCompanion() {
                    Image(decorative: frame, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else if let thumb = capturedThumbnails.last {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.viewfinder")
                            .font(XiaoyaType.rounded(34, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text("把写好的 A4 计算单放平在摄像头下，或点右上角「选本机图片」")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)

            if !capturedThumbnails.isEmpty {
                HStack(spacing: 10) {
                    ForEach(Array(capturedThumbnails.enumerated()), id: \.offset) { idx, img in
                        ZStack(alignment: .topTrailing) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 72, height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Button {
                                capturedThumbnails.remove(at: idx)
                                capturedDataURLs.remove(at: idx)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                            }
                            .buttonStyle(.plain)
                            .offset(x: 4, y: -4)
                        }
                    }

                    Spacer()

                    Button {
                        localNotice = nil
                        controller.gradePaperPhotos(sessionId: session.sessionId, imagesDataURLs: capturedDataURLs)
                    } label: {
                        if controller.isGradingPaper {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("正在识别手写答案…")
                            }
                        } else {
                            Label("AI 识别手写答案", systemImage: "sparkles")
                        }
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(controller.isGradingPaper || capturedDataURLs.isEmpty)
                }
            }

            if let notice = localNotice ?? controller.errorMessage {
                Text(notice)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private var rightAnswerCheckPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("逐题核对（可直接键盘修改或手动录入）")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                if let comment = controller.paperGradeDraft?.overallComment, !comment.isEmpty {
                    Text(comment)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(contrast.onPaper)
                        .lineLimit(1)
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(session.items) { item in
                        let rec = recognizedLookup[item.id]
                        let typed = editableAnswers[item.id] ?? ""
                        let matched = item.answerKey.map { MathScaffoldHelpers.answersMatch(typed, expected: $0) } ?? false

                        HStack(spacing: 10) {
                            Text("\(item.index + 1).")
                                .font(XiaoyaType.mono(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .frame(width: 30, alignment: .trailing)

                            Text(item.expression)
                                .font(XiaoyaType.mono(XiaoyaType.body, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .frame(minWidth: 130, alignment: .leading)

                            Text("=")
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)

                            TextField("答案", text: Binding(
                                get: { editableAnswers[item.id] ?? "" },
                                set: { editableAnswers[item.id] = MathScaffoldHelpers.sanitizeDigits($0) }
                            ))
                            .textFieldStyle(.plain)
                            .font(XiaoyaType.mono(XiaoyaType.body, weight: .bold))
                            .multilineTextAlignment(.center)
                            .frame(width: 82)
                            .padding(.vertical, 6)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        typed.isEmpty ? XiaoyaPalette.strongHairline : (matched ? accent : XiaoyaPalette.statusCoral),
                                        lineWidth: 1.4
                                    )
                            )

                            if !typed.isEmpty {
                                Image(systemName: matched ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(matched ? contrast.onPaper : XiaoyaPalette.statusCoral)
                            }

                            if !typed.isEmpty && !matched, let key = item.answerKey {
                                Text("正解 \(key)")
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                            }

                            Spacer()

                            if let note = rec?.scratchNote, !note.isEmpty {
                                Text(note)
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private func captureFromDeskCamera() {
        guard let cg = cameraEngine.latestUprightFrameForCompanion() else {
            localNotice = "未检测到桌拍画面，可点「选本机图片」上传计算单照片。"
            return
        }
        let nsImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        guard let dataURL = encodeJPEGDataURL(cgImage: cg) else {
            localNotice = "图片编码失败，请重试。"
            return
        }
        capturedThumbnails.append(nsImage)
        capturedDataURLs.append(dataURL)
        localNotice = nil
    }

    private func pickLocalImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .webP]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let nsImage = NSImage(data: data) else {
            return
        }
        let mime: String
        if url.pathExtension.lowercased() == "png" {
            mime = "image/png"
        } else if url.pathExtension.lowercased() == "webp" {
            mime = "image/webp"
        } else {
            mime = "image/jpeg"
        }
        capturedThumbnails.append(nsImage)
        capturedDataURLs.append("data:\(mime);base64,\(data.base64EncodedString())")
        localNotice = nil
    }

    private func encodeJPEGDataURL(cgImage: CGImage) -> String? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            return nil
        }
        return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
    }

    private func submitConfirmedPaper() {
        cameraEngine.stop()
        controller.submitPaperAnswers(
            session: session,
            answersByItemId: editableAnswers,
            durationSeconds: max(60, controller.paperElapsedSeconds)
        )
    }
}
