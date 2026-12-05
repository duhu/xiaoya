import Foundation
import SwiftUI

// MARK: - Unified AI Model Registry (Local / LAN Models + External Cloud Models)

enum AIModelDeploymentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case local
    case external

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .local: return "本地 / 局域网"
        case .external: return "外部云端"
        }
    }

    var shortName: String {
        switch self {
        case .local: return "本地模型"
        case .external: return "外部模型"
        }
    }
}

enum AIModelCapability: String, Codable, CaseIterable, Identifiable, Sendable {
    case speechASR
    case vision
    case ocr
    case llm
    case tts

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .speechASR: return "语音识别 (ASR)"
        case .vision: return "视觉理解 (VLM)"
        case .ocr: return "文字识别 (OCR)"
        case .llm: return "对话大模型 (LLM)"
        case .tts: return "语音合成 (TTS)"
        }
    }

    var shortLabel: String {
        switch self {
        case .speechASR: return "语音识别"
        case .vision: return "视觉理解"
        case .ocr: return "OCR 识别"
        case .llm: return "对话大模型"
        case .tts: return "语音合成"
        }
    }

    var symbol: String {
        switch self {
        case .speechASR: return "waveform"
        case .vision: return "eye.fill"
        case .ocr: return "doc.text.viewfinder"
        case .llm: return "bubble.left.and.text.bubble.right.fill"
        case .tts: return "speaker.wave.2.fill"
        }
    }
}

struct AIModelProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var deployment: AIModelDeploymentKind
    var capability: AIModelCapability
    var provider: String
    var endpointURL: String
    var modelId: String
    var apiKey: String = ""
    var isEnabled: Bool = true
    var isDefaultForCapability: Bool = false
    var notes: String = ""

    var maskedAPIKey: String {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "未配置 Key" }
        if trimmed.count <= 8 {
            return String(repeating: "•", count: trimmed.count)
        }
        return "\(trimmed.prefix(4))••••\(trimmed.suffix(4))"
    }
}

enum AIModelTestState: Equatable, Sendable {
    case idle
    case testing
    case online(String)
    case failed(String)
}

@MainActor
final class AIModelRegistryService: ObservableObject {
    private static let storageKey = "xiaoya.aiModels.registry.v1"
    private static let legacyHanziMlxUrlKey = "xiaoya.hanzi.mlxServerURL.v1"

    @Published var models: [AIModelProfile] = []
    @Published var testStates: [String: AIModelTestState] = [:]

    init() {
        load()
    }

    var localModels: [AIModelProfile] {
        models.filter { $0.deployment == .local }
    }

    var externalModels: [AIModelProfile] {
        models.filter { $0.deployment == .external }
    }

    var enabledCount: Int {
        models.filter(\.isEnabled).count
    }

    /// Returns the active default endpoint URL for a given capability (prefers enabled default, then any enabled local/external match).
    func activeModel(for capability: AIModelCapability, deployment: AIModelDeploymentKind? = nil) -> AIModelProfile? {
        let pool = models.filter { item in
            item.isEnabled
                && item.capability == capability
                && (deployment == nil || item.deployment == deployment)
        }
        if let preferred = pool.first(where: \.isDefaultForCapability) {
            return preferred
        }
        return pool.first
    }

