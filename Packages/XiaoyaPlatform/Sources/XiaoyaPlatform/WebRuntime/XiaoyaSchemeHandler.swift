import Foundation
import WebKit
import XiaoyaCore

public protocol AssetRootResolving: Sendable {
    /// Returns the canonical read-only root URL allowed for `(scheme, host)`, or `nil` if forbidden.
    func resolveRoot(forScheme scheme: String, host: String) -> URL?
}

public struct StaticAssetRootResolver: AssetRootResolving {
    private let homeRoot: URL
    private let appRootsById: [String: URL]
    private let isAppAllowed: @Sendable (String) -> Bool

    public init(
        homeRoot: URL,
        appRootsById: [String: URL],
        activeAppIdProvider: @escaping @Sendable () -> String?
    ) {
        self.homeRoot = homeRoot
        self.appRootsById = appRootsById
        self.isAppAllowed = { activeAppIdProvider() == $0 }
    }

    public init(
        homeRoot: URL,
        appRootsById: [String: URL],
        isAppAllowed: @escaping @Sendable (String) -> Bool
    ) {
        self.homeRoot = homeRoot
        self.appRootsById = appRootsById
        self.isAppAllowed = isAppAllowed
    }

    public func resolveRoot(forScheme scheme: String, host: String) -> URL? {
        switch scheme.lowercased() {
        case XiaoyaCoreInfo.launcherScheme:
            return host.lowercased() == XiaoyaCoreInfo.launcherHost ? homeRoot : nil
        case XiaoyaCoreInfo.appScheme:
            let appId = host.lowercased()
            // Allow active fullscreen app and currently mounted desktop live-app widgets to read their own roots.
            guard isAppAllowed(appId) else { return nil }
            return appRootsById[appId]
        default:
            return nil
        }
    }
}

public struct SchemeHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

/// Pure testable HTTP asset server backing `WKURLSchemeHandler`.
public struct SchemeAssetServer: Sendable {
    private let resolver: any AssetRootResolving
    private let iconRootsById: [String: URL]
    private let wallpapersRoot: URL?
    private let connectOriginsByAppId: [String: [String]]

    public static let mimeTypes: [String: String] = [
        "html": "text/html; charset=utf-8",
        "htm": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "mjs": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json; charset=utf-8",
        "svg": "image/svg+xml",
        "png": "image/png",
        "webp": "image/webp",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "woff2": "font/woff2",
        "ttf": "font/ttf",
        "wasm": "application/wasm",
        "pdf": "application/pdf",
        "mp4": "video/mp4",
        "mp3": "audio/mpeg",
        "wav": "audio/wav"
    ]

    public static let homeCSP =
        "default-src 'self'; img-src 'self' data: blob:; font-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'none'; frame-ancestors 'none'"

    public static let appCSP =
        "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self' blob:; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; font-src 'self'; connect-src 'self'; frame-ancestors 'none'"

    public static func appCSP(connectOrigins: [String]) -> String {
        guard !connectOrigins.isEmpty else { return appCSP }
        let connectSrc = (["'self'"] + connectOrigins).joined(separator: " ")
        return "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self' blob:; media-src 'self' blob:; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; font-src 'self'; connect-src \(connectSrc); frame-ancestors 'none'"
    }

    public init(
        resolver: any AssetRootResolving,
        iconRootsById: [String: URL] = [:],
        wallpapersRoot: URL? = nil,
        connectOriginsByAppId: [String: [String]] = [:]
    ) {
        self.resolver = resolver
        self.iconRootsById = iconRootsById
        self.wallpapersRoot = wallpapersRoot
        self.connectOriginsByAppId = connectOriginsByAppId
    }

    public func serve(
        url: URL,
        method: String = "GET",
        rangeHeader: String? = nil
    ) -> SchemeHTTPResponse {
        let upperMethod = method.uppercased()
        guard upperMethod == "GET" || upperMethod == "HEAD" else {
            return errorResponse(status: 405, message: "Method Not Allowed")
        }

        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            return errorResponse(status: 400, message: "Invalid URL")
        }

        let rawPath = url.path
        let trimmedRelPath = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        let relPath = trimmedRelPath.isEmpty ? "index.html" : trimmedRelPath

