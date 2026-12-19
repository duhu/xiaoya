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

public enum ExamWorksheetColumns: String, CaseIterable, Codable, Sendable, Identifiable {
    case double = "双栏"
    case single = "单栏"

    public var id: String { rawValue }
}

public enum ExamWorksheetFontScale: String, CaseIterable, Codable, Sendable, Identifiable {
    case standard = "标准"
    case large = "大号"

    public var id: String { rawValue }

    public var bodyPt: CGFloat {
        switch self {
        case .standard: return 12.0
        case .large: return 14.0
        }
    }
}

public enum ExamWorksheetGap: String, CaseIterable, Codable, Sendable, Identifiable {
    case tight = "无间距"
    case normal = "少间距"
    case wide = "大间距"

    public var id: String { rawValue }

    public var baseMm: Double {
        switch self {
        case .tight: return 2.0
        case .normal: return 9.0
        case .wide: return 20.0
        }
    }
}

public enum ExamWorksheetAnswerPosition: String, CaseIterable, Codable, Sendable, Identifiable {
    case end = "统一放到最后"
    case after = "跟在题目后"

    public var id: String { rawValue }
}

public struct ExamA4PreviewItem: Identifiable, Sendable {
    public let id: String
    public let questionId: String
    public let displayNumber: Int
    public let sourceLabel: String
    public let bodyText: String
    public let answerText: String?
    public let isAnswerBlock: Bool
    public let figures: [CGImage]
    public let bottomGapMm: Double
    public let extraHeightMm: Double
    public let estimatedHeightMm: Double
    public let showsResizeHandle: Bool
}

public struct ExamA4PreviewPage: Identifiable, Sendable {
    public let id: Int
    public let pageNumber: Int
    public let headerTitle: String
    public let totalQuestions: Int
    public let isAnswerSection: Bool
    public let leftColumn: [ExamA4PreviewItem]
    public let rightColumn: [ExamA4PreviewItem]
}

public struct ExamWorksheetOptions: Equatable, Sendable {
    public var title: String
    public var density: ExamWorksheetDensity
    public var renumberSequentially: Bool
    public var showOriginalNumberBadge: Bool
    public var grouping: ExamWorksheetGrouping
    public var showHeaderInfoLine: Bool
    public var figureOptions: ExamFigureCleanOptions
    public var columns: ExamWorksheetColumns
    public var fontScale: ExamWorksheetFontScale
    public var questionGap: ExamWorksheetGap
    public var showQuestions: Bool
    public var showAnswers: Bool
    public var answerPosition: ExamWorksheetAnswerPosition
    public var customQuestionOrder: [String]
    public var extraHeightMmByQuestionId: [String: Double]
    public var useUnifiedA4Layout: Bool

    public init(
        title: String = "数学错题练习",
        density: ExamWorksheetDensity = .juniorLarge,
        renumberSequentially: Bool = true,
        showOriginalNumberBadge: Bool = true,
        grouping: ExamWorksheetGrouping = .keepOrder,
        showHeaderInfoLine: Bool = true,
        figureOptions: ExamFigureCleanOptions = ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: true),
        columns: ExamWorksheetColumns = .double,
        fontScale: ExamWorksheetFontScale = .standard,
        questionGap: ExamWorksheetGap = .normal,
        showQuestions: Bool = true,
        showAnswers: Bool = false,
        answerPosition: ExamWorksheetAnswerPosition = .end,
        customQuestionOrder: [String] = [],
        extraHeightMmByQuestionId: [String: Double] = [:],
        useUnifiedA4Layout: Bool = true
    ) {
        self.title = title
        self.density = density
        self.renumberSequentially = renumberSequentially
        self.showOriginalNumberBadge = showOriginalNumberBadge
        self.grouping = grouping
        self.showHeaderInfoLine = showHeaderInfoLine
        self.figureOptions = figureOptions
        self.columns = columns
        self.fontScale = fontScale
        self.questionGap = questionGap
        self.showQuestions = showQuestions
        self.showAnswers = showAnswers
        self.answerPosition = answerPosition
        self.customQuestionOrder = customQuestionOrder
        self.extraHeightMmByQuestionId = extraHeightMmByQuestionId
        self.useUnifiedA4Layout = useUnifiedA4Layout
    }
}

// MARK: - Publication-Grade A4 Worksheet Renderer

public enum ExamWorksheetRenderer {
    struct PreparedQuestion {
        let displayIndex: Int
        let groupTitle: String?
        let originalNumber: String
        let question: ExamExtractedQuestion
        let structured: ExamStructuredQuestion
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
        if options.useUnifiedA4Layout {
            return try renderUnifiedA4PDF(sheets: sheets, options: options)
        }
        let prepared = try prepareQuestions(from: sheets, options: options)
        // Pass 1: measure total pages accurately
        let totalPages = try renderPass(prepared: prepared, options: options, knownTotalPages: nil).pageCount
        // Pass 2: draw final PDF with "第 X 页 / 共 Y 页"
        return try renderPass(prepared: prepared, options: options, knownTotalPages: max(1, totalPages)).data
    }

    // MARK: - Unified Backend-Parity A4 Layout (Matches math-print.css & math.js 1:1)

    private static let mmToPt: CGFloat = 72.0 / 25.4
    private static let a4MarginMm: CGFloat = 14.0
    private static let a4HeaderMm: CGFloat = 12.0
    private static let a4HeaderGapMm: CGFloat = 5.0
    private static let a4BodyMm: CGFloat = 250.0
    private static let a4ColumnGapMm: CGFloat = 9.0
    private static let a4MaxFigureMm: CGFloat = 65.0

    private static func orderedPreparedQuestions(
        from sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions
    ) throws -> [(key: String, sourceTitle: String, prepared: PreparedQuestion)] {
        let basePrepared = try prepareQuestions(from: sheets, options: options)
        var titleByQuestionId: [String: String] = [:]
        for sheet in sheets {
            for q in sheet.document.questions where q.isIncluded {
                let parts = [sheet.title, q.number.isEmpty ? "" : "第\(q.number)题"].filter { !$0.isEmpty }
                titleByQuestionId[q.id] = parts.joined(separator: " · ")
            }
        }
        let keyed = basePrepared.map { item in
            let src = titleByQuestionId[item.question.id] ?? (item.originalNumber.isEmpty ? item.question.type : "第\(item.originalNumber)题")
            return (key: item.question.id, sourceTitle: src, prepared: item)
        }
        guard !options.customQuestionOrder.isEmpty else { return keyed }
        let orderMap = Dictionary(uniqueKeysWithValues: options.customQuestionOrder.enumerated().map { ($1, $0) })
        return keyed.sorted { lhs, rhs in
            let li = orderMap[lhs.key] ?? Int.max
            let ri = orderMap[rhs.key] ?? Int.max
            if li != ri { return li < ri }
            return lhs.prepared.displayIndex < rhs.prepared.displayIndex
        }
    }

