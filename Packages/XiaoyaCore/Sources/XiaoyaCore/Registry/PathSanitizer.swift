import Foundation

public enum PathSanitizationError: Error, Sendable, Equatable {
    case emptyPath
    case containsNullByte
    case containsBackslash
    case absolutePathNotAllowed
    case traversalSegmentNotAllowed
    case invalidExtension(String)
    case escapedRootDirectory
}

public enum PathSanitizer {
    public static func validateRelativePath(
        _ rawPath: String,
        allowedExtensions: Set<String>? = nil
    ) throws(PathSanitizationError) -> String {
        guard !rawPath.isEmpty else { throw .emptyPath }
        if rawPath.unicodeScalars.contains("\0") { throw .containsNullByte }
        if rawPath.contains("\\") { throw .containsBackslash }
        if rawPath.hasPrefix("/") { throw .absolutePathNotAllowed }

        let decoded = rawPath.removingPercentEncoding ?? rawPath
        if decoded.unicodeScalars.contains("\0") { throw .containsNullByte }
        if decoded.contains("\\") { throw .containsBackslash }
        if decoded.hasPrefix("/") { throw .absolutePathNotAllowed }

        let segments = decoded.split(separator: "/", omittingEmptySubsequences: false)
        var cleaned: [String] = []
        for segment in segments {
            if segment.isEmpty || segment == "." {
                continue
            }
            if segment == ".." {
                throw .traversalSegmentNotAllowed
            }
            cleaned.append(String(segment))
        }

        guard !cleaned.isEmpty else { throw .emptyPath }
        let normalized = cleaned.joined(separator: "/")

        if let allowedExtensions {
            let ext = (normalized as NSString).pathExtension.lowercased()
            guard allowedExtensions.contains(ext) else {
                throw .invalidExtension(ext)
            }
        }
        return normalized
    }

    /// Resolves `relativePath` inside `rootDirectory`, rejecting symlinks that escape `rootDirectory`.
    public static func resolveStrict(
        relativePath: String,
        within rootDirectory: URL,
        allowedExtensions: Set<String>? = nil
    ) throws(PathSanitizationError) -> URL {
        let normalized = try validateRelativePath(relativePath, allowedExtensions: allowedExtensions)
        let canonicalRoot = rootDirectory.standardizedFileURL.resolvingSymlinksInPath()
        let candidate = canonicalRoot.appendingPathComponent(normalized, isDirectory: false)
            .standardizedFileURL
            .resolvingSymlinksInPath()

        let rootPath = canonicalRoot.path
        let candidatePath = candidate.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard candidatePath == rootPath || candidatePath.hasPrefix(prefix) else {
            throw .escapedRootDirectory
        }
        return candidate
    }
}

public struct NormalizedOrigin: Sendable, Hashable, CustomStringConvertible {
    public let scheme: String
    public let host: String
    public let port: Int

    public var description: String {
        let isDefaultPort = (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        return isDefaultPort ? "\(scheme)://\(host)" : "\(scheme)://\(host):\(port)"
    }

    public init?(url: URL, requireHTTPS: Bool = true) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
            let rawScheme = components.scheme?.lowercased(),
            let rawHost = components.host?.lowercased(),
            !rawHost.isEmpty,
            components.user == nil,
            components.password == nil
        else {
            return nil
        }

        if requireHTTPS && rawScheme != "https" {
            return nil
        }

        let resolvedPort: Int
        if let explicitPort = components.port {
            guard (1...65535).contains(explicitPort) else { return nil }
            resolvedPort = explicitPort
        } else if rawScheme == "https" {
            resolvedPort = 443
        } else if rawScheme == "http" {
            resolvedPort = 80
        } else {
            return nil
        }

        self.scheme = rawScheme
        self.host = rawHost
        self.port = resolvedPort
    }

    public init?(originString: String, requireHTTPS: Bool = true) {
        guard let url = URL(string: originString) else { return nil }
        guard url.path.isEmpty || url.path == "/" else { return nil }
        guard url.query == nil && url.fragment == nil else { return nil }
        self.init(url: url, requireHTTPS: requireHTTPS)
    }
}
