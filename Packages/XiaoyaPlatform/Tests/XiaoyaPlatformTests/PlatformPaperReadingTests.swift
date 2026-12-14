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
}
