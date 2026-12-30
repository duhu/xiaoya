import Foundation
import Synchronization
import Testing
@testable import XiaoyaPlatform

private final class WorksheetPairingStore: PlatformPairingPersistence {
    private let session = Mutex<Data?>(nil)
    private let rotateAfterRead = Mutex(false)

    init() {
        setCredential("fixture-token")
    }

    func load() -> Data? {
        let snapshot = session.withLock { $0 }
        let rotate = rotateAfterRead.withLock { flag in
            defer { flag = false }
            return flag
        }
        if rotate { setCredential("rotated") }
        return snapshot
    }

    func rotateAfterNextRead() { rotateAfterRead.withLock { $0 = true } }
    func save(_ data: Data) { Issue.record("Reading a worksheet must not update the session.") }

    func setCredential(_ value: String?) {
        session.withLock { stored in
            stored = value.map { token in
                Data("""
                {"paired":{"_0":"https://math.invalid","_1":{"deviceId":"fixture-device","deviceName":"测试设备",
                "pairedAt":"2026-01-01T00:00:00Z","studyScope":"opaque-scope"},"_2":"\(token)"}}
                """.utf8)
            }
        }
    }
}

@Suite("Read-only workbench catalogue and family math notebook requests")
struct PlatformMathWorksheetTests {
    private static let stem = String(repeating: "ab", count: 32)
    private static let path = "assets/ab/\(stem).jpg"

    private static func page(total: Int, offset: Int, count: Int, firstID: Int? = nil) -> Data {
        let rows = (0..<count).map { index in
            let id = (firstID ?? offset) + index
            let subject = ["数学", "语文", "英语", "科学", ""][id % 5]
            let grade = ["partial", "correct", "ungraded", "wrong"][id % 4]
            return #"{"id":"q\#(id)","subject":"\#(subject)","latestGradingStatus":"\#(grade)","unknown":true}"#
        }
        return Data("""
        {"limit":200,"offset":\(offset),"total":\(total),"questions":[\(rows.joined(separator: ","))]}
        """.utf8)
    }

