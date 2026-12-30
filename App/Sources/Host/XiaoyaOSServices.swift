import AppKit
import AVFoundation
import Combine
import CryptoKit
import Foundation
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Unified Dabing Voice Player (15 Offline Clips + Disk LRU Cache + Metered AVAudioPlayer)

enum DabingVoiceCue: String, Sendable {
    case focusStart
    case distracted
    case interrupted
    case focusComplete
    case encourage
}

@MainActor
final class XiaoyaVoicePlayer: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = XiaoyaVoicePlayer()

    var enabled: Bool = true
    var isMutedForFocus: Bool = false

    private static let maxCacheBytes: Int64 = 30 * 1024 * 1024
    private static let maxCacheFiles: Int = 200
    private static let defaultVoiceCachePrefix = "dabing_default"
    private static let voiceScopeFilename = "resolved_voices.json"

    private var activeSound: NSSound?
    private var activePlayer: AVAudioPlayer?
    private var activeEngine: AVAudioEngine?
    private var activePlayerNode: AVAudioPlayerNode?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var activeUtteranceId: ObjectIdentifier?
    private var meterTimer: Task<Void, Never>?
    private var playbackWatchdog: Task<Void, Never>?
    private var onLevelCallback: ((Double) -> Void)?
    private var onFinishCallback: (() -> Void)?
    private var onInterruptedCallback: (() -> Void)?
    private var textToClip: [String: String] = [:]
    private var voiceScopeRegistry: PlatformVoiceScopeRegistry
    private let cacheDirectory: URL
    private let voiceScopeFileURL: URL

    private override init() {
        let dir = XiaoyaAppEnvironment.userDataDirectory
            .appendingPathComponent("DabingVoiceCache", isDirectory: true)
        let scopeURL = dir.appendingPathComponent(Self.voiceScopeFilename)
        self.cacheDirectory = dir
        self.voiceScopeFileURL = scopeURL
        self.voiceScopeRegistry = PlatformVoiceScopeRegistry.load(from: scopeURL)
        super.init()
        speechSynthesizer.delegate = self
        loadIndex()
    }

    private func loadIndex() {
        guard let url = resolveResourceURL(name: "pet_voice_index", ext: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        textToClip = map
    }

    var isPlaying: Bool {
        (activeSound?.isPlaying == true)
            || (activePlayer?.isPlaying == true)
            || (activePlayerNode?.isPlaying == true)
            || speechSynthesizer.isSpeaking
    }

    func stop() {
        let interrupted = onInterruptedCallback
        let finish = onFinishCallback
        let level = onLevelCallback
        meterTimer?.cancel()
        meterTimer = nil
        playbackWatchdog?.cancel()
        playbackWatchdog = nil
        onLevelCallback = nil
        onFinishCallback = nil
        onInterruptedCallback = nil
        activeSound?.stop()
        activeSound = nil
        activePlayer?.delegate = nil
        activePlayer?.stop()
        activePlayer = nil
        if let engine = activeEngine {
            engine.mainMixerNode.removeTap(onBus: 0)
            activePlayerNode?.stop()
            engine.stop()
        }
        activePlayerNode = nil
        activeEngine = nil
        activeUtteranceId = nil
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        level?(0)
        if let interrupted {
            interrupted()
        } else {
            finish?()
        }
    }

    func play(cue: DabingVoiceCue) {
        guard enabled && !isMutedForFocus else { return }
        let clipName: String
        switch cue {
        case .focusStart:
            clipName = ["pet_voice_01", "pet_voice_03", "pet_voice_08"].randomElement() ?? "pet_voice_03"
        case .distracted:
            clipName = ["pet_voice_06", "pet_voice_12"].randomElement() ?? "pet_voice_12"
        case .interrupted:
            clipName = "pet_voice_13"
        case .focusComplete:
            clipName = ["pet_voice_09", "pet_voice_10", "pet_voice_14"].randomElement() ?? "pet_voice_14"
        case .encourage:
            clipName = ["pet_voice_00", "pet_voice_02", "pet_voice_04", "pet_voice_05", "pet_voice_07", "pet_voice_11"].randomElement() ?? "pet_voice_00"
        }
        playClip(named: clipName)
    }

    func playIfIndexed(text: String) {
        guard enabled && !isMutedForFocus, let clipName = textToClip[text] else { return }
        playClip(named: clipName)
    }

    func cacheScope(forRole role: String, modelRevision: Int) -> String {
        voiceScopeRegistry.cacheScope(forRole: role, modelRevision: modelRevision)
    }

    func resolvedPlaybackSpeed(forRole role: String, modelRevision: Int) -> Float {
        voiceScopeRegistry.playbackSpeed(forRole: role, modelRevision: modelRevision)
    }

    func recordResolvedVoiceId(
        _ voiceId: String?,
        playbackSpeed: Float = 1.0,
        forRole role: String,
        modelRevision: Int,
        isFailover: Bool = false
    ) -> String {
        let outcome = voiceScopeRegistry.record(
            voiceId: voiceId,
            playbackSpeed: playbackSpeed,
            forRole: role,
            modelRevision: modelRevision,
            isFailover: isFailover
        )
        if outcome.changed {
            voiceScopeRegistry.save(to: voiceScopeFileURL)
        }
        return outcome.scope
    }

    func cachedAudioData(text: String, voiceId: String?) -> Data? {
        let key = cacheKey(text: text, voiceId: voiceId)
        for ext in ["mp3", "wav", "m4a"] {
            let url = cacheDirectory.appendingPathComponent("\(key).\(ext)")
            if FileManager.default.fileExists(atPath: url.path), let data = try? Data(contentsOf: url) {
                try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                return data
            }
        }
        return nil
    }

    func storeCachedAudio(_ data: Data, text: String, voiceId: String?, mimeType: String) {
        guard !data.isEmpty else { return }
        let ext: String
        if mimeType.contains("wav") {
            ext = "wav"
        } else if mimeType.contains("m4a") || mimeType.contains("mp4") {
            ext = "m4a"
        } else {
            ext = "mp3"
        }
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = cacheDirectory.appendingPathComponent("\(cacheKey(text: text, voiceId: voiceId)).\(ext)")
        try? data.write(to: url, options: .atomic)
        pruneCacheIfNeeded()
    }

    @discardableResult
    func playAudioData(
        _ data: Data,
        bypassFocusMute: Bool = false,
        volume: Float = 1.0,
        playbackRate: Float = 1.0,
        padLeadTailSilence: Bool = false,
        onLevel: @escaping (Double) -> Void = { _ in },
        onFinish: @escaping () -> Void = {},
        onInterrupted: (() -> Void)? = nil
    ) -> Bool {
        guard enabled && (bypassFocusMute || !isMutedForFocus) else {
            onLevel(0)
            if let onInterrupted { onInterrupted() } else { onFinish() }
            return false
        }
        stop()
        let clampedRate = min(1.3, max(0.7, playbackRate))
        let clampedVolume = max(0.0, min(1.0, volume))
        let needsRateShift = abs(clampedRate - 1.0) > 0.01

        // Use AVAudioEngine + AVAudioUnitTimePitch(overlap: 16.0) for pitch-preserved speed shifts
        // and clean lead/tail silence padding (avoids AVAudioPlayer.enableRate vocal distortion and
        // CoreAudio DAC wake-up clipping on short Chinese dictation words).
        if needsRateShift || padLeadTailSilence {
            if playAudioDataViaEngine(
                data,
                volume: clampedVolume,
                playbackRate: clampedRate,
                padLeadTailSilence: padLeadTailSilence,
                onLevel: onLevel,
                onFinish: onFinish,
                onInterrupted: onInterrupted
            ) {
                return true
            }
        }

        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.volume = clampedVolume
            player.isMeteringEnabled = true
            guard player.prepareToPlay(), player.play() else {
                NSLog("[XiaoyaVoicePlayer] AVAudioPlayer failed prepareToPlay/play (bytes=%d)", data.count)
                onLevel(0)
                if let onInterrupted { onInterrupted() } else { onFinish() }
                return false
            }
            activePlayer = player
            onLevelCallback = onLevel
            onFinishCallback = onFinish
            onInterruptedCallback = onInterrupted
            startMeteringLoop(for: player)
            let playerId = ObjectIdentifier(player)
            let watchdogSec = max(4.0, player.duration + 3.0)
            startPlaybackWatchdog(after: .seconds(watchdogSec)) { [weak self] in
                guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
                self.finishActivePlayer()
            }
            return true
        } catch {
            NSLog("[XiaoyaVoicePlayer] AVAudioPlayer init error: %@", error.localizedDescription)
            onLevel(0)
            if let onInterrupted { onInterrupted() } else { onFinish() }
            return false
        }
    }

    private func decodePCMBuffer(from data: Data, padLeadTailSilence: Bool) throws -> AVAudioPCMBuffer {
        let ext: String
        if data.prefix(4) == Data("RIFF".utf8) {
            ext = "wav"
        } else if data.count >= 8 && data[data.startIndex + 4 ..< data.startIndex + 8] == Data("ftyp".utf8) {
            ext = "m4a"
        } else {
            ext = "mp3"
        }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-voice-\(UUID().uuidString).\(ext)")
        try data.write(to: tmpURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let file = try AVAudioFile(forReading: tmpURL)
        let format = file.processingFormat
        let sourceFrames = AVAudioFrameCount(max(1, file.length))
        guard let rawBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: sourceFrames) else {
            throw NSError(domain: "XiaoyaVoicePlayer", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate PCM buffer"])
        }
        try file.read(into: rawBuffer)

        guard padLeadTailSilence,
              let srcChannels = rawBuffer.floatChannelData,
              rawBuffer.frameLength > 0 else {
            return rawBuffer
        }

        let sampleRate = max(8000.0, format.sampleRate)
        let leadFrames = AVAudioFrameCount((sampleRate * 0.045).rounded())
        let tailFrames = AVAudioFrameCount((sampleRate * 0.090).rounded())
        let totalFrames = leadFrames + rawBuffer.frameLength + tailFrames
        guard let padded = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames),
              let dstChannels = padded.floatChannelData else {
            return rawBuffer
        }
        padded.frameLength = totalFrames
        let chCount = Int(format.channelCount)
        let srcCount = Int(rawBuffer.frameLength)
        let leadCount = Int(leadFrames)
        let totalCount = Int(totalFrames)
        for ch in 0..<chCount {
            dstChannels[ch].initialize(repeating: 0, count: totalCount)
            dstChannels[ch].advanced(by: leadCount).update(from: srcChannels[ch], count: srcCount)
        }
        return padded
    }

    private func playAudioDataViaEngine(
        _ data: Data,
        volume: Float,
        playbackRate: Float,
        padLeadTailSilence: Bool,
        onLevel: @escaping (Double) -> Void,
        onFinish: @escaping () -> Void,
        onInterrupted: (() -> Void)? = nil
    ) -> Bool {
        do {
            let buffer = try decodePCMBuffer(from: data, padLeadTailSilence: padLeadTailSilence)
            guard buffer.frameLength > 0 else { return false }

            let engine = AVAudioEngine()
            let playerNode = AVAudioPlayerNode()
            engine.attach(playerNode)

            let needsRateShift = abs(playbackRate - 1.0) > 0.01
            if needsRateShift {
                let timePitch = AVAudioUnitTimePitch()
                timePitch.rate = playbackRate
                timePitch.pitch = 0
                timePitch.overlap = 16.0
                engine.attach(timePitch)
                engine.connect(playerNode, to: timePitch, format: buffer.format)
                engine.connect(timePitch, to: engine.mainMixerNode, format: buffer.format)
            } else {
                engine.connect(playerNode, to: engine.mainMixerNode, format: buffer.format)
            }
            engine.mainMixerNode.outputVolume = volume

            let nodeId = ObjectIdentifier(playerNode)
            Self.installMeteringTap(on: engine.mainMixerNode) { [weak self] normalized in
                Task { @MainActor [weak self] in
                    guard let self, let active = self.activePlayerNode, ObjectIdentifier(active) == nodeId else { return }
                    self.onLevelCallback?(normalized)
                }
            }

            try engine.start()
            activeEngine = engine
            activePlayerNode = playerNode
            onLevelCallback = onLevel
            onFinishCallback = onFinish
            onInterruptedCallback = onInterrupted

            playerNode.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let active = self.activePlayerNode, ObjectIdentifier(active) == nodeId else { return }
                    self.finishActiveEngine()
                }
            }
            playerNode.play()

            let sampleRate = max(1.0, buffer.format.sampleRate)
            let expectedSec = (Double(buffer.frameLength) / sampleRate) / Double(playbackRate)
            let watchdogSec = max(4.0, expectedSec + 3.0)
            startPlaybackWatchdog(after: .seconds(watchdogSec)) { [weak self] in
                guard let self, let active = self.activePlayerNode, ObjectIdentifier(active) == nodeId else { return }
                self.finishActiveEngine()
            }
            return true
        } catch {
            NSLog("[XiaoyaVoicePlayer] AVAudioEngine playback failed, falling back to AVAudioPlayer: %@", error.localizedDescription)
            return false
        }
    }

    nonisolated private static func installMeteringTap(
        on mixerNode: AVAudioMixerNode,
        onNormalizedLevel: @escaping @Sendable (Double) -> Void
    ) {
        let mixerFormat = mixerNode.outputFormat(forBus: 0)
        guard mixerFormat.channelCount > 0 && mixerFormat.sampleRate > 0 else { return }
        mixerNode.installTap(onBus: 0, bufferSize: 1024, format: mixerFormat) { tapBuffer, _ in
            guard let channelData = tapBuffer.floatChannelData else { return }
            let count = Int(tapBuffer.frameLength)
            guard count > 0 else { return }
            let samples = channelData[0]
            var sumSq: Float = 0
            for i in 0..<count {
                let s = samples[i]
                sumSq += s * s
            }
            let rms = sqrt(sumSq / Float(count))
            let db = rms > 0.00001 ? 20.0 * log10(Double(rms)) : -60.0
            let normalized = min(1.0, max(0.0, (db + 46.0) / 36.0))
            onNormalizedLevel(normalized)
        }
    }

    private func finishActiveEngine() {
        let finish = onFinishCallback
        let level = onLevelCallback
        meterTimer?.cancel()
        meterTimer = nil
        playbackWatchdog?.cancel()
        playbackWatchdog = nil
        if let engine = activeEngine {
            engine.mainMixerNode.removeTap(onBus: 0)
            activePlayerNode?.stop()
            engine.stop()
        }
        activePlayerNode = nil
        activeEngine = nil
        onLevelCallback = nil
        onFinishCallback = nil
        onInterruptedCallback = nil
        level?(0)
        finish?()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.finishActivePlayer()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.finishActivePlayer()
        }
    }

    @discardableResult
    func speakSystemFallback(
        _ text: String,
        bypassFocusMute: Bool = false,
        rateFactor: Float = 0.94,
        pitchMultiplier: Float = 1.0,
        volume: Float = 1.0,
        onLevel: @escaping (Double) -> Void = { _ in },
        onFinish: @escaping () -> Void = {},
        onInterrupted: (() -> Void)? = nil
    ) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, enabled && (bypassFocusMute || !isMutedForFocus) else {
            onLevel(0)
            if let onInterrupted { onInterrupted() } else { onFinish() }
            return false
        }
        stop()
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = Self.preferredChineseVoice()
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * rateFactor
        utterance.pitchMultiplier = pitchMultiplier
        utterance.volume = max(0.0, min(1.0, volume))
        let utteranceId = ObjectIdentifier(utterance)
        activeUtteranceId = utteranceId
        onLevelCallback = onLevel
        onFinishCallback = onFinish
        onInterruptedCallback = onInterrupted
        startSimulatedSpeechMeteringLoop(utteranceId: utteranceId)
        let watchdogSec = max(8.0, Double(trimmed.count) * 0.45 + 4.0)
        startPlaybackWatchdog(after: .seconds(watchdogSec)) { [weak self] in
            guard let self, self.activeUtteranceId == utteranceId else { return }
            NSLog("[XiaoyaVoicePlayer] AVSpeechSynthesizer watchdog elapsed, forcing finish")
            if self.speechSynthesizer.isSpeaking {
                self.speechSynthesizer.stopSpeaking(at: .immediate)
            }
            self.finishActiveSpeech()
        }
        speechSynthesizer.speak(utterance)
        return true
    }

    private func startPlaybackWatchdog(after duration: Duration, onTimeout: @escaping @MainActor () -> Void) {
        playbackWatchdog?.cancel()
        playbackWatchdog = Task { @MainActor in
            do {
                try await Task.sleep(for: duration)
            } catch {
                return
            }
            onTimeout()
        }
    }

    private static let roboticVoiceNames: Set<String> = [
        "eddy", "flo", "grandma", "grandpa", "reed", "rocko", "sandy", "shelley",
    ]

    private static func isRoboticSystemVoice(_ voice: AVSpeechSynthesisVoice) -> Bool {
        let idLower = voice.identifier.lowercased()
        if idLower.contains("eloquence") || idLower.contains("speech.synthesis.voice") {
            return true
        }
        let nameHead = voice.name.lowercased().split(separator: " ").first.map(String.init) ?? ""
        return roboticVoiceNames.contains(nameHead)
    }

    private static func preferredChineseVoice() -> AVSpeechSynthesisVoice? {
        let allZh = AVSpeechSynthesisVoice.speechVoices().filter {
            let lang = $0.language.lowercased()
            return lang.hasPrefix("zh-cn") || lang == "zh_cn"
        }
        let natural = allZh.filter { !isRoboticSystemVoice($0) }
        let candidates = natural.isEmpty ? allZh : natural
        if let siri = candidates.first(where: { $0.identifier.lowercased().contains("siri") && $0.quality == .premium }) {
            return siri
        }
        if let premium = candidates.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let siriEnhanced = candidates.first(where: { $0.identifier.lowercased().contains("siri") }) {
            return siriEnhanced
        }
        if let enhanced = candidates.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        if let tingting = candidates.first(where: { $0.name.lowercased().contains("tingting") || $0.name.contains("婷婷") }) {
            return tingting
        }
        return candidates.first ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finishedId = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceId == finishedId else { return }
            self.finishActiveSpeech()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelledId = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.activeUtteranceId == cancelledId else { return }
            self.finishActiveSpeech()
        }
    }

    private func startSimulatedSpeechMeteringLoop(utteranceId: ObjectIdentifier) {
        meterTimer?.cancel()
        meterTimer = Task { @MainActor [weak self] in
            var phase = 0.0
            while !Task.isCancelled {
                guard let self, self.activeUtteranceId == utteranceId else { break }
                phase += 0.34
                let pulse = 0.32 + abs(sin(phase)) * 0.42 + abs(sin(phase * 1.7)) * 0.22
                self.onLevelCallback?(min(1.0, max(0.0, pulse)))
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func finishActiveSpeech() {
        let finish = onFinishCallback
        let level = onLevelCallback
        meterTimer?.cancel()
        meterTimer = nil
        playbackWatchdog?.cancel()
        playbackWatchdog = nil
        activeUtteranceId = nil
        onLevelCallback = nil
        onFinishCallback = nil
        onInterruptedCallback = nil
        level?(0)
        finish?()
    }

    private func startMeteringLoop(for player: AVAudioPlayer) {
        meterTimer?.cancel()
        meterTimer = Task { @MainActor [weak self, weak player] in
            while !Task.isCancelled {
                guard let self, let player, self.activePlayer === player, player.isPlaying else { break }
                player.updateMeters()
                let power = Double(player.averagePower(forChannel: 0))
                let normalized = min(1.0, max(0.0, (power + 46.0) / 36.0))
                self.onLevelCallback?(normalized)
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func finishActivePlayer() {
        let finish = onFinishCallback
        let level = onLevelCallback
        meterTimer?.cancel()
        meterTimer = nil
        playbackWatchdog?.cancel()
        playbackWatchdog = nil
        activePlayer?.delegate = nil
        activePlayer = nil
        onLevelCallback = nil
        onFinishCallback = nil
        onInterruptedCallback = nil
        level?(0)
        finish?()
    }

    private func cacheKey(text: String, voiceId: String?) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = (voiceId?.isEmpty == false) ? voiceId! : Self.defaultVoiceCachePrefix
        let digest = SHA256.hash(data: Data("\(scope):\(normalized)".utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func pruneCacheIfNeeded() {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        struct Entry {
            let url: URL
            let modified: Date
            let size: Int64
        }

        var entries: [Entry] = urls.compactMap { url in
            guard url.lastPathComponent != Self.voiceScopeFilename,
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                return nil
            }
            return Entry(
                url: url,
                modified: values.contentModificationDate ?? .distantPast,
                size: Int64(values.fileSize ?? 0)
            )
        }
        entries.sort { $0.modified < $1.modified }

        var totalBytes = entries.reduce(Int64(0)) { $0 + $1.size }
        var remainingCount = entries.count
        for entry in entries {
            if totalBytes <= Self.maxCacheBytes && remainingCount <= Self.maxCacheFiles {
                break
            }
            try? FileManager.default.removeItem(at: entry.url)
            totalBytes -= entry.size
            remainingCount -= 1
        }
    }

    private func playClip(named clipName: String) {
        guard let url = resolveResourceURL(name: clipName, ext: "wav"),
              let sound = NSSound(contentsOf: url, byReference: true) else {
            return
        }
        stop()
        activeSound = sound
        sound.play()
    }

    private func resolveResourceURL(name: String, ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "PetVoices") {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: ext)
    }
}

// MARK: - Gentle Synthesized Rest Alarm Chime (Zero External Asset Dependency)

@MainActor
final class FocusRestChimePlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = FocusRestChimePlayer()

    private var activePlayer: AVAudioPlayer?
    private var activeFallbackSound: NSSound?
    private var finishCallback: (() -> Void)?
    private var watchdogTask: Task<Void, Never>?
    private lazy var cachedRoundOneBellWAV: Data = XiaoyaAIWAVEncoder.makeBrightSchoolBellRestAlarmWAV()
    private lazy var cachedEscalatedPulseWAV: Data = XiaoyaAIWAVEncoder.makeUrgentPulseRestAlarmWAV()

    private override init() {
        super.init()
    }

    func stop() {
        finishCallback = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        activePlayer?.delegate = nil
        activePlayer?.stop()
        activePlayer = nil
        activeFallbackSound?.stop()
        activeFallbackSound = nil
    }

    func play(round: Int = 1, volume: Float? = nil, onFinish: @escaping () -> Void = {}) {
        stop()
        let isEscalated = round >= 2
        let wav = isEscalated ? cachedEscalatedPulseWAV : cachedRoundOneBellWAV
        let resolvedVolume: Float = volume ?? (round >= 3 ? 1.0 : (isEscalated ? 0.98 : 0.94))
        if !wav.isEmpty, let player = try? AVAudioPlayer(data: wav) {
            player.delegate = self
            player.volume = max(0.0, min(1.0, resolvedVolume))
            if player.prepareToPlay(), player.play() {
                activePlayer = player
                finishCallback = onFinish
                let playerId = ObjectIdentifier(player)
                let watchdogSec = max(2.2, player.duration + 0.8)
                watchdogTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(Int(watchdogSec * 1000)))
                    guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
                    self.completeActivePlayer()
                }
                return
            }
        }
        if let sound = NSSound(named: NSSound.Name("Glass")) ?? NSSound(named: NSSound.Name("Ping")) {
            activeFallbackSound = sound
            finishCallback = onFinish
            sound.play()
            watchdogTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard let self, !Task.isCancelled else { return }
                let cb = self.finishCallback
                self.finishCallback = nil
                self.activeFallbackSound = nil
                cb?()
            }
        } else {
            NSSound.beep()
            onFinish()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.completeActivePlayer()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let playerId = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let active = self.activePlayer, ObjectIdentifier(active) == playerId else { return }
            self.completeActivePlayer()
        }
    }

    private func completeActivePlayer() {
        let cb = finishCallback
        finishCallback = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        activePlayer?.delegate = nil
        activePlayer = nil
        cb?()
    }
}

// MARK: - Tactile Homework Block Tower Sound Player (Zero External Asset Dependency)

@MainActor
final class HomeworkBlockSoundPlayer {
    static let shared = HomeworkBlockSoundPlayer()

    enum Effect {
        case drop
        case clear
        case allCleared
    }

    private lazy var dropWAV: Data = XiaoyaAIWAVEncoder.makeHomeworkBlockDropWAV()
    private lazy var clearWAV: Data = XiaoyaAIWAVEncoder.makeHomeworkBlockClearWAV()
    private lazy var allClearedWAV: Data = XiaoyaAIWAVEncoder.makeHomeworkAllClearedWAV()
    private var activePlayers: [AVAudioPlayer] = []

    private init() {}

    func play(_ effect: Effect) {
        guard XiaoyaVoicePlayer.shared.enabled && !XiaoyaVoicePlayer.shared.isMutedForFocus else { return }
        let data: Data
        let volume: Float
        switch effect {
        case .drop:
            data = dropWAV
            volume = 0.62
        case .clear:
            data = clearWAV
            volume = 0.78
        case .allCleared:
            data = allClearedWAV
            volume = 0.85
        }
        guard !data.isEmpty, let player = try? AVAudioPlayer(data: data) else { return }
        activePlayers.removeAll { !$0.isPlaying }
        if activePlayers.count >= 4 {
            activePlayers.removeFirst().stop()
        }
        player.volume = volume
        if player.prepareToPlay(), player.play() {
            activePlayers.append(player)
        }
    }
}

// MARK: - OS-Level Focus Session Service (Shared by Focus Widget & Phone Remote Control)

enum FocusSessionScreen: Equatable, Sendable {
    case setup
    case active
    case review
    case resting
    case restComplete
}

struct FocusSessionSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    let startMs: Double
    let endMs: Double
    let state: FocusClockState

    init(id: UUID = UUID(), startMs: Double, endMs: Double, state: FocusClockState) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.state = state
    }

    var durationMs: Double { max(0, endMs - startMs) }
}

