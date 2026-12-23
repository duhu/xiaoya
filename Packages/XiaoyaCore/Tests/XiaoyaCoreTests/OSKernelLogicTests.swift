import Foundation
import Testing
@testable import XiaoyaCore

@Suite("OS Kernel Focus & Growth Pure Logic")
struct OSKernelLogicTests {
    @Test("FocusSessionCalculator summarizes segments, focus percent, longest streak, and distractions")
    func summarizeSegments() {
        let segments: [FocusSegmentSample] = [
            FocusSegmentSample(startMs: 0, endMs: 120_000, kind: .focus),
            FocusSegmentSample(startMs: 120_000, endMs: 150_000, kind: .distracted),
            FocusSegmentSample(startMs: 150_000, endMs: 330_000, kind: .focus),
            FocusSegmentSample(startMs: 330_000, endMs: 360_000, kind: .interrupted),
        ]
        let totals = FocusSessionCalculator.summarize(segments: segments)
        #expect(totals.focusMs == 300_000)
        #expect(totals.distractedMs == 30_000)
        #expect(totals.interruptedMs == 30_000)
        #expect(totals.totalMs == 360_000)
        #expect(totals.longestFocusMs == 180_000)
        #expect(totals.distractionCount == 1)
        #expect(totals.focusPercent == 83)
    }

    @Test("FocusSessionCalculator awards energy buckets only when focus dominates and meets 25s threshold")
    func energyBucketsCalculation() {
        let segments: [FocusSegmentSample] = [
            // Minute 0 (0..60s): 100% focus -> +1
            FocusSegmentSample(startMs: 0, endMs: 60_000, kind: .focus),
            // Minute 1 (60..120s): 40s distracted, 20s focus -> 0
            FocusSegmentSample(startMs: 60_000, endMs: 100_000, kind: .distracted),
            FocusSegmentSample(startMs: 100_000, endMs: 120_000, kind: .focus),
            // Minute 2 (120..150s): 30s focus (>= 25s minBucketMs) -> +1
            FocusSegmentSample(startMs: 120_000, endMs: 150_000, kind: .focus),
        ]
        let cells = FocusSessionCalculator.computeEnergyCells(segments: segments, totalMs: 150_000)
        #expect(cells == 2)

        // Short 20s tail does not earn a bucket
        let shortTail = [FocusSegmentSample(startMs: 0, endMs: 20_000, kind: .focus)]
        #expect(FocusSessionCalculator.computeEnergyCells(segments: shortTail, totalMs: 20_000) == 0)
    }

    @Test("FocusSessionCalculator merges mis-taps within 3 seconds back into previous segment")
    func misTapMergeWithinThreeSeconds() {
        let step1 = FocusSessionCalculator.applyStateTransition(
            closedSegments: [],
            segmentStartMs: 0,
            currentKind: .focus,
            nextKind: .distracted,
            nowMs: 10_000
        )
        #expect(step1.segments.count == 1)
        #expect(step1.nextSegmentStartMs == 10_000)

        // User tapped back to focus after 1.5s -> merges back into original focus segment starting at 0
        let step2 = FocusSessionCalculator.applyStateTransition(
            closedSegments: step1.segments,
            segmentStartMs: step1.nextSegmentStartMs,
            currentKind: .distracted,
            nextKind: .focus,
            nowMs: 11_500
        )
        #expect(step2.segments.isEmpty)
        #expect(step2.nextSegmentStartMs == 0)
    }

    @Test("FocusSessionCalculator computes earned stars accurately")
    func earnedStarsThresholds() {
        #expect(FocusSessionCalculator.earnedStars(focusMs: 29_000) == 0)
        #expect(FocusSessionCalculator.earnedStars(focusMs: 30_000) == 1)
        #expect(FocusSessionCalculator.earnedStars(focusMs: 9 * 60_000) == 1)
        #expect(FocusSessionCalculator.earnedStars(focusMs: 10 * 60_000) == 2)
    }

