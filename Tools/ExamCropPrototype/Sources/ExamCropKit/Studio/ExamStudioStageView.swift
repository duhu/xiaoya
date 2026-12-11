import AppKit
import AVFoundation
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// Immersive Xiaoya Desk Stage:
/// - `20pt` rounded forest-charcoal mat canvas (zero grey toolbar chrome!)
/// - Top-left floating Liquid Glass camera & calibration pill (device picker, rotation, mirror, ROI crop, phone scan / Android USB tucked cleanly inside popover)
/// - Bottom-center morphing Liquid Glass dock:
///   * `伴读答疑`: `[ 矩形框选 | 自由圈画 ]` + floating red-box actions; bottom filmstrip auto-collapses for 100% vertical viewing!
///   * `作业批改`: `[ 📁 ] [ ● 拍这一页 Space ] [ 📋 ]` + sleek rounded filmstrip below!
public struct ExamStudioStageView: View {
    @ObservedObject var camera: ExamDeskCameraEngine
    @ObservedObject var castSession: ExamCastSession
    @ObservedObject var coordinator: ExamStudioCoordinator

    let isCompanionMode: Bool
    let companionAnchorRect: CGRect?
    let onCompanionRegionSelected: ((CGRect, CGImage, String) -> Void)?
    let onCompanionAskNow: (() -> Void)?
    let onCompanionCopyAnnotated: (() -> Void)?
    let onCompanionClearSelection: (() -> Void)?

    let onOpenFilePicker: () -> Void
    let onPasteFromClipboard: () -> Void
    let onTriggerCapture: (Bool) -> Void

    @State private var showCalibrationPopover = false
    @State private var isEditingROI = false
    @State private var dragStartROI: CGRect?
    @State private var useFreehandLasso = false
    @State private var liveDragStartNorm: CGPoint?
    @State private var liveDragCurrentRect: CGRect?
    @State private var liveLassoPoints: [CGPoint] = []
    @State private var showBoxesOverlay = true
    @State private var showFiguresOverlay = true
    @State private var showMarksOverlay = true
    @State private var isDropTargeted = false

    public init(
        camera: ExamDeskCameraEngine,
        castSession: ExamCastSession,
        coordinator: ExamStudioCoordinator,
        isCompanionMode: Bool = false,
        companionAnchorRect: CGRect? = nil,
        onCompanionRegionSelected: ((CGRect, CGImage, String) -> Void)? = nil,
        onCompanionAskNow: (() -> Void)? = nil,
        onCompanionCopyAnnotated: (() -> Void)? = nil,
        onCompanionClearSelection: (() -> Void)? = nil,
        onOpenFilePicker: @escaping () -> Void,
        onPasteFromClipboard: @escaping () -> Void,
        onTriggerCapture: @escaping (Bool) -> Void
    ) {
        self.camera = camera
        self.castSession = castSession
        self.coordinator = coordinator
        self.isCompanionMode = isCompanionMode
        self.companionAnchorRect = companionAnchorRect
        self.onCompanionRegionSelected = onCompanionRegionSelected
        self.onCompanionAskNow = onCompanionAskNow
        self.onCompanionCopyAnnotated = onCompanionCopyAnnotated
        self.onCompanionClearSelection = onCompanionClearSelection
        self.onOpenFilePicker = onOpenFilePicker
        self.onPasteFromClipboard = onPasteFromClipboard
        self.onTriggerCapture = onTriggerCapture
    }

