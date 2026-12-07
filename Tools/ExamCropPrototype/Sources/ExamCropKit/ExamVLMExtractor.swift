import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Structured Clean Exam Document Models (VLM Extraction)

public struct ExamNormalizedBox: Codable, Equatable, Sendable {
    public var x1: Double
    public var y1: Double
    public var x2: Double
    public var y2: Double

    public init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    public init(rect: CGRect) {
        self.x1 = Double(max(0, min(1, rect.minX)))
        self.y1 = Double(max(0, min(1, rect.minY)))
        self.x2 = Double(max(0, min(1, rect.maxX)))
        self.y2 = Double(max(0, min(1, rect.maxY)))
    }

    public var cgRect: CGRect {
        CGRect(x: x1, y: y1, width: max(0.015, x2 - x1), height: max(0.015, y2 - y1))
    }
}

public struct ExamExtractedPassage: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var section: String
    public var title: String
    public var content: String

    public init(id: String, section: String = "", title: String = "", content: String) {
        self.id = id
        self.section = section
        self.title = title
        self.content = content
    }
}

public struct ExamExtractedQuestion: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var section: String
    public var sectionTitle: String
    public var number: String
    public var type: String
    public var stem: String
    public var options: [String]
    public var passageId: String?
    public var questionBox: ExamNormalizedBox?
    public var figureBoxes: [ExamNormalizedBox]
    public var isIncluded: Bool

    private enum CodingKeys: String, CodingKey {
        case id, section, sectionTitle, number, type, stem, options, passageId, questionBox, figureBoxes, isIncluded
    }

    public init(
        id: String,
        section: String = "",
        sectionTitle: String = "",
        number: String = "",
        type: String = "题目",
        stem: String,
        options: [String] = [],
        passageId: String? = nil,
        questionBox: ExamNormalizedBox? = nil,
        figureBoxes: [ExamNormalizedBox] = [],
        isIncluded: Bool = true
    ) {
        self.id = id
        self.section = section
        self.sectionTitle = sectionTitle
        self.number = number
        self.type = type
        self.stem = stem
        self.options = options
        self.passageId = passageId
        self.questionBox = questionBox
        self.figureBoxes = figureBoxes
        self.isIncluded = isIncluded
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        section = try c.decodeIfPresent(String.self, forKey: .section) ?? ""
        sectionTitle = try c.decodeIfPresent(String.self, forKey: .sectionTitle) ?? ""
        number = try c.decodeIfPresent(String.self, forKey: .number) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "题目"
        stem = try c.decode(String.self, forKey: .stem)
        options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
        passageId = try c.decodeIfPresent(String.self, forKey: .passageId)
        questionBox = try c.decodeIfPresent(ExamNormalizedBox.self, forKey: .questionBox)
        figureBoxes = try c.decodeIfPresent([ExamNormalizedBox].self, forKey: .figureBoxes) ?? []
        isIncluded = try c.decodeIfPresent(Bool.self, forKey: .isIncluded) ?? true
    }

    public var displayHeader: String {
        let prefix = section.isEmpty ? "" : "\(section)·"
        if number.isEmpty {
            return prefix.isEmpty ? type : "\(prefix)\(type)"
        }
        return "\(prefix)第 \(number) 题"
    }

    public func plainText(passage: ExamExtractedPassage? = nil) -> String {
        var lines: [String] = []
        if let passage {
            if !passage.title.isEmpty { lines.append("【\(passage.title)】") }
            lines.append(passage.content)
            lines.append("")
        }
        let numPrefix = number.isEmpty ? "" : "\(number). "
        lines.append("\(numPrefix)\(stem)")
        for opt in options {
            lines.append("  \(opt)")
        }
        return lines.joined(separator: "\n")
    }
}

public struct ExamExtractedDocument: Codable, Equatable, Sendable {
    public let modelName: String
    public let modelId: String
    public let durationMs: Int
    public var passages: [ExamExtractedPassage]
    public var questions: [ExamExtractedQuestion]