        // Special read-only mounts for launcher home:
        // 1) xiaoya-launcher://home/__icons/<appId>/<iconPath>
        // 2) xiaoya-launcher://home/__wallpapers/<fileName or staged/fileName>
        let resolvedRoot: URL
        let targetRelPath: String
        var allowedExtensions = Set(Self.mimeTypes.keys)
        if scheme == XiaoyaCoreInfo.launcherScheme && host == XiaoyaCoreInfo.launcherHost && relPath.hasPrefix("__icons/") {
            let suffix = String(relPath.dropFirst("__icons/".count))
            let parts = suffix.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let iconRoot = iconRootsById[String(parts[0])] else {
                return errorResponse(status: 404, message: "Not Found")
            }
            resolvedRoot = iconRoot
            targetRelPath = String(parts[1])
        } else if scheme == XiaoyaCoreInfo.launcherScheme && host == XiaoyaCoreInfo.launcherHost && relPath.hasPrefix("__wallpapers/") {
            guard let wallpapersRoot else {
                return errorResponse(status: 404, message: "Not Found")
            }
            resolvedRoot = wallpapersRoot
            targetRelPath = String(relPath.dropFirst("__wallpapers/".count))
            allowedExtensions = DesktopCatalog.allowedCustomWallpaperExtensions
        } else {
            guard let root = resolver.resolveRoot(forScheme: scheme, host: host) else {
                return errorResponse(status: 403, message: "Forbidden")
            }
            resolvedRoot = root
            targetRelPath = relPath
        }

        let fileURL: URL
        do {
            fileURL = try PathSanitizer.resolveStrict(
                relativePath: targetRelPath,
                within: resolvedRoot,
                allowedExtensions: allowedExtensions
            )
        } catch {
            return errorResponse(status: 403, message: "Forbidden")
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir), !isDir.boolValue else {
            return errorResponse(status: 404, message: "Not Found")
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        } catch {
            return errorResponse(status: 500, message: "Read Error")
        }

        let ext = fileURL.pathExtension.lowercased()
        let contentType = Self.mimeTypes[ext] ?? "application/octet-stream"
        let csp = (scheme == XiaoyaCoreInfo.launcherScheme)
            ? Self.homeCSP
            : Self.appCSP(connectOrigins: connectOriginsByAppId[host] ?? [])

        var headers: [String: String] = [
            "Content-Type": contentType,
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "no-store",
            "Accept-Ranges": "bytes",
            "Content-Security-Policy": csp
        ]

        if let rangeHeader, let byteRange = Self.parseByteRange(rangeHeader, totalLength: data.count) {
            if byteRange.isUnsatisfiable {
                headers["Content-Range"] = "bytes */\(data.count)"
                headers["Content-Length"] = "0"
                return SchemeHTTPResponse(statusCode: 416, headers: headers, body: Data())
            }
            let slice = data.subdata(in: byteRange.start..<(byteRange.end + 1))
            headers["Content-Range"] = "bytes \(byteRange.start)-\(byteRange.end)/\(data.count)"
            headers["Content-Length"] = "\(slice.count)"
            return SchemeHTTPResponse(
                statusCode: 206,
                headers: headers,
                body: upperMethod == "HEAD" ? Data() : slice
            )
        }

