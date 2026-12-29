import Foundation
import XCTest
@testable import XiaoyaCore

final class DabingVoiceLogicTests: XCTestCase {
    func testFastPathMatchesHanziLookupAndPreservesFocusSilence() {
        let idleDecision = DabingVoiceFastPathMatcher.match(transcript: "大饼，蝴蝶的蝶怎么写呀？", focusActive: false)
        XCTAssertEqual(idleDecision?.action, .lookupHanzi(query: "蝴蝶的蝶"))
        XCTAssertEqual(idleDecision?.speak, true)
        XCTAssertEqual(idleDecision?.route, .localFastPath)

        let focusDecision = DabingVoiceFastPathMatcher.match(transcript: "温暖的温怎么写", focusActive: true)
        XCTAssertEqual(focusDecision?.action, .lookupHanzi(query: "温暖的温"))
        XCTAssertEqual(focusDecision?.speak, false)
    }

    func testFastPathMatchesFocusStartWithChineseAndArabicMinutes() {
        let cnDecision = DabingVoiceFastPathMatcher.match(transcript: "大饼陪我专注二十分钟写数学作业", focusActive: false)
        XCTAssertEqual(cnDecision?.action, .focusStart(minutes: 20, goal: "数学学习"))
        XCTAssertEqual(cnDecision?.speak, true)

        let numDecision = DabingVoiceFastPathMatcher.match(transcript: "开始专注 25 分钟练字", focusActive: false)
        XCTAssertEqual(numDecision?.action, .focusStart(minutes: 25, goal: "练字学习"))

        let halfHour = DabingVoiceFastPathMatcher.match(transcript: "陪我专注半小时英语", focusActive: false)
        XCTAssertEqual(halfHour?.action, .focusStart(minutes: 30, goal: "英语学习"))
    }

