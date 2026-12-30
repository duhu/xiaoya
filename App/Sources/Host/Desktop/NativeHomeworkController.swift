import Combine
import Foundation
import XiaoyaCore
import XiaoyaPlatform

struct HomeworkUndoBanner: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let remainingCount: Int

    init(id: String, title: String, remainingCount: Int = 0) {
        self.id = id
        self.title = title
        self.remainingCount = max(0, remainingCount)
    }
}

struct HomeworkBatchEntry: Sendable {
    let id: String
    let title: String
    let subject: String
    let estimatedMinutes: Int
    let planKind: PlatformHomeworkPlanKind
    let weekdays: [Int]?
    let weeklyCount: Int?

    init(
        id: String,
        title: String,
        subject: String,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        planKind: PlatformHomeworkPlanKind = .once,
        weekdays: [Int]? = nil,
        weeklyCount: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.subject = subject
        self.estimatedMinutes = estimatedMinutes
        self.planKind = planKind
        self.weekdays = weekdays
        self.weeklyCount = weeklyCount
    }
}

@MainActor
final class NativeHomeworkController: ObservableObject {
    static let undoWindowNanoseconds: UInt64 = 3_000_000_000

    @Published private(set) var scope: PlatformGrowthScope?
    @Published private(set) var isAvailable = false
    @Published private(set) var items: [PlatformHomeworkTask] = []
    @Published private(set) var summary: PlatformHomeworkSummary?
    @Published private(set) var tensionStatus: HomeworkDeadlineTensionStatus = .relaxed
    @Published private(set) var latestInsertedID: String?
    @Published private(set) var pendingUndo: HomeworkUndoBanner?
    @Published private(set) var isApplyingRollover = false
    @Published private var dismissedRolloverKey: String?
    @Published private var completing: Set<String> = []
    @Published private var deferredCompletions: Set<String> = []
    @Published private var deferring: Set<String> = []

    var onItemCompletedBonus: ((PlatformHomeworkBonusGranted) -> Void)?
    var onLastItemPendingScheduled: (([HomeworkCompletedTaskSummary], PlatformHomeworkSummary?) -> Void)?
    var onPendingCompletionUndone: (() -> Void)?
    var onItemCommitted: ((PlatformHomeworkTask, Int) -> Void)?
    var onAllClearedCommitted: (([HomeworkCompletedTaskSummary], PlatformHomeworkBonusGranted?, PlatformHomeworkSummary?) -> Void)?
    var onExternalAllCleared: (([HomeworkCompletedTaskSummary], PlatformHomeworkSummary?) -> Void)?
    var onUrgentTensionAlert: ((String) -> Bool)?
    var onStatusNotice: ((String) -> Void)?

    private let pairing: PlatformPairingClient
    private var polling: Task<Void, Never>?
    private var tensionMonitorTask: Task<Void, Never>?
    private var deferredTasks: [String: Task<Void, Never>] = [:]
    private var inFlightFocusRecordTasks: [String: Task<Void, Never>] = [:]
    private var inFlightFocusRecordTokens: [String: UUID] = [:]
    private var day = PlatformHomeworkTask.localDay()
    private var mutationVersion = 0
    private var refreshVersion = 0
    private var revealTask: Task<Void, Never>?
    private var revealGeneration = 0
    private var pendingRevealQueue: [PlatformHomeworkTask] = []
    private var isStagedRevealing = false
    private var needsRefreshAfterReveal = false
    private var lastUrgentAlertDay: String?
    private var lastUrgentAlertAt: Date?
    private var urgentAlertCountToday = 0

    init(pairing: PlatformPairingClient) {
        self.pairing = pairing
    }

    var paperTasks: [HomeworkMotionPreviewState.Sample] {
        let canDeferToday = summary?.canDeferToday ?? (Calendar.current.component(.weekday, from: Date()) != 1)
        let indexed: [(order: Int, index: Int, sample: HomeworkMotionPreviewState.Sample)] = items.enumerated().compactMap { idx, task in
            guard task.status == .pending,
                  !completing.contains(task.id),
                  !deferredCompletions.contains(task.id),
                  !deferring.contains(task.id) else { return nil }
            let sample = HomeworkMotionPreviewState.Sample(
                id: task.id,
                subject: task.subject,
                body: task.title,
                estimatedMinutes: task.estimatedMinutes,
                actualMinutes: task.actualMinutes,
                planKind: task.planKind,
                weekSlot: task.weekSlot,
                weekTotalSlots: task.weekTotalSlots,
                deferredFromDate: task.deferredFromDate,
                deferCount: task.deferCount,
                canDefer: task.planKind != .weekly && canDeferToday,
                actionKind: task.actionKind
            )
            return (
                order: HomeworkSubjectGroup.group(for: task.subject).sortOrder,
                index: idx,
                sample: sample
            )
        }
        return indexed
            .sorted { lhs, rhs in
                if lhs.order != rhs.order {
                    return lhs.order < rhs.order
                }
                return lhs.index < rhs.index
            }
            .map(\.sample)
    }

