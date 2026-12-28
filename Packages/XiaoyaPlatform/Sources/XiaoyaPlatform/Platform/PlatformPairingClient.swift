import Foundation
import Security
import XiaoyaAI
import XiaoyaCore

public struct PlatformDeviceIdentity: Codable, Equatable, Sendable {
    public let deviceId: String
    public let deviceName: String
    public let pairedAt: String
    let studyScope: String?
}

public enum PlatformPairingStatus: Equatable, Sendable {
    case unpaired
    case pending(URL)
    case paired(PlatformDeviceIdentity, URL)
    case offline(PlatformDeviceIdentity, URL)
    case revoked(URL)
    case signedOut(URL)
}

public enum PlatformPairingError: LocalizedError, Equatable {
    case invalidAddress
    case localHTTPConfirmationRequired
    case invalidLogin
    case alreadyPaired
    case busy
    case invalidResponse
    case credentialGenerationFailed
    case rejected(code: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress: "请输入 HTTPS 服务地址，或使用 HTTP 的本机或局域网 IPv4 地址。"
        case .localHTTPConfirmationRequired: "请先确认允许通过 HTTP 连接此局域网后台。"
        case .invalidLogin: "请输入家庭账号和密码。"
        case .alreadyPaired: "这台桌面已经登录，请先退出。"
        case .busy: "家庭账号操作正在进行，请稍候。"
        case .invalidResponse: "管理服务返回了无法识别的响应。"
        case .credentialGenerationFailed: "无法生成设备凭证，请重试。"
        case let .rejected(_, message): message
        }
    }

    var needsNewPairing: Bool {
        switch self {
        case .rejected(code: "DEVICE_REVOKED", message: _),
             .rejected(code: "DEVICE_AUTH_REQUIRED", message: _):
            true
        default:
            false
        }
    }
}

protocol PlatformPairingPersistence: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
}

#if DEBUG
/// A local preview must never read or replace an existing device binding.
private final class PreviewPairingStore: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var value: Data?
    func load() -> Data? { lock.withLock { value } }
    func save(_ data: Data) { lock.withLock { value = data } }
}
#endif

struct DeviceCredentialFile: PlatformPairingPersistence {
    let directory: URL

    var filename = "session.json"

    var file: URL { directory.appending(path: filename) }

