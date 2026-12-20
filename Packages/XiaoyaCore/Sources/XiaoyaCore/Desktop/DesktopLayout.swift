import Foundation

public struct WallpaperPreset: Sendable, Codable, Equatable {
    public let id: String
    public let name: String
    public let description: String

    public init(id: String, name: String, description: String) {
        self.id = id
        self.name = name
        self.description = description
    }

    public var jsonValue: JSONValue {
        .object([
            "id": .string(id),
            "name": .string(name),
            "description": .string(description)
        ])
    }
}

public struct PickedWallpaperAsset: Sendable, Codable, Equatable {
    public let id: String
    public let ext: String
    public let url: String
    public let width: Int
    public let height: Int

    public init(id: String, ext: String, url: String, width: Int, height: Int) {
        self.id = id
        self.ext = ext
        self.url = url
        self.width = width
        self.height = height
    }

    public var jsonValue: JSONValue {
        .object([
            "id": .string(id),
            "ext": .string(ext),
            "url": .string(url),
            "width": .number(Double(width)),
            "height": .number(Double(height))
        ])
    }
}

public enum DesktopWallpaper: Sendable, Codable, Equatable {
    case preset(id: String)
    case custom(assetId: String, ext: String, url: String? = nil)

    private enum CodingKeys: String, CodingKey {
        case kind, id, assetId, ext, url
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "preset":
            let id = try container.decode(String.self, forKey: .id)
            self = .preset(id: id)
        case "custom":
            let assetId = try container.decode(String.self, forKey: .assetId)
            let ext = try container.decode(String.self, forKey: .ext)
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            self = .custom(assetId: assetId, ext: ext, url: url)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind,
                in: container,
                debugDescription: "Unsupported wallpaper kind: \(kind)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .preset(id):
            try container.encode("preset", forKey: .kind)
            try container.encode(id, forKey: .id)
        case let .custom(assetId, ext, url):
            try container.encode("custom", forKey: .kind)
            try container.encode(assetId, forKey: .assetId)
            try container.encode(ext, forKey: .ext)
            try container.encodeIfPresent(url, forKey: .url)
        }
    }

    public var jsonValue: JSONValue {
        switch self {
        case let .preset(id):
            return .object(["kind": .string("preset"), "id": .string(id)])
        case let .custom(assetId, ext, url):
            var obj: [String: JSONValue] = [
                "kind": .string("custom"),
                "assetId": .string(assetId),
                "ext": .string(ext)
            ]
            if let url {
                obj["url"] = .string(url)
            }
            return .object(obj)
        }
    }

    public static func from(json: JSONValue) -> DesktopWallpaper? {
        guard let obj = json.objectValue, let kind = obj["kind"]?.stringValue else { return nil }
        switch kind {
        case "preset":
            guard let id = obj["id"]?.stringValue else { return nil }
            return .preset(id: id)
        case "custom":
            guard let assetId = obj["assetId"]?.stringValue, let ext = obj["ext"]?.stringValue else { return nil }
            return .custom(assetId: assetId, ext: ext, url: obj["url"]?.stringValue)
        default:
            return nil
        }
    }
}

public struct WallpaperBackdrop: Sendable, Codable, Equatable {
    public static let defaultScrimOpacity: Double = 0.16
    public static let defaultBlurRadius: Double = 0.0
    public static let maxScrimOpacity: Double = 0.75
    public static let maxBlurRadius: Double = 24.0

    public let scrimOpacity: Double
    public let blurRadius: Double

    public init(
        scrimOpacity: Double = WallpaperBackdrop.defaultScrimOpacity,
        blurRadius: Double = WallpaperBackdrop.defaultBlurRadius
    ) {
        self.scrimOpacity = scrimOpacity
        self.blurRadius = blurRadius
    }

    public var jsonValue: JSONValue {
        .object([
            "scrimOpacity": .number(scrimOpacity),
            "blurRadius": .number(blurRadius)
        ])
    }

    public static func from(json: JSONValue) -> WallpaperBackdrop? {
        guard
            let obj = json.objectValue,
            case let .number(scrim)? = obj["scrimOpacity"],
            case let .number(blur)? = obj["blurRadius"],
            scrim.isFinite,
            blur.isFinite
        else {
            return nil
        }
        return WallpaperBackdrop(scrimOpacity: scrim, blurRadius: blur)
    }
}

