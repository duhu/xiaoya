import CoreGraphics
import CoreImage
import Foundation

// MARK: - Print-Ready Figure Cleaning (Paper Whitening, Red-Ink Removal, Auto White-Margin Trim)

public enum ExamFigureCleanMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case colorWhitePaper = "彩色净白底"
    case grayscalePrint = "黑白线稿增强"
    case original = "保留原图"

    public var id: String { rawValue }
}

public struct ExamFigureCleanOptions: Equatable, Sendable {
    public var mode: ExamFigureCleanMode
    public var removeRedInk: Bool
    public var autoTrimWhiteMargins: Bool

    public init(
        mode: ExamFigureCleanMode = .colorWhitePaper,
        removeRedInk: Bool = false,
        autoTrimWhiteMargins: Bool = true
    ) {
        self.mode = mode
        self.removeRedInk = removeRedInk
        self.autoTrimWhiteMargins = autoTrimWhiteMargins
    }
}

public enum ExamFigureCleaner {
    private static let ciContext = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])

    private final class PreviewCacheBox: @unchecked Sendable {
        let cache: NSCache<NSString, CGImage> = {
            let c = NSCache<NSString, CGImage>()
            c.countLimit = 160
            return c
        }()
    }

    private static let previewCache = PreviewCacheBox()

    /// Fast cached preview cleaner for SwiftUI card thumbnails so redraws avoid repeated CoreImage passes.
    public static func cleanPreviewCached(
        cacheKey: String,
        image: CGImage,
        options: ExamFigureCleanOptions = ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: true)
    ) -> CGImage {
        let nsKey = cacheKey as NSString
        if let cached = previewCache.cache.object(forKey: nsKey) {
            return cached
        }
        let cleaned = clean(image, options: options)
        previewCache.cache.setObject(cleaned, forKey: nsKey)
        return cleaned
    }

    /// Cleans a cropped exam figure so gray/yellow phone-captured paper blends seamlessly into white A4 PDF paper.
    public static func clean(_ image: CGImage, options: ExamFigureCleanOptions = ExamFigureCleanOptions()) -> CGImage {
        guard options.mode != .original || options.removeRedInk else {
            return image
        }
        let width = image.width
        let height = image.height
        guard width > 2, height > 2 else { return image }

        // 1. Render source image into RGBA8 buffer
        guard let pixels = renderRGBA(image, width: width, height: height) else { return image }

        // 2. Build a smooth low-frequency local paper background map (handles uneven desk lighting/shadows)
        let bgPixels = makeLocalPaperBackground(from: image, targetWidth: width, targetHeight: height)

        // 3. Process pixels: flatten illumination, snap paper background to pure #FFFFFF, optional red-ink removal
        var output = pixels
        let count = width * height
        let isGrayscale = (options.mode == .grayscalePrint)
        let shouldWhiten = (options.mode != .original)
        let shouldRemoveRed = options.removeRedInk

        for i in 0..<count {
            let offset = i * 4
            var r = Float(output[offset]) / 255.0
            var g = Float(output[offset + 1]) / 255.0
            var b = Float(output[offset + 2]) / 255.0

            if shouldRemoveRed {
                let maxGB = max(g, b)
                let redExcess = r - maxGB
                if r > 0.38 && redExcess > 0.14 && maxGB < 0.72 {
                    // Smoothly lift red teacher pen marks back toward pure white paper
                    let strength = min(1.0, (redExcess - 0.14) / 0.14)
                    r = r + (1.0 - r) * strength
                    g = g + (1.0 - g) * strength
                    b = b + (1.0 - b) * strength
                }
            }

            if shouldWhiten {
                let bgR: Float
                let bgG: Float
                let bgB: Float
                if let bg = bgPixels {
                    bgR = max(0.35, Float(bg[offset]) / 255.0)
                    bgG = max(0.35, Float(bg[offset + 1]) / 255.0)
                    bgB = max(0.35, Float(bg[offset + 2]) / 255.0)
                } else {
                    bgR = 0.86
                    bgG = 0.85
                    bgB = 0.83
                }

                // Illumination-normalized channels relative to local paper white
                var nr = min(1.0, r / bgR)
                var ng = min(1.0, g / bgG)
                var nb = min(1.0, b / bgB)

                if shouldRemoveRed {
                    let normMaxGB = max(ng, nb)
                    let normRedExcess = nr - normMaxGB
                    if nr > 0.36 && normRedExcess > 0.12 && normMaxGB < 0.78 {
                        let strength = min(1.0, (normRedExcess - 0.12) / 0.12)
                        nr = nr + (1.0 - nr) * strength
                        ng = ng + (1.0 - ng) * strength
                        nb = nb + (1.0 - nb) * strength
                    }
                }

                let lum = 0.299 * nr + 0.587 * ng + 0.114 * nb
                let chroma = max(nr, max(ng, nb)) - min(nr, min(ng, nb))

                if isGrayscale {
                    // Crisp laser-printer line art: snap > 0.82 to pure white, darken strokes cleanly
                    let mapped: Float
                    if lum >= 0.82 {
                        mapped = 1.0
                    } else if lum <= 0.25 {
                        mapped = lum * 0.55
                    } else {
                        let t = (lum - 0.25) / (0.82 - 0.25)
                        // Smooth S-curve favoring clean dark ink & pure white background
                        mapped = 0.1375 + (1.0 - 0.1375) * (t * t * (3.0 - 2.0 * t))
                    }
                    nr = mapped
                    ng = mapped
                    nb = mapped
                } else {
                    // Color white-paper mode: snap low-chroma bright paper pixels to pure #FFFFFF,
                    // while preserving vibrant textbook illustrations & crisp black outlines
                    if lum >= 0.89 && chroma < 0.13 {
                        nr = 1.0
                        ng = 1.0
                        nb = 1.0
                    } else if lum >= 0.78 && chroma < 0.12 {
                        let t = (lum - 0.78) / (0.89 - 0.78)
                        let lift = t * t
                        nr = nr + (1.0 - nr) * lift
                        ng = ng + (1.0 - ng) * lift
                        nb = nb + (1.0 - nb) * lift
                    } else {
                        // Gentle contrast & saturation polish for printed illustrations
                        let contrast: Float = 1.08
                        nr = max(0, min(1, (nr - 0.5) * contrast + 0.5))
                        ng = max(0, min(1, (ng - 0.5) * contrast + 0.5))
                        nb = max(0, min(1, (nb - 0.5) * contrast + 0.5))
                    }
                }

                r = nr
                g = ng
                b = nb
            }

            output[offset] = UInt8(max(0, min(255, Int((r * 255.0).rounded()))))
            output[offset + 1] = UInt8(max(0, min(255, Int((g * 255.0).rounded()))))
            output[offset + 2] = UInt8(max(0, min(255, Int((b * 255.0).rounded()))))
            output[offset + 3] = 255
        }

        guard let cleaned = makeCGImage(from: output, width: width, height: height) else {
            return image
        }

        if options.autoTrimWhiteMargins && shouldWhiten {
            return trimWhiteMargins(cleaned, pixels: output, width: width, height: height) ?? cleaned
        }
        return cleaned
    }

    // MARK: - Helpers

    private static func makeLocalPaperBackground(from image: CGImage, targetWidth: Int, targetHeight: Int) -> [UInt8]? {
        // Estimate local paper tone using a heavily blurred morphological-max downsampled pass via CoreImage
        let ci = CIImage(cgImage: image)
        let maxDim = max(targetWidth, targetHeight)
        let smallScale = min(1.0, 48.0 / CGFloat(max(1, maxDim)))
        let smallW = max(4, Int((CGFloat(targetWidth) * smallScale).rounded()))
        let smallH = max(4, Int((CGFloat(targetHeight) * smallScale).rounded()))

        // Downsample -> MorphologyMaximum (removes dark text/lines leaving paper tone) -> GaussianBlur -> Upsample
        let downsampled = ci.transformed(by: CGAffineTransform(scaleX: CGFloat(smallW) / CGFloat(targetWidth),
                                                               y: CGFloat(smallH) / CGFloat(targetHeight)))
        let dilated = downsampled
            .clampedToExtent()
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 4.0])
            .applyingGaussianBlur(sigma: 3.5)
            .cropped(to: CGRect(x: 0, y: 0, width: smallW, height: smallH))

        guard let smallCG = ciContext.createCGImage(dilated, from: CGRect(x: 0, y: 0, width: smallW, height: smallH)) else {
            return nil
        }
        return renderRGBA(smallCG, width: targetWidth, height: targetHeight)
    }

    private static func trimWhiteMargins(_ image: CGImage, pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            let rowStart = y * width * 4
            for x in 0..<width {
                let off = rowStart + x * 4
                let r = pixels[off]
                let g = pixels[off + 1]
                let b = pixels[off + 2]
                if r < 242 || g < 242 || b < 242 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX > minX, maxY > minY else { return nil }
        let pad = max(4, min(12, max(width, height) / 60))
        let cropX = max(0, minX - pad)
        let cropY = max(0, minY - pad)
        let cropMaxX = min(width, maxX + 1 + pad)
        let cropMaxY = min(height, maxY + 1 + pad)
        let cropRect = CGRect(x: cropX, y: cropY, width: cropMaxX - cropX, height: cropMaxY - cropY)
        guard cropRect.width >= 16, cropRect.height >= 16,
              cropRect.width < CGFloat(width) || cropRect.height < CGFloat(height) else {
            return nil
        }
        return image.cropping(to: cropRect)
    }

    private static func renderRGBA(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 255, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let ok = buffer.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? buffer : nil
    }

    private static func makeCGImage(from pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
