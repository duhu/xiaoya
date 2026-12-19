import Foundation
import Testing
@testable import XiaoyaPlatform

@Suite("PlatformEnglishStudy DTOs")
struct PlatformEnglishStudyTests {
    @Test("Decodes today snapshot and word metadata")
    func decodesTodaySnapshot() throws {
        let json = """
        {
          "day": "2026-12-19",
          "counts": { "new": 2, "learning": 1, "wrong": 1, "mastered": 3, "total": 7, "due": 4 },
          "dueWords": [
            {
              "id": "engw_1",
              "word": "elephant",
              "normalizedWord": "elephant",
              "sourceType": "custom",
              "sourceLabel": "PU5",
              "tagBook": "PU5",
              "tagUnit": "U1",
              "tagLesson": "L1",
              "phoneticUs": "/ˈel.ɪ.fənt/",
              "posList": [{ "pos": "n.", "zh": "大象" }],
              "zhSummary": "大象",
              "syllables": "el·e·phant",
              "pronunciationChunks": ["el", "e", "phant"],
              "phonics": [{ "part": "ph", "ipa": "/f/", "tip": "ph 发 /f/" }],
              "structureHint": "el + e + phant",
              "mnemonicHint": "大耳朵长鼻子爱喷水",
              "imageAssetPath": "ab/abcdef.svg",
              "imageUrl": "/api/v1/device/english/assets/ab/abcdef.svg",
              "exampleEn": "The elephant is big.",
              "exampleZh": "这头大象很大。",
              "enrichmentStatus": "ready",
              "status": "new",
              "dictationCount": 0,
              "correctCount": 0,
              "wrongCount": 0,
              "correctStreak": 0,
              "familiarSkimmed": false,
              "srsStage": 0,
              "nextReviewDay": "2026-12-19"
            }
          ],
          "todayPlans": [],
          "todayReviewPlans": [],
          "upcomingReviewPlans": [],
          "sessions": [],
          "settings": {
            "ebbinghausIntervals": [1, 2, 4, 7, 15, 30],
            "dailyReviewLimit": 20,
            "wrongResetPolicy": "reset_to_zero",
            "masteryRule": "streak_3",
            "defaultPromptMode": "zh",
            "ttsRate": 0.9,
            "ttsRepeats": 2,
            "lookupAutoAdd": true,
            "homeworkSyncEnabled": true
          }
        }
        """
        let snap = try JSONDecoder().decode(EnglishTodaySnapshot.self, from: Data(json.utf8))
        #expect(snap.counts.due == 4)
        #expect(snap.dueWords.first?.displayChunks == ["el", "e", "phant"])
        #expect(snap.dueWords.first?.primaryPos == "n.")
        #expect(snap.dueWords.first?.tagSummary == "PU5 / U1 / L1")
        #expect(snap.settings.masteryRule == "streak_3")
    }

    @Test("Decodes quick quiz session response")
    func decodesQuizSession() throws {
        let json = """
        {
          "session": {
            "id": "engs_1",
            "sessionDay": "2026-12-19",
            "kind": "quick_zh",
            "planId": null,
            "promptMode": "zh",
            "wordIds": ["engw_1"],
            "totalCount": 1,
            "correctCount": 0,
            "wrongCount": 0,
            "durationSec": 0,
            "status": "in_progress"
          },
          "words": [],
          "questions": [
            {
              "wordId": "engw_1",
              "word": "apple",
              "phoneticUs": "/ˈæp.əl/",
              "zhSummary": "苹果",
              "options": [
                { "wordId": "engw_1", "word": "apple", "pos": "n.", "zh": "苹果" },
                { "wordId": "fb_run", "word": "run", "pos": "v.", "zh": "跑" },
                { "wordId": "fb_school", "word": "school", "pos": "n.", "zh": "学校" }
              ]
            }
          ]
        }
        """
        let res = try JSONDecoder().decode(EnglishSessionCreateResponse.self, from: Data(json.utf8))
        #expect(res.session.kind == "quick_zh")
        #expect(res.questions?.first?.options.count == 3)
    }
}
