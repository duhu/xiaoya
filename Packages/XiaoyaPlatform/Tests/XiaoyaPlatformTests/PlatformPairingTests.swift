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

    @Test("The pairing client refuses HTTP beyond loopback")
    func refusesNonLocalHTTP() async {
        let fixture = PairingFixture()
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { try await fixture.response(to: $0) }
        await #expect(throws: PlatformPairingError.invalidAddress) {
            try await client.login(
                address: "http://example.invalid", username: "parent", password: "fixture-password", deviceName: "联调桌面", launcherVersion: "1.0"
            )
        }
        #expect(await fixture.claims.isEmpty)
    }
}
