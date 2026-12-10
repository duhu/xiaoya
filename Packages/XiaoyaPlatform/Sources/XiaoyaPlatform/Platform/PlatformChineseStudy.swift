import Foundation
import XiaoyaCore

/// Remote response payload for `GET /api/v1/device/chinese-study/today?date=YYYY-MM-DD`.
public struct PlatformChineseStudyTodayResponse: Codable, Equatable, Sendable {
    public let snapshot: ChineseStudyLocalSnapshot
    public let activePests: [PlatformGrowthPestDTO]?
}

public struct PlatformChineseStudyWordExtractResponse: Codable, Equatable, Sendable {
    public let candidates: [ChineseStudyExtractedWordCandidate]
}

public struct PlatformChineseStudyAddWordsResponse: Codable, Equatable, Sendable {
    public let count: Int
}

public struct PlatformChineseStudySubmitReceiptResponse: Codable, Equatable, Sendable {
    public let growthReward: ChineseStudyGrowthRewardReceipt?
}

public struct PlatformChineseStudyPhotoUploadResponse: Codable, Equatable, Sendable {
    public let photoId: String
    public let url: String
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
        var merged = decoded.snapshot
        if let store = chineseStudyStore {
            let ownerKey = binding.growthScope.ownerKey
            // Preserve any locally added words still queued in the offline outbox so they are never silently wiped.
            if let pending = try? store.pendingOutbox(ownerKey: ownerKey, limit: 50) {
                let pendingAddWordItems = pending.filter { $0.kind == .addWords }
                if !pendingAddWordItems.isEmpty {
                    let decoder = JSONDecoder()
                    var existingTexts = Set(merged.words.map(\.text))
                    for item in pendingAddWordItems {
                        if let payload = try? decoder.decode(ChineseStudyAddWordsPayload.self, from: item.payload) {
                            for token in payload.words where !token.isEmpty && !existingTexts.contains(token) {
                                existingTexts.insert(token)
                                merged.words.append(DictationWord(
                                    id: "dw_pending_\(UUID().uuidString.prefix(8).lowercased())",
                                    text: token,
                                    sources: [.homeworkPinyin],
                                    status: .active,
                                    srsStage: 0,
                                    nextReviewDay: day
                                ))
                            }
                        }
                    }
                }
            }
            try? store.saveSnapshot(merged, ownerKey: ownerKey)
        }
        return merged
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
                    case .addWords:
                        path = "chinese-study/words"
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

    // MARK: - 小芽语文 v2 AI & Device Word Entry Endpoints

    public func addChineseStudyWords(
        words: [String],
        day: StudyDay,
        note: String = "孩子端录入",
        source: String = "homework_pinyin"
    ) async throws -> Int {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct Req: Encodable { let words: [String]; let day: String; let note: String; let source: String }
        var req = binding.request(path: "chinese-study/words")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Req(words: words, day: day.rawValue, note: note, source: source))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudyAddWordsResponse.self, from: data).count) ?? words.count
    }

    public func extractChineseStudyWords(
        imageData: Data,
        mimeType: String = "image/jpeg"
    ) async throws -> [ChineseStudyExtractedWordCandidate] {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/words/extract-from-image")
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 85
        req.httpBody = imageData
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyWordExtractResponse.self, from: data).candidates
    }

    public func aiGradeChineseDictation(
        imageData: Data,
        targetWords: [String]
    ) async throws -> ChineseStudyDictationAIGradeResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        struct Req: Encodable { let imageBase64: String; let targetWords: [String] }
        var req = binding.request(path: "chinese-study/dictation/ai-grade")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 85
        req.httpBody = try JSONEncoder().encode(Req(
            imageBase64: imageData.base64EncodedString(),
            targetWords: targetWords
        ))
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseStudyDictationAIGradeResponse.self, from: data)
    }

    public func uploadChineseHandwritingPhoto(
        checkId: String,
        day: StudyDay,
        imageData: Data,
        mimeType: String = "image/jpeg"
    ) async throws -> String {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/photos")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [
                URLQueryItem(name: "checkId", value: checkId),
                URLQueryItem(name: "date", value: day.rawValue),
            ]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.httpBody = imageData
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformChineseStudyPhotoUploadResponse.self, from: data).url
    }

    public func aiScoreChineseHandwriting(
        checkId: String,
        day: StudyDay,
        imageData: Data,
        mimeType: String = "image/jpeg"
    ) async throws -> ChineseStudyHandwritingAIScoreResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/ai-score")
        if var comps = req.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) {
            comps.queryItems = [
                URLQueryItem(name: "checkId", value: checkId),
                URLQueryItem(name: "date", value: day.rawValue),
            ]
            req.url = comps.url
        }
        req.httpMethod = "POST"
        req.setValue(mimeType, forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 85
        req.httpBody = imageData
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(ChineseStudyHandwritingAIScoreResponse.self, from: data)
    }

    /// Submits a dictation session directly online to get the immediate Growth Engine v4 reward receipt.
    public func submitChineseDictationSessionDirect(
        _ payload: ChineseStudyDictationSessionPayload,
        idempotencyKey: String
    ) async throws -> ChineseStudyGrowthRewardReceipt? {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/dictation/sessions")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudySubmitReceiptResponse.self, from: data))?.growthReward
    }

    /// Fetches the latest authoritative Growth Engine v4 snapshot immediately after a study submission.
    public func fetchGrowthSnapshot(scope: PlatformGrowthScope) async throws -> PlatformGrowthSnapshot? {
        guard let binding = try deviceBinding(), binding.growthScope == scope else { return nil }
        let req = binding.request(path: "growth")
        let (data, response) = try await performRawRequest(req)
        guard response.statusCode == 200 else { return nil }
        return try JSONDecoder().decode(PlatformGrowthSnapshot.self, from: data)
    }

    /// Directly redeems a parent real-world wish gift with an Idempotency-Key and returns the authoritative snapshot.
    public func redeemGrowthGift(
        giftId: String,
        idempotencyKey: String,
        scope: PlatformGrowthScope
    ) async throws -> PlatformGrowthGiftRedeemResponse {
        guard let binding = try deviceBinding(), binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let encodedId = giftId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? giftId
        var req = binding.request(path: "growth/gifts/\(encodedId)/redeem")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = Data("{}".utf8)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformGrowthGiftRedeemResponse.self, from: data)
    }

    /// Submits a handwriting check directly online to get the immediate Growth Engine v4 reward receipt.
    public func submitChineseHandwritingCheckDirect(
        _ payload: ChineseStudyHandwritingCheckPayload,
        idempotencyKey: String
    ) async throws -> ChineseStudyGrowthRewardReceipt? {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "chinese-study/handwriting/checks")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        req.httpBody = try JSONEncoder().encode(payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return (try? JSONDecoder().decode(PlatformChineseStudySubmitReceiptResponse.self, from: data))?.growthReward
    }
}
