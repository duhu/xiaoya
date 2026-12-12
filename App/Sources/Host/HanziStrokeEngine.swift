import Foundation
import SQLite3
import SwiftUI

// MARK: - Data Models (1:1 Compatible with Xiaomi Growth Hanzi Helper)

struct HanziCharData: Identifiable, Equatable, Sendable {
    var id: String { char }
    let char: String
    var pinyin: String
    var allPinyin: [String]
    let radical: String
    let strokeCount: Int
    let structure: String
    let etymologyHint: String
    var tip: String
    let strokes: [String]
    let medians: [[[Double]]]
    var words: [String]

    var metadataSummary: String {
        let structShort = structure.replacingOccurrences(of: "结构", with: "")
        return [radical.isEmpty ? "" : "部首 \(radical)", "\(strokeCount)画", structShort]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct HanziLookupResult: Equatable, Sendable {
    let ok: Bool
    let query: String
    let transcript: String
    let contextWord: String
    let chars: [HanziCharData]
    let asrMs: Int
    let error: String?
}

// MARK: - Offline Read-Only SQLite Stroke Database (9,574 Make Me a Hanzi Characters)

final class HanziStrokeDatabase: @unchecked Sendable {
    static let shared = HanziStrokeDatabase()

    private let lock = NSLock()
    private var db: OpaquePointer?
    private var attemptedOpen = false

    private init() {}

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func resolveDatabaseURL() -> URL? {
        if let url = Bundle.main.url(forResource: "hanzi", withExtension: "sqlite", subdirectory: "HanziData") {
            return url
        }
        if let url = Bundle.main.url(forResource: "hanzi", withExtension: "sqlite") {
            return url
        }
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/HanziData/hanzi.sqlite")
        if FileManager.default.fileExists(atPath: sourceURL.path) {
            return sourceURL
        }
        return nil
    }

    private func ensureOpenLocked() -> OpaquePointer? {
        if let db { return db }
        if attemptedOpen { return nil }
        attemptedOpen = true
        guard let url = resolveDatabaseURL() else { return nil }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK {
            db = handle
            return handle
        }
        if let handle { sqlite3_close(handle) }
        return nil
    }

    var isAvailable: Bool {
        lock.lock()
        defer { lock.unlock() }
        return ensureOpenLocked() != nil
    }

    func hasChar(_ ch: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return false }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM chars WHERE ch = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: ch)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    func getPinyins(_ ch: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT all_pinyin FROM chars WHERE ch = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: ch)
        guard sqlite3_step(stmt) == SQLITE_ROW, let json = columnString(stmt, index: 0),
              let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return list
    }

    func getCharData(_ ch: String) -> HanziCharData? {
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return nil }
        let sql = """
        SELECT pinyin, all_pinyin, radical, stroke_count, structure, etymology_hint, strokes_json, medians_json, words_json
        FROM chars WHERE ch = ? LIMIT 1
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: ch)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        let pinyin = columnString(stmt, index: 0) ?? ""
        let allPinyinJson = columnString(stmt, index: 1) ?? "[]"
        let radical = columnString(stmt, index: 2) ?? ch
        let strokeCount = Int(sqlite3_column_int(stmt, 3))
        let structure = columnString(stmt, index: 4) ?? "独体字"
        let etymologyHint = columnString(stmt, index: 5) ?? ""
        let strokesJson = columnString(stmt, index: 6) ?? "[]"
        let mediansJson = columnString(stmt, index: 7) ?? "[]"
        let wordsJson = columnString(stmt, index: 8) ?? "[]"

        let decoder = JSONDecoder()
        let allPinyin = (try? decoder.decode([String].self, from: Data(allPinyinJson.utf8))) ?? []
        let strokes = (try? decoder.decode([String].self, from: Data(strokesJson.utf8))) ?? []
        let medians = (try? decoder.decode([[[Double]]].self, from: Data(mediansJson.utf8))) ?? []
        let words = (try? decoder.decode([String].self, from: Data(wordsJson.utf8))) ?? []

        return HanziCharData(
            char: ch,
            pinyin: pinyin,
            allPinyin: allPinyin,
            radical: radical,
            strokeCount: strokeCount > 0 ? strokeCount : strokes.count,
            structure: structure,
            etymologyHint: etymologyHint,
            tip: etymologyHint,
            strokes: strokes,
            medians: medians,
            words: words
        )
    }

    func searchByPinyin(_ raw: String, limit: Int = 6) -> [String] {
        let key = Self.stripTone(raw)
        guard !key.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return [] }
        let sql = "SELECT ch FROM pinyin_idx WHERE base_pinyin = ? ORDER BY stroke_count ASC, ch ASC LIMIT ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: key)
        sqlite3_bind_int(stmt, 2, Int32(limit))
        var result: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ch = columnString(stmt, index: 0), !result.contains(ch) {
                result.append(ch)
            }
        }
        return result
    }

    func phraseSyllables(_ word: String) -> [String]? {
        guard word.count >= 2 && word.count <= 4 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT syllables FROM phrase_pinyin WHERE word = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: word)
        guard sqlite3_step(stmt) == SQLITE_ROW, let raw = columnString(stmt, index: 0) else { return nil }
        let parts = raw.split(separator: " ").map(String.init)
        return parts.count == word.count ? parts : nil
    }

    func relatedWords(character: String, pinyin: String, limit: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = ensureOpenLocked() else { return [] }
        var stmt: OpaquePointer?
        let sql = """
        SELECT p.word, p.syllables FROM phrase_pinyin p
        LEFT JOIN chars c
          ON c.ch = CASE WHEN substr(p.word,1,1)=?1 THEN substr(p.word,2,1) ELSE substr(p.word,1,1) END
        WHERE length(p.word)=2 AND instr(p.word,?1)>0 AND instr(' ' || p.syllables || ' ', ' ' || ?2 || ' ')>0
        ORDER BY substr(p.word,1,1)<>?1, coalesce(c.stroke_count,40), p.word
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: character)
        bindText(stmt, index: 2, value: pinyin)

        var words: [String] = []
        while words.count < limit, sqlite3_step(stmt) == SQLITE_ROW {
            guard let word = columnString(stmt, index: 0), Set(word).count == 2,
                  let raw = columnString(stmt, index: 1) else { continue }
            let syllables = raw.split(separator: " ")
            guard syllables.count == word.count,
                  zip(word, syllables).contains(where: { String($0.0) == character && $0.1 == pinyin }) else { continue }
            words.append(word)
        }
        return words
    }

    func snapTargetToWord(target: String, word: String) -> String {
        guard !target.isEmpty, !word.isEmpty else { return target }
        if word.contains(target) { return target }
        let tPinyins = getPinyins(target)
        guard !tPinyins.isEmpty else { return target }
        let tExact = Set(tPinyins)
        let tBase = Set(tPinyins.map(Self.stripTone).filter { !$0.isEmpty })

        for ch in word {
            let s = String(ch)
            let cPinyins = getPinyins(s)
            if cPinyins.contains(where: { tExact.contains($0) }) { return s }
        }
        for ch in word {
            let s = String(ch)
            let cPinyins = getPinyins(s)
            if cPinyins.contains(where: { tBase.contains(Self.stripTone($0)) }) { return s }
        }
        return target
    }

    func contextualPinyin(for context: String) -> [String: String] {
        let chars = Array(context)
        guard chars.count >= 2 else { return [:] }
        var resolved: [String: Set<String>] = [:]
        var start = 0
        while start < chars.count {
            var matched = false
            let maxEnd = min(chars.count, start + 4)
            if maxEnd >= start + 2 {
                for end in stride(from: maxEnd, through: start + 2, by: -1) {
                    let word = String(chars[start..<end])
                    if let syllables = phraseSyllables(word) {
                        for (c, sy) in zip(word, syllables) {
                            resolved[String(c), default: []].insert(sy)
                        }
                        start = end
                        matched = true
                        break
                    }
                }
            }
            if !matched { start += 1 }
        }
        var out: [String: String] = [:]
        for (ch, opts) in resolved where opts.count == 1 {
            if let only = opts.first, !only.isEmpty {
                out[ch] = only
            }
        }
        return out
    }

    static func stripTone(_ pinyin: String) -> String {
        let lower = pinyin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "ü", with: "v")
            .replacingOccurrences(of: "ǖ", with: "v")
            .replacingOccurrences(of: "ǘ", with: "v")
            .replacingOccurrences(of: "ǚ", with: "v")
            .replacingOccurrences(of: "ǜ", with: "v")
        let decomposed = lower.decomposedStringWithCanonicalMapping
        return String(decomposed.unicodeScalars.filter { scalar in
            CharacterSet.letters.contains(scalar) && !CharacterSet.nonBaseCharacters.contains(scalar)
        })
    }

    private func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, index, value, -1, transient)
    }

    private func columnString(_ stmt: OpaquePointer?, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }
}

