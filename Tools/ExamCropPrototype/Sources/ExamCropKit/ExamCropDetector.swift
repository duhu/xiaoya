import CoreGraphics
import CoreImage
import CoreML
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum ExamRegionKind: String, Codable, Sendable {
    case question
    case sectionBlock
    case readingPassage
}

/// Coordinates are normalized with the origin at the top left of the upright photo.
public struct ExamRegion: Identifiable, Codable, Sendable {
    public let id: UUID
    public var number: Int
    public var bounds: CGRect
    public var continuationBounds: CGRect?
    public var needsReview: Bool
    public var kind: ExamRegionKind
    public var title: String?

    public init(
        number: Int,
        bounds: CGRect,
        continuationBounds: CGRect? = nil,
        needsReview: Bool = false,
        kind: ExamRegionKind = .question,
        title: String? = nil
    ) {
        id = UUID()
        self.number = number
        self.bounds = bounds
        self.continuationBounds = continuationBounds
        self.needsReview = needsReview
        self.kind = kind
        self.title = title
    }

    public var displayTitle: String {
        if let title, !title.isEmpty { return title }
        switch kind {
        case .question:
            return "第 \(number) 题"
        case .sectionBlock:
            return number > 0 ? "大题 \(number)" : "整道大题"
        case .readingPassage:
            return "阅读材料"
        }
    }
}

/// Normalized quadrilateral (Vision bottom-left origin) used to rectify skewed exam photos consistently
/// across both recognition preview and full-resolution export.
struct DocumentQuad: Sendable, Equatable {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomLeft: CGPoint
    let bottomRight: CGPoint
}

public struct ExamCropPage: Sendable {
    /// The oriented (and rectified, if applicable) source image, decoded only when explicitly requested.
    public var image: CGImage { (try? exportImage()) ?? previewImage }
    public var imageSize: CGSize {
        if let rectifiedSize { return rectifiedSize }
        return source?.imageSize ?? CGSize(width: previewImage.width, height: previewImage.height)
    }
    public let previewImage: CGImage
    public let regions: [ExamRegion]
    public let elapsed: TimeInterval
    public let didRectifyPerspective: Bool
    public let sourceImageSha256: String?
    let source: ExamCropSource?
    let rectificationQuad: DocumentQuad?
    private let rectifiedSize: CGSize?

    init(
        image: CGImage,
        regions: [ExamRegion],
        elapsed: TimeInterval,
        source: ExamCropSource? = nil,
        rectificationQuad: DocumentQuad? = nil,
        rectifiedSize: CGSize? = nil,
        sourceImageSha256: String? = nil
    ) {
        previewImage = image
        self.regions = regions
        self.elapsed = elapsed
        self.source = source
        self.rectificationQuad = rectificationQuad
        self.rectifiedSize = rectifiedSize
        self.didRectifyPerspective = (rectificationQuad != nil)
        self.sourceImageSha256 = sourceImageSha256 ?? source?.sha256
    }

    public func withSourceImageSha256(_ sha256: String?) -> ExamCropPage {
        guard let sha256, !sha256.isEmpty else { return self }
        return ExamCropPage(
            image: previewImage,
            regions: regions,
            elapsed: elapsed,
            source: source,
            rectificationQuad: rectificationQuad,
            rectifiedSize: rectifiedSize,
            sourceImageSha256: sha256
        )
    }

    public func crop(_ region: ExamRegion) -> CGImage? {
        guard let original = try? exportImage() else { return nil }
        return Self.crop(region, from: original)
    }

    func preview(_ region: ExamRegion) -> CGImage? {
        Self.crop(region, from: previewImage, maxPreviewSize: 640)
    }

    private func exportImage() throws -> CGImage {
        guard let raw = try source?.decode() else { return previewImage }
        if let quad = rectificationQuad, let warped = ExamCropPreprocessor.applyPerspectiveCorrection(raw, quad: quad) {
            return warped
        }
        return raw
    }

    private static func crop(_ region: ExamRegion, from image: CGImage, maxPreviewSize: Int? = nil) -> CGImage? {
        guard let first = crop(bounds: region.bounds, from: image) else { return nil }
        let second = region.continuationBounds.flatMap { crop(bounds: $0, from: image) }
        if region.continuationBounds != nil && second == nil { return nil }

        let width = max(first.width, second?.width ?? 0)
        let gap = second == nil ? 0 : min(24, max(8, width / 50))
        let bottomHeight = (second?.height ?? 0) + gap
        let height = first.height + bottomHeight
        let scale = maxPreviewSize.map { min(1, CGFloat($0) / CGFloat(max(width, height))) } ?? 1
        if second == nil && scale == 1 { return first }

        let outputWidth = max(1, Int((CGFloat(width) * scale).rounded()))
        let outputHeight = max(1, Int((CGFloat(height) * scale).rounded()))
        guard outputWidth * outputHeight <= ExamCropSource.maxPixels else { return nil }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: outputWidth, height: outputHeight, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        if second != nil {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))
        }
        context.scaleBy(x: CGFloat(outputWidth) / CGFloat(width), y: CGFloat(outputHeight) / CGFloat(height))
        if let second {
            context.draw(second, in: CGRect(x: 0, y: 0, width: second.width, height: second.height))
        }
        context.draw(first, in: CGRect(x: 0, y: bottomHeight, width: first.width, height: first.height))
        return context.makeImage()
    }

    private static func crop(bounds: CGRect, from image: CGImage) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let pixels = CGRect(x: bounds.minX * w, y: bounds.minY * h,
                            width: bounds.width * w, height: bounds.height * h).integral
        let clipped = pixels.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return clipped.isEmpty ? nil : image.cropping(to: clipped)
    }

    public func export(_ regions: [ExamRegion], to folder: URL, basename: String) throws -> URL {
        let original = try exportImage()
        let files = FileManager.default
        let preferred = folder.appending(path: "\(basename)-逐题", directoryHint: .isDirectory)
        let target = files.fileExists(atPath: preferred.path)
            ? folder.appending(path: "\(basename)-逐题-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
            : preferred
        try files.createDirectory(at: target, withIntermediateDirectories: false)
        for (index, region) in regions.enumerated() {
            let label: String
            switch region.kind {
            case .question:
                label = "第\(region.number)题"
            case .sectionBlock:
                label = sanitizeFilename(region.title ?? "大题")
            case .readingPassage:
                label = sanitizeFilename(region.title ?? "阅读材料")
            }
            let name = String(format: "%02d-%@.png", index + 1, label)
            let url = target.appending(path: name)
            try autoreleasepool {
                guard let image = Self.crop(region, from: original),
                      let sink = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
                else { throw ExamCropError.exportFailed(name) }
                CGImageDestinationAddImage(sink, image, nil)
                guard CGImageDestinationFinalize(sink) else { throw ExamCropError.exportFailed(name) }
            }
        }
        return target
    }

    private func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = raw.components(separatedBy: forbidden).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "区域" : String(cleaned.prefix(24))
    }
}

