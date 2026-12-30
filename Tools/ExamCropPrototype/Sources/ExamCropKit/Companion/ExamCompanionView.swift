import AppKit
import CoreGraphics
import SwiftUI
import XiaoyaAI

// MARK: - Companion Tutor Controller

@MainActor
public final class ExamCompanionController: ObservableObject {
    @Published public var activeAnchor: ExamCompanionVisualAnchor?
    @Published public var activeQuestionContext: ExamCompanionQuestionContext?
    @Published public var turns: [ExamCompanionTurn] = []
    @Published public var isStreaming: Bool = false
    @Published public var isHardwarePTTHeld: Bool = false
    @Published public var config: ExamCompanionConfig = ExamCompanionConfig.load()
    @Published public var errorMessage: String?
    @Published public var routeNoticeMessage: String?
    @Published public private(set) var activeRouteOrigin: XiaoyaAIRouteOrigin?
    public let voice: ExamCompanionVoiceEngine

    private let transport: ExamCompanionTransport
    private let platformAvailabilityProvider: () -> Bool
    private var streamTask: Task<Void, Never>?
    private var activeTutorTurnId: UUID?

    public init(
        transport: ExamCompanionTransport = ArkDirectCompanionTransport(),
        voice: ExamCompanionVoiceEngine = ExamCompanionVoiceEngine(),
        platformAvailabilityProvider: @escaping () -> Bool = {
            XiaoyaAIHelperEnvironment.loadPlatformConfig() != nil
        }
    ) {
        self.transport = transport
        self.voice = voice
        self.platformAvailabilityProvider = platformAvailabilityProvider
    }

    public var isPlatformManagedAvailable: Bool {
        platformAvailabilityProvider()
    }

