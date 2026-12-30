import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

// MARK: - Embedded Photo Grading Workbench View (Hosted Inside XiaoyaWindowShell)

struct ChinesePhotoGradingWorkbenchView: View {
    @ObservedObject var controller: ChineseStudyController
    let initialMode: ChineseStudyCaptureMode
    let brandGreen: Color
    var customModeTitle: String? = nil
    var externalPageLimit: Int? = nil
    var initialPageData: [Data] = []
    var onExternalCancel: (() -> Void)? = nil
    var onExternalDictationPages: (([XiaoyaDeskCapturedPhoto]) -> Void)? = nil
    var onExternalExtractPhoto: ((XiaoyaDeskCapturedPhoto) -> Void)? = nil
    var externalRightReportContent: (() -> AnyView)? = nil
    var hideDefaultConfirmButton: Bool = false
    let onCloseWindow: () -> Void

    @StateObject private var cameraEngine = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()

    @State private var stagedImage: CGImage? = nil
    @State private var stagedSourceLabel: String = ""
    @State private var roiNormRect: CGRect? = nil
    @State private var captureErrorHint: String? = nil
    @State private var qrExpanded: Bool = true

    @State private var stageScale: CGFloat = 1.0
    @State private var livePinchScale: CGFloat = 1.0
    @State private var stagePanOffset: CGSize = .zero
    @State private var livePanDrag: CGSize = .zero
    @State private var livePanBaseOffset: CGSize? = nil
    @State private var showExposurePopover: Bool = false
    @State private var keyMonitor: Any? = nil

    @State private var selectedDimKey: String? = nil
    @State private var highlightedPinId: String? = nil
    @State private var showRawReasoning: Bool = false
    @State private var castSetupTask: Task<Void, Never>? = nil
    @State private var queuedDictationPages: [XiaoyaDeskCapturedPhoto] = []
    @State private var replacingPageIndex: Int? = nil
    @State private var restoredPages = false
    @State private var previewingQueuedPageIndex: Int? = nil

    private var maxDictationPages: Int {
        externalPageLimit ?? (activeMode == .gradeDictation ? 12 : 4)
    }

    private let canvasBG = Color(red: 0.957, green: 0.953, blue: 0.933)
    private let ink = Color(red: 0.08, green: 0.21, blue: 0.18)
    private let muted = Color(red: 0.36, green: 0.45, blue: 0.41)

    private var activeMode: ChineseStudyCaptureMode {
        controller.aiGradingVisual?.mode ?? controller.activeCaptureMode ?? initialMode
    }

    private var isMultiPageGradingMode: Bool {
        activeMode == .gradeDictation || activeMode == .gradeRecitation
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
            if !restoredPages, isMultiPageGradingMode, !initialPageData.isEmpty {
                restoredPages = true
                restoreQueue(initialPageData)
            }
            wireCastCallbacks()
            installViewfinderKeyMonitor()
            if !isShowingGrading {
                cameraEngine.startIfAuthorized()
                startCastSessionWithRelay()
            }
        }
        .onDisappear {
            removeViewfinderKeyMonitor()
            castSetupTask?.cancel()
            castSetupTask = nil
            cameraEngine.stop()
            castSession.stop()
            resetViewfinderViewport()
        }
        .onChange(of: isShowingGrading) { _, grading in
            resetViewfinderViewport()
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
        .onChange(of: cameraEngine.selectedDeviceId) { _, _ in
            resetViewfinderViewport()
        }
        .onChange(of: cameraEngine.isUsingUSBAndroidDesk) { _, usingUSB in
            if !usingUSB {
                castSession.resetUSBDeskRemoteControls()
            }
        }
        .onChange(of: activeMode) { _, _ in
            queuedDictationPages = []
            replacingPageIndex = nil
            previewingQueuedPageIndex = nil
            captureErrorHint = nil
        }
    }

    // MARK: - Minimal Left-Aligned 52pt Top Bar (Zero Redundant Controls)

