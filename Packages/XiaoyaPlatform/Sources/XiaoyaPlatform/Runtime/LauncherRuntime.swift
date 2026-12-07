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

public struct DiscoveredAppEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let manifest: LearningAppManifest
    public let assetRoot: URL
    public let iconFileURL: URL?
    public let isEnabled: Bool
    public let isInstalled: Bool
    public let isBundled: Bool
    public let allowDesktopWidget: Bool
    public let effectiveCapabilities: Set<Capability>
    public let effectiveConnectOrigins: [String]
}

public struct LoadedRegistryBundle: Sendable {
    public let registry: AppRegistry
    public let appRootsById: [String: URL]
    public let bundledAppIds: Set<String>
    public let installedAppIds: Set<String>
    public let discoveredApps: [DiscoveredAppEntry]
    public let policy: LauncherPolicy
    public let policySource: ResolvedPolicyResult.PolicySource
    public let policyDiagnostic: String?
}

public enum BundledRegistryLoader {
    public static func load(
        layout: BundledAssetsLayout,
        adminStore: AdminPolicyStore = AdminPolicyStore(),
        installedAppManager: InstalledAppManager? = nil
    ) throws -> LoadedRegistryBundle {
        let resolved = try adminStore.loadEffectivePolicy(fallbackBundledURL: layout.defaultPolicyURL)
        var effectivePolicy = resolved.policy

        var installedDirsById: [String: URL] = [:]
        let bundledDirsById = discoverAppDirectories(under: layout.appsRoot)
        let allKnownDirIds = Set(bundledDirsById.keys)

        if let installedAppManager {
            installedDirsById = discoverAppDirectories(under: installedAppManager.installedAppsRoot)
            let validOverrideIds = allKnownDirIds.union(installedDirsById.keys)
            if resolved.source != .adminCorruptFailClosed {
                let installedRules = installedAppManager.loadInstalledPolicyRules()
                if !installedRules.isEmpty {
                    var mergedApps = effectivePolicy.apps
                    for (appId, installedRule) in installedRules {
                        guard validOverrideIds.contains(appId) else { continue }
                        if resolved.source == .adminDirectory,
                           let adminRule = effectivePolicy.apps[appId] {
                            mergedApps[appId] = Self.mergeAdminAndInstalledRule(
                                adminRule: adminRule,
                                installedRule: installedRule
                            )
                        } else {
                            mergedApps[appId] = installedRule
                        }
                    }
                    effectivePolicy = LauncherPolicy(
                        schemaVersion: effectivePolicy.schemaVersion,
                        kioskEnabledByDefault: effectivePolicy.kioskEnabledByDefault,
                        parentGrantTtlSeconds: effectivePolicy.parentGrantTtlSeconds,
                        apps: mergedApps
                    )
                }
            }
        }

        let policyEngine = PolicyEngine(policy: effectivePolicy)
        var registry = AppRegistry(hostVersion: installedAppManager?.hostVersion ?? XiaoyaCoreInfo.launcherVersion)
        var appRoots: [String: URL] = [:]
        var installedAppIds: Set<String> = []
        var bundledAppIds: Set<String> = []
        var discoveredById: [String: (manifest: LearningAppManifest, root: URL, isInstalled: Bool)] = [:]

        // 1. Register parent-installed apps first so higher/updated installed packages cleanly override bundled copies.
        for (_, dir) in installedDirsById.sorted(by: { $0.key < $1.key }) {
            if let manifest = decodeManifestIfValid(in: dir) {
                discoveredById[manifest.id] = (manifest, dir, true)
                installedAppIds.insert(manifest.id)
            }
            if let registeredId = registerAppDirectory(dir, registry: &registry, policyEngine: policyEngine) {
                appRoots[registeredId] = dir
            }
        }

        // 2. Register bundled apps (skipping any appId already overridden by an installed package).
        for (_, dir) in bundledDirsById.sorted(by: { $0.key < $1.key }) {
            if let manifest = decodeManifestIfValid(in: dir) {
                bundledAppIds.insert(manifest.id)
                if discoveredById[manifest.id] == nil {
                    discoveredById[manifest.id] = (manifest, dir, false)
                }
                if appRoots[manifest.id] != nil || installedAppIds.contains(manifest.id) {
                    continue
                }
            }
            if let registeredId = registerAppDirectory(dir, registry: &registry, policyEngine: policyEngine) {
                appRoots[registeredId] = dir
            }
        }

        let discoveredApps: [DiscoveredAppEntry] = discoveredById.values
            .sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
            .map { item in
                let id = item.manifest.id
                let reg = registry.app(id: id)
                let iconURL = try? PathSanitizer.resolveStrict(
                    relativePath: item.manifest.icon,
                    within: item.root,
                    allowedExtensions: ["svg", "png", "webp"]
                )
                let policyRule = effectivePolicy.apps[id]
                return DiscoveredAppEntry(
                    id: id,
                    manifest: item.manifest,
                    assetRoot: item.root,
                    iconFileURL: iconURL,
                    isEnabled: reg != nil,
                    isInstalled: item.isInstalled,
                    isBundled: bundledAppIds.contains(id),
                    allowDesktopWidget: policyRule?.allowDesktopWidget ?? false,
                    effectiveCapabilities: reg?.effectiveCapabilities ?? policyEngine.effectiveCapabilities(
                        forAppId: id,
                        requested: item.manifest.capabilities
                    ),
                    effectiveConnectOrigins: reg?.effectiveConnectOrigins ?? policyEngine.effectiveConnectOrigins(
                        forAppId: id,
                        requested: item.manifest.connectOrigins
                    )
                )
            }

        return LoadedRegistryBundle(
            registry: registry,
            appRootsById: appRoots,
            bundledAppIds: bundledAppIds,
            installedAppIds: installedAppIds,
            discoveredApps: discoveredApps,
            policy: effectivePolicy,
            policySource: resolved.source,
            policyDiagnostic: resolved.diagnosticMessage
        )
    }