    public init(
        modelName: String,
        modelId: String,
        durationMs: Int,
        passages: [ExamExtractedPassage],
        questions: [ExamExtractedQuestion]
    ) {
        self.modelName = modelName
        self.modelId = modelId
        self.durationMs = durationMs
        self.passages = passages
        self.questions = questions
    }
}

public struct ExamCloudCutRegion: Codable, Equatable, Sendable {
    public let number: Int
    public let bounds: ExamNormalizedBox
    public let continuationBounds: ExamNormalizedBox?

    public init(number: Int, bounds: ExamNormalizedBox, continuationBounds: ExamNormalizedBox? = nil) {
        self.number = number
        self.bounds = bounds
        self.continuationBounds = continuationBounds
    }

    public func toExamRegion() -> ExamRegion {
        ExamRegion(
            number: number,
            bounds: bounds.cgRect,
            continuationBounds: continuationBounds?.cgRect,
            needsReview: false,
            kind: .question
        )
    }
}

public struct ExamCloudCutDocument: Codable, Equatable, Sendable {
    public let modelName: String
    public let modelId: String
    public let durationMs: Int
    public let regions: [ExamCloudCutRegion]

    public init(modelName: String, modelId: String, durationMs: Int, regions: [ExamCloudCutRegion]) {
        self.modelName = modelName
        self.modelId = modelId
        self.durationMs = durationMs
        self.regions = regions
    }

    public var examRegions: [ExamRegion] {
        regions.map { $0.toExamRegion() }
    }
}

public enum ExamCloudCutError: LocalizedError, Equatable {
    case notConfigured
    case encodingFailed
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "后台未启用云端教育 OCR 切题服务。"
        case .encodingFailed:
            return "无法编码试卷图片。"
        case .serverError(let msg):
            return msg
        }
    }
}

public enum ExamVLMError: LocalizedError {
    case notConfigured
    case encodingFailed
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "未连接到小芽平台视觉模型。请先从小芽学习桌面打开本工具，并在后台「模型管理」启用视觉理解 (VLM) 模型。"
        case .encodingFailed:
            return "无法编码试卷图片。"
        case .serverError(let msg):
            return msg
        }
    }
}

// MARK: - Platform VLM Extraction Client

public enum ExamVLMExtractor {
    public static var isConfigured: Bool {
        endpointCredentials() != nil
    }

    static func endpointCredentials() -> (url: URL, authorization: String)? {
        let env = ProcessInfo.processInfo.environment
        guard let rawURL = env["XIAOYA_EXAM_EXTRACT_URL"],
              let url = URL(string: rawURL),
              let auth = env["XIAOYA_EXAM_EXTRACT_AUTH"],
              !auth.isEmpty else {
            return nil
        }
        return (url, auth)
    }

    static func cutEndpointURL(from extractURL: URL) -> URL? {
        guard var components = URLComponents(url: extractURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        if components.path.hasSuffix("/extract") {
            components.path = String(components.path.dropLast("/extract".count)) + "/cut"
            return components.url
        }
        return nil
    }

    static func cutEndpointCredentials() -> (url: URL, authorization: String)? {
        let env = ProcessInfo.processInfo.environment
        if let rawURL = env["XIAOYA_EXAM_CUT_URL"],
           let url = URL(string: rawURL),
           let auth = env["XIAOYA_EXAM_EXTRACT_AUTH"],
           !auth.isEmpty {
            return (url, auth)
        }
        guard let base = endpointCredentials(), let cutURL = cutEndpointURL(from: base.url) else {
            return nil
        }
        return (cutURL, base.authorization)
    }

    /// Calls the platform's fast cloud Education OCR question-cutting endpoint (`RecognizeEduPaperCut`).
    public static func cutRegions(from page: ExamCropPage) async throws -> ExamCloudCutDocument {
        guard let creds = cutEndpointCredentials() else {
            throw ExamCloudCutError.notConfigured
        }
        guard let jpegData = encodeUploadJPEG(from: page.previewImage, maxEdge: 1600, quality: 0.80) else {
            throw ExamCloudCutError.encodingFailed
        }

        var request = URLRequest(url: creds.url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue(creds.authorization, forHTTPHeaderField: "Authorization")
        request.httpBody = jpegData

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExamCloudCutError.serverError("平台返回了无效响应。")
        }
        if http.statusCode == 404 || http.statusCode == 409 {
            throw ExamCloudCutError.notConfigured
        }
        if http.statusCode != 200 {
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) {
                throw ExamCloudCutError.serverError(envelope.error.message)
            }
            throw ExamCloudCutError.serverError("云端教育 OCR 切题失败（HTTP \(http.statusCode)）。")
        }
        return try JSONDecoder().decode(ExamCloudCutDocument.self, from: data)
    }

