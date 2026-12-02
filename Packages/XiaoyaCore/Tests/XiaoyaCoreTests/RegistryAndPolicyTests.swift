import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Registry, PathSanitizer & PolicyEngine")
struct RegistryAndPolicyTests {
    private func makePolicy() -> PolicyEngine {
        let policy = LauncherPolicy(apps: [
            "demo-hello": AppPolicyRule(
                enabled: true,
                minVersion: "1.0.0",
                allowedCapabilities: [
                    .learningContextRead,
                    .learningProgressWrite,
                    .nativeCameraVision // Requested & allowed by policy, but NOT in M0 host capabilities
                ]
            ),
            "safe-site": AppPolicyRule(
                enabled: true,
                allowedCapabilities: [.learningProgressWrite] // Should still be stripped for third-party HTTPS
            ),
            "disabled-app": AppPolicyRule(enabled: false)
        ])
        return PolicyEngine(policy: policy, hostSupportedCapabilities: PolicyEngine.defaultM0HostCapabilities)
    }

    @Test("Bundled app registers with exact capability intersection")
    func bundledAppRegistrationAndIntersection() {
        var registry = AppRegistry()
        let manifest = LearningAppManifest(
            id: "demo-hello",
            name: "演示工具",
            version: "1.2.0",
            type: .web,
            category: .training,
            icon: "assets/icon.svg",
            entry: .bundled(path: "index.html"),
            capabilities: [.learningContextRead, .learningProgressWrite, .learningTaskComplete, .nativeCameraVision],
            offline: .bundled
        )

        let ok = registry.register(manifest: manifest, policyEngine: makePolicy())
        #expect(ok == true)
        let app = registry.app(id: "demo-hello")
        #expect(app != nil)
        #expect(app?.containerKind == .controlledApp)
        #expect(app?.entryURL.absoluteString == "xiaoya-app://demo-hello/index.html")
        // learningTaskComplete not in policy; nativeCameraVision not in host M0 capabilities.
        #expect(app?.effectiveCapabilities == [.learningContextRead, .learningProgressWrite])
    }

    @Test("Rejects duplicate ID, unsupported schema, disabled app, and version below minVersion")
    func failClosedValidation() {
        var registry = AppRegistry()
        let engine = makePolicy()

        let valid = LearningAppManifest(
            id: "demo-hello",
            name: "演示工具",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.png",
            entry: .bundled(path: "index.html"),
            capabilities: [.learningContextRead],
            offline: .bundled
        )
        #expect(registry.register(manifest: valid, policyEngine: engine) == true)
        // Duplicate
        #expect(registry.register(manifest: valid, policyEngine: engine) == false)

        // Unsupported schemaVersion
        let badSchema = LearningAppManifest(
            schemaVersion: 2,
            id: "other-app",
            name: "Bad",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.png",
            entry: .bundled(path: "index.html"),
            capabilities: [],
            offline: .bundled
        )
        #expect(registry.register(manifest: badSchema, policyEngine: engine) == false)

        // Below minVersion
        var reg2 = AppRegistry()
        let oldVersion = LearningAppManifest(
            id: "demo-hello",
            name: "Old",
            version: "0.9.9",
            type: .web,
            category: .training,
            icon: "icon.png",
            entry: .bundled(path: "index.html"),
            capabilities: [],
            offline: .bundled
        )
        #expect(reg2.register(manifest: oldVersion, policyEngine: engine) == false)

        // Disabled by policy
        let disabled = LearningAppManifest(
            id: "disabled-app",
            name: "Disabled",
            version: "1.0.0",
            type: .web,
            category: .training,
            icon: "icon.png",
            entry: .bundled(path: "index.html"),
            capabilities: [],
            offline: .bundled
        )
        #expect(reg2.register(manifest: disabled, policyEngine: engine) == false)
    }