    public var isVisionModelConfigured: Bool {
        (isPlatformManagedAvailable && config.preferPlatformManaged)
            || !config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func isReadyToChat(fallbackAPIKey: String) -> Bool {
        if isPlatformManagedAvailable && config.preferPlatformManaged {
            return true
        }
        return !config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !config.effectiveAPIKey(fallback: fallbackAPIKey).isEmpty
    }

    public func saveConfig() {
        config.save()
    }

    public func lockRegion(
        normalizedRect: CGRect,
        fullImage: CGImage,
        sourceDescription: String,
        pointerPoint: CGPoint? = nil,
        preserveQuestionContext: Bool = false
    ) -> Bool {
        guard let packet = ExamVisualPromptPackager.package(
            fullImage: fullImage,
            normalizedRect: normalizedRect,
            pointerPoint: pointerPoint
        ) else {
            errorMessage = "选区打包失败，请重新框选稍大一点的区域。"
            return false
        }
        let anchor = ExamCompanionVisualAnchor(
            normalizedRect: normalizedRect,
            pointerPoint: pointerPoint,
            sourceDescription: sourceDescription,
            fullImage: fullImage,
            packaged: packet
        )
        // Starting a brand-new region resets the prior thread unless refreshing the exact same box
        if activeAnchor?.normalizedRect != anchor.normalizedRect {
            stopStreaming()
            turns.removeAll()
            if !preserveQuestionContext {
                activeQuestionContext = nil
            }
        }
        activeAnchor = anchor
        errorMessage = nil
        return true
    }

    /// Binds a structured question from「作业批改」and enters guided tutoring mode.
    /// Automatically anchors the question's box on the source sheet (when available) and optionally kicks off the first guided turn.
    public func bindExtractedQuestion(
        context: ExamCompanionQuestionContext,
        sheetImage: CGImage?,
        autoStart: Bool,
        apiKey: String,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        stopStreaming()
        turns.removeAll()
        activeQuestionContext = context
        errorMessage = nil

        if let sheetImage,
           let box = context.normalizedBox,
           let packet = ExamVisualPromptPackager.packageSingleCloseup(
            fullImage: sheetImage,
            normalizedRect: box
           ) {
            activeAnchor = ExamCompanionVisualAnchor(
                normalizedRect: box,
                pointerPoint: nil,
                sourceDescription: "\(context.sheetTitle) · \(context.displayNumber)",
                fullImage: sheetImage,
                packaged: packet
            )
        } else {
            activeAnchor = nil
        }

        guard autoStart, isReadyToChat(fallbackAPIKey: apiKey) else {
            onStatusMessage("已载入 \(context.displayNumber)，可直接提问或点击下方快捷引导")
            return
        }

        let openingStage: ExamSocraticStage
        let openingPrompt: String
        switch context.gradingStatus {
        case .wrong:
            openingStage = .understand
            openingPrompt = "我做的\(context.displayNumber)出错了，请引导我发现错在哪里并自己改过来。"
        case .correct:
            openingStage = .celebrate
            openingPrompt = "我这道\(context.displayNumber)做对了，帮我总结一下解题窍门和易错点吧！"
        case .pending, .unanswered, .none:
            openingStage = .understand
            openingPrompt = "这道\(context.displayNumber)我不太确定怎么下手，可以一步步引导我思考吗？"
        }

        sendQuestion(
            text: openingPrompt,
            scenario: .questionTutor(stage: openingStage, context: context),
            freshImageForCheck: nil,
            fallbackStageImage: activeAnchor == nil ? sheetImage : nil,
            apiKey: apiKey,
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }

    /// Binds a question directly from「我的题库」(unified backend workbook + local scanned bank)
    /// into guided Socratic tutoring mode, attaching an optional visual anchor (handwritten crop or clean figure).
    public func bindBankQuestion(
        context: ExamCompanionQuestionContext,
        visualImage: CGImage?,
        autoStart: Bool,
        apiKey: String,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        stopStreaming()
        turns.removeAll()
        activeQuestionContext = context
        errorMessage = nil

        if let visualImage,
           let packet = ExamVisualPromptPackager.packageSingleCloseup(
            fullImage: visualImage,
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1)
           ) {
            activeAnchor = ExamCompanionVisualAnchor(
                normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
                pointerPoint: nil,
                sourceDescription: "\(context.sheetTitle) · \(context.displayNumber)",
                fullImage: visualImage,
                packaged: packet
            )
        } else {
            activeAnchor = nil
        }

        guard autoStart, isReadyToChat(fallbackAPIKey: apiKey) else {
            onStatusMessage("已载入 \(context.displayNumber)，可直接提问或点击下方快捷引导")
            return
        }

        let openingStage: ExamSocraticStage
        let openingPrompt: String
        switch context.gradingStatus {
        case .wrong:
            openingStage = .understand
            openingPrompt = "我做的\(context.displayNumber)出错了，请引导我发现错在哪里并自己改过来。"
        case .correct:
            openingStage = .celebrate
            openingPrompt = "我这道\(context.displayNumber)做对了，帮我总结一下解题窍门和易错点吧！"
        case .pending, .unanswered, .none:
            openingStage = .understand
            openingPrompt = "这道\(context.displayNumber)我想跟着你一步步搞懂，请先带我审题拆条件吧！"
        }

        sendQuestion(
            text: openingPrompt,
            scenario: .questionTutor(stage: openingStage, context: context),
            freshImageForCheck: nil,
            fallbackStageImage: visualImage,
            apiKey: apiKey,
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }

    public func unbindQuestionContext() {
        stopStreaming()
        voice.stopSpeaking()
        activeQuestionContext = nil
        activeAnchor = nil
        turns.removeAll()
        errorMessage = nil
    }

    public func clearAnchor() {
        stopStreaming()
        activeAnchor = nil
        errorMessage = nil
    }

    public func resetSession() {
        stopStreaming()
        voice.shutdown()
        turns.removeAll()
        activeAnchor = nil
        activeQuestionContext = nil
        errorMessage = nil
    }

    public func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        voice.stopSpeaking()
        if let lastIdx = turns.indices.last, turns[lastIdx].isStreaming {
            turns[lastIdx].isStreaming = false
        }
    }

    @discardableResult
    public func copyAnchorImageToClipboard() -> Bool {
        guard let anchor = activeAnchor else { return false }
        return ExamVisualPromptPackager.copyAnnotatedImageToClipboard(
            fullImage: anchor.fullImage,
            normalizedRect: anchor.normalizedRect,
            pointerPoint: anchor.pointerPoint
        )
    }

    /// Sends a multimodal question under the requested scenario profile.
    /// - When `scenario` is `nil`, automatically chooses `.questionTutor` if an extracted question is bound, otherwise `.freeDesk`.
    /// - If a red-box `activeAnchor` exists, attaches dual images (annotated full page + zoomed close-up).
    /// - If NO red box is drawn yet and `fallbackStageImage` is available, automatically captures the full desk/sheet frame!
    public func sendQuestion(
        text: String,
        scenario: ExamCompanionScenario? = nil,
        freshImageForCheck: CGImage? = nil,
        fallbackStageImage: CGImage? = nil,
        isLiveCameraSource: Bool = false,
        apiKey: String,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || activeAnchor != nil || activeQuestionContext != nil || fallbackStageImage != nil else { return }

        let resolvedScenario: ExamCompanionScenario = {
            if let explicit = scenario { return explicit }
            if let ctx = activeQuestionContext {
                let stage: ExamSocraticStage = turns.isEmpty ? .understand : .hint
                return .questionTutor(stage: stage, context: ctx)
            }
            return .freeDesk
        }()

        let turnStage: ExamSocraticStage = {
            if case .questionTutor(let s, _) = resolvedScenario { return s }
            return .understand
        }()

        stopStreaming()
        errorMessage = nil

        var packetForTurn: ExamCompanionVisualPacket?
        var isFreshCheck = false

        let lastVisualFingerprint = turns.last(where: { $0.visualPacket != nil })?.visualPacket?.visualFingerprint

        if let freshImageForCheck {
            if let existing = activeAnchor,
               let freshPacket = activeQuestionContext != nil
                ? ExamVisualPromptPackager.packageSingleCloseup(fullImage: freshImageForCheck, normalizedRect: existing.normalizedRect)
                : ExamVisualPromptPackager.package(
                    fullImage: freshImageForCheck,
                    normalizedRect: existing.normalizedRect,
                    pointerPoint: existing.pointerPoint
                ) {
                activeAnchor = ExamCompanionVisualAnchor(
                    normalizedRect: existing.normalizedRect,
                    pointerPoint: existing.pointerPoint,
                    sourceDescription: existing.sourceDescription,
                    fullImage: freshImageForCheck,
                    packaged: freshPacket
                )
                packetForTurn = freshPacket
                isFreshCheck = true
            } else if let fullPacket = ExamVisualPromptPackager.packageFullFrame(fullImage: freshImageForCheck) {
                packetForTurn = fullPacket
                isFreshCheck = true
            }
        } else if let anchor = activeAnchor {
            // Attach visual packet on first visual turn; on subsequent live-camera turns, refresh ONLY if the desk visually changed!
            let hasSentVisual = turns.contains(where: { $0.visualPacket != nil })
            if isLiveCameraSource, let liveImg = fallbackStageImage, hasSentVisual {
                let nextFP = ExamVisualPromptPackager.computeLumaFingerprint(liveImg)
                let changed = lastVisualFingerprint.map {
                    ExamVisualPromptPackager.meanFingerprintDelta(nextFP, $0) > 4.0
                } ?? true
                if changed,
                   let refreshed = activeQuestionContext != nil
                    ? ExamVisualPromptPackager.packageSingleCloseup(fullImage: liveImg, normalizedRect: anchor.normalizedRect)
                    : ExamVisualPromptPackager.package(
                        fullImage: liveImg,
                        normalizedRect: anchor.normalizedRect,
                        pointerPoint: anchor.pointerPoint
                    ) {
                    activeAnchor = ExamCompanionVisualAnchor(
                        normalizedRect: anchor.normalizedRect,
                        pointerPoint: anchor.pointerPoint,
                        sourceDescription: anchor.sourceDescription,
                        fullImage: liveImg,
                        packaged: refreshed
                    )
                    packetForTurn = refreshed
                }
            } else if !hasSentVisual {
                packetForTurn = anchor.packaged
            }
        } else if let stageImg = fallbackStageImage {
            // Live camera: snap fresh frame on Turn 1, and on follow-up turns ONLY when desk visually changed
            // (static desk = 0 extra vision tokens + keeps KV Prompt Cache prefix warm!).
            // Static imported sheet: attach once on Turn 1.
            let hasSentVisual = turns.contains(where: { $0.visualPacket != nil })
            if !hasSentVisual || turnStage == .checkWork {
                packetForTurn = ExamVisualPromptPackager.packageFullFrame(fullImage: stageImg)
            } else if isLiveCameraSource {
                let nextFP = ExamVisualPromptPackager.computeLumaFingerprint(stageImg)
                let changed = lastVisualFingerprint.map {
                    ExamVisualPromptPackager.meanFingerprintDelta(nextFP, $0) > 4.0
                } ?? true
                if changed {
                    packetForTurn = ExamVisualPromptPackager.packageFullFrame(fullImage: stageImg)
                }
            }
        }

        let userText: String
        if !trimmed.isEmpty {
            userText = trimmed
        } else if resolvedScenario.isGuidedTutor {
            userText = "这道题我该怎么下手思考呢？"
        } else {
            userText = "帮我看看当前画面的内容。"
        }

        let childTurn = ExamCompanionTurn(
            role: .child,
            text: userText,
            stage: turnStage,
            scenarioBadgeLabel: resolvedScenario.turnBadgeLabel,
            isGuidedTutor: resolvedScenario.isGuidedTutor,
            isFreshHandwritingCheck: isFreshCheck,
            visualPacket: packetForTurn
        )
        turns.append(childTurn)

        let historySnapshot = turns
        let tutorTurnId = UUID()
        activeTutorTurnId = tutorTurnId
        turns.append(ExamCompanionTurn(
            id: tutorTurnId,
            role: .tutor,
            text: "",
            stage: turnStage,
            scenarioBadgeLabel: resolvedScenario.turnBadgeLabel,
            isGuidedTutor: resolvedScenario.isGuidedTutor,
            isStreaming: true
        ))
        isStreaming = true
        if isFreshCheck {
            onStatusMessage("小芽正在看你刚写的新步骤…")
        } else if resolvedScenario.isGuidedTutor {
            onStatusMessage("小芽老师正在看题思考引导思路…")
        } else {
            onStatusMessage("小芽正在查看画面并组织回答…")
        }

        let currentConfig = config
        let currentTransport = transport

        streamTask = Task { [weak self] in
            var speechChunker = ExamCompanionSpeechChunker()
            var reasoningFilter = XiaoyaAIReasoningStreamFilter()
            do {
                let stream = currentTransport.streamReply(
                    turns: historySnapshot,
                    scenario: resolvedScenario,
                    apiKey: apiKey,
                    config: currentConfig
                )
                for try await event in stream {
                    if Task.isCancelled { break }
                    let filteredChunk: String
                    let completedSentences: [String]
                    let trailingSentence: String?
                    let isSuppressingReasoning: Bool
                    let didStripReasoning: Bool
                    switch event {
                    case .delta(let chunk):
                        filteredChunk = reasoningFilter.push(chunk)
                        isSuppressingReasoning = reasoningFilter.isSuppressingReasoning
                        didStripReasoning = reasoningFilter.didStripReasoning
                        completedSentences = filteredChunk.isEmpty ? [] : speechChunker.appendDelta(filteredChunk)
                        trailingSentence = nil
                    case .finished:
                        filteredChunk = reasoningFilter.flush()
                        isSuppressingReasoning = false
                        didStripReasoning = reasoningFilter.didStripReasoning
                        var sents = filteredChunk.isEmpty ? [] : speechChunker.appendDelta(filteredChunk)
                        if let rem = speechChunker.flushRemaining() {
                            sents.append(rem)
                        }
                        completedSentences = sents
                        trailingSentence = nil
                    case .routeSelected, .usage:
                        filteredChunk = ""
                        isSuppressingReasoning = reasoningFilter.isSuppressingReasoning
                        didStripReasoning = reasoningFilter.didStripReasoning
                        completedSentences = []
                        trailingSentence = nil
                    }

                    await MainActor.run { [weak self] in
                        guard let self, self.activeTutorTurnId == tutorTurnId,
                              let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }) else { return }
                        switch event {
                        case .routeSelected(let origin):
                            self.activeRouteOrigin = origin
                            if origin == .fallbackDirectOpenAI {
                                let notice = "家庭后台暂不可达或未开启对话代理（局域网内请检查「本地网络」权限），已自动切换本地直连模型。"
                                self.routeNoticeMessage = notice
                                onStatusMessage(notice)
                            } else if origin == .platformManaged {
                                self.routeNoticeMessage = nil
                            }
                        case .delta:
                            if isSuppressingReasoning && self.turns[idx].text.isEmpty {
                                onStatusMessage("小芽老师正在仔细审题构思…")
                            }
                            if !filteredChunk.isEmpty {
                                self.turns[idx].text += filteredChunk
                            }
                            if self.voice.autoSpeakReplies && !self.voice.isListening {
                                for sentence in completedSentences {
                                    self.voice.enqueueSentence(sentence, turnId: tutorTurnId)
                                }
                            }
                        case .usage(let usage):
                            onUsage(usage)
                        case .finished:
                            if !filteredChunk.isEmpty {
                                self.turns[idx].text += filteredChunk
                            }
                            let cleanedText = ExamCompanionMarkdownParser.prettifyPreservingFencesAndMarkdown(
                                XiaoyaAIReasoningStreamFilter.sanitize(self.turns[idx].text)
                            )
                            if cleanedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && didStripReasoning {
                                self.turns[idx].text = "这道题细节比较多，小芽刚刚想得太入神啦。再点一下重试，或直接告诉我你想先看哪一步吧！"
                            } else {
                                self.turns[idx].text = cleanedText
                            }
                            self.turns[idx].isStreaming = false
                            self.isStreaming = false
                            if self.voice.autoSpeakReplies && !self.voice.isListening {
                                for sentence in completedSentences {
                                    self.voice.enqueueSentence(sentence, turnId: tutorTurnId)
                                }
                                if let tail = trailingSentence {
                                    self.voice.enqueueSentence(tail, turnId: tutorTurnId)
                                }
                            }
                            onStatusMessage("小芽已回复")
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                let flushedTailText = reasoningFilter.flush()
                let didStripReasoning = reasoningFilter.didStripReasoning
                var finalSentences = flushedTailText.isEmpty ? [] : speechChunker.appendDelta(flushedTailText)
                if let rem = speechChunker.flushRemaining() {
                    finalSentences.append(rem)
                }
                let finalSentencesSnapshot = finalSentences
                await MainActor.run { [weak self] in
                    guard let self, self.activeTutorTurnId == tutorTurnId else { return }
                    if let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }), self.turns[idx].isStreaming {
                        if !flushedTailText.isEmpty {
                            self.turns[idx].text += flushedTailText
                        }
                        let cleanedText = ExamCompanionMarkdownParser.prettifyPreservingFencesAndMarkdown(
                            XiaoyaAIReasoningStreamFilter.sanitize(self.turns[idx].text)
                        )
                        if cleanedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && didStripReasoning {
                            self.turns[idx].text = "这道题细节比较多，小芽刚刚想得太入神啦。再点一下重试，或直接告诉我你想先看哪一步吧！"
                        } else {
                            self.turns[idx].text = cleanedText
                        }
                        self.turns[idx].isStreaming = false
                    }
                    if self.voice.autoSpeakReplies && !self.voice.isListening {
                        for sentence in finalSentencesSnapshot {
                            self.voice.enqueueSentence(sentence, turnId: tutorTurnId)
                        }
                    }
                    self.isStreaming = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.activeTutorTurnId == tutorTurnId else { return }
                    if let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }), self.turns[idx].text.isEmpty {
                        self.turns.remove(at: idx)
                    } else if let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }) {
                        self.turns[idx].isStreaming = false
                    }
                    self.isStreaming = false
                    self.errorMessage = error.localizedDescription
                    onStatusMessage("伴读问答未能完成：\(error.localizedDescription)")
                }
            }
        }
    }
}

