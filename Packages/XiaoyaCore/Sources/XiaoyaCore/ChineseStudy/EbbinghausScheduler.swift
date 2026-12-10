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
    /// Computes today's due review list sorted by `(overdueDays desc, wrongCount desc, sourceWeight desc, text asc)`.
    public static func dueReviewQueue(
        words: [DictationWord],
        today: StudyDay,
        rules: DictationRules = DictationRules()
    ) -> DueReviewQueueResult {
        let safeRules = rules.sanitized()
        let due = words.filter { word in
            guard word.status == .active else { return false }
            guard let nextDay = word.nextReviewDay else { return true }
            return nextDay <= today
        }.sorted { lhs, rhs in
            let overL = lhs.nextReviewDay.map { today.daysSince($0) } ?? 0
            let overR = rhs.nextReviewDay.map { today.daysSince($0) } ?? 0
            if overL != overR { return overL > overR }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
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

    /// Combines active pest words, today's `.wordList` lesson words, due Ebbinghaus words,
    /// and gentle auto-fill up to `[dailyTargetMin, dailyTargetMax]` (default 10–20 words).
    public static func buildTodayDictationQueue(
        lessons: [DictationLesson],
        words: [DictationWord],
        today: StudyDay,
        rules: DictationRules = DictationRules(),
        activePestKeys: Set<String> = []
    ) -> [TodayDictationPrompt] {
        let safe = rules.sanitized()
        let wordByText = Dictionary(words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let due = dueReviewQueue(words: words, today: today, rules: safe).active
        var seen = Set<String>()
        var result: [TodayDictationPrompt] = []

        // Priority 1: Active stubborn-word caterpillars (pests)
        if !activePestKeys.isEmpty {
            let pestWords = words
                .filter { $0.status == .active && activePestKeys.contains($0.text) }
                .sorted { lhs, rhs in
                    if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                    return lhs.text < rhs.text
                }
            for w in pestWords {
                guard result.count < safe.dailyTargetMax else { break }
                guard seen.insert(w.text).inserted else { continue }
                result.append(TodayDictationPrompt(
                    text: w.text,
                    poolWordId: w.id,
                    lessonId: w.lessonId,
                    isSupplement: false
                ))
            }
        }

        // Priority 2: Today's scheduled wordList lessons
        let todayWordListLessons = lessons
            .filter { $0.scheduledDay == today && $0.mode == .wordList && $0.status != .skipped }
            .sorted { $0.lessonNo < $1.lessonNo }

        for lesson in todayWordListLessons {
            for entry in lesson.words {
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, seen.insert(text).inserted else { continue }
                let existingPool = wordByText[text]
                result.append(TodayDictationPrompt(
                    text: text,
                    poolWordId: existingPool?.id,
                    lessonId: lesson.id,
                    isSupplement: entry.isSupplement
                ))
            }
        }

        // Priority 3: Due Ebbinghaus words (capped by dailyTargetMax)
        for word in due {
            guard result.count < safe.dailyTargetMax else { break }
            guard seen.insert(word.text).inserted else { continue }
            result.append(TodayDictationPrompt(
                text: word.text,
                poolWordId: word.id,
                lessonId: word.lessonId,
                isSupplement: false
            ))
        }

        // Priority 4: Gentle daily auto-fill up to dailyTargetMin from remaining active words
        // Skip words already advanced today AND words bound to future scheduled lessons (一课一天，不混课，周日不泄词)
        if result.count < safe.dailyTargetMin {
            let futureLessonIds = Set(
                lessons
                    .filter { $0.scheduledDay > today && $0.status != .completed && $0.status != .skipped }
                    .map(\.id)
            )
            let remaining = words
                .filter { word in
                    guard word.status == .active, word.lastAdvancedDay != today, !seen.contains(word.text) else {
                        return false
                    }
                    if let lid = word.lessonId, futureLessonIds.contains(lid) {
                        return false
                    }
                    return true
                }
                .sorted { lhs, rhs in
                    if lhs.srsStage != rhs.srsStage { return lhs.srsStage < rhs.srsStage }
                    if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                    let lDay = lhs.nextReviewDay?.rawValue ?? "9999-12-31"
                    let rDay = rhs.nextReviewDay?.rawValue ?? "9999-12-31"
                    if lDay != rDay { return lDay < rDay }
                    return lhs.text < rhs.text
                }
            for word in remaining {
                guard result.count < safe.dailyTargetMin, result.count < safe.dailyTargetMax else { break }
                guard seen.insert(word.text).inserted else { continue }
                result.append(TodayDictationPrompt(
                    text: word.text,
                    poolWordId: word.id,
                    lessonId: word.lessonId,
                    isSupplement: true
                ))
            }
        }

        return result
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
                    // Single-day idempotency: never double-advance the same word on the same calendar day.
                    if word.lastAdvancedDay == today {
                        sessionItems.append(DictationSessionItem(
                            wordId: word.id,
                            text: text,
                            kidWrong: false,
                            prevStage: prevStage,
                            nextStage: word.srsStage,
                            nextReviewDay: word.nextReviewDay,
                            advancedToday: false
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
