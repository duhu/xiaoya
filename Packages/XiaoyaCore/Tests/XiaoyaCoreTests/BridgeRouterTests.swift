import Foundation
import Testing
@testable import XiaoyaCore

actor StubBridgeDelegate: BridgeServiceDelegate {
    let store: InMemoryProgressStore
    init(store: InMemoryProgressStore) {
        self.store = store
    }

    func launcherStatusPayload() async -> JSONValue {
        .object(["online": .bool(true), "pendingSyncCount": .number(Double(await store.pendingOutboxCount()))])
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
        "evt-\(session.appId)-\(durationSec)"
    }
}

@Suite("BridgeRouter Security & Capabilities")
struct BridgeRouterTests {
    private func makeFixture() async -> (
        coordinator: AppSessionCoordinator,
        router: BridgeRouter,
        store: InMemoryProgressStore,
        clock: MutableTestClock,
        homeEpoch: UInt64
    ) {
        let clock = MutableTestClock()
        let coordinator = AppSessionCoordinator(clock: clock)
        let store = InMemoryProgressStore(clock: clock)
        var registry = AppRegistry()
        let policy = PolicyEngine(policy: LauncherPolicy(apps: [
            "demo-hello": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.learningContextRead, .learningProgressWrite] // note: no finishTask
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
            capabilities: [.learningContextRead, .learningProgressWrite, .learningTaskComplete],
            offline: .bundled
        )
        _ = registry.register(manifest: manifest, policyEngine: policy)

        let router = BridgeRouter(
            coordinator: coordinator,
            registry: registry,
            delegate: StubBridgeDelegate(store: store),
            clock: clock
        )

        let boot = await coordinator.handle(.appDidFinishLaunching)
        guard case let .loadHomeWebView(homeEpoch, _) = boot[1] else {
            fatalError("Expected loadHomeWebView")
        }
        return (coordinator, router, store, clock, homeEpoch)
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
}