public struct DesktopWidgetSize: Sendable, Codable, Equatable, Hashable {
    public let colSpan: Int
    public let rowSpan: Int

    public init(colSpan: Int, rowSpan: Int) {
        self.colSpan = colSpan
        self.rowSpan = rowSpan
    }

    public var jsonValue: JSONValue {
        .object([
            "colSpan": .number(Double(colSpan)),
            "rowSpan": .number(Double(rowSpan))
        ])
    }
}

public struct WidgetCatalogEntry: Sendable, Codable, Equatable {
    public let type: String
    public let name: String
    public let description: String
    public let defaultSize: DesktopWidgetSize
    public let minColSpan: Int
    public let maxColSpan: Int
    public let minRowSpan: Int
    public let maxRowSpan: Int
    public let allowedSizes: [DesktopWidgetSize]
    public let allowMultiple: Bool

    public init(
        type: String,
        name: String,
        description: String,
        defaultSize: DesktopWidgetSize,
        minColSpan: Int,
        maxColSpan: Int,
        minRowSpan: Int,
        maxRowSpan: Int,
        allowedSizes: [DesktopWidgetSize],
        allowMultiple: Bool
    ) {
        self.type = type
        self.name = name
        self.description = description
        self.defaultSize = defaultSize
        self.minColSpan = minColSpan
        self.maxColSpan = maxColSpan
        self.minRowSpan = minRowSpan
        self.maxRowSpan = maxRowSpan
        self.allowedSizes = allowedSizes
        self.allowMultiple = allowMultiple
    }

    public func supports(colSpan: Int, rowSpan: Int) -> Bool {
        (minColSpan...maxColSpan).contains(colSpan) && (minRowSpan...maxRowSpan).contains(rowSpan)
    }

    public var jsonValue: JSONValue {
        .object([
            "type": .string(type),
            "name": .string(name),
            "description": .string(description),
            "defaultSize": defaultSize.jsonValue,
            "minColSpan": .number(Double(minColSpan)),
            "maxColSpan": .number(Double(maxColSpan)),
            "minRowSpan": .number(Double(minRowSpan)),
            "maxRowSpan": .number(Double(maxRowSpan)),
            "allowedSizes": .array(allowedSizes.map(\.jsonValue)),
            "allowMultiple": .bool(allowMultiple)
        ])
    }
}

public struct DesktopWidgetInstance: Sendable, Codable, Equatable {
    public let id: String
    public let type: String
    public let col: Int
    public let row: Int
    public let colSpan: Int
    public let rowSpan: Int
    public let settings: [String: JSONValue]

    public init(
        id: String,
        type: String,
        col: Int,
        row: Int,
        colSpan: Int,
        rowSpan: Int,
        settings: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.type = type
        self.col = col
        self.row = row
        self.colSpan = colSpan
        self.rowSpan = rowSpan
        self.settings = settings
    }

    public var size: DesktopWidgetSize {
        DesktopWidgetSize(colSpan: colSpan, rowSpan: rowSpan)
    }

    public var jsonValue: JSONValue {
        .object([
            "id": .string(id),
            "type": .string(type),
            "col": .number(Double(col)),
            "row": .number(Double(row)),
            "colSpan": .number(Double(colSpan)),
            "rowSpan": .number(Double(rowSpan)),
            "settings": .object(settings)
        ])
    }

    public static func from(json: JSONValue) -> DesktopWidgetInstance? {
        guard
            let obj = json.objectValue,
            let id = obj["id"]?.stringValue,
            let type = obj["type"]?.stringValue,
            let col = obj["col"]?.intValue,
            let row = obj["row"]?.intValue,
            let colSpan = obj["colSpan"]?.intValue,
            let rowSpan = obj["rowSpan"]?.intValue
        else {
            return nil
        }
        let settings = obj["settings"]?.objectValue ?? [:]
        return DesktopWidgetInstance(
            id: id,
            type: type,
            col: col,
            row: row,
            colSpan: colSpan,
            rowSpan: rowSpan,
            settings: settings
        )
    }
}

public struct DesktopLayout: Sendable, Codable, Equatable {
    public static let defaultColumns = 12
    public static let maxGridCells = 512
    public static let maxWidgets = 24
    public static let maxLiveAppWidgets = 3
    public static let maxRowIndex = 6

