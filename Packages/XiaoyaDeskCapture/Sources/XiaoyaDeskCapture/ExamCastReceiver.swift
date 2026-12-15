import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import ImageIO
import Network

// MARK: - LAN Network & QR Utilities for Exam Scan-Cast

public enum ExamCastNetworkHelper {
    /// Returns the primary physical LAN IPv4 address (prefers en0/en1/en* and filters out
    /// VPN/proxy virtual interfaces such as utun/Tailscale 100.64.0.0/10 and Shadowrocket 198.18.0.0/15).
    public static func primaryLANIPv4() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else {
            return "127.0.0.1"
        }
        defer { freeifaddrs(ifaddr) }

        var best: (score: Int, ip: String)?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  (flags & IFF_POINTOPOINT) == 0,
                  let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }
            let name = String(cString: current.pointee.ifa_name)
            if isVirtualInterface(name) { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(decoding: hostname.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self)
            if isLinkLocalOrTunnelIP(ip) { continue }

            let score: Int
            if name == "en0" {
                score = 100
            } else if name == "en1" {
                score = 90
            } else if name.hasPrefix("en") {
                score = 80
            } else {
                score = 20
            }
            if best == nil || score > best!.score {
                best = (score, ip)
            }
        }
        return best?.ip ?? "127.0.0.1"
    }

    private static func isVirtualInterface(_ name: String) -> Bool {
        let prefixes = ["utun", "awdl", "llw", "bridge", "anpi", "ap", "gif", "stf", "lo", "vmnet", "vmenet", "feth"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    private static func isLinkLocalOrTunnelIP(_ ip: String) -> Bool {
        if ip.hasPrefix("169.254.") || ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") || ip.hasPrefix("127.") {
            return true
        }
        // Filter RFC 6598 CGNAT / Tailscale 100.64.0.0/10
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1]) {
            return true
        }
        return false
    }

    private static let sharedQRContext = CIContext(options: [.useSoftwareRenderer: true])

    public static func makeQRCodeCGImage(from text: String, size: CGFloat = 200) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaleX = size / max(1, output.extent.width)
        let scaleY = size / max(1, output.extent.height)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        return sharedQRContext.createCGImage(scaled, from: scaled.extent)
    }

    public static func makeQRCodeImage(from text: String, size: CGFloat = 200) -> NSImage? {
        guard let cgImage = makeQRCodeCGImage(from: text, size: size) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }
}

// MARK: - Native LAN Exam Scan-Cast Receiver Server (Port 19821)

/// Zero-dependency Network.framework LAN receiver dedicated to the ExamCrop workbench.
/// Lets parents scan a QR code on Android/iOS (no app install) to shoot or pick multi-page exam photos directly into the workbench.
public final class ExamCastLANServer: @unchecked Sendable {
    public static let defaultPort: UInt16 = 19821
    static let maxFrameBytes: Int = 20 * 1024 * 1024
    private static let maxHeaderBytes = 32 * 1024

    private let queue = DispatchQueue(label: "cn.pang.xiaoya.exam-crop.cast-server", qos: .userInitiated)
    private let commandLock = NSLock()
    private var captureCommandSeq: Int = 0
    private var controlCommandSeq: Int = 0
    private var remoteRefocusSeq: Int = 0
    private var remoteTorch: Bool?
    private var remoteZoom: Double?
    private var debugFramesReceived: Int = 0
    private var debugLastMode: String = ""
    private var debugLastDevice: String = ""
    private var debugLastClientError: String = ""
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var _listenPort: UInt16

    var listenPort: UInt16 {
        commandLock.lock()
        defer { commandLock.unlock() }
        return _listenPort
    }

    private func setListenPort(_ port: UInt16) {
        commandLock.lock()
        _listenPort = port
        commandLock.unlock()
    }

    var onStateChanged: (@Sendable (Bool, UInt16, String) -> Void)?
    /// `(jpegData, deviceName, mode, resolutionLabel)` where mode is `"photo"`, `"live"`, `"usb-desk"`, or `"usb-capture"`.
    var onFrameReceived: (@Sendable (Data, String, String, String) -> Void)?
    var onClientDisconnected: (@Sendable () -> Void)?

    public func triggerRemoteCapture() -> Int {
        commandLock.lock()
        defer { commandLock.unlock() }
        captureCommandSeq += 1
        return captureCommandSeq
    }

    @discardableResult
    public func setRemoteTorch(_ enabled: Bool) -> Int {
        commandLock.lock()
        defer { commandLock.unlock() }
        remoteTorch = enabled
        controlCommandSeq += 1
        return controlCommandSeq
    }

    @discardableResult
    public func setRemoteZoom(_ factor: Double) -> Int {
        let clamped = factor.isFinite ? max(1.0, min(4.0, factor)) : 1.0
        commandLock.lock()
        defer { commandLock.unlock() }
        remoteZoom = clamped
        controlCommandSeq += 1
        return controlCommandSeq
    }

    @discardableResult
    public func triggerRemoteRefocus() -> Int {
        commandLock.lock()
        defer { commandLock.unlock() }
        remoteRefocusSeq += 1
        return remoteRefocusSeq
    }

    public func resetRemoteControls() {
        commandLock.lock()
        remoteTorch = nil
        remoteZoom = nil
        commandLock.unlock()
    }

