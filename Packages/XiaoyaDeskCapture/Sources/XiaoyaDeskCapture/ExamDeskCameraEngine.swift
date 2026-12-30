import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import SwiftUI
import Vision

// MARK: - Camera Calibration & Analysis Value Types

/// Per-camera persistent framing calibration (rotation, mirror, working-area ROI crop, and exposure compensation).
/// `roiRect` is normalized (0...1) in top-left origin coordinates of the post-rotation/mirror image.
public struct ExamDeskCameraCalibration: Codable, Sendable, Equatable {
    public static let minExposureEV: Double = -1.2
    public static let maxExposureEV: Double = 1.2

    public var rotationDegrees: Int
    public var isMirrored: Bool
    public var roiRect: CGRect
    public var exposureEV: Double

    public static let `default` = ExamDeskCameraCalibration(
        rotationDegrees: 0,
        isMirrored: false,
        roiRect: CGRect(x: 0, y: 0, width: 1, height: 1),
        exposureEV: 0.0
    )

    public init(
        rotationDegrees: Int = 0,
        isMirrored: Bool = false,
        roiRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        exposureEV: Double = 0.0
    ) {
        self.rotationDegrees = Self.normalizedRotation(rotationDegrees)
        self.isMirrored = isMirrored
        self.roiRect = Self.clampedROI(roiRect)
        self.exposureEV = Self.clampedExposureEV(exposureEV)
    }

    private enum CodingKeys: String, CodingKey {
        case rotationDegrees
        case isMirrored
        case roiRect
        case exposureEV
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rot = try container.decodeIfPresent(Int.self, forKey: .rotationDegrees) ?? 0
        let mirrored = try container.decodeIfPresent(Bool.self, forKey: .isMirrored) ?? false
        let roi = try container.decodeIfPresent(CGRect.self, forKey: .roiRect) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let ev = try container.decodeIfPresent(Double.self, forKey: .exposureEV) ?? 0.0
        self.init(rotationDegrees: rot, isMirrored: mirrored, roiRect: roi, exposureEV: ev)
    }

    public var hasCustomROI: Bool {
        roiRect.minX > 0.005 || roiRect.minY > 0.005 || roiRect.maxX < 0.995 || roiRect.maxY < 0.995
    }

    public var hasCustomExposure: Bool {
        abs(exposureEV) > 0.02
    }

    public mutating func rotateClockwise() {
        rotationDegrees = Self.normalizedRotation(rotationDegrees + 90)
    }

    public mutating func rotateCounterClockwise() {
        rotationDegrees = Self.normalizedRotation(rotationDegrees - 90)
    }

    public mutating func resetROI() {
        roiRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    public mutating func resetExposure() {
        exposureEV = 0.0
    }

    public static func normalizedRotation(_ deg: Int) -> Int {
        let snapped = ((deg % 360) + 360) % 360
        switch snapped {
        case 45..<135: return 90
        case 135..<225: return 180
        case 225..<315: return 270
        default: return 0
        }
    }

    public static func clampedROI(_ rect: CGRect) -> CGRect {
        let minSpan: CGFloat = 0.15
        let x1 = max(0, min(1 - minSpan, rect.minX))
        let y1 = max(0, min(1 - minSpan, rect.minY))
        let x2 = max(x1 + minSpan, min(1, rect.maxX))
        let y2 = max(y1 + minSpan, min(1, rect.maxY))
        return CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
    }

    public static func clampedExposureEV(_ ev: Double) -> Double {
        guard ev.isFinite else { return 0.0 }
        return max(minExposureEV, min(maxExposureEV, ev))
    }

    // MARK: Persistence

    private static let keyPrefix = "xiaoya.examStudio.cameraCalibration.v1."

    public static func load(for deviceId: String, defaults: UserDefaults = .standard) -> ExamDeskCameraCalibration {
        guard !deviceId.isEmpty,
              let data = defaults.data(forKey: keyPrefix + deviceId),
              let decoded = try? JSONDecoder().decode(ExamDeskCameraCalibration.self, from: data) else {
            return .default
        }
        return ExamDeskCameraCalibration(
            rotationDegrees: decoded.rotationDegrees,
            isMirrored: decoded.isMirrored,
            roiRect: decoded.roiRect,
            exposureEV: decoded.exposureEV
        )
    }

    public func save(for deviceId: String, defaults: UserDefaults = .standard) {
        guard !deviceId.isEmpty, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.keyPrefix + deviceId)
    }
}

/// Pure, unit-testable viewport zoom & pan coordinate math shared across desk camera & sheet inspection stages.
public struct ExamDeskCameraViewport: Sendable, Equatable {
    public static let minScale: CGFloat = 1.0
    public static let maxScale: CGFloat = 4.0
    public static let zoomSteps: [CGFloat] = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0]

    public static func clampedScale(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite else { return minScale }
        return max(minScale, min(maxScale, scale))
    }

    public static func stepZoomIn(from scale: CGFloat) -> CGFloat {
        let current = clampedScale(scale)
        return zoomSteps.first(where: { $0 > current + 0.04 }) ?? maxScale
    }

    public static func stepZoomOut(from scale: CGFloat) -> CGFloat {
        let current = clampedScale(scale)
        return zoomSteps.last(where: { $0 < current - 0.04 }) ?? minScale
    }

    public static func zoomPercentageText(for scale: CGFloat) -> String {
        "\(Int((clampedScale(scale) * 100).rounded()))%"
    }

    public static func fittedRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: (containerSize.width - w) / 2,
            y: (containerSize.height - h) / 2,
            width: w,
            height: h
        )
    }

    public static func clampedOffset(
        _ offset: CGSize,
        scale: CGFloat,
        fitted: CGRect,
        containerSize: CGSize
    ) -> CGSize {
        let s = clampedScale(scale)
        guard s > 1.001 else { return .zero }
        let scaledW = fitted.width * s
        let scaledH = fitted.height * s
        let maxX = max(0, (scaledW - containerSize.width) / 2)
        let maxY = max(0, (scaledH - containerSize.height) / 2)
        let dx = offset.width.isFinite ? max(-maxX, min(maxX, offset.width)) : 0
        let dy = offset.height.isFinite ? max(-maxY, min(maxY, offset.height)) : 0
        return CGSize(width: dx, height: dy)
    }

    public static func transformedRect(fitted: CGRect, scale: CGFloat, offset: CGSize) -> CGRect {
        let s = clampedScale(scale)
        let w = fitted.width * s
        let h = fitted.height * s
        return CGRect(
            x: fitted.midX - w / 2 + offset.width,
            y: fitted.midY - h / 2 + offset.height,
            width: w,
            height: h
        )
    }

    public static func normalizedPoint(
        from viewPoint: CGPoint,
        fitted: CGRect,
        scale: CGFloat,
        offset: CGSize
    ) -> CGPoint {
        let rect = transformedRect(fitted: fitted, scale: scale, offset: offset)
        guard rect.width > 0.5, rect.height > 0.5 else {
            return CGPoint(x: 0.5, y: 0.5)
        }
        return CGPoint(
            x: max(0, min(1, (viewPoint.x - rect.minX) / rect.width)),
            y: max(0, min(1, (viewPoint.y - rect.minY) / rect.height))
        )
    }

    public static func screenPoint(
        forNormalized point: CGPoint,
        fitted: CGRect,
        scale: CGFloat,
        offset: CGSize
    ) -> CGPoint {
        let rect = transformedRect(fitted: fitted, scale: scale, offset: offset)
        return CGPoint(
            x: rect.minX + point.x * rect.width,
            y: rect.minY + point.y * rect.height
        )
    }

    public static func screenRect(
        forNormalized norm: CGRect,
        fitted: CGRect,
        scale: CGFloat,
        offset: CGSize
    ) -> CGRect {
        let rect = transformedRect(fitted: fitted, scale: scale, offset: offset)
        return CGRect(
            x: rect.minX + norm.minX * rect.width,
            y: rect.minY + norm.minY * rect.height,
            width: norm.width * rect.width,
            height: norm.height * rect.height
        )
    }
}

