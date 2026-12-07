import AppKit
import SwiftUI
import XiaoyaPlatform

@MainActor
private struct InitialSetupSheetView: View {
    let onComplete: (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void

    @State private var pin1 = ""
    @State private var pin2 = ""
    @State private var kioskEnabledByDefault = true
    @State private var errorMessage = ""
    @State private var isSaving = false
    @FocusState private var focusedField: Field?

    private enum Field { case pin1, pin2 }

    private var canSubmit: Bool {
        !isSaving && pin1.count >= 6 && pin2.count >= 6
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color(red: 0.16, green: 0.56, blue: 0.43).opacity(0.05))
                .ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.16, green: 0.56, blue: 0.43).opacity(0.14))
                        .frame(width: 58, height: 58)
                    Image(systemName: "leaf.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.56, blue: 0.43))
                }
                .xiaoyaLiquidGlass(in: Circle())

                VStack(spacing: 6) {
                    Text("欢迎使用小芽学习桌面")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Color(red: 0.10, green: 0.18, blue: 0.15))
                    Text("首次打开请先设置家长 PIN（至少 6 位），用于进入家长控制中心与退出全屏学习模式。无需运行任何终端脚本。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(red: 0.34, green: 0.43, blue: 0.40))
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
                        onSubmit: submit
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("默认启动模式")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 0.34, green: 0.43, blue: 0.40))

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

                Button(action: submit) {
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().controlSize(.small)
                        }
                        Text(isSaving ? "正在保存加密配置…" : "完成设置并进入桌面")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        canSubmit
                            ? Color(red: 0.16, green: 0.56, blue: 0.43)
                            : Color(red: 0.16, green: 0.56, blue: 0.43).opacity(0.42),
                        in: Capsule()
                    )
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
            }
            .padding(26)
        }
        .frame(width: 460, height: 470)
        .onAppear {
            focusedField = .pin1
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
                .foregroundStyle(Color(red: 0.34, green: 0.43, blue: 0.40))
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
                focusedField == field
                    ? Color(red: 0.16, green: 0.56, blue: 0.43).opacity(0.70)
                    : Color.black.opacity(0.10),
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
        let accent = Color(red: 0.16, green: 0.56, blue: 0.43)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? accent : Color(red: 0.34, green: 0.43, blue: 0.40))
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.10, green: 0.18, blue: 0.15))
                        .lineLimit(1)
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.34, green: 0.43, blue: 0.40))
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

    private func submit() {
        let trimmed1 = pin1
        let trimmed2 = pin2
        guard trimmed1.count >= 6 else {
            errorMessage = "家长 PIN 至少需要 6 位字符。"
            return
        }
        guard trimmed1.utf8.count <= ParentPinVerifier.maxPINBytes else {
            errorMessage = "家长 PIN 长度不能超过 128 字节。"
            return
        }
        guard trimmed1 == trimmed2 else {
            errorMessage = "两次输入的 PIN 不一致，请重新核对。"
            return
        }
        isSaving = true
        errorMessage = ""
        do {
            try onComplete(trimmed1, kioskEnabledByDefault)
        } catch {
            isSaving = false
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

@MainActor
final class InitialSetupSheetController: NSViewController {
    private let onComplete: (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void

    init(onComplete: @escaping (_ pin: String, _ kioskEnabledByDefault: Bool) throws -> Void) {
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func loadView() {
        let hosting = NSHostingController(rootView: InitialSetupSheetView(onComplete: onComplete))
        addChild(hosting)
        hosting.view.frame = NSRect(x: 0, y: 0, width: 460, height: 470)
        self.view = hosting.view
    }
}
