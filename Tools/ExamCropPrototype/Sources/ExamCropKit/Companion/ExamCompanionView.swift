import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Companion Tutor Controller

@MainActor
public final class ExamCompanionController: ObservableObject {
    @Published public var activeAnchor: ExamCompanionVisualAnchor?
    @Published public var turns: [ExamCompanionTurn] = []
    @Published public var isStreaming: Bool = false
    @Published public var config: ExamCompanionConfig = ExamCompanionConfig.load()
    @Published public var errorMessage: String?

    private let transport: ExamCompanionTransport
    private var streamTask: Task<Void, Never>?

    public init(transport: ExamCompanionTransport = ArkDirectCompanionTransport()) {
        self.transport = transport
    }

    public var isVisionModelConfigured: Bool {
        !config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func saveConfig() {
        config.save()
    }

    public func lockRegion(
        normalizedRect: CGRect,
        fullImage: CGImage,
        sourceDescription: String,
        pointerPoint: CGPoint? = nil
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
        // Starting a brand-new region resets the prior question thread unless user explicitly refreshes same box
        if activeAnchor?.normalizedRect != anchor.normalizedRect {
            stopStreaming()
            turns.removeAll()
        }
        activeAnchor = anchor
        errorMessage = nil
        return true
    }

    public func clearAnchor() {
        stopStreaming()
        activeAnchor = nil
        errorMessage = nil
    }

    public func resetSession() {
        stopStreaming()
        turns.removeAll()
        activeAnchor = nil
        errorMessage = nil
    }

    public func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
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

    /// Sends a Socratic question (optionally capturing a fresh frame of the EXACT same red box for handwriting review).
    public func sendQuestion(
        text: String,
        stage: ExamSocraticStage,
        freshImageForCheck: CGImage? = nil,
        apiKey: String,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || activeAnchor != nil else { return }

        stopStreaming()
        errorMessage = nil

        var packetForTurn: ExamCompanionVisualPacket?
        var isFreshCheck = false

        if let freshImageForCheck, let existing = activeAnchor {
            // Re-package the fresh frame using the EXACT SAME normalized red box!
            if let freshPacket = ExamVisualPromptPackager.package(
                fullImage: freshImageForCheck,
                normalizedRect: existing.normalizedRect,
                pointerPoint: existing.pointerPoint
            ) {
                let updatedAnchor = ExamCompanionVisualAnchor(
                    normalizedRect: existing.normalizedRect,
                    pointerPoint: existing.pointerPoint,
                    sourceDescription: existing.sourceDescription,
                    fullImage: freshImageForCheck,
                    packaged: freshPacket
                )
                activeAnchor = updatedAnchor
                packetForTurn = freshPacket
                isFreshCheck = true
            }
        } else if let anchor = activeAnchor {
            // Attach initial dual-image packet if no turn has sent this anchor yet
            let hasSentVisual = turns.contains(where: { $0.visualPacket != nil })
            if !hasSentVisual {
                packetForTurn = anchor.packaged
            }
        }

        let userText = trimmed.isEmpty ? "这道题我该怎么下手思考呢？" : trimmed
        let childTurn = ExamCompanionTurn(
            role: .child,
            text: userText,
            stage: stage,
            isFreshHandwritingCheck: isFreshCheck,
            visualPacket: packetForTurn
        )
        turns.append(childTurn)

        let historySnapshot = turns
        let tutorTurnId = UUID()
        turns.append(ExamCompanionTurn(
            id: tutorTurnId,
            role: .tutor,
            text: "",
            stage: stage,
            isStreaming: true
        ))
        isStreaming = true
        onStatusMessage(isFreshCheck ? "小芽正在看你刚写的新步骤…" : "小芽正在看题思考引导思路…")

        let currentConfig = config
        let currentTransport = transport

        streamTask = Task { [weak self] in
            do {
                let stream = currentTransport.streamReply(
                    turns: historySnapshot,
                    requestedStage: stage,
                    apiKey: apiKey,
                    config: currentConfig
                )
                for try await event in stream {
                    if Task.isCancelled { break }
                    await MainActor.run { [weak self] in
                        guard let self, let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }) else { return }
                        switch event {
                        case .delta(let chunk):
                            self.turns[idx].text += chunk
                        case .usage(let usage):
                            onUsage(usage)
                        case .finished:
                            self.turns[idx].text = ExamVolcMarkClient.prettifyMathText(self.turns[idx].text)
                            self.turns[idx].isStreaming = false
                            self.isStreaming = false
                            onStatusMessage("小芽伴读已回复")
                        }
                    }
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    if let idx = self.turns.firstIndex(where: { $0.id == tutorTurnId }), self.turns[idx].isStreaming {
                        self.turns[idx].text = ExamVolcMarkClient.prettifyMathText(self.turns[idx].text)
                        self.turns[idx].isStreaming = false
                    }
                    self.isStreaming = false
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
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
    let isLiveCameraAvailable: Bool
    let isAPIKeyReady: Bool
    let apiKeyProvider: () -> String
    let freshFrameProvider: () -> CGImage?
    let onOpenConfig: () -> Void
    let onUsage: (ExamCompanionUsage) -> Void
    let onStatusMessage: (String) -> Void

    @State private var draftInput: String = ""

    public init(
        companion: ExamCompanionController,
        isLiveCameraAvailable: Bool,
        isAPIKeyReady: Bool,
        apiKeyProvider: @escaping () -> String,
        freshFrameProvider: @escaping () -> CGImage?,
        onOpenConfig: @escaping () -> Void,
        onUsage: @escaping (ExamCompanionUsage) -> Void,
        onStatusMessage: @escaping (String) -> Void
    ) {
        self.companion = companion
        self.isLiveCameraAvailable = isLiveCameraAvailable
        self.isAPIKeyReady = isAPIKeyReady
        self.apiKeyProvider = apiKeyProvider
        self.freshFrameProvider = freshFrameProvider
        self.onOpenConfig = onOpenConfig
        self.onUsage = onUsage
        self.onStatusMessage = onStatusMessage
    }

    public var body: some View {
        VStack(spacing: 0) {
            companionSubHeader
            Divider()

            if let anchor = companion.activeAnchor {
                lockedAnchorStrip(anchor)
                Divider()
            }

            if !isAPIKeyReady || !companion.isVisionModelConfigured {
                missingModelBanner
                Divider()
            }

            if companion.turns.isEmpty {
                emptyCompanionGuide
            } else {
                chatScrollArea
            }

            if let err = companion.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("关闭") {
                        companion.errorMessage = nil
                    }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.08))
            }

            Divider()
            quickChipsAndInputBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Sub-Header

    private var companionSubHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundStyle(.indigo)
                Text("启发式苏格拉底伴读")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.indigo.opacity(0.10), in: Capsule())

            Spacer()

            if companion.activeAnchor != nil {
                Button {
                    if companion.copyAnchorImageToClipboard() {
                        onStatusMessage("已复制带红框高清图，可直接 ⌘V 粘贴到豆包等外部应用")
                    }
                } label: {
                    Label("复制红框图", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("复制带红框标注的高清整页图到剪贴板")
            }

            if !companion.turns.isEmpty || companion.activeAnchor != nil {
                Button {
                    companion.resetSession()
                    onStatusMessage("已清空本轮伴读对话，请在左侧重新框选题目")
                } label: {
                    Label("开启新题", systemImage: "plus.bubble")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.02))
    }

    // MARK: - Locked Visual Anchor Strip

    private func lockedAnchorStrip(_ anchor: ExamCompanionVisualAnchor) -> some View {
        HStack(spacing: 10) {
            Image(decorative: anchor.packaged.closeupPreview, scale: 1.0)
                .resizable()
                .scaledToFit()
                .frame(width: 84, height: 54)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.red.opacity(0.65), lineWidth: 1.4)
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("已锁定桌面区域")
                        .font(.caption.weight(.bold))
                    Text(anchor.sourceDescription)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("发问时自动发送「整页红框上下文 + 局部高清特写」，不直接剧透答案。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.035))
    }

    private var missingModelBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(.orange)
            Text(!isAPIKeyReady ? "请先配置 API Key 和「伴读视觉模型 ID」以开启流式伴读问答。" : "尚未填写「伴读视觉模型 ID」（不影响复制红框图粘贴到外部应用）。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("去配置") {
                onOpenConfig()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.08))
    }

    // MARK: - Chat Stream

    private var chatScrollArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(companion.turns) { turn in
                        turnBubble(turn)
                            .id(turn.id)
                    }
                }
                .padding(14)
            }
            .onChange(of: companion.turns.count) { _, _ in
                if let last = companion.turns.last {
                    withAnimation(.easeOut(duration: 0.18)) {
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
            if isChild { Spacer(minLength: 36) }

            VStack(alignment: isChild ? .trailing : .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if !isChild {
                        Label("小芽老师", systemImage: "sparkles")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.indigo)
                        Text(turn.stage.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    } else if turn.isFreshHandwritingCheck {
                        Label("已抓最新纸笔画面", systemImage: "camera.viewfinder")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }
                }

                if let pkt = turn.visualPacket, isChild {
                    Image(decorative: pkt.closeupPreview, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 160, maxHeight: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                        )
                }

                Group {
                    if turn.text.isEmpty && turn.isStreaming {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("正在看图思考引导问题…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(turn.text + (turn.isStreaming ? " ▌" : ""))
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    isChild ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isChild ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 1)
                )
            }

            if !isChild { Spacer(minLength: 24) }
        }
    }

    // MARK: - Empty Guide

    private var emptyCompanionGuide: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.point.up.left.and.text")
                .font(.system(size: 36))
                .foregroundStyle(.indigo.opacity(0.75))

            Text("圈选桌面题目，开启启发式伴读")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                stepRow("1", "在左侧实时画面或原图上拖拽红框（支持矩形或自由圈画）选中不会的题")
                stepRow("2", "点「这道题怎么下手」或输入问题，小芽会分步启发引导、绝不直接泄答案")
                stepRow("3", "在纸上写出你的思考后，点「看我新写的步骤」，自动抓拍同一红框最新笔迹点评对错")
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(14)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))

            if companion.activeAnchor != nil {
                Button {
                    triggerQuickPrompt("这道题我不知道怎么下手，可以帮我先拆一下条件吗？", stage: .understand, refreshFrame: false)
                } label: {
                    Label("开始引导这道题", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func stepRow(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(n)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.indigo, in: Circle())
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Quick Chips & Input Bar

    private var quickChipsAndInputBar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    quickChip("这道题怎么下手？", icon: "lightbulb", tint: .indigo) {
                        triggerQuickPrompt("这道题我该怎么下手思考？", stage: .understand, refreshFrame: false)
                    }
                    quickChip("再提示我一小步", icon: "arrow.turn.down.right", tint: .blue) {
                        triggerQuickPrompt("我还是有点卡壳，请再给我一小步提示。", stage: .hint, refreshFrame: false)
                    }
                    quickChip("看我新写的步骤", icon: "camera.viewfinder", tint: .teal, disabled: !isLiveCameraAvailable || companion.activeAnchor == nil) {
                        triggerQuickPrompt("我在纸上刚写下了新步骤，帮我看看对不对、下一步怎么想？", stage: .checkWork, refreshFrame: true)
                    }
                    quickChip("这个字/词什么意思？", icon: "character.book.closed", tint: .orange) {
                        triggerQuickPrompt("红框里这个字词或表达是什么意思？请结合上下文启发我理解。", stage: .understand, refreshFrame: false)
                    }
                }
                .padding(.horizontal, 12)
            }

            HStack(spacing: 8) {
                TextField(
                    companion.activeAnchor == nil ? "先在左侧红框选中题目，或直接输入问题…" : "说说你的想法或算式，按回车发送…",
                    text: $draftInput
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitDraft()
                }
                .disabled(companion.isStreaming)

                if companion.isStreaming {
                    Button {
                        companion.stopStreaming()
                        onStatusMessage("已停止生成")
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .controlSize(.regular)
                } else {
                    Button {
                        submitDraft()
                    } label: {
                        Label("发送", systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && companion.activeAnchor == nil)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 9)
        .background(.bar)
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
                    .font(.caption2)
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(tint.opacity(disabled ? 0.04 : 0.11), in: Capsule())
            .foregroundStyle(disabled ? Color.secondary.opacity(0.5) : tint)
        }
        .buttonStyle(.plain)
        .disabled(disabled || companion.isStreaming)
    }

    private func triggerQuickPrompt(_ prompt: String, stage: ExamSocraticStage, refreshFrame: Bool) {
        let freshImg: CGImage? = refreshFrame ? freshFrameProvider() : nil
        if refreshFrame && freshImg == nil {
            onStatusMessage("当前未获取到实时摄像头画面，无法追帧检查新笔迹。")
            return
        }
        companion.sendQuestion(
            text: prompt,
            stage: stage,
            freshImageForCheck: freshImg,
            apiKey: apiKeyProvider(),
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }

    private func submitDraft() {
        let text = draftInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || companion.activeAnchor != nil else { return }
        draftInput = ""
        let stage: ExamSocraticStage = companion.turns.isEmpty ? .understand : .hint
        companion.sendQuestion(
            text: text,
            stage: stage,
            freshImageForCheck: nil,
            apiKey: apiKeyProvider(),
            onUsage: onUsage,
            onStatusMessage: onStatusMessage
        )
    }
}