public enum ExamCropError: LocalizedError {
    case invalidImage
    case imageTooLarge
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "无法打开这张图片。请选择一张试卷照片。"
        case .imageTooLarge: return "图片太大。请选择不超过 64 MiB、6000 万像素且任一边不超过 12000 像素的试卷照片。"
        case .exportFailed(let name): return "无法导出 \(name)。"
        }
    }
}

/// Retains bounded encoded bytes so preview and export can outlive file-picker access.
struct ExamCropSource: Sendable {
    static let maxPixels = 60_000_000
    private static let maxEdge = 12_000
    private static let maxBytes = 64 * 1024 * 1024

    private let data: Data
    private let longestEdge: Int
    private let orientation: Int
    let imageSize: CGSize
    let sha256: String

    init(_ url: URL) throws {
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maxBytes {
            throw ExamCropError.imageTooLarge
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw ExamCropError.invalidImage }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxBytes + 1) else { throw ExamCropError.invalidImage }
        try self.init(data: data)
    }

    init(data: Data) throws {
        guard data.count <= Self.maxBytes else { throw ExamCropError.imageTooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { throw ExamCropError.invalidImage }
        guard width <= Self.maxEdge, height <= Self.maxEdge, width * height <= Self.maxPixels else {
            throw ExamCropError.imageTooLarge
        }
        self.data = data
        self.sha256 = ExamQuestionFingerprint.sha256Hex(data)
        longestEdge = max(width, height)
        orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        imageSize = (5...8).contains(orientation) ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    func decode(maxEdge: Int? = nil) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ExamCropError.invalidImage }
        let targetEdge = min(maxEdge ?? longestEdge, longestEdge)
        var options: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
        let image: CGImage?
        if targetEdge == longestEdge && orientation == 1 {
            image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
        } else {
            options[kCGImageSourceCreateThumbnailFromImageAlways] = true
            options[kCGImageSourceCreateThumbnailWithTransform] = true
            options[kCGImageSourceThumbnailMaxPixelSize] = targetEdge
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        guard let image else { throw ExamCropError.invalidImage }
        return image
    }
}

// MARK: - Guarded Pre-OCR Image Preprocessing (Perspective + Red-Ink Suppression + Adaptive Illumination)

enum ExamCropPreprocessor {
    private static let ciContext = CIContext()

