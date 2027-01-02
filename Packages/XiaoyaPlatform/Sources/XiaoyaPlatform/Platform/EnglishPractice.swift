import Foundation
import XiaoyaCore

public extension EnglishSessionCreateResponse {
    /// Reconcile a frozen round with personal IDs. Never match by position alone.
    func verifiedWords(requested: [String]? = nil, cards: [EnglishTrainingWordCard] = []) throws -> [EnglishWordItem] {
        let mismatch = PlatformPairingError.rejected(
            code: "ENGLISH_SESSION_MISMATCH",
            message: "场次词表与所选单词不一致，请刷新后重试。"
        )
        let ids = session.wordIds
        guard !session.id.isEmpty, !ids.isEmpty, session.totalCount == ids.count,
              Set(ids).count == ids.count, !ids.contains(""), words.count == ids.count else { throw mismatch }
        var byID: [String: EnglishWordItem] = [:]
        for word in words {
            guard byID.updateValue(word, forKey: word.id) == nil else { throw mismatch }
        }
        let ordered = try ids.map { id in
            guard let word = byID[id] else { throw mismatch }
            return word
        }
        guard let requested else { return ordered }
        guard requested.count == ids.count, Set(requested).count == ids.count else { throw mismatch }
        let normalized = Dictionary(grouping: ordered, by: { $0.normalizedWord.lowercased() })
        let selected = Dictionary(grouping: cards, by: \.id)
        var matched: Set<String> = []
        for source in requested {
            let name = selected[source]?.first?.normalizedWord.lowercased()
            let target: String
            if let mapped = wordIdMap?[source] {
                target = mapped
            } else if byID[source] != nil {
                target = source
            } else if wordIdMap == nil, let name, !name.isEmpty, let matches = normalized[name], matches.count == 1 {
                target = matches[0].id
            } else {
                throw mismatch
            }
            guard let word = byID[target], name == nil || name == word.normalizedWord.lowercased(),
                  matched.insert(target).inserted else { throw mismatch }
        }
        return ordered
    }
}

public extension EnglishTodaySnapshot {
    /// Older servers expose recurring plans separately, without the per-session IDs.
    /// The server resolves those IDs from planId on creation.
    var availableActivities: [EnglishStudyActivity] {
        var activities = studyActivities ?? calendarToday?.studyActivities ?? []
        guard includesLegacyPlanActivities != true else { return activities }
        var represented = Set(activities.compactMap(\.planId))
        for plan in todayPlans {
            guard plan.planKind == "recurring", plan.status == "active", plan.completedToday != true,
                  !plan.id.isEmpty, let matched = plan.matchedCount, matched > 0, plan.dailyCount > 0,
                  represented.insert(plan.id).inserted else { continue }
            let count = min(40, matched, plan.dailyCount)
            activities.append(EnglishStudyActivity(
                stepKey: "legacy-plan:" + plan.id, mode: "dictation", sessionKind: "dictation_daily",
                planId: plan.id, reviewPlanId: nil, promptMode: plan.promptMode, title: plan.title,
                subtitle: "周期默写", status: "pending", totalCount: count, completedCount: 0,
                remainingCount: count, newCount: 0, reviewCount: 0, wrongCount: 0,
                fourSkillsCount: count, threeSkillsCount: 0, wordIds: [], remainingWordIds: [],
                previewWords: plan.previewWords ?? []
            ))
        }
        return activities
    }

    var availableSummary: EnglishStudySummary? {
        let summary = studySummary ?? calendarToday?.studySummary
        let activities = availableActivities
        guard activities.contains(where: \.usesLegacyPlanQueue) else { return summary }
        let done = activities.filter(\.isCompleted).count
        return EnglishStudySummary(totalSteps: activities.count, completedSteps: done,
                                   pendingSteps: activities.count - done, allCompleted: false)
    }
}

public extension EnglishStudyActivity {
    var usesLegacyPlanQueue: Bool { planId != nil && stepKey.hasPrefix("legacy-plan:") && wordIds.isEmpty }
    var canLaunch: Bool { usesLegacyPlanQueue || !launchWordIds.isEmpty }
    var isPlan: Bool { planId != nil || reviewPlanId != nil }
    var isPaperDictation: Bool {
        mode == "dictation" && sessionKind != "quick_zh" && sessionKind != "quick_en"
    }
    var launchWordIds: [String] {
        let pending = isCompleted ? wordIds : remainingWordIds
        // Keep the three paper warm-ups on the same batch boundaries as dictation.
        let paired = ["en_to_zh", "zh_to_en", "listen_to_zh"].contains(stepKey)
        return Array(pending.prefix(isPaperDictation || mode == "recognition" || paired ? 40 : 200))
    }
}

/// Tracks today's completed study words locally so the completion screen can
/// immediately offer the next pending item even before server refresh finishes.
public struct EnglishTodayActivityProgress: Equatable, Sendable {
    public private(set) var completedWordsByStep: [String: Set<String>] = [:]
    public private(set) var completedLegacySteps: Set<String> = []

    public init() {}

