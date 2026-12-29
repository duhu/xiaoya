import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Native 16pt Grid Desktop ViewModel

enum DesktopOverlayCommand: Equatable {
    case openHanziHelper
    case toggleHanziHelper
    case openEnglishWordHelper
    case toggleEnglishWordHelper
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
    @Published var isEditing = false
    @Published var canEdit = true
    @Published var isManaged = false
    @Published var baseETag: String?
    @Published var dockConfig = DesktopDockConfig()
    @Published var isOnline = true
    @Published var pendingSyncCount = 0
    @Published var themePrefs = NativeDesktopThemePreferences.load() {
        didSet { themePrefs.save() }
    }
    @Published var statusNotice: String?
    @Published var isErrorNotice = false
    @Published var overlayCommand: DesktopOverlayCommandEvent?

    func sendOverlayCommand(_ command: DesktopOverlayCommand) {
        overlayCommand = DesktopOverlayCommandEvent(command: command)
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
        layout: DesktopLayout = DesktopCatalog.defaultLayout(),
        wallpapersDirectory: URL? = nil,
        stagedWallpapersDirectory: URL? = nil
    ) {
        self.layout = Self.ensureGridLayout(layout)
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

    func hasWidget(type: String) -> Bool {
        layout.widgets.contains { $0.type == type }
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

    static func sizeBounds(for widget: DesktopWidgetInstance) -> (minCol: Int, maxCol: Int, minRow: Int, maxRow: Int) {
        let entry = catalogEntry(for: widget.type)
        let minCol = entry?.minColSpan ?? 10
        let maxCol = entry?.maxColSpan ?? 96
        let minRow = entry?.minRowSpan ?? 6
        let maxRow = entry?.maxRowSpan ?? 72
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

    /// Normalizes legacy 12-column layouts (`rows == nil`) and strips retired web-app widgets onto the 16pt grid.
    static func ensureGridLayout(_ raw: DesktopLayout) -> DesktopLayout {
        if raw.rows != nil {
            let filtered = raw.widgets.filter { !DesktopCatalog.retiredWidgetTypes.contains($0.type) }
            guard filtered.count != raw.widgets.count else { return raw }
            return DesktopLayout(
                schemaVersion: raw.schemaVersion,
                columns: raw.columns,
                rows: raw.rows,
                wallpaper: raw.wallpaper,
                wallpaperBackdrop: raw.wallpaperBackdrop,
                widgets: filtered
            )
        }
        let targetCols = 64
        let targetRows = 40
        var placed: [DesktopWidgetInstance] = []
        var seenSingletons: Set<String> = []

        for widget in raw.widgets {
            guard !DesktopCatalog.retiredWidgetTypes.contains(widget.type),
                  let entry = catalogEntry(for: widget.type) else { continue }
            if !entry.allowMultiple && !seenSingletons.insert(widget.type).inserted { continue }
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
