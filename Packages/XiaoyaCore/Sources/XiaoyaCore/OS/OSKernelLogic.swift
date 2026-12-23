import Foundation

public enum FocusSegmentKind: String, Codable, Equatable, Sendable {
    case focus
    case distracted
    case interrupted
}

public struct FocusSegmentSample: Equatable, Codable, Sendable {
    public let startMs: Double
    public let endMs: Double
    public let kind: FocusSegmentKind

    public init(startMs: Double, endMs: Double, kind: FocusSegmentKind) {
        self.startMs = startMs
        self.endMs = endMs
        self.kind = kind
    }

    public var durationMs: Double {
        max(0, endMs - startMs)
    }
}

public struct FocusSummaryMetrics: Equatable, Codable, Sendable {
    public let focusMs: Double
    public let distractedMs: Double
    public let interruptedMs: Double
    public let totalMs: Double
    public let longestFocusMs: Double
    public let distractionCount: Int

    public init(
        focusMs: Double,
        distractedMs: Double,
        interruptedMs: Double,
        totalMs: Double,
        longestFocusMs: Double,
        distractionCount: Int
    ) {
        self.focusMs = focusMs
        self.distractedMs = distractedMs
        self.interruptedMs = interruptedMs
        self.totalMs = totalMs
        self.longestFocusMs = longestFocusMs
        self.distractionCount = distractionCount
    }

    public var focusPercent: Int {
        guard totalMs > 1 else { return 100 }
        return Int(round(min(1.0, max(0.0, focusMs / totalMs)) * 100.0))
    }
}

public enum FocusSessionCalculator {
    public static let misTapMergeMs: Double = 3_000.0
    public static let maxEnergyBuckets: Int = 60
    public static let bucketMs: Double = 60_000.0
    public static let minBucketMs: Double = 25_000.0
    public static let minRewardFocusMs: Double = 30_000.0

    public static func applyStateTransition(
        closedSegments: [FocusSegmentSample],
        segmentStartMs: Double,
        currentKind: FocusSegmentKind,
        nextKind: FocusSegmentKind,
        nowMs: Double
    ) -> (segments: [FocusSegmentSample], nextSegmentStartMs: Double) {
        guard nextKind != currentKind else {
            return (closedSegments, segmentStartMs)
        }
        var updated = closedSegments
        var nextStart = segmentStartMs
        if (nowMs - segmentStartMs) < misTapMergeMs, let prev = updated.last, prev.kind == nextKind {
            updated.removeLast()
            nextStart = prev.startMs
        } else if nowMs > segmentStartMs {
            updated.append(FocusSegmentSample(startMs: segmentStartMs, endMs: nowMs, kind: currentKind))
            nextStart = nowMs
        }
        return (updated, nextStart)
    }

    public static func summarize(segments: [FocusSegmentSample]) -> FocusSummaryMetrics {
        var focusMs = 0.0
        var distractedMs = 0.0
        var interruptedMs = 0.0
        var longestFocusMs = 0.0
        var distractionCount = 0

        for seg in segments {
            let dur = seg.durationMs
            guard dur > 0 else { continue }
            switch seg.kind {
            case .focus:
                focusMs += dur
                if dur > longestFocusMs { longestFocusMs = dur }
            case .distracted:
                distractedMs += dur
                distractionCount += 1
            case .interrupted:
                interruptedMs += dur
            }
        }
        let totalMs = focusMs + distractedMs + interruptedMs
        return FocusSummaryMetrics(
            focusMs: focusMs,
            distractedMs: distractedMs,
            interruptedMs: interruptedMs,
            totalMs: totalMs,
            longestFocusMs: longestFocusMs,
            distractionCount: distractionCount
        )
    }