/// Normalized quadrilateral (0...1, top-left origin) of a detected exam sheet inside the live preview.
public struct ExamDeskCameraQuad: Sendable, Equatable {
    public let topLeft: CGPoint
    public let topRight: CGPoint
    public let bottomRight: CGPoint
    public let bottomLeft: CGPoint

    public init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public var points: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    /// Approximate normalized area (shoelace formula) to reject tiny noisy false detections.
    public var normalizedArea: CGFloat {
        let pts = points
        var sum: CGFloat = 0
        for i in 0..<pts.count {
            let j = (i + 1) % pts.count
            sum += pts[i].x * pts[j].y - pts[j].x * pts[i].y
        }
        return abs(sum) * 0.5
    }
}

/// Real-time focus / sharpness classification for desk camera preview feedback.
public enum ExamCameraSharpnessLevel: String, Sendable, Equatable {
    case unknown
    case blurry
    case fair
    case sharp

    public var label: String {
        switch self {
        case .unknown: return "检测清晰度…"
        case .blurry: return "画面偏糊 · 请待对焦"
        case .fair: return "可拍摄"
        case .sharp: return "画面清晰"
        }
    }
}

/// Descriptor for an available macOS camera device.
public struct ExamDeskCameraDeviceInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let kindLabel: String
    public let priority: Int

    public init(id: String, name: String, kindLabel: String, priority: Int) {
        self.id = id
        self.name = name
        self.kindLabel = kindLabel
        self.priority = priority
    }
}

/// Result of checking whether a manual trigger is likely an accidental double-press on the exact same sheet.
public enum ExamCameraDuplicateDecision: Sendable, Equatable {
    case proceed
    case likelyDuplicate(hammingDistance: Int)
}

/// Prevents accidental double-triggers on the exact same desk sheet while allowing explicit second-press override.
public struct ExamCameraDuplicateGuard: Sendable {
    public var maxHammingDistance: Int
    public var cooldownSeconds: TimeInterval
    public var overrideWindowSeconds: TimeInterval

    public private(set) var lastCapturedDHash: UInt64?
    public private(set) var lastCapturedAt: Date?
    public private(set) var pendingWarningAt: Date?

    public init(
        maxHammingDistance: Int = 6,
        cooldownSeconds: TimeInterval = 15.0,
        overrideWindowSeconds: TimeInterval = 4.0
    ) {
        self.maxHammingDistance = maxHammingDistance
        self.cooldownSeconds = cooldownSeconds
        self.overrideWindowSeconds = overrideWindowSeconds
    }

    public mutating func evaluate(
        dHash: UInt64?,
        now: Date = Date(),
        force: Bool = false
    ) -> ExamCameraDuplicateDecision {
        guard let dHash else {
            lastCapturedAt = now
            pendingWarningAt = nil
            return .proceed
        }
        if !force,
           let prevHash = lastCapturedDHash,
           let prevAt = lastCapturedAt,
           now.timeIntervalSince(prevAt) <= cooldownSeconds {
            let dist = ExamDeskCameraAnalysis.hammingDistance(dHash, prevHash)
            if dist <= maxHammingDistance {
                if let warnedAt = pendingWarningAt, now.timeIntervalSince(warnedAt) <= overrideWindowSeconds {
                    // Explicit second press within override window -> allow forced re-shoot
                    lastCapturedDHash = dHash
                    lastCapturedAt = now
                    pendingWarningAt = nil
                    return .proceed
                } else {
                    pendingWarningAt = now
                    return .likelyDuplicate(hammingDistance: dist)
                }
            }
        }
        lastCapturedDHash = dHash
        lastCapturedAt = now
        pendingWarningAt = nil
        return .proceed
    }

    public mutating func reset() {
        lastCapturedDHash = nil
        lastCapturedAt = nil
        pendingWarningAt = nil
    }
}

// MARK: - Pure Image Transform & Vision Sharpness / Document Helpers (Unit-Testable)

public enum ExamDeskCameraAnalysis {
    /// 64-bit difference hash (9x8 grayscale) used for duplicate-shot protection without external dependencies.
    public static func computeDHash(for cgImage: CGImage) -> UInt64? {
        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        var hash: UInt64 = 0
        var bit: UInt64 = 1
        for y in 0..<height {
            let row = y * width
            for x in 0..<(width - 1) {
                if pixels[row + x] > pixels[row + x + 1] {
                    hash |= bit
                }
                bit <<= 1
            }
        }
        return hash
    }

    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func decodeUprightCGImage(from data: Data) -> CGImage? {
        guard let ci = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        let extent = ci.extent.integral
        guard extent.width >= 2 && extent.height >= 2 else { return nil }
        return sharedCIContext.createCGImage(ci, from: extent)
    }

    /// Applies rotation (`0/90/180/270`), horizontal mirror, optional ROI crop, and optional max-edge downscale.
    public static func transform(
        cgImage: CGImage,
        calibration: ExamDeskCameraCalibration,
        applyROI: Bool,
        maxLongEdge: CGFloat? = nil
    ) -> CGImage? {
        var ci = CIImage(cgImage: cgImage)

        // Apply rotation & mirror in standard CGImagePropertyOrientation space
        let orientation = cgOrientation(rotationDegrees: calibration.rotationDegrees, mirrored: calibration.isMirrored)
        if orientation != .up {
            ci = ci.oriented(orientation)
            // Normalize origin back to (0, 0)
            let ext = ci.extent
            if ext.origin != .zero {
                ci = ci.transformed(by: CGAffineTransform(translationX: -ext.origin.x, y: -ext.origin.y))
            }
        }

        // Optional normalized ROI crop (top-left origin -> CoreImage bottom-left origin)
        if applyROI && calibration.hasCustomROI {
            let ext = ci.extent
            let roi = ExamDeskCameraCalibration.clampedROI(calibration.roiRect)
            let cropX = ext.origin.x + roi.minX * ext.width
            let cropW = roi.width * ext.width
            let cropH = roi.height * ext.height
            let cropY = ext.origin.y + (1.0 - roi.maxY) * ext.height
            let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH).integral.intersection(ext)
            if cropRect.width >= 16 && cropRect.height >= 16 {
                ci = ci.cropped(to: cropRect)
                ci = ci.transformed(by: CGAffineTransform(translationX: -cropRect.origin.x, y: -cropRect.origin.y))
            }
        }

