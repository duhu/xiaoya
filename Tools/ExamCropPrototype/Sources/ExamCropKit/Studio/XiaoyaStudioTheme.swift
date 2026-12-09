import AppKit
import SwiftUI

// MARK: - Xiaoya Studio Visual Design System (Aligned with XiaoyaLauncher Desktop)
// Morning-Paper warm light aesthetic + Forest Green accent + adaptive Dark Mode + Liquid Glass + Spring Motion

public enum XiaoyaStudioPalette {
    // Adaptive warm-paper canvas & surfaces
    public static let canvasBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.075, green: 0.098, blue: 0.090, alpha: 1)
            : NSColor(srgbRed: 0.949, green: 0.969, blue: 0.953, alpha: 1) // #F2F7F3 Morning Paper
    })

    public static let cardSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.110, green: 0.141, blue: 0.129, alpha: 1)
            : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    })

    public static let cardSoftSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.133, green: 0.173, blue: 0.157, alpha: 1)
            : NSColor(srgbRed: 0.976, green: 0.988, blue: 0.978, alpha: 1) // #F9FCF9 Warm Paper Tint
    })

    public static let tutorBubbleSurface = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.125, green: 0.180, blue: 0.160, alpha: 1)
            : NSColor(srgbRed: 0.945, green: 0.980, blue: 0.961, alpha: 1) // Soft Sage Ivory
    })

    public static let stageMatSurface = Color(red: 0.075, green: 0.098, blue: 0.092) // Deep forest-charcoal for crisp paper contrast

    // Signature Xiaoya brand colors (identical to LiquidGlassThemeAndChrome & NativeHanziHelperView)
    public static let forestAccent = Color(red: 0.122, green: 0.478, blue: 0.361) // #1F7A5C
    public static let forestDeep = Color(red: 0.043, green: 0.431, blue: 0.310)   // #0B6E4F
    public static let forestLight = Color(red: 0.886, green: 0.961, blue: 0.918) // #E2F5EA
    public static let warmAmber = Color(red: 0.761, green: 0.427, blue: 0.122)   // #C26D1F
    public static let coralRed = Color(red: 0.863, green: 0.298, blue: 0.243)    // #DC4C3E

    public static let inkPrimary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.925, green: 0.961, blue: 0.945, alpha: 1)
            : NSColor(srgbRed: 0.078, green: 0.208, blue: 0.176, alpha: 1) // #14352D Deep Ink
    })

    public static let inkSecondary = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.612, green: 0.706, blue: 0.667, alpha: 1)
            : NSColor(srgbRed: 0.357, green: 0.455, blue: 0.412, alpha: 1) // #5B7469 Muted Sage
    })

    public static let sageBorder = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.204, green: 0.267, blue: 0.239, alpha: 1)
            : NSColor(srgbRed: 0.824, green: 0.890, blue: 0.843, alpha: 1) // #D2E3D7
    })
}

// MARK: - Motion Tokens (Aligned with docs/小芽动效与交互规范.md)

public enum XiaoyaStudioMotion {
    public static let micro: Animation = .spring(response: 0.20, dampingFraction: 0.82)
    public static let press: Animation = .spring(response: 0.16, dampingFraction: 0.68)
    public static let panel: Animation = .spring(response: 0.26, dampingFraction: 0.84)
    public static let playful: Animation = .spring(response: 0.30, dampingFraction: 0.64)
    public static let ambient: Animation = .easeInOut(duration: 0.42)
}

// MARK: - Liquid Glass Surface Modifier (macOS 26 Native + macOS 15 Graceful Fallback)

private struct XiaoyaStudioGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color
    let darkBackdrop: Bool
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let base = Glass.regular.tint(tint)
            content.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            content
                .background(
                    darkBackdrop ? AnyShapeStyle(Color.black.opacity(0.56)) : AnyShapeStyle(.ultraThinMaterial),
                    in: shape
                )
                .overlay(
                    shape.stroke(
                        darkBackdrop ? Color.white.opacity(0.18) : Color.white.opacity(0.65),
                        lineWidth: 1
                    )
                )
        }
    }
}

public extension View {
    func xiaoyaStudioGlass<S: Shape>(
        in shape: S,
        tint: Color = Color.white.opacity(0.18),
        darkBackdrop: Bool = false,
        interactive: Bool = false
    ) -> some View {
        modifier(XiaoyaStudioGlassModifier(shape: shape, tint: tint, darkBackdrop: darkBackdrop, interactive: interactive))
    }

    func xiaoyaStudioCard(cornerRadius: CGFloat = 20) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(XiaoyaStudioPalette.cardSurface, in: shape)
            .overlay(shape.stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 14, y: 5)
    }

    func xiaoyaStudioPointerHover(enabled: Bool = true) -> some View {
        modifier(XiaoyaStudioPointerHoverModifier(enabled: enabled))
    }
}

private struct XiaoyaStudioPointerHoverModifier: ViewModifier {
    let enabled: Bool
    @State private var isPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                guard enabled else {
                    if isPushed {
                        NSCursor.pop()
                        isPushed = false
                    }
                    return
                }
                if hovering && !isPushed {
                    NSCursor.pointingHand.push()
                    isPushed = true
                } else if !hovering && isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
            .onDisappear {
                if isPushed {
                    NSCursor.pop()
                    isPushed = false
                }
            }
    }
}

