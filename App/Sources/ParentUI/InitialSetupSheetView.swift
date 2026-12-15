import AppKit
import SwiftUI
import XiaoyaPlatform

@MainActor
private struct InitialSetupSheetView: View {
    let pairingClient: PlatformPairingClient
    let accent: Color
    let onSavePinAndMode: (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void
    let onFinish: (_ kioskEnabledByDefault: Bool) -> Void

    @State private var step = 1
    @State private var pin1 = ""
    @State private var pin2 = ""
    @State private var kioskEnabledByDefault = true
    @State private var isPaired = false
    @State private var errorMessage = ""
    @State private var isSaving = false
    @FocusState private var focusedField: Field?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case pin1, pin2 }

    private var canAdvanceStep1: Bool {
        !isSaving && pin1.count >= 6 && pin2.count >= 6
    }

    var body: some View {
        ZStack {
            ParentSheetBackdrop()

            VStack(spacing: 16) {
                // Step indicator (all >= 13pt eye-care compliant)
                HStack(spacing: 8) {
                    stepPill(index: 1, title: "1. 家长 PIN 与模式")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    stepPill(index: 2, title: "2. 连接家庭后台")
                }

                if step == 1 {
                    step1Content
                } else {
                    step2Content
                }
            }
            .padding(24)
        }
        .frame(width: 560, height: 580)
        .environment(\.xiaoyaParentAccent, accent)
        .onAppear {
            focusedField = .pin1
        }
    }

    private func stepPill(index: Int, title: String) -> some View {
        let active = step == index
        let done = step > index
        return HStack(spacing: 5) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13.5))
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(XiaoyaType.rounded(13.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5.5)
        .background(active ? accent.opacity(0.13) : XiaoyaPalette.cardSurface.opacity(0.75), in: Capsule())
        .overlay(
            Capsule().strokeBorder(active ? accent.opacity(0.28) : XiaoyaPalette.hairline, lineWidth: 0.85)
        )
    }

    private var step1Content: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(accent.opacity(0.13))
                    .frame(width: 38, height: 38)
                Image(systemName: "leaf.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(spacing: 6) {
                Text("欢迎使用小芽学习桌面")
                    .font(XiaoyaType.rounded(20, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("先设置至少 6 位家长 PIN（用于保护本机家长设置与学习模式），无需运行任何终端脚本。")
                    .font(.system(size: 14))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                pinField(
                    title: "设置家长 PIN（至少 6 位）",
                    text: $pin1,
                    field: .pin1,
                    onSubmit: { focusedField = .pin2 }
                )
                pinField(
                    title: "再次输入确认",
                    text: $pin2,
                    field: .pin2,
                    onSubmit: advanceFromStep1
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("默认启动模式")
                    .font(XiaoyaType.rounded(14, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                HStack(spacing: 10) {
                    modeOptionCard(
                        title: "全屏学习模式（推荐）",
                        subtitle: "隐藏程序坞与菜单栏，减少干扰",
                        icon: "rectangle.inset.filled",
                        selected: kioskEnabledByDefault
                    ) {
                        kioskEnabledByDefault = true
                    }
                    modeOptionCard(
                        title: "窗口模式",
                        subtitle: "保留普通 macOS 窗口与菜单栏",
                        icon: "macwindow",
                        selected: !kioskEnabledByDefault
                    ) {
                        kioskEnabledByDefault = false
                    }
                }
            }

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 0)

            Button(action: advanceFromStep1) {
                HStack(spacing: 6) {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    }
                    Text(isSaving ? "正在保存安全配置…" : "下一步：连接家庭后台")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .disabled(!canAdvanceStep1)
        }
    }

    private var step2Content: some View {
        VStack(spacing: 14) {
            VStack(spacing: 5) {
                Text("连接小芽家庭后台")
                    .font(XiaoyaType.rounded(19, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("登录家庭账号后，自动同步后台配置的学习应用、AI 模型、成长足迹与客户端在线更新（也可稍后再连）。")
                    .font(.system(size: 14))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView(.vertical, showsIndicators: true) {
                PlatformPairingView(client: pairingClient) { paired in
                    isPaired = paired
                }
                .background(
                    XiaoyaPalette.cardSurface.opacity(0.92),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                )
            }

            HStack(spacing: 10) {
                Button("上一步") {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                        step = 1
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                if isPaired {
                    Button {
                        onFinish(kioskEnabledByDefault)
                    } label: {
                        Text("完成设置并进入桌面")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                } else {
                    Button {
                        onFinish(kioskEnabledByDefault)
                    } label: {
                        Text("暂不连接，先进入桌面")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                }
            }
        }
    }

    private func pinField(
        title: String,
        text: Binding<String>,
        field: Field,
        onSubmit: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 14))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            SecureField(title, text: text)
                .textFieldStyle(.plain)
                .font(XiaoyaType.rounded(15, weight: .medium))
                .focused($focusedField, equals: field)
                .onSubmit(onSubmit)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10.5)
        .background(XiaoyaPalette.cardSurface.opacity(0.92), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                focusedField == field ? accent.opacity(0.70) : XiaoyaPalette.strongHairline,
                lineWidth: focusedField == field ? 1.4 : 1.0
            )
        )
    }

    private func modeOptionCard(
        title: String,
        subtitle: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? accent : XiaoyaPalette.secondaryInk)
                    Text(title)
                        .font(XiaoyaType.rounded(14.5, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .lineLimit(1)
                }
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                selected ? accent.opacity(0.10) : XiaoyaPalette.cardSurface.opacity(0.88),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? accent : XiaoyaPalette.hairline, lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func advanceFromStep1() {
        guard pin1.count >= 6 else {
            errorMessage = "家长 PIN 至少需要 6 位字符。"
            return
        }
        guard pin1.utf8.count <= ParentPinVerifier.maxPINBytes else {
            errorMessage = "家长 PIN 长度不能超过 128 字节。"
            return
        }
        guard pin1 == pin2 else {
            errorMessage = "两次输入的 PIN 不一致，请重新核对。"
            return
        }
        isSaving = true
        errorMessage = ""
        do {
            try onSavePinAndMode(pin1, kioskEnabledByDefault)
            isSaving = false
            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                step = 2
            }
        } catch {
            isSaving = false
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

@MainActor
final class InitialSetupSheetController: NSViewController {
    private let pairingClient: PlatformPairingClient
    private let accent: Color
    private let onSavePinAndMode: (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void
    private let onFinish: (_ kioskEnabledByDefault: Bool) -> Void

    init(
        pairingClient: PlatformPairingClient,
        accent: Color = Color(red: 0.078, green: 0.467, blue: 0.345),
        onSavePinAndMode: @escaping (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void,
        onFinish: @escaping (_ kioskEnabledByDefault: Bool) -> Void
    ) {
        self.pairingClient = pairingClient
        self.accent = accent
        self.onSavePinAndMode = onSavePinAndMode
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let hosting = NSHostingController(
            rootView: InitialSetupSheetView(
                pairingClient: pairingClient,
                accent: accent,
                onSavePinAndMode: onSavePinAndMode,
                onFinish: onFinish
            )
        )
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 560, height: 580)
        self.view = hosting.view
    }
}