        // Optional downscale for smooth UI preview rendering
        if let maxEdge = maxLongEdge, maxEdge > 0 {
            let ext = ci.extent
            let longEdge = max(ext.width, ext.height)
            if longEdge > maxEdge {
                let scale = maxEdge / longEdge
                ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
        }

        // Universal GPU exposure / brightness compensation (works on macOS built-in, UVC & Android USB)
        let ev = ExamDeskCameraCalibration.clampedExposureEV(calibration.exposureEV)
        if abs(ev) > 0.01, let filter = CIFilter(name: "CIExposureAdjust") {
            filter.setValue(ci, forKey: kCIInputImageKey)
            filter.setValue(ev, forKey: kCIInputEVKey)
            if let adjusted = filter.outputImage {
                ci = adjusted
            }
        }

        let finalExtent = ci.extent.integral
        guard finalExtent.width >= 2 && finalExtent.height >= 2 else { return nil }
        return sharedCIContext.createCGImage(ci, from: finalExtent)
    }

    private static func cgOrientation(rotationDegrees: Int, mirrored: Bool) -> CGImagePropertyOrientation {
        switch (ExamDeskCameraCalibration.normalizedRotation(rotationDegrees), mirrored) {
        case (0, false): return .up
        case (0, true): return .upMirrored
        case (90, false): return .right
        case (90, true): return .rightMirrored
        case (180, false): return .down
        case (180, true): return .downMirrored
        case (270, false): return .left
        case (270, true): return .leftMirrored
        default: return .up
        }
    }

    /// Computes a fast, scale-normalized 2D Laplacian variance sharpness score on a grayscale downsample.
    /// Higher score = crisper printed text / edges; blurry out-of-focus paper scores low (< 120).
    public static func computeSharpnessScore(for image: CGImage, roi: CGRect? = nil) -> Double {
        let source: CGImage
        if let roi, ExamDeskCameraCalibration.clampedROI(roi) != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let r = ExamDeskCameraCalibration.clampedROI(roi)
            let cropRect = CGRect(
                x: r.minX * CGFloat(image.width),
                y: r.minY * CGFloat(image.height),
                width: r.width * CGFloat(image.width),
                height: r.height * CGFloat(image.height)
            ).integral
            source = image.cropping(to: cropRect) ?? image
        } else {
            source = image
        }

        let targetW = 160
        let aspect = Double(source.height) / max(1.0, Double(source.width))
        let targetH = max(48, min(160, Int((Double(targetW) * aspect).rounded())))

