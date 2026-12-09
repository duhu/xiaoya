import CoreGraphics
import CryptoKit
import Foundation

// MARK: - Multi-Feature Question & Sheet Fingerprinting (Zero External Dependencies)
// Implements three industry-standard deduplication algorithms cleanly in pure Swift:
// 1. Canonical Normalized Text SHA-256 (exact match across punctuation/whitespace/blank jitter)
// 2. 64-bit Charikar SimHash + 2-gram Shingle Jaccard + Numeric Token Jaccard gate (tolerant to re-shoot OCR drift, prevents math template collisions)
// 3. 64-bit Krawetz Perceptual dHash (9x8 grayscale horizontal gradient hash for short-stem diagram questions)

public struct ExamQuestionFingerprint: Equatable, Sendable {
    public let canonicalText: String
    public let canonicalHash: String
    public let textSimHash: UInt64
    public let numericTokens: Set<String>
    public let figureDHashes: [UInt64]

    public var isShortText: Bool {
        canonicalText.count < 16
    }

    public init(
        stem: String,
        options: [String] = [],
        figureImages: [CGImage] = [],
        precomputedFigureDHashes: [UInt64]? = nil
    ) {
        let combined = Self.canonicalize(stem: stem, options: options)
        self.canonicalText = combined
        self.canonicalHash = Self.sha256Hex(combined)
        self.numericTokens = Self.extractNumericTokens(from: combined)
        self.textSimHash = Self.computeSimHash(canonicalText: combined, numericTokens: numericTokens)
        if let precomputedFigureDHashes {
            self.figureDHashes = precomputedFigureDHashes
        } else {
            self.figureDHashes = figureImages.compactMap { Self.computeDHash(for: $0) }
        }
    }

    /// Reconstructs a lightweight fingerprint from persisted SQLite columns + text (fast, no image decoding needed).
    public init(
        stem: String,
        options: [String],
        storedCanonicalHash: String?,
        storedSimHash: UInt64?,
        storedFigureDHashes: [UInt64]
    ) {
        let combined = Self.canonicalize(stem: stem, options: options)
        self.canonicalText = combined
        self.canonicalHash = (storedCanonicalHash?.isEmpty == false) ? storedCanonicalHash! : Self.sha256Hex(combined)
        self.numericTokens = Self.extractNumericTokens(from: combined)
        self.textSimHash = storedSimHash ?? Self.computeSimHash(canonicalText: combined, numericTokens: numericTokens)
        self.figureDHashes = storedFigureDHashes
    }

    // MARK: - Similarity Matching

    public struct MatchResult: Equatable, Sendable {
        public let isMatch: Bool
        public let score: Double
        public let reason: String
    }

