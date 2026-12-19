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
    private var pitchPlayer: PitchPreservedEnglishPlayer?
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

    // MARK: - Speech (Studio US Dict Audio / Qwen3-TTS + Pitch-Preserved Single-Track Engine)

    func stopSpeech() {
        splitTask?.cancel()
        splitTask = nil
        speakTask?.cancel()
        speakTask = nil
        pitchPlayer?.stop()
        pitchPlayer = nil
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        activeSyllableIndex = nil
        isSpeaking = false
    }

    private func resolveEnglishAudio(for cleaned: String, speed: Double) async throws -> (data: Data, mimeType: String, playbackSpeed: Float) {
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheRole = "english_us"
        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: cacheRole, modelRevision: modelRev)
        if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: cleaned, voiceId: cacheScope) {
            let inferredMime = cached.prefix(4) == Data("RIFF".utf8) ? "audio/wav" : "audio/mpeg"
            return (cached, inferredMime, Float(min(1.3, max(0.7, speed))))
        }
        let tts = try await pairing.synthesizeEnglishSpeech(text: cleaned, speed: speed)
        guard !Task.isCancelled else { throw CancellationError() }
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
        return (tts.audioData, tts.mimeType, tts.playbackSpeed)
    }

    func speakWord(_ text: String, rate: Double? = nil) {
        stopSpeech()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSpeaking = true
        let targetSpeed = min(1.3, max(0.7, rate ?? settings.ttsRate))
        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveEnglishAudio(for: cleaned, speed: targetSpeed)
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                let clampedRate = Float(min(1.3, max(0.7, targetSpeed)))
                try await player.play(decoded.buffer, rate: clampedRate)
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[EnglishStudy] English audio playback failed, falling back to en-US system voice: %@", error.localizedDescription)
                self.speakOffline(cleaned, rate: Float(min(0.55, max(0.32, targetSpeed * 0.50))))
            }
        }
    }

    func speakSyllables(for word: EnglishWordItem) {
        stopSpeech()
        let cleaned = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let chunks = word.displayChunks.isEmpty ? [cleaned] : word.displayChunks
        let normalRate = Float(min(1.3, max(0.7, settings.ttsRate)))
        let slowRate: Float = 0.62
        isSpeaking = true

        splitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveEnglishAudio(for: cleaned, speed: Double(normalRate))
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }

                // Weight each syllable chunk by length + vowel count for natural visual sync.
                let vowels = CharacterSet(charactersIn: "aeiouyAEIOUY")
                let weights = chunks.map { chunk -> Double in
                    let vowelCount = chunk.unicodeScalars.filter { vowels.contains($0) }.count
                    return max(1.5, Double(chunk.count) + Double(vowelCount) * 0.6)
                }
                let totalWeight = max(1.0, weights.reduce(0, +))

                let slowStart = max(0.0, decoded.speechStart / Double(slowRate))
                let slowEnd = max(slowStart + 0.35, decoded.speechEnd / Double(slowRate))
                let slowSpan = slowEnd - slowStart

                let highlightTask = Task { @MainActor [weak self] in
                    if slowStart > 0.02 {
                        try? await Task.sleep(for: .seconds(slowStart))
                    }
                    for (idx, w) in weights.enumerated() {
                        if Task.isCancelled { break }
                        self?.activeSyllableIndex = idx
                        let sliceSec = max(0.18, slowSpan * (w / totalWeight))
                        try? await Task.sleep(for: .seconds(sliceSec))
                    }
                }

                // Pass 1: exact same standard whole-word audio slowed with pitch preserved (0.62x, pitch = 0).
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: slowRate)
                highlightTask.cancel()
                guard !Task.isCancelled else { return }
                self.activeSyllableIndex = nil

                try await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled else { return }

                // Pass 2: exact same standard whole-word audio at normal speed.
                try await player.play(decoded.buffer, rate: normalRate)
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.activeSyllableIndex = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[EnglishStudy] Same-track syllable slow read failed, falling back to whole-word en-US voice: %@", error.localizedDescription)
                let fallbackTask = Task { @MainActor [weak self] in
                    let estMs = max(700, cleaned.count * 135)
                    let stepMs = max(220, estMs / max(1, chunks.count))
                    for idx in chunks.indices {
                        if Task.isCancelled { break }
                        self?.activeSyllableIndex = idx
                        try? await Task.sleep(for: .milliseconds(stepMs))
                    }
                }
                self.speakOffline(cleaned, rate: 0.36)
                let waitSlowMs = max(900, cleaned.count * 165 + 450)
                try? await Task.sleep(for: .milliseconds(waitSlowMs))
                fallbackTask.cancel()
                guard !Task.isCancelled else { return }
                self.activeSyllableIndex = nil
                self.speakOffline(cleaned, rate: 0.48)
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
            if self?.pitchPlayer == nil && self?.speechSynthesizer.isSpeaking == false && self?.activeSyllableIndex == nil {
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

private struct DecodedEnglishAudio {
    let buffer: AVAudioPCMBuffer
    let speechStart: Double
    let speechEnd: Double
    let totalDuration: Double
}

@MainActor
private final class PitchPreservedEnglishPlayer {
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var activeFinish: (@Sendable () -> Void)?

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }

    static func decodeAudio(data: Data, mimeType: String) throws -> DecodedEnglishAudio {
        let ext: String
        if data.prefix(4) == Data("RIFF".utf8) || mimeType.lowercased().contains("wav") {
            ext = "wav"
        } else if data.count >= 8 && data[data.startIndex + 4 ..< data.startIndex + 8] == Data("ftyp".utf8) {
            ext = "m4a"
        } else {
            ext = "mp3"
        }

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-en-\(UUID().uuidString).\(ext)")
        try data.write(to: tmpURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let file = try AVAudioFile(forReading: tmpURL)
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(max(1, file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw NSError(domain: "EnglishStudyAudio", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法创建音频缓冲区"])
        }
        try file.read(into: buffer)

        let sampleRate = max(1.0, format.sampleRate)
        let totalFrames = Int(buffer.frameLength)
        let totalDuration = Double(totalFrames) / sampleRate

        var speechStart = 0.0
        var speechEnd = totalDuration
        if let channelData = buffer.floatChannelData, totalFrames > 0 {
            let samples = channelData[0]
            let threshold: Float = 0.012
            var firstActive: Int?
            var lastActive: Int?
            for idx in 0..<totalFrames {
                if abs(samples[idx]) > threshold {
                    if firstActive == nil { firstActive = idx }
                    lastActive = idx
                }
            }
            if let first = firstActive, let last = lastActive, last > first {
                speechStart = Double(first) / sampleRate
                speechEnd = Double(last) / sampleRate
            }
        }

        return DecodedEnglishAudio(
            buffer: buffer,
            speechStart: speechStart,
            speechEnd: max(speechStart + 0.05, speechEnd),
            totalDuration: max(0.05, totalDuration)
        )
    }

    func stop() {
        let finish = activeFinish
        activeFinish = nil
        playerNode?.stop()
        engine?.stop()
        playerNode = nil
        engine = nil
        finish?()
    }

    func play(_ buffer: AVAudioPCMBuffer, rate: Float) async throws {
        stop()
        let clampedRate = min(2.0, max(0.5, rate))
        let engine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        let timePitch = AVAudioUnitTimePitch()
        timePitch.rate = clampedRate
        timePitch.pitch = 0 // Preserve natural vocal pitch while slowing or speeding.

        engine.attach(playerNode)
        engine.attach(timePitch)
        engine.connect(playerNode, to: timePitch, format: buffer.format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: buffer.format)

        try engine.start()
        self.engine = engine
        self.playerNode = playerNode

        let once = OnceFlag()
        let sampleRate = max(1.0, buffer.format.sampleRate)
        let expectedSec = (Double(buffer.frameLength) / sampleRate) / Double(clampedRate)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let finishOnce: @Sendable () -> Void = {
                    if once.claim() {
                        continuation.resume()
                    }
                }
                self.activeFinish = finishOnce
                playerNode.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
                    Task { @MainActor [weak self] in
                        if self?.playerNode === playerNode {
                            self?.activeFinish = nil
                            playerNode.stop()
                            engine.stop()
                            self?.playerNode = nil
                            self?.engine = nil
                        }
                        finishOnce()
                    }
                }
                playerNode.play()

                // Safety watchdog in case the audio device stalls without firing dataPlayedBack.
                let watchdogSec = max(1.8, expectedSec + 1.2)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(watchdogSec))
                    guard self?.playerNode === playerNode else { return }
                    self?.stop()
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.playerNode === playerNode {
                    self?.stop()
                }
            }
        }
    }
}