    public func commandPayloadJSON() -> String {
        commandLock.lock()
        let seq = captureCommandSeq
        let controlSeq = controlCommandSeq
        let refocusSeq = remoteRefocusSeq
        let torch = remoteTorch
        let zoom = remoteZoom
        commandLock.unlock()

        var obj: [String: Any] = [
            "ok": true,
            "seq": seq,
            "controlSeq": controlSeq,
            "refocusSeq": refocusSeq,
        ]
        if let torch {
            obj["torch"] = torch
        }
        if let zoom {
            obj["zoom"] = (zoom * 100).rounded() / 100
        }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"ok\":true,\"seq\":\(seq)}"
        }
        return str
    }

    private func recordDebugFrame(mode: String, device: String) {
        commandLock.lock()
        debugFramesReceived += 1
        debugLastMode = mode
        debugLastDevice = device
        commandLock.unlock()
    }

    private func recordDebugError(_ message: String) {
        commandLock.lock()
        debugLastClientError = message
        commandLock.unlock()
    }

    private func debugSnapshotJSON() -> String {
        commandLock.lock()
        let count = debugFramesReceived
        let mode = debugLastMode
        let dev = debugLastDevice
        let err = debugLastClientError
        commandLock.unlock()
        let obj: [String: Any] = [
            "ok": true,
            "framesReceived": count,
            "lastMode": mode,
            "lastDevice": dev,
            "lastClientError": err,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"ok\":true}"
        }
        return str
    }

    public init(port: UInt16 = ExamCastLANServer.defaultPort) {
        self._listenPort = port
    }

    func start(address: String) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.listener != nil { return }
            self.tryBind(address: address, candidatePort: self.listenPort, attemptsRemaining: 5)
        }
    }

    private func tryBind(address: String, candidatePort: UInt16, attemptsRemaining: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidatePort) else {
            onStateChanged?(false, candidatePort, "局域网地址或端口无效")
            return
        }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            // Bind across all interfaces (0.0.0.0) so both LAN Wi-Fi QR and USB `adb reverse` (127.0.0.1) work simultaneously.
            let listener = try NWListener(using: params, on: nwPort)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    self.setListenPort(candidatePort)
                    self.onStateChanged?(true, candidatePort, "扫码拍卷就绪 (:\(candidatePort))")
                case let .failed(err):
                    self.stopOnQueue()
                    if attemptsRemaining > 1, candidatePort < 65000 {
                        self.tryBind(address: address, candidatePort: candidatePort + 1, attemptsRemaining: attemptsRemaining - 1)
                    } else {
                        self.onStateChanged?(false, candidatePort, "扫码接收服务启动失败：\(err.localizedDescription)")
                    }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                guard let self, let listener, self.listener === listener else {
                    connection.cancel()
                    return
                }
                self.handleConnection(connection)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            if attemptsRemaining > 1, candidatePort < 65000 {
                tryBind(address: address, candidatePort: candidatePort + 1, attemptsRemaining: attemptsRemaining - 1)
            } else {
                onStateChanged?(false, candidatePort, "无法监听端口 \(candidatePort)：\(error.localizedDescription)")
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    private func stopOnQueue() {
        listener?.cancel()
        listener = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
    }

    // MARK: - HTTP/1.1 Handling

    public enum ChunkedDecodeResult: Equatable, Sendable {
        case incomplete
        case complete(Data)
        case payloadTooLarge
        case malformed
    }

    private struct ParsedHTTPHeader {
        let method: String
        let path: String
        let headers: [String: String]
        let isChunked: Bool
        let contentLength: Int
    }

    private final class HTTPReceiveBuffer: @unchecked Sendable {
        var data = Data()
        var parsedHeader: ParsedHTTPHeader?
    }

    private func handleConnection(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                self?.connections.removeValue(forKey: id)?.cancel()
            default:
                break
            }
        }
        queue.asyncAfter(deadline: .now() + .seconds(20)) { [weak self, weak connection] in
            guard let connection, self?.connections[id] === connection else { return }
            connection.cancel()
        }
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, state: HTTPReceiveBuffer())
    }

    private func receiveHTTPRequest(on connection: NWConnection, state: HTTPReceiveBuffer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self, self.connections[ObjectIdentifier(connection)] != nil else {
                connection.cancel()
                return
            }
            if let chunk, !chunk.isEmpty {
                state.data.append(chunk)
            }

            if state.parsedHeader == nil {
                let separator = Data("\r\n\r\n".utf8)
                guard let headerRange = state.data.range(of: separator) else {
                    if isComplete || error != nil || state.data.count > Self.maxHeaderBytes {
                        connection.cancel()
                        return
                    }
                    self.receiveHTTPRequest(on: connection, state: state)
                    return
                }
                guard headerRange.lowerBound <= Self.maxHeaderBytes else {
                    connection.cancel()
                    return
                }
                let headerData = state.data.subdata(in: 0..<headerRange.lowerBound)
                let bodyRemainder = state.data.subdata(in: headerRange.upperBound..<state.data.endIndex)
                state.data = bodyRemainder

                let headerText = String(data: headerData, encoding: .utf8)
                    ?? String(data: headerData, encoding: .isoLatin1)
                    ?? ""
                let lines = headerText.components(separatedBy: "\r\n")
                let requestLine = lines.first ?? ""
                let parts = requestLine.split(separator: " ")
                let method = parts.count > 0 ? String(parts[0]) : "GET"
                let rawPath = parts.count > 1 ? String(parts[1]) : "/"
                let path = rawPath.components(separatedBy: "?").first ?? "/"

                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[key] = val
                    }
                }

                let isChunked = headers["transfer-encoding"]?.lowercased().contains("chunked") == true
                let contentLength: Int
                if isChunked {
                    contentLength = 0
                } else if let rawCL = headers["content-length"] {
                    guard let parsedCL = Int(rawCL), parsedCL >= 0 else {
                        self.sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Invalid content length\"}".utf8))
                        return
                    }
                    if parsedCL > Self.maxFrameBytes {
                        self.sendResponse(on: connection, status: "413 Payload Too Large", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Frame too large\"}".utf8))
                        return
                    }
                    contentLength = parsedCL
                } else if method == "POST" || method == "PUT" {
                    self.sendResponse(on: connection, status: "411 Length Required", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Content-Length required\"}".utf8))
                    return
                } else {
                    contentLength = 0
                }

                state.parsedHeader = ParsedHTTPHeader(
                    method: method,
                    path: path,
                    headers: headers,
                    isChunked: isChunked,
                    contentLength: contentLength
                )
            }

            guard let header = state.parsedHeader else {
                connection.cancel()
                return
            }

            if header.isChunked {
                switch Self.decodeChunkedBody(state.data, maxBytes: Self.maxFrameBytes) {
                case .complete(let body):
                    self.routeRequest(method: header.method, path: header.path, headers: header.headers, body: body, on: connection)
                case .payloadTooLarge:
                    self.sendResponse(on: connection, status: "413 Payload Too Large", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Frame too large\"}".utf8))
                case .malformed:
                    self.sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Malformed chunked body\"}".utf8))
                case .incomplete:
                    if isComplete || error != nil || state.data.count > Self.maxFrameBytes + 65536 {
                        connection.cancel()
                    } else {
                        self.receiveHTTPRequest(on: connection, state: state)
                    }
                }
                return
            }

            guard state.data.count >= header.contentLength else {
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receiveHTTPRequest(on: connection, state: state)
                }
                return
            }

            let body = state.data.count == header.contentLength
                ? state.data
                : state.data.subdata(in: 0..<header.contentLength)
            self.routeRequest(method: header.method, path: header.path, headers: header.headers, body: body, on: connection)
        }
    }

    public static func decodeChunkedBody(_ data: Data, maxBytes: Int) -> ChunkedDecodeResult {
        let crlf = Data("\r\n".utf8)
        let doubleCRLF = Data("\r\n\r\n".utf8)
        var offset = data.startIndex
        var output = Data()

        while true {
            guard let lineEnd = data.range(of: crlf, in: offset..<data.endIndex) else {
                return .incomplete
            }
            guard let sizeLine = String(data: data[offset..<lineEnd.lowerBound], encoding: .ascii) else {
                return .malformed
            }
            let hexPart = sizeLine.split(separator: ";", maxSplits: 1).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            guard !hexPart.isEmpty, let chunkSize = Int(hexPart, radix: 16), chunkSize >= 0 else {
                return .malformed
            }

            let chunkStart = lineEnd.upperBound
            if chunkSize == 0 {
                // Zero-length terminator chunk: followed immediately by CRLF or optional trailer lines ending in CRLF CRLF
                if data.endIndex - chunkStart >= 2, data[chunkStart..<(chunkStart + 2)] == crlf {
                    return .complete(output)
                }
                if data.range(of: doubleCRLF, in: chunkStart..<data.endIndex) != nil {
                    return .complete(output)
                }
                return .incomplete
            }

            if output.count + chunkSize > maxBytes {
                return .payloadTooLarge
            }
            guard data.endIndex - chunkStart >= chunkSize + 2 else {
                return .incomplete
            }
            let chunkEnd = chunkStart + chunkSize
            guard data[chunkEnd..<(chunkEnd + 2)] == crlf else {
                return .malformed
            }
            output.append(data[chunkStart..<chunkEnd])
            offset = chunkEnd + 2
        }
    }

    private func routeRequest(method: String, path: String, headers: [String: String], body: Data, on connection: NWConnection) {
        switch (method, path) {
        case ("GET", "/"), ("GET", "/scan"), ("GET", "/cast"):
            let html = Self.mobileExamScanHTML()
            sendResponse(on: connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))

        case ("GET", "/desk"):
            let html = Self.androidUSBDeskCamHTML()
            sendResponse(on: connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))

        case ("GET", "/api/scan/status"):
            let payload = "{\"ok\":true,\"receiver\":\"小芽试卷拍切\",\"port\":\(listenPort)}"
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(payload.utf8))

        case ("GET", "/api/desk/command"):
            let payload = commandPayloadJSON()
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(payload.utf8))

        case ("GET", "/api/desk/debug"):
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(debugSnapshotJSON().utf8))

        case ("POST", "/api/desk/log"):
            let msg = String(data: body, encoding: .utf8) ?? ""
            recordDebugError(msg)
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data("{\"ok\":true}".utf8))

        case ("POST", "/api/scan/frame"), ("POST", "/api/cast/frame"):
            guard !body.isEmpty else {
                sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Empty frame\"}".utf8))
                return
            }
            let rawDevice = headers["x-device-name"]?.removingPercentEncoding ?? "手机拍卷"
            let deviceName = rawDevice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "手机拍卷" : rawDevice
            let mode = (headers["x-cast-mode"] ?? "photo").lowercased()
            let resolution = headers["x-resolution"] ?? ""
            recordDebugFrame(mode: mode, device: deviceName)
            onFrameReceived?(body, deviceName, mode, resolution)
            let payload = commandPayloadJSON()
            sendResponse(on: connection, status: "200 OK", contentType: "application/json", body: Data(payload.utf8))

        case ("POST", "/api/scan/disconnect"), ("POST", "/api/cast/disconnect"):
            onClientDisconnected?()
            sendResponse(on: connection, status: "200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8))

        default:
            sendResponse(on: connection, status: "404 Not Found", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Not found\"}".utf8))
        }
    }

    private func sendResponse(on connection: NWConnection, status: String, contentType: String, body: Data) {
        let header =
            "HTTP/1.1 \(status)\r\n" +
            "Content-Type: \(contentType)\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Cache-Control: no-store\r\n" +
            "Connection: close\r\n\r\n"
        var packet = Data(header.utf8)
        packet.append(body)
        // Use graceful TCP FIN (.finalMessage + isComplete: true) and defer cancel so Wi-Fi clients
        // never get a premature TCP RST while draining the HTML/JSON payload.
        connection.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + .milliseconds(450)) {
                connection.cancel()
            }
        })
    }

    // MARK: - Mobile Zero-Install Exam Scanner Page

    private static func mobileExamScanHTML() -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no" />
          <title>小芽试卷拍切 · 手机连拍投屏</title>
          <style>
            :root { color-scheme: light; --accent: #1f7a5c; --bg: #f3f7f5; --card: #ffffff; --ink: #163028; }
            * { box-sizing: border-box; }
            body {
              margin: 0; padding: 18px 14px 32px;
              font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
              background: var(--bg); color: var(--ink);
              display: flex; flex-direction: column; align-items: center; gap: 14px;
            }
            .card {
              width: 100%; max-width: 440px; background: var(--card);
              border-radius: 22px; padding: 20px;
              box-shadow: 0 10px 30px rgba(22, 48, 40, 0.08);
            }
            h1 { margin: 0 0 6px; font-size: 20px; display: flex; align-items: center; gap: 8px; }
            .sub { margin: 0 0 16px; font-size: 13px; color: #5b7169; line-height: 1.5; }
            .btn-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
            button, .file-btn {
              display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6px;
              padding: 16px 12px; border-radius: 16px; border: 1.5px solid #d9e6e0;
              background: #f8fbf9; color: var(--ink); font-size: 14px; font-weight: 700;
              cursor: pointer; text-align: center; transition: transform .15s ease;
            }
            button:active, .file-btn:active { transform: scale(0.97); }
            .primary { background: var(--accent); color: #fff; border-color: var(--accent); grid-column: 1 / -1; padding: 20px 14px; font-size: 16px; }
            .danger { background: #fff1f0; color: #cf2e2e; border-color: #f6c8c8; grid-column: 1 / -1; }
            input[type=file] { display: none; }
            .status {
              margin-top: 14px; padding: 10px 12px; border-radius: 12px;
              background: #eef5f1; font-size: 13px; color: #255846; font-weight: 600;
            }
            .badge {
              display: inline-block; padding: 2px 8px; border-radius: 999px;
              background: #e1f3eb; color: #166549; font-size: 12px; font-weight: 700;
            }
            #preview { width: 100%; border-radius: 14px; margin-top: 12px; display: none; background: #111; }
            video { display: none; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>📄 小芽试卷拍切 <span id="counter" class="badge">已传 0 页</span></h1>
            <p class="sub">手机拍完试卷自动传到电脑三栏工作台，0.9 秒切原图框 + AI 去手写净题，支持连续拍正反多页。</p>
            <div class="btn-grid">
              <label class="file-btn primary">
                <span>📸 拍一张试卷（高清自动识别）</span>
                <input id="camInput" type="file" accept="image/*" capture="environment" />
              </label>
              <label id="albumBtn" class="file-btn">
                <span>🖼️ 相册多选试卷</span>
                <input id="imgInput" type="file" accept="image/*" multiple />
              </label>
              <button id="liveBtn">🎥 实时展台预览</button>
              <button id="stopBtn" class="danger" style="display:none;">停止实时展台</button>
            </div>
            <div id="status" class="status">已连接小芽工作台，点上方「拍一张试卷」即可开始</div>
            <img id="preview" alt="最近发送的试卷" />
            <video id="video" playsinline muted></video>
            <canvas id="canvas" style="display:none;"></canvas>
          </div>
          <script>
            const statusEl = document.getElementById('status');
            const counterEl = document.getElementById('counter');
            const previewEl = document.getElementById('preview');
            const camInput = document.getElementById('camInput');
            const imgInput = document.getElementById('imgInput');
            const albumBtn = document.getElementById('albumBtn');
            const liveBtn = document.getElementById('liveBtn');
            const stopBtn = document.getElementById('stopBtn');
            const video = document.getElementById('video');
            const canvas = document.getElementById('canvas');
            const deviceName = encodeURIComponent(navigator.userAgent.includes('Android') ? 'Android 手机' : (navigator.userAgent.includes('iPhone') ? 'iPhone' : '移动设备'));

            let sentPages = 0;
            let liveStream = null;
            let liveTimer = null;
            let sending = false;
            let lastPreviewObjectURL = null;

            if (!(window.isSecureContext && navigator.mediaDevices && navigator.mediaDevices.getUserMedia)) {
              liveBtn.style.display = 'none';
              albumBtn.style.gridColumn = '1 / -1';
            }

            function setStatus(msg) { statusEl.textContent = msg; }
            function bumpCounter() {
              sentPages += 1;
              counterEl.textContent = '已传 ' + sentPages + ' 页';
            }

            async function sendBlob(blob, mode) {
              const res = await fetch('/api/scan/frame', {
                method: 'POST',
                headers: {
                  'Content-Type': blob.type || 'image/jpeg',
                  'X-Device-Name': deviceName,
                  'X-Cast-Mode': mode
                },
                body: blob
              });
              return res.ok;
            }

            function compressImageFile(file) {
              return new Promise((resolve, reject) => {
                const url = URL.createObjectURL(file);
                const img = new Image();
                img.onload = () => {
                  const maxSide = 2000;
                  const scale = Math.min(1, maxSide / Math.max(img.width, img.height));
                  canvas.width = Math.round(img.width * scale);
                  canvas.height = Math.round(img.height * scale);
                  const ctx = canvas.getContext('2d');
                  ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
                  canvas.toBlob((blob) => {
                    URL.revokeObjectURL(url);
                    blob ? resolve(blob) : reject(new Error('encode failed'));
                  }, 'image/jpeg', 0.88);
                };
                img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('load failed')); };
                img.src = url;
              });
            }

            async function handleFiles(fileList) {
              const files = Array.from(fileList || []);
              if (!files.length) return;
              stopLive(false);
              for (let i = 0; i < files.length; i++) {
                setStatus('正在上传第 ' + (i + 1) + '/' + files.length + ' 页到工作台…');
                try {
                  const blob = await compressImageFile(files[i]);
                  if (lastPreviewObjectURL) { URL.revokeObjectURL(lastPreviewObjectURL); }
                  lastPreviewObjectURL = URL.createObjectURL(blob);
                  previewEl.src = lastPreviewObjectURL;
                  previewEl.style.display = 'block';
                  const ok = await sendBlob(blob, 'photo');
                  if (ok) {
                    bumpCounter();
                    setStatus('✅ 已传入第 ' + sentPages + ' 页（电脑正在并行切框与净题），可继续拍下一页');
                  } else {
                    setStatus('发送失败，请确认与电脑在同一 Wi-Fi');
                  }
                } catch (e) {
                  setStatus('读取图片失败：' + e.message);
                }
              }
              camInput.value = '';
              imgInput.value = '';
            }

            camInput.addEventListener('change', (e) => handleFiles(e.target.files));
            imgInput.addEventListener('change', (e) => handleFiles(e.target.files));

            liveBtn.addEventListener('click', async () => {
              if (liveStream) { stopLive(true); return; }
              if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
                setStatus('当前浏览器在 HTTP 下不支持实时展台，请直接点上方「拍一张试卷」（清晰度更高）');
                return;
              }
              try {
                liveStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1600 } }, audio: false });
                video.srcObject = liveStream;
                await video.play();
                liveBtn.textContent = '⏹ 停止展台';
                stopBtn.style.display = 'flex';
                setStatus('🔴 实时展台推流中…在电脑左栏点「定格并识别」即可切题');
                liveTimer = setInterval(() => {
                  if (sending || video.videoWidth === 0) return;
                  sending = true;
                  const maxW = 1440;
                  const s = Math.min(1, maxW / video.videoWidth);
                  canvas.width = Math.round(video.videoWidth * s);
                  canvas.height = Math.round(video.videoHeight * s);
                  canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
                  canvas.toBlob(async (blob) => {
                    if (blob) { await sendBlob(blob, 'live').catch(() => {}); }
                    sending = false;
                  }, 'image/jpeg', 0.74);
                }, 180);
              } catch (err) {
                setStatus('无法开启实时展台：' + err.message);
              }
            });

            async function stopLive(notifyServer) {
              if (liveTimer) { clearInterval(liveTimer); liveTimer = null; }
              if (liveStream) { liveStream.getTracks().forEach(t => t.stop()); liveStream = null; }
              liveBtn.textContent = '🎥 实时展台预览';
              stopBtn.style.display = 'none';
              if (notifyServer) {
                await fetch('/api/scan/disconnect', { method: 'POST' }).catch(() => {});
                setStatus('已停止实时展台');
              }
            }

            stopBtn.addEventListener('click', () => stopLive(true));
          </script>
        </body>
        </html>
        """
    }

    // MARK: - Android USB Fixed-Mount Desk Camera Page (`http://127.0.0.1:19821/desk`)

    private static func androidUSBDeskCamHTML() -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no" />
          <title>小芽 USB 高拍机位</title>
          <style>
            :root { color-scheme: dark; --accent: #22c55e; --bg: #0c0f12; --panel: #161b21; --ink: #f1f5f9; --muted: #94a3b8; }
            * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
            html, body { margin: 0; padding: 0; height: 100%; background: var(--bg); color: var(--ink); font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; overflow: hidden; }
            .wrap { display: flex; flex-direction: column; height: 100%; }
            .topbar { display: flex; align-items: center; justify-content: space-between; padding: 10px 14px; background: var(--panel); border-bottom: 1px solid rgba(255,255,255,0.08); gap: 8px; }
            .title { font-size: 15px; font-weight: 700; display: flex; align-items: center; gap: 7px; }
            .dot { width: 9px; height: 9px; border-radius: 50%; background: #f59e0b; display: inline-block; }
            .dot.live { background: var(--accent); box-shadow: 0 0 8px var(--accent); }
            .pill { font-size: 11px; padding: 3px 8px; border-radius: 999px; background: rgba(255,255,255,0.09); color: var(--muted); font-variant-numeric: tabular-nums; }
            .stage { position: relative; flex: 1; background: #000; display: flex; align-items: center; justify-content: center; overflow: hidden; }
            video { width: 100%; height: 100%; object-fit: contain; background: #000; }
            .start-overlay { position: absolute; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; background: rgba(12,15,18,0.88); padding: 24px; text-align: center; }
            .start-btn { background: var(--accent); color: #052e16; border: none; border-radius: 16px; padding: 16px 28px; font-size: 17px; font-weight: 800; cursor: pointer; }
            .flash { position: absolute; inset: 0; background: #fff; opacity: 0; pointer-events: none; transition: opacity 0.14s ease; }
            .flash.on { opacity: 0.75; }
            .controls { display: flex; align-items: center; justify-content: space-between; gap: 8px; padding: 12px 14px calc(12px + env(safe-area-inset-bottom)); background: var(--panel); border-top: 1px solid rgba(255,255,255,0.08); }
            button.ctl { background: rgba(255,255,255,0.10); color: var(--ink); border: 1px solid rgba(255,255,255,0.12); border-radius: 12px; padding: 10px 12px; font-size: 13px; font-weight: 600; cursor: pointer; }
            button.ctl.active { background: rgba(34,197,94,0.22); border-color: var(--accent); color: #86efac; }
            button.shutter { background: var(--accent); color: #052e16; border: none; border-radius: 999px; padding: 11px 22px; font-size: 14px; font-weight: 800; cursor: pointer; }
            .status-bar { font-size: 12px; color: var(--muted); padding: 6px 14px; background: #101419; display: flex; justify-content: space-between; }
            .dim-curtain { position: fixed; inset: 0; background: rgba(0,0,0,0.94); z-index: 99; display: none; flex-direction: column; align-items: center; justify-content: center; gap: 10px; color: rgba(255,255,255,0.45); font-size: 13px; }
            .dim-curtain.on { display: flex; }
          </style>
        </head>
        <body>
          <div class="wrap">
            <div class="topbar">
              <div class="title"><span id="dot" class="dot"></span> USB 高拍机位</div>
              <div style="display:flex;gap:6px;align-items:center;">
                <span id="resPill" class="pill">未连接</span>
                <span id="cntPill" class="pill">已拍 0 页</span>
              </div>
            </div>
            <div class="stage">
              <video id="video" autoplay playsinline muted></video>
              <div id="flash" class="flash"></div>
              <div id="startOverlay" class="start-overlay">
                <div style="font-size:15px;font-weight:700;">将手机固定在支架上对准试卷</div>
                <div style="font-size:12px;color:#94a3b8;max-width:280px;line-height:1.5;">通过 USB 直连 Mac 工作台，支持电脑按空格键远程触发后置高清对焦拍照</div>
                <button id="startBtn" class="start-btn">开启高拍镜头</button>
                <div id="errText" style="font-size:12px;color:#fca5a5;"></div>
              </div>
            </div>
            <div class="status-bar">
              <span id="statusText">等待开启摄像头…</span>
              <span id="fpsText"></span>
            </div>
            <div class="controls">
              <button id="dimBtn" class="ctl">暗屏省电</button>
              <button id="torchBtn" class="ctl" style="display:none;">补光灯</button>
              <button id="zoomBtn" class="ctl" style="display:none;">1.0×</button>
              <button id="shutterBtn" class="shutter">立即拍照</button>
            </div>
          </div>
          <div id="dimCurtain" class="dim-curtain">
            <div>🌙 USB 高拍机位运行中（防反光省电）</div>
            <div id="dimInfo" style="font-size:11px;">电脑按空格键可直接拍照 · 轻触屏幕唤醒画面</div>
          </div>
          <script>
            const video = document.getElementById('video');
            const startOverlay = document.getElementById('startOverlay');
            const startBtn = document.getElementById('startBtn');
            const errText = document.getElementById('errText');
            const dot = document.getElementById('dot');
            const resPill = document.getElementById('resPill');
            const cntPill = document.getElementById('cntPill');
            const statusText = document.getElementById('statusText');
            const fpsText = document.getElementById('fpsText');
            const flash = document.getElementById('flash');
            const dimBtn = document.getElementById('dimBtn');
            const dimCurtain = document.getElementById('dimCurtain');
            const dimInfo = document.getElementById('dimInfo');
            const torchBtn = document.getElementById('torchBtn');
            const zoomBtn = document.getElementById('zoomBtn');
            const shutterBtn = document.getElementById('shutterBtn');

            let stream = null;
            let videoTrack = null;
            let imageCapture = null;
            let running = false;
            let loopToken = 0;
            let capturingHighRes = false;
            let capturedCount = 0;
            let lastCommandSeq = -1;
            let lastControlSeq = -1;
            let lastRefocusSeq = -1;
            let torchOn = false;
            let zoomSteps = [1.0];
            let zoomIdx = 0;
            let wakeLock = null;
            let deviceLabel = 'Android USB 机位';

            const previewCanvas = document.createElement('canvas');
            const previewCtx = previewCanvas.getContext('2d');
            const fullCanvas = document.createElement('canvas');
            const fullCtx = fullCanvas.getContext('2d');

            function guessModel() {
              try {
                const p = new URLSearchParams(window.location.search).get('device');
                if (p && p.trim()) return p.trim() + ' (USB)';
              } catch (_) {}
              const ua = navigator.userAgent || '';
              const m = ua.match(/Android[^;]*;\\s*([^;)\\]]+)/i);
              if (m && m[1] && m[1].trim().length > 2) return m[1].trim() + ' (USB)';
              return 'Android USB 机位';
            }
            deviceLabel = guessModel();

            async function requestWakeLock() {
              try {
                if ('wakeLock' in navigator) {
                  wakeLock = await navigator.wakeLock.request('screen');
                }
              } catch (_) {}
            }
            let autoDimTimer = null;
            function stopCamera(notifyServer) {
              running = false;
              loopToken += 1;
              if (autoDimTimer) {
                clearTimeout(autoDimTimer);
                autoDimTimer = null;
              }
              if (stream) {
                try { stream.getTracks().forEach(t => t.stop()); } catch (_) {}
              }
              stream = null;
              videoTrack = null;
              imageCapture = null;
              video.srcObject = null;
              dot.classList.remove('live');
              if (wakeLock) {
                try { wakeLock.release(); } catch (_) {}
                wakeLock = null;
              }
              if (notifyServer) {
                navigator.sendBeacon('/api/scan/disconnect');
              }
            }

            async function reportClientError(msg) {
              try {
                await fetch('/api/desk/log', {
                  method: 'POST',
                  headers: { 'Content-Type': 'text/plain; charset=utf-8' },
                  body: String(msg || '')
                });
              } catch (_) {}
            }

            document.addEventListener('visibilitychange', () => {
              if (document.visibilityState === 'hidden') {
                stopCamera(false);
              } else if (document.visibilityState === 'visible') {
                startCamera();
              }
            });

            function flashScreen() {
              flash.classList.add('on');
              setTimeout(() => flash.classList.remove('on'), 150);
            }

            function withTimeout(promise, ms, label) {
              return new Promise((resolve, reject) => {
                const timer = setTimeout(() => reject(new Error(label + '超时')), ms);
                Promise.resolve(promise).then(
                  (v) => { clearTimeout(timer); resolve(v); },
                  (e) => { clearTimeout(timer); reject(e); }
                );
              });
            }

            async function syncInitialSeq() {
              try {
                const r = await withTimeout(fetch('/api/desk/command', { cache: 'no-store' }), 1500, '连接工作台');
                const j = await r.json();
                if (typeof j.seq === 'number') lastCommandSeq = j.seq;
                if (typeof j.controlSeq === 'number') lastControlSeq = j.controlSeq;
                if (typeof j.refocusSeq === 'number') lastRefocusSeq = j.refocusSeq;
              } catch (_) {}
            }

            async function applyRemoteControl(payload) {
              if (!payload || !videoTrack || !videoTrack.applyConstraints) return;
              const caps = videoTrack.getCapabilities ? videoTrack.getCapabilities() : {};

              if (typeof payload.refocusSeq === 'number') {
                if (lastRefocusSeq < 0) {
                  lastRefocusSeq = payload.refocusSeq;
                } else if (payload.refocusSeq > lastRefocusSeq) {
                  lastRefocusSeq = payload.refocusSeq;
                  try {
                    if (caps.focusMode && caps.focusMode.includes('single-shot')) {
                      await videoTrack.applyConstraints({ advanced: [{ focusMode: 'single-shot' }] });
                      if (caps.focusMode.includes('continuous')) {
                        setTimeout(() => {
                          if (videoTrack && videoTrack.applyConstraints) {
                            videoTrack.applyConstraints({ advanced: [{ focusMode: 'continuous' }] }).catch(() => {});
                          }
                        }, 650);
                      }
                    } else if (caps.focusMode && caps.focusMode.includes('continuous')) {
                      await videoTrack.applyConstraints({ advanced: [{ focusMode: 'continuous' }] });
                    }
                  } catch (_) {}
                }
              }

              if (typeof payload.controlSeq === 'number') {
                if (lastControlSeq < 0) {
                  lastControlSeq = payload.controlSeq;
                  return;
                }
                if (payload.controlSeq <= lastControlSeq) return;
                lastControlSeq = payload.controlSeq;

                if (typeof payload.torch === 'boolean' && caps.torch && payload.torch !== torchOn) {
                  try {
                    await videoTrack.applyConstraints({ advanced: [{ torch: payload.torch }] });
                    torchOn = payload.torch;
                    torchBtn.classList.toggle('active', torchOn);
                  } catch (_) {}
                }
                if (typeof payload.zoom === 'number' && caps.zoom && caps.zoom.max > caps.zoom.min) {
                  const targetZoom = Math.max(caps.zoom.min, Math.min(caps.zoom.max, payload.zoom));
                  try {
                    await videoTrack.applyConstraints({ advanced: [{ zoom: targetZoom }] });
                    zoomBtn.textContent = targetZoom.toFixed(1).replace(/\\.0$/, '') + '×';
                  } catch (_) {}
                }
              }
            }

            let startGen = 0;
            async function startCamera(forceRestart) {
              if (running && !forceRestart) return;
              const myGen = ++startGen;
              stopCamera(false);
              errText.textContent = '';
              statusText.textContent = '正在请求后置高清镜头…';
              try {
                if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
                  throw new Error('当前浏览器不支持实时摄像头，请确认通过 Chrome 访问 http://127.0.0.1:19821/desk');
                }
                const attempts = [
                  { audio: false, video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 }, frameRate: { ideal: 15, max: 15 } } },
                  { audio: false, video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } } },
                  { audio: false, video: { facingMode: 'environment' } },
                  { audio: false, video: true }
                ];
                let lastErr = null;
                for (const c of attempts) {
                  if (myGen !== startGen) return;
                  try {
                    stream = await withTimeout(navigator.mediaDevices.getUserMedia(c), 4500, '打开摄像头');
                    break;
                  } catch (e) {
                    lastErr = e;
                  }
                }
                if (myGen !== startGen) {
                  if (stream) stream.getTracks().forEach(t => { try { t.stop(); } catch (_) {} });
                  return;
                }
                if (!stream) {
                  throw lastErr || new Error('无法打开手机摄像头');
                }

                statusText.textContent = '正在启动取景画面…';
                video.muted = true;
                video.playsInline = true;
                video.srcObject = stream;
                try {
                  await withTimeout(video.play(), 2500, '启动预览');
                } catch (playErr) {
                  if (playErr && playErr.name !== 'AbortError') {
                    // Proceed if video frames still decode; otherwise surface actionable message
                    if (!video.videoWidth && video.readyState < 2) throw playErr;
                  }
                }
                if (myGen !== startGen) return;

                // Wait briefly for video dimensions if metadata hasn't settled yet
                for (let w = 0; w < 15 && (!video.videoWidth || video.readyState < 2); w++) {
                  if (myGen !== startGen) return;
                  await new Promise(r => setTimeout(r, 80));
                }

                videoTrack = stream.getVideoTracks()[0];
                if (videoTrack) {
                  try {
                    const caps = videoTrack.getCapabilities ? videoTrack.getCapabilities() : {};
                    const adv = [];
                    if (caps.focusMode && caps.focusMode.includes('continuous')) adv.push({ focusMode: 'continuous' });
                    if (caps.exposureMode && caps.exposureMode.includes('continuous')) adv.push({ exposureMode: 'continuous' });
                    if (adv.length > 0 && videoTrack.applyConstraints) {
                      await withTimeout(videoTrack.applyConstraints({ advanced: adv }), 1200, '对焦参数').catch(() => {});
                    }
                    if (caps.torch) {
                      torchBtn.style.display = 'inline-block';
                    }
                    if (caps.zoom && caps.zoom.max > caps.zoom.min) {
                      const steps = [1.0, 1.5, 2.0, 3.0].filter(v => v >= caps.zoom.min && v <= caps.zoom.max);
                      if (caps.zoom.min < 0.8) steps.unshift(Number(caps.zoom.min.toFixed(1)));
                      if (steps.length > 1) {
                        zoomSteps = steps;
                        zoomIdx = Math.max(0, steps.indexOf(1.0));
                        zoomBtn.textContent = zoomSteps[zoomIdx] + '×';
                        zoomBtn.style.display = 'inline-block';
                      }
                    }
                  } catch (_) {}
                  if (typeof ImageCapture !== 'undefined') {
                    try { imageCapture = new ImageCapture(videoTrack); } catch (_) {}
                  }
                }

                if (myGen !== startGen) return;
                await withTimeout(requestWakeLock(), 1000, '常亮').catch(() => {});
                await syncInitialSeq();
                if (myGen !== startGen) return;

                startOverlay.style.display = 'none';
                dot.classList.add('live');
                running = true;
                const vw = video.videoWidth || 1920;
                const vh = video.videoHeight || 1080;
                resPill.textContent = vw + 'x' + vh;
                statusText.textContent = 'USB 直连就绪 · 电脑按空格键远程高清拍照';
                reportClientError('');
                const myToken = ++loopToken;
                scheduleAutoDim();
                previewLoop(myToken);
                commandPollLoop(myToken);
              } catch (e) {
                if (myGen !== startGen) return;
                const msg = e && e.message ? ((e.name ? e.name + ': ' : '') + e.message) : String(e);
                errText.textContent = msg;
                startOverlay.style.display = 'flex';
                statusText.textContent = '开启失败，点击上方绿色按钮重试（若旧标签占用镜头请先关闭）';
                reportClientError(msg);
              }
            }

            const motionCanvas = document.createElement('canvas');
            motionCanvas.width = 24;
            motionCanvas.height = 18;
            const motionCtx = motionCanvas.getContext('2d', { willReadFrequently: true });
            let prevLuma = null;
            let lastMotionAt = performance.now();
            let lastSeqCheckAt = 0;

            function scheduleAutoDim() {
              if (autoDimTimer) clearTimeout(autoDimTimer);
              autoDimTimer = setTimeout(() => {
                if (running) dimCurtain.classList.add('on');
              }, 30000);
            }

            function handleRemoteCommandSeq(seq) {
              if (typeof seq !== 'number') return false;
              lastSeqCheckAt = performance.now();
              if (lastCommandSeq < 0) {
                lastCommandSeq = seq;
                return false;
              }
              if (seq > lastCommandSeq) {
                lastCommandSeq = seq;
                return true;
              }
              return false;
            }

            function detectDeskMotion() {
              try {
                motionCtx.drawImage(video, 0, 0, 24, 18);
                const data = motionCtx.getImageData(0, 0, 24, 18).data;
                const count = 24 * 18;
                const luma = new Uint8Array(count);
                let diffSum = 0;
                for (let i = 0; i < count; i++) {
                  const p = i * 4;
                  const y = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
                  luma[i] = y;
                  if (prevLuma) diffSum += Math.abs(y - prevLuma[i]);
                }
                const hadPrev = prevLuma !== null;
                prevLuma = luma;
                if (!hadPrev) return true;
                return (diffSum / count) > 4.2;
              } catch (_) {
                return true;
              }
            }

            async function previewLoop(token) {
              let sentFrames = 0;
              let windowStart = performance.now();
              lastMotionAt = performance.now();
              prevLuma = null;
              while (running && token === loopToken) {
                const t0 = performance.now();
                let isIdle = false;
                if (!capturingHighRes && video.readyState >= 2 && video.videoWidth > 0) {
                  try {
                    const moved = detectDeskMotion();
                    if (moved) lastMotionAt = t0;
                    isIdle = (t0 - lastMotionAt) > 2200;

                    const vw = video.videoWidth;
                    const vh = video.videoHeight;
                    const maxW = 860;
                    const scale = vw > maxW ? (maxW / vw) : 1;
                    const tw = Math.max(2, Math.round(vw * scale));
                    const th = Math.max(2, Math.round(vh * scale));
                    if (previewCanvas.width !== tw || previewCanvas.height !== th) {
                      previewCanvas.width = tw;
                      previewCanvas.height = th;
                    }
                    previewCtx.drawImage(video, 0, 0, tw, th);
                    const blob = await new Promise(res => previewCanvas.toBlob(res, 'image/jpeg', 0.66));
                    if (blob && running && !capturingHighRes) {
                      const res = await fetch('/api/scan/frame', {
                        method: 'POST',
                        headers: {
                          'Content-Type': 'image/jpeg',
                          'X-Cast-Mode': 'usb-desk',
                          'X-Device-Name': encodeURIComponent(deviceLabel),
                          'X-Resolution': vw + 'x' + vh
                        },
                        body: blob
                      });
                      if (!res.ok) {
                        fpsText.textContent = 'HTTP ' + res.status;
                      } else {
                        sentFrames += 1;
                        try {
                          const ack = await res.json();
                          await applyRemoteControl(ack);
                          if (handleRemoteCommandSeq(ack && ack.seq)) {
                            await captureHighResAndSend();
                          }
                        } catch (_) {}
                        const now = performance.now();
                        if (now - windowStart >= 1800) {
                          const fps = (sentFrames * 1000 / (now - windowStart)).toFixed(1);
                          fpsText.textContent = isIdle ? (fps + ' fps · 节能') : (fps + ' fps');
                          sentFrames = 0;
                          windowStart = now;
                        }
                      }
                    }
                  } catch (err) {
                    fpsText.textContent = '重连中…';
                    await new Promise(r => setTimeout(r, 450));
                  }
                }
                const targetInterval = isIdle ? 1000 : 240;
                const elapsed = performance.now() - t0;
                await new Promise(r => setTimeout(r, Math.max(40, targetInterval - elapsed)));
              }
            }

            async function captureHighResAndSend() {
              if (!running || capturingHighRes) return;
              capturingHighRes = true;
              statusText.textContent = '📸 正在高分辨率对焦拍摄…';
              flashScreen();
              try {
                let blob = null;
                if (imageCapture && imageCapture.takePhoto) {
                  try {
                    blob = await imageCapture.takePhoto();
                  } catch (_) {
                    blob = null;
                  }
                }
                if (!blob && video.videoWidth > 0) {
                  fullCanvas.width = video.videoWidth;
                  fullCanvas.height = video.videoHeight;
                  fullCtx.drawImage(video, 0, 0, fullCanvas.width, fullCanvas.height);
                  blob = await new Promise(res => fullCanvas.toBlob(res, 'image/jpeg', 0.94));
                }
                if (blob) {
                  const r = await fetch('/api/scan/frame', {
                    method: 'POST',
                    headers: {
                      'Content-Type': 'image/jpeg',
                      'X-Cast-Mode': 'usb-capture',
                      'X-Device-Name': encodeURIComponent(deviceLabel),
                      'X-Resolution': (video.videoWidth || 0) + 'x' + (video.videoHeight || 0)
                    },
                    body: blob
                  });
                  if (r.ok) {
                    capturedCount += 1;
                    cntPill.textContent = '已拍 ' + capturedCount + ' 页';
                    statusText.textContent = '✅ 已传送第 ' + capturedCount + ' 页高清原图 (' + Math.round(blob.size / 1024) + ' KB)';
                    dimInfo.textContent = '已拍 ' + capturedCount + ' 页 · 电脑按空格继续拍下一页 · 轻触唤醒';
                  }
                }
              } catch (e) {
                statusText.textContent = '拍摄失败：' + (e && e.message ? e.message : String(e));
              } finally {
                capturingHighRes = false;
              }
            }

            async function commandPollLoop(token) {
              while (running && token === loopToken) {
                if (!capturingHighRes && (performance.now() - lastSeqCheckAt) >= 380) {
                  try {
                    const r = await fetch('/api/desk/command', { cache: 'no-store' });
                    if (r.ok) {
                      const j = await r.json();
                      await applyRemoteControl(j);
                      if (handleRemoteCommandSeq(j && j.seq)) {
                        await captureHighResAndSend();
                      }
                    }
                  } catch (_) {}
                }
                await new Promise(r => setTimeout(r, 420));
              }
            }

            startBtn.addEventListener('click', () => startCamera(true));
            shutterBtn.addEventListener('click', () => { scheduleAutoDim(); captureHighResAndSend(); });
            dimBtn.addEventListener('click', () => {
              if (autoDimTimer) clearTimeout(autoDimTimer);
              dimCurtain.classList.add('on');
            });
            dimCurtain.addEventListener('click', () => {
              dimCurtain.classList.remove('on');
              scheduleAutoDim();
            });
            torchBtn.addEventListener('click', async () => {
              if (!videoTrack || !videoTrack.applyConstraints) return;
              torchOn = !torchOn;
              try {
                await videoTrack.applyConstraints({ advanced: [{ torch: torchOn }] });
                torchBtn.classList.toggle('active', torchOn);
              } catch (_) { torchOn = false; }
            });
            zoomBtn.addEventListener('click', async () => {
              if (!videoTrack || !videoTrack.applyConstraints) return;
              zoomIdx = (zoomIdx + 1) % zoomSteps.length;
              const z = zoomSteps[zoomIdx];
              try {
                await videoTrack.applyConstraints({ advanced: [{ zoom: z }] });
                zoomBtn.textContent = z + '×';
              } catch (_) {}
            });
            window.addEventListener('pagehide', () => {
              stopCamera(true);
            });

            // Auto-start immediately when launched on 127.0.0.1 over USB
            startCamera();
          </script>
        </body>
        </html>
        """
    }
}

