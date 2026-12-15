import AVFoundation
import Foundation
import XiaoyaAI

// MARK: - Streaming Sentence Chunker & Math-to-Speech Sanitizer (Pure, Unit-Testable)

/// Buffers streamed LLM delta tokens and emits complete, speakable Chinese sentences
/// as soon as sentence punctuation arrives — cutting perceived TTS latency to the first sentence (<1.5s).
public struct ExamCompanionSpeechChunker: Sendable {
    private var buffer: String = ""
    private var insideCodeFence: Bool = false
    private var hasEmittedSentence: Bool = false
    private let minimumFlushLength: Int

    public init(minimumFlushLength: Int = 6) {
        self.minimumFlushLength = max(1, minimumFlushLength)
    }

    public mutating func reset() {
        buffer = ""
        insideCodeFence = false
        hasEmittedSentence = false
    }

    /// Appends a streamed text delta and returns zero or more speakable completed sentences.
    /// Automatically suppresses fenced code / `xiaoya-diagram` JSON blocks so TTS never reads raw JSON aloud.
    public mutating func appendDelta(_ delta: String) -> [String] {
        guard !delta.isEmpty else { return [] }
        buffer += delta
        var emitted: [String] = []

        while true {
            if insideCodeFence {
                guard let closeRange = buffer.range(of: "```") else {
                    // Keep only trailing backticks in case closing ``` splits across chunks
                    if buffer.hasSuffix("``") {
                        buffer = "``"
                    } else if buffer.hasSuffix("`") {
                        buffer = "`"
                    } else {
                        buffer = ""
                    }
                    return emitted
                }
                buffer = String(buffer[closeRange.upperBound...])
                insideCodeFence = false
            } else {
                if let openRange = buffer.range(of: "```") {
                    let prefix = String(buffer[..<openRange.lowerBound])
                    buffer = String(buffer[openRange.upperBound...])
                    insideCodeFence = true
                    let cleaned = Self.prepareForSpeech(prefix)
                    if !cleaned.isEmpty {
                        emitted.append(cleaned)
                    }
                    continue
                }
                // Hold trailing partial backticks (1 or 2) until next delta clarifies if it's ```
                var heldBackticks = ""
                if buffer.hasSuffix("``") {
                    heldBackticks = "``"
                    buffer.removeLast(2)
                } else if buffer.hasSuffix("`") {
                    heldBackticks = "`"
                    buffer.removeLast(1)
                }
                emitted.append(contentsOf: extractCompletedSentences())
                buffer += heldBackticks
                return emitted
            }
        }
    }

