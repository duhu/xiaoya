import SwiftUI
import XiaoyaPlatform

@MainActor
struct PlatformPairingView: View {
    var client: PlatformPairingClient

    @State private var address = "http://127.0.0.1:8087"
    @State private var code = ""
    @State private var status: PlatformPairingStatus = .unpaired
    @State private var errorText: String?
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(statusLabel)
                .font(.system(size: 12.5))
            if needsPairing {
                TextField("服务地址", text: $address)
                TextField("6 位配对码", text: $code)
                    .onSubmit(submit)
                Button("配对这台桌面", action: submit)
                    .disabled(working || address.isEmpty || code.isEmpty)
            } else {
                Button("检查配对状态") {
                    Task { await refresh() }
                }
                .disabled(working)
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.red)
            }
        }
        .task { await refresh() }
    }

    private var needsPairing: Bool {
        switch status {
        case .unpaired, .pending, .revoked: true
        case .paired, .offline: false
        }
    }

    private var statusLabel: String {
        switch status {
        case .unpaired: "在小芽管理后台生成配对码。"
        case .pending: "有一笔待确认的配对。可以用同一个配对码重试。"
        case let .paired(identity, _): "已配对 · \(identity.deviceName)"
        case let .offline(identity, _): "暂时连不到服务 · \(identity.deviceName)"
        case .revoked: "需重新配对。请在后台生成新配对码。"
        }
    }

    private func refresh() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            apply(try await client.status())
            errorText = nil
        } catch is CancellationError {
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func submit() {
        guard !working, !address.isEmpty, !code.isEmpty else { return }
        working = true
        errorText = nil
        Task {
            defer { working = false }
            do {
                let result = try await client.pair(
                    address: address,
                    code: code,
                    deviceName: String((Host.current().localizedName ?? "小芽桌面").prefix(80)),
                    launcherVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
                )
                apply(result)
                code = ""
            } catch {
                let message = error.localizedDescription
                if let current = try? await client.status() {
                    apply(current)
                }
                errorText = message
            }
        }
    }

    private func apply(_ status: PlatformPairingStatus) {
        self.status = status
        switch status {
        case .unpaired:
            break
        case let .pending(url), let .paired(_, url), let .offline(_, url), let .revoked(url):
            address = url.absoluteString
        }
    }
}
