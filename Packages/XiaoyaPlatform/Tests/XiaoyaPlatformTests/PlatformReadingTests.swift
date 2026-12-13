import Foundation
import XCTest
@testable import XiaoyaPlatform

final class PlatformReadingTests: XCTestCase {
    func testDecodeReadingTodayScheduledPayload() throws {
        let json = """
        {
          "day": "2026-12-15",
          "scheduled": true,
          "scheduleId": "rs_abc123",
          "status": "pending",
          "book": {
            "id": "book_xiyouji_shaonian",
            "title": "西游记（少儿彩绘版）",
            "author": "吴承恩 著",
            "gradeTerm": "三年级上"
          },
          "chapter": {
            "id": "ch_001",
            "chapterNo": 1,
            "title": "第一回 石猴出世",
            "pageRange": "P1–P14",
            "estimatedMinutes": 15,
            "summary": "花果山仙石裂开蹦出石猴。",
            "excerpt": "那座山正当顶上，有一块仙石。",
            "audio": {
              "available": true,
              "url": "/api/v1/device/reading/media/tok123.sig456",
              "mime": "audio/mpeg",
              "byteSize": 8421000,
              "filename": "01_石猴出世.mp3"
            },
            "video": {
              "available": false,
              "url": null,
              "mime": null,
              "byteSize": null,
              "filename": null
            },
            "words": [
              {
                "text": "顽皮",
                "pinyin": "wán pí",
                "kind": "vocab",
                "meaning": "爱玩爱闹，不听劝导。",
                "example": "小石猴十分顽皮。",
                "inWordBank": false
              }
            ],
            "questions": [
              {
                "index": 0,
                "type": "single_choice",
                "prompt": "石猴为什么会被尊称为美猴王？",
                "options": ["跑得最快", "找到水帘洞"],
                "correctIndex": 1,
                "explanation": "勇敢跳进瀑布找到水帘洞。",
                "excerpt": "钻进去寻个源头出来。"
              }
            ]
          },
          "session": null,
          "upcoming": [
            {
              "scheduleId": "rs_abc124",
              "scheduledDay": "2026-12-16",
              "bookTitle": "西游记（少儿彩绘版）",
              "chapterNo": 2,
              "chapterTitle": "第二回 拜师学艺",
              "pageRange": "P15–P28"
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(PlatformReadingTodayResponse.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.scheduled)
        XCTAssertEqual(decoded.scheduleId, "rs_abc123")
        XCTAssertEqual(decoded.book?.title, "西游记（少儿彩绘版）")
        XCTAssertEqual(decoded.chapter?.pageRange, "P1–P14")
        XCTAssertEqual(decoded.chapter?.audio.available, true)
        XCTAssertEqual(decoded.chapter?.video.available, false)
        XCTAssertEqual(decoded.chapter?.words.count, 1)
        XCTAssertEqual(decoded.chapter?.questions.count, 1)
        XCTAssertEqual(decoded.upcoming.count, 1)
    }

    func testDecodeReadingTodayUnscheduledAndCompletedPayloads() throws {
        let unscheduledJSON = """
        {
          "day": "2026-12-15",
          "scheduled": false,
          "scheduleId": null,
          "status": null,
          "book": null,
          "chapter": null,
          "session": null,
          "upcoming": []
        }
        """
        let unscheduled = try JSONDecoder().decode(PlatformReadingTodayResponse.self, from: Data(unscheduledJSON.utf8))
        XCTAssertFalse(unscheduled.scheduled)
        XCTAssertNil(unscheduled.chapter)

        let sessionRespJSON = """
        {
          "session": {
            "id": "rsess_001",
            "sessionDay": "2026-12-15",
            "totalQuestions": 2,
            "correctCount": 2,
            "durationSeconds": 780,
            "usedAudio": true,
            "usedVideo": false,
            "createdAt": 1765770000
          },
          "idempotent": false,
          "growthReward": {
            "qualified": true,
            "duplicate": false,
            "energy": 4,
            "stars": 1
          },
          "homeworkCompleted": true,
          "bonusGranted": {
            "allDoneStars": 2,
            "earlyStars": 1,
            "totalBonusStars": 3,
            "deadlineTime": "20:00"
          }
        }
        """
        let sessionResp = try JSONDecoder().decode(PlatformReadingSessionResponse.self, from: Data(sessionRespJSON.utf8))
        XCTAssertEqual(sessionResp.growthReward.energy, 4)
        XCTAssertEqual(sessionResp.growthReward.stars, 1)
        XCTAssertTrue(sessionResp.homeworkCompleted)
        XCTAssertEqual(sessionResp.bonusGranted?.totalBonusStars, 3)

        let addWordJSON = """
        { "word": { "id": "w_1" }, "alreadyExists": false }
        """
        let addWord = try JSONDecoder().decode(PlatformReadingAddWordResponse.self, from: Data(addWordJSON.utf8))
        XCTAssertFalse(addWord.alreadyExists)
    }

    func testHomeworkActionKindChineseReadingWireAndFallback() throws {
        let explicitJSON = """
        {
          "id": "reading-plan-2026-12-15",
          "subject": "语文",
          "title": "阅读：《西游记》第一回 石猴出世（P1–P14）",
          "assignedDate": "2026-12-15",
          "estimatedMinutes": 15,
          "status": "pending",
          "revision": 1,
          "actionKind": "chinese_reading"
        }
        """
        let task1 = try JSONDecoder().decode(PlatformHomeworkTask.self, from: Data(explicitJSON.utf8))
        XCTAssertEqual(task1.actionKind, .chineseReading)

        let fallbackJSON = """
        {
          "id": "reading-plan-2026-12-16",
          "subject": "语文",
          "title": "阅读：《西游记》第二回 拜师学艺",
          "assignedDate": "2026-12-16",
          "estimatedMinutes": 15,
          "status": "pending",
          "revision": 1
        }
        """
        let task2 = try JSONDecoder().decode(PlatformHomeworkTask.self, from: Data(fallbackJSON.utf8))
        XCTAssertEqual(task2.actionKind, .chineseReading)
    }
}
