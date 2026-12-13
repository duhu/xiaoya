import Foundation

public enum PlatformHomeworkStatus: String, Codable, Equatable, Sendable {
    case pending, completed, missed, archived
}

public enum PlatformHomeworkPlanKind: String, Codable, Equatable, Sendable {
    case once, daily, weekly
}

public enum PlatformHomeworkActionKind: String, Codable, Equatable, Sendable {
    case focus
    case chineseDictation = "chinese_dictation"
    case chineseReading = "chinese_reading"
}

public struct PlatformHomeworkTask: Codable, Identifiable, Equatable, Sendable {
    public typealias Status = PlatformHomeworkStatus

    public static let subjects = ["语文", "数学", "英语", "阅读", "科学", "其他"]
    public static let defaultEstimatedMinutes = 20
    public static let presetEstimatedMinutes = [10, 15, 20, 25, 30, 45]

    public let id: String
    public let subject: String
    public let title: String
    public let assignedDate: String?
    public let estimatedMinutes: Int
    public let status: PlatformHomeworkStatus
    public let revision: Int
    public let actualMinutes: Int
    public let planId: String?
    public let planKind: PlatformHomeworkPlanKind
    public let weekKey: String?
    public let weekSlot: Int?
    public let weekTotalSlots: Int?
    public let dueDate: String?
    public let deferredFromDate: String?
    public let deferCount: Int
    public let missedAt: Int?
    public let actionKind: PlatformHomeworkActionKind

    public init(
        id: String,
        subject: String,
        title: String,
        assignedDate: String?,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        status: PlatformHomeworkStatus,
        revision: Int,
        actualMinutes: Int = 0,
        planId: String? = nil,
        planKind: PlatformHomeworkPlanKind = .once,
        weekKey: String? = nil,
        weekSlot: Int? = nil,
        weekTotalSlots: Int? = nil,
        dueDate: String? = nil,
        deferredFromDate: String? = nil,
        deferCount: Int = 0,
        missedAt: Int? = nil,
        actionKind: PlatformHomeworkActionKind? = nil
    ) {
        self.id = id
        self.subject = subject
        self.title = title
        self.assignedDate = assignedDate
        self.estimatedMinutes = Self.clampedEstimatedMinutes(estimatedMinutes)
        self.status = status
        self.revision = revision
        self.actualMinutes = max(0, actualMinutes)
        self.planId = planId
        self.planKind = planKind
        self.weekKey = weekKey
        self.weekSlot = weekSlot
        self.weekTotalSlots = weekTotalSlots
        self.dueDate = dueDate
        self.deferredFromDate = deferredFromDate
        self.deferCount = max(0, deferCount)
        self.missedAt = missedAt
        self.actionKind = actionKind ?? Self.inferredActionKind(for: id)
    }

    private enum CodingKeys: String, CodingKey {
        case id, subject, title, assignedDate, estimatedMinutes, status, revision
        case actualMinutes, planId, planKind, weekKey, weekSlot, weekTotalSlots
        case dueDate, deferredFromDate, deferCount, missedAt, actionKind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.subject = try container.decode(String.self, forKey: .subject)
        self.title = try container.decode(String.self, forKey: .title)
        self.assignedDate = try container.decodeIfPresent(String.self, forKey: .assignedDate)
        let rawMinutes = try container.decodeIfPresent(Int.self, forKey: .estimatedMinutes)
        self.estimatedMinutes = Self.clampedEstimatedMinutes(rawMinutes ?? Self.defaultEstimatedMinutes)
        self.status = try container.decode(PlatformHomeworkStatus.self, forKey: .status)
        self.revision = try container.decode(Int.self, forKey: .revision)
        self.actualMinutes = max(0, try container.decodeIfPresent(Int.self, forKey: .actualMinutes) ?? 0)
        self.planId = try container.decodeIfPresent(String.self, forKey: .planId)
        if let rawKind = try container.decodeIfPresent(String.self, forKey: .planKind) {
            self.planKind = PlatformHomeworkPlanKind(rawValue: rawKind) ?? .once
        } else {
            self.planKind = .once
        }
        self.weekKey = try container.decodeIfPresent(String.self, forKey: .weekKey)
        self.weekSlot = try container.decodeIfPresent(Int.self, forKey: .weekSlot)
        self.weekTotalSlots = try container.decodeIfPresent(Int.self, forKey: .weekTotalSlots)
        self.dueDate = try container.decodeIfPresent(String.self, forKey: .dueDate)
        self.deferredFromDate = try container.decodeIfPresent(String.self, forKey: .deferredFromDate)
        self.deferCount = max(0, try container.decodeIfPresent(Int.self, forKey: .deferCount) ?? 0)
        self.missedAt = try container.decodeIfPresent(Int.self, forKey: .missedAt)
        if let rawActionKind = try container.decodeIfPresent(String.self, forKey: .actionKind),
           let parsed = PlatformHomeworkActionKind(rawValue: rawActionKind) {
            self.actionKind = parsed
        } else {
            self.actionKind = Self.inferredActionKind(for: self.id)
        }
    }

