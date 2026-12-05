import Foundation

public struct PlatformGrowthScope: Codable, Equatable, Hashable, Sendable {
    public let serviceURL: URL
    public let deviceId: String
    public let studyScope: String?

    public init(serviceURL: URL, deviceId: String, studyScope: String? = nil) {
        self.serviceURL = serviceURL
        self.deviceId = deviceId
        self.studyScope = studyScope
    }

    var legacyOwnerKey: String { "\(serviceURL.absoluteString)|device|\(deviceId)" }
    public var ownerKey: String {
        studyScope.map { "\(serviceURL.absoluteString)|study|\($0)" } ?? legacyOwnerKey
    }
}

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

public struct PlatformDeviceFocusStatePayload: Codable, Equatable, Sendable {
    public let active: Bool
    public let state: String
    public let goal: String
    public let targetMinutes: Int
    public let elapsedSeconds: Int
    public let activeAppId: String?

    public init(
        active: Bool,
        state: String,
        goal: String,
        targetMinutes: Int,
        elapsedSeconds: Int,
        activeAppId: String? = nil
    ) {
        self.active = active
        self.state = state
        self.goal = goal
        self.targetMinutes = targetMinutes
        self.elapsedSeconds = elapsedSeconds
        self.activeAppId = activeAppId
    }
}

public struct PlatformGrowthTreeDTO: Codable, Equatable, Sendable {
    public let id: Int
    public let speciesId: String
    public let seed: Int
    public let energy: Int
    public let slot: Int
    public let isPrimary: Bool
    public let fruitCycleEnergy: Int
}

public struct PlatformGrowthFruitDTO: Codable, Equatable, Sendable {
    public let id: Int
    public let treeId: Int
    public let speciesId: String
    public let branchSlot: Int
    public let state: String
    public let sproutEnergy: Int
    public let groundX: Double
    public let groundY: Double
}

public struct PlatformGrowthBasketItemDTO: Codable, Equatable, Sendable {
    public let pickedCount: Int
    public let availableCount: Int
}

public struct PlatformGrowthWeekDayDTO: Codable, Equatable, Sendable {
    public let id: Int
    public let label: String
    public let rounds: Int
    public let focusMinutes: Int
}

public struct PlatformGrowthSnapshot: Codable, Equatable, Sendable {
    public let familyId: String
    public let starBalance: Int
    public let totalEnergy: Int
    public let totalSessions: Int
    public let totalFocusMinutes: Int
    public let streakDays: Int
    public let affection: Int
    public let equippedScarf: String
    public let unlockedScarves: [String]
    public let hasStudyActivity: Bool
    public let trees: [PlatformGrowthTreeDTO]
    public let fruits: [PlatformGrowthFruitDTO]
    public let basket: [String: PlatformGrowthBasketItemDTO]
    public let weekDays: [PlatformGrowthWeekDayDTO]
}