// MARK: - Natural Language Query Parser

enum HanziQueryEngine {
    static func wordMatchesReading(_ word: String, for item: HanziCharData) -> Bool? {
        guard !item.pinyin.isEmpty,
              let syllables = HanziStrokeDatabase.shared.phraseSyllables(word) else { return nil }
        let readings = zip(word, syllables).compactMap { character, syllable in
            String(character) == item.char ? syllable : nil
        }
        return !readings.isEmpty && readings.allSatisfy { $0 == item.pinyin }
    }

    private static let noisePhrases: [String] = [
        "请问一下", "请问", "帮我查一下", "帮我看看", "告诉我",
        "小芽小芽", "小芽", "小米", "不会写", "怎么写", "咋写",
        "如何写", "的笔顺", "笔顺是什么", "笔顺", "笔画", "写法",
        "怎么读", "这两个字", "这几个字", "这个字", "两个字",
        "那个字", "字", "怎么", "呢", "呀", "啊", "吗", "吧",
    ]

    private static let quoteSet = CharacterSet(charactersIn: "\"'“”‘’「」『』？?。！!，, ")

    static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
    }

    static func extractRuleTargets(from raw: String) -> (chars: [String], contextWord: String) {
        let text = raw.trimmingCharacters(in: quoteSet)
        guard !text.isEmpty else { return ([], "") }

        if let regex = try? NSRegularExpression(
            pattern: #"([\p{Han}]{2,4})的\s*([\p{Han}])(?:字)?\s*(?:怎么|咋|如何|读音|笔顺|笔画|写法|$|[？?。！!])"#
        ) {
            let ns = text as NSString
            if let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 3 {
                let word = ns.substring(with: match.range(at: 1))
                let target = ns.substring(with: match.range(at: 2))
                var ordered: [String] = [target]
                for ch in word {
                    let s = String(ch)
                    if !ordered.contains(s) { ordered.append(s) }
                }
                return (Array(ordered.prefix(6)), word)
            }
        }

        var cleaned = text
        for phrase in noisePhrases {
            cleaned = cleaned.replacingOccurrences(of: phrase, with: " ")
        }
        var allCJK: [String] = []
        var dedup: [String] = []
        for ch in cleaned {
            if let first = ch.unicodeScalars.first, ch.unicodeScalars.count == 1, isCJK(first) {
                let s = String(ch)
                allCJK.append(s)
                if !dedup.contains(s) { dedup.append(s) }
            }
        }
        if !dedup.isEmpty {
            let contextWord = allCJK.count >= 2 ? allCJK.joined() : ""
            return (Array(dedup.prefix(6)), contextWord)
        }
        return ([], "")
    }

    static func lookup(
        rawQuery: String,
        transcript: String = "",
        asrMs: Int = 0
    ) -> HanziLookupResult {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return HanziLookupResult(ok: false, query: "", transcript: transcript, contextWord: "", chars: [], asrMs: asrMs, error: "没有听到或输入要查的字，请再试一次")
        }
        let db = HanziStrokeDatabase.shared
        guard db.isAvailable else {
            return HanziLookupResult(ok: false, query: query, transcript: transcript, contextWord: "", chars: [], asrMs: asrMs, error: "本机离线笔顺库（hanzi.sqlite）未加载")
        }

        var (ruleChars, contextWord) = extractRuleTargets(from: query)
        if let first = ruleChars.first, !contextWord.isEmpty {
            let snapped = db.snapTargetToWord(target: first, word: contextWord)
            if snapped != first || contextWord.contains(snapped) {
                var reordered: [String] = [snapped]
                for ch in contextWord {
                    let s = String(ch)
                    if !reordered.contains(s) { reordered.append(s) }
                }
                ruleChars = reordered
            }
        }

        var orderedChars: [String] = []
        for ch in ruleChars where !orderedChars.contains(ch) && db.hasChar(ch) {
            orderedChars.append(ch)
        }

        if orderedChars.isEmpty {
            let asciiOnly = query.allSatisfy { ch in
                ("a"..."z").contains(ch) || ("A"..."Z").contains(ch) || ch == "ü" || ch == "Ü"
            }
            if asciiOnly && query.count <= 8 {
                orderedChars = db.searchByPinyin(query, limit: 6)
            }
        }

        guard !orderedChars.isEmpty else {
            return HanziLookupResult(
                ok: false, query: query, transcript: transcript, contextWord: contextWord,
                chars: [], asrMs: asrMs,
                error: "暂未识别出具体汉字（收到「\(query)」），试试说「蝴蝶的蝶怎么写」"
            )
        }

        let readings = db.contextualPinyin(for: contextWord)
        var items: [HanziCharData] = []
        for ch in orderedChars.prefix(6) {
            guard var item = db.getCharData(ch) else { continue }
            if let reading = readings[ch] {
                item.pinyin = reading
                if !item.allPinyin.contains(reading) {
                    item.allPinyin.append(reading)
                }
            }
            if !contextWord.isEmpty && item.words.contains(contextWord) {
                item.words = [contextWord] + item.words.filter { $0 != contextWord }
            }
            item.words = Array(item.words.filter { wordMatchesReading($0, for: item) != false }.prefix(4))
            items.append(item)
        }

        guard !items.isEmpty else {
            return HanziLookupResult(ok: false, query: query, transcript: transcript, contextWord: contextWord, chars: [], asrMs: asrMs, error: "笔顺库中暂未找到「\(query)」")
        }

        return HanziLookupResult(ok: true, query: query, transcript: transcript, contextWord: contextWord, chars: items, asrMs: asrMs, error: nil)
    }
}

