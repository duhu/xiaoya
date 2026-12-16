import AppKit
import AVFoundation
import Foundation
import os

// MARK: - Optional Native Meadow Ambience Synthesizer (Default Muted, Swift 6 Real-Time Safe)

@MainActor
final class ForestAmbienceAudioEngine: ObservableObject {
    @Published private(set) var isEnabled: Bool = false

    private struct ControlParams: Sendable {
        var targetGain: Float = 0
        var isNight: Bool = false
    }

    /// Real-time audio render state isolated from MainActor; control updates use a non-blocking try-lock.
    private final class RenderState: @unchecked Sendable {
        let controlLock = OSAllocatedUnfairLock(initialState: ControlParams())
        var cachedTargetGain: Float = 0
        var cachedIsNight: Bool = false
        var currentGain: Float = 0

        // Wind generator state (seeded deterministic LCG + 2-pole gentle lowpass)
        var rngState: UInt32 = 0x9E37_79B9
        var lp1L: Float = 0
        var lp2L: Float = 0
        var lp1R: Float = 0
        var lp2R: Float = 0
        var lfoPhase: Double = 0

        // Gentle periodic birdsong (day) / distant cricket (night) voice
        var voiceCooldown: Double = 2.8
        var voiceActive: Bool = false
        var voiceElapsed: Double = 0
        var voiceDuration: Double = 0.24
        var voiceStartFreq: Double = 2400
        var voiceEndFreq: Double = 3200
        var voicePhase: Double = 0
        var voicePan: Float = 0.5
        var voiceRepeatLeft: Int = 0

        func nextUnitNoise() -> Float {
            rngState = rngState &* 1_664_525 &+ 1_013_904_223
            let norm = Float(rngState >> 8) / Float(1 << 24)
            return norm * 2.0 - 1.0
        }

        func nextUniform() -> Double {
            rngState = rngState &* 1_664_525 &+ 1_013_904_223
            return Double(rngState) / 4_294_967_296.0
        }
    }

    private final class EngineBox: @unchecked Sendable {
        var engine: AVAudioEngine?
        var sourceNode: AVAudioSourceNode?
    }

    private let renderState = RenderState()
    private let engineBox = EngineBox()
    private var resignTask: Task<Void, Never>?

