import Foundation
import Testing
import XiaoyaCore
@testable import XiaoyaPlatform

@Suite("English practice session contracts")
struct EnglishPracticeTests {
    private static let session = #"""
    {"id":"s1","sessionDay":"2026-12-30","kind":"train_en_to_zh","promptMode":"zh",
     "wordIds":["personal"],"totalCount":1,"correctCount":0,"wrongCount":0,"durationSec":0,"status":"in_progress"}
    """#
    private static let word = #"""
    {"id":"personal","word":"velvet","normalizedWord":"velvet","sourceType":"wordbook","sourceLabel":"A",
     "tagBook":"A","tagUnit":"1","tagLesson":"","phoneticUs":"","posList":[],"zhSummary":"天鹅绒",
     "syllables":"","pronunciationChunks":[],"phonics":[],"structureHint":"","mnemonicHint":"",
     "imageAssetPath":"","imageUrl":"","exampleEn":"","exampleZh":"","enrichmentStatus":"ready","status":"new",
     "dictationCount":0,"correctCount":0,"wrongCount":0,"correctStreak":0,"familiarSkimmed":false,
     "srsStage":0,"nextReviewDay":""}
    """#

    @Test("错题本只列仍需巩固的词，排除常规复习和已掌握词")
    func mistakeEligibility() throws {
        func entry(_ status: String, _ track: String) throws -> EnglishWordItem {
            let json = Self.word.replacingOccurrences(of: #""status":"new""#,
                 with: #""status":"\#(status)","curveTrack":"\#(track)""#)
            return try JSONDecoder().decode(EnglishWordItem.self, from: Data(json.utf8))
        }
        #expect(try entry("wrong", "none").needsMistakeReview)
        #expect(try entry("learning", "wrong").needsMistakeReview)
        #expect(try !entry("learning", "review").needsMistakeReview)
        #expect(try !entry("mastered", "wrong").needsMistakeReview)
        #expect(try !entry("new", "none").needsMistakeReview)
    }

    @Test("建场以本场个人词 ID 和顺序为准，混合卡片不允许错绑")
    func resolvesBookCard() throws {
        let session = Self.session.replacingOccurrences(of: #"["personal"]"#, with: #"["personal","p2"]"#)
            .replacingOccurrences(of: #""totalCount":1"#, with: #""totalCount":2"#)
        let other = Self.word.replacingOccurrences(of: "velvet", with: "silk").replacingOccurrences(of: "personal", with: "p2")
        let body = #"{"session":\#(session),"words":[\#(other),\#(Self.word)],"wordIdMap":{"entry":"personal"}}"#
        let round = try JSONDecoder().decode(EnglishSessionCreateResponse.self, from: Data(body.utf8))
        let cards = [EnglishTrainingWordCard(id: "entry", word: "velvet"), EnglishTrainingWordCard(id: "p2", word: "silk")]
        let verified = try round.verifiedWords(requested: cards.map(\.id), cards: cards)
        #expect(verified.map(\.id) == ["personal", "p2"])
        #expect(verified.map(\.word) == ["velvet", "silk"])
        #expect(throws: PlatformPairingError.self) { try round.verifiedWords(requested: ["entry", "entry"], cards: cards) }
        #expect(throws: PlatformPairingError.self) { try round.verifiedWords(requested: ["entry"], cards: cards) }
        #expect(throws: PlatformPairingError.self) {
            try round.verifiedWords(requested: ["entry", "p2"], cards: [.init(id: "entry", word: "sky"), cards[1]])
        }
        let legacyBody = #"{"session":\#(Self.session),"words":[\#(Self.word)]}"#
        let legacy = try JSONDecoder().decode(EnglishSessionCreateResponse.self, from: Data(legacyBody.utf8))
        #expect(try legacy.verifiedWords(requested: ["entry"], cards: [cards[0]]).first?.id == "personal")
    }

    @Test("首次提前核对、未播题与人工复核不产生默认正确答案")
    func earlyCheck() {
        let ids = ["a", "b", "c", "d"]
        var draft = EnglishDictationDraft()
        draft.mark("a", wrong: false)
        #expect(draft.results.isEmpty)
        #expect(draft.answers(for: ids) == nil)
        draft.advance("a", skipped: true)
        draft.advance("b", skipped: false)
        #expect(draft.results == ["a": "wrong"])
        draft.mark("b", wrong: false)
        #expect(draft.answers(for: ids) == nil)
        draft.advance("c", skipped: true)
        draft.advance("d", skipped: false)
        #expect(draft.answers(for: ids) == nil)
        draft.mark("d", wrong: false)
        draft.mark("c", wrong: false)
        #expect(draft.skipped == ["a"])
        #expect(draft.answers(for: ids)?.map(\.result) == ["wrong", "correct", "correct", "correct"])
        #expect(draft.answers(for: ["a", "b", "c", "c"]) == nil)
    }

    @Test("漏题、重复、页码异常待核对，换批保留人工答案与不会标记")
    func gradeReview() throws {
        let raw = #"""
        {"pageCount":2,"overallComment":"review","photoIds":["pic1","pic2"],"items":[
         {"id":"a","word":"sun","recognizedText":"sun","isWrong":false,"errorType":"","reason":"","pageIndex":0},
         {"id":"b","word":"moon","recognizedText":"","isWrong":null,"needsReview":true,"errorType":"needs_review","reason":""},
         {"id":"c","word":"sky","recognizedText":"sky","isWrong":false,"errorType":"","reason":"","pageIndex":2},
         {"id":"d","word":"rain","recognizedText":"rain","isWrong":false,"errorType":"","reason":"","pageIndex":1},
         {"id":"d","word":"rain","recognizedText":"rian","isWrong":true,"errorType":"spelling","reason":"","pageIndex":1},
         {"id":"e","word":"snow","recognizedText":"未写","isWrong":true,"errorType":"missing","reason":"","pageIndex":1},
         {"id":"f","word":"river","recognizedText":"river","isWrong":false,"errorType":"","reason":"","pageIndex":1}]}
        """#
        let targets: [EnglishDictationAIGradeTarget] = [
            .init(id: "a", word: "sun"), .init(id: "b", word: "moon"), .init(id: "c", word: "sky"),
            .init(id: "d", word: "rain"), .init(id: "e", word: "snow"), .init(id: "f", word: "river"),
            .init(id: "g", word: "omitted")
        ]
        let response = try JSONDecoder().decode(EnglishDictationAIGradeResponse.self, from: Data(raw.utf8))
        #expect(response.photoIds == ["pic1", "pic2"])
        let decisions = response.decisions(for: targets, pageCount: 2)
        #expect(Set(decisions.keys) == ["a", "f"])
        #expect(response.decisions(for: targets, pageCount: 1).isEmpty)
        var draft = EnglishDictationDraft()
        for target in targets { draft.advance(target.id, skipped: target.id == "f") }
        draft.applySuggestions(decisions)
        #expect(draft.results == ["a": "correct", "f": "wrong"])
        #expect(draft.answers(for: targets.map(\.id)) == nil)
        draft.clearSuggestions()
        #expect(draft.results == ["f": "wrong"])
        draft.mark("a", wrong: true)
        draft.applySuggestions(decisions)
        #expect(draft.results == ["a": "wrong", "f": "wrong"])
    }

    @Test("旧计划和当日活动统一分流，纸上默写只取未完成部分")
    func planActivity() throws {
        let raw = #"""
        {"stepKey":"plan:dp","sessionKind":"dictation_daily","mode":"dictation","title":"今日任务","subtitle":"",
         "planId":"dp","promptMode":"en","status":"pending","totalCount":2,"completedCount":1,"remainingCount":1,
         "newCount":2,"reviewCount":0,"wrongCount":0,"fourSkillsCount":2,"threeSkillsCount":0,
         "wordIds":["a","b"],"remainingWordIds":["b"],"previewWords":["sun"]}
        """#
        let activity = try JSONDecoder().decode(EnglishStudyActivity.self, from: Data(raw.utf8))
        #expect(activity.isPaperDictation && activity.isPlan)
        #expect(activity.promptMode == "en")
        #expect(activity.launchWordIds == ["b"])
        let updated = raw.replacingOccurrences(of: "planId", with: "reviewPlanId")
            .replacingOccurrences(of: "dictation_daily", with: "quick_en")
        let quick = try JSONDecoder().decode(EnglishStudyActivity.self, from: Data(updated.utf8))
        #expect(quick.reviewPlanId == "dp")
        #expect(!quick.isPaperDictation)
    }

    @Test("旧服仅补充可执行周期计划，显式支持新活动的快照不回退")
    func recurringCompatibility() throws {
        let plan = #"""
        {"id":"dp","title":"周期","planKind":"recurring","weekdays":[],"dailyCount":5,
         "promptMode":"en","scheduledDay":"","status":"active","matchedCount":2,"completedToday":false}
        """#
        let completed = plan.replacingOccurrences(of: "false", with: "true").replacingOccurrences(of: "dp", with: "completed")
        let empty = plan.replacingOccurrences(of: #"Count":2"#, with: #"Count":0"#).replacingOccurrences(of: "dp", with: "empty")
        let json = #"""
        {"day":"2026-12-30","counts":{"new":0,"learning":0,"wrong":0,"mastered":0,"total":0,"due":0},
         "todayPlans":[\#(plan),\#(plan),\#(completed),\#(empty)],"dueWords":[],"studyActivities":[],
         "todayReviewPlans":[],"upcomingReviewPlans":[],"sessions":[],
         "settings":{"ebbinghausIntervals":[1,2],"dailyReviewLimit":5,"wrongResetPolicy":"reset_to_zero",
                     "masteryRule":"ebbinghaus_7","defaultPromptMode":"zh","ttsRate":1,
                     "ttsRepeats":1,"lookupAutoAdd":true,"homeworkSyncEnabled":true}}
        """#
        let snapshot = try JSONDecoder().decode(EnglishTodaySnapshot.self, from: Data(json.utf8))
        #expect(snapshot.availableSummary?.pendingSteps == 1)
        #expect(snapshot.availableActivities.count == 1)
        let activity = try #require(snapshot.availableActivities.first)
        #expect(activity.planId == "dp" && activity.promptMode == "en")
        #expect(activity.usesLegacyPlanQueue && activity.canLaunch && activity.launchWordIds.isEmpty)
        #expect(activity.remainingCount == 2)
        let modern = json.replacingOccurrences(of: #""studyActivities":[]"#, with: #""studyActivities":[],"includesLegacyPlanActivities":true"#)
        #expect(try JSONDecoder().decode(EnglishTodaySnapshot.self, from: Data(modern.utf8)).availableActivities.isEmpty)
        let represented = #"""
        {"stepKey":"plan:dp","planId":"dp","sessionKind":"dictation_daily","mode":"dictation","title":"周期","subtitle":"",
         "status":"pending","totalCount":1,"completedCount":0,"remainingCount":1,
         "newCount":1,"reviewCount":0,"wrongCount":0,"fourSkillsCount":1,"threeSkillsCount":0,
         "wordIds":["a"],"remainingWordIds":["a"],"previewWords":["sun"]}
        """#
        let mixed = json.replacingOccurrences(of: #""studyActivities":[]"#, with: #""studyActivities":[\#(represented)]"#)
        let activities = try JSONDecoder().decode(EnglishTodaySnapshot.self, from: Data(mixed.utf8)).availableActivities
        #expect(activities.count == 1)
        #expect(activities.first?.launchWordIds == ["a"])
    }

    @Test("建场传幂等键与原序 ID，交卷只附已确认批次的照片")
    func requests() async throws {
        final class Store: PlatformPairingPersistence, @unchecked Sendable {
            private let lock = NSLock()
            private var data: Data?
            func load() -> Data? { lock.withLock { data } }
            func save(_ data: Data) { lock.withLock { self.data = data } }
        }
        let client = PlatformPairingClient(persistence: Store()) { request in
            let url = try #require(request.url)
            let login = url.path.hasSuffix("/login")
            let status = try #require(HTTPURLResponse(url: url, statusCode: login ? 201 : 200, httpVersion: nil, headerFields: nil))
            if login {
                return (Data(#"{"deviceId":"test","deviceName":"test","pairedAt":"2026-12-30T00:00:00Z"}"#.utf8), status)
            }
            if url.path.hasSuffix("/calendar/words") {
                let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
                #expect(query.first { $0.name == "q" }?.value == "天鹅绒")
                #expect(query.first { $0.name == "offset" }?.value == "40")
                let page = #"{"entries":[{"id":"book","word":"velvet","normalizedWord":"velvet","zhSummary":"天鹅绒","masteryLevel":"four_skills","source":"PU5"}],"total":41}"#
                return (Data(page.utf8), status)
            }
            let data = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if url.path.hasSuffix("/sessions") {
                #expect(json["clientSessionId"] as? String == "r1")
                #expect(json["wordIds"] as? [String] == ["entry"])
                #expect(json["scope"] == nil)
                let body = #"{"session":\#(Self.session),"words":[\#(Self.word)],"wordIdMap":{"entry":"personal"}}"#
                return (Data(body.utf8), status)
            }
            #expect(url.path.hasSuffix("/sessions/s1/submit"))
            #expect(json["photoIds"] as? [String] == ["image-B", "image-A"])
            #expect((json["items"] as? [[String: String]])?.first?["wordId"] == "personal")
            let body = #"{"session":\#(Self.session),"alreadyCompleted":false}"#
            return (Data(body.utf8), status)
        }
        _ = try await client.login(address: "http://127.0.0.1:8087", username: "mock", password: "mock",
                                   deviceName: "test", launcherVersion: "1")
        let page = try await client.searchEnglishCalendarWords(query: "天鹅绒", offset: 40)
        #expect(page.entries.first?.source == "PU5" && page.total == 41)
        let response = try await client.createEnglishSession(kind: "train_en_to_zh", wordIds: ["entry"], clientSessionId: "r1")
        let ids = try response.verifiedWords(requested: ["entry"]).map(\.id)
        _ = try await client.submitEnglishSession(sessionId: response.session.id,
                                                 items: ids.map { .init(wordId: $0, result: "wrong") },
                                                 photoIds: ["image-B", "image-A"])
    }

    @Test("今日练习完成一项后可立即定位下一项，不回跳当前项且兼容分批与新加词")
    func todayActivityNextResolution() throws {
        func makeActivity(
            stepKey: String,
            mode: String = "en_to_zh",
            sessionKind: String = "train_en_to_zh",
            planId: String? = nil,
            title: String,
            status: String = "pending",
            wordIds: [String],
            remainingWordIds: [String]
        ) -> EnglishStudyActivity {
            EnglishStudyActivity(
                stepKey: stepKey, mode: mode, sessionKind: sessionKind,
                planId: planId, reviewPlanId: nil, promptMode: nil,
                title: title, subtitle: "", status: status,
                totalCount: wordIds.count, completedCount: max(0, wordIds.count - remainingWordIds.count),
                remainingCount: remainingWordIds.count, newCount: wordIds.count,
                reviewCount: 0, wrongCount: 0, fourSkillsCount: wordIds.count, threeSkillsCount: 0,
                wordIds: wordIds, remainingWordIds: remainingWordIds, previewWords: []
            )
        }

        let words = ["w1", "w2"]
        let step1 = makeActivity(stepKey: "en_to_zh", mode: "en_to_zh", sessionKind: "train_en_to_zh", title: "英译中", wordIds: words, remainingWordIds: words)
        let step2 = makeActivity(stepKey: "zh_to_en", mode: "zh_to_en", sessionKind: "train_zh_to_en", title: "中译英", wordIds: words, remainingWordIds: words)
        let step3 = makeActivity(stepKey: "listen_to_zh", mode: "listen_to_zh", sessionKind: "train_listen_to_zh", title: "听音选义", wordIds: words, remainingWordIds: words)
        let step4 = makeActivity(stepKey: "dictation", mode: "dictation", sessionKind: "dictation_daily", title: "纸上默写", wordIds: words, remainingWordIds: words)
        let allPending = [step1, step2, step3, step4]

        #expect(EnglishTrainingKind(rawValue: step3.sessionKind) == .listenToZh)
        let large = (1...43).map { "w" + String($0) }
        for step in allPending {
            let activity = makeActivity(stepKey: step.stepKey, mode: step.mode, sessionKind: step.sessionKind,
                                        title: step.title, wordIds: large, remainingWordIds: large)
            #expect(activity.launchWordIds == Array(large.prefix(40)))
        }

        // 1. Pre-refresh: finishing step 1 immediately points to step 2 (never back to step 1)
        var progress = EnglishTodayActivityProgress()
        progress.recordCompleted(stepKey: "en_to_zh", wordIds: words, usesLegacyPlanQueue: false)
        #expect(progress.nextPendingActivity(in: allPending, after: "en_to_zh")?.stepKey == "zh_to_en")

        // 2. Out-of-order: finishing step 2 -> step 3 -> step 4 -> wraps to step 1 -> nil
        var outOfOrder = EnglishTodayActivityProgress()
        outOfOrder.recordCompleted(stepKey: "zh_to_en", wordIds: words, usesLegacyPlanQueue: false)
        #expect(outOfOrder.nextPendingActivity(in: allPending, after: "zh_to_en")?.stepKey == "listen_to_zh")
        outOfOrder.recordCompleted(stepKey: "listen_to_zh", wordIds: words, usesLegacyPlanQueue: false)
        #expect(outOfOrder.nextPendingActivity(in: allPending, after: "listen_to_zh")?.stepKey == "dictation")
        outOfOrder.recordCompleted(stepKey: "dictation", wordIds: words, usesLegacyPlanQueue: false)
        #expect(outOfOrder.nextPendingActivity(in: allPending, after: "dictation")?.stepKey == "en_to_zh")
        outOfOrder.recordCompleted(stepKey: "en_to_zh", wordIds: words, usesLegacyPlanQueue: false)
        #expect(outOfOrder.nextPendingActivity(in: allPending, after: "en_to_zh") == nil)

        // 3. Multi-batch (>cap): before refresh, stale overlap avoids re-launching same batch; after refresh, continues remaining words
        var batched = EnglishTodayActivityProgress()
        let staleBatch = makeActivity(stepKey: "dictation", mode: "dictation", sessionKind: "dictation_daily", title: "纸上默写", wordIds: ["w1", "w2", "w3"], remainingWordIds: ["w1", "w2", "w3"])
        batched.recordCompleted(stepKey: "dictation", wordIds: ["w1", "w2"], usesLegacyPlanQueue: false)
        #expect(batched.nextPendingActivity(in: [staleBatch], after: "dictation") == nil)
        let refreshedBatch = makeActivity(stepKey: "dictation", mode: "dictation", sessionKind: "dictation_daily", title: "纸上默写", wordIds: ["w1", "w2", "w3"], remainingWordIds: ["w3"])
        #expect(batched.nextPendingActivity(in: [refreshedBatch], after: "dictation")?.stepKey == "dictation")

        // 4. Adding brand new words later re-enables the step
        let newlyAdded = makeActivity(stepKey: "en_to_zh", mode: "en_to_zh", sessionKind: "train_en_to_zh", title: "英译中", wordIds: ["w1", "w2", "w9"], remainingWordIds: ["w9"])
        #expect(progress.nextPendingActivity(in: [newlyAdded], after: "dictation")?.stepKey == "en_to_zh")

        // 5. Legacy recurring plan step marks locally finished without wordIds
        let legacy = makeActivity(stepKey: "legacy-plan:dp1", mode: "dictation", sessionKind: "dictation_daily", planId: "dp1", title: "周期默写", wordIds: [], remainingWordIds: [])
        #expect(legacy.usesLegacyPlanQueue && legacy.canLaunch)
        progress.recordCompleted(stepKey: "legacy-plan:dp1", wordIds: [], usesLegacyPlanQueue: true)
        #expect(progress.nextPendingActivity(in: [legacy], after: "legacy-plan:dp1") == nil)

        // 6. All completed: re-practicing any completed step returns nil
        let allDone = allPending.map {
            makeActivity(stepKey: $0.stepKey, mode: $0.mode, sessionKind: $0.sessionKind, title: $0.title, status: "completed", wordIds: words, remainingWordIds: [])
        }
        #expect(progress.nextPendingActivity(in: allDone, after: "en_to_zh") == nil)
    }

    @Test("错词重默标题不重复叠加后缀，词单去重保序且建场透传 sourceSessionId")
    func wrongOnlyRetryHelperAndRequest() async throws {
        #expect(EnglishWrongDictationRetryHelper.retryTitle(from: "") == "纸上默写 · 只默错词")
        #expect(EnglishWrongDictationRetryHelper.retryTitle(from: "今日学习 · 纸上默写") == "今日学习 · 纸上默写 · 只默错词")
        #expect(EnglishWrongDictationRetryHelper.retryTitle(from: "今日学习 · 纸上默写 · 只默错词") == "今日学习 · 纸上默写 · 只默错词")

        let w1 = try JSONDecoder().decode(EnglishWordItem.self, from: Data(Self.word.utf8))
        let w2 = try JSONDecoder().decode(
            EnglishWordItem.self,
            from: Data(Self.word.replacingOccurrences(of: "personal", with: "p2").replacingOccurrences(of: "velvet", with: "silk").utf8)
        )
        #expect(EnglishWrongDictationRetryHelper.orderedUniqueWordIds(from: [w1, w2, w1]) == ["personal", "p2"])

        final class Store: PlatformPairingPersistence, @unchecked Sendable {
            private let lock = NSLock()
            private var data: Data?
            func load() -> Data? { lock.withLock { data } }
            func save(_ data: Data) { lock.withLock { self.data = data } }
        }
        let client = PlatformPairingClient(persistence: Store()) { request in
            let url = try #require(request.url)
            let login = url.path.hasSuffix("/login")
            let status = try #require(HTTPURLResponse(url: url, statusCode: login ? 201 : 200, httpVersion: nil, headerFields: nil))
            if login {
                return (Data(#"{"deviceId":"test","deviceName":"test","pairedAt":"2026-12-30T00:00:00Z"}"#.utf8), status)
            }
            let data = try #require(request.httpBody)
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(json["sourceSessionId"] as? String == "engs_origin_1")
            #expect(json["planContext"] as? String == "manual_drill")
            #expect(json["wordIds"] as? [String] == ["personal"])
            let body = #"{"session":\#(Self.session),"words":[\#(Self.word)]}"#
            return (Data(body.utf8), status)
        }
        _ = try await client.login(address: "http://127.0.0.1:8087", username: "mock", password: "mock",
                                   deviceName: "test", launcherVersion: "1")
        _ = try await client.createEnglishSession(
            kind: "dictation_once",
            promptMode: "en",
            wordIds: ["personal"],
            sessionDay: "2026-12-30",
            planContext: "manual_drill",
            clientSessionId: "retry-1",
            sourceSessionId: "engs_origin_1"
        )
    }
}
