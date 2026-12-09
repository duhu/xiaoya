import CoreGraphics
import Foundation

// MARK: - L2 Deterministic Question Structurer (Zero-Cost, Local-First)
// Converts raw Volcengine EduQuestionCut / HomeWorkMark outputs (or plain-text user edits)
// into a clean, publication-ready `ExamStructuredQuestion` (Schema v1).

public enum ExamQuestionStructurer {
    public static func structure(
        question: ExamExtractedQuestion,
        passage: ExamExtractedPassage? = nil,
        source: ExamStructuredSource = .deterministicL2
    ) -> ExamStructuredQuestion {
        structure(
            displayNumber: question.number,
            sectionTitle: question.sectionTitle,
            questionType: question.type,
            stem: question.stem,
            options: question.options,
            passageTitle: passage?.title,
            passageContent: passage?.content,
            questionBox: question.questionBox,
            figureBoxes: question.figureBoxes,
            answerMarks: question.answerMarks,
            answerSummary: question.answerSummary,
            solution: question.solution,
            source: source
        )
    }

    public static func structure(
        displayNumber: String,
        sectionTitle: String = "",
        questionType: String = "题目",
        stem: String,
        options: [String] = [],
        passageTitle: String? = nil,
        passageContent: String? = nil,
        questionBox: ExamNormalizedBox? = nil,
        figureBoxes: [ExamNormalizedBox] = [],
        answerMarks: [ExamAnswerMark] = [],
        answerSummary: String? = nil,
        solution: String? = nil,
        source: ExamStructuredSource = .deterministicL2
    ) -> ExamStructuredQuestion {
        let cleanedStem = ExamVolcMarkClient.prettifyMathText(stem)
        let rawLines = cleanedStem
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // 1. Extract leading Chinese section header (e.g., "三、照样子..." or "五、小古文阅读    猫捕鱼")
        var sectionLabel: String? = sectionTitle.isEmpty ? nil : sectionTitle
        var inlinePassageTitle: String? = (passageTitle?.isEmpty == false) ? passageTitle : nil
        var workingLines = rawLines
        if let first = workingLines.first, let header = extractLeadingSectionHeader(first) {
            if sectionLabel == nil {
                sectionLabel = header.sectionLabel
            }
            if let extractedTitle = header.embeddedTitle, inlinePassageTitle == nil {
                inlinePassageTitle = extractedTitle
            }
            if header.remainder.isEmpty {
                workingLines.removeFirst()
            } else {
                workingLines[0] = header.remainder
            }
        }

        // 2. Build external passage material if provided separately
        var materials: [ExamStructuredMaterial] = []
        if let passageContent, !passageContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let pLines = passageContent.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            materials.append(contentsOf: splitPassageAndAnnotations(lines: pLines, title: inlinePassageTitle))
            inlinePassageTitle = nil
        }

        // 3. Detect multi-subquestion structure (e.g., 1./2./3. or (1)/(2)/(3))
        var leadIn: String?
        var stemParagraphs: [String] = []
        var calcItems: [ExamStructuredCalcItem] = []
        let topOptions = options.map { ExamVolcMarkClient.prettifyMathText($0) }.filter { !$0.isEmpty }
        var subQuestions: [ExamStructuredSubQuestion] = []

        let subSplit = splitSubQuestions(from: workingLines)
        if subSplit.subQuestions.count >= 2 {
            // Decide whether preamble before first sub-question is a reading passage/materials or a short lead-in
            let preamble = subSplit.preambleLines
            let totalPreambleChars = preamble.reduce(0) { $0 + $1.count }
            let hasAnnotationMarker = preamble.contains(where: { $0.hasPrefix("注释") })
            let isReadingLike = totalPreambleChars >= 45 || hasAnnotationMarker || (sectionLabel?.contains("阅读") == true) || inlinePassageTitle != nil

            if isReadingLike && !preamble.isEmpty {
                materials.append(contentsOf: splitPassageAndAnnotations(lines: preamble, title: inlinePassageTitle))
            } else if !preamble.isEmpty {
                let reflowed = reflowChineseLines(preamble)
                leadIn = reflowed.first
                if reflowed.count > 1 {
                    stemParagraphs = Array(reflowed.dropFirst())
                }
            }
            subQuestions = subSplit.subQuestions
        } else {
            // Single-question path: check for calculation / comparison grids first
            if let calc = extractCalculationLayout(lines: workingLines, questionType: questionType) {
                leadIn = calc.leadIn
                calcItems = calc.items
                stemParagraphs = calc.trailingParagraphs
            } else {
                let reflowed = reflowChineseLines(workingLines)
                if !reflowed.isEmpty {
                    stemParagraphs = reflowed
                }
            }
        }

