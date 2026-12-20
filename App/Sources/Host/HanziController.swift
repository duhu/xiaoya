import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaPlatform

// MARK: - Shared OS Hanzi Controller (Offline Stroke Lookup + LAN MLX Whisper ASR)

@MainActor
final class HanziController: ObservableObject {
    private static let recentCharsKey = "xiaoya.hanzi.recentChars.v1"

    @Published var queryInput: String = ""
    @Published var lastResult: HanziLookupResult? = nil
    @Published var selectedIndex: Int = 0
    @Published var statusText: String = "按住下方按钮说话，或直接输入汉字/拼音查笔顺"
    @Published var isStatusError: Bool = false
    @Published var isBusy: Bool = false
    @Published var isRecording: Bool = false {
        didSet { syncCapturePendingOrActive() }
    }
    @Published var isCancelZone: Bool = false
    @Published var micLevel: CGFloat = 0
    @Published var recentChars: [String] = []
    @Published private(set) var isOverlayPresented: Bool = false
    @Published private(set) var isCapturePendingOrActive: Bool = false
    @Published var isMousePTTReady: Bool = false
    @Published private var modelWords: (character: String, pinyin: String, words: [String])?

    private enum CaptureDisposition { case held, submit, cancel }

    private var presentationTokens: Set<UUID> = []
    private var capture: HanziAudioCapture?
    private var captureDisposition: CaptureDisposition = .held
    private var holdToken: UUID? {
        didSet { syncCapturePendingOrActive() }
    }
    private var audioLockToken: UUID?
    private var lookupTask: Task<Void, Never>?
    private var pairing: PlatformPairingClient?

    init() {
        self.recentChars = UserDefaults.standard.stringArray(forKey: Self.recentCharsKey) ?? ["蝶", "温", "暖", "永"]
    }

    func attachPairing(_ client: PlatformPairingClient) {
        pairing = client
    }

    @discardableResult
    func registerPresentation() -> UUID {
        let token = UUID()
        presentationTokens.insert(token)
        isOverlayPresented = !presentationTokens.isEmpty
        return token
    }

    func unregisterPresentation(_ token: UUID) {
        presentationTokens.remove(token)
        isOverlayPresented = !presentationTokens.isEmpty
    }

    private func syncCapturePendingOrActive() {
        let next = holdToken != nil || isRecording
        if isCapturePendingOrActive != next {
            isCapturePendingOrActive = next
        }
    }

    var currentChar: HanziCharData? {
        guard let chars = lastResult?.chars, chars.indices.contains(selectedIndex) else { return nil }
        var item = chars[selectedIndex]
        if let modelWords, modelWords.character == item.char, modelWords.pinyin == item.pinyin {
            var displayed: [String] = []
            for word in modelWords.words + item.words where !displayed.contains(word) {
                displayed.append(word)
                if displayed.count == 4 { break }
            }
            item.words = displayed
        }
        return item
    }

    func improveCurrentWords() async {
        guard let character = currentChar, !character.pinyin.isEmpty else { return }
        if modelWords?.character == character.char && modelWords?.pinyin == character.pinyin { return }
        let related = HanziStrokeDatabase.shared.relatedWords(
            character: character.char, pinyin: character.pinyin, limit: 44
        )
        var candidates = character.words
        candidates.append(contentsOf: related.filter { !character.words.contains($0) })
        guard !candidates.isEmpty else { return }
        let suggested = await XiaoyaOSKernel.shared.suggestedHanziWords(
            character: character.char, pinyin: character.pinyin, candidates: candidates
        )
        guard !Task.isCancelled, let current = currentChar,
              current.char == character.char, current.pinyin == character.pinyin else { return }
        let verified = suggested.filter { candidates.contains($0) }
        guard !verified.isEmpty else { return }
        modelWords = (current.char, current.pinyin, verified)
    }

    func lookupText(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if queryInput != trimmed {
            queryInput = trimmed
        }
        endHoldToTalk(forceCancel: true)
        lookupTask?.cancel()
        isBusy = false
        let res = HanziQueryEngine.lookup(rawQuery: trimmed)
        applyResult(res, source: .text)
    }