struct FocusSessionTotals: Equatable, Sendable {
    let focusMs: Double
    let distractedMs: Double
    let interruptedMs: Double
    let totalMs: Double
    let longestFocusMs: Double
    let distractionCount: Int

    var focusPercent: Int {
        guard totalMs > 1 else { return 100 }
        return Int(round(min(1.0, max(0.0, focusMs / totalMs)) * 100.0))
    }
}

struct FocusSessionRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let goal: String
    let targetMinutes: Int
    let timerMode: FocusTimerMode
    let segments: [FocusSessionSegment]
    let totals: FocusSessionTotals
    let energyCells: Int
    let earnedStars: Int
    let homeworkTaskId: String?

    init(
        id: UUID = UUID(),
        goal: String,
        targetMinutes: Int,
        timerMode: FocusTimerMode = .countdown,
        segments: [FocusSessionSegment],
        totals: FocusSessionTotals,
        energyCells: Int,
        earnedStars: Int,
        homeworkTaskId: String? = nil
    ) {
        self.id = id
        self.goal = goal
        self.targetMinutes = targetMinutes
        self.timerMode = timerMode
        self.segments = segments
        self.totals = totals
        self.energyCells = energyCells
        self.earnedStars = earnedStars
        self.homeworkTaskId = homeworkTaskId
    }
}

