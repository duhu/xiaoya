import CryptoKit
import Foundation
import OSLog
import XiaoyaAI
import XiaoyaCore

struct PlatformDesktopSnapshot: Codable, Equatable, Sendable {
    let deviceId: String
    let desiredRevision: Int64?
    let releaseId: String?
    let configDigest: String?
    let configJSON: String?
    let eventCursor: String

    var targetETag: String { "\"desktop-\(desiredRevision ?? 0)\"" }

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
        guard configDigest == "sha256:" + digest else { throw SnapshotIntegrityError.mismatch }
    }
}

private enum SnapshotIntegrityError: Error {
    case mismatch
}

private enum PlatformStreamEvent {
    case desktopConfigChanged(revision: Int64)
    case remoteCommand(PlatformRemoteCommandPayload)
}

private struct PlatformDesktopEvent {
    private struct Change: Decodable {
        let revision: Int64
        let releaseId: String
    }

    private var name = ""
    private var id = ""
    private var data: [String] = []

    mutating func read(line: String) throws -> PlatformStreamEvent? {
        if line.isEmpty {
            defer { self = PlatformDesktopEvent() }
            let rawData = Data(data.joined(separator: "\n").utf8)
            if name == "desktop.config.changed" {
                let change = try JSONDecoder().decode(Change.self, from: rawData)
                guard id.hasPrefix("de_"), let sequence = Int64(id.dropFirst(3)), sequence > 0,
                      change.revision > 0, !change.releaseId.isEmpty else {
                    throw PlatformPairingError.invalidResponse
                }
                return .desktopConfigChanged(revision: change.revision)
            }
            if name == "remote.command" {
                let cmd = try JSONDecoder().decode(PlatformRemoteCommandPayload.self, from: rawData)
                return .remoteCommand(cmd)
            }
            return nil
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
    private let stateURL: URL
    private let onChange: @Sendable () async -> Void
    private let onRemoteCommand: @Sendable (PlatformRemoteCommandPayload) async -> Void
    private let onGrowthScopeChanged: @Sendable (PlatformGrowthScope?) async -> Void
    private var desktopState: PlatformDesktopState?
    private var activeBinding: PlatformDeviceBinding?
    private var platformConnected = false
    private var remoteCommandAwaitingAck: String?
    private var configuration: ManagedDesktopConfiguration?
    private var editingBase: String?
    private var enabledApps: Set<String> = []
    private var liveApps: Set<String> = []
    private var launcherVersion = "1.0"
    private var feedbackInFlight = false
    private let sessions: PlatformRequestSessions
    private let streamSessions: PlatformRequestSessions
    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "DesktopSync")
    private let heartbeatInterval: Duration
    private let retryInterval: Duration
    private var queued: PlatformDesktopSnapshot?
    private var running = false

    public init(
        pairing: PlatformPairingClient,
        rootDirectory: URL,
        onChange: @escaping @Sendable () async -> Void = {},
        onRemoteCommand: @escaping @Sendable (PlatformRemoteCommandPayload) async -> Void = { _ in },
        onGrowthScopeChanged: @escaping @Sendable (PlatformGrowthScope?) async -> Void = { _ in }
    ) {
        self.init(
            pairing: pairing, rootDirectory: rootDirectory,
            heartbeatInterval: .seconds(30), retryInterval: .seconds(2),
            onChange: onChange, onRemoteCommand: onRemoteCommand, onGrowthScopeChanged: onGrowthScopeChanged
        )
    }

    init(
        pairing: PlatformPairingClient, rootDirectory: URL, heartbeatInterval: Duration,
        retryInterval: Duration, onChange: @escaping @Sendable () async -> Void = {},
        onRemoteCommand: @escaping @Sendable (PlatformRemoteCommandPayload) async -> Void = { _ in },
        onGrowthScopeChanged: @escaping @Sendable (PlatformGrowthScope?) async -> Void = { _ in }
    ) {
        self.pairing = pairing
        queueURL = rootDirectory.appendingPathComponent("platform-desktop-pending.json")
        let file = rootDirectory.appendingPathComponent("platform-desktop-state.json")
        stateURL = file
        self.onChange = onChange
        self.onRemoteCommand = onRemoteCommand
        self.onGrowthScopeChanged = onGrowthScopeChanged
        if let data = try? Data(contentsOf: file),
           var saved = try? JSONDecoder().decode(PlatformDesktopState.self, from: data) {
            if let snapshot = saved.effective, (try? snapshot.validate(for: saved.deviceId)) != nil {
                configuration = try? ManagedDesktopConfiguration.decode(snapshot: snapshot)
            }
            if configuration == nil { saved.effective = nil }
            desktopState = saved
        }
        self.heartbeatInterval = heartbeatInterval
        self.retryInterval = retryInterval
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        sessions = PlatformRequestSessions(configuration: configuration)

        let streamConfiguration = URLSessionConfiguration.ephemeral
        streamConfiguration.timeoutIntervalForRequest = 35
        streamConfiguration.timeoutIntervalForResource = 7 * 24 * 60 * 60
        streamConfiguration.httpShouldSetCookies = false
        streamConfiguration.urlCache = nil
        streamSessions = PlatformRequestSessions(configuration: streamConfiguration)
    }

    public func run(launcherVersion: String) async {
        guard !running else { return }
        running = true
        self.launcherVersion = launcherVersion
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
            let previousDeviceId = activeBinding?.identity.deviceId
            if activeBinding != binding {
                remoteCommandAwaitingAck = nil
                platformConnected = false
            }
            activeBinding = binding
            if previousDeviceId != binding?.identity.deviceId {
                editingBase = nil
            }
            await onGrowthScopeChanged(binding?.growthScope)
            guard let binding else {
                connection = nil
                platformConnected = false
                await onChange()
                continue
            }
            if desktopState?.deviceId != binding.identity.deviceId {
                desktopState = PlatformDesktopState(deviceId: binding.identity.deviceId)
                configuration = nil
            }
            loadQueue(for: binding)
            try? await applyQueued()
            await onChange()
            connection = Task { await runConnection(binding, launcherVersion: launcherVersion) }
        }
        connection?.cancel()
        await connection?.value
    }

