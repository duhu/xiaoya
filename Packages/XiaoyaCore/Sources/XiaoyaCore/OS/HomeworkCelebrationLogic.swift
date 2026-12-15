import Foundation

// MARK: - Homework Completion Celebration & Dabing Rainbow Praise Models

public struct HomeworkCompletedTaskSummary: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let subject: String
    public let title: String
    public let estimatedMinutes: Int
    public let actualMinutes: Int

    public init(
        id: String,
        subject: String,
        title: String,
        estimatedMinutes: Int = 20,
        actualMinutes: Int = 0
    ) {
        self.id = id
        self.subject = subject
        self.title = title
        self.estimatedMinutes = max(0, estimatedMinutes)
        self.actualMinutes = max(0, actualMinutes)
    }

    public var displayLabel: String {
        let cleanSubject = HomeworkPraiseCatalog.sanitizeText(subject)
        let cleanTitle = HomeworkPraiseCatalog.sanitizeText(title)
        if cleanSubject.isEmpty { return cleanTitle }
        if cleanTitle.isEmpty { return cleanSubject }
        return "\(cleanSubject) · \(cleanTitle)"
    }
}

public enum HomeworkPraiseSource: String, Codable, Equatable, Sendable {
    case ai
    case fallback
}

public struct HomeworkPraiseRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let day: String
    public let completedAt: Date
    public let tasks: [HomeworkCompletedTaskSummary]
    public let totalEstimatedMinutes: Int
    public let totalActualMinutes: Int
    public let bonusStars: Int
    public let allDoneStars: Int
    public let earlyStars: Int
    public let deadlineTime: String
    public let isEarlyFinish: Bool
    public let dabingBonusXp: Int
    public let treeBonusEnergy: Int
    public let streakDays: Int
    public let praiseText: String
    public let praiseSource: HomeworkPraiseSource
    public let isPreview: Bool

    public init(
        day: String,
        completedAt: Date = Date(),
        tasks: [HomeworkCompletedTaskSummary],
        totalEstimatedMinutes: Int,
        totalActualMinutes: Int,
        bonusStars: Int,
        allDoneStars: Int,
        earlyStars: Int,
        deadlineTime: String,
        isEarlyFinish: Bool,
        dabingBonusXp: Int,
        treeBonusEnergy: Int,
        streakDays: Int,
        praiseText: String,
        praiseSource: HomeworkPraiseSource,
        isPreview: Bool = false
    ) {
        self.id = day
        self.day = day
        self.completedAt = completedAt
        self.tasks = tasks
        self.totalEstimatedMinutes = max(0, totalEstimatedMinutes)
        self.totalActualMinutes = max(0, totalActualMinutes)
        self.bonusStars = max(0, bonusStars)
        self.allDoneStars = max(0, allDoneStars)
        self.earlyStars = max(0, earlyStars)
        self.deadlineTime = deadlineTime
        self.isEarlyFinish = isEarlyFinish
        self.dabingBonusXp = max(0, dabingBonusXp)
        self.treeBonusEnergy = max(0, treeBonusEnergy)
        self.streakDays = max(0, streakDays)
        self.praiseText = HomeworkPraiseCatalog.sanitizeText(praiseText)
        self.praiseSource = praiseSource
        self.isPreview = isPreview
    }

    public var effectiveMinutes: Int {
        totalActualMinutes > 0 ? totalActualMinutes : totalEstimatedMinutes
    }

    public var uniqueSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for task in tasks {
            let group = HomeworkSubjectGroup.group(for: task.subject).rawValue
            if seen.insert(group).inserted {
                result.append(group)
            }
        }
        return result
    }
}

public struct HomeworkDailyBonusClaimLedger: Codable, Equatable, Sendable {
    public var claimedDabingMegaDays: Set<String>
    public var claimedTreeEnergyDays: Set<String>

    public init(
        claimedDabingMegaDays: Set<String> = [],
        claimedTreeEnergyDays: Set<String> = []
    ) {
        self.claimedDabingMegaDays = claimedDabingMegaDays
        self.claimedTreeEnergyDays = claimedTreeEnergyDays
    }

    public func hasClaimedDabingMega(on day: String) -> Bool {
        claimedDabingMegaDays.contains(day)
    }

    public func hasClaimedTreeEnergy(on day: String) -> Bool {
        claimedTreeEnergyDays.contains(day)
    }

