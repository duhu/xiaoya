import AppKit
import AVFoundation
import Foundation
import os
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

@MainActor
extension ChineseStudyController {
    // MARK: - 15-Day Final Exam Sprint Challenge

    var finalSprintScopeKey: String {
        scope?.ownerKey ?? "local"
    }

    var finalSprintClearedCount: Int {
        ChineseFinalSprintCatalog.allLevels.filter { finalSprintProgress(for: $0.day).isCleared }.count
    }

    var nextUnclearedFinalSprintDay: Int {
        ChineseFinalSprintCatalog.allLevels.first(where: { !finalSprintProgress(for: $0.day).isCleared })?.day ?? 15
    }

    func finalSprintProgress(for day: Int) -> ChineseFinalSprintDayProgress {
        finalSprintProgress[day] ?? ChineseFinalSprintDayProgress()
    }

    func openFinalSprintWorkspace() {
        stopDictationPlayback()
        stopRecitationPlayback()
        stopVoiceNoteCapture()
        screen = .finalSprint
    }

    func resolvedPinyin(for word: String) -> String {
        if let pool = snapshot.words.first(where: { $0.text == word }), !pool.pinyin.isEmpty {
            return pool.pinyin
        }
        return Self.lookupPinyin(for: word)
    }

    func matchingRecitationItem(for level: ChineseFinalSprintLevel) -> ChineseRecitationItem? {
        let target = level.recitation.matchTitle
        if let exact = recitationItems.first(where: { $0.title == target }) {
            return exact
        }
        let short = level.recitation.title
        return recitationItems.first(where: { $0.title.contains(short) || short.contains($0.title) })
    }

