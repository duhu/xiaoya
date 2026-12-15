import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Optional Collapsible Frosted Glass Sidebar (A + B Fused Standard Navigation Component)

struct XiaoyaWindowSidebarItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let symbol: String
    let badgeText: String?
    let badgeIsWarning: Bool
    let badgeIsAccent: Bool

    init(
        id: String,
        title: String,
        symbol: String,
        badgeText: String? = nil,
        badgeIsWarning: Bool = false,
        badgeIsAccent: Bool = false
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.badgeText = badgeText
        self.badgeIsWarning = badgeIsWarning
        self.badgeIsAccent = badgeIsAccent
    }

    init(
        id: String,
        title: String,
        symbol: String,
        badgeCount: Int,
        badgeIsWarning: Bool = false,
        badgeIsAccent: Bool = false
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.badgeText = badgeCount > 0 ? "\(badgeCount)" : nil
        self.badgeIsWarning = badgeIsWarning
        self.badgeIsAccent = badgeIsAccent
    }
}

/// Unified container for multi-group sidebars (e.g. 学习资料) guaranteeing identical spacing,
/// scroll behavior, divider rhythm, and pinned footer alignment with `XiaoyaWindowSidebar`.
struct XiaoyaWindowSidebarContainer<Content: View, Footer: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    init(
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }
    ) {
        self.content = content
        self.footer = footer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 8)

            footer()
        }
    }
}

/// Unified sidebar group heading with optional trailing action (e.g. "+ 新建文件夹").
struct XiaoyaWindowSidebarSectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    init(
        _ title: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(XiaoyaTextSanitizer.clean(title))
                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .lineLimit(1)
            Spacer(minLength: 4)
            trailing()
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
}

/// Unified low-frequency pinned sidebar footer action button (e.g. 家长管理 / 服务与模型设置 / 去小森林).
/// Shares identical corner radius, icon rail alignment, hover elevation, and tactile press across all apps.
struct XiaoyaWindowSidebarFooterAction: View {
    let title: String
    let symbol: String
    let accent: Color
    var isActive: Bool = false
    var helpText: String? = nil
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let activeColor = XiaoyaAccentContrast(accent).onPaper
        let button = Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(
                        isActive || isHovered ? activeColor : XiaoyaPalette.secondaryInk
                    )
                    .frame(width: 20, alignment: .center)

                Text(XiaoyaTextSanitizer.clean(title))
                    .font(XiaoyaType.rounded(14.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(
                        isActive ? activeColor : (isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk)
                    )
                    .lineLimit(1)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9.5)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isActive
                            ? accent.opacity(isHovered ? 0.16 : 0.11)
                            : Color.white.opacity(isHovered ? 0.86 : 0.56)
                    )
                    .shadow(
                        color: XiaoyaPalette.ink.opacity(isHovered ? 0.06 : 0.02),
                        radius: isHovered ? 6 : 2,
                        y: isHovered ? 2 : 1
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isActive
                            ? accent.opacity(0.28)
                            : (isHovered ? XiaoyaPalette.strongHairline : XiaoyaPalette.hairline),
                        lineWidth: 0.85
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isActive)
        .xiaoyaPointerHover { isHovered = $0 }

        if let helpText {
            button.help(helpText)
        } else {
            button
        }
    }
}

/// Unified pinned sidebar footer read-only stat/metric strip (e.g. 肥料与礼券 / 连续坚持天数).
struct XiaoyaWindowSidebarFooterStatCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 8.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.56), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.85)
            )
    }
}

/// Standard collapsible Liquid Glass left sidebar for multi-module desktop apps
/// (e.g., 小芽语文, 学习资料, 成长看板, 小芽作业台).
/// Apps that do not need a sidebar (canvas / single-task / Web apps) simply omit it.
struct XiaoyaWindowSidebar<Footer: View>: View {
    let sectionLabel: String?
    let items: [XiaoyaWindowSidebarItem]
    let selectedId: String
    let accent: Color
    let onSelect: (String) -> Void
    @ViewBuilder let footer: () -> Footer

