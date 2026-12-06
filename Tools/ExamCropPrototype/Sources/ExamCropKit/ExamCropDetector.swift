import CoreGraphics
import CoreImage
import CoreML
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Coordinates are normalized with the origin at the top left of the upright photo.
public struct ExamRegion: Identifiable, Codable, Sendable {
    public let id: UUID
    public var number: Int
    public var bounds: CGRect
    public var needsReview: Bool

    public init(number: Int, bounds: CGRect, needsReview: Bool = false) {
        id = UUID()
        self.number = number
        self.bounds = bounds
        self.needsReview = needsReview
    }
}

public struct ExamCropPage: Sendable {
    public let image: CGImage
    public let regions: [ExamRegion]
    public let elapsed: TimeInterval

    public func crop(_ region: ExamRegion) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let bounds = region.bounds
        let pixels = CGRect(x: bounds.minX * w, y: bounds.minY * h,
                            width: bounds.width * w, height: bounds.height * h).integral
        let clipped = pixels.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return clipped.isEmpty ? nil : image.cropping(to: clipped)
    }

    public func export(_ regions: [ExamRegion], to folder: URL, basename: String) throws -> URL {
        let files = FileManager.default
        let preferred = folder.appending(path: "\(basename)-逐题", directoryHint: .isDirectory)
        let target = files.fileExists(atPath: preferred.path)
            ? folder.appending(path: "\(basename)-逐题-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
            : preferred
        try files.createDirectory(at: target, withIntermediateDirectories: false)
        for (index, region) in regions.enumerated() {
            let name = String(format: "%02d-第%d题.png", index + 1, region.number)
            let url = target.appending(path: name)
            guard let image = crop(region),
                  let sink = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw ExamCropError.exportFailed(name) }
            CGImageDestinationAddImage(sink, image, nil)
            guard CGImageDestinationFinalize(sink) else { throw ExamCropError.exportFailed(name) }
        }
        return target
    }
}

public enum ExamCropError: LocalizedError {
    case invalidImage
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImage: return "无法打开这张图片。请选择一张试卷照片。"
        case .exportFailed(let name): return "无法导出 \(name)。"
        }
    }
}

public enum ExamCropDetector {
    private struct Line {
        let text: String
        let rect: CGRect

        var numbered: Int? {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let digits = normalized.prefix(while: { $0.isASCII && $0.isNumber })
            guard (1...3).contains(digits.count), let suffix = normalized.dropFirst(digits.count).first,
                  ".．、:：".contains(suffix) else { return nil }
            return Int(digits)
        }

        var section: Bool {
            text.range(of: #"^第\s*\d+\s*关|^[一二三四五六七八九十]+[、．]"#,
                       options: .regularExpression) != nil
        }
    }

    private struct Column {
        let left: CGFloat
        let right: CGFloat
        let lines: [Line]
    }

    private struct Anchor {
        let number: Int
        let column: Int
        let line: Line
        let recovered: Bool
    }

    public static func scan(_ file: URL) throws -> ExamCropPage {
        let start = ContinuousClock.now
        let image = try uprightImage(file)
        let full = try recognize(image)
        let columns = columns(for: full)
        var anchors = anchors(in: columns)
        try recoverGaps(in: &anchors, columns: columns, image: image)
        let regions = regions(in: columns, anchors: anchors)
        let duration = start.duration(to: .now).components
        let elapsed = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        return ExamCropPage(image: image, regions: regions, elapsed: elapsed)
    }

    private static func uprightImage(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ExamCropError.invalidImage }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let value = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.int32Value ?? 1
        guard value != 1 else { return image }
        let oriented = CIImage(cgImage: image).oriented(forExifOrientation: value)
        guard let output = CIContext().createCGImage(oriented, from: oriented.extent) else {
            throw ExamCropError.invalidImage
        }
        return output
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
        request.minimumTextHeight = 0.012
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
        let body = lines.filter { $0.rect.width >= 0.095 && $0.text.count >= 4 && $0.rect.midY > 0.10 }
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

    private static func anchors(in columns: [Column]) -> [Anchor] {
        var result: [Anchor] = []
        for (index, column) in columns.enumerated() {
            let candidates = column.lines.filter { $0.numbered != nil && $0.rect.midY < 0.96 }
            let left = candidates.map(\.rect.minX).min() ?? column.left
            for line in candidates.sorted(by: { $0.rect.minY < $1.rect.minY }) {
                guard let number = line.numbered, line.rect.minX <= left + 0.065,
                      !result.contains(where: { $0.number == number }) else { continue }
                result.append(Anchor(number: number, column: index, line: line, recovered: false))
            }
        }
        return result
    }

    private static func recoverGaps(in anchors: inout [Anchor], columns: [Column], image: CGImage) throws {
        let primary = anchors
        for (previous, next) in zip(primary, primary.dropFirst()) {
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
                    let number = line.numbered ?? Int(line.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    guard let number, missing.contains(number), abs(line.rect.minX - leftEdge) < 0.035,
                          !anchors.contains(where: { $0.number == number }) else { continue }
                    anchors.append(Anchor(number: number, column: index, line: line, recovered: true))
                }
            }
        }
        anchors.sort { lhs, rhs in
            if lhs.column != rhs.column { return lhs.column < rhs.column }
            return lhs.line.rect.minY < rhs.line.rect.minY
        }
    }

    private static func regions(in columns: [Column], anchors: [Anchor]) -> [ExamRegion] {
        anchors.enumerated().map { index, anchor in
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
            let top = max(0, anchor.line.rect.minY - lead)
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
                bottom = endLimit
            } else {
                bottom = min(0.99, baselineEnd + 0.019)
            }
            let leftmost = min(anchor.line.rect.minX, lines.map(\.rect.minX).min() ?? 1)
            let rightmost = lines.map(\.rect.maxX).max() ?? anchor.line.rect.maxX
            let inset = min(0.010, max(0.002, leftmost - column.left - 0.006))
            let left = max(column.left + inset, leftmost - 0.019)
            let right = min(column.right, max(rightmost + 0.013, left + 0.09))
            let box = CGRect(x: left, y: top, width: right - left, height: max(0.025, bottom - top))
            let jumps = next.map { $0.number != anchor.number + 1 } ?? false
            let crossesGutter = column.right < 1 && lines.contains { $0.rect.maxX > column.right + 0.012 }
            return ExamRegion(number: anchor.number, bounds: box,
                              needsReview: anchor.recovered || jumps || crossesGutter)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
