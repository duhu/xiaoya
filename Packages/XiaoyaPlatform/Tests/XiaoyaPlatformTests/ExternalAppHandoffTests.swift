import AppKit
import Foundation
import Testing
import WebKit
import XiaoyaCore
import XiaoyaPlatform

struct ExternalAppHandoffTests {
    @MainActor
    @Test(
        "Independent SDK packages install and run with real WebKit, SQLite and Bridge policy",
        .enabled(if: ProcessInfo.processInfo.environment["XIAOYA_EXTERNAL_APP_PACKAGES"] != nil),
        .timeLimit(.minutes(1))
    )
    func externalAppHandoff() async throws {
        _ = NSApplication.shared
        let packagesPath = try #require(ProcessInfo.processInfo.environment["XIAOYA_EXTERNAL_APP_PACKAGES"])
        let packagesURL = URL(fileURLWithPath: packagesPath, isDirectory: true)
        let fm = FileManager.default
        let packages = try fm.contentsOfDirectory(at: packagesURL, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "xiaoyaapp" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try #require(packages.count == 2)

        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-external-runtime-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let storageRoot = root.appendingPathComponent("storage", isDirectory: true)
        let manager = InstalledAppManager(storageRoot: storageRoot, hostVersion: "1.0")
        let olderManager = InstalledAppManager(storageRoot: storageRoot, hostVersion: "0.9")
        var ids: [String] = []
        defer {
            for id in ids {
                WKWebsiteDataStore.remove(forIdentifier: AppDataStoreIdentity.uuid(forAppId: id)) { _ in }
            }
        }
        for package in packages {
            #expect(throws: AppInstallError.self) { try olderManager.inspectPackage(at: package) }
            let inspection = try manager.inspectPackage(at: package)
            try #require(inspection.manifest.minimumHostVersion == "1.0.0")
            try #require(inspection.addedCapabilities == [.appStorageRW])
            try manager.commitInstall(inspection, approvedCapabilities: [.appStorageRW])
            ids.append(inspection.manifest.id)
        }

        let policyURL = root.appendingPathComponent("DefaultPolicy.json")
        try JSONEncoder().encode(LauncherPolicy(apps: [:])).write(to: policyURL)
        let layout = BundledAssetsLayout(
            launcherRoot: root,
            appsRoot: root.appendingPathComponent("bundled", isDirectory: true),
            defaultPolicyURL: policyURL
        )
        let admin = AdminPolicyStore(adminDirectory: root.appendingPathComponent("admin"))
        let loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        let oldRegistry = try BundledRegistryLoader.load(
            layout: layout, adminStore: admin, installedAppManager: olderManager
        ).registry
        #expect(oldRegistry.enabledApps.isEmpty)
        #expect(oldRegistry.diagnostics.filter { $0.code == "HOST_VERSION_UNSUPPORTED" }.count == 2)

        let database = try XiaoyaDatabase.openPersistent(at: root.appendingPathComponent("runtime.sqlite"))
        let documents = GRDBAppDocumentStore(database: database)
        let runtime = LauncherBridgeService(
            registry: loaded.registry,
            store: GRDBProgressStore(database: database),
            backend: MockLearningBackend(),
            documentStore: documents
        )
        let coordinator = AppSessionCoordinator()
        let router = BridgeRouter(coordinator: coordinator, registry: loaded.registry, delegate: runtime)
        _ = await coordinator.handle(.appDidFinishLaunching)
        let homeEpoch = try #require(await coordinator.currentHomeEpoch())
        _ = await coordinator.handle(.homeReady(epoch: homeEpoch))

        let resolver = StaticAssetRootResolver(homeRoot: root, appRootsById: loaded.appRootsById) { appId in
            loaded.appRootsById[appId] != nil
        }
        let server = SchemeAssetServer(resolver: resolver)
        let loopback = LoopbackAppServer(assetServer: server)
        defer { loopback.stopAll() }
        let schemeHandler = XiaoyaSchemeHandler(server: server)
        let homeContext = BridgeCallContext(
            containerKind: .launcherHome, isMainFrame: true,
            originScheme: XiaoyaCoreInfo.launcherScheme, originHost: XiaoyaCoreInfo.launcherHost,
            epoch: homeEpoch, payloadByteCount: 128
        )

        func withApp(_ id: String, run: (WKWebView) async throws -> Void) async throws {
            let opened = await router.route(
                request: .init(requestId: UUID().uuidString, method: "launcher.openApp", params: ["appId": .string(id)]),
                context: homeContext
            )
            try #require(opened.reply.ok)
            guard case let .mountAppWebView(session, entryURL)? = opened.effects.first else {
                throw HandoffError.appDidNotMount
            }
            let endpoint = try loopback.ensureEndpoint(forAppId: id)
            let cookie = try #require(endpoint.makeHTTPCookie())
            let container = WebContainerFactory.makeContainer(
                policy: .controlledAppLoopback(appId: id, port: endpoint.port),
                epoch: session.epoch,
                schemeHandler: schemeHandler,
                router: router,
                isDevMode: false,
                onEffects: { _ in },
                onProcessTerminated: { _, _ in Issue.record("WebKit content process terminated") },
                onNavigationFailed: { _, _, reason in Issue.record("Navigation failed: \(reason)") }
            )
            defer { container.teardown() }
            let webView = container.webView
            await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
            webView.load(URLRequest(url: endpoint.entryURL(path: entryURL.path)))
            try await waitForStatus("已就绪", in: webView)
            try await run(webView)
            _ = await coordinator.handle(.returnHomeRequested)
            let stale = try await bridgeError("getAppDocument()", in: webView)
            #expect(stale == "STALE_SESSION")
        }

        try await withApp(ids[0]) { webView in
            #expect(try await webView.evaluateJavaScript("document.querySelector('#note').value") as? String == "")
            try await saveNote("first record", in: webView)
            try await saveNote("first record edited", in: webView)
            let denied = try await bridgeError("publishAppSummary({title: 'not granted'})", in: webView)
            #expect(denied == "FORBIDDEN")
        }
        try await withApp(ids[1]) { webView in
            #expect(try await webView.evaluateJavaScript("document.querySelector('#note').value") as? String == "")
            try await saveNote("independent record", in: webView)
        }
        // The home Bridge permits two opens per second. Reopen within its normal rate limit.
        try await Task.sleep(for: .seconds(1))
        try await withApp(ids[0]) { webView in
            let restored = try await webView.evaluateJavaScript("document.querySelector('#note').value") as? String
            #expect(restored == "first record edited")
        }
        #expect(try await documents.loadDocumentAndSummary(appId: ids[0]).document?.revision == 2)
        #expect(try await documents.loadDocumentAndSummary(appId: ids[1]).document?.document["note"] == .string("independent record"))
    }

    @MainActor
    private func saveNote(_ note: String, in webView: WKWebView) async throws {
        _ = try await webView.callAsyncJavaScript(
            """
            document.querySelector('#status').textContent = '';
            document.querySelector('#note').value = note;
            document.querySelector('#save').click();
            """,
            arguments: ["note": note], in: nil, contentWorld: .page
        )
        try await waitForStatus("已保存", in: webView)
    }

    @MainActor
    private func waitForStatus(_ expected: String, in webView: WKWebView) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(8)
        var last = ""
        while clock.now < deadline {
            let current = try? await webView.evaluateJavaScript("document.querySelector('#status')?.textContent ?? ''")
            last = current as? String ?? ""
            if last == expected { return }
            if last.contains("失败") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw HandoffError.unexpectedStatus(expected: expected, actual: last)
    }

    @MainActor
    private func bridgeError(_ call: String, in webView: WKWebView) async throws -> String? {
        let result = try await webView.callAsyncJavaScript(
            """
            const { getAppDocument, publishAppSummary } = await import('./bridge-sdk.js');
            try {
              await \(call);
              return null;
            } catch (error) {
              return error.code;
            }
            """,
            arguments: [:], in: nil, contentWorld: .page
        )
        return result as? String
    }

    private enum HandoffError: Error {
        case appDidNotMount
        case unexpectedStatus(expected: String, actual: String)
    }
}
