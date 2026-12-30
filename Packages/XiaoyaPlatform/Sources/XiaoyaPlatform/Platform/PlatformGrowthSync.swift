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
        // Old queued focus events predate the explicit study day. Use their
        // local event time, not the UTC prefix or the day they reach the server.
        var resolved = payload
        if kind == "focus_session", resolved["sessionDate"] == nil, let createdAt,
           let date = ISO8601DateFormatter().date(from: createdAt) {
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
            if let year = parts.year, let month = parts.month, let day = parts.day {
                resolved["sessionDate"] = String(format: "%04d-%02d-%02d", year, month, day)
            }
        }
        self.payload = resolved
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

    public let eventErrors: [String: String]?
    public let snapshot: PlatformGrowthSnapshot?

    public init(appliedEventIds: [String], skippedEventIds: [String],
                eventErrors: [String: String]? = nil, snapshot: PlatformGrowthSnapshot? = nil) {
        self.eventErrors = eventErrors
        self.snapshot = snapshot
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

    enum CodingKeys: String, CodingKey {
        case id, pestType, refKey, label, sourceAppId, wrongCount, createdAt
    }

    public init(id: String, pestType: String = "stubborn_word", refKey: String, label: String, sourceAppId: String = "", wrongCount: Int = 3, createdAt: Int = 0) {
        self.id = id; self.pestType = pestType; self.refKey = refKey; self.label = label
        self.sourceAppId = sourceAppId; self.wrongCount = wrongCount; self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        pestType = try c.decodeIfPresent(String.self, forKey: .pestType) ?? "stubborn_word"
        refKey = try c.decodeIfPresent(String.self, forKey: .refKey) ?? ""
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? refKey
        sourceAppId = try c.decodeIfPresent(String.self, forKey: .sourceAppId) ?? ""
        wrongCount = try c.decodeIfPresent(Int.self, forKey: .wrongCount) ?? 3
        createdAt = try c.decodeIfPresent(Int.self, forKey: .createdAt) ?? 0
    }
}

public struct PlatformGrowthOutfitDTO: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String
    public let ticketCost: Int
    public let theme: String
    public let emoji: String

    enum CodingKeys: String, CodingKey {
        case id, name, description, ticketCost, theme, emoji
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "none"
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        ticketCost = try c.decodeIfPresent(Int.self, forKey: .ticketCost) ?? 0
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "classic"
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "🐱"
    }
}

public struct PlatformGrowthQuestRewardDTO: Codable, Equatable, Sendable {
    public let fertilizer: Int?
    public let tickets: Int?
    public let outfitId: String?
    public let seedSpeciesId: String?
    public let badge: String?

    enum CodingKeys: String, CodingKey {
        case fertilizer, tickets, outfitId, seedSpeciesId, badge
    }

    public init(fertilizer: Int? = nil, tickets: Int? = nil, outfitId: String? = nil, seedSpeciesId: String? = nil, badge: String? = nil) {
        self.fertilizer = fertilizer
        self.tickets = tickets
        self.outfitId = outfitId
        self.seedSpeciesId = seedSpeciesId
        self.badge = badge
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fertilizer = try c.decodeIfPresent(Int.self, forKey: .fertilizer)
        tickets = try c.decodeIfPresent(Int.self, forKey: .tickets)
        outfitId = try c.decodeIfPresent(String.self, forKey: .outfitId)
        seedSpeciesId = try c.decodeIfPresent(String.self, forKey: .seedSpeciesId)
        badge = try c.decodeIfPresent(String.self, forKey: .badge)
    }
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

    enum CodingKeys: String, CodingKey {
        case id, title, description, metricType, currentValue, targetValue, completed, claimed, claimable, reward
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        metricType = try c.decodeIfPresent(String.self, forKey: .metricType) ?? "study_days"
        currentValue = try c.decodeIfPresent(Int.self, forKey: .currentValue) ?? 0
        targetValue = try c.decodeIfPresent(Int.self, forKey: .targetValue) ?? 1
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? (currentValue >= targetValue)
        claimed = try c.decodeIfPresent(Bool.self, forKey: .claimed) ?? false
        claimable = try c.decodeIfPresent(Bool.self, forKey: .claimable) ?? (completed && !claimed)
        reward = try c.decodeIfPresent(PlatformGrowthQuestRewardDTO.self, forKey: .reward)
            ?? PlatformGrowthQuestRewardDTO(fertilizer: nil, tickets: nil, outfitId: nil, seedSpeciesId: nil, badge: nil)
    }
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