    /// Compresses the rectified preview image to a crisp JPEG (maxEdge 1280) and calls the platform VLM proxy.
    public static func extract(from page: ExamCropPage) async throws -> ExamExtractedDocument {
        try await extract(image: page.previewImage)
    }

    /// Crops a single question region from the full-resolution page and extracts clean text via VLM (~2s, minimal tokens).
    /// Any returned figure boxes are remapped from the region's local space back to full-page normalized coordinates.
    public static func extractSingleRegion(_ region: ExamRegion, from page: ExamCropPage) async throws -> ExamExtractedDocument {
        guard let cropped = page.crop(region) else {
            throw ExamVLMError.encodingFailed
        }
        var doc = try await extract(image: cropped)
        let prefix = "reg_\(region.number)_\(UUID().uuidString.prefix(6))"
        let remapPassageIds = Dictionary(uniqueKeysWithValues: doc.passages.map { ($0.id, "\(prefix)_\($0.id)") })
        doc.passages = doc.passages.map { p in
            ExamExtractedPassage(id: remapPassageIds[p.id] ?? p.id, section: p.section, title: p.title, content: p.content)
        }
        doc.questions = doc.questions.enumerated().map { idx, q in
            let remappedFigs: [ExamNormalizedBox]
            if region.continuationBounds == nil {
                remappedFigs = q.figureBoxes.map { remapRegionBox($0, inside: region.bounds) }
            } else {
                remappedFigs = []
            }
            return ExamExtractedQuestion(
                id: "\(prefix)_q\(idx + 1)",
                section: q.section,
                sectionTitle: q.sectionTitle,
                number: q.number.isEmpty ? "\(region.number)" : q.number,
                type: q.type,
                stem: q.stem,
                options: q.options,
                passageId: q.passageId.flatMap { remapPassageIds[$0] },
                questionBox: ExamNormalizedBox(rect: region.bounds),
                figureBoxes: remappedFigs,
                isIncluded: true
            )
        }
        return doc
    }

    static func remapRegionBox(_ localBox: ExamNormalizedBox, inside regionRect: CGRect) -> ExamNormalizedBox {
        let rx = Double(regionRect.minX)
        let ry = Double(regionRect.minY)
        let rw = Double(regionRect.width)
        let rh = Double(regionRect.height)
        return ExamNormalizedBox(
            x1: max(0, min(1, rx + localBox.x1 * rw)),
            y1: max(0, min(1, ry + localBox.y1 * rh)),
            x2: max(0, min(1, rx + localBox.x2 * rw)),
            y2: max(0, min(1, ry + localBox.y2 * rh))
        )
    }

