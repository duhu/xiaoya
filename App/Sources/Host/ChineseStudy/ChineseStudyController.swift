import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

enum ChineseStudyScreen: Equatable {
    case home
    case dictation
    case handwriting
}

enum ChineseStudyDictationPhase: Equatable {
    case speak
    case grade
    case summary
}

struct ChineseStudyDictationItem: Identifiable, Equatable {
    var id: String { text }
    let text: String
    let pinyin: String
    let contextWord: String
    let poolWordId: String?
    let lessonId: String?
}

struct ChineseStudyDictationSummary: Equatable {
    let totalCount: Int
    let rightCount: Int
    let wrongWords: [String]
}

/// Pure-kid controller for the native Chinese Study overlay.
/// Strictly reuses OS foundations: `XiaoyaDatabase` (via `PlatformPairingClient`), `HanziStrokeDatabase`,
/// `XiaoyaVoicePlayer` / `XiaoyaOSKernel.synthesizeSpeech`, `HanziAudioCapture` / `XiaoyaOSKernel.transcribeSpeech`,
/// `NativeHomeworkController`, and `XiaoyaOSKernel.growth`.
@MainActor
final class ChineseStudyController: ObservableObject {
    @Published var screen: ChineseStudyScreen = .home
    @Published var snapshot: ChineseStudyLocalSnapshot
    @Published var scope: PlatformGrowthScope?

    // Dictation playback runtime
    @Published var dictationPhase: ChineseStudyDictationPhase = .speak
    @Published var dictationQueue: [ChineseStudyDictationItem] = []
    @Published var currentIndex: Int = 0
    @Published var isWordMasked: Bool = true
    @Published var isAutoPlaying: Bool = false
    @Published var pauseCountdownSeconds: Int = 0
    @Published var wrongSelections: Set<String> = []
    @Published var lastDictationSummary: ChineseStudyDictationSummary?

    // Handwriting 3-step wizard runtime
    @Published var handwritingStep: Int = 1 // 1...4
    @Published var expandedDimension: HandwritingDimension? = nil
    @Published var dimChecks: [HandwritingDimension: [Bool]] = [
        .grid: [true, true, true, false],
        .spacing: [true, true, true, false],
        .structure: [false, true, false, true],
        .mainStroke: [true, true, true, false],
        .neatness: [true, true, true, true]
    ]

    // Shared UI sheets & voice input
    @Published var inspectingStrokeWord: String? = nil
    @Published var showWorksheetPrintSheet: Bool = false
    @Published var isRecordingVoiceNote: Bool = false
    @Published var activeVoiceTarget: String? = nil
    @Published var statusBanner: String? = nil

    private let pairing: PlatformPairingClient
    private weak var homework: NativeHomeworkController?
    private var peekTask: Task<Void, Never>?
    private var autoPlayTimerTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var voiceCapture: HanziAudioCapture?
    private var audioLockToken: UUID?
    private var voiceTargetCompletion: ((String) -> Void)?
    private var voiceSessionId: UUID?
    private var speechGeneration: Int = 0
    private var lastKnownVoiceId: String = "dabing_default"

    init(pairing: PlatformPairingClient, homework: NativeHomeworkController? = nil) {
        self.pairing = pairing
        self.homework = homework
        let today = Self.localToday()
        self.snapshot = Self.starterSnapshot(day: today)
    }

    func attachHomework(_ homework: NativeHomeworkController) {
        self.homework = homework
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        scope = newScope
        Task { await loadAndRefresh() }
    }

    func loadAndRefresh() async {
        let today = Self.localToday()
        let expectedScope = scope
        let ownerKey = expectedScope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        if let cached = try? await pairing.loadChineseStudySnapshot(ownerKey: ownerKey) {
            guard scope == expectedScope else { return }
            snapshot = Self.rolloverToTodayIfNeeded(cached, today: today)
        } else if expectedScope == nil {
            guard scope == expectedScope else { return }
            snapshot = Self.starterSnapshot(day: today)
            try? await pairing.saveChineseStudySnapshot(snapshot, ownerKey: ownerKey)
        } else {
            // Paired family with empty local cache: show clean empty day instead of persisting fake seed-* IDs.
            guard scope == expectedScope else { return }
            snapshot = Self.emptySnapshot(day: today)
        }

        if let activeScope = expectedScope {
            // Drain pending offline actions first so remote refresh never clobbers unsynced kid progress.
            _ = await pairing.syncPendingChineseStudy()
            guard scope == expectedScope else { return }
            if let remote = try? await pairing.fetchChineseStudyToday(day: today, scope: activeScope) {
                guard scope == expectedScope else { return }
                snapshot = Self.rolloverToTodayIfNeeded(remote, today: today)
            }
        }
    }

