import AVFoundation
import os
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Staged Homework Draft Item

struct HomeworkDraftItem: Identifiable, Equatable {
    enum Source: Equatable {
        case voice
        case manual
    }

    static let primarySubjects = ["数学", "语文", "英语", "其他"]

    let id: String
    var subject: String
    var title: String
    var estimatedMinutes: Int
    var planKind: PlatformHomeworkPlanKind
    var weeklyCount: Int
    let source: Source

    init(
        id: String = UUID().uuidString,
        subject: String,
        title: String,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        planKind: PlatformHomeworkPlanKind = .once,
        weeklyCount: Int = 2,
        source: Source
    ) {
        self.id = id
        self.subject = HomeworkSubjectGroup.group(for: subject).rawValue
        self.title = title
        self.estimatedMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(estimatedMinutes)
        self.planKind = planKind
        self.weeklyCount = min(3, max(1, weeklyCount))
        self.source = source
    }
}

// MARK: - Thread-Safe Wrapper for XiaoyaCore VoiceWordPauseSegmenter (Homework Pause Cadence)

private final class LiveHomeworkSegmenterBox: @unchecked Sendable {
    private let lock: OSAllocatedUnfairLock<VoiceWordPauseSegmenter>

    init(sampleRate: Double) {
        // Tuned for children dictating homework items one by one:
        // ~1.35s pause cuts one homework item cleanly without splitting brief mid-sentence hesitations.
        let config = VoiceWordPauseSegmenter.Configuration(
            preRollSeconds: 0.25,
            pauseCutSeconds: 1.35,
            minSpeechSeconds: 0.30,
            softRolloverSeconds: 9.5,
            hardRolloverSeconds: 14.0,
            trailingSilenceKeepSeconds: 0.16,
            idleTimeoutFirstWord: 20.0,
            idleTimeoutSubsequent: 18.0
        )
        self.lock = OSAllocatedUnfairLock(
            initialState: VoiceWordPauseSegmenter(sampleRate: sampleRate, config: config)
        )
    }

    func ingest(pointer: UnsafePointer<Float>, count: Int) -> VoiceWordSegmenterTick {
        let samples = Array(UnsafeBufferPointer(start: pointer, count: count))
        return lock.withLock { segmenter in
            segmenter.ingest(samples: samples)
        }
    }

    func flushFinalIfNeeded() -> VoiceWordSegment? {
        lock.withLock { segmenter in
            segmenter.flushFinalIfNeeded()
        }
    }
}

// MARK: - Continuous Pause-Per-Item Voice Homework Draft Controller

@MainActor
final class HomeworkVoiceDraftController: ObservableObject {
    @Published var drafts: [HomeworkDraftItem] = []
    @Published var preferredSubject: String = "数学"
    @Published var preferredMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes
    @Published var preferredPlanKind: PlatformHomeworkPlanKind = .once
    @Published var preferredWeeklyCount: Int = 2
    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var audioLevel: Double = 0
    @Published private(set) var pauseProgress: Double = 0
    @Published private(set) var inFlightCount: Int = 0
    @Published private(set) var statusHint: String = "点一下麦克风，说完一条停顿片刻自动记下，接着说下一条"
    @Published var errorMessage: String?

    private var audioEngine: AVAudioEngine?
    private var segmenter: LiveHomeworkSegmenterBox?
    private var audioLockToken: UUID?
    private var loopId = UUID()
    private var isDismissed = false
    private var isRequestingPermission = false
    private var permissionRequestToken = UUID()
    private var pipelineEpoch: Int = 0
    private var nextSequenceId: Int = 1
    private var nextDeliverySequenceId: Int = 1
    private var pendingSegments: [(seq: Int, segment: VoiceWordSegment)] = []
    private var activeTasks: [Int: Task<Void, Never>] = [:]
    private var completedResults: [Int: (subject: String, title: String, estimatedMinutes: Int)?] = [:]
    private var smoothedAudioLevel: Double = 0
    private var lastMeterPublishAt: TimeInterval = 0

