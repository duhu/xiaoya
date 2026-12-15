import Foundation
import UniformTypeIdentifiers

// MARK: - Standard Flat-Folder Learning Files Wire Models

public struct PlatformLearningFolder: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let sortOrder: Int
    public let fileCount: Int
    public let createdAt: Int
    public let updatedAt: Int

    public init(
        id: String,
        name: String,
        sortOrder: Int = 0,
        fileCount: Int = 0,
        createdAt: Int = 0,
        updatedAt: Int = 0
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.fileCount = fileCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PlatformLearningFile: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let folderId: String?
    public let folderName: String
    public let title: String
    public let filename: String
    public let fileKind: String
    public let mimeType: String
    public let byteSize: Int
    public let pageCount: Int?
    public let streamUrl: String
    public let coverUrl: String?
    public let createdAt: Int
    public let updatedAt: Int

    public var isPDF: Bool { fileKind == "pdf" }
    public var isImage: Bool { fileKind == "image" }
    public var isAudio: Bool { fileKind == "audio" }
    public var isVideo: Bool { fileKind == "video" }

    public init(
        id: String,
        folderId: String? = nil,
        folderName: String = "",
        title: String,
        filename: String,
        fileKind: String,
        mimeType: String,
        byteSize: Int,
        pageCount: Int? = nil,
        streamUrl: String,
        coverUrl: String? = nil,
        createdAt: Int = 0,
        updatedAt: Int = 0
    ) {
        self.id = id
        self.folderId = folderId
        self.folderName = folderName
        self.title = title
        self.filename = filename
        self.fileKind = fileKind
        self.mimeType = mimeType
        self.byteSize = byteSize
        self.pageCount = pageCount
        self.streamUrl = streamUrl
        self.coverUrl = coverUrl
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PlatformLearningFilesResponse: Codable, Equatable, Sendable {
    public let folders: [PlatformLearningFolder]
    public let files: [PlatformLearningFile]
    public let totalFiles: Int
    public let uncategorizedCount: Int
    public let kindCounts: [String: Int]

    public init(
        folders: [PlatformLearningFolder] = [],
        files: [PlatformLearningFile] = [],
        totalFiles: Int = 0,
        uncategorizedCount: Int = 0,
        kindCounts: [String: Int] = [:]
    ) {
        self.folders = folders
        self.files = files
        self.totalFiles = totalFiles
        self.uncategorizedCount = uncategorizedCount
        self.kindCounts = kindCounts
    }
}

private struct LearningFolderEnvelope: Decodable {
    let folder: PlatformLearningFolder
}

private struct LearningFileEnvelope: Decodable {
    let file: PlatformLearningFile
}

public struct PlatformLearningFolderDeleteResponse: Codable, Equatable, Sendable {
    public let deletedFolderId: String
    public let uncategorizedFiles: Int
}

public struct PlatformLearningFileDeleteResponse: Codable, Equatable, Sendable {
    public let deletedFileId: String
}

// MARK: - PlatformPairingClient Learning Files APIs

extension PlatformPairingClient {
    public static let supportedLearningFileExtensions: Set<String> = [
        "pdf",
        "png", "jpg", "jpeg", "webp", "gif",
        "mp3", "m4a", "wav", "aac", "flac", "ogg",
        "mp4", "mov", "m4v",
    ]

    public static func learningFileMimeType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "pdf": return "application/pdf"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "flac": return "audio/flac"
        case "ogg": return "audio/ogg"
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m4v": return "video/x-m4v"
        default:
            if let ut = UTType(filenameExtension: fileURL.pathExtension), let mime = ut.preferredMIMEType {
                return mime
            }
            return "application/octet-stream"
        }
    }

    public func fetchLearningFiles(
        folderId: String? = nil,
        fileKind: String? = nil,
        query: String? = nil
    ) async throws -> PlatformLearningFilesResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "learning-files")
        var items: [URLQueryItem] = []
        if let folderId, !folderId.isEmpty { items.append(.init(name: "folderId", value: folderId)) }
        if let fileKind, !fileKind.isEmpty { items.append(.init(name: "kind", value: fileKind)) }
        if let query, !query.isEmpty { items.append(.init(name: "q", value: query)) }
        if !items.isEmpty { req.url = req.url?.appending(queryItems: items) }
        req.httpMethod = "GET"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformLearningFilesResponse.self, from: data)
    }

    public func createLearningFolder(name: String) async throws -> PlatformLearningFolder {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "learning-files/folders")
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["name": name])
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(LearningFolderEnvelope.self, from: data).folder
    }

    public func renameLearningFolder(folderId: String, name: String) async throws -> PlatformLearningFolder {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "learning-files/folders/\(folderId)")
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["name": name])
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(LearningFolderEnvelope.self, from: data).folder
    }

    public func deleteLearningFolder(folderId: String) async throws -> PlatformLearningFolderDeleteResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "learning-files/folders/\(folderId)")
        req.httpMethod = "DELETE"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformLearningFolderDeleteResponse.self, from: data)
    }

    public func uploadLearningFile(
        fileURL: URL,
        folderId: String? = nil,
        title: String? = nil
    ) async throws -> PlatformLearningFile {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        let ext = fileURL.pathExtension.lowercased()
        guard Self.supportedLearningFileExtensions.contains(ext) else {
            throw PlatformPairingError.rejected(
                code: "UNSUPPORTED_FILE_TYPE",
                message: "暂仅支持 PDF、图片（PNG/JPG/WebP/GIF）、音频和视频文件。"
            )
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            throw PlatformPairingError.rejected(code: "EMPTY_UPLOAD", message: "不能上传空文件。")
        }

        var req = binding.request(path: "learning-files/upload")
        req.httpMethod = "POST"
        req.setValue(Self.learningFileMimeType(for: fileURL), forHTTPHeaderField: "Content-Type")
        req.setValue(String(size), forHTTPHeaderField: "Content-Length")
        let encodedName = fileURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fileURL.lastPathComponent
        req.setValue(encodedName, forHTTPHeaderField: "X-Filename")
        if let folderId, !folderId.isEmpty {
            let encodedFolder = folderId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folderId
            req.setValue(encodedFolder, forHTTPHeaderField: "X-Folder-Id")
        }
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let encodedTitle = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
            req.setValue(encodedTitle, forHTTPHeaderField: "X-Title")
        }

        let (data, response) = try await performUploadFileRequest(req, fromFile: fileURL)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(LearningFileEnvelope.self, from: data).file
    }

    public func updateLearningFile(
        fileId: String,
        title: String? = nil,
        folderId: String? = nil,
        updateFolder: Bool = false
    ) async throws -> PlatformLearningFile {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var payload: [String: Any] = [:]
        if let title { payload["title"] = title }
        if updateFolder { payload["folderId"] = folderId ?? NSNull() }
        var req = binding.request(path: "learning-files/\(fileId)")
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(LearningFileEnvelope.self, from: data).file
    }

    public func deleteLearningFile(fileId: String) async throws -> PlatformLearningFileDeleteResponse {
        guard let binding = try deviceBinding() else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        var req = binding.request(path: "learning-files/\(fileId)")
        req.httpMethod = "DELETE"
        let (data, response) = try await performRawRequest(req)
        guard (200...299).contains(response.statusCode) else {
            let err = Self.decodeError(data)
            if err.needsNewPairing { try? invalidateBinding(binding) }
            throw err
        }
        return try JSONDecoder().decode(PlatformLearningFileDeleteResponse.self, from: data)
    }

    public func fetchLearningFilePDFCached(
        file: PlatformLearningFile,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> URL {
        guard let url = resolveReadingMediaURL(file.streamUrl) else {
            throw PlatformPairingError.invalidAddress
        }
        let fm = FileManager.default
        let cacheDir = XiaoyaAppEnvironment.cachesDirectory.appendingPathComponent("LearningFilePDFs", isDirectory: true)
        let safeId = Self.sanitizePDFCacheComponent(file.id)
        let cacheFile = cacheDir.appendingPathComponent("\(safeId)_\(file.updatedAt).pdf")
        if Self.isValidCachedPDF(at: cacheFile) {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: cacheFile.path)
            return cacheFile
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let (tempURL, response) = try await performDownloadRequest(req, onProgress: onProgress)
        defer { try? fm.removeItem(at: tempURL) }
        guard response.statusCode == 200, Self.isValidCachedPDF(at: tempURL) else {
            let errData = (try? Data(contentsOf: tempURL)).map { $0.prefix(8192) } ?? Data()
            throw Self.decodeError(Data(errData))
        }
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let existing = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
            let prefix = "\(safeId)_"
            for old in existing where old.lastPathComponent.hasPrefix(prefix) && old != cacheFile {
                try? fm.removeItem(at: old)
            }
        }
        try Self.placeCachedPDFAtomically(from: tempURL, to: cacheFile)
        Self.prunePDFCacheDirectory(cacheDir, maxFiles: 16, maxTotalBytes: 900 * 1024 * 1024)
        return cacheFile
    }
}
