import Foundation
import Testing
@testable import XiaoyaPlatform

private final class StubPairingPersistenceForFiles: PlatformPairingPersistence, @unchecked Sendable {
    var data: Data?
    func load() throws -> Data? { data }
    func save(_ data: Data) throws { self.data = data }
    func clear() throws { self.data = nil }
}

@Suite("PlatformLearningFiles")
struct PlatformLearningFilesTests {
    @Test("Decodes learning files library payload cleanly")
    func decodesLibraryResponse() throws {
        let json = """
        {
          "folders": [
            {"id":"fld_1","name":"语文同步","sortOrder":10,"fileCount":2,"createdAt":100,"updatedAt":100}
          ],
          "files": [
            {
              "id":"lf_1","folderId":"fld_1","folderName":"语文同步","title":"三年级语文上册",
              "filename":"三年级语文上册.pdf","fileKind":"pdf","mimeType":"application/pdf",
              "byteSize":102400,"pageCount":128,
              "streamUrl":"/api/v1/device/learning-files/stream/tok1",
              "coverUrl":"/api/v1/device/learning-files/stream/tok2",
              "createdAt":101,"updatedAt":101
            }
          ],
          "totalFiles": 1,
          "uncategorizedCount": 0,
          "kindCounts": {"pdf":1,"image":0,"audio":0,"video":0}
        }
        """
        let decoded = try JSONDecoder().decode(PlatformLearningFilesResponse.self, from: Data(json.utf8))
        #expect(decoded.folders.count == 1)
        #expect(decoded.folders[0].name == "语文同步")
        #expect(decoded.files.count == 1)
        #expect(decoded.files[0].isPDF)
        #expect(decoded.files[0].pageCount == 128)
        #expect(decoded.files[0].coverUrl == "/api/v1/device/learning-files/stream/tok2")
    }

    @Test("Supports folder CRUD, file upload, rename/move, and delete via PlatformPairingClient")
    func clientEndToEndCalls() async throws {
        let store = StubPairingPersistenceForFiles()
        let client = PlatformPairingClient(persistence: store) { req in
            let url = req.url!
            let path = url.path
            let http = { (code: Int) in HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: ["Content-Type": "application/json"])! }

            if path == "/api/v1/device/login" && req.httpMethod == "POST" {
                let body = #"{"deviceId":"dev_1","deviceName":"TestMac","pairedAt":"2026-01-01T00:00:00Z"}"#
                return (Data(body.utf8), http(201))
            }
            if path == "/api/v1/device/learning-files/folders" && req.httpMethod == "POST" {
                let body = #"{"folder":{"id":"fld_abc","name":"英语听力","sortOrder":10,"fileCount":0,"createdAt":1,"updatedAt":1}}"#
                return (Data(body.utf8), http(201))
            }
            if path == "/api/v1/device/learning-files/upload" && req.httpMethod == "POST" {
                #expect(req.value(forHTTPHeaderField: "X-Folder-Id") == "fld_abc")
                #expect(req.value(forHTTPHeaderField: "Content-Type") == "image/png")
                let body = #"{"file":{"id":"lf_99","folderId":"fld_abc","folderName":"英语听力","title":"card","filename":"card.png","fileKind":"image","mimeType":"image/png","byteSize":8,"pageCount":null,"streamUrl":"/api/v1/device/learning-files/stream/a","coverUrl":"/api/v1/device/learning-files/stream/a","createdAt":2,"updatedAt":2}}"#
                return (Data(body.utf8), http(201))
            }
            if path == "/api/v1/device/learning-files/lf_99" && req.httpMethod == "PATCH" {
                let body = #"{"file":{"id":"lf_99","folderId":null,"folderName":"","title":"新名字","filename":"card.png","fileKind":"image","mimeType":"image/png","byteSize":8,"pageCount":null,"streamUrl":"/api/v1/device/learning-files/stream/a","coverUrl":"/api/v1/device/learning-files/stream/a","createdAt":2,"updatedAt":3}}"#
                return (Data(body.utf8), http(200))
            }
            if path == "/api/v1/device/learning-files/lf_99" && req.httpMethod == "DELETE" {
                return (Data(#"{"deletedFileId":"lf_99"}"#.utf8), http(200))
            }
            return (Data(#"{"error":{"code":"NOT_FOUND","message":"not found"}}"#.utf8), http(404))
        }

        _ = try await client.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "TestMac",
            launcherVersion: "1.0",
            allowsLocalHTTP: true
        )
        let folder = try await client.createLearningFolder(name: "英语听力")
        #expect(folder.id == "fld_abc")

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("card.png")
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let uploaded = try await client.uploadLearningFile(fileURL: tmp, folderId: folder.id)
        #expect(uploaded.id == "lf_99")
        #expect(uploaded.isImage)

        let moved = try await client.updateLearningFile(fileId: uploaded.id, title: "新名字", folderId: nil, updateFolder: true)
        #expect(moved.title == "新名字")
        #expect(moved.folderId == nil)

        let deleted = try await client.deleteLearningFile(fileId: uploaded.id)
        #expect(deleted.deletedFileId == "lf_99")
    }
}