    /// Flushes any trailing partial text when the stream finishes.
    public mutating func flushRemaining() -> String? {
        defer {
            buffer = ""
            insideCodeFence = false
        }
        guard !insideCodeFence else { return nil }
        let cleaned = Self.prepareForSpeech(buffer)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Cleans markdown markers, strips fenced diagram/code blocks, leaked reasoning, and bare diagram JSON,
    /// then converts natural math symbols into clear spoken Chinese.
    public static func prepareForSpeech(_ raw: String) -> String {
        var text = XiaoyaAIReasoningStreamFilter.sanitize(raw)
        text = text.replacingOccurrences(
            of: "```[\\s\\S]*?```",
            with: " ",
            options: .regularExpression
        )
        // Strip bare unfenced diagram JSON lines so TTS never reads raw JSON aloud
        text = text.replacingOccurrences(
            of: #"(?m)^\s*\{[^\n]*"type"\s*:[^\n]*\}\s*$"#,
            with: " ",
            options: .regularExpression
        )
        if let unclosedFence = text.range(of: "```") {
            text = String(text[..<unclosedFence.lowerBound])
        }
        text = text.replacingOccurrences(of: "(?m)^\\s*[-*_]{3,}\\s*$", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?m)^\\s*>\\s*", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?m)^\\s*[-•*]\\s+", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        text = text.replacingOccurrences(of: "#### ", with: "")
        text = text.replacingOccurrences(of: "### ", with: "")
        text = text.replacingOccurrences(of: "## ", with: "")
        text = text.replacingOccurrences(of: "# ", with: "")
        text = text.replacingOccurrences(of: "▌", with: "")

        // Division remainder ONLY between numbers (e.g. "5……2" -> "5余2"); keep normal prose ellipsis untouched.
        text = text.replacingOccurrences(
            of: "(\\d+)\\s*(?:……|\\.{3,})\\s*(\\d+)",
            with: "$1余$2",
            options: .regularExpression
        )
        // Percentages (e.g. "25%" -> "百分之25")
        text = text.replacingOccurrences(
            of: "(\\d+(?:\\.\\d+)?)\\s*%",
            with: "百分之$1",
            options: .regularExpression
        )
        // Simple arithmetic fractions (e.g. "3/4" -> "4分之3"), avoiding dates like 2026/12/10.
        text = text.replacingOccurrences(
            of: "(?<![0-9/])(\\d{1,3})\\s*/\\s*(\\d{1,3})(?![0-9/])",
            with: "$2分之$1",
            options: .regularExpression
        )
        // Addition, subtraction, and ASCII multiplication between numeric/parenthesized operands (2 passes for chains like 10 - 3 - 2).
        for _ in 0..<2 {
            text = text.replacingOccurrences(
                of: "(\\d+|\\))\\s*\\+\\s*(\\d+|\\()",
                with: "$1加$2",
                options: .regularExpression
            )
            text = text.replacingOccurrences(
                of: "(\\d+|\\))\\s*[-−–]\\s*(\\d+|\\()",
                with: "$1减$2",
                options: .regularExpression
            )
            text = text.replacingOccurrences(
                of: "(\\d+|\\))\\s*\\*\\s*(\\d+|\\()",
                with: "$1乘以$2",
                options: .regularExpression
            )
        }

        let replacements: [(String, String)] = [
            ("≠", "不等于"),
            ("≤", "小于等于"),
            ("≥", "大于等于"),
            ("×", "乘以"),
            ("÷", "除以"),
            ("=", "等于"),
            ("○", "圆圈"),
        ]
        for (symbol, spoken) in replacements {
            text = text.replacingOccurrences(of: symbol, with: spoken)
        }

        let filteredScalars = text.unicodeScalars.filter { scalar in
            !(scalar.properties.isEmojiPresentation || scalar.value == 0xFE0F)
        }
        text = String(String.UnicodeScalarView(filteredScalars))

        let parts = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private mutating func extractCompletedSentences() -> [String] {
        var emitted: [String] = []
        let chars = Array(buffer)
        var segmentStart = 0
        var idx = 0

        while idx < chars.count {
            let ch = chars[idx]
            let isStrongBreak = (ch == "。" || ch == "！" || ch == "？" || ch == "；" || ch == "\n" || ch == "!" || ch == "?")
            let isEnglishPeriodBreak: Bool = {
                guard ch == "." else { return false }
                let prevIsDigit = idx > 0 && chars[idx - 1].isNumber
                let nextIsDigit = (idx + 1 < chars.count) && chars[idx + 1].isNumber
                if prevIsDigit && nextIsDigit { return false }
                if prevIsDigit && (idx - segmentStart <= 3) { return false }
                return (idx + 1 == chars.count) || chars[idx + 1] == " " || chars[idx + 1] == "\n"
            }()

            if isStrongBreak || isEnglishPeriodBreak {
                let slice = String(chars[segmentStart...idx])
                let cleaned = Self.prepareForSpeech(slice)
                let requiredMin = hasEmittedSentence ? minimumFlushLength : min(minimumFlushLength, 3)
                if cleaned.count >= requiredMin || ch == "\n" {
                    if !cleaned.isEmpty {
                        emitted.append(cleaned)
                        hasEmittedSentence = true
                    }
                    segmentStart = idx + 1
                }
            }
            idx += 1
        }

        if segmentStart > 0 {
            buffer = segmentStart < chars.count ? String(chars[segmentStart...]) : ""
        }
        return emitted
    }
}

// MARK: - Thread-Safe PCM Recording Buffer (Capped at 30s)

private final class PCMRecordingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private let maxSamples: Int

    init(sampleRate: Double, maxSeconds: Double = 30.0) {
        self.maxSamples = max(16_000, Int(sampleRate * maxSeconds))
        self.samples.reserveCapacity(min(self.maxSamples, Int(sampleRate * 8.0)))
    }

    func append(pointer: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        lock.withLock {
            let remaining = maxSamples - samples.count
            guard remaining > 0 else { return }
            let toCopy = min(count, remaining)
            samples.append(contentsOf: UnsafeBufferPointer(start: pointer, count: toCopy))
        }
    }

    func drain() -> [Float] {
        lock.withLock {
            let out = samples
            samples.removeAll(keepingCapacity: false)
            return out
        }
    }
}

// MARK: - Unified Companion Voice Engine (Reuses Family Qwen-ASR & Platform TTS via XiaoyaAI)

@MainActor
public final class ExamCompanionVoiceEngine: NSObject, ObservableObject {
    @Published public var autoSpeakReplies: Bool {
        didSet {
            UserDefaults.standard.set(autoSpeakReplies, forKey: Self.autoSpeakKey)
            if !autoSpeakReplies {
                stopSpeaking()
            }
        }
    }
    @Published public private(set) var isListening: Bool = false
    @Published public private(set) var isTranscribing: Bool = false
    @Published public private(set) var isSpeaking: Bool = false
    @Published public private(set) var speakingTurnId: UUID?
    @Published public private(set) var partialTranscript: String = ""
    @Published public private(set) var audioLevel: Double = 0
    @Published public var voiceErrorMessage: String?

