import Foundation

// MARK: - 9 Specialized & Quick Training Modes (Aligned with macOS Sidebar)

public enum EnglishTrainingGroup: String, Codable, Sendable, CaseIterable {
    case quick
    case specialized

    public var title: String {
        switch self {
        case .quick: return "快速训练"
        case .specialized: return "专项训练"
        }
    }
}

public enum EnglishTrainingKind: String, Codable, Sendable, CaseIterable, Identifiable {
    // 快速训练 (2)
    case selfCheck = "train_self_check"
    case speedListen = "train_speed_listen"

    // 专项训练 (8)
    case enToZh = "train_en_to_zh"
    case zhToEn = "train_zh_to_en"
    case listenToZh = "train_listen_to_zh"
    case listenToEn = "train_listen_to_en"
    case spellFull = "train_spell_full"
    case spellChunks = "train_spell_chunks"
    case spellCloze = "train_spell_cloze"
    case speakCloze = "train_speak_cloze"

    public var id: String { rawValue }

    public var group: EnglishTrainingGroup {
        switch self {
        case .selfCheck, .speedListen:
            return .quick
        case .enToZh, .zhToEn, .listenToZh, .listenToEn, .spellFull, .spellChunks, .spellCloze, .speakCloze:
            return .specialized
        }
    }

    public static var quickKinds: [EnglishTrainingKind] {
        allCases.filter { $0.group == .quick }
    }

    public static var specializedKinds: [EnglishTrainingKind] {
        allCases.filter { $0.group == .specialized }
    }

    public var title: String {
        switch self {
        case .selfCheck: return "单词自检"
        case .speedListen: return "单词速听"
        case .enToZh: return "英文选义"
        case .zhToEn: return "中文选词"
        case .listenToZh: return "听音选义"
        case .listenToEn: return "听音选词"
        case .spellFull: return "单词拼写"
        case .spellChunks: return "组合拼写"
        case .spellCloze: return "填空拼写"
        case .speakCloze: return "读词填空"
        }
    }

    public var dimensionLabel: String {
        switch self {
        case .selfCheck: return "快速筛词"
        case .speedListen: return "磨耳连播"
        case .enToZh: return "阅读"
        case .zhToEn: return "阅读"
        case .listenToZh: return "听力"
        case .listenToEn: return "听力"
        case .spellFull: return "写作"
        case .spellChunks: return "写作"
        case .spellCloze: return "写作"
        case .speakCloze: return "口语"
        }
    }

    public var symbol: String {
        switch self {
        case .selfCheck: return "eye"
        case .speedListen: return "headphones"
        case .enToZh: return "text.book.closed"
        case .zhToEn: return "character.book.closed"
        case .listenToZh: return "ear"
        case .listenToEn: return "ear.and.waveform"
        case .spellFull: return "keyboard"
        case .spellChunks: return "puzzlepiece.extension"
        case .spellCloze: return "square.and.pencil"
        case .speakCloze: return "mic"
        }
    }

    public var subtitle: String {
        switch self {
        case .selfCheck: return "快速过词，一眼分辨认识还是不熟"
        case .speedListen: return "自动连播美音，支持盲听遮挡磨耳朵"
        case .enToZh: return "看英文单词，四选一挑出正确中文释义"
        case .zhToEn: return "看中文释义，四选一挑出正确英文单词"
        case .listenToZh: return "纯听美式发音，四选一听辨中文释义"
        case .listenToEn: return "纯听美式发音，四选一挑出正确英文单词"
        case .spellFull: return "听音看义，用键盘直接盲拼完整单词"
        case .spellChunks: return "把自然拼读音节块像积木一样拼回原词"
        case .spellCloze: return "补全空缺的关键字母，轻松过渡到全拼"
        case .speakCloze: return "按住空格大声读出空缺单词，AI 实时听辨"
        }
    }