// MARK: - Vector Stroke Parser & Rendered Glyph

enum HanziDiagramAppearance: Equatable, Sendable {
    case light
    case darkImmersive
}

struct HanziRenderedGlyph {
    let data: HanziCharData
    let outlines: [Path]
    let medians: [Path]

    init(_ data: HanziCharData) {
        self.data = data
        self.outlines = data.strokes.map(HanziStrokePathParser.parse)
        self.medians = data.medians.map { points in
            Path { path in
                for pt in points where pt.count >= 2 {
                    let next = CGPoint(x: pt[0], y: pt[1])
                    if path.isEmpty { path.move(to: next) } else { path.addLine(to: next) }
                }
                if let current = path.currentPoint, points.count == 1 {
                    path.addLine(to: CGPoint(x: current.x + 1, y: current.y + 1))
                }
            }
        }
    }

    static func transform(side: CGFloat, inset: CGFloat) -> CGAffineTransform {
        let scale = (side - inset * 2) / 1024.0
        return CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: inset, ty: inset + 900.0 * scale)
    }

    func paint(
        _ context: GraphicsContext,
        transform: CGAffineTransform,
        active: Int,
        progress: CGFloat,
        appearance: HanziDiagramAppearance = .light
    ) {
        let shapes = outlines.map { $0.applying(transform) }
        guard !shapes.isEmpty else { return }
        let current = min(max(active, 0), shapes.count - 1)

        let ghostColor: Color
        let doneColor: Color
        let activeColor: Color
        let activeDotColor: Color
        switch appearance {
        case .light:
            ghostColor = Color(red: 0.882, green: 0.922, blue: 0.890)
            doneColor = Color(red: 0.090, green: 0.231, blue: 0.196)
            activeColor = Color(red: 0.878, green: 0.329, blue: 0.173)
            activeDotColor = Color(red: 0.788, green: 0.259, blue: 0.114)
        case .darkImmersive:
            ghostColor = Color.white.opacity(0.13)
            doneColor = Color(red: 0.90, green: 0.90, blue: 0.88).opacity(0.88)
            activeColor = Color(red: 0.64, green: 0.84, blue: 0.76)
            activeDotColor = Color(red: 0.76, green: 0.91, blue: 0.85)
        }

        for shape in shapes { context.fill(shape, with: .color(ghostColor)) }
        for shape in shapes.prefix(current) { context.fill(shape, with: .color(doneColor)) }

        if medians.indices.contains(current), !medians[current].isEmpty, progress < 0.999 {
            let segment = medians[current].applying(transform).trimmedPath(from: 0, to: max(0.003, progress))
            var clipped = context
            clipped.clip(to: shapes[current])
            clipped.stroke(
                segment,
                with: .color(activeColor),
                style: StrokeStyle(lineWidth: 165 * transform.a, lineCap: .round, lineJoin: .round)
            )
            if let tip = segment.currentPoint {
                let radius = 39 * transform.a
                context.fill(
                    Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: 2 * radius, height: 2 * radius)),
                    with: .color(activeColor.opacity(0.25))
                )
                let dot = radius * 0.48
                context.fill(
                    Path(ellipseIn: CGRect(x: tip.x - dot, y: tip.y - dot, width: 2 * dot, height: 2 * dot)),
                    with: .color(activeDotColor)
                )
            }
        } else {
            context.fill(shapes[current], with: .color(activeColor))
        }
    }
}

