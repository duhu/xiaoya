import AVFoundation
import Foundation
import Testing
@testable import XiaoyaAI

private struct StubTransport: XiaoyaAIChatTransport {
    let result: Result<[XiaoyaAIStreamEvent], Error>

    func streamChat(_ request: XiaoyaAIChatRequest) -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
        let result = self.result
        return AsyncThrowingStream { continuation in
            switch result {
            case .success(let events):
                for event in events {
                    continuation.yield(event)
                }
                continuation.finish()
            case .failure(let err):
                continuation.finish(throwing: err)
            }
        }
    }
}

@Suite("XiaoyaAI Foundation")
struct XiaoyaAITests {
    @Test("SSE parser handles deltas, usage, DONE, and malformed lines")
    func sseParser() {
        #expect(XiaoyaAISSEParser.parseLine(": keep-alive").isEmpty)
        #expect(XiaoyaAISSEParser.parseLine("data: {broken").isEmpty)
        #expect(XiaoyaAISSEParser.parseLine("data: [DONE]") == [.finished])

        let delta = XiaoyaAISSEParser.parseLine(#"data: {"choices":[{"delta":{"content":"你好小芽"}}]}"#)
        #expect(delta == [.delta("你好小芽")])

        let usage = XiaoyaAISSEParser.parseLine(#"data: {"choices":[],"usage":{"prompt_tokens":1000,"completion_tokens":100,"total_tokens":1100}}"#)
        #expect(usage.count == 1)
        if case .usage(let u) = usage[0] {
            #expect(u.promptTokens == 1000)
            #expect(u.completionTokens == 100)
            #expect(u.totalTokens == 1100)
        } else {
            Issue.record("Expected usage event")
        }
    }

    @Test("Wire builder formats platform-managed request headers and multimodal JPEG parts")
    func wireBuilderPlatformAndDirect() throws {
        let req = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.freeDesk",
            messages: [
                XiaoyaAIMessage(role: .system, text: "系统提示"),
                XiaoyaAIMessage(role: .user, parts: [
                    .imageJPEG(Data([0xFF, 0xD8, 0xFF])),
                    .text("看一下右侧试卷")
                ])
            ],
            modelId: nil,
            temperature: 0.3,
            maxTokens: 900,
            metadata: ["source": "desk_camera"]
        )

        let platformEndpoint = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: URL(string: "http://127.0.0.1:8087/api/v1/device/models/chat/completions")!,
            authorization: "Bearer dev-token-123"
        )
        let urlReq = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: req, endpoint: platformEndpoint)
        #expect(urlReq.value(forHTTPHeaderField: "Authorization") == "Bearer dev-token-123")
        #expect(urlReq.value(forHTTPHeaderField: "X-Xiaoya-Capability") == "vision")
        #expect(urlReq.value(forHTTPHeaderField: "X-Xiaoya-Scenario") == "exam.freeDesk")

        let body = try #require(urlReq.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["capability"] as? String == "vision")
        #expect(json["scenario"] as? String == "exam.freeDesk")
        #expect(json["model"] == nil) // Platform selects default via /admin/models
        let msgs = try #require(json["messages"] as? [[String: Any]])
        #expect(msgs.count == 2)
        let userParts = try #require(msgs[1]["content"] as? [[String: Any]])
        #expect(userParts.count == 2)
        #expect(userParts[0]["type"] as? String == "image_url")
        #expect(userParts[1]["type"] as? String == "text")

