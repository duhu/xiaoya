import CryptoKit
import Foundation
import Testing
@testable import XiaoyaPlatform

private final class UpdaterMemoryPairingStore: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func load() -> Data? { lock.withLock { data } }
    func save(_ data: Data) { lock.withLock { self.data = data } }
}

@Suite("Install onboarding & Launcher online updater")
struct LauncherUpdaterTests {
    @Test("AdminPolicyStore falls back to user PIN and launch preferences while keeping /Library admin priority")
    func adminPolicyStoreUserFallbackAndPrecedence() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-pin-store-\(UUID().uuidString)", isDirectory: true)
        let adminDir = root.appendingPathComponent("admin", isDirectory: true)
        let userDir = root.appendingPathComponent("user", isDirectory: true)
        try fm.createDirectory(at: adminDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let store = AdminPolicyStore(adminDirectory: adminDir, userDirectory: userDir)
        #expect(store.loadParentAuthState().source == .none)
        #expect(store.loadParentAuthRecord() == nil)
        #expect(store.loadUserLaunchPreferences() == nil)

        // Save user-space PIN & windowed mode preference
        let userPin = try #require(ParentPinVerifier.makeRecord(pin: "123456"))
        try store.saveUserParentAuthRecord(userPin)
        try store.saveUserLaunchPreferences(UserLaunchPreferences(kioskEnabledByDefault: false))

        let userState = store.loadParentAuthState()
        #expect(userState.source == .user)
        #expect(userState.record == userPin)
        #expect(store.loadUserLaunchPreferences()?.kioskEnabledByDefault == false)

        // Once an admin record exists in /Library, admin takes precedence over user record
        let adminPin = try #require(ParentPinVerifier.makeRecord(pin: "654321"))
        let adminData = try JSONEncoder().encode(adminPin)
        try adminData.write(to: store.parentAuthFileURL)

        let adminState = store.loadParentAuthState()
        #expect(adminState.source == .admin)
        #expect(adminState.record == adminPin)
    }

    @Test("LauncherVersionComparator compares semver, build numbers, and minimum macOS")
    func versionAndOSComparisons() {
        #expect(LauncherVersionComparator.isNewer(candidateVersion: "1.0.4", candidateBuild: 4, thanCurrentVersion: "1.0.3", currentBuild: 4))
        #expect(LauncherVersionComparator.isNewer(candidateVersion: "1.0.3", candidateBuild: 5, thanCurrentVersion: "1.0.3", currentBuild: 4))
        #expect(!LauncherVersionComparator.isNewer(candidateVersion: "1.0.3", candidateBuild: 4, thanCurrentVersion: "1.0.3", currentBuild: 4))
        #expect(!LauncherVersionComparator.isNewer(candidateVersion: "1.0.2", candidateBuild: 99, thanCurrentVersion: "1.0.3", currentBuild: 4))
        #expect(LauncherVersionComparator.isNewer(candidateVersion: "1.10.0", candidateBuild: 1, thanCurrentVersion: "1.2.9", currentBuild: 99))

        let macOS15 = OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
        #expect(LauncherVersionComparator.meetsMinimumOS("15.0", current: macOS15))
        #expect(!LauncherVersionComparator.meetsMinimumOS("15.1", current: macOS15))
        #expect(LauncherVersionComparator.meetsMinimumOS(nil, current: macOS15))
    }

    @Test("LauncherUpdateSignatureVerifier enforces Ed25519 signature when public key is pinned")
    func ed25519SignatureVerification() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubKeyB64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let sha = String(repeating: "a", count: 64)
        let payload = LauncherUpdateSignatureVerifier.canonicalPayload(
            version: "1.0.4", build: 5, sha256: sha, byteSize: 4096
        )
        let signature = try privateKey.signature(for: payload).base64EncodedString()

        let validManifest = LauncherReleaseManifest(
            version: "1.0.4",
            build: 5,
            sha256: sha,
            byteSize: 4096,
            ed25519Signature: signature,
            downloadPath: "launcher-release/1.0.4-5/package"
        )
        #expect(try LauncherUpdateSignatureVerifier.verify(manifest: validManifest, pinnedPublicKeyBase64: pubKeyB64) == .ed25519Verified)
        #expect(try LauncherUpdateSignatureVerifier.verify(manifest: validManifest, pinnedPublicKeyBase64: nil) == .sha256OnlyUnpinned)

