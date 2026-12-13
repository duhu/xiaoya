import Foundation

// MARK: - Unified OS-Level Speech Protocols & Wire Models (Aligned with /api/v1/device/models/speech/*)

public struct XiaoyaAISpeechTranscription: Decodable, Equatable, Sendable {
    public let text: String
    public let durationMs: Int

    public init(text: String, durationMs: Int = 0) {
        self.text = text
        self.durationMs = durationMs
    }
}

public struct XiaoyaAISpeechTTSRequest: Codable, Equatable, Sendable {
    public let text: String
    public let voiceProfile: String
    public let style: String?
    public let format: String

    public init(
        text: String,
        voiceProfile: String = "dabing_default",
        style: String? = nil,
        format: String = "mp3"
    ) {
        self.text = text
        self.voiceProfile = voiceProfile
        self.style = style
        self.format = format
    }
}

public struct XiaoyaAISpeechTTSResult: Equatable, Sendable {
    public let audioData: Data
    public let mimeType: String
    public let voiceId: String?
    public let playbackSpeed: Float

    public init(audioData: Data, mimeType: String, voiceId: String? = nil, playbackSpeed: Float = 1.0) {
        self.audioData = audioData
        self.mimeType = mimeType
        self.voiceId = voiceId
        self.playbackSpeed = playbackSpeed
    }
}

public protocol XiaoyaAIASRTransport: Sendable {
    func transcribe(wavData: Data) async throws -> XiaoyaAISpeechTranscription
}

public protocol XiaoyaAITTSTransport: Sendable {
    func synthesize(_ request: XiaoyaAISpeechTTSRequest) async throws -> XiaoyaAISpeechTTSResult
}

// MARK: - Platform Speech Endpoint Configuration (Redacted Logging)

public struct XiaoyaAISpeechEndpointConfig: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let transcriptionsURL: URL
    public let ttsURL: URL
    public let authorization: String

    public init(transcriptionsURL: URL, ttsURL: URL, authorization: String) {
        self.transcriptionsURL = transcriptionsURL
        self.ttsURL = ttsURL
        self.authorization = authorization
    }

    public var description: String {
        "speechEndpoint(asr: \(transcriptionsURL.absoluteString), tts: \(ttsURL.absoluteString), auth: <redacted>)"
    }

    public var debugDescription: String { description }
}

// MARK: - Unified XiaoyaPlatform Speech Client (Reuses Family Qwen-ASR & Platform TTS)

private final class XiaoyaAISpeechNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public struct XiaoyaAIPlatformSpeechClient: XiaoyaAIASRTransport, XiaoyaAITTSTransport {
    public let config: XiaoyaAISpeechEndpointConfig
    public let asrTimeoutSeconds: TimeInterval
    public let ttsTimeoutSeconds: TimeInterval
    private let customProtocolClasses: [AnyClass]?

    public init(
        config: XiaoyaAISpeechEndpointConfig,
        asrTimeoutSeconds: TimeInterval = 25,
        ttsTimeoutSeconds: TimeInterval = 12,
        protocolClasses: [AnyClass]? = nil
    ) {
        self.config = config
        self.asrTimeoutSeconds = asrTimeoutSeconds
        self.ttsTimeoutSeconds = ttsTimeoutSeconds
        self.customProtocolClasses = protocolClasses
    }

    public func transcribe(wavData: Data) async throws -> XiaoyaAISpeechTranscription {
        guard XiaoyaAIHelperEnvironment.isValidHTTPURL(config.transcriptionsURL) else {
            throw XiaoyaAIChatError.missingEndpoint
        }
        let cleanAuth = config.authorization.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanAuth.isEmpty else { throw XiaoyaAIChatError.missingCredential }
        guard !wavData.isEmpty else {
            throw XiaoyaAIChatError.httpStatus(400, "录音内容为空")
        }

        var req = URLRequest(url: config.transcriptionsURL)
        req.httpMethod = "POST"
        req.timeoutInterval = asrTimeoutSeconds
        req.setValue(cleanAuth, forHTTPHeaderField: "Authorization")
        req.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        req.httpBody = wavData

        let (data, http) = try await perform(req, timeout: asrTimeoutSeconds)
        guard http.statusCode == 200 else {
            throw mapError(status: http.statusCode, data: data)
        }
        do {
            return try JSONDecoder().decode(XiaoyaAISpeechTranscription.self, from: data)
        } catch {
            throw XiaoyaAIChatError.networkFailure("语音识别响应格式无效")
        }
    }

