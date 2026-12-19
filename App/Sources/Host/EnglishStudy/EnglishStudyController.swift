import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

enum EnglishStudyScreen: String, Equatable {
    case today
    case cards
    case dictation
    case quickQuiz
}

enum EnglishDictationPhase: Equatable {
    case setup
    case writing
    case checking
    case completed
}

enum EnglishQuickQuizMode: String, CaseIterable, Equatable {
    case enToZh = "quick_zh"
    case zhAudioToEn = "quick_en"

    var title: String {
        switch self {
        case .enToZh: return "看英选义"
        case .zhAudioToEn: return "听音选词"
        }
    }

    var subtitle: String {
        switch self {
        case .enToZh: return "英文 → 三选一中文"
        case .zhAudioToEn: return "中文 + 美音 → 三选一英文"
        }
    }
}

struct EnglishDictationSummary: Equatable {
    let total: Int
    let correct: Int
    let wrong: Int
    let newlyMastered: Int
    let wrongWords: [EnglishWordItem]
}

@MainActor
final class EnglishStudyController: NSObject, ObservableObject, XiaoyaWindowLifecycleDelegate {
    private let pairing: PlatformPairingClient
    private var scope: PlatformGrowthScope?
    private var audioPlayer: AVAudioPlayer?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var splitTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var lastAdvanceTime: Date = .distantPast
    private var dictationStartedAt: Date = Date()
    private var imageLoadingURLs: Set<String> = []

    @Published var screen: EnglishStudyScreen = .today
    @Published var isLoading: Bool = false
    @Published var statusBanner: String? = nil
    @Published var snapshot: EnglishTodaySnapshot? = nil
    @Published var words: [EnglishWordItem] = []
    @Published var selectedWordId: String? = nil
    @Published var activeSyllableIndex: Int? = nil
    @Published var isSpeaking: Bool = false
    @Published var wordImages: [String: NSImage] = [:]

    // Lookup
    @Published var lookupQuery: String = ""
    @Published var isLookingUp: Bool = false
    @Published var lookupResult: EnglishLookupResponse? = nil

    // Dictation
    @Published var dictationPhase: EnglishDictationPhase = .setup
    @Published var dictationPromptMode: String = "zh"
    @Published var dictationSession: EnglishSession? = nil
    @Published var dictationQueue: [EnglishWordItem] = []
    @Published var dictationIndex: Int = 0
    @Published var dictationSkippedIds: Set<String> = []
    @Published var dictationResults: [String: String] = [:] // wordId -> "correct" | "wrong"
    @Published var dictationSummary: EnglishDictationSummary? = nil
    @Published var isSubmittingDictation: Bool = false

    // Quick Quiz
    @Published var quickMode: EnglishQuickQuizMode = .enToZh
    @Published var quickSession: EnglishSession? = nil
    @Published var quickQuestions: [EnglishQuizQuestion] = []
    @Published var quickIndex: Int = 0
    @Published var quickSelectedOptionId: String? = nil
    @Published var quickScore: Int = 0
    @Published var quickAnswers: [EnglishSessionSubmitItem] = []
    @Published var quickDone: Bool = false
    @Published var isLoadingQuiz: Bool = false

    init(pairing: PlatformPairingClient) {
        self.pairing = pairing
        super.init()
    }

    var counts: EnglishTodayCounts {
        snapshot?.counts ?? .empty
    }

    var settings: EnglishSettings {
        snapshot?.settings ?? .defaultValue
    }

    var selectedWord: EnglishWordItem? {
        if let id = selectedWordId, let hit = words.first(where: { $0.id == id }) {
            return hit
        }
        return words.first
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        scope = newScope
        snapshot = nil
        words = []
        wordImages = [:]
        lookupResult = nil
    }

