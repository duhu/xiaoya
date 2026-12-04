import CryptoKit
import Foundation
import Network
import XiaoyaCore

/// Per-app loopback runtime endpoint bound strictly to `127.0.0.1:<port>` so controlled web apps
/// run in a true W3C Secure Context (`window.isSecureContext === true`) with stable per-app origin.
public struct LoopbackAppEndpoint: Sendable, Equatable {
    public let appId: String
    public let port: UInt16
    public let authCookieName: String
    public let authToken: String

    public init(appId: String, port: UInt16, authCookieName: String, authToken: String) {
        self.appId = appId
        self.port = port
        self.authCookieName = authCookieName
        self.authToken = authToken
    }

    public func entryURL(path: String) -> URL {
        let clean = path.hasPrefix("/") ? path : "/" + path
        return URL(string: "http://127.0.0.1:\(port)\(clean)")!
    }

    public func makeHTTPCookie() -> HTTPCookie? {
        let headerValue = "\(authCookieName)=\(authToken); Path=/; HttpOnly; SameSite=Strict"
        guard let originURL = URL(string: "http://127.0.0.1:\(port)/") else { return nil }
        return HTTPCookie.cookies(
            withResponseHeaderFields: ["Set-Cookie": headerValue],
            for: originURL
        ).first
    }
}

public enum LoopbackAppServerError: Error, Sendable {
    case invalidAppId(String)
    case listenerStartFailed(String)
}

/// Pure testable HTTP/1.1 request parser, host/cookie validator, and response serializer
/// backing `LoopbackAppServer`.
public enum LoopbackHTTPCodec {
    public struct ParsedRequest: Sendable, Equatable {
        public let method: String
        public let targetPath: String
        public let headers: [String: String]
    }

    public static let maxHeaderBytes = 16 * 1024

    public static func preferredPort(forAppId appId: String) -> UInt16 {
        let normalized = appId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data(("xiaoya.loopback.port.v1:" + normalized).utf8))
        let bytes = Array(digest.prefix(2))
        let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
        return 41000 + (raw % 8000)
    }

    public static func cookieName(forAppId appId: String) -> String {
        let sanitized = appId.lowercased().map { ch -> Character in
            if ch.isASCII && (ch.isLetter || ch.isNumber) { return ch }
            return "_"
        }
        return "__xiaoya_gate_" + String(sanitized)
    }

    public static func generateRandomToken() -> String {
        let key = SymmetricKey(size: .bits256)
        return key.withUnsafeBytes { raw in
            raw.map { String(format: "%02x", $0) }.joined()
        }
    }

    public static func parseRequestHead(_ data: Data) -> ParsedRequest? {
        guard data.count <= maxHeaderBytes,
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        // Strip query/fragment cleanly while keeping raw path for SchemeAssetServer
        let pathOnly: String
        if let qIdx = rawTarget.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            pathOnly = String(rawTarget[..<qIdx])
        } else {
            pathOnly = rawTarget
        }
        guard pathOnly.hasPrefix("/") else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let existing = headers[key], key == "cookie" {
                headers[key] = existing + "; " + val
            } else {
                headers[key] = val
            }
        }

        return ParsedRequest(method: method, targetPath: pathOnly, headers: headers)
    }

    public static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8)
        let bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count {
            diff |= ab[i] ^ bb[i]
        }
        return diff == 0
    }

    public static func isAuthorized(
        request: ParsedRequest,
        endpoint: LoopbackAppEndpoint
    ) -> Bool {
        let expectedHost = "127.0.0.1:\(endpoint.port)"
        guard let hostHeader = request.headers["host"]?.lowercased(),
              hostHeader == expectedHost else {
            return false
        }
        guard let cookieHeader = request.headers["cookie"] else {
            return false
        }
        for pair in cookieHeader.split(separator: ";") {
            let trimmed = pair.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let name = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if name == endpoint.authCookieName && constantTimeEqual(value, endpoint.authToken) {
                return true
            }
        }
        return false
    }

    public static func handleRequest(
        _ request: ParsedRequest,
        endpoint: LoopbackAppEndpoint,
        assetServer: SchemeAssetServer
    ) -> SchemeHTTPResponse {
        guard request.method == "GET" || request.method == "HEAD" else {
            return SchemeHTTPResponse(
                statusCode: 405,
                headers: ["Content-Type": "text/plain; charset=utf-8", "Allow": "GET, HEAD"],
                body: Data()
            )
        }
        guard isAuthorized(request: request, endpoint: endpoint) else {
            return SchemeHTTPResponse(
                statusCode: 403,
                headers: [
                    "Content-Type": "text/plain; charset=utf-8",
                    "X-Content-Type-Options": "nosniff"
                ],
                body: Data()
            )
        }
        let decodedPath = request.targetPath.removingPercentEncoding ?? request.targetPath
        var components = URLComponents()
        components.scheme = XiaoyaCoreInfo.appScheme
        components.host = endpoint.appId
        components.path = decodedPath.isEmpty ? "/index.html" : decodedPath
        guard let mappedURL = components.url else {
            return SchemeHTTPResponse(
                statusCode: 400,
                headers: ["Content-Type": "text/plain; charset=utf-8"],
                body: Data()
            )
        }
        return assetServer.serve(url: mappedURL, method: request.method, rangeHeader: request.headers["range"])
    }

    public static func serializeResponse(_ response: SchemeHTTPResponse) -> Data {
        let reason: String
        switch response.statusCode {
        case 200: reason = "OK"
        case 206: reason = "Partial Content"
        case 400: reason = "Bad Request"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        case 416: reason = "Range Not Satisfiable"
        default: reason = "Error"
        }

        var head = "HTTP/1.1 \(response.statusCode) \(reason)\r\n"
        var hasContentLength = false
        for (key, value) in response.headers.sorted(by: { $0.key < $1.key }) {
            if key.lowercased() == "content-length" {
                hasContentLength = true
            }
            head += "\(key): \(value)\r\n"
        }
        if !hasContentLength {
            head += "Content-Length: \(response.body.count)\r\n"
        }
        head += "Connection: close\r\n\r\n"

        var output = Data(head.utf8)
        output.append(response.body)
        return output
    }
}

