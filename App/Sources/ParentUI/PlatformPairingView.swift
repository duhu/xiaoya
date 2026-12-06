import SwiftUI
import XiaoyaPlatform

@MainActor
struct PlatformPairingView: View {
    var client: PlatformPairingClient

    @State private var address = "http://127.0.0.1:8087"
    @State private var username = ""
    @State private var password = ""
    @State private var status: PlatformPairingStatus = .unpaired
    @State private var errorText: String?
    @State private var working = false
    @State private var showLocalHTTPConfirmation = false

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    private let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.10)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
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
                if !needsLogin {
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

            if needsLogin {
                Divider().opacity(0.55).padding(.leading, 16)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        fieldLabel("后台地址")
                        TextField("http://127.0.0.1:8087", text: $address)
                            .accessibilityLabel("后台地址")
                            .textFieldStyle(.roundedBorder)
                    }
                    GridRow {
                        fieldLabel("家庭账号")
                        TextField("与家长后台相同的账号", text: $username)
                            .accessibilityLabel("家庭账号")
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(submit)
                    }
                    GridRow {
                        fieldLabel("密码")
                        SecureField("家长后台密码", text: $password)
                            .accessibilityLabel("密码")
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(submit)
                    }
                    GridRow {
                        Color.clear.frame(width: 72, height: 1)
                        Button(working ? "登录中…" : "登录并登记这台 Mac", action: submit)
                            .buttonStyle(.borderedProminent)
                            .tint(accent)
                            .disabled(!canSubmit)
                    }
                }
                .padding(16)
            } else {
                Divider().opacity(0.55).padding(.leading, 16)
                Button("退出家庭账号") {
                    Task { await logout() }
                }
                .disabled(working)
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
        .alert("通过局域网 HTTP 登录？", isPresented: $showLocalHTTPConfirmation) {
            Button("取消", role: .cancel) {}
            Button("允许并登录") { login(allowsLocalHTTP: true) }
        } message: {
            Text("密码和设备凭证将以明文发送到 \(address)。请确认这是你信任的局域网后台。")
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(muted)
            .frame(width: 72, alignment: .leading)
    }

    private var canSubmit: Bool {
        !working && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private var needsLogin: Bool {
        switch status {
        case .unpaired, .pending, .revoked, .signedOut: true
        case .paired, .offline: false
        }
    }

    private var statusDotColor: Color {
        switch status {
        case .paired: accent
        case .pending, .offline: .orange
        case .unpaired, .signedOut: muted.opacity(0.45)
        case .revoked: .red
        }
    }

    private var statusTitle: String {
        switch status {
        case .unpaired, .signedOut: "登录家庭账号"
        case .pending: "请完成家庭账号登录"
        case let .paired(identity, _): "已登录 · \(identity.deviceName)"
        case let .offline(identity, _): "已离线 · \(identity.deviceName)"
        case .revoked: "设备权限已撤销，请重新登录"
        }
    }

    private var statusSubtitle: String {
        switch status {
        case .unpaired, .pending, .revoked, .signedOut:
            "登录后，家长后台会自动登记这台 Mac。"
        case let .paired(_, url), let .offline(_, url):
            url.absoluteString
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
        do {
            _ = try PlatformPairingClient.serviceURL(address)
            login()
        } catch PlatformPairingError.localHTTPConfirmationRequired {
            showLocalHTTPConfirmation = true
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func login(allowsLocalHTTP: Bool = false) {
        guard canSubmit else { return }
        working = true
        errorText = nil
        let submittedAddress = address
        let submittedUsername = username
        let submittedPassword = password
        password = ""
        Task {
            defer { working = false }
            do {
                let result = try await client.login(
                    address: submittedAddress,
                    username: submittedUsername,
                    password: submittedPassword,
                    deviceName: String((Host.current().localizedName ?? "小芽桌面").prefix(80)),
                    launcherVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
                    allowsLocalHTTP: allowsLocalHTTP
                )
                apply(result)
            } catch {
                let message = error.localizedDescription
                if let current = try? await client.status() {
                    apply(current)
                }
                errorText = message
            }
        }
    }

    private func logout() async {
        guard !working else { return }
        working = true
        errorText = nil
        defer { working = false }
        do {
            apply(try await client.logout())
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func apply(_ status: PlatformPairingStatus) {
        self.status = status
        switch status {
        case .unpaired:
            break
        case let .pending(url), let .paired(_, url), let .offline(_, url), let .revoked(url), let .signedOut(url):
            address = url.absoluteString
        }
    }
}
