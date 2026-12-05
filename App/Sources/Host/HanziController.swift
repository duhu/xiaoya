import AppKit
import AVFoundation
import Foundation
import SwiftUI

// MARK: - Shared OS Hanzi Controller (Offline Stroke Lookup + LAN MLX Whisper ASR)

@MainActor
final class HanziController: ObservableObject {
    private static let recentCharsKey = "xiaoya.hanzi.recentChars.v1"

    var mlxServerURL: String {
        XiaoyaOSKernel.shared.models.activeSpeechASRURL()
    }
    @Published var queryInput: String = ""
    @Published var lastResult: HanziLookupResult? = nil
    @Published var selectedIndex: Int = 0
    @Published var statusText: String = "按住下方按钮说话，或直接输入汉字/拼音查笔顺"
    @Published var isStatusError: Bool = false
    @Published var isBusy: Bool = false
    @Published var isRecording: Bool = false
    @Published var isCancelZone: Bool = false
    @Published var micLevel: CGFloat = 0
    @Published var recentChars: [String] = []

    private var recorder: AVAudioRecorder?
    private var holdToken: UUID?
    private var meterTask: Task<Void, Never>?
    private var lookupTask: Task<Void, Never>?

    init() {
        self.recentChars = UserDefaults.standard.stringArray(forKey: Self.recentCharsKey) ?? ["蝶", "温", "暖", "永"]
    }

    var currentChar: HanziCharData? {
        guard let chars = lastResult?.chars, chars.indices.contains(selectedIndex) else { return nil }
        return chars[selectedIndex]
    }

    func lookupText(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lookupTask?.cancel()
        isBusy = false
        let res = HanziQueryEngine.lookup(rawQuery: trimmed)
        applyResult(res)
    }

    func beginHoldToTalk() {
        guard !isBusy, holdToken == nil else { return }
        let token = UUID()
        holdToken = token
        isCancelZone = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if self.holdToken == token { self.finishRecording(submit: false) }
                self.isStatusError = !granted
                self.statusText = granted ? "麦克风权限已开启，现在可以按住说话啦" : "请在系统设置中允许访问麦克风"
                return
            }
            guard self.holdToken == token else { return }
            guard status == .authorized else {
                self.finishRecording(submit: false)
                self.isStatusError = true
                self.statusText = "未获得麦克风权限，请到系统设置 → 隐私与安全性开启"
                return
            }
            self.startAudioRecorder()
        }
    }

    func updateHoldCancelZone(_ cancel: Bool) {
        guard isRecording else { return }
        if isCancelZone != cancel {
            isCancelZone = cancel
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }

    func endHoldToTalk(forceCancel: Bool = false) {
        guard holdToken != nil else { return }
        let cancelled = forceCancel || isCancelZone
        finishRecording(submit: !cancelled)
        if cancelled {
            isStatusError = false
            statusText = "已取消提问，按住按钮可重新说"
        }
    }

    private func startAudioRecorder() {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("xiaoya-hanzi-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
        ]
        do {
            let rec = try AVAudioRecorder(url: fileURL, settings: settings)
            rec.isMeteringEnabled = true
            guard rec.record(forDuration: 12) else {
                throw NSError(domain: "HanziVoice", code: -3, userInfo: [NSLocalizedDescriptionKey: "录音启动失败"])
            }
            recorder = rec
            isRecording = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            meterTask?.cancel()
            meterTask = Task { @MainActor [weak self] in
                for _ in 0..<240 {
                    guard let self, let active = self.recorder, !Task.isCancelled else { return }
                    active.updateMeters()
                    let lv = min(1.0, max(0.0, (CGFloat(active.averagePower(forChannel: 0)) + 50.0) / 40.0))
                    self.micLevel = self.micLevel * 0.45 + lv * 0.55
                    try? await Task.sleep(for: .milliseconds(50))
                }
                self?.endHoldToTalk()
            }
        } catch {
            finishRecording(submit: false)
            try? FileManager.default.removeItem(at: fileURL)
            isStatusError = true
            statusText = "无法启动录音：\(error.localizedDescription)"
        }
    }

    private func finishRecording(submit: Bool) {
        holdToken = nil
        isCancelZone = false
        isRecording = false
        micLevel = 0
        meterTask?.cancel()
        meterTask = nil
        guard let active = recorder else { return }
        recorder = nil
        active.stop()
        let url = active.url
        defer { try? FileManager.default.removeItem(at: url) }

        guard submit else { return }
        guard let data = try? Data(contentsOf: url), data.count > 6400 else {
            isStatusError = true
            statusText = "录音太短啦，按住按钮说慢一点再试试"
            return
        }
        submitVoiceAudio(data)
    }

    private func submitVoiceAudio(_ wavData: Data) {
        lookupTask?.cancel()
        isBusy = true
        isStatusError = false
        statusText = "正在调用局域网语音模型识别…"
        let baseURL = mlxServerURL

        lookupTask = Task { @MainActor [weak self] in
            do {
                let (transcript, asrMs) = try await Self.transcribeWithLANModel(audioData: wavData, mlxBaseURL: baseURL)
                guard let self, !Task.isCancelled else { return }
                guard !transcript.isEmpty else {
                    self.isBusy = false
                    self.isStatusError = true
                    self.statusText = "没有听清，按住按钮再说一遍吧"
                    return
                }
                self.queryInput = transcript
                let res = HanziQueryEngine.lookup(rawQuery: transcript, transcript: transcript, asrMs: asrMs)
                self.isBusy = false
                self.applyResult(res)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isBusy = false
                self.isStatusError = true
                self.statusText = "局域网语音服务连接失败（\(baseURL)）：\(error.localizedDescription)"
            }
        }
    }

    private static func transcribeWithLANModel(audioData: Data, mlxBaseURL: String) async throws -> (text: String, ms: Int) {
        let trimmed = mlxBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/v1/audio/transcriptions") else {
            throw NSError(domain: "HanziVoice", code: -1, userInfo: [NSLocalizedDescriptionKey: "局域网模型地址格式无效"])
        }
        let started = Date()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "audioBase64": audioData.base64EncodedString(),
            "language": "zh",
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "HanziVoice", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "语音服务返回错误 (\(http.statusCode))"])
        }
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = obj["text"] as? String else {
            throw NSError(domain: "HanziVoice", code: -2, userInfo: [NSLocalizedDescriptionKey: "语音识别返回格式异常"])
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), ms)
    }

    private func applyResult(_ res: HanziLookupResult) {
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
        if let primary = res.chars.first?.char {
            var next = [primary] + recentChars.filter { $0 != primary }
            if next.count > 8 { next = Array(next.prefix(8)) }
            recentChars = next
            UserDefaults.standard.set(next, forKey: Self.recentCharsKey)
        }
    }
}
