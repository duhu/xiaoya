import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Chinese Study Ebbinghaus, Hanzi Merge & 25-Point Handwriting Pure Logic")
struct ChineseStudyLogicTests {
    private let today = StudyDay(year: 2026, month: 12, day: 9)

    @Test("A full lesson keeps all three overdue question types and preserves the original retry mode")
    func mixedDictationReview() throws {
        let sound = LessonPinyinItem(char: "假", word: "放假", pinyin: "jià")
        let poly = LessonPolyphoneItem(char: "假", readings: [
            .init(pinyin: "jià", words: ["假期"]), .init(pinyin: "jiǎ", words: ["真假"])
        ], sentence: "放假了，可不是假装的。", answers: ["jià", "jiǎ"])
        let exercises: [DictationExercise] = [
            .pinyin(item: sound), .polyphone(item: poly, mode: .sentence), .polyphone(item: poly, mode: .charAndWords)
        ]
        let attempts = [DictationAttemptInput(text: "放假", isWrong: true)] + exercises.map {
            DictationAttemptInput(text: $0.text, isWrong: true, exercise: $0)
        }
        let marked = EbbinghausScheduler.applyDictationResults(
            words: [], attempts: attempts, today: today, sessionId: "first"
        )
        #expect(Set(marked.updatedWords.map(\.text)).count == 4)
        #expect(marked.sessionItems.allSatisfy { $0.nextReviewDay == today.addingDays(1) })
        let restored = try JSONDecoder().decode([DictationSessionItem].self, from: JSONEncoder().encode(marked.sessionItems))
        let retry = DictationWorkout.replay(restored, wrongOnly: true)
        #expect(retry.words.map(\.text) == ["放假"])
        #expect(retry.pinyin == [sound])
        #expect(retry.polyphones.map(\.mode) == [.sentence, .charAndWords])
        #expect(retry.polyphones.first?.item.sentence == poly.sentence)
        let early = EbbinghausScheduler.buildWorkout(lessons: [], words: marked.updatedWords, today: today,
                                                      activePestKeys: ["放假"])
        #expect(early.count == 0)

        let tomorrow = today.addingDays(1)
        let lesson = DictationLesson(id: "new", lessonNo: 1, title: "新课", scheduledDay: tomorrow,
                                     mode: .wordList, words: (1...25).map { LessonWordEntry(text: "新词\($0)") })
        let full = EbbinghausScheduler.buildWorkout(lessons: [lesson], words: marked.updatedWords, today: tomorrow)
        #expect(full.words.count == 26)
        #expect(full.pinyin == [sound])
        #expect(full.polyphones.count == 2)
        let oldVocabulary = DictationWord(id: "unused", text: "词库", sources: [.lessonImport], nextReviewDay: today)
        let limited = EbbinghausScheduler.buildWorkout(lessons: [lesson], words: [oldVocabulary] + marked.updatedWords,
                                                      today: tomorrow, rules: .init(dailyReviewLimit: 2))
        #expect(limited.count == 27)
        var same = lesson
        same.pinyinItems = [sound]
        let merged = EbbinghausScheduler.buildWorkout(lessons: [same], words: marked.updatedWords,
                                                     today: tomorrow, rules: .init(dailyReviewLimit: 3))
        #expect(merged.count == 29)
        #expect(merged.pinyin == [sound])

        let corrected = attempts.map { DictationAttemptInput(text: $0.text, isWrong: false, exercise: $0.exercise) }
        // Default 3-round [1, 3, 7] curve: wrong on D0 -> D1 (Stage 0); pass D1 -> Stage 1 (+3d = D4); pass D4 -> Stage 2 (+7d = D11)
        let next = EbbinghausScheduler.applyDictationResults(
            words: marked.updatedWords, attempts: corrected, today: tomorrow, sessionId: "second")
        #expect(next.updatedWords.allSatisfy { $0.srsStage == 1 && $0.nextReviewDay == tomorrow.addingDays(3) })
        let later = EbbinghausScheduler.applyDictationResults(
            words: next.updatedWords, attempts: corrected, today: tomorrow.addingDays(3), sessionId: "third")
        #expect(later.updatedWords.allSatisfy { $0.srsStage == 2 && $0.nextReviewDay == tomorrow.addingDays(10) })
        #expect(DictationWorkout.replay(later.sessionItems, wrongOnly: true).count == 0)
        #expect(DictationWorkout.replay(later.sessionItems, wrongOnly: false).count == 4)
    }

    @Test("StudyDay validates calendar dates and performs timezone-safe day arithmetic")
    func studyDayArithmetic() {
        #expect(StudyDay("2026-12-09") == today)
        #expect(StudyDay("2026-02-30") == nil)
        #expect(StudyDay("2026-13-01") == nil)
        #expect(today.addingDays(1) == StudyDay(year: 2026, month: 12, day: 10))
        #expect(today.addingDays(23) == StudyDay(year: 2027, month: 1, day: 1))
        #expect(StudyDay(year: 2026, month: 12, day: 15).daysSince(today) == 6)
    }

    @Test("Ebbinghaus due queue sorts by overdue days, wrong count, source priority, and respects daily limit")
    func dueQueueSortingAndLimit() {
        let words: [DictationWord] = [
            DictationWord(id: "w-future", text: "温暖", sources: [.dictationError], status: .active, srsStage: 2, nextReviewDay: today.addingDays(3), wrongCount: 5),
            DictationWord(id: "w-ignored", text: "忽略", sources: [.hanziLookup], status: .ignored, srsStage: 0, nextReviewDay: today, wrongCount: 1),
            DictationWord(id: "w-due-lookup", text: "蝴蝶", sources: [.hanziLookup], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 1),
            DictationWord(id: "w-due-error", text: "蜡烛", sources: [.dictationError], status: .active, srsStage: 1, nextReviewDay: today, wrongCount: 1),
            DictationWord(id: "w-due-manywrong", text: "暴风雨", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 3),
            DictationWord(id: "w-overdue", text: "骄傲", sources: [.homeworkPinyin], status: .active, srsStage: 1, nextReviewDay: today.addingDays(-2), wrongCount: 1)
        ]

        var rules = DictationRules()
        rules.dailyReviewLimit = 3
        let queue = EbbinghausScheduler.dueReviewQueue(words: words, today: today, rules: rules)

        #expect(queue.totalDue == 4)
        #expect(queue.deferredCount == 1)
        #expect(queue.active.map(\.id) == ["w-due-manywrong", "w-overdue", "w-due-error"])
    }