    enum CodingKeys: String, CodingKey {
        case id, title, subtitle, themeCode, startDate, endDate, isActive, quests
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        themeCode = try c.decodeIfPresent(String.self, forKey: .themeCode) ?? "christmas"
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate) ?? ""
        endDate = try c.decodeIfPresent(String.self, forKey: .endDate) ?? ""
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        quests = try c.decodeIfPresent([PlatformGrowthQuestDTO].self, forKey: .quests) ?? []
    }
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

    enum CodingKeys: String, CodingKey {
        case id, title, description, emoji, costType, costAmount, stockLimit, isActive
        case pendingCount, fulfilledCount, redeemedCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "🎁"
        costType = try c.decodeIfPresent(String.self, forKey: .costType) ?? "tickets"
        costAmount = try c.decodeIfPresent(Int.self, forKey: .costAmount) ?? 1
        stockLimit = try c.decodeIfPresent(Int.self, forKey: .stockLimit) ?? 0
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        pendingCount = try c.decodeIfPresent(Int.self, forKey: .pendingCount) ?? 0
        fulfilledCount = try c.decodeIfPresent(Int.self, forKey: .fulfilledCount) ?? 0
        redeemedCount = try c.decodeIfPresent(Int.self, forKey: .redeemedCount) ?? (pendingCount + fulfilledCount)
    }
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

    enum CodingKeys: String, CodingKey {
        case id, giftId, giftTitle, giftEmoji, costType, costAmount, status, parentNote, requestedAt, resolvedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        giftId = try c.decodeIfPresent(String.self, forKey: .giftId) ?? ""
        giftTitle = try c.decodeIfPresent(String.self, forKey: .giftTitle) ?? ""
        giftEmoji = try c.decodeIfPresent(String.self, forKey: .giftEmoji) ?? "🎁"
        costType = try c.decodeIfPresent(String.self, forKey: .costType) ?? "tickets"
        costAmount = try c.decodeIfPresent(Int.self, forKey: .costAmount) ?? 0
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        parentNote = try c.decodeIfPresent(String.self, forKey: .parentNote) ?? ""
        requestedAt = try c.decodeIfPresent(Int.self, forKey: .requestedAt) ?? 0
        resolvedAt = try c.decodeIfPresent(Int.self, forKey: .resolvedAt)
    }
}

public struct PlatformGrowthGiftRedeemResponse: Codable, Equatable, Sendable {
    public let redemption: PlatformGrowthGiftRedemptionDTO
    public let snapshot: PlatformGrowthSnapshot
}

/// The platform owns the spendable balance. Collection counts never decrease on redemption.
public struct PlatformLearningCards: Codable, Equatable, Sendable {
    public struct Wallet: Codable, Equatable, Sendable {
        public let available, locked, spent, earned: Int
        public let auto, manual, opening: Int
    }

    public struct Rule: Codable, Equatable, Sendable {
        public let on, bonus: Bool
        public let goal, qty: Int
        public let minScore: Int?
        public let description: String?

        public init(
            on: Bool,
            bonus: Bool,
            goal: Int,
            qty: Int,
            minScore: Int? = nil,
            description: String? = nil
        ) {
            self.on = on
            self.bonus = bonus
            self.goal = goal
            self.qty = qty
            self.minScore = minScore
            self.description = description
        }
    }

    public struct Card: Codable, Equatable, Sendable, Identifiable {
        public let id, name, subject, description: String
        public let earned, points: Int
        public let round: Rule
        public let bonusUsed: Bool
        public let manualOnly: Bool?
        public let minScore: Int?
        public var isManualOnly: Bool { manualOnly == true }
        public var isLit: Bool { earned > 0 }
        public var remaining: Int { max(0, round.goal - points) }
        public var requiredExamScore: Int? { minScore ?? round.minScore }
    }

    public let wallet: Wallet
    public let catalog: [Card]
    public let rules: [String: Rule]
    public let prices: [String: Int]
    public let cardsOnly: Bool
    public let revision: Int

    public func price(for product: String) -> Int? {
        guard cardsOnly, let amount = prices[product], (1...999).contains(amount) else { return nil }
        return amount
    }

    public func isActive(_ card: Card) -> Bool { rules[card.id]?.on ?? card.round.on }
}

public struct PlatformManualCardIssueRequest: Codable, Equatable, Sendable {
    public let requestId: String
    public let cardId: String
    public let quantity: Int
    public let day: String?
    public let reason: String?
    public let note: String?
    public let examSubject: String?
    public let examScore: Double?

    public init(
        requestId: String,
        cardId: String,
        quantity: Int,
        day: String? = nil,
        reason: String? = nil,
        note: String? = nil,
        examSubject: String? = nil,
        examScore: Double? = nil
    ) {
        self.requestId = requestId
        self.cardId = cardId
        self.quantity = quantity
        self.day = day
        self.reason = reason
        self.note = note
        self.examSubject = examSubject
        self.examScore = examScore
    }
}

public struct PlatformManualCardIssueReceipt: Codable, Equatable, Sendable {
    public let cardId: String
    public let name: String
    public let subject: String
    public let quantity: Int
    public let reason: String
    public let note: String
    public let examSubject: String?
    public let examScore: Double?
    public let firstLight: Bool
    public let newEarned: Int
    public let newAvailable: Int
}

public struct PlatformManualCardIssueResponse: Codable, Equatable, Sendable {
    public let duplicate: Bool
    public let issued: PlatformManualCardIssueReceipt
    public let snapshot: PlatformGrowthSnapshot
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
    public let learningCards: PlatformLearningCards?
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
        case growthRules, gifts, giftRedemptions, learningCards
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
        learningCards = try c.decodeIfPresent(PlatformLearningCards.self, forKey: .learningCards)
        gifts = try c.decodeIfPresent([PlatformGrowthGiftDTO].self, forKey: .gifts) ?? []
        giftRedemptions = try c.decodeIfPresent([PlatformGrowthGiftRedemptionDTO].self, forKey: .giftRedemptions) ?? []
        trees = try c.decodeIfPresent([PlatformGrowthTreeDTO].self, forKey: .trees) ?? []
        fruits = try c.decodeIfPresent([PlatformGrowthFruitDTO].self, forKey: .fruits) ?? []
        basket = try c.decodeIfPresent([String: PlatformGrowthBasketItemDTO].self, forKey: .basket) ?? [:]
        weekDays = try c.decodeIfPresent([PlatformGrowthWeekDayDTO].self, forKey: .weekDays) ?? []
    }
}