    /// Evaluates whether two question fingerprints represent the SAME unique question across re-uploads or camera re-shoots.
    public static func match(_ lhs: ExamQuestionFingerprint, _ rhs: ExamQuestionFingerprint) -> MatchResult {
        // 1. Short-stem / diagram-only questions (< 16 canonical chars, e.g., "看图列式", "观察下面图形画√")
        // Require matching text AND perceptual figure similarity so two different picture questions never collide!
        if lhs.isShortText || rhs.isShortText {
            if !lhs.figureDHashes.isEmpty && !rhs.figureDHashes.isEmpty {
                let figSim = figureListSimilarity(lhs.figureDHashes, rhs.figureDHashes)
                let textSim = bigramJaccard(lhs.canonicalText, rhs.canonicalText)
                if figSim >= 0.84 && (textSim >= 0.65 || (lhs.canonicalText.count <= 6 && rhs.canonicalText.count <= 6)) {
                    return MatchResult(isMatch: true, score: 0.5 * figSim + 0.5 * max(textSim, figSim), reason: "short_text_figure_dhash")
                }
                return MatchResult(isMatch: false, score: figSim * 0.5, reason: "short_text_figure_mismatch")
            }
            // No figures on a very short stem: require exact canonical hash (and >= 6 chars)
            if lhs.canonicalText.count >= 6 && lhs.canonicalHash == rhs.canonicalHash {
                return MatchResult(isMatch: true, score: 1.0, reason: "short_text_exact")
            }
            return MatchResult(isMatch: false, score: 0, reason: "short_text_no_figure")
        }

        // 2. Exact canonical hash match (handles quotes, spaces, ____, punctuation, score annotations, question numbers)
        if lhs.canonicalHash == rhs.canonicalHash {
            // If both carry figures, ensure figures aren't totally contradictory (e.g. same instruction with different diagrams)
            if !lhs.figureDHashes.isEmpty && !rhs.figureDHashes.isEmpty && lhs.canonicalText.count < 28 {
                let figSim = figureListSimilarity(lhs.figureDHashes, rhs.figureDHashes)
                if figSim < 0.72 {
                    return MatchResult(isMatch: false, score: figSim, reason: "same_boilerplate_different_figure")
                }
            }
            return MatchResult(isMatch: true, score: 1.0, reason: "canonical_exact")
        }

        // 3. SimHash candidate filter (fast Hamming distance check)
        let simDist = hammingDistance(lhs.textSimHash, rhs.textSimHash)
        // Allow slightly wider candidate gate when one side had an extra bleed-over line in an older scan
        let maxCandidateDist = 14
        guard simDist <= maxCandidateDist else {
            return MatchResult(isMatch: false, score: 0, reason: "simhash_far")
        }

        // 4. Strong numeric/equation guard: prevents two math problems with the same boilerplate
        // (e.g. "在○里填><= 480÷8 480÷6" vs "在○里填><= 345÷5 354÷5") from ever colliding!
        let jaccard = bigramJaccard(lhs.canonicalText, rhs.canonicalText)
        let containment = bigramContainment(lhs.canonicalText, rhs.canonicalText)
        let lenRatio = Double(min(lhs.canonicalText.count, rhs.canonicalText.count))
            / Double(max(1, max(lhs.canonicalText.count, rhs.canonicalText.count)))
        let minLen = min(lhs.canonicalText.count, rhs.canonicalText.count)

        if lhs.numericTokens.count >= 2 && rhs.numericTokens.count >= 2 {
            let numJaccard = setJaccard(lhs.numericTokens, rhs.numericTokens)
            let numOverlap = setContainment(lhs.numericTokens, rhs.numericTokens)
            let highProseMatch = (jaccard >= 0.84 && minLen >= 24)
            let bleedOverContainment = (containment >= 0.90 && minLen >= 18 && numOverlap >= 0.85)
            let minNumJaccard = highProseMatch ? 0.50 : 0.72
            if numJaccard < minNumJaccard && !(numOverlap >= 0.88 && simDist <= 10) && !bleedOverContainment {
                return MatchResult(isMatch: false, score: numJaccard, reason: "numeric_mismatch")
            }
        } else if (lhs.numericTokens.count >= 3 && rhs.numericTokens.isEmpty)
            || (rhs.numericTokens.count >= 3 && lhs.numericTokens.isEmpty) {
            return MatchResult(isMatch: false, score: 0, reason: "numeric_presence_mismatch")
        }

        // 5. Character 2-gram Shingle Jaccard + asymmetric containment (handles 1–4 char OCR drift or legacy bleed-over tails)
        if jaccard >= 0.80 {
            return MatchResult(isMatch: true, score: jaccard, reason: "simhash_jaccard")
        }
        // Handle legacy scan that had an extra noise/bleed-over tail appended to the exact same core stem
        if containment >= 0.90 && lenRatio >= 0.35 && minLen >= 18 {
            return MatchResult(isMatch: true, score: containment * 0.95, reason: "simhash_containment")
        }
        // If figures strongly match AND text is reasonably close (e.g., OCR wobble on a diagram question)
        if !lhs.figureDHashes.isEmpty && !rhs.figureDHashes.isEmpty {
            let figSim = figureListSimilarity(lhs.figureDHashes, rhs.figureDHashes)
            if figSim >= 0.84 && jaccard >= 0.65 {
                return MatchResult(isMatch: true, score: 0.5 * figSim + 0.5 * jaccard, reason: "text_plus_figure_dhash")
            }
        }

        return MatchResult(isMatch: false, score: jaccard, reason: "below_threshold")
    }

    // MARK: - Canonical Normalization

