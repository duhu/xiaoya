import SwiftUI
import XiaoyaCore

// MARK: - Desktop Widget Environment Keys (Lifecycle Pause + Adaptive Glass Ink)

private struct XiaoyaDesktopStageActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

private struct XiaoyaWidgetPrimaryInkKey: EnvironmentKey {
    static let defaultValue: Color = XiaoyaPalette.ink
}

private struct XiaoyaWidgetSecondaryInkKey: EnvironmentKey {
    static let defaultValue: Color = XiaoyaPalette.secondaryInk
}

private struct XiaoyaWidgetIsDarkGlassKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// `false` when the desktop widget stage is fully occluded by a full-screen app window,
    /// full-screen media viewer, immersive focus mode, or full-screen rest alarm.
    /// Remains `true` while floating (non-fullscreen) windows are open so visible desktop clocks/timers keep ticking.
    var xiaoyaDesktopStageActive: Bool {
        get { self[XiaoyaDesktopStageActiveKey.self] }
        set { self[XiaoyaDesktopStageActiveKey.self] = newValue }
    }

    /// Adaptive primary ink synced with global glass tone (`light` / `clear` / `dark`) & user text tone preference.
    var xiaoyaWidgetPrimaryInk: Color {
        get { self[XiaoyaWidgetPrimaryInkKey.self] }
        set { self[XiaoyaWidgetPrimaryInkKey.self] = newValue }
    }

    /// Adaptive secondary ink synced with global glass tone.
    var xiaoyaWidgetSecondaryInk: Color {
        get { self[XiaoyaWidgetSecondaryInkKey.self] }
        set { self[XiaoyaWidgetSecondaryInkKey.self] = newValue }
    }

    /// `true` when global desktop `glassTone == "dark"` so inner chips/inputs swap to dark-glass translucent fills.
    var xiaoyaWidgetIsDarkGlass: Bool {
        get { self[XiaoyaWidgetIsDarkGlassKey.self] }
        set { self[XiaoyaWidgetIsDarkGlassKey.self] = newValue }
    }
}

// MARK: - Unified Desktop Widget Surface & Card Shell

enum XiaoyaWidgetMetrics {
    static let cornerRadius: CGFloat = 24
    static let editBorderRadius: CGFloat = 24
}

enum XiaoyaWidgetSurface: String {
    case glass
    case clear

    init(setting: String?) {
        switch setting?.lowercased() {
        case "clear":
            self = .clear
        default:
            self = .glass
        }
    }
}

/// Unified Liquid Glass card shell shared across desktop widgets.
/// Guarantees consistent 24pt corners, specular rim lighting, and adaptive dark-glass ink propagation.
struct XiaoyaWidgetCardShell<Content: View>: View {
    let surface: XiaoyaWidgetSurface
    let clipContent: Bool
    private let content: () -> Content

    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass

    init(
        surface: XiaoyaWidgetSurface = .glass,
        clipContent: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.surface = surface
        self.clipContent = clipContent
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: XiaoyaWidgetMetrics.cornerRadius, style: .continuous)
        Group {
            if surface == .glass {
                let framed = content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .xiaoyaLiquidGlass(in: shape)
                    .overlay(
                        shape.strokeBorder(
                            isDarkGlass
                                ? LinearGradient(
                                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                : XiaoyaPalette.specularRim,
                            lineWidth: 0.85
                        )
                        .allowsHitTesting(false)
                    )
                if clipContent {
                    framed.clipShape(shape)
                } else {
                    framed
                }
            } else {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Unified subtle pill button style for desktop widget edit-mode & hover utility actions.
struct XiaoyaWidgetActionPillStyle: ButtonStyle {
    var accent: Color? = nil
    var isSelected: Bool = false

    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let activeAccent = accent ?? XiaoyaPalette.ink
        let fillColor: Color = {
            if isSelected {
                return activeAccent.opacity(isDarkGlass ? 0.30 : 0.16)
            }
            if isHovered {
                return isDarkGlass ? Color.white.opacity(0.18) : Color.white.opacity(0.74)
            }
            return isDarkGlass ? Color.white.opacity(0.10) : Color.white.opacity(0.56)
        }()

        return configuration.label
            .font(XiaoyaType.rounded(13.5, weight: .semibold))
            .foregroundStyle(isSelected ? activeAccent : (isDarkGlass ? Color.white.opacity(0.92) : XiaoyaPalette.ink))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(fillColor, in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? activeAccent.opacity(0.45) : Color.white.opacity(isDarkGlass ? 0.22 : 0.65),
                    lineWidth: 0.85
                )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .onHover { hovering in
                isHovered = hovering
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onDisappear {
                if isHovered {
                    isHovered = false
                    NSCursor.pop()
                }
            }
    }
}

// MARK: - Single-Source Built-In Desktop Widget Registry

struct XiaoyaBuiltInWidgetDescriptor: Identifiable {
    let type: String
    let title: String
    let subtitle: String
    let symbol: String
    let defaultSettings: [String: JSONValue]

    var id: String { type }
}

enum XiaoyaDesktopWidgetRegistry {
    static let builtInWidgets: [XiaoyaBuiltInWidgetDescriptor] = [
        XiaoyaBuiltInWidgetDescriptor(
            type: "clock",
            title: "时钟",
            subtitle: "极简数字 / 玻璃翻页钟 / 瑞士机械表盘（16×8）",
            symbol: "clock.fill",
            defaultSettings: [
                "showGreeting": .bool(true),
                "clockStyle": .string("digital"),
                "surface": .string("glass"),
                "showSeconds": .bool(false),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "timer",
            title: "专注时钟",
            subtitle: "倒计时 / 正计时 · 全屏暗场沉浸走时与彩虹复盘",
            symbol: "timer",
            defaultSettings: [
                "mode": .string("countdown"),
                "defaultMinutes": .number(25),
                "shortBreakMinutes": .number(5),
                "longBreakMinutes": .number(15),
                "focusTag": .string("专注学习"),
                "surface": .string("glass"),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "qt-timer",
            title: "拟物双盘闹钟",
            subtitle: "实物同款展示：左侧认表教学钟 + 右侧 60 分钟可视扇形旋钮",
            symbol: "clock.badge.checkmark.fill",
            defaultSettings: [
                "alarmEnabled": .bool(true),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "my-tree",
            title: "我的小树",
            subtitle: "无框盆栽小树，与小森林同步成长，右键菜单可喂星与设置",
            symbol: "tree.fill",
            defaultSettings: [
                "surface": .string("clear"),
                "showBadge": .bool(true),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "hanzi-helper",
            title: "问生字",
            subtitle: "桌面直接语音或打字查汉字标准笔顺（18×12）",
            symbol: "character.book.closed.fill",
            defaultSettings: [
                "surface": .string("glass"),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "word-helper",
            title: "查单词",
            subtitle: "桌面直接语音或打字中英查单词、看自然拼读（18×12）",
            symbol: "text.book.closed.fill",
            defaultSettings: [
                "surface": .string("glass"),
            ]
        ),
        XiaoyaBuiltInWidgetDescriptor(
            type: "today-tasks",
            title: "今日任务",
            subtitle: "勾选完成学习任务或一键进入应用（20×16）",
            symbol: "checklist",
            defaultSettings: [
                "surface": .string("glass"),
            ]
        ),
    ]

    static func descriptor(for type: String) -> XiaoyaBuiltInWidgetDescriptor? {
        builtInWidgets.first { $0.type == type }
    }

    static func defaultSettings(for type: String) -> [String: JSONValue] {
        descriptor(for: type)?.defaultSettings ?? ["surface": .string("glass")]
    }
}