    /// Field-level merge ensuring administrator policy ceilings (enabled, allowDesktopWidget,
    /// stricter minVersion, capabilities intersection, normalized connectOrigins intersection)
    /// can never be widened by a user-level installed-apps-policy rule.
    public static func mergeAdminAndInstalledRule(
        adminRule: AppPolicyRule,
        installedRule: AppPolicyRule
    ) -> AppPolicyRule {
        let enabled = adminRule.enabled && installedRule.enabled
        let allowWidget = adminRule.allowDesktopWidget && installedRule.allowDesktopWidget

        let mergedMinVersion: String? = {
            switch (adminRule.minVersion, installedRule.minVersion) {
            case let (a?, b?):
                if let sa = SemVer(parsing: a), let sb = SemVer(parsing: b) {
                    return sa >= sb ? a : b
                }
                return a
            case let (a?, nil):
                return a
            case let (nil, b?):
                return b
            case (nil, nil):
                return nil
            }
        }()

        let mergedCaps = adminRule.allowedCapabilities.intersection(installedRule.allowedCapabilities)

        let adminNormalized = Set(adminRule.allowedConnectOrigins.compactMap(normalizeConnectOrigin))
        var seenOrigins: Set<String> = []
        var mergedOrigins: [String] = []
        for origin in installedRule.allowedConnectOrigins {
            guard let norm = normalizeConnectOrigin(origin),
                  adminNormalized.contains(norm),
                  seenOrigins.insert(norm).inserted else { continue }
            mergedOrigins.append(norm)
        }

        return AppPolicyRule(
            enabled: enabled,
            minVersion: mergedMinVersion,
            allowedCapabilities: mergedCaps,
            allowDesktopWidget: allowWidget,
            allowedConnectOrigins: mergedOrigins
        )
    }

    private static func normalizeConnectOrigin(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "ws", "wss"].contains(scheme),
              let host = url.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    private static func decodeManifestIfValid(in dir: URL) -> LearningAppManifest? {
        guard let containedURL = try? PathSanitizer.resolveStrict(relativePath: "manifest.json", within: dir),
              let data = try? Data(contentsOf: containedURL),
              let manifest = try? JSONDecoder().decode(LearningAppManifest.self, from: data) else {
            return nil
        }
        return manifest
    }

    private static func discoverAppDirectories(under root: URL) -> [String: URL] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }
        var found: [String: URL] = [:]
        for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink == false else { continue }
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard fm.fileExists(atPath: manifestURL.path) else { continue }
            found[dir.lastPathComponent] = dir
        }
        return found
    }

    private static func registerAppDirectory(
        _ dir: URL,
        registry: inout AppRegistry,
        policyEngine: PolicyEngine
    ) -> String? {
        let manifest: LearningAppManifest
        do {
            let containedURL = try PathSanitizer.resolveStrict(relativePath: "manifest.json", within: dir)
            manifest = try JSONDecoder().decode(LearningAppManifest.self, from: Data(contentsOf: containedURL))
        } catch {
            registry.recordDiagnostic(
                appId: dir.lastPathComponent,
                code: "INVALID_MANIFEST",
                message: "Could not read a valid manifest.json"
            )
            return nil
        }
        if registry.register(manifest: manifest, policyEngine: policyEngine, assetRoot: dir) {
            return manifest.id
        }
        return nil
    }
}

