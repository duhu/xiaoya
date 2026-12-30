import CoreGraphics
import Foundation
import Testing
import XiaoyaAI
@testable import ExamCropKit

private final class RecordingMockCompanionTransport: ExamCompanionTransport, @unchecked Sendable {
    let chunks: [String]
    let usage: ExamCompanionUsage
    private let lock = NSLock()
    private(set) var lastScenario: ExamCompanionScenario?

    init(chunks: [String], usage: ExamCompanionUsage) {
        self.chunks = chunks
        self.usage = usage
    }

    func streamReply(
        turns: [ExamCompanionTurn],
        scenario: ExamCompanionScenario,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error> {
        lock.lock()
        lastScenario = scenario
        lock.unlock()

        let chunks = self.chunks
        let usage = self.usage
        return AsyncThrowingStream { continuation in
            for c in chunks {
                continuation.yield(.delta(c))
            }
            continuation.yield(.usage(usage))
            continuation.yield(.finished)
            continuation.finish()
        }
    }
}

private func makeSyntheticExamCGImage(width: Int, height: Int, variant: Int = 0) throws -> CGImage {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1))
    ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 3))
    if variant != 0 {
        // Simulate a hand/finger or newly written dark block entering the desk frame
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
        ctx.fill(CGRect(x: width / 8, y: height / 2, width: width * 3 / 4, height: height / 3))
    }
    return try #require(ctx.makeImage())
}

@Test func companionVisualPackagerGeneratesDualImagesAndClipboardPNG() throws {
    let full = try makeSyntheticExamCGImage(width: 2400, height: 1600)
    let box = CGRect(x: 0.20, y: 0.25, width: 0.45, height: 0.30)

    let packet = try #require(ExamVisualPromptPackager.package(
        fullImage: full,
        normalizedRect: box,
        pointerPoint: CGPoint(x: 0.40, y: 0.50)
    ))
    #expect(!packet.annotatedContextJPEG.isEmpty)
    #expect(!packet.closeupJPEG.isEmpty)
    #expect(max(packet.contextSize.width, packet.contextSize.height) <= 640)
    #expect(max(packet.closeupSize.width, packet.closeupSize.height) <= 960)
    #expect(packet.visualFingerprint.count == 256)

    let singleCloseup = try #require(ExamVisualPromptPackager.packageSingleCloseup(fullImage: full, normalizedRect: box))
    #expect(singleCloseup.isSingleCloseupOnly == true)
    #expect(singleCloseup.annotatedContextJPEG.isEmpty)
    #expect(!singleCloseup.closeupJPEG.isEmpty)
    #expect(max(singleCloseup.closeupSize.width, singleCloseup.closeupSize.height) <= 896)

    let fullFrame = try #require(ExamVisualPromptPackager.packageFullFrame(fullImage: full))
    #expect(fullFrame.isFullFrameOnly == true)
    #expect(max(fullFrame.contextSize.width, fullFrame.contextSize.height) <= 1024)

    let pngData = try #require(ExamVisualPromptPackager.renderClipboardPNGData(
        fullImage: full,
        normalizedRect: box
    ))
    // PNG magic header bytes: 0x89 0x50 0x4E 0x47
    #expect(pngData.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
}

@Test func companionLassoBoundingBoxClampsAndPadsFreehandStrokes() throws {
    let stroke: [CGPoint] = [
        CGPoint(x: 0.30, y: 0.20),
        CGPoint(x: 0.55, y: 0.25),
        CGPoint(x: 0.52, y: 0.45),
        CGPoint(x: 0.28, y: 0.42),
    ]
    let rect = try #require(ExamCompanionVisualAnchor.boundingRect(fromNormalizedLasso: stroke))
    #expect(rect.minX < 0.28 && rect.minX >= 0)
    #expect(rect.maxX > 0.55 && rect.maxX <= 1)
    #expect(rect.minY < 0.20 && rect.minY >= 0)
    #expect(rect.maxY > 0.45 && rect.maxY <= 1)

    // Too tiny stroke is rejected
    let tiny = ExamCompanionVisualAnchor.boundingRect(fromNormalizedLasso: [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.501, y: 0.501)])
    #expect(tiny == nil)
}

@Test func companionFreeDeskScenarioAnswersNaturallyWithoutForcedSocraticTemplate() throws {
    let sys = ExamCompanionPromptBuilder.systemPrompt(for: .freeDesk)
    #expect(sys.contains("自由看桌面"))
    #expect(sys.contains("严格防编造"))
    #expect(sys.contains("严禁输出任何原始 LaTeX"))
    #expect(!sys.contains("启发式苏格拉底讲题"))
    #expect(!sys.contains("结尾只提出 1 个清晰的思考小问题"))
}