    init() {
        resignTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSApplication.willResignActiveNotification) {
                guard let self else { break }
                self.setEnabled(false)
            }
        }
    }

    deinit {
        resignTask?.cancel()
        engineBox.engine?.stop()
    }

    func setNightMode(_ isNight: Bool) {
        renderState.controlLock.withLock { params in
            params.isNight = isNight
        }
    }

    func toggle() {
        setEnabled(!isEnabled)
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            startIfNeeded()
            renderState.controlLock.withLock { params in
                params.targetGain = 1.0
            }
            isEnabled = true
        } else {
            renderState.controlLock.withLock { params in
                params.targetGain = 0.0
            }
            isEnabled = false
            // Allow ~250ms smooth fade-out before halting audio hardware
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(260))
                guard let self, !self.isEnabled else { return }
                self.teardownEngine()
            }
        }
    }

    func stop() {
        renderState.controlLock.withLock { params in
            params.targetGain = 0.0
        }
        isEnabled = false
        teardownEngine()
    }

    private func startIfNeeded() {
        if let engine = engineBox.engine, engine.isRunning { return }
        teardownEngine()

        let audioEngine = AVAudioEngine()
        let outputFormat = audioEngine.outputNode.outputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 8000 ? outputFormat.sampleRate : 44_100
        guard let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            return
        }

        let node = Self.makeSourceNode(state: renderState, sampleRate: sampleRate, format: renderFormat)
        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: renderFormat)
        audioEngine.mainMixerNode.outputVolume = 0.85

        do {
            try audioEngine.start()
            engineBox.engine = audioEngine
            engineBox.sourceNode = node
        } catch {
            audioEngine.stop()
            engineBox.engine = nil
            engineBox.sourceNode = nil
        }
    }

    private func teardownEngine() {
        if let engine = engineBox.engine {
            engine.stop()
            if let sourceNode = engineBox.sourceNode {
                engine.detach(sourceNode)
            }
        }
        engineBox.engine = nil
        engineBox.sourceNode = nil
    }

    /// Created strictly outside MainActor isolation so CoreAudio's real-time render thread never triggers Swift 6 actor assertions.
    private nonisolated static func makeSourceNode(
        state: RenderState,
        sampleRate: Double,
        format: AVAudioFormat
    ) -> AVAudioSourceNode {
        let dt = 1.0 / sampleRate
        let gainSlew = Float(1.0 / (sampleRate * 0.22))

        return AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            if let latest = state.controlLock.withLockIfAvailable({ $0 }) {
                state.cachedTargetGain = latest.targetGain
                state.cachedIsNight = latest.isNight
            }

            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard !abl.isEmpty else { return noErr }
            let leftBuf = abl[0].mData?.assumingMemoryBound(to: Float.self)
            let rightBuf = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil

            let targetGain = state.cachedTargetGain
            let isNight = state.cachedIsNight
            let twoPi = Double.pi * 2.0

            for frame in 0..<Int(frameCount) {
                // Smooth click-free master envelope
                if state.currentGain < targetGain {
                    state.currentGain = min(targetGain, state.currentGain + gainSlew)
                } else if state.currentGain > targetGain {
                    state.currentGain = max(targetGain, state.currentGain - gainSlew)
                }

                let master = state.currentGain
                if master <= 0.0001 {
                    leftBuf?[frame] = 0
                    rightBuf?[frame] = 0
                    continue
                }

                // 1. Gentle meadow breeze (2-pole lowpass noise modulated by ~0.085Hz slow breath LFO)
                state.lfoPhase += dt * 0.085 * twoPi
                if state.lfoPhase > twoPi { state.lfoPhase -= twoPi }
                let breath = Float(0.55 + 0.45 * sin(state.lfoPhase))
                let cutoffAlpha: Float = isNight ? 0.018 : (0.022 + 0.014 * breath)

                let nL = state.nextUnitNoise()
                let nR = state.nextUnitNoise()
                state.lp1L += cutoffAlpha * (nL - state.lp1L)
                state.lp2L += cutoffAlpha * (state.lp1L - state.lp2L)
                state.lp1R += cutoffAlpha * (nR - state.lp1R)
                state.lp2R += cutoffAlpha * (state.lp1R - state.lp2R)

                let windAmp: Float = (isNight ? 0.052 : 0.078) * (0.68 + 0.32 * breath)
                var outL = state.lp2L * windAmp
                var outR = state.lp2R * windAmp

                // 2. Soft distant birdsong (day/morning/sunset) or quiet summer cricket pulse (night)
                if state.voiceActive {
                    state.voiceElapsed += dt
                    let p = state.voiceElapsed / max(0.01, state.voiceDuration)
                    if p >= 1.0 {
                        state.voiceActive = false
                        if state.voiceRepeatLeft > 0 {
                            state.voiceRepeatLeft -= 1
                            state.voiceCooldown = isNight ? 0.09 : (0.12 + state.nextUniform() * 0.14)
                        } else {
                            state.voiceCooldown = isNight ? (2.8 + state.nextUniform() * 3.8) : (4.2 + state.nextUniform() * 6.5)
                        }
                    } else {
                        let env = Float(sin(p * Double.pi))
                        let smoothEnv = env * env
                        let freq: Double
                        let voiceGain: Float
                        if isNight {
                            // Gentle soft cricket trill (~4150Hz amplitude-pulsed at 22Hz)
                            freq = state.voiceStartFreq
                            let trill = Float(0.5 + 0.5 * sin(state.voiceElapsed * 22.0 * twoPi))
                            voiceGain = 0.014 * smoothEnv * trill
                        } else {
                            // Soft melodic bird chirp glide
                            freq = state.voiceStartFreq + (state.voiceEndFreq - state.voiceStartFreq) * p * p
                            voiceGain = 0.028 * smoothEnv
                        }
                        state.voicePhase += dt * freq * twoPi
                        if state.voicePhase > twoPi { state.voicePhase -= twoPi }
                        let sig = Float(sin(state.voicePhase)) * voiceGain
                        outL += sig * (1.0 - state.voicePan * 0.65)
                        outR += sig * (0.35 + state.voicePan * 0.65)
                    }
                } else {
                    state.voiceCooldown -= dt
                    if state.voiceCooldown <= 0 {
                        state.voiceActive = true
                        state.voiceElapsed = 0
                        state.voicePhase = 0
                        state.voicePan = Float(0.15 + state.nextUniform() * 0.70)
                        if isNight {
                            state.voiceDuration = 0.24 + state.nextUniform() * 0.18
                            state.voiceStartFreq = 3950 + state.nextUniform() * 360
                            state.voiceEndFreq = state.voiceStartFreq
                            if state.voiceRepeatLeft == 0 {
                                state.voiceRepeatLeft = state.nextUniform() > 0.45 ? 1 : 0
                            }
                        } else {
                            let rising = state.nextUniform() > 0.35
                            state.voiceDuration = 0.14 + state.nextUniform() * 0.12
                            let base = 2250 + state.nextUniform() * 950
                            state.voiceStartFreq = base
                            state.voiceEndFreq = rising ? (base + 520 + state.nextUniform() * 480) : (base - 420)
                            if state.voiceRepeatLeft == 0 {
                                state.voiceRepeatLeft = state.nextUniform() > 0.4 ? (state.nextUniform() > 0.5 ? 2 : 1) : 0
                            }
                        }
                    }
                }

                leftBuf?[frame] = max(-0.85, min(0.85, outL * master))
                rightBuf?[frame] = max(-0.85, min(0.85, outR * master))
            }
            return noErr
        }
    }
}
