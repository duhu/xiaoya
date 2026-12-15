import SwiftUI
import XiaoyaCore

// MARK: - Parent Control Center Dynamic Accent Environment

private struct XiaoyaParentAccentKey: EnvironmentKey {
    static let defaultValue: Color = Color(red: 0.078, green: 0.467, blue: 0.345)
}

extension EnvironmentValues {
    /// Dynamic desktop accent propagated from `HostWindowController` into all ParentUI sheets & sections.
    var xiaoyaParentAccent: Color {
        get { self[XiaoyaParentAccentKey.self] }
        set { self[XiaoyaParentAccentKey.self] = newValue }
    }
}

// MARK: - Unified ParentUI Morning-Paper Backdrop & Section Card

struct ParentSheetBackdrop: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
            XiaoyaPalette.luminousStageGradient
        }
        .ignoresSafeArea()
    }
}

struct ParentSectionCard<Trailing: View, Content: View>: View {
    let title: String
    var footer: String? = nil
    private let trailing: () -> Trailing
    private let content: () -> Content

    init(
        title: String,
        footer: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.trailing = trailing
        self.content = content
    }

    init(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) where Trailing == EmptyView {
        self.title = title
        self.footer = footer
        self.trailing = { EmptyView() }
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(XiaoyaType.rounded(14, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .padding(.leading, 14)
                Spacer(minLength: 8)
                trailing()
            }

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    XiaoyaPalette.cardSurface.opacity(0.92),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .shadow(color: Color.black.opacity(0.03), radius: 8, y: 2)

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .padding(.leading, 14)
            }
        }
    }
}

// MARK: - Shared Input Monitoring Permission Banner

struct ParentInputMonitoringBanner: View {
    let title: String
    let message: String
    let onRequestPermission: () -> Void
    let onOpenSettings: () -> Void

    @Environment(\.xiaoyaParentAccent) private var accent

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                    Text(title)
                        .font(XiaoyaType.rounded(14, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                Text(message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button("请求授权", action: onRequestPermission)
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button("系统设置", action: onOpenSettings)
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            XiaoyaPalette.statusAmber.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(XiaoyaPalette.statusAmber.opacity(0.24), lineWidth: 0.9)
        )
    }
}

// MARK: - Wrapping Flow Layout for Built-in Shortcut Chips

struct ParentFlowLayout: Layout {
    var spacing: CGFloat = 10
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + rowSpacing
                rowHeight = 0
            }
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            totalWidth = max(totalWidth, currentX - spacing)
        }
        return CGSize(width: min(totalWidth, maxWidth), height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + rowSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Parent-Friendly Localized Copy Helpers

enum ParentPinSaveError: LocalizedError {
    case invalidPin

    var errorDescription: String? {
        switch self {
        case .invalidPin:
            return "家长 PIN 长度需在 6–128 字节之间，请重新输入。"
        }
    }
}

enum ParentLocalizedStatus {
    static func launchAgentLabel(_ rawStatus: String) -> String {
        switch rawStatus.lowercased() {
        case "enabled":
            return "已启用守护"
        case "requiresapproval":
            return "待系统登录项批准"
        case "notregistered":
            return "未注册"
        case "notfound":
            return "未检测到守护进程"
        case "unavailable":
            return "当前环境不可用"
        default:
            return rawStatus
        }
    }

    static func policySourceLabel(_ rawSource: String) -> String {
        switch rawSource.lowercased() {
        case "admin":
            return "管理员只读策略（/Library）"
        case "user":
            return "当前账号本地偏好"
        case "default", "defaults":
            return "默认配置"
        default:
            return rawSource
        }
    }
}