    public var isUsingPlatformSpeech: Bool {
        platformSpeechClient != nil
    }

    private static let autoSpeakKey = "xiaoya.examStudio.companion.autoSpeakReplies.v2"

    private let enableSystemAudio: Bool
    private let platformSpeechClient: XiaoyaAIPlatformSpeechClient?
    private var platformTTSUnavailableUntil: Date?

    // Serial FIFO TTS Queue (Platform TTS -> AVAudioPlayer, with lazy zero-permission system fallback)
    private var synthesizer: AVSpeechSynthesizer?
    private var cachedChineseVoice: AVSpeechSynthesisVoice?
    private var didStartVoiceLookup = false
    private var activePlayer: AVAudioPlayer?
    private var activeUtteranceId: ObjectIdentifier?
    private var playerFinishedContinuation: CheckedContinuation<Void, Never>?
    private var speechFinishedContinuation: CheckedContinuation<Void, Never>?
    private var playbackWatchdog: Task<Void, Never>?
    private var pendingSentences: [(text: String, turnId: UUID?)] = []
    private var ttsQueueTask: Task<Void, Never>?
    private var activeSpeechGeneration: Int = 0
    private var prefetchedItem: (text: String, task: Task<(data: Data, speed: Float)?, Never>)?
    private var memoryAudioCache: [String: (data: Data, speed: Float)] = [:]
    private var memoryAudioCacheOrder: [String] = []
    private var lastTutorVoiceId: String = "tutor"
    private static let maxMemoryCacheEntries = 64

    // Unified Family Qwen-ASR Capture (AVAudioEngine -> XiaoyaAIWAVEncoder -> /models/speech/transcriptions)
    private var audioEngine: AVAudioEngine?
    private var recordingBuffer: PCMRecordingBuffer?
    private var recordingSampleRate: Double = 48_000
    private var transcribeTask: Task<Void, Never>?
    private var listenGeneration: Int = 0
    private var completionHandler: ((String) -> Void)?

    public init(
        autoSpeakReplies: Bool? = nil,
        enableSystemAudio: Bool = true,
        platformSpeechConfig: XiaoyaAISpeechEndpointConfig? = XiaoyaAIHelperEnvironment.loadPlatformSpeechConfig()
    ) {
        self.enableSystemAudio = enableSystemAudio
        self.platformSpeechClient = platformSpeechConfig.map { XiaoyaAIPlatformSpeechClient(config: $0) }
        let defaults = UserDefaults.standard
        if let explicit = autoSpeakReplies {
            self.autoSpeakReplies = explicit
        } else if defaults.object(forKey: Self.autoSpeakKey) == nil {
            self.autoSpeakReplies = false
        } else {
            self.autoSpeakReplies = defaults.bool(forKey: Self.autoSpeakKey)
        }
        super.init()
    }

    private func ensureSynthesizer() -> AVSpeechSynthesizer {
        if let existing = synthesizer {
            return existing
        }
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        synthesizer = synth
        if !didStartVoiceLookup {
            didStartVoiceLookup = true
            Task.detached(priority: .utility) { [weak self] in
                let bestId = Self.resolvePreferredChineseVoiceIdentifier()
                await MainActor.run { [weak self] in
                    guard let self, let bestId else { return }
                    self.cachedChineseVoice = AVSpeechSynthesisVoice(identifier: bestId)
                }
            }
        }
        return synth
    }