    func startFinalSprintDictation(day: Int, seasonWordsOnly: Bool = false) {
        guard let level = ChineseFinalSprintCatalog.level(for: day) else { return }
        let rawWords = seasonWordsOnly ? level.recitation.dictationWords : level.words
        guard !rawWords.isEmpty else { return }

        let wordByText = Dictionary(snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        var workout = DictationWorkout()
        workout.words = rawWords.map { text in
            let existing = wordByText[text]
            return TodayDictationPrompt(
                text: text,
                poolWordId: existing?.id,
                lessonId: existing?.lessonId,
                isSupplement: false,
                isReview: false,
                isPinned: false,
                bucket: .lesson,
                reason: "期末闯关·第\(day)天 \(level.name)"
            )
        }
        selectedFinalSprintDay = day
        activeFinalSprintDay = day
        activeFinalSprintSubKind = seasonWordsOnly ? "seasons" : "words"
        let title = seasonWordsOnly
            ? "期末闯关 · 第 \(day) 天四季词语"
            : "期末闯关 · 第 \(day) 天 \(level.name)"
        prepareDictation(
            workout,
            isComeback: false,
            lessonIds: [],
            lessonTitles: [title],
            isCustomLessons: true
        )
    }

    func openFinalSprintRecitation(day: Int, startWrite: Bool = false) {
        guard let level = ChineseFinalSprintCatalog.level(for: day),
              let matched = matchingRecitationItem(for: level) else { return }
        selectedFinalSprintDay = day
        openRecitationWorkspace(selectingId: matched.id)
        if startWrite {
            recitationMode = .fullWrite
        }
    }

    func toggleFinalSprintWordsDone(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.wordsDone.toggle()
        prog.wordsCompletedDay = prog.wordsDone ? snapshot.day.rawValue : nil
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.wordsDone ? "已打卡第 \(day) 天「\(level.name)」词语默写" : "已取消第 \(day) 天词语打卡")
        }
    }

    func toggleFinalSprintRecitationDone(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.recitationDone.toggle()
        prog.recitationCompletedDay = prog.recitationDone ? snapshot.day.rawValue : nil
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.recitationDone ? "已打卡第 \(day) 天\(level.recitation.shortLabel)背默" : "已取消第 \(day) 天背默打卡")
        }
    }

    func toggleFinalSprintParentSign(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.parentSigned.toggle()
        if prog.parentSigned {
            prog.parentSignedDay = snapshot.day.rawValue
            prog.wordsDone = true
            prog.recitationDone = true
            if prog.wordsCompletedDay == nil { prog.wordsCompletedDay = snapshot.day.rawValue }
            if prog.recitationCompletedDay == nil { prog.recitationCompletedDay = snapshot.day.rawValue }
        } else {
            prog.parentSignedDay = nil
        }
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.parentSigned ? "家长已签章通关：第 \(day) 天「\(level.name)」" : "已撤销第 \(day) 天家长签章")
        }
    }

    func recordFinalSprintDictationOutcome(day: Int, subKind: String?, total: Int, correct: Int, passed: Bool) {
        var prog = finalSprintProgress(for: day)
        if subKind == "seasons" {
            if passed {
                prog.recitationDone = true
                prog.recitationCompletedDay = snapshot.day.rawValue
            }
        } else {
            prog.wordsLastCorrect = correct
            prog.wordsLastTotal = total
            if passed {
                prog.wordsDone = true
                prog.wordsCompletedDay = snapshot.day.rawValue
            }
        }
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
    }

    func markFinalSprintRecitationCompletedIfMatched(title: String, day: String) {
        let matchedLevels = ChineseFinalSprintCatalog.allLevels.filter { level in
            level.recitation.matchTitle == title
                || title.contains(level.recitation.title)
                || level.recitation.title.contains(title)
        }
        guard !matchedLevels.isEmpty else { return }
        var changed = false
        for level in matchedLevels {
            var prog = finalSprintProgress(for: level.day)
            if !prog.recitationDone {
                prog.recitationDone = true
                prog.recitationCompletedDay = day
                finalSprintProgress[level.day] = prog
                changed = true
            }
        }
        if changed {
            ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        }
    }

    func loadDictationCalendar(startDay: StudyDay? = nil, days: Int = 28) async {
        guard scope != nil else { return }
        if let startDay {
            calendarStartDay = startDay
        }
        let targetStart = startDay ?? calendarStartDay
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        if let res = try? await pairing.fetchChineseDictationCalendar(
            startDay: targetStart,
            days: days,
            today: snapshot.day
        ) {
            dictationCalendar = res
            if calendarStartDay == nil, let parsed = StudyDay(res.startDay) {
                calendarStartDay = parsed
            }
        }
    }

    func startMissedLessonDictation(_ lessonId: String) {
        selectedDictationLessonIds = [lessonId]
        onlyPinnedDictationMode = false
        startDictation()
    }

    var activeDictationWorkout: DictationWorkout {
        if onlyPinnedDictationMode && !pinnedWordsForToday.isEmpty {
            return EbbinghausScheduler.buildPinnedOnlyWorkout(
                words: snapshot.words + (snapshot.exerciseReviews ?? []),
                today: snapshot.day
            )
        }
        let chosen = selectedDictationLessons
        if !chosen.isEmpty {
            return EbbinghausScheduler.buildLessonWorkout(
                lessons: chosen,
                words: snapshot.words + (snapshot.exerciseReviews ?? []),
                today: snapshot.day,
                rules: snapshot.rules,
                activePestKeys: Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey)),
                allLessons: snapshot.lessons
            )
        }
        return todayWorkout
    }

    /// Number of genuine due reviews deferred beyond `dailyReviewLimit` (or `dailyTargetMax` for non-errors).
    var activeDeferredDueReviewCount: Int {
        EbbinghausScheduler.deferredDueReviewCount(
            lessons: snapshot.lessons,
            words: snapshot.words + (snapshot.exerciseReviews ?? []),
            today: snapshot.day,
            workout: activeDictationWorkout
        )
    }

    /// Scheduled word-list lessons for today that are still `pending` (e.g. when child submitted a custom lesson earlier).
    var pendingTodayScheduledWordLessons: [DictationLesson] {
        snapshot.lessons
            .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
            .sorted { ($0.lessonNo, $0.id) < ($1.lessonNo, $1.id) }
    }

    static func formattedLessonDisplayTitle(_ lesson: DictationLesson) -> String {
        let explicit = XiaoyaTextSanitizer.clean(lesson.displayLabel).trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty {
            return explicit
        }
        let cleanTitle = XiaoyaTextSanitizer.clean(lesson.title).trimmingCharacters(in: .whitespacesAndNewlines)
        if let tb = lesson.textbookLessonNo {
            return cleanTitle.isEmpty ? "第\(tb)课" : "第\(tb)课《\(cleanTitle)》"
        }
        if lesson.lessonKind == "garden" || lesson.lessonKind == "review_sprint" || cleanTitle.contains("语文园地") {
            return cleanTitle
        }
        let compactPrefix = "第\(lesson.lessonNo)课"
        let spacedPrefix = "第 \(lesson.lessonNo) 课"
        if cleanTitle.hasPrefix(compactPrefix) || cleanTitle.hasPrefix(spacedPrefix) {
            return cleanTitle
        }
        return "\(compactPrefix) \(cleanTitle)"
    }

    func syncChineseCurriculum() async {
        guard scope != nil else {
            showBanner("请先连接家庭后台后再校准教材词库")
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            try await pairing.syncChineseCurriculumCatalog(day: snapshot.day.rawValue)
            await loadAndRefresh()
            await loadDictationCalendar(startDay: calendarStartDay)
            showBanner("已同步校准全册真实课号、识字注音与多音字")
        } catch {
            showBanner("校准教材词库失败：\(error.localizedDescription)")
        }
    }

    func rebalanceMissedLessons(deadlineDay: String = "2027-01-02", maxLessonNo: Int? = 18) async {
        guard scope != nil else {
            showBanner("请先连接家庭后台后再自动补排课表")
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            try await pairing.syncChineseCurriculumCatalog(day: snapshot.day.rawValue)
            try await pairing.rebalanceChineseLessons(
                startDay: snapshot.day.rawValue,
                deadlineDay: deadlineDay,
                maxLessonNo: maxLessonNo,
                dryRun: false
            )
            await loadAndRefresh()
            await loadDictationCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            showBanner("已同步全册注音/多音字，并将待默课次均衡补排至 \(deadlineDay)")
        } catch {
            showBanner("课表重排失败：\(error.localizedDescription)")
        }
    }

    func shiftChineseCalendarDay(fromDay: String, days: Int = 1) async {
        guard scope != nil else {
            showBanner("请先连接家庭后台后再调整排期")
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            try await pairing.shiftChineseLessons(fromDay: fromDay, days: days, action: nil)
            await loadAndRefresh()
            await loadDictationCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            showBanner("已将 \(fromDay) 设为跳过顺延 +\(days) 天（随时可一键恢复）")
        } catch {
            showBanner("顺延排期失败：\(error.localizedDescription)")
        }
    }

    func unskipChineseCalendarDay(day: String) async {
        guard scope != nil else {
            showBanner("请先连接家庭后台后再恢复排期")
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            try await pairing.shiftChineseLessons(fromDay: day, days: 0, action: "unskip_day")
            await loadAndRefresh()
            await loadDictationCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            showBanner("已无损恢复 \(day) 的默写排期")
        } catch {
            showBanner("恢复排期失败：\(error.localizedDescription)")
        }
    }

    func rescheduleMissedLesson(_ lessonId: String, toDay: String) async {
        guard scope != nil else {
            showBanner("请先连接家庭后台后再调整课表日期")
            return
        }
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        do {
            let updated = try await pairing.updateChineseStudyLesson(lessonId: lessonId, scheduledDay: toDay)
            await loadAndRefresh()
            await loadDictationCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            showBanner("已将「\(Self.formattedLessonDisplayTitle(updated))」调整到 \(toDay)")
        } catch {
            showBanner("调整课表日期失败：\(error.localizedDescription)")
        }
    }

    static func strippedLessonTitle(_ lesson: DictationLesson) -> String {
        let cleanTitle = XiaoyaTextSanitizer.clean(lesson.title).trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["第\(lesson.lessonNo)课", "第 \(lesson.lessonNo) 课"] {
            if cleanTitle.hasPrefix(prefix) {
                let rest = cleanTitle.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: " ·:：-"))
                return rest.isEmpty ? cleanTitle : rest
            }
        }
        return cleanTitle
    }

    var activeDictationItems: [ChineseStudyDictationItem] {
        wordItems(activeDictationWorkout.words)
    }

    struct TodayReviewPreviewItem: Identifiable, Equatable {
        let id: String
        let textKey: String
        let label: String
        let isError: Bool
        let isOverdue: Bool
        let overdueDays: Int
        let wrongCount: Int
        let isPest: Bool
        let displaySource: DictationWordDisplaySource
    }

    enum ReviewScheduleTone: Equatable {
        case urgent
        case soon
        case scheduled
        case mastered
        case muted
    }

    struct WordReviewScheduleDisplay: Equatable {
        let text: String
        let detail: String
        let tone: ReviewScheduleTone
        let symbol: String
    }

    /// All due-review items included in the currently active dictation plan (today's schedule OR selected lessons),
    /// sorted with error words and overdue items first.
    struct ActiveWorkoutSourceCounts: Equatable {
        let pinned: Int
        let lesson: Int
        let errorReview: Int
        let weeklyRollover: Int
        let lookupIntake: Int
        var total: Int { pinned + lesson + errorReview + weeklyRollover + lookupIntake }
    }

    var activeWorkoutSourceCounts: ActiveWorkoutSourceCounts {
        let w = activeDictationWorkout
        var pinned = w.pinnedExerciseKeys.count
        var lesson = 0
        var errorReview = 0
        var weeklyRollover = 0
        var lookupIntake = 0
        for p in w.words {
            switch p.bucket {
            case .pinned: pinned += 1
            case .lesson: lesson += 1
            case .errorReview: errorReview += 1
            case .weeklyRollover: weeklyRollover += 1
            case .lookupIntake: lookupIntake += 1
            }
        }
        // Account for pinyin & polyphone exercises
        let allExKeys = w.pinyin.map { DictationExercise.pinyin(item: $0).text }
            + w.polyphones.map(\.id)
        for key in allExKeys {
            if w.pinnedExerciseKeys.contains(key) { continue }
            if w.reviewExerciseKeys.contains(key) {
                errorReview += 1
            } else {
                lesson += 1
            }
        }
        return ActiveWorkoutSourceCounts(
            pinned: pinned,
            lesson: lesson,
            errorReview: errorReview,
            weeklyRollover: weeklyRollover,
            lookupIntake: lookupIntake
        )
    }

    var activeDueReviewPreviewItems: [TodayReviewPreviewItem] {
        dueReviewPreviewItems(for: activeDictationWorkout)
    }

    /// All due-review items included in today's default dictation plan.
    var todayDueReviewPreviewItems: [TodayReviewPreviewItem] {
        dueReviewPreviewItems(for: todayWorkout)
    }

    func dueReviewPreviewItems(for workout: DictationWorkout) -> [TodayReviewPreviewItem] {
        let today = snapshot.day
        let allPoolWords = snapshot.words + (snapshot.exerciseReviews ?? [])
        let byText = Dictionary(allPoolWords.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let pestKeys = Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey))
        var items: [TodayReviewPreviewItem] = []

        func makeItem(key: String, label: String, poolWord: DictationWord?) -> TodayReviewPreviewItem {
            let wrongCount = poolWord?.wrongCount ?? 0
            let isError = wrongCount > 0 || (poolWord?.sources.contains(.dictationError) ?? false)
            let overdueDays = poolWord?.nextReviewDay.map { max(0, today.daysSince($0)) } ?? 0
            return TodayReviewPreviewItem(
                id: poolWord?.id ?? key,
                textKey: key,
                label: label,
                isError: isError,
                isOverdue: overdueDays > 0,
                overdueDays: overdueDays,
                wrongCount: wrongCount,
                isPest: pestKeys.contains(key),
                displaySource: poolWord?.displaySource ?? .lesson
            )
        }

        for prompt in workout.words where prompt.isReview {
            items.append(makeItem(key: prompt.text, label: prompt.text, poolWord: byText[prompt.text]))
        }
        for py in workout.pinyin {
            let key = DictationExercise.pinyin(item: py).text
            if workout.reviewExerciseKeys.contains(key) {
                items.append(makeItem(key: key, label: "注音·\(py.word)", poolWord: byText[key]))
            }
        }
        for poly in workout.polyphones {
            let key = DictationExercise.polyphone(item: poly.item, mode: poly.mode).text
            if workout.reviewExerciseKeys.contains(key) {
                items.append(makeItem(key: key, label: "多音字·\(poly.item.char)", poolWord: byText[key]))
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.isError != rhs.isError { return lhs.isError }
            if lhs.isPest != rhs.isPest { return lhs.isPest }
            if lhs.isOverdue != rhs.isOverdue { return lhs.isOverdue }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
            return lhs.label < rhs.label
        }
    }

    /// Non-review items from the active dictation workout (today's scheduled lesson or user-selected lessons).
    var activeLessonPreviewLabels: [String] {
        let workout = activeDictationWorkout
        let wordLabels = workout.words.filter { !$0.isReview }.map(\.text)
        let pinyinLabels = workout.pinyin.compactMap { py -> String? in
            let key = DictationExercise.pinyin(item: py).text
            return workout.reviewExerciseKeys.contains(key) ? nil : "注音·\(py.word)"
        }
        let polyLabels = workout.polyphones.compactMap { poly -> String? in
            let key = DictationExercise.polyphone(item: poly.item, mode: poly.mode).text
            return workout.reviewExerciseKeys.contains(key) ? nil : "多音字·\(poly.item.char)"
        }
        return wordLabels + pinyinLabels + polyLabels
    }

    /// Due reviews still pending today even after a dictation session was already submitted (e.g. parent queued a retest).
    var remainingTodayDueReviewItems: [TodayReviewPreviewItem] {
        let today = snapshot.day
        let allPoolWords = snapshot.words + (snapshot.exerciseReviews ?? [])
        let byText = Dictionary(allPoolWords.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        return todayDueReviewPreviewItems.filter { item in
            guard let word = byText[item.textKey] else { return false }
            guard word.status == .active else { return false }
            return (word.nextReviewDay ?? today) <= today && word.lastAdvancedDay != today
        }
    }

    func isUntouchedLessonVocabulary(_ word: DictationWord) -> Bool {
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if EbbinghausScheduler.isUntouchedBoundLessonWord(word, lessonById: lessonById) {
            return true
        }
        return word.wrongCount == 0
            && word.srsStage == 0
            && word.lastAdvancedDay == nil
            && word.lessonId != nil
            && Set(word.sources).isSubset(of: [.lessonImport])
    }

    /// Text keys of all words/exercises actually included in today's dictation plan.
    var todayPlannedWordKeys: Set<String> {
        let workout = activeDictationWorkout
        var keys = Set(workout.words.map(\.text))
        for py in workout.pinyin {
            keys.insert(DictationExercise.pinyin(item: py).text)
        }
        for poly in workout.polyphones {
            keys.insert(DictationExercise.polyphone(item: poly.item, mode: poly.mode).text)
        }
        return keys
    }

    func reviewScheduleDisplay(
        for word: DictationWord,
        todayPlannedKeys: Set<String>? = nil
    ) -> WordReviewScheduleDisplay {
        let today = snapshot.day
        let stageRound = word.srsStage + 1
        if word.pinnedDay == today && word.status != .ignored {
            return WordReviewScheduleDisplay(
                text: "今日必默",
                detail: "家长已加入今日默写单（优先必出）",
                tone: .urgent,
                symbol: "pin.fill"
            )
        }
        if word.status == .ignored {
            return WordReviewScheduleDisplay(
                text: "已剔除",
                detail: "已从复习计划中剔除",
                tone: .muted,
                symbol: "minus.circle"
            )
        }

        // Single source of truth: consult the server-computed calendar schedule first so Word Bank and Calendar never drift.
        if let sched = dictationCalendar?.wordSchedule?[word.text] {
            let plannedStudyDay = sched.plannedDay.flatMap(StudyDay.init)
            let dayDelta = plannedStudyDay.map { today.daysSince($0) }
            let detail = sched.reason.isEmpty ? (sched.plannedDay ?? "已排期") : sched.reason
            switch sched.bucket {
            case "pinned":
                let lbl: String
                if dayDelta == 0 || sched.plannedDay == nil {
                    lbl = "今日必默"
                } else if dayDelta == -1 {
                    lbl = "明天必默"
                } else if let d = plannedStudyDay {
                    lbl = "\(Self.shortMonthDay(d))必默"
                } else {
                    lbl = "指定必默"
                }
                return WordReviewScheduleDisplay(text: lbl, detail: detail, tone: .urgent, symbol: "pin.fill")
            case "missed_lesson":
                let lbl = plannedStudyDay.map { "漏课(\(Self.shortMonthDay($0)))" } ?? "漏课未默"
                return WordReviewScheduleDisplay(text: lbl, detail: detail, tone: .urgent, symbol: "exclamationmark.circle.fill")
            case "lesson":
                if dayDelta == 0 {
                    return WordReviewScheduleDisplay(text: "今日首默", detail: detail, tone: .soon, symbol: "book.closed")
                }
                if dayDelta == -1 {
                    return WordReviewScheduleDisplay(text: "明天首默", detail: detail, tone: .scheduled, symbol: "calendar")
                }
                if let d = plannedStudyDay {
                    return WordReviewScheduleDisplay(text: "\(Self.shortMonthDay(d))首默", detail: detail, tone: .scheduled, symbol: "calendar")
                }
                return WordReviewScheduleDisplay(text: "待首默", detail: detail, tone: .muted, symbol: "book.closed")
            case "error_review", "weekly_rollover":
                if dayDelta == 0 || (dayDelta ?? 1) > 0 {
                    return WordReviewScheduleDisplay(text: "今日重默", detail: detail, tone: .urgent, symbol: "clock.arrow.circlepath")
                }
                if dayDelta == -1 {
                    return WordReviewScheduleDisplay(text: "明天重默", detail: detail, tone: .scheduled, symbol: "calendar.badge.clock")
                }
                if let d = plannedStudyDay {
                    return WordReviewScheduleDisplay(text: "\(Self.shortMonthDay(d))重默", detail: detail, tone: .scheduled, symbol: "calendar")
                }
                return WordReviewScheduleDisplay(text: "排队重默", detail: detail, tone: .scheduled, symbol: "clock")
            case "lookup_intake":
                if dayDelta == 0 {
                    return WordReviewScheduleDisplay(text: "今日滚入", detail: detail, tone: .soon, symbol: "magnifyingglass")
                }
                if dayDelta == -1 {
                    return WordReviewScheduleDisplay(text: "明天滚入", detail: detail, tone: .scheduled, symbol: "magnifyingglass")
                }
                if let d = plannedStudyDay {
                    return WordReviewScheduleDisplay(text: "\(Self.shortMonthDay(d))滚入", detail: detail, tone: .scheduled, symbol: "magnifyingglass")
                }
                return WordReviewScheduleDisplay(text: "排队滚入", detail: detail, tone: .muted, symbol: "magnifyingglass")
            case "untested_legacy":
                return WordReviewScheduleDisplay(text: "往期未测", detail: detail, tone: .muted, symbol: "book.closed")
            default:
                break
            }
        }

        switch word.status {
        case .mastered:
            return WordReviewScheduleDisplay(
                text: "已掌握",
                detail: "全部过关，无需再默",
                tone: .mastered,
                symbol: "checkmark.circle.fill"
            )
        case .ignored:
            return WordReviewScheduleDisplay(
                text: "已剔除",
                detail: "已从复习计划中剔除",
                tone: .muted,
                symbol: "minus.circle"
            )
        case .active:
            let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let boundLesson = word.lessonId.flatMap { lessonById[$0] }
            let untouchedNewLesson = isUntouchedLessonVocabulary(word)
            let inTodayPlan = (todayPlannedKeys ?? todayPlannedWordKeys).contains(word.text)
            let isErrorWord = word.wrongCount > 0 || word.sources.contains(.dictationError)

            if untouchedNewLesson {
                if let ls = boundLesson, ls.status == .completed {
                    return WordReviewScheduleDisplay(
                        text: "往期未测",
                        detail: "原属已默课次「\(Self.formattedLessonDisplayTitle(ls))」",
                        tone: .muted,
                        symbol: "book.closed"
                    )
                }
                let effectiveDay = boundLesson?.scheduledDay ?? word.nextReviewDay
                guard let lessonDay = effectiveDay else {
                    return WordReviewScheduleDisplay(
                        text: "待首默",
                        detail: "新课词语 · 可在日历查看排期",
                        tone: .muted,
                        symbol: "book.closed"
                    )
                }
                let overdue = today.daysSince(lessonDay)
                if overdue > 0 {
                    return WordReviewScheduleDisplay(
                        text: "漏课(\(Self.shortMonthDay(lessonDay)))",
                        detail: "原定 \(lessonDay.rawValue) · 可在日历一键补默",
                        tone: .urgent,
                        symbol: "exclamationmark.circle.fill"
                    )
                }
                if overdue == 0 {
                    return WordReviewScheduleDisplay(
                        text: "今日首默",
                        detail: "\(lessonDay.rawValue)（今天新课）",
                        tone: .soon,
                        symbol: "book.closed"
                    )
                }
                if overdue == -1 {
                    return WordReviewScheduleDisplay(
                        text: "明天首默",
                        detail: "\(lessonDay.rawValue)（明天新课）",
                        tone: .scheduled,
                        symbol: "calendar"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "\(Self.shortMonthDay(lessonDay))首默",
                    detail: "\(lessonDay.rawValue)（\(-overdue) 天后新课）",
                    tone: .scheduled,
                    symbol: "calendar"
                )
            }

            if EbbinghausScheduler.isPureHanziLookup(word) {
                return WordReviewScheduleDisplay(
                    text: inTodayPlan ? "今日滚入" : "排队滚入",
                    detail: "问生字新词 · 按每日配额自动滚入默写",
                    tone: inTodayPlan ? .soon : .muted,
                    symbol: "magnifyingglass"
                )
            }

            guard let nextDay = word.nextReviewDay else {
                if inTodayPlan {
                    return WordReviewScheduleDisplay(
                        text: isErrorWord ? "今日重默" : "今日待默",
                        detail: "今日计划 · 第 \(stageRound) 轮",
                        tone: isErrorWord ? .urgent : .soon,
                        symbol: "clock.arrow.circlepath"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "排队待默",
                    detail: "按记忆曲线分批安排 · 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "clock"
                )
            }
            let overdue = today.daysSince(nextDay)
            if overdue >= 0 {
                if inTodayPlan {
                    return WordReviewScheduleDisplay(
                        text: isErrorWord ? "今日重默" : "今日待默",
                        detail: "今日计划 · 第 \(stageRound) 轮",
                        tone: isErrorWord ? .urgent : .soon,
                        symbol: "clock.arrow.circlepath"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "排队待默",
                    detail: "按记忆曲线分批安排 · 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "clock"
                )
            }
            if overdue == -1 {
                return WordReviewScheduleDisplay(
                    text: "明天重默",
                    detail: "\(nextDay.rawValue)（明天）· 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "calendar.badge.clock"
                )
            }
            let daysAhead = -overdue
            return WordReviewScheduleDisplay(
                text: "\(Self.shortMonthDay(nextDay))重默",
                detail: "\(nextDay.rawValue)（\(daysAhead) 天后）· 第 \(stageRound) 轮",
                tone: .scheduled,
                symbol: "calendar"
            )
        }
    }

    func sortedWordBankWords(
        _ words: [DictationWord],
        todayPlannedKeys: Set<String>? = nil
    ) -> [DictationWord] {
        let today = snapshot.day
        let planned = todayPlannedKeys ?? todayPlannedWordKeys
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let scheduleMap = dictationCalendar?.wordSchedule ?? [:]
        return words.sorted { lhs, rhs in
            let lActive = lhs.status == .active
            let rActive = rhs.status == .active
            if lActive != rActive { return lActive }
            if lActive {
                let lPlanned = planned.contains(lhs.text)
                let rPlanned = planned.contains(rhs.text)
                if lPlanned != rPlanned { return lPlanned }
                let lErr = lhs.wrongCount > 0 || lhs.sources.contains(.dictationError)
                let rErr = rhs.wrongCount > 0 || rhs.sources.contains(.dictationError)
                if lErr != rErr { return lErr }
                let lUntouched = EbbinghausScheduler.isUntouchedBoundLessonWord(lhs, lessonById: lessonById)
                let rUntouched = EbbinghausScheduler.isUntouchedBoundLessonWord(rhs, lessonById: lessonById)
                let lDay = scheduleMap[lhs.text]?.plannedDay.flatMap(StudyDay.init)
                    ?? (lUntouched ? lhs.lessonId.flatMap { lessonById[$0]?.scheduledDay } : nil)
                    ?? lhs.nextReviewDay
                    ?? today
                let rDay = scheduleMap[rhs.text]?.plannedDay.flatMap(StudyDay.init)
                    ?? (rUntouched ? rhs.lessonId.flatMap { lessonById[$0]?.scheduledDay } : nil)
                    ?? rhs.nextReviewDay
                    ?? today
                let lDueNow = !lUntouched && lDay <= today
                let rDueNow = !rUntouched && rDay <= today
                if lDueNow != rDueNow { return lDueNow }
                let lBucket = lDay < today ? today : lDay
                let rBucket = rDay < today ? today : rDay
                if lBucket != rBucket { return lBucket < rBucket }
                if lUntouched != rUntouched { return !lUntouched }
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lDay != rDay { return lDay < rDay }
            }
            return lhs.text < rhs.text
        }
    }

    static func shortMonthDay(_ day: StudyDay) -> String {
        let parts = day.rawValue.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let d = Int(parts[2]) else {
            return day.rawValue
        }
        return "\(month)月\(d)日"
    }

    var activePrintTitleHint: String? {
        let chosen = selectedDictationLessons
        guard !chosen.isEmpty else { return nil }
        if chosen.count == 1, let only = chosen.first {
            return Self.formattedLessonDisplayTitle(only)
        }
        let nums = chosen.prefix(3).map {
            if let tb = $0.textbookLessonNo { return "第\(tb)课" }
            let lbl = XiaoyaTextSanitizer.clean($0.displayLabel).trimmingCharacters(in: .whitespacesAndNewlines)
            return lbl.isEmpty ? "第\($0.lessonNo)课" : lbl
        }.joined(separator: "、")
        let suffix = chosen.count > 3 ? "等共\(chosen.count)课" : ""
        return "选课合并（\(nums)\(suffix)）"
    }

    func lessonQuestionCount(_ lesson: DictationLesson) -> Int {
        lesson.words.count + lesson.pinyinItems.count + lesson.polyphoneItems.count
    }

    func applySelectedDictationLessons(_ ids: Set<String>) {
        let validIds = Set(selectableDictationLessons.map(\.id))
        selectedDictationLessonIds = ids.intersection(validIds)
    }

    func clearSelectedDictationLessons() {
        selectedDictationLessonIds = []
    }

    func wordSourceSummary(
        for poolWord: DictationWord?,
        lessonId: String? = nil,
        isReview: Bool = false,
        isPest: Bool = false
    ) -> DictationWordSourceSummary {
        let effectiveLessonId = lessonId ?? poolWord?.lessonId
        let lesson = effectiveLessonId.flatMap { lid in snapshot.lessons.first(where: { $0.id == lid }) }
        return DictationWordSourceSummary.resolve(
            poolWord: poolWord,
            lesson: lesson,
            isReview: isReview,
            isPest: isPest
        )
    }

    func wordItems(_ prompts: [TodayDictationPrompt]) -> [ChineseStudyDictationItem] {
        let wordById = Dictionary(snapshot.words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wordByText = Dictionary(snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pestKeys = Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey))
        return prompts.map { prompt in
            let pool = prompt.poolWordId.flatMap { wordById[$0] } ?? wordByText[prompt.text]
            let effectiveLessonId = prompt.lessonId ?? pool?.lessonId
            let lesson = effectiveLessonId.flatMap { lessonById[$0] }
            let py = (pool?.pinyin.isEmpty == false) ? pool!.pinyin : Self.lookupPinyin(for: prompt.text)
            let ctx: String = {
                if let c = pool?.contextWord, !c.isEmpty { return c }
                if let lesson { return lesson.title }
                return Self.lookupContextWord(for: prompt.text)
            }()
            let summary = DictationWordSourceSummary.resolve(
                poolWord: pool,
                lesson: lesson,
                isReview: prompt.isReview,
                isPest: pestKeys.contains(prompt.text)
            )
            return ChineseStudyDictationItem(
                text: prompt.text,
                pinyin: py,
                contextWord: ctx,
                poolWordId: prompt.poolWordId ?? pool?.id,
                lessonId: effectiveLessonId,
                sourceSummary: summary
            )
        }
    }

    var todayCheckinLessonTitles: [String] {
        snapshot.lessons
            .filter { $0.scheduledDay == snapshot.day && $0.mode == .checkinOnly && $0.status == .pending }
            .map { $0.title.split(separator: " ").first.map(String.init) ?? $0.title }
    }

    var todayScheduledWordLessonTitles: [String] {
        snapshot.lessons
            .filter {
                $0.scheduledDay == snapshot.day
                    && $0.status != .skipped
                    && !($0.status == .completed && $0.completedDay != nil && $0.completedDay! < snapshot.day)
            }
            .sorted { $0.lessonNo < $1.lessonNo }
            .map(\.title)
    }

    var activeYesterdayFix: ChineseStudyYesterdayFixState? {
        snapshot.yesterdayFix
    }

    var todaySubmittedDictationItems: [DictationSessionItem] {
        snapshot.todaySession.items
    }

    var todayDictationWrongTexts: [String] {
        todaySubmittedDictationItems
            .filter { $0.kidWrong || $0.parentOverrideWrong }
            .map(\.text)
    }

    var todayDictationCorrectCount: Int {
        todaySubmittedDictationItems
            .filter { !$0.kidWrong && !$0.parentOverrideWrong }
            .count
    }

    var isRecitationHomeDone: Bool {
        if !completedRecitationTodayIds.isEmpty && recitationPendingDueCount == 0 {
            return true
        }
        return !recitationItems.isEmpty && dueRecitationIds.isEmpty && !completedRecitationTodayIds.isEmpty
    }

    var totalHomeTasks: Int {
        2
    }

    var completedHomeTasks: Int {
        var count = 0
        if snapshot.todaySession.submitted { count += 1 }
        if isRecitationHomeDone { count += 1 }
        return count
    }

    struct HomeNextStep: Equatable {
        let title: String
        let icon: String
    }

    var recommendedHomeNextStep: HomeNextStep {
        if !snapshot.todaySession.submitted {
            let activeCount = activeDictationWorkout.count
            if activeCount > 0 {
                let prefix = isCustomLessonSelectionActive ? "第 1 步：选课默写" : "第 1 步：开始默写"
                return HomeNextStep(title: "\(prefix)（\(activeCount) 题）", icon: "play.fill")
            }
            return HomeNextStep(title: "第 1 步：语音录生词", icon: "mic.fill")
        }
        if !isRecitationHomeDone {
            if let firstDueId = todayFocusedRecitationIds.first,
               let item = recitationItems.first(where: { $0.id == firstDueId }) {
                return HomeNextStep(title: "第 2 步：背《\(item.title)》", icon: "text.book.closed.fill")
            }
            if let first = recitationItems.first {
                return HomeNextStep(title: "第 2 步：读《\(first.title)》", icon: "text.book.closed.fill")
            }
            return HomeNextStep(title: "第 2 步：诗文背默", icon: "text.book.closed.fill")
        }
        if !todaySubmittedDictationItems.isEmpty {
            return HomeNextStep(title: "查看今日默写成绩单", icon: "doc.text.magnifyingglass")
        }
        return HomeNextStep(title: "逛逛词库与诗文", icon: "books.vertical.fill")
    }

    func performRecommendedHomeNextStep() {
        if !snapshot.todaySession.submitted {
            if activeDictationWorkout.count > 0 {
                startDictation()
            } else {
                prepareWordEntryStudio()
            }
            return
        }
        if !isRecitationHomeDone {
            openRecitationWorkspace()
            return
        }
        if !todaySubmittedDictationItems.isEmpty {
            showTodayDictationReport = true
        } else {
            screen = .wordBank
        }
    }

    func startRedictationFromTodayReport(wrongOnly: Bool) {
        activeFinalSprintDay = nil
        activeFinalSprintSubKind = nil
        startRedictation(from: todaySubmittedDictationItems, wrongOnly: wrongOnly, isCustomLessons: false)
    }

    func startRedictationFromLastSummary(wrongOnly: Bool) {
        let source = lastSubmittedDictationItems.isEmpty ? todaySubmittedDictationItems : lastSubmittedDictationItems
        startRedictation(from: source, wrongOnly: wrongOnly, isCustomLessons: activeSessionIsCustomLessons)
    }

    private func startRedictation(
        from items: [DictationSessionItem],
        wrongOnly: Bool,
        isCustomLessons: Bool
    ) {
        let workout = DictationWorkout.replay(items, wrongOnly: wrongOnly)
        guard workout.count > 0 else { return }
        showTodayDictationReport = false
        let comebackLessonIds: [String] = {
            if !activeSessionLessonIds.isEmpty { return activeSessionLessonIds }
            return snapshot.lessons
                .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                .map(\.id)
        }()
        prepareDictation(
            workout,
            isComeback: true,
            lessonIds: comebackLessonIds,
            lessonTitles: [],
            isCustomLessons: isCustomLessons
        )
    }

}