    public static func inferredActionKind(for taskId: String) -> PlatformHomeworkActionKind {
        if taskId.hasPrefix("dictation-plan-") {
            return .chineseDictation
        }
        if taskId.hasPrefix("reading-plan-") {
            return .chineseReading
        }
        return .focus
    }

    public static func clampedEstimatedMinutes(_ minutes: Int) -> Int {
        min(180, max(5, minutes))
    }

    public static func localDay(_ date: Date = .now) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

public struct PlatformHomeworkSummary: Codable, Equatable, Sendable {
    public let pendingCount: Int
    public let completedCount: Int
    public let missedCount: Int
    public let pendingWorkMinutes: Int
    public let pendingRestMinutes: Int
    public let pendingTotalMinutes: Int
    public let todayRequiredPendingMinutes: Int
    public let todayRequiredRestMinutes: Int
    public let todayRequiredTotalMinutes: Int
    public let deadlineTime: String
    public let dailyBonusStars: Int
    public let earlyBonusStars: Int
    public let dailyBonusGranted: Bool
    public let earlyBonusGranted: Bool
    public let canDeferToday: Bool

    public init(
        pendingCount: Int = 0,
        completedCount: Int = 0,
        missedCount: Int = 0,
        pendingWorkMinutes: Int = 0,
        pendingRestMinutes: Int = 0,
        pendingTotalMinutes: Int = 0,
        todayRequiredPendingMinutes: Int = 0,
        todayRequiredRestMinutes: Int = 0,
        todayRequiredTotalMinutes: Int = 0,
        deadlineTime: String = "21:00",
        dailyBonusStars: Int = 0,
        earlyBonusStars: Int = 0,
        dailyBonusGranted: Bool = false,
        earlyBonusGranted: Bool = false,
        canDeferToday: Bool = false
    ) {
        self.pendingCount = pendingCount
        self.completedCount = completedCount
        self.missedCount = missedCount
        self.pendingWorkMinutes = pendingWorkMinutes
        self.pendingRestMinutes = pendingRestMinutes
        self.pendingTotalMinutes = pendingTotalMinutes
        self.todayRequiredPendingMinutes = todayRequiredPendingMinutes
        self.todayRequiredRestMinutes = todayRequiredRestMinutes
        self.todayRequiredTotalMinutes = todayRequiredTotalMinutes
        self.deadlineTime = deadlineTime
        self.dailyBonusStars = dailyBonusStars
        self.earlyBonusStars = earlyBonusStars
        self.dailyBonusGranted = dailyBonusGranted
        self.earlyBonusGranted = earlyBonusGranted
        self.canDeferToday = canDeferToday
    }