enum HanziStrokePathParser {
    private static let lexer = try? NSRegularExpression(pattern: "[A-Za-z]|-?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)")

    static func parse(_ string: String) -> Path {
        guard let lexer else { return Path() }
        let input = string as NSString
        let fields = lexer.matches(in: string, range: NSRange(location: 0, length: input.length))
            .map { input.substring(with: $0.range) }
        var path = Path()
        var cursor = 0
        var command = "M"
        while cursor < fields.count {
            if fields[cursor].first?.isLetter == true {
                command = fields[cursor]
                cursor += 1
            }
            let count = ["M": 2, "L": 2, "Q": 4, "C": 6, "Z": 0][command.uppercased()]
            guard let count, cursor + count <= fields.count else { break }
            if count == 0 {
                path.closeSubpath()
                if cursor < fields.count && fields[cursor].first?.isLetter != true { break }
                continue
            }
            let values = fields[cursor..<(cursor + count)].compactMap { Double($0) }
            guard values.count == count else { break }
            func pt(_ idx: Int) -> CGPoint { CGPoint(x: values[idx], y: values[idx + 1]) }
            switch command.uppercased() {
            case "M":
                path.move(to: pt(0))
                command = "L"
            case "L":
                path.addLine(to: pt(0))
            case "Q":
                path.addQuadCurve(to: pt(2), control: pt(0))
            case "C":
                path.addCurve(to: pt(4), control1: pt(0), control2: pt(2))
            default:
                return path
            }
            cursor += count
        }
        return path
    }
}

// MARK: - Reusable Hanzi Visual Teaching Engine (Structure, Radical & Main-Stroke Analysis + Layered Renderer)

enum HanziGridKind: String, Codable, Equatable, Sendable {
    case mi
    case tian
    case box
}

enum HanziStructureKind: String, Codable, Equatable, Sendable {
    case leftRight
    case topBottom
    case semiEnclosed
    case fullEnclosed
    case singleBody

    var displayName: String {
        switch self {
        case .leftRight: return "左右结构"
        case .topBottom: return "上下结构"
        case .semiEnclosed: return "半包围结构"
        case .fullEnclosed: return "全包围结构"
        case .singleBody: return "独体结构"
        }
    }

    static func parse(_ raw: String) -> HanziStructureKind {
        if raw.contains("左右") || raw.contains("左中右") { return .leftRight }
        if raw.contains("上下") || raw.contains("上中下") { return .topBottom }
        if raw.contains("全包围") { return .fullEnclosed }
        if raw.contains("半包围") { return .semiEnclosed }
        return .singleBody
    }
}

struct HanziVisualComponent: Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Equatable, Sendable {
        case radical
        case secondary
    }

    let id: String
    let label: String
    let strokeIndices: Set<Int>
    let normalizedBounds: CGRect
    let role: Role
}

struct HanziGuideLine: Identifiable, Equatable, Sendable {
    enum Role: String, Codable, Equatable, Sendable {
        case splitRatio
        case centerAxis
        case baseline
    }

    let id: String
    let from: CGPoint
    let to: CGPoint
    let role: Role
    let label: String?
}

struct HanziStructureAnalysis: Equatable, Sendable {
    let char: String
    let radical: String
    let structureKind: HanziStructureKind
    let structureLabel: String
    let components: [HanziVisualComponent]
    let mainStrokeIndex: Int?
    let splitRatio: CGFloat?
    let ratioBadges: [String]
    let teachingTip: String
    let occupancyBounds: CGRect
    let guideLines: [HanziGuideLine]

    var radicalStrokeIndices: Set<Int> {
        components.first(where: { $0.role == .radical })?.strokeIndices ?? []
    }

    var conciseProportionLabel: String {
        switch structureKind {
        case .leftRight:
            if let r = splitRatio {
                return r < 0.44 ? "左窄右宽" : (r > 0.56 ? "左宽右窄" : "左右均等")
            }
            return "左右结构"
        case .topBottom:
            if let r = splitRatio {
                return r < 0.44 ? "上窄下宽" : (r > 0.56 ? "上宽下窄" : "上下均等")
            }
            return "上下结构"
        case .fullEnclosed:
            return "全包围 · 居中占格"
        case .semiEnclosed:
            return "半包围 · 外包舒展"
        case .singleBody:
            return "独体字 · 重心居中"
        }
    }
}

enum HanziVisualEngine {
    /// Common radical stroke counts when the radical glyph itself is a variant form not directly indexed.
    private static let fallbackRadicalStrokes: [String: Int] = [
        "氵": 3, "扌": 3, "忄": 3, "讠": 2, "钅": 5, "饣": 3, "纟": 3,
        "辶": 3, "廴": 2, "阝": 2, "艹": 3, "宀": 3, "广": 3, "厂": 2,
        "疒": 5, "囗": 3, "门": 3, "⺮": 6, "竹": 6, "灬": 4, "犭": 3,
        "礻": 4, "衤": 5, "牜": 4, "刂": 2, "力": 2, "寸": 3, "彡": 3,
        "卩": 2, "斤": 4, "戈": 4, "攵": 4, "欠": 4, "页": 6, "鸟": 5,
        "木": 4, "土": 3, "火": 4, "日": 4, "月": 4, "目": 5, "口": 3,
        "女": 3, "心": 4, "人": 2, "亻": 2, "彳": 3, "禾": 5, "米": 6,
        "虫": 6, "石": 5, "王": 4, "玉": 5, "田": 5, "足": 7, "贝": 4,
        "车": 4, "马": 3, "雨": 8, "风": 4, "尸": 3, "户": 4, "走": 7,
        "山": 3, "巾": 3, "弓": 3, "子": 3, "又": 2, "夕": 3, "大": 3,
    ]

    private static let suffixSemiEnclosedRadicals: Set<String> = ["辶", "廴", "走", "毛", "鬼"]

