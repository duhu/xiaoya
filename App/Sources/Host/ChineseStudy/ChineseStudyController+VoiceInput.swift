import AppKit
import AVFoundation
import Foundation
import os
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

@MainActor
extension ChineseStudyController {
    // MARK: - Reused OS Voice Input (ASR via XiaoyaAudioCaptureCoordinator + HanziAudioCapture + XiaoyaOSKernel)

    func toggleVoiceNote(targetId: String, onTranscript: @escaping (String) -> Void) {
        if isRecordingVoiceNote {
            stopVoiceNoteCapture()
            return
        }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .chineseStudy) else {
            showBanner("麦克风正被占用，稍等一下再说哦")
            return
        }
        audioLockToken = lockToken
        let currentSessionId = UUID()
        voiceSessionId = currentSessionId
        activeVoiceTarget = targetId
        voiceTargetCompletion = onTranscript
        XiaoyaVoicePlayer.shared.stop()

        Task { @MainActor [weak self] in
            guard let self, self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.cleanupVoiceLock()
                    self.showBanner("请先在系统设置允许小芽使用麦克风")
                    return
                }
            } else if status != .authorized {
                self.cleanupVoiceLock()
                self.showBanner("请先在系统设置允许小芽使用麦克风")
                return
            }
            do {
                let capture = try HanziAudioCapture()
                self.voiceCapture = capture
                self.isRecordingVoiceNote = true
                try capture.start(onLevel: { _ in }) { [weak self] result in
                    self?.handleVoiceCaptureFinished(result, sessionId: currentSessionId)
                }
            } catch {
                self.cleanupVoiceLock()
                self.showBanner("暂时无法开启麦克风，请直接点选快捷句")
            }
        }
    }

    private nonisolated static func requestMicAccessNonisolated() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func stopVoiceNoteCapture() {
        voiceCapture?.stop()
    }

    // MARK: - Live Real-Time Streaming Voice Word Studio (In-Process AVAudioEngine + Micro-Pause Slicer)

    func prepareWordEntryStudio() {
        extractedWordCandidates = []
        selectedExtractedWords = []
        manualWordsInput = ""
        stagedEntryWords = []
        voiceWordHint = ""
        highlightedStagedWordId = nil
        resetVoiceWordPipeline()
        showWordEntrySheet = true
    }

    func toggleVoiceWordLoop() {
        if isVoiceWordLoopActive {
            stopVoiceWordLoop(cancelPendingFinal: false)
        } else {
            startVoiceWordLoop()
        }
    }

    func startVoiceWordLoop() {
        if isRecordingVoiceNote {
            stopVoiceNoteCapture()
        }
        guard !isVoiceWordLoopActive else { return }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .chineseStudy) else {
            voiceWordHint = "麦克风正被占用，稍等一下再试"
            showBanner("麦克风正被占用，稍等一下再说哦")
            return
        }
        audioLockToken = lockToken
        let loopId = UUID()
        voiceWordLoopId = loopId
        isVoiceWordLoopActive = true
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0
        voiceWordHint = "正在听，连续说出词语，说一个飞出一个…"
        XiaoyaVoicePlayer.shared.stop()

        Task { @MainActor [weak self] in
            guard let self, self.voiceWordLoopId == loopId, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceWordLoopId == loopId, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.releaseVoiceWordLoopLock()
                    self.voiceWordHint = "请先在系统设置允许小芽使用麦克风"
                    self.showBanner("请先在系统设置允许小芽使用麦克风")
                    return
                }
            } else if status != .authorized {
                self.releaseVoiceWordLoopLock()
                self.voiceWordHint = "请先在系统设置允许小芽使用麦克风"
                self.showBanner("请先在系统设置允许小芽使用麦克风")
                return
            }
            self.beginLiveWordAudioEngine(loopId: loopId)
        }
    }

    func stopVoiceWordLoop(cancelPendingFinal: Bool = false) {
        let segmenter = liveWordSegmenter
        teardownLiveWordAudioEngineOnly()
        isVoiceWordLoopActive = false
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0

        if cancelPendingFinal {
            resetVoiceWordPipeline()
            releaseVoiceWordLoopLock()
            return
        }

        // Flush a final segment if the child stopped right after finishing a word.
        if let segmenter {
            if let finalSegment = segmenter.flushFinalIfNeeded() {
                enqueueLiveWordSegment(finalSegment)
            }
            nextVoiceSequenceId = max(nextVoiceSequenceId, segmenter.currentNextSequenceId())
        }
        releaseVoiceWordLoopLock()
        voiceWordHint = stagedEntryWords.isEmpty
            ? "已暂停收音，随时点麦克风继续"
            : "已暂停收音，点右侧词卡可随时改错字"
    }

    func beginLiveWordAudioEngine(loopId: UUID) {
        guard isVoiceWordLoopActive, voiceWordLoopId == loopId else {
            releaseVoiceWordLoopLock()
            return
        }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            releaseVoiceWordLoopLock()
            voiceWordHint = "未检测到可用的麦克风设备"
            showBanner("未检测到可用的麦克风输入设备")
            return
        }

        let epoch = voiceEntryEpoch
        let segmenter = LiveVoiceWordSegmenterBox(
            sampleRate: format.sampleRate,
            initialSequenceId: nextVoiceSequenceId
        )
        self.liveWordSegmenter = segmenter
        self.liveWordAudioEngine = engine

        Self.installLiveWordPCMStreamTap(
            on: inputNode,
            format: format,
            segmenter: segmenter,
            controller: self,
            loopId: loopId,
            epoch: epoch
        )

        do {
            engine.prepare()
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.liveWordAudioEngine = nil
            self.liveWordSegmenter = nil
            releaseVoiceWordLoopLock()
            voiceWordHint = "暂时无法开启麦克风，可以直接键盘输入或拍课本"
            showBanner("暂时无法开启麦克风：\(error.localizedDescription)")
        }
    }

    func handleLiveWordTick(_ update: VoiceWordSegmenterTick, loopId: UUID, epoch: Int) {
        // Gate emitted segments by voiceEntryEpoch so stopVoiceWordLoop(cancelPendingFinal: false)
        // never drops an already-emitted tail segment, while cancelPendingFinal: true advances epoch to drop it.
        guard voiceEntryEpoch == epoch, showWordEntrySheet else { return }
        if let segment = update.emittedSegment {
            enqueueLiveWordSegment(segment)
        }
        guard isVoiceWordLoopActive, voiceWordLoopId == loopId else { return }
        voiceAudioLevel = voiceAudioLevel * 0.45 + update.level * 0.55
        if isVoiceWordSpeakingNow != update.isSpeaking {
            isVoiceWordSpeakingNow = update.isSpeaking
            if update.isSpeaking {
                voiceWordHint = "听到了！继续念下一个词…"
            }
        }
        if update.didIdleTimeout {
            stopVoiceWordLoop(cancelPendingFinal: false)
            voiceWordHint = "好一会儿没说话，已自动暂停，点麦克风可继续"
        }
    }

    /// Strictly `nonisolated` CoreAudio tap creator per AGENTS.md §6.5 (no `@MainActor` closure capture on audio thread).
    /// Delivers ticks to MainActor via `DispatchQueue.main.async` to preserve strict FIFO ordering.
    private nonisolated static func installLiveWordPCMStreamTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        segmenter: LiveVoiceWordSegmenterBox,
        controller: ChineseStudyController,
        loopId: UUID,
        epoch: Int
    ) {
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak controller] buffer, _ in
            guard let ch0 = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let update = segmenter.ingest(pointer: ch0, count: count)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    controller?.handleLiveWordTick(update, loopId: loopId, epoch: epoch)
                }
            }
        }
    }

    func teardownLiveWordAudioEngineOnly() {
        if let engine = liveWordAudioEngine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning {
                engine.stop()
            }
        }
        liveWordAudioEngine = nil
        liveWordSegmenter = nil
    }

    func resetVoiceWordPipeline() {
        voiceEntryEpoch &+= 1
        for task in activeVoiceTasks.values {
            task.cancel()
        }
        activeVoiceTasks.removeAll()
        pendingVoiceSegments.removeAll()
        completedVoiceResults.removeAll()
        nextVoiceSequenceId = 1
        nextExpectedVoiceDeliverySeq = 1
        isFlushingVoiceDeliveries = false
        inFlightVoiceWordCount = 0
        flyingWordEvent = nil
    }

    func updateInFlightVoiceWordCount() {
        inFlightVoiceWordCount = activeVoiceTasks.count + pendingVoiceSegments.count
    }

    /// Dispatches isolated pause-cut speech segments with up to 2 concurrent local ASR calls
    /// while delivering recognized cards strictly in spoken order (zero merging across pauses).
    func enqueueLiveWordSegment(_ segment: VoiceWordSegment) {
        let seq = segment.sequenceId
        nextVoiceSequenceId = max(nextVoiceSequenceId, seq + 1)
        guard activeVoiceTasks[seq] == nil,
              completedVoiceResults[seq] == nil,
              !pendingVoiceSegments.contains(where: { $0.seq == seq }) else {
            return
        }
        pendingVoiceSegments.append((seq: seq, segment: segment))
        pendingVoiceSegments.sort { $0.seq < $1.seq }
        updateInFlightVoiceWordCount()
        pumpVoiceSegmentWorkers()
    }

    func pumpVoiceSegmentWorkers() {
        let maxConcurrency = 2
        while activeVoiceTasks.count < maxConcurrency && !pendingVoiceSegments.isEmpty {
            guard showWordEntrySheet else {
                resetVoiceWordPipeline()
                return
            }
            let item = pendingVoiceSegments.removeFirst()
            let epoch = voiceEntryEpoch
            let seq = item.seq
            let segment = item.segment

            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                let wavData = await Task.detached(priority: .userInitiated) {
                    Self.encodeHighFidelitySpeechWAV(samples: segment.samples, sourceSampleRate: segment.sampleRate)
                }.value

                guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }

                var parsedTokens: [String] = []
                if wavData.count > 4000 {
                    do {
                        let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                        guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }
                        parsedTokens = BulkWordParser.parse(res.text)
                    } catch is CancellationError {
                        return
                    } catch {
                        if self.voiceEntryEpoch == epoch, self.showWordEntrySheet {
                            self.voiceWordHint = "语音模型暂时繁忙，可稍等再说或直接在下方打字"
                        }
                    }
                }

                guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }
                self.activeVoiceTasks.removeValue(forKey: seq)
                self.completedVoiceResults[seq] = parsedTokens
                self.updateInFlightVoiceWordCount()
                self.pumpVoiceSegmentWorkers()
                await self.flushOrderedVoiceDeliveries(epoch: epoch)
            }
            activeVoiceTasks[seq] = task
        }
        updateInFlightVoiceWordCount()
    }

    func flushOrderedVoiceDeliveries(epoch: Int) async {
        guard !isFlushingVoiceDeliveries else { return }
        isFlushingVoiceDeliveries = true
        defer { isFlushingVoiceDeliveries = false }

        while let tokens = completedVoiceResults.removeValue(forKey: nextExpectedVoiceDeliverySeq) {
            nextExpectedVoiceDeliverySeq += 1
            for (offset, token) in tokens.enumerated() {
                if offset > 0 {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard !Task.isCancelled, showWordEntrySheet, voiceEntryEpoch == epoch else { return }
                flyInRecognizedWord(token, source: .voice)
            }
        }
    }

    @discardableResult
    func flyInRecognizedWord(_ token: String, source: ChineseStudyStagedWordSource) -> UUID? {
        if let existing = stagedEntryWords.first(where: { !$0.isPending && $0.text == token }) {
            flashHighlightedStagedWord(existing.id)
            voiceWordHint = "「\(token)」已经在右侧词卡里啦"
            return existing.id
        }

        // Land the card immediately for snappy feedback while playing the flying badge cue in parallel.
        let fly = ChineseFlyingWordEvent(text: token)
        flyingWordEvent = fly

        let item = ChineseStudyStagedWordItem(
            text: token,
            pinyin: Self.lookupPinyin(for: token),
            source: source,
            isPending: false
        )
        stagedEntryWords.append(item)
        flashHighlightedStagedWord(item.id)
        voiceWordHint = isVoiceWordLoopActive
            ? "已收进「\(token)」，继续说下一个词～"
            : "已收进「\(token)」"

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if self?.flyingWordEvent?.id == fly.id {
                self?.flyingWordEvent = nil
            }
        }
        return item.id
    }

    /// Anti-aliased box-averaged downsampling to 16kHz + gentle peak gain normalization + clean
    /// leading/trailing silence padding so Qwen-ASR receives studio-clear speech even from quiet Mac mics.
    private nonisolated static func encodeHighFidelitySpeechWAV(samples: [Float], sourceSampleRate: Double) -> Data {
        guard !samples.isEmpty, sourceSampleRate > 0 else { return Data() }
        let targetRate = 16_000
        let ratio = sourceSampleRate / Double(targetRate)
        let outCount = max(1, Int(Double(samples.count) / ratio))
        var downsampled = [Float](repeating: 0, count: outCount)

        if ratio > 1.05 {
            // Anti-aliasing box-filter decimation eliminates high-frequency sibilant aliasing (s/sh/x/f/h)
            for i in 0..<outCount {
                let start = min(samples.count - 1, Int(Double(i) * ratio))
                let end = min(samples.count, max(start + 1, Int(Double(i + 1) * ratio)))
                var sum: Float = 0
                for j in start..<end {
                    sum += samples[j]
                }
                downsampled[i] = sum / Float(end - start)
            }
        } else {
            for i in 0..<outCount {
                let idx = min(samples.count - 1, Int(Double(i) * ratio))
                downsampled[i] = samples[idx]
            }
        }

        // Gentle peak normalization toward 0.78 (max 5.5x gain) so normal desktop speaking distance stays crystal clear
        var peak: Float = 0
        for s in downsampled {
            let a = abs(s)
            if a > peak { peak = a }
        }
        if peak > 0.015 && peak < 0.72 {
            let gain = min(Float(5.5), Float(0.78) / peak)
            for i in 0..<downsampled.count {
                downsampled[i] = max(-0.98, min(0.98, downsampled[i] * gain))
            }
        }

        // Pad 60ms leading + 80ms trailing digital silence (segmenter already preserves ~200ms pre-roll & ~120ms tail)
        let leadPad = [Float](repeating: 0, count: Int(Double(targetRate) * 0.06))
        let tailPad = [Float](repeating: 0, count: Int(Double(targetRate) * 0.08))
        var padded = [Float]()
        padded.reserveCapacity(leadPad.count + downsampled.count + tailPad.count)
        padded.append(contentsOf: leadPad)
        padded.append(contentsOf: downsampled)
        padded.append(contentsOf: tailPad)

        return XiaoyaAIWAVEncoder.encodeMono16BitWAV(
            samples: padded,
            sourceSampleRate: Double(targetRate),
            targetSampleRate: targetRate
        )
    }

    func releaseVoiceWordLoopLock() {
        teardownLiveWordAudioEngineOnly()
        voiceWordLoopId = nil
        isVoiceWordLoopActive = false
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    func flashHighlightedStagedWord(_ id: UUID) {
        highlightedStagedWordId = id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            if self?.highlightedStagedWordId == id {
                self?.highlightedStagedWordId = nil
            }
        }
    }

    func appendPhotoExtractedWordsToStage(_ candidates: [ChineseStudyExtractedWordCandidate]) {
        let existing = Set(stagedEntryWords.filter { !$0.isPending }.map(\.text))
        for cand in candidates {
            let cleaned = BulkWordParser.parse(cand.text).first ?? cand.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !existing.contains(cleaned),
                  !stagedEntryWords.contains(where: { !$0.isPending && $0.text == cleaned }) else { continue }
            let py = cand.pinyin.isEmpty ? Self.lookupPinyin(for: cleaned) : cand.pinyin
            stagedEntryWords.append(
                ChineseStudyStagedWordItem(text: cleaned, pinyin: py, source: .photo, isPending: false)
            )
        }
    }

    func stageManualWordInput() {
        let tokens = BulkWordParser.parse(manualWordsInput)
        manualWordsInput = ""
        guard !tokens.isEmpty else { return }
        var lastAddedId: UUID? = nil
        for token in tokens {
            if let existing = stagedEntryWords.first(where: { !$0.isPending && $0.text == token }) {
                flashHighlightedStagedWord(existing.id)
                continue
            }
            let item = ChineseStudyStagedWordItem(
                text: token,
                pinyin: Self.lookupPinyin(for: token),
                source: .manual,
                isPending: false
            )
            stagedEntryWords.append(item)
            lastAddedId = item.id
        }
        if let lastAddedId {
            flashHighlightedStagedWord(lastAddedId)
        }
    }

    func updateStagedWord(id: UUID, newText: String) {
        let cleaned = BulkWordParser.parse(newText).first ?? newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = stagedEntryWords.firstIndex(where: { $0.id == id }) else { return }
        if cleaned.isEmpty {
            stagedEntryWords.remove(at: idx)
            return
        }
        if stagedEntryWords.contains(where: { $0.id != id && !$0.isPending && $0.text == cleaned }) {
            stagedEntryWords.remove(at: idx)
            voiceWordHint = "「\(cleaned)」已存在，已自动去重"
            return
        }
        stagedEntryWords[idx].text = cleaned
        stagedEntryWords[idx].pinyin = Self.lookupPinyin(for: cleaned)
    }

    func removeStagedWord(id: UUID) {
        stagedEntryWords.removeAll { $0.id == id }
    }

    func clearStagedWords() {
        stagedEntryWords.removeAll { !$0.isPending }
    }

    var readyStagedWordCount: Int {
        stagedEntryWords.filter { !$0.isPending && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    func commitStagedWords() async {
        stopVoiceWordLoop(cancelPendingFinal: true)
        if !manualWordsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stageManualWordInput()
        }
        let words = stagedEntryWords
            .filter { !$0.isPending }
            .map(\.text)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !words.isEmpty else { return }
        let sources = Set(stagedEntryWords.filter { !$0.isPending }.map(\.source))
        let note: String
        if sources == [.photo] {
            note = "拍照识词加入"
        } else if sources == [.voice] {
            note = "语音录入加入"
        } else {
            note = "孩子端录入"
        }
        stagedEntryWords = []
        showWordEntrySheet = false
        _ = await addWordsFromKid(words, note: note)
    }

    func handleVoiceCaptureFinished(_ result: Result<Data, HanziAudioCapture.Failure>, sessionId: UUID) {
        guard voiceSessionId == sessionId else { return }
        isRecordingVoiceNote = false
        voiceCapture = nil
        let completion = voiceTargetCompletion
        cleanupVoiceLock()
        guard case let .success(wavData) = result, wavData.count > 4000 else {
            showBanner("没有听清，再点一次说慢一点吧")
            return
        }
        Task { @MainActor [weak self] in
            do {
                let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                let text = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    completion?(text)
                    self?.showBanner("已转写填入：「\(text)」")
                } else {
                    self?.showBanner("没有听清，再试一次或点选快捷句")
                }
            } catch {
                self?.showBanner("语音转写暂不可用，可直接点选快捷句或键盘输入")
            }
        }
    }

    func cleanupVoiceLock() {
        voiceSessionId = nil
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
        activeVoiceTarget = nil
        voiceTargetCompletion = nil
        isRecordingVoiceNote = false
    }

    func cleanupOnClose() {
        readingQuizPresented = false
        cancelActiveAITask()
        stopDictationPlayback()
        stopRecitationPlayback()
        stopReadingMedia()
        stopVoiceWordLoop(cancelPendingFinal: true)
        showTodayDictationReport = false
        voiceSessionId = nil
        if let capture = voiceCapture {
            voiceCapture = nil
            capture.stop()
        }
        cleanupVoiceLock()
    }

}
