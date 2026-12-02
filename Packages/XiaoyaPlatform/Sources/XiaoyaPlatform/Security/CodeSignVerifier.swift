import Foundation
import Security

public enum CodeSignVerificationError: Error, Sendable, Equatable {
    case invalidPath
    case untrustedReleaseSigningConfiguration
    case staticCodeCreationFailed(OSStatus)
    case runningCodeLookupFailed(OSStatus)
    case requirementInvalid(OSStatus)
    case signatureInvalid(OSStatus)
    case signingInfoUnavailable(OSStatus)
    case bundleIdentifierMismatch(expected: String, actual: String?)
    case teamIdentifierMismatch(expected: String, actual: String?)
}

public enum SigningTrustResolution: Sendable, Equatable {
    case requireTeam(String)
    case allowAdHocIdentifierOnly
    case rejectUntrustedReleaseBuild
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
    public static let infoPlistTeamIdKey = "XiaoyaRequiredTeamIdentifier"
    public static let infoPlistAllowAdHocReleaseKey = "XiaoyaAllowAdHocRelease"

    public static var isCompileTimeDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// Inspects the running process's own code signature (`SecCodeCopySelf`) to auto-derive Team ID.
    public static func inspectSelfCode() -> StaticCodeIdentity? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode else {
            return nil
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(selfCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return nil
        }
        var infoCF: CFDictionary?
        let infoStatus = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &infoCF
        )
        guard infoStatus == errSecSuccess, let info = infoCF as? [String: Any] else {
            return nil
        }
        let identifier = info[kSecCodeInfoIdentifier as String] as? String
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        let flagsRaw = info[kSecCodeInfoFlags as String] as? UInt32 ?? 0
        let isAdHoc = (flagsRaw & SecCodeSignatureFlags.adhoc.rawValue) != 0
        return StaticCodeIdentity(bundleIdentifier: identifier, teamIdentifier: team, isAdHocSigned: isAdHoc)
    }

    /// Resolves XPC and bundle code-signing trust policy without reading untrusted environment variables:
    /// 1. Explicit `XiaoyaRequiredTeamIdentifier` in signed `Info.plist`;
    /// 2. Auto-derived `teamIdentifier` from the current binary's own Apple signature;
    /// 3. Ad-hoc identifier-only allowed in `DEBUG` builds, or in Release ONLY if `XiaoyaAllowAdHocRelease` is explicitly enabled at build time.
    public static func resolvePeerTrust(
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
        selfIdentity: StaticCodeIdentity? = CodeSignVerifier.inspectSelfCode(),
        isDebugBuild: Bool = CodeSignVerifier.isCompileTimeDebugBuild
    ) -> SigningTrustResolution {
        if let rawExplicit = infoDictionary?[infoPlistTeamIdKey] as? String {
            let trimmed = rawExplicit.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.hasPrefix("$(") {
                return .requireTeam(trimmed)
            }
        }
        if let selfTeam = selfIdentity?.teamIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selfTeam.isEmpty {
            return .requireTeam(selfTeam)
        }
        if isDebugBuild {
            return .allowAdHocIdentifierOnly
        }
        if let allowRaw = infoDictionary?[infoPlistAllowAdHocReleaseKey] {
            if let boolVal = allowRaw as? Bool, boolVal {
                return .allowAdHocIdentifierOnly
            }
            if let strVal = (allowRaw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               strVal == "1" || strVal == "true" || strVal == "yes" {
                return .allowAdHocIdentifierOnly
            }
        }
        return .rejectUntrustedReleaseBuild
    }

    /// Builds a Security requirement string for `SigningTrustResolution`, returning `nil` when trust is rejected.
    public static func xpcRequirementString(
        bundleIdentifier: String,
        trust: SigningTrustResolution
    ) -> String? {
        switch trust {
        case let .requireTeam(team):
            return xpcRequirementString(bundleIdentifier: bundleIdentifier, teamIdentifier: team)
        case .allowAdHocIdentifierOnly:
            return xpcRequirementString(bundleIdentifier: bundleIdentifier, teamIdentifier: nil)
        case .rejectUntrustedReleaseBuild:
            return nil
        }
    }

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

    /// Validates an on-disk `.app` bundle or executable against a resolved `SigningTrustResolution`.
    public static func verifyStaticBundle(
        at url: URL,
        expectedBundleId: String,
        trust: SigningTrustResolution
    ) throws(CodeSignVerificationError) -> StaticCodeIdentity {
        switch trust {
        case let .requireTeam(team):
            return try verifyStaticBundle(
                at: url,
                expectedBundleId: expectedBundleId,
                requiredTeamId: team,
                requireStrictValidation: true
            )
        case .allowAdHocIdentifierOnly:
            return try verifyStaticBundle(
                at: url,
                expectedBundleId: expectedBundleId,
                requiredTeamId: nil,
                requireStrictValidation: false
            )
        case .rejectUntrustedReleaseBuild:
            throw .untrustedReleaseSigningConfiguration
        }
    }

    /// Verifies the identity of the running process, including when attaching after a helper restart.
    public static func verifyRunningProcess(
        pid: pid_t,
        expectedBundleId: String,
        trust: SigningTrustResolution
    ) throws(CodeSignVerificationError) {
        guard let description = xpcRequirementString(bundleIdentifier: expectedBundleId, trust: trust) else {
            throw .untrustedReleaseSigningConfiguration
        }
        let requirement = try makeRequirement(description)
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        var code: SecCode?
        let lookupStatus = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
        guard lookupStatus == errSecSuccess, let code else {
            throw .runningCodeLookupFailed(lookupStatus)
        }
        let status = SecCodeCheckValidity(code, [], requirement)
        guard status == errSecSuccess else {
            throw .signatureInvalid(status)
        }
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
        let requirement = try makeRequirement(reqString)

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

    private static func makeRequirement(_ description: String) throws(CodeSignVerificationError) -> SecRequirement {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString(description as CFString, [], &requirement)
        guard status == errSecSuccess, let requirement else {
            throw .requirementInvalid(status)
        }
        return requirement
    }

    private static func escapeForRequirement(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
