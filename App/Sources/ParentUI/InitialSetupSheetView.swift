import AppKit
import SwiftUI
import XiaoyaPlatform

@MainActor
private struct InitialSetupSheetView: View {
    let pairingClient: PlatformPairingClient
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

    private enum Field { case pin1, pin2 }

    private let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
    private let ink = Color(red: 0.10, green: 0.18, blue: 0.15)
    private let muted = Color(red: 0.34, green: 0.43, blue: 0.40)

    private var canAdvanceStep1: Bool {
        !isSaving && pin1.count >= 6 && pin2.count >= 6
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(accent.opacity(0.05))
                .ignoresSafeArea()

            VStack(spacing: 16) {
                // Step indicator
                HStack(spacing: 8) {
                    stepPill(index: 1, title: "1. 家长 PIN 与模式")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(muted.opacity(0.6))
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
        .frame(width: 500, height: 500)
        .onAppear {
            focusedField = .pin1
        }
    }

    private func stepPill(index: Int, title: String) -> some View {
        let active = step == index
        let done = step > index
        return HStack(spacing: 4) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? accent : muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(active ? accent.opacity(0.12) : Color.white.opacity(0.55), in: Capsule())
    }

    private var step1Content: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.14))
                    .frame(width: 52, height: 52)
                Image(systemName: "leaf.circle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .xiaoyaLiquidGlass(in: Circle())

            VStack(spacing: 5) {
                Text("欢迎使用小芽学习桌面")
                    .font(.system(size: 18.5, weight: .bold))
                    .foregroundStyle(ink)
                Text("先设置至少 6 位家长 PIN（用于进入家长控制中心与退出全屏模式），无需运行任何终端脚本。")
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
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

            VStack(alignment: .leading, spacing: 7) {
                Text("默认启动模式")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)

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
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 0)

            Button(action: advanceFromStep1) {
                HStack(spacing: 6) {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    }
                    Text(isSaving ? "正在保存加密配置…" : "下一步：连接家庭后台")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    canAdvanceStep1 ? accent : accent.opacity(0.42),
                    in: Capsule()
                )
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(!canAdvanceStep1)
        }
    }

    private var step2Content: some View {
        VStack(spacing: 14) {
            VStack(spacing: 5) {
                Text("连接小芽家庭后台")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ink)
                Text("登录家庭账号后，自动同步后台配置的学习应用、AI 模型、成长足迹与客户端在线更新（也可稍后再连）。")
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView(.vertical, showsIndicators: false) {
                PlatformPairingView(client: pairingClient) { paired in
                    isPaired = paired
                }
                .background(Color.white.opacity(0.76), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.black.opacity(0.08)))
            }

            Button {
                onFinish(kioskEnabledByDefault)
            } label: {
                Text(isPaired ? "完成设置并进入桌面" : "暂不连接，先进入桌面")
                    .font(.system(size: 13, weight: isPaired ? .semibold : .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        isPaired ? accent : Color.white.opacity(0.76),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().stroke(isPaired ? Color.clear : Color.black.opacity(0.10))
                    )
                    .foregroundStyle(isPaired ? Color.white : ink)
            }
            .buttonStyle(.plain)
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
                .font(.system(size: 12.5))
                .foregroundStyle(muted)
            SecureField(title, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .focused($focusedField, equals: field)
                .onSubmit(onSubmit)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.80), in: Capsule())
        .overlay(
            Capsule().stroke(
                focusedField == field ? accent.opacity(0.70) : Color.black.opacity(0.10),
                lineWidth: 1.2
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
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? accent : muted)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(
                selected ? accent.opacity(0.10) : Color.white.opacity(0.68),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? accent : Color.black.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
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
            withAnimation(.easeInOut(duration: 0.2)) {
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
    private let onSavePinAndMode: (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void
    private let onFinish: (_ kioskEnabledByDefault: Bool) -> Void

    init(
        pairingClient: PlatformPairingClient,
        onSavePinAndMode: @escaping (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void,
        onFinish: @escaping (_ kioskEnabledByDefault: Bool) -> Void
    ) {
        self.pairingClient = pairingClient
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
                onSavePinAndMode: onSavePinAndMode,
                onFinish: onFinish
            )
        )
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 500, height: 500)
        self.view = hosting.view
    }
}