@Test func companionPromptBuilderEnforcesSocraticRulesAndPrunesIntermediateImages() throws {
    let full = try makeSyntheticExamCGImage(width: 800, height: 600)
    let pkt = try #require(ExamVisualPromptPackager.package(fullImage: full, normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.4)))

    let turns: [ExamCompanionTurn] = [
        ExamCompanionTurn(role: .child, text: "第1轮原题", stage: .understand, visualPacket: pkt),
        ExamCompanionTurn(role: .tutor, text: "先想想已知条件是什么？", stage: .understand),
        ExamCompanionTurn(role: .child, text: "第2轮中间追帧", stage: .checkWork, isFreshHandwritingCheck: true, visualPacket: pkt),
        ExamCompanionTurn(role: .tutor, text: "第一步列式很棒，再算算商。", stage: .checkWork),
        ExamCompanionTurn(role: .child, text: "第3轮最新追帧", stage: .checkWork, isFreshHandwritingCheck: true, visualPacket: pkt),
    ]

    let messages = ExamCompanionPromptBuilder.buildOpenAIMessages(
        turns: turns,
        scenario: .questionTutor(stage: .checkWork, context: nil)
    )
    #expect(messages.count == 6) // 1 system + 5 turns

    let sys = try #require(messages[0]["content"] as? String)
    #expect(sys.contains("启发式苏格拉底"))
    #expect(sys.contains("不要直接给出最终答案"))
    #expect(sys.contains("严禁输出任何原始 LaTeX"))

    // Turn 0 (index 1) keeps dual images + text (3 parts)
    let t0Parts = try #require(messages[1]["content"] as? [[String: Any]])
    #expect(t0Parts.count == 3)

    // Intermediate visual Turn 2 (index 3) MUST be pruned to plain text to avoid token explosion!
    let t2Pruned = try #require(messages[3]["content"] as? String)
    #expect(t2Pruned.contains("该轮桌面画面已审阅"))

    // Latest visual Turn 4 (index 5) keeps fresh dual images + text (3 parts)
    let t4Parts = try #require(messages[5]["content"] as? [[String: Any]])
    #expect(t4Parts.count == 3)
}