        var pixels = [UInt8](repeating: 0, count: targetW * targetH)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: targetW,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        ctx.interpolationQuality = .low
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))

        // 4-neighbor discrete Laplacian variance: L(x,y) = -4*I + top + bottom + left + right
        var sum: Double = 0
        var sumSq: Double = 0
        var count: Int = 0
        for y in 1..<(targetH - 1) {
            let row = y * targetW
            for x in 1..<(targetW - 1) {
                let c = Int(pixels[row + x])
                let lap = Int(pixels[row - targetW + x])
                    + Int(pixels[row + targetW + x])
                    + Int(pixels[row + x - 1])
                    + Int(pixels[row + x + 1])
                    - 4 * c
                let v = Double(lap)
                sum += v
                sumSq += v * v
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / Double(count)
        return max(0, (sumSq / Double(count)) - mean * mean)
    }

    public static func classifySharpness(score: Double) -> ExamCameraSharpnessLevel {
        if score <= 0 { return .unknown }
        if score < 85 { return .blurry }
        if score < 210 { return .fair }
        return .sharp
    }

    /// Runs lightweight Vision document boundary detection inside the normalized ROI (returned in full-frame top-left coords).
    public static func detectDocumentQuad(in image: CGImage, roi: CGRect) -> ExamDeskCameraQuad? {
        let clampedROI = ExamDeskCameraCalibration.clampedROI(roi)
        // Vision regionOfInterest uses bottom-left origin
        let visionROI = CGRect(
            x: clampedROI.minX,
            y: 1.0 - clampedROI.maxY,
            width: clampedROI.width,
            height: clampedROI.height
        )

        let segRequest = VNDetectDocumentSegmentationRequest()
        segRequest.regionOfInterest = visionROI
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([segRequest])
            if let obs = segRequest.results?.first {
                let quad = quadFromObservation(obs)
                if quad.normalizedArea >= 0.08 {
                    return quad
                }
            }
        } catch {
            // Fall through to lightweight rectangle detector
        }

        let rectRequest = VNDetectRectanglesRequest()
        rectRequest.regionOfInterest = visionROI
        rectRequest.maximumObservations = 1
        rectRequest.minimumConfidence = 0.55
        rectRequest.minimumSize = 0.22
        rectRequest.minimumAspectRatio = 0.45
        rectRequest.maximumAspectRatio = 1.0
        do {
            try handler.perform([rectRequest])
            if let obs = rectRequest.results?.first {
                let quad = quadFromObservation(obs)
                if quad.normalizedArea >= 0.08 {
                    return quad
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    private static func quadFromObservation(_ obs: VNRectangleObservation) -> ExamDeskCameraQuad {
        func flip(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: max(0, min(1, pt.x)), y: max(0, min(1, 1.0 - pt.y)))
        }
        return ExamDeskCameraQuad(
            topLeft: flip(obs.topLeft),
            topRight: flip(obs.topRight),
            bottomRight: flip(obs.bottomRight),
            bottomLeft: flip(obs.bottomLeft)
        )
    }
}

// MARK: - Captured Snapshot Payload

public struct ExamDeskCapturedSnapshot: Sendable {
    public let image: CGImage
    public let jpegData: Data
    public let capturedAt: Date
    public let sharpnessLevel: ExamCameraSharpnessLevel
    public let deviceName: String
}

// MARK: - Live AVFoundation Desk Camera Engine

@MainActor
public final class ExamDeskCameraEngine: ObservableObject {
    public static let usbAndroidDeviceId = "xiaoya.virtual.android-usb-desk"

    @Published public private(set) var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published public private(set) var devices: [ExamDeskCameraDeviceInfo] = []
    @Published public var selectedDeviceId: String?
    @Published public var calibration: ExamDeskCameraCalibration = .default
    @Published public private(set) var previewImage: CGImage?
    @Published public private(set) var detectedQuad: ExamDeskCameraQuad?
    @Published public private(set) var sharpnessLevel: ExamCameraSharpnessLevel = .unknown
    @Published public private(set) var sharpnessScore: Double = 0
    @Published public private(set) var resolutionLabel: String = ""
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var isUsingUSBAndroidDesk: Bool = false
    @Published public private(set) var isWaitingForRemoteShutter: Bool = false
    @Published public private(set) var isFrozen: Bool = false
    @Published public private(set) var isRefocusing: Bool = false
    @Published public private(set) var statusMessage: String = "准备连接摄像头…"
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var duplicateWarningMessage: String?
    @Published public private(set) var shutterFlashActive: Bool = false

    private static let lastCameraDefaultsKey = "xiaoya.examStudio.lastCameraId.v1"

    // A connected camera or an authorization grant is not a request to start it.
    // Unstarted studios may receive a USB sender before the local camera is requested.
    private enum CaptureIntent: Equatable {
        case idle, requested(UUID), paused
    }
    private var captureIntent = CaptureIntent.idle
    private var wantsLocalCamera: Bool {
        if case .requested = captureIntent { return true }
        return false
    }

    private let bridge = CaptureBridge()
    private let usbFrameQueue = DispatchQueue(label: "cn.pang.xiaoya.exam-studio.usb-frame", qos: .userInitiated)
    private let usbAnalysisQueue = DispatchQueue(label: "cn.pang.xiaoya.exam-studio.usb-vision", qos: .utility)
    private var latestUSBAndroidRawImage: CGImage?
    private var frozenRawImage: CGImage?
    private var usbAndroidDeviceInfo: ExamDeskCameraDeviceInfo?
    private var lastUSBFrameAt: Date?
    private var usbWatchdogTask: Task<Void, Never>?
    private var refocusFeedbackTask: Task<Void, Never>?
    private var deviceDiscoveryTask: Task<Void, Never>?
    private var isProcessingUSBFrame: Bool = false
    private var lastUSBAnalysisTime: CFTimeInterval = 0
    private var isAnalyzingUSB: Bool = false
    private var duplicateGuard = ExamCameraDuplicateGuard()
    private nonisolated(unsafe) var hotPlugObservers: [NSObjectProtocol] = []
    private var shutterSound: NSSound?

    public init() {
        installHotPlugObservers()
    }

    deinit {
        for token in hotPlugObservers {
            NotificationCenter.default.removeObserver(token)
        }
        bridge.stopSession()
    }

    // MARK: - Lifecycle & Permissions

    public func startIfAuthorized() {
        let request = CaptureIntent.requested(UUID())
        captureIntent = request
        isProcessingUSBFrame = false
        isAnalyzingUSB = false
        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch authorizationStatus {
        case .authorized:
            statusMessage = "正在检测摄像头…"
            refreshDevicesAsync(autoSelectIfNeeded: true) { [weak self] in
                self?.startCurrentDevice()
            }
        case .notDetermined:
            statusMessage = "正在请求摄像头访问权限…"
            Task { @MainActor [weak self] in
                guard self?.captureIntent == request else { return }
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                guard let self, self.captureIntent == request else { return }
                self.authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
                if granted {
                    self.refreshDevicesAsync(autoSelectIfNeeded: true) { [weak self] in
                        self?.startCurrentDevice()
                    }
                } else {
                    self.errorMessage = "未授予摄像头权限，请在「系统设置 → 隐私与安全性 → 摄像头」中允许访问。"
                    self.statusMessage = "未授权摄像头"
                }
            }
        case .denied, .restricted:
            errorMessage = "摄像头权限被拒绝，请在「系统设置 → 隐私与安全性 → 摄像头」中开启，或使用手机扫码 / 拖入照片。"
            statusMessage = "无摄像头权限"
        @unknown default:
            break
        }
    }

    public func stop() {
        captureIntent = .paused
        deviceDiscoveryTask?.cancel()
        deviceDiscoveryTask = nil
        usbWatchdogTask?.cancel()
        usbWatchdogTask = nil
        refocusFeedbackTask?.cancel()
        refocusFeedbackTask = nil
        isFrozen = false
        isRefocusing = false
        frozenRawImage = nil
        latestUSBAndroidRawImage = nil
        isUsingUSBAndroidDesk = false
        isWaitingForRemoteShutter = false
        isProcessingUSBFrame = false
        isAnalyzingUSB = false
        lastUSBFrameAt = nil
        usbAndroidDeviceInfo = nil
        devices.removeAll { $0.id == Self.usbAndroidDeviceId }
        if selectedDeviceId == Self.usbAndroidDeviceId { selectedDeviceId = nil }
        previewImage = nil
        detectedQuad = nil
        resolutionLabel = ""
        bridge.clearLatestRawImage()
        bridge.stopSession()
        isRunning = false
        statusMessage = "摄像头已暂停"
    }

    public func refreshDevices(autoSelectIfNeeded: Bool = false) {
        let mapped = Self.discoverVideoDeviceInfos()
        applyDiscoveredDevices(mapped, autoSelectIfNeeded: autoSelectIfNeeded)
    }

    public func refreshDevicesAsync(
        autoSelectIfNeeded: Bool = false,
        onComplete: (@MainActor () -> Void)? = nil
    ) {
        deviceDiscoveryTask?.cancel()
        deviceDiscoveryTask = Task.detached(priority: .userInitiated) {
            let mapped = Self.discoverVideoDeviceInfos()
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.applyDiscoveredDevices(mapped, autoSelectIfNeeded: autoSelectIfNeeded)
                onComplete?()
            }
        }
    }

    private func applyDiscoveredDevices(_ discovered: [ExamDeskCameraDeviceInfo], autoSelectIfNeeded: Bool) {
        var mapped = discovered
        if let usbDev = usbAndroidDeviceInfo {
            mapped.append(usbDev)
        }
        mapped.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        devices = mapped
        guard captureIntent != .paused else { return }

        guard !mapped.isEmpty else {
            isRunning = false
            selectedDeviceId = nil
            statusMessage = "未检测到摄像头（可插 USB 摄像头 / 连接 Android USB 机位 / 手机扫码）"
            return
        }

        if let current = selectedDeviceId, mapped.contains(where: { $0.id == current }) {
            return
        }

        if autoSelectIfNeeded {
            let savedId = UserDefaults.standard.string(forKey: Self.lastCameraDefaultsKey)
            if let savedId, mapped.contains(where: { $0.id == savedId }) {
                selectDevice(id: savedId, restartIfRunning: isRunning)
            } else if let best = mapped.first {
                selectDevice(id: best.id, restartIfRunning: isRunning)
            }
        }
    }

    public func selectDevice(id: String, restartIfRunning: Bool = true) {
        guard selectedDeviceId != id || !isRunning else { return }
        selectedDeviceId = id
        calibration = ExamDeskCameraCalibration.load(for: id)
        bridge.updateCalibration(calibration)
        duplicateGuard.reset()
        duplicateWarningMessage = nil
        isFrozen = false
        frozenRawImage = nil

        if id == Self.usbAndroidDeviceId {
            bridge.stopSession()
            isUsingUSBAndroidDesk = true
            isRunning = (latestUSBAndroidRawImage != nil)
            errorMessage = nil
            if let raw = latestUSBAndroidRawImage {
                previewImage = ExamDeskCameraAnalysis.transform(cgImage: raw, calibration: calibration, applyROI: false, maxLongEdge: 1280)
            }
            return
        }

        isUsingUSBAndroidDesk = false
        UserDefaults.standard.set(id, forKey: Self.lastCameraDefaultsKey)
        if restartIfRunning && wantsLocalCamera && authorizationStatus == .authorized {
            startCurrentDevice()
        }
    }

    // MARK: - Android USB Desk Camera Feed (via `adb reverse` + `/desk`)

    /// Ingests live preview frames from a connected Android USB `/desk` camera into the unified stage pipeline.
    /// Heavy CoreImage rotation/downscale runs off the main thread with backpressure dropping so UI stays 120fps.
    public func receiveUSBAndroidLiveFrame(_ cgImage: CGImage, deviceName: String, resolution: String, now: Date = Date()) {
        let request = captureIntent
        guard request != .paused else { return }
        let wasConnected = (usbAndroidDeviceInfo != nil)
        let devInfo = ExamDeskCameraDeviceInfo(
            id: Self.usbAndroidDeviceId,
            name: deviceName,
            kindLabel: "Android USB",
            priority: -1
        )
        usbAndroidDeviceInfo = devInfo
        latestUSBAndroidRawImage = cgImage
        lastUSBFrameAt = now
        startUSBWatchdogIfNeeded()

        if !wasConnected {
            refreshDevices(autoSelectIfNeeded: false)
            selectDevice(id: Self.usbAndroidDeviceId, restartIfRunning: false)
        }

        guard selectedDeviceId == Self.usbAndroidDeviceId else { return }

        isUsingUSBAndroidDesk = true
        isRunning = true
        errorMessage = nil
        if !resolution.isEmpty {
            resolutionLabel = resolution
        }
        statusMessage = isFrozen ? "\(deviceName) · 画面已定格" : "\(deviceName) · USB 直连就绪"

        // Keep USB heartbeat alive above, but do not overwrite the frozen preview frame.
        guard !isFrozen else { return }

        // Drop frame cleanly if previous background transform is still finishing (backpressure)
        guard !isProcessingUSBFrame else { return }
        isProcessingUSBFrame = true
        let cal = calibration
        let nowMedia = CACurrentMediaTime()
        let shouldAnalyze = !isAnalyzingUSB && (nowMedia - lastUSBAnalysisTime) >= 0.32
        if shouldAnalyze {
            lastUSBAnalysisTime = nowMedia
            isAnalyzingUSB = true
        }

        usbFrameQueue.async { [weak self] in
            let transformed = ExamDeskCameraAnalysis.transform(
                cgImage: cgImage,
                calibration: cal,
                applyROI: false,
                maxLongEdge: 1280
            )
            Task { @MainActor [weak self] in
                guard let self, self.captureIntent == request else { return }
                self.isProcessingUSBFrame = false
                guard self.isUsingUSBAndroidDesk, !self.isFrozen, let transformed else {
                    if shouldAnalyze { self.isAnalyzingUSB = false }
                    return
                }
                self.previewImage = transformed
                if shouldAnalyze {
                    let roi = cal.roiRect
                    self.usbAnalysisQueue.async { [weak self] in
                        let quad = ExamDeskCameraAnalysis.detectDocumentQuad(in: transformed, roi: roi)
                        let score = ExamDeskCameraAnalysis.computeSharpnessScore(for: transformed, roi: roi)
                        let level = ExamDeskCameraAnalysis.classifySharpness(score: score)
                        Task { @MainActor [weak self] in
                            guard let self, self.captureIntent == request else { return }
                            self.isAnalyzingUSB = false
                            guard self.isUsingUSBAndroidDesk, !self.isFrozen else { return }
                            self.detectedQuad = quad
                            self.sharpnessScore = score
                            self.sharpnessLevel = level
                        }
                    }
                }
            }
        }
    }

    /// Checks whether the USB Android video feed has gone silent (e.g. cable unplugged without `pagehide`).
    /// Returns `true` if a stale feed was detected and disconnected.
    @discardableResult
    public func checkUSBHeartbeat(now: Date = Date(), timeoutSeconds: TimeInterval = 5.5) -> Bool {
        guard isUsingUSBAndroidDesk, !isWaitingForRemoteShutter, let last = lastUSBFrameAt else {
            return false
        }
        if now.timeIntervalSince(last) >= timeoutSeconds {
            disconnectUSBAndroidDesk(reason: "Android USB 画面信号中断，请检查数据线或重新连接")
            return true
        }
        return false
    }

    private func startUSBWatchdogIfNeeded() {
        guard usbWatchdogTask == nil else { return }
        usbWatchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, let self, self.usbAndroidDeviceInfo != nil else { return }
                _ = self.checkUSBHeartbeat()
            }
        }
    }

    public func disconnectUSBAndroidDesk(reason: String = "Android USB 机位已断开") {
        usbWatchdogTask?.cancel()
        usbWatchdogTask = nil
        usbAndroidDeviceInfo = nil
        latestUSBAndroidRawImage = nil
        lastUSBFrameAt = nil
        isProcessingUSBFrame = false
        isWaitingForRemoteShutter = false
        isFrozen = false
        frozenRawImage = nil
        let wasActive = isUsingUSBAndroidDesk
        isUsingUSBAndroidDesk = false
        refreshDevices(autoSelectIfNeeded: false)
        if wasActive {
            if let fallback = devices.first {
                isRunning = false
                selectDevice(id: fallback.id, restartIfRunning: wantsLocalCamera)
            } else {
                isRunning = false
                previewImage = nil
                detectedQuad = nil
                statusMessage = reason
            }
        }
    }

    public func setWaitingForRemoteShutter(_ waiting: Bool) {
        isWaitingForRemoteShutter = waiting
    }

    /// Processes a full-resolution JPEG returned by the Android USB `/desk` camera after remote shutter,
    /// applying EXIF orientation + calibrated rotation/mirror/ROI + duplicate-press protection + shutter feedback.
    public func processUSBAndroidHighResCapture(
        jpegData: Data,
        deviceName: String,
        force: Bool = false
    ) -> CaptureOutcome {
        isWaitingForRemoteShutter = false
        guard captureIntent != .paused else { return .unavailable("摄像头已暂停") }
        guard let uprightImage = Self.decodeUprightCGImage(from: jpegData) else {
            return .unavailable("无法解码手机传回的高清图片，请重试。")
        }
        return finalizeCapturedRawImage(uprightImage, deviceName: deviceName, force: force)
    }

    /// Fallback capture using the latest USB preview frame (or frozen frame) if the remote shutter timed out or is frozen.
    public func captureLatestUSBPreviewFallback(force: Bool = false, applyROI: Bool = true) -> CaptureOutcome {
        isWaitingForRemoteShutter = false
        guard let raw = (isFrozen ? frozenRawImage : nil) ?? latestUSBAndroidRawImage else {
            return .unavailable("当前尚未收到 Android USB 摄像头画面。")
        }
        let devName = usbAndroidDeviceInfo?.name ?? "Android USB 机位"
        return finalizeCapturedRawImage(raw, deviceName: devName, force: force, applyROI: applyROI)
    }

    // MARK: - Freeze, Exposure & Refocus Controls

    public func toggleFreeze() {
        setFrozen(!isFrozen)
    }

    public func setFrozen(_ frozen: Bool) {
        if frozen {
            guard !isFrozen else { return }
            guard let raw = isUsingUSBAndroidDesk ? latestUSBAndroidRawImage : bridge.latestRawCGImage() else {
                return
            }
            frozenRawImage = raw
            isFrozen = true
            previewImage = ExamDeskCameraAnalysis.transform(
                cgImage: raw,
                calibration: calibration,
                applyROI: false,
                maxLongEdge: 1280
            ) ?? previewImage
        } else {
            guard isFrozen else { return }
            isFrozen = false
            frozenRawImage = nil
            if isUsingUSBAndroidDesk, let raw = latestUSBAndroidRawImage {
                previewImage = ExamDeskCameraAnalysis.transform(
                    cgImage: raw,
                    calibration: calibration,
                    applyROI: false,
                    maxLongEdge: 1280
                )
            } else if !isUsingUSBAndroidDesk, let raw = bridge.latestRawCGImage() {
                previewImage = ExamDeskCameraAnalysis.transform(
                    cgImage: raw,
                    calibration: calibration,
                    applyROI: false,
                    maxLongEdge: 1280
                )
            }
        }
    }

    public func updateExposureEV(_ ev: Double) {
        calibration.exposureEV = ExamDeskCameraCalibration.clampedExposureEV(ev)
        persistCalibration()
    }

    public func resetExposureEV() {
        calibration.resetExposure()
        persistCalibration()
    }

    /// Triggers a single auto-focus + auto-exposure pulse on local AVFoundation cameras (and visual refocus pulse).
    /// `normalizedPoint` is in post-calibration preview coordinates (`0...1`, top-left origin); nil focuses center.
    public func triggerRefocus(at normalizedPoint: CGPoint? = nil) {
        isRefocusing = true
        refocusFeedbackTask?.cancel()
        refocusFeedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 850_000_000)
            guard !Task.isCancelled else { return }
            self?.isRefocusing = false
        }
        guard !isUsingUSBAndroidDesk else { return }
        let sensorPoint = normalizedPoint.map { Self.inverseCalibratedPoint($0, calibration: calibration) }
            ?? CGPoint(x: 0.5, y: 0.5)
        bridge.triggerRefocus(at: sensorPoint)
    }

    /// Maps a normalized preview point (post-rotation & mirror, top-left origin) back to raw sensor coordinates (`0...1`).
    /// Exact mathematical inverse of all 8 `CGImagePropertyOrientation` mappings used by `cgOrientation(rotationDegrees:mirrored:)`.
    public nonisolated static func inverseCalibratedPoint(_ point: CGPoint, calibration: ExamDeskCameraCalibration) -> CGPoint {
        let dx = max(0, min(1, point.x))
        let dy = max(0, min(1, point.y))
        switch (ExamDeskCameraCalibration.normalizedRotation(calibration.rotationDegrees), calibration.isMirrored) {
        case (0, false):   return CGPoint(x: dx, y: dy)
        case (0, true):    return CGPoint(x: 1.0 - dx, y: dy)
        case (90, false):  return CGPoint(x: dy, y: 1.0 - dx)
        case (90, true):   return CGPoint(x: 1.0 - dy, y: 1.0 - dx)
        case (180, false): return CGPoint(x: 1.0 - dx, y: 1.0 - dy)
        case (180, true):  return CGPoint(x: dx, y: 1.0 - dy)
        case (270, false): return CGPoint(x: 1.0 - dy, y: dx)
        case (270, true):  return CGPoint(x: dy, y: dx)
        default:           return CGPoint(x: dx, y: dy)
        }
    }

    // MARK: - Calibration Controls (Persisted per Device)

    public func rotateClockwise() {
        calibration.rotateClockwise()
        persistCalibration()
    }

    public func rotateCounterClockwise() {
        calibration.rotateCounterClockwise()
        persistCalibration()
    }

    public func toggleMirror() {
        calibration.isMirrored.toggle()
        persistCalibration()
    }

    public func updateROI(_ rect: CGRect) {
        calibration.roiRect = ExamDeskCameraCalibration.clampedROI(rect)
        persistCalibration()
    }

    public func resetROI() {
        calibration.resetROI()
        persistCalibration()
    }

    private func persistCalibration() {
        bridge.updateCalibration(calibration)
        if let id = selectedDeviceId {
            calibration.save(for: id)
        }
        if isFrozen, let frozen = frozenRawImage {
            previewImage = ExamDeskCameraAnalysis.transform(
                cgImage: frozen,
                calibration: calibration,
                applyROI: false,
                maxLongEdge: 1280
            )
        } else if isUsingUSBAndroidDesk, let raw = latestUSBAndroidRawImage {
            previewImage = ExamDeskCameraAnalysis.transform(
                cgImage: raw,
                calibration: calibration,
                applyROI: false,
                maxLongEdge: 1280
            )
        } else if !isUsingUSBAndroidDesk, let raw = bridge.latestRawCGImage() {
            previewImage = ExamDeskCameraAnalysis.transform(
                cgImage: raw,
                calibration: calibration,
                applyROI: false,
                maxLongEdge: 1280
            )
        }
    }

    // MARK: - Snapshot Capture (Manual / Shutter / Foot Pedal)

    public enum CaptureOutcome: Sendable {
        case captured(ExamDeskCapturedSnapshot)
        case duplicateWarning(String)
        case unavailable(String)
    }

    public func captureSnapshot(force: Bool = false, applyROI: Bool = true) -> CaptureOutcome {
        guard captureIntent != .paused else { return .unavailable("摄像头已暂停") }
        if isFrozen, let frozen = frozenRawImage {
            let deviceName = devices.first(where: { $0.id == selectedDeviceId })?.name ?? "工作台摄像头"
            return finalizeCapturedRawImage(frozen, deviceName: deviceName, force: force, applyROI: applyROI)
        }
        if isUsingUSBAndroidDesk {
            return captureLatestUSBPreviewFallback(force: force, applyROI: applyROI)
        }
        guard let rawImage = bridge.latestRawCGImage() else {
            return .unavailable("当前尚未收到摄像头画面，请稍候再试。")
        }
        let deviceName = devices.first(where: { $0.id == selectedDeviceId })?.name ?? "工作台摄像头"
        return finalizeCapturedRawImage(rawImage, deviceName: deviceName, force: force, applyROI: applyROI)
    }

    private func finalizeCapturedRawImage(
        _ rawImage: CGImage,
        deviceName: String,
        force: Bool,
        applyROI: Bool = true
    ) -> CaptureOutcome {
        guard let cropped = ExamDeskCameraAnalysis.transform(
            cgImage: rawImage,
            calibration: calibration,
            applyROI: applyROI,
            maxLongEdge: nil
        ) else {
            return .unavailable("画面裁剪失败，请重置工作区框后重试。")
        }

        let dHash = ExamDeskCameraAnalysis.computeDHash(for: cropped)
        switch duplicateGuard.evaluate(dHash: dHash, force: force) {
        case .likelyDuplicate:
            let msg = "与刚拍的上一页画面几乎相同 · 再按一次空格可强制重拍"
            duplicateWarningMessage = msg
            NSSound.beep()
            return .duplicateWarning(msg)
        case .proceed:
            duplicateWarningMessage = nil
        }

        guard let jpegData = Self.encodeJPEG(cropped, quality: 0.92) else {
            return .unavailable("图片编码失败，请重试。")
        }

        triggerShutterFeedback()
        let snap = ExamDeskCapturedSnapshot(
            image: cropped,
            jpegData: jpegData,
            capturedAt: Date(),
            sharpnessLevel: sharpnessLevel,
            deviceName: deviceName
        )
        return .captured(snap)
    }

    private static func decodeUprightCGImage(from data: Data) -> CGImage? {
        ExamDeskCameraAnalysis.decodeUprightCGImage(from: data)
    }

    /// Returns the latest full-resolution upright frame matching the live preview coordinate space
    /// (rotation + mirror + exposure applied, without ROI crop so normalized stage selections align 1:1).
    public func latestUprightFrameForCompanion() -> CGImage? {
        let raw: CGImage? = (isFrozen ? frozenRawImage : nil)
            ?? (isUsingUSBAndroidDesk ? latestUSBAndroidRawImage : bridge.latestRawCGImage())
        guard let raw else { return previewImage }
        return ExamDeskCameraAnalysis.transform(
            cgImage: raw,
            calibration: calibration,
            applyROI: false,
            maxLongEdge: nil
        ) ?? previewImage
    }

    public func clearDuplicateWarning() {
        duplicateWarningMessage = nil
    }

    // MARK: - Private Session Plumbing

    private func startCurrentDevice() {
        guard wantsLocalCamera, authorizationStatus == .authorized, !isUsingUSBAndroidDesk else { return }
        let request = captureIntent
        guard let id = selectedDeviceId ?? devices.first?.id else {
            errorMessage = nil
            statusMessage = "未检测到可用摄像头"
            return
        }
        if selectedDeviceId != id {
            selectedDeviceId = id
            calibration = ExamDeskCameraCalibration.load(for: id)
        }
        errorMessage = nil
        statusMessage = "正在启动摄像头…"
        bridge.updateCalibration(calibration)

        bridge.onPreviewFrame = { [weak self] frame in
            Task { @MainActor [weak self] in
                guard let self, self.captureIntent == request, self.selectedDeviceId == id,
                      !self.isUsingUSBAndroidDesk, !self.isFrozen else { return }
                self.previewImage = frame.previewImage
                if let res = frame.resolutionLabel {
                    self.resolutionLabel = res
                }
                if !self.isRunning {
                    self.isRunning = true
                    let devName = self.devices.first(where: { $0.id == self.selectedDeviceId })?.name ?? "摄像头"
                    self.statusMessage = "\(devName) · 就绪"
                }
            }
        }

        bridge.onAnalysisUpdate = { [weak self] quad, score, level in
            Task { @MainActor [weak self] in
                guard let self, self.captureIntent == request, self.selectedDeviceId == id,
                      !self.isUsingUSBAndroidDesk, !self.isFrozen else { return }
                self.detectedQuad = quad
                self.sharpnessScore = score
                self.sharpnessLevel = level
            }
        }

        bridge.onError = { [weak self] msg in
            Task { @MainActor [weak self] in
                guard let self, self.captureIntent == request, self.selectedDeviceId == id,
                      !self.isUsingUSBAndroidDesk else { return }
                self.errorMessage = msg
                self.isRunning = false
                self.statusMessage = "摄像头异常"
            }
        }

        bridge.startSession(deviceId: id)
    }

    private func installHotPlugObservers() {
        let nc = NotificationCenter.default
        let connected = nc.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let hadExternal = self.devices.contains(where: { $0.priority == 0 })
                self.refreshDevicesAsync(autoSelectIfNeeded: true) { [weak self] in
                    guard let self, self.wantsLocalCamera, !self.isUsingUSBAndroidDesk else { return }
                    if !hadExternal, let newExternal = self.devices.first(where: { $0.priority == 0 }) {
                        self.selectDevice(id: newExternal.id)
                    } else if !self.isRunning {
                        self.startCurrentDevice()
                    }
                }
            }
        }
        let disconnected = nc.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshDevicesAsync(autoSelectIfNeeded: true) { [weak self] in
                    guard let self else { return }
                    if self.wantsLocalCamera, !self.isRunning, self.selectedDeviceId != nil {
                        self.startCurrentDevice()
                    }
                }
            }
        }
        hotPlugObservers = [connected, disconnected]
    }

    private func prepareShutterSound() {
        let sysShutter = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/photoShutter.aif")
        if FileManager.default.fileExists(atPath: sysShutter.path),
           let sound = NSSound(contentsOf: sysShutter, byReference: true) {
            shutterSound = sound
        } else {
            shutterSound = NSSound(named: NSSound.Name("Pop"))
        }
    }

    private func triggerShutterFeedback() {
        if shutterSound == nil {
            prepareShutterSound()
        }
        shutterSound?.stop()
        shutterSound?.play()
        shutterFlashActive = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            self?.shutterFlashActive = false
        }
    }

    private nonisolated static func discoverVideoDeviceInfos() -> [ExamDeskCameraDeviceInfo] {
        var types: [AVCaptureDevice.DeviceType] = [.external, .builtInWideAngleCamera]
        if #available(macOS 14.0, *) {
            types.append(.continuityCamera)
        }
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        return session.devices.map { dev in
            let (kindLabel, priority) = classifyDevice(dev)
            return ExamDeskCameraDeviceInfo(
                id: dev.uniqueID,
                name: dev.localizedName,
                kindLabel: kindLabel,
                priority: priority
            )
        }
    }

    private nonisolated static func classifyDevice(_ device: AVCaptureDevice) -> (label: String, priority: Int) {
        if #available(macOS 14.0, *), device.deviceType == .continuityCamera {
            return ("连续互通", 1)
        }
        if device.deviceType == .external {
            return ("外接机位", 0)
        }
        return ("内置镜头", 2)
    }

    private static func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}