    public var body: some View {
        VStack(spacing: 10) {
            // Main immersive 20pt rounded dark-forest desk canvas
            ZStack {
                XiaoyaStudioPalette.stageMatSurface

                switch coordinator.stageMode {
                case .liveCamera:
                    liveCameraCanvas
                case .phoneCast:
                    phoneCastCanvas
                case .inspectSheet(let sheetId):
                    if let sheet = coordinator.sheets.first(where: { $0.id == sheetId }) {
                        inspectedSheetCanvas(sheet)
                    } else {
                        liveCameraCanvas
                    }
                }

                // Floating Glass Top HUD (replaces old grey toolbar!)
                VStack {
                    floatingTopHUD
                        .padding(14)
                    Spacer()
                }

                if isDropTargeted {
                    dropOverlay
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(XiaoyaStudioPalette.sageBorder.opacity(0.65), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 16, y: 6)
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            // Filmstrip queue ONLY shown in 「作业批改」 mode (or when inspecting a sheet), giving 100% height to 「伴读答疑」!
            if !isCompanionMode || !coordinator.sheets.isEmpty {
                if !isCompanionMode {
                    filmstripQueueCard
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(XiaoyaStudioMotion.panel, value: isCompanionMode)
    }

    // MARK: - Floating Liquid Glass Top HUD

    private var floatingTopHUD: some View {
        HStack(spacing: 8) {
            if case .inspectSheet = coordinator.stageMode {
                Button {
                    withAnimation(XiaoyaStudioMotion.panel) {
                        coordinator.stageMode = .liveCamera
                    }
                    camera.startIfAuthorized()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("回到实景机位")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle(isActive: true))
                .xiaoyaStudioGlass(in: Capsule(), tint: XiaoyaStudioPalette.forestAccent.opacity(0.28), darkBackdrop: true)
                .help("返回实时摄像头画面 (Esc)")

                Spacer()

                // Compact overlay toggle pills
                HStack(spacing: 4) {
                    overlayToggleChip("题框", isOn: $showBoxesOverlay)
                    overlayToggleChip("配图", isOn: $showFiguresOverlay)
                    overlayToggleChip("批改", isOn: $showMarksOverlay)
                }
                .padding(4)
                .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
            } else if coordinator.stageMode == .phoneCast {
                Button {
                    withAnimation(XiaoyaStudioMotion.panel) {
                        coordinator.stageMode = .liveCamera
                    }
                    camera.startIfAuthorized()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("返回实景机位")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)

                Spacer()

                Button {
                    castSession.refresh()
                } label: {
                    Label("刷新二维码", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
            } else {
                // Live Camera Mode: Single sleek Device + Sharpness + Calibration Popover Capsule!
                Button {
                    showCalibrationPopover.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(camera.isRunning ? Color(red: 0.25, green: 0.85, blue: 0.55) : XiaoyaStudioPalette.warmAmber)
                            .frame(width: 8, height: 8)
                            .shadow(color: camera.isRunning ? Color.green.opacity(0.6) : .clear, radius: 4)
                        Text(currentDeviceTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if camera.isRunning {
                            Text("·")
                                .foregroundStyle(.white.opacity(0.45))
                            Text(sharpnessShortText)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(sharpnessTint)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
                .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true, interactive: true)
                .xiaoyaStudioPointerHover()
                .popover(isPresented: $showCalibrationPopover, arrowEdge: .bottom) {
                    cameraCalibrationPopover
                }

                if camera.isRunning, camera.detectedQuad != nil, !isEditingROI {
                    HStack(spacing: 4) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("纸张就绪")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 0.72, green: 0.98, blue: 0.82))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .xiaoyaStudioGlass(in: Capsule(), tint: XiaoyaStudioPalette.forestAccent.opacity(0.32), darkBackdrop: true)
                }

                Spacer()

                if isEditingROI {
                    HStack(spacing: 6) {
                        Button("重置全画幅") {
                            camera.resetROI()
                        }
                        .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                        Button("完成校准") {
                            withAnimation(XiaoyaStudioMotion.micro) {
                                isEditingROI = false
                            }
                        }
                        .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle(isActive: true))
                    }
                    .padding(4)
                    .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
                } else if camera.isRunning {
                    Text(isCompanionMode ? "拖拽画红框选中题目" : "按 Space 拍这一页")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
                }
            }
        }
    }

    private func overlayToggleChip(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
        }
        .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle(isActive: isOn.wrappedValue))
    }

    private var sharpnessShortText: String {
        switch camera.sharpnessLevel {
        case .sharp: return "清晰"
        case .fair: return "可拍"
        case .blurry: return "偏糊"
        case .unknown: return "对焦中"
        }
    }

    private var sharpnessTint: Color {
        switch camera.sharpnessLevel {
        case .sharp: return Color(red: 0.52, green: 0.96, blue: 0.72)
        case .fair: return Color(red: 0.98, green: 0.85, blue: 0.45)
        case .blurry: return Color(red: 1.0, green: 0.65, blue: 0.45)
        case .unknown: return .white.opacity(0.65)
        }
    }

    private var currentDeviceTitle: String {
        if let selected = camera.devices.first(where: { $0.id == camera.selectedDeviceId }) {
            return selected.name
        }
        return camera.devices.isEmpty ? "选择机位" : "桌面机位"
    }

    // MARK: - Camera & Desk Calibration Popover (Low-Frequency Settings Tucked Cleanly Away!)

    private var cameraCalibrationPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("桌面机位与画面校准", systemImage: "video.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                Spacer()
                if !camera.resolutionLabel.isEmpty {
                    Text(camera.resolutionLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(XiaoyaStudioPalette.canvasBackground, in: Capsule())
                }
            }

            // Camera list
            VStack(alignment: .leading, spacing: 5) {
                Text("可用摄像头")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)

                if camera.devices.isEmpty {
                    Text("暂未检测到本地摄像头，可插入 USB 高拍仪或用下方 Android USB / 手机扫码。")
                        .font(.caption)
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaStudioPalette.canvasBackground, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    ForEach(camera.devices) { dev in
                        let selected = dev.id == camera.selectedDeviceId
                        Button {
                            camera.selectDevice(id: dev.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.inkSecondary)
                                Text(dev.name)
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(dev.kindLabel)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(XiaoyaStudioPalette.forestLight, in: Capsule())
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                selected ? XiaoyaStudioPalette.forestAccent.opacity(0.10) : XiaoyaStudioPalette.cardSoftSurface,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .xiaoyaStudioPointerHover()
                    }
                }
            }

            Divider()

            // Per-camera calibration controls
            VStack(alignment: .leading, spacing: 8) {
                Text("固定机位校准（按设备自动记忆）")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)

                HStack(spacing: 8) {
                    Button {
                        camera.rotateClockwise()
                    } label: {
                        Label("旋转 \(camera.calibration.rotationDegrees)°", systemImage: "rotate.right")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle(isSelected: camera.calibration.rotationDegrees != 0))

                    Button {
                        camera.toggleMirror()
                    } label: {
                        Label("镜像", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle(isSelected: camera.calibration.isMirrored))

                    Button {
                        showCalibrationPopover = false
                        withAnimation(XiaoyaStudioMotion.micro) {
                            isEditingROI = true
                        }
                    } label: {
                        Label(camera.calibration.hasCustomROI ? "调整工作区" : "框定工作区", systemImage: "crop")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle(isSelected: camera.calibration.hasCustomROI))
                }
            }

            Divider()

            // Phone / Android USB quick access
            HStack(spacing: 8) {
                Button {
                    showCalibrationPopover = false
                    withAnimation(XiaoyaStudioMotion.panel) {
                        coordinator.stageMode = .phoneCast
                    }
                } label: {
                    Label("手机扫码拍卷", systemImage: "qrcode.viewfinder")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(XiaoyaStudioChipButtonStyle())

                Button {
                    copyAndroidUSBCommand()
                    showCalibrationPopover = false
                } label: {
                    Label("复制 Android USB 命令", systemImage: "cable.connector")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(XiaoyaStudioChipButtonStyle())
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: - Live Camera Canvas

    private var liveCameraCanvas: some View {
        GeometryReader { geo in
            ZStack {
                if let cgImage = camera.previewImage {
                    let fitted = Self.aspectFitRect(
                        imageSize: CGSize(width: cgImage.width, height: cgImage.height),
                        in: geo.size.inset(dx: 14, dy: 14)
                    )

                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .position(x: fitted.midX, y: fitted.midY)

                    // Subtle emerald document quad guide
                    if let quad = camera.detectedQuad, !isEditingROI {
                        documentQuadOverlay(quad: quad, in: fitted)
                    }

                    // Working-area ROI calibration overlay
                    if isEditingROI {
                        roiInteractiveOverlay(in: fitted)
                    } else if camera.calibration.hasCustomROI {
                        roiPassiveMask(in: fitted)
                    }

                    // Companion Mode red-box / freehand lasso selection layer
                    if isCompanionMode && !isEditingROI {
                        companionSelectionLayer(
                            in: fitted,
                            sourceProvider: {
                                let name = camera.devices.first(where: { $0.id == camera.selectedDeviceId })?.name ?? "桌面机位"
                                return camera.latestUprightFrameForCompanion().map { ($0, name) }
                            }
                        )
                    }

                    // Shutter flash feedback
                    if camera.shutterFlashActive {
                        Color.white.opacity(0.68)
                            .frame(width: fitted.width, height: fitted.height)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .position(x: fitted.midX, y: fitted.midY)
                            .allowsHitTesting(false)
                    }
                } else {
                    cameraEmptyState
                }

                // Bottom floating dock (morphs cleanly between 「伴读答疑」 and 「作业批改」!)
                VStack {
                    Spacer()

                    if let warning = camera.duplicateWarningMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                            Text(warning)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                            Button("强制重拍") {
                                onTriggerCapture(true)
                            }
                            .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.warmAmber, compact: true))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
                        .padding(.bottom, 6)
                    }

                    if camera.isRunning && !isEditingROI {
                        if isCompanionMode {
                            companionFloatingDock
                                .padding(.bottom, 14)
                        } else {
                            shutterFloatingDock
                                .padding(.bottom, 14)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var companionFloatingDock: some View {
        HStack(spacing: 6) {
            Button {
                useFreehandLasso = false
            } label: {
                Label("矩形框选", systemImage: "rectangle.dashed")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle(isActive: !useFreehandLasso, accent: XiaoyaStudioPalette.coralRed))

            Button {
                useFreehandLasso = true
            } label: {
                Label("自由圈画", systemImage: "scribble.variable")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle(isActive: useFreehandLasso, accent: XiaoyaStudioPalette.coralRed))

            if companionAnchorRect != nil {
                Divider()
                    .frame(height: 16)
                    .background(Color.white.opacity(0.25))
                    .padding(.horizontal, 2)

                Button {
                    onCompanionCopyAnnotated?()
                } label: {
                    Label("复制红框图", systemImage: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())

                Button {
                    onCompanionClearSelection?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                .help("清除选区 (Esc)")
            }
        }
        .padding(6)
        .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
        .shadow(color: .black.opacity(0.32), radius: 12, y: 4)
    }

    private var shutterFloatingDock: some View {
        HStack(spacing: 10) {
            Button {
                onOpenFilePicker()
            } label: {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaStudioPointerHover()
            .help("打开本地试卷照片")

            Button {
                onTriggerCapture(false)
            } label: {
                HStack(spacing: 8) {
                    if camera.isWaitingForRemoteShutter {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text("高清对焦拍摄中…")
                            .font(.system(size: 13.5, weight: .semibold))
                    } else {
                        ZStack {
                            Circle()
                                .stroke(Color.white.opacity(0.9), lineWidth: 2)
                                .frame(width: 22, height: 22)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 15, height: 15)
                        }
                        Text(camera.isUsingUSBAndroidDesk ? "远程拍这一页" : "拍这一页")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Space")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.18), in: Capsule())
                    }
                }
            }
            .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.forestAccent, compact: false))
            .disabled(camera.isWaitingForRemoteShutter)

            Button {
                onPasteFromClipboard()
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaStudioPointerHover()
            .help("从剪贴板粘贴图片 (⌘V)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 5)
    }

    private var cameraEmptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(XiaoyaStudioPalette.forestAccent.opacity(0.18))
                    .frame(width: 68, height: 68)
                Image(systemName: camera.authorizationStatus == .denied ? "video.slash.fill" : "camera.viewfinder")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Color(red: 0.56, green: 0.90, blue: 0.72))
            }

            VStack(spacing: 6) {
                Text("把作业或书本放在镜头下")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Text(camera.errorMessage ?? "支持 USB 高拍摄像头、Android 手机 USB 直连、手机扫码或直接拖入试卷照片")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }

            HStack(spacing: 10) {
                if camera.authorizationStatus == .notDetermined || !camera.isRunning {
                    Button {
                        camera.startIfAuthorized()
                    } label: {
                        Label("开启摄像头", systemImage: "video.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle(compact: true))
                }

                Button {
                    withAnimation(XiaoyaStudioMotion.panel) {
                        coordinator.stageMode = .phoneCast
                    }
                } label: {
                    Label("手机扫码", systemImage: "qrcode")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())

                Button {
                    onOpenFilePicker()
                } label: {
                    Label("导入照片", systemImage: "photo")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
            }

            Button {
                copyAndroidUSBCommand()
            } label: {
                Label("复制 Android USB 直连高拍命令", systemImage: "cable.connector")
                    .font(.caption)
                    .foregroundStyle(Color(red: 0.56, green: 0.92, blue: 0.72))
            }
            .buttonStyle(.plain)
            .xiaoyaStudioPointerHover()
        }
        .padding(28)
    }

    // MARK: - Green Document Quad & Draggable ROI Overlays

    private func documentQuadOverlay(quad: ExamDeskCameraQuad, in rect: CGRect) -> some View {
        let pts = quad.points.map { p in
            CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
        }
        return ZStack {
            Path { path in
                guard pts.count == 4 else { return }
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                path.addLine(to: pts[2])
                path.addLine(to: pts[3])
                path.closeSubpath()
            }
            .fill(Color(red: 0.18, green: 0.78, blue: 0.54).opacity(0.06))

            Path { path in
                guard pts.count == 4 else { return }
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                path.addLine(to: pts[2])
                path.addLine(to: pts[3])
                path.closeSubpath()
            }
            .stroke(Color(red: 0.28, green: 0.86, blue: 0.60).opacity(0.85), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.14), value: quad)
    }

    private func roiPassiveMask(in fitted: CGRect) -> some View {
        let roi = camera.calibration.roiRect
        let r = CGRect(
            x: fitted.minX + roi.minX * fitted.width,
            y: fitted.minY + roi.minY * fitted.height,
            width: roi.width * fitted.width,
            height: roi.height * fitted.height
        )
        return ZStack {
            Path { p in
                p.addRect(fitted)
                p.addRect(r)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))

            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(red: 0.40, green: 0.88, blue: 0.78).opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
        }
        .allowsHitTesting(false)
    }

    private func roiInteractiveOverlay(in fitted: CGRect) -> some View {
        let roi = camera.calibration.roiRect
        let r = CGRect(
            x: fitted.minX + roi.minX * fitted.width,
            y: fitted.minY + roi.minY * fitted.height,
            width: roi.width * fitted.width,
            height: roi.height * fitted.height
        )
        return ZStack {
            Path { p in
                p.addRect(fitted)
                p.addRect(r)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)

            Rectangle()
                .fill(Color.mint.opacity(0.06))
                .overlay(
                    Rectangle()
                        .stroke(Color.mint, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                )
                .frame(width: r.width, height: r.height)
                .position(x: r.midX, y: r.midY)
                .gesture(
                    DragGesture(coordinateSpace: .local)
                        .onChanged { value in
                            let base = dragStartROI ?? roi
                            if dragStartROI == nil { dragStartROI = roi }
                            let dx = value.translation.width / max(1, fitted.width)
                            let dy = value.translation.height / max(1, fitted.height)
                            let nx = max(0, min(1 - base.width, base.minX + dx))
                            let ny = max(0, min(1 - base.height, base.minY + dy))
                            camera.updateROI(CGRect(x: nx, y: ny, width: base.width, height: base.height))
                        }
                        .onEnded { _ in
                            dragStartROI = nil
                        }
                )

            roiCornerHandle(position: CGPoint(x: r.minX, y: r.minY), fitted: fitted) { nx, ny in
                let newMinX = min(roi.maxX - 0.15, max(0, nx))
                let newMinY = min(roi.maxY - 0.15, max(0, ny))
                camera.updateROI(CGRect(x: newMinX, y: newMinY, width: roi.maxX - newMinX, height: roi.maxY - newMinY))
            }
            roiCornerHandle(position: CGPoint(x: r.maxX, y: r.minY), fitted: fitted) { nx, ny in
                let newMaxX = max(roi.minX + 0.15, min(1, nx))
                let newMinY = min(roi.maxY - 0.15, max(0, ny))
                camera.updateROI(CGRect(x: roi.minX, y: newMinY, width: newMaxX - roi.minX, height: roi.maxY - newMinY))
            }
            roiCornerHandle(position: CGPoint(x: r.minX, y: r.maxY), fitted: fitted) { nx, ny in
                let newMinX = min(roi.maxX - 0.15, max(0, nx))
                let newMaxY = max(roi.minY + 0.15, min(1, ny))
                camera.updateROI(CGRect(x: newMinX, y: roi.minY, width: roi.maxX - newMinX, height: newMaxY - roi.minY))
            }
            roiCornerHandle(position: CGPoint(x: r.maxX, y: r.maxY), fitted: fitted) { nx, ny in
                let newMaxX = max(roi.minX + 0.15, min(1, nx))
                let newMaxY = max(roi.minY + 0.15, min(1, ny))
                camera.updateROI(CGRect(x: roi.minX, y: roi.minY, width: newMaxX - roi.minX, height: newMaxY - roi.minY))
            }
        }
    }

    private func roiCornerHandle(
        position: CGPoint,
        fitted: CGRect,
        onMoveNormalized: @escaping (CGFloat, CGFloat) -> Void
    ) -> some View {
        Circle()
            .fill(Color.mint)
            .frame(width: 16, height: 16)
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.45), radius: 3)
            .position(position)
            .gesture(
                DragGesture(coordinateSpace: .local)
                    .onChanged { value in
                        let nx = (value.location.x - fitted.minX) / max(1, fitted.width)
                        let ny = (value.location.y - fitted.minY) / max(1, fitted.height)
                        onMoveNormalized(nx, ny)
                    }
            )
    }

    // MARK: - Phone QR Cast Canvas

    private var phoneCastCanvas: some View {
        VStack(spacing: 16) {
            if let live = castSession.livePreviewImage {
                VStack(spacing: 12) {
                    Image(nsImage: live)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 520, maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button {
                        castSession.captureLiveFrame()
                    } label: {
                        Label("定格并加入队列", systemImage: "camera.aperture")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle())
                }
            } else {
                VStack(spacing: 14) {
                    Text("手机微信或浏览器扫码拍卷")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text("无需安装 App，同局域网扫码连拍自动进入工作台")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))

                    if let qr = castSession.qrCodeImage {
                        Image(nsImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: .black.opacity(0.35), radius: 14, y: 5)
                    }

                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(castSession.lanURLString, forType: .string)
                        coordinator.statusMessage = "已复制局域网拍卷地址"
                    } label: {
                        HStack(spacing: 6) {
                            Text(castSession.lanURLString)
                                .font(.caption.monospaced())
                            Image(systemName: "doc.on.doc")
                                .font(.caption2)
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaStudioPointerHover()

                    Divider()
                        .background(Color.white.opacity(0.15))
                        .frame(maxWidth: 320)

                    Button {
                        copyAndroidUSBCommand()
                    } label: {
                        Label("Android USB 线直连高拍（复制一键命令）", systemImage: "cable.connector")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                }
            }
        }
        .padding(24)
    }

    // MARK: - Captured Sheet Original Photo Inspector

    private func inspectedSheetCanvas(_ sheet: ExamStudioSheet) -> some View {
        GeometryReader { geo in
            let imgSize = sheet.page.imageSize
            let fitted = Self.aspectFitRect(imageSize: imgSize, in: geo.size.inset(dx: 14, dy: 14))
            ZStack {
                Image(decorative: sheet.page.previewImage, scale: 1.0)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .position(x: fitted.midX, y: fitted.midY)

                if showBoxesOverlay {
                    ForEach(sheet.regions) { region in
                        let box = CGRect(
                            x: fitted.minX + region.bounds.minX * fitted.width,
                            y: fitted.minY + region.bounds.minY * fitted.height,
                            width: region.bounds.width * fitted.width,
                            height: region.bounds.height * fitted.height
                        )
                        let isSelected = isRegionSelected(region, in: sheet)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(isSelected ? XiaoyaStudioPalette.forestAccent : Color.blue.opacity(0.65), lineWidth: isSelected ? 2.6 : 1.2)
                            .background(isSelected ? XiaoyaStudioPalette.forestAccent.opacity(0.12) : Color.clear)
                            .frame(width: box.width, height: box.height)
                            .position(x: box.midX, y: box.midY)
                            .overlay(alignment: .topLeading) {
                                Text("#\(region.number)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(isSelected ? XiaoyaStudioPalette.forestAccent : Color.blue.opacity(0.82), in: Capsule())
                                    .position(x: box.minX + 15, y: box.minY + 10)
                            }
                            .onTapGesture {
                                selectQuestionMatching(region: region, in: sheet)
                            }
                    }
                }

                if showFiguresOverlay, let doc = sheet.extractedDoc {
                    ForEach(doc.questions) { q in
                        ForEach(Array(q.figureBoxes.enumerated()), id: \.offset) { _, fbox in
                            let r = CGRect(
                                x: fitted.minX + fbox.x1 * fitted.width,
                                y: fitted.minY + fbox.y1 * fitted.height,
                                width: (fbox.x2 - fbox.x1) * fitted.width,
                                height: (fbox.y2 - fbox.y1) * fitted.height
                            )
                            Rectangle()
                                .stroke(Color.purple.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                                .frame(width: max(4, r.width), height: max(4, r.height))
                                .position(x: r.midX, y: r.midY)
                                .allowsHitTesting(false)
                        }
                    }
                }

                if showMarksOverlay, let doc = sheet.extractedDoc {
                    ForEach(doc.questions) { q in
                        ForEach(q.answerMarks) { mark in
                            let b = mark.box
                            let r = CGRect(
                                x: fitted.minX + b.x1 * fitted.width,
                                y: fitted.minY + b.y1 * fitted.height,
                                width: max(14, (b.x2 - b.x1) * fitted.width),
                                height: max(14, (b.y2 - b.y1) * fitted.height)
                            )
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(mark.isCorrect ? Color.green : XiaoyaStudioPalette.coralRed, lineWidth: 2)
                                .frame(width: r.width, height: r.height)
                                .position(x: r.midX, y: r.midY)
                                .allowsHitTesting(false)
                        }
                    }
                }

                if isCompanionMode {
                    companionSelectionLayer(
                        in: fitted,
                        sourceProvider: { (sheet.page.image, sheet.title) }
                    )
                }

                // Floating companion dock on inspected sheet too!
                if isCompanionMode {
                    VStack {
                        Spacer()
                        companionFloatingDock
                            .padding(.bottom, 14)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func isRegionSelected(_ region: ExamRegion, in sheet: ExamStudioSheet) -> Bool {
        guard let selQId = coordinator.selectedQuestionId,
              let doc = sheet.extractedDoc,
              let q = doc.questions.first(where: { $0.id == selQId }),
              let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: sheet.regions, allQuestions: doc.questions) else {
            return false
        }
        return sheet.regions[rIdx].id == region.id
    }

    private func selectQuestionMatching(region: ExamRegion, in sheet: ExamStudioSheet) {
        guard let doc = sheet.extractedDoc else { return }
        if let q = doc.questions.first(where: { q in
            guard let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: sheet.regions, allQuestions: doc.questions) else { return false }
            return sheet.regions[rIdx].id == region.id
        }) {
            coordinator.selectedQuestionId = q.id
        }
    }

    // MARK: - Sleek Warm-Paper Filmstrip Card (Shown Only in 「作业批改」)

    private var filmstripQueueCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("本轮作业页（\(coordinator.sheets.count)）")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)

                if coordinator.pendingOrRunningCount > 0 {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("后台处理 \(coordinator.pendingOrRunningCount) 页")
                            .font(.caption2)
                            .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                    }
                }

                Spacer()

                if !coordinator.sheets.isEmpty {
                    Button("清空") {
                        coordinator.clearAllSheets()
                    }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(coordinator.sheets.enumerated()), id: \.element.id) { idx, sheet in
                        filmstripTile(sheet: sheet, index: idx + 1)
                    }

                    Button {
                        onOpenFilePicker()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                            Text("导入/拖入")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 74, height: 68)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                .foregroundStyle(XiaoyaStudioPalette.sageBorder)
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaStudioPointerHover()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 9)
            }
        }
        .xiaoyaStudioCard(cornerRadius: 16)
    }

    private func filmstripTile(sheet: ExamStudioSheet, index: Int) -> some View {
        let isActive = coordinator.activeSheetId == sheet.id
        let isInspecting: Bool = {
            if case .inspectSheet(let id) = coordinator.stageMode, id == sheet.id { return true }
            return false
        }()

        return VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                Image(decorative: sheet.page.previewImage, scale: 1.0)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 74, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isInspecting || isActive ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.sageBorder, lineWidth: isInspecting || isActive ? 2 : 1)
                    )
                    .overlay(alignment: .topLeading) {
                        Text("\(index)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(XiaoyaStudioPalette.forestDeep.opacity(0.85), in: Capsule())
                            .padding(3)
                    }
                    .overlay(alignment: .center) {
                        if sheet.status.isBusy {
                            ProgressView()
                                .controlSize(.small)
                                .padding(5)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                    }

                Button {
                    coordinator.removeSheet(sheet.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.65))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
            }

            statusBadgeText(for: sheet.status)
        }
        .frame(width: 78)
        .contentShape(Rectangle())
        .xiaoyaStudioPointerHover()
        .onTapGesture {
            coordinator.selectSheet(sheet.id, inspectOnStage: true)
        }
    }

    @ViewBuilder
    private func statusBadgeText(for status: ExamStudioSheetStatus) -> some View {
        switch status {
        case .idle:
            Text("待切题")
                .font(.system(size: 10))
                .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
        case .queued:
            Text("排队中")
                .font(.system(size: 10))
                .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
        case .cutting:
            Text("切题中…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(XiaoyaStudioPalette.forestAccent)
        case .grading:
            Text("批改中…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(XiaoyaStudioPalette.warmAmber)
        case .ready(let qCount, _):
            Text("\(qCount) 题就绪")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                .lineLimit(1)
        case .failed:
            Text("识别失败")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(XiaoyaStudioPalette.coralRed)
        }
    }

    private var dropOverlay: some View {
        ZStack {
            XiaoyaStudioPalette.forestAccent.opacity(0.24)
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.largeTitle)
                Text("松开导入试卷照片")
                    .font(.headline)
            }
            .foregroundStyle(.white)
            .padding(24)
            .xiaoyaStudioGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), darkBackdrop: true)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Companion Mode Region Selection & Lasso Overlay

    private func companionSelectionLayer(
        in fitted: CGRect,
        sourceProvider: @escaping () -> (CGImage, String)?
    ) -> some View {
        ZStack {
            // Explicit named coordinate space guarantees pixel-exact cursor tracking regardless of letterbox offsets.
            Color.clear
                .frame(width: fitted.width, height: fitted.height)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        NSCursor.crosshair.set()
                    } else {
                        NSCursor.arrow.set()
                    }
                }
                .onDisappear {
                    NSCursor.arrow.set()
                }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("companionCanvas"))
                        .onChanged { value in
                            guard fitted.width > 1, fitted.height > 1 else { return }
                            let nx = max(0, min(1, (value.location.x - fitted.minX) / fitted.width))
                            let ny = max(0, min(1, (value.location.y - fitted.minY) / fitted.height))
                            let pt = CGPoint(x: nx, y: ny)
                            if useFreehandLasso {
                                liveLassoPoints.append(pt)
                                liveDragCurrentRect = ExamCompanionVisualAnchor.boundingRect(fromNormalizedLasso: liveLassoPoints)
                            } else {
                                let start: CGPoint
                                if let existing = liveDragStartNorm {
                                    start = existing
                                } else {
                                    let sx = max(0, min(1, (value.startLocation.x - fitted.minX) / fitted.width))
                                    let sy = max(0, min(1, (value.startLocation.y - fitted.minY) / fitted.height))
                                    start = CGPoint(x: sx, y: sy)
                                    liveDragStartNorm = start
                                }
                                let r = CGRect(
                                    x: min(start.x, pt.x),
                                    y: min(start.y, pt.y),
                                    width: abs(pt.x - start.x),
                                    height: abs(pt.y - start.y)
                                )
                                liveDragCurrentRect = r
                            }
                        }
                        .onEnded { _ in
                            let finalRect: CGRect?
                            if useFreehandLasso {
                                finalRect = ExamCompanionVisualAnchor.boundingRect(fromNormalizedLasso: liveLassoPoints)
                            } else if let r = liveDragCurrentRect, (r.width >= 0.03 || r.height >= 0.03) {
                                finalRect = ExamCompanionVisualAnchor.clampSelectionRect(r)
                            } else {
                                finalRect = nil
                            }
                            liveDragStartNorm = nil
                            liveDragCurrentRect = nil
                            liveLassoPoints.removeAll()

                            if let finalRect, let (img, desc) = sourceProvider() {
                                onCompanionRegionSelected?(finalRect, img, desc)
                            }
                        }
                )
                .position(x: fitted.midX, y: fitted.midY)

            if !liveLassoPoints.isEmpty {
                Path { path in
                    for (idx, p) in liveLassoPoints.enumerated() {
                        let screenPt = CGPoint(x: fitted.minX + p.x * fitted.width, y: fitted.minY + p.y * fitted.height)
                        if idx == 0 {
                            path.move(to: screenPt)
                        } else {
                            path.addLine(to: screenPt)
                        }
                    }
                }
                .stroke(XiaoyaStudioPalette.coralRed, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                .allowsHitTesting(false)
            }

            if let activeNorm = liveDragCurrentRect ?? companionAnchorRect {
                let r = CGRect(
                    x: fitted.minX + activeNorm.minX * fitted.width,
                    y: fitted.minY + activeNorm.minY * fitted.height,
                    width: activeNorm.width * fitted.width,
                    height: activeNorm.height * fitted.height
                )
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(XiaoyaStudioPalette.coralRed.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.white.opacity(0.85), lineWidth: 4.5)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(XiaoyaStudioPalette.coralRed, lineWidth: 2.5)
                    )
                    .frame(width: max(8, r.width), height: max(8, r.height))
                    .position(x: r.midX, y: r.midY)
                    .allowsHitTesting(false)

                if liveDragCurrentRect == nil, companionAnchorRect != nil {
                    let pillY = min(fitted.maxY - 62, r.maxY + 24)
                    let pillX = max(fitted.minX + 115, min(fitted.maxX - 115, r.midX))
                    HStack(spacing: 6) {
                        Button {
                            onCompanionAskNow?()
                        } label: {
                            Label("问小芽", systemImage: "sparkles")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.forestAccent, compact: true))

                        Button {
                            onCompanionCopyAnnotated?()
                        } label: {
                            Label("复制红框图", systemImage: "doc.on.doc")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())

                        Button {
                            onCompanionClearSelection?()
                        } label: {
                            Text("重画")
                                .font(.caption2.weight(.medium))
                        }
                        .buttonStyle(XiaoyaStudioGlassOverlayButtonStyle())
                    }
                    .padding(5)
                    .xiaoyaStudioGlass(in: Capsule(), darkBackdrop: true)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    .position(x: pillX, y: pillY)
                }
            }
        }
        .coordinateSpace(name: "companionCanvas")
    }

    // MARK: - Helpers

    private func copyAndroidUSBCommand() {
        let cmd = "adb reverse tcp:\(castSession.listenPort) tcp:\(castSession.listenPort) && adb shell \"am start -n com.android.chrome/com.google.android.apps.chrome.Main -a android.intent.action.VIEW -d '\(castSession.usbDeskURLString)' --es com.android.browser.application_id cn.pang.xiaoya.deskcam\""
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(cmd, forType: .string)
        coordinator.statusMessage = "已复制 Android USB 直连高拍一键命令"
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in
                        coordinator.enqueueFileURLs([url])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        coordinator.enqueueImageData(data, title: "拖入试卷", sourceLabel: "导入照片", keepLiveCameraStage: false)
                    }
                }
            }
        }
        return handled
    }

    private static func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        let x = 14 + (container.width - w) / 2
        let y = 14 + (container.height - h) / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private extension CGSize {
    func inset(dx: CGFloat, dy: CGFloat) -> CGSize {
        CGSize(width: max(1, width - dx * 2), height: max(1, height - dy * 2))
    }
}