@Test func companionSSEParserHandlesDeltasUsageDoneAndMalformedLines() {
    #expect(ExamCompanionSSEParser.parseLine(": keep-alive").isEmpty)
    #expect(ExamCompanionSSEParser.parseLine("data: {bad json").isEmpty)

    let deltaEvents = ExamCompanionSSEParser.parseLine(#"data: {"choices":[{"delta":{"content":"先想想"}}]}"#)
    #expect(deltaEvents == [.delta("先想想")])

    let usageEvents = ExamCompanionSSEParser.parseLine(#"data: {"choices":[],"usage":{"prompt_tokens":1200,"completion_tokens":80,"total_tokens":1280}}"#)
    #expect(usageEvents.count == 1)
    if case .usage(let u) = usageEvents[0] {
        #expect(u.promptTokens == 1200)
        #expect(u.completionTokens == 80)
        #expect(u.totalTokens == 1280)
    } else {
        Issue.record("Expected usage event")
    }

    #expect(ExamCompanionSSEParser.parseLine("data: [DONE]") == [.finished])
}

@Test @MainActor func companionControllerStreamsRepliesAndRefreshesSameAnchorForHandwritingCheck() async throws {
    let mock = RecordingMockCompanionTransport(
        chunks: ["我们先看题目：", "一共有 303 个花瓶，每 8 个装一箱，", "应该用什么运算呢？"],
        usage: ExamCompanionUsage(promptTokens: 900, completionTokens: 45, totalTokens: 945, estimatedCostYuan: 0.003)
    )
    let controller = ExamCompanionController(transport: mock, voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false))
    let page1 = try makeSyntheticExamCGImage(width: 800, height: 600)
    let page2 = try makeSyntheticExamCGImage(width: 800, height: 600)
    let selectedRect = CGRect(x: 0.15, y: 0.20, width: 0.50, height: 0.35)

    #expect(controller.lockRegion(normalizedRect: selectedRect, fullImage: page1, sourceDescription: "PLP120 (USB)") == true)
    #expect(controller.activeAnchor?.normalizedRect == selectedRect)

    var recordedUsage: ExamCompanionUsage?
    controller.sendQuestion(
        text: "这题怎么下手？",
        scenario: .questionTutor(stage: .understand, context: nil),
        apiKey: "test-key",
        onUsage: { recordedUsage = $0 },
        onStatusMessage: { _ in }
    )
    for _ in 0..<200 {
        if controller.turns.count >= 2 && controller.turns[1].isStreaming == false && recordedUsage != nil {
            break
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }

    #expect(controller.turns.count == 2)
    #expect(controller.turns[0].visualPacket != nil)
    #expect(controller.turns[0].isFreshHandwritingCheck == false)
    #expect(controller.turns[1].text.contains("303"))
    #expect(controller.turns[1].isStreaming == false)
    #expect(controller.turns[1].isGuidedTutor == true)
    #expect(recordedUsage?.totalTokens == 945)

    // Fresh handwriting check reuses the EXACT SAME red selection rect!
    controller.sendQuestion(
        text: "我写好了你看对不对",
        scenario: .questionTutor(stage: .checkWork, context: nil),
        freshImageForCheck: page2,
        apiKey: "test-key",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    for _ in 0..<200 {
        if controller.turns.count >= 4 && controller.turns[3].isStreaming == false {
            break
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }

    #expect(controller.turns.count == 4)
    #expect(controller.turns[2].isFreshHandwritingCheck == true)
    #expect(controller.turns[2].visualPacket != nil)
    #expect(controller.activeAnchor?.normalizedRect == selectedRect)
}

@Test func companionConfigSupportsDashScopeBaseURLAndIndependentAPIKey() throws {
    let suiteName = "cn.pang.xiaoya.companion.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let cfg = ExamCompanionConfig(
        visionModelId: "qwen3-vl-plus",
        customBaseURL: ExamCompanionConfig.dashScopeBaseURL,
        customAPIKey: "sk-bailian-123"
    )
    cfg.save(defaults: defaults)
    let loaded = ExamCompanionConfig.load(defaults: defaults)
    #expect(loaded == cfg)
    #expect(loaded.resolvedChatCompletionsURL?.absoluteString == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
    #expect(loaded.effectiveAPIKey(fallback: "ark-key") == "sk-bailian-123")

    let fallbackCfg = ExamCompanionConfig(visionModelId: "ep-123", customBaseURL: "", customAPIKey: "")
    #expect(fallbackCfg.effectiveAPIKey(fallback: "ark-key") == "ark-key")
    #expect(fallbackCfg.resolvedChatCompletionsURL?.absoluteString == "https://ark.cn-beijing.volces.com/api/v3/chat/completions")
}

@Test @MainActor func companionAutoCapturesFullDeskFrameInFreeDeskModeWhenAskingWithoutRedBox() async throws {
    let mock = RecordingMockCompanionTransport(
        chunks: ["我看到右侧这张三年级数学试卷了，第 3 题的计算有进位错误。"],
        usage: ExamCompanionUsage(promptTokens: 600, completionTokens: 25, totalTokens: 625)
    )
    let controller = ExamCompanionController(transport: mock, voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false))
    let fullDesk = try makeSyntheticExamCGImage(width: 1600, height: 1200)

    // Ask directly WITHOUT calling lockRegion or binding a question -> defaults to `.freeDesk`!
    controller.sendQuestion(
        text: "看一下右侧的试卷有什么问题？",
        scenario: nil,
        fallbackStageImage: fullDesk,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 120_000_000)

    #expect(mock.lastScenario == .freeDesk)
    #expect(controller.turns.count == 2)
    #expect(controller.turns[1].isGuidedTutor == false)
    #expect(controller.turns[1].scenarioBadgeLabel == nil)

    let attached = try #require(controller.turns[0].visualPacket)
    #expect(attached.isFullFrameOnly == true)
    #expect(!attached.annotatedContextJPEG.isEmpty)
    #expect(attached.closeupJPEG.isEmpty)

    // Verify OpenAI payload sends 1 full-page image + 1 text part (2 parts total)
    let msgs = ExamCompanionPromptBuilder.buildOpenAIMessages(turns: [controller.turns[0]], scenario: .freeDesk)
    let userParts = try #require(msgs[1]["content"] as? [[String: Any]])
    #expect(userParts.count == 2)
}

@Test @MainActor func companionBoundWrongQuestionEntersGuidedTutorWithPrepContextAndCanUnbind() async throws {
    let mock = RecordingMockCompanionTransport(
        chunks: ["你前面列式很清楚，再检查一下十位进位那一步哦，应该加几呢？"],
        usage: ExamCompanionUsage(promptTokens: 820, completionTokens: 32, totalTokens: 852)
    )
    let controller = ExamCompanionController(transport: mock, voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false))
    controller.config = ExamCompanionConfig(visionModelId: "qwen3-vl-plus", customBaseURL: "", customAPIKey: "sk-test")
    let sheetImg = try makeSyntheticExamCGImage(width: 1600, height: 2000)
    let qBox = CGRect(x: 0.08, y: 0.22, width: 0.84, height: 0.18)

    let ctx = ExamCompanionQuestionContext(
        sheetId: UUID(),
        sheetTitle: "三年级数学练习卷",
        questionId: "q-3",
        displayNumber: "第 3 题",
        questionKindName: "应用题",
        stem: "每箱装 8 个花瓶，303 个花瓶最多装满几箱？还剩几个？",
        gradingStatus: .wrong,
        handwrittenText: "303 ÷ 8 = 37 …… 8",
        teacherSolutionNotes: "余数必须小于除数 8，正确应为 37 箱余 7 个。",
        teacherAnswerSummary: "37箱，剩7个",
        normalizedBox: qBox
    )

    // Verify system prompt for wrong bound question injects private teacher notes & targeted error guidance
    let sysPrompt = ExamCompanionPromptBuilder.systemPrompt(for: .questionTutor(stage: .understand, context: ctx))
    #expect(sysPrompt.contains("错题精准引导"))
    #expect(sysPrompt.contains("老师隐形备课参考"))
    #expect(sysPrompt.contains("余数必须小于除数 8"))
    #expect(sysPrompt.contains("严禁直接把参考答案照念或泄露给孩子"))

    controller.bindExtractedQuestion(
        context: ctx,
        sheetImage: sheetImg,
        autoStart: true,
        apiKey: "",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 120_000_000)

    #expect(controller.activeQuestionContext == ctx)
    #expect(controller.activeAnchor?.normalizedRect == qBox)
    #expect(controller.activeAnchor?.packaged.isSingleCloseupOnly == true)
    #expect(mock.lastScenario == .questionTutor(stage: .understand, context: ctx))
    #expect(controller.turns.count == 2)
    #expect(controller.turns[1].isGuidedTutor == true)
    #expect(controller.turns[1].scenarioBadgeLabel == "错题引导")

    // Verify bound question sends ONLY 1 crisp close-up image + text (2 parts, ~70% fewer vision tokens)
    let boundMsgs = ExamCompanionPromptBuilder.buildOpenAIMessages(turns: [controller.turns[0]], scenario: .questionTutor(stage: .understand, context: ctx))
    let boundParts = try #require(boundMsgs[1]["content"] as? [[String: Any]])
    #expect(boundParts.count == 2)

    // Unbinding cleanly returns to freeDesk mode
    controller.unbindQuestionContext()
    #expect(controller.activeQuestionContext == nil)
    #expect(controller.activeAnchor == nil)
    #expect(controller.turns.isEmpty)
}

@Test @MainActor func companionLiveCameraRefreshesEveryTurnAndFreeDeskKeepsOnlyLatestFrame() async throws {
    let mock = RecordingMockCompanionTransport(
        chunks: ["你手指的是数字 7。"],
        usage: ExamCompanionUsage(promptTokens: 580, completionTokens: 16, totalTokens: 596)
    )
    let controller = ExamCompanionController(transport: mock, voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false))
    let frame1 = try makeSyntheticExamCGImage(width: 1280, height: 960, variant: 0)
    let frame2Changed = try makeSyntheticExamCGImage(width: 1280, height: 960, variant: 1)

    // Turn 1 on live camera -> attaches frame1
    controller.sendQuestion(
        text: "桌面上是什么？",
        scenario: nil,
        fallbackStageImage: frame1,
        isLiveCameraSource: true,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 100_000_000)

    // Turn 2 on live camera with IDENTICAL unchanged desk -> MUST skip duplicate image (0 extra vision tokens + KV cache hit!)
    controller.sendQuestion(
        text: "再解释一下刚才说的",
        scenario: nil,
        fallbackStageImage: frame1,
        isLiveCameraSource: true,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 100_000_000)

    // Turn 3 on live camera with VISUALLY CHANGED desk (finger/hand entered) -> MUST auto-capture fresh frame2Changed!
    controller.sendQuestion(
        text: "我手指的是几？",
        scenario: nil,
        fallbackStageImage: frame2Changed,
        isLiveCameraSource: true,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 100_000_000)

    #expect(controller.turns.count == 6)
    #expect(controller.turns[0].visualPacket != nil)
    #expect(controller.turns[2].visualPacket == nil) // static-frame dedup!
    #expect(controller.turns[4].visualPacket != nil) // finger entered -> fresh capture!

    // In freeDesk mode, OpenAI payload prunes stale Turn 1 image to text and sends ONLY Turn 3's fresh image!
    let msgs = ExamCompanionPromptBuilder.buildOpenAIMessages(
        turns: [controller.turns[0], controller.turns[1], controller.turns[2], controller.turns[3], controller.turns[4]],
        scenario: .freeDesk
    )
    #expect(msgs.count == 6)
    let turn1Pruned = try #require(msgs[1]["content"] as? String)
    #expect(turn1Pruned.contains("该轮桌面画面已审阅"))
    let turn3Parts = try #require(msgs[5]["content"] as? [[String: Any]])
    #expect(turn3Parts.count == 2) // 1 fresh image + 1 text

    // Meanwhile, static imported sheet (`isLiveCameraSource: false`) sends image ONLY on Turn 1!
    let staticController = ExamCompanionController(transport: mock, voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false))
    staticController.sendQuestion(
        text: "第1轮看静态图",
        scenario: nil,
        fallbackStageImage: frame1,
        isLiveCameraSource: false,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 100_000_000)
    staticController.sendQuestion(
        text: "第2轮追问静态图",
        scenario: nil,
        fallbackStageImage: frame2Changed,
        isLiveCameraSource: false,
        apiKey: "sk-test",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 100_000_000)
    #expect(staticController.turns[0].visualPacket != nil)
    #expect(staticController.turns[2].visualPacket == nil)
}