    @Test("PathSanitizer blocks traversal, absolute paths, bad extensions, and symlink escape")
    func pathSanitizerAndSymlinkEscape() throws {
        #expect(throws: PathSanitizationError.traversalSegmentNotAllowed) {
            _ = try PathSanitizer.validateRelativePath("../secret.html")
        }
        #expect(throws: PathSanitizationError.traversalSegmentNotAllowed) {
            _ = try PathSanitizer.validateRelativePath("%2e%2e/secret.html")
        }
        #expect(throws: PathSanitizationError.absolutePathNotAllowed) {
            _ = try PathSanitizer.validateRelativePath("/etc/passwd")
        }
        #expect(throws: PathSanitizationError.containsBackslash) {
            _ = try PathSanitizer.validateRelativePath("a\\b.html")
        }
        #expect(throws: PathSanitizationError.invalidExtension("js")) {
            _ = try PathSanitizer.validateRelativePath("evil.js", allowedExtensions: ["html"])
        }

        // Real symlink escape check on temp directory
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("xiaoya-symlink-test-\(UUID().uuidString)")
        let appRoot = base.appendingPathComponent("app-root", isDirectory: true)
        let outsideFile = base.appendingPathComponent("secret.html")
        try fm.createDirectory(at: appRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        try "secret".write(to: outsideFile, atomically: true, encoding: .utf8)
        let escapeLink = appRoot.appendingPathComponent("index.html")
        try fm.createSymbolicLink(at: escapeLink, withDestinationURL: outsideFile)

        #expect(throws: PathSanitizationError.escapedRootDirectory) {
            _ = try PathSanitizer.resolveStrict(
                relativePath: "index.html",
                within: appRoot,
                allowedExtensions: ["html"]
            )
        }
    }

    @Test("Policy decodes optional defaults and rejects invalid grant lifetimes")
    func policyDefaultsAndGrantLifetime() throws {
        let decoder = JSONDecoder()
        let defaults = try decoder.decode(LauncherPolicy.self, from: Data(#"{"schemaVersion":1,"apps":{}}"#.utf8))
        #expect(defaults.kioskEnabledByDefault)
        #expect(defaults.parentGrantTtlSeconds == LauncherPolicy.defaultGrantTtlSeconds)
        for invalid in [59, 1801] {
            let json = "{\"schemaVersion\":1,\"parentGrantTtlSeconds\":\(invalid),\"apps\":{}}"
            #expect(throws: DecodingError.self) {
                try decoder.decode(LauncherPolicy.self, from: Data(json.utf8))
            }
        }
    }

    @Test("URL scope matches whole path segments")
    func allowedURLPathPrefixes() {
        let prefixes = ["/lesson"]
        #expect(PathSanitizer.urlPath("/lesson", matchesAllowedPrefixes: prefixes))
        #expect(PathSanitizer.urlPath("/lesson/topic", matchesAllowedPrefixes: prefixes))
        #expect(!PathSanitizer.urlPath("/lesson-archive", matchesAllowedPrefixes: prefixes))
        #expect(!PathSanitizer.urlPath("/lesson/../outside", matchesAllowedPrefixes: prefixes))
    }

    @Test("Third-party HTTPS apps get zero capabilities and require matching allowed origin")
    func thirdPartyHTTPSAppIsolation() {
        var registry = AppRegistry()
        let engine = makePolicy()

        let validSite = LearningAppManifest(
            id: "safe-site",
            name: "学习站点",
            version: "1.0.0",
            type: .web,
            category: .reference,
            icon: "icon.png",
            entry: .https(
                url: URL(string: "https://Learn.Example.com:443/lesson/1")!,
                allowedOrigins: ["https://learn.example.com"],
                allowPathPrefixes: ["/lesson/"]
            ),
            capabilities: [.learningProgressWrite],
            offline: .onlineOnly
        )
        #expect(registry.register(manifest: validSite, policyEngine: engine) == true)
        let registered = registry.app(id: "safe-site")
        #expect(registered?.containerKind == .thirdPartyWeb)
        #expect(registered?.effectiveCapabilities.isEmpty == true)

        var reg2 = AppRegistry()
        let mismatchedOrigin = LearningAppManifest(
            id: "safe-site",
            name: "Bad Origin",
            version: "1.0.0",
            type: .web,
            category: .reference,
            icon: "icon.png",
            entry: .https(
                url: URL(string: "https://evil.example.com/")!,
                allowedOrigins: ["https://learn.example.com"],
                allowPathPrefixes: nil
            ),
            capabilities: [],
            offline: .onlineOnly
        )
        #expect(reg2.register(manifest: mismatchedOrigin, policyEngine: engine) == false)
    }
}