    public mutating func recordCompleted(stepKey: String, wordIds: [String], usesLegacyPlanQueue: Bool) {
        if usesLegacyPlanQueue {
            completedLegacySteps.insert(stepKey)
        } else if !wordIds.isEmpty {
            completedWordsByStep[stepKey, default: []].formUnion(wordIds)
        }
    }

    public func isLocallyFinished(_ activity: EnglishStudyActivity) -> Bool {
        if activity.isCompleted { return true }
        if activity.usesLegacyPlanQueue {
            return completedLegacySteps.contains(activity.stepKey)
        }
        guard let done = completedWordsByStep[activity.stepKey], !done.isEmpty else { return false }
        let remaining = activity.remainingWordIds
        return !remaining.isEmpty && remaining.allSatisfy { done.contains($0) }
    }

    public func hasStaleOverlap(_ activity: EnglishStudyActivity) -> Bool {
        guard !activity.isCompleted, !activity.usesLegacyPlanQueue,
              let done = completedWordsByStep[activity.stepKey], !done.isEmpty else { return false }
        return activity.remainingWordIds.contains { done.contains($0) }
    }

    public func nextPendingActivity(
        in activities: [EnglishStudyActivity],
        after currentStepKey: String?
    ) -> EnglishStudyActivity? {
        func isEligible(_ activity: EnglishStudyActivity) -> Bool {
            guard activity.canLaunch, !isLocallyFinished(activity) else { return false }
            // Avoid re-launching a multi-batch step before server refresh strips completed IDs.
            if hasStaleOverlap(activity) { return false }
            return true
        }

        guard let currentStepKey,
              let currentIndex = activities.firstIndex(where: { $0.stepKey == currentStepKey }) else {
            return activities.first(where: isEligible)
        }

        if isEligible(activities[currentIndex]) {
            return activities[currentIndex]
        }
        if currentIndex + 1 < activities.count,
           let after = activities[(currentIndex + 1)...].first(where: isEligible) {
            return after
        }
        if currentIndex > 0,
           let before = activities[..<currentIndex].first(where: isEligible) {
            return before
        }
        return nil
    }
}

public extension EnglishDictationAIGradeResponse {
    /// Keep unknown answers undecided even on older servers without needsReview.
    func decisions(for targets: [EnglishDictationAIGradeTarget], pageCount expected: Int) -> [String: EnglishDictationAIGradeItem] {
        guard pageCount == expected else { return [:] }
        let grouped = Dictionary(grouping: items, by: \.id)
        var valid: [String: EnglishDictationAIGradeItem] = [:]
        for target in targets {
            guard let group = grouped[target.id], group.count == 1, let item = group.first,
                  item.word.caseInsensitiveCompare(target.word) == .orderedSame,
                  item.isWrong != nil, item.needsReview != true, item.errorType != "needs_review",
                  item.pageIndex.map({ (0..<expected).contains($0) }) ?? (expected == 1),
                  item.errorType == "missing"
                    ? (item.isWrong == true && item.needsReview == false)
                    : !item.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { continue }
            valid[item.id] = item
        }
        return valid
    }
}

/// Only explicitly advanced questions are eligible for checking or auto-grading.
public struct EnglishDictationDraft: Sendable {
    public private(set) var attempted: Set<String> = []
    public private(set) var skipped: Set<String> = []
    public private(set) var results: [String: String] = [:]
    private var automatic: Set<String> = []

    public init() {}

    public mutating func advance(_ id: String, skipped: Bool) {
        attempted.insert(id)
        if skipped {
            self.skipped.insert(id)
            results[id] = "wrong"
        }
    }

    public mutating func mark(_ id: String, wrong: Bool) {
        guard attempted.contains(id) else { return }
        automatic.remove(id)
        skipped.remove(id)
        results[id] = wrong ? "wrong" : "correct"
    }

    public mutating func clearSuggestions() {
        for id in automatic { results[id] = nil }
        automatic.removeAll()
    }

    public mutating func applySuggestions(_ suggestions: [String: EnglishDictationAIGradeItem]) {
        clearSuggestions()
        for (id, item) in suggestions where attempted.contains(id) && results[id] == nil {
            guard let wrong = item.isWrong, item.needsReview != true else { continue }
            automatic.insert(id)
            results[id] = wrong ? "wrong" : "correct"
        }
    }

    public func answers(for ids: [String]) -> [EnglishSessionSubmitItem]? {
        guard !ids.isEmpty, attempted == Set(ids), ids.count == attempted.count, ids.count == results.count else { return nil }
        return ids.compactMap { id in
            results[id].map { EnglishSessionSubmitItem(wordId: id, result: $0) }
        }
    }
}

/// Pure helper for building a wrong-only re-dictation session after grading finishes.
public enum EnglishWrongDictationRetryHelper {
    public static let retrySuffix = " · 只默错词"

    public static func retryTitle(from originalTitle: String) -> String {
        let trimmed = originalTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "纸上默写\(retrySuffix)" }
        if trimmed.hasSuffix(retrySuffix) {
            return trimmed
        }
        return trimmed + retrySuffix
    }

    public static func orderedUniqueWordIds(from words: [EnglishWordItem]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for word in words {
            let trimmed = word.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            ordered.append(trimmed)
        }
        return ordered
    }
}