    static func analyze(_ glyph: HanziRenderedGlyph) -> HanziStructureAnalysis {
        let data = glyph.data
        let n = glyph.outlines.count
        let kind = HanziStructureKind.parse(data.structure)
        let structureLabel = data.structure.isEmpty ? kind.displayName : data.structure

        guard n > 0 else {
            return HanziStructureAnalysis(
                char: data.char,
                radical: data.radical,
                structureKind: kind,
                structureLabel: structureLabel,
                components: [],
                mainStrokeIndex: nil,
                splitRatio: nil,
                ratioBadges: [],
                teachingTip: "按规范笔顺书写，保持字形端正。",
                occupancyBounds: CGRect(x: 0.15, y: 0.15, width: 0.7, height: 0.7),
                guideLines: []
            )
        }

        // Convert each stroke outline's bounding box into normalized 0...1 top-left coordinates.
        let strokeBoxes: [CGRect] = glyph.outlines.map { outline in
            let raw = outline.boundingRect
            guard !raw.isNull, !raw.isEmpty else { return CGRect(x: 0.5, y: 0.5, width: 0.01, height: 0.01) }
            let minX = max(0, min(1, raw.minX / 1024.0))
            let maxX = max(0, min(1, raw.maxX / 1024.0))
            let minY = max(0, min(1, (900.0 - raw.maxY) / 1024.0))
            let maxY = max(0, min(1, (900.0 - raw.minY) / 1024.0))
            return CGRect(x: minX, y: minY, width: max(0.005, maxX - minX), height: max(0.005, maxY - minY))
        }

        let allBox = unionRect(strokeBoxes, indices: Set(0..<n))
        let mainIdx = detectMainStrokeIndex(medians: data.medians, boxes: strokeBoxes)
        let radCount = resolveRadicalStrokeCount(data.radical, totalStrokes: n)

        switch kind {
        case .fullEnclosed:
            if n >= 4 {
                let outerSet: Set<Int> = [0, 1, n - 1]
                let innerSet = Set(2..<(n - 1))
                let outerBox = unionRect(strokeBoxes, indices: outerSet)
                let innerBox = unionRect(strokeBoxes, indices: innerSet)
                let comps = [
                    HanziVisualComponent(id: "outer", label: data.radical.isEmpty ? "外框" : "外框「\(data.radical)」", strokeIndices: outerSet, normalizedBounds: outerBox, role: .radical),
                    HanziVisualComponent(id: "inner", label: "内部部件", strokeIndices: innerSet, normalizedBounds: innerBox, role: .secondary),
                ]
                let guides = [
                    HanziGuideLine(id: "axis", from: CGPoint(x: 0.5, y: 0.08), to: CGPoint(x: 0.5, y: 0.92), role: .centerAxis, label: "重心居中"),
                ]
                return HanziStructureAnalysis(
                    char: data.char, radical: data.radical, structureKind: kind, structureLabel: structureLabel,
                    components: comps, mainStrokeIndex: mainIdx, splitRatio: nil,
                    ratioBadges: ["外框方正", "先里后封口"],
                    teachingTip: "全包围结构：外框「\(data.radical)」方正稳重，内部居中写饱满，最后一笔封口。",
                    occupancyBounds: allBox, guideLines: guides
                )
            }

        case .leftRight:
            if let split = bestAxisSplit(boxes: strokeBoxes, radicalCount: radCount, horizontal: true) {
                let leftBox = unionRect(strokeBoxes, indices: split.first)
                let rightBox = unionRect(strokeBoxes, indices: split.second)
                let totalSpan = max(0.01, allBox.width)
                let splitX = max(0.22, min(0.78, (leftBox.maxX + rightBox.minX) * 0.5))
                let leftPct = Int(((splitX - allBox.minX) / totalSpan * 100).rounded())
                let clampedLeft = max(20, min(80, leftPct))
                let clampedRight = 100 - clampedLeft
                let radOnFirst = split.radicalIsFirst
                let radLabel = data.radical.isEmpty ? (radOnFirst ? "左部" : "右部") : "部首「\(data.radical)」"
                let comps = [
                    HanziVisualComponent(
                        id: radOnFirst ? "radical" : "left",
                        label: radOnFirst ? radLabel : "左部",
                        strokeIndices: split.first,
                        normalizedBounds: leftBox,
                        role: radOnFirst ? .radical : .secondary
                    ),
                    HanziVisualComponent(
                        id: radOnFirst ? "right" : "radical",
                        label: radOnFirst ? "右部" : radLabel,
                        strokeIndices: split.second,
                        normalizedBounds: rightBox,
                        role: radOnFirst ? .secondary : .radical
                    ),
                ]
                let guides = [
                    HanziGuideLine(
                        id: "split-v",
                        from: CGPoint(x: splitX, y: 0.05),
                        to: CGPoint(x: splitX, y: 0.95),
                        role: .splitRatio,
                        label: nil
                    ),
                ]
                let balanceDesc: String
                if clampedLeft <= 42 {
                    balanceDesc = "左窄右宽（约 \(clampedLeft)% : \(clampedRight)%），左边收窄避让，右边舒展。"
                } else if clampedLeft >= 58 {
                    balanceDesc = "左宽右窄（约 \(clampedLeft)% : \(clampedRight)%），左边写饱满，右边紧凑呼应。"
                } else {
                    balanceDesc = "左右大致均等（约 \(clampedLeft)% : \(clampedRight)%），两边紧凑居中不散开。"
                }
                return HanziStructureAnalysis(
                    char: data.char, radical: data.radical, structureKind: kind, structureLabel: structureLabel,
                    components: comps, mainStrokeIndex: mainIdx, splitRatio: splitX,
                    ratioBadges: ["左约 \(clampedLeft)%", "右约 \(clampedRight)%"],
                    teachingTip: "\(structureLabel)：\(balanceDesc)",
                    occupancyBounds: allBox, guideLines: guides
                )
            }

        case .topBottom:
            if let split = bestAxisSplit(boxes: strokeBoxes, radicalCount: radCount, horizontal: false) {
                let topBox = unionRect(strokeBoxes, indices: split.first)
                let bottomBox = unionRect(strokeBoxes, indices: split.second)
                let totalSpan = max(0.01, allBox.height)
                let splitY = max(0.22, min(0.78, (topBox.maxY + bottomBox.minY) * 0.5))
                let topPct = Int(((splitY - allBox.minY) / totalSpan * 100).rounded())
                let clampedTop = max(20, min(80, topPct))
                let clampedBottom = 100 - clampedTop
                let radOnFirst = split.radicalIsFirst
                let radLabel = data.radical.isEmpty ? (radOnFirst ? "上部" : "下部") : "部首「\(data.radical)」"
                let comps = [
                    HanziVisualComponent(
                        id: radOnFirst ? "radical" : "top",
                        label: radOnFirst ? radLabel : "上部",
                        strokeIndices: split.first,
                        normalizedBounds: topBox,
                        role: radOnFirst ? .radical : .secondary
                    ),
                    HanziVisualComponent(
                        id: radOnFirst ? "bottom" : "radical",
                        label: radOnFirst ? "下部" : radLabel,
                        strokeIndices: split.second,
                        normalizedBounds: bottomBox,
                        role: radOnFirst ? .secondary : .radical
                    ),
                ]
                let guides = [
                    HanziGuideLine(
                        id: "split-h",
                        from: CGPoint(x: 0.05, y: splitY),
                        to: CGPoint(x: 0.95, y: splitY),
                        role: .splitRatio,
                        label: nil
                    ),
                ]
                let balanceDesc: String
                if clampedTop <= 42 {
                    balanceDesc = "上扁下稳（约 \(clampedTop)% : \(clampedBottom)%），上面紧凑收拢，下面稳稳托住。"
                } else if clampedTop >= 58 {
                    balanceDesc = "上宽下收（约 \(clampedTop)% : \(clampedBottom)%），上面写舒展，下面重心压住竖中线。"
                } else {
                    balanceDesc = "上下均称（约 \(clampedTop)% : \(clampedBottom)%），上下重心对齐竖中线。"
                }
                return HanziStructureAnalysis(
                    char: data.char, radical: data.radical, structureKind: kind, structureLabel: structureLabel,
                    components: comps, mainStrokeIndex: mainIdx, splitRatio: splitY,
                    ratioBadges: ["上约 \(clampedTop)%", "下约 \(clampedBottom)%"],
                    teachingTip: "\(structureLabel)：\(balanceDesc)",
                    occupancyBounds: allBox, guideLines: guides
                )
            }

        case .semiEnclosed:
            if let k = radCount, k > 0, k < n {
                let prefixSet = Set(0..<k)
                let suffixSet = Set((n - k)..<n)
                let useSuffix: Bool
                if suffixSemiEnclosedRadicals.contains(data.radical) {
                    useSuffix = true
                } else {
                    let preArea = rectArea(unionRect(strokeBoxes, indices: prefixSet))
                    let sufArea = rectArea(unionRect(strokeBoxes, indices: suffixSet))
                    let preRestArea = rectArea(unionRect(strokeBoxes, indices: Set(k..<n)))
                    let sufRestArea = rectArea(unionRect(strokeBoxes, indices: Set(0..<(n - k))))
                    useSuffix = (sufArea / max(0.001, sufRestArea)) > (preArea / max(0.001, preRestArea)) * 1.15
                }
                let radSet = useSuffix ? suffixSet : prefixSet
                let innerSet = Set(0..<n).subtracting(radSet)
                let radBox = unionRect(strokeBoxes, indices: radSet)
                let innerBox = unionRect(strokeBoxes, indices: innerSet)
                let radTitle = data.radical.isEmpty ? "包围部首" : "外包「\(data.radical)」"
                let comps = [
                    HanziVisualComponent(id: "radical", label: radTitle, strokeIndices: radSet, normalizedBounds: radBox, role: .radical),
                    HanziVisualComponent(id: "inner", label: "被包部件", strokeIndices: innerSet, normalizedBounds: innerBox, role: .secondary),
                ]
                let guides = [
                    HanziGuideLine(id: "axis", from: CGPoint(x: 0.5, y: 0.08), to: CGPoint(x: 0.5, y: 0.92), role: .centerAxis, label: nil),
                ]
                let orderHint = useSuffix ? "先写里面再写「\(data.radical)」托底" : "「\(data.radical)」舒展开包住里面"
                return HanziStructureAnalysis(
                    char: data.char, radical: data.radical, structureKind: kind, structureLabel: structureLabel,
                    components: comps, mainStrokeIndex: mainIdx, splitRatio: nil,
                    ratioBadges: [radTitle, "半包围"],
                    teachingTip: "半包围结构：\(orderHint)，内部部件不偏不挤。",
                    occupancyBounds: allBox, guideLines: guides
                )
            }

        case .singleBody:
            break
        }

        // Fallback / singleBody: unified body + center axis + main stroke
        let allSet = Set(0..<n)
        let comps = [
            HanziVisualComponent(id: "body", label: "独体字形", strokeIndices: allSet, normalizedBounds: allBox, role: .secondary),
        ]
        let guides = [
            HanziGuideLine(id: "axis", from: CGPoint(x: 0.5, y: 0.06), to: CGPoint(x: 0.5, y: 0.94), role: .centerAxis, label: nil),
        ]
        let occPct = Int((max(allBox.width, allBox.height) * 100).rounded())
        return HanziStructureAnalysis(
            char: data.char, radical: data.radical, structureKind: .singleBody, structureLabel: structureLabel,
            components: comps, mainStrokeIndex: mainIdx, splitRatio: nil,
            ratioBadges: ["重心压竖中线", "占格约 \(min(95, max(50, occPct)))%"],
            teachingTip: "独体字：找准重心压在竖中线上，把最长的主笔写舒展撑起整字。",
            occupancyBounds: allBox, guideLines: guides
        )
    }

