import AppKit
import CoreGraphics
import CoreText
import Foundation

// MARK: - Worksheet Layout Configuration

public enum ExamWorksheetDensity: String, CaseIterable, Codable, Sendable, Identifiable {
    case juniorLarge = "低年级大字版"
    case standard = "标准练习版"
    case seniorCompact = "高年级紧凑版"

    public var id: String { rawValue }

    var stemFontSize: CGFloat {
        switch self {
        case .juniorLarge: return 13.0
        case .standard: return 11.5
        case .seniorCompact: return 10.2
        }
    }

    var optionFontSize: CGFloat {
        switch self {
        case .juniorLarge: return 12.0
        case .standard: return 10.8
        case .seniorCompact: return 9.6
        }
    }

    var passageFontSize: CGFloat {
        switch self {
        case .juniorLarge: return 11.2
        case .standard: return 10.4
        case .seniorCompact: return 9.4
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .juniorLarge: return 6.5
        case .standard: return 5.0
        case .seniorCompact: return 3.8
        }
    }

    var questionBottomGap: CGFloat {
        switch self {
        case .juniorLarge: return 18
        case .standard: return 14
        case .seniorCompact: return 10
        }
    }

    var answerLineGap: CGFloat {
        switch self {
        case .juniorLarge: return 28
        case .standard: return 24
        case .seniorCompact: return 20
        }
    }

    var mathGridRowHeight: CGFloat {
        switch self {
        case .juniorLarge: return 32
        case .standard: return 27
        case .seniorCompact: return 23
        }
    }

    var mathBoxWidth: CGFloat {
        switch self {
        case .juniorLarge: return 28
        case .standard: return 24
        case .seniorCompact: return 20
        }
    }

    var mathBoxHeight: CGFloat {
        switch self {
        case .juniorLarge: return 20
        case .standard: return 17
        case .seniorCompact: return 15
        }
    }
}

public enum ExamWorksheetGrouping: String, CaseIterable, Codable, Sendable, Identifiable {
    case keepOrder = "按勾选顺序"
    case byType = "按题型自动归类"

    public var id: String { rawValue }
}

public struct ExamWorksheetOptions: Equatable, Sendable {
    public var title: String
    public var density: ExamWorksheetDensity
    public var renumberSequentially: Bool
    public var showOriginalNumberBadge: Bool
    public var grouping: ExamWorksheetGrouping
    public var showHeaderInfoLine: Bool
    public var figureOptions: ExamFigureCleanOptions

    public init(
        title: String = "错题重做练习卷",
        density: ExamWorksheetDensity = .juniorLarge,
        renumberSequentially: Bool = true,
        showOriginalNumberBadge: Bool = true,
        grouping: ExamWorksheetGrouping = .keepOrder,
        showHeaderInfoLine: Bool = true,
        figureOptions: ExamFigureCleanOptions = ExamFigureCleanOptions()
    ) {
        self.title = title
        self.density = density
        self.renumberSequentially = renumberSequentially
        self.showOriginalNumberBadge = showOriginalNumberBadge
        self.grouping = grouping
        self.showHeaderInfoLine = showHeaderInfoLine
        self.figureOptions = figureOptions
    }
}

// MARK: - Publication-Grade A4 Worksheet Renderer

public enum ExamWorksheetRenderer {
    struct PreparedQuestion {
        let displayIndex: Int
        let groupTitle: String?
        let originalNumber: String
        let question: ExamExtractedQuestion
        let passage: ExamExtractedPassage?
        let passageKey: String?
        let cleanedFigures: [CGImage]
    }

    struct ArithmeticGridLayout: Equatable {
        let leadIn: String
        let equations: [String]
        let trailingText: String
        let columns: Int
    }

    private static let chineseNumerals = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    /// Renders selected questions across one or more exam sheets into print-ready A4 PDF Data (with two-pass page numbering).
    public static func renderPDFData(
        sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions = ExamWorksheetOptions()
    ) throws -> Data {
        let prepared = prepareQuestions(from: sheets, options: options)
        // Pass 1: measure total pages accurately
        let totalPages = try renderPass(prepared: prepared, options: options, knownTotalPages: nil).pageCount
        // Pass 2: draw final PDF with "第 X 页 / 共 Y 页"
        return try renderPass(prepared: prepared, options: options, knownTotalPages: max(1, totalPages)).data
    }

    /// Saves rendered A4 PDF bytes cleanly to the target directory.
    public static func exportPDF(
        sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions,
        to folder: URL,
        basename: String
    ) throws -> URL {
        let data = try renderPDFData(sheets: sheets, options: options)
        let fm = FileManager.default
        let safeBase = basename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "错题重做卷" : basename
        let preferred = folder.appending(path: "\(safeBase)-错题重做卷.pdf")
        let target = fm.fileExists(atPath: preferred.path)
            ? folder.appending(path: "\(safeBase)-错题重做卷-\(UUID().uuidString.prefix(8)).pdf")
            : preferred
        try data.write(to: target, options: .atomic)
        return target
    }

    // MARK: - Question Restructuring & Figure Cleaning

    static func canonicalTypeGroup(for rawType: String, optionsCount: Int) -> String {
        let t = rawType.trimmingCharacters(in: .whitespacesAndNewlines)
        if optionsCount > 0 || t.contains("选择") { return "选择题" }
        if t.contains("计算") || t.contains("口算") { return "计算题" }
        if t.contains("填空") { return "填空题" }
        if t.contains("阅读") || t.contains("古诗") || t.contains("文言") { return "阅读理解" }
        if t.contains("应用") || t.contains("解决") || t.contains("解答") || t.contains("简答") || t.contains("造句") {
            return "解决问题"
        }
        return "综合练习"
    }

    private static let groupSortOrder = ["计算题", "填空题", "选择题", "阅读理解", "解决问题", "综合练习"]