    func toggleVoiceListening() {
        if isListening {
            stopListening(flushFinal: true)
        } else {
            startListening()
        }
    }

    func startListening() {
        guard !isListening, !isDismissed, !isRequestingPermission else { return }
        errorMessage = nil

        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            beginAudioEngineCapture()
        case .notDetermined:
            isRequestingPermission = true
            let token = UUID()
            permissionRequestToken = token
            statusHint = "正在请求麦克风权限…"
            Self.requestMicrophoneAccessNonisolated { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRequestingPermission = false
                    guard !self.isDismissed, self.permissionRequestToken == token else { return }
                    if granted {
                        self.beginAudioEngineCapture()
                    } else {
                        self.statusHint = "麦克风未授权，可在系统设置开启或直接在下方键盘输入"
                        self.errorMessage = "请在系统设置「隐私与安全性 → 麦克风」中允许小芽访问麦克风。"
                    }
                }
            }
        case .denied, .restricted:
            statusHint = "麦克风未授权，可在系统设置开启或直接在下方键盘输入"
            errorMessage = "请在系统设置「隐私与安全性 → 麦克风」中允许小芽访问麦克风。"
        @unknown default:
            errorMessage = "当前无法访问麦克风，请直接使用下方键盘录入。"
        }
    }

    func stopListening(flushFinal: Bool) {
        let activeSegmenter = segmenter
        teardownAudioEngineOnly()
        let finalSegment = flushFinal ? activeSegmenter?.flushFinalIfNeeded() : nil
        releaseAudioLock()
        isListening = false
        isSpeaking = false
        smoothedAudioLevel = 0
        lastMeterPublishAt = 0
        audioLevel = 0
        pauseProgress = 0
        loopId = UUID()

        if let finalSegment {
            statusHint = "正在整理最后一条语音…"
            enqueueSegment(finalSegment)
        } else if inFlightCount == 0 {
            statusHint = drafts.isEmpty
                ? "点一下麦克风，说完一条停顿片刻自动记下，接着说下一条"
                : "已暂停收音，可核对修改或继续点麦克风补录"
        }
    }

    func cleanupOnDismiss() {
        isDismissed = true
        isRequestingPermission = false
        permissionRequestToken = UUID()
        stopListening(flushFinal: false)
        pipelineEpoch &+= 1
        for task in activeTasks.values {
            task.cancel()
        }
        activeTasks.removeAll()
        pendingSegments.removeAll()
        completedResults.removeAll()
        inFlightCount = 0
    }

    func addManualDraft(
        subject: String,
        rawTitle: String,
        estimatedMinutes: Int,
        planKind: PlatformHomeworkPlanKind = .once,
        weeklyCount: Int = 2
    ) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let safeTitle = String(trimmed.unicodeScalars.prefix(120))
        let canonicalSubject = HomeworkSubjectGroup.group(for: subject).rawValue
        let clampedWeekly = min(3, max(1, weeklyCount))
        drafts.append(
            HomeworkDraftItem(
                subject: canonicalSubject,
                title: safeTitle,
                estimatedMinutes: estimatedMinutes,
                planKind: planKind,
                weeklyCount: clampedWeekly,
                source: .manual
            )
        )
        preferredSubject = canonicalSubject
        preferredMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(estimatedMinutes)
        preferredPlanKind = planKind
        preferredWeeklyCount = clampedWeekly
        errorMessage = nil
    }

    func updateDraftSubject(id: String, subject: String) {
        guard let idx = drafts.firstIndex(where: { $0.id == id }) else { return }
        let canonicalSubject = HomeworkSubjectGroup.group(for: subject).rawValue
        drafts[idx].subject = canonicalSubject
        preferredSubject = canonicalSubject
    }

    func updateDraftMinutes(id: String, minutes: Int) {
        guard let idx = drafts.firstIndex(where: { $0.id == id }) else { return }
        let clamped = PlatformHomeworkTask.clampedEstimatedMinutes(minutes)
        drafts[idx].estimatedMinutes = clamped
        preferredMinutes = clamped
    }

    func updateDraftPlanKind(id: String, planKind: PlatformHomeworkPlanKind) {
        guard let idx = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[idx].planKind = planKind
    }

    func updateDraftWeeklyCount(id: String, count: Int) {
        guard let idx = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[idx].weeklyCount = min(3, max(1, count))
    }

    func updateDraftTitle(id: String, title: String) {
        guard let idx = drafts.firstIndex(where: { $0.id == id }) else { return }
        drafts[idx].title = String(title.unicodeScalars.prefix(120))
    }

    func removeDraft(id: String) {
        drafts.removeAll { $0.id == id }
    }

    func removeDrafts(ids: Set<String>) {
        drafts.removeAll { ids.contains($0.id) }
    }

    // MARK: - AVAudioEngine Capture (Strictly Nonisolated Tap per AGENTS.md §6.5)

    private func beginAudioEngineCapture() {
        guard !isDismissed else { return }
        guard let token = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .homework) else {
            errorMessage = "麦克风正被大饼或其他语音功能使用，请稍后再试。"
            statusHint = "麦克风忙碌中，可稍等片刻或直接键盘输入"
            return
        }
        audioLockToken = token
        XiaoyaVoicePlayer.shared.stop()

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate >= 8_000 else {
            releaseAudioLock()
            errorMessage = "未检测到可用的麦克风输入设备。"
            statusHint = "未检测到麦克风，请直接在下方键盘输入"
            return
        }

        let sessionLoopId = UUID()
        self.loopId = sessionLoopId
        let box = LiveHomeworkSegmenterBox(sampleRate: format.sampleRate)
        self.segmenter = box
        self.audioEngine = engine
        self.isListening = true
        self.isSpeaking = false
        self.smoothedAudioLevel = 0
        self.lastMeterPublishAt = 0
        self.audioLevel = 0
        self.pauseProgress = 0
        self.statusHint = drafts.isEmpty
            ? "正在听你说话… 说一条作业，停顿一下就会自动记下"
            : "继续说下一条作业，停顿一下自动记下…"

        Self.installHomeworkPCMStreamTap(
            on: inputNode,
            format: format,
            segmenter: box,
            onTick: { [weak self] tick in
                Task { @MainActor [weak self] in
                    guard let self, self.isListening, self.loopId == sessionLoopId else { return }
                    let nextLevel = self.smoothedAudioLevel * 0.45 + tick.level * 0.55
                    self.smoothedAudioLevel = nextLevel
                    let clampedLevel = nextLevel < 0.005 ? 0 : nextLevel
                    let nextPause = tick.emittedSegment != nil ? 0 : tick.pauseProgress

                    let now = ProcessInfo.processInfo.systemUptime
                    let levelDelta = abs(clampedLevel - self.audioLevel)
                    let pauseDelta = abs(nextPause - self.pauseProgress)
                    let hasSignificantChange = levelDelta > 0.015
                        || pauseDelta > 0.015
                        || (clampedLevel == 0 && self.audioLevel != 0)
                        || (nextPause == 0 && self.pauseProgress != 0)
                    if hasSignificantChange && (now - self.lastMeterPublishAt >= 0.05 || clampedLevel == 0 || nextPause == 0) {
                        self.lastMeterPublishAt = now
                        if self.audioLevel != clampedLevel {
                            self.audioLevel = clampedLevel
                        }
                        if self.pauseProgress != nextPause {
                            self.pauseProgress = nextPause
                        }
                    }

                    if self.isSpeaking != tick.isSpeaking {
                        self.isSpeaking = tick.isSpeaking
                        if tick.isSpeaking {
                            self.statusHint = "听到了！说完这一条稍微停顿一下…"
                        }
                    } else if tick.pauseProgress > 0.22 {
                        let pausingHint = "正在停顿切条，马上记下这一条…"
                        if self.statusHint != pausingHint {
                            self.statusHint = pausingHint
                        }
                    }

                    if let segment = tick.emittedSegment {
                        if self.pauseProgress != 0 {
                            self.pauseProgress = 0
                        }
                        self.statusHint = "已听到一条！可继续说下一条，或点停止…"
                        self.enqueueSegment(segment)
                    }

                    if tick.didIdleTimeout {
                        self.stopListening(flushFinal: false)
                        self.statusHint = "好一会儿没说话，已自动暂停，点麦克风可继续"
                    }
                }
            }
        )

        do {
            engine.prepare()
            try engine.start()
        } catch {
            teardownAudioEngineOnly()
            releaseAudioLock()
            isListening = false
            errorMessage = "无法开启麦克风：\(error.localizedDescription)"
            statusHint = "暂时无法开启麦克风，请直接在下方键盘输入"
        }
    }

    private nonisolated static func requestMicrophoneAccessNonisolated(
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            completion(granted)
        }
    }

    private nonisolated static func installHomeworkPCMStreamTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        segmenter: LiveHomeworkSegmenterBox,
        onTick: @escaping @Sendable (VoiceWordSegmenterTick) -> Void
    ) {
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            guard let ch0 = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let tick = segmenter.ingest(pointer: ch0, count: count)
            onTick(tick)
        }
    }

    private func teardownAudioEngineOnly() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning {
                engine.stop()
            }
        }
        audioEngine = nil
        segmenter = nil
    }

    private func releaseAudioLock() {
        if let token = audioLockToken {
            audioLockToken = nil
            XiaoyaAudioCaptureCoordinator.shared.release(token: token)
        }
    }

    // MARK: - Ordered OS-Unified ASR Pipeline (Reuses XiaoyaAIWAVEncoder + XiaoyaOSKernel.transcribeSpeech)

    private func enqueueSegment(_ segment: VoiceWordSegment) {
        let seq = nextSequenceId
        nextSequenceId += 1
        pendingSegments.append((seq: seq, segment: segment))
        updateInFlightCount()
        pumpWorkers()
    }

    private func updateInFlightCount() {
        inFlightCount = activeTasks.count + pendingSegments.count
    }

    private func pumpWorkers() {
        let maxConcurrency = 2
        while activeTasks.count < maxConcurrency && !pendingSegments.isEmpty {
            let entry = pendingSegments.removeFirst()
            let epoch = pipelineEpoch
            let seq = entry.seq
            let segment = entry.segment
            let fallbackSubject = preferredSubject
            let fallbackMinutes = preferredMinutes

            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                let wavData = await Task.detached(priority: .userInitiated) {
                    XiaoyaAIWAVEncoder.encodeMono16BitWAV(
                        samples: segment.samples,
                        sourceSampleRate: segment.sampleRate,
                        targetSampleRate: 16_000
                    )
                }.value

                guard !Task.isCancelled, self.pipelineEpoch == epoch else { return }

                var parsed: (subject: String, title: String, estimatedMinutes: Int)? = nil
                if wavData.count > 4_000 {
                    do {
                        let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                        guard !Task.isCancelled, self.pipelineEpoch == epoch else { return }
                        let rawText = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !rawText.isEmpty {
                            parsed = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry(
                                rawText,
                                fallbackSubject: fallbackSubject,
                                defaultMinutes: fallbackMinutes
                            )
                        }
                    } catch is CancellationError {
                        return
                    } catch {
                        if self.pipelineEpoch == epoch {
                            self.errorMessage = "语音识别暂时不可用，可稍后再试或直接键盘输入。"
                        }
                    }
                }

                guard !Task.isCancelled, self.pipelineEpoch == epoch else { return }
                self.activeTasks.removeValue(forKey: seq)
                self.completedResults[seq] = parsed
                self.updateInFlightCount()
                self.pumpWorkers()
                self.flushOrderedResults()
            }
            activeTasks[seq] = task
        }
        updateInFlightCount()
    }

    private func flushOrderedResults() {
        while completedResults.keys.contains(nextDeliverySequenceId) {
            let delivered = completedResults.removeValue(forKey: nextDeliverySequenceId) ?? nil
            nextDeliverySequenceId += 1
            if let item = delivered {
                let normalized = HomeworkSubjectGroup.canonicalizeEntry(
                    subject: item.subject,
                    title: item.title
                )
                drafts.append(
                    HomeworkDraftItem(
                        subject: normalized.subject,
                        title: normalized.title,
                        estimatedMinutes: item.estimatedMinutes,
                        planKind: preferredPlanKind,
                        weeklyCount: preferredWeeklyCount,
                        source: .voice
                    )
                )
                preferredSubject = normalized.subject
                errorMessage = nil
                HomeworkBlockSoundPlayer.shared.play(.drop)
                if isListening {
                    statusHint = "已记下「\(normalized.title)（\(item.estimatedMinutes)分）」，请继续说下一条…"
                }
            }
        }
        if !isListening && inFlightCount == 0 && !drafts.isEmpty {
            statusHint = "已整理好 \(drafts.count) 块作业，核对无误后点「全部摞上去」"
        }
    }
}

