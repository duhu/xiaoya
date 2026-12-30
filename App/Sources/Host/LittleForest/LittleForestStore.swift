import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Little Forest Persistent Store

@MainActor
final class LittleForestStore: ObservableObject {
    static let maxTrees = 18
    static let maxRipePerTree = 6
    static let sproutEnergyCost = 20
    static let energyPerStar = 3

    private static let storageKey = "xiaoya.nativeLittleForest.snapshot.v1"
    private static let pendingEventsKey = "xiaoya.nativeLittleForest.pendingEvents.v1"

    @Published var snapshot: LittleForestSnapshot
    private var legacyPendingEvents: [QueuedGrowthEvent] = []
    private var growthStore: GRDBGrowthStore?
    private var committedSnapshot: LittleForestSnapshot?
    private var startupCardSnapshot: LittleForestSnapshot?
    var onWardrobeRestored: ((LittleForestSnapshot) -> Void)?
    @Published var toastMessage: String? = nil

    @Published var cardPurchaseInFlight = false
    @Published var cardIssueInFlight = false
    @Published var cardSyncUnavailable = false
    @Published var activeGiftCelebration: GiftCelebrationEvent? = nil
    @Published var activeCardIssueCelebration: CardIssueCelebrationEvent? = nil
    var growthScope: PlatformGrowthScope? {
        didSet {
            guard oldValue != growthScope || startupCardSnapshot != nil else { return }
            if let cache = startupCardSnapshot, let scope = growthScope, cache.cardOwnerKey == scope.ownerKey {
                snapshot.learningCards = cache.learningCards
                snapshot.cardOwnerKey = cache.cardOwnerKey
                snapshot.gifts = cache.gifts
                snapshot.giftRedemptions = cache.giftRedemptions
                cardSyncUnavailable = true
            } else if growthScope == nil || growthScope?.ownerKey != snapshot.cardOwnerKey {
                clearCardData()
            }
            startupCardSnapshot = nil
            committedSnapshot = snapshot
        }
    }
    private var toastTask: Task<Void, Never>?

    private static var ledgerFileURL: URL? {
        let dir = XiaoyaAppEnvironment.userDataDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("growth_ledger.json")
    }

