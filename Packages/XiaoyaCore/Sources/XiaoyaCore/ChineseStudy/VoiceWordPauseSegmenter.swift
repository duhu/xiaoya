import Foundation

/// A single self-contained spoken utterance emitted when a natural pause (or max-duration rollover) occurs.
public struct VoiceWordSegment: Sendable, Equatable {
    public let sequenceId: Int
    public let samples: [Float]
    public let sampleRate: Double
    public let speechDuration: Double

    public init(sequenceId: Int, samples: [Float], sampleRate: Double, speechDuration: Double) {
        self.sequenceId = sequenceId
        self.samples = samples
        self.sampleRate = sampleRate
        self.speechDuration = speechDuration
    }
}

/// Per-audio-frame output produced by `VoiceWordPauseSegmenter`.
public struct VoiceWordSegmenterTick: Sendable, Equatable {
    public let level: Double
    public let isSpeaking: Bool
    public let emittedSegment: VoiceWordSegment?
    public let didIdleTimeout: Bool
    public let pauseProgress: Double

    public init(
        level: Double,
        isSpeaking: Bool,
        emittedSegment: VoiceWordSegment?,
        didIdleTimeout: Bool,
        pauseProgress: Double = 0
    ) {
        self.level = level
        self.isSpeaking = isSpeaking
        self.emittedSegment = emittedSegment
        self.didIdleTimeout = didIdleTimeout
        self.pauseProgress = pauseProgress
    }
}

/// Pure utterance-per-pause audio segmenter for live voice word dictation ("开口说词").
///
/// Key design properties:
/// 1. Cuts and resets the audio buffer immediately on every natural breath pause (`pauseCutSeconds`, ~0.30s)
///    so consecutive words separated by a brief pause are NEVER concatenated into one WAV or merged by ASR.
/// 2. Tracks per-utterance peak level alongside an adaptive noise floor, eliminating the gray-zone VAD deadlock
///    where steady room/fan noise prevented `silentSeconds` from reaching the cut threshold.
/// 3. Preserves a short rolling pre-roll (~200ms) for clean word-initial consonants and trims redundant trailing
///    silence beyond ~120ms so each ASR request stays compact and low-latency.
public struct VoiceWordPauseSegmenter: Sendable {
    public struct Configuration: Sendable, Equatable {
        public var preRollSeconds: Double
        public var pauseCutSeconds: Double
        public var minSpeechSeconds: Double
        public var softRolloverSeconds: Double
        public var hardRolloverSeconds: Double
        public var trailingSilenceKeepSeconds: Double
        public var idleTimeoutFirstWord: Double
        public var idleTimeoutSubsequent: Double

        public init(
            preRollSeconds: Double = 0.20,
            pauseCutSeconds: Double = 0.30,
            minSpeechSeconds: Double = 0.16,
            softRolloverSeconds: Double = 3.6,
            hardRolloverSeconds: Double = 5.5,
            trailingSilenceKeepSeconds: Double = 0.12,
            idleTimeoutFirstWord: Double = 14.0,
            idleTimeoutSubsequent: Double = 12.0
        ) {
            self.preRollSeconds = preRollSeconds
            self.pauseCutSeconds = pauseCutSeconds
            self.minSpeechSeconds = minSpeechSeconds
            self.softRolloverSeconds = softRolloverSeconds
            self.hardRolloverSeconds = hardRolloverSeconds
            self.trailingSilenceKeepSeconds = trailingSilenceKeepSeconds
            self.idleTimeoutFirstWord = idleTimeoutFirstWord
            self.idleTimeoutSubsequent = idleTimeoutSubsequent
        }
    }

    public let sampleRate: Double
    public let config: Configuration

    private let preRollLimit: Int
    private let trailingSilenceKeepLimit: Int
    private var nextSequenceId: Int
    private var preRoll: [Float] = []
    private var utteranceSamples: [Float] = []
    private var ambientFloor: Double = 0.035
    private var isSpeaking: Bool = false
    private var onsetAccumSeconds: Double = 0
    private var speechSeconds: Double = 0
    private var utterancePeak: Double = 0
    private var silentSeconds: Double = 0
    private var trailingSilentSampleCount: Int = 0
    private var idleSeconds: Double = 0
    private var hasEverSpoken: Bool = false