// MARK: - Background AVFoundation Session & Frame Processor

private struct PreviewFramePacket: @unchecked Sendable {
    let previewImage: CGImage
    let resolutionLabel: String?
}

private final class CaptureBridge: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let sessionQueue = DispatchQueue(label: "cn.pang.xiaoya.exam-studio.camera-session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "cn.pang.xiaoya.exam-studio.camera-video", qos: .userInitiated)
    private let analysisQueue = DispatchQueue(label: "cn.pang.xiaoya.exam-studio.camera-vision", qos: .utility)

    private let session = AVCaptureSession()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let stateLock = NSLock()

    private var calibration: ExamDeskCameraCalibration = .default
    private var latestRawImage: CGImage?
    private var lastPreviewDispatchTime: CFTimeInterval = 0
    private var lastAnalysisDispatchTime: CFTimeInterval = 0
    private var isAnalyzing: Bool = false
    private var currentResolutionLabel: String?

    var onPreviewFrame: (@Sendable (PreviewFramePacket) -> Void)?
    var onAnalysisUpdate: (@Sendable (ExamDeskCameraQuad?, Double, ExamCameraSharpnessLevel) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    func updateCalibration(_ cal: ExamDeskCameraCalibration) {
        stateLock.lock()
        calibration = cal
        stateLock.unlock()
    }

    func latestRawCGImage() -> CGImage? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return latestRawImage
    }

    func startSession(deviceId: String) {
        sessionQueue.async { [weak self] in
            self?.configureAndRun(deviceId: deviceId)
        }
    }

    func clearLatestRawImage() {
        stateLock.lock()
        latestRawImage = nil
        stateLock.unlock()
    }

    func stopSession() {
        let captureSession = self.session
        sessionQueue.async {
            if captureSession.isRunning {
                captureSession.stopRunning()
            }
        }
    }

    func triggerRefocus(at point: CGPoint) {
        let clamped = CGPoint(
            x: max(0.05, min(0.95, point.x)),
            y: max(0.05, min(0.95, point.y))
        )
        sessionQueue.async { [weak self] in
            guard let self,
                  let input = self.session.inputs.first as? AVCaptureDeviceInput else {
                return
            }
            let device = input.device
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = clamped
                }
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                } else if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = clamped
                }
                if device.isExposureModeSupported(.autoExpose) {
                    device.exposureMode = .autoExpose
                } else if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {
                return
            }

            // Re-enable continuous tracking shortly after the single refocus pulse finishes.
            self.sessionQueue.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                guard let self,
                      let currentInput = self.session.inputs.first as? AVCaptureDeviceInput else {
                    return
                }
                let dev = currentInput.device
                do {
                    try dev.lockForConfiguration()
                    if dev.isFocusModeSupported(.continuousAutoFocus) {
                        dev.focusMode = .continuousAutoFocus
                    }
                    if dev.isExposureModeSupported(.continuousAutoExposure) {
                        dev.exposureMode = .continuousAutoExposure
                    }
                    dev.unlockForConfiguration()
                } catch {
                    // Best-effort restore
                }
            }
        }
    }

    private func configureAndRun(deviceId: String) {
        if session.isRunning {
            session.stopRunning()
        }

        guard let device = AVCaptureDevice(uniqueID: deviceId) else {
            onError?("找不到指定摄像头设备，请检查连接后刷新。")
            return
        }

        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }

        session.sessionPreset = .high

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                onError?("无法加载摄像头输入流。")
                return
            }
            session.addInput(input)

            // Prefer highest crisp stills/document format up to 4K (avoid exotic >16MP raw modes that stall UVC)
            if let bestFormat = Self.selectBestDocumentFormat(for: device) {
                try device.lockForConfiguration()
                device.activeFormat = bestFormat
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
                let dims = CMVideoFormatDescriptionGetDimensions(bestFormat.formatDescription)
                stateLock.lock()
                currentResolutionLabel = "\(dims.width)×\(dims.height)"
                stateLock.unlock()
            } else {
                let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                stateLock.lock()
                currentResolutionLabel = "\(dims.width)×\(dims.height)"
                stateLock.unlock()
            }

            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            output.setSampleBufferDelegate(self, queue: videoQueue)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                onError?("无法创建摄像头视频输出。")
                return
            }
            session.addOutput(output)
            session.commitConfiguration()
            session.startRunning()
        } catch {
            session.commitConfiguration()
            onError?("启动摄像头失败：\(error.localizedDescription)")
        }
    }

    private static func selectBestDocumentFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        var best: AVCaptureDevice.Format?
        var bestPixels: Int64 = 0
        for format in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let w = Int64(dims.width)
            let h = Int64(dims.height)
            guard w <= 4200 && h <= 3200 else { continue }
            let hasUsableFps = format.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 15.0 })
            guard hasUsableFps else { continue }
            let pixels = w * h
            if pixels > bestPixels {
                bestPixels = pixels
                best = format
            }
        }
        return best
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let now = CACurrentMediaTime()
        stateLock.lock()
        let cal = calibration
        let resLabel = currentResolutionLabel
        let shouldDispatchPreview = (now - lastPreviewDispatchTime) >= (1.0 / 24.0)
        let shouldAnalyze = !isAnalyzing && (now - lastAnalysisDispatchTime) >= 0.30
        if shouldDispatchPreview { lastPreviewDispatchTime = now }
        if shouldAnalyze {
            lastAnalysisDispatchTime = now
            isAnalyzing = true
        }
        stateLock.unlock()

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let fullExtent = ciImage.extent
        guard let fullCG = ciContext.createCGImage(ciImage, from: fullExtent) else {
            if shouldAnalyze {
                stateLock.lock(); isAnalyzing = false; stateLock.unlock()
            }
            return
        }

        stateLock.lock()
        latestRawImage = fullCG
        stateLock.unlock()

        if shouldDispatchPreview {
            if let previewCG = ExamDeskCameraAnalysis.transform(
                cgImage: fullCG,
                calibration: cal,
                applyROI: false,
                maxLongEdge: 1280
            ) {
                onPreviewFrame?(PreviewFramePacket(previewImage: previewCG, resolutionLabel: resLabel))

                if shouldAnalyze {
                    analysisQueue.async { [weak self] in
                        defer {
                            self?.stateLock.lock()
                            self?.isAnalyzing = false
                            self?.stateLock.unlock()
                        }
                        let quad = ExamDeskCameraAnalysis.detectDocumentQuad(in: previewCG, roi: cal.roiRect)
                        let score = ExamDeskCameraAnalysis.computeSharpnessScore(for: previewCG, roi: cal.roiRect)
                        let level = ExamDeskCameraAnalysis.classifySharpness(score: score)
                        self?.onAnalysisUpdate?(quad, score, level)
                    }
                }
            } else if shouldAnalyze {
                stateLock.lock(); isAnalyzing = false; stateLock.unlock()
            }
        } else if shouldAnalyze {
            stateLock.lock(); isAnalyzing = false; stateLock.unlock()
        }
    }
}
