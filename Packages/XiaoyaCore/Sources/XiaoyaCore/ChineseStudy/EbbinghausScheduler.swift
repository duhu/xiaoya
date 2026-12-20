import Foundation

public struct DueReviewQueueResult: Equatable, Sendable {
    public let active: [DictationWord]
    public let totalDue: Int
    public let deferredCount: Int

    public init(active: [DictationWord], totalDue: Int, deferredCount: Int) {
        self.active = active
        self.totalDue = totalDue
        self.deferredCount = deferredCount
    }
}

public struct DictationBatchOutcome: Equatable, Sendable {
    public let updatedWords: [DictationWord]
    public let sessionItems: [DictationSessionItem]
    public let newEvents: [DictationWordEvent]

    public init(
        updatedWords: [DictationWord],
        sessionItems: [DictationSessionItem],
        newEvents: [DictationWordEvent]
    ) {
        self.updatedWords = updatedWords
        self.sessionItems = sessionItems
        self.newEvents = newEvents
    }
}

public struct ParentOverrideOutcome: Equatable, Sendable {
    public let updatedWord: DictationWord
    public let updatedSessionItem: DictationSessionItem
    public let newEvent: DictationWordEvent

    public init(
        updatedWord: DictationWord,
        updatedSessionItem: DictationSessionItem,
        newEvent: DictationWordEvent
    ) {
        self.updatedWord = updatedWord
        self.updatedSessionItem = updatedSessionItem
        self.newEvent = newEvent
    }
}

/// Pure Ebbinghaus scheduler, daily idempotent progression, parent rollback, and dynamic pause calculator.
public enum EbbinghausScheduler {
    public static func isPureHanziLookup(_ word: DictationWord) -> Bool {
        Set(word.sources) == [.hanziLookup] && word.wrongCount == 0 && word.srsStage == 0
    }

    public static func reviewPriorityTier(_ word: DictationWord) -> Int {
        let srcs = Set(word.sources)
        if word.wrongCount > 0 || srcs.contains(.dictationError) { return 0 }
        if srcs.contains(.homeworkPinyin) || srcs.contains(.readingBook) { return 1 }
        if word.srsStage > 0 { return 2 }
        return 3
    }

    /// Computes today's due review list sorted by `(tier asc, wrongCount desc, overdueDays desc, sourceWeight desc, text asc)`.
    public static func dueReviewQueue(
        words: [DictationWord],
        today: StudyDay,
        rules: DictationRules = DictationRules()
    ) -> DueReviewQueueResult {
        let safeRules = rules.sanitized()
        let due = words.filter { word in
            guard word.status == .active else { return false }
            guard !isPureHanziLookup(word) else { return false }
            guard let nextDay = word.nextReviewDay else {
                let srcs = Set(word.sources)
                return word.wrongCount > 0 || word.srsStage > 0 || !srcs.isSubset(of: [.lessonImport, .hanziLookup])
            }
            return nextDay <= today
        }.sorted { lhs, rhs in
            let tierL = reviewPriorityTier(lhs)
            let tierR = reviewPriorityTier(rhs)
            if tierL != tierR { return tierL < tierR }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
            let overL = lhs.nextReviewDay.map { today.daysSince($0) } ?? 0
            let overR = rhs.nextReviewDay.map { today.daysSince($0) } ?? 0
            if overL != overR { return overL > overR }
            if lhs.maxSourceWeight != rhs.maxSourceWeight { return lhs.maxSourceWeight > rhs.maxSourceWeight }
            return lhs.text < rhs.text
        }

        let limit = safeRules.dailyReviewLimit
        let active = limit > 0 ? Array(due.prefix(limit)) : due
        return DueReviewQueueResult(
            active: active,
            totalDue: due.count,
            deferredCount: max(0, due.count - active.count)
        )
    }

