import AppKit
import SwiftUI

// MARK: - Liquid Glass Environment & Modifier

private struct XiaoyaGlassTintKey: EnvironmentKey {
    public static let defaultValue: Color = Color.white.opacity(0.22)
}

public extension EnvironmentValues {
    var xiaoyaGlassTint: Color {
        get { self[XiaoyaGlassTintKey.self] }
        set { self[XiaoyaGlassTintKey.self] = newValue }
    }
}

private struct XiaoyaLiquidGlassModifier<S: Shape>: ViewModifier {
    @Environment(\.xiaoyaGlassTint) private var envTint
    let shape: S
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    public func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let resolvedTint = tint ?? envTint
            let base = Glass.regular.tint(resolvedTint)
            let style = interactive ? base.interactive() : base
            content.glassEffect(style, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.45), lineWidth: 1))
        }
    }
}

/// SwiftUI 统一液态玻璃修饰器：macOS 26+ 使用原生 Liquid Glass，macOS 15 自动平滑降级。
public extension View {
    func xiaoyaLiquidGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(XiaoyaLiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

// MARK: - Xiaoya Unified Visual Design System (Apple Liquid Glass + Luminous Warm-Paper Craft v1.1)

/// 统一视觉色彩令牌：通透液态玻璃 + 柔和暖米纸韵 + 单一动态主色 + 极克制语义状态色。
public enum XiaoyaPalette {
    /// 主文字墨青色（温润护眼，不用刺眼纯黑）
    public static let ink = Color(red: 0.094, green: 0.176, blue: 0.153)
    /// 次级文字与说明（31 寸 / 60cm 儿童护眼高对比度）
    public static let secondaryInk = Color(red: 0.255, green: 0.335, blue: 0.305)
    /// 辅助注释、禁用态、次要标签（严禁低于 0.58 不透明度，避免远距发灰费眼）
    public static let tertiaryInk = Color(red: 0.094, green: 0.176, blue: 0.153).opacity(0.60)

    /// 柔和暖米纸面基色（配合半透明叠加，绝不死白/死灰）
    public static let stagePaper = Color(red: 0.988, green: 0.985, blue: 0.976)
    public static let stagePaperBottom = Color(red: 0.968, green: 0.969, blue: 0.958)
    /// 柔光暖白卡片表面
    public static let cardSurface = Color(red: 0.998, green: 0.996, blue: 0.991)
    /// 极淡轻触底色（仅用于悬停微亮或轻量标签，不做嵌套重框）
    public static let subtleSurface = Color(red: 0.094, green: 0.176, blue: 0.153).opacity(0.036)
    /// 温暖纸面点缀
    public static let warmPaper = Color(red: 0.994, green: 0.988, blue: 0.974)
    /// 画布浮条基础玻璃微染
    public static let hudGlassFill = Color.white.opacity(0.62)

    /// 极细墨痕描边与分隔线
    public static let hairline = Color(red: 0.094, green: 0.176, blue: 0.153).opacity(0.075)
    public static let strongHairline = Color(red: 0.094, green: 0.176, blue: 0.153).opacity(0.14)
    public static let whiteHighlight = Color.white.opacity(0.88)

    /// 顶部镜面高光渐变描边（Apple Liquid Glass 质感精髓）
    public static var specularRim: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.95),
                Color.white.opacity(0.42),
                Color(red: 0.094, green: 0.176, blue: 0.153).opacity(0.065),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// 舞台柔暖纸韵透叠渐变（保留外层 Liquid Glass 的微妙透光感）
    public static var luminousStageGradient: LinearGradient {
        LinearGradient(
            colors: [
                stagePaper.opacity(0.78),
                stagePaperBottom.opacity(0.70),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 克制语义状态色（仅用于微圆点、极细描边与小号文字，严禁铺满大卡片）
    public static let statusAmber = Color(red: 0.706, green: 0.412, blue: 0.118)
    public static let statusCoral = Color(red: 0.761, green: 0.255, blue: 0.231)
    public static let statusNeutral = Color(red: 0.255, green: 0.335, blue: 0.305)
}

/// 桌面主色是用户选择的不透明 RGB。保留填色，只按相对亮度选择前景。
public struct XiaoyaAccentContrast {
    public let onFill: Color
    public let onPaper: Color
    public let onMaterial: Color

    private static func luminance(_ color: Color) -> Float {
        let rgb = color.resolve(in: EnvironmentValues())
        return 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
    }

    private static let inkLuminance = luminance(XiaoyaPalette.ink)

    public init(_ accent: Color) {
        let lightness = Self.luminance(accent) + 0.05
        let whiteContrast = 1.05 / lightness
        let inkContrast = lightness / (Self.inkLuminance + 0.05)
        let useInk = inkContrast > whiteContrast
        onFill = useInk ? XiaoyaPalette.ink : .white
        onPaper = useInk ? XiaoyaPalette.ink : accent
        onMaterial = useInk ? .primary : accent
    }
}

// MARK: - Child-Ergonomic Typography Scale (31-inch / 60cm Viewing Distance, Zero <13pt Floor)

/// 全桌面 OS 统一「31 寸大屏 · 60cm 儿童护眼」字号体系。
/// 硬性底线：所有可见文字严禁低于 13pt，常规正文/按钮 15–16pt，汉字展示 21–28pt，避免孩子前倾趴屏伤眼。
public enum XiaoyaType {
    /// 全界面绝对字号底线（仅限微角标/次要元信息）：13pt
    public static let floor: CGFloat = 13
    /// 状态标签、辅助提示：13.5pt
    public static let caption: CGFloat = 13.5
    /// 次级说明、卡片副标题：14.5pt
    public static let subhead: CGFloat = 14.5
    /// 正文、按钮、交互选项：15.5pt
    public static let body: CGFloat = 15.5
    /// 区块小标题、重要列表项：17pt
    public static let sectionTitle: CGFloat = 17
    /// 卡片主标题、弹窗顶栏标题：19pt
    public static let cardTitle: CGFloat = 19
    /// 页面大标题：22pt
    public static let pageTitle: CGFloat = 22
    /// 汉字 / 词语 / 诗文主展示：22pt 楷体
    public static let hanzi: CGFloat = 22

    public static func rounded(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(floor, size), weight: weight, design: .rounded)
    }

    public static func system(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: max(floor, size), weight: weight)
    }

    public static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: max(floor, size), weight: weight, design: .monospaced)
    }

