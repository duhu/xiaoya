import Foundation
import Synchronization
import Testing
@testable import XiaoyaPlatform

private final class WorksheetPairingStore: PlatformPairingPersistence {
    private let session = Mutex<Data?>(nil)

    init() {
        setCredential("fixture-token")
    }

    func load() -> Data? { session.withLock { $0 } }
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

@Suite("Read-only math worksheet requests")
struct PlatformMathWorksheetTests {
    private static let stem = String(repeating: "ab", count: 32)
    private static let path = "assets/ab/\(stem).jpg"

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
            #expect(error.localizedDescription.contains("错题本"))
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
