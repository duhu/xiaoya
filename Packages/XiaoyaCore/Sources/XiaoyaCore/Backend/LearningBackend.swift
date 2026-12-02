import Foundation

public enum BackendHealth: String, Sendable, Codable, Equatable {
    case online
    case offline
    case authRequired = "auth_required"
    case degraded
}

public struct RemoteTaskDTO: Sendable, Codable, Equatable {
    public let taskId: String
    public let title: String
    public let subject: String
    public let appId: String?
    public let status: String
    public let revision: Int64

    public init(
        taskId: String,
        title: String,
        subject: String,
        appId: String? = nil,
        status: String = "pending",
        revision: Int64 = 1
    ) {
        self.taskId = taskId
        self.title = title
        self.subject = subject
        self.appId = appId
        self.status = status
        self.revision = revision
    }
}

public struct DeviceHeartbeat: Sendable, Codable, Equatable {
    public let deviceId: String
    public let activeAppId: String?
    public let pendingSyncCount: Int
    public let sentAt: Date

    public init(deviceId: String, activeAppId: String?, pendingSyncCount: Int, sentAt: Date) {
        self.deviceId = deviceId
        self.activeAppId = activeAppId
        self.pendingSyncCount = pendingSyncCount
        self.sentAt = sentAt
    }
}

public struct ContentDescriptor: Sendable, Codable, Equatable {
    public let contentId: String
    public let version: String
    public let sha256: String
    public let sizeBytes: Int64
    public let mimeType: String

    public init(contentId: String, version: String, sha256: String, sizeBytes: Int64, mimeType: String) {
        self.contentId = contentId
        self.version = version
        self.sha256 = sha256
        self.sizeBytes = sizeBytes
        self.mimeType = mimeType
    }
}

public enum BackendCommand: Sendable, Equatable {
    case refreshTasks
    case startRestBreak(commandId: String)
    case endLearningSession(commandId: String)
}

public enum BackendError: Error, Sendable, Equatable {
    case offline
    case unauthorized
    case permanentRejection(String)
    case serverError(Int)
    case notFound
}

public protocol LearningBackendProtocol: Sendable {
    func checkHealth() async -> BackendHealth
    func fetchTodayTasks(sinceRevision: Int64?) async throws -> [RemoteTaskDTO]
    func submitOutboxEvent(_ event: OutboxEvent) async throws -> OutboxAckResult
    func fetchContentDescriptor(contentId: String) async throws -> ContentDescriptor
    func sendHeartbeat(_ status: DeviceHeartbeat) async throws
    func ackCommand(commandId: String, status: String) async throws
}

public actor MockLearningBackend: LearningBackendProtocol {
    public var health: BackendHealth
    public var tasks: [RemoteTaskDTO]
    public private(set) var receivedEventIds: Set<String> = []
    public private(set) var receivedEvents: [OutboxEvent] = []
    public private(set) var acknowledgedCommands: [String: String] = [:]
    public var forcedSubmitError: BackendError?

    public init(health: BackendHealth = .online, tasks: [RemoteTaskDTO] = []) {
        self.health = health
        self.tasks = tasks
    }

    public func setHealth(_ newHealth: BackendHealth) {
        self.health = newHealth
    }

    public func setForcedSubmitError(_ error: BackendError?) {
        self.forcedSubmitError = error
    }

    public func updateTaskStatus(taskId: String, status: String) {
        tasks = tasks.map { task in
            guard task.taskId == taskId else { return task }
            return RemoteTaskDTO(
                taskId: task.taskId,
                title: task.title,
                subject: task.subject,
                appId: task.appId,
                status: status,
                revision: task.revision + 1
            )
        }
    }

    public func checkHealth() async -> BackendHealth {
        health
    }

    public func fetchTodayTasks(sinceRevision: Int64?) async throws -> [RemoteTaskDTO] {
        guard health == .online else { throw BackendError.offline }
        guard let sinceRevision else { return tasks }
        return tasks.filter { $0.revision > sinceRevision }
    }

    public func submitOutboxEvent(_ event: OutboxEvent) async throws -> OutboxAckResult {
        if let forcedSubmitError {
            throw forcedSubmitError
        }
        guard health == .online else {
            throw health == .authRequired ? BackendError.unauthorized : BackendError.offline
        }
        if receivedEventIds.contains(event.eventId) {
            return OutboxAckResult(
                eventId: event.eventId,
                accepted: true,
                serverRevision: 1,
                conflictResolution: "duplicate_ignored"
            )
        }
        receivedEventIds.insert(event.eventId)
        receivedEvents.append(event)
        return OutboxAckResult(eventId: event.eventId, accepted: true, serverRevision: 1)
    }

    public func fetchContentDescriptor(contentId: String) async throws -> ContentDescriptor {
        throw BackendError.notFound
    }

    public func sendHeartbeat(_ status: DeviceHeartbeat) async throws {
        guard health == .online else { throw BackendError.offline }
    }

    public func ackCommand(commandId: String, status: String) async throws {
        guard health == .online else { throw BackendError.offline }
        acknowledgedCommands[commandId] = status
    }
}