    public mutating func markClaimed(day: String, includeDabingMega: Bool, includeTreeEnergy: Bool) {
        if includeDabingMega {
            claimedDabingMegaDays.insert(day)
        }
        if includeTreeEnergy {
            claimedTreeEnergyDays.insert(day)
        }
        prune(keepingRecentCount: 60)
    }

    private mutating func prune(keepingRecentCount limit: Int) {
        if claimedDabingMegaDays.count > limit {
            claimedDabingMegaDays = Set(claimedDabingMegaDays.sorted(by: >).prefix(limit))
        }
        if claimedTreeEnergyDays.count > limit {
            claimedTreeEnergyDays = Set(claimedTreeEnergyDays.sorted(by: >).prefix(limit))
        }
    }
}

public struct HomeworkPraiseArchiveEnvelope: Codable, Equatable, Sendable {
    public var records: [HomeworkPraiseRecord]
    public var claimLedger: HomeworkDailyBonusClaimLedger

    public init(
        records: [HomeworkPraiseRecord] = [],
        claimLedger: HomeworkDailyBonusClaimLedger = HomeworkDailyBonusClaimLedger()
    ) {
        self.records = records
        self.claimLedger = claimLedger
    }
}

public struct HomeworkCelebrationContext: Equatable, Sendable {
    public let day: String
    public let tasks: [HomeworkCompletedTaskSummary]
    public let allDoneStars: Int
    public let earlyStars: Int
    public let bonusStars: Int
    public let deadlineTime: String
    public let isEarlyFinish: Bool
    public let streakDays: Int
    public let dabingBonusXp: Int
    public let treeBonusEnergy: Int
    public let dayPeriodLabel: String
    public let isPreview: Bool

    public init(
        day: String,
        tasks: [HomeworkCompletedTaskSummary],
        allDoneStars: Int,
        earlyStars: Int,
        bonusStars: Int,
        deadlineTime: String,
        isEarlyFinish: Bool,
        streakDays: Int,
        dabingBonusXp: Int,
        treeBonusEnergy: Int,
        dayPeriodLabel: String = "今天",
        isPreview: Bool = false
    ) {
        self.day = day
        self.tasks = tasks
        self.allDoneStars = max(0, allDoneStars)
        self.earlyStars = max(0, earlyStars)
        self.bonusStars = max(0, bonusStars)
        self.deadlineTime = deadlineTime
        self.isEarlyFinish = isEarlyFinish
        self.streakDays = max(0, streakDays)
        self.dabingBonusXp = max(0, dabingBonusXp)
        self.treeBonusEnergy = max(0, treeBonusEnergy)
        self.dayPeriodLabel = dayPeriodLabel
        self.isPreview = isPreview
    }

    public var totalEstimatedMinutes: Int {
        tasks.reduce(0) { $0 + $1.estimatedMinutes }
    }

    public var totalActualMinutes: Int {
        tasks.reduce(0) { $0 + $1.actualMinutes }
    }

    public var effectiveMinutes: Int {
        totalActualMinutes > 0 ? totalActualMinutes : totalEstimatedMinutes
    }

    public var uniqueSubjects: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for task in tasks {
            let group = HomeworkSubjectGroup.group(for: task.subject).rawValue
            if seen.insert(group).inserted {
                result.append(group)
            }
        }
        return result
    }
}

// MARK: - Single-Item & All-Clear Praise Catalog + Sanitizer

public enum HomeworkPraiseCatalog {
    public static func sanitizeText(_ raw: String) -> String {
        let filteredScalars = raw.unicodeScalars.filter { scalar in
            if scalar.value == 0xFE0F || scalar.value == 0xFE0E || scalar.value == 0x200D || scalar.value == 0x20E3 {
                return false
            }
            if scalar.properties.isEmojiPresentation {
                return false
            }
            if scalar.properties.isEmoji && scalar.value > 0x00FF {
                return false
            }
            return true
        }
        var trimmed = String(String.UnicodeScalarView(filteredScalars))
        while trimmed.contains("  ") {
            trimmed = trimmed.replacingOccurrences(of: "  ", with: " ")
        }
        trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"") && trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public static func singleItemUndoBannerTitle(title: String, remainingCount: Int) -> String {
        let cleanTitle = sanitizeText(title)
        if remainingCount <= 0 {
            return "全部清空！3 秒后揭晓今日终极惊喜…"
        }
        return "已消掉「\(cleanTitle)」· 还差 \(remainingCount) 项解锁今日惊喜"
    }

