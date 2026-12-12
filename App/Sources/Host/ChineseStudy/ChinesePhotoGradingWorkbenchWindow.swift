import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

/// Standalone, freely resizable & full-screen-capable macOS Workbench Window for Chinese Photo Grading.
/// Locks `NSHostingController.sizingOptions = []` so SwiftUI content changes NEVER auto-shrink or jump the window.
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
        if let existing = window, boundController === controller {
            existing.title = windowTitle(for: initialMode)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        boundController = controller
        let rootView = ChinesePhotoGradingWorkbenchView(
            controller: controller,
            initialMode: initialMode,
            brandGreen: brandGreen,
            onCloseWindow: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        // CRITICAL: Prevent NSHostingController from auto-resizing the NSWindow when SwiftUI subviews swap!
        hosting.sizingOptions = []

        let win = NSWindow(contentViewController: hosting)
        win.title = windowTitle(for: initialMode)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.collectionBehavior = [.fullScreenPrimary]
        win.isReleasedWhenClosed = false
        win.contentMinSize = NSSize(width: 1060, height: 700)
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
        case .extractWords: return "课本识词"
        case .gradeDictation: return "默写打分"
        case .scoreHandwriting: return "写字打分"
        }
    }
}

// MARK: - Standalone Workbench Root View

struct ChinesePhotoGradingWorkbenchView: View {
    @ObservedObject var controller: ChineseStudyController
    let initialMode: ChineseStudyCaptureMode
    let brandGreen: Color
    let onCloseWindow: () -> Void

    @StateObject private var cameraEngine = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()

    @State private var stagedImage: CGImage? = nil
    @State private var stagedSourceLabel: String = ""
    @State private var usbLiveImage: CGImage? = nil
    @State private var roiNormRect: CGRect? = nil
    @State private var captureErrorHint: String? = nil
    @State private var qrExpanded: Bool = true

    @State private var selectedDimKey: String? = nil
    @State private var highlightedPinId: String? = nil
    @State private var showRawReasoning: Bool = false
    @State private var castSetupTask: Task<Void, Never>? = nil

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
                        .frame(minWidth: 440, idealWidth: 660, maxWidth: .infinity, maxHeight: .infinity)