    public static func kaiti(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .custom("STKaiti", size: max(18, size)).weight(weight)
    }
}

// MARK: - Zero-Emoji Text Sanitizer

/// 过滤后端或历史字符串中残留的原生彩色 Emoji，确保全界面 0 Emoji 泄漏。
public enum XiaoyaTextSanitizer {
    public static func clean(_ raw: String) -> String {
        let filteredScalars = raw.unicodeScalars.filter { scalar in
            if scalar.value == 0xFE0F || scalar.value == 0xFE0E || scalar.value == 0x200D || scalar.value == 0x20E3 {
                return false
            }
            if scalar.properties.isEmojiPresentation {
                return false
            }
            if scalar.properties.isEmoji && scalar.value > 0x00FF {
                return false
            }
            return true
        }
        var result = String(String.UnicodeScalarView(filteredScalars))
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Refined Micro-Craft Primitives (Hairline Divider, Sleek Progress Track, Frosted HUD)

/// 0.5pt 极细墨痕分隔线：替代卡片内部「框套框」的视觉重负。
public struct XiaoyaHairlineDivider: View {
    public var vertical: Bool = false
    public var inset: CGFloat = 0

    public init(vertical: Bool = false, inset: CGFloat = 0) {
        self.vertical = vertical
        self.inset = inset
    }

    public var body: some View {
        Rectangle()
            .fill(XiaoyaPalette.hairline)
            .frame(width: vertical ? 0.6 : nil, height: vertical ? nil : 0.6)
            .padding(vertical ? .vertical : .horizontal, inset)
    }
}

/// 定制 3.5pt 纤细圆头进度轨道（彻底取代粗糙厚重的默认 macOS ProgressView）。
public struct XiaoyaProgressTrack: View {
    public let value: Double
    public let total: Double
    public let accent: Color
    public var height: CGFloat = 3.5

    public init(value: Double, total: Double, accent: Color, height: CGFloat = 3.5) {
        self.value = value
        self.total = total
        self.accent = accent
        self.height = height
    }

    private var fraction: CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(min(1.0, max(0.0, value / total)))
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(XiaoyaPalette.ink.opacity(0.065))
                if fraction > 0 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.86), accent],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(height, geo.size.width * fraction))
                }
            }
        }
        .frame(height: height)
    }
}

/// 通透柔光卡片修饰器：半透明暖白纸面 + 顶亮底柔镜面高光边 + 轻弥散环境影。
public struct XiaoyaPaperCardModifier: ViewModifier {
    public var cornerRadius: CGFloat = 18
    public var padding: CGFloat = 18
    public var borderColor: Color? = nil
    public var backgroundColor: Color = XiaoyaPalette.cardSurface.opacity(0.84)

    public init(cornerRadius: CGFloat = 18, padding: CGFloat = 18, borderColor: Color? = nil, backgroundColor: Color = XiaoyaPalette.cardSurface.opacity(0.84)) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.borderColor = borderColor
        self.backgroundColor = backgroundColor
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(backgroundColor, in: shape)
            .overlay(
                Group {
                    if let borderColor {
                        shape.strokeBorder(borderColor, lineWidth: 1)
                    } else {
                        shape.strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.9)
                    }
                }
            )
            .shadow(color: XiaoyaPalette.ink.opacity(0.042), radius: 14, y: 5)
            .shadow(color: XiaoyaPalette.ink.opacity(0.02), radius: 2, y: 1)
    }
}

/// 真正通透的画布悬浮毛玻璃胶囊修饰器（用于小森林等画布 HUD，告别不透明白贴纸感）。
public struct XiaoyaFrostedHUDModifier<S: InsettableShape>: ViewModifier {
    public let shape: S
    public var borderTint: Color? = nil

    public init(shape: S, borderTint: Color? = nil) {
        self.shape = shape
        self.borderTint = borderTint
    }

    public func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background(Color.white.opacity(0.32), in: shape)
            .overlay(
                Group {
                    if let borderTint {
                        shape.strokeBorder(borderTint, lineWidth: 0.9)
                    } else {
                        shape.strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.85)
                    }
                }
            )
            .shadow(color: Color.black.opacity(0.075), radius: 10, y: 3)
    }
}