    // MARK: - Sentence-Level Streaming TTS (Platform TTS Primary)

    /// Queues a single completed sentence for gentle playback.
    /// Suppressed while the microphone is listening (strict anti-echo mutual exclusion).
    public func enqueueSentence(_ text: String, turnId: UUID? = nil) {
        guard enableSystemAudio, !isListening else { return }
        let cleaned = ExamCompanionSpeechChunker.prepareForSpeech(text)
        guard !cleaned.isEmpty else { return }

        pendingSentences.append((text: cleaned, turnId: turnId))
        if ttsQueueTask == nil {
            let gen = activeSpeechGeneration
            isSpeaking = true
            ttsQueueTask = Task { @MainActor [weak self] in
                await self?.drainTTSQueue(generation: gen)
            }
        } else {
            // While the current sentence is already playing, immediately warm up the next queued sentence.
            kickoffLookaheadPrefetchIfNeeded(generation: activeSpeechGeneration)
        }
    }

    /// Replays a full tutor message from the start.
    public func speakFullReply(_ text: String, turnId: UUID) {
        if isListening {
            cancelListening()
        }
        stopSpeaking()
        var chunker = ExamCompanionSpeechChunker(minimumFlushLength: 4)
        var sentences = chunker.appendDelta(text)
        if let tail = chunker.flushRemaining() {
            sentences.append(tail)
        }
        guard !sentences.isEmpty else { return }
        speakingTurnId = turnId
        for s in sentences {
            enqueueSentence(s, turnId: turnId)
        }
    }

    public func stopSpeaking() {
        activeSpeechGeneration += 1
        pendingSentences.removeAll()
        prefetchedItem?.task.cancel()
        prefetchedItem = nil
        ttsQueueTask?.cancel()
        ttsQueueTask = nil
        playbackWatchdog?.cancel()
        playbackWatchdog = nil

        if let player = activePlayer {
            player.delegate = nil
            player.stop()
            activePlayer = nil
        }
        if let cont = playerFinishedContinuation {
            playerFinishedContinuation = nil
            cont.resume()
        }

        activeUtteranceId = nil
        if let synth = synthesizer, synth.isSpeaking || synth.isPaused {
            synth.stopSpeaking(at: .immediate)
        }
        if let cont = speechFinishedContinuation {
            speechFinishedContinuation = nil
            cont.resume()
        }

        isSpeaking = false
        speakingTurnId = nil
    }

    private func drainTTSQueue(generation: Int) async {
        defer {
            if activeSpeechGeneration == generation {
                prefetchedItem?.task.cancel()
                prefetchedItem = nil
                ttsQueueTask = nil
                isSpeaking = false
                speakingTurnId = nil
            }
        }

        while !Task.isCancelled && activeSpeechGeneration == generation && !isListening {
            guard !pendingSentences.isEmpty else { break }
            let item = pendingSentences.removeFirst()
            speakingTurnId = item.turnId
            isSpeaking = true

            // Consume matching lookahead synthesis if already kicked off, otherwise synthesize now.
            let synthesized: (data: Data, speed: Float)?
            if let prefetched = prefetchedItem, prefetched.text == item.text {
                prefetchedItem = nil
                synthesized = await prefetched.task.value
            } else {
                prefetchedItem?.task.cancel()
                prefetchedItem = nil
                synthesized = await synthesizeTutorAudio(for: item.text, generation: generation)
            }
            guard !Task.isCancelled, activeSpeechGeneration == generation, !isListening else { break }

            // Pipelined lookahead: synthesize sentence N+1 while sentence N is playing so transitions are seamless.
            kickoffLookaheadPrefetchIfNeeded(generation: generation)

            var playedByPlatform = false
            if let synthesized {
                playedByPlatform = await playAudioDataAndWait(
                    synthesized.data,
                    playbackRate: synthesized.speed,
                    generation: generation
                )
            }

            if !playedByPlatform && !Task.isCancelled && activeSpeechGeneration == generation && !isListening {
                await speakSystemUtteranceAndWait(item.text, generation: generation)
            }
        }
    }

    private func kickoffLookaheadPrefetchIfNeeded(generation: Int) {
        guard activeSpeechGeneration == generation, !isListening else { return }
        guard prefetchedItem == nil, let nextText = pendingSentences.first?.text else { return }
        guard platformSpeechClient != nil, !isPlatformTTSCoolingDown() else { return }
        let task = Task { @MainActor [weak self] () -> (data: Data, speed: Float)? in
            guard let self else { return nil }
            return await self.synthesizeTutorAudio(for: nextText, generation: generation)
        }
        prefetchedItem = (text: nextText, task: task)
    }