    init() {
        if let fileURL = Self.ledgerFileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LittleForestSnapshot.self, from: data) {
            self.snapshot = decoded
        } else if let data = UserDefaults.standard.data(forKey: Self.storageKey),
                  let decoded = try? JSONDecoder().decode(LittleForestSnapshot.self, from: data) {
            self.snapshot = decoded
        } else {
            self.snapshot = LittleForestSnapshot.fresh()
        }
        if let evData = UserDefaults.standard.data(forKey: Self.pendingEventsKey),
           let evList = try? JSONDecoder().decode([QueuedGrowthEvent].self, from: evData) {
            self.legacyPendingEvents = evList
        }
        normalizeWardrobe()
        isolateCachedCards()
        committedSnapshot = snapshot
    }

    // Legacy ledgers may omit the two defaults. A saved appearance alone never grants ownership.
    private func normalizeWardrobe() {
        if !snapshot.unlockedScarves.contains("classic") { snapshot.unlockedScarves.insert("classic", at: 0) }
        if !snapshot.unlockedOutfits.contains("none") { snapshot.unlockedOutfits.insert("none", at: 0) }
        if !snapshot.unlockedScarves.contains(snapshot.equippedScarf)
            || !ForestScarfOption.all.contains(where: { $0.id == snapshot.equippedScarf }) {
            snapshot.equippedScarf = "classic"
        }
        if !snapshot.unlockedOutfits.contains(snapshot.equippedOutfit) {
            snapshot.equippedOutfit = "none"
        }
    }

    // Pairing arrives asynchronously. Never expose another household's balance during startup,
    // including when the app starts unpaired or an earlier snapshot has no owner information.
    private func isolateCachedCards() {
        startupCardSnapshot = nil
        if let owner = snapshot.cardOwnerKey, snapshot.learningCards != nil {
            if owner == growthScope?.ownerKey {
                cardSyncUnavailable = true
                return
            }
            if growthScope == nil { startupCardSnapshot = snapshot }
        }
        clearCardData()
    }

    private func clearCardData() {
        snapshot.learningCards = nil
        snapshot.cardOwnerKey = nil
        snapshot.gifts.removeAll { $0.costType == "cards" }
        snapshot.giftRedemptions.removeAll { $0.costType == "cards" }
        cardSyncUnavailable = false
    }

    func attachGrowthStore(_ store: GRDBGrowthStore) {
        do {
            let initial = try JSONEncoder().encode(startupCardSnapshot ?? snapshot)
            let saved = try store.loadOrMigrate(snapshot: initial, events: legacyPendingEvents)
            snapshot = try JSONDecoder().decode(LittleForestSnapshot.self, from: saved)
            normalizeWardrobe()
            isolateCachedCards()
            committedSnapshot = snapshot
            legacyPendingEvents.removeAll()
            growthStore = store
            onWardrobeRestored?(snapshot)
        } catch {
            showToast("无法打开成长账本，请检查本机存储。")
        }
    }

    private func save() {
        _ = commit()
    }

    private func commit(event: QueuedGrowthEvent? = nil) -> Bool {
        do {
            let data = try JSONEncoder().encode(snapshot)
            if let growthStore {
                guard try growthStore.save(snapshot: data, event: event) else {
                    if let committedSnapshot { snapshot = committedSnapshot }
                    return false
                }
            } else {
                var pending = legacyPendingEvents
                if let event {
                    guard !legacyPendingEvents.contains(where: { $0.id == event.id && $0.scope == event.scope }) else {
                        if let committedSnapshot { snapshot = committedSnapshot }
                        return false
                    }
                    pending.append(event)
                }
                let pendingData = try JSONEncoder().encode(pending)
                if let fileURL = Self.ledgerFileURL {
                    try data.write(to: fileURL, options: .atomic)
                }
                legacyPendingEvents = pending
                UserDefaults.standard.set(data, forKey: Self.storageKey)
                UserDefaults.standard.set(pendingData, forKey: Self.pendingEventsKey)
            }
            committedSnapshot = snapshot
            return true
        } catch {
            if let committedSnapshot { snapshot = committedSnapshot }
            showToast("成长记录保存失败，请重试。")
            return false
        }
    }

    func adoptLegacyDeviceQueue(for scope: PlatformGrowthScope) {
        do {
            try growthStore?.adoptLegacyDeviceQueue(for: scope)
        } catch {
            showToast("暂时无法读取旧版成长队列。")
        }
    }

    func pendingEvents(for scope: PlatformGrowthScope, limit: Int = 1) -> [QueuedGrowthEvent] {
        do {
            if let growthStore { return try growthStore.pending(for: scope, limit: limit) }
        } catch {
            showToast("暂时无法读取成长队列。")
            return []
        }
        return Array(legacyPendingEvents.lazy.filter { $0.scope?.ownerKey == scope.ownerKey }.prefix(limit))
    }

    @discardableResult
    func enqueueEvent(
        kind: String, sourceAppId: String = "os.core", payload: [String: String] = [:], eventId: String? = nil
    ) -> Bool {
        commit(event: QueuedGrowthEvent(
            eventId: eventId ?? UUID().uuidString.lowercased(),
            kind: kind, sourceAppId: sourceAppId, scope: growthScope, payload: payload
        ))
    }

    func markEventsSynced(ids: Set<String>, scope: PlatformGrowthScope) -> Bool {
        do {
            if let growthStore {
                try growthStore.acknowledge(ids, scope: scope)
            } else {
                legacyPendingEvents.removeAll { $0.scope?.ownerKey == scope.ownerKey && ids.contains($0.id) }
                save()
            }
            return true
        } catch {
            showToast("暂时无法保存成长回执，稍后会重新确认。")
            return false
        }
    }

    /// Hydrates the local growth ledger from the platform's authoritative snapshot.
    /// Skips overwriting when the current device scope still has unsent local offline events
    /// unless the user switched to a different family/device scope.
    @discardableResult
    func hydrateFromPlatform(_ remote: PlatformGrowthSnapshot, scope: PlatformGrowthScope) -> Bool {
        guard growthScope == scope else { return false }
        let scopeKey = scope.ownerKey
        let legacyKey = "\(scope.serviceURL.absoluteString)|\(scope.deviceId)"
        let lastScopeKey = UserDefaults.standard.string(forKey: "xiaoya.nativeLittleForest.lastHydratedScope.v1")
        let switchedScope = lastScopeKey != nil && lastScopeKey != scopeKey && lastScopeKey != legacyKey
        let hasUnsyncedForScope = !pendingEvents(for: scope).isEmpty
        if hasUnsyncedForScope && !switchedScope {
            return false
        }

        let mappedTrees: [ForestTreeInstance] = remote.trees.isEmpty
            ? [ForestTreeInstance(id: 1, speciesId: "apple", seed: 104729, energy: 0, slot: 0, isPrimary: true, fruitCycleEnergy: 0)]
            : remote.trees.map {
                ForestTreeInstance(
                    id: $0.id,
                    speciesId: $0.speciesId,
                    seed: $0.seed,
                    energy: $0.energy,
                    slot: $0.slot,
                    isPrimary: $0.isPrimary,
                    fruitCycleEnergy: $0.fruitCycleEnergy
                )
            }

        let mappedFruits: [ForestFruitInstance] = remote.fruits.map {
            ForestFruitInstance(
                id: $0.id,
                treeId: $0.treeId,
                speciesId: $0.speciesId,
                branchSlot: $0.branchSlot,
                state: $0.state == "fallen" ? .fallen : .ripe,
                sproutEnergy: $0.sproutEnergy,
                groundX: $0.groundX,
                groundY: $0.groundY
            )
        }

        var mappedBasket: [String: ForestBasketItem] = [:]
        for (speciesId, item) in remote.basket {
            mappedBasket[speciesId] = ForestBasketItem(pickedCount: item.pickedCount, availableCount: item.availableCount)
        }

        let mappedWeekDays: [ForestWeekDayRecord] = remote.weekDays.isEmpty
            ? LittleForestSnapshot.fresh().weekDays
            : remote.weekDays.map {
                ForestWeekDayRecord(id: $0.id, label: $0.label, rounds: $0.rounds, focusMinutes: $0.focusMinutes)
            }

        let nextTreeId = (mappedTrees.map(\.id).max() ?? 1) + 1
        let nextFruitId = (mappedFruits.map(\.id).max() ?? 0) + 1
        let scarves = remote.unlockedScarves.isEmpty ? ["classic"] : remote.unlockedScarves
        let mappedPests = remote.activePests.map {
            ForestPestItem(id: $0.id, pestType: $0.pestType, refKey: $0.refKey, label: $0.label, sourceAppId: $0.sourceAppId, wrongCount: $0.wrongCount)
        }
        let mappedOutfits = remote.outfitCatalog.isEmpty
            ? ForestOutfitOption.defaultCatalog
            : remote.outfitCatalog.map {
                ForestOutfitOption(id: $0.id, name: $0.name, description: $0.description, ticketCost: $0.ticketCost, theme: $0.theme, emoji: $0.emoji)
            }
        let mappedCampaigns = remote.campaigns.map { c in
            ForestCampaignItem(
                id: c.id,
                title: c.title,
                subtitle: c.subtitle,
                themeCode: c.themeCode,
                startDate: c.startDate,
                endDate: c.endDate,
                isActive: c.isActive,
                quests: c.quests.map { q in
                    ForestQuestItem(
                        id: q.id,
                        title: q.title,
                        description: q.description,
                        metricType: q.metricType,
                        currentValue: q.currentValue,
                        targetValue: q.targetValue,
                        completed: q.completed,
                        claimed: q.claimed,
                        claimable: q.claimable && !q.claimed,
                        reward: ForestQuestReward(
                            fertilizer: q.reward.fertilizer ?? 0,
                            tickets: q.reward.tickets ?? 0,
                            outfitId: q.reward.outfitId,
                            seedSpeciesId: q.reward.seedSpeciesId,
                            badge: q.reward.badge
                        )
                    )
                }
            )
        }

        let mappedRules = ForestGrowthRules(
            dictationMinAccuracy: remote.growthRules.dictationMinAccuracy,
            dictationExcellentAccuracy: remote.growthRules.dictationExcellentAccuracy,
            handwritingMinScore: remote.growthRules.handwritingMinScore,
            handwritingExcellentScore: remote.growthRules.handwritingExcellentScore,
            pestWrongThreshold: remote.growthRules.pestWrongThreshold,
            enablePests: remote.growthRules.enablePests,
            thirstyDaysThreshold: remote.growthRules.thirstyDaysThreshold,
            enableThirsty: remote.growthRules.enableThirsty,
            fertilizerEnergy: remote.growthRules.fertilizerEnergy
        )
        let mappedGifts = remote.gifts.map { g in
            ForestGiftItem(
                id: g.id, title: g.title, description: g.description, emoji: g.emoji,
                costType: g.costType, costAmount: g.costAmount, stockLimit: g.stockLimit,
                isActive: g.isActive, pendingCount: g.pendingCount, fulfilledCount: g.fulfilledCount,
                redeemedCount: g.redeemedCount
            )
        }
        let mappedRedemptions = remote.giftRedemptions.map { r in
            ForestGiftRedemption(
                id: r.id, giftId: r.giftId, giftTitle: r.giftTitle, giftEmoji: r.giftEmoji,
                costType: r.costType, costAmount: r.costAmount, status: r.status,
                parentNote: r.parentNote, requestedAt: r.requestedAt, resolvedAt: r.resolvedAt
            )
        }

        snapshot = LittleForestSnapshot(
            trees: mappedTrees,
            fruits: mappedFruits,
            basket: mappedBasket,
            starBalance: remote.starBalance,
            totalEnergy: remote.totalEnergy,
            totalSessions: remote.totalSessions,
            totalFocusMinutes: remote.totalFocusMinutes,
            streakDays: remote.streakDays,
            affection: remote.affection,
            equippedScarf: remote.equippedScarf.isEmpty ? "classic" : remote.equippedScarf,
            unlockedScarves: scarves,
            weekDays: mappedWeekDays,
            nextTreeId: nextTreeId,
            nextFruitId: nextFruitId,
            hasStudyActivity: remote.hasStudyActivity,
            fertilizerBalance: remote.fertilizerBalance,
            outfitTickets: remote.outfitTickets,
            equippedOutfit: remote.equippedOutfit.isEmpty ? "none" : remote.equippedOutfit,
            unlockedOutfits: remote.unlockedOutfits.isEmpty ? ["none"] : remote.unlockedOutfits,
            seedInventory: remote.seedInventory,
            activePests: mappedPests,
            pestSlowdownActive: remote.pestSlowdownActive,
            isThirsty: remote.isThirsty,
            daysInactive: remote.daysInactive,
            outfitCatalog: mappedOutfits,
            campaigns: mappedCampaigns,
            growthRules: mappedRules,
            learningCards: remote.learningCards,
            gifts: mappedGifts,
            giftRedemptions: mappedRedemptions
        )
        snapshot.cardOwnerKey = remote.learningCards == nil ? nil : scopeKey
        normalizeWardrobe()
        guard commit() else { return false }
        UserDefaults.standard.set(scopeKey, forKey: "xiaoya.nativeLittleForest.lastHydratedScope.v1")
        onWardrobeRestored?(snapshot)
        return true
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = XiaoyaTextSanitizer.clean(message)
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard let self, !Task.isCancelled else { return }
            self.toastMessage = nil
        }
    }

    var primaryTree: ForestTreeInstance {
        snapshot.trees.first(where: \.isPrimary)
            ?? snapshot.trees.first
            ?? ForestTreeInstance(id: 1, speciesId: "apple", seed: 104729, energy: 0, slot: 0, isPrimary: true, fruitCycleEnergy: 0)
    }

    var totalPickedFruits: Int {
        snapshot.basket.values.reduce(0) { $0 + $1.pickedCount }
    }

    var totalAvailableFruits: Int {
        snapshot.basket.values.reduce(0) { $0 + $1.availableCount }
    }

    var ripeFruitCount: Int {
        snapshot.fruits.filter { $0.state == .ripe }.count
    }

    var fallenSeedCount: Int {
        snapshot.fruits.filter { $0.state == .fallen }.count
    }

    var firstFallenSeed: ForestFruitInstance? {
        snapshot.fruits.first { $0.state == .fallen }
    }

    var unlockedSpeciesCount: Int {
        var ids = Set(snapshot.trees.map(\.speciesId))
        for (k, v) in snapshot.basket where v.pickedCount > 0 {
            ids.insert(k)
        }
        return ids.count
    }

    var weekFocusMinutes: Int {
        snapshot.weekDays.reduce(0) { $0 + $1.focusMinutes }
    }

    var weekActiveDays: Int {
        snapshot.weekDays.filter { $0.rounds > 0 }.count
    }

    func recordFocusSession(minutes: Int, energyCells: Int, goal: String = "专注学习") {
        let gainedEnergy = max(1, energyCells)
        let earnedStars = minutes >= 10 ? 2 : 1
        let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
        if let idx = snapshot.weekDays.firstIndex(where: { $0.id == todayIdx }) {
            let wasZero = snapshot.weekDays[idx].rounds == 0
            snapshot.weekDays[idx].rounds += 1
            snapshot.weekDays[idx].focusMinutes += max(1, minutes)
            if wasZero {
                snapshot.streakDays += 1
            }
        }
        snapshot.totalSessions += 1
        snapshot.totalFocusMinutes += max(1, minutes)
        snapshot.starBalance = min(20, snapshot.starBalance + earnedStars)
        grantEnergyToPrimaryTree(gainedEnergy)
        enqueueEvent(kind: "focus_session", sourceAppId: "os.focus", payload: [
            "sessionDate": PlatformHomeworkTask.localDay(),
            "goal": goal,
            "minutes": String(max(1, minutes)),
            "energy": String(gainedEnergy),
            "stars": String(earnedStars),
        ])
    }

    func applyExternalGrowthEvent(
        sourceAppId: String, kind: String, minutes: Int, energy: Int, stars: Int, note: String?, eventId: String?
    ) -> Bool {
        applyGrowthReward(minutes: minutes, energy: energy, stars: stars)
        return enqueueEvent(kind: "app_growth", sourceAppId: sourceAppId, payload: [
            "subkind": kind,
            "minutes": String(minutes),
            "energy": String(energy),
            "stars": String(stars),
            "note": note ?? "",
        ], eventId: eventId)
    }

    private func applyGrowthReward(minutes: Int, energy: Int, stars: Int) {
        snapshot.hasStudyActivity = true
        if minutes > 0 {
            let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
            if let idx = snapshot.weekDays.firstIndex(where: { $0.id == todayIdx }) {
                let wasZero = snapshot.weekDays[idx].rounds == 0
                snapshot.weekDays[idx].rounds += 1
                snapshot.weekDays[idx].focusMinutes += minutes
                if wasZero { snapshot.streakDays += 1 }
            }
            snapshot.totalFocusMinutes += minutes
        }
        if stars > 0 {
            snapshot.starBalance = min(20, snapshot.starBalance + stars)
        }
        if energy > 0 {
            grantEnergyToPrimaryTree(energy)
        }
    }

    func feedStarToPrimaryTree() -> Bool {
        feedStarToTree(id: primaryTree.id)
    }

    func feedStarToTree(id: Int) -> Bool {
        guard snapshot.starBalance >= 1 else {
            showToast("手上暂时没有专注小星星，完成一轮专注就能攒到啦")
            return false
        }
        guard let idx = snapshot.trees.firstIndex(where: { $0.id == id }) else { return false }
        snapshot.starBalance -= 1
        let prevStage = snapshot.trees[idx].stage
        let applied = grantEnergy(Self.energyPerStar, toTreeAt: idx, respectPestSlowdown: true)
        let updated = snapshot.trees[idx]
        if updated.stage > prevStage {
            showToast("成长啦！「\(updated.species.name)」升到 Lv.\(updated.stage) \(updated.stageName)！")
        } else {
            showToast("给「\(updated.species.name)」喂了 1 颗小星星，+\(applied) 能量！")
        }
        enqueueEvent(kind: "feed_star", sourceAppId: "os.forest", payload: [
            "treeSlot": String(updated.slot),
            "speciesId": updated.speciesId,
        ])
        return true
    }

