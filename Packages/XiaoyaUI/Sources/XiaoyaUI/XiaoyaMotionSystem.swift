import AppKit
import SwiftUI

// MARK: - Xiaoya Motion System (Unified Reusable Tokens & Interactive Button Styles)

/// 小芽学习桌面统一动效令牌（参考 docs/小芽动效与交互规范.md）。
public enum XiaoyaMotion {
    /// 悬停态、背景/描边高亮、图标微动（克制干脆、无多余抖动）
    public static let micro: Animation = .spring(response: 0.20, dampingFraction: 0.82)

    /// 按压回弹（轻度果冻触感，儿童友好）
    public static let press: Animation = .spring(response: 0.16, dampingFraction: 0.68)

    /// 顶部浮层菜单、控制中心子页、Popover 进出场
    public static let panel: Animation = .spring(response: 0.26, dampingFraction: 0.84)

    /// Dock 图标弹起、糖果窗控、大饼情绪反馈等趣味微动效
    public static let playful: Animation = .spring(response: 0.30, dampingFraction: 0.64)

    /// 壁纸/主题色柔和渐变
    public static let ambient: Animation = .easeInOut(duration: 0.42)

    /// 减弱动态效果（Reduce Motion）时的安全降级动画
    public static let reduced: Animation = .easeOut(duration: 0.12)

    public static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reduced : animation
    }
}

// MARK: - Leak-Free macOS Pointing Hand Cursor Modifier

private struct XiaoyaPointerHoverModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    let enabled: Bool
    let onHoverChanged: ((Bool) -> Void)?

    @State private var hasPushedCursor = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                let active = hovering && enabled && isEnabled
                onHoverChanged?(active)
                updateCursor(shouldPush: active)
            }
            .onChange(of: isEnabled) { _, newValue in
                if !newValue {
                    onHoverChanged?(false)
                    updateCursor(shouldPush: false)
                }
            }
            .onChange(of: enabled) { _, newValue in
                if !newValue {
                    onHoverChanged?(false)
                    updateCursor(shouldPush: false)
                }
            }
            .onDisappear {
                updateCursor(shouldPush: false)
            }
    }

    private func updateCursor(shouldPush: Bool) {
        if shouldPush && !hasPushedCursor {
            hasPushedCursor = true
            NSCursor.pointingHand.push()
        } else if !shouldPush && hasPushedCursor {
            hasPushedCursor = false
            NSCursor.pop()
        }
    }
}

public extension View {
    /// macOS 安全手型光标修饰器：自动处理禁用与视图销毁时的 `NSCursor.pop()`，防止光标残留。
    func xiaoyaPointerHover(enabled: Bool = true, onHoverChanged: ((Bool) -> Void)? = nil) -> some View {
        modifier(XiaoyaPointerHoverModifier(enabled: enabled, onHoverChanged: onHoverChanged))
    }
}

// MARK: - 1. Top Bar Glass Pill ButtonStyle

/// 顶部栏胶囊按钮样式（如「学习工具」「成长空间」「控制中心」「添加组件」「完成编辑」）。
/// 提供悬停提亮 + 柔和描边 + 轻抬 + 按压回弹 + 激活态染色 + 手型光标。
public struct XiaoyaTopBarPillButtonStyle: ButtonStyle {
    public let accent: Color
    public var isActive: Bool = false
    public var baseTint: Color? = nil

    public init(accent: Color, isActive: Bool = false, baseTint: Color? = nil) {
        self.accent = accent
        self.isActive = isActive
        self.baseTint = baseTint
    }

    public func makeBody(configuration: Configuration) -> some View {
        TopBarPillBody(
            configuration: configuration,
            accent: accent,
            isActive: isActive,
            baseTint: baseTint
        )
    }

    private struct TopBarPillBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        let configuration: Configuration
        let accent: Color
        let isActive: Bool
        let baseTint: Color?

        @State private var isHovered = false

        private var resolvedTint: Color? {
            if let baseTint {
                return configuration.isPressed
                    ? baseTint.opacity(1.2)
                    : (isHovered ? baseTint.opacity(1.1) : baseTint)
            }
            if isActive {
                return accent.opacity(configuration.isPressed ? 0.34 : (isHovered ? 0.32 : 0.26))
            }
            if configuration.isPressed {
                return accent.opacity(0.22)
            }
            if isHovered {
                return accent.opacity(0.14)
            }
            return nil
        }