struct FocusRemoteCommand: Equatable, Sendable {
    let commandId: String
    let action: String      // "start_focus" | "focus" | "distracted" | "interrupted" | "wait" | "finish" | "abort" | "encourage"
    let goal: String?
    let minutes: Int?
    let message: String?
}

@MainActor
final class FocusSessionService: ObservableObject {
    static let misTapMergeMs: Double = 3_000.0
    static let maxEnergyBuckets = 60
    static let bucketMs: Double = 60_000.0
    static let minBucketMs: Double = 25_000.0

    let companion = FocusCompanion()

    @Published var screen: FocusSessionScreen = .setup {
        didSet {
            if oldValue == .active, screen != .active {
                companion.stop()
                isImmersivePresented = false
            }
            if oldValue == .review, screen != .review {
                if isRestPromptPresented {
                    isRestPromptPresented = false
                    onRestPromptDismissed?()
                }
            }
            if oldValue == .resting, screen != .resting {
                isRestImmersivePresented = false
            }
            if oldValue == .restComplete, screen != .restComplete {
                isRestAlarmOverlayPresented = false
            }
        }
    }
    @Published var isImmersivePresented: Bool = false
    @Published var isRestImmersivePresented: Bool = false
    @Published var isStandbyClockPresented: Bool = false
    @Published var isRestPromptPresented: Bool = false
    @Published var isRestAlarmOverlayPresented: Bool = false
    @Published var restMinutes: Int = FocusRestAlarmRules.defaultMinutes {
        didSet {
            let clamped = FocusRestAlarmRules.clampedMinutes(restMinutes)
            if restMinutes != clamped {
                restMinutes = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.restMinutesKey)
        }
    }
    @Published var restAlarmMuted: Bool = false
    @Published private(set) var restAlarmRound: Int = 0
    @Published private(set) var restEndDate: Date? = nil
    @Published private(set) var restTotalMs: Double = 0
    @Published var overtimePulseNonce: Int = 0
    @Published var timerMode: FocusTimerMode = .countdown
    @Published var focusMinutes: Int = 25
    @Published var focusTag: String = "专注学习"
    @Published var activeHomeworkTaskId: String? = nil
    @Published var soundEnabled: Bool = false
    @Published var currentState: FocusClockState = .focus
    @Published var closedSegments: [FocusSessionSegment] = []
    @Published var lastRecord: FocusSessionRecord? = nil
    @Published var todayRounds: Int = 0
    @Published var todayEnergy: Int = 0
    @Published var standbyAutoEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(standbyAutoEnabled, forKey: Self.standbyAutoKey)
        }
    }
    @Published var standbyIdleMinutes: Int = 5 {
        didSet {
            let clamped = max(1, min(60, standbyIdleMinutes))
            if standbyIdleMinutes != clamped {
                standbyIdleMinutes = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.standbyIdleMinutesKey)
        }
    }
    @Published private(set) var standbyDismissedAt: Date = .distantPast

    static let standbyIdlePresets = [3, 5, 10, 15]

    private var sessionStartUptime: TimeInterval = 0
    private var segmentStartMs: Double = 0
    private var overtimeNotified: Bool = false
    private var overtimeMonitorTask: Task<Void, Never>?
    private var restMonitorTask: Task<Void, Never>?
    private var restAlarmReminderTask: Task<Void, Never>?

    var onSessionCompleted: ((FocusSessionRecord) -> Void)?
    var onSessionFinished: ((FocusSessionRecord) -> Void)?
    var onHomeworkFocusCompleted: ((String, String, Int) -> Void)?
    var onMarkHomeworkCompleted: ((String) -> Void)?
    var isHomeworkTaskPending: ((String) -> Bool)?
    var onStateChanged: ((FocusClockState, String, Bool) -> Void)?
    var onRestPromptPresented: ((FocusSessionRecord) -> Void)?
    var onRestPromptDismissed: (() -> Void)?
    var onRestStarted: ((Int) -> Void)?
    var onRestAlarmTriggered: ((Int) -> Void)?
    var onRestAlarmMuted: (() -> Void)?
    var onRestEnded: (() -> Void)?
    var onShouldDeferRestAlarmRound: (() -> Bool)?

    private static let dateKey = "xiaoya.focusService.todayDate"
    private static let roundsKey = "xiaoya.focusService.todayRounds"
    private static let energyKey = "xiaoya.focusService.todayEnergy"
    private static let standbyAutoKey = "xiaoya.focusService.standbyAutoEnabled"
    private static let standbyIdleMinutesKey = "xiaoya.focusService.standbyIdleMinutes"
    private static let restMinutesKey = "xiaoya.focusService.restMinutes"

    init() {
        if UserDefaults.standard.object(forKey: Self.standbyAutoKey) != nil {
            self.standbyAutoEnabled = UserDefaults.standard.bool(forKey: Self.standbyAutoKey)
        }
        let savedIdle = UserDefaults.standard.integer(forKey: Self.standbyIdleMinutesKey)
        if (1...60).contains(savedIdle) {
            self.standbyIdleMinutes = savedIdle
        }
        let savedRest = UserDefaults.standard.integer(forKey: Self.restMinutesKey)
        if (FocusRestAlarmRules.minMinutes...FocusRestAlarmRules.maxMinutes).contains(savedRest) {
            self.restMinutes = savedRest
        }
        loadTodayStats()
    }

    var targetMs: Double {
        Double(max(1, focusMinutes)) * 60_000.0
    }

    var isImmersiveActive: Bool {
        screen == .active && isImmersivePresented
    }

    var isRestImmersiveActive: Bool {
        screen == .resting && isRestImmersivePresented
    }

    var isResting: Bool {
        screen == .resting
    }

    var isRestAlarmActive: Bool {
        screen == .restComplete && isRestAlarmOverlayPresented
    }

    var isDarkStagePresented: Bool {
        isImmersiveActive || isRestImmersiveActive || isStandbyClockPresented
    }

    func presentImmersive() {
        guard screen == .active else { return }
        isStandbyClockPresented = false
        if !isImmersivePresented {
            isImmersivePresented = true
        }
    }

    func minimizeImmersive() {
        if isImmersivePresented {
            isImmersivePresented = false
        }
    }

    func presentRestImmersive() {
        guard screen == .resting else { return }
        isStandbyClockPresented = false
        if !isRestImmersivePresented {
            isRestImmersivePresented = true
        }
    }

    func minimizeRestImmersive() {
        if isRestImmersivePresented {
            isRestImmersivePresented = false
        }
    }

    func presentStandbyClock() {
        if screen == .active {
            presentImmersive()
            return
        }
        if screen == .resting {
            presentRestImmersive()
            return
        }
        guard screen != .restComplete, !isRestPromptPresented else { return }
        if !isStandbyClockPresented {
            isStandbyClockPresented = true
        }
    }

    func dismissStandbyClock() {
        if isStandbyClockPresented {
            isStandbyClockPresented = false
            standbyDismissedAt = Date()
        }
    }

    func currentElapsedMs() -> Double {
        guard screen == .active else { return 0 }
        return max(0, (ProcessInfo.processInfo.systemUptime - sessionStartUptime) * 1000.0)
    }

    func currentRestRemainingMs(now: Date = Date()) -> Double {
        guard screen == .resting, let endDate = restEndDate else { return 0 }
        return FocusRestAlarmRules.remainingMs(endDate: endDate, now: now)
    }

    func currentRestProgress(now: Date = Date()) -> Double {
        guard screen == .resting else { return 0 }
        return FocusRestAlarmRules.progressFraction(
            totalDurationMs: restTotalMs,
            remainingMs: currentRestRemainingMs(now: now)
        )
    }

    func buildLiveSegments(elapsedMs: Double) -> [FocusSessionSegment] {
        var result = closedSegments
        if elapsedMs > segmentStartMs {
            result.append(FocusSessionSegment(startMs: segmentStartMs, endMs: elapsedMs, state: currentState))
        }
        return result
    }

    func start(
        goal: String? = nil,
        minutes: Int? = nil,
        mode: FocusTimerMode? = nil,
        homeworkTaskId: String? = nil
    ) {
        if screen == .active {
            let sameGoal = goal.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)) == focusTag } ?? true
            if activeHomeworkTaskId == homeworkTaskId && (homeworkTaskId != nil || sameGoal) {
                switchState(to: .focus)
                presentImmersive()
                return
            }
            // Settle the existing segments with their original task before replacing them.
            finishAndReview()
        }
        clearRestRuntimeState(notifyEnded: screen == .resting || screen == .restComplete)
        companion.stop()
        activeHomeworkTaskId = homeworkTaskId
        if let mode {
            timerMode = (mode == .alarm) ? .countdown : mode
        } else if timerMode == .alarm {
            timerMode = .countdown
        }
        if let goal {
            let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                focusTag = String(trimmed.prefix(16))
            }
        }
        if let minutes, (1...180).contains(minutes) {
            focusMinutes = minutes
        }
        sessionStartUptime = ProcessInfo.processInfo.systemUptime
        currentState = .focus
        segmentStartMs = 0
        closedSegments = []
        overtimeNotified = false
        isStandbyClockPresented = false
        isRestPromptPresented = false
        screen = .active
        isImmersivePresented = true
        XiaoyaVoicePlayer.shared.stop()
        XiaoyaVoicePlayer.shared.isMutedForFocus = true
        if timerMode == .countdown {
            startOvertimeMonitor()
        } else {
            overtimeMonitorTask?.cancel()
            overtimeMonitorTask = nil
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        onStateChanged?(.focus, focusTag, true)
    }

    func switchState(to nextState: FocusClockState) {
        guard screen == .active, nextState != currentState else { return }
        let endMs = currentElapsedMs()

        if (endMs - segmentStartMs) < Self.misTapMergeMs && !closedSegments.isEmpty {
            if let prev = closedSegments.last, prev.state == nextState {
                closedSegments.removeLast()
                segmentStartMs = prev.startMs
            }
        } else if endMs > segmentStartMs {
            closedSegments.append(FocusSessionSegment(startMs: segmentStartMs, endMs: endMs, state: currentState))
            segmentStartMs = endMs
        }

        currentState = nextState
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        onStateChanged?(nextState, focusTag, true)
    }

    func toggleFocusDistractedQuickly() {
        switchState(to: currentState == .focus ? .distracted : .focus)
    }

    /// 专注进行中无缝切换「倒计时 ↔ 正计时」：
    /// 保留已走时长、专注/走神分段、当前状态、关联作业与伴学观察，不打断走时。
    func switchActiveTimerMode(to nextMode: FocusTimerMode) {
        guard screen == .active else { return }
        let resolved: FocusTimerMode = (nextMode == .alarm) ? .countdown : nextMode
        guard resolved != timerMode else { return }

        timerMode = resolved
        if resolved == .countdown {
            let elapsedMs = currentElapsedMs()
            if elapsedMs >= targetMs {
                overtimeNotified = true
                overtimeMonitorTask?.cancel()
                overtimeMonitorTask = nil
            } else {
                overtimeNotified = false
                startOvertimeMonitor()
            }
        } else {
            overtimeMonitorTask?.cancel()
            overtimeMonitorTask = nil
            overtimeNotified = false
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    @discardableResult
    func finishAndReview() -> FocusSessionRecord {
        overtimeMonitorTask?.cancel()
        clearRestRuntimeState(notifyEnded: false)
        let endMs = currentElapsedMs()
        let finalSegments = buildLiveSegments(elapsedMs: endMs)
        let totals = Self.summarize(segments: finalSegments)
        let energyCells = Self.computeEnergyCells(segments: finalSegments, totalMs: totals.totalMs)
        let focusMinutesEarned = max(1, Int(round(totals.focusMs / 60_000.0)))
        let earnedStars = totals.focusMs >= 30_000 ? (focusMinutesEarned >= 10 ? 2 : 1) : 0
        let linkedHomeworkTaskId = activeHomeworkTaskId
        activeHomeworkTaskId = nil

        let record = FocusSessionRecord(
            goal: focusTag,
            targetMinutes: timerMode == .countdown ? focusMinutes : 0,
            timerMode: timerMode,
            segments: finalSegments,
            totals: totals,
            energyCells: energyCells,
            earnedStars: earnedStars,
            homeworkTaskId: linkedHomeworkTaskId
        )
        lastRecord = record
        isImmersivePresented = false
        isStandbyClockPresented = false
        standbyDismissedAt = Date()
        screen = .review

        if totals.totalMs >= 10_000 {
            recordTodayStats(energyCells: energyCells)
        }
        XiaoyaVoicePlayer.shared.stop()
        XiaoyaVoicePlayer.shared.isMutedForFocus = false
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)

        if totals.focusMs >= 30_000, let taskId = linkedHomeworkTaskId {
            onHomeworkFocusCompleted?(taskId, record.id.uuidString, focusMinutesEarned)
        }
        onSessionFinished?(record)
        if totals.focusMs >= 30_000 {
            onSessionCompleted?(record)
        }
        isRestPromptPresented = true
        return record
    }

    func openRestPromptManually() {
        guard screen == .review || screen == .setup else { return }
        isStandbyClockPresented = false
        isRestPromptPresented = true
    }

    func dismissRestPrompt() {
        let wasPresented = isRestPromptPresented
        isRestPromptPresented = false
        if screen == .review {
            screen = .setup
        }
        standbyDismissedAt = Date()
        if wasPresented {
            onRestPromptDismissed?()
        }
    }

    func startRest(minutes: Int? = nil, persistPreference: Bool = true) {
        let chosen = FocusRestAlarmRules.clampedMinutes(minutes ?? restMinutes)
        if persistPreference {
            restMinutes = chosen
        }
        overtimeMonitorTask?.cancel()
        overtimeMonitorTask = nil
        clearRestRuntimeState(notifyEnded: false)
        companion.stop()
        XiaoyaVoicePlayer.shared.stop()
        XiaoyaVoicePlayer.shared.isMutedForFocus = false

        let durationMs = Double(chosen) * 60_000.0
        restTotalMs = durationMs
        restEndDate = Date().addingTimeInterval(Double(chosen) * 60.0)
        restAlarmMuted = false
        restAlarmRound = 0
        isRestPromptPresented = false
        isRestAlarmOverlayPresented = false
        isImmersivePresented = false
        isStandbyClockPresented = false
        screen = .resting
        isRestImmersivePresented = true

        startRestMonitor()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        onRestStarted?(chosen)
    }

    func extendRest(byMinutes addMinutes: Int = FocusRestAlarmRules.snoozeMinutes) {
        if screen == .resting, let endDate = restEndDate {
            let now = Date()
            let updated = FocusRestAlarmRules.extendedRestWindow(
                currentEndDate: endDate,
                currentTotalMs: restTotalMs,
                now: now,
                addMinutes: addMinutes
            )
            restEndDate = updated.endDate
            restTotalMs = updated.totalDurationMs
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            return
        }
        if screen == .restComplete {
            startRest(minutes: addMinutes, persistPreference: false)
        }
    }

    func cancelRest() {
        let wasActiveRest = (screen == .resting || screen == .restComplete)
        isRestPromptPresented = false
        isStandbyClockPresented = false
        standbyDismissedAt = Date()
        screen = .setup
        clearRestRuntimeState(notifyEnded: wasActiveRest)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    var pendingLastHomeworkTaskId: String? {
        guard let hwId = lastRecord?.homeworkTaskId else { return nil }
        return isHomeworkTaskPending?(hwId) == true ? hwId : nil
    }

    func returnToFocusFromRest(mode: FocusTimerMode? = nil) {
        start(mode: mode, homeworkTaskId: pendingLastHomeworkTaskId)
    }

    func muteRestAlarm() {
        guard screen == .restComplete else { return }
        restAlarmMuted = true
        restAlarmReminderTask?.cancel()
        restAlarmReminderTask = nil
        FocusRestChimePlayer.shared.stop()
        XiaoyaVoicePlayer.shared.stop()
        onRestAlarmMuted?()
    }

    func abort() {
        overtimeMonitorTask?.cancel()
        clearRestRuntimeState(notifyEnded: screen == .resting || screen == .restComplete)
        activeHomeworkTaskId = nil
        XiaoyaVoicePlayer.shared.stop()
        XiaoyaVoicePlayer.shared.isMutedForFocus = false
        isImmersivePresented = false
        isStandbyClockPresented = false
        isRestPromptPresented = false
        standbyDismissedAt = Date()
        screen = .setup
        closedSegments = []
        segmentStartMs = 0
        currentState = .focus
        overtimeNotified = false
        onStateChanged?(.focus, focusTag, false)
    }

    private func startRestMonitor() {
        restMonitorTask?.cancel()
        restMonitorTask = Task { @MainActor [weak self] in
            while let self, self.screen == .resting, !Task.isCancelled {
                if let endDate = self.restEndDate, Date() >= endDate {
                    self.triggerRestCompleteAndRing()
                    break
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func triggerRestCompleteAndRing() {
        restMonitorTask?.cancel()
        restMonitorTask = nil
        restEndDate = nil
        restAlarmMuted = false
        restAlarmRound = 0
        isRestImmersivePresented = false
        isStandbyClockPresented = false
        standbyDismissedAt = Date()
        screen = .restComplete
        isRestAlarmOverlayPresented = true
        NSApp.activate(ignoringOtherApps: true)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)

        restAlarmReminderTask?.cancel()
        restAlarmReminderTask = Task { @MainActor [weak self] in
            for round in 1...FocusRestAlarmRules.maxReminderRounds {
                guard let self, !Task.isCancelled, self.screen == .restComplete, !self.restAlarmMuted else {
                    return
                }
                // Wait quietly if Dabing is currently listening for or recognizing the child's voice reply.
                while self.onShouldDeferRestAlarmRound?() == true {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled, self.screen == .restComplete, !self.restAlarmMuted else {
                        return
                    }
                }
                self.restAlarmRound = round
                self.onRestAlarmTriggered?(round)
                if round < FocusRestAlarmRules.maxReminderRounds {
                    try? await Task.sleep(for: .milliseconds(Int(FocusRestAlarmRules.reminderIntervalSeconds * 1000)))
                }
            }
        }
    }

    private func clearRestRuntimeState(notifyEnded: Bool) {
        restMonitorTask?.cancel()
        restMonitorTask = nil
        restAlarmReminderTask?.cancel()
        restAlarmReminderTask = nil
        restEndDate = nil
        restTotalMs = 0
        restAlarmMuted = false
        restAlarmRound = 0
        isRestImmersivePresented = false
        isRestAlarmOverlayPresented = false
        FocusRestChimePlayer.shared.stop()
        if notifyEnded {
            onRestEnded?()
        }
    }

    func applyRemoteCommand(_ cmd: FocusRemoteCommand) {
        switch cmd.action.lowercased() {
        case "start", "start_focus":
            start(goal: cmd.goal, minutes: cmd.minutes)
        case "focus", "resume":
            if screen == .active {
                switchState(to: .focus)
            } else {
                start(goal: cmd.goal, minutes: cmd.minutes)
            }
        case "distracted":
            if screen == .active { switchState(to: .distracted) }
        case "interrupted", "wait", "pause":
            if screen == .active { switchState(to: .interrupted) }
        case "finish", "stop", "complete":
            if screen == .active { _ = finishAndReview() }
        case "abort", "cancel":
            if screen == .active { abort() }
        case "encourage":
            if screen != .active {
                XiaoyaVoicePlayer.shared.play(cue: .encourage)
            }
            DabingPetEventBus.shared.emit(PetCompanionEvent(
                sourceAppId: "remote.parent",
                event: .encourage,
                message: cmd.message ?? "爸爸妈妈在给你加油哦，继续保持专注！",
                rewardXp: 1,
                priority: .high
            ))
        default:
            break
        }
    }

    private func startOvertimeMonitor() {
        overtimeMonitorTask?.cancel()
        overtimeMonitorTask = Task { @MainActor [weak self] in
            while let self, self.screen == .active, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard self.screen == .active, !Task.isCancelled else { break }
                if !self.overtimeNotified && self.currentElapsedMs() >= self.targetMs {
                    self.overtimeNotified = true
                    self.overtimePulseNonce &+= 1
                }
            }
        }
    }

    private func playGentleChime() {
        guard soundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name("Glass")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func loadTodayStats() {
        let today = Self.todayKey()
        guard UserDefaults.standard.string(forKey: Self.dateKey) == today else {
            todayRounds = 0
            todayEnergy = 0
            return
        }
        todayRounds = UserDefaults.standard.integer(forKey: Self.roundsKey)
        todayEnergy = UserDefaults.standard.integer(forKey: Self.energyKey)
    }

    private func recordTodayStats(energyCells: Int) {
        let today = Self.todayKey()
        if UserDefaults.standard.string(forKey: Self.dateKey) != today {
            todayRounds = 0
            todayEnergy = 0
        }
        todayRounds += 1
        todayEnergy += max(0, energyCells)
        UserDefaults.standard.set(today, forKey: Self.dateKey)
        UserDefaults.standard.set(todayRounds, forKey: Self.roundsKey)
        UserDefaults.standard.set(todayEnergy, forKey: Self.energyKey)
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func toCoreKind(_ state: FocusClockState) -> FocusSegmentKind {
        switch state {
        case .focus: return .focus
        case .distracted: return .distracted
        case .interrupted: return .interrupted
        }
    }

    static func summarize(segments: [FocusSessionSegment]) -> FocusSessionTotals {
        let samples = segments.map { FocusSegmentSample(startMs: $0.startMs, endMs: $0.endMs, kind: toCoreKind($0.state)) }
        let m = FocusSessionCalculator.summarize(segments: samples)
        return FocusSessionTotals(
            focusMs: m.focusMs,
            distractedMs: m.distractedMs,
            interruptedMs: m.interruptedMs,
            totalMs: m.totalMs,
            longestFocusMs: m.longestFocusMs,
            distractionCount: m.distractionCount
        )
    }

    static func computeEnergyCells(segments: [FocusSessionSegment], totalMs: Double) -> Int {
        let samples = segments.map { FocusSegmentSample(startMs: $0.startMs, endMs: $0.endMs, kind: toCoreKind($0.state)) }
        return FocusSessionCalculator.computeEnergyCells(segments: samples, totalMs: totalMs)
    }
}

// MARK: - Unified OS Kernel (Single Source of Truth for Focus + Growth + Dabing)

typealias GrowthLedgerService = LittleForestStore
typealias DabingCompanionService = NativeDabingPetController

@MainActor
final class XiaoyaOSKernel: ObservableObject {
    static let shared = XiaoyaOSKernel()

    let focus: FocusSessionService
    let growth: GrowthLedgerService
    let dabing: DabingCompanionService
    let dabingVoice: DabingVoiceController
    let environment: DesktopEnvironment
    let models: AIModelRegistryService
    let hanzi: HanziController
    let englishWord: EnglishWordHelperController
    let voice: XiaoyaVoicePlayer
    let homeworkPraise: HomeworkPraiseService

    private var platformSync: PlatformDesktopSync?
    private var flushInFlight = false
    private var growthRefreshGeneration = 0
    private var focusStateReportTask: Task<Void, Never>?
    private var growthRetryTask: Task<Void, Never>?

    private init() {
        self.focus = FocusSessionService()
        self.growth = GrowthLedgerService()
        self.dabing = DabingCompanionService()
        self.environment = DesktopEnvironment()
        self.models = AIModelRegistryService()
        self.hanzi = HanziController()
        self.englishWord = EnglishWordHelperController()
        self.voice = XiaoyaVoicePlayer.shared
        self.homeworkPraise = HomeworkPraiseService()
        self.dabingVoice = DabingVoiceController(
            dabing: dabing,
            focus: focus,
            growth: growth,
            hanzi: hanzi,
            voicePlayer: voice
        )
        wireInternalLoops()
    }

    private func wireInternalLoops() {
        DabingPetEventBus.shared.attach(dabing)

        // Study, shopping and background refreshes all restore the same growth ledger.
        growth.onWardrobeRestored = { [weak dabing] snapshot in
            dabing?.syncForestWardrobe(from: snapshot)
        }
        dabing.syncForestWardrobe(from: growth.snapshot)

        focus.onStateChanged = { [weak self] state, tag, active in
            guard let self else { return }
            let wasActive = self.environment.focusActive
            self.environment.focusActive = active
            self.environment.focusMood = state
            if active != wasActive {
                self.dabingVoice.clearShortTermMemory()
            }
            if active {
                self.dabingVoice.stopProactiveIfSpeaking()
            }
            Task { await self.reportFocusStateToPlatform() }
            if active {
                self.startFocusStateHeartbeat()
            } else {
                self.focusStateReportTask?.cancel()
                self.focusStateReportTask = nil
            }
            if !active {
                self.dabing.endFocusPerchWithoutCelebration()
                return
            }
            switch state {
            case .focus:
                self.dabing.beginFocusPerch(tag: tag)
            case .distracted:
                self.dabing.reactToFocusDistracted(tag: tag)
            case .interrupted:
                self.dabing.reactToFocusInterrupted()
            }
        }

        focus.onSessionFinished = { [weak self] record in
            guard let self else { return }
            self.environment.focusActive = false
            self.environment.focusMood = .focus
            self.focusStateReportTask?.cancel()
            self.focusStateReportTask = nil
            self.dabing.celebrateFocusFinishAndEyeRest(record: record)
            if FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: record.totals.totalMs) {
                self.dabingVoice.speakProactive(
                    "刚专注了这么久超棒！快站起来看看远处、喝口水休息一下吧～",
                    emotion: .happy,
                    cacheable: true,
                    showBubble: false
                )
            }
            Task { await self.reportFocusStateToPlatform() }
        }

        focus.onRestPromptDismissed = { [weak self] in
            guard let self else { return }
            self.dabingVoice.stopProactiveIfSpeaking()
        }

        focus.onRestStarted = { [weak self] minutes in
            guard let self else { return }
            self.dabingVoice.stopProactiveIfSpeaking()
            self.dabing.reactToRestStarted(minutes: minutes)
        }

        focus.onShouldDeferRestAlarmRound = { [weak self] in
            guard let self else { return false }
            return self.dabingVoice.isFollowUpListeningOrRecognizing
                || self.dabingVoice.followUpState == .awaitingSpeechEnd
                || self.dabingVoice.state.isBusy
        }

        focus.onRestAlarmMuted = { [weak self] in
            self?.dabingVoice.stopProactiveIfSpeaking()
        }

        focus.onRestAlarmTriggered = { [weak self] round in
            guard let self else { return }
            self.dabing.reactToRestAlarmRing()
            let line: String
            switch round {
            case ...1:
                line = "叮铃铃！休息时间到啦，快回到书桌前，大饼等你开始下一轮专注！"
            case 2:
                line = "喂喂，已经超时啦！快回来坐好，大饼马上要帮你开启下一轮专注咯！"
            default:
                line = "最后提醒一遍哦！休息结束啦，快回来继续学习，或者告诉大饼再加三分钟！"
            }
            let emotion: DabingVoiceEmotion = round <= 1 ? .happy : .encourage
            FocusRestChimePlayer.shared.play(round: round) { [weak self] in
                guard let self, self.focus.screen == .restComplete, !self.focus.restAlarmMuted else { return }
                self.dabingVoice.speakProactiveAndListen(
                    line,
                    emotion: emotion,
                    cacheable: true,
                    showBubble: false,
                    windowSeconds: 10,
                    context: .restAlarmWakeUp,
                    shouldStillApply: { [weak self] in
                        guard let self else { return false }
                        return self.focus.isRestAlarmActive && !self.focus.restAlarmMuted
                    },
                    onCommand: { [weak self] cmd in
                        self?.handleFocusVoiceReply(cmd, context: .restAlarmWakeUp)
                    }
                )
            }
        }

        focus.onRestEnded = { [weak self] in
            guard let self else { return }
            FocusRestChimePlayer.shared.stop()
            self.dabingVoice.stopProactiveIfSpeaking()
        }

        focus.onSessionCompleted = { [weak self] record in
            guard let self else { return }
            let effectiveMins = max(1, Int(round(record.totals.focusMs / 60_000.0)))
            let energy = max(1, record.energyCells)
            self.growth.recordFocusSession(minutes: effectiveMins, energyCells: energy, goal: record.goal)
            Task {
                await self.flushPendingGrowthEvents()
                await self.reportFocusStateToPlatform()
            }
        }
    }

    func startManualFocusVoiceReply(context: FocusVoiceReplyContext) {
        dabingVoice.startFollowUpListeningNow(
            windowSeconds: 10,
            context: context,
            shouldStillApply: { [weak self] in
                guard let self else { return false }
                switch context {
                case .postFocusRestPrompt:
                    return (self.focus.screen == .review || self.focus.isRestPromptPresented) && self.focus.screen != .active
                case .restAlarmWakeUp:
                    return self.focus.isRestAlarmActive
                }
            },
            onCommand: { [weak self] cmd in
                self?.handleFocusVoiceReply(cmd, context: context)
            }
        )
    }

    func handleFocusVoiceReply(_ cmd: FocusVoiceReplyCommand, context: FocusVoiceReplyContext) {
        switch cmd {
        case let .startRest(minutes):
            let chosen = minutes ?? focus.restMinutes
            focus.startRest(minutes: chosen, persistPreference: true)
        case let .snoozeRest(minutes):
            focus.extendRest(byMinutes: minutes ?? FocusRestAlarmRules.snoozeMinutes)
        case let .startNextFocus(minutes):
            let nextHwId = focus.pendingLastHomeworkTaskId
            focus.dismissRestPrompt()
            focus.start(minutes: minutes, homeworkTaskId: nextHwId)
        case .openLittleForest:
            focus.dismissRestPrompt()
            dabingVoice.desktopHooks.setLittleForestOpen(true)
        case .dismissToDesktop:
            if context == .restAlarmWakeUp {
                focus.cancelRest()
            } else {
                focus.dismissRestPrompt()
            }
        }
    }

    func attachPlatformSync(_ sync: PlatformDesktopSync) {
        self.platformSync = sync
        focus.companion.attach(sync)
        growthRetryTask?.cancel()
        growthRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard let self, !Task.isCancelled else { return }
                await self.flushPendingGrowthEvents()
            }
        }
        Task {
            await flushPendingGrowthEvents()
            await hydrateGrowthFromPlatform()
            await reportFocusStateToPlatform()
        }
    }

    func handleGrowthScopeChanged(_ scope: PlatformGrowthScope?) {
        focus.companion.updateScope(scope)
        growth.growthScope = scope
        models.updateScope(scope)
        homeworkPraise.updateScope(scope)
        if let scope {
            growth.adoptLegacyDeviceQueue(for: scope)
            Task {
                await refreshModelRegistry()
                await flushPendingGrowthEvents()
                await hydrateGrowthFromPlatform()
                await reportFocusStateToPlatform()
            }
        }
    }

    func refreshModelRegistry() async {
        await models.refresh(using: platformSync)
    }

    func transcribeSpeech(_ audio: Data, language: String? = nil) async throws -> PlatformDesktopSync.SpeechTranscription {
        guard let platformSync else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        return try await platformSync.transcribeSpeech(audio, language: language)
    }

    func requestDabingTurn(_ request: PlatformDabingTurnRequest) async throws -> PlatformDabingTurnResponse {
        guard let platformSync else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        return try await platformSync.requestDabingTurn(request)
    }

    func streamAIChat(_ request: XiaoyaAIChatRequest) async throws -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
        guard let platformSync else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        return try await platformSync.streamAIChat(request)
    }

    func synthesizeSpeech(_ request: PlatformSpeechTTSRequest) async throws -> PlatformSpeechTTSResult {
        guard let platformSync else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        return try await platformSync.synthesizeSpeech(request)
    }

    var hasPlatformTTSConfigured: Bool {
        models.models.contains { $0.capability == "tts" && $0.isEnabled }
    }

    var modelRegistryRevision: Int {
        models.currentRevision
    }

    func suggestedHanziWords(character: String, pinyin: String, candidates: [String]) async -> [String] {
        guard let platformSync else { return [] }
        return (try? await platformSync.suggestedHanziWords(character: character, pinyin: pinyin, candidates: candidates)) ?? []
    }

    func handleRemoteCommand(_ payload: PlatformRemoteCommandPayload) {
        let cmd = FocusRemoteCommand(
            commandId: payload.commandId,
            action: payload.action,
            goal: payload.goal,
            minutes: payload.minutes,
            message: payload.message
        )
        focus.applyRemoteCommand(cmd)
    }

    func hydrateGrowthFromPlatform() async {
        guard let sync = platformSync, let scope = growth.growthScope else { return }
        growthRefreshGeneration += 1
        let generation = growthRefreshGeneration
        let remote = try? await sync.fetchGrowthSnapshot(scope: scope)
        guard scope == growth.growthScope, generation == growthRefreshGeneration, !Task.isCancelled else { return }
        if let remote, growth.hydrateFromPlatform(remote, scope: scope) {
            growth.cardSyncUnavailable = false
        } else if remote == nil {
            growth.cardSyncUnavailable = true
        }
    }

    /// Card unlocks require the server's receipt, so no offline event can spend the same balance twice.
    func redeemForestAsset(_ purchase: ForestCardPurchase) async -> Bool {
        guard !growth.cardPurchaseInFlight else { return false }
        guard let sync = platformSync, let scope = growth.growthScope, growth.snapshot.cardsOnly else {
            growth.showToast("请先连接家庭后台，再用卡片兑换。")
            return false
        }
        growth.cardPurchaseInFlight = true
        defer { growth.cardPurchaseInFlight = false }
        await flushPendingGrowthEvents()
        guard growth.growthScope == scope, growth.pendingEvents(for: scope).isEmpty else {
            growth.showToast("还有进度正在同步，请稍后再试。")
            return false
        }
        do {
            guard let response = try await sync.syncGrowthEvents([purchase.event], scope: scope),
                  growth.growthScope == scope else { return false }
            growthRefreshGeneration += 1
            let restored = response.snapshot.map { growth.hydrateFromPlatform($0, scope: scope) } ?? false
            if let code = response.eventErrors?[purchase.id] {
                growth.showToast(code == "INSUFFICIENT_CARDS" ? "可用卡片不够了，再攒几张吧。" : "兑换条件有变化，请重新核对价格。")
                return false
            }
            guard let remote = response.snapshot, purchase.isUnlocked(in: remote),
                  response.appliedEventIds.contains(purchase.id) else {
                await hydrateGrowthFromPlatform()
                growth.showToast("请先查看最新的衣橱和卡片余额。")
                return false
            }
            if !restored {
                // A new offline event can arrive while the server processes the purchase.
                await flushPendingGrowthEvents()
                guard growth.growthScope == scope else { return false }
                let unlocked = switch purchase.product {
                case .scarf(let scarf): growth.snapshot.unlockedScarves.contains(scarf.id)
                case .outfit(let outfit): growth.snapshot.unlockedOutfits.contains(outfit.id)
                }
                guard unlocked else {
                    growth.cardSyncUnavailable = true
                    growth.showToast("兑换已确认，请刷新衣橱查看最新装扮和余额。")
                    return false
                }
            }
            growth.cardSyncUnavailable = false
            growth.showToast("已解锁「\(purchase.title)」，还可用 \(growth.snapshot.learningCards?.wallet.available ?? 0) 张卡。")
            return true
        } catch {
            guard growth.growthScope == scope else { return false }
            await hydrateGrowthFromPlatform()
            growth.showToast("未收到兑换回执，请先核对衣橱和卡片余额。")
            return false
        }
    }

    /// Foreground manual card issuance (after local Parent PIN verification).
    /// Returns nil on success or a user-facing Chinese error message on failure.
    func issueManualLearningCard(
        requestId: String,
        cardId: String,
        quantity: Int,
        reason: String?,
        note: String?,
        examSubject: String?,
        examScore: Double?
    ) async -> String? {
        guard !growth.cardIssueInFlight else { return "正在发卡中，请稍候。" }
        guard let sync = platformSync, let scope = growth.growthScope else {
            return "请先连接家庭后台后再手动发卡。"
        }
        growth.cardIssueInFlight = true
        defer { growth.cardIssueInFlight = false }
        let payload = PlatformManualCardIssueRequest(
            requestId: requestId,
            cardId: cardId,
            quantity: quantity,
            day: nil,
            reason: reason?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? reason : nil,
            note: note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? note : nil,
            examSubject: examSubject?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? examSubject : nil,
            examScore: examScore
        )
        do {
            guard let response = try await sync.issueManualLearningCard(payload, scope: scope),
                  growth.growthScope == scope else {
                return "当前家庭账号状态已变更，请刷新卡册后重试。"
            }
            growthRefreshGeneration += 1
            if growth.hydrateFromPlatform(response.snapshot, scope: scope) {
                growth.cardSyncUnavailable = false
            }
            let issued = response.issued
            growth.activeCardIssueCelebration = CardIssueCelebrationEvent(
                cardId: issued.cardId,
                cardName: issued.name,
                subject: issued.subject,
                quantity: issued.quantity,
                reason: issued.reason,
                note: issued.note,
                examSubject: issued.examSubject,
                examScore: issued.examScore,
                firstLight: issued.firstLight,
                newEarned: issued.newEarned,
                newAvailable: issued.newAvailable
            )
            return nil
        } catch let error as PlatformPairingError {
            switch error {
            case .rejected(_, let message):
                return XiaoyaTextSanitizer.clean(message)
            default:
                return XiaoyaTextSanitizer.clean(error.localizedDescription)
            }
        } catch {
            return "发卡请求未完成，请检查网络后重试。"
        }
    }

    func reportFocusStateToPlatform() async {
        guard let sync = platformSync else { return }
        let isActive = focus.screen == .active
        let stateName: String
        if !isActive {
            stateName = "idle"
        } else {
            switch focus.currentState {
            case .focus: stateName = "focus"
            case .distracted: stateName = "distracted"
            case .interrupted: stateName = "interrupted"
            }
        }
        let payload = PlatformDeviceFocusStatePayload(
            active: isActive,
            state: stateName,
            goal: focus.focusTag,
            targetMinutes: focus.focusMinutes,
            elapsedSeconds: isActive ? Int(focus.currentElapsedMs() / 1000.0) : 0,
            activeAppId: nil
        )
        await sync.reportFocusState(payload)
    }

    private func startFocusStateHeartbeat() {
        focusStateReportTask?.cancel()
        focusStateReportTask = Task { @MainActor [weak self] in
            while let self, self.focus.screen == .active, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard self.focus.screen == .active, !Task.isCancelled else { break }
                await self.reportFocusStateToPlatform()
            }
        }
    }

    func growthSummaryJSON() -> JSONValue {
        let s = growth.snapshot
        let tree = growth.primaryTree
        return .object([
            "starBalance": .number(Double(s.starBalance)),
            "totalEnergy": .number(Double(s.totalEnergy)),
            "totalSessions": .number(Double(s.totalSessions)),
            "totalFocusMinutes": .number(Double(s.totalFocusMinutes)),
            "streakDays": .number(Double(s.streakDays)),
            "treeCount": .number(Double(s.trees.count)),
            "ripeFruitCount": .number(Double(growth.ripeFruitCount)),
            "primaryTree": .object([
                "speciesId": .string(tree.speciesId),
                "speciesName": .string(tree.species.name),
                "stage": .number(Double(tree.stage)),
                "stageName": .string(tree.stageName),
                "energy": .number(Double(tree.energy)),
                "remainingToNext": .number(Double(tree.remainingToNext)),
            ])
        ])
    }

    func focusStateJSON() -> JSONValue {
        let isActive = focus.screen == .active
        let stateName: String
        if !isActive {
            stateName = "idle"
        } else {
            switch focus.currentState {
            case .focus: stateName = "focus"
            case .distracted: stateName = "distracted"
            case .interrupted: stateName = "interrupted"
            }
        }
        return .object([
            "active": .bool(isActive),
            "state": .string(stateName),
            "goal": .string(focus.focusTag),
            "targetMinutes": .number(Double(focus.focusMinutes)),
            "elapsedSeconds": .number(Double(isActive ? Int(focus.currentElapsedMs() / 1000.0) : 0)),
            "todayRounds": .number(Double(focus.todayRounds)),
            "todayEnergy": .number(Double(focus.todayEnergy)),
        ])
    }

    func flushPendingGrowthEvents() async {
        guard !flushInFlight, let sync = platformSync, let scope = growth.growthScope else { return }
        flushInFlight = true
        defer { flushInFlight = false }

        var reconcile = false
        while !Task.isCancelled, growth.growthScope == scope {
            let pending = growth.pendingEvents(for: scope, limit: 40)
            guard !pending.isEmpty else { break }
            let wire = pending.map {
                PlatformGrowthSyncEvent(
                    eventId: $0.eventId, kind: $0.kind, sourceAppId: $0.sourceAppId,
                    createdAt: $0.createdAt, payload: $0.payload
                )
            }
            do {
                guard let response = try await sync.syncGrowthEvents(wire, scope: scope) else { break }
                let confirmed = Set(response.appliedEventIds)
                    .union(response.skippedEventIds)
                    .intersection(wire.map(\.eventId))
                guard !confirmed.isEmpty, growth.markEventsSynced(ids: confirmed, scope: scope) else { break }
                reconcile = true
            } catch let error as PlatformPairingError {
                // Evict permanently rejected 4xx poison-pill events (400/409/422) so hydrateFromPlatform never deadlocks.
                if case let .rejected(code, _) = error,
                   code == "INVALID_GROWTH_EVENT" || code == "INVALID_GROWTH_EVENTS" || code == "INVALID_REQUEST" {
                    let dropIds = Set(wire.map(\.eventId))
                    _ = growth.markEventsSynced(ids: dropIds, scope: scope)
                    reconcile = true
                }
                break
            } catch {
                break
            }
        }
        if reconcile, growth.growthScope == scope {
            await hydrateGrowthFromPlatform()
        }
    }

    /// Instant redemption: verifies balance and fulfills immediately (with fullscreen celebration).
    @discardableResult
    func redeemWishGift(_ gift: ForestGiftItem) async -> Bool {
        let usingCards = gift.costType == "cards"
        guard !growth.cardPurchaseInFlight, (!growth.snapshot.cardsOnly || usingCards) else { return false }
        growth.cardPurchaseInFlight = true
        defer { growth.cardPurchaseInFlight = false }
        let cleanTitle = XiaoyaTextSanitizer.clean(gift.title)
        let costText = XiaoyaCollectionSymbols.cleanCostText(costType: gift.costType, amount: gift.costAmount)
        let celebrationSubtitle = gift.costType == "energy"
            ? "达成成长能量里程碑！快找爸妈领取礼物吧"
            : "太棒啦！快找爸妈领取你的心愿礼物吧"
        let idemKey = "gred-\(UUID().uuidString.lowercased())"
        if let sync = platformSync, let scope = growth.growthScope, !gift.id.hasSuffix("_local") {
            await flushPendingGrowthEvents()
            guard growth.growthScope == scope else { return false }
            if usingCards && !growth.pendingEvents(for: scope).isEmpty {
                growth.showToast("还有进度正在同步，请稍后再试。")
                return false
            }
            do {
                if let resp = try await sync.redeemGrowthGift(
                    giftId: gift.id, idempotencyKey: idemKey, scope: scope,
                    cardCost: usingCards ? gift.costAmount : nil
                ) {
                    guard growth.growthScope == scope else { return false }
                    growthRefreshGeneration += 1
                    growth.cardSyncUnavailable = false
                    _ = growth.hydrateFromPlatform(resp.snapshot, scope: scope)
                    dabing.applyLittleForestInteraction(bondDelta: 2, moodDelta: 14)
                    growth.activeGiftCelebration = GiftCelebrationEvent(
                        title: cleanTitle,
                        costLabel: gift.costType == "energy" ? "达成 \(costText)" : "已使用 \(costText)",
                        subtitle: celebrationSubtitle,
                        kind: .wishGift(costType: gift.costType)
                    )
                    return true
                }
            } catch let error as PlatformPairingError {
                // Server explicitly rejected (400/404/409): show real backend reason and refresh authoritative snapshot!
                growth.showToast(error.localizedDescription)
                await hydrateGrowthFromPlatform()
                return false
            } catch {
                guard growth.growthScope == scope else { return false }
                if usingCards {
                    await hydrateGrowthFromPlatform()
                    growth.showToast("网络开小差了，请刷新看看有没有兑换成功。")
                    return false
                }
            }
        }
        if usingCards {
            growth.showToast("连接家庭后台后才能用守护兽卡兑换。")
            return false
        }
        let ok = growth.requestGiftRedemption(gift, eventId: idemKey)
        if ok {
            dabing.applyLittleForestInteraction(bondDelta: 2, moodDelta: 14)
            growth.activeGiftCelebration = GiftCelebrationEvent(
                title: cleanTitle,
                costLabel: gift.costType == "energy" ? "达成 \(costText)" : "已使用 \(costText)",
                subtitle: celebrationSubtitle,
                kind: .wishGift(costType: gift.costType)
            )
        }
        return ok
    }
}

