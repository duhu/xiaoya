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

public struct PlatformGrowthPestDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let pestType: String
    public let refKey: String
    public let label: String
    public let sourceAppId: String
    public let wrongCount: Int
    public let createdAt: Int
}

public struct PlatformGrowthOutfitDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String
    public let ticketCost: Int
    public let theme: String
    public let emoji: String
}

public struct PlatformGrowthQuestRewardDTO: Codable, Equatable, Sendable {
    public let fertilizer: Int?
    public let tickets: Int?
    public let outfitId: String?
    public let seedSpeciesId: String?
    public let badge: String?
}

public struct PlatformGrowthQuestDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let description: String
    public let metricType: String
    public let currentValue: Int
    public let targetValue: Int
    public let completed: Bool
    public let claimed: Bool
    public let claimable: Bool
    public let reward: PlatformGrowthQuestRewardDTO
}

public struct PlatformGrowthCampaignDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let themeCode: String
    public let startDate: String
    public let endDate: String
    public let isActive: Bool
    public let quests: [PlatformGrowthQuestDTO]
}

public struct PlatformGrowthRulesDTO: Codable, Equatable, Sendable {
    public let dictationMinAccuracy: Double
    public let dictationExcellentAccuracy: Double
    public let handwritingMinScore: Int
    public let handwritingExcellentScore: Int
    public let pestWrongThreshold: Int
    public let enablePests: Bool
    public let thirstyDaysThreshold: Int
    public let enableThirsty: Bool
    public let fertilizerEnergy: Int

    public static let `default` = PlatformGrowthRulesDTO(
        dictationMinAccuracy: 0.60,
        dictationExcellentAccuracy: 0.90,
        handwritingMinScore: 12,
        handwritingExcellentScore: 22,
        pestWrongThreshold: 3,
        enablePests: true,
        thirstyDaysThreshold: 2,
        enableThirsty: true,
        fertilizerEnergy: 15
    )

    public init(
        dictationMinAccuracy: Double = 0.60,
        dictationExcellentAccuracy: Double = 0.90,
        handwritingMinScore: Int = 12,
        handwritingExcellentScore: Int = 22,
        pestWrongThreshold: Int = 3,
        enablePests: Bool = true,
        thirstyDaysThreshold: Int = 2,
        enableThirsty: Bool = true,
        fertilizerEnergy: Int = 15
    ) {
        self.dictationMinAccuracy = dictationMinAccuracy
        self.dictationExcellentAccuracy = dictationExcellentAccuracy
        self.handwritingMinScore = handwritingMinScore
        self.handwritingExcellentScore = handwritingExcellentScore
        self.pestWrongThreshold = pestWrongThreshold
        self.enablePests = enablePests
        self.thirstyDaysThreshold = thirstyDaysThreshold
        self.enableThirsty = enableThirsty
        self.fertilizerEnergy = fertilizerEnergy
    }

    enum CodingKeys: String, CodingKey {
        case dictationMinAccuracy, dictationExcellentAccuracy, handwritingMinScore, handwritingExcellentScore
        case pestWrongThreshold, enablePests, thirstyDaysThreshold, enableThirsty, fertilizerEnergy
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dictationMinAccuracy = try c.decodeIfPresent(Double.self, forKey: .dictationMinAccuracy) ?? 0.60
        dictationExcellentAccuracy = try c.decodeIfPresent(Double.self, forKey: .dictationExcellentAccuracy) ?? 0.90
        handwritingMinScore = try c.decodeIfPresent(Int.self, forKey: .handwritingMinScore) ?? 12
        handwritingExcellentScore = try c.decodeIfPresent(Int.self, forKey: .handwritingExcellentScore) ?? 22
        pestWrongThreshold = try c.decodeIfPresent(Int.self, forKey: .pestWrongThreshold) ?? 3
        enablePests = try c.decodeIfPresent(Bool.self, forKey: .enablePests) ?? true
        thirstyDaysThreshold = try c.decodeIfPresent(Int.self, forKey: .thirstyDaysThreshold) ?? 2
        enableThirsty = try c.decodeIfPresent(Bool.self, forKey: .enableThirsty) ?? true
        fertilizerEnergy = try c.decodeIfPresent(Int.self, forKey: .fertilizerEnergy) ?? 15
    }
}

public struct PlatformGrowthGiftDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let description: String
    public let emoji: String
    public let costType: String
    public let costAmount: Int
    public let stockLimit: Int
    public let isActive: Bool
    public let pendingCount: Int
    public let fulfilledCount: Int
    public let redeemedCount: Int
}

public struct PlatformGrowthGiftRedemptionDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let giftId: String
    public let giftTitle: String
    public let giftEmoji: String
    public let costType: String
    public let costAmount: Int
    public let status: String
    public let parentNote: String
    public let requestedAt: Int
    public let resolvedAt: Int?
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
    public let fertilizerBalance: Int
    public let outfitTickets: Int
    public let equippedOutfit: String
    public let unlockedOutfits: [String]
    public let seedInventory: [String: Int]
    public let activePests: [PlatformGrowthPestDTO]
    public let pestSlowdownActive: Bool
    public let isThirsty: Bool
    public let daysInactive: Int
    public let outfitCatalog: [PlatformGrowthOutfitDTO]
    public let campaigns: [PlatformGrowthCampaignDTO]
    public let growthRules: PlatformGrowthRulesDTO
    public let gifts: [PlatformGrowthGiftDTO]
    public let giftRedemptions: [PlatformGrowthGiftRedemptionDTO]
    public let trees: [PlatformGrowthTreeDTO]
    public let fruits: [PlatformGrowthFruitDTO]
    public let basket: [String: PlatformGrowthBasketItemDTO]
    public let weekDays: [PlatformGrowthWeekDayDTO]

    enum CodingKeys: String, CodingKey {
        case familyId, starBalance, totalEnergy, totalSessions, totalFocusMinutes
        case streakDays, affection, equippedScarf, unlockedScarves, hasStudyActivity
        case fertilizerBalance, outfitTickets, equippedOutfit, unlockedOutfits, seedInventory
        case activePests, pestSlowdownActive, isThirsty, daysInactive, outfitCatalog, campaigns
        case growthRules, gifts, giftRedemptions
        case trees, fruits, basket, weekDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        familyId = try c.decode(String.self, forKey: .familyId)
        starBalance = try c.decodeIfPresent(Int.self, forKey: .starBalance) ?? 0
        totalEnergy = try c.decodeIfPresent(Int.self, forKey: .totalEnergy) ?? 0
        totalSessions = try c.decodeIfPresent(Int.self, forKey: .totalSessions) ?? 0
        totalFocusMinutes = try c.decodeIfPresent(Int.self, forKey: .totalFocusMinutes) ?? 0
        streakDays = try c.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0
        affection = try c.decodeIfPresent(Int.self, forKey: .affection) ?? 0
        equippedScarf = try c.decodeIfPresent(String.self, forKey: .equippedScarf) ?? "classic"
        unlockedScarves = try c.decodeIfPresent([String].self, forKey: .unlockedScarves) ?? ["classic"]
        hasStudyActivity = try c.decodeIfPresent(Bool.self, forKey: .hasStudyActivity) ?? false
        fertilizerBalance = try c.decodeIfPresent(Int.self, forKey: .fertilizerBalance) ?? 0
        outfitTickets = try c.decodeIfPresent(Int.self, forKey: .outfitTickets) ?? 0
        equippedOutfit = try c.decodeIfPresent(String.self, forKey: .equippedOutfit) ?? "none"
        unlockedOutfits = try c.decodeIfPresent([String].self, forKey: .unlockedOutfits) ?? ["none"]
        seedInventory = try c.decodeIfPresent([String: Int].self, forKey: .seedInventory) ?? [:]
        activePests = try c.decodeIfPresent([PlatformGrowthPestDTO].self, forKey: .activePests) ?? []
        pestSlowdownActive = try c.decodeIfPresent(Bool.self, forKey: .pestSlowdownActive) ?? !activePests.isEmpty
        isThirsty = try c.decodeIfPresent(Bool.self, forKey: .isThirsty) ?? false
        daysInactive = try c.decodeIfPresent(Int.self, forKey: .daysInactive) ?? 0
        outfitCatalog = try c.decodeIfPresent([PlatformGrowthOutfitDTO].self, forKey: .outfitCatalog) ?? []
        campaigns = try c.decodeIfPresent([PlatformGrowthCampaignDTO].self, forKey: .campaigns) ?? []
        growthRules = try c.decodeIfPresent(PlatformGrowthRulesDTO.self, forKey: .growthRules) ?? .default
        gifts = try c.decodeIfPresent([PlatformGrowthGiftDTO].self, forKey: .gifts) ?? []
        giftRedemptions = try c.decodeIfPresent([PlatformGrowthGiftRedemptionDTO].self, forKey: .giftRedemptions) ?? []
        trees = try c.decodeIfPresent([PlatformGrowthTreeDTO].self, forKey: .trees) ?? []
        fruits = try c.decodeIfPresent([PlatformGrowthFruitDTO].self, forKey: .fruits) ?? []
        basket = try c.decodeIfPresent([String: PlatformGrowthBasketItemDTO].self, forKey: .basket) ?? [:]
        weekDays = try c.decodeIfPresent([PlatformGrowthWeekDayDTO].self, forKey: .weekDays) ?? []
    }
}