    init(
        sectionLabel: String? = "学习模块",
        items: [XiaoyaWindowSidebarItem],
        selectedId: String,
        accent: Color,
        onSelect: @escaping (String) -> Void,
        @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }
    ) {
        self.sectionLabel = sectionLabel
        self.items = items
        self.selectedId = selectedId
        self.accent = accent
        self.onSelect = onSelect
        self.footer = footer
    }

    var body: some View {
        XiaoyaWindowSidebarContainer(
            content: {
                VStack(alignment: .leading, spacing: 0) {
                    if let sectionLabel, !sectionLabel.isEmpty {
                        XiaoyaWindowSidebarSectionHeader(sectionLabel)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(items) { item in
                            XiaoyaWindowSidebarRow(
                                item: item,
                                isSelected: item.id == selectedId,
                                accent: accent,
                                onSelect: { onSelect(item.id) }
                            )
                        }
                    }
                }
            },
            footer: footer
        )
    }
}

struct XiaoyaWindowSidebarRow: View {
    let item: XiaoyaWindowSidebarItem
    let isSelected: Bool
    let accent: Color
    let onSelect: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let activeColor = XiaoyaAccentContrast(accent).onPaper
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? activeColor : (isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk))
                    .frame(width: 20, alignment: .center)

                Text(XiaoyaTextSanitizer.clean(item.title))
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(isSelected ? activeColor : (isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let badge = item.badgeText, !badge.isEmpty {
                    let badgeFg: Color = {
                        if item.badgeIsWarning { return XiaoyaPalette.statusCoral }
                        if item.badgeIsAccent { return XiaoyaAccentContrast(accent).onFill }
                        return isSelected ? activeColor : XiaoyaPalette.secondaryInk
                    }()
                    let badgeBg: Color = {
                        if item.badgeIsWarning { return XiaoyaPalette.statusCoral.opacity(0.14) }
                        if item.badgeIsAccent { return accent }
                        return isSelected ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface
                    }()
                    Text(badge)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(badgeFg)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(badgeBg, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.88))
                        .shadow(color: XiaoyaPalette.ink.opacity(0.06), radius: 6, y: 2)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(XiaoyaPalette.ink.opacity(0.055))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isSelected)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
        .xiaoyaPointerHover { isHovered = $0 }
    }
}

// MARK: - Unified Liquid Glass 3-Button Window Control Capsule (─ | ⤢ | ✕)

struct XiaoyaWindowControlCapsule: View {
    let allowsMinimize: Bool
    let allowsFullscreen: Bool
    let isFullscreen: Bool
    let accent: Color
    let onMinimize: () -> Void
    let onToggleFullscreen: () -> Void
    let onCenterReset: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            if allowsMinimize {
                XiaoyaWindowControlGlyphButton(
                    symbol: "minus",
                    hoverTint: XiaoyaPalette.statusAmber,
                    hoverFill: XiaoyaPalette.statusAmber.opacity(0.14),
                    helpText: "收起到程序坞",
                    action: onMinimize
                )
            }

            if allowsFullscreen {
                XiaoyaWindowControlGlyphButton(
                    symbol: isFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    hoverTint: XiaoyaAccentContrast(accent).onPaper,
                    hoverFill: accent.opacity(0.12),
                    helpText: isFullscreen ? "退出全屏" : "全屏展开",
                    action: onToggleFullscreen
                )
            }

            if allowsMinimize || allowsFullscreen {
                Rectangle()
                    .fill(XiaoyaPalette.ink.opacity(0.10))
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 1)
            }

            XiaoyaWindowControlGlyphButton(
                symbol: "xmark",
                hoverTint: XiaoyaPalette.statusCoral,
                hoverFill: XiaoyaPalette.statusCoral.opacity(0.14),
                helpText: "关闭窗口（Esc）",
                action: onClose
            )
        }
        .padding(3)
        .background(Color.white.opacity(0.64), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.78), lineWidth: 0.9))
        .shadow(color: XiaoyaPalette.ink.opacity(0.07), radius: 8, y: 2)
        .contextMenu {
            if !isFullscreen {
                Button("居中并还原默认大小（⌘0）") { onCenterReset() }
            }
            if allowsFullscreen {
                Button(isFullscreen ? "还原标准窗口" : "全屏展开") { onToggleFullscreen() }
            }
            if allowsMinimize {
                Button("收起到程序坞") { onMinimize() }
            }
            Divider()
            Button("关闭窗口", role: .destructive) { onClose() }
        }
    }
}

private struct XiaoyaWindowControlGlyphButton: View {
    let symbol: String
    let hoverTint: Color
    let hoverFill: Color
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isHovered ? hoverTint : XiaoyaPalette.secondaryInk)
                .frame(width: 30, height: 28)
                .background(isHovered ? hoverFill : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .xiaoyaPointerHover { isHovered = $0 }
    }
}