    public static func buildTodayDictationQueue(
        lessons: [DictationLesson], words: [DictationWord], today: StudyDay,
        rules: DictationRules = DictationRules(), activePestKeys: Set<String> = []
    ) -> [TodayDictationPrompt] {
        buildWorkout(lessons: lessons, words: words, today: today, rules: rules, activePestKeys: activePestKeys).words
    }

    private static func isActiveDueReview(_ word: DictationWord?, today: StudyDay) -> Bool {
        guard let word, word.status == .active else { return false }
        guard !isPureHanziLookup(word) else { return false }
        guard let nextDay = word.nextReviewDay else {
            return word.wrongCount > 0 || word.srsStage > 0
        }
        guard nextDay <= today else { return false }
        return word.wrongCount > 0 || word.srsStage > 0 || !Set(word.sources).isSubset(of: [.lessonImport, .hanziLookup])
    }

    /// True for brand-new unlearned textbook vocabulary bound to a pending/skipped lesson (regardless of stale nextReviewDay).
    public static func isUntouchedBoundLessonWord(
        _ word: DictationWord,
        lessonById: [String: DictationLesson]
    ) -> Bool {
        guard let lid = word.lessonId, let lesson = lessonById[lid] else { return false }
        guard word.wrongCount == 0, word.srsStage == 0, word.lastAdvancedDay == nil else { return false }
        guard Set(word.sources).isSubset(of: [.lessonImport, .hanziLookup]) else { return false }
        return lesson.status != .completed
    }

    /// Builds a workout containing ONLY words pinned by parent/user for `today`.
    public static func buildPinnedOnlyWorkout(
        words: [DictationWord],
        today: StudyDay
    ) -> DictationWorkout {
        var workout = DictationWorkout()
        var seen = Set<String>()
        let pinned = words
            .filter { $0.pinnedDay == today && $0.status != .ignored }
            .sorted { lhs, rhs in
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lhs.srsStage != rhs.srsStage { return lhs.srsStage < rhs.srsStage }
                return lhs.text < rhs.text
            }
        for word in pinned {
            guard seen.insert(word.text).inserted else { continue }
            if let exercise = word.exercise {
                workout.append(exercise, isReview: isActiveDueReview(word, today: today), isPinned: true)
            } else {
                workout.words.append(.init(
                    text: word.text,
                    poolWordId: word.id,
                    lessonId: word.lessonId,
                    isReview: isActiveDueReview(word, today: today),
                    isPinned: true
                ))
            }
        }
        return workout
    }