    public let schemaVersion: Int
    public let columns: Int
    public let rows: Int?
    public let wallpaper: DesktopWallpaper
    public let wallpaperBackdrop: WallpaperBackdrop?
    public let widgets: [DesktopWidgetInstance]

    public init(
        schemaVersion: Int = XiaoyaCoreInfo.desktopLayoutSchemaVersion,
        columns: Int = DesktopLayout.defaultColumns,
        rows: Int? = nil,
        wallpaper: DesktopWallpaper = .preset(id: DesktopCatalog.defaultPresetId),
        wallpaperBackdrop: WallpaperBackdrop? = nil,
        widgets: [DesktopWidgetInstance]
    ) {
        self.schemaVersion = schemaVersion
        self.columns = columns
        self.rows = rows
        self.wallpaper = wallpaper
        self.wallpaperBackdrop = wallpaperBackdrop
        self.widgets = widgets
    }

    public var jsonValue: JSONValue {
        var obj: [String: JSONValue] = [
            "schemaVersion": .number(Double(schemaVersion)),
            "columns": .number(Double(columns)),
            "wallpaper": wallpaper.jsonValue,
            "widgets": .array(widgets.map(\.jsonValue))
        ]
        if let rows {
            obj["rows"] = .number(Double(rows))
        }
        if let wallpaperBackdrop {
            obj["wallpaperBackdrop"] = wallpaperBackdrop.jsonValue
        }
        return .object(obj)
    }

    public func removingDuplicateLiveApps() -> DesktopLayout {
        var seen: Set<String> = []
        let unique = widgets.filter { widget in
            guard widget.type == "live-app", let appId = widget.settings["appId"]?.stringValue,
                  AppRegistry.isValidAppId(appId) else { return true }
            return seen.insert(appId).inserted
        }
        guard unique.count != widgets.count else { return self }
        return DesktopLayout(
            schemaVersion: schemaVersion, columns: columns, rows: rows, wallpaper: wallpaper,
            wallpaperBackdrop: wallpaperBackdrop, widgets: unique
        )
    }

    public static func from(json: JSONValue) -> DesktopLayout? {
        guard
            let obj = json.objectValue,
            let schemaVersion = obj["schemaVersion"]?.intValue,
            let columns = obj["columns"]?.intValue,
            let wallpaperJSON = obj["wallpaper"],
            let wallpaper = DesktopWallpaper.from(json: wallpaperJSON),
            case let .array(widgetValues)? = obj["widgets"]
        else {
            return nil
        }
        let rows = obj["rows"]?.intValue
        if obj["rows"] != nil && rows == nil { return nil }
        let backdrop: WallpaperBackdrop?
        if let rawBackdrop = obj["wallpaperBackdrop"], rawBackdrop != .null {
            guard let parsed = WallpaperBackdrop.from(json: rawBackdrop) else { return nil }
            backdrop = parsed
        } else {
            backdrop = nil
        }
        var widgets: [DesktopWidgetInstance] = []
        widgets.reserveCapacity(widgetValues.count)
        for item in widgetValues {
            guard let widget = DesktopWidgetInstance.from(json: item) else { return nil }
            widgets.append(widget)
        }
        return DesktopLayout(
            schemaVersion: schemaVersion,
            columns: columns,
            rows: rows,
            wallpaper: wallpaper,
            wallpaperBackdrop: backdrop,
            widgets: widgets
        )
    }
}

public enum DesktopCatalog {
    public static let defaultPresetId = "morning-paper"

    public static let presets: [WallpaperPreset] = [
        WallpaperPreset(id: "morning-paper", name: "晨光暖白", description: "柔和暖白纸面，专注阅读不刺眼"),
        WallpaperPreset(id: "forest-mist", name: "森林浅绿", description: "清新护眼浅绿，像安静的窗边书桌"),
        WallpaperPreset(id: "sky-breeze", name: "晴空淡蓝", description: "通透明亮的淡蓝天空渐变"),
        WallpaperPreset(id: "warm-linen", name: "纸感米黄", description: "温暖书页米黄，柔和舒缓")
    ]

    public static let presetIds: Set<String> = Set(presets.map(\.id))