    private static func prepareQuestions(
        from sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions
    ) -> [PreparedQuestion] {
        struct RawEntry {
            let sheetIndex: Int
            let orderIndex: Int
            let question: ExamExtractedQuestion
            let passage: ExamExtractedPassage?
            let page: ExamCropPage
            let groupName: String
        }

        var rawEntries: [RawEntry] = []
        var orderCounter = 0
        for (sheetIndex, sheet) in sheets.enumerated() {
            let passageMap = Dictionary(
                sheet.document.passages.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            for q in sheet.document.questions where q.isIncluded {
                let passage = q.passageId.flatMap { passageMap[$0] }
                let group = canonicalTypeGroup(for: q.type, optionsCount: q.options.count)
                rawEntries.append(RawEntry(
                    sheetIndex: sheetIndex,
                    orderIndex: orderCounter,
                    question: q,
                    passage: passage,
                    page: sheet.page,
                    groupName: group
                ))
                orderCounter += 1
            }
        }

        let orderedEntries: [RawEntry]
        if options.grouping == .byType {
            orderedEntries = rawEntries.sorted { lhs, rhs in
                let li = groupSortOrder.firstIndex(of: lhs.groupName) ?? 99
                let ri = groupSortOrder.firstIndex(of: rhs.groupName) ?? 99
                if li != ri { return li < ri }
                return lhs.orderIndex < rhs.orderIndex
            }
        } else {
            orderedEntries = rawEntries
        }

        var decodedSheetImages: [Int: CGImage] = [:]
        var result: [PreparedQuestion] = []
        var emittedGroups: [String] = []
        for (idx, entry) in orderedEntries.enumerated() {
            let groupTitle: String?
            if options.grouping == .byType {
                if !emittedGroups.contains(entry.groupName) {
                    let gIdx = emittedGroups.count
                    emittedGroups.append(entry.groupName)
                    let cn = gIdx < chineseNumerals.count ? chineseNumerals[gIdx] : "\(gIdx + 1)"
                    groupTitle = "\(cn)、\(entry.groupName)"
                } else {
                    groupTitle = nil
                }
            } else {
                groupTitle = nil
            }

            let cleanedFigs: [CGImage]
            if entry.question.figureBoxes.isEmpty {
                cleanedFigs = []
            } else {
                let sourceImage: CGImage
                if let cached = decodedSheetImages[entry.sheetIndex] {
                    sourceImage = cached
                } else {
                    let decoded = entry.page.image
                    decodedSheetImages[entry.sheetIndex] = decoded
                    sourceImage = decoded
                }
                cleanedFigs = entry.question.figureBoxes.compactMap { box in
                    autoreleasepool {
                        guard let cropped = ExamDocumentExporter.cropFigure(box, from: sourceImage) else { return nil }
                        return ExamFigureCleaner.clean(cropped, options: options.figureOptions)
                    }
                }
            }

            result.append(PreparedQuestion(
                displayIndex: idx + 1,
                groupTitle: groupTitle,
                originalNumber: entry.question.number,
                question: entry.question,
                passage: entry.passage,
                passageKey: entry.passage.map { "s\(entry.sheetIndex)_\($0.id)" },
                cleanedFigures: cleanedFigs
            ))
        }
        return result
    }

    // MARK: - Smart Arithmetic Grid & Blank Formatting

    /// Detects inline batch arithmetic equations (e.g. "9-5=____ 7-0=____ 5+3=____ ...") so they can be
    /// rendered in a crisp aligned grid with vector handwriting boxes instead of cramped inline underscores.
    static func parseArithmeticGrid(stem: String) -> ArithmeticGridLayout? {
        let normalized = stem.replacingOccurrences(of: "\n", with: " ")
        let pattern = #"(?:____|\d+)\s*[\+\-\×\÷\*\/]\s*(?:____|\d+)\s*=\s*(?:____|\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(normalized.startIndex..., in: normalized)
        let matches = regex.matches(in: normalized, range: nsRange)
        guard matches.count >= 3 else { return nil }

        guard let firstRange = Range(matches[0].range, in: normalized),
              let lastRange = Range(matches[matches.count - 1].range, in: normalized) else { return nil }

        // Ensure matches are contiguous (only whitespace between equations)
        for i in 0..<(matches.count - 1) {
            guard let r1 = Range(matches[i].range, in: normalized),
                  let r2 = Range(matches[i + 1].range, in: normalized) else { return nil }
            let between = normalized[r1.upperBound..<r2.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if !between.isEmpty { return nil }
        }

        let leadIn = normalized[..<firstRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        let trailing = normalized[lastRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        let equations: [String] = matches.compactMap { match in
            guard let r = Range(match.range, in: normalized) else { return nil }
            return String(normalized[r]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let maxBlankCount = equations.map { $0.components(separatedBy: "____").count - 1 }.max() ?? 1
        let columns = maxBlankCount >= 2 ? 2 : 3
        return ArithmeticGridLayout(leadIn: leadIn, equations: equations, trailingText: trailing, columns: columns)
    }

    static func formatTextForPrint(_ text: String, density: ExamWorksheetDensity) -> String {
        let blankSpaces = density == .juniorLarge ? "________" : "______"
        let parenSpaces = density == .juniorLarge ? "（      ）" : "（    ）"
        var out = text
        // Normalize multiple underscores into consistent generous writing blanks
        if let regex = try? NSRegularExpression(pattern: #"_{2,}"#) {
            let range = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: blankSpaces)
        }
        // Widen empty parentheses so children can write neatly inside
        if let regex = try? NSRegularExpression(pattern: #"[（(]\s*[)）]"#) {
            let range = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: parenSpaces)
        }
        return out
    }

    private static func needsAnswerWritingLines(question: ExamExtractedQuestion, hasArithmeticGrid: Bool) -> Int {
        guard question.options.isEmpty else { return 0 }
        let t = question.type
        let stem = question.stem
        let hasInlineBlanks = stem.contains("____") || stem.contains("（ ）") || stem.contains("( )")
        if t.contains("应用") || t.contains("解答") || t.contains("解决") {
            return hasInlineBlanks ? 2 : 3
        }
        if t.contains("简答") || t.contains("造句") {
            return 2
        }
        if !hasInlineBlanks && !hasArithmeticGrid && (stem.contains("写") || stem.contains("算式") || stem.contains("回答") || stem.contains("解释")) {
            return 2
        }
        return 0
    }

    // MARK: - CoreGraphics Two-Pass A4 Engine

    private static func renderPass(
        prepared: [PreparedQuestion],
        options: ExamWorksheetOptions,
        knownTotalPages: Int?
    ) throws -> (data: Data, pageCount: Int) {
        let pageW: CGFloat = 595.28 // Standard A4 210mm
        let pageH: CGFloat = 841.89 // Standard A4 297mm
        let marginX: CGFloat = 46
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 46
        let contentW = pageW - marginX * 2
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ExamCropError.exportFailed("PDF 内存上下文初始化失败")
        }

        let density = options.density
        var cursorY: CGFloat = pageH - marginTop
        var pageNum = 0
        let cleanTitle = options.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "错题重做练习卷"
            : options.title.trimmingCharacters(in: .whitespacesAndNewlines)

        func beginNewPage() {
            if pageNum > 0 { pdf.endPDFPage() }
            pageNum += 1
            pdf.beginPDFPage(nil)
            cursorY = pageH - marginTop

            // Pure white background
            pdf.saveGState()
            pdf.setFillColor(NSColor.white.cgColor)
            pdf.fill(CGRect(x: 0, y: 0, width: pageW, height: pageH))
            pdf.restoreGState()

            // Crisp running footer
            pdf.saveGState()
            pdf.setStrokeColor(NSColor(white: 0.84, alpha: 1).cgColor)
            pdf.setLineWidth(0.5)
            pdf.move(to: CGPoint(x: marginX, y: 34))
            pdf.addLine(to: CGPoint(x: pageW - marginX, y: 34))
            pdf.strokePath()
            pdf.restoreGState()

            drawSingleBoxText(
                cleanTitle,
                fontSize: 8.8,
                weight: .regular,
                color: NSColor(white: 0.48, alpha: 1),
                alignment: .left,
                in: CGRect(x: marginX, y: 16, width: contentW * 0.65, height: 15),
                context: pdf
            )
            let pageLabel = knownTotalPages.map { "第 \(pageNum) 页 / 共 \($0) 页" } ?? "第 \(pageNum) 页"
            drawSingleBoxText(
                pageLabel,
                fontSize: 8.8,
                weight: .regular,
                color: NSColor(white: 0.48, alpha: 1),
                alignment: .right,
                in: CGRect(x: marginX + contentW * 0.65, y: 16, width: contentW * 0.35, height: 15),
                context: pdf
            )
        }

        let maxBodyHeight = pageH - marginTop - marginBottom

        func ensureSpace(_ needed: CGFloat) {
            if cursorY - needed < marginBottom && cursorY < pageH - marginTop - 0.5 {
                beginNewPage()
            }
        }

        func drawPaginatedAttributed(_ attr: NSAttributedString, x: CGFloat, width: CGFloat) {
            let framesetter = CTFramesetterCreateWithAttributedString(attr)
            var charOffset = 0
            let totalLen = attr.length
            while charOffset < totalLen {
                var availH = cursorY - marginBottom
                if availH < 24 {
                    beginNewPage()
                    availH = cursorY - marginBottom
                }
                let probeFrame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: charOffset, length: 0),
                    CGPath(rect: CGRect(x: 0, y: 0, width: width, height: availH), transform: nil),
                    nil
                )
                let visible = CTFrameGetVisibleStringRange(probeFrame)
                guard visible.length > 0 else { break }

                let sliceLen = visible.length
                let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                    framesetter,
                    CFRange(location: charOffset, length: sliceLen),
                    nil,
                    CGSize(width: width, height: availH),
                    nil
                )
                let sliceH = min(availH, ceil(suggested.height) + 4)
                let drawRect = CGRect(x: x, y: cursorY - sliceH, width: width, height: sliceH)
                let drawFrame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: charOffset, length: sliceLen),
                    CGPath(rect: drawRect, transform: nil),
                    nil
                )
                pdf.saveGState()
                pdf.textMatrix = .identity
                CTFrameDraw(drawFrame, pdf)
                pdf.restoreGState()

                charOffset += sliceLen
                cursorY -= sliceH
                if charOffset < totalLen {
                    beginNewPage()
                }
            }
        }

        func drawPaginatedPassage(_ attr: NSAttributedString) {
            let textW = contentW - 24
            let fullTextH = measureHeight(attr, width: textW)
            let fullBoxH = fullTextH + 18
            if fullBoxH <= maxBodyHeight {
                ensureSpace(fullBoxH + 10)
                let bgRect = CGRect(x: marginX, y: cursorY - fullBoxH, width: contentW, height: fullBoxH)
                pdf.saveGState()
                pdf.setFillColor(NSColor(white: 0.965, alpha: 1).cgColor)
                pdf.setStrokeColor(NSColor(white: 0.86, alpha: 1).cgColor)
                pdf.setLineWidth(0.6)
                let rounded = CGPath(roundedRect: bgRect, cornerWidth: 7, cornerHeight: 7, transform: nil)
                pdf.addPath(rounded)
                pdf.drawPath(using: .fillStroke)
                pdf.restoreGState()
                drawAttributed(attr, in: CGRect(x: marginX + 12, y: cursorY - 9 - fullTextH, width: textW, height: fullTextH), context: pdf)
                cursorY -= (fullBoxH + 10)
                return
            }

            if cursorY < pageH - marginTop - 0.5 && cursorY - marginBottom < 110 {
                beginNewPage()
            }
            let framesetter = CTFramesetterCreateWithAttributedString(attr)
            var charOffset = 0
            let totalLen = attr.length
            while charOffset < totalLen {
                var availTextH = cursorY - marginBottom - 18
                if availTextH < 36 {
                    beginNewPage()
                    availTextH = cursorY - marginBottom - 18
                }
                let probeFrame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: charOffset, length: 0),
                    CGPath(rect: CGRect(x: 0, y: 0, width: textW, height: availTextH), transform: nil),
                    nil
                )
                let visible = CTFrameGetVisibleStringRange(probeFrame)
                guard visible.length > 0 else { break }

                let sliceLen = visible.length
                let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                    framesetter,
                    CFRange(location: charOffset, length: sliceLen),
                    nil,
                    CGSize(width: textW, height: availTextH),
                    nil
                )
                let sliceTextH = min(availTextH, ceil(suggested.height) + 4)
                let sliceBoxH = sliceTextH + 18

                let bgRect = CGRect(x: marginX, y: cursorY - sliceBoxH, width: contentW, height: sliceBoxH)
                pdf.saveGState()
                pdf.setFillColor(NSColor(white: 0.965, alpha: 1).cgColor)
                pdf.setStrokeColor(NSColor(white: 0.86, alpha: 1).cgColor)
                pdf.setLineWidth(0.6)
                let rounded = CGPath(roundedRect: bgRect, cornerWidth: 7, cornerHeight: 7, transform: nil)
                pdf.addPath(rounded)
                pdf.drawPath(using: .fillStroke)
                pdf.restoreGState()

                let drawRect = CGRect(x: marginX + 12, y: cursorY - 9 - sliceTextH, width: textW, height: sliceTextH)
                let drawFrame = CTFramesetterCreateFrame(
                    framesetter,
                    CFRange(location: charOffset, length: sliceLen),
                    CGPath(rect: drawRect, transform: nil),
                    nil
                )
                pdf.saveGState()
                pdf.textMatrix = .identity
                CTFrameDraw(drawFrame, pdf)
                pdf.restoreGState()

                charOffset += sliceLen
                cursorY -= (sliceBoxH + 10)
                if charOffset < totalLen {
                    beginNewPage()
                }
            }
        }

        // Start Page 1 and draw publication-grade worksheet header
        beginNewPage()

        // Main Title
        let titleAttr = makeAttributed(cleanTitle, fontSize: 18, weight: .bold, color: NSColor(white: 0.08, alpha: 1), lineSpacing: 3, alignment: .center)
        let titleH = measureHeight(titleAttr, width: contentW)
        drawAttributed(titleAttr, in: CGRect(x: marginX, y: cursorY - titleH, width: contentW, height: titleH), context: pdf)
        cursorY -= (titleH + 8)

        // Student Info Bar
        if options.showHeaderInfoLine {
            let infoLine = "姓名：______________      日期：____月____日      用时：______分      自评：☆ ☆ ☆ ☆ ☆"
            let infoAttr = makeAttributed(infoLine, fontSize: 10, weight: .regular, color: NSColor(white: 0.25, alpha: 1), lineSpacing: 2, alignment: .center)
            let infoH = measureHeight(infoAttr, width: contentW)
            drawAttributed(infoAttr, in: CGRect(x: marginX, y: cursorY - infoH, width: contentW, height: infoH), context: pdf)
            cursorY -= (infoH + 8)
        }

        // Classic textbook double horizontal rule (1.5pt dark + 0.5pt thin)
        pdf.saveGState()
        pdf.setStrokeColor(NSColor(white: 0.18, alpha: 1).cgColor)
        pdf.setLineWidth(1.5)
        pdf.move(to: CGPoint(x: marginX, y: cursorY))
        pdf.addLine(to: CGPoint(x: pageW - marginX, y: cursorY))
        pdf.strokePath()
        pdf.setLineWidth(0.5)
        pdf.move(to: CGPoint(x: marginX, y: cursorY - 3.2))
        pdf.addLine(to: CGPoint(x: pageW - marginX, y: cursorY - 3.2))
        pdf.strokePath()
        pdf.restoreGState()
        cursorY -= 18

        var emittedPassageIds: Set<String> = []

        for item in prepared {
            // Optional Section Header (when grouped by type)
            if let groupTitle = item.groupTitle {
                ensureSpace(34)
                let secAttr = makeAttributed(
                    groupTitle,
                    fontSize: density.stemFontSize + 0.8,
                    weight: .bold,
                    color: NSColor(red: 0.09, green: 0.34, blue: 0.25, alpha: 1),
                    lineSpacing: 2
                )
                let secH = measureHeight(secAttr, width: contentW)
                // Subtle accent left pill bar
                pdf.saveGState()
                pdf.setFillColor(NSColor(red: 0.12, green: 0.48, blue: 0.36, alpha: 1).cgColor)
                let bar = CGPath(roundedRect: CGRect(x: marginX, y: cursorY - secH + 1, width: 3.5, height: secH - 2), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
                pdf.addPath(bar)
                pdf.fillPath()
                pdf.restoreGState()

                drawAttributed(secAttr, in: CGRect(x: marginX + 10, y: cursorY - secH, width: contentW - 10, height: secH), context: pdf)
                cursorY -= (secH + 10)
            }

            // Optional Shared Reading Passage (scoped per sheet so identical passage IDs across pages never collide)
            if let passage = item.passage, let passageKey = item.passageKey, !emittedPassageIds.contains(passageKey) {
                emittedPassageIds.insert(passageKey)
                let fullPassage = passage.title.isEmpty ? passage.content : "【\(passage.title)】\n\(passage.content)"
                let pAttr = makeAttributed(fullPassage, fontSize: density.passageFontSize, weight: .regular, color: NSColor(white: 0.16, alpha: 1), lineSpacing: density.lineSpacing)
                drawPaginatedPassage(pAttr)
            }

            // Measure FULL question height before drawing so normal questions stay atomically together,
            // while oversized questions (> 1 page) flow cleanly across pages without clipping.
            var plan = buildQuestionRenderPlan(item: item, contentW: contentW, options: options)
            if plan.totalHeight <= maxBodyHeight {
                ensureSpace(plan.totalHeight)
                drawQuestion(plan: plan, originX: marginX, topY: cursorY, contentW: contentW, options: options, context: pdf)
                cursorY -= (plan.totalHeight + density.questionBottomGap)
            } else {
                if case .sideBySideRight = plan.figurePlacement {
                    plan = buildQuestionRenderPlan(
                        item: item,
                        contentW: contentW,
                        options: options,
                        allowSideBySideFigure: false
                    )
                }
                if cursorY < pageH - marginTop - 0.5 && cursorY - marginBottom < min(160, plan.stemHeight + 24) {
                    beginNewPage()
                }

                // 1. Stem (paginated)
                drawPaginatedAttributed(plan.stemAttr, x: marginX, width: plan.textColumnWidth)

                // 2. Figures (page-break cleanly per figure/row)
                if case let .belowCentered(images, rowLayout, _) = plan.figurePlacement {
                    cursorY -= 8
                    if rowLayout {
                        let totalRowW = images.reduce(0) { $0 + $1.1.width } + CGFloat(max(0, images.count - 1)) * 20
                        let maxH = images.map(\.1.height).max() ?? 0
                        ensureSpace(maxH + 10)
                        var figX = marginX + max(0, (contentW - totalRowW) / 2)
                        for (fig, sz) in images {
                            let figY = cursorY - maxH + (maxH - sz.height) / 2
                            pdf.draw(fig, in: CGRect(x: figX, y: figY, width: sz.width, height: sz.height))
                            figX += sz.width + 20
                        }
                        cursorY -= (maxH + 10)
                    } else {
                        for (fig, sz) in images {
                            let clampedScale = min(1.0, (maxBodyHeight - 24) / max(1, sz.height))
                            let drawW = sz.width * clampedScale
                            let drawH = sz.height * clampedScale
                            ensureSpace(drawH + 10)
                            let figX = marginX + max(0, (contentW - drawW) / 2)
                            pdf.draw(fig, in: CGRect(x: figX, y: cursorY - drawH, width: drawW, height: drawH))
                            cursorY -= (drawH + 10)
                        }
                    }
                }

                // 3. Arithmetic grid row-by-row
                if let grid = plan.arithmeticGrid {
                    cursorY -= 6
                    let colW = (contentW - 14) / CGFloat(grid.columns)
                    let rows = Int(ceil(Double(grid.equations.count) / Double(grid.columns)))
                    for row in 0..<rows {
                        ensureSpace(density.mathGridRowHeight)
                        let rowTopY = cursorY
                        for col in 0..<grid.columns {
                            let idx = row * grid.columns + col
                            guard idx < grid.equations.count else { continue }
                            let cellX = marginX + 14 + CGFloat(col) * colW
                            drawArithmeticCell(grid.equations[idx], x: cellX, baselineTopY: rowTopY, density: density, context: pdf)
                        }
                        cursorY -= density.mathGridRowHeight
                    }
                    cursorY -= 2
                }

                // 4. Trailing text (paginated)
                if let trailingAttr = plan.trailingAttr {
                    cursorY -= 4
                    drawPaginatedAttributed(trailingAttr, x: marginX + 14, width: contentW - 14)
                    cursorY -= 2
                }

                // 5. Choice options row-by-row
                let opts = plan.item.question.options
                if !opts.isEmpty {
                    cursorY -= 4
                    let optIndent: CGFloat = 14
                    let optAvailW = plan.textColumnWidth - optIndent
                    let colW = (optAvailW - CGFloat(plan.optionColumns - 1) * 12) / CGFloat(plan.optionColumns)
                    for (rowIndex, rowH) in plan.optionRowHeights.enumerated() {
                        ensureSpace(rowH)
                        for col in 0..<plan.optionColumns {
                            let idx = rowIndex * plan.optionColumns + col
                            guard idx < opts.count else { continue }
                            let attr = makeAttributed(opts[idx], fontSize: density.optionFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 3.5)
                            let x = marginX + optIndent + CGFloat(col) * (colW + 12)
                            drawAttributed(attr, in: CGRect(x: x, y: cursorY - rowH, width: colW, height: rowH), context: pdf)
                        }
                        cursorY -= rowH
                    }
                }

                // 6. Answer lines line-by-line
                if plan.answerLinesCount > 0 {
                    let showDaPrefix = plan.item.question.type.contains("应用") || plan.item.question.type.contains("解答") || plan.item.question.type.contains("解决")
                    for lineIdx in 0..<plan.answerLinesCount {
                        ensureSpace(density.answerLineGap)
                        cursorY -= density.answerLineGap
                        let isLast = (lineIdx == plan.answerLinesCount - 1)
                        let lineStartX: CGFloat
                        if showDaPrefix && isLast {
                            drawSingleBoxText(
                                "答：",
                                fontSize: density.stemFontSize - 1,
                                weight: .medium,
                                color: NSColor(white: 0.30, alpha: 1),
                                alignment: .left,
                                in: CGRect(x: marginX + 14, y: cursorY - 2, width: 26, height: 18),
                                context: pdf
                            )
                            lineStartX = marginX + 38
                        } else {
                            lineStartX = marginX + 14
                        }
                        pdf.saveGState()
                        pdf.setStrokeColor(NSColor(white: 0.72, alpha: 1).cgColor)
                        pdf.setLineWidth(0.7)
                        pdf.setLineDash(phase: 0, lengths: [2.5, 2.5])
                        pdf.move(to: CGPoint(x: lineStartX, y: cursorY))
                        pdf.addLine(to: CGPoint(x: marginX + contentW, y: cursorY))
                        pdf.strokePath()
                        pdf.restoreGState()
                    }
                }

                cursorY -= density.questionBottomGap
            }
        }

        if pageNum > 0 { pdf.endPDFPage() }
        pdf.closePDF()
        return (pdfData as Data, pageNum)
    }

    // MARK: - Atomic Question Measurement & Drawing

    private enum FigurePlacement {
        case none
        case sideBySideRight(image: CGImage, drawSize: CGSize)
        case belowCentered(images: [(CGImage, CGSize)], rowLayout: Bool, blockHeight: CGFloat)
    }

    private struct QuestionRenderPlan {
        let item: PreparedQuestion
        let numberLabel: String
        let sourceBadge: String?
        let stemText: String
        let arithmeticGrid: ArithmeticGridLayout?
        let trailingText: String
        let textColumnWidth: CGFloat
        let stemAttr: NSAttributedString
        let stemHeight: CGFloat
        let gridHeight: CGFloat
        let trailingAttr: NSAttributedString?
        let trailingHeight: CGFloat
        let optionColumns: Int
        let optionRowHeights: [CGFloat]
        let optionsHeight: CGFloat
        let figurePlacement: FigurePlacement
        let answerLinesCount: Int
        let answerLinesHeight: CGFloat
        let totalHeight: CGFloat
    }

    private static func buildQuestionRenderPlan(
        item: PreparedQuestion,
        contentW: CGFloat,
        options: ExamWorksheetOptions,
        allowSideBySideFigure: Bool = true
    ) -> QuestionRenderPlan {
        let d = options.density
        let q = item.question

        let numLabel: String
        if options.renumberSequentially {
            numLabel = "\(item.displayIndex). "
        } else {
            numLabel = q.number.isEmpty ? "\(item.displayIndex). " : "\(q.number). "
        }

        let sourceBadge: String?
        if options.renumberSequentially && options.showOriginalNumberBadge && !item.originalNumber.isEmpty && item.originalNumber != "\(item.displayIndex)" {
            sourceBadge = "原第\(item.originalNumber)题"
        } else {
            sourceBadge = nil
        }

        let grid = parseArithmeticGrid(stem: q.stem)
        let primaryStemRaw: String
        let trailingRaw: String
        if let grid {
            primaryStemRaw = grid.leadIn.isEmpty ? "算一算：" : grid.leadIn
            trailingRaw = grid.trailingText
        } else {
            primaryStemRaw = q.stem
            trailingRaw = ""
        }

        let formattedStem = formatTextForPrint(primaryStemRaw, density: d)
        let formattedTrailing = trailingRaw.isEmpty ? "" : formatTextForPrint(trailingRaw, density: d)

        // Decide figure placement (smart left-text + right-figure for compact single figures)
        var textColW = contentW
        let figurePlacement: FigurePlacement
        if item.cleanedFigures.isEmpty {
            figurePlacement = .none
        } else if allowSideBySideFigure, item.cleanedFigures.count == 1, grid == nil,
                  let fig = item.cleanedFigures.first,
                  CGFloat(fig.width) / max(1, CGFloat(fig.height)) <= 1.55 {
            let maxFigW = contentW * 0.34
            let maxFigH: CGFloat = d == .juniorLarge ? 145 : 125
            let scale = min(maxFigW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
            let drawSize = CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale)
            textColW = contentW - drawSize.width - 16
            figurePlacement = .sideBySideRight(image: fig, drawSize: drawSize)
        } else if item.cleanedFigures.count == 2 {
            // Two figures side-by-side neatly in one row
            let slotW = (contentW - 24) / 2
            let maxFigH: CGFloat = d == .juniorLarge ? 140 : 120
            let sized: [(CGImage, CGSize)] = item.cleanedFigures.map { fig in
                let scale = min(slotW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
                return (fig, CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale))
            }
            let maxH = sized.map(\.1.height).max() ?? 0
            figurePlacement = .belowCentered(images: sized, rowLayout: true, blockHeight: maxH + 10)
        } else {
            let maxFigW = min(contentW - 24, 380)
            let maxFigH: CGFloat = d == .juniorLarge ? 185 : 155
            var totalH: CGFloat = 0
            let sized: [(CGImage, CGSize)] = item.cleanedFigures.map { fig in
                let scale = min(maxFigW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
                let sz = CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale)
                totalH += sz.height + 10
                return (fig, sz)
            }
            figurePlacement = .belowCentered(images: sized, rowLayout: false, blockHeight: totalH)
        }

        // Build styled stem attributed string (bold number + optional subtle source badge + stem)
        let stemAttr = makeQuestionStemAttributed(
            numberLabel: numLabel,
            sourceBadge: sourceBadge,
            stem: formattedStem,
            density: d
        )
        let stemH = measureHeight(stemAttr, width: textColW)

        // Arithmetic grid height
        let gridH: CGFloat
        if let grid {
            let rows = Int(ceil(Double(grid.equations.count) / Double(grid.columns)))
            gridH = CGFloat(rows) * d.mathGridRowHeight + 8
        } else {
            gridH = 0
        }

        // Trailing text height (after arithmetic grid, e.g. "根据你的发现填一填...")
        let trailingAttr: NSAttributedString?
        let trailingH: CGFloat
        if !formattedTrailing.isEmpty {
            let attr = makeAttributed(formattedTrailing, fontSize: d.stemFontSize, weight: .regular, color: NSColor(white: 0.10, alpha: 1), lineSpacing: d.lineSpacing)
            trailingAttr = attr
            trailingH = measureHeight(attr, width: contentW - 14) + 6
        } else {
            trailingAttr = nil
            trailingH = 0
        }

        // Adaptive choice grid (4-col / 2-col / 1-col)
        let optIndent: CGFloat = 14
        let optAvailW = textColW - optIndent
        let optCols: Int
        var optRowHeights: [CGFloat] = []
        var optTotalH: CGFloat = 0
        if !q.options.isEmpty {
            let singleLineWidths = q.options.map { opt in
                measureSingleLineWidth(opt, fontSize: d.optionFontSize)
            }
            let maxW = singleLineWidths.max() ?? 0
            if q.options.count <= 4 && maxW <= (optAvailW - 36) / 4 {
                optCols = 4
            } else if maxW <= (optAvailW - 16) / 2 {
                optCols = 2
            } else {
                optCols = 1
            }
            let colW = (optAvailW - CGFloat(optCols - 1) * 12) / CGFloat(optCols)
            let rows = Int(ceil(Double(q.options.count) / Double(optCols)))
            for r in 0..<rows {
                var rowMaxH: CGFloat = 0
                for c in 0..<optCols {
                    let idx = r * optCols + c
                    guard idx < q.options.count else { continue }
                    let attr = makeAttributed(q.options[idx], fontSize: d.optionFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 3.5)
                    rowMaxH = max(rowMaxH, measureHeight(attr, width: colW))
                }
                optRowHeights.append(rowMaxH + 5)
                optTotalH += rowMaxH + 5
            }
            optTotalH += 4
        } else {
            optCols = 1
        }

        // Answer writing lines
        let answerLines = needsAnswerWritingLines(question: q, hasArithmeticGrid: grid != nil)
        let answerH = answerLines > 0 ? CGFloat(answerLines) * d.answerLineGap + 8 : 0

        // Combine total height depending on figure placement
        let topSectionH: CGFloat
        switch figurePlacement {
        case .none:
            topSectionH = stemH + gridH + trailingH + optTotalH
        case .sideBySideRight(_, let drawSize):
            topSectionH = max(stemH + optTotalH, drawSize.height + 4) + gridH + trailingH
        case .belowCentered(_, _, let blockHeight):
            topSectionH = stemH + 8 + blockHeight + gridH + trailingH + optTotalH
        }

        return QuestionRenderPlan(
            item: item,
            numberLabel: numLabel,
            sourceBadge: sourceBadge,
            stemText: formattedStem,
            arithmeticGrid: grid,
            trailingText: formattedTrailing,
            textColumnWidth: textColW,
            stemAttr: stemAttr,
            stemHeight: stemH,
            gridHeight: gridH,
            trailingAttr: trailingAttr,
            trailingHeight: trailingH,
            optionColumns: optCols,
            optionRowHeights: optRowHeights,
            optionsHeight: optTotalH,
            figurePlacement: figurePlacement,
            answerLinesCount: answerLines,
            answerLinesHeight: answerH,
            totalHeight: topSectionH + answerH
        )
    }

    private static func drawQuestion(
        plan: QuestionRenderPlan,
        originX: CGFloat,
        topY: CGFloat,
        contentW: CGFloat,
        options: ExamWorksheetOptions,
        context pdf: CGContext
    ) {
        let d = options.density
        var y = topY

        // 1. Draw stem
        drawAttributed(plan.stemAttr, in: CGRect(x: originX, y: y - plan.stemHeight, width: plan.textColumnWidth, height: plan.stemHeight), context: pdf)

        // 2. Side-by-side right figure (if applicable)
        if case let .sideBySideRight(fig, drawSize) = plan.figurePlacement {
            let figX = originX + contentW - drawSize.width
            let figY = topY - drawSize.height
            pdf.draw(fig, in: CGRect(x: figX, y: figY, width: drawSize.width, height: drawSize.height))
        }

        y -= plan.stemHeight

        // 3. Below-centered figure(s) (if applicable)
        if case let .belowCentered(images, rowLayout, _) = plan.figurePlacement {
            y -= 8
            if rowLayout {
                let totalRowW = images.reduce(0) { $0 + $1.1.width } + CGFloat(max(0, images.count - 1)) * 20
                let maxH = images.map(\.1.height).max() ?? 0
                var figX = originX + max(0, (contentW - totalRowW) / 2)
                for (fig, sz) in images {
                    let figY = y - maxH + (maxH - sz.height) / 2
                    pdf.draw(fig, in: CGRect(x: figX, y: figY, width: sz.width, height: sz.height))
                    figX += sz.width + 20
                }
                y -= (maxH + 10)
            } else {
                for (fig, sz) in images {
                    let figX = originX + max(0, (contentW - sz.width) / 2)
                    pdf.draw(fig, in: CGRect(x: figX, y: y - sz.height, width: sz.width, height: sz.height))
                    y -= (sz.height + 10)
                }
            }
        }

        // 4. Arithmetic grid with crisp vector handwriting boxes
        if let grid = plan.arithmeticGrid {
            y -= 6
            let colW = (contentW - 14) / CGFloat(grid.columns)
            for (idx, eq) in grid.equations.enumerated() {
                let row = idx / grid.columns
                let col = idx % grid.columns
                let cellX = originX + 14 + CGFloat(col) * colW
                let cellTopY = y - CGFloat(row) * d.mathGridRowHeight
                drawArithmeticCell(eq, x: cellX, baselineTopY: cellTopY, density: d, context: pdf)
            }
            let rows = Int(ceil(Double(grid.equations.count) / Double(grid.columns)))
            y -= (CGFloat(rows) * d.mathGridRowHeight + 2)
        }

        // 5. Trailing text after arithmetic grid
        if let trailingAttr = plan.trailingAttr {
            y -= 4
            let th = plan.trailingHeight - 6
            drawAttributed(trailingAttr, in: CGRect(x: originX + 14, y: y - th, width: contentW - 14, height: th), context: pdf)
            y -= (th + 2)
        }

        // 6. Adaptive choice options grid
        let opts = plan.item.question.options
        if !opts.isEmpty {
            y -= 4
            let optIndent: CGFloat = 14
            let optAvailW = plan.textColumnWidth - optIndent
            let colW = (optAvailW - CGFloat(plan.optionColumns - 1) * 12) / CGFloat(plan.optionColumns)
            for (rowIndex, rowH) in plan.optionRowHeights.enumerated() {
                for col in 0..<plan.optionColumns {
                    let idx = rowIndex * plan.optionColumns + col
                    guard idx < opts.count else { continue }
                    let attr = makeAttributed(opts[idx], fontSize: d.optionFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 3.5)
                    let x = originX + optIndent + CGFloat(col) * (colW + 12)
                    drawAttributed(attr, in: CGRect(x: x, y: y - rowH, width: colW, height: rowH), context: pdf)
                }
                y -= rowH
            }
        }

        // Ensure cursor clears side-by-side figure before drawing answer lines
        if case let .sideBySideRight(_, drawSize) = plan.figurePlacement {
            y = min(y, topY - drawSize.height - 4)
        }

        // 7. Dashed handwriting answer lines
        if plan.answerLinesCount > 0 {
            let showDaPrefix = plan.item.question.type.contains("应用") || plan.item.question.type.contains("解答") || plan.item.question.type.contains("解决")
            pdf.saveGState()
            pdf.setStrokeColor(NSColor(white: 0.72, alpha: 1).cgColor)
            pdf.setLineWidth(0.7)
            pdf.setLineDash(phase: 0, lengths: [2.5, 2.5])
            for lineIdx in 0..<plan.answerLinesCount {
                y -= d.answerLineGap
                let isLast = (lineIdx == plan.answerLinesCount - 1)
                let lineStartX: CGFloat
                if showDaPrefix && isLast {
                    drawSingleBoxText(
                        "答：",
                        fontSize: d.stemFontSize - 1,
                        weight: .medium,
                        color: NSColor(white: 0.30, alpha: 1),
                        alignment: .left,
                        in: CGRect(x: originX + 14, y: y - 2, width: 26, height: 18),
                        context: pdf
                    )
                    lineStartX = originX + 38
                } else {
                    lineStartX = originX + 14
                }
                pdf.move(to: CGPoint(x: lineStartX, y: y))
                pdf.addLine(to: CGPoint(x: originX + contentW, y: y))
                pdf.strokePath()
            }
            pdf.restoreGState()
        }
    }

    private static func drawArithmeticCell(
        _ equation: String,
        x: CGFloat,
        baselineTopY: CGFloat,
        density: ExamWorksheetDensity,
        context pdf: CGContext
    ) {
        let fontSize = density.stemFontSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let parts = equation.components(separatedBy: "____")
        var cursorX = x
        let boxW = density.mathBoxWidth
        let boxH = density.mathBoxHeight
        let textY = baselineTopY - fontSize - 3

        for (i, part) in parts.enumerated() {
            if !part.isEmpty {
                let spaced = part
                    .replacingOccurrences(of: "+", with: " + ")
                    .replacingOccurrences(of: "-", with: " − ")
                    .replacingOccurrences(of: "=", with: " = ")
                    .replacingOccurrences(of: "  ", with: " ")
                let attr = NSAttributedString(
                    string: spaced,
                    attributes: [.font: font, .foregroundColor: NSColor(white: 0.10, alpha: 1)]
                )
                let line = CTLineCreateWithAttributedString(attr)
                let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                pdf.saveGState()
                pdf.textMatrix = .identity
                pdf.textPosition = CGPoint(x: cursorX, y: textY)
                CTLineDraw(line, pdf)
                pdf.restoreGState()
                cursorX += w + 2
            }
            if i < parts.count - 1 {
                let boxRect = CGRect(x: cursorX, y: textY - 4, width: boxW, height: boxH)
                pdf.saveGState()
                pdf.setStrokeColor(NSColor(white: 0.35, alpha: 1).cgColor)
                pdf.setLineWidth(0.85)
                let rounded = CGPath(roundedRect: boxRect, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
                pdf.addPath(rounded)
                pdf.strokePath()
                pdf.restoreGState()
                cursorX += boxW + 4
            }
        }
    }

    // MARK: - CoreText Typography Helpers

    private static func makeQuestionStemAttributed(
        numberLabel: String,
        sourceBadge: String?,
        stem: String,
        density: ExamWorksheetDensity
    ) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = density.lineSpacing
        para.lineBreakMode = .byWordWrapping

        let result = NSMutableAttributedString()
        result.append(NSAttributedString(
            string: numberLabel,
            attributes: [
                .font: NSFont.systemFont(ofSize: density.stemFontSize, weight: .bold),
                .foregroundColor: NSColor(white: 0.08, alpha: 1),
                .paragraphStyle: para,
            ]
        ))
        if let badge = sourceBadge {
            result.append(NSAttributedString(
                string: "[\(badge)] ",
                attributes: [
                    .font: NSFont.systemFont(ofSize: max(8.5, density.stemFontSize - 3.0), weight: .regular),
                    .foregroundColor: NSColor(white: 0.52, alpha: 1),
                    .paragraphStyle: para,
                ]
            ))
        }
        result.append(NSAttributedString(
            string: stem,
            attributes: [
                .font: NSFont.systemFont(ofSize: density.stemFontSize, weight: .regular),
                .foregroundColor: NSColor(white: 0.10, alpha: 1),
                .paragraphStyle: para,
            ]
        ))
        return result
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

    private static func measureHeight(_ attr: NSAttributedString, width: CGFloat) -> CGFloat {
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: attr.length),
            nil,
            CGSize(width: max(40, width), height: .greatestFiniteMagnitude),
            nil
        )
        return ceil(size.height) + 2
    }

    private static func measureSingleLineWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let attr = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .regular)])
        let line = CTLineCreateWithAttributedString(attr)
        return ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }

    private static func drawAttributed(_ attr: NSAttributedString, in rect: CGRect, context pdf: CGContext) {
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
        pdf.saveGState()
        pdf.textMatrix = .identity
        CTFrameDraw(frame, pdf)
        pdf.restoreGState()
    }

    private static func drawSingleBoxText(
        _ text: String,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment,
        in rect: CGRect,
        context pdf: CGContext
    ) {
        let attr = makeAttributed(text, fontSize: fontSize, weight: weight, color: color, lineSpacing: 2, alignment: alignment)
        drawAttributed(attr, in: rect, context: pdf)
    }
}