    /// Active LAN / local speech ASR base URL consumed by 「问生字」 and future voice modules.
    func activeSpeechASRURL() -> String {
        if let model = activeModel(for: .speechASR, deployment: .local) ?? activeModel(for: .speechASR),
           !model.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return model.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let legacy = UserDefaults.standard.string(forKey: Self.legacyHanziMlxUrlKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let legacy, !legacy.isEmpty {
            return legacy
        }
        return "http://localhost:11435"
    }

    func upsert(_ profile: AIModelProfile) {
        var next = profile
        next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
        next.provider = next.provider.trimmingCharacters(in: .whitespacesAndNewlines)
        next.endpointURL = next.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        next.modelId = next.modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        next.apiKey = next.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.name.isEmpty {
            next.name = "\(next.deployment.shortName) · \(next.capability.shortLabel)"
        }

        if next.isDefaultForCapability {
            for idx in models.indices where models[idx].capability == next.capability && models[idx].id != next.id {
                models[idx].isDefaultForCapability = false
            }
        }

        if let idx = models.firstIndex(where: { $0.id == next.id }) {
            models[idx] = next
        } else {
            // Auto-mark as default if this is the first model for this capability
            if !models.contains(where: { $0.capability == next.capability && $0.isDefaultForCapability }) {
                next.isDefaultForCapability = true
            }
            models.append(next)
        }
        save()
    }

    func delete(id: String) {
        guard let removed = models.first(where: { $0.id == id }) else { return }
        models.removeAll { $0.id == id }
        testStates.removeValue(forKey: id)
        if removed.isDefaultForCapability,
           let replacementIdx = models.firstIndex(where: { $0.capability == removed.capability && $0.isEnabled }) ?? models.firstIndex(where: { $0.capability == removed.capability }) {
            models[replacementIdx].isDefaultForCapability = true
        }
        save()
    }

    func setEnabled(id: String, enabled: Bool) {
        guard let idx = models.firstIndex(where: { $0.id == id }) else { return }
        models[idx].isEnabled = enabled
        save()
    }

    func setDefault(id: String) {
        guard let target = models.first(where: { $0.id == id }) else { return }
        for idx in models.indices where models[idx].capability == target.capability {
            models[idx].isDefaultForCapability = (models[idx].id == id)
        }
        save()
    }

    func testConnection(for id: String) {
        guard let profile = models.first(where: { $0.id == id }) else { return }
        let trimmed = profile.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/v1/models") ?? URL(string: trimmed) else {
            testStates[id] = .failed("服务地址格式无效")
            return
        }
        testStates[id] = .testing
        Task { @MainActor [weak self] in
            var req = URLRequest(url: url)
            req.timeoutInterval = 3.5
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                if code < 500 {
                    self?.testStates[id] = .online("在线 (HTTP \(code))")
                } else {
                    self?.testStates[id] = .failed("服务异常 (\(code))")
                }
            } catch {
                self?.testStates[id] = .failed("连接失败")
            }
        }
    }

    // MARK: Presets for Quick Add

    static func makePreset(
        name: String,
        deployment: AIModelDeploymentKind,
        capability: AIModelCapability,
        provider: String,
        endpointURL: String,
        modelId: String,
        notes: String = ""
    ) -> AIModelProfile {
        AIModelProfile(
            name: name,
            deployment: deployment,
            capability: capability,
            provider: provider,
            endpointURL: endpointURL,
            modelId: modelId,
            apiKey: "",
            isEnabled: true,
            isDefaultForCapability: false,
            notes: notes
        )
    }

    // MARK: Persistence

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([AIModelProfile].self, from: data),
           !decoded.isEmpty {
            models = decoded
            return
        }

        // First launch: migrate legacy Hanzi MLX Whisper URL into the unified model registry
        let legacyURL = UserDefaults.standard.string(forKey: Self.legacyHanziMlxUrlKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let asrURL = (legacyURL?.isEmpty == false) ? legacyURL! : "http://localhost:11435"
        models = [
            AIModelProfile(
                id: "default-local-asr-mlx",
                name: "局域网 MLX Whisper",
                deployment: .local,
                capability: .speechASR,
                provider: "MLX Server",
                endpointURL: asrURL,
                modelId: "whisper-large-v3-turbo",
                apiKey: "",
                isEnabled: true,
                isDefaultForCapability: true,
                notes: "用于「问生字」按住说话语音转文字（/v1/audio/transcriptions）"
            )
        ]
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(models) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
        // Keep legacy key in sync for backward compatibility
        let asrURL = activeSpeechASRURL()
        UserDefaults.standard.set(asrURL, forKey: Self.legacyHanziMlxUrlKey)
    }
}