// MARK: - A + B Fused Unified Liquid Glass Window Shell

/// Unified OS-level desktop window shell (A + B Fused Specification):
/// - Borderless top-corner floating Liquid Glass identity pill & 3-button control capsule (Scheme B header)
/// - Optional collapsible frosted-glass left sidebar for multi-module apps (Scheme A navigation)
/// - Safe-bounded drag & bottom-right resize with per-app frame persistence and quiet center/reset (⌘0 / context menu / double-click resize grip)
struct XiaoyaWindowShell<
    Sidebar: View,
    HeaderLeading: View,
    HeaderTrailing: View,
    Content: View,
    OverlayLayer: View
>: View {
    let appId: String
    let title: String
    let subtitle: String?
    let symbol: String
    let emblemText: String?
    let accent: Color
    let geometrySpec: XiaoyaWindowGeometrySpec
    let isFullscreen: Bool
    let hasSidebar: Bool
    let isSidebarCollapsed: Bool
    let usePaperStage: Bool
    let stagePadding: CGFloat
    let toastMessage: String?
    let savedRect: XiaoyaWindowRect?
    let onCommitRect: (XiaoyaWindowRect) -> Void
    let onCenterReset: () -> Void
    let onToggleSidebar: (() -> Void)?
    let onMinimize: () -> Void
    let onToggleFullscreen: () -> Void
    let onClose: () -> Void
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let headerLeading: () -> HeaderLeading
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content
    @ViewBuilder let overlayLayer: () -> OverlayLayer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOriginRect: XiaoyaWindowRect?
    @State private var liveDragRect: XiaoyaWindowRect?
    @State private var resizeOriginRect: XiaoyaWindowRect?
    @State private var liveResizeRect: XiaoyaWindowRect?
    @State private var isHoveringResizeGrip = false

    private let sidebarWidth: CGFloat = 222

    init(
        appId: String,
        title: String,
        subtitle: String? = nil,
        symbol: String = "app",
        emblemText: String? = nil,
        accent: Color,
        geometrySpec: XiaoyaWindowGeometrySpec = XiaoyaWindowGeometrySpec(),
        isFullscreen: Bool = false,
        hasSidebar: Bool = false,
        isSidebarCollapsed: Bool = false,
        usePaperStage: Bool = true,
        stagePadding: CGFloat = 22,
        toastMessage: String? = nil,
        savedRect: XiaoyaWindowRect? = nil,
        onCommitRect: @escaping (XiaoyaWindowRect) -> Void = { _ in },
        onCenterReset: @escaping () -> Void = {},
        onToggleSidebar: (() -> Void)? = nil,
        onMinimize: @escaping () -> Void = {},
        onToggleFullscreen: @escaping () -> Void = {},
        onClose: @escaping () -> Void,
        @ViewBuilder sidebar: @escaping () -> Sidebar,
        @ViewBuilder headerLeading: @escaping () -> HeaderLeading = { EmptyView() },
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder overlayLayer: @escaping () -> OverlayLayer = { EmptyView() }
    ) {
        self.appId = appId
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.emblemText = emblemText
        self.accent = accent
        self.geometrySpec = geometrySpec
        self.isFullscreen = isFullscreen
        self.hasSidebar = hasSidebar
        self.isSidebarCollapsed = isSidebarCollapsed
        self.usePaperStage = usePaperStage
        self.stagePadding = stagePadding
        self.toastMessage = toastMessage
        self.savedRect = savedRect
        self.onCommitRect = onCommitRect
        self.onCenterReset = onCenterReset
        self.onToggleSidebar = onToggleSidebar
        self.onMinimize = onMinimize
        self.onToggleFullscreen = onToggleFullscreen
        self.onClose = onClose
        self.sidebar = sidebar
        self.headerLeading = headerLeading
        self.headerTrailing = headerTrailing
        self.content = content
        self.overlayLayer = overlayLayer
    }

    var body: some View {
        GeometryReader { proxy in
            let containerSize = XiaoyaWindowSize(
                width: Double(proxy.size.width),
                height: Double(proxy.size.height)
            )
            let stageBounds = XiaoyaWindowGeometryEngine.safeStageBounds(containerSize: containerSize)
            let baseRect: XiaoyaWindowRect = {
                if let saved = savedRect {
                    return XiaoyaWindowGeometryEngine.clampedRect(saved, spec: geometrySpec, stageBounds: stageBounds)
                }
                return XiaoyaWindowGeometryEngine.defaultCenteredRect(spec: geometrySpec, stageBounds: stageBounds)
            }()
            let activeRect = liveDragRect ?? liveResizeRect ?? baseRect
            let isManipulating = (liveDragRect != nil || liveResizeRect != nil)
            let outerCorner: CGFloat = isFullscreen ? 0 : 24

            ZStack(alignment: .topLeading) {
                // Subtle ambient dim behind floating window (does not swallow Dock/top bar)
                if !isFullscreen {
                    Color.black.opacity(0.14)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                // Subtle dashed safe-bounds guide while dragging or resizing
                if isManipulating && !isFullscreen {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            Color.white.opacity(0.42),
                            style: StrokeStyle(lineWidth: 1.4, dash: [6, 5])
                        )
                        .frame(width: CGFloat(stageBounds.width), height: CGFloat(stageBounds.height))
                        .offset(x: CGFloat(stageBounds.x), y: CGFloat(stageBounds.y))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // Quiet ⌘0 shortcut for center & reset
                Button("") {
                    onCenterReset()
                }
                .keyboardShortcut("0", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0)
                .allowsHitTesting(false)

                // Window Frame
                windowBody(
                    outerCorner: outerCorner,
                    baseRect: baseRect,
                    stageBounds: stageBounds
                )
                .frame(
                    width: isFullscreen ? proxy.size.width : CGFloat(activeRect.width),
                    height: isFullscreen ? proxy.size.height : CGFloat(activeRect.height)
                )
                .offset(
                    x: isFullscreen ? 0 : CGFloat(activeRect.x),
                    y: isFullscreen ? 0 : CGFloat(activeRect.y)
                )
                .animation(
                    isManipulating ? nil : XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion),
                    value: isFullscreen
                )
                .animation(
                    isManipulating ? nil : XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion),
                    value: savedRect
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func windowBody(
        outerCorner: CGFloat,
        baseRect: XiaoyaWindowRect,
        stageBounds: XiaoyaWindowRect
    ) -> some View {
        let showExpandedSidebar = hasSidebar && !isSidebarCollapsed

        HStack(spacing: 0) {
            if showExpandedSidebar {
                VStack(alignment: .leading, spacing: 0) {
                    // Integrated sidebar identity header (also drags the window)
                    HStack(spacing: 9) {
                        emblemBadge(circular: false)
                        Text(XiaoyaTextSanitizer.clean(title))
                            .font(XiaoyaType.rounded(16.5, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let onToggleSidebar {
                            Button(action: onToggleSidebar) {
                                Image(systemName: "sidebar.leading")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .frame(width: 28, height: 28)
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("收起导航栏")
                            .xiaoyaPointerHover()
                        }
                    }
                    .frame(height: 36)
                    .padding(.bottom, 12)
                    .contentShape(Rectangle())
                    .gesture(windowDragGesture(baseRect: baseRect, stageBounds: stageBounds))
                    .onTapGesture(count: 2) {
                        if geometrySpec.allowsFullscreen { onToggleFullscreen() }
                    }

                    sidebar()
                }
                .padding(.top, 12)
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
                .frame(width: sidebarWidth)
                .frame(maxHeight: .infinity)
                .background(
                    Color(red: 0.949, green: 0.961, blue: 0.949).opacity(0.56),
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: outerCorner,
                        bottomLeadingRadius: outerCorner,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                )
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(XiaoyaPalette.hairline)
                        .frame(width: 1)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }

            // Right (or full-width) main pane with borderless top-corner floating header
            VStack(spacing: 0) {
                floatingTopBar(
                    showExpandedSidebar: showExpandedSidebar,
                    baseRect: baseRect,
                    stageBounds: stageBounds
                )

                // Stage Surface
                Group {
                    if usePaperStage {
                        XiaoyaPalette.luminousStageGradient
                            .overlay {
                                content()
                                    .padding(stagePadding)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(XiaoyaPalette.specularRim, lineWidth: 0.9)
                            )
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                    } else {
                        content()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 18, style: .continuous))
                            .padding(.horizontal, isFullscreen ? 0 : 12)
                            .padding(.bottom, isFullscreen ? 0 : 12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: outerCorner, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: outerCorner, style: .continuous))
        .overlay {
            if !isFullscreen {
                RoundedRectangle(cornerRadius: outerCorner, style: .continuous)
                    .strokeBorder(XiaoyaPalette.specularRim, lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: Color.black.opacity(isFullscreen ? 0 : 0.20),
            radius: isFullscreen ? 0 : 32,
            y: isFullscreen ? 0 : 14
        )
        .overlay(alignment: .bottomTrailing) {
            if geometrySpec.allowsResize && !isFullscreen {
                resizeGrip(baseRect: baseRect, stageBounds: stageBounds)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let resizing = liveResizeRect {
                Text("\(Int(resizing.width)) × \(Int(resizing.height))")
                    .font(XiaoyaType.mono(XiaoyaType.floor, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(XiaoyaPalette.ink.opacity(0.86), in: Capsule())
                    .padding(.trailing, 18)
                    .padding(.bottom, 18)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = toastMessage, !toast.isEmpty {
                let cleaned = XiaoyaTextSanitizer.clean(toast)
                if !cleaned.isEmpty {
                    HStack(spacing: 7) {
                        Circle().fill(accent).frame(width: 6, height: 6)
                        Text(cleaned)
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(XiaoyaPalette.ink.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                    .padding(.bottom, isFullscreen ? 24 : 28)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .overlay {
            overlayLayer()
        }
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: isSidebarCollapsed)
    }

    @ViewBuilder
    private func floatingTopBar(
        showExpandedSidebar: Bool,
        baseRect: XiaoyaWindowRect,
        stageBounds: XiaoyaWindowRect
    ) -> some View {
        HStack(spacing: 10) {
            if !showExpandedSidebar {
                // Scheme B airy floating glass identity capsule
                HStack(spacing: 8) {
                    if hasSidebar, let onToggleSidebar {
                        Button(action: onToggleSidebar) {
                            Image(systemName: "sidebar.leading")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                        .help("展开导航栏")
                        .xiaoyaPointerHover()
                    }
                    emblemBadge(circular: true)
                    Text(XiaoyaTextSanitizer.clean(title))
                        .font(XiaoyaType.rounded(15.5, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Rectangle()
                            .fill(XiaoyaPalette.hairline)
                            .frame(width: 1, height: 13)
                        Text(XiaoyaTextSanitizer.clean(subtitle))
                            .font(XiaoyaType.system(XiaoyaType.floor, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 12)
                .frame(height: 36)
                .background(Color.white.opacity(0.64), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.78), lineWidth: 0.9))
                .shadow(color: XiaoyaPalette.ink.opacity(0.06), radius: 8, y: 2)
            }

            headerLeading()

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                headerTrailing()

                XiaoyaWindowControlCapsule(
                    allowsMinimize: geometrySpec.allowsMinimize,
                    allowsFullscreen: geometrySpec.allowsFullscreen,
                    isFullscreen: isFullscreen,
                    accent: accent,
                    onMinimize: onMinimize,
                    onToggleFullscreen: onToggleFullscreen,
                    onCenterReset: onCenterReset,
                    onClose: onClose
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        .gesture(windowDragGesture(baseRect: baseRect, stageBounds: stageBounds))
        .onTapGesture(count: 2) {
            if geometrySpec.allowsFullscreen { onToggleFullscreen() }
        }
        .contextMenu {
            if !isFullscreen {
                Button("居中并还原默认大小（⌘0）") { onCenterReset() }
            }
            if geometrySpec.allowsFullscreen {
                Button(isFullscreen ? "还原标准窗口" : "全屏展开") { onToggleFullscreen() }
            }
            if geometrySpec.allowsMinimize {
                Button("收起到程序坞") { onMinimize() }
            }
        }
    }

    @ViewBuilder
    private func emblemBadge(circular: Bool) -> some View {
        let cornerRadius: CGFloat = circular ? 13 : 8
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape
                .fill(accent.opacity(0.11))
                .frame(width: 26, height: 26)
                .overlay(
                    shape.strokeBorder(accent.opacity(0.22), lineWidth: 0.8)
                )
            if let emblemText, !emblemText.isEmpty {
                Text(emblemText)
                    .font(.custom("STKaiti", size: 16).weight(.bold))
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .semibold))
            }
        }
        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
    }

    private func windowDragGesture(
        baseRect: XiaoyaWindowRect,
        stageBounds: XiaoyaWindowRect
    ) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                guard !isFullscreen else { return }
                let origin = dragOriginRect ?? baseRect
                if dragOriginRect == nil { dragOriginRect = origin }
                liveDragRect = XiaoyaWindowGeometryEngine.applyDrag(
                    originRect: origin,
                    deltaX: Double(value.translation.width),
                    deltaY: Double(value.translation.height),
                    spec: geometrySpec,
                    stageBounds: stageBounds
                )
            }
            .onEnded { _ in
                defer {
                    dragOriginRect = nil
                    liveDragRect = nil
                }
                if let finalRect = liveDragRect {
                    onCommitRect(finalRect)
                }
            }
    }

    @ViewBuilder
    private func resizeGrip(
        baseRect: XiaoyaWindowRect,
        stageBounds: XiaoyaWindowRect
    ) -> some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: size.width - 5, y: size.height - 11))
            path.addLine(to: CGPoint(x: size.width - 11, y: size.height - 5))
            path.move(to: CGPoint(x: size.width - 5, y: size.height - 16))
            path.addLine(to: CGPoint(x: size.width - 16, y: size.height - 5))
            context.stroke(
                path,
                with: .color(XiaoyaPalette.secondaryInk.opacity(isHoveringResizeGrip ? 0.72 : 0.34)),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
            )
        }
        .frame(width: 24, height: 24)
        .contentShape(Rectangle())
        .help("拖拽调整窗口大小（双击居中还原）")
        .onHover { hovering in
            guard hovering != isHoveringResizeGrip else { return }
            isHoveringResizeGrip = hovering
            if hovering {
                NSCursor.crosshair.push()
            } else {
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHoveringResizeGrip {
                isHoveringResizeGrip = false
                NSCursor.pop()
            }
        }
        .onTapGesture(count: 2) {
            onCenterReset()
        }
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let origin = resizeOriginRect ?? baseRect
                    if resizeOriginRect == nil { resizeOriginRect = origin }
                    liveResizeRect = XiaoyaWindowGeometryEngine.applyResize(
                        originRect: origin,
                        deltaWidth: Double(value.translation.width),
                        deltaHeight: Double(value.translation.height),
                        spec: geometrySpec,
                        stageBounds: stageBounds
                    )
                }
                .onEnded { _ in
                    defer {
                        resizeOriginRect = nil
                        liveResizeRect = nil
                    }
                    if let finalRect = liveResizeRect {
                        onCommitRect(finalRect)
                    }
                }
        )
    }
}

// MARK: - Convenience Initializer for Apps Without Sidebar

extension XiaoyaWindowShell where Sidebar == EmptyView {
    init(
        appId: String,
        title: String,
        subtitle: String? = nil,
        symbol: String = "app",
        emblemText: String? = nil,
        accent: Color,
        geometrySpec: XiaoyaWindowGeometrySpec = XiaoyaWindowGeometrySpec(),
        isFullscreen: Bool = false,
        usePaperStage: Bool = true,
        stagePadding: CGFloat = 22,
        toastMessage: String? = nil,
        savedRect: XiaoyaWindowRect? = nil,
        onCommitRect: @escaping (XiaoyaWindowRect) -> Void = { _ in },
        onCenterReset: @escaping () -> Void = {},
        onMinimize: @escaping () -> Void = {},
        onToggleFullscreen: @escaping () -> Void = {},
        onClose: @escaping () -> Void,
        @ViewBuilder headerLeading: @escaping () -> HeaderLeading = { EmptyView() },
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder overlayLayer: @escaping () -> OverlayLayer = { EmptyView() }
    ) {
        self.init(
            appId: appId,
            title: title,
            subtitle: subtitle,
            symbol: symbol,
            emblemText: emblemText,
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: false,
            isSidebarCollapsed: true,
            usePaperStage: usePaperStage,
            stagePadding: stagePadding,
            toastMessage: toastMessage,
            savedRect: savedRect,
            onCommitRect: onCommitRect,
            onCenterReset: onCenterReset,
            onToggleSidebar: nil,
            onMinimize: onMinimize,
            onToggleFullscreen: onToggleFullscreen,
            onClose: onClose,
            sidebar: { EmptyView() },
            headerLeading: headerLeading,
            headerTrailing: headerTrailing,
            content: content,
            overlayLayer: overlayLayer
        )
    }
}