        private var scale: CGFloat {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.955 }
            if isHovered { return 1.035 }
            return 1.0
        }

        private var yOffset: CGFloat {
            guard !reduceMotion, isEnabled else { return 0 }
            if configuration.isPressed { return 0.5 }
            if isHovered { return -0.8 }
            return 0
        }

        var body: some View {
            configuration.label
                .contentShape(Capsule())
                .xiaoyaLiquidGlass(in: Capsule(), tint: resolvedTint, interactive: true)
                .overlay(
                    Capsule()
                        .fill(Color.white.opacity(isHovered && !configuration.isPressed ? 0.16 : 0.0))
                        .allowsHitTesting(false)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isActive
                                ? accent.opacity(isHovered ? 0.65 : 0.50)
                                : (isHovered ? Color.white.opacity(0.75) : Color.clear),
                            lineWidth: isActive ? 1.25 : 1.0
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: (isActive ? accent : Color.black).opacity(isHovered ? 0.16 : (isActive ? 0.10 : 0.0)),
                    radius: isHovered ? 9 : 4,
                    y: isHovered ? 3 : 1
                )
                .scaleEffect(scale)
                .offset(y: yOffset)
                .opacity(isEnabled ? 1.0 : 0.48)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isActive)
                .xiaoyaPointerHover(enabled: isEnabled) { hovering in
                    isHovered = hovering
                }
        }
    }
}

// MARK: - 2. Floating Menu Action Row ButtonStyle

/// 浮层菜单行按钮样式（如学习工具项、成长空间项、控制中心入口行、添加组件行）。
public struct XiaoyaMenuRowButtonStyle: ButtonStyle {
    public let accent: Color
    public var cornerRadius: CGFloat = 11
    public var baseFillOpacity: Double = 0.045
    public var subtleHover = false

    public init(accent: Color, cornerRadius: CGFloat = 11, baseFillOpacity: Double = 0.045, subtleHover: Bool = false) {
        self.accent = accent
        self.cornerRadius = cornerRadius
        self.baseFillOpacity = baseFillOpacity
        self.subtleHover = subtleHover
    }

    public func makeBody(configuration: Configuration) -> some View {
        MenuRowBody(
            configuration: configuration,
            accent: accent,
            cornerRadius: cornerRadius,
            baseFillOpacity: baseFillOpacity,
            subtleHover: subtleHover
        )
    }

    private struct MenuRowBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        let configuration: Configuration
        let accent: Color
        let cornerRadius: CGFloat
        let baseFillOpacity: Double
        let subtleHover: Bool

        @State private var isHovered = false

        private var shape: RoundedRectangle {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        }

        private var backgroundColor: Color {
            guard isEnabled else { return Color.primary.opacity(baseFillOpacity) }
            if configuration.isPressed { return accent.opacity(0.19) }
            if isHovered { return subtleHover ? XiaoyaPalette.ink.opacity(0.035) : accent.opacity(0.12) }
            return Color.primary.opacity(baseFillOpacity)
        }

        private var borderColor: Color {
            guard isEnabled else { return .clear }
            if configuration.isPressed { return accent.opacity(0.36) }
            if isHovered && !subtleHover { return accent.opacity(0.24) }
            return .clear
        }

        var body: some View {
            configuration.label
                .background(backgroundColor, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
                .contentShape(shape)
                .scaleEffect(!subtleHover && !reduceMotion && isEnabled ? (configuration.isPressed ? 0.978 : (isHovered ? 1.01 : 1.0)) : 1.0)
                .offset(x: !subtleHover && !reduceMotion && isEnabled && isHovered && !configuration.isPressed ? 1.5 : 0)
                .opacity(isEnabled ? 1.0 : 0.52)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { hovering in
                    isHovered = hovering
                }
        }
    }
}

// MARK: - 3. Interactive Tile / Card ButtonStyle

/// 控制中心磁贴与卡片按钮样式（如「编辑桌面」「家长入口」「预设壁纸卡片」）。
public struct XiaoyaInteractiveTileButtonStyle: ButtonStyle {
    public let accent: Color
    public var isActive: Bool = false
    public var cornerRadius: CGFloat = 13