    private struct AxisSplitResult {
        let first: Set<Int>
        let second: Set<Int>
        let radicalIsFirst: Bool
    }

    private static func bestAxisSplit(boxes: [CGRect], radicalCount: Int?, horizontal: Bool) -> AxisSplitResult? {
        let n = boxes.count
        guard n >= 2 else { return nil }

        func scoreSplit(first: Set<Int>, second: Set<Int>, overlapWeight: CGFloat) -> CGFloat {
            let a = unionRect(boxes, indices: first)
            let b = unionRect(boxes, indices: second)
            if horizontal {
                let centerDelta = b.midX - a.midX
                let overlap = max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX))
                let gap = max(0, b.minX - a.maxX)
                return centerDelta + gap * 1.4 - overlap * overlapWeight
            } else {
                let centerDelta = b.midY - a.midY
                let overlap = max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
                let gap = max(0, b.minY - a.maxY)
                return centerDelta + gap * 1.4 - overlap * overlapWeight
            }
        }

        // First try exact radical stroke count at prefix vs suffix (tolerant of calligraphy 穿插避让 overlap).
        if let k = radicalCount, k > 0, k < n {
            let preFirst = Set(0..<k)
            let preSecond = Set(k..<n)
            let sufFirst = Set(0..<(n - k))
            let sufSecond = Set((n - k)..<n)
            let preScore = scoreSplit(first: preFirst, second: preSecond, overlapWeight: 0.25)
            let sufScore = scoreSplit(first: sufFirst, second: sufSecond, overlapWeight: 0.25)
            if preScore >= sufScore && preScore > 0.04 {
                return AxisSplitResult(first: preFirst, second: preSecond, radicalIsFirst: true)
            }
            if sufScore > preScore && sufScore > 0.04 {
                return AxisSplitResult(first: sufFirst, second: sufSecond, radicalIsFirst: false)
            }
        }

        // Otherwise scan all contiguous stroke splits to find the cleanest spatial division.
        var best: (k: Int, score: CGFloat)?
        for k in 1..<n {
            let sc = scoreSplit(first: Set(0..<k), second: Set(k..<n), overlapWeight: 1.6)
            if best == nil || sc > best!.score {
                best = (k, sc)
            }
        }
        guard let best, best.score > 0.10 else { return nil }
        return AxisSplitResult(first: Set(0..<best.k), second: Set(best.k..<n), radicalIsFirst: true)
    }

    private static func resolveRadicalStrokeCount(_ radical: String, totalStrokes: Int) -> Int? {
        guard !radical.isEmpty else { return nil }
        if let mapped = fallbackRadicalStrokes[radical], mapped < totalStrokes {
            return mapped
        }
        if let radData = HanziStrokeDatabase.shared.getCharData(radical), radData.strokeCount > 0, radData.strokeCount < totalStrokes {
            return radData.strokeCount
        }
        return nil
    }

    private static func detectMainStrokeIndex(medians: [[[Double]]], boxes: [CGRect]) -> Int? {
        guard !boxes.isEmpty else { return nil }
        var bestIdx = 0
        var bestLen: CGFloat = -1
        for i in boxes.indices {
            var length: CGFloat = 0
            if medians.indices.contains(i), medians[i].count >= 2 {
                let pts = medians[i]
                for j in 1..<pts.count where pts[j - 1].count >= 2 && pts[j].count >= 2 {
                    let dx = CGFloat(pts[j][0] - pts[j - 1][0]) / 1024.0
                    let dy = CGFloat(pts[j][1] - pts[j - 1][1]) / 1024.0
                    length += hypot(dx, dy)
                }
            } else {
                length = hypot(boxes[i].width, boxes[i].height)
            }
            if length > bestLen {
                bestLen = length
                bestIdx = i
            }
        }
        return bestIdx
    }

    private static func unionRect(_ boxes: [CGRect], indices: Set<Int>) -> CGRect {
        var result: CGRect = .null
        for idx in indices where boxes.indices.contains(idx) {
            result = result.isNull ? boxes[idx] : result.union(boxes[idx])
        }
        return result.isNull ? CGRect(x: 0.15, y: 0.15, width: 0.7, height: 0.7) : result
    }

    private static func rectArea(_ r: CGRect) -> CGFloat {
        max(0, r.width) * max(0, r.height)
    }
}