    public static func computeEnergyCells(segments: [FocusSegmentSample], totalMs: Double) -> Int {
        guard totalMs > 0 else { return 0 }
        let bucketCount = min(maxEnergyBuckets, Int(ceil(totalMs / bucketMs)))
        var earned = 0
        for idx in 0..<bucketCount {
            let bStart = Double(idx) * bucketMs
            let bEnd = min(totalMs, bStart + bucketMs)
            guard (bEnd - bStart) >= minBucketMs else { continue }
            var f = 0.0
            var d = 0.0
            var i = 0.0
            for seg in segments {
                let overlap = min(seg.endMs, bEnd) - max(seg.startMs, bStart)
                guard overlap > 0 else { continue }
                switch seg.kind {
                case .focus: f += overlap
                case .distracted: d += overlap
                case .interrupted: i += overlap
                }
            }
            if f > 0 && f >= d && f >= i {
                earned += 1
            }
        }
        return earned
    }

    public static func earnedStars(focusMs: Double) -> Int {
        guard focusMs >= minRewardFocusMs else { return 0 }
        let focusMinutesEarned = max(1, Int(round(focusMs / 60_000.0)))
        return focusMinutesEarned >= 10 ? 2 : 1
    }
}

public enum FocusRestAlarmRules {
    public static let presetMinutes: [Int] = [5, 10, 15, 20]
    public static let defaultMinutes: Int = 5
    public static let snoozeMinutes: Int = 3
    public static let minMinutes: Int = 1
    public static let maxMinutes: Int = 60
    public static let minFocusDurationForVoiceRestReminderMs: Double = 30 * 60_000.0
    public static let maxReminderRounds: Int = 3
    public static let reminderIntervalSeconds: Double = 15.0

    public static func clampedMinutes(_ raw: Int) -> Int {
        max(minMinutes, min(maxMinutes, raw))
    }

    public static func parseCustomMinutes(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else { return nil }
        guard (minMinutes...maxMinutes).contains(value) else { return nil }
        return value
    }

    public static func shouldSpeakRestReminder(focusTotalMs: Double) -> Bool {
        focusTotalMs >= minFocusDurationForVoiceRestReminderMs
    }

    public static func remainingMs(endDate: Date, now: Date) -> Double {
        max(0, endDate.timeIntervalSince(now) * 1000.0)
    }

    public static func progressFraction(totalDurationMs: Double, remainingMs: Double) -> Double {
        guard totalDurationMs > 0 else { return 1.0 }
        let elapsed = max(0, totalDurationMs - max(0, remainingMs))
        return min(1.0, max(0.0, elapsed / totalDurationMs))
    }

    public static func extendedRestWindow(
        currentEndDate: Date,
        currentTotalMs: Double,
        now: Date,
        addMinutes: Int
    ) -> (endDate: Date, totalDurationMs: Double) {
        let safeAdd = max(1, min(30, addMinutes))
        let addSeconds = Double(safeAdd) * 60.0
        let baseDate = max(currentEndDate, now)
        let maxEndDate = now.addingTimeInterval(Double(maxMinutes) * 60.0)
        let nextEnd = min(maxEndDate, baseDate.addingTimeInterval(addSeconds))
        let actualAddedMs = max(0, nextEnd.timeIntervalSince(baseDate) * 1000.0)
        let nextTotal = max(currentTotalMs + actualAddedMs, nextEnd.timeIntervalSince(now) * 1000.0)
        return (nextEnd, nextTotal)
    }
}

public enum FocusVoiceReplyContext: Equatable, Sendable {
    case postFocusRestPrompt
    case restAlarmWakeUp
}

public enum FocusVoiceReplyCommand: Equatable, Sendable {
    case startRest(minutes: Int?)
    case snoozeRest(minutes: Int?)
    case startNextFocus(minutes: Int?)
    case openLittleForest
    case dismissToDesktop
}