    public init(
        sampleRate: Double,
        initialSequenceId: Int = 1,
        config: Configuration = Configuration()
    ) {
        let clampedRate = max(8_000, sampleRate)
        self.sampleRate = clampedRate
        self.config = config
        self.preRollLimit = max(1, Int(clampedRate * config.preRollSeconds))
        self.trailingSilenceKeepLimit = max(0, Int(clampedRate * config.trailingSilenceKeepSeconds))
        self.nextSequenceId = initialSequenceId
    }

    public mutating func ingest(samples: [Float]) -> VoiceWordSegmenterTick {
        guard !samples.isEmpty else {
            return VoiceWordSegmenterTick(level: 0, isSpeaking: false, emittedSegment: nil, didIdleTimeout: false)
        }
        var sumSq: Float = 0
        for sample in samples {
            sumSq += sample * sample
        }
        let rms = sqrt(sumSq / Float(samples.count))
        let level = min(1.0, max(0.0, Double(rms) * 8.0))
        return ingestFrame(samples: samples, level: level)
    }

    public mutating func ingest(pointer: UnsafePointer<Float>, count: Int) -> VoiceWordSegmenterTick {
        guard count > 0 else {
            return VoiceWordSegmenterTick(level: 0, isSpeaking: false, emittedSegment: nil, didIdleTimeout: false)
        }
        var sumSq: Float = 0
        for i in 0..<count {
            let s = pointer[i]
            sumSq += s * s
        }
        let rms = sqrt(sumSq / Float(count))
        let level = min(1.0, max(0.0, Double(rms) * 8.0))
        let samples = Array(UnsafeBufferPointer(start: pointer, count: count))
        return ingestFrame(samples: samples, level: level)
    }

    private mutating func ingestFrame(samples: [Float], level: Double) -> VoiceWordSegmenterTick {
        let frameDuration = Double(samples.count) / sampleRate
        let onsetThreshold = max(0.085, ambientFloor + 0.055)
        let quietThreshold = max(0.050, ambientFloor + 0.028)

        var emitted: VoiceWordSegment? = nil
        var idleTimeout = false

        if utteranceSamples.isEmpty {
            preRoll.append(contentsOf: samples)
            if preRoll.count > preRollLimit {
                preRoll.removeFirst(preRoll.count - preRollLimit)
            }

            if level >= onsetThreshold {
                onsetAccumSeconds += frameDuration
                // Require ~38ms of energy above onset to reject transient clicks/taps.
                if onsetAccumSeconds >= 0.038 {
                    isSpeaking = true
                    hasEverSpoken = true
                    speechSeconds = onsetAccumSeconds
                    utterancePeak = level
                    silentSeconds = 0
                    trailingSilentSampleCount = 0
                    idleSeconds = 0
                    utteranceSamples = preRoll
                    preRoll.removeAll(keepingCapacity: true)
                    onsetAccumSeconds = 0
                }
            } else {
                onsetAccumSeconds = 0
                if level < 0.24 {
                    ambientFloor = min(0.18, max(0.010, ambientFloor * 0.90 + level * 0.10))
                }
                idleSeconds += frameDuration
                let maxIdle = hasEverSpoken ? config.idleTimeoutSubsequent : config.idleTimeoutFirstWord
                if idleSeconds >= maxIdle {
                    idleTimeout = true
                    idleSeconds = 0
                }
            }
        } else {
            utteranceSamples.append(contentsOf: samples)
            let utteranceDuration = Double(utteranceSamples.count) / sampleRate
            let relativeQuietCeiling = utterancePeak * 0.28

            if level >= onsetThreshold {
                isSpeaking = true
                utterancePeak = max(utterancePeak, level)
                speechSeconds += frameDuration
                silentSeconds = 0
                trailingSilentSampleCount = 0
                idleSeconds = 0
            } else if level < quietThreshold || level < relativeQuietCeiling {
                silentSeconds += frameDuration
                trailingSilentSampleCount += samples.count
                if silentSeconds >= 0.16 {
                    isSpeaking = false
                }
                if level < 0.22 {
                    ambientFloor = min(0.18, max(0.010, ambientFloor * 0.96 + level * 0.04))
                }
            } else {
                // Narrow gray zone between quietThreshold and onsetThreshold: never freeze silence
                // accumulation so steady fan/AC hum cannot deadlock pause detection.
                silentSeconds += frameDuration * 0.70
                trailingSilentSampleCount += samples.count
                if silentSeconds >= 0.20 {
                    isSpeaking = false
                }
                if level < 0.22 {
                    ambientFloor = min(0.18, max(0.010, ambientFloor * 0.97 + level * 0.03))
                }
            }

            let pauseCutReady = silentSeconds >= config.pauseCutSeconds
            let softRolloverReady = utteranceDuration >= config.softRolloverSeconds && silentSeconds >= 0.14
            let hardRolloverReady = utteranceDuration >= config.hardRolloverSeconds

            if pauseCutReady || softRolloverReady || hardRolloverReady {
                emitted = finalizeCurrentUtterance(minSpeech: config.minSpeechSeconds, keepPreRollFromTail: true)
            }
        }

        let pauseProgress: Double
        if emitted == nil && !utteranceSamples.isEmpty && speechSeconds >= config.minSpeechSeconds && silentSeconds > 0.12 && config.pauseCutSeconds > 0 {
            pauseProgress = min(1.0, max(0.0, silentSeconds / config.pauseCutSeconds))
        } else {
            pauseProgress = 0
        }

        return VoiceWordSegmenterTick(
            level: level,
            isSpeaking: isSpeaking,
            emittedSegment: emitted,
            didIdleTimeout: idleTimeout,
            pauseProgress: pauseProgress
        )
    }