    private static func emptySnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
        ChineseStudyLocalSnapshot(day: day)
    }

    // MARK: - Derived Kid-Friendly State

    var todayDictationItems: [ChineseStudyDictationItem] {
        let prompts = EbbinghausScheduler.buildTodayDictationQueue(
            lessons: snapshot.lessons,
            words: snapshot.words,
            today: snapshot.day,
            rules: snapshot.rules
        )
        let wordByText = Dictionary(snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return prompts.map { prompt in
            let pool = wordByText[prompt.text]
            let py = (pool?.pinyin.isEmpty == false) ? pool!.pinyin : Self.lookupPinyin(for: prompt.text)
            let ctx: String = {
                if let c = pool?.contextWord, !c.isEmpty { return c }
                if let lid = prompt.lessonId, let l = lessonById[lid] { return l.title }
                return Self.lookupContextWord(for: prompt.text)
            }()
            return ChineseStudyDictationItem(
                text: prompt.text,
                pinyin: py,
                contextWord: ctx,
                poolWordId: prompt.poolWordId,
                lessonId: prompt.lessonId
            )
        }
    }

    var todayCheckinLessonTitles: [String] {
        snapshot.lessons
            .filter { $0.scheduledDay == snapshot.day && $0.mode == .checkinOnly && $0.status == .pending }
            .map { $0.title.split(separator: " ").first.map(String.init) ?? $0.title }
    }

    var activeYesterdayFix: ChineseStudyYesterdayFixState? {
        snapshot.yesterdayFix
    }

    var totalHomeTasks: Int {
        activeYesterdayFix != nil ? 3 : 2
    }

    var completedHomeTasks: Int {
        var count = 0
        if let fix = activeYesterdayFix, fix.practicedToday { count += 1 }
        if snapshot.todaySession.submitted { count += 1 }
        if snapshot.todayHandwriting.selfSubmitted { count += 1 }
        return count
    }

    var currentDictationItem: ChineseStudyDictationItem? {
        guard dictationQueue.indices.contains(currentIndex) else { return nil }
        return dictationQueue[currentIndex]
    }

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
            showBanner("真棒！「\(fix.fixChar.char)」练完啦，小芽能量 +1 🌱")
        }
        persistSnapshot()
    }

    // MARK: - Task 2: Paper-Pencil Dictation

    func startDictation() {
        stopDictationPlayback()
        dictationQueue = todayDictationItems
        currentIndex = 0
        isWordMasked = true
        wrongSelections = []
        dictationPhase = .speak
        screen = .dictation
    }

    func setAdvanceMode(_ mode: DictationAdvanceMode) {
        stopDictationPlayback()
        snapshot.rules.dictationAdvanceMode = mode
        persistSnapshot()
    }

    func speakCurrentWord(autoAdvanceAfter: Bool) {
        guard let item = currentDictationItem else { return }
        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = 0

        let spokenText: String
        if snapshot.rules.playbackContext && !item.contextWord.isEmpty {
            spokenText = "第 \(currentIndex + 1) 个，\(item.text)。\(item.contextWord)。\(item.text)"
        } else {
            let repeats = Array(repeating: item.text, count: max(1, snapshot.rules.playbackRepeats)).joined(separator: "，")
            spokenText = "第 \(currentIndex + 1) 个，\(repeats)"
        }

        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            let onSpeechComplete: @MainActor () -> Void = { [weak self] in
                guard let self, self.speechGeneration == gen else { return }
                if autoAdvanceAfter && self.isAutoPlaying && self.snapshot.rules.dictationAdvanceMode == .auto {
                    self.startDynamicPauseCountdown(for: item.text)
                }
            }

            if XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: spokenText, voiceId: self.lastKnownVoiceId) {
                    XiaoyaVoicePlayer.shared.playAudioData(cached, bypassFocusMute: true, onFinish: onSpeechComplete)
                    return
                }
                do {
                    let req = PlatformSpeechTTSRequest(text: spokenText, voiceProfile: "dabing_default", format: "mp3")
                    let tts = try await XiaoyaOSKernel.shared.synthesizeSpeech(req)
                    guard !Task.isCancelled, self.speechGeneration == gen else { return }
                    let resolvedVoiceId = tts.voiceId ?? "dabing_default"
                    self.lastKnownVoiceId = resolvedVoiceId
                    XiaoyaVoicePlayer.shared.storeCachedAudio(tts.audioData, text: spokenText, voiceId: resolvedVoiceId, mimeType: tts.mimeType)
                    XiaoyaVoicePlayer.shared.playAudioData(tts.audioData, bypassFocusMute: true, onFinish: onSpeechComplete)
                    return
                } catch {
                    // Gracefully fall back to system Chinese voice when offline or platform TTS unavailable
                }
            }
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            XiaoyaVoicePlayer.shared.speakSystemFallback(spokenText, bypassFocusMute: true, onFinish: onSpeechComplete)
        }
    }

    func togglePlayOrSpeakCurrent() {
        if snapshot.rules.dictationAdvanceMode == .manual {
            speakCurrentWord(autoAdvanceAfter: false)
        } else if isAutoPlaying {
            stopDictationPlayback()
        } else {
            isAutoPlaying = true
            speakCurrentWord(autoAdvanceAfter: true)
        }
    }

    func moveToPreviousWord() {
        stopDictationPlayback()
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        isWordMasked = true
    }

    func moveToNextWord() {
        stopDictationPlayback()
        if currentIndex < dictationQueue.count - 1 {
            currentIndex += 1
            isWordMasked = true
            if snapshot.rules.dictationAdvanceMode == .manual {
                speakCurrentWord(autoAdvanceAfter: false)
            }
        } else {
            dictationPhase = .grade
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
        isAutoPlaying = false
        pauseCountdownSeconds = 0
        speakTask?.cancel()
        speakTask = nil
        autoPlayTimerTask?.cancel()
        autoPlayTimerTask = nil
        peekTask?.cancel()
        peekTask = nil
        XiaoyaVoicePlayer.shared.stop()
    }

    private func startDynamicPauseCountdown(for wordText: String) {
        autoPlayTimerTask?.cancel()
        let totalSeconds = EbbinghausScheduler.dynamicPauseSeconds(for: wordText, rules: snapshot.rules)
        pauseCountdownSeconds = totalSeconds
        autoPlayTimerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.pauseCountdownSeconds > 0 && !Task.isCancelled && self.isAutoPlaying {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, self.isAutoPlaying else { return }
                self.pauseCountdownSeconds -= 1
            }
            guard !Task.isCancelled, self.isAutoPlaying else { return }
            if self.currentIndex < self.dictationQueue.count - 1 {
                self.currentIndex += 1
                self.isWordMasked = true
                self.speakCurrentWord(autoAdvanceAfter: true)
            } else {
                self.stopDictationPlayback()
                self.showBanner("全部读完啦！点「去对答案」看看写得怎么样")
            }
        }
    }

    func toggleWrongSelection(for text: String) {
        if wrongSelections.contains(text) {
            wrongSelections.remove(text)
        } else {
            wrongSelections.insert(text)
        }
    }

    func submitDictationGrading() {
        stopDictationPlayback()
        guard !dictationQueue.isEmpty else { return }
        let attempts = dictationQueue.map {
            DictationAttemptInput(text: $0.text, isWrong: wrongSelections.contains($0.text), lessonId: $0.lessonId)
        }
        // Generate a fresh sessionId when re-running dictation ("再听一遍") so the backend records the new attempt.
        let sessionId: String
        if snapshot.todaySession.submitted {
            sessionId = "sess-\(snapshot.day.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        } else {
            sessionId = snapshot.todaySession.sessionId
        }
        let outcome = EbbinghausScheduler.applyDictationResults(
            words: snapshot.words,
            attempts: attempts,
            today: snapshot.day,
            sessionId: sessionId,
            rules: snapshot.rules
        )
        snapshot.words = outcome.updatedWords
        snapshot.todaySession = ChineseStudyTodaySessionState(
            sessionId: sessionId,
            day: snapshot.day,
            submitted: true,
            items: outcome.sessionItems
        )

        var completedLessonIds: [String] = []
        for idx in snapshot.lessons.indices {
            if snapshot.lessons[idx].scheduledDay == snapshot.day
                && snapshot.lessons[idx].mode == .wordList
                && snapshot.lessons[idx].status == .pending {
                snapshot.lessons[idx].status = .completed
                completedLessonIds.append(snapshot.lessons[idx].id)
            }
        }

        let wrongWords = attempts.filter(\.isWrong).map(\.text)
        lastDictationSummary = ChineseStudyDictationSummary(
            totalCount: attempts.count,
            rightCount: attempts.count - wrongWords.count,
            wrongWords: wrongWords
        )
        dictationPhase = .summary

        if scope == nil {
            let energy = max(1, (attempts.count - wrongWords.count) / 2)
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "dictation_complete",
                minutes: 8,
                energy: energy,
                stars: 1,
                note: "今日听写 \(attempts.count) 词，对 \(attempts.count - wrongWords.count) 词",
                eventId: "chinese-dictation-\(snapshot.day.rawValue)"
            )
            completeLinkedHomeworkIfPresent(id: "dictation-plan-\(snapshot.day.rawValue)")
        } else {
            let payload = ChineseStudyDictationSessionPayload(
                sessionId: sessionId,
                day: snapshot.day,
                lessonIds: completedLessonIds.filter { !$0.hasPrefix("seed-") },
                attempts: attempts.map {
                    ChineseStudyDictationAttemptPayload(
                        text: $0.text,
                        isWrong: $0.isWrong,
                        lessonId: ($0.lessonId?.hasPrefix("seed-") == true) ? nil : $0.lessonId
                    )
                }
            )
            enqueueOutbox(eventId: "dict-\(sessionId)", kind: .submitDictationSession, encodable: payload)
        }
        persistSnapshot()
    }

    // MARK: - Task 3: Handwriting 25-Point Self-Check

    func startHandwritingCheck() {
        stopDictationPlayback()
        handwritingStep = snapshot.todayHandwriting.selfSubmitted ? 4 : 1
        screen = .handwriting
    }

    func toggleHomeworkType(_ tag: HomeworkTypeTag) {
        var types = snapshot.todayHandwriting.homeworkTypes
        if let idx = types.firstIndex(of: tag) {
            if types.count > 1 { types.remove(at: idx) }
        } else {
            types.append(tag)
        }
        snapshot.todayHandwriting.homeworkTypes = types
        persistSnapshot()
    }

    func setSelfScore(_ value: Int, for dim: HandwritingDimension) {
        switch dim {
        case .grid: snapshot.todayHandwriting.selfScores.grid = min(5, max(1, value))
        case .spacing: snapshot.todayHandwriting.selfScores.spacing = min(5, max(1, value))
        case .structure: snapshot.todayHandwriting.selfScores.structure = min(5, max(1, value))
        case .mainStroke: snapshot.todayHandwriting.selfScores.mainStroke = min(5, max(1, value))
        case .neatness: snapshot.todayHandwriting.selfScores.neatness = min(5, max(1, value))
        }
        persistSnapshot()
    }

    func addBestCharSlotIfAllowed() {
        guard snapshot.todayHandwriting.bestChars.count < 3 else { return }
        snapshot.todayHandwriting.bestChars.append(ChineseStudyBestChar(char: "", tag: "占格稳"))
        persistSnapshot()
    }

    func submitHandwritingSelfCheck() {
        snapshot.todayHandwriting.selfSubmitted = true
        handwritingStep = 4

        let draft = snapshot.todayHandwriting
        let record = HandwritingCheckRecord(
            id: draft.checkId,
            checkDay: snapshot.day,
            homeworkTypes: draft.homeworkTypes,
            selfScores: draft.selfScores,
            parentScores: nil,
            kidFixChar: draft.kidFixChar,
            parentFixChar: nil
        )
        if let idx = snapshot.history.firstIndex(where: { $0.id == draft.checkId }) {
            snapshot.history[idx] = record
        } else {
            snapshot.history.append(record)
        }

        if scope == nil {
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "handwriting_self_check",
                minutes: 5,
                energy: 2,
                stars: 1,
                note: "写字五项自检 \(draft.selfScores.total)/25 分",
                eventId: "chinese-handwriting-\(snapshot.day.rawValue)"
            )
            completeLinkedHomeworkIfPresent(id: "handwriting-check-\(snapshot.day.rawValue)")
        } else {
            let payload = ChineseStudyHandwritingCheckPayload(
                checkId: draft.checkId,
                day: snapshot.day,
                homeworkTypes: draft.homeworkTypes,
                selfScores: draft.selfScores,
                bestChars: draft.bestChars,
                kidFixChar: draft.kidFixChar
            )
            enqueueOutbox(eventId: "hw-\(draft.checkId)-\(UUID().uuidString.prefix(8).lowercased())", kind: .submitHandwritingCheck, encodable: payload)
        }
        persistSnapshot()
        showBanner("交卷啦！已发给爸爸妈妈的小芽后台 ✨")
    }

    // MARK: - Reused OS Voice Input (ASR via XiaoyaAudioCaptureCoordinator + HanziAudioCapture + XiaoyaOSKernel)

    func toggleVoiceNote(targetId: String, onTranscript: @escaping (String) -> Void) {
        if isRecordingVoiceNote {
            stopVoiceNoteCapture()
            return
        }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .chineseStudy) else {
            showBanner("麦克风正被占用，稍等一下再说哦")
            return
        }
        audioLockToken = lockToken
        let currentSessionId = UUID()
        voiceSessionId = currentSessionId
        activeVoiceTarget = targetId
        voiceTargetCompletion = onTranscript
        XiaoyaVoicePlayer.shared.stop()

        Task { @MainActor [weak self] in
            guard let self, self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.cleanupVoiceLock()
                    self.showBanner("请先在系统设置允许小芽使用麦克风")
                    return
                }
            } else if status != .authorized {
                self.cleanupVoiceLock()
                self.showBanner("请先在系统设置允许小芽使用麦克风")
                return
            }
            do {
                let capture = try HanziAudioCapture()
                self.voiceCapture = capture
                self.isRecordingVoiceNote = true
                try capture.start(onLevel: { _ in }) { [weak self] result in
                    self?.handleVoiceCaptureFinished(result, sessionId: currentSessionId)
                }
            } catch {
                self.cleanupVoiceLock()
                self.showBanner("暂时无法开启麦克风，请直接点选快捷句")
            }
        }
    }

    private nonisolated static func requestMicAccessNonisolated() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func stopVoiceNoteCapture() {
        voiceCapture?.stop()
    }

    private func handleVoiceCaptureFinished(_ result: Result<Data, HanziAudioCapture.Failure>, sessionId: UUID) {
        guard voiceSessionId == sessionId else { return }
        isRecordingVoiceNote = false
        voiceCapture = nil
        let completion = voiceTargetCompletion
        cleanupVoiceLock()
        guard case let .success(wavData) = result, wavData.count > 4000 else {
            showBanner("没有听清，再点一次说慢一点吧")
            return
        }
        Task { @MainActor [weak self] in
            do {
                let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                let text = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    completion?(text)
                    self?.showBanner("已转写填入：「\(text)」")
                } else {
                    self?.showBanner("没有听清，再试一次或点选快捷句")
                }
            } catch {
                self?.showBanner("语音转写暂不可用，可直接点选快捷句或键盘输入")
            }
        }
    }

    private func cleanupVoiceLock() {
        voiceSessionId = nil
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
        activeVoiceTarget = nil
        voiceTargetCompletion = nil
        isRecordingVoiceNote = false
    }

    func cleanupOnClose() {
        stopDictationPlayback()
        voiceSessionId = nil
        if let capture = voiceCapture {
            voiceCapture = nil
            capture.stop()
        }
        cleanupVoiceLock()
    }

    // MARK: - Helpers (Persistence, Homework Sync, Offline Hanzi Lookup)

    func persistSnapshot() {
        let copy = snapshot
        let ownerKey = scope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        Task {
            try? await pairing.saveChineseStudySnapshot(copy, ownerKey: ownerKey)
        }
    }

    private func enqueueOutbox<T: Encodable>(eventId: String, kind: ChineseStudyOutboxKind, encodable: T) {
        guard let data = try? JSONEncoder().encode(encodable) else { return }
        let ownerKey = scope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        let item = ChineseStudyOutboxItem(eventId: eventId, kind: kind, payload: data)
        Task {
            try? await pairing.enqueueChineseStudyAction(item, ownerKey: ownerKey)
            if await pairing.syncPendingChineseStudy() {
                await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                await homework?.refresh()
            }
        }
    }

    private func completeLinkedHomeworkIfPresent(id: String) {
        guard let homework else { return }
        if homework.items.contains(where: { $0.id == id && $0.status == .pending }) {
            homework.scheduleComplete(id: id) { _ in }
        }
        Task { await homework.refresh() }
    }

    func showBanner(_ text: String) {
        statusBanner = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            if self?.statusBanner == text { self?.statusBanner = nil }
        }
    }

    static func localToday() -> StudyDay {
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return StudyDay(year: comps.year ?? 2026, month: comps.month ?? 12, day: comps.day ?? 9)
    }

    static func lookupPinyin(for word: String) -> String {
        let parts = word.map { ch -> String in
            let s = String(ch)
            return HanziStrokeDatabase.shared.getPinyins(s).first ?? ""
        }.filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    static func lookupContextWord(for word: String) -> String {
        guard let first = word.first else { return word }
        let s = String(first)
        let py = HanziStrokeDatabase.shared.getPinyins(s).first ?? ""
        return HanziStrokeDatabase.shared.relatedWords(character: s, pinyin: py, limit: 2).first ?? word
    }

    private static func rolloverToTodayIfNeeded(_ saved: ChineseStudyLocalSnapshot, today: StudyDay) -> ChineseStudyLocalSnapshot {
        guard saved.day != today else { return saved }
        var next = saved
        next.day = today
        next.todaySession = ChineseStudyTodaySessionState(day: today)
        next.todayHandwriting = ChineseStudyHandwritingDraftState(checkDay: today)
        let practiced = Set(saved.practicedFixRecordIds)
        if let resolved = HandwritingScoringEngine.resolveYesterdayFix(
            historyBeforeToday: saved.history.filter { $0.checkDay < today },
            practicedRecordIds: practiced
        ) {
            next.yesterdayFix = ChineseStudyYesterdayFixState(recordId: resolved.recordId, fixChar: resolved.fixChar, practicedToday: false)
        } else {
            next.yesterdayFix = nil
        }
        return next
    }

    private static func starterSnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
        let starterFix = HandwritingFixChar(
            char: "橘",
            issueDimension: .structure,
            howToFix: "木字旁写瘦一点（占左 1/3），最后一竖压竖中线",
            practiceCount: 3,
            tomorrowRule: "木字旁收窄到 1/3，最后一竖压中线"
        )
        let words: [DictationWord] = [
            DictationWord(id: "seed-1", text: "暴风雨", pinyin: "bào fēng yǔ", contextWord: "暴风雨来了", tip: "底是氺不是水", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 2),
            DictationWord(id: "seed-2", text: "蜡烛", pinyin: "là zhú", contextWord: "点亮一根小蜡烛", tip: "虫字旁，别写成月", sources: [.dictationError], status: .active, srsStage: 1, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-3", text: "蝴蝶", coreChar: "蝶", pinyin: "hú dié", contextWord: "五彩的蝴蝶", tip: "右边世别少一竖", sources: [.hanziLookup], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-4", text: "奶酪", pinyin: "nǎi lào", contextWord: "一块大奶酪", tip: "酉里有一短横别漏", sources: [.lessonImport, .dictationError], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-5", text: "温暖", pinyin: "wēn nuǎn", contextWord: "温暖的阳光", tip: "爰中间是短横", sources: [.homeworkPinyin], status: .active, srsStage: 1, nextReviewDay: day, wrongCount: 1)
        ]
        let lessons: [DictationLesson] = [
            DictationLesson(
                id: "seed-l11",
                lessonNo: 11,
                title: "第11课 一块奶酪",
                scheduledDay: day,
                mode: .wordList,
                sourceBook: "作业帮三上",
                words: [
                    LessonWordEntry(text: "奶酪"),
                    LessonWordEntry(text: "宣布"),
                    LessonWordEntry(text: "诱人"),
                    LessonWordEntry(text: "犹豫", isSupplement: true)
                ]
            ),
            DictationLesson(
                id: "seed-l12",
                lessonNo: 12,
                title: "第12课 总也倒不了的老屋",
                scheduledDay: day,
                mode: .checkinOnly,
                sourceBook: "家长报词"
            )
        ]
        return ChineseStudyLocalSnapshot(
            day: day,
            words: words,
            lessons: lessons,
            yesterdayFix: ChineseStudyYesterdayFixState(recordId: "seed-prev-fix", fixChar: starterFix, practicedToday: false)
        )
    }
}