    private static func extract(image: CGImage) async throws -> ExamExtractedDocument {
        guard let creds = endpointCredentials() else {
            throw ExamVLMError.notConfigured
        }
        guard let jpegData = encodeUploadJPEG(from: image, maxEdge: 1280, quality: 0.78) else {
            throw ExamVLMError.encodingFailed
        }

        var request = URLRequest(url: creds.url)
        request.httpMethod = "POST"
        request.timeoutInterval = 85
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue(creds.authorization, forHTTPHeaderField: "Authorization")
        request.httpBody = jpegData

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 85
        config.timeoutIntervalForResource = 90
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ExamVLMError.serverError("平台返回了无效响应。")
        }
        if http.statusCode != 200 {
            if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) {
                throw ExamVLMError.serverError(envelope.error.message)
            }
            if http.statusCode == 404 {
                throw ExamVLMError.serverError("当前连接的小芽后台尚未部署试卷 AI 净题接口（HTTP 404）。")
            }
            throw ExamVLMError.serverError("视觉模型提取失败（HTTP \(http.statusCode)）。")
        }
        return try JSONDecoder().decode(ExamExtractedDocument.self, from: data)
    }

    /// Rotates a CGImage 90 degrees clockwise and returns high-quality JPEG bytes for reloading as an upright ExamCropPage.
    public static func rotateClockwiseJPEGData(from page: ExamCropPage) -> Data? {
        let src = page.image
        let newW = src.height
        let newH = src.width
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil, width: newW, height: newH, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.interpolationQuality = .high
        // CoreGraphics origin is bottom-left: translate to (0, newH) and rotate -90 deg (clockwise visually)
        ctx.translateBy(x: 0, y: CGFloat(newH))
        ctx.rotate(by: -.pi / 2)
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
        guard let rotated = ctx.makeImage() else { return nil }
        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, rotated, [kCGImageDestinationLossyCompressionQuality: 0.90] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buffer as Data
    }

    private struct ErrorEnvelope: Decodable {
        struct Detail: Decodable { let code: String; let message: String }
        let error: Detail
    }

    private static func encodeUploadJPEG(from image: CGImage, maxEdge: Int, quality: CGFloat) -> Data? {
        let w = image.width
        let h = image.height
        let longest = max(w, h)
        let targetImage: CGImage
        if longest > maxEdge {
            let scale = CGFloat(maxEdge) / CGFloat(longest)
            let nw = max(1, Int((CGFloat(w) * scale).rounded()))
            let nh = max(1, Int((CGFloat(h) * scale).rounded()))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                    data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: nw, height: nh))
            guard let scaled = ctx.makeImage() else { return nil }
            targetImage = scaled
        } else {
            targetImage = image
        }

        let buffer = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let opts = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(dest, targetImage, opts)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buffer as Data
    }
}

// MARK: - Clean Document Exporters (Markdown + High-Res Figures & Printable A4 Redo PDF)

public enum ExamDocumentExporter {
    public struct ExportSheetInput: Sendable {
        public let title: String
        public let page: ExamCropPage
        public let document: ExamExtractedDocument

        public init(title: String, page: ExamCropPage, document: ExamExtractedDocument) {
            self.title = title
            self.page = page
            self.document = document
        }
    }

