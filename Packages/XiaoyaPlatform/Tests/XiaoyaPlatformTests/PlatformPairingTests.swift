import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

private final class MemoryPairingStore: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func load() -> Data? { lock.withLock { data } }
    func save(_ data: Data) { lock.withLock { self.data = data } }
}

private actor PairingFixture {
    private(set) var claims: [Data] = []
    private(set) var authorization: String?
    var revoked = false

    func revoke() { revoked = true }

    func response(to request: URLRequest) throws -> (Data, HTTPURLResponse) {
        if request.httpMethod == "POST", let claim = request.httpBody {
            claims.append(claim)
            if claims.count == 1 {
                throw URLError(.networkConnectionLost)
            }
        } else {
            authorization = request.value(forHTTPHeaderField: "Authorization")
        }
        let status = revoked ? 401 : request.httpMethod == "POST" ? 201 : 200
        let payload = revoked
            ? """
              {"error":{"code":"DEVICE_REVOKED","message":"设备已解除配对。"}}
              """
            : """
              {"deviceId":"dev_sample","deviceName":"联调桌面","pairedAt":"2026-12-03T06:30:00Z"}
              """
        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil
        )!
        return (Data(payload.utf8), response)
    }
}

@Suite("Platform device pairing")
struct PlatformPairingTests {
    @Test("Native homework sends the local day and the current revision under the active device binding")
    func nativeHomeworkRequests() async throws {
        let address = "http://127.0.0.1:8087"
        let day = "2026-12-08"
        let row = #"{"id":"task-1","subject":"语文","title":"读诗","assignedDate":"2026-12-08","status":"pending","revision":1}"#
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            let isLogin = url.path == "/api/v1/device/login"
            let result: String
            if isLogin {
                result = #"{"deviceId":"dev_homework","deviceName":"桌面","pairedAt":"2026-12-08T05:00:00Z","studyScope":"study_homework"}"#
            } else {
                #expect(url.path == "/api/v1/device/homework")
                #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
                if request.httpMethod == "GET" {
                    #expect(url.query == "date=\(day)")
                    result = #"{"date":"2026-12-08","tasks":[\#(row)]}"#
                } else {
                    #expect(request.httpMethod == "POST")
                    let body = try #require(request.httpBody)
                    let values = try JSONDecoder().decode([String: JSONValue].self, from: body)
                    #expect(values["id"] == .string("task-1"))
                    if values["action"] == .string("add") {
                        #expect(values["assignedDate"] == .string(day))
                        #expect(values["title"] == .string("读诗"))
                        result = row
                    } else {
                        #expect(values["action"] == .string("complete"))
                        #expect(values["revision"] == .number(1))
                        result = row.replacingOccurrences(of: #""pending","revision":1"#, with: #""completed","revision":2"#)
                    }
                }
            }
            let response = try #require(HTTPURLResponse(
                url: url, statusCode: isLogin ? 201 : 200, httpVersion: nil, headerFields: nil
            ))
            return (Data(result.utf8), response)
        }
        _ = try await client.login(address: address, username: "parent", password: "test-only",
                                   deviceName: "桌面", launcherVersion: "1.0")
        let binding = try await client.deviceBinding()
        let scope = try #require(binding?.growthScope)
        let other = PlatformGrowthScope(serviceURL: scope.serviceURL, deviceId: scope.deviceId, studyScope: "other")
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchHomework(day: day, scope: other)
        }
        let list = try await client.fetchHomework(day: day, scope: scope)
        let task = try #require(list.tasks.first)
        #expect(list.date == day)
        #expect(try await client.addHomework(id: task.id, title: task.title, subject: task.subject, day: day, scope: scope) == task)
        let completed = try await client.completeHomework(task, scope: scope)
        #expect(completed.status == .completed)
        #expect(completed.revision == 2)
    }

    @Test("A restarted client resumes login without persisting the password and clears the credential on revocation")
    func resumesPairing() async throws {
        let persistence = MemoryPairingStore()
        let fixture = PairingFixture()
        let request: PlatformPairingClient.Request = { try await fixture.response(to: $0) }
        let firstClient = PlatformPairingClient(persistence: persistence, request: request)
        let address = "http://127.0.0.1:8087"
        let url = try #require(URL(string: address))

        await #expect(throws: URLError.self) {
            try await firstClient.login(
                address: address, username: "parent", password: "fixture-password", deviceName: "联调桌面", launcherVersion: "1.0"
            )
        }
        #expect(persistence.load()?.range(of: Data("fixture-password".utf8)) == nil)
        let restarted = PlatformPairingClient(persistence: persistence, request: request)
        #expect(try await restarted.status() == .pending(url))
        var bindingUpdates = try await restarted.bindingUpdates().makeAsyncIterator()
        #expect(await bindingUpdates.next() == .some(nil))
        let result = try await restarted.login(
            address: address + "/", username: "parent", password: "fixture-password", deviceName: "重启后桌面", launcherVersion: "1.1"
        )
        guard case let .paired(identity, _) = result else {
            Issue.record("Expected a paired device.")
            return
        }

        let nextUpdate = await bindingUpdates.next()
        let binding = try #require(nextUpdate.flatMap { $0 })
        #expect(binding.identity == identity)
        #expect(binding.request(path: "events").url?.path == "/api/v1/device/events")

        let bodies = await fixture.claims
        let claims = try bodies.map { try JSONDecoder().decode([String: String].self, from: $0) }
        #expect(claims.count == 2)
        #expect(claims.first?["credential"] == claims.last?["credential"])
        let credential = try #require(claims.first?["credential"])
        #expect(credential.utf8.count == 43)
        #expect(try await restarted.status() == .paired(identity, url))
        #expect(await fixture.authorization == "Bearer \(credential)")

        await fixture.revoke()
        #expect(try await restarted.status() == .revoked(url))
        #expect(await bindingUpdates.next() == .some(nil))
        #expect(persistence.load()?.range(of: Data(credential.utf8)) == nil)
        let other = PlatformPairingClient(persistence: persistence, request: request)
        #expect(try await other.status() == .revoked(url))
    }

    @Test("The device credential file is private and persists across fresh instances")
    func privateCredentialFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "xiaoya-family-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let value = Data("synthetic test value".utf8)
        let file = DeviceCredentialFile(directory: directory)
        #expect(try file.load() == nil)
        try file.save(value)
        #expect(try DeviceCredentialFile(directory: directory).load() == value)
        let manager = FileManager.default
        for (path, permissions) in [(directory, 0o700), (directory.appending(path: "session.json"), 0o600)] {
            let attrs = try manager.attributesOfItem(atPath: path.path)
            #expect(attrs[.posixPermissions] as? Int == permissions)
        }
    }

    @Test("Study outbox survives a new host instance and only syncs the active family")
    func durableStudyOutbox() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "xiaoya-study-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let identity: [String: String] = [
            "deviceId": "dev_sample", "deviceName": "测试桌面",
            "pairedAt": "2026-12-05T00:00:00Z", "studyScope": "test-family"
        ]
        let entry: JSONValue = .object(["id": .string("qa-task"), "title": .string("读书"),
                                       "subject": .string("阅读"), "done": .bool(false)])
        let url = "http://127.0.0.1:8087"
        let persistence = MemoryPairingStore()
        let first = PlatformPairingClient(persistence: persistence, studyCacheDirectory: directory) { request in
            guard request.url?.path.hasSuffix("/login") == true, let endpoint = request.url else {
                throw URLError(.notConnectedToInternet)
            }
            let response = try #require(HTTPURLResponse(url: endpoint, statusCode: 201, httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(identity), response)
        }
        _ = try await first.login(address: url, username: "parent", password: "test-only",
                                  deviceName: "测试桌面", launcherVersion: "1.0.1")
        let rejected = try await first.updateStudyProgress(appId: "homework-2", operation: .save, scope: "other-family", entries: [entry])
        #expect(rejected.objectValue?["saved"] == .bool(false))
        let saved = try await first.updateStudyProgress(appId: "homework-2", operation: .save, scope: "test-family", entries: [entry])
        #expect(saved.objectValue?["pending"] == .number(1))

        let relaunched = PlatformPairingClient(persistence: persistence, studyCacheDirectory: directory) { request in
            let data = try #require(request.httpBody)
            let supplied = try JSONDecoder().decode([String: JSONValue].self, from: data)
            #expect(supplied["entries"] == .array([entry]))
            let endpoint = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: endpoint, statusCode: 200, httpVersion: nil, headerFields: nil))
            let body = try JSONEncoder().encode(["entries": JSONValue.array([entry])])
            return (body, response)
        }
        let local = try await relaunched.updateStudyProgress(appId: "homework-2", operation: .read, scope: nil, entries: [])
        #expect(local.objectValue?["entries"] == .array([entry]))
        #expect(local.objectValue?["pending"] == .number(1))
        let uploaded = try await relaunched.updateStudyProgress(appId: "homework-2", operation: .sync,
                                                              scope: "test-family", entries: [])
        #expect(uploaded.objectValue?["synced"] == .bool(true))
        #expect(uploaded.objectValue?["pending"] == .number(0))
    }

    @Test("Confirmation cannot enable HTTP for non-private hosts or noncanonical IPv4 addresses", arguments: [
        "http://example.invalid", "http://bam.home", "http://8.8.8.8", "http://172.32.0.1", "http://100.64.0.1",
        "http://192.168.031.248", "http://192.168.31.256", "http://3232243704", "http://[::ffff:192.168.31.248]"
    ])
    func refusesNonLocalHTTP(address: String) async {
        let fixture = PairingFixture()
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { try await fixture.response(to: $0) }
        await #expect(throws: PlatformPairingError.invalidAddress) {
            try await client.login(
                address: address, username: "parent", password: "fixture-password", deviceName: "联调桌面",
                launcherVersion: "1.0", allowsLocalHTTP: true
            )
        }
        #expect(await fixture.claims.isEmpty)
    }

    @Test("Private IPv4 HTTP requires confirmation before pairing and survives restarting the client")
    func pairsOverConfirmedLocalHTTP() async throws {
        let address = "http://192.168.31.248:18087"
        let url = try #require(URL(string: address))
        let persistence = MemoryPairingStore()
        let identity = PlatformDeviceIdentity(deviceId: "dev_lan", deviceName: "局域网桌面", pairedAt: "2026-12-06T00:00:00Z",
                                              studyScope: nil)
        let request: PlatformPairingClient.Request = { request in
            let endpoint = try #require(request.url)
            #expect(endpoint.host == url.host)
            #expect(endpoint.port == url.port)
            let isLogin = request.httpMethod == "POST"
            #expect(endpoint.path == (isLogin ? "/api/v1/device/login" : "/api/v1/device/session"))
            let response = try #require(HTTPURLResponse(url: endpoint, statusCode: isLogin ? 201 : 200,
                                                          httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(identity), response)
        }
        let client = PlatformPairingClient(persistence: persistence, request: request)
        await #expect(throws: PlatformPairingError.localHTTPConfirmationRequired) {
            try await client.login(address: address, username: "parent", password: "fixture-password",
                                   deviceName: identity.deviceName, launcherVersion: "1.0")
        }
        #expect(persistence.load() == nil)

        let signedIn = try await client.login(address: address, username: "parent", password: "fixture-password",
                                              deviceName: identity.deviceName, launcherVersion: "1.0", allowsLocalHTTP: true)
        #expect(signedIn == .paired(identity, url))
        let restarted = PlatformPairingClient(persistence: persistence, request: request)
        #expect(try await restarted.status() == .paired(identity, url))
    }

    @Test("A Hanzi lookup queued offline survives a client restart")
    func durableHanziOutbox() async throws {
        let database = try XiaoyaDatabase.openInMemory()
        let persistence = MemoryPairingStore()
        let identity = ["deviceId": "dev_sample", "deviceName": "测试桌面",
                        "pairedAt": "2026-12-05T00:00:00Z", "studyScope": "test-family"]
        let address = "http://127.0.0.1:8087"
        let client = PlatformPairingClient(persistence: persistence, studyDatabase: database) { request in
            guard let url = request.url, url.path.hasSuffix("/login") else {
                throw URLError(.notConnectedToInternet)
            }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(identity), response)
        }
        _ = try await client.login(address: address, username: "parent", password: "test-only",
                                   deviceName: "测试桌面", launcherVersion: "1.0.1")
        try await client.recordHanziLookup(character: "橙", source: .voice, lookedUpAtMs: 1_760_000_000_000)

        let binding = try await client.deviceBinding()
        let owner = try #require(binding?.growthScope.ownerKey)
        let outbox = GRDBHanziLookupStore(database: database)
        let pending = try #require(try outbox.pending(owner: owner).first)
        let restarted = PlatformPairingClient(persistence: persistence, studyDatabase: database) { request in
            let url = try #require(request.url)
            #expect(url.path == "/api/v1/device/hanzi/lookups")
            let body = try #require(request.httpBody)
            let lookups = try JSONDecoder().decode([String: [HanziLookupEvent]].self, from: body)
            #expect(lookups["lookups"]?.first?.eventId == pending.eventId)
            #expect(lookups["lookups"]?.first?.character == "橙")
            #expect(lookups["lookups"]?.first?.source == .voice)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(["acceptedEventIds": [pending.eventId]]), response)
        }
        await restarted.syncPendingHanziLookups()
        #expect(try outbox.pending(owner: owner).isEmpty)
    }

    @Test("Switching servers preserves existing pairing on failure and replaces it on success")
    func switchesServerSafely() async throws {
        let persistence = MemoryPairingStore()
        actor SwitchFixture {
            var failNewServer = true
            var oldLogoutAttempted = false
            func setFailNewServer(_ value: Bool) { failNewServer = value }
            func response(to request: URLRequest) throws -> (Data, HTTPURLResponse) {
                let url = request.url!
                if url.host == "127.0.0.1" && url.path.hasSuffix("/logout") {
                    oldLogoutAttempted = true
                    throw URLError(.cannotConnectToHost)
                }
                if url.host == "family.example.com" && url.path.hasSuffix("/login") {
                    if failNewServer {
                        let resp = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!
                        return (Data(#"{"error":{"code":"INVALID_CREDENTIALS","message":"账号或密码错误。"}}"#.utf8), resp)
                    }
                    let resp = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!
                    return (Data(#"{"deviceId":"dev_new","deviceName":"新后台桌面","pairedAt":"2026-12-07T06:00:00Z"}"#.utf8), resp)
                }
                let isPost = request.httpMethod == "POST"
                let deviceId = url.host == "family.example.com" ? "dev_new" : "dev_old"
                let resp = HTTPURLResponse(url: url, statusCode: isPost ? 201 : 200, httpVersion: nil, headerFields: nil)!
                return (Data(#"{"deviceId":"\#(deviceId)","deviceName":"桌面","pairedAt":"2026-12-07T05:00:00Z"}"#.utf8), resp)
            }
        }
        let fixture = SwitchFixture()
        let client = PlatformPairingClient(persistence: persistence) { try await fixture.response(to: $0) }

        let oldURL = try #require(URL(string: "http://127.0.0.1:8087"))
        let newURL = try #require(URL(string: "https://family.example.com"))

        _ = try await client.login(
            address: oldURL.absoluteString, username: "p1", password: "pw1", deviceName: "桌面", launcherVersion: "1.0"
        )

        // Failed switch must leave original pairing intact
        await #expect(throws: PlatformPairingError.self) {
            try await client.login(
                address: newURL.absoluteString, username: "p2", password: "bad", deviceName: "桌面", launcherVersion: "1.0",
                replaceExisting: true
            )
        }
        let afterFail = try await client.status()
        guard case let .paired(stillOld, stillURL) = afterFail else {
            Issue.record("Expected original pairing to remain intact, got \(afterFail)")
            return
        }
        #expect(stillOld.deviceId == "dev_old")
        #expect(stillURL == oldURL)

        // Successful switch replaces pairing even if old server logout is unreachable
        await fixture.setFailNewServer(false)
        let switched = try await client.login(
            address: newURL.absoluteString, username: "p2", password: "good", deviceName: "桌面", launcherVersion: "1.0",
            replaceExisting: true
        )
        guard case let .paired(newIdentity, switchedURL) = switched else {
            Issue.record("Expected switched pairing, got \(switched)")
            return
        }
        #expect(newIdentity.deviceId == "dev_new")
        #expect(switchedURL == newURL)
        #expect(await fixture.oldLogoutAttempted == true)
    }

    @Test("Force local logout clears pairing when backend is unreachable")
    func forceLocalLogoutClearsOfflineSession() async throws {
        let persistence = MemoryPairingStore()
        actor LogoutFixture {
            var online = true
            func setOnline(_ value: Bool) { online = value }
            func response(to request: URLRequest) throws -> (Data, HTTPURLResponse) {
                guard online else { throw URLError(.cannotConnectToHost) }
                let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!
                return (Data(#"{"deviceId":"dev_1","deviceName":"桌面","pairedAt":"2026-12-07T05:00:00Z"}"#.utf8), resp)
            }
        }
        let fixture = LogoutFixture()
        let client = PlatformPairingClient(persistence: persistence) { try await fixture.response(to: $0) }
        let url = try #require(URL(string: "http://127.0.0.1:8087"))

        _ = try await client.login(
            address: url.absoluteString, username: "parent", password: "pw", deviceName: "桌面", launcherVersion: "1.0"
        )
        await fixture.setOnline(false)

        // Default logout fails when server is unreachable and keeps pairing intact
        await #expect(throws: URLError.self) {
            _ = try await client.logout()
        }
        let offlineStatus = try await client.status()
        guard case .offline = offlineStatus else {
            Issue.record("Expected offline status before force logout, got \(offlineStatus)")
            return
        }

        // Force local logout clears local credentials cleanly
        let signedOut = try await client.logout(forceLocal: true)
        #expect(signedOut == .signedOut(url))
        #expect(try await client.status() == .signedOut(url))
    }

    @Test("PlatformHomeworkTask decodes estimatedMinutes with backward-compatible 20-min default and range clamp")
    func platformHomeworkTaskDecodesEstimatedMinutesSafely() throws {
        let legacyJSON = Data(#"{"id":"hw1","subject":"语文","title":"背古诗","assignedDate":"2026-12-11","status":"pending","revision":1}"#.utf8)
        let legacy = try JSONDecoder().decode(PlatformHomeworkTask.self, from: legacyJSON)
        #expect(legacy.estimatedMinutes == 20)

        let modernJSON = Data(#"{"id":"hw2","subject":"数学","title":"口算20题","assignedDate":"2026-12-11","estimatedMinutes":30,"status":"pending","revision":2}"#.utf8)
        let modern = try JSONDecoder().decode(PlatformHomeworkTask.self, from: modernJSON)
        #expect(modern.estimatedMinutes == 30)

        let clampedJSON = Data(#"{"id":"hw3","subject":"英语","title":"超长任务","assignedDate":"2026-12-11","estimatedMinutes":999,"status":"pending","revision":1}"#.utf8)
        let clamped = try JSONDecoder().decode(PlatformHomeworkTask.self, from: clampedJSON)
        #expect(clamped.estimatedMinutes == 180)
    }

    @Test("ChineseRecitationAnnotation decodes optional isTextbook flag with backward-compatible false default")
    func recitationAnnotationDecodesOptionalIsTextbook() throws {
        let legacy = try JSONDecoder().decode(
            ChineseRecitationAnnotation.self,
            from: Data(#"{"term":"石径","meaning":"石头小路。"}"#.utf8)
        )
        #expect(legacy.isTextbook == false)

        let textbook = try JSONDecoder().decode(
            ChineseRecitationAnnotation.self,
            from: Data(#"{"term":"寒山","meaning":"深秋时节的山。","isTextbook":true}"#.utf8)
        )
        #expect(textbook.isTextbook == true)
    }

    @Test("streamExtractChineseStudyWords POSTs to extract-from-image?stream=1 and parses SSE events including EOF flush")
    func streamExtractChineseStudyWordsEndpointAndSSE() async throws {
        final class MockChineseAIStreamProtocol: URLProtocol, @unchecked Sendable {
            private static let lock = NSLock()
            nonisolated(unsafe) private static var handler: ((URLRequest) -> (Int, [String: String], Data))?

            static func setHandler(_ fn: @escaping @Sendable (URLRequest) -> (Int, [String: String], Data)) {
                lock.withLock { handler = fn }
            }

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

            override func startLoading() {
                let fn = Self.lock.withLock { Self.handler }
                guard let fn, let url = request.url else {
                    client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                    return
                }
                let (status, headers, body) = fn(request)
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !body.isEmpty {
                    client?.urlProtocol(self, didLoad: body)
                }
                client?.urlProtocolDidFinishLoading(self)
            }

            override func stopLoading() {}
        }

        let persistence = MemoryPairingStore()
        let address = "http://127.0.0.1:8087"
        let client = PlatformPairingClient(persistence: persistence) { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
            let body = #"{"deviceId":"dev_extract","deviceName":"识词桌面","pairedAt":"2026-12-12T00:00:00Z","studyScope":"study_extract"}"#
            return (Data(body.utf8), response)
        }
        _ = try await client.login(
            address: address, username: "parent", password: "test-only",
            deviceName: "识词桌面", launcherVersion: "1.0"
        )

        actor EventRecorder {
            var events: [ChineseStudyAIStreamEvent] = []
            func append(_ event: ChineseStudyAIStreamEvent) { events.append(event) }
            func all() -> [ChineseStudyAIStreamEvent] { events }
        }
        final class RequestRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var captured: URLRequest?
            func set(_ req: URLRequest) { lock.withLock { captured = req } }
            func get() -> URLRequest? { lock.withLock { captured } }
        }

        let reqRecorder = RequestRecorder()
        let eventRecorder = EventRecorder()
        PlatformPairingClient.setChineseAIStreamProtocolClassesForTesting([MockChineseAIStreamProtocol.self])
        defer { PlatformPairingClient.setChineseAIStreamProtocolClassesForTesting(nil) }

        // Deliberately omit trailing newline after the final `data:` line to verify SSE EOF lineBuffer flush!
        let ssePayload =
            "event: stage\n" +
            #"data: {"stage":"vision","label":"正在定位词语","progress":0.45}"# + "\n\n" +
            "event: item\n" +
            #"data: {"kind":"candidate","text":"暴风雨","pinyin":"bào fēng yǔ"}"# + "\n\n" +
            "event: result\n" +
            #"data: {"candidates":[{"text":"暴风雨","pinyin":"bào fēng yǔ"},{"text":"蜡烛","pinyin":"là zhú"}]}"#

        MockChineseAIStreamProtocol.setHandler { req in
            reqRecorder.set(req)
            return (200, ["Content-Type": "text/event-stream"], Data(ssePayload.utf8))
        }

        let candidates = try await client.streamExtractChineseStudyWords(
            imageData: Data([0xFF, 0xD8, 0xFF, 0xD9]),
            mimeType: "image/jpeg",
            onEvent: { event in
                await eventRecorder.append(event)
            }
        )

        let captured = try #require(reqRecorder.get())
        let capturedURL = try #require(captured.url)
        #expect(captured.httpMethod == "POST")
        #expect(capturedURL.path == "/api/v1/device/chinese-study/words/extract-from-image")
        #expect(capturedURL.query == "stream=1")
        #expect(captured.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
        #expect(captured.value(forHTTPHeaderField: "Accept") == "text/event-stream")
        #expect(captured.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)

        #expect(candidates.map(\.text) == ["暴风雨", "蜡烛"])
        let events = await eventRecorder.all()
        #expect(events.contains(.stage(stage: "vision", label: "正在定位词语", progress: 0.45)))
        #expect(events.contains {
            if case let .wordCandidate(cand) = $0 {
                return cand.text == "暴风雨" && cand.pinyin == "bào fēng yǔ"
            }
            return false
        })
    }
}