// MARK: - Signature Interactive Button Styles

public struct XiaoyaStudioNavPillButtonStyle: ButtonStyle {
    let isActive: Bool
    let accent: Color

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(isActive: Bool, accent: Color = XiaoyaStudioPalette.forestAccent) {
        self.isActive = isActive
        self.accent = accent
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard isEnabled && !reduceMotion else { return 1.0 }
            if configuration.isPressed { return 0.96 }
            if isHovered { return 1.025 }
            return 1.0
        }()

        return configuration.label
            .foregroundStyle(isActive ? Color.white : (isHovered ? XiaoyaStudioPalette.inkPrimary : XiaoyaStudioPalette.inkSecondary))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(
                        isActive
                            ? accent
                            : (isHovered ? accent.opacity(0.11) : Color.clear)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        isActive ? accent.opacity(0.25) : (isHovered ? accent.opacity(0.22) : Color.clear),
                        lineWidth: 1
                    )
            )
            .shadow(color: isActive ? accent.opacity(0.22) : .clear, radius: 6, y: 2)
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.48)
            .animation(configuration.isPressed ? XiaoyaStudioMotion.press : XiaoyaStudioMotion.micro, value: configuration.isPressed)
            .animation(XiaoyaStudioMotion.micro, value: isHovered)
            .animation(XiaoyaStudioMotion.micro, value: isActive)
            .onHover { isHovered = $0 }
            .xiaoyaStudioPointerHover(enabled: isEnabled)
    }
}

public struct XiaoyaStudioPrimaryButtonStyle: ButtonStyle {
    let accent: Color
    let compact: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(accent: Color = XiaoyaStudioPalette.forestAccent, compact: Bool = false) {
        self.accent = accent
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard isEnabled && !reduceMotion else { return 1.0 }
            if configuration.isPressed { return 0.96 }
            if isHovered { return 1.025 }
            return 1.0
        }()

        return configuration.label
            .foregroundStyle(Color.white)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent, accent.opacity(0.88)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(isHovered ? 0.35 : 0.18), lineWidth: 1)
            )
            .shadow(color: accent.opacity(isHovered ? 0.34 : 0.22), radius: isHovered ? 10 : 6, y: 3)
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(configuration.isPressed ? XiaoyaStudioMotion.press : XiaoyaStudioMotion.micro, value: configuration.isPressed)
            .animation(XiaoyaStudioMotion.micro, value: isHovered)
            .onHover { isHovered = $0 }
            .xiaoyaStudioPointerHover(enabled: isEnabled)
    }
}

public struct XiaoyaStudioChipButtonStyle: ButtonStyle {
    let accent: Color
    let isSelected: Bool

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(accent: Color = XiaoyaStudioPalette.forestAccent, isSelected: Bool = false) {
        self.accent = accent
        self.isSelected = isSelected
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard isEnabled && !reduceMotion else { return 1.0 }
            if configuration.isPressed { return 0.95 }
            if isHovered { return 1.03 }
            return 1.0
        }()

        return configuration.label
            .foregroundStyle(isSelected ? accent : (isHovered ? accent : XiaoyaStudioPalette.inkPrimary))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? accent.opacity(0.15)
                            : (isHovered ? accent.opacity(0.10) : XiaoyaStudioPalette.cardSoftSurface)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSelected ? accent.opacity(0.55) : (isHovered ? accent.opacity(0.32) : XiaoyaStudioPalette.sageBorder),
                        lineWidth: isSelected ? 1.3 : 1
                    )
            )
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(configuration.isPressed ? XiaoyaStudioMotion.press : XiaoyaStudioMotion.micro, value: configuration.isPressed)
            .animation(XiaoyaStudioMotion.micro, value: isHovered)
            .onHover { isHovered = $0 }
            .xiaoyaStudioPointerHover(enabled: isEnabled)
    }
}

public struct XiaoyaStudioGlassOverlayButtonStyle: ButtonStyle {
    let isActive: Bool
    let accent: Color

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public init(isActive: Bool = false, accent: Color = XiaoyaStudioPalette.forestAccent) {
        self.isActive = isActive
        self.accent = accent
    }

    public func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = {
            guard isEnabled && !reduceMotion else { return 1.0 }
            if configuration.isPressed { return 0.95 }
            if isHovered { return 1.03 }
            return 1.0
        }()

        return configuration.label
            .foregroundStyle(Color.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(
                        isActive
                            ? accent.opacity(0.88)
                            : (isHovered ? Color.white.opacity(0.20) : Color.white.opacity(0.10))
                    )
            )
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(isActive ? 0.36 : 0.22), lineWidth: 1)
            )
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(configuration.isPressed ? XiaoyaStudioMotion.press : XiaoyaStudioMotion.micro, value: configuration.isPressed)
            .animation(XiaoyaStudioMotion.micro, value: isHovered)
            .onHover { isHovered = $0 }
            .xiaoyaStudioPointerHover(enabled: isEnabled)
    }
}
