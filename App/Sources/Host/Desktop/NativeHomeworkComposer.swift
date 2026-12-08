import AVFoundation
import SwiftUI
import XiaoyaPlatform

struct NativeHomeworkComposer: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var homework: NativeHomeworkController
    @State private var title = ""
    @State private var subject = "其他"
    @State private var error: String?
    @State private var saving = false
    @State private var pendingID = UUID().uuidString
    @State private var capture: HanziAudioCapture?
    @State private var captureToken: UUID?
    @State private var voiceTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("记一条作业")
                .font(.title2.weight(.semibold))
            Picker("学科", selection: $subject) {
                ForEach(PlatformHomeworkTask.subjects, id: \.self) { Text($0).tag($0) }
            }
            .disabled(saving)
            TextField("作业内容", text: $title)
                .onSubmit { save() }
                .disabled(saving)
            Button(capture == nil ? "说一条作业" : "结束录音", systemImage: "mic") {
                if let capture {
                    capture.stop()
                } else {
                    startRecording()
                }
            }
            .disabled(saving || voiceTask != nil)
            if voiceTask != nil {
                ProgressView(captureToken == nil ? "正在识别语音…" : "正在准备麦克风…")
                    .controlSize(.small)
            }
            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(saving)
                Button("记下来") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(24)
        .frame(width: 390)
        .interactiveDismissDisabled(saving)
        .onDisappear {
            voiceTask?.cancel()
            captureToken = nil
            capture?.stop()
            capture = nil
        }
    }

    private var canSave: Bool {
        let length = title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        return (1...120).contains(length) && !saving && capture == nil && voiceTask == nil
    }

    private func save() {
        guard canSave else { return }
        saving = true
        error = nil
        let title = title
        let subject = subject
        Task {
            defer { saving = false }
            do {
                try await homework.add(id: pendingID, title: title, subject: subject)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func startRecording() {
        error = nil
        let token = UUID()
        captureToken = token
        voiceTask = Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard !Task.isCancelled, captureToken == token else { return }
            voiceTask = nil
            guard allowed else {
                captureToken = nil
                error = HanziAudioCapture.Failure.permission.localizedDescription
                return
            }
            do {
                let recorder = try HanziAudioCapture()
                try recorder.start { _ in } completion: { result in
                    guard captureToken == token else { return }
                    capture = nil
                    captureToken = nil
                    switch result {
                    case .success(let audio): transcribe(audio)
                    case .failure(.permission): error = HanziAudioCapture.Failure.permission.localizedDescription
                    case .failure: error = "录音失败，可以再试一次或直接输入作业。"
                    }
                }
                capture = recorder
            } catch {
                captureToken = nil
                self.error = "录音无法启动，可以直接输入作业。"
            }
        }
    }

    private func transcribe(_ audio: Data) {
        voiceTask = Task {
            defer { voiceTask = nil }
            do {
                let result = try await XiaoyaOSKernel.shared.transcribeSpeech(audio)
                guard !Task.isCancelled else { return }
                let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else {
                    error = "没有听清，请再说一次。"
                    return
                }
                fillTranscript(text)
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "语音识别失败，可以直接输入作业。"
            }
        }
    }

    private func fillTranscript(_ text: String) {
        let separators = CharacterSet(charactersIn: "：:，,、。 ").union(.whitespacesAndNewlines)
        if let prefix = PlatformHomeworkTask.subjects.first(where: { text.hasPrefix($0) }) {
            let remainder = String(text.dropFirst(prefix.count)).trimmingCharacters(in: separators)
            if !remainder.isEmpty {
                subject = prefix
                title = remainder
                return
            }
        }
        title = text
    }
}
