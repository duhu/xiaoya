import AppKit
import SwiftUI

// MARK: - Xiaoya Motion System (Unified Reusable Tokens & Interactive Button Styles)

/// 小芽学习桌面统一动效令牌。
enum XiaoyaMotion {
    /// 悬停态、背景/描边高亮、图标微动（克制干脆、无多余抖动）
    static let micro: Animation = .spring(response: 0.20, dampingFraction: 0.82)

    /// 按压回弹（轻度果冻触感，儿童友好）
    static let press: Animation = .spring(response: 0.16, dampingFraction: 0.68)

    /// Dock 图标弹起、糖果窗控、大饼情绪反馈等趣味微动效
    static let playful: Animation = .spring(response: 0.30, dampingFraction: 0.64)

    /// 减弱动态效果（Reduce Motion）时的安全降级动画
    static let reduced: Animation = .easeOut(duration: 0.12)

    static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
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

extension View {
    /// macOS 安全手型光标修饰器：自动处理禁用与视图销毁时的 `NSCursor.pop()`，防止光标残留。
    func xiaoyaPointerHover(enabled: Bool = true, onHoverChanged: ((Bool) -> Void)? = nil) -> some View {
        modifier(XiaoyaPointerHoverModifier(enabled: enabled, onHoverChanged: onHoverChanged))
    }
}

// MARK: - Compact Chip / Icon / Swatch ButtonStyle

/// 紧凑型按钮样式（如主题选项胶囊、颜色圆点、窗口刷新按钮、返回按钮）。
struct XiaoyaChipButtonStyle<S: InsettableShape>: ButtonStyle {
    let accent: Color
    var isSelected: Bool = false
    var shape: S
    var showBackground: Bool = true
    var hoverScale: CGFloat = 1.05

    func makeBody(configuration: Configuration) -> some View {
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