    /// Keep all P0 pinned words and today's lesson questions. Only additional reviews consume the shared review allowance.
    public static func buildWorkout(
        lessons: [DictationLesson], words: [DictationWord], today: StudyDay,
        rules: DictationRules = DictationRules(), activePestKeys: Set<String> = []
    ) -> DictationWorkout {
        let safe = rules.sanitized()
        let byText = Dictionary(words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let lessonById = Dictionary(lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var workout = DictationWorkout()

        // P0: Explicitly pinned words for today (always included, uncapped).
        let pinnedWords = words
            .filter { $0.pinnedDay == today && $0.status != .ignored }
            .sorted { lhs, rhs in
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lhs.srsStage != rhs.srsStage { return lhs.srsStage < rhs.srsStage }
                return lhs.text < rhs.text
            }
        for word in pinnedWords {
            guard seen.insert(word.text).inserted else { continue }
            if let exercise = word.exercise {
                workout.append(exercise, isReview: isActiveDueReview(word, today: today), isPinned: true)
            } else {
                workout.words.append(.init(
                    text: word.text,
                    poolWordId: word.id,
                    lessonId: word.lessonId,
                    isReview: isActiveDueReview(word, today: today),
                    isPinned: true
                ))
            }
        }

        // P1: Today's scheduled lessons.
        let scheduled = lessons.filter {
            $0.scheduledDay == today
                && $0.status != .skipped
                && !($0.status == .completed && $0.completedDay != nil && $0.completedDay! < today)
        }
            .sorted { ($0.lessonNo, $0.id) < ($1.lessonNo, $1.id) }
        for lesson in scheduled {
            if lesson.mode == .wordList {
                for entry in lesson.words {
                    let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, seen.insert(text).inserted else { continue }
                    let poolWord = byText[text]
                    workout.words.append(.init(
                        text: text,
                        poolWordId: poolWord?.id,
                        lessonId: lesson.id,
                        isSupplement: entry.isSupplement,
                        isReview: isActiveDueReview(poolWord, today: today)
                    ))
                }
            }
            for item in lesson.pinyinItems {
                let ex = DictationExercise.pinyin(item: item)
                if seen.insert(ex.text).inserted {
                    workout.append(ex, isReview: isActiveDueReview(byText[ex.text], today: today))
                }
            }
            for item in lesson.polyphoneItems {
                let question = DictationPolyphoneQuestion(item: item)
                if seen.insert(question.id).inserted {
                    workout.append(.polyphone(item: item, mode: question.mode), isReview: isActiveDueReview(byText[question.id], today: today))
                }
            }
        }

        // P2: Due reviews (tiered: real wrong words first, excluding pure hanzi lookups & untouched bound lesson words).
        var uncapped = safe
        uncapped.dailyReviewLimit = 0
        let reviewCandidates = words.filter {
            !seen.contains($0.text)
                && !isUntouchedBoundLessonWord($0, lessonById: lessonById)
                && !isPureHanziLookup($0)
        }
        let due = dueReviewQueue(words: reviewCandidates, today: today, rules: uncapped)
        var priority: [TodayDictationPrompt] = []
        var reviews = 0
        for word in due.active {
            if safe.dailyReviewLimit > 0 && reviews >= safe.dailyReviewLimit { break }
            guard seen.insert(word.text).inserted else { continue }
            if let exercise = word.exercise {
                workout.append(exercise, isReview: true)
            } else {
                if word.wrongCount == 0 && workout.words.count + priority.count >= safe.dailyTargetMax { continue }
                let prompt = TodayDictationPrompt(text: word.text, poolWordId: word.id, lessonId: word.lessonId, isReview: true)
                if activePestKeys.contains(word.text) { priority.append(prompt) }
                else { workout.words.append(prompt) }
            }
            reviews += 1
        }
        workout.words.insert(contentsOf: priority, at: 0)

        // P3: Only unused, non-error, non-pure-lookup vocabulary with a scheduled review day may fill a short list.
        if workout.words.count < safe.dailyTargetMin {
            let future = Set(lessons.filter {
                $0.scheduledDay > today && $0.status != .completed && $0.status != .skipped
            }.map(\.id))
            let remaining = words.filter { word in
                word.exercise == nil && word.wrongCount == 0 && word.status == .active &&
                !isPureHanziLookup(word) && !isUntouchedBoundLessonWord(word, lessonById: lessonById) &&
                word.lastAdvancedDay != today && !seen.contains(word.text) &&
                (word.nextReviewDay.map { $0 > today } ?? false) && !future.contains(word.lessonId ?? "")
            }.sorted { lhs, rhs in
                if lhs.srsStage != rhs.srsStage { return lhs.srsStage < rhs.srsStage }
                if lhs.nextReviewDay != rhs.nextReviewDay { return (lhs.nextReviewDay ?? today) < (rhs.nextReviewDay ?? today) }
                return lhs.text < rhs.text
            }
            for word in remaining.prefix(safe.dailyTargetMin - workout.words.count) {
                workout.words.append(.init(text: word.text, poolWordId: word.id,
                                           lessonId: word.lessonId, isSupplement: true))
            }
        }
        return workout
    }

    /// Builds a lesson-scoped workout from one or more user-selected lessons (ordered by lesson number).
    /// When `today` is provided, also overlays today's genuine due reviews (wrong words, consolidating words,
    /// and non-lesson lookup/manual words) while excluding untouched brand-new vocabulary from other unselected lessons.
    public static func buildLessonWorkout(
        lessons: [DictationLesson],
        words: [DictationWord],
        today: StudyDay? = nil,
        rules: DictationRules = DictationRules(),
        activePestKeys: Set<String> = [],
        allLessons: [DictationLesson] = []
    ) -> DictationWorkout {
        let byText = Dictionary(words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let allLessonById = Dictionary((allLessons.isEmpty ? lessons : allLessons).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var workout = DictationWorkout()
        let ordered = lessons.sorted { ($0.lessonNo, $0.scheduledDay, $0.id) < ($1.lessonNo, $1.scheduledDay, $1.id) }
        let chosenLessonIds = Set(ordered.map(\.id))
        for lesson in ordered {
            if lesson.mode == .wordList {
                for entry in lesson.words {
                    let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, seen.insert(text).inserted else { continue }
                    let poolWord = byText[text]
                    let dueReview = today.map { isActiveDueReview(poolWord, today: $0) } ?? false
                    workout.words.append(.init(
                        text: text,
                        poolWordId: poolWord?.id,
                        lessonId: lesson.id,
                        isSupplement: entry.isSupplement,
                        isReview: dueReview
                    ))
                }
            }
            for item in lesson.pinyinItems {
                let ex = DictationExercise.pinyin(item: item)
                if seen.insert(ex.text).inserted {
                    let dueReview = today.map { isActiveDueReview(byText[ex.text], today: $0) } ?? false
                    workout.append(ex, isReview: dueReview)
                }
            }
            for item in lesson.polyphoneItems {
                let question = DictationPolyphoneQuestion(item: item)
                if seen.insert(question.id).inserted {
                    let dueReview = today.map { isActiveDueReview(byText[question.id], today: $0) } ?? false
                    workout.append(.polyphone(item: item, mode: question.mode), isReview: dueReview)
                }
            }
        }

        if let today {
            let safe = rules.sanitized()
            let reviewCandidates = words.filter { word in
                guard !seen.contains(word.text) else { return false }
                guard !isPureHanziLookup(word) else { return false }
                if isUntouchedBoundLessonWord(word, lessonById: allLessonById) {
                    return false
                }
                let isUntouchedOtherLessonWord =
                    word.wrongCount == 0
                    && word.srsStage == 0
                    && word.lastAdvancedDay == nil
                    && word.lessonId != nil
                    && !chosenLessonIds.contains(word.lessonId ?? "")
                    && Set(word.sources).isSubset(of: [.lessonImport, .hanziLookup])
                return !isUntouchedOtherLessonWord
            }
            var uncapped = safe
            uncapped.dailyReviewLimit = 0
            let due = dueReviewQueue(words: reviewCandidates, today: today, rules: uncapped)
            var priority: [TodayDictationPrompt] = []
            var reviews = 0
            for word in due.active {
                if safe.dailyReviewLimit > 0 && reviews >= safe.dailyReviewLimit { break }
                guard seen.insert(word.text).inserted else { continue }
                if let exercise = word.exercise {
                    workout.append(exercise, isReview: true)
                } else {
                    if word.wrongCount == 0 && workout.words.count + priority.count >= safe.dailyTargetMax { continue }
                    let prompt = TodayDictationPrompt(
                        text: word.text,
                        poolWordId: word.id,
                        lessonId: word.lessonId,
                        isReview: true
                    )
                    if activePestKeys.contains(word.text) { priority.append(prompt) }
                    else { workout.words.append(prompt) }
                }
                reviews += 1
            }
            workout.words.insert(contentsOf: priority, at: 0)
        }

        return workout
    }

    /// Caps today's visible mandatory recitation targets to a calm, achievable daily quota
    /// (default: 2 items/day, counting items already practiced today) so accumulated curve-due
    /// poems never overwhelm the child with a long list of "今日必背" badges.
    public static func dailyFocusedRecitationIds(
        allDueIds: [String],
        completedTodayIds: Set<String>,
        dailyLimit: Int = 2
    ) -> [String] {
        let safeLimit = max(1, dailyLimit)
        let remainingSlots = max(0, safeLimit - completedTodayIds.count)
        guard remainingSlots > 0 else { return [] }
        return Array(allDueIds.filter { !completedTodayIds.contains($0) }.prefix(remainingSlots))
    }

    /// Counts how many genuine due review items were deferred by `dailyReviewLimit` (or `dailyTargetMax` for non-errors)
    /// when building `workout`, so UI can transparently explain deferred batches.
    public static func deferredDueReviewCount(
        lessons: [DictationLesson],
        words: [DictationWord],
        today: StudyDay,
        workout: DictationWorkout
    ) -> Int {
        let lessonById = Dictionary(lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var included = Set(workout.words.map(\.text))
        for py in workout.pinyin {
            included.insert(DictationExercise.pinyin(item: py).text)
        }
        for poly in workout.polyphones {
            included.insert(DictationExercise.polyphone(item: poly.item, mode: poly.mode).text)
        }
        return words.filter { word in
            guard word.status == .active else { return false }
            guard (word.nextReviewDay ?? today) <= today else { return false }
            guard !included.contains(word.text) else { return false }
            guard !isUntouchedBoundLessonWord(word, lessonById: lessonById) else { return false }
            return isActiveDueReview(word, today: today)
        }.count
    }

    /// Applies dictation grading with single-day idempotent progression and lesson-pool boundary rules.
    public static func applyDictationResults(
        words: [DictationWord],
        attempts: [DictationAttemptInput],
        today: StudyDay,
        sessionId: String,
        rules: DictationRules = DictationRules(),
        idGenerator: () -> String = { UUID().uuidString }
    ) -> DictationBatchOutcome {
        let safeRules = rules.sanitized()
        let intervals = safeRules.ebbinghausIntervalsDays
        let firstInterval = intervals[0]

        var updated = words
        var indexByText: [String: Int] = [:]
        for (idx, word) in updated.enumerated() {
            indexByText[word.text] = idx
        }

        var sessionItems: [DictationSessionItem] = []
        var newEvents: [DictationWordEvent] = []

        for attempt in attempts {
            let text = attempt.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            if attempt.isWrong {
                let nextDay = safeRules.eveningRetestNewErrors ? today : today.addingDays(firstInterval)
                if let idx = indexByText[text] {
                    var word = updated[idx]
                    let prevStage = word.srsStage
                    word.status = .active
                    word.srsStage = resetStage(from: word.srsStage, policy: safeRules.wrongResetPolicy)
                    word.nextReviewDay = nextDay
                    if let pin = word.pinnedDay, pin <= today {
                        word.pinnedDay = nil
                    }
                    word.wrongCount += 1
                    word.correctStreak = 0
                    word.lastWrongDay = today
                    if word.lastAdvancedDay == today {
                        word.lastAdvancedDay = nil
                    }
                    if !word.sources.contains(.dictationError) {
                        word.sources.append(.dictationError)
                    }
                    updated[idx] = word
                    newEvents.append(DictationWordEvent(
                        id: idGenerator(),
                        wordId: word.id,
                        eventDay: today,
                        sourceType: .dictationError,
                        note: "今日默写错字",
                        refSessionId: sessionId
                    ))
                    sessionItems.append(DictationSessionItem(
                        wordId: word.id,
                        text: text,
                        kidWrong: true,
                        prevStage: prevStage,
                        nextStage: word.srsStage,
                        nextReviewDay: nextDay,
                        advancedToday: false
                    ))
                } else {
                    let wordId = idGenerator()
                    let newWord = DictationWord(
                        id: wordId,
                        text: text,
                        lessonId: attempt.lessonId,
                        sources: [.dictationError],
                        status: .active,
                        srsStage: 0,
                        nextReviewDay: nextDay,
                        lastAdvancedDay: nil,
                        wrongCount: 1,
                        correctStreak: 0,
                        lastWrongDay: today
                    )
                    indexByText[text] = updated.count
                    updated.append(newWord)
                    newEvents.append(DictationWordEvent(
                        id: idGenerator(),
                        wordId: wordId,
                        eventDay: today,
                        sourceType: .dictationError,
                        note: "今日默写错字",
                        refSessionId: sessionId
                    ))
                    sessionItems.append(DictationSessionItem(
                        wordId: wordId,
                        text: text,
                        kidWrong: true,
                        prevStage: 0,
                        nextStage: 0,
                        nextReviewDay: nextDay,
                        advancedToday: false
                    ))
                }
            } else {
                if let idx = indexByText[text] {
                    var word = updated[idx]
                    let prevStage = word.srsStage
                    let hadPin = word.pinnedDay.map { $0 <= today } ?? false
                    if hadPin {
                        word.pinnedDay = nil
                    }
                    let isFirstTryLessonWord =
                        !safeRules.lessonCorrectEnterPool
                        && word.status == .active
                        && word.wrongCount == 0
                        && word.srsStage == 0
                        && word.lastAdvancedDay == nil
                        && word.exercise == nil
                        && Set(word.sources).isSubset(of: [.lessonImport])

                    // Same-day comeback: counts for today's score/lesson completion, but does not skip Stage 0.
                    if word.lastWrongDay == today {
                        word.nextReviewDay = today.addingDays(firstInterval)
                        updated[idx] = word
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: word.nextReviewDay,
                            advancedToday: false
                        ))
                    } else if word.status == .mastered {
                        // Pinned mastered word spot-check passed: stays mastered.
                        word.correctStreak += 1
                        word.lastAdvancedDay = today
                        word.nextReviewDay = nil
                        updated[idx] = word
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: nil,
                            advancedToday: false
                        ))
                    } else if word.lastAdvancedDay == today {
                        // Single-day idempotency: never double-advance the same word on the same calendar day.
                        if hadPin { updated[idx] = word }
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: word.nextReviewDay,
                            advancedToday: false
                        ))
                    } else if isFirstTryLessonWord {
                        word.status = .mastered
                        word.srsStage = intervals.count
                        word.correctStreak += 1
                        word.lastAdvancedDay = today
                        word.nextReviewDay = nil
                        updated[idx] = word
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: nil,
                            advancedToday: true
                        ))
                    } else {
                        let clampedStage = max(0, min(intervals.count - 1, word.srsStage))
                        let intervalDays = intervals[clampedStage]
                        let nextStage = min(intervals.count, word.srsStage + 1)
                        word.srsStage = nextStage
                        word.correctStreak += 1
                        word.lastAdvancedDay = today
                        if nextStage >= intervals.count {
                            word.status = .mastered
                            word.nextReviewDay = nil
                        } else {
                            word.status = .active
                            word.nextReviewDay = today.addingDays(intervalDays)
                        }
                        updated[idx] = word
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: word.nextReviewDay,
                            advancedToday: true
                        ))
                    }
                } else if safeRules.lessonCorrectEnterPool {
                    let wordId = idGenerator()
                    let nextDay = today.addingDays(firstInterval)
                    let newWord = DictationWord(
                        id: wordId,
                        text: text,
                        lessonId: attempt.lessonId,
                        sources: [.lessonImport],
                        status: intervals.count <= 1 ? .mastered : .active,
                        srsStage: 1,
                        nextReviewDay: intervals.count <= 1 ? nil : nextDay,
                        lastAdvancedDay: today,
                        wrongCount: 0,
                        correctStreak: 1,
                        lastWrongDay: nil
                    )
                    indexByText[text] = updated.count
                    updated.append(newWord)
                    sessionItems.append(DictationSessionItem(
                        wordId: wordId,
                        text: text,
                        kidWrong: false,
                        prevStage: 0,
                        nextStage: 1,
                        nextReviewDay: newWord.nextReviewDay,
                        advancedToday: true
                    ))
                } else {
                    // Lesson-only correct word does not bloat the unfamiliar review pool by default.
                    sessionItems.append(DictationSessionItem(
                        wordId: nil,
                        text: text,
                        kidWrong: false,
                        prevStage: nil,
                        nextStage: nil,
                        nextReviewDay: nil,
                        advancedToday: false
                    ))
                }
            }
            if let exercise = attempt.exercise {
                sessionItems[sessionItems.count - 1].exercise = exercise
                if let index = indexByText[text] { updated[index].exercise = exercise }
            }
        }

        return DictationBatchOutcome(
            updatedWords: updated,
            sessionItems: sessionItems,
            newEvents: newEvents
        )
    }

    /// Parent catches a missed error on paper: rolls back today's advance and resets to review stage.
    public static func applyParentOverrideWrong(
        existingWord: DictationWord?,
        sessionItem: DictationSessionItem,
        today: StudyDay,
        sessionId: String,
        rules: DictationRules = DictationRules(),
        newWordId: () -> String = { UUID().uuidString },
        newEventId: () -> String = { UUID().uuidString }
    ) -> ParentOverrideOutcome {
        let safeRules = rules.sanitized()
        let firstInterval = safeRules.ebbinghausIntervalsDays[0]
        let nextDay = safeRules.eveningRetestNewErrors ? today : today.addingDays(firstInterval)

        var word: DictationWord
        if var existing = existingWord {
            let baseStage = sessionItem.advancedToday ? (sessionItem.prevStage ?? existing.srsStage) : existing.srsStage
            existing.status = .active
            existing.srsStage = resetStage(from: baseStage, policy: safeRules.wrongResetPolicy)
            existing.nextReviewDay = nextDay
            existing.wrongCount += 1
            existing.correctStreak = 0
            existing.lastWrongDay = today
            if existing.lastAdvancedDay == today {
                existing.lastAdvancedDay = nil
            }
            if !existing.sources.contains(.dictationError) {
                existing.sources.append(.dictationError)
            }
            word = existing
        } else {
            word = DictationWord(
                id: sessionItem.wordId ?? newWordId(),
                text: sessionItem.text,
                sources: [.dictationError],
                status: .active,
                srsStage: 0,
                nextReviewDay: nextDay,
                lastAdvancedDay: nil,
                wrongCount: 1,
                correctStreak: 0,
                lastWrongDay: today
            )
        }

        word.exercise = sessionItem.exercise
        var updatedItem = sessionItem
        updatedItem.parentOverrideWrong = true
        updatedItem.nextStage = word.srsStage
        updatedItem.nextReviewDay = nextDay

        let event = DictationWordEvent(
            id: newEventId(),
            wordId: word.id,
            eventDay: today,
            sourceType: .parentOverrideWrong,
            note: "家长复核补标漏勾错词",
            refSessionId: sessionId
        )

        return ParentOverrideOutcome(
            updatedWord: word,
            updatedSessionItem: updatedItem,
            newEvent: event
        )
    }

    /// Computes writing pause duration scaled by word character count (`base + max(1, count) * perChar`).
    public static func dynamicPauseSeconds(for wordText: String, rules: DictationRules = DictationRules()) -> Int {
        let safeRules = rules.sanitized()
        let count = max(1, wordText.trimmingCharacters(in: .whitespacesAndNewlines).count)
        return safeRules.pauseBaseSec + count * safeRules.pausePerCharSec
    }

    private static func resetStage(from stage: Int, policy: WrongResetPolicy) -> Int {
        switch policy {
        case .resetToZero:
            return 0
        case .stepBackTwo:
            return max(0, stage - 2)
        }
    }
}