        headers["Content-Length"] = "\(data.count)"
        return SchemeHTTPResponse(
            statusCode: 200,
            headers: headers,
            body: upperMethod == "HEAD" ? Data() : data
        )
    }

    private func errorResponse(status: Int, message: String) -> SchemeHTTPResponse {
        let body = Data(message.utf8)
        return SchemeHTTPResponse(
            statusCode: status,
            headers: [
                "Content-Type": "text/plain; charset=utf-8",
                "X-Content-Type-Options": "nosniff",
                "Cache-Control": "no-store",
                "Content-Length": "\(body.count)"
            ],
            body: body
        )
    }

    private struct ParsedByteRange {
        let start: Int
        let end: Int
        let isUnsatisfiable: Bool
    }

    private static func parseByteRange(_ header: String, totalLength: Int) -> ParsedByteRange? {
        guard totalLength > 0 else {
            return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
        }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = String(trimmed.dropFirst("bytes=".count))
        // Multi-range not needed in M0; ignore comma ranges and serve full body.
        guard !spec.contains(",") else { return nil }
        let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let startPart = parts[0].trimmingCharacters(in: .whitespaces)
        let endPart = parts[1].trimmingCharacters(in: .whitespaces)

        if startPart.isEmpty {
            // Suffix range: bytes=-N
            guard let suffix = Int(endPart), suffix > 0 else {
                return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
            }
            let start = max(0, totalLength - suffix)
            return ParsedByteRange(start: start, end: totalLength - 1, isUnsatisfiable: false)
        }

        guard let start = Int(startPart), start >= 0 else {
            return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
        }
        if start >= totalLength {
            return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
        }

        let end: Int
        if endPart.isEmpty {
            end = totalLength - 1
        } else if let parsedEnd = Int(endPart) {
            guard parsedEnd >= start else {
                return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
            }
            end = min(parsedEnd, totalLength - 1)
        } else {
            return ParsedByteRange(start: 0, end: 0, isUnsatisfiable: true)
        }
        return ParsedByteRange(start: start, end: end, isUnsatisfiable: false)
    }
}

final class SchemeTaskToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled: Bool = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func markCancelled() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

final class SchemeTaskRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var activeTokens: [ObjectIdentifier: SchemeTaskToken] = [:]

    var activeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return activeTokens.count
    }

    func register(_ taskId: ObjectIdentifier) -> SchemeTaskToken {
        let token = SchemeTaskToken()
        lock.lock()
        activeTokens[taskId] = token
        lock.unlock()
        return token
    }

    func cancelAndRemove(_ taskId: ObjectIdentifier) {
        lock.lock()
        let token = activeTokens.removeValue(forKey: taskId)
        lock.unlock()
        token?.markCancelled()
    }

    /// Removes `token` only if it is still the registered instance for `taskId` (immune to ABA pointer reuse).
    func finishAndCheckActive(_ taskId: ObjectIdentifier, expectedToken: SchemeTaskToken) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if expectedToken.isCancelled {
            if activeTokens[taskId] === expectedToken {
                activeTokens.removeValue(forKey: taskId)
            }
            return false
        }
        if activeTokens[taskId] === expectedToken {
            activeTokens.removeValue(forKey: taskId)
            return true
        }
        return false
    }
}

/// `WKURLSchemeHandler` bridge dispatching file reads off the main thread with safe cancellation.
public final class XiaoyaSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let serverLock = NSLock()
    private var server: SchemeAssetServer
    private let queue = DispatchQueue(label: "cn.pang.xiaoya.scheme-handler", qos: .userInitiated)
    let taskRegistry = SchemeTaskRegistry()

    public init(server: SchemeAssetServer) {
        self.server = server
        super.init()
    }

    public func updateServer(_ newServer: SchemeAssetServer) {
        serverLock.lock()
        self.server = newServer
        serverLock.unlock()
    }

    private func currentServer() -> SchemeAssetServer {
        serverLock.lock()
        defer { serverLock.unlock() }
        return server
    }

    public func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let request = urlSchemeTask.request
        guard let url = request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let taskId = ObjectIdentifier(urlSchemeTask as AnyObject)
        let token = taskRegistry.register(taskId)
        let method = request.httpMethod ?? "GET"
        let range = request.value(forHTTPHeaderField: "Range")
        let server = self.currentServer()
        let registry = self.taskRegistry

        nonisolated(unsafe) let task = urlSchemeTask
        queue.async {
            guard !token.isCancelled else { return }
            let result = server.serve(url: url, method: method, rangeHeader: range)
            DispatchQueue.main.async {
                guard registry.finishAndCheckActive(taskId, expectedToken: token) else { return }
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: result.statusCode,
                    httpVersion: "HTTP/1.1",
                    headerFields: result.headers
                ) ?? URLResponse(
                    url: url,
                    mimeType: result.headers["Content-Type"],
                    expectedContentLength: result.body.count,
                    textEncodingName: "utf-8"
                )
                task.didReceive(response)
                if !result.body.isEmpty {
                    task.didReceive(result.body)
                }
                task.didFinish()
            }
        }
    }

    public func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        taskRegistry.cancelAndRemove(ObjectIdentifier(urlSchemeTask as AnyObject))
    }
}