// MARK: - Continuous Voice + Keyboard Homework Composer Sheet

struct NativeHomeworkComposer: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var homework: NativeHomeworkController
    @StateObject private var voice = HomeworkVoiceDraftController()

    @State private var manualTitle = ""
    @State private var saving = false
    @FocusState private var isManualInputFocused: Bool

    private let primaryAccent = Color(red: 0.13, green: 0.56, blue: 0.42)
    private let inkColor = Color(red: 0.16, green: 0.14, blue: 0.12)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerBar

            voiceContinuousCard

            stagedDraftsSection

            manualKeyboardBar

            if let err = voice.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(err)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.80, green: 0.22, blue: 0.18))
                .accessibilityAddTraits(.updatesFrequently)
            }

            footerActions
        }
        .padding(22)
        .frame(width: 580)
        .background(Color(red: 0.99, green: 0.98, blue: 0.96))
        .interactiveDismissDisabled(saving)
        .onDisappear {
            voice.cleanupOnDismiss()
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primaryAccent.opacity(0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(primaryAccent)
            }

            Text("记今日作业")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(inkColor)

            if totalReadyCount > 0 {
                Text("待摞 \(totalReadyCount) 块")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(primaryAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(primaryAccent.opacity(0.12), in: Capsule())
            }

            Spacer()

            Button {
                voice.cleanupOnDismiss()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(inkColor.opacity(0.62))
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .disabled(saving)
        }
    }

    // MARK: - Continuous Voice Recording Card

    private var voiceContinuousCard: some View {
        HStack(spacing: 14) {
            Button {
                voice.toggleVoiceListening()
            } label: {
                ZStack {
                    if voice.isListening {
                        Circle()
                            .stroke(primaryAccent.opacity(0.22), lineWidth: 3)
                            .frame(width: 54, height: 54)

                        if voice.pauseProgress > 0.05 {
                            Circle()
                                .trim(from: 0, to: CGFloat(voice.pauseProgress))
                                .stroke(
                                    Color(red: 0.88, green: 0.50, blue: 0.16),
                                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .frame(width: 54, height: 54)
                                .animation(.linear(duration: 0.08), value: voice.pauseProgress)
                        }
                    }

                    Circle()
                        .fill(
                            voice.isListening
                                ? Color(red: 0.84, green: 0.28, blue: 0.22)
                                : primaryAccent
                        )
                        .frame(width: 44, height: 44)
                        .shadow(
                            color: (voice.isListening
                                ? Color(red: 0.84, green: 0.28, blue: 0.22)
                                : primaryAccent).opacity(0.26),
                            radius: 6,
                            y: 2
                        )

                    Image(systemName: voice.isListening ? "stop.fill" : "mic.fill")
                        .font(.system(size: voice.isListening ? 16 : 19, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .disabled(saving)
            .help(voice.isListening ? "停止语音连录" : "开始连续语音记作业（停顿自动记下一条）")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(voice.isListening ? "语音连录中（说完一条停一下）" : "语音连录今日作业")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(inkColor)

                    if voice.inFlightCount > 0 {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.small)
                            Text("识别中 \(voice.inFlightCount)")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(primaryAccent)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(primaryAccent.opacity(0.11), in: Capsule())
                    }
                }

                Text(voice.statusHint)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.68))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if voice.isListening {
                liveWaveformBars(level: voice.audioLevel, isSpeaking: voice.isSpeaking)
                    .frame(width: 46, height: 32)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    voice.isListening
                        ? primaryAccent.opacity(0.08)
                        : Color(red: 0.95, green: 0.93, blue: 0.89)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    voice.isListening
                        ? primaryAccent.opacity(0.45)
                        : Color(red: 0.78, green: 0.72, blue: 0.64).opacity(0.45),
                    lineWidth: voice.isListening ? 1.5 : 1.0
                )
        )
    }

    private func liveWaveformBars(level: Double, isSpeaking: Bool) -> some View {
        let weights: [Double] = [0.45, 0.75, 1.0, 0.85, 0.60]
        return HStack(spacing: 3.5) {
            ForEach(Array(weights.enumerated()), id: \.offset) { idx, weight in
                let barHeight = max(6, min(28, CGFloat(6.0 + level * 26.0 * weight)))
                Capsule()
                    .fill(isSpeaking ? primaryAccent : primaryAccent.opacity(0.42))
                    .frame(width: 4.5, height: barHeight)
                    .animation(.easeOut(duration: 0.08), value: level)
                    .id(idx)
            }
        }
    }

    // MARK: - Staged Wooden Block Preview List

    private var stagedDraftsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("待摞上塔的作业积木")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.74))
                Spacer()
                if !voice.drafts.isEmpty {
                    Text("点学科可切换 · 点文字可直接改错字")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(inkColor.opacity(0.58))
                }
            }

            if voice.drafts.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "cube.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(red: 0.72, green: 0.62, blue: 0.50))
                    Text("对着麦克风一条条说作业（如「语文抄写词语两遍」→ 停顿 →「数学口算 20 题」），或在下方直接键盘输入。")
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(inkColor.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            Color(red: 0.76, green: 0.70, blue: 0.62).opacity(0.55),
                            style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        )
                )
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(voice.drafts) { item in
                            stagedDraftRow(item)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 220)
            }
        }
    }

    private func draftPlanLabel(for item: HomeworkDraftItem) -> String {
        switch item.planKind {
        case .once:
            return "仅今天"
        case .daily:
            return "每日"
        case .weekly:
            return "每周\(item.weeklyCount)次"
        }
    }

    private func stagedDraftRow(_ item: HomeworkDraftItem) -> some View {
        let palette = HomeworkSubjectStyle.woodPalette(for: item.subject)
        return HStack(spacing: 8) {
            Menu {
                ForEach(HomeworkDraftItem.primarySubjects, id: \.self) { subj in
                    Button(subj) {
                        voice.updateDraftSubject(id: item.id, subject: subj)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(palette.accentInk)
                        .frame(width: 7, height: 7)
                    Text(item.subject)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.titleInk)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.titleInk.opacity(0.65))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.68), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(saving)

            TextField(
                "作业内容",
                text: Binding(
                    get: {
                        voice.drafts.first(where: { $0.id == item.id })?.title ?? item.title
                    },
                    set: { newVal in
                        voice.updateDraftTitle(id: item.id, title: newVal)
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 16.5, weight: .bold, design: .rounded))
            .foregroundStyle(palette.titleInk)
            .disabled(saving)

            if item.source == .voice {
                Image(systemName: "waveform")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.titleInk.opacity(0.62))
                    .help("语音识别录入")
            }

            Menu {
                Button("仅今天") {
                    voice.updateDraftPlanKind(id: item.id, planKind: .once)
                }
                Button("每日（周五六休）") {
                    voice.updateDraftPlanKind(id: item.id, planKind: .daily)
                }
                Divider()
                ForEach([1, 2, 3], id: \.self) { count in
                    Button("每周 \(count) 次") {
                        voice.updateDraftPlanKind(id: item.id, planKind: .weekly)
                        voice.updateDraftWeeklyCount(id: item.id, count: count)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: item.planKind == .once ? "calendar" : "repeat")
                        .font(.system(size: 13, weight: .semibold))
                    Text(draftPlanLabel(for: item))
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(palette.titleInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(Color.white.opacity(0.68), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(saving)
            .help("切换重复计划（仅今天 / 每日 / 每周）")

            Menu {
                ForEach([10, 15, 20, 25, 30, 45, 60], id: \.self) { mins in
                    Button("\(mins) 分钟") {
                        voice.updateDraftMinutes(id: item.id, minutes: mins)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(item.estimatedMinutes)分")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(palette.titleInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(Color.white.opacity(0.68), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(saving)
            .help("调整预估专注时长")

            Button {
                voice.removeDraft(id: item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.titleInk.opacity(0.55))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .disabled(saving)
            .help("删除这一条")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            LinearGradient(
                colors: [palette.topLight, palette.topDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(palette.sideEdge.opacity(0.55), lineWidth: 1.1)
        )
    }

    // MARK: - Manual Keyboard Fallback Row

    private var manualKeyboardBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(HomeworkDraftItem.primarySubjects, id: \.self) { subj in
                    let selected = voice.preferredSubject == subj
                    let palette = HomeworkSubjectStyle.woodPalette(for: subj)
                    Button {
                        voice.preferredSubject = subj
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.accentInk)
                                .frame(width: 6.5, height: 6.5)
                            Text(subj)
                                .font(.system(size: 14, weight: selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(selected ? palette.accentInk : inkColor.opacity(0.78))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            selected ? palette.topDark : Color.black.opacity(0.045),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                selected ? palette.sideEdge.opacity(0.85) : Color.clear,
                                lineWidth: 1.2
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .disabled(saving)
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    planKindPillButton(title: "仅今天", kind: .once)
                    planKindPillButton(title: "每日(周五六休)", kind: .daily)
                    planKindPillButton(title: "每周", kind: .weekly)
                }
                .padding(3)
                .background(Color.black.opacity(0.055), in: Capsule())

                if voice.preferredPlanKind == .weekly {
                    HStack(spacing: 3) {
                        ForEach([1, 2, 3], id: \.self) { count in
                            let selected = voice.preferredWeeklyCount == count
                            Button {
                                voice.preferredWeeklyCount = count
                            } label: {
                                Text("\(count)次")
                                    .font(.system(size: 13.5, weight: selected ? .bold : .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(selected ? .white : inkColor.opacity(0.78))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        selected ? primaryAccent : Color.black.opacity(0.05),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .disabled(saving)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Spacer(minLength: 0)
            }
            .animation(.easeOut(duration: 0.16), value: voice.preferredPlanKind)

            HStack(spacing: 8) {
                TextField("也可以直接打字补一条（如：口算 20 题），回车加入…", text: $manualTitle)
                    .textFieldStyle(.plain)
                    .focused($isManualInputFocused)
                    .font(.system(size: 15.5, weight: .medium, design: .rounded))
                    .foregroundStyle(inkColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(
                                isManualInputFocused
                                    ? primaryAccent.opacity(0.55)
                                    : Color.black.opacity(0.12),
                                lineWidth: 1.2
                            )
                    )
                    .onSubmit {
                        stageManualInputIfNeeded()
                    }
                    .disabled(saving)

                Menu {
                    ForEach([10, 15, 20, 25, 30, 45, 60], id: \.self) { mins in
                        Button("预估 \(mins) 分钟") {
                            voice.preferredMinutes = mins
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("\(voice.preferredMinutes)分")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(inkColor.opacity(0.84))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(saving)
                .help("新作业默认预估时长")

                Button {
                    stageManualInputIfNeeded()
                } label: {
                    Text("加入列表")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(inkColor.opacity(trimmedManualTitle.isEmpty ? 0.55 : 0.85))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .disabled(trimmedManualTitle.isEmpty || saving)
            }
        }
    }

    // MARK: - Footer CTA (Single Solid Primary CTA per AGENTS.md §7.3)

    private var footerActions: some View {
        HStack(spacing: 10) {
            Button {
                voice.cleanupOnDismiss()
                dismiss()
            } label: {
                Text("取消")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.74))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.black.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.cancelAction)
            .disabled(saving)

            Spacer()

            Button {
                commitAllAndDropOntoTower()
            } label: {
                HStack(spacing: 6) {
                    if saving {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "square.stack.3d.down.forward.fill")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(primarySubmitLabel)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(
                    (canCommit ? primaryAccent : primaryAccent.opacity(0.38)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canCommit)
            .help("保存并让作业积木按顺序落入右侧作业塔 (⌘↩)")
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private var trimmedManualTitle: String {
        manualTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validDraftItems: [HomeworkDraftItem] {
        voice.drafts.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var totalReadyCount: Int {
        validDraftItems.count + (trimmedManualTitle.isEmpty ? 0 : 1)
    }

    private var canCommit: Bool {
        totalReadyCount > 0 && !saving && voice.inFlightCount == 0
    }

    private var primarySubmitLabel: String {
        if saving { return "正在保存…" }
        let count = totalReadyCount
        if count <= 1 {
            return "摞上作业塔"
        }
        return "全部摞上去（\(count) 块）"
    }

    private func planKindPillButton(title: String, kind: PlatformHomeworkPlanKind) -> some View {
        let selected = voice.preferredPlanKind == kind
        return Button {
            voice.preferredPlanKind = kind
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: selected ? .bold : .semibold, design: .rounded))
                .foregroundStyle(selected ? primaryAccent : inkColor.opacity(0.76))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    selected ? Color.white : Color.clear,
                    in: Capsule()
                )
                .shadow(color: .black.opacity(selected ? 0.06 : 0), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
        .disabled(saving)
    }

    private func stageManualInputIfNeeded() {
        let text = trimmedManualTitle
        guard !text.isEmpty else { return }
        voice.addManualDraft(
            subject: voice.preferredSubject,
            rawTitle: text,
            estimatedMinutes: voice.preferredMinutes,
            planKind: voice.preferredPlanKind,
            weeklyCount: voice.preferredWeeklyCount
        )
        manualTitle = ""
        isManualInputFocused = true
    }

    private func commitAllAndDropOntoTower() {
        guard !saving else { return }
        if voice.isListening {
            voice.stopListening(flushFinal: false)
        }
        if !trimmedManualTitle.isEmpty {
            stageManualInputIfNeeded()
        }
        let entries: [HomeworkBatchEntry] = validDraftItems.map { item in
            let cleanTitle = String(item.title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(120))
            return HomeworkBatchEntry(
                id: item.id,
                title: cleanTitle,
                subject: HomeworkSubjectGroup.group(for: item.subject).rawValue,
                estimatedMinutes: item.estimatedMinutes,
                planKind: item.planKind,
                weekdays: item.planKind == .daily ? [0, 1, 2, 3, 6] : nil,
                weeklyCount: item.planKind == .weekly ? item.weeklyCount : nil
            )
        }
        guard !entries.isEmpty else { return }

        saving = true
        voice.errorMessage = nil

        Task {
            defer { saving = false }
            do {
                _ = try await homework.addBatch(
                    entries,
                    onItemSaved: { savedId in
                        voice.removeDrafts(ids: [savedId])
                    },
                    onAllSaved: {
                        voice.cleanupOnDismiss()
                        dismiss()
                    }
                )
            } catch {
                voice.errorMessage = error.localizedDescription
            }
        }
    }
}
