import CryptoKit
import Foundation
import XiaoyaCore

public struct AppMarketCatalogItem: Sendable, Codable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let version: String
    public let category: String
    public let summary: String
    public let author: String?
    public let downloadURL: String
    public let sha256: String?
    public let capabilities: [String]
    public let supportsDesktopWidget: Bool
    public let connectOrigins: [String]
    public let sizeBytes: Int?

    public init(
        id: String,
        name: String,
        version: String,
        category: String = "training",
        summary: String,
        author: String? = nil,
        downloadURL: String,
        sha256: String? = nil,
        capabilities: [String] = [],
        supportsDesktopWidget: Bool = false,
        connectOrigins: [String] = [],
        sizeBytes: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.category = category
        self.summary = summary
        self.author = author
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.capabilities = capabilities
        self.supportsDesktopWidget = supportsDesktopWidget
        self.connectOrigins = connectOrigins
        self.sizeBytes = sizeBytes
    }
}

public struct AppMarketFeedDocument: Sendable, Codable, Equatable {
    public let schemaVersion: Int
    public let marketName: String?
    public let updatedAt: String?
    public let apps: [AppMarketCatalogItem]

    public init(schemaVersion: Int = 1, marketName: String? = nil, updatedAt: String? = nil, apps: [AppMarketCatalogItem]) {
        self.schemaVersion = schemaVersion
        self.marketName = marketName
        self.updatedAt = updatedAt
        self.apps = apps
    }
}

public struct AppMarketFeedConfig: Sendable, Codable, Equatable {
    public var feedURL: String

    public init(feedURL: String = "") {
        self.feedURL = feedURL
    }
}

public enum AppMarketFeedError: Error, LocalizedError, Sendable {
    case invalidFeedURL(String)
    case httpStatus(Int)
    case invalidFeedPayload(String)
    case checksumMismatch(expected: String, actual: String)

    public var errorDescription: String? {
        switch self {
        case let .invalidFeedURL(url): return "应用源地址不合法（支持 https:// 或局域网 http://）：\(url)"
        case let .httpStatus(code): return "请求应用源失败（HTTP \(code)）。"
        case let .invalidFeedPayload(msg): return "应用源 JSON 格式错误：\(msg)"
        case let .checksumMismatch(expected, actual):
            return "应用包 SHA-256 校验不匹配（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…），已拦截安装。"
        }
    }
}

/// Fetches optional parent-configured JSON app feeds (`apps-feed.json`) and downloads packages
/// with SHA-256 verification before handing them to `InstalledAppManager`.
public struct AppMarketFeedClient: Sendable {
    public let storageRoot: URL

    public init(storageRoot: URL = InstalledAppManager.defaultStorageRoot) {
        self.storageRoot = storageRoot
    }

    public var configURL: URL {
        storageRoot.appendingPathComponent("market-feed-config.json")
    }

    public func loadConfig() -> AppMarketFeedConfig {
        guard let data = try? Data(contentsOf: configURL),
              let cfg = try? JSONDecoder().decode(AppMarketFeedConfig.self, from: data) else {
            return AppMarketFeedConfig()
        }
        return cfg
    }

    public func saveConfig(_ config: AppMarketFeedConfig) throws {
        try FileManager.default.createDirectory(at: storageRoot, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(config)
        try data.write(to: configURL, options: .atomic)
    }

    public static func validateFeedOrDownloadURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            throw AppMarketFeedError.invalidFeedURL(raw)
        }
        return url
    }

    public func fetchFeed(from rawURL: String) async throws -> AppMarketFeedDocument {
        let url = try Self.validateFeedOrDownloadURL(rawURL)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppMarketFeedError.httpStatus(http.statusCode)
        }
        do {
            let doc = try JSONDecoder().decode(AppMarketFeedDocument.self, from: data)
            guard doc.schemaVersion == 1 else {
                throw AppMarketFeedError.invalidFeedPayload("不支持的 schemaVersion \(doc.schemaVersion)")
            }
            return doc
        } catch let err as AppMarketFeedError {
            throw err
        } catch {
            throw AppMarketFeedError.invalidFeedPayload(error.localizedDescription)
        }
    }

    public func downloadPackage(for item: AppMarketCatalogItem) async throws -> URL {
        let url = try Self.validateFeedOrDownloadURL(item.downloadURL)
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppMarketFeedError.httpStatus(http.statusCode)
        }
        if let expected = item.sha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !expected.isEmpty {
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actual == expected else {
                throw AppMarketFeedError.checksumMismatch(expected: expected, actual: actual)
            }
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-market-dl", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let outURL = tempDir.appendingPathComponent("\(item.id)-\(UUID().uuidString).xiaoyaapp")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }
}
