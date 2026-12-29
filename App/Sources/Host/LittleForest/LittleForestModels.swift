import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Xiaomi Growth Native Little Forest (小米的小森林 · 坚持足迹 + 2.5D 大饼大院子)

enum ForestFruitShape: String, Codable, Equatable, Sendable {
    case round
    case peach
    case pear
    case twin
    case star
    case kumquat
}

struct ForestTreeSpecies: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let fruitName: String
    let emoji: String
    let snackName: String
    let petalHex: String
    let fruitHex: String
    let highlightHex: String
    let leafTintHex: String
    let shape: ForestFruitShape
    let rare: Bool

    var petalColor: Color { Color(xiaoyaHex: petalHex) ?? .white }
    var fruitColor: Color { Color(xiaoyaHex: fruitHex) ?? .red }
    var highlightColor: Color { Color(xiaoyaHex: highlightHex) ?? .pink }
    var leafTint: Color { Color(xiaoyaHex: leafTintHex) ?? .green }

    static let catalog: [ForestTreeSpecies] = [
        ForestTreeSpecies(id: "apple", name: "青红苹果树", fruitName: "脆甜苹果", emoji: "🍎", snackName: "苹果脆片", petalHex: "#FFF1F2", fruitHex: "#E05246", highlightHex: "#FDA4AF", leafTintHex: "#1B8A5A", shape: .round, rare: false),
        ForestTreeSpecies(id: "peach", name: "春日蜜桃树", fruitName: "水蜜桃", emoji: "🍑", snackName: "蜜桃饼干", petalHex: "#FBCFE8", fruitHex: "#F472B6", highlightHex: "#FCE7F3", leafTintHex: "#209464", shape: .peach, rare: false),
        ForestTreeSpecies(id: "orange", name: "阳光甜橙树", fruitName: "阳光甜橙", emoji: "🍊", snackName: "甜橙软糖", petalHex: "#FFFFFF", fruitHex: "#F59E0B", highlightHex: "#FDE68A", leafTintHex: "#15803D", shape: .round, rare: false),
        ForestTreeSpecies(id: "pear", name: "清露雪梨树", fruitName: "清露雪梨", emoji: "🍐", snackName: "雪梨润喉糖", petalHex: "#F8FAFC", fruitHex: "#EAB308", highlightHex: "#FEF08A", leafTintHex: "#229963", shape: .pear, rare: false),
        ForestTreeSpecies(id: "cherry", name: "红霞樱桃树", fruitName: "红霞樱桃", emoji: "🍒", snackName: "樱桃果酱饼", petalHex: "#FECDD3", fruitHex: "#BE123C", highlightHex: "#FDA4AF", leafTintHex: "#198754", shape: .twin, rare: false),
        ForestTreeSpecies(id: "starfruit", name: "星光果树", fruitName: "稀有星光果", emoji: "⭐", snackName: "星光脆酥", petalHex: "#FEF3C7", fruitHex: "#EAB308", highlightHex: "#FFFBEB", leafTintHex: "#0F766E", shape: .star, rare: true),
        ForestTreeSpecies(id: "christmas", name: "圣诞星愿树", fruitName: "圣诞星愿果", emoji: "🎄", snackName: "圣诞姜饼星", petalHex: "#FEF08A", fruitHex: "#DC2626", highlightHex: "#FDE047", leafTintHex: "#145A32", shape: .star, rare: true),
        ForestTreeSpecies(id: "kumquat", name: "新春金桔树", fruitName: "大吉金桔", emoji: "🍊", snackName: "蜜渍金桔糖", petalHex: "#FFFBEB", fruitHex: "#F59E0B", highlightHex: "#FDE047", leafTintHex: "#166534", shape: .kumquat, rare: true),
    ]

    static func resolve(_ id: String) -> ForestTreeSpecies {
        catalog.first { $0.id == id } ?? catalog[0]
    }
}

struct ForestTreeInstance: Identifiable, Codable, Equatable, Sendable {
    let id: Int
    var speciesId: String
    var seed: Int
    var energy: Int
    var slot: Int
    var isPrimary: Bool
    var fruitCycleEnergy: Int

    var species: ForestTreeSpecies { ForestTreeSpecies.resolve(speciesId) }

    var stage: Int { GrowthStageRules.stage(forEnergy: energy) }
    var stageName: String { GrowthStageRules.stageName(forStage: stage) }
    var nextHint: String { GrowthStageRules.nextHint(forStage: stage) }
    var remainingToNext: Int { GrowthStageRules.remainingToNext(energy: energy, fruitCycleEnergy: fruitCycleEnergy) }
}