    private static func bodyAttributedString(
        text: String,
        fontSizePt: CGFloat,
        color: NSColor,
        lineHeightMultiple: CGFloat = 1.65
    ) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeightMultiple
        paragraph.lineBreakMode = .byWordWrapping
        let font = NSFont(name: "Songti SC", size: fontSizePt) ?? NSFont.systemFont(ofSize: fontSizePt)
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ])
    }

    private static func buildUnifiedItemText(
        _ item: PreparedQuestion,
        displayIndex: Int,
        includePassage: Bool,
        isAnswerSection: Bool
    ) -> (body: String, inlineAnswer: String?) {
        if isAnswerSection {
            let answer = [item.question.answerSummary, item.question.solution]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? "—"
            return ("\(displayIndex). \(answer)", nil)
        }
        var lines: [String] = []
        if includePassage, let passage = item.passage {
            if !passage.title.isEmpty { lines.append("【\(passage.title)】") }
            lines.append(passage.content)
        }
        let stemLine = "\(displayIndex). \(item.question.stem)"
        lines.append(stemLine)
        for mat in item.structured.materials {
            if let title = mat.title?.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty,
               !item.question.stem.contains(title) {
                lines.append("【\(title)】")
            }
            for p in mat.paragraphs {
                let clean = p.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !item.question.stem.contains(clean) {
                    lines.append(clean)
                }
            }
            if !mat.items.isEmpty {
                let joined = mat.items.joined(separator: "   ")
                if !item.question.stem.contains(joined) {
                    lines.append(joined)
                }
            }
            for row in mat.tableRows {
                let rowText = row.joined(separator: " | ")
                if !rowText.isEmpty && !item.question.stem.contains(rowText) {
                    lines.append(rowText)
                }
            }
        }
        for sub in item.structured.subQuestions {
            let prompt = sub.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !prompt.isEmpty && !item.question.stem.contains(prompt) {
                lines.append("\(sub.label) \(prompt)")
            }
        }
        for opt in item.question.options {
            lines.append(opt)
        }
        let answer = [item.question.answerSummary, item.question.solution]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return (lines.joined(separator: "\n"), answer)
    }

    private static func estimateItemHeightPt(
        source: String,
        body: String,
        inlineAnswer: String?,
        figures: [CGImage],
        bottomGapMm: Double,
        columnWidthPt: CGFloat,
        fontScale: ExamWorksheetFontScale
    ) -> CGFloat {
        let bodyPt = fontScale.bodyPt
        var total: CGFloat = 14.0 + 3.0 // source line (10pt * 1.4)
        let bodyAttr = bodyAttributedString(text: body, fontSizePt: bodyPt, color: .black)
        let bodySize = CTFramesetterSuggestFrameSizeWithConstraints(
            CTFramesetterCreateWithAttributedString(bodyAttr),
            CFRange(location: 0, length: bodyAttr.length),
            nil,
            CGSize(width: columnWidthPt, height: .greatestFiniteMagnitude),
            nil
        )
        total += ceil(bodySize.height) + 4.0

        let maxFigH = a4MaxFigureMm * mmToPt
        for fig in figures {
            let aspect = max(0.05, CGFloat(fig.height) / max(1, CGFloat(fig.width)))
            let drawW = min(columnWidthPt, maxFigH / aspect)
            let drawH = min(maxFigH, drawW * aspect)
            total += drawH + 8.0
        }

        if let inlineAnswer, !inlineAnswer.isEmpty {
            let ansAttr = bodyAttributedString(text: "参考答案  \(inlineAnswer)", fontSizePt: bodyPt, color: .black)
            let ansSize = CTFramesetterSuggestFrameSizeWithConstraints(
                CTFramesetterCreateWithAttributedString(ansAttr),
                CFRange(location: 0, length: ansAttr.length),
                nil,
                CGSize(width: columnWidthPt, height: .greatestFiniteMagnitude),
                nil
            )
            total += ceil(ansSize.height) + 4.0
        }

        total += CGFloat(bottomGapMm) * mmToPt
        return total
    }

    /// Builds interactive A4 preview pages matching `ExamWorksheetRenderer.renderPDFData` 1:1.
    public static func buildA4PreviewPages(
        sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions
    ) -> [ExamA4PreviewPage] {
        guard let ordered = try? orderedPreparedQuestions(from: sheets, options: options) else {
            return []
        }
        let effectiveShowQ = options.showQuestions || !options.showAnswers
        let effectiveShowA = options.showAnswers
        let colCount = options.columns == .double ? 2 : 1
        let pageWidthPt = 210.0 * mmToPt
        let contentWidthPt = pageWidthPt - (a4MarginMm * 2.0 * mmToPt)
        let colWidthPt = colCount == 2
            ? (contentWidthPt - a4ColumnGapMm * mmToPt) / 2.0
            : contentWidthPt
        let maxColHeightPt = a4BodyMm * mmToPt
        let cleanTitle = options.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "数学错题练习"
            : options.title.trimmingCharacters(in: .whitespacesAndNewlines)

        var groups: [(title: String, isAnswer: Bool, items: [ExamA4PreviewItem])] = []
        if effectiveShowQ {
            var emittedPassages: Set<String> = []
            let qItems: [ExamA4PreviewItem] = ordered.enumerated().map { idx, entry in
                let includePassage: Bool = {
                    guard let pKey = entry.prepared.passageKey else { return false }
                    return emittedPassages.insert(pKey).inserted
                }()
                let text = buildUnifiedItemText(
                    entry.prepared,
                    displayIndex: idx + 1,
                    includePassage: includePassage,
                    isAnswerSection: false
                )
                let extraMm = max(0, min(120, options.extraHeightMmByQuestionId[entry.key] ?? 0))
                let gapMm = options.questionGap.baseMm + extraMm
                let inlineAns = (effectiveShowA && options.answerPosition == .after) ? (text.inlineAnswer ?? "—") : nil
                let sourceText = "\(idx + 1)  /  \(entry.sourceTitle)"
                let estPt = estimateItemHeightPt(
                    source: sourceText,
                    body: text.body,
                    inlineAnswer: inlineAns,
                    figures: entry.prepared.cleanedFigures,
                    bottomGapMm: gapMm,
                    columnWidthPt: colWidthPt,
                    fontScale: options.fontScale
                )
                return ExamA4PreviewItem(
                    id: entry.key,
                    questionId: entry.key,
                    displayNumber: idx + 1,
                    sourceLabel: sourceText,
                    bodyText: text.body,
                    answerText: inlineAns,
                    isAnswerBlock: false,
                    figures: entry.prepared.cleanedFigures,
                    bottomGapMm: gapMm,
                    extraHeightMm: extraMm,
                    estimatedHeightMm: Double(estPt / mmToPt),
                    showsResizeHandle: true
                )
            }
            groups.append((cleanTitle, false, qItems))
        }
        if effectiveShowA && (!effectiveShowQ || options.answerPosition == .end) {
            let aItems: [ExamA4PreviewItem] = ordered.enumerated().map { idx, entry in
                let text = buildUnifiedItemText(
                    entry.prepared,
                    displayIndex: idx + 1,
                    includePassage: false,
                    isAnswerSection: true
                )
                let gapMm = options.questionGap.baseMm
                let sourceText = "\(idx + 1)  /  \(entry.sourceTitle)"
                let estPt = estimateItemHeightPt(
                    source: sourceText,
                    body: text.body,
                    inlineAnswer: nil,
                    figures: [],
                    bottomGapMm: gapMm,
                    columnWidthPt: colWidthPt,
                    fontScale: options.fontScale
                )
                return ExamA4PreviewItem(
                    id: "ans_\(entry.key)",
                    questionId: entry.key,
                    displayNumber: idx + 1,
                    sourceLabel: sourceText,
                    bodyText: text.body,
                    answerText: nil,
                    isAnswerBlock: true,
                    figures: [],
                    bottomGapMm: gapMm,
                    extraHeightMm: 0,
                    estimatedHeightMm: Double(estPt / mmToPt),
                    showsResizeHandle: false
                )
            }
            groups.append(("参考答案", true, aItems))
        }

        var pages: [ExamA4PreviewPage] = []
        var pageNo = 0
        for group in groups {
            var left: [ExamA4PreviewItem] = []
            var right: [ExamA4PreviewItem] = []
            var usedPt: CGFloat = 0
            var onRight = false

            func flushPage() {
                pageNo += 1
                pages.append(ExamA4PreviewPage(
                    id: pageNo,
                    pageNumber: pageNo,
                    headerTitle: group.title,
                    totalQuestions: ordered.count,
                    isAnswerSection: group.isAnswer,
                    leftColumn: left,
                    rightColumn: right
                ))
                left = []
                right = []
                usedPt = 0
                onRight = false
            }

            for item in group.items {
                let itemPt = CGFloat(item.estimatedHeightMm) * mmToPt
                let colHasItem = onRight ? !right.isEmpty : !left.isEmpty
                if usedPt + itemPt > maxColHeightPt + 1 && colHasItem {
                    if colCount == 2 && !onRight {
                        onRight = true
                        usedPt = 0
                    } else {
                        flushPage()
                    }
                }
                if onRight {
                    right.append(item)
                } else {
                    left.append(item)
                }
                usedPt += itemPt
            }
            if !left.isEmpty || !right.isEmpty || group.items.isEmpty {
                flushPage()
            }
        }
        return pages
    }

    private static func renderUnifiedA4PDF(
        sheets: [ExamDocumentExporter.ExportSheetInput],
        options: ExamWorksheetOptions
    ) throws -> Data {
        let pages = buildA4PreviewPages(sheets: sheets, options: options)
        let pageW: CGFloat = 210.0 * mmToPt
        let pageH: CGFloat = 297.0 * mmToPt
        let margin: CGFloat = a4MarginMm * mmToPt
        let contentW = pageW - margin * 2
        let colCount = options.columns == .double ? 2 : 1
        let colGap = a4ColumnGapMm * mmToPt
        let colW = colCount == 2 ? (contentW - colGap) / 2.0 : contentW
        let headerH = a4HeaderMm * mmToPt
        let headerGap = a4HeaderGapMm * mmToPt
        let bodyTopY = pageH - margin - headerH - headerGap
        let bodyBottomY = bodyTopY - a4BodyMm * mmToPt
        let maxFigH = a4MaxFigureMm * mmToPt
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let mutedColor = NSColor(srgbRed: 94.0 / 255.0, green: 113.0 / 255.0, blue: 129.0 / 255.0, alpha: 1.0)
        let inkColor = NSColor(srgbRed: 25.0 / 255.0, green: 42.0 / 255.0, blue: 56.0 / 255.0, alpha: 1.0)
        let ansColor = NSColor(srgbRed: 38.0 / 255.0, green: 77.0 / 255.0, blue: 115.0 / 255.0, alpha: 1.0)
        let ruleColor = NSColor(srgbRed: 172.0 / 255.0, green: 187.0 / 255.0, blue: 201.0 / 255.0, alpha: 1.0)

        func drawPass(knownTotalPages: Int?) throws -> (Data, Int) {
            let buffer = NSMutableData()
            guard let c = CGDataConsumer(data: buffer as CFMutableData),
                  let ctx = CGContext(consumer: c, mediaBox: &mediaBox, nil) else {
                throw ExamCropError.exportFailed("PDF 内存上下文初始化失败")
            }
            var pageIdx = 0
            func openSheet(headerTitle: String, totalQuestions: Int) {
                if pageIdx > 0 { ctx.endPDFPage() }
                pageIdx += 1
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fill(mediaBox)
                ctx.restoreGState()

                let headRect = CGRect(x: margin, y: pageH - margin - headerH + 6, width: contentW, height: headerH - 6)
                drawSingleBoxText(
                    "\(headerTitle)   /   共 \(totalQuestions) 题",
                    fontSize: 14,
                    weight: .semibold,
                    color: inkColor,
                    alignment: .left,
                    in: headRect,
                    context: ctx
                )
                ctx.saveGState()
                ctx.setStrokeColor(ruleColor.cgColor)
                ctx.setLineWidth(1.0)
                let ruleY = pageH - margin - headerH
                ctx.move(to: CGPoint(x: margin, y: ruleY))
                ctx.addLine(to: CGPoint(x: pageW - margin, y: ruleY))
                ctx.strokePath()
                ctx.restoreGState()

                let folio = knownTotalPages.map { "第 \(pageIdx) 页 / 共 \($0) 页" } ?? "第 \(pageIdx) 页"
                drawSingleBoxText(
                    folio,
                    fontSize: 10,
                    weight: .regular,
                    color: mutedColor,
                    alignment: .center,
                    in: CGRect(x: margin, y: 6.0 * mmToPt, width: contentW, height: 14),
                    context: ctx
                )
            }

            func drawTextPaginated(
                _ attr: NSAttributedString,
                columnX: CGFloat,
                cursorY: inout CGFloat,
                headerTitle: String,
                totalQuestions: Int
            ) {
                let setter = CTFramesetterCreateWithAttributedString(attr)
                var offset = 0
                while offset < attr.length {
                    var availH = cursorY - bodyBottomY
                    if availH < 20 {
                        openSheet(headerTitle: headerTitle, totalQuestions: totalQuestions)
                        cursorY = bodyTopY
                        availH = cursorY - bodyBottomY
                    }
                    let probe = CTFramesetterCreateFrame(
                        setter,
                        CFRange(location: offset, length: 0),
                        CGPath(rect: CGRect(x: 0, y: 0, width: colW, height: availH), transform: nil),
                        nil
                    )
                    let vis = CTFrameGetVisibleStringRange(probe)
                    if vis.length <= 0 { break }
                    let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                        setter,
                        CFRange(location: offset, length: vis.length),
                        nil,
                        CGSize(width: colW, height: availH),
                        nil
                    )
                    let drawH = min(availH, ceil(suggested.height) + 2)
                    let frameRect = CGRect(x: columnX, y: cursorY - drawH, width: colW, height: drawH)
                    let drawFrame = CTFramesetterCreateFrame(
                        setter,
                        CFRange(location: offset, length: vis.length),
                        CGPath(rect: frameRect, transform: nil),
                        nil
                    )
                    ctx.saveGState()
                    ctx.textMatrix = .identity
                    CTFrameDraw(drawFrame, ctx)
                    ctx.restoreGState()
                    cursorY -= drawH
                    offset += vis.length
                }
            }

            for page in pages {
                openSheet(headerTitle: page.headerTitle, totalQuestions: page.totalQuestions)
                let columns: [(CGFloat, [ExamA4PreviewItem])] = colCount == 2
                    ? [(margin, page.leftColumn), (margin + colW + colGap, page.rightColumn)]
                    : [(margin, page.leftColumn + page.rightColumn)]
                for (colX, items) in columns {
                    var cursorY = bodyTopY
                    for item in items {
                        if cursorY - 18 < bodyBottomY {
                            openSheet(headerTitle: page.headerTitle, totalQuestions: page.totalQuestions)
                            cursorY = bodyTopY
                        }
                        drawSingleBoxText(
                            item.sourceLabel,
                            fontSize: 10,
                            weight: .regular,
                            color: mutedColor,
                            alignment: .left,
                            in: CGRect(x: colX, y: cursorY - 14, width: colW, height: 14),
                            context: ctx
                        )
                        cursorY -= 17

                        let bodyAttr = bodyAttributedString(
                            text: item.bodyText,
                            fontSizePt: options.fontScale.bodyPt,
                            color: item.isAnswerBlock ? ansColor : inkColor
                        )
                        drawTextPaginated(
                            bodyAttr,
                            columnX: colX,
                            cursorY: &cursorY,
                            headerTitle: page.headerTitle,
                            totalQuestions: page.totalQuestions
                        )
                        cursorY -= 4

                        for fig in item.figures {
                            let aspect = max(0.05, CGFloat(fig.height) / max(1, CGFloat(fig.width)))
                            let drawW = min(colW, maxFigH / aspect)
                            let drawH = min(maxFigH, drawW * aspect)
                            if cursorY - drawH < bodyBottomY {
                                openSheet(headerTitle: page.headerTitle, totalQuestions: page.totalQuestions)
                                cursorY = bodyTopY
                            }
                            let figX = colX + (colW - drawW) / 2.0
                            ctx.draw(fig, in: CGRect(x: figX, y: cursorY - drawH, width: drawW, height: drawH))
                            cursorY -= (drawH + 8)
                        }

                        if let ans = item.answerText, !ans.isEmpty {
                            let ansAttr = bodyAttributedString(
                                text: "参考答案  \(ans)",
                                fontSizePt: options.fontScale.bodyPt,
                                color: ansColor
                            )
                            drawTextPaginated(
                                ansAttr,
                                columnX: colX,
                                cursorY: &cursorY,
                                headerTitle: page.headerTitle,
                                totalQuestions: page.totalQuestions
                            )
                            cursorY -= 4
                        }

                        cursorY -= CGFloat(item.bottomGapMm) * mmToPt
                    }
                }
            }

            if pageIdx == 0 {
                openSheet(headerTitle: options.title, totalQuestions: 0)
            }
            ctx.endPDFPage()
            ctx.closePDF()
            return (buffer as Data, pageIdx)
        }

        let pass1 = try drawPass(knownTotalPages: nil)
        let pass2 = try drawPass(knownTotalPages: max(1, pass1.1))
        return pass2.0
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
    ) throws -> [PreparedQuestion] {
        struct RawEntry {
            let sheetIndex: Int
            let orderIndex: Int
            let question: ExamExtractedQuestion
            let passage: ExamExtractedPassage?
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

            let cleanedFigs = try sheets[entry.sheetIndex].figures(
                for: entry.question, options: options.figureOptions,
                decodedPage: &decodedSheetImages[entry.sheetIndex]
            )

            // Keep shared external `entry.passage` deduplicated via `emittedPassageIds` in `renderPass`,
            // while inline composite materials (e.g. Chinese reading / English word banks) live in `structured.materials`.
            let resolvedStructured = entry.question.resolvedStructured(passage: nil)
            result.append(PreparedQuestion(
                displayIndex: idx + 1,
                groupTitle: groupTitle,
                originalNumber: entry.question.number,
                question: entry.question,
                structured: resolvedStructured,
                passage: entry.passage,
                passageKey: entry.passage.map { sheets[entry.sheetIndex].passageKey($0.id, sheetIndex: entry.sheetIndex) },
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

            // Optional Shared Reading Passage (scoped per sheet so identical passage IDs across pages never collide;
            // skipped if already promoted into `item.structured.materials` to avoid drawing twice!)
            let structuredHasProse = item.structured.materials.contains(where: { $0.kind == .prose })
            if !structuredHasProse, let passage = item.passage, let passageKey = item.passageKey, !emittedPassageIds.contains(passageKey) {
                emittedPassageIds.insert(passageKey)
                let pAttr = NSMutableAttributedString()
                if !passage.title.isEmpty {
                    pAttr.append(makeAttributed("【\(passage.title)】\n", fontSize: density.passageFontSize + 1.0, weight: .bold, color: NSColor(white: 0.10, alpha: 1), lineSpacing: 4, alignment: .center))
                }
                let pLines = passage.content.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                for (pIdx, line) in pLines.enumerated() {
                    let prefix = line.count >= 24 ? "　　" : ""
                    let suffix = (pIdx + 1 < pLines.count) ? "\n" : ""
                    pAttr.append(makeAttributed(prefix + line + suffix, fontSize: density.passageFontSize, weight: .regular, color: NSColor(white: 0.16, alpha: 1), lineSpacing: density.lineSpacing))
                }
                if pAttr.length > 0 {
                    drawPaginatedPassage(pAttr)
                }
            }

            // Emit inline structured materials (prose reading box, annotations, word bank, data tables)
            if !item.structured.materials.isEmpty {
                // Draw clean question header right above the reading materials if the question has no separate leadIn
                let headerOnly = buildHeaderLineIfMaterialsLead(item: item, options: options)
                if let headerAttr = headerOnly {
                    let hh = measureHeight(headerAttr, width: contentW)
                    ensureSpace(hh + 60)
                    drawAttributed(headerAttr, in: CGRect(x: marginX, y: cursorY - hh, width: contentW, height: hh), context: pdf)
                    cursorY -= (hh + 6)
                }
                for material in item.structured.materials {
                    drawStructuredMaterial(
                        material,
                        density: density,
                        marginX: marginX,
                        contentW: contentW,
                        ensureSpace: ensureSpace,
                        drawPaginatedPassage: drawPaginatedPassage,
                        getCursorY: { cursorY },
                        advanceCursorY: { delta in cursorY -= delta },
                        context: pdf
                    )
                }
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
                if plan.stemAttr.length > 0 {
                    drawPaginatedAttributed(plan.stemAttr, x: marginX, width: plan.textColumnWidth)
                }

                // 2. Figures (page-break cleanly per row)
                if case let .belowRows(rows, _) = plan.figurePlacement {
                    cursorY -= 8
                    for row in rows {
                        let gap: CGFloat = row.count >= 4 ? 10 : 16
                        let totalRowW = row.reduce(0) { $0 + $1.1.width } + CGFloat(max(0, row.count - 1)) * gap
                        let maxH = row.map(\.1.height).max() ?? 0
                        let clampedMaxH = min(maxH, maxBodyHeight - 24)
                        ensureSpace(clampedMaxH + 10)
                        var figX = marginX + max(0, (contentW - totalRowW) / 2)
                        for (fig, sz) in row {
                            let scale = sz.height > clampedMaxH ? (clampedMaxH / max(1, sz.height)) : 1.0
                            let drawW = sz.width * scale
                            let drawH = sz.height * scale
                            let figY = cursorY - clampedMaxH + (clampedMaxH - drawH) / 2
                            pdf.draw(fig, in: CGRect(x: figX, y: figY, width: drawW, height: drawH))
                            figX += drawW + gap
                        }
                        cursorY -= (clampedMaxH + 10)
                    }
                }

                // 3. Structured Calc Grid OR Legacy Arithmetic Grid row-by-row
                if !plan.calcItems.isEmpty {
                    cursorY -= 6
                    drawCalcItemsPaginated(
                        plan.calcItems,
                        columns: plan.calcColumns,
                        rowHeight: plan.calcRowHeight,
                        marginX: marginX,
                        contentW: contentW,
                        density: density,
                        ensureSpace: ensureSpace,
                        getCursorY: { cursorY },
                        advanceCursorY: { delta in cursorY -= delta },
                        context: pdf
                    )
                } else if let grid = plan.arithmeticGrid {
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
                let opts = plan.topOptions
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

                // 5b. Structured Sub-Questions (paginated cleanly per sub-question!)
                if !plan.subQuestionPlans.isEmpty {
                    cursorY -= 4
                    for sqPlan in plan.subQuestionPlans {
                        if sqPlan.totalHeight <= maxBodyHeight {
                            ensureSpace(sqPlan.totalHeight)
                            drawSubQuestion(sqPlan, originX: marginX + 10, topY: cursorY, availW: plan.textColumnWidth - 10, density: density, context: pdf)
                            cursorY -= sqPlan.totalHeight
                        } else {
                            drawPaginatedAttributed(sqPlan.promptAttr, x: marginX + 10, width: plan.textColumnWidth - 10)
                            cursorY -= 6
                        }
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

    // MARK: - Structured Materials Drawing (Prose Box, Annotations, Word Bank, Tables)

    private static let leadingChineseNumeralRegex = try? NSRegularExpression(pattern: #"^[一二三四五六七八九十]+[、\.．]\s*"#)

    private static func buildHeaderLineIfMaterialsLead(
        item: PreparedQuestion,
        options: ExamWorksheetOptions
    ) -> NSAttributedString? {
        let s = item.structured
        guard !s.materials.isEmpty else { return nil }
        let d = options.density
        let numLabel = options.renumberSequentially ? "\(item.displayIndex). " : (item.question.number.isEmpty ? "\(item.displayIndex). " : "\(item.question.number). ")
        let sourceBadge: String?
        if options.renumberSequentially && options.showOriginalNumberBadge && !item.originalNumber.isEmpty && item.originalNumber != "\(item.displayIndex)" {
            sourceBadge = "原第\(item.originalNumber)题"
        } else {
            sourceBadge = nil
        }
        var label = s.sectionLabel ?? (s.questionKind == .readingComposite ? "阅读理解" : s.questionKind.displayName)
        if options.renumberSequentially, let regex = leadingChineseNumeralRegex {
            let range = NSRange(label.startIndex..., in: label)
            let stripped = regex.stringByReplacingMatches(in: label, range: range, withTemplate: "").trimmingCharacters(in: .whitespaces)
            if !stripped.isEmpty {
                label = stripped
            }
        }
        if label == "大题" {
            label = s.questionKind == .readingComposite ? "阅读与练习" : s.questionKind.displayName
        }
        return makeQuestionStemAttributed(numberLabel: numLabel, sourceBadge: sourceBadge, stem: label, density: d)
    }

    private static func drawStructuredMaterial(
        _ material: ExamStructuredMaterial,
        density: ExamWorksheetDensity,
        marginX: CGFloat,
        contentW: CGFloat,
        ensureSpace: (CGFloat) -> Void,
        drawPaginatedPassage: (NSAttributedString) -> Void,
        getCursorY: () -> CGFloat,
        advanceCursorY: (CGFloat) -> Void,
        context pdf: CGContext
    ) {
        switch material.kind {
        case .prose:
            let attr = NSMutableAttributedString()
            if let title = material.title, !title.isEmpty {
                attr.append(makeAttributed(title + "\n", fontSize: density.passageFontSize + 1.2, weight: .bold, color: NSColor(white: 0.10, alpha: 1), lineSpacing: 4, alignment: .center))
            }
            for (idx, para) in material.paragraphs.enumerated() {
                let prefix = para.count >= 24 ? "　　" : ""
                let suffix = (idx + 1 < material.paragraphs.count) ? "\n" : ""
                attr.append(makeAttributed(prefix + para + suffix, fontSize: density.passageFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: density.lineSpacing))
            }
            if attr.length > 0 {
                drawPaginatedPassage(attr)
            }

        case .annotations:
            let body = (material.title ?? "注释") + "：" + material.items.joined(separator: "  ")
            let attr = makeAttributed(body, fontSize: max(9.0, density.passageFontSize - 0.8), weight: .regular, color: NSColor(white: 0.34, alpha: 1), lineSpacing: 3.5)
            let h = measureHeight(attr, width: contentW - 20)
            let boxH = h + 12
            ensureSpace(boxH + 8)
            let curY = getCursorY()
            let rect = CGRect(x: marginX, y: curY - boxH, width: contentW, height: boxH)
            pdf.saveGState()
            pdf.setFillColor(NSColor(white: 0.975, alpha: 1).cgColor)
            pdf.setStrokeColor(NSColor(white: 0.88, alpha: 1).cgColor)
            pdf.setLineWidth(0.5)
            pdf.addPath(CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil))
            pdf.drawPath(using: .fillStroke)
            pdf.restoreGState()
            drawAttributed(attr, in: CGRect(x: marginX + 10, y: curY - 6 - h, width: contentW - 20, height: h), context: pdf)
            advanceCursorY(boxH + 8)

        case .wordBank:
            let joined = material.items.joined(separator: "    ")
            let header = (material.title?.isEmpty == false ? "\(material.title!)：" : "") + joined
            let attr = makeAttributed(header, fontSize: density.optionFontSize, weight: .medium, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 4, alignment: .center)
            let h = measureHeight(attr, width: contentW - 24)
            let boxH = h + 14
            ensureSpace(boxH + 8)
            let curY = getCursorY()
            let rect = CGRect(x: marginX, y: curY - boxH, width: contentW, height: boxH)
            pdf.saveGState()
            pdf.setStrokeColor(NSColor(white: 0.55, alpha: 1).cgColor)
            pdf.setLineWidth(0.8)
            pdf.setLineDash(phase: 0, lengths: [4, 3])
            pdf.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
            pdf.strokePath()
            pdf.restoreGState()
            drawAttributed(attr, in: CGRect(x: marginX + 12, y: curY - 7 - h, width: contentW - 24, height: h), context: pdf)
            advanceCursorY(boxH + 8)

        case .table:
            guard !material.tableRows.isEmpty else { return }
            let colCount = max(1, material.tableRows.map(\.count).max() ?? 1)
            let colW = contentW / CGFloat(colCount)
            let rowH: CGFloat = 22
            let titleAttr: NSAttributedString? = (material.title?.isEmpty == false)
                ? makeAttributed(material.title!, fontSize: density.optionFontSize, weight: .semibold, color: NSColor(white: 0.16, alpha: 1), lineSpacing: 2, alignment: .center)
                : nil
            let titleH: CGFloat = titleAttr.map { measureHeight($0, width: contentW) + 4 } ?? 0
            let totalH = titleH + CGFloat(material.tableRows.count) * rowH
            ensureSpace(totalH + 8)
            var topY = getCursorY()
            if let titleAttr {
                let th = titleH - 4
                drawAttributed(titleAttr, in: CGRect(x: marginX, y: topY - th, width: contentW, height: th), context: pdf)
                topY -= titleH
            }
            pdf.saveGState()
            pdf.setStrokeColor(NSColor(white: 0.45, alpha: 1).cgColor)
            pdf.setLineWidth(0.6)
            for (rIdx, row) in material.tableRows.enumerated() {
                let rowY = topY - CGFloat(rIdx + 1) * rowH
                if rIdx == 0 {
                    pdf.setFillColor(NSColor(white: 0.95, alpha: 1).cgColor)
                    pdf.fill(CGRect(x: marginX, y: rowY, width: contentW, height: rowH))
                }
                for cIdx in 0..<colCount {
                    let cellRect = CGRect(x: marginX + CGFloat(cIdx) * colW, y: rowY, width: colW, height: rowH)
                    pdf.stroke(cellRect)
                    let text = cIdx < row.count ? row[cIdx] : ""
                    drawSingleBoxText(text, fontSize: density.optionFontSize - 0.5, weight: rIdx == 0 ? .semibold : .regular, color: NSColor(white: 0.14, alpha: 1), alignment: .center, in: cellRect.insetBy(dx: 4, dy: 3), context: pdf)
                }
            }
            pdf.restoreGState()
            advanceCursorY(totalH + 8)
        }
    }

    // MARK: - Atomic Question Measurement & Drawing

    private enum FigurePlacement {
        case none
        case sideBySideRight(image: CGImage, drawSize: CGSize)
        case belowRows(rows: [[(CGImage, CGSize)]], blockHeight: CGFloat)
    }

    private struct SubQuestionRenderPlan {
        let sub: ExamStructuredSubQuestion
        let promptAttr: NSAttributedString
        let promptHeight: CGFloat
        let optionColumns: Int
        let optionRowHeights: [CGFloat]
        let optionsHeight: CGFloat
        let answerLinesCount: Int
        let answerLinesHeight: CGFloat
        let totalHeight: CGFloat
    }

    private struct QuestionRenderPlan {
        let item: PreparedQuestion
        let numberLabel: String
        let sourceBadge: String?
        let stemText: String
        let calcItems: [ExamStructuredCalcItem]
        let calcColumns: Int
        let calcRowHeight: CGFloat
        let calcGridHeight: CGFloat
        let arithmeticGrid: ArithmeticGridLayout?
        let trailingText: String
        let textColumnWidth: CGFloat
        let stemAttr: NSAttributedString
        let stemHeight: CGFloat
        let gridHeight: CGFloat
        let trailingAttr: NSAttributedString?
        let trailingHeight: CGFloat
        let topOptions: [String]
        let optionColumns: Int
        let optionRowHeights: [CGFloat]
        let optionsHeight: CGFloat
        let subQuestionPlans: [SubQuestionRenderPlan]
        let subQuestionsHeight: CGFloat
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
        let structured = item.structured
        let materialsAlreadyDrewHeader = !structured.materials.isEmpty

        let numLabel: String
        if materialsAlreadyDrewHeader {
            numLabel = ""
        } else if options.renumberSequentially {
            numLabel = "\(item.displayIndex). "
        } else {
            numLabel = q.number.isEmpty ? "\(item.displayIndex). " : "\(q.number). "
        }

        let sourceBadge: String?
        if !materialsAlreadyDrewHeader && options.renumberSequentially && options.showOriginalNumberBadge && !item.originalNumber.isEmpty && item.originalNumber != "\(item.displayIndex)" {
            sourceBadge = "原第\(item.originalNumber)题"
        } else {
            sourceBadge = nil
        }

        // Prefer L2 structured calcItems; fallback to legacy parseArithmeticGrid if empty
        let calcItems = structured.calcItems
        let legacyGrid: ArithmeticGridLayout? = calcItems.isEmpty ? parseArithmeticGrid(stem: q.stem) : nil

        let primaryStemRaw: String
        let trailingRaw: String
        if !calcItems.isEmpty {
            primaryStemRaw = structured.leadIn ?? "算一算："
            trailingRaw = structured.stemParagraphs.joined(separator: "\n")
        } else if let legacyGrid {
            primaryStemRaw = legacyGrid.leadIn.isEmpty ? "算一算：" : legacyGrid.leadIn
            trailingRaw = legacyGrid.trailingText
        } else if !structured.subQuestions.isEmpty {
            let parts = ([structured.leadIn].compactMap { $0 } + structured.stemParagraphs).filter { !$0.isEmpty }
            primaryStemRaw = parts.joined(separator: "\n")
            trailingRaw = ""
        } else if !structured.stemParagraphs.isEmpty || structured.leadIn != nil {
            let parts = ([structured.leadIn].compactMap { $0 } + structured.stemParagraphs).filter { !$0.isEmpty }
            primaryStemRaw = parts.joined(separator: "\n")
            trailingRaw = ""
        } else {
            primaryStemRaw = q.stem
            trailingRaw = ""
        }

        let formattedStem = primaryStemRaw.isEmpty ? "" : formatTextForPrint(primaryStemRaw, density: d)
        let formattedTrailing = trailingRaw.isEmpty ? "" : formatTextForPrint(trailingRaw, density: d)

        // Decide figure placement using `structured.figureLayout` & multi-figure horizontal rows (2..5 per row!)
        var textColW = contentW
        let figurePlacement: FigurePlacement
        if item.cleanedFigures.isEmpty {
            figurePlacement = .none
        } else if allowSideBySideFigure,
                  item.cleanedFigures.count == 1,
                  calcItems.isEmpty,
                  legacyGrid == nil,
                  let fig = item.cleanedFigures.first,
                  (structured.figureLayout == .sideRight || CGFloat(fig.width) / max(1, CGFloat(fig.height)) <= 1.55) {
            let maxFigW = contentW * 0.34
            let maxFigH: CGFloat = d == .juniorLarge ? 145 : 125
            let scale = min(maxFigW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
            let drawSize = CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale)
            textColW = contentW - drawSize.width - 16
            figurePlacement = .sideBySideRight(image: fig, drawSize: drawSize)
        } else if item.cleanedFigures.count == 1 {
            let fig = item.cleanedFigures[0]
            let maxFigW = min(contentW - 24, 380)
            let maxFigH: CGFloat = d == .juniorLarge ? 175 : 148
            let scale = min(maxFigW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
            let sz = CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale)
            figurePlacement = .belowRows(rows: [[(fig, sz)]], blockHeight: sz.height + 10)
        } else {
            // 2..5 figures -> 1 crisp horizontal row! 6+ -> neat 3-column wrapped rows!
            let figs = item.cleanedFigures
            let colsPerRow = figs.count <= 5 ? figs.count : 3
            let gap: CGFloat = colsPerRow >= 4 ? 10 : 16
            let slotW = (contentW - CGFloat(colsPerRow - 1) * gap) / CGFloat(colsPerRow)
            let maxFigH: CGFloat = colsPerRow >= 4 ? (d == .juniorLarge ? 102 : 88) : (d == .juniorLarge ? 132 : 114)

            var rows: [[(CGImage, CGSize)]] = []
            var totalH: CGFloat = 0
            var idx = 0
            while idx < figs.count {
                let end = min(figs.count, idx + colsPerRow)
                let slice = figs[idx..<end]
                let sizedRow: [(CGImage, CGSize)] = slice.map { fig in
                    let scale = min(slotW / CGFloat(fig.width), maxFigH / CGFloat(fig.height), 1.0)
                    return (fig, CGSize(width: CGFloat(fig.width) * scale, height: CGFloat(fig.height) * scale))
                }
                let rowH = sizedRow.map(\.1.height).max() ?? 0
                rows.append(sizedRow)
                totalH += rowH + 10
                idx = end
            }
            figurePlacement = .belowRows(rows: rows, blockHeight: totalH)
        }

        // Build styled stem attributed string
        let stemAttr: NSAttributedString
        let stemH: CGFloat
        if numLabel.isEmpty && formattedStem.isEmpty {
            stemAttr = NSAttributedString(string: "")
            stemH = 0
        } else {
            stemAttr = makeQuestionStemAttributed(
                numberLabel: numLabel,
                sourceBadge: sourceBadge,
                stem: formattedStem,
                density: d
            )
            stemH = measureHeight(stemAttr, width: textColW)
        }

        // Structured calc grid sizing
        let calcColumns: Int
        let calcRowHeight: CGFloat
        let calcGridHeight: CGFloat
        if !calcItems.isEmpty {
            let style = calcItems[0].style
            switch style {
            case .verticalArea:
                calcColumns = 2
                calcRowHeight = d == .juniorLarge ? 104 : 92
            case .circle:
                calcColumns = 3
                calcRowHeight = d.mathGridRowHeight
            case .box, .blank:
                calcColumns = calcItems.count % 4 == 0 ? 4 : 3
                calcRowHeight = d.mathGridRowHeight
            }
            let rows = Int(ceil(Double(calcItems.count) / Double(calcColumns)))
            calcGridHeight = CGFloat(rows) * calcRowHeight + 8
        } else {
            calcColumns = 1
            calcRowHeight = 0
            calcGridHeight = 0
        }

        // Legacy arithmetic grid height (fallback)
        let legacyGridH: CGFloat
        if let legacyGrid {
            let rows = Int(ceil(Double(legacyGrid.equations.count) / Double(legacyGrid.columns)))
            legacyGridH = CGFloat(rows) * d.mathGridRowHeight + 8
        } else {
            legacyGridH = 0
        }

        // Trailing text height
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

        // Top-level choice options (only for non-composite questions)
        let topOptions = structured.subQuestions.isEmpty ? (structured.options.isEmpty ? q.options : structured.options) : []
        let (optCols, optRowHeights, optTotalH) = measureOptionGrid(topOptions, availW: textColW - 14, density: d)

        // Sub-questions (reading comprehension / multi-part geometry / cloze)
        var subPlans: [SubQuestionRenderPlan] = []
        var subTotalH: CGFloat = 0
        if !structured.subQuestions.isEmpty {
            let subW = textColW - 10
            for sq in structured.subQuestions {
                let promptText = formatTextForPrint(sq.prompt, density: d)
                let pAttr = makeSubQuestionPromptAttributed(label: "\(sq.label) ", prompt: promptText, density: d)
                let pH = measureHeight(pAttr, width: subW)
                let (sOptCols, sOptRows, sOptH) = measureOptionGrid(sq.options, availW: subW - 14, density: d)
                let sLines = (sq.options.isEmpty && sq.kind == "shortAnswer") ? 2 : 0
                let sLinesH: CGFloat = sLines > 0 ? CGFloat(sLines) * d.answerLineGap + 4 : 0
                let sqTotal = pH + sOptH + sLinesH + 6
                subPlans.append(SubQuestionRenderPlan(
                    sub: sq,
                    promptAttr: pAttr,
                    promptHeight: pH,
                    optionColumns: sOptCols,
                    optionRowHeights: sOptRows,
                    optionsHeight: sOptH,
                    answerLinesCount: sLines,
                    answerLinesHeight: sLinesH,
                    totalHeight: sqTotal
                ))
                subTotalH += sqTotal
            }
            subTotalH += 4
        }

        // Top-level answer writing lines (skip if sub-questions handle their own writing lines OR verticalCalc already provides generous scratchpad)
        let answerLines: Int
        if !subPlans.isEmpty || structured.questionKind == .verticalCalc || structured.questionKind == .oralCalc || !calcItems.isEmpty {
            answerLines = 0
        } else {
            answerLines = needsAnswerWritingLines(question: q, hasArithmeticGrid: legacyGrid != nil)
        }
        let answerH = answerLines > 0 ? CGFloat(answerLines) * d.answerLineGap + 8 : 0

        let effectiveGridH = max(calcGridHeight, legacyGridH)
        let topSectionH: CGFloat
        switch figurePlacement {
        case .none:
            topSectionH = stemH + effectiveGridH + trailingH + optTotalH + subTotalH
        case .sideBySideRight(_, let drawSize):
            topSectionH = max(stemH + optTotalH + subTotalH, drawSize.height + 4) + effectiveGridH + trailingH
        case .belowRows(_, let blockHeight):
            topSectionH = stemH + 8 + blockHeight + effectiveGridH + trailingH + optTotalH + subTotalH
        }

        return QuestionRenderPlan(
            item: item,
            numberLabel: numLabel,
            sourceBadge: sourceBadge,
            stemText: formattedStem,
            calcItems: calcItems,
            calcColumns: calcColumns,
            calcRowHeight: calcRowHeight,
            calcGridHeight: calcGridHeight,
            arithmeticGrid: legacyGrid,
            trailingText: formattedTrailing,
            textColumnWidth: textColW,
            stemAttr: stemAttr,
            stemHeight: stemH,
            gridHeight: effectiveGridH,
            trailingAttr: trailingAttr,
            trailingHeight: trailingH,
            topOptions: topOptions,
            optionColumns: optCols,
            optionRowHeights: optRowHeights,
            optionsHeight: optTotalH,
            subQuestionPlans: subPlans,
            subQuestionsHeight: subTotalH,
            figurePlacement: figurePlacement,
            answerLinesCount: answerLines,
            answerLinesHeight: answerH,
            totalHeight: topSectionH + answerH
        )
    }

    private static func measureOptionGrid(
        _ opts: [String],
        availW: CGFloat,
        density d: ExamWorksheetDensity
    ) -> (columns: Int, rowHeights: [CGFloat], totalHeight: CGFloat) {
        guard !opts.isEmpty else { return (1, [], 0) }
        let singleLineWidths = opts.map { measureSingleLineWidth($0, fontSize: d.optionFontSize) }
        let maxW = singleLineWidths.max() ?? 0
        let optCols: Int
        if opts.count <= 4 && maxW <= (availW - 36) / 4 {
            optCols = 4
        } else if maxW <= (availW - 16) / 2 {
            optCols = 2
        } else {
            optCols = 1
        }
        let colW = (availW - CGFloat(optCols - 1) * 12) / CGFloat(optCols)
        let rows = Int(ceil(Double(opts.count) / Double(optCols)))
        var optRowHeights: [CGFloat] = []
        var optTotalH: CGFloat = 0
        for r in 0..<rows {
            var rowMaxH: CGFloat = 0
            for c in 0..<optCols {
                let idx = r * optCols + c
                guard idx < opts.count else { continue }
                let attr = makeAttributed(opts[idx], fontSize: d.optionFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 3.5)
                rowMaxH = max(rowMaxH, measureHeight(attr, width: colW))
            }
            optRowHeights.append(rowMaxH + 5)
            optTotalH += rowMaxH + 5
        }
        return (optCols, optRowHeights, optTotalH + 4)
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
        if plan.stemAttr.length > 0 {
            drawAttributed(plan.stemAttr, in: CGRect(x: originX, y: y - plan.stemHeight, width: plan.textColumnWidth, height: plan.stemHeight), context: pdf)
        }

        // 2. Side-by-side right figure (if applicable)
        if case let .sideBySideRight(fig, drawSize) = plan.figurePlacement {
            let figX = originX + contentW - drawSize.width
            let figY = topY - drawSize.height
            pdf.draw(fig, in: CGRect(x: figX, y: figY, width: drawSize.width, height: drawSize.height))
        }

        y -= plan.stemHeight

        // 3. Below figure rows (2..5 side-by-side in 1 crisp horizontal row!)
        if case let .belowRows(rows, _) = plan.figurePlacement {
            y -= 8
            for row in rows {
                let gap: CGFloat = row.count >= 4 ? 10 : 16
                let totalRowW = row.reduce(0) { $0 + $1.1.width } + CGFloat(max(0, row.count - 1)) * gap
                let maxH = row.map(\.1.height).max() ?? 0
                var figX = originX + max(0, (contentW - totalRowW) / 2)
                for (fig, sz) in row {
                    let figY = y - maxH + (maxH - sz.height) / 2
                    pdf.draw(fig, in: CGRect(x: figX, y: figY, width: sz.width, height: sz.height))
                    figX += sz.width + gap
                }
                y -= (maxH + 10)
            }
        }

        // 4. Structured Calc Grid (vertical scratchpad / comparison ○ / oral boxes) OR Legacy Arithmetic Grid
        if !plan.calcItems.isEmpty {
            y -= 6
            let colW = (contentW - 14) / CGFloat(plan.calcColumns)
            for (idx, item) in plan.calcItems.enumerated() {
                let row = idx / plan.calcColumns
                let col = idx % plan.calcColumns
                let cellX = originX + 14 + CGFloat(col) * colW
                let cellTopY = y - CGFloat(row) * plan.calcRowHeight
                drawStructuredCalcCell(item, x: cellX, baselineTopY: cellTopY, density: d, context: pdf)
            }
            let rows = Int(ceil(Double(plan.calcItems.count) / Double(plan.calcColumns)))
            y -= (CGFloat(rows) * plan.calcRowHeight + 2)
        } else if let grid = plan.arithmeticGrid {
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

        // 5. Trailing text after calculation grid
        if let trailingAttr = plan.trailingAttr {
            y -= 4
            let th = plan.trailingHeight - 6
            drawAttributed(trailingAttr, in: CGRect(x: originX + 14, y: y - th, width: contentW - 14, height: th), context: pdf)
            y -= (th + 2)
        }

        // 6. Adaptive choice options grid
        let opts = plan.topOptions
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

        // 6b. Structured Sub-Questions
        if !plan.subQuestionPlans.isEmpty {
            y -= 4
            for sqPlan in plan.subQuestionPlans {
                drawSubQuestion(sqPlan, originX: originX + 10, topY: y, availW: plan.textColumnWidth - 10, density: d, context: pdf)
                y -= sqPlan.totalHeight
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

    private static func drawSubQuestion(
        _ sqPlan: SubQuestionRenderPlan,
        originX: CGFloat,
        topY: CGFloat,
        availW: CGFloat,
        density d: ExamWorksheetDensity,
        context pdf: CGContext
    ) {
        var y = topY
        drawAttributed(sqPlan.promptAttr, in: CGRect(x: originX, y: y - sqPlan.promptHeight, width: availW, height: sqPlan.promptHeight), context: pdf)
        y -= sqPlan.promptHeight

        let opts = sqPlan.sub.options
        if !opts.isEmpty {
            y -= 4
            let optIndent: CGFloat = 14
            let optAvailW = availW - optIndent
            let colW = (optAvailW - CGFloat(sqPlan.optionColumns - 1) * 12) / CGFloat(sqPlan.optionColumns)
            for (rowIndex, rowH) in sqPlan.optionRowHeights.enumerated() {
                for col in 0..<sqPlan.optionColumns {
                    let idx = rowIndex * sqPlan.optionColumns + col
                    guard idx < opts.count else { continue }
                    let attr = makeAttributed(opts[idx], fontSize: d.optionFontSize, weight: .regular, color: NSColor(white: 0.14, alpha: 1), lineSpacing: 3.5)
                    let x = originX + optIndent + CGFloat(col) * (colW + 12)
                    drawAttributed(attr, in: CGRect(x: x, y: y - rowH, width: colW, height: rowH), context: pdf)
                }
                y -= rowH
            }
        }

        if sqPlan.answerLinesCount > 0 {
            pdf.saveGState()
            pdf.setStrokeColor(NSColor(white: 0.72, alpha: 1).cgColor)
            pdf.setLineWidth(0.7)
            pdf.setLineDash(phase: 0, lengths: [2.5, 2.5])
            for _ in 0..<sqPlan.answerLinesCount {
                y -= d.answerLineGap
                pdf.move(to: CGPoint(x: originX + 14, y: y))
                pdf.addLine(to: CGPoint(x: originX + availW, y: y))
                pdf.strokePath()
            }
            pdf.restoreGState()
        }
    }

    private static func drawCalcItemsPaginated(
        _ items: [ExamStructuredCalcItem],
        columns: Int,
        rowHeight: CGFloat,
        marginX: CGFloat,
        contentW: CGFloat,
        density: ExamWorksheetDensity,
        ensureSpace: (CGFloat) -> Void,
        getCursorY: () -> CGFloat,
        advanceCursorY: (CGFloat) -> Void,
        context pdf: CGContext
    ) {
        let colW = (contentW - 14) / CGFloat(columns)
        let rows = Int(ceil(Double(items.count) / Double(columns)))
        for row in 0..<rows {
            ensureSpace(rowHeight)
            let rowTopY = getCursorY()
            for col in 0..<columns {
                let idx = row * columns + col
                guard idx < items.count else { continue }
                let cellX = marginX + 14 + CGFloat(col) * colW
                drawStructuredCalcCell(items[idx], x: cellX, baselineTopY: rowTopY, density: density, context: pdf)
            }
            advanceCursorY(rowHeight)
        }
        advanceCursorY(2)
    }

    private static func drawStructuredCalcCell(
        _ item: ExamStructuredCalcItem,
        x: CGFloat,
        baselineTopY: CGFloat,
        density: ExamWorksheetDensity,
        context pdf: CGContext
    ) {
        let fontSize = density.stemFontSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let textY = baselineTopY - fontSize - 3
        let prefix = item.starred ? "★" : ""

        switch item.style {
        case .verticalArea:
            let display = "\(prefix)\(item.expression) "
            let attr = NSAttributedString(string: display, attributes: [.font: font, .foregroundColor: NSColor(white: 0.10, alpha: 1)])
            let line = CTLineCreateWithAttributedString(attr)
            pdf.saveGState()
            pdf.textMatrix = .identity
            pdf.textPosition = CGPoint(x: x, y: textY)
            CTLineDraw(line, pdf)
            pdf.restoreGState()

        case .circle:
            let parts = item.expression.components(separatedBy: "○")
            var cursorX = x
            let circleD: CGFloat = density == .juniorLarge ? 14 : 12.5
            for (i, part) in parts.enumerated() {
                let clean = part.trimmingCharacters(in: .whitespaces)
                if !clean.isEmpty {
                    let attr = NSAttributedString(string: clean, attributes: [.font: font, .foregroundColor: NSColor(white: 0.10, alpha: 1)])
                    let line = CTLineCreateWithAttributedString(attr)
                    let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                    pdf.saveGState()
                    pdf.textMatrix = .identity
                    pdf.textPosition = CGPoint(x: cursorX, y: textY)
                    CTLineDraw(line, pdf)
                    pdf.restoreGState()
                    cursorX += w + 5
                }
                if i < parts.count - 1 {
                    let circleRect = CGRect(x: cursorX, y: textY - 2, width: circleD, height: circleD)
                    pdf.saveGState()
                    pdf.setStrokeColor(NSColor(white: 0.28, alpha: 1).cgColor)
                    pdf.setLineWidth(0.85)
                    pdf.strokeEllipse(in: circleRect)
                    pdf.restoreGState()
                    cursorX += circleD + 5
                }
            }

        case .box, .blank:
            let eq = item.expression.hasSuffix("=") ? "\(prefix)\(item.expression)____" : "\(prefix)\(item.expression)"
            drawArithmeticCell(eq, x: x, baselineTopY: baselineTopY, density: density, context: pdf)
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

    private static func makeSubQuestionPromptAttributed(
        label: String,
        prompt: String,
        density: ExamWorksheetDensity
    ) -> NSAttributedString {
        let fontSize = max(9.5, density.stemFontSize - 0.5)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = max(3.5, density.lineSpacing - 0.5)
        para.lineBreakMode = .byWordWrapping

        let result = NSMutableAttributedString()
        result.append(NSAttributedString(
            string: label,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor(white: 0.14, alpha: 1),
                .paragraphStyle: para,
            ]
        ))
        result.append(NSAttributedString(
            string: prompt,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: NSColor(white: 0.14, alpha: 1),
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
