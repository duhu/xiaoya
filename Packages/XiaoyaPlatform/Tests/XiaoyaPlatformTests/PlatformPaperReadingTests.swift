import Foundation
import XCTest
@testable import XiaoyaPlatform

final class PlatformPaperReadingTests: XCTestCase {
    func testDecodesUnifiedLibraryResponseWithFacetsAndFourTypes() throws {
        let json = """
        {
          "books": [
            {
              "id": "bk_willows",
              "title": "柳林风声（第1册）",
              "author": "肯尼斯·格雷厄姆",
              "gradeTerm": "三年级上",
              "description": "纸书伴读样本",
              "resourceType": "book",
              "readingMode": "paper_guided",
              "allowFullPreview": true,
              "subject": "语文",
              "folder": "三年级精读",
              "editionLabel": "天地出版社 2023年5月版",
              "chapterCount": 0,
              "itemCount": 2,
              "lessonCount": 2,
              "originalPDF": {
                "filename": "willows.pdf",
                "pageCount": 42,
                "byteSize": 102400,
                "revision": "0123456789abcdef0123456789abcdef",
                "previewAllowed": true
              },
              "mediaSummary": { "lessonCount": 2, "imageCount": 0, "audioCount": 1, "videoCount": 2 },
              "updatedAt": 1765680000
            },
            {
              "id": "bk_pdf_1",
              "title": "语文三年级上册",
              "resourceType": "pdf",
              "readingMode": "chapter",
              "allowFullPreview": false,
              "subject": "语文",
              "folder": "同步课本"
            }
          ],
          "facets": {
            "subjects": ["语文"],
            "folders": ["三年级精读", "同步课本"]
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PlatformLearningLibraryResponse.self, from: json)
        XCTAssertEqual(decoded.books.count, 2)
        XCTAssertTrue(decoded.books[0].isPaperGuided)
        XCTAssertFalse(decoded.books[1].allowFullPreview)
        XCTAssertEqual(decoded.facets.subjects, ["语文"])
        XCTAssertEqual(decoded.facets.folders, ["三年级精读", "同步课本"])
    }

    func testDecodesPaperTodayAndPendingReviewSnapshot() throws {
        let json = """
        {
          "day": "2026-12-14",
          "scheduled": true,
          "schedules": [
            {
              "id": "rps_001",
              "bookId": "bk_willows",
              "bookTitle": "柳林风声（第1册）",
              "lessonItemId": "lesson-1",
              "lessonNo": 1,
              "lessonTitle": "鼹鼠和河鼠的相遇",
              "scheduledDay": "2026-12-14",
              "targetPartIds": ["p3"],
              "targetPageRange": "11–12 页",
              "estimatedMinutes": 20,
              "status": "pending",
              "taskId": "reading-plan-paper-rps_001",
              "completedAt": null,
              "activeBookmark": { "page": 12, "note": "停在转折处", "logId": "log_prev", "createdAt": 1765680000 },
              "coveredPages": [6, 7, 11],
              "coveredRangeText": "6–7、11 页"
            }
          ],
          "pendingReviewLogs": [
            {
              "id": "log_001",
              "bookId": "bk_willows",
              "bookTitle": "柳林风声（第1册）",
              "lessonItemId": "lesson-1",
              "scheduleId": "rps_001",
              "logDay": "2026-12-14",
              "mode": "guided",
              "pages": [11, 12],
              "pageRangeText": "11–12 页",
              "repeatPageCount": 1,
              "usedAudio": false,
              "usedVideo": true,
              "durationSeconds": 360,
              "bookmarkPage": null,
              "bookmarkNote": "",
              "pdfRevision": "0123456789abcdef0123456789abcdef",
              "snapshot": {
                "questions": [
                  {
                    "id": "q5",
                    "pageStart": 12,
                    "pageEnd": 12,
                    "predictUntilPage": 12,
                    "type": "single_choice",
                    "prompt": "第 12 页你会怎么猜？",
                    "options": ["A", "B", "C"]
                  }
                ],
                "words": [
                  { "id": "w1", "pageStart": 12, "pageEnd": 12, "text": "心血来潮", "pinyin": "xīn xuè lái cháo", "kind": "idiom", "meaning": "突然起念", "inWordBank": false }
                ],
                "annotationHint": "找找画哭脸的地方"
              },
              "reviewStatus": "pending_review",
              "answers": [],
              "totalQuestions": 1,
              "correctCount": 0,
              "addedWords": [],
              "completedSchedule": false,
              "reviewedAt": null,
              "createdAt": 1765680100,
              "updatedAt": 1765680100
            }
          ],
          "upcoming": []
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PlatformPaperTodayResponse.self, from: json)
        XCTAssertTrue(decoded.scheduled)
        XCTAssertEqual(decoded.schedules.first?.taskId, "reading-plan-paper-rps_001")
        XCTAssertEqual(decoded.schedules.first?.activeBookmark?.page, 12)
        XCTAssertEqual(decoded.pendingReviewLogs.count, 1)
        XCTAssertTrue(decoded.pendingReviewLogs[0].isPendingReview)
        XCTAssertTrue(decoded.pendingReviewLogs[0].snapshot.questions[0].isPrediction)
        XCTAssertNil(decoded.pendingReviewLogs[0].snapshot.questions[0].correctIndex)
    }