    @Test("Pinned words always appear first (uncapped), pure hanzi_lookup never starves errors, and same-day comeback keeps stage 0")
    func pinnedPriorityFirstTryMasteryAndSameDayComeback() {
        let tomorrow = today.addingDays(1)
        let futureLesson = DictationLesson(
            id: "ls_future", lessonNo: 8, title: "在牛肚子里旅行", scheduledDay: today.addingDays(5),
            mode: .wordList, words: [LessonWordEntry(text: "旅行")]
        )
        let words: [DictationWord] = [
            // Stale future lesson word (nextReviewDay drifted backwards)
            DictationWord(id: "w-stale-lesson", text: "旅行", lessonId: "ls_future", sources: [.lessonImport], status: .active, srsStage: 0, nextReviewDay: today.addingDays(-9), wrongCount: 0),
            // Overdue pure hanzi_lookup single char
            DictationWord(id: "w-lookup", text: "助", sources: [.hanziLookup], status: .active, srsStage: 0, nextReviewDay: today.addingDays(-10), wrongCount: 0),
            // Today's real error word
            DictationWord(id: "w-err", text: "涂抹", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 1),
            // Pinned mastered word for spot-check
            DictationWord(id: "w-pin", text: "准备", sources: [.lessonImport], status: .mastered, srsStage: 6, nextReviewDay: nil, pinnedDay: today, wrongCount: 0),
        ]
        let workout = EbbinghausScheduler.buildWorkout(
            lessons: [futureLesson], words: words, today: today,
            rules: DictationRules(dailyReviewLimit: 1, dailyLookupLimit: 2)
        )
        // P0 pinned ("准备") -> P2 error ("涂抹") -> P3 independent lookup ("助"), never starving errors!
        #expect(workout.words.map(\.text) == ["准备", "涂抹", "助"])
        #expect(workout.words.map(\.bucket) == [.pinned, .errorReview, .lookupIntake])
        #expect(workout.words.first?.isPinned == true)

        // Pinned-only mode isolates parent's selection
        let pinnedOnly = EbbinghausScheduler.buildPinnedOnlyWorkout(words: words, today: today)
        #expect(pinnedOnly.words.map(\.text) == ["准备"])

        // Pre-seeded textbook word answered right on first try -> mastered directly when lessonCorrectEnterPool=false
        let lessonWord = DictationWord(id: "w-ls", text: "漂亮", lessonId: "ls_1", sources: [.lessonImport], status: .active, srsStage: 0, nextReviewDay: today)
        let firstTry = EbbinghausScheduler.applyDictationResults(
            words: [lessonWord],
            attempts: [DictationAttemptInput(text: "漂亮", isWrong: false, lessonId: "ls_1")],
            today: today, sessionId: "s-first", rules: DictationRules(lessonCorrectEnterPool: false)
        )
        #expect(firstTry.updatedWords[0].status == .mastered)
        #expect(firstTry.updatedWords[0].nextReviewDay == nil)

        // Same-day wrong -> comeback right keeps srsStage = 0 due tomorrow (no same-day stage jump)
        let r1 = EbbinghausScheduler.applyDictationResults(
            words: [lessonWord],
            attempts: [DictationAttemptInput(text: "漂亮", isWrong: true, lessonId: "ls_1")],
            today: today, sessionId: "s-r1"
        )
        let r2 = EbbinghausScheduler.applyDictationResults(
            words: r1.updatedWords,
            attempts: [DictationAttemptInput(text: "漂亮", isWrong: false, lessonId: "ls_1")],
            today: today, sessionId: "s-r2"
        )
        #expect(r2.updatedWords[0].srsStage == 0)
        #expect(r2.updatedWords[0].nextReviewDay == tomorrow)
        #expect(r2.sessionItems[0].advancedToday == false)
    }

    @Test("Ebbinghaus 3-round lightweight progression follows +1/+3/+7 and enforces single-day idempotent advance")
    func ebbinghausProgressionAndIdempotency() {
        // Wrong on D0 -> Stage 0, scheduled D0 + 1 (`today`)
        let initial = [
            DictationWord(id: "w1", text: "暴风雨", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 1)
        ]
        let rules = DictationRules(ebbinghausIntervalsDays: [1, 3, 7])

        // Round 1 pass on `today` -> advances 0 -> 1 (+3 days)
        let pass1 = EbbinghausScheduler.applyDictationResults(
            words: initial,
            attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
            today: today,
            sessionId: "s1",
            rules: rules
        )
        #expect(pass1.updatedWords[0].srsStage == 1)
        #expect(pass1.updatedWords[0].nextReviewDay == today.addingDays(3))
        #expect(pass1.updatedWords[0].lastAdvancedDay == today)
        #expect(pass1.sessionItems[0].advancedToday == true)

        // Second pass on the SAME day -> idempotent, must NOT double-advance!
        let passSameDay = EbbinghausScheduler.applyDictationResults(
            words: pass1.updatedWords,
            attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
            today: today,
            sessionId: "s2",
            rules: rules
        )
        #expect(passSameDay.updatedWords[0].srsStage == 1)
        #expect(passSameDay.updatedWords[0].nextReviewDay == today.addingDays(3))
        #expect(passSameDay.sessionItems[0].advancedToday == false)

        // Round 2 pass (+3d) -> Stage 2 (+7 days)
        let d4 = today.addingDays(3)
        let pass2 = EbbinghausScheduler.applyDictationResults(
            words: pass1.updatedWords,
            attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
            today: d4,
            sessionId: "s3",
            rules: rules
        )
        #expect(pass2.updatedWords[0].srsStage == 2)
        #expect(pass2.updatedWords[0].status == .active)
        #expect(pass2.updatedWords[0].nextReviewDay == d4.addingDays(7))

        // Round 3 pass (+7d) -> Stage 3 -> mastered!
        let d11 = d4.addingDays(7)
        let pass3 = EbbinghausScheduler.applyDictationResults(
            words: pass2.updatedWords,
            attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
            today: d11,
            sessionId: "s4",
            rules: rules
        )
        #expect(pass3.updatedWords[0].srsStage == 3)
        #expect(pass3.updatedWords[0].status == .mastered)
        #expect(pass3.updatedWords[0].nextReviewDay == nil)
    }