    public var keyboardHint: String {
        switch self {
        case .selfCheck:
            return "1 / → 认识  ·  2 / ← 不认识  ·  Space 看释义/下一词  ·  R 重播"
        case .speedListen:
            return "Space 播放/暂停  ·  ← / → 切换  ·  H 盲听遮挡  ·  R 重播  ·  S 标不熟"
        case .enToZh:
            return "1-4 选答案  ·  R 重播美音  ·  Space / Enter 下一题"
        case .zhToEn:
            return "1-4 选答案  ·  R 听正确答案发音  ·  Space / Enter 下一题"
        case .listenToZh, .listenToEn:
            return "1-4 选答案  ·  R 常速重播  ·  S 慢速重播  ·  Space / Enter 下一题"
        case .spellFull:
            return "A-Z 直接拼写  ·  Backspace 删字  ·  Tab 提示一字母  ·  Cmd+R 重播  ·  Enter 提交"
        case .spellChunks:
            return "1-9 选拼块  ·  Backspace 撤回  ·  R 重播美音  ·  Space / Enter 下一题"
        case .spellCloze:
            return "A-Z 顺次填空  ·  Backspace 退格  ·  Tab 提示当前空  ·  Cmd+R 重播  ·  Enter 下一题"
        case .speakCloze:
            return "按住 Space 说话松开识别  ·  R 示范  ·  S 慢速  ·  K 已读准  ·  Enter 下一题"
        }
    }

    public var dailyGoal: Int { 4 }

    public var isTypingMode: Bool {
        self == .spellFull || self == .spellCloze
    }

    public var isSpellingMode: Bool {
        self == .spellFull || self == .spellChunks || self == .spellCloze
    }

    public var isChoiceMode: Bool {
        self == .enToZh || self == .zhToEn || self == .listenToZh || self == .listenToEn
    }

    public func encouragement(stars: Int) -> String {
        switch (self, stars) {
        case (.listenToZh, 3), (.listenToEn, 3), (.speedListen, 3):
            return "顺风耳大通关！听音辨词又快又准"
        case (.spellFull, 3), (.spellCloze, 3):
            return "键盘拼写小能手！字母全都分毫不差"
        case (.spellChunks, 3):
            return "拼读积木大师！音节拆分越来越顺手"
        case (.speakCloze, 3):
            return "口语小达人！发音洪亮又清楚"
        case (_, 3):
            return "全对满分通关！今天状态超级火热"
        case (_, 2):
            return "表现很棒！把刚才卡壳的词再过一遍就完美了"
        default:
            return "完成一轮挑战！点「只练错词」马上就能拿下"
        }
    }
}

// MARK: - Pure Word Model & Question Models

public struct EnglishTrainingPhonicsNote: Equatable, Sendable, Hashable {
    public let part: String
    public let ipa: String
    public let tip: String

    public init(part: String = "", ipa: String = "", tip: String) {
        self.part = part
        self.ipa = ipa
        self.tip = tip
    }
}

public struct EnglishSpeakingGuidance: Equatable, Sendable {
    public let chunks: [String]
    public let ipa: String
    public let phonicsNotes: [EnglishTrainingPhonicsNote]
    public let mouthTips: [String]
    public let structureHint: String
}

public struct EnglishTrainingWordCard: Equatable, Sendable, Identifiable {
    public let id: String
    public let word: String
    public let normalizedWord: String
    public let phoneticUs: String
    public let primaryPos: String
    public let zhSummary: String
    public let chunks: [String]
    public let exampleEn: String
    public let exampleZh: String
    public let tagBook: String
    public let tagUnit: String
    public let status: String
    public let masteryLevel: String
    public let wrongCount: Int
    public let structureHint: String
    public let phonicsNotes: [EnglishTrainingPhonicsNote]

    public var isThreeSkills: Bool {
        masteryLevel == "three_skills"
    }

    public init(
        id: String,
        word: String,
        normalizedWord: String? = nil,
        phoneticUs: String = "",
        primaryPos: String = "",
        zhSummary: String = "",
        chunks: [String] = [],
        exampleEn: String = "",
        exampleZh: String = "",
        tagBook: String = "",
        tagUnit: String = "",
        status: String = "new",
        masteryLevel: String = "four_skills",
        wrongCount: Int = 0,
        structureHint: String = "",
        phonicsNotes: [EnglishTrainingPhonicsNote] = []
    ) {
        self.id = id
        self.word = word
        self.normalizedWord = (normalizedWord ?? word).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.phoneticUs = phoneticUs
        self.primaryPos = primaryPos
        self.zhSummary = zhSummary
        self.chunks = chunks
        self.exampleEn = exampleEn
        self.exampleZh = exampleZh
        self.tagBook = tagBook
        self.tagUnit = tagUnit
        self.status = status
        self.masteryLevel = masteryLevel == "three_skills" ? "three_skills" : "four_skills"
        self.wrongCount = wrongCount
        self.structureHint = structureHint
        self.phonicsNotes = phonicsNotes
    }
}

