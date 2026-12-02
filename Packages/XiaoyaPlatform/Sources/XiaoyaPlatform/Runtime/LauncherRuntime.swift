import Foundation
import XiaoyaCore

public struct BundledAssetsLayout: Sendable {
    public let launcherRoot: URL
    public let appsRoot: URL
    public let defaultPolicyURL: URL

    public init(launcherRoot: URL, appsRoot: URL, defaultPolicyURL: URL) {
        self.launcherRoot = launcherRoot
        self.appsRoot = appsRoot
        self.defaultPolicyURL = defaultPolicyURL
    }
}

public struct LoadedRegistryBundle: Sendable {
    public let registry: AppRegistry
    public let appRootsById: [String: URL]
    public let policy: LauncherPolicy
    public let policySource: ResolvedPolicyResult.PolicySource
    public let policyDiagnostic: String?
}

public enum BundledRegistryLoader {
    public static func load(
        layout: BundledAssetsLayout,
        adminStore: AdminPolicyStore = AdminPolicyStore()
    ) throws -> LoadedRegistryBundle {
        let resolved = try adminStore.loadEffectivePolicy(fallbackBundledURL: layout.defaultPolicyURL)
        let policy = resolved.policy
        let policyEngine = PolicyEngine(policy: policy)

        var registry = AppRegistry()
        var appRoots: [String: URL] = [:]

        let fm = FileManager.default
        if let entries = try? fm.contentsOfDirectory(
            at: layout.appsRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) {
            for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values?.isDirectory == true, values?.isSymbolicLink == false else { continue }
                let manifestURL = dir.appendingPathComponent("manifest.json")
                guard fm.fileExists(atPath: manifestURL.path) else { continue }
                let manifest: LearningAppManifest
                do {
                    let containedURL = try PathSanitizer.resolveStrict(relativePath: "manifest.json", within: dir)
                    manifest = try JSONDecoder().decode(LearningAppManifest.self, from: Data(contentsOf: containedURL))
                } catch {
                    registry.recordDiagnostic(appId: dir.lastPathComponent, code: "INVALID_MANIFEST", message: "Could not read a valid manifest.json")
                    continue
                }
                if registry.register(manifest: manifest, policyEngine: policyEngine, assetRoot: dir) {
                    appRoots[manifest.id] = dir
                }
            }
        }

        return LoadedRegistryBundle(
            registry: registry,
            appRootsById: appRoots,
            policy: policy,
            policySource: resolved.source,
            policyDiagnostic: resolved.diagnosticMessage
        )
    }
}

public final class ActiveAppTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var activeAppId: String?

    public init() {}

    public func setActiveAppId(_ appId: String?) {
        lock.lock()
        activeAppId = appId
        lock.unlock()
    }

    public func currentAppId() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return activeAppId
    }
}

public actor LauncherBridgeService: BridgeServiceDelegate {
    private let registry: AppRegistry
    private let store: any ProgressStoreProtocol
    private let backend: any LearningBackendProtocol
    private let syncCoordinator: OutboxSyncCoordinator

    public init(
        registry: AppRegistry,
        store: any ProgressStoreProtocol,
        backend: any LearningBackendProtocol,
        syncCoordinator: OutboxSyncCoordinator? = nil
    ) {
        self.registry = registry
        self.store = store
        self.backend = backend
        self.syncCoordinator = syncCoordinator ?? OutboxSyncCoordinator(store: store, backend: backend)
    }

    public func launcherStatusPayload() async -> JSONValue {
        let health = await backend.checkHealth()
        let pending = (try? await store.pendingOutboxCount()) ?? 0
        let tasks: [RemoteTaskDTO]
        if health == .online, let remoteTasks = try? await backend.fetchTodayTasks(sinceRevision: nil) {
            try? await store.saveTaskSnapshots(remoteTasks)
            tasks = remoteTasks
        } else {
            tasks = (try? await store.loadTaskSnapshots()) ?? []
        }

        let appCards: [JSONValue] = registry.enabledApps.map { app in
            .object([
                "id": .string(app.manifest.id),
                "name": .string(app.manifest.name),
                "version": .string(app.manifest.version),
                "category": .string(app.manifest.category.rawValue),
                "iconUrl": .string("\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__icons/\(app.manifest.id)/\(app.iconRelativePath)"),
                "offline": .string(app.manifest.offline.rawValue)
            ])
        }

        let taskItems: [JSONValue] = tasks.map { task in
            var obj: [String: JSONValue] = [
                "taskId": .string(task.taskId),
                "title": .string(task.title),
                "subject": .string(task.subject),
                "status": .string(task.status)
            ]
            if let appId = task.appId {
                obj["appId"] = .string(appId)
            }
            return .object(obj)
        }

        return .object([
            "online": .bool(health == .online),
            "backendState": .string(health.rawValue),
            "pendingSyncCount": .number(Double(pending)),
            "apps": .array(appCards),
            "tasks": .array(taskItems)
        ])
    }

    public func learningContextPayload(for session: ActiveAppSession) async -> JSONValue {
        let cp = try? await store.checkpoint(appId: session.appId, taskId: session.taskId)
        var obj: [String: JSONValue] = [
            "appId": .string(session.appId),
            "lastRevision": .number(Double(cp?.localRevision ?? 0))
        ]
        if let taskId = session.taskId {
            obj["taskId"] = .string(taskId)
        }
        if let cp {
            obj["lastCheckpoint"] = .object(cp.checkpoint)
        }
        return .object(obj)
    }

    public func saveProgress(
        for session: ActiveAppSession,
        checkpoint: [String: JSONValue],
        clientRevision: Int
    ) async throws -> (savedRevision: Int, synced: Bool) {
        let saved = try await store.saveProgressAtomically(
            appId: session.appId,
            taskId: session.taskId,
            appVersion: session.appVersion,
            checkpoint: checkpoint
        )
        // Drain strictly in FIFO order per aggregate so queued offline events always precede newer ones.
        let drain = await syncCoordinator.drainReadyEvents()
        let synced = drain.ackedEventIds.contains(saved.event.eventId)
        return (saved.checkpoint.localRevision, synced)
    }

    public func finishTask(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> String {
        let event = try await store.recordTaskCompletedAtomically(
            appId: session.appId,
            taskId: session.taskId,
            appVersion: session.appVersion,
            summary: summary,
            durationSec: durationSec
        )
        _ = await syncCoordinator.drainReadyEvents()
        return event.eventId
    }
}