    private enum CodingKeys: String, CodingKey {
        case pendingCount, completedCount, missedCount
        case pendingWorkMinutes, pendingRestMinutes, pendingTotalMinutes
        case todayRequiredPendingMinutes, todayRequiredRestMinutes, todayRequiredTotalMinutes
        case deadlineTime, dailyBonusStars, earlyBonusStars
        case dailyBonusGranted, earlyBonusGranted, canDeferToday
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.pendingCount = try container.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0
        self.completedCount = try container.decodeIfPresent(Int.self, forKey: .completedCount) ?? 0
        self.missedCount = try container.decodeIfPresent(Int.self, forKey: .missedCount) ?? 0
        self.pendingWorkMinutes = try container.decodeIfPresent(Int.self, forKey: .pendingWorkMinutes) ?? 0
        self.pendingRestMinutes = try container.decodeIfPresent(Int.self, forKey: .pendingRestMinutes) ?? 0
        self.pendingTotalMinutes = try container.decodeIfPresent(Int.self, forKey: .pendingTotalMinutes) ?? 0
        self.todayRequiredPendingMinutes = try container.decodeIfPresent(Int.self, forKey: .todayRequiredPendingMinutes) ?? 0
        self.todayRequiredRestMinutes = try container.decodeIfPresent(Int.self, forKey: .todayRequiredRestMinutes) ?? 0
        self.todayRequiredTotalMinutes = try container.decodeIfPresent(Int.self, forKey: .todayRequiredTotalMinutes) ?? 0
        self.deadlineTime = try container.decodeIfPresent(String.self, forKey: .deadlineTime) ?? "21:00"
        self.dailyBonusStars = try container.decodeIfPresent(Int.self, forKey: .dailyBonusStars) ?? 0
        self.earlyBonusStars = try container.decodeIfPresent(Int.self, forKey: .earlyBonusStars) ?? 0
        self.dailyBonusGranted = try container.decodeIfPresent(Bool.self, forKey: .dailyBonusGranted) ?? false
        self.earlyBonusGranted = try container.decodeIfPresent(Bool.self, forKey: .earlyBonusGranted) ?? false
        self.canDeferToday = try container.decodeIfPresent(Bool.self, forKey: .canDeferToday) ?? false
    }
}

public struct PlatformHomeworkBonusGranted: Codable, Equatable, Sendable {
    public let allDoneStars: Int
    public let earlyStars: Int
    public let totalBonusStars: Int
    public let deadlineTime: String

    public init(
        allDoneStars: Int = 0,
        earlyStars: Int = 0,
        totalBonusStars: Int = 0,
        deadlineTime: String = "21:00"
    ) {
        self.allDoneStars = allDoneStars
        self.earlyStars = earlyStars
        self.totalBonusStars = totalBonusStars
        self.deadlineTime = deadlineTime
    }

    private enum CodingKeys: String, CodingKey {
        case allDoneStars, earlyStars, totalBonusStars, deadlineTime
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.allDoneStars = try container.decodeIfPresent(Int.self, forKey: .allDoneStars) ?? 0
        self.earlyStars = try container.decodeIfPresent(Int.self, forKey: .earlyStars) ?? 0
        self.totalBonusStars = try container.decodeIfPresent(Int.self, forKey: .totalBonusStars) ?? 0
        self.deadlineTime = try container.decodeIfPresent(String.self, forKey: .deadlineTime) ?? "21:00"
    }
}

public struct PlatformHomeworkDay: Codable, Equatable, Sendable {
    public let date: String
    public let tasks: [PlatformHomeworkTask]
    public let summary: PlatformHomeworkSummary?

    public init(
        date: String,
        tasks: [PlatformHomeworkTask],
        summary: PlatformHomeworkSummary? = nil
    ) {
        self.date = date
        self.tasks = tasks
        self.summary = summary
    }
}

public typealias PlatformHomeworkListResponse = PlatformHomeworkDay

public struct PlatformHomeworkCompleteResponse: Decodable, Equatable, Sendable {
    public let task: PlatformHomeworkTask
    public let bonusGranted: PlatformHomeworkBonusGranted?

    public init(
        task: PlatformHomeworkTask,
        bonusGranted: PlatformHomeworkBonusGranted? = nil
    ) {
        self.task = task
        self.bonusGranted = bonusGranted
    }

    private enum CodingKeys: String, CodingKey {
        case task, bonusGranted
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.task) {
            self.task = try container.decode(PlatformHomeworkTask.self, forKey: .task)
        } else {
            self.task = try PlatformHomeworkTask(from: decoder)
        }
        self.bonusGranted = try container.decodeIfPresent(PlatformHomeworkBonusGranted.self, forKey: .bonusGranted)
    }
}

public struct PlatformHomeworkFocusRecordResponse: Decodable, Equatable, Sendable {
    public let task: PlatformHomeworkTask
    public let recorded: Bool

    public init(task: PlatformHomeworkTask, recorded: Bool) {
        self.task = task
        self.recorded = recorded
    }

    private enum CodingKeys: String, CodingKey {
        case task, recorded
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.task) {
            self.task = try container.decode(PlatformHomeworkTask.self, forKey: .task)
        } else {
            self.task = try PlatformHomeworkTask(from: decoder)
        }
        self.recorded = try container.decodeIfPresent(Bool.self, forKey: .recorded) ?? true
    }
}
