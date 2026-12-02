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

    @Test("BundledRegistryLoader loads real BundledWeb demo-hello manifest and policy")
    func bundledDemoAppLoadsEndToEnd() throws {
        // Locate repo root from this test file path.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // XiaoyaPlatformTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // XiaoyaPlatform
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // dev-xiaoya

        let layout = BundledAssetsLayout(
            launcherRoot: repoRoot.appendingPathComponent("App/Resources/BundledWeb/Launcher", isDirectory: true),
            appsRoot: repoRoot.appendingPathComponent("App/Resources/BundledWeb/Apps", isDirectory: true),
            defaultPolicyURL: repoRoot.appendingPathComponent("App/Resources/DefaultPolicy.json")
        )
        let unusedAdminDir = FileManager.default.temporaryDirectory.appendingPathComponent("xiaoya-test-admin-\(UUID().uuidString)")
        let loaded = try BundledRegistryLoader.load(layout: layout, adminStore: AdminPolicyStore(adminDirectory: unusedAdminDir))
        #expect(loaded.registry.diagnostics.isEmpty)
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
}
