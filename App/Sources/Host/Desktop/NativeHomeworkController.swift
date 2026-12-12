import Combine
import Foundation
import XiaoyaPlatform

struct HomeworkUndoBanner: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
}

@MainActor
final class NativeHomeworkController: ObservableObject {
    static let undoWindowNanoseconds: UInt64 = 3_000_000_000

    @Published private(set) var scope: PlatformGrowthScope?
    @Published private(set) var isAvailable = false
    @Published private(set) var items: [PlatformHomeworkTask] = []
    @Published private(set) var latestInsertedID: String?
    @Published private(set) var pendingUndo: HomeworkUndoBanner?
    @Published private var completing: Set<String> = []
    @Published private var deferredCompletions: Set<String> = []

    private let pairing: PlatformPairingClient
    private var polling: Task<Void, Never>?
    private var deferredTasks: [String: Task<Void, Never>] = [:]
    private var day = PlatformHomeworkTask.localDay()
    private var mutationVersion = 0
    private var refreshVersion = 0
    private var revealTask: Task<Void, Never>?
    private var revealGeneration = 0
    private var pendingRevealQueue: [PlatformHomeworkTask] = []
    private var isStagedRevealing = false

    init(pairing: PlatformPairingClient) {
        self.pairing = pairing
    }

    var paperTasks: [HomeworkMotionPreviewState.Sample] {
        items.compactMap { task in
            guard task.status == .pending,
                  !completing.contains(task.id),
                  !deferredCompletions.contains(task.id) else { return nil }
            return .init(
                id: task.id,
                subject: task.subject,
                body: task.title,
                estimatedMinutes: task.estimatedMinutes
            )
        }
    }

    func setScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        polling?.cancel()
        resetStagedReveal()
        cancelAllDeferredCompletions()
        self.scope = scope
        isAvailable = false
        items = []
        completing = []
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
    }

    func refresh() async {
        guard let scope, !isStagedRevealing else { return }
        let currentDay = PlatformHomeworkTask.localDay()
        if currentDay != day {
            cancelAllDeferredCompletions()
            day = currentDay
            items = []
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
            isAvailable = true
        } catch let PlatformPairingError.rejected(code, _) where code == "NOT_FOUND" {
            guard !Task.isCancelled, self.scope == scope, refreshVersion == readVersion else { return }
            isAvailable = false
            items = []
        } catch {
            // Keep the last successful snapshot for this family and day during a transient disconnect.
        }
    }

    func add(
        id: String,
        title: String,
        subject: String,
        estimatedMinutes: Int = PlatformHomeworkTask.defaultEstimatedMinutes
    ) async throws {
        guard let scope else { throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。") }
        let assignedDay = PlatformHomeworkTask.localDay()
        let saved = try await pairing.addHomework(
            id: id,
            title: title,
            subject: subject,
            day: assignedDay,
            estimatedMinutes: estimatedMinutes,
            scope: scope
        )
        guard self.scope == scope else { throw CancellationError() }
        mutationVersion += 1
        let currentDay = PlatformHomeworkTask.localDay()
        if day != currentDay {
            cancelAllDeferredCompletions()
            day = currentDay
            items = []
            latestInsertedID = nil
        }
        if saved.assignedDate == day {
            items.removeAll { $0.id == saved.id }
            items.insert(saved, at: 0)
            latestInsertedID = saved.id
        }
    }

    /// Saves a batch of homework entries to the platform first, then drops them onto the desktop
    /// tower one-by-one with a staggered delay after the composer closes so the child can watch
    /// each wooden block land in sequence.
    /// Returns the IDs that were saved successfully (if a later item fails, caller can keep unsaved ones).
    func addBatch(
        _ entries: [(id: String, title: String, subject: String, estimatedMinutes: Int)],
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
        var firstError: Error?

        for entry in entries {
            do {
                let saved = try await pairing.addHomework(
                    id: entry.id,
                    title: entry.title,
                    subject: entry.subject,
                    day: assignedDay,
                    estimatedMinutes: entry.estimatedMinutes,
                    scope: scope
                )
                guard self.scope == scope else { throw CancellationError() }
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
                latestInsertedID = nil
            }
            let todayTasks = savedTasks.filter { $0.assignedDate == day }
            if firstError == nil {
                onAllSaved()
            }
            if !todayTasks.isEmpty {
                stageDropReveal(todayTasks, for: scope, targetDay: currentDay)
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
    }

    private func stageDropReveal(
        _ tasks: [PlatformHomeworkTask],
        for scope: PlatformGrowthScope,
        targetDay: String
    ) {
        for task in tasks {
            pendingRevealQueue.removeAll { $0.id == task.id }
            pendingRevealQueue.append(task)
        }
        guard revealTask == nil else { return }

        revealGeneration &+= 1
        let gen = revealGeneration
        isStagedRevealing = true
        revealTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.revealGeneration == gen {
                    self.isStagedRevealing = false
                    self.revealTask = nil
                }
            }
            // Brief initial pause so the composer sheet finishes dismissing before blocks rain in.
            try? await Task.sleep(for: .milliseconds(220))
            while !Task.isCancelled, let self, self.scope == scope, self.day == targetDay {
                guard !self.pendingRevealQueue.isEmpty else { break }
                let saved = self.pendingRevealQueue.removeFirst()
                self.mutationVersion += 1
                self.items.removeAll { $0.id == saved.id }
                self.items.insert(saved, at: 0)
                self.latestInsertedID = saved.id
                if !self.pendingRevealQueue.isEmpty {
                    try? await Task.sleep(for: .milliseconds(190))
                }
            }
            if let self, self.scope != scope || self.day != targetDay {
                self.pendingRevealQueue.removeAll()
            }
        }
    }

    /// Defers the platform completion write for 3 seconds so an accidental tap can be undone cleanly
    /// without creating duplicate writes or premature rewards.
    func scheduleComplete(id: String, reportFailure: @escaping (String) -> Void) {
        guard let task = items.first(where: { $0.id == id && $0.status == .pending }),
              !completing.contains(id),
              !deferredCompletions.contains(id) else { return }

        // Commit any earlier deferred item immediately so at most one undoable item is pending at a time.
        flushPendingDeferredCompletions(reportFailure: reportFailure)

        deferredCompletions.insert(id)
        pendingUndo = HomeworkUndoBanner(id: id, title: task.title)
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
    }

    func complete(id: String, reportFailure: @escaping (String) -> Void) {
        guard let scope, let task = items.first(where: { $0.id == id && $0.status == .pending }),
              completing.insert(id).inserted else { return }
        Task {
            do {
                let saved = try await pairing.completeHomework(task, scope: scope)
                guard self.scope == scope else { return }
                mutationVersion += 1
                if let index = items.firstIndex(where: { $0.id == id }) {
                    items[index] = saved
                }
                completing.remove(id)
                await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
            } catch {
                guard self.scope == scope else { return }
                completing.remove(id)
                reportFailure(error.localizedDescription)
                await refresh()
            }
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