    /// Detects an exam paper quadrilateral against a cluttered/skewed background using Vision's
    /// document segmentation, guarded so clean flat scans or full-bleed photos are left untouched.
    static func detectDocumentQuad(in image: CGImage) -> DocumentQuad? {
        guard max(image.width, image.height) >= 600, min(image.width, image.height) >= 400 else {
            return nil
        }
        let request = VNDetectDocumentSegmentationRequest()
        if let stageDevices = try? request.supportedComputeStageDevices {
            for (stage, devices) in stageDevices {
                if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                    request.setComputeDevice(cpu, for: stage)
                }
            }
        }
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return nil
        }
        guard let obs = request.results?.first, obs.confidence >= 0.78 else { return nil }

        let tl = obs.topLeft
        let tr = obs.topRight
        let bl = obs.bottomLeft
        let br = obs.bottomRight

        // 1. Area sanity check (0.30 ... 0.96 of full frame; avoids cropping an inner box question)
        let area = polygonArea([tl, tr, br, bl])
        guard area >= 0.30 && area <= 0.96 else { return nil }

        // 2. Only rectify if there is genuine margin/desk clutter OR noticeable skew/perspective
        let maxMarginInset = max(
            tl.x, 1 - tl.y,
            1 - tr.x, 1 - tr.y,
            bl.x, bl.y,
            1 - br.x, br.y
        )
        let topAngleDeg = abs(atan2(tr.y - tl.y, max(0.001, tr.x - tl.x)) * 180.0 / .pi)
        let bottomAngleDeg = abs(atan2(br.y - bl.y, max(0.001, br.x - bl.x)) * 180.0 / .pi)
        let leftAngleDeg = abs(atan2(tl.x - bl.x, max(0.001, tl.y - bl.y)) * 180.0 / .pi)
        let rightAngleDeg = abs(atan2(tr.x - br.x, max(0.001, tr.y - br.y)) * 180.0 / .pi)
        let maxSkewDeg = max(topAngleDeg, bottomAngleDeg, leftAngleDeg, rightAngleDeg)

        guard maxMarginInset >= 0.035 || maxSkewDeg >= 1.5 else { return nil }

        // 3. Aspect ratio sanity check of rectified paper
        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)
        let topW = hypot((tr.x - tl.x) * imgW, (tr.y - tl.y) * imgH)
        let botW = hypot((br.x - bl.x) * imgW, (br.y - bl.y) * imgH)
        let leftH = hypot((tl.x - bl.x) * imgW, (tl.y - bl.y) * imgH)
        let rightH = hypot((tr.x - br.x) * imgW, (tr.y - br.y) * imgH)
        let avgW = (topW + botW) * 0.5
        let avgH = (leftH + rightH) * 0.5
        guard avgW >= 400, avgH >= 400 else { return nil }
        let aspect = avgW / avgH
        guard aspect >= 0.42 && aspect <= 2.35 else { return nil }

        return DocumentQuad(topLeft: tl, topRight: tr, bottomLeft: bl, bottomRight: br)
    }

    static func applyPerspectiveCorrection(_ image: CGImage, quad: DocumentQuad) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let ci = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: quad.topLeft.x * w, y: quad.topLeft.y * h), forKey: "inputTopLeft")
        filter.setValue(CIVector(x: quad.topRight.x * w, y: quad.topRight.y * h), forKey: "inputTopRight")
        filter.setValue(CIVector(x: quad.bottomRight.x * w, y: quad.bottomRight.y * h), forKey: "inputBottomRight")
        filter.setValue(CIVector(x: quad.bottomLeft.x * w, y: quad.bottomLeft.y * h), forKey: "inputBottomLeft")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard extent.width >= 64, extent.height >= 64,
              Int(extent.width) * Int(extent.height) <= ExamCropSource.maxPixels else { return nil }
        return ciContext.createCGImage(output, from: extent)
    }

    /// Softly bleaches red teacher grading marks (checkmarks, crosses, red notes) toward paper tone
    /// strictly on the OCR / ink-projection analysis copy, leaving black printed text and original exports untouched.
    static func suppressRedInk(_ image: CGImage) -> CGImage {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0, w * h <= 8_000_000 else { return image }
        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * h)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &buffer,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Estimate paper luminance from strided sample so bleached pixels blend naturally with paper
        var hist = [Int](repeating: 0, count: 256)
        let strideStep = max(1, (w * h) / 4096)
        var sampled = 0
        var idx = 0
        let totalPixels = w * h
        while idx < totalPixels {
            let off = idx * 4
            let luma = (Int(buffer[off]) * 77 + Int(buffer[off + 1]) * 150 + Int(buffer[off + 2]) * 29) >> 8
            hist[luma] += 1
            sampled += 1
            idx += strideStep
        }
        let target = Int(Double(sampled) * 0.85)
        var acc = 0
        var paperByte: UInt8 = 232
        for i in 0..<256 {
            acc += hist[i]
            if acc >= target {
                paperByte = UInt8(i)
                break
            }
        }

        // Replace red-dominant grading ink pixels softly toward paper tone
        var modifiedCount = 0
        let pVal = Int(paperByte)
        for p in 0..<totalPixels {
            let off = p * 4
            let r = Int(buffer[off])
            let g = Int(buffer[off + 1])
            let b = Int(buffer[off + 2])
            let maxGB = g > b ? g : b
            let redness = r - maxGB
            if r >= 105 && redness >= 28 {
                // Soft blend factor [0.0 ... 1.0] based on redness so anti-aliased edges don't leave dark rings
                let strength = min(1.0, Double(redness - 24) / 42.0)
                let nr = UInt8(min(255, max(0, Int(Double(r) + (Double(pVal) - Double(r)) * strength))))
                let ng = UInt8(min(255, max(0, Int(Double(g) + (Double(pVal) - Double(g)) * strength))))
                let nb = UInt8(min(255, max(0, Int(Double(b) + (Double(pVal) - Double(b)) * strength))))
                buffer[off] = nr
                buffer[off + 1] = ng
                buffer[off + 2] = nb
                modifiedCount += 1
            }
        }

        guard modifiedCount > 0 else { return image }
        return ctx.makeImage() ?? image
    }

    /// Produces a gently enhanced grayscale copy strictly for Vision OCR when a photo is dim or low-contrast.
    /// Avoids harsh binarization so small punctuation (e.g., the dot in "1.") and thin strokes stay intact.
    static func enhanceForOCRIfNeeded(_ image: CGImage) -> CGImage {
        guard let stats = sampleLuminanceStats(image) else { return image }
        // Clean, bright scans/exports don't need enhancement.
        let needsShadowLift = stats.mean < 0.64
        let needsContrastBoost = stats.p90 - stats.p10 < 0.42
        guard needsShadowLift || needsContrastBoost else { return image }

        var current = CIImage(cgImage: image)
        if needsShadowLift, let shadow = CIFilter(name: "CIHighlightShadowAdjust") {
            shadow.setValue(current, forKey: kCIInputImageKey)
            shadow.setValue(0.32, forKey: "inputShadowAmount")
            shadow.setValue(1.0, forKey: "inputHighlightAmount")
            if let out = shadow.outputImage { current = out }
        }
        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(current, forKey: kCIInputImageKey)
            controls.setValue(0.0, forKey: kCIInputSaturationKey)
            controls.setValue(needsContrastBoost ? 1.18 : 1.10, forKey: kCIInputContrastKey)
            controls.setValue(needsShadowLift ? 0.04 : 0.0, forKey: kCIInputBrightnessKey)
            if let out = controls.outputImage { current = out }
        }
        if let sharpen = CIFilter(name: "CISharpenLuminance") {
            sharpen.setValue(current, forKey: kCIInputImageKey)
            sharpen.setValue(0.35, forKey: kCIInputSharpnessKey)
            sharpen.setValue(1.2, forKey: kCIInputRadiusKey)
            if let out = sharpen.outputImage { current = out }
        }
        return ciContext.createCGImage(current, from: current.extent) ?? image
    }

    private struct LuminanceStats {
        let mean: Double
        let p10: Double
        let p90: Double
    }

    private static func sampleLuminanceStats(_ image: CGImage) -> LuminanceStats? {
        let sampleW = 64
        let sampleH = 64
        var pixels = [UInt8](repeating: 255, count: sampleW * sampleH)
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        var sum = 0
        var hist = [Int](repeating: 0, count: 256)
        for v in pixels {
            let iv = Int(v)
            sum += iv
            hist[iv] += 1
        }
        let total = pixels.count
        let mean = Double(sum) / Double(total * 255)
        func percentile(_ p: Double) -> Double {
            let target = Int(Double(total) * p)
            var acc = 0
            for i in 0..<256 {
                acc += hist[i]
                if acc >= target { return Double(i) / 255.0 }
            }
            return 1.0
        }
        return LuminanceStats(mean: mean, p10: percentile(0.10), p90: percentile(0.90))
    }

    private static func polygonArea(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for i in 0..<pts.count {
            let a = pts[i]
            let b = pts[(i + 1) % pts.count]
            sum += (a.x * b.y - b.x * a.y)
        }
        return abs(sum) * 0.5
    }
}