        // 4. Infer structured question kind
        let kind = inferQuestionKind(
            questionType: questionType,
            leadIn: leadIn,
            stemParagraphs: stemParagraphs,
            materials: materials,
            calcItems: calcItems,
            options: topOptions,
            subQuestions: subQuestions
        )

        // 5. Infer optimal figure layout (sideRight / inlineRow / centeredBlock)
        let (figureLayout, figureColumns) = inferFigureLayout(
            figureBoxes: figureBoxes,
            questionBox: questionBox,
            leadIn: leadIn,
            stemParagraphs: stemParagraphs
        )

        // 6. Structure answer & solution blocks + map answers/explanations to subQuestions when aligned
        var structuredSolution = structureSolution(
            answerSummary: answerSummary,
            solution: solution,
            subQuestions: &subQuestions,
            answerMarks: answerMarks
        )

        // If subQuestions got individual answers/explanations and solution had no explicit subAnswer blocks, keep conciseAnswer clean
        if let sol = structuredSolution, sol.conciseAnswer == nil, !subQuestions.isEmpty {
            let pairs = subQuestions.compactMap { sq -> String? in
                guard let ans = sq.answer, !ans.isEmpty else { return nil }
                return "\(sq.label) \(ans)"
            }
            if !pairs.isEmpty {
                structuredSolution?.conciseAnswer = pairs.joined(separator: "   ")
            }
        }

        // Normalize clean displayNumber (avoid showing "1" when question is actually section "三、")
        let cleanNumber = displayNumber.trimmingCharacters(in: .whitespacesAndNewlines)

        // If single-choice had options split cleanly, ensure stemParagraphs is non-empty fallback
        if stemParagraphs.isEmpty && leadIn == nil && materials.isEmpty && subQuestions.isEmpty && !cleanedStem.isEmpty {
            stemParagraphs = [cleanedStem]
        }

