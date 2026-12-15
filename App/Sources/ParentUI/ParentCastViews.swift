import SwiftUI

// MARK: - Parent Control Center AirPlay Background Broadcast Section

@MainActor
struct ParentAirPlaySectionView: View {
    @ObservedObject var castManager: CastSessionManager

    @Environment(\.xiaoyaParentAccent) private var accent

    private var statusDotColor: Color {
        guard castManager.airPlayAvailability.isInstalled else { return XiaoyaPalette.tertiaryInk }
        switch castManager.airPlayState {
        case .streaming, .listening:
            return accent
        case .connecting, .recovering:
            return XiaoyaPalette.statusAmber
        case .error:
            return XiaoyaPalette.statusCoral
        case .idle:
            return XiaoyaPalette.tertiaryInk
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
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(statusTitle)
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 6, height: 6)
                            Text(statusBadgeText)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(statusDotColor)
                        }
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 2.5)
                        .background(statusDotColor.opacity(0.11), in: Capsule())
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()

                if castManager.airPlayState.isStreaming {
                    Button {
                        castManager.disconnectAirPlayStream()
                    } label: {
                        Text("断开投屏")
                            .font(XiaoyaType.rounded(13.5, weight: .semibold))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(XiaoyaPalette.statusCoral.opacity(0.12), in: Capsule())
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                } else if case .error = castManager.airPlayState,
                          castManager.airPlayAlwaysOn,
                          castManager.airPlayAvailability.isInstalled {
                    Button("重新启动") {
                        castManager.restartAirPlayAlwaysOn()
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                } else if !castManager.airPlayAvailability.isInstalled {
                    Button("重新检测") {
                        castManager.refreshAvailability()
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            XiaoyaHairlineDivider().padding(.leading, 16)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("后台常驻接收（自动广播）")
                        .font(XiaoyaType.rounded(14.5, weight: .medium))
                        .foregroundStyle(castManager.airPlayAvailability.isInstalled ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk)
                    Text("启动小芽即持续广播「\(castManager.airPlayReceiverName)」，休眠唤醒后自动恢复")
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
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
            .padding(.vertical, 11)
        }
        .onAppear {
            castManager.refreshAvailability()
        }
    }
}