/// Manages per-app `127.0.0.1` loopback HTTP listeners backed by `SchemeAssetServer`.
public final class LoopbackAppServer: @unchecked Sendable {
    private var assetServer: SchemeAssetServer
    private let queue = DispatchQueue(label: "com.xiaoya.loopback-app-server", qos: .userInitiated)
    private let ioQueue = DispatchQueue(label: "com.xiaoya.loopback-app-server.io", qos: .userInitiated, attributes: .concurrent)
    private let requestReadTimeout: TimeInterval
    private let lock = NSLock()
    private var endpointsByAppId: [String: LoopbackAppEndpoint] = [:]
    private var listenersByAppId: [String: NWListener] = [:]

    public init(assetServer: SchemeAssetServer, requestReadTimeout: TimeInterval = 5.0) {
        self.assetServer = assetServer
        self.requestReadTimeout = max(0.5, requestReadTimeout)
    }

    deinit {
        stopAll()
    }

    public func updateAssetServer(_ newServer: SchemeAssetServer) {
        lock.lock()
        self.assetServer = newServer
        lock.unlock()
    }

    private func currentAssetServer() -> SchemeAssetServer {
        lock.lock()
        defer { lock.unlock() }
        return assetServer
    }

    public func stop(appId: String) {
        let key = appId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        let listener = listenersByAppId.removeValue(forKey: key)
        endpointsByAppId.removeValue(forKey: key)
        lock.unlock()
        listener?.cancel()
    }

    public func activeEndpointsSnapshot() -> [String: UInt16] {
        lock.lock()
        defer { lock.unlock() }
        return endpointsByAppId.mapValues(\.port)
    }

    public func endpoint(forAppId appId: String) -> LoopbackAppEndpoint? {
        let key = appId.lowercased()
        lock.lock()
        defer { lock.unlock() }
        return endpointsByAppId[key]
    }

    public func ensureEndpoint(forAppId appId: String) throws -> LoopbackAppEndpoint {
        let key = appId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else {
            throw LoopbackAppServerError.invalidAppId(appId)
        }

        lock.lock()
        if let existing = endpointsByAppId[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let preferred = LoopbackHTTPCodec.preferredPort(forAppId: key)
        var candidatePorts: [NWEndpoint.Port] = []
        for offset in 0..<16 {
            let candidate = preferred &+ UInt16(offset)
            if candidate >= 1024, let nwPort = NWEndpoint.Port(rawValue: candidate) {
                candidatePorts.append(nwPort)
            }
        }
        candidatePorts.append(.any)

        let cookieName = LoopbackHTTPCodec.cookieName(forAppId: key)
        let authToken = LoopbackHTTPCodec.generateRandomToken()
        let totalDeadline = DispatchTime.now() + .seconds(2)
        var lastError = "Failed to bind loopback port"
        for (index, port) in candidatePorts.enumerated() {
            let isFallbackAny = index == candidatePorts.count - 1
            if !isFallbackAny && DispatchTime.now() >= totalDeadline {
                continue
            }
            let attemptTimeout: TimeInterval = isFallbackAny ? 0.5 : 0.35
            do {
                let (listener, endpoint) = try startListener(
                    appId: key,
                    port: port,
                    cookieName: cookieName,
                    authToken: authToken,
                    timeout: attemptTimeout
                )

                lock.lock()
                if let raced = endpointsByAppId[key] {
                    lock.unlock()
                    listener.cancel()
                    return raced
                }
                endpointsByAppId[key] = endpoint
                listenersByAppId[key] = listener
                lock.unlock()
                return endpoint
            } catch {
                lastError = String(describing: error)
            }
        }

        throw LoopbackAppServerError.listenerStartFailed(lastError)
    }

    public func stopAll() {
        lock.lock()
        let listeners = Array(listenersByAppId.values)
        listenersByAppId.removeAll()
        endpointsByAppId.removeAll()
        lock.unlock()
        for listener in listeners {
            listener.cancel()
        }
    }

    private final class ListenerStartBox: @unchecked Sendable {
        private let lock = NSLock()
        private var resolved = false
        private var endpoint: LoopbackAppEndpoint?
        private var result: Result<LoopbackAppEndpoint, Error> = .failure(
            LoopbackAppServerError.listenerStartFailed("timeout")
        )

        func currentEndpoint() -> LoopbackAppEndpoint? {
            lock.lock()
            defer { lock.unlock() }
            return endpoint
        }

        func finishSuccess(_ ep: LoopbackAppEndpoint) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !resolved else { return false }
            resolved = true
            endpoint = ep
            result = .success(ep)
            return true
        }

        func finishFailure(_ error: Error) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !resolved else { return false }
            resolved = true
            result = .failure(error)
            return true
        }

