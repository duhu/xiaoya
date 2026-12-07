import Foundation
import Testing
@testable import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("XiaoyaPlatform WebRuntime Integration")
struct WebRuntimeTests {
    @Test("SchemeAssetServer serves 200 with CSP, supports 206 Range, and isolates apps & symlinks")
    func schemeAssetServerSecurityAndRanges() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("xiaoya-scheme-test-\(UUID().uuidString)")
        let homeDir = base.appendingPathComponent("home", isDirectory: true)
        let appDir = base.appendingPathComponent("demo-hello", isDirectory: true)
        let otherAppDir = base.appendingPathComponent("other-app", isDirectory: true)
        let secretFile = base.appendingPathComponent("secret.html")

        try fm.createDirectory(at: homeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: otherAppDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        try "<h1>Home</h1>".write(to: homeDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "0123456789".write(to: appDir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        try "<svg></svg>".write(to: appDir.appendingPathComponent("icon.svg"), atomically: true, encoding: .utf8)
        try "secret".write(to: secretFile, atomically: true, encoding: .utf8)
        try "other".write(to: otherAppDir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: appDir.appendingPathComponent("escape.html"), withDestinationURL: secretFile)

        let tracker = ActiveAppTracker()
        tracker.setActiveAppId("demo-hello")
        let resolver = StaticAssetRootResolver(
            homeRoot: homeDir,
            appRootsById: ["demo-hello": appDir, "other-app": otherAppDir],
            activeAppIdProvider: { tracker.currentAppId() }
        )
        let server = SchemeAssetServer(resolver: resolver, iconRootsById: ["demo-hello": appDir])

        // 1. Home HTML -> 200 with strict CSP & nosniff
        let homeResp = server.serve(url: URL(string: "xiaoya-launcher://home/index.html")!)
        #expect(homeResp.statusCode == 200)
        #expect(homeResp.headers["X-Content-Type-Options"] == "nosniff")
        #expect(homeResp.headers["Cache-Control"] == "no-store")
        #expect(homeResp.headers["Content-Security-Policy"]?.contains("connect-src 'none'") == true)

        // 2. Range request -> 206 Partial Content
        let rangeResp = server.serve(
            url: URL(string: "xiaoya-app://demo-hello/data.json")!,
            rangeHeader: "bytes=2-5"
        )
        #expect(rangeResp.statusCode == 206)
        #expect(rangeResp.headers["Content-Range"] == "bytes 2-5/10")
        #expect(String(data: rangeResp.body, encoding: .utf8) == "2345")

        // 3. Unsatisfiable range -> 416
        let badRange = server.serve(
            url: URL(string: "xiaoya-app://demo-hello/data.json")!,
            rangeHeader: "bytes=99-120"
        )
        #expect(badRange.statusCode == 416)

        // 4. Cross-app access denied (403)
        let crossApp = server.serve(url: URL(string: "xiaoya-app://other-app/index.html")!)
        #expect(crossApp.statusCode == 403)

        // 5. Symlink escape denied (403)
        let symlinkResp = server.serve(url: URL(string: "xiaoya-app://demo-hello/escape.html")!)
        #expect(symlinkResp.statusCode == 403)

        // 6. POST rejected (405)
        let postResp = server.serve(url: URL(string: "xiaoya-launcher://home/index.html")!, method: "POST")
        #expect(postResp.statusCode == 405)

        // 7. Home read-only icon mount works even when no app is active
        tracker.setActiveAppId(nil)
        let iconResp = server.serve(url: URL(string: "xiaoya-launcher://home/__icons/demo-hello/icon.svg")!)
        #expect(iconResp.statusCode == 200)
        #expect(iconResp.headers["Content-Type"] == "image/svg+xml")
    }

    @Test("NavigationDecisionEvaluator enforces container origins and blocks dangerous schemes")
    func navigationDecisions() {
        let homePolicy = NavigationPolicyConfig.launcherHome()
        #expect(NavigationDecisionEvaluator.evaluate(
            url: URL(string: "xiaoya-launcher://home/index.html"),
            isMainFrame: true,
            policy: homePolicy
        ) == .allow)

        // Subframe blocked in first-party containers
        if case .deny = NavigationDecisionEvaluator.evaluate(
            url: URL(string: "xiaoya-launcher://home/index.html"),
            isMainFrame: false,
            policy: homePolicy
        ) {
            // expected
        } else {
            Issue.record("Subframes must be denied in launcherHome")
        }

        // Dangerous schemes blocked
        for blocked in ["file:///etc/passwd", "javascript:alert(1)", "mailto:a@b.com", "https://example.com"] {
            if case .deny = NavigationDecisionEvaluator.evaluate(
                url: URL(string: blocked),
                isMainFrame: true,
                policy: homePolicy
            ) {
                // expected
            } else {
                Issue.record("Expected \(blocked) to be denied")
            }
        }

        // Third-party HTTPS allowlist
        let origin = NormalizedOrigin(originString: "https://learn.example.com")!
        let tpPolicy = NavigationPolicyConfig.thirdPartyWeb(allowedOrigins: [origin])
        #expect(NavigationDecisionEvaluator.evaluate(
            url: URL(string: "https://learn.example.com/page"),
            isMainFrame: true,
            policy: tpPolicy
        ) == .allow)
        if case .deny = NavigationDecisionEvaluator.evaluate(
            url: URL(string: "https://evil.example.com/page"),
            isMainFrame: true,
            policy: tpPolicy
        ) {
            // expected
        } else {
            Issue.record("Unlisted third-party origin must be denied")
        }
    }

    @Test("BundledRegistryLoader loads explicitly supplied sample apps and policy")
    func bundledDemoAppLoadsEndToEnd() throws {
        // Locate repo root from this test file path.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // XiaoyaPlatformTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // XiaoyaPlatform
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // dev-xiaoya

        let unusedDir = FileManager.default.temporaryDirectory.appendingPathComponent("xiaoya-test-unused-\(UUID().uuidString)", isDirectory: true)
        let layout = BundledAssetsLayout(
            launcherRoot: unusedDir.appendingPathComponent("Launcher", isDirectory: true),
            appsRoot: repoRoot.appendingPathComponent("Web/apps", isDirectory: true),
            defaultPolicyURL: repoRoot.appendingPathComponent("App/Resources/DefaultPolicy.json")
        )
        let unusedAdminDir = FileManager.default.temporaryDirectory.appendingPathComponent("xiaoya-test-admin-\(UUID().uuidString)")
        let loaded = try BundledRegistryLoader.load(layout: layout, adminStore: AdminPolicyStore(adminDirectory: unusedAdminDir))
        #expect(loaded.registry.diagnostics.isEmpty)
        let packagedLayout = BundledAssetsLayout(
            launcherRoot: layout.launcherRoot,
            appsRoot: repoRoot.appendingPathComponent("App/Resources/BundledWeb/Apps", isDirectory: true),
            defaultPolicyURL: layout.defaultPolicyURL
        )
        let packaged = try BundledRegistryLoader.load(layout: packagedLayout, adminStore: AdminPolicyStore(adminDirectory: unusedAdminDir))
        #expect(packaged.registry.enabledApps.isEmpty)

        let demo = loaded.registry.app(id: "demo-hello")
        #expect(demo != nil)
        #expect(demo?.entryURL.absoluteString == "xiaoya-app://demo-hello/index.html")
        #expect(demo?.effectiveCapabilities == [
            .learningContextRead,
            .learningProgressWrite,
            .learningTaskComplete,
            .appStorageRW,
            .appSummaryPublish
        ])

        let reader = loaded.registry.app(id: "demo-reader")
        #expect(reader != nil)
        #expect(reader?.entryURL.absoluteString == "xiaoya-app://demo-reader/index.html")
        #expect(reader?.effectiveCapabilities == [.appStorageRW, .appSummaryPublish])

        let focus = loaded.registry.app(id: "focus-timer")
        #expect(focus != nil)
        #expect(focus?.entryURL.absoluteString == "xiaoya-app://focus-timer/index.html")
        #expect(focus?.supportsDesktopWidget == true)
        #expect(focus?.effectiveCapabilities == [
            .appStorageRW,
            .appSummaryPublish,
            .mediaAudioOutput,
            .mediaMicCapture,
            .mediaCameraCapture
        ])
        #expect(focus?.effectiveConnectOrigins == [
            "http://127.0.0.1:8090",
            "http://bam.home:8090",
            "http://localhost:8090",
            "https://bam.home"
        ])
    }

    @Test("Scheme task cancellation retires the original token without touching a replacement")
    func cancelledSchemeTaskIsRemoved() {
        let registry = SchemeTaskRegistry()
        let identifierOwner = NSObject()
        let id = ObjectIdentifier(identifierOwner)
        let original = registry.register(id)
        registry.cancelAndRemove(id)
        #expect(original.isCancelled)
        #expect(registry.activeCount == 0)
        let replacement = registry.register(id)
        #expect(!registry.finishAndCheckActive(id, expectedToken: original))
        #expect(registry.finishAndCheckActive(id, expectedToken: replacement))
        #expect(registry.activeCount == 0)
    }

    @Test("Media capture permissions are strictly gated by controlledApp origin and policy capabilities")
    func mediaCapturePermissionGate() {
        let grantedPolicy = NavigationPolicyConfig.controlledApp(
            appId: "focus-timer",
            allowedMediaCaptureCapabilities: [.mediaMicCapture, .mediaCameraCapture]
        )
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-app",
            originHost: "focus-timer",
            requestsCamera: true,
            requestsMicrophone: false,
            policy: grantedPolicy
        ) == true)
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-app",
            originHost: "focus-timer",
            requestsCamera: true,
            requestsMicrophone: true,
            policy: grantedPolicy
        ) == true)

        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-app",
            originHost: "demo-hello",
            requestsCamera: true,
            requestsMicrophone: false,
            policy: grantedPolicy
        ) == false)
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "https",
            originHost: "focus-timer",
            requestsCamera: false,
            requestsMicrophone: true,
            policy: grantedPolicy
        ) == false)

        let micOnly = NavigationPolicyConfig.controlledApp(
            appId: "focus-timer",
            allowedMediaCaptureCapabilities: [.mediaMicCapture]
        )
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-app",
            originHost: "focus-timer",
            requestsCamera: false,
            requestsMicrophone: true,
            policy: micOnly
        ) == true)
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-app",
            originHost: "focus-timer",
            requestsCamera: true,
            requestsMicrophone: false,
            policy: micOnly
        ) == false)

        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "xiaoya-launcher",
            originHost: "home",
            requestsCamera: false,
            requestsMicrophone: true,
            policy: .launcherHome()
        ) == false)
        let origin = NormalizedOrigin(url: URL(string: "https://example.edu")!, requireHTTPS: true)!
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "https",
            originHost: "example.edu",
            requestsCamera: true,
            requestsMicrophone: true,
            policy: .thirdPartyWeb(allowedOrigins: [origin])
        ) == false)
    }

    @Test("AppDataStoreIdentity derives deterministic isolated UUIDs and HostDisplayModeScript injects mode & insets")
    func appHostingEnvironmentContracts() {
        let focusA = AppDataStoreIdentity.uuid(forAppId: "focus-timer")
        let focusB = AppDataStoreIdentity.uuid(forAppId: "  FOCUS-TIMER ")
        let reader = AppDataStoreIdentity.uuid(forAppId: "demo-reader")
        #expect(focusA == focusB)
        #expect(focusA != reader)

        let widgetBoot = HostDisplayModeScript.bootstrapScriptSource(mode: .widget, cornerRadius: 22)
        #expect(widgetBoot.contains("dataset.xiaoyaMode = \"widget\""))
        #expect(widgetBoot.contains("--xiaoya-corner-inset-right\", \"44px\""))
        #expect(widgetBoot.contains("--xiaoya-widget-radius\", \"22px\""))

        let fullscreenUpdate = HostDisplayModeScript.updateScriptSource(mode: .fullscreen, cornerRadius: 0)
        #expect(fullscreenUpdate.contains("dataset.xiaoyaMode = \"fullscreen\""))
        #expect(fullscreenUpdate.contains("--xiaoya-corner-inset-right\", \"0px\""))
        #expect(fullscreenUpdate.contains("xiaoya:displaymodechange"))
        #expect(fullscreenUpdate.contains("lifecycle.displayModeChanged"))
    }

    @Test("LoopbackAppServer enforces Host + HttpOnly cookie gate, serves CSP & 206 Range, and isolates ports")
    func loopbackAppServerEndToEndSecurityAndStreaming() async throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("xiaoya-loopback-\(UUID().uuidString)", isDirectory: true)
        let homeDir = tmp.appendingPathComponent("home", isDirectory: true)
        let appDir = tmp.appendingPathComponent("focus-timer", isDirectory: true)
        try fm.createDirectory(at: homeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        try Data("<!DOCTYPE html><h1>Secure Loopback</h1>".utf8).write(to: appDir.appendingPathComponent("index.html"))
        try Data("0123456789ABCDEF".utf8).write(to: appDir.appendingPathComponent("clip.wav"))

        let resolver = StaticAssetRootResolver(
            homeRoot: homeDir,
            appRootsById: ["focus-timer": appDir],
            isAppAllowed: { $0 == "focus-timer" }
        )
        let assetServer = SchemeAssetServer(
            resolver: resolver,
            connectOriginsByAppId: ["focus-timer": ["http://127.0.0.1:8090"]]
        )
        let loopback = LoopbackAppServer(assetServer: assetServer)
        defer { loopback.stopAll() }

        let endpoint = try loopback.ensureEndpoint(forAppId: "focus-timer")
        #expect(endpoint.port >= 1024)
        let cookie = try #require(endpoint.makeHTTPCookie())
        #expect(cookie.isHTTPOnly == true)
        #expect(cookie.sameSitePolicy == .sameSiteStrict)
        #expect(cookie.domain == "127.0.0.1")
        #expect(cookie.path == "/")

        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)

        // 1. Missing cookie -> 403 Forbidden
        let noCookieReq = URLRequest(url: endpoint.entryURL(path: "/index.html"))
        let (unauthData, unauthResp) = try await session.data(for: noCookieReq)
        #expect((unauthResp as? HTTPURLResponse)?.statusCode == 403)
        #expect(unauthData.isEmpty)

        // 2. Wrong cookie token -> 403 Forbidden
        var badCookieReq = URLRequest(url: endpoint.entryURL(path: "/index.html"))
        badCookieReq.setValue("\(endpoint.authCookieName)=deadbeef", forHTTPHeaderField: "Cookie")
        let (_, badResp) = try await session.data(for: badCookieReq)
        #expect((badResp as? HTTPURLResponse)?.statusCode == 403)

        // 3. Valid cookie -> 200 OK with strict CSP including connectOrigins
        var goodReq = URLRequest(url: endpoint.entryURL(path: "/index.html"))
        goodReq.setValue("\(endpoint.authCookieName)=\(endpoint.authToken)", forHTTPHeaderField: "Cookie")
        let (goodData, goodResp) = try await session.data(for: goodReq)
        let goodHTTP = try #require(goodResp as? HTTPURLResponse)
        #expect(goodHTTP.statusCode == 200)
        #expect(String(data: goodData, encoding: .utf8)?.contains("Secure Loopback") == true)
        let csp = goodHTTP.value(forHTTPHeaderField: "Content-Security-Policy") ?? ""
        #expect(csp.contains("connect-src 'self' http://127.0.0.1:8090;"))
        #expect(goodHTTP.value(forHTTPHeaderField: "X-Content-Type-Options") == "nosniff")

        // 4. Byte-range request -> 206 Partial Content
        var rangeReq = URLRequest(url: endpoint.entryURL(path: "/clip.wav"))
        rangeReq.setValue("\(endpoint.authCookieName)=\(endpoint.authToken)", forHTTPHeaderField: "Cookie")
        rangeReq.setValue("bytes=0-4", forHTTPHeaderField: "Range")
        let (rangeData, rangeResp) = try await session.data(for: rangeReq)
        let rangeHTTP = try #require(rangeResp as? HTTPURLResponse)
        #expect(rangeHTTP.statusCode == 206)
        #expect(String(data: rangeData, encoding: .utf8) == "01234")
        #expect(rangeHTTP.value(forHTTPHeaderField: "Content-Range") == "bytes 0-4/16")

        // 5. Codec blocks DNS rebinding Host mismatch and non-GET/HEAD methods
        let rebindReq = LoopbackHTTPCodec.ParsedRequest(
            method: "GET",
            targetPath: "/index.html",
            headers: [
                "host": "evil.example:\(endpoint.port)",
                "cookie": "\(endpoint.authCookieName)=\(endpoint.authToken)"
            ]
        )
        #expect(LoopbackHTTPCodec.handleRequest(rebindReq, endpoint: endpoint, assetServer: assetServer).statusCode == 403)

        let postReq = LoopbackHTTPCodec.ParsedRequest(
            method: "POST",
            targetPath: "/index.html",
            headers: [
                "host": "127.0.0.1:\(endpoint.port)",
                "cookie": "\(endpoint.authCookieName)=\(endpoint.authToken)"
            ]
        )
        #expect(LoopbackHTTPCodec.handleRequest(postReq, endpoint: endpoint, assetServer: assetServer).statusCode == 405)

        // 6. Loopback Navigation & MediaCapture strictly enforce exact port isolation
        let loopbackPolicy = NavigationPolicyConfig.controlledAppLoopback(
            appId: "focus-timer",
            port: endpoint.port,
            allowedMediaCaptureCapabilities: [.mediaMicCapture, .mediaCameraCapture]
        )
        #expect(NavigationDecisionEvaluator.evaluate(
            url: endpoint.entryURL(path: "/index.html"),
            isMainFrame: true,
            policy: loopbackPolicy
        ) == .allow)
        if case .deny = NavigationDecisionEvaluator.evaluate(
            url: URL(string: "http://127.0.0.1:8090/admin")!,
            isMainFrame: true,
            policy: loopbackPolicy
        ) {
            // expected
        } else {
            Issue.record("Must deny navigation to different port on 127.0.0.1")
        }
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "http",
            originHost: "127.0.0.1",
            originPort: Int(endpoint.port),
            requestsCamera: true,
            requestsMicrophone: true,
            policy: loopbackPolicy
        ) == true)
        #expect(NavigationDecisionEvaluator.evaluateMediaCapture(
            originScheme: "http",
            originHost: "127.0.0.1",
            originPort: 8090,
            requestsCamera: true,
            requestsMicrophone: true,
            policy: loopbackPolicy
        ) == false)
    }

    @Test("Bundled app discovery diagnoses bad manifests and missing resources")
    func bundledRegistryRejectsInvalidResources() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-app-assets-\(UUID().uuidString)", isDirectory: true)
        let appsRoot = root.appendingPathComponent("Apps", isDirectory: true)
        try fm.createDirectory(at: appsRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let policyURL = root.appendingPathComponent("DefaultPolicy.json")
        let appIDs = ["valid-app", "missing-entry", "missing-icon"]
        let rules = Dictionary(uniqueKeysWithValues: appIDs.map { ($0, AppPolicyRule(enabled: true)) })
        try JSONEncoder().encode(LauncherPolicy(apps: rules)).write(to: policyURL)
        for id in appIDs {
            let directory = appsRoot.appendingPathComponent(id, isDirectory: true)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let manifest = LearningAppManifest(
                id: id, name: "Fixture", version: "1.0.0", type: .web, category: .training,
                icon: "icon.svg", entry: .bundled(path: "index.html"), capabilities: [], offline: .bundled
            )
            try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
            if id != "missing-icon" {
                try Data("<svg></svg>".utf8).write(to: directory.appendingPathComponent("icon.svg"))
            }
            if id != "missing-entry" {
                try Data("<p>Fixture</p>".utf8).write(to: directory.appendingPathComponent("index.html"))
            }
        }
        let invalid = appsRoot.appendingPathComponent("invalid-manifest", isDirectory: true)
        try fm.createDirectory(at: invalid, withIntermediateDirectories: true)
        try Data("invalid JSON".utf8).write(to: invalid.appendingPathComponent("manifest.json"))

        let layout = BundledAssetsLayout(launcherRoot: root, appsRoot: appsRoot, defaultPolicyURL: policyURL)
        let admin = AdminPolicyStore(adminDirectory: root.appendingPathComponent("admin", isDirectory: true))
        let loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin)
        #expect(loaded.registry.enabledApps.map(\.manifest.id) == ["valid-app"])
        #expect(Set(loaded.registry.diagnostics.map(\.code)) == ["INVALID_MANIFEST", "ENTRY_UNAVAILABLE", "ICON_UNAVAILABLE"])
    }

    @Test("Navigation enforces configured paths and ignores cancellation only")
    func navigationPathRestrictionsAndCancellation() throws {
        let origin = try #require(NormalizedOrigin(originString: "https://learn.example.com"))
        let policy = NavigationPolicyConfig.thirdPartyWeb(
            allowedOrigins: [origin], allowPathPrefixes: ["/lesson"]
        )
        #expect(NavigationDecisionEvaluator.evaluate(
            url: URL(string: "https://learn.example.com/lesson/part-1"), isMainFrame: true, policy: policy
        ) == .allow)
        for blocked in ["https://learn.example.com/account", "https://learn.example.com/lesson-notes"] {
            guard case .deny = NavigationDecisionEvaluator.evaluate(
                url: URL(string: blocked), isMainFrame: true, policy: policy
            ) else {
                Issue.record("Expected a URL outside the configured path to be denied")
                continue
            }
        }
        #expect(NavigationDecisionEvaluator.isIgnorableCancellationError(URLError(.cancelled)))
        #expect(!NavigationDecisionEvaluator.isIgnorableCancellationError(URLError(.timedOut)))
    }

    @Test("InstalledAppManager supports folder & zip install, CSP gate, upgrade with rollback, dual-source override, and uninstall")
    func installedAppLifecycleAndDualSourceRegistry() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-pkg-\(UUID().uuidString)", isDirectory: true)
        let bundledApps = root.appendingPathComponent("BundledApps", isDirectory: true)
        let storageRoot = root.appendingPathComponent("Storage", isDirectory: true)
        let adminDir = root.appendingPathComponent("Admin", isDirectory: true)
        let srcV1 = root.appendingPathComponent("src-v1", isDirectory: true)
        let srcV2 = root.appendingPathComponent("src-v2", isDirectory: true)
        let srcBad = root.appendingPathComponent("src-bad", isDirectory: true)
        for d in [bundledApps, storageRoot, adminDir, srcV1, srcV2, srcBad] {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        defer { try? fm.removeItem(at: root) }

        // Default bundled policy with zero external apps pre-declared
        let policyURL = root.appendingPathComponent("DefaultPolicy.json")
        try JSONEncoder().encode(LauncherPolicy(apps: [:])).write(to: policyURL)
        let layout = BundledAssetsLayout(launcherRoot: root, appsRoot: bundledApps, defaultPolicyURL: policyURL)
        let admin = AdminPolicyStore(adminDirectory: adminDir)
        let manager = InstalledAppManager(storageRoot: storageRoot)

        func writeApp(at dir: URL, version: String, minimumHostVersion: String? = nil, caps: [Capability], html: String) throws {
            let manifest = LearningAppManifest(
                id: "math-lab",
                name: "口算实验室",
                version: version,
                minimumHostVersion: minimumHostVersion,
                type: .web,
                category: .training,
                icon: "icon.svg",
                entry: .bundled(path: "index.html"),
                capabilities: Set(caps),
                offline: .bundled,
                desktopWidget: DesktopWidgetSpec(enabled: true, minColSpan: 4, minRowSpan: 3, defaultColSpan: 5, defaultRowSpan: 4)
            )
            try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))
            try Data("<svg xmlns='http://www.w3.org/2000/svg'></svg>".utf8).write(to: dir.appendingPathComponent("icon.svg"))
            try Data(html.utf8).write(to: dir.appendingPathComponent("index.html"))
            try Data("console.log('v\(version)');".utf8).write(to: dir.appendingPathComponent("app.js"))
        }

        // 1. Non-compliant app with inline <script> must be rejected before install
        try writeApp(at: srcBad, version: "1.0.0", caps: [], html: "<html><body><script>alert(1)</script></body></html>")
        do {
            _ = try manager.inspectPackage(at: srcBad)
            Issue.record("Expected complianceViolation for inline script")
        } catch AppInstallError.complianceViolation {
            // expected
        }

        // 2. Fresh install v1.0.0 from folder
        try writeApp(
            at: srcV1,
            version: "1.0.0",
            caps: [.appStorageRW],
            html: "<!DOCTYPE html><html><body><script type='module' src='./app.js'></script></body></html>"
        )
        let stagedV1 = try manager.inspectPackage(at: srcV1)
        #expect(stagedV1.changeKind == .freshInstall)
        try manager.commitInstall(stagedV1)

        var loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        #expect(loaded.installedAppIds.contains("math-lab"))
        #expect(loaded.registry.app(id: "math-lab")?.manifest.version == "1.0.0")
        #expect(loaded.registry.app(id: "math-lab")?.supportsDesktopWidget == true)

        // 3. Upgrade to v1.1.0 from a .xiaoyaapp (zip) archive with a new capability -> delta detected + rollback snapshot created
        try writeApp(
            at: srcV2,
            version: "1.1.0",
            minimumHostVersion: "1.0.0",
            caps: [.appStorageRW, .appSummaryPublish],
            html: "<!DOCTYPE html><html><body><script type='module' src='./app.js'></script></body></html>"
        )
        let pkgURL = root.appendingPathComponent("math-lab-1.1.0.xiaoyaapp")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zipProc.arguments = ["-ck", "--keepParent", srcV2.path, pkgURL.path]
        try zipProc.run()
        zipProc.waitUntilExit()
        #expect(zipProc.terminationStatus == 0)

        let stagedV2 = try manager.inspectPackage(at: pkgURL, existingApp: loaded.registry.app(id: "math-lab"))
        #expect(stagedV2.changeKind == .upgrade(from: "1.0.0"))
        #expect(stagedV2.addedCapabilities == [.appSummaryPublish])
        let managedId = "appdep_b685c56112c34e94b4203660dc355af1"
        try manager.commitInstall(stagedV2, managedInstallId: managedId)
        let reopenedManager = InstalledAppManager(storageRoot: storageRoot)
        #expect(reopenedManager.hasCommittedManagedInstallation(appId: "math-lab", version: "1.1.0", deploymentId: managedId))
        #expect(!reopenedManager.hasCommittedManagedInstallation(appId: "math-lab", version: "1.0.0", deploymentId: managedId))
        #expect(manager.hasRollback(appId: "math-lab") == true)

        loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        #expect(loaded.registry.app(id: "math-lab")?.manifest.version == "1.1.0")
        #expect(loaded.registry.app(id: "math-lab")?.effectiveCapabilities == [.appStorageRW, .appSummaryPublish])

        // 4. Rollback restores v1.0.0 cleanly
        try manager.rollback(appId: "math-lab")
        #expect(!manager.hasCommittedManagedInstallation(appId: "math-lab", version: "1.1.0", deploymentId: managedId))
        loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        #expect(loaded.registry.app(id: "math-lab")?.manifest.version == "1.0.0")
        let olderManager = InstalledAppManager(storageRoot: storageRoot, hostVersion: "0.9")
        #expect(throws: AppInstallError.self) { try olderManager.rollback(appId: "math-lab") }
        loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: olderManager)
        #expect(loaded.registry.app(id: "math-lab")?.manifest.version == "1.0.0")

        // 5. Uninstall removes app and policy; document store deleteAppData wipes stored data cleanly
        let db = try XiaoyaDatabase.openInMemory()
        let docStore = GRDBAppDocumentStore(database: db)
        _ = try await docStore.saveDocumentAtomically(
            appId: "math-lab",
            document: ["score": .number(100)],
            expectedRevision: 0,
            summaryUpdate: .upsert(AppSummaryInput(title: "口算"))
        )
        try await docStore.deleteAppData(appId: "math-lab")
        let afterWipe = try await docStore.loadDocumentAndSummary(appId: "math-lab")
        #expect(afterWipe.document == nil)
        #expect(afterWipe.summary == nil)

        #expect(try manager.uninstall(appId: "math-lab") == true)
        loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        #expect(loaded.registry.app(id: "math-lab") == nil)

        // 6. Policy override can disable & re-enable apps while keeping them visible in discoveredApps
        let stagedAgain = try manager.inspectPackage(at: srcV1)
        try manager.commitInstall(stagedAgain)
        try manager.setPolicyOverride(
            appId: "math-lab",
            rule: AppPolicyRule(enabled: false, allowedCapabilities: [.appStorageRW], allowDesktopWidget: false)
        )
        loaded = try BundledRegistryLoader.load(layout: layout, adminStore: admin, installedAppManager: manager)
        #expect(loaded.registry.app(id: "math-lab") == nil)
        let disabledEntry = loaded.discoveredApps.first { $0.id == "math-lab" }
        #expect(disabledEntry != nil)
        #expect(disabledEntry?.isEnabled == false)

        // 7. AppMarketFeedClient persists config & validates URLs cleanly
        let feedClient = AppMarketFeedClient(storageRoot: storageRoot)
        try feedClient.saveConfig(AppMarketFeedConfig(feedURL: "http://bam.home:8090/apps-feed.json"))
        #expect(feedClient.loadConfig().feedURL == "http://bam.home:8090/apps-feed.json")
        #expect(throws: AppMarketFeedError.self) {
            _ = try AppMarketFeedClient.validateFeedOrDownloadURL("file:///etc/passwd")
        }
    }

    @Test("XiaoyaAgentPromptBuilder generates self-contained external Agent prompt respecting all spec tiers and options")
    func agentPromptBuilderGeneratesCompliantPrompt() {
        let fullPrompt = XiaoyaAgentPromptBuilder.build()
        #expect(fullPrompt.contains("规范 v1.2"))
        #expect(fullPrompt.contains("\"schemaVersion\": 1"))
        #expect(fullPrompt.contains("additionalProperties: false"))
        #expect(fullPrompt.contains("16pt 自适应网格"))
        #expect(fullPrompt.contains("html[data-xiaoya-mode=\"widget\"][data-xiaoya-glass=\"1\"]"))
        #expect(fullPrompt.contains("native-card.json"))
        #expect(fullPrompt.contains("\"root\": {"))
        #expect(fullPrompt.contains("\"points\": ["))
        #expect(fullPrompt.contains("\"actionId\": \"open-app\""))
        #expect(fullPrompt.contains("app.saveDocument"))
        #expect(fullPrompt.contains("app.publishSummary"))
        #expect(fullPrompt.contains(".xiaoyaapp"))
        #expect(fullPrompt.contains("零内联脚本"))
        #expect(!fullPrompt.contains("media.camera.capture\"\n"))

        let customPrompt = XiaoyaAgentPromptBuilder.build(
            options: XiaoyaAgentPromptOptions(
                appIdea: "小学古诗词背诵闯关助手",
                tier: .full,
                includeDesktopWidget: true,
                includeNativeCard: true,
                includeAudioOutput: true,
                includeBridgeStorageAndSummary: true,
                includeMediaCapture: true
            )
        )
        #expect(customPrompt.contains("小学古诗词背诵闯关助手"))
        #expect(customPrompt.contains("\"media.mic.capture\""))
        #expect(customPrompt.contains("\"media.camera.capture\""))
        #expect(customPrompt.contains("NotFoundError"))

        let staticPrompt = XiaoyaAgentPromptBuilder.build(
            options: XiaoyaAgentPromptOptions(
                tier: .staticWeb,
                includeDesktopWidget: false,
                includeNativeCard: false,
                includeAudioOutput: false,
                includeBridgeStorageAndSummary: false,
                includeMediaCapture: false
            )
        )
        #expect(staticPrompt.contains("Tier 1"))
        #expect(!staticPrompt.contains("app.saveDocument"))
        #expect(!staticPrompt.contains("native-card.json"))
        #expect(staticPrompt.contains("零内联脚本"))
    }

    @Test("Review regressions: admin policy ceiling merge, missing-resource precheck, rollback auth snapshot, and appId guard")
    func reviewRegressionsInstalledManagerAndAdminPolicyMerge() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-review-reg-\(UUID().uuidString)", isDirectory: true)
        let storageRoot = root.appendingPathComponent("storage", isDirectory: true)
        let adminDir = root.appendingPathComponent("admin", isDirectory: true)
        let bundledAppsRoot = root.appendingPathComponent("bundled-apps", isDirectory: true)
        let bundledHomeRoot = root.appendingPathComponent("bundled-home", isDirectory: true)
        let defaultPolicyURL = root.appendingPathComponent("DefaultPolicy.json")
        try fm.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: adminDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: bundledAppsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: bundledHomeRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try "<h1>home</h1>".write(to: bundledHomeRoot.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        let manager = InstalledAppManager(storageRoot: storageRoot)

        func makePkg(
            folderName: String,
            id: String = "strict-app",
            version: String,
            caps: [String],
            origins: [String] = [],
            widgetEntry: String? = nil,
            createIndex: Bool = true,
            indexAsDir: Bool = false,
            createIcon: Bool = true,
            createWidgetFile: Bool = true
        ) throws -> URL {
            let dir = root.appendingPathComponent(folderName, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var widgetJSON = ""
            if let widgetEntry {
                widgetJSON = ", \"desktopWidget\": { \"enabled\": true, \"entryPath\": \"\(widgetEntry)\", \"minColSpan\": 4, \"minRowSpan\": 3, \"defaultColSpan\": 4, \"defaultRowSpan\": 3 }"
                if createWidgetFile {
                    try "<html><body>widget</body></html>".write(to: dir.appendingPathComponent(widgetEntry), atomically: true, encoding: .utf8)
                }
            }
            let capsList = caps.map { "\"\($0)\"" }.joined(separator: ",")
            let originsList = origins.map { "\"\($0)\"" }.joined(separator: ",")
            let manifest = """
            {
              "schemaVersion": 1,
              "id": "\(id)",
              "name": "Strict App \(version)",
              "version": "\(version)",
              "type": "web",
              "category": "training",
              "icon": "icon.svg",
              "entry": { "kind": "bundled", "path": "index.html" },
              "capabilities": [\(capsList)],
              "offline": "bundled",
              "connectOrigins": [\(originsList)]\(widgetJSON)
            }
            """
            try manifest.write(to: dir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            if createIcon {
                try "<svg></svg>".write(to: dir.appendingPathComponent("icon.svg"), atomically: true, encoding: .utf8)
            }
            if indexAsDir {
                try fm.createDirectory(at: dir.appendingPathComponent("index.html"), withIntermediateDirectories: true)
            } else if createIndex {
                try "<html><body>\(version)</body></html>".write(to: dir.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
            }
            return dir
        }

        // --- Finding #6: Missing entry, missing icon, missing widget entry, and directory-as-entry rejected ---
        let missingIndex = try makePkg(folderName: "bad-no-index", version: "1.0.0", caps: [], createIndex: false)
        let missingIcon = try makePkg(folderName: "bad-no-icon", version: "1.0.0", caps: [], createIcon: false)
        let missingWidget = try makePkg(folderName: "bad-no-widget", version: "1.0.0", caps: [], widgetEntry: "widget.html", createWidgetFile: false)
        let dirIndex = try makePkg(folderName: "bad-dir-index", version: "1.0.0", caps: [], indexAsDir: true)

        for bad in [missingIndex, missingIcon, missingWidget, dirIndex] {
            #expect(throws: AppInstallError.self) {
                _ = try manager.inspectPackage(at: bad)
            }
        }

        // --- Finding #7: Install v1 (with app.storage.rw), upgrade to v2 ([]), rollback restores v1 + auth ---
        let v1 = try makePkg(folderName: "good-v1", version: "2.0.0", caps: ["app.storage.rw"], origins: ["http://127.0.0.1:8090"])
        let v2 = try makePkg(folderName: "good-v2", version: "2.1.0", caps: [], origins: [])

        let inspV1 = try manager.inspectPackage(at: v1)
        try manager.commitInstall(inspV1)
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.allowedCapabilities == [.appStorageRW])

        // Broken update must NOT replace working v1 or alter rollback/policy
        #expect(throws: AppInstallError.self) {
            _ = try manager.inspectPackage(at: missingIndex)
        }
        #expect(manager.isInstalled(appId: "strict-app"))
        #expect(manager.hasRollback(appId: "strict-app") == false)

        let inspV2 = try manager.inspectPackage(at: v2)
        try manager.commitInstall(inspV2)
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.allowedCapabilities.isEmpty == true)
        #expect(manager.hasRollback(appId: "strict-app") == true)

        try manager.rollback(appId: "strict-app")
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.allowedCapabilities == [.appStorageRW])
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.allowedConnectOrigins == ["http://127.0.0.1:8090"])

        // Rollback preserves later parent disablement decision
        try manager.setPolicyOverride(
            appId: "strict-app",
            rule: AppPolicyRule(enabled: false, minVersion: nil, allowedCapabilities: [.appStorageRW], allowDesktopWidget: false, allowedConnectOrigins: ["http://127.0.0.1:8090"])
        )
        try manager.rollback(appId: "strict-app") // back to v2 (empty caps)
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.enabled == false)

        // Legacy rollback backup missing .auth.json requiring extra capabilities throws rollbackRequiresApproval
        let authSnapshotURL = try manager.rollbackAuthSnapshotURL(for: "strict-app")
        try fm.removeItem(at: authSnapshotURL)
        #expect(throws: AppInstallError.self) {
            try manager.rollback(appId: "strict-app")
        }
        try manager.rollback(appId: "strict-app", approveLegacyEscalation: true)
        #expect(manager.loadInstalledPolicyRules()["strict-app"]?.allowedCapabilities == [.appStorageRW])

        // --- Finding #4: Invalid / traversal appId rejected on Swift rollback & uninstall ---
        let sibling = storageRoot.appendingPathComponent("keep-sibling.txt")
        try "safe".write(to: sibling, atomically: true, encoding: .utf8)
        for badId in ["..", "../keep-sibling.txt", "strict-app/sub", "Bad_ID"] {
            #expect(throws: AppInstallError.self) {
                try manager.rollback(appId: badId)
            }
            #expect(throws: AppInstallError.self) {
                _ = try manager.uninstall(appId: badId)
            }
        }
        #expect(fm.fileExists(atPath: sibling.path))

        // --- Finding #3: Admin policy ceiling is never widened by installed-apps-policy ---
        // Re-enable strict-app in installed policy with widened capabilities/origins & install v2.2.0
        let vWide = try makePkg(
            folderName: "good-wide",
            version: "2.2.0",
            caps: ["app.storage.rw", "media.camera.capture"],
            origins: ["http://127.0.0.1:8090", "https://evil.example"]
        )
        try manager.commitInstall(try manager.inspectPackage(at: vWide))

        // Admin policy strictly caps strict-app to minVersion 2.0.0, only app.storage.rw, and only http://127.0.0.1:8090
        let adminPolicyJSON = """
        {
          "schemaVersion": 1,
          "kioskEnabledByDefault": false,
          "parentGrantTtlSeconds": 300,
          "apps": {
            "strict-app": {
              "enabled": true,
              "minVersion": "2.0.0",
              "allowedCapabilities": ["app.storage.rw"],
              "allowDesktopWidget": false,
              "allowedConnectOrigins": ["http://127.0.0.1:8090"]
            }
          }
        }
        """
        try adminPolicyJSON.write(to: adminDir.appendingPathComponent("policy.json"), atomically: true, encoding: .utf8)
        try adminPolicyJSON.write(to: defaultPolicyURL, atomically: true, encoding: .utf8)

        let layout = BundledAssetsLayout(
            launcherRoot: bundledHomeRoot,
            appsRoot: bundledAppsRoot,
            defaultPolicyURL: defaultPolicyURL
        )
        let adminStore = AdminPolicyStore(adminDirectory: adminDir)

        let loadedWide = try BundledRegistryLoader.load(
            layout: layout,
            adminStore: adminStore,
            installedAppManager: manager
        )
        let regWide = loadedWide.registry.app(id: "strict-app")
        #expect(regWide != nil)
        #expect(regWide?.effectiveCapabilities == [.appStorageRW])
        #expect(regWide?.effectiveConnectOrigins == ["http://127.0.0.1:8090"])
        #expect(regWide?.supportsDesktopWidget == false)
        #expect(loadedWide.policy.apps["strict-app"]?.minVersion == "2.0.0")

        // Installing v1.5.0 below admin minVersion 2.0.0 must be blocked from running!
        let vTooOld = try makePkg(folderName: "good-old", version: "1.5.0", caps: ["app.storage.rw"])
        try manager.commitInstall(try manager.inspectPackage(at: vTooOld))
        let loadedOld = try BundledRegistryLoader.load(
            layout: layout,
            adminStore: adminStore,
            installedAppManager: manager
        )
        #expect(loadedOld.registry.app(id: "strict-app") == nil)

        // Brand-new app NOT listed in admin policy still installs & runs normally
        let brandNew = try makePkg(folderName: "brand-new", id: "fresh-app", version: "1.0.0", caps: ["app.storage.rw"])
        try manager.commitInstall(try manager.inspectPackage(at: brandNew))
        let loadedFresh = try BundledRegistryLoader.load(
            layout: layout,
            adminStore: adminStore,
            installedAppManager: manager
        )
        #expect(loadedFresh.registry.app(id: "fresh-app") != nil)
    }
}