public extension View {
    func xiaoyaPaperCard(
        cornerRadius: CGFloat = 18,
        padding: CGFloat = 18,
        borderColor: Color? = nil,
        backgroundColor: Color = XiaoyaPalette.cardSurface.opacity(0.84)
    ) -> some View {
        modifier(
            XiaoyaPaperCardModifier(
                cornerRadius: cornerRadius,
                padding: padding,
                borderColor: borderColor,
                backgroundColor: backgroundColor
            )
        )
    }

    func xiaoyaFrostedHUD<S: InsettableShape>(in shape: S, borderTint: Color? = nil) -> some View {
        modifier(XiaoyaFrostedHUDModifier(shape: shape, borderTint: borderTint))
    }
}

// MARK: - Unified Button Styles (One-Primary-CTA Hierarchy)

/// 1. 主操作按钮：精雕单一主色胶囊 + 极微顶部内高光 + 柔和主色光晕。每屏视野内最多 1 个。
public struct XiaoyaPrimaryButtonStyle: ButtonStyle {
    public let accent: Color
    public var compact: Bool = false

    public init(accent: Color, compact: Bool = false) {
        self.accent = accent
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent, compact: compact)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let accent: Color
        let compact: Bool
        @State private var isHovered = false

        var body: some View {
            let foreground = XiaoyaAccentContrast(accent).onFill
            configuration.label
                .font(.system(size: compact ? 14.5 : 15.5, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 16 : 20)
                .padding(.vertical, compact ? 8.5 : 10.5)
                .background(
                    LinearGradient(
                        colors: [
                            accent.opacity(isHovered && isEnabled ? 0.95 : 0.98),
                            accent.opacity(isHovered && isEnabled ? 0.88 : 0.92),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [foreground.opacity(0.35), foreground.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.85
                        )
                )
                .shadow(
                    color: accent.opacity(isEnabled ? (isHovered ? 0.28 : 0.18) : 0),
                    radius: isHovered ? 10 : 6,
                    y: isHovered ? 4 : 2.5
                )
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.97 : (isHovered ? 1.015 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.42)
                .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

/// 2. 次级操作按钮：柔光暖白玻璃感胶囊 + 精细描边；轻强调态仅微染描边与文字，绝不喧宾夺主。
public struct XiaoyaSecondaryButtonStyle: ButtonStyle {
    public let accent: Color
    public var emphasized: Bool = false
    public var compact: Bool = false

    public init(accent: Color, emphasized: Bool = false, compact: Bool = false) {
        self.accent = accent
        self.emphasized = emphasized
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent, emphasized: emphasized, compact: compact)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let accent: Color
        let emphasized: Bool
        let compact: Bool
        @State private var isHovered = false

        private var fgColor: Color {
            emphasized ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink
        }

        private var bgColor: Color {
            if !isEnabled { return XiaoyaPalette.subtleSurface }
            if configuration.isPressed { return emphasized ? accent.opacity(0.14) : XiaoyaPalette.ink.opacity(0.07) }
            if isHovered { return emphasized ? accent.opacity(0.09) : Color.white.opacity(0.98) }
            return emphasized ? accent.opacity(0.055) : Color.white.opacity(0.78)
        }

        private var borderColor: Color {
            if !isEnabled { return XiaoyaPalette.hairline }
            if emphasized { return fgColor.opacity(isHovered ? 0.45 : 0.30) }
            return isHovered ? XiaoyaPalette.strongHairline : XiaoyaPalette.hairline
        }

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 14.5 : 15.5, weight: .semibold, design: .rounded))
                .foregroundStyle(fgColor)
                .padding(.horizontal, compact ? 14 : 17)
                .padding(.vertical, compact ? 8 : 10)
                .background(bgColor, in: Capsule())
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.9))
                .shadow(color: XiaoyaPalette.ink.opacity(isHovered && isEnabled ? 0.055 : 0.02), radius: isHovered ? 6 : 2, y: 1.5)
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.97 : (isHovered ? 1.015 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.44)
                .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

/// 3. 轻毛玻璃胶囊按钮：用于顶栏入口与画布浮条，具备真实半透明玻璃呼吸感。
public struct XiaoyaGlassPillButtonStyle: ButtonStyle {
    public let accent: Color
    public var isActive: Bool = false
    public var compact: Bool = false

    public init(accent: Color, isActive: Bool = false, compact: Bool = false) {
        self.accent = accent
        self.isActive = isActive
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, accent: accent, isActive: isActive, compact: compact)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let accent: Color
        let isActive: Bool
        let compact: Bool
        @State private var isHovered = false

        var body: some View {
            let foreground = isActive ? XiaoyaAccentContrast(accent).onFill : XiaoyaPalette.ink
            configuration.label
                .font(.system(size: compact ? 13.5 : 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 12 : 15)
                .padding(.vertical, compact ? 6.5 : 8)
                .background {
                    if isActive {
                        Capsule().fill(accent.opacity(isHovered && isEnabled ? 0.92 : 0.98))
                    } else {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(
                                Capsule().fill(Color.white.opacity(isHovered && isEnabled ? 0.56 : 0.36))
                            )
                    }
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isActive ? foreground.opacity(0.22) : (isHovered && isEnabled ? Color.white.opacity(0.95) : Color.white.opacity(0.70)),
                            lineWidth: 0.85
                        )
                )
                .shadow(color: Color.black.opacity(isHovered && isEnabled ? 0.08 : 0.04), radius: isHovered ? 7 : 3, y: 1.5)
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.965 : (isHovered ? 1.02 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.44)
                .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

/// 4. 精致轻图标按钮：统一 30×30pt 通透玻璃感圆/圆角钮。
public struct XiaoyaIconButtonStyle: ButtonStyle {
    public var size: CGFloat = 30
    public var tint: Color = XiaoyaPalette.secondaryInk
    public var circular: Bool = true

    public init(size: CGFloat = 30, tint: Color = XiaoyaPalette.secondaryInk, circular: Bool = true) {
        self.size = size
        self.tint = tint
        self.circular = circular
    }

    public func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size, tint: tint, circular: circular)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let configuration: Configuration
        let size: CGFloat
        let tint: Color
        let circular: Bool
        @State private var isHovered = false

        var body: some View {
            let corner: CGFloat = circular ? size / 2 : 9.5
            let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
            configuration.label
                .foregroundStyle(isHovered && isEnabled ? XiaoyaPalette.ink : tint)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: shape)
                .background(Color.white.opacity(isHovered && isEnabled ? 0.62 : 0.36), in: shape)
                .overlay(
                    shape.strokeBorder(
                        isHovered && isEnabled ? Color.white.opacity(0.95) : Color.white.opacity(0.68),
                        lineWidth: 0.85
                    )
                )
                .shadow(color: Color.black.opacity(isHovered && isEnabled ? 0.06 : 0.025), radius: isHovered ? 5 : 2, y: 1)
                .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.94 : (isHovered ? 1.04 : 1.0)) : 1.0)
                .opacity(isEnabled ? 1 : 0.42)
                .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
                .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
        }
    }
}

