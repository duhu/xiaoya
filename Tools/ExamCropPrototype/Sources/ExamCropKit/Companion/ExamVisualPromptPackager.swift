import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Dual-Image Visual Packager & External Clipboard Bridge

/// Builds cost-optimized visual payloads for the Companion:
/// 1. Full-desk open Q&A: single crisp `<= 1024px` JPEG (~1,000 vision tokens).
/// 2. Red-box region selection: compact `<= 640px` spatial context + sharp `<= 960px` close-up (~950 vision tokens total).
/// 3. Bound extracted question: single sharp `<= 896px` question close-up (~500–650 vision tokens).
/// Also renders a high-resolution annotated PNG (`<= 2048px`) for 1-click copying to external apps.
public enum ExamVisualPromptPackager {
    /// Computes a lightweight 16x16 grayscale luma fingerprint (`<0.5ms`) to detect whether the desk actually changed.
    public static func computeLumaFingerprint(_ image: CGImage) -> [UInt8] {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side)
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: side,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return []
        }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    /// Mean absolute grayscale difference (0...255) between two fingerprints; values `<= 4.0` mean virtually identical static desk.
    public static func meanFingerprintDelta(_ lhs: [UInt8], _ rhs: [UInt8]) -> Double {
        guard !lhs.isEmpty, lhs.count == rhs.count else { return 255.0 }
        var sum = 0
        for i in 0..<lhs.count {
            sum += abs(Int(lhs[i]) - Int(rhs[i]))
        }
        return Double(sum) / Double(lhs.count)
    }

    /// Packages a single clean full-desk image (`<= 1024px`, JPEG 0.80) for open-ended desk Q&A.
    public static func packageFullFrame(
        fullImage: CGImage,
        maxLongEdge: CGFloat = 1024
    ) -> ExamCompanionVisualPacket? {
        guard let scaled = resizeIfNeeded(fullImage, maxLongEdge: maxLongEdge),
              let jpeg = encodeJPEG(scaled, quality: 0.80) else {
            return nil
        }
        let preview = resizeIfNeeded(scaled, maxLongEdge: 360) ?? scaled
        let size = CGSize(width: scaled.width, height: scaled.height)
        return ExamCompanionVisualPacket(
            isFullFrameOnly: true,
            isSingleCloseupOnly: false,
            annotatedContextJPEG: jpeg,
            contextSize: size,
            closeupJPEG: Data(),
            closeupSize: .zero,
            closeupPreview: preview,
            visualFingerprint: computeLumaFingerprint(fullImage)
        )
    }

    /// Packages ONLY the crisp cropped question close-up (`<= 896px`, JPEG 0.85) for extracted-question handoff,
    /// avoiding redundant full-page vision tokens because structured stem & grading notes are already provided in text.
    public static func packageSingleCloseup(
        fullImage: CGImage,
        normalizedRect: CGRect,
        maxLongEdge: CGFloat = 896
    ) -> ExamCompanionVisualPacket? {
        let clamped = ExamCompanionVisualAnchor.clampSelectionRect(normalizedRect)
        let padW = clamped.width * 0.06
        let padH = clamped.height * 0.06
        let expanded = CGRect(
            x: max(0, clamped.minX - padW),
            y: max(0, clamped.minY - padH),
            width: min(1, clamped.maxX + padW) - max(0, clamped.minX - padW),
            height: min(1, clamped.maxY + padH) - max(0, clamped.minY - padH)
        )
        let imgW = CGFloat(fullImage.width)
        let imgH = CGFloat(fullImage.height)
        let cropRect = CGRect(
            x: (expanded.minX * imgW).rounded(.down),
            y: (expanded.minY * imgH).rounded(.down),
            width: max(8, (expanded.width * imgW).rounded(.up)),
            height: max(8, (expanded.height * imgH).rounded(.up))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 4, cropRect.height >= 4,
              let rawCrop = fullImage.cropping(to: cropRect),
              let scaledCrop = resizeIfNeeded(rawCrop, maxLongEdge: maxLongEdge),
              let closeupJPEG = encodeJPEG(scaledCrop, quality: 0.85) else {
            return nil
        }
        let previewCrop = resizeIfNeeded(scaledCrop, maxLongEdge: 360) ?? scaledCrop
        return ExamCompanionVisualPacket(
            isFullFrameOnly: false,
            isSingleCloseupOnly: true,
            annotatedContextJPEG: Data(),
            contextSize: .zero,
            closeupJPEG: closeupJPEG,
            closeupSize: CGSize(width: scaledCrop.width, height: scaledCrop.height),
            closeupPreview: previewCrop,
            visualFingerprint: computeLumaFingerprint(fullImage)
        )
    }

    public static func package(
        fullImage: CGImage,
        normalizedRect: CGRect,
        pointerPoint: CGPoint? = nil,
        contextMaxLongEdge: CGFloat = 640,
        closeupMaxLongEdge: CGFloat = 960
    ) -> ExamCompanionVisualPacket? {
        let clamped = ExamCompanionVisualAnchor.clampSelectionRect(normalizedRect)

        // 1. Render compact annotated full-page spatial context image
        guard let annotatedFull = renderAnnotatedImage(
            fullImage: fullImage,
            normalizedRect: clamped,
            pointerPoint: pointerPoint,
            maxLongEdge: contextMaxLongEdge
        ),
              let contextJPEG = encodeJPEG(annotatedFull, quality: 0.72) else {
            return nil
        }

        // 2. Crop sharp close-up (+6% safety margin around selection)
        let padW = clamped.width * 0.06
        let padH = clamped.height * 0.06
        let expanded = CGRect(
            x: max(0, clamped.minX - padW),
            y: max(0, clamped.minY - padH),
            width: min(1, clamped.maxX + padW) - max(0, clamped.minX - padW),
            height: min(1, clamped.maxY + padH) - max(0, clamped.minY - padH)
        )
        let imgW = CGFloat(fullImage.width)
        let imgH = CGFloat(fullImage.height)
        let cropRect = CGRect(
            x: (expanded.minX * imgW).rounded(.down),
            y: (expanded.minY * imgH).rounded(.down),
            width: max(8, (expanded.width * imgW).rounded(.up)),
            height: max(8, (expanded.height * imgH).rounded(.up))
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))

        guard cropRect.width >= 4, cropRect.height >= 4,
              let rawCrop = fullImage.cropping(to: cropRect),
              let scaledCrop = resizeIfNeeded(rawCrop, maxLongEdge: closeupMaxLongEdge),
              let closeupJPEG = encodeJPEG(scaledCrop, quality: 0.84) else {
            return nil
        }

        let previewCrop = resizeIfNeeded(scaledCrop, maxLongEdge: 360) ?? scaledCrop

        return ExamCompanionVisualPacket(
            isFullFrameOnly: false,
            isSingleCloseupOnly: false,
            annotatedContextJPEG: contextJPEG,
            contextSize: CGSize(width: annotatedFull.width, height: annotatedFull.height),
            closeupJPEG: closeupJPEG,
            closeupSize: CGSize(width: scaledCrop.width, height: scaledCrop.height),
            closeupPreview: previewCrop,
            visualFingerprint: computeLumaFingerprint(fullImage)
        )
    }

    /// Renders a sharp annotated image (red rounded box + optional pointer arrow) for pasting into external apps or context.
    public static func renderAnnotatedImage(
        fullImage: CGImage,
        normalizedRect: CGRect,
        pointerPoint: CGPoint? = nil,
        maxLongEdge: CGFloat = 2048
    ) -> CGImage? {
        let clamped = ExamCompanionVisualAnchor.clampSelectionRect(normalizedRect)
        let base = resizeIfNeeded(fullImage, maxLongEdge: maxLongEdge) ?? fullImage
        let w = base.width
        let h = base.height
        guard w >= 4, h >= 4 else { return nil }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Draw base image (CoreGraphics bottom-left origin)
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Convert top-left normalized rect -> bottom-left pixel rect
        let fw = CGFloat(w)
        let fh = CGFloat(h)
        let boxX = clamped.minX * fw
        let boxW = clamped.width * fw
        let boxH = clamped.height * fh
        let boxY = (1.0 - clamped.maxY) * fh
        let boxRect = CGRect(x: boxX, y: boxY, width: boxW, height: boxH)

        let strokeW = max(3.0, min(fw, fh) * 0.0045)
        let cornerR = max(6.0, strokeW * 2.2)
        let boxPath = CGPath(roundedRect: boxRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil)

        // Subtle red tint + crisp high-visibility red border with white outer halo for contrast on dark ink
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 0.94, green: 0.16, blue: 0.16, alpha: 0.08))
        ctx.addPath(boxPath)
        ctx.fillPath()

        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
        ctx.setLineWidth(strokeW + 2.5)
        ctx.addPath(boxPath)
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(red: 0.94, green: 0.14, blue: 0.14, alpha: 0.98))
        ctx.setLineWidth(strokeW)
        ctx.addPath(boxPath)
        ctx.strokePath()

        // Optional finger pointer marker
        if let pt = pointerPoint {
            let px = max(0, min(1, pt.x)) * fw
            let py = (1.0 - max(0, min(1, pt.y))) * fh
            let r = max(8.0, strokeW * 2.6)
            let dotRect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
            ctx.setFillColor(CGColor(red: 0.94, green: 0.14, blue: 0.14, alpha: 0.92))
            ctx.fillEllipse(in: dotRect)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.setLineWidth(max(2.0, strokeW * 0.6))
            ctx.strokeEllipse(in: dotRect)
        }
        ctx.restoreGState()

        return ctx.makeImage()
    }

    /// Encodes a high-resolution annotated PNG (`<= 2048px`) suitable for clipboard pasting into Doubao / ChatGPT / WeChat.
    public static func renderClipboardPNGData(
        fullImage: CGImage,
        normalizedRect: CGRect,
        pointerPoint: CGPoint? = nil
    ) -> Data? {
        guard let annotated = renderAnnotatedImage(
            fullImage: fullImage,
            normalizedRect: normalizedRect,
            pointerPoint: pointerPoint,
            maxLongEdge: 2048
        ) else { return nil }
        return encodePNG(annotated)
    }

    /// Copies the high-resolution annotated image directly onto the macOS general pasteboard.
    @MainActor
    @discardableResult
    public static func copyAnnotatedImageToClipboard(
        fullImage: CGImage,
        normalizedRect: CGRect,
        pointerPoint: CGPoint? = nil
    ) -> Bool {
        guard let pngData = renderClipboardPNGData(
            fullImage: fullImage,
            normalizedRect: normalizedRect,
            pointerPoint: pointerPoint
        ) else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        let ok = pb.setData(pngData, forType: .png)
        return ok
    }

    // MARK: - Private Image Helpers

    private static func resizeIfNeeded(_ image: CGImage, maxLongEdge: CGFloat) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let longEdge = max(w, h)
        guard longEdge > maxLongEdge, maxLongEdge > 0 else { return image }

        let scale = maxLongEdge / longEdge
        let tw = max(2, Int((w * scale).rounded()))
        let th = max(2, Int((h * scale).rounded()))
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: tw,
            height: th,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: tw, height: th))
        return ctx.makeImage()
    }

    private static func encodeJPEG(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}
