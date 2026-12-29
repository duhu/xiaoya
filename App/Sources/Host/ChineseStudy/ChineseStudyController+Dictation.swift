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
    // MARK: - Task 1: Yesterday's 1 Fix Char

    func toggleYesterdayFixDone() {
        guard var fix = snapshot.yesterdayFix else { return }
        fix.practicedToday.toggle()
        snapshot.yesterdayFix = fix
        if fix.practicedToday {
            if !snapshot.practicedFixRecordIds.contains(fix.recordId) {
                snapshot.practicedFixRecordIds.append(fix.recordId)
            }
            if scope == nil {
                _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                    sourceAppId: "chinese-dictation",
                    kind: "yesterday_fix",
                    minutes: 2,
                    energy: 1,
                    stars: 0,
                    note: "练写「\(fix.fixChar.char)」\(fix.fixChar.practiceCount)遍",
                    eventId: "chinese-fix-\(snapshot.day.rawValue)-\(fix.recordId)"
                )
            } else if !fix.recordId.hasPrefix("seed-") {
                let payload = ChineseStudyYesterdayFixPayload(recordId: fix.recordId, day: snapshot.day)
                enqueueOutbox(eventId: "fix-\(snapshot.day.rawValue)-\(fix.recordId)", kind: .completeYesterdayFix, encodable: payload)
            }
            showBanner("真棒！「\(fix.fixChar.char)」练完啦，小芽能量 +1")
        }
        persistSnapshot()
    }

    // MARK: - Task 2: Paper-Pencil Dictation

    func startDictation() {
        activeFinalSprintDay = nil
        activeFinalSprintSubKind = nil
        if onlyPinnedDictationMode && !pinnedWordsForToday.isEmpty {
            prepareDictation(
                activeDictationWorkout,
                isComeback: false,
                lessonIds: [],
                lessonTitles: ["家长今日指定词单"],
                isCustomLessons: true
            )
            return
        }
        let chosen = selectedDictationLessons
        if !chosen.isEmpty {
            let titles = chosen.map { Self.formattedLessonDisplayTitle($0) }
            prepareDictation(
                activeDictationWorkout,
                isComeback: false,
                lessonIds: chosen.map(\.id),
                lessonTitles: titles,
                isCustomLessons: true
            )
        } else {
            let todayIds = snapshot.lessons
                .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                .map(\.id)
            prepareDictation(
                todayWorkout,
                isComeback: false,
                lessonIds: todayIds,
                lessonTitles: todayScheduledWordLessonTitles,
                isCustomLessons: false
            )
        }
    }

    func startCatchUpDictation(forLessonId lessonId: String) {
        onlyPinnedDictationMode = false
        selectedDictationLessonIds = [lessonId]
        startDictation()
    }

    func loadWorkout(_ workout: DictationWorkout) {
        dictationQueue = wordItems(workout.words)
        pinyinQueue = workout.pinyin
        polyphoneQueue = workout.polyphones
    }

    func prepareDictation(
        _ workout: DictationWorkout,
        isComeback: Bool,
        lessonIds: [String] = [],
        lessonTitles: [String] = [],
        isCustomLessons: Bool = false
    ) {
        stopDictationPlayback()
        loadWorkout(workout)
        currentIndex = 0
        pinyinIndex = 0
        polyphoneIndex = 0
        isWordMasked = true
        spokenWordIndices = []
        lastDictationStepUptime = 0
        currentWordPresentedUptime = 0
        gradeMarks = [:]
        aiDictationGrade = nil
        lastSubmittedDictationItems = []
        lastDictationReward = nil
        isComebackSession = isComeback
        activeSessionLessonIds = lessonIds
        activeSessionLessonTitles = lessonTitles
        activeSessionIsCustomLessons = isCustomLessons
        dictationSection = availableDictationSections.first ?? .words
        isAutoPlaying = false
        dictationPhase = .ready
        screen = .dictation
        if !dictationQueue.isEmpty {
            startDictationPrefetch(items: dictationQueue, includeFirst: true)
        }
    }

    func beginDictationSpeaking() {
        guard screen == .dictation else { return }
        dictationPhase = .speak
        guard !availableDictationSections.isEmpty else { return }
        let isAuto = snapshot.rules.dictationAdvanceMode == .auto
        isAutoPlaying = isAuto
        presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
        if !dictationQueue.isEmpty {
            let queueKey = dictationQueue.map(\.text).joined(separator: "\u{1F}")
            if dictationPrefetchTask == nil || dictationPrefetchKey != queueKey {
                startDictationPrefetch(items: dictationQueue, includeFirst: false)
            }
        }
    }

    /// Adds words from kid voice / photo extraction / manual input into local pool + platform backend.
    @discardableResult
    func addWordsFromKid(_ rawWords: [String], note: String = "孩子端录入") async -> Int {
        let cleaned = BulkWordParser.parse(rawWords.joined(separator: "、"))
        guard !cleaned.isEmpty else { return 0 }
        let existingTexts = Set(snapshot.words.map(\.text))
        var newlyAdded = 0
        for token in cleaned {
            if let idx = snapshot.words.firstIndex(where: { $0.text == token }) {
                if snapshot.words[idx].status != .active {
                    snapshot.words[idx].status = .active
                    snapshot.words[idx].nextReviewDay = snapshot.day
                    newlyAdded += 1
                }
            } else if !existingTexts.contains(token) {
                let word = DictationWord(
                    id: "dw_\(UUID().uuidString.prefix(12).lowercased())",
                    text: token,
                    pinyin: Self.lookupPinyin(for: token),
                    contextWord: Self.lookupContextWord(for: token),
                    sources: [.homeworkPinyin],
                    status: .active,
                    srsStage: 0,
                    nextReviewDay: snapshot.day
                )
                snapshot.words.append(word)
                newlyAdded += 1
            }
        }
        persistSnapshot()

        if scope != nil {
            do {
                _ = try await pairing.addChineseStudyWords(words: cleaned, day: snapshot.day, note: note)
                if let activeScope = scope,
                   let remote = try? await pairing.fetchChineseStudyToday(day: snapshot.day, scope: activeScope) {
                    snapshot = Self.rolloverToTodayIfNeeded(remote, today: snapshot.day)
                    persistSnapshot()
                }
                showBanner("已加入 \(cleaned.count) 个词到今日默写词库")
            } catch {
                // Persist offline addWords action to outbox so next online sync uploads them instead of wiping!
                let outboxPayload = ChineseStudyAddWordsPayload(words: cleaned, day: snapshot.day, note: note)
                enqueueOutbox(
                    eventId: "addwords-\(snapshot.day.rawValue)-\(UUID().uuidString.prefix(8).lowercased())",
                    kind: .addWords,
                    encodable: outboxPayload
                )
                showBanner("已先加入本机词库（\(cleaned.count) 词），联网后自动同步")
            }
        } else {
            showBanner("已加入 \(cleaned.count) 个词到今日默写词库")
        }
        return max(newlyAdded, cleaned.count)
    }

    func cancelActiveAITask() {
        activeAITask?.cancel()
        activeAITask = nil
        activeAITaskId = nil
        isRunningAI = false
        aiStatusText = ""
        aiGradingVisual = nil
    }

    func dismissAIGradingVisualAndContinue() {
        guard let state = aiGradingVisual else { return }
        let mode = state.mode
        let succeeded = state.isComplete && state.errorMessage == nil
        aiGradingVisual = nil
        isRunningAI = false
        aiStatusText = ""
        switch mode {
        case .extractWords:
            showWordEntrySheet = true
            if succeeded {
                let count = extractedWordCandidates.count
                if count == 0 {
                    voiceWordHint = "照片里没有识别到明显词语，可以直接开口说"
                    showBanner("照片里没有识别到明显词语，可以直接开口说")
                } else {
                    voiceWordHint = "已从课本识出 \(count) 个词语，点词卡可以微调"
                    showBanner("识取到 \(count) 个词语，核对后一键加入！")
                }
            }
        case .gradeDictation:
            dictationPhase = .grade
            screen = .dictation
            if succeeded, let graded = aiDictationGrade {
                showBanner("AI 批改完成：对 \(graded.correctCount)/\(graded.totalCount) 题，核对无误就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动批改，可直接逐题改判")
            }
        case .gradeRecitation:
            recitationPhase = .check
            recitationMode = .fullWrite
            screen = .recitation
            if succeeded, let graded = aiRecitationGrade {
                showBanner("诗词 AI 批改完成：对 \(graded.correctCount)/\(graded.totalCount) 项，核对无误就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动对答案，可逐项勾选对了或错了")
            }
        case .scoreHandwriting:
            handwritingStep = 1
            screen = .handwriting
            if succeeded, let total = snapshot.todayHandwriting.aiTotal {
                showBanner("AI 打分完成：\(total)/25 分，确认一下就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动自评，可直接勾选五维得分")
            }
        }
    }

    func applyAIStreamEvent(
        _ event: ChineseStudyAIStreamEvent,
        expectedScope: PlatformGrowthScope?,
        taskId: UUID
    ) {
        guard activeAITaskId == taskId, scope == expectedScope, var state = aiGradingVisual else { return }
        switch event {
        case let .stage(_, label, progress):
            state.stageLabel = label
            state.progress = max(state.progress, min(0.99, progress))
            aiStatusText = label
        case let .thinkingDelta(delta):
            let combined = state.thinkingText + delta
            state.thinkingText = combined.count > 1800 ? String(combined.suffix(1800)) : combined
        case let .firstImpression(imp):
            state.firstImpression = imp
        case let .pageStats(stats):
            state.pageStats = stats
        case let .wordItem(item):
            if let idx = state.gradedWords.firstIndex(where: { $0.text == item.text }) {
                state.gradedWords[idx] = item
            } else {
                state.gradedWords.append(item)
            }
        case let .recitationItem(item):
            if let idx = state.gradedRecitationItems.firstIndex(where: { $0.id == item.id }) {
                state.gradedRecitationItems[idx] = item
            } else {
                state.gradedRecitationItems.append(item)
            }
        case let .handwritingDimension(dimension, score, tag, checks, comment):
            if let idx = state.dimensions.firstIndex(where: { $0.key == dimension }) {
                state.dimensions[idx].score = score
                if !tag.isEmpty {
                    state.dimensions[idx].tag = tag
                }
                if let checks, checks.count == 4 {
                    state.dimensions[idx].checks = checks
                }
                if !comment.isEmpty {
                    state.dimensions[idx].comment = comment
                }
            }
            let scoredCount = state.dimensions.filter { $0.score != nil }.count
            if scoredCount > 0 {
                state.aiTotal = state.dimensions.compactMap(\.score).reduce(0, +)
            }
        case let .deduction(ann):
            if let idx = state.deductionAnnotations.firstIndex(where: { $0.index == ann.index }) {
                state.deductionAnnotations[idx] = ann
            } else {
                state.deductionAnnotations.append(ann)
                state.deductionAnnotations.sort { $0.index < $1.index }
            }
        case let .bestChar(best):
            if !state.bestChars.contains(where: { $0.char == best.char }) && state.bestChars.count < 3 {
                state.bestChars.append(best)
            }
        case let .fixChar(fix):
            state.fixChar = fix
        case let .tomorrowGoal(goal):
            if !state.tomorrowGoalOptions.contains(where: { $0.id == goal.id }) {
                state.tomorrowGoalOptions.append(goal)
            }
        case let .previousGoalCheck(check):
            state.previousGoalCheck = check
        case let .parentTip(tip):
            state.parentTip = tip
        case let .wordCandidate(candidate):
            if !state.extractedCandidates.contains(where: { $0.text == candidate.text }) {
                state.extractedCandidates.append(candidate)
            }
        }
        aiGradingVisual = state
    }

    func handleCapturedDictationPages(_ photos: [XiaoyaDeskCapturedPhoto]) {
        guard !photos.isEmpty else { return }
        let pages = photos
        let pagesData = pages.map(\.jpegData)
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        isRunningAI = true
        aiGradingVisual = .initial(mode: .gradeDictation, pagesData: pagesData)
        aiStatusText = pagesData.count > 1
            ? "小芽正在逐页批改（第 1/\(pagesData.count) 页），改完一张马上显示…"
            : "小芽正在逐题批改你的默写纸…"
        let exercises = dictationExercises
        let targets = dictationQueue.map(\.text)
        activeAITask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.activeAITaskId == taskId {
                    self.isRunningAI = false
                    self.activeAITask = nil
                    self.activeAITaskId = nil
                }
            }
            do {
                let graded: ChineseStudyDictationAIGradeResponse
                if pagesData.count == 1 {
                    graded = try await self.pairing.streamAIGradeChineseDictation(
                        imagesData: pagesData,
                        targetWords: targets,
                        exercises: exercises,
                        onEvent: { [weak self] event in
                            await MainActor.run {
                                self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                            }
                        }
                    )
                } else {
                    // Grade one page at a time so each sheet renders immediately upon completion and
                    // there is no hard 4-page ceiling for large exam-review dictations.
                    let totalPages = pagesData.count
                    var remainingWords = targets
                    var remainingExercises = exercises
                    var resolvedByText: [String: ChineseStudyDictationAIGradeItem] = [:]
                    var overallComment = ""
                    var resolvedModelName: String? = nil
                    var resolvedModelId: String? = nil
                    var collectedPhotoIds: [String] = []

                    for (pageIdx, pageData) in pagesData.enumerated() {
                        guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                        if remainingWords.isEmpty && remainingExercises.isEmpty { break }
                        let pageLabel = "第 \(pageIdx + 1)/\(totalPages) 页"
                        if var state = self.aiGradingVisual {
                            state.stageLabel = "正在批改\(pageLabel)（待核对 \(remainingWords.count + remainingExercises.count) 题）…"
                            state.progress = max(state.progress, Double(pageIdx) / Double(totalPages))
                            self.aiGradingVisual = state
                        }
                        self.aiStatusText = "小芽正在批改\(pageLabel)…"

                        let pageResult = try await self.pairing.streamAIGradeChineseDictation(
                            imagesData: [pageData],
                            targetWords: remainingWords,
                            exercises: remainingExercises,
                            onEvent: { [weak self] event in
                                await MainActor.run {
                                    guard let self, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                                    switch event {
                                    case let .wordItem(item):
                                        // Hide intermediate "missing" items until the final page finishes.
                                        if item.errorType == "missing" && pageIdx < totalPages - 1 {
                                            return
                                        }
                                        let remapped = ChineseStudyDictationAIGradeItem(
                                            text: item.text,
                                            isWrong: item.isWrong,
                                            recognizedText: item.recognizedText,
                                            errorType: item.errorType,
                                            reason: item.reason,
                                            pageIndex: pageIdx,
                                            bbox: item.bbox,
                                            crossedOut: item.crossedOut,
                                            rechecked: item.rechecked
                                        )
                                        self.applyAIStreamEvent(.wordItem(remapped), expectedScope: expectedScope, taskId: taskId)
                                    case let .stage(stage, label, progress):
                                        let scaled = min(0.98, (Double(pageIdx) + progress) / Double(totalPages))
                                        self.applyAIStreamEvent(.stage(stage: stage, label: "\(pageLabel)：\(label)", progress: scaled), expectedScope: expectedScope, taskId: taskId)
                                    default:
                                        self.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                                    }
                                }
                            }
                        )
                        guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }

                        var matchedTextsOnPage = Set<String>()
                        for item in pageResult.items where item.errorType != "missing" {
                            let remapped = ChineseStudyDictationAIGradeItem(
                                text: item.text,
                                isWrong: item.isWrong,
                                recognizedText: item.recognizedText,
                                errorType: item.errorType,
                                reason: item.reason,
                                pageIndex: pageIdx,
                                bbox: item.bbox,
                                crossedOut: item.crossedOut,
                                rechecked: item.rechecked
                            )
                            resolvedByText[item.text] = remapped
                            matchedTextsOnPage.insert(item.text)
                            self.applyAIStreamEvent(.wordItem(remapped), expectedScope: expectedScope, taskId: taskId)
                        }
                        remainingWords.removeAll { matchedTextsOnPage.contains($0) }
                        remainingExercises.removeAll { matchedTextsOnPage.contains($0.text) }
                        if overallComment.isEmpty && !pageResult.overallComment.isEmpty {
                            overallComment = pageResult.overallComment
                        }
                        if resolvedModelName == nil, let mName = pageResult.modelName, !mName.isEmpty {
                            resolvedModelName = mName
                        }
                        if resolvedModelId == nil, let mId = pageResult.modelId, !mId.isEmpty {
                            resolvedModelId = mId
                        }
                        if let pids = pageResult.photoIds {
                            for pid in pids where !collectedPhotoIds.contains(pid) {
                                collectedPhotoIds.append(pid)
                            }
                        }
                    }

                    let allKeys = targets + exercises.map(\.text)
                    var finalItems: [ChineseStudyDictationAIGradeItem] = []
                    var missingCount = 0
                    for key in allKeys {
                        if let matched = resolvedByText[key] {
                            finalItems.append(matched)
                        } else {
                            missingCount += 1
                            let missingItem = ChineseStudyDictationAIGradeItem(
                                text: key,
                                isWrong: true,
                                recognizedText: "",
                                errorType: "missing",
                                reason: "全部 \(totalPages) 页中未找到该题答案，请对照纸面核对。"
                            )
                            finalItems.append(missingItem)
                        }
                    }
                    let wrongCount = finalItems.filter(\.isWrong).count
                    let correctCount = finalItems.count - wrongCount
                    let summaryComment: String
                    if missingCount > 0 {
                        summaryComment = "共 \(totalPages) 页，有 \(missingCount) 题未找到答案，已按漏写计，请对照纸面核对。"
                    } else if wrongCount == 0 {
                        summaryComment = "太棒了！\(totalPages) 页共 \(finalItems.count) 题全部答对，继续保持！"
                    } else {
                        summaryComment = "共 \(totalPages) 页 \(finalItems.count) 题，答对 \(correctCount) 题，把 \(wrongCount) 道错题重点巩固一下就满分啦！"
                    }
                    graded = ChineseStudyDictationAIGradeResponse(
                        items: finalItems,
                        totalCount: finalItems.count,
                        wrongCount: wrongCount,
                        correctCount: correctCount,
                        overallComment: summaryComment,
                        modelName: resolvedModelName,
                        modelId: resolvedModelId,
                        photoIds: collectedPhotoIds.isEmpty ? nil : collectedPhotoIds
                    )
                }
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                self.gradeMarks = try graded.validatedMarks(targetWords: targets, exercises: exercises)
                self.aiDictationGrade = graded
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.gradedWords = graded.items
                    state.overallComment = graded.overallComment
                    state.stageLabel = "批改完成：对 \(graded.correctCount)/\(graded.totalCount) 题"
                    self.aiGradingVisual = state
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = false
                    state.errorMessage = "AI 批改暂不可用：\(error.localizedDescription)"
                    state.stageLabel = "AI 批改未能完成"
                    self.aiGradingVisual = state
                }
            }
        }
    }

    func handleCapturedRecitationPages(_ photos: [XiaoyaDeskCapturedPhoto]) {
        let pages = Array(photos.prefix(4))
        guard !pages.isEmpty, let item = selectedRecitation else { return }
        let pagesData = pages.map(\.jpegData)
        let activeAnns = activeRecitationAnnotations(for: item)
        let annTargets = activeAnns.map {
            ChineseRecitationAIGradeAnnotationTarget(
                index: $0.originalIndex,
                term: $0.annotation.term,
                meaning: $0.annotation.meaning
            )
        }
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        let expectedRecitationId = item.id
        isRunningAI = true
        aiGradingVisual = .initial(mode: .gradeRecitation, pagesData: pagesData)
        aiStatusText = pagesData.count > 1
            ? "小芽正在跨 \(pagesData.count) 页逐项批改《\(item.title)》…"
            : "小芽正在逐项批改《\(item.title)》…"
        activeAITask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.activeAITaskId == taskId {
                    self.isRunningAI = false
                    self.activeAITask = nil
                    self.activeAITaskId = nil
                }
            }
            do {
                let graded = try await self.pairing.streamAIGradeChineseRecitation(
                    imagesData: pagesData,
                    title: item.title,
                    author: item.author,
                    bodyLines: item.bodyLines,
                    annotations: annTargets,
                    onEvent: { [weak self] event in
                        await MainActor.run {
                            self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                        }
                    }
                )
                guard !Task.isCancelled,
                      self.activeAITaskId == taskId,
                      self.scope == expectedScope,
                      self.selectedRecitation?.id == expectedRecitationId else { return }
                self.applyRecitationAIGrade(graded, for: item)
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.gradedRecitationItems = graded.items
                    state.overallComment = graded.overallComment
                    state.stageLabel = "批改完成：对 \(graded.correctCount)/\(graded.totalCount) 项"
                    self.aiGradingVisual = state
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = false
                    state.errorMessage = "诗词 AI 批改暂不可用：\(error.localizedDescription)"
                    state.stageLabel = "AI 批改未能完成"
                    self.aiGradingVisual = state
                }
            }
        }
    }

    func handleCapturedPhoto(_ photo: XiaoyaDeskCapturedPhoto, mode: ChineseStudyCaptureMode) {
        if mode == .gradeDictation {
            handleCapturedDictationPages([photo])
            return
        }
        if mode == .gradeRecitation {
            handleCapturedRecitationPages([photo])
            return
        }
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        isRunningAI = true
        aiGradingVisual = .initial(mode: mode, imageData: photo.jpegData, paperType: mode == .scoreHandwriting ? selectedPaperType : "")
        switch mode {
        case .extractWords:
            aiStatusText = "小芽正在从照片中识取生字词语…"
            activeAITask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.activeAITaskId == taskId {
                        self.isRunningAI = false
                        self.activeAITask = nil
                        self.activeAITaskId = nil
                    }
                }
                do {
                    let candidates = try await self.pairing.streamExtractChineseStudyWords(
                        imageData: photo.jpegData,
                        mimeType: photo.mimeType,
                        onEvent: { [weak self] event in
                            await MainActor.run {
                                self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                            }
                        }
                    )
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    self.extractedWordCandidates = candidates
                    self.selectedExtractedWords = Set(candidates.map(\.text))
                    self.appendPhotoExtractedWordsToStage(candidates)
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = true
                        state.progress = 1.0
                        state.extractedCandidates = candidates
                        state.stageLabel = candidates.isEmpty ? "未识别到明显词语" : "已识取 \(candidates.count) 个词语"
                        state.overallComment = candidates.isEmpty
                            ? "照片里没有识别到明显词语，可以直接开口说或手动输入。"
                            : "已定位并识取 \(candidates.count) 个词语，确认后即可加入词库。"
                        self.aiGradingVisual = state
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = false
                        state.errorMessage = "识词失败：\(error.localizedDescription)"
                        state.stageLabel = "识词未能完成"
                        self.aiGradingVisual = state
                    }
                }
            }

        case .gradeDictation, .gradeRecitation:
            break

        case .scoreHandwriting:
            aiStatusText = "小芽正在按 25 分五维量表批改作业本…"
            let checkId = snapshot.todayHandwriting.checkId
            let day = snapshot.day
            let chosenPaper = selectedPaperType
            activeAITask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.activeAITaskId == taskId {
                        self.isRunningAI = false
                        self.activeAITask = nil
                        self.activeAITaskId = nil
                    }
                }
                do {
                    // Upload photo first so parents can inspect the exact page in Admin too
                    if let uploadedURL = try? await self.pairing.uploadChineseHandwritingPhoto(
                        checkId: checkId, day: day, imageData: photo.jpegData, mimeType: photo.mimeType
                    ) {
                        guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                        if !self.snapshot.todayHandwriting.photoURLs.contains(uploadedURL) {
                            self.snapshot.todayHandwriting.photoURLs.append(uploadedURL)
                        }
                    }
                    let scored = try await self.pairing.streamAIScoreChineseHandwriting(
                        checkId: checkId,
                        day: day,
                        imageData: photo.jpegData,
                        mimeType: photo.mimeType,
                        paperType: chosenPaper,
                        onEvent: { [weak self] event in
                            await MainActor.run {
                                self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                            }
                        }
                    )
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    let resolvedPaper = !scored.paperType.isEmpty ? scored.paperType : chosenPaper
                    self.snapshot.todayHandwriting.paperType = resolvedPaper
                    self.snapshot.todayHandwriting.aiScores = scored.aiScores
                    self.snapshot.todayHandwriting.aiTotal = scored.aiTotal
                    self.snapshot.todayHandwriting.aiFeedback = ChineseStudyAIFeedback(
                        firstImpression: scored.firstImpression,
                        paperType: resolvedPaper,
                        tianzigeAlignMode: scored.tianzigeAlignMode,
                        pageStats: scored.pageStats,
                        dimensionChecks: scored.dimensionChecks,
                        dimensionTags: scored.dimensionTags,
                        dimensionComments: scored.dimensionComments,
                        deductionAnnotations: scored.deductionAnnotations,
                        bestChars: Array(scored.bestChars.prefix(3)),
                        suggestedFixChar: scored.suggestedFixChar,
                        nextFocusOneLiner: scored.nextFocusOneLiner,
                        tomorrowGoalOptions: scored.tomorrowGoalOptions,
                        previousGoalCheck: scored.previousGoalCheck,
                        parentTip: scored.parentTip,
                        overallComment: scored.overallComment,
                        anchorCountUsed: scored.anchorCountUsed
                    )
                    // Pre-fill selfScores, 20-checkbox dimChecks, bestChars, and kidFixChar from AI
                    self.snapshot.todayHandwriting.selfScores = scored.aiScores
                    for (dimKey, flags) in scored.dimensionChecks where flags.count == 4 {
                        switch dimKey {
                        case "grid": self.dimChecks[.grid] = flags
                        case "spacing": self.dimChecks[.spacing] = flags
                        case "structure": self.dimChecks[.structure] = flags
                        case "mainStroke", "main_stroke": self.dimChecks[.mainStroke] = flags
                        case "neatness": self.dimChecks[.neatness] = flags
                        default: break
                        }
                    }
                    if !scored.bestChars.isEmpty {
                        self.snapshot.todayHandwriting.bestChars = Array(scored.bestChars.prefix(3))
                    }
                    if let fix = scored.suggestedFixChar, !fix.char.isEmpty {
                        self.snapshot.todayHandwriting.kidFixChar = fix
                    }
                    self.persistSnapshot()
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = true
                        state.progress = 1.0
                        state.firstImpression = scored.firstImpression
                        state.paperType = resolvedPaper
                        state.tianzigeAlignMode = scored.tianzigeAlignMode
                        state.pageStats = scored.pageStats
                        state.deductionAnnotations = scored.deductionAnnotations
                        state.aiTotal = scored.aiTotal
                        state.anchorCountUsed = scored.anchorCountUsed
                        state.parentTip = scored.parentTip
                        state.overallComment = scored.overallComment
                        state.bestChars = Array(scored.bestChars.prefix(3))
                        state.fixChar = scored.suggestedFixChar
                        state.nextFocusOneLiner = scored.nextFocusOneLiner
                        state.tomorrowGoalOptions = scored.tomorrowGoalOptions
                        state.previousGoalCheck = scored.previousGoalCheck
                        state.selectedTomorrowGoalId = self.snapshot.todayHandwriting.selectedTomorrowGoal?.id
                        state.stageLabel = "评分完成：\(scored.aiTotal)/25 分"
                        for idx in state.dimensions.indices {
                            let key = state.dimensions[idx].key
                            switch key {
                            case "grid": state.dimensions[idx].score = scored.aiScores.grid
                            case "spacing": state.dimensions[idx].score = scored.aiScores.spacing
                            case "structure": state.dimensions[idx].score = scored.aiScores.structure
                            case "mainStroke": state.dimensions[idx].score = scored.aiScores.mainStroke
                            case "neatness": state.dimensions[idx].score = scored.aiScores.neatness
                            default: break
                            }
                            if let checks = scored.dimensionChecks[key], checks.count == 4 {
                                state.dimensions[idx].checks = checks
                            }
                            if let tag = scored.dimensionTags[key], !tag.isEmpty {
                                state.dimensions[idx].tag = tag
                            }
                            if let comment = scored.dimensionComments[key], !comment.isEmpty {
                                state.dimensions[idx].comment = comment
                            }
                        }
                        self.aiGradingVisual = state
                    }
                    Task { @MainActor [weak self] in
                        await self?.refreshHandwritingProgress()
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = false
                        state.errorMessage = "AI 写字评分暂不可用：\(error.localizedDescription)"
                        state.stageLabel = "AI 评分未能完成"
                        self.aiGradingVisual = state
                    }
                }
            }
        }
    }

    func setAdvanceMode(_ mode: DictationAdvanceMode) {
        stopDictationPlayback()
        snapshot.rules.dictationAdvanceMode = mode
        persistSnapshot()
        if screen == .dictation && dictationPhase == .speak && mode == .auto {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        }
    }

    /// Expands single-character entries into natural teacher-style prompts (e.g. "温" -> "温暖的温")
    /// so TTS sounds natural and kids know which homophone to write; multi-character words stay pure.
    func spokenDictationPrompt(for item: ChineseStudyDictationItem) -> String {
        spokenPromptForText(item.text, preferredContext: item.contextWord, preferredPinyin: item.pinyin)
    }

    func spokenPromptForText(_ rawText: String, preferredContext: String = "", preferredPinyin: String = "") -> String {
        let word = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard word.count == 1 else { return word }

        // 1. Prefer an explicit 2~4 char context word containing this character (e.g. "好，好人的好。")
        let ctx = preferredContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if ctx.count >= 2 && ctx.count <= 4 && ctx.contains(word) {
            return "\(word)，\(ctx)的\(word)。"
        }
        // 2. Look up a crisp familiar Mandarin word from HanziStrokeDatabase
        let py = preferredPinyin.isEmpty ? Self.lookupPinyin(for: word) : preferredPinyin
        if let related = HanziStrokeDatabase.shared.relatedWords(character: word, pinyin: py, limit: 6)
            .first(where: { $0.count >= 2 && $0.count <= 4 && $0.contains(word) }) {
            return "\(word)，\(related)的\(word)。"
        }
        // 3. Fallback to any multi-character word in the kid's own word pool containing this character
        if let poolMatch = snapshot.words.first(where: { $0.text.count >= 2 && $0.text.count <= 4 && $0.text.contains(word) }) {
            return "\(word)，\(poolMatch.text)的\(word)。"
        }
        // 4. Last resort: add natural phrasing + period so TTS closes prosody cleanly
        return "\(word)，\(word)字的\(word)。"
    }

    func speakPlainText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let spoken = spokenPromptForText(trimmed)
        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            if let prepared = await self.resolveDictationAudio(for: spoken, style: "dictation_single", generation: gen),
               !Task.isCancelled, self.speechGeneration == gen {
                XiaoyaVoicePlayer.shared.playAudioData(
                    prepared.data,
                    bypassFocusMute: true,
                    playbackRate: prepared.playbackSpeed,
                    padLeadTailSilence: true
                )
                return
            }
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            if XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
            }
            XiaoyaVoicePlayer.shared.speakSystemFallback(spoken, bypassFocusMute: true, rateFactor: 0.92, pitchMultiplier: 1.0)
        }
    }

    /// Reads the current word with natural teacher-style phrasing and organic breath pause
    /// ("请写，词语……，词语。") in a single continuous cloud utterance so the two readings have
    /// genuine human cadence instead of replaying an identical waveform twice. Falls back to
    /// two-pass local speech when cloud TTS is unavailable.
    func speakCurrentWord(autoAdvanceAfter: Bool) {
        guard let item = currentDictationItem else { return }
        let wordIndex = currentIndex
        let word = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        let spokenText = spokenDictationPrompt(for: item)
        let explicitPinyin = item.pinyin.trimmingCharacters(in: .whitespacesAndNewlines)

        speechGeneration += 1
        let gen = speechGeneration
        currentWordPresentedUptime = ProcessInfo.processInfo.systemUptime
        speakTask?.cancel()
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = 0
        isDictationSpeaking = true
        dictationReadPass = 1

        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isDictationSpeaking = false
                    self.dictationReadPass = 0
                }
            }

            let preparedAudio = await self.resolveDictationAudio(
                for: spokenText,
                pinyin: explicitPinyin.isEmpty ? nil : explicitPinyin,
                style: "dictation_natural",
                generation: gen
            )
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            let completed: Bool
            if let preparedAudio {
                // Cloud audio already contains a natural teacher-style two-pass utterance with breath pause.
                self.dictationReadPass = 1
                let markHeardTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled, let self, self.speechGeneration == gen, self.isDictationSpeaking else { return }
                    self.spokenWordIndices.insert(wordIndex)
                }
                let passIndicatorTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(1800))
                    guard !Task.isCancelled, let self, self.speechGeneration == gen, self.isDictationSpeaking else { return }
                    self.dictationReadPass = 2
                }
                defer {
                    markHeardTask.cancel()
                    passIndicatorTask.cancel()
                }
                completed = await self.playSingleDictationPass(word: spokenText, preparedAudio: preparedAudio, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
            } else {
                if XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                    self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
                }
                // System fallback: keep explicit two-pass pause cadence.
                self.dictationReadPass = 1
                let pass1Done = await self.playSingleDictationPass(word: spokenText, preparedAudio: nil, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
                if pass1Done {
                    self.spokenWordIndices.insert(wordIndex)
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, self.speechGeneration == gen else { return }

                    self.dictationReadPass = 2
                    completed = await self.playSingleDictationPass(word: spokenText, preparedAudio: nil, generation: gen)
                    guard !Task.isCancelled, self.speechGeneration == gen else { return }
                } else {
                    completed = false
                }
            }

            self.isDictationSpeaking = false
            self.dictationReadPass = 0

            guard completed else {
                // Interrupted externally (e.g. another sound called XiaoyaVoicePlayer.stop):
                // never auto-advance over an interrupted word!
                if self.isAutoPlaying {
                    self.isAutoPlaying = false
                }
                self.showBanner("当前词播报被临时打断，点「重读」或「开始连播」继续")
                return
            }

            self.spokenWordIndices.insert(wordIndex)

            if autoAdvanceAfter && self.isAutoPlaying && self.snapshot.rules.dictationAdvanceMode == .auto {
                self.startDynamicPauseCountdown(for: word)
            }
        }
    }

    private func dictationLocalCacheKey(text: String, style: String, pinyin: String?) -> String {
        var key = "\(style)|\(text)"
        if let py = pinyin?.trimmingCharacters(in: .whitespacesAndNewlines), !py.isEmpty {
            key += "|py:\(py)"
        }
        return key
    }

    private func performCachedDictationFetch(
        prompt: String,
        pinyin: String?,
        style: String,
        modelRev: Int,
        localKey: String,
        retries: Int
    ) async -> (data: Data, playbackSpeed: Float)? {
        let inFlightKey = "r\(modelRev)|\(localKey)"
        if let existing = inFlightDictationTTS[inFlightKey] {
            if let result = await existing.value {
                return result
            }
            guard retries > 1, !Task.isCancelled else { return nil }
        }
        let maxAttempts = max(1, retries)
        let task = Task<(data: Data, playbackSpeed: Float)?, Never> { @MainActor [weak self] in
            defer { self?.inFlightDictationTTS.removeValue(forKey: inFlightKey) }
            for attempt in 1...maxAttempts {
                do {
                    let req = PlatformSpeechTTSRequest(
                        text: prompt,
                        voiceProfile: "dictation",
                        style: style,
                        format: "wav",
                        pinyin: pinyin
                    )
                    let tts = try await XiaoyaOSKernel.shared.synthesizeSpeech(req)
                    let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
                        tts.voiceId,
                        playbackSpeed: tts.playbackSpeed,
                        forRole: "dictation",
                        modelRevision: modelRev,
                        isFailover: tts.isFailover
                    )
                    XiaoyaVoicePlayer.shared.storeCachedAudio(
                        tts.audioData,
                        text: localKey,
                        voiceId: resolvedScope,
                        mimeType: tts.mimeType
                    )
                    return (tts.audioData, tts.playbackSpeed)
                } catch {
                    NSLog("[ChineseStudy] Dictation TTS attempt %d failed for '%@': %@", attempt, prompt, error.localizedDescription)
                    let isTimeout = (error as? URLError)?.code == .timedOut
                        || (error as NSError).code == NSURLErrorTimedOut
                    guard !isTimeout, attempt < maxAttempts, !Task.isCancelled else { return nil }
                    try? await Task.sleep(for: .milliseconds(350))
                }
            }
            return nil
        }
        inFlightDictationTTS[inFlightKey] = task
        return await task.value
    }

    func resolveDictationAudio(
        for word: String,
        pinyin: String? = nil,
        style: String = "dictation_single",
        generation gen: Int
    ) async -> (data: Data, playbackSpeed: Float)? {
        if !XiaoyaOSKernel.shared.hasPlatformTTSConfigured && scope != nil {
            await XiaoyaOSKernel.shared.refreshModelRegistry()
            guard !Task.isCancelled, speechGeneration == gen else { return nil }
        }
        guard XiaoyaOSKernel.shared.hasPlatformTTSConfigured else { return nil }
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: "dictation", modelRevision: modelRev)
        let localKey = dictationLocalCacheKey(text: word, style: style, pinyin: pinyin)
        if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: localKey, voiceId: cacheScope) {
            let speed = XiaoyaVoicePlayer.shared.resolvedPlaybackSpeed(forRole: "dictation", modelRevision: modelRev)
            return (cached, speed)
        }
        let fetched = await performCachedDictationFetch(
            prompt: word,
            pinyin: pinyin,
            style: style,
            modelRev: modelRev,
            localKey: localKey,
            retries: 2
        )
        guard !Task.isCancelled, speechGeneration == gen else { return nil }
        return fetched
    }

    private func prefetchSingleDictationEntry(
        prompt: String,
        pinyin: String?,
        localKey: String,
        modelRev: Int
    ) async -> Bool {
        guard !Task.isCancelled,
              screen == .dictation,
              dictationPhase == .ready || dictationPhase == .speak else {
            return false
        }
        let fetched = await performCachedDictationFetch(
            prompt: prompt,
            pinyin: pinyin,
            style: "dictation_natural",
            modelRev: modelRev,
            localKey: localKey,
            retries: 1
        )
        return fetched != nil
    }

    /// Quietly warms the local LRU disk cache for upcoming dictation words with bounded 2-way concurrency
    /// so switching words has zero wait and one slow upstream request never blocks the rest of the queue.
    func startDictationPrefetch(items: [ChineseStudyDictationItem], includeFirst: Bool = false) {
        dictationPrefetchTask?.cancel()
        let queueKey = items.map(\.text).joined(separator: "\u{1F}")
        dictationPrefetchKey = queueKey
        let targetItems = includeFirst ? items : Array(items.dropFirst())
        guard !targetItems.isEmpty else {
            dictationPrefetchTask = nil
            dictationPrefetchKey = ""
            return
        }
        struct PrefetchEntry: Sendable {
            let prompt: String
            let pinyin: String?
            let localKey: String
        }
        dictationPrefetchTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.dictationPrefetchKey == queueKey, !Task.isCancelled {
                    self.dictationPrefetchTask = nil
                }
            }
            if !includeFirst {
                // Yield slightly so the very first word starts synthesizing immediately without contention.
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self, !Task.isCancelled, self.screen == .dictation,
                  self.dictationPhase == .ready || self.dictationPhase == .speak else { return }
            if !XiaoyaOSKernel.shared.hasPlatformTTSConfigured && self.scope != nil {
                await XiaoyaOSKernel.shared.refreshModelRegistry()
            }
            guard !Task.isCancelled, self.screen == .dictation,
                  self.dictationPhase == .ready || self.dictationPhase == .speak,
                  XiaoyaOSKernel.shared.hasPlatformTTSConfigured else { return }

            var seen = Set<String>()
            var pending: [PrefetchEntry] = []
            for item in targetItems {
                let prompt = self.spokenDictationPrompt(for: item).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !prompt.isEmpty else { continue }
                let py = item.pinyin.trimmingCharacters(in: .whitespacesAndNewlines)
                let optionalPy = py.isEmpty ? nil : py
                let localKey = self.dictationLocalCacheKey(text: prompt, style: "dictation_natural", pinyin: optionalPy)
                guard seen.insert(localKey).inserted else { continue }
                pending.append(PrefetchEntry(prompt: prompt, pinyin: optionalPy, localKey: localKey))
            }
            guard !pending.isEmpty else { return }

            let maxConcurrent = 2
            var nextIdx = 0
            var activeCount = 0
            var consecutiveFailures = 0

            await withTaskGroup(of: Bool.self) { group in
                while true {
                    while activeCount < maxConcurrent && nextIdx < pending.count && !Task.isCancelled
                        && self.screen == .dictation
                        && (self.dictationPhase == .ready || self.dictationPhase == .speak) {
                        let entry = pending[nextIdx]
                        nextIdx += 1
                        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
                        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: "dictation", modelRevision: modelRev)
                        if XiaoyaVoicePlayer.shared.cachedAudioData(text: entry.localKey, voiceId: cacheScope) != nil {
                            continue
                        }
                        activeCount += 1
                        let prompt = entry.prompt
                        let pinyin = entry.pinyin
                        let localKey = entry.localKey
                        group.addTask { [weak self] in
                            guard let self else { return false }
                            return await self.prefetchSingleDictationEntry(
                                prompt: prompt,
                                pinyin: pinyin,
                                localKey: localKey,
                                modelRev: modelRev
                            )
                        }
                    }
                    guard activeCount > 0 else { break }
                    guard let succeeded = await group.next() else { break }
                    activeCount -= 1
                    if Task.isCancelled || self.screen != .dictation
                        || (self.dictationPhase != .ready && self.dictationPhase != .speak) {
                        group.cancelAll()
                        break
                    }
                    if succeeded {
                        consecutiveFailures = 0
                    } else {
                        consecutiveFailures += 1
                        if consecutiveFailures >= 3 {
                            group.cancelAll()
                            break
                        }
                    }
                }
            }
        }
    }

    @discardableResult
    func playSingleDictationPass(
        word: String,
        preparedAudio: (data: Data, playbackSpeed: Float)?,
        generation gen: Int
    ) async -> Bool {
        guard !Task.isCancelled, speechGeneration == gen else { return false }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            var resumed = false
            let resolveOnce: @MainActor (Bool) -> Void = { completed in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: completed)
            }
            if let preparedAudio {
                let started = XiaoyaVoicePlayer.shared.playAudioData(
                    preparedAudio.data,
                    bypassFocusMute: true,
                    volume: 1.0,
                    playbackRate: preparedAudio.playbackSpeed,
                    padLeadTailSilence: true,
                    onFinish: { resolveOnce(true) },
                    onInterrupted: { resolveOnce(false) }
                )
                if !started {
                    resolveOnce(false)
                }
            } else {
                let started = XiaoyaVoicePlayer.shared.speakSystemFallback(
                    word,
                    bypassFocusMute: true,
                    rateFactor: 0.92,
                    pitchMultiplier: 1.0,
                    volume: 1.0,
                    onFinish: { resolveOnce(true) },
                    onInterrupted: { resolveOnce(false) }
                )
                if !started {
                    resolveOnce(false)
                }
            }
        }
    }

    func presentCurrentWorkoutItem(autoAdvanceAfter: Bool) {
        switch dictationSection {
        case .words:
            speakCurrentWord(autoAdvanceAfter: autoAdvanceAfter)
        case .pinyin:
            // Never pronounce Part 2's character/word aloud so the kid genuinely recalls its pinyin!
            speakTask?.cancel()
            autoPlayTimerTask?.cancel()
            isDictationSpeaking = false
            dictationReadPass = 0
            pauseCountdownSeconds = 0
            if autoAdvanceAfter && isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto {
                startWorkoutCountdown(seconds: 10)
            }
        case .polyphone:
            if polyphonePromptStyle == .sentence {
                speakCurrentPolyphoneSentence(autoAdvanceAfter: autoAdvanceAfter)
            } else {
                speakTask?.cancel()
                autoPlayTimerTask?.cancel()
                isDictationSpeaking = false
                dictationReadPass = 0
                pauseCountdownSeconds = 0
                if autoAdvanceAfter && isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto {
                    startWorkoutCountdown(seconds: 10)
                }
            }
        }
    }

    func speakCurrentPolyphoneSentence(autoAdvanceAfter: Bool) {
        guard let item = currentPolyphoneItem else { return }
        let sentence = item.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }

        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = 0
        isDictationSpeaking = true
        dictationReadPass = 1

        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isDictationSpeaking = false
                    self.dictationReadPass = 0
                }
            }
            let audio = await self.resolveDictationAudio(for: sentence, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            if audio == nil && XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
            }
            let completed = await self.playSingleDictationPass(word: sentence, preparedAudio: audio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            self.isDictationSpeaking = false
            self.dictationReadPass = 0

            guard completed else {
                if self.isAutoPlaying {
                    self.isAutoPlaying = false
                }
                return
            }

            if autoAdvanceAfter && self.isAutoPlaying && self.snapshot.rules.dictationAdvanceMode == .auto {
                self.startWorkoutCountdown(seconds: 10)
            }
        }
    }

    func setPolyphonePromptStyle(_ style: DictationPolyphoneMode) {
        guard polyphoneQueue.indices.contains(polyphoneIndex), style != polyphonePromptStyle else { return }
        let current = polyphoneQueue[polyphoneIndex]
        let replacement = DictationPolyphoneQuestion(item: current.item, mode: style)
        guard !polyphoneQueue.contains(where: { $0.id == replacement.id }) else {
            showBanner("本次已有这道题，请按当前模式作答")
            return
        }
        stopDictationPlayback()
        gradeMarks[current.id] = nil
        polyphoneQueue[polyphoneIndex] = replacement
        aiDictationGrade = nil
        isWordMasked = true
        if dictationSection == .polyphone && dictationPhase == .speak {
            let isAuto = snapshot.rules.dictationAdvanceMode == .auto
            isAutoPlaying = isAuto
            presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
        }
    }

    func jumpToDictationSection(_ section: ChineseDictationSection) {
        guard availableDictationSections.contains(section) else { return }
        stopDictationPlayback()
        dictationSection = section
        isWordMasked = true
        let isAuto = snapshot.rules.dictationAdvanceMode == .auto
        isAutoPlaying = isAuto
        presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
    }

    func togglePlayOrSpeakCurrent() {
        if snapshot.rules.dictationAdvanceMode == .manual {
            presentCurrentWorkoutItem(autoAdvanceAfter: false)
        } else if isAutoPlaying {
            stopDictationPlayback()
        } else {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        }
    }

    var isAtVeryFirstWorkoutItem: Bool {
        guard let firstSection = availableDictationSections.first else { return true }
        if dictationSection != firstSection { return false }
        switch dictationSection {
        case .words: return currentIndex == 0
        case .pinyin: return pinyinIndex == 0
        case .polyphone: return polyphoneIndex == 0
        }
    }

    var isAtVeryLastWorkoutItem: Bool {
        guard let lastSection = availableDictationSections.last else { return true }
        if dictationSection != lastSection { return false }
        switch dictationSection {
        case .words: return currentIndex >= max(0, dictationQueue.count - 1)
        case .pinyin: return pinyinIndex >= max(0, pinyinQueue.count - 1)
        case .polyphone: return polyphoneIndex >= max(0, polyphoneQueue.count - 1)
        }
    }

    func moveToPreviousWord() {
        stopDictationPlayback()
        isWordMasked = true
        let sections = availableDictationSections
        switch dictationSection {
        case .words:
            guard currentIndex > 0 else { return }
            currentIndex -= 1
        case .pinyin:
            if pinyinIndex > 0 {
                pinyinIndex -= 1
            } else if let idx = sections.firstIndex(of: .pinyin), idx > 0 {
                let prev = sections[idx - 1]
                dictationSection = prev
                if prev == .words { currentIndex = max(0, dictationQueue.count - 1) }
            } else {
                return
            }
        case .polyphone:
            if polyphoneIndex > 0 {
                polyphoneIndex -= 1
            } else if let idx = sections.firstIndex(of: .polyphone), idx > 0 {
                let prev = sections[idx - 1]
                dictationSection = prev
                if prev == .pinyin { pinyinIndex = max(0, pinyinQueue.count - 1) }
                else if prev == .words { currentIndex = max(0, dictationQueue.count - 1) }
            } else {
                return
            }
        }
        lastDictationStepUptime = ProcessInfo.processInfo.systemUptime
        presentCurrentWorkoutItem(autoAdvanceAfter: false)
    }

    var unplayedDictationWordIndices: [Int] {
        dictationQueue.indices.filter { !spokenWordIndices.contains($0) }
    }

    var unplayedDictationWordCount: Int {
        unplayedDictationWordIndices.count
    }

    func jumpToFirstUnplayedWord() {
        guard let firstMissing = unplayedDictationWordIndices.first else { return }
        stopDictationPlayback()
        dictationSection = .words
        currentIndex = firstMissing
        isWordMasked = true
        dictationPhase = .speak
        let isAuto = snapshot.rules.dictationAdvanceMode == .auto
        isAutoPlaying = isAuto
        presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
    }

    func moveToNextWord(fromAutoCountdown: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !fromAutoCountdown {
            // Debounce accidental rapid double-taps on Spacebar or「下一个」.
            if (now - lastDictationStepUptime) < 0.45 {
                return
            }
            // Guard against skipping an unheard word while its TTS audio is still loading or just started.
            if dictationSection == .words,
               !spokenWordIndices.contains(currentIndex),
               (now - currentWordPresentedUptime) < 1.2 {
                showBanner("正在报读当前词，请听完再切下一个")
                return
            }
        }
        lastDictationStepUptime = now

        let wasAuto = isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto
        stopDictationPlayback()
        isWordMasked = true
        let sections = availableDictationSections
        switch dictationSection {
        case .words:
            if currentIndex < dictationQueue.count - 1 {
                currentIndex += 1
            } else if let idx = sections.firstIndex(of: .words), idx + 1 < sections.count {
                let next = sections[idx + 1]
                dictationSection = next
                if next == .pinyin {
                    pinyinIndex = 0
                    showBanner("第一题写完啦！进入第二题：给重点字注音")
                } else if next == .polyphone {
                    polyphoneIndex = 0
                    showBanner("第一题写完啦！进入多音字实战")
                }
            } else {
                dictationPhase = .grade
                return
            }
        case .pinyin:
            if pinyinIndex < pinyinQueue.count - 1 {
                pinyinIndex += 1
            } else if let idx = sections.firstIndex(of: .pinyin), idx + 1 < sections.count {
                let next = sections[idx + 1]
                dictationSection = next
                if next == .polyphone {
                    polyphoneIndex = 0
                    showBanner("注音写完啦！进入第三题：多音字实战")
                }
            } else {
                dictationPhase = .grade
                return
            }
        case .polyphone:
            if polyphoneIndex < polyphoneQueue.count - 1 {
                polyphoneIndex += 1
            } else {
                dictationPhase = .grade
                return
            }
        }
        if wasAuto {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        } else {
            // Always speak the newly focused item once (even if paused in auto mode) so stepping never lands in silence.
            presentCurrentWorkoutItem(autoAdvanceAfter: false)
        }
    }

    func peekWordForThreeSeconds() {
        peekTask?.cancel()
        if !isWordMasked {
            isWordMasked = true
            return
        }
        isWordMasked = false
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.isWordMasked = true
        }
    }

    func stopDictationPlayback() {
        speechGeneration += 1
        isAutoPlaying = false
        isDictationSpeaking = false
        dictationReadPass = 0
        pauseCountdownSeconds = 0
        speakTask?.cancel()
        speakTask = nil
        autoPlayTimerTask?.cancel()
        autoPlayTimerTask = nil
        peekTask?.cancel()
        peekTask = nil
        XiaoyaVoicePlayer.shared.stop()
    }

    func startDynamicPauseCountdown(for wordText: String) {
        let totalSeconds = EbbinghausScheduler.dynamicPauseSeconds(for: wordText, rules: snapshot.rules)
        startWorkoutCountdown(seconds: totalSeconds)
    }

    func startWorkoutCountdown(seconds: Int) {
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = max(3, seconds)
        autoPlayTimerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.pauseCountdownSeconds > 0 && !Task.isCancelled && self.isAutoPlaying {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, self.isAutoPlaying else { return }
                self.pauseCountdownSeconds -= 1
            }
            guard !Task.isCancelled, self.isAutoPlaying else { return }
            if !self.isAtVeryLastWorkoutItem {
                self.moveToNextWord(fromAutoCountdown: true)
            } else {
                self.stopDictationPlayback()
                self.showBanner("全部题目做完啦！点「去对答案」逐项核对吧")
            }
        }
    }

    var totalWorkoutCheckItems: Int {
        dictationQueue.count + pinyinQueue.count + polyphoneQueue.count
    }

    var questionKeys: [String] {
        dictationQueue.map(\.text) + dictationExercises.map(\.text)
    }

    var gradedWordCount: Int { questionKeys.filter { gradeMarks[$0] != nil }.count }
    var ungradedWordCount: Int { totalWorkoutCheckItems - gradedWordCount }
    var allDictationWordsGraded: Bool { totalWorkoutCheckItems > 0 && ungradedWordCount == 0 }
    var totalWorkoutWrongCount: Int { questionKeys.filter { gradeMarks[$0] == false }.count }

    func setGradeMark(for text: String, isCorrect: Bool) {
        gradeMarks[text] = isCorrect
    }

    func submitDictationGrading() {
        stopDictationPlayback()
        guard dictationPhase == .grade, allDictationWordsGraded else { return }
        let attempts = dictationQueue.map {
            DictationAttemptInput(text: $0.text, isWrong: gradeMarks[$0.text] == false, lessonId: $0.lessonId)
        } + dictationExercises.map {
            DictationAttemptInput(text: $0.text, isWrong: gradeMarks[$0.text] == false, exercise: $0)
        }
        // Always generate a unique sessionId per submission so manual_drill / final_sprint
        // sessions (which do not flip `todaySession.submitted`) never occupy a shared
        // `sess-YYYY-MM-DD` slot and collide with subsequent same-day dictation submissions.
        let sessionId = "sess-\(snapshot.day.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        let outcome = EbbinghausScheduler.applyDictationResults(
            words: snapshot.words + (snapshot.exerciseReviews ?? []),
            attempts: attempts,
            today: snapshot.day,
            sessionId: sessionId,
            rules: snapshot.rules
        )
        let targetLessonIdSet: Set<String>
        if activeSessionIsCustomLessons {
            targetLessonIdSet = Set(activeSessionLessonIds)
        } else if !isComebackSession {
            targetLessonIdSet = Set(
                snapshot.lessons
                    .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                    .map(\.id)
            )
        } else {
            targetLessonIdSet = Set(activeSessionLessonIds)
        }

        let correctCount = attempts.filter { !$0.isWrong }.count
        let accuracy = attempts.isEmpty ? 0.0 : Double(correctCount) / Double(attempts.count)
        let minAccuracy = isComebackSession
            ? 0.80
            : XiaoyaOSKernel.shared.growth.snapshot.growthRules.dictationMinAccuracy
        let sessionPassed = !attempts.isEmpty && accuracy >= minAccuracy
        // Submitting any non-empty dictation completes the covered lessons & calendar homework;
        // `dictationMinAccuracy` (e.g. 90%) gates orchard rewards and final sprint badges only.
        let hasSubmittedItems = !attempts.isEmpty

        var sessionLessonIds: [String] = []
        var sessionLessonLabels: [String] = []
        for idx in snapshot.lessons.indices {
            let lid = snapshot.lessons[idx].id
            if targetLessonIdSet.contains(lid) {
                if activeFinalSprintDay == nil && hasSubmittedItems && snapshot.lessons[idx].status == .pending {
                    snapshot.lessons[idx].status = .completed
                    snapshot.lessons[idx].completedDay = snapshot.day
                }
                sessionLessonIds.append(lid)
                sessionLessonLabels.append(Self.formattedLessonDisplayTitle(snapshot.lessons[idx]))
            }
        }

        snapshot.words = outcome.updatedWords.filter { $0.exercise == nil }
        snapshot.exerciseReviews = outcome.updatedWords.filter { $0.exercise != nil }
        lastSubmittedDictationItems = outcome.sessionItems

        let submittedSessionKind = activeSessionIsCustomLessons ? "lesson" : "combined"
        let submittedTrack: String = {
            if activeFinalSprintDay != nil { return "final_sprint" }
            if activeSessionIsCustomLessons { return "manual_drill" }
            return "calendar"
        }()
        if submittedTrack == "calendar" {
            let mergedIds = Array(NSOrderedSet(array: snapshot.todaySession.lessonIds + sessionLessonIds).compactMap { $0 as? String })
            let mergedLabels = Array(NSOrderedSet(array: snapshot.todaySession.lessonLabels + sessionLessonLabels).compactMap { $0 as? String })
            snapshot.todaySession = ChineseStudyTodaySessionState(
                sessionId: sessionId,
                day: snapshot.day,
                submitted: true,
                lessonIds: mergedIds,
                lessonLabels: mergedLabels,
                items: outcome.sessionItems
            )
        }
        if activeSessionIsCustomLessons {
            selectedDictationLessonIds = []
        }

        if let sprintDay = activeFinalSprintDay {
            recordFinalSprintDictationOutcome(
                day: sprintDay,
                subKind: activeFinalSprintSubKind,
                total: attempts.count,
                correct: correctCount,
                passed: sessionPassed
            )
        }

        dictationPhase = .summary

        if scope == nil {
            let energy = max(1, correctCount / 2)
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "dictation_complete",
                minutes: 8,
                energy: energy,
                stars: 1,
                note: "今日默写 \(attempts.count) 题，对 \(correctCount) 题",
                eventId: "chinese-dictation-\(snapshot.day.rawValue)"
            )
            if hasSubmittedItems && submittedTrack == "calendar" {
                completeLinkedHomeworkIfPresent(id: "dictation-plan-\(snapshot.day.rawValue)")
            }
        } else {
            let payload = ChineseStudyDictationSessionPayload(
                sessionId: sessionId,
                day: snapshot.day,
                lessonIds: sessionLessonIds.filter { !$0.hasPrefix("seed-") },
                attempts: attempts.map {
                    ChineseStudyDictationAttemptPayload(
                        text: $0.text,
                        isWrong: $0.isWrong,
                        lessonId: ($0.lessonId?.hasPrefix("seed-") == true) ? nil : $0.lessonId,
                        exercise: $0.exercise
                    )
                },
                isComeback: isComebackSession ? true : nil,
                kind: submittedSessionKind,
                track: submittedTrack,
                photoIds: aiDictationGrade?.photoIds,
                aiGrading: aiDictationGrade
            )
            let eventId = "dict-\(sessionId)"
            let activeScope = scope
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let receipt = try await self.pairing.submitChineseDictationSessionDirect(payload, idempotencyKey: eventId)
                    guard self.scope == activeScope else { return }
                    self.lastDictationReward = receipt
                    await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                    if let activeScope, let growthSnap = try? await self.pairing.fetchGrowthSnapshot(scope: activeScope) {
                        guard self.scope == activeScope else { return }
                        XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growthSnap, scope: activeScope)
                    }
                    if let activeScope,
                       let remoteDetail = try? await self.pairing.fetchChineseStudyTodayDetail(day: self.snapshot.day, scope: activeScope)
                    {
                        guard self.scope == activeScope else { return }
                        self.snapshot = Self.rolloverToTodayIfNeeded(remoteDetail.snapshot, today: self.snapshot.day)
                        self.activeTomorrowGoal = remoteDetail.activeTomorrowGoal
                        self.persistSnapshot()
                    }
                    await self.homework?.refresh()
                    await self.loadDictationCalendar()
                } catch {
                    self.enqueueOutbox(eventId: eventId, kind: .submitDictationSession, encodable: payload)
                }
            }
        }
        persistSnapshot()
    }

}
