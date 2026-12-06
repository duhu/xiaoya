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

// MARK: - Child-Friendly macOS Simulated App Window (Cute Candy Controls + Drag + Resize + Minimize)

@MainActor
final class SimulatedAppWindowModel: ObservableObject {
    @Published var appId: String = ""
    @Published var title: String = ""
    @Published var iconURL: URL? = nil
    @Published var isMaximized: Bool = false
    @Published var isImmersive: Bool = false
    @Published var isResizable: Bool = true
    @Published var canMinimize = true
}

private struct CuteCandyWindowButton: View {
    let color: Color
    let symbol: String
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.92), color],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.65), lineWidth: 1.1)
                    )
                    .overlay(
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.42), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                            .padding(2)
                    )
                    .shadow(color: color.opacity(isHovered ? 0.45 : 0.24), radius: isHovered ? 5 : 2.5, y: 1.5)

                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
            .scaleEffect(isPressed ? 0.88 : (isHovered ? 1.12 : 1.0))
            .animation(XiaoyaMotion.playful, value: isHovered)
            .animation(XiaoyaMotion.press, value: isPressed)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover { hovering in
            isHovered = hovering
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .help(helpText)
    }
}

@MainActor
struct NativeAppWindowTitleBarView: View {
    @ObservedObject var model: SimulatedAppWindowModel
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onToggleMaximize: () -> Void
    let onReload: () -> Void

    var body: some View {
        if model.isImmersive {
            HStack(spacing: 4) {
                candyButtons
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .xiaoyaLiquidGlass(in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        } else {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)

                HStack(spacing: 10) {
                    candyButtons

                    Spacer(minLength: 8)

                    HStack(spacing: 7) {
                        if let iconURL = model.iconURL, let img = NSImage(contentsOf: iconURL) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 19, height: 19)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        Text(model.title)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary.opacity(0.88))
                            .lineLimit(1)
                    }
                    .allowsHitTesting(false)

                    Spacer(minLength: 8)

                    HStack(spacing: 6) {
                        Button(action: onReload) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(XiaoyaChipButtonStyle(accent: .accentColor, shape: Circle(), hoverScale: 1.08))
                        .help("重新加载页面")
                    }
                    .frame(width: 98, alignment: .trailing)
                }
                .padding(.horizontal, 12)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 1)
            }
        }
    }

    private var candyButtons: some View {
        HStack(spacing: 4) {
            CuteCandyWindowButton(
                color: Color(red: 0.98, green: 0.42, blue: 0.40),
                symbol: "xmark",
                helpText: "关掉应用",
                action: onClose
            )
            CuteCandyWindowButton(
                color: Color(red: 0.98, green: 0.73, blue: 0.22),
                symbol: "minus",
                helpText: model.canMinimize ? "收起到程序坞（继续运行）" : "仅原生桌面支持收起到程序坞",
                action: onMinimize
            )
            .disabled(!model.canMinimize)
            .opacity(model.canMinimize ? 1 : 0.45)
            CuteCandyWindowButton(
                color: Color(red: 0.17, green: 0.77, blue: 0.48),
                symbol: model.isMaximized
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right",
                helpText: model.isMaximized ? "还原舒适窗口" : "变大铺满",
                action: onToggleMaximize
            )
        }
    }
}

private enum SimulatedAppWindowFrameStore {
    private static let key = "xiaoya.simulatedAppWindowFrames.v1"

    struct SavedRect: Codable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    static func load(appId: String) -> NSRect? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let map = try? JSONDecoder().decode([String: SavedRect].self, from: data),
              let saved = map[appId] else {
            return nil
        }
        return NSRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
    }

    static func save(appId: String, rect: NSRect) {
        guard !appId.isEmpty else { return }
        var map: [String: SavedRect] = {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let decoded = try? JSONDecoder().decode([String: SavedRect].self, from: data) else {
                return [:]
            }
            return decoded
        }()
        map[appId] = SavedRect(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
        if let encoded = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }
}

