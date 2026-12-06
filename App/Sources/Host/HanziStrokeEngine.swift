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

    func paint(_ context: GraphicsContext, transform: CGAffineTransform, active: Int, progress: CGFloat) {
        let shapes = outlines.map { $0.applying(transform) }
        guard !shapes.isEmpty else { return }
        let current = min(max(active, 0), shapes.count - 1)
        let ghostColor = Color(red: 0.882, green: 0.922, blue: 0.890)
        let doneColor = Color(red: 0.090, green: 0.231, blue: 0.196)
        let coral = Color(red: 0.878, green: 0.329, blue: 0.173)
        let coralDeep = Color(red: 0.788, green: 0.259, blue: 0.114)

        for shape in shapes { context.fill(shape, with: .color(ghostColor)) }
        for shape in shapes.prefix(current) { context.fill(shape, with: .color(doneColor)) }

        if medians.indices.contains(current), !medians[current].isEmpty, progress < 0.999 {
            let segment = medians[current].applying(transform).trimmedPath(from: 0, to: max(0.003, progress))
            var clipped = context
            clipped.clip(to: shapes[current])
            clipped.stroke(
                segment,
                with: .color(coral),
                style: StrokeStyle(lineWidth: 165 * transform.a, lineCap: .round, lineJoin: .round)
            )
            if let tip = segment.currentPoint {
                let radius = 39 * transform.a
                context.fill(
                    Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: 2 * radius, height: 2 * radius)),
                    with: .color(coral.opacity(0.25))
                )
                let dot = radius * 0.48
                context.fill(
                    Path(ellipseIn: CGRect(x: tip.x - dot, y: tip.y - dot, width: 2 * dot, height: 2 * dot)),
                    with: .color(coralDeep)
                )
            }
        } else {
            context.fill(shapes[current], with: .color(coral))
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