    private func synthesizeTutorAudio(for text: String, generation: Int) async -> (data: Data, speed: Float)? {
        guard let client = platformSpeechClient, !isPlatformTTSCoolingDown() else { return nil }
        if let cached = memoryAudioCache[cacheKey(voiceId: lastTutorVoiceId, text: text)] {
            return cached
        }
        do {
            let result = try await client.synthesize(
                XiaoyaAISpeechTTSRequest(
                    text: text,
                    voiceProfile: "tutor",
                    style: "gentle",
                    format: "wav"
                )
            )
            guard !Task.isCancelled, activeSpeechGeneration == generation, !isListening else { return nil }
            if let voiceId = result.voiceId, !voiceId.isEmpty {
                if voiceId != lastTutorVoiceId {
                    memoryAudioCache.removeAll()
                    memoryAudioCacheOrder.removeAll()
                    lastTutorVoiceId = voiceId
                }
            }
            let entry = (data: result.audioData, speed: result.playbackSpeed)
            storeMemoryAudio(entry, voiceId: lastTutorVoiceId, text: text)
            return entry
        } catch is CancellationError {
            return nil
        } catch {
            platformTTSUnavailableUntil = Date().addingTimeInterval(60)
            return nil
        }
    }

    private func cacheKey(voiceId: String, text: String) -> String {
        "\(voiceId)::\(text)"
    }

    private func storeMemoryAudio(_ entry: (data: Data, speed: Float), voiceId: String, text: String) {
        guard !entry.data.isEmpty else { return }
        let key = cacheKey(voiceId: voiceId, text: text)
        if memoryAudioCache[key] == nil {
            memoryAudioCacheOrder.append(key)
        }
        memoryAudioCache[key] = entry
        while memoryAudioCacheOrder.count > Self.maxMemoryCacheEntries {
            let evicted = memoryAudioCacheOrder.removeFirst()
            memoryAudioCache.removeValue(forKey: evicted)
        }
    }

    private func isPlatformTTSCoolingDown() -> Bool {
        guard let until = platformTTSUnavailableUntil else { return false }
        if Date() >= until {
            platformTTSUnavailableUntil = nil
            return false
        }
        return true
    }