// MARK: - Lightweight Grayscale Ink Map (Prevents Clipping Diagrams, Geometry & Tables)

private struct InkProjectionMap {
    let width: Int
    let height: Int
    let pixels: [UInt8]
    let paperLuma: UInt8

    init?(image: CGImage, maxEdge: Int = 520) {
        let scale = min(1.0, CGFloat(maxEdge) / CGFloat(max(image.width, image.height)))
        let w = max(16, Int((CGFloat(image.width) * scale).rounded()))
        let h = max(16, Int((CGFloat(image.height) * scale).rounded()))
        var buffer = [UInt8](repeating: 255, count: w * h)
        guard let ctx = CGContext(
            data: &buffer,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Estimate paper background luminance as the 85th percentile brightness.
        var hist = [Int](repeating: 0, count: 256)
        for v in buffer { hist[Int(v)] += 1 }
        let target = Int(Double(buffer.count) * 0.85)
        var acc = 0
        var bg: UInt8 = 240
        for i in 0..<256 {
            acc += hist[i]
            if acc >= target {
                bg = UInt8(i)
                break
            }
        }
        self.width = w
        self.height = h
        self.pixels = buffer
        self.paperLuma = bg
    }

    /// Expands a text-only bounding box horizontally (and optionally downward) within the column
    /// so non-text figures, geometry diagrams, and tables next to or below the prompt are never clipped.
    func expandedBounds(
        initial: CGRect,
        columnLeft: CGFloat,
        columnRight: CGFloat,
        topLimit: CGFloat,
        bottomLimit: CGFloat,
        allowBottomExpansion: Bool
    ) -> CGRect {
        let threshold = paperLuma > 55 ? paperLuma - 42 : 120
        let safeColLeft = min(columnRight, columnLeft + 0.008)
        let safeColRight = max(safeColLeft, columnRight - 0.008)

        let xStart = max(0, min(width - 1, Int(floor(safeColLeft * CGFloat(width)))))
        let xEnd = max(xStart, min(width - 1, Int(ceil(safeColRight * CGFloat(width)))))
        let yStart = max(0, min(height - 1, Int(floor(topLimit * CGFloat(height)))))
        let yEnd = max(yStart, min(height - 1, Int(ceil(bottomLimit * CGFloat(height)))))
        let bandHeight = yEnd - yStart + 1
        guard bandHeight >= 3, xEnd - xStart >= 4 else { return initial }

        // 1. Horizontal ink scan inside [topLimit, bottomLimit]
        let minColInkPixels = max(3, bandHeight / 45)
        var minInkX: Int?
        var maxInkX: Int?
        for x in xStart...xEnd {
            var count = 0
            for y in yStart...yEnd {
                if pixels[y * width + x] < threshold {
                    count += 1
                    if count >= minColInkPixels { break }
                }
            }
            if count >= minColInkPixels {
                if minInkX == nil { minInkX = x }
                maxInkX = x
            }
        }

        var left = initial.minX
        var right = initial.maxX
        if let minInkX {
            let inkLeft = max(columnLeft + 0.003, CGFloat(minInkX) / CGFloat(width) - 0.010)
            left = min(left, inkLeft)
        }
        if let maxInkX {
            let inkRight = min(columnRight - 0.003, CGFloat(maxInkX + 1) / CGFloat(width) + 0.012)
            right = max(right, inkRight)
        }

        // 2. Optional downward scan (for the last question in a column / before a section)
        var bottom = initial.maxY
        if allowBottomExpansion {
            let scanXStart = max(xStart, Int(floor(left * CGFloat(width))))
            let scanXEnd = min(xEnd, Int(ceil(right * CGFloat(width))))
            let spanW = max(1, scanXEnd - scanXStart + 1)
            let minRowInkPixels = max(3, spanW / 60)
            var maxInkY: Int?
            for y in yStart...yEnd {
                var count = 0
                let rowBase = y * width
                for x in scanXStart...scanXEnd {
                    if pixels[rowBase + x] < threshold {
                        count += 1
                        if count >= minRowInkPixels { break }
                    }
                }
                if count >= minRowInkPixels {
                    maxInkY = y
                }
            }
            if let maxInkY {
                let inkBottom = min(bottomLimit, CGFloat(maxInkY + 1) / CGFloat(height) + 0.012)
                bottom = max(bottom, inkBottom)
            }
        }

        return CGRect(
            x: left,
            y: initial.minY,
            width: max(0.05, right - left),
            height: max(0.025, bottom - initial.minY)
        )
    }
}

// MARK: - Exam Question Detector

public enum ExamCropDetector {
    private static let circledNumerals: [Character: Int] = [
        "①": 1, "②": 2, "③": 3, "④": 4, "⑤": 5,
        "⑥": 6, "⑦": 7, "⑧": 8, "⑨": 9, "⑩": 10,
        "⑪": 11, "⑫": 12, "⑬": 13, "⑭": 14, "⑮": 15,
        "⑯": 16, "⑰": 17, "⑱": 18, "⑲": 19, "⑳": 20,
    ]

    private struct Line {
        let text: String
        let rect: CGRect

        var numbered: Int? {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = normalized.first else { return nil }
            if let circled = ExamCropDetector.circledNumerals[first] {
                return circled
            }
            let digits = normalized.prefix(while: { $0.isASCII && $0.isNumber })
            guard (1...3).contains(digits.count) else { return nil }
            let rest = normalized.dropFirst(digits.count)
            guard let suffix = rest.first, ".．、:：)）".contains(suffix) else { return nil }
            // Guard against decimal numbers like "1.5" or ratios like "1:2"
            if (suffix == "." || suffix == ":"),
               let after = rest.dropFirst().first,
               after.isASCII && after.isNumber {
                return nil
            }
            return Int(digits)
        }