    @Test("Lesson-only correct words do not bloat Ebbinghaus pool by default, while wrong words enter pool")
    func lessonPoolBoundaryRule() {
        let rules = DictationRules(lessonCorrectEnterPool: false)
        let outcome = EbbinghausScheduler.applyDictationResults(
            words: [],
            attempts: [
                DictationAttemptInput(text: "宣布", isWrong: false, lessonId: "l11"),
                DictationAttemptInput(text: "犹豫", isWrong: true, lessonId: "l11")
            ],
            today: today,
            sessionId: "s-lesson",
            rules: rules
        )

        #expect(outcome.updatedWords.count == 1)
        #expect(outcome.updatedWords[0].text == "犹豫")
        #expect(outcome.updatedWords[0].srsStage == 0)
        #expect(outcome.updatedWords[0].nextReviewDay == today.addingDays(1))
        #expect(outcome.updatedWords[0].sources == [.dictationError])
        #expect(outcome.newEvents.count == 1)
        #expect(outcome.sessionItems[0].wordId == nil)
        #expect(outcome.sessionItems[1].kidWrong == true)
    }

    @Test("Parent override rolls back kid's false-positive advance and resets word to tomorrow")
    func parentOverrideRollback() {
        let initial = DictationWord(id: "w-cheese", text: "奶酪", sources: [.dictationError], status: .active, srsStage: 2, nextReviewDay: today, wrongCount: 1)
        let kidOutcome = EbbinghausScheduler.applyDictationResults(
            words: [initial],
            attempts: [DictationAttemptInput(text: "奶酪", isWrong: false)],
            today: today,
            sessionId: "s-kid",
            rules: DictationRules()
        )
        let advancedWord = kidOutcome.updatedWords[0]
        #expect(advancedWord.srsStage == 3)
        #expect(advancedWord.lastAdvancedDay == today)

        // Parent catches missed horizontal stroke on paper -> rolls back to stage 0 due tomorrow
        let override = EbbinghausScheduler.applyParentOverrideWrong(
            existingWord: advancedWord,
            sessionItem: kidOutcome.sessionItems[0],
            today: today,
            sessionId: "s-kid",
            rules: DictationRules(wrongResetPolicy: .resetToZero)
        )
        #expect(override.updatedWord.srsStage == 0)
        #expect(override.updatedWord.status == .active)
        #expect(override.updatedWord.lastAdvancedDay == nil)
        #expect(override.updatedWord.nextReviewDay == today.addingDays(1))
        #expect(override.updatedWord.wrongCount == 2)
        #expect(override.updatedSessionItem.parentOverrideWrong == true)
        #expect(override.newEvent.sourceType == .parentOverrideWrong)
    }

    @Test("Dynamic pause scales by character count and honors rule bounds")
    func dynamicPauseCalculation() {
        let rules = DictationRules(pauseBaseSec: 4, pausePerCharSec: 3)
        #expect(EbbinghausScheduler.dynamicPauseSeconds(for: "奶酪", rules: rules) == 10)
        #expect(EbbinghausScheduler.dynamicPauseSeconds(for: "暴风雨", rules: rules) == 13)
        #expect(EbbinghausScheduler.dynamicPauseSeconds(for: "橘", rules: rules) == 7)
    }

    @Test("Hanzi lookup smart merger merges single char into existing active word or maps to elementary word")
    func hanziSmartMergeRules() {
        let existing = [
            DictationWord(id: "w-bf", text: "蝴蝶", sources: [.dictationError], status: .active, srsStage: 1, nextReviewDay: today),
            DictationWord(id: "w-ign", text: "温暖", coreChar: "暖", sources: [.hanziLookup], status: .ignored, srsStage: 0)
        ]

        // 1. Existing active word contains 蝶 -> merges source without creating duplicate single char
        let merged = HanziWordMerger.mergeHanziLookup(
            character: "蝶",
            lookupCount: 2,
            existingWords: existing,
            suggestedElementaryWord: "彩蝶",
            today: today
        )
        if case let .mergedIntoExisting(word, _) = merged {
            #expect(word.id == "w-bf")
            #expect(word.text == "蝴蝶")
            #expect(word.coreChar == "蝶")
            #expect(word.sources.contains(.hanziLookup))
        } else {
            Issue.record("Expected merge into existing word 蝴蝶")
        }

        // 2. Ignored char stays dismissed
        let ignored = HanziWordMerger.mergeHanziLookup(
            character: "暖",
            lookupCount: 5,
            existingWords: existing,
            suggestedElementaryWord: "温暖",
            today: today
        )
        #expect(ignored == .ignoredByUser)

        // 3. Brand new char maps to elementary 2-char word scheduled for tomorrow (`today + 1`)
        let created = HanziWordMerger.mergeHanziLookup(
            character: "傲",
            lookupCount: 1,
            existingWords: existing,
            suggestedElementaryWord: "骄傲",
            today: today
        )
        if case let .createdMappedWord(word, _) = created {
            #expect(word.text == "骄傲")
            #expect(word.coreChar == "傲")
            #expect(word.nextReviewDay == today.addingDays(1))
        } else {
            Issue.record("Expected created mapped word 骄傲")
        }

        // 4. Never creates an isolated 1-character entry when no 2-4 char elementary word is available
        let noWord = HanziWordMerger.mergeHanziLookup(
            character: "嗯",
            lookupCount: 2,
            existingWords: existing,
            suggestedElementaryWord: nil,
            today: today
        )
        #expect(noWord == .noElementaryWord)

        let singleWord = HanziWordMerger.mergeHanziLookup(
            character: "嗯",
            lookupCount: 2,
            existingWords: existing,
            suggestedElementaryWord: "嗯",
            today: today
        )
        #expect(singleWord == .noElementaryWord)
    }