enum ForestFruitState: String, Codable, Equatable, Sendable {
    case ripe
    case fallen
}

struct ForestFruitInstance: Identifiable, Codable, Equatable, Sendable {
    let id: Int
    let treeId: Int
    let speciesId: String
    let branchSlot: Int
    var state: ForestFruitState
    var sproutEnergy: Int
    var groundX: Double
    var groundY: Double

    var species: ForestTreeSpecies { ForestTreeSpecies.resolve(speciesId) }
}

struct ForestBasketItem: Codable, Equatable, Sendable {
    var pickedCount: Int
    var availableCount: Int
}

struct ForestWeekDayRecord: Identifiable, Codable, Equatable, Sendable {
    let id: Int // 0 = Mon ... 6 = Sun
    let label: String
    var rounds: Int
    var focusMinutes: Int
}

struct ForestScarfOption: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let speciesId: String?
    let mainHex: String
    let lightHex: String
    let sparkle: Bool

    var mainColor: Color { Color(xiaoyaHex: mainHex) ?? .blue }
    var lightColor: Color { Color(xiaoyaHex: lightHex) ?? .blue }

    static let all: [ForestScarfOption] = [
        ForestScarfOption(id: "classic", name: "原版灰蓝", speciesId: nil, mainHex: "#5C7C93", lightHex: "#7FA1B8", sparkle: false),
        ForestScarfOption(id: "apple", name: "苹果红", speciesId: "apple", mainHex: "#D9534F", lightHex: "#F07D79", sparkle: false),
        ForestScarfOption(id: "peach", name: "蜜桃粉", speciesId: "peach", mainHex: "#E484A8", lightHex: "#F6B2CB", sparkle: false),
        ForestScarfOption(id: "orange", name: "甜橙橘", speciesId: "orange", mainHex: "#E69238", lightHex: "#F6B66C", sparkle: false),
        ForestScarfOption(id: "pear", name: "雪梨黄", speciesId: "pear", mainHex: "#D4B038", lightHex: "#EAD06E", sparkle: false),
        ForestScarfOption(id: "cherry", name: "樱桃红", speciesId: "cherry", mainHex: "#A8284B", lightHex: "#CE4E71", sparkle: false),
        ForestScarfOption(id: "starfruit", name: "星光金", speciesId: "starfruit", mainHex: "#DFAD2C", lightHex: "#FFE382", sparkle: true),
        ForestScarfOption(id: "crimson_gold", name: "新春福红", speciesId: nil, mainHex: "#C92A2A", lightHex: "#F4C24D", sparkle: true),
        ForestScarfOption(id: "starry_midnight", name: "跨年星蓝", speciesId: nil, mainHex: "#243B6B", lightHex: "#7FA8E8", sparkle: true),
    ]

    static func resolve(_ id: String) -> ForestScarfOption {
        all.first { $0.id == id } ?? all[0]
    }
}

struct ForestPestItem: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let pestType: String
    let refKey: String
    let label: String
    let sourceAppId: String
    let wrongCount: Int
}

/// Quoted at the time the child opens the confirmation. Never derive a new price on confirm.
struct ForestCardPurchase: Identifiable {
    enum Product {
        case scarf(ForestScarfOption)
        case outfit(ForestOutfitOption)
    }

    let product: Product
    let amount: Int
    let id = UUID().uuidString.lowercased()

    var title: String {
        switch product {
        case .scarf(let scarf): return scarf.name + "围巾"
        case .outfit(let outfit): return XiaoyaTextSanitizer.clean(outfit.name)
        }
    }

    var event: PlatformGrowthSyncEvent {
        let kind: String
        var payload: [String: String] = ["cardCost": String(amount)]
        switch product {
        case .scarf(let scarf):
            kind = "dye_scarf"
            payload["scarfId"] = scarf.id
        case .outfit(let outfit):
            kind = "buy_outfit"
            payload["outfitId"] = outfit.id
        }
        return PlatformGrowthSyncEvent(eventId: id, kind: kind, sourceAppId: "os.forest", payload: payload)
    }

    func isUnlocked(in snapshot: PlatformGrowthSnapshot) -> Bool {
        switch product {
        case .scarf(let scarf): return snapshot.unlockedScarves.contains(scarf.id)
        case .outfit(let outfit): return snapshot.unlockedOutfits.contains(outfit.id)
        }
    }
}