    @Test(arguments: [0, 200, 401, 705])
    func returnsEverySubjectAndGradingStateWithoutFiltering(total: Int) async throws {
        let pages = stride(from: 0, to: max(1, total), by: 200).map { offset in
            Self.page(total: total, offset: offset, count: min(200, total - offset))
        }
        let calls = Mutex(0)
        let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
            let index = calls.withLock { value in
                defer { value += 1 }
                return value
            }
            try #require(pages.indices.contains(index))
            let url = try #require(request.url)
            #expect(url.host == "math.invalid")
            #expect(url.path == "/api/v1/device/question-bank/questions")
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
            let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(items.count == 3)
            #expect(Set(items) == [
                URLQueryItem(name: "includeUnpracticedWorkbook", value: "true"),
                URLQueryItem(name: "limit", value: "200"),
                URLQueryItem(name: "offset", value: String(index * 200))
            ])
            return (pages[index], try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        #expect(try await client.fetchMathWorkbenchPages(scope: scope) == pages)
        #expect(calls.withLock { $0 } == pages.count)
    }

    @Test func rejectsCredentialRotationBetweenWorkbenchPages() async throws {
        let store = WorksheetPairingStore()
        let client = PlatformPairingClient(persistence: store) { request in
            let url = try #require(request.url)
            #expect(url.query?.contains("offset=0") == true)
            // The first response passes validation, then credentials change before page two.
            store.rotateAfterNextRead()
            return (Self.page(total: 201, offset: 0, count: 200),
                    try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        await #expect(throws: CancellationError.self) { try await client.fetchMathWorkbenchPages(scope: scope) }
    }

    @Test func rejectsInvalidWorkbenchPagesAndResourceOverruns() async throws {
        for invalid in [
            Data(#"{"private-fixture":true}"#.utf8),
            Data(#"{"limit":1,"offset":0,"total":0,"questions":[]}"#.utf8),
            Self.page(total: -1, offset: 0, count: 0),
            Self.page(total: 1, offset: 1, count: 0),
            Self.page(total: 3, offset: 0, count: 2),
            Self.page(total: 1, offset: 0, count: 2),
            Self.page(total: 20_001, offset: 0, count: 200),
            Self.page(total: 0, offset: 0, count: 0) + Data(repeating: 32, count: 8 * 1024 * 1024)
        ] {
            let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
                let url = try #require(request.url)
                return (invalid, try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
            }
            let scope = try #require(try await client.currentMathWorksheetScope())
            await #expect(throws: PlatformPairingError.self) { try await client.fetchMathWorkbenchPages(scope: scope) }
        }
    }

    @Test(arguments: ["changed-total", "duplicate", "http", "cancelled"])
    func discardsIncompleteWorkbenchBatches(failure: String) async throws {
        let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
            let url = try #require(request.url)
            let first = url.query?.contains("offset=0") == true
            if !first && failure == "cancelled" { throw URLError(.cancelled) }
            let status = !first && failure == "http" ? 503 : 200
            let body = first
                ? Self.page(total: 201, offset: 0, count: 200)
                : Self.page(total: failure == "changed-total" ? 202 : 201, offset: 200,
                            count: failure == "changed-total" ? 2 : 1, firstID: failure == "duplicate" ? 0 : 200)
            return (body, try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        if failure == "cancelled" {
            await #expect(throws: CancellationError.self) { try await client.fetchMathWorkbenchPages(scope: scope) }
        } else {
            await #expect(throws: PlatformPairingError.self) { try await client.fetchMathWorkbenchPages(scope: scope) }
        }
    }

    @Test func usesDeviceRoutesAndLocalScopeWithoutSessionProbe() async throws {
        let notebook = Data(#"{"childId":"child-A","mistakes":[]}"#.utf8)
        let image = Data([0xff, 0xd8, 0xff])
        let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
            let url = try #require(request.url)
            #expect(url.host == "math.invalid")
            #expect(url.query == nil)
            #expect(request.httpMethod == "GET")
            #expect(request.httpBody == nil)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.path == "/api/v1/device/math/mistakes" {
                return (notebook, response)
            }
            let expected = ["jpg", "jpeg", "png"].map { "/api/v1/device/question-bank/assets/ab/\(Self.stem).\($0)" }
            #expect(expected.contains(url.path))
            return (image, response)
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        #expect(scope.studyScope == "opaque-scope")
        #expect(try await client.fetchMathNotebook(scope: scope) == notebook)
        for ext in ["jpg", "jpeg", "png"] {
            let path = "assets/ab/\(Self.stem).\(ext)"
            #expect(try await client.fetchMathAsset(relativePath: path, scope: scope) == image)
        }
    }

    @Test func rejectsMissingOrWrongBindingAndInvalidPathsBeforeSending() async throws {
        let store = WorksheetPairingStore()
        let client = PlatformPairingClient(persistence: store) { _ in
            Issue.record("Unexpected network request")
            throw URLError(.badURL)
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        let other = PlatformGrowthScope(serviceURL: scope.serviceURL, deviceId: scope.deviceId, studyScope: "different")
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchMathNotebook(scope: other)
        }
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchMathWorkbenchPages(scope: other)
        }
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchMathAsset(relativePath: Self.path, scope: other)
        }
        for path in [
            "../\(Self.path)", "https://other.invalid/\(Self.path)", "/\(Self.path)", "\(Self.path)?x=1",
            "\(Self.path)\n", "assets/ab/short.jpg", "assets/ab/\(Self.stem).svg", "assets/zz/\(Self.stem).png",
            "assets/ab/\(Self.stem.uppercased()).jpg", "ab/\(Self.stem).png"
        ] {
            await #expect(throws: PlatformPairingError.self) {
                try await client.fetchMathAsset(relativePath: path, scope: scope)
            }
        }
        store.setCredential(nil)
        #expect(try await client.currentMathWorksheetScope() == nil)
        await #expect(throws: PlatformPairingError.self) {
            try await client.fetchMathAsset(relativePath: Self.path, scope: scope)
        }
    }

    @Test(arguments: [true, false])
    func discardsResponsesWhenTheCredentialChanges(isAsset: Bool) async throws {
        let store = WorksheetPairingStore()
        let client = PlatformPairingClient(persistence: store) { request in
            store.setCredential("rotated")
            let url = try #require(request.url)
            return (Data([1]), try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        await #expect(throws: CancellationError.self) {
            if isAsset {
                _ = try await client.fetchMathAsset(relativePath: Self.path, scope: scope)
            } else {
                _ = try await client.fetchMathNotebook(scope: scope)
            }
        }
    }

    @Test(arguments: [302, 401, 403, 404, 503])
    func failsWithoutEchoingServerMessagesOrRevokingTheDevice(status: Int) async throws {
        let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
            let url = try #require(request.url)
            let body = Data(#"{"error":{"code":"DEVICE_REVOKED","message":"private-fixture"}}"#.utf8)
            return (body, try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)))
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        do {
            _ = try await client.fetchMathNotebook(scope: scope)
            Issue.record("Expected a non-200 response to fail.")
        } catch let error as PlatformPairingError {
            #expect(!error.localizedDescription.contains("private-fixture"))
            #expect(!error.localizedDescription.contains("math.invalid"))
            #expect(error.localizedDescription.contains("家庭数学错题本"))
        }
        do {
            _ = try await client.fetchMathWorkbenchPages(scope: scope)
            Issue.record("Expected a non-200 workbench response to fail.")
        } catch let error as PlatformPairingError {
            #expect(!error.localizedDescription.contains("private-fixture"))
            #expect(!error.localizedDescription.contains("math.invalid"))
            #expect(error.localizedDescription.contains("作业台全科题库"))
        }
        if status == 401 || status == 403 {
            await #expect(throws: PlatformPairingError.rejected(
                code: "DEVICE_AUTH_REQUIRED", message: "无法访问题目配图，请重新登录家庭账号。"
            )) {
                try await client.fetchMathAsset(relativePath: Self.path, scope: scope)
            }
        }
        #expect(try await client.currentMathWorksheetScope() == scope)
    }

    @Test func distinguishesTransportFailureFromCancellation() async throws {
        let client = PlatformPairingClient(persistence: WorksheetPairingStore()) { request in
            if request.url?.path.hasSuffix("/math/mistakes") == true {
                throw URLError(.cancelled)
            }
            throw URLError(.notConnectedToInternet, userInfo: [NSLocalizedDescriptionKey: "private-fixture"])
        }
        let scope = try #require(try await client.currentMathWorksheetScope())
        await #expect(throws: CancellationError.self) {
            try await client.fetchMathNotebook(scope: scope)
        }
        await #expect(throws: PlatformPairingError.rejected(
            code: "MATH_UNAVAILABLE", message: "无法连接小芽平台，请检查网络后重试。"
        )) {
            try await client.fetchMathAsset(relativePath: Self.path, scope: scope)
        }
    }
}