    private func playAudioDataAndWait(_ data: Data, playbackRate: Float = 1.0, generation: Int) async -> Bool {
        do {
            let player = try AVAudioPlayer(data: data)
            let clampedRate = min(1.3, max(0.7, playbackRate))
            player.delegate = self
            if abs(clampedRate - 1.0) > 0.01 {
                player.enableRate = true
                player.rate = clampedRate
            }
            guard player.prepareToPlay(), player.play() else {
                return false
            }
            activePlayer = player
            let playerId = ObjectIdentifier(player)
            let watchdogSec = max(6.0, (player.duration / Double(clampedRate)) + 3.0)
            playbackWatchdog?.cancel()
            playbackWatchdog = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(watchdogSec))
                guard !Task.isCancelled, let self,
                      let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
                active.delegate = nil
                active.stop()
                self.activePlayer = nil
                let cont = self.playerFinishedContinuation
                self.playerFinishedContinuation = nil
                cont?.resume()
            }
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                self.playerFinishedContinuation = cont
            }
            playbackWatchdog?.cancel()
            playbackWatchdog = nil
            return activeSpeechGeneration == generation
        } catch {
            return false
        }
    }

    private func speakSystemUtteranceAndWait(_ text: String, generation: Int) async {
        guard activeSpeechGeneration == generation, !isListening else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = cachedChineseVoice ?? AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        utterance.pitchMultiplier = 1.06
        utterance.volume = 0.95
        utterance.postUtteranceDelay = 0.12

        let uid = ObjectIdentifier(utterance)
        activeUtteranceId = uid
        let watchdogSec = max(8.0, Double(text.count) * 0.45 + 4.0)
        playbackWatchdog?.cancel()
        playbackWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(watchdogSec))
            guard !Task.isCancelled, let self, self.activeUtteranceId == uid else { return }
            self.activeUtteranceId = nil
            if let synth = self.synthesizer, synth.isSpeaking {
                synth.stopSpeaking(at: .immediate)
            }
            let cont = self.speechFinishedContinuation
            self.speechFinishedContinuation = nil
            cont?.resume()
        }

        let synth = ensureSynthesizer()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.speechFinishedContinuation = cont
            synth.speak(utterance)
        }
        playbackWatchdog?.cancel()
        playbackWatchdog = nil
    }

    private nonisolated static let roboticVoiceNames: Set<String> = [
        "eddy", "flo", "grandma", "grandpa", "reed", "rocko", "sandy", "shelley",
    ]

    public nonisolated static func isRoboticSystemVoice(identifier: String, name: String) -> Bool {
        let idLower = identifier.lowercased()
        if idLower.contains("eloquence") || idLower.contains("speech.synthesis.voice") {
            return true
        }
        let nameHead = name.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return roboticVoiceNames.contains(nameHead)
    }

    private nonisolated static func resolvePreferredChineseVoiceIdentifier() -> String? {
        let allZh = AVSpeechSynthesisVoice.speechVoices().filter {
            let lang = $0.language.lowercased()
            return lang.hasPrefix("zh-cn") || lang == "zh_cn"
        }
        let natural = allZh.filter { !isRoboticSystemVoice(identifier: $0.identifier, name: $0.name) }
        let candidates = natural.isEmpty ? allZh : natural
        if let siri = candidates.first(where: { $0.identifier.lowercased().contains("siri") && $0.quality == .premium }) {
            return siri.identifier
        }
        if let premium = candidates.first(where: { $0.quality == .premium }) {
            return premium.identifier
        }
        if let siriEnhanced = candidates.first(where: { $0.identifier.lowercased().contains("siri") }) {
            return siriEnhanced.identifier
        }
        if let enhanced = candidates.first(where: { $0.quality == .enhanced }) {
            return enhanced.identifier
        }
        if let tingting = candidates.first(where: { $0.name.lowercased().contains("tingting") || $0.name.contains("婷婷") }) {
            return tingting.identifier
        }
        return candidates.first?.identifier
    }

    // MARK: - Unified Family Qwen-ASR Push-to-Talk (No System Dictation Fallback)

    /// Starts microphone capture for family Qwen-ASR (`/api/v1/device/models/speech/transcriptions`).
    /// Always silences TTS immediately first (strict anti-echo mutual exclusion).
    @discardableResult
    public func startListening(onCommittedTranscript: @escaping (String) -> Void) -> Bool {
        stopSpeaking()
        voiceErrorMessage = nil

        guard !isListening, !isTranscribing else {
            return false
        }

        guard platformSpeechClient != nil else {
            voiceErrorMessage = "未连接小芽家庭语音服务：请从已登录家庭账号的「小芽学习桌面」打开作业台后使用语音提问。"
            return false
        }

        let currentGen = listenGeneration + 1
        listenGeneration = currentGen
        completionHandler = onCommittedTranscript
        partialTranscript = ""
        audioLevel = 0

        Task { @MainActor [weak self] in
            guard let self, self.listenGeneration == currentGen else { return }
            let micOK = await self.ensureMicrophoneAuthorized()
            guard self.listenGeneration == currentGen, micOK else { return }
            self.beginPlatformWAVCapture(generation: currentGen)
        }
        return true
    }

    /// Stops recording, encodes 16kHz mono WAV via `XiaoyaAIWAVEncoder`, and transcribes via family Qwen-ASR.
    /// Returns `true` if valid speech audio was handed off for transcription, `false` for ignored short taps (<0.25s).
    @discardableResult
    public func stopListeningAndCommit() -> Bool {
        guard isListening else { return false }
        let handler = completionHandler

        guard let client = platformSpeechClient, let buf = recordingBuffer else {
            teardownAllListeningResources()
            return false
        }

        let sampleRate = recordingSampleRate
        let samples = buf.drain()
        teardownCaptureEngineOnly()

        // Ignore accidental tiny taps (< 0.25s)
        guard Double(samples.count) / max(1, sampleRate) >= 0.25 else {
            completionHandler = nil
            return false
        }

        isTranscribing = true
        let gen = listenGeneration
        transcribeTask?.cancel()
        transcribeTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.listenGeneration == gen {
                    self.isTranscribing = false
                    self.completionHandler = nil
                }
            }
            let wav = await Task.detached(priority: .userInitiated) {
                XiaoyaAIWAVEncoder.encodeMono16BitWAV(samples: samples, sourceSampleRate: sampleRate)
            }.value
            guard let self, self.listenGeneration == gen, !Task.isCancelled else { return }
            do {
                let result = try await client.transcribe(wavData: wav)
                guard self.listenGeneration == gen, !Task.isCancelled else { return }
                let cleanText = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanText.isEmpty {
                    handler?(cleanText)
                } else {
                    self.voiceErrorMessage = "没有听清刚才说的内容，请靠近麦克风再试一次。"
                }
            } catch is CancellationError {
                return
            } catch {
                guard self.listenGeneration == gen, !Task.isCancelled else { return }
                self.voiceErrorMessage = "语音转写失败：\(error.localizedDescription)"
            }
        }
        return true
    }

    /// Cancels active voice recording or in-flight transcription without sending any message.
    public func cancelListening() {
        listenGeneration += 1
        teardownAllListeningResources()
    }

    /// Full cleanup for view disappear / session teardown.
    public func shutdown() {
        cancelListening()
        stopSpeaking()
    }

    private func ensureMicrophoneAuthorized() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            if !granted {
                voiceErrorMessage = "未获得麦克风权限，请在「系统设置 → 隐私与安全性 → 麦克风」中允许小芽作业台访问麦克风。"
            }
            return granted
        case .denied, .restricted:
            voiceErrorMessage = "麦克风权限已关闭，请在「系统设置 → 隐私与安全性 → 麦克风」中开启。"
            return false
        @unknown default:
            return false
        }
    }

    private func beginPlatformWAVCapture(generation: Int) {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            voiceErrorMessage = "未检测到可用的麦克风输入设备。"
            teardownAllListeningResources()
            return
        }

        let buffer = PCMRecordingBuffer(sampleRate: format.sampleRate, maxSeconds: 30.0)
        Self.installPCMRecordingTap(on: inputNode, format: format, sink: buffer) { [weak self] rms in
            Task { @MainActor [weak self] in
                guard let self, self.isListening, self.listenGeneration == generation else { return }
                self.audioLevel = self.audioLevel * 0.55 + rms * 0.45
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            voiceErrorMessage = "无法启动麦克风录音：\(error.localizedDescription)"
            teardownAllListeningResources()
            return
        }

        self.audioEngine = engine
        self.recordingBuffer = buffer
        self.recordingSampleRate = format.sampleRate
        self.isListening = true
    }

    private func teardownCaptureEngineOnly() {
        isListening = false
        audioLevel = 0
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning {
                engine.stop()
            }
        }
        audioEngine = nil
        recordingBuffer = nil
    }

    private func teardownAllListeningResources() {
        teardownCaptureEngineOnly()
        isTranscribing = false
        transcribeTask?.cancel()
        transcribeTask = nil
        completionHandler = nil
        partialTranscript = ""
    }

    private nonisolated static func installPCMRecordingTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        sink: PCMRecordingBuffer,
        onRMS: @escaping @Sendable (Double) -> Void
    ) {
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            if let ch0 = buffer.floatChannelData?[0] {
                sink.append(pointer: ch0, count: Int(buffer.frameLength))
            }
            onRMS(computeNormalizedRMS(buffer))
        }
    }

    private nonisolated static func computeNormalizedRMS(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }
        var sumSquares: Float = 0
        for i in 0..<frameCount {
            let s = channelData[i]
            sumSquares += s * s
        }
        let rms = sqrt(sumSquares / Float(frameCount))
        return min(1.0, max(0.0, Double(rms) * 8.0))
    }
}

extension ExamCompanionVoiceEngine: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.activePlayer = nil
            let cont = self.playerFinishedContinuation
            self.playerFinishedContinuation = nil
            cont?.resume()
        }
    }

    nonisolated public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.activePlayer = nil
            let cont = self.playerFinishedContinuation
            self.playerFinishedContinuation = nil
            cont?.resume()
        }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let uid = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceId == uid else { return }
            self.activeUtteranceId = nil
            let cont = self.speechFinishedContinuation
            self.speechFinishedContinuation = nil
            cont?.resume()
        }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let uid = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceId == uid else { return }
            self.activeUtteranceId = nil
            let cont = self.speechFinishedContinuation
            self.speechFinishedContinuation = nil
            cont?.resume()
        }
    }
}