// MARK: - SwiftUI Observable Exam Scan-Cast Session

// MARK: - Optional Paired Platform Backend Scan Relay Configuration

public struct ExamCastRelayConfiguration: Equatable, Sendable {
    public let baseURL: URL
    public let bearerToken: String
    public let title: String

    public init(baseURL: URL, bearerToken: String, title: String = "书桌拍照") {
        self.baseURL = baseURL
        self.bearerToken = bearerToken
        self.title = title
    }

    /// Reads relay credentials from helper environment variables (`XIAOYA_PLATFORM_BASE_URL` / `XIAOYA_PLATFORM_TOKEN`,
    /// or derives origin + bearer token from `XIAOYA_PLATFORM_MODELS_URL` / `XIAOYA_PLATFORM_CHAT_URL` and
    /// `XIAOYA_PLATFORM_CHAT_AUTH`) when running inside sandboxed helpers such as `XiaoyaExamCrop`.
    public static func fromEnvironment(
        _ env: [String: String] = ProcessInfo.processInfo.environment,
        title: String = "试卷拍切"
    ) -> ExamCastRelayConfiguration? {
        let candidateURLStrings = [
            env["XIAOYA_PLATFORM_BASE_URL"],
            env["XIAOYA_PLATFORM_MODELS_URL"],
            env["XIAOYA_PLATFORM_CHAT_URL"],
        ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var resolvedOrigin: URL?
        for raw in candidateURLStrings {
            guard let parsed = URL(string: raw),
                  let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = parsed.host, !host.isEmpty else { continue }
            var comps = URLComponents()
            comps.scheme = scheme
            comps.host = host
            comps.port = parsed.port
            if let origin = comps.url {
                resolvedOrigin = origin
                break
            }
        }
        guard let baseURL = resolvedOrigin else { return nil }

        let rawToken: String? = {
            if let direct = env["XIAOYA_PLATFORM_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
                return direct
            }
            if let auth = env["XIAOYA_PLATFORM_CHAT_AUTH"]?.trimmingCharacters(in: .whitespacesAndNewlines), !auth.isEmpty {
                if auth.lowercased().hasPrefix("bearer ") {
                    return String(auth.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return auth
            }
            return nil
        }()
        guard let token = rawToken, !token.isEmpty else { return nil }
        return ExamCastRelayConfiguration(baseURL: baseURL, bearerToken: token, title: title)
    }
}

private final class ScanRelayNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        // Never follow HTTP 3xx redirects when carrying Bearer device credentials.
        completionHandler(nil)
    }
}

@MainActor
public final class ExamCastSession: ObservableObject {
    @Published public private(set) var isRunning = false
    @Published public private(set) var isUsingRelay = false
    @Published public private(set) var listenPort: UInt16 = ExamCastLANServer.defaultPort
    @Published public private(set) var lanURLString = ""
    @Published public private(set) var usbDeskURLString = "http://127.0.0.1:19821/desk"
    @Published public private(set) var qrCodeImage: NSImage?
    @Published public private(set) var livePreviewImage: NSImage?
    @Published public private(set) var connectedDeviceName: String?
    @Published public private(set) var isUSBDeskActive = false
    @Published public private(set) var usbDeskResolution = ""
    @Published public private(set) var usbDeskTorchOn = false
    @Published public private(set) var usbDeskZoomFactor: Double = 1.0
    @Published public private(set) var statusText = "正在启动扫码传图服务…"
    @Published public private(set) var receivedCount = 0