struct ForestOutfitOption: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
    let ticketCost: Int
    let theme: String
    let emoji: String

    static let defaultCatalog: [ForestOutfitOption] = [
        ForestOutfitOption(id: "none", name: "自然小毛发", description: "原版可爱的小肥狗大饼", ticketCost: 0, theme: "classic", emoji: "🐶"),
        ForestOutfitOption(id: "santa_suit", name: "圣诞小红帽套装", description: "圣诞红白绒毛帽 + 暖暖圣诞斗篷", ticketCost: 8, theme: "christmas", emoji: "🎅"),
        ForestOutfitOption(id: "winter_cape", name: "冬日雪花斗篷", description: "天蓝色绒边雪花小披风", ticketCost: 5, theme: "winter", emoji: "🧣"),
        ForestOutfitOption(id: "star_crown", name: "星光小皇冠", description: "闪闪发光的小学霸金色皇冠", ticketCost: 6, theme: "star", emoji: "👑"),
        ForestOutfitOption(id: "newyear_tophat", name: "元旦星辉礼帽装", description: "午夜蓝金星小礼帽 + 暖金领结与星芒披肩，陪你跨年许愿", ticketCost: 5, theme: "newyear", emoji: "🎩"),
        ForestOutfitOption(id: "fortune_tang", name: "福运锦袍唐装", description: "朱红镶金瓜皮小帽 + 盘扣锦领与福字玉佩，喜气拜大年", ticketCost: 6, theme: "spring", emoji: "🧧"),
        ForestOutfitOption(id: "spring_lion", name: "新春醒狮贺岁装", description: "红金毛绒醒狮头套 + 祥云斗篷与金铃铛，新年招福纳祥", ticketCost: 8, theme: "spring", emoji: "🦁"),
    ]
}

struct ForestQuestReward: Codable, Equatable, Sendable {
    let fertilizer: Int
    let tickets: Int
    let outfitId: String?
    let seedSpeciesId: String?
    let badge: String?
}

struct ForestQuestItem: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let description: String
    let metricType: String
    var currentValue: Int
    let targetValue: Int
    var completed: Bool
    var claimed: Bool
    var claimable: Bool
    let reward: ForestQuestReward
}

struct ForestCampaignItem: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let themeCode: String
    let startDate: String
    let endDate: String
    let isActive: Bool
    var quests: [ForestQuestItem]
}

struct ForestGrowthRules: Codable, Equatable, Sendable {
    var dictationMinAccuracy: Double = 0.60
    var dictationExcellentAccuracy: Double = 0.90
    var handwritingMinScore: Int = 12
    var handwritingExcellentScore: Int = 22
    var pestWrongThreshold: Int = 3
    var enablePests: Bool = true
    var thirstyDaysThreshold: Int = 2
    var enableThirsty: Bool = true
    var fertilizerEnergy: Int = 15

    static let `default` = ForestGrowthRules()
}

struct ForestGiftItem: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let description: String
    let emoji: String
    let costType: String // cards | tickets | fruits | stars | energy
    let costAmount: Int
    let stockLimit: Int
    let isActive: Bool
    var pendingCount: Int
    var fulfilledCount: Int
    var redeemedCount: Int

    var isRepeatRequest: Bool { costType == "cards" && pendingCount > 0 }
    var isMilestone: Bool { costType == "energy" }
    var isSoldOut: Bool { stockLimit > 0 && redeemedCount >= stockLimit }

    var costDisplayText: String {
        XiaoyaCollectionSymbols.cleanCostText(costType: costType, amount: costAmount)
    }

    static let defaultExamples: [ForestGiftItem] = [
        ForestGiftItem(
            id: "gift_snack_local",
            title: "周末挑一份喜欢的小点心",
            description: "攒够 5 张装扮礼券即可向爸妈申请兑换",
            emoji: "🍦",
            costType: "tickets",
            costAmount: 5,
            stockLimit: 0,
            isActive: true,
            pendingCount: 0,
            fulfilledCount: 0,
            redeemedCount: 0
        ),
        ForestGiftItem(
            id: "gift_xmas_local",
            title: "圣诞心愿小礼物",
            description: "小森林累计满 300 能量里程碑即可申请领取 1 次（不扣除能量）",
            emoji: "🎁",
            costType: "energy",
            costAmount: 300,
            stockLimit: 1,
            isActive: true,
            pendingCount: 0,
            fulfilledCount: 0,
            redeemedCount: 0
        ),
    ]
}

