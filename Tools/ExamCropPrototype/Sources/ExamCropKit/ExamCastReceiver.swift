import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network

// MARK: - LAN Network & QR Utilities for Exam Scan-Cast

public enum ExamCastNetworkHelper {
    /// Returns the primary LAN IPv4 address (prefers en0 Wi-Fi, falls back to other active non-loopback IPv4).
    public static func primaryLANIPv4() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else {
            return "127.0.0.1"
        }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
                  let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }
            let name = String(cString: current.pointee.ifa_name)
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
            if ip.hasPrefix("169.254.") { continue }
            if name == "en0" { return ip }
            if fallback == nil { fallback = ip }
        }
        return fallback ?? "127.0.0.1"
    }

    public static func makeQRCodeImage(from text: String, size: CGFloat = 200) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaleX = size / max(1, output.extent.width)
        let scaleY = size / max(1, output.extent.height)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }
}

// MARK: - Native LAN Exam Scan-Cast Receiver Server (Port 19821)

/// Zero-dependency Network.framework LAN receiver dedicated to the ExamCrop workbench.
/// Lets parents scan a QR code on Android/iOS (no app install) to shoot or pick multi-page exam photos directly into the workbench.
final class ExamCastLANServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 19821
    static let maxFrameBytes: Int = 12 * 1024 * 1024
    private static let maxHeaderBytes = 32 * 1024

    private let queue = DispatchQueue(label: "cn.pang.xiaoya.exam-crop.cast-server", qos: .userInitiated)
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private(set) var listenPort: UInt16

    var onStateChanged: (@Sendable (Bool, UInt16, String) -> Void)?
    var onFrameReceived: (@Sendable (Data, String, Bool) -> Void)?
    var onClientDisconnected: (@Sendable () -> Void)?

    init(port: UInt16 = ExamCastLANServer.defaultPort) {
        self.listenPort = port
    }

    func start(address: String) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.listener != nil { return }
            self.tryBind(address: address, candidatePort: self.listenPort, attemptsRemaining: 5)
        }
    }

    private func tryBind(address: String, candidatePort: UInt16, attemptsRemaining: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: candidatePort), let ip = IPv4Address(address) else {
            onStateChanged?(false, candidatePort, "局域网地址或端口无效")
            return
        }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(ip), port: nwPort)
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, self.listener === listener else { return }
                switch state {
                case .ready:
                    self.listenPort = candidatePort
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

    enum ChunkedDecodeResult: Equatable {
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

                let headerText = String(data: headerData, encoding: .utf8) ?? ""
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

    static func decodeChunkedBody(_ data: Data, maxBytes: Int) -> ChunkedDecodeResult {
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

        case ("GET", "/api/scan/status"):
            let payload = "{\"ok\":true,\"receiver\":\"小芽试卷拍切\",\"port\":\(listenPort)}"
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(payload.utf8))

        case ("POST", "/api/scan/frame"), ("POST", "/api/cast/frame"):
            guard !body.isEmpty else {
                sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Empty frame\"}".utf8))
                return
            }
            let rawDevice = headers["x-device-name"]?.removingPercentEncoding ?? "手机拍卷"
            let deviceName = rawDevice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "手机拍卷" : rawDevice
            let isLive = (headers["x-cast-mode"]?.lowercased() == "live")
            onFrameReceived?(body, deviceName, isLive)
            sendResponse(on: connection, status: "200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8))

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
        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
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
}

// MARK: - SwiftUI Observable Exam Scan-Cast Session

@MainActor
public final class ExamCastSession: ObservableObject {
    @Published public private(set) var isRunning = false
    @Published public private(set) var lanURLString = ""
    @Published public private(set) var qrCodeImage: NSImage?
    @Published public private(set) var livePreviewImage: NSImage?
    @Published public private(set) var connectedDeviceName: String?
    @Published public private(set) var statusText = "正在启动局域网扫码服务…"
    @Published public private(set) var receivedCount = 0

    public var onPhotoCaptured: ((Data, String) -> Void)?

    private let server = ExamCastLANServer()
    private var lanAddress = "127.0.0.1"
    private var latestLiveFrameData: Data?

    public init() {
        setupCallbacks()
    }

    private func setupCallbacks() {
        server.onStateChanged = { [weak self] running, port, message in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRunning = running
                self.statusText = message
                self.updateEndpointUI(port: port)
            }
        }

        server.onFrameReceived = { [weak self] data, deviceName, isLive in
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
                self.livePreviewImage = nil
                self.latestLiveFrameData = nil
                self.statusText = self.isRunning ? "扫码拍卷就绪" : "服务未启动"
            }
        }
    }

    public func start() {
        let ip = ExamCastNetworkHelper.primaryLANIPv4()
        if ip != lanAddress {
            lanAddress = ip
            server.stop()
            isRunning = false
        }
        updateEndpointUI(port: server.listenPort)
        server.start(address: lanAddress)
    }

    public func refresh() {
        server.stop()
        isRunning = false
        lanAddress = ExamCastNetworkHelper.primaryLANIPv4()
        updateEndpointUI(port: server.listenPort)
        server.start(address: lanAddress)
    }

    public func stop() {
        server.stop()
        isRunning = false
        livePreviewImage = nil
        latestLiveFrameData = nil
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
        let url = "http://\(lanAddress):\(port)/scan"
        if lanURLString != url || qrCodeImage == nil {
            lanURLString = url
            qrCodeImage = ExamCastNetworkHelper.makeQRCodeImage(from: url, size: 196)
        }
    }
}