        var section: Bool {
            text.range(
                of: #"^第\s*\d+\s*[关部分节题]|^[一二三四五六七八九十]+[、．.]|^(Part|Section)\s+[A-Z0-9]"#,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
        }

        var subquestion: Bool {
            text.range(of: #"^\s*[（(]\s*\d+\s*[）)]"#, options: .regularExpression) != nil
        }

        var bodyText: Bool { rect.width >= 0.095 && text.count >= 4 }
    }

    private struct Column {
        let left: CGFloat
        let right: CGFloat
        let lines: [Line]
    }

    private struct Anchor {
        let number: Int
        let sectionIndex: Int
        let column: Int
        let line: Line
        let recovered: Bool
    }

    private struct PositionedRegion {
        let column: Int
        let sortY: CGFloat
        let region: ExamRegion
    }

    /// Fast upright preview decode (<100ms) for AI VLM mode without running CPU Vision OCR.
    public static func loadFast(_ file: URL) throws -> ExamCropPage {
        let source = try ExamCropSource(file)
        return try loadFast(source: source)
    }

    /// Fast upright preview decode (<100ms) from raw image bytes for AI VLM mode.
    public static func loadFast(data: Data) throws -> ExamCropPage {
        let source = try ExamCropSource(data: data)
        return try loadFast(source: source)
    }

    private static func loadFast(source: ExamCropSource) throws -> ExamCropPage {
        let start = ContinuousClock.now
        let preview = try source.decode(maxEdge: 1_800)
        let duration = start.duration(to: .now).components
        let elapsed = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        return ExamCropPage(image: preview, regions: [], elapsed: elapsed, source: source)
    }

    public static func scan(_ file: URL) throws -> ExamCropPage {
        let source = try ExamCropSource(file)
        return try scan(source: source)
    }

    public static func scan(data: Data) throws -> ExamCropPage {
        let source = try ExamCropSource(data: data)
        return try scan(source: source)
    }

    public static func scan(
        existing page: ExamCropPage,
        allowPerspectiveRectification: Bool = true
    ) throws -> ExamCropPage {
        guard let source = page.source else { return page }
        return try scan(
            source: source,
            existingQuad: page.rectificationQuad,
            allowPerspectiveRectification: allowPerspectiveRectification
        )
    }

    private static func scan(
        source: ExamCropSource,
        existingQuad: DocumentQuad? = nil,
        allowPerspectiveRectification: Bool = true
    ) throws -> ExamCropPage {
        let start = ContinuousClock.now
        let decodedPreview = try source.decode(maxEdge: 2_400)

        // Step 1: Guarded perspective rectification (applied identically to preview and full-res export)
        let quad: DocumentQuad?
        if let existingQuad {
            quad = existingQuad
        } else if allowPerspectiveRectification {
            quad = ExamCropPreprocessor.detectDocumentQuad(in: decodedPreview)
        } else {
            quad = nil
        }
        let workingPreview: CGImage
        let rectifiedFullSize: CGSize?
        if let quad, let warpedPreview = ExamCropPreprocessor.applyPerspectiveCorrection(decodedPreview, quad: quad) {
            workingPreview = warpedPreview
            let scaleX = source.imageSize.width / CGFloat(decodedPreview.width)
            let scaleY = source.imageSize.height / CGFloat(decodedPreview.height)
            let uniformScale = max(scaleX, scaleY)
            rectifiedFullSize = CGSize(
                width: (CGFloat(warpedPreview.width) * uniformScale).rounded(),
                height: (CGFloat(warpedPreview.height) * uniformScale).rounded()
            )
        } else {
            workingPreview = decodedPreview
            rectifiedFullSize = nil
        }

        // Step 2: Red-ink suppression + adaptive illumination strictly for analysis copies
        let redFreeImage = ExamCropPreprocessor.suppressRedInk(workingPreview)
        let ocrImage = ExamCropPreprocessor.enhanceForOCRIfNeeded(redFreeImage)

        // Step 3: Full-page Vision OCR + layout analysis
        let full = try recognize(ocrImage)
        let columns = columns(for: full)
        var anchors = anchors(in: columns)
        try recoverGaps(in: &anchors, columns: columns, image: ocrImage)

        // Step 4: Region construction (questions + unnumbered section blocks + reading passages + ink protection)
        let inkMap = InkProjectionMap(image: redFreeImage)
        let regions = regions(in: columns, anchors: anchors, inkMap: inkMap)

        let duration = start.duration(to: .now).components
        let elapsed = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        return ExamCropPage(
            image: workingPreview,
            regions: regions,
            elapsed: elapsed,
            source: source,
            rectificationQuad: rectifiedFullSize != nil ? quad : nil,
            rectifiedSize: rectifiedFullSize
        )
    }

    private static func recognize(_ image: CGImage, within region: CGRect? = nil) throws -> [Line] {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let bounds = region.map { rect in
            CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h)
                .integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        } ?? CGRect(x: 0, y: 0, width: w, height: h)
        guard let input = region == nil ? image : image.cropping(to: bounds) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.011
        // Avoid on-device accelerator compilation blocking a sandboxed tool's first scan.
        for (stage, devices) in try request.supportedComputeStageDevices {
            let cpu = devices.first { device in
                if case .cpu = device { return true }
                return false
            }
            if let cpu {
                request.setComputeDevice(cpu, for: stage)
            }
        }
        try VNImageRequestHandler(cgImage: input).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let rect = observation.boundingBox
            return Line(text: candidate.string, rect: CGRect(
                x: (bounds.minX + rect.minX * bounds.width) / w,
                y: (bounds.minY + (1 - rect.maxY) * bounds.height) / h,
                width: rect.width * bounds.width / w, height: rect.height * bounds.height / h
            ))
        }
    }

