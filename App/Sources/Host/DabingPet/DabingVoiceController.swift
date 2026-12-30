import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Dabing Voice Interaction Controller (PTT + L0 Fast Path + Platform /dabing/turn + Cached TTS)

enum DabingVoiceTriggerSource: String, Sendable {
    case petButton
    case keypad
    case hotkey
}

enum DabingVoiceInteractionState: Equatable, Sendable {
    case idle
    case preparing
    case listening
    case transcribing
    case thinking
    case speaking

    var isBusy: Bool {
        self != .idle
    }
}

enum DabingFollowUpListenState: Equatable, Sendable {
    case idle
    case awaitingSpeechEnd
    case listening(remainingSeconds: Int, speechDetected: Bool)
    case recognizing
    case feedback(String)

    var isListeningOrRecognizing: Bool {
        switch self {
        case .listening, .recognizing: return true
        default: return false
        }
    }
}

struct DabingVoiceDesktopHooks {
    var openHanziHelper: () -> Void = {}
    var setLittleForestOpen: (Bool) -> Void = { _ in }
    var openAppByIdOrKeyword: (_ appId: String?, _ keyword: String?) -> Bool = { _, _ in false }
    var availableAppsProvider: () -> [PlatformDabingAppDescriptor] = { [] }
    var isHomeworkAvailable: () -> Bool = { false }
    var pendingHomeworksProvider: () -> [PlatformDabingHomeworkItem] = { [] }
    var addDictationWords: (_ words: [String]) async throws -> Int = { _ in 0 }
    var addHomework: (_ subject: String, _ title: String) async throws -> Void = { _, _ in
        throw PlatformPairingError.rejected(code: "NOT_FOUND", message: "当前未连接家庭作业服务。")
    }
    var completeHomeworkByKeyword: (_ keyword: String) -> String? = { _ in nil }
    var stageSizeProvider: () -> CGSize = { CGSize(width: 1180, height: 760) }
}

@MainActor
final class DabingVoiceController: ObservableObject {
    @Published private(set) var state: DabingVoiceInteractionState = .idle
    @Published private(set) var followUpState: DabingFollowUpListenState = .idle
    @Published private(set) var micLevel: CGFloat = 0
    @Published private(set) var outputLevel: CGFloat = 0
    @Published private(set) var isCancelZone: Bool = false
    @Published private(set) var lastTranscript: String? = nil

    var isFollowUpListeningOrRecognizing: Bool {
        followUpState.isListeningOrRecognizing
    }

    var desktopHooks = DabingVoiceDesktopHooks()

    private enum CaptureDisposition { case held, submit, cancel }

    private unowned let dabing: NativeDabingPetController
    private unowned let focus: FocusSessionService
    private unowned let growth: GrowthLedgerService
    private unowned let hanzi: HanziController
    private unowned let voicePlayer: XiaoyaVoicePlayer

    private var memory = DabingVoiceMemoryBuffer()
    private var capture: HanziAudioCapture?
    private var captureDisposition: CaptureDisposition = .held
    private var holdToken: UUID?
    private var audioLockToken: UUID?
    private var activeTurnToken: UUID?
    private var turnTask: Task<Void, Never>?
    private var isProactiveTurn: Bool = false

    // Hands-free follow-up listening state (e.g. 10s voice reply after Dabing asks a question)
    private var followUpToken: UUID?
    private var followUpCapture: HanziAudioCapture?
    private var followUpAudioLockToken: UUID?
    private var followUpTimerTask: Task<Void, Never>?
    private var followUpTranscribeTask: Task<Void, Never>?

    init(
        dabing: NativeDabingPetController,
        focus: FocusSessionService,
        growth: GrowthLedgerService,
        hanzi: HanziController,
        voicePlayer: XiaoyaVoicePlayer
    ) {
        self.dabing = dabing
        self.focus = focus
        self.growth = growth
        self.hanzi = hanzi
        self.voicePlayer = voicePlayer
    }

    func clearShortTermMemory() {
        memory.clear()
    }

    /// Speaks a short proactive prompt (e.g. post-focus rest inquiry or rest alarm wake-up)
    /// reusing the unified platform TTS cache + natural system speech fallback without interrupting active PTT.
    func speakProactive(
        _ text: String,
        emotion: DabingVoiceEmotion = .happy,
        cacheable: Bool = true,
        showBubble: Bool = true,
        bubbleDuration: TimeInterval = 5.0
    ) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, voicePlayer.enabled, focus.screen != .active else { return }
        guard holdToken == nil, capture == nil else { return }
        guard state == .idle || state == .speaking else { return }

        cancelFollowUpListening()

        if state == .speaking || turnTask != nil {
            isProactiveTurn = false
            activeTurnToken = nil
            turnTask?.cancel()
            turnTask = nil
            voicePlayer.stop()
            resetVisualState()
        }

        if showBubble && dabing.profile.visible {
            dabing.say(clean, duration: bubbleDuration, interactive: true, forceDisplay: true)
        }