public final class ActiveAppTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var activeAppId: String?
    private var embeddedAppIds: Set<String> = []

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

    public func setEmbeddedAppIds(_ appIds: Set<String>) {
        lock.lock()
        embeddedAppIds = appIds
        lock.unlock()
    }

    public func isAppAllowed(_ appId: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeAppId == appId || embeddedAppIds.contains(appId)
    }
}

public actor LauncherBridgeService: BridgeServiceDelegate {
    private var registry: AppRegistry
    private let store: any ProgressStoreProtocol
    private let documentStore: any AppDocumentStoreProtocol
    private let desktopStore: any DesktopStoreProtocol
    private let platformDesktopSync: PlatformDesktopSync?
    private let platformPairing: PlatformPairingClient?
    private let backend: any LearningBackendProtocol
    private let syncCoordinator: OutboxSyncCoordinator
    private let wallpaperPicker: @Sendable () async throws -> PickedWallpaperAsset?
    private let nativeDockHandler: @Sendable (NativeDockCommand) async throws -> JSONValue
    private let petStateProvider: @Sendable () async -> JSONValue
    private let growthSummaryProvider: @Sendable () async -> JSONValue
    private let focusStateProvider: @Sendable () async -> JSONValue
    private let studyProgressDidChange: @Sendable (_ local: Bool, _ confirmedReward: Bool) async -> Void

    public init(
        registry: AppRegistry,
        store: any ProgressStoreProtocol,
        backend: any LearningBackendProtocol,
        syncCoordinator: OutboxSyncCoordinator? = nil,
        documentStore: any AppDocumentStoreProtocol = InMemoryAppDocumentStore(),
        desktopStore: any DesktopStoreProtocol = InMemoryDesktopStore(),
        platformDesktopSync: PlatformDesktopSync? = nil,
        platformPairing: PlatformPairingClient? = nil,
        studyProgressDidChange: @escaping @Sendable (Bool, Bool) async -> Void = { _, _ in },
        wallpaperPicker: @escaping @Sendable () async throws -> PickedWallpaperAsset? = { nil },
        nativeDockHandler: @escaping @Sendable (NativeDockCommand) async throws -> JSONValue = { _ in
            .object(["available": .bool(false)])
        },
        petStateProvider: @escaping @Sendable () async -> JSONValue = {
            .object([
                "visible": .bool(true),
                "mode": .string("rest"),
                "bondLevel": .number(1),
                "bondTitle": .string("暖心小伴"),
                "scarfId": .string("classic"),
                "accessory": .string("none")
            ])
        },
        growthSummaryProvider: @escaping @Sendable () async -> JSONValue = {
            .object([
                "starBalance": .number(0),
                "totalEnergy": .number(0),
                "totalSessions": .number(0),
                "totalFocusMinutes": .number(0),
                "streakDays": .number(0),
                "treeCount": .number(1),
                "ripeFruitCount": .number(0)
            ])
        },
        focusStateProvider: @escaping @Sendable () async -> JSONValue = {
            .object([
                "active": .bool(false),
                "state": .string("idle"),
                "goal": .string("专注学习"),
                "targetMinutes": .number(25),
                "elapsedSeconds": .number(0),
                "todayRounds": .number(0),
                "todayEnergy": .number(0)
            ])
        }
    ) {
        self.registry = registry
        self.store = store
        self.documentStore = documentStore
        self.desktopStore = desktopStore
        self.platformDesktopSync = platformDesktopSync
        self.platformPairing = platformPairing
        self.studyProgressDidChange = studyProgressDidChange
        self.backend = backend
        self.syncCoordinator = syncCoordinator ?? OutboxSyncCoordinator(store: store, backend: backend)
        self.wallpaperPicker = wallpaperPicker
        self.nativeDockHandler = nativeDockHandler
        self.petStateProvider = petStateProvider
        self.growthSummaryProvider = growthSummaryProvider
        self.focusStateProvider = focusStateProvider
    }

    public func updateRegistry(_ newRegistry: AppRegistry) async {
        self.registry = newRegistry
        await platformDesktopSync?.updateAppPolicy(newRegistry)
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

        let enabledApps = registry.enabledApps
        let enabledAppIds = enabledApps.map(\.manifest.id)
        let summaries = (try? await documentStore.loadSummaries(forAppIds: enabledAppIds)) ?? [:]

        let appCards: [JSONValue] = enabledApps.map { app in
            .object([
                "id": .string(app.manifest.id),
                "name": .string(app.manifest.name),
                "version": .string(app.manifest.version),
                "category": .string(app.manifest.category.rawValue),
                "iconUrl": .string("\(XiaoyaCoreInfo.launcherScheme)://\(XiaoyaCoreInfo.launcherHost)/__icons/\(app.manifest.id)/\(app.iconRelativePath)"),
                "offline": .string(app.manifest.offline.rawValue),
                "supportsDesktopWidget": .bool(app.supportsDesktopWidget)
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

        var summaryMap: [String: JSONValue] = [:]
        for (appId, summary) in summaries {
            summaryMap[appId] = summary.jsonValue
        }

        let diagnosticItems: [JSONValue] = registry.diagnostics.map { diag in
            var obj: [String: JSONValue] = [
                "code": .string(diag.code),
                "message": .string(diag.message)
            ]
            if let appId = diag.appId {
                obj["appId"] = .string(appId)
            }
            return .object(obj)
        }

        let isPlatformPaired = await platformDesktopSync?.hasActiveBinding() ?? false
        let isPlatformConnected = await platformDesktopSync?.isConnectedToPlatform() ?? false
        let effectiveOnline = isPlatformPaired
            ? (health == .online && isPlatformConnected)
            : (health == .online)

        var statusObj: [String: JSONValue] = [
            "online": .bool(effectiveOnline),
            "platformPaired": .bool(isPlatformPaired),
            "platformConnected": .bool(isPlatformConnected),
            "backendState": .string(effectiveOnline ? health.rawValue : "offline"),
            "pendingSyncCount": .number(Double(pending)),
            "apps": .array(appCards),
            "tasks": .array(taskItems),
            "appSummaries": .object(summaryMap),
            "diagnostics": .array(diagnosticItems)
        ]
        if let focusSnapshot = try? await documentStore.loadDocumentAndSummary(appId: "focus-timer"),
           let petSync = focusSnapshot.document?.document["dabingSync"],
           case .object = petSync {
            statusObj["petSync"] = petSync
        }
        return .object(statusObj)
    }

    public func desktopPayload() async -> JSONValue {
        let enabledAppIds = registry.enabledApps.map(\.manifest.id)
        let managed = await platformDesktopSync?.presentation()
        let loaded: DesktopLoadResult
        if let layout = managed?.configuration?.layout {
            loaded = DesktopLoadResult(layout: layout)
        } else {
            loaded = await desktopStore.loadDesktop(enabledAppIds: enabledAppIds)
        }
        var obj: [String: JSONValue] = [
            "layout": loaded.layout.jsonValue,
            "presets": .array(DesktopCatalog.presets.map(\.jsonValue)),
            "widgetCatalog": .array(DesktopCatalog.availableWidgets.map(\.jsonValue)),
            "recoveredFromCorruption": .bool(loaded.recoveredFromCorruption)
        ]
        if let diagnostic = loaded.recoveryDiagnostic {
            obj["recoveryDiagnostic"] = .string(diagnostic)
        }
        obj.merge(managed?.fields ?? [:]) { current, _ in current }
        return .object(obj)
    }

    public func saveDesktop(layout: DesktopLayout) async throws -> DesktopLayout {
        try await desktopStore.saveDesktop(layout)
    }

    public func saveDesktop(layout: DesktopLayout, dock: DesktopDockConfig?, baseETag: String?) async throws -> JSONValue {
        if let platformDesktopSync, await platformDesktopSync.presentation().managed {
            guard let dock, let baseETag else {
                if await !platformDesktopSync.presentation().canEdit { throw DesktopPreferenceError.editingDisabled }
                throw DesktopPreferenceError.conflict
            }
            return try await platformDesktopSync.savePreferences(layout: layout, dock: dock, baseETag: baseETag)
        }
        let saved = try await saveDesktop(layout: layout)
        return .object(["saved": .bool(true), "layout": saved.jsonValue])
    }

    public func setDesktopEditing(_ editing: Bool, baseETag: String?) async throws {
        try await platformDesktopSync?.setEditing(editing, baseETag: baseETag)
    }

    public func performNativeDockCommand(_ command: NativeDockCommand) async throws -> JSONValue {
        switch command {
        case .add, .remove, .enableWindowTracking:
            guard await allowsDesktopEditing() else { throw DesktopPreferenceError.editingDisabled }
        case .list, .open:
            break
        }
        return try await nativeDockHandler(command)
    }

    public func allowsDesktopEditing() async -> Bool {
        await platformDesktopSync?.presentation().canEdit != false
    }

    public func pickWallpaper() async throws -> PickedWallpaperAsset? {
        if await platformDesktopSync?.presentation().managed == true { throw DesktopPreferenceError.invalid }
        return try await wallpaperPicker()
    }

    public func discardStagedWallpapers(assetIds: [String]?) async -> Int {
        await desktopStore.discardStagedWallpapers(assetIds: assetIds)
    }

    public func toggleTask(taskId: String, completed: Bool) async throws -> String {
        let nextStatus = completed ? "completed" : "pending"
        if let mock = backend as? MockLearningBackend {
            await mock.updateTaskStatus(taskId: taskId, status: nextStatus)
        }
        var snapshots = (try? await store.loadTaskSnapshots()) ?? []
        if snapshots.isEmpty, let remote = try? await backend.fetchTodayTasks(sinceRevision: nil) {
            snapshots = remote
        }
        var found = false
        let updated = snapshots.map { task -> RemoteTaskDTO in
            guard task.taskId == taskId else { return task }
            found = true
            return RemoteTaskDTO(
                taskId: task.taskId,
                title: task.title,
                subject: task.subject,
                appId: task.appId,
                status: nextStatus,
                revision: task.revision + 1
            )
        }
        if found {
            try? await store.saveTaskSnapshots(updated)
            return nextStatus
        }
        throw BackendError.notFound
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

    public func updateStudyProgress(
        for session: ActiveAppSession, operation: StudyProgressOperation, scope: String?, entries: [JSONValue], completionId: String?
    ) async throws -> JSONValue {
        guard let platformPairing else { throw PlatformPairingError.invalidResponse }
        let result = try await platformPairing.updateStudyProgress(
            appId: session.appId, operation: operation, scope: scope, entries: entries, completionId: completionId
        )
        let response = result.objectValue
        let receivedRewards: Bool
        if case let .array(receipts) = response?["rewardReceipts"] {
            receivedRewards = !receipts.isEmpty
        } else {
            receivedRewards = false
        }
        if (response?["saved"] == .bool(true) && response?["scope"] == .null) || receivedRewards {
            await studyProgressDidChange(response?["scope"] == .null, receivedRewards)
        }
        return result
    }

    public func syncStudyProgress(
        for session: ActiveAppSession, scope: String?, entries: [JSONValue]
    ) async throws -> JSONValue {
        try await platformPairing?.syncStudyProgress(appId: session.appId, scope: scope, entries: entries)
            ?? .object(["scope": .null, "synced": .bool(false)])
    }

    public func appDocumentPayload(for session: ActiveAppSession) async throws -> JSONValue {
        let snapshot = try await documentStore.loadDocumentAndSummary(appId: session.appId)
        return .object([
            "appId": .string(session.appId),
            "revision": .number(Double(snapshot.document?.revision ?? 0)),
            "document": snapshot.document.map { .object($0.document) } ?? .null,
            "summary": snapshot.summary?.jsonValue ?? .null,
            "updatedAtMs": snapshot.document.map { .number(Double($0.updatedAtMs)) } ?? .null
        ])
    }

    public func saveAppDocument(
        for session: ActiveAppSession,
        document: [String: JSONValue],
        expectedRevision: Int?,
        summaryUpdate: AppSummaryUpdate
    ) async throws -> AppDocumentSaveResult {
        try await documentStore.saveDocumentAtomically(
            appId: session.appId,
            document: document,
            expectedRevision: expectedRevision,
            summaryUpdate: summaryUpdate
        )
    }

    public func publishAppSummary(
        for session: ActiveAppSession,
        summary: AppSummaryInput?
    ) async throws -> (summary: AppSummaryRecord?, updatedAtMs: Int64) {
        try await documentStore.publishSummary(appId: session.appId, summary: summary)
    }

    public func petStatePayload() async -> JSONValue {
        await petStateProvider()
    }

    public func growthSummaryPayload() async -> JSONValue {
        await growthSummaryProvider()
    }

    public func focusStatePayload() async -> JSONValue {
        await focusStateProvider()
    }
}
