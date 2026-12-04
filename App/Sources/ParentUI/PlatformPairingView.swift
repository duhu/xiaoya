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

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    private let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.10)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Row 1: Current pairing status
            HStack(spacing: 10) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ink)
                    Text(statusSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer()
                if !needsPairing {
                    Button {
                        Task { await refresh() }
                    } label: {
                        HStack(spacing: 5) {
                            if working {
                                ProgressView().controlSize(.small)
                            }
                            Text(working ? "检查中…" : "刷新状态")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.75), in: Capsule())
                        .overlay(Capsule().stroke(border))
                        .foregroundStyle(ink)
                    }
                    .buttonStyle(.plain)
                    .disabled(working)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if needsPairing {
                Divider().opacity(0.55).padding(.leading, 16)

                // Row 2: Server address
                HStack(spacing: 12) {
                    Text("后台地址")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(muted)
                        .frame(width: 72, alignment: .leading)
                    TextField("http://127.0.0.1:8087", text: $address)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(border))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)

                Divider().opacity(0.55).padding(.leading, 16)

                // Row 3: 6-digit pairing code + action
                HStack(spacing: 12) {
                    Text("配对码")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(muted)
                        .frame(width: 72, alignment: .leading)
                    TextField("输入 6 位配对码", text: $code)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(ink)
                        .onSubmit(submit)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(border))
                        .frame(maxWidth: 200)

                    Spacer()

                    Button(action: submit) {
                        HStack(spacing: 5) {
                            if working {
                                ProgressView().controlSize(.small)
                            }
                            Text(working ? "配对中…" : "配对这台桌面")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(canSubmit ? accent : accent.opacity(0.42), in: Capsule())
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }

            if let errorText {
                Divider().opacity(0.55).padding(.leading, 16)
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                    Text(errorText)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .task { await refresh() }
    }

    private var canSubmit: Bool {
        !working && !address.trimmingCharacters(in: .whitespaces).isEmpty && !code.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var needsPairing: Bool {
        switch status {
        case .unpaired, .pending, .revoked: true
        case .paired, .offline: false
        }
    }

    private var statusDotColor: Color {
        switch status {
        case .paired: return accent
        case .pending, .offline: return .orange
        case .unpaired: return muted.opacity(0.45)
        case .revoked: return .red
        }
    }

    private var statusTitle: String {
        switch status {
        case .unpaired: return "尚未配对管理后台"
        case .pending: return "等待后台确认配对"
        case let .paired(identity, _): return "已配对 · \(identity.deviceName)"
        case let .offline(identity, _): return "暂时无法连接后台 · \(identity.deviceName)"
        case .revoked: return "配对已失效，需重新配对"
        }
    }

    private var statusSubtitle: String {
        switch status {
        case .unpaired: return "在小芽家长管理后台生成 6 位配对码后，在此绑定设备。"
        case .pending: return "可用同一个配对码重试确认。"
        case let .paired(_, url): return url.absoluteString
        case let .offline(_, url): return "上次连接地址：\(url.absoluteString)"
        case .revoked: return "请在管理后台重新生成配对码。"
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
        guard canSubmit else { return }
        working = true
        errorText = nil
        Task {
            defer { working = false }
            do {
                let result = try await client.pair(
                    address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                    code: code.trimmingCharacters(in: .whitespacesAndNewlines),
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
