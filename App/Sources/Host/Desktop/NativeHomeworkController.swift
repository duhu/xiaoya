import Combine
import Foundation
import XiaoyaCore
import XiaoyaPlatform

struct HomeworkUndoBanner: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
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
    @Published private var completing: Set<String> = []
    @Published private var deferredCompletions: Set<String> = []
    @Published private var deferring: Set<String> = []

    var onItemCompletedBonus: ((PlatformHomeworkBonusGranted) -> Void)?
    var onUrgentTensionAlert: ((String) -> Void)?

    private let pairing: PlatformPairingClient
    private var polling: Task<Void, Never>?
    private var tensionMonitorTask: Task<Void, Never>?
    private var deferredTasks: [String: Task<Void, Never>] = [:]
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
                deferCount: task.deferCount,
                canDefer: task.planKind != .weekly && canDeferToday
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

    func setScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        polling?.cancel()
        polling = nil
        tensionMonitorTask?.cancel()
        tensionMonitorTask = nil
        resetStagedReveal()
        cancelAllDeferredCompletions()
        self.scope = scope
        isAvailable = false
        items = []
        summary = nil
        tensionStatus = .relaxed
        completing = []
        deferring = []
        latestInsertedID = nil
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
            if let newest = result.tasks.first, !items.contains(where: { $0.id == newest.id }) {
                latestInsertedID = newest.id
            }
            items = result.tasks
            summary = result.summary
            isAvailable = true
            evaluateDeadlineTensionIfNeeded()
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
        if saved.assignedDate == day {
            items.removeAll { $0.id == saved.id }
            items.insert(saved, at: 0)
            latestInsertedID = saved.id
        }
        evaluateDeadlineTensionIfNeeded()
        if planKind != .once {
            await refresh()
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
        var savedTasks: [PlatformHomeworkTask] = []
        var savedIDs: Set<String> = []
        var hasRecurringPlan = false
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
                if entry.planKind != .once {
                    hasRecurringPlan = true
                }
                savedTasks.append(saved)
                savedIDs.insert(entry.id)
                onItemSaved?(entry.id)
            } catch {
                firstError = error
                break
            }
        }

        if !savedTasks.isEmpty {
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
            let todayTasks = savedTasks.filter { $0.assignedDate == day }
            if firstError == nil {
                onAllSaved()
            }
            if !todayTasks.isEmpty {
                stageDropReveal(
                    todayTasks,
                    for: scope,
                    targetDay: currentDay,
                    refreshAfterReveal: hasRecurringPlan
                )
            } else if hasRecurringPlan {
                await refresh()
            }
        } else if firstError == nil {
            onAllSaved()
        }

        if let firstError {
            throw firstError
        }
        return savedIDs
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

        // Commit any earlier deferred item immediately so at most one undoable item is pending at a time.
        flushPendingDeferredCompletions(reportFailure: reportFailure)

        deferredCompletions.insert(id)
        pendingUndo = HomeworkUndoBanner(id: id, title: task.title)
        evaluateDeadlineTensionIfNeeded()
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
    }

    func complete(id: String, reportFailure: @escaping (String) -> Void) {
        guard let scope, let task = items.first(where: { $0.id == id && $0.status == .pending }),
              completing.insert(id).inserted else { return }
        evaluateDeadlineTensionIfNeeded()
        Task {
            do {
                let response = try await pairing.completeHomeworkWithBonus(
                    id: task.id,
                    revision: task.revision,
                    actualMinutes: task.actualMinutes > 0 ? task.actualMinutes : nil,
                    scope: scope
                )
                guard self.scope == scope else { return }
                mutationVersion += 1
                if let index = items.firstIndex(where: { $0.id == id }) {
                    items[index] = response.task
                }
                completing.remove(id)
                evaluateDeadlineTensionIfNeeded()
                if let bonus = response.bonusGranted, bonus.totalBonusStars > 0 {
                    onItemCompletedBonus?(bonus)
                }
                await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                await refresh()
            } catch {
                guard self.scope == scope else { return }
                completing.remove(id)
                evaluateDeadlineTensionIfNeeded()
                reportFailure(error.localizedDescription)
                await refresh()
            }
        }
    }

    func deferToTomorrow(id: String, onError: @escaping (String) -> Void) {
        guard let scope,
              let task = items.first(where: { $0.id == id && $0.status == .pending }),
              !completing.contains(id),
              !deferredCompletions.contains(id),
              deferring.insert(id).inserted else { return }
        evaluateDeadlineTensionIfNeeded()
        Task {
            do {
                _ = try await pairing.deferHomework(id: task.id, revision: task.revision, scope: scope)
                guard self.scope == scope else { return }
                mutationVersion += 1
                items.removeAll { $0.id == id }
                deferring.remove(id)
                evaluateDeadlineTensionIfNeeded()
                await refresh()
            } catch {
                guard self.scope == scope else { return }
                deferring.remove(id)
                evaluateDeadlineTensionIfNeeded()
                onError(error.localizedDescription)
                await refresh()
            }
        }
    }

    func recordFocusMinutes(taskId: String, sessionId: String, minutes: Int) async {
        guard let scope, minutes > 0 else { return }
        do {
            let response = try await pairing.recordHomeworkFocus(
                id: taskId,
                sessionId: sessionId,
                minutes: minutes,
                scope: scope
            )
            guard self.scope == scope else { return }
            if let index = items.firstIndex(where: { $0.id == taskId }) {
                items[index] = response.task
            }
        } catch {
            NSLog("[NativeHomeworkController] recordFocusMinutes failed: %@", error.localizedDescription)
        }
    }

    func evaluateDeadlineTensionIfNeeded(now: Date = Date()) {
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

        let todayKey = PlatformHomeworkTask.localDay(now)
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

        if shouldFire {
            urgentAlertCountToday += 1
            lastUrgentAlertAt = now
            onUrgentTensionAlert?("今日完成紧张，要加快哟！")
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
}