    @Test("GrowthStageRules resolves 6 stages, names, hints, remaining energy, and progress fractions")
    func growthStagesAndBoundaries() {
        #expect(GrowthStageRules.stage(forEnergy: 0) == 1)
        #expect(GrowthStageRules.stage(forEnergy: 29) == 1)
        #expect(GrowthStageRules.stage(forEnergy: 30) == 2)
        #expect(GrowthStageRules.stage(forEnergy: 80) == 3)
        #expect(GrowthStageRules.stage(forEnergy: 150) == 4)
        #expect(GrowthStageRules.stage(forEnergy: 230) == 5)
        #expect(GrowthStageRules.stage(forEnergy: 300) == 6)

        #expect(GrowthStageRules.stageName(forStage: 1) == "破土嫩芽")
        #expect(GrowthStageRules.stageName(forStage: 6) == "硕果成熟")
        #expect(GrowthStageRules.nextHint(forStage: 5) == "硕果成熟")
        #expect(GrowthStageRules.nextHint(forStage: 6) == "结出新果")

        #expect(GrowthStageRules.remainingToNext(energy: 10, fruitCycleEnergy: 0) == 20)
        #expect(GrowthStageRules.remainingToNext(energy: 300, fruitCycleEnergy: 6) == 9)
        #expect(GrowthStageRules.stageFraction(energy: 15, fruitCycleEnergy: 0) == 0.5)
    }

    @Test("FocusRestAlarmRules clamps durations, parses custom input, and evaluates prompt threshold")
    func restAlarmValidationAndThresholds() {
        #expect(FocusRestAlarmRules.presetMinutes == [5, 10, 15, 20])
        #expect(FocusRestAlarmRules.clampedMinutes(0) == 1)
        #expect(FocusRestAlarmRules.clampedMinutes(15) == 15)
        #expect(FocusRestAlarmRules.clampedMinutes(99) == 60)

        #expect(FocusRestAlarmRules.parseCustomMinutes(" 8 ") == 8)
        #expect(FocusRestAlarmRules.parseCustomMinutes("0") == nil)
        #expect(FocusRestAlarmRules.parseCustomMinutes("61") == nil)
        #expect(FocusRestAlarmRules.parseCustomMinutes("abc") == nil)

        #expect(!FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: 9_999))
        #expect(!FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: 25 * 60_000))
        #expect(!FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: 30 * 60_000 - 1))
        #expect(FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: 30 * 60_000))
        #expect(FocusRestAlarmRules.shouldSpeakRestReminder(focusTotalMs: 45 * 60_000))
    }

    @Test("FocusRestAlarmRules computes remaining ms, progress fraction, and snooze extension safely")
    func restAlarmCountdownAndExtension() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(300) // 5 minutes
        let mid = start.addingTimeInterval(120) // 2 minutes elapsed, 3 minutes remaining

        let remaining = FocusRestAlarmRules.remainingMs(endDate: end, now: mid)
        #expect(remaining == 180_000)
        #expect(abs(FocusRestAlarmRules.progressFraction(totalDurationMs: 300_000, remainingMs: remaining) - 0.4) < 0.0001)

        // Past end date clamps cleanly to 0ms and 1.0 progress
        let pastEnd = end.addingTimeInterval(15)
        let expiredRemaining = FocusRestAlarmRules.remainingMs(endDate: end, now: pastEnd)
        #expect(expiredRemaining == 0)
        #expect(FocusRestAlarmRules.progressFraction(totalDurationMs: 300_000, remainingMs: expiredRemaining) == 1.0)

        // Extending active rest by 3 minutes advances endDate and total duration
        let extended = FocusRestAlarmRules.extendedRestWindow(
            currentEndDate: end,
            currentTotalMs: 300_000,
            now: mid,
            addMinutes: 3
        )
        #expect(extended.endDate == end.addingTimeInterval(180))
        #expect(extended.totalDurationMs == 480_000)

