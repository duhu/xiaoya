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
    @Test("Original pages use the paired host and reject non-PDF responses, even after a successful HTTP status")
    func readingPageDownload() async throws {
        let ref = PlatformReadingSourcePage(questionIndex: 1, printed: 9, pdf: 15, revision: "abc")
        let old = PlatformReadingChapter(id: "c1", chapterNo: 1, title: "旧书")
        let encoded = try JSONEncoder().encode(old)
        #expect(try JSONDecoder().decode(PlatformReadingChapter.self, from: encoded).sourcePages == nil)
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            if url.path == "/api/v1/device/login" {
                let body = Data(#"{"deviceId":"dev_reader","deviceName":"桌面","pairedAt":"2026-12-14T00:00:00Z"}"#.utf8)
                return (body, try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)))
            }
            #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
            #expect(url.host == "127.0.0.1" && url.path == "/api/v1/device/reading/page")
            #expect(request.httpMethod == "GET")
            let valid = url.query == "chapterId=c1&revision=abc&questionIndex=1&pdf=15"
            let mime = valid ? "application/pdf" : "text/html"
            return (Data("%PDF-1.4".utf8), try #require(HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": mime])))
        }
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchReadingPage(chapterID: "c1", page: ref)
        }
        _ = try await client.login(address: "http://127.0.0.1:8087", username: "parent", password: "test-only",
                                   deviceName: "桌面", launcherVersion: "1.0", allowsLocalHTTP: true)
        #expect(try await client.fetchReadingPage(chapterID: "c1", page: ref) == Data("%PDF-1.4".utf8))
        await #expect(throws: PlatformPairingError.invalidResponse) {
            try await client.fetchReadingPage(chapterID: "stale", page: ref)
        }
    }

    @Test("Reading answers are editable and can only be sent from the completed check sheet")
    func readingQuizCheckAndEdit() {
        let first = PlatformReadingQuestion(index: 4, type: "single_choice", prompt: "第一题",
                                            options: ["甲", "乙", "丙"], correctIndex: 1)
        let second = PlatformReadingQuestion(index: 9, type: "true_false", prompt: "第二题",
                                             options: ["对", "错"], correctIndex: 0)
        var draft = PlatformReadingQuizDraft(questions: [first, second])
        draft.choose(questionIndex: 9, optionIndex: 0)
        draft.choose(questionIndex: 4, optionIndex: 3)
        draft.advance()
        #expect(draft.position == 0 && draft.selections.isEmpty)
        #expect(draft.checkedAnswers == nil)
        draft.choose(questionIndex: 4, optionIndex: 2)
        draft.choose(questionIndex: 4, optionIndex: 0)
        draft.advance()
        #expect(draft.position == 1 && draft.selections[4] == 0)
        draft.back()
        #expect(draft.current == first)
        draft.advance()
        draft.choose(questionIndex: 9, optionIndex: 1)
        #expect(!draft.isChecking && draft.checkedAnswers == nil)
        draft.advance()
        #expect(draft.isChecking)
        #expect(draft.checkedAnswers?.map(\.selectedIndex) == [0, 1])
        draft.choose(questionIndex: 9, optionIndex: 0)
        draft.edit(at: 99)
        #expect(draft.isChecking && draft.selections[9] == 1)
        draft.edit(at: 0)
        #expect(draft.editingFromCheck && draft.checkedAnswers == nil)
        draft.choose(questionIndex: 4, optionIndex: 1)
        draft.advance()
        #expect(draft.checkedAnswers?.map(\.questionIndex) == [4, 9])
        #expect(draft.checkedAnswers?.map(\.isCorrect) == [true, false])
        draft.back()
        #expect(draft.position == 1 && !draft.isChecking && draft.checkedAnswers == nil)
        var empty = PlatformReadingQuizDraft()
        empty.advance()
        #expect(empty.checkedAnswers == nil && !empty.canAdvance)
    }

    #if DEBUG
    @Test("A reading preview starts unpaired and refuses endpoints outside its own loopback port")
    func localReadingPreviewIsolation() async throws {
        for address in ["http://127.0.0.1:46382", "https://example.invalid:46381"] {
            let client = PlatformPairingClient.localPreview(port: 46381)
            #expect(try await client.status() == .unpaired)
            await #expect(throws: PlatformPairingError.invalidAddress) {
                try await client.login(address: address, username: "preview", password: "local-only",
                                       deviceName: "试读", launcherVersion: "1.0", allowsLocalHTTP: true)
            }
        }
    }
    #endif

    @Test("Family library uses authenticated reads without opening a scheduled task")
    func readingLibraryNavigation() async throws {
        let book = #"{"id":"b1","title":"三年级语文","author":"","gradeTerm":"三上","chapterCount":1}"#
        let chapter = PlatformReadingChapter(id: "c1", chapterNo: 1, title: "花的学校", excerpt: "节选")
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            let data: Data
            let status: Int
            if url.path == "/api/v1/device/login" {
                status = 201
                data = Data(#"{"deviceId":"dev_reader","deviceName":"桌面","pairedAt":"2026-12-15T05:00:00Z","studyScope":"reader"}"#.utf8)
            } else {
                #expect(url.path == "/api/v1/device/reading/library")
                #expect(request.httpMethod == "GET")
                #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
                status = 200
                switch url.query {
                case nil:
                    data = Data(#"{"books":[\#(book)]}"#.utf8)
                case "bookId=b1":
                    data = Data(#"{"book":\#(book),"chapters":[{"id":"c1","chapterNo":1,"title":"花的学校","pageRange":"P7","hasAudio":true,"hasVideo":false}]}"#.utf8)
                default:
                    #expect(["bookId=b1&chapterId=c1", "bookId=b1&chapterId=other"].contains(url.query))
                    let value = String(decoding: try JSONEncoder().encode(chapter), as: UTF8.self)
                    data = Data(#"{"book":\#(book),"chapter":\#(value)}"#.utf8)
                }
            }
            return (data, try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        await #expect(throws: PlatformPairingError.self) { try await client.fetchReadingLibrary(.books) }
        _ = try await client.login(address: "http://127.0.0.1:8087", username: "parent", password: "test-only",
                                   deviceName: "桌面", launcherVersion: "1.0")
        let route = PlatformReadingLibraryRoute.chapter(bookId: "b1", chapterId: "c1")
        let contents = try #require(route.parent)
        #expect(contents.parent == .books)
        guard case .books(let books) = try await client.fetchReadingLibrary(.books),
              case .contents(let info, let rows) = try await client.fetchReadingLibrary(contents),
              case .chapter(let detail, let opened) = try await client.fetchReadingLibrary(route) else {
            Issue.record("Unexpected library page")
            return
        }
        #expect(books.first?.chapterCount == 1)
        #expect(info.id == books.first?.id)
        #expect(detail.id == info.id)
        #expect(rows.first?.hasAudio == true)
        #expect(rows.first?.id == opened.id)
        #expect(opened == chapter)
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchReadingLibrary(.chapter(bookId: "b1", chapterId: "other"))
        }
    }

    @Test("Reading requests bind a deferred task to the actual day and reject a different assignment")
    func readingTaskRouting() async throws {
        let day = "2026-12-15"
        let deferred = "reading-plan-2026-12-14"
        let regular = "reading-plan-\(day)"
        let chapter = PlatformReadingChapter(id: "ch1", chapterNo: 1, title: "第一回")
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            let status: Int
            let data: Data
            switch url.path {
            case "/api/v1/device/login":
                status = 201
                data = Data(#"{"deviceId":"dev_reader","deviceName":"桌面","pairedAt":"2026-12-15T05:00:00Z","studyScope":"reader"}"#.utf8)
            case "/api/v1/device/reading/today":
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                #expect(items.first { $0.name == "date" }?.value == day)
                let task = items.first { $0.name == "taskId" }?.value
                // Model an older server ignoring an unrecognised target.
                let target = task == deferred ? deferred : regular
                status = 200
                data = try JSONEncoder().encode(PlatformReadingTodayResponse(
                    day: day, scheduled: true, scheduleId: target == deferred ? "rs_old" : "rs_today",
                    taskId: target, status: "pending", chapter: chapter
                ))
            default:
                #expect(url.path == "/api/v1/device/reading/sessions")
                let payload = try JSONDecoder().decode(PlatformReadingSessionRequest.self, from: #require(request.httpBody))
                #expect(payload.scheduleId == "rs_old")
                #expect(payload.day == day)
                #expect(payload.sessionId == "rd-2026-12-15-rs_old-ch1")
                status = 409
                data = Data(#"{"error":{"code":"READING_SCHEDULE_CHANGED","message":"阅读计划已调整"}}"#.utf8)
            }
            return (data, try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        _ = try await client.login(address: "http://127.0.0.1:8087", username: "parent", password: "test-only",
                                   deviceName: "桌面", launcherVersion: "1.0")
        let old = try await client.fetchReadingToday(day: day, taskId: deferred)
        let today = try await client.fetchReadingToday(day: day, taskId: regular)
        #expect(old.scheduleId == "rs_old")
        #expect(today.scheduleId == "rs_today")
        #expect(old.submissionID != today.submissionID)
        #expect(try await client.fetchReadingToday(day: day).submissionID == today.submissionID)
        #expect(try await client.fetchReadingToday(day: day, taskId: deferred).submissionID == old.submissionID)
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchReadingToday(day: day, taskId: "reading-plan-2026-12-13")
        }
        let request = PlatformReadingSessionRequest(
            sessionId: try #require(old.submissionID), day: old.day, scheduleId: old.scheduleId,
            bookId: "book", chapterId: chapter.id, usedAudio: false, usedVideo: false,
            durationSeconds: 60, answers: [], addedWords: []
        )
        await #expect(throws: PlatformPairingError.rejected(code: "READING_SCHEDULE_CHANGED", message: "阅读计划已调整")) {
            try await client.submitReadingSession(request)
        }
        #expect(try await client.fetchReadingToday(day: day, taskId: deferred).taskId == deferred)
    }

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
        "http://example.invalid", "http://bam.home", "http://8.8.8.8", "http://172.32.0.1", "http://100.63.255.255", "http://100.128.0.1",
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

    @Test("Only Tailscale HTTP uses the direct session, including after changing families")
    func directSessionOnlyForTailscaleHTTP() throws {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 17
        let sessions = PlatformRequestSessions(configuration: config)
        func session(_ address: String) throws -> URLSession {
            let url = try #require(URL(string: address))
            return sessions.session(for: URLRequest(url: url))
        }
        let normal = try session("https://school.example")
        let direct = try session("http://100.112.227.40:8087")
        #expect(normal !== direct)
        #expect(direct.configuration.connectionProxyDictionary?.isEmpty == true)
        #expect(direct.configuration.timeoutIntervalForRequest == 17)
        #expect(direct.delegate is NoPlatformRedirects)
        #expect(normal.delegate is NoPlatformRedirects)
        #expect(try session("http://100.64.0.1") === direct)
        #expect(try session("http://100.127.255.254") === direct)
        for address in ["https://100.112.227.40", "http://100.63.255.255", "http://100.128.0.0",
                        "http://100.112.227.40.example", "http://192.168.1.2", "http://localhost"] {
            #expect(try session(address) === normal)
        }
    }

    @Test("Dedicated AI and Chinese streaming sessions have resource ceilings above multi-page request timeouts")
    func aiTimeoutCeilingsCoverLongRequests() {
        #expect(PlatformPairingClient.aiRequestTimeoutForRequest >= 120)
        #expect(PlatformPairingClient.aiRequestTimeoutForResource >= 150)
        #expect(PlatformPairingClient.chineseAIStreamTimeoutForRequest >= 90)
        #expect(PlatformPairingClient.chineseAIStreamTimeoutForResource >= 150)
    }

    @Test("Desktop and exam helper allow Tailscale HTTP without disabling ATS globally")
    func appTransportSecurityForTailscale() throws {
        let root = URL(fileURLWithPath: #filePath + "/../../../../../").standardizedFileURL
        for file in ["App/Resources/Info.plist", "Tools/ExamCropPrototype/Info.plist"] {
            let data = try Data(contentsOf: root.appending(path: file))
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            let properties = try #require(plist as? [String: Any])
            let ats = try #require(properties["NSAppTransportSecurity"] as? [String: Any])
            #expect(ats["NSAllowsArbitraryLoads"] as? Bool != true)
            let domains = try #require(ats["NSExceptionDomains"] as? [String: [String: Any]])
            #expect(domains["100.64.0.0/10"]?["NSExceptionAllowsInsecureHTTPLoads"] as? Bool == true)
        }
    }

    @Test("Tailscale CGNAT 100.64.0.0/10 HTTP requires confirmation and pairs cleanly")
    func pairsOverConfirmedTailscaleHTTP() async throws {
        let address = "http://100.112.227.40:8087"
        let url = try #require(URL(string: address))
        let persistence = MemoryPairingStore()
        let identity = PlatformDeviceIdentity(deviceId: "dev_ts", deviceName: "Tailscale桌面", pairedAt: "2026-12-13T00:00:00Z",
                                              studyScope: nil)
        let request: PlatformPairingClient.Request = { request in
            let endpoint = try #require(request.url)
            #expect(endpoint.host == "100.112.227.40")
            #expect(endpoint.port == 8087)
            let isLogin = request.httpMethod == "POST"
            let response = try #require(HTTPURLResponse(url: endpoint, statusCode: isLogin ? 201 : 200,
                                                          httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(identity), response)
        }
        let client = PlatformPairingClient(persistence: persistence, request: request)
        await #expect(throws: PlatformPairingError.localHTTPConfirmationRequired) {
            try await client.login(address: address, username: "parent", password: "fixture-password",
                                   deviceName: identity.deviceName, launcherVersion: "1.0")
        }
        let signedIn = try await client.login(address: address, username: "parent", password: "fixture-password",
                                              deviceName: identity.deviceName, launcherVersion: "1.0", allowsLocalHTTP: true)
        #expect(signedIn == .paired(identity, url))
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

    @Test("PlatformHomeworkTask v2 decodes full recurring/deferred/missed fields and legacy v1 defaults safely")
    func platformHomeworkV2ModelsAndSummary() throws {
        let legacyJSON = Data(#"{"id":"hw-v1","subject":"语文","title":"读课文","assignedDate":"2026-12-12","status":"pending","revision":1}"#.utf8)
        let legacy = try JSONDecoder().decode(PlatformHomeworkTask.self, from: legacyJSON)
        #expect(legacy.actualMinutes == 0)
        #expect(legacy.planId == nil)
        #expect(legacy.planKind == .once)
        #expect(legacy.weekKey == nil)
        #expect(legacy.weekSlot == nil)
        #expect(legacy.weekTotalSlots == nil)
        #expect(legacy.dueDate == nil)
        #expect(legacy.deferredFromDate == nil)
        #expect(legacy.deferCount == 0)
        #expect(legacy.missedAt == nil)

        let fullV2JSON = Data("""
        {
          "id": "hw-v2",
          "subject": "数学",
          "title": "计算练习",
          "assignedDate": "2026-12-12",
          "estimatedMinutes": 35,
          "status": "missed",
          "revision": 4,
          "actualMinutes": 28,
          "planId": "plan-weekly-1",
          "planKind": "weekly",
          "weekKey": "2026-W50",
          "weekSlot": 2,
          "weekTotalSlots": 3,
          "dueDate": "2026-12-13",
          "deferredFromDate": "2026-12-11",
          "deferCount": 1,
          "missedAt": 1765550000
        }
        """.utf8)
        let full = try JSONDecoder().decode(PlatformHomeworkTask.self, from: fullV2JSON)
        #expect(full.status == .missed)
        #expect(full.estimatedMinutes == 35)
        #expect(full.actualMinutes == 28)
        #expect(full.planId == "plan-weekly-1")
        #expect(full.planKind == .weekly)
        #expect(full.weekKey == "2026-W50")
        #expect(full.weekSlot == 2)
        #expect(full.weekTotalSlots == 3)
        #expect(full.dueDate == "2026-12-13")
        #expect(full.deferredFromDate == "2026-12-11")
        #expect(full.deferCount == 1)
        #expect(full.missedAt == 1_765_550_000)

        let partialSummary = try JSONDecoder().decode(PlatformHomeworkSummary.self, from: Data("{}".utf8))
        #expect(partialSummary.pendingCount == 0)
        #expect(partialSummary.completedCount == 0)
        #expect(partialSummary.missedCount == 0)
        #expect(partialSummary.deadlineTime == "21:00")
        #expect(partialSummary.dailyBonusGranted == false)
        #expect(partialSummary.earlyBonusGranted == false)
        #expect(partialSummary.canDeferToday == false)

        let listV2JSON = Data("""
        {
          "date": "2026-12-12",
          "tasks": [
            {"id":"hw-1","subject":"数学","title":"口算","assignedDate":"2026-12-12","estimatedMinutes":20,"status":"pending","revision":1}
          ],
          "summary": {
            "pendingCount": 2,
            "completedCount": 1,
            "missedCount": 0,
            "pendingWorkMinutes": 80,
            "pendingRestMinutes": 10,
            "pendingTotalMinutes": 90,
            "todayRequiredPendingMinutes": 60,
            "todayRequiredRestMinutes": 10,
            "todayRequiredTotalMinutes": 70,
            "deadlineTime": "20:30",
            "dailyBonusStars": 2,
            "earlyBonusStars": 1,
            "dailyBonusGranted": false,
            "earlyBonusGranted": true,
            "canDeferToday": true
          }
        }
        """.utf8)
        let listResponse = try JSONDecoder().decode(PlatformHomeworkListResponse.self, from: listV2JSON)
        #expect(listResponse.date == "2026-12-12")
        #expect(listResponse.tasks.count == 1)
        let summary = try #require(listResponse.summary)
        #expect(summary.pendingCount == 2)
        #expect(summary.completedCount == 1)
        #expect(summary.pendingWorkMinutes == 80)
        #expect(summary.pendingRestMinutes == 10)
        #expect(summary.pendingTotalMinutes == 90)
        #expect(summary.todayRequiredPendingMinutes == 60)
        #expect(summary.todayRequiredRestMinutes == 10)
        #expect(summary.todayRequiredTotalMinutes == 70)
        #expect(summary.deadlineTime == "20:30")
        #expect(summary.dailyBonusStars == 2)
        #expect(summary.earlyBonusStars == 1)
        #expect(summary.dailyBonusGranted == false)
        #expect(summary.earlyBonusGranted == true)
        #expect(summary.canDeferToday == true)

        let bonusJSON = Data("""
        {
          "task": {"id":"hw-1","subject":"数学","title":"口算","assignedDate":"2026-12-12","estimatedMinutes":20,"actualMinutes":18,"status":"completed","revision":2},
          "bonusGranted": {
            "allDoneStars": 2,
            "earlyStars": 1,
            "totalBonusStars": 3,
            "deadlineTime": "21:00"
          }
        }
        """.utf8)
        let completeResp = try JSONDecoder().decode(PlatformHomeworkCompleteResponse.self, from: bonusJSON)
        #expect(completeResp.task.status == .completed)
        #expect(completeResp.task.actualMinutes == 18)
        #expect(completeResp.bonusGranted == PlatformHomeworkBonusGranted(
            allDoneStars: 2, earlyStars: 1, totalBonusStars: 3, deadlineTime: "21:00"
        ))

        // Flat server JSON format for `complete` (real server spreads task fields at top level)
        let flatCompleteJSON = Data("""
        {
          "id":"hw-flat-1","subject":"数学","title":"口算","assignedDate":"2026-12-12","estimatedMinutes":20,"actualMinutes":19,"status":"completed","revision":3,
          "bonusGranted": {
            "allDoneStars": 2,
            "earlyStars": 0,
            "totalBonusStars": 2,
            "deadlineTime": "21:00"
          }
        }
        """.utf8)
        let flatCompleteResp = try JSONDecoder().decode(PlatformHomeworkCompleteResponse.self, from: flatCompleteJSON)
        #expect(flatCompleteResp.task.id == "hw-flat-1")
        #expect(flatCompleteResp.task.status == .completed)
        #expect(flatCompleteResp.task.actualMinutes == 19)
        #expect(flatCompleteResp.task.revision == 3)
        #expect(flatCompleteResp.bonusGranted == PlatformHomeworkBonusGranted(
            allDoneStars: 2, earlyStars: 0, totalBonusStars: 2, deadlineTime: "21:00"
        ))

        // Flat server JSON format for `record_focus` (real server returns `{**task_dict, "recorded": bool}`)
        let flatFocusJSON = Data("""
        {
          "id":"hw-focus-flat","subject":"语文","title":"默写","assignedDate":"2026-12-12","estimatedMinutes":20,"actualMinutes":15,"status":"pending","revision":4,
          "recorded": true
        }
        """.utf8)
        let flatFocusResp = try JSONDecoder().decode(PlatformHomeworkFocusRecordResponse.self, from: flatFocusJSON)
        #expect(flatFocusResp.task.id == "hw-focus-flat")
        #expect(flatFocusResp.task.actualMinutes == 15)
        #expect(flatFocusResp.task.revision == 4)
        #expect(flatFocusResp.recorded == true)

        // Flat `record_focus` with `recorded: false` (idempotent duplicate session)
        let flatFocusDupJSON = Data("""
        {
          "id":"hw-focus-flat","subject":"语文","title":"默写","assignedDate":"2026-12-12","estimatedMinutes":20,"actualMinutes":15,"status":"pending","revision":4,
          "recorded": false
        }
        """.utf8)
        let flatFocusDupResp = try JSONDecoder().decode(PlatformHomeworkFocusRecordResponse.self, from: flatFocusDupJSON)
        #expect(flatFocusDupResp.task.id == "hw-focus-flat")
        #expect(flatFocusDupResp.recorded == false)

        // Wrapped JSON format for `record_focus` (backward compatibility)
        let wrappedFocusJSON = Data("""
        {
          "task": {"id":"hw-focus-wrapped","subject":"英语","title":"听写","assignedDate":"2026-12-12","estimatedMinutes":15,"actualMinutes":12,"status":"pending","revision":2},
          "recorded": true
        }
        """.utf8)
        let wrappedFocusResp = try JSONDecoder().decode(PlatformHomeworkFocusRecordResponse.self, from: wrappedFocusJSON)
        #expect(wrappedFocusResp.task.id == "hw-focus-wrapped")
        #expect(wrappedFocusResp.task.actualMinutes == 12)
        #expect(wrappedFocusResp.recorded == true)
    }

    @Test("Homework v2 wire actions serialize planKind, completeWithBonus, record_focus, and defer cleanly")
    func homeworkV2WireActions() async throws {
        actor RequestLog {
            var bodies: [[String: JSONValue]] = []
            func append(_ body: [String: JSONValue]) { bodies.append(body) }
            func all() -> [[String: JSONValue]] { bodies }
        }
        let log = RequestLog()
        let day = "2026-12-12"
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            if url.path == "/api/v1/device/login" {
                let resp = try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
                let body = #"{"deviceId":"dev_hw2","deviceName":"桌面","pairedAt":"2026-12-12T08:00:00Z","studyScope":"study_hw2"}"#
                return (Data(body.utf8), resp)
            }
            #expect(url.path == "/api/v1/device/homework")
            #expect(request.httpMethod == "POST")
            let rawBody = try #require(request.httpBody)
            let payload = try JSONDecoder().decode([String: JSONValue].self, from: rawBody)
            await log.append(payload)

            let responseJSON: String
            switch payload["action"] {
            case .string("add"):
                let kind = payload["planKind"]?.stringValue ?? "once"
                responseJSON = #"{"id":"\#(payload["id"]?.stringValue ?? "")","subject":"数学","title":"口算","assignedDate":"\#(day)","estimatedMinutes":25,"status":"pending","revision":1,"planKind":"\#(kind)"}"#
            case .string("complete"):
                if payload["id"] == .string("hw-bonus-flat") {
                    responseJSON = """
                    {
                      "id":"hw-bonus-flat","subject":"数学","title":"口算","assignedDate":"\(day)","estimatedMinutes":25,"actualMinutes":24,"status":"completed","revision":2,
                      "bonusGranted":{"allDoneStars":2,"earlyStars":1,"totalBonusStars":3,"deadlineTime":"21:00"}
                    }
                    """
                } else {
                    responseJSON = """
                    {
                      "task":{"id":"hw-bonus","subject":"数学","title":"口算","assignedDate":"\(day)","estimatedMinutes":25,"actualMinutes":22,"status":"completed","revision":2},
                      "bonusGranted":{"allDoneStars":2,"earlyStars":1,"totalBonusStars":3,"deadlineTime":"21:00"}
                    }
                    """
                }
            case .string("record_focus"):
                if payload["id"] == .string("hw-focus-flat") {
                    responseJSON = """
                    {
                      "id":"hw-focus-flat","subject":"语文","title":"默写","assignedDate":"\(day)","estimatedMinutes":20,"actualMinutes":18,"status":"pending","revision":4,
                      "recorded":true
                    }
                    """
                } else {
                    responseJSON = """
                    {
                      "task":{"id":"hw-focus","subject":"语文","title":"默写","assignedDate":"\(day)","estimatedMinutes":20,"actualMinutes":15,"status":"pending","revision":3},
                      "recorded":true
                    }
                    """
                }
            case .string("defer"):
                responseJSON = #"{"id":"hw-defer","subject":"英语","title":"听写","assignedDate":"2026-12-13","estimatedMinutes":15,"status":"pending","revision":4,"deferredFromDate":"2026-12-12","deferCount":1}"#
            case .string("update"):
                responseJSON = #"{"id":"hw-edit","subject":"语文","title":"抄写词语两遍","assignedDate":"2026-12-12","estimatedMinutes":35,"status":"pending","revision":5}"#
            default:
                Issue.record("Unexpected homework action: \(String(describing: payload["action"]))")
                responseJSON = "{}"
            }
            let resp = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(responseJSON.utf8), resp)
        }

        _ = try await client.login(
            address: "http://127.0.0.1:8087", username: "parent", password: "pw",
            deviceName: "桌面", launcherVersion: "1.0"
        )
        let scope = try #require(await client.deviceBinding()?.growthScope)

        // 1. addHomework(.once) omits planKind/weekdays/weeklyCount
        _ = try await client.addHomework(
            id: "hw-once", title: "口算", subject: "数学", day: day, estimatedMinutes: 25, scope: scope
        )
        // 2. addHomework(.daily) includes planKind + weekdays
        let dailyTask = try await client.addHomework(
            id: "hw-daily", title: "口算", subject: "数学", day: day, estimatedMinutes: 25,
            planKind: .daily, weekdays: [1, 2, 3, 4, 5], scope: scope
        )
        #expect(dailyTask.planKind == .daily)
        // 3. addHomework(.weekly) includes planKind + weeklyCount
        let weeklyTask = try await client.addHomework(
            id: "hw-weekly", title: "口算", subject: "数学", day: day, estimatedMinutes: 25,
            planKind: .weekly, weeklyCount: 3, scope: scope
        )
        #expect(weeklyTask.planKind == .weekly)
        // 4. completeHomeworkWithBonus sends actualMinutes and parses both wrapped & flat bonusGranted
        let completeResp = try await client.completeHomeworkWithBonus(
            id: "hw-bonus", revision: 1, actualMinutes: 22, scope: scope
        )
        #expect(completeResp.task.actualMinutes == 22)
        #expect(completeResp.bonusGranted?.totalBonusStars == 3)

        let completeFlatResp = try await client.completeHomeworkWithBonus(
            id: "hw-bonus-flat", revision: 1, actualMinutes: 24, scope: scope
        )
        #expect(completeFlatResp.task.id == "hw-bonus-flat")
        #expect(completeFlatResp.task.actualMinutes == 24)
        #expect(completeFlatResp.bonusGranted?.totalBonusStars == 3)

        // 5. recordHomeworkFocus sends action="record_focus" + sessionId + minutes (both wrapped & flat)
        let focusResp = try await client.recordHomeworkFocus(
            id: "hw-focus", sessionId: "sess-123", minutes: 15, scope: scope
        )
        #expect(focusResp.recorded == true)
        #expect(focusResp.task.actualMinutes == 15)

        let focusFlatResp = try await client.recordHomeworkFocus(
            id: "hw-focus-flat", sessionId: "sess-456", minutes: 18, scope: scope
        )
        #expect(focusFlatResp.recorded == true)
        #expect(focusFlatResp.task.id == "hw-focus-flat")
        #expect(focusFlatResp.task.actualMinutes == 18)
        #expect(focusFlatResp.task.revision == 4)

        // 6. deferHomework sends action="defer" + revision
        let deferred = try await client.deferHomework(id: "hw-defer", revision: 3, scope: scope)
        #expect(deferred.deferredFromDate == "2026-12-12")
        #expect(deferred.deferCount == 1)

        // 7. updateHomework sends action="update" + revision + clamped minutes
        let updated = try await client.updateHomework(
            id: "hw-edit",
            revision: 4,
            title: "抄写词语两遍",
            subject: "语文",
            estimatedMinutes: 35,
            scope: scope
        )
        #expect(updated.title == "抄写词语两遍")
        #expect(updated.subject == "语文")
        #expect(updated.estimatedMinutes == 35)
        #expect(updated.revision == 5)

        let bodies = await log.all()
        #expect(bodies.count == 9)

        #expect(bodies[0]["action"] == .string("add"))
        #expect(bodies[0]["planKind"] == nil)
        #expect(bodies[0]["weekdays"] == nil)
        #expect(bodies[0]["weeklyCount"] == nil)

        #expect(bodies[1]["planKind"] == .string("daily"))
        #expect(bodies[1]["weekdays"] == .array([.number(1), .number(2), .number(3), .number(4), .number(5)]))
        #expect(bodies[1]["weeklyCount"] == nil)

        #expect(bodies[2]["planKind"] == .string("weekly"))
        #expect(bodies[2]["weeklyCount"] == .number(3))
        #expect(bodies[2]["weekdays"] == nil)

        #expect(bodies[3]["action"] == .string("complete"))
        #expect(bodies[3]["id"] == .string("hw-bonus"))
        #expect(bodies[3]["revision"] == .number(1))
        #expect(bodies[3]["actualMinutes"] == .number(22))

        #expect(bodies[4]["action"] == .string("complete"))
        #expect(bodies[4]["id"] == .string("hw-bonus-flat"))
        #expect(bodies[4]["actualMinutes"] == .number(24))

        #expect(bodies[5]["action"] == .string("record_focus"))
        #expect(bodies[5]["id"] == .string("hw-focus"))
        #expect(bodies[5]["sessionId"] == .string("sess-123"))
        #expect(bodies[5]["minutes"] == .number(15))

        #expect(bodies[6]["action"] == .string("record_focus"))
        #expect(bodies[6]["id"] == .string("hw-focus-flat"))
        #expect(bodies[6]["sessionId"] == .string("sess-456"))
        #expect(bodies[6]["minutes"] == .number(18))

        #expect(bodies[7]["action"] == .string("defer"))
        #expect(bodies[7]["id"] == .string("hw-defer"))
        #expect(bodies[7]["revision"] == .number(3))

        #expect(bodies[8]["action"] == .string("update"))
        #expect(bodies[8]["id"] == .string("hw-edit"))
        #expect(bodies[8]["revision"] == .number(4))
        #expect(bodies[8]["title"] == .string("抄写词语两遍"))
        #expect(bodies[8]["subject"] == .string("语文"))
        #expect(bodies[8]["estimatedMinutes"] == .number(35))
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

    @Test
    func homeworkRolloverConfirmAndUndoRoundTrip() async throws {
        let day = "2027-02-04"
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { request in
            let url = try #require(request.url)
            if url.path == "/api/v1/device/login" {
                let resp = try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
                let body = #"{"deviceId":"dev_rlv","deviceName":"桌面","pairedAt":"2027-02-04T08:00:00Z","studyScope":"study_rlv"}"#
                return (Data(body.utf8), resp)
            }
            #expect(url.path == "/api/v1/device/homework/rollover")
            #expect(request.httpMethod == "POST")
            let payload = try JSONDecoder().decode([String: JSONValue].self, from: try #require(request.httpBody))
            let json: String
            switch payload["action"] {
            case .string("confirm"):
                json = """
                {
                  "applied": true,
                  "alreadyApplied": false,
                  "rollover": {
                    "id": "rlv_abc123",
                    "rolloverDay": "\(day)",
                    "firstPendingDay": "2027-02-01",
                    "deltaDays": 3,
                    "keepTodayCount": 2,
                    "shiftForwardCount": 6,
                    "canUndo": true,
                    "createdAt": 1798440000
                  },
                  "tasks": [
                    {"id":"t1","subject":"数学","title":"练习册P1","assignedDate":"\(day)","estimatedMinutes":15,"status":"pending","revision":2}
                  ],
                  "summary": {
                    "pendingCount": 1,
                    "rolloverPrompt": {"needed": false, "backlogDays": 0},
                    "lastRollover": {
                      "id": "rlv_abc123",
                      "rolloverDay": "\(day)",
                      "firstPendingDay": "2027-02-01",
                      "deltaDays": 3,
                      "keepTodayCount": 2,
                      "shiftForwardCount": 6,
                      "canUndo": true,
                      "createdAt": 1798440000
                    }
                  }
                }
                """
            case .string("undo"):
                #expect(payload["rolloverId"] == .string("rlv_abc123"))
                json = """
                {
                  "undone": true,
                  "rolloverId": "rlv_abc123",
                  "tasks": [
                    {"id":"t1","subject":"数学","title":"练习册P1","assignedDate":"\(day)","deferredFromDate":"2027-02-01","deferCount":3,"estimatedMinutes":15,"status":"pending","revision":3}
                  ],
                  "summary": {
                    "pendingCount": 4,
                    "rolloverPrompt": {
                      "needed": true,
                      "firstPendingDay": "2027-02-01",
                      "backlogDays": 3,
                      "backlogCapped": false,
                      "distinctDaysCount": 4,
                      "keepTodayCount": 2,
                      "shiftForwardCount": 6,
                      "shiftDeltaDays": 3,
                      "affectedSubjects": ["数学", "语文", "英语"],
                      "keepTodayItems": [{"id":"t1","subject":"数学","title":"练习册P1","originalDate":"2027-02-01"}],
                      "previewItems": [{"id":"t2","subject":"数学","title":"口算一页（补 02-02）","fromDate":"2027-02-02","toDate":"2027-02-05","kind":"daily_makeup"}]
                    }
                  }
                }
                """
            default:
                Issue.record("Unexpected rollover action: \(String(describing: payload["action"]))")
                json = "{}"
            }
            let resp = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(json.utf8), resp)
        }

        _ = try await client.login(
            address: "http://127.0.0.1:8765",
            username: "parent",
            password: "secret",
            deviceName: "桌面",
            launcherVersion: "1.0"
        )
        let scope = try #require(await client.deviceBinding()?.growthScope)
        let confirmed = try await client.confirmHomeworkRollover(day: day, scope: scope)
        #expect(confirmed.applied == true)
        #expect(confirmed.rollover?.id == "rlv_abc123")
        #expect(confirmed.summary?.lastRollover?.canUndo == true)
        #expect(confirmed.summary?.rolloverPrompt?.needed == false)

        let undone = try await client.undoHomeworkRollover(day: day, rolloverId: "rlv_abc123", scope: scope)
        #expect(undone.undone == true)
        #expect(undone.summary?.rolloverPrompt?.needed == true)
        #expect(undone.summary?.rolloverPrompt?.shiftDeltaDays == 3)
        #expect(undone.summary?.rolloverPrompt?.previewItems.first?.toDate == "2027-02-05")
    }
}
