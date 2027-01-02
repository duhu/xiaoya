import Foundation
import Testing
@testable import XiaoyaPlatform

@Suite("PlatformEnglishStudy DTOs")
struct PlatformEnglishStudyTests {
    @Test("侧栏按添加顺序列出自选词书和错题本，忽略隐藏、删除与重复项")
    func sidebarShortcuts() throws {
        let books = try JSONDecoder().decode([EnglishWordbookSummary].self, from: Data(#"""
        [
          {"id":"a","code":"A","title":"第一册","level":"PRIMARY","description":"","wordCount":10,"isPinned":true},
          {"id":"b","code":"B","title":"自建书","level":"CUSTOM","description":"","wordCount":5},
          {"id":"c","code":"C","title":"隐藏","level":"PRIMARY","description":"","wordCount":4,"isHidden":true}
        ]
        """#.utf8))
        #expect(EnglishSidebarShortcut.resolve([], in: books).isEmpty)
        #expect(EnglishSidebarShortcut.choices(in: books).map(\.id) == ["mistakes", "BOOK:a", "BOOK:b"])
        let keys = ["BOOK:b", "mistakes", "BOOK:c", "BOOK:a", "BOOK:b", "BOOK:deleted"]
        #expect(EnglishSidebarShortcut.resolve(keys, in: books).map(\.title) == ["自建书", "错题本", "第一册"])
        #expect(EnglishSidebarShortcut.resolve(["BOOK:b"], in: books) == [.book(books[1])])
    }

    final class EnglishStore: PlatformPairingPersistence {
        func load() -> Data? {
            Data(#"{"paired":{"_0":"https://english.invalid","_1":{"deviceId":"device","deviceName":"Mac","pairedAt":"2026-12-01T00:00:00Z","studyScope":"scope"},"_2":"test-token"}}"#.utf8)
        }
        func save(_ data: Data) { Issue.record("Unexpected pairing update") }
    }

    @Test("错题本增改删使用已配对设备，移除只提交个人词 ID")
    func mistakeRequests() async throws {
        let client = PlatformPairingClient(persistence: EnglishStore()) { request in
            let url = try #require(request.url)
            #expect(url.path == "/api/v1/device/english/mistakes")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
            let fields = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            switch fields["action"] {
            case "add":
                #expect(fields == ["action":"add", "word":"rain", "zhSummary":"雨", "masteryLevel":"three_skills"])
            case "edit":
                #expect(fields == ["action":"edit", "wordId":"w1", "word":"rain", "zhSummary":"下雨"])
            case "remove":
                #expect(fields == ["action":"remove", "wordId":"w1"])
            default:
                Issue.record("Unexpected notebook change")
            }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(#"{"wordId":"w1"}"#.utf8), response)
        }
        let id = try await client.saveEnglishMistake(.add(word: "rain", meaning: "雨", level: "three_skills"))
        #expect(id == "w1")
        _ = try await client.saveEnglishMistake(.edit(id: id, word: "rain", meaning: "下雨"))
        _ = try await client.saveEnglishMistake(.remove(id: id))
    }

    @Test("侧栏读取使用设备身份，跨端保存只提交增删项")
    func sidebarRequests() async throws {
        let client = PlatformPairingClient(persistence: EnglishStore()) { request in
            let url = try #require(request.url)
            #expect(url.path == "/api/v1/device/english/settings")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
            var settings = EnglishSettings.defaultValue
            if request.httpMethod == "PUT" {
                let body = try #require(request.httpBody)
                let changes = try JSONDecoder().decode([String: [String]].self, from: body)
                #expect(changes == ["add": ["BOOK:b"], "remove": ["mistakes"]])
                settings.sidebarShortcuts = ["BOOK:a", "BOOK:b"]
            } else {
                #expect(request.httpMethod == "GET")
                #expect(request.httpBody == nil)
                settings.sidebarShortcuts = ["mistakes"]
            }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (try JSONEncoder().encode(["settings": settings]), response)
        }
        let initial = try await client.englishSidebarShortcuts()
        let saved = try await client.englishSidebarShortcuts(adding: ["BOOK:b"], removing: ["mistakes"])
        #expect(initial == ["mistakes"])
        #expect(saved == ["BOOK:a", "BOOK:b"])
    }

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
        #expect(snap.settings.sidebarShortcuts == nil)
        let updated = json.replacingOccurrences(of: #""homeworkSyncEnabled": true"#,
            with: #""homeworkSyncEnabled": true, "sidebarShortcuts": ["BOOK:a","mistakes"]"#)
        let refreshed = try JSONDecoder().decode(EnglishTodaySnapshot.self, from: Data(updated.utf8))
        #expect(refreshed.settings.sidebarShortcuts == ["BOOK:a", "mistakes"])
        #expect(snap.counts.due == 4)
        #expect(snap.dueWords.first?.displayChunks == ["el", "e", "phant"])
        #expect(snap.dueWords.first?.primaryPos == "n.")
        #expect(snap.dueWords.first?.tagSummary == "PU5 / U1 / L1")
        #expect(snap.settings.masteryRule == "streak_3")
        #expect(snap.dueWords.first?.phonics.first?.playableAudioUrl == nil)
    }

    @Test("Decodes optional phonics audioUrl and audioIpa safely")
    func decodesPhonicsAudioFields() throws {
        let json = """
        [
          {
            "part": "th",
            "ipa": "/θ/",
            "tip": "咬舌清辅音 /θ/",
            "audioUrl": "/api/v1/device/english/phonics/78/78322d27492aa2c9988f7c9baeda087c1008a3d040426fe1b571536a2e69187a.mp3",
            "audioIpa": "/θ/"
          },
          {
            "part": "qu",
            "ipa": "/kw/",
            "tip": "qu 组合常发 /kw/",
            "audioUrl": "https://example.com/evil.mp3",
            "audioIpa": "/k/"
          },
          {
            "part": "pl",
            "ipa": "/pl/",
            "tip": "pl 辅音连缀滑读"
          }
        ]
        """
        let tips = try JSONDecoder().decode([EnglishPhonicsTip].self, from: Data(json.utf8))
        #expect(tips.count == 3)
        #expect(tips[0].playableAudioUrl == "/api/v1/device/english/phonics/78/78322d27492aa2c9988f7c9baeda087c1008a3d040426fe1b571536a2e69187a.mp3")
        #expect(tips[0].audioIpa == "/θ/")
        #expect(tips[1].playableAudioUrl == nil)
        #expect(tips[2].audioUrl == nil)
        #expect(tips[2].playableAudioUrl == nil)
    }

    @Test("Decodes combo unitLessons, groups, and poolCount on plans")
    func decodesComboPlanScope() throws {
        let json = """
        {
          "id": "engrp_combo",
          "title": "组合默写",
          "scheduledDay": "2026-12-20",
          "mode": "dictation",
          "promptMode": "zh",
          "status": "pending",
          "matchedCount": 40,
          "poolCount": 55,
          "scope": {
            "includeMastered": true,
            "groups": [
              { "book": "PU5", "unitLessons": [{ "unit": "U1", "lesson": "L1" }, { "unit": "U2", "lesson": "L2" }] },
              { "onlyWrong": true }
            ]
          }
        }
        """
        let rp = try JSONDecoder().decode(EnglishReviewPlan.self, from: Data(json.utf8))
        #expect(rp.matchedCount == 40)
        #expect(rp.poolCount == 55)
        #expect(rp.scope?.groups?.count == 2)
        #expect(rp.scope?.groups?[0].unitLessons?.count == 2)
        #expect(rp.scope?.groups?[0].unitLessons?[1].unit == "U2")
        #expect(rp.scope?.groups?[0].unitLessons?[1].lesson == "L2")
        #expect(rp.scope?.groups?[1].onlyWrong == true)
    }

    @Test("Decodes session submit reward receipt cleanly")
    func decodesSessionRewardReceipt() throws {
        let json = """
        {
          "session": {
            "id": "engs_1",
            "kind": "train_spell_chunks",
            "sessionDay": "2026-12-20",
            "promptMode": "zh",
            "totalCount": 5,
            "correctCount": 5,
            "wrongCount": 0,
            "durationSec": 62,
            "status": "completed",
            "wordIds": ["w1", "w2", "w3", "w4", "w5"]
          },
          "newlyMastered": 0,
          "alreadyCompleted": false,
          "reward": {
            "qualified": true,
            "duplicate": false,
            "cappedToday": false,
            "stars": 2,
            "energy": 3,
            "minutes": 1,
            "fixedWrongCount": 0,
            "cardUpdates": [
              { "cardId": "007", "name": "虹音鹦鹉", "subject": "英语", "points": 2, "goal": 3, "issued": 0 },
              { "cardId": "010", "name": "破晓麒麟", "subject": "坚持", "points": 0, "goal": 7, "issued": 1 }
            ]
          }
        }
        """
        let res = try JSONDecoder().decode(EnglishSessionSubmitResponse.self, from: Data(json.utf8))
        #expect(res.reward?.stars == 2)
        #expect(res.reward?.energy == 3)
        #expect(res.reward?.cardUpdates.count == 2)
        #expect(res.reward?.cardUpdates.last?.issued == 1)
        #expect(res.reward?.hasVisibleReward == true)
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

    @Test("synthesizeEnglishSpeech sends voiceProfile english_us, style, format, speed and parses voiceId")
    func synthesizeEnglishSpeechPayloadAndHeaders() async throws {
        final class InMemoryPairingStore: PlatformPairingPersistence, @unchecked Sendable {
            private let lock = NSLock()
            private var data: Data?
            func load() -> Data? { lock.withLock { data } }
            func save(_ data: Data) { lock.withLock { self.data = data } }
        }

        actor RequestCapture {
            var last: URLRequest?
            func record(_ req: URLRequest) { last = req }
            func get() -> URLRequest? { last }
        }

        let capture = RequestCapture()
        let fakeWav = Data("RIFF\u{00}\u{00}\u{00}\u{00}WAVE".utf8)
        let client = PlatformPairingClient(persistence: InMemoryPairingStore()) { request in
            let url = try #require(request.url)
            if url.path.hasSuffix("/api/v1/device/login") {
                let response = try #require(HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil))
                let body = #"{"deviceId":"dev_eng","deviceName":"英语桌面","pairedAt":"2026-12-19T00:00:00Z"}"#
                return (Data(body.utf8), response)
            }
            await capture.record(request)
            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "audio/wav",
                    "X-Xiaoya-TTS-Speed": "0.85",
                    "X-Xiaoya-Voice-Id": "english_us:qwen3-tts-flash:Cherry:abcd1234",
                    "X-Xiaoya-TTS-Failover": "1",
                ]
            ))
            return (fakeWav, response)
        }

        _ = try await client.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "test-password",
            deviceName: "英语桌面",
            launcherVersion: "1.0"
        )

        let tts = try await client.synthesizeEnglishSpeech(text: "elephant", speed: 0.85)
        let req = try #require(await capture.get())
        #expect(req.httpMethod == "POST")
        #expect(req.url?.path == "/api/v1/device/models/speech/tts")
        let body = try #require(req.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["text"] as? String == "elephant")
        #expect(json["voiceProfile"] as? String == "english_us")
        #expect(json["style"] as? String == "clear")
        #expect(json["format"] as? String == "wav")
        #expect(json["speed"] as? Double == 0.85)
        #expect(tts.audioData == fakeWav)
        #expect(tts.playbackSpeed == 0.85)
        #expect(tts.voiceId == "english_us:qwen3-tts-flash:Cherry:abcd1234")
        #expect(tts.isFailover == true)
    }

    @Test("Decodes wordbook entries with overlaid personal learning status")
    func decodesWordbookEntriesWithProgress() throws {
        let json = """
        {
          "total": 1,
          "limit": 80,
          "offset": 0,
          "entries": [
            {
              "id": "engwbe_1",
              "wordId": "engw_9",
              "bookId": "engwb_pu5",
              "bookCode": "PU5",
              "unitTag": "U1",
              "lessonTag": "L1",
              "sortOrder": 1,
              "word": "blouse",
              "normalizedWord": "blouse",
              "phoneticUs": "/blaʊs/",
              "posList": [{ "pos": "n.", "zh": "女式衬衫" }],
              "zhSummary": "女式衬衫",
              "syllables": "blouse",
              "pronunciationChunks": ["blouse"],
              "phonics": [],
              "structureHint": "",
              "mnemonicHint": "",
              "imageAssetPath": "",
              "imageUrl": "",
              "exampleEn": "A white cotton blouse.",
              "exampleZh": "白色纯棉女式衬衫。",
              "inPersonal": true,
              "status": "wrong",
              "dictationCount": 3,
              "correctCount": 1,
              "wrongCount": 2,
              "correctStreak": 0,
              "familiarSkimmed": false,
              "nextReviewDay": "2026-12-20"
            }
          ]
        }
        """
        let page = try JSONDecoder().decode(EnglishWordbookEntriesResponse.self, from: Data(json.utf8))
        #expect(page.total == 1)
        let word = try #require(page.entries.first?.asWordItem)
        #expect(word.id == "engw_9")
        #expect(word.selectionID == "engwbe_1")
        #expect(word.status == "wrong")
        #expect(word.wrongCount == 2)
        #expect(word.tagSummary == "PU5 / U1 / L1")
    }

    @Test("Decodes English photo word extraction candidates response")
    func decodesPhotoWordExtractResponse() throws {
        let json = """
        {
          "candidates": [
            {
              "word": "astronaut",
              "normalizedWord": "astronaut",
              "zh": "宇航员",
              "pos": "n.",
              "phoneticUs": "/ˈæstrənɔːt/",
              "masteryLevel": "four_skills",
              "confidence": 0.96,
              "alreadyInMyWords": true,
              "existingBooks": ["PU5"]
            },
            {
              "word": "planetarium",
              "zh": "天文馆",
              "masteryLevel": "three_skills"
            }
          ],
          "pageCount": 1,
          "modelName": "Vision",
          "durationMs": 820
        }
        """
        let decoded = try JSONDecoder().decode(EnglishWordExtractResponse.self, from: Data(json.utf8))
        #expect(decoded.pageCount == 1)
        #expect(decoded.candidates.count == 2)
        #expect(decoded.candidates[0].word == "astronaut")
        #expect(decoded.candidates[0].alreadyInMyWords == true)
        #expect(decoded.candidates[0].existingBooks == ["PU5"])
        #expect(decoded.candidates[1].normalizedWord == "planetarium")
        #expect(decoded.candidates[1].masteryLevel == "three_skills")
        #expect(decoded.candidates[1].alreadyInMyWords == false)
    }

    @Test("Decodes unified English calendar wordSchedule, slots, and past actual recap")
    func decodesUnifiedEnglishCalendarAndWordSchedule() throws {
        let json = """
        {
          "today": "2026-12-28",
          "startDay": "2026-12-27",
          "endDay": "2026-12-28",
          "daysCount": 2,
          "overview": {
            "totalWords": 2,
            "fourSkillsWords": 1,
            "threeSkillsWords": 1,
            "wrongCurveWords": 1,
            "missedSlots": [
              {
                "id": "engsl_old",
                "batchId": "engb_1",
                "title": "PU5 · U1 新学计划（第 1 批）",
                "scheduledDay": "2026-12-25",
                "wordCount": 2,
                "fourSkillsCount": 1,
                "threeSkillsCount": 1,
                "wordIds": ["engw_1", "engw_2"]
              }
            ],
            "batches": [],
            "reviewIntervals": [1, 2, 4, 7, 15, 30],
            "wrongIntervals": [1, 2, 4, 7, 15, 30, 60],
            "wrongRepeatTarget": 7,
            "dailyReviewLimit": 20,
            "dailyWrongLimit": 15
          },
          "days": [
            {
              "day": "2026-12-27",
              "weekday": 7,
              "isPast": true,
              "isToday": false,
              "isFuture": false,
              "slots": [
                {
                  "id": "engsl_old",
                  "batchId": "engb_1",
                  "title": "PU5 · U1 新学计划（第 1 批）",
                  "scheduledDay": "2026-12-27",
                  "taskKind": "mixed",
                  "status": "pending",
                  "isMissed": true,
                  "wordCount": 2,
                  "fourSkillsCount": 1,
                  "threeSkillsCount": 1,
                  "wordIds": ["engw_1", "engw_2"]
                }
              ],
              "reviewPlans": [],
              "actual": {
                "sessionCount": 1,
                "totalCount": 2,
                "correctCount": 1,
                "wrongCount": 1,
                "accuracy": 50.0,
                "trainingSessionCount": 2,
                "trainingTotalCount": 20,
                "trainingCorrectCount": 19,
                "trainingWrongCount": 1,
                "unitLabels": ["PU5 · U1"],
                "slotTitles": [],
                "sessions": [
                  {
                    "sessionId": "engs_1",
                    "time": "11:37",
                    "kind": "dictation_once",
                    "kindLabel": "纸上默写 · 自由选词（念中文）",
                    "isFormal": true,
                    "slotTitles": [],
                    "unitLabels": ["PU5 · U1"],
                    "totalCount": 2,
                    "correctCount": 1,
                    "wrongCount": 1,
                    "accuracy": 50.0
                  }
                ],
                "items": [
                  {
                    "wordId": "engw_1",
                    "word": "silk",
                    "zhSummary": "丝绸",
                    "masteryLevel": "four_skills",
                    "isWrong": false,
                    "unitLabel": "PU5 · U1",
                    "newStatus": "learning",
                    "nextReviewDay": "2026-12-28",
                    "kind": "dictation_once"
                  }
                ]
              },
              "counts": {
                "total": 2,
                "fourSkills": 0,
                "threeSkills": 0,
                "pinned": 0,
                "newLearn": 0,
                "review": 0,
                "wrong": 0,
                "deferredWrong": 0,
                "deferredReview": 0,
                "missedSlots": 1,
                "trainingSessions": 2
              },
              "fourSkillsItems": [],
              "threeSkillsItems": [],
              "deferredWrong": [],
              "deferredReview": []
            },
            {
              "day": "2026-12-28",
              "weekday": 1,
              "isPast": false,
              "isToday": true,
              "isFuture": false,
              "isSkipped": true,
              "slots": [],
              "reviewPlans": [],
              "actual": null,
              "counts": {
                "total": 0,
                "fourSkills": 0,
                "threeSkills": 0,
                "pinned": 0,
                "newLearn": 0,
                "review": 0,
                "wrong": 0,
                "deferredWrong": 0,
                "deferredReview": 0,
                "missedSlots": 0,
                "trainingSessions": 0
              },
              "fourSkillsItems": [],
              "threeSkillsItems": [],
              "deferredWrong": [],
              "deferredReview": []
            }
          ],
          "wordSchedule": {
            "engw_1": {
              "plannedDay": "2026-12-28",
              "bucket": "review",
              "reason": "复习 · 艾宾浩斯 第 1/6 轮",
              "slotId": null,
              "slotTitle": null,
              "isOverdue": false,
              "masteryLevel": "four_skills"
            }
          }
        }
        """
        let cal = try JSONDecoder().decode(EnglishCalendarResponse.self, from: Data(json.utf8))
        #expect(cal.wordSchedule?["engw_1"]?.plannedDay == "2026-12-28")
        #expect(cal.wordSchedule?["engw_1"]?.bucket == "review")
        let d27 = try #require(cal.days.first)
        #expect(d27.actual?.sessionCount == 1)
        #expect(d27.actual?.trainingSessionCount == 2)
        #expect(d27.actual?.items?.first?.word == "silk")
        #expect(d27.slots?.first?.isMissed == true)
        #expect(d27.counts.missedSlots == 1)
        #expect(d27.isSkipped == nil)
        #expect(d27.isSkippedDay == false)
        let d28 = try #require(cal.days.last)
        #expect(d28.isSkipped == true)
        #expect(d28.isSkippedDay == true)
        #expect(cal.overview.missedSlots.first?.wordIds == ["engw_1", "engw_2"])
    }

    @Test("Decodes synced wordbook custom counts and customOnly query parameter")
    func decodesWordbookCustomCountsAndQuery() async throws {
        let booksJson = """
        {
          "categories": [
            { "id": "cambridge", "name": "剑桥与考级", "sortOrder": 10, "isBuiltin": true },
            { "id": "custom", "name": "家庭自建", "sortOrder": 40, "isBuiltin": true }
          ],
          "wordbooks": [
            {
              "id": "wb_pu5",
              "code": "PU5",
              "title": "Power Up 5",
              "level": "PRIMARY",
              "tier": "primary",
              "categoryId": "cambridge",
              "categoryName": "剑桥与考级",
              "isPinned": true,
              "isHidden": false,
              "sortOrder": 10,
              "coverColor": "#256C55",
              "masteredCount": 30,
              "description": "",
              "wordCount": 59,
              "builtinWordCount": 25,
              "customAddedCount": 34,
              "isPublic": true,
              "units": [
                { "unitTag": "U1", "label": "In style", "count": 59, "builtinCount": 25, "customCount": 34 }
              ]
            }
          ]
        }
        """
        let decodedBooks = try JSONDecoder().decode(EnglishWordbooksResponse.self, from: Data(booksJson.utf8))
        #expect(decodedBooks.categories?.count == 2)
        let pu5 = try #require(decodedBooks.wordbooks.first)
        #expect(pu5.wordCount == 59)
        #expect(pu5.builtinWordCount == 25)
        #expect(pu5.customAddedCount == 34)
        #expect(pu5.effectiveIsPinned == true)
        #expect(pu5.effectiveIsHidden == false)
        #expect(pu5.effectiveCategoryName == "剑桥与考级")
        #expect(pu5.effectiveMasteredCount == 30)
        #expect(pu5.units?.first?.count == 59)
        #expect(pu5.units?.first?.customCount == 34)

        let entriesJson = """
        {
          "total": 34,
          "customCount": 34,
          "limit": 80,
          "offset": 0,
          "entries": []
        }
        """
        let decodedEntries = try JSONDecoder().decode(EnglishWordbookEntriesResponse.self, from: Data(entriesJson.utf8))
        #expect(decodedEntries.total == 34)
        #expect(decodedEntries.customCount == 34)
    }

    @Test("Decodes Phase 2 studyActivities, first-learn response, and english_study homework actionKind")
    func decodesStudyActivitiesAndEnglishHomeworkActionKind() throws {
        let json = """
        {
          "studyDay": "2026-12-28",
          "mode": "full_4step",
          "wordCount": 12,
          "fourSkillsCount": 8,
          "threeSkillsCount": 4,
          "wordIds": ["w1", "w2"],
          "studyActivities": [
            {
              "stepKey": "listen_to_en",
              "mode": "listen_to_en",
              "sessionKind": "train_listen_to_en",
              "title": "听音选词",
              "subtitle": "新学 12 词 · 三会+四会",
              "status": "pending",
              "totalCount": 12,
              "completedCount": 0,
              "remainingCount": 12,
              "newCount": 12,
              "reviewCount": 0,
              "wrongCount": 0,
              "fourSkillsCount": 8,
              "threeSkillsCount": 4,
              "wordIds": ["w1", "w2"],
              "remainingWordIds": ["w1", "w2"],
              "previewWords": ["silk", "cotton"]
            }
          ],
          "studySummary": {
            "totalSteps": 4,
            "completedSteps": 0,
            "pendingSteps": 4,
            "allCompleted": false
          },
          "reviewPreview": [
            {
              "day": "2026-12-29",
              "weekday": 2,
              "reviewCount": 12,
              "wrongCount": 0,
              "totalCount": 12,
              "modes": [{ "mode": "en_to_zh", "label": "英译中", "count": 12 }]
            }
          ],
          "homeworkTask": {
            "id": "english-plan-2026-12-28",
            "subject": "英语",
            "title": "英语学习 · 新学12词（0/4项）",
            "assignedDate": "2026-12-28",
            "estimatedMinutes": 15,
            "status": "pending",
            "revision": 1,
            "actionKind": "english_study"
          }
        }
        """
        let decoded = try JSONDecoder().decode(EnglishFirstLearnResponse.self, from: Data(json.utf8))
        #expect(decoded.wordCount == 12)
        #expect(decoded.studyActivities.first?.sessionKind == "train_listen_to_en")
        #expect(decoded.reviewPreview.first?.modes.first?.label == "英译中")
        #expect(decoded.homeworkTask?.actionKind == .englishStudy)
        #expect(PlatformHomeworkTask.inferredActionKind(for: "english-plan-2026-12-28") == .englishStudy)
        #expect(EnglishSettings.defaultValue.masteryRule == "ebbinghaus_7")
    }
}