    func beginHoldToTalk() {
        guard !isBusy, holdToken == nil, capture == nil else { return }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .hanzi) else {
            isStatusError = false
            statusText = "大饼正在听你说话，稍等一下再问生字哦"
            return
        }
        audioLockToken = lockToken
        XiaoyaVoicePlayer.shared.stop()
        let token = UUID()
        holdToken = token
        isCancelZone = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if self.holdToken == token {
                    self.holdToken = nil
                    self.releaseAudioLock()
                }
                guard self.holdToken == nil else { return }
                self.isStatusError = !granted
                self.statusText = granted ? "麦克风权限已开启，现在可以按住说话啦"
                    : HanziAudioCapture.Failure.permission.localizedDescription
                return
            }
            guard self.holdToken == token else { return }
            guard status == .authorized else {
                self.holdToken = nil
                self.releaseAudioLock()
                self.isStatusError = true
                self.statusText = HanziAudioCapture.Failure.permission.localizedDescription
                return
            }
            self.startCapture(token: token)
        }
    }

    private func releaseAudioLock() {
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    func updateHoldCancelZone(_ cancel: Bool) {
        guard holdToken != nil, capture != nil else { return }
        if isCancelZone != cancel {
            isCancelZone = cancel
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }

    func endHoldToTalk(forceCancel: Bool = false) {
        guard holdToken != nil || (forceCancel && capture != nil) else { return }
        let cancelled = forceCancel || isCancelZone
        holdToken = nil
        isCancelZone = false
        isRecording = false
        micLevel = 0
        guard let capture else {
            releaseAudioLock()
            return
        }
        captureDisposition = cancelled ? .cancel : .submit
        isBusy = !cancelled
        isStatusError = false
        if cancelled {
            statusText = "已取消提问，按住按钮可重新说"
        } else {
            statusText = "正在结束录音…"
        }
        capture.stop()
    }

    private func startCapture(token: UUID) {
        do {
            let next = try HanziAudioCapture()
            try next.start { [weak self] level in
                guard let self, self.holdToken == token else { return }
                if !self.isRecording {
                    self.isRecording = true
                    self.statusText = "正在录音，松手后查笔顺"
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
                self.micLevel = self.micLevel * 0.45 + CGFloat(level) * 0.55
            } completion: { [weak self] result in
                self?.captureFinished(result)
            }
            capture = next
            captureDisposition = .held
            isStatusError = false
            statusText = "正在准备录音…"
        } catch {
            holdToken = nil
            releaseAudioLock()
            isStatusError = true
            statusText = HanziAudioCapture.Failure.unavailable.localizedDescription
        }
    }

    private func captureFinished(_ result: Result<Data, HanziAudioCapture.Failure>) {
        let cancelled = captureDisposition == .cancel || isCancelZone
        holdToken = nil
        capture = nil
        releaseAudioLock()
        isCancelZone = false
        isRecording = false
        micLevel = 0
        if captureDisposition == .submit { isBusy = false }
        if cancelled {
            if captureDisposition == .held { statusText = "已取消提问，按住按钮可重新说" }
            return
        }

        switch result {
        case let .success(data) where data.count > 6400:
            submitVoiceAudio(data)
        case .success:
            isStatusError = true
            statusText = "录音太短啦，按住按钮说慢一点再试试"
        case let .failure(error):
            isStatusError = true
            statusText = error.localizedDescription
        }
    }

    private func submitVoiceAudio(_ wavData: Data) {
        lookupTask?.cancel()
        isBusy = true
        isStatusError = false
        statusText = "正在调用语音模型识别…"

        lookupTask = Task { @MainActor [weak self] in
            do {
                let result = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                guard let self, !Task.isCancelled else { return }
                let transcript = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !transcript.isEmpty else {
                    self.isBusy = false
                    self.isStatusError = true
                    self.statusText = "没有听清，按住按钮再说一遍吧"
                    return
                }
                self.queryInput = transcript
                let res = HanziQueryEngine.lookup(rawQuery: transcript, transcript: transcript, asrMs: result.durationMs)
                self.isBusy = false
                self.applyResult(res, source: .voice)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isBusy = false
                self.isStatusError = true
                self.statusText = "语音识别失败，可先输入汉字查笔顺。\(error.localizedDescription)"
            }
        }
    }

    private func applyResult(_ res: HanziLookupResult, source: HanziLookupSource) {
        if !res.ok || res.chars.isEmpty {
            isStatusError = true
            statusText = res.error ?? "没查到这个字，试试直接输入汉字或拼音"
            return
        }
        lastResult = res
        selectedIndex = 0
        isStatusError = false
        if !res.transcript.isEmpty {
            statusText = res.asrMs > 0 ? "听到：「\(res.transcript)」 · \(res.asrMs)ms" : "听到：「\(res.transcript)」"
        } else {
            statusText = "标准笔顺演示 · 共找到 \(res.chars.count) 个字"
        }
        if let primaryItem = res.chars.first {
            let primary = primaryItem.char
            var next = [primary] + recentChars.filter { $0 != primary }
            if next.count > 8 { next = Array(next.prefix(8)) }
            recentChars = next
            UserDefaults.standard.set(next, forKey: Self.recentCharsKey)
            if let pairing {
                let timestamp = Int64(Date().timeIntervalSince1970 * 1000)
                let contextCandidate = Self.validElementarySuggestion(res.contextWord, containing: primary)
                let offlineCandidate = primaryItem.words.compactMap {
                    Self.validElementarySuggestion($0, containing: primary)
                }.first
                let primaryPinyin = primaryItem.pinyin
                let primaryWords = primaryItem.words
                Task {
                    var bestWord = contextCandidate ?? offlineCandidate
                    // When the offline curated word list has no entry for this character, try the local LLM
                    // to select an elementary-friendly common word from phrase candidates before recording.
                    if bestWord == nil, !primaryPinyin.isEmpty {
                        let related = HanziStrokeDatabase.shared.relatedWords(
                            character: primary, pinyin: primaryPinyin, limit: 36
                        )
                        var candidates = primaryWords
                        candidates.append(contentsOf: related.filter { !primaryWords.contains($0) })
                        if !candidates.isEmpty {
                            let suggested = await XiaoyaOSKernel.shared.suggestedHanziWords(
                                character: primary, pinyin: primaryPinyin, candidates: candidates
                            )
                            bestWord = suggested.compactMap {
                                Self.validElementarySuggestion($0, containing: primary)
                            }.first
                        }
                    }
                    do {
                        try await pairing.recordHanziLookup(
                            character: primary,
                            source: source,
                            lookedUpAtMs: timestamp,
                            suggestedWord: bestWord
                        )
                    } catch {
                        NSLog("[XiaoyaLauncher] Unable to queue Hanzi lookup")
                    }
                }
            }
        }
    }

    private static func validElementarySuggestion(_ raw: String?, containing character: String) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.count >= 2, trimmed.count <= 4,
              trimmed.contains(character) else { return nil }
        let allCJK = trimmed.unicodeScalars.allSatisfy { HanziQueryEngine.isCJK($0) }
        return allCJK ? trimmed : nil
    }
}
