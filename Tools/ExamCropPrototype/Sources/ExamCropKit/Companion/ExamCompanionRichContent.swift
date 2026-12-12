import SwiftUI
import XiaoyaAI

// MARK: - Diagram Color Semantics (Morning Paper & Dark Mode Harmonized)

public enum ExamCompanionDiagramTone: String, Codable, Equatable, Sendable {
    case green
    case amber
    case coral
    case blue
    case gray

    public init(rawFlexible: String?) {
        switch (rawFlexible ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "amber", "orange", "yellow", "warn": self = .amber
        case "coral", "red", "pink", "error": self = .coral
        case "blue", "sky", "indigo", "cyan": self = .blue
        case "gray", "grey", "muted", "neutral": self = .gray
        default: self = .green
        }
    }

    private static let skyBlue = Color(red: 0.16, green: 0.45, blue: 0.78)

    var stroke: Color {
        switch self {
        case .green: return XiaoyaStudioPalette.forestAccent
        case .amber: return XiaoyaStudioPalette.warmAmber
        case .coral: return XiaoyaStudioPalette.coralRed
        case .blue: return Self.skyBlue
        case .gray: return XiaoyaStudioPalette.inkSecondary
        }
    }

    var fill: Color {
        switch self {
        case .green: return XiaoyaStudioPalette.forestAccent.opacity(0.18)
        case .amber: return XiaoyaStudioPalette.warmAmber.opacity(0.20)
        case .coral: return XiaoyaStudioPalette.coralRed.opacity(0.16)
        case .blue: return Self.skyBlue.opacity(0.16)
        case .gray: return XiaoyaStudioPalette.inkSecondary.opacity(0.12)
        }
    }

    var solidFill: Color {
        switch self {
        case .green: return XiaoyaStudioPalette.forestAccent.opacity(0.86)
        case .amber: return XiaoyaStudioPalette.warmAmber.opacity(0.88)
        case .coral: return XiaoyaStudioPalette.coralRed.opacity(0.86)
        case .blue: return Self.skyBlue.opacity(0.86)
        case .gray: return XiaoyaStudioPalette.inkSecondary.opacity(0.75)
        }
    }

    var text: Color {
        switch self {
        case .green: return XiaoyaStudioPalette.forestDeep
        case .amber: return Color(nsColor: NSColor(name: nil) { a in
            a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(red: 0.96, green: 0.78, blue: 0.42, alpha: 1)
                : NSColor(red: 0.56, green: 0.34, blue: 0.04, alpha: 1)
        })
        case .coral: return XiaoyaStudioPalette.coralRed
        case .blue: return Self.skyBlue
        case .gray: return XiaoyaStudioPalette.inkSecondary
        }
    }
}

// MARK: - Native Educational Diagram Models (5 K-9 Visual Types)

public struct ExamTapePart: Equatable, Sendable {
    public let text: String
    public let weight: Double
    public let tone: ExamCompanionDiagramTone
    public let dashed: Bool
}

public struct ExamTapeRow: Equatable, Sendable {
    public let label: String
    public let parts: [ExamTapePart]
    /// `true` for equal-split rows (`split: 2...12`) that always span 100% width to align with another total row;
    /// `false` for proportional quantity rows (`parts` with `w`, or `split > 12`) whose lengths scale relative to the largest row.
    public let isFullWidthComparison: Bool

    public init(label: String, parts: [ExamTapePart], isFullWidthComparison: Bool = false) {
        self.label = label
        self.parts = parts
        self.isFullWidthComparison = isFullWidthComparison
    }

    public var totalWeight: Double {
        parts.reduce(0) { $0 + $1.weight }
    }
}

public struct ExamTapeDiagram: Equatable, Sendable {
    public let title: String
    public let rows: [ExamTapeRow]
    public let total: String?
}

public struct ExamGroupItem: Equatable, Sendable {
    public let label: String
    public let fill: Double
    public let note: String
    public let tone: ExamCompanionDiagramTone
}

public struct ExamGroupsDiagram: Equatable, Sendable {
    public let title: String
    public let items: [ExamGroupItem]
    public let summary: String?
}

public struct ExamNumberLineJump: Equatable, Sendable {
    public let from: Double
    public let to: Double
    public let label: String
    public let tone: ExamCompanionDiagramTone
}

public struct ExamNumberLineDiagram: Equatable, Sendable {
    public let title: String
    public let minValue: Double
    public let maxValue: Double
    public let ticks: [Double]
    public let jumps: [ExamNumberLineJump]
    public let summary: String?
}

public struct ExamGeometryShape: Equatable, Sendable {
    public let kind: String // rect, polygon, circle, line, right_angle
    public let points: [CGPoint]
    public let x: Double?
    public let y: Double?
    public let r: Double?
    public let label: String?
    public let tone: ExamCompanionDiagramTone
    public let dashed: Bool
}

public struct ExamGeometryLabel: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let text: String
    public let tone: ExamCompanionDiagramTone
}

public struct ExamGeometryDiagram: Equatable, Sendable {
    public let title: String
    public let shapes: [ExamGeometryShape]
    public let labels: [ExamGeometryLabel]
    public let summary: String?
}

public struct ExamStepItem: Equatable, Sendable {
    public let title: String
    public let formula: String?
    public let note: String?
    public let tone: ExamCompanionDiagramTone
}

public struct ExamStepsDiagram: Equatable, Sendable {
    public let title: String
    public let items: [ExamStepItem]
}

public enum ExamCompanionDiagram: Equatable, Sendable {
    case tape(ExamTapeDiagram)
    case groups(ExamGroupsDiagram)
    case numberLine(ExamNumberLineDiagram)
    case geometry(ExamGeometryDiagram)
    case steps(ExamStepsDiagram)
}

// MARK: - Forgiving Diagram JSON Parser (Unit-Testable)