    public func synthesize(_ request: XiaoyaAISpeechTTSRequest) async throws -> XiaoyaAISpeechTTSResult {
        guard XiaoyaAIHelperEnvironment.isValidHTTPURL(config.ttsURL) else {
            throw XiaoyaAIChatError.missingEndpoint
        }
        let cleanAuth = config.authorization.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanAuth.isEmpty else { throw XiaoyaAIChatError.missingCredential }

        var req = URLRequest(url: config.ttsURL)
        req.httpMethod = "POST"
        req.timeoutInterval = ttsTimeoutSeconds
        req.setValue(cleanAuth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(request)

        let (data, http) = try await perform(req, timeout: ttsTimeoutSeconds)
        guard http.statusCode == 200 else {
            throw mapError(status: http.statusCode, data: data)
        }
        guard !data.isEmpty else {
            throw XiaoyaAIChatError.networkFailure("语音合成返回空音频")
        }
        let mimeType = http.mimeType ?? http.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg"
        let voiceId = http.value(forHTTPHeaderField: "X-Xiaoya-Voice-Id")
        let parsedSpeed = http.value(forHTTPHeaderField: "X-Xiaoya-TTS-Speed").flatMap(Float.init) ?? 1.0
        let playbackSpeed = min(1.3, max(0.7, parsedSpeed))
        return XiaoyaAISpeechTTSResult(audioData: data, mimeType: mimeType, voiceId: voiceId, playbackSpeed: playbackSpeed)
    }

    private func perform(_ request: URLRequest, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        let cfg = XiaoyaPlatformHTTP.ephemeralConfiguration(for: request.url)
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 5
        if let customProtocolClasses {
            cfg.protocolClasses = customProtocolClasses
        }
        let delegate = XiaoyaAISpeechNoRedirectDelegate()
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw XiaoyaAIChatError.networkFailure("未收到有效 HTTP 响应")
            }
            return (data, http)
        } catch let err as XiaoyaAIChatError {
            throw err
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlErr as URLError where urlErr.code == .cancelled || Task.isCancelled {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw XiaoyaAIChatError.networkFailure(error.localizedDescription)
        }
    }

    private func mapError(status: Int, data: Data) -> XiaoyaAIChatError {
        let snippet = XiaoyaAISSEParser.extractErrorSnippet(from: data)
        if status == 401 {
            return .deviceAuthRequired(snippet)
        }
        if status == 404 || status == 501 {
            return .platformEndpointNotDeployed
        }
        return .httpStatus(status, snippet)
    }
}

// MARK: - Pure 16kHz Mono 16-bit PCM WAV Encoder (Unit-Testable)

