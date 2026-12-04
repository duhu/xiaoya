import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Liquid Glass Environment & Modifier

private struct XiaoyaGlassTintKey: EnvironmentKey {
    static let defaultValue: Color = Color.white.opacity(0.22)
}

extension EnvironmentValues {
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
    func body(content: Content) -> some View {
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
extension View {
    func xiaoyaLiquidGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(XiaoyaLiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

// MARK: - Color Hex Helpers

extension Color {
    init?(xiaoyaHex: String) {
        let cleaned = xiaoyaHex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    var xiaoyaHexString: String {
        guard let srgb = NSColor(self).usingColorSpace(.sRGB) else { return "#193D33" }
        let r = Int(round(max(0, min(1, srgb.redComponent)) * 255))
        let g = Int(round(max(0, min(1, srgb.greenComponent)) * 255))
        let b = Int(round(max(0, min(1, srgb.blueComponent)) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

// MARK: - Theme Preferences & Wallpaper Palettes

struct NativeDesktopThemePreferences: Codable, Equatable, Sendable {
    private static let storageKey = "xiaoya.nativeDesktop.themePreferences.v1"

    var textToneMode: String = "auto"
    var customTextHex: String = "#193D33"
    var accentMode: String = "auto"
    var customAccentHex: String = "#1F7A5C"
    var glassTone: String = "light"
    var localWallpaperPath: String? = nil
    var localScrimOpacity: Double = 0.16
    var localBlurRadius: Double = 0.0

    struct AccentSwatch: Identifiable, Sendable {
        let name: String
        let hex: String
        var id: String { hex }
    }

    static let accentSwatches: [AccentSwatch] = [
        AccentSwatch(name: "森林绿", hex: "#1F7A5C"),
        AccentSwatch(name: "晴空蓝", hex: "#2563EB"),
        AccentSwatch(name: "暖琥珀", hex: "#C26D1F"),
        AccentSwatch(name: "丁香紫", hex: "#7C3AED"),
        AccentSwatch(name: "珊瑚红", hex: "#DC4C3E"),
    ]

    static func load() -> NativeDesktopThemePreferences {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(NativeDesktopThemePreferences.self, from: data) else {
            return NativeDesktopThemePreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

struct NativeDesktopWallpaperPalette {
    let id: String
    let title: String
    let colors: [Color]
    let accent: Color
    let primaryInk: Color

    var secondaryInk: Color { primaryInk.opacity(0.62) }

    static let all: [NativeDesktopWallpaperPalette] = [
        NativeDesktopWallpaperPalette(
            id: "morning-paper",
            title: "晨光暖白",
            colors: [
                Color(red: 0.28, green: 0.36, blue: 0.34),
                Color(red: 0.54, green: 0.62, blue: 0.56),
                Color(red: 0.94, green: 0.89, blue: 0.78),
                Color(red: 0.36, green: 0.48, blue: 0.44),
                Color(red: 0.72, green: 0.77, blue: 0.70),
                Color(red: 0.96, green: 0.91, blue: 0.82),
                Color(red: 0.22, green: 0.30, blue: 0.29),
                Color(red: 0.46, green: 0.54, blue: 0.49),
                Color(red: 0.82, green: 0.78, blue: 0.68),
            ],
            accent: Color(red: 0.14, green: 0.46, blue: 0.35),
            primaryInk: Color(red: 0.12, green: 0.23, blue: 0.20)
        ),
        NativeDesktopWallpaperPalette(
            id: "forest-mist",
            title: "森林浅绿",
            colors: [
                Color(red: 0.13, green: 0.30, blue: 0.25),
                Color(red: 0.25, green: 0.49, blue: 0.38),
                Color(red: 0.86, green: 0.78, blue: 0.56),
                Color(red: 0.16, green: 0.39, blue: 0.33),
                Color(red: 0.44, green: 0.66, blue: 0.52),
                Color(red: 0.93, green: 0.84, blue: 0.66),
                Color(red: 0.09, green: 0.20, blue: 0.18),
                Color(red: 0.19, green: 0.36, blue: 0.31),
                Color(red: 0.66, green: 0.62, blue: 0.48),
            ],
            accent: Color(red: 0.14, green: 0.48, blue: 0.35),
            primaryInk: Color(red: 0.10, green: 0.24, blue: 0.20)
        ),
        NativeDesktopWallpaperPalette(
            id: "sky-breeze",
            title: "晴空淡蓝",
            colors: [
                Color(red: 0.12, green: 0.27, blue: 0.47),
                Color(red: 0.24, green: 0.52, blue: 0.78),
                Color(red: 0.76, green: 0.88, blue: 0.96),
                Color(red: 0.17, green: 0.40, blue: 0.65),
                Color(red: 0.42, green: 0.68, blue: 0.86),
                Color(red: 0.95, green: 0.85, blue: 0.74),
                Color(red: 0.10, green: 0.22, blue: 0.37),
                Color(red: 0.22, green: 0.44, blue: 0.62),
                Color(red: 0.70, green: 0.76, blue: 0.82),
            ],
            accent: Color(red: 0.16, green: 0.44, blue: 0.76),
            primaryInk: Color(red: 0.10, green: 0.20, blue: 0.32)
        ),
        NativeDesktopWallpaperPalette(
            id: "warm-linen",
            title: "纸感米黄",
            colors: [
                Color(red: 0.38, green: 0.22, blue: 0.14),
                Color(red: 0.68, green: 0.42, blue: 0.24),
                Color(red: 0.95, green: 0.82, blue: 0.60),
                Color(red: 0.48, green: 0.30, blue: 0.20),
                Color(red: 0.80, green: 0.58, blue: 0.36),
                Color(red: 0.96, green: 0.88, blue: 0.72),
                Color(red: 0.24, green: 0.16, blue: 0.12),
                Color(red: 0.44, green: 0.32, blue: 0.24),
                Color(red: 0.76, green: 0.68, blue: 0.54),
            ],
            accent: Color(red: 0.74, green: 0.42, blue: 0.15),
            primaryInk: Color(red: 0.26, green: 0.17, blue: 0.12)
        ),
    ]

    static func resolve(for wallpaper: DesktopWallpaper) -> NativeDesktopWallpaperPalette {
        if case let .preset(id) = wallpaper,
           let match = all.first(where: { $0.id == id }) {
            return match
        }
        return all[1]
    }
}

/// AppKit 侧液态玻璃容器工厂（用于需要原生 NSView 的宿主场景）。
@MainActor
enum NativeGlassFactory {
    static func makeSurfaceView(cornerRadius: CGFloat, tintColor: NSColor? = nil) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            if let tintColor {
                glass.tintColor = tintColor
            }
            return glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = cornerRadius
            effect.layer?.masksToBounds = true
            return effect
        }
    }
}

// MARK: - Native Liquid Glass App Toolbar (Fullscreen App Chrome)

@MainActor
final class NativeAppToolbarModel: ObservableObject {
    @Published var title: String = ""
}

@MainActor
struct NativeAppToolbarView: View {
    @ObservedObject var model: NativeAppToolbarModel
    let onBackHome: () -> Void
    let onOpenParent: () -> Void

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)

            toolbarRow
                .padding(.horizontal, 14)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.09))
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private var toolbarRow: some View {
        let content = HStack(spacing: 12) {
            Button(action: onBackHome) {
                Label("返回首页", systemImage: "chevron.left")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .xiaoyaLiquidGlass(
                in: Capsule(),
                tint: Color(red: 0.14, green: 0.48, blue: 0.35).opacity(0.24),
                interactive: true
            )

            Spacer()

            Text(model.title)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .xiaoyaLiquidGlass(in: Capsule())

            Spacer()

            Button(action: onOpenParent) {
                Label("家长入口", systemImage: "lock.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .xiaoyaLiquidGlass(in: Capsule(), interactive: true)
        }

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) { content }
        } else {
            content
        }
    }
}