    func load() throws -> Data? {
        do {
            return try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func save(_ data: Data) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try data.write(to: file, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

final class NoPlatformRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class PlatformDownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let minInterval: CFAbsoluteTime
    private let lock = NSLock()
    private var lastEmitTime: CFAbsoluteTime = 0
    private var hasEmittedInitial = false

    init(
        minInterval: CFAbsoluteTime = 0.05,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void
    ) {
        self.minInterval = max(0, minInterval)
        self.onProgress = onProgress
    }

    func reportProgress(
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64,
        now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    ) {
        let isComplete = totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
        let shouldEmit: Bool = {
            lock.lock()
            defer { lock.unlock() }
            if !hasEmittedInitial || isComplete || (now - lastEmitTime) >= minInterval {
                hasEmittedInitial = true
                lastEmitTime = now
                return true
            }
            return false
        }()
        if shouldEmit {
            onProgress(totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        reportProgress(
            totalBytesWritten: totalBytesWritten,
            totalBytesExpectedToWrite: totalBytesExpectedToWrite
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Handled by async URLSession.download(for:delegate:) return value.
    }
}


/// A client can switch families at runtime. Only requests to a Tailscale HTTP
/// endpoint go directly through the system route for that IP.
final class PlatformRequestSessions: Sendable {
    private let standard: URLSession
    private let direct: URLSession

    init(configuration: URLSessionConfiguration) {
        standard = URLSession(configuration: configuration, delegate: NoPlatformRedirects(), delegateQueue: nil)
        let local = (configuration.copy() as? URLSessionConfiguration) ?? URLSessionConfiguration.ephemeral
        local.connectionProxyDictionary = [:]
        direct = URLSession(configuration: local, delegate: NoPlatformRedirects(), delegateQueue: nil)
    }

    deinit {
        standard.finishTasksAndInvalidate()
        direct.finishTasksAndInvalidate()
    }

    func session(for request: URLRequest) -> URLSession {
        XiaoyaPlatformHTTP.isTailscaleHTTP(request.url) ? direct : standard
    }
}

struct PlatformDeviceBinding: Equatable, Sendable {
    let url: URL
    let identity: PlatformDeviceIdentity
    let credential: String

    var growthScope: PlatformGrowthScope {
        PlatformGrowthScope(serviceURL: url, deviceId: identity.deviceId, studyScope: identity.studyScope)
    }

    func request(path: String) -> URLRequest {
        var request = URLRequest(url: url.appending(path: "api/v1/device/" + path))
        request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
        return request
    }
}

public actor PlatformPairingClient {
    typealias Request = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private struct Login: Encodable {
        let username: String
        let password: String
        let deviceName: String
        let launcherVersion: String
        let credential: String
    }

    private enum Stored: Codable {
        case pending(URL, username: String, credential: String)
        case paired(URL, PlatformDeviceIdentity, String)
        case revoked(URL)
        case signedOut(URL)
    }

    struct ErrorEnvelope: Decodable {
        struct Details: Decodable {
            let code: String
            let message: String
        }
        let error: Details
    }

    public static let aiRequestTimeoutForRequest: TimeInterval = 120
    public static let aiRequestTimeoutForResource: TimeInterval = 180

    private let persistence: any PlatformPairingPersistence
    private let request: Request
    private let aiRequest: Request
    private let downloadRequest: (@Sendable (URLRequest, (@Sendable (Int64, Int64) -> Void)?) async throws -> (URL, HTTPURLResponse))?
    private let uploadFileRequest: (@Sendable (URLRequest, URL) async throws -> (Data, HTTPURLResponse))?
    private let studyCacheDirectory: URL?
    private let studyStore: GRDBStudyProgressStore?
    private let hanziStore: GRDBHanziLookupStore?
    let chineseStudyStore: GRDBChineseStudyStore?
    private var hanziSyncInFlight = false
    var chineseStudySyncInFlight = false
    private var studySyncInFlight: Set<String> = []
    private var studyCacheGenerations: [String: Int] = [:]
    private var inFlight = false
    private var bindingListeners: [UUID: AsyncStream<PlatformDeviceBinding?>.Continuation] = [:]

    public init(studyDatabase: XiaoyaDatabase? = nil) {
        studyStore = studyDatabase.map(GRDBStudyProgressStore.init)
        hanziStore = studyDatabase.map(GRDBHanziLookupStore.init)
        chineseStudyStore = studyDatabase.map(GRDBChineseStudyStore.init)
        persistence = DeviceCredentialFile(directory: XiaoyaAppEnvironment.pairingDirectory)
        studyCacheDirectory = XiaoyaAppEnvironment.studyCacheDirectory
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let sessions = PlatformRequestSessions(configuration: config)
        request = { request in
            let (body, response) = try await sessions.session(for: request).data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw PlatformPairingError.invalidResponse
            }
            return (body, response)
        }
        let aiConfig = URLSessionConfiguration.ephemeral
        aiConfig.timeoutIntervalForRequest = Self.aiRequestTimeoutForRequest
        aiConfig.timeoutIntervalForResource = Self.aiRequestTimeoutForResource
        aiConfig.httpShouldSetCookies = false
        aiConfig.urlCache = nil
        let aiSessions = PlatformRequestSessions(configuration: aiConfig)
        aiRequest = { request in
            let (body, response) = try await aiSessions.session(for: request).data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw PlatformPairingError.invalidResponse
            }
            return (body, response)
        }
        let downloadConfig = URLSessionConfiguration.ephemeral
        downloadConfig.timeoutIntervalForRequest = 30
        downloadConfig.timeoutIntervalForResource = 300
        downloadConfig.httpShouldSetCookies = false
        downloadConfig.urlCache = nil
        let downloadSessions = PlatformRequestSessions(configuration: downloadConfig)
        downloadRequest = { request, onProgress in
            let delegate: (any URLSessionTaskDelegate)? = onProgress.map { PlatformDownloadProgressDelegate(onProgress: $0) }
            let (fileURL, response) = try await downloadSessions.session(for: request).download(for: request, delegate: delegate)
            guard let response = response as? HTTPURLResponse else {
                try? FileManager.default.removeItem(at: fileURL)
                throw PlatformPairingError.invalidResponse
            }
            return (fileURL, response)
        }
        uploadFileRequest = { request, fileURL in
            let (body, response) = try await downloadSessions.session(for: request).upload(for: request, fromFile: fileURL)
            guard let response = response as? HTTPURLResponse else {
                throw PlatformPairingError.invalidResponse
            }
            return (body, response)
        }
    }

    init(
        persistence: any PlatformPairingPersistence, studyCacheDirectory: URL? = nil,
        studyDatabase: XiaoyaDatabase? = nil, request: @escaping Request
    ) {
        self.persistence = persistence
        self.studyCacheDirectory = studyCacheDirectory
        self.studyStore = studyDatabase.map(GRDBStudyProgressStore.init)
        self.hanziStore = studyDatabase.map(GRDBHanziLookupStore.init)
        self.chineseStudyStore = studyDatabase.map(GRDBChineseStudyStore.init)
        self.request = request
        self.aiRequest = request
        self.downloadRequest = nil
        self.uploadFileRequest = nil
    }

    #if DEBUG
    public static func localPreview(port: UInt16) -> PlatformPairingClient {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 10
        let sessions = PlatformRequestSessions(configuration: config)
        return PlatformPairingClient(persistence: PreviewPairingStore()) { request in
            guard let url = request.url, url.scheme == "http", url.host == "127.0.0.1",
                  url.port == Int(port) else { throw PlatformPairingError.invalidAddress }
            let (body, response) = try await sessions.session(for: request).data(for: request)
            guard let http = response as? HTTPURLResponse else { throw PlatformPairingError.invalidResponse }
            return (body, http)
        }
    }
    #endif

    public func status() async throws -> PlatformPairingStatus {
        guard !inFlight else { throw PlatformPairingError.busy }
        inFlight = true
        defer { inFlight = false }

        switch try load() {
        case nil:
            return .unpaired
        case let .pending(url, _, _):
            return .pending(url)
        case let .revoked(url):
            return .revoked(url)
        case let .signedOut(url):
            return .signedOut(url)
        case let .paired(url, identity, credential):
            let check = PlatformDeviceBinding(url: url, identity: identity, credential: credential).request(path: "session")
            do {
                let remote = try await device(from: check, status: 200)
                guard remote.deviceId == identity.deviceId else {
                    throw PlatformPairingError.invalidResponse
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                try save(.revoked(url))
                return .revoked(url)
            } catch {
                try Task.checkCancellation()
                return .offline(identity, url)
            }
            return .paired(identity, url)
        }
    }

    public func login(
        address: String, username: String, password: String, deviceName: String, launcherVersion: String,
        allowsLocalHTTP: Bool = false,
        replaceExisting: Bool = false
    ) async throws -> PlatformPairingStatus {
        guard !inFlight else { throw PlatformPairingError.busy }
        inFlight = true
        defer { inFlight = false }

        let url = try Self.serviceURL(address, allowsLocalHTTP: allowsLocalHTTP)
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !password.isEmpty else { throw PlatformPairingError.invalidLogin }

        let credential: String
        var replacedBinding: (url: URL, credential: String)?
        switch try load() {
        case let .paired(previousURL, _, previousCredential):
            guard replaceExisting else {
                throw PlatformPairingError.alreadyPaired
            }
            replacedBinding = (previousURL, previousCredential)
            credential = try Self.newCredential()
        case let .pending(previousURL, previousUser, saved) where previousURL == url && previousUser == username:
            credential = saved
        default:
            credential = try Self.newCredential()
            try save(.pending(url, username: username, credential: credential))
        }

        var request = URLRequest(url: url.appending(path: "api/v1/device/login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Login(
            username: username, password: password, deviceName: deviceName,
            launcherVersion: launcherVersion, credential: credential
        ))
        do {
            let identity = try await device(from: request, status: 201)
            try save(.paired(url, identity, credential))
            if let old = replacedBinding {
                var logoutRequest = URLRequest(url: old.url.appending(path: "api/v1/device/logout"))
                logoutRequest.httpMethod = "POST"
                logoutRequest.setValue("Bearer \(old.credential)", forHTTPHeaderField: "Authorization")
                _ = try? await self.request(logoutRequest)
            }
            return .paired(identity, url)
        } catch let error as PlatformPairingError where error.needsNewPairing {
            if replacedBinding == nil {
                try save(.revoked(url))
            }
            throw error
        }
    }

    public func logout(forceLocal: Bool = false) async throws -> PlatformPairingStatus {
        guard !inFlight else { throw PlatformPairingError.busy }
        guard let binding = try deviceBinding() else {
            return try await status()
        }
        inFlight = true
        defer { inFlight = false }

        var request = binding.request(path: "logout")
        request.httpMethod = "POST"
        do {
            let (body, response) = try await self.request(request)
            if response.statusCode != 204 {
                let error = Self.responseError(body)
                if !error.needsNewPairing && !forceLocal {
                    throw error
                }
            }
        } catch {
            if !forceLocal {
                throw error
            }
        }
        try save(.signedOut(binding.url))
        return .signedOut(binding.url)
    }

    func syncStudyProgress(
        appId: String, scope: String?, entries: [JSONValue], completions: [String: String] = [:]
    ) async throws -> JSONValue {
        let signedOut: JSONValue = .object(["scope": .null, "synced": .bool(false)])
        guard let binding = try deviceBinding() else { return signedOut }
        let activeScope = binding.identity.studyScope ?? binding.identity.deviceId
        let offline: JSONValue = .object(["scope": .string(activeScope), "synced": .bool(false)])
        guard scope == activeScope else { return offline }

        var request = binding.request(path: "study-progress/" + appId)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var payload = ["entries": JSONValue.array(entries)]
        if !completions.isEmpty {
            payload["completions"] = .object(completions.mapValues(JSONValue.string))
        }
        let body = try JSONEncoder().encode(payload)
        guard body.count <= 32 * 1024 else { return offline }
        request.httpBody = body
        do {
            let (data, response) = try await self.request(request)
            guard try deviceBinding() == binding else { return signedOut }
            if response.statusCode != 200 {
                let error = Self.responseError(data)
                if error.needsNewPairing {
                    try invalidateBinding(binding)
                    return signedOut
                }
                return offline
            }
            let result = try JSONDecoder().decode([String: JSONValue].self, from: data)
            guard case let .array(remote) = result["entries"] else { return offline }
            return .object([
                "scope": .string(activeScope), "synced": .bool(true), "entries": .array(remote),
                "conflicts": result["conflicts"] ?? .array([]),
                "rewardReceipts": result["rewardReceipts"] ?? .array([])
            ])
        } catch {
            try Task.checkCancellation()
            return try deviceBinding() == binding ? offline : signedOut
        }
    }

    func updateStudyProgress(
        appId: String, operation: StudyProgressOperation, scope: String?, entries: [JSONValue],
        completionId: String? = nil, background: Bool = false
    ) async throws -> JSONValue {
        let file = try studyCacheFile(appId)
        let activeScope = try studyScope()
        let cacheKey = activeScope ?? "local"
        var cache = try loadStudyCache(appId: appId, file: file)
        if let activeScope, !cache.adoptedLocal {
            let local = cache.states["local"]?.records ?? []
            cache.states[activeScope, default: .init()].apply(local, appId: appId, enqueue: true)
            cache.adoptedLocal = true
            try saveStudyCache(cache, appId: appId, file: file)
        }
        var state = cache.states[cacheKey] ?? .init()

        switch operation {
        case .read:
            let notices = state.unshownConflicts ?? []
            if !notices.isEmpty {
                state.unshownConflicts = nil
                cache.states[cacheKey] = state
                try saveStudyCache(cache, appId: appId, file: file)
            }
            return state.response(scope: activeScope, conflicts: notices)
        case .save:
            guard scope == activeScope else { return state.response(scope: activeScope) }
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = .current
            let timestamp = formatter.string(from: Date())
            let previous = completionId.flatMap { state.completionReward(id: $0, appId: appId, at: timestamp) }
            state.apply(entries, appId: appId, enqueue: activeScope != nil)
            var localReward: QueuedGrowthEvent?
            if let completionId {
                guard studyStore != nil,
                      entries.contains(where: { $0.objectValue?["id"]?.stringValue == completionId }),
                      let reward = state.completionReward(id: completionId, appId: appId, at: timestamp) else {
                    throw PlatformPairingError.invalidResponse
                }
                if previous == nil {
                    if activeScope == nil {
                        localReward = reward
                    } else {
                        var queued = state.rewardTimes ?? [:]
                        queued[completionId] = queued[completionId] ?? timestamp
                        state.rewardTimes = queued
                    }
                }
            }
            cache.states[cacheKey] = state
            try saveStudyCache(cache, appId: appId, file: file, localReward: localReward)
            return state.response(scope: activeScope, saved: true)
        case .sync:
            guard let activeScope, scope == activeScope, studySyncInFlight.insert(appId).inserted else {
                return state.response(scope: activeScope)
            }
            defer { studySyncInFlight.remove(appId) }
            let generation = studyCacheGenerations[appId, default: 0]
            let sent = Array(state.pending.prefix(40))
            let completions = state.completions(in: sent)
            let result = try await syncStudyProgress(
                appId: appId, scope: activeScope, entries: sent, completions: completions
            ).objectValue
            let latestScope = try studyScope()
            cache = try loadStudyCache(appId: appId, file: file)
            state = cache.states[latestScope ?? "local"] ?? .init()
            guard latestScope == activeScope, generation == studyCacheGenerations[appId, default: 0],
                  result?["synced"] == .bool(true), case let .array(remote) = result?["entries"] else {
                return state.response(scope: latestScope)
            }
            let receipts: Set<String>
            if case let .array(values) = result?["rewardReceipts"] {
                receipts = Set(values.compactMap(\.stringValue))
            } else {
                receipts = []
            }
            guard Set(completions.keys).isSubset(of: receipts) else {
                return state.response(scope: latestScope)
            }
            state.receive(remote, acknowledged: sent, rewardReceipts: receipts, appId: appId)
            var notices = state.unshownConflicts ?? []
            if case let .array(conflicts) = result?["conflicts"] {
                notices.append(contentsOf: conflicts)
            }
            state.unshownConflicts = background && !notices.isEmpty ? notices : nil
            cache.states[cacheKey] = state
            try saveStudyCache(cache, appId: appId, file: file)
            return state.response(scope: latestScope, synced: true, conflicts: background ? [] : notices, rewardReceipts: receipts)
        }
    }

    public func syncPendingStudyProgress() async -> Bool {
        guard studyStore != nil, let scope = try? studyScope() else { return false }
        var rewardsConfirmed = false
        for appId in StudyProgressOperation.appIDs.sorted() {
            guard !Task.isCancelled, (try? studyScope()) == scope,
                  let file = try? studyCacheFile(appId) else { break }
            while !Task.isCancelled, (try? studyScope()) == scope,
                  let cache = try? loadStudyCache(appId: appId, file: file),
                  let state = cache.states[scope], !state.pending.isEmpty {
                guard let result = try? await updateStudyProgress(
                    appId: appId, operation: .sync, scope: scope, entries: [], background: true
                ).objectValue,
                    result["synced"] == .bool(true) else { break }
                if case let .array(receipts) = result["rewardReceipts"], !receipts.isEmpty {
                    rewardsConfirmed = true
                }
                if (result["pending"]?.intValue ?? 0) >= state.pending.count { break }
            }
        }
        return rewardsConfirmed
    }

    public func recordHanziLookup(
        character: String,
        source: HanziLookupSource,
        lookedUpAtMs: Int64,
        suggestedWord: String? = nil
    ) async throws {
        guard let hanziStore, let binding = try deviceBinding() else { return }
        let cleanedSuggested = suggestedWord?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedSuggested = (cleanedSuggested?.isEmpty == false) ? cleanedSuggested : nil
        try hanziStore.enqueue(
            HanziLookupEvent(eventId: UUID().uuidString.lowercased(), character: character,
                             source: source, lookedUpAtMs: lookedUpAtMs,
                             suggestedWord: normalizedSuggested),
            owner: binding.growthScope.ownerKey
        )
        await syncPendingHanziLookups()
    }

    public func syncPendingHanziLookups() async {
        guard !hanziSyncInFlight, let hanziStore, let binding = try? deviceBinding() else { return }
        hanziSyncInFlight = true
        defer { hanziSyncInFlight = false }

        struct Receipt: Decodable {
            let acceptedEventIds: [String]
        }
        let owner = binding.growthScope.ownerKey
        do {
            while !Task.isCancelled, try deviceBinding() == binding {
                let pending = try hanziStore.pending(owner: owner)
                guard !pending.isEmpty else { return }
                var upload = binding.request(path: "hanzi/lookups")
                upload.httpMethod = "POST"
                upload.setValue("application/json", forHTTPHeaderField: "Content-Type")
                upload.httpBody = try JSONEncoder().encode(["lookups": pending])
                let (data, response) = try await request(upload)
                guard try deviceBinding() == binding else { return }
                guard response.statusCode == 200 else {
                    if Self.responseError(data).needsNewPairing { try invalidateBinding(binding) }
                    return
                }
                let receipt = try JSONDecoder().decode(Receipt.self, from: data)
                guard Set(receipt.acceptedEventIds) == Set(pending.map(\.eventId)) else { return }
                try hanziStore.acknowledge(receipt.acceptedEventIds, owner: owner)
            }
        } catch {
            // The persistent queue will be retried when the connection is available.
        }
    }

    public func clearStudyProgress(appId: String) throws {
        guard StudyProgressOperation.appIDs.contains(appId) else { return }
        let file = try studyCacheFile(appId)
        studyCacheGenerations[appId, default: 0] += 1
        if let studyStore { try studyStore.save(.init(), appId: appId) }
        do {
            try FileManager.default.removeItem(at: file.file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
        }
    }

    private func loadStudyCache(appId: String, file: DeviceCredentialFile) throws -> StudyProgressCache {
        if let studyStore { return try studyStore.load(appId: appId, legacyFile: file) }
        return try StudyProgressCache.load(file)
    }

    private func saveStudyCache(
        _ cache: StudyProgressCache, appId: String, file: DeviceCredentialFile, localReward: QueuedGrowthEvent? = nil
    ) throws {
        if let studyStore {
            try studyStore.save(cache, appId: appId, localReward: localReward)
        } else {
            try cache.save(file)
        }
    }

    public func fetchHomework(day: String, scope: PlatformGrowthScope) async throws -> PlatformHomeworkDay {
        let binding = try homeworkBinding(scope)
        var request = binding.request(path: "homework")
        guard var url = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw PlatformPairingError.invalidAddress
        }
        url.queryItems = [URLQueryItem(name: "date", value: day)]
        request.url = url.url
        return try await homeworkResponse(request, binding: binding, as: PlatformHomeworkDay.self)
    }

    public func addHomework(
        id: String,
        title: String,
        subject: String,
        day: String,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        planKind: PlatformHomeworkPlanKind = .once,
        weekdays: [Int]? = nil,
        weeklyCount: Int? = nil,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkTask {
        let safeMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(estimatedMinutes)
        var payload: [String: JSONValue] = [
            "action": .string("add"), "id": .string(id), "title": .string(title),
            "subject": .string(subject), "assignedDate": .string(day),
            "estimatedMinutes": .number(Double(safeMinutes)),
        ]
        if planKind != .once {
            payload["planKind"] = .string(planKind.rawValue)
            if let weekdays {
                payload["weekdays"] = .array(weekdays.map { .number(Double($0)) })
            }
            if let weeklyCount {
                payload["weeklyCount"] = .number(Double(weeklyCount))
            }
        }
        return try await saveHomework(payload, scope: scope)
    }

    public func completeHomework(
        _ task: PlatformHomeworkTask, scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkTask {
        try await completeHomeworkWithBonus(
            id: task.id,
            revision: task.revision,
            actualMinutes: nil,
            scope: scope
        ).task
    }

    public func completeHomeworkWithBonus(
        id: String,
        revision: Int,
        actualMinutes: Int? = nil,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkCompleteResponse {
        var payload: [String: JSONValue] = [
            "action": .string("complete"),
            "id": .string(id),
            "revision": .number(Double(revision)),
        ]
        if let actualMinutes {
            payload["actualMinutes"] = .number(Double(max(0, actualMinutes)))
        }
        return try await postHomework(payload, scope: scope, as: PlatformHomeworkCompleteResponse.self)
    }

    public func recordHomeworkFocus(
        id: String,
        sessionId: String,
        minutes: Int,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkFocusRecordResponse {
        try await postHomework([
            "action": .string("record_focus"),
            "id": .string(id),
            "sessionId": .string(sessionId),
            "minutes": .number(Double(max(0, minutes))),
        ], scope: scope, as: PlatformHomeworkFocusRecordResponse.self)
    }

    public func deferHomework(
        id: String,
        revision: Int,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkTask {
        try await postHomework([
            "action": .string("defer"),
            "id": .string(id),
            "revision": .number(Double(revision)),
        ], scope: scope, as: HomeworkTaskEnvelope.self).task
    }

    public func updateHomework(
        id: String,
        revision: Int,
        title: String,
        subject: String,
        estimatedMinutes: Int,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkTask {
        let safeMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(estimatedMinutes)
        return try await postHomework([
            "action": .string("update"),
            "id": .string(id),
            "revision": .number(Double(revision)),
            "title": .string(title),
            "subject": .string(subject),
            "estimatedMinutes": .number(Double(safeMinutes)),
        ], scope: scope, as: HomeworkTaskEnvelope.self).task
    }

    public func confirmHomeworkRollover(
        day: String,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkRolloverActionResponse {
        try await postHomeworkRollover([
            "action": .string("confirm"),
            "date": .string(day),
        ], scope: scope)
    }

    public func undoHomeworkRollover(
        day: String,
        rolloverId: String? = nil,
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkRolloverActionResponse {
        var payload: [String: JSONValue] = [
            "action": .string("undo"),
            "date": .string(day),
        ]
        if let rolloverId, !rolloverId.isEmpty {
            payload["rolloverId"] = .string(rolloverId)
        }
        return try await postHomeworkRollover(payload, scope: scope)
    }

    private func postHomeworkRollover(
        _ payload: [String: JSONValue],
        scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkRolloverActionResponse {
        let binding = try homeworkBinding(scope)
        var request = binding.request(path: "homework/rollover")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        return try await homeworkResponse(request, binding: binding, as: PlatformHomeworkRolloverActionResponse.self)
    }

    private struct HomeworkTaskEnvelope: Decodable {
        let task: PlatformHomeworkTask

        private enum CodingKeys: String, CodingKey {
            case task
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if container.contains(.task) {
                self.task = try container.decode(PlatformHomeworkTask.self, forKey: .task)
            } else {
                self.task = try PlatformHomeworkTask(from: decoder)
            }
        }
    }

    private func saveHomework(
        _ payload: [String: JSONValue], scope: PlatformGrowthScope
    ) async throws -> PlatformHomeworkTask {
        try await postHomework(payload, scope: scope, as: HomeworkTaskEnvelope.self).task
    }

    private func postHomework<Value: Decodable>(
        _ payload: [String: JSONValue], scope: PlatformGrowthScope, as type: Value.Type
    ) async throws -> Value {
        let binding = try homeworkBinding(scope)
        var request = binding.request(path: "homework")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        return try await homeworkResponse(request, binding: binding, as: type)
    }

    private func homeworkBinding(_ scope: PlatformGrowthScope) throws -> PlatformDeviceBinding {
        guard let binding = try deviceBinding(), binding.growthScope == scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        return binding
    }

    private func homeworkResponse<Value: Decodable>(
        _ request: URLRequest, binding: PlatformDeviceBinding, as type: Value.Type
    ) async throws -> Value {
        let (data, response) = try await self.request(request)
        guard try deviceBinding() == binding else { throw CancellationError() }
        if response.statusCode != 200 {
            let error = Self.responseError(data)
            if error.needsNewPairing { try invalidateBinding(binding) }
            throw error
        }
        return try JSONDecoder().decode(type, from: data)
    }

    private func studyCacheFile(_ appId: String) throws -> DeviceCredentialFile {
        guard StudyProgressOperation.appIDs.contains(appId), let studyCacheDirectory else {
            throw PlatformPairingError.invalidResponse
        }
        return DeviceCredentialFile(directory: studyCacheDirectory, filename: appId + ".json")
    }

    private func studyScope() throws -> String? {
        guard let binding = try deviceBinding() else { return nil }
        return binding.identity.studyScope ?? binding.identity.deviceId
    }

    func performRawRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await self.request(request)
    }

    func performAIRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await self.aiRequest(request)
    }

    func performDownloadRequest(
        _ request: URLRequest,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> (URL, HTTPURLResponse) {
        if let downloadRequest {
            return try await downloadRequest(request, onProgress)
        }
        let (body, response) = try await self.request(request)
        onProgress?(Int64(body.count), Int64(body.count))
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-dl-\(UUID().uuidString).tmp")
        try body.write(to: tempURL, options: .atomic)
        return (tempURL, response)
    }

    func performUploadFileRequest(
        _ request: URLRequest,
        fromFile fileURL: URL
    ) async throws -> (Data, HTTPURLResponse) {
        if let uploadFileRequest {
            return try await uploadFileRequest(request, fileURL)
        }
        var copy = request
        copy.httpBody = try Data(contentsOf: fileURL)
        return try await self.request(copy)
    }

    static func decodeError(_ body: Data) -> PlatformPairingError {
        responseError(body)
    }

    private static func responseError(_ body: Data) -> PlatformPairingError {
        if let error = try? JSONDecoder().decode(ErrorEnvelope.self, from: body) {
            return .rejected(code: error.error.code, message: error.error.message)
        }
        return .invalidResponse
    }

    private func device(from request: URLRequest, status: Int) async throws -> PlatformDeviceIdentity {
        let (data, response) = try await self.request(request)
        if response.statusCode != status {
            throw Self.responseError(data)
        }
        guard let identity = try? JSONDecoder().decode(PlatformDeviceIdentity.self, from: data),
              !identity.deviceId.isEmpty, !identity.deviceName.isEmpty, !identity.pairedAt.isEmpty else {
            throw PlatformPairingError.invalidResponse
        }
        return identity
    }


    func bindingUpdates() throws -> AsyncStream<PlatformDeviceBinding?> {
        let initial = try deviceBinding()
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: PlatformDeviceBinding?.self, bufferingPolicy: .bufferingNewest(1)
        )
        bindingListeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeBindingListener(id) }
        }
        continuation.yield(initial)
        return stream
    }

    func refreshBinding() throws {
        sendBindingUpdate(try deviceBinding())
    }

    func invalidateBinding(_ binding: PlatformDeviceBinding) throws {
        if try deviceBinding() == binding {
            try save(.revoked(binding.url))
        }
    }

    func deviceBinding() throws -> PlatformDeviceBinding? {
        Self.deviceBinding(try load())
    }

    /// Returns the paired platform base URL and device bearer credential for OS-level shared
    /// desk capture relay (`XiaoyaDeskCapture`), or `nil` when unpaired.
    public func activeDeviceRelayCredentials() -> (baseURL: URL, bearerToken: String)? {
        guard let stored = try? load(),
              case let .paired(url, _, credential) = stored,
              !credential.isEmpty else {
            return nil
        }
        return (url, credential)
    }

    private static func deviceBinding(_ stored: Stored?) -> PlatformDeviceBinding? {
        guard case let .paired(url, identity, credential) = stored else { return nil }
        return PlatformDeviceBinding(url: url, identity: identity, credential: credential)
    }

    private func sendBindingUpdate(_ binding: PlatformDeviceBinding?) {
        for listener in bindingListeners.values {
            listener.yield(binding)
        }
    }

    private func removeBindingListener(_ id: UUID) {
        bindingListeners[id] = nil
    }

    private func load() throws -> Stored? {
        guard let data = try persistence.load() else { return nil }
        return try JSONDecoder().decode(Stored.self, from: data)
    }

    private func save(_ binding: Stored) throws {
        try persistence.save(JSONEncoder().encode(binding))
        sendBindingUpdate(Self.deviceBinding(binding))
    }

    public static func serviceURL(_ address: String, allowsLocalHTTP: Bool = false) throws -> URL {
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/",
              scheme == "https" || scheme == "http" else {
            throw PlatformPairingError.invalidAddress
        }
        components.scheme = scheme
        components.host = host
        components.path = ""
        if let port = components.port, !(1...65535).contains(port) {
            throw PlatformPairingError.invalidAddress
        }
        guard let url = components.url else { throw PlatformPairingError.invalidAddress }
        if scheme == "http" && host != "127.0.0.1" && host != "localhost" {
            guard isPrivateIPv4(host) else { throw PlatformPairingError.invalidAddress }
            guard allowsLocalHTTP else { throw PlatformPairingError.localHTTPConfirmationRequired }
        }
        return url
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let octets = parts.compactMap { part -> UInt8? in
            guard let octet = UInt8(part), String(octet) == part else { return nil }
            return octet
        }
        guard octets.count == 4 else { return false }

        switch (octets[0], octets[1]) {
        case (10, _), (100, 64...127), (172, 16...31), (192, 168): return true
        default: return false
        }
    }

    private static func newCredential() throws -> String {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw PlatformPairingError.credentialGenerationFailed }
        return bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
