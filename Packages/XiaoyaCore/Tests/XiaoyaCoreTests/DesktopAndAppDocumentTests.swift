import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Desktop Layout, App Private Documents & Bridge v2")
struct DesktopAndAppDocumentTests {
    private func makeDualAppFixture() async -> (
        coordinator: AppSessionCoordinator,
        router: BridgeRouter,
        desktopStore: InMemoryDesktopStore,
        documentStore: InMemoryAppDocumentStore,
        clock: MutableTestClock,
        homeEpoch: UInt64,
        delegate: StubBridgeDelegate
    ) {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let progressStore = InMemoryProgressStore(clock: clock)
        let desktopStore = InMemoryDesktopStore()
        let documentStore = InMemoryAppDocumentStore(clock: clock)

        var registry = AppRegistry()
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "focus-sample": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW, .appSummaryPublish]
            ),
            "pdf-sample": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW, .appSummaryPublish]
            ),
            "storage-only": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW]
            )
        ]))

        let manifests = [
            LearningAppManifest(
                id: "focus-sample",
                name: "专注计时",
                version: "1.0.0",
                type: .web,
                category: .core,
                icon: "icon.svg",
                entry: .bundled(path: "index.html"),
                capabilities: [.appStorageRW, .appSummaryPublish],
                offline: .bundled
            ),
            LearningAppManifest(
                id: "pdf-sample",
                name: "电子课本",
                version: "1.0.0",
                type: .web,
                category: .textbook,
                icon: "icon.svg",
                entry: .bundled(path: "index.html"),
                capabilities: [.appStorageRW, .appSummaryPublish],
                offline: .bundled
            ),
            LearningAppManifest(
                id: "storage-only",
                name: "仅存储工具",
                version: "1.0.0",
                type: .web,
                category: .training,
                icon: "icon.svg",
                entry: .bundled(path: "index.html"),
                capabilities: [.appStorageRW, .appSummaryPublish],
                offline: .bundled
            )
        ]
        for manifest in manifests {
            _ = registry.register(manifest: manifest, policyEngine: policy)
        }

        let delegate = StubBridgeDelegate(
            store: progressStore,
            desktopStore: desktopStore,
            documentStore: documentStore
        )
        let router = BridgeRouter(
            coordinator: coordinator,
            registry: registry,
            delegate: delegate,
            clock: clock
        )

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else {
            fatalError("Expected loadHomeWebView")
        }
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch,
            payloadByteCount: 64
        )
        _ = await router.route(request: .init(requestId: "home-ready", method: "launcher.ready"), context: homeCtx)
        return (coordinator, router, desktopStore, documentStore, clock, homeEpoch, delegate)
    }

    private func openApp(
        _ appId: String,
        router: BridgeRouter,
        homeEpoch: UInt64
    ) async throws -> BridgeCallContext {
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch,
            payloadByteCount: 64
        )
        let opened = await router.route(
            request: .init(requestId: "open-\(appId)", method: "launcher.openApp", params: ["appId": .string(appId)]),
            context: homeCtx
        )
        try #require(opened.reply.ok)
        guard case let .mountAppWebView(session, _) = opened.effects.first else {
            throw DesktopLayoutValidationError.invalidWidgetId("missing-session")
        }
        let appCtx = BridgeCallContext(
            containerKind: .controlledApp,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.appScheme,
            originHost: appId,
            epoch: session.epoch,
            payloadByteCount: 128
        )
        let ready = await router.route(
            request: .init(requestId: "ready-\(appId)", method: "app.ready", params: ["sdkVersion": .string("2.0.0")]),
            context: appCtx
        )
        try #require(ready.reply.ok)
        return appCtx
    }

    @Test("Bridge v2 rejects legacy v1 protocol version")
    func rejectsBridgeV1() async {
        let f = await makeDualAppFixture()
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )
        let legacy = await f.router.route(
            request: BridgeRequest(v: 1, requestId: "v1-call", method: "launcher.getStatus"),
            context: homeCtx
        )
        #expect(legacy.reply.error?.code == .unsupportedVersion)
    }

    @Test("Desktop layout validator enforces grid bounds, allowed sizes, overlap, and forward-compat widgets")
    func desktopLayoutValidationRules() throws {
        let validDefault = DesktopCatalog.defaultLayout(enabledAppIds: ["focus-sample", "pdf-sample"])
        try DesktopLayoutValidator.validate(validDefault)

        let focusDefault = DesktopCatalog.defaultLayout(enabledAppIds: ["focus-timer", "demo-reader"])
        try DesktopLayoutValidator.validate(focusDefault)
        #expect(focusDefault.widgets.map(\.type) == ["clock", "timer"])

        // Overlapping widgets rejected
        let overlapping = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "w1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "w2", type: "app-summary", col: 3, row: 1, colSpan: 4, rowSpan: 2, settings: ["appId": .string("focus-sample")])
        ])
        #expect(throws: DesktopLayoutValidationError.overlappingWidgets("w1", "w2")) {
            try DesktopLayoutValidator.validate(overlapping)
        }

        // Unsupported widget size (below min or above max) rejected
        let badSize = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "w1", type: "clock", col: 0, row: 0, colSpan: 1, rowSpan: 2)
        ])
        #expect(throws: DesktopLayoutValidationError.unsupportedWidgetSize(type: "clock", colSpan: 1, rowSpan: 2)) {
            try DesktopLayoutValidator.validate(badSize)
        }

        // Intermediate free-resize size within [min..max] allowed
        let freeResized = DesktopLayout(
            wallpaperBackdrop: WallpaperBackdrop(scrimOpacity: 0.25, blurRadius: 8),
            widgets: [
                DesktopWidgetInstance(
                    id: "w1",
                    type: "clock",
                    col: 0,
                    row: 0,
                    colSpan: 5,
                    rowSpan: 3,
                    settings: ["surface": .string("clear")]
                )
            ]
        )
        try DesktopLayoutValidator.validate(freeResized)

        // Duplicate singleton widget rejected
        let dupClock = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "c1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "c2", type: "clock", col: 4, row: 0, colSpan: 4, rowSpan: 2)
        ])
        #expect(throws: DesktopLayoutValidationError.duplicateSingletonWidget("clock")) {
            try DesktopLayoutValidator.validate(dupClock)
        }

        // Unknown future widget preserved as long as grid bounds are valid
        let futureWidget = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "c1", type: "clock", col: 0, row: 0, colSpan: 4, rowSpan: 2),
            DesktopWidgetInstance(id: "f1", type: "future-weather", col: 4, row: 0, colSpan: 4, rowSpan: 2)
        ])
        try DesktopLayoutValidator.validate(futureWidget)
    }

    @Test("Focus and PDF apps save isolated private documents and shared summary card schema")
    func dualAppIsolationAndSummaries() async throws {
        let f = await makeDualAppFixture()

        // 1. Focus app saves private timer doc + countdown clockAnchor summary
        let focusCtx = try await openApp("focus-sample", router: f.router, homeEpoch: f.homeEpoch)
        let targetMs = Int64(f.clock.now().addingTimeInterval(600).timeIntervalSince1970 * 1000)
        let focusSave = await f.router.route(
            request: .init(
                requestId: "focus-save",
                method: "app.saveDocument",
                params: [
                    "document": .object([
                        "mode": .string("focus"),
                        "goal": .string("数学口算"),
                        "plannedMinutes": .number(10)
                    ]),
                    "expectedRevision": .number(0),
                    "summary": .object([
                        "title": .string("数学口算"),
                        "subtitle": .string("专注中 · 目标 10 分钟"),
                        "badge": .string("进行中"),
                        "tone": .string("accent"),
                        "clockAnchor": .object([
                            "mode": .string("countdown"),
                            "targetEpochMs": .number(Double(targetMs)),
                            "label": .string("剩余")
                        ])
                    ])
                ]
            ),
            context: focusCtx
        )
        #expect(focusSave.reply.ok == true)
        #expect(focusSave.reply.result?.objectValue?["savedRevision"]?.intValue == 1)

        // Conflict when saving with stale expectedRevision
        let focusConflict = await f.router.route(
            request: .init(
                requestId: "focus-conflict",
                method: "app.saveDocument",
                params: [
                    "document": .object(["mode": .string("paused")]),
                    "expectedRevision": .number(0)
                ]
            ),
            context: focusCtx
        )
        #expect(focusConflict.reply.error?.code == .conflict)

        // Return home -> grace window allows one final atomic save+summary update, then rejects stale session
        f.clock.advance(by: 1.1)
        _ = await f.coordinator.handle(.returnHomeRequested)
        let graceSave = await f.router.route(
            request: .init(
                requestId: "focus-grace",
                method: "app.saveDocument",
                params: [
                    "document": .object(["mode": .string("paused"), "goal": .string("数学口算")]),
                    "expectedRevision": .number(1),
                    "summary": .object([
                        "title": .string("数学口算"),
                        "subtitle": .string("已暂停"),
                        "badge": .string("暂停"),
                        "tone": .string("warning")
                    ])
                ]
            ),
            context: focusCtx
        )
        #expect(graceSave.reply.ok == true)
        #expect(graceSave.reply.result?.objectValue?["savedRevision"]?.intValue == 2)

        let secondGraceSave = await f.router.route(
            request: .init(
                requestId: "focus-stale",
                method: "app.saveDocument",
                params: ["document": .object(["mode": .string("ended")])]
            ),
            context: focusCtx
        )
        #expect(secondGraceSave.reply.error?.code == .staleSession)

        // 2. PDF app saves its own book/page doc + progress summary without touching Focus app
        let pdfCtx = try await openApp("pdf-sample", router: f.router, homeEpoch: f.homeEpoch)
        let pdfInitial = await f.router.route(
            request: .init(requestId: "pdf-get-0", method: "app.getDocument"),
            context: pdfCtx
        )
        #expect(pdfInitial.reply.ok == true)
        #expect(pdfInitial.reply.result?.objectValue?["revision"]?.intValue == 0)
        #expect(pdfInitial.reply.result?.objectValue?["document"] == .null)

        let pdfSave = await f.router.route(
            request: .init(
                requestId: "pdf-save",
                method: "app.saveDocument",
                params: [
                    "document": .object([
                        "bookId": .string("autumn-rain"),
                        "bookTitle": .string("秋天的雨"),
                        "page": .number(6),
                        "totalPages": .number(12)
                    ]),
                    "summary": .object([
                        "title": .string("《秋天的雨》"),
                        "subtitle": .string("第 6 / 12 页 · 语文三年级上册"),
                        "badge": .string("上次阅读"),
                        "tone": .string("success"),
                        "progress": .object(["current": .number(6), "total": .number(12)])
                    ])
                ]
            ),
            context: pdfCtx
        )
        #expect(pdfSave.reply.ok == true)

        // Verify both summaries coexist independently in store
        let summaries = try await f.documentStore.loadSummaries(forAppIds: ["focus-sample", "pdf-sample"])
        #expect(summaries["focus-sample"]?.badge == "暂停")
        #expect(summaries["pdf-sample"]?.progress == SummaryProgress(current: 6, total: 12))
    }

    @Test("Storage-only app cannot publish summary and home-only desktop methods reject controlled apps")
    func capabilityAndRoleBoundaries() async throws {
        let f = await makeDualAppFixture()
        let appCtx = try await openApp("storage-only", router: f.router, homeEpoch: f.homeEpoch)

        // Document save without summary succeeds
        let okSave = await f.router.route(
            request: .init(
                requestId: "doc-ok",
                method: "app.saveDocument",
                params: ["document": .object(["note": .string("ok")])]
            ),
            context: appCtx
        )
        #expect(okSave.reply.ok == true)

        // Document save with summary fails with FORBIDDEN
        let forbiddenSummary = await f.router.route(
            request: .init(
                requestId: "doc-summary-denied",
                method: "app.saveDocument",
                params: [
                    "document": .object(["note": .string("ok")]),
                    "summary": .object(["title": .string("不应允许")])
                ]
            ),
            context: appCtx
        )
        #expect(forbiddenSummary.reply.error?.code == .forbidden)

        // Controlled app cannot mutate desktop
        let desktopAttempt = await f.router.route(
            request: .init(requestId: "desktop-denied", method: "launcher.getDesktop"),
            context: appCtx
        )
        #expect(desktopAttempt.reply.error?.code == .forbidden)
    }

    @Test("BridgeRouter prunes closed session rate-limit and completion caches across repeated cycles")
    func prunesClosedSessionCaches() async throws {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let store = InMemoryProgressStore(clock: clock)
        var registry = AppRegistry()
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "demo-hello": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.learningContextRead, .learningProgressWrite, .learningTaskComplete]
            )
        ]))
        _ = registry.register(
            manifest: LearningAppManifest(
                id: "demo-hello",
                name: "热身练习",
                version: "1.0.0",
                type: .web,
                category: .training,
                icon: "icon.svg",
                entry: .bundled(path: "index.html"),
                capabilities: [.learningContextRead, .learningProgressWrite, .learningTaskComplete],
                offline: .bundled
            ),
            policyEngine: policy
        )
        let delegate = StubBridgeDelegate(store: store)
        let router = BridgeRouter(coordinator: coordinator, registry: registry, delegate: delegate, clock: clock)

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else { return }
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch,
            payloadByteCount: 64
        )
        _ = await router.route(request: .init(requestId: "r0", method: "launcher.ready"), context: homeCtx)

        for i in 0..<25 {
            clock.advance(by: 2.0)
            let opened = await router.route(
                request: .init(requestId: "open-\(i)", method: "launcher.openApp", params: ["appId": .string("demo-hello")]),
                context: homeCtx
            )
            guard case let .mountAppWebView(session, _) = opened.effects.first else {
                Issue.record("Failed to open app on cycle \(i)")
                return
            }
            let appCtx = BridgeCallContext(
                containerKind: .controlledApp,
                isMainFrame: true,
                originScheme: XiaoyaCoreInfo.appScheme,
                originHost: "demo-hello",
                epoch: session.epoch,
                payloadByteCount: 128
            )
            _ = await router.route(
                request: .init(requestId: "ready-\(i)", method: "app.ready", params: ["sdkVersion": .string("2.0.0")]),
                context: appCtx
            )
            let done = await router.route(
                request: .init(
                    requestId: "finish-\(i)",
                    method: "learning.finishTask",
                    params: ["summary": .object(["cycle": .number(Double(i))]), "durationSec": .number(15)]
                ),
                context: appCtx
            )
            #expect(done.reply.ok == true)
            _ = await coordinator.handle(.returnHomeRequested)
            let expireEffects = await coordinator.handle(.appCloseGraceExpired(epoch: session.epoch))
            #expect(expireEffects == [.pruneSessionBridgeState(epoch: session.epoch)])
            await router.pruneClosedSession(epoch: session.epoch)
        }

        // Only home session's launcher.openApp bucket should remain; zero app completion records left.
        #expect(await router.trackedCompletionCount == 0)
        #expect(await router.trackedRateBucketCount == 1)
    }

    @Test("Live desktop apps enforce max 3, policy connectOrigins intersection, and zero-reload expand/demote")
    func liveEmbeddedWidgetsAndConnectOrigins() async throws {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let progressStore = InMemoryProgressStore(clock: clock)
        let desktopStore = InMemoryDesktopStore()
        let documentStore = InMemoryAppDocumentStore(clock: clock)

        var registry = AppRegistry()
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "live-focus": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW, .appSummaryPublish],
                allowDesktopWidget: true,
                allowedConnectOrigins: ["https://hub.local:443", "wss://hub.local", "http://127.0.0.1:8787"]
            ),
            "live-reader": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW, .appSummaryPublish],
                allowDesktopWidget: true
            ),
            "no-widget-app": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.appStorageRW],
                allowDesktopWidget: false
            )
        ]))

        let focusManifest = LearningAppManifest(
            id: "live-focus",
            name: "专注",
            version: "1.0.0",
            type: .web,
            category: .core,
            icon: "icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.appStorageRW, .appSummaryPublish],
            offline: .bundled,
            desktopWidget: DesktopWidgetSpec(enabled: true),
            connectOrigins: ["https://hub.local", "wss://hub.local", "https://evil.example.com"]
        )
        let readerManifest = LearningAppManifest(
            id: "live-reader",
            name: "阅读",
            version: "1.0.0",
            type: .web,
            category: .textbook,
            icon: "icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.appStorageRW, .appSummaryPublish],
            offline: .bundled,
            desktopWidget: DesktopWidgetSpec(enabled: true)
        )
        let deniedWidgetManifest = LearningAppManifest(
            id: "no-widget-app",
            name: "禁用桌面挂载",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.appStorageRW],
            offline: .bundled,
            desktopWidget: DesktopWidgetSpec(enabled: true)
        )

        let reg1 = registry.register(manifest: focusManifest, policyEngine: policy)
        let reg2 = registry.register(manifest: readerManifest, policyEngine: policy)
        let reg3 = registry.register(manifest: deniedWidgetManifest, policyEngine: policy)
        #expect(reg1)
        #expect(reg2)
        #expect(reg3)

        // Policy intersection strips unapproved connect origin and blocks allowDesktopWidget == false
        let regFocus = try #require(registry.app(id: "live-focus"))
        #expect(regFocus.supportsDesktopWidget == true)
        #expect(regFocus.effectiveConnectOrigins == ["https://hub.local", "wss://hub.local"])
        #expect(registry.app(id: "no-widget-app")?.supportsDesktopWidget == false)

        // Layout validator rejects > 3 live-app widgets
        let fourLiveApps = DesktopLayout(widgets: [
            DesktopWidgetInstance(id: "l1", type: "live-app", col: 0, row: 0, colSpan: 3, rowSpan: 3, settings: ["appId": .string("live-focus")]),
            DesktopWidgetInstance(id: "l2", type: "live-app", col: 3, row: 0, colSpan: 3, rowSpan: 3, settings: ["appId": .string("live-reader")]),
            DesktopWidgetInstance(id: "l3", type: "live-app", col: 6, row: 0, colSpan: 3, rowSpan: 3, settings: ["appId": .string("live-focus")]),
            DesktopWidgetInstance(id: "l4", type: "live-app", col: 9, row: 0, colSpan: 3, rowSpan: 3, settings: ["appId": .string("live-reader")])
        ])
        #expect(throws: DesktopLayoutValidationError.tooManyLiveApps(4)) {
            try DesktopLayoutValidator.validate(fourLiveApps)
        }
        let repeated = DesktopLayout(widgets: Array(fourLiveApps.widgets.prefix(3)))
        #expect(throws: DesktopLayoutValidationError.duplicateLiveApp("live-focus")) {
            try DesktopLayoutValidator.validate(repeated)
        }
        let recovered = repeated.removingDuplicateLiveApps()
        #expect(recovered.widgets.map(\.id) == ["l1", "l2"])
        try DesktopLayoutValidator.validate(recovered)

        // Mount 2 concurrent embedded live widgets on desktop via launcher.syncLiveWidgets
        let delegate = StubBridgeDelegate(store: progressStore, desktopStore: desktopStore, documentStore: documentStore)
        let router = BridgeRouter(coordinator: coordinator, registry: registry, delegate: delegate, clock: clock)
        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else { return }
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch, payloadByteCount: 256
        )
        _ = await router.route(request: .init(requestId: "hr", method: "launcher.ready"), context: homeCtx)

        let sync = await router.route(
            request: .init(
                requestId: "sync-1",
                method: "launcher.syncLiveWidgets",
                params: [
                    "visible": .bool(true),
                    "slots": .array([
                        .object(["widgetId": .string("w-focus"), "appId": .string("live-focus"), "x": .number(10), "y": .number(50), "width": .number(400), "height": .number(360), "cornerRadius": .number(22)]),
                        .object(["widgetId": .string("w-copy"), "appId": .string("live-focus"), "x": .number(10), "y": .number(450), "width": .number(400), "height": .number(360)]),
                        .object(["widgetId": .string("w-reader"), "appId": .string("live-reader"), "x": .number(430), "y": .number(50), "width": .number(400), "height": .number(360), "cornerRadius": .number(22)]),
                        .object(["widgetId": .string("w-denied"), "appId": .string("no-widget-app"), "x": .number(850), "y": .number(50), "width": .number(300), "height": .number(300)])
                    ])
                ]
            ),
            context: homeCtx
        )
        #expect(sync.reply.ok == true)
        #expect(await coordinator.activeEmbeddedWidgetIds() == ["w-focus", "w-reader"])

        var mountedSessions: [String: ActiveAppSession] = [:]
        for effect in sync.effects {
            if case let .mountEmbeddedAppWebView(wid, session, _, _, _) = effect {
                mountedSessions[wid] = session
            }
        }
        let focusSession = try #require(mountedSessions["w-focus"])
        let readerSession = try #require(mountedSessions["w-reader"])

        // Both embedded apps can save their own private documents concurrently while home stays active
        let focusCtx = BridgeCallContext(
            containerKind: .controlledApp, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.appScheme, originHost: "live-focus",
            epoch: focusSession.epoch, payloadByteCount: 128
        )
        let readerCtx = BridgeCallContext(
            containerKind: .controlledApp, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.appScheme, originHost: "live-reader",
            epoch: readerSession.epoch, payloadByteCount: 128
        )
        #expect(await router.route(request: .init(requestId: "fr", method: "app.ready", params: ["sdkVersion": .string("2.0.0")]), context: focusCtx).reply.ok)
        #expect(await router.route(request: .init(requestId: "rr", method: "app.ready", params: ["sdkVersion": .string("2.0.0")]), context: readerCtx).reply.ok)
        #expect(await router.route(request: .init(requestId: "fs", method: "app.saveDocument", params: ["document": .object(["sec": .number(42)])]), context: focusCtx).reply.ok)
        #expect(await router.route(request: .init(requestId: "rs", method: "app.saveDocument", params: ["document": .object(["page": .number(7)])]), context: readerCtx).reply.ok)

        // Seamless expand preserves exact same session & epoch, and returnHome demotes without teardown
        let expand = await router.route(
            request: .init(requestId: "exp", method: "launcher.expandLiveWidget", params: ["widgetId": .string("w-focus")]),
            context: homeCtx
        )
        #expect(expand.reply.ok == true)
        #expect(expand.effects == [.promoteEmbeddedWidgetToFullscreen(widgetId: "w-focus", session: focusSession)])
        #expect(await coordinator.isEmbeddedWidgetExpanded("w-focus") == true)

        let demoteEffects = await coordinator.handle(.returnHomeRequested)
        #expect(demoteEffects == [
            .demoteFullscreenAppToEmbeddedWidget(widgetId: "w-focus", session: focusSession),
            .refreshHomeStatus(epoch: homeEpoch)
        ])
        #expect(await coordinator.isEmbeddedWidgetExpanded("w-focus") == false)
        // Session is STILL alive and writable after shrinking back to desktop!
        #expect(await router.route(request: .init(requestId: "fs2", method: "app.saveDocument", params: ["document": .object(["sec": .number(43)])]), context: focusCtx).reply.ok)

        func report(_ active: Bool, from context: BridgeCallContext) async -> (reply: BridgeReply, effects: [CoordinatorEffect]) {
            await router.route(
                request: .init(requestId: UUID().uuidString, method: "app.setDesktopActivity", params: ["active": .bool(active)]),
                context: context
            )
        }

        let focusFrame = EmbeddedWidgetFrame(x: 10, y: 50, width: 400, height: 360)
        let readerFrame = EmbeddedWidgetFrame(x: 430, y: 50, width: 400, height: 360)
        let focusTarget = DesktopFocusTarget(widgetId: "w-focus", frame: focusFrame)
        let readerTarget = DesktopFocusTarget(widgetId: "w-reader", frame: readerFrame)
        let started = await report(true, from: focusCtx)
        #expect(started.reply.result?.objectValue?["tracked"] == .bool(true))
        #expect(started.effects == [.updateDesktopFocus(target: focusTarget, revision: 1)])

        #expect(await coordinator.handle(.embeddedWidgetInteracted(epoch: focusSession.epoch)).isEmpty)
        #expect(await report(true, from: readerCtx).effects.isEmpty)
        #expect(await coordinator.handle(.embeddedWidgetInteracted(epoch: readerSession.epoch)) == [
            .updateDesktopFocus(target: readerTarget, revision: 2)
        ])
        #expect(await report(true, from: readerCtx).effects.isEmpty)

        let expanded = await coordinator.handle(.expandEmbeddedWidget(widgetId: "w-focus"))
        #expect(expanded.last == .updateDesktopFocus(target: nil, revision: 3))
        // The expanded window or an obscured desktop window can still update its own activity.
        #expect(await report(false, from: readerCtx).reply.ok)
        #expect(await coordinator.handle(.returnHomeRequested).last == .updateDesktopFocus(target: focusTarget, revision: 4))

        let regReader = try #require(registry.app(id: "live-reader"))
        let movedFrame = EmbeddedWidgetFrame(x: 20, y: 68, width: 385, height: 342)
        let slots = [
            EmbeddedWidgetSlotSpec(widgetId: "w-focus", app: regFocus, frame: movedFrame),
            EmbeddedWidgetSlotSpec(widgetId: "w-reader", app: regReader, frame: readerFrame)
        ]
        let movedTarget = DesktopFocusTarget(widgetId: "w-focus", frame: movedFrame)
        #expect(await coordinator.handle(.syncEmbeddedWidgets(visible: false, slots: slots)).last == .updateDesktopFocus(target: nil, revision: 5))
        #expect(await coordinator.handle(.syncEmbeddedWidgets(visible: true, slots: slots)).last == .updateDesktopFocus(target: movedTarget, revision: 6))
        #expect(await coordinator.handle(.parentUnlockRequested).last == .updateDesktopFocus(target: nil, revision: 7))
        #expect(await coordinator.handle(.parentAuthCancelledOrFailed).last == .updateDesktopFocus(target: movedTarget, revision: 8))

        #expect(await coordinator.handle(.webContentTerminated(kind: .controlledApp, epoch: focusSession.epoch)).last == .updateDesktopFocus(target: nil, revision: 9))
        #expect(await report(true, from: focusCtx).reply.error?.code == .staleSession)
        #expect(await report(true, from: readerCtx).effects == [.updateDesktopFocus(target: readerTarget, revision: 10)])
        #expect(await report(false, from: readerCtx).effects == [.updateDesktopFocus(target: nil, revision: 11)])

        let standaloneApp = try #require(registry.app(id: "no-widget-app"))
        let standaloneEffects = await coordinator.handle(.openAppRequested(app: standaloneApp, taskId: nil))
        guard case let .mountAppWebView(standalone, _) = try #require(standaloneEffects.first) else {
            Issue.record("Expected standalone app")
            return
        }
        let standaloneCtx = BridgeCallContext(
            containerKind: .controlledApp, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.appScheme, originHost: standalone.appId,
            epoch: standalone.epoch, payloadByteCount: 128
        )
        let standaloneReport = await report(true, from: standaloneCtx)
        #expect(standaloneReport.reply.result?.objectValue?["tracked"] == .bool(false))
        #expect(standaloneReport.effects.isEmpty)
    }
}