// MARK: - Unified Segmented Navigation Control

public struct XiaoyaSegmentItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public var badgeCount: Int
    public var badgeTint: Color

    public init(id: String, title: String, symbol: String, badgeCount: Int = 0, badgeTint: Color = XiaoyaPalette.statusCoral) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.badgeCount = badgeCount
        self.badgeTint = badgeTint
    }
}

/// 统一顶栏液态玻璃胶囊分段器（0 Emoji、细腻镜面微高光、纯平单主色选中态）。
public struct XiaoyaSegmentedControl: View {
    public let items: [XiaoyaSegmentItem]
    public let selectedId: String
    public let accent: Color
    public let onSelect: (String) -> Void

    public init(items: [XiaoyaSegmentItem], selectedId: String, accent: Color, onSelect: @escaping (String) -> Void) {
        self.items = items
        self.selectedId = selectedId
        self.accent = accent
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = item.id == selectedId
                SegmentButton(
                    item: item,
                    isSelected: isSelected,
                    accent: accent,
                    action: { onSelect(item.id) }
                )
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.white.opacity(0.28), in: Capsule())
        .overlay(Capsule().strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.85))
        .shadow(color: Color.black.opacity(0.035), radius: 6, y: 2)
    }

    private struct SegmentButton: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let item: XiaoyaSegmentItem
        let isSelected: Bool
        let accent: Color
        let action: () -> Void
        @State private var isHovered = false

        var body: some View {
            let contrast = XiaoyaAccentContrast(accent)
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(item.title)
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    if item.badgeCount > 0 {
                        Text("\(item.badgeCount)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? contrast.onPaper : .white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                isSelected ? Color.white.opacity(0.94) : item.badgeTint,
                                in: Capsule()
                            )
                    }
                }
                .foregroundStyle(isSelected ? contrast.onFill : (isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk))
                .padding(.horizontal, 12.5)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isSelected ? accent : (isHovered ? Color.white.opacity(0.42) : Color.clear))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? contrast.onFill.opacity(0.24) : Color.clear, lineWidth: 0.75)
                )
                .shadow(color: isSelected ? accent.opacity(0.22) : .clear, radius: 5, y: 1.5)
            }
            .buttonStyle(.plain)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isSelected)
            .xiaoyaPointerHover { isHovered = $0 }
        }
    }
}

// MARK: - Unified Modal Overlay Shell (通透液态玻璃壳 + 柔暖纸韵透叠舞台)

public struct XiaoyaOverlayShell<Center: View, Trailing: View, Content: View, OverlayLayer: View>: View {
    let title: String
    let subtitle: String?
    let symbol: String
    let emblemText: String?
    let accent: Color
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let isFullscreen: Bool
    let usePaperStage: Bool
    let stagePadding: CGFloat
    let headerBackground: Color
    let toastMessage: String?
    let closeHelp: String
    let onClose: () -> Void
    @ViewBuilder let center: () -> Center
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let content: () -> Content
    @ViewBuilder let overlayLayer: () -> OverlayLayer

    public init(
        title: String,
        subtitle: String? = nil,
        symbol: String = "leaf.fill",
        emblemText: String? = nil,
        accent: Color,
        maxWidth: CGFloat = 1040,
        maxHeight: CGFloat = 700,
        isFullscreen: Bool = false,
        usePaperStage: Bool = true,
        stagePadding: CGFloat = 22,
        headerBackground: Color = .clear,
        toastMessage: String? = nil,
        closeHelp: String = "关闭窗口",
        onClose: @escaping () -> Void,
        @ViewBuilder center: @escaping () -> Center,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder overlayLayer: @escaping () -> OverlayLayer = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.emblemText = emblemText
        self.accent = accent
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.isFullscreen = isFullscreen
        self.usePaperStage = usePaperStage
        self.stagePadding = stagePadding
        self.headerBackground = headerBackground
        self.toastMessage = toastMessage
        self.closeHelp = closeHelp
        self.onClose = onClose
        self.center = center
        self.trailing = trailing
        self.content = content
        self.overlayLayer = overlayLayer
    }