    private var workbenchTopBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: activeMode == .scoreHandwriting ? "pencil.and.outline" : (isMultiPageGradingMode ? "text.badge.checkmark" : "text.magnifyingglass"))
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
                        cancelAnalysis()
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                } else {
                    if visual.mode == .scoreHandwriting && visual.anchorCountUsed > 0 {
                        XiaoyaStatusBadge(text: "已对齐 \(visual.anchorCountUsed) 条锚点", symbol: "slider.horizontal.3", tint: brandGreen)
                    }

                    if (visual.mode == .gradeDictation || visual.mode == .gradeRecitation) && max(queuedDictationPages.count, visual.pageImages.count) < maxDictationPages {
                        Button {
                            appendNextDictationPage()
                        } label: {
                            Label("补拍下一页", systemImage: "plus.viewfinder")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                        .xiaoyaPointerHover()
                    }

                    if hideDefaultConfirmButton {
                        Button("重拍 / 换图") {
                            restartCapture()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                        .xiaoyaPointerHover()
                    } else {
                        Button(visual.errorMessage != nil ? fallbackButtonTitle : confirmButtonTitle) {
                            controller.dismissAIGradingVisualAndContinue()
                            onCloseWindow()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                    }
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
            } else if isMultiPageGradingMode,
                      let pIdx = previewingQueuedPageIndex,
                      queuedDictationPages.indices.contains(pIdx) {
                queuedDictationPagePreviewPane(pageIndex: pIdx, photo: queuedDictationPages[pIdx])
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

    /// Unified single viewfinder: live camera / phone preview fills 100% of frame with 1x-4x zoom & pan;
    /// Top floating overlay holds compact Camera Picker / Mirror / Freeze badge (left) and collapsible Phone QR (right);
    /// Right-edge dual-capsule rail holds Freeze / Rotate / Refocus / Exposure-Light + 1x-4x Zoom;
    /// Bottom floating glass dock holds 摄像头拍照 | 选择本机照片 | 粘贴照片.
    private var unifiedViewfinderStage: some View {
        let activePreviewCG: CGImage? = cameraEngine.previewImage
        let activeCastNS: NSImage? = (activePreviewCG == nil) ? castSession.livePreviewImage : nil
        let hasLiveFeed = (activePreviewCG != nil || activeCastNS != nil)

        return ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

            // Primary zoomable & pannable visual feed (Desk camera + Android USB live frames unified in ExamDeskCameraEngine)
            if hasLiveFeed {
                GeometryReader { geo in
                    let imageSize: CGSize = {
                        if let cg = activePreviewCG {
                            return CGSize(width: cg.width, height: cg.height)
                        }
                        if let ns = activeCastNS {
                            return ns.size
                        }
                        return geo.size
                    }()
                    let baseFitted = ExamDeskCameraViewport.fittedRect(imageSize: imageSize, in: geo.size)
                    let activeScale = ExamDeskCameraViewport.clampedScale(stageScale * livePinchScale)
                    let baseOffset = livePanBaseOffset ?? ExamDeskCameraViewport.clampedOffset(
                        stagePanOffset,
                        scale: activeScale,
                        fitted: baseFitted,
                        containerSize: geo.size
                    )
                    let rawOffset = CGSize(
                        width: baseOffset.width + livePanDrag.width,
                        height: baseOffset.height + livePanDrag.height
                    )
                    let effectiveOffset = ExamDeskCameraViewport.clampedOffset(
                        rawOffset,
                        scale: activeScale,
                        fitted: baseFitted,
                        containerSize: geo.size
                    )
                    let displayRect = ExamDeskCameraViewport.transformedRect(
                        fitted: baseFitted,
                        scale: activeScale,
                        offset: effectiveOffset
                    )
                    let canPanNow = activeScale > 1.001

                    ZStack {
                        Group {
                            if let cg = activePreviewCG {
                                Image(decorative: cg, scale: 1.0)
                                    .resizable()
                                    .interpolation(.medium)
                            } else if let ns = activeCastNS {
                                Image(nsImage: ns)
                                    .resizable()
                            }
                        }
                        .frame(width: displayRect.width, height: displayRect.height)
                        .clipShape(RoundedRectangle(cornerRadius: activeScale > 1.01 ? 0 : 18, style: .continuous))
                        .position(x: displayRect.midX, y: displayRect.midY)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside && canPanNow {
                                NSCursor.openHand.set()
                            } else {
                                NSCursor.arrow.set()
                            }
                        }
                        .onChange(of: canPanNow) { _, allowed in
                            if !allowed {
                                NSCursor.arrow.set()
                            }
                        }
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                toggleViewfinderQuickZoom()
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 3)
                                .onChanged { value in
                                    guard canPanNow else { return }
                                    if livePanBaseOffset == nil {
                                        livePanBaseOffset = ExamDeskCameraViewport.clampedOffset(
                                            stagePanOffset,
                                            scale: stageScale,
                                            fitted: baseFitted,
                                            containerSize: geo.size
                                        )
                                    }
                                    livePanDrag = value.translation
                                }
                                .onEnded { value in
                                    guard canPanNow else { return }
                                    let startOffset = livePanBaseOffset ?? ExamDeskCameraViewport.clampedOffset(
                                        stagePanOffset,
                                        scale: stageScale,
                                        fitted: baseFitted,
                                        containerSize: geo.size
                                    )
                                    let combined = CGSize(
                                        width: startOffset.width + value.translation.width,
                                        height: startOffset.height + value.translation.height
                                    )
                                    stagePanOffset = ExamDeskCameraViewport.clampedOffset(
                                        combined,
                                        scale: stageScale,
                                        fitted: baseFitted,
                                        containerSize: geo.size
                                    )
                                    livePanBaseOffset = nil
                                    livePanDrag = .zero
                                }
                        )

                        if cameraEngine.isRefocusing {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(brandGreen, lineWidth: 2.2)
                                .frame(width: 78, height: 78)
                                .overlay(
                                    Image(systemName: "scope")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(brandGreen)
                                )
                                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                                .allowsHitTesting(false)
                                .transition(.scale(scale: 1.18).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                livePinchScale = value
                            }
                            .onEnded { value in
                                let nextScale = ExamDeskCameraViewport.clampedScale(stageScale * value)
                                livePinchScale = 1.0
                                setViewfinderScale(nextScale)
                                stagePanOffset = ExamDeskCameraViewport.clampedOffset(
                                    stagePanOffset,
                                    scale: stageScale,
                                    fitted: baseFitted,
                                    containerSize: geo.size
                                )
                            }
                    )
                    .animation(.easeOut(duration: 0.16), value: cameraEngine.isRefocusing)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 42, weight: .light))
                        .foregroundStyle(.white.opacity(0.45))
                    Text(cameraEngine.errorMessage ?? "请放置作业本于镜头下，或用右上角手机扫码 / 下方选图")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
            }

            // Right-edge floating quick controls & 1x-4x zoom rail (spaced cleanly between QR card and bottom dock)
            if hasLiveFeed {
                HStack {
                    Spacer()
                    VStack {
                        Spacer(minLength: qrExpanded ? 124 : 56)
                        viewfinderRightControlRail(hasCameraEngineFeed: activePreviewCG != nil)
                        Spacer(minLength: 74)
                    }
                    .padding(.trailing, 14)
                }
            }

            // Floating HUD overlay inside the viewfinder (keeps center writing area completely open!)
            VStack(spacing: 0) {
                // TOP ROW inside viewfinder: Camera controls (left) + Phone QR & URL card (right)
                HStack(alignment: .top, spacing: 10) {
                    // Top-left floating camera switcher + mirror + frozen indicator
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
                            .xiaoyaPointerHover()
                        }

                        viewfinderIconPill(
                            symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                            active: cameraEngine.calibration.isMirrored,
                            help: "水平镜像"
                        ) {
                            cameraEngine.toggleMirror()
                        }

                        if cameraEngine.isFrozen {
                            Button {
                                cameraEngine.setFrozen(false)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "snowflake")
                                        .font(.system(size: 13, weight: .bold))
                                    Text("画面已定格 · 点击恢复")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                }
                                .foregroundStyle(Color(red: 1.0, green: 0.90, blue: 0.65))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(Color.orange.opacity(0.36), in: Capsule())
                                .overlay(Capsule().stroke(Color.orange.opacity(0.55), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("恢复实时画面 (F)")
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
                    if cameraEngine.isFrozen && cameraEngine.previewImage != nil {
                        Button {
                            captureFromCamera()
                        } label: {
                            Label("拍定格画面", systemImage: "camera.fill")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(brandGreen, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    } else if cameraEngine.isUsingUSBAndroidDesk {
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
                    } else if castSession.livePreviewImage != nil && cameraEngine.previewImage == nil {
                        Button {
                            if let data = castSession.captureLiveFrameData(),
                               let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                                handleIncomingImage(cg, source: "手机实时展台")
                            }
                        } label: {
                            Label(
                                isMultiPageGradingMode
                                    ? capturePageLabel
                                    : "定格并打分",
                                systemImage: "camera.fill"
                            )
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
                            Label(
                                isMultiPageGradingMode
                                    ? capturePageLabel
                                    : "摄像头拍照",
                                systemImage: "camera.fill"
                            )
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

    private func viewfinderRightControlRail(hasCameraEngineFeed: Bool) -> some View {
        let effectiveScale = ExamDeskCameraViewport.clampedScale(stageScale * livePinchScale)
        let amber = Color(red: 0.90, green: 0.56, blue: 0.14)
        return VStack(spacing: 10) {
            if hasCameraEngineFeed {
                VStack(spacing: 4) {
                    viewfinderRailButton(
                        symbol: cameraEngine.isFrozen ? "play.fill" : "snowflake",
                        isActive: cameraEngine.isFrozen,
                        accent: amber,
                        help: cameraEngine.isFrozen ? "恢复实时画面 (F)" : "定格画面，方便放大核对细节 (F)"
                    ) {
                        cameraEngine.toggleFreeze()
                    }

                    viewfinderRailButton(
                        symbol: "rotate.right",
                        isActive: cameraEngine.calibration.rotationDegrees != 0,
                        accent: brandGreen,
                        help: "顺时针旋转 90°（当前 \(cameraEngine.calibration.rotationDegrees)°）"
                    ) {
                        cameraEngine.rotateClockwise()
                    }

                    viewfinderRailButton(
                        symbol: "scope",
                        isActive: cameraEngine.isRefocusing,
                        accent: brandGreen,
                        help: cameraEngine.isUsingUSBAndroidDesk ? "触发手机与机位重新对焦" : "一键重新对焦与测光"
                    ) {
                        cameraEngine.triggerRefocus()
                        if cameraEngine.isUsingUSBAndroidDesk {
                            castSession.requestUSBDeskRefocus()
                        }
                    }

                    viewfinderRailButton(
                        symbol: (cameraEngine.isUsingUSBAndroidDesk && castSession.usbDeskTorchOn) ? "flashlight.on.fill" : "sun.max.fill",
                        isActive: cameraEngine.calibration.hasCustomExposure
                            || (cameraEngine.isUsingUSBAndroidDesk && (castSession.usbDeskTorchOn || castSession.usbDeskZoomFactor > 1.01)),
                        accent: amber,
                        help: cameraEngine.isUsingUSBAndroidDesk ? "曝光调节、手机补光灯与镜头变焦" : "画面曝光与亮度微调"
                    ) {
                        showExposurePopover.toggle()
                    }
                    .popover(isPresented: $showExposurePopover, arrowEdge: .leading) {
                        viewfinderExposureAndLightPopover
                    }
                }
                .padding(5)
                .background(Color.black.opacity(0.68), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
            }

            // 1x - 4x Viewport Zoom Capsule
            VStack(spacing: 4) {
                viewfinderRailButton(
                    symbol: "plus",
                    isActive: false,
                    accent: brandGreen,
                    disabled: effectiveScale >= ExamDeskCameraViewport.maxScale - 0.01,
                    help: "放大取景画面 (⌘+)"
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        setViewfinderScale(ExamDeskCameraViewport.stepZoomIn(from: stageScale))
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        toggleViewfinderQuickZoom()
                    }
                } label: {
                    Text(ExamDeskCameraViewport.zoomPercentageText(for: effectiveScale))
                        .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(effectiveScale > 1.01 ? Color(red: 0.68, green: 0.98, blue: 0.80) : .white.opacity(0.92))
                        .frame(width: 44, height: 28)
                        .background(
                            effectiveScale > 1.01 ? brandGreen.opacity(0.36) : Color.white.opacity(0.10),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help(effectiveScale > 1.01 ? "点击恢复 100% 原始视野 (⌘0)" : "点击快速放大到 200%")

                viewfinderRailButton(
                    symbol: "minus",
                    isActive: false,
                    accent: brandGreen,
                    disabled: effectiveScale <= ExamDeskCameraViewport.minScale + 0.01,
                    help: "缩小取景画面 (⌘-)"
                ) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        setViewfinderScale(ExamDeskCameraViewport.stepZoomOut(from: stageScale))
                    }
                }
            }
            .padding(5)
            .background(Color.black.opacity(0.68), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        }
    }

    private func viewfinderRailButton(
        symbol: String,
        isActive: Bool,
        accent: Color,
        disabled: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(disabled ? .white.opacity(0.32) : (isActive ? .white : .white.opacity(0.92)))
                .frame(width: 36, height: 36)
                .background(isActive ? accent.opacity(0.88) : Color.white.opacity(0.10), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .xiaoyaPointerHover()
    }

    private var viewfinderExposureAndLightPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("曝光与灯光调节", systemImage: "sun.max.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if cameraEngine.calibration.hasCustomExposure {
                    Button("恢复默认") {
                        cameraEngine.resetExposureEV()
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen))
                    .xiaoyaPointerHover()
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("画面亮度补偿")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                    Text(String(format: "%+.1f EV", cameraEngine.calibration.exposureEV))
                        .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(cameraEngine.calibration.hasCustomExposure ? brandGreen : muted)
                }

                Slider(
                    value: Binding(
                        get: { cameraEngine.calibration.exposureEV },
                        set: { cameraEngine.updateExposureEV($0) }
                    ),
                    in: ExamDeskCameraCalibration.minExposureEV...ExamDeskCameraCalibration.maxExposureEV,
                    step: 0.1
                )
                .tint(brandGreen)

                HStack(spacing: 6) {
                    viewfinderExposureChip("压暗 -0.5", ev: -0.5)
                    viewfinderExposureChip("标准 0", ev: 0.0)
                    viewfinderExposureChip("提亮 +0.5", ev: 0.5)
                    viewfinderExposureChip("更亮 +0.9", ev: 0.9)
                }

                Text("按当前机位自动记忆；纸面反光时调暗，台灯偏暗时提亮。")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(muted)
            }

            if cameraEngine.isUsingUSBAndroidDesk {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("Android USB 手机镜头遥控")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)

                    HStack(spacing: 8) {
                        Button {
                            castSession.toggleUSBDeskTorch()
                        } label: {
                            Label(
                                castSession.usbDeskTorchOn ? "补光灯已开" : "开启补光灯",
                                systemImage: castSession.usbDeskTorchOn ? "flashlight.on.fill" : "flashlight.off.fill"
                            )
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(castSession.usbDeskTorchOn ? .white : ink)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(castSession.usbDeskTorchOn ? brandGreen : canvasBG, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        Button {
                            cameraEngine.triggerRefocus()
                            castSession.requestUSBDeskRefocus()
                        } label: {
                            Label("远程对焦", systemImage: "scope")
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(ink)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(canvasBG, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("手机镜头变焦")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)

                        HStack(spacing: 6) {
                            ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { factor in
                                let isSelected = abs(castSession.usbDeskZoomFactor - factor) < 0.08
                                Button {
                                    castSession.setUSBDeskZoom(factor)
                                } label: {
                                    Text(factor == floor(factor) ? "\(Int(factor))×" : String(format: "%.1f×", factor))
                                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(isSelected ? .white : ink)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5)
                                        .background(isSelected ? brandGreen : canvasBG, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func viewfinderExposureChip(_ title: String, ev: Double) -> some View {
        let isSelected = abs(cameraEngine.calibration.exposureEV - ev) < 0.06
        return Button {
            cameraEngine.updateExposureEV(ev)
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(isSelected ? .white : ink)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(isSelected ? brandGreen : canvasBG, in: Capsule())
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func setViewfinderScale(_ next: CGFloat) {
        let clamped = ExamDeskCameraViewport.clampedScale(next)
        stageScale = clamped
        if clamped <= 1.001 {
            stagePanOffset = .zero
            livePanDrag = .zero
            livePanBaseOffset = nil
        }
    }

    private func toggleViewfinderQuickZoom() {
        if stageScale > 1.001 {
            resetViewfinderViewport()
        } else {
            setViewfinderScale(2.0)
        }
    }

    private func resetViewfinderViewport() {
        stageScale = 1.0
        livePinchScale = 1.0
        stagePanOffset = .zero
        livePanDrag = .zero
        livePanBaseOffset = nil
    }

    private func installViewfinderKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let keyCode = event.keyCode
            let eventWindowNumber = event.windowNumber
            let consumed: Bool = MainActor.assumeIsolated {
                guard NSApp.isActive,
                      NSApp.modalWindow == nil,
                      let keyWindow = NSApp.keyWindow,
                      !(keyWindow is NSPanel),
                      keyWindow.attachedSheet == nil,
                      eventWindowNumber == 0 || eventWindowNumber == keyWindow.windowNumber else {
                    return false
                }
                if keyWindow.firstResponder is NSTextView {
                    return false
                }
                guard !isShowingGrading, stagedImage == nil else {
                    return false
                }
                if mods.isEmpty, (keyCode == 36 || keyCode == 76),
                   isMultiPageGradingMode, !queuedDictationPages.isEmpty {
                    startQueuedDictationGrading()
                    return true
                }
                let hasFeed = (cameraEngine.previewImage != nil || castSession.livePreviewImage != nil)
                guard hasFeed else { return false }

                if mods == .command {
                    if chars == "=" || chars == "+" || keyCode == 69 {
                        setViewfinderScale(ExamDeskCameraViewport.stepZoomIn(from: stageScale))
                        return true
                    }
                    if chars == "-" || keyCode == 78 {
                        setViewfinderScale(ExamDeskCameraViewport.stepZoomOut(from: stageScale))
                        return true
                    }
                    if chars == "0" || keyCode == 82 {
                        resetViewfinderViewport()
                        return true
                    }
                    return false
                }

                guard mods.isEmpty else { return false }

                if (keyCode == 3 || chars == "f"), cameraEngine.previewImage != nil {
                    cameraEngine.toggleFreeze()
                    return true
                }

                if keyCode == 53, stageScale > 1.001 {
                    resetViewfinderViewport()
                    return true
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    private func removeViewfinderKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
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
            if let externalRightReportContent, isShowingGrading {
                externalRightReportContent()
            } else if let visual = controller.aiGradingVisual {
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
        Group {
            if isMultiPageGradingMode {
                dictationMultiPageQueuePane
            } else {
                standardReadyPlaceholderPane
            }
        }
    }

    private func queueInstructions(count: Int) -> some View {
        Text(count == 0
                 ? "在左侧拍照、手机扫码传图或选图，拍完第 1 页后可继续拍第 2 页，传齐后点下方确认批改"
                 : (count < maxDictationPages
                    ? "已就绪 \(count) 页；如果还写到了下一页，直接翻页在左侧继续拍或用手机传，传齐后点下方开始批改"
                    : "已达到单次最多 \(maxDictationPages) 页，核对顺序无误后点击下方开始批改"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .lineSpacing(4)
    }

    private var capturePageLabel: String {
        if let index = replacingPageIndex { return "替换第 \(index + 1) 页" }
        if queuedDictationPages.count >= maxDictationPages { return "已达 \(maxDictationPages) 页" }
        return queuedDictationPages.isEmpty ? "拍下第 1 页" : "加拍第 \(queuedDictationPages.count + 1) 页"
    }

    private var dictationMultiPageQueuePane: some View {
        let count = queuedDictationPages.count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 8) {
                Label("多页默写拍照队列", systemImage: "doc.on.doc")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Spacer()
                Text("已拍 \(count) / \(maxDictationPages) 页")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(count > 0 ? brandGreen : muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background((count > 0 ? brandGreen : muted).opacity(0.11), in: Capsule())
            }

            if let index = replacingPageIndex {
                HStack {
                    Text("下一张照片将替换第 \(index + 1) 页，其余页面保持原顺序。")
                    Button("取消替换") { replacingPageIndex = nil }
                }
                .foregroundStyle(ink)
            } else {
                queueInstructions(count: count)
            }

            if queuedDictationPages.isEmpty {
                VStack(spacing: 12) {
                    featureHintRow(icon: "doc.on.doc.fill", title: "支持连续多页逐张批改（最多 \(maxDictationPages) 页）", detail: "拍完第 1 页可继续拍下一页；提交后逐张送审，改完一张马上出来一张")
                    if activeMode == .gradeRecitation {
                        featureHintRow(icon: "text.badge.checkmark", title: "标题、作者、正文与注释全量严格核对", detail: "正文逐字查错别字和漏字，注释须意思准确且无错别字；点击错项自动跳到对应页面定位")
                    } else if onExternalDictationPages != nil {
                        featureHintRow(icon: "text.badge.checkmark", title: "按题号核对手写英文", detail: "请保留每题编号，拍清单词和页边。无法识别的项目需要人工核对。")
                    } else {
                        featureHintRow(icon: "text.badge.checkmark", title: "跨页逐题核对，不漏判后页答案", detail: "AI 会综合全部页面核对词语、注音和多音字，点击错题自动跳到对应页面定位")
                    }
                }
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 10) {
                        ForEach(Array(queuedDictationPages.enumerated()), id: \.offset) { idx, photo in
                            let isPreviewing = previewingQueuedPageIndex == idx
                            HStack(spacing: 12) {
                                Button {
                                    previewingQueuedPageIndex = isPreviewing ? nil : idx
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(decorative: photo.image, scale: 1.0)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 72, height: 54)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .stroke(isPreviewing ? brandGreen : ink.opacity(0.12), lineWidth: isPreviewing ? 2 : 1)
                                            )

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text("第 \(idx + 1) 页")
                                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                                    .foregroundStyle(ink)
                                                if isPreviewing {
                                                    Text("预览中")
                                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                                        .foregroundStyle(brandGreen)
                                                }
                                            }
                                            Text(photo.sourceLabel)
                                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .help("点击在左侧查看大图")

                                if queuedDictationPages.count > 1 {
                                    HStack(spacing: 4) {
                                        Button {
                                            moveQueuedDictationPage(from: idx, by: -1)
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                                        .disabled(idx == 0)
                                        .help("上移一页")

                                        Button {
                                            moveQueuedDictationPage(from: idx, by: 1)
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                                        .disabled(idx == queuedDictationPages.count - 1)
                                        .help("下移一页")
                                    }
                                }

                                Button {
                                    replacingPageIndex = replacingPageIndex == idx ? nil : idx
                                    previewingQueuedPageIndex = nil
                                    captureErrorHint = nil
                                } label: {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                                .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: brandGreen, circular: false))
                                .help("替换第 \(idx + 1) 页")

                                Button {
                                    removeQueuedDictationPage(at: idx)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13.5, weight: .semibold))
                                }
                                .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: Color.red.opacity(0.8), circular: false))
                                .help("删除这一页")
                            }
                            .padding(10)
                            .background(isPreviewing ? brandGreen.opacity(0.08) : canvasBG.opacity(0.75), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(isPreviewing ? brandGreen.opacity(0.38) : ink.opacity(0.08), lineWidth: 1)
                            )
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button("清空重拍") {
                        queuedDictationPages = []
                        replacingPageIndex = nil
                        previewingQueuedPageIndex = nil
                        captureErrorHint = nil
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen))
                    .xiaoyaPointerHover()

                    Button {
                        startQueuedDictationGrading()
                    } label: {
                        Label("开始 AI 批改（\(count) 页）", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                    .disabled(replacingPageIndex != nil)
                    .xiaoyaPointerHover()
                }
            }

            Text("提示：支持手机扫码连拍、本机多选图片、直接拖入多张或 ⌘V 粘贴，按回车可立即开始批改")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func queuedDictationPagePreviewPane(pageIndex: Int, photo: XiaoyaDeskCapturedPhoto) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

            Image(decorative: photo.image, scale: 1.0)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(14)

            VStack {
                HStack {
                    Text("第 \(pageIndex + 1) 页预览 · \(photo.sourceLabel)")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.64), in: Capsule())
                    Spacer()
                }
                .padding(14)

                Spacer()

                HStack(spacing: 10) {
                    Button {
                        previewingQueuedPageIndex = nil
                    } label: {
                        Label("返回镜头继续拍", systemImage: "camera.viewfinder")
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: .white))
                    .xiaoyaPointerHover()

                    Button {
                        removeQueuedDictationPage(at: pageIndex)
                    } label: {
                        Label("删除这一页", systemImage: "trash")
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: Color.red.opacity(0.92)))
                    .xiaoyaPointerHover()
                }
                .padding(6)
                .background(Color.black.opacity(0.66), in: Capsule())
                .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var standardReadyPlaceholderPane: some View {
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
                    featureHintRow(icon: "text.badge.checkmark", title: "逐题批改听写、注音和多音字", detail: "请拍清整页。未找到的答案按漏写计，可手动改判")
                    featureHintRow(icon: "mappin.and.ellipse", title: "左侧纸面按需高亮定位", detail: "点击错题在左侧原图定位，支持双击放大与拖拽平移核对")
                } else if activeMode == .gradeRecitation {
                    featureHintRow(icon: "text.badge.checkmark", title: "标题、作者、正文与注释全量核对", detail: "正文逐字查错别字和漏字，注释严格检查释义准确性与错别字")
                    featureHintRow(icon: "mappin.and.ellipse", title: "支持多页拍摄与原图红框定位", detail: "写满两页也能补拍下一页，点击错项在左侧原图高亮核对")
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
        castSession.onUSBDeskLiveFrame = { cgImage, deviceName, resolution in
            Task { @MainActor in
                cameraEngine.receiveUSBAndroidLiveFrame(cgImage, deviceName: deviceName, resolution: resolution)
            }
        }
        castSession.onUSBDeskDisconnected = {
            Task { @MainActor in
                cameraEngine.disconnectUSBAndroidDesk()
            }
        }
        castSession.onUSBDeskHighResCaptured = { data, name in
            Task { @MainActor in
                guard stagedImage == nil, !isShowingGrading else { return }
                switch cameraEngine.processUSBAndroidHighResCapture(jpegData: data, deviceName: name, force: true) {
                case .captured(let snap):
                    handleIncomingImage(snap.image, source: "USB 机位(\(name))")
                case .duplicateWarning(let msg), .unavailable(let msg):
                    captureErrorHint = msg
                }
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
        panel.allowsMultipleSelection = isMultiPageGradingMode
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let urls = isMultiPageGradingMode ? panel.urls : (panel.url.map { [$0] } ?? [])
        guard !urls.isEmpty, canImport(count: urls.count) else { return }
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else {
                captureErrorHint = "无法读取所选图片文件：\(url.lastPathComponent)"
                continue
            }
            handleIncomingImage(cg, source: url.lastPathComponent)
        }
    }

    private func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let data = pb.data(forType: .png) ?? pb.data(forType: .tiff),
           let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
            handleIncomingImage(cg, source: "剪贴板图片")
        } else if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            let targets = isMultiPageGradingMode ? urls : Array(urls.prefix(1))
            guard canImport(count: targets.count) else { return }
            var added = false
            for url in targets {
                if let data = try? Data(contentsOf: url),
                   let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                    handleIncomingImage(cg, source: url.lastPathComponent)
                    added = true
                }
            }
            if !added {
                captureErrorHint = "剪贴板里没有可用的图片。"
            }
        } else {
            captureErrorHint = "剪贴板里没有可用的图片。"
        }
    }

    private func canImport(count: Int) -> Bool {
        guard isMultiPageGradingMode else { return true }
        if replacingPageIndex != nil && count != 1 {
            captureErrorHint = "替换单页时，请只选一张图片。"
            return false
        }
        if replacingPageIndex == nil && count + queuedDictationPages.count > maxDictationPages {
            captureErrorHint = "最多 \(maxDictationPages) 页，本次未添加，请减少所选图片。"
            return false
        }
        return true
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        let targets = isMultiPageGradingMode ? providers : Array(providers.prefix(1))
        let usable = targets.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard !usable.isEmpty, canImport(count: usable.count) else { return false }

        final class OrderedDropCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var remaining: Int
            private var slots: [Int: (image: CGImage, source: String)] = [:]
            private let onAllDone: @MainActor ([Int: (image: CGImage, source: String)]) -> Void

            init(count: Int, onAllDone: @escaping @MainActor ([Int: (image: CGImage, source: String)]) -> Void) {
                self.remaining = count
                self.onAllDone = onAllDone
            }

            func finish(index: Int, item: (image: CGImage, source: String)?) {
                var finishedSlots: [Int: (image: CGImage, source: String)]?
                lock.lock()
                if let item {
                    slots[index] = item
                }
                remaining -= 1
                if remaining == 0 {
                    finishedSlots = slots
                }
                lock.unlock()
                if let finishedSlots {
                    let deliver = onAllDone
                    Task { @MainActor in
                        deliver(finishedSlots)
                    }
                }
            }
        }

        let collector = OrderedDropCollector(count: usable.count) { slots in
            guard self.stagedImage == nil, !self.isShowingGrading else { return }
            for idx in 0..<usable.count {
                if let entry = slots[idx] {
                    self.handleIncomingImage(entry.image, source: entry.source)
                }
            }
        }

        for (idx, provider) in usable.enumerated() {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let directURL = item as? URL {
                        url = directURL
                    } else if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else {
                        url = nil
                    }
                    if let resolvedURL = url,
                       let imgData = try? Data(contentsOf: resolvedURL),
                       let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: imgData) {
                        collector.finish(index: idx, item: (cg, resolvedURL.lastPathComponent))
                    } else {
                        collector.finish(index: idx, item: nil)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    if let data,
                       let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                        collector.finish(index: idx, item: (cg, "拖入图片"))
                    } else {
                        collector.finish(index: idx, item: nil)
                    }
                }
            } else {
                collector.finish(index: idx, item: nil)
            }
        }
        return true
    }

    private func handleIncomingImage(_ cg: CGImage, source: String) {
        guard !isShowingGrading else { return }
        captureErrorHint = nil
        if isMultiPageGradingMode {
            guard replacingPageIndex != nil || queuedDictationPages.count < maxDictationPages else {
                captureErrorHint = "单次默写批改最多支持 \(maxDictationPages) 页，请先删除不需要的页面或直接开始批改。"
                return
            }
            // Dictation & recitation OCR need crisp strokes, radicals (e.g. 氵), tone marks, and
            // pencil corrections—especially on 9:16 portrait notebook pages where 1536px long edge
            // shrinks width to 864px (~38px per character cell). Keep 2048px / 0.88 aligned with
            // deliverStagedImage so fine character details stay sharp without noticeable latency.
            let prepared = downscaleIfNeeded(cg, maxLongEdge: 2048)
            guard let jpegData = encodeJPEG(prepared, quality: 0.88) else {
                captureErrorHint = "照片编码失败，请重试。"
                return
            }
            let photo = XiaoyaDeskCapturedPhoto(
                image: prepared,
                jpegData: jpegData,
                mimeType: "image/jpeg",
                sourceLabel: source.isEmpty ? "书桌照片" : source
            )
            if let index = replacingPageIndex, queuedDictationPages.indices.contains(index) {
                queuedDictationPages[index] = photo
                replacingPageIndex = nil
            } else {
                queuedDictationPages.append(photo)
            }
            previewingQueuedPageIndex = nil
            if cameraEngine.isFrozen {
                cameraEngine.setFrozen(false)
            }
            return
        }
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

    private func moveQueuedDictationPage(from index: Int, by delta: Int) {
        let target = index + delta
        guard queuedDictationPages.indices.contains(index),
              queuedDictationPages.indices.contains(target) else { return }
        replacingPageIndex = nil
        queuedDictationPages.swapAt(index, target)
        if previewingQueuedPageIndex == index {
            previewingQueuedPageIndex = target
        } else if previewingQueuedPageIndex == target {
            previewingQueuedPageIndex = index
        }
    }

    private func removeQueuedDictationPage(at index: Int) {
        guard queuedDictationPages.indices.contains(index) else { return }
        replacingPageIndex = nil
        queuedDictationPages.remove(at: index)
        captureErrorHint = nil
        if let pIdx = previewingQueuedPageIndex {
            if pIdx == index {
                previewingQueuedPageIndex = nil
            } else if pIdx > index {
                previewingQueuedPageIndex = pIdx - 1
            }
        }
    }

    private func startQueuedDictationGrading() {
        guard !queuedDictationPages.isEmpty, replacingPageIndex == nil, !isShowingGrading else { return }
        captureErrorHint = nil
        previewingQueuedPageIndex = nil
        castSetupTask?.cancel()
        castSetupTask = nil
        cameraEngine.stop()
        castSession.stop()
        if let onExternalDictationPages {
            onExternalDictationPages(queuedDictationPages)
            return
        }
        if activeMode == .gradeRecitation {
            controller.handleCapturedRecitationPages(queuedDictationPages)
        } else {
            controller.handleCapturedDictationPages(queuedDictationPages)
        }
    }

    private func cancelAnalysis() {
        onExternalCancel?()
        controller.cancelActiveAITask()
    }

    @discardableResult
    private func restoreQueue(_ pages: [Data]) -> Bool {
        var restored: [XiaoyaDeskCapturedPhoto] = []
        for (idx, data) in pages.enumerated() {
            guard pages.count <= maxDictationPages,
                  let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) else {
                captureErrorHint = "无法恢复全部页面，请返回核对，或重新拍摄所有页面。"
                return false
            }
            restored.append(XiaoyaDeskCapturedPhoto(
                image: cg, jpegData: data, mimeType: "image/jpeg", sourceLabel: "已拍第 \(idx + 1) 页"
            ))
        }
        queuedDictationPages = restored
        return true
    }

    private func appendNextDictationPage() {
        let targetMode: ChineseStudyCaptureMode = (activeMode == .gradeRecitation) ? .gradeRecitation : .gradeDictation
        if queuedDictationPages.isEmpty, let existingPages = controller.aiGradingVisual?.pageImages {
            guard restoreQueue(existingPages) else { return }
        }
        cancelAnalysis()
        controller.activeCaptureMode = targetMode
        previewingQueuedPageIndex = nil
        captureErrorHint = nil
        highlightedPinId = nil
        showRawReasoning = false
        cameraEngine.startIfAuthorized()
        startCastSessionWithRelay()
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
        if activeMode == .extractWords, let onExternalExtractPhoto {
            onExternalExtractPhoto(photo)
            return
        }
        controller.handleCapturedPhoto(photo, mode: activeMode)
    }

    private func restartCapture() {
        let currentMode = activeMode
        cancelAnalysis()
        controller.activeCaptureMode = currentMode
        stagedImage = nil
        queuedDictationPages = []
        replacingPageIndex = nil
        previewingQueuedPageIndex = nil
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
        if let customModeTitle, !customModeTitle.isEmpty {
            return customModeTitle
        }
        switch activeMode {
        case .extractWords: return "课本识词"
        case .gradeDictation: return "默写打分"
        case .gradeRecitation: return "诗词默写批改"
        case .scoreHandwriting: return "写字打分"
        }
    }

    private var confirmButtonTitle: String {
        switch activeMode {
        case .extractWords: return "确认并加入词库"
        case .gradeDictation: return "去核对批改结果"
        case .gradeRecitation: return "去核对诗词答案"
        case .scoreHandwriting: return "确认分数去自检"
        }
    }

    private var fallbackButtonTitle: String {
        switch activeMode {
        case .extractWords: return "手动输入词语"
        case .gradeDictation: return "切换手动批改"
        case .gradeRecitation: return "切换手动对答案"
        case .scoreHandwriting: return "切换手动自评"
        }
    }
}
