import Testing
@testable import XiaoyaCore

@Suite("EnglishTrainingEngine")
struct EnglishTrainingEngineTests {
    private let samplePool: [EnglishTrainingWordCard] = [
        EnglishTrainingWordCard(
            id: "w1", word: "calendar", phoneticUs: "/ˈkælɪndər/", primaryPos: "n.",
            zhSummary: "日历", chunks: ["cal", "en", "dar"],
            exampleEn: "I check the calendar every morning.", exampleZh: "我每天早上看日历。",
            tagBook: "PU5", tagUnit: "U1"
        ),
        EnglishTrainingWordCard(
            id: "w2", word: "adventure", phoneticUs: "/ədˈventʃər/", primaryPos: "n.",
            zhSummary: "冒险", chunks: ["ad", "ven", "ture"],
            exampleEn: "They went on a great adventure.", exampleZh: "他们开启了一场大冒险。",
            tagBook: "PU5", tagUnit: "U1"
        ),
        EnglishTrainingWordCard(
            id: "w3", word: "battery", phoneticUs: "/ˈbætəri/", primaryPos: "n.",
            zhSummary: "电池", chunks: ["bat", "ter", "y"],
            exampleEn: "My toy needs a new battery.", exampleZh: "我的玩具需要新电池。",
            tagBook: "PU5", tagUnit: "U1"
        ),
        EnglishTrainingWordCard(
            id: "w4", word: "sweater", phoneticUs: "/ˈswetər/", primaryPos: "n.",
            zhSummary: "毛衣", chunks: ["sweat", "er"],
            exampleEn: "Put on your warm sweater.", exampleZh: "穿上你的暖和毛衣。",
            tagBook: "PU5", tagUnit: "U1"
        ),
        EnglishTrainingWordCard(
            id: "w5", word: "bridge", phoneticUs: "/brɪdʒ/", primaryPos: "n.",
            zhSummary: "桥", chunks: ["bridge"],
            exampleEn: "The dogs ran across the bridges quickly.", exampleZh: "小狗们飞快跑过桥。",
            tagBook: "PU5", tagUnit: "U2"
        ),
    ]

    @Test("All 10 training kinds map cleanly to quick and specialized groups")
    func trainingKindGroups() {
        #expect(EnglishTrainingKind.allCases.count == 10)
        #expect(EnglishTrainingKind.quickKinds.count == 2)
        #expect(EnglishTrainingKind.specializedKinds.count == 8)
        #expect(EnglishTrainingKind.listenToEn.isChoiceMode)
        #expect(!EnglishTrainingKind.listenToEn.isSpellingMode)
        #expect(EnglishTrainingKind.spellFull.isTypingMode)
        #expect(EnglishTrainingKind.spellCloze.isTypingMode)
        #expect(!EnglishTrainingKind.spellChunks.isTypingMode)
    }

    @Test("4-choice question builder produces 4 unique options with exactly 1 correct answer")
    func choiceQuestions() {
        let questions = EnglishTrainingEngine.buildChoiceQuestions(
            targets: samplePool,
            pool: samplePool,
            optionCount: 4,
            seed: 42
        )
        #expect(questions.count == samplePool.count)
        for q in questions {
            #expect(q.options.count == 4)
            #expect(q.options.filter(\.isCorrect).count == 1)
            let uniqueWords = Set(q.options.map { $0.word.lowercased() })
            #expect(uniqueWords.count == 4)
        }

        // Single-word pool still fills 4 options via fallback distractors
        let tinyQuestions = EnglishTrainingEngine.buildChoiceQuestions(
            targets: [samplePool[0]],
            pool: [samplePool[0]],
            optionCount: 4,
            seed: 7
        )
        #expect(tinyQuestions[0].options.count == 4)
        #expect(tinyQuestions[0].options.filter(\.isCorrect).count == 1)
    }

    @Test("Chunk puzzle reuses pronunciation chunks and smartly splits single-chunk words")
    func chunkPuzzle() {
        let multi = EnglishTrainingEngine.buildChunkPuzzle(for: samplePool[0], seed: 11)
        #expect(multi.targetChunks == ["cal", "en", "dar"])
        #expect(multi.shuffledTiles.count == 3)
        #expect(multi.shuffledTiles.map(\.text) != multi.targetChunks)
        #expect(multi.shuffledTiles.map(\.text).sorted() == multi.targetChunks.sorted())

        let single = EnglishTrainingEngine.buildChunkPuzzle(for: samplePool[4], seed: 19)
        #expect(single.targetChunks.count >= 2)
        #expect(single.targetChunks.joined() == "bridge")
        #expect(single.shuffledTiles.map(\.text) != single.targetChunks)
    }

    @Test("Cloze slots keep first letter visible for len >= 3 and blank meaningful letters")
    func clozeSlots() {
        let slots = EnglishTrainingEngine.buildClozeSlots(for: "calendar", seed: 100)
        #expect(slots.count == 8)
        #expect(slots[0].isBlank == false)
        #expect(slots[0].expected == "c")
        let blanks = slots.filter(\.isBlank)
        #expect(blanks.count == 3)
        #expect(blanks.compactMap(\.blankOrder) == [0, 1, 2])
    }

