import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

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

// MARK: - Native 16pt Grid Desktop ViewModel

struct NativeEmbeddedSlotRequest: Equatable, Sendable {
    let widgetId: String
    let appId: String
    let frame: EmbeddedWidgetFrame
}

struct NativeTaskItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subject: String
    let completed: Bool
    let appId: String?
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

@MainActor
final class NativeDesktopViewModel: ObservableObject {
    static let cellSize: CGFloat = 16

    @Published var layout: DesktopLayout
    @Published var apps: [DiscoveredAppEntry]
    @Published var isEditing = false
    @Published var canEdit = true
    @Published var isManaged = false
    @Published var baseETag: String?
    @Published var dockConfig = DesktopDockConfig()
    @Published var isOnline = true
    @Published var pendingSyncCount = 0
    @Published var tasks: [NativeTaskItem] = []
    @Published var appSummaries: [String: JSONValue] = [:]
    @Published var themePrefs = NativeDesktopThemePreferences.load() {
        didSet { themePrefs.save() }
    }
    @Published var statusNotice: String?
    @Published var isErrorNotice = false
    @Published var syncGeneration = 0

    let wallpapersDirectory: URL?
    let stagedWallpapersDirectory: URL?

    private var noticeDismissTask: Task<Void, Never>?

    init(
        layout: DesktopLayout = DesktopCatalog.defaultLayout(enabledAppIds: []),
        apps: [DiscoveredAppEntry] = [],
        wallpapersDirectory: URL? = nil,
        stagedWallpapersDirectory: URL? = nil
    ) {
        self.layout = Self.ensureGridLayout(layout)
        self.apps = apps
        self.wallpapersDirectory = wallpapersDirectory
        self.stagedWallpapersDirectory = stagedWallpapersDirectory
    }

    func applyLoadedPayload(_ payload: JSONValue) {
        guard let obj = payload.objectValue else { return }
        if let layoutJSON = obj["layout"], let parsed = DesktopLayout.from(json: layoutJSON) {
            self.layout = Self.ensureGridLayout(parsed)
        }
        if case let .bool(managed)? = obj["managed"] {
            self.isManaged = managed
        } else {
            self.isManaged = false
        }
        if case let .bool(editable)? = obj["canEdit"] {
            self.canEdit = editable
        } else {
            self.canEdit = true
        }
        if let etag = obj["baseETag"]?.stringValue {
            self.baseETag = etag
        } else {
            self.baseETag = nil
        }
        if let dockJSON = obj["dock"], let parsedDock = DesktopDockConfig.from(json: dockJSON) {
            self.dockConfig = parsedDock
        }
        if !canEdit && isEditing {
            isEditing = false
        }
    }

    func updateConnectionStatus(online: Bool, pendingSyncCount: Int) {
        self.isOnline = online
        self.pendingSyncCount = pendingSyncCount
    }

    func applyStatusPayload(_ payload: JSONValue) {
        guard let obj = payload.objectValue else { return }
        if case let .bool(online)? = obj["online"] {
            self.isOnline = online
        }
        if let pending = obj["pendingSyncCount"]?.intValue {
            self.pendingSyncCount = pending
        }
        if case let .array(taskValues)? = obj["tasks"] {
            self.tasks = taskValues.compactMap { item in
                guard let t = item.objectValue,
                      let id = t["taskId"]?.stringValue,
                      let title = t["title"]?.stringValue else { return nil }
                let subject = t["subject"]?.stringValue ?? "学习"
                let completed = (t["status"]?.stringValue == "completed")
                let appId = t["appId"]?.stringValue
                return NativeTaskItem(id: id, title: title, subject: subject, completed: completed, appId: appId)
            }
        }
        if let summaryMap = obj["appSummaries"]?.objectValue {
            self.appSummaries = summaryMap
        }
    }

    func requestEmbeddedSync() {
        syncGeneration &+= 1
    }

    func showNotice(_ text: String, isError: Bool = false) {
        noticeDismissTask?.cancel()
        statusNotice = text
        isErrorNotice = isError
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard let self, !Task.isCancelled else { return }
            self.statusNotice = nil
        }
    }

    var enabledApps: [DiscoveredAppEntry] {
        apps.filter(\.isEnabled)
    }

    var dockApps: [DiscoveredAppEntry] {
        let enabled = enabledApps
        guard let pinned = dockConfig.pinnedAppIds else { return enabled }
        let byId = Dictionary(uniqueKeysWithValues: enabled.map { ($0.id, $0) })
        return pinned.compactMap { byId[$0] }
    }

    var liveAppCandidates: [DiscoveredAppEntry] {
        enabledApps.filter { $0.allowDesktopWidget && $0.manifest.desktopWidget?.enabled == true }
    }

    var currentLiveAppCount: Int {
        layout.widgets.filter { $0.type == "live-app" }.count
    }

    func hasWidget(type: String) -> Bool {
        layout.widgets.contains { $0.type == type }
    }

    func hasLiveApp(appId: String) -> Bool {
        layout.widgets.contains { $0.type == "live-app" && $0.settings["appId"]?.stringValue == appId }
    }

    func hasSummaryCard(appId: String) -> Bool {
        layout.widgets.contains { $0.type == "app-summary" && $0.settings["appId"]?.stringValue == appId }
    }

    func declarativeCard(forAppId appId: String) -> DeclarativeCardDocument {
        let app = apps.first { $0.id == appId }
        let appName = app?.manifest.name ?? appId
        if let root = app?.assetRoot {
            let cardURL = root.appendingPathComponent("native-card.json")
            if let custom = DeclarativeCardDocument.decode(from: cardURL) {
                return custom
            }
        }
        if let summary = appSummaries[appId],
           let adapted = DeclarativeCardDocument.fromSummary(appName: appName, summary: summary) {
            return adapted
        }
        return DeclarativeCardDocument.sampleLearningShowcase(appName: appName)
    }

    func customWallpaperImage() -> NSImage? {
        guard case let .custom(assetId, ext, _) = layout.wallpaper else { return nil }
        let fileName = "\(assetId).\(ext.lowercased())"
        if let dir = wallpapersDirectory {
            let committedURL = dir.appendingPathComponent(fileName)
            if let img = NSImage(contentsOf: committedURL) {
                return img
            }
        }
        if let stagedDir = stagedWallpapersDirectory {
            let stagedURL = stagedDir.appendingPathComponent(fileName)
            if let img = NSImage(contentsOf: stagedURL) {
                return img
            }
        }
        return nil
    }

    static func catalogEntry(for type: String) -> WidgetCatalogEntry? {
        DesktopCatalog.availableWidgets.first { $0.type == type }
    }

    static func sizeBounds(for widget: DesktopWidgetInstance, apps: [DiscoveredAppEntry]) -> (minCol: Int, maxCol: Int, minRow: Int, maxRow: Int) {
        let entry = catalogEntry(for: widget.type)
        var minCol = entry?.minColSpan ?? 10
        let maxCol = entry?.maxColSpan ?? 96
        var minRow = entry?.minRowSpan ?? 6
        let maxRow = entry?.maxRowSpan ?? 72

        if widget.type == "live-app",
           let appId = widget.settings["appId"]?.stringValue,
           let spec = apps.first(where: { $0.id == appId })?.manifest.desktopWidget {
            minCol = max(minCol, min(maxCol, spec.minColSpan))
            minRow = max(minRow, min(maxRow, spec.minRowSpan))
        }
        return (minCol, maxCol, minRow, maxRow)
    }

    static func rectanglesOverlap(
        colA: Int, rowA: Int, wA: Int, hA: Int,
        colB: Int, rowB: Int, wB: Int, hB: Int
    ) -> Bool {
        colA < (colB + wB) && (colA + wA) > colB && rowA < (rowB + hB) && (rowA + hA) > rowB
    }

    static func hasCollision(
        col: Int, row: Int, colSpan: Int, rowSpan: Int,
        ignoring widgetId: String?,
        in widgets: [DesktopWidgetInstance]
    ) -> Bool {
        for other in widgets where other.id != widgetId {
            if rectanglesOverlap(
                colA: col, rowA: row, wA: colSpan, hA: rowSpan,
                colB: other.col, rowB: other.row, wB: other.colSpan, hB: other.rowSpan
            ) {
                return true
            }
        }
        return false
    }

    static func findOpenSlot(
        colSpan: Int,
        rowSpan: Int,
        gridCols: Int,
        gridRows: Int,
        existing: [DesktopWidgetInstance]
    ) -> (col: Int, row: Int)? {
        guard colSpan <= gridCols, rowSpan <= gridRows else { return nil }
        for row in 0...(gridRows - rowSpan) {
            for col in 0...(gridCols - colSpan) {
                if !hasCollision(col: col, row: row, colSpan: colSpan, rowSpan: rowSpan, ignoring: nil, in: existing) {
                    return (col, row)
                }
            }
        }
        return nil
    }

    /// Normalizes legacy 12-column layouts (`rows == nil`) onto the 16pt grid so edits and saves stay schema-valid.
    static func ensureGridLayout(_ raw: DesktopLayout) -> DesktopLayout {
        if raw.rows != nil {
            return raw.removingDuplicateLiveApps()
        }
        let targetCols = 64
        let targetRows = 40
        var placed: [DesktopWidgetInstance] = []
        var seenSingletons: Set<String> = []
        var seenLiveApps: Set<String> = []

        for widget in raw.widgets {
            guard let entry = catalogEntry(for: widget.type) else { continue }
            if !entry.allowMultiple && !seenSingletons.insert(widget.type).inserted { continue }
            if widget.type == "live-app" {
                guard seenLiveApps.count < DesktopLayout.maxLiveAppWidgets,
                      let appId = widget.settings["appId"]?.stringValue,
                      AppRegistry.isValidAppId(appId),
                      seenLiveApps.insert(appId).inserted else { continue }
            }
            let w = entry.defaultSize.colSpan
            let h = entry.defaultSize.rowSpan
            if let slot = findOpenSlot(colSpan: w, rowSpan: h, gridCols: targetCols, gridRows: targetRows, existing: placed) {
                placed.append(
                    DesktopWidgetInstance(
                        id: widget.id,
                        type: widget.type,
                        col: slot.col,
                        row: slot.row,
                        colSpan: w,
                        rowSpan: h,
                        settings: widget.settings
                    )
                )
            }
        }

        return DesktopLayout(
            schemaVersion: raw.schemaVersion,
            columns: targetCols,
            rows: targetRows,
            wallpaper: raw.wallpaper,
            wallpaperBackdrop: raw.wallpaperBackdrop ?? WallpaperBackdrop(),
            widgets: placed
        )
    }

    func normalizedForSave(
        widgets: [DesktopWidgetInstance],
        wallpaper: DesktopWallpaper? = nil,
        wallpaperBackdrop: WallpaperBackdrop? = nil,
        gridCols: Int,
        gridRows: Int
    ) -> DesktopLayout {
        let requiredCols = widgets.map { $0.col + $0.colSpan }.max() ?? 0
        let requiredRows = widgets.map { $0.row + $0.rowSpan }.max() ?? 0
        let finalCols = min(DesktopLayout.maxGridCells, max(24, max(gridCols, requiredCols)))
        let finalRows = min(DesktopLayout.maxGridCells, max(16, max(gridRows, requiredRows)))
        return DesktopLayout(
            schemaVersion: layout.schemaVersion,
            columns: finalCols,
            rows: finalRows,
            wallpaper: wallpaper ?? layout.wallpaper,
            wallpaperBackdrop: wallpaperBackdrop ?? layout.wallpaperBackdrop ?? WallpaperBackdrop(),
            widgets: widgets
        )
    }
}

