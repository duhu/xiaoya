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
}