    private static func columns(for lines: [Line]) -> [Column] {
        let body = lines.filter { $0.bodyText && $0.rect.midY > 0.10 }
        var best: (split: CGFloat, score: CGFloat)?
        for index in 36...66 {
            let x = CGFloat(index) / 100
            let left = body.filter { $0.rect.maxX <= x }
            let right = body.filter { $0.rect.minX >= x }
            guard left.count >= 5, right.count >= 5 else { continue }
            let overlap = min(left.map(\.rect.maxY).max()!, right.map(\.rect.maxY).max()!)
                - max(left.map(\.rect.minY).min()!, right.map(\.rect.minY).min()!)
            guard overlap >= 0.24 else { continue }
            let crossings = body.count - left.count - right.count
            guard crossings <= max(2, body.count / 8) else { continue }
            let score = CGFloat(crossings) + abs(x - 0.5) + CGFloat(abs(left.count - right.count)) * 0.01
            if best == nil || score < best!.score { best = (x, score) }
        }
        guard let split = best?.split else { return [Column(left: 0, right: 1, lines: lines)] }
        return [
            Column(left: 0, right: split, lines: lines.filter { $0.rect.midX < split }),
            Column(left: split, right: 1, lines: lines.filter { $0.rect.midX >= split })
        ]
    }

    /// Detects numbered question anchors while scoping duplicate-number suppression per major section
    /// so exams that reset numbering (e.g. "一、1. 2." followed by "二、1. 2.") retain every question.
    private static func anchors(in columns: [Column]) -> [Anchor] {
        var result: [Anchor] = []
        var currentSection = 0

        for (colIndex, column) in columns.enumerated() {
            let sortedLines = column.lines.sorted { $0.rect.minY < $1.rect.minY }
            let sectionYs = sortedLines.filter(\.section).map(\.rect.minY)
            let candidates = sortedLines.filter { $0.numbered != nil && $0.rect.midY < 0.96 }
            let left = candidates.map(\.rect.minX).min() ?? column.left

            var sectionCursor = 0
            for (position, line) in candidates.enumerated() {
                while sectionCursor < sectionYs.count && sectionYs[sectionCursor] < line.rect.minY {
                    currentSection += 1
                    sectionCursor += 1
                }
                guard let number = line.numbered else { continue }
                let duplicateInSection = result.contains {
                    $0.sectionIndex == currentSection && $0.number == number
                }
                guard !duplicateInSection else { continue }

                let aligned = line.rect.minX <= left + 0.065
                let next = candidates[safe: position + 1]
                let fitsSlantedMargin = position == 0 && line.rect.minX <= left + 0.095
                    && next?.numbered == number + 1
                    && next.map { $0.rect.minX <= left + 0.065 && abs($0.rect.minX - line.rect.minX) <= 0.04 } == true
                guard aligned || fitsSlantedMargin else { continue }
                result.append(Anchor(
                    number: number,
                    sectionIndex: currentSection,
                    column: colIndex,
                    line: line,
                    recovered: !aligned
                ))
            }
            while sectionCursor < sectionYs.count {
                currentSection += 1
                sectionCursor += 1
            }
        }
        return result
    }

    private static func recoverGaps(in anchors: inout [Anchor], columns: [Column], image: CGImage) throws {
        let primary = anchors

        // 1. Recover missing questions between consecutive anchors within the same section
        for (previous, next) in zip(primary, primary.dropFirst()) {
            guard previous.sectionIndex == next.sectionIndex else { continue }
            guard (2...4).contains(next.number - previous.number) else { continue }
            let missing = Set((previous.number + 1)..<next.number)
            for index in previous.column...next.column {
                let column = columns[index]
                let leftEdge = primary.filter { $0.column == index }.map(\.line.rect.minX).min() ?? column.left
                var top = index == previous.column ? previous.line.rect.maxY + 0.02 : 0.03
                let bottom = index == next.column ? next.line.rect.minY - 0.006 : 0.96
                if previous.column != next.column, index == previous.column,
                   let section = column.lines.filter({ $0.section && $0.rect.minY >= top }).map(\.rect.minY).min() {
                    top = max(top, section - 0.012)
                }
                guard bottom - top > 0.035 else { continue }
                let left = max(column.left, leftEdge - 0.045)
                let frame = CGRect(x: left, y: top, width: column.right - left, height: bottom - top)
                let rescanned = try recognize(image, within: frame)
                for line in rescanned.sorted(by: { $0.rect.minY < $1.rect.minY }) {
                    let number = line.numbered ?? parseLooseLeadingNumber(line.text)
                    guard let number, missing.contains(number), abs(line.rect.minX - leftEdge) < 0.04,
                          !anchors.contains(where: { $0.sectionIndex == previous.sectionIndex && $0.number == number }) else { continue }
                    anchors.append(Anchor(
                        number: number,
                        sectionIndex: previous.sectionIndex,
                        column: index,
                        line: line,
                        recovered: true
                    ))
                }
            }
        }

        // 2. Recover missing question #1 right below a section heading when the first detected anchor is #2
        for (idx, anchor) in primary.enumerated() where anchor.number == 2 {
            let isFirstInSection = (idx == 0) || (primary[idx - 1].sectionIndex != anchor.sectionIndex)
            guard isFirstInSection else { continue }
            let column = columns[anchor.column]
            let leftEdge = primary.filter { $0.column == anchor.column }.map(\.line.rect.minX).min() ?? column.left
            let headingBelowTop = column.lines
                .filter { $0.section && $0.rect.maxY < anchor.line.rect.minY }
                .map(\.rect.maxY)
                .max()
            let top = max(0.02, headingBelowTop ?? (anchor.line.rect.minY - 0.18))
            let bottom = anchor.line.rect.minY - 0.006
            guard bottom - top > 0.035 else { continue }
            let left = max(column.left, leftEdge - 0.045)
            let frame = CGRect(x: left, y: top, width: column.right - left, height: bottom - top)
            let rescanned = try recognize(image, within: frame)
            for line in rescanned.sorted(by: { $0.rect.minY < $1.rect.minY }) {
                let number = line.numbered ?? parseLooseLeadingNumber(line.text)
                guard number == 1, abs(line.rect.minX - leftEdge) < 0.04,
                      !anchors.contains(where: { $0.sectionIndex == anchor.sectionIndex && $0.number == 1 }) else { continue }
                anchors.append(Anchor(
                    number: 1,
                    sectionIndex: anchor.sectionIndex,
                    column: anchor.column,
                    line: line,
                    recovered: true
                ))
                break
            }
        }

        anchors.sort { lhs, rhs in
            if lhs.column != rhs.column { return lhs.column < rhs.column }
            return lhs.line.rect.minY < rhs.line.rect.minY
        }
    }