// MARK: - Right Workspace Companion Tutor View

public struct ExamCompanionView: View {
    @ObservedObject var companion: ExamCompanionController
    @ObservedObject private var voice: ExamCompanionVoiceEngine
    let isLiveCameraAvailable: Bool
    let isLiveStageActive: Bool
    let isAPIKeyReady: Bool
    let apiKeyProvider: () -> String
    let freshFrameProvider: () -> CGImage?
    let liveCameraFrameProvider: () -> CGImage?
    let onOpenConfig: () -> Void
    let onUsage: (ExamCompanionUsage) -> Void
    let onStatusMessage: (String) -> Void

    @State private var draftInput: String = ""
    @State private var pttPressStartedAt: Date?
    @State private var isHoldingPTT: Bool = false
    @State private var isCancelingPTT: Bool = false

    public init(
        companion: ExamCompanionController,
        isLiveCameraAvailable: Bool,
        isLiveStageActive: Bool? = nil,
        isAPIKeyReady: Bool,
        apiKeyProvider: @escaping () -> String,
        freshFrameProvider: @escaping () -> CGImage?,
        liveCameraFrameProvider: (() -> CGImage?)? = nil,
        onOpenConfig: @escaping () -> Void,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        self.companion = companion
        self.voice = companion.voice
        self.isLiveCameraAvailable = isLiveCameraAvailable
        self.isLiveStageActive = isLiveStageActive ?? isLiveCameraAvailable
        self.isAPIKeyReady = isAPIKeyReady
        self.apiKeyProvider = apiKeyProvider
        self.freshFrameProvider = freshFrameProvider
        self.liveCameraFrameProvider = liveCameraFrameProvider ?? freshFrameProvider
        self.onOpenConfig = onOpenConfig
        self.onUsage = onUsage
        self.onStatusMessage = onStatusMessage
    }