public enum FocusVoiceReplyParser {
    public static func parse(transcript: String, context: FocusVoiceReplyContext) -> FocusVoiceReplyCommand? {
        let normalized = normalize(transcript)
        guard !normalized.isEmpty else { return nil }

        let extractedMinutes = extractSpokenMinutes(from: normalized)
        let restMinutes = extractedMinutes.map { FocusRestAlarmRules.clampedMinutes($0) }
        let focusMinutes = extractedMinutes.map { max(1, min(120, $0)) }

        switch context {
        case .postFocusRestPrompt:
            return parsePostFocusPrompt(normalized: normalized, restMinutes: restMinutes, focusMinutes: focusMinutes)
        case .restAlarmWakeUp:
            return parseRestAlarmWakeUp(normalized: normalized, restMinutes: restMinutes, focusMinutes: focusMinutes)
        }
    }

    private static func parsePostFocusPrompt(
        normalized: String,
        restMinutes: Int?,
        focusMinutes: Int?
    ) -> FocusVoiceReplyCommand? {
        // 1. Open Little Forest
        if containsAny(normalized, ["小森林", "看小树", "喂小树", "去森林"]) {
            return .openLittleForest
        }

        // 2. Start next focus round immediately (checked before negative rest phrases like "不用休息，再来一轮")
        if containsAny(normalized, [
            "再来一轮", "下一轮", "继续学", "继续专注", "继续写",
            "直接开始", "直接再来", "马上开始", "再学一轮", "开始专注",
        ]) {
            return .startNextFocus(minutes: focusMinutes)
        }

        // 3. Explicit decline / stop studying for today (checked before positive rest because "不休息" contains "休息")
        if isDeclinePhrase(normalized) {
            return .dismissToDesktop
        }

        // 4. Rest intent (keyword, explicit minutes, or clear affirmative)
        if containsAny(normalized, [
            "休息", "歇", "休一", "休个", "定个", "定一", "闹钟",
            "喝水", "喝口水", "看远处", "活动", "放松", "玩一会",
        ]) {
            return .startRest(minutes: restMinutes)
        }

        if let restMinutes {
            return .startRest(minutes: restMinutes)
        }

        if isAffirmativePhrase(normalized) {
            return .startRest(minutes: nil)
        }

        return nil
    }

    private static func parseRestAlarmWakeUp(
        normalized: String,
        restMinutes: Int?,
        focusMinutes: Int?
    ) -> FocusVoiceReplyCommand? {
        // 1. Snooze / extend rest
        if containsAny(normalized, [
            "再歇", "再休", "多歇", "多休", "再玩", "再等", "延长",
            "多加", "再加", "等一下", "等一会", "等会", "晚点", "晚一会", "还没好", "再来几分",
        ]) {
            return .snoozeRest(minutes: restMinutes)
        }

        // 2. Decline / close alarm and return to desktop
        if containsAny(normalized, [
            "先不学", "不学了", "不想学", "不专注", "不来了", "今天就到这", "到这儿",
            "不用了", "不要了", "结束", "关掉", "关闭", "知道了", "回桌面", "算了", "先关", "停",
        ]) || exactAny(normalized, ["不", "不要", "不用", "不行"]) {
            return .dismissToDesktop
        }

        // 3. Bare duration without focus keyword usually means snooze more minutes
        if let restMinutes, !containsAny(normalized, ["专注", "学习", "写作业", "开始", "再来", "下一轮", "继续"]) {
            return .snoozeRest(minutes: restMinutes)
        }

        // 4. Return to study / start next focus round
        if containsAny(normalized, [
            "开始", "再来", "下一轮", "回来", "继续", "学习", "专注",
            "写作业", "好了", "走吧", "出发", "准备好了", "我回来",
        ]) || isAffirmativePhrase(normalized) {
            return .startNextFocus(minutes: focusMinutes)
        }

        return nil
    }

    private static func isDeclinePhrase(_ s: String) -> Bool {
        if containsAny(s, [
            "不休息", "不用休息", "不要休息", "不想休息", "不需要休息",
            "不学了", "不想学", "先不学", "今天就到这", "到这儿",
            "不用了", "不要了", "不需要", "结束", "算了", "关掉", "关闭", "回桌面", "回去",
        ]) {
            return true
        }
        return exactAny(s, ["不", "不要", "不用", "不用啦", "不要啦", "不了", "不歇", "没了", "no"])
    }