extension HanziRenderedGlyph {
    /// Layered vector renderer for structure breakdown: colors radical strokes & secondary strokes cleanly without clip-path artifacts.
    func paintStructure(
        _ context: GraphicsContext,
        side: CGFloat,
        inset: CGFloat,
        analysis: HanziStructureAnalysis,
        showRegions: Bool = true,
        showGuides: Bool = true,
        highlightMainStroke: Bool = false,
        appearance: HanziDiagramAppearance = .light
    ) {
        let contentSide = side - inset * 2
        let transform = Self.transform(side: side, inset: inset)
        let shapes = outlines.map { $0.applying(transform) }
        guard !shapes.isEmpty else { return }

        let radicalColor: Color
        let secondaryColor: Color
        let radicalRegionFill: Color
        let secondaryRegionFill: Color
        let mainStrokeColor: Color
        let splitGuideColor: Color
        let axisGuideColor: Color
        switch appearance {
        case .light:
            radicalColor = Color(red: 0.184, green: 0.569, blue: 0.424)   // Emerald green for radical / outer component
            secondaryColor = Color(red: 0.090, green: 0.231, blue: 0.196) // Deep ink for remaining strokes
            radicalRegionFill = radicalColor.opacity(0.11)
            secondaryRegionFill = Color(red: 0.345, green: 0.510, blue: 0.698).opacity(0.09)
            mainStrokeColor = Color(red: 0.878, green: 0.329, blue: 0.173) // Warm coral for main stroke
            splitGuideColor = radicalColor.opacity(0.85)
            axisGuideColor = mainStrokeColor.opacity(0.65)
        case .darkImmersive:
            radicalColor = Color(red: 0.64, green: 0.84, blue: 0.76)
            secondaryColor = Color(red: 0.90, green: 0.90, blue: 0.88).opacity(0.88)
            radicalRegionFill = radicalColor.opacity(0.08)
            secondaryRegionFill = Color.white.opacity(0.04)
            mainStrokeColor = Color(red: 0.90, green: 0.64, blue: 0.52)
            splitGuideColor = Color(red: 0.64, green: 0.84, blue: 0.76).opacity(0.50)
            axisGuideColor = Color.white.opacity(0.24)
        }

        // Layer 1: Component region tint overlays
        if showRegions {
            let pad = contentSide * 0.025
            for comp in analysis.components {
                let rawRect = CGRect(
                    x: inset + comp.normalizedBounds.minX * contentSide - pad,
                    y: inset + comp.normalizedBounds.minY * contentSide - pad,
                    width: comp.normalizedBounds.width * contentSide + pad * 2,
                    height: comp.normalizedBounds.height * contentSide + pad * 2
                )
                let clamped = rawRect.intersection(CGRect(x: inset * 0.6, y: inset * 0.6, width: side - inset * 1.2, height: side - inset * 1.2))
                guard !clamped.isNull, clamped.width > 1, clamped.height > 1 else { continue }
                let cornerRadius = min(max(4, side * 0.025), min(clamped.width, clamped.height) * 0.45)
                let regionPath = Path(roundedRect: clamped, cornerRadius: cornerRadius)
                let fillTint = comp.role == .radical ? radicalRegionFill : secondaryRegionFill
                context.fill(regionPath, with: .color(fillTint))
            }
        }

        // Layer 2: True per-stroke vector glyph coloring (zero clip-path chopping)
        let radicalIndices = analysis.radicalStrokeIndices
        for (idx, shape) in shapes.enumerated() {
            let color: Color
            if highlightMainStroke, analysis.mainStrokeIndex == idx {
                color = mainStrokeColor
            } else if radicalIndices.contains(idx) {
                color = radicalColor
            } else {
                color = secondaryColor
            }
            context.fill(shape, with: .color(color))
        }

        // Layer 3: Structural guide lines (split ratio line or vertical center axis)
        if showGuides {
            for guide in analysis.guideLines {
                let p1 = CGPoint(x: inset + guide.from.x * contentSide, y: inset + guide.from.y * contentSide)
                let p2 = CGPoint(x: inset + guide.to.x * contentSide, y: inset + guide.to.y * contentSide)
                let line = Path { p in
                    p.move(to: p1)
                    p.addLine(to: p2)
                }
                let color = guide.role == .splitRatio ? splitGuideColor : axisGuideColor
                context.stroke(
                    line,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: max(1.6, side * 0.0055), lineCap: .round, dash: [side * 0.02, side * 0.014])
                )
            }
        }
    }
}

