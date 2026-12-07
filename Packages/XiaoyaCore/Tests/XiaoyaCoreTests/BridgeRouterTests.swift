import Foundation
import Testing
@testable import XiaoyaCore

actor StubBridgeDelegate: BridgeServiceDelegate {
    let store: InMemoryProgressStore
    let desktopStore: InMemoryDesktopStore
    let documentStore: InMemoryAppDocumentStore
    var pickedWallpaper: PickedWallpaperAsset?
    private(set) var completionCount = 0
    private(set) var openedNativeShortcuts: [UUID] = []
    private(set) var nativeDockCommands: [NativeDockCommand] = []
    var nativeDockError: Error?

    func setNativeDockError(_ error: Error?) {
        nativeDockError = error
    }

    init(
        store: InMemoryProgressStore,
        desktopStore: InMemoryDesktopStore = InMemoryDesktopStore(),
        documentStore: InMemoryAppDocumentStore = InMemoryAppDocumentStore()
    ) {
        self.store = store
        self.desktopStore = desktopStore
        self.documentStore = documentStore
    }

    func launcherStatusPayload() async -> JSONValue {
        .object([
            "online": .bool(true),
            "pendingSyncCount": .number(Double(await store.pendingOutboxCount())),
            "appSummaries": .object([:]),
            "diagnostics": .array([])
        ])
    }

    func desktopPayload() async -> JSONValue {
        let loaded = await desktopStore.loadDesktop(enabledAppIds: ["demo-hello"])
        return .object([
            "layout": loaded.layout.jsonValue,
            "presets": .array(DesktopCatalog.presets.map(\.jsonValue)),
            "widgetCatalog": .array(DesktopCatalog.widgets.map(\.jsonValue)),
            "recoveredFromCorruption": .bool(loaded.recoveredFromCorruption)
        ])
    }

    func saveDesktop(layout: DesktopLayout) async throws -> DesktopLayout {
        try await desktopStore.saveDesktop(layout)
    }

    func pickWallpaper() async throws -> PickedWallpaperAsset? {
        pickedWallpaper
    }

    func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
        nativeDockCommands.append(command)
        if let nativeDockError { throw nativeDockError }
        if case .open(let id) = command { openedNativeShortcuts.append(id) }
        return .object(["available": .bool(true)])
    }

    func discardStagedWallpapers(assetIds: [String]?) async -> Int {
        await desktopStore.discardStagedWallpapers(assetIds: assetIds)
    }

    func toggleTask(taskId: String, completed: Bool) async throws -> String {
        completed ? "completed" : "pending"
    }

    func learningContextPayload(for session: ActiveAppSession) async -> JSONValue {
        .object(["appId": .string(session.appId), "lastRevision": .number(0)])
    }

    func saveProgress(
        for session: ActiveAppSession,
        checkpoint: [String: JSONValue],
        clientRevision: Int
    ) async throws -> (savedRevision: Int, synced: Bool) {
        let saved = await store.saveProgressAtomically(
            appId: session.appId,
            taskId: session.taskId,
            appVersion: session.appVersion,
            checkpoint: checkpoint
        )
        return (saved.checkpoint.localRevision, false)
    }

    func finishTask(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> String {
        completionCount += 1
        await Task.yield()
        return "evt-\(session.appId)-\(durationSec)"
    }

    func appDocumentPayload(for session: ActiveAppSession) async throws -> JSONValue {
        let snap = try await documentStore.loadDocumentAndSummary(appId: session.appId)
        return .object([
            "appId": .string(session.appId),
            "revision": .number(Double(snap.document?.revision ?? 0)),
            "document": snap.document.map { .object($0.document) } ?? .null,
            "summary": snap.summary?.jsonValue ?? .null,
            "updatedAtMs": snap.document.map { .number(Double($0.updatedAtMs)) } ?? .null
        ])
    }

    func saveAppDocument(
        for session: ActiveAppSession,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult {
        try await documentStore.saveDocumentAtomically(
            appId: session.appId,
            document: document,
            expectedRevision: expectedRevision,
            summaryUpdate: summaryUpdate
        )
    }

    func publishAppSummary(
        for session: ActiveAppSession,
        summary: AppSummaryInput?
    ) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64) {
        try await documentStore.publishSummary(appId: session.appId, summary: summary)
    }
}

