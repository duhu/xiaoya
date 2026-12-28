import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Shared OS English Word Dictionary Controller (Bidirectional En/Zh Lookup + LAN ASR + Phonics/US TTS)

@MainActor
final class EnglishWordHelperController: ObservableObject, XiaoyaWindowLifecycleDelegate {
    private static let recentWordsKey = "xiaoya.englishWord.recentWords.v1"
    private static let defaultRecentWords = ["elephant", "calendar", "butterfly", "umbrella"]

    @Published var queryInput: String = ""
    @Published var lastResult: EnglishLookupResponse? = nil
    @Published var candidates: [EnglishLookupCandidate] = []
    @Published var textbooks: [EnglishTextbookPlacement] = []
    @Published var libraryExamples: [EnglishExampleSentence] = []
    @Published var aiExamples: [EnglishExampleSentence] = []
    @Published var isLoadingAIExamples: Bool = false
    @Published var aiExamplesError: String? = nil

    @Published var statusText: String = "输入英文单词或中文释义，或按住右下角按钮直接问我"
    @Published var isStatusError: Bool = false
    @Published var isBusy: Bool = false
    @Published var isRecording: Bool = false {
        didSet { syncCapturePendingOrActive() }
    }
    @Published var isCancelZone: Bool = false
    @Published var micLevel: CGFloat = 0
    @Published var recentWords: [String] = []
    @Published private(set) var isOverlayPresented: Bool = false
    @Published private(set) var isCapturePendingOrActive: Bool = false
    @Published var isMousePTTReady: Bool = false

    @Published var isSpeaking: Bool = false
    @Published var activeSyllableIndex: Int? = nil
    @Published var activePhonicsURL: String? = nil
    @Published var activeExampleId: String? = nil
    @Published var wordImages: [String: NSImage] = [:]
    @Published var wordSVGs: [String: String] = [:]

    private enum CaptureDisposition { case held, submit, cancel }
    private enum LookupSource { case text, voice }

    private var presentationTokens: Set<UUID> = []
    private var capture: HanziAudioCapture?
    private var captureDisposition: CaptureDisposition = .held
    private var holdToken: UUID? {
        didSet { syncCapturePendingOrActive() }
    }
    private var audioLockToken: UUID?
    private var lookupTask: Task<Void, Never>?
    private var examplesTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var splitTask: Task<Void, Never>?
    private var pitchPlayer: PitchPreservedEnglishPlayer?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var phonicsAudioCache: [String: Data] = [:]
    private var imageLoadingURLs: Set<String> = []
    private var pairing: PlatformPairingClient?

