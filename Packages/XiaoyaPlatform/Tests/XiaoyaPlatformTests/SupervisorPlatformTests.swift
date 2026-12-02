import Foundation
import Testing
@testable import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("M2 Supervisor XPC, CodeSignVerifier & Maintenance Persistence")
struct SupervisorPlatformTests {
    @Test("CodeSignVerifier builds strict XPC requirement strings for Dev and Release")
    func xpcRequirementStrings() {
        let devReq = CodeSignVerifier.xpcRequirementString(bundleIdentifier: "cn.pang.xiaoya.launcher")
        #expect(devReq == "identifier \"cn.pang.xiaoya.launcher\"")

        let releaseReq = CodeSignVerifier.xpcRequirementString(
            bundleIdentifier: "cn.pang.xiaoya.launcher",
            teamIdentifier: "TEAM123456"
        )
        #expect(releaseReq.contains("identifier \"cn.pang.xiaoya.launcher\""))
        #expect(releaseReq.contains("anchor apple generic"))
        #expect(releaseReq.contains("certificate leaf[subject.OU] = \"TEAM123456\""))
    }

    @Test("CodeSignVerifier inspects real signed macOS executable and rejects mismatched bundle ID")
    func staticCodeInspection() throws {
        let binURL = URL(fileURLWithPath: "/bin/ls")
        let identity = try CodeSignVerifier.inspectStaticCode(at: binURL)
        #expect(identity.bundleIdentifier == "com.apple.ls")
        #expect(identity.isAdHocSigned == false)

        // Matching identifier passes
        let verified = try CodeSignVerifier.verifyStaticBundle(
            at: binURL,
            expectedBundleId: "com.apple.ls",
            requiredTeamId: nil
        )
        #expect(verified.bundleIdentifier == "com.apple.ls")

        // Wrong bundle ID fails closed
        do {
            _ = try CodeSignVerifier.verifyStaticBundle(
                at: binURL,
                expectedBundleId: "cn.pang.xiaoya.launcher",
                requiredTeamId: nil
            )
            Issue.record("Expected signature mismatch error for wrong bundle ID")
        } catch {
            // Expected CodeSignVerificationError
        }
    }

    @Test("Peer trust prefers signed configuration, then the local Team ID, and denies Ad-Hoc Release by default")
    func peerTrustResolution() {
        let teamIdKey = CodeSignVerifier.infoPlistTeamIdKey
        let optInKey = CodeSignVerifier.infoPlistAllowAdHocReleaseKey
        let signed = StaticCodeIdentity(bundleIdentifier: "helper", teamIdentifier: "TEAM123456", isAdHocSigned: false)
        let adHoc = StaticCodeIdentity(bundleIdentifier: "helper", teamIdentifier: nil, isAdHocSigned: true)
        #expect(CodeSignVerifier.resolvePeerTrust(
            infoDictionary: [teamIdKey: " TEAM987654 "], selfIdentity: signed, isDebugBuild: false
        ) == .requireTeam("TEAM987654"))
        #expect(CodeSignVerifier.resolvePeerTrust(
            infoDictionary: [teamIdKey: "$(XIAOYA_REQUIRED_TEAM_ID)"], selfIdentity: signed, isDebugBuild: false
        ) == .requireTeam("TEAM123456"))
        #expect(CodeSignVerifier.resolvePeerTrust(
            infoDictionary: [:], selfIdentity: adHoc, isDebugBuild: true
        ) == .allowAdHocIdentifierOnly)
        let rejected = CodeSignVerifier.resolvePeerTrust(infoDictionary: [:], selfIdentity: adHoc, isDebugBuild: false)
        #expect(rejected == .rejectUntrustedReleaseBuild)
        #expect(CodeSignVerifier.xpcRequirementString(bundleIdentifier: "helper", trust: rejected) == nil)
        #expect(CodeSignVerifier.resolvePeerTrust(
            infoDictionary: [optInKey: "1"], selfIdentity: adHoc, isDebugBuild: false
        ) == .allowAdHocIdentifierOnly)
    }

    @Test("Running code verification uses the process signing identifier")
    func runningIdentityVerification() throws {
        let ownIdentifier = try #require(CodeSignVerifier.inspectSelfCode()?.bundleIdentifier)
        let pid = ProcessInfo.processInfo.processIdentifier
        try CodeSignVerifier.verifyRunningProcess(pid: pid, expectedBundleId: ownIdentifier, trust: .allowAdHocIdentifierOnly)
        #expect(throws: CodeSignVerificationError.self) {
            try CodeSignVerifier.verifyRunningProcess(pid: pid, expectedBundleId: "unexpected.identifier", trust: .allowAdHocIdentifierOnly)
        }
    }

    @Test("MaintenanceStateFileStore atomically persists, reloads, and clears records")
    func maintenanceFileStoreRoundTrip() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-maint-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let store = MaintenanceStateFileStore(fileURL: dir.appendingPathComponent("supervisor-maintenance.json"))
        #expect(store.load() == nil)

        let sessionId = GuiSessionIdentifier.currentSessionId()
        let record = MaintenanceRecord(
            guiSessionId: sessionId,
            operationId: "op-test-1",
            reason: "parent_exit",
            enteredAt: Date(timeIntervalSince1970: 1_764_660_000)
        )
        try store.save(record)

        let reloaded = store.load()
        #expect(reloaded == record)

        try store.save(nil)
        #expect(store.load() == nil)
    }
}
