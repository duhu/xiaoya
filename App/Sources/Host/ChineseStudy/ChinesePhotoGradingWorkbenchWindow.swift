import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

/// Standalone, freely resizable & full-screen-capable macOS Workbench Window for Chinese Photo Grading.
/// Replicates `ExamStudioView` (`小芽作业台`) spatial proportions (1360x860, Morning-Paper 54pt top bar,
/// draggable HSplitView, shared `XiaoyaDeskCapture` camera/cast/local stage, zoomable photo canvas,
/// and spacious Generative UI right panel) while binding directly to `ChineseStudyController` with zero IPC.
@MainActor
final class ChinesePhotoGradingWindowController: NSObject, NSWindowDelegate {
    static let shared = ChinesePhotoGradingWindowController()

    private var window: NSWindow?
    private weak var boundController: ChineseStudyController?

    func present(
        controller: ChineseStudyController,
        initialMode: ChineseStudyCaptureMode,
        brandGreen: Color
    ) {
        boundController = controller
        let rootView = ChinesePhotoGradingWorkbenchView(
            controller: controller,
            initialMode: initialMode,
            brandGreen: brandGreen,
            onCloseWindow: { [weak self] in
                self?.close()
            }
        )

        if let existing = window {
            existing.contentViewController = NSHostingController(rootView: rootView)
            existing.title = windowTitle(for: initialMode)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = windowTitle(for: initialMode)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.collectionBehavior = [.fullScreenPrimary]
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 1020, height: 680)
        win.setContentSize(NSSize(width: 1360, height: 860))
        win.center()
        win.delegate = self
        win.backgroundColor = NSColor(red: 0.957, green: 0.953, blue: 0.933, alpha: 1.0)
        window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        if let controller = boundController {
            controller.activeCaptureMode = nil
            if controller.isRunningAI {
                controller.cancelActiveAITask()
            } else if controller.aiGradingVisual != nil {
                controller.aiGradingVisual = nil
            }
        }
        window = nil
    }

    private func windowTitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "小芽语文 · 课本拍照识词台"
        case .gradeDictation: return "小芽语文 · 默写纸 AI 批改台"
        case .scoreHandwriting: return "小芽语文 · 硬笔写字视觉诊断台"
        }
    }
}

// MARK: - Standalone Workbench Root View (Matches ExamStudioView Proportions & Palette)

struct ChinesePhotoGradingWorkbenchView: View {
    @ObservedObject var controller: ChineseStudyController
    let initialMode: ChineseStudyCaptureMode
    let brandGreen: Color
    let onCloseWindow: () -> Void

    @StateObject private var cameraEngine = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()

    @State private var sourceTab: XiaoyaDeskCaptureSourceTab = .camera
    @State private var stagedImage: CGImage? = nil
    @State private var stagedSourceLabel: String = ""
    @State private var usbLiveImage: CGImage? = nil
    @State private var roiNormRect: CGRect? = nil
    @State private var dragStartNorm: CGPoint? = nil
    @State private var captureErrorHint: String? = nil

    @State private var selectedDimKey: String? = nil
    @State private var highlightedPinId: String? = nil
    @State private var showRawReasoning: Bool = false

    private let canvasBG = Color(red: 0.957, green: 0.953, blue: 0.933)
    private let ink = Color(red: 0.08, green: 0.21, blue: 0.18)
    private let muted = Color(red: 0.36, green: 0.45, blue: 0.41)

    private var activeMode: ChineseStudyCaptureMode {
        controller.aiGradingVisual?.mode ?? controller.activeCaptureMode ?? initialMode
    }

    private var isShowingGrading: Bool {
        controller.aiGradingVisual != nil
    }

