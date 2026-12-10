import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Chinese Study Ebbinghaus, Hanzi Merge & 25-Point Handwriting Pure Logic")
struct ChineseStudyLogicTests {
    private let today = StudyDay(year: 2026, month: 12, day: 9)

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
        #expect(queue.active.map(\.id) == ["w-overdue", "w-due-manywrong", "w-due-error"])
    }

    @Test("Ebbinghaus 6-stage progression follows 1/2/4/7/15/30 and enforces single-day idempotent advance")
    func ebbinghausProgressionAndIdempotency() {
        let initial = [
            DictationWord(id: "w1", text: "暴风雨", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 1)
        ]
        let rules = DictationRules(ebbinghausIntervalsDays: [1, 2, 4, 7, 15, 30])

        // First correct pass today -> advances 0 -> 1 (+1 day)
        let pass1 = EbbinghausScheduler.applyDictationResults(
            words: initial,
            attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
            today: today,
            sessionId: "s1",
            rules: rules
        )
        #expect(pass1.updatedWords[0].srsStage == 1)
        #expect(pass1.updatedWords[0].nextReviewDay == today.addingDays(1))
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
        #expect(passSameDay.updatedWords[0].nextReviewDay == today.addingDays(1))
        #expect(passSameDay.sessionItems[0].advancedToday == false)

        // Progress through remaining stages on their due dates up to mastered
        var state = pass1.updatedWords
        let expectedIntervals = [2, 4, 7, 15, 30]
        var cursorDay = today.addingDays(1)
        for (offset, interval) in expectedIntervals.enumerated() {
            let step = EbbinghausScheduler.applyDictationResults(
                words: state,
                attempts: [DictationAttemptInput(text: "暴风雨", isWrong: false)],
                today: cursorDay,
                sessionId: "s-\(offset)",
                rules: rules
            )
            state = step.updatedWords
            let targetStage = offset + 2
            #expect(state[0].srsStage == targetStage)
            if targetStage == 6 {
                #expect(state[0].status == .mastered)
                #expect(state[0].nextReviewDay == nil)
            } else {
                #expect(state[0].status == .active)
                #expect(state[0].nextReviewDay == cursorDay.addingDays(interval))
                cursorDay = cursorDay.addingDays(interval)
            }
        }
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

        // 3. Brand new char maps to elementary 2-char word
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
            #expect(word.nextReviewDay == today)
        } else {
            Issue.record("Expected created mapped word 骄傲")
        }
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

    @Test("Daily auto dictation queue prioritizes active pests and auto-fills within 10..20 target")
    func dailyAutoQueueTenToTwentyAndPestPriority() {
        var words: [DictationWord] = []
        for idx in 0..<25 {
            words.append(DictationWord(
                id: "w\(idx)",
                text: String(format: "词语%02d", idx),
                sources: [.homeworkPinyin],
                status: .active,
                srsStage: idx % 4,
                nextReviewDay: idx < 2 ? today : today.addingDays(10),
                wrongCount: idx == 12 ? 4 : 0
            ))
        }
        let rules = DictationRules(dailyReviewLimit: 25, dailyTargetMin: 10, dailyTargetMax: 20)
        let queue = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [],
            words: words,
            today: today,
            rules: rules,
            activePestKeys: ["词语12"]
        )
        #expect(queue.count == 10)
        #expect(queue.first?.text == "词语12")

        // When all 25 words are due today, capped at dailyTargetMax = 20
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
        #expect(capped.count == 20)

        // Priority 4 auto-fill skips words already advanced today
        var withAdvanced = words
        for i in 2..<withAdvanced.count {
            withAdvanced[i].lastAdvancedDay = today
        }
        let noRepractice = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: [],
            words: withAdvanced,
            today: today,
            rules: rules,
            activePestKeys: []
        )
        #expect(noRepractice.count == 2)

        // Future scheduled lesson words must NEVER leak onto an off-day (e.g. Sunday rest/review day)
        let sunday = StudyDay(year: 2026, month: 12, day: 13)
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
}
