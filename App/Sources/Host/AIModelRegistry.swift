import Foundation
import SwiftUI
import XiaoyaPlatform

struct ManagedAIModel: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let capability: String
    let endpointURL: String
    let isEnabled: Bool
    let isDefaultForCapability: Bool

    var capabilityName: String {
        switch capability {
        case "speechASR": "语音识别"
        case "vision": "视觉理解"
        case "ocr": "文字识别"
        case "llm": "对话模型"
        case "tts": "语音合成"
        default: capability
        }
    }
}

@MainActor
final class AIModelRegistryService: ObservableObject {
    @Published private(set) var managementURL: URL?
    @Published private(set) var models: [ManagedAIModel] = []
    @Published private(set) var loadError: String?
    private var scope: PlatformGrowthScope?
    private var revision = 0

    var enabledCount: Int { models.filter(\.isEnabled).count }
    var currentRevision: Int { revision }

    private struct Snapshot: Decodable {
        let revision: Int
        let profiles: [ManagedAIModel]
    }

    func updateScope(_ next: PlatformGrowthScope?) {
        guard scope != next else { return }
        scope = next
        managementURL = next?.serviceURL.appending(path: "admin/models")
        models = []
        revision = 0
        loadError = nil
    }

    func refresh(using sync: PlatformDesktopSync?) async {
        guard let sync, let scope else { return }
        do {
            guard let data = try await sync.fetchModelRegistry(scope: scope),
                  !Task.isCancelled, self.scope == scope else { return }
            let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            guard snapshot.revision >= revision else { return }
            revision = snapshot.revision
            models = snapshot.profiles
            loadError = nil
        } catch {
            if !Task.isCancelled, self.scope == scope {
                loadError = "无法读取平台模型配置，请检查家庭账号连接。"
            }
        }
    }
}