    public static let widgets: [WidgetCatalogEntry] = [
        WidgetCatalogEntry(
            type: "clock",
            name: "通用时钟",
            description: "数字、指针表盘或透明悬浮大时钟，唤醒后自动校正",
            defaultSize: DesktopWidgetSize(colSpan: 4, rowSpan: 2),
            minColSpan: 2,
            maxColSpan: 8,
            minRowSpan: 2,
            maxRowSpan: 4,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 3, rowSpan: 2),
                DesktopWidgetSize(colSpan: 4, rowSpan: 2),
                DesktopWidgetSize(colSpan: 6, rowSpan: 2)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "timer",
            name: "计时器",
            description: "正计时或倒计时",
            defaultSize: DesktopWidgetSize(colSpan: 4, rowSpan: 3),
            minColSpan: 3,
            maxColSpan: 8,
            minRowSpan: 3,
            maxRowSpan: 6,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 3, rowSpan: 3),
                DesktopWidgetSize(colSpan: 4, rowSpan: 3),
                DesktopWidgetSize(colSpan: 6, rowSpan: 4)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "today-tasks",
            name: "今日任务",
            description: "直接在桌面勾选完成学习任务，或点击进入对应工具",
            defaultSize: DesktopWidgetSize(colSpan: 5, rowSpan: 4),
            minColSpan: 3,
            maxColSpan: 10,
            minRowSpan: 3,
            maxRowSpan: 6,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 4, rowSpan: 4),
                DesktopWidgetSize(colSpan: 5, rowSpan: 4),
                DesktopWidgetSize(colSpan: 7, rowSpan: 4)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "app-shortcuts",
            name: "学习工具",
            description: "显示全部已启用应用，或放置单个应用快捷方式",
            defaultSize: DesktopWidgetSize(colSpan: 5, rowSpan: 3),
            minColSpan: 2,
            maxColSpan: 10,
            minRowSpan: 2,
            maxRowSpan: 6,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 3, rowSpan: 2),
                DesktopWidgetSize(colSpan: 5, rowSpan: 3),
                DesktopWidgetSize(colSpan: 6, rowSpan: 4)
            ],
            allowMultiple: true
        ),
        WidgetCatalogEntry(
            type: "app-summary",
            name: "应用摘要卡",
            description: "展示应用发布的进度、状态或动态计时，点击打开应用",
            defaultSize: DesktopWidgetSize(colSpan: 4, rowSpan: 2),
            minColSpan: 3,
            maxColSpan: 8,
            minRowSpan: 2,
            maxRowSpan: 4,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 3, rowSpan: 2),
                DesktopWidgetSize(colSpan: 4, rowSpan: 2),
                DesktopWidgetSize(colSpan: 6, rowSpan: 2)
            ],
            allowMultiple: true
        ),
        WidgetCatalogEntry(
            type: "live-app",
            name: "桌面实时应用",
            description: "直接在桌面上运行完整交互 Web App，支持长连接与一键全屏展开（最多 3 个）",
            defaultSize: DesktopWidgetSize(colSpan: 5, rowSpan: 4),
            minColSpan: 3,
            maxColSpan: 10,
            minRowSpan: 3,
            maxRowSpan: 8,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 4, rowSpan: 4),
                DesktopWidgetSize(colSpan: 5, rowSpan: 4),
                DesktopWidgetSize(colSpan: 6, rowSpan: 5)
            ],
            allowMultiple: true
        )
    ]

    public static let widgetsByType: [String: WidgetCatalogEntry] = Dictionary(
        uniqueKeysWithValues: widgets.map { ($0.type, $0) }
    )

    public static let allowedCustomWallpaperExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    public static let allowedWidgetSurfaces: Set<String> = ["glass", "paper", "clear"]
    public static let retiredWidgetTypes: Set<String> = ["dial-countdown"]

    public static let availableWidgets: [WidgetCatalogEntry] = [
        WidgetCatalogEntry(
            type: "clock", name: "时钟", description: "数字或指针表盘",
            defaultSize: DesktopWidgetSize(colSpan: 16, rowSpan: 8),
            minColSpan: 10, maxColSpan: 32, minRowSpan: 6, maxRowSpan: 20,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 12, rowSpan: 6),
                DesktopWidgetSize(colSpan: 16, rowSpan: 8),
                DesktopWidgetSize(colSpan: 24, rowSpan: 12)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "timer", name: "计时器", description: "倒计时或正计时",
            defaultSize: DesktopWidgetSize(colSpan: 16, rowSpan: 10),
            minColSpan: 12, maxColSpan: 32, minRowSpan: 8, maxRowSpan: 24,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 12, rowSpan: 8),
                DesktopWidgetSize(colSpan: 16, rowSpan: 10),
                DesktopWidgetSize(colSpan: 24, rowSpan: 14)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "qt-timer", name: "拟物双盘计时器", description: "左侧认表教学模拟钟 + 右侧 60 分钟可视扇形旋钮倒计时",
            defaultSize: DesktopWidgetSize(colSpan: 24, rowSpan: 15),
            minColSpan: 18, maxColSpan: 40, minRowSpan: 11, maxRowSpan: 26,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 20, rowSpan: 13),
                DesktopWidgetSize(colSpan: 24, rowSpan: 15),
                DesktopWidgetSize(colSpan: 30, rowSpan: 19)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "my-tree", name: "我的小树", description: "展示当前小树 6 阶段成长进度、喂专注星星或进入全屏小森林",
            defaultSize: DesktopWidgetSize(colSpan: 16, rowSpan: 10),
            minColSpan: 12, maxColSpan: 32, minRowSpan: 8, maxRowSpan: 24,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 12, rowSpan: 8),
                DesktopWidgetSize(colSpan: 16, rowSpan: 10),
                DesktopWidgetSize(colSpan: 24, rowSpan: 14)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "hanzi-helper", name: "问生字", description: "桌面直接语音或打字查汉字标准笔顺、拼音与组词",
            defaultSize: DesktopWidgetSize(colSpan: 18, rowSpan: 12),
            minColSpan: 14, maxColSpan: 36, minRowSpan: 10, maxRowSpan: 24,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 14, rowSpan: 10),
                DesktopWidgetSize(colSpan: 18, rowSpan: 12),
                DesktopWidgetSize(colSpan: 26, rowSpan: 16)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "word-helper", name: "查单词", description: "桌面直接语音或打字中英查单词、看自然拼读与例句",
            defaultSize: DesktopWidgetSize(colSpan: 18, rowSpan: 12),
            minColSpan: 14, maxColSpan: 36, minRowSpan: 10, maxRowSpan: 24,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 14, rowSpan: 10),
                DesktopWidgetSize(colSpan: 18, rowSpan: 12),
                DesktopWidgetSize(colSpan: 26, rowSpan: 16)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "today-tasks", name: "今日任务", description: "勾选完成学习任务或一键进入学习应用",
            defaultSize: DesktopWidgetSize(colSpan: 20, rowSpan: 16),
            minColSpan: 14, maxColSpan: 40, minRowSpan: 10, maxRowSpan: 32,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 16, rowSpan: 12),
                DesktopWidgetSize(colSpan: 20, rowSpan: 16),
                DesktopWidgetSize(colSpan: 28, rowSpan: 20)
            ],
            allowMultiple: false
        ),
        WidgetCatalogEntry(
            type: "app-summary", name: "应用原生卡片", description: "由应用 JSON Schema 驱动的原生液态玻璃数据卡片",
            defaultSize: DesktopWidgetSize(colSpan: 20, rowSpan: 14),
            minColSpan: 14, maxColSpan: 40, minRowSpan: 10, maxRowSpan: 28,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 16, rowSpan: 12),
                DesktopWidgetSize(colSpan: 20, rowSpan: 14),
                DesktopWidgetSize(colSpan: 26, rowSpan: 18)
            ],
            allowMultiple: true
        ),
        WidgetCatalogEntry(
            type: "live-app", name: "桌面实时应用", description: "在桌面上直接运行应用",
            defaultSize: DesktopWidgetSize(colSpan: 30, rowSpan: 22),
            minColSpan: 18, maxColSpan: 96, minRowSpan: 14, maxRowSpan: 72,
            allowedSizes: [
                DesktopWidgetSize(colSpan: 22, rowSpan: 16),
                DesktopWidgetSize(colSpan: 30, rowSpan: 22),
                DesktopWidgetSize(colSpan: 42, rowSpan: 29)
            ],
            allowMultiple: true
        )
    ]

    fileprivate static let availableWidgetsByType = Dictionary(uniqueKeysWithValues: availableWidgets.map { ($0.type, $0) })

    public static func defaultLayout(enabledAppIds _: [String]) -> DesktopLayout {
        DesktopLayout(
            columns: 64, rows: 40, wallpaper: .preset(id: defaultPresetId),
            wallpaperBackdrop: WallpaperBackdrop(),
            widgets: [
                DesktopWidgetInstance(
                    id: "widget-clock-default", type: "clock", col: 0, row: 0, colSpan: 16, rowSpan: 8,
                    settings: ["showGreeting": .bool(true), "clockStyle": .string("digital"), "surface": .string("clear")]
                ),
                DesktopWidgetInstance(
                    id: "widget-timer-default", type: "timer", col: 17, row: 0, colSpan: 16, rowSpan: 10,
                    settings: ["surface": .string("glass")]
                )
            ]
        )
    }
}

