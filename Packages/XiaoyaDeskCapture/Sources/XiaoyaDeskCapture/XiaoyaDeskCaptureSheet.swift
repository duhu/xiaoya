import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Unified OS-Level Desk Capture Result & Modal Sheet (AGENTS.md §6.3)

public struct XiaoyaDeskCapturedPhoto: Sendable {
    public let image: CGImage
    public let jpegData: Data
    public let mimeType: String
    public let sourceLabel: String

    public init(image: CGImage, jpegData: Data, mimeType: String = "image/jpeg", sourceLabel: String) {
        self.image = image
        self.jpegData = jpegData
        self.mimeType = mimeType
        self.sourceLabel = sourceLabel
    }
}

public enum XiaoyaDeskCaptureSourceTab: String, CaseIterable, Identifiable, Sendable {
    case camera
    case phoneCast
    case localFile

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .camera: return "书桌摄像头"
        case .phoneCast: return "手机扫码 / USB"
        case .localFile: return "选本机图片"
        }
    }

    public var systemImage: String {
        switch self {
        case .camera: return "camera.fill"
        case .phoneCast: return "iphone.radiowaves.left.and.right"
        case .localFile: return "photo.on.rectangle.angled"
        }
    }
}

/// Shared OS-level desk capture modal sheet reused by 小芽语文 (word extraction, dictation grading,
/// handwriting scoring) and future desk-capture workflows without duplicating AVFoundation/Cast code.
@MainActor
public struct XiaoyaDeskCaptureSheet: View {
    public let title: String
    public let subtitle: String
    public let allowROICrop: Bool
    public let confirmButtonTitle: String
    public let relayConfiguration: ExamCastRelayConfiguration?
    public let onCaptured: (XiaoyaDeskCapturedPhoto) -> Void
    public let onCancel: () -> Void

    @StateObject private var cameraEngine = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()
    @State private var activeTab: XiaoyaDeskCaptureSourceTab = .camera
    @State private var stagedImage: CGImage? = nil
    @State private var stagedSourceLabel: String = ""
    @State private var usbLiveImage: CGImage? = nil
    @State private var roiNormRect: CGRect? = nil
    @State private var dragStartNorm: CGPoint? = nil
    @State private var errorHint: String? = nil

    private let ink = Color(red: 0.08, green: 0.21, blue: 0.18)
    private let muted = Color(red: 0.36, green: 0.45, blue: 0.41)
    private let greenDeep = Color(red: 0.04, green: 0.43, blue: 0.31)

