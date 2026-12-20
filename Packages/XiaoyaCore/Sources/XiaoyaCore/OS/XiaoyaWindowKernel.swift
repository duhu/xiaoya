import Foundation

// MARK: - Unified App Descriptor & Registry Models

public enum XiaoyaAppRuntimeKind: String, Codable, Equatable, Sendable {
    case nativeInStage
    case webInStage
    case externalProcess
}

public enum XiaoyaWindowRole: String, Codable, Equatable, Sendable {
    /// Single foreground focus window (mutually exclusive with other primary windows).
    case primaryStage
    /// Lightweight utility overlay (e.g., 问生字 ⌘K) that may temporarily stack above a primary window or focus mode.
    case utilityOverlay
}

public enum XiaoyaWindowEntrySurface: String, Codable, Equatable, Sendable {
    case dockPinned
    case dockDynamic
    case topBarLearningTools
    case topBarGrowthSpace
    case contextualOnly
}

public enum XiaoyaBackgroundPolicy: Equatable, Codable, Sendable {
    /// Terminate immediately when closed or switched away to keep memory footprint minimal.
    case terminateImmediately
    /// Keep lightweight state alive in background after pausing media/hardware, then auto-evict after `seconds`.
    case suspendWithTTL(seconds: Double)
    /// Stay alive without TTL while actively streaming (e.g., wireless cast), then start TTL once idle.
    case keepAliveWhileStreaming(idleTTLSeconds: Double)

    public var idleTTLSeconds: Double? {
        switch self {
        case .terminateImmediately:
            return nil
        case let .suspendWithTTL(seconds):
            return max(0, seconds)
        case let .keepAliveWhileStreaming(idleTTLSeconds):
            return max(0, idleTTLSeconds)
        }
    }

    public var supportsBackgroundRetention: Bool {
        switch self {
        case .terminateImmediately:
            return false
        case .suspendWithTTL, .keepAliveWhileStreaming:
            return true
        }
    }
}

public struct XiaoyaResourceClaims: OptionSet, Codable, Equatable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let camera = XiaoyaResourceClaims(rawValue: 1 << 0)
    public static let microphone = XiaoyaResourceClaims(rawValue: 1 << 1)
    public static let audioPlayback = XiaoyaResourceClaims(rawValue: 1 << 2)
    public static let castReceiver = XiaoyaResourceClaims(rawValue: 1 << 3)
}

public struct XiaoyaWindowGeometrySpec: Equatable, Codable, Sendable {
    public let defaultWidth: Double
    public let defaultHeight: Double
    public let minWidth: Double
    public let minHeight: Double
    public let allowsResize: Bool
    public let allowsFullscreen: Bool
    public let allowsMinimize: Bool
    public let prefersFullscreenInitially: Bool
    public let usesSidebarByDefault: Bool

    public init(
        defaultWidth: Double = 1180,
        defaultHeight: Double = 740,
        minWidth: Double = 680,
        minHeight: Double = 460,
        allowsResize: Bool = true,
        allowsFullscreen: Bool = true,
        allowsMinimize: Bool = true,
        prefersFullscreenInitially: Bool = false,
        usesSidebarByDefault: Bool = false
    ) {
        self.defaultWidth = max(minWidth, defaultWidth)
        self.defaultHeight = max(minHeight, defaultHeight)
        self.minWidth = max(320, minWidth)
        self.minHeight = max(260, minHeight)
        self.allowsResize = allowsResize
        self.allowsFullscreen = allowsFullscreen
        self.allowsMinimize = allowsMinimize
        self.prefersFullscreenInitially = prefersFullscreenInitially
        self.usesSidebarByDefault = usesSidebarByDefault
    }
}

public struct XiaoyaAppDescriptor: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let symbol: String
    public let emblemText: String?
    public let runtimeKind: XiaoyaAppRuntimeKind
    public let role: XiaoyaWindowRole
    public let entrySurface: XiaoyaWindowEntrySurface
    public let backgroundPolicy: XiaoyaBackgroundPolicy
    public let resourceClaims: XiaoyaResourceClaims
    public let geometry: XiaoyaWindowGeometrySpec

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        symbol: String = "app",
        emblemText: String? = nil,
        runtimeKind: XiaoyaAppRuntimeKind,
        role: XiaoyaWindowRole = .primaryStage,
        entrySurface: XiaoyaWindowEntrySurface,
        backgroundPolicy: XiaoyaBackgroundPolicy,
        resourceClaims: XiaoyaResourceClaims = [],
        geometry: XiaoyaWindowGeometrySpec = XiaoyaWindowGeometrySpec()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.emblemText = emblemText
        self.runtimeKind = runtimeKind
        self.role = role
        self.entrySurface = entrySurface
        self.backgroundPolicy = backgroundPolicy
        self.resourceClaims = resourceClaims
        self.geometry = geometry
    }
}

