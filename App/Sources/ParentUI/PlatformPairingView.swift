import SwiftUI
import XiaoyaPlatform

@MainActor
struct PlatformPairingView: View {
    var client: PlatformPairingClient
    var onPairingStateChanged: ((Bool) -> Void)? = nil

    private static var defaultAddress: String {
        #if DEBUG
        return "http://127.0.0.1:8087"
        #else
        return ""
        #endif
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.xiaoyaParentAccent) private var accent

    @State private var address = PlatformPairingView.defaultAddress
    @State private var username = ""
    @State private var password = ""
    @State private var status: PlatformPairingStatus = .unpaired
    @State private var errorText: String?
    @State private var working = false
    @State private var showLocalHTTPConfirmation = false
    @State private var isSwitchingServer = false
    @State private var showForceLogoutConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(statusTitle)
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 7, height: 7)
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                if !needsLogin && !isSwitchingServer {
                    Button {
                        Task { await refresh() }
                    } label: {
                        HStack(spacing: 5) {
                            if working {
                                ProgressView().controlSize(.small)
                            }
                            Text(working ? "检查中…" : "刷新状态")
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(working)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if needsLogin || isSwitchingServer {
                XiaoyaHairlineDivider().padding(.leading, 16)
                VStack(alignment: .leading, spacing: 11) {
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                        GridRow {
                            fieldLabel("后台地址")
                            TextField("https://后台域名 或 http://192.168.x.x:8087 / 100.x.x.x:8087", text: $address)
                                .accessibilityLabel("后台地址")
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14))
                        }
                        GridRow {
                            fieldLabel("家庭账号")
                            TextField("与家长后台相同的账号", text: $username)
                                .accessibilityLabel("家庭账号")
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14))
                                .onSubmit(submit)
                        }
                        GridRow {
                            fieldLabel("密码")
                            SecureField("家长后台密码", text: $password)
                                .accessibilityLabel("密码")
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14))
                                .onSubmit(submit)
                        }
                        GridRow {
                            Color.clear.frame(width: 72, height: 1)
                            HStack(spacing: 8) {
                                Button(
                                    working
                                        ? "登录中…"
                                        : (isSwitchingServer ? "登录并切换后台" : "登录并登记这台 Mac"),
                                    action: submit
                                )
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                                .disabled(!canSubmit)

                                if isSwitchingServer {
                                    Button("取消") {
                                        isSwitchingServer = false
                                        password = ""
                                        errorText = nil
                                        if let currentURL = pairedServiceURL {
                                            address = currentURL.absoluteString
                                        }
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                    .disabled(working)
                                }
                            }
                        }
                    }
                    Text(
                        isSwitchingServer
                            ? "验证新后台并登录成功后才会替换当前连接；取消或失败不影响原有登录。"
                            : "支持公网 HTTPS 地址，或局域网 / Tailscale IP（如 http://192.168.x.x:8087、http://100.x.x.x:8087）。"
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .padding(.leading, 84)
                }
                .padding(16)
            } else {
                XiaoyaHairlineDivider().padding(.leading, 16)
                HStack(spacing: 10) {
                    if let adminURL = pairedServiceURL {
                        Button {
                            openURL(adminURL)
                        } label: {
                            HStack(spacing: 4) {
                                Text("打开小芽管理后台")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 13, weight: .bold))
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    }
                    Spacer()
                    Button("切换后台") {
                        isSwitchingServer = true
                        password = ""
                        errorText = nil
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(working)

                    Button("退出家庭账号") {
                        Task { await logout() }
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover(enabled: !working)
                    .font(XiaoyaType.rounded(14, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .disabled(working)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            if let errorText {
                XiaoyaHairlineDivider().padding(.leading, 16)
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    Text(errorText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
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
        .alert("无法连接原家庭后台", isPresented: $showForceLogoutConfirmation) {
            Button("取消", role: .cancel) {}
            Button("强制退出本机登录", role: .destructive) {
                Task { await logout(forceLocal: true) }
            }
        } message: {
            Text("当前无法联系原后台（可能已关机或更换地址）。是否直接清除这台 Mac 的登录状态并退回本地模式？")
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(XiaoyaPalette.secondaryInk)
            .frame(width: 72, alignment: .leading)
    }

    private var canSubmit: Bool {
        !working && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private var pairedServiceURL: URL? {
        switch status {
        case let .paired(_, url), let .offline(_, url): return url
        default: return nil
        }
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
        case .pending, .offline: XiaoyaPalette.statusAmber
        case .unpaired, .signedOut: XiaoyaPalette.tertiaryInk
        case .revoked: XiaoyaPalette.statusCoral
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
        let replacing = isSwitchingServer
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
                    allowsLocalHTTP: allowsLocalHTTP,
                    replaceExisting: replacing
                )
                isSwitchingServer = false
                apply(result)
            } catch {
                let message = error.localizedDescription
                if !replacing, let current = try? await client.status() {
                    apply(current)
                }
                errorText = message
            }
        }
    }

    private func logout(forceLocal: Bool = false) async {
        guard !working else { return }
        working = true
        errorText = nil
        defer { working = false }
        do {
            isSwitchingServer = false
            apply(try await client.logout(forceLocal: forceLocal))
        } catch {
            if !forceLocal {
                showForceLogoutConfirmation = true
            }
            errorText = error.localizedDescription
        }
    }

    private func apply(_ status: PlatformPairingStatus) {
        self.status = status
        switch status {
        case .unpaired:
            onPairingStateChanged?(false)
        case let .pending(url), let .revoked(url), let .signedOut(url):
            address = url.absoluteString
            onPairingStateChanged?(false)
        case let .paired(_, url):
            address = url.absoluteString
            onPairingStateChanged?(true)
        case let .offline(_, url):
            address = url.absoluteString
            onPairingStateChanged?(false)
        }
    }
}
