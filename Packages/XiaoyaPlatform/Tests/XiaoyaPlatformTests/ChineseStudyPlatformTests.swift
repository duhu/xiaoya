import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

private final class InMemoryPairingPersistence: PlatformPairingPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    func load() throws -> Data? {
        lock.withLock { data }
    }

    func save(_ data: Data) throws {
        lock.withLock { self.data = data }
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func modify<R>(_ body: (inout Value) -> R) -> R {
        lock.withLock { body(&value) }
    }

    var current: Value {
        lock.withLock { value }
    }
}

@Suite("Chinese Study GRDB Offline Cache & PlatformPairingClient Sync")
struct ChineseStudyPlatformTests {
    private let today = StudyDay(year: 2026, month: 12, day: 9)

    @Test("11-question photo replay scores 5/11 and keeps all six original mistakes on retry and tomorrow")
    func offlineDictationSheet11() throws {
        // Frozen output from the simulated pencil sheet. Decode the same wire data as the app,
        // with no camera, live credentials, network access or wall clock dependency.
        struct Sheet: Decodable {
            let targetWords: [String]
            let exercises: [DictationExercise]
            let response: ChineseStudyDictationAIGradeResponse
        }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/dictation-sheet-11.json")
        let sheet = try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: file))
        let result = sheet.response
        var marks = try result.validatedMarks(targetWords: sheet.targetWords, exercises: sheet.exercises)
        let missing = try #require(result.items.first { $0.recognizedText == "未写" })
        #expect(marks[missing.text] == nil)
        // The user confirms the blank on the physical sheet before submitting.
        marks[missing.text] = false
        let expected = [true, true, false, true, false, false, false, false, true, true, false]
        let keys = sheet.targetWords + sheet.exercises.map(\.text)
        #expect(keys.count == 11)
        #expect(keys.compactMap { marks[$0] } == expected)
        #expect(result.totalCount == 11 && result.correctCount == 5 && result.wrongCount == 6)
        #expect(result.items.map(\.recognizedText) == [
            "阵雨", "湿润", "轰向", "fá", "sóng", "li", "未写", "jiǎ jià", "shào shǎo",
            "xì 联系；jì 系鞋带", "yīng 反应；yìng 应该"
        ])
        #expect(throws: PlatformPairingError.self) {
            try result.validatedMarks(targetWords: sheet.targetWords, exercises: Array(sheet.exercises.dropLast()))
        }

        let byKey = Dictionary(uniqueKeysWithValues: sheet.exercises.map { ($0.text, $0) })
        let attempts = keys.map { DictationAttemptInput(text: $0, isWrong: marks[$0] == false, exercise: byKey[$0]) }
        let outcome = EbbinghausScheduler.applyDictationResults(
            words: [], attempts: attempts, today: today, sessionId: "sheet-11"
        )
        #expect(outcome.sessionItems.count == 11)
        #expect(outcome.updatedWords.count == 6)
        #expect(outcome.updatedWords.allSatisfy { $0.nextReviewDay == today.addingDays(1) })
        let immediate = DictationWorkout.replay(outcome.sessionItems, wrongOnly: true)
        let early = EbbinghausScheduler.buildWorkout(lessons: [], words: outcome.updatedWords, today: today)
        #expect(early.count == 0)
        let due = EbbinghausScheduler.buildWorkout(lessons: [], words: outcome.updatedWords, today: today.addingDays(1))
        for workout in [immediate, due] {
            #expect(workout.count == 6)
            #expect(workout.words.map(\.text) == ["轰响"])
            #expect(Set(workout.pinyin.map(\.id)) == ["诵|背诵", "例|照例", "荒|荒野"])
            let sentence = try #require(workout.polyphones.first { $0.mode == .sentence })
            #expect(sentence.item.char == "假")
            #expect(sentence.item.sentence == "放假了，我开心地跳起来，可不是假装的。")
            #expect(sentence.item.answers == ["jià", "jiǎ"])
            let grouping = try #require(workout.polyphones.first { $0.mode == .charAndWords })
            #expect(grouping.item.char == "应")
            #expect(grouping.item.readings.map(\.pinyin) == ["yìng", "yīng"])
        }
    }

    @Test("Photo request, cached mixed workout and offline submission preserve the same question")
    func dictationExerciseWireFormat() throws {
        let item = LessonPinyinItem(char: "假", word: "放假", pinyin: "jià")
        let exercise = DictationExercise.pinyin(item: item)
        let request = DictationPhotoRequest(imageBase64: "AA==", targetWords: [], exercises: [exercise])
        let encoded = try JSONEncoder().encode(request)
        let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let exercises = try #require(json["exercises"] as? [[String: [String: [String: String]]]])
        #expect(exercises.first?["pinyin"]?["item"]?["pinyin"] == "jià")
        let attempt = DictationAttemptInput(text: exercise.text, isWrong: true, exercise: exercise)
        let result = EbbinghausScheduler.applyDictationResults(words: [], attempts: [attempt], today: today, sessionId: "mix")
        let store = GRDBChineseStudyStore(database: try XiaoyaDatabase.openInMemory())
        var snapshot = ChineseStudyLocalSnapshot(day: today)
        snapshot.exerciseReviews = result.updatedWords
        snapshot.todaySession = .init(sessionId: "mix", day: today, submitted: true, items: result.sessionItems)
        try store.saveSnapshot(snapshot, ownerKey: "owner")
        #expect(try store.loadSnapshot(ownerKey: "owner") == snapshot)
        let payload = ChineseStudyDictationSessionPayload(sessionId: "mix", day: today, lessonIds: [], attempts: [attempt])
        let data = try JSONEncoder().encode(payload)
        try store.enqueue(.init(eventId: "mixed", kind: .submitDictationSession, payload: data), ownerKey: "owner")
        let saved = try #require(store.pendingOutbox(ownerKey: "owner").first)
        #expect(try JSONDecoder().decode(ChineseStudyDictationSessionPayload.self, from: saved.payload) == payload)
        let legacy = try JSONDecoder().decode(DictationAttemptInput.self, from: Data(#"{"text":"放假","isWrong":true}"#.utf8))
        #expect(legacy.exercise == nil)

        // Verify aiGrading with crossedOut/rechecked/model/photoIds metadata round-trips in dictation session payload
        let aiGradeJSON = Data(#"{"items":[{"text":"施肥","isWrong":false,"recognizedText":"施肥","errorType":"correct","reason":"","crossedOut":"飞","rechecked":true}],"totalCount":1,"wrongCount":0,"correctCount":1,"overallComment":"全部答对","modelName":"阿里百炼","modelId":"qwen4-35b-a3b","photoIds":["spc_0123456789abcdef0123"]}"#.utf8)
        let decodedGrade = try JSONDecoder().decode(ChineseStudyDictationAIGradeResponse.self, from: aiGradeJSON)
        #expect(decodedGrade.modelId == "qwen4-35b-a3b")
        #expect(decodedGrade.photoIds == ["spc_0123456789abcdef0123"])
        #expect(decodedGrade.items.first?.crossedOut == "飞")
        #expect(decodedGrade.items.first?.rechecked == true)
        let payloadWithAI = ChineseStudyDictationSessionPayload(
            sessionId: "sess-ai",
            day: today,
            lessonIds: [],
            attempts: [DictationAttemptInput(text: "施肥", isWrong: false)],
            photoIds: decodedGrade.photoIds,
            aiGrading: decodedGrade
        )
        let encodedWithAI = try JSONEncoder().encode(payloadWithAI)
        let decodedWithAI = try JSONDecoder().decode(ChineseStudyDictationSessionPayload.self, from: encodedWithAI)
        #expect(decodedWithAI.photoIds == ["spc_0123456789abcdef0123"])
        #expect(decodedWithAI.aiGrading?.modelName == "阿里百炼")
        #expect(decodedWithAI.aiGrading?.items.first?.crossedOut == "飞")
        #expect(decodedWithAI.aiGrading?.items.first?.rechecked == true)
    }

    @Test("Server day includes overdue lessons and typed reviews, and empty differs from missing")
    func assignedWorkout() throws {
        let old = DictationLesson(id: "overdue", lessonNo: 1, title: "第一课", scheduledDay: today.addingDays(-1))
        let next = DictationLesson(id: "next", lessonNo: 18, title: "下一课", scheduledDay: today)
        var snapshot = ChineseStudyLocalSnapshot(day: today, lessons: [old, next])
        #expect(snapshot.plannedWorkout == nil)
        #expect(snapshot.scheduledWordLessons == [next])
        snapshot.dictationPrompts = []
        #expect(snapshot.plannedWorkout?.count == 0 && snapshot.scheduledWordLessons.isEmpty)
        snapshot.dictationPrompts = [
            TodayDictationPrompt(text: "蓝天", lessonId: old.id, isPinned: true, isLessonAssignment: true),
            TodayDictationPrompt(text: "白云", lessonId: next.id, isPinned: true)
        ]
        #expect(snapshot.scheduledWordLessons == [old])
        let py = LessonPinyinItem(char: "草", word: "小草", pinyin: "cǎo")
        let exercise = DictationExercise.pinyin(item: py)
        snapshot.dictationPrompts = [
            TodayDictationPrompt(text: "蓝天", lessonId: old.id),
            TodayDictationPrompt(text: exercise.text, lessonId: next.id, isReview: true, exercise: exercise)
        ]
        let store = GRDBChineseStudyStore(database: try XiaoyaDatabase.openInMemory())
        try store.saveSnapshot(snapshot, ownerKey: "A")
        let cached = try #require(try store.loadSnapshot(ownerKey: "A"))
        #expect(cached.scheduledWordLessons == [old])
        #expect(cached.plannedWorkout?.words.map(\.text) == ["蓝天"])
        #expect(cached.plannedWorkout?.pinyin == [py])
        #expect(cached.plannedWorkout?.totalReviewCount == 1)
    }

    @Test("GRDBChineseStudyStore persists snapshots and FIFO outbox inside shared XiaoyaDatabase")
    func grdbSnapshotAndOutboxPersistence() throws {
        let db = try XiaoyaDatabase.openInMemory()
        let store = GRDBChineseStudyStore(database: db)

        let snapshot = ChineseStudyLocalSnapshot(
            day: today,
            words: [
                DictationWord(id: "w1", text: "暴风雨", pinyin: "bào fēng yǔ", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: today, wrongCount: 2)
            ]
        )
        try store.saveSnapshot(snapshot, ownerKey: "local")
        let loaded = try store.loadSnapshot(ownerKey: "local")
        #expect(loaded == snapshot)

        let payload1 = try JSONEncoder().encode(ChineseStudyYesterdayFixPayload(recordId: "hc1", day: today))
        let payload2 = try JSONEncoder().encode(
            ChineseStudyDictationSessionPayload(
                sessionId: "sess-1",
                day: today,
                lessonIds: ["l11"],
                attempts: [ChineseStudyDictationAttemptPayload(text: "暴风雨", isWrong: false)]
            )
        )
        try store.enqueue(ChineseStudyOutboxItem(eventId: "e1", kind: .completeYesterdayFix, payload: payload1), ownerKey: "local")
        try store.enqueue(ChineseStudyOutboxItem(eventId: "e2", kind: .submitDictationSession, payload: payload2), ownerKey: "local")

        let pending = try store.pendingOutbox(ownerKey: "local")
        #expect(pending.map(\.eventId) == ["e1", "e2"])

        try store.acknowledge(eventIds: ["e1"], ownerKey: "local")
        let remaining = try store.pendingOutbox(ownerKey: "local")
        #expect(remaining.map(\.eventId) == ["e2"])
    }

    @Test("PlatformPairingClient drains Chinese study outbox with Idempotency-Key and tolerates 404 undeployed backend")
    func platformOutboxSyncAndGraceful404() async throws {
        let db = try XiaoyaDatabase.openInMemory()
        let persistence = InMemoryPairingPersistence()
        let statusBox = LockedBox<Int>(404)
        let receivedPaths = LockedBox<[String]>([])
        let receivedKeys = LockedBox<[String]>([])

        let client = PlatformPairingClient(
            persistence: persistence,
            studyDatabase: db,
            request: { req in
                let path = req.url?.path ?? ""
                if path.hasSuffix("/api/v1/device/login") {
                    let body = """
                    {"deviceId":"dev-1","deviceName":"Mac","pairedAt":"2026-12-09T00:00:00Z","studyScope":"fam-1"}
                    """.data(using: .utf8)!
                    let resp = HTTPURLResponse(url: req.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!
                    return (body, resp)
                }
                receivedPaths.modify { $0.append(path) }
                if let key = req.value(forHTTPHeaderField: "Idempotency-Key") {
                    receivedKeys.modify { $0.append(key) }
                }
                let code = statusBox.current
                let body = code == 404
                    ? #"{"error":{"code":"NOT_FOUND","message":"Not deployed"}}"#.data(using: .utf8)!
                    : #"{"ok":true}"#.data(using: .utf8)!
                let resp = HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                return (body, resp)
            }
        )

        _ = try await client.login(
            address: "http://127.0.0.1:8087",
            username: "parent",
            password: "secret",
            deviceName: "Mac",
            launcherVersion: "1.0.3"
        )
        let scope = PlatformGrowthScope(
            serviceURL: URL(string: "http://127.0.0.1:8087")!,
            deviceId: "dev-1",
            studyScope: "fam-1"
        )

        // 1. Undeployed backend (404) returns nil on fetch and preserves queued outbox items
        let fetched404 = try await client.fetchChineseStudyToday(day: today, scope: scope)
        #expect(fetched404 == nil)

        let fixPayload = try JSONEncoder().encode(ChineseStudyYesterdayFixPayload(recordId: "hc-0", day: today))
        try await client.enqueueChineseStudyAction(
            ChineseStudyOutboxItem(eventId: "evt-fix-1", kind: .completeYesterdayFix, payload: fixPayload)
        )

        let syncedWhile404 = await client.syncPendingChineseStudy()
        #expect(syncedWhile404 == false)
        let stillPending = try GRDBChineseStudyStore(database: db).pendingOutbox(ownerKey: scope.ownerKey)
        #expect(stillPending.count == 1)

        // 2. Once backend returns 200, outbox drains and acknowledges with Idempotency-Key
        statusBox.modify { $0 = 200 }
        let syncedNow = await client.syncPendingChineseStudy()
        #expect(syncedNow == true)
        #expect(receivedPaths.current.last?.hasSuffix("/api/v1/device/chinese-study/yesterday-fix/complete") == true)
        #expect(receivedKeys.current.last == "evt-fix-1")
        let afterDrain = try GRDBChineseStudyStore(database: db).pendingOutbox(ownerKey: scope.ownerKey)
        #expect(afterDrain.isEmpty)

        let session = ChineseStudyDictationSessionPayload(sessionId: "saved", day: today, lessonIds: [],
            attempts: [.init(text: "蓝天", isWrong: false)])
        try client.persistChineseDictation(session, ownerKey: scope.ownerKey)
        let store = GRDBChineseStudyStore(database: db)
        #expect(try store.deliveryState(eventId: "dict-saved", ownerKey: scope.ownerKey) == .pending)
        statusBox.modify { $0 = 413 }
        let failed = try await client.flushChineseDictation(sessionId: "saved", scope: scope)
        guard case .rejected(let reason) = failed.state else {
            Issue.record("Rejected payload lost")
            return
        }
        #expect(reason.contains("413"))
        let restored = try GRDBChineseStudyStore(database: db).firstRejected(ownerKey: scope.ownerKey)
        #expect(restored?.eventId == "dict-saved")
        #expect(restored?.reason == reason)
        #expect(try store.firstRejected(ownerKey: "other-child") == nil)
        #expect(try store.pendingOutbox(ownerKey: scope.ownerKey).isEmpty)
        statusBox.modify { $0 = 200 }
        let delivered = try await client.flushChineseDictation(sessionId: "saved", scope: scope, retry: true)
        #expect(delivered.state == .confirmed)
        #expect(try store.firstRejected(ownerKey: scope.ownerKey) == nil)
        #expect(receivedKeys.current.suffix(2) == ["dict-saved", "dict-saved"])
    }

    @Test("Offline addWords outbox persists across fetch and defensive DTOs tolerate missing optional fields")
    func offlineAddWordsOutboxAndDefensiveDTODecoding() throws {
        // 1. Defensive decoding for sparse / null-heavy Growth v4 & AI grading payloads
        let sparseGiftJSON = #"{"id":"g1","title":"冰淇淋"}"#.data(using: .utf8)!
        let gift = try JSONDecoder().decode(PlatformGrowthGiftDTO.self, from: sparseGiftJSON)
        #expect(gift.id == "g1")
        #expect(gift.costType == "tickets")
        #expect(gift.isActive == true)

        let sparseRedemptionJSON = #"{"id":"r1","giftId":"g1","giftTitle":"冰淇淋","parentNote":null}"#.data(using: .utf8)!
        let redemption = try JSONDecoder().decode(PlatformGrowthGiftRedemptionDTO.self, from: sparseRedemptionJSON)
        #expect(redemption.status == "pending")
        #expect(redemption.parentNote == "")

        let sparseAIGradeJSON = #"{"items":[{"text":"蝴蝶","isWrong":false,"pageIndex":0},{"text":"蝴蝶","isWrong":true,"pageIndex":1}]}"#.data(using: .utf8)!
        let grade = try JSONDecoder().decode(ChineseStudyDictationAIGradeResponse.self, from: sparseAIGradeJSON)
        #expect(grade.items.count == 2)
        // Duplicate words from VLM receive distinct Identifiable UUIDs so SwiftUI ForEach never collides
        #expect(grade.items[0].id != grade.items[1].id)
        #expect(grade.items[0].pageIndex == 0)
        #expect(grade.items[1].pageIndex == 1)
        #expect(grade.wrongCount == 1)

        // 2. Offline .addWords outbox item round-trips cleanly through GRDBChineseStudyStore
        let db = try XiaoyaDatabase.openInMemory()
        let store = GRDBChineseStudyStore(database: db)
        let payload = try JSONEncoder().encode(
            ChineseStudyAddWordsPayload(words: ["和平", "温和"], day: StudyDay(year: 2026, month: 12, day: 10))
        )
        try store.enqueue(ChineseStudyOutboxItem(eventId: "add-1", kind: .addWords, payload: payload), ownerKey: "owner-1")
        let pending = try store.pendingOutbox(ownerKey: "owner-1")
        #expect(pending.count == 1)
        #expect(pending[0].kind == .addWords)
    }

    @Test("Recitation item resolves classical poetry pinyin and decodes strict AI grading payload")
    func recitationPinyinFallbackAndAIGradeDecoding() throws {
        let legacyJSON = """
        {
          "id": "rc_1",
          "title": "鹿柴",
          "author": "[唐] 王维",
          "category": "poem",
          "bodyLines": ["空山不见人，"],
          "annotations": [
            {"term": "但", "meaning": "只，只是。", "isTextbook": true},
            {"term": "闻", "meaning": "听到。"}
          ]
        }
        """.data(using: .utf8)!
        let poem = try JSONDecoder().decode(ChineseRecitationItem.self, from: legacyJSON)
        #expect(poem.resolvedTitlePinyin == "lù zhài")
        #expect(poem.hasTextbookAnnotations == true)

        let gradeJSON = """
        {
          "items": [
            {"id": "title", "section": "title", "label": "标题", "expected": "鹿柴", "recognizedText": "鹿柴", "isWrong": false},
            {"id": "ann_0", "section": "annotation", "index": 0, "term": "但", "expected": "只，只是。", "recognizedText": "纸是", "isWrong": true, "errorType": "typo_in_meaning", "reason": "意思对，但“只”写成了“纸”"}
          ],
          "overallComment": "再检查一下注释错别字"
        }
        """.data(using: .utf8)!
        let graded = try JSONDecoder().decode(ChineseRecitationAIGradeResponse.self, from: gradeJSON)
        #expect(graded.totalCount == 2)
        #expect(graded.wrongCount == 1)
        #expect(graded.correctCount == 1)
        #expect(graded.items[1].errorType == "typo_in_meaning")
    }

    @Test("TodaySessionState and calendar actual/wordSchedule DTOs decode forward and backward compatibly")
    func todaySessionAndCalendarDTODecoding() throws {
        // Legacy cached snapshot without lessonIds / lessonLabels
        let legacySessionJSON = """
        {"sessionId":"sess-1","day":"2026-12-27","submitted":true,"items":[]}
        """.data(using: .utf8)!
        let legacySess = try JSONDecoder().decode(ChineseStudyTodaySessionState.self, from: legacySessionJSON)
        #expect(legacySess.lessonIds.isEmpty)
        #expect(legacySess.lessonLabels.isEmpty)

        // New snapshot with lessonIds / lessonLabels
        let richSessionJSON = """
        {"sessionId":"sess-2","day":"2026-12-27","submitted":true,"lessonIds":["ls_d06","ls_d08"],"lessonLabels":["语文园地三","第12课"],"items":[]}
        """.data(using: .utf8)!
        let richSess = try JSONDecoder().decode(ChineseStudyTodaySessionState.self, from: richSessionJSON)
        #expect(richSess.lessonIds == ["ls_d06", "ls_d08"])
        #expect(richSess.lessonLabels == ["语文园地三", "第12课"])

        // Enriched actual summary + wordSchedule decoding
        let actualJSON = """
        {
          "sessionCount": 1,
          "totalCount": 10,
          "correctCount": 8,
          "wrongCount": 2,
          "accuracy": 80.0,
          "lessons": [{"id":"ls_d08","lessonNo":8,"textbookLessonNo":12,"displayLabel":"第12课","title":"总也倒不了的老屋"}],
          "sessions": [{"sessionId":"sess-2","time":"20:56","kind":"combined","track":"calendar","trackLabel":"日常计划","lessonIds":["ls_d08"],"lessonLabels":["第12课"],"totalCount":10,"correctCount":8,"wrongCount":2,"accuracy":80.0}],
          "items": [{"text":"准备","isWrong":false,"prevStage":0,"nextStage":3,"nextReviewDay":null,"isExercise":false,"lessonLabel":"第12课"}]
        }
        """.data(using: .utf8)!
        let actual = try JSONDecoder().decode(PlatformDictationCalendarActualSummary.self, from: actualJSON)
        #expect(actual.lessons?.first?.resolvedLabel == "第12课")
        #expect(actual.sessions?.first?.trackLabel == "日常计划")
        #expect(actual.items.first?.lessonLabel == "第12课")

        let schedJSON = """
        {"plannedDay":"2026-12-25","bucket":"missed_lesson","reason":"漏课未默 · 第11课","lessonId":"ls_d07","lessonLabel":"第11课","isOverdue":true}
        """.data(using: .utf8)!
        let sched = try JSONDecoder().decode(PlatformDictationCalendarWordSchedule.self, from: schedJSON)
        #expect(sched.bucket == "missed_lesson")
        #expect(sched.isOverdue == true)
        #expect(sched.lessonLabel == "第11课")

        // v3 isSkipped field decodes true and remains optional for older servers
        let daySkippedJSON = """
        {
          "day":"2026-12-28","weekday":1,"isPast":false,"isToday":true,"isFuture":false,
          "isSkipped":true,"isWeeklyRolloverDay":false,"isProjected":false,
          "lessons":[],"actual":null,
          "counts":{"total":0,"pinned":0,"lesson":0,"errorReview":0,"weeklyRollover":0,"lookupIntake":0,"deferredErrors":0,"deferredLookups":0},
          "buckets":{"pinned":[],"lesson":[],"errorReview":[],"weeklyRollover":[],"lookupIntake":[]},
          "deferredErrors":[],"deferredLookups":[]
        }
        """.data(using: .utf8)!
        let skippedDay = try JSONDecoder().decode(PlatformDictationCalendarDay.self, from: daySkippedJSON)
        #expect(skippedDay.isSkipped == true)
        #expect(skippedDay.isSkippedDay == true)

        let dayLegacyJSON = """
        {
          "day":"2026-12-29","weekday":2,"isPast":false,"isToday":false,"isFuture":true,
          "isWeeklyRolloverDay":false,"isProjected":true,
          "lessons":[],"actual":null,
          "counts":{"total":0,"pinned":0,"lesson":0,"errorReview":0,"weeklyRollover":0,"lookupIntake":0,"deferredErrors":0,"deferredLookups":0},
          "buckets":{"pinned":[],"lesson":[],"errorReview":[],"weeklyRollover":[],"lookupIntake":[]},
          "deferredErrors":[],"deferredLookups":[]
        }
        """.data(using: .utf8)!
        let legacyDay = try JSONDecoder().decode(PlatformDictationCalendarDay.self, from: dayLegacyJSON)
        #expect(legacyDay.isSkipped == nil)
        #expect(legacyDay.isSkippedDay == false)
    }

    @Test("Decodes captured live v44 wire payloads when XIAOYA_P3_WIRE_DIR is set")
    func decodesLiveV44WirePayloadsIfProvided() throws {
        guard let rawDir = ProcessInfo.processInfo.environment["XIAOYA_P3_WIRE_DIR"], !rawDir.isEmpty else {
            return
        }
        let dir = URL(fileURLWithPath: rawDir)
        let decoder = JSONDecoder()
        func load(_ name: String) throws -> Data {
            try Data(contentsOf: dir.appendingPathComponent(name))
        }

        let zhCal = try decoder.decode(PlatformDictationCalendarResponse.self, from: try load("zh_calendar_normal.json"))
        #expect(zhCal.poolOverview.missedLessons.isEmpty)
        let d28 = try #require(zhCal.days.first { $0.day == "2026-12-28" })
        #expect(d28.lessons.map(\.id) == ["ls_g3s1_d07"])
        #expect(d28.isSkippedDay == false)
        let d27 = try #require(zhCal.days.first { $0.day == "2026-12-27" })
        #expect((d27.actual?.lessons?.count ?? 0) >= 3)

        let zhCalSk = try decoder.decode(PlatformDictationCalendarResponse.self, from: try load("zh_calendar_skipped.json"))
        let d28Sk = try #require(zhCalSk.days.first { $0.day == "2026-12-28" })
        #expect(d28Sk.isSkippedDay == true)
        #expect(d28Sk.counts.total == 0)

        let zhToday = try decoder.decode(PlatformChineseStudyTodayResponse.self, from: try load("zh_today_snapshot.json"))
        #expect(zhToday.snapshot.day.rawValue == "2026-12-28")
        #expect(zhToday.snapshot.words.count > 500)

        let enCal = try decoder.decode(EnglishCalendarResponse.self, from: try load("en_calendar_v44.json"))
        #expect(enCal.days.first?.counts.fourSkills == 24)
        #expect(enCal.days.first?.counts.threeSkills == 5)

        let enToday = try decoder.decode(EnglishTodaySnapshot.self, from: try load("en_today_v44.json"))
        #expect(enToday.day == "2026-12-28")
    }
}