    public var body: some View {
        let outerCorner: CGFloat = isFullscreen ? 0 : 26
        ZStack {
            if !isFullscreen {
                Color.black.opacity(0.20)
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
            }

            VStack(spacing: 0) {
                unifiedHeaderBar
                    .background(headerBackground, in: UnevenRoundedRectangle(
                        topLeadingRadius: outerCorner, topTrailingRadius: outerCorner
                    ))

                if usePaperStage {
                    // Use the flexible gradient as layout host and overlay `content()` so oversized
                    // non-scrolling child subtrees can never inflate the VStack past `maxHeight`
                    // and push `unifiedHeaderBar` out of the Liquid Glass frame.
                    XiaoyaPalette.luminousStageGradient
                        .overlay {
                            content()
                                .padding(stagePadding)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.9)
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                } else {
                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, isFullscreen ? 12 : 14)
                        .padding(.bottom, isFullscreen ? 12 : 14)
                }
            }
            .frame(
                maxWidth: isFullscreen ? .infinity : maxWidth,
                maxHeight: isFullscreen ? .infinity : maxHeight
            )
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: outerCorner, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: outerCorner, style: .continuous))
            .overlay(
                Group {
                    if !isFullscreen {
                        RoundedRectangle(cornerRadius: outerCorner, style: .continuous)
                            .strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.9)
                    }
                }
            )
            .shadow(
                color: .black.opacity(isFullscreen ? 0 : 0.16),
                radius: isFullscreen ? 0 : 30,
                y: isFullscreen ? 0 : 12
            )
            .padding(.horizontal, isFullscreen ? 0 : 24)
            .padding(.vertical, isFullscreen ? 0 : 22)
            .overlay(alignment: .bottom) {
                if let toast = toastMessage, !toast.isEmpty {
                    let cleaned = XiaoyaTextSanitizer.clean(toast)
                    if !cleaned.isEmpty {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(accent)
                                .frame(width: 6, height: 6)
                            Text(cleaned)
                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(XiaoyaPalette.ink.opacity(0.92), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                        .padding(.bottom, isFullscreen ? 24 : 36)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .overlay {
                overlayLayer()
            }
        }
    }

    private var unifiedHeaderBar: some View {
        HStack(spacing: 12) {
            // Left: Restrained 28x28 luminous emblem + crisp title
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(accent.opacity(0.10))
                        .frame(width: 28, height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(accent.opacity(0.18), lineWidth: 0.8)
                        )
                    if let emblemText {
                        Text(emblemText)
                            .font(.custom("STKaiti", size: 17).weight(.bold))
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 18.5, weight: .bold, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(1)
                    }
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            // Center: Unified Segmented Control or Subpage Header
            center()

            Spacer(minLength: 8)

            // Right: Max 1~2 subtle glass controls + unified floating glass close button
            HStack(spacing: 8) {
                trailing()

                XiaoyaOverlayCloseButton(helpText: closeHelp, action: onClose)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
    }
}

private struct XiaoyaOverlayCloseButton: View {
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isHovered ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                .frame(width: 32, height: 32)
                .background(
                    isHovered ? XiaoyaPalette.statusCoral.opacity(0.14) : Color.white.opacity(0.64),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(
                        isHovered ? XiaoyaPalette.statusCoral.opacity(0.28) : Color.white.opacity(0.78),
                        lineWidth: 0.9
                    )
                )
                .shadow(color: XiaoyaPalette.ink.opacity(0.07), radius: 6, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .xiaoyaPointerHover { isHovered = $0 }
    }
}

// MARK: - Restrained Inline Micro Components

/// 极简状态标记：不再用厚重胶囊，改为极轻微染点/图标 + 精致文字。
public struct XiaoyaStatusBadge: View {
    public let text: String
    public var symbol: String? = nil
    public var tint: Color = XiaoyaPalette.secondaryInk
    public var showDot: Bool = true

    public init(text: String, symbol: String? = nil, tint: Color = XiaoyaPalette.secondaryInk, showDot: Bool = true) {
        self.text = text
        self.symbol = symbol
        self.tint = tint
        self.showDot = showDot
    }

    public var body: some View {
        HStack(spacing: 5.5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            } else if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(tint.opacity(0.085), in: Capsule())
    }
}

/// 精致区块标题：14.5pt 单色细图标 + 17pt bold 墨色标题 + 右侧护眼说明。
public struct XiaoyaSectionHeader: View {
    public let title: String
    public let symbol: String
    public var trailingText: String? = nil
    public var tint: Color = XiaoyaPalette.secondaryInk

    public init(title: String, symbol: String, trailingText: String? = nil, tint: Color = XiaoyaPalette.secondaryInk) {
        self.title = title
        self.symbol = symbol
        self.trailingText = trailingText
        self.tint = tint
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(XiaoyaPalette.ink)
            Spacer(minLength: 8)
            if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Minimalist Monochrome Line-Art Vector Glyphs (100% Zero-Emoji Replacement)

/// 果实与树种的极简细线矢量图标（植物图鉴手绘细线风格，完全替代原生彩色 Emoji）。
public struct XiaoyaFruitGlyph: View {
    public let speciesId: String
    public var unlocked: Bool = true
    public var tint: Color = XiaoyaPalette.ink
    public var size: CGFloat = 20

    public init(speciesId: String, unlocked: Bool = true, tint: Color = XiaoyaPalette.ink, size: CGFloat = 20) {
        self.speciesId = speciesId
        self.unlocked = unlocked
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let strokeColor = unlocked ? tint : XiaoyaPalette.tertiaryInk
            let fillColor = unlocked ? tint.opacity(0.11) : XiaoyaPalette.ink.opacity(0.025)
            let line = StrokeStyle(lineWidth: max(1.2, size * 0.068), lineCap: .round, lineJoin: .round)

            if !unlocked {
                drawSprout(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
                return
            }

            switch speciesId {
            case "apple":
                drawApple(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "peach":
                drawPeach(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "orange":
                drawOrange(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "pear":
                drawPear(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "cherry":
                drawCherry(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "starfruit":
                drawStarfruit(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "christmas":
                drawPineTree(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            case "kumquat":
                drawKumquat(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            default:
                drawSprout(ctx: ctx, w: w, h: h, stroke: strokeColor, fill: fillColor, line: line)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func drawApple(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        var body = Path()
        body.move(to: CGPoint(x: w * 0.50, y: h * 0.34))
        body.addCurve(to: CGPoint(x: w * 0.22, y: h * 0.54), control1: CGPoint(x: w * 0.34, y: h * 0.28), control2: CGPoint(x: w * 0.20, y: h * 0.38))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.84), control1: CGPoint(x: w * 0.24, y: h * 0.74), control2: CGPoint(x: w * 0.38, y: h * 0.88))
        body.addCurve(to: CGPoint(x: w * 0.78, y: h * 0.54), control1: CGPoint(x: w * 0.62, y: h * 0.88), control2: CGPoint(x: w * 0.76, y: h * 0.74))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.34), control1: CGPoint(x: w * 0.80, y: h * 0.38), control2: CGPoint(x: w * 0.66, y: h * 0.28))
        body.closeSubpath()
        ctx.fill(body, with: .color(fill))
        ctx.stroke(body, with: .color(stroke), style: line)

        var stem = Path()
        stem.move(to: CGPoint(x: w * 0.50, y: h * 0.34))
        stem.addQuadCurve(to: CGPoint(x: w * 0.55, y: h * 0.16), control: CGPoint(x: w * 0.49, y: h * 0.22))
        ctx.stroke(stem, with: .color(stroke), style: line)

        var leaf = Path()
        leaf.move(to: CGPoint(x: w * 0.54, y: h * 0.23))
        leaf.addQuadCurve(to: CGPoint(x: w * 0.72, y: h * 0.18), control: CGPoint(x: w * 0.65, y: h * 0.14))
        leaf.addQuadCurve(to: CGPoint(x: w * 0.54, y: h * 0.23), control: CGPoint(x: w * 0.64, y: h * 0.26))
        ctx.stroke(leaf, with: .color(stroke), style: line)
    }

    private func drawPeach(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        var body = Path()
        body.move(to: CGPoint(x: w * 0.50, y: h * 0.84))
        body.addCurve(to: CGPoint(x: w * 0.20, y: h * 0.46), control1: CGPoint(x: w * 0.30, y: h * 0.78), control2: CGPoint(x: w * 0.18, y: h * 0.62))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.30), control1: CGPoint(x: w * 0.22, y: h * 0.28), control2: CGPoint(x: w * 0.40, y: h * 0.24))
        body.addCurve(to: CGPoint(x: w * 0.80, y: h * 0.46), control1: CGPoint(x: w * 0.60, y: h * 0.24), control2: CGPoint(x: w * 0.78, y: h * 0.28))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.84), control1: CGPoint(x: w * 0.82, y: h * 0.62), control2: CGPoint(x: w * 0.70, y: h * 0.78))
        body.closeSubpath()
        ctx.fill(body, with: .color(fill))
        ctx.stroke(body, with: .color(stroke), style: line)

        var crease = Path()
        crease.move(to: CGPoint(x: w * 0.50, y: h * 0.32))
        crease.addQuadCurve(to: CGPoint(x: w * 0.44, y: h * 0.64), control: CGPoint(x: w * 0.42, y: h * 0.48))
        ctx.stroke(crease, with: .color(stroke.opacity(0.60)), style: line)

        var leaf = Path()
        leaf.move(to: CGPoint(x: w * 0.50, y: h * 0.28))
        leaf.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.16), control: CGPoint(x: w * 0.56, y: h * 0.15))
        ctx.stroke(leaf, with: .color(stroke), style: line)
    }

    private func drawOrange(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        let rect = CGRect(x: w * 0.22, y: h * 0.30, width: w * 0.56, height: h * 0.54)
        let circle = Path(ellipseIn: rect)
        ctx.fill(circle, with: .color(fill))
        ctx.stroke(circle, with: .color(stroke), style: line)

        var stem = Path()
        stem.move(to: CGPoint(x: w * 0.50, y: h * 0.30))
        stem.addLine(to: CGPoint(x: w * 0.50, y: h * 0.18))
        ctx.stroke(stem, with: .color(stroke), style: line)

        var leaf = Path()
        leaf.move(to: CGPoint(x: w * 0.50, y: h * 0.22))
        leaf.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.20), control: CGPoint(x: w * 0.61, y: h * 0.14))
        leaf.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.22), control: CGPoint(x: w * 0.60, y: h * 0.26))
        ctx.stroke(leaf, with: .color(stroke), style: line)

        var arc = Path()
        arc.addArc(center: CGPoint(x: w * 0.50, y: h * 0.57), radius: w * 0.16, startAngle: .degrees(-55), endAngle: .degrees(10), clockwise: false)
        ctx.stroke(arc, with: .color(stroke.opacity(0.45)), style: line)
    }

    private func drawPear(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        var body = Path()
        body.move(to: CGPoint(x: w * 0.50, y: h * 0.24))
        body.addCurve(to: CGPoint(x: w * 0.36, y: h * 0.45), control1: CGPoint(x: w * 0.40, y: h * 0.24), control2: CGPoint(x: w * 0.37, y: h * 0.36))
        body.addCurve(to: CGPoint(x: w * 0.26, y: h * 0.66), control1: CGPoint(x: w * 0.32, y: h * 0.52), control2: CGPoint(x: w * 0.26, y: h * 0.58))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.86), control1: CGPoint(x: w * 0.26, y: h * 0.79), control2: CGPoint(x: w * 0.38, y: h * 0.86))
        body.addCurve(to: CGPoint(x: w * 0.74, y: h * 0.66), control1: CGPoint(x: w * 0.62, y: h * 0.86), control2: CGPoint(x: w * 0.74, y: h * 0.79))
        body.addCurve(to: CGPoint(x: w * 0.64, y: h * 0.45), control1: CGPoint(x: w * 0.74, y: h * 0.58), control2: CGPoint(x: w * 0.68, y: h * 0.52))
        body.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.24), control1: CGPoint(x: w * 0.63, y: h * 0.36), control2: CGPoint(x: w * 0.60, y: h * 0.24))
        body.closeSubpath()
        ctx.fill(body, with: .color(fill))
        ctx.stroke(body, with: .color(stroke), style: line)

        var stem = Path()
        stem.move(to: CGPoint(x: w * 0.50, y: h * 0.24))
        stem.addQuadCurve(to: CGPoint(x: w * 0.56, y: h * 0.13), control: CGPoint(x: w * 0.50, y: h * 0.16))
        ctx.stroke(stem, with: .color(stroke), style: line)
    }

    private func drawCherry(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        let left = Path(ellipseIn: CGRect(x: w * 0.18, y: h * 0.54, width: w * 0.30, height: h * 0.30))
        let right = Path(ellipseIn: CGRect(x: w * 0.52, y: h * 0.56, width: w * 0.30, height: h * 0.30))
        ctx.fill(left, with: .color(fill))
        ctx.fill(right, with: .color(fill))
        ctx.stroke(left, with: .color(stroke), style: line)
        ctx.stroke(right, with: .color(stroke), style: line)

        var stems = Path()
        stems.move(to: CGPoint(x: w * 0.34, y: h * 0.54))
        stems.addQuadCurve(to: CGPoint(x: w * 0.52, y: h * 0.18), control: CGPoint(x: w * 0.36, y: h * 0.30))
        stems.move(to: CGPoint(x: w * 0.66, y: h * 0.56))
        stems.addQuadCurve(to: CGPoint(x: w * 0.52, y: h * 0.18), control: CGPoint(x: w * 0.64, y: h * 0.34))
        ctx.stroke(stems, with: .color(stroke), style: line)
    }

    private func drawStarfruit(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        let center = CGPoint(x: w * 0.5, y: h * 0.52)
        let outerR = min(w, h) * 0.36
        let innerR = outerR * 0.46
        var star = Path()
        for i in 0..<10 {
            let angle = (Double(i) * .pi / 5.0) - (.pi / 2.0)
            let r = (i % 2 == 0) ? outerR : innerR
            let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        ctx.fill(star, with: .color(fill))
        ctx.stroke(star, with: .color(stroke), style: line)
    }

    private func drawPineTree(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        var tree = Path()
        tree.move(to: CGPoint(x: w * 0.50, y: h * 0.16))
        tree.addLine(to: CGPoint(x: w * 0.72, y: h * 0.44))
        tree.addLine(to: CGPoint(x: w * 0.60, y: h * 0.44))
        tree.addLine(to: CGPoint(x: w * 0.78, y: h * 0.70))
        tree.addLine(to: CGPoint(x: w * 0.22, y: h * 0.70))
        tree.addLine(to: CGPoint(x: w * 0.40, y: h * 0.44))
        tree.addLine(to: CGPoint(x: w * 0.28, y: h * 0.44))
        tree.closeSubpath()
        ctx.fill(tree, with: .color(fill))
        ctx.stroke(tree, with: .color(stroke), style: line)

        var trunk = Path()
        trunk.move(to: CGPoint(x: w * 0.50, y: h * 0.70))
        trunk.addLine(to: CGPoint(x: w * 0.50, y: h * 0.85))
        ctx.stroke(trunk, with: .color(stroke), style: line)
    }

    private func drawKumquat(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        let oval = Path(ellipseIn: CGRect(x: w * 0.28, y: h * 0.30, width: w * 0.44, height: h * 0.54))
        ctx.fill(oval, with: .color(fill))
        ctx.stroke(oval, with: .color(stroke), style: line)

        var stem = Path()
        stem.move(to: CGPoint(x: w * 0.50, y: h * 0.30))
        stem.addLine(to: CGPoint(x: w * 0.50, y: h * 0.17))
        ctx.stroke(stem, with: .color(stroke), style: line)

        var leafL = Path()
        leafL.move(to: CGPoint(x: w * 0.50, y: h * 0.24))
        leafL.addQuadCurve(to: CGPoint(x: w * 0.26, y: h * 0.20), control: CGPoint(x: w * 0.38, y: h * 0.13))
        leafL.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.24), control: CGPoint(x: w * 0.38, y: h * 0.28))
        ctx.stroke(leafL, with: .color(stroke), style: line)

        var leafR = Path()
        leafR.move(to: CGPoint(x: w * 0.50, y: h * 0.23))
        leafR.addQuadCurve(to: CGPoint(x: w * 0.74, y: h * 0.20), control: CGPoint(x: w * 0.62, y: h * 0.13))
        leafR.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.23), control: CGPoint(x: w * 0.62, y: h * 0.28))
        ctx.stroke(leafR, with: .color(stroke), style: line)

        var shine = Path()
        shine.addArc(center: CGPoint(x: w * 0.48, y: h * 0.56), radius: w * 0.12, startAngle: .degrees(-140), endAngle: .degrees(-80), clockwise: false)
        ctx.stroke(shine, with: .color(stroke.opacity(0.45)), style: line)
    }

    private func drawSprout(ctx: GraphicsContext, w: CGFloat, h: CGFloat, stroke: Color, fill: Color, line: StrokeStyle) {
        var stem = Path()
        stem.move(to: CGPoint(x: w * 0.50, y: h * 0.82))
        stem.addLine(to: CGPoint(x: w * 0.50, y: h * 0.46))
        ctx.stroke(stem, with: .color(stroke), style: line)

        var leftLeaf = Path()
        leftLeaf.move(to: CGPoint(x: w * 0.50, y: h * 0.52))
        leftLeaf.addCurve(to: CGPoint(x: w * 0.22, y: h * 0.32), control1: CGPoint(x: w * 0.36, y: h * 0.52), control2: CGPoint(x: w * 0.22, y: h * 0.44))
        leftLeaf.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.52), control1: CGPoint(x: w * 0.34, y: h * 0.28), control2: CGPoint(x: w * 0.48, y: h * 0.38))
        ctx.fill(leftLeaf, with: .color(fill))
        ctx.stroke(leftLeaf, with: .color(stroke), style: line)

        var rightLeaf = Path()
        rightLeaf.move(to: CGPoint(x: w * 0.50, y: h * 0.50))
        rightLeaf.addCurve(to: CGPoint(x: w * 0.78, y: h * 0.34), control1: CGPoint(x: w * 0.64, y: h * 0.50), control2: CGPoint(x: w * 0.78, y: h * 0.44))
        rightLeaf.addCurve(to: CGPoint(x: w * 0.50, y: h * 0.50), control1: CGPoint(x: w * 0.66, y: h * 0.30), control2: CGPoint(x: w * 0.52, y: h * 0.38))
        ctx.fill(rightLeaf, with: .color(fill))
        ctx.stroke(rightLeaf, with: .color(stroke), style: line)
    }
}

