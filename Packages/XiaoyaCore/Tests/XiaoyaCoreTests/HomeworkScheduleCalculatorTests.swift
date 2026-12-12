import Foundation
import Testing
@testable import XiaoyaCore

@Suite("Homework Schedule Calculator Pure Logic")
struct HomeworkScheduleCalculatorTests {
    @Test("HomeworkSubjectGroup maps canonical and legacy subjects and orders 数学 -> 语文 -> 英语 -> 其他")
    func subjectGroupingAndOrdering() {
        #expect(HomeworkSubjectGroup.group(for: "数学") == .math)
        #expect(HomeworkSubjectGroup.group(for: "语文") == .chinese)
        #expect(HomeworkSubjectGroup.group(for: "英语") == .english)
        #expect(HomeworkSubjectGroup.group(for: "阅读") == .other)
        #expect(HomeworkSubjectGroup.group(for: "科学") == .other)
        #expect(HomeworkSubjectGroup.group(for: "其他") == .other)
        #expect(HomeworkSubjectGroup.group(for: "美术") == .other)
        #expect(HomeworkSubjectGroup.group(for: "  数学  ") == .math)

        #expect(HomeworkSubjectGroup.math.sortOrder == 0)
        #expect(HomeworkSubjectGroup.chinese.sortOrder == 1)
        #expect(HomeworkSubjectGroup.english.sortOrder == 2)
        #expect(HomeworkSubjectGroup.other.sortOrder == 3)

        let unsorted: [HomeworkSubjectGroup] = [.other, .english, .chinese, .math]
        let sorted = unsorted.sorted { $0.sortOrder < $1.sortOrder }
        #expect(sorted == [.math, .chinese, .english, .other])
        #expect(sorted.map(\.rawValue) == ["数学", "语文", "英语", "其他"])
    }

    @Test("HomeworkSubjectGroup.canonicalizeEntry preserves stripped 阅读/科学 prefix when collapsing to 其他")
    func canonicalizeLegacySubjectsPreservesPrefix() throws {
        let readingParsed = try #require(DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("阅读课外书 30分钟"))
        let readingCanon = HomeworkSubjectGroup.canonicalizeEntry(
            subject: readingParsed.subject,
            title: readingParsed.title
        )
        #expect(readingCanon.subject == "其他")
        #expect(readingCanon.title == "阅读课外书")

        let scienceParsed = try #require(DabingVoiceFastPathMatcher.parseSpokenHomeworkEntry("科学观察植物发芽"))
        let scienceCanon = HomeworkSubjectGroup.canonicalizeEntry(
            subject: scienceParsed.subject,
            title: scienceParsed.title
        )
        #expect(scienceCanon.subject == "其他")
        #expect(scienceCanon.title == "科学观察植物发芽")

        // Already contains the subject word -> do not duplicate
        let alreadyReading = HomeworkSubjectGroup.canonicalizeEntry(subject: "阅读", title: "自由阅读课外书")
        #expect(alreadyReading.subject == "其他")
        #expect(alreadyReading.title == "自由阅读课外书")

        // Canonical subject -> unchanged
        let mathCanon = HomeworkSubjectGroup.canonicalizeEntry(subject: "数学", title: "口算 20 题")
        #expect(mathCanon.subject == "数学")
        #expect(mathCanon.title == "口算 20 题")
    }