    var activeRolloverPrompt: PlatformHomeworkRolloverPrompt? {
        guard let prompt = summary?.rolloverPrompt, prompt.needed else { return nil }
        let key = "\(day)|\(prompt.firstPendingDay ?? "")"
        if dismissedRolloverKey == key { return nil }
        return prompt
    }

    var undoableRollover: PlatformHomeworkRolloverRecord? {
        guard let record = summary?.lastRollover, record.canUndo else { return nil }
        return record
    }

    func dismissRolloverPrompt() {
        guard let prompt = summary?.rolloverPrompt else { return }
        dismissedRolloverKey = "\(day)|\(prompt.firstPendingDay ?? "")"
    }

    func confirmRolloverShift(
        onCompleted: (@MainActor () -> Void)? = nil,
        onError: @escaping @MainActor (String) -> Void
    ) {
        guard let scope, !isApplyingRollover else { return }
        isApplyingRollover = true
        let targetDay = PlatformHomeworkTask.localDay()
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isApplyingRollover = false }
            do {
                let res = try await self.pairing.confirmHomeworkRollover(day: targetDay, scope: scope)
                guard !Task.isCancelled, self.scope == scope else { return }
                self.mutationVersion += 1
                self.day = targetDay
                self.items = res.tasks
                self.summary = res.summary
                self.dismissedRolloverKey = nil
                self.evaluateDeadlineTensionIfNeeded()
                let delta = res.rollover?.deltaDays ?? 0
                self.onStatusNotice?(
                    res.alreadyApplied
                        ? "今日后续计划已顺延，先完成保留任务吧"
                        : "已保留第 1 天任务，后续计划顺延 \(max(1, delta)) 天"
                )
                onCompleted?()
            } catch {
                guard !Task.isCancelled, self.scope == scope else { return }
                onError(error.localizedDescription)
                await self.refresh()
            }
        }
    }

    func undoRolloverShift(
        onCompleted: (@MainActor () -> Void)? = nil,
        onError: @escaping @MainActor (String) -> Void
    ) {
        guard let scope, !isApplyingRollover else { return }
        isApplyingRollover = true
        let targetDay = PlatformHomeworkTask.localDay()
        let rolloverId = summary?.lastRollover?.id
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isApplyingRollover = false }
            do {
                let res = try await self.pairing.undoHomeworkRollover(
                    day: targetDay,
                    rolloverId: rolloverId,
                    scope: scope
                )
                guard !Task.isCancelled, self.scope == scope else { return }
                self.mutationVersion += 1
                self.day = targetDay
                self.items = res.tasks
                self.summary = res.summary
                self.dismissedRolloverKey = nil
                self.evaluateDeadlineTensionIfNeeded()
                self.onStatusNotice?("已撤销本次顺延，所有作业与计划恢复原状")
                onCompleted?()
            } catch {
                guard !Task.isCancelled, self.scope == scope else { return }
                onError(error.localizedDescription)
                await self.refresh()
            }
        }
    }

    func isTaskPending(id: String) -> Bool {
        items.contains { $0.id == id && $0.status == .pending }
            && !completing.contains(id)
            && !deferredCompletions.contains(id)
            && !deferring.contains(id)
    }

    func setScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        polling?.cancel()
        polling = nil
        tensionMonitorTask?.cancel()
        tensionMonitorTask = nil
        for task in inFlightFocusRecordTasks.values {
            task.cancel()
        }
        inFlightFocusRecordTasks.removeAll()
        inFlightFocusRecordTokens.removeAll()
        resetStagedReveal()
        cancelAllDeferredCompletions()
        self.scope = scope
        isAvailable = false
        items = []
        summary = nil
        dismissedRolloverKey = nil
        isApplyingRollover = false
        tensionStatus = .relaxed
        completing = []
        deferring = []
        latestInsertedID = nil
        lastUrgentAlertDay = nil
        lastUrgentAlertAt = nil
        urgentAlertCountToday = 0
        mutationVersion += 1
        guard scope != nil else { return }
        polling = Task { [weak self] in
            while !Task.isCancelled && self != nil {
                await self?.refresh()
                do {
                    try await Task.sleep(for: .seconds(12))
                } catch {
                    return
                }
            }
        }
        tensionMonitorTask = Task { [weak self] in
            while !Task.isCancelled && self != nil {
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                self?.evaluateDeadlineTensionIfNeeded()
            }
        }
    }

    func refresh() async {
        guard let scope, !isStagedRevealing else { return }
        let currentDay = PlatformHomeworkTask.localDay()
        if currentDay != day {
            cancelAllDeferredCompletions()
            day = currentDay
            items = []
            summary = nil
            deferring = []
            tensionStatus = .relaxed
            latestInsertedID = nil
        }
        let version = mutationVersion
        refreshVersion += 1
        let readVersion = refreshVersion
        do {
            let result = try await pairing.fetchHomework(day: currentDay, scope: scope)
            guard !Task.isCancelled, self.scope == scope, day == currentDay, mutationVersion == version,
                  refreshVersion == readVersion,
                  result.date == currentDay else { return }
            let wasAvailableSameDay = isAvailable && day == currentDay
            let previousPendingCount = items.filter { $0.status == .pending }.count
            if let newest = result.tasks.first, !items.contains(where: { $0.id == newest.id }) {
                latestInsertedID = newest.id
            }
            items = result.tasks
            summary = result.summary
            isAvailable = true
            evaluateDeadlineTensionIfNeeded()
            let nextPendingCount = items.filter { $0.status == .pending }.count
            let completedSummaries = todayCompletedTaskSummaries()
            if wasAvailableSameDay,
               previousPendingCount > 0,
               nextPendingCount == 0,
               !completedSummaries.isEmpty,
               completing.isEmpty,
               deferredCompletions.isEmpty {
                onExternalAllCleared?(completedSummaries, result.summary)
            }
        } catch let PlatformPairingError.rejected(code, _) where code == "NOT_FOUND" {
            guard !Task.isCancelled, self.scope == scope, refreshVersion == readVersion else { return }
            isAvailable = false
            items = []
            summary = nil
            tensionStatus = .relaxed
        } catch {
            // Keep the last successful snapshot for this family and day during a transient disconnect.
        }
    }

    func add(
        id: String,
        title: String,
        subject: String,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes,
        planKind: PlatformHomeworkPlanKind = .once,
        weekdays: [Int]? = nil,
        weeklyCount: Int? = nil
    ) async throws {
        guard let scope else { throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。") }
        let assignedDay = PlatformHomeworkTask.localDay()
        let saved = try await pairing.addHomework(
            id: id,
            title: title,
            subject: subject,
            day: assignedDay,
            estimatedMinutes: estimatedMinutes,
            planKind: planKind,
            weekdays: weekdays,
            weeklyCount: weeklyCount,
            scope: scope
        )
        guard self.scope == scope else { throw CancellationError() }
        mutationVersion += 1
        let currentDay = PlatformHomeworkTask.localDay()
        if day != currentDay {
            cancelAllDeferredCompletions()
            day = currentDay
            items = []
            summary = nil
            deferring = []
            latestInsertedID = nil
        }
        let isSyntheticFallback = Self.isSyntheticPlanFallback(saved)
        if planKind == .once && !isSyntheticFallback {
            if saved.assignedDate == day {
                items.removeAll { $0.id == saved.id }
                items.insert(saved, at: 0)
                latestInsertedID = saved.id
            }
            evaluateDeadlineTensionIfNeeded()
        } else {
            await refresh()
            if planKind != .once && isSyntheticFallback {
                onStatusNotice?(Self.recurringDeferredNotice(for: [planKind]))
            }
        }
    }

    /// Saves a batch of homework entries to the platform first, then drops them onto the desktop
    /// tower one-by-one with a staggered delay after the composer closes so the child can watch
    /// each wooden block land in sequence.
    /// Returns the IDs that were saved successfully (if a later item fails, caller can keep unsaved ones).
    func addBatch(
        _ entries: [HomeworkBatchEntry],
        onItemSaved: (@MainActor (String) -> Void)? = nil,
        onAllSaved: @escaping @MainActor () -> Void
    ) async throws -> Set<String> {
        guard let scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        guard !entries.isEmpty else { return [] }

        let assignedDay = PlatformHomeworkTask.localDay()
        var savedPairs: [(entry: HomeworkBatchEntry, saved: PlatformHomeworkTask)] = []
        var savedIDs: Set<String> = []
        var firstError: Error?

        for entry in entries {
            do {
                let saved = try await pairing.addHomework(
                    id: entry.id,
                    title: entry.title,
                    subject: entry.subject,
                    day: assignedDay,
                    estimatedMinutes: entry.estimatedMinutes,
                    planKind: entry.planKind,
                    weekdays: entry.weekdays,
                    weeklyCount: entry.weeklyCount,
                    scope: scope
                )
                guard self.scope == scope else { throw CancellationError() }
                savedPairs.append((entry: entry, saved: saved))
                savedIDs.insert(entry.id)
                onItemSaved?(entry.id)
            } catch {
                firstError = error
                break
            }
        }

        if !savedPairs.isEmpty {
            mutationVersion += 1
            let currentDay = PlatformHomeworkTask.localDay()
            if day != currentDay {
                resetStagedReveal()
                cancelAllDeferredCompletions()
                day = currentDay
                items = []
                summary = nil
                deferring = []
                latestInsertedID = nil
            }
            let immediateTodayTasks = savedPairs.compactMap { pair -> PlatformHomeworkTask? in
                guard pair.entry.planKind == .once,
                      !Self.isSyntheticPlanFallback(pair.saved),
                      pair.saved.assignedDate == day else {
                    return nil
                }
                return pair.saved
            }
            let hasRecurringOrSynthetic = savedPairs.contains { pair in
                pair.entry.planKind != .once || Self.isSyntheticPlanFallback(pair.saved)
            }
            let unmaterializedRecurringKinds = savedPairs.compactMap { pair -> PlatformHomeworkPlanKind? in
                guard pair.entry.planKind != .once, Self.isSyntheticPlanFallback(pair.saved) else {
                    return nil
                }
                return pair.entry.planKind
            }
            if firstError == nil {
                onAllSaved()
            }
            if !immediateTodayTasks.isEmpty {
                stageDropReveal(
                    immediateTodayTasks,
                    for: scope,
                    targetDay: currentDay,
                    refreshAfterReveal: hasRecurringOrSynthetic
                )
            } else if hasRecurringOrSynthetic {
                await refresh()
            }
            if !unmaterializedRecurringKinds.isEmpty {
                onStatusNotice?(Self.recurringDeferredNotice(for: unmaterializedRecurringKinds))
            }
        } else if firstError == nil {
            onAllSaved()
        }

        if let firstError {
            throw firstError
        }
        return savedIDs
    }

    private static func isSyntheticPlanFallback(_ task: PlatformHomeworkTask) -> Bool {
        task.assignedDate == nil || task.id == task.planId
    }

    private static func recurringDeferredNotice(for kinds: [PlatformHomeworkPlanKind]) -> String {
        let unique = Set(kinds)
        if unique == [.daily] {
            return "已创建每日计划，将于下一个排课日自动出现"
        }
        if unique == [.weekly] {
            return "已创建每周计划，将于排课周期内自动出现"
        }
        return "已创建重复作业计划，将于下一个排课日自动出现"
    }

    private func resetStagedReveal() {
        revealGeneration &+= 1
        revealTask?.cancel()
        revealTask = nil
        pendingRevealQueue.removeAll()
        isStagedRevealing = false
        needsRefreshAfterReveal = false
    }

    private func stageDropReveal(
        _ tasks: [PlatformHomeworkTask],
        for scope: PlatformGrowthScope,
        targetDay: String,
        refreshAfterReveal: Bool
    ) {
        if refreshAfterReveal {
            needsRefreshAfterReveal = true
        }
        for task in tasks {
            pendingRevealQueue.removeAll { $0.id == task.id }
            pendingRevealQueue.append(task)
        }
        guard revealTask == nil else { return }

        revealGeneration &+= 1
        let gen = revealGeneration
        isStagedRevealing = true
        revealTask = Task { @MainActor [weak self] in
            // Brief initial pause so the composer sheet finishes dismissing before blocks rain in.
            try? await Task.sleep(for: .milliseconds(220))
            while !Task.isCancelled, let self, self.scope == scope, self.day == targetDay {
                guard !self.pendingRevealQueue.isEmpty else { break }
                let saved = self.pendingRevealQueue.removeFirst()
                self.mutationVersion += 1
                self.items.removeAll { $0.id == saved.id }
                self.items.insert(saved, at: 0)
                self.latestInsertedID = saved.id
                self.evaluateDeadlineTensionIfNeeded()
                if !self.pendingRevealQueue.isEmpty {
                    try? await Task.sleep(for: .milliseconds(190))
                }
            }
            guard let self else { return }
            if self.scope != scope || self.day != targetDay {
                self.pendingRevealQueue.removeAll()
            }
            let shouldRefresh = self.needsRefreshAfterReveal && !Task.isCancelled && self.scope == scope
            if self.revealGeneration == gen {
                self.isStagedRevealing = false
                self.needsRefreshAfterReveal = false
                self.revealTask = nil
            }
            if shouldRefresh {
                await self.refresh()
            }
        }
    }

    /// Defers the platform completion write for 3 seconds so an accidental tap can be undone cleanly
    /// without creating duplicate writes or premature rewards.
    func scheduleComplete(id: String, reportFailure: @escaping (String) -> Void) {
        guard let task = items.first(where: { $0.id == id && $0.status == .pending }),
              !completing.contains(id),
              !deferredCompletions.contains(id),
              !deferring.contains(id) else { return }

        guard !["dictation-plan-", "reading-plan-", "english-plan-", "handwriting-check-"].contains(where: id.hasPrefix) else {
            reportFailure("请在学习模块完成练习，线下完成请家长确认")
            return
        }

        // Commit any earlier deferred item immediately so at most one undoable item is pending at a time.
        flushPendingDeferredCompletions(reportFailure: reportFailure)

        let remainingAfter = paperTasks.filter { $0.id != id }.count
        deferredCompletions.insert(id)
        pendingUndo = HomeworkUndoBanner(id: id, title: task.title, remainingCount: remainingAfter)
        evaluateDeadlineTensionIfNeeded()
        if remainingAfter == 0 {
            let summaries = todayCompletedTaskSummaries(includingPendingTask: task)
            onLastItemPendingScheduled?(summaries, summary)
        }
        deferredTasks[id]?.cancel()
        deferredTasks[id] = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.undoWindowNanoseconds)
            } catch {
                return
            }
            guard let self, self.deferredCompletions.remove(id) != nil else { return }
            self.deferredTasks.removeValue(forKey: id)
            if self.pendingUndo?.id == id {
                self.pendingUndo = nil
            }
            self.complete(id: id, reportFailure: reportFailure)
        }
    }

    private func flushPendingDeferredCompletions(reportFailure: @escaping (String) -> Void) {
        let pendingIds = Array(deferredCompletions)
        for pendingId in pendingIds {
            deferredTasks[pendingId]?.cancel()
            deferredTasks.removeValue(forKey: pendingId)
            deferredCompletions.remove(pendingId)
            complete(id: pendingId, reportFailure: reportFailure)
        }
        pendingUndo = nil
    }

    func undoPendingComplete() {
        guard let banner = pendingUndo else { return }
        deferredTasks[banner.id]?.cancel()
        deferredTasks.removeValue(forKey: banner.id)
        deferredCompletions.remove(banner.id)
        pendingUndo = nil
        evaluateDeadlineTensionIfNeeded()
        onPendingCompletionUndone?()
    }

    func complete(id: String, reportFailure: @escaping (String) -> Void) {
        guard let scope,
              items.contains(where: { $0.id == id && $0.status == .pending }),
              completing.insert(id).inserted else { return }
        evaluateDeadlineTensionIfNeeded()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let pendingFocus = self.inFlightFocusRecordTasks[id] {
                await pendingFocus.value
            }
            guard self.scope == scope else {
                self.completing.remove(id)
                return
            }
            guard let task = self.items.first(where: { $0.id == id && $0.status == .pending }) else {
                self.completing.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                return
            }
            do {
                let response = try await self.pairing.completeHomeworkWithBonus(
                    id: task.id,
                    revision: task.revision,
                    actualMinutes: task.actualMinutes > 0 ? task.actualMinutes : nil,
                    scope: scope
                )
                guard self.scope == scope else { return }
                self.mutationVersion += 1
                if let index = self.items.firstIndex(where: { $0.id == id }) {
                    self.items[index] = response.task
                }
                self.completing.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                let remainingPendingCount = self.items.filter {
                    $0.status == .pending && !self.deferring.contains($0.id)
                }.count
                if let bonus = response.bonusGranted, bonus.totalBonusStars > 0 {
                    self.onItemCompletedBonus?(bonus)
                }
                if remainingPendingCount == 0 {
                    self.onAllClearedCommitted?(
                        self.todayCompletedTaskSummaries(),
                        response.bonusGranted,
                        self.summary
                    )
                } else {
                    self.onItemCommitted?(response.task, remainingPendingCount)
                }
                await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                await self.refresh()
            } catch {
                guard self.scope == scope else { return }
                self.completing.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                reportFailure(error.localizedDescription)
                await self.refresh()
            }
        }
    }

    func deferToTomorrow(id: String, onError: @escaping (String) -> Void) {
        guard let scope,
              items.contains(where: { $0.id == id && $0.status == .pending }),
              !completing.contains(id),
              !deferredCompletions.contains(id),
              deferring.insert(id).inserted else { return }
        evaluateDeadlineTensionIfNeeded()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let pendingFocus = self.inFlightFocusRecordTasks[id] {
                await pendingFocus.value
            }
            guard self.scope == scope else {
                self.deferring.remove(id)
                return
            }
            guard let task = self.items.first(where: { $0.id == id && $0.status == .pending }) else {
                self.deferring.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                return
            }
            do {
                _ = try await self.pairing.deferHomework(id: task.id, revision: task.revision, scope: scope)
                guard self.scope == scope else { return }
                self.mutationVersion += 1
                self.items.removeAll { $0.id == id }
                self.deferring.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                await self.refresh()
            } catch {
                guard self.scope == scope else { return }
                self.deferring.remove(id)
                self.evaluateDeadlineTensionIfNeeded()
                onError(error.localizedDescription)
                await self.refresh()
            }
        }
    }

    func update(
        id: String,
        title: String,
        subject: String,
        estimatedMinutes: Int
    ) async throws {
        guard let scope else {
            throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。")
        }
        if let pendingFocus = inFlightFocusRecordTasks[id] {
            await pendingFocus.value
        }
        guard self.scope == scope else { throw CancellationError() }
        guard let task = items.first(where: { $0.id == id && $0.status == .pending }) else {
            await refresh()
            throw PlatformPairingError.rejected(code: "HOMEWORK_NOT_FOUND", message: "这项作业已不在待办中，已为你刷新。")
        }
        guard !completing.contains(id), !deferredCompletions.contains(id), !deferring.contains(id) else {
            throw PlatformPairingError.rejected(code: "HOMEWORK_BUSY", message: "这项作业正在处理中，请稍后再试。")
        }
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(120))
        guard !cleanTitle.isEmpty else {
            throw PlatformPairingError.rejected(code: "INVALID_HOMEWORK", message: "请填写作业内容。")
        }
        let trimmedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedSubject = PlatformHomeworkTask.subjects.contains(trimmedSubject)
            ? trimmedSubject
            : HomeworkSubjectGroup.group(for: trimmedSubject).rawValue
        let safeMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(estimatedMinutes)
        if cleanTitle == task.title,
           normalizedSubject == task.subject,
           safeMinutes == task.estimatedMinutes {
            return
        }
        do {
            let updated = try await pairing.updateHomework(
                id: task.id,
                revision: task.revision,
                title: cleanTitle,
                subject: normalizedSubject,
                estimatedMinutes: safeMinutes,
                scope: scope
            )
            guard self.scope == scope else { throw CancellationError() }
            mutationVersion += 1
            if let index = items.firstIndex(where: { $0.id == id }) {
                items[index] = updated
            }
            evaluateDeadlineTensionIfNeeded()
            await refresh()
        } catch {
            if self.scope == scope {
                await refresh()
            }
            throw error
        }
    }

    func recordFocusMinutes(taskId: String, sessionId: String, minutes: Int) async {
        guard let scope, minutes > 0 else { return }
        let previousTask = inFlightFocusRecordTasks[taskId]
        let token = UUID()
        let task = Task { @MainActor [weak self] in
            if let previousTask {
                await previousTask.value
            }
            guard let self, !Task.isCancelled, self.scope == scope else { return }
            do {
                let response = try await self.pairing.recordHomeworkFocus(
                    id: taskId,
                    sessionId: sessionId,
                    minutes: minutes,
                    scope: scope
                )
                guard !Task.isCancelled, self.scope == scope else { return }
                if let index = self.items.firstIndex(where: { $0.id == taskId }),
                   response.task.revision >= self.items[index].revision,
                   (self.items[index].status != .completed || response.task.status == .completed) {
                    self.mutationVersion += 1
                    self.items[index] = response.task
                }
            } catch {
                NSLog("[NativeHomeworkController] recordFocusMinutes failed: %@", error.localizedDescription)
            }
            if self.inFlightFocusRecordTokens[taskId] == token {
                self.inFlightFocusRecordTasks.removeValue(forKey: taskId)
                self.inFlightFocusRecordTokens.removeValue(forKey: taskId)
            }
        }
        inFlightFocusRecordTasks[taskId] = task
        inFlightFocusRecordTokens[taskId] = token
        await task.value
    }

    func evaluateDeadlineTensionIfNeeded(now: Date = Date()) {
        let todayKey = PlatformHomeworkTask.localDay(now)
        guard todayKey == day else {
            if tensionStatus != .relaxed {
                tensionStatus = .relaxed
            }
            return
        }

        let calendar = Calendar.current
        let isSunday = calendar.component(.weekday, from: now) == 1
        let todayRequiredWorkMinutes = items.reduce(0) { acc, task in
            guard task.status == .pending,
                  !completing.contains(task.id),
                  !deferredCompletions.contains(task.id),
                  !deferring.contains(task.id) else { return acc }
            guard task.planKind != .weekly || isSunday else { return acc }
            return acc + task.estimatedMinutes
        }
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)
        let nowMinutesOfDay = hour * 60 + minute
        let deadlineHHMM = summary?.deadlineTime ?? "21:00"
        let nextStatus = HomeworkDeadlineTensionStatus.evaluateTension(
            nowMinutesOfDay: nowMinutesOfDay,
            deadlineHHMM: deadlineHHMM,
            requiredWorkMinutes: todayRequiredWorkMinutes,
            leadBufferMinutes: 60
        )
        if tensionStatus != nextStatus {
            tensionStatus = nextStatus
        }

        if lastUrgentAlertDay != todayKey {
            lastUrgentAlertDay = todayKey
            lastUrgentAlertAt = nil
            urgentAlertCountToday = 0
        }

        guard nextStatus.shouldAlertUrgent else { return }

        let shouldFire: Bool
        if urgentAlertCountToday == 0 {
            shouldFire = true
        } else if urgentAlertCountToday == 1,
                  let lastAlert = lastUrgentAlertAt,
                  now.timeIntervalSince(lastAlert) >= 30 * 60 {
            shouldFire = true
        } else {
            shouldFire = false
        }

        if shouldFire, onUrgentTensionAlert?("今日完成紧张，要加快哟！") == true {
            urgentAlertCountToday += 1
            lastUrgentAlertAt = now
        }
    }

    private func cancelAllDeferredCompletions() {
        for task in deferredTasks.values {
            task.cancel()
        }
        deferredTasks.removeAll()
        deferredCompletions.removeAll()
        pendingUndo = nil
    }

    func todayCompletedTaskSummaries(includingPendingTask extra: PlatformHomeworkTask? = nil) -> [HomeworkCompletedTaskSummary] {
        var result: [HomeworkCompletedTaskSummary] = items.compactMap { task in
            guard task.status == .completed || task.id == extra?.id else { return nil }
            return HomeworkCompletedTaskSummary(
                id: task.id,
                subject: task.subject,
                title: task.title,
                estimatedMinutes: task.estimatedMinutes,
                actualMinutes: task.actualMinutes
            )
        }
        if let extra, !result.contains(where: { $0.id == extra.id }) {
            result.insert(
                HomeworkCompletedTaskSummary(
                    id: extra.id,
                    subject: extra.subject,
                    title: extra.title,
                    estimatedMinutes: extra.estimatedMinutes,
                    actualMinutes: extra.actualMinutes
                ),
                at: 0
            )
        }
        return result
    }
}