private struct ActiveWidgetDrag {
    enum Mode {
        case move
        case resize
    }

    let widgetId: String
    let mode: Mode
    let previewCol: Int
    let previewRow: Int
    let previewColSpan: Int
    let previewRowSpan: Int
    let translation: CGSize
    let isValid: Bool
}

@MainActor
struct LiquidGlassDesktopPrototypeView: View {
    @ObservedObject var viewModel: NativeDesktopViewModel
    let onOpenApp: (String, String?) -> Void
    let onOpenParent: () -> Void
    let onSaveLayout: (DesktopLayout) -> Void
    let onSetEditing: (Bool) -> Void
    let onPickWallpaper: () async -> URL?
    let onToggleTask: (String, Bool) -> Void
    let onSyncEmbeddedWidgets: (Bool, [NativeEmbeddedSlotRequest]) -> Void

    @State private var now = Date()
    @State private var showAddWidgetPopover = false
    @State private var showWallpaperPopover = false
    @State private var hoveredDockAppId: String?
    @State private var activeDrag: ActiveWidgetDrag?
    @State private var gridCols: Int = 64
    @State private var gridRows: Int = 40
    @State private var stageFrameInRoot: CGRect = .zero
    @State private var lastSyncedVisible: Bool?
    @State private var lastSyncedSlots: [NativeEmbeddedSlotRequest] = []

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let cellSize = NativeDesktopViewModel.cellSize

    private var palette: NativeDesktopWallpaperPalette {
        NativeDesktopWallpaperPalette.resolve(for: viewModel.layout.wallpaper)
    }

    private var effectiveAccent: Color {
        if viewModel.themePrefs.accentMode == "custom",
           let custom = Color(xiaoyaHex: viewModel.themePrefs.customAccentHex) {
            return custom
        }
        return palette.accent
    }

    private var effectivePrimaryInk: Color {
        switch viewModel.themePrefs.textToneMode {
        case "light": return Color.white.opacity(0.92)
        case "dark": return Color(red: 0.11, green: 0.22, blue: 0.19)
        case "custom": return Color(xiaoyaHex: viewModel.themePrefs.customTextHex) ?? palette.primaryInk
        default: return viewModel.themePrefs.glassTone == "dark" ? Color.white.opacity(0.92) : palette.primaryInk
        }
    }

    private var effectiveSecondaryInk: Color {
        effectivePrimaryInk.opacity(0.64)
    }

    private var effectiveGlassTint: Color {
        switch viewModel.themePrefs.glassTone {
        case "clear": return Color.white.opacity(0.08)
        case "dark": return Color.black.opacity(0.28)
        default: return Color.white.opacity(0.22)
        }
    }

    private var activeCustomWallpaperImage: NSImage? {
        if let path = viewModel.themePrefs.localWallpaperPath,
           let img = NSImage(contentsOfFile: path) {
            return img
        }
        return viewModel.customWallpaperImage()
    }