    @Test("BulkWordParser strips numbering and deduplicates, and LessonPlanScheduler shifts only pending lessons")
    func parserAndLessonShift() {
        let parsed = BulkWordParser.parse("1. 暴风雨，蜡烛\n2、犹豫  暴风雨\n- 碧绿。")
        #expect(parsed == ["暴风雨", "蜡烛", "犹豫", "碧绿"])

        let lessons = [
            DictationLesson(id: "l10", lessonNo: 10, title: "第10课", scheduledDay: today, status: .completed),
            DictationLesson(id: "l11", lessonNo: 11, title: "第11课", scheduledDay: today, status: .pending),
            DictationLesson(id: "l12", lessonNo: 12, title: "第12课", scheduledDay: today.addingDays(1), status: .pending)
        ]
        let shifted = LessonPlanScheduler.shiftPendingLessons(lessons, from: today, byDays: 2)
        #expect(shifted[0].scheduledDay == today)
        #expect(shifted[1].scheduledDay == today.addingDays(2))
        #expect(shifted[2].scheduledDay == today.addingDays(3))
    }

    @Test("HandwritingScoringEngine calculates 25-pt milestones, Sunday rollup, 2-week switch, and rest-day collapse")
    func handwritingScoringAndRollup() {
        let milestones = HandwritingScoringEngine.weeklyMilestones(
            goal: HandwritingGoalConfig(startScore: 12.0, targetScore: 22.5, weeks: 3)
        )
        #expect(milestones == [15.5, 19.0, 22.5])

        let c1 = HandwritingCheckRecord(
            id: "hc1",
            checkDay: StudyDay(year: 2026, month: 12, day: 7),
            homeworkTypes: [.copy, .workbook],
            selfScores: HandwritingScores(grid: 4, spacing: 4, structure: 3, mainStroke: 4, neatness: 4),
            parentScores: HandwritingScores(grid: 4, spacing: 4, structure: 2, mainStroke: 4, neatness: 4),
            kidFixChar: HandwritingFixChar(char: "暖", issueDimension: .structure, howToFix: "日字旁收窄", tomorrowRule: "左窄右宽"),
            parentFixChar: HandwritingFixChar(char: "橘", issueDimension: .structure, howToFix: "木字旁收窄到1/3", tomorrowRule: "木字旁收窄")
        )
        let c2 = HandwritingCheckRecord(
            id: "hc2",
            checkDay: StudyDay(year: 2026, month: 12, day: 8),
            homeworkTypes: [.exam],
            selfScores: HandwritingScores(grid: 4, spacing: 4, structure: 3, mainStroke: 4, neatness: 4),
            parentScores: HandwritingScores(grid: 4, spacing: 4, structure: 3, mainStroke: 4, neatness: 4)
        )

        #expect(c1.effectiveScores.total == 18)
        #expect(c1.effectiveScores.fivePointScale == 3.6)

        let summary = HandwritingScoringEngine.summarizeWeek(
            checks: [c1, c2],
            previousWeekLowest: .structure
        )
        #expect(summary?.lowestDimension == .structure)
        #expect(summary?.needsMethodSwitch == true)
        #expect(summary?.averageTotal == 18.5)

        // Yesterday fix prefers parent-reviewed fix char; collapses cleanly once practiced
        let unresolved = HandwritingScoringEngine.resolveYesterdayFix(historyBeforeToday: [c1, c2], practicedRecordIds: [])
        #expect(unresolved?.fixChar.char == "橘")
        let collapsed = HandwritingScoringEngine.resolveYesterdayFix(historyBeforeToday: [c1, c2], practicedRecordIds: ["hc1"])
        #expect(collapsed == nil)

        // Calibration status cold-start guard
        #expect(HandwritingScoringEngine.calibrationStatus(anchorCount: 2) == .calibrating(currentAnchors: 2, requiredAnchors: 5))
        #expect(HandwritingScoringEngine.calibrationStatus(anchorCount: 5) == .ready(anchorCount: 5))
    }

