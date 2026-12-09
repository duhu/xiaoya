import CoreGraphics
import Foundation
import Testing
@testable import ExamCropKit

private struct MockCompanionTransport: ExamCompanionTransport {
    let chunks: [String]
    let usage: ExamCompanionUsage

    func streamReply(
        turns: [ExamCompanionTurn],
        requestedStage: ExamSocraticStage,
        apiKey: String,
        config: ExamCompanionConfig
    ) -> AsyncThrowingStream<ExamCompanionStreamEvent, Error> {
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

private func makeSyntheticExamCGImage(width: Int, height: Int) throws -> CGImage {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(CGColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setFillColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1))
    ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 3))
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
    #expect(max(packet.contextSize.width, packet.contextSize.height) <= 1024)
    #expect(max(packet.closeupSize.width, packet.closeupSize.height) <= 1280)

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

    let messages = ExamCompanionPromptBuilder.buildOpenAIMessages(turns: turns, requestedStage: .checkWork)
    #expect(messages.count == 6) // 1 system + 5 turns

    let sys = try #require(messages[0]["content"] as? String)
    #expect(sys.contains("启发式苏格拉底"))
    #expect(sys.contains("不要在孩子自己算出来之前直接给出最终答案"))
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
    let mock = MockCompanionTransport(
        chunks: ["我们先看题目：", "一共有 303 个花瓶，每 8 个装一箱，", "应该用什么运算呢？"],
        usage: ExamCompanionUsage(promptTokens: 900, completionTokens: 45, totalTokens: 945, estimatedCostYuan: 0.003)
    )
    let controller = ExamCompanionController(transport: mock)
    let page1 = try makeSyntheticExamCGImage(width: 800, height: 600)
    let page2 = try makeSyntheticExamCGImage(width: 800, height: 600)
    let selectedRect = CGRect(x: 0.15, y: 0.20, width: 0.50, height: 0.35)

    #expect(controller.lockRegion(normalizedRect: selectedRect, fullImage: page1, sourceDescription: "PLP120 (USB)") == true)
    #expect(controller.activeAnchor?.normalizedRect == selectedRect)

    var recordedUsage: ExamCompanionUsage?
    controller.sendQuestion(
        text: "这题怎么下手？",
        stage: .understand,
        apiKey: "test-key",
        onUsage: { recordedUsage = $0 },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 120_000_000)

    #expect(controller.turns.count == 2)
    #expect(controller.turns[0].visualPacket != nil)
    #expect(controller.turns[0].isFreshHandwritingCheck == false)
    #expect(controller.turns[1].text.contains("303"))
    #expect(controller.turns[1].isStreaming == false)
    #expect(recordedUsage?.totalTokens == 945)

    // Fresh handwriting check reuses the EXACT SAME red selection rect!
    controller.sendQuestion(
        text: "我写好了你看对不对",
        stage: .checkWork,
        freshImageForCheck: page2,
        apiKey: "test-key",
        onUsage: { _ in },
        onStatusMessage: { _ in }
    )
    try? await Task.sleep(nanoseconds: 120_000_000)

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
        visionModelId: "qwen-vl-max",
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
