import Combine
import Foundation
import XiaoyaPlatform

@MainActor
final class NativeHomeworkController: ObservableObject {
    @Published private(set) var scope: PlatformGrowthScope?
    @Published private(set) var isAvailable = false
    @Published private(set) var items: [PlatformHomeworkTask] = []
    @Published private(set) var latestInsertedID: String?
    @Published private var completing: Set<String> = []

    private let pairing: PlatformPairingClient
    private var polling: Task<Void, Never>?
    private var day = PlatformHomeworkTask.localDay()
    private var mutationVersion = 0
    private var refreshVersion = 0

    init(pairing: PlatformPairingClient) {
        self.pairing = pairing
    }

    var paperTasks: [HomeworkMotionPreviewState.Sample] {
        items.compactMap { task in
            guard task.status == .pending && !completing.contains(task.id) else { return nil }
            return .init(id: task.id, title: "\(task.subject) · \(task.title)")
        }
    }

    func setScope(_ scope: PlatformGrowthScope?) {
        guard self.scope != scope else { return }
        polling?.cancel()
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
        guard let scope else { return }
        let currentDay = PlatformHomeworkTask.localDay()
        if currentDay != day {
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

    func add(id: String, title: String, subject: String) async throws {
        guard let scope else { throw PlatformPairingError.rejected(code: "DEVICE_AUTH_REQUIRED", message: "请先连接小芽平台。") }
        let assignedDay = PlatformHomeworkTask.localDay()
        let saved = try await pairing.addHomework(id: id, title: title, subject: subject, day: assignedDay, scope: scope)
        guard self.scope == scope else { throw CancellationError() }
        mutationVersion += 1
        let currentDay = PlatformHomeworkTask.localDay()
        if day != currentDay {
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
}