    func refreshAll() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let today = try await pairing.fetchEnglishToday()
            let allWords = try await pairing.fetchEnglishWords()
            snapshot = today
            words = allWords
            dictationPromptMode = today.settings.defaultPromptMode
            if selectedWordId == nil || !allWords.contains(where: { $0.id == selectedWordId }) {
                selectedWordId = allWords.first?.id
            }
            if let curr = selectedWord {
                loadImageIfNeeded(for: curr)
            }
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    func showBanner(_ message: String) {
        statusBanner = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if self?.statusBanner == message {
                self?.statusBanner = nil
            }
        }
    }

    // MARK: - Word Cards & Images

    func selectWord(_ word: EnglishWordItem) {
        stopSpeech()
        selectedWordId = word.id
        loadImageIfNeeded(for: word)
    }

    func stepWord(offset: Int) {
        guard !words.isEmpty else { return }
        let idx = words.firstIndex(where: { $0.id == selectedWord?.id }) ?? 0
        let next = (idx + offset + words.count) % words.count
        selectWord(words[next])
    }

    func loadImageIfNeeded(for word: EnglishWordItem) {
        let urlPath = word.imageUrl
        guard !urlPath.isEmpty, wordImages[urlPath] == nil, !imageLoadingURLs.contains(urlPath) else { return }
        imageLoadingURLs.insert(urlPath)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.imageLoadingURLs.remove(urlPath) }
            do {
                let data = try await self.pairing.fetchEnglishAssetData(assetUrlPath: urlPath)
                if let image = NSImage(data: data) {
                    self.wordImages[urlPath] = image
                }
            } catch {
                // Keep graceful vector placeholder on transient fetch errors.
            }
        }
    }

    func toggleSkim(for word: EnglishWordItem) async {
        do {
            let updated = try await pairing.setEnglishWordSkimmed(wordId: word.id, skimmed: !word.familiarSkimmed)
            if let idx = words.firstIndex(where: { $0.id == updated.id }) {
                words[idx] = updated
            }
            showBanner(updated.familiarSkimmed ? "已标认读跳过（仍须纸上默写验证）" : "已取消认读跳过")
        } catch {
            showBanner("操作失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Lookup

    func performLookup(_ overrideQuery: String? = nil) async {
        let raw = (overrideQuery ?? lookupQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        lookupQuery = raw
        isLookingUp = true
        defer { isLookingUp = false }
        do {
            let res = try await pairing.lookupEnglishWord(raw)
            lookupResult = res
            loadImageIfNeeded(for: res.word)
            if res.isNew && res.saved {
                if !words.contains(where: { $0.id == res.word.id }) {
                    words.insert(res.word, at: 0)
                }
                showBanner("已查词并自动入库「\(res.word.word)」")
                Task { await refreshAll() }
            }
        } catch {
            showBanner("查词失败：\(error.localizedDescription)")
        }
    }

    func openLookupInCards() {
        guard let item = lookupResult?.word else { return }
        if !words.contains(where: { $0.id == item.id }) {
            words.insert(item, at: 0)
        }
        selectWord(item)
        screen = .cards
    }

    // MARK: - Speech (Qwen3-TTS english_us + AVSpeechSynthesizer en-US fallback)

    func stopSpeech() {
        splitTask?.cancel()
        splitTask = nil
        speakTask?.cancel()
        speakTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        activeSyllableIndex = nil
        isSpeaking = false
    }

    func speakWord(_ text: String, rate: Double? = nil) {
        stopSpeech()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSpeaking = true
        let targetSpeed = min(1.3, max(0.7, rate ?? settings.ttsRate))
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheRole = String(format: "english_us_%.2f", targetSpeed)
        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: cacheRole, modelRevision: modelRev)
                let audioData: Data
                let playbackSpeed: Float
                if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: cleaned, voiceId: cacheScope) {
                    audioData = cached
                    let resolvedSpeed = XiaoyaVoicePlayer.shared.resolvedPlaybackSpeed(forRole: cacheRole, modelRevision: modelRev)
                    playbackSpeed = abs(resolvedSpeed - 1.0) > 0.01 ? resolvedSpeed : Float(targetSpeed)
                } else {
                    let tts = try await self.pairing.synthesizeEnglishSpeech(text: cleaned, speed: targetSpeed)
                    guard !Task.isCancelled else { return }
                    let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
                        tts.voiceId,
                        playbackSpeed: tts.playbackSpeed,
                        forRole: cacheRole,
                        modelRevision: modelRev
                    )
                    XiaoyaVoicePlayer.shared.storeCachedAudio(
                        tts.audioData,
                        text: cleaned,
                        voiceId: resolvedScope,
                        mimeType: tts.mimeType
                    )
                    audioData = tts.audioData
                    playbackSpeed = tts.playbackSpeed
                }
                guard !Task.isCancelled else { return }
                let clampedRate = min(1.3, max(0.7, playbackSpeed))
                let player = try AVAudioPlayer(data: audioData)
                if abs(clampedRate - 1.0) > 0.01 {
                    player.enableRate = true
                    player.rate = clampedRate
                }
                player.prepareToPlay()
                player.play()
                self.audioPlayer = player
                let waitSec = max(0.45, (player.duration / Double(clampedRate)) + 0.15)
                try? await Task.sleep(for: .seconds(waitSec))
                if self.audioPlayer === player {
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[EnglishStudy] Cloud TTS failed, falling back to en-US system voice: %@", error.localizedDescription)
                self.speakOffline(cleaned, rate: Float(min(0.55, max(0.32, targetSpeed * 0.52))))
            }
        }
    }

    func speakSyllables(for word: EnglishWordItem) {
        stopSpeech()
        let chunks = word.displayChunks
        isSpeaking = true
        splitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for (idx, chunk) in chunks.enumerated() {
                if Task.isCancelled { break }
                self.activeSyllableIndex = idx
                self.speakOffline(chunk, rate: 0.36)
                try? await Task.sleep(for: .milliseconds(620))
            }
            if !Task.isCancelled {
                self.activeSyllableIndex = nil
                self.speakWord(word.word, rate: self.settings.ttsRate)
            }
        }
    }

    private static let roboticEnglishVoiceNames: Set<String> = [
        "eddy", "flo", "grandma", "grandpa", "reed", "rocko", "sandy", "shelley",
        "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
        "good news", "jester", "junior", "kathy", "organ", "superstar",
        "trinoids", "whisper", "wobble", "zarvox", "ralph", "fred", "bruce",
    ]

    private static let preferredEnglishNames: [String] = [
        "samantha", "ava", "zoe", "allison", "nicky", "alex",
    ]

    private static func isRoboticSystemVoice(_ voice: AVSpeechSynthesisVoice) -> Bool {
        let idLower = voice.identifier.lowercased()
        if idLower.contains("eloquence") || idLower.contains("speech.synthesis.voice") {
            return true
        }
        let nameLower = voice.name.lowercased()
        if roboticEnglishVoiceNames.contains(nameLower) {
            return true
        }
        let nameHead = nameLower.split(separator: " ").first.map(String.init) ?? ""
        return roboticEnglishVoiceNames.contains(nameHead)
    }

    private static func preferredEnglishUSVoice() -> AVSpeechSynthesisVoice? {
        let allUS = AVSpeechSynthesisVoice.speechVoices().filter {
            let lang = $0.language.lowercased()
            return lang == "en-us" || lang == "en_us"
        }
        let natural = allUS.filter { !isRoboticSystemVoice($0) }
        let candidates = natural.isEmpty ? allUS : natural
        if let siriPremium = candidates.first(where: { $0.identifier.lowercased().contains("siri") && $0.quality == .premium }) {
            return siriPremium
        }
        if let premium = candidates.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let siri = candidates.first(where: { $0.identifier.lowercased().contains("siri") }) {
            return siri
        }
        if let enhanced = candidates.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        for preferred in preferredEnglishNames {
            if let hit = candidates.first(where: { $0.name.lowercased().contains(preferred) }) {
                return hit
            }
        }
        return candidates.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    private func speakOffline(_ text: String, rate: Float) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.preferredEnglishUSVoice()
        utterance.rate = rate
        speechSynthesizer.speak(utterance)
        Task { @MainActor [weak self] in
            let ms = max(550, text.count * 120 + 300)
            try? await Task.sleep(for: .milliseconds(ms))
            if self?.audioPlayer == nil && self?.speechSynthesizer.isSpeaking == false && self?.activeSyllableIndex == nil {
                self?.isSpeaking = false
            }
        }
    }

    // MARK: - Paper Dictation

    func startDictation(kind: String = "dictation_daily", planId: String? = nil, reviewPlanId: String? = nil) async {
        stopSpeech()
        do {
            let res = try await pairing.createEnglishSession(
                kind: kind,
                planId: planId,
                reviewPlanId: reviewPlanId,
                promptMode: dictationPromptMode
            )
            dictationSession = res.session
            dictationQueue = res.words
            dictationIndex = 0
            dictationSkippedIds = []
            dictationResults = [:]
            dictationSummary = nil
            dictationStartedAt = Date()
            dictationPhase = .writing
            screen = .dictation
            if dictationPromptMode == "en", let first = res.words.first {
                speakWord(first.word)
            }
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    func advanceDictation(markSkipped: Bool) {
        guard dictationPhase == .writing, !dictationQueue.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAdvanceTime) >= 0.35 else { return }
        lastAdvanceTime = now

        let curr = dictationQueue[dictationIndex]
        if markSkipped {
            dictationSkippedIds.insert(curr.id)
            dictationResults[curr.id] = "wrong"
        }
        if dictationIndex < dictationQueue.count - 1 {
            dictationIndex += 1
            if dictationPromptMode == "en" {
                speakWord(dictationQueue[dictationIndex].word)
            }
        } else {
            enterDictationCheck()
        }
    }

    func enterDictationCheck() {
        stopSpeech()
        for word in dictationQueue {
            if dictationResults[word.id] == nil {
                dictationResults[word.id] = dictationSkippedIds.contains(word.id) ? "wrong" : "correct"
            }
        }
        dictationPhase = .checking
    }

    func submitDictation() async {
        guard let session = dictationSession, !isSubmittingDictation else { return }
        isSubmittingDictation = true
        defer { isSubmittingDictation = false }
        let items = dictationQueue.map { w in
            EnglishSessionSubmitItem(
                wordId: w.id,
                result: dictationResults[w.id] ?? "correct"
            )
        }
        let duration = max(0, Int(Date().timeIntervalSince(dictationStartedAt)))
        do {
            let res = try await pairing.submitEnglishSession(
                sessionId: session.id,
                items: items,
                durationSec: duration
            )
            let wrongList = dictationQueue.filter { dictationResults[$0.id] == "wrong" }
            dictationSummary = EnglishDictationSummary(
                total: dictationQueue.count,
                correct: res.session.correctCount,
                wrong: res.session.wrongCount,
                newlyMastered: res.newlyMastered ?? 0,
                wrongWords: wrongList
            )
            dictationPhase = .completed
            await refreshAll()
        } catch {
            showBanner("提交失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Quick Quiz (Non-mutating warm-up)

    func startQuickQuiz(mode: EnglishQuickQuizMode? = nil) async {
        stopSpeech()
        let targetMode = mode ?? quickMode
        quickMode = targetMode
        isLoadingQuiz = true
        defer { isLoadingQuiz = false }
        do {
            let res = try await pairing.createEnglishSession(
                kind: targetMode.rawValue,
                promptMode: targetMode == .zhAudioToEn ? "en" : "zh"
            )
            quickSession = res.session
            quickQuestions = res.questions ?? []
            quickIndex = 0
            quickSelectedOptionId = nil
            quickScore = 0
            quickAnswers = []
            quickDone = quickQuestions.isEmpty
            screen = .quickQuiz
            if targetMode == .zhAudioToEn, let first = quickQuestions.first {
                speakWord(first.word)
            }
        } catch {
            showBanner(error.localizedDescription)
        }
    }

    func selectQuickOption(_ optionId: String) {
        guard quickSelectedOptionId == nil, quickIndex < quickQuestions.count else { return }
        let q = quickQuestions[quickIndex]
        quickSelectedOptionId = optionId
        let isCorrect = optionId == q.wordId
        if isCorrect { quickScore += 1 }
        quickAnswers.append(
            EnglishSessionSubmitItem(
                wordId: q.wordId,
                result: isCorrect ? "correct" : "wrong",
                selectedOption: optionId
            )
        )
    }

    func advanceQuickQuiz() async {
        if quickIndex < quickQuestions.count - 1 {
            quickIndex += 1
            quickSelectedOptionId = nil
            if quickMode == .zhAudioToEn {
                speakWord(quickQuestions[quickIndex].word)
            }
        } else {
            quickDone = true
            if let sid = quickSession?.id {
                _ = try? await pairing.submitEnglishSession(sessionId: sid, items: quickAnswers)
            }
        }
    }

    // MARK: - Lifecycle

    func cleanupOnClose() {
        stopSpeech()
    }

    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        if !restoredFromBackground || snapshot == nil {
            Task { await refreshAll() }
        }
    }

    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        stopSpeech()
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.audioPlayback) {
            stopSpeech()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        stopSpeech()
    }

    func windowHandleEscapeKey() -> Bool {
        if screen == .dictation && dictationPhase == .writing {
            enterDictationCheck()
            return true
        }
        return false
    }

    func windowCloseConfirmation() -> XiaoyaWindowCloseConfirmation? {
        nil
    }
}
