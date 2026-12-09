import Foundation

public enum CalibrationStatus: Equatable, Sendable {
    case calibrating(currentAnchors: Int, requiredAnchors: Int)
    case ready(anchorCount: Int)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

public struct HandwritingWeeklySummary: Equatable, Sendable {
    public let checkCount: Int
    public let averageTotal: Double
    public let dimensionAverages: [HandwritingDimension: Double]
    public let lowestDimension: HandwritingDimension
    public let needsMethodSwitch: Bool
    public let recommendedRemedy: String

    public init(
        checkCount: Int,
        averageTotal: Double,
        dimensionAverages: [HandwritingDimension: Double],
        lowestDimension: HandwritingDimension,
        needsMethodSwitch: Bool,
        recommendedRemedy: String
    ) {
        self.checkCount = checkCount
        self.averageTotal = averageTotal
        self.dimensionAverages = dimensionAverages
        self.lowestDimension = lowestDimension
        self.needsMethodSwitch = needsMethodSwitch
        self.recommendedRemedy = recommendedRemedy
    }
}

/// Pure scoring, 3-week goal pacing (12 -> 22.5), Sunday weekly rollup, and cross-day fix-char resolver.
public enum HandwritingScoringEngine {
    /// Averages effective final totals when multiple checks are recorded on the same day.
    public static func dailyEffectiveScore(checksOnDay: [HandwritingCheckRecord]) -> Double? {
        guard !checksOnDay.isEmpty else { return nil }
        let sum = checksOnDay.reduce(0.0) { $0 + Double($1.effectiveScores.total) }
        return (sum / Double(checksOnDay.count) * 10.0).rounded() / 10.0
    }

    /// Computes linear weekly milestone targets (e.g., 12.0 -> [15.5, 19.0, 22.5] over 3 weeks).
    public static func weeklyMilestones(goal: HandwritingGoalConfig = HandwritingGoalConfig()) -> [Double] {
        let delta = goal.targetScore - goal.startScore
        return (1...goal.weeks).map { week in
            let raw = goal.startScore + delta * (Double(week) / Double(goal.weeks))
            return (raw * 10.0).rounded() / 10.0
        }
    }

    /// Computes Sunday 10-minute weekly averages, identifies the single lowest dimension to focus on next week,
    /// and flags `needsMethodSwitch` when the same dimension stays lowest for 2 consecutive weeks.
    public static func summarizeWeek(
        checks: [HandwritingCheckRecord],
        previousWeekLowest: HandwritingDimension?,
        customRemedies: [HandwritingDimension: String] = [:]
    ) -> HandwritingWeeklySummary? {
        guard !checks.isEmpty else { return nil }
        let count = Double(checks.count)
        let avgTotal = (checks.reduce(0.0) { $0 + Double($1.effectiveScores.total) } / count * 10.0).rounded() / 10.0

        var dimAvgs: [HandwritingDimension: Double] = [:]
        for dim in HandwritingDimension.allCases {
            let sum = checks.reduce(0.0) { $0 + Double($1.effectiveScores.score(for: dim)) }
            dimAvgs[dim] = (sum / count * 100.0).rounded() / 100.0
        }

        // Deterministic tie-break follows the standard 5-item rubric order (占格 -> 字距 -> 结构 -> 主笔 -> 涂改).
        let lowest = HandwritingDimension.allCases.min { lhs, rhs in
            let lVal = dimAvgs[lhs] ?? 5.0
            let rVal = dimAvgs[rhs] ?? 5.0
            if lVal != rVal { return lVal < rVal }
            return false
        } ?? .grid

        let switchMethod = (previousWeekLowest == lowest)
        let remedy = customRemedies[lowest]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalRemedy = (remedy?.isEmpty == false) ? remedy! : lowest.defaultRemedy

        return HandwritingWeeklySummary(
            checkCount: checks.count,
            averageTotal: avgTotal,
            dimensionAverages: dimAvgs,
            lowestDimension: lowest,
            needsMethodSwitch: switchMethod,
            recommendedRemedy: finalRemedy
        )
    }

    /// Resolves the "yesterday's 1 fix char" card for today's kid home screen:
    /// prefers parent-reviewed fix char over kid draft, and collapses cleanly when no unpracticed fix exists.
    public static func resolveYesterdayFix(
        historyBeforeToday: [HandwritingCheckRecord],
        practicedRecordIds: Set<String>
    ) -> (recordId: String, fixChar: HandwritingFixChar)? {
        let sorted = historyBeforeToday.sorted { $0.checkDay > $1.checkDay }
        for record in sorted {
            guard !practicedRecordIds.contains(record.id),
                  let fix = record.effectiveFixChar,
                  !fix.char.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            return (record.id, fix)
        }
        return nil
    }

    public static func calibrationStatus(
        anchorCount: Int,
        goal: HandwritingGoalConfig = HandwritingGoalConfig()
    ) -> CalibrationStatus {
        let safeCount = max(0, anchorCount)
        if safeCount >= goal.calibrationMinAnchors {
            return .ready(anchorCount: safeCount)
        }
        return .calibrating(currentAnchors: safeCount, requiredAnchors: goal.calibrationMinAnchors)
    }
}