        func finalResult() -> Result<LoopbackAppEndpoint, Error> {
            lock.lock()
            defer { lock.unlock() }
            return result
        }
    }

    private func startListener(
        appId: String,
        port: NWEndpoint.Port,
        cookieName: String,
        authToken: String,
        timeout: TimeInterval
    ) throws -> (NWListener, LoopbackAppEndpoint) {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)

        let listener = try NWListener(using: params)
        let semaphore = DispatchSemaphore(value: 0)
        let box = ListenerStartBox()

        listener.newConnectionHandler = { [weak self] connection in
            guard let self, let endpoint = box.currentEndpoint() else {
                connection.cancel()
                return
            }
            self.handleConnection(connection, endpoint: endpoint)
        }

        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if let actualPort = listener.port?.rawValue, actualPort > 0 {
                    let endpoint = LoopbackAppEndpoint(
                        appId: appId,
                        port: actualPort,
                        authCookieName: cookieName,
                        authToken: authToken
                    )
                    if box.finishSuccess(endpoint) {
                        semaphore.signal()
                    }
                }
            case let .failed(error):
                if box.finishFailure(error) {
                    semaphore.signal()
                }
            case .cancelled:
                if box.finishFailure(LoopbackAppServerError.listenerStartFailed("cancelled")) {
                    semaphore.signal()
                }
            default:
                break
            }
        }

        listener.start(queue: queue)
        let waited = semaphore.wait(timeout: .now() + timeout)
        if waited == .timedOut {
            listener.cancel()
            throw LoopbackAppServerError.listenerStartFailed("Timed out binding loopback listener for \(appId)")
        }

        switch box.finalResult() {
        case let .success(endpoint):
            return (listener, endpoint)
        case let .failure(error):
            listener.cancel()
            throw error
        }
    }

    private final class ConnectionReadTimer: @unchecked Sendable {
        private let lock = NSLock()
        private var workItem: DispatchWorkItem?

        init(queue: DispatchQueue, timeout: TimeInterval, onTimeout: @escaping @Sendable () -> Void) {
            let item = DispatchWorkItem(block: onTimeout)
            self.workItem = item
            queue.asyncAfter(deadline: .now() + timeout, execute: item)
        }

        func cancel() {
            lock.lock()
            let item = workItem
            workItem = nil
            lock.unlock()
            item?.cancel()
        }
    }

    private func handleConnection(_ connection: NWConnection, endpoint: LoopbackAppEndpoint) {
        connection.start(queue: queue)
        let readTimer = ConnectionReadTimer(queue: queue, timeout: requestReadTimeout) { [weak connection] in
            connection?.cancel()
        }
        receiveRequestHead(connection: connection, buffer: Data(), endpoint: endpoint, readTimer: readTimer)
    }

    private func receiveRequestHead(
        connection: NWConnection,
        buffer: Data,
        endpoint: LoopbackAppEndpoint,
        readTimer: ConnectionReadTimer
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: LoopbackHTTPCodec.maxHeaderBytes) { [weak self] data, _, isComplete, error in
            guard let self else {
                readTimer.cancel()
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty {
                accumulated.append(data)
            }

            let delimiter = Data("\r\n\r\n".utf8)
            if let range = accumulated.range(of: delimiter) {
                readTimer.cancel()
                let headData = accumulated.subdata(in: 0..<range.lowerBound)
                let serverSnapshot = self.currentAssetServer()
                self.ioQueue.async {
                    let response: SchemeHTTPResponse
                    if let parsed = LoopbackHTTPCodec.parseRequestHead(headData) {
                        response = LoopbackHTTPCodec.handleRequest(
                            parsed,
                            endpoint: endpoint,
                            assetServer: serverSnapshot
                        )
                    } else {
                        response = SchemeHTTPResponse(
                            statusCode: 400,
                            headers: ["Content-Type": "text/plain; charset=utf-8"],
                            body: Data()
                        )
                    }
                    let rawBytes = LoopbackHTTPCodec.serializeResponse(response)
                    connection.send(content: rawBytes, isComplete: true, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
                return
            }

            if accumulated.count >= LoopbackHTTPCodec.maxHeaderBytes || isComplete || error != nil {
                readTimer.cancel()
                connection.cancel()
                return
            }

            self.receiveRequestHead(connection: connection, buffer: accumulated, endpoint: endpoint, readTimer: readTimer)
        }
    }
}
