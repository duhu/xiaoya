import CryptoKit
import Foundation
import OSLog
import XiaoyaCore

public struct PlatformAppDeployment: Decodable, Sendable {
    public let deploymentId: String
    public let deviceId: String
    public let appId: String
    public let version: String
    public let sha256: String
    let sizeBytes: Int
    let minimumHostVersion: String?
}

public enum PlatformAppInstallFailure: String, Error, Encodable, Sendable {
    case packageMismatch = "PACKAGE_MISMATCH"
    case invalidPackage = "PACKAGE_INVALID"
    case incompatibleHost = "HOST_INCOMPATIBLE"
    case downgradeDenied = "DOWNGRADE_DENIED"
    case installFailed = "INSTALL_FAILED"
    case runtimeReloadFailed = "RUNTIME_RELOAD_FAILED"
}

public struct PlatformAppSync: Sendable {
    public typealias Installer = @MainActor @Sendable (PlatformAppDeployment, URL) async -> Result<Void, PlatformAppInstallFailure>?
    public typealias AlreadyInstalledChecker = @MainActor @Sendable (PlatformAppDeployment) async -> Bool

    private struct Assignment: Decodable {
        let deployment: PlatformAppDeployment?
    }

    private struct Receipt: Encodable {
        let sha256: String
        let status: String
        let reasonCode: PlatformAppInstallFailure?

        init(_ deployment: PlatformAppDeployment, result: Result<Void, PlatformAppInstallFailure>) {
            sha256 = deployment.sha256
            switch result {
            case .success: (status, reasonCode) = ("installed", nil)
            case let .failure(failure): (status, reasonCode) = ("failed", failure)
            }
        }
    }

    private let pairing: PlatformPairingClient
    private let hostVersion: String
    private let isAlreadyInstalled: AlreadyInstalledChecker
    private let install: Installer
    private let sessions: PlatformRequestSessions
    private let logger = Logger(subsystem: "cn.pang.xiaoya.launcher", category: "AppSync")
    private let maxPackageSize = 32 * 1024 * 1024

    public init(
        pairing: PlatformPairingClient,
        hostVersion: String,
        isAlreadyInstalled: @escaping AlreadyInstalledChecker = { _ in false },
        install: @escaping Installer
    ) {
        self.pairing = pairing
        self.hostVersion = hostVersion
        self.isAlreadyInstalled = isAlreadyInstalled
        self.install = install
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        sessions = PlatformRequestSessions(configuration: configuration)
    }

