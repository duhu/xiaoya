import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network

// MARK: - LAN Network & QR Code Utilities

enum CastLANNetworkHelper {
    /// 获取本机物理局域网 IPv4 地址（优先 en0/en1/en*，严格排除 utun/Tailscale/Shadowrocket 等虚拟网卡）。
    static func primaryLANIPv4() -> String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else {
            return "127.0.0.1"
        }
        defer { freeifaddrs(ifaddr) }

        let virtualPrefixes = ["utun", "awdl", "llw", "bridge", "anpi", "ap", "gif", "stf", "lo", "vmnet", "vmenet", "feth"]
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
            if virtualPrefixes.contains(where: { name.hasPrefix($0) }) { continue }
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
            if ip.hasPrefix("169.254.") || ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") || ip.hasPrefix("127.") {
                continue
            }
            let octets = ip.split(separator: ".").compactMap { Int($0) }
            if octets.count == 4 && octets[0] == 100 && (64...127).contains(octets[1]) {
                continue
            }
            let score = name == "en0" ? 100 : (name == "en1" ? 90 : (name.hasPrefix("en") ? 80 : 20))
            if best == nil || score > best!.score {
                best = (score, ip)
            }
        }
        return best?.ip ?? "127.0.0.1"
    }

    /// 原生生成高清二维码 NSImage（无第三方依赖）。
    static func makeQRCodeImage(from text: String, size: CGFloat = 220) -> NSImage? {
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

// MARK: - Native LAN Cast Receiver Server (Network.framework)

/// 基于 macOS 原生 Network.framework 的零依赖局域网投屏接收服务。
/// 监听局域网端口（默认 19820），向 Android 手机 / iPad 提供免装 App 扫码投屏页面与实时帧接收接口。
final class CastLANReceiverServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 19820
    static let maxFrameBytes: Int = 8 * 1024 * 1024
    private static let maxHeaderBytes = 32 * 1024

    private let queue = DispatchQueue(label: "cn.pang.xiaoya.cast.lan-server", qos: .userInitiated)
    private var listener: NWListener?
    private var listenerRequest = UUID()
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let port: UInt16
    // The network queue and the main actor both retire sessions. A queued frame
    // must still belong to the active sender when it reaches the display.
    private let sessionLock = NSLock()
    private var activeSession: UUID?

    var onStateChanged: (@Sendable (Bool, String) -> Void)?
    var onFrameReceived: (@Sendable (Data, String, UUID) -> Void)?
    var onClientDisconnected: (@Sendable (UUID) -> Void)?

    init(port: UInt16 = CastLANReceiverServer.defaultPort) {
        self.port = port
    }

    var listenPort: UInt16 { port }

    func isCurrentSession(_ id: UUID) -> Bool {
        sessionLock.withLock { activeSession == id }
    }

    @discardableResult
    func disconnect(session id: UUID? = nil) -> Bool {
        sessionLock.withLock {
            guard let current = activeSession, id == nil || id == current else { return false }
            activeSession = nil
            return true
        }
    }

    func start(address: String) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.listener != nil { return }
            self.listenerRequest = UUID()
            self.startOnQueue(address: address, retries: 3)
        }
    }

    private func startOnQueue(address: String, retries: Int) {
        let request = listenerRequest
        guard let nwPort = NWEndpoint.Port(rawValue: self.port), let ip = IPv4Address(address) else {
            self.onStateChanged?(false, "局域网地址或端口无效")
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
                    self.onStateChanged?(true, "局域网接收就绪 (:\(self.port))")
                case let .failed(err):
                    self.stopOnQueue()
                    // A rapid source switch can race the previous listener releasing this port.
                    if case .posix(.EADDRINUSE) = err, retries > 0 {
                        self.queue.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                            guard let self, self.listenerRequest == request, self.listener == nil else { return }
                            self.startOnQueue(address: address, retries: retries - 1)
                        }
                        return
                    }
                    self.onStateChanged?(false, "局域网服务启动失败：\(err.localizedDescription)")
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
            listener.start(queue: self.queue)
        } catch {
            self.onStateChanged?(false, "无法监听端口 \(self.port)：\(error.localizedDescription)")
        }
    }

    func stop() {
        disconnect()
        queue.async { [weak self] in
            self?.listenerRequest = UUID()
            self?.stopOnQueue()
        }
    }

    private func stopOnQueue() {
        disconnect()
        listener?.cancel()
        listener = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
    }

    // MARK: - Minimal HTTP/1.1 Connection Handler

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
        queue.asyncAfter(deadline: .now() + .seconds(15)) { [weak self, weak connection] in
            guard let connection, self?.connections[id] === connection else { return }
            connection.cancel()
        }
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, isComplete, error in
            guard let self, self.connections[ObjectIdentifier(connection)] != nil else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let chunk, !chunk.isEmpty {
                accumulated.append(chunk)
            }

            let separator = Data("\r\n\r\n".utf8)
            if let headerRange = accumulated.range(of: separator) {
                guard headerRange.lowerBound <= Self.maxHeaderBytes else {
                    connection.cancel()
                    return
                }
                let headerData = accumulated.subdata(in: 0..<headerRange.lowerBound)
                let bodyStart = headerRange.upperBound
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

                guard let contentLength = Int(headers["content-length"] ?? "0"), contentLength >= 0 else {
                    self.sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Invalid content length\"}".utf8))
                    return
                }
                if contentLength > Self.maxFrameBytes {
                    self.sendResponse(on: connection, status: "413 Payload Too Large", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Frame too large\"}".utf8))
                    return
                }

                let currentBodyLength = accumulated.count - bodyStart
                guard currentBodyLength >= contentLength else {
                    if isComplete || error != nil {
                        connection.cancel()
                    } else {
                        self.receiveHTTPRequest(on: connection, buffer: accumulated)
                    }
                    return
                }

                let body = accumulated.subdata(in: bodyStart..<(bodyStart + contentLength))
                self.routeRequest(method: method, path: path, headers: headers, body: body, on: connection)
                return
            }

            if isComplete || error != nil || accumulated.count > Self.maxHeaderBytes {
                connection.cancel()
                return
            }
            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    private func routeRequest(method: String, path: String, headers: [String: String], body: Data, on connection: NWConnection) {
        switch (method, path) {
        case ("GET", "/"), ("GET", "/cast"):
            let html = Self.mobileSenderHTML()
            sendResponse(on: connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))

        case ("GET", "/api/cast/status"):
            let payload = "{\"ok\":true,\"receiver\":\"小芽学习屏\",\"port\":\(port)}"
            sendResponse(on: connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: Data(payload.utf8))

        case ("POST", "/api/cast/start"):
            let id = UUID()
            let previous = sessionLock.withLock {
                let previous = activeSession
                activeSession = id
                return previous
            }
            if let previous { onClientDisconnected?(previous) }
            let result = #"{"sessionId":"\#(id.uuidString)"}"#
            sendResponse(on: connection, status: "200 OK", contentType: "application/json", body: Data(result.utf8))

        case ("POST", "/api/cast/frame"), ("POST", "/api/cast/disconnect"):
            guard let field = headers["x-cast-session"], let id = UUID(uuidString: field),
                  path == "/api/cast/frame" ? isCurrentSession(id) : disconnect(session: id) else {
                let closed = #"{"ok":false,"error":"SESSION_CLOSED"}"#
                sendResponse(on: connection, status: "410 Gone", contentType: "application/json", body: Data(closed.utf8))
                return
            }
            if path == "/api/cast/disconnect" {
                onClientDisconnected?(id)
                sendResponse(on: connection, status: "200 OK", contentType: "application/json", body: Data(#"{"ok":true}"#.utf8))
                return
            }
            guard !body.isEmpty else {
                sendResponse(on: connection, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false,\"error\":\"Empty frame\"}".utf8))
                return
            }
            let rawDevice = headers["x-device-name"]?.removingPercentEncoding ?? "Android 手机"
            let deviceName = rawDevice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Android 手机" : rawDevice
            onFrameReceived?(body, deviceName, id)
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
        connection.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + .milliseconds(450)) {
                connection.cancel()
            }
        })
    }

    // MARK: - Zero-Install Mobile Sender Page (Android / iPad Browser)

    private static func mobileSenderHTML() -> String {
        """
        <!doctype html>
        <html lang="zh-CN">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no" />
          <title>小芽学习屏 · 手机投屏</title>
          <style>
            :root { color-scheme: light; --accent: #1f7a5c; --bg: #f4f7f5; --card: #ffffff; --ink: #163028; }
            * { box-sizing: border-box; }
            body {
              margin: 0; padding: 20px 16px 32px;
              font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
              background: var(--bg); color: var(--ink);
              display: flex; flex-direction: column; align-items: center; gap: 16px;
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
              cursor: pointer; text-align: center; transition: transform .15s ease, background .15s ease;
            }
            button:active, .file-btn:active { transform: scale(0.97); }
            .primary { background: var(--accent); color: #fff; border-color: var(--accent); }
            .danger { background: #fff1f0; color: #cf2e2e; border-color: #f6c8c8; grid-column: 1 / -1; }
            input[type=file] { display: none; }
            .status {
              margin-top: 14px; padding: 10px 12px; border-radius: 12px;
              background: #eef5f1; font-size: 13px; color: #255846; font-weight: 600;
            }
            #preview { width: 100%; border-radius: 14px; margin-top: 12px; display: none; background: #111; }
            video { display: none; }
          </style>
        </head>
        <body>
          <div class="card">
            <h1>小芽学习屏</h1>
            <p class="sub">无需安装 App，直接把手机拍的作业、相册截屏或实时镜头投到小芽大屏上。</p>
            <div class="btn-grid">
              <label class="file-btn primary">
                <span>拍作业上大屏</span>
                <input id="camInput" type="file" accept="image/*" capture="environment" />
              </label>
              <label class="file-btn">
                <span>选相册 / 截屏</span>
                <input id="imgInput" type="file" accept="image/*" />
              </label>
              <button id="liveBtn" style="grid-column: 1 / -1;">开启实时展台 / 镜头推流</button>
              <button id="stopBtn" class="danger" style="display:none;">停止投屏</button>
            </div>
            <div id="status" class="status">已连接到小芽学习屏，选择上方方式即可投屏</div>
            <img id="preview" alt="当前投屏预览" />
            <video id="video" playsinline muted></video>
            <canvas id="canvas" style="display:none;"></canvas>
          </div>
          <script>
            const statusEl = document.getElementById('status');
            const previewEl = document.getElementById('preview');
            const camInput = document.getElementById('camInput');
            const imgInput = document.getElementById('imgInput');
            const liveBtn = document.getElementById('liveBtn');
            const stopBtn = document.getElementById('stopBtn');
            const video = document.getElementById('video');
            const canvas = document.getElementById('canvas');
            const deviceName = encodeURIComponent(navigator.userAgent.includes('Android') ? 'Android 手机' : '移动设备');

            let liveStream = null;
            let liveTimer = null;
            let generation = 0;
            let sessionId = null;

            function setStatus(msg) { statusEl.textContent = msg; }

            function disconnect(id) {
              if (!id) return;
              fetch('/api/cast/disconnect', {
                method: 'POST', headers: { 'X-Cast-Session': id }, keepalive: true
              }).catch(() => {});
            }

            function stopLive(notifyServer, message = '已停止投屏') {
              generation++;
              if (liveTimer) { clearInterval(liveTimer); liveTimer = null; }
              if (liveStream) { liveStream.getTracks().forEach(t => t.stop()); liveStream = null; }
              video.srcObject = null;
              if (notifyServer) disconnect(sessionId);
              sessionId = null;
              if (previewEl.src) URL.revokeObjectURL(previewEl.src);
              previewEl.removeAttribute('src');
              previewEl.style.display = 'none';
              liveBtn.textContent = '开启实时展台 / 镜头推流';
              stopBtn.style.display = 'none';
              setStatus(message);
            }

            // Handshake only after an explicit user action. An old timer may never reconnect.
            async function connect(token) {
              const res = await fetch('/api/cast/start', { method: 'POST' });
              if (!res.ok) throw new Error('无法连接学习屏');
              const {sessionId: id} = await res.json();
              if (token !== generation) { disconnect(id); return false; }
              if (!id) throw new Error('连接已失效');
              sessionId = id;
              return true;
            }

            async function sendBlob(blob, token) {
              if (token !== generation || !sessionId) return false;
              try {
                const res = await fetch('/api/cast/frame', {
                  method: 'POST',
                  headers: { 'Content-Type': blob.type || 'image/jpeg', 'X-Device-Name': deviceName, 'X-Cast-Session': sessionId },
                  body: blob
                });
                if (token !== generation) return false;
                if (res.status === 410) {
                  stopLive(false, '学习屏已断开投屏，可重新选择图片或开启实时展台');
                  return false;
                }
                if (!res.ok) throw new Error();
                return true;
              } catch {
                if (token === generation) stopLive(true, '连接已中断，请检查 Wi-Fi 后重新投屏');
                return false;
              }
            }

            async function handleImageFile(file) {
              if (!file) return;
              stopLive(true, '正在压缩并发送到小芽大屏…');
              const token = generation;
              const url = URL.createObjectURL(file);
              const img = new Image();
              try {
                img.src = url;
                await img.decode();
                if (token !== generation) return;
                const scale = Math.min(1, 1600 / Math.max(img.width, img.height));
                canvas.width = Math.round(img.width * scale);
                canvas.height = Math.round(img.height * scale);
                canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
                const blob = await new Promise(resolve => canvas.toBlob(resolve, 'image/jpeg', 0.86));
                if (token !== generation) return;
                if (!blob) throw new Error('图片编码失败');
                if (!await connect(token)) return;
                previewEl.src = URL.createObjectURL(blob);
                previewEl.style.display = 'block';
                stopBtn.style.display = 'flex';
                if (await sendBlob(blob, token) && token === generation) setStatus('已投送到小芽学习屏');
              } catch {
                if (token === generation) stopLive(true, '图片发送失败，请重新选择');
              } finally {
                URL.revokeObjectURL(url);
              }
            }

            for (const input of [camInput, imgInput]) {
              input.addEventListener('change', e => {
                handleImageFile(e.target.files[0]);
                e.target.value = '';
              });
            }

            liveBtn.addEventListener('click', async () => {
              if (liveStream) { stopLive(true); return; }
              if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
                setStatus('当前浏览器在 HTTP 局域网下未开放实时摄像头，请直接点上方「拍作业上大屏」或「选相册」');
                return;
              }
              stopLive(true, '正在开启镜头…');
              const token = generation;
              try {
                const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment', width: { ideal: 1280 } }, audio: false });
                if (token !== generation) { stream.getTracks().forEach(t => t.stop()); return; }
                liveStream = stream;
                video.srcObject = stream;
                await video.play();
                if (token !== generation || !await connect(token)) return;
                liveBtn.textContent = '⏹ 停止实时推流';
                stopBtn.style.display = 'flex';
                setStatus('实时画面推流中…');
                let sending = false;
                liveTimer = setInterval(() => {
                  if (token !== generation || sending || video.videoWidth === 0) return;
                  sending = true;
                  const s = Math.min(1, 1280 / video.videoWidth);
                  canvas.width = Math.round(video.videoWidth * s);
                  canvas.height = Math.round(video.videoHeight * s);
                  canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
                  canvas.toBlob(async blob => {
                    if (blob) await sendBlob(blob, token);
                    sending = false;
                  }, 'image/jpeg', 0.72);
                }, 140);
              } catch (err) {
                if (token === generation) stopLive(true, '无法开启实时镜头：' + err.message);
              }
            });

            stopBtn.addEventListener('click', () => stopLive(true));
            window.addEventListener('pagehide', () => stopLive(true));
          </script>
        </body>
        </html>
        """
    }
}