    public init(
        title: String = "书桌拍照录入",
        subtitle: String = "使用书桌摄像头俯拍、手机扫码/USB 传图，或选择本地照片",
        allowROICrop: Bool = false,
        confirmButtonTitle: String = "使用这张照片",
        relayConfiguration: ExamCastRelayConfiguration? = nil,
        onCaptured: @escaping (XiaoyaDeskCapturedPhoto) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.allowROICrop = allowROICrop
        self.confirmButtonTitle = confirmButtonTitle
        self.relayConfiguration = relayConfiguration
        self.onCaptured = onCaptured
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(spacing: 12) {
            headerBar

            if let staged = stagedImage {
                stagedReviewView(staged)
            } else {
                sourceSwitcher
                sourceStageView
            }

            if let errorHint, !errorHint.isEmpty {
                Text(errorHint)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .frame(width: 820, height: 600)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.65), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.24), radius: 24, y: 10)
        .onAppear {
            wireCastCallbacks()
            castSession.configureRelay(relayConfiguration)
            cameraEngine.startIfAuthorized()
        }
        .onChange(of: relayConfiguration) { _, next in
            castSession.configureRelay(next)
        }
        .onDisappear {
            cameraEngine.stop()
            castSession.stop()
            usbLiveImage = nil
        }
        .onChange(of: activeTab) { _, next in
            errorHint = nil
            usbLiveImage = nil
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
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ink)
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(muted)
            }
            Spacer()
            Button {
                cameraEngine.stop()
                castSession.stop()
                onCancel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(muted)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var sourceSwitcher: some View {
        HStack(spacing: 8) {
            ForEach(XiaoyaDeskCaptureSourceTab.allCases) { tab in
                Button {
                    activeTab = tab
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(activeTab == tab ? .white : ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(activeTab == tab ? greenDeep : Color.white.opacity(0.72), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var sourceStageView: some View {
        switch activeTab {
        case .camera:
            cameraStage
        case .phoneCast:
            phoneCastStage
        case .localFile:
            localFileStage
        }
    }

    private var cameraStage: some View {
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
                    .frame(maxWidth: 280)
                }

                Button("旋转 90°") { cameraEngine.rotateClockwise() }
                    .buttonStyle(.bordered)
                Button(cameraEngine.calibration.isMirrored ? "已镜像" : "镜像") { cameraEngine.toggleMirror() }
                    .buttonStyle(.bordered)

                Spacer()

                Text(cameraEngine.statusMessage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.86))

                if let preview = cameraEngine.previewImage {
                    Image(decorative: preview, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 36))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(cameraEngine.errorMessage ?? cameraEngine.statusMessage)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Text("将作业本或默写纸平放于镜头下方，确保字迹清晰无反光")
                    .font(.system(size: 13.5))
                    .foregroundStyle(muted)
                Spacer()
                Button {
                    captureFromCamera()
                } label: {
                    Label("拍摄这一页", systemImage: "camera.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(cameraEngine.previewImage != nil ? greenDeep : Color.gray.opacity(0.5), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(cameraEngine.previewImage == nil)
            }
        }
    }

    private var phoneCastStage: some View {
        HStack(spacing: 16) {
            VStack(spacing: 10) {
                if let qr = castSession.qrCodeImage {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 210, height: 210)
                        .padding(10)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    ProgressView("正在生成二维码…")
                        .frame(width: 210, height: 210)
                }
                Text("手机微信或浏览器扫码拍一页，自动传回这里")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                if !castSession.lanURLString.isEmpty {
                    Text(castSession.lanURLString)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(muted)
                        .textSelection(.enabled)
                }
                Text(castSession.statusText)
                    .font(.system(size: 13))
                    .foregroundStyle(greenDeep)
            }
            .frame(width: 280)
            .padding(14)
            .background(Color.white.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.84))
                    if let usbCG = usbLiveImage {
                        Image(decorative: usbCG, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else if let live = castSession.livePreviewImage {
                        Image(nsImage: live)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "iphone.radiowaves.left.and.right")
                                .font(.system(size: 34))
                                .foregroundStyle(.white.opacity(0.6))
                            Text("支持手机扫码直传，或 USB 机位访问 \(castSession.usbDeskURLString)")
                                .font(.system(size: 13.5))
                                .foregroundStyle(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if castSession.isUSBDeskActive {
                    HStack {
                        Text("已连接手机机位：\(castSession.connectedDeviceName ?? "USB")")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(greenDeep)
                        Spacer()
                        Button("遥控拍高清照片") {
                            _ = castSession.requestUSBDeskRemoteCapture()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if castSession.livePreviewImage != nil {
                    HStack {
                        Text("实时展台预览：\(castSession.connectedDeviceName ?? "手机")")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(greenDeep)
                        Spacer()
                        Button {
                            if let data = castSession.captureLiveFrameData(),
                               let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                                stageCapturedImage(cg, source: "手机实时展台(\(castSession.connectedDeviceName ?? "手机"))")
                            } else {
                                errorHint = "实时画面尚未就绪，请稍候一秒再点定格。"
                            }
                        } label: {
                            Label("定格并采用当前画面", systemImage: "camera.viewfinder")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private var localFileStage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 46))
                .foregroundStyle(greenDeep.opacity(0.8))
            Text("从本机选取一张清晰的默写纸、课本词语表或作业本照片")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink)
            Button {
                pickLocalImageFile()
            } label: {
                Label("选择照片文件…", systemImage: "folder.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(greenDeep, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stagedReviewView(_ cgImage: CGImage) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text(allowROICrop ? "可直接在图上拖框圈选需要识别的词语区域（不框选则识别整页）" : "请确认照片清晰可读")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer()
                if allowROICrop && roiNormRect != nil {
                    Button("清除框选") { roiNormRect = nil }
                        .buttonStyle(.bordered)
                }
            }

            GeometryReader { geo in
                let imgSize = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
                let fitRect = aspectFitRect(imageSize: imgSize, in: geo.size)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.88))

                    Image(decorative: cgImage, scale: 1.0)
                        .resizable()
                        .frame(width: fitRect.width, height: fitRect.height)
                        .position(x: fitRect.midX, y: fitRect.midY)

                    if allowROICrop, let roi = roiNormRect {
                        let rx = fitRect.minX + roi.minX * fitRect.width
                        let ry = fitRect.minY + roi.minY * fitRect.height
                        let rw = roi.width * fitRect.width
                        let rh = roi.height * fitRect.height
                        Rectangle()
                            .fill(Color.yellow.opacity(0.16))
                            .overlay(Rectangle().stroke(Color.yellow, lineWidth: 2.2))
                            .frame(width: max(2, rw), height: max(2, rh))
                            .offset(x: rx, y: ry)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { value in
                            guard allowROICrop, fitRect.width > 10, fitRect.height > 10 else { return }
                            let p1 = CGPoint(
                                x: min(1, max(0, (value.startLocation.x - fitRect.minX) / fitRect.width)),
                                y: min(1, max(0, (value.startLocation.y - fitRect.minY) / fitRect.height))
                            )
                            let p2 = CGPoint(
                                x: min(1, max(0, (value.location.x - fitRect.minX) / fitRect.width)),
                                y: min(1, max(0, (value.location.y - fitRect.minY) / fitRect.height))
                            )
                            roiNormRect = CGRect(
                                x: min(p1.x, p2.x),
                                y: min(p1.y, p2.y),
                                width: abs(p2.x - p1.x),
                                height: abs(p2.y - p1.y)
                            )
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Button("重拍 / 换一张") {
                    stagedImage = nil
                    roiNormRect = nil
                    errorHint = nil
                    if activeTab == .camera { cameraEngine.startIfAuthorized() }
                    if activeTab == .phoneCast { castSession.start() }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    finalizeAndDeliver(cgImage)
                } label: {
                    Text(confirmButtonTitle)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(greenDeep, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func wireCastCallbacks() {
        castSession.onPhotoCaptured = { data, name in
            Task { @MainActor in
                // Do not overwrite an image the user is currently reviewing/cropping
                guard stagedImage == nil else { return }
                if let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                    stageCapturedImage(cg, source: "手机扫码(\(name))")
                } else {
                    errorHint = "收到的手机图片无法解码，请重试。"
                }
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
                if let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: data) {
                    stageCapturedImage(cg, source: "USB 机位(\(name))")
                }
            }
        }
    }

    private func captureFromCamera() {
        errorHint = nil
        // Always capture the full uncropped desk frame here because XiaoyaDeskCaptureSheet renders
        // its own interactive crop stage (never silently applying ExamCrop's persisted UserDefaults ROI).
        switch cameraEngine.captureSnapshot(force: true, applyROI: false) {
        case .captured(let snap):
            stageCapturedImage(snap.image, source: snap.deviceName)
        case .duplicateWarning(let msg):
            errorHint = msg
        case .unavailable(let msg):
            errorHint = msg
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
            errorHint = "无法读取所选图片文件。"
            return
        }
        stageCapturedImage(cg, source: url.lastPathComponent)
    }

    private func stageCapturedImage(_ image: CGImage, source: String) {
        stagedImage = image
        stagedSourceLabel = source
        roiNormRect = nil
        errorHint = nil
        cameraEngine.stop()
        castSession.stop()
    }

    private func finalizeAndDeliver(_ fullImage: CGImage) {
        let finalImage: CGImage
        if allowROICrop, let roi = roiNormRect, roi.width >= 0.04, roi.height >= 0.04 {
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

        // Downscale gently if > 2048px on long edge so VLM upload is crisp & fast (< 2 MB)
        let prepared = downscaleIfNeeded(finalImage, maxLongEdge: 2048)
        guard let jpegData = encodeJPEG(prepared, quality: 0.88) else {
            errorHint = "照片编码失败，请重试。"
            return
        }
        onCaptured(XiaoyaDeskCapturedPhoto(
            image: prepared,
            jpegData: jpegData,
            mimeType: "image/jpeg",
            sourceLabel: stagedSourceLabel
        ))
    }

    private func aspectFitRect(imageSize: CGSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (bounds.width - w) * 0.5, y: (bounds.height - h) * 0.5, width: w, height: h)
    }

    private func downscaleIfNeeded(_ image: CGImage, maxLongEdge: CGFloat) -> CGImage {
        let longEdge = CGFloat(max(image.width, image.height))
        guard longEdge > maxLongEdge else { return image }
        let ratio = maxLongEdge / longEdge
        let targetW = max(1, Int(round(CGFloat(image.width) * ratio)))
        let targetH = max(1, Int(round(CGFloat(image.height) * ratio)))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? image
    }

    private func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
