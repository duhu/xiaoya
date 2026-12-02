import Foundation
import Security

public enum CodeSignVerificationError: Error, Sendable, Equatable {
    case invalidPath
    case staticCodeCreationFailed(OSStatus)
    case requirementInvalid(OSStatus)
    case signatureInvalid(OSStatus)
    case signingInfoUnavailable(OSStatus)
    case bundleIdentifierMismatch(expected: String, actual: String?)
    case teamIdentifierMismatch(expected: String, actual: String?)
}

public struct StaticCodeIdentity: Sendable, Equatable {
    public let bundleIdentifier: String?
    public let teamIdentifier: String?
    public let isAdHocSigned: Bool

    public init(bundleIdentifier: String?, teamIdentifier: String?, isAdHocSigned: Bool) {
        self.bundleIdentifier = bundleIdentifier
        self.teamIdentifier = teamIdentifier
        self.isAdHocSigned = isAdHocSigned
    }
}

/// Public-API macOS code-signing verifier for XPC peer requirements (`NSXPCConnection.setCodeSigningRequirement`)
/// and static `.app` bundle validation before `XiaoyaSupervisor` launches `XiaoyaLauncher.app`.
public enum CodeSignVerifier {
    /// Builds a Security requirement string suitable for `NSXPCConnection.setCodeSigningRequirement(_:)`.
    /// When `teamIdentifier` is provided (Release builds), enforces Apple-rooted Developer ID / Mac App cert + Team ID.
    /// When `teamIdentifier` is nil (local ad-hoc Dev builds), enforces exact code signing identifier.
    public static func xpcRequirementString(
        bundleIdentifier: String,
        teamIdentifier: String? = nil
    ) -> String {
        let escapedId = escapeForRequirement(bundleIdentifier)
        if let team = teamIdentifier, !team.isEmpty {
            let escapedTeam = escapeForRequirement(team)
            return "identifier \"\(escapedId)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(escapedTeam)\""
        }
        return "identifier \"\(escapedId)\""
    }

    /// Reads static signing identity of a binary or `.app` bundle on disk.
    public static func inspectStaticCode(at url: URL) throws(CodeSignVerificationError) -> StaticCodeIdentity {
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(canonical as CFURL, [], &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            throw .staticCodeCreationFailed(createStatus)
        }

        var infoCF: CFDictionary?
        let infoStatus = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &infoCF
        )
        guard infoStatus == errSecSuccess, let info = infoCF as? [String: Any] else {
            throw .signingInfoUnavailable(infoStatus)
        }

        let identifier = info[kSecCodeInfoIdentifier as String] as? String
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        let flagsRaw = info[kSecCodeInfoFlags as String] as? UInt32 ?? 0
        let isAdHoc = (flagsRaw & SecCodeSignatureFlags.adhoc.rawValue) != 0
        return StaticCodeIdentity(bundleIdentifier: identifier, teamIdentifier: team, isAdHocSigned: isAdHoc)
    }

    /// Validates that an on-disk `.app` bundle or executable has a valid signature matching the expected identity.
    public static func verifyStaticBundle(
        at url: URL,
        expectedBundleId: String,
        requiredTeamId: String? = nil,
        requireStrictValidation: Bool = false
    ) throws(CodeSignVerificationError) -> StaticCodeIdentity {
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath()
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(canonical as CFURL, [], &staticCode)
        guard createStatus == errSecSuccess, let staticCode else {
            throw .staticCodeCreationFailed(createStatus)
        }

        let reqString = xpcRequirementString(bundleIdentifier: expectedBundleId, teamIdentifier: requiredTeamId)
        var requirement: SecRequirement?
        let reqStatus = SecRequirementCreateWithString(reqString as CFString, [], &requirement)
        guard reqStatus == errSecSuccess, let requirement else {
            throw .requirementInvalid(reqStatus)
        }

        let flags = requireStrictValidation ? SecCSFlags(rawValue: kSecCSStrictValidate) : []
        let checkStatus = SecStaticCodeCheckValidity(staticCode, flags, requirement)
        guard checkStatus == errSecSuccess else {
            throw .signatureInvalid(checkStatus)
        }

        let identity = try inspectStaticCode(at: canonical)
        guard identity.bundleIdentifier == expectedBundleId else {
            throw .bundleIdentifierMismatch(expected: expectedBundleId, actual: identity.bundleIdentifier)
        }
        if let requiredTeamId, !requiredTeamId.isEmpty, identity.teamIdentifier != requiredTeamId {
            throw .teamIdentifierMismatch(expected: requiredTeamId, actual: identity.teamIdentifier)
        }
        return identity
    }

    private static func escapeForRequirement(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
