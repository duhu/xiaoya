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
    // MARK: - Mandatory Recitation & Poetry Writing Studio

    var selectedRecitation: ChineseRecitationItem? {
        if let id = selectedRecitationId, let found = recitationItems.first(where: { $0.id == id }) {
            return found
        }
        return recitationItems.first
    }

    static let dailyRecitationGoalLimit = 2

    /// Today's calm, capped list of mandatory recitations (at most 2/day, counting items already done today).
    var todayFocusedRecitationIds: [String] {
        EbbinghausScheduler.dailyFocusedRecitationIds(
            allDueIds: dueRecitationIds,
            completedTodayIds: completedRecitationTodayIds,
            dailyLimit: Self.dailyRecitationGoalLimit
        )
    }

    var recitationPendingDueCount: Int {
        todayFocusedRecitationIds.count
    }

    var isImmersiveRecitationWriting: Bool {
        screen == .recitation && recitationMode == .fullWrite && recitationPhase == .study
    }

    func activeRecitationAnnotations(for item: ChineseRecitationItem) -> [ChineseRecitationAnnotationEntry] {
        let all = item.annotations.enumerated().map {
            ChineseRecitationAnnotationEntry(originalIndex: $0.offset, annotation: $0.element)
        }
        if recitationAnnotationScope == .textbookOnly && item.hasTextbookAnnotations {
            return all.filter(\.annotation.isTextbook)
        }
        return all
    }

    var currentRecitationAnnotations: [ChineseRecitationAnnotationEntry] {
        guard let item = selectedRecitation else { return [] }
        return activeRecitationAnnotations(for: item)
    }

    var totalRecitationCheckItemCount: Int {
        guard let item = selectedRecitation else { return 0 }
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return 1 + (hasAuthor ? 1 : 0) + item.bodyLines.count + activeRecitationAnnotations(for: item).count
    }

    var unmarkedRecitationItemCount: Int {
        guard let item = selectedRecitation else { return 0 }
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var marked = 0
        if recitationTitleMark != nil { marked += 1 }
        if hasAuthor && recitationAuthorMark != nil { marked += 1 }
        marked += (0..<item.bodyLines.count).filter { recitationLineMarks[$0] != nil }.count
        let activeAnns = activeRecitationAnnotations(for: item)
        marked += activeAnns.filter { recitationAnnotationMarks[$0.originalIndex] != nil }.count
        return max(0, totalRecitationCheckItemCount - marked)
    }

    var allRecitationItemsMarked: Bool {
        guard selectedRecitation != nil, totalRecitationCheckItemCount > 0 else { return false }
        return unmarkedRecitationItemCount == 0
    }

    func aiRecitationGradeItem(id: String) -> ChineseRecitationAIGradeItem? {
        aiRecitationGrade?.items.first(where: { $0.id == id })
    }

    func applyRecitationSnapshot(_ remote: ChineseRecitationDeviceSnapshot) {
        recitationItems = remote.items
        dueRecitationIds = remote.dueItemIds
        completedRecitationTodayIds = Set(remote.completedTodayIds)
        if let current = selectedRecitationId, remote.items.contains(where: { $0.id == current }) {
            return
        }
        let firstUnfinishedDue = todayFocusedRecitationIds.first
            ?? remote.dueItemIds.first(where: { !completedRecitationTodayIds.contains($0) })
        selectedRecitationId = firstUnfinishedDue ?? remote.dueItemIds.first ?? remote.items.first?.id
    }

    func resetRecitationDraftState() {
        recitationSessionId = UUID().uuidString
        recitationTitleMark = nil
        recitationAuthorMark = nil
        recitationLineMarks = [:]
        recitationAnnotationMarks = [:]
        aiRecitationGrade = nil
        isRecitationPeeking = false
    }

    func openRecitationWorkspace(selectingId: String? = nil) {
        stopDictationPlayback()
        stopVoiceNoteCapture()
        stopRecitationPlayback()
        if let selectingId, recitationItems.contains(where: { $0.id == selectingId }) {
            selectedRecitationId = selectingId
        } else if selectedRecitationId == nil || !recitationItems.contains(where: { $0.id == selectedRecitationId }) {
            let firstUnfinishedDue = todayFocusedRecitationIds.first
                ?? dueRecitationIds.first(where: { !completedRecitationTodayIds.contains($0) })
            selectedRecitationId = firstUnfinishedDue ?? dueRecitationIds.first ?? recitationItems.first?.id
        }
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
        screen = .recitation
    }

    func selectRecitation(id: String) {
        stopRecitationPlayback()
        selectedRecitationId = id
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
    }

    func setRecitationMode(_ mode: ChineseRecitationPracticeMode) {
        if mode == .fullWrite {
            startRecitationWrite()
            return
        }
        stopRecitationPlayback()
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
    }

    func setRecitationAnnotationScope(_ scope: ChineseRecitationAnnotationScope) {
        guard recitationAnnotationScope != scope else { return }
        recitationAnnotationScope = scope
        if recitationWriteStep == .annotations && currentRecitationAnnotations.isEmpty {
            recitationWriteStep = .readyToGrade
        }
    }

    func startRecitationWrite() {
        guard selectedRecitation != nil else { return }
        stopDictationPlayback()
        stopVoiceNoteCapture()
        stopRecitationPlayback()
        recitationMode = .fullWrite
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
        speakCurrentRecitationWriteStep()
    }

    func exitRecitationWrite() {
        stopRecitationPlayback()
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        isRecitationPeeking = false
    }

    func advanceRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        isRecitationPeeking = false
        let anns = activeRecitationAnnotations(for: item)
        switch recitationWriteStep {
        case .title:
            recitationWriteStep = .authorAndBody
            speakCurrentRecitationWriteStep()
        case .authorAndBody:
            if !anns.isEmpty {
                recitationWriteStep = .annotations
                stopRecitationPlayback()
            } else {
                recitationWriteStep = .readyToGrade
                stopRecitationPlayback()
            }
        case .annotations:
            recitationWriteStep = .readyToGrade
            stopRecitationPlayback()
        case .readyToGrade:
            openRecitationPhotoGrading()
        }
    }

    func retreatRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        isRecitationPeeking = false
        let anns = activeRecitationAnnotations(for: item)
        switch recitationWriteStep {
        case .title:
            repeatCurrentRecitationPrompt()
        case .authorAndBody:
            recitationWriteStep = .title
            speakCurrentRecitationWriteStep()
        case .annotations:
            recitationWriteStep = .authorAndBody
            stopRecitationPlayback()
        case .readyToGrade:
            if !anns.isEmpty {
                recitationWriteStep = .annotations
                stopRecitationPlayback()
            } else {
                recitationWriteStep = .authorAndBody
                stopRecitationPlayback()
            }
        }
    }

    func repeatCurrentRecitationPrompt() {
        speakCurrentRecitationWriteStep()
    }

    func openRecitationPhotoGrading() {
        guard selectedRecitation != nil else { return }
        stopRecitationPlayback()
        activeCaptureMode = .gradeRecitation
    }

    func spokenRecitationText(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "鹿柴", with: "鹿寨")
            .replacingOccurrences(of: "［", with: " ")
            .replacingOccurrences(of: "］", with: " ")
            .replacingOccurrences(of: "[", with: " ")
            .replacingOccurrences(of: "]", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func speakRecitationPromptText(_ text: String) {
        let clean = spokenRecitationText(text)
        guard !clean.isEmpty else { return }
        stopRecitationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = nil
        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let audio = await self.resolveDictationAudio(for: clean, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: clean, preparedAudio: audio, generation: gen)
        }
    }

    func speakCurrentRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        switch recitationWriteStep {
        case .title:
            speakRecitationPromptText("请默写标题，\(item.title)")
        case .authorAndBody:
            let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            speakRecitationPromptText(hasAuthor ? "请默写作者和正文" : "请默写正文")
        case .annotations:
            stopRecitationPlayback()
        case .readyToGrade:
            speakRecitationPromptText("默写完成，可以拍照批改对答案啦")
        }
    }

    func speakRecitationLine(index: Int) {
        guard let item = selectedRecitation, item.bodyLines.indices.contains(index) else { return }
        let line = spokenRecitationText(item.bodyLines[index])
        guard !line.isEmpty else { return }
        stopRecitationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = index
        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let audio = await self.resolveDictationAudio(for: line, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: line, preparedAudio: audio, generation: gen)
        }
    }

    func speakRecitationFull() {
        if isRecitationSpeaking {
            stopRecitationPlayback()
            return
        }
        guard let item = selectedRecitation, !item.bodyLines.isEmpty else { return }
        stopDictationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = nil

        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let header = self.spokenRecitationText(item.author.isEmpty ? item.title : "\(item.title)，\(item.author)")
            let headerAudio = await self.resolveDictationAudio(for: header, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: header, preparedAudio: headerAudio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            for (idx, rawLine) in item.bodyLines.enumerated() {
                let line = self.spokenRecitationText(rawLine)
                guard !line.isEmpty else { continue }
                self.speakingRecitationLineIndex = idx
                let audio = await self.resolveDictationAudio(for: line, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
                await self.playSingleDictationPass(word: line, preparedAudio: audio, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
                if idx < item.bodyLines.count - 1 {
                    try? await Task.sleep(for: .milliseconds(550))
                    guard !Task.isCancelled, self.speechGeneration == gen else { return }
                }
            }
        }
    }

    func stopRecitationPlayback() {
        speechGeneration += 1
        isRecitationSpeaking = false
        speakingRecitationLineIndex = nil
        isRecitationPeeking = false
        recitationSpeakTask?.cancel()
        recitationSpeakTask = nil
        recitationPeekTask?.cancel()
        recitationPeekTask = nil
        XiaoyaVoicePlayer.shared.stop()
    }

    func peekRecitationForThreeSeconds() {
        recitationPeekTask?.cancel()
        if isRecitationPeeking {
            isRecitationPeeking = false
            return
        }
        isRecitationPeeking = true
        recitationPeekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.isRecitationPeeking = false
        }
    }

    func startRecitationSelfCheck(preserveExistingMarks: Bool = false) {
        stopRecitationPlayback()
        if !preserveExistingMarks {
            resetRecitationDraftState()
        }
        recitationMode = .fullWrite
        recitationPhase = .check
    }

    func applyRecitationAIGrade(_ graded: ChineseRecitationAIGradeResponse, for item: ChineseRecitationItem) {
        aiRecitationGrade = graded
        recitationTitleMark = nil
        recitationAuthorMark = nil
        recitationLineMarks = [:]
        recitationAnnotationMarks = [:]
        for entry in graded.items where !entry.requiresConfirmation {
            let isCorrect = !entry.isWrong
            switch entry.section {
            case "title":
                recitationTitleMark = isCorrect
            case "author":
                recitationAuthorMark = isCorrect
            case "body":
                if item.bodyLines.indices.contains(entry.index) {
                    recitationLineMarks[entry.index] = isCorrect
                }
            case "annotation":
                if item.annotations.indices.contains(entry.index) {
                    recitationAnnotationMarks[entry.index] = isCorrect
                }
            default:
                break
            }
        }
    }

    func setRecitationTitleMark(_ isCorrect: Bool) {
        recitationTitleMark = isCorrect
    }

    func setRecitationAuthorMark(_ isCorrect: Bool) {
        recitationAuthorMark = isCorrect
    }

    func setRecitationLineMark(index: Int, isCorrect: Bool) {
        recitationLineMarks[index] = isCorrect
    }

    func setRecitationAnnotationMark(originalIndex: Int, isCorrect: Bool) {
        recitationAnnotationMarks[originalIndex] = isCorrect
    }

    func markAllUncheckedRecitationCorrect() {
        guard let item = selectedRecitation else { return }
        if recitationTitleMark == nil { recitationTitleMark = true }
        if !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && recitationAuthorMark == nil {
            recitationAuthorMark = true
        }
        for idx in item.bodyLines.indices where recitationLineMarks[idx] == nil {
            recitationLineMarks[idx] = true
        }
        for entry in activeRecitationAnnotations(for: item) where recitationAnnotationMarks[entry.originalIndex] == nil {
            recitationAnnotationMarks[entry.originalIndex] = true
        }
    }

    func submitRecitationSession() async {
        guard let item = selectedRecitation, !isSubmittingRecitation else { return }
        if recitationMode != .listen && !allRecitationItemsMarked {
            showBanner("还有 \(unmarkedRecitationItemCount) 项未核对，请逐项点「对了」或「错了」")
            return
        }
        stopRecitationPlayback()
        isSubmittingRecitation = true
        defer { isSubmittingRecitation = false }

        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeAnns = activeRecitationAnnotations(for: item)
        let missedTitle: Bool
        let missedAuthor: Bool
        let missedIndices: [Int]
        let missedAnnotationIndices: [Int]
        let totalItems: Int
        let annotationTotal: Int

        if recitationMode == .listen {
            missedTitle = false
            missedAuthor = false
            missedIndices = []
            missedAnnotationIndices = []
            annotationTotal = 0
            totalItems = max(1, item.bodyLines.count)
        } else {
            missedTitle = (recitationTitleMark == false)
            missedAuthor = hasAuthor && (recitationAuthorMark == false)
            missedIndices = (0..<item.bodyLines.count).filter { recitationLineMarks[$0] == false }
            missedAnnotationIndices = activeAnns
                .map(\.originalIndex)
                .filter { recitationAnnotationMarks[$0] == false }
                .sorted()
            annotationTotal = activeAnns.count
            totalItems = max(1, 1 + (hasAuthor ? 1 : 0) + item.bodyLines.count + annotationTotal)
        }
        let missedTotal = (missedTitle ? 1 : 0) + (missedAuthor ? 1 : 0) + missedIndices.count + missedAnnotationIndices.count
        let correctItems = max(0, totalItems - missedTotal)
        let allCorrect = (missedTotal == 0)
        let today = snapshot.day

        let originalScope = scope
        let originalId = recitationSessionId
        if scope != nil && !item.id.hasPrefix("seed-rc-") {
            do {
                let req = ChineseRecitationSessionRequest(
                    itemId: item.id,
                    day: today.rawValue,
                    mode: recitationMode.rawValue,
                    missedIndices: missedIndices,
                    missedTitle: missedTitle,
                    missedAuthor: missedAuthor,
                    missedAnnotationIndices: missedAnnotationIndices,
                    annotationTotal: annotationTotal,
                    sessionId: originalId
                )
                let res = try await pairing.submitChineseRecitationSession(req)
                guard scope == originalScope, originalId == recitationSessionId else { return }
                if let idx = recitationItems.firstIndex(where: { $0.id == res.item.id }) {
                    recitationItems[idx] = res.item
                }
                completedRecitationTodayIds.insert(item.id)
                if allCorrect || recitationMode == .listen {
                    dueRecitationIds.removeAll { $0 == item.id }
                }
                markFinalSprintRecitationCompletedIfMatched(title: item.title, day: today.rawValue)
                let fallbackMsg = recitationMode == .listen
                    ? "完成《\(item.title)》全文听读，小芽能量 +2"
                    : "完成《\(item.title)》默写（对 \(correctItems)/\(totalItems) 项），小芽能量 +\(allCorrect ? 3 : 2)"
                let msg = res.reward?.message ?? fallbackMsg
                lastRecitationSummary = ChineseRecitationResultSummary(
                    title: item.title,
                    mode: recitationMode,
                    totalItems: totalItems,
                    correctItems: correctItems,
                    missedTitle: missedTitle,
                    missedAuthor: missedAuthor,
                    missedIndices: res.missedIndices,
                    missedAnnotationIndices: missedAnnotationIndices,
                    rewardMessage: msg,
                    fertilizer: res.reward?.fertilizer ?? 0
                )
                recitationPhase = .done
                showBanner(msg)
                Task {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                }
                return
            } catch {
                guard scope == originalScope, originalId == recitationSessionId else { return }
                showBanner("背默尚未确认，答案已保留在当前页面，请重试提交")
                return
            }
        }

        // Offline / starter fallback: update local SRS state & award local growth energy
        let intervals = [1, 2, 4, 7, 15]
        if let idx = recitationItems.firstIndex(where: { $0.id == item.id }) {
            var updated = recitationItems[idx]
            let practicedToday = updated.lastReviewedDay == today.rawValue
            updated.reviewCount += 1
            updated.lastReviewedDay = today.rawValue
            if recitationMode != .listen {
                if allCorrect && !practicedToday {
                    let nextStage = updated.srsStage + 1
                    updated.srsStage = nextStage
                    if nextStage >= intervals.count {
                        updated.status = "mastered"
                        updated.nextReviewDay = nil
                    } else {
                        updated.status = "active"
                        updated.nextReviewDay = today.addingDays(intervals[nextStage]).rawValue
                    }
                } else if !allCorrect {
                    updated.srsStage = 0
                    updated.status = "active"
                    updated.nextReviewDay = today.addingDays(1).rawValue
                }
            }
            recitationItems[idx] = updated
        }
        completedRecitationTodayIds.insert(item.id)
        if allCorrect || recitationMode == .listen {
            dueRecitationIds.removeAll { $0 == item.id }
        }
        markFinalSprintRecitationCompletedIfMatched(title: item.title, day: today.rawValue)
        let energy = (allCorrect && recitationMode != .listen) ? 3 : 2
        let noteText = recitationMode == .listen
            ? "完成《\(item.title)》全文听读"
            : "完成《\(item.title)》默写（对 \(correctItems)/\(totalItems) 项）"
        if scope == nil {
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "recitation",
                minutes: 5,
                energy: energy,
                stars: allCorrect ? 1 : 0,
                note: noteText,
                eventId: "chinese-recitation-\(today.rawValue)-\(item.id)"
            )
        }
        let msg = "\(noteText)，小芽能量 +\(energy)"
        lastRecitationSummary = ChineseRecitationResultSummary(
            title: item.title,
            mode: recitationMode,
            totalItems: totalItems,
            correctItems: correctItems,
            missedTitle: missedTitle,
            missedAuthor: missedAuthor,
            missedIndices: missedIndices,
            missedAnnotationIndices: missedAnnotationIndices,
            rewardMessage: msg,
            fertilizer: 0
        )
        recitationPhase = .done
        showBanner(msg)
    }

    func moveToNextDueRecitation() {
        let currentId = selectedRecitationId
        if let nextFocused = todayFocusedRecitationIds.first(where: { $0 != currentId }) {
            selectRecitation(id: nextFocused)
            return
        }
        if let nextDue = dueRecitationIds.first(where: { $0 != currentId && !completedRecitationTodayIds.contains($0) }) {
            selectRecitation(id: nextDue)
            return
        }
        if let nextAny = recitationItems.first(where: { $0.id != currentId && !completedRecitationTodayIds.contains($0.id) }) {
            selectRecitation(id: nextAny.id)
            return
        }
        recitationMode = .listen
        recitationPhase = .study
    }

    static func starterRecitations(day: StudyDay) -> [ChineseRecitationItem] {
        [
            ChineseRecitationItem(
                id: "seed-rc-shanxing",
                title: "山行",
                author: "[唐] 杜牧",
                category: .poem,
                gradeTerm: "三年级上册",
                unitTag: "第二单元",
                lessonTag: "第4课 古诗三首",
                bodyLines: [
                    "远上寒山石径斜，",
                    "白云生处有人家。",
                    "停车坐爱枫林晚，",
                    "霜叶红于二月花。"
                ],
                clozeLines: [
                    "远上寒山____，",
                    "____有人家。",
                    "停车坐爱____，",
                    "霜叶____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "寒山", meaning: "深秋时节的山。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "石径", meaning: "石头小路。"),
                    ChineseRecitationAnnotation(term: "生处", meaning: "白云产生、缭绕的地方。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "坐", meaning: "因为。", isTextbook: true)
                ],
                translation: "沿着弯弯曲曲的石头小路登上深秋的寒山，在白云缭绕的地方有人家居住。停下马车是因为喜爱深秋枫林的晚景，经霜打过的枫叶比二月的春花还要红艳。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-baidicheng",
                title: "早发白帝城",
                author: "[唐] 李白",
                category: .poem,
                gradeTerm: "三年级上册",
                unitTag: "第六单元",
                lessonTag: "语文园地六",
                bodyLines: [
                    "朝辞白帝彩云间，",
                    "千里江陵一日还。",
                    "两岸猿声啼不住，",
                    "轻舟已过万重山。"
                ],
                clozeLines: [
                    "朝辞白帝____，",
                    "千里江陵____。",
                    "两岸猿声____，",
                    "轻舟已过____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "辞", meaning: "告别。"),
                    ChineseRecitationAnnotation(term: "还", meaning: "归来，返回。"),
                    ChineseRecitationAnnotation(term: "啼", meaning: "啼叫。")
                ],
                translation: "清晨告别高入彩云之间的白帝城，千里之外的江陵一天就能到达。两岸猿猴的啼叫声还在耳边不停地回响，轻快的小船已经驶过层层叠叠的万重高山。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-simaguang",
                title: "司马光",
                author: "《宋史·司马光传》",
                category: .classical,
                gradeTerm: "三年级上册",
                unitTag: "第八单元",
                lessonTag: "第24课 司马光",
                bodyLines: [
                    "群儿戏于庭，一儿登瓮，足跌没水中。",
                    "众皆弃去，光持石击瓮破之，水迸，儿得活。"
                ],
                clozeLines: [
                    "群儿戏于庭，____，足跌没水中。",
                    "众皆弃去，____，水迸，____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "庭", meaning: "庭院。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "瓮", meaning: "口小肚大的陶器。大口为缸，小口为瓮。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "皆", meaning: "全，都。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "迸", meaning: "涌出，喷出。", isTextbook: true)
                ],
                translation: "一群孩子在庭院中玩耍，一个小孩爬上水瓮，失足跌落水中被淹没。其他孩子都吓跑了，只有司马光拿起石头砸破水瓮，水喷涌而出，落水的小孩因此得救。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(1).rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-qiutian",
                title: "秋天的雨（第2自然段）",
                author: "陶金鸿",
                category: .passage,
                gradeTerm: "三上",
                unitTag: "第二单元",
                lessonTag: "第6课 秋天的雨",
                bodyLines: [
                    "秋天的雨，有一盒五彩缤纷的颜料。",
                    "你看，它把黄色给了银杏树，黄黄的叶子像一把把小扇子，扇哪扇哪，扇走了夏天的炎热。",
                    "它把红色给了枫树，红红的枫叶像一枚枚邮票，飘哇飘哇，邮来了秋天的凉爽。"
                ],
                clozeLines: [
                    "秋天的雨，有一盒____的颜料。",
                    "你看，它把黄色给了银杏树，黄黄的叶子像____，扇哪扇哪，扇走了____。",
                    "它把红色给了枫树，红红的枫叶像____，飘哇飘哇，邮来了____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "五彩缤纷", meaning: "形容色彩繁多而艳丽。")
                ],
                translation: "用比喻和拟人的手法，写出秋雨给银杏树、枫树带来的绚丽色彩与秋日凉爽。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(2).rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-mingyan3",
                title: "语文园地三·日积月累（名言）",
                author: "《论语》《墨子》《孟子》《荀子》",
                category: .proverb,
                gradeTerm: "三上",
                unitTag: "第三单元",
                lessonTag: "语文园地三",
                bodyLines: [
                    "不迁怒，不贰过。（《论语》）",
                    "爱人若爱其身。（《墨子》）",
                    "仁者爱人，有礼者敬人。（《孟子》）",
                    "与人善言，暖于布帛；伤人以言，深于矛戟。（《荀子》）"
                ],
                clozeLines: [
                    "不迁怒，____。（《论语》）",
                    "爱人若____。（《墨子》）",
                    "____，有礼者敬人。（《孟子》）",
                    "与人____，暖于布帛；____，深于矛戟。（《荀子》）"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "不迁怒，不贰过", meaning: "不把怒气发泄到别人身上，不重复犯同样的错误。")
                ],
                translation: "四句先秦经典仁爱与待人名言，教导我们不迁怒、不重犯错，以仁爱和礼貌对待他人、口出善言。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(3).rawValue
            )
        ]
    }

}