/// Keep collection marks monochrome and aligned with adjacent text.
public struct XiaoyaOutfitGlyph: View {
    public let outfitId: String

    public init(outfitId: String) {
        self.outfitId = outfitId
    }

    public var body: some View {
        Image(systemName: XiaoyaCollectionSymbols.outfitSymbol(for: outfitId))
            .font(.system(size: 15, weight: .medium))
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}

public struct XiaoyaGiftGlyph: View {
    public let costType: String

    public init(costType: String) {
        self.costType = costType
    }

    public var body: some View {
        Image(systemName: XiaoyaCollectionSymbols.giftSymbol(for: costType))
            .font(.system(size: 15, weight: .medium))
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}

/// 装扮与心愿礼物的单色 SF Symbol 映射（零 Emoji）。
public enum XiaoyaCollectionSymbols {
    public static func outfitSymbol(for outfitId: String) -> String {
        switch outfitId {
        case "none": return "pawprint"
        case "santa_suit": return "sparkles"
        case "winter_cape": return "snowflake"
        case "star_crown": return "crown"
        case "newyear_tophat": return "party.popper"
        case "fortune_tang": return "seal"
        case "spring_lion": return "flame"
        default: return "tshirt"
        }
    }

    public static func giftSymbol(for costType: String) -> String {
        switch costType {
        case "cards": return "rectangle.stack"
        case "tickets": return "ticket"
        case "fruits": return "leaf"
        case "stars": return "star"
        case "energy": return "bolt"
        default: return "gift"
        }
    }

    public static func cleanCostText(costType: String, amount: Int) -> String {
        switch costType {
        case "cards": return "\(amount) 张守护兽卡"
        case "tickets": return "\(amount) 张礼券"
        case "fruits": return "\(amount) 颗熟果"
        case "stars": return "\(amount) 颗小星星"
        case "energy": return "累计 \(amount) 能量（不扣减）"
        default: return "\(amount)"
        }
    }
}
