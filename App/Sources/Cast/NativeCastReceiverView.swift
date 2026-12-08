import AppKit
import SwiftUI

// MARK: - Child-Friendly Liquid Glass Wireless Cast Receiver Window

/// 独立无线投屏接收窗口：支持 iPad AirPlay 接收、Android 扫码直连推流/拍作业上大屏，以及 Scrcpy 60fps 整屏镜像。
struct NativeCastReceiverView: View {
    @ObservedObject var manager: CastSessionManager
    let accent: Color
    var onSendToExamCrop: ((NSImage) -> Void)? = nil
    let onClose: () -> Void

    @State private var isMaximized = false
    @State private var isImmersiveFullscreen = false
    @State private var isHoveringStage = false

    private var isShowingLiveStage: Bool {
        (manager.selectedSource == .airPlay
            && manager.airPlayState.isStreaming
            && manager.isAirPlayNativeEmbedded)
            || manager.currentFrame != nil
    }

    private var effectiveImmersiveFullscreen: Bool {
        isImmersiveFullscreen && isShowingLiveStage
    }

    var body: some View {
        GeometryReader { proxy in
            let immersive = effectiveImmersiveFullscreen
            let targetW = immersive ? proxy.size.width : (isMaximized ? proxy.size.width - 28 : min(980, proxy.size.width - 64))
            let targetH = immersive ? proxy.size.height : (isMaximized ? proxy.size.height - 92 : min(660, proxy.size.height - 110))
            let cornerRadius: CGFloat = immersive ? 0 : 22

            ZStack {
                if !immersive {
                    Color.black.opacity(0.20)
                        .ignoresSafeArea()
                        .onTapGesture {
                            // Clicking backdrop closes only when idle/not streaming to prevent accidental drop
                            if !manager.sessionState.isStreaming {
                                onClose()
                            }
                        }
                } else {
                    Color.black
                        .ignoresSafeArea()
                }

                // Hidden Esc shortcut to exit immersive fullscreen cleanly
                if immersive {
                    Button("") {
                        withAnimation(XiaoyaMotion.panel) {
                            isImmersiveFullscreen = false
                        }
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .allowsHitTesting(false)
                }

                VStack(spacing: 0) {
                    if !immersive {
                        windowTitleBar
                        Divider().opacity(0.45)
                    }

                    if manager.selectedSource == .airPlay,
                       manager.airPlayState.isStreaming,
                       manager.isAirPlayNativeEmbedded {
                        airPlayEmbeddedStreamingStage
                    } else if let frameImage = manager.currentFrame {
                        streamingStage(image: frameImage)
                    } else {
                        standbySetupView
                    }
                }
                .frame(width: immersive ? proxy.size.width : max(560, targetW),
                       height: immersive ? proxy.size.height : max(420, targetH))
                .background {
                    if immersive {
                        Color.black
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(.regularMaterial)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(immersive ? 0 : 0.55), lineWidth: immersive ? 0 : 1.1)
                )
                .shadow(color: .black.opacity(immersive ? 0 : 0.24), radius: immersive ? 0 : 26, y: immersive ? 0 : 12)
                .overlay(alignment: .bottom) {
                    if let toast = manager.statusToast {
                        Text(toast)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.75), in: Capsule())
                            .padding(.bottom, 18)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(XiaoyaMotion.panel, value: isMaximized)
                .animation(XiaoyaMotion.panel, value: isImmersiveFullscreen)
                .animation(XiaoyaMotion.micro, value: manager.statusToast)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea(effectiveImmersiveFullscreen ? .all : [])
        .onAppear {
            manager.activateReceiverWindow()
        }
        .onDisappear {
            isImmersiveFullscreen = false
            manager.deactivateReceiverWindow()
        }
        .onChange(of: isShowingLiveStage) { _, showing in
            if !showing && isImmersiveFullscreen {
                withAnimation(XiaoyaMotion.panel) {
                    isImmersiveFullscreen = false
                }
            }
        }
    }

    // MARK: - Child-Friendly Title Bar

    private var windowTitleBar: some View {
        HStack(spacing: 10) {
            // Cute candy window controls (Close + Maximize)
            HStack(spacing: 6) {
                castCandyButton(color: Color(red: 0.98, green: 0.42, blue: 0.40), symbol: "xmark", help: "关闭投屏窗口") {
                    onClose()
                }
                castCandyButton(
                    color: Color(red: 0.17, green: 0.77, blue: 0.48),
                    symbol: (!isShowingLiveStage && isMaximized) ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    help: isShowingLiveStage ? "沉浸全屏（隐藏窗口外壳）" : (isMaximized ? "还原窗口" : "放大窗口")
                ) {
                    if isShowingLiveStage {
                        withAnimation(XiaoyaMotion.panel) {
                            isImmersiveFullscreen = true
                        }
                    } else {
                        isMaximized.toggle()
                    }
                }
            }

            HStack(spacing: 7) {
                Image(systemName: "airplayvideo")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(accent)
                Text("小芽无线投屏")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }

            // Live status pill
            let statusColor: Color = {
                switch manager.sessionState {
                case .streaming: return .green
                case .listening, .connecting, .recovering: return .orange
                case .error: return .red
                case .idle: return .gray
                }
            }()
            HStack(spacing: 5) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(manager.sessionState.statusLabel)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.05), in: Capsule())

            Spacer()

            // Source switcher segmented chips
            HStack(spacing: 4) {
                ForEach(CastSourceKind.allCases) { source in
                    Button {
                        manager.selectSource(source)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: source.systemImage)
                                .font(.system(size: 11, weight: .semibold))
                            Text(source.title)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(
                        XiaoyaChipButtonStyle(
                            accent: accent,
                            isSelected: manager.selectedSource == source,
                            shape: Capsule(),
                            hoverScale: 1.03
                        )
                    )
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func castCandyButton(color: Color, symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [color.opacity(0.92), color], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 21, height: 21)
                    .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 1))
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 26, height: 26)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: color, shape: Circle(), showBackground: false, hoverScale: 1.12))
        .help(help)
    }

    // MARK: - Standby Guide Stage (Android LAN QR + iPad AirPlay + Scrcpy)

    private var standbySetupView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                switch manager.selectedSource {
                case .androidLAN:
                    androidLANGuideCard
                case .airPlay:
                    airPlayGuideCard
                case .adbScrcpy:
                    scrcpyGuideCard
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private var androidLANGuideCard: some View {
        HStack(alignment: .center, spacing: 26) {
            // Left: Crisp Native QR Code
            VStack(spacing: 10) {
                if let qr = manager.lanQRCodeImage {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 196, height: 196)
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 220, height: 220)
                }

                Button {
                    manager.copyTextToClipboard(manager.lanURLString, notice: "已复制局域网投屏地址")
                } label: {
                    HStack(spacing: 5) {
                        Text(manager.lanURLString)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10.5))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule(), hoverScale: 1.03))
            }

            // Right: 3-Step Friendly Instructions
            VStack(alignment: .leading, spacing: 14) {
                Label("Android 手机免装 App 扫码投屏", systemImage: "qrcode.viewfinder")
                    .font(.system(size: 17, weight: .bold, design: .rounded))

                Text("确保手机与这台电脑连接同一个 Wi-Fi，打开手机浏览器或微信扫一扫左侧二维码，即可秒传作业照片、手机截屏或实时镜头画面到小芽大屏。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 8) {
                    stepRow(num: "1", text: "手机扫码打开「小芽学习屏」页面（纯局域网，不走外网）")
                    stepRow(num: "2", text: "点「拍作业上大屏」或「选相册 / 截屏」，画面立刻显示在这里")
                    stepRow(num: "3", text: "收到画面后可在大屏上旋转、放大、一键截屏复制")
                }

                HStack(spacing: 10) {
                    Button {
                        manager.refreshLANEndpoint()
                        manager.startActiveEngine()
                    } label: {
                        Label("刷新二维码", systemImage: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: true, cornerRadius: 11))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(24)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var airPlayGuideCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "airplayvideo")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 48, height: 48)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("iPad / iPhone 隔空屏幕镜像（AirPlay）")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text(manager.airPlayAvailability.summary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if manager.airPlayAvailability.isInstalled {
                VStack(alignment: .leading, spacing: 8) {
                    stepRow(num: "1", text: "iPad / iPhone 与本机连接同一个家庭 Wi-Fi")
                    stepRow(num: "2", text: "从 iPad 右上角下拉打开「控制中心」，点击「屏幕镜像」")
                    stepRow(num: "3", text: "选择「\(manager.airPlayReceiverName)」，即可实时镜像网课、绘本与练习题")
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("后台常驻接收（开机自启广播）")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                        Text("开启后关闭本窗口也会持续广播「\(manager.airPlayReceiverName)」，手机随时可连")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { manager.airPlayAlwaysOn },
                        set: { manager.setAirPlayAlwaysOn($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                HStack(spacing: 10) {
                    if manager.airPlayState.isStreaming {
                        Button {
                            manager.disconnectAirPlayStream()
                        } label: {
                            Label("断开当前 AirPlay 投屏", systemImage: "xmark.circle.fill")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .red, isActive: true, cornerRadius: 11))
                    } else if manager.airPlayState.isListeningOrActive {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 7, height: 7)
                            Text(manager.airPlayAlwaysOn ? "后台常驻广播中「\(manager.airPlayReceiverName)」" : "临时广播中「\(manager.airPlayReceiverName)」")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.green.opacity(0.10), in: Capsule())

                        if !manager.airPlayAlwaysOn {
                            Button {
                                manager.stopTemporaryAirPlayBroadcast()
                            } label: {
                                Label("停止临时广播", systemImage: "stop.circle")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: false, cornerRadius: 11))
                        }
                    } else {
                        Button {
                            if manager.airPlayAlwaysOn {
                                manager.restartAirPlayAlwaysOn()
                            } else {
                                manager.startActiveEngine()
                            }
                        } label: {
                            Label(
                                manager.airPlayAlwaysOn ? "重新启动 AirPlay 广播" : "临时启动 AirPlay 广播",
                                systemImage: "dot.radiowaves.left.and.right"
                            )
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: true, cornerRadius: 11))
                    }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var scrcpyGuideCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "iphone.gen2.radiowaves.left.and.right")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 48, height: 48)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Android 60fps 整屏镜像与鼠标反控（Scrcpy）")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text(manager.scrcpyAvailability.summary)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if manager.scrcpyAvailability.isInstalled {
                VStack(alignment: .leading, spacing: 8) {
                    stepRow(num: "1", text: "在 Android 手机开启「无线调试」或用 USB 线首次配对 `adb tcpip 5555`")
                    stepRow(num: "2", text: "点击下方「启动整屏镜像」，延迟低至 30–60ms")
                    stepRow(num: "3", text: "支持直接用 Mac 鼠标键盘操作手机上的学习 App")
                }

                Button {
                    manager.startActiveEngine()
                } label: {
                    Label("启动 Android 整屏镜像", systemImage: "play.fill")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: true, cornerRadius: 11))
            } else {
                installGuidanceBox(
                    title: "安装 Scrcpy 解锁 Android 60fps 整屏镜像 + 鼠标反控",
                    command: manager.scrcpyAvailability.installCommand ?? "brew install scrcpy android-platform-tools",
                    tip: "如果只是临时拍作业或看截屏，也可以直接切到「Android 扫码投屏」免安装立即可用。"
                )
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func installGuidanceBox(title: String, command: String, tip: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
            HStack(spacing: 8) {
                Text(command)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button {
                    manager.copyTextToClipboard(command, notice: "已复制安装命令")
                } label: {
                    Label("复制命令", systemImage: "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: true, cornerRadius: 10))

                Button {
                    manager.refreshAvailability()
                } label: {
                    Label("重新检测", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, isActive: false, cornerRadius: 10))
            }
            Text(tip)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stepRow(num: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(num)
                .font(.system(size: 11, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(accent, in: Circle())
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Live Streaming Stage

    private var airPlayEmbeddedStreamingStage: some View {
        ZStack {
            Color.black

            GeometryReader { proxy in
                let isQuarterTurn = (Int(round(manager.rotationDegrees)) % 180 + 180) % 180 == 90
                let renderW = isQuarterTurn ? proxy.size.height : proxy.size.width
                let renderH = isQuarterTurn ? proxy.size.width : proxy.size.height

                AirPlayNativeVideoView(
                    controller: manager.airPlayVideoController,
                    aspectMode: manager.aspectMode
                )
                .frame(width: max(1, renderW), height: max(1, renderH))
                .rotationEffect(.degrees(manager.rotationDegrees))
                .animation(XiaoyaMotion.micro, value: manager.rotationDegrees)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .clipped()

            if case let .streaming(stream) = manager.airPlayState,
               (!effectiveImmersiveFullscreen || isHoveringStage) {
                VStack {
                    HStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6.5, height: 6.5)
                            Text(stream.deviceName)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                            if let res = stream.resolutionText {
                                Text("· \(res)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                            if let fps = stream.fps {
                                Text("· \(fps)fps")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(12)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if isHoveringStage {
                streamingFloatingControlDock {
                    if let snapshot = manager.captureActiveFrameImage() {
                        onSendToExamCrop?(snapshot)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            withAnimation(XiaoyaMotion.panel) {
                isImmersiveFullscreen.toggle()
            }
        }
        .onHover { hovering in
            withAnimation(XiaoyaMotion.micro) {
                isHoveringStage = hovering
            }
        }
    }

    private func streamingStage(image: NSImage) -> some View {
        ZStack {
            Color.black.opacity(effectiveImmersiveFullscreen ? 1.0 : 0.92)

            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: manager.aspectMode == .fit ? .fit : .fill)
                .rotationEffect(.degrees(manager.rotationDegrees))
                .animation(XiaoyaMotion.micro, value: manager.rotationDegrees)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            // Hover floating control dock
            if isHoveringStage {
                streamingFloatingControlDock {
                    onSendToExamCrop?(image)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            withAnimation(XiaoyaMotion.panel) {
                isImmersiveFullscreen.toggle()
            }
        }
        .onHover { hovering in
            withAnimation(XiaoyaMotion.micro) {
                isHoveringStage = hovering
            }
        }
    }

    private func streamingFloatingControlDock(onExamCropTap: @escaping () -> Void) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        isImmersiveFullscreen.toggle()
                    }
                } label: {
                    Label(
                        effectiveImmersiveFullscreen ? "退出全屏" : "沉浸全屏",
                        systemImage: effectiveImmersiveFullscreen
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right"
                    )
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, isSelected: effectiveImmersiveFullscreen, shape: Capsule()))

                Button {
                    manager.rotateClockwise()
                } label: {
                    Label("旋转 90°", systemImage: "rotate.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule()))

                Button {
                    manager.toggleAspectMode()
                } label: {
                    Label(manager.aspectMode.title, systemImage: manager.aspectMode.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule()))

                if onSendToExamCrop != nil {
                    Button(action: onExamCropTap) {
                        Label("送到试卷切图", systemImage: "sparkles.rectangle.stack")
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(XiaoyaChipButtonStyle(accent: accent, isSelected: true, shape: Capsule()))
                }

                Button {
                    manager.copyCurrentFrameToClipboard()
                } label: {
                    Label("截屏复制", systemImage: "camera.viewfinder")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: accent, shape: Capsule()))

                Button {
                    manager.disconnectCurrentStream()
                } label: {
                    Label("断开", systemImage: "xmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(XiaoyaChipButtonStyle(accent: .red, shape: Capsule()))
            }
            .padding(8)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
            .padding(.bottom, 16)
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}
