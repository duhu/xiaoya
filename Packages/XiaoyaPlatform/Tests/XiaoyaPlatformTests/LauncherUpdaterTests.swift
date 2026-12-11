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
}
