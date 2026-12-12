import SwiftUI

// MARK: - Parent Control Center AirPlay Background Broadcast Section

@MainActor
struct ParentAirPlaySectionView: View {
    @ObservedObject var castManager: CastSessionManager

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)

    private var statusDotColor: Color {
        guard castManager.airPlayAvailability.isInstalled else { return .gray }
        switch castManager.airPlayState {
        case .streaming:
            return .green
        case .listening:
            return accent
        case .connecting, .recovering:
            return .orange
        case .error:
            return .red
        case .idle:
            return .gray
        }
    }

    private var statusTitle: String {
        guard castManager.airPlayAvailability.isInstalled else {
            return "未检测到内置 AirPlay 接收引擎"
        }
        switch castManager.airPlayState {
        case let .streaming(stream):
            return "正在投屏 · \(stream.deviceName)"
        case .listening:
            return castManager.airPlayAlwaysOn
                ? "后台广播中 ·「\(castManager.airPlayReceiverName)」"
                : "临时广播中 ·「\(castManager.airPlayReceiverName)」"
        case let .connecting(name):
            return "正在连接 \(name)…"
        case let .recovering(attempt, maxAttempts):
            return "广播恢复中（第 \(attempt)/\(maxAttempts) 次）"
        case .error:
            return "AirPlay 广播异常"
        case .idle:
            return "AirPlay 广播未开启"
        }
    }

    private var statusSubtitle: String {
        guard castManager.airPlayAvailability.isInstalled else {
            return castManager.airPlayAvailability.summary
        }
        switch castManager.airPlayState {
        case .streaming:
            return "当前设备正在向「\(castManager.airPlayReceiverName)」进行屏幕镜像"
        case .listening:
            return "同一 Wi-Fi 下的 iPhone / iPad 打开「屏幕镜像」即可直连「\(castManager.airPlayReceiverName)」"
        case .connecting, .recovering:
            return "正在自动重启 AirPlay 接收引擎，无需手动干预"
        case let .error(msg):
            return msg
        case .idle:
            return "广播名称固定为「\(castManager.airPlayReceiverName)」，开启常驻后无需先打开投屏窗口"
        }
    }

    private var statusBadgeText: String {
        guard castManager.airPlayAvailability.isInstalled else { return "未安装" }
        switch castManager.airPlayState {
        case .streaming: return "投屏中"
        case .listening: return "广播中"
        case .connecting, .recovering: return "恢复中"
        case .error: return "异常"
        case .idle: return "未开启"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 7) {
                        Text(statusTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ink)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 6, height: 6)
                            Text(statusBadgeText)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(statusDotColor)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(statusDotColor.opacity(0.11), in: Capsule())
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()

                if castManager.airPlayState.isStreaming {
                    Button {
                        castManager.disconnectAirPlayStream()
                    } label: {
                        Text("断开投屏")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(Color.red.opacity(0.12), in: Capsule())
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                } else if case .error = castManager.airPlayState,
                          castManager.airPlayAlwaysOn,
                          castManager.airPlayAvailability.isInstalled {
                    Button {
                        castManager.restartAirPlayAlwaysOn()
                    } label: {
                        Text("重新启动")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(accent, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                } else if !castManager.airPlayAvailability.isInstalled {
                    Button {
                        castManager.refreshAvailability()
                    } label: {
                        Text("重新检测")
                            .font(.system(size: 13.5, weight: .medium))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(Color.white.opacity(0.78), in: Capsule())
                            .overlay(Capsule().stroke(Color.black.opacity(0.10)))
                            .foregroundStyle(ink)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().opacity(0.5).padding(.leading, 16)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("后台常驻接收（自动广播）")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(castManager.airPlayAvailability.isInstalled ? ink : muted)
                    Text("启动小芽即持续广播「\(castManager.airPlayReceiverName)」，休眠唤醒后自动恢复")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { castManager.airPlayAlwaysOn && castManager.airPlayAvailability.isInstalled },
                    set: { castManager.setAirPlayAlwaysOn($0) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .tint(accent)
                .disabled(!castManager.airPlayAvailability.isInstalled)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9.5)
        }
        .onAppear {
            castManager.refreshAvailability()
        }
    }
}
