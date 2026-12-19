import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XiaoyaAI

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

public enum ExamGradingStatus: String, Codable, Equatable, Sendable {
    case pending
    case correct
    case wrong
    case unanswered
}

public struct ExamAnswerMark: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var box: ExamNormalizedBox
    public var isCorrect: Bool

    public init(id: String, box: ExamNormalizedBox, isCorrect: Bool) {
        self.id = id
        self.box = box
        self.isCorrect = isCorrect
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
    public var figureAssetPaths: [String]
    public var isIncluded: Bool
    public var gradingStatus: ExamGradingStatus?
    public var answerMarks: [ExamAnswerMark]
    public var answerSummary: String?
    public var solution: String?
    public var handwrittenText: String?
    public var ocrRawJSON: String?
    public var structured: ExamStructuredQuestion?

    private enum CodingKeys: String, CodingKey {
        case id, section, sectionTitle, number, type, stem, options, passageId, questionBox, figureBoxes, figureAssetPaths, isIncluded
        case gradingStatus, answerMarks, answerSummary, solution, handwrittenText, ocrRawJSON, structured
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
        figureAssetPaths: [String] = [],
        isIncluded: Bool = true,
        gradingStatus: ExamGradingStatus? = nil,
        answerMarks: [ExamAnswerMark] = [],
        answerSummary: String? = nil,
        solution: String? = nil,
        handwrittenText: String? = nil,
        ocrRawJSON: String? = nil,
        structured: ExamStructuredQuestion? = nil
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
        self.figureAssetPaths = figureAssetPaths
        self.isIncluded = isIncluded
        self.gradingStatus = gradingStatus
        self.answerMarks = answerMarks
        self.answerSummary = answerSummary
        self.solution = solution
        self.handwrittenText = handwrittenText
        self.ocrRawJSON = ocrRawJSON
        self.structured = structured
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
        figureAssetPaths = try c.decodeIfPresent([String].self, forKey: .figureAssetPaths) ?? []
        isIncluded = try c.decodeIfPresent(Bool.self, forKey: .isIncluded) ?? true
        gradingStatus = try c.decodeIfPresent(ExamGradingStatus.self, forKey: .gradingStatus)
        answerMarks = try c.decodeIfPresent([ExamAnswerMark].self, forKey: .answerMarks) ?? []
        answerSummary = try c.decodeIfPresent(String.self, forKey: .answerSummary)
        solution = try c.decodeIfPresent(String.self, forKey: .solution)
        handwrittenText = try c.decodeIfPresent(String.self, forKey: .handwrittenText)
        ocrRawJSON = try c.decodeIfPresent(String.self, forKey: .ocrRawJSON)
        structured = try c.decodeIfPresent(ExamStructuredQuestion.self, forKey: .structured)
    }

    public func resolvedStructured(passage: ExamExtractedPassage? = nil) -> ExamStructuredQuestion {
        if let structured { return structured }
        return ExamQuestionStructurer.structure(question: self, passage: passage)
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
    public var subjectName: String?
    public var departmentName: String?
    public var promptTokens: Int?
    public var completionTokens: Int?
    public var totalTokens: Int?
    public var estimatedCostYuan: Double?

    private enum CodingKeys: String, CodingKey {
        case modelName, modelId, durationMs, passages, questions
        case subjectName, departmentName, promptTokens, completionTokens, totalTokens, estimatedCostYuan
    }

    public init(
        modelName: String,
        modelId: String,
        durationMs: Int,
        passages: [ExamExtractedPassage],
        questions: [ExamExtractedQuestion],
        subjectName: String? = nil,
        departmentName: String? = nil,
        promptTokens: Int? = nil,
        completionTokens: Int? = nil,
        totalTokens: Int? = nil,
        estimatedCostYuan: Double? = nil
    ) {
        self.modelName = modelName
        self.modelId = modelId
        self.durationMs = durationMs
        self.passages = passages
        self.questions = questions
        self.subjectName = subjectName
        self.departmentName = departmentName
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.estimatedCostYuan = estimatedCostYuan
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        modelName = try c.decode(String.self, forKey: .modelName)
        modelId = try c.decode(String.self, forKey: .modelId)
        durationMs = try c.decode(Int.self, forKey: .durationMs)
        subjectName = try c.decodeIfPresent(String.self, forKey: .subjectName)
        departmentName = try c.decodeIfPresent(String.self, forKey: .departmentName)
        promptTokens = try c.decodeIfPresent(Int.self, forKey: .promptTokens)
        completionTokens = try c.decodeIfPresent(Int.self, forKey: .completionTokens)
        totalTokens = try c.decodeIfPresent(Int.self, forKey: .totalTokens)
        estimatedCostYuan = try c.decodeIfPresent(Double.self, forKey: .estimatedCostYuan)
        let rawPassages = try c.decodeIfPresent([ExamExtractedPassage].self, forKey: .passages) ?? []
        let rawQuestions = try c.decodeIfPresent([ExamExtractedQuestion].self, forKey: .questions) ?? []

        var usedPassageIds: Set<String> = []
        passages = rawPassages.map { p in
            var candidate = p.id
            if usedPassageIds.contains(candidate) {
                var suffix = 2
                while usedPassageIds.contains("\(p.id)_\(suffix)") { suffix += 1 }
                candidate = "\(p.id)_\(suffix)"
            }
            usedPassageIds.insert(candidate)
            if candidate == p.id { return p }
            return ExamExtractedPassage(id: candidate, section: p.section, title: p.title, content: p.content)
        }

        var usedQuestionIds: Set<String> = []
        questions = rawQuestions.map { q in
            var candidate = q.id
            if usedQuestionIds.contains(candidate) {
                var suffix = 2
                while usedQuestionIds.contains("\(q.id)_\(suffix)") { suffix += 1 }
                candidate = "\(q.id)_\(suffix)"
            }
            usedQuestionIds.insert(candidate)
            if candidate == q.id { return q }
            return ExamExtractedQuestion(
                id: candidate,
                section: q.section,
                sectionTitle: q.sectionTitle,
                number: q.number,
                type: q.type,
                stem: q.stem,
                options: q.options,
                passageId: q.passageId,
                questionBox: q.questionBox,
                figureBoxes: q.figureBoxes,
                isIncluded: q.isIncluded,
                gradingStatus: q.gradingStatus,
                answerMarks: q.answerMarks,
                answerSummary: q.answerSummary,
                solution: q.solution,
                handwrittenText: q.handwrittenText,
                ocrRawJSON: q.ocrRawJSON
            )
        }
    }
}

public struct ExamCloudCutRegion: Codable, Equatable, Sendable {
    public let number: Int
    public let bounds: ExamNormalizedBox
    public let continuationBounds: ExamNormalizedBox?
    public let figureBoxes: [ExamNormalizedBox]?
    public let printedStem: String?
    public let questionType: String?

    public init(
        number: Int,
        bounds: ExamNormalizedBox,
        continuationBounds: ExamNormalizedBox? = nil,
        figureBoxes: [ExamNormalizedBox]? = nil,
        printedStem: String? = nil,
        questionType: String? = nil
    ) {
        self.number = number
        self.bounds = bounds
        self.continuationBounds = continuationBounds
        self.figureBoxes = figureBoxes
        self.printedStem = printedStem
        self.questionType = questionType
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
        let env = XiaoyaAIHelperEnvironment.effectiveEnvironment()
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
        let env = XiaoyaAIHelperEnvironment.effectiveEnvironment()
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

    /// Calls the platform's fast cloud Education OCR question-cutting endpoint (`RecognizeEduPaperCut` / `EduQuestionCut`).
    /// When an explicit `profileId` is disabled or unavailable (HTTP 409), transparently retries once with the family default.
    public static func cutRegions(from page: ExamCropPage, profileId: String? = nil) async throws -> ExamCloudCutDocument {
        guard let creds = cutEndpointCredentials() else {
            throw ExamCloudCutError.notConfigured
        }
        guard let jpegData = encodeUploadJPEG(from: page.previewImage, maxEdge: 1600, quality: 0.80) else {
            throw ExamCloudCutError.encodingFailed
        }

        let trimmedProfile = profileId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeProfile = (trimmedProfile?.isEmpty == false) ? trimmedProfile : nil

        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        func sendCut(withProfile selectedProfile: String?) async throws -> (Data, HTTPURLResponse) {
            var request = URLRequest(url: creds.url)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
            request.setValue(creds.authorization, forHTTPHeaderField: "Authorization")
            if let selectedProfile {
                request.setValue(selectedProfile, forHTTPHeaderField: "X-Xiaoya-Exam-OCR-Profile")
            }
            request.httpBody = jpegData
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ExamCloudCutError.serverError("平台返回了无效响应。")
            }
            return (data, http)
        }

        var (data, http) = try await sendCut(withProfile: activeProfile)
        if http.statusCode == 409, activeProfile != nil {
            (data, http) = try await sendCut(withProfile: nil)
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
    public static func extract(
        from page: ExamCropPage,
        ocrLayout: Bool = false,
        profileId: String? = nil
    ) async throws -> ExamExtractedDocument {
        try await extract(image: page.previewImage, ocrLayout: ocrLayout, profileId: profileId)
    }

    /// Crops a single question region from the full-resolution page and extracts clean text via VLM (~2s, minimal tokens).
    /// Any returned figure boxes are remapped from the region's local space back to full-page normalized coordinates.
    public static func extractSingleRegion(_ region: ExamRegion, from page: ExamCropPage) async throws -> ExamExtractedDocument {
        guard let cropped = page.crop(region) else {
            throw ExamVLMError.encodingFailed
        }
        var doc = try await extract(image: cropped)
        let prefix = "reg_\(region.number)_\(UUID().uuidString.prefix(6))"
        let remapPassageIds = Dictionary(
            doc.passages.map { ($0.id, "\(prefix)_\($0.id)") },
            uniquingKeysWith: { first, _ in first }
        )
        doc.passages = doc.passages.map { p in
            ExamExtractedPassage(id: remapPassageIds[p.id] ?? p.id, section: p.section, title: p.title, content: p.content)
        }
        let pageSize = page.imageSize
        doc.questions = doc.questions.enumerated().map { idx, q in
            let remappedFigs = q.figureBoxes.compactMap {
                remapRegionBox($0, for: region, pageSize: pageSize)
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

    /// Maps a figure box returned from single-region extraction back into full-page normalized coordinates,
    /// supporting both single-box regions and vertically-stacked cross-column continuation regions.
    static func remapRegionBox(
        _ localBox: ExamNormalizedBox,
        for region: ExamRegion,
        pageSize: CGSize
    ) -> ExamNormalizedBox? {
        guard let continuation = region.continuationBounds else {
            return remapRegionBox(localBox, inside: region.bounds)
        }
        let pageW = max(1.0, Double(pageSize.width))
        let pageH = max(1.0, Double(pageSize.height))
        let w1 = max(1.0, (Double(region.bounds.width) * pageW).rounded())
        let h1 = max(1.0, (Double(region.bounds.height) * pageH).rounded())
        let w2 = max(1.0, (Double(continuation.width) * pageW).rounded())
        let h2 = max(1.0, (Double(continuation.height) * pageH).rounded())
        let totalW = max(w1, w2)
        let gap = Double(min(24, max(8, Int(totalW) / 50)))
        let totalH = h1 + gap + h2

        let px1 = localBox.x1 * totalW
        let px2 = localBox.x2 * totalW
        let py1 = localBox.y1 * totalH
        let py2 = localBox.y2 * totalH

        let overlapFirst = max(0, min(py2, h1) - max(py1, 0))
        let secondTop = h1 + gap
        let overlapSecond = max(0, min(py2, totalH) - max(py1, secondTop))
        guard overlapFirst > 0 || overlapSecond > 0 else { return nil }

        if overlapFirst >= overlapSecond {
            let cx1 = max(0, min(w1, px1)) / w1
            let cx2 = max(0, min(w1, px2)) / w1
            let cy1 = max(0, min(h1, py1)) / h1
            let cy2 = max(0, min(h1, py2)) / h1
            guard cx2 - cx1 >= 0.01, cy2 - cy1 >= 0.01 else { return nil }
            return remapRegionBox(ExamNormalizedBox(x1: cx1, y1: cy1, x2: cx2, y2: cy2), inside: region.bounds)
        } else {
            let cx1 = max(0, min(w2, px1)) / w2
            let cx2 = max(0, min(w2, px2)) / w2
            let cy1 = max(0, min(h2, py1 - secondTop)) / h2
            let cy2 = max(0, min(h2, py2 - secondTop)) / h2
            guard cx2 - cx1 >= 0.01, cy2 - cy1 >= 0.01 else { return nil }
            return remapRegionBox(ExamNormalizedBox(x1: cx1, y1: cy1, x2: cx2, y2: cy2), inside: continuation)
        }
    }

    static func extract(
        image: CGImage,
        ocrLayout: Bool = false,
        profileId: String? = nil
    ) async throws -> ExamExtractedDocument {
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
        if ocrLayout {
            request.setValue("ocr", forHTTPHeaderField: "X-Xiaoya-Exam-Layout")
        }
        if let pid = profileId?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty {
            request.setValue(pid, forHTTPHeaderField: "X-Xiaoya-Model-Profile")
        }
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

    static func encodeUploadJPEG(from image: CGImage, maxEdge: Int, quality: CGFloat) -> Data? {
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
    struct MissingFigure: LocalizedError {
        let number: String
        var errorDescription: String? {
            let label = number.isEmpty ? "所选题目" : "第 \(number) 题"
            return "\(label)的配图缺失或损坏，请补齐配图后重试。"
        }
    }

    public struct ExportSheetInput: Sendable {
        public let title: String
        public let page: ExamCropPage
        public let document: ExamExtractedDocument

        // Freeze the validated bank images with the draft. PDF and Markdown must
        // use the same assets even when the disk cache changes during preview.
        enum BankFigure: Sendable {
            case clean(CGImage)
            case crop(CGImage)
        }
        var bankFigures: [String: [BankFigure]] = [:]
        // Non-contiguous runs from one book page can share a reading passage.
        var bankSourceIndex: Int?

        func passageKey(_ id: String, sheetIndex: Int) -> String {
            "s\(bankSourceIndex ?? sheetIndex)_\(id)"
        }

        func figures(
            for question: ExamExtractedQuestion, options: ExamFigureCleanOptions,
            decodedPage: inout CGImage?
        ) throws -> [CGImage] {
            if let sources = bankFigures[question.id] {
                return sources.map {
                    switch $0 {
                    case .clean(let image): return image
                    case .crop(let image): return ExamFigureCleaner.clean(image, options: options)
                    }
                }
            }
            if !question.figureAssetPaths.isEmpty {
                guard question.figureAssetPaths.count >= question.figureBoxes.count else {
                    throw MissingFigure(number: question.number)
                }
                return try question.figureAssetPaths.map { path in
                    guard let image = ExamQuestionBankStore.shared.loadNSImage(relativePath: path),
                          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                        throw MissingFigure(number: question.number)
                    }
                    return cg
                }
            }
            guard !question.figureBoxes.isEmpty else { return [] }
            let image = decodedPage ?? page.image
            decodedPage = image
            return try question.figureBoxes.map { box in
                try autoreleasepool {
                    guard let cropped = ExamDocumentExporter.cropFigure(box, from: image) else {
                        throw MissingFigure(number: question.number)
                    }
                    return ExamFigureCleaner.clean(cropped, options: options)
                }
            }
        }

        public init(title: String, page: ExamCropPage, document: ExamExtractedDocument) {
            self.title = title
            self.page = page
            self.document = document
        }
    }

    /// Crops a normalized figure box from a pre-decoded upright image.
    public static func cropFigure(_ box: ExamNormalizedBox, from image: CGImage) -> CGImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let rect = box.cgRect
        let pixels = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h).integral
        let clipped = pixels.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return clipped.isEmpty ? nil : image.cropping(to: clipped)
    }

    /// Crops a normalized figure box from the already-decoded preview image for responsive UI thumbnails.
    public static func cropFigurePreview(_ box: ExamNormalizedBox, from page: ExamCropPage) -> CGImage? {
        cropFigure(box, from: page.previewImage)
    }

    /// Crops a normalized figure box from the full-resolution rectified original image.
    public static func cropFigure(_ box: ExamNormalizedBox, from page: ExamCropPage) -> CGImage? {
        cropFigure(box, from: page.image)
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

    /// Exports selected clean questions across one or more exam pages into a single Markdown bundle + cleaned figures folder.
    public static func exportCombinedMarkdownBundle(
        sheets: [ExportSheetInput],
        to folder: URL,
        basename: String,
        figureOptions: ExamFigureCleanOptions = ExamFigureCleanOptions()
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

        var emittedPassages: Set<String> = []
        for (sheetIndex, sheet) in activeSheets.enumerated() {
            if activeSheets.count > 1 {
                let heading = sheet.title.isEmpty ? "第 \(sheetIndex + 1) 页" : "第 \(sheetIndex + 1) 页 · \(sheet.title)"
                md.append("---")
                md.append("## \(heading)")
                md.append("")
            }
            let selected = sheet.document.questions.filter(\.isIncluded)
            let passageMap = Dictionary(
                sheet.document.passages.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var emittedSections: Set<String> = []
            var decodedSheetImage: CGImage?

            for q in selected {
                if !q.sectionTitle.isEmpty && !emittedSections.contains(q.sectionTitle) {
                    emittedSections.insert(q.sectionTitle)
                    let prefix = q.section.isEmpty ? "" : "\(q.section)、"
                    md.append("### \(prefix)\(q.sectionTitle)")
                    md.append("")
                }
                if let pid = q.passageId, let passage = passageMap[pid],
                   emittedPassages.insert(sheet.passageKey(pid, sheetIndex: sheetIndex)).inserted {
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
                let images = try sheet.figures(for: q, options: figureOptions, decodedPage: &decodedSheetImage)
                for image in images {
                    if figureIndex == 0 {
                        try fm.createDirectory(at: figuresDir, withIntermediateDirectories: true)
                    }
                    figureIndex += 1
                    let filename = String(format: "fig-%02d.png", figureIndex)
                    let figURL = figuresDir.appending(path: filename)
                    guard let sink = CGImageDestinationCreateWithURL(
                        figURL as CFURL, UTType.png.identifier as CFString, 1, nil
                    ) else { throw CocoaError(.fileWriteUnknown) }
                    CGImageDestinationAddImage(sink, image, nil)
                    guard CGImageDestinationFinalize(sink) else { throw CocoaError(.fileWriteUnknown) }
                    md.append("")
                    md.append("![配图 \(figureIndex)](figures/\(filename))")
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

    /// Exports selected clean questions across one or more exam pages into a publication-grade print-ready A4 PDF.
    public static func exportCombinedPrintableA4PDF(
        sheets: [ExportSheetInput],
        to folder: URL,
        basename: String,
        options: ExamWorksheetOptions? = nil
    ) throws -> URL {
        let resolvedOptions = options ?? ExamWorksheetOptions(title: "\(basename) · 错题重做练习卷")
        return try ExamWorksheetRenderer.exportPDF(sheets: sheets, options: resolvedOptions, to: folder, basename: basename)
    }
}

// MARK: - Region <-> VLM Question Matching (Geometry + Occurrence-Rank Disambiguation)

enum ExamRegionMatcher {
    static func leadingQuestionNumber(from text: String) -> Int? {
        let digits = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(while: \.isNumber)
        return digits.isEmpty ? nil : Int(digits)
    }

    static func overlapScore(between a: CGRect, and b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        guard !inter.isNull, !inter.isEmpty else { return 0 }
        let interArea = inter.width * inter.height
        let minArea = min(a.width * a.height, b.width * b.height)
        guard minArea > 0 else { return 0 }
        return interArea / minArea
    }

    static func bestOverlap(region: ExamRegion, questionBox: CGRect) -> CGFloat {
        let primary = overlapScore(between: region.bounds, and: questionBox)
        if let cont = region.continuationBounds {
            return max(primary, overlapScore(between: cont, and: questionBox))
        }
        return primary
    }

    static func matchQuestionIndex(
        for region: ExamRegion,
        in questions: [ExamExtractedQuestion],
        allRegions: [ExamRegion]
    ) -> Int? {
        var bestNumberMatched: (index: Int, score: CGFloat)?
        var bestAnyOverlap: (index: Int, score: CGFloat)?
        for (idx, q) in questions.enumerated() {
            guard let qBox = q.questionBox?.cgRect else { continue }
            let score = bestOverlap(region: region, questionBox: qBox)
            guard score >= 0.15 else { continue }
            if leadingQuestionNumber(from: q.number) == region.number {
                if bestNumberMatched == nil || score > bestNumberMatched!.score {
                    bestNumberMatched = (idx, score)
                }
            }
            if score >= 0.25 && (bestAnyOverlap == nil || score > bestAnyOverlap!.score) {
                bestAnyOverlap = (idx, score)
            }
        }
        if let hit = bestNumberMatched { return hit.index }
        if let hit = bestAnyOverlap { return hit.index }

        let sameNumQuestionIndices = questions.indices.filter {
            leadingQuestionNumber(from: questions[$0].number) == region.number
        }
        guard !sameNumQuestionIndices.isEmpty else { return nil }
        if sameNumQuestionIndices.count == 1 { return sameNumQuestionIndices[0] }

        let sameNumRegionIds = allRegions.filter { $0.number == region.number }.map(\.id)
        if let rank = sameNumRegionIds.firstIndex(of: region.id),
           rank < sameNumQuestionIndices.count {
            return sameNumQuestionIndices[rank]
        }
        return sameNumQuestionIndices.first
    }

    static func matchRegionIndex(
        for question: ExamExtractedQuestion,
        in regions: [ExamRegion],
        allQuestions: [ExamExtractedQuestion]
    ) -> Int? {
        let qNum = leadingQuestionNumber(from: question.number)
        if let qBox = question.questionBox?.cgRect {
            var bestNumberMatched: (index: Int, score: CGFloat)?
            var bestAnyOverlap: (index: Int, score: CGFloat)?
            for (idx, r) in regions.enumerated() {
                let score = bestOverlap(region: r, questionBox: qBox)
                guard score >= 0.15 else { continue }
                if let qNum, r.number == qNum {
                    if bestNumberMatched == nil || score > bestNumberMatched!.score {
                        bestNumberMatched = (idx, score)
                    }
                }
                if score >= 0.25 && (bestAnyOverlap == nil || score > bestAnyOverlap!.score) {
                    bestAnyOverlap = (idx, score)
                }
            }
            if let hit = bestNumberMatched { return hit.index }
            if let hit = bestAnyOverlap { return hit.index }
        }

        guard let qNum else { return nil }
        let sameNumRegionIndices = regions.indices.filter { regions[$0].number == qNum }
        guard !sameNumRegionIndices.isEmpty else { return nil }
        if sameNumRegionIndices.count == 1 { return sameNumRegionIndices[0] }

        let sameNumQuestionIds = allQuestions.filter { leadingQuestionNumber(from: $0.number) == qNum }.map(\.id)
        if let rank = sameNumQuestionIds.firstIndex(of: question.id),
           rank < sameNumRegionIndices.count {
            return sameNumRegionIndices[rank]
        }
        return sameNumRegionIndices.first
    }

    static func mergeSingleRegionExtraction(
        existing: ExamExtractedDocument,
        partial: ExamExtractedDocument,
        for region: ExamRegion,
        allRegions: [ExamRegion]
    ) -> ExamExtractedDocument {
        var merged = existing
        if let matchedIdx = matchQuestionIndex(for: region, in: merged.questions, allRegions: allRegions) {
            merged.questions.remove(at: matchedIdx)
            merged.questions.insert(contentsOf: partial.questions, at: matchedIdx)
        } else {
            merged.questions.append(contentsOf: partial.questions)
        }
        let existingPassageIds = Set(merged.passages.map(\.id))
        for p in partial.passages where !existingPassageIds.contains(p.id) {
            merged.passages.append(p)
        }
        return merged
    }
}
