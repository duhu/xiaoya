import Foundation
import Security

public struct PlatformDeviceIdentity: Codable, Equatable, Sendable {
    public let deviceId: String
    public let deviceName: String
    public let pairedAt: String
}

public enum PlatformPairingStatus: Equatable, Sendable {
    case unpaired
    case pending(URL)
    case paired(PlatformDeviceIdentity, URL)
    case offline(PlatformDeviceIdentity, URL)
    case revoked(URL)
}

public enum PlatformPairingError: LocalizedError, Equatable {
    case invalidAddress
    case invalidCode
    case alreadyPaired
    case busy
    case invalidResponse
    case keychain(OSStatus)
    case rejected(code: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress: "请输入有效的服务地址。开发机可以使用回环 HTTP 地址。"
        case .invalidCode: "请输入 6 位数字配对码。"
        case .alreadyPaired: "当前桌面已经配对。请从管理后台撤销后再配对。"
        case .busy: "正在检查配对状态，请稍候。"
        case .invalidResponse: "管理服务返回了无法识别的响应。"
        case let .keychain(status): "无法访问本机钥匙串（\(status)）。"
        case let .rejected(_, message): message
        }
    }

    fileprivate var needsNewPairing: Bool {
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

struct DevicePairingKeychain: PlatformPairingPersistence {
    let account: String

    private var attributes: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "cn.pang.xiaoya.launcher.platform-pairing",
            kSecAttrAccount as String: account
        ]
    }

    func load() throws -> Data? {
        var query = attributes
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw PlatformPairingError.keychain(status)
        }
        guard let data = value as? Data else {
            throw PlatformPairingError.invalidResponse
        }
        return data
    }

    func save(_ data: Data) throws {
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(attributes as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = attributes
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(attributes as CFDictionary, update as CFDictionary)
            }
        }
        guard status == errSecSuccess else {
            throw PlatformPairingError.keychain(status)
        }
    }
}

private final class NoPairingRedirects: NSObject, URLSessionTaskDelegate {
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

public actor PlatformPairingClient {
    typealias Request = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private struct Claim: Codable {
        let code: String
        let attemptId: String
        let deviceName: String
        let launcherVersion: String
        let credential: String
    }

    private enum Stored: Codable {
        case pending(URL, Claim)
        case paired(URL, PlatformDeviceIdentity, String)
        case revoked(URL)
    }

    private struct ErrorEnvelope: Decodable {
        struct Details: Decodable {
            let code: String
            let message: String
        }
        let error: Details
    }

    private let persistence: any PlatformPairingPersistence
    private let request: Request
    private var inFlight = false

    public init(keychainAccount: String = "desktop") {
        persistence = DevicePairingKeychain(account: keychainAccount)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoPairingRedirects(), delegateQueue: nil)
        request = { request in
            let (body, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw PlatformPairingError.invalidResponse
            }
            return (body, response)
        }
    }

    init(persistence: any PlatformPairingPersistence, request: @escaping Request) {
        self.persistence = persistence
        self.request = request
    }

    public func status() async throws -> PlatformPairingStatus {
        guard !inFlight else { throw PlatformPairingError.busy }
        inFlight = true
        defer { inFlight = false }

        switch try load() {
        case nil:
            return .unpaired
        case let .pending(url, _):
            return .pending(url)
        case let .revoked(url):
            return .revoked(url)
        case let .paired(url, identity, credential):
            var check = URLRequest(url: url.appending(path: "api/v1/device/session"))
            check.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
            let remote: PlatformDeviceIdentity
            do {
                remote = try await device(from: check, status: 200)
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
            return .paired(remote, url)
        }
    }

    public func pair(
        address: String, code: String, deviceName: String, launcherVersion: String
    ) async throws -> PlatformPairingStatus {
        guard !inFlight else { throw PlatformPairingError.busy }
        inFlight = true
        defer { inFlight = false }

        let url = try Self.serviceURL(address)
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw PlatformPairingError.invalidCode
        }

        let claim: Claim
        switch try load() {
        case .paired:
            throw PlatformPairingError.alreadyPaired
        case let .pending(previousURL, saved) where previousURL == url && saved.code == code:
            claim = saved
        default:
            claim = Claim(
                code: code,
                attemptId: UUID().uuidString.lowercased(),
                deviceName: deviceName,
                launcherVersion: launcherVersion,
                credential: try Self.newCredential()
            )
            try save(.pending(url, claim))
        }

        var request = URLRequest(url: url.appending(path: "api/v1/device/pairing-claims"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(claim)
        do {
            let identity = try await device(from: request, status: 201)
            try save(.paired(url, identity, claim.credential))
            return .paired(identity, url)
        } catch let error as PlatformPairingError where error.needsNewPairing {
            try save(.revoked(url))
            throw error
        }
    }

    private func device(from request: URLRequest, status: Int) async throws -> PlatformDeviceIdentity {
        let (data, response) = try await self.request(request)
        if response.statusCode != status {
            if let error = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) {
                throw PlatformPairingError.rejected(code: error.error.code, message: error.error.message)
            }
            throw PlatformPairingError.invalidResponse
        }
        guard let identity = try? JSONDecoder().decode(PlatformDeviceIdentity.self, from: data),
              !identity.deviceId.isEmpty, !identity.deviceName.isEmpty, !identity.pairedAt.isEmpty else {
            throw PlatformPairingError.invalidResponse
        }
        return identity
    }

    private func load() throws -> Stored? {
        guard let data = try persistence.load() else { return nil }
        return try JSONDecoder().decode(Stored.self, from: data)
    }

    private func save(_ binding: Stored) throws {
        try persistence.save(JSONEncoder().encode(binding))
    }

    private static func serviceURL(_ address: String) throws -> URL {
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.path.isEmpty || components.path == "/",
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost"].contains(host)) else {
            throw PlatformPairingError.invalidAddress
        }
        components.scheme = scheme
        components.host = host
        components.path = ""
        if let port = components.port, !(1...65535).contains(port) {
            throw PlatformPairingError.invalidAddress
        }
        guard let url = components.url else { throw PlatformPairingError.invalidAddress }
        return url
    }

    private static func newCredential() throws -> String {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw PlatformPairingError.keychain(status) }
        return bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