                    rightReportPane
                        .frame(minWidth: 460, idealWidth: 680, maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            wireCastCallbacks()
            if !isShowingGrading {
                cameraEngine.startIfAuthorized()
                startCastSessionWithRelay()
            }
        }
        .onDisappear {
            castSetupTask?.cancel()
            castSetupTask = nil
            cameraEngine.stop()
            castSession.stop()
            usbLiveImage = nil
        }
        .onChange(of: isShowingGrading) { _, grading in
            if grading {
                castSetupTask?.cancel()
                castSetupTask = nil
                cameraEngine.stop()
                castSession.stop()
            } else {
                cameraEngine.startIfAuthorized()
                startCastSessionWithRelay()
            }
        }
    }

    // MARK: - Minimal Left-Aligned 52pt Top Bar (Zero Redundant Controls)

    private var workbenchTopBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: activeMode == .scoreHandwriting ? "pencil.and.outline" : (activeMode == .gradeDictation ? "text.badge.checkmark" : "text.magnifyingglass"))
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(brandGreen)
                    .frame(width: 26, height: 26)
                    .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Text(modeTitle)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)

                if let stage = controller.aiGradingVisual?.stageLabel, !stage.isEmpty {
                    Text("·")
                        .foregroundStyle(muted.opacity(0.6))
                    Text(stage)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            if let visual = controller.aiGradingVisual {
                if visual.isScanning {
                    HStack(spacing: 8) {
                        ProgressView(value: visual.progress, total: 1.0)
                            .tint(brandGreen)
                            .frame(width: 130)
                        Text("\(Int((visual.progress * 100).rounded()))%")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(brandGreen)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(brandGreen.opacity(0.09), in: Capsule())

                    Button("停止分析") {
                        controller.cancelActiveAITask()
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                } else {
                    if visual.mode == .scoreHandwriting && visual.anchorCountUsed > 0 {
                        XiaoyaStatusBadge(text: "已对齐 \(visual.anchorCountUsed) 条锚点", symbol: "slider.horizontal.3", tint: brandGreen)
                    }

                    Button(visual.errorMessage != nil ? fallbackButtonTitle : confirmButtonTitle) {
                        controller.dismissAIGradingVisualAndContinue()
                        onCloseWindow()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
        .background(Color.white.opacity(0.92))
    }

    // MARK: - Left Pane: Unified In-Viewfinder Floating HUD Capture OR Clean Zoomable Photo Stage

    private var leftStagePane: some View {
        VStack(spacing: 8) {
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
                unifiedViewfinderStage
            }

            if let hint = captureErrorHint, !hint.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.orange)
                    Text(hint)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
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

    /// Unified single viewfinder: live camera / phone preview fills 100% of frame;
    /// Top floating overlay holds Phone QR + LAN URL (right) and compact Camera Picker / Rotate / Mirror (left);
    /// Bottom floating glass dock holds 摄像头拍照 | 选择本机照片 | 粘贴照片.
    private var unifiedViewfinderStage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

            // Primary visual feed (USB/Live Cast takes priority when actively connected, else desk camera)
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
            } else if let preview = cameraEngine.previewImage {
                Image(decorative: preview, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                    Text(cameraEngine.errorMessage ?? "请放置作业本于镜头下，或用右上角手机扫码 / 下方选图")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
            }

            // Floating HUD overlay inside the viewfinder (keeps center writing area completely open!)
            VStack(spacing: 0) {
                // TOP ROW inside viewfinder: Camera controls (left) + Phone QR & URL card (right)
                HStack(alignment: .top, spacing: 10) {
                    // Top-left floating camera switcher + rotate + mirror capsule
                    HStack(spacing: 6) {
                        if !cameraEngine.devices.isEmpty {
                            Menu {
                                ForEach(cameraEngine.devices) { dev in
                                    Button {
                                        cameraEngine.selectDevice(id: dev.id, restartIfRunning: true)
                                    } label: {
                                        HStack {
                                            Text("\(dev.name)（\(dev.kindLabel)）")
                                            if cameraEngine.selectedDeviceId == dev.id {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "video.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text(currentCameraShortName)
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.white)
                            }
                            .menuStyle(.borderlessButton)
                            .environment(\.colorScheme, .dark)
                            .tint(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(Color.black.opacity(0.68), in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                            .fixedSize()
                        }

                        viewfinderIconPill(symbol: "rotate.right", help: "旋转 90°") {
                            cameraEngine.rotateClockwise()
                        }
                        viewfinderIconPill(
                            symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                            active: cameraEngine.calibration.isMirrored,
                            help: "镜像"
                        ) {
                            cameraEngine.toggleMirror()
                        }
                    }

                    Spacer()

                    // Top-right floating Phone Scan QR + full URL card (visible by default, collapsible)
                    if qrExpanded {
                        HStack(spacing: 11) {
                            if let qr = castSession.qrCodeImage {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 88, height: 88)
                                    .padding(5)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                                    .frame(width: 88, height: 88)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Label(
                                        castSession.isUsingRelay ? "手机扫码传图（后台中转）" : "手机扫码传图（局域网）",
                                        systemImage: "qrcode.viewfinder"
                                    )
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    Spacer(minLength: 6)
                                    Button {
                                        refreshCastSessionWithRelay()
                                    } label: {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.85))
                                            .frame(width: 24, height: 24)
                                            .background(Color.white.opacity(0.16), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                    .help("刷新扫码通道与二维码")
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.18)) { qrExpanded = false }
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(.white.opacity(0.85))
                                            .frame(width: 24, height: 24)
                                            .background(Color.white.opacity(0.16), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                }
                                if !castSession.lanURLString.isEmpty {
                                    Text(castSession.lanURLString)
                                        .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: 270, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                Text(castSession.isUSBDeskActive ? "USB 机位已连接" : castSession.statusText)
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(
                                        castSession.isRunning
                                            ? Color(red: 0.46, green: 0.90, blue: 0.70)
                                            : Color(red: 0.98, green: 0.74, blue: 0.36)
                                    )
                                    .lineLimit(1)
                            }
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.22), lineWidth: 1)
                        )
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) { qrExpanded = true }
                        } label: {
                            Label("手机扫码", systemImage: "qrcode")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.62), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
                .padding(14)

                Spacer()

                // BOTTOM FLOATING ACTION DOCK inside viewfinder: 摄像头拍照 | 选择本机照片 | 粘贴照片
                HStack(spacing: 8) {
                    if castSession.isUSBDeskActive {
                        Button {
                            _ = castSession.requestUSBDeskRemoteCapture()
                        } label: {
                            Label("遥控手机拍照", systemImage: "camera.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(XiaoyaAccentContrast(brandGreen).onFill)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(brandGreen, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    } else if castSession.livePreviewImage != nil {
                        Button {
                            if let data = castSession.captureLiveFrameData(),
                               let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                                handleIncomingImage(cg, source: "手机实时展台")
                            }
                        } label: {
                            Label("定格并打分", systemImage: "camera.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(XiaoyaAccentContrast(brandGreen).onFill)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(brandGreen, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    } else {
                        Button {
                            captureFromCamera()
                        } label: {
                            Label("摄像头拍照", systemImage: "camera.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(cameraEngine.previewImage == nil ? .white : XiaoyaAccentContrast(brandGreen).onFill)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(cameraEngine.previewImage != nil ? brandGreen : Color.white.opacity(0.18), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(cameraEngine.previewImage == nil)
                        .xiaoyaPointerHover()
                    }

                    Button {
                        pickLocalImageFile()
                    } label: {
                        Label("选择本机照片", systemImage: "photo.on.rectangle")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8.5)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()

                    Button {
                        pasteImageFromClipboard()
                    } label: {
                        Label("粘贴照片", systemImage: "doc.on.clipboard")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8.5)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("v", modifiers: .command)
                    .xiaoyaPointerHover()
                }
                .padding(6)
                .background(Color.black.opacity(0.66), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            handleDroppedProviders(providers)
        }
    }

    private func viewfinderIconPill(symbol: String, active: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? XiaoyaAccentContrast(brandGreen).onFill : .white)
                .frame(width: 28, height: 28)
                .background(active ? brandGreen.opacity(0.88) : Color.black.opacity(0.58), in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .xiaoyaPointerHover()
    }

    private var currentCameraShortName: String {
        guard let id = cameraEngine.selectedDeviceId,
              let dev = cameraEngine.devices.first(where: { $0.id == id }) else {
            return cameraEngine.devices.first?.name ?? "摄像头"
        }
        return dev.name.count > 16 ? String(dev.name.prefix(15)) + "…" : dev.name
    }

    private func stagedReviewPane(_ cgImage: CGImage) -> some View {
        let allowCrop = activeMode == .extractWords
        return ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

            GeometryReader { geo in
                let imgSize = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
                let fitRect = aspectFitRect(imageSize: imgSize, in: geo.size)
                ZStack(alignment: .topLeading) {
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

            VStack {
                if allowCrop {
                    Text("拖框圈选词语区域（不框选则识别整页）")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(.top, 14)
                }
                Spacer()
                HStack(spacing: 8) {
                    if allowCrop && roiNormRect != nil {
                        Button("清除框选") { roiNormRect = nil }
                            .buttonStyle(ChineseSoftPillButtonStyle(tint: .white))
                    }
                    Button("重选") {
                        stagedImage = nil
                        roiNormRect = nil
                        cameraEngine.startIfAuthorized()
                        startCastSessionWithRelay()
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: .white))
                    Button("开始识别") {
                        deliverStagedImage(cgImage)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
                .padding(6)
                .background(Color.black.opacity(0.66), in: Capsule())
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Right Pane: Spacious Generative UI Dashboard (Raw Reasoning Moved to Bottom)

    private var rightReportPane: some View {
        VStack(spacing: 0) {
            if let visual = controller.aiGradingVisual {
                if let err = visual.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.orange)
                        Text(err)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.red.opacity(0.85))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.red.opacity(0.07))
                }

                ChinesePhotoGradingRightCanvas(
                    state: visual,
                    brandGreen: brandGreen,
                    ink: ink,
                    muted: muted,
                    selectedDimKey: $selectedDimKey,
                    highlightedPinId: $highlightedPinId,
                    showRawReasoning: $showRawReasoning,
                    activeTomorrowGoal: controller.activeTomorrowGoal,
                    weeklyComparison: controller.handwritingWeeklyComparison,
                    onSelectTomorrowGoal: { option in
                        controller.selectTomorrowGoal(option)
                    }
                )
                .padding(14)
            } else {
                readyPlaceholderPane
            }
        }
        .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(ink.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.leading, 8)
    }

    private var readyPlaceholderPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label("等待作业照片", systemImage: "sparkles")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Text("在左侧手机扫码、摄像头拍照、选图或拖入照片，这里将实时生成可视化诊断报告")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(4.5)
            }

            if activeMode == .scoreHandwriting {
                paperTypeSelectorBar

                if let activeGoal = controller.activeTomorrowGoal, !activeGoal.title.isEmpty {
                    HStack(alignment: .top, spacing: 11) {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(brandGreen)
                            .frame(width: 28, height: 28)
                            .background(brandGreen.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("上次选定的重点目标")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundStyle(brandGreen)
                                if !activeGoal.dimensionName.isEmpty {
                                    Text(activeGoal.dimensionName)
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.75))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(ink.opacity(0.07), in: Capsule())
                                }
                            }
                            Text(XiaoyaTextSanitizer.clean(activeGoal.title))
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            if !activeGoal.targetRule.isEmpty {
                                Text(XiaoyaTextSanitizer.clean(activeGoal.targetRule))
                                    .font(.system(size: 15, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(13)
                    .background(brandGreen.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(brandGreen.opacity(0.24), lineWidth: 1))
                }
            }

            VStack(spacing: 12) {
                if activeMode == .scoreHandwriting {
                    featureHintRow(icon: "wand.and.stars", title: "自动剥离红笔与纸背透字", detail: "老师红笔批改绝不误扣涂改分，同时严格抓出正面铅笔涂改与出格")
                    featureHintRow(icon: "exclamationmark.square.fill", title: "纸面红框编号直标 + 量化计数", detail: "直接在原图用 ①–⑩ 标出扣分处，并统计整页字数与各维度问题数")
                    featureHintRow(icon: "square.grid.2x2", title: "矢量汉字结构解剖图", detail: "精准挑出 1 个最值得改的字，用真实笔画库画出偏旁分区与主笔高亮")
                    featureHintRow(icon: "flag.checkered", title: "今日好字榜 + 明天目标 2–3 选 1", detail: "挑选明天重点攻克目标，下次拍照自动验收并支持 7 天复盘对比")
                } else if activeMode == .gradeDictation {
                    featureHintRow(icon: "text.badge.checkmark", title: "逐词比对今日默写词单", detail: "自动识别错别字、同音字、漏写与笔画失误")
                    featureHintRow(icon: "mappin.and.ellipse", title: "左侧纸面按需高亮定位", detail: "点击错词在左侧原图定位，支持双击放大与拖拽平移核对")
                } else {
                    featureHintRow(icon: "text.magnifyingglass", title: "课本生字词一键识取", detail: "支持自由框选识别区域，自动过滤题号与页码")
                }
            }

            Spacer()

            Text("提示：可拖拽窗口四角放大或全屏，也可拖动中缝调节左右比例；支持直接拖入图片或 ⌘V 粘贴")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var paperTypeSelectorBar: some View {
        let options: [(value: String, title: String)] = [
            ("", "自动识别"),
            ("lined", "横线纸"),
            ("tianzige", "田字格"),
            ("square", "方格本"),
            ("blank", "空白纸"),
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Text("纸张类型（可选）")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(muted)
            HStack(spacing: 8) {
                ForEach(options, id: \.value) { item in
                    let isSelected = controller.selectedPaperType == item.value
                    Button {
                        controller.selectedPaperType = item.value
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? XiaoyaAccentContrast(brandGreen).onFill : ink.opacity(0.84))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(isSelected ? brandGreen : canvasBG.opacity(0.9), in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? brandGreen : ink.opacity(0.10), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
    }

    private func featureHintRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(brandGreen)
                .frame(width: 28, height: 28)
                .background(brandGreen.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3.5) {
                Text(title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(detail)
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineSpacing(3)
            }
            Spacer()
        }
        .padding(14)
        .background(canvasBG.opacity(0.75), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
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
                guard stagedImage == nil, !isShowingGrading else { return }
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
                let url: URL?
                if let directURL = item as? URL {
                    url = directURL
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }
                guard let resolvedURL = url,
                      let imgData = try? Data(contentsOf: resolvedURL),
                      let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: imgData) else { return }
                Task { @MainActor in
                    guard self.stagedImage == nil, !self.isShowingGrading else { return }
                    self.handleIncomingImage(cg, source: resolvedURL.lastPathComponent)
                }
            }
            return true
        }
        if first.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            first.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data,
                      let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else { return }
                Task { @MainActor in
                    guard self.stagedImage == nil, !self.isShowingGrading else { return }
                    self.handleIncomingImage(cg, source: "拖入图片")
                }
            }
            return true
        }
        return false
    }

    private func handleIncomingImage(_ cg: CGImage, source: String) {
        captureErrorHint = nil
        castSetupTask?.cancel()
        castSetupTask = nil
        cameraEngine.stop()
        castSession.stop()
        if activeMode == .extractWords {
            stagedImage = cg
            stagedSourceLabel = source
            roiNormRect = nil
        } else {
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
        showRawReasoning = false
        cameraEngine.startIfAuthorized()
        startCastSessionWithRelay()
    }

    private func startCastSessionWithRelay() {
        castSetupTask?.cancel()
        let title = modeTitle
        castSetupTask = Task { @MainActor in
            let relay = await controller.scanRelayConfiguration(title: title)
            guard !Task.isCancelled, !isShowingGrading else { return }
            castSession.configureRelay(relay)
            castSession.start()
        }
    }

    private func refreshCastSessionWithRelay() {
        castSetupTask?.cancel()
        let title = modeTitle
        castSetupTask = Task { @MainActor in
            let relay = await controller.scanRelayConfiguration(title: title)
            guard !Task.isCancelled, !isShowingGrading else { return }
            castSession.configureRelay(relay)
            castSession.refresh()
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
        case .extractWords: return "课本识词"
        case .gradeDictation: return "默写打分"
        case .scoreHandwriting: return "写字打分"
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
