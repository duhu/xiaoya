import AVFoundation
import Foundation
import XiaoyaAI

/// Ultra-low-latency synthesized sound effects for 小芽英语 9 training games.
/// Uses pure PCM WAV generation (zero external audio files, zero emoji/bloat).
@MainActor
final class EnglishTrainingSoundFX {
    static let shared = EnglishTrainingSoundFX()

    private var correctData: Data?
    private var comboData: Data?
    private var tileTapData: Data?
    private var wrongData: Data?
    private var victoryData: Data?
    private var activePlayer: AVAudioPlayer?

    private init() {}

    func playCorrect(streak: Int) {
        if streak >= 3 {
            let data = comboData ?? {
                let d = Self.makeComboSparkleWAV()
                comboData = d
                return d
            }()
            play(data, volume: 0.58)
        } else {
            let data = correctData ?? {
                let d = XiaoyaAIWAVEncoder.makeHomeworkBlockClearWAV()
                correctData = d
                return d
            }()
            play(data, volume: 0.50)
        }
    }

    func playTileTap() {
        let data = tileTapData ?? {
            let d = XiaoyaAIWAVEncoder.makeHomeworkBlockDropWAV()
            tileTapData = d
            return d
        }()
        play(data, volume: 0.42)
    }

    func playWrong() {
        let data = wrongData ?? {
            let d = Self.makeGentleWrongKnockWAV()
            wrongData = d
            return d
        }()
        play(data, volume: 0.45)
    }

    func playVictory() {
        let data = victoryData ?? {
            let d = XiaoyaAIWAVEncoder.makeHomeworkAllClearedWAV()
            victoryData = d
            return d
        }()
        play(data, volume: 0.58)
    }

    private func play(_ data: Data, volume: Float) {
        guard !data.isEmpty else { return }
        do {
            let player = try AVAudioPlayer(data: data)
            player.volume = volume
            player.prepareToPlay()
            activePlayer?.stop()
            activePlayer = player
            player.play()
        } catch {
            // Sound feedback is purely decorative; fail silently if audio output is unavailable.
        }
    }

    /// Bright ascending triad sparkle for 3+ combo streaks (~0.48s).
    private static func makeComboSparkleWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 0.48
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)
        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            (0.00, 1_046.50, 0.50, 11.0), // C6
            (0.06, 1_318.51, 0.56, 10.0), // E6
            (0.12, 1_567.98, 0.64, 8.2),  // G6
            (0.18, 2_093.00, 0.58, 6.8),  // C7 shimmer
        ]
        let twoPi = 2.0 * Double.pi
        var peak = 0.0
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var acc = 0.0
            for note in notes {
                let dt = t - note.start
                guard dt >= 0 else { continue }
                let attack = min(1.0, dt / 0.0025)
                let env = attack * exp(-note.decay * dt)
                acc += note.gain * env * (sin(twoPi * note.freq * dt) + 0.25 * sin(twoPi * note.freq * 2.0 * dt))
            }
            if t > totalSeconds - 0.04 {
                acc *= max(0.0, (totalSeconds - t) / 0.04)
            }
            raw[i] = acc
            peak = max(peak, abs(acc))
        }
        let scale = peak > 0 ? (0.85 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * scale))) }
        return XiaoyaAIWAVEncoder.encodeMono16BitWAV(samples: samples, sourceSampleRate: Double(sampleRate), targetSampleRate: sampleRate)
    }

    /// Warm, encouraging soft low marimba double-bump (never a harsh buzzer, ~0.26s).
    private static func makeGentleWrongKnockWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 0.26
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)
        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            (0.00, 311.13, 0.54, 18.0), // Eb4
            (0.09, 261.63, 0.62, 15.0), // C4
        ]
        let twoPi = 2.0 * Double.pi
        var peak = 0.0
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var acc = 0.0
            for note in notes {
                let dt = t - note.start
                guard dt >= 0 else { continue }
                let attack = min(1.0, dt / 0.003)
                let env = attack * exp(-note.decay * dt)
                acc += note.gain * env * (sin(twoPi * note.freq * dt) + 0.18 * sin(twoPi * note.freq * 2.0 * dt))
            }
            if t > totalSeconds - 0.03 {
                acc *= max(0.0, (totalSeconds - t) / 0.03)
            }
            raw[i] = acc
            peak = max(peak, abs(acc))
        }
        let scale = peak > 0 ? (0.78 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * scale))) }
        return XiaoyaAIWAVEncoder.encodeMono16BitWAV(samples: samples, sourceSampleRate: Double(sampleRate), targetSampleRate: sampleRate)
    }
}