public enum ExamCompanionDiagramParser {
    public static func parse(_ raw: String) -> ExamCompanionDiagram? {
        let cleaned = sanitizeJSON(raw)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let typeName = ((obj["type"] as? String) ?? (obj["kind"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let title = ((obj["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        switch typeName {
        case "tape", "bar", "bar_compare", "segment":
            return parseTape(obj, title: title)
        case "groups", "group", "containers", "array":
            return parseGroups(obj, title: title)
        case "number_line", "numberline", "timeline", "axis":
            return parseNumberLine(obj, title: title)
        case "geometry", "geo", "shape", "canvas":
            return parseGeometry(obj, title: title)
        case "steps", "flow", "reasoning":
            return parseSteps(obj, title: title)
        default:
            return nil
        }
    }

    private static func sanitizeJSON(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}") , start <= end {
            s = String(s[start...end])
        }
        // Normalize occasional curly quotes and trailing commas emitted by LLMs
        s = s.replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
        s = s.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)
        return s
    }

    private static func parseDouble(_ value: Any?) -> Double? {
        let candidate: Double?
        if let d = value as? Double { candidate = d }
        else if let i = value as? Int { candidate = Double(i) }
        else if let n = value as? NSNumber { candidate = n.doubleValue }
        else if let s = value as? String { candidate = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        else { candidate = nil }
        guard let d = candidate, d.isFinite else { return nil }
        return d
    }

    private static func parseTape(_ obj: [String: Any], title: String) -> ExamCompanionDiagram? {
        guard let rawRows = obj["rows"] as? [[String: Any]], !rawRows.isEmpty else { return nil }
        var rows: [ExamTapeRow] = []

        for rawRow in rawRows.prefix(6) {
            let label = ((rawRow["label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var parts: [ExamTapePart] = []

            var isEqualSplitRow = false

            if let rawParts = rawRow["parts"] as? [[String: Any]], !rawParts.isEmpty {
                for p in rawParts.prefix(10) {
                    let text = ((p["text"] as? String) ?? (p["label"] as? String) ?? (p["unit"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let weight = max(0.05, parseDouble(p["w"] ?? p["weight"] ?? p["value"]) ?? inferTapeWeight(from: text) ?? 1.0)
                    let tone = ExamCompanionDiagramTone(rawFlexible: p["tone"] as? String)
                    let dashed = (p["dashed"] as? Bool) ?? false
                    parts.append(ExamTapePart(text: text, weight: weight, tone: tone, dashed: dashed))
                }
            } else if let rawSplit = parseDouble(rawRow["split"]), rawSplit >= 2, rawSplit <= 1_000_000 {
                let splitCount = Int(rawSplit.rounded())
                let unit = ((rawRow["unit"] as? String) ?? "?").trimmingCharacters(in: .whitespacesAndNewlines)
                let tone = ExamCompanionDiagramTone(rawFlexible: rawRow["tone"] as? String)
                let dashed = (rawRow["dashed"] as? Bool) ?? false
                if splitCount > 12 {
                    // Model passed a numeric magnitude (e.g. split: 108 vs split: 54) -> render as a single proportional bar!
                    let barText = unit == "?" ? "\(splitCount)" : "\(splitCount)\(unit)"
                    parts.append(ExamTapePart(text: barText, weight: Double(splitCount), tone: tone, dashed: dashed))
                } else {
                    isEqualSplitRow = true
                    for idx in 1...splitCount {
                        let segText = splitCount <= 8 ? "\(unit)" : "\(idx)"
                        parts.append(ExamTapePart(text: segText, weight: 1.0, tone: tone, dashed: dashed))
                    }
                }
            } else {
                // Single-bar shorthand row (e.g. {"label":"爸爸","unit":"1份","tone":"blue"} or {"label":"贝贝","unit":"半份","tone":"amber"})
                let explicitWeight = parseDouble(rawRow["w"] ?? rawRow["weight"] ?? rawRow["value"] ?? rawRow["split"])
                let textCandidate = ((rawRow["unit"] as? String)
                    ?? (rawRow["text"] as? String)
                    ?? (rawRow["note"] as? String)
                    ?? (rawRow["display"] as? String)
                    ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let barText: String
                if !textCandidate.isEmpty {
                    barText = textCandidate
                } else if let explicitWeight {
                    barText = explicitWeight.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(explicitWeight))" : String(format: "%.1f", explicitWeight)
                } else {
                    barText = label
                }
                if !barText.isEmpty {
                    let inferred = inferTapeWeight(from: barText)
                    let weight = max(0.05, (explicitWeight.flatMap { $0 > 0 ? $0 : nil }) ?? inferred ?? 1.0)
                    let tone = ExamCompanionDiagramTone(rawFlexible: rawRow["tone"] as? String)
                    let dashed = (rawRow["dashed"] as? Bool) ?? false
                    parts.append(ExamTapePart(text: barText, weight: weight, tone: tone, dashed: dashed))
                }
            }

            if !parts.isEmpty {
                rows.append(ExamTapeRow(label: label, parts: parts, isFullWidthComparison: isEqualSplitRow))
            }
        }
        guard !rows.isEmpty else { return nil }
        let total = ((obj["total"] as? String) ?? (obj["summary"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .tape(ExamTapeDiagram(
            title: title.isEmpty ? "线段对比示意图" : title,
            rows: rows,
            total: (total?.isEmpty == false) ? total : nil
        ))
    }

    /// Infers proportional bar weight from Chinese/numeric shorthand labels like "半份" (0.5), "1份" (1), "2倍" (2), "1/4" (0.25).
    private static func inferTapeWeight(from text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.contains("四分之一") || s.contains("1/4") { return 0.25 }
        if s.contains("三分之一") || s.contains("1/3") { return 1.0 / 3.0 }
        if s.contains("半") || s.contains("1/2") || s.contains("二分之一") { return 0.5 }
        // Numeric literal such as "1份", "2.5倍", "12元"
        if let regex = try? NSRegularExpression(pattern: #"(?<![0-9.])(\d+(?:\.\d+)?)"#),
           let match = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let range = Range(match.range(at: 1), in: s),
           let num = Double(s[range]), num > 0 {
            return num
        }
        // Simple Chinese numerals ("一份", "两份", "三倍")
        let cnMap: [(String, Double)] = [("一", 1), ("两", 2), ("二", 2), ("三", 3), ("四", 4), ("五", 5), ("六", 6)]
        for (glyph, val) in cnMap {
            if s.hasPrefix(glyph) { return val }
        }
        return nil
    }

    private static func parseGroups(_ obj: [String: Any], title: String) -> ExamCompanionDiagram? {
        guard let rawItems = (obj["items"] as? [[String: Any]])
            ?? (obj["groups"] as? [[String: Any]])
            ?? (obj["rows"] as? [[String: Any]]),
              !rawItems.isEmpty else { return nil }
        var items: [ExamGroupItem] = []
        for item in rawItems.prefix(12) {
            let label = ((item["label"] as? String) ?? (item["name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let fill = min(1.0, max(0.0, parseDouble(item["fill"] ?? item["ratio"]) ?? 1.0))
            let note = ((item["note"] as? String) ?? (item["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tone = ExamCompanionDiagramTone(rawFlexible: item["tone"] as? String)
            if !label.isEmpty || !note.isEmpty {
                items.append(ExamGroupItem(label: label, fill: fill, note: note, tone: tone))
            }
        }
        guard !items.isEmpty else { return nil }
        let summary = ((obj["summary"] as? String) ?? (obj["total"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .groups(ExamGroupsDiagram(
            title: title.isEmpty ? "分组示意图" : title,
            items: items,
            summary: (summary?.isEmpty == false) ? summary : nil
        ))
    }

    private static func parseNumberLine(_ obj: [String: Any], title: String) -> ExamCompanionDiagram? {
        let rawTicks = (obj["ticks"] as? [Any])?.compactMap { parseDouble($0) } ?? []
        var jumps: [ExamNumberLineJump] = []
        if let rawJumps = obj["jumps"] as? [[String: Any]] {
            for j in rawJumps.prefix(8) {
                guard let from = parseDouble(j["from"]), let to = parseDouble(j["to"]) else { continue }
                let label = ((j["label"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let tone = ExamCompanionDiagramTone(rawFlexible: j["tone"] as? String)
                jumps.append(ExamNumberLineJump(from: from, to: to, label: label, tone: tone))
            }
        }
        var allNums = rawTicks + jumps.flatMap { [$0.from, $0.to] }
        if let mn = parseDouble(obj["min"]) { allNums.append(mn) }
        if let mx = parseDouble(obj["max"]) { allNums.append(mx) }
        guard let minVal = parseDouble(obj["min"]) ?? allNums.min(),
              let maxVal = parseDouble(obj["max"]) ?? allNums.max(),
              maxVal > minVal,
              (maxVal - minVal).isFinite else {
            return nil
        }
        let clampedTicks = rawTicks.map { min(maxVal, max(minVal, $0)) }
        let clampedJumps = jumps.map {
            ExamNumberLineJump(
                from: min(maxVal, max(minVal, $0.from)),
                to: min(maxVal, max(minVal, $0.to)),
                label: $0.label,
                tone: $0.tone
            )
        }
        let ticks = clampedTicks.isEmpty ? [minVal, maxVal] : Array(Set(clampedTicks)).sorted()
        let summary = ((obj["summary"] as? String) ?? (obj["total"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .numberLine(ExamNumberLineDiagram(
            title: title.isEmpty ? "数轴示意图" : title,
            minValue: minVal,
            maxValue: maxVal,
            ticks: ticks,
            jumps: clampedJumps,
            summary: (summary?.isEmpty == false) ? summary : nil
        ))
    }

    private static func parseGeometry(_ obj: [String: Any], title: String) -> ExamCompanionDiagram? {
        var shapes: [ExamGeometryShape] = []
        if let rawShapes = obj["shapes"] as? [[String: Any]] {
            for s in rawShapes.prefix(16) {
                let kind = ((s["kind"] as? String) ?? (s["type"] as? String) ?? "").lowercased()
                guard !kind.isEmpty else { continue }
                var pts: [CGPoint] = []
                if let rawPts = s["points"] as? [[Any]] {
                    for p in rawPts where p.count >= 2 {
                        if let x = parseDouble(p[0]), let y = parseDouble(p[1]) {
                            pts.append(CGPoint(x: min(100, max(0, x)), y: min(100, max(0, y))))
                        }
                    }
                }
                let x = parseDouble(s["x"]).map { min(100, max(0, $0)) }
                let y = parseDouble(s["y"]).map { min(100, max(0, $0)) }
                let r = parseDouble(s["r"]).map { min(50, max(2, $0)) }
                let label = (s["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let tone = ExamCompanionDiagramTone(rawFlexible: s["tone"] as? String)
                let dashed = (s["dashed"] as? Bool) ?? false
                shapes.append(ExamGeometryShape(
                    kind: kind,
                    points: pts,
                    x: x,
                    y: y,
                    r: r,
                    label: (label?.isEmpty == false) ? label : nil,
                    tone: tone,
                    dashed: dashed
                ))
            }
        }
        var labels: [ExamGeometryLabel] = []
        if let rawLabels = obj["labels"] as? [[String: Any]] {
            for l in rawLabels.prefix(16) {
                guard let x = parseDouble(l["x"]), let y = parseDouble(l["y"]),
                      let text = (l["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else { continue }
                labels.append(ExamGeometryLabel(
                    x: min(100, max(0, x)),
                    y: min(100, max(0, y)),
                    text: text,
                    tone: ExamCompanionDiagramTone(rawFlexible: l["tone"] as? String)
                ))
            }
        }
        guard !shapes.isEmpty || !labels.isEmpty else { return nil }
        let summary = ((obj["summary"] as? String) ?? (obj["total"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .geometry(ExamGeometryDiagram(
            title: title.isEmpty ? "几何示意图" : title,
            shapes: shapes,
            labels: labels,
            summary: (summary?.isEmpty == false) ? summary : nil
        ))
    }

    private static func parseSteps(_ obj: [String: Any], title: String) -> ExamCompanionDiagram? {
        guard let rawItems = (obj["items"] as? [[String: Any]]) ?? (obj["steps"] as? [[String: Any]]),
              !rawItems.isEmpty else { return nil }
        var items: [ExamStepItem] = []
        for (idx, item) in rawItems.prefix(8).enumerated() {
            let itemTitle = ((item["title"] as? String) ?? "第 \(idx + 1) 步").trimmingCharacters(in: .whitespacesAndNewlines)
            let formula = (item["formula"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = (item["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let tone = ExamCompanionDiagramTone(rawFlexible: item["tone"] as? String)
            if !itemTitle.isEmpty || (formula?.isEmpty == false) || (note?.isEmpty == false) {
                items.append(ExamStepItem(
                    title: itemTitle,
                    formula: (formula?.isEmpty == false) ? formula : nil,
                    note: (note?.isEmpty == false) ? note : nil,
                    tone: tone
                ))
            }
        }
        guard !items.isEmpty else { return nil }
        return .steps(ExamStepsDiagram(
            title: title.isEmpty ? "解题步骤图" : title,
            items: items
        ))
    }
}

// MARK: - Rich Markdown & Formula Block Parser (Pure, Streaming-Safe, Unit-Testable)

public enum ExamCompanionContentBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case divider
    case paragraph(text: String)
    case listItem(marker: String, isOrdered: Bool, text: String)
    case callout(text: String)
    case formulaCard(lines: [String])
    case diagram(ExamCompanionDiagram)
    case diagramLoading
    case interactiveStage(ExamInteractiveStageModel)
    case interactiveLoading
    case codeBlock(language: String?, code: String)
}

public enum ExamCompanionMarkdownParser {
    /// Cleans stray LaTeX in prose while keeping fenced `xiaoya-diagram` JSON blocks
    /// (including surrounding newlines) and Markdown emphasis (`**bold**`) completely intact.
    public static func prettifyPreservingFencesAndMarkdown(_ raw: String) -> String {
        guard !raw.isEmpty else { return raw }
        let segments = raw.components(separatedBy: "```")
        guard segments.count > 1 else {
            return prettifyProseKeepingBold(raw)
        }
        var out = ""
        for (idx, seg) in segments.enumerated() {
            if idx % 2 == 1 {
                // Inside fenced code / xiaoya-diagram block: always start/end fence on its own line!
                if !out.isEmpty && !out.hasSuffix("\n") {
                    out += "\n"
                }
                out += "```" + seg
                if idx < segments.count - 1 {
                    if !out.hasSuffix("\n") {
                        out += "\n"
                    }
                    out += "```"
                }
            } else {
                let cleaned = prettifyProseKeepingBold(seg)
                if !cleaned.isEmpty {
                    if !out.isEmpty && !out.hasSuffix("\n") {
                        out += "\n"
                    }
                    out += cleaned
                }
            }
        }
        return out
    }

    private static func prettifyProseKeepingBold(_ prose: String) -> String {
        let sentinel = "\u{E000}B\u{E001}"
        let protected = prose.replacingOccurrences(of: "**", with: sentinel)
        let cleaned = ExamVolcMarkClient.prettifyMathText(protected)
        return cleaned.replacingOccurrences(of: sentinel, with: "**")
    }

    public static func parse(_ markdown: String, isStreaming: Bool = false) -> [ExamCompanionContentBlock] {
        // Belt-and-suspenders defense: strip any leaked `<think>` or `思考过程：` trace before rendering.
        let sanitizedInput = isStreaming ? markdown : XiaoyaAIReasoningStreamFilter.sanitize(markdown)
        // Normalize CRLF and ensure any inline ``` fence starts on its own line so diagram blocks always parse reliably.
        let normalized = sanitizedInput
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"([^\n])```"#, with: "$1\n```", options: .regularExpression)
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [ExamCompanionContentBlock] = []
        var paragraphBuffer: [String] = []
        var formulaBuffer: [String] = []
        var calloutBuffer: [String] = []

        var inFence = false
        var fenceLanguage: String?
        var fenceLines: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(text: joined))
            }
            paragraphBuffer.removeAll()
        }

        func flushFormula() {
            guard !formulaBuffer.isEmpty else { return }
            blocks.append(.formulaCard(lines: formulaBuffer))
            formulaBuffer.removeAll()
        }

        func flushCallout() {
            guard !calloutBuffer.isEmpty else { return }
            let joined = calloutBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.callout(text: joined))
            }
            calloutBuffer.removeAll()
        }

        func flushAllTextBuffers() {
            flushParagraph()
            flushFormula()
            flushCallout()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            // Fenced code / xiaoya-diagram blocks
            if trimmed.hasPrefix("```") {
                if !inFence {
                    flushAllTextBuffers()
                    inFence = true
                    let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                    fenceLanguage = lang.isEmpty ? nil : lang
                    fenceLines.removeAll()
                } else {
                    let code = fenceLines.joined(separator: "\n").trimmingCharacters(in: .newlines)
                    appendCompletedFence(language: fenceLanguage, code: code, into: &blocks)
                    inFence = false
                    fenceLanguage = nil
                    fenceLines.removeAll()
                }
                continue
            }

            if inFence {
                fenceLines.append(rawLine)
                continue
            }

            if trimmed.isEmpty {
                flushAllTextBuffers()
                continue
            }

            // Horizontal divider (---, ***, ___)
            if isDividerLine(trimmed) {
                flushAllTextBuffers()
                blocks.append(.divider)
                continue
            }

            // Headings (#, ##, ###)
            if let (level, headingText) = parseHeading(trimmed) {
                flushAllTextBuffers()
                blocks.append(.heading(level: level, text: headingText))
                continue
            }

            // Blockquote / tip callout (> ...)
            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushFormula()
                let content = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !content.isEmpty {
                    calloutBuffer.append(content)
                }
                continue
            } else {
                flushCallout()
            }

            // Ordered or unordered list items
            if let (marker, isOrdered, body) = parseListItem(trimmed) {
                flushParagraph()
                flushFormula()
                blocks.append(.listItem(marker: marker, isOrdered: isOrdered, text: body))
                continue
            }

            // Standalone unfenced diagram JSON line (when model forgot triple backticks around `{"type":"tape",...}`)
            if trimmed.hasPrefix("{") && trimmed.hasSuffix("}") && trimmed.contains("\"type\"") {
                flushAllTextBuffers()
                if let diagram = ExamCompanionDiagramParser.parse(trimmed) {
                    blocks.append(.diagram(diagram))
                    continue
                } else if Self.looksLikeDiagramPayload(trimmed) {
                    if let fallbackSummary = Self.extractDiagramFallbackSummary(trimmed) {
                        blocks.append(.callout(text: fallbackSummary))
                    }
                    continue
                }
            }

            // Standalone equation lines (e.g. "6 × ? = 228 + 24 = 252" or "→ ? = 252 ÷ 6 = 42")
            if isStandaloneMathEquationLine(trimmed) {
                flushParagraph()
                formulaBuffer.append(trimmed)
                continue
            } else {
                flushFormula()
            }

            paragraphBuffer.append(rawLine)
        }

        if inFence {
            let lang = (fenceLanguage ?? "").lowercased()
            let rawCode = fenceLines.joined(separator: "\n")
            if Self.isInteractiveFence(language: lang, code: rawCode) {
                if isStreaming {
                    blocks.append(.interactiveLoading)
                } else if let stage = ExamInteractiveStageBuilder.parse(rawCode) {
                    blocks.append(.interactiveStage(stage))
                } else if !rawCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    blocks.append(.codeBlock(language: fenceLanguage, code: rawCode))
                }
            } else if lang == "xiaoya-diagram" || lang == "diagram" || rawCode.contains("\"type\"") {
                if isStreaming {
                    blocks.append(.diagramLoading)
                } else if let diagram = ExamCompanionDiagramParser.parse(rawCode) {
                    blocks.append(.diagram(diagram))
                } else if !rawCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    blocks.append(.codeBlock(language: fenceLanguage, code: rawCode))
                }
            } else if !rawCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                appendCompletedFence(language: fenceLanguage, code: rawCode, into: &blocks)
            }
        }

        flushAllTextBuffers()
        return blocks
    }

    private static func isInteractiveFence(language: String, code: String) -> Bool {
        if language == "xiaoya-interactive" || language == "interactive" || language == "xiaoya-html" {
            return true
        }
        if language == "html" || language == "svg" {
            let lower = code.lowercased()
            return lower.contains("<svg") || lower.contains("<canvas") || lower.contains("<script") || lower.contains("<button") || lower.contains("<input")
        }
        return false
    }

    private static func appendCompletedFence(
        language: String?,
        code: String,
        into blocks: inout [ExamCompanionContentBlock]
    ) {
        let lang = (language ?? "").lowercased()
        if Self.isInteractiveFence(language: lang, code: code) {
            if let stage = ExamInteractiveStageBuilder.parse(code) {
                blocks.append(.interactiveStage(stage))
                return
            }
        }
        let isDiagramCandidate = lang == "xiaoya-diagram"
            || lang == "diagram"
            || ((lang == "json" || lang.isEmpty) && Self.looksLikeDiagramPayload(code))
        if isDiagramCandidate {
            if let diagram = ExamCompanionDiagramParser.parse(code) {
                blocks.append(.diagram(diagram))
                return
            }
            // Never dump raw `xiaoya-diagram` JSON braces to an elementary school student!
            if let fallbackSummary = Self.extractDiagramFallbackSummary(code) {
                blocks.append(.callout(text: fallbackSummary))
            }
            return
        }
        let nonEmptyLines = code.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !nonEmptyLines.isEmpty else { return }

        // Upgrade pure math/equation fenced blocks into clean textbook formula cards!
        if lang.isEmpty || lang == "math" || lang == "text" {
            let mathCount = nonEmptyLines.filter { isStandaloneMathEquationLine($0) }.count
            if mathCount > 0 && Double(mathCount) / Double(nonEmptyLines.count) >= 0.5 && nonEmptyLines.count <= 8 {
                blocks.append(.formulaCard(lines: nonEmptyLines))
                return
            }
        }
        blocks.append(.codeBlock(language: language, code: code))
    }

    private static func looksLikeDiagramPayload(_ code: String) -> Bool {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("{"), t.contains("\"type\"") else { return false }
        return t.contains("\"rows\"") || t.contains("\"items\"") || t.contains("\"jumps\"")
            || t.contains("\"shapes\"") || t.contains("\"steps\"") || t.contains("\"tape\"")
            || t.contains("\"groups\"") || t.contains("\"number_line\"") || t.contains("\"geometry\"")
    }

    private static func extractDiagramFallbackSummary(_ code: String) -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start <= end,
              let data = String(trimmed[start...end]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let title = (obj["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary = ((obj["total"] as? String) ?? (obj["summary"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parts = [title, summary].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "：")
    }

    private static func isDividerLine(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy({ $0 == "-" })
            || stripped.allSatisfy({ $0 == "*" })
            || stripped.allSatisfy({ $0 == "_" })
    }

    private static func parseHeading(_ line: String) -> (Int, String)? {
        var hashes = 0
        for ch in line {
            if ch == "#" { hashes += 1 } else { break }
        }
        guard (1...4).contains(hashes) else { return nil }
        let rest = String(line.dropFirst(hashes))
        guard rest.hasPrefix(" ") else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (hashes, text)
    }

    private static func parseListItem(_ line: String) -> (String, Bool, String)? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            let body = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return body.isEmpty ? nil : ("•", false, body)
        }
        // Ordered list: "1. ..." or "1、"
        let chars = Array(line)
        var idx = 0
        while idx < chars.count && chars[idx].isNumber && idx < 3 {
            idx += 1
        }
        if idx > 0 && idx < chars.count {
            let delim = chars[idx]
            if delim == "." && idx + 1 < chars.count && chars[idx + 1] == " " {
                let marker = String(chars[0..<idx])
                let body = String(chars[(idx + 2)...]).trimmingCharacters(in: .whitespaces)
                return body.isEmpty ? nil : (marker, true, body)
            }
            if delim == "、" && idx + 1 < chars.count {
                let marker = String(chars[0..<idx])
                let body = String(chars[(idx + 1)...]).trimmingCharacters(in: .whitespaces)
                return body.isEmpty ? nil : (marker, true, body)
            }
        }
        return nil
    }

    private static func isStandaloneMathEquationLine(_ line: String) -> Bool {
        guard line.count <= 68 else { return false }
        let hasEquals = line.contains("=")
        let hasOperator = line.contains("+") || line.contains("-") || line.contains("−")
            || line.contains("×") || line.contains("÷") || line.contains("→")
        let hasDigit = line.contains(where: { $0.isNumber })
        let looksLikeProse = line.contains("，") && line.count > 36
        return hasEquals && hasOperator && hasDigit && !looksLikeProse
    }
}

// MARK: - Rich Companion Bubble Renderer View

struct ExamCompanionRichTextView: View {
    let text: String
    let isChild: Bool
    let isStreaming: Bool

    var body: some View {
        if isChild {
            Text(text)
                .font(.system(size: 14))
                .lineSpacing(5)
                .foregroundStyle(Color.white)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let blocks = ExamCompanionMarkdownParser.parse(text, isStreaming: isStreaming)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { idx, block in
                    let showCursor = isStreaming && idx == blocks.count - 1
                    blockView(block, appendCursor: showCursor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func blockView(_ block: ExamCompanionContentBlock, appendCursor: Bool) -> some View {
        switch block {
        case .heading(let level, let headingText):
            HStack(spacing: 7) {
                Capsule()
                    .fill(XiaoyaStudioPalette.forestAccent)
                    .frame(width: 3.5, height: level <= 2 ? 16 : 14)
                inlineMarkdownText(headingText + (appendCursor ? " ▌" : ""))
                    .font(.system(size: level <= 2 ? 15 : 14, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)

        case .divider:
            Divider()
                .overlay(XiaoyaStudioPalette.sageBorder.opacity(0.75))
                .padding(.vertical, 2)

        case .paragraph(let para):
            inlineMarkdownText(para + (appendCursor ? " ▌" : ""))
                .font(.system(size: 14))
                .lineSpacing(5)
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .listItem(let marker, let isOrdered, let itemText):
            HStack(alignment: .top, spacing: 8) {
                if isOrdered {
                    Text(marker)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                        .frame(width: 19, height: 19)
                        .background(XiaoyaStudioPalette.forestLight, in: Circle())
                        .padding(.top, 1)
                } else {
                    Circle()
                        .fill(XiaoyaStudioPalette.forestAccent)
                        .frame(width: 5.5, height: 5.5)
                        .padding(.top, 7)
                        .padding(.leading, 4)
                }
                inlineMarkdownText(itemText + (appendCursor ? " ▌" : ""))
                    .font(.system(size: 13.8))
                    .lineSpacing(4.5)
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

        case .callout(let content):
            HStack(alignment: .top, spacing: 9) {
                Capsule()
                    .fill(XiaoyaStudioPalette.warmAmber)
                    .frame(width: 3)
                inlineMarkdownText(content + (appendCursor ? " ▌" : ""))
                    .font(.system(size: 13.5, weight: .medium))
                    .lineSpacing(4.5)
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaStudioPalette.warmAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .formulaCard(let lines):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                    Text(line + (appendCursor && idx == lines.count - 1 ? " ▌" : ""))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.32), lineWidth: 1)
            )

        case .diagramLoading:
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text("小芽正在绘制可视化示意图…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            )

        case .diagram(let diagram):
            ExamCompanionDiagramCardView(diagram: diagram)

        case .interactiveLoading:
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text("小芽正在搭建动态互动演示…")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            )

        case .interactiveStage(let stage):
            ExamInteractiveStageCardView(model: stage)

        case .codeBlock(_, let code):
            Text(code + (appendCursor ? " ▌" : ""))
                .font(.system(size: 12.5, design: .monospaced))
                .lineSpacing(4)
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                .textSelection(.enabled)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1)
                )
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }
}

// MARK: - Native SwiftUI Educational Diagram Card & 5 Vector Renderers

struct ExamCompanionDiagramCardView: View {
    let diagram: ExamCompanionDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch diagram {
            case .tape(let model):
                diagramHeader(title: model.title, icon: "chart.bar.xaxis", badge: "线段对比图")
                TapeDiagramView(model: model)

            case .groups(let model):
                diagramHeader(title: model.title, icon: "square.grid.3x2.fill", badge: "分组示意图")
                GroupsDiagramView(model: model)

            case .numberLine(let model):
                diagramHeader(title: model.title, icon: "ruler", badge: "数轴图")
                NumberLineDiagramView(model: model)

            case .geometry(let model):
                diagramHeader(title: model.title, icon: "triangle", badge: "几何示意图")
                GeometryDiagramView(model: model)

            case .steps(let model):
                diagramHeader(title: model.title, icon: "list.number", badge: "思路推导")
                StepsDiagramView(model: model)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaStudioPalette.cardSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.32), lineWidth: 1.1)
        )
    }

    private func diagramHeader(title: String, icon: String, badge: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(XiaoyaStudioPalette.forestAccent)
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                .lineLimit(1)
            Spacer()
            Text(badge)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(XiaoyaStudioPalette.forestLight, in: Capsule())
        }
    }
}

// 1. Tape / Bar Comparison Diagram (线段图 / 条形对比图)
private struct TapeDiagramView: View {
    let model: ExamTapeDiagram

    private var maxProportionalTotal: Double {
        let totals = model.rows.filter { !$0.isFullWidthComparison }.map(\.totalWeight)
        return max(0.01, totals.max() ?? 1.0)
    }

    var body: some View {
        let referenceTotal = maxProportionalTotal
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 4) {
                    if !row.label.isEmpty {
                        Text(row.label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    }
                    GeometryReader { geo in
                        let rowTotal = max(0.01, row.totalWeight)
                        let rowFraction: CGFloat = row.isFullWidthComparison
                            ? 1.0
                            : CGFloat(min(1.0, max(0.18, rowTotal / referenceTotal)))
                        let rowWidth = max(44, geo.size.width * rowFraction)
                        let gap: CGFloat = 3
                        let usableWidth = max(36, rowWidth - gap * CGFloat(max(0, row.parts.count - 1)))
                        let minSegWidth = min(24, usableWidth / CGFloat(max(1, row.parts.count)))
                        HStack(spacing: gap) {
                            ForEach(Array(row.parts.enumerated()), id: \.offset) { _, part in
                                let segWidth = max(minSegWidth, usableWidth * CGFloat(part.weight / rowTotal))
                                Text(part.text)
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(part.tone.text)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.68)
                                    .padding(.horizontal, 4)
                                    .frame(width: segWidth, height: 32)
                                    .background(
                                        part.tone.fill,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(
                                                part.tone.stroke,
                                                style: part.dashed
                                                    ? StrokeStyle(lineWidth: 1.4, dash: [4, 3])
                                                    : StrokeStyle(lineWidth: 1.2)
                                            )
                                    )
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(height: 32)
                }
            }

            if let total = model.total {
                VStack(spacing: 4) {
                    BracketShape()
                        .stroke(XiaoyaStudioPalette.forestAccent.opacity(0.65), lineWidth: 1.3)
                        .frame(height: 10)
                        .padding(.horizontal, 8)
                    Text(total)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(XiaoyaStudioPalette.forestLight.opacity(0.75), in: Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
        }
    }
}

private struct BracketShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let midX = rect.midX
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + 8, y: rect.midY), control: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: midX - 6, y: rect.midY))
        p.addLine(to: CGPoint(x: midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: midX + 6, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - 8, y: rect.midY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

// 2. Groups / Container Diagram (分组 / 阵列图)
private struct GroupsDiagramView: View {
    let model: ExamGroupsDiagram

    var body: some View {
        let cols = model.items.count <= 3 ? model.items.count : (model.items.count == 4 ? 2 : 3)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: max(1, cols))

        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, spacing: 7) {
                ForEach(Array(model.items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 4) {
                            Text(item.label)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if item.fill >= 0.99 {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(item.tone.stroke)
                            }
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(XiaoyaStudioPalette.cardSoftSurface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .stroke(item.tone.stroke.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                    )
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(item.tone.solidFill)
                                    .frame(width: max(4, geo.size.width * CGFloat(item.fill)))
                            }
                        }
                        .frame(height: 10)

                        if !item.note.isEmpty {
                            Text(item.note)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(item.tone.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .padding(8)
                    .background(item.tone.fill.opacity(0.55), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(item.tone.stroke.opacity(0.45), lineWidth: 1)
                    )
                }
            }

            if let summary = model.summary {
                Text(summary)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(XiaoyaStudioPalette.forestLight.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}

// 3. Number Line / Jump Diagram (数轴 / 行程跳跃图)
private struct NumberLineDiagramView: View {
    let model: ExamNumberLineDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Canvas { context, size in
                let padX: CGFloat = 20
                let axisY: CGFloat = model.jumps.isEmpty ? size.height * 0.55 : size.height * 0.68
                let span = max(0.0001, model.maxValue - model.minValue)
                let usableW = max(20, size.width - padX * 2)

                func xPos(_ val: Double) -> CGFloat {
                    padX + usableW * CGFloat((val - model.minValue) / span)
                }

                // Base axis with right arrow
                var axis = Path()
                axis.move(to: CGPoint(x: padX - 6, y: axisY))
                axis.addLine(to: CGPoint(x: size.width - padX + 10, y: axisY))
                context.stroke(axis, with: .color(XiaoyaStudioPalette.inkSecondary), lineWidth: 1.8)

                var arrow = Path()
                let tipX = size.width - padX + 12
                arrow.move(to: CGPoint(x: tipX - 6, y: axisY - 4))
                arrow.addLine(to: CGPoint(x: tipX, y: axisY))
                arrow.addLine(to: CGPoint(x: tipX - 6, y: axisY + 4))
                context.stroke(arrow, with: .color(XiaoyaStudioPalette.inkSecondary), lineWidth: 1.6)

                // Ticks & numeric labels
                for tick in model.ticks {
                    let tx = xPos(tick)
                    var tickPath = Path()
                    tickPath.move(to: CGPoint(x: tx, y: axisY - 5))
                    tickPath.addLine(to: CGPoint(x: tx, y: axisY + 5))
                    context.stroke(tickPath, with: .color(XiaoyaStudioPalette.inkPrimary), lineWidth: 1.6)

                    let formatted: String
                    if tick.isFinite && abs(tick) < Double(Int.max / 2) && tick.truncatingRemainder(dividingBy: 1) == 0 {
                        formatted = "\(Int(tick))"
                    } else {
                        formatted = String(format: "%.1f", tick)
                    }
                    let label = context.resolve(
                        Text(formatted)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    )
                    context.draw(label, at: CGPoint(x: tx, y: axisY + 15), anchor: .center)
                }

                // Jump arcs above axis
                for (idx, jump) in model.jumps.enumerated() {
                    let x1 = xPos(jump.from)
                    let x2 = xPos(jump.to)
                    let midX = (x1 + x2) / 2
                    let arcHeight = min(axisY - 22, CGFloat(24 + (idx % 2) * 14))
                    let ctrlY = axisY - arcHeight

                    var arc = Path()
                    arc.move(to: CGPoint(x: x1, y: axisY - 3))
                    arc.addQuadCurve(to: CGPoint(x: x2, y: axisY - 3), control: CGPoint(x: midX, y: ctrlY))
                    context.stroke(arc, with: .color(jump.tone.stroke), lineWidth: 2.0)

                    // End dot
                    let dot = Path(ellipseIn: CGRect(x: x2 - 3.5, y: axisY - 3.5, width: 7, height: 7))
                    context.fill(dot, with: .color(jump.tone.stroke))

                    if !jump.label.isEmpty {
                        let resolved = context.resolve(
                            Text(jump.label)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(jump.tone.text)
                        )
                        context.draw(resolved, at: CGPoint(x: midX, y: max(12, ctrlY + 4)), anchor: .center)
                    }
                }
            }
            .frame(height: model.jumps.isEmpty ? 56 : 92)

            if let summary = model.summary {
                Text(summary)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
            }
        }
    }
}

// 4. Geometry Vector Canvas (几何图形标注画布)
private struct GeometryDiagramView: View {
    let model: ExamGeometryDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Canvas { context, size in
                let pad: CGFloat = 14
                let w = max(40, size.width - pad * 2)
                let h = max(40, size.height - pad * 2)

                func pt(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: pad + w * (p.x / 100.0), y: pad + h * (p.y / 100.0))
                }
                func ptXY(_ x: Double, _ y: Double) -> CGPoint {
                    CGPoint(x: pad + w * (x / 100.0), y: pad + h * (y / 100.0))
                }

                for shape in model.shapes {
                    let style = shape.dashed
                        ? StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [5, 4])
                        : StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)

                    switch shape.kind {
                    case "rect", "polygon", "triangle":
                        guard shape.points.count >= 2 else { continue }
                        let mapped = shape.points.map(pt)
                        var path = Path()
                        if shape.kind == "rect" && mapped.count == 2 {
                            let rect = CGRect(
                                x: min(mapped[0].x, mapped[1].x),
                                y: min(mapped[0].y, mapped[1].y),
                                width: abs(mapped[1].x - mapped[0].x),
                                height: abs(mapped[1].y - mapped[0].y)
                            )
                            path.addRect(rect)
                        } else {
                            path.move(to: mapped[0])
                            for p in mapped.dropFirst() { path.addLine(to: p) }
                            path.closeSubpath()
                        }
                        if !shape.dashed {
                            context.fill(path, with: .color(shape.tone.fill))
                        }
                        context.stroke(path, with: .color(shape.tone.stroke), style: style)

                        if let label = shape.label {
                            let cx = mapped.map(\.x).reduce(0, +) / CGFloat(mapped.count)
                            let cy = mapped.map(\.y).reduce(0, +) / CGFloat(mapped.count)
                            let resolved = context.resolve(
                                Text(label).font(.system(size: 11.5, weight: .bold, design: .rounded)).foregroundStyle(shape.tone.text)
                            )
                            context.draw(resolved, at: CGPoint(x: cx, y: cy), anchor: .center)
                        }

                    case "circle":
                        let center = ptXY(shape.x ?? 50, shape.y ?? 50)
                        let radius = min(w, h) * CGFloat((shape.r ?? 28) / 100.0)
                        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                        let path = Path(ellipseIn: rect)
                        if !shape.dashed {
                            context.fill(path, with: .color(shape.tone.fill))
                        }
                        context.stroke(path, with: .color(shape.tone.stroke), style: style)
                        if let label = shape.label {
                            let resolved = context.resolve(
                                Text(label).font(.system(size: 11.5, weight: .bold, design: .rounded)).foregroundStyle(shape.tone.text)
                            )
                            context.draw(resolved, at: center, anchor: .center)
                        }

                    case "line":
                        guard shape.points.count >= 2 else { continue }
                        let p1 = pt(shape.points[0])
                        let p2 = pt(shape.points[1])
                        var path = Path()
                        path.move(to: p1)
                        path.addLine(to: p2)
                        context.stroke(path, with: .color(shape.tone.stroke), style: style)
                        if let label = shape.label {
                            let resolved = context.resolve(
                                Text(label).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(shape.tone.text)
                            )
                            context.draw(resolved, at: CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2 - 10), anchor: .center)
                        }

                    case "right_angle":
                        let c = shape.points.first.map(pt) ?? ptXY(shape.x ?? 50, shape.y ?? 50)
                        let sq: CGFloat = 9
                        var path = Path()
                        path.move(to: CGPoint(x: c.x, y: c.y - sq))
                        path.addLine(to: CGPoint(x: c.x + sq, y: c.y - sq))
                        path.addLine(to: CGPoint(x: c.x + sq, y: c.y))
                        context.stroke(path, with: .color(shape.tone.stroke), lineWidth: 1.5)

                    default:
                        break
                    }
                }

                for lbl in model.labels {
                    let pos = ptXY(lbl.x, lbl.y)
                    let resolved = context.resolve(
                        Text(lbl.text)
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(lbl.tone.text)
                    )
                    context.draw(resolved, at: pos, anchor: .center)
                }
            }
            .frame(height: 158)
            .background(XiaoyaStudioPalette.cardSoftSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let summary = model.summary {
                Text(summary)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
            }
        }
    }
}

// 5. Connected Step-by-Step Reasoning Flow (分步推导卡)
private struct StepsDiagramView: View {
    let model: ExamStepsDiagram

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(model.items.enumerated()), id: \.offset) { idx, item in
                HStack(alignment: .top, spacing: 9) {
                    VStack(spacing: 0) {
                        Text("\(idx + 1)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(width: 22, height: 22)
                            .background(item.tone.solidFill, in: Circle())
                        if idx < model.items.count - 1 {
                            Rectangle()
                                .fill(XiaoyaStudioPalette.sageBorder)
                                .frame(width: 2, height: 20)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                        if let formula = item.formula {
                            Text(formula)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(item.tone.text)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(item.tone.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        if let note = item.note {
                            Text(note)
                                .font(.system(size: 11.5))
                                .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, idx < model.items.count - 1 ? 8 : 0)
                }
            }
        }
    }
}