    public var onPhotoCaptured: ((Data, String) -> Void)?
    public var onUSBDeskLiveFrame: ((CGImage, String, String) -> Void)?
    public var onUSBDeskHighResCaptured: ((Data, String) -> Void)?
    public var onUSBDeskDisconnected: (() -> Void)?

    private let server = ExamCastLANServer()
    private var lanAddress = "127.0.0.1"
    private var isLANServerRunning = false
    private var latestLiveFrameData: Data?
    private var relayConfig: ExamCastRelayConfiguration?
    private var relayTask: Task<Void, Never>?
    private var relayTaskID: UUID?
    private var activeRelayToken: String?
    private var activeRelayURL: String?
    private var startTask: Task<Void, Never>?
    private var qrRenderTask: Task<Void, Never>?

    public init() {
        setupCallbacks()
    }

    deinit {
        relayTask?.cancel()
        server.stop()
    }

    public func configureRelay(_ config: ExamCastRelayConfiguration?) {
        guard relayConfig != config else { return }
        let previousConfig = self.relayConfig
        relayConfig = config
        if isRunning || relayTask != nil {
            stopRelayLoop(notifyServer: true, using: previousConfig)
            if let config {
                startRelayLoop(with: config)
            } else {
                isUsingRelay = false
                activeRelayURL = nil
                isRunning = isLANServerRunning
                updateEndpointUI(port: server.listenPort)
            }
        }
    }