@MainActor
private final class WindowDragStripView: NSView {
    var onDragBegan: ((NSPoint) -> Void)?
    var onDragChanged: ((NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        onDragBegan?(event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        onDragChanged?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnded?()
    }
}

@MainActor
private final class WindowResizeGripView: NSView {
    var onResizeBegan: ((NSPoint) -> Void)?
    var onResizeChanged: ((NSPoint) -> Void)?
    var onResizeEnded: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.labelColor.withAlphaComponent(0.26).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        path.move(to: NSPoint(x: bounds.width - 5, y: 9))
        path.line(to: NSPoint(x: bounds.width - 9, y: 5))
        path.move(to: NSPoint(x: bounds.width - 5, y: 14))
        path.line(to: NSPoint(x: bounds.width - 14, y: 5))
        path.stroke()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        onResizeBegan?(event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        onResizeChanged?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        onResizeEnded?()
    }
}

/// Simulates a child-friendly macOS floating app window inside the XiaoyaLauncher desktop stage.
@MainActor
final class SimulatedAppWindowHostView: NSView {
    static let titleBarHeight: CGFloat = 44
    static let dockClearance: CGFloat = 86

    let model = SimulatedAppWindowModel()
    private let chromeClipView = NSView()
    private let titleBarContainer = NSView()
    private let dragStrip = WindowDragStripView()
    private let resizeGrip = WindowResizeGripView()
    private let contentSlot = NSView()
    private var titleBarHostingView: NSHostingView<NativeAppWindowTitleBarView>!

    private var minWindowSize = NSSize(width: 520, height: 420)
    private var savedFloatingFrame: NSRect?
    private var dragStartPointInWindow: NSPoint = .zero
    private var dragStartFrame: NSRect = .zero
    private var resizeStartPointInWindow: NSPoint = .zero
    private var resizeStartFrame: NSRect = .zero

    var onCloseRequested: (() -> Void)?
    var onMinimizeRequested: (() -> Void)?
    var onReloadRequested: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.24
        layer?.shadowRadius = 24
        layer?.shadowOffset = CGSize(width: 0, height: -10)

        chromeClipView.wantsLayer = true
        chromeClipView.layer?.masksToBounds = true
        chromeClipView.layer?.cornerRadius = 22
        chromeClipView.layer?.borderWidth = 1
        chromeClipView.layer?.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
        chromeClipView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        chromeClipView.translatesAutoresizingMaskIntoConstraints = true
        addSubview(chromeClipView)

        contentSlot.translatesAutoresizingMaskIntoConstraints = true
        chromeClipView.addSubview(contentSlot)

        titleBarContainer.translatesAutoresizingMaskIntoConstraints = true
        chromeClipView.addSubview(titleBarContainer)

        titleBarHostingView = NSHostingView(
            rootView: NativeAppWindowTitleBarView(
                model: model,
                onClose: { [weak self] in self?.onCloseRequested?() },
                onMinimize: { [weak self] in self?.onMinimizeRequested?() },
                onToggleMaximize: { [weak self] in self?.toggleMaximize(animated: true) },
                onReload: { [weak self] in self?.onReloadRequested?() }
            )
        )
        titleBarHostingView.translatesAutoresizingMaskIntoConstraints = true
        titleBarContainer.addSubview(titleBarHostingView)

        dragStrip.translatesAutoresizingMaskIntoConstraints = true
        dragStrip.onDragBegan = { [weak self] pt in
            guard let self, !self.model.isMaximized else { return }
            self.dragStartPointInWindow = pt
            self.dragStartFrame = self.frame
        }
        dragStrip.onDragChanged = { [weak self] pt in
            guard let self, !self.model.isMaximized, let parent = self.superview else { return }
            let dx = pt.x - self.dragStartPointInWindow.x
            let dy = pt.y - self.dragStartPointInWindow.y
            var next = self.dragStartFrame.offsetBy(dx: dx, dy: dy)
            next = self.clampedFloatingFrame(next, in: parent.bounds)
            self.frame = next
            self.savedFloatingFrame = next
        }
        dragStrip.onDragEnded = { [weak self] in
            guard let self, !self.model.isMaximized else { return }
            SimulatedAppWindowFrameStore.save(appId: self.model.appId, rect: self.frame)
        }
        dragStrip.onDoubleClick = { [weak self] in
            self?.toggleMaximize(animated: true)
        }
        titleBarContainer.addSubview(dragStrip)

        resizeGrip.translatesAutoresizingMaskIntoConstraints = true
        resizeGrip.onResizeBegan = { [weak self] pt in
            guard let self, self.model.isResizable, !self.model.isMaximized else { return }
            self.resizeStartPointInWindow = pt
            self.resizeStartFrame = self.frame
        }
        resizeGrip.onResizeChanged = { [weak self] pt in
            guard let self, self.model.isResizable, !self.model.isMaximized, let parent = self.superview else { return }
            let dx = pt.x - self.resizeStartPointInWindow.x
            let dy = pt.y - self.resizeStartPointInWindow.y
            let newW = max(self.minWindowSize.width, min(parent.bounds.width - 24, self.resizeStartFrame.width + dx))
            let rawH = self.resizeStartFrame.height - dy
            let maxH = max(self.minWindowSize.height, parent.bounds.height - 24)
            let newH = max(self.minWindowSize.height, min(maxH, rawH))
            let newY = self.resizeStartFrame.maxY - newH
            let next = self.clampedFloatingFrame(
                NSRect(x: self.resizeStartFrame.origin.x, y: newY, width: newW, height: newH),
                in: parent.bounds
            )
            self.frame = next
            self.savedFloatingFrame = next
        }
        resizeGrip.onResizeEnded = { [weak self] in
            guard let self, !self.model.isMaximized else { return }
            SimulatedAppWindowFrameStore.save(appId: self.model.appId, rect: self.frame)
        }
        chromeClipView.addSubview(resizeGrip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    func configure(
        appId: String,
        title: String,
        iconURL: URL?,
        spec: AppWindowSpec?,
        stageBounds: NSRect
    ) {
        model.appId = appId
        model.title = title
        model.iconURL = iconURL
        model.isImmersive = (spec?.titleBarStyle == .immersive)
        model.isResizable = spec?.resizable ?? true
        minWindowSize = NSSize(
            width: CGFloat(spec?.minWidth ?? 520),
            height: CGFloat(spec?.minHeight ?? 420)
        )

        let startMaximized = (spec?.defaultSize == .maximized)
        let floatingRect = resolvedInitialFloatingFrame(appId: appId, spec: spec, stageBounds: stageBounds)
        savedFloatingFrame = floatingRect
        model.isMaximized = startMaximized
        frame = startMaximized ? maximizedFrame(in: stageBounds) : floatingRect
        applyChromeAppearance()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func mountContentView(_ contentView: NSView) {
        for sub in contentSlot.subviews {
            sub.removeFromSuperview()
        }
        contentView.translatesAutoresizingMaskIntoConstraints = true
        contentView.autoresizingMask = [.width, .height]
        contentView.frame = contentSlot.bounds
        contentSlot.addSubview(contentView)
    }

    func clearMountedContent() {
        for sub in contentSlot.subviews {
            sub.removeFromSuperview()
        }
    }

    func toggleMaximize(animated: Bool) {
        guard let parent = superview else { return }
        if !model.isMaximized {
            savedFloatingFrame = frame
            SimulatedAppWindowFrameStore.save(appId: model.appId, rect: frame)
            model.isMaximized = true
        } else {
            model.isMaximized = false
        }
        let target = model.isMaximized
            ? maximizedFrame(in: parent.bounds)
            : clampedFloatingFrame(savedFloatingFrame ?? defaultFloatingFrame(spec: nil, stageBounds: parent.bounds), in: parent.bounds)
        applyChromeAppearance()
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.animator().frame = target
            }
        } else {
            frame = target
        }
    }

    func handleStageBoundsChanged(_ stageBounds: NSRect) {
        guard stageBounds.width > 100, stageBounds.height > 100 else { return }
        if model.isMaximized {
            frame = maximizedFrame(in: stageBounds)
        } else {
            let clamped = clampedFloatingFrame(frame, in: stageBounds)
            frame = clamped
            savedFloatingFrame = clamped
        }
    }

    override func layout() {
        super.layout()
        chromeClipView.frame = bounds
        if model.isImmersive {
            contentSlot.frame = chromeClipView.bounds
            let pillW: CGFloat = 116
            let pillH: CGFloat = 38
            titleBarContainer.frame = NSRect(
                x: 12,
                y: chromeClipView.bounds.height - pillH - 12,
                width: pillW,
                height: pillH
            )
            titleBarHostingView.frame = titleBarContainer.bounds
            dragStrip.isHidden = true
        } else {
            let barH = Self.titleBarHeight
            titleBarContainer.frame = NSRect(
                x: 0,
                y: chromeClipView.bounds.height - barH,
                width: chromeClipView.bounds.width,
                height: barH
            )
            titleBarHostingView.frame = titleBarContainer.bounds
            let leftClearance: CGFloat = 114
            let rightClearance: CGFloat = 52
            dragStrip.isHidden = false
            dragStrip.frame = NSRect(
                x: leftClearance,
                y: 0,
                width: max(0, titleBarContainer.bounds.width - leftClearance - rightClearance),
                height: barH
            )
            contentSlot.frame = NSRect(
                x: 0,
                y: 0,
                width: chromeClipView.bounds.width,
                height: max(0, chromeClipView.bounds.height - barH)
            )
        }
        for sub in contentSlot.subviews {
            sub.frame = contentSlot.bounds
        }
        let gripSize: CGFloat = 20
        resizeGrip.isHidden = !model.isResizable || model.isMaximized
        resizeGrip.frame = NSRect(
            x: chromeClipView.bounds.width - gripSize,
            y: 0,
            width: gripSize,
            height: gripSize
        )
    }

    private func applyChromeAppearance() {
        let radius: CGFloat = model.isMaximized ? 0 : 22
        chromeClipView.layer?.cornerRadius = radius
        chromeClipView.layer?.borderWidth = model.isMaximized ? 0 : 1
        layer?.shadowOpacity = model.isMaximized ? 0 : 0.24
        resizeGrip.isHidden = !model.isResizable || model.isMaximized
    }

    private func maximizedFrame(in stageBounds: NSRect) -> NSRect {
        stageBounds
    }

    private func resolvedInitialFloatingFrame(appId: String, spec: AppWindowSpec?, stageBounds: NSRect) -> NSRect {
        if let saved = SimulatedAppWindowFrameStore.load(appId: appId) {
            return clampedFloatingFrame(saved, in: stageBounds)
        }
        return clampedFloatingFrame(defaultFloatingFrame(spec: spec, stageBounds: stageBounds), in: stageBounds)
    }

    private func defaultFloatingFrame(spec: AppWindowSpec?, stageBounds: NSRect) -> NSRect {
        let usableH = max(minWindowSize.height, stageBounds.height - Self.dockClearance - 24)
        let usableW = max(minWindowSize.width, stageBounds.width - 48)
        let preset: NSSize = switch spec?.defaultSize ?? .standard {
        case .compact: NSSize(width: 640, height: 500)
        case .large, .maximized: NSSize(width: stageBounds.width * 0.88, height: usableH * 0.94)
        case .standard: NSSize(width: stageBounds.width * 0.78, height: usableH * 0.88)
        }
        let targetW = min(usableW, max(minWindowSize.width, spec?.defaultWidth.map { CGFloat($0) } ?? preset.width))
        let targetH = min(usableH, max(minWindowSize.height, spec?.defaultHeight.map { CGFloat($0) } ?? preset.height))
        let x = floor((stageBounds.width - targetW) / 2)
        let y = floor(Self.dockClearance + max(10, (stageBounds.height - Self.dockClearance - targetH) / 2))
        return NSRect(x: x, y: y, width: targetW, height: targetH)
    }

    private func clampedFloatingFrame(_ rect: NSRect, in stageBounds: NSRect) -> NSRect {
        guard stageBounds.width > 100, stageBounds.height > 100 else { return rect }
        let maxW = stageBounds.width - 20
        let maxH = stageBounds.height - 26
        let w = min(maxW, max(minWindowSize.width, rect.width))
        let h = min(maxH, max(minWindowSize.height, rect.height))
        let minX: CGFloat = 10
        let maxX = max(minX, stageBounds.width - w - 10)
        let minY: CGFloat = 16
        let maxY = max(minY, stageBounds.height - h - 10)
        return NSRect(
            x: min(maxX, max(minX, rect.origin.x)),
            y: min(maxY, max(minY, rect.origin.y)),
            width: w,
            height: h
        )
    }
}