@Suite("BridgeRouter Security & Capabilities")
struct BridgeRouterTests {
    private func makeFixture(allowCompletion: Bool = false, allowGrowth: Bool = false) async -> (
        coordinator: AppSessionCoordinator,
        router: BridgeRouter,
        store: InMemoryProgressStore,
        clock: MutableTestClock,
        homeEpoch: UInt64,
        delegate: StubBridgeDelegate
    ) {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let store = InMemoryProgressStore(clock: clock)
        var registry = AppRegistry()
        var capabilities: Set<Capability> = [.learningContextRead, .learningProgressWrite]
        if allowCompletion { capabilities.insert(.learningTaskComplete) }
        if allowGrowth { capabilities.insert(.growthEmit) }
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "demo-hello": AppPolicyRule(
                enabled: true,
                allowedCapabilities: capabilities
            )
        ]))
        let manifest = LearningAppManifest(
            id: "demo-hello",
            name: "演示工具",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.learningContextRead, .learningProgressWrite, .learningTaskComplete, .growthEmit],
            offline: .bundled
        )
        _ = registry.register(manifest: manifest, policyEngine: policy)

        let delegate = StubBridgeDelegate(store: store)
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
        return (coordinator, router, store, clock, homeEpoch, delegate)
    }

    private func openTool(router: BridgeRouter, homeEpoch: UInt64) async throws -> BridgeCallContext {
        let home = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch, payloadByteCount: 64
        )
        _ = await router.route(request: .init(requestId: "ready", method: "launcher.ready"), context: home)
        let opened = await router.route(
            request: .init(requestId: "open", method: "launcher.openApp", params: ["appId": .string("demo-hello")]),
            context: home
        )
        guard case let .mountAppWebView(session, _) = opened.effects.first else {
            throw TestFixtureError.toolDidNotOpen
        }
        let app = BridgeCallContext(
            containerKind: .controlledApp, isMainFrame: true, originScheme: XiaoyaCoreInfo.appScheme,
            originHost: session.appId, epoch: session.epoch, payloadByteCount: 64
        )
        let ready = await router.route(
            request: .init(requestId: "app-ready", method: "app.ready", params: ["sdkVersion": .string("1.0.0")]),
            context: app
        )
        try #require(ready.reply.ok)
        return app
    }

    private enum TestFixtureError: Error {
        case toolDidNotOpen
    }

    @Test("Only the active launcher home can open a saved native Dock shortcut")
    func nativeDockBridgeRequiresHomeAndShortcutID() async throws {
        let fixture = await makeFixture()
        let home = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: fixture.homeEpoch, payloadByteCount: 64
        )
        let id = UUID()
        let open = BridgeRequest(requestId: "native", method: "launcher.nativeDock",
                                 params: ["action": .string("open"), "id": .string(id.uuidString)])
        _ = await fixture.router.route(request: .init(requestId: "ready", method: "launcher.ready"), context: home)
        let invalid = await fixture.router.route(
            request: .init(requestId: "invalid-native", method: "launcher.nativeDock",
                           params: ["action": .string("open"), "id": .string("file:///Applications/App.app")]), context: home
        )
        #expect(invalid.reply.error?.code == .badRequest)
        let accepted = await fixture.router.route(request: open, context: home)
        #expect(accepted.reply.ok)

        let controlledApp = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        let rejected = await fixture.router.route(request: open, context: controlledApp)
        #expect(!rejected.reply.ok)
        #expect(await fixture.delegate.openedNativeShortcuts == [id])
    }

    @Test("launcher.nativeDock validates all actions and maps delegate errors")
    func nativeDockBridgeValidatesActionsAndMapsErrors() async throws {
        let fixture = await makeFixture()
        let home = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: fixture.homeEpoch, payloadByteCount: 64
        )
        _ = await fixture.router.route(request: .init(requestId: "ready", method: "launcher.ready"), context: home)

        let removeId = UUID()
        let unknown = await fixture.router.route(
            request: .init(requestId: "nd-unknown", method: "launcher.nativeDock", params: ["action": .string("launch")]),
            context: home
        )
        #expect(unknown.reply.error?.code == .badRequest)

        let badRemove = await fixture.router.route(
            request: .init(requestId: "nd-bad-rm", method: "launcher.nativeDock", params: ["action": .string("remove"), "id": .string("not-a-uuid")]),
            context: home
        )
        #expect(badRemove.reply.error?.code == .badRequest)

        let list = await fixture.router.route(
            request: .init(requestId: "nd-list", method: "launcher.nativeDock", params: ["action": .string("list")]),
            context: home
        )
        let add = await fixture.router.route(
            request: .init(requestId: "nd-add", method: "launcher.nativeDock", params: ["action": .string("add")]),
            context: home
        )
        let remove = await fixture.router.route(
            request: .init(requestId: "nd-rm", method: "launcher.nativeDock", params: ["action": .string("remove"), "id": .string(removeId.uuidString)]),
            context: home
        )
        let track = await fixture.router.route(
            request: .init(requestId: "nd-track", method: "launcher.nativeDock", params: ["action": .string("enableWindowTracking")]),
            context: home
        )
        #expect(list.reply.ok && add.reply.ok && remove.reply.ok && track.reply.ok)
        #expect(await fixture.delegate.nativeDockCommands == [.list, .add, .remove(removeId), .enableWindowTracking])

        fixture.clock.advance(by: 1.5)
        await fixture.delegate.setNativeDockError(DesktopPreferenceError.editingDisabled)
        let forbidden = await fixture.router.route(
            request: .init(requestId: "nd-forbid", method: "launcher.nativeDock", params: ["action": .string("add")]),
            context: home
        )
        #expect(forbidden.reply.error?.code == .forbidden)

        await fixture.delegate.setNativeDockError(TestFixtureError.toolDidNotOpen)
        let unavailable = await fixture.router.route(
            request: .init(requestId: "nd-unavail", method: "launcher.nativeDock", params: ["action": .string("list")]),
            context: home
        )
        #expect(unavailable.reply.error?.code == .unavailable)
    }

    @Test("Returning from the parent console refreshes the active home session")
    func refreshHomeAfterParentConsole() async {
        let fixture = await makeFixture()
        let context = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: fixture.homeEpoch, payloadByteCount: 64
        )
        _ = await fixture.router.route(request: .init(requestId: "ready", method: "launcher.ready"), context: context)
        _ = await fixture.coordinator.handle(.parentUnlockRequested)
        let now = fixture.clock.now()
        let grant = ParentAuthGrant(issuedAt: now, expiresAt: now.addingTimeInterval(300), guiSessionId: 101)
        _ = await fixture.coordinator.handle(.parentAuthSucceeded(grant: grant))

        let whileParent = await fixture.router.route(
            request: .init(requestId: "while-parent", method: "launcher.getStatus"), context: context
        )
        #expect(whileParent.reply.error?.code == .staleSession)

        let resumed = await fixture.coordinator.handle(.parentResumeLearningRequested)
        #expect(resumed == [.dismissParentUI, .refreshHomeStatus(epoch: fixture.homeEpoch)])
        let afterParent = await fixture.router.route(
            request: .init(requestId: "after-parent", method: "launcher.getStatus"), context: context
        )
        #expect(afterParent.reply.ok)
    }

    @Test("Bridge rejects out-of-range progress and completion integers")
    func rejectsOutOfRangeIntegers() async throws {
        let fixture = await makeFixture(allowCompletion: true)
        let app = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        let progress = await fixture.router.route(
            request: .init(requestId: "progress", method: "learning.saveProgress",
                           params: ["checkpoint": .object(["page": .number(1)]), "clientRevision": .number(1e20)]),
            context: app
        )
        let finish = await fixture.router.route(
            request: .init(requestId: "finish", method: "learning.finishTask",
                           params: ["summary": .object([:]), "durationSec": .number(Double(Int.max))]),
            context: app
        )
        #expect(progress.reply.error?.code == .badRequest)
        #expect(finish.reply.error?.code == .badRequest)
        #expect(await fixture.store.pendingOutboxCount() == 0)
        #expect(await fixture.delegate.completionCount == 0)
    }

    @Test("Concurrent completions for the same app session share one event")
    func concurrentCompletionIsIdempotent() async throws {
        let fixture = await makeFixture(allowCompletion: true)
        let app = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        let params: [String: JSONValue] = ["summary": .object([:]), "durationSec": .number(12)]
        async let one = fixture.router.route(
            request: .init(requestId: "first", method: "learning.finishTask", params: params), context: app
        )
        async let two = fixture.router.route(
            request: .init(requestId: "second", method: "learning.finishTask", params: params), context: app
        )
        let (first, second) = await (one, two)
        #expect(first.reply.ok && second.reply.ok)
        #expect(first.reply.result == second.reply.result)
        #expect(await fixture.delegate.completionCount == 1)
    }

    @Test("Returning home allows one final write and closes the window after 200 ms")
    func closingGraceIsBounded() async throws {
        let fixture = await makeFixture()
        let app = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        let returning = await fixture.coordinator.handle(.returnHomeRequested)
        #expect(returning.contains(.retireAppWebViewAfterGrace(epoch: app.epoch, graceMilliseconds: 200)))
        let params: [String: JSONValue] = ["checkpoint": .object(["page": .number(1)]), "clientRevision": .number(0)]
        let first = await fixture.router.route(
            request: .init(requestId: "final", method: "learning.saveProgress", params: params), context: app
        )
        let repeated = await fixture.router.route(
            request: .init(requestId: "repeated", method: "learning.saveProgress", params: params), context: app
        )
        #expect(first.reply.ok)
        #expect(repeated.reply.error?.code == .staleSession)

        let nextApp = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        _ = await fixture.coordinator.handle(.returnHomeRequested)
        fixture.clock.advance(by: 0.201)
        let late = await fixture.router.route(
            request: .init(requestId: "late", method: "learning.saveProgress", params: params), context: nextApp
        )
        #expect(late.reply.error?.code == .staleSession)
    }

    @Test("Rejects third-party container, subframes, oversized payloads, and bad version")
    func securityRejections() async {
        let f = await makeFixture()

        let req = BridgeRequest(requestId: "r1", method: "launcher.ready")
        let thirdPartyCtx = BridgeCallContext(
            containerKind: .thirdPartyWeb,
            isMainFrame: true,
            originScheme: "https",
            originHost: "example.com",
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )
        let r1 = await f.router.route(request: req, context: thirdPartyCtx)
        #expect(r1.reply.error?.code == .forbidden)

        let subframeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: false,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )
        let r2 = await f.router.route(request: req, context: subframeCtx)
        #expect(r2.reply.error?.code == .forbidden)

        let hugeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: XiaoyaCoreInfo.maxBridgePayloadBytes + 1
        )
        let r3 = await f.router.route(request: req, context: hugeCtx)
        #expect(r3.reply.error?.code == .payloadTooLarge)

        let badVerReq = BridgeRequest(v: 99, requestId: "r4", method: "launcher.ready")
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )
        let r4 = await f.router.route(request: badVerReq, context: homeCtx)
        #expect(r4.reply.error?.code == .unsupportedVersion)
    }

    @Test("End-to-end home -> openApp -> saveProgress + capability & stale-session enforcement")
    func endToEndBridgeFlow() async {
        let f = await makeFixture()
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )

        // 1. launcher.ready
        let readyRes = await f.router.route(
            request: BridgeRequest(requestId: "1", method: "launcher.ready"),
            context: homeCtx
        )
        #expect(readyRes.reply.ok == true)
        #expect(readyRes.effects == [.notifySupervisorReady])

        // 2. launcher.openApp
        let openRes = await f.router.route(
            request: BridgeRequest(
                requestId: "2",
                method: "launcher.openApp",
                params: ["appId": .string("demo-hello"), "taskId": .string("hw-1")]
            ),
            context: homeCtx
        )
        #expect(openRes.reply.ok == true)
        guard case let .mountAppWebView(session, _) = openRes.effects.first else {
            Issue.record("Expected mountAppWebView")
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

        // 3. app.ready
        let appReady = await f.router.route(
            request: BridgeRequest(requestId: "3", method: "app.ready", params: ["sdkVersion": .string("1.0.0")]),
            context: appCtx
        )
        #expect(appReady.reply.ok == true)

        // 4. learning.saveProgress (granted)
        let saveRes = await f.router.route(
            request: BridgeRequest(
                requestId: "4",
                method: "learning.saveProgress",
                params: [
                    "checkpoint": .object(["step": .number(3)]),
                    "clientRevision": .number(0)
                ]
            ),
            context: appCtx
        )
        #expect(saveRes.reply.ok == true)
        #expect(await f.store.pendingOutboxCount() == 1)

        // 5. learning.finishTask (denied because policy didn't grant it)
        let finishRes = await f.router.route(
            request: BridgeRequest(
                requestId: "5",
                method: "learning.finishTask",
                params: ["summary": .object(["done": .bool(true)]), "durationSec": .number(120)]
            ),
            context: appCtx
        )
        #expect(finishRes.reply.ok == false)
        #expect(finishRes.reply.error?.code == .forbidden)

        // 6. Controlled app cannot call home methods
        let crossRole = await f.router.route(
            request: BridgeRequest(requestId: "6", method: "launcher.requestParentUnlock"),
            context: appCtx
        )
        #expect(crossRole.reply.error?.code == .forbidden)

        // 7. After returnHome, old app epoch gets STALE_SESSION
        _ = await f.coordinator.handle(.returnHomeRequested)
        let staleRes = await f.router.route(
            request: BridgeRequest(requestId: "7", method: "learning.getContext"),
            context: appCtx
        )
        #expect(staleRes.reply.error?.code == .staleSession)
    }

    @Test("Rate limiter enforces per-method window")
    func rateLimiting() async {
        let f = await makeFixture()
        let homeCtx = BridgeCallContext(
            containerKind: .launcherHome,
            isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme,
            originHost: XiaoyaCoreInfo.launcherHost,
            epoch: f.homeEpoch,
            payloadByteCount: 64
        )
        _ = await f.router.route(request: BridgeRequest(requestId: "r0", method: "launcher.ready"), context: homeCtx)

        // launcher.requestParentUnlock allows 1 req / 2s
        let first = await f.router.route(
            request: BridgeRequest(requestId: "u1", method: "launcher.requestParentUnlock"),
            context: homeCtx
        )
        #expect(first.reply.ok == true)

        let second = await f.router.route(
            request: BridgeRequest(requestId: "u2", method: "launcher.requestParentUnlock"),
            context: homeCtx
        )
        #expect(second.reply.error?.code == .rateLimited)

        // Advance clock past window -> allowed again
        f.clock.advance(by: 2.5)
        _ = await f.coordinator.handle(.parentAuthCancelledOrFailed)
        let third = await f.router.route(
            request: BridgeRequest(requestId: "u3", method: "launcher.requestParentUnlock"),
            context: homeCtx
        )
        #expect(third.reply.ok == true)
    }

    @Test("Bridge v2 forwards plugin growth only when the capability is granted", arguments: [true, false])
    func pluginGrowth(allowed: Bool) async throws {
        let fixture = await makeFixture(allowGrowth: allowed)
        let context = try await openTool(router: fixture.router, homeEpoch: fixture.homeEpoch)
        let outcome = await fixture.router.route(
            request: BridgeRequest(
                v: 2, requestId: "plugin-growth", method: "growth.emit",
                params: ["kind": .string("homework_done"), "minutes": .number(10), "energy": .number(4)]
            ),
            context: context
        )
        if allowed {
            #expect(outcome.reply.result?.objectValue?["accepted"] == .bool(true))
            #expect(outcome.effects == [.growthEvent(GrowthBridgeEvent(
                sourceAppId: "demo-hello", kind: "homework_done", minutes: 10, energy: 4
            ))])
        } else {
            #expect(outcome.reply.error?.code == .forbidden)
            #expect(outcome.effects.isEmpty)
        }
    }

    @Test("Dabing Companion Protocol: pet.emitEvent, throttling, XP clamp, pet.getState, and finishTask auto-emit")
    func petCompanionProtocol() async throws {
        let f = await makeFixture(allowCompletion: true)
        let app = try await openTool(router: f.router, homeEpoch: f.homeEpoch)

        // 1. pet.getState returns live state snapshot
        let stateRes = await f.router.route(
            request: BridgeRequest(requestId: "p-state", method: "pet.getState"),
            context: app
        )
        #expect(stateRes.reply.ok == true)
        #expect(stateRes.reply.result?.objectValue?["bondLevel"]?.intValue == 1)

        // 2. pet.emitEvent validates event type and clamps rewardXp to 0...5
        let badEvent = await f.router.route(
            request: BridgeRequest(requestId: "p-bad", method: "pet.emitEvent", params: ["event": .string("unknown.event")]),
            context: app
        )
        #expect(badEvent.reply.error?.code == .badRequest)

        let firstEmit = await f.router.route(
            request: BridgeRequest(
                requestId: "p-1",
                method: "pet.emitEvent",
                params: [
                    "event": .string("milestone.achieved"),
                    "message": .string("背完 20 个单词啦！"),
                    "rewardXp": .number(99),
                    "priority": .string("high")
                ]
            ),
            context: app
        )
        #expect(firstEmit.reply.ok == true)
        #expect(firstEmit.reply.result?.objectValue?["accepted"] == .bool(true))
        #expect(firstEmit.effects == [.petEvent(PetCompanionEvent(
            sourceAppId: "demo-hello",
            event: .milestoneAchieved,
            message: "背完 20 个单词啦！",
            rewardXp: 5,
            priority: .high
        ))])

        // 3. Immediate follow-up non-focus event within 3s is gracefully throttled
        let throttledEmit = await f.router.route(
            request: BridgeRequest(
                requestId: "p-2",
                method: "pet.emitEvent",
                params: ["event": .string("encourage")]
            ),
            context: app
        )
        #expect(throttledEmit.reply.ok == true)
        #expect(throttledEmit.reply.result?.objectValue?["accepted"] == .bool(false))
        #expect(throttledEmit.reply.result?.objectValue?["throttled"] == .bool(true))
        #expect(throttledEmit.effects.isEmpty)

        // 4. Focus lifecycle transitions bypass the 3s non-focus throttle
        let focusStart = await f.router.route(
            request: BridgeRequest(
                requestId: "p-3",
                method: "pet.emitEvent",
                params: ["event": .string("focus.started")]
            ),
            context: app
        )
        #expect(focusStart.reply.ok == true)
        #expect(focusStart.effects == [.petEvent(PetCompanionEvent(
            sourceAppId: "demo-hello",
            event: .focusStarted,
            priority: .normal
        ))])

        // 5. After 3.1s, normal events are accepted again
        f.clock.advance(by: 3.1)
        let afterCooldown = await f.router.route(
            request: BridgeRequest(
                requestId: "p-4",
                method: "pet.emitEvent",
                params: ["event": .string("break.suggested")]
            ),
            context: app
        )
        #expect(afterCooldown.reply.ok == true)
        #expect(afterCooldown.reply.result?.objectValue?["accepted"] == .bool(true))
        #expect(afterCooldown.effects.count == 1)

        // 6. learning.finishTask automatically emits a task.completed pet effect once
        let finish = await f.router.route(
            request: BridgeRequest(
                requestId: "p-finish",
                method: "learning.finishTask",
                params: ["summary": .object(["title": .string("口算 20 题")]), "durationSec": .number(180)]
            ),
            context: app
        )
        #expect(finish.reply.ok == true)
        #expect(finish.effects == [.petEvent(PetCompanionEvent(
            sourceAppId: "demo-hello",
            event: .taskCompleted,
            message: "完成「口算 20 题」啦！大饼为你鼓掌～",
            rewardXp: 4,
            priority: .high
        ))])
    }
}
