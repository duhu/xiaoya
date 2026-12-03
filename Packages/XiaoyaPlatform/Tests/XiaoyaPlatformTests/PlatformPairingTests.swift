import Foundation
import Testing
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
    @Test("A new client resumes the persisted attempt and clears the credential on revocation")
    func resumesPairing() async throws {
        let persistence = MemoryPairingStore()
        let fixture = PairingFixture()
        let request: PlatformPairingClient.Request = { try await fixture.response(to: $0) }
        let firstClient = PlatformPairingClient(persistence: persistence, request: request)
        let address = "http://127.0.0.1:8087"
        let url = try #require(URL(string: address))

        await #expect(throws: URLError.self) {
            try await firstClient.pair(
                address: address, code: "045621", deviceName: "联调桌面", launcherVersion: "1.0"
            )
        }
        let restarted = PlatformPairingClient(persistence: persistence, request: request)
        #expect(try await restarted.status() == .pending(url))
        var bindingUpdates = try await restarted.bindingUpdates().makeAsyncIterator()
        #expect(await bindingUpdates.next() == .some(nil))
        let result = try await restarted.pair(
            address: address + "/", code: "045621", deviceName: "重启后桌面", launcherVersion: "1.1"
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
        #expect(claims.first == claims.last)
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

    @Test("The pairing client refuses HTTP beyond loopback")
    func refusesNonLocalHTTP() async {
        let fixture = PairingFixture()
        let client = PlatformPairingClient(persistence: MemoryPairingStore()) { try await fixture.response(to: $0) }
        await #expect(throws: PlatformPairingError.invalidAddress) {
            try await client.pair(
                address: "http://example.invalid", code: "045621", deviceName: "联调桌面", launcherVersion: "1.0"
            )
        }
        #expect(await fixture.claims.isEmpty)
    }
}