        let token = UUID()
        isProactiveTurn = true
        activeTurnToken = token
        turnTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.speakReply(
                clean,
                emotion: emotion,
                cacheable: cacheable,
                bypassFocusMute: true,
                turnToken: token
            )
            if self.activeTurnToken == token {
                self.isProactiveTurn = false
                self.activeTurnToken = nil
                self.turnTask = nil
                if self.state == .speaking {
                    self.state = .idle
                    self.resetVisualState()
                }
            }
        }
    }

    /// Speaks a proactive prompt and then automatically opens a hands-free listening window
    /// (default 10s, smart end-of-speech stop) so the child can answer directly by voice.
    func speakProactiveAndListen(
        _ text: String,
        emotion: DabingVoiceEmotion = .happy,
        cacheable: Bool = true,
        showBubble: Bool = true,
        bubbleDuration: TimeInterval = 5.0,
        windowSeconds: Int = 10,
        context: FocusVoiceReplyContext,
        shouldStillApply: @escaping @MainActor () -> Bool,
        onCommand: @escaping @MainActor (FocusVoiceReplyCommand) -> Void
    ) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard focus.screen != .active else { return }
        guard holdToken == nil, capture == nil else { return }
        guard state == .idle || state == .speaking else { return }

        cancelFollowUpListening()

        if state == .speaking || turnTask != nil {
            isProactiveTurn = false
            activeTurnToken = nil
            turnTask?.cancel()
            turnTask = nil
            voicePlayer.stop()
            resetVisualState()
        }

        if showBubble && !clean.isEmpty && dabing.profile.visible {
            dabing.say(clean, duration: bubbleDuration, interactive: true, forceDisplay: true)
        }

        let token = UUID()
        isProactiveTurn = true
        activeTurnToken = token
        followUpState = .awaitingSpeechEnd
        turnTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !clean.isEmpty && self.voicePlayer.enabled {
                await self.speakReply(
                    clean,
                    emotion: emotion,
                    cacheable: cacheable,
                    bypassFocusMute: true,
                    turnToken: token
                )
            }
            guard !Task.isCancelled, self.activeTurnToken == token else { return }
            self.isProactiveTurn = false
            self.activeTurnToken = nil
            self.turnTask = nil
            if self.state == .speaking {
                self.state = .idle
                self.resetVisualState()
            }
            // Wait a brief acoustic tail after speaker stops to prevent TTS echo capture.
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled, self.holdToken == nil, self.capture == nil, shouldStillApply() else {
                if self.followUpState == .awaitingSpeechEnd {
                    self.followUpState = .idle
                }
                return
            }
            self.beginFollowUpListening(
                windowSeconds: windowSeconds,
                context: context,
                requestPermissionIfNeeded: true,
                shouldStillApply: shouldStillApply,
                onCommand: onCommand
            )
        }
    }

    /// Manually starts a fresh hands-free listening window (e.g. clicking "语音回答" / "再说一遍").
    func startFollowUpListeningNow(
        windowSeconds: Int = 10,
        context: FocusVoiceReplyContext,
        shouldStillApply: @escaping @MainActor () -> Bool,
        onCommand: @escaping @MainActor (FocusVoiceReplyCommand) -> Void
    ) {
        guard holdToken == nil, capture == nil else { return }
        stopProactiveIfSpeaking()
        beginFollowUpListening(
            windowSeconds: windowSeconds,
            context: context,
            requestPermissionIfNeeded: true,
            shouldStillApply: shouldStillApply,
            onCommand: onCommand
        )
    }

    func stopProactiveIfSpeaking() {
        cancelFollowUpListening()
        guard holdToken == nil, capture == nil else { return }
        guard isProactiveTurn, state == .speaking || turnTask != nil else { return }
        isProactiveTurn = false
        activeTurnToken = nil
        turnTask?.cancel()
        turnTask = nil
        voicePlayer.stop()
        state = .idle
        resetVisualState()
    }

    func cancelFollowUpListening(clearFeedback: Bool = true) {
        followUpToken = nil
        followUpTimerTask?.cancel()
        followUpTimerTask = nil
        followUpTranscribeTask?.cancel()
        followUpTranscribeTask = nil
        if let activeCapture = followUpCapture {
            followUpCapture = nil
            activeCapture.stop()
        }
        if let lockToken = followUpAudioLockToken {
            followUpAudioLockToken = nil
            XiaoyaAudioCaptureCoordinator.shared.release(token: lockToken)
        }
        if holdToken == nil && capture == nil {
            micLevel = 0
            if state == .idle {
                dabing.setVoiceVisual(state: .none, level: 0)
            }
        }
        if clearFeedback {
            followUpState = .idle
        }
    }

    private func beginFollowUpListening(
        windowSeconds: Int,
        context: FocusVoiceReplyContext,
        requestPermissionIfNeeded: Bool,
        shouldStillApply: @escaping @MainActor () -> Bool,
        onCommand: @escaping @MainActor (FocusVoiceReplyCommand) -> Void
    ) {
        cancelFollowUpListening()
        guard holdToken == nil, capture == nil, shouldStillApply() else { return }

        let token = UUID()
        followUpToken = token
        let clampedWindow = max(3, min(14, windowSeconds))

        Task { @MainActor [weak self] in
            guard let self, self.followUpToken == token, shouldStillApply() else { return }

            let authStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            switch authStatus {
            case .authorized:
                break
            case .notDetermined:
                guard requestPermissionIfNeeded else {
                    self.followUpToken = nil
                    self.followUpState = .idle
                    return
                }
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard granted, self.followUpToken == token, shouldStillApply() else {
                    self.followUpToken = nil
                    if !granted {
                        self.followUpState = .feedback("请在系统设置中允许小芽访问麦克风，或直接点击按钮")
                    } else {
                        self.followUpState = .idle
                    }
                    return
                }
            case .denied, .restricted:
                self.followUpToken = nil
                self.followUpState = .feedback("麦克风未授权，可在系统设置开启或直接点击下方按钮")
                return
            @unknown default:
                self.followUpToken = nil
                self.followUpState = .idle
                return
            }

            guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .dabing) else {
                self.followUpToken = nil
                self.followUpState = .idle
                return
            }
            self.followUpAudioLockToken = lockToken

            let audioCapture: HanziAudioCapture
            do {
                audioCapture = try HanziAudioCapture()
            } catch {
                self.cancelFollowUpListening(clearFeedback: !requestPermissionIfNeeded)
                if requestPermissionIfNeeded {
                    self.followUpState = .feedback("麦克风暂时不可用，请直接点击下方按钮")
                }
                return
            }

            self.followUpCapture = audioCapture
            self.followUpState = .listening(remainingSeconds: clampedWindow, speechDetected: false)
            self.dabing.setVoiceVisual(state: .listening, level: 0.14)

            let startedAt = Date()
            var speechDetected = false
            var consecutiveSpeechFrames = 0
            var lastSpeechAt = Date.distantPast
            var discardOnStop = false
            var stopRequested = false

            let stopCaptureNow: (Bool) -> Void = { [weak self] discard in
                guard let self, !stopRequested, self.followUpToken == token else { return }
                stopRequested = true
                discardOnStop = discard
                self.followUpTimerTask?.cancel()
                self.followUpTimerTask = nil
                self.followUpCapture?.stop()
            }

            do {
                try audioCapture.start(
                    onLevel: { [weak self] level in
                        guard let self, self.followUpToken == token, !stopRequested else { return }
                        let smoothed = self.micLevel * 0.35 + CGFloat(level) * 0.65
                        self.micLevel = smoothed
                        self.dabing.setVoiceVisual(state: .listening, level: Double(smoothed))

                        if level >= 0.10 {
                            consecutiveSpeechFrames += 1
                            if consecutiveSpeechFrames >= 2 {
                                speechDetected = true
                                lastSpeechAt = Date()
                            }
                        } else if speechDetected && level >= 0.06 {
                            lastSpeechAt = Date()
                        } else if !speechDetected {
                            consecutiveSpeechFrames = 0
                        }
                    },
                    completion: { [weak self] result in
                        guard let self else { return }
                        let isCurrentSession = (self.followUpToken == token)
                        if self.followUpCapture === audioCapture {
                            self.followUpCapture = nil
                        }
                        XiaoyaAudioCaptureCoordinator.shared.release(token: lockToken)
                        if isCurrentSession {
                            if self.followUpAudioLockToken == lockToken {
                                self.followUpAudioLockToken = nil
                            }
                            self.followUpTimerTask?.cancel()
                            self.followUpTimerTask = nil
                            if self.holdToken == nil && self.capture == nil {
                                self.micLevel = 0
                                if self.state == .idle {
                                    self.dabing.setVoiceVisual(state: .none, level: 0)
                                }
                            }
                        }

                        guard isCurrentSession, !discardOnStop, shouldStillApply() else {
                            if isCurrentSession {
                                self.followUpToken = nil
                                self.followUpState = .idle
                            }
                            return
                        }

                        switch result {
                        case let .success(wavData):
                            self.processFollowUpRecording(
                                wavData: wavData,
                                token: token,
                                context: context,
                                shouldStillApply: shouldStillApply,
                                onCommand: onCommand
                            )
                        case .failure:
                            self.followUpToken = nil
                            self.followUpState = .idle
                        }
                    }
                )
            } catch {
                self.cancelFollowUpListening()
                return
            }

            self.followUpTimerTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let self, self.followUpToken == token, !stopRequested else { break }
                    if !shouldStillApply() {
                        stopCaptureNow(true)
                        break
                    }
                    let now = Date()
                    let elapsed = now.timeIntervalSince(startedAt)
                    let remaining = max(1, Int(ceil(Double(clampedWindow) - elapsed)))
                    self.followUpState = .listening(remainingSeconds: remaining, speechDetected: speechDetected)

                    // End-of-speech early stop: 1.25s silence after speech detected
                    if speechDetected && elapsed >= 0.85 && now.timeIntervalSince(lastSpeechAt) >= 1.25 {
                        stopCaptureNow(false)
                        break
                    }

                    // Full listening window elapsed
                    if elapsed >= Double(clampedWindow) {
                        stopCaptureNow(!speechDetected)
                        break
                    }
                }
            }
        }
    }

    private func processFollowUpRecording(
        wavData: Data,
        token: UUID,
        context: FocusVoiceReplyContext,
        shouldStillApply: @escaping @MainActor () -> Bool,
        onCommand: @escaping @MainActor (FocusVoiceReplyCommand) -> Void
    ) {
        guard wavData.count > 1024 else {
            followUpToken = nil
            followUpState = .idle
            return
        }
        followUpState = .recognizing
        followUpTranscribeTask?.cancel()
        followUpTranscribeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                guard !Task.isCancelled, self.followUpToken == token, shouldStillApply() else { return }
                let transcript = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.lastTranscript = transcript
                self.followUpToken = nil
                self.followUpTranscribeTask = nil

                if let command = FocusVoiceReplyParser.parse(transcript: transcript, context: context) {
                    self.followUpState = .idle
                    onCommand(command)
                } else if transcript.isEmpty {
                    self.followUpState = .feedback("没听到说话，可以直接点下方按钮或再说一次")
                } else {
                    let preview = transcript.count > 16 ? "\(transcript.prefix(16))…" : transcript
                    let hint = context == .postFocusRestPrompt
                        ? "听到了「\(preview)」，可说「休息 5 分钟」「再来一轮」或「不学了」"
                        : "听到了「\(preview)」，可说「开始下一轮」「再歇 3 分钟」或「先不学了」"
                    self.followUpState = .feedback(hint)
                }
            } catch {
                guard !Task.isCancelled, self.followUpToken == token, shouldStillApply() else { return }
                self.followUpToken = nil
                self.followUpTranscribeTask = nil
                self.followUpState = .feedback("语音识别暂不可用，请直接点击下方按钮")
            }
        }
    }

    func beginHoldToTalk(source: DabingVoiceTriggerSource) {
        guard dabing.profile.settings.enableVoiceInteraction else { return }
        guard holdToken == nil, capture == nil else { return }
        cancelFollowUpListening()

        // Interrupt any ongoing TTS or thinking turn immediately when the child starts speaking again.
        if state == .speaking || state == .thinking || state == .transcribing || turnTask != nil {
            isProactiveTurn = false
            activeTurnToken = nil
            turnTask?.cancel()
            turnTask = nil
            voicePlayer.stop()
            dabing.dismissBubble()
            resetVisualState()
        }

        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .dabing) else {
            let ownerLabel: String
            switch XiaoyaAudioCaptureCoordinator.shared.activeOwner {
            case .hanzi:
                ownerLabel = "问生字"
            case .chineseStudy:
                ownerLabel = "语文学习"
            case .englishStudy:
                ownerLabel = "小芽英语"
            case .englishWord:
                ownerLabel = "查单词"
            case .homework:
                ownerLabel = "语音记作业"
            case .dabing:
                ownerLabel = "大饼语音"
            case nil:
                ownerLabel = "其他语音功能"
            }
            dabing.say("麦克风正在被\(ownerLabel)使用中，等一下下再和大饼说话哦～", duration: 2.4, interactive: true, forceDisplay: true)
            return
        }
        audioLockToken = lockToken
        voicePlayer.stop()

        if !dabing.profile.visible {
            dabing.toggleVisible()
        }
        dabing.showMenuPopover = false

        let token = UUID()
        holdToken = token
        isCancelZone = false
        state = .preparing
        dabing.setVoiceVisual(state: .listening, level: 0.12)

        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if self.holdToken == token {
                    self.holdToken = nil
                    self.releaseAudioLock()
                    self.state = .idle
                    self.resetVisualState()
                }
                guard self.holdToken == nil else { return }
                self.dabing.say(
                    granted ? "麦克风打开啦！现在可以按住和大饼说话咯～"
                        : "请爸爸妈妈在「隐私与安全性 → 麦克风」允许小芽录音哦～",
                    duration: 3.4,
                    interactive: true,
                    forceDisplay: true
                )
                return
            }
            guard self.holdToken == token else { return }
            guard status == .authorized else {
                self.holdToken = nil
                self.releaseAudioLock()
                self.state = .idle
                self.resetVisualState()
                self.dabing.say("还没有麦克风权限呢，请到系统设置开启后再和大饼说话哦～", duration: 3.4, interactive: true, forceDisplay: true)
                return
            }
            self.startCapture(token: token)
        }
    }

    func updateCancelZone(_ cancel: Bool) {
        guard holdToken != nil, capture != nil else { return }
        if isCancelZone != cancel {
            isCancelZone = cancel
            dabing.performHaptic(.alignment)
        }
    }

    func endHoldToTalk(forceCancel: Bool = false) {
        guard holdToken != nil || (forceCancel && capture != nil) else { return }
        let cancelled = forceCancel || isCancelZone
        holdToken = nil
        isCancelZone = false
        micLevel = 0
        guard let capture else {
            releaseAudioLock()
            state = .idle
            resetVisualState()
            return
        }
        captureDisposition = cancelled ? .cancel : .submit
        if cancelled {
            state = .idle
            resetVisualState()
            dabing.say("好哒，取消这次说话啦～", duration: 1.8, interactive: true, forceDisplay: true)
        } else {
            state = .transcribing
            dabing.setVoiceVisual(state: .thinking, level: 0)
        }
        capture.stop()
    }

    func cancelActiveInteraction() {
        endHoldToTalk(forceCancel: true)
        isProactiveTurn = false
        activeTurnToken = nil
        turnTask?.cancel()
        turnTask = nil
        voicePlayer.stop()
        state = .idle
        resetVisualState()
    }

    /// Directly submit a text utterance (useful for dev testing or fallback text input).
    func submitTextUtterance(_ rawText: String) {
        let transcript = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { return }
        lastTranscript = transcript
        let turnToken = UUID()
        isProactiveTurn = false
        activeTurnToken = turnToken
        turnTask?.cancel()
        voicePlayer.stop()
        turnTask = Task { @MainActor [weak self] in
            await self?.processTranscript(transcript, turnToken: turnToken)
        }
    }

    #if DEBUG
    /// Debug-only helper: previews Dabing's metered mouth-sync speaking animation using a bundled PetVoices WAV
    /// so developers can visually verify audio-driven speaking motion before Phase 2 platform TTS is deployed.
    func debugPreviewSpeakingWithBundledVoice() {
        let turnToken = UUID()
        isProactiveTurn = false
        activeTurnToken = turnToken
        turnTask?.cancel()
        voicePlayer.stop()
        let clipName = "pet_voice_00"
        let url = Bundle.main.url(forResource: clipName, withExtension: "wav", subdirectory: "PetVoices")
            ?? Bundle.main.url(forResource: clipName, withExtension: "wav")
        guard let url, let data = try? Data(contentsOf: url) else {
            dabing.say("未找到内置 PetVoices 音频素材呢～", duration: 2.6, interactive: true, forceDisplay: true)
            return
        }
        let line = "听说认真思考的时候，小树的叶子会悄悄长高 1 毫米喔。"
        lastTranscript = "[Debug 原声试播]"
        dabing.say(line, duration: 7.5, interactive: true, forceDisplay: true)
        turnTask = Task { @MainActor [weak self] in
            await self?.playAudioWithMouthAnimation(data, bypassFocusMute: true, turnToken: turnToken)
        }
    }
    #endif

    // MARK: - Subprocess Capture Wiring

    private func startCapture(token: UUID) {
        do {
            let next = try HanziAudioCapture()
            try next.start { [weak self] level in
                guard let self, self.holdToken == token else { return }
                if self.state != .listening {
                    self.state = .listening
                    self.dabing.performHaptic(.alignment)
                }
                let smoothed = self.micLevel * 0.42 + CGFloat(level) * 0.58
                self.micLevel = smoothed
                self.dabing.setVoiceVisual(state: .listening, level: Double(smoothed))
            } completion: { [weak self] result in
                self?.captureFinished(result)
            }
            capture = next
            captureDisposition = .held
        } catch {
            holdToken = nil
            releaseAudioLock()
            state = .idle
            resetVisualState()
            dabing.say("哎呀，麦克风暂时启动不了，稍后再试试吧～", duration: 3.0, interactive: true, forceDisplay: true)
        }
    }

    private func captureFinished(_ result: Result<Data, HanziAudioCapture.Failure>) {
        let cancelled = captureDisposition == .cancel || isCancelZone
        holdToken = nil
        capture = nil
        releaseAudioLock()
        isCancelZone = false
        micLevel = 0
        if cancelled {
            state = .idle
            resetVisualState()
            return
        }

        switch result {
        case let .success(wavData) where wavData.count > 6400:
            submitVoiceAudio(wavData)
        case .success:
            state = .idle
            resetVisualState()
            dabing.say("声音太短没听清呢，按住慢慢再说一遍吧～", duration: 2.6, interactive: true, forceDisplay: true)
        case let .failure(error):
            state = .idle
            resetVisualState()
            dabing.say(error.localizedDescription, duration: 3.2, interactive: true, forceDisplay: true)
        }
    }

    private func releaseAudioLock() {
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    private func resetVisualState() {
        micLevel = 0
        outputLevel = 0
        dabing.setVoiceVisual(state: .none, level: 0)
    }

    // MARK: - ASR -> L0 Fast Path -> /dabing/turn -> Execute & Speak

    private func submitVoiceAudio(_ wavData: Data) {
        let turnToken = UUID()
        isProactiveTurn = false
        activeTurnToken = turnToken
        turnTask?.cancel()
        voicePlayer.stop()
        state = .transcribing
        dabing.setVoiceVisual(state: .thinking, level: 0)

        turnTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let asr = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                guard !Task.isCancelled, self.activeTurnToken == turnToken else { return }
                let transcript = asr.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !transcript.isEmpty else {
                    self.state = .idle
                    self.resetVisualState()
                    self.dabing.say("大饼没听清刚刚的话，按住再说一遍好不好？", duration: 2.6, interactive: true, forceDisplay: true)
                    return
                }
                self.lastTranscript = transcript
                await self.processTranscript(transcript, turnToken: turnToken)
            } catch {
                guard !Task.isCancelled, self.activeTurnToken == turnToken else { return }
                self.state = .idle
                self.resetVisualState()
                self.dabing.say("语音识别暂时连不上，检查一下家庭平台连接哦～", duration: 3.2, interactive: true, forceDisplay: true)
            }
        }
    }

    private func processTranscript(_ transcript: String, turnToken: UUID) async {
        guard !Task.isCancelled, activeTurnToken == turnToken else { return }
        let isFocusActive = focus.screen == .active
        state = .thinking
        dabing.setVoiceVisual(state: .thinking, level: 0)

        var decision: DabingVoiceDecision
        if let fast = DabingVoiceFastPathMatcher.match(transcript: transcript, focusActive: isFocusActive) {
            decision = fast
        } else {
            let history = memory.activeHistory().map(PlatformDabingHistoryItem.init(turn:))
            let request = PlatformDabingTurnRequest(
                transcript: transcript,
                focusActive: isFocusActive,
                history: history,
                deviceContext: buildDeviceContext()
            )
            do {
                let response = try await XiaoyaOSKernel.shared.requestDabingTurn(request)
                guard !Task.isCancelled, activeTurnToken == turnToken else { return }
                decision = response.toDecision()
            } catch {
                guard !Task.isCancelled, activeTurnToken == turnToken else { return }
                decision = DabingVoiceFastPathMatcher.offlineFallback(for: transcript, focusActive: isFocusActive)
            }
        }

        // Always enforce client-side focus guardrails as a final safety net.
        decision = DabingVoiceFastPathMatcher.enforceFocusGuardrail(decision, focusActive: isFocusActive)

        // Execute OS/Pet action and refine reply text when dynamic data (like growth/homework) is injected.
        var finalReply = await executeAction(decision.action, defaultReply: decision.replyText)
        guard !Task.isCancelled, activeTurnToken == turnToken else { return }

        let focusChangedBoundary = (focus.screen == .active) != isFocusActive
        if focusChangedBoundary {
            memory.clear()
        } else {
            memory.recordExchange(userText: transcript, assistantText: finalReply, action: decision.action)
            if !isFocusActive && memory.shouldSuggestStudyBreak {
                finalReply += " 要不要喝口水、开启一轮小专注给小树攒能量？"
                memory.clear()
            }
        }

        // Visual-first: show bubble & emotion particles immediately before TTS audio starts.
        applyEmotionReaction(decision.emotion, isFocusActive: isFocusActive)
        let bubbleDuration = max(3.0, min(6.5, Double(finalReply.count) * 0.14 + 1.8))

        let canSpeakReply: Bool = {
            guard decision.speak, !finalReply.isEmpty else { return false }
            if focus.screen == .active {
                switch decision.action {
                case .focusStart, .focusFinish: return true
                default: return false
                }
            }
            return true
        }()

        guard canSpeakReply else {
            dabing.say(finalReply, duration: bubbleDuration, interactive: true, forceDisplay: true)
            if activeTurnToken == turnToken {
                state = .idle
                resetVisualState()
            }
            return
        }

        // Pin bubble throughout TTS synthesis & full playback, then linger gently after audio ends.
        dabing.sayPinned(finalReply)

        let bypassFocusMute: Bool
        switch decision.action {
        case .focusStart, .focusFinish:
            bypassFocusMute = true
        default:
            bypassFocusMute = false
        }

        await speakReply(
            finalReply,
            emotion: decision.emotion,
            cacheable: decision.cacheable,
            bypassFocusMute: bypassFocusMute,
            turnToken: turnToken
        )

        if !Task.isCancelled, activeTurnToken == turnToken {
            dabing.scheduleBubbleDismiss(after: 1.4, matchingText: finalReply)
        }
    }

    private func buildDeviceContext() -> PlatformDabingDeviceContext {
        let dayPeriod: String
        switch DabingDayPeriod.current() {
        case .morning: dayPeriod = "morning"
        case .afternoon: dayPeriod = "afternoon"
        case .evening: dayPeriod = "evening"
        case .night: dayPeriod = "night"
        }
        return PlatformDabingDeviceContext(
            childNickname: "小米",
            dayPeriod: dayPeriod,
            dabingMode: dabing.mode.rawValue,
            bondLevel: dabing.bondInfo.level,
            todayFocusRounds: focus.todayRounds,
            todayEnergy: focus.todayEnergy,
            starBalance: growth.snapshot.starBalance,
            installedApps: desktopHooks.availableAppsProvider(),
            pendingHomeworks: desktopHooks.pendingHomeworksProvider()
        )
    }

    private func executeAction(_ action: DabingVoiceAction, defaultReply: String) async -> String {
        let stageSize = desktopHooks.stageSizeProvider()
        switch action {
        case let .lookupHanzi(query):
            desktopHooks.openHanziHelper()
            hanzi.lookupText(query)
            return defaultReply

        case let .addDictationWords(words):
            do {
                let added = try await desktopHooks.addDictationWords(words)
                let preview = words.prefix(4).joined(separator: "、")
                return "好呀，大饼已经把「\(preview)」（共 \(max(added, words.count)) 词）加入今日默写词库啦！"
            } catch {
                return "大饼暂时没同步到云端，已经帮你先记在本机默写词库里啦～"
            }

        case let .addHomework(subject, title):
            guard desktopHooks.isHomeworkAvailable() else {
                return "请先连接小芽家庭平台，连上后大饼就能帮你记今日作业啦～"
            }
            do {
                try await desktopHooks.addHomework(subject, title)
                return "好呀，大饼已经把「\(subject) · \(title)」记到今日作业塔里啦！"
            } catch {
                return "记作业暂时没同步成功，可以在顶部栏「今日作业」手动记一下哦～"
            }

        case .queryHomework:
            let pending = desktopHooks.pendingHomeworksProvider()
            guard desktopHooks.isHomeworkAvailable() || !pending.isEmpty else {
                return "还没有连接今日作业列表呢，连上家庭平台就能一起看作业啦～"
            }
            if pending.isEmpty {
                return "太棒啦！今天的作业已经全部清零完成咯！"
            }
            let preview = pending.prefix(3).map { "\($0.subject)\($0.title)" }.joined(separator: "、")
            let suffix = pending.count > 3 ? "等" : ""
            return "今天还有 \(pending.count) 项待完成作业：\(preview)\(suffix)。"

        case let .completeHomework(keyword):
            if let matchedTitle = desktopHooks.completeHomeworkByKeyword(keyword) {
                return "太棒啦！大饼帮你划掉「\(matchedTitle)」啦，3 秒内还可以撤销哦！"
            }
            return "没在今天的待完成作业里找到「\(keyword)」，可以在右侧作业塔直接点一下划掉哦～"

        case let .focusStart(minutes, goal):
            if focus.screen == .active {
                let elapsedMins = max(1, Int(focus.currentElapsedMs() / 60_000.0))
                return "已经在专注「\(focus.focusTag)」第 \(elapsedMins) 分钟啦，继续保持哦！"
            }
            focus.start(goal: goal, minutes: minutes)
            return defaultReply

        case .focusPause:
            if focus.screen == .active {
                focus.switchState(to: .interrupted)
            }
            return defaultReply

        case .focusResume:
            if focus.screen == .active {
                focus.switchState(to: .focus)
            }
            return defaultReply

        case .focusFinish:
            if focus.screen == .active {
                _ = focus.finishAndReview()
            }
            return defaultReply

        case let .setAlarm(minutes):
            if focus.screen == .active {
                return "正在专注计时哦，先结束本轮专注再定闹钟吧～"
            }
            let chosen = FocusRestAlarmRules.clampedMinutes(minutes ?? focus.restMinutes)
            focus.startRest(minutes: chosen, persistPreference: true)
            return "好哒，\(chosen) 分钟的闹钟定好啦，时间到我会叫你！"

        case let .queryGrowth(metric):
            let snap = growth.snapshot
            let tree = growth.primaryTree
            switch metric {
            case .today:
                return "今天已完成 \(focus.todayRounds) 轮专注、收获 \(focus.todayEnergy) 颗小树能量，现在有 \(snap.starBalance) 颗星星哦！"
            case .stars:
                return "你现在一共攒了 \(snap.starBalance) 颗星星，小树总能量是 \(snap.totalEnergy) 颗！"
            case .tree:
                return "你的「\(tree.species.name)」现在是「\(tree.stageName)」，再攒 \(tree.remainingToNext) 颗能量就能升级啦！"
            }

        case let .openApp(appId, keyword):
            if desktopHooks.openAppByIdOrKeyword(appId, keyword) {
                return defaultReply
            }
            return "桌面上暂时没找到这个应用呢，可以在底部 Dock 里看看哦～"

        case let .toggleForest(open):
            desktopHooks.setLittleForestOpen(open)
            return defaultReply

        case let .petCare(kind):
            switch kind {
            case .snack: dabing.feedSnack()
            case .drink: dabing.drinkWater()
            case .groom: dabing.groomCoat()
            case .checkin: dabing.performDailyCheckIn()
            }
            return defaultReply

        case let .petPlay(kind):
            switch kind {
            case .play:
                dabing.throwYarnBall(stageSize: stageSize)
            case .patrol:
                if dabing.mode != .patrol {
                    dabing.togglePatrol(stageSize: stageSize)
                }
            case .stopPatrol:
                if dabing.mode == .patrol {
                    dabing.togglePatrol(stageSize: stageSize)
                }
            case .sleep:
                if dabing.mode != .sleep {
                    dabing.toggleSleep()
                }
            case .wake:
                if dabing.mode == .sleep {
                    dabing.toggleSleep()
                }
            }
            return defaultReply

        case let .petStyle(scarfId, accessory):
            let requestedAccessory = accessory.flatMap(DabingAccessory.init(rawValue:))
            if accessory != nil && requestedAccessory == nil {
                return "大饼还没有这种头饰，换一个试试吧。"
            }
            if let scarfId {
                guard let scarf = DabingScarfStyle.all.first(where: { $0.id == scarfId }) else {
                    return "没有找到这条围巾，换个颜色试试吧。"
                }
                guard growth.snapshot.unlockedScarves.contains(scarfId) else {
                    return "「\(scarf.name)」围巾还没解锁，可以去礼物商城兑换。"
                }
                guard dabing.selectScarf(scarf) else { return "围巾暂时没换好，请稍后再试。" }
            }
            if let requestedAccessory, !dabing.selectAccessory(requestedAccessory) {
                return "头饰暂时没换好，请稍后再试。"
            }
            return defaultReply

        case .chatOnly:
            return defaultReply
        }
    }

    private func applyEmotionReaction(_ emotion: DabingVoiceEmotion, isFocusActive: Bool) {
        guard !isFocusActive else { return }
        switch emotion {
        case .happy:
            dabing.spawnVoiceParticles(.heart, count: 4)
            dabing.spawnVoiceParticles(.star, count: 3)
        case .encourage:
            dabing.spawnVoiceParticles(.star, count: 4)
        case .curious:
            dabing.spawnVoiceParticles(.star, count: 2)
        case .calm, .sleepy:
            break
        }
    }

    private func speakReply(
        _ text: String,
        emotion: DabingVoiceEmotion,
        cacheable: Bool,
        bypassFocusMute: Bool,
        turnToken: UUID
    ) async {
        guard !Task.isCancelled, activeTurnToken == turnToken else { return }
        if XiaoyaOSKernel.shared.modelRegistryRevision == 0 {
            await XiaoyaOSKernel.shared.refreshModelRegistry()
            guard !Task.isCancelled, activeTurnToken == turnToken else { return }
        }
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheScope = voicePlayer.cacheScope(forRole: "dabing", modelRevision: modelRev)
        // 1. Check role+revision-scoped disk audio cache first (zero-latency replay for recurring replies).
        if let cached = voicePlayer.cachedAudioData(text: text, voiceId: cacheScope) {
            let speed = voicePlayer.resolvedPlaybackSpeed(forRole: "dabing", modelRevision: modelRev)
            await playAudioWithMouthAnimation(cached, bypassFocusMute: bypassFocusMute, playbackRate: speed, turnToken: turnToken)
            return
        }

        // 2. Request platform TTS when configured; fall back to local macOS Chinese speech if unavailable.
        do {
            let style: String? = switch emotion {
            case .happy: "cheerful"
            case .encourage: "warm"
            case .calm, .sleepy: "gentle"
            case .curious: "curious"
            }
            let result = try await XiaoyaOSKernel.shared.synthesizeSpeech(
                PlatformSpeechTTSRequest(text: text, voiceProfile: "dabing", style: style, format: "wav")
            )
            guard !Task.isCancelled, activeTurnToken == turnToken else { return }
            let resolvedScope = voicePlayer.recordResolvedVoiceId(
                result.voiceId,
                playbackSpeed: result.playbackSpeed,
                forRole: "dabing",
                modelRevision: modelRev,
                isFailover: result.isFailover
            )
            if cacheable {
                voicePlayer.storeCachedAudio(
                    result.audioData,
                    text: text,
                    voiceId: resolvedScope,
                    mimeType: result.mimeType
                )
            }
            await playAudioWithMouthAnimation(
                result.audioData,
                bypassFocusMute: bypassFocusMute,
                playbackRate: result.playbackSpeed,
                turnToken: turnToken
            )
        } catch {
            guard !Task.isCancelled, activeTurnToken == turnToken else { return }
            // Platform TTS unavailable: fall back to natural macOS Chinese speech.
            await playSystemSpeechWithMouthAnimation(text, bypassFocusMute: bypassFocusMute, turnToken: turnToken)
        }
    }

    private func playSystemSpeechWithMouthAnimation(_ text: String, bypassFocusMute: Bool, turnToken: UUID) async {
        guard !Task.isCancelled, activeTurnToken == turnToken else { return }
        state = .speaking
        dabing.setVoiceVisual(state: .speaking, level: 0.25)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                var resumed = false
                let resumeOnce = {
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume()
                }
                let started = voicePlayer.speakSystemFallback(
                    text,
                    bypassFocusMute: bypassFocusMute,
                    onLevel: { [weak self] level in
                        guard let self, self.activeTurnToken == turnToken else { return }
                        let smoothed = self.outputLevel * 0.35 + CGFloat(level) * 0.65
                        self.outputLevel = smoothed
                        self.dabing.setVoiceVisual(state: .speaking, level: Double(smoothed))
                    },
                    onFinish: { [weak self] in
                        if self?.activeTurnToken == turnToken {
                            self?.outputLevel = 0
                        }
                        resumeOnce()
                    }
                )
                if !started {
                    resumeOnce()
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.activeTurnToken == turnToken || self.activeTurnToken == nil else { return }
                self.voicePlayer.stop()
            }
        }

        if !Task.isCancelled, activeTurnToken == turnToken, state == .speaking {
            state = .idle
            resetVisualState()
        }
    }

    private func playAudioWithMouthAnimation(_ audioData: Data, bypassFocusMute: Bool, playbackRate: Float = 1.0, turnToken: UUID) async {
        guard !Task.isCancelled, activeTurnToken == turnToken else { return }
        state = .speaking
        dabing.setVoiceVisual(state: .speaking, level: 0.2)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                var resumed = false
                let resumeOnce = {
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume()
                }
                let started = voicePlayer.playAudioData(
                    audioData,
                    bypassFocusMute: bypassFocusMute,
                    playbackRate: playbackRate,
                    onLevel: { [weak self] level in
                        guard let self, self.activeTurnToken == turnToken else { return }
                        let smoothed = self.outputLevel * 0.35 + CGFloat(level) * 0.65
                        self.outputLevel = smoothed
                        self.dabing.setVoiceVisual(state: .speaking, level: Double(smoothed))
                    },
                    onFinish: { [weak self] in
                        if self?.activeTurnToken == turnToken {
                            self?.outputLevel = 0
                        }
                        resumeOnce()
                    }
                )
                if !started {
                    resumeOnce()
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, self.activeTurnToken == turnToken || self.activeTurnToken == nil else { return }
                self.voicePlayer.stop()
            }
        }

        if !Task.isCancelled, activeTurnToken == turnToken, state == .speaking {
            state = .idle
            resetVisualState()
        }
    }
}
