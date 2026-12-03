import CryptoKit
import Foundation
import OSLog

struct PlatformDesktopSnapshot: Codable, Equatable, Sendable {
    let deviceId: String
    let desiredRevision: Int64?
    let releaseId: String?
    let configDigest: String?
    let configJSON: String?
    let eventCursor: String

    var sequence: Int64? {
        guard eventCursor.hasPrefix("de_"), let sequence = Int64(eventCursor.dropFirst(3)),
              sequence >= 0, eventCursor == "de_\(sequence)" else { return nil }
        return sequence
    }

    func validate(for deviceId: String) throws {
        guard self.deviceId == deviceId, sequence != nil else {
            throw PlatformPairingError.invalidResponse
        }
        guard let desiredRevision else {
            if releaseId == nil, configDigest == nil, configJSON == nil { return }
            throw PlatformPairingError.invalidResponse
        }
        guard desiredRevision > 0, let releaseId, !releaseId.isEmpty, let configJSON, let configDigest,
              configJSON.utf8.count <= 128 * 1024 else {
            throw PlatformPairingError.invalidResponse
        }
        let digest = SHA256.hash(data: Data(configJSON.utf8)).map { String(format: "%02x", $0) }.joined()
        guard configDigest == "sha256:" + digest else { throw PlatformPairingError.invalidResponse }
    }
}

private struct PlatformDesktopEvent {
    private struct Change: Decodable {
        let revision: Int64
        let releaseId: String
    }

    private var name = ""
    private var id = ""
    private var data: [String] = []

    mutating func read(line: String) throws -> Int64? {
        if line.isEmpty {
            defer { self = PlatformDesktopEvent() }
            if name != "desktop.config.changed" { return nil }
            let change = try JSONDecoder().decode(Change.self, from: Data(data.joined(separator: "\n").utf8))
            guard id.hasPrefix("de_"), let sequence = Int64(id.dropFirst(3)), sequence > 0,
                  change.revision > 0, !change.releaseId.isEmpty else {
                throw PlatformPairingError.invalidResponse
            }
            return change.revision
        }
        let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let value = String(parts[1].first == " " ? parts[1].dropFirst() : parts[1])
        switch parts[0] {
        case "event": name = value
        case "id": id = value
        case "data": data.append(value)
        default: break
        }
        return nil
    }
}