// MARK: - Canonical Built-In App Catalog

public enum XiaoyaBuiltInAppID {
    public static let chineseStudy = "native.chinese-study"
    public static let mathStudy = "native.math-study"
    public static let englishStudy = "native.english-study"
    public static let learningResources = "native.learning-resources"
    public static let littleForest = "native.little-forest"
    public static let footprints = "native.footprints"
    public static let giftShop = "native.gift-shop"
    public static let praiseArchive = "native.praise-archive"
    public static let castReceiver = "native.cast-receiver"
    public static let hanziHelper = "native.hanzi-helper"
    public static let englishWordHelper = "native.word-helper"
    public static let examCrop = "native.exam-crop"

    public static func webApp(id: String) -> String {
        id.hasPrefix("web.") ? id : "web.\(id)"
    }
}

public enum XiaoyaBuiltInAppCatalog {
    public static let all: [XiaoyaAppDescriptor] = [
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.chineseStudy,
            title: "小芽语文",
            subtitle: "字词 · 诗文 · 练字",
            symbol: "pencil.and.outline",
            emblemText: "语",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .dockPinned,
            backgroundPolicy: .suspendWithTTL(seconds: 300),
            resourceClaims: [.camera, .microphone, .audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1320,
                defaultHeight: 840,
                minWidth: 920,
                minHeight: 600,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: true
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.mathStudy,
            title: "小芽数学",
            subtitle: "错题 · 计算 · 专题",
            symbol: "function",
            emblemText: "数",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .dockPinned,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 860,
                defaultHeight: 620,
                minWidth: 680,
                minHeight: 480,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: true,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.englishStudy,
            title: "小芽英语",
            subtitle: "拼读 · 默写 · 复习",
            symbol: "character.book.closed",
            emblemText: "英",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .dockPinned,
            backgroundPolicy: .suspendWithTTL(seconds: 300),
            resourceClaims: [.audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1320,
                defaultHeight: 840,
                minWidth: 920,
                minHeight: 600,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: true
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.learningResources,
            title: "学习资料",
            subtitle: "精读书库 · 纸书伴读 · 文件",
            symbol: "books.vertical",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .dockPinned,
            backgroundPolicy: .suspendWithTTL(seconds: 300),
            resourceClaims: [.audioPlayback, .microphone],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1380,
                defaultHeight: 860,
                minWidth: 920,
                minHeight: 600,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: true
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.littleForest,
            title: "小米的小森林",
            subtitle: "与桌面小树、大饼实时同步",
            symbol: "tree",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .topBarGrowthSpace,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [.audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1320,
                defaultHeight: 840,
                minWidth: 880,
                minHeight: 580,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.footprints,
            title: "成长看板",
            subtitle: "我的成长 · 卡册 · 足迹勋章",
            symbol: "chart.bar.doc.horizontal",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .topBarGrowthSpace,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1180,
                defaultHeight: 740,
                minWidth: 840,
                minHeight: 560,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: false,
                usesSidebarByDefault: true
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.giftShop,
            title: "礼物商城",
            subtitle: "心愿礼物 · 大饼装扮 · 我的兑换",
            symbol: "gift",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .topBarGrowthSpace,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [.audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1180,
                defaultHeight: 760,
                minWidth: 860,
                minHeight: 580,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: false,
                usesSidebarByDefault: true
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.praiseArchive,
            title: "夸奖档案",
            subtitle: "完成作业的温暖回忆",
            symbol: "sparkles",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .contextualOnly,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [.audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1020,
                defaultHeight: 680,
                minWidth: 760,
                minHeight: 520,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.castReceiver,
            title: "小芽无线投屏",
            subtitle: "AirPlay · 扫码传图 · 镜像",
            symbol: "airplayvideo",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .topBarLearningTools,
            backgroundPolicy: .keepAliveWhileStreaming(idleTTLSeconds: 120),
            resourceClaims: [.castReceiver, .audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1060,
                defaultHeight: 700,
                minWidth: 680,
                minHeight: 460,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.hanziHelper,
            title: "问生字",
            subtitle: "动态笔顺 · 结构拆解 · 常用组词",
            symbol: "character.book.closed",
            runtimeKind: .nativeInStage,
            role: .utilityOverlay,
            entrySurface: .topBarLearningTools,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [.microphone, .audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1020,
                defaultHeight: 660,
                minWidth: 760,
                minHeight: 520,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.englishWordHelper,
            title: "查单词",
            subtitle: "中英互查 · 自然拼读 · 教材定位 · 例句",
            symbol: "text.book.closed",
            runtimeKind: .nativeInStage,
            role: .utilityOverlay,
            entrySurface: .topBarLearningTools,
            backgroundPolicy: .terminateImmediately,
            resourceClaims: [.microphone, .audioPlayback],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1080,
                defaultHeight: 690,
                minWidth: 820,
                minHeight: 540,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )
        ),
        XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.examCrop,
            title: "作业批改台",
            subtitle: "伴读答疑 · 作业批改 · 错题本",
            symbol: "doc.text.viewfinder",
            runtimeKind: .nativeInStage,
            role: .primaryStage,
            entrySurface: .dockPinned,
            backgroundPolicy: .suspendWithTTL(seconds: 300),
            resourceClaims: [.camera, .microphone, .audioPlayback, .castReceiver],
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: 1360,
                defaultHeight: 840,
                minWidth: 960,
                minHeight: 620,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: true
            )
        ),
    ]

    public static func makeWebAppDescriptor(from manifest: LearningAppManifest) -> XiaoyaAppDescriptor {
        let win = manifest.window
        let defaultW: Double
        let defaultH: Double
        switch win?.defaultSize ?? .standard {
        case .compact:
            defaultW = Double(win?.defaultWidth ?? 680)
            defaultH = Double(win?.defaultHeight ?? 520)
        case .large, .maximized:
            defaultW = Double(win?.defaultWidth ?? 1280)
            defaultH = Double(win?.defaultHeight ?? 800)
        case .standard:
            defaultW = Double(win?.defaultWidth ?? 1120)
            defaultH = Double(win?.defaultHeight ?? 720)
        }

        var claims: XiaoyaResourceClaims = []
        if manifest.capabilities.contains(.mediaCameraCapture) || manifest.capabilities.contains(.nativeCameraVision) {
            claims.insert(.camera)
        }
        if manifest.capabilities.contains(.mediaMicCapture) || manifest.capabilities.contains(.nativeSpeechInput) {
            claims.insert(.microphone)
        }
        if manifest.capabilities.contains(.mediaAudioOutput) {
            claims.insert(.audioPlayback)
        }

        return XiaoyaAppDescriptor(
            id: XiaoyaBuiltInAppID.webApp(id: manifest.id),
            title: manifest.name,
            subtitle: nil,
            symbol: "app",
            runtimeKind: .webInStage,
            role: .primaryStage,
            entrySurface: .dockDynamic,
            backgroundPolicy: .suspendWithTTL(seconds: 600),
            resourceClaims: claims,
            geometry: XiaoyaWindowGeometrySpec(
                defaultWidth: defaultW,
                defaultHeight: defaultH,
                minWidth: Double(win?.minWidth ?? 520),
                minHeight: Double(win?.minHeight ?? 420),
                allowsResize: win?.resizable ?? true,
                allowsFullscreen: true,
                allowsMinimize: true,
                prefersFullscreenInitially: win?.defaultSize == .maximized,
                usesSidebarByDefault: false
            )
        )
    }
}

// MARK: - Safe-Bounded Window Geometry Engine

public struct XiaoyaWindowSize: Equatable, Codable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct XiaoyaWindowRect: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public enum XiaoyaWindowGeometryEngine {
    public static let defaultTopInset: Double = 58
    public static let defaultBottomInset: Double = 88
    public static let defaultHorizontalInset: Double = 16
    public static let defaultMarginInsideStage: Double = 4

    /// Computes the safe window stage rect inside the desktop window (top-left origin, avoiding top bar & bottom dock).
    public static func safeStageBounds(
        containerSize: XiaoyaWindowSize,
        topInset: Double = defaultTopInset,
        bottomInset: Double = defaultBottomInset,
        horizontalInset: Double = defaultHorizontalInset
    ) -> XiaoyaWindowRect {
        let usableW = max(320, containerSize.width - horizontalInset * 2)
        let usableH = max(260, containerSize.height - topInset - bottomInset)
        return XiaoyaWindowRect(
            x: horizontalInset,
            y: topInset,
            width: usableW,
            height: usableH
        )
    }

    public static func defaultCenteredRect(
        spec: XiaoyaWindowGeometrySpec,
        stageBounds: XiaoyaWindowRect
    ) -> XiaoyaWindowRect {
        let maxW = max(320, stageBounds.width - defaultMarginInsideStage * 2)
        let maxH = max(260, stageBounds.height - defaultMarginInsideStage * 2)
        let w = min(maxW, max(min(spec.minWidth, maxW), spec.defaultWidth))
        let h = min(maxH, max(min(spec.minHeight, maxH), spec.defaultHeight))
        let x = floor(stageBounds.x + (stageBounds.width - w) / 2.0)
        let y = floor(stageBounds.y + (stageBounds.height - h) / 2.0)
        return XiaoyaWindowRect(x: x, y: y, width: floor(w), height: floor(h))
    }

    public static func clampedRect(
        _ rect: XiaoyaWindowRect,
        spec: XiaoyaWindowGeometrySpec,
        stageBounds: XiaoyaWindowRect
    ) -> XiaoyaWindowRect {
        let maxW = max(320, stageBounds.width - defaultMarginInsideStage * 2)
        let maxH = max(260, stageBounds.height - defaultMarginInsideStage * 2)
        let effectiveMinW = min(spec.minWidth, maxW)
        let effectiveMinH = min(spec.minHeight, maxH)
        let w = min(maxW, max(effectiveMinW, rect.width))
        let h = min(maxH, max(effectiveMinH, rect.height))

        let minX = stageBounds.x + defaultMarginInsideStage
        let maxX = max(minX, stageBounds.maxX - defaultMarginInsideStage - w)
        let minY = stageBounds.y + defaultMarginInsideStage
        let maxY = max(minY, stageBounds.maxY - defaultMarginInsideStage - h)

        let x = min(maxX, max(minX, rect.x))
        let y = min(maxY, max(minY, rect.y))
        return XiaoyaWindowRect(x: floor(x), y: floor(y), width: floor(w), height: floor(h))
    }

    public static func applyDrag(
        originRect: XiaoyaWindowRect,
        deltaX: Double,
        deltaY: Double,
        spec: XiaoyaWindowGeometrySpec,
        stageBounds: XiaoyaWindowRect
    ) -> XiaoyaWindowRect {
        let proposed = XiaoyaWindowRect(
            x: originRect.x + deltaX,
            y: originRect.y + deltaY,
            width: originRect.width,
            height: originRect.height
        )
        return clampedRect(proposed, spec: spec, stageBounds: stageBounds)
    }

    public static func applyResize(
        originRect: XiaoyaWindowRect,
        deltaWidth: Double,
        deltaHeight: Double,
        spec: XiaoyaWindowGeometrySpec,
        stageBounds: XiaoyaWindowRect
    ) -> XiaoyaWindowRect {
        guard spec.allowsResize else {
            return clampedRect(originRect, spec: spec, stageBounds: stageBounds)
        }
        let maxAvailableW = max(320, stageBounds.maxX - defaultMarginInsideStage - originRect.x)
        let maxAvailableH = max(260, stageBounds.maxY - defaultMarginInsideStage - originRect.y)
        let effectiveMinW = min(spec.minWidth, maxAvailableW)
        let effectiveMinH = min(spec.minHeight, maxAvailableH)
        let nextW = min(maxAvailableW, max(effectiveMinW, originRect.width + deltaWidth))
        let nextH = min(maxAvailableH, max(effectiveMinH, originRect.height + deltaHeight))
        let proposed = XiaoyaWindowRect(
            x: originRect.x,
            y: originRect.y,
            width: nextW,
            height: nextH
        )
        return clampedRect(proposed, spec: spec, stageBounds: stageBounds)
    }
}

// MARK: - OS-Level Window Lifecycle State Machine & Resource Arbiter

public enum XiaoyaBackgroundReason: String, Codable, Equatable, Sendable {
    case userMinimized
    case switchedToOtherApp
    case systemSuspended
}

public enum XiaoyaTerminationReason: String, Codable, Equatable, Sendable {
    case userClosed
    case switchedAwayPolicy
    case idleTTLExpired
    case systemEvent
    case memoryPressure
    case appUnregistered
}

public enum XiaoyaSystemSuspensionEvent: String, Codable, Equatable, Sendable {
    case screenLocked
    case immersiveFocusEntered
    case learningModeExited
    case memoryPressure
}

public enum XiaoyaWindowSessionPhase: Equatable, Codable, Sendable {
    case active
    case backgrounded(
        reason: XiaoyaBackgroundReason,
        sinceMs: Double,
        ttlDeadlineMs: Double?,
        isStreamingExempt: Bool
    )
}

public struct XiaoyaWindowSession: Equatable, Codable, Sendable {
    public let appId: String
    public let role: XiaoyaWindowRole
    public var phase: XiaoyaWindowSessionPhase
    public var isFullscreen: Bool
    public var routePayload: String?
    public var activeResourceClaims: XiaoyaResourceClaims
    public var lastActiveMs: Double

    public init(
        appId: String,
        role: XiaoyaWindowRole,
        phase: XiaoyaWindowSessionPhase,
        isFullscreen: Bool,
        routePayload: String?,
        activeResourceClaims: XiaoyaResourceClaims,
        lastActiveMs: Double
    ) {
        self.appId = appId
        self.role = role
        self.phase = phase
        self.isFullscreen = isFullscreen
        self.routePayload = routePayload
        self.activeResourceClaims = activeResourceClaims
        self.lastActiveMs = lastActiveMs
    }
}

public struct XiaoyaDesktopCoordination: Equatable, Sendable {
    public let activePrimaryAppId: String?
    public let activeUtilityAppId: String?
    public let minimizedAppIds: Set<String>
    public let runningAppIds: Set<String>
    public let streamingBackgroundAppIds: Set<String>

    public var hasForegroundPrimaryWindow: Bool {
        activePrimaryAppId != nil
    }

    public var hasAnyForegroundWindow: Bool {
        activePrimaryAppId != nil || activeUtilityAppId != nil
    }

    public var blocksHomeworkTower: Bool {
        hasAnyForegroundWindow
    }

    public var blocksCelebration: Bool {
        hasAnyForegroundWindow
    }

    public var blocksEmbeddedWebWidgets: Bool {
        hasForegroundPrimaryWindow
    }
}

public enum XiaoyaWindowEffect: Equatable, Sendable {
    case activate(appId: String, route: String?, restoredFromBackground: Bool)
    case enterBackground(appId: String, reason: XiaoyaBackgroundReason)
    case releaseResources(appId: String, resources: XiaoyaResourceClaims)
    case terminate(appId: String, reason: XiaoyaTerminationReason)
    case scheduleTTLCheck(deadlineMs: Double)
    case cancelTTLCheck
}

/// Pure, deterministic OS-level Window & Resource Scheduler.
/// Manages single-foreground primary windows, stacked utility overlays, background TTL eviction,
/// and hardware/media resource arbitration.
public struct XiaoyaWindowKernel: Sendable {
    public private(set) var descriptors: [String: XiaoyaAppDescriptor] = [:]
    public private(set) var sessions: [String: XiaoyaWindowSession] = [:]
    public private(set) var activePrimaryAppId: String?
    public private(set) var activeUtilityAppId: String?
    private var streamingAppIds: Set<String> = []

    public init(descriptors: [XiaoyaAppDescriptor] = XiaoyaBuiltInAppCatalog.all) {
        for desc in descriptors {
            self.descriptors[desc.id] = desc
        }
    }

    public var desktopCoordination: XiaoyaDesktopCoordination {
        var minimized: Set<String> = []
        var streamingBG: Set<String> = []
        for (appId, session) in sessions {
            if case let .backgrounded(_, _, _, isStreaming) = session.phase {
                minimized.insert(appId)
                if isStreaming { streamingBG.insert(appId) }
            }
        }
        return XiaoyaDesktopCoordination(
            activePrimaryAppId: activePrimaryAppId,
            activeUtilityAppId: activeUtilityAppId,
            minimizedAppIds: minimized,
            runningAppIds: Set(sessions.keys),
            streamingBackgroundAppIds: streamingBG
        )
    }

    public mutating func register(_ descriptor: XiaoyaAppDescriptor) {
        descriptors[descriptor.id] = descriptor
    }

    public mutating func unregister(appId: String) -> [XiaoyaWindowEffect] {
        descriptors.removeValue(forKey: appId)
        guard sessions[appId] != nil else { return [] }
        var effects = terminateSession(appId: appId, reason: .appUnregistered)
        effects.append(ttlScheduleEffect())
        return effects
    }

    /// Launches or activates an app window, enforcing single-foreground primary constraints and resource arbitration.
    public mutating func launch(
        appId: String,
        route: String? = nil,
        nowMs: Double
    ) -> [XiaoyaWindowEffect] {
        guard let descriptor = descriptors[appId] else { return [] }
        var effects: [XiaoyaWindowEffect] = []

        switch descriptor.role {
        case .primaryStage:
            // If another primary window is currently active, suspend or terminate it per its policy.
            if let currentId = activePrimaryAppId, currentId != appId {
                effects.append(contentsOf: transitionOutOfForeground(
                    appId: currentId,
                    reason: .switchedToOtherApp,
                    nowMs: nowMs
                ))
            }
            // Dismiss any open utility overlay when explicitly switching primary apps so focus is clean.
            if let utilityId = activeUtilityAppId {
                effects.append(contentsOf: terminateSession(appId: utilityId, reason: .switchedAwayPolicy))
            }
        case .utilityOverlay:
            // Utility overlay stacks cleanly on top of the active primary window without closing it!
            // If another utility overlay is open, replace it.
            if let currentUtility = activeUtilityAppId, currentUtility != appId {
                effects.append(contentsOf: terminateSession(appId: currentUtility, reason: .switchedAwayPolicy))
            }
        }

        // Arbitrate hardware/media conflicts against any remaining active/backgrounded sessions.
        if !descriptor.resourceClaims.isEmpty {
            effects.append(contentsOf: arbitrateResources(
                requestingAppId: appId,
                claims: descriptor.resourceClaims
            ))
        }

        // Activate existing session (restored or re-routed) or create a fresh session.
        if var existing = sessions[appId] {
            let wasBackgrounded: Bool
            if case .backgrounded = existing.phase {
                wasBackgrounded = true
            } else {
                wasBackgrounded = false
            }
            existing.phase = .active
            existing.lastActiveMs = nowMs
            existing.activeResourceClaims = descriptor.resourceClaims
            if let route { existing.routePayload = route }
            sessions[appId] = existing
            assignActiveSlot(appId: appId, role: descriptor.role)
            effects.append(.activate(appId: appId, route: route, restoredFromBackground: wasBackgrounded))
        } else {
            let newSession = XiaoyaWindowSession(
                appId: appId,
                role: descriptor.role,
                phase: .active,
                isFullscreen: descriptor.geometry.prefersFullscreenInitially,
                routePayload: route,
                activeResourceClaims: descriptor.resourceClaims,
                lastActiveMs: nowMs
            )
            sessions[appId] = newSession
            assignActiveSlot(appId: appId, role: descriptor.role)
            effects.append(.activate(appId: appId, route: route, restoredFromBackground: false))
        }

        effects.append(ttlScheduleEffect())
        return effects
    }

    /// Minimizes the given active window to Dock (backgrounded with TTL if supported by policy).
    public mutating func minimize(appId: String, nowMs: Double) -> [XiaoyaWindowEffect] {
        guard let descriptor = descriptors[appId],
              let session = sessions[appId],
              session.phase == .active else {
            return []
        }
        guard descriptor.geometry.allowsMinimize,
              descriptor.backgroundPolicy.supportsBackgroundRetention else {
            // Non-minimizable / terminateImmediately windows should not be forced into bogus background state.
            return []
        }
        var effects = transitionOutOfForeground(
            appId: appId,
            reason: .userMinimized,
            nowMs: nowMs
        )
        effects.append(ttlScheduleEffect())
        return effects
    }

    /// Closes a window completely and releases all its resources.
    public mutating func close(appId: String) -> [XiaoyaWindowEffect] {
        guard sessions[appId] != nil else { return [] }
        var effects = terminateSession(appId: appId, reason: .userClosed)
        effects.append(ttlScheduleEffect())
        return effects
    }

    /// Updates fullscreen state for an active or backgrounded window.
    @discardableResult
    public mutating func setFullscreen(appId: String, isFullscreen: Bool) -> Bool {
        guard let descriptor = descriptors[appId],
              descriptor.geometry.allowsFullscreen,
              var session = sessions[appId] else {
            return false
        }
        session.isFullscreen = isFullscreen
        sessions[appId] = session
        return true
    }

    /// Updates live streaming exemption (e.g., wireless cast actively streaming in foreground or background).
    public mutating func setStreamingActive(
        appId: String,
        isStreaming: Bool,
        nowMs: Double
    ) -> [XiaoyaWindowEffect] {
        if isStreaming {
            streamingAppIds.insert(appId)
        } else {
            streamingAppIds.remove(appId)
        }
        guard let descriptor = descriptors[appId],
              case let .keepAliveWhileStreaming(idleTTLSeconds) = descriptor.backgroundPolicy,
              var session = sessions[appId],
              case let .backgrounded(reason, sinceMs, _, _) = session.phase else {
            return []
        }
        let nextDeadline: Double? = isStreaming ? nil : (nowMs + idleTTLSeconds * 1000.0)
        session.phase = .backgrounded(
            reason: reason,
            sinceMs: sinceMs,
            ttlDeadlineMs: nextDeadline,
            isStreamingExempt: isStreaming
        )
        sessions[appId] = session
        return [ttlScheduleEffect()]
    }

    /// Sweeps and terminates any backgrounded windows whose idle TTL has expired.
    public mutating func sweepExpiredBackgroundSessions(nowMs: Double) -> [XiaoyaWindowEffect] {
        let expiredIds = sessions.values.compactMap { session -> String? in
            guard case let .backgrounded(_, _, deadlineMs, isStreamingExempt) = session.phase,
                  !isStreamingExempt,
                  let deadlineMs,
                  nowMs >= deadlineMs else {
                return nil
            }
            return session.appId
        }.sorted()

        guard !expiredIds.isEmpty else {
            return [ttlScheduleEffect()]
        }
        var effects: [XiaoyaWindowEffect] = []
        for id in expiredIds {
            effects.append(contentsOf: terminateSession(appId: id, reason: .idleTTLExpired))
        }
        effects.append(ttlScheduleEffect())
        return effects
    }

    /// Handles OS-level system events (screen lock, immersive focus mode, exit learning mode, memory pressure).
    public mutating func handleSystemEvent(
        _ event: XiaoyaSystemSuspensionEvent,
        nowMs: Double
    ) -> [XiaoyaWindowEffect] {
        var effects: [XiaoyaWindowEffect] = []

        switch event {
        case .memoryPressure:
            let evictableIds = sessions.values.compactMap { session -> String? in
                guard case let .backgrounded(_, _, _, isStreamingExempt) = session.phase,
                      !isStreamingExempt else {
                    return nil
                }
                return session.appId
            }.sorted()
            for id in evictableIds {
                effects.append(contentsOf: terminateSession(appId: id, reason: .memoryPressure))
            }

        case .immersiveFocusEntered:
            if let primaryId = activePrimaryAppId {
                effects.append(contentsOf: transitionOutOfForeground(
                    appId: primaryId,
                    reason: .systemSuspended,
                    nowMs: nowMs
                ))
            }
            if let utilityId = activeUtilityAppId {
                effects.append(contentsOf: terminateSession(appId: utilityId, reason: .systemEvent))
            }

        case .screenLocked:
            if let utilityId = activeUtilityAppId {
                effects.append(contentsOf: terminateSession(appId: utilityId, reason: .systemEvent))
            }
            if let primaryId = activePrimaryAppId {
                effects.append(contentsOf: transitionOutOfForeground(
                    appId: primaryId,
                    reason: .systemSuspended,
                    nowMs: nowMs
                ))
            }
            // Force release all hardware claims across remaining background sessions.
            for id in sessions.keys.sorted() {
                if var s = sessions[id], !s.activeResourceClaims.isEmpty {
                    let claimed = s.activeResourceClaims
                    s.activeResourceClaims = []
                    sessions[id] = s
                    effects.append(.releaseResources(appId: id, resources: claimed))
                }
            }

        case .learningModeExited:
            for id in sessions.keys.sorted() {
                effects.append(contentsOf: terminateSession(appId: id, reason: .systemEvent))
            }
        }

        effects.append(ttlScheduleEffect())
        return effects
    }

    // MARK: - Internal Helpers

    private mutating func assignActiveSlot(appId: String, role: XiaoyaWindowRole) {
        switch role {
        case .primaryStage:
            activePrimaryAppId = appId
        case .utilityOverlay:
            activeUtilityAppId = appId
        }
    }

    private mutating func transitionOutOfForeground(
        appId: String,
        reason: XiaoyaBackgroundReason,
        nowMs: Double
    ) -> [XiaoyaWindowEffect] {
        guard let descriptor = descriptors[appId], var session = sessions[appId] else { return [] }
        if activePrimaryAppId == appId { activePrimaryAppId = nil }
        if activeUtilityAppId == appId { activeUtilityAppId = nil }

        switch descriptor.backgroundPolicy {
        case .terminateImmediately:
            return terminateSession(appId: appId, reason: reason == .switchedToOtherApp ? .switchedAwayPolicy : .systemEvent)

        case let .suspendWithTTL(seconds):
            let deadline = nowMs + max(0, seconds) * 1000.0
            let released = session.activeResourceClaims
            session.activeResourceClaims = []
            session.phase = .backgrounded(
                reason: reason,
                sinceMs: nowMs,
                ttlDeadlineMs: deadline,
                isStreamingExempt: false
            )
            sessions[appId] = session
            var effects: [XiaoyaWindowEffect] = []
            if !released.isEmpty {
                effects.append(.releaseResources(appId: appId, resources: released))
            }
            effects.append(.enterBackground(appId: appId, reason: reason))
            return effects

        case let .keepAliveWhileStreaming(idleTTLSeconds):
            // Honor already-active streaming state immediately when transitioning to background.
            let isStreaming = streamingAppIds.contains(appId)
            let deadline: Double? = isStreaming ? nil : (nowMs + max(0, idleTTLSeconds) * 1000.0)
            session.phase = .backgrounded(
                reason: reason,
                sinceMs: nowMs,
                ttlDeadlineMs: deadline,
                isStreamingExempt: isStreaming
            )
            sessions[appId] = session
            return [.enterBackground(appId: appId, reason: reason)]
        }
    }

    private mutating func arbitrateResources(
        requestingAppId: String,
        claims: XiaoyaResourceClaims
    ) -> [XiaoyaWindowEffect] {
        var effects: [XiaoyaWindowEffect] = []
        for id in sessions.keys.sorted() where id != requestingAppId {
            guard var other = sessions[id] else { continue }
            let overlap = other.activeResourceClaims.intersection(claims)
            guard !overlap.isEmpty else { continue }
            other.activeResourceClaims.subtract(overlap)
            sessions[id] = other
            effects.append(.releaseResources(appId: id, resources: overlap))
        }
        return effects
    }

    private mutating func terminateSession(
        appId: String,
        reason: XiaoyaTerminationReason
    ) -> [XiaoyaWindowEffect] {
        streamingAppIds.remove(appId)
        guard let removed = sessions.removeValue(forKey: appId) else { return [] }
        if activePrimaryAppId == appId { activePrimaryAppId = nil }
        if activeUtilityAppId == appId { activeUtilityAppId = nil }
        var effects: [XiaoyaWindowEffect] = []
        if !removed.activeResourceClaims.isEmpty {
            effects.append(.releaseResources(appId: appId, resources: removed.activeResourceClaims))
        }
        effects.append(.terminate(appId: appId, reason: reason))
        return effects
    }

    private func ttlScheduleEffect() -> XiaoyaWindowEffect {
        let earliest = sessions.values.compactMap { session -> Double? in
            guard case let .backgrounded(_, _, deadlineMs, isStreamingExempt) = session.phase,
                  !isStreamingExempt else {
                return nil
            }
            return deadlineMs
        }.min()
        if let earliest {
            return .scheduleTTLCheck(deadlineMs: earliest)
        }
        return .cancelTTLCheck
    }
}