    var currentWord: EnglishWordItem? {
        lastResult?.word
    }

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.recentWordsKey) ?? []
        self.recentWords = saved.isEmpty ? Self.defaultRecentWords : saved
    }

    func attachPairing(_ client: PlatformPairingClient) {
        pairing = client
    }

    @discardableResult
    func registerPresentation() -> UUID {
        let token = UUID()
        presentationTokens.insert(token)
        isOverlayPresented = !presentationTokens.isEmpty
        return token
    }

    func unregisterPresentation(_ token: UUID) {
        presentationTokens.remove(token)
        isOverlayPresented = !presentationTokens.isEmpty
    }

    private func syncCapturePendingOrActive() {
        let next = holdToken != nil || isRecording
        if isCapturePendingOrActive != next {
            isCapturePendingOrActive = next
        }
    }

    // MARK: - Window Lifecycle

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.microphone) {
            endHoldToTalk(forceCancel: true)
        }
        if resources.contains(.audioPlayback) {
            stopSpeech()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        endHoldToTalk(forceCancel: true)
        lookupTask?.cancel()
        lookupTask = nil
        examplesTask?.cancel()
        examplesTask = nil
        stopSpeech()
    }

    // MARK: - Lookup Flows

    func lookupText(_ raw: String, preserveCandidates: Bool = false) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if queryInput != trimmed {
            queryInput = trimmed
        }
        endHoldToTalk(forceCancel: true)
        stopSpeech()
        performLookup(rawQuery: trimmed, source: .text, transcript: "", asrMs: 0, preserveCandidates: preserveCandidates)
    }

    func selectCandidate(_ candidate: EnglishLookupCandidate) {
        let target = candidate.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        if lastResult?.word.normalizedWord == candidate.normalizedWord {
            speakWord(target)
            return
        }
        queryInput = target
        stopSpeech()
        performLookup(rawQuery: target, source: .text, transcript: "", asrMs: 0, preserveCandidates: true)
    }

    private func performLookup(
        rawQuery: String,
        source: LookupSource,
        transcript: String,
        asrMs: Int,
        preserveCandidates: Bool
    ) {
        guard let pairing else {
            isStatusError = true
            statusText = "尚未连接家庭后台，请先配对小芽平台后再查词"
            return
        }
        lookupTask?.cancel()
        examplesTask?.cancel()
        isBusy = true
        isStatusError = false
        statusText = transcript.isEmpty ? "正在查询「\(rawQuery)」…" : "听到「\(transcript)」，正在查词…"

        lookupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let res = try await pairing.lookupEnglishWord(rawQuery)
                guard !Task.isCancelled else { return }
                self.isBusy = false
                self.applyResult(res, source: source, transcript: transcript, asrMs: asrMs, preserveCandidates: preserveCandidates)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.isBusy = false
                self.isStatusError = true
                self.statusText = "没查到这个词：\(error.localizedDescription)"
            }
        }
    }

    private func applyResult(
        _ res: EnglishLookupResponse,
        source: LookupSource,
        transcript: String,
        asrMs: Int,
        preserveCandidates: Bool
    ) {
        lastResult = res
        textbooks = res.textbooks ?? []

        if let lib = res.libraryExamples {
            libraryExamples = lib
        } else if !res.word.exampleEn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            libraryExamples = [
                EnglishExampleSentence(
                    en: res.word.exampleEn,
                    zh: res.word.exampleZh,
                    source: "library",
                    sourceLabel: res.word.tagBook.isEmpty ? "词库例句" : res.word.tagBook
                ),
            ]
        } else {
            libraryExamples = []
        }

        let returnedAI = res.aiExamples ?? []
        aiExamples = returnedAI
        aiExamplesError = nil

        if !preserveCandidates {
            candidates = res.candidates ?? []
        } else if let newCands = res.candidates, !newCands.isEmpty, candidates.count <= 1 {
            candidates = newCands
        }

        isStatusError = false
        if source == .voice && !transcript.isEmpty {
            statusText = asrMs > 0 ? "听到：「\(transcript)」 · \(asrMs)ms" : "听到：「\(transcript)」"
        } else if res.queryMode == "zh", let resolved = res.resolvedQuery, !resolved.isEmpty {
            statusText = "中文「\(resolved)」 → \(res.word.word)"
        } else if res.isNew && res.saved {
            statusText = "已查到「\(res.word.word)」并存入查词本"
        } else {
            statusText = "已找到「\(res.word.word)」的拼读、释义与例句"
        }

        let primary = res.word.word
        if !primary.isEmpty {
            var next = [primary] + recentWords.filter { $0.caseInsensitiveCompare(primary) != .orderedSame }
            if next.count > 8 { next = Array(next.prefix(8)) }
            recentWords = next
            UserDefaults.standard.set(next, forKey: Self.recentWordsKey)
        }

        loadIllustrationIfNeeded(for: res.word)

        if aiExamples.count < 2 {
            fetchAIExamples(refresh: false)
        }
    }

    func fetchAIExamples(refresh: Bool) {
        guard let pairing, let word = currentWord, !word.word.isEmpty else { return }
        examplesTask?.cancel()
        isLoadingAIExamples = true
        aiExamplesError = nil
        let targetWord = word.word
        let existingList = libraryExamples.map(\.en) + (refresh ? aiExamples.map(\.en) : [])

        examplesTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let res = try await pairing.generateEnglishLookupExamples(
                    word: targetWord,
                    zhSummary: word.zhSummary,
                    posList: word.posList,
                    existingExamples: existingList,
                    refresh: refresh
                )
                guard !Task.isCancelled, self.currentWord?.word == targetWord else { return }
                self.isLoadingAIExamples = false
                if res.unavailable == true || res.examples.isEmpty {
                    if !refresh || self.aiExamples.isEmpty {
                        self.aiExamplesError = res.message ?? "暂未生成更多例句，稍后再试"
                    }
                    return
                }
                self.aiExamples = Array(res.examples.prefix(2))
                self.aiExamplesError = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.currentWord?.word == targetWord else { return }
                self.isLoadingAIExamples = false
                self.aiExamplesError = "例句生成暂时失败，稍后点重试"
            }
        }
    }

    // MARK: - Illustration Loading (WebP/PNG/JPG + Sanitized SVG)

    func loadIllustrationIfNeeded(for word: EnglishWordItem) {
        let urlPath = word.imageUrl
        guard !urlPath.isEmpty,
              let pairing,
              wordImages[urlPath] == nil,
              wordSVGs[urlPath] == nil,
              !imageLoadingURLs.contains(urlPath) else {
            return
        }
        imageLoadingURLs.insert(urlPath)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.imageLoadingURLs.remove(urlPath) }
            do {
                let data = try await pairing.fetchEnglishAssetData(assetUrlPath: urlPath)
                let lowerPath = urlPath.lowercased()
                if lowerPath.hasSuffix(".svg"),
                   let svgText = String(data: data, encoding: .utf8),
                   svgText.contains("<svg") {
                    self.wordSVGs[urlPath] = svgText
                } else if let image = NSImage(data: data) {
                    self.wordImages[urlPath] = image
                } else if let svgText = String(data: data, encoding: .utf8),
                          svgText.contains("<svg") {
                    self.wordSVGs[urlPath] = svgText
                }
            } catch {
                // Keep clean placeholder card on transient fetch errors.
            }
        }
    }

    // MARK: - Hold-to-Talk Voice Lookup (Reuses HanziAudioCapture + OS ASR Mutex)

    func beginHoldToTalk() {
        guard !isBusy, holdToken == nil, capture == nil else { return }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .englishWord) else {
            isStatusError = false
            statusText = "麦克风正在被其他功能使用，稍等一下再问单词哦"
            return
        }
        audioLockToken = lockToken
        stopSpeech()
        XiaoyaVoicePlayer.shared.stop()
        let token = UUID()
        holdToken = token
        isCancelZone = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if self.holdToken == token {
                    self.holdToken = nil
                    self.releaseAudioLock()
                }
                guard self.holdToken == nil else { return }
                self.isStatusError = !granted
                self.statusText = granted ? "麦克风权限已开启，现在可以按住说话查单词啦"
                    : HanziAudioCapture.Failure.permission.localizedDescription
                return
            }
            guard self.holdToken == token else { return }
            guard status == .authorized else {
                self.holdToken = nil
                self.releaseAudioLock()
                self.isStatusError = true
                self.statusText = HanziAudioCapture.Failure.permission.localizedDescription
                return
            }
            self.startCapture(token: token)
        }
    }

    private func releaseAudioLock() {
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    func updateHoldCancelZone(_ cancel: Bool) {
        guard holdToken != nil, capture != nil else { return }
        if isCancelZone != cancel {
            isCancelZone = cancel
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }

    func endHoldToTalk(forceCancel: Bool = false) {
        guard holdToken != nil || (forceCancel && capture != nil) else { return }
        let cancelled = forceCancel || isCancelZone
        holdToken = nil
        isCancelZone = false
        isRecording = false
        micLevel = 0
        guard let capture else {
            releaseAudioLock()
            return
        }
        captureDisposition = cancelled ? .cancel : .submit
        isBusy = !cancelled
        isStatusError = false
        statusText = cancelled ? "已取消提问，按住按钮可重新说" : "正在结束录音…"
        capture.stop()
    }

    private func startCapture(token: UUID) {
        do {
            let next = try HanziAudioCapture()
            try next.start { [weak self] level in
                guard let self, self.holdToken == token else { return }
                if !self.isRecording {
                    self.isRecording = true
                    self.statusText = "正在录音，松手后查单词"
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                self.micLevel = self.micLevel * 0.45 + CGFloat(level) * 0.55
            } completion: { [weak self] result in
                self?.captureFinished(result)
            }
            capture = next
            captureDisposition = .held
            isStatusError = false
            statusText = "正在准备录音…"
        } catch {
            holdToken = nil
            releaseAudioLock()
            isStatusError = true
            statusText = HanziAudioCapture.Failure.unavailable.localizedDescription
        }
    }

    private func captureFinished(_ result: Result<Data, HanziAudioCapture.Failure>) {
        let cancelled = captureDisposition == .cancel || isCancelZone
        holdToken = nil
        capture = nil
        releaseAudioLock()
        isCancelZone = false
        isRecording = false
        micLevel = 0
        if captureDisposition == .submit { isBusy = false }
        if cancelled {
            if captureDisposition == .held { statusText = "已取消提问，按住按钮可重新说" }
            return
        }

        switch result {
        case let .success(data) where data.count > 6400:
            submitVoiceAudio(data)
        case .success:
            isStatusError = true
            statusText = "录音太短啦，按住按钮说慢一点再试试"
        case let .failure(error):
            isStatusError = true
            statusText = error.localizedDescription
        }
    }

    private func submitVoiceAudio(_ wavData: Data) {
        lookupTask?.cancel()
        isBusy = true
        isStatusError = false
        statusText = "正在调用语音模型识别…"

        lookupTask = Task { @MainActor [weak self] in
            do {
                let result = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                guard let self, !Task.isCancelled else { return }
                let transcript = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !transcript.isEmpty else {
                    self.isBusy = false
                    self.isStatusError = true
                    self.statusText = "没有听清，按住按钮再说一遍吧"
                    return
                }
                self.queryInput = transcript
                self.performLookup(rawQuery: transcript, source: .voice, transcript: transcript, asrMs: result.durationMs, preserveCandidates: false)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isBusy = false
                self.isStatusError = true
                self.statusText = "语音识别失败，可先打字查单词。\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Studio US Pronunciation, Syllable Slow-Read, 47-Phoneme Pills & Examples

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
        activePhonicsURL = nil
        activeExampleId = nil
        isSpeaking = false
    }

    func speakWord(_ text: String, rate: Double = 0.9) {
        speakText(text, rate: rate, exampleId: nil)
    }

    func speakExample(_ example: EnglishExampleSentence) {
        speakText(example.en, rate: 0.9, exampleId: example.id)
    }

    func playPhonicsTip(_ tip: EnglishPhonicsTip) {
        guard let urlPath = tip.playableAudioUrl, let pairing else { return }
        stopSpeech()
        activePhonicsURL = urlPath
        isSpeaking = true
        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let audioData: Data
                if let cached = self.phonicsAudioCache[urlPath] {
                    audioData = cached
                } else {
                    let fetched = try await pairing.fetchEnglishAssetData(assetUrlPath: urlPath)
                    guard !Task.isCancelled else { return }
                    self.phonicsAudioCache[urlPath] = fetched
                    audioData = fetched
                }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: audioData, mimeType: "audio/mpeg")
                guard !Task.isCancelled else { return }
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: 1.0)
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.activePhonicsURL = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.activePhonicsURL = nil
                self.isSpeaking = false
            }
        }
    }

    func speakSyllables(for word: EnglishWordItem) {
        stopSpeech()
        let cleaned = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let chunks = word.displayChunks.isEmpty ? [cleaned] : word.displayChunks
        let normalRate: Float = 0.92
        let slowRate: Float = 0.62
        isSpeaking = true

        splitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveSpeechAudio(for: cleaned, speed: Double(normalRate))
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }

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

                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: slowRate)
                highlightTask.cancel()
                guard !Task.isCancelled else { return }
                self.activeSyllableIndex = nil

                try await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }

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
                self.activeSyllableIndex = nil
                self.speakOffline(cleaned, rate: 0.44)
            }
        }
    }

    private func resolveSpeechAudio(for cleaned: String, speed: Double) async throws -> (data: Data, mimeType: String, playbackSpeed: Float) {
        guard let pairing else {
            throw NSError(domain: "EnglishWordHelper", code: -1, userInfo: [NSLocalizedDescriptionKey: "未连接家庭后台"])
        }
        let role = "english_us"
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: role, modelRevision: modelRev)
        if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: cleaned, voiceId: cacheScope) {
            let inferredMime = cached.prefix(4) == Data("RIFF".utf8) ? "audio/wav" : "audio/mpeg"
            return (cached, inferredMime, Float(min(1.3, max(0.7, speed))))
        }
        let tts = try await pairing.synthesizeEnglishSpeech(text: cleaned, speed: speed, voiceProfile: role)
        guard !Task.isCancelled else { throw CancellationError() }
        let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
            tts.voiceId,
            playbackSpeed: tts.playbackSpeed,
            forRole: role,
            modelRevision: modelRev,
            isFailover: tts.isFailover
        )
        XiaoyaVoicePlayer.shared.storeCachedAudio(
            tts.audioData,
            text: cleaned,
            voiceId: resolvedScope,
            mimeType: tts.mimeType
        )
        return (tts.audioData, tts.mimeType, tts.playbackSpeed)
    }

    private func speakText(_ text: String, rate: Double, exampleId: String?) {
        stopSpeech()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSpeaking = true
        activeExampleId = exampleId
        let targetSpeed = min(1.3, max(0.7, rate))

        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveSpeechAudio(for: cleaned, speed: targetSpeed)
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: Float(targetSpeed))
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.activeExampleId = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.speakOffline(cleaned, rate: Float(min(0.55, max(0.32, targetSpeed * 0.50))))
            }
        }
    }

    private func speakOffline(_ text: String, rate: Float) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = EnglishStudyController.preferredEnglishUSVoice()
        utterance.rate = rate
        speechSynthesizer.speak(utterance)
        Task { @MainActor [weak self] in
            let ms = max(550, text.count * 120 + 300)
            try? await Task.sleep(for: .milliseconds(ms))
            if self?.pitchPlayer == nil && self?.speechSynthesizer.isSpeaking == false && self?.activeSyllableIndex == nil {
                self?.activeExampleId = nil
                self?.isSpeaking = false
            }
        }
    }
}
