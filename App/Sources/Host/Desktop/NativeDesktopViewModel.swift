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

enum DesktopOverlayCommand: Equatable {
    case openHanziHelper
    case toggleHanziHelper
    case toggleChineseStudy
    case toggleCastReceiver
    case toggleFootprints
    case toggleLittleForest
    case openLittleForest
    case closeLittleForest
    case dismissAllOverlays
}

struct DesktopOverlayCommandEvent: Equatable {
    let id = UUID()
    let command: DesktopOverlayCommand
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
    @Published var overlayCommand: DesktopOverlayCommandEvent?

    func sendOverlayCommand(_ command: DesktopOverlayCommand) {
        overlayCommand = DesktopOverlayCommandEvent(command: command)
    }

    var isForegroundAppWindowVisible: Bool {
        activeAppWindowId != nil && !isAppWindowMinimized
    }

    let wallpapersDirectory: URL?
    let stagedWallpapersDirectory: URL?

    private struct CachedImageEntry {
        let modDate: Date?
        let fileSize: Int64
        let image: NSImage
    }

    private var imageCache: [String: CachedImageEntry] = [:]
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

    func cachedImage(atPath path: String) -> NSImage? {
        cachedImage(at: URL(fileURLWithPath: path))
    }

    func cachedImage(at url: URL) -> NSImage? {
        let key = url.standardizedFileURL.path
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let modDate = values?.contentModificationDate
        let fileSize = Int64(values?.fileSize ?? -1)
        if let hit = imageCache[key], hit.modDate == modDate, hit.fileSize == fileSize {
            return hit.image
        }
        guard let loaded = NSImage(contentsOf: url) else {
            imageCache.removeValue(forKey: key)
            return nil
        }
        if imageCache.count >= 48 {
            imageCache.removeAll(keepingCapacity: true)
        }
        imageCache[key] = CachedImageEntry(modDate: modDate, fileSize: fileSize, image: loaded)
        return loaded
    }

    func customWallpaperImage() -> NSImage? {
        guard case let .custom(assetId, ext, _) = layout.wallpaper else { return nil }
        let fileName = "\(assetId).\(ext.lowercased())"
        if let dir = wallpapersDirectory {
            let committedURL = dir.appendingPathComponent(fileName)
            if let img = cachedImage(at: committedURL) {
                return img
            }
        }
        if let stagedDir = stagedWallpapersDirectory {
            let stagedURL = stagedDir.appendingPathComponent(fileName)
            if let img = cachedImage(at: stagedURL) {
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
            let deduped = raw.removingDuplicateLiveApps()
            let filtered = deduped.widgets.filter { !DesktopCatalog.retiredWidgetTypes.contains($0.type) }
            guard filtered.count != deduped.widgets.count else { return deduped }
            return DesktopLayout(
                schemaVersion: deduped.schemaVersion,
                columns: deduped.columns,
                rows: deduped.rows,
                wallpaper: deduped.wallpaper,
                wallpaperBackdrop: deduped.wallpaperBackdrop,
                widgets: filtered
            )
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

    func projectedWidgets(cols: Int, rows: Int) -> [DesktopWidgetInstance] {
        DesktopLayoutProjector.project(layout: layout, toColumns: cols, rows: rows)
    }

    func preservingReferenceGrid(
        widgets: [DesktopWidgetInstance]? = nil,
        wallpaper: DesktopWallpaper? = nil,
        wallpaperBackdrop: WallpaperBackdrop? = nil
    ) -> DesktopLayout {
        DesktopLayout(
            schemaVersion: layout.schemaVersion,
            columns: layout.columns,
            rows: layout.rows,
            wallpaper: wallpaper ?? layout.wallpaper,
            wallpaperBackdrop: wallpaperBackdrop ?? layout.wallpaperBackdrop ?? WallpaperBackdrop(),
            widgets: widgets ?? layout.widgets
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