    private func setupCallbacks() {
        server.onStateChanged = { [weak self] running, port, message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.listenPort = port
                self.isLANServerRunning = running
                self.usbDeskURLString = "http://127.0.0.1:\(port)/desk"
                if !self.isUsingRelay && self.relayTask == nil {
                    self.isRunning = running
                    self.statusText = message
                    self.updateEndpointUI(port: port)
                }
            }
        }

        server.onFrameReceived = { [weak self] data, deviceName, mode, resolution in
            if mode == "usb-desk" {
                let decodedCG: CGImage? = {
                    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                    return CGImageSourceCreateImageAtIndex(src, 0, nil)
                }()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.connectedDeviceName = deviceName
                    self.isUSBDeskActive = true
                    self.usbDeskResolution = resolution
                    self.latestLiveFrameData = data
                    self.statusText = "USB 高拍机位 · \(deviceName)"
                    if let decodedCG {
                        self.onUSBDeskLiveFrame?(decodedCG, deviceName, resolution)
                    }
                }
                return
            }

            if mode == "usb-capture" {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.connectedDeviceName = deviceName
                    self.isUSBDeskActive = true
                    self.receivedCount += 1
                    self.statusText = "已收到 USB 高清原图第 \(self.receivedCount) 页 · \(deviceName)"
                    if let handler = self.onUSBDeskHighResCaptured {
                        handler(data, deviceName)
                    } else {
                        self.onPhotoCaptured?(data, deviceName)
                    }
                }
                return
            }