private struct TreeEntityHitShape: Shape {
    let isFrameless: Bool
    let showBadge: Bool
    let tree: ForestTreeInstance

    func path(in rect: CGRect) -> Path {
        if !isFrameless {
            return RoundedRectangle(cornerRadius: 24, style: .continuous).path(in: rect)
        }
        let w = Double(rect.width)
        let h = Double(rect.height)
        let bottomReserve: Double = showBadge ? 24.0 : 8.0
        let usableH = max(80.0, h - bottomReserve)
        let sc = max(0.18, min((w * 0.92) / 460.0, (usableH * 0.94) / 500.0))
        let footY = usableH * 0.91
        return ForestTreeRenderer.entityHitPath(x: w * 0.5, y: footY, scale: sc, tree: tree, potted: true)
    }
}

// MARK: - Permanent Desktop Widget: 「我的小树」 (Living Entity Shell + Frameless Potted Tree + Right-Click Menu)

@MainActor
struct NativeGlassMyTreeWidget: View {
    @ObservedObject var growth: GrowthLedgerService
    @ObservedObject var dabing: DabingCompanionService
    @ObservedObject private var environment = XiaoyaOSKernel.shared.environment
    @ObservedObject private var seasonalTheme = XiaoyaSeasonalTheme.shared
    let accent: Color
    let surface: String
    let showBadge: Bool
    let isEditingDesktop: Bool
    let width: CGFloat
    let height: CGFloat
    let onOpenLittleForest: () -> Void
    let onUpdateSettings: (String, Bool) -> Void