struct ForestGiftRedemption: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let giftId: String
    let giftTitle: String
    let giftEmoji: String
    let costType: String
    let costAmount: Int
    let status: String // pending | fulfilled | rejected
    let parentNote: String
    let requestedAt: Int
    let resolvedAt: Int?
}

struct GiftCelebrationEvent: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case wishGift(costType: String)
        case outfit(outfitId: String)
        case scarf(scarfId: String)
    }

    let id: String
    let title: String
    let costLabel: String
    let subtitle: String
    let kind: Kind

    init(
        id: String = UUID().uuidString.lowercased(),
        title: String,
        costLabel: String,
        subtitle: String,
        kind: Kind
    ) {
        self.id = id
        self.title = title
        self.costLabel = costLabel
        self.subtitle = subtitle
        self.kind = kind
    }
}

struct CardIssueCelebrationEvent: Identifiable, Equatable, Sendable {
    let id: String
    let cardId: String
    let cardName: String
    let subject: String
    let quantity: Int
    let reason: String
    let note: String
    let examSubject: String?
    let examScore: Double?
    let firstLight: Bool
    let newEarned: Int
    let newAvailable: Int

    init(
        id: String = UUID().uuidString.lowercased(),
        cardId: String,
        cardName: String,
        subject: String,
        quantity: Int,
        reason: String,
        note: String = "",
        examSubject: String? = nil,
        examScore: Double? = nil,
        firstLight: Bool,
        newEarned: Int,
        newAvailable: Int
    ) {
        self.id = id
        self.cardId = cardId
        self.cardName = cardName
        self.subject = subject
        self.quantity = quantity
        self.reason = reason
        self.note = note
        self.examSubject = examSubject
        self.examScore = examScore
        self.firstLight = firstLight
        self.newEarned = newEarned
        self.newAvailable = newAvailable
    }

    var formattedExamScore: String? {
        guard let examScore else { return nil }
        if abs(examScore.rounded() - examScore) < 0.001 {
            return String(Int(examScore.rounded()))
        }
        return String(format: "%.1f", examScore)
    }
}

struct LittleForestSnapshot: Codable, Equatable, Sendable {
    var trees: [ForestTreeInstance]
    var fruits: [ForestFruitInstance]
    var basket: [String: ForestBasketItem]
    var starBalance: Int
    var totalEnergy: Int
    var totalSessions: Int
    var totalFocusMinutes: Int
    var streakDays: Int
    var affection: Int
    var equippedScarf: String
    var unlockedScarves: [String]
    var weekDays: [ForestWeekDayRecord]
    var nextTreeId: Int
    var nextFruitId: Int
    var hasStudyActivity: Bool
    var fertilizerBalance: Int = 0
    var outfitTickets: Int = 0
    var equippedOutfit: String = "none"
    var unlockedOutfits: [String] = ["none"]
    var seedInventory: [String: Int] = [:]
    var activePests: [ForestPestItem] = []
    var pestSlowdownActive: Bool = false
    var isThirsty: Bool = false
    var daysInactive: Int = 0
    var outfitCatalog: [ForestOutfitOption] = ForestOutfitOption.defaultCatalog
    var campaigns: [ForestCampaignItem] = []
    var growthRules: ForestGrowthRules = .default
    var learningCards: PlatformLearningCards?
    var cardOwnerKey: String?
    var cardsOnly: Bool { learningCards?.cardsOnly == true }
    var gifts: [ForestGiftItem] = ForestGiftItem.defaultExamples
    var giftRedemptions: [ForestGiftRedemption] = []

    enum CodingKeys: String, CodingKey {
        case trees, fruits, basket, starBalance, totalEnergy, totalSessions, totalFocusMinutes
        case streakDays, affection, equippedScarf, unlockedScarves, weekDays, nextTreeId, nextFruitId, hasStudyActivity
        case fertilizerBalance, outfitTickets, equippedOutfit, unlockedOutfits, seedInventory
        case activePests, pestSlowdownActive, isThirsty, daysInactive, outfitCatalog, campaigns
        case growthRules, gifts, giftRedemptions, learningCards, cardOwnerKey
    }