    public static func singleItemShortPraise(
        subject: String,
        title: String,
        remainingCount: Int,
        variantSeed: Int
    ) -> String {
        let group = HomeworkSubjectGroup.group(for: subject)
        let cleanTitle = sanitizeText(title)
        let shortTitle = cleanTitle.count > 10 ? String(cleanTitle.prefix(10)) + "…" : cleanTitle
        let idx = abs(variantSeed)

        let openers: [String]
        switch group {
        case .math:
            openers = [
                "数学「\(shortTitle)」拿捏得稳稳的！",
                "哇，数学思路转得飞快，这一块直接消掉！",
                "逻辑小达人上线，数学积木又少一块啦！",
            ]
        case .chinese:
            openers = [
                "语文「\(shortTitle)」认认真真写完啦！",
                "字里行间都是用心，语文块块清脆消掉！",
                "语文小能手就是你，大饼给你比个大大的心！",
            ]
        case .english:
            openers = [
                "英语「\(shortTitle)」轻松拿下，超酷！",
                "小小英语达人节奏真好，积木塔又矮一截咯！",
                "英语这一项也圆满过关，继续冲呀！",
            ]
        case .other:
            openers = [
                "「\(shortTitle)」稳稳完成，行动力满分！",
                "干脆利落又搞定一项，大饼在角落为你鼓掌！",
                "这一步走得超扎实，积木又消掉一块啦！",
            ]
        }

        let opener = openers[idx % openers.count]
        if remainingCount <= 0 {
            return "\(opener) 今天的作业全部清零啦！"
        } else if remainingCount == 1 {
            return "\(opener) 就差最后 1 项，准备迎接今日终极惊喜吧！"
        } else {
            return "\(opener) 再完成 \(remainingCount) 项就能解锁今日终极惊喜！"
        }
    }

    public static func fallbackRainbowPraise(for context: HomeworkCelebrationContext) -> String {
        let count = max(1, context.tasks.count)
        let subjects = context.uniqueSubjects
        let subjectText: String = {
            switch subjects.count {
            case 0: return "今日作业"
            case 1: return "\(subjects[0])作业"
            case 2: return "\(subjects[0])和\(subjects[1])"
            default: return subjects.prefix(3).joined(separator: "、")
            }
        }()

        let mins = context.effectiveMinutes
        let leadVariants = [
            "太厉害啦小米！\(subjectText)一共 \(count) 项作业全部稳稳清零！",
            "哇塞，\(count) 项\(subjectText)积木一口气消光光，大饼为你欢呼！",
            "漂亮收官！今天 \(count) 项\(subjectText)任务全都搞定啦！",
        ]

        let seed = abs(context.day.hashValue &+ count &* 31 &+ mins &* 7)
        let lead = leadVariants[seed % leadVariants.count]

        var detailParts: [String] = []
        if context.isEarlyFinish {
            detailParts.append("\(context.deadlineTime) 前早早完成")
        } else if mins > 0 {
            detailParts.append("专注投入 \(mins) 分钟")
        }
        if context.streakDays >= 2 {
            detailParts.append("连续坚持 \(context.streakDays) 天")
        }

        let detailPrefix = detailParts.isEmpty ? "" : "\(detailParts.joined(separator: "、"))，"
        let closing = context.bonusStars > 0
            ? "\(detailPrefix)收下 \(context.bonusStars) 颗奖励星星，快去轻松玩耍吧！"
            : "\(detailPrefix)这份自律超赞，去喝口水好好放松吧！"

        return sanitizeText("\(lead)\(closing)")
    }

    public static func upsertDailyRecord(
        _ record: HomeworkPraiseRecord,
        into existing: [HomeworkPraiseRecord],
        maxDays: Int = 90
    ) -> [HomeworkPraiseRecord] {
        var next = existing.filter { $0.day != record.day }
        next.append(record)
        next.sort { lhs, rhs in
            if lhs.day != rhs.day {
                return lhs.day > rhs.day
            }
            return lhs.completedAt > rhs.completedAt
        }
        if next.count > maxDays {
            next = Array(next.prefix(maxDays))
        }
        return next
    }
}