    private func runConnection(_ binding: PlatformDeviceBinding, launcherVersion: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.subscribe(binding) }
            group.addTask { await self.heartbeat(binding, launcherVersion: launcherVersion) }
            group.addTask { await self.sendFeedback(binding) }
            await group.next()
            group.cancelAll()
        }
    }

    private func backoffDelay(consecutiveFailures: Int) -> Duration {
        let baseSeconds = Double(retryInterval.components.seconds)
            + Double(retryInterval.components.attoseconds) / 1_000_000_000_000_000_000.0
        guard baseSeconds > 0 else { return retryInterval }
        let clampedExponent = min(max(consecutiveFailures - 1, 0), 4)
        let capSeconds = max(baseSeconds, 30.0)
        let delay = min(capSeconds, baseSeconds * Double(1 << clampedExponent))
        return .milliseconds(Int64((delay * 1000.0).rounded()))
    }

    private func subscribe(_ binding: PlatformDeviceBinding) async {
        var consecutiveFailures = 0
        while !Task.isCancelled {
            do {
                let cursor = try await fetchAndQueue(binding)
                var request = binding.request(path: "events")
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                request.setValue(cursor, forHTTPHeaderField: "Last-Event-ID")
                let (bytes, response) = try await streamSessions.session(for: request).bytes(for: request)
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
                consecutiveFailures = 0
                await setPlatformConnected(true)
                var event = PlatformDesktopEvent()
                var buffer = Data()
                for try await byte in bytes {
                    // Blank lines delimit SSE events and must reach the parser.
                    guard buffer.count < 65_536 else { throw PlatformPairingError.invalidResponse }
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
                    if let parsed = try event.read(line: line) {
                        switch parsed {
                        case let .desktopConfigChanged(revision):
                            if revision > (queued?.desiredRevision ?? 0) {
                                _ = try await fetchAndQueue(binding)
                                guard (queued?.desiredRevision ?? 0) >= revision else {
                                    throw PlatformPairingError.invalidResponse
                                }
                            }
                        case let .remoteCommand(command):
                            if remoteCommandAwaitingAck != command.commandId {
                                await onRemoteCommand(command)
                                remoteCommandAwaitingAck = command.commandId
                            }
                            // Reconnect on a failed ACK so the platform can replay this command.
                            try await acknowledgeRemoteCommand(binding: binding, commandId: command.commandId)
                            remoteCommandAwaitingAck = nil
                        }
                    }
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                await setPlatformConnected(false)
                if await markRevoked(binding) { return }
            } catch {
                await setPlatformConnected(false)
                if Task.isCancelled { return }
                consecutiveFailures += 1
                logger.debug("Desktop event stream interrupted: \(error.localizedDescription, privacy: .private)")
            }
            let delay = consecutiveFailures > 0 ? backoffDelay(consecutiveFailures: consecutiveFailures) : retryInterval
            try? await Task.sleep(for: delay)
        }
    }

    private func heartbeat(_ binding: PlatformDeviceBinding, launcherVersion: String) async {
        while !Task.isCancelled {
            do {
                var request = binding.request(path: "heartbeat")
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let appliedRevision = desktopState?.effective?.desiredRevision.map { $0 as Any } ?? NSNull()
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "launcherVersion": launcherVersion,
                    "appliedRevision": appliedRevision,
                ])
                let heartbeat = try await load(Heartbeat.self, request: request)
                guard heartbeat.deviceId == binding.identity.deviceId else { throw PlatformPairingError.invalidResponse }
                await setPlatformConnected(true)
                if let revision = heartbeat.desiredRevision, revision > (queued?.desiredRevision ?? 0) {
                    _ = try await fetchAndQueue(binding)
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                await setPlatformConnected(false)
                if await markRevoked(binding) { return }
            } catch {
                await setPlatformConnected(false)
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
        guard activeBinding == binding else { throw CancellationError() }
        do {
            try snapshot.validate(for: binding.identity.deviceId)
        } catch SnapshotIntegrityError.mismatch {
            try await rejectDamagedSnapshot(snapshot)
            throw SnapshotIntegrityError.mismatch
        }

        // Heartbeat and SSE can fetch concurrently. A late response must not replace a newer queued revision.
        if let queued, (queued.desiredRevision ?? 0) > (snapshot.desiredRevision ?? 0) {
            return snapshot.eventCursor
        }
        if queued != snapshot {
            try JSONEncoder().encode(snapshot).write(to: queueURL, options: .atomic)
            queued = snapshot
        }
        try await applyQueued()
        return snapshot.eventCursor
    }

    private func loadQueue(for binding: PlatformDeviceBinding) {
        queued = nil
        guard let data = try? Data(contentsOf: queueURL),
              let snapshot = try? JSONDecoder().decode(PlatformDesktopSnapshot.self, from: data),
              (try? snapshot.validate(for: binding.identity.deviceId)) != nil else { return }
        queued = snapshot
    }

    public func updateAppPolicy(_ registry: AppRegistry) {
        enabledApps = Set(registry.enabledApps.map(\.manifest.id))
        liveApps = Set(registry.enabledApps.filter(\.supportsDesktopWidget).map(\.manifest.id))
    }

    func presentation() -> PlatformDesktopPresentation {
        let managed = activeBinding != nil || configuration != nil
        return PlatformDesktopPresentation(
            configuration: configuration, managed: managed,
            canEdit: !managed || (activeBinding != nil && configuration?.allowDesktopEditing != false),
            baseETag: activeBinding != nil ? (desktopState?.effective?.targetETag ?? "\"desktop-0\"") : nil,
            localEdit: desktopState?.edit
        )
    }

    func setEditing(_ editing: Bool, baseETag: String?) async throws {
        let display = presentation()
        guard display.managed else { return }
        if editing {
            guard display.canEdit else { throw DesktopPreferenceError.editingDisabled }
            guard let baseETag, baseETag == display.baseETag else { throw DesktopPreferenceError.conflict }
            editingBase = baseETag
        } else {
            editingBase = nil
            try await applyQueued()
        }
    }

    func savePreferences(layout: DesktopLayout, dock: DesktopDockConfig, baseETag: String) async throws -> JSONValue {
        guard var state = desktopState else { throw DesktopPreferenceError.editingDisabled }
        let display = presentation()
        let status: PlatformDesktopEdit.Status = if !display.canEdit {
            .blocked
        } else if baseETag != display.baseETag {
            .conflict
        } else {
            .queued
        }
        state.edit = PlatformDesktopEdit(
            baseETag: baseETag,
            content: .init(editId: "edit_" + UUID().uuidString.lowercased(), layout: layout, dock: dock),
            status: status
        )
        try persist(state)
        editingBase = nil
        if status == .blocked { throw DesktopPreferenceError.editingDisabled }
        if status == .conflict { throw DesktopPreferenceError.conflict }

        if let binding = activeBinding {
            do {
                try await flushFeedback(binding)
            } catch let error as PlatformPairingError where error.needsNewPairing {
                _ = await markRevoked(binding)
            } catch {
                logger.debug("Desktop edit queued: \(error.localizedDescription, privacy: .private)")
            }
        }
        try await applyQueued()
        switch desktopState?.edit?.status {
        case .blocked: throw DesktopPreferenceError.editingDisabled
        case .conflict: throw DesktopPreferenceError.conflict
        case .invalid: throw DesktopPreferenceError.invalid
        case .queued:
            return .object(["saved": .bool(false), "queued": .bool(true)])
        case nil:
            return .object(["saved": .bool(true)])
        }
    }

    public func homeClosed() async {
        editingBase = nil
        try? await applyQueued()
    }

    private func persist(_ next: PlatformDesktopState) throws {
        try JSONEncoder().encode(next).write(to: stateURL, options: .atomic)
        desktopState = next
    }

    private func applyQueued() async throws {
        guard let queued, let revision = queued.desiredRevision, let state = desktopState,
              state.deviceId == queued.deviceId, revision > (state.effective?.desiredRevision ?? 0),
              !failedOnCurrentLauncher(state, revision: revision) else { return }
        let next: ManagedDesktopConfiguration
        do {
            next = try ManagedDesktopConfiguration.decode(snapshot: queued)
            try next.validateApps(enabled: enabledApps, live: liveApps)
        } catch let rejection as ManagedDesktopConfiguration.Rejection {
            try await record(revision: revision, result: .failed, digest: queued.configDigest, reason: rejection.rawValue)
            return
        }
        if editingBase != nil && next.allowDesktopEditing {
            if state.latestResult?.revision != revision {
                try await record(revision: revision, result: .deferred, digest: queued.configDigest, reason: "DESKTOP_EDITING_IN_PROGRESS")
            }
            return
        }
        if !next.allowDesktopEditing { editingBase = nil }
        try await record(revision: revision, result: .applied, digest: queued.configDigest, applied: (queued, next))
    }

    private func failedOnCurrentLauncher(_ state: PlatformDesktopState, revision: Int64) -> Bool {
        state.latestResult?.revision == revision && state.latestResult?.result == .failed
            && state.latestResult?.launcherVersion == launcherVersion
    }

    private func rejectDamagedSnapshot(_ snapshot: PlatformDesktopSnapshot) async throws {
        guard let revision = snapshot.desiredRevision, let state = desktopState,
              state.deviceId == snapshot.deviceId, revision > (state.effective?.desiredRevision ?? 0),
              !failedOnCurrentLauncher(state, revision: revision) else { return }
        try await record(revision: revision, result: .failed, digest: nil, reason: "CONFIG_DIGEST_MISMATCH")
    }

    private func record(
        revision: Int64, result: PlatformDesktopReceipt.Result, digest: String?, reason: String? = nil,
        applied: (PlatformDesktopSnapshot, ManagedDesktopConfiguration)? = nil
    ) async throws {
        guard var state = desktopState else { return }
        let receipt = PlatformDesktopReceipt(
            revision: revision, result: result, configDigest: digest, launcherVersion: launcherVersion, reasonCode: reason
        )
        state.latestResult = receipt
        state.receipts.append(receipt)
        if let applied { state.effective = applied.0 }
        // The effective configuration, applied version and unsent receipt become visible together.
        try persist(state)
        if let applied {
            configuration = applied.1
            await onChange()
        }
    }

    private struct ReceiptAcknowledgment: Decodable {
        let receiptId: String
    }

    private struct EditAcknowledgment: Decodable {
        let editId: String
        let deviceId: String
    }

    private func sendFeedback(_ binding: PlatformDeviceBinding) async {
        var consecutiveFailures = 0
        while !Task.isCancelled {
            do {
                try await applyQueued()
                try await flushFeedback(binding)
                consecutiveFailures = 0
            } catch let error as PlatformPairingError where error.needsNewPairing {
                if await markRevoked(binding) { return }
            } catch {
                if Task.isCancelled { return }
                consecutiveFailures += 1
                logger.debug("Desktop feedback queued: \(error.localizedDescription, privacy: .private)")
            }
            let delay = consecutiveFailures > 0 ? backoffDelay(consecutiveFailures: consecutiveFailures) : retryInterval
            try? await Task.sleep(for: delay)
        }
    }

    private func flushFeedback(_ binding: PlatformDeviceBinding) async throws {
        guard !feedbackInFlight, activeBinding == binding else { return }
        feedbackInFlight = true
        defer { feedbackInFlight = false }

        while let receipt = desktopState?.receipts.first {
            var request = binding.request(path: "desktop/receipts")
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(receipt)
            let acknowledgment = try await load(ReceiptAcknowledgment.self, request: request)
            guard acknowledgment.receiptId == receipt.receiptId else { throw PlatformPairingError.invalidResponse }
            guard var state = desktopState, activeBinding == binding else { return }
            state.receipts.removeAll { $0.receiptId == receipt.receiptId }
            try persist(state)
        }

        guard let edit = desktopState?.edit, edit.status == .queued else { return }
        var request = binding.request(path: "desktop/preferences")
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(edit.baseETag, forHTTPHeaderField: "If-Match")
        request.httpBody = try JSONEncoder().encode(edit.content)
        let failure: PlatformDesktopEdit.Status?
        do {
            let acknowledgment = try await load(EditAcknowledgment.self, request: request, status: 201)
            guard acknowledgment.editId == edit.content.editId, acknowledgment.deviceId == binding.identity.deviceId else {
                throw PlatformPairingError.invalidResponse
            }
            failure = nil
        } catch PlatformPairingError.rejected(code: "DESKTOP_ETAG_MISMATCH", message: _) {
            failure = .conflict
        } catch PlatformPairingError.rejected(code: "DESKTOP_EDITING_DISABLED", message: _) {
            failure = .blocked
        } catch PlatformPairingError.rejected(code: "INVALID_DESKTOP_CONFIG", message: _) {
            failure = .invalid
        }
        guard var state = desktopState, activeBinding == binding,
              state.edit?.content.editId == edit.content.editId else { return }
        if let failure {
            state.edit?.status = failure
        } else {
            state.edit = nil
        }
        try persist(state)
        await onChange()
        _ = try await fetchAndQueue(binding)
    }

    public func syncGrowthEvents(
        _ events: [PlatformGrowthSyncEvent],
        scope: PlatformGrowthScope
    ) async throws -> PlatformGrowthSyncResponse? {
        guard !events.isEmpty, let binding = activeBinding, binding.growthScope == scope else { return nil }
        var request = binding.request(path: "growth/events")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PlatformGrowthSyncRequest(events: events))
        return try await load(PlatformGrowthSyncResponse.self, request: request, status: 200, binding: binding)
    }

    public func redeemGrowthGift(
        giftId: String,
        idempotencyKey: String,
        scope: PlatformGrowthScope,
        cardCost: Int? = nil
    ) async throws -> PlatformGrowthGiftRedeemResponse? {
        guard let binding = activeBinding, binding.growthScope == scope else { return nil }
        let encodedId = giftId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? giftId
        var request = binding.request(path: "growth/gifts/\(encodedId)/redeem")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        if let cardCost {
            request.setValue(String(cardCost), forHTTPHeaderField: "X-Xiaoya-Card-Cost")
        }
        request.httpBody = Data("{}".utf8)
        return try await load(PlatformGrowthGiftRedeemResponse.self, request: request, status: 201, binding: binding)
    }

    public func issueManualLearningCard(
        _ payload: PlatformManualCardIssueRequest,
        scope: PlatformGrowthScope
    ) async throws -> PlatformManualCardIssueResponse? {
        guard let binding = activeBinding, binding.growthScope == scope else { return nil }
        var request = binding.request(path: "growth/cards/manual")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        return try await load(PlatformManualCardIssueResponse.self, request: request, status: 201, binding: binding)
    }

    private func setPlatformConnected(_ connected: Bool) async {
        guard platformConnected != connected else { return }
        platformConnected = connected
        await onChange()
    }

    public func isConnectedToPlatform() -> Bool {
        activeBinding != nil && platformConnected
    }

    public func hasActiveBinding() -> Bool {
        activeBinding != nil
    }

    public func fetchGrowthSnapshot(scope: PlatformGrowthScope) async throws -> PlatformGrowthSnapshot? {
        guard let binding = activeBinding, binding.growthScope == scope else { return nil }
        let request = binding.request(path: "growth")
        return try await load(PlatformGrowthSnapshot.self, request: request, status: 200, binding: binding)
    }

    public func fetchGrowthSnapshotData() async throws -> Data? {
        guard let binding = activeBinding else { return nil }
        let request = binding.request(path: "growth")
        return try await loadRawData(request: request, status: 200, binding: binding)
    }

    public func fetchModelRegistry(scope: PlatformGrowthScope) async throws -> Data? {
        guard let binding = activeBinding, binding.growthScope == scope else { return nil }
        var request = binding.request(path: "models")
        request.timeoutInterval = 3
        let data = try await loadRawData(request: request, status: 200, binding: binding)
        return activeBinding == binding ? data : nil
    }

    /// Returns the authenticated platform endpoint for helper tools (passed via process environment, never argv).
    public func helperExamExtractCredentials() -> (url: URL, authorization: String)? {
        guard let binding = activeBinding else { return nil }
        let req = binding.request(path: "models/exam/extract")
        guard let url = req.url, let auth = req.value(forHTTPHeaderField: "Authorization"), !auth.isEmpty else {
            return nil
        }
        return (url, auth)
    }

    /// Returns authenticated platform-managed multimodal chat credentials (`/api/v1/device/models/chat/completions`)
    /// so both the host desktop OS and sandboxed helpers can reuse family `/admin/models` routing without client keys.
    public func helperAIChatCredentials() -> XiaoyaAIEndpointConfig? {
        guard let binding = activeBinding else { return nil }
        let chatReq = binding.request(path: "models/chat/completions")
        let modelsReq = binding.request(path: "models")
        guard let chatURL = chatReq.url,
              let auth = chatReq.value(forHTTPHeaderField: "Authorization"),
              !auth.isEmpty else {
            return nil
        }
        return .platformManaged(
            chatCompletionsURL: chatURL,
            authorization: auth,
            modelsRegistryURL: modelsReq.url
        )
    }

    /// Returns authenticated platform speech endpoints (`/models/speech/transcriptions` + `/models/speech/tts`)
    /// so helper apps reuse the exact same family Qwen-ASR & TTS pipeline as Dabing and Hanzi.
    public func helperSpeechCredentials() -> XiaoyaAISpeechEndpointConfig? {
        guard let binding = activeBinding else { return nil }
        let asrReq = binding.request(path: "models/speech/transcriptions")
        let ttsReq = binding.request(path: "models/speech/tts")
        guard let asrURL = asrReq.url,
              let ttsURL = ttsReq.url,
              let auth = asrReq.value(forHTTPHeaderField: "Authorization"),
              !auth.isEmpty else {
            return nil
        }
        return XiaoyaAISpeechEndpointConfig(
            transcriptionsURL: asrURL,
            ttsURL: ttsURL,
            authorization: auth
        )
    }

    /// Creates a platform-authenticated streaming AI chat transport backed by family `/admin/models`.
    public func makePlatformAIChatTransport() -> XiaoyaAIOpenAIChatTransport? {
        guard let config = helperAIChatCredentials() else { return nil }
        return XiaoyaAIOpenAIChatTransport(endpoint: config)
    }

    /// Streams a unified OS-level multimodal/text chat turn through `POST /api/v1/device/models/chat/completions`.
    /// Enforces binding staleness checks and marks the device binding revoked on HTTP 401 consistently with other platform APIs.
    public func streamAIChat(_ request: XiaoyaAIChatRequest) throws -> AsyncThrowingStream<XiaoyaAIStreamEvent, Error> {
        guard let binding = activeBinding,
              let config = helperAIChatCredentials() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录小芽家庭账号。")
        }
        let transport = XiaoyaAIOpenAIChatTransport(endpoint: config)
        return AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                do {
                    for try await event in transport.streamChat(request) {
                        if Task.isCancelled { break }
                        guard let self, await self.isActiveBinding(binding) else {
                            throw CancellationError()
                        }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let aiError as XiaoyaAIChatError {
                    if case .deviceAuthRequired = aiError, let self {
                        await self.handlePlatformAuthRevocation(for: binding)
                    }
                    continuation.finish(throwing: aiError)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func isActiveBinding(_ binding: PlatformDeviceBinding) -> Bool {
        activeBinding == binding
    }

    private func handlePlatformAuthRevocation(for binding: PlatformDeviceBinding) async {
        guard activeBinding == binding else { return }
        await setPlatformConnected(false)
        _ = await markRevoked(binding)
    }

    public struct SpeechTranscription: Decodable, Sendable {
        public let text: String
        public let durationMs: Int
    }

    public func transcribeSpeech(_ audio: Data, language: String? = nil) async throws -> SpeechTranscription {
        guard let binding = activeBinding else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录小芽家庭账号。")
        }
        var request = binding.request(path: "models/speech/transcriptions")
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("audio/wav", forHTTPHeaderField: "Content-Type")
        if let language = language?.trimmingCharacters(in: .whitespacesAndNewlines), !language.isEmpty {
            request.setValue(language, forHTTPHeaderField: "X-Speech-Language")
        }
        request.httpBody = audio
        let result = try await load(SpeechTranscription.self, request: request)
        guard activeBinding == binding else { throw CancellationError() }
        return result
    }

    public func requestDabingTurn(_ payload: PlatformDabingTurnRequest) async throws -> PlatformDabingTurnResponse {
        guard let binding = activeBinding else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录小芽家庭账号。")
        }
        var request = binding.request(path: "dabing/turn")
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let result = try await load(PlatformDabingTurnResponse.self, request: request, binding: binding)
        guard activeBinding == binding else { throw CancellationError() }
        return result
    }

    public func synthesizeSpeech(_ payload: PlatformSpeechTTSRequest) async throws -> PlatformSpeechTTSResult {
        guard let binding = activeBinding else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录小芽家庭账号。")
        }
        var request = binding.request(path: "models/speech/tts")
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await sessions.session(for: request).data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PlatformPairingError.invalidResponse
        }
        if http.statusCode != 200 {
            let error = Self.responseError(data)
            if error.needsNewPairing || http.statusCode == 401 {
                await setPlatformConnected(false)
                _ = await markRevoked(binding)
            }
            throw error
        }
        guard activeBinding == binding else { throw CancellationError() }
        guard !data.isEmpty else { throw PlatformPairingError.invalidResponse }
        let mimeType = http.mimeType ?? http.value(forHTTPHeaderField: "Content-Type") ?? "audio/mpeg"
        let voiceId = http.value(forHTTPHeaderField: "X-Xiaoya-Voice-Id")
        let parsedSpeed = http.value(forHTTPHeaderField: "X-Xiaoya-TTS-Speed").flatMap(Float.init) ?? 1.0
        let playbackSpeed = min(1.3, max(0.7, parsedSpeed))
        let isFailover = http.value(forHTTPHeaderField: "X-Xiaoya-TTS-Failover") == "1"
        return PlatformSpeechTTSResult(
            audioData: data,
            mimeType: mimeType,
            voiceId: voiceId,
            playbackSpeed: playbackSpeed,
            isFailover: isFailover
        )
    }

    public func suggestedHanziWords(character: String, pinyin: String, candidates: [String]) async throws -> [String] {
        struct Query: Encodable {
            let character: String
            let pinyin: String
            let candidates: [String]
        }
        struct Response: Decodable { let words: [String] }
        guard let binding = activeBinding else { return [] }
        var request = binding.request(path: "hanzi/words")
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Query(character: character, pinyin: pinyin, candidates: candidates))
        let result = try await load(Response.self, request: request)
        guard activeBinding == binding else { throw CancellationError() }
        return result.words
    }

    private struct FocusObservationAvailability: Decodable {
        let ready: Bool
    }

    public struct FocusObservation: Decodable, Sendable {
        public enum State: String, Decodable, Sendable {
            case focus, distracted, interrupted, unclear
        }

        public let state: State
        public let observation: String
        public let confidence: Double

        public init(state: State, observation: String, confidence: Double) {
            self.state = state
            self.observation = observation
            self.confidence = confidence
        }
    }

    public func prepareFocusObservation(for scope: PlatformGrowthScope) async throws {
        guard let binding = activeBinding, binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先登录小芽家庭账号。")
        }
        let result = try await load(FocusObservationAvailability.self, request: binding.request(path: "focus-observation"))
        guard activeBinding == binding else { throw CancellationError() }
        guard result.ready else { throw PlatformPairingError.invalidResponse }
    }

    public func observeFocusFrame(_ jpeg: Data, for scope: PlatformGrowthScope) async throws -> FocusObservation {
        guard let binding = activeBinding, binding.growthScope == scope else { throw CancellationError() }
        var request = binding.request(path: "focus-observation")
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.httpBody = jpeg
        let result = try await load(FocusObservation.self, request: request)
        guard activeBinding == binding else { throw CancellationError() }
        return result
    }

    public func reportFocusState(_ payload: PlatformDeviceFocusStatePayload) async {
        guard let binding = activeBinding else { return }
        var request = binding.request(path: "focus-state")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONEncoder().encode(payload) else { return }
        request.httpBody = body
        _ = try? await sessions.session(for: request).data(for: request)
    }

    private func acknowledgeRemoteCommand(binding: PlatformDeviceBinding, commandId: String) async throws {
        var request = binding.request(path: "commands/\(commandId)/ack")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        let ack = try await load(PlatformRemoteCommandAck.self, request: request)
        guard ack.commandId == commandId, ack.deviceId == binding.identity.deviceId, ack.status == "acked" else {
            throw PlatformPairingError.invalidResponse
        }
    }

    private func loadRawData(
        request: URLRequest, status: Int = 200, binding: PlatformDeviceBinding? = nil
    ) async throws -> Data {
        let (data, response) = try await sessions.session(for: request).data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PlatformPairingError.invalidResponse }
        if response.statusCode != status {
            let error = Self.responseError(data)
            if error.needsNewPairing || response.statusCode == 401, let target = binding ?? activeBinding {
                await setPlatformConnected(false)
                _ = await markRevoked(target)
            }
            throw error
        }
        return data
    }

    private func load<Value: Decodable>(
        _ type: Value.Type, request: URLRequest, status: Int = 200, binding: PlatformDeviceBinding? = nil
    ) async throws -> Value {
        let data = try await loadRawData(request: request, status: status, binding: binding)
        return try JSONDecoder().decode(type, from: data)
    }

    private static func responseError(_ data: Data) -> PlatformPairingError {
        if let response = try? JSONDecoder().decode(PlatformPairingClient.ErrorEnvelope.self, from: data) {
            return .rejected(code: response.error.code, message: response.error.message)
        }
        return .invalidResponse
    }
}