    var body: some View {
        ZStack {
            canvasBG.ignoresSafeArea()

            VStack(spacing: 0) {
                workbenchTopBar
                Divider().opacity(0.45)

                HSplitView {
                    leftStagePane
                        .frame(minWidth: 420, idealWidth: 660, maxWidth: .infinity, maxHeight: .infinity)

                    rightReportPane
                        .frame(minWidth: 460, idealWidth: 680, maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            wireCastCallbacks()
            if !isShowingGrading {
                cameraEngine.startIfAuthorized()
            }
        }
        .onDisappear {
            cameraEngine.stop()
            castSession.stop()
            usbLiveImage = nil
        }
        .onChange(of: sourceTab) { _, next in
            captureErrorHint = nil
            usbLiveImage = nil
            guard !isShowingGrading && stagedImage == nil else { return }
            switch next {
            case .camera:
                castSession.stop()
                cameraEngine.startIfAuthorized()
            case .phoneCast:
                cameraEngine.stop()
                castSession.start()
            case .localFile:
                cameraEngine.stop()
                castSession.stop()
            }
        }
        .onChange(of: isShowingGrading) { _, grading in
            if grading {
                cameraEngine.stop()
                castSession.stop()
            }
        }
    }

    // MARK: - 54pt Morning-Paper Top Bar (1:1 ExamStudioView Style)

    private var workbenchTopBar: some View {
        HStack(spacing: 12) {
            // Reserve space for macOS traffic lights when fullSizeContentView
            Color.clear.frame(width: 68, height: 1)

            HStack(spacing: 8) {
                Image(systemName: activeMode == .scoreHandwriting ? "pencil.and.outline" : (activeMode == .gradeDictation ? "text.badge.checkmark" : "text.magnifyingglass"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(brandGreen)
                    .frame(width: 28, height: 28)
                    .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(modeTitle)
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text(controller.aiGradingVisual?.stageLabel ?? modeSubtitle)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            // Center source switcher pill bar (when capturing) or anchor/reasoning pills (when grading)
            if !isShowingGrading && stagedImage == nil {
                HStack(spacing: 4) {
                    sourcePill(.camera, label: "书桌摄像头", icon: "camera.fill")
                    sourcePill(.phoneCast, label: "手机扫码 / USB", icon: "iphone.radiowaves.left.and.right")
                    sourcePill(.localFile, label: "选本机图片", icon: "photo.on.rectangle")
                }
                .padding(3)
                .background(ink.opacity(0.06), in: Capsule())
            } else if let visual = controller.aiGradingVisual {
                HStack(spacing: 8) {
                    if visual.mode == .scoreHandwriting && visual.anchorCountUsed > 0 {
                        XiaoyaStatusBadge(text: "已对齐 \(visual.anchorCountUsed) 条锚点", symbol: "slider.horizontal.3", tint: brandGreen)
                    }
                    if !visual.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { showRawReasoning.toggle() }
                        } label: {
                            Label(showRawReasoning ? "收起原始分析" : "原始分析", systemImage: "doc.text.magnifyingglass")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(ink.opacity(0.06), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
            }

            Spacer()

            // Trailing quick action (1 primary CTA max)
            if let visual = controller.aiGradingVisual {
                if visual.isScanning {
                    Button("停止分析") {
                        controller.cancelActiveAITask()
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                } else {
                    Button(visual.errorMessage != nil ? fallbackButtonTitle : confirmButtonTitle) {
                        controller.dismissAIGradingVisualAndContinue()
                        onCloseWindow()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
            } else {
                Button {
                    pasteImageFromClipboard()
                } label: {
                    Label("粘贴图片", systemImage: "doc.on.clipboard")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white, in: Capsule())
                        .overlay(Capsule().stroke(ink.opacity(0.1), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .keyboardShortcut("v", modifiers: .command)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Color.white.opacity(0.9))
    }

    private func sourcePill(_ tab: XiaoyaDeskCaptureSourceTab, label: String, icon: String) -> some View {
        Button {
            sourceTab = tab
        } label: {
            Label(label, systemImage: icon)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(sourceTab == tab ? .white : ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(sourceTab == tab ? brandGreen : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    // MARK: - Left Pane: Live Capture Stage OR Zoomable High-Res Scan Stage

    private var leftStagePane: some View {
        VStack(spacing: 10) {
            if let visual = controller.aiGradingVisual {
                ChinesePhotoScanStageView(
                    state: visual,
                    brandGreen: brandGreen,
                    ink: ink,
                    muted: muted,
                    highlightedPinId: $highlightedPinId,
                    onRetake: {
                        restartCapture()
                    }
                )
            } else if let staged = stagedImage {
                stagedReviewPane(staged)
            } else {
                captureSourcePane
            }

            if let hint = captureErrorHint, !hint.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.orange)
                    Text(hint)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.red.opacity(0.85))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.trailing, 8)
    }

    @ViewBuilder
    private var captureSourcePane: some View {
        switch sourceTab {
        case .camera:
            cameraCaptureView
        case .phoneCast:
            phoneCastCaptureView
        case .localFile:
            localFileCaptureView
        }
    }

    private var cameraCaptureView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if !cameraEngine.devices.isEmpty {
                    Picker("摄像头", selection: Binding(
                        get: { cameraEngine.selectedDeviceId ?? "" },
                        set: { id in cameraEngine.selectDevice(id: id, restartIfRunning: true) }
                    )) {
                        ForEach(cameraEngine.devices) { dev in
                            Text("\(dev.name)（\(dev.kindLabel)）").tag(dev.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 260)
                }
                Button("旋转 90°") { cameraEngine.rotateClockwise() }.buttonStyle(.bordered)
                Button(cameraEngine.calibration.isMirrored ? "已镜像" : "镜像") { cameraEngine.toggleMirror() }.buttonStyle(.bordered)
                Spacer()
                Text(cameraEngine.statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

                if let preview = cameraEngine.previewImage {
                    Image(decorative: preview, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 40))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(cameraEngine.errorMessage ?? cameraEngine.statusMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                }

                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Button {
                            pickLocalImageFile()
                        } label: {
                            Label("选图片", systemImage: "photo.on.rectangle")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Color.black.opacity(0.62), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        Button {
                            captureFromCamera()
                        } label: {
                            Label(activeMode == .extractWords ? "拍摄并框选" : "拍摄并立即 AI 诊断", systemImage: "camera.fill")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(cameraEngine.previewImage != nil ? brandGreen : Color.gray.opacity(0.5), in: Capsule())
                                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
                        }
                        .buttonStyle(.plain)
                        .disabled(cameraEngine.previewImage == nil)
                        .xiaoyaPointerHover()
                    }
                    .padding(.bottom, 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var phoneCastCaptureView: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

                if let usbCG = usbLiveImage {
                    Image(decorative: usbCG, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else if let live = castSession.livePreviewImage {
                    Image(nsImage: live)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    VStack(spacing: 14) {
                        if let qr = castSession.qrCodeImage {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 210, height: 210)
                                .padding(12)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            ProgressView("正在生成二维码…")
                                .tint(.white)
                                .foregroundStyle(.white)
                                .frame(width: 210, height: 210)
                        }
                        Text("手机微信或浏览器扫码拍一页，自动传回并开始诊断")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        if !castSession.lanURLString.isEmpty {
                            Text(castSession.lanURLString)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.75))
                                .textSelection(.enabled)
                        }
                        Text(castSession.statusText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(brandGreen)
                    }
                }

                VStack {
                    Spacer()
                    if castSession.isUSBDeskActive {
                        Button("遥控手机拍高清照片") {
                            _ = castSession.requestUSBDeskRemoteCapture()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                        .padding(.bottom, 16)
                    } else if castSession.livePreviewImage != nil {
                        Button("定格并立即开始诊断") {
                            if let data = castSession.captureLiveFrameData(),
                               let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                                handleIncomingImage(cg, source: "手机实时展台")
                            }
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                        .padding(.bottom, 16)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var localFileCaptureView: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 48, weight: .medium))
                .foregroundStyle(brandGreen.opacity(0.85))
            Text("选择或拖入一张清晰的作业本、默写纸或课本照片")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text("支持 JPEG / PNG / HEIC，也支持直接按 ⌘V 粘贴截图")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
            Button {
                pickLocalImageFile()
            } label: {
                Label("选取本机照片…", systemImage: "folder.fill")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(brandGreen.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
        )
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            handleDroppedProviders(providers)
        }
    }

    private func stagedReviewPane(_ cgImage: CGImage) -> some View {
        let allowCrop = activeMode == .extractWords
        return VStack(spacing: 10) {
            HStack {
                Text(allowCrop ? "可在图上拖框圈选词语区域（不框选则识别整页）" : "请确认照片清晰可读")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if allowCrop && roiNormRect != nil {
                    Button("清除框选") { roiNormRect = nil }.buttonStyle(.bordered)
                }
                Button("重选照片") {
                    stagedImage = nil
                    roiNormRect = nil
                    if sourceTab == .camera { cameraEngine.startIfAuthorized() }
                    else if sourceTab == .phoneCast { castSession.start() }
                }
                .buttonStyle(.bordered)
                Button("开始 AI 诊断") {
                    deliverStagedImage(cgImage)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }

            GeometryReader { geo in
                let imgSize = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
                let fitRect = aspectFitRect(imageSize: imgSize, in: geo.size)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .frame(width: fitRect.width, height: fitRect.height)
                        .position(x: fitRect.midX, y: fitRect.midY)

                    if allowCrop, let roi = roiNormRect {
                        Rectangle()
                            .fill(Color.yellow.opacity(0.16))
                            .overlay(Rectangle().stroke(Color.yellow, lineWidth: 2))
                            .frame(width: max(2, roi.width * fitRect.width), height: max(2, roi.height * fitRect.height))
                            .offset(x: fitRect.minX + roi.minX * fitRect.width, y: fitRect.minY + roi.minY * fitRect.height)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            guard allowCrop, fitRect.width > 10, fitRect.height > 10 else { return }
                            let p1 = CGPoint(
                                x: min(1, max(0, (value.startLocation.x - fitRect.minX) / fitRect.width)),
                                y: min(1, max(0, (value.startLocation.y - fitRect.minY) / fitRect.height))
                            )
                            let p2 = CGPoint(
                                x: min(1, max(0, (value.location.x - fitRect.minX) / fitRect.width)),
                                y: min(1, max(0, (value.location.y - fitRect.minY) / fitRect.height))
                            )
                            roiNormRect = CGRect(
                                x: min(p1.x, p2.x), y: min(p1.y, p2.y),
                                width: abs(p2.x - p1.x), height: abs(p2.y - p1.y)
                            )
                        }
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    // MARK: - Right Pane: Spacious Generative UI Dashboard (or Ready Guide)

    private var rightReportPane: some View {
        VStack(spacing: 0) {
            if let visual = controller.aiGradingVisual {
                ChinesePhotoGradingRightCanvas(
                    state: visual,
                    brandGreen: brandGreen,
                    ink: ink,
                    muted: muted,
                    selectedDimKey: $selectedDimKey,
                    highlightedPinId: $highlightedPinId,
                    showRawReasoning: showRawReasoning
                )
                .padding(16)

                Divider().opacity(0.45)

                // Spacious footer status & CTA bar
                HStack(spacing: 10) {
                    if visual.isScanning {
                        ProgressView(value: visual.progress, total: 1.0)
                            .tint(brandGreen)
                            .frame(maxWidth: 240)
                        Text("\(Int((visual.progress * 100).rounded()))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(muted)
                    } else if let err = visual.errorMessage {
                        Text(err)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .lineLimit(2)
                    } else if let total = visual.aiTotal, visual.mode == .scoreHandwriting {
                        let fivePt = String(format: "%.1f", Double(total) / 5.0)
                        Text("诊断完成：\(total) / 25 分（\(fivePt) 分制）")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    } else if visual.mode == .gradeDictation && visual.isComplete {
                        let wrong = visual.gradedWords.filter(\.isWrong).count
                        Text("已批改 \(visual.gradedWords.count) 词 · 正确 \(max(0, visual.gradedWords.count - wrong)) · 待订正 \(wrong)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    } else if visual.mode == .extractWords && visual.isComplete {
                        Text("共识取 \(visual.extractedCandidates.count) 个词语")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    }

                    Spacer()

                    if !visual.isScanning {
                        Button("重拍 / 换图") {
                            restartCapture()
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))

                        Button(visual.errorMessage != nil ? fallbackButtonTitle : confirmButtonTitle) {
                            controller.dismissAIGradingVisualAndContinue()
                            onCloseWindow()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.85))
            } else {
                readyPlaceholderPane
            }
        }
        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(ink.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.leading, 8)
    }

    private var readyPlaceholderPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Label("等待作业照片", systemImage: "sparkles")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Text("在左侧拍摄、手机扫码或拖入照片，这里将实时生成可视化诊断报告")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(3)
            }

            VStack(spacing: 10) {
                if activeMode == .scoreHandwriting {
                    featureHintRow(icon: "wand.and.stars", title: "自动剥离红笔与纸背透字", detail: "老师红笔批改、透字与干净擦除绝不误扣涂改分")
                    featureHintRow(icon: "chart.bar.xaxis", title: "25 分仪表盘 + 五维能力雷达图", detail: "占格 / 字距 / 结构 / 主笔 / 涂改 5 分起扣量化诊断")
                    featureHintRow(icon: "square.grid.2x2", title: "田字格几何辅助线改字图解", detail: "精准挑出 1 个最值得改的字，用辅助线画出怎么写就得分")
                    featureHintRow(icon: "person.2.fill", title: "今日好字榜 + 家长沟通小贴士", detail: "2~3 个亮点好字与一句明日最高优提分口令")
                } else if activeMode == .gradeDictation {
                    featureHintRow(icon: "text.badge.checkmark", title: "逐词比对今日默写词单", detail: "自动识别错别字、同音字、漏写与笔画失误")
                    featureHintRow(icon: "mappin.and.ellipse", title: "左侧纸面高亮定位", detail: "错词直接标注在左侧原图，支持双指/按钮放大核对")
                } else {
                    featureHintRow(icon: "text.magnifyingglass", title: "课本生字词一键识取", detail: "支持自由框选识别区域，自动过滤题号与页码")
                }
            }

            Spacer()

            HStack {
                Text("提示：可拖拽窗口四角放大或全屏，也可拖动中间分割线调节左右宽度")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                Spacer()
                Button("选取本机照片") {
                    sourceTab = .localFile
                    pickLocalImageFile()
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func featureHintRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(brandGreen)
                .frame(width: 30, height: 30)
                .background(brandGreen.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(detail)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }
            Spacer()
        }
        .padding(11)
        .background(canvasBG.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Capture & Delivery Actions

    private func wireCastCallbacks() {
        castSession.onPhotoCaptured = { data, name in
            Task { @MainActor in
                guard stagedImage == nil, !isShowingGrading else { return }
                guard let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else {
                    captureErrorHint = "收到的手机照片无法解码，请重试。"
                    return
                }
                handleIncomingImage(cg, source: "手机传图(\(name))")
            }
        }
        castSession.onUSBDeskLiveFrame = { cgImage, _, _ in
            Task { @MainActor in
                usbLiveImage = cgImage
            }
        }
        castSession.onUSBDeskDisconnected = {
            Task { @MainActor in
                usbLiveImage = nil
            }
        }
        castSession.onUSBDeskHighResCaptured = { data, name in
            Task { @MainActor in
                guard let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else { return }
                handleIncomingImage(cg, source: "USB 机位(\(name))")
            }
        }
    }

    private func captureFromCamera() {
        captureErrorHint = nil
        switch cameraEngine.captureSnapshot(force: true, applyROI: false) {
        case .captured(let snap):
            handleIncomingImage(snap.image, source: snap.deviceName)
        case .duplicateWarning(let msg):
            captureErrorHint = msg
        case .unavailable(let msg):
            captureErrorHint = msg
        }
    }

    private func pickLocalImageFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .heic, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url),
              let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else {
            captureErrorHint = "无法读取所选图片文件。"
            return
        }
        handleIncomingImage(cg, source: url.lastPathComponent)
    }

    private func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
           let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
            handleIncomingImage(cg, source: "剪贴板图片")
        } else if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL],
                  let first = urls.first,
                  let data = try? Data(contentsOf: first),
                  let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
            handleIncomingImage(cg, source: first.lastPathComponent)
        } else {
            captureErrorHint = "剪贴板里没有可用的图片。"
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let first = providers.first else { return false }
        if first.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            first.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil),
                      let imgData = try? Data(contentsOf: url),
                      let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: imgData) else { return }
                Task { @MainActor in
                    self.handleIncomingImage(cg, source: url.lastPathComponent)
                }
            }
            return true
        }
        return false
    }

    private func handleIncomingImage(_ cg: CGImage, source: String) {
        captureErrorHint = nil
        cameraEngine.stop()
        castSession.stop()
        if activeMode == .extractWords {
            stagedImage = cg
            stagedSourceLabel = source
            roiNormRect = nil
        } else {
            // For handwriting scoring & dictation grading: jump straight into live scanning & Generative UI!
            stagedSourceLabel = source
            deliverStagedImage(cg)
        }
    }

    private func deliverStagedImage(_ fullImage: CGImage) {
        let finalImage: CGImage
        if activeMode == .extractWords, let roi = roiNormRect, roi.width >= 0.04, roi.height >= 0.04 {
            let cropPx = CGRect(
                x: roi.minX * CGFloat(fullImage.width),
                y: roi.minY * CGFloat(fullImage.height),
                width: roi.width * CGFloat(fullImage.width),
                height: roi.height * CGFloat(fullImage.height)
            ).integral
            finalImage = fullImage.cropping(to: cropPx) ?? fullImage
        } else {
            finalImage = fullImage
        }
        let prepared = downscaleIfNeeded(finalImage, maxLongEdge: 2048)
        guard let jpegData = encodeJPEG(prepared, quality: 0.88) else {
            captureErrorHint = "照片编码失败，请重试。"
            return
        }
        stagedImage = nil
        roiNormRect = nil
        let photo = XiaoyaDeskCapturedPhoto(
            image: prepared,
            jpegData: jpegData,
            mimeType: "image/jpeg",
            sourceLabel: stagedSourceLabel.isEmpty ? "书桌照片" : stagedSourceLabel
        )
        controller.handleCapturedPhoto(photo, mode: activeMode)
    }

    private func restartCapture() {
        let currentMode = activeMode
        controller.cancelActiveAITask()
        controller.activeCaptureMode = currentMode
        stagedImage = nil
        roiNormRect = nil
        selectedDimKey = nil
        highlightedPinId = nil
        if sourceTab == .camera {
            cameraEngine.startIfAuthorized()
        } else if sourceTab == .phoneCast {
            castSession.start()
        }
    }

    private func downscaleIfNeeded(_ image: CGImage, maxLongEdge: CGFloat) -> CGImage {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let longest = max(w, h)
        guard longest > maxLongEdge else { return image }
        let scale = maxLongEdge / longest
        let nw = max(1, Int((w * scale).rounded()))
        let nh = max(1, Int((h * scale).rounded()))
        guard let ctx = CGContext(
            data: nil, width: nw, height: nh,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? image
    }

    private func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    private func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    private var modeTitle: String {
        switch activeMode {
        case .extractWords: return "课本拍照识词台"
        case .gradeDictation: return "默写纸 AI 视觉批改台"
        case .scoreHandwriting: return "硬笔写字视觉诊断台"
        }
    }

    private var modeSubtitle: String {
        switch activeMode {
        case .extractWords: return "拍照或选图识取课本生字词语，一键加入默写词库"
        case .gradeDictation: return "拍摄默写纸，逐词定位批改并标出错因"
        case .scoreHandwriting: return "三年级硬笔 25 分五维量化诊断 · 自动剥离红笔批改"
        }
    }

    private var confirmButtonTitle: String {
        switch activeMode {
        case .extractWords: return "确认并加入词库"
        case .gradeDictation: return "去核对批改结果"
        case .scoreHandwriting: return "确认分数去自检"
        }
    }

    private var fallbackButtonTitle: String {
        switch activeMode {
        case .extractWords: return "手动输入词语"
        case .gradeDictation: return "切换手动批改"
        case .scoreHandwriting: return "切换手动自评"
        }
    }
}