    public init(accent: Color, isActive: Bool = false, cornerRadius: CGFloat = 13) {
        self.accent = accent
        self.isActive = isActive
        self.cornerRadius = cornerRadius
    }

    public func makeBody(configuration: Configuration) -> some View {
        TileBody(
            configuration: configuration,
            accent: accent,
            isActive: isActive,
            cornerRadius: cornerRadius
        )
    }

    private struct TileBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        let configuration: Configuration
        let accent: Color
        let isActive: Bool
        let cornerRadius: CGFloat

        @State private var isHovered = false

        private var shape: RoundedRectangle {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        }

        private var fillColor: Color {
            if isActive {
                return accent.opacity(configuration.isPressed ? 0.28 : (isHovered ? 0.24 : 0.18))
            }
            if configuration.isPressed {
                return accent.opacity(0.16)
            }
            if isHovered {
                return accent.opacity(0.11)
            }
            return Color.primary.opacity(0.055)
        }

        var body: some View {
            configuration.label
                .background(fillColor, in: shape)
                .overlay(
                    shape.strokeBorder(
                        isActive
                            ? accent.opacity(0.75)
                            : (isHovered ? accent.opacity(0.30) : Color.clear),
                        lineWidth: isActive ? 1.4 : 1.0
                    )
                )
                .contentShape(shape)
                .shadow(
                    color: (isActive ? accent : Color.black).opacity(isHovered ? 0.12 : 0),
                    radius: isHovered ? 7 : 0,
                    y: isHovered ? 2.5 : 0
                )
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.965 : (isHovered ? 1.022 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1.0 : 0.50)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { hovering in
                    isHovered = hovering
                }
        }
    }
}

// MARK: - 4. Compact Chip / Icon / Swatch ButtonStyle

/// 紧凑型按钮样式（如主题选项胶囊、颜色圆点、窗口刷新按钮、返回按钮）。
public struct XiaoyaChipButtonStyle<S: InsettableShape>: ButtonStyle {
    public let accent: Color
    public var isSelected: Bool = false
    public var shape: S
    public var showBackground: Bool = true
    public var hoverScale: CGFloat = 1.05

    public init(accent: Color, isSelected: Bool = false, shape: S, showBackground: Bool = true, hoverScale: CGFloat = 1.05) {
        self.accent = accent
        self.isSelected = isSelected
        self.shape = shape
        self.showBackground = showBackground
        self.hoverScale = hoverScale
    }

    public func makeBody(configuration: Configuration) -> some View {
        ChipBody(
            configuration: configuration,
            accent: accent,
            isSelected: isSelected,
            shape: shape,
            showBackground: showBackground,
            hoverScale: hoverScale
        )
    }

    private struct ChipBody: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        let configuration: Configuration
        let accent: Color
        let isSelected: Bool
        let shape: S
        let showBackground: Bool
        let hoverScale: CGFloat

        @State private var isHovered = false

        private var fillColor: Color {
            guard showBackground else {
                if configuration.isPressed { return accent.opacity(0.14) }
                if isHovered { return Color.primary.opacity(0.07) }
                return .clear
            }
            if isSelected {
                return accent.opacity(configuration.isPressed ? 0.30 : (isHovered ? 0.27 : 0.22))
            }
            if configuration.isPressed {
                return accent.opacity(0.16)
            }
            if isHovered {
                return accent.opacity(0.11)
            }
            return Color.primary.opacity(0.07)
        }

        var body: some View {
            configuration.label
                .background(fillColor, in: shape)
                .overlay(
                    shape.strokeBorder(
                        isSelected
                            ? accent.opacity(0.85)
                            : (isHovered && showBackground ? accent.opacity(0.32) : Color.clear),
                        lineWidth: isSelected ? 1.3 : 1.0
                    )
                )
                .contentShape(shape)
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.94 : (isHovered ? hoverScale : 1.0)) : 1.0)
                .opacity(isEnabled ? 1.0 : 0.45)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
                .xiaoyaPointerHover(enabled: isEnabled) { hovering in
                    isHovered = hovering
                }
        }
    }
}