    private static func isAffirmativePhrase(_ s: String) -> Bool {
        let exactSet = [
            "要", "要的", "要呀", "要啊", "好", "好的", "好呀", "好啊", "好哒", "好吧",
            "嗯", "嗯嗯", "行", "行呀", "可以", "可以呀", "想", "对", "是的", "来吧", "ok", "yes",
        ]
        if exactAny(s, exactSet) {
            return true
        }
        return s.count <= 6 && containsAny(s, ["好的", "好呀", "好啊", "可以", "我想", "我要"])
    }

    private static func extractSpokenMinutes(from s: String) -> Int? {
        if let parsed = DabingVoiceFastPathMatcher.parseMinutes(from: s) {
            return parsed
        }
        if s.contains("一刻钟") { return 15 }
        if s.contains("两刻钟") { return 30 }
        // Bare Arabic integer (e.g. "5", "10", "15")
        if let digits = Int(s), (1...120).contains(digits) {
            return digits
        }
        // Bare short Chinese numeral (e.g. "五", "十", "十五", "二十")
        if s.count <= 3, let parsed = DabingVoiceFastPathMatcher.parseMinutes(from: "\(s)分钟") {
            return parsed
        }
        return nil
    }

    private static func normalize(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let strippedScalars = lowered.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar)
                && !CharacterSet.punctuationCharacters.contains(scalar)
                && !CharacterSet.symbols.contains(scalar)
        }
        return String(String.UnicodeScalarView(strippedScalars))
    }

    private static func containsAny(_ text: String, _ keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private static func exactAny(_ text: String, _ candidates: [String]) -> Bool {
        candidates.contains(text)
    }
}

public enum GrowthStageRules {
    public static let fruitCycleThreshold = 15

    public static func stage(forEnergy energy: Int) -> Int {
        if energy >= 300 { return 6 }
        if energy >= 230 { return 5 }
        if energy >= 150 { return 4 }
        if energy >= 80 { return 3 }
        if energy >= 30 { return 2 }
        return 1
    }

    public static func stageName(forStage stage: Int) -> String {
        switch stage {
        case 1: return "破土嫩芽"
        case 2: return "舒展小苗"
        case 3: return "枝繁小树"
        case 4: return "满树开花"
        case 5: return "青涩挂果"
        default: return "硕果成熟"
        }
    }

    public static func nextHint(forStage stage: Int) -> String {
        switch stage {
        case 1: return "舒展小苗"
        case 2: return "枝繁小树"
        case 3: return "满树开花"
        case 4: return "青涩挂果"
        case 5: return "硕果成熟"
        default: return "结出新果"
        }
    }

    public static func remainingToNext(energy: Int, fruitCycleEnergy: Int) -> Int {
        switch stage(forEnergy: energy) {
        case 1: return max(1, 30 - energy)
        case 2: return max(1, 80 - energy)
        case 3: return max(1, 150 - energy)
        case 4: return max(1, 230 - energy)
        case 5: return max(1, 300 - energy)
        default: return max(1, fruitCycleThreshold - fruitCycleEnergy)
        }
    }

    public static func stageFraction(energy: Int, fruitCycleEnergy: Int) -> Double {
        switch stage(forEnergy: energy) {
        case 1: return min(1, max(0.05, Double(energy) / 30.0))
        case 2: return min(1, max(0.05, Double(energy - 30) / 50.0))
        case 3: return min(1, max(0.05, Double(energy - 80) / 70.0))
        case 4: return min(1, max(0.05, Double(energy - 150) / 80.0))
        case 5: return min(1, max(0.05, Double(energy - 230) / 70.0))
        default: return min(1, max(0.08, Double(fruitCycleEnergy) / Double(fruitCycleThreshold)))
        }
    }
}