#if DEBUG
    func advanceTreeNextStagePreview(id: Int) {
        guard let idx = snapshot.trees.firstIndex(where: { $0.id == id }) else { return }
        let cur = snapshot.trees[idx]
        let delta: Int
        switch cur.stage {
        case 1: delta = max(1, 30 - cur.energy)
        case 2: delta = max(1, 80 - cur.energy)
        case 3: delta = max(1, 150 - cur.energy)
        case 4: delta = max(1, 230 - cur.energy)
        case 5: delta = max(1, 300 - cur.energy)
        default: delta = max(1, 15 - cur.fruitCycleEnergy)
        }
        _ = grantEnergy(delta, toTreeAt: idx, respectPestSlowdown: false)
        let updated = snapshot.trees[idx]
        if cur.stage >= 6 {
            showToast("「\(updated.species.name)」又结出了一颗熟果，点果子即可采摘！")
        } else {
            showToast("「\(updated.species.name)」成长至 Lv.\(updated.stage) \(updated.stageName)！")
        }
        save()
    }
#endif

    private func grantEnergyToPrimaryTree(_ delta: Int) {
        guard let idx = snapshot.trees.firstIndex(where: \.isPrimary) ?? snapshot.trees.indices.first else { return }
        _ = grantEnergy(delta, toTreeAt: idx, respectPestSlowdown: true)
    }

    @discardableResult
    private func grantEnergy(_ delta: Int, toTreeAt idx: Int, respectPestSlowdown: Bool = true) -> Int {
        guard delta > 0 else { return 0 }
        let slowed = respectPestSlowdown && (snapshot.pestSlowdownActive || !snapshot.activePests.isEmpty)
        let effectiveDelta = slowed ? max(1, delta / 2) : delta
        let prevStage = snapshot.trees[idx].stage
        snapshot.totalEnergy += effectiveDelta
        snapshot.trees[idx].energy += effectiveDelta
        if snapshot.trees[idx].stage >= 6 && !slowed {
            let treeId = snapshot.trees[idx].id
            var ripeCount = snapshot.fruits.filter { $0.treeId == treeId && $0.state == .ripe }.count
            if prevStage < 6 {
                if ripeCount < Self.maxRipePerTree {
                    spawnRipeFruit(on: snapshot.trees[idx])
                    ripeCount += 1
                }
                let overflow = max(0, snapshot.trees[idx].energy - 300)
                snapshot.trees[idx].fruitCycleEnergy += overflow
            } else {
                snapshot.trees[idx].fruitCycleEnergy += effectiveDelta
            }
            while snapshot.trees[idx].fruitCycleEnergy >= 15 && ripeCount < Self.maxRipePerTree {
                snapshot.trees[idx].fruitCycleEnergy -= 15
                spawnRipeFruit(on: snapshot.trees[idx])
                ripeCount += 1
            }
            if ripeCount >= Self.maxRipePerTree {
                snapshot.trees[idx].fruitCycleEnergy = min(snapshot.trees[idx].fruitCycleEnergy, 14)
            }
        }
        return effectiveDelta
    }

    private func spawnRipeFruit(on tree: ForestTreeInstance) {
        let existingRipe = snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
        guard existingRipe.count < Self.maxRipePerTree else { return }
        let usedSlots = Set(existingRipe.map(\.branchSlot))
        let nextSlot = (0..<6).first { !usedSlots.contains($0) } ?? (existingRipe.count % 6)
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let fid = snapshot.nextFruitId
        snapshot.nextFruitId += 1
        let side: Double = (fid % 2 == 0) ? 1 : -1
        let gx = min(ForestYardGeometry.dropMaxX, max(160, pos.x + side * (pos.potted ? 108 : 74)))
        let gy = min(850, max(480, pos.y + (pos.potted ? 56 : 36)))
        snapshot.fruits.append(
            ForestFruitInstance(
                id: fid,
                treeId: tree.id,
                speciesId: tree.speciesId,
                branchSlot: nextSlot,
                state: .ripe,
                sproutEnergy: 0,
                groundX: gx,
                groundY: gy
            )
        )
    }

    @discardableResult
    func pickFruit(id: Int) -> ForestTreeSpecies? {
        guard let idx = snapshot.fruits.firstIndex(where: { $0.id == id && $0.state == .ripe }) else { return nil }
        let fruit = snapshot.fruits.remove(at: idx)
        let treeSlot = snapshot.trees.first(where: { $0.id == fruit.treeId })?.slot
        var entry = snapshot.basket[fruit.speciesId] ?? ForestBasketItem(pickedCount: 0, availableCount: 0)
        entry.pickedCount += 1
        entry.availableCount += 1
        snapshot.basket[fruit.speciesId] = entry
        snapshot.affection += 1
        var payload: [String: String] = ["speciesId": fruit.speciesId]
        if let treeSlot { payload["treeSlot"] = String(treeSlot) }
        enqueueEvent(kind: "pick_fruit", sourceAppId: "os.forest", payload: payload)
        showToast("摘下一颗\(fruit.species.fruitName)，放进果篮啦！")
        return fruit.species
    }

    func dropFruitToSprout(id: Int) -> Bool {
        guard snapshot.trees.count < Self.maxTrees else {
            showToast("小森林已经种满 \(Self.maxTrees) 棵树啦，把熟果摘进果篮吧！")
            return false
        }
        guard let idx = snapshot.fruits.firstIndex(where: { $0.id == id && $0.state == .ripe }) else { return false }
        let tree = snapshot.trees.first(where: { $0.id == snapshot.fruits[idx].treeId }) ?? primaryTree
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let side: Double = (id % 2 == 0) ? 1 : -1
        let baseOffset = pos.potted ? 104.0 : 72.0
        let offset = baseOffset + Double((id * 19) % 34)
        let spId = snapshot.fruits[idx].speciesId
        let gx = min(ForestYardGeometry.dropMaxX, max(160, pos.x + side * offset))
        let gy = min(850, max(480, pos.y + (pos.potted ? 56.0 : 36.0) + Double((id * 11) % 22)))
        snapshot.fruits[idx].state = .fallen
        snapshot.fruits[idx].sproutEnergy = 0
        snapshot.fruits[idx].groundX = gx
        snapshot.fruits[idx].groundY = gy
        enqueueEvent(kind: "drop_fruit", sourceAppId: "os.forest", payload: [
            "speciesId": spId,
            "treeSlot": String(tree.slot),
            "groundX": String(format: "%.2f", gx),
            "groundY": String(format: "%.2f", gy),
        ])
        showToast("果子落地啦！轻点地面果种喂小星星就能破土育苗")
        return true
    }

    func feedStarToSeed(id: Int) -> ForestTreeSpecies? {
        guard snapshot.starBalance >= 1 else {
            showToast("手上暂时没有小星星啦，去专注时钟攒几颗吧！")
            return nil
        }
        guard let idx = snapshot.fruits.firstIndex(where: { $0.id == id && $0.state == .fallen }) else { return nil }
        snapshot.starBalance -= 1
        snapshot.fruits[idx].sproutEnergy += Self.energyPerStar

        if snapshot.fruits[idx].sproutEnergy >= Self.sproutEnergyCost && snapshot.trees.count < Self.maxTrees {
            let fruit = snapshot.fruits.remove(at: idx)
            let ownedSpecies = Set(snapshot.trees.map(\.speciesId))
            let nextSpeciesId: String = {
                if !ownedSpecies.contains(fruit.speciesId) { return fruit.speciesId }
                if let unowned = ForestTreeSpecies.catalog.first(where: { !ownedSpecies.contains($0.id) && !$0.rare }) {
                    return unowned.id
                }
                if snapshot.trees.count >= 5 && !ownedSpecies.contains("starfruit") {
                    return "starfruit"
                }
                return fruit.speciesId
            }()
            let newTree = insertNewPrimaryTree(speciesId: nextSpeciesId, energy: 45)
            snapshot.affection += 3
            enqueueEvent(kind: "feed_seed", sourceAppId: "os.forest", payload: [
                "speciesId": fruit.speciesId,
                "sproutedSpeciesId": nextSpeciesId,
            ])
            showToast("新树苗破土啦！「\(newTree.species.name)」已搬进花盆成为桌面主树！")
            return newTree.species
        } else {
            let remain = max(1, Self.sproutEnergyCost - snapshot.fruits[idx].sproutEnergy)
            let spId = snapshot.fruits[idx].speciesId
            enqueueEvent(kind: "feed_seed", sourceAppId: "os.forest", payload: ["speciesId": spId])
            showToast("给休眠果种喂了 1 颗小星星，再攒 \(remain) 点能量就能破土发芽！")
            return nil
        }
    }

    func feedSnackToDabing(speciesId: String) -> ForestTreeSpecies? {
        guard var item = snapshot.basket[speciesId], item.availableCount > 0 else {
            showToast("果篮里这种果子已经吃光啦，等结新果再摘吧！")
            return nil
        }
        item.availableCount -= 1
        snapshot.basket[speciesId] = item
        snapshot.affection += 2
        let sp = ForestTreeSpecies.resolve(speciesId)
        enqueueEvent(kind: "feed_snack", sourceAppId: "os.forest", payload: ["speciesId": speciesId])
        showToast("喂大饼吃了 1 颗\(sp.fruitName)（\(sp.snackName)），大饼超开心！亲密 +2")
        return sp
    }

    @discardableResult
    func equipUnlockedScarf(_ scarfId: String) -> Bool {
        guard !cardPurchaseInFlight, snapshot.unlockedScarves.contains(scarfId),
              let scarf = ForestScarfOption.all.first(where: { $0.id == scarfId }) else { return false }
        if snapshot.equippedScarf == scarfId { return true }
        snapshot.equippedScarf = scarfId
        guard enqueueEvent(kind: "dye_scarf", sourceAppId: "os.forest", payload: ["scarfId": scarfId]) else {
            return false
        }
        showToast("大饼换上「\(scarf.name)」围巾啦！")
        return true
    }

    func selectOrDyeScarf(_ scarf: ForestScarfOption) -> (equipped: Bool, unlockedNow: Bool) {
        if snapshot.unlockedScarves.contains(scarf.id) {
            return (equipUnlockedScarf(scarf.id), false)
        }
        guard !cardPurchaseInFlight, !snapshot.cardsOnly else { return (false, false) }
        let resolvedSpeciesId: String? = {
            if let spId = scarf.speciesId {
                return (snapshot.basket[spId]?.availableCount ?? 0) > 0 ? spId : nil
            }
            return snapshot.basket
                .filter { $0.value.availableCount > 0 }
                .sorted { lhs, rhs in
                    if lhs.value.availableCount != rhs.value.availableCount {
                        return lhs.value.availableCount > rhs.value.availableCount
                    }
                    return lhs.key < rhs.key
                }
                .first?.key
        }()
        guard let spId = resolvedSpeciesId,
              var item = snapshot.basket[spId],
              item.availableCount > 0 else {
            let hint = scarf.speciesId == nil
                ? "果篮里暂时还没有熟果，先摘任意 1 颗果子来染「\(scarf.name)」围巾吧！"
                : "果篮里还没有足够的「\(scarf.name)」对应果子，先摘 1 颗来染色吧！"
            showToast(hint)
            return (false, false)
        }
        item.availableCount -= 1
        snapshot.basket[spId] = item
        snapshot.unlockedScarves.append(scarf.id)
        snapshot.equippedScarf = scarf.id
        snapshot.affection += 3
        guard enqueueEvent(kind: "dye_scarf", sourceAppId: "os.forest", payload: ["scarfId": scarf.id, "speciesId": spId]) else {
            return (false, false)
        }
        showToast("用 1 颗果子给大饼染好「\(scarf.name)」围巾啦！亲密 +3")
        return (true, true)
    }

    func petDabingInYard() {
        snapshot.affection += 1
        save()
    }

    // MARK: - Growth Engine v4 Actions (Fertilizer, Outfits, Themed Seeds, Quests)

    static let defaultFertilizerEnergy = 15

    var fertilizerEnergy: Int {
        max(5, snapshot.growthRules.fertilizerEnergy)
    }

    var claimableQuestCount: Int {
        snapshot.campaigns
            .filter(\.isActive)
            .flatMap(\.quests)
            .filter { $0.claimable && !$0.claimed }
            .count
    }

    var totalSeedCount: Int {
        snapshot.seedInventory.values.reduce(0, +)
    }

    var fulfilledGiftCount: Int {
        snapshot.giftRedemptions.filter { $0.status == "fulfilled" }.count
    }

    var pendingGiftCount: Int {
        snapshot.giftRedemptions.filter { $0.status == "pending" }.count
    }

    var dashboardBadgeCount: Int {
        claimableQuestCount + snapshot.activePests.count
    }

    func currentBalance(forCostType costType: String) -> Int {
        switch costType {
        case "cards": return snapshot.learningCards?.wallet.available ?? 0
        case "tickets": return snapshot.outfitTickets
        case "fruits": return totalAvailableFruits
        case "stars": return snapshot.starBalance
        case "energy": return snapshot.totalEnergy
        default: return 0
        }
    }

    var visibleGifts: [ForestGiftItem] {
        snapshot.gifts.filter { $0.isActive && (!snapshot.cardsOnly || $0.costType == "cards") }
    }

    var redeemableGiftCount: Int {
        visibleGifts.filter { canRedeemGift($0) }.count
    }

    func canRedeemGift(_ gift: ForestGiftItem) -> Bool {
        guard gift.isActive, !gift.isSoldOut, gift.costAmount > 0,
              (!snapshot.cardsOnly || gift.costType == "cards") else { return false }
        return currentBalance(forCostType: gift.costType) >= gift.costAmount
    }

    @discardableResult
    func requestGiftRedemption(_ gift: ForestGiftItem, eventId: String? = nil) -> Bool {
        guard !snapshot.cardsOnly, gift.costType != "cards" else { return false }
        guard gift.isActive else {
            showToast("这份心愿礼物暂未开放哦")
            return false
        }
        guard !gift.isSoldOut else {
            showToast("这份心愿礼物已经换满次数啦！")
            return false
        }
        let current = currentBalance(forCostType: gift.costType)
        guard current >= gift.costAmount else {
            showToast("距离「\(gift.title)」还差 \(gift.costAmount - current)，继续加油！")
            return false
        }

        // Optimistically deduct matching backend atomic semantics
        switch gift.costType {
        case "tickets":
            snapshot.outfitTickets = max(0, snapshot.outfitTickets - gift.costAmount)
        case "stars":
            snapshot.starBalance = max(0, snapshot.starBalance - gift.costAmount)
        case "fruits":
            var remain = gift.costAmount
            let sortedKeys = snapshot.basket.keys.sorted {
                let lhs = snapshot.basket[$0]?.availableCount ?? 0
                let rhs = snapshot.basket[$1]?.availableCount ?? 0
                if lhs != rhs { return lhs > rhs }
                return $0 < $1
            }
            for sp in sortedKeys where remain > 0 {
                guard var item = snapshot.basket[sp], item.availableCount > 0 else { continue }
                let take = min(remain, item.availableCount)
                item.availableCount -= take
                snapshot.basket[sp] = item
                remain -= take
            }
        case "energy":
            break // Milestone — never deducts energy
        default:
            return false
        }

        if let idx = snapshot.gifts.firstIndex(where: { $0.id == gift.id }) {
            snapshot.gifts[idx].fulfilledCount += 1
            snapshot.gifts[idx].redeemedCount += 1
        }
        let nowTs = Int(Date().timeIntervalSince1970)
        let localRedemption = ForestGiftRedemption(
            id: "gred_local_\(UUID().uuidString.prefix(10).lowercased())",
            giftId: gift.id,
            giftTitle: gift.title,
            giftEmoji: gift.emoji,
            costType: gift.costType,
            costAmount: gift.costAmount,
            status: "fulfilled",
            parentNote: "",
            requestedAt: nowTs,
            resolvedAt: nowTs
        )
        snapshot.giftRedemptions.insert(localRedemption, at: 0)
        guard enqueueEvent(kind: "request_gift", sourceAppId: "os.forest", payload: ["giftId": gift.id], eventId: eventId) else {
            return false
        }
        showToast("兑换成功！「\(XiaoyaTextSanitizer.clean(gift.title))」到手啦！")
        return true
    }

    @discardableResult
    func applyFertilizer(toTreeId id: Int? = nil) -> Bool {
        guard snapshot.fertilizerBalance >= 1 else {
            showToast("还没有成长肥料，认真完成今日默写或写字就能赚肥料啦！")
            return false
        }
        let targetId = id ?? primaryTree.id
        guard let idx = snapshot.trees.firstIndex(where: { $0.id == targetId }) else { return false }
        let boost = fertilizerEnergy
        snapshot.fertilizerBalance -= 1
        snapshot.affection += 2
        let prevStage = snapshot.trees[idx].stage
        _ = grantEnergy(boost, toTreeAt: idx, respectPestSlowdown: false)
        let updated = snapshot.trees[idx]
        guard enqueueEvent(kind: "apply_fertilizer", sourceAppId: "os.forest", payload: [
            "treeSlot": String(updated.slot),
            "speciesId": updated.speciesId,
        ]) else {
            return false
        }
        if updated.stage > prevStage {
            showToast("撒肥料升级啦！「\(updated.species.name)」升到 Lv.\(updated.stage) \(updated.stageName)！")
        } else {
            showToast("给「\(updated.species.name)」撒了 1 袋肥料，+\(boost) 能量！")
        }
        return true
    }

    @discardableResult
    func unequipOutfit() -> Bool {
        guard !cardPurchaseInFlight else { return false }
        if snapshot.equippedOutfit == "none" { return true }
        snapshot.equippedOutfit = "none"
        guard enqueueEvent(kind: "equip_outfit", sourceAppId: "os.forest", payload: ["outfitId": "none"]) else {
            return false
        }
        showToast("已摘下大饼的节日套装，恢复清爽原版～")
        return true
    }

    @discardableResult
    func equipUnlockedOutfit(_ outfitId: String) -> Bool {
        let trimmed = outfitId.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? "none" : trimmed
        if target == "none" {
            return unequipOutfit()
        }
        guard !cardPurchaseInFlight, snapshot.unlockedOutfits.contains(target) else { return false }
        if snapshot.equippedOutfit == target { return true }
        snapshot.equippedOutfit = target
        guard enqueueEvent(kind: "equip_outfit", sourceAppId: "os.forest", payload: ["outfitId": target]) else {
            return false
        }
        if let name = snapshot.outfitCatalog.first(where: { $0.id == target })?.name {
            showToast("大饼换上「\(name)」啦！")
        }
        return true
    }

    @discardableResult
    func buyOrEquipOutfit(_ outfit: ForestOutfitOption) -> (equipped: Bool, unlockedNow: Bool) {
        if snapshot.unlockedOutfits.contains(outfit.id) {
            return (equipUnlockedOutfit(outfit.id), false)
        }
        guard !cardPurchaseInFlight, !snapshot.cardsOnly else { return (false, false) }
        guard snapshot.outfitTickets >= outfit.ticketCost else {
            showToast("装扮礼券还差 \(outfit.ticketCost - snapshot.outfitTickets) 张，默写优秀或完成节日任务可赚礼券！")
            return (false, false)
        }
        snapshot.outfitTickets -= outfit.ticketCost
        snapshot.unlockedOutfits.append(outfit.id)
        snapshot.equippedOutfit = outfit.id
        snapshot.affection += 3
        guard enqueueEvent(kind: "buy_outfit", sourceAppId: "os.forest", payload: ["outfitId": outfit.id]) else {
            return (false, false)
        }
        showToast("兑换成功！大饼穿上「\(outfit.name)」啦！亲密 +3")
        return (true, true)
    }

    @discardableResult
    func plantSeed(speciesId: String) -> ForestTreeSpecies? {
        guard (snapshot.seedInventory[speciesId] ?? 0) >= 1 else {
            showToast("暂时没有这棵树的稀有树苗哦")
            return nil
        }
        guard snapshot.trees.count < Self.maxTrees else {
            showToast("小森林已经种满 \(Self.maxTrees) 棵树啦！")
            return nil
        }
        let nextCount = (snapshot.seedInventory[speciesId] ?? 1) - 1
        if nextCount <= 0 {
            snapshot.seedInventory.removeValue(forKey: speciesId)
        } else {
            snapshot.seedInventory[speciesId] = nextCount
        }
        let newTree = insertNewPrimaryTree(speciesId: speciesId, energy: 30)
        snapshot.affection += 4
        guard enqueueEvent(kind: "plant_seed", sourceAppId: "os.forest", payload: ["speciesId": speciesId]) else {
            return nil
        }
        showToast("种下「\(newTree.species.name)」并搬进花盆设为桌面主树啦！")
        return newTree.species
    }

    @discardableResult
    func setPrimaryTree(id: Int) -> Bool {
        guard let targetIdx = snapshot.trees.firstIndex(where: { $0.id == id }) else { return false }
        let target = snapshot.trees[targetIdx]
        if target.isPrimary && target.slot == 0 {
            showToast("「\(target.species.name)」已经是桌面主树啦！")
            return false
        }
        let oldSlot = target.slot
        if oldSlot != 0 {
            var usedSlots = Set(snapshot.trees.map(\.slot))
            let potHolderIndices = snapshot.trees.indices.filter { snapshot.trees[$0].slot == 0 && snapshot.trees[$0].id != id }
            for (offset, holderIdx) in potHolderIndices.enumerated() {
                if offset == 0 {
                    snapshot.trees[holderIdx].slot = oldSlot
                } else {
                    let openSlot = (1..<Self.maxTrees).first { !usedSlots.contains($0) } ?? (snapshot.trees.count + offset)
                    usedSlots.insert(openSlot)
                    snapshot.trees[holderIdx].slot = openSlot
                }
            }
            snapshot.trees[targetIdx].slot = 0
        }
        for i in snapshot.trees.indices {
            snapshot.trees[i].isPrimary = (snapshot.trees[i].id == id)
        }
        guard enqueueEvent(kind: "set_primary_tree", sourceAppId: "os.forest", payload: [
            "treeId": String(target.id),
            "treeSlot": String(oldSlot),
            "speciesId": target.speciesId,
        ]) else {
            return false
        }
        showToast("已将「\(target.species.name)」搬进花盆设为桌面主树，今后的学习能量都会浇给它！")
        return true
    }

    private func insertNewPrimaryTree(speciesId: String, energy: Int) -> ForestTreeInstance {
        var usedSlots = Set(snapshot.trees.map(\.slot))
        for i in snapshot.trees.indices where snapshot.trees[i].slot == 0 {
            let openSlot = (1..<Self.maxTrees).first { !usedSlots.contains($0) } ?? max(1, snapshot.trees.count)
            usedSlots.insert(openSlot)
            snapshot.trees[i].slot = openSlot
        }
        for i in snapshot.trees.indices {
            snapshot.trees[i].isPrimary = false
        }
        let newTree = ForestTreeInstance(
            id: snapshot.nextTreeId,
            speciesId: speciesId,
            seed: 104729 + snapshot.nextTreeId * 7919,
            energy: energy,
            slot: 0,
            isPrimary: true,
            fruitCycleEnergy: 0
        )
        snapshot.nextTreeId += 1
        snapshot.trees.append(newTree)
        return newTree
    }

    @discardableResult
    func claimQuestReward(questId: String) -> ForestQuestReward? {
        for cIdx in snapshot.campaigns.indices where snapshot.campaigns[cIdx].isActive {
            if let qIdx = snapshot.campaigns[cIdx].quests.firstIndex(where: { $0.id == questId && $0.claimable && !$0.claimed }) {
                let quest = snapshot.campaigns[cIdx].quests[qIdx]
                snapshot.campaigns[cIdx].quests[qIdx].claimed = true
                snapshot.campaigns[cIdx].quests[qIdx].claimable = false
                let reward = quest.reward
                snapshot.fertilizerBalance += max(0, reward.fertilizer)
                if !snapshot.cardsOnly { snapshot.outfitTickets += max(0, reward.tickets) }
                if let oid = reward.outfitId, !oid.isEmpty, !snapshot.unlockedOutfits.contains(oid) {
                    snapshot.unlockedOutfits.append(oid)
                }
                if let sp = reward.seedSpeciesId, !sp.isEmpty {
                    snapshot.seedInventory[sp, default: 0] += 1
                }
                guard enqueueEvent(kind: "claim_quest_reward", sourceAppId: "os.forest", payload: ["questId": questId]) else {
                    return nil
                }
                showToast("领取任务奖励「\(quest.title)」成功！")
                return reward
            }
        }
        return nil
    }
}