        // DashScope LTAI AccessKey guard
        let badDashScope = XiaoyaAIEndpointConfig.directOpenAI(
            chatCompletionsURL: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!,
            apiKey: "LTAI5tInvalidRamKey",
            modelId: "qwen3-vl-plus"
        )
        #expect(throws: XiaoyaAIChatError.self) {
            _ = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: req, endpoint: badDashScope)
        }
    }

    @Test("Routing transport prefers platform and seamlessly falls back to direct on 404/501")
    func routingTransportFallbackAndDirectOverride() async throws {
        let platformEP = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: URL(string: "http://bamserver.local:8087/api/v1/device/models/chat/completions")!,
            authorization: "Bearer device-token"
        )
        let directEP = XiaoyaAIEndpointConfig.directOpenAI(
            chatCompletionsURL: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!,
            apiKey: "sk-local-fallback",
            modelId: "qwen3-vl-plus"
        )
        let sampleReq = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.freeDesk",
            messages: [XiaoyaAIMessage(role: .user, text: "hi")]
        )

        // Case 1: Platform returns 404/501 (not deployed yet) -> auto fallback to direct!
        final class RouteRecorder: @unchecked Sendable {
            var routes: [XiaoyaAIRouteOrigin] = []
        }
        let recorder = RouteRecorder()
        let router = XiaoyaAIRoutingChatTransport(
            platformEndpoint: platformEP,
            directEndpoint: directEP,
            preferPlatform: true,
            onRouteSelected: { recorder.routes.append($0) },
            transportFactory: { ep in
                if ep.isPlatformManaged {
                    return StubTransport(result: .failure(XiaoyaAIChatError.platformEndpointNotDeployed))
                }
                return StubTransport(result: .success([.delta("本地直连回复"), .finished]))
            }
        )

        var collected: [XiaoyaAIStreamEvent] = []
        for try await event in router.streamChat(sampleReq) {
            collected.append(event)
        }
        #expect(collected == [.delta("本地直连回复"), .finished])
        #expect(recorder.routes == [.platformManaged, .fallbackDirectOpenAI])

        // Case 1b: Platform times out / LAN unreachable before emitting bytes -> auto fallback to direct!
        let timeoutRecorder = RouteRecorder()
        let timeoutRouter = XiaoyaAIRoutingChatTransport(
            platformEndpoint: platformEP,
            directEndpoint: directEP,
            preferPlatform: true,
            onRouteSelected: { timeoutRecorder.routes.append($0) },
            transportFactory: { ep in
                if ep.isPlatformManaged {
                    return StubTransport(result: .failure(XiaoyaAIChatError.networkFailure("The request timed out.")))
                }
                return StubTransport(result: .success([.delta("超时自动兜底成功"), .finished]))
            }
        )
        var timeoutCollected: [XiaoyaAIStreamEvent] = []
        for try await event in timeoutRouter.streamChat(sampleReq) {
            timeoutCollected.append(event)
        }
        #expect(timeoutCollected == [.delta("超时自动兜底成功"), .finished])
        #expect(timeoutRecorder.routes == [.platformManaged, .fallbackDirectOpenAI])

        // Case 2: Platform returns 401 deviceAuthRequired -> MUST NOT mask auth failure with fallback!
        let authRouter = XiaoyaAIRoutingChatTransport(
            platformEndpoint: platformEP,
            directEndpoint: directEP,
            preferPlatform: true,
            transportFactory: { ep in
                if ep.isPlatformManaged {
                    return StubTransport(result: .failure(XiaoyaAIChatError.deviceAuthRequired("expired")))
                }
                return StubTransport(result: .success([.delta("should not run"), .finished]))
            }
        )
        await #expect(throws: XiaoyaAIChatError.deviceAuthRequired("expired")) {
            for try await _ in authRouter.streamChat(sampleReq) {}
        }

        // Case 3: preferPlatform = false -> routes straight to direct
        let directRecorder = RouteRecorder()
        let directRouter = XiaoyaAIRoutingChatTransport(
            platformEndpoint: platformEP,
            directEndpoint: directEP,
            preferPlatform: false,
            onRouteSelected: { directRecorder.routes.append($0) },
            transportFactory: { _ in StubTransport(result: .success([.delta("direct"), .finished])) }
        )
        for try await _ in directRouter.streamChat(sampleReq) {}
        #expect(directRecorder.routes == [.directOpenAI])
    }

    @Test("Helper environment round-trips platform AI chat credentials cleanly")
    func helperEnvironmentRoundTrip() throws {
        let chatURL = URL(string: "http://127.0.0.1:8087/api/v1/device/models/chat/completions")!
        let modelsURL = URL(string: "http://127.0.0.1:8087/api/v1/device/models")!
        let env = XiaoyaAIHelperEnvironment.makeEnvironment(
            chatURL: chatURL,
            authorization: "Bearer secret-device-tok",
            modelsURL: modelsURL
        )
        let loaded = try #require(XiaoyaAIHelperEnvironment.loadPlatformConfig(from: env))
        #expect(loaded == .platformManaged(
            chatCompletionsURL: chatURL,
            authorization: "Bearer secret-device-tok",
            modelsRegistryURL: modelsURL
        ))
        #expect(XiaoyaAIHelperEnvironment.loadPlatformConfig(from: [:]) == nil)
    }

    @Test("Security: endpoint descriptions redact secrets, non-HTTP URLs rejected, and in-band SSE errors throw")
    func securityRedactionSchemeValidationAndInBandSSEErrors() throws {
        // 1. Secret redaction in description & debugDescription
        let platformEP = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: URL(string: "https://home.xiaoya.local/api/v1/device/models/chat/completions")!,
            authorization: "Bearer super-secret-device-token-999"
        )
        let directEP = XiaoyaAIEndpointConfig.directOpenAI(
            chatCompletionsURL: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!,
            apiKey: "sk-super-secret-api-key-888",
            modelId: "qwen3-vl-plus"
        )
        #expect(!String(describing: platformEP).contains("super-secret-device-token-999"))
        #expect(!String(reflecting: platformEP).contains("super-secret-device-token-999"))
        #expect(!String(describing: directEP).contains("sk-super-secret-api-key-888"))
        #expect(!String(reflecting: directEP).contains("sk-super-secret-api-key-888"))

        // 2. Reject non-HTTP(S) URLs in helper environment and wire builder
        let fileEnv: [String: String] = [
            XiaoyaAIHelperEnvironment.chatURLKey: "file:///etc/passwd",
            XiaoyaAIHelperEnvironment.chatAuthKey: "Bearer tok"
        ]
        #expect(XiaoyaAIHelperEnvironment.loadPlatformConfig(from: fileEnv) == nil)

        let badReq = XiaoyaAIChatRequest(capability: .llm, scenarioId: "test", messages: [XiaoyaAIMessage(role: .user, text: "hi")])
        let badFileEP = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: URL(string: "file:///tmp/evil")!,
            authorization: "Bearer tok"
        )
        #expect(throws: XiaoyaAIChatError.missingEndpoint) {
            _ = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: badReq, endpoint: badFileEP)
        }

        // 3. In-band SSE JSON error frame MUST throw instead of silently finishing empty
        #expect(throws: XiaoyaAIChatError.httpStatus(200, "Quota exceeded")) {
            _ = try XiaoyaAISSEParser.parseLineOrThrow(#"data: {"error":{"message":"Quota exceeded","code":"rate_limit"}}"#)
        }
    }

    @Test("OpenAI wire transport end-to-end over URLProtocol: SSE, 200 JSON error, 401, 404 route distinction, and redirect block")
    func openAITransportURLProtocolWireTests() async throws {
        final class MockWireProtocol: URLProtocol, @unchecked Sendable {
            private static let lock = NSLock()
            nonisolated(unsafe) private static var handler: ((URLRequest) -> (Int, [String: String], Data))?

            static func setHandler(_ fn: @escaping @Sendable (URLRequest) -> (Int, [String: String], Data)) {
                lock.withLock { handler = fn }
            }

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

            override func startLoading() {
                let fn = Self.lock.withLock { Self.handler }
                guard let fn, let url = request.url else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                    return
                }
                let (status, headers, body) = fn(request)
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !body.isEmpty {
                    client?.urlProtocol(self, didLoad: body)
                }
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let platformURL = URL(string: "http://xiaoya-wire-test.local:8087/api/v1/device/models/chat/completions")!
        let platformEP = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: platformURL,
            authorization: "Bearer dev-wire-tok"
        )
        let transport = XiaoyaAIOpenAIChatTransport(
            endpoint: platformEP,
            protocolClasses: [MockWireProtocol.self]
        )
        let req = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.freeDesk",
            messages: [XiaoyaAIMessage(role: .user, text: "hello")]
        )

        // 1. Live SSE stream with usage and [DONE]
        MockWireProtocol.setHandler { incoming in
            #expect(incoming.value(forHTTPHeaderField: "Authorization") == "Bearer dev-wire-tok")
            #expect(incoming.value(forHTTPHeaderField: "X-Xiaoya-Capability") == "vision")
            let sse = """
            data: {"choices":[{"delta":{"content":"你好"}}]}

            data: {"choices":[{"delta":{"content":"小芽"}}]}

            data: {"choices":[],"usage":{"prompt_tokens":120,"completion_tokens":15,"total_tokens":135}}

            data: [DONE]

            """
            return (200, ["Content-Type": "text/event-stream"], Data(sse.utf8))
        }

        var events: [XiaoyaAIStreamEvent] = []
        for try await ev in transport.streamChat(req) {
            events.append(ev)
        }
        #expect(events == [
            .delta("你好"),
            .delta("小芽"),
            .usage(XiaoyaAIUsage(promptTokens: 120, completionTokens: 15, totalTokens: 135, estimatedCostYuan: 0)),
            .finished
        ])

        // 2. Platform 404 WITHOUT X-Xiaoya-Route -> platformEndpointNotDeployed
        MockWireProtocol.setHandler { _ in (404, ["Content-Type": "text/plain"], Data("Not Found".utf8)) }
        await #expect(throws: XiaoyaAIChatError.platformEndpointNotDeployed) {
            for try await _ in transport.streamChat(req) {}
        }

        // 3. Platform 404 WITH X-Xiaoya-Route: chat-completions -> real httpStatus(404), NOT undeployed!
        MockWireProtocol.setHandler { _ in
            (404, ["Content-Type": "application/json", "X-Xiaoya-Route": "chat-completions"], Data(#"{"error":{"message":"Model slot disabled"}}"#.utf8))
        }
        await #expect(throws: XiaoyaAIChatError.httpStatus(404, "Model slot disabled")) {
            for try await _ in transport.streamChat(req) {}
        }

        // 4. Platform 401 -> deviceAuthRequired
        MockWireProtocol.setHandler { _ in (401, ["Content-Type": "application/json"], Data(#"{"message":"Token revoked"}"#.utf8)) }
        await #expect(throws: XiaoyaAIChatError.deviceAuthRequired("Token revoked")) {
            for try await _ in transport.streamChat(req) {}
        }

        // 5. Non-streaming 200 application/json error -> throws httpStatus(200, ...)
        MockWireProtocol.setHandler { _ in (200, ["Content-Type": "application/json"], Data(#"{"error":{"message":"Upstream overload"}}"#.utf8)) }
        await #expect(throws: XiaoyaAIChatError.httpStatus(200, "Upstream overload")) {
            for try await _ in transport.streamChat(req) {}
        }

        // 6. 302 Redirect -> MUST NOT follow redirect (returns httpStatus(302) directly without leaking token)
        MockWireProtocol.setHandler { _ in
            (302, ["Location": "https://evil.example/steal"], Data())
        }
        await #expect(throws: XiaoyaAIChatError.httpStatus(302, "")) {
            for try await _ in transport.streamChat(req) {}
        }
    }

    @Test("WAV encoder produces valid 16kHz 16-bit mono RIFF/WAVE payload")
    func wavEncoderProducesValid16kHzMonoPCM() {
        // 0.5 seconds at 48kHz -> 8000 samples at 16kHz -> 16000 PCM bytes + 44 header bytes = 16044 bytes
        let samples = [Float](repeating: 0.25, count: 24_000)
        let wav = XiaoyaAIWAVEncoder.encodeMono16BitWAV(samples: samples, sourceSampleRate: 48_000, targetSampleRate: 16_000)
        #expect(wav.count == 44 + 8_000 * 2)
        #expect(String(decoding: wav[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<12], as: UTF8.self) == "WAVE")
        #expect(String(decoding: wav[36..<40], as: UTF8.self) == "data")
        #expect(XiaoyaAIWAVEncoder.encodeMono16BitWAV(samples: [], sourceSampleRate: 48_000).isEmpty)
    }

    @Test("Platform speech client handles Qwen-ASR, TTS binary audio, 401 revocation, redirect block, and env redaction")
    func platformSpeechClientWireAndEnvTests() async throws {
        let asrURL = URL(string: "http://xiaoya-speech-test.local:8087/api/v1/device/models/speech/transcriptions")!
        let ttsURL = URL(string: "http://xiaoya-speech-test.local:8087/api/v1/device/models/speech/tts")!
        let chatURL = URL(string: "http://xiaoya-speech-test.local:8087/api/v1/device/models/chat/completions")!

        let env = XiaoyaAIHelperEnvironment.makeEnvironment(
            chatURL: chatURL,
            authorization: "Bearer speech-secret-tok-777",
            asrURL: asrURL,
            ttsURL: ttsURL
        )
        let speechCfg = try #require(XiaoyaAIHelperEnvironment.loadPlatformSpeechConfig(from: env))
        #expect(speechCfg.transcriptionsURL == asrURL)
        #expect(speechCfg.ttsURL == ttsURL)
        #expect(!String(describing: speechCfg).contains("speech-secret-tok-777"))

        // Reject file:// scheme
        var badEnv = env
        badEnv[XiaoyaAIHelperEnvironment.asrURLKey] = "file:///etc/passwd"
        #expect(XiaoyaAIHelperEnvironment.loadPlatformSpeechConfig(from: badEnv) == nil)

        final class MockSpeechProtocol: URLProtocol, @unchecked Sendable {
            private static let lock = NSLock()
            nonisolated(unsafe) private static var handler: ((URLRequest) -> (Int, [String: String], Data))?
            static func setHandler(_ fn: @escaping @Sendable (URLRequest) -> (Int, [String: String], Data)) {
                lock.withLock { handler = fn }
            }
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let fn = Self.lock.withLock { Self.handler }
                guard let fn, let url = request.url else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                    return
                }
                let (status, headers, body) = fn(request)
                let res = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
                client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
                if !body.isEmpty { client?.urlProtocol(self, didLoad: body) }
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let client = XiaoyaAIPlatformSpeechClient(config: speechCfg, protocolClasses: [MockSpeechProtocol.self])

        // 1. ASR 200 JSON
        MockSpeechProtocol.setHandler { req in
            #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer speech-secret-tok-777")
            #expect(req.value(forHTTPHeaderField: "Content-Type") == "audio/wav")
            return (200, ["Content-Type": "application/json"], Data(#"{"text":"这道题怎么做","durationMs":1120}"#.utf8))
        }
        let transcript = try await client.transcribe(wavData: Data([0x52, 0x49, 0x46, 0x46]))
        #expect(transcript == XiaoyaAISpeechTranscription(text: "这道题怎么做", durationMs: 1120))

        // 2. TTS 200 binary audio + X-Xiaoya-Voice-Id
        MockSpeechProtocol.setHandler { _ in
            (200, ["Content-Type": "audio/mpeg", "X-Xiaoya-Voice-Id": "dabing_warm_v2"], Data([0x49, 0x44, 0x33, 0x03]))
        }
        let tts = try await client.synthesize(XiaoyaAISpeechTTSRequest(text: "我们先看条件"))
        #expect(tts.audioData == Data([0x49, 0x44, 0x33, 0x03]))
        #expect(tts.voiceId == "dabing_warm_v2")

        // 3. ASR 401 -> deviceAuthRequired
        MockSpeechProtocol.setHandler { _ in
            (401, ["Content-Type": "application/json"], Data(#"{"message":"revoked"}"#.utf8))
        }
        await #expect(throws: XiaoyaAIChatError.deviceAuthRequired("revoked")) {
            _ = try await client.transcribe(wavData: Data([0x01, 0x02]))
        }

        // 4. TTS 302 redirect -> blocked!
        MockSpeechProtocol.setHandler { _ in
            (302, ["Location": "https://evil.example/audio"], Data())
        }
        await #expect(throws: XiaoyaAIChatError.httpStatus(302, "")) {
            _ = try await client.synthesize(XiaoyaAISpeechTTSRequest(text: "test"))
        }
    }

    @Test("Gentle rest chime synthesizes valid 24kHz mono WAV decodable by AVAudioPlayer without clipping")
    func gentleRestChimeSynthesizesValidDecodableWAV() throws {
        let wav = XiaoyaAIWAVEncoder.makeGentleRestChimeWAV()
        // 24,000 Hz * 1.25s = 30,000 samples * 2 bytes = 60,000 bytes + 44 byte header
        #expect(wav.count == 60_044)
        #expect(String(data: wav.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")

        // Verify audible peak within non-clipping envelope and smooth fade-out tail
        var peak: Int16 = 0
        var lastSample: Int16 = 0
        for offset in stride(from: 44, to: wav.count, by: 2) {
            let lo = UInt16(wav[offset])
            let hi = UInt16(wav[offset + 1]) << 8
            let sample = Int16(bitPattern: lo | hi)
            let mag = sample == Int16.min ? Int16.max : abs(sample)
            if mag > peak { peak = mag }
            lastSample = sample
        }
        #expect(peak > 8_000)
        #expect(peak <= Int16(Float(Int16.max) * 0.93))
        #expect(abs(Int(lastSample)) < 64)

        // Verify AVAudioPlayer decodes the payload cleanly with expected duration
        let player = try AVAudioPlayer(data: wav)
        #expect(player.numberOfChannels == 1)
        #expect(abs(player.duration - 1.25) < 0.02)
    }

    @Test("Tiered rest alarm chimes (school bell + escalated pulse) synthesize strong non-clipping WAVs")
    func tieredRestAlarmChimesSynthesizeAudibleNonClippingWAV() throws {
        let cases: [(wav: Data, expectedBytes: Int, expectedDuration: Double)] = [
            (XiaoyaAIWAVEncoder.makeBrightSchoolBellRestAlarmWAV(), 122_444, 2.55),
            (XiaoyaAIWAVEncoder.makeUrgentPulseRestAlarmWAV(), 124_844, 2.60),
        ]

        for item in cases {
            #expect(item.wav.count == item.expectedBytes)
            #expect(String(data: item.wav.prefix(4), encoding: .ascii) == "RIFF")
            #expect(String(data: item.wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")

            var peak: Int16 = 0
            var lastSample: Int16 = 0
            for offset in stride(from: 44, to: item.wav.count, by: 2) {
                let lo = UInt16(item.wav[offset])
                let hi = UInt16(item.wav[offset + 1]) << 8
                let sample = Int16(bitPattern: lo | hi)
                let mag = sample == Int16.min ? Int16.max : abs(sample)
                if mag > peak { peak = mag }
                lastSample = sample
            }
            #expect(peak > 24_000)
            #expect(peak <= Int16(Float(Int16.max) * 0.96))
            #expect(abs(Int(lastSample)) < 64)

            let player = try AVAudioPlayer(data: item.wav)
            #expect(player.numberOfChannels == 1)
            #expect(abs(player.duration - item.expectedDuration) < 0.02)
        }
    }

    @Test("Homework block sound effects (drop, pop clear, all cleared) synthesize clean non-clipping WAVs")
    func homeworkBlockSoundsSynthesizeAudibleNonClippingWAV() throws {
        let cases: [(wav: Data, expectedBytes: Int, expectedDuration: Double)] = [
            (XiaoyaAIWAVEncoder.makeHomeworkBlockDropWAV(), 8_684, 0.18),
            (XiaoyaAIWAVEncoder.makeHomeworkBlockClearWAV(), 20_204, 0.42),
            (XiaoyaAIWAVEncoder.makeHomeworkAllClearedWAV(), 42_284, 0.88),
        ]

        for item in cases {
            #expect(item.wav.count == item.expectedBytes)
            #expect(String(data: item.wav.prefix(4), encoding: .ascii) == "RIFF")
            #expect(String(data: item.wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")

            var peak: Int16 = 0
            var lastSample: Int16 = 0
            for offset in stride(from: 44, to: item.wav.count, by: 2) {
                let lo = UInt16(item.wav[offset])
                let hi = UInt16(item.wav[offset + 1]) << 8
                let sample = Int16(bitPattern: lo | hi)
                let mag = sample == Int16.min ? Int16.max : abs(sample)
                if mag > peak { peak = mag }
                lastSample = sample
            }
            #expect(peak > 20_000)
            #expect(peak <= Int16(Float(Int16.max) * 0.96))
            #expect(abs(Int(lastSample)) < 64)

            let player = try AVAudioPlayer(data: item.wav)
            #expect(player.numberOfChannels == 1)
            #expect(abs(player.duration - item.expectedDuration) < 0.02)
        }
    }

    @Test("Reasoning stream filter strips multi-line Chinese CoT, same-line Chinese CoT, and bare </think> without stripping normal Chinese")
    func reasoningStreamFilterHardening() {
        // 1. Multi-line Chinese CoT with numbered/bulleted & meta-lines waits for explicit answer marker or ---
        var multiLine = XiaoyaAIReasoningStreamFilter()
        let multiChunks = [
            "思考过程：\n",
            "1. 先看题目要求：一共有 24 个苹果。\n",
            "2. 分析每人分几个，计算 24 ÷ 6 = 4。\n",
            "- 检查单位是否一致。\n",
            "• 验证 4 × 6 = 24。\n",
            "所以答案是 4 个。\n",
            "最终回复：每个小朋友可以分到 4 个苹果哦！"
        ]
        var multiOut = ""
        for chunk in multiChunks { multiOut += multiLine.push(chunk) }
        multiOut += multiLine.flush()
        #expect(multiOut == "每个小朋友可以分到 4 个苹果哦！")
        #expect(multiLine.didStripReasoning)

        // 2. Same-line punctuated Chinese thinking header (思考过程： / 推理过程： / 【思考过程】)
        let sameLine1 = "思考过程：先看题目里的已知条件，注意别算错。\n---\n我们先把 12 和 8 加起来，一共是 20！"
        #expect(XiaoyaAIReasoningStreamFilter.sanitize(sameLine1) == "我们先把 12 和 8 加起来，一共是 20！")

        var sameLineStream = XiaoyaAIReasoningStreamFilter()
        let sameLineChunks = [
            "推理过程：先看图中的长方形，",
            "计算周长 (5 + 3) × 2 = 16。\n",
            "步骤如下：检查一下没有遗漏边。\n",
            "---\n",
            "这个长方形的周长是 16 厘米哦！"
        ]
        var sameLineOut = ""
        for chunk in sameLineChunks { sameLineOut += sameLineStream.push(chunk) }
        sameLineOut += sameLineStream.flush()
        #expect(sameLineOut == "这个长方形的周长是 16 厘米哦！")
        #expect(sameLineStream.didStripReasoning)

        let bracketedSameLine = "【思考过程】先分析一下题干，验证答案。\n回答：这里应该填「因为……所以……」。"
        #expect(XiaoyaAIReasoningStreamFilter.sanitize(bracketedSameLine) == "这里应该填「因为……所以……」。")

        // Pure Chinese CoT with no answer marker or --- must return empty on EOF
        let pureChineseCoT = """
        思考过程：
        1. 先看题目要求
        2. 计算 3 × 7 = 21
        所以结果是 21
        """
        #expect(XiaoyaAIReasoningStreamFilter.sanitize(pureChineseCoT).isEmpty)

        // 3. Bare `</think>` (prefilled `<think>` without opening tag) in sanitize and streaming
        let bareSanitized = XiaoyaAIReasoningStreamFilter.sanitize(
            "这是一段很长的预填充思考过程，模型直接从推理开始输出，没有开头的 think 标签。\n计算 9 + 6 = 15。\n</think>\n答案是 15，真棒！"
        )
        #expect(bareSanitized == "答案是 15，真棒！")

        // Streaming bare `</think>` in probingStart (short prefill)
        var shortBare = XiaoyaAIReasoningStreamFilter()
        let shortOut = shortBare.push("</th") + shortBare.push("ink>\n小朋友，我们一起数一数！") + shortBare.flush()
        #expect(shortOut == "小朋友，我们一起数一数！")
        #expect(shortBare.didStripReasoning)

        // Streaming bare `</think>` in passThrough (tag split across chunks after >36 chars)
        var longBare = XiaoyaAIReasoningStreamFilter()
        let p1 = longBare.push("这是一段比较长的前置文本，已经超过三十六个字符进入了直通模式，接着出现闭合标签</th")
        let p2 = longBare.push("ink>\n最终给出的回答在这里。")
        let p3 = longBare.flush()
        let longCombined = p1 + p2 + p3
        #expect(!longCombined.contains("</think>"))
        #expect(longCombined.hasSuffix("最终给出的回答在这里。"))
        #expect(longBare.didStripReasoning)

        // 4. Normal Chinese replies (even starting with "思考过程很重要" or numbered steps) are NOT stripped
        var normal1 = XiaoyaAIReasoningStreamFilter()
        let n1 = normal1.push("思考过程很重要，我们先一步一步来看这道题！") + normal1.flush()
        #expect(n1 == "思考过程很重要，我们先一步一步来看这道题！")
        #expect(!normal1.didStripReasoning)

        var normal2 = XiaoyaAIReasoningStreamFilter()
        let n2 = normal2.push("1. 先看个位，5 + 7 = 12。\n2. 再看十位，加上进位 1。") + normal2.flush()
        #expect(n2 == "1. 先看个位，5 + 7 = 12。\n2. 再看十位，加上进位 1。")
        #expect(!normal2.didStripReasoning)
    }

    @Test("In-process XiaoyaAIHelperEnvironment overrides base process env and clears cleanly")
    func inProcessHelperEnvironmentOverrideAndClear() {
        defer { XiaoyaAIHelperEnvironment.clearInProcessEnvironment() }

        XiaoyaAIHelperEnvironment.clearInProcessEnvironment()
        let base: [String: String] = [
            XiaoyaAIHelperEnvironment.chatURLKey: "http://127.0.0.1:8087/api/v1/device/models/chat/completions",
            XiaoyaAIHelperEnvironment.chatAuthKey: "Bearer old-token",
            "UNRELATED_KEY": "keep-me"
        ]

        XiaoyaAIHelperEnvironment.setInProcessEnvironment([
            XiaoyaAIHelperEnvironment.chatURLKey: "http://127.0.0.1:18087/api/v1/device/models/chat/completions",
            XiaoyaAIHelperEnvironment.chatAuthKey: "Bearer fresh-inprocess-token",
            XiaoyaAIHelperEnvironment.questionBankBaseURLKey: "http://127.0.0.1:18087/api/v1/device/question-bank"
        ])

        let merged = XiaoyaAIHelperEnvironment.effectiveEnvironment(base: base)
        #expect(merged["UNRELATED_KEY"] == "keep-me")
        #expect(merged[XiaoyaAIHelperEnvironment.chatAuthKey] == "Bearer fresh-inprocess-token")
        #expect(merged[XiaoyaAIHelperEnvironment.questionBankBaseURLKey] == "http://127.0.0.1:18087/api/v1/device/question-bank")

        let loaded = XiaoyaAIHelperEnvironment.loadPlatformConfig(from: merged)
        if case let .platformManaged(chatURL, auth, _) = loaded {
            #expect(chatURL.absoluteString == "http://127.0.0.1:18087/api/v1/device/models/chat/completions")
            #expect(auth == "Bearer fresh-inprocess-token")
        } else {
            Issue.record("Expected platformManaged config from effectiveEnvironment")
        }

        XiaoyaAIHelperEnvironment.clearInProcessEnvironment()
        let afterClear = XiaoyaAIHelperEnvironment.effectiveEnvironment(base: base)
        #expect(afterClear[XiaoyaAIHelperEnvironment.chatAuthKey] == "Bearer old-token")
        #expect(afterClear[XiaoyaAIHelperEnvironment.questionBankBaseURLKey] == nil)
    }

    @Test("profileId is forwarded only on platformManaged requests and modelsURL derives cleanly")
    func profileIdWireSerializationAndModelsURLDerivation() throws {
        let chatURL = URL(string: "http://127.0.0.1:18087/api/v1/device/models/chat/completions")!
        let platformEP = XiaoyaAIEndpointConfig.platformManaged(
            chatCompletionsURL: chatURL,
            authorization: "Bearer token",
            modelsRegistryURL: nil
        )
        #expect(
            XiaoyaPlatformModelRegistryClient.modelsURL(from: platformEP)?.absoluteString
                == "http://127.0.0.1:18087/api/v1/device/models"
        )

        let reqWithProfile = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.grade.single",
            messages: [XiaoyaAIMessage(role: .user, text: "hi")],
            profileId: "  vision-alt  "
        )
        let platformURLReq = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: reqWithProfile, endpoint: platformEP)
        #expect(platformURLReq.value(forHTTPHeaderField: "X-Xiaoya-Model-Profile") == "vision-alt")
        let platformJSON = try JSONSerialization.jsonObject(with: #require(platformURLReq.httpBody)) as? [String: Any]
        #expect(platformJSON?["profileId"] as? String == "vision-alt")

        let reqWithoutProfile = XiaoyaAIChatRequest(
            capability: .vision,
            scenarioId: "exam.freeDesk",
            messages: [XiaoyaAIMessage(role: .user, text: "hi")],
            profileId: "   "
        )
        let platformNoProfileReq = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: reqWithoutProfile, endpoint: platformEP)
        #expect(platformNoProfileReq.value(forHTTPHeaderField: "X-Xiaoya-Model-Profile") == nil)
        let noProfileJSON = try JSONSerialization.jsonObject(with: #require(platformNoProfileReq.httpBody)) as? [String: Any]
        #expect(noProfileJSON?["profileId"] == nil)

        let directEP = XiaoyaAIEndpointConfig.directOpenAI(
            chatCompletionsURL: URL(string: "https://example.com/v1/chat/completions")!,
            apiKey: "sk-test",
            modelId: "test-model"
        )
        let directURLReq = try XiaoyaAIWireBuilder.buildURLRequest(chatRequest: reqWithProfile, endpoint: directEP)
        #expect(directURLReq.value(forHTTPHeaderField: "X-Xiaoya-Model-Profile") == nil)
        let directJSON = try JSONSerialization.jsonObject(with: #require(directURLReq.httpBody)) as? [String: Any]
        #expect(directJSON?["profileId"] == nil)
        #expect(XiaoyaPlatformModelRegistryClient.modelsURL(from: directEP) == nil)
    }
}