    @Test("Transparent 4-source queue prioritizes active pests, enforces independent quotas, and sweeps weekly on Sunday")
    func dailyAutoQueueTenToTwentyAndPestPriority() {
        var words: [DictationWord] = []
        for idx in 0..<25 {
            let isErr = idx < 5 || idx == 12
            words.append(DictationWord(
                id: "w\(idx)",
                text: String(format: "词语%02d", idx),
                sources: isErr ? [.dictationError] : [.homeworkPinyin],
                status: .active,
                srsStage: isErr ? 1 : 0,
                nextReviewDay: idx < 2 ? today : today.addingDays(10),
                wrongCount: idx == 12 ? 4 : (isErr ? 1 : 0)
            ))
        }
        let rules = DictationRules(dailyReviewLimit: 4, dailyLookupLimit: 5, weeklyRolloverWeekday: 7)
        let queue = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [],
            words: words,
            today: today,
            rules: rules,
            activePestKeys: ["词语12"]
        )
        // Transparent scheduling: NEVER silently pulls future words early; only the 2 due words appear.
        #expect(queue.count == 2)
        #expect(!queue.contains { $0.text == "词语12" })  // A future pest still waits for its review date.
        let duePest = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [], words: words, today: today, rules: rules, activePestKeys: ["词语01"]
        )
        #expect(duePest.first?.text == "词语01")

        // When all 25 words are due on a weekday: 4 errors (dailyReviewLimit=4) + 5 lookups (dailyLookupLimit=5) = 9
        let allDue = words.map { w -> DictationWord in
            var copy = w
            copy.nextReviewDay = today
            return copy
        }
        let capped = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [],
            words: allDue,
            today: today,
            rules: rules
        )
        #expect(capped.filter { $0.bucket == .errorReview }.count == 4)
        #expect(capped.filter { $0.bucket == .lookupIntake }.count == 5)
        #expect(capped.count == 9)

        // On Sunday (2026-12-13, Weekly Rollover Day): errors uncapped (all 6) + doubled lookup quota (10) = 16!
        let sunday = StudyDay(year: 2026, month: 12, day: 13)
        let weeklySundayQueue = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [],
            words: allDue,
            today: sunday,
            rules: rules
        )
        #expect(weeklySundayQueue.filter { $0.bucket == .errorReview || $0.bucket == .weeklyRollover }.count == 6)
        #expect(weeklySundayQueue.filter { $0.bucket == .lookupIntake }.count == 10)

        // Future scheduled lesson words must NEVER leak onto an off-day (e.g. Sunday rest/review day)
        let monday = StudyDay(year: 2026, month: 12, day: 14)
        let futureLesson = DictationLesson(
            id: "ls_g3s1_d02",
            lessonNo: 2,
            title: "花的学校",
            scheduledDay: monday,
            mode: .wordList,
            words: [LessonWordEntry(text: "轰响"), LessonWordEntry(text: "阵雨")]
        )
        let futureWords = [
            DictationWord(id: "fw1", text: "轰响", lessonId: "ls_g3s1_d02", sources: [.lessonImport], status: .active, srsStage: 0, nextReviewDay: monday),
            DictationWord(id: "fw2", text: "阵雨", lessonId: "ls_g3s1_d02", sources: [.lessonImport], status: .active, srsStage: 0, nextReviewDay: monday)
        ]
        let sundayQueue = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [futureLesson],
            words: futureWords,
            today: sunday,
            rules: rules
        )
        #expect(sundayQueue.isEmpty)
        let mondayQueue = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [futureLesson],
            words: futureWords,
            today: monday,
            rules: rules
        )
        #expect(mondayQueue.map(\.text) == ["轰响", "阵雨"])
    }

    @Test("BulkWordParser splits sentence punctuation like 。！？ without breaking numbered prefixes")
    func parserSplitsSentencePunctuation() {
        let parsed = BulkWordParser.parse("蝴蝶。飞扬！孤单？1. 暴风雨!蜡烛?")
        #expect(parsed == ["蝴蝶", "飞扬", "孤单", "暴风雨", "蜡烛"])
    }

    @Test("VoiceWordPauseSegmenter cuts independent segments per pause, resists gray-zone hum, and keeps 4-char idioms intact")
    func voiceWordPauseSegmenterBehavior() {
        let rate: Double = 16_000
        let frameSize = 320 // 20ms frames
        func frame(amplitude: Float) -> [Float] {
            [Float](repeating: amplitude, count: frameSize)
        }
        func feed(_ seg: inout VoiceWordPauseSegmenter, frames: Int, amplitude: Float) -> [VoiceWordSegment] {
            var emitted: [VoiceWordSegment] = []
            for _ in 0..<frames {
                let tick = seg.ingest(samples: frame(amplitude: amplitude))
                if let item = tick.emittedSegment {
                    emitted.append(item)
                }
            }
            return emitted
        }

        // 1. Two words separated by a 0.36s pause produce TWO isolated compact segments (never merged)
        var seg = VoiceWordPauseSegmenter(sampleRate: rate)
        _ = feed(&seg, frames: 15, amplitude: 0.002) // 0.30s quiet pre-roll
        let word1DuringSpeech = feed(&seg, frames: 25, amplitude: 0.05) // 0.50s speech (level=0.40)
        #expect(word1DuringSpeech.isEmpty)
        let word1Cut = feed(&seg, frames: 18, amplitude: 0.002) // 0.36s pause -> cuts at 0.30s
        #expect(word1Cut.count == 1)
        #expect(word1Cut[0].sequenceId == 1)
        let word1Duration = Double(word1Cut[0].samples.count) / rate
        #expect(word1Duration > 0.55 && word1Duration < 1.05)

        let word2DuringSpeech = feed(&seg, frames: 25, amplitude: 0.05) // 0.50s second word
        #expect(word2DuringSpeech.isEmpty)
        let word2Cut = feed(&seg, frames: 18, amplitude: 0.002) // 0.36s pause -> second independent cut
        #expect(word2Cut.count == 1)
        #expect(word2Cut[0].sequenceId == 2)
        let word2Duration = Double(word2Cut[0].samples.count) / rate
        #expect(word2Duration > 0.55 && word2Duration < 1.05)

        // 2. Gray-zone room/fan noise after loud speech still triggers clean pause cut without deadlocking
        var noisySeg = VoiceWordPauseSegmenter(sampleRate: rate)
        _ = feed(&noisySeg, frames: 20, amplitude: 0.0085) // level=0.068 steady room hum
        _ = feed(&noisySeg, frames: 25, amplitude: 0.07)   // level=0.56 speech
        let noisyCut = feed(&noisySeg, frames: 22, amplitude: 0.0085) // 0.44s return to hum
        #expect(noisyCut.count == 1)
        #expect(noisyCut[0].sequenceId == 1)

        // 3. Brief 0.12s internal syllable dip inside a 4-character idiom does NOT split the word
        var idiomSeg = VoiceWordPauseSegmenter(sampleRate: rate)
        _ = feed(&idiomSeg, frames: 10, amplitude: 0.002)
        _ = feed(&idiomSeg, frames: 15, amplitude: 0.05)  // 0.30s "自言"
        let midDip = feed(&idiomSeg, frames: 6, amplitude: 0.002) // 0.12s micro-gap
        #expect(midDip.isEmpty)
        _ = feed(&idiomSeg, frames: 15, amplitude: 0.05)  // 0.30s "自语"
        let idiomCut = feed(&idiomSeg, frames: 18, amplitude: 0.002)
        #expect(idiomCut.count == 1)

        // 4. Short click (< 0.16s) is discarded; flushFinalIfNeeded emits in-progress speech
        var clickSeg = VoiceWordPauseSegmenter(sampleRate: rate)
        _ = feed(&clickSeg, frames: 10, amplitude: 0.002)
        _ = feed(&clickSeg, frames: 4, amplitude: 0.06) // 0.08s click
        let clickCut = feed(&clickSeg, frames: 18, amplitude: 0.002)
        #expect(clickCut.isEmpty)

        _ = feed(&clickSeg, frames: 15, amplitude: 0.05) // 0.30s speech then user taps Stop
        let flushed = clickSeg.flushFinalIfNeeded()
        #expect(flushed != nil)
        #expect(flushed?.sequenceId == 1)
    }

    @Test("buildLessonWorkout merges multiple selected lessons in lessonNo order without mixing Ebbinghaus reviews")
    func buildLessonWorkoutMergesSelectedLessonsWithoutEbbinghausLeak() {
        let day1 = StudyDay(year: 2026, month: 12, day: 12)
        let day5 = StudyDay(year: 2026, month: 12, day: 16)
        let lesson3 = DictationLesson(
            id: "ls_03",
            lessonNo: 3,
            title: "不懂就要问",
            scheduledDay: day5,
            mode: .wordList,
            words: [LessonWordEntry(text: "糊涂"), LessonWordEntry(text: "阵雨")],
            pinyinItems: [LessonPinyinItem(char: "诵", word: "背诵", pinyin: "sòng")],
            polyphoneItems: [
                LessonPolyphoneItem(
                    char: "背",
                    readings: [
                        LessonPolyphoneReading(pinyin: "bēi", words: ["背书包"]),
                        LessonPolyphoneReading(pinyin: "bèi", words: ["背诵"])
                    ],
                    sentence: "他背着书包背诵课文。",
                    answers: ["bēi", "bèi"]
                )
            ]
        )
        let lesson1 = DictationLesson(
            id: "ls_01",
            lessonNo: 1,
            title: "大青树下的小学",
            scheduledDay: day1,
            mode: .wordList,
            words: [LessonWordEntry(text: "阵雨"), LessonWordEntry(text: "飘扬")],
            pinyinItems: [LessonPinyinItem(char: "绒", word: "绒球花", pinyin: "róng")],
            status: .completed
        )
        let poolWords = [
            DictationWord(id: "w_due_err", text: "逾期错词", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: day1, wrongCount: 3),
            DictationWord(id: "w_pool_rain", text: "阵雨", lessonId: "ls_01", sources: [.lessonImport], status: .active, srsStage: 0, nextReviewDay: day1)
        ]

        // Pass out-of-order lessons (lesson 3 before lesson 1) and verify lessonNo ordering, deduplication, and no Ebbinghaus leak
        let workout = EbbinghausScheduler.buildLessonWorkout(lessons: [lesson3, lesson1], words: poolWords)
        #expect(workout.words.map(\.text) == ["阵雨", "飘扬", "糊涂"])
        #expect(workout.words.first?.poolWordId == "w_pool_rain")
        #expect(workout.words.first?.lessonId == "ls_01")
        #expect(workout.words.last?.lessonId == "ls_03")
        #expect(workout.pinyin.map(\.word) == ["绒球花", "背诵"])
        #expect(workout.polyphones.map(\.item.char) == ["背"])
        #expect(workout.count == 6)
    }

    @Test("buildWorkout excludes lessons completed on an earlier day while retaining same-day completed lessons for re-practice")
    func buildWorkoutSkipsEarlyCompletedLessonsButKeepsSameDayCompleted() {
        let monday = StudyDay(year: 2026, month: 12, day: 14)
        let tuesday = StudyDay(year: 2026, month: 12, day: 15)
        let earlyCompleted = DictationLesson(
            id: "ls_early",
            lessonNo: 5,
            title: "铺满金色巴掌的水泥道",
            scheduledDay: tuesday,
            mode: .wordList,
            words: [LessonWordEntry(text: "水泥"), LessonWordEntry(text: "院墙")],
            status: .completed,
            completedDay: monday
        )
        let sameDayCompleted = DictationLesson(
            id: "ls_same_day",
            lessonNo: 6,
            title: "秋天的雨",
            scheduledDay: tuesday,
            mode: .wordList,
            words: [LessonWordEntry(text: "清凉")],
            status: .completed,
            completedDay: tuesday
        )

        let workout = EbbinghausScheduler.buildWorkout(
            lessons: [earlyCompleted, sameDayCompleted],
            words: [],
            today: tuesday
        )
        #expect(workout.words.map(\.text) == ["清凉"])
    }

    @Test("buildWorkout flags due review words and exercises separately from scheduled lesson items")
    func buildWorkoutFlagsReviewItemsSeparatelyFromLessonItems() {
        let today = StudyDay(year: 2026, month: 12, day: 15)
        let lesson = DictationLesson(
            id: "ls_today",
            lessonNo: 6,
            title: "秋天的雨",
            scheduledDay: today,
            mode: .wordList,
            words: [LessonWordEntry(text: "清凉"), LessonWordEntry(text: "留意")],
            pinyinItems: [LessonPinyinItem(char: "匙", word: "钥匙", pinyin: "shi")],
            status: .pending
        )
        let dueErrorWord = DictationWord(
            id: "w_err",
            text: "暴风雨",
            sources: [.dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 2
        )
        var dueReviewExercise = DictationWord(
            id: "w_ex_err",
            text: DictationExercise.pinyin(item: LessonPinyinItem(char: "绒", word: "绒球花", pinyin: "róng")).text,
            sources: [.dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today.addingDays(-1),
            wrongCount: 1
        )
        dueReviewExercise.exercise = .pinyin(item: LessonPinyinItem(char: "绒", word: "绒球花", pinyin: "róng"))

        let workout = EbbinghausScheduler.buildWorkout(
            lessons: [lesson],
            words: [dueErrorWord, dueReviewExercise],
            today: today
        )

        #expect(workout.words.filter { !$0.isReview }.map { $0.text } == ["清凉", "留意"])
        #expect(workout.words.filter { $0.isReview }.map { $0.text } == ["暴风雨"])
        #expect(workout.reviewWordCount == 1)
        #expect(workout.reviewExerciseKeys == [dueReviewExercise.text])
        #expect(workout.totalReviewCount == 2)
        #expect(workout.totalLessonCount == 3)
        #expect(workout.count == 5)
    }

    @Test("buildLessonWorkout overlays today's due review words and exercises while skipping other lessons' untouched vocabulary")
    func buildLessonWorkoutOverlaysTodayDueReviewsWhenTodayIsProvided() {
        let today = StudyDay(year: 2026, month: 12, day: 15)
        let lesson1 = DictationLesson(
            id: "ls_01",
            lessonNo: 1,
            title: "大青树下的小学",
            scheduledDay: today.addingDays(-2),
            mode: .wordList,
            words: [LessonWordEntry(text: "阵雨"), LessonWordEntry(text: "飘扬")],
            status: .pending
        )
        let dueError = DictationWord(
            id: "w_err",
            text: "暴风雨",
            sources: [.dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 2
        )
        let overlappingLessonError = DictationWord(
            id: "w_overlap_err",
            text: "阵雨",
            lessonId: "ls_01",
            sources: [.lessonImport, .dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 1
        )
        let dueConsolidating = DictationWord(
            id: "w_stage1",
            text: "蜡烛",
            lessonId: "ls_other",
            sources: [.lessonImport],
            status: .active,
            srsStage: 1,
            nextReviewDay: today,
            wrongCount: 0
        )
        let untouchedOtherLesson = DictationWord(
            id: "w_other_new",
            text: "秋风",
            lessonId: "ls_other",
            sources: [.lessonImport],
            status: .active,
            srsStage: 0,
            nextReviewDay: today.addingDays(-1),
            wrongCount: 0
        )
        var dueExercise = DictationWord(
            id: "w_ex",
            text: DictationExercise.pinyin(item: LessonPinyinItem(char: "假", word: "放假", pinyin: "jià")).text,
            sources: [.dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 1
        )
        dueExercise.exercise = .pinyin(item: LessonPinyinItem(char: "假", word: "放假", pinyin: "jià"))

        let workout = EbbinghausScheduler.buildLessonWorkout(
            lessons: [lesson1],
            words: [dueError, overlappingLessonError, dueConsolidating, untouchedOtherLesson, dueExercise],
            today: today
        )

        // "阵雨" appears once (deduplicated) and keeps isReview=true because it is a due error word
        #expect(workout.words.filter { $0.text == "阵雨" }.count == 1)
        #expect(workout.words.filter { !$0.isReview }.map { $0.text } == ["飘扬"])
        #expect(Set(workout.words.filter { $0.isReview }.map { $0.text }) == ["阵雨", "暴风雨", "蜡烛"])
        #expect(!workout.words.map { $0.text }.contains("秋风"))
        #expect(workout.reviewExerciseKeys == [dueExercise.text])
        #expect(workout.totalReviewCount == 4)
        #expect(workout.totalLessonCount == 1)
        #expect(workout.count == 5)
    }

    @Test("buildWorkout excludes untouched words from missed past lessons and computes deferredDueReviewCount accurately")
    func buildWorkoutIsolatesMissedLessonVocabularyAndReportsDeferredCount() {
        let today = StudyDay(year: 2026, month: 12, day: 15)
        let missedLesson = DictationLesson(
            id: "ls_missed",
            lessonNo: 1,
            title: "漏学旧课",
            scheduledDay: today.addingDays(-2),
            mode: .wordList,
            words: (1...12).map { LessonWordEntry(text: "旧词\($0)") },
            status: .pending
        )
        let untouchedMissedWords = (1...12).map { idx in
            DictationWord(
                id: "w_old_\(idx)",
                text: "旧词\(idx)",
                lessonId: "ls_missed",
                sources: [.lessonImport],
                status: .active,
                srsStage: 0,
                nextReviewDay: today.addingDays(-2),
                wrongCount: 0
            )
        }
        // Parent explicitly rescheduled one untouched word to today -> MUST be honored
        let parentPinnedWord = DictationWord(
            id: "w_parent_pin",
            text: "旧词12",
            lessonId: "ls_missed",
            sources: [.lessonImport],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 0
        )
        let realErrors = (1...5).map { idx in
            DictationWord(
                id: "w_err_\(idx)",
                text: "真错词\(idx)",
                sources: [.dictationError],
                status: .active,
                srsStage: 0,
                nextReviewDay: today,
                wrongCount: 1
            )
        }
        let allWords = Array(untouchedMissedWords.dropLast()) + [parentPinnedWord] + realErrors
        let rules = DictationRules(dailyReviewLimit: 3, dailyTargetMin: 10, dailyTargetMax: 20)

        let workout = EbbinghausScheduler.buildWorkout(
            lessons: [missedLesson],
            words: allWords,
            today: today,
            rules: rules
        )

        // All 3 review slots go to real errors (NOT starved by 11 untouched missed-lesson words!)
        #expect(workout.words.count == 3)
        #expect(workout.words.allSatisfy { $0.text.hasPrefix("真错词") })
        // 2 remaining real errors are deferred beyond dailyReviewLimit=3
        let deferred = EbbinghausScheduler.deferredDueReviewCount(
            lessons: [missedLesson],
            words: allWords,
            today: today,
            workout: workout
        )
        #expect(deferred == 2)
    }

    @Test("buildLessonWorkout respects dailyTargetMax for non-error reviews while preserving all due error words")
    func buildLessonWorkoutCapsNonErrorReviewsAboveDailyTargetMax() {
        let today = StudyDay(year: 2026, month: 12, day: 15)
        let bigLesson = DictationLesson(
            id: "ls_big",
            lessonNo: 1,
            title: "大课",
            scheduledDay: today,
            mode: .wordList,
            words: (1...22).map { LessonWordEntry(text: "新词\($0)") },
            status: .pending
        )
        let wrongWord = DictationWord(
            id: "w_err",
            text: "暴风雨",
            sources: [.dictationError],
            status: .active,
            srsStage: 0,
            nextReviewDay: today,
            wrongCount: 2
        )
        let nonErrorConsolidating = DictationWord(
            id: "w_ok",
            text: "巩固词",
            sources: [.lessonImport],
            status: .active,
            srsStage: 2,
            nextReviewDay: today,
            wrongCount: 0
        )
        let workout = EbbinghausScheduler.buildLessonWorkout(
            lessons: [bigLesson],
            words: [wrongWord, nonErrorConsolidating],
            today: today,
            rules: DictationRules(dailyReviewLimit: 15, dailyTargetMin: 10, dailyTargetMax: 20),
            allLessons: [bigLesson]
        )
        #expect(workout.words.contains { $0.text == "暴风雨" && $0.isReview })
        #expect(!workout.words.contains { $0.text == "巩固词" })
        #expect(workout.words.count == 23)
    }

    @Test("DictationWord.displaySource classifies words into 错词 / 查词 / 课内")
    func displaySourceClassification() {
        let errorBySource = DictationWord(id: "e1", text: "暴风雨", sources: [.lessonImport, .dictationError], wrongCount: 0)
        let errorByWrongCount = DictationWord(id: "e2", text: "蝴蝶", sources: [.hanziLookup], wrongCount: 1)
        let lookupOnly = DictationWord(id: "l1", text: "坏", sources: [.hanziLookup], wrongCount: 0)
        let lookupMergedLesson = DictationWord(id: "l2", text: "暖和", lessonId: "les-1", sources: [.lessonImport, .hanziLookup], wrongCount: 0)
        let lessonOnly = DictationWord(id: "c1", text: "早晨", lessonId: "les-1", sources: [.lessonImport], wrongCount: 0)
        let homeworkManual = DictationWord(id: "c2", text: "眼疾手快", sources: [.homeworkPinyin], wrongCount: 0)

        #expect(errorBySource.displaySource == .error)
        #expect(errorBySource.displaySource.rawValue == "错词")
        #expect(errorByWrongCount.displaySource == .error)
        #expect(lookupOnly.displaySource == .lookup)
        #expect(lookupOnly.displaySource.rawValue == "查词")
        #expect(lookupMergedLesson.displaySource == .lookup)
        #expect(lessonOnly.displaySource == .lesson)
        #expect(lessonOnly.displaySource.rawValue == "课内")
        #expect(homeworkManual.displaySource == .lesson)
    }

    @Test("DictationWordSourceSummary resolves answer-safe source labels for dictation and word bank")
    func dictationWordSourceSummaryResolution() {
        let lesson11 = DictationLesson(
            id: "les-11",
            lessonNo: 11,
            title: "第11课 蟋蟀的住宅",
            scheduledDay: today
        )

        let errorWord = DictationWord(
            id: "w-err",
            text: "住宅",
            lessonId: "les-11",
            sources: [.lessonImport, .dictationError],
            wrongCount: 2
        )
        let errorSummary = DictationWordSourceSummary.resolve(
            poolWord: errorWord,
            lesson: lesson11,
            isReview: true,
            isPest: true
        )
        #expect(errorSummary.category == .error)
        #expect(errorSummary.badgeLabel == "错词 · 错2")
        #expect(errorSummary.prefixedDetailLabel == "来源：默写错词（错 2 次） · 第11课")
        #expect(!errorSummary.prefixedDetailLabel.contains("蟋蟀"))
        #expect(!errorSummary.prefixedDetailLabel.contains("住宅"))
        #expect(errorSummary.isPest)

        let lookupWord = DictationWord(
            id: "w-lkp",
            text: "蝴蝶",
            coreChar: "蝶",
            lessonId: "les-11",
            sources: [.hanziLookup],
            wrongCount: 0
        )
        let lookupSummary = DictationWordSourceSummary.resolve(poolWord: lookupWord, lesson: lesson11)
        #expect(lookupSummary.category == .lookup)
        #expect(lookupSummary.badgeLabel == "查词")
        #expect(lookupSummary.prefixedDetailLabel == "来源：问生字查词 · 第11课")
        #expect(!lookupSummary.prefixedDetailLabel.contains("蝶"))

        let lookupStandalone = DictationWord(
            id: "w-lkp2",
            text: "骄傲",
            coreChar: "傲",
            sources: [.hanziLookup],
            wrongCount: 0
        )
        #expect(DictationWordSourceSummary.resolve(poolWord: lookupStandalone, lesson: nil).prefixedDetailLabel == "来源：问生字查词")

        let manualWord = DictationWord(
            id: "w-man",
            text: "眼疾手快",
            sources: [.homeworkPinyin],
            wrongCount: 0
        )
        #expect(DictationWordSourceSummary.resolve(poolWord: manualWord, lesson: nil).prefixedDetailLabel == "来源：自主录入")

        let lessonNewPrompt = DictationWordSourceSummary.resolve(poolWord: nil, lesson: lesson11, isReview: false)
        #expect(lessonNewPrompt.category == .lesson)
        #expect(lessonNewPrompt.prefixedDetailLabel == "来源：课内 · 第11课")
        #expect(!lessonNewPrompt.prefixedDetailLabel.contains("住宅"))

        let lessonReviewPrompt = DictationWordSourceSummary.resolve(
            poolWord: DictationWord(id: "w-les", text: "早晨", lessonId: "les-11", sources: [.lessonImport], wrongCount: 0),
            lesson: lesson11,
            isReview: true
        )
        #expect(lessonReviewPrompt.prefixedDetailLabel == "来源：课内 · 第11课 · 复习")
    }

    @Test("dailyFocusedRecitationIds caps visible 今日必背 to daily quota and shrinks as child completes items")
    func dailyFocusedRecitationCap() {
        let allDue = ["p1", "p2", "p3", "p4", "p5"]

        // Start of day: cap to first 2 earliest-due poems
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: allDue, completedTodayIds: []) == ["p1", "p2"])

        // After finishing 1 poem: only 1 remaining slot today (does not pull in p3)
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: allDue, completedTodayIds: ["p1"]) == ["p2"])

        // After finishing 2 poems: today's quota is complete (0 remaining)
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: allDue, completedTodayIds: ["p1", "p2"]).isEmpty)

        // Practicing a voluntary non-due poem still counts toward today's calm daily rhythm
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: allDue, completedTodayIds: ["other"]) == ["p1"])
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: allDue, completedTodayIds: ["other1", "other2"]).isEmpty)

        // When fewer than 2 items are due, returns only what's due
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: ["p1"], completedTodayIds: []) == ["p1"])
        #expect(EbbinghausScheduler.dailyFocusedRecitationIds(allDueIds: ["p1"], completedTodayIds: ["p1"]).isEmpty)
    }

    @Test("Exercise first-try correct graduates to mastered and workout uses displayLabel")
    func exerciseFirstTryMasteryAndDisplayLabel() {
        let day = StudyDay(year: 2026, month: 12, day: 28)
        let pyItem = LessonPinyinItem(char: "臂", word: "手臂", pinyin: "bì")
        let exercise = DictationExercise.pinyin(item: pyItem)
        var exWord = DictationWord(
            id: "w-ex-1",
            text: exercise.text,
            lessonId: "ls-d11",
            sources: [.lessonImport],
            status: .active,
            srsStage: 0,
            nextReviewDay: day,
            wrongCount: 0
        )
        exWord.exercise = exercise

        let outcome = EbbinghausScheduler.applyDictationResults(
            words: [exWord],
            attempts: [DictationAttemptInput(text: exercise.text, isWrong: false, lessonId: "ls-d11", exercise: exercise)],
            today: day,
            sessionId: "sess-ex-1"
        )
        let updated = outcome.updatedWords.first(where: { $0.id == "w-ex-1" })
        #expect(updated?.status == .mastered)
        #expect(updated?.nextReviewDay == nil)

        let lesson = DictationLesson(
            id: "ls-d11",
            lessonNo: 11,
            textbookLessonNo: 14,
            displayLabel: "第14课《搭船的鸟》",
            title: "搭船的鸟",
            scheduledDay: day,
            mode: .wordList,
            words: [LessonWordEntry(text: "母亲")]
        )
        let workout = EbbinghausScheduler.buildWorkout(lessons: [lesson], words: [], today: day)
        let prompt = workout.words.first(where: { $0.text == "母亲" })
        #expect(prompt?.reason.contains("第14课") == true)
        #expect(prompt?.reason.contains("第11课") == false)
    }
}
