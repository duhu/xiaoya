import Foundation

public enum SyncState: String, Sendable, Codable, Equatable {
    case localSaved = "local_saved"
    case syncing = "syncing"
    case synced = "synced"
    case conflict = "conflict"
}

public enum OutboxStatus: String, Sendable, Codable, Equatable {
    case pending
    case failedPermanent = "failed_permanent"
    case acked
}

public enum OutboxEventType: String, Sendable, Codable, Equatable {
    case progressSaved = "progress.saved"
    case taskCompleted = "task.completed"
    case sessionFinished = "session.finished"
}

public struct ProgressCheckpoint: Sendable, Codable, Equatable {
    public let checkpointKey: String
    public let appId: String
    public let taskId: String?
    public let appVersion: String
    public let localRevision: Int
    public let checkpoint: [String: JSONValue]
    public let syncState: SyncState
    public let updatedAt: Date

    public static func key(appId: String, taskId: String?) -> String {
        "\(appId):\(taskId ?? "default")"
    }

    public init(
        appId: String,
        taskId: String?,
        appVersion: String,
        localRevision: Int,
        checkpoint: [String: JSONValue],
        syncState: SyncState,
        updatedAt: Date
    ) {
        self.checkpointKey = Self.key(appId: appId, taskId: taskId)
        self.appId = appId
        self.taskId = taskId
        self.appVersion = appVersion
        self.localRevision = localRevision
        self.checkpoint = checkpoint
        self.syncState = syncState
        self.updatedAt = updatedAt
    }
}

public struct OutboxEvent: Sendable, Codable, Equatable {
    public let seq: Int64
    public let eventId: String
    public let eventType: OutboxEventType
    public let aggregateKey: String
    public let appId: String
    public let taskId: String?
    public let appVersion: String
    public let payload: [String: JSONValue]
    public let occurredAt: Date
    public var retryCount: Int
    public var nextRetryAt: Date
    public var status: OutboxStatus
    public var lastError: String?

    public init(
        seq: Int64,
        eventId: String = UUID().uuidString,
        eventType: OutboxEventType,
        aggregateKey: String,
        appId: String,
        taskId: String?,
        appVersion: String,
        payload: [String: JSONValue],
        occurredAt: Date,
        retryCount: Int = 0,
        nextRetryAt: Date? = nil,
        status: OutboxStatus = .pending,
        lastError: String? = nil
    ) {
        self.seq = seq
        self.eventId = eventId
        self.eventType = eventType
        self.aggregateKey = aggregateKey
        self.appId = appId
        self.taskId = taskId
        self.appVersion = appVersion
        self.payload = payload
        self.occurredAt = occurredAt
        self.retryCount = retryCount
        self.nextRetryAt = nextRetryAt ?? occurredAt
        self.status = status
        self.lastError = lastError
    }
}

public struct OutboxAckResult: Sendable, Equatable {
    public let eventId: String
    public let accepted: Bool
    public let serverRevision: Int64?
    public let conflictResolution: String?

    public init(
        eventId: String,
        accepted: Bool,
        serverRevision: Int64? = nil,
        conflictResolution: String? = nil
    ) {
        self.eventId = eventId
        self.accepted = accepted
        self.serverRevision = serverRevision
        self.conflictResolution = conflictResolution
    }
}

public protocol ProgressStoreProtocol: Sendable {
    func checkpoint(appId: String, taskId: String?) async throws -> ProgressCheckpoint?
    func pendingOutboxCount() async throws -> Int
    func saveProgressAtomically(
        appId: String,
        taskId: String?,
        appVersion: String,
        checkpoint: [String: JSONValue]
    ) async throws -> (checkpoint: ProgressCheckpoint, event: OutboxEvent)
    func nextReadyEventsPerAggregate() async throws -> [OutboxEvent]
    func markAcked(eventId: String) async throws
    func markTransientFailure(eventId: String, error: String, backoffSeconds: TimeInterval) async throws
    func markPermanentFailure(eventId: String, error: String) async throws
    func saveTaskSnapshots(_ tasks: [RemoteTaskDTO]) async throws
    func loadTaskSnapshots() async throws -> [RemoteTaskDTO]
}