    init(
        trees: [ForestTreeInstance],
        fruits: [ForestFruitInstance],
        basket: [String: ForestBasketItem],
        starBalance: Int,
        totalEnergy: Int,
        totalSessions: Int,
        totalFocusMinutes: Int,
        streakDays: Int,
        affection: Int,
        equippedScarf: String,
        unlockedScarves: [String],
        weekDays: [ForestWeekDayRecord],
        nextTreeId: Int,
        nextFruitId: Int,
        hasStudyActivity: Bool,
        fertilizerBalance: Int = 0,
        outfitTickets: Int = 0,
        equippedOutfit: String = "none",
        unlockedOutfits: [String] = ["none"],
        seedInventory: [String: Int] = [:],
        activePests: [ForestPestItem] = [],
        pestSlowdownActive: Bool = false,
        isThirsty: Bool = false,
        daysInactive: Int = 0,
        outfitCatalog: [ForestOutfitOption] = ForestOutfitOption.defaultCatalog,
        campaigns: [ForestCampaignItem] = [],
        growthRules: ForestGrowthRules = .default,
        learningCards: PlatformLearningCards? = nil,
        gifts: [ForestGiftItem] = ForestGiftItem.defaultExamples,
        giftRedemptions: [ForestGiftRedemption] = []
    ) {
        self.trees = trees
        self.fruits = fruits
        self.basket = basket
        self.starBalance = starBalance
        self.totalEnergy = totalEnergy
        self.totalSessions = totalSessions
        self.totalFocusMinutes = totalFocusMinutes
        self.streakDays = streakDays
        self.affection = affection
        self.equippedScarf = equippedScarf
        self.unlockedScarves = unlockedScarves
        self.weekDays = weekDays
        self.nextTreeId = nextTreeId
        self.nextFruitId = nextFruitId
        self.hasStudyActivity = hasStudyActivity
        self.fertilizerBalance = fertilizerBalance
        self.outfitTickets = outfitTickets
        self.equippedOutfit = equippedOutfit
        self.unlockedOutfits = unlockedOutfits
        self.seedInventory = seedInventory
        self.activePests = activePests
        self.pestSlowdownActive = pestSlowdownActive
        self.isThirsty = isThirsty
        self.daysInactive = daysInactive
        self.outfitCatalog = outfitCatalog
        self.campaigns = campaigns
        self.growthRules = growthRules
        self.learningCards = learningCards
        self.gifts = gifts
        self.giftRedemptions = giftRedemptions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trees = try c.decode([ForestTreeInstance].self, forKey: .trees)
        fruits = try c.decode([ForestFruitInstance].self, forKey: .fruits)
        basket = try c.decode([String: ForestBasketItem].self, forKey: .basket)
        starBalance = try c.decode(Int.self, forKey: .starBalance)
        totalEnergy = try c.decode(Int.self, forKey: .totalEnergy)
        totalSessions = try c.decode(Int.self, forKey: .totalSessions)
        totalFocusMinutes = try c.decode(Int.self, forKey: .totalFocusMinutes)
        streakDays = try c.decode(Int.self, forKey: .streakDays)
        affection = try c.decode(Int.self, forKey: .affection)
        equippedScarf = try c.decode(String.self, forKey: .equippedScarf)
        unlockedScarves = try c.decode([String].self, forKey: .unlockedScarves)
        weekDays = try c.decode([ForestWeekDayRecord].self, forKey: .weekDays)
        nextTreeId = try c.decode(Int.self, forKey: .nextTreeId)
        nextFruitId = try c.decode(Int.self, forKey: .nextFruitId)
        hasStudyActivity = try c.decode(Bool.self, forKey: .hasStudyActivity)
        fertilizerBalance = try c.decodeIfPresent(Int.self, forKey: .fertilizerBalance) ?? 0
        outfitTickets = try c.decodeIfPresent(Int.self, forKey: .outfitTickets) ?? 0
        equippedOutfit = try c.decodeIfPresent(String.self, forKey: .equippedOutfit) ?? "none"
        unlockedOutfits = try c.decodeIfPresent([String].self, forKey: .unlockedOutfits) ?? ["none"]
        seedInventory = try c.decodeIfPresent([String: Int].self, forKey: .seedInventory) ?? [:]
        activePests = try c.decodeIfPresent([ForestPestItem].self, forKey: .activePests) ?? []
        pestSlowdownActive = try c.decodeIfPresent(Bool.self, forKey: .pestSlowdownActive) ?? !activePests.isEmpty
        isThirsty = try c.decodeIfPresent(Bool.self, forKey: .isThirsty) ?? false
        daysInactive = try c.decodeIfPresent(Int.self, forKey: .daysInactive) ?? 0
        outfitCatalog = try c.decodeIfPresent([ForestOutfitOption].self, forKey: .outfitCatalog) ?? ForestOutfitOption.defaultCatalog
        campaigns = try c.decodeIfPresent([ForestCampaignItem].self, forKey: .campaigns) ?? []
        growthRules = try c.decodeIfPresent(ForestGrowthRules.self, forKey: .growthRules) ?? .default
        learningCards = try c.decodeIfPresent(PlatformLearningCards.self, forKey: .learningCards)
        cardOwnerKey = try c.decodeIfPresent(String.self, forKey: .cardOwnerKey)
        gifts = try c.decodeIfPresent([ForestGiftItem].self, forKey: .gifts) ?? ForestGiftItem.defaultExamples
        giftRedemptions = try c.decodeIfPresent([ForestGiftRedemption].self, forKey: .giftRedemptions) ?? []
    }