public enum DesktopLayoutValidationError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedSchemaVersion(Int)
    case invalidColumnCount(Int)
    case tooManyWidgets(Int)
    case tooManyLiveApps(Int)
    case invalidWallpaper(String)
    case invalidWidgetId(String)
    case duplicateWidgetId(String)
    case invalidWidgetType(String)
    case duplicateSingletonWidget(String)
    case duplicateLiveApp(String)
    case invalidWidgetBounds(String)
    case unsupportedWidgetSize(type: String, colSpan: Int, rowSpan: Int)
    case overlappingWidgets(String, String)
    case invalidWidgetSettings(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedSchemaVersion(v): return "Unsupported desktop schemaVersion \(v)"
        case let .invalidColumnCount(c): return "Desktop grid columns must be \(DesktopLayout.defaultColumns), got \(c)"
        case let .tooManyWidgets(n): return "Too many widgets (\(n) > \(DesktopLayout.maxWidgets))"
        case let .tooManyLiveApps(n): return "Too many live desktop apps (\(n) > \(DesktopLayout.maxLiveAppWidgets))"
        case let .invalidWallpaper(reason): return "Invalid wallpaper: \(reason)"
        case let .invalidWidgetId(id): return "Invalid widget id '\(id)'"
        case let .duplicateWidgetId(id): return "Duplicate widget id '\(id)'"
        case let .invalidWidgetType(type): return "Invalid widget type '\(type)'"
        case let .duplicateSingletonWidget(type): return "Widget type '\(type)' only allows a single instance"
        case let .duplicateLiveApp(appId): return "实时应用「\(appId)」只能放置一次"
        case let .invalidWidgetBounds(id): return "Widget '\(id)' is out of grid bounds"
        case let .unsupportedWidgetSize(type, w, h): return "Widget '\(type)' does not support size \(w)x\(h)"
        case let .overlappingWidgets(a, b): return "Widgets '\(a)' and '\(b)' overlap"
        case let .invalidWidgetSettings(reason): return "Invalid widget settings: \(reason)"
        }
    }
}