        let unsignedManifest = LauncherReleaseManifest(
            version: "1.0.4", build: 5, sha256: sha, byteSize: 4096,
            ed25519Signature: nil, downloadPath: "launcher-release/1.0.4-5/package"
        )
        #expect(throws: LauncherUpdateError.missingSignature) {
            _ = try LauncherUpdateSignatureVerifier.verify(manifest: unsignedManifest, pinnedPublicKeyBase64: pubKeyB64)
        }

        let tamperedManifest = LauncherReleaseManifest(
            version: "1.0.4", build: 5, sha256: String(repeating: "b", count: 64), byteSize: 4096,
            ed25519Signature: signature, downloadPath: "launcher-release/1.0.4-5/package"
        )
        #expect(throws: LauncherUpdateError.invalidSignature) {
            _ = try LauncherUpdateSignatureVerifier.verify(manifest: tamperedManifest, pinnedPublicKeyBase64: pubKeyB64)
        }
    }

    @Test("LauncherUpdateClient checks, downloads, verifies SHA-256 + Ed25519, extracts, and validates .app bundle")
    func endToEndCheckDownloadAndStage() async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xiaoya-updater-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // Build a synthetic XiaoyaLauncher.app inside a .zip using ditto
        let mockApp = work.appendingPathComponent("src/XiaoyaLauncher.app", isDirectory: true)
        let macOSDir = mockApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let execURL = macOSDir.appendingPathComponent("XiaoyaLauncher")
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: execURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let plist: [String: Any] = [
            "CFBundleIdentifier": "cn.pang.xiaoya.launcher",
            "CFBundleExecutable": "XiaoyaLauncher",
            "CFBundleShortVersionString": "1.0.4",
            "CFBundleVersion": "5",
            "CFBundlePackageType": "APPL",
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: mockApp.appendingPathComponent("Contents/Info.plist"))

        let zipURL = work.appendingPathComponent("XiaoyaLauncher-1.0.4-universal.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", mockApp.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)

        let zipData = try Data(contentsOf: zipURL)
        let sha = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubKeyB64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let sigPayload = LauncherUpdateSignatureVerifier.canonicalPayload(
            version: "1.0.4", build: 5, sha256: sha, byteSize: Int64(zipData.count)
        )
        let signature = try privateKey.signature(for: sigPayload).base64EncodedString()

        let manifest = LauncherReleaseManifest(
            version: "1.0.4",
            build: 5,
            minimumMacOS: "15.0",
            releaseNotes: "测试发布",
            sha256: sha,
            byteSize: Int64(zipData.count),
            ed25519Signature: signature,
            downloadPath: "launcher-release/1.0.4-5/package"
        )
        let manifestData = try JSONEncoder().encode(manifest)

        // Pair a mock client
        let persistence = UpdaterMemoryPairingStore()
        let pairing = PlatformPairingClient(persistence: persistence) { request in
            let body = """
            {"deviceId":"dev_upd","deviceName":"测试桌面","pairedAt":"2026-12-07T03:00:00Z"}
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(body.utf8), resp)
        }
        _ = try await pairing.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "测试桌面",
            launcherVersion: "1.0.3"
        )

        let stagingRoot = work.appendingPathComponent("staging", isDirectory: true)
        let client = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: stagingRoot,
            dataLoader: { req in
                #expect(req.url?.path == "/api/v1/device/launcher-release")
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (manifestData, resp)
            },
            fileDownloader: { req, onProgress in
                #expect(req.url?.path == "/api/v1/device/launcher-release/1.0.4-5/package")
                onProgress(0.5)
                let copy = work.appendingPathComponent("dl-\(UUID().uuidString).zip")
                try FileManager.default.copyItem(at: zipURL, to: copy)
                onProgress(1.0)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (copy, resp)
            },
            codeSignValidator: { _, _ in }
        )

        let check = try await client.checkForUpdate(
            currentVersion: "1.0.3",
            currentBuild: 4,
            pinnedPublicKeyBase64: pubKeyB64
        )
        #expect(check == .available(manifest, trustLevel: .ed25519Verified))

        let staged = try await client.downloadAndStage(
            manifest: manifest,
            expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
            currentVersion: "1.0.3",
            currentBuild: 4,
            pinnedPublicKeyBase64: pubKeyB64
        )
        #expect(staged.trustLevel == .ed25519Verified)
        #expect(fm.fileExists(atPath: staged.appBundleURL.path))

        // Verify path traversal downloadPath is rejected
        let badPathManifest = LauncherReleaseManifest(
            version: "1.0.4", build: 5, sha256: sha, byteSize: Int64(zipData.count),
            ed25519Signature: signature, downloadPath: "../escape/pkg"
        )
        await #expect(throws: LauncherUpdateError.invalidManifest("downloadPath 非法。")) {
            _ = try await client.downloadAndStage(
                manifest: badPathManifest,
                expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
                currentVersion: "1.0.3",
                currentBuild: 4,
                pinnedPublicKeyBase64: pubKeyB64
            )
        }

        // Verify swap script quotes paths safely, preserves backup/rollback, and relaunches as GUI user when elevated
        let script = LauncherUpdateInstaller.makeSwapScript(
            pid: 12345,
            stagedAppPath: "/tmp/stage/XiaoyaLauncher.app",
            targetAppPath: "/Applications/XiaoyaLauncher.app",
            backupAppPath: "/Applications/XiaoyaLauncher.previous.app",
            stagingDirPath: "/tmp/stage",
            launchUID: 501,
            relaunchArguments: ["--post-update-resume-supervision"]
        )
        #expect(script.contains("PID=12345"))
        #expect(script.contains("LAUNCH_UID=501"))
        #expect(script.contains("mv \"$TARGET\" \"$BACKUP\""))
        #expect(script.contains("[ \"$TARGET\" != \"$BACKUP\" ]"))
        #expect(script.contains("LEGACY_BACKUP="))
        #expect(script.contains("/bin/launchctl asuser \"$LAUNCH_UID\" /usr/bin/open -n \"$TARGET\" --args '--post-update-resume-supervision'"))

        let backupPath = LauncherUpdateInstaller.defaultBackupAppURL().path
        #expect(!backupPath.hasPrefix("/Applications/"))
        #expect(backupPath.hasSuffix("/Backups/XiaoyaLauncher.previous.app"))

        // Verify 401 DEVICE_REVOKED during update check invalidates local pairing cleanly
        let revokedClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: stagingRoot,
            dataLoader: { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: "HTTP/1.1", headerFields: nil)!
                let body = Data(#"{"error":{"code":"DEVICE_REVOKED","message":"设备已撤销"}}"#.utf8)
                return (body, resp)
            },
            fileDownloader: { _, _ in fatalError("unexpected download") },
            codeSignValidator: { _, _ in }
        )
        let revokedCheck = try await revokedClient.checkForUpdate(
            currentVersion: "1.0.3",
            currentBuild: 4,
            pinnedPublicKeyBase64: pubKeyB64
        )
        #expect(revokedCheck == .notPaired)
        let statusAfterRevoke = try await pairing.status()
        guard case .revoked = statusAfterRevoke else {
            Issue.record("Expected pairing to be marked revoked after 401 update check, got \(statusAfterRevoke)")
            return
        }
    }

    @Test("LauncherUpdateClient retries transient URLErrors regardless of locale and wraps exhausted errors")
    func transientURLErrorRetryLocaleIndependent() async throws {
        // Direct locale-independent classification check (including non-English localizedDescription)
        let zhConnectionLost = URLError(.networkConnectionLost, userInfo: [NSLocalizedDescriptionKey: "网络连接已中断"])
        let zhTimedOut = URLError(.timedOut, userInfo: [NSLocalizedDescriptionKey: "请求超时"])
        let nonTransient = URLError(.badURL, userInfo: [NSLocalizedDescriptionKey: "无效链接"])
        #expect(LauncherUpdateClient.isTransientDownloadError(zhConnectionLost))
        #expect(LauncherUpdateClient.isTransientDownloadError(zhTimedOut))
        #expect(!LauncherUpdateClient.isTransientDownloadError(nonTransient))

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xiaoya-retry-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let mockApp = work.appendingPathComponent("src/XiaoyaLauncher.app", isDirectory: true)
        let macOSDir = mockApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let execURL = macOSDir.appendingPathComponent("XiaoyaLauncher")
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: execURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let plist: [String: Any] = [
            "CFBundleIdentifier": "cn.pang.xiaoya.launcher",
            "CFBundleExecutable": "XiaoyaLauncher",
            "CFBundleShortVersionString": "1.0.5",
            "CFBundleVersion": "6",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: mockApp.appendingPathComponent("Contents/Info.plist"))

        let zipURL = work.appendingPathComponent("XiaoyaLauncher-1.0.5.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", mockApp.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)

        let zipData = try Data(contentsOf: zipURL)
        let sha = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        let manifest = LauncherReleaseManifest(
            version: "1.0.5",
            build: 6,
            sha256: sha,
            byteSize: Int64(zipData.count),
            downloadPath: "launcher-release/1.0.5-6/package"
        )

        let persistence = UpdaterMemoryPairingStore()
        let pairing = PlatformPairingClient(persistence: persistence) { request in
            let body = #"{"deviceId":"dev_retry","deviceName":"重试测试","pairedAt":"2026-12-07T03:00:00Z"}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(body.utf8), resp)
        }
        _ = try await pairing.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "重试测试",
            launcherVersion: "1.0.4"
        )

        final class AttemptCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func next() -> Int {
                lock.withLock {
                    value += 1
                    return value
                }
            }
            var count: Int { lock.withLock { value } }
        }

        // 1) Fails once with Chinese-locale URLError(.networkConnectionLost), once with URLError(.timedOut), succeeds on attempt 3
        let counter = AttemptCounter()
        let retryClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: work.appendingPathComponent("staging-ok", isDirectory: true),
            dataLoader: { _ in fatalError("unused") },
            fileDownloader: { req, onProgress in
                let attempt = counter.next()
                if attempt == 1 {
                    throw URLError(.networkConnectionLost, userInfo: [NSLocalizedDescriptionKey: "网络连接已中断"])
                }
                if attempt == 2 {
                    throw URLError(.timedOut, userInfo: [NSLocalizedDescriptionKey: "请求超时"])
                }
                let copy = work.appendingPathComponent("dl-\(UUID().uuidString).zip")
                try FileManager.default.copyItem(at: zipURL, to: copy)
                onProgress(1.0)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (copy, resp)
            },
            codeSignValidator: { _, _ in }
        )

        let staged = try await retryClient.downloadAndStage(
            manifest: manifest,
            expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
            currentVersion: "1.0.4",
            currentBuild: 5
        )
        #expect(counter.count == 3)
        #expect(fm.fileExists(atPath: staged.appBundleURL.path))

        // 2) Non-transient URLError does not retry and wraps into LauncherUpdateError.downloadFailed
        let nonTransientCounter = AttemptCounter()
        let failClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: work.appendingPathComponent("staging-fail", isDirectory: true),
            dataLoader: { _ in fatalError("unused") },
            fileDownloader: { _, _ in
                _ = nonTransientCounter.next()
                throw URLError(.badURL, userInfo: [NSLocalizedDescriptionKey: "无效链接"])
            },
            codeSignValidator: { _, _ in }
        )

        do {
            _ = try await failClient.downloadAndStage(
                manifest: manifest,
                expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
                currentVersion: "1.0.4",
                currentBuild: 5
            )
            Issue.record("Expected downloadFailed error for non-transient URLError")
        } catch let error as LauncherUpdateError {
            guard case .downloadFailed = error else {
                Issue.record("Expected .downloadFailed, got \(error)")
                return
            }
        }
        #expect(nonTransientCounter.count == 1)
    }

    @Test("LauncherUpdateInstaller swap script cleans up via EXIT trap and tolerates non-fatal legacy/staging cleanup errors")
    func swapScriptTrapAndNonFatalCleanup() throws {
        let script = LauncherUpdateInstaller.makeSwapScript(
            pid: 999999,
            stagedAppPath: "/tmp/stage/XiaoyaLauncher.app",
            targetAppPath: "/Applications/XiaoyaLauncher.app",
            backupAppPath: "/Users/test/Library/Application Support/XiaoyaLauncher/Backups/XiaoyaLauncher.previous.app",
            stagingDirPath: "/tmp/stage",
            launchUID: 501,
            relaunchArguments: ["--post-update-resume-supervision"]
        )

        #expect(script.contains("trap 'code=$?; echo \"[$(date -u +%Y-%m-%dT%H:%M:%SZ)] swap exit code=$code\"; rm -f \"$0\"' EXIT"))
        #expect(script.contains("if touch \"$LOG\" 2>/dev/null; then"))
        #expect(script.contains("rm -rf \"$LEGACY_BACKUP\" 2>/dev/null || true"))
        #expect(script.contains("rm -rf \"$STAGE_DIR\" 2>/dev/null || true"))

        // Verify POSIX shell syntax and real execution resilience when LEGACY_BACKUP cannot be removed
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xiaoya-swap-test-\(UUID().uuidString)", isDirectory: true)
        let appsDir = work.appendingPathComponent("Apps", isDirectory: true)
        let stageDir = work.appendingPathComponent("stage", isDirectory: true)
        let backupDir = work.appendingPathComponent("Backups", isDirectory: true)
        try fm.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        defer {
            // Restore permissions before teardown
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appsDir.appendingPathComponent("XiaoyaLauncher.previous.app").path)
            try? fm.removeItem(at: work)
        }

        let targetApp = appsDir.appendingPathComponent("XiaoyaLauncher.app", isDirectory: true)
        let stagedApp = stageDir.appendingPathComponent("XiaoyaLauncher.app", isDirectory: true)
        let backupApp = backupDir.appendingPathComponent("XiaoyaLauncher.previous.app", isDirectory: true)
        let legacyBackup = appsDir.appendingPathComponent("XiaoyaLauncher.previous.app", isDirectory: true)

        try fm.createDirectory(at: targetApp, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: targetApp.appendingPathComponent("marker.txt"))
        try fm.createDirectory(at: stagedApp, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: stagedApp.appendingPathComponent("marker.txt"))
        try fm.createDirectory(at: legacyBackup, withIntermediateDirectories: true)
        try Data("legacy".utf8).write(to: legacyBackup.appendingPathComponent("locked.txt"))

        // Make legacy backup unremovable by removing write permission on the directory itself (its child cannot be unlinked)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: legacyBackup.path)

        let relaunchMarker = work.appendingPathComponent("relaunched.txt")
        let logFile = work.appendingPathComponent("updater.log")
        let generated = LauncherUpdateInstaller.makeSwapScript(
            pid: 999999,
            stagedAppPath: stagedApp.path,
            targetAppPath: targetApp.path,
            backupAppPath: backupApp.path,
            stagingDirPath: stageDir.path,
            launchUID: getuid(),
            logFilePath: logFile.path
        )
        // Stub `/usr/bin/open -n "$TARGET"` so the test verifies execution reaches relaunch without launching GUI apps
        let testableScript = generated.replacingOccurrences(
            of: "/usr/bin/open -n \"$TARGET\"",
            with: "printf ok > '\(relaunchMarker.path)'"
        )

        let scriptURL = work.appendingPathComponent("swap.sh")
        try testableScript.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [scriptURL.path]
        try proc.run()
        proc.waitUntilExit()

        #expect(proc.terminationStatus == 0)
        #expect(try String(contentsOf: targetApp.appendingPathComponent("marker.txt"), encoding: .utf8) == "new")
        #expect(try String(contentsOf: backupApp.appendingPathComponent("marker.txt"), encoding: .utf8) == "old")
        #expect(try String(contentsOf: relaunchMarker, encoding: .utf8) == "ok")
        // Verify EXIT trap deleted the temporary script itself and wrote persistent swap logs
        #expect(!fm.fileExists(atPath: scriptURL.path))
        let logText = try String(contentsOf: logFile, encoding: .utf8)
        #expect(logText.contains("swap start"))
        #expect(logText.contains("moved staged app into"))
        #expect(logText.contains("swap exit code=0"))
    }

    @Test("downloadAndStage auto-refreshes manifest and retries once when cached release returns HTTP 404")
    func downloadAutoRefreshesOnStale404() async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xiaoya-updater-404-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let key = Curve25519.Signing.PrivateKey()
        let pubB64 = key.publicKey.rawRepresentation.base64EncodedString()

        // Create a valid v1.0.35-36 ZIP on disk
        let appURL = work.appendingPathComponent("XiaoyaLauncher.app", isDirectory: true)
        let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "cn.pang.xiaoya.launcher",
            "CFBundleExecutable": "XiaoyaLauncher",
            "CFBundleShortVersionString": "1.0.35",
            "CFBundleVersion": "36",
            "CFBundlePackageType": "APPL",
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: appURL.appendingPathComponent("Contents/Info.plist"))
        let execURL = macOSDir.appendingPathComponent("XiaoyaLauncher")
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: execURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let zipURL = work.appendingPathComponent("XiaoyaLauncher-1.0.35.zip")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zipProc.arguments = ["-c", "-k", "--keepParent", appURL.path, zipURL.path]
        try zipProc.run()
        zipProc.waitUntilExit()
        #expect(zipProc.terminationStatus == 0)

        let zipData = try Data(contentsOf: zipURL)
        let latestSHA = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        let latestSize = Int64(zipData.count)
        let latestSig = try key.signature(for: LauncherUpdateSignatureVerifier.canonicalPayload(
            version: "1.0.35", build: 36, sha256: latestSHA, byteSize: latestSize
        )).base64EncodedString()

        let staleSHA = String(repeating: "a", count: 64)
        let staleSig = try key.signature(for: LauncherUpdateSignatureVerifier.canonicalPayload(
            version: "1.0.33", build: 34, sha256: staleSHA, byteSize: 1234
        )).base64EncodedString()

        let staleManifest = LauncherReleaseManifest(
            version: "1.0.33",
            build: 34,
            sha256: staleSHA,
            byteSize: 1234,
            ed25519Signature: staleSig,
            downloadPath: "launcher-release/1.0.33-34/package"
        )
        let latestManifest = LauncherReleaseManifest(
            version: "1.0.35",
            build: 36,
            sha256: latestSHA,
            byteSize: latestSize,
            ed25519Signature: latestSig,
            downloadPath: "launcher-release/1.0.35-36/package"
        )

        let persistence = UpdaterMemoryPairingStore()
        let pairing = PlatformPairingClient(persistence: persistence) { request in
            let body = #"{"deviceId":"dev_404","deviceName":"404重检测试","pairedAt":"2026-12-12T08:00:00Z"}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(body.utf8), resp)
        }
        _ = try await pairing.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "404重检测试",
            launcherVersion: "1.0.26"
        )

        final class RefreshRecorder: @unchecked Sendable {
            private let lock = NSLock()
            var refreshedVersions: [String] = []
            var downloadPaths: [String] = []
            func recordRefresh(_ v: String) { lock.lock(); refreshedVersions.append(v); lock.unlock() }
            func recordDownload(_ p: String) { lock.lock(); downloadPaths.append(p); lock.unlock() }
        }
        let recorder = RefreshRecorder()
        let latestJSON = try JSONEncoder().encode(latestManifest)

        let client = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: work.appendingPathComponent("staging-404", isDirectory: true),
            dataLoader: { req in
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (latestJSON, resp)
            },
            fileDownloader: { req, onProgress in
                let path = req.url?.path ?? ""
                recorder.recordDownload(path)
                if path.contains("1.0.33-34") {
                    let empty = work.appendingPathComponent("404-\(UUID().uuidString).tmp")
                    try Data().write(to: empty)
                    let resp = HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
                    return (empty, resp)
                }
                let copy = work.appendingPathComponent("dl-\(UUID().uuidString).zip")
                try FileManager.default.copyItem(at: zipURL, to: copy)
                onProgress(1.0)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (copy, resp)
            },
            codeSignValidator: { _, _ in }
        )

        let staged = try await client.downloadAndStage(
            manifest: staleManifest,
            expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
            currentVersion: "1.0.26",
            currentBuild: 27,
            pinnedPublicKeyBase64: pubB64,
            onManifestRefreshed: { refreshed in
                recorder.recordRefresh("\(refreshed.version)-\(refreshed.build)")
            }
        )

        #expect(staged.manifest.version == "1.0.35")
        #expect(staged.manifest.build == 36)
        #expect(recorder.refreshedVersions == ["1.0.35-36"])
        #expect(recorder.downloadPaths.count == 2)
        #expect(recorder.downloadPaths[0].contains("1.0.33-34"))
        #expect(recorder.downloadPaths[1].contains("1.0.35-36"))
        #expect(fm.fileExists(atPath: staged.appBundleURL.path))
    }

    @Test("downloadAndStage reclaims backup/caches progressively on low disk space and throws friendly error when still full")
    func diskSpacePrecheckAutoReclaimAndFriendlyError() async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("xiaoya-diskspace-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let mockApp = work.appendingPathComponent("src/XiaoyaLauncher.app", isDirectory: true)
        let macOSDir = mockApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let execURL = macOSDir.appendingPathComponent("XiaoyaLauncher")
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: execURL)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "cn.pang.xiaoya.launcher",
            "CFBundleExecutable": "XiaoyaLauncher",
            "CFBundleShortVersionString": "1.2.54",
            "CFBundleVersion": "98",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: mockApp.appendingPathComponent("Contents/Info.plist"))

        let zipURL = work.appendingPathComponent("XiaoyaLauncher-1.2.54.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", mockApp.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        #expect(ditto.terminationStatus == 0)

        let zipData = try Data(contentsOf: zipURL)
        let sha = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        let manifest = LauncherReleaseManifest(
            version: "1.2.54",
            build: 98,
            sha256: sha,
            byteSize: Int64(zipData.count),
            downloadPath: "launcher-release/1.2.54-98/package"
        )

        let persistence = UpdaterMemoryPairingStore()
        let pairing = PlatformPairingClient(persistence: persistence) { request in
            let body = #"{"deviceId":"dev_disk","deviceName":"磁盘测试","pairedAt":"2026-12-20T12:00:00Z"}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(body.utf8), resp)
        }
        _ = try await pairing.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "磁盘测试",
            launcherVersion: "1.2.53"
        )

        // 1) Low space recovers after removing previous.app; untouched caches stay intact
        let previousApp = work.appendingPathComponent("Backups/XiaoyaLauncher.previous.app", isDirectory: true)
        let learningCache = work.appendingPathComponent("Caches/LearningFilePDFs", isDirectory: true)
        let readingCache = work.appendingPathComponent("Caches/ReadingPDFs", isDirectory: true)
        try fm.createDirectory(at: previousApp, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: previousApp.appendingPathComponent("marker"))
        try fm.createDirectory(at: learningCache, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: learningCache.appendingPathComponent("book1.pdf"))
        try fm.createDirectory(at: readingCache, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: readingCache.appendingPathComponent("book2.pdf"))

        let stagingRecover = work.appendingPathComponent("staging-recover", isDirectory: true)
        let recoverClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: stagingRecover,
            reclaimableDirectories: [previousApp, learningCache, readingCache],
            dataLoader: { _ in fatalError("unused") },
            fileDownloader: { req, onProgress in
                let copy = work.appendingPathComponent("dl-\(UUID().uuidString).zip")
                try FileManager.default.copyItem(at: zipURL, to: copy)
                onProgress(1.0)
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (copy, resp)
            },
            codeSignValidator: { _, _ in },
            availableDiskSpaceProvider: { _ in
                // Simulate recovering 500 MB as soon as previous.app is removed
                FileManager.default.fileExists(atPath: previousApp.path) ? (30 * 1024 * 1024) : (500 * 1024 * 1024)
            }
        )

        let staged = try await recoverClient.downloadAndStage(
            manifest: manifest,
            expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
            currentVersion: "1.2.53",
            currentBuild: 97
        )
        #expect(fm.fileExists(atPath: staged.appBundleURL.path))
        #expect(!fm.fileExists(atPath: previousApp.path))
        #expect(fm.fileExists(atPath: learningCache.appendingPathComponent("book1.pdf").path))
        #expect(fm.fileExists(atPath: readingCache.appendingPathComponent("book2.pdf").path))

        // 2) Still insufficient after reclaiming all caches -> fails BEFORE download with friendly Chinese error
        final class DownloadFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var called = false
            func mark() { lock.withLock { called = true } }
            var wasCalled: Bool { lock.withLock { called } }
        }
        let downloadFlag = DownloadFlag()
        let fullClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: work.appendingPathComponent("staging-full", isDirectory: true),
            reclaimableDirectories: [previousApp, learningCache, readingCache],
            dataLoader: { _ in fatalError("unused") },
            fileDownloader: { _, _ in
                downloadFlag.mark()
                fatalError("should not download when disk is full")
            },
            codeSignValidator: { _, _ in },
            availableDiskSpaceProvider: { _ in 12 * 1024 * 1024 }
        )

        do {
            _ = try await fullClient.downloadAndStage(
                manifest: manifest,
                expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
                currentVersion: "1.2.53",
                currentBuild: 97
            )
            Issue.record("Expected insufficientDiskSpace error")
        } catch let error as LauncherUpdateError {
            guard case let .insufficientDiskSpace(required, available) = error else {
                Issue.record("Expected .insufficientDiskSpace, got \(error)")
                return
            }
            #expect(required == LauncherUpdateClient.requiredBytesForDownloadAndStage(zipByteSize: manifest.byteSize))
            #expect(available == 12 * 1024 * 1024)
            #expect(error.localizedDescription.contains("设备磁盘空间不足"))
        }
        #expect(!downloadFlag.wasCalled)
        #expect(!fm.fileExists(atPath: learningCache.appendingPathComponent("book1.pdf").path))
        #expect(!fm.fileExists(atPath: readingCache.appendingPathComponent("book2.pdf").path))
        // Cache directories themselves remain intact (only children removed)
        #expect(fm.fileExists(atPath: learningCache.path))
        #expect(fm.fileExists(atPath: readingCache.path))

        // 3) ENOSPC detection during download & ditto stderr classification
        #expect(LauncherUpdateClient.isOutOfDiskSpaceError(POSIXError(.ENOSPC)))
        #expect(LauncherUpdateClient.isOutOfDiskSpaceError(CocoaError(.fileWriteOutOfSpace)))
        #expect(LauncherUpdateClient.isOutOfDiskSpaceMessage(
            "ditto: /Users/pang/Library/Caches/XiaoyaLauncher/Updates/stage-123/extracted/XiaoyaLauncher.app/Contents/MacOS/XiaoyaSupervisor: No space left on device\nditto: Couldn't read pkzip signature."
        ))

        let enospcClient = LauncherUpdateClient(
            pairing: pairing,
            stagingRoot: work.appendingPathComponent("staging-enospc", isDirectory: true),
            dataLoader: { _ in fatalError("unused") },
            fileDownloader: { _, _ in
                throw CocoaError(.fileWriteOutOfSpace)
            },
            codeSignValidator: { _, _ in },
            availableDiskSpaceProvider: { _ in 500 * 1024 * 1024 }
        )
        do {
            _ = try await enospcClient.downloadAndStage(
                manifest: manifest,
                expectedBundleIdentifier: "cn.pang.xiaoya.launcher",
                currentVersion: "1.2.53",
                currentBuild: 97
            )
            Issue.record("Expected insufficientDiskSpace when downloader hits ENOSPC")
        } catch let error as LauncherUpdateError {
            guard case .insufficientDiskSpace = error else {
                Issue.record("Expected .insufficientDiskSpace, got \(error)")
                return
            }
        }
    }
}