    public mutating func flushFinalIfNeeded() -> VoiceWordSegment? {
        defer {
            preRoll.removeAll(keepingCapacity: false)
            utteranceSamples.removeAll(keepingCapacity: false)
            isSpeaking = false
            onsetAccumSeconds = 0
            speechSeconds = 0
            utterancePeak = 0
            silentSeconds = 0
            trailingSilentSampleCount = 0
        }
        guard !utteranceSamples.isEmpty else { return nil }
        return finalizeCurrentUtterance(minSpeech: min(0.14, config.minSpeechSeconds), keepPreRollFromTail: false)
    }

    private mutating func finalizeCurrentUtterance(minSpeech: Double, keepPreRollFromTail: Bool) -> VoiceWordSegment? {
        let shouldEmit = speechSeconds >= minSpeech && !utteranceSamples.isEmpty
        let emittedSegment: VoiceWordSegment?
        if shouldEmit {
            let excessTail = max(0, trailingSilentSampleCount - trailingSilenceKeepLimit)
            let keepCount = max(1, utteranceSamples.count - excessTail)
            let trimmedSamples = keepCount < utteranceSamples.count
                ? Array(utteranceSamples.prefix(keepCount))
                : utteranceSamples
            emittedSegment = VoiceWordSegment(
                sequenceId: nextSequenceId,
                samples: trimmedSamples,
                sampleRate: sampleRate,
                speechDuration: speechSeconds
            )
            nextSequenceId += 1
        } else {
            emittedSegment = nil
        }

        if keepPreRollFromTail {
            let tailKeep = min(utteranceSamples.count, preRollLimit)
            preRoll = tailKeep > 0 ? Array(utteranceSamples.suffix(tailKeep)) : []
        } else {
            preRoll.removeAll(keepingCapacity: true)
        }

        utteranceSamples.removeAll(keepingCapacity: true)
        isSpeaking = false
        onsetAccumSeconds = 0
        speechSeconds = 0
        utterancePeak = 0
        silentSeconds = 0
        trailingSilentSampleCount = 0
        return emittedSegment
    }
}