    @Test("HomeworkDurationEstimate applies 40+10 rest rule and Chinese formatting across boundaries")
    func durationEstimate40Plus10() {
        let zero = HomeworkDurationEstimate.estimate(workMinutes: 0)
        #expect(zero == HomeworkDurationEstimate(workMinutes: 0, restMinutes: 0, totalMinutes: 0))
        #expect(zero.formattedChineseDuration == "0 分钟")

        let negative = HomeworkDurationEstimate.estimate(workMinutes: -15)
        #expect(negative == zero)

        let m35 = HomeworkDurationEstimate.estimate(workMinutes: 35)
        #expect(m35 == HomeworkDurationEstimate(workMinutes: 35, restMinutes: 0, totalMinutes: 35))
        #expect(m35.formattedChineseDuration == "35 分钟")

        let m40 = HomeworkDurationEstimate.estimate(workMinutes: 40)
        #expect(m40 == HomeworkDurationEstimate(workMinutes: 40, restMinutes: 0, totalMinutes: 40))
        #expect(m40.formattedChineseDuration == "40 分钟")

        let m41 = HomeworkDurationEstimate.estimate(workMinutes: 41)
        #expect(m41 == HomeworkDurationEstimate(workMinutes: 41, restMinutes: 10, totalMinutes: 51))
        #expect(m41.formattedChineseDuration == "51 分钟")

        let m45 = HomeworkDurationEstimate.estimate(workMinutes: 45)
        #expect(m45 == HomeworkDurationEstimate(workMinutes: 45, restMinutes: 10, totalMinutes: 55))
        #expect(m45.formattedChineseDuration == "55 分钟")

        let m50 = HomeworkDurationEstimate.estimate(workMinutes: 50)
        #expect(m50 == HomeworkDurationEstimate(workMinutes: 50, restMinutes: 10, totalMinutes: 60))
        #expect(m50.formattedChineseDuration == "1 小时")

        let m80 = HomeworkDurationEstimate.estimate(workMinutes: 80)
        #expect(m80 == HomeworkDurationEstimate(workMinutes: 80, restMinutes: 10, totalMinutes: 90))
        #expect(m80.formattedChineseDuration == "1 小时 30 分钟")

        let m81 = HomeworkDurationEstimate.estimate(workMinutes: 81)
        #expect(m81 == HomeworkDurationEstimate(workMinutes: 81, restMinutes: 20, totalMinutes: 101))
        #expect(m81.formattedChineseDuration == "1 小时 41 分钟")

        let m90 = HomeworkDurationEstimate.estimate(workMinutes: 90)
        #expect(m90 == HomeworkDurationEstimate(workMinutes: 90, restMinutes: 20, totalMinutes: 110))
        #expect(m90.formattedChineseDuration == "1 小时 50 分钟")

        let m120 = HomeworkDurationEstimate.estimate(workMinutes: 120)
        #expect(m120 == HomeworkDurationEstimate(workMinutes: 120, restMinutes: 20, totalMinutes: 140))
        #expect(m120.formattedChineseDuration == "2 小时 20 分钟")
    }

    @Test("HomeworkDeadlineTensionStatus evaluates relaxed, tight, and overdue states against 21:00")
    func deadlineTensionEvaluation() {
        // 18:00 + 80m work (+10m rest = 90m) -> 19:30, 90m buffer before 21:00 -> relaxed
        let relaxed = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 18 * 60,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 80
        )
        #expect(relaxed == .relaxed)
        #expect(!relaxed.shouldAlertUrgent)

        // 18:30 + 90m -> 20:00, exactly 60m buffer (== leadBufferMinutes) -> tight
        let boundaryTight = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 18 * 60 + 30,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 80
        )
        #expect(boundaryTight == .tight(remainingBufferMinutes: 60, estimatedFinishHHMM: "20:00"))
        #expect(boundaryTight.shouldAlertUrgent)

        // 18:40 + 90m -> 20:10, 50m buffer (< 60m) -> tight
        let tight = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 18 * 60 + 40,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 80
        )
        #expect(tight == .tight(remainingBufferMinutes: 50, estimatedFinishHHMM: "20:10"))
        #expect(tight.shouldAlertUrgent)

        // 19:30 + 90m -> 21:00, 0m buffer -> still tight (not overdue)
        let exactDeadline = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 19 * 60 + 30,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 80
        )
        #expect(exactDeadline == .tight(remainingBufferMinutes: 0, estimatedFinishHHMM: "21:00"))
        #expect(exactDeadline.shouldAlertUrgent)

        // 19:50 + 90m -> 21:20, 20m past 21:00 -> overdue
        let overdue = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 19 * 60 + 50,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 80
        )
        #expect(overdue == .overdue(overByMinutes: 20, estimatedFinishHHMM: "21:20"))
        #expect(overdue.shouldAlertUrgent)
    }

    @Test("HomeworkDeadlineTensionStatus handles zero work, invalid deadline fallback, and midnight wrap")
    func deadlineTensionEdgeCases() {
        let noWork = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 22 * 60,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 0
        )
        #expect(noWork == .relaxed)
        #expect(!noWork.shouldAlertUrgent)

        // Invalid deadline string falls back to 21:00 (1260m)
        let fallback = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 19 * 60 + 50,
            deadlineHHMM: "not-a-time",
            requiredWorkMinutes: 80
        )
        #expect(fallback == .overdue(overByMinutes: 20, estimatedFinishHHMM: "21:20"))

        // Past midnight wraps cleanly to 00:xx
        let pastMidnight = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: 23 * 60 + 30,
            deadlineHHMM: "21:00",
            requiredWorkMinutes: 45
        )
        // 23:30 (1410) + 55m (45 work + 10 rest) = 1465 -> 00:25, over 1260 by 205m
        #expect(pastMidnight == .overdue(overByMinutes: 205, estimatedFinishHHMM: "00:25"))
    }
}