    @Test("Full spelling evaluation is case-insensitive and reports per-slot accuracy")
    func spellingEvaluation() {
        let exact = EnglishTrainingEngine.evaluateSpelling(expected: "Calendar", typed: "calendar")
        #expect(exact.isExactMatch)
        #expect(exact.slotMatches.allSatisfy { $0 })

        let partial = EnglishTrainingEngine.evaluateSpelling(expected: "calendar", typed: "calender")
        #expect(!partial.isExactMatch)
        #expect(partial.slotMatches == [true, true, true, true, true, true, false, true])
    }

    @Test("Speaking cloze blanks word or inflection in sentence and matches fuzzy ASR")
    func speakingClozeAndFuzzyMatch() {
        let prompt = EnglishTrainingEngine.buildSpeakingClozePrompt(for: samplePool[0])
        #expect(prompt.hasSentenceCloze)
        #expect(prompt.matchedTargetInSentence == "calendar")
        #expect(prompt.sentenceBefore == "I check the ")
        #expect(prompt.sentenceAfter == " every morning.")

        // Inflected plural in sentence ("bridges") is also blanked cleanly
        let pluralPrompt = EnglishTrainingEngine.buildSpeakingClozePrompt(for: samplePool[4])
        #expect(pluralPrompt.hasSentenceCloze)
        #expect(pluralPrompt.matchedTargetInSentence == "bridges")

        // ASR matcher accepts exact, full-sentence, inflection, and 1-char typo for len >= 5
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "Calendar!", expectedWord: "calendar"))
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "I check the calendar every morning", expectedWord: "calendar"))
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "calender", expectedWord: "calendar"))
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "bridges", expectedWord: "bridge"))
        #expect(!EnglishTrainingEngine.matchesSpokenAnswer(transcript: "banana", expectedWord: "calendar"))

        // UK/US spelling variants match both cloze blanking and spoken answer
        let jewelleryCard = EnglishTrainingWordCard(
            id: "w_jewellery",
            word: "jewellery",
            phoneticUs: "/'dʒu:əlri/",
            chunks: ["jew", "el", "ler", "y"],
            exampleEn: "She wears a lot of gold jewelry.",
            exampleZh: "她戴着很多金首饰。",
            structureHint: "英式拼写双 l"
        )
        let jewelleryPrompt = EnglishTrainingEngine.buildSpeakingClozePrompt(for: jewelleryCard)
        #expect(jewelleryPrompt.hasSentenceCloze)
        #expect(jewelleryPrompt.matchedTargetInSentence == "jewelry")
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "Jewelry.", expectedWord: "jewellery"))
        #expect(EnglishTrainingEngine.matchesSpokenAnswer(transcript: "colour", expectedWord: "color"))

        let woolCard = EnglishTrainingWordCard(
            id: "w_wool",
            word: "wool",
            phoneticUs: "/wʊl/",
            chunks: ["wool"],
            structureHint: "w + ool，短音 /ʊ/",
            phonicsNotes: [EnglishTrainingPhonicsNote(part: "oo", ipa: "/ʊ/", tip: "oo 发短音 /ʊ/")]
        )
        let guidance = EnglishTrainingEngine.buildSpeakingGuidance(for: woolCard)
        #expect(guidance.phonicsNotes.count == 1)
        #expect(guidance.mouthTips.contains { $0.contains("/ʊ/") })
    }

    @Test("Round summary computes 3-star, 2-star, and 1-star ratings accurately")
    func roundSummaryStars() {
        let three = EnglishTrainingEngine.makeSummary(kind: .spellFull, total: 10, correct: 10, maxStreak: 10, durationSec: 45, wrongCards: [])
        #expect(three.stars == 3)
        #expect(three.accuracyPercent == 100)

        let two = EnglishTrainingEngine.makeSummary(kind: .enToZh, total: 10, correct: 8, maxStreak: 5, durationSec: 32, wrongCards: [samplePool[0], samplePool[1]])
        #expect(two.stars == 2)
        #expect(two.wrong == 2)

        let one = EnglishTrainingEngine.makeSummary(kind: .listenToZh, total: 10, correct: 5, maxStreak: 2, durationSec: 50, wrongCards: samplePool)
        #expect(one.stars == 1)
    }

    @Test("Three-skills words are excluded only from spelling modes and included in all other trainings")
    func masteryLevelFiltering() {
        let mixed: [EnglishTrainingWordCard] = [
            EnglishTrainingWordCard(id: "w1", word: "blouse", zhSummary: "女式衬衫", masteryLevel: "four_skills"),
            EnglishTrainingWordCard(id: "w2", word: "umbrella", zhSummary: "雨伞", masteryLevel: "three_skills"),
            EnglishTrainingWordCard(id: "w3", word: "calendar", zhSummary: "日历", masteryLevel: "four_skills"),
            EnglishTrainingWordCard(id: "w4", word: "planetarium", zhSummary: "天文馆", masteryLevel: "three_skills"),
        ]

        let spellingModes: [EnglishTrainingKind] = [.spellFull, .spellChunks, .spellCloze]
        for mode in spellingModes {
            #expect(mode.isSpellingMode == true)
            let filtered = EnglishTrainingEngine.filterCards(mixed, for: mode)
            #expect(filtered.map(\.id) == ["w1", "w3"])
        }

        let nonSpellingModes: [EnglishTrainingKind] = [.selfCheck, .speedListen, .enToZh, .zhToEn, .listenToZh, .listenToEn, .speakCloze]
        for mode in nonSpellingModes {
            #expect(mode.isSpellingMode == false)
            let filtered = EnglishTrainingEngine.filterCards(mixed, for: mode)
            #expect(filtered.count == 4)
        }
    }
}