    func testEncodesCreateLogAndReviewSubmitPayloads() throws {
        let createReq = PlatformPaperLogCreateRequest(
            logId: "plog-test-01",
            day: "2026-12-14",
            bookId: "bk_willows",
            lessonItemId: "lesson-1",
            scheduleId: "rps_001",
            pages: [11, 12],
            mode: "guided",
            usedAudio: false,
            usedVideo: true,
            durationSeconds: 300,
            bookmarkPage: nil,
            bookmarkNote: nil,
            clearBookmark: false
        )
        let encodedCreate = try JSONEncoder().encode(createReq)
        let dict = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedCreate) as? [String: Any])
        XCTAssertEqual(dict["logId"] as? String, "plog-test-01")
        XCTAssertEqual(dict["pages"] as? [Int], [11, 12])

        let reviewReq = PlatformPaperReviewSubmitRequest(
            submitId: "psub-test-01",
            answers: [PlatformPaperAnswerInput(questionId: "q5", selectedIndex: 2)],
            addedWords: ["心血来潮"],
            completeSchedule: true
        )
        let encodedReview = try JSONEncoder().encode(reviewReq)
        let reviewDict = try XCTUnwrap(JSONSerialization.jsonObject(with: encodedReview) as? [String: Any])
        XCTAssertEqual(reviewDict["submitId"] as? String, "psub-test-01")
        XCTAssertEqual(reviewDict["completeSchedule"] as? Bool, true)
    }

    func testLiveEndToEndAgainstRunningPlatformIfConfigured() async throws {
        guard let origin = ProcessInfo.processInfo.environment["XIAOYA_LIVE_E2E_URL"],
              let password = ProcessInfo.processInfo.environment["XIAOYA_LIVE_E2E_PASSWORD"],
              !origin.isEmpty else {
            return
        }
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("xiaoya-live-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.connectionProxyDictionary = [:]
        let session = URLSession(configuration: cfg)
        let client = PlatformPairingClient(
            persistence: DeviceCredentialFile(directory: tempDir),
            studyCacheDirectory: tempDir
        ) { req in
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw PlatformPairingError.invalidResponse
            }
            return (data, http)
        }
        _ = try await client.login(
            address: origin,
            username: "parent",
            password: password,
            deviceName: "Live E2E Mac",
            launcherVersion: "1.1.0",
            allowsLocalHTTP: true
        )

        // 1. Unified library with 4 types & facets
        let lib = try await client.fetchLearningResources()
        XCTAssertGreaterThanOrEqual(lib.books.count, 4)
        XCTAssertFalse(lib.facets.subjects.isEmpty)
        let willows: PlatformLearningResourceItem = try XCTUnwrap(lib.books.first(where: { $0.isPaperGuided }))

        // 2. Resource detail for all 4 types (book, pdf, image_set, media)
        for item in lib.books {
            let detail = try await client.fetchLearningResourceDetail(bookId: item.id)
            XCTAssertEqual(detail.resource.id, item.id)
        }

        // 3. Full PDF preview page fetch
        let pdfBytes = try await client.fetchBookPreviewPDFPage(bookId: willows.id, pdfPage: 12)
        XCTAssertTrue(pdfBytes.starts(with: "%PDF-".utf8))

        // 4. Today paper schedule
        let today = try await client.fetchPaperReadingToday()
        XCTAssertTrue(today.scheduled)
        let sched: PlatformPaperScheduleItem = try XCTUnwrap(today.schedules.first)
        XCTAssertTrue(sched.taskId.hasPrefix("reading-plan-paper-"))

        // 5. Step 1 create paper reading log (pages 11-12 -> picks prediction q5)
        let logRes = try await client.createPaperReadingLog(
            PlatformPaperLogCreateRequest(
                logId: "plog-live-e2e-01",
                day: today.day,
                bookId: willows.id,
                lessonItemId: sched.lessonItemId,
                scheduleId: sched.id,
                pages: [11, 12],
                mode: "guided",
                usedVideo: true,
                durationSeconds: 180
            )
        )
        XCTAssertFalse(logRes.idempotent)
        XCTAssertTrue(logRes.log.isPendingReview)
        let qs = logRes.log.snapshot.questions
        XCTAssertFalse(qs.isEmpty)
        let answers = qs.map { PlatformPaperAnswerInput(questionId: $0.id, selectedIndex: 0) }
        let addedWords = Array(logRes.log.snapshot.words.prefix(1)).map { $0.text }

        // 6. Step 2 submit review & verify homework completion + reward
        let revRes = try await client.submitPaperReadingReview(
            logId: logRes.log.id,
            request: PlatformPaperReviewSubmitRequest(
                submitId: "psub-live-e2e-01",
                answers: answers,
                addedWords: addedWords,
                completeSchedule: true
            )
        )
        XCTAssertTrue(revRes.log.isReviewed)
        XCTAssertTrue(revRes.homeworkCompleted)
        XCTAssertEqual(revRes.growthReward.energy, 4)
        XCTAssertEqual(revRes.growthReward.stars, 1)

        // 7. Question-scoped PDF lookback on reviewed log
        if let qWithPage = revRes.log.snapshot.questions.first(where: { !($0.sourcePages ?? []).isEmpty }),
           let firstSp = qWithPage.sourcePages?.first,
           let rev = revRes.log.pdfRevision {
            let qPdf = try await client.fetchPaperLogQuestionPDFPage(
                logId: revRes.log.id,
                questionId: qWithPage.id,
                revision: rev,
                pdfPage: firstSp.pdf
            )
            XCTAssertTrue(qPdf.starts(with: "%PDF-".utf8))
        }
    }

    func testPDFCacheComponentSanitizationRejectsTraversalAndCapsLength() {
        XCTAssertEqual(PlatformPairingClient.sanitizePDFCacheComponent("../bk_willows/../../etc"), "bk_willowsetc")
        XCTAssertEqual(PlatformPairingClient.sanitizePDFCacheComponent("///...   "), "unknown")
        let longInput = String(repeating: "a", count: 100)
        XCTAssertEqual(PlatformPairingClient.sanitizePDFCacheComponent(longInput).count, 64)
        XCTAssertEqual(PlatformPairingClient.sanitizePDFCacheComponent("bk_willows-01"), "bk_willows-01")
    }

    func testPDFCacheValidationAndAtomicPlacement() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("xiaoya-pdf-cache-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let invalidFile = root.appendingPathComponent("not-a-pdf.pdf")
        try Data("<html>404</html>".utf8).write(to: invalidFile)
        XCTAssertFalse(PlatformPairingClient.isValidCachedPDF(at: invalidFile))

        let shortFile = root.appendingPathComponent("short.pdf")
        try Data("%PDF-1".utf8).write(to: shortFile)
        XCTAssertFalse(PlatformPairingClient.isValidCachedPDF(at: shortFile))

        let temp1 = root.appendingPathComponent("download-1.tmp")
        let pdfBytes1 = Data("%PDF-1.7\n%first-payload-content".utf8)
        try pdfBytes1.write(to: temp1)
        XCTAssertTrue(PlatformPairingClient.isValidCachedPDF(at: temp1))

        let cacheDir = root.appendingPathComponent("ReadingPDFs", isDirectory: true)
        let dest = cacheDir.appendingPathComponent("bk_willows_rev1.pdf")
        try PlatformPairingClient.placeCachedPDFAtomically(from: temp1, to: dest)
        XCTAssertEqual(try Data(contentsOf: dest), pdfBytes1)
        XCTAssertFalse(fm.fileExists(atPath: temp1.path))

        // Overwrite existing cached file atomically (simulating concurrent / repeat write).
        let temp2 = root.appendingPathComponent("download-2.tmp")
        let pdfBytes2 = Data("%PDF-1.7\n%second-payload-content-updated".utf8)
        try pdfBytes2.write(to: temp2)
        try PlatformPairingClient.placeCachedPDFAtomically(from: temp2, to: dest)
        XCTAssertEqual(try Data(contentsOf: dest), pdfBytes2)
        XCTAssertFalse(fm.fileExists(atPath: temp2.path))

        // Ensure no leftover staging files remain.
        let leftover = try fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil)
        XCTAssertEqual(leftover.map(\.lastPathComponent), ["bk_willows_rev1.pdf"])
    }

    func testPDFCacheLRUPruningRespectsMaxFilesAndMaxBytes() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("xiaoya-pdf-lru-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let now = Date()
        let payload = Data("%PDF-1.7\n".utf8) + Data(repeating: 0x41, count: 90) // ~99 bytes each
        for idx in 1...4 {
            let file = dir.appendingPathComponent("book_\(idx).pdf")
            try payload.write(to: file)
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(Double(idx) * 10)], ofItemAtPath: file.path)
        }

        // Max 2 files -> keeps newest 2 (book_4, book_3)
        PlatformPairingClient.prunePDFCacheDirectory(dir, maxFiles: 2, maxTotalBytes: 10_000)
        let remainingAfterCount = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .map(\.lastPathComponent)
            .sorted()
        XCTAssertEqual(remainingAfterCount, ["book_3.pdf", "book_4.pdf"])

        // Max 150 bytes -> keeps only newest 1 (book_4)
        PlatformPairingClient.prunePDFCacheDirectory(dir, maxFiles: 10, maxTotalBytes: 150)
        let remainingAfterBytes = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .map(\.lastPathComponent)
            .sorted()
        XCTAssertEqual(remainingAfterBytes, ["book_4.pdf"])
    }

    func testDownloadProgressDelegateThrottlesBurstUpdatesAndDeliversCompletion() {
        final class Recorder: @unchecked Sendable {
            private let lock = NSLock()
            var events: [(Int64, Int64)] = []
            func append(_ written: Int64, _ expected: Int64) {
                lock.lock()
                events.append((written, expected))
                lock.unlock()
            }
        }
        let recorder = Recorder()
        let delegate = PlatformDownloadProgressDelegate(minInterval: 0.05) { written, expected in
            recorder.append(written, expected)
        }

        // Initial chunk emits immediately at t=10.00
        delegate.reportProgress(totalBytesWritten: 100, totalBytesExpectedToWrite: 1000, now: 10.00)
        // Burst within 50ms window is throttled
        delegate.reportProgress(totalBytesWritten: 200, totalBytesExpectedToWrite: 1000, now: 10.01)
        delegate.reportProgress(totalBytesWritten: 300, totalBytesExpectedToWrite: 1000, now: 10.02)
        delegate.reportProgress(totalBytesWritten: 400, totalBytesExpectedToWrite: 1000, now: 10.04)
        // After >= 50ms, emits again
        delegate.reportProgress(totalBytesWritten: 600, totalBytesExpectedToWrite: 1000, now: 10.06)
        // Completion always emits immediately even within 50ms
        delegate.reportProgress(totalBytesWritten: 1000, totalBytesExpectedToWrite: 1000, now: 10.07)

        XCTAssertEqual(recorder.events.count, 3)
        XCTAssertEqual(recorder.events[0].0, 100)
        XCTAssertEqual(recorder.events[1].0, 600)
        XCTAssertEqual(recorder.events[2].0, 1000)
    }
}