public enum DesktopLayoutValidator {
    public static func isValidAssetId(_ id: String) -> Bool {
        guard (4...64).contains(id.count) else { return false }
        return id.allSatisfy { ch in
            ch.isASCII && (ch.isLowercase || ch.isNumber || ch == "-")
        }
    }

    public static func isValidWidgetIdentifier(_ raw: String) -> Bool {
        guard (1...64).contains(raw.count) else { return false }
        return raw.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")
        }
    }

    public static func validate(_ layout: DesktopLayout, allowLegacyRows: Bool = false) throws {
        let maxRowIndex = layout.rows ?? (allowLegacyRows ? 40 : DesktopLayout.maxRowIndex)
        guard layout.schemaVersion == XiaoyaCoreInfo.desktopLayoutSchemaVersion else {
            throw DesktopLayoutValidationError.unsupportedSchemaVersion(layout.schemaVersion)
        }
        let allowedColumns = layout.rows == nil
            ? DesktopLayout.defaultColumns...DesktopLayout.defaultColumns : 1...DesktopLayout.maxGridCells
        guard allowedColumns.contains(layout.columns) else {
            throw DesktopLayoutValidationError.invalidColumnCount(layout.columns)
        }
        guard (1...DesktopLayout.maxGridCells).contains(maxRowIndex) else {
            throw DesktopLayoutValidationError.invalidWidgetBounds("grid")
        }
        guard layout.widgets.count <= DesktopLayout.maxWidgets else {
            throw DesktopLayoutValidationError.tooManyWidgets(layout.widgets.count)
        }

        switch layout.wallpaper {
        case let .preset(id):
            guard DesktopCatalog.presetIds.contains(id) else {
                throw DesktopLayoutValidationError.invalidWallpaper("Unknown preset '\(id)'")
            }
        case let .custom(assetId, ext, _):
            let cleanExt = ext.lowercased()
            guard isValidAssetId(assetId), DesktopCatalog.allowedCustomWallpaperExtensions.contains(cleanExt) else {
                throw DesktopLayoutValidationError.invalidWallpaper("Invalid custom wallpaper reference")
            }
        }

        if let backdrop = layout.wallpaperBackdrop {
            guard
                backdrop.scrimOpacity.isFinite,
                backdrop.blurRadius.isFinite,
                (0.0...WallpaperBackdrop.maxScrimOpacity).contains(backdrop.scrimOpacity),
                (0.0...WallpaperBackdrop.maxBlurRadius).contains(backdrop.blurRadius)
            else {
                throw DesktopLayoutValidationError.invalidWallpaper("wallpaperBackdrop out of allowed range")
            }
        }

        var seenIds: Set<String> = []
        var singletonTypesSeen: Set<String> = []
        var liveAppIds: Set<String> = []
        let liveAppCount = layout.widgets.filter { $0.type == "live-app" }.count
        guard liveAppCount <= DesktopLayout.maxLiveAppWidgets else {
            throw DesktopLayoutValidationError.tooManyLiveApps(liveAppCount)
        }

        for widget in layout.widgets {
            guard isValidWidgetIdentifier(widget.id) else {
                throw DesktopLayoutValidationError.invalidWidgetId(widget.id)
            }
            guard seenIds.insert(widget.id).inserted else {
                throw DesktopLayoutValidationError.duplicateWidgetId(widget.id)
            }
            guard isValidWidgetIdentifier(widget.type) else {
                throw DesktopLayoutValidationError.invalidWidgetType(widget.type)
            }

            guard
                widget.col >= 0,
                widget.row >= 0,
                widget.colSpan >= 1,
                widget.rowSpan >= 1,
                widget.col <= layout.columns - widget.colSpan,
                widget.row <= maxRowIndex - widget.rowSpan
            else {
                throw DesktopLayoutValidationError.invalidWidgetBounds(widget.id)
            }

            let catalog = layout.rows == nil ? DesktopCatalog.widgetsByType : DesktopCatalog.availableWidgetsByType
            if let entry = catalog[widget.type] {
                if !entry.allowMultiple && !singletonTypesSeen.insert(widget.type).inserted {
                    throw DesktopLayoutValidationError.duplicateSingletonWidget(widget.type)
                }
                guard entry.supports(colSpan: widget.colSpan, rowSpan: widget.rowSpan) else {
                    throw DesktopLayoutValidationError.unsupportedWidgetSize(
                        type: widget.type,
                        colSpan: widget.colSpan,
                        rowSpan: widget.rowSpan
                    )
                }
                try validateSettings(for: widget)
                if widget.type == "live-app", let appId = widget.settings["appId"]?.stringValue,
                   !liveAppIds.insert(appId).inserted {
                    throw DesktopLayoutValidationError.duplicateLiveApp(appId)
                }
            } else if DesktopCatalog.retiredWidgetTypes.contains(widget.type) {
                // Allow previously persisted retired widgets to load cleanly and be stripped on normalization.
            } else {
                // Preserve unknown widget types for forward compatibility with basic size bounds.
                guard layout.rows == nil, widget.colSpan <= layout.columns, widget.rowSpan <= 8 else {
                    throw DesktopLayoutValidationError.invalidWidgetBounds(widget.id)
                }
            }
        }

        for i in 0..<layout.widgets.count {
            let a = layout.widgets[i]
            for j in (i + 1)..<layout.widgets.count {
                let b = layout.widgets[j]
                if rectanglesOverlap(a, b) {
                    throw DesktopLayoutValidationError.overlappingWidgets(a.id, b.id)
                }
            }
        }
    }

    private static func validateSettings(for widget: DesktopWidgetInstance) throws {
        if let rawSurface = widget.settings["surface"] {
            guard let surface = rawSurface.stringValue, DesktopCatalog.allowedWidgetSurfaces.contains(surface) else {
                throw DesktopLayoutValidationError.invalidWidgetSettings("surface must be glass, paper, or clear")
            }
        }
        switch widget.type {
        case "app-summary", "live-app":
            guard let appId = widget.settings["appId"]?.stringValue, AppRegistry.isValidAppId(appId) else {
                throw DesktopLayoutValidationError.invalidWidgetSettings("\(widget.type) requires valid appId")
            }
        case "app-shortcuts":
            if let mode = widget.settings["mode"]?.stringValue {
                guard mode == "all" || mode == "single" else {
                    throw DesktopLayoutValidationError.invalidWidgetSettings("app-shortcuts mode must be all or single")
                }
                if mode == "single" {
                    guard let appId = widget.settings["appId"]?.stringValue, AppRegistry.isValidAppId(appId) else {
                        throw DesktopLayoutValidationError.invalidWidgetSettings("single app-shortcuts requires valid appId")
                    }
                }
            }
        default:
            break
        }
    }

    private static func rectanglesOverlap(_ a: DesktopWidgetInstance, _ b: DesktopWidgetInstance) -> Bool {
        let horizontal = a.col < (b.col + b.colSpan) && (a.col + a.colSpan) > b.col
        let vertical = a.row < (b.row + b.rowSpan) && (a.row + a.rowSpan) > b.row
        return horizontal && vertical
    }
}