            let isLive = (mode == "live")
            let preview = NSImage(data: data)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.connectedDeviceName = deviceName
                if isLive {
                    self.livePreviewImage = preview
                    self.latestLiveFrameData = data
                    self.statusText = "实时展台 · \(deviceName)"
                } else {
                    self.livePreviewImage = nil
                    self.latestLiveFrameData = nil
                    self.receivedCount += 1
                    self.statusText = "已收到第 \(self.receivedCount) 页 · \(deviceName)"
                    self.onPhotoCaptured?(data, deviceName)
                }
            }
        }

        server.onClientDisconnected = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasUSB = self.isUSBDeskActive
                self.isUSBDeskActive = false
                self.usbDeskResolution = ""
                self.usbDeskTorchOn = false
                self.usbDeskZoomFactor = 1.0
                self.server.resetRemoteControls()
                self.livePreviewImage = nil
                self.latestLiveFrameData = nil
                self.statusText = self.isRunning ? "扫码拍卷就绪" : "服务未启动"
                if wasUSB {
                    self.onUSBDeskDisconnected?()
                }
            }
        }
    }

    public func start() {
        startTask?.cancel()
        startTask = Task.detached(priority: .userInitiated) {
            let ip = ExamCastNetworkHelper.primaryLANIPv4()
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled else { return }
                if ip != self.lanAddress {
                    self.lanAddress = ip
                    self.server.stop()
                    if !self.isUsingRelay {
                        self.isRunning = false
                    }
                }
                self.server.start(address: self.lanAddress)
                if let config = self.relayConfig {
                    if self.relayTask == nil {
                        self.startRelayLoop(with: config)
                    }
                } else {
                    self.isUsingRelay = false
                    self.activeRelayURL = nil
                    self.updateEndpointUI(port: self.server.listenPort)
                }
            }
        }
    }

    public func refresh() {
        stopRelayLoop(notifyServer: true)
        server.stop()
        isLANServerRunning = false
        isRunning = false
        isUsingRelay = false
        activeRelayURL = nil
        lanAddress = ExamCastNetworkHelper.primaryLANIPv4()
        server.start(address: lanAddress)
        if let config = relayConfig {
            startRelayLoop(with: config)
        } else {
            updateEndpointUI(port: server.listenPort)
        }
    }

    public func stop() {
        startTask?.cancel()
        startTask = nil
        qrRenderTask?.cancel()
        qrRenderTask = nil
        stopRelayLoop(notifyServer: true)
        server.stop()
        isLANServerRunning = false
        isRunning = false
        isUsingRelay = false
        activeRelayURL = nil
        isUSBDeskActive = false
        usbDeskTorchOn = false
        usbDeskZoomFactor = 1.0
        server.resetRemoteControls()
        livePreviewImage = nil
        latestLiveFrameData = nil
    }

    private func stopRelayLoop(notifyServer: Bool) {
        stopRelayLoop(notifyServer: notifyServer, using: relayConfig)
    }

    private func stopRelayLoop(notifyServer: Bool, using configToClose: ExamCastRelayConfiguration?) {
        relayTask?.cancel()
        relayTask = nil
        relayTaskID = nil
        let tokenToClose = activeRelayToken
        activeRelayToken = nil
        if notifyServer, let tokenToClose, let configToClose {
            Task.detached(priority: .utility) {
                await Self.sendCloseRelaySession(token: tokenToClose, config: configToClose)
            }
        }
    }

    private func startRelayLoop(with config: ExamCastRelayConfiguration) {
        stopRelayLoop(notifyServer: false)
        statusText = "正在连接小芽后台扫码通道…"
        let taskID = UUID()
        relayTaskID = taskID
        relayTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.relayTaskID == taskID {
                    self.relayTask = nil
                    self.relayTaskID = nil
                }
            }
            let sessionConfig = URLSessionConfiguration.ephemeral
            sessionConfig.httpShouldSetCookies = false
            sessionConfig.urlCache = nil
            sessionConfig.timeoutIntervalForRequest = 35
            sessionConfig.timeoutIntervalForResource = 45
            let urlSession = URLSession(
                configuration: sessionConfig,
                delegate: ScanRelayNoRedirectDelegate(),
                delegateQueue: nil
            )
            defer { urlSession.invalidateAndCancel() }

            var consecutiveFailures = 0
            var consecutiveExpired = 0
            let maxExpiredRetries = 3
            while !Task.isCancelled {
                do {
                    let created = try await Self.createRelaySession(config: config, session: urlSession)
                    guard !Task.isCancelled else { return }
                    consecutiveFailures = 0
                    let sessionCreatedAt = Date()
                    self.activeRelayToken = created.token
                    let scanURL = Self.joinURL(base: config.baseURL, path: created.scanPath)
                    self.activeRelayURL = scanURL
                    self.isUsingRelay = true
                    self.isRunning = true
                    self.statusText = "后台中转就绪 · 扫码即传"
                    self.applyDisplayURL(scanURL)

                    var lastSeq = 0
                    pollLoop: while !Task.isCancelled {
                        do {
                            let polled = try await Self.pollRelayNext(
                                token: created.token,
                                afterSeq: lastSeq,
                                config: config,
                                session: urlSession
                            )
                            guard !Task.isCancelled else { return }
                            switch polled {
                            case .noContent:
                                consecutiveFailures = 0
                                continue pollLoop
                            case .expired:
                                consecutiveFailures = 0
                                if Date().timeIntervalSince(sessionCreatedAt) >= 30 {
                                    consecutiveExpired = 0
                                }
                                consecutiveExpired += 1
                                if consecutiveExpired > maxExpiredRetries {
                                    self.fallbackToLocalLAN("后台扫码会话频繁失效，已切回局域网直连")
                                    return
                                }
                                let backoffMs = min(6_000, 1_500 * (1 << (consecutiveExpired - 1)))
                                try? await Task.sleep(for: .milliseconds(backoffMs))
                                guard !Task.isCancelled else { return }
                                break pollLoop
                            case let .frame(seq, data, deviceName):
                                consecutiveFailures = 0
                                consecutiveExpired = 0
                                lastSeq = max(lastSeq, seq)
                                self.connectedDeviceName = deviceName
                                self.receivedCount += 1
                                self.statusText = "已收到第 \(self.receivedCount) 张 · \(deviceName)"
                                self.onPhotoCaptured?(data, deviceName)
                            }
                        } catch is CancellationError {
                            return
                        } catch {
                            consecutiveFailures += 1
                            if consecutiveFailures >= 2 {
                                self.fallbackToLocalLAN("后台扫码暂时离线，已切回局域网直连")
                                return
                            }
                            try? await Task.sleep(for: .milliseconds(700))
                        }
                    }
                } catch is CancellationError {
                    return
                } catch {
                    self.fallbackToLocalLAN("已使用局域网直连 (:\(self.server.listenPort))")
                    return
                }
            }
        }
    }

    private func fallbackToLocalLAN(_ note: String) {
        isUsingRelay = false
        activeRelayToken = nil
        activeRelayURL = nil
        isRunning = isLANServerRunning
        statusText = note
        updateEndpointUI(port: server.listenPort)
    }

    private struct RelayCreatedSession: Decodable {
        let token: String
        let scanPath: String
    }

    private enum RelayPollOutcome {
        case noContent
        case expired
        case frame(seq: Int, data: Data, deviceName: String)
    }

    private nonisolated static func joinURL(base: URL, path: String) -> String {
        let trimmedBase = base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        return trimmedBase + normalizedPath
    }

    private nonisolated static func createRelaySession(
        config: ExamCastRelayConfiguration,
        session: URLSession
    ) async throws -> RelayCreatedSession {
        guard let url = URL(string: joinURL(base: config.baseURL, path: "/api/v1/device/scan-relay/sessions")) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.bearerToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["title": config.title])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(RelayCreatedSession.self, from: data)
    }

    private nonisolated static func pollRelayNext(
        token: String,
        afterSeq: Int,
        config: ExamCastRelayConfiguration,
        session: URLSession
    ) async throws -> RelayPollOutcome {
        guard let url = URL(string: joinURL(base: config.baseURL, path: "/api/v1/device/scan-relay/sessions/\(token)/next?after=\(afterSeq)&wait=20")) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(config.bearerToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 204 {
            return .noContent
        }
        if http.statusCode == 404 || http.statusCode == 410 {
            return .expired
        }
        guard http.statusCode == 200, !data.isEmpty else {
            throw URLError(.badServerResponse)
        }
        let seq = Int(http.value(forHTTPHeaderField: "X-Scan-Seq") ?? "") ?? (afterSeq + 1)
        let rawName = http.value(forHTTPHeaderField: "X-Device-Name") ?? "手机拍照"
        let decodedName = rawName.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceName = (decodedName?.isEmpty == false) ? decodedName! : "手机拍照"
        return .frame(seq: seq, data: data, deviceName: deviceName)
    }

    private nonisolated static func sendCloseRelaySession(token: String, config: ExamCastRelayConfiguration) async {
        guard let url = URL(string: joinURL(base: config.baseURL, path: "/api/v1/device/scan-relay/sessions/\(token)/close")) else {
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.bearerToken)", forHTTPHeaderField: "Authorization")
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.urlCache = nil
        sessionConfig.timeoutIntervalForRequest = 5
        sessionConfig.timeoutIntervalForResource = 5
        let session = URLSession(
            configuration: sessionConfig,
            delegate: ScanRelayNoRedirectDelegate(),
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }
        _ = try? await session.data(for: request)
    }

    /// Returns the most recently received JPEG bytes from a phone's live preview stream, if available.
    public func captureLiveFrameData() -> Data? {
        latestLiveFrameData
    }

    /// Triggers a full-resolution autofocus capture on the connected USB Android `/desk` camera.
    @discardableResult
    public func requestUSBDeskRemoteCapture() -> Int {
        server.triggerRemoteCapture()
    }

    /// Toggles the LED torch on the connected USB Android `/desk` phone.
    public func toggleUSBDeskTorch() {
        setUSBDeskTorch(!usbDeskTorchOn)
    }

    /// Sets the LED torch state on the connected USB Android `/desk` phone.
    public func setUSBDeskTorch(_ enabled: Bool) {
        usbDeskTorchOn = enabled
        _ = server.setRemoteTorch(enabled)
    }

    /// Sets the optical/digital camera zoom factor (1.0x - 4.0x) on the connected USB Android `/desk` phone.
    public func setUSBDeskZoom(_ factor: Double) {
        let clamped = factor.isFinite ? max(1.0, min(4.0, factor)) : 1.0
        usbDeskZoomFactor = clamped
        _ = server.setRemoteZoom(clamped)
    }

    /// Triggers a single auto-focus pulse on the connected USB Android `/desk` phone.
    public func requestUSBDeskRefocus() {
        _ = server.triggerRemoteRefocus()
    }

    /// Resets remote torch/zoom control state (e.g. when USB heartbeat detects an abrupt cable unplug).
    public func resetUSBDeskRemoteControls() {
        usbDeskTorchOn = false
        usbDeskZoomFactor = 1.0
        server.resetRemoteControls()
    }

    /// Freezes the latest live camera frame and dispatches it as a captured exam sheet.
    public func captureLiveFrame() {
        guard let data = latestLiveFrameData else { return }
        let device = connectedDeviceName ?? "实时展台"
        receivedCount += 1
        statusText = "已定格第 \(receivedCount) 页 · \(device)"
        onPhotoCaptured?(data, device)
    }

    private func updateEndpointUI(port: UInt16) {
        if isUsingRelay, let relayURL = activeRelayURL {
            applyDisplayURL(relayURL)
            return
        }
        applyDisplayURL("http://\(lanAddress):\(port)/scan")
    }

    private func applyDisplayURL(_ url: String) {
        if lanURLString != url || qrCodeImage == nil {
            lanURLString = url
            qrRenderTask?.cancel()
            qrRenderTask = Task.detached(priority: .utility) {
                let cg = ExamCastNetworkHelper.makeQRCodeCGImage(from: url, size: 220)
                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled, self.lanURLString == url, let cg else { return }
                    self.qrCodeImage = NSImage(cgImage: cg, size: NSSize(width: 220, height: 220))
                }
            }
        }
    }
}
