import SwiftUI

@MainActor
struct ParentModelManagementView: View {
    @ObservedObject var registry: AIModelRegistryService
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("模型管理").font(.title2.bold())
                Spacer()
                if let url = registry.managementURL {
                    Button("打开后台模型管理") { openURL(url) }
                    Button("刷新") { Task { await XiaoyaOSKernel.shared.refreshModelRegistry() } }
                }
            }
            if let error = registry.loadError {
                Text(error).foregroundStyle(.secondary)
            } else if registry.managementURL == nil {
                Text("请先在设备与安全中登录家庭账号。").foregroundStyle(.secondary)
            } else if registry.models.isEmpty {
                Text("请在小芽后台添加模型。").foregroundStyle(.secondary)
            }
            if !registry.models.isEmpty {
                List(registry.models) { profile in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name).font(.headline)
                        Text(profile.capabilityName + " · " + (profile.isEnabled
                            ? (profile.isDefaultForCapability ? "默认" : "启用")
                            : "停用"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(profile.endpointURL).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }
        .padding(26)
        .task { await XiaoyaOSKernel.shared.refreshModelRegistry() }
    }
}