    var body: some View {
        ZStack {
            wallpaperLayer

            VStack(spacing: 12) {
                topMenuBar
                    .padding(.top, 12)

                gridStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 18)

                bottomDock
                    .padding(.bottom, 14)
            }

            if let notice = viewModel.statusNotice {
                VStack {
                    Spacer()
                    Text(notice)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(viewModel.isErrorNotice ? .red : effectivePrimaryInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .xiaoyaLiquidGlass(in: Capsule())
                        .padding(.bottom, 92)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.2), value: viewModel.statusNotice)
            }
        }
        .coordinateSpace(name: "desktopRoot")
        .environment(\.xiaoyaGlassTint, effectiveGlassTint)
        .foregroundStyle(effectivePrimaryInk)
        .tint(effectiveAccent)
        .onReceive(ticker) { date in
            now = date
        }
        .onChange(of: viewModel.layout.widgets) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: viewModel.isEditing) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: stageFrameInRoot) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: viewModel.syncGeneration) { _, _ in
            syncEmbeddedSlotsIfNeeded(force: true)
        }
    }

    @ViewBuilder
    private var wallpaperLayer: some View {
        ZStack {
            if let customImage = activeCustomWallpaperImage {
                let hasLocal = viewModel.themePrefs.localWallpaperPath != nil
                let blur = hasLocal ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? 0)
                let scrim = hasLocal ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? 0.16)
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: CGFloat(blur))
                    .overlay(
                        Color.black.opacity(scrim)
                    )
                    .ignoresSafeArea()
            } else {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                        [0.0, 0.5], [0.52, 0.48], [1.0, 0.5],
                        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
                    ],
                    colors: palette.colors
                )
                .animation(.easeInOut(duration: 0.45), value: palette.id)
                .ignoresSafeArea()
            }
        }
    }

    @ViewBuilder
    private var topMenuBar: some View {
        let bar = HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(palette.accent)
                Text("小芽学习桌面")
                    .font(.system(size: 13, weight: .semibold))
                Text("·")
                    .foregroundStyle(.secondary)
                Text(now.formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                Circle()
                    .fill(viewModel.isOnline ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                    .help(viewModel.isOnline ? "在线" : "离线模式")

                if viewModel.pendingSyncCount > 0 {
                    Text("待同步 \(viewModel.pendingSyncCount)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                if viewModel.isEditing {
                    Text("· \(gridCols)×\(gridRows)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .xiaoyaLiquidGlass(in: Capsule())

            Spacer()

            if viewModel.isEditing {
                Button {
                    showAddWidgetPopover.toggle()
                } label: {
                    Label("添加组件", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .xiaoyaLiquidGlass(in: Capsule(), interactive: true)
                .popover(isPresented: $showAddWidgetPopover, arrowEdge: .bottom) {
                    addWidgetPopoverContent
                }
            }

            Button {
                showWallpaperPopover.toggle()
            } label: {
                Label("主题与壁纸", systemImage: "paintpalette.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .xiaoyaLiquidGlass(in: Capsule(), interactive: true)
            .popover(isPresented: $showWallpaperPopover, arrowEdge: .bottom) {
                wallpaperPopoverContent
            }

            if viewModel.canEdit {
                Button {
                    toggleEditingMode()
                } label: {
                    Label(
                        viewModel.isEditing ? "完成编辑" : "编辑桌面",
                        systemImage: viewModel.isEditing ? "checkmark" : "slider.horizontal.3"
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .xiaoyaLiquidGlass(
                    in: Capsule(),
                    tint: viewModel.isEditing ? palette.accent.opacity(0.32) : nil,
                    interactive: true
                )
            }

            Button(action: onOpenParent) {
                Label("家长入口", systemImage: "lock.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .xiaoyaLiquidGlass(in: Capsule(), interactive: true)
        }
        .padding(.horizontal, 18)

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) { bar }
        } else {
            bar
        }
    }

    private var wallpaperPopoverContent: some View {
        let hasLocalWallpaper = viewModel.themePrefs.localWallpaperPath != nil
        let hasCustomWallpaper = activeCustomWallpaperImage != nil
        let scrim = hasLocalWallpaper ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? WallpaperBackdrop.defaultScrimOpacity)
        let blur = hasLocalWallpaper ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? WallpaperBackdrop.defaultBlurRadius)

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("主题与壁纸")
                        .font(.system(size: 13.5, weight: .bold))
                    Spacer()
                    Button("恢复默认") {
                        viewModel.themePrefs = NativeDesktopThemePreferences()
                        viewModel.showNotice("已恢复默认主题")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(effectiveAccent)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(NativeDesktopWallpaperPalette.all, id: \.id) { item in
                        let isSelected: Bool = {
                            guard !hasLocalWallpaper else { return false }
                            if case let .preset(id) = viewModel.layout.wallpaper {
                                return id == item.id
                            }
                            return false
                        }()
                        Button {
                            updateWallpaperPreset(item.id)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [item.colors[0], item.colors[2]],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 20, height: 20)
                                    .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 1))
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? effectiveAccent.opacity(0.22) : Color.primary.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(isSelected ? effectiveAccent : Color.clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        showWallpaperPopover = false
                        Task { @MainActor in
                            guard let savedURL = await onPickWallpaper() else { return }
                            viewModel.themePrefs.localWallpaperPath = savedURL.path
                            viewModel.showNotice("已应用自定义壁纸")
                        }
                    } label: {
                        Label("上传本地壁纸…", systemImage: "photo.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(effectiveAccent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if hasLocalWallpaper {
                        Button {
                            viewModel.themePrefs.localWallpaperPath = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 32, height: 30)
                                .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .help("移除本地壁纸")
                    }
                }

                if hasCustomWallpaper {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景暗度遮罩")
                                .font(.system(size: 11.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(scrim * 100)))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { scrim },
                                set: { next in
                                    if hasLocalWallpaper {
                                        viewModel.themePrefs.localScrimOpacity = next
                                    } else {
                                        updateWallpaperBackdrop(scrimOpacity: next, blurRadius: blur)
                                    }
                                }
                            ),
                            in: 0...WallpaperBackdrop.maxScrimOpacity,
                            step: 0.04
                        )

                        HStack {
                            Text("背景模糊")
                                .font(.system(size: 11.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(blur))) pt")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { blur },
                                set: { next in
                                    if hasLocalWallpaper {
                                        viewModel.themePrefs.localBlurRadius = next
                                    } else {
                                        updateWallpaperBackdrop(scrimOpacity: scrim, blurRadius: next)
                                    }
                                }
                            ),
                            in: 0...WallpaperBackdrop.maxBlurRadius,
                            step: 2
                        )
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("文字颜色")
                        .font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 6) {
                        themeOptionChip("自动", selected: viewModel.themePrefs.textToneMode == "auto") {
                            viewModel.themePrefs.textToneMode = "auto"
                        }
                        themeOptionChip("深墨", selected: viewModel.themePrefs.textToneMode == "dark") {
                            viewModel.themePrefs.textToneMode = "dark"
                        }
                        themeOptionChip("浅白", selected: viewModel.themePrefs.textToneMode == "light") {
                            viewModel.themePrefs.textToneMode = "light"
                        }
                        themeOptionChip("自定义", selected: viewModel.themePrefs.textToneMode == "custom") {
                            viewModel.themePrefs.textToneMode = "custom"
                        }
                    }
                    if viewModel.themePrefs.textToneMode == "custom" {
                        ColorPicker(
                            "自定义文字颜色",
                            selection: Binding(
                                get: { Color(xiaoyaHex: viewModel.themePrefs.customTextHex) ?? palette.primaryInk },
                                set: { viewModel.themePrefs.customTextHex = $0.xiaoyaHexString }
                            ),
                            supportsOpacity: false
                        )
                        .font(.system(size: 11.5, weight: .medium))
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("主题强调色")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if viewModel.themePrefs.accentMode == "custom" {
                            Button("跟随壁纸") {
                                viewModel.themePrefs.accentMode = "auto"
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach(NativeDesktopThemePreferences.accentSwatches) { swatch in
                            let active = viewModel.themePrefs.accentMode == "custom" && viewModel.themePrefs.customAccentHex.caseInsensitiveCompare(swatch.hex) == .orderedSame
                            Button {
                                viewModel.themePrefs.accentMode = "custom"
                                viewModel.themePrefs.customAccentHex = swatch.hex
                            } label: {
                                Circle()
                                    .fill(Color(xiaoyaHex: swatch.hex) ?? .green)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle().stroke(active ? Color.primary : Color.white.opacity(0.65), lineWidth: active ? 2.2 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(swatch.name)
                        }
                        Spacer()
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { effectiveAccent },
                                set: {
                                    viewModel.themePrefs.accentMode = "custom"
                                    viewModel.themePrefs.customAccentHex = $0.xiaoyaHexString
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("玻璃质感")
                        .font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 6) {
                        themeOptionChip("浅色通透", selected: viewModel.themePrefs.glassTone == "light") {
                            viewModel.themePrefs.glassTone = "light"
                        }
                        themeOptionChip("极致清透", selected: viewModel.themePrefs.glassTone == "clear") {
                            viewModel.themePrefs.glassTone = "clear"
                        }
                        themeOptionChip("深色磨砂", selected: viewModel.themePrefs.glassTone == "dark") {
                            viewModel.themePrefs.glassTone = "dark"
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 288)
        .frame(maxHeight: 460)
    }

    private func themeOptionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                selected ? effectiveAccent.opacity(0.22) : Color.primary.opacity(0.07),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(selected ? effectiveAccent : Color.clear, lineWidth: 1.2)
            )
    }

    private var gridStage: some View {
        GeometryReader { proxy in
            let frameInRoot = proxy.frame(in: .named("desktopRoot"))
            let cols = max(24, min(DesktopLayout.maxGridCells, Int(floor(proxy.size.width / cellSize))))
            let rows = max(16, min(DesktopLayout.maxGridCells, Int(floor(proxy.size.height / cellSize))))
            let canvasWidth = CGFloat(cols) * cellSize
            let canvasHeight = CGFloat(rows) * cellSize
            let offsetX = floor((proxy.size.width - canvasWidth) / 2)
            let offsetY = floor((proxy.size.height - canvasHeight) / 2)

            ZStack(alignment: .topLeading) {
                if viewModel.isEditing {
                    dotGridOverlay(cols: cols, rows: rows)
                        .frame(width: canvasWidth, height: canvasHeight)
                        .allowsHitTesting(false)
                }

                if let drag = activeDrag {
                    alignmentGuidesOverlay(drag: drag, cols: cols, rows: rows)
                        .frame(width: canvasWidth, height: canvasHeight)
                        .allowsHitTesting(false)
                        .zIndex(40)

                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill((drag.isValid ? Color.green : Color.red).opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(
                                    (drag.isValid ? Color.green : Color.red).opacity(0.82),
                                    style: StrokeStyle(lineWidth: 2, dash: [6, 5])
                                )
                        )
                        .overlay(alignment: .topTrailing) {
                            Text("\(drag.previewColSpan)×\(drag.previewRowSpan)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background((drag.isValid ? Color.green : Color.red).opacity(0.85), in: Capsule())
                                .padding(8)
                        }
                        .frame(
                            width: CGFloat(drag.previewColSpan) * cellSize,
                            height: CGFloat(drag.previewRowSpan) * cellSize
                        )
                        .offset(
                            x: CGFloat(drag.previewCol) * cellSize,
                            y: CGFloat(drag.previewRow) * cellSize
                        )
                        .allowsHitTesting(false)
                }

                ForEach(viewModel.layout.widgets, id: \.id) { widget in
                    widgetCell(widget: widget, cols: cols, rows: rows)
                }
            }
            .frame(width: canvasWidth, height: canvasHeight, alignment: .topLeading)
            .coordinateSpace(name: "gridCanvas")
            .offset(x: offsetX, y: offsetY)
            .onAppear {
                updateStageGeometry(frameInRoot: frameInRoot, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
            .onChange(of: proxy.size) { _, _ in
                updateStageGeometry(frameInRoot: frameInRoot, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
            .onChange(of: frameInRoot) { _, newFrame in
                updateStageGeometry(frameInRoot: newFrame, offsetX: offsetX, offsetY: offsetY, cols: cols, rows: rows)
            }
        }
    }

    private func alignmentGuidesOverlay(drag: ActiveWidgetDrag, cols: Int, rows: Int) -> some View {
        let dragLeft = Double(drag.previewCol)
        let dragRight = Double(drag.previewCol + drag.previewColSpan)
        let dragCenterX = dragLeft + Double(drag.previewColSpan) / 2.0
        let dragTop = Double(drag.previewRow)
        let dragBottom = Double(drag.previewRow + drag.previewRowSpan)
        let dragCenterY = dragTop + Double(drag.previewRowSpan) / 2.0

        var verticalGuides: Set<Double> = []
        var horizontalGuides: Set<Double> = []

        // Canvas center guides
        let canvasCenterX = Double(cols) / 2.0
        let canvasCenterY = Double(rows) / 2.0
        if abs(dragCenterX - canvasCenterX) <= 0.5 {
            verticalGuides.insert(dragCenterX)
        }
        if abs(dragCenterY - canvasCenterY) <= 0.5 {
            horizontalGuides.insert(dragCenterY)
        }

        // Other widgets edge & center alignment guides
        for other in viewModel.layout.widgets where other.id != drag.widgetId {
            let oLeft = Double(other.col)
            let oRight = Double(other.col + other.colSpan)
            let oCenterX = oLeft + Double(other.colSpan) / 2.0
            let oTop = Double(other.row)
            let oBottom = Double(other.row + other.rowSpan)
            let oCenterY = oTop + Double(other.rowSpan) / 2.0

            for x in [dragLeft, dragRight] where x == oLeft || x == oRight {
                verticalGuides.insert(x)
            }
            if abs(dragCenterX - oCenterX) <= 0.25 {
                verticalGuides.insert(oCenterX)
            }
            for y in [dragTop, dragBottom] where y == oTop || y == oBottom {
                horizontalGuides.insert(y)
            }
            if abs(dragCenterY - oCenterY) <= 0.25 {
                horizontalGuides.insert(oCenterY)
            }
        }

        let lineColor = drag.isValid ? effectiveAccent : Color.red
        let sortedV = verticalGuides.sorted()
        let sortedH = horizontalGuides.sorted()

        return Canvas { context, size in
            let haloStyle = StrokeStyle(lineWidth: 3.0, lineCap: .round)
            let guideStyle = StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [5, 4])

            for col in sortedV {
                let x = CGFloat(col) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(Color.white.opacity(0.45)), style: haloStyle)
                context.stroke(path, with: .color(lineColor.opacity(0.95)), style: guideStyle)
            }

            for row in sortedH {
                let y = CGFloat(row) * cellSize
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(Color.white.opacity(0.45)), style: haloStyle)
                context.stroke(path, with: .color(lineColor.opacity(0.95)), style: guideStyle)
            }
        }
    }

    private func dotGridOverlay(cols: Int, rows: Int) -> some View {
        Canvas { context, size in
            let dotColor = Color.white.opacity(0.26)
            let majorColor = Color.white.opacity(0.46)
            for row in 0...rows {
                for col in 0...cols {
                    let isMajor = (col % 4 == 0 && row % 4 == 0)
                    let radius: CGFloat = isMajor ? 1.5 : 0.9
                    let x = CGFloat(col) * cellSize
                    let y = CGFloat(row) * cellSize
                    guard x <= size.width + 1, y <= size.height + 1 else { continue }
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(isMajor ? majorColor : dotColor))
                }
            }
        }
    }

    @ViewBuilder
    private func widgetCell(widget: DesktopWidgetInstance, cols: Int, rows: Int) -> some View {
        let isBeingDragged = activeDrag?.widgetId == widget.id
        let isResizing = isBeingDragged && activeDrag?.mode == .resize
        let isMoving = isBeingDragged && activeDrag?.mode == .move

        let baseWidth = CGFloat(widget.colSpan) * cellSize
        let baseHeight = CGFloat(widget.rowSpan) * cellSize
        let displayWidth = isResizing ? CGFloat(activeDrag?.previewColSpan ?? widget.colSpan) * cellSize : baseWidth
        let displayHeight = isResizing ? CGFloat(activeDrag?.previewRowSpan ?? widget.rowSpan) * cellSize : baseHeight
        let dragOffset = isMoving ? (activeDrag?.translation ?? .zero) : .zero

        ZStack(alignment: .topLeading) {
            widgetBody(widget: widget, width: displayWidth, height: displayHeight)
                .allowsHitTesting(!viewModel.isEditing)

            if viewModel.isEditing {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        isBeingDragged ? palette.accent.opacity(0.9) : Color.white.opacity(0.55),
                        lineWidth: isBeingDragged ? 2 : 1.2
                    )
                    .allowsHitTesting(false)

                Color.clear
                    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .gesture(moveGesture(for: widget, cols: cols, rows: rows))

                // Top-left delete button
                Button {
                    removeWidget(id: widget.id)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.red.opacity(0.88), in: Circle())
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                }
                .buttonStyle(.plain)
                .offset(x: -7, y: -7)
                .help("移除组件")

                // Top-right quick style controls for clock widget
                if widget.type == "clock" {
                    HStack(spacing: 4) {
                        let style = widget.settings["clockStyle"]?.stringValue ?? "digital"
                        let surface = widget.settings["surface"]?.stringValue ?? "glass"

                        Button(style == "analog" ? "表盘" : "数字") {
                            let nextStyle = (style == "analog") ? "digital" : "analog"
                            updateWidgetSettings(widgetId: widget.id, patch: ["clockStyle": .string(nextStyle)])
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())

                        Button(surface == "clear" ? "透明" : "玻璃") {
                            let nextSurface = (surface == "clear") ? "glass" : "clear"
                            updateWidgetSettings(widgetId: widget.id, patch: ["surface": .string(nextSurface)])
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(8)
                }

                // Bottom-right resize handle
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.primary.opacity(0.85))
                            .frame(width: 26, height: 26)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.65), lineWidth: 1))
                            .shadow(color: .black.opacity(0.16), radius: 4, y: 1)
                            .padding(8)
                            .gesture(resizeGesture(for: widget, cols: cols, rows: rows))
                    }
                }
            }
        }
        .frame(width: displayWidth, height: displayHeight)
        .scaleEffect(isMoving ? 1.02 : 1.0)
        .shadow(color: .black.opacity(isMoving ? 0.24 : 0.0), radius: isMoving ? 16 : 0, y: isMoving ? 8 : 0)
        .offset(
            x: CGFloat(widget.col) * cellSize + dragOffset.width,
            y: CGFloat(widget.row) * cellSize + dragOffset.height
        )
        .zIndex(isBeingDragged ? 50 : 1)
    }

    @ViewBuilder
    private func widgetBody(widget: DesktopWidgetInstance, width: CGFloat, height: CGFloat) -> some View {
        switch widget.type {
        case "clock":
            let clockStyle = widget.settings["clockStyle"]?.stringValue ?? "digital"
            let surface = widget.settings["surface"]?.stringValue ?? "glass"
            NativeGlassClockWidget(
                now: now,
                accent: effectiveAccent,
                clockStyle: clockStyle,
                surface: surface,
                width: width,
                height: height
            )
        case "timer":
            let initialMode = widget.settings["mode"]?.stringValue ?? "countdown"
            let initialMinutes = widget.settings["defaultMinutes"]?.intValue ?? 25
            NativeGlassTimerWidget(
                accent: effectiveAccent,
                initialMode: initialMode,
                initialMinutes: initialMinutes,
                width: width,
                height: height,
                onPersistPreferences: { mode, minutes in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "mode": .string(mode),
                            "defaultMinutes": .number(Double(minutes)),
                        ]
                    )
                }
            )
        case "today-tasks":
            NativeGlassTodayTasksWidget(
                tasks: viewModel.tasks,
                accent: effectiveAccent,
                onToggleTask: onToggleTask,
                onOpenApp: { appId, taskId in onOpenApp(appId, taskId) }
            )
        case "app-summary":
            let appId = widget.settings["appId"]?.stringValue ?? ""
            let cardDoc = viewModel.declarativeCard(forAppId: appId)
            NativeDeclarativeCardView(
                document: cardDoc,
                accent: effectiveAccent,
                primaryInk: effectivePrimaryInk,
                secondaryInk: effectiveSecondaryInk,
                onAction: { actionId in
                    if actionId == "open-app" {
                        onOpenApp(appId, nil)
                    } else {
                        viewModel.showNotice("已触发原生卡片动作：\(actionId)")
                    }
                }
            )
        case "live-app":
            let appId = widget.settings["appId"]?.stringValue ?? ""
            let app = viewModel.apps.first { $0.id == appId }
            NativeGlassLiveAppPlaceholder(
                appName: app?.manifest.name ?? appId,
                iconURL: app?.iconFileURL,
                isEditing: viewModel.isEditing,
                accent: palette.accent
            )
        default:
            VStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 20))
                Text(widget.type)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func moveGesture(for widget: DesktopWidgetInstance, cols: Int, rows: Int) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("gridCanvas"))
            .onChanged { value in
                let deltaCol = Int(round(value.translation.width / cellSize))
                let deltaRow = Int(round(value.translation.height / cellSize))
                let maxCol = max(0, cols - widget.colSpan)
                let maxRow = max(0, rows - widget.rowSpan)
                let targetCol = min(maxCol, max(0, widget.col + deltaCol))
                let targetRow = min(maxRow, max(0, widget.row + deltaRow))
                let valid = !NativeDesktopViewModel.hasCollision(
                    col: targetCol,
                    row: targetRow,
                    colSpan: widget.colSpan,
                    rowSpan: widget.rowSpan,
                    ignoring: widget.id,
                    in: viewModel.layout.widgets
                )
                activeDrag = ActiveWidgetDrag(
                    widgetId: widget.id,
                    mode: .move,
                    previewCol: targetCol,
                    previewRow: targetRow,
                    previewColSpan: widget.colSpan,
                    previewRowSpan: widget.rowSpan,
                    translation: value.translation,
                    isValid: valid
                )
            }
            .onEnded { _ in
                defer { activeDrag = nil }
                guard let drag = activeDrag, drag.widgetId == widget.id, drag.isValid else {
                    if activeDrag?.isValid == false {
                        viewModel.showNotice("目标位置与其它组件重叠", isError: true)
                    }
                    return
                }
                guard drag.previewCol != widget.col || drag.previewRow != widget.row else { return }
                commitWidgetMutation(
                    widgetId: widget.id,
                    col: drag.previewCol,
                    row: drag.previewRow,
                    colSpan: widget.colSpan,
                    rowSpan: widget.rowSpan
                )
            }
    }

    private func resizeGesture(for widget: DesktopWidgetInstance, cols: Int, rows: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("gridCanvas"))
            .onChanged { value in
                let bounds = NativeDesktopViewModel.sizeBounds(for: widget, apps: viewModel.apps)
                let deltaCols = Int(round(value.translation.width / cellSize))
                let deltaRows = Int(round(value.translation.height / cellSize))
                let maxAllowedCol = max(bounds.minCol, min(bounds.maxCol, cols - widget.col))
                let maxAllowedRow = max(bounds.minRow, min(bounds.maxRow, rows - widget.row))
                let targetColSpan = min(maxAllowedCol, max(bounds.minCol, widget.colSpan + deltaCols))
                let targetRowSpan = min(maxAllowedRow, max(bounds.minRow, widget.rowSpan + deltaRows))
                let valid = !NativeDesktopViewModel.hasCollision(
                    col: widget.col,
                    row: widget.row,
                    colSpan: targetColSpan,
                    rowSpan: targetRowSpan,
                    ignoring: widget.id,
                    in: viewModel.layout.widgets
                )
                activeDrag = ActiveWidgetDrag(
                    widgetId: widget.id,
                    mode: .resize,
                    previewCol: widget.col,
                    previewRow: widget.row,
                    previewColSpan: targetColSpan,
                    previewRowSpan: targetRowSpan,
                    translation: value.translation,
                    isValid: valid
                )
            }
            .onEnded { _ in
                defer { activeDrag = nil }
                guard let drag = activeDrag, drag.widgetId == widget.id, drag.isValid else {
                    if activeDrag?.isValid == false {
                        viewModel.showNotice("缩放范围与其它组件重叠", isError: true)
                    }
                    return
                }
                guard drag.previewColSpan != widget.colSpan || drag.previewRowSpan != widget.rowSpan else { return }
                commitWidgetMutation(
                    widgetId: widget.id,
                    col: widget.col,
                    row: widget.row,
                    colSpan: drag.previewColSpan,
                    rowSpan: drag.previewRowSpan
                )
            }
    }

    private var addWidgetPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("添加桌面组件")
                .font(.system(size: 13, weight: .bold))

            Divider()

            addWidgetRow(
                title: "时钟",
                subtitle: "数字 / 指针表盘 / 透明大时钟（16×8）",
                symbol: "clock.fill",
                disabled: viewModel.hasWidget(type: "clock"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "clock")
            }

            addWidgetRow(
                title: "计时器",
                subtitle: "倒计时圆环 / 正计时与快捷加时（16×10）",
                symbol: "timer",
                disabled: viewModel.hasWidget(type: "timer"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "timer")
            }

            addWidgetRow(
                title: "今日任务",
                subtitle: "勾选完成学习任务或一键进入应用（20×16）",
                symbol: "checklist",
                disabled: viewModel.hasWidget(type: "today-tasks"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "today-tasks")
            }

            if !viewModel.enabledApps.isEmpty {
                Divider()
                Text("原生应用卡片（JSON 声明式）")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                ForEach(viewModel.enabledApps.prefix(4)) { app in
                    let alreadyAdded = viewModel.hasSummaryCard(appId: app.id)
                    addWidgetRow(
                        title: "\(app.manifest.name) · 原生卡",
                        subtitle: "Liquid Glass + Swift Charts 声明式卡片",
                        symbol: "rectangle.text.magnifyingglass",
                        iconURL: app.iconFileURL,
                        disabled: alreadyAdded,
                        disabledBadge: "已添加"
                    ) {
                        addSummaryCardWidget(app: app)
                    }
                }
            }

            if !viewModel.liveAppCandidates.isEmpty {
                Divider()
                HStack {
                    Text("桌面实时应用")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(viewModel.currentLiveAppCount)/\(DesktopLayout.maxLiveAppWidgets)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                ForEach(viewModel.liveAppCandidates) { app in
                    let alreadyAdded = viewModel.hasLiveApp(appId: app.id)
                    let limitReached = viewModel.currentLiveAppCount >= DesktopLayout.maxLiveAppWidgets
                    addWidgetRow(
                        title: app.manifest.name,
                        subtitle: "桌面实时运行卡片",
                        symbol: "app.badge.checkmark.fill",
                        iconURL: app.iconFileURL,
                        disabled: alreadyAdded || limitReached,
                        disabledBadge: alreadyAdded ? "已添加" : "已达上限"
                    ) {
                        addLiveAppWidget(app: app)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 286)
    }

    private func addWidgetRow(
        title: String,
        subtitle: String,
        symbol: String,
        iconURL: URL? = nil,
        disabled: Bool,
        disabledBadge: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let iconURL, let img = NSImage(contentsOf: iconURL) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 26, height: 26)
                            .background(palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if disabled {
                    Text(disabledBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                } else {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    @ViewBuilder
    private var bottomDock: some View {
        let dockItems = viewModel.dockApps
        let dockContent = HStack(spacing: 12) {
            ForEach(dockItems) { app in
                let isHovered = hoveredDockAppId == app.id
                let isMountedOnDesktop = viewModel.hasLiveApp(appId: app.id)

                VStack(spacing: 4) {
                    Button {
                        onOpenApp(app.id, nil)
                    } label: {
                        Group {
                            if let iconURL = app.iconFileURL, let img = NSImage(contentsOf: iconURL) {
                                Image(nsImage: img)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                            } else {
                                Image(systemName: "app.fill")
                                    .font(.system(size: 26))
                            }
                        }
                        .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.plain)
                    .help(app.manifest.name)
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 15, style: .continuous), interactive: true)
                    .scaleEffect(isHovered ? 1.12 : 1.0)
                    .offset(y: isHovered ? -4 : 0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovered)
                    .onHover { inside in
                        hoveredDockAppId = inside ? app.id : (hoveredDockAppId == app.id ? nil : hoveredDockAppId)
                    }

                    Circle()
                        .fill(isMountedOnDesktop ? palette.accent : Color.clear)
                        .frame(width: 4.5, height: 4.5)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 18) {
                dockContent
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        } else {
            dockContent
                .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    // MARK: - Layout Actions & Persistence

    private func toggleEditingMode() {
        let next = !viewModel.isEditing
        viewModel.isEditing = next
        if !next {
            showAddWidgetPopover = false
            showWallpaperPopover = false
            activeDrag = nil
        }
        onSetEditing(next)
    }

    private func updateWallpaperPreset(_ presetId: String) {
        viewModel.themePrefs.localWallpaperPath = nil
        let updated = viewModel.normalizedForSave(
            widgets: viewModel.layout.widgets,
            wallpaper: .preset(id: presetId),
            gridCols: gridCols,
            gridRows: gridRows
        )
        persistLayout(updated)
    }

    private func updateWallpaperBackdrop(scrimOpacity: Double, blurRadius: Double) {
        let clampedScrim = min(WallpaperBackdrop.maxScrimOpacity, max(0, scrimOpacity))
        let clampedBlur = min(WallpaperBackdrop.maxBlurRadius, max(0, blurRadius))
        let updated = viewModel.normalizedForSave(
            widgets: viewModel.layout.widgets,
            wallpaperBackdrop: WallpaperBackdrop(scrimOpacity: clampedScrim, blurRadius: clampedBlur),
            gridCols: gridCols,
            gridRows: gridRows
        )
        persistLayout(updated)
    }

    private func updateWidgetSettings(widgetId: String, patch: [String: JSONValue]) {
        let nextWidgets = viewModel.layout.widgets.map { w -> DesktopWidgetInstance in
            guard w.id == widgetId else { return w }
            var merged = w.settings
            for (k, v) in patch {
                merged[k] = v
            }
            return DesktopWidgetInstance(
                id: w.id,
                type: w.type,
                col: w.col,
                row: w.row,
                colSpan: w.colSpan,
                rowSpan: w.rowSpan,
                settings: merged
            )
        }
        let updated = viewModel.normalizedForSave(widgets: nextWidgets, gridCols: gridCols, gridRows: gridRows)
        persistLayout(updated)
    }

    private func commitWidgetMutation(widgetId: String, col: Int, row: Int, colSpan: Int, rowSpan: Int) {
        let nextWidgets = viewModel.layout.widgets.map { w -> DesktopWidgetInstance in
            guard w.id == widgetId else { return w }
            return DesktopWidgetInstance(
                id: w.id,
                type: w.type,
                col: col,
                row: row,
                colSpan: colSpan,
                rowSpan: rowSpan,
                settings: w.settings
            )
        }
        let updated = viewModel.normalizedForSave(widgets: nextWidgets, gridCols: gridCols, gridRows: gridRows)
        persistLayout(updated)
    }

    private func removeWidget(id: String) {
        let nextWidgets = viewModel.layout.widgets.filter { $0.id != id }
        let updated = viewModel.normalizedForSave(widgets: nextWidgets, gridCols: gridCols, gridRows: gridRows)
        persistLayout(updated)
    }

    private func addBuiltInWidget(type: String) {
        guard let entry = NativeDesktopViewModel.catalogEntry(for: type) else { return }
        if !entry.allowMultiple && viewModel.hasWidget(type: type) { return }
        let sizesToTry = [
            entry.defaultSize,
            DesktopWidgetSize(colSpan: entry.minColSpan, rowSpan: entry.minRowSpan),
        ]
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: viewModel.layout.widgets
            ) {
                let settings: [String: JSONValue] = type == "clock"
                    ? ["showGreeting": .bool(true), "clockStyle": .string("digital"), "surface": .string("glass")]
                    : ["mode": .string("countdown"), "defaultMinutes": .number(25), "surface": .string("glass")]
                let instance = DesktopWidgetInstance(
                    id: "widget-\(type)-\(UUID().uuidString.prefix(8).lowercased())",
                    type: type,
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: settings
                )
                let updated = viewModel.normalizedForSave(
                    widgets: viewModel.layout.widgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                showAddWidgetPopover = false
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足，请先腾出空位", isError: true)
    }

    private func addSummaryCardWidget(app: DiscoveredAppEntry) {
        guard !viewModel.hasSummaryCard(appId: app.id),
              let entry = NativeDesktopViewModel.catalogEntry(for: "app-summary") else { return }
        let sizesToTry = [
            entry.defaultSize,
            DesktopWidgetSize(colSpan: entry.minColSpan, rowSpan: entry.minRowSpan),
        ]
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: viewModel.layout.widgets
            ) {
                let instance = DesktopWidgetInstance(
                    id: "widget-card-\(UUID().uuidString.prefix(8).lowercased())",
                    type: "app-summary",
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: ["appId": .string(app.id), "surface": .string("glass")]
                )
                let updated = viewModel.normalizedForSave(
                    widgets: viewModel.layout.widgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                showAddWidgetPopover = false
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足以放入「\(app.manifest.name)」原生卡片", isError: true)
    }

    private func addLiveAppWidget(app: DiscoveredAppEntry) {
        guard !viewModel.hasLiveApp(appId: app.id),
              viewModel.currentLiveAppCount < DesktopLayout.maxLiveAppWidgets,
              let entry = NativeDesktopViewModel.catalogEntry(for: "live-app") else { return }

        let defaultW = min(entry.maxColSpan, max(entry.minColSpan, app.manifest.desktopWidget?.defaultColSpan ?? entry.defaultSize.colSpan))
        let defaultH = min(entry.maxRowSpan, max(entry.minRowSpan, app.manifest.desktopWidget?.defaultRowSpan ?? entry.defaultSize.rowSpan))
        let minW = min(entry.maxColSpan, max(entry.minColSpan, app.manifest.desktopWidget?.minColSpan ?? entry.minColSpan))
        let minH = min(entry.maxRowSpan, max(entry.minRowSpan, app.manifest.desktopWidget?.minRowSpan ?? entry.minRowSpan))

        let sizesToTry = [
            DesktopWidgetSize(colSpan: defaultW, rowSpan: defaultH),
            DesktopWidgetSize(colSpan: minW, rowSpan: minH),
        ]
        for size in sizesToTry {
            if let slot = NativeDesktopViewModel.findOpenSlot(
                colSpan: size.colSpan,
                rowSpan: size.rowSpan,
                gridCols: gridCols,
                gridRows: gridRows,
                existing: viewModel.layout.widgets
            ) {
                let instance = DesktopWidgetInstance(
                    id: "widget-live-\(UUID().uuidString.prefix(8).lowercased())",
                    type: "live-app",
                    col: slot.col,
                    row: slot.row,
                    colSpan: size.colSpan,
                    rowSpan: size.rowSpan,
                    settings: ["appId": .string(app.id), "surface": .string("glass")]
                )
                let updated = viewModel.normalizedForSave(
                    widgets: viewModel.layout.widgets + [instance],
                    gridCols: gridCols,
                    gridRows: gridRows
                )
                showAddWidgetPopover = false
                persistLayout(updated)
                return
            }
        }
        viewModel.showNotice("桌面剩余空间不足以放入「\(app.manifest.name)」", isError: true)
    }

    private func persistLayout(_ candidate: DesktopLayout) {
        do {
            try DesktopLayoutValidator.validate(candidate)
            viewModel.layout = candidate
            onSaveLayout(candidate)
        } catch {
            viewModel.showNotice("布局校验未通过：\(error.localizedDescription)", isError: true)
        }
    }

    private func updateStageGeometry(frameInRoot: CGRect, offsetX: CGFloat, offsetY: CGFloat, cols: Int, rows: Int) {
        let gridOriginRect = CGRect(
            x: frameInRoot.minX + offsetX,
            y: frameInRoot.minY + offsetY,
            width: CGFloat(cols) * cellSize,
            height: CGFloat(rows) * cellSize
        )
        if gridCols != cols { gridCols = cols }
        if gridRows != rows { gridRows = rows }
        if stageFrameInRoot != gridOriginRect {
            stageFrameInRoot = gridOriginRect
        }
    }

    private func syncEmbeddedSlotsIfNeeded(force: Bool = false) {
        guard stageFrameInRoot.width > 0, stageFrameInRoot.height > 0 else { return }
        let visible = !viewModel.isEditing
        let slots: [NativeEmbeddedSlotRequest] = viewModel.layout.widgets.compactMap { widget in
            guard widget.type == "live-app",
                  let appId = widget.settings["appId"]?.stringValue else { return nil }
            let frame = EmbeddedWidgetFrame(
                x: Double(stageFrameInRoot.minX + CGFloat(widget.col) * cellSize),
                y: Double(stageFrameInRoot.minY + CGFloat(widget.row) * cellSize),
                width: Double(CGFloat(widget.colSpan) * cellSize),
                height: Double(CGFloat(widget.rowSpan) * cellSize),
                cornerRadius: 24
            )
            return NativeEmbeddedSlotRequest(widgetId: widget.id, appId: appId, frame: frame)
        }
        if !force && lastSyncedVisible == visible && lastSyncedSlots == slots {
            return
        }
        lastSyncedVisible = visible
        lastSyncedSlots = slots
        onSyncEmbeddedWidgets(visible, slots)
    }
}

// MARK: - Responsive Native Liquid Glass Widgets

private struct NativeGlassClockWidget: View {
    let now: Date
    let accent: Color
    let clockStyle: String
    let surface: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let isClear = (surface == "clear")
        let cardContent = Group {
            if clockStyle == "analog" {
                analogContent(isClear: isClear)
            } else {
                digitalContent(isClear: isClear)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        if isClear {
            cardContent
                .shadow(color: .black.opacity(0.28), radius: 10, y: 3)
        } else {
            cardContent
                .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private func digitalContent(isClear: Bool) -> some View {
        let isCompact = height < 145 || width < 210
        let timeFontSize = max(28, min(width * 0.24, height * (isCompact ? 0.50 : 0.36), 88))

        return VStack(alignment: .leading, spacing: isCompact ? 3 : 6) {
            if !isCompact {
                Text(greetingText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                    .lineLimit(1)
            }

            Text(now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                .font(.system(size: timeFontSize, weight: .bold, design: .rounded))
                .foregroundStyle(isClear ? .white : .primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text(now.formatted(.dateTime.month().day().weekday(.wide)))
                .font(.system(size: isCompact ? 11.5 : 13, weight: .medium))
                .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                .lineLimit(1)
        }
        .padding(isCompact ? 14 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func analogContent(isClear: Bool) -> some View {
        let dialSize = max(72, min(width, height) - 30)
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .second], from: now)
        let sec = Double(comps.second ?? 0)
        let minVal = Double(comps.minute ?? 0) + sec / 60.0
        let hourVal = Double((comps.hour ?? 0) % 12) + minVal / 60.0

        return HStack(spacing: 14) {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 4
                let strokeColor: Color = isClear ? .white : .primary

                // Outer ring
                let outer = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
                context.stroke(outer, with: .color(strokeColor.opacity(0.24)), lineWidth: 1.5)

                // Hour ticks
                for i in 0..<12 {
                    let angle = (Double(i) / 12.0) * 2.0 * .pi - .pi / 2.0
                    let isQuarter = (i % 3 == 0)
                    let innerR = radius - (isQuarter ? 9 : 5)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * innerR, y: center.y + CGFloat(sin(angle)) * innerR))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * (radius - 2), y: center.y + CGFloat(sin(angle)) * (radius - 2)))
                    context.stroke(tick, with: .color(strokeColor.opacity(isQuarter ? 0.85 : 0.4)), lineWidth: isQuarter ? 2 : 1.2)
                }

                // Hour hand
                let hourAngle = (hourVal / 12.0) * 2.0 * .pi - .pi / 2.0
                var hourHand = Path()
                hourHand.move(to: center)
                hourHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(hourAngle)) * radius * 0.52, y: center.y + CGFloat(sin(hourAngle)) * radius * 0.52))
                context.stroke(hourHand, with: .color(strokeColor), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

                // Minute hand
                let minAngle = (minVal / 60.0) * 2.0 * .pi - .pi / 2.0
                var minHand = Path()
                minHand.move(to: center)
                minHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(minAngle)) * radius * 0.74, y: center.y + CGFloat(sin(minAngle)) * radius * 0.74))
                context.stroke(minHand, with: .color(strokeColor.opacity(0.9)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                // Second hand
                let secAngle = (sec / 60.0) * 2.0 * .pi - .pi / 2.0
                var secHand = Path()
                secHand.move(to: center)
                secHand.addLine(to: CGPoint(x: center.x + CGFloat(cos(secAngle)) * radius * 0.82, y: center.y + CGFloat(sin(secAngle)) * radius * 0.82))
                context.stroke(secHand, with: .color(accent), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

                // Center pin
                let pin = Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7))
                context.fill(pin, with: .color(accent))
            }
            .frame(width: dialSize, height: dialSize)

            if width >= 250 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greetingText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isClear ? Color.white.opacity(0.84) : .secondary)
                        .lineLimit(1)
                    Text(now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(isClear ? .white : .primary)
                        .monospacedDigit()
                    Text(now.formatted(.dateTime.month().day().weekday(.abbreviated)))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isClear ? Color.white.opacity(0.82) : .secondary)
                }
            }
        }
        .padding(14)
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: now)
        switch hour {
        case 5..<12: return "早安，开始今天的专注"
        case 12..<14: return "午间小憩，注意护眼"
        case 14..<18: return "下午好，保持节奏"
        default: return "晚上好，轻松收尾"
        }
    }
}

private struct NativeGlassTimerWidget: View {
    let accent: Color
    let initialMode: String
    let initialMinutes: Int
    let width: CGFloat
    let height: CGFloat
    let onPersistPreferences: (String, Int) -> Void

    @State private var mode: String
    @State private var timerMinutes: Int
    @State private var remainingSec: Int
    @State private var elapsedSec: Int = 0
    @State private var isRunning = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let presetMinutes = [5, 10, 15, 25, 45]

    init(
        accent: Color,
        initialMode: String,
        initialMinutes: Int,
        width: CGFloat,
        height: CGFloat,
        onPersistPreferences: @escaping (String, Int) -> Void
    ) {
        self.accent = accent
        self.initialMode = initialMode
        let clampedMinutes = max(1, min(180, initialMinutes))
        self.initialMinutes = clampedMinutes
        self.width = width
        self.height = height
        self.onPersistPreferences = onPersistPreferences
        _mode = State(initialValue: initialMode == "stopwatch" ? "stopwatch" : "countdown")
        _timerMinutes = State(initialValue: clampedMinutes)
        _remainingSec = State(initialValue: clampedMinutes * 60)
    }

    private var isStopwatch: Bool { mode == "stopwatch" }

    var body: some View {
        let total = max(1, timerMinutes * 60)
        let isFinished = !isStopwatch && remainingSec == 0
        let progress: Double = isStopwatch
            ? Double(elapsedSec % 60) / 60.0
            : (remainingSec == 0 ? 1.0 : Double(remainingSec) / Double(total))
        let displaySec = isStopwatch ? elapsedSec : remainingSec
        let isCompact = height < 245 || width < 225
        let ringDiameter = max(72, min(width - 48, height - 134, 168))

        VStack(spacing: isCompact ? 7 : 10) {
            // Mode switch pill
            HStack(spacing: 4) {
                modeChip("倒计时", target: "countdown")
                modeChip("正计时", target: "stopwatch")
            }
            .padding(3)
            .background(Color.primary.opacity(0.07), in: Capsule())

            if isCompact {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(formatClock(displaySec))
                            .font(.system(size: max(22, min(width * 0.15, 34)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(statusLabel(isFinished: isFinished))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isFinished ? .orange : .secondary)
                    }
                    Spacer(minLength: 4)
                    ProgressView(value: progress)
                        .progressViewStyle(.circular)
                        .tint(isFinished ? .orange : accent)
                        .scaleEffect(0.85)
                }
            } else {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.12), lineWidth: 7.5)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            isFinished ? Color.orange : accent,
                            style: StrokeStyle(lineWidth: 7.5, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: progress)

                    VStack(spacing: 2) {
                        Text(formatClock(displaySec))
                            .font(.system(size: max(20, min(ringDiameter * 0.24, 36)), weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(statusLabel(isFinished: isFinished))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isFinished ? .orange : .secondary)
                    }
                }
                .frame(width: ringDiameter, height: ringDiameter)
            }

            if !isStopwatch && width >= 220 {
                if isRunning || (remainingSec < total && !isFinished) {
                    HStack(spacing: 8) {
                        extendChip("+1分", deltaMinutes: 1)
                        extendChip("+5分", deltaMinutes: 5)
                    }
                } else {
                    HStack(spacing: 4) {
                        ForEach(presetMinutes, id: \.self) { mins in
                            presetChip(mins)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    if !isStopwatch && remainingSec == 0 {
                        remainingSec = timerMinutes * 60
                    }
                    isRunning.toggle()
                } label: {
                    Label(
                        primaryActionTitle(isFinished: isFinished, total: total),
                        systemImage: isRunning ? "pause.fill" : "play.fill"
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, isCompact ? 6 : 8)
                    .background(isFinished ? Color.orange : accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Button {
                    isRunning = false
                    if isStopwatch {
                        elapsedSec = 0
                    } else {
                        remainingSec = timerMinutes * 60
                    }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: isCompact ? 28 : 32, height: isCompact ? 28 : 32)
                        .background(Color.primary.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isResetDisabled(total: total))
                .opacity(isResetDisabled(total: total) ? 0.45 : 1)
            }
        }
        .padding(isCompact ? 12 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onReceive(ticker) { _ in
            guard isRunning else { return }
            if isStopwatch {
                elapsedSec += 1
            } else if remainingSec > 0 {
                remainingSec -= 1
                if remainingSec == 0 {
                    isRunning = false
                    NSSound.beep()
                }
            }
        }
    }

    private func modeChip(_ title: String, target: String) -> some View {
        Button(title) {
            guard mode != target else { return }
            isRunning = false
            mode = target
            onPersistPreferences(mode, timerMinutes)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5, weight: .semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(mode == target ? accent.opacity(0.24) : Color.clear, in: Capsule())
    }

    private func presetChip(_ mins: Int) -> some View {
        Button("\(mins)分") {
            timerMinutes = mins
            remainingSec = mins * 60
            isRunning = false
            onPersistPreferences(mode, mins)
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            timerMinutes == mins ? accent.opacity(0.24) : Color.primary.opacity(0.08),
            in: Capsule()
        )
    }

    private func extendChip(_ label: String, deltaMinutes: Int) -> some View {
        Button(label) {
            let next = min(720, timerMinutes + deltaMinutes)
            let added = next - timerMinutes
            timerMinutes = next
            remainingSec += added * 60
        }
        .buttonStyle(.plain)
        .font(.system(size: 11.5, weight: .semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(accent.opacity(0.22), in: Capsule())
    }

    private func formatClock(_ seconds: Int) -> String {
        let hrs = seconds / 3600
        let mins = (seconds % 3600) / 60
        let secs = seconds % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    private func statusLabel(isFinished: Bool) -> String {
        if isStopwatch {
            return isRunning ? "正计时进行中" : (elapsedSec > 0 ? "已暂停" : "自由计时")
        }
        return isRunning ? "专注进行中" : (isFinished ? "时间到啦" : "\(timerMinutes) 分钟倒计时")
    }

    private func primaryActionTitle(isFinished: Bool, total: Int) -> String {
        if isRunning { return "暂停" }
        if isStopwatch { return elapsedSec > 0 ? "继续" : "开始" }
        if isFinished { return "再来一次" }
        return remainingSec < total ? "继续" : "开始"
    }

    private func isResetDisabled(total: Int) -> Bool {
        if isStopwatch { return !isRunning && elapsedSec == 0 }
        return !isRunning && remainingSec == total
    }
}

private struct NativeGlassTodayTasksWidget: View {
    let tasks: [NativeTaskItem]
    let accent: Color
    let onToggleTask: (String, Bool) -> Void
    let onOpenApp: (String, String?) -> Void

    var body: some View {
        let doneCount = tasks.filter(\.completed).count
        let progress = tasks.isEmpty ? 0.0 : Double(doneCount) / Double(tasks.count)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text("今日学习任务")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Text("\(doneCount)/\(tasks.count)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            if !tasks.isEmpty {
                GeometryReader { barProxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule()
                            .fill(accent)
                            .frame(width: barProxy.size.width * progress)
                            .animation(.easeInOut(duration: 0.25), value: progress)
                    }
                }
                .frame(height: 5)
            }

            if tasks.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 24))
                        .foregroundStyle(accent.opacity(0.8))
                    Text("今日暂无待办学习任务")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(tasks) { task in
                            HStack(spacing: 9) {
                                Button {
                                    onToggleTask(task.id, !task.completed)
                                } label: {
                                    Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(task.completed ? accent : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .strikethrough(task.completed)
                                        .foregroundStyle(task.completed ? .secondary : .primary)
                                        .lineLimit(1)
                                    Text(task.subject)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 4)

                                if let appId = task.appId, !task.completed {
                                    Button {
                                        onOpenApp(appId, task.id)
                                    } label: {
                                        Text("去学习")
                                            .font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(accent.opacity(0.18), in: Capsule())
                                            .foregroundStyle(accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct NativeGlassLiveAppPlaceholder: View {
    let appName: String
    let iconURL: URL?
    let isEditing: Bool
    let accent: Color

    var body: some View {
        if isEditing {
            VStack(spacing: 10) {
                if let iconURL, let img = NSImage(contentsOf: iconURL) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    Image(systemName: "app.badge.checkmark.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(accent)
                }

                Text(appName)
                    .font(.system(size: 14, weight: .semibold))

                Text("拖拽移动或拖动右下角缩放")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