@Test @MainActor func companionTransportRoutesThroughPlatformManagedAndFallsBackOn404() async throws {
    struct StubAITransport: XiaoyaAIChatTransport {
        let outcome: Result<[XiaoyaAIStreamEvent], Error>
        func streamChat(_ request: XiaoyaAIChatRequest) -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
            let outcome = self.outcome
            return AsyncThrowingStream { cont in
                switch outcome {
                case .success(let evs):
                    for e in evs { cont.yield(e) }
                    cont.finish()
                case .failure(let err):
                    cont.finish(throwing: err)
                }
            }
        }
    }

    let platformEP = XiaoyaAIEndpointConfig.platformManaged(
        chatCompletionsURL: URL(string: "http://127.0.0.1:8087/api/v1/device/models/chat/completions")!,
        authorization: "Bearer device-token-xyz"
    )
    final class CallCounter: @unchecked Sendable {
        var platformCalls = 0
        var directCalls = 0
    }
    let counter = CallCounter()
    let transport = ArkDirectCompanionTransport(
        platformConfigProvider: { platformEP },
        transportFactory: { ep in
            if ep.isPlatformManaged {
                counter.platformCalls += 1
                return StubAITransport(outcome: .failure(XiaoyaAIChatError.platformEndpointNotDeployed))
            }
            counter.directCalls += 1
            return StubAITransport(outcome: .success([.delta("本地百炼兜底成功"), .finished]))
        }
    )

    let controller = ExamCompanionController(
        transport: transport,
        voice: ExamCompanionVoiceEngine(autoSpeakReplies: false, enableSystemAudio: false),
        platformAvailabilityProvider: { true }
    )
    controller.config = ExamCompanionConfig(
        preferPlatformManaged: true,
        visionModelId: "qwen3-vl-plus",
        customBaseURL: ExamCompanionConfig.dashScopeBaseURL,
        customAPIKey: "sk-local-backup"
    )

    #expect(controller.isPlatformManagedAvailable == true)
    #expect(controller.isReadyToChat(fallbackAPIKey: "") == true)

    let deskImg = try makeSyntheticExamCGImage(width: 800, height: 600)
    var statusLog: [String] = []
    controller.sendQuestion(
        text: "测试双通道自动兜底",
        scenario: .freeDesk,
        fallbackStageImage: deskImg,
        apiKey: "",
        onUsage: { _ in },
        onStatusMessage: { statusLog.append($0) }
    )
    for _ in 0..<250 {
        if controller.turns.count == 2 && controller.turns.last?.isStreaming == false { break }
        try await Task.sleep(for: .milliseconds(10))
    }

    #expect(controller.activeRouteOrigin == .fallbackDirectOpenAI)
    #expect(controller.turns.count == 2)
    #expect(controller.turns[1].text == "本地百炼兜底成功")
    #expect(statusLog.contains(where: { $0.contains("自动切换本地直连模型") }))
    #expect(counter.platformCalls == 1)
    #expect(counter.directCalls == 1)

    // Second consecutive turn within 60s cooldown skips redundant 404 platform probe and routes straight to direct!
    controller.sendQuestion(
        text: "第二轮追问",
        scenario: .freeDesk,
        fallbackStageImage: deskImg,
        apiKey: "",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    for _ in 0..<250 {
        if controller.turns.count == 4 && controller.turns.last?.isStreaming == false { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(counter.platformCalls == 1)
    #expect(counter.directCalls == 2)
    #expect(controller.activeRouteOrigin == .directOpenAI)
}

@Test func companionSpeechChunkerSplitsSentencesPreservesDecimalsAndSanitizesMathForTTS() {
    var chunker = ExamCompanionSpeechChunker(minimumFlushLength: 6)

    // Partial fragments before punctuation emit nothing yet
    #expect(chunker.appendDelta("我们先看 **第 3 题**，圆周率约 ").isEmpty)
    // Decimal "3.14" MUST NOT prematurely split on the dot!
    #expect(chunker.appendDelta("3.14，算式是 303 ÷ 8 = 37 …… 7").isEmpty)

    // Sentence terminator flushes clean Chinese speech with markdown/emoji stripped & math operators verbalized
    let firstBatch = chunker.appendDelta("。🌱 接下来你想想余数该比谁小呢？最后一步")
    #expect(firstBatch.count == 2)
    #expect(firstBatch[0].contains("第 3 题"))
    #expect(!firstBatch[0].contains("**"))
    #expect(firstBatch[0].contains("3.14"))
    #expect(firstBatch[0].contains("除以"))
    #expect(firstBatch[0].contains("等于"))
    #expect(!firstBatch[1].contains("🌱"))
    #expect(firstBatch[1].contains("余数该比谁小呢？"))

    // End-of-stream flushes remaining fragment
    let tail = chunker.flushRemaining()
    #expect(tail == "最后一步")
    #expect(chunker.flushRemaining() == nil)
}

@Test func companionMarkdownParserHandlesRichBlocksStreamingDiagramsAndPreservesJSON() {
    let raw = """
    ### 🚌 大巴车座位思路
    ---
    我们先用**线段图**对比一下总座位和人数：

    ```xiaoya-diagram
    {"type":"tape","title":"大巴车总座位关系","rows":[{"label":"6辆车","split":6,"unit":"?人","tone":"green"},{"label":"实际+空位","parts":[{"text":"已坐228人","w":228,"tone":"green"},{"text":"空位24个","w":24,"tone":"amber","dashed":true}]}],"total":"总座位 = 228 + 24 = 252"}
    ```

    6 × ? = 228 + 24 = 252
    → ? = 252 ÷ 6 = 42

    1. 先把空位补齐，得到 6 辆车的总座位数。
    2. 再平均分成 6 份，算出每辆车坐 42 人。
    > 小窍门：遇到「空着几个座位」先补满再均分！
    """

    let blocks = ExamCompanionMarkdownParser.parse(raw, isStreaming: false)
    #expect(blocks.contains { if case .heading(3, let t) = $0 { return t.contains("大巴车") } else { return false } })
    #expect(blocks.contains(.divider))
    #expect(blocks.contains {
        if case .diagram(.tape(let tape)) = $0 {
            return tape.rows.count == 2 && tape.rows[0].parts.count == 6 && tape.rows[1].parts.count == 2 && tape.total == "总座位 = 228 + 24 = 252"
        }
        return false
    })
    #expect(blocks.contains {
        if case .formulaCard(let lines) = $0 { return lines.count == 2 } else { return false }
    })
    #expect(blocks.contains { if case .listItem("1", true, _) = $0 { return true } else { return false } })
    #expect(blocks.contains { if case .callout(let c) = $0 { return c.contains("先补满再均分") } else { return false } })

    // Mid-stream unclosed xiaoya-diagram shows loading placeholder instead of raw JSON
    let midStream = "我们画张图看看：\n```xiaoya-diagram\n{\"type\":\"tape\",\"title\":\"大巴"
    let streamingBlocks = ExamCompanionMarkdownParser.parse(midStream, isStreaming: true)
    #expect(streamingBlocks.contains(.diagramLoading))

    // prettifyPreservingFencesAndMarkdown keeps **bold**, JSON, and fence newlines intact so finished turns never revert to raw code!
    let screenshotReply = """
    这是最合适的图类型：**tape（条形对比图）**，展示三年级与二年级人数的2倍关系：
    ```xiaoya-diagram
    {
      "type": "tape",
      "title": "三年级 vs 二年级参赛人数关系",
      "rows": [
        {"label": "三年级", "split": 108, "unit": "人", "tone": "green"},
        {"label": "二年级", "split": 54, "unit": "人", "tone": "amber"}
      ],
      "total": "三年级人数 = 2 × 二年级人数"
    }
    ```
    - 绿色长条代表三年级：108人
    - 橙色短条代表二年级：54人
    """
    let prettified = ExamCompanionMarkdownParser.prettifyPreservingFencesAndMarkdown(screenshotReply)
    let reparsed = ExamCompanionMarkdownParser.parse(prettified, isStreaming: false)
    #expect(reparsed.contains {
        if case .diagram(.tape(let t)) = $0 {
            return t.rows.count == 2
                && t.rows[0].parts.first?.weight == 108
                && t.rows[1].parts.first?.weight == 54
                && !t.rows[0].isFullWidthComparison
        }
        return false
    })
    #expect(reparsed.contains { if case .listItem(_, false, let txt) = $0 { return txt.contains("绿色长条") } else { return false } })
    #expect(!reparsed.contains { if case .codeBlock = $0 { return true } else { return false } })
}