public struct EnglishTrainingChoiceOption: Equatable, Sendable, Identifiable {
    public let id: String
    public let wordId: String
    public let word: String
    public let pos: String
    public let zh: String
    public let isCorrect: Bool

    public init(id: String, wordId: String, word: String, pos: String, zh: String, isCorrect: Bool) {
        self.id = id
        self.wordId = wordId
        self.word = word
        self.pos = pos
        self.zh = zh
        self.isCorrect = isCorrect
    }
}

public struct EnglishTrainingChoiceQuestion: Equatable, Sendable, Identifiable {
    public let id: String
    public let card: EnglishTrainingWordCard
    public let options: [EnglishTrainingChoiceOption]

    public init(card: EnglishTrainingWordCard, options: [EnglishTrainingChoiceOption]) {
        self.id = card.id
        self.card = card
        self.options = options
    }
}

public struct EnglishChunkTile: Equatable, Sendable, Identifiable {
    public let id: Int
    public let text: String

    public init(id: Int, text: String) {
        self.id = id
        self.text = text
    }
}

public struct EnglishChunkPuzzle: Equatable, Sendable {
    public let targetChunks: [String]
    public let shuffledTiles: [EnglishChunkTile]

    public init(targetChunks: [String], shuffledTiles: [EnglishChunkTile]) {
        self.targetChunks = targetChunks
        self.shuffledTiles = shuffledTiles
    }
}

public struct EnglishClozeSlot: Equatable, Sendable, Identifiable {
    public let id: Int
    public let expected: Character
    public let isBlank: Bool
    public let blankOrder: Int?

    public init(id: Int, expected: Character, isBlank: Bool, blankOrder: Int?) {
        self.id = id
        self.expected = expected
        self.isBlank = isBlank
        self.blankOrder = blankOrder
    }
}

public struct EnglishSpellingEvaluation: Equatable, Sendable {
    public let isExactMatch: Bool
    public let expectedWord: String
    public let typedWord: String
    public let slotMatches: [Bool]

    public init(isExactMatch: Bool, expectedWord: String, typedWord: String, slotMatches: [Bool]) {
        self.isExactMatch = isExactMatch
        self.expectedWord = expectedWord
        self.typedWord = typedWord
        self.slotMatches = slotMatches
    }
}

public struct EnglishSpeakingClozePrompt: Equatable, Sendable {
    public let hasSentenceCloze: Bool
    public let sentenceBefore: String
    public let matchedTargetInSentence: String
    public let sentenceAfter: String
    public let sentenceZh: String

    public init(
        hasSentenceCloze: Bool,
        sentenceBefore: String,
        matchedTargetInSentence: String,
        sentenceAfter: String,
        sentenceZh: String
    ) {
        self.hasSentenceCloze = hasSentenceCloze
        self.sentenceBefore = sentenceBefore
        self.matchedTargetInSentence = matchedTargetInSentence
        self.sentenceAfter = sentenceAfter
        self.sentenceZh = sentenceZh
    }
}

public struct EnglishTrainingRoundSummary: Equatable, Sendable {
    public let kind: EnglishTrainingKind
    public let total: Int
    public let correct: Int
    public let wrong: Int
    public let maxStreak: Int
    public let durationSec: Int
    public let stars: Int
    public let encouragement: String
    public let wrongCards: [EnglishTrainingWordCard]

    public var accuracyPercent: Int {
        guard total > 0 else { return 0 }
        return Int((Double(correct) / Double(total) * 100.0).rounded())
    }
}

// MARK: - Deterministic LCG Helper (for testable shuffling)

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

// MARK: - Pure Training Engine

public enum EnglishTrainingEngine {
    private struct FallbackWord: Sendable {
        let word: String
        let pos: String
        let zh: String
    }