    private static func parseLooseLeadingNumber(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = Int(trimmed) { return exact }
        if trimmed.hasPrefix("l.") || trimmed.hasPrefix("I.") || trimmed.hasPrefix("l、") || trimmed.hasPrefix("I、") {
            return 1
        }
        let digits = trimmed.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...2).contains(digits.count), let next = trimmed.dropFirst(digits.count).first, next == " " else {
            return nil
        }
        return Int(digits)
    }

    private static func regions(in columns: [Column], anchors: [Anchor], inkMap: InkProjectionMap?) -> [ExamRegion] {
        let body = columns.flatMap(\.lines).filter(\.bodyText)
        let pageTop = anchors.first?.line.rect.minY ?? 0
        let pageBottom = body.map(\.rect.maxY).max() ?? 1
        let pageHeight = pageBottom - pageTop
        var precedingContinuation: CGRect?
        var positioned: [PositionedRegion] = []

        // 1. Standard numbered question regions
        for (index, anchor) in anchors.enumerated() {
            let column = columns[anchor.column]
            let next = anchors[safe: index + 1]
            let sameColumnNext = next?.column == anchor.column ? next : nil
            let firstInColumn = anchors[safe: index - 1]?.column != anchor.column
            let headingJustAbove = column.lines.contains { line in
                line.section && line.rect.midY < anchor.line.rect.minY
                    && anchor.line.rect.minY - line.rect.midY < 0.065
            }
            let lead: CGFloat
            if anchor.recovered { lead = 0.018 }
            else if headingJustAbove || !firstInColumn { lead = 0.004 }
            else { lead = 0.028 }
            let top = max(0, anchor.line.rect.minY - lead, precedingContinuation?.maxY ?? 0)
            let endLimit = sameColumnNext.map { $0.line.rect.minY - 0.008 } ?? 0.97
            let section = column.lines.filter {
                $0.section && $0.rect.minY > anchor.line.rect.maxY + 0.025 && $0.rect.minY < endLimit
            }.map(\.rect.minY).min()
            let lines = column.lines.filter { line in
                line.rect.midY >= top && line.rect.midY < (section ?? endLimit)
                    && (line.rect.midY < 0.93 || Int(line.text) == nil)
                    && line.rect.minX < column.right - 0.025
            }
            let baselineEnd = lines.map(\.rect.maxY).max() ?? anchor.line.rect.maxY
            let bottom: CGFloat
            if let section {
                bottom = max(baselineEnd + 0.004, section - 0.005)
            } else if sameColumnNext != nil {
                bottom = max(endLimit, baselineEnd + 0.003)
            } else {
                bottom = min(0.99, baselineEnd + 0.019)
            }
            let textBox = bounds(in: column, lines: lines + [anchor.line], top: top, bottom: bottom)
            let bottomScanLimit = section.map { $0 - 0.006 } ?? endLimit
            let box = inkMap?.expandedBounds(
                initial: textBox,
                columnLeft: column.left,
                columnRight: column.right,
                topLimit: top,
                bottomLimit: max(bottom, bottomScanLimit),
                allowBottomExpansion: (sameColumnNext == nil)
            ) ?? textBox

            let continuation: CGRect?
            if section == nil, sameColumnNext == nil, pageHeight > 0.25,
               let tail = lines.filter(\.bodyText).max(by: { $0.rect.maxY < $1.rect.maxY }),
               tail.rect.maxY >= pageTop + pageHeight * 0.74,
               let followingColumn = columns[safe: anchor.column + 1] {
                continuation = continuationBounds(
                    in: followingColumn,
                    after: anchor,
                    tail: tail,
                    before: next,
                    pageTop: pageTop,
                    pageHeight: pageHeight,
                    inkMap: inkMap
                )
            } else {
                continuation = nil
            }
            precedingContinuation = continuation
            let sameSectionNext = (next?.sectionIndex == anchor.sectionIndex) ? next : nil
            let jumps = sameSectionNext.map { $0.number != anchor.number + 1 } ?? false
            let crossesGutter = column.right < 1 && lines.contains { $0.rect.maxX > column.right + 0.012 }
            let overlapsNext = sameColumnNext.map { baselineEnd > $0.line.rect.minY + 0.012 } ?? false
            let region = ExamRegion(
                number: anchor.number,
                bounds: box,
                continuationBounds: continuation,
                needsReview: anchor.recovered || jumps || crossesGutter || overlapsNext || continuation != nil,
                kind: .question
            )
            positioned.append(PositionedRegion(column: anchor.column, sortY: box.minY, region: region))
        }

        // 2. Unnumbered section blocks (e.g. "三、照样子…" with only (1)(2)(3)) & shared reading passages
        let supplemental = sectionBlocksAndPassages(in: columns, anchors: anchors, inkMap: inkMap)
        positioned.append(contentsOf: supplemental)

        // 3. Preserve strict reading order: column -> vertical position
        positioned.sort { lhs, rhs in
            if lhs.column != rhs.column { return lhs.column < rhs.column }
            return lhs.sortY < rhs.sortY
        }
        return positioned.map(\.region)
    }

