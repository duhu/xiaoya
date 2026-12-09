import AppKit
import AVFoundation
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// Reusable Left Desk-Stage component:
/// - Live HD overhead camera viewfinder with green Vision document quad, draggable ROI calibration,
///   sharpness HUD, shutter flash, and keyboard/foot-pedal/button capture trigger.
/// - Zero-install Phone QR Cast mode (Android & iOS WeChat/Browser).
/// - Captured Sheet Original Photo Inspector with question/figure/grading overlays.
/// - Bottom multi-page filmstrip queue with live background recognition progress.
///
/// Designed cleanly decoupled from the Right Inspector so future modules (e.g. AI Companion /
/// finger-reading / circle-to-ask) can mount alongside this exact same Desk Stage.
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
        VStack(spacing: 0) {
            stageToolbar
            Divider()

            ZStack {
                Color(nsColor: NSColor(calibratedWhite: 0.10, alpha: 1.0))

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

                if isDropTargeted {
                    dropOverlay
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            Divider()
            filmstripQueueBar
        }
    }

    // MARK: - Top Stage Toolbar

    private var stageToolbar: some View {
        HStack(spacing: 8) {
            // Mode pills
            HStack(spacing: 4) {
                stageModeButton(
                    title: "实时机位",
                    icon: "video.fill",
                    isSelected: coordinator.stageMode == .liveCamera
                ) {
                    coordinator.stageMode = .liveCamera
                    camera.startIfAuthorized()
                }
                stageModeButton(
                    title: "手机扫码",
                    icon: "qrcode.viewfinder",
                    isSelected: coordinator.stageMode == .phoneCast
                ) {
                    coordinator.stageMode = .phoneCast
                }
                if case .inspectSheet = coordinator.stageMode {
                    stageModeButton(
                        title: "原图审阅",
                        icon: "doc.viewfinder",
                        isSelected: true
                    ) {}
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            if coordinator.stageMode == .liveCamera {
                cameraDeviceMenu

                Spacer()

                // Calibration controls
                HStack(spacing: 4) {
                    Button {
                        camera.rotateClockwise()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "rotate.right")
                            if camera.calibration.rotationDegrees != 0 {
                                Text("\(camera.calibration.rotationDegrees)°")
                                    .font(.caption2.monospacedDigit())
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("顺时针旋转画面 90°（按摄像头记忆）")

                    Button {
                        camera.toggleMirror()
                    } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    }
                    .buttonStyle(.bordered)
                    .tint(camera.calibration.isMirrored ? .accentColor : nil)
                    .controlSize(.small)
                    .help("水平镜像翻转")

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            isEditingROI.toggle()
                        }
                    } label: {
                        Label(
                            isEditingROI ? "完成框选" : (camera.calibration.hasCustomROI ? "工作区已框" : "工作区框"),
                            systemImage: "crop"
                        )
                    }
                    .buttonStyle(.bordered)
                    .tint((isEditingROI || camera.calibration.hasCustomROI) ? .green : nil)
                    .controlSize(.small)
                    .help("拖拽标定固定机位拍摄区域（按摄像头记忆）")

                    if isCompanionMode {
                        Divider().frame(height: 14)
                        companionAnnotationControls
                    }
                }
            } else if case .inspectSheet = coordinator.stageMode {
                Spacer()

                HStack(spacing: 6) {
                    if isCompanionMode {
                        companionAnnotationControls
                        Divider().frame(height: 14)
                    }
                    Toggle("题框", isOn: $showBoxesOverlay)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Toggle("配图", isOn: $showFiguresOverlay)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Toggle("批改", isOn: $showMarksOverlay)
                        .toggleStyle(.checkbox)
                        .font(.caption)

                    Divider().frame(height: 14)

                    Button {
                        coordinator.stageMode = .liveCamera
                        camera.startIfAuthorized()
                    } label: {
                        Label("回到实景机位", systemImage: "video.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("返回实时摄像头取景 (Esc)")
                }
            } else {
                Spacer()
                Button {
                    castSession.refresh()
                } label: {
                    Label("刷新二维码", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func stageModeButton(title: String, icon: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var cameraDeviceMenu: some View {
        Menu {
            if camera.devices.isEmpty {
                Text("未检测到摄像头")
            } else {
                ForEach(camera.devices) { dev in
                    Button {
                        camera.selectDevice(id: dev.id)
                    } label: {
                        HStack {
                            Text("[\(dev.kindLabel)] \(dev.name)")
                            if dev.id == camera.selectedDeviceId {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            Divider()
            Button("刷新摄像头列表") {
                camera.refreshDevices(autoSelectIfNeeded: true)
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(camera.isRunning ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(currentDeviceTitle)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !camera.resolutionLabel.isEmpty {
                    Text(camera.resolutionLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var currentDeviceTitle: String {
        if let selected = camera.devices.first(where: { $0.id == camera.selectedDeviceId }) {
            return selected.name
        }
        return camera.devices.isEmpty ? "无摄像头" : "选择摄像头"
    }

    // MARK: - Live Camera Canvas

    private var liveCameraCanvas: some View {
        GeometryReader { geo in
            ZStack {
                if let cgImage = camera.previewImage {
                    let fitted = Self.aspectFitRect(
                        imageSize: CGSize(width: cgImage.width, height: cgImage.height),
                        in: geo.size.inset(dx: 16, dy: 16)
                    )

                    // Live video frame
                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: fitted.width, height: fitted.height)
                        .position(x: fitted.midX, y: fitted.midY)

                    // Green Vision Document Boundary Overlay
                    if let quad = camera.detectedQuad {
                        documentQuadOverlay(quad: quad, in: fitted)
                    }

                    // Working-area ROI overlay (interactive when calibrating, subtle mask otherwise)
                    if isEditingROI {
                        roiInteractiveOverlay(in: fitted)
                    } else if camera.calibration.hasCustomROI {
                        roiPassiveMask(in: fitted)
                    }

                    // Companion Mode interactive region / freehand lasso selection overlay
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
                        Color.white.opacity(0.72)
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)
                            .allowsHitTesting(false)
                    }
                } else {
                    cameraEmptyState
                }

                // Top HUD overlay (Sharpness + Document Ready + Shortcut Hint)
                VStack {
                    HStack(alignment: .top) {
                        if camera.isRunning {
                            HStack(spacing: 6) {
                                sharpnessPill
                                if camera.detectedQuad != nil {
                                    HStack(spacing: 4) {
                                        Image(systemName: "viewfinder")
                                            .font(.caption2.weight(.semibold))
                                        Text("已框选纸张边缘")
                                            .font(.caption2.weight(.medium))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.green.opacity(0.78), in: Capsule())
                                }
                            }
                        }
                        Spacer()
                        if isEditingROI {
                            HStack(spacing: 6) {
                                Button("重置全画幅") {
                                    camera.resetROI()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button("完成校准") {
                                    isEditingROI = false
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            .padding(6)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        } else if camera.isRunning {
                            Text(isCompanionMode ? "拖拽画框/圈选题目提问 · 空格拍照入库" : "空格 / 回车 / 脚踏板 触发拍照")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.45), in: Capsule())
                        }
                    }
                    .padding(14)

                    Spacer()

                    // Duplicate-capture warning toast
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
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.78), in: Capsule())
                        .padding(.bottom, 6)
                    }

                    // Bottom floating capture dock
                    if camera.isRunning {
                        shutterDock
                            .padding(.bottom, 14)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var sharpnessPill: some View {
        let color: Color = {
            switch camera.sharpnessLevel {
            case .sharp: return .green
            case .fair: return .yellow
            case .blurry: return .orange
            case .unknown: return .gray
            }
        }()
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(camera.sharpnessLevel.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.55), in: Capsule())
    }

    private var shutterDock: some View {
        HStack(spacing: 12) {
            Button {
                onOpenFilePicker()
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help("打开本地试卷照片")

            Button {
                onTriggerCapture(false)
            } label: {
                HStack(spacing: 8) {
                    if camera.isWaitingForRemoteShutter {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text("正在高清对焦拍摄…")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    } else {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 2)
                                .frame(width: 24, height: 24)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 17, height: 17)
                        }
                        Text(camera.isUsingUSBAndroidDesk ? "远程高清拍本页" : "拍摄本页")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Space")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.green.opacity(0.88), in: Capsule())
                .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(camera.isWaitingForRemoteShutter)
            .help("拍摄当前画面并后台自动切题入库 (空格 / 回车)")

            Button {
                onPasteFromClipboard()
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help("从剪贴板粘贴试卷图片 (⌘V)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.55), in: Capsule())
    }

    private var cameraEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: camera.authorizationStatus == .denied ? "video.slash.fill" : "video.badge.plus")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.55))

            Text(camera.errorMessage ?? camera.statusMessage)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 10) {
                if camera.authorizationStatus == .notDetermined || !camera.isRunning {
                    Button {
                        camera.startIfAuthorized()
                    } label: {
                        Label("开启摄像头", systemImage: "video.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    coordinator.stageMode = .phoneCast
                } label: {
                    Label("用手机扫码拍卷", systemImage: "qrcode")
                }
                .buttonStyle(.bordered)
                .tint(.white)

                Button {
                    onOpenFilePicker()
                } label: {
                    Label("打开照片", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }

            Button {
                let cmd = "adb reverse tcp:\(castSession.listenPort) tcp:\(castSession.listenPort) && adb shell \"am start -n com.android.chrome/com.google.android.apps.chrome.Main -a android.intent.action.VIEW -d '\(castSession.usbDeskURLString)' --es com.android.browser.application_id cn.pang.xiaoya.deskcam\""
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(cmd, forType: .string)
                coordinator.statusMessage = "已复制 Android USB 高拍一键命令"
            } label: {
                Label("复制 Android USB 直连高拍命令", systemImage: "cable.connector")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.green)
        }
        .padding(24)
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
            .fill(Color.green.opacity(0.08))

            Path { path in
                guard pts.count == 4 else { return }
                path.move(to: pts[0])
                path.addLine(to: pts[1])
                path.addLine(to: pts[2])
                path.addLine(to: pts[3])
                path.closeSubpath()
            }
            .stroke(Color.green.opacity(0.92), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))

            ForEach(0..<pts.count, id: \.self) { idx in
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .position(pts[idx])
            }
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
            // Subtle dimmed outer mask
            Path { p in
                p.addRect(fitted)
                p.addRect(r)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))

            Rectangle()
                .stroke(Color.cyan.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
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

            // Draggable interior to move ROI box
            Rectangle()
                .fill(Color.cyan.opacity(0.06))
                .overlay(
                    Rectangle()
                        .stroke(Color.cyan, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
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

            // 4 Draggable corner handles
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
            .fill(Color.cyan)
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

    // MARK: - Phone QR Cast Canvas (Android & iOS Zero-Install)

    private var phoneCastCanvas: some View {
        VStack(spacing: 16) {
            if let live = castSession.livePreviewImage {
                VStack(spacing: 12) {
                    Image(nsImage: live)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 520, maxHeight: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .topLeading) {
                            Text("手机实时预览")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.red, in: Capsule())
                                .padding(10)
                        }
                    Button {
                        castSession.captureLiveFrame()
                    } label: {
                        Label("定格并加入切题队列", systemImage: "camera.aperture")
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(spacing: 14) {
                    Text("Android / iPhone 微信或浏览器扫码拍卷")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("无需安装任何 App，同局域网扫码连拍，自动进入下方队列切题入库")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))

                    if let qr = castSession.qrCodeImage {
                        Image(nsImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 220, height: 220)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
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

                    Text(castSession.statusText)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))

                    Divider()
                        .background(Color.white.opacity(0.15))
                        .frame(maxWidth: 360)

                    // Android USB ADB Reverse Desk-Camera helper card
                    VStack(spacing: 6) {
                        Label("Android 手机 USB 直连高拍（零安装 App）", systemImage: "cable.connector")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                        Text("插 USB 开启调试后运行一键命令，手机自动进入 \(castSession.usbDeskURLString) 并在左侧实景取景、支持空格远程高清拍照。")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                        Button {
                            let cmd = "adb reverse tcp:\(castSession.listenPort) tcp:\(castSession.listenPort) && adb shell am start -a android.intent.action.VIEW -d \(castSession.usbDeskURLString)"
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(cmd, forType: .string)
                            coordinator.statusMessage = "已复制 Android USB 高拍启动命令"
                        } label: {
                            Label("复制 adb 一键启动命令", systemImage: "terminal")
                                .font(.caption2.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(24)
    }

    // MARK: - Captured Sheet Original Photo Inspector

    private func inspectedSheetCanvas(_ sheet: ExamStudioSheet) -> some View {
        GeometryReader { geo in
            let imgSize = sheet.page.imageSize
            let fitted = Self.aspectFitRect(imageSize: imgSize, in: geo.size.inset(dx: 16, dy: 16))
            ZStack {
                Image(decorative: sheet.page.previewImage, scale: 1.0)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .position(x: fitted.midX, y: fitted.midY)

                // Question region overlays
                if showBoxesOverlay {
                    ForEach(sheet.regions) { region in
                        let box = CGRect(
                            x: fitted.minX + region.bounds.minX * fitted.width,
                            y: fitted.minY + region.bounds.minY * fitted.height,
                            width: region.bounds.width * fitted.width,
                            height: region.bounds.height * fitted.height
                        )
                        let isSelected = isRegionSelected(region, in: sheet)
                        Rectangle()
                            .stroke(isSelected ? Color.accentColor : Color.blue.opacity(0.65), lineWidth: isSelected ? 2.5 : 1.2)
                            .background(isSelected ? Color.accentColor.opacity(0.10) : Color.clear)
                            .frame(width: box.width, height: box.height)
                            .position(x: box.midX, y: box.midY)
                            .overlay(alignment: .topLeading) {
                                Text("#\(region.number)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(isSelected ? Color.accentColor : Color.blue.opacity(0.8), in: RoundedRectangle(cornerRadius: 3))
                                    .position(x: box.minX + 14, y: box.minY + 9)
                            }
                            .onTapGesture {
                                selectQuestionMatching(region: region, in: sheet)
                            }
                    }
                }

                // Figure boxes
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

                // Grading marks (✓ / ✗)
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
                                .stroke(mark.isCorrect ? Color.green : Color.red, lineWidth: 2)
                                .frame(width: r.width, height: r.height)
                                .position(x: r.midX, y: r.midY)
                                .allowsHitTesting(false)
                        }
                    }
                }

                // Companion Mode interactive region / freehand lasso selection on inspected original photo
                if isCompanionMode {
                    companionSelectionLayer(
                        in: fitted,
                        sourceProvider: { (sheet.page.image, sheet.title) }
                    )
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

    // MARK: - Bottom Filmstrip Queue

    private var filmstripQueueBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("本轮采集队列（\(coordinator.sheets.count)）")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)

                if coordinator.pendingOrRunningCount > 0 {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("后台处理中 \(coordinator.pendingOrRunningCount) 页")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if !coordinator.sheets.isEmpty {
                    Button("清空") {
                        coordinator.clearAllSheets()
                    }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 7)

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 10) {
                    ForEach(Array(coordinator.sheets.enumerated()), id: \.element.id) { idx, sheet in
                        filmstripTile(sheet: sheet, index: idx + 1)
                    }

                    // Quick add tile
                    Button {
                        onOpenFilePicker()
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.title3.weight(.medium))
                            Text("导入/拖入")
                                .font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                        .frame(width: 82, height: 84)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                                .foregroundStyle(.quaternary)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .frame(height: 96)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func filmstripTile(sheet: ExamStudioSheet, index: Int) -> some View {
        let isActive = coordinator.activeSheetId == sheet.id
        let isInspecting: Bool = {
            if case .inspectSheet(let id) = coordinator.stageMode, id == sheet.id { return true }
            return false
        }()

        return VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Image(decorative: sheet.page.previewImage, scale: 1.0)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 82, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isInspecting ? Color.accentColor : (isActive ? Color.green : Color.primary.opacity(0.12)), lineWidth: isInspecting || isActive ? 2 : 1)
                    )
                    .overlay(alignment: .topLeading) {
                        Text("\(index)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 3))
                            .padding(3)
                    }
                    .overlay(alignment: .center) {
                        if sheet.status.isBusy {
                            ProgressView()
                                .controlSize(.small)
                                .padding(6)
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
                .help("从本轮队列移除（不影响已入库题目）")
            }

            statusBadgeText(for: sheet.status)
        }
        .frame(width: 86)
        .contentShape(Rectangle())
        .onTapGesture {
            coordinator.selectSheet(sheet.id, inspectOnStage: true)
        }
    }

    @ViewBuilder
    private func statusBadgeText(for status: ExamStudioSheetStatus) -> some View {
        switch status {
        case .queued:
            Text("排队中")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        case .cutting:
            Text("切题中…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.blue)
        case .grading:
            Text("批改中…")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.purple)
        case .ready(let qCount, let saved):
            Text(saved > 0 ? "\(qCount)题 · 已入库" : "\(qCount)题")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.green)
                .lineLimit(1)
        case .failed:
            Text("识别失败")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.red)
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Color.accentColor.opacity(0.18)
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.largeTitle)
                Text("松开导入试卷照片并自动切题")
                    .font(.headline)
            }
            .foregroundStyle(.white)
            .padding(24)
            .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
        }
        .allowsHitTesting(false)
    }

    // MARK: - Helpers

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

    // MARK: - Companion Mode Region Selection & Lasso Overlay

    private var companionAnnotationControls: some View {
        HStack(spacing: 4) {
            Button {
                useFreehandLasso.toggle()
            } label: {
                Label(useFreehandLasso ? "自由圈画" : "矩形框选", systemImage: useFreehandLasso ? "scribble.variable" : "rectangle.dashed")
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .controlSize(.small)
            .help("切换矩形框选或自由圈画选区")

            if companionAnchorRect != nil {
                Button {
                    onCompanionCopyAnnotated?()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("一键复制带红框高清图（可直接粘贴给豆包等外部应用）")

                Button {
                    onCompanionClearSelection?()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("清除当前红框选区")
            }
        }
    }

    private func companionSelectionLayer(
        in fitted: CGRect,
        sourceProvider: @escaping () -> (CGImage, String)?
    ) -> some View {
        ZStack {
            // Transparent interactive drawing surface aligned 1:1 with `fitted`
            Color.clear
                .contentShape(Rectangle())
                .frame(width: fitted.width, height: fitted.height)
                .position(x: fitted.midX, y: fitted.midY)
                .gesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .local)
                        .onChanged { value in
                            let nx = max(0, min(1, value.location.x / max(1, fitted.width)))
                            let ny = max(0, min(1, value.location.y / max(1, fitted.height)))
                            let pt = CGPoint(x: nx, y: ny)
                            if useFreehandLasso {
                                liveLassoPoints.append(pt)
                                liveDragCurrentRect = ExamCompanionVisualAnchor.boundingRect(fromNormalizedLasso: liveLassoPoints)
                            } else {
                                let start: CGPoint
                                if let existing = liveDragStartNorm {
                                    start = existing
                                } else {
                                    let sx = max(0, min(1, value.startLocation.x / max(1, fitted.width)))
                                    let sy = max(0, min(1, value.startLocation.y / max(1, fitted.height)))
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

            // Active freehand lasso ink trail while dragging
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
                .stroke(Color.red.opacity(0.92), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .allowsHitTesting(false)
            }

            // Live dragging box OR locked Companion anchor red box
            if let activeNorm = liveDragCurrentRect ?? companionAnchorRect {
                let r = CGRect(
                    x: fitted.minX + activeNorm.minX * fitted.width,
                    y: fitted.minY + activeNorm.minY * fitted.height,
                    width: activeNorm.width * fitted.width,
                    height: activeNorm.height * fitted.height
                )
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.red.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.85), lineWidth: 4.5)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.red, lineWidth: 2.4)
                    )
                    .frame(width: max(8, r.width), height: max(8, r.height))
                    .position(x: r.midX, y: r.midY)
                    .allowsHitTesting(false)

                // Floating action bar below the locked selection (only when not actively dragging)
                if liveDragCurrentRect == nil, companionAnchorRect != nil {
                    let pillY = min(fitted.maxY - 22, r.maxY + 20)
                    let pillX = max(fitted.minX + 110, min(fitted.maxX - 110, r.midX))
                    HStack(spacing: 6) {
                        Button {
                            onCompanionAskNow?()
                        } label: {
                            Label("问小芽", systemImage: "sparkles")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.mini)

                        Button {
                            onCompanionCopyAnnotated?()
                        } label: {
                            Label("复制红框图", systemImage: "doc.on.doc")
                                .font(.caption2.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .controlSize(.mini)

                        Button {
                            onCompanionClearSelection?()
                        } label: {
                            Text("重画")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .position(x: pillX, y: pillY)
                }
            }
        }
    }

    private static func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        let x = 16 + (container.width - w) / 2
        let y = 16 + (container.height - h) / 2
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private extension CGSize {
    func inset(dx: CGFloat, dy: CGFloat) -> CGSize {
        CGSize(width: max(1, width - dx * 2), height: max(1, height - dy * 2))
    }
}