    @Environment(\.xiaoyaDesktopStageActive) private var isDesktopStageActive
    @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
    @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk

    @State private var showMenuPopover = false
    @State private var isHovered = false

    private var ink: Color { widgetPrimaryInk }
    private var muted: Color { widgetSecondaryInk }
    private var greenDeep: Color { accent }
    private let amberDeep = XiaoyaPalette.statusAmber

    private var isFrameless: Bool { surface != "glass" }

    var body: some View {
        let tree = growth.primaryTree
        let ripeFruits = growth.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }

        XiaoyaWidgetCardShell(surface: isFrameless ? .clear : .glass, clipContent: !isFrameless) {
            ZStack(alignment: .bottom) {
                // Live Procedural Potted Botanical Tree (1:1 identical morphology to Little Forest)
                GeometryReader { geo in
                    let frameInRoot = geo.frame(in: .named("desktopRoot"))
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isDesktopStageActive)) { timeline in
                    let now = timeline.date
                    let t = now.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        let layout = treeLayout(in: size, hasBadge: showBadge)
                        if isFrameless && (isHovered || !ripeFruits.isEmpty) {
                            let glowR = min(size.width, size.height) * 0.44
                            let glowCenter = CGPoint(x: size.width * 0.5, y: size.height * 0.48)
                            let glowTint = ripeFruits.isEmpty
                                ? Color(red: 1.0, green: 0.965, blue: 0.843).opacity(isHovered ? 0.30 : 0.0)
                                : Color(red: 1.0, green: 0.953, blue: 0.808).opacity(isHovered ? 0.38 : 0.22)
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: glowCenter.x - glowR, y: glowCenter.y - glowR, width: glowR * 2, height: glowR * 2)),
                                with: .radialGradient(Gradient(colors: [glowTint, .clear]), center: glowCenter, startRadius: 4, endRadius: glowR)
                            )
                        }
                        let squash = DesktopLivingFX.pulseSquash(since: environment.lastTreePulseTime, now: now)
                        var treeCtx = ctx
                        if squash.sx != 1.0 || squash.sy != 1.0 {
                            treeCtx.translateBy(x: layout.x, y: layout.y)
                            treeCtx.scaleBy(x: squash.sx, y: squash.sy)
                            treeCtx.translateBy(x: -layout.x, y: -layout.y)
                        }
                        let wind = environment.wind(at: t, normX: 0.5)
                        let festival = seasonalTheme.activeFestival
                        ForestTreeRenderer.drawTree(
                            in: treeCtx,
                            x: layout.x,
                            y: layout.y,
                            scale: layout.scale,
                            tree: tree,
                            potted: true,
                            ripeFruits: ripeFruits,
                            timeSec: t,
                            wind: wind,
                            showLabel: false,
                            christmasSeason: festival == .christmas,
                            activeFestival: festival
                        )
                        if !dabing.focusActive {
                            switch festival {
                            case .christmas:
                                drawDesktopTreeSnowMotes(in: ctx, size: size, timeSec: t)
                            case .newYear:
                                drawDesktopTreeFestiveMotes(in: ctx, size: size, timeSec: t, isSpring: false)
                            case .springFestival:
                                drawDesktopTreeFestiveMotes(in: ctx, size: size, timeSec: t, isSpring: true)
                            case .none:
                                break
                            }
                        }
                        DesktopLivingFX.drawPulseBurst(
                            in: ctx,
                            center: CGPoint(x: layout.x, y: layout.y - size.height * 0.38),
                            radius: min(size.width, size.height) * 0.36,
                            kind: environment.lastTreePulseKind,
                            since: environment.lastTreePulseTime,
                            now: now
                        )
                    }
                    .onAppear {
                        publishTreeAnchor(frameInRoot: frameInRoot, size: geo.size, tree: tree, hasRipe: !ripeFruits.isEmpty)
                    }
                    .onChange(of: frameInRoot) { _, newFrame in
                        publishTreeAnchor(frameInRoot: newFrame, size: geo.size, tree: tree, hasRipe: !ripeFruits.isEmpty)
                    }
                    .onChange(of: ripeFruits.count) { _, newCount in
                        publishTreeAnchor(frameInRoot: frameInRoot, size: geo.size, tree: tree, hasRipe: newCount > 0)
                    }
                    .onChange(of: tree.stage) { _, _ in
                        publishTreeAnchor(frameInRoot: frameInRoot, size: geo.size, tree: tree, hasRipe: !ripeFruits.isEmpty)
                    }
                    .contentShape(TreeEntityHitShape(isFrameless: isFrameless, showBadge: showBadge, tree: tree))
                    .desktopEntityRightClick(
                        enabled: !isEditingDesktop,
                        onHoverChanged: { isHovered = $0 }
                    ) {
                        showMenuPopover.toggle()
                    }
                    .gesture(
                        SpatialTapGesture().onEnded { tap in
                            guard !isEditingDesktop else { return }
                            let layout = treeLayout(in: geo.size, hasBadge: showBadge)
                            let hits = ForestTreeRenderer.fruitHitPoints(
                                x: layout.x, y: layout.y, scale: layout.scale,
                                tree: tree, potted: true, ripeFruits: ripeFruits
                            )
                            if let hit = hits.min(by: { hypot(Double(tap.location.x - $0.point.x), Double(tap.location.y - $0.point.y)) < hypot(Double(tap.location.x - $1.point.x), Double(tap.location.y - $1.point.y)) }),
                               hypot(Double(tap.location.x - hit.point.x), Double(tap.location.y - hit.point.y)) <= 28 {
                                if let picked = growth.pickFruit(id: hit.fruit.id) {
                                    environment.triggerTreePulse(.fruitPicked)
                                    dabing.reactToDesktopTreeEvent(message: "在桌面摘下一颗\(picked.fruitName)啦！", xpGain: 2, moodGain: 6)
                                    XiaoyaVoicePlayer.shared.play(cue: .encourage)
                                    Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                                }
                            } else {
                                // Gentle living-plant rustle on entity tap (Little Forest opens via right-click menu or top bar)
                                environment.triggerTreePulse(.tapped)
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                            }
                        }
                    )
                }
            }
            .padding(isFrameless ? 2 : 10)

            if showBadge {
                HStack(spacing: 5) {
                    Image(systemName: "tree.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(greenDeep)
                    Text("Lv.\(tree.stage) \(tree.stageName)")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    if !ripeFruits.isEmpty {
                        Text("· \(ripeFruits.count)果可摘")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(amberDeep)
                            .lineLimit(1)
                    } else if growth.snapshot.starBalance > 0 {
                        HStack(spacing: 3) {
                            Text("·")
                            Image(systemName: "star.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text("\(growth.snapshot.starBalance)")
                                .monospacedDigit()
                        }
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.65), lineWidth: 0.9))
                .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                .padding(.bottom, isFrameless ? 4 : 10)
                .allowsHitTesting(false)
            }
            }
        }
        .onDisappear {
            environment.unregisterAnchor(id: "desktop.primary-tree")
        }
        .popover(isPresented: $showMenuPopover, arrowEdge: .top) {
            myTreeRightClickMenuPopover(tree: tree, ripeFruits: ripeFruits)
        }
        .help("左键轻摇小树（有熟果时可直接点果采摘）· 右键打开小树菜单与设置")
    }

    private func publishTreeAnchor(frameInRoot: CGRect, size: CGSize, tree: ForestTreeInstance, hasRipe: Bool) {
        guard frameInRoot.width > 10, frameInRoot.height > 10 else { return }
        let layout = treeLayout(in: size, hasBadge: showBadge)
        let foot = CGPoint(x: frameInRoot.minX + CGFloat(layout.x), y: frameInRoot.minY + CGFloat(layout.y))
        environment.registerAnchor(DesktopLivingAnchor(
            id: "desktop.primary-tree",
            kind: .tree,
            footPointInRoot: foot,
            boundsInRoot: frameInRoot,
            hasRipeFruit: hasRipe,
            stage: tree.stage,
            speciesName: tree.species.name
        ))
    }

    private func treeLayout(in size: CGSize, hasBadge: Bool) -> (x: Double, y: Double, scale: Double) {
        let w = Double(size.width)
        let h = Double(size.height)
        let bottomReserve: Double = hasBadge ? 24.0 : 8.0
        let usableH = max(80.0, h - bottomReserve)
        // OrchardDrawing crown spans roughly width ~460, height ~495 above pot foot
        let sc = min((w * 0.92) / 460.0, (usableH * 0.94) / 500.0)
        let footY = usableH * 0.91
        return (w * 0.5, footY, max(0.18, sc))
    }

    private func myTreeRightClickMenuPopover(tree: ForestTreeInstance, ripeFruits: [ForestFruitInstance]) -> some View {
        let stageLabels = ["嫩芽", "小苗", "小树", "开花", "挂果", "熟果"]
        let progress = GrowthStageRules.stageFraction(energy: tree.energy, fruitCycleEnergy: tree.fruitCycleEnergy)

        return VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.886, green: 0.961, blue: 0.918))
                        .frame(width: 34, height: 34)
                    Image(systemName: "tree.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(greenDeep)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(tree.species.name)
                            .font(.system(size: 13.5, weight: .bold))
                        Text("Lv.\(tree.stage) \(tree.stageName)")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(greenDeep)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                    }
                    Text(tree.stage >= 6
                         ? (ripeFruits.isEmpty ? "已成熟 · 再攒 \(tree.remainingToNext) 能量结新果" : "已成熟 · 树上挂着 \(ripeFruits.count) 颗熟果")
                         : "累计 \(tree.energy) 能量 · 再浇 \(tree.remainingToNext) 点\(tree.nextHint)")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "sparkles").font(.system(size: 13, weight: .bold))
                    Text("\(growth.snapshot.starBalance)")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.604, green: 0.345, blue: 0.047))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color(red: 0.996, green: 0.953, blue: 0.839), in: Capsule())
            }

            // 6-Stage Mini Progress Strip
            VStack(spacing: 5) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.09))
                        Capsule()
                            .fill(LinearGradient(colors: [Color(red: 0.063, green: 0.725, blue: 0.506), greenDeep], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, g.size.width * progress))
                    }
                }
                .frame(height: 5.5)

                HStack(spacing: 2) {
                    ForEach(1...6, id: \.self) { lv in
                        Text(stageLabels[lv - 1])
                            .font(.system(size: 13, weight: lv == tree.stage ? .bold : .medium))
                            .foregroundStyle(lv == tree.stage ? greenDeep : (lv < tree.stage ? Color.primary.opacity(0.65) : .secondary))
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            Divider()

            // Quick Actions Grid (Dabing-style tiles)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                treeMenuActionTile(
                    title: "喂 1 颗星 (+3)",
                    symbol: "sparkles",
                    highlight: growth.snapshot.starBalance > 0,
                    disabled: growth.snapshot.starBalance < 1
                ) {
                    if growth.feedStarToPrimaryTree() {
                        environment.triggerTreePulse(.starFed)
                        dabing.reactToDesktopTreeEvent(message: "给小树喂了 1 颗专注小星星，能量 +3！", xpGain: 2, moodGain: 6)
                        XiaoyaVoicePlayer.shared.play(cue: .encourage)
                    }
                }

                if let firstRipe = ripeFruits.first {
                    treeMenuActionTile(
                        title: "摘熟果 (\(ripeFruits.count))",
                        symbol: "basket.fill",
                        highlight: true,
                        disabled: false
                    ) {
                        if let picked = growth.pickFruit(id: firstRipe.id) {
                            environment.triggerTreePulse(.fruitPicked)
                            dabing.reactToDesktopTreeEvent(message: "在桌面摘下一颗\(picked.fruitName)啦！", xpGain: 2, moodGain: 6)
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        }
                    }
                } else {
                    treeMenuActionTile(
                        title: "撒肥料 \(growth.snapshot.fertilizerBalance) 袋 (+\(growth.fertilizerEnergy))",
                        symbol: "leaf.fill",
                        highlight: growth.snapshot.fertilizerBalance > 0,
                        disabled: growth.snapshot.fertilizerBalance < 1
                    ) {
                        if growth.applyFertilizer(toTreeId: tree.id) {
                            environment.triggerTreePulse(.stageUp)
                            dabing.reactToDesktopTreeEvent(message: "给小树撒了 1 袋成长肥料，能量 +\(growth.fertilizerEnergy)！", xpGain: 2, moodGain: 6)
                            XiaoyaVoicePlayer.shared.play(cue: .encourage)
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        }
                    }
                }

                if dabing.profile.visible && !dabing.isHiddenForFocus {
                    treeMenuActionTile(
                        title: "叫大饼来树下",
                        symbol: "pawprint.fill",
                        highlight: false,
                        disabled: false
                    ) {
                        showMenuPopover = false
                        dabing.visitDesktopTree(explicitCall: true)
                    }
                }

                treeMenuActionTile(
                    title: "进入小森林",
                    symbol: "tree.fill",
                    highlight: false,
                    disabled: false
                ) {
                    showMenuPopover = false
                    onOpenLittleForest()
                }
            }

            Divider()

            // Display Settings (Right-Click Settings, Same Philosophy as Dabing)
            VStack(alignment: .leading, spacing: 8) {
                Text("外观设置")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    treeOptionChip("无框摆放", selected: isFrameless) {
                        onUpdateSettings("clear", showBadge)
                    }
                    treeOptionChip("玻璃卡片", selected: !isFrameless) {
                        onUpdateSettings("glass", showBadge)
                    }
                }

                Toggle(isOn: Binding(
                    get: { showBadge },
                    set: { onUpdateSettings(surface, $0) }
                )) {
                    Text("显示底部等级状态签")
                        .font(.system(size: 15, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                VStack(alignment: .leading, spacing: 5) {
                    Text("节日氛围（12.18–27 自动）")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        treeOptionChip("自动", selected: seasonalTheme.mode == .auto) {
                            seasonalTheme.mode = .auto
                        }
                        treeOptionChip("圣诞预览", selected: seasonalTheme.mode == .christmas) {
                            seasonalTheme.mode = .christmas
                        }
                        treeOptionChip("关闭", selected: seasonalTheme.mode == .off) {
                            seasonalTheme.mode = .off
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 286)
    }

    private func drawDesktopTreeSnowMotes(in ctx: GraphicsContext, size: CGSize, timeSec: Double) {
        let count = 6
        for i in 0..<count {
            let fi = Double(i)
            let speed = 0.055 + Double(i % 3) * 0.016
            let phase = (timeSec * speed + fi * 0.173).truncatingRemainder(dividingBy: 1.0)
            let baseX = size.width * (0.14 + 0.72 * ((fi * 0.37 + 0.11).truncatingRemainder(dividingBy: 1.0)))
            let drift = sin(timeSec * 0.9 + fi * 2.1) * 9.0
            let px = baseX + drift
            let py = size.height * (0.06 + phase * 0.78)
            let fade = sin(phase * .pi)
            let r: CGFloat = i % 2 == 0 ? 2.6 : 1.9
            ctx.fill(
                Path(ellipseIn: CGRect(x: px - Double(r), y: py - Double(r), width: Double(r * 2), height: Double(r * 2))),
                with: .color(Color(red: 0.96, green: 0.985, blue: 1.0).opacity(0.68 * fade))
            )
            ctx.stroke(
                Path(ellipseIn: CGRect(x: px - Double(r), y: py - Double(r), width: Double(r * 2), height: Double(r * 2))),
                with: .color(Color(red: 0.72, green: 0.84, blue: 0.95).opacity(0.32 * fade)),
                lineWidth: 0.6
            )
        }
    }

    private func drawDesktopTreeFestiveMotes(in ctx: GraphicsContext, size: CGSize, timeSec: Double, isSpring: Bool) {
        let count = 6
        let colors: [Color] = isSpring
            ? [Color(red: 0.94, green: 0.30, blue: 0.44), Color(red: 1.0, green: 0.84, blue: 0.36), Color(red: 0.99, green: 0.62, blue: 0.72)]
            : [Color(red: 1.0, green: 0.88, blue: 0.38), Color(red: 0.62, green: 0.84, blue: 1.0), Color(red: 1.0, green: 0.95, blue: 0.68)]
        for i in 0..<count {
            let fi = Double(i)
            let speed = 0.048 + Double(i % 3) * 0.014
            let phase = (timeSec * speed + fi * 0.191).truncatingRemainder(dividingBy: 1.0)
            let baseX = size.width * (0.14 + 0.72 * ((fi * 0.41 + 0.09).truncatingRemainder(dividingBy: 1.0)))
            let drift = sin(timeSec * 1.1 + fi * 1.9) * 10.0
            let px = baseX + drift
            let py = size.height * (0.06 + phase * 0.76)
            let fade = sin(phase * .pi)
            let col = colors[i % colors.count]
            if isSpring && i % 2 == 0 {
                var pCtx = ctx
                pCtx.translateBy(x: px, y: py)
                pCtx.rotate(by: .radians(timeSec * 1.5 + fi))
                pCtx.fill(Path(ellipseIn: CGRect(x: -3.0, y: -1.7, width: 6.0, height: 3.4)), with: .color(col.opacity(0.72 * fade)))
            } else {
                let r: CGFloat = i % 2 == 0 ? 2.5 : 1.9
                var star = Path()
                star.move(to: CGPoint(x: px, y: py - Double(r * 1.3)))
                star.addLine(to: CGPoint(x: px + Double(r * 0.65), y: py))
                star.addLine(to: CGPoint(x: px, y: py + Double(r * 1.3)))
                star.addLine(to: CGPoint(x: px - Double(r * 0.65), y: py))
                star.closeSubpath()
                ctx.fill(star, with: .color(col.opacity(0.76 * fade)))
            }
        }
    }

    private func treeMenuActionTile(
        title: String,
        symbol: String,
        highlight: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(highlight ? .white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 8)
            .background(
                highlight ? amberDeep : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }

    private func treeOptionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                selected ? accent.opacity(0.22) : Color.primary.opacity(0.07),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(selected ? accent : Color.clear, lineWidth: 1.2)
            )
    }
}