    /// Crops a normalized figure box from the full-resolution rectified original image.
    public static func cropFigure(_ box: ExamNormalizedBox, from page: ExamCropPage) -> CGImage? {
        let original = page.image
        let w = CGFloat(original.width)
        let h = CGFloat(original.height)
        let rect = box.cgRect
        let pixels = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h).integral
        let clipped = pixels.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return clipped.isEmpty ? nil : original.cropping(to: clipped)
    }

    /// Exports selected clean questions + shared passages from one page as Markdown + high-res figure PNGs.
    public static func exportMarkdownBundle(
        document: ExamExtractedDocument,
        page: ExamCropPage,
        to folder: URL,
        basename: String
    ) throws -> URL {
        try exportCombinedMarkdownBundle(
            sheets: [ExportSheetInput(title: "", page: page, document: document)],
            to: folder,
            basename: basename
        )
    }

    /// Exports selected clean questions across one or more exam pages into a single Markdown bundle + figures folder.
    public static func exportCombinedMarkdownBundle(
        sheets: [ExportSheetInput],
        to folder: URL,
        basename: String
    ) throws -> URL {
        let fm = FileManager.default
        let preferred = folder.appending(path: "\(basename)-净题整理", directoryHint: .isDirectory)
        let target = fm.fileExists(atPath: preferred.path)
            ? folder.appending(path: "\(basename)-净题整理-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
            : preferred
        try fm.createDirectory(at: target, withIntermediateDirectories: false)

        let activeSheets = sheets.filter { $0.document.questions.contains(where: \.isIncluded) }
        var figureIndex = 0
        let figuresDir = target.appending(path: "figures", directoryHint: .isDirectory)
        var md: [String] = ["# \(basename) · 错题重做整理", ""]

        for (sheetIndex, sheet) in activeSheets.enumerated() {
            if activeSheets.count > 1 {
                let heading = sheet.title.isEmpty ? "第 \(sheetIndex + 1) 页" : "第 \(sheetIndex + 1) 页 · \(sheet.title)"
                md.append("---")
                md.append("## \(heading)")
                md.append("")
            }
            let selected = sheet.document.questions.filter(\.isIncluded)
            let passageMap = Dictionary(uniqueKeysWithValues: sheet.document.passages.map { ($0.id, $0) })
            var emittedPassages: Set<String> = []
            var emittedSections: Set<String> = []

            for q in selected {
                if !q.sectionTitle.isEmpty && !emittedSections.contains(q.sectionTitle) {
                    emittedSections.insert(q.sectionTitle)
                    let prefix = q.section.isEmpty ? "" : "\(q.section)、"
                    md.append("### \(prefix)\(q.sectionTitle)")
                    md.append("")
                }
                if let pid = q.passageId, !emittedPassages.contains(pid), let passage = passageMap[pid] {
                    emittedPassages.insert(pid)
                    if !passage.title.isEmpty {
                        md.append("#### \(passage.title)")
                    }
                    for line in passage.content.components(separatedBy: .newlines) {
                        md.append("> \(line)")
                    }
                    md.append("")
                }
                let numLabel = q.number.isEmpty ? "" : "**\(q.number).** "
                md.append("\(numLabel)\(q.stem)")
                if !q.options.isEmpty {
                    md.append("")
                    for opt in q.options {
                        md.append("- \(opt)")
                    }
                }
                for box in q.figureBoxes {
                    if let cropped = cropFigure(box, from: sheet.page) {
                        if figureIndex == 0 {
                            try fm.createDirectory(at: figuresDir, withIntermediateDirectories: true)
                        }
                        figureIndex += 1
                        let filename = String(format: "fig-%02d.png", figureIndex)
                        let figURL = figuresDir.appending(path: filename)
                        if let sink = CGImageDestinationCreateWithURL(figURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
                            CGImageDestinationAddImage(sink, cropped, nil)
                            CGImageDestinationFinalize(sink)
                            md.append("")
                            md.append("![配图 \(figureIndex)](figures/\(filename))")
                        }
                    }
                }
                md.append("")
            }
        }

        let mdURL = target.appending(path: "\(basename)-净题整理.md")
        try md.joined(separator: "\n").write(to: mdURL, atomically: true, encoding: .utf8)
        return target
    }

    /// Exports selected clean questions + shared passages + cropped high-res figures from one page into a print-ready A4 PDF.
    public static func exportPrintableA4PDF(
        document: ExamExtractedDocument,
        page: ExamCropPage,
        to folder: URL,
        basename: String
    ) throws -> URL {
        try exportCombinedPrintableA4PDF(
            sheets: [ExportSheetInput(title: "", page: page, document: document)],
            to: folder,
            basename: basename
        )
    }

    /// Exports selected clean questions across one or more exam pages into a single print-ready A4 PDF.
    public static func exportCombinedPrintableA4PDF(
        sheets: [ExportSheetInput],
        to folder: URL,
        basename: String
    ) throws -> URL {
        let fm = FileManager.default
        let preferred = folder.appending(path: "\(basename)-错题重做卷.pdf")
        let target = fm.fileExists(atPath: preferred.path)
            ? folder.appending(path: "\(basename)-错题重做卷-\(UUID().uuidString.prefix(8)).pdf")
            : preferred

        // Standard A4 in points (72 dpi): 595 x 842
        let pageW: CGFloat = 595
        let pageH: CGFloat = 842
        let marginX: CGFloat = 48
        let marginTop: CGFloat = 52
        let marginBottom: CGFloat = 50
        let contentW = pageW - marginX * 2
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        guard let pdf = CGContext(target as CFURL, mediaBox: &mediaBox, nil) else {
            throw ExamCropError.exportFailed(target.lastPathComponent)
        }

        var cursorY: CGFloat = pageH - marginTop
        var pageNum = 0

        func beginNewPage() {
            if pageNum > 0 { pdf.endPDFPage() }
            pageNum += 1
            pdf.beginPDFPage(nil)
            cursorY = pageH - marginTop
            drawText(
                "— 第 \(pageNum) 页 —",
                fontSize: 9.5,
                weight: .regular,
                color: NSColor(white: 0.50, alpha: 1),
                alignment: .center,
                in: CGRect(x: marginX, y: 20, width: contentW, height: 18),
                context: pdf
            )
        }

        func ensureSpace(_ needed: CGFloat) {
            if cursorY - needed < marginBottom {
                beginNewPage()
            }
        }

        func drawWrappedBlock(
            _ text: String,
            fontSize: CGFloat,
            weight: NSFont.Weight = .regular,
            color: NSColor = NSColor(white: 0.12, alpha: 1),
            lineSpacing: CGFloat = 4.5,
            insetX: CGFloat = 0,
            boxBackground: NSColor? = nil
        ) {
            let drawW = contentW - insetX * 2
            let attr = makeAttributed(text, fontSize: fontSize, weight: weight, color: color, lineSpacing: lineSpacing)
            let framesetter = CTFramesetterCreateWithAttributedString(attr)
            let measured = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter,
                CFRange(location: 0, length: attr.length),
                nil,
                CGSize(width: drawW, height: .greatestFiniteMagnitude),
                nil
            )
            let padY: CGFloat = boxBackground != nil ? 10 : 0
            let totalH = ceil(measured.height) + padY * 2
            ensureSpace(totalH + 6)

            let rect = CGRect(x: marginX + insetX, y: cursorY - totalH, width: drawW, height: totalH)
            if let bg = boxBackground {
                let bgRect = CGRect(x: marginX, y: cursorY - totalH, width: contentW, height: totalH)
                pdf.saveGState()
                pdf.setFillColor(bg.cgColor)
                let rounded = CGPath(roundedRect: bgRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
                pdf.addPath(rounded)
                pdf.fillPath()
                pdf.restoreGState()
            }
            let textRect = rect.insetBy(dx: 0, dy: padY)
            let path = CGPath(rect: textRect, transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
            pdf.saveGState()
            pdf.textMatrix = .identity
            CTFrameDraw(frame, pdf)
            pdf.restoreGState()
            cursorY -= (totalH + 8)
        }

        beginNewPage()

        let activeSheets = sheets.filter { $0.document.questions.contains(where: \.isIncluded) }
        drawWrappedBlock("\(basename) · 错题重做卷", fontSize: 17, weight: .bold, color: NSColor(white: 0.08, alpha: 1), lineSpacing: 3)
        cursorY -= 4

        for (sheetIndex, sheet) in activeSheets.enumerated() {
            if activeSheets.count > 1 {
                let heading = sheet.title.isEmpty ? "试卷第 \(sheetIndex + 1) 页" : "试卷第 \(sheetIndex + 1) 页 · \(sheet.title)"
                cursorY -= 4
                drawWrappedBlock(
                    heading,
                    fontSize: 11.5,
                    weight: .semibold,
                    color: NSColor(red: 0.12, green: 0.34, blue: 0.56, alpha: 1),
                    lineSpacing: 2,
                    insetX: 8,
                    boxBackground: NSColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 1)
                )
            }

            let selected = sheet.document.questions.filter(\.isIncluded)
            let passageMap = Dictionary(uniqueKeysWithValues: sheet.document.passages.map { ($0.id, $0) })
            var emittedPassages: Set<String> = []
            var emittedSections: Set<String> = []

            for q in selected {
                if !q.sectionTitle.isEmpty && !emittedSections.contains(q.sectionTitle) {
                    emittedSections.insert(q.sectionTitle)
                    let prefix = q.section.isEmpty ? "" : "\(q.section)、"
                    cursorY -= 4
                    drawWrappedBlock("\(prefix)\(q.sectionTitle)", fontSize: 13, weight: .bold, color: NSColor(red: 0.08, green: 0.35, blue: 0.25, alpha: 1), lineSpacing: 3)
                }

                if let pid = q.passageId, !emittedPassages.contains(pid), let passage = passageMap[pid] {
                    emittedPassages.insert(pid)
                    let fullPassage = passage.title.isEmpty ? passage.content : "【\(passage.title)】\n\(passage.content)"
                    drawWrappedBlock(
                        fullPassage,
                        fontSize: 10.5,
                        weight: .regular,
                        color: NSColor(white: 0.16, alpha: 1),
                        lineSpacing: 4.5,
                        insetX: 10,
                        boxBackground: NSColor(white: 0.96, alpha: 1)
                    )
                }

                let numPrefix = q.number.isEmpty ? "" : "\(q.number). "
                drawWrappedBlock("\(numPrefix)\(q.stem)", fontSize: 11.5, weight: .medium, lineSpacing: 5)

                if !q.options.isEmpty {
                    let optionsBlock = q.options.joined(separator: "\n")
                    drawWrappedBlock(optionsBlock, fontSize: 10.8, weight: .regular, lineSpacing: 4, insetX: 14)
                }

                for box in q.figureBoxes {
                    if let cropped = cropFigure(box, from: sheet.page) {
                        let maxFigW = min(contentW - 24, 340)
                        let maxFigH: CGFloat = 210
                        let scale = min(maxFigW / CGFloat(cropped.width), maxFigH / CGFloat(cropped.height), 1.0)
                        let drawW = CGFloat(cropped.width) * scale
                        let drawH = CGFloat(cropped.height) * scale
                        ensureSpace(drawH + 14)
                        let imgRect = CGRect(x: marginX + 12, y: cursorY - drawH, width: drawW, height: drawH)
                        pdf.draw(cropped, in: imgRect)
                        cursorY -= (drawH + 12)
                    }
                }

                if q.options.isEmpty && (q.type.contains("简答") || q.type.contains("造句") || q.type.contains("解答") || q.type.contains("计算")) {
                    let answerLines = 2
                    let lineGap: CGFloat = 24
                    ensureSpace(CGFloat(answerLines) * lineGap + 8)
                    pdf.saveGState()
                    pdf.setStrokeColor(NSColor(white: 0.78, alpha: 1).cgColor)
                    pdf.setLineWidth(0.7)
                    for _ in 0..<answerLines {
                        cursorY -= lineGap
                        pdf.move(to: CGPoint(x: marginX + 12, y: cursorY))
                        pdf.addLine(to: CGPoint(x: pageW - marginX, y: cursorY))
                        pdf.strokePath()
                    }
                    pdf.restoreGState()
                    cursorY -= 10
                } else {
                    cursorY -= 6
                }
            }
        }

        if pageNum > 0 { pdf.endPDFPage() }
        pdf.closePDF()
        return target
    }

    private static func makeAttributed(
        _ text: String,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        lineSpacing: CGFloat,
        alignment: NSTextAlignment = .left
    ) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = lineSpacing
        para.alignment = alignment
        para.lineBreakMode = .byWordWrapping
        return NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: para,
            ]
        )
    }

    private static func drawText(
        _ text: String,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment,
        in rect: CGRect,
        context: CGContext
    ) {
        let attr = makeAttributed(text, fontSize: fontSize, weight: weight, color: color, lineSpacing: 2, alignment: alignment)
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
        context.saveGState()
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
        context.restoreGState()
    }
}