        // Extending never exceeds maxMinutes (60 min) from now
        let nearMaxEnd = mid.addingTimeInterval(59 * 60)
        let capped = FocusRestAlarmRules.extendedRestWindow(
            currentEndDate: nearMaxEnd,
            currentTotalMs: 59 * 60_000,
            now: mid,
            addMinutes: 10
        )
        #expect(capped.endDate == mid.addingTimeInterval(60 * 60))
    }

    @Test("FocusVoiceReplyParser resolves post-focus rest prompt spoken answers accurately")
    func voiceReplyParserPostFocusPrompt() {
        #expect(FocusVoiceReplyParser.parse(transcript: "休息5分钟", context: .postFocusRestPrompt) == .startRest(minutes: 5))
        #expect(FocusVoiceReplyParser.parse(transcript: "我要休息十分钟！", context: .postFocusRestPrompt) == .startRest(minutes: 10))
        #expect(FocusVoiceReplyParser.parse(transcript: "休息一刻钟", context: .postFocusRestPrompt) == .startRest(minutes: 15))
        #expect(FocusVoiceReplyParser.parse(transcript: "歇一会儿吧", context: .postFocusRestPrompt) == .startRest(minutes: nil))
        #expect(FocusVoiceReplyParser.parse(transcript: "好呀", context: .postFocusRestPrompt) == .startRest(minutes: nil))
        #expect(FocusVoiceReplyParser.parse(transcript: "五分钟", context: .postFocusRestPrompt) == .startRest(minutes: 5))
        #expect(FocusVoiceReplyParser.parse(transcript: "15", context: .postFocusRestPrompt) == .startRest(minutes: 15))

        #expect(FocusVoiceReplyParser.parse(transcript: "不用休息，直接再来一轮", context: .postFocusRestPrompt) == .startNextFocus(minutes: nil))
        #expect(FocusVoiceReplyParser.parse(transcript: "不休息了，继续学习20分钟", context: .postFocusRestPrompt) == .startNextFocus(minutes: 20))
        #expect(FocusVoiceReplyParser.parse(transcript: "不休息", context: .postFocusRestPrompt) == .dismissToDesktop)
        #expect(FocusVoiceReplyParser.parse(transcript: "今天就到这儿吧", context: .postFocusRestPrompt) == .dismissToDesktop)
        #expect(FocusVoiceReplyParser.parse(transcript: "去小森林看看小树", context: .postFocusRestPrompt) == .openLittleForest)

        // Unrelated sentence must not misfire
        #expect(FocusVoiceReplyParser.parse(transcript: "今天天气不错", context: .postFocusRestPrompt) == nil)
        #expect(FocusVoiceReplyParser.parse(transcript: "   ", context: .postFocusRestPrompt) == nil)
    }

    @Test("FocusVoiceReplyParser resolves rest alarm wake-up spoken answers accurately")
    func voiceReplyParserRestWakeUp() {
        #expect(FocusVoiceReplyParser.parse(transcript: "开始下一轮", context: .restAlarmWakeUp) == .startNextFocus(minutes: nil))
        #expect(FocusVoiceReplyParser.parse(transcript: "我回来了，继续学习", context: .restAlarmWakeUp) == .startNextFocus(minutes: nil))
        #expect(FocusVoiceReplyParser.parse(transcript: "好的", context: .restAlarmWakeUp) == .startNextFocus(minutes: nil))

        #expect(FocusVoiceReplyParser.parse(transcript: "再歇3分钟", context: .restAlarmWakeUp) == .snoozeRest(minutes: 3))
        #expect(FocusVoiceReplyParser.parse(transcript: "再休息五分钟", context: .restAlarmWakeUp) == .snoozeRest(minutes: 5))
        #expect(FocusVoiceReplyParser.parse(transcript: "等一下", context: .restAlarmWakeUp) == .snoozeRest(minutes: nil))

        #expect(FocusVoiceReplyParser.parse(transcript: "先不学了", context: .restAlarmWakeUp) == .dismissToDesktop)
        #expect(FocusVoiceReplyParser.parse(transcript: "知道了，关掉吧", context: .restAlarmWakeUp) == .dismissToDesktop)
        #expect(FocusVoiceReplyParser.parse(transcript: "妈妈叫我吃饭", context: .restAlarmWakeUp) == nil)
    }
}