    private static let fallbackDistractors: [FallbackWord] = [
        FallbackWord(word: "apple", pos: "n.", zh: "苹果"),
        FallbackWord(word: "happy", pos: "adj.", zh: "开心的"),
        FallbackWord(word: "window", pos: "n.", zh: "窗户"),
        FallbackWord(word: "listen", pos: "v.", zh: "听"),
        FallbackWord(word: "yellow", pos: "adj.", zh: "黄色的"),
        FallbackWord(word: "friend", pos: "n.", zh: "朋友"),
        FallbackWord(word: "school", pos: "n.", zh: "学校"),
        FallbackWord(word: "garden", pos: "n.", zh: "花园"),
        FallbackWord(word: "morning", pos: "n.", zh: "早晨"),
        FallbackWord(word: "clever", pos: "adj.", zh: "聪明的"),
        FallbackWord(word: "travel", pos: "v.", zh: "旅行"),
        FallbackWord(word: "bright", pos: "adj.", zh: "明亮的"),
    ]

    private static let protectedDigraphs: Set<String> = [
        "ch", "sh", "th", "ph", "wh", "ck", "ng", "qu",
        "ee", "oo", "ea", "ai", "ay", "ou", "ow", "oi", "oy",
        "ar", "er", "ir", "or", "ur",
    ]

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]

    // MARK: 0. Mastery-Level Eligibility Guard (Three-Skills Excluded from Spelling)

    public static func filterCards(
        _ cards: [EnglishTrainingWordCard],
        for kind: EnglishTrainingKind
    ) -> [EnglishTrainingWordCard] {
        guard kind.isSpellingMode else { return cards }
        return cards.filter { !$0.isThreeSkills }
    }

    // MARK: 1. 4-Choice Question Generator

    public static func buildChoiceQuestions(
        targets: [EnglishTrainingWordCard],
        pool: [EnglishTrainingWordCard],
        optionCount: Int = 4,
        seed: UInt64? = nil
    ) -> [EnglishTrainingChoiceQuestion] {
        let desiredCount = max(2, min(6, optionCount))
        var rng = seed.map { SeededGenerator(seed: $0) }

        return targets.enumerated().map { idx, target in
            let targetNorm = target.normalizedWord
            let targetZh = target.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            let targetLen = targetNorm.count

            let candidates = pool.filter { cand in
                cand.id != target.id
                    && cand.normalizedWord != targetNorm
                    && !cand.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && cand.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines) != targetZh
            }.sorted { lhs, rhs in
                let lp = distractorPriority(candidate: lhs, target: target, targetLen: targetLen)
                let rp = distractorPriority(candidate: rhs, target: target, targetLen: targetLen)
                if lp != rp { return lp < rp }
                return lhs.normalizedWord < rhs.normalizedWord
            }

            // Pick from top slice with slight variety so repeated rounds feel fresh
            var picked: [EnglishTrainingChoiceOption] = []
            var seenNorms: Set<String> = [targetNorm]
            var seenZh: Set<String> = [targetZh]

            let topSliceCount = min(candidates.count, max(desiredCount * 3, 10))
            var topSlice = Array(candidates.prefix(topSliceCount))
            if var seeded = rng {
                topSlice.shuffle(using: &seeded)
                rng = seeded
            } else {
                topSlice.shuffle()
            }

            for cand in topSlice + candidates.dropFirst(topSliceCount) {
                if picked.count >= desiredCount - 1 { break }
                let cz = cand.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !seenNorms.contains(cand.normalizedWord), !seenZh.contains(cz) else { continue }
                seenNorms.insert(cand.normalizedWord)
                seenZh.insert(cz)
                picked.append(
                    EnglishTrainingChoiceOption(
                        id: "\(target.id)-opt-\(cand.id)",
                        wordId: cand.id,
                        word: cand.word,
                        pos: cand.primaryPos,
                        zh: cz,
                        isCorrect: false
                    )
                )
            }

            for fb in fallbackDistractors {
                if picked.count >= desiredCount - 1 { break }
                guard !seenNorms.contains(fb.word), !seenZh.contains(fb.zh) else { continue }
                seenNorms.insert(fb.word)
                seenZh.insert(fb.zh)
                picked.append(
                    EnglishTrainingChoiceOption(
                        id: "\(target.id)-fb-\(fb.word)-\(idx)",
                        wordId: "fb_\(fb.word)",
                        word: fb.word,
                        pos: fb.pos,
                        zh: fb.zh,
                        isCorrect: false
                    )
                )
            }

            let correctOption = EnglishTrainingChoiceOption(
                id: "\(target.id)-opt-correct",
                wordId: target.id,
                word: target.word,
                pos: target.primaryPos,
                zh: targetZh.isEmpty ? target.word : targetZh,
                isCorrect: true
            )

            var allOptions = [correctOption] + picked
            if var seeded = rng {
                allOptions.shuffle(using: &seeded)
                rng = seeded
            } else {
                allOptions.shuffle()
            }

            return EnglishTrainingChoiceQuestion(card: target, options: allOptions)
        }
    }

    private static func distractorPriority(
        candidate: EnglishTrainingWordCard,
        target: EnglishTrainingWordCard,
        targetLen: Int
    ) -> (Int, Int) {
        let sameBook = !target.tagBook.isEmpty && candidate.tagBook == target.tagBook
        let sameUnit = sameBook && !target.tagUnit.isEmpty && candidate.tagUnit == target.tagUnit
        let samePos = !target.primaryPos.isEmpty && candidate.primaryPos == target.primaryPos

        let bucket: Int
        if sameUnit && samePos {
            bucket = 0
        } else if sameBook && samePos {
            bucket = 1
        } else if sameBook {
            bucket = 2
        } else if samePos {
            bucket = 3
        } else {
            bucket = 4
        }
        return (bucket, abs(candidate.normalizedWord.count - targetLen))
    }

    // MARK: 2. Chunk Assembly Puzzle (组合拼写)

    public static func buildChunkPuzzle(
        for card: EnglishTrainingWordCard,
        seed: UInt64? = nil
    ) -> EnglishChunkPuzzle {
        let trimmed = card.word.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedChunks = card.chunks
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let targetChunks: [String]
        let joinedCleaned = cleanedChunks.joined()
        if cleanedChunks.count >= 2 && joinedCleaned.caseInsensitiveCompare(trimmed.replacingOccurrences(of: " ", with: "")) == .orderedSame {
            targetChunks = cleanedChunks
        } else if trimmed.contains(" ") {
            let parts = trimmed.split(separator: " ").map(String.init).filter { !$0.isEmpty }
            if parts.count >= 2 {
                targetChunks = parts
            } else {
                targetChunks = smartSplitSingleWord(trimmed)
            }
        } else {
            targetChunks = smartSplitSingleWord(trimmed)
        }

        let orderedTiles = targetChunks.enumerated().map { EnglishChunkTile(id: $0.offset, text: $0.element) }
        var shuffled = orderedTiles
        if shuffled.count >= 2 {
            var rng = seed.map { SeededGenerator(seed: $0) }
            for _ in 0..<6 {
                if var seeded = rng {
                    shuffled.shuffle(using: &seeded)
                    rng = seeded
                } else {
                    shuffled.shuffle()
                }
                if shuffled.map(\.text) != targetChunks {
                    break
                }
            }
            if shuffled.map(\.text) == targetChunks {
                shuffled.swapAt(0, shuffled.count - 1)
            }
        }

        return EnglishChunkPuzzle(targetChunks: targetChunks, shuffledTiles: shuffled)
    }

    public static func smartSplitSingleWord(_ raw: String) -> [String] {
        let chars = Array(raw)
        let n = chars.count
        guard n > 1 else { return raw.isEmpty ? [] : [raw] }
        if n <= 3 {
            return chars.map { String($0) }
        }

        let targetPieceCount: Int
        switch n {
        case 4...5: targetPieceCount = 2
        case 6...8: targetPieceCount = 3
        default: targetPieceCount = min(5, max(3, (n + 2) / 3))
        }

        var pieces: [String] = []
        var cursor = 0
        for pieceIdx in 0..<targetPieceCount {
            let remainingPieces = targetPieceCount - pieceIdx
            if remainingPieces == 1 {
                pieces.append(String(chars[cursor..<n]))
                break
            }
            let remainingChars = n - cursor
            var cut = cursor + max(1, Int((Double(remainingChars) / Double(remainingPieces)).rounded()))
            cut = min(n - (remainingPieces - 1), max(cursor + 1, cut))

            // Avoid cutting inside common phonics digraphs (e.g., sh, ch, th, ea, oo)
            if cut > cursor + 1 && cut < n {
                let pair = String([chars[cut - 1], chars[cut]]).lowercased()
                if protectedDigraphs.contains(pair) {
                    if cut + 1 <= n - (remainingPieces - 1) {
                        cut += 1
                    } else if cut - 1 > cursor {
                        cut -= 1
                    }
                }
            }

            pieces.append(String(chars[cursor..<cut]))
            cursor = cut
        }
        return pieces.filter { !$0.isEmpty }
    }

    // MARK: 3. Cloze Spelling (填空拼写)

    public static func buildClozeSlots(for rawWord: String, seed: UInt64? = nil) -> [EnglishClozeSlot] {
        let trimmed = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        guard !chars.isEmpty else { return [] }

        let letterIndices = chars.indices.filter { chars[$0].isLetter }
        guard !letterIndices.isEmpty else {
            return chars.enumerated().map { EnglishClozeSlot(id: $0.offset, expected: $0.element, isBlank: false, blankOrder: nil) }
        }

        let blankTarget: Int
        switch letterIndices.count {
        case 1...2: blankTarget = 1
        case 3...4: blankTarget = 1
        case 5...6: blankTarget = 2
        case 7...9: blankTarget = 3
        default: blankTarget = min(5, max(3, letterIndices.count / 3))
        }

        // Keep the very first letter visible when word length >= 3 for kid confidence
        let candidateIndices = letterIndices.count >= 3
            ? Array(letterIndices.dropFirst())
            : letterIndices

        let vowelCandidates = candidateIndices.filter { vowels.contains(Character(chars[$0].lowercased())) }
        let consonantCandidates = candidateIndices.filter { !vowels.contains(Character(chars[$0].lowercased())) }

        var rng = SeededGenerator(seed: seed ?? stableHash(trimmed))
        var shuffledVowels = vowelCandidates
        var shuffledConsonants = consonantCandidates
        shuffledVowels.shuffle(using: &rng)
        shuffledConsonants.shuffle(using: &rng)

        // Prioritize vowels first, avoid picking 3 adjacent blanks when alternatives exist
        let orderedPool = shuffledVowels + shuffledConsonants
        var chosen: Set<Int> = []
        for idx in orderedPool {
            if chosen.count >= blankTarget { break }
            let leftBlank = chosen.contains(idx - 1)
            let rightBlank = chosen.contains(idx + 1)
            if leftBlank && rightBlank && orderedPool.count > blankTarget + 1 {
                continue
            }
            chosen.insert(idx)
        }
        for idx in orderedPool where chosen.count < blankTarget {
            chosen.insert(idx)
        }

        var blankCounter = 0
        return chars.enumerated().map { idx, ch in
            if chosen.contains(idx) {
                let order = blankCounter
                blankCounter += 1
                return EnglishClozeSlot(id: idx, expected: ch, isBlank: true, blankOrder: order)
            }
            return EnglishClozeSlot(id: idx, expected: ch, isBlank: false, blankOrder: nil)
        }
    }

    // MARK: 4. Full Spelling Evaluation (单词拼写)

    public static func evaluateSpelling(expected: String, typed: String) -> EnglishSpellingEvaluation {
        let expClean = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let typClean = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let expChars = Array(expClean)
        let typChars = Array(typClean)

        let slotMatches: [Bool] = expChars.enumerated().map { idx, ch in
            guard idx < typChars.count else { return false }
            return String(ch).caseInsensitiveCompare(String(typChars[idx])) == .orderedSame
        }
        let isExact = expClean.caseInsensitiveCompare(typClean) == .orderedSame && !expClean.isEmpty
        return EnglishSpellingEvaluation(
            isExactMatch: isExact,
            expectedWord: expClean,
            typedWord: typClean,
            slotMatches: slotMatches
        )
    }

    // MARK: 5. Speaking Cloze Prompt, Variants, Fuzzy ASR Matcher & Guidance (读词填空)

    private static let ukUsVariantPairs: [(String, String)] = [
        ("jewellery", "jewelry"),
        ("colour", "color"),
        ("favourite", "favorite"),
        ("neighbour", "neighbor"),
        ("humour", "humor"),
        ("flavour", "flavor"),
        ("honour", "honor"),
        ("behaviour", "behavior"),
        ("centre", "center"),
        ("theatre", "theater"),
        ("metre", "meter"),
        ("litre", "liter"),
        ("kilometre", "kilometer"),
        ("traveller", "traveler"),
        ("programme", "program"),
        ("catalogue", "catalog"),
        ("grey", "gray"),
        ("tyre", "tire"),
        ("pyjamas", "pajamas"),
        ("yoghurt", "yogurt"),
        ("maths", "math"),
        ("practise", "practice"),
        ("recognise", "recognize"),
        ("organise", "organize"),
        ("realise", "realize"),
        ("apologise", "apologize"),
        ("mould", "mold"),
        ("harbour", "harbor"),
    ]

    public static func spellingVariants(for word: String) -> [String] {
        let norm = normalizeSpeechText(word)
        guard !norm.isEmpty else { return [] }
        var result: [String] = [norm]
        for (a, b) in ukUsVariantPairs {
            if norm == a && !result.contains(b) {
                result.append(b)
            } else if norm == b && !result.contains(a) {
                result.append(a)
            }
        }
        return result
    }

    public static func buildSpeakingGuidance(for card: EnglishTrainingWordCard) -> EnglishSpeakingGuidance {
        let ipa = card.phoneticUs.trimmingCharacters(in: .whitespacesAndNewlines)
        let chunks = card.chunks.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var tips: [String] = []

        // Concise kid-friendly mouth/vowel cues matched from US/UK IPA
        let ipaPatterns: [(String, String)] = [
            ("aɪ", "双元音 /aɪ/：张口从「啊」滑到「衣」，中间别断开"),
            ("eɪ", "双元音 /eɪ/：嘴角微拉，从「哎」轻滑到「衣」"),
            ("oʊ", "双元音 /oʊ/：嘴唇慢慢收圆，从「欧」收紧"),
            ("aʊ", "双元音 /aʊ/：张大嘴从「啊」滑向圆唇「呜」"),
            ("ɔɪ", "双元音 /ɔɪ/：圆唇「哦」滑向「衣」"),
            ("ʊ", "短元音 /ʊ/：嘴微圆、短促收住（像 book / wood），别拉长"),
            ("uː", "长元音 /uː/：嘴唇嘟圆向前，稍微拖长"),
            ("u:", "长元音 /uː/：嘴唇嘟圆向前，稍微拖长"),
            ("æ", "大口 /æ/：下巴放低、嘴角往两边咧开"),
            ("θ", "咬舌清音 /θ/：舌尖轻抵上下齿间吹气，声带不震"),
            ("ð", "咬舌浊音 /ð/：舌尖轻抵上下齿间，声带震动"),
            ("dʒ", "音 /dʒ/：舌尖抵上齿龈后发「机」，嘴唇微翘"),
            ("ŋ", "后鼻音 /ŋ/：舌根抬起靠软腭，让气流从鼻子走"),
        ]
        for (symbol, tip) in ipaPatterns {
            if ipa.contains(symbol) && tips.count < 2 {
                tips.append(tip)
            }
        }
        if tips.isEmpty && chunks.count > 1 {
            tips.append("先分拍慢读「\(chunks.joined(separator: " · "))」，再连成一个词")
        }
        if tips.isEmpty && !card.word.isEmpty {
            tips.append("先听慢速示范，再放大声音完整读一遍")
        }

        return EnglishSpeakingGuidance(
            chunks: chunks.isEmpty ? [card.word] : chunks,
            ipa: ipa,
            phonicsNotes: card.phonicsNotes,
            mouthTips: tips,
            structureHint: card.structureHint.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    public static func buildSpeakingClozePrompt(for card: EnglishTrainingWordCard) -> EnglishSpeakingClozePrompt {
        let sentence = card.exampleEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = card.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, !target.isEmpty else {
            return EnglishSpeakingClozePrompt(
                hasSentenceCloze: false,
                sentenceBefore: "",
                matchedTargetInSentence: target,
                sentenceAfter: "",
                sentenceZh: card.exampleZh
            )
        }

        let candidates = spellingVariants(for: target)
        let nsSentence = sentence as NSString
        let fullRange = NSRange(location: 0, length: nsSentence.length)
        for candidate in candidates {
            let escaped = NSRegularExpression.escapedPattern(for: candidate)
            // Match exact word or regular inflection (plural/past/ing) on word boundaries
            let pattern = "\\b\(escaped)(?:s|es|ed|d|ing)?\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: sentence, options: [], range: fullRange),
               let swiftRange = Range(match.range, in: sentence) {
                return EnglishSpeakingClozePrompt(
                    hasSentenceCloze: true,
                    sentenceBefore: String(sentence[..<swiftRange.lowerBound]),
                    matchedTargetInSentence: String(sentence[swiftRange]),
                    sentenceAfter: String(sentence[swiftRange.upperBound...]),
                    sentenceZh: card.exampleZh
                )
            }
        }

        return EnglishSpeakingClozePrompt(
            hasSentenceCloze: false,
            sentenceBefore: "",
            matchedTargetInSentence: target,
            sentenceAfter: "",
            sentenceZh: card.exampleZh
        )
    }

    public static func matchesSpokenAnswer(transcript: String, expectedWord: String) -> Bool {
        let normTranscript = normalizeSpeechText(transcript)
        let variants = spellingVariants(for: expectedWord)
        guard !variants.isEmpty, !normTranscript.isEmpty else { return false }

        return variants.contains { normExpected in
            matchesSingleNormalizedExpected(normTranscript: normTranscript, normExpected: normExpected)
        }
    }

    private static func matchesSingleNormalizedExpected(normTranscript: String, normExpected: String) -> Bool {
        if normTranscript == normExpected { return true }
        if normTranscript.contains(normExpected) {
            // Ensure phrase or boundary match for multi-word targets
            let paddedTranscript = " \(normTranscript) "
            if paddedTranscript.contains(" \(normExpected) ") {
                return true
            }
        }

        let expectedTokens = normExpected.split(separator: " ").map(String.init)
        let spokenTokens = normTranscript.split(separator: " ").map(String.init)

        if expectedTokens.count > 1 {
            // Phrase: check contiguous token window with per-token fuzzy match
            if spokenTokens.count >= expectedTokens.count {
                for start in 0...(spokenTokens.count - expectedTokens.count) {
                    let slice = Array(spokenTokens[start..<(start + expectedTokens.count)])
                    let allMatch = zip(slice, expectedTokens).allSatisfy { tokenMatches($0, expected: $1) }
                    if allMatch { return true }
                }
            }
            return false
        }

        let singleExpected = expectedTokens[0]
        return spokenTokens.contains { tokenMatches($0, expected: singleExpected) }
    }

    private static func tokenMatches(_ spoken: String, expected: String) -> Bool {
        if spoken == expected { return true }
        // Accept common inflections (kids often read plural or sentence form)
        let inflections: [String] = [
            expected + "s",
            expected + "es",
            expected + "ed",
            expected + "d",
            expected + "ing",
        ]
        if inflections.contains(spoken) { return true }
        if expected.hasSuffix("y") && expected.count > 2 {
            let stem = String(expected.dropLast())
            if spoken == stem + "ies" || spoken == stem + "ied" { return true }
        }
        if expected.hasSuffix("e") && expected.count > 2 {
            let stem = String(expected.dropLast())
            if spoken == stem + "ing" { return true }
        }
        // Allow edit distance <= 1 for words >= 5 chars (gentle tolerance for young learners' pronunciation)
        if expected.count >= 5 && abs(spoken.count - expected.count) <= 1 {
            return levenshteinDistance(spoken, expected) <= 1
        }
        return false
    }

    public static func normalizeSpeechText(_ text: String) -> String {
        let lower = text.lowercased()
        let cleaned = lower.unicodeScalars.map { scalar -> Character in
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }
        return String(cleaned)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func levenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    min(curr[j - 1] + 1, prev[j - 1] + cost)
                )
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }

    // MARK: 6. Round Summary & Star Rating

    public static func makeSummary(
        kind: EnglishTrainingKind,
        total: Int,
        correct: Int,
        maxStreak: Int,
        durationSec: Int,
        wrongCards: [EnglishTrainingWordCard]
    ) -> EnglishTrainingRoundSummary {
        let safeTotal = max(0, total)
        let safeCorrect = max(0, min(safeTotal, correct))
        let wrong = max(0, safeTotal - safeCorrect)
        let stars: Int
        if safeTotal == 0 {
            stars = 1
        } else if safeCorrect == safeTotal {
            stars = 3
        } else if Double(safeCorrect) / Double(safeTotal) >= 0.75 {
            stars = 2
        } else {
            stars = 1
        }
        return EnglishTrainingRoundSummary(
            kind: kind,
            total: safeTotal,
            correct: safeCorrect,
            wrong: wrong,
            maxStreak: maxStreak,
            durationSec: max(0, durationSec),
            stars: stars,
            encouragement: kind.encouragement(stars: stars),
            wrongCards: wrongCards
        )
    }

    private static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return hash
    }
}
