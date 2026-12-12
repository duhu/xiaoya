import Foundation

/// Canonical 4-bucket subject grouping for homework display and sorting:
/// 数学 → 语文 → 英语 → 其他 (legacy subjects such as 阅读 / 科学 fall into 其他).
public enum HomeworkSubjectGroup: String, CaseIterable, Equatable, Hashable, Sendable {
    case math = "数学"
    case chinese = "语文"
    case english = "英语"
    case other = "其他"

    public static func group(for subject: String) -> HomeworkSubjectGroup {
        switch subject.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "数学":
            return .math
        case "语文":
            return .chinese
        case "英语":
            return .english
        default:
            return .other
        }
    }

    public var sortOrder: Int {
        switch self {
        case .math:
            return 0
        case .chinese:
            return 1
        case .english:
            return 2
        case .other:
            return 3
        }
    }

    /// Collapses legacy subjects (`阅读`, `科学`) into the canonical 4-bucket group (`其他`),
    /// preserving the stripped legacy subject prefix in `title` if `title` does not already contain it.
    public static func canonicalizeEntry(subject: String, title: String) -> (subject: String, title: String) {
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let canonical = group(for: trimmedSubject).rawValue
        guard (trimmedSubject == "阅读" || trimmedSubject == "科学"),
              canonical == HomeworkSubjectGroup.other.rawValue,
              !trimmedTitle.isEmpty,
              !trimmedTitle.contains(trimmedSubject) else {
            return (canonical, trimmedTitle)
        }
        let prefixed = "\(trimmedSubject)\(trimmedTitle)"
        return (canonical, String(prefixed.unicodeScalars.prefix(120)))
    }
}

/// 40+10 homework duration estimate: every full 40 minutes of work followed by
/// additional work inserts a 10-minute rest break.
public struct HomeworkDurationEstimate: Equatable, Sendable {
    public let workMinutes: Int
    public let restMinutes: Int
    public let totalMinutes: Int

    public init(workMinutes: Int, restMinutes: Int, totalMinutes: Int) {
        self.workMinutes = workMinutes
        self.restMinutes = restMinutes
        self.totalMinutes = totalMinutes
    }

    public static func estimate(workMinutes: Int) -> HomeworkDurationEstimate {
        guard workMinutes > 0 else {
            return HomeworkDurationEstimate(workMinutes: 0, restMinutes: 0, totalMinutes: 0)
        }
        let rest = ((workMinutes - 1) / 40) * 10
        return HomeworkDurationEstimate(
            workMinutes: workMinutes,
            restMinutes: rest,
            totalMinutes: workMinutes + rest
        )
    }

    public var formattedChineseDuration: String {
        let clamped = max(0, totalMinutes)
        if clamped == 0 {
            return "0 分钟"
        }
        let hours = clamped / 60
        let minutes = clamped % 60
        if hours > 0, minutes > 0 {
            return "\(hours) 小时 \(minutes) 分钟"
        }
        if hours > 0 {
            return "\(hours) 小时"
        }
        return "\(minutes) 分钟"
    }
}

/// Evaluates whether today's required remaining homework can comfortably finish
/// before the configured bedtime/deadline (default 21:00).
public enum HomeworkDeadlineTensionStatus: Equatable, Sendable {
    case relaxed
    case tight(remainingBufferMinutes: Int, estimatedFinishHHMM: String)
    case overdue(overByMinutes: Int, estimatedFinishHHMM: String)

    public static let defaultDeadlineMinutesOfDay = 21 * 60

    public var shouldAlertUrgent: Bool {
        switch self {
        case .relaxed:
            return false
        case .tight, .overdue:
            return true
        }
    }

    public static func evaluateTension(
        nowMinutesOfDay: Int,
        deadlineHHMM: String,
        requiredWorkMinutes: Int,
        leadBufferMinutes: Int = 60
    ) -> HomeworkDeadlineTensionStatus {
        guard requiredWorkMinutes > 0 else {
            return .relaxed
        }
        let deadline = parseMinutesOfDay(deadlineHHMM) ?? defaultDeadlineMinutesOfDay
        let est = HomeworkDurationEstimate.estimate(workMinutes: requiredWorkMinutes)
        let finish = nowMinutesOfDay + est.totalMinutes
        let finishHHMM = formatHHMM(minutesOfDay: finish)
        let safeLeadBuffer = max(0, leadBufferMinutes)

        if finish > deadline {
            return .overdue(
                overByMinutes: finish - deadline,
                estimatedFinishHHMM: finishHHMM
            )
        }
        if finish >= deadline - safeLeadBuffer {
            return .tight(
                remainingBufferMinutes: max(0, deadline - finish),
                estimatedFinishHHMM: finishHHMM
            )
        }
        return .relaxed
    }

    public static func parseMinutesOfDay(_ hhmm: String) -> Int? {
        let trimmed = hhmm.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]) else {
            return nil
        }
        if hour == 24 && minute == 0 {
            return 24 * 60
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        return hour * 60 + minute
    }

    public static func formatHHMM(minutesOfDay: Int) -> String {
        let dayMinutes = 24 * 60
        let normalized = ((minutesOfDay % dayMinutes) + dayMinutes) % dayMinutes
        let hour = normalized / 60
        let minute = normalized % 60
        return String(format: "%02d:%02d", hour, minute)
    }
}