        return ExamStructuredQuestion(
            schemaVersion: ExamStructuredQuestion.currentSchemaVersion,
            source: source,
            displayNumber: cleanNumber,
            sectionLabel: sectionLabel,
            questionKind: kind,
            materials: materials,
            leadIn: leadIn,
            stemParagraphs: stemParagraphs,
            calcItems: calcItems,
            options: topOptions,
            figureLayout: figureLayout,
            figureColumns: figureColumns,
            subQuestions: subQuestions,
            solution: structuredSolution
        )
    }

    // MARK: - Section Header Extraction

    private struct ExtractedSectionHeader {
        let sectionLabel: String?
        let embeddedTitle: String?
        let remainder: String
    }

    private static let sectionHeaderRegex = try? NSRegularExpression(pattern: #"^([一二三四五六七八九十]+[、\.．])\s*(.+)$"#)
    private static let annotationSplitRegex = try? NSRegularExpression(pattern: #"(?<=。)\s+(?=[^。：:]{1,8}[:：])"#)
    private static let numberedSubRegex = try? NSRegularExpression(pattern: #"^(\d{1,2}\s*[\.．、]|[（(]\d{1,2}[）)])\s*(.*)$"#)
    private static let optionStartRegex = try? NSRegularExpression(pattern: #"^[（(]?([A-H])[）).．、:\s]"#)
    private static let inlineOptionsRegex = try? NSRegularExpression(pattern: #"(?:^|\s)([A-H][\.．、\)）])"#)
    private static let comparePairRegex = try? NSRegularExpression(pattern: #"([0-9]+(?:[+\-×÷][0-9]+)*)\s*(?:____|○|\s+)\s*([0-9]+(?:[+\-×÷][0-9]+)*)"#)
    private static let calcEqRegex = try? NSRegularExpression(pattern: #"([★☆\*]?)\s*([0-9]+(?:\.[0-9]+)?(?:\s*[+\-×÷]\s*[0-9]+(?:\.[0-9]+)?)+)\s*="#)
    private static let verticalDivHeaderRegex = try? NSRegularExpression(pattern: #"^(\d+)\s*\)\s*(\d+)$"#)
    private static let numberedSegmentsRegex = try? NSRegularExpression(pattern: #"(?:^|\s)(\d{1,2}\.|[（(]\d{1,2}[）)])\s*"#)

    private static func extractLeadingSectionHeader(_ line: String) -> ExtractedSectionHeader? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // Match Chinese major section markers like "三、照样子，..." or "五、小古文阅读    猫捕鱼"
        guard let regex = sectionHeaderRegex,
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let prefixRange = Range(match.range(at: 1), in: trimmed),
              let restRange = Range(match.range(at: 2), in: trimmed) else {
            return nil
        }
        let prefix = String(trimmed[prefixRange])
        let rest = String(trimmed[restRange]).trimmingCharacters(in: .whitespaces)

        // Pattern: "五、小古文阅读    猫捕鱼" (wide space separating section name and passage title)
        if let gapRange = rest.range(of: #"\s{2,}"#, options: .regularExpression) {
            let secName = String(rest[..<gapRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(rest[gapRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if secName.count <= 12 && !title.isEmpty {
                return ExtractedSectionHeader(
                    sectionLabel: prefix + secName,
                    embeddedTitle: title,
                    remainder: ""
                )
            }
        }
        // Short section heading with no instruction punctuation (e.g. "四、阅读能力拓展练")
        if rest.count <= 14 && (rest.contains("阅读") || rest.contains("拓展") || rest.contains("习作") || rest.contains("作文")) {
            return ExtractedSectionHeader(sectionLabel: prefix + rest, embeddedTitle: nil, remainder: "")
        }
        // Instruction line starting with Chinese numeral (e.g., "三、照样子，把下列ABB式的词语补充完整"):
        // strip the redundant Chinese section numeral without fabricating a generic "三、大题" label.
        return ExtractedSectionHeader(sectionLabel: nil, embeddedTitle: nil, remainder: rest)
    }

    // MARK: - Reading Passage & Annotations Splitting

    private static func splitPassageAndAnnotations(lines: [String], title: String?) -> [ExamStructuredMaterial] {
        var proseLines: [String] = []
        var annotationLines: [String] = []
        var inAnnotations = false

        for line in lines {
            if line.hasPrefix("注释：") || line.hasPrefix("注释:") || line == "注释" {
                inAnnotations = true
                let rest = line
                    .replacingOccurrences(of: #"^注释[:：]?\s*"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { annotationLines.append(rest) }
                continue
            }
            if inAnnotations {
                annotationLines.append(line)
            } else {
                proseLines.append(line)
            }
        }

        var result: [ExamStructuredMaterial] = []
        if !proseLines.isEmpty {
            let paragraphs = reflowChineseLines(proseLines, isReadingPassage: true)
            result.append(ExamStructuredMaterial(kind: .prose, title: title, paragraphs: paragraphs))
        }
        if !annotationLines.isEmpty {
            // Split inline annotations like "缸：盛水的大口器物。 伏：趴在东西上面。" into clean items
            let joined = annotationLines.joined(separator: " ")
            let items = splitInlineAnnotations(joined)
            result.append(ExamStructuredMaterial(kind: .annotations, title: "注释", items: items))
        }
        return result
    }

    private static func splitInlineAnnotations(_ text: String) -> [String] {
        // Split on sentence-ending period followed by whitespace and a short term + colon (e.g., "。 伏：")
        guard let regex = annotationSplitRegex else {
            return [text]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [text] }

        var items: [String] = []
        var cursor = 0
        for m in matches {
            let chunk = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { items.append(chunk) }
            cursor = m.range.location + m.range.length
        }
        let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { items.append(tail) }
        return items.isEmpty ? [text] : items
    }

    // MARK: - Smart Hard-Wrap Reflow (Fixes Narrow-Column Exam Line Breaks)

    static func reflowChineseLines(_ lines: [String], isReadingPassage: Bool = false) -> [String] {
        guard lines.count > 1 else { return lines }
        let maxLen = lines.map(\.count).max() ?? 30
        let shortParagraphThreshold = max(14, Int(Double(maxLen) * 0.78))

        var paragraphs: [String] = []
        var current = ""

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if current.isEmpty {
                current = trimmed
                continue
            }

            if shouldStartNewParagraph(previous: current, next: trimmed, isReadingPassage: isReadingPassage, shortThreshold: shortParagraphThreshold) {
                paragraphs.append(current)
                current = trimmed
            } else {
                current = joinWrappedText(current, trimmed)
            }
        }
        if !current.isEmpty {
            paragraphs.append(current)
        }
        return paragraphs
    }

    private static func shouldStartNewParagraph(
        previous: String,
        next: String,
        isReadingPassage: Bool,
        shortThreshold: Int
    ) -> Bool {
        // Explicit structural starters always begin a new line
        let structuralPrefixes = [
            #"^(?:[①②③④⑤⑥⑦⑧⑨⑩]|\d{1,2}\s*[\.．、]|[（(]\d{1,2}[）)]|[A-H][\.．、\)）])"#,
            #"^(?:……|\.\.\.|____|注释[:：]|答[:：]|提示[:：])"#,
        ]
        for pat in structuralPrefixes {
            if next.range(of: pat, options: .regularExpression) != nil {
                return true
            }
        }
        // Keep equation lines separate
        if looksLikeEquationLine(previous) || looksLikeEquationLine(next) {
            return true
        }
        // Keep word-fill rows (e.g. ABB words "颤(巍巍) 慢( )" / "乱(糟糟) 闹( )") separate
        if previous.contains("(") && previous.contains(")") && next.contains("(") && previous.count <= 26 {
            return true
        }

        guard let lastChar = previous.last else { return false }
        let terminalPunct: Set<Character> = ["。", "！", "!", "？", "?", "：", ":"]
        if terminalPunct.contains(lastChar) {
            if !isReadingPassage {
                return true
            }
            // In reading passages, a line ending with sentence-end punctuation that is noticeably shorter
            // than the column width marks a real paragraph break (also when the next line starts with a topic noun)
            let lastVisualLineLen = previous.components(separatedBy: .newlines).last?.count ?? previous.count
            if lastVisualLineLen <= shortThreshold {
                return true
            }
            // Heuristic: repeated subject / new paragraph cue after period in long reading prose
            if previous.count >= 45 && (lastChar == "。" || lastChar == "！" || lastChar == "？") {
                if next.hasPrefix("大兴安岭") || next.hasPrefix("但是") || next.hasPrefix("然而") || next.hasPrefix("后来") || next.hasPrefix("最后") {
                    return true
                }
            }
        }
        return false
    }

    private static func joinWrappedText(_ lhs: String, _ rhs: String) -> String {
        guard let last = lhs.last, let first = rhs.first else { return lhs + rhs }
        let needsSpace = (last.isASCII && (last.isLetter || last.isNumber))
            && (first.isASCII && (first.isLetter || first.isNumber))
        return needsSpace ? "\(lhs) \(rhs)" : "\(lhs)\(rhs)"
    }

    private static func looksLikeEquationLine(_ line: String) -> Bool {
        let eqCount = line.filter { $0 == "=" }.count
        let opCount = line.filter { "+-×÷".contains($0) }.count
        return eqCount >= 1 && opCount >= 1 && line.count <= 48
    }

    // MARK: - Sub-Question Extraction (Composite Reading & Multi-Part Questions)

    private struct SubQuestionSplitResult {
        let preambleLines: [String]
        let subQuestions: [ExamStructuredSubQuestion]
    }

    private static func splitSubQuestions(from lines: [String]) -> SubQuestionSplitResult {
        // Match numbered sub-questions: "1. ...", "2. ...", "(1) ...", "（1）..."
        let numberedRegex = numberedSubRegex
        let optionStartRegex = Self.optionStartRegex
        let inlineOptionsRegex = Self.inlineOptionsRegex

        var preamble: [String] = []
        var rawBuckets: [(label: String, lines: [String])] = []

        for line in lines {
            if let regex = numberedRegex,
               let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               let labelRange = Range(m.range(at: 1), in: line),
               let bodyRange = Range(m.range(at: 2), in: line) {
                let rawLabel = String(line[labelRange]).trimmingCharacters(in: .whitespaces)
                let body = String(line[bodyRange]).trimmingCharacters(in: .whitespaces)
                // Guard against decimals like "1.5"
                if rawLabel.hasSuffix("."), let firstBody = body.first, firstBody.isNumber,
                   line[labelRange.upperBound] == firstBody {
                    if rawBuckets.isEmpty { preamble.append(line) } else { rawBuckets[rawBuckets.count - 1].lines.append(line) }
                    continue
                }
                let normalizedLabel = rawLabel
                    .replacingOccurrences(of: "（", with: "(")
                    .replacingOccurrences(of: "）", with: ")")
                    .replacingOccurrences(of: "．", with: ".")
                    .replacingOccurrences(of: "、", with: ".")
                rawBuckets.append((label: normalizedLabel, lines: body.isEmpty ? [] : [body]))
            } else if rawBuckets.isEmpty {
                preamble.append(line)
            } else {
                rawBuckets[rawBuckets.count - 1].lines.append(line)
            }
        }

        guard rawBuckets.count >= 2 else {
            return SubQuestionSplitResult(preambleLines: lines, subQuestions: [])
        }

        var subQuestions: [ExamStructuredSubQuestion] = []
        for bucket in rawBuckets {
            var promptLines: [String] = []
            var opts: [String] = []

            for line in bucket.lines {
                // Inline multi-options on a single row: "A. ... B. ... C. ... D. ..."
                if let inlineRegex = inlineOptionsRegex {
                    let nsRange = NSRange(line.startIndex..., in: line)
                    let matches = inlineRegex.matches(in: line, range: nsRange)
                    if matches.count >= 2 {
                        let starts = matches.compactMap { Range($0.range(at: 1), in: line)?.lowerBound }
                        if let firstStart = starts.first {
                            let before = String(line[..<firstStart]).trimmingCharacters(in: .whitespaces)
                            if !before.isEmpty { promptLines.append(before) }
                            for i in 0..<starts.count {
                                let end = (i + 1 < starts.count) ? starts[i + 1] : line.endIndex
                                let part = String(line[starts[i]..<end]).trimmingCharacters(in: .whitespaces)
                                if !part.isEmpty { opts.append(part) }
                            }
                            continue
                        }
                    }
                }
                if let optRegex = optionStartRegex,
                   optRegex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    opts.append(line)
                    continue
                }
                if !opts.isEmpty {
                    // Option wrapped across lines (e.g., "D.猫很高兴，还" + "想再捉鱼")
                    opts[opts.count - 1] = joinWrappedText(opts[opts.count - 1], line)
                } else {
                    promptLines.append(line)
                }
            }

            let reflowedPrompt = reflowChineseLines(promptLines).joined(separator: "\n")
            let subKind: String
            if !opts.isEmpty {
                subKind = "singleChoice"
            } else if reflowedPrompt.contains("断句") {
                subKind = "slashBreak"
            } else if reflowedPrompt.contains("画出") || reflowedPrompt.contains("画线") {
                subKind = "underlineInPassage"
            } else if reflowedPrompt.contains("____") || reflowedPrompt.contains("（）") || reflowedPrompt.contains("()") {
                subKind = "fillBlank"
            } else {
                subKind = "shortAnswer"
            }

            subQuestions.append(ExamStructuredSubQuestion(
                label: bucket.label,
                kind: subKind,
                prompt: reflowedPrompt,
                options: opts
            ))
        }

        return SubQuestionSplitResult(preambleLines: preamble, subQuestions: subQuestions)
    }

    // MARK: - Structured Calculation / Comparison Grid Extraction

    private struct CalcExtractionResult {
        let leadIn: String?
        let items: [ExamStructuredCalcItem]
        let trailingParagraphs: [String]
    }

    private static func extractCalculationLayout(lines: [String], questionType: String) -> CalcExtractionResult? {
        guard !lines.isEmpty else { return nil }
        let first = lines[0]
        let isVertical = questionType.contains("竖式") || first.contains("竖式计算")
        let isOral = questionType.contains("口算") || first.contains("直接写出得数") || first.contains("直接写得数")
        let isCompare = first.contains("○") && (first.contains(">") || first.contains("＞")) && (first.contains("<") || first.contains("＜"))

        guard isVertical || isOral || isCompare else { return nil }
        let bodyLines = Array(lines.dropFirst())
        guard !bodyLines.isEmpty else { return nil }

        var items: [ExamStructuredCalcItem] = []
        var trailing: [String] = []

        if isCompare {
            // Parse comparison pairs like "480÷8____  480÷6    660÷6____  606÷6    420÷6 360÷6"
            let pairRegex = comparePairRegex
            for line in bodyLines {
                guard let regex = pairRegex else { continue }
                let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
                if matches.isEmpty {
                    trailing.append(line)
                } else {
                    for m in matches {
                        if let r1 = Range(m.range(at: 1), in: line),
                           let r2 = Range(m.range(at: 2), in: line) {
                            let expr = "\(line[r1]) ○ \(line[r2])"
                            items.append(ExamStructuredCalcItem(expression: expr, starred: false, style: .circle))
                        }
                    }
                }
            }
        } else {
            // Parse arithmetic equations: "76÷4=____", "★823÷4=____", "800÷4=____"
            let eqRegex = calcEqRegex
            for line in bodyLines {
                guard let regex = eqRegex else { continue }
                let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
                if matches.isEmpty {
                    trailing.append(line)
                } else {
                    for m in matches {
                        let starStr = Range(m.range(at: 1), in: line).map { String(line[$0]) } ?? ""
                        if let exprRange = Range(m.range(at: 2), in: line) {
                            let cleanExpr = String(line[exprRange]).replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
                            items.append(ExamStructuredCalcItem(
                                expression: "\(cleanExpr) =",
                                starred: !starStr.isEmpty,
                                style: isVertical ? .verticalArea : .box
                            ))
                        }
                    }
                }
            }
        }

        guard items.count >= 2 else { return nil }
        return CalcExtractionResult(
            leadIn: first,
            items: items,
            trailingParagraphs: reflowChineseLines(trailing)
        )
    }

    // MARK: - Question Kind & Figure Layout Inference

    private static func inferQuestionKind(
        questionType: String,
        leadIn: String?,
        stemParagraphs: [String],
        materials: [ExamStructuredMaterial],
        calcItems: [ExamStructuredCalcItem],
        options: [String],
        subQuestions: [ExamStructuredSubQuestion]
    ) -> ExamStructuredKind {
        let joinedText = ([leadIn ?? ""] + stemParagraphs).joined(separator: " ")
        if !materials.isEmpty && !subQuestions.isEmpty {
            return .readingComposite
        }
        if !calcItems.isEmpty {
            if calcItems.first?.style == .verticalArea { return .verticalCalc }
            if calcItems.first?.style == .circle { return .fillBlank }
            return .oralCalc
        }
        if questionType.contains("口算") { return .oralCalc }
        if questionType.contains("竖式") { return .verticalCalc }
        if questionType.contains("计算") || questionType.contains("方程") { return .calculation }
        if questionType.contains("作文") || questionType.contains("习作") || joinedText.contains("看图写话") { return .writing }
        if questionType.contains("完形") { return .cloze }
        if questionType.contains("判断") { return .judge }
        if !options.isEmpty || questionType.contains("选择") { return .singleChoice }
        if questionType.contains("填空") { return .fillBlank }
        if questionType.contains("实验") { return .experiment }
        return .shortAnswer
    }

    private static func inferFigureLayout(
        figureBoxes: [ExamNormalizedBox],
        questionBox: ExamNormalizedBox?,
        leadIn: String?,
        stemParagraphs: [String]
    ) -> (ExamFigureLayoutHint, Int) {
        let count = figureBoxes.count
        guard count > 0 else { return (.none, 1) }

        if count == 1 {
            let fig = figureBoxes[0]
            let qWidth = max(0.05, (questionBox?.x2 ?? 1.0) - (questionBox?.x1 ?? 0.0))
            let widthRatio = (fig.x2 - fig.x1) / qWidth
            let text = ([leadIn ?? ""] + stemParagraphs).joined(separator: " ")
            if widthRatio <= 0.42 || text.contains("右图") {
                return (.sideRight, 1)
            }
            return (.centeredBlock, 1)
        }

        // 2..5 figures (e.g., 5 symmetry icons, 3 vertical-division checks, 3 method diagrams) -> inline horizontal row
        if count <= 5 {
            return (.inlineRow, count)
        }
        return (.inlineRow, 3)
    }

    // MARK: - Structured Solution Parsing (Vertical Math Cards, Bullets, Sub-Answers, Equations)

    private static func structureSolution(
        answerSummary: String?,
        solution: String?,
        subQuestions: inout [ExamStructuredSubQuestion],
        answerMarks: [ExamAnswerMark]
    ) -> ExamStructuredSolution? {
        let cleanSummary = answerSummary.map { ExamVolcMarkClient.prettifyMathText($0) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let cleanSolution = solution.map { ExamVolcMarkClient.prettifyMathText($0) }
            .flatMap { $0.isEmpty ? nil : $0 }

        guard cleanSummary != nil || cleanSolution != nil else { return nil }

        // Map per-subquestion answers from concise summary when numbered (e.g. "1. ... 2. B 3. ..." or "(1) E (2) D (3) B")
        if !subQuestions.isEmpty, let summary = cleanSummary {
            let mappedAnswers = extractNumberedSegments(from: summary)
            for idx in subQuestions.indices {
                let key = normalizedSubKey(subQuestions[idx].label)
                if let ans = mappedAnswers[key], !ans.isEmpty {
                    subQuestions[idx].answer = ans
                }
            }
        }

        // Map answerMarks onto subQuestions when counts match 1:1
        if !subQuestions.isEmpty && answerMarks.count == subQuestions.count {
            for idx in subQuestions.indices {
                subQuestions[idx].gradingStatus = answerMarks[idx].isCorrect ? .correct : .wrong
            }
        }

        var blocks: [ExamSolutionBlock] = []
        if let body = cleanSolution, body != cleanSummary {
            let rawLines = body.components(separatedBy: .newlines)

            // If we have N subQuestions and body has exactly N prose lines (typical for Volcengine reading solutions),
            // map each line directly to its matching subQuestion as a crisp `subAnswer` block!
            let nonEmptyLines = rawLines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if !subQuestions.isEmpty
                && nonEmptyLines.count == subQuestions.count
                && !nonEmptyLines.contains(where: { isVerticalMathLine($0) }) {
                for idx in subQuestions.indices {
                    let exp = nonEmptyLines[idx]
                    subQuestions[idx].explanation = exp
                    blocks.append(ExamSolutionBlock(
                        type: .subAnswer,
                        label: subQuestions[idx].label,
                        answer: subQuestions[idx].answer,
                        content: exp
                    ))
                }
            } else {
                blocks = parseSolutionBlocks(from: rawLines)
            }
        }

        return ExamStructuredSolution(
            conciseAnswer: cleanSummary,
            blocks: blocks,
            knowledgePoints: [],
            keyTip: nil
        )
    }

    private static func parseSolutionBlocks(from rawLines: [String]) -> [ExamSolutionBlock] {
        var blocks: [ExamSolutionBlock] = []
        var pendingBullets: [String] = []
        var pendingVertical: [String] = []
        var pendingVerticalTitle: String?

        func flushBullets() {
            if !pendingBullets.isEmpty {
                blocks.append(ExamSolutionBlock(type: .bulletList, items: pendingBullets))
                pendingBullets.removeAll()
            }
        }

        func flushVertical() {
            if !pendingVertical.isEmpty {
                // Split concatenated vertical calculations (e.g., 4 divisions back-to-back) into individual cards
                let grouped = splitIndividualVerticalCalculations(pendingVertical)
                for group in grouped {
                    let title = pendingVerticalTitle ?? inferVerticalCalcTitle(from: group)
                    blocks.append(ExamSolutionBlock(
                        type: .verticalMath,
                        title: title,
                        content: group.joined(separator: "\n")
                    ))
                    pendingVerticalTitle = nil
                }
                pendingVertical.removeAll()
            }
        }

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("```") {
                continue
            }

            // Label line right before a vertical verification block (e.g., "验算：")
            if (trimmed == "验算：" || trimmed == "验算:" || trimmed == "改正：" || trimmed == "改正:") {
                flushBullets()
                flushVertical()
                pendingVerticalTitle = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
                continue
            }

            if isVerticalMathLine(trimmed) {
                flushBullets()
                pendingVertical.append(rawLine.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression))
                continue
            }

            flushVertical()

            // Bullet or numbered list item ("- ...", "• ...", "1. ...", "第一个...")
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("• ") {
                let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !item.isEmpty { pendingBullets.append(item) }
                continue
            }
            if trimmed.range(of: #"^(?:\d{1,2}\.\s+|第[一二三四五六七八九十]+个)"#, options: .regularExpression) != nil {
                pendingBullets.append(trimmed)
                continue
            }

            flushBullets()

            // Standalone equation line (e.g., "56÷2=28", "28+1=29")
            if looksStandaloneEquation(trimmed) {
                blocks.append(ExamSolutionBlock(type: .equation, content: trimmed))
            } else {
                blocks.append(ExamSolutionBlock(type: .text, content: trimmed))
            }
        }

        flushBullets()
        flushVertical()
        return blocks
    }

    private static func isVerticalMathLine(_ trimmed: String) -> Bool {
        if trimmed.range(of: #"^-{2,}$"#, options: .regularExpression) != nil { return true }
        if trimmed.range(of: #"^\d+\s*\)\s*\d+$"#, options: .regularExpression) != nil { return true }
        if trimmed.range(of: #"^[×+÷\-]\s*\d+$"#, options: .regularExpression) != nil { return true }
        if trimmed.range(of: #"^\d{1,6}$"#, options: .regularExpression) != nil { return true }
        return false
    }

    private static func splitIndividualVerticalCalculations(_ lines: [String]) -> [[String]] {
        guard lines.count > 1 else { return [lines] }
        var groups: [[String]] = []
        var current: [String] = []

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let nextTrimmed = (idx + 1 < lines.count) ? lines[idx + 1].trimmingCharacters(in: .whitespaces) : ""
            // A new division starts when current is non-empty AND this line is the quotient above "divisor)dividend"
            let isQuotientAboveDivision = trimmed.range(of: #"^\d{1,5}$"#, options: .regularExpression) != nil
                && nextTrimmed.range(of: #"^\d+\s*\)\s*\d+$"#, options: .regularExpression) != nil
            if isQuotientAboveDivision && !current.isEmpty {
                groups.append(current)
                current = [line]
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty {
            groups.append(current)
        }
        return groups
    }

    private static func inferVerticalCalcTitle(from lines: [String]) -> String? {
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let regex = verticalDivHeaderRegex,
               let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let r1 = Range(m.range(at: 1), in: trimmed),
               let r2 = Range(m.range(at: 2), in: trimmed) {
                return "\(trimmed[r2]) ÷ \(trimmed[r1])"
            }
        }
        return nil
    }

    private static func looksStandaloneEquation(_ text: String) -> Bool {
        guard text.count <= 40, text.contains("=") else { return false }
        let nonMathChars = text.filter { ch in
            !(ch.isNumber || ch.isWhitespace || "+-×÷=()（）.…余".contains(ch))
        }
        return nonMathChars.isEmpty
    }

    private static func extractNumberedSegments(from text: String) -> [String: String] {
        // Matches markers like "1. ", "2. ", "(1) ", "（1） "
        guard let regex = numberedSegmentsRegex else {
            return [:]
        }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard matches.count >= 2 else { return [:] }

        var result: [String: String] = [:]
        for i in 0..<matches.count {
            guard let labelRange = Range(matches[i].range(at: 1), in: text),
                  let fullRange = Range(matches[i].range, in: text) else { continue }
            let key = normalizedSubKey(String(text[labelRange]))
            let contentStart = fullRange.upperBound
            let contentEnd: String.Index
            if i + 1 < matches.count, let nextRange = Range(matches[i + 1].range, in: text) {
                contentEnd = nextRange.lowerBound
            } else {
                contentEnd = text.endIndex
            }
            let value = String(text[contentStart..<contentEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                result[key] = value
            }
        }
        return result
    }

    private static func normalizedSubKey(_ raw: String) -> String {
        raw.filter(\.isNumber)
    }
}
