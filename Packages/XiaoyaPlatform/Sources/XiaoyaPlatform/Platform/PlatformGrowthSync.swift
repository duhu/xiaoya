import Foundation

public struct PlatformRemoteCommandPayload: Codable, Equatable, Sendable {
    public let commandId: String
    public let action: String
    public let goal: String?
    public let minutes: Int?
    public let message: String?
    public let createdAt: String?

    public init(
        commandId: String,
        action: String,
        goal: String? = nil,
        minutes: Int? = nil,
        message: String? = nil,
        createdAt: String? = nil
    ) {
        self.commandId = commandId
        self.action = action
        self.goal = goal
        self.minutes = minutes
        self.message = message
        self.createdAt = createdAt
    }
}

public struct PlatformGrowthSyncEvent: Codable, Equatable, Sendable {
    public let eventId: String
    public let kind: String
    public let sourceAppId: String
    public let createdAt: String?
    public let payload: [String: String]

    public init(
        eventId: String,
        kind: String,
        sourceAppId: String,
        createdAt: String? = nil,
        payload: [String: String]
    ) {
        self.eventId = eventId
        self.kind = kind
        self.sourceAppId = sourceAppId
        self.createdAt = createdAt
        self.payload = payload
    }
}

public struct PlatformGrowthSyncRequest: Codable, Equatable, Sendable {
    public let events: [PlatformGrowthSyncEvent]

    public init(events: [PlatformGrowthSyncEvent]) {
        self.events = events
    }
}

public struct PlatformGrowthSyncResponse: Codable, Equatable, Sendable {
    public let appliedEventIds: [String]
    public let skippedEventIds: [String]

    public init(appliedEventIds: [String], skippedEventIds: [String]) {
        self.appliedEventIds = appliedEventIds
        self.skippedEventIds = skippedEventIds
    }
}

public struct PlatformRemoteCommandAck: Codable, Equatable, Sendable {
    public let commandId: String
    public let deviceId: String
    public let status: String
}