    /// Normalizes a question's printed text into a noise-free canonical form:
    /// strips leading section/question numbers, score annotations `(共8分)` / `(9分)`,
    /// whitespace, punctuation, quotes, brackets, and `____` blanks; keeps CJK, ASCII alphanumerics, and math operators.
    public static func canonicalize(stem: String, options: [String] = []) -> String {
        var text = ExamVolcMarkClient.prettifyMathText(stem)
        if !options.isEmpty {
            text += " " + options.map { ExamVolcMarkClient.prettifyMathText($0) }.joined(separator: " ")
        }
        // Strip score annotations like "(共 13 分)", "（9分）", "(共8分)"
        text = text.replacingOccurrences(of: #"[（(]\s*共?\s*\d+(?:\.\d+)?\s*分[^）)]*[）)]"#, with: "", options: .regularExpression)
        // Strip leading question/section markers on first line (including OCR comma variants like "1，口算...")
        text = text.replacingOccurrences(of: #"^\s*(?:[一二三四五六七八九十]+[、\.．]|\d{1,3}\s*[\.．、,，\)）:：])\s*"#, with: "", options: .regularExpression)
        // Normalize fullwidth ASCII / operators
        text = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        text = text.lowercased()

        // Keep only CJK characters, letters, digits, and core math operators (+ - × ÷ = < >)
        let allowedOps: Set<Character> = ["+", "-", "×", "÷", "=", "<", ">", "√", "≤", "≥"]
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let ch = Character(scalar)
            if ch.isLetter || ch.isNumber || allowedOps.contains(ch) {
                out.append(ch)
            }
        }
        return out
    }

    // MARK: - 64-bit Charikar SimHash

    public static func computeSimHash(canonicalText: String, numericTokens: Set<String>) -> UInt64 {
        guard !canonicalText.isEmpty else { return 0 }
        var weights = [Int](repeating: 0, count: 64)

        func accumulate(_ token: String, weight: Int) {
            let h = fnv1a64(token)
            for bit in 0..<64 {
                if (h & (UInt64(1) << bit)) != 0 {
                    weights[bit] += weight
                } else {
                    weights[bit] -= weight
                }
            }
        }

        let chars = Array(canonicalText)
        if chars.count < 2 {
            accumulate(canonicalText, weight: 1)
        } else {
            for i in 0..<(chars.count - 1) {
                accumulate(String([chars[i], chars[i + 1]]), weight: 1)
            }
            if chars.count >= 3 {
                for i in 0..<(chars.count - 2) {
                    accumulate(String([chars[i], chars[i + 1], chars[i + 2]]), weight: 1)
                }
            }
        }

        // Up-weight numeric tokens so math questions with distinct numbers separate cleanly in SimHash space
        for num in numericTokens {
            accumulate("NUM:\(num)", weight: 4)
        }

        var fingerprint: UInt64 = 0
        for bit in 0..<64 where weights[bit] >= 0 {
            fingerprint |= (UInt64(1) << bit)
        }
        return fingerprint
    }

    // MARK: - 64-bit Perceptual dHash (9x8 Grayscale Horizontal Gradient Hash)

    public static func computeDHash(for image: CGImage) -> UInt64? {
        let w = 9
        let h = 8
        var gray = [UInt8](repeating: 255, count: w * h)
        guard let space = CGColorSpace(name: CGColorSpace.linearGray) ?? Optional(CGColorSpaceCreateDeviceGray()) else {
            return nil
        }
        let ok = gray.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        var hash: UInt64 = 0
        var bit = 0
        for row in 0..<h {
            let rowOffset = row * w
            for col in 0..<(w - 1) {
                if gray[rowOffset + col] > gray[rowOffset + col + 1] {
                    hash |= (UInt64(1) << bit)
                }
                bit += 1
            }
        }
        return hash
    }

    // MARK: - Low-Level Math & Hash Helpers

    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(_ text: String) -> String {
        sha256Hex(Data(text.utf8))
    }

    public static func encodeUInt64Hex(_ value: UInt64) -> String {
        String(format: "%016llx", value)
    }

    public static func decodeUInt64Hex(_ hex: String?) -> UInt64? {
        guard let hex, !hex.isEmpty else { return nil }
        return UInt64(hex, radix: 16)
    }

    private static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return hash
    }

    private static let numericRegex = try? NSRegularExpression(pattern: #"\d+(?:\.\d+)?"#)

    private static func extractNumericTokens(from text: String) -> Set<String> {
        guard let regex = numericRegex else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        var set: Set<String> = []
        for m in matches {
            if let r = Range(m.range, in: text) {
                set.insert(String(text[r]))
            }
        }
        return set
    }

    private static func bigrams(of text: String) -> Set<String> {
        let chars = Array(text)
        guard chars.count >= 2 else { return text.isEmpty ? [] : [text] }
        var set: Set<String> = []
        set.reserveCapacity(chars.count)
        for i in 0..<(chars.count - 1) {
            set.insert(String([chars[i], chars[i + 1]]))
        }
        return set
    }

    private static func setJaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty && b.isEmpty { return 1.0 }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        return union == 0 ? 0 : Double(inter) / Double(union)
    }

    private static func setContainment(_ a: Set<String>, _ b: Set<String>) -> Double {
        let denom = min(a.count, b.count)
        guard denom > 0 else { return 0 }
        return Double(a.intersection(b).count) / Double(denom)
    }

    private static func bigramJaccard(_ a: String, _ b: String) -> Double {
        setJaccard(bigrams(of: a), bigrams(of: b))
    }

    private static func bigramContainment(_ a: String, _ b: String) -> Double {
        setContainment(bigrams(of: a), bigrams(of: b))
    }

    private static func figureListSimilarity(_ a: [UInt64], _ b: [UInt64]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        // Compare each figure in the smaller list to its best perceptual match in the larger list
        let smaller = a.count <= b.count ? a : b
        let larger = a.count <= b.count ? b : a
        var totalSim: Double = 0
        for h1 in smaller {
            let minDist = larger.map { hammingDistance(h1, $0) }.min() ?? 64
            totalSim += max(0, 1.0 - Double(minDist) / 64.0)
        }
        let countPenalty = Double(smaller.count) / Double(larger.count)
        return (totalSim / Double(smaller.count)) * (0.7 + 0.3 * countPenalty)
    }
}