    public func run() async {
        while !Task.isCancelled {
            do {
                var connection: Task<Void, Never>?
                for await binding in try await pairing.bindingUpdates() {
                    connection?.cancel()
                    await connection?.value
                    guard !Task.isCancelled else { break }
                    connection = binding.map { binding in Task { await poll(binding) } }
                }
                connection?.cancel()
                await connection?.value
                return
            } catch {
                logger.debug("Cannot read app delivery pairing: \(error.localizedDescription, privacy: .private)")
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func poll(_ binding: PlatformDeviceBinding) async {
        var pendingReceipt: (id: String, receipt: Receipt)?
        var consecutiveFailures = 0
        while !Task.isCancelled {
            do {
                if let pendingReceipt {
                    do {
                        try await submit(pendingReceipt.receipt, id: pendingReceipt.id, binding: binding)
                    } catch let PlatformPairingError.rejected(code, _) where
                        code == "APP_DEPLOYMENT_NOT_FOUND" || code == "APP_RECEIPT_CONFLICT" {
                        logger.debug("The app deployment no longer accepts this receipt.")
                    }
                }
                pendingReceipt = nil
                let request = binding.request(path: "app-deployments")
                let data = try await send(request)
                consecutiveFailures = 0
                if let deployment = try JSONDecoder().decode(Assignment.self, from: data).deployment {
                    try validate(deployment, binding: binding)
                    if let result = try await apply(deployment, binding: binding) {
                        pendingReceipt = (deployment.deploymentId, Receipt(deployment, result: result))
                        continue
                    }
                }
            } catch let error as PlatformPairingError where error.needsNewPairing {
                try? await pairing.invalidateBinding(binding)
                return
            } catch {
                guard !Task.isCancelled else { return }
                consecutiveFailures += 1
                logger.debug("App delivery interrupted: \(error.localizedDescription, privacy: .private)")
            }
            let delaySeconds = consecutiveFailures > 0
                ? min(30, 4 * (1 << min(consecutiveFailures - 1, 3)))
                : 4
            try? await Task.sleep(for: .seconds(delaySeconds))
        }
    }

    private func validate(_ deployment: PlatformAppDeployment, binding: PlatformDeviceBinding) throws {
        guard deployment.deviceId == binding.identity.deviceId,
              deployment.deploymentId.wholeMatch(of: /appdep_[a-f0-9]{32}/) != nil,
              deployment.sha256.wholeMatch(of: /[a-f0-9]{64}/) != nil,
              SemVer(parsing: deployment.version) != nil,
              (1...maxPackageSize).contains(deployment.sizeBytes) else {
            throw PlatformPairingError.invalidResponse
        }
    }

    private func apply(
        _ deployment: PlatformAppDeployment, binding: PlatformDeviceBinding
    ) async throws -> Result<Void, PlatformAppInstallFailure>? {
        if await isAlreadyInstalled(deployment) {
            return .success(())
        }
        if let minimum = deployment.minimumHostVersion {
            let installed = hostVersion.split(separator: ".").count == 2 ? hostVersion + ".0" : hostVersion
            guard let required = SemVer(parsing: minimum), let current = SemVer(parsing: installed),
                  current >= required else { return .failure(.incompatibleHost) }
        }

        var request = binding.request(path: "app-deployments/\(deployment.deploymentId)/package")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        let (downloadedURL, rawResponse) = try await sessions.session(for: request).download(for: request)
        let fm = FileManager.default
        var movedDownloadedFile = false
        defer {
            if !movedDownloadedFile {
                try? fm.removeItem(at: downloadedURL)
            }
        }
        guard let response = rawResponse as? HTTPURLResponse, response.statusCode == 200 else {
            throw PlatformPairingError.invalidResponse
        }
        guard response.mimeType == "application/octet-stream",
              response.expectedContentLength == Int64(deployment.sizeBytes) else {
            return .failure(.packageMismatch)
        }
        let attributes = try fm.attributesOfItem(atPath: downloadedURL.path)
        let fileSize = (attributes[.size] as? NSNumber)?.intValue ?? -1
        guard fileSize == deployment.sizeBytes, fileSize <= maxPackageSize else {
            return .failure(.packageMismatch)
        }
        let handle = try FileHandle(forReadingFrom: downloadedURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        var totalBytes = 0
        while let chunk = try handle.read(upToCount: 65_536), !chunk.isEmpty {
            try Task.checkCancellation()
            totalBytes += chunk.count
            guard totalBytes <= deployment.sizeBytes else { return .failure(.packageMismatch) }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard totalBytes == deployment.sizeBytes, digest == deployment.sha256 else {
            return .failure(.packageMismatch)
        }
        try Task.checkCancellation()
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".xiaoyaapp")
        defer { try? fm.removeItem(at: temp) }
        try fm.moveItem(at: downloadedURL, to: temp)
        movedDownloadedFile = true
        return await install(deployment, temp)
    }

    private func submit(_ receipt: Receipt, id: String, binding: PlatformDeviceBinding) async throws {
        var request = binding.request(path: "app-deployments/\(id)/receipt")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(receipt)
        _ = try await send(request)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await sessions.session(for: request).data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PlatformPairingError.invalidResponse }
        if response.statusCode == 200 { return data }
        if let envelope = try? JSONDecoder().decode(PlatformPairingClient.ErrorEnvelope.self, from: data) {
            throw PlatformPairingError.rejected(code: envelope.error.code, message: envelope.error.message)
        }
        throw PlatformPairingError.invalidResponse
    }
}
