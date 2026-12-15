import Foundation
import Testing
@testable import XiaoyaCore

struct HomeworkCelebrationLogicTests {
    @Test func sanitizeTextStripsEmojiAndOuterQuotes() {
        let dirty = "\"太棒啦🎉✨！小米今天超厉害🐶❤️  \""
        let cleaned = HomeworkPraiseCatalog.sanitizeText(dirty)
        #expect(cleaned == "太棒啦！小米今天超厉害")
        #expect(!cleaned.contains("🎉"))
        #expect(!cleaned.contains("🐶"))
    }

    @Test func singleItemPraiseIncludesRemainingCountAndVaries() {
        let p0 = HomeworkPraiseCatalog.singleItemShortPraise(
            subject: "数学",
            title: "口算 20 题",
            remainingCount: 3,
            variantSeed: 0
        )
        let p1 = HomeworkPraiseCatalog.singleItemShortPraise(
            subject: "数学",
            title: "口算 20 题",
            remainingCount: 3,
            variantSeed: 1
        )
        let pLast = HomeworkPraiseCatalog.singleItemShortPraise(
            subject: "语文",
            title: "背诵古诗",
            remainingCount: 1,
            variantSeed: 2
        )

        #expect(p0 != p1)
        #expect(p0.contains("3 项"))
        #expect(pLast.contains("最后 1 项"))
    }

    @Test func fallbackRainbowPraiseIncludesContextAndIsEmojiFree() {
        let ctx = HomeworkCelebrationContext(
            day: "2026-12-15",
            tasks: [
                HomeworkCompletedTaskSummary(id: "1", subject: "数学", title: "口算 20 题", estimatedMinutes: 15, actualMinutes: 14),
                HomeworkCompletedTaskSummary(id: "2", subject: "语文", title: "抄写词语两遍", estimatedMinutes: 20, actualMinutes: 18),
            ],
            allDoneStars: 2,
            earlyStars: 1,
            bonusStars: 3,
            deadlineTime: "21:00",
            isEarlyFinish: true,
            streakDays: 4,
            dabingBonusXp: 20,
            treeBonusEnergy: 5,
            dayPeriodLabel: "晚上"
        )
        let text = HomeworkPraiseCatalog.fallbackRainbowPraise(for: ctx)
        #expect(text.contains("2 项"))
        #expect(text.contains("21:00"))
        #expect(text.contains("3 颗奖励星星"))
        #expect(text.count <= 90)
        #expect(text == HomeworkPraiseCatalog.sanitizeText(text))
    }

    @Test func upsertDailyRecordReplacesSameDayAndSortsNewestFirst() {
        let r1 = HomeworkPraiseRecord(
            day: "2026-12-14",
            completedAt: Date(timeIntervalSince1970: 1000),
            tasks: [HomeworkCompletedTaskSummary(id: "a", subject: "数学", title: "口算")],
            totalEstimatedMinutes: 15,
            totalActualMinutes: 12,
            bonusStars: 2,
            allDoneStars: 2,
            earlyStars: 0,
            deadlineTime: "21:00",
            isEarlyFinish: false,
            dabingBonusXp: 20,
            treeBonusEnergy: 5,
            streakDays: 1,
            praiseText: "昨天真棒",
            praiseSource: .fallback
        )
        let r2 = HomeworkPraiseRecord(
            day: "2026-12-15",
            completedAt: Date(timeIntervalSince1970: 2000),
            tasks: [HomeworkCompletedTaskSummary(id: "b", subject: "语文", title: "默写")],
            totalEstimatedMinutes: 20,
            totalActualMinutes: 15,
            bonusStars: 3,
            allDoneStars: 2,
            earlyStars: 1,
            deadlineTime: "21:00",
            isEarlyFinish: true,
            dabingBonusXp: 20,
            treeBonusEnergy: 5,
            streakDays: 2,
            praiseText: "今天第一轮真棒",
            praiseSource: .ai
        )
        let r2Updated = HomeworkPraiseRecord(
            day: "2026-12-15",
            completedAt: Date(timeIntervalSince1970: 3000),
            tasks: [
                HomeworkCompletedTaskSummary(id: "b", subject: "语文", title: "默写"),
                HomeworkCompletedTaskSummary(id: "c", subject: "英语", title: "跟读"),
            ],
            totalEstimatedMinutes: 35,
            totalActualMinutes: 28,
            bonusStars: 3,
            allDoneStars: 2,
            earlyStars: 1,
            deadlineTime: "21:00",
            isEarlyFinish: true,
            dabingBonusXp: 0,
            treeBonusEnergy: 0,
            streakDays: 2,
            praiseText: "补完英语也清零啦",
            praiseSource: .ai
        )

        var list = HomeworkPraiseCatalog.upsertDailyRecord(r1, into: [])
        list = HomeworkPraiseCatalog.upsertDailyRecord(r2, into: list)
        list = HomeworkPraiseCatalog.upsertDailyRecord(r2Updated, into: list)

        #expect(list.count == 2)
        #expect(list[0].day == "2026-12-15")
        #expect(list[0].tasks.count == 2)
        #expect(list[0].praiseText == "补完英语也清零啦")
        #expect(list[1].day == "2026-12-14")
    }

    @Test func dailyBonusClaimLedgerPreventsSameDayDoubleClaim() {
        var ledger = HomeworkDailyBonusClaimLedger()
        #expect(!ledger.hasClaimedDabingMega(on: "2026-12-15"))
        #expect(!ledger.hasClaimedTreeEnergy(on: "2026-12-15"))

        ledger.markClaimed(day: "2026-12-15", includeDabingMega: true, includeTreeEnergy: true)
        #expect(ledger.hasClaimedDabingMega(on: "2026-12-15"))
        #expect(ledger.hasClaimedTreeEnergy(on: "2026-12-15"))
        #expect(!ledger.hasClaimedDabingMega(on: "2026-12-16"))
    }

    @Test func archiveEnvelopeRoundTripsCleanly() throws {
        var ledger = HomeworkDailyBonusClaimLedger()
        ledger.markClaimed(day: "2026-12-15", includeDabingMega: true, includeTreeEnergy: true)
        let record = HomeworkPraiseRecord(
            day: "2026-12-15",
            completedAt: Date(timeIntervalSince1970: 1_765_770_000),
            tasks: [HomeworkCompletedTaskSummary(id: "t1", subject: "数学", title: "口算 20 题", estimatedMinutes: 15, actualMinutes: 12)],
            totalEstimatedMinutes: 15,
            totalActualMinutes: 12,
            bonusStars: 3,
            allDoneStars: 2,
            earlyStars: 1,
            deadlineTime: "21:00",
            isEarlyFinish: true,
            dabingBonusXp: 20,
            treeBonusEnergy: 5,
            streakDays: 3,
            praiseText: "太棒啦小米！",
            praiseSource: .ai
        )
        let envelope = HomeworkPraiseArchiveEnvelope(records: [record], claimLedger: ledger)
        let data = try JSONEncoder().encode(envelope)
        let decoded = try JSONDecoder().decode(HomeworkPraiseArchiveEnvelope.self, from: data)
        #expect(decoded == envelope)
    }
}