    /// Detects two common Chinese/English exam patterns that standard numbered-anchor splitting misses:
    /// (a) A major section with NO top-level 1./2. anchors (e.g., word fill-in + (1)(2)(3)) -> emitted as `.sectionBlock`
    /// (b) A major section with a multi-line reading passage / classical text + notes between its header and Q1 -> emitted as `.readingPassage`
    private static func sectionBlocksAndPassages(
        in columns: [Column],
        anchors: [Anchor],
        inkMap: InkProjectionMap?
    ) -> [PositionedRegion] {
        var extras: [PositionedRegion] = []

        for (colIndex, column) in columns.enumerated() {
            let sectionHeaders = column.lines.filter(\.section).sorted { $0.rect.minY < $1.rect.minY }
            guard !sectionHeaders.isEmpty else { continue }
            let colAnchors = anchors.filter { $0.column == colIndex }.sorted { $0.line.rect.minY < $1.line.rect.minY }

            for (sIdx, header) in sectionHeaders.enumerated() {
                let nextHeaderY = sectionHeaders[safe: sIdx + 1]?.rect.minY ?? 0.96
                let spanAnchors = colAnchors.filter {
                    $0.line.rect.midY > header.rect.maxY && $0.line.rect.midY < nextHeaderY
                }

                if spanAnchors.isEmpty {
                    // Case A: Entire major section has no 1./2. numbered anchors (e.g. fill-in + (1)(2)(3))
                    let spanLines = column.lines.filter { line in
                        line.rect.midY >= header.rect.minY - 0.004
                            && line.rect.midY < nextHeaderY - 0.005
                            && (line.rect.midY < 0.93 || Int(line.text) == nil)
                            && line.rect.minX < column.right - 0.025
                    }
                    let contentBelowHeader = spanLines.filter { $0.rect.minY > header.rect.maxY }
                    guard contentBelowHeader.count >= 2 else { continue }

                    let top = max(0, header.rect.minY - 0.008)
                    let baselineEnd = spanLines.map(\.rect.maxY).max() ?? header.rect.maxY
                    let bottomLimit = min(0.97, nextHeaderY - 0.006)
                    let bottom = min(bottomLimit, max(baselineEnd + 0.012, top + 0.05))
                    let textBox = bounds(in: column, lines: spanLines, top: top, bottom: bottom)
                    let box = inkMap?.expandedBounds(
                        initial: textBox,
                        columnLeft: column.left,
                        columnRight: column.right,
                        topLimit: top,
                        bottomLimit: bottomLimit,
                        allowBottomExpansion: true
                    ) ?? textBox

                    let label = shortSectionLabel(from: header.text, suffix: "整题")
                    let region = ExamRegion(
                        number: sIdx + 1,
                        bounds: box,
                        needsReview: false,
                        kind: .sectionBlock,
                        title: label
                    )
                    extras.append(PositionedRegion(column: colIndex, sortY: box.minY, region: region))
                } else if let firstAnchor = spanAnchors.first {
                    // Case B: Shared reading passage between section header and its first numbered question
                    let passageBottomLimit = firstAnchor.line.rect.minY - 0.006
                    let passageLines = column.lines.filter { line in
                        line.rect.midY >= header.rect.minY - 0.004
                            && line.rect.midY < passageBottomLimit
                            && line.rect.minX < column.right - 0.025
                    }
                    let bodyBelowHeader = passageLines.filter {
                        $0.rect.minY > header.rect.maxY && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
                    }
                    let passageSpanHeight = passageBottomLimit - header.rect.minY
                    guard bodyBelowHeader.count >= 3, passageSpanHeight >= 0.065 else { continue }

                    let top = max(0, header.rect.minY - 0.008)
                    let baselineEnd = passageLines.map(\.rect.maxY).max() ?? header.rect.maxY
                    let bottom = min(passageBottomLimit, baselineEnd + 0.008)
                    let textBox = bounds(in: column, lines: passageLines, top: top, bottom: bottom)
                    let box = inkMap?.expandedBounds(
                        initial: textBox,
                        columnLeft: column.left,
                        columnRight: column.right,
                        topLimit: top,
                        bottomLimit: passageBottomLimit,
                        allowBottomExpansion: false
                    ) ?? textBox

                    let label = shortSectionLabel(from: header.text, suffix: "阅读材料")
                    let region = ExamRegion(
                        number: 0,
                        bounds: box,
                        needsReview: false,
                        kind: .readingPassage,
                        title: label
                    )
                    extras.append(PositionedRegion(column: colIndex, sortY: box.minY, region: region))
                }
            }
        }
        return extras
    }

    private static func shortSectionLabel(from headerText: String, suffix: String) -> String {
        let trimmed = headerText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first, "一二三四五六七八九十".contains(first) {
            return "\(first)、\(suffix)"
        }
        if let range = trimmed.range(of: #"^(Part|Section)\s+[A-Z0-9]+"#, options: [.regularExpression, .caseInsensitive]) {
            return "\(trimmed[range]) \(suffix)"
        }
        return suffix
    }

    private static func continuationBounds(
        in column: Column, after anchor: Anchor, tail: Line, before next: Anchor?,
        pageTop: CGFloat, pageHeight: CGFloat, inkMap: InkProjectionMap?
    ) -> CGRect? {
        if let next, next.sectionIndex == anchor.sectionIndex, next.number != anchor.number + 1 { return nil }
        let limit = next.map { $0.line.rect.minY - 0.002 } ?? 0.98
        let prefix = column.lines.filter { $0.rect.midY < limit }
        guard !prefix.contains(where: { $0.section || $0.numbered != nil }) else { return nil }
        let body = prefix.filter { $0.bodyText || $0.subquestion }
        guard body.count >= 2,
              let first = body.map(\.rect.minY).min(), first <= pageTop + pageHeight * 0.20,
              let last = body.map(\.rect.maxY).max(), last - first >= 0.045 else { return nil }

        let tailEnd = tail.text.trimmingCharacters(in: .whitespacesAndNewlines).last
        let wrapsSentence = next != nil && tailEnd.map { !"。！？；：.!?;:".contains($0) } == true
        guard body.contains(where: \.subquestion) || wrapsSentence else { return nil }
        let top = max(0, first - 0.012)
        let bottom = min(limit, last + 0.012)
        let textBox = bounds(in: column, lines: body, top: top, bottom: bottom)
        return inkMap?.expandedBounds(
            initial: textBox,
            columnLeft: column.left,
            columnRight: column.right,
            topLimit: top,
            bottomLimit: bottom,
            allowBottomExpansion: false
        ) ?? textBox
    }

    private static func bounds(in column: Column, lines: [Line], top: CGFloat, bottom: CGFloat) -> CGRect {
        let leftmost = lines.map(\.rect.minX).min() ?? column.left
        let rightmost = lines.map(\.rect.maxX).max() ?? column.right
        let inset = min(0.010, max(0.002, leftmost - column.left - 0.006))
        let left = max(column.left + inset, leftmost - 0.019)
        let right = min(column.right, max(rightmost + 0.013, left + 0.09))
        return CGRect(x: left, y: top, width: right - left, height: max(0.025, bottom - top))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