    public var body: some View {
        VStack(spacing: 0) {
            companionSubHeader

            if let qCtx = companion.activeQuestionContext {
                boundQuestionStrip(qCtx)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            } else if let anchor = companion.activeAnchor {
                lockedAnchorStrip(anchor)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            if !isAPIKeyReady || !companion.isVisionModelConfigured {
                missingModelBanner
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            Divider()
                .overlay(XiaoyaStudioPalette.sageBorder.opacity(0.6))

            if companion.turns.isEmpty {
                emptyCompanionGuide
            } else {
                chatScrollArea
            }

            if let notice = companion.routeNoticeMessage, companion.errorMessage == nil {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                        .lineLimit(2)
                    Spacer()
                    Button("知道了") {
                        companion.routeNoticeMessage = nil
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.borderless)
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(XiaoyaStudioPalette.forestLight.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            if let err = companion.errorMessage ?? voice.voiceErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(XiaoyaStudioPalette.warmAmber)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                        .lineLimit(2)
                    Spacer()
                    Button("关闭") {
                        companion.errorMessage = nil
                        voice.voiceErrorMessage = nil
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.borderless)
                    .foregroundStyle(XiaoyaStudioPalette.warmAmber)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(XiaoyaStudioPalette.warmAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            Divider()
                .overlay(XiaoyaStudioPalette.sageBorder.opacity(0.6))
            quickChipsAndInputBar
        }
        .background(XiaoyaStudioPalette.cardSurface)
        .onChange(of: voice.voiceErrorMessage) { _, err in
            if err != nil {
                isHoldingPTT = false
                isCancelingPTT = false
                pttPressStartedAt = nil
                companion.isHardwarePTTHeld = false
            }
        }
        .onDisappear {
            if isHoldingPTT || companion.isHardwarePTTHeld || voice.isListening {
                isHoldingPTT = false
                isCancelingPTT = false
                pttPressStartedAt = nil
                companion.isHardwarePTTHeld = false
                voice.cancelListening()
            }
        }
    }

    // MARK: - Warm Xiaoya Companion Header

    private var companionSubHeader: some View {
        let bound = companion.activeQuestionContext
        let isWrong = bound?.gradingStatus == .wrong
        let badgeTint: Color = bound == nil ? XiaoyaStudioPalette.forestAccent : (isWrong ? XiaoyaStudioPalette.coralRed : XiaoyaStudioPalette.forestDeep)
        let badgeBg: Color = bound == nil ? XiaoyaStudioPalette.forestLight : (isWrong ? XiaoyaStudioPalette.coralRed.opacity(0.12) : XiaoyaStudioPalette.forestLight)

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(badgeBg)
                    .frame(width: 34, height: 34)
                Image(systemName: bound == nil ? "sparkles" : (isWrong ? "wand.and.stars" : "graduationcap.fill"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(badgeTint)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(bound == nil ? "小芽智能伴读" : "小芽引导伴读")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    Text(bound?.badgeTitle ?? "自由问答")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(badgeTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(badgeBg, in: Capsule())
                }
                Text(bound == nil
                     ? "自由看桌面自然直答；从「作业批改」点单题进入启发引导"
                     : "已锁定当前题目与诊断上下文，循序启发不直接剧透答案")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .lineLimit(1)
            }

            Spacer()

            if voice.isSpeaking {
                Button {
                    voice.stopSpeaking()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("停止朗读")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .buttonStyle(XiaoyaStudioChipButtonStyle(accent: XiaoyaStudioPalette.coralRed, isSelected: true))
                .help("立即停止小芽语音朗读")
            } else {
                Button {
                    voice.autoSpeakReplies.toggle()
                    onStatusMessage(voice.autoSpeakReplies ? "已开启小芽分句柔和朗读" : "已静音小芽自动朗读")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: voice.autoSpeakReplies ? "speaker.wave.2.fill" : "speaker.slash")
                            .font(.system(size: 11, weight: .semibold))
                        Text(voice.autoSpeakReplies ? "自动朗读" : "已静音")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .buttonStyle(XiaoyaStudioChipButtonStyle(
                    accent: voice.autoSpeakReplies ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.inkSecondary,
                    isSelected: voice.autoSpeakReplies
                ))
                .help(voice.autoSpeakReplies ? "点击静音自动朗读" : "点击开启自动分句朗读")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: - Bound Extracted Question Banner (From「作业批改」)

    private func boundQuestionStrip(_ ctx: ExamCompanionQuestionContext) -> some View {
        let isWrong = ctx.gradingStatus == .wrong
        let borderTint = isWrong ? XiaoyaStudioPalette.coralRed.opacity(0.45) : XiaoyaStudioPalette.forestAccent.opacity(0.4)

        return HStack(spacing: 11) {
            if let anchor = companion.activeAnchor {
                Image(decorative: anchor.packaged.closeupPreview, scale: 1.0)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 82, height: 52)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(borderTint, lineWidth: 1.4)
                    )
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(ctx.displayNumber)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    Text(ctx.questionKindName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(XiaoyaStudioPalette.sageBorder.opacity(0.45), in: Capsule())
                    if isWrong {
                        Text("错题")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.coralRed)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(XiaoyaStudioPalette.coralRed.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                }
                Text(ctx.stem)
                    .font(.caption2)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .lineLimit(2)
            }

            Button {
                companion.unbindQuestionContext()
                onStatusMessage("已切回自由看桌面问答模式")
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("自由问")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(XiaoyaStudioChipButtonStyle())
            .help("退出单题引导，切回自由看桌面问答")
        }
        .padding(10)
        .background(XiaoyaStudioPalette.cardSoftSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(borderTint, lineWidth: 1.2)
        )
    }

    // MARK: - Locked Visual Anchor Strip

    private func lockedAnchorStrip(_ anchor: ExamCompanionVisualAnchor) -> some View {
        HStack(spacing: 12) {
            Image(decorative: anchor.packaged.closeupPreview, scale: 1.0)
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 54)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(XiaoyaStudioPalette.coralRed.opacity(0.65), lineWidth: 1.5)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("已圈选局部区域")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    Text(anchor.sourceDescription)
                        .font(.caption2)
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .lineLimit(1)
                }
                Text("直接打字可自由提问该区域；点下方「怎么下手思考」进入启发引导。")
                    .font(.caption2)
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                companion.clearAnchor()
                onStatusMessage("已清除局部选区")
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .buttonStyle(XiaoyaStudioChipButtonStyle())
            .help("清除局部选区")
        }
        .padding(10)
        .background(XiaoyaStudioPalette.cardSoftSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1)
        )
    }

    private var missingModelBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(XiaoyaStudioPalette.warmAmber)
            Text(!isAPIKeyReady ? "尚未配置视觉服务 Key 与模型 ID。" : "尚未填写伴读视觉模型 ID（可随时先复制红框图使用）。")
                .font(.caption)
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
            Spacer()
            Button("去设置") {
                onOpenConfig()
            }
            .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.warmAmber, compact: true))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(XiaoyaStudioPalette.warmAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(XiaoyaStudioPalette.warmAmber.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - Chat Stream

    private var chatScrollArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(companion.turns) { turn in
                        turnBubble(turn)
                            .id(turn.id)
                    }
                }
                .padding(16)
            }
            .onChange(of: companion.turns.count) { _, _ in
                if let last = companion.turns.last {
                    withAnimation(XiaoyaStudioMotion.micro) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: companion.turns.last?.text.count) { _, _ in
                if let last = companion.turns.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private func turnBubble(_ turn: ExamCompanionTurn) -> some View {
        let isChild = (turn.role == .child)
        return HStack(alignment: .top, spacing: 8) {
            if isChild { Spacer(minLength: 42) }

            VStack(alignment: isChild ? .trailing : .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !isChild {
                        Text(turn.isGuidedTutor ? "小芽老师" : "小芽助手")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                        if let badge = turn.scenarioBadgeLabel {
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(XiaoyaStudioPalette.forestAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(XiaoyaStudioPalette.forestLight, in: Capsule())
                        }
                        if !turn.isStreaming && !turn.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let isSpeakingThis = voice.isSpeaking && voice.speakingTurnId == turn.id
                            Button {
                                if isSpeakingThis {
                                    voice.stopSpeaking()
                                } else {
                                    voice.speakFullReply(turn.text, turnId: turn.id)
                                }
                            } label: {
                                Image(systemName: isSpeakingThis ? "stop.circle.fill" : "speaker.wave.2")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isSpeakingThis ? XiaoyaStudioPalette.coralRed : XiaoyaStudioPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaStudioPointerHover()
                            .help(isSpeakingThis ? "停止朗读" : "朗读这条回复")
                        }
                    } else if turn.isFreshHandwritingCheck {
                        Label("已抓最新纸笔画面", systemImage: "camera.viewfinder")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(XiaoyaStudioPalette.forestLight, in: Capsule())
                    }
                }

                if let pkt = turn.visualPacket, isChild {
                    Image(decorative: pkt.closeupPreview, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 168, maxHeight: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1)
                        )
                }

                Group {
                    if turn.text.isEmpty && turn.isStreaming {
                        HStack(spacing: 7) {
                            ProgressView().controlSize(.mini)
                            Text(turn.isGuidedTutor ? "正在看题思考引导问题…" : "正在查看画面并组织回答…")
                                .font(.caption)
                                .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        }
                    } else {
                        ExamCompanionRichTextView(
                            text: turn.text,
                            isChild: isChild,
                            isStreaming: turn.isStreaming
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    isChild ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.tutorBubbleSurface,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isChild ? Color.clear : XiaoyaStudioPalette.sageBorder, lineWidth: 1)
                )
            }

            if !isChild { Spacer(minLength: 28) }
        }
    }

    // MARK: - Warm Empty Guide

    private var emptyCompanionGuide: some View {
        GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 13) {
                    ZStack {
                        Circle()
                            .fill(XiaoyaStudioPalette.forestLight)
                            .frame(width: 54, height: 54)
                        Image(systemName: companion.activeQuestionContext != nil ? "graduationcap.fill" : "sparkles")
                            .font(.system(size: 22))
                            .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    }

                    VStack(spacing: 5) {
                        Text(companion.activeQuestionContext != nil
                             ? "已锁定单题，开始一步步引导思考"
                             : "看桌面自由提问，或从「作业批改」点单题引导")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                            .multilineTextAlignment(.center)
                        Text(companion.activeQuestionContext != nil
                             ? "结合当前题干与诊断信息循序点拨，不在思考前剧透答案"
                             : "直接打字会自然看整页直答；画红框或点击拆出的题目可进入启发讲题")
                            .font(.caption)
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        stepRow("1", "自由看桌面：直接打字问整页试卷情况、查错或辨认字词，自然直答")
                        stepRow("2", "单题启发引导：在「作业批改」切题后点任意题目「问小芽 / 引导订正」")
                        stepRow("3", "纸笔追帧复查：在原卷写下新步骤后，点「看我新写的步骤」即时核对")
                    }
                    .frame(maxWidth: 350, alignment: .leading)
                    .padding(14)
                    .background(XiaoyaStudioPalette.cardSoftSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1)
                    )

                    if companion.activeAnchor != nil || companion.activeQuestionContext != nil {
                        Button {
                            triggerQuickPrompt(
                                "这道题我不知道怎么下手，可以一步步引导我思考吗？",
                                scenario: .questionTutor(stage: .understand, context: companion.activeQuestionContext),
                                refreshFrame: false
                            )
                        } label: {
                            Label("开始引导这道题", systemImage: "sparkles")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(XiaoyaStudioPrimaryButtonStyle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stepRow(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(n)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                .frame(width: 20, height: 20)
                .background(XiaoyaStudioPalette.forestLight, in: Circle())
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(XiaoyaStudioPalette.inkPrimary.opacity(0.88))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Quick Chips & Rounded Composer Bar

    private var quickChipsAndInputBar: some View {
        let isFocusedQuestion = companion.activeQuestionContext != nil || companion.activeAnchor != nil

        return VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if isFocusedQuestion {
                        quickChip("怎么下手思考？", icon: "lightbulb.fill", tint: XiaoyaStudioPalette.forestAccent) {
                            triggerQuickPrompt(
                                "这道题我该怎么下手思考？",
                                scenario: .questionTutor(stage: .understand, context: companion.activeQuestionContext),
                                refreshFrame: false
                            )
                        }
                        quickChip("再提示一小步", icon: "arrow.turn.down.right", tint: XiaoyaStudioPalette.forestDeep) {
                            triggerQuickPrompt(
                                "我还是有点卡壳，请再给我一小步提示。",
                                scenario: .questionTutor(stage: .hint, context: companion.activeQuestionContext),
                                refreshFrame: false
                            )
                        }
                        quickChip("看我新写的步骤", icon: "camera.viewfinder", tint: XiaoyaStudioPalette.warmAmber, disabled: !isLiveCameraAvailable) {
                            triggerQuickPrompt(
                                "我在纸上刚写下了新步骤，帮我看看对不对、下一步怎么想？",
                                scenario: .questionTutor(stage: .checkWork, context: companion.activeQuestionContext),
                                refreshFrame: true
                            )
                        }
                    } else {
                        quickChip("看看这页试卷有什么问题", icon: "doc.text.magnifyingglass", tint: XiaoyaStudioPalette.forestAccent) {
                            triggerQuickPrompt(
                                "请看看当前画面里的试卷，整体情况怎么样、有没有明显做错或需要注意的地方？",
                                scenario: .freeDesk,
                                refreshFrame: false
                            )
                        }
                        quickChip("这页写了多少？", icon: "checklist", tint: XiaoyaStudioPalette.forestDeep) {
                            triggerQuickPrompt(
                                "帮我看看这张卷子哪些题已经写了、哪些还空着？",
                                scenario: .freeDesk,
                                refreshFrame: false
                            )
                        }
                        quickChip("看我新写的步骤", icon: "camera.viewfinder", tint: XiaoyaStudioPalette.warmAmber, disabled: !isLiveCameraAvailable) {
                            triggerQuickPrompt(
                                "我刚在纸上写了新内容，帮我看看写得怎么样？",
                                scenario: .freeDesk,
                                refreshFrame: true
                            )
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            HStack(spacing: 8) {
                if isHoldingPTT || companion.isHardwarePTTHeld || voice.isListening {
                    listeningVoiceBar
                } else if voice.isTranscribing {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在识别语音（家庭语音模型）…")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        Spacer()
                        Button {
                            voice.cancelListening()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .buttonStyle(XiaoyaStudioChipButtonStyle(accent: XiaoyaStudioPalette.inkSecondary, isSelected: false))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(XiaoyaStudioPalette.cardSoftSurface, in: Capsule())
                    .overlay(Capsule().stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1))
                } else {
                    TextField(
                        inputPlaceholder,
                        text: $draftInput
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(XiaoyaStudioPalette.cardSoftSurface, in: Capsule())
                    .overlay(Capsule().stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1))
                    .onSubmit {
                        submitDraft()
                    }
                    .disabled(companion.isStreaming)

                    if companion.isStreaming {
                        Button {
                            companion.stopStreaming()
                            onStatusMessage("已停止生成")
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.coralRed, compact: true))
                        .help("停止生成")
                    } else {
                        Button {
                            submitDraft()
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(XiaoyaStudioPrimaryButtonStyle(accent: XiaoyaStudioPalette.forestAccent, compact: true))
                        .disabled(draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && companion.activeAnchor == nil && companion.activeQuestionContext == nil)
                        .help("发送提问 (回车)")
                    }
                }

                micPTTButton
            }
            .padding(.horizontal, 14)
            .animation(XiaoyaStudioMotion.micro, value: isHoldingPTT)
            .animation(XiaoyaStudioMotion.micro, value: companion.isHardwarePTTHeld)
            .animation(XiaoyaStudioMotion.micro, value: voice.isListening)
        }
        .padding(.vertical, 11)
        .background(XiaoyaStudioPalette.cardSurface)
    }

    private var micPTTButton: some View {
        let active = isHoldingPTT || companion.isHardwarePTTHeld || voice.isListening
        let canceling = active && isCancelingPTT
        let pillWidth: CGFloat = 88
        let pillHeight: CGFloat = 34
        let ringScale = (active && !canceling) ? CGFloat(1.0 + voice.audioLevel * 0.12) : 1.0

        let fillColor: Color = {
            if canceling { return XiaoyaStudioPalette.inkSecondary.opacity(0.85) }
            if active { return XiaoyaStudioPalette.coralRed }
            return XiaoyaStudioPalette.forestLight
        }()
        let borderColor: Color = {
            if canceling { return XiaoyaStudioPalette.inkSecondary }
            if active { return XiaoyaStudioPalette.coralRed }
            return XiaoyaStudioPalette.sageBorder
        }()
        let labelText: String = {
            if canceling { return "松手取消" }
            if active { return "松开发送" }
            return "按住说话"
        }()
        let iconName: String = {
            if canceling { return "xmark" }
            if active { return "waveform" }
            return "mic.fill"
        }()

        return ZStack {
            if active && !canceling {
                Capsule()
                    .fill(XiaoyaStudioPalette.coralRed.opacity(0.22))
                    .frame(width: pillWidth, height: pillHeight)
                    .scaleEffect(x: ringScale, y: ringScale)
                    .animation(.easeOut(duration: 0.08), value: voice.audioLevel)
            }
            HStack(spacing: 5) {
                Image(systemName: iconName)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(labelText)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Color.white : XiaoyaStudioPalette.forestDeep)
            .frame(width: pillWidth, height: pillHeight)
            .background(fillColor, in: Capsule())
            .overlay(Capsule().stroke(borderColor, lineWidth: 1))
        }
        .contentShape(Capsule())
        .xiaoyaStudioPointerHover()
        .opacity((companion.isStreaming || voice.isTranscribing) ? 0.45 : 1)
        .allowsHitTesting(!companion.isStreaming && !voice.isTranscribing && !companion.isHardwarePTTHeld)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    if !isHoldingPTT {
                        isHoldingPTT = true
                        isCancelingPTT = false
                        pttPressStartedAt = Date()
                        startVoiceCapture()
                    } else {
                        let activeHitRect = CGRect(x: -18, y: -24, width: pillWidth + 36, height: pillHeight + 48)
                        let outside = !activeHitRect.contains(value.location)
                        if isCancelingPTT != outside {
                            isCancelingPTT = outside
                        }
                    }
                }
                .onEnded { _ in
                    let canceled = isCancelingPTT
                    let held = pttPressStartedAt.map { Date().timeIntervalSince($0) } ?? 0
                    isHoldingPTT = false
                    isCancelingPTT = false
                    pttPressStartedAt = nil

                    if canceled {
                        voice.cancelListening()
                        onStatusMessage("已取消语音提问")
                    } else if voice.isListening {
                        let committed = voice.stopListeningAndCommit()
                        if !committed {
                            onStatusMessage("说话时间太短，请按住「按住说话」讲话、松开即可发送")
                        }
                    } else {
                        voice.cancelListening()
                        if held < 0.25 && voice.voiceErrorMessage == nil {
                            onStatusMessage("请按住「按住说话」讲话，松开即可发送")
                        }
                    }
                }
        )
        .help("按住说话，松开自动发送（移出按钮松手可取消）")
    }

    private var listeningVoiceBar: some View {
        let canceling = isCancelingPTT
        return HStack(spacing: 10) {
            if canceling {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(XiaoyaStudioPalette.coralRed)
            } else {
                voiceWaveformBars
            }

            Text(canceling ? "松开手指，取消本次语音" : "正在聆听，松开发送…")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(canceling ? XiaoyaStudioPalette.coralRed : XiaoyaStudioPalette.inkPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !canceling {
                Text("移出取消")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            (canceling ? XiaoyaStudioPalette.coralRed.opacity(0.10) : XiaoyaStudioPalette.forestLight.opacity(0.65)),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(
                canceling ? XiaoyaStudioPalette.coralRed.opacity(0.55) : XiaoyaStudioPalette.forestAccent.opacity(0.55),
                lineWidth: 1.4
            )
        )
    }

    private var voiceWaveformBars: some View {
        let level = max(0.12, voice.audioLevel)
        let weights: [Double] = [0.55, 0.9, 1.0, 0.85, 0.5]
        return HStack(spacing: 2.5) {
            ForEach(0..<weights.count, id: \.self) { i in
                Capsule()
                    .fill(XiaoyaStudioPalette.coralRed)
                    .frame(width: 3, height: CGFloat(6 + 14 * level * weights[i]))
            }
        }
        .frame(height: 22)
        .animation(.easeOut(duration: 0.08), value: voice.audioLevel)
    }

    private func startVoiceCapture() {
        onStatusMessage("小芽正在听你说话（已暂停朗读防回声）…")
        voice.startListening { transcript in
            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let stageImg = freshFrameProvider()
            companion.sendQuestion(
                text: trimmed,
                scenario: nil,
                freshImageForCheck: nil,
                fallbackStageImage: stageImg,
                isLiveCameraSource: isLiveStageActive,
                apiKey: apiKeyProvider(),
                onUsage: onUsage,
                onStatusMessage: onStatusMessage
            )
        }
    }

    private var inputPlaceholder: String {
        if let ctx = companion.activeQuestionContext {
            return "说说你对\(ctx.displayNumber)的想法，按回车发送…"
        }
        if companion.activeAnchor != nil {
            return "直接问红框里的内容，或点上方「怎么下手思考」进入引导…"
        }
        return "直接问桌面或试卷上的任何问题，按回车发送…"
    }

    private func quickChip(
        _ title: String,
        icon: String,
        tint: Color,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
        }
        .buttonStyle(XiaoyaStudioChipButtonStyle(accent: tint, isSelected: false))
        .disabled(disabled || companion.isStreaming)
    }

    private func triggerQuickPrompt(_ prompt: String, scenario: ExamCompanionScenario, refreshFrame: Bool) {
        let frameToUse = refreshFrame ? liveCameraFrameProvider() : freshFrameProvider()
        if refreshFrame && frameToUse == nil {
            onStatusMessage("当前未获取到实时摄像头画面，无法追帧检查新笔迹。")
            return
        }
        companion.sendQuestion(
            text: prompt,
            scenario: scenario,
            freshImageForCheck: refreshFrame ? frameToUse : nil,
            fallbackStageImage: refreshFrame ? nil : frameToUse,
            isLiveCameraSource: refreshFrame ? true : isLiveStageActive,
            apiKey: apiKeyProvider(),
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }

    private func submitDraft() {
        let text = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || companion.activeAnchor != nil || companion.activeQuestionContext != nil else { return }
        draftInput = ""
        let stageImg = freshFrameProvider()
        // When `scenario` is `nil`, controller automatically picks `.questionTutor` if a question is bound, or `.freeDesk` otherwise!
        companion.sendQuestion(
            text: text,
            scenario: nil,
            freshImageForCheck: nil,
            fallbackStageImage: stageImg,
            isLiveCameraSource: isLiveStageActive,
            apiKey: apiKeyProvider(),
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }
}
