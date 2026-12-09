import Foundation
import XiaoyaCore

/// Remote response payload for `GET /api/v1/device/chinese-study/today?date=YYYY-MM-DD`.
public struct PlatformChineseStudyTodayResponse: Codable, Equatable, Sendable {
    public let snapshot: ChineseStudyLocalSnapshot
}

extension PlatformPairingClient {
    public static let localChineseStudyOwnerKey = "local"

    public func currentChineseStudyOwnerKey() -> String {
        if let binding = try? deviceBinding() {
            return binding.growthScope.ownerKey
        }
        return Self.localChineseStudyOwnerKey
    }

    public func loadChineseStudySnapshot(ownerKey: String? = nil) throws -> ChineseStudyLocalSnapshot? {
        guard let store = chineseStudyStore else { return nil }
        let key = ownerKey ?? currentChineseStudyOwnerKey()
        return try store.loadSnapshot(ownerKey: key)
    }

    public func saveChineseStudySnapshot(_ snapshot: ChineseStudyLocalSnapshot, ownerKey: String? = nil) throws {
        guard let store = chineseStudyStore else { return }
        let key = ownerKey ?? currentChineseStudyOwnerKey()
        try store.saveSnapshot(snapshot, ownerKey: key)
    }

    public func enqueueChineseStudyAction(_ item: ChineseStudyOutboxItem, ownerKey: String? = nil) throws {
        guard let store = chineseStudyStore else { return }
        let key = ownerKey ?? currentChineseStudyOwnerKey()
        try store.enqueue(item, ownerKey: key)
    }

    /// Pulls today's synced Chinese study snapshot from `/api/v1/device/chinese-study/today?date=...`.
    /// Returns `nil` when the paired platform has not yet deployed migration 017 (`404 NOT_FOUND`)
    /// so the native kid UI smoothly continues with its offline GRDB snapshot.
    public func fetchChineseStudyToday(
        day: StudyDay,
        scope: PlatformGrowthScope
    ) async throws -> ChineseStudyLocalSnapshot? {
        guard let binding = try deviceBinding(), binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var request = binding.request(path: "chinese-study/today")
        guard var components = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw PlatformPairingError.invalidAddress
        }
        components.queryItems = [URLQueryItem(name: "date", value: day.rawValue)]
        request.url = components.url

        let (data, response) = try await performRawRequest(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode == 404 {
            return nil
        }
        if response.statusCode != 200 {
            let error = Self.decodeError(data)
            if error.needsNewPairing { try invalidateBinding(binding) }
            throw error
        }
        let decoded = try JSONDecoder().decode(PlatformChineseStudyTodayResponse.self, from: data)
        if let store = chineseStudyStore {
            try? store.saveSnapshot(decoded.snapshot, ownerKey: binding.growthScope.ownerKey)
        }
        return decoded.snapshot
    }

    /// Drains queued Chinese study actions in FIFO order inside the shared 8-second `platformStudySyncTask`.
    /// Returns `true` when at least one action was accepted by the platform (signaling growth hydration).
    @discardableResult
    public func syncPendingChineseStudy() async -> Bool {
        guard let store = chineseStudyStore, !chineseStudySyncInFlight else { return false }
        guard let binding = try? deviceBinding() else { return false }
        chineseStudySyncInFlight = true
        defer { chineseStudySyncInFlight = false }

        let owner = binding.growthScope.ownerKey
        var syncedAny = false
        do {
            while !Task.isCancelled, try deviceBinding() == binding {
                let pending = try store.pendingOutbox(ownerKey: owner, limit: 20)
                guard !pending.isEmpty else { return syncedAny }

                for item in pending {
                    guard !Task.isCancelled, try deviceBinding() == binding else { return syncedAny }
                    let path: String
                    switch item.kind {
                    case .completeYesterdayFix:
                        path = "chinese-study/yesterday-fix/complete"
                    case .submitDictationSession:
                        path = "chinese-study/dictation/sessions"
                    case .submitHandwritingCheck:
                        path = "chinese-study/handwriting/checks"
                    }

                    var upload = binding.request(path: path)
                    upload.httpMethod = "POST"
                    upload.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    upload.setValue(item.eventId, forHTTPHeaderField: "Idempotency-Key")
                    upload.httpBody = item.payload

                    let (data, response) = try await performRawRequest(upload)
                    guard try deviceBinding() == binding else { return syncedAny }

                    if (200...299).contains(response.statusCode) {
                        try store.acknowledge(eventIds: [item.eventId], ownerKey: owner)
                        syncedAny = true
                    } else if response.statusCode == 404 {
                        let err = Self.decodeError(data)
                        if case let .rejected(code, _) = err, code == "NOT_FOUND" {
                            // Platform route not yet deployed — keep queued offline without dropping data.
                            return syncedAny
                        }
                        // Resource-level 404 (e.g. HANDWRITING_CHECK_NOT_FOUND for stale/seed ID) cannot succeed on retry;
                        // acknowledge it so it never deadlocks the FIFO outbox.
                        try store.acknowledge(eventIds: [item.eventId], ownerKey: owner)
                    } else if response.statusCode == 400 || response.statusCode == 409 || response.statusCode == 422 {
                        // Permanent client/validation rejection — drop from outbox so subsequent real sessions continue syncing.
                        try store.acknowledge(eventIds: [item.eventId], ownerKey: owner)
                    } else {
                        if Self.decodeError(data).needsNewPairing {
                            try invalidateBinding(binding)
                        }
                        return syncedAny
                    }
                }
            }
        } catch {
            // Keep queued items persisted in XiaoyaDatabase for automatic retry when online.
        }
        return syncedAny
    }
}
