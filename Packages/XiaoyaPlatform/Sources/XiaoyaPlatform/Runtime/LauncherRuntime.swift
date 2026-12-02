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
}

public enum BundledRegistryLoader {
    public static func load(layout: BundledAssetsLayout) throws -> LoadedRegistryBundle {
        let policyData = try Data(contentsOf: layout.defaultPolicyURL)
        let policy = try JSONDecoder().decode(LauncherPolicy.self, from: policyData)
        let policyEngine = PolicyEngine(policy: policy)

        var registry = AppRegistry()
        var appRoots: [String: URL] = [:]

        let fm = FileManager.default
        if let entries = try? fm.contentsOfDirectory(
            at: layout.appsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let manifestURL = dir.appendingPathComponent("manifest.json")
                guard fm.fileExists(atPath: manifestURL.path) else { continue }
                guard
                    let data = try? Data(contentsOf: manifestURL),
                    let manifest = try? JSONDecoder().decode(LearningAppManifest.self, from: data)
                else {
                    continue
                }
                if registry.register(manifest: manifest, policyEngine: policyEngine, assetRoot: dir) {
                    appRoots[manifest.id] = dir
                }
            }
        }

        return LoadedRegistryBundle(registry: registry, appRootsById: appRoots, policy: policy)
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
    private let store: InMemoryProgressStore
    private let backend: any LearningBackendProtocol

    public init(
        registry: AppRegistry,
        store: InMemoryProgressStore,
        backend: any LearningBackendProtocol
    ) {
        self.registry = registry
        self.store = store
        self.backend = backend
    }

    public func launcherStatusPayload() async -> JSONValue {
        let health = await backend.checkHealth()
        let pending = await store.pendingOutboxCount()
        let tasks = (try? await backend.fetchTodayTasks(sinceRevision: nil)) ?? []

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
        let cp = await store.checkpoint(appId: session.appId, taskId: session.taskId)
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
        let saved = await store.saveProgressAtomically(
            appId: session.appId,
            taskId: session.taskId,
            appVersion: session.appVersion,
            checkpoint: checkpoint
        )
        // Best-effort immediate sync in M0; stays local_saved when offline.
        var synced = false
        if let ack = try? await backend.submitOutboxEvent(saved.event), ack.accepted {
            await store.markAcked(eventId: saved.event.eventId)
            synced = true
        }
        return (saved.checkpoint.localRevision, synced)
    }

    public func finishTask(
        for session: ActiveAppSession,
        summary: [String: JSONValue],
        durationSec: Int
    ) async throws -> String {
        let saved = await store.saveProgressAtomically(
            appId: session.appId,
            taskId: session.taskId,
            appVersion: session.appVersion,
            checkpoint: [
                "completed": .bool(true),
                "durationSec": .number(Double(durationSec)),
                "summary": .object(summary)
            ]
        )
        if let ack = try? await backend.submitOutboxEvent(saved.event), ack.accepted {
            await store.markAcked(eventId: saved.event.eventId)
        }
        return saved.event.eventId
    }
}