public struct DesktopLoadResult: Sendable, Equatable {
    public let layout: DesktopLayout
    public let recoveredFromCorruption: Bool
    public let recoveryDiagnostic: String?

    public init(
        layout: DesktopLayout,
        recoveredFromCorruption: Bool = false,
        recoveryDiagnostic: String? = nil
    ) {
        self.layout = layout
        self.recoveredFromCorruption = recoveredFromCorruption
        self.recoveryDiagnostic = recoveryDiagnostic
    }
}

public protocol DesktopStoreProtocol: Sendable {
    func loadDesktop(enabledAppIds: [String]) async -> DesktopLoadResult
    func saveDesktop(_ layout: DesktopLayout) async throws -> DesktopLayout
    func discardStagedWallpapers(assetIds: [String]?) async -> Int
    func lastRecoveryDiagnostic() async -> String?
}

public actor InMemoryDesktopStore: DesktopStoreProtocol {
    private var storedLayout: DesktopLayout?
    private var stagedWallpapers: Set<String> = []
    private var committedWallpapers: Set<String> = []
    private var recoveryNotice: String?

    public init(initialLayout: DesktopLayout? = nil) {
        self.storedLayout = initialLayout
    }

    public func registerStagedWallpaper(assetId: String) {
        stagedWallpapers.insert(assetId)
    }

    public func loadDesktop(enabledAppIds: [String]) async -> DesktopLoadResult {
        if let storedLayout {
            return DesktopLoadResult(
                layout: storedLayout,
                recoveredFromCorruption: recoveryNotice != nil,
                recoveryDiagnostic: recoveryNotice
            )
        }
        return DesktopLoadResult(layout: DesktopCatalog.defaultLayout(enabledAppIds: enabledAppIds))
    }

    public func saveDesktop(_ layout: DesktopLayout) async throws -> DesktopLayout {
        try DesktopLayoutValidator.validate(layout)
        let normalized: DesktopLayout
        if case let .custom(assetId, ext, _) = layout.wallpaper {
            guard stagedWallpapers.contains(assetId) || committedWallpapers.contains(assetId) else {
                throw DesktopLayoutValidationError.invalidWallpaper("Referenced wallpaper asset '\(assetId)' not found")
            }
            stagedWallpapers.remove(assetId)
            committedWallpapers = [assetId]
            let cleanExt = ext.lowercased()
            let url = "\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__wallpapers/\(assetId).\(cleanExt)"
            normalized = DesktopLayout(
                schemaVersion: layout.schemaVersion,
                columns: layout.columns,
                rows: layout.rows,
                wallpaper: .custom(assetId: assetId, ext: cleanExt, url: url),
                wallpaperBackdrop: layout.wallpaperBackdrop,
                widgets: layout.widgets
            )
        } else {
            committedWallpapers.removeAll()
            normalized = layout
        }
        stagedWallpapers.removeAll()
        storedLayout = normalized
        recoveryNotice = nil
        return normalized
    }

    public func discardStagedWallpapers(assetIds: [String]?) async -> Int {
        if let assetIds {
            var count = 0
            for id in assetIds where stagedWallpapers.remove(id) != nil {
                count += 1
            }
            return count
        }
        let count = stagedWallpapers.count
        stagedWallpapers.removeAll()
        return count
    }

    public func lastRecoveryDiagnostic() async -> String? {
        recoveryNotice
    }
}