public enum XiaoyaAIWAVEncoder {
    /// Resamples Float32 mono samples from `sourceSampleRate` to `targetSampleRate` (default 16 kHz)
    /// and encodes a standard RIFF/WAVE 16-bit signed PCM payload ready for `Qwen3-ASR`.
    public static func encodeMono16BitWAV(
        samples: [Float],
        sourceSampleRate: Double,
        targetSampleRate: Int = 16_000
    ) -> Data {
        guard !samples.isEmpty, sourceSampleRate > 0, targetSampleRate > 0 else {
            return Data()
        }

        let ratio = sourceSampleRate / Double(targetSampleRate)
        let outCount = max(1, Int(Double(samples.count) / ratio))
        var pcm16 = [Int16](repeating: 0, count: outCount)

        for i in 0..<outCount {
            let srcPos = Double(i) * ratio
            let idx0 = min(samples.count - 1, Int(srcPos))
            let idx1 = min(samples.count - 1, idx0 + 1)
            let frac = Float(srcPos - Double(idx0))
            let interpolated = samples[idx0] * (1.0 - frac) + samples[idx1] * frac
            let clamped = max(-1.0, min(1.0, interpolated))
            pcm16[i] = Int16((clamped * Float(Int16.max)).rounded())
        }

        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(targetSampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataBytes = UInt32(pcm16.count * 2)
        let riffChunkSize = 36 + dataBytes

        var wav = Data(capacity: 44 + Int(dataBytes))
        wav.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendLE(riffChunkSize, to: &wav)
        wav.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        wav.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendLE(UInt32(16), to: &wav)                    // Subchunk1Size (PCM)
        appendLE(UInt16(1), to: &wav)                     // AudioFormat (1 = PCM)
        appendLE(numChannels, to: &wav)
        appendLE(UInt32(targetSampleRate), to: &wav)
        appendLE(byteRate, to: &wav)
        appendLE(blockAlign, to: &wav)
        appendLE(bitsPerSample, to: &wav)
        wav.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendLE(dataBytes, to: &wav)
        for sample in pcm16 {
            appendLE(sample, to: &wav)
        }
        return wav
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    /// Synthesizes a warm, kid-friendly 3-note ascending wind-chime / marimba triad (C5 -> E5 -> G5)
    /// encoded as a 24 kHz 16-bit mono RIFF/WAVE payload with zero external asset dependency.
    public static func makeGentleRestChimeWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 1.25
        let totalSamples = Int(Double(sampleRate) * totalSeconds)
        var samples = [Float](repeating: 0, count: totalSamples)

        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            (0.00, 523.25, 0.34, 4.4), // C5
            (0.18, 659.25, 0.36, 4.0), // E5
            (0.36, 783.99, 0.42, 3.1), // G5 (lingers warmly)
        ]

        let twoPi = 2.0 * Double.pi
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var sum = 0.0
            for note in notes {
                let dt = t - note.start
                guard dt >= 0 else { continue }
                let attack = min(1.0, dt / 0.012)
                let env = attack * exp(-note.decay * dt)
                let fundamental = sin(twoPi * note.freq * dt)
                let overtone2 = 0.26 * sin(twoPi * (note.freq * 2.0) * dt) * exp(-2.5 * dt)
                let overtone3 = 0.08 * sin(twoPi * (note.freq * 3.0) * dt) * exp(-4.8 * dt)
                sum += note.gain * env * (fundamental + overtone2 + overtone3)
            }
            let tailStart = totalSeconds - 0.08
            let tailScale = t > tailStart ? max(0.0, (totalSeconds - t) / 0.08) : 1.0
            samples[i] = Float(max(-0.92, min(0.92, sum * tailScale)))
        }

        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }

    /// Synthesizes a crisp, room-audible school-bell double chime (24 kHz mono 16-bit PCM WAV, ~2.55s)
    /// for Round 1 of the post-focus rest alarm: bright metallic glockenspiel arpeggio followed by
    /// two energetic double-hit ring bursts.
    public static func makeBrightSchoolBellRestAlarmWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 2.55
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)

        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            // Brisk ascending call (叮-铃-铃-铃)
            (0.00, 783.99, 0.44, 6.2),   // G5
            (0.10, 987.77, 0.48, 5.8),   // B5
            (0.20, 1174.66, 0.54, 5.2),  // D6
            (0.30, 1567.98, 0.62, 4.2),  // G6
            // Urgent double-ring (叮-叮!)
            (0.84, 1174.66, 0.56, 6.4),  // D6
            (0.96, 1567.98, 0.68, 5.2),  // G6
            (1.10, 1567.98, 0.72, 3.6),  // G6
            // Confirming final double-ring (叮-叮!)
            (1.64, 1174.66, 0.58, 6.4),  // D6
            (1.76, 1567.98, 0.72, 4.8),  // G6
            (1.90, 1567.98, 0.76, 3.0),  // G6
        ]

        let twoPi = 2.0 * Double.pi
        var peak = 0.0
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var acc = 0.0
            for note in notes {
                let dt = t - note.start
                guard dt >= 0 else { continue }
                let attack = min(1.0, dt / 0.0035)
                let env = attack * exp(-note.decay * dt)
                let sig = sin(twoPi * note.freq * dt)
                    + 0.40 * sin(twoPi * note.freq * 2.0 * dt) * exp(-3.2 * dt)
                    + 0.18 * sin(twoPi * note.freq * 3.0 * dt) * exp(-5.5 * dt)
                    + 0.09 * sin(twoPi * note.freq * 4.03 * dt) * exp(-8.5 * dt)
                acc += note.gain * env * sig
            }
            let tailStart = totalSeconds - 0.10
            if t > tailStart {
                acc *= max(0.0, (totalSeconds - t) / 0.10)
            }
            raw[i] = acc
            let mag = abs(acc)
            if mag > peak { peak = mag }
        }

        let normScale = peak > 0 ? (0.88 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * normScale))) }
        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }

    /// Synthesizes an escalated triple-pulse desk alarm (24 kHz mono 16-bit PCM WAV, ~2.60s)
    /// for Rounds 2+ when the child has not yet returned from rest: three punchy high-clarity
    /// alarm pulse bursts finishing on a crisp ascending C7 alert tone.
    public static func makeUrgentPulseRestAlarmWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 2.60
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)

        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            // Burst 1
            (0.00, 1318.51, 0.56, 11.5), // E6
            (0.11, 1760.00, 0.66, 9.5),  // A6
            (0.26, 1318.51, 0.56, 11.5), // E6
            (0.37, 1760.00, 0.70, 7.2),  // A6
            // Burst 2
            (0.84, 1318.51, 0.60, 11.5), // E6
            (0.95, 1760.00, 0.70, 9.5),  // A6
            (1.10, 1318.51, 0.60, 11.5), // E6
            (1.21, 1760.00, 0.74, 7.2),  // A6
            // Burst 3 (ascending alert finish)
            (1.68, 1318.51, 0.64, 11.0), // E6
            (1.79, 1760.00, 0.74, 8.8),  // A6
            (1.92, 2093.00, 0.80, 4.2),  // C7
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
                let sig = sin(twoPi * note.freq * dt)
                    + 0.34 * sin(twoPi * note.freq * 2.0 * dt) * exp(-4.5 * dt)
                    + 0.14 * sin(twoPi * note.freq * 3.0 * dt) * exp(-7.5 * dt)
                    + 0.06 * sin(twoPi * note.freq * 5.0 * dt) * exp(-12.0 * dt)
                acc += note.gain * env * sig
            }
            let tailStart = totalSeconds - 0.10
            if t > tailStart {
                acc *= max(0.0, (totalSeconds - t) / 0.10)
            }
            raw[i] = acc
            let mag = abs(acc)
            if mag > peak { peak = mag }
        }

        let normScale = peak > 0 ? (0.90 / peak) : 1.0
        let samples = raw.map { Float(max(-0.96, min(0.96, $0 * normScale))) }
        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }

    /// Synthesizes a short, warm wooden block drop thud (24 kHz mono 16-bit PCM WAV, ~0.18s)
    /// when a homework block lands onto the desktop tower.
    public static func makeHomeworkBlockDropWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 0.18
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)

        let twoPi = 2.0 * Double.pi
        var peak = 0.0
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            // Primary warm marimba / wood-block strike (descending woody pitch)
            let attack = min(1.0, t / 0.0022)
            let bodyFreq = 290.0 + 130.0 * exp(-42.0 * t)
            let body = sin(twoPi * bodyFreq * t) * exp(-24.0 * t)
            // Crisp wooden overtone knock
            let knock = 0.52 * sin(twoPi * 760.0 * t) * exp(-36.0 * t)
                + 0.24 * sin(twoPi * 1_420.0 * t) * exp(-55.0 * t)
            // Subtle secondary settle tap at 58ms
            var settle = 0.0
            let dt2 = t - 0.058
            if dt2 >= 0 {
                let a2 = min(1.0, dt2 / 0.002)
                settle = 0.30 * a2 * sin(twoPi * 360.0 * dt2) * exp(-32.0 * dt2)
            }
            var sample = attack * (body + knock) + settle
            let tailStart = totalSeconds - 0.025
            if t > tailStart {
                sample *= max(0.0, (totalSeconds - t) / 0.025)
            }
            raw[i] = sample
            let mag = abs(sample)
            if mag > peak { peak = mag }
        }

        let normScale = peak > 0 ? (0.82 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * normScale))) }
        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }

    /// Synthesizes a crisp match-3 pop + bright sparkle chime (24 kHz mono 16-bit PCM WAV, ~0.42s)
    /// when a child clears a homework block from the tower.
    public static func makeHomeworkBlockClearWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 0.42
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)

        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            (0.035, 880.00, 0.54, 12.5),  // A5
            (0.105, 1_318.51, 0.66, 9.2), // E6
            (0.165, 1_760.00, 0.56, 7.8), // A6 sparkle
        ]

        let twoPi = 2.0 * Double.pi
        var peak = 0.0
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var acc = 0.0
            // Crisp bubble/wood pop chirp in the first 55ms (340 Hz -> 940 Hz)
            if t < 0.065 {
                let attack = min(1.0, t / 0.002)
                let sweepPhase = twoPi * (340.0 * t + 4_800.0 * t * t)
                acc += 0.72 * attack * exp(-46.0 * t) * sin(sweepPhase)
            }
            for note in notes {
                let dt = t - note.start
                guard dt >= 0 else { continue }
                let attack = min(1.0, dt / 0.0028)
                let env = attack * exp(-note.decay * dt)
                let sig = sin(twoPi * note.freq * dt)
                    + 0.30 * sin(twoPi * note.freq * 2.0 * dt) * exp(-5.0 * dt)
                    + 0.12 * sin(twoPi * note.freq * 3.0 * dt) * exp(-9.0 * dt)
                acc += note.gain * env * sig
            }
            let tailStart = totalSeconds - 0.045
            if t > tailStart {
                acc *= max(0.0, (totalSeconds - t) / 0.045)
            }
            raw[i] = acc
            let mag = abs(acc)
            if mag > peak { peak = mag }
        }

        let normScale = peak > 0 ? (0.86 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * normScale))) }
        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }

    /// Synthesizes a bright 4-note rising celebration arpeggio (24 kHz mono 16-bit PCM WAV, ~0.88s)
    /// when the final homework block of the day is cleared.
    public static func makeHomeworkAllClearedWAV() -> Data {
        let sampleRate = 24_000
        let totalSeconds = 0.88
        let totalSamples = Int((Double(sampleRate) * totalSeconds).rounded())
        var raw = [Double](repeating: 0, count: totalSamples)

        let notes: [(start: Double, freq: Double, gain: Double, decay: Double)] = [
            (0.00, 523.25, 0.46, 8.5),    // C5
            (0.08, 659.25, 0.50, 8.0),    // E5
            (0.16, 783.99, 0.56, 7.2),    // G5
            (0.24, 1_046.50, 0.72, 4.4),  // C6
            (0.32, 1_318.51, 0.42, 5.2),  // E6 shimmer
            (0.36, 1_567.98, 0.36, 5.6),  // G6 shimmer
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
                let sig = sin(twoPi * note.freq * dt)
                    + 0.32 * sin(twoPi * note.freq * 2.0 * dt) * exp(-4.2 * dt)
                    + 0.14 * sin(twoPi * note.freq * 3.0 * dt) * exp(-7.5 * dt)
                acc += note.gain * env * sig
            }
            let tailStart = totalSeconds - 0.08
            if t > tailStart {
                acc *= max(0.0, (totalSeconds - t) / 0.08)
            }
            raw[i] = acc
            let mag = abs(acc)
            if mag > peak { peak = mag }
        }

        let normScale = peak > 0 ? (0.88 / peak) : 1.0
        let samples = raw.map { Float(max(-0.95, min(0.95, $0 * normScale))) }
        return encodeMono16BitWAV(
            samples: samples,
            sourceSampleRate: Double(sampleRate),
            targetSampleRate: sampleRate
        )
    }
}

// MARK: - OS-Level Hardware Push-to-Talk Notifications (Sandbox-Safe, Nil UserInfo)

public enum XiaoyaHardwareVoicePTT {
    /// Posted via `DistributedNotificationCenter.default()` (nil userInfo) when the dedicated physical voice key is pressed down.
    public static let downNotification = Notification.Name("cn.pang.xiaoya.hardwareVoicePTT.down")
    /// Posted via `DistributedNotificationCenter.default()` (nil userInfo) when the dedicated physical voice key is released.
    public static let upNotification = Notification.Name("cn.pang.xiaoya.hardwareVoicePTT.up")
    /// Posted via `DistributedNotificationCenter.default()` (nil userInfo) to cancel an active physical voice hold.
    public static let cancelNotification = Notification.Name("cn.pang.xiaoya.hardwareVoicePTT.cancel")
}