@Test func companionDiagramParserSupportsAllFiveTypesAndForgivesMinorJSONQuirks() {
    let groups = ExamCompanionDiagramParser.parse(#"{"type":"groups","title":"6辆车","items":[{"label":"车1","fill":1,"note":"满座","tone":"green",}],"summary":"共6辆"}"#)
    if case .groups(let g) = groups {
        #expect(g.items.count == 1 && g.summary == "共6辆")
    } else {
        Issue.record("Expected groups diagram")
    }

    let line = ExamCompanionDiagramParser.parse(#"{"type":"number_line","min":0,"max":10,"ticks":[0,3,8,10],"jumps":[{"from":3,"to":8,"label":"+5","tone":"blue"}]}"#)
    if case .numberLine(let nl) = line {
        #expect(nl.ticks == [0, 3, 8, 10] && nl.jumps.count == 1)
    } else {
        Issue.record("Expected number_line diagram")
    }

    let geo = ExamCompanionDiagramParser.parse(#"{"type":"geometry","shapes":[{"kind":"rect","points":[[15,20],[85,75]],"tone":"green"},{"kind":"right_angle","x":15,"y":75}],"labels":[{"x":50,"y":12,"text":"长8cm"}]}"#)
    if case .geometry(let g) = geo {
        #expect(g.shapes.count == 2 && g.labels.count == 1)
    } else {
        Issue.record("Expected geometry diagram")
    }

    let steps = ExamCompanionDiagramParser.parse(#"{"type":"steps","title":"解题步骤","items":[{"title":"第1步","formula":"228 + 24 = 252","note":"算总座位"}]}"#)
    if case .steps(let s) = steps {
        #expect(s.items.count == 1 && s.items[0].formula == "228 + 24 = 252")
    } else {
        Issue.record("Expected steps diagram")
    }
}

@Test func companionSpeechChunkerSkipsFencedDiagramJSONDuringStreamingAndReplay() {
    var chunker = ExamCompanionSpeechChunker(minimumFlushLength: 4)
    var spoken: [String] = []
    let deltas = [
        "我们来看图理解！\n``",
        "`xiaoya-diagram\n{\"type\":\"tape\",\"title\":\"大巴车\",\"rows\":[]}\n`",
        "``\n把空位补上，一共是 252 个座位。"
    ]
    for d in deltas {
        spoken.append(contentsOf: chunker.appendDelta(d))
    }
    if let tail = chunker.flushRemaining() {
        spoken.append(tail)
    }
    let combined = spoken.joined(separator: " ")
    #expect(combined.contains("我们来看图理解"))
    #expect(combined.contains("252"))
    #expect(!combined.contains("xiaoya-diagram"))
    #expect(!combined.contains("tape"))
    #expect(!combined.contains("{"))

    let replayCleaned = ExamCompanionSpeechChunker.prepareForSpeech(deltas.joined())
    #expect(replayCleaned.contains("我们来看图理解"))
    #expect(!replayCleaned.contains("xiaoya-diagram"))
    #expect(!replayCleaned.contains("{"))
}

@Test func companionVoiceEngineFiltersRoboticEloquenceVoices() {
    #expect(ExamCompanionVoiceEngine.isRoboticSystemVoice(identifier: "com.apple.eloquence.zh-CN.Eddy", name: "Eddy (中文（中国大陆）)"))
    #expect(ExamCompanionVoiceEngine.isRoboticSystemVoice(identifier: "com.apple.eloquence.zh-CN.Flo", name: "Flo (中文（中国大陆）)"))
    #expect(ExamCompanionVoiceEngine.isRoboticSystemVoice(identifier: "com.apple.speech.synthesis.voice.zarvox", name: "Zarvox"))
    #expect(!ExamCompanionVoiceEngine.isRoboticSystemVoice(identifier: "com.apple.voice.compact.zh-CN.Tingting", name: "Tingting"))
    #expect(!ExamCompanionVoiceEngine.isRoboticSystemVoice(identifier: "com.apple.ttsbundle.siri_Yu-shu_zh-CN_compact", name: "Yu-shu"))
}

@Test func companionSpeechChunkerFormatsMathAndPreservesProseEllipsisAndFlushesShortOpener() {
    // Prose ellipsis must NOT turn into division remainder "余"
    let prose = ExamCompanionSpeechChunker.prepareForSpeech("想一想……对啦！")
    #expect(!prose.contains("余"))
    #expect(prose.contains("想一想"))

    // Numeric remainder, arithmetic operators, fractions, percentages, and markdown bullets
    let math = ExamCompanionSpeechChunker.prepareForSpeech("- 17 ÷ 3 = 5……2，10 - 3 - 2 = 5，3/4 加上 25%")
    #expect(math.contains("17 除以 3 等于 5余2"))
    #expect(math.contains("10减3减2 等于 5"))
    #expect(math.contains("4分之3"))
    #expect(math.contains("百分之25"))
    #expect(!math.hasPrefix("-"))

    // Short opener ("太棒啦！") flushes immediately as the very first sentence for lower TTFA
    var chunker = ExamCompanionSpeechChunker(minimumFlushLength: 6)
    let first = chunker.appendDelta("太棒啦！我们接着看下一道题")
    #expect(first == ["太棒啦！"])
}

@Test func companionInteractiveStageParserSanitizesBuildsOfflineCSPAndStreamsLoading() throws {
    let midStream = """
    我们来动态看看平行四边形怎么割补成长方形：
    ```xiaoya-interactive
    <!-- title: 平行四边形割补演示 -->
    <svg viewBox="0 0 360 180">
    """
    let streamingBlocks = ExamCompanionMarkdownParser.parse(midStream, isStreaming: true)
    #expect(streamingBlocks.contains(.interactiveLoading))

    let completed = """
    拖动滑块观察面积不变：

    ```xiaoya-interactive
    <!-- title: 平行四边形割补演示 -->
    <script src="https://cdn.example.invalid/lib.js"></script>
    <link rel="stylesheet" href="https://cdn.example.invalid/style.css">
    <svg viewBox="0 0 360 180"><rect width="100" height="80" fill="var(--xy-green)"/></svg>
    <div class="xy-controls"><input type="range" min="0" max="100" value="0"></div>
    <script>console.log("ok");</script>
    ```
    """
    let blocks = ExamCompanionMarkdownParser.parse(completed, isStreaming: false)
    let stage = try #require(blocks.compactMap { block -> ExamInteractiveStageModel? in
        if case .interactiveStage(let model) = block { return model }
        return nil
    }.first)

    #expect(stage.title == "平行四边形割补演示")
    #expect(!stage.htmlBody.contains("cdn.example.invalid"))
    #expect(stage.htmlBody.contains("<svg"))
    #expect(stage.htmlBody.contains("console.log"))

    let doc = ExamInteractiveStageBuilder.buildSandboxedDocument(for: stage, isDarkMode: false)
    #expect(doc.contains("default-src 'none'"))
    #expect(doc.contains("--xy-green"))
    #expect(doc.contains("xiaoyaStage"))

    // TTS chunker must never read raw interactive HTML/JS aloud
    let spoken = ExamCompanionSpeechChunker.prepareForSpeech(completed)
    #expect(spoken.contains("拖动滑块观察面积不变"))
    #expect(!spoken.contains("<svg"))
    #expect(!spoken.contains("xiaoya-interactive"))
}

@Test func reasoningStreamFilterStripsLeakedThinkAndPlainThinkingWithoutBreakingNormalChinese() {
    // 1. Normal Chinese reply (even starting with "思考过程很重要") passes untouched
    var normal = XiaoyaAIReasoningStreamFilter()
    let n1 = normal.push("思考过程很重要，我们先找圆心。") + normal.flush()
    #expect(n1 == "思考过程很重要，我们先找圆心。")
    #expect(!normal.didStripReasoning)

    // 2. Split <think>...</think> tags stripped seamlessly
    var tagged = XiaoyaAIReasoningStreamFilter()
    let tOut = tagged.push("<thi") + tagged.push("nk>Let me count the grid cells.</th") + tagged.push("ink>\n先找到圆心在哪一格！") + tagged.flush()
    #expect(tOut == "先找到圆心在哪一格！")
    #expect(tagged.didStripReasoning)

    // 3. Plain-text "思考过程：\nThe user is a child..." followed by short Chinese opener + real Chinese answer
    var leaked = XiaoyaAIReasoningStreamFilter()
    let chunks = [
        "思考过程：\n",
        "The user is a child who's stuck on a translation problem.\n",
        "Looking at the image: there's a grid.\n\n",
        "好嘞！\n",
        "先找圆心的位置，向南就是往下数 4 格，试试看！"
    ]
    var collected = ""
    for c in chunks { collected += leaked.push(c) }
    collected += leaked.flush()
    #expect(collected == "好嘞！\n先找圆心的位置，向南就是往下数 4 格，试试看！")
    #expect(leaked.didStripReasoning)

    // 4. Truncated stream containing ONLY leaked English CoT returns empty string
    let pureLeak = """
    思考过程：
    The user is a child who's stuck on a translation (parallel movement) problem.
    Looking at the image: there's a grid. Let me carefully examine it.
    """
    #expect(XiaoyaAIReasoningStreamFilter.sanitize(pureLeak).isEmpty)
}

@Test func tapeDiagramParserHandlesSingleBarUnitShorthandAndNeverLeaksRawJSON() throws {
    let shorthandJSON = #"{"type":"tape","title":"买票花啦","rows":[{"label":"爸爸","unit":"1份","tone":"blue"},{"label":"妈妈","unit":"1份","tone":"blue"},{"label":"贝贝","unit":"半份","tone":"amber"}],"total":"3个大人 + 1个小孩"}"#
    let parsed = try #require(ExamCompanionDiagramParser.parse(shorthandJSON))
    if case .tape(let tape) = parsed {
        #expect(tape.title == "买票花啦")
        #expect(tape.rows.count == 3)
        #expect(tape.rows[0].parts.first?.text == "1份")
        #expect(tape.rows[0].parts.first?.weight == 1.0)
        #expect(tape.rows[2].label == "贝贝")
        #expect(tape.rows[2].parts.first?.text == "半份")
        #expect(tape.rows[2].parts.first?.weight == 0.5)
        #expect(tape.total == "3个大人 + 1个小孩")
    } else {
        Issue.record("Expected tape diagram")
    }

    // Unfenced bare JSON line also renders as native diagram, not raw JSON text
    let bareMarkdown = "\(shorthandJSON)\n\n这家人一共去了几个人呀？"
    let bareBlocks = ExamCompanionMarkdownParser.parse(bareMarkdown)
    #expect(bareBlocks.contains { if case .diagram(.tape) = $0 { return true }; return false })
    #expect(!bareBlocks.contains { if case .codeBlock = $0 { return true }; return false })

    // Malformed xiaoya-diagram JSON NEVER leaks raw JSON braces as .codeBlock
    let brokenFence = """
    ```xiaoya-diagram
    {"type":"tape","title":"买票","rows":[]}
    ```
    先数一数人数吧！
    """
    let brokenBlocks = ExamCompanionMarkdownParser.parse(brokenFence)
    #expect(!brokenBlocks.contains { if case .codeBlock = $0 { return true }; return false })

    // Speech sanitizer strips bare diagram JSON too
    let spoken = ExamCompanionSpeechChunker.prepareForSpeech(bareMarkdown)
    #expect(spoken.contains("这家人一共去了几个人呀"))
    #expect(!spoken.contains("买票花啦"))
}

@Test func companionInteractiveStageRegistersBridgeBeforeBodyAndBalancesUnclosedScript() throws {
    let rawWithUnclosedScript = """
    <!-- title: 互动桥接顺序测试 -->
    <div id="demo">hello</div>
    <script>
      window.xiaoya.step(1, "第一步");
    """
    let model = try #require(ExamInteractiveStageBuilder.parse(rawWithUnclosedScript))
    #expect(model.htmlBody.contains("</script>"))

    let doc = ExamInteractiveStageBuilder.buildSandboxedDocument(for: model, isDarkMode: false)
    let bridgeRange = try #require(doc.range(of: "window.xiaoya ="))
    let errorListenerRange = try #require(doc.range(of: #"window.addEventListener("error""#))
    let rejectionListenerRange = try #require(doc.range(of: #"window.addEventListener("unhandledrejection""#))
    let headCloseRange = try #require(doc.range(of: "</head>"))
    let bodyRange = try #require(doc.range(of: #"<div id="demo">hello</div>"#))
    let resizeObserverRange = try #require(doc.range(of: "ResizeObserver"))

    // Bridge and global error handlers MUST be defined in <head> before <body> / model.htmlBody
    #expect(bridgeRange.lowerBound < headCloseRange.lowerBound)
    #expect(errorListenerRange.lowerBound < headCloseRange.lowerBound)
    #expect(rejectionListenerRange.lowerBound < headCloseRange.lowerBound)
    #expect(headCloseRange.upperBound < bodyRange.lowerBound)
    // ResizeObserver stays after the body container and is not swallowed by unclosed <script>
    #expect(bodyRange.upperBound < resizeObserverRange.lowerBound)
    let afterBody = String(doc[bodyRange.upperBound...])
    let closeBeforeResize = try #require(afterBody.range(of: "</script>"))
    let resizeInAfter = try #require(afterBody.range(of: "ResizeObserver"))
    #expect(closeBeforeResize.upperBound < resizeInAfter.lowerBound)
}