public actor PlatformDesktopSync {
    private struct Heartbeat: Decodable {
        let deviceId: String
        let desiredRevision: Int64?
    }

    private let pairing: PlatformPairingClient
    private let queueURL: URL
    private let session: URLSession
    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "DesktopSync")
    private let heartbeatInterval: Duration
    private let retryInterval: Duration
    private var queued: PlatformDesktopSnapshot?
    private var running = false

    public init(pairing: PlatformPairingClient, rootDirectory: URL) {
        self.init(pairing: pairing, rootDirectory: rootDirectory, heartbeatInterval: .seconds(30), retryInterval: .seconds(2))
    }

    init(
        pairing: PlatformPairingClient, rootDirectory: URL, heartbeatInterval: Duration, retryInterval: Duration
    ) {
        self.pairing = pairing
        queueURL = rootDirectory.appendingPathComponent("platform-desktop-pending.json")
        self.heartbeatInterval = heartbeatInterval
        self.retryInterval = retryInterval
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 5 * 60
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoPlatformRedirects(), delegateQueue: nil)
    }

    public func run(launcherVersion: String) async {
        guard !running else { return }
        running = true
        defer { running = false }

        while !Task.isCancelled {
            do {
                await watchBindings(try await pairing.bindingUpdates(), launcherVersion: launcherVersion)
                return
            } catch {
                logger.error("Unable to read desktop pairing: \(error.localizedDescription, privacy: .private)")
                try? await Task.sleep(for: retryInterval)
            }
        }
    }

    public func refreshConnection() async {
        try? await pairing.refreshBinding()
    }

    private func watchBindings(_ updates: AsyncStream<PlatformDeviceBinding?>, launcherVersion: String) async {
        var connection: Task<Void, Never>?
        for await binding in updates {
            connection?.cancel()
            await connection?.value
            if Task.isCancelled { break }
            guard let binding else {
                connection = nil
                continue
            }
            loadQueue(for: binding)
            connection = Task { await runConnection(binding, launcherVersion: launcherVersion) }
        }
        connection?.cancel()
        await connection?.value
    }

    private func runConnection(_ binding: PlatformDeviceBinding, launcherVersion: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.subscribe(binding) }
            group.addTask { await self.heartbeat(binding, launcherVersion: launcherVersion) }
            await group.next()
            group.cancelAll()
        }
    }

    private func subscribe(_ binding: PlatformDeviceBinding) async {
        while !Task.isCancelled {
            do {
                let cursor = try await fetchAndQueue(binding)
                var request = binding.request(path: "events")
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                request.setValue(cursor, forHTTPHeaderField: "Last-Event-ID")
                let (bytes, response) = try await session.bytes(for: request)
                guard let response = response as? HTTPURLResponse else {
                    throw PlatformPairingError.invalidResponse
                }
                if response.statusCode != 200 {
                    var body = Data()
                    for try await byte in bytes {
                        guard body.count < 4096 else { throw PlatformPairingError.invalidResponse }
                        body.append(byte)
                    }
                    throw Self.responseError(body)
                }
                guard response.mimeType == "text/event-stream" else { throw PlatformPairingError.invalidResponse }
                var event = PlatformDesktopEvent()
                var buffer = Data()
                for try await byte in bytes {
                    // Blank lines delimit SSE events and must reach the parser.
                    guard buffer.count < 4096 else { throw PlatformPairingError.invalidResponse }
                    if byte != 0x0A {
                        buffer.append(byte)
                        continue
                    }
                    try Task.checkCancellation()
                    if buffer.last == 0x0D { buffer.removeLast() }
                    guard let line = String(data: buffer, encoding: .utf8) else {
                        throw PlatformPairingError.invalidResponse
                    }
                    buffer.removeAll(keepingCapacity: true)
                    if let revision = try event.read(line: line), revision > (queued?.desiredRevision ?? 0) {
                        _ = try await fetchAndQueue(binding)
                        guard (queued?.desiredRevision ?? 0) >= revision else {
                            throw PlatformPairingError.invalidResponse
                        }
                    }
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                if await markRevoked(binding) { return }
            } catch {
                if Task.isCancelled { return }
                logger.debug("Desktop event stream interrupted: \(error.localizedDescription, privacy: .private)")
            }
            try? await Task.sleep(for: retryInterval)
        }
    }

    private func heartbeat(_ binding: PlatformDeviceBinding, launcherVersion: String) async {
        while !Task.isCancelled {
            do {
                var request = binding.request(path: "heartbeat")
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "launcherVersion": launcherVersion,
                    "appliedRevision": NSNull()
                ])
                let heartbeat = try await load(Heartbeat.self, request: request)
                guard heartbeat.deviceId == binding.identity.deviceId else { throw PlatformPairingError.invalidResponse }
                if let revision = heartbeat.desiredRevision, revision > (queued?.desiredRevision ?? 0) {
                    _ = try await fetchAndQueue(binding)
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                if await markRevoked(binding) { return }
            } catch {
                if Task.isCancelled { return }
                logger.debug("Desktop heartbeat interrupted: \(error.localizedDescription, privacy: .private)")
            }
            try? await Task.sleep(for: heartbeatInterval)
        }
    }

    private func markRevoked(_ binding: PlatformDeviceBinding) async -> Bool {
        do {
            try Task.checkCancellation()
            try await pairing.invalidateBinding(binding)
            return true
        } catch {
            logger.error("Unable to clear desktop pairing: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    private func fetchAndQueue(_ binding: PlatformDeviceBinding) async throws -> String {
        let snapshot = try await load(PlatformDesktopSnapshot.self, request: binding.request(path: "desktop"))
        try Task.checkCancellation()
        try snapshot.validate(for: binding.identity.deviceId)

        // Heartbeat and SSE can fetch concurrently. A late response must not replace a newer queued revision.
        if let queued, (queued.desiredRevision ?? 0) > (snapshot.desiredRevision ?? 0) {
            return queued.eventCursor
        }
        if queued != snapshot {
            try JSONEncoder().encode(snapshot).write(to: queueURL, options: .atomic)
            queued = snapshot
        }
        return snapshot.eventCursor
    }

    private func loadQueue(for binding: PlatformDeviceBinding) {
        queued = nil
        guard let data = try? Data(contentsOf: queueURL),
              let snapshot = try? JSONDecoder().decode(PlatformDesktopSnapshot.self, from: data),
              (try? snapshot.validate(for: binding.identity.deviceId)) != nil else { return }
        queued = snapshot
    }

    private func load<Value: Decodable>(_ type: Value.Type, request: URLRequest) async throws -> Value {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PlatformPairingError.invalidResponse }
        if response.statusCode != 200 { throw Self.responseError(data) }
        return try JSONDecoder().decode(type, from: data)
    }

    private static func responseError(_ data: Data) -> PlatformPairingError {
        if let response = try? JSONDecoder().decode(PlatformPairingClient.ErrorEnvelope.self, from: data) {
            return .rejected(code: response.error.code, message: response.error.message)
        }
        return .invalidResponse
    }
}