/// Pure in-memory transactional store implementing the exact Outbox invariants tested in M0
/// before GRDB SQLite WAL backs it in M1.
public actor InMemoryProgressStore: ProgressStoreProtocol {
    private var checkpoints: [String: ProgressCheckpoint] = [:]
    private var outbox: [OutboxEvent] = []
    private var taskSnapshots: [RemoteTaskDTO] = []
    private var nextSeq: Int64 = 0
    private let clock: any ClockProviding

    public init(clock: any ClockProviding = SystemClock()) {
        self.clock = clock
    }

    public func saveTaskSnapshots(_ tasks: [RemoteTaskDTO]) {
        self.taskSnapshots = tasks
    }

    public func loadTaskSnapshots() -> [RemoteTaskDTO] {
        taskSnapshots
    }

    public func checkpoint(appId: String, taskId: String?) -> ProgressCheckpoint? {
        checkpoints[ProgressCheckpoint.key(appId: appId, taskId: taskId)]
    }

    public func pendingOutboxCount() -> Int {
        outbox.filter { $0.status == .pending }.count
    }

    public func allOutboxEvents() -> [OutboxEvent] {
        outbox
    }

    /// Atomically updates the latest checkpoint and appends an idempotent Outbox event.
    @discardableResult
    public func saveProgressAtomically(
        appId: String,
        taskId: String?,
        appVersion: String,
        checkpoint: [String: JSONValue]
    ) -> (checkpoint: ProgressCheckpoint, event: OutboxEvent) {
        let now = clock.now()
        let key = ProgressCheckpoint.key(appId: appId, taskId: taskId)
        let nextRevision = (checkpoints[key]?.localRevision ?? 0) + 1

        let saved = ProgressCheckpoint(
            appId: appId,
            taskId: taskId,
            appVersion: appVersion,
            localRevision: nextRevision,
            checkpoint: checkpoint,
            syncState: .localSaved,
            updatedAt: now
        )
        checkpoints[key] = saved

        nextSeq += 1
        let event = OutboxEvent(
            seq: nextSeq,
            eventType: .progressSaved,
            aggregateKey: key,
            appId: appId,
            taskId: taskId,
            appVersion: appVersion,
            payload: [
                "localRevision": .number(Double(nextRevision)),
                "checkpoint": .object(checkpoint)
            ],
            occurredAt: now
        )
        outbox.append(event)
        return (saved, event)
    }

    /// Returns the earliest ready pending event per `aggregateKey` so each task syncs strictly in order.
    public func nextReadyEventsPerAggregate() -> [OutboxEvent] {
        let now = clock.now()
        var firstPendingByAggregate: [String: OutboxEvent] = [:]
        for event in outbox where event.status == .pending {
            if firstPendingByAggregate[event.aggregateKey] == nil {
                firstPendingByAggregate[event.aggregateKey] = event
            }
        }
        return firstPendingByAggregate.values
            .filter { $0.nextRetryAt <= now }
            .sorted { $0.seq < $1.seq }
    }

    public func markAcked(eventId: String) {
        guard let idx = outbox.firstIndex(where: { $0.eventId == eventId }) else { return }
        outbox[idx].status = .acked
        let aggregateKey = outbox[idx].aggregateKey
        let hasRemaining = outbox.contains { $0.aggregateKey == aggregateKey && $0.status == .pending }
        if !hasRemaining, let cp = checkpoints[aggregateKey] {
            checkpoints[aggregateKey] = ProgressCheckpoint(
                appId: cp.appId,
                taskId: cp.taskId,
                appVersion: cp.appVersion,
                localRevision: cp.localRevision,
                checkpoint: cp.checkpoint,
                syncState: .synced,
                updatedAt: cp.updatedAt
            )
        }
    }

    public func markTransientFailure(eventId: String, error: String, backoffSeconds: TimeInterval) {
        guard let idx = outbox.firstIndex(where: { $0.eventId == eventId }) else { return }
        outbox[idx].retryCount += 1
        outbox[idx].nextRetryAt = clock.now().addingTimeInterval(backoffSeconds)
        outbox[idx].lastError = error
    }

    /// Permanent 4xx errors are quarantined so they never block subsequent valid events.
    public func markPermanentFailure(eventId: String, error: String) {
        guard let idx = outbox.firstIndex(where: { $0.eventId == eventId }) else { return }
        outbox[idx].status = .failedPermanent
        outbox[idx].lastError = error
    }
}