/// Reusable, multi-mode Hanzi visual diagram canvas (shared across 问生字, 小芽语文写字评价, and Generative UI cards).
struct HanziVisualDiagramView: View {
    enum Mode: Equatable {
        case strokeOrder(step: Int, progress: CGFloat)
        case structure(analysis: HanziStructureAnalysis, showRegions: Bool = true, showGuides: Bool = true, highlightMainStroke: Bool = false)
    }

    var glyph: HanziRenderedGlyph?
    var gridKind: HanziGridKind = .mi
    var mode: Mode = .strokeOrder(step: 0, progress: 1)
    var appearance: HanziDiagramAppearance = .light

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            guard side > 4 else { return }
            let inset = side * 0.03
            let far = side - inset
            let center = side * 0.5
            let outline = Path(roundedRect: CGRect(x: 1, y: 1, width: side - 2, height: side - 2), cornerRadius: side * 0.065)

            let matFill: Color
            let guideColor: Color
            let borderColor: Color
            switch appearance {
            case .light:
                matFill = Color(red: 0.992, green: 0.996, blue: 0.984)
                guideColor = Color(red: 0.824, green: 0.890, blue: 0.835)
                borderColor = Color(red: 0.710, green: 0.808, blue: 0.725)
            case .darkImmersive:
                matFill = Color(red: 0.068, green: 0.078, blue: 0.082)
                guideColor = Color.white.opacity(0.085)
                borderColor = Color.white.opacity(0.14)
            }

            context.fill(outline, with: .color(matFill))

            let guides = Path { p in
                if gridKind == .mi || gridKind == .tian {
                    p.move(to: CGPoint(x: inset, y: center)); p.addLine(to: CGPoint(x: far, y: center))
                    p.move(to: CGPoint(x: center, y: inset)); p.addLine(to: CGPoint(x: center, y: far))
                }
                if gridKind == .mi {
                    p.move(to: CGPoint(x: inset, y: inset)); p.addLine(to: CGPoint(x: far, y: far))
                    p.move(to: CGPoint(x: far, y: inset)); p.addLine(to: CGPoint(x: inset, y: far))
                }
            }
            if !guides.isEmpty {
                context.stroke(
                    guides,
                    with: .color(guideColor),
                    style: StrokeStyle(lineWidth: max(1, side * 0.0045), dash: [side * 0.022, side * 0.018])
                )
            }
            context.stroke(
                outline,
                with: .color(borderColor),
                lineWidth: max(1.4, side * 0.006)
            )

            guard let glyph else { return }
            switch mode {
            case let .strokeOrder(step, progress):
                glyph.paint(
                    context,
                    transform: HanziRenderedGlyph.transform(side: side, inset: side * 0.08),
                    active: step,
                    progress: progress,
                    appearance: appearance
                )
            case let .structure(analysis, showRegions, showGuides, highlightMainStroke):
                glyph.paintStructure(
                    context,
                    side: side,
                    inset: side * 0.08,
                    analysis: analysis,
                    showRegions: showRegions,
                    showGuides: showGuides,
                    highlightMainStroke: highlightMainStroke,
                    appearance: appearance
                )
            }
        }
    }
}