    func testFastPathFocusControlsDuringActiveFocus() {
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "暂停一下", focusActive: true)?.action,
            .focusPause
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "我回来了继续专注", focusActive: true)?.action,
            .focusResume
        )
        let finish = DabingVoiceFastPathMatcher.match(transcript: "我写完了结束专注", focusActive: true)
        XCTAssertEqual(finish?.action, .focusFinish)
        XCTAssertEqual(finish?.speak, true)
    }

    func testFocusGuardrailBlocksPlayAndChatSilently() {
        let playDuringFocus = DabingVoiceFastPathMatcher.match(transcript: "大饼扔毛线球玩吧", focusActive: true)
        XCTAssertEqual(playDuringFocus?.action, .chatOnly)
        XCTAssertEqual(playDuringFocus?.speak, false)
        XCTAssertEqual(playDuringFocus?.route, .focusGuard)

        let driftedRemoteDecision = DabingVoiceDecision(
            replyText: "好呀我们去玩球吧！",
            emotion: .happy,
            action: .petPlay(kind: .play),
            speak: true,
            cacheable: false,
            route: .cloudFast
        )
        let guarded = DabingVoiceFastPathMatcher.enforceFocusGuardrail(driftedRemoteDecision, focusActive: true)
        XCTAssertEqual(guarded.action, .chatOnly)
        XCTAssertEqual(guarded.speak, false)
        XCTAssertEqual(guarded.route, .focusGuard)
    }

    func testFastPathDefersAmbiguousFollowUpsAndChatToPlatform() {
        XCTAssertNil(DabingVoiceFastPathMatcher.match(transcript: "那蜜蜂的蜂呢", focusActive: false))
        XCTAssertNil(DabingVoiceFastPathMatcher.match(transcript: "大饼我今天数学考了一百分！", focusActive: false))
        XCTAssertNil(DabingVoiceFastPathMatcher.match(transcript: "为什么天空是蓝色的呀", focusActive: false))
    }

    func testFastPathMatchesPetCarePlayAndStyle() {
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "给你吃零食", focusActive: false)?.action,
            .petCare(kind: .snack)
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "换苹果红围巾", focusActive: false)?.action,
            .petStyle(scarfId: "apple", accessory: nil)
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "戴上小眼镜", focusActive: false)?.action,
            .petStyle(scarfId: nil, accessory: "glasses")
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "换新春福红围巾", focusActive: false)?.action,
            .petStyle(scarfId: "crimson_gold", accessory: nil)
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "换跨年星蓝围巾", focusActive: false)?.action,
            .petStyle(scarfId: "starry_midnight", accessory: nil)
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "戴小灯笼", focusActive: false)?.action,
            .petStyle(scarfId: nil, accessory: "lanternPin")
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "戴跨年星箍", focusActive: false)?.action,
            .petStyle(scarfId: nil, accessory: "starHeadband")
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "戴小红梅", focusActive: false)?.action,
            .petStyle(scarfId: nil, accessory: "plumBlossom")
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "打开小树森林", focusActive: false)?.action,
            .toggleForest(open: true)
        )
    }

    func testShortTermMemorySlidingWindowTTLAndStudyBreakCounter() {
        var memory = DabingVoiceMemoryBuffer(maxExchanges: 4, ttlSeconds: 120)
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        for i in 1...6 {
            memory.recordExchange(
                userText: "聊第\(i)句",
                assistantText: "回第\(i)句",
                action: .chatOnly,
                now: t0.addingTimeInterval(Double(i * 10))
            )
        }
        // Keeps at most 4 exchanges (8 turns)
        XCTAssertEqual(memory.activeHistory(now: t0.addingTimeInterval(65)).count, 8)
        XCTAssertEqual(memory.consecutiveChatTurns, 6)
        XCTAssertTrue(memory.shouldSuggestStudyBreak)

        // Expires automatically after 120s of inactivity
        XCTAssertTrue(memory.activeHistory(now: t0.addingTimeInterval(200)).isEmpty)
        XCTAssertEqual(memory.consecutiveChatTurns, 0)
    }

    func testMemoryClearsOnFarewellAndActionCodableRoundTrip() throws {
        var memory = DabingVoiceMemoryBuffer()
        let now = Date()
        memory.recordExchange(userText: "蝴蝶的蝶怎么写", assistantText: "打开笔顺啦", action: .lookupHanzi(query: "蝴蝶的蝶"), now: now)
        XCTAssertEqual(memory.activeHistory(now: now).count, 2)
        memory.recordExchange(userText: "拜拜大饼", assistantText: "拜拜哦", action: .chatOnly, now: now)
        XCTAssertTrue(memory.activeHistory(now: now).isEmpty)

        let rawJSON = """
        {"type":"focus_start","params":{"minutes":25,"goal":"语文阅读"}}
        """
        let decoded = try JSONDecoder().decode(DabingVoiceAction.self, from: Data(rawJSON.utf8))
        XCTAssertEqual(decoded, .focusStart(minutes: 25, goal: "语文阅读"))
        let encoded = try JSONEncoder().encode(decoded)
        let roundTrip = try JSONDecoder().decode(DabingVoiceAction.self, from: encoded)
        XCTAssertEqual(roundTrip, decoded)
    }

    func testFastPathMatchesAddQueryAndCompleteHomework() throws {
        let addMath = DabingVoiceFastPathMatcher.match(transcript: "大饼，记一条数学作业，口算 20 题", focusActive: false)
        XCTAssertEqual(addMath?.action, .addHomework(subject: "数学", title: "口算 20 题"))
        XCTAssertEqual(addMath?.speak, true)

        let addChinese = DabingVoiceFastPathMatcher.match(transcript: "帮我记个语文作业抄写词语两遍", focusActive: false)
        XCTAssertEqual(addChinese?.action, .addHomework(subject: "语文", title: "抄写词语两遍"))

        let addDefaultSubject = DabingVoiceFastPathMatcher.match(transcript: "记一条作业，背诵古诗一首", focusActive: true)
        XCTAssertEqual(addDefaultSubject?.action, .addHomework(subject: "其他", title: "背诵古诗一首"))
        XCTAssertEqual(addDefaultSubject?.speak, false)

        let query = DabingVoiceFastPathMatcher.match(transcript: "今天还有什么作业呀？", focusActive: false)
        XCTAssertEqual(query?.action, .queryHomework)

        let completeTask = DabingVoiceFastPathMatcher.match(transcript: "数学口算写完了", focusActive: false)
        XCTAssertEqual(completeTask?.action, .completeHomework(keyword: "数学口算"))

        // During active focus, "我写完了结束专注" must still finish focus instead of completing a homework item.
        let finishFocus = DabingVoiceFastPathMatcher.match(transcript: "我写完了结束专注", focusActive: true)
        XCTAssertEqual(finishFocus?.action, .focusFinish)

        // Codable round-trip for add_homework and complete_homework
        let addJSON = #"{"type":"add_homework","params":{"subject":"英语","title":"跟读课文两遍"}}"#
        let decodedAdd = try JSONDecoder().decode(DabingVoiceAction.self, from: Data(addJSON.utf8))
        XCTAssertEqual(decodedAdd, .addHomework(subject: "英语", title: "跟读课文两遍"))
        let reencoded = try JSONEncoder().encode(decodedAdd)
        XCTAssertEqual(try JSONDecoder().decode(DabingVoiceAction.self, from: reencoded), decodedAdd)
    }

    func testFastPathMatchesAddDictationWordsAndRoundTrips() throws {
        let m1 = DabingVoiceFastPathMatcher.match(transcript: "大饼把蝴蝶、奶酪加入默写", focusActive: false)
        XCTAssertEqual(m1?.action, .addDictationWords(words: ["蝴蝶", "奶酪"]))
        XCTAssertEqual(m1?.speak, true)

        let m2 = DabingVoiceFastPathMatcher.match(transcript: "记一下默写词 宣布 犹豫", focusActive: true)
        XCTAssertEqual(m2?.action, .addDictationWords(words: ["宣布", "犹豫"]))
        XCTAssertEqual(m2?.speak, false)

        let raw = #"{"type":"add_dictation_words","params":{"words":["蝴蝶","墙壁"]}}"#
        let decoded = try JSONDecoder().decode(DabingVoiceAction.self, from: Data(raw.utf8))
        XCTAssertEqual(decoded, .addDictationWords(words: ["蝴蝶", "墙壁"]))
        let reencoded = try JSONEncoder().encode(decoded)
        XCTAssertEqual(try JSONDecoder().decode(DabingVoiceAction.self, from: reencoded), decoded)
    }

    func testExtractDictationWordsRejectsQueriesAndPreservesHeCharacters() {
        // Interrogative queries must NOT trigger addDictationWords
        XCTAssertNil(DabingVoiceFastPathMatcher.extractDictationWords(from: "今天有什么默写词"))
        XCTAssertNil(DabingVoiceFastPathMatcher.extractDictationWords(from: "看看听写词有哪些"))
        XCTAssertNil(DabingVoiceFastPathMatcher.extractDictationWords(from: "今天默写词有几个？"))

        // Words containing "和" must NOT be split/corrupted
        let words = DabingVoiceFastPathMatcher.extractDictationWords(from: "把和平、温和、暖和还有风和日丽加入默写")
        XCTAssertEqual(words, ["和平", "温和", "暖和", "风和日丽"])

        // Explicit prefix add trigger works cleanly
        let added = DabingVoiceFastPathMatcher.extractDictationWords(from: "添加默写词 蝴蝶、窗帘")
        XCTAssertEqual(added, ["蝴蝶", "窗帘"])
    }

    func testParseSpokenHomeworkEntryInfersSubjectsAndFiltersFillers() {
        let zh = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("语文抄写词语两遍。")
        XCTAssertEqual(zh?.subject, "语文")
        XCTAssertEqual(zh?.title, "抄写词语两遍")
        XCTAssertEqual(zh?.estimatedMinutes, 20)

        let mathExplicit = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("还有数学作业口算二十题 15 分钟吧")
        XCTAssertEqual(mathExplicit?.subject, "数学")
        XCTAssertEqual(mathExplicit?.title, "口算二十题")
        XCTAssertEqual(mathExplicit?.estimatedMinutes, 15)

        let halfHour = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("写作文，大概半小时")
        XCTAssertEqual(halfHour?.subject, "语文")
        XCTAssertEqual(halfHour?.title, "写作文")
        XCTAssertEqual(halfHour?.estimatedMinutes, 30)

        let chineseNum = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("数学口算练习第18页，二十五分钟")
        XCTAssertEqual(chineseNum?.subject, "数学")
        XCTAssertEqual(chineseNum?.title, "口算练习第18页")
        XCTAssertEqual(chineseNum?.estimatedMinutes, 25)

        let englishInferred = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("跟读第三单元单词两遍")
        XCTAssertEqual(englishInferred?.subject, "英语")
        XCTAssertEqual(englishInferred?.title, "跟读第三单元单词两遍")
        XCTAssertEqual(englishInferred?.estimatedMinutes, 20)

        let fallback = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("完成练习册第12页", fallbackSubject: "语文", defaultMinutes: 30)
        XCTAssertEqual(fallback?.subject, "语文")
        XCTAssertEqual(fallback?.title, "完成练习册第12页")
        XCTAssertEqual(fallback?.estimatedMinutes, 30)

        XCTAssertNil(DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("嗯，没了。"))
        XCTAssertNil(DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("说完了"))
    }

    func testParseSpokenHomeworkEntryIgnoresScoresAndParsesCompoundDurations() {
        let mathScore = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("数学 100 分试卷订正")
        XCTAssertEqual(mathScore?.subject, "数学")
        XCTAssertEqual(mathScore?.title, "100 分试卷订正")
        XCTAssertEqual(mathScore?.estimatedMinutes, 20)

        let chineseScore = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("语文 95 分卷子改错", defaultMinutes: 25)
        XCTAssertEqual(chineseScore?.subject, "语文")
        XCTAssertEqual(chineseScore?.title, "95 分卷子改错")
        XCTAssertEqual(chineseScore?.estimatedMinutes, 25)

        let oneAndHalfHour = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("语文写作文，一个半小时")
        XCTAssertEqual(oneAndHalfHour?.subject, "语文")
        XCTAssertEqual(oneAndHalfHour?.title, "写作文")
        XCTAssertEqual(oneAndHalfHour?.estimatedMinutes, 90)

        let twoAndHalfHour = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("阅读课外书 2个半小时")
        XCTAssertEqual(twoAndHalfHour?.subject, "阅读")
        XCTAssertEqual(twoAndHalfHour?.title, "课外书")
        XCTAssertEqual(twoAndHalfHour?.estimatedMinutes, 150)

        let oneHourTwenty = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("数学复习一小时二十分钟")
        XCTAssertEqual(oneHourTwenty?.subject, "数学")
        XCTAssertEqual(oneHourTwenty?.title, "复习")
        XCTAssertEqual(oneHourTwenty?.estimatedMinutes, 80)

        let arabicCompound = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("数学练习 1小时20分")
        XCTAssertEqual(arabicCompound?.subject, "数学")
        XCTAssertEqual(arabicCompound?.title, "练习")
        XCTAssertEqual(arabicCompound?.estimatedMinutes, 80)

        let bareWithCue = DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("数学口算20题大概15分")
        XCTAssertEqual(bareWithCue?.subject, "数学")
        XCTAssertEqual(bareWithCue?.title, "口算20题")
        XCTAssertEqual(bareWithCue?.estimatedMinutes, 15)
    }

    func testSetAlarmCodableRoundTripAndClamping() throws {
        let withMinutesJSON = #"{"type":"set_alarm","params":{"minutes":15}}"#
        let decoded = try JSONDecoder().decode(DabingVoiceAction.self, from: Data(withMinutesJSON.utf8))
        XCTAssertEqual(decoded, .setAlarm(minutes: 15))
        XCTAssertEqual(decoded.typeIdentifier, "set_alarm")
        XCTAssertFalse(decoded.isAllowedDuringFocus)

        let reencoded = try JSONEncoder().encode(decoded)
        let roundTrip = try JSONDecoder().decode(DabingVoiceAction.self, from: reencoded)
        XCTAssertEqual(roundTrip, decoded)

        let nilMinutesJSON = #"{"type":"set_alarm","params":{}}"#
        let decodedNil = try JSONDecoder().decode(DabingVoiceAction.self, from: Data(nilMinutesJSON.utf8))
        XCTAssertEqual(decodedNil, .setAlarm(minutes: nil))
        let roundTripNil = try JSONDecoder().decode(DabingVoiceAction.self, from: try JSONEncoder().encode(decodedNil))
        XCTAssertEqual(roundTripNil, .setAlarm(minutes: nil))

        let clampedHighJSON = #"{"type":"set_alarm","params":{"minutes":95}}"#
        XCTAssertEqual(
            try JSONDecoder().decode(DabingVoiceAction.self, from: Data(clampedHighJSON.utf8)),
            .setAlarm(minutes: 60)
        )

        let clampedLowJSON = #"{"type":"set_alarm","params":{"minutes":0}}"#
        XCTAssertEqual(
            try JSONDecoder().decode(DabingVoiceAction.self, from: Data(clampedLowJSON.utf8)),
            .setAlarm(minutes: 1)
        )
    }

    func testFastPathMatchesSetAlarmChineseArabicAndDefaultUtterances() {
        let arabic = DabingVoiceFastPathMatcher.match(transcript: "帮我设置一个 5 分钟的闹钟", focusActive: false)
        XCTAssertEqual(arabic?.action, .setAlarm(minutes: 5))
        XCTAssertEqual(arabic?.speak, true)
        XCTAssertEqual(arabic?.route, .localFastPath)
        XCTAssertEqual(arabic?.replyText, "好哒，5 分钟的闹钟定好啦，时间到我会叫你！")

        let chineseTen = DabingVoiceFastPathMatcher.match(transcript: "定个十分钟闹钟", focusActive: false)
        XCTAssertEqual(chineseTen?.action, .setAlarm(minutes: 10))
        XCTAssertEqual(chineseTen?.speak, true)

        let callMe = DabingVoiceFastPathMatcher.match(transcript: "15分钟后叫我", focusActive: false)
        XCTAssertEqual(callMe?.action, .setAlarm(minutes: 15))
        XCTAssertEqual(callMe?.speak, true)

        let remindMe = DabingVoiceFastPathMatcher.match(transcript: "十分钟后提醒我", focusActive: false)
        XCTAssertEqual(remindMe?.action, .setAlarm(minutes: 10))

        let reminderSetup = DabingVoiceFastPathMatcher.match(transcript: "定个5分钟的提醒", focusActive: false)
        XCTAssertEqual(reminderSetup?.action, .setAlarm(minutes: 5))

        let quarterHour = DabingVoiceFastPathMatcher.match(transcript: "一刻钟后叫我", focusActive: false)
        XCTAssertEqual(quarterHour?.action, .setAlarm(minutes: 15))

        let halfHour = DabingVoiceFastPathMatcher.match(transcript: "帮我定个半小时的闹钟", focusActive: false)
        XCTAssertEqual(halfHour?.action, .setAlarm(minutes: 30))

        let twentyMins = DabingVoiceFastPathMatcher.match(transcript: "来个20分钟的闹钟", focusActive: false)
        XCTAssertEqual(twentyMins?.action, .setAlarm(minutes: 20))

        let defaultAlarm = DabingVoiceFastPathMatcher.match(transcript: "帮我定个闹钟", focusActive: false)
        XCTAssertEqual(defaultAlarm?.action, .setAlarm(minutes: nil))
        XCTAssertEqual(defaultAlarm?.speak, true)
        XCTAssertEqual(defaultAlarm?.replyText, "好哒，闹钟定好啦，时间到我会叫你！")

        // Clamped above 60 minutes -> 60
        let clamped = DabingVoiceFastPathMatcher.match(transcript: "设个90分钟的闹钟", focusActive: false)
        XCTAssertEqual(clamped?.action, .setAlarm(minutes: 60))
    }

    func testFastPathSetAlarmDoesNotCollideWithFocusHomeworkDictationOrLookup() {
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "开始专注 25 分钟", focusActive: false)?.action,
            .focusStart(minutes: 25, goal: nil)
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "记一条数学作业，口算 20 题", focusActive: false)?.action,
            .addHomework(subject: "数学", title: "口算 20 题")
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "把蝴蝶、奶酪加入默写", focusActive: false)?.action,
            .addDictationWords(words: ["蝴蝶", "奶酪"])
        )
        XCTAssertEqual(
            DabingVoiceFastPathMatcher.match(transcript: "查一下温暖的温怎么写", focusActive: false)?.action,
            .lookupHanzi(query: "温暖的温")
        )
        XCTAssertNil(DabingVoiceFastPathMatcher.match(transcript: "关闭闹钟", focusActive: false))
        XCTAssertNil(DabingVoiceFastPathMatcher.match(transcript: "爸爸叫我吃饭", focusActive: false))
    }

    func testSetAlarmBlockedSilentlyDuringActiveFocusInFastPathAndGuardrail() {
        let fastDuringFocus = DabingVoiceFastPathMatcher.match(transcript: "帮我设置一个 5 分钟的闹钟", focusActive: true)
        XCTAssertEqual(fastDuringFocus?.action, .chatOnly)
        XCTAssertEqual(fastDuringFocus?.speak, false)
        XCTAssertEqual(fastDuringFocus?.emotion, .calm)
        XCTAssertEqual(fastDuringFocus?.route, .focusGuard)
        XCTAssertEqual(fastDuringFocus?.replyText, "正在专注计时哦，先结束本轮专注再定闹钟吧～")

        let remoteAlarm = DabingVoiceDecision(
            replyText: "好哒，10 分钟闹钟定好啦！",
            emotion: .happy,
            action: .setAlarm(minutes: 10),
            speak: true,
            cacheable: true,
            route: .cloudFast
        )
        let guarded = DabingVoiceFastPathMatcher.enforceFocusGuardrail(remoteAlarm, focusActive: true)
        XCTAssertEqual(guarded.action, .chatOnly)
        XCTAssertEqual(guarded.speak, false)
        XCTAssertEqual(guarded.emotion, .calm)
        XCTAssertEqual(guarded.route, .focusGuard)
        XCTAssertEqual(guarded.replyText, "正在专注计时哦，先结束本轮专注再定闹钟吧～")
    }
}