    /// Clean blank ledger for a new child account (0 sessions, 0 minutes, 1 Lv.1 starter sprout).
    static func fresh() -> LittleForestSnapshot {
        let labels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let days = labels.enumerated().map { idx, lbl in
            ForestWeekDayRecord(id: idx, label: lbl, rounds: 0, focusMinutes: 0)
        }
        return LittleForestSnapshot(
            trees: [
                ForestTreeInstance(id: 1, speciesId: "apple", seed: 104729, energy: 0, slot: 0, isPrimary: true, fruitCycleEnergy: 0),
            ],
            fruits: [],
            basket: [:],
            starBalance: 0,
            totalEnergy: 0,
            totalSessions: 0,
            totalFocusMinutes: 0,
            streakDays: 0,
            affection: 0,
            equippedScarf: "classic",
            unlockedScarves: ["classic"],
            weekDays: days,
            nextTreeId: 2,
            nextFruitId: 1,
            hasStudyActivity: false
        )
    }

    /// Pre-populated demo data strictly for explicit SwiftUI previews or manual demo inspection.
    static func demoPreview() -> LittleForestSnapshot {
        let todayIdx = Self.currentWeekdayIndex()
        let labels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        let days = labels.enumerated().map { idx, lbl -> ForestWeekDayRecord in
            if idx < todayIdx && idx >= max(0, todayIdx - 2) {
                return ForestWeekDayRecord(id: idx, label: lbl, rounds: 1, focusMinutes: 25 + idx * 5)
            }
            return ForestWeekDayRecord(id: idx, label: lbl, rounds: 0, focusMinutes: 0)
        }
        return LittleForestSnapshot(
            trees: [
                ForestTreeInstance(id: 1, speciesId: "apple", seed: 104729, energy: 300, slot: 0, isPrimary: true, fruitCycleEnergy: 6),
                ForestTreeInstance(id: 2, speciesId: "peach", seed: 208391, energy: 245, slot: 1, isPrimary: false, fruitCycleEnergy: 0),
                ForestTreeInstance(id: 3, speciesId: "orange", seed: 319043, energy: 52, slot: 5, isPrimary: false, fruitCycleEnergy: 0),
                ForestTreeInstance(id: 4, speciesId: "pear", seed: 427181, energy: 14, slot: 6, isPrimary: false, fruitCycleEnergy: 0),
            ],
            fruits: [
                ForestFruitInstance(id: 1, treeId: 1, speciesId: "apple", branchSlot: 0, state: .ripe, sproutEnergy: 0, groundX: 1188, groundY: 684),
                ForestFruitInstance(id: 2, treeId: 1, speciesId: "apple", branchSlot: 1, state: .ripe, sproutEnergy: 0, groundX: 1052, groundY: 688),
                ForestFruitInstance(id: 3, treeId: 1, speciesId: "cherry", branchSlot: 2, state: .fallen, sproutEnergy: 14, groundX: 1212, groundY: 696),
            ],
            basket: [
                "apple": ForestBasketItem(pickedCount: 3, availableCount: 2),
                "peach": ForestBasketItem(pickedCount: 1, availableCount: 1),
            ],
            starBalance: 6,
            totalEnergy: 611,
            totalSessions: 4,
            totalFocusMinutes: 85,
            streakDays: 3,
            affection: 18,
            equippedScarf: "classic",
            unlockedScarves: ["classic"],
            weekDays: days,
            nextTreeId: 5,
            nextFruitId: 4,
            hasStudyActivity: false
        )
    }

    static func currentWeekdayIndex() -> Int {
        // Calendar weekday: 1 = Sun, 2 = Mon ... 7 = Sat -> map to 0 = Mon ... 6 = Sun
        let wd = Calendar.current.component(.weekday, from: Date())
        return (wd + 5) % 7
    }
}
