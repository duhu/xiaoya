import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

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

private struct DockTooltipTarget {
    let title: String
    let anchor: Anchor<CGRect>
}

private struct DockTooltipTargets: PreferenceKey {
    static var defaultValue: [String: DockTooltipTarget] { [:] }

    static func reduce(value: inout [String: DockTooltipTarget], nextValue: () -> [String: DockTooltipTarget]) {
        value.merge(nextValue()) { _, new in new }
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
    @Published var activeAppWindowId: String? = nil
    @Published var isAppWindowMinimized = false

    var isForegroundAppWindowVisible: Bool {
        activeAppWindowId != nil && !isAppWindowMinimized
    }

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
        if case let .bool(editable)? = obj["allowDesktopEditing"] ?? obj["canEdit"] {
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
    @ObservedObject var nativeDock: NativeDockApplications
    let onOpenApp: (String, String?) -> Void
    let onOpenParent: () -> Void
    let onOpenExamCrop: () -> Void
    let onNativeDockCommand: (NativeDockCommand) -> Void
    let onSaveLayout: (DesktopLayout) -> Void
    let onSetEditing: (Bool) -> Void
    let onPickWallpaper: () async -> URL?
    let onToggleTask: (String, Bool) -> Void
    let onSyncEmbeddedWidgets: (Bool, [NativeEmbeddedSlotRequest]) -> Void

    @ObservedObject private var osKernel = XiaoyaOSKernel.shared
    private var dabingPet: DabingCompanionService { osKernel.dabing }
    private var littleForestStore: GrowthLedgerService { osKernel.growth }
    private enum ControlCenterPage { case main, wallpaper, addWidget }
    private enum TopBarMenuKind: Equatable { case learningTools, growthSpace, controlCenter, addWidget }

    @State private var showLittleForest = false
    @State private var showFootprints = false
    @State private var showHanziHelper = false
    @State private var showCastReceiver = false
    @State private var pendingTimerFocusRequest: NativeTimerFocusRequest?
    @State private var activeTopMenu: TopBarMenuKind? = nil
    @State private var controlCenterPage: ControlCenterPage = .main
    @State private var hoveredDockAppId: String?
    @State private var activeDrag: ActiveWidgetDrag?
    @State private var gridCols: Int = 64
    @State private var gridRows: Int = 40
    @State private var stageFrameInRoot: CGRect = .zero
    @State private var lastSyncedVisible: Bool?
    @State private var lastSyncedSlots: [NativeEmbeddedSlotRequest] = []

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
            VStack(spacing: 12) {
                topMenuBar
                    .padding(.top, 12)
                    .zIndex(30)

                gridStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 18)
                    .clipped()

                bottomDock
                    .padding(.bottom, 14)
                    .zIndex(30)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            let isAppOverlayOpen = showHanziHelper || showFootprints || showCastReceiver || viewModel.isForegroundAppWindowVisible
            NativeDabingPetOverlay(
                controller: dabingPet,
                isEditingDesktop: viewModel.isEditing,
                isHiddenForLittleForest: showLittleForest,
                isSteppedAsideForApp: isAppOverlayOpen,
                accent: effectiveAccent,
                primaryInk: effectivePrimaryInk
            )
            .allowsHitTesting(!showLittleForest && !isAppOverlayOpen)
            .zIndex(dabingPet.isTransitioningForest ? 68 : 45)

            FocusCompanionPreviewCard(companion: osKernel.focus.companion)
                .padding(.trailing, 20)
                .padding(.bottom, 84)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .zIndex(55)

            if let menu = activeTopMenu {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeTopMenus()
                    }
                    .zIndex(58)

                inWindowTopMenuPanel(menu)
                    .transition(
                        .opacity
                            .combined(with: .scale(scale: 0.95, anchor: .topTrailing))
                            .combined(with: .offset(y: -6))
                    )
                    .zIndex(59)
            }

            if showHanziHelper {
                NativeHanziOverlay(
                    controller: osKernel.hanzi,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showHanziHelper = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(66)
            }

            if showCastReceiver {
                NativeCastReceiverView(
                    manager: CastSessionManager.shared,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(XiaoyaMotion.panel) {
                            showCastReceiver = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .zIndex(67)
            }

            if showFootprints {
                NativeFootprintsOverlay(
                    store: littleForestStore,
                    accent: effectiveAccent,
                    onOpenLittleForest: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showFootprints = false
                        }
                        openLittleForest()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showFootprints = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(65)
            }

            if showLittleForest {
                NativeLittleForestOverlay(
                    store: littleForestStore,
                    dabingPet: dabingPet,
                    accent: effectiveAccent,
                    onOpenFootprints: {
                        closeLittleForest()
                        withAnimation(.easeOut(duration: 0.24)) {
                            showFootprints = true
                        }
                    },
                    onClose: {
                        closeLittleForest()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(65)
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
                .zIndex(70)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(wallpaperLayer)
        .clipped()
        .coordinateSpace(name: "desktopRoot")
        .environment(\.xiaoyaGlassTint, effectiveGlassTint)
        .foregroundStyle(effectivePrimaryInk)
        .tint(effectiveAccent)
        .onAppear {
            DabingPetEventBus.shared.attach(dabingPet)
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
        GeometryReader { proxy in
            if let customImage = activeCustomWallpaperImage {
                let hasLocal = viewModel.themePrefs.localWallpaperPath != nil
                let blur = hasLocal ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? 0)
                let scrim = hasLocal ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? 0.16)
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .blur(radius: CGFloat(blur))
                    .overlay(
                        Color.black.opacity(scrim)
                    )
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
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var topMenuBar: some View {
        let bar = HStack(spacing: 10) {
            // Global ⌘K shortcut for 问生字 even while menus are closed
            Button("") {
                toggleHanziHelper()
            }
            .keyboardShortcut("k", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)

            if viewModel.isEditing {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.3x3.topleft.filled")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(effectiveAccent)
                    Text("编辑桌面 · \(gridCols)×\(gridRows)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .xiaoyaLiquidGlass(in: Capsule())
            }

            Spacer()

            if viewModel.isEditing {
                Button {
                    toggleTopMenu(.addWidget)
                } label: {
                    Label("添加组件", systemImage: "plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: activeTopMenu == .addWidget))

                Button {
                    toggleEditingMode()
                } label: {
                    Label("完成编辑", systemImage: "checkmark")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: true, baseTint: effectiveAccent.opacity(0.32)))
            } else {
                // 1. 学习工具菜单
                Button {
                    toggleTopMenu(.learningTools)
                } label: {
                    Label("学习工具", systemImage: "book.pages.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: showHanziHelper || showCastReceiver || activeTopMenu == .learningTools))
                .help("学习工具（问生字 · 无线投屏 · 专注时钟 · 试卷逐题切图）")

                // 2. 成长空间菜单（小森林 · 成长足迹 · 大饼）
                Button {
                    toggleTopMenu(.growthSpace)
                } label: {
                    HStack(spacing: 5) {
                        Label("成长空间", systemImage: "leaf.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                        if littleForestStore.ripeFruitCount > 0 {
                            Circle()
                                .fill(Color(red: 0.92, green: 0.48, blue: 0.12))
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: showLittleForest || showFootprints || activeTopMenu == .growthSpace))
                .help("成长空间（小森林 · 成长足迹 · 陪伴大饼）")

                // 3. macOS 风格控制中心（系统状态 · 编辑桌面 · 添加组件 · 主题壁纸 · 家长入口）
                Button {
                    controlCenterPage = .main
                    toggleTopMenu(.controlCenter)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "switch.2")
                            .font(.system(size: 13.5, weight: .semibold))
                            .frame(width: 34, height: 32)
                        if !viewModel.isOnline || viewModel.pendingSyncCount > 0 {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6.5, height: 6.5)
                                .offset(x: -5, y: 5)
                        }
                    }
                }
                .buttonStyle(XiaoyaTopBarPillButtonStyle(accent: effectiveAccent, isActive: activeTopMenu == .controlCenter))
                .help("控制中心（桌面设置 · 壁纸 · 添加组件 · 家长入口）")
            }
        }
        .padding(.horizontal, 18)

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { bar }
        } else {
            bar
        }
    }

    private func toggleTopMenu(_ menu: TopBarMenuKind) {
        withAnimation(XiaoyaMotion.panel) {
            if activeTopMenu == menu {
                activeTopMenu = nil
                controlCenterPage = .main
            } else {
                activeTopMenu = menu
            }
        }
    }

    private func closeTopMenus() {
        withAnimation(XiaoyaMotion.micro) {
            activeTopMenu = nil
            controlCenterPage = .main
        }
    }

    @ViewBuilder
    private func menuPanelContent(_ menu: TopBarMenuKind) -> some View {
        switch menu {
        case .learningTools:
            learningToolsPopoverContent
        case .growthSpace:
            growthSpacePopoverContent
        case .controlCenter:
            controlCenterPopoverContent
        case .addWidget:
            addWidgetPopoverContent
        }
    }

    private func inWindowTopMenuPanel(_ menu: TopBarMenuKind) -> some View {
        GeometryReader { proxy in
            let edgeMargin: CGFloat = 18
            let preferredWidth: CGFloat = {
                switch menu {
                case .learningTools: return 280
                case .growthSpace: return 286
                case .controlCenter: return 292
                case .addWidget: return 286
                }
            }()
            let panelWidth = min(preferredWidth, max(230, proxy.size.width - edgeMargin * 2))
            let desiredTrailing: CGFloat = {
                switch menu {
                case .controlCenter: return edgeMargin
                case .growthSpace: return 58
                case .learningTools: return 148
                case .addWidget: return 104
                }
            }()
            let maxSafeTrailing = max(edgeMargin, proxy.size.width - panelWidth - edgeMargin)
            let clampedTrailing = min(maxSafeTrailing, max(edgeMargin, desiredTrailing))
            let maxPanelHeight = max(200, min(520, proxy.size.height - 96))

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)

                    ViewThatFits(in: .vertical) {
                        menuPanelContent(menu)
                            .frame(width: panelWidth, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)

                        ScrollView(.vertical, showsIndicators: false) {
                            menuPanelContent(menu)
                                .frame(width: panelWidth, alignment: .topLeading)
                        }
                        .scrollIndicators(.hidden)
                        .frame(width: panelWidth, height: maxPanelHeight, alignment: .top)
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
                    .padding(.top, 56)
                    .padding(.trailing, clampedTrailing)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func toggleHanziHelper() {
        closeTopMenus()
        if showHanziHelper {
            withAnimation(.easeInOut(duration: 0.2)) { showHanziHelper = false }
        } else {
            if showFootprints {
                withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false }
            }
            if showLittleForest { closeLittleForest() }
            withAnimation(.easeOut(duration: 0.24)) { showHanziHelper = true }
        }
    }

    private var learningToolsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("学习工具")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            menuActionRow(
                title: "问生字 · 学笔顺",
                subtitle: "离线 9,574 字标准笔顺 · 局域网语音查字",
                symbol: "character.book.closed.fill",
                tint: Color(red: 0.043, green: 0.431, blue: 0.310),
                trailingBadge: "⌘K"
            ) {
                closeTopMenus()
                toggleHanziHelper()
            }

            let focusRunning = osKernel.focus.screen == .active
            menuActionRow(
                title: focusRunning ? "专注进行中" : "快速开始专注",
                subtitle: focusRunning
                    ? "正在专注「\(osKernel.focus.focusTag)」"
                    : "立即开启 \(osKernel.focus.focusMinutes) 分钟专注时钟",
                symbol: "timer",
                tint: focusRunning ? Color(red: 0.85, green: 0.47, blue: 0.02) : effectiveAccent,
                trailingBadge: focusRunning ? "进行中" : nil
            ) {
                closeTopMenus()
                if !focusRunning {
                    osKernel.focus.start()
                    viewModel.showNotice("已开始 \(osKernel.focus.focusMinutes) 分钟专注")
                }
            }

            menuActionRow(
                title: "试卷逐题切图",
                subtitle: "从试卷照片切出每道题",
                symbol: "doc.viewfinder",
                tint: effectiveAccent,
                trailingBadge: nil
            ) {
                closeTopMenus()
                onOpenExamCrop()
            }

            let castStreaming = CastSessionManager.shared.sessionState.isStreaming
            menuActionRow(
                title: "无线投屏接收",
                subtitle: "iPad AirPlay 镜像 · Android 扫码投屏",
                symbol: "airplayvideo",
                tint: castStreaming ? Color.green : Color(red: 0.16, green: 0.44, blue: 0.76),
                trailingBadge: castStreaming ? "投屏中" : nil
            ) {
                closeTopMenus()
                if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
                if showFootprints { withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false } }
                if showLittleForest { closeLittleForest() }
                withAnimation(XiaoyaMotion.panel) {
                    showCastReceiver = true
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
    }

    private var growthSpacePopoverContent: some View {
        let tree = littleForestStore.primaryTree
        let ripe = littleForestStore.ripeFruitCount
        let bond = dabingPet.bondInfo

        return VStack(alignment: .leading, spacing: 8) {
            Text("成长空间")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            menuActionRow(
                title: "小米的小森林",
                subtitle: ripe > 0
                    ? "Lv.\(tree.stage) \(tree.species.name) · \(ripe) 颗熟果可摘"
                    : "Lv.\(tree.stage) \(tree.species.name) · 共 \(littleForestStore.snapshot.trees.count) 棵树",
                symbol: "tree.fill",
                tint: Color(red: 0.043, green: 0.431, blue: 0.310),
                trailingBadge: ripe > 0 ? "\(ripe)果" : nil
            ) {
                closeTopMenus()
                if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
                if showFootprints { withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false } }
                openLittleForest()
            }

            menuActionRow(
                title: "成长足迹",
                subtitle: "连续 \(littleForestStore.snapshot.streakDays) 天 · 本周点亮 \(littleForestStore.weekActiveDays)/7 朵花",
                symbol: "star.fill",
                tint: Color(red: 0.851, green: 0.467, blue: 0.024),
                trailingBadge: nil
            ) {
                closeTopMenus()
                if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
                if showLittleForest { closeLittleForest() }
                withAnimation(.easeOut(duration: 0.24)) {
                    showFootprints = true
                }
            }

            Divider()
                .padding(.vertical, 2)

            HStack(spacing: 10) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(effectiveAccent)
                    .frame(width: 30, height: 30)
                    .background(effectiveAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text("陪伴宠物大饼")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Lv.\(bond.level) \(bond.title) · \(dabingPet.mode.displayLabel)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Toggle("", isOn: Binding(
                    get: { dabingPet.profile.visible },
                    set: { next in
                        if next != dabingPet.profile.visible {
                            dabingPet.toggleVisible()
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var controlCenterPopoverContent: some View {
        switch controlCenterPage {
        case .main:
            controlCenterMainPage
        case .wallpaper:
            VStack(alignment: .leading, spacing: 0) {
                controlCenterSubpageHeader("主题与壁纸")
                Divider()
                wallpaperPopoverContent
            }
        case .addWidget:
            VStack(alignment: .leading, spacing: 0) {
                controlCenterSubpageHeader("添加桌面组件")
                Divider()
                addWidgetPopoverContent
            }
        }
    }

    private func controlCenterSubpageHeader(_ title: String) -> some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(XiaoyaMotion.panel) {
                    controlCenterPage = .main
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                    Text("控制中心")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(effectiveAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
            Spacer()
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
            Spacer()
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var controlCenterMainPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            // System Connection Status Strip
            HStack(spacing: 7) {
                Circle()
                    .fill(viewModel.isOnline ? Color.green : Color.orange)
                    .frame(width: 7.5, height: 7.5)
                Text(viewModel.isOnline ? "系统在线" : "离线模式")
                    .font(.system(size: 11.5, weight: .semibold))
                if viewModel.pendingSyncCount > 0 {
                    Text("· 待同步 \(viewModel.pendingSyncCount)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 60.0)) { timeline in
                    Text(timeline.date.formatted(.dateTime.month().day().weekday(.abbreviated)))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            // Row 1: Two macOS Control Center Style Tiles (Edit Desktop & Parent Portal)
            HStack(spacing: 8) {
                if viewModel.canEdit {
                    controlCenterTile(
                        title: "编辑桌面",
                        subtitle: "移动与缩放",
                        symbol: "slider.horizontal.3",
                        active: viewModel.isEditing
                    ) {
                        closeTopMenus()
                        toggleEditingMode()
                    }
                }

                controlCenterTile(
                    title: "家长入口",
                    subtitle: "管控与设置",
                    symbol: "lock.fill",
                    active: false
                ) {
                    closeTopMenus()
                    onOpenParent()
                }
            }

            // Row 2: Add Widget Quick Module
            if viewModel.canEdit {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        controlCenterPage = .addWidget
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.app.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(effectiveAccent)
                            .frame(width: 30, height: 30)
                            .background(effectiveAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("添加桌面组件")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("时钟 · 专注 · 小树 · 问生字 · 任务")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(9)
                }
                .buttonStyle(XiaoyaMenuRowButtonStyle(accent: effectiveAccent, cornerRadius: 13, baseFillOpacity: 0.055))
            }

            // Row 3: Theme & Wallpaper Quick Module
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        controlCenterPage = .wallpaper
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "paintpalette.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(effectiveAccent)
                        Text("主题与壁纸")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Text("全部设置")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                }
                .buttonStyle(
                    XiaoyaChipButtonStyle(
                        accent: effectiveAccent,
                        shape: RoundedRectangle(cornerRadius: 8, style: .continuous),
                        showBackground: false,
                        hoverScale: 1.015
                    )
                )

                HStack(spacing: 8) {
                    ForEach(NativeDesktopWallpaperPalette.all, id: \.id) { item in
                        let isSelected: Bool = {
                            guard viewModel.themePrefs.localWallpaperPath == nil else { return false }
                            if case let .preset(id) = viewModel.layout.wallpaper { return id == item.id }
                            return false
                        }()
                        Button {
                            updateWallpaperPreset(item.id)
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(LinearGradient(colors: [item.colors[0], item.colors[2]], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 24, height: 24)
                                    .overlay(Circle().stroke(isSelected ? effectiveAccent : Color.white.opacity(0.75), lineWidth: isSelected ? 2.2 : 1))
                                Text(item.title)
                                    .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? effectiveAccent : .secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(
                            XiaoyaChipButtonStyle(
                                accent: effectiveAccent,
                                isSelected: isSelected,
                                shape: RoundedRectangle(cornerRadius: 9, style: .continuous),
                                showBackground: false,
                                hoverScale: 1.06
                            )
                        )
                    }
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controlCenterTile(
        title: String,
        subtitle: String,
        symbol: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(active ? .white : effectiveAccent)
                    .frame(width: 30, height: 30)
                    .background(active ? effectiveAccent : effectiveAccent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .bold))
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: active, cornerRadius: 13))
    }

    private func menuActionRow(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        trailingBadge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let badge = trailingBadge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: tint, cornerRadius: 11))
    }

    private var wallpaperPopoverContent: some View {
        let hasLocalWallpaper = viewModel.themePrefs.localWallpaperPath != nil
        let hasCustomWallpaper = activeCustomWallpaperImage != nil
        let scrim = hasLocalWallpaper ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? WallpaperBackdrop.defaultScrimOpacity)
        let blur = hasLocalWallpaper ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? WallpaperBackdrop.defaultBlurRadius)

        return VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("主题与壁纸")
                        .font(.system(size: 13.5, weight: .bold))
                    Spacer()
                    Button {
                        viewModel.themePrefs = NativeDesktopThemePreferences()
                        viewModel.showNotice("已恢复默认主题")
                    } label: {
                        Text("恢复默认")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(effectiveAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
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
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: isSelected, cornerRadius: 10))
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        closeTopMenus()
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
                    }
                    .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: effectiveAccent, isActive: true, cornerRadius: 10))

                    if hasLocalWallpaper {
                        Button {
                            viewModel.themePrefs.localWallpaperPath = nil
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 32, height: 30)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .red, isActive: false, cornerRadius: 10))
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
                            Button {
                                viewModel.themePrefs.accentMode = "auto"
                            } label: {
                                Text("跟随壁纸")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                            }
                            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, shape: Capsule(), showBackground: false, hoverScale: 1.04))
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
                            .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, isSelected: active, shape: Circle(), showBackground: false, hoverScale: 1.12))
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
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func themeOptionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: effectiveAccent, isSelected: selected, shape: Capsule()))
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
                        let styleLabel = style == "analog" ? "表盘" : (style == "flip" ? "翻页" : "数字")

                        Button(styleLabel) {
                            let nextStyle: String = {
                                switch style {
                                case "digital": return "flip"
                                case "flip": return "analog"
                                default: return "digital"
                                }
                            }()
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
                } else if widget.type == "my-tree" {
                    let surface = widget.settings["surface"]?.stringValue ?? "clear"
                    Button(surface == "glass" ? "玻璃" : "无框") {
                        let nextSurface = (surface == "glass") ? "clear" : "glass"
                        updateWidgetSettings(widgetId: widget.id, patch: ["surface": .string(nextSurface)])
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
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
            let showSeconds: Bool = {
                if case let .bool(v)? = widget.settings["showSeconds"] { return v }
                return false
            }()
            NativeGlassClockWidget(
                accent: effectiveAccent,
                clockStyle: clockStyle,
                surface: surface,
                showSeconds: showSeconds,
                width: width,
                height: height,
                onUpdateSettings: { nextStyle, nextSurface, nextSeconds in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "clockStyle": .string(nextStyle),
                            "surface": .string(nextSurface),
                            "showSeconds": .bool(nextSeconds),
                        ]
                    )
                }
            )
        case "timer":
            let initialMode = widget.settings["mode"]?.stringValue ?? "pomodoro"
            let initialMinutes = widget.settings["defaultMinutes"]?.intValue ?? 25
            let initialShortBreak = widget.settings["shortBreakMinutes"]?.intValue ?? 5
            let initialLongBreak = widget.settings["longBreakMinutes"]?.intValue ?? 15
            let initialTag = widget.settings["focusTag"]?.stringValue ?? "专注学习"
            NativeGlassTimerWidget(
                focusService: osKernel.focus,
                accent: effectiveAccent,
                initialMode: initialMode,
                initialMinutes: initialMinutes,
                initialShortBreakMinutes: initialShortBreak,
                initialLongBreakMinutes: initialLongBreak,
                initialFocusTag: initialTag,
                externalFocusRequest: pendingTimerFocusRequest,
                width: width,
                height: height,
                onPersistPreferences: { mode, minutes, shortBreak, longBreak, tag in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "mode": .string(mode),
                            "defaultMinutes": .number(Double(minutes)),
                            "shortBreakMinutes": .number(Double(shortBreak)),
                            "longBreakMinutes": .number(Double(longBreak)),
                            "focusTag": .string(tag),
                        ]
                    )
                },
                onOpenLittleForest: {
                    openLittleForest()
                }
            )
        case "dial-countdown":
            NativeDialCountdownWidget(width: width, height: height)
        case "qt-timer":
            let alarmEnabled: Bool = {
                if case let .bool(v)? = widget.settings["alarmEnabled"] { return v }
                return true
            }()
            NativeQTTimerWidget(
                accent: effectiveAccent,
                initialAlarmEnabled: alarmEnabled,
                width: width,
                height: height,
                onPersistAlarmEnabled: { nextEnabled in
                    updateWidgetSettings(widgetId: widget.id, patch: ["alarmEnabled": .bool(nextEnabled)])
                }
            )
        case "my-tree":
            let treeSurface = widget.settings["surface"]?.stringValue ?? "clear"
            let showTreeBadge: Bool = {
                if case let .bool(v)? = widget.settings["showBadge"] { return v }
                return true
            }()
            NativeGlassMyTreeWidget(
                growth: littleForestStore,
                dabing: dabingPet,
                accent: effectiveAccent,
                surface: treeSurface,
                showBadge: showTreeBadge,
                isEditingDesktop: viewModel.isEditing,
                width: width,
                height: height,
                onOpenLittleForest: {
                    openLittleForest()
                },
                onUpdateSettings: { nextSurface, nextShowBadge in
                    updateWidgetSettings(
                        widgetId: widget.id,
                        patch: [
                            "surface": .string(nextSurface),
                            "showBadge": .bool(nextShowBadge),
                        ]
                    )
                }
            )
        case "hanzi-helper":
            NativeGlassHanziWidget(
                controller: osKernel.hanzi,
                accent: effectiveAccent,
                onExpandFullOverlay: {
                    withAnimation(.easeOut(duration: 0.24)) {
                        showHanziHelper = true
                    }
                }
            )
        case "today-tasks":
            NativeGlassTodayTasksWidget(
                tasks: viewModel.tasks,
                accent: effectiveAccent,
                onToggleTask: { taskId, completed in
                    onToggleTask(taskId, completed)
                    if completed, let task = viewModel.tasks.first(where: { $0.id == taskId }) {
                        DabingPetEventBus.shared.emit(PetCompanionEvent(
                            sourceAppId: "native.today-tasks",
                            event: .taskCompleted,
                            message: "完成「\(task.title)」啦！大饼给你比个心～",
                            rewardXp: 4,
                            priority: .normal
                        ))
                    }
                },
                onLocalTaskCompleted: { title in
                    DabingPetEventBus.shared.emit(PetCompanionEvent(
                        sourceAppId: "native.today-tasks",
                        event: .taskCompleted,
                        message: "完成「\(title)」啦！大饼给你比个心～",
                        rewardXp: 4,
                        priority: .normal
                    ))
                },
                onAllTasksCompleted: {
                    DabingPetEventBus.shared.emit(PetCompanionEvent(
                        sourceAppId: "native.today-tasks",
                        event: .milestoneAchieved,
                        message: "今日学习任务全部通关啦！大饼为你欢呼！",
                        rewardXp: 6,
                        priority: .high
                    ))
                },
                onStartFocusForTask: { title in
                    if viewModel.hasWidget(type: "timer") {
                        pendingTimerFocusRequest = NativeTimerFocusRequest(title: title)
                        viewModel.showNotice("已用专注时钟开始「\(title)」")
                    } else {
                        viewModel.showNotice("请先在「编辑桌面 → 添加组件」放入专注时钟")
                    }
                },
                onOpenApp: { appId, taskId in
                    dabingPet.showMenuPopover = false
                    onOpenApp(appId, taskId)
                }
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
                        dabingPet.showMenuPopover = false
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
                subtitle: "极简数字 / 玻璃翻页钟 / 瑞士机械表盘（16×8）",
                symbol: "clock.fill",
                disabled: viewModel.hasWidget(type: "clock"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "clock")
            }

            addWidgetRow(
                title: "专注时钟",
                subtitle: "小米成长同款：专注中 / 走神了 / 等一下 三态圆环与彩虹复盘",
                symbol: "timer",
                disabled: viewModel.hasWidget(type: "timer"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "timer")
            }

            addWidgetRow(
                title: "旋钮倒计时",
                subtitle: "拖转设定 1–60 分钟，按中央开始或暂停",
                symbol: "dial.medium.fill",
                disabled: viewModel.hasWidget(type: "dial-countdown"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "dial-countdown")
            }

            addWidgetRow(
                title: "拟物双盘计时器",
                subtitle: "左侧认表教学模拟钟 + 右侧 60 分钟可视扇形旋钮倒计时（24×15）",
                symbol: "clock.badge.checkmark.fill",
                disabled: viewModel.hasWidget(type: "qt-timer"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "qt-timer")
            }

            addWidgetRow(
                title: "我的小树",
                subtitle: "无框盆栽小树，与小森林同步成长，右键菜单可喂星与设置",
                symbol: "tree.fill",
                disabled: viewModel.hasWidget(type: "my-tree"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "my-tree")
            }

            addWidgetRow(
                title: "问生字",
                subtitle: "桌面直接语音或打字查汉字标准笔顺（18×12）",
                symbol: "character.book.closed.fill",
                disabled: viewModel.hasWidget(type: "hanzi-helper"),
                disabledBadge: "已添加"
            ) {
                addBuiltInWidget(type: "hanzi-helper")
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: palette.accent, cornerRadius: 10, baseFillOpacity: 0.0))
        .disabled(disabled)
    }

    @ViewBuilder
    private var bottomDock: some View {
        let canChangeDock = viewModel.canEdit && viewModel.isEditing
        let dockContent = HStack(spacing: 12) {
            ForEach(viewModel.dockApps) { app in
                let isMountedOnDesktop = viewModel.hasLiveApp(appId: app.id)
                let isRunningWindow = viewModel.activeAppWindowId == app.id
                let isMinimizedWindow = isRunningWindow && viewModel.isAppWindowMinimized
                let title = isMinimizedWindow ? "\(app.manifest.name)（已收起，点此恢复）" : app.manifest.name
                let dotColor = isMinimizedWindow ? Color(red: 0.98, green: 0.73, blue: 0.22)
                    : ((isRunningWindow || isMountedOnDesktop) ? effectiveAccent : .clear)

                dockTile(id: app.id, title: title, dotColor: dotColor, isRunning: isRunningWindow) {
                    onOpenApp(app.id, nil)
                } icon: {
                    if let iconURL = app.iconFileURL, let img = NSImage(contentsOf: iconURL) {
                        Image(nsImage: img).resizable().scaledToFit().frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "app.fill").font(.system(size: 26))
                    }
                }
            }

            ForEach(nativeDock.shortcuts) { shortcut in
                let isRunning = nativeDock.activeShortcutID == shortcut.id
                dockTile(id: "native-\(shortcut.id)", title: shortcut.name,
                         dotColor: isRunning ? effectiveAccent : .clear, isRunning: isRunning) {
                    onNativeDockCommand(.open(shortcut.id))
                } icon: {
                    Image(nsImage: nativeDock.icon(for: shortcut)).resizable().scaledToFit().frame(width: 34, height: 34)
                }
                .contextMenu {
                    if canChangeDock {
                        Button("从 Dock 移除", role: .destructive) { onNativeDockCommand(.remove(shortcut.id)) }
                        Button("启用关闭窗口后返回小芽") { onNativeDockCommand(.enableWindowTracking) }
                    }
                }
            }

            if canChangeDock {
                dockTile(id: "native-dock-add", title: "添加本机应用") {
                    onNativeDockCommand(.add)
                } icon: {
                    Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)

        let fittingDock = ViewThatFits(in: .horizontal) {
            dockContent.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal) { dockContent }
                .frame(height: 76)
                .scrollIndicators(.hidden)
        }
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 18) {
                    fittingDock
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
            } else {
                fittingDock
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .overlayPreferenceValue(DockTooltipTargets.self) { targets in
            GeometryReader { geometry in
                ZStack {
                    if let id = hoveredDockAppId, let target = targets[id] {
                        let bounds = geometry[target.anchor]
                        Text(target.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.09, green: 0.15, blue: 0.12).opacity(0.9), in: RoundedRectangle(cornerRadius: 8))
                            .fixedSize()
                            .position(x: bounds.midX, y: bounds.minY - 19)
                            .id(id)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.16), value: hoveredDockAppId)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func dockTile<Icon: View>(
        id: String, title: String, dotColor: Color = .clear, isRunning: Bool = false,
        action: @escaping () -> Void, @ViewBuilder icon: () -> Icon
    ) -> some View {
        let isHovered = hoveredDockAppId == id
        return VStack(spacing: 4) {
            Button {
                dabingPet.showMenuPopover = false
                action()
            } label: {
                icon().frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 15, style: .continuous), interactive: true)
            .scaleEffect(isHovered ? 1.12 : 1.0)
            .offset(y: isHovered ? -4 : 0)
            .animation(XiaoyaMotion.playful, value: isHovered)
            .xiaoyaPointerHover { inside in
                hoveredDockAppId = inside ? id : (hoveredDockAppId == id ? nil : hoveredDockAppId)
            }
            .anchorPreference(key: DockTooltipTargets.self, value: .bounds) { anchor in
                [id: DockTooltipTarget(title: title, anchor: anchor)]
            }
            .onDisappear {
                if hoveredDockAppId == id { hoveredDockAppId = nil }
            }

            Circle().fill(dotColor).frame(width: isRunning ? 5.5 : 4.5, height: isRunning ? 5.5 : 4.5)
        }
    }

    // MARK: - Little Forest Transition Choreography

    private func openLittleForest() {
        guard !showLittleForest else { return }
        dabingPet.beginEnterLittleForest()
        withAnimation(.easeOut(duration: 0.26)) {
            showLittleForest = true
        }
    }

    private func closeLittleForest() {
        guard showLittleForest || dabingPet.isTransitioningForest else { return }
        withAnimation(.easeInOut(duration: 0.24)) {
            showLittleForest = false
        }
        dabingPet.beginExitLittleForest()
    }

    // MARK: - Layout Actions & Persistence

    private func toggleEditingMode() {
        let next = !viewModel.isEditing
        viewModel.isEditing = next
        if !next {
            closeTopMenus()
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
                let settings: [String: JSONValue]
                if type == "clock" {
                    settings = ["showGreeting": .bool(true), "clockStyle": .string("digital"), "surface": .string("glass"), "showSeconds": .bool(false)]
                } else if type == "my-tree" {
                    settings = ["surface": .string("clear"), "showBadge": .bool(true)]
                } else if type == "hanzi-helper" {
                    settings = ["surface": .string("glass")]
                } else if type == "dial-countdown" {
                    settings = [:]
                } else if type == "qt-timer" {
                    settings = ["alarmEnabled": .bool(true)]
                } else {
                    settings = ["mode": .string("pomodoro"), "defaultMinutes": .number(25), "shortBreakMinutes": .number(5), "longBreakMinutes": .number(15), "focusTag": .string("专注学习"), "surface": .string("glass")]
                }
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
                closeTopMenus()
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
                closeTopMenus()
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
                closeTopMenus()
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
