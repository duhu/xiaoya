import AppKit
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
    ]

    static func resolve(_ id: String) -> ForestScarfOption {
        all.first { $0.id == id } ?? all[0]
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

// MARK: - Little Forest Persistent Store

@MainActor
final class LittleForestStore: ObservableObject {
    static let maxTrees = 9
    static let sproutEnergyCost = 20
    static let energyPerStar = 3

    private static let storageKey = "xiaoya.nativeLittleForest.snapshot.v1"
    private static let pendingEventsKey = "xiaoya.nativeLittleForest.pendingEvents.v1"

    @Published var snapshot: LittleForestSnapshot
    private var legacyPendingEvents: [QueuedGrowthEvent] = []
    private var growthStore: GRDBGrowthStore?
    private var committedSnapshot: LittleForestSnapshot?
    @Published var toastMessage: String? = nil

    var growthScope: PlatformGrowthScope?
    private var toastTask: Task<Void, Never>?

    private static var ledgerFileURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("XiaoyaLauncher", isDirectory: true)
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
    }

    func attachGrowthStore(_ store: GRDBGrowthStore) {
        do {
            let initial = try JSONEncoder().encode(snapshot)
            let saved = try store.loadOrMigrate(snapshot: initial, events: legacyPendingEvents)
            snapshot = try JSONDecoder().decode(LittleForestSnapshot.self, from: saved)
            committedSnapshot = snapshot
            legacyPendingEvents.removeAll()
            growthStore = store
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
                if let event {
                    guard !legacyPendingEvents.contains(where: { $0.id == event.id && $0.scope == event.scope }) else {
                        if let committedSnapshot { snapshot = committedSnapshot }
                        return false
                    }
                    legacyPendingEvents.append(event)
                }
                if let fileURL = Self.ledgerFileURL {
                    try data.write(to: fileURL, options: .atomic)
                }
                UserDefaults.standard.set(data, forKey: Self.storageKey)
                UserDefaults.standard.set(try JSONEncoder().encode(legacyPendingEvents), forKey: Self.pendingEventsKey)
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
            hasStudyActivity: remote.hasStudyActivity
        )
        UserDefaults.standard.set(scopeKey, forKey: "xiaoya.nativeLittleForest.lastHydratedScope.v1")
        save()
        return true
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard let self, !Task.isCancelled else { return }
            self.toastMessage = nil
        }
    }

    var primaryTree: ForestTreeInstance {
        snapshot.trees.first(where: \.isPrimary) ?? snapshot.trees[0]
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

    func consumeLocalStudyRewards() {
        guard let growthStore, growthScope == nil else { return }
        do {
            while let reward = try growthStore.nextLocalStudyReward() {
                applyGrowthReward(
                    minutes: Int(reward.payload["minutes"] ?? "") ?? 0,
                    energy: Int(reward.payload["energy"] ?? "") ?? 0,
                    stars: Int(reward.payload["stars"] ?? "") ?? 0
                )
                let data = try JSONEncoder().encode(snapshot)
                guard try growthStore.applyLocalStudyReward(reward.id, snapshot: data) else {
                    if let committedSnapshot { snapshot = committedSnapshot }
                    return
                }
                committedSnapshot = snapshot
            }
        } catch {
            if let committedSnapshot { snapshot = committedSnapshot }
            showToast("稍后会继续确认本机学习奖励。")
        }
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
        grantEnergy(Self.energyPerStar, toTreeAt: idx)
        let updated = snapshot.trees[idx]
        if updated.stage > prevStage {
            showToast("成长啦！「\(updated.species.name)」升到 Lv.\(updated.stage) \(updated.stageName)！")
        } else {
            showToast("给「\(updated.species.name)」喂了 1 颗小星星，+\(Self.energyPerStar) 能量！")
        }
        enqueueEvent(kind: "feed_star", sourceAppId: "os.forest", payload: [
            "treeSlot": String(updated.slot),
            "speciesId": updated.speciesId,
        ])
        return true
    }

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
        grantEnergy(delta, toTreeAt: idx)
        let updated = snapshot.trees[idx]
        if cur.stage >= 6 {
            showToast("「\(updated.species.name)」又结出了一颗熟果，点果子即可采摘！")
        } else {
            showToast("「\(updated.species.name)」成长至 Lv.\(updated.stage) \(updated.stageName)！")
        }
        save()
    }

    private func grantEnergyToPrimaryTree(_ delta: Int) {
        guard let idx = snapshot.trees.firstIndex(where: \.isPrimary) ?? snapshot.trees.indices.first else { return }
        grantEnergy(delta, toTreeAt: idx)
    }

    private func grantEnergy(_ delta: Int, toTreeAt idx: Int) {
        let prevStage = snapshot.trees[idx].stage
        snapshot.totalEnergy += delta
        snapshot.trees[idx].energy += delta
        if snapshot.trees[idx].stage >= 6 {
            if prevStage < 6 {
                spawnRipeFruit(on: snapshot.trees[idx])
            } else {
                snapshot.trees[idx].fruitCycleEnergy += delta
                if snapshot.trees[idx].fruitCycleEnergy >= 15 {
                    snapshot.trees[idx].fruitCycleEnergy -= 15
                    spawnRipeFruit(on: snapshot.trees[idx])
                }
            }
        }
    }

    private func spawnRipeFruit(on tree: ForestTreeInstance) {
        let existingRipe = snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
        guard existingRipe.count < 4 else { return }
        let usedSlots = Set(existingRipe.map(\.branchSlot))
        let nextSlot = (0..<6).first { !usedSlots.contains($0) } ?? (existingRipe.count % 6)
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let fid = snapshot.nextFruitId
        snapshot.nextFruitId += 1
        snapshot.fruits.append(
            ForestFruitInstance(
                id: fid,
                treeId: tree.id,
                speciesId: tree.speciesId,
                branchSlot: nextSlot,
                state: .ripe,
                sproutEnergy: 0,
                groundX: pos.x + (fid % 2 == 0 ? 64 : -64),
                groundY: pos.y + 32
            )
        )
    }

    @discardableResult
    func pickFruit(id: Int) -> ForestTreeSpecies? {
        guard let idx = snapshot.fruits.firstIndex(where: { $0.id == id }) else { return nil }
        let fruit = snapshot.fruits.remove(at: idx)
        var entry = snapshot.basket[fruit.speciesId] ?? ForestBasketItem(pickedCount: 0, availableCount: 0)
        entry.pickedCount += 1
        entry.availableCount += 1
        snapshot.basket[fruit.speciesId] = entry
        snapshot.affection += 1
        enqueueEvent(kind: "pick_fruit", sourceAppId: "os.forest", payload: ["speciesId": fruit.speciesId])
        showToast("摘下一颗\(fruit.species.fruitName)，放进果篮啦！")
        return fruit.species
    }

    func dropFruitToSprout(id: Int) -> Bool {
        guard snapshot.trees.count < Self.maxTrees else {
            showToast("小森林已经种满 9 棵树啦，把熟果摘进果篮吧！")
            return false
        }
        guard let idx = snapshot.fruits.firstIndex(where: { $0.id == id && $0.state == .ripe }) else { return false }
        let tree = snapshot.trees.first(where: { $0.id == snapshot.fruits[idx].treeId }) ?? primaryTree
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let side: Double = (id % 2 == 0) ? 1 : -1
        let offset = 64.0 + Double((id * 17) % 32)
        let spId = snapshot.fruits[idx].speciesId
        snapshot.fruits[idx].state = .fallen
        snapshot.fruits[idx].sproutEnergy = 0
        snapshot.fruits[idx].groundX = min(2040, max(160, pos.x + side * offset))
        snapshot.fruits[idx].groundY = min(850, max(480, pos.y + 34 + Double((id * 7) % 18)))
        enqueueEvent(kind: "drop_fruit", sourceAppId: "os.forest", payload: ["speciesId": spId])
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
            let usedSlots = Set(snapshot.trees.map(\.slot))
            let openSlot = (0..<Self.maxTrees).first { !usedSlots.contains($0) } ?? snapshot.trees.count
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
            let newTree = ForestTreeInstance(
                id: snapshot.nextTreeId,
                speciesId: nextSpeciesId,
                seed: 104729 + snapshot.nextTreeId * 7919,
                energy: 45,
                slot: openSlot,
                isPrimary: false,
                fruitCycleEnergy: 0
            )
            snapshot.nextTreeId += 1
            snapshot.trees.append(newTree)
            snapshot.affection += 3
            enqueueEvent(kind: "feed_seed", sourceAppId: "os.forest", payload: [
                "speciesId": fruit.speciesId,
                "sproutedSpeciesId": nextSpeciesId,
            ])
            showToast("新树苗破土啦！欢迎「\(newTree.species.name)」加入小森林！")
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

    func selectOrDyeScarf(_ scarf: ForestScarfOption) -> (equipped: Bool, unlockedNow: Bool) {
        if snapshot.unlockedScarves.contains(scarf.id) {
            snapshot.equippedScarf = scarf.id
            enqueueEvent(kind: "dye_scarf", sourceAppId: "os.forest", payload: ["scarfId": scarf.id])
            showToast("大饼换上「\(scarf.name)」围巾啦！")
            return (true, false)
        }
        guard let spId = scarf.speciesId,
              var item = snapshot.basket[spId],
              item.availableCount > 0 else {
            showToast("果篮里还没有足够的「\(scarf.name)」对应果子，先摘 1 颗来染色吧！")
            return (false, false)
        }
        item.availableCount -= 1
        snapshot.basket[spId] = item
        snapshot.unlockedScarves.append(scarf.id)
        snapshot.equippedScarf = scarf.id
        snapshot.affection += 3
        enqueueEvent(kind: "dye_scarf", sourceAppId: "os.forest", payload: ["scarfId": scarf.id, "speciesId": spId])
        showToast("用 1 颗果子给大饼染好「\(scarf.name)」围巾啦！亲密 +3")
        return (true, true)
    }

    func petDabingInYard() {
        snapshot.affection += 1
        save()
    }
}

// MARK: - 2.5D Courtyard Geometry & Interactive Simulation Controller

enum ForestYardZone: String, CaseIterable, Identifiable, Sendable {
    case yard
    case plaza
    case slope

    var id: String { rawValue }
    var title: String {
        switch self {
        case .yard: return "大饼小院"
        case .plaza: return "盆栽广场"
        case .slope: return "阳光果坡"
        }
    }
}

enum ForestYardGeometry {
    static let worldW: Double = 2200
    static let worldH: Double = 960
    static let groundMinY: Double = 445
    static let groundMaxY: Double = 885
    static let groundMinX: Double = 110
    static let groundMaxX: Double = 2090

    static let treeSlots: [(x: Double, y: Double, potted: Bool, scale: Double)] = [
        (1120, 655, true, 0.64),
        (1580, 565, false, 0.68),
        (1855, 555, false, 0.67),
        (1965, 715, false, 0.72),
        (1625, 755, false, 0.70),
        (1315, 515, false, 0.65),
        (875, 545, false, 0.65),
        (195, 520, false, 0.64),
        (1365, 805, false, 0.71),
    ]

    static let fruitBranchOffsets: [(Double, Double)] = [
        (-0.30, -0.56), (0.27, -0.60), (-0.10, -0.76),
        (0.08, -0.48), (-0.42, -0.68), (0.38, -0.72),
    ]

    static let dishSpot = CGPoint(x: 315, y: 748)
    static let cushionSpot = CGPoint(x: 525, y: 615)
    static let doghouseDoor = CGPoint(x: 345, y: 572)

    static func treeSlotPosition(_ slot: Int) -> (x: Double, y: Double, potted: Bool, scale: Double) {
        treeSlots[abs(slot) % treeSlots.count]
    }

    static func depthScale(y: Double) -> Double {
        let t = min(1, max(0, (y - groundMinY) / (groundMaxY - groundMinY)))
        let smooth = t * t * (3 - 2 * t)
        return 0.82 + smooth * 0.26
    }

    static func meadowWind(timeSec: Double, normX: Double) -> Double {
        let local = timeSec - normX * 2.6
        let gust = 0.5 + 0.5 * sin(local * 0.43 + 0.78 * sin(local * 0.19))
        return 0.13 * sin(local * 1.6) + gust * gust * (0.85 + 0.20 * sin(local * 2.4))
    }
}

struct YardParticle: Identifiable {
    enum Kind { case heart, star, dust, crumb }
    let id = UUID()
    let kind: Kind
    var x: Double
    var y: Double
    var z: Double
    var vx: Double
    var vy: Double
    var vz: Double
    var life: Double = 0
    var maxLife: Double
    var color: Color
    var size: Double
}

struct YardRipple: Identifiable {
    let id = UUID()
    let x: Double
    let y: Double
    var life: Double = 0
    let maxLife: Double = 0.65
}

struct YardBall {
    var active = false
    var x: Double = 720
    var y: Double = 690
    var z: Double = 0
    var vx: Double = 0
    var vy: Double = 0
    var vz: Double = 0
    var spin: Double = 0
}

struct YardBird {
    var x: Double = 1755
    var y: Double = 785
    var z: Double = 46
    var flying = false
    var timer: Double = 3.5
    var startX: Double = 1755
    var startY: Double = 785
    var startZ: Double = 46
    var targetX: Double = 1755
    var targetY: Double = 785
    var targetZ: Double = 46
    var progress: Double = 0
    var flip: Double = -1
}

@MainActor
final class LittleForestYardSim: ObservableObject {
    enum DogState: Equatable {
        case roam, walk, sit, eat, chase, homeSleep
    }

    @Published var camX: Double = 760
    @Published var camY: Double = 640
    @Published var zoom: Double = 0.80
    @Published var targetZoom: Double = 0.80
    @Published var followPet: Bool = true
    @Published var autoRoam: Bool = true
    @Published var statusText: String = "大饼正在小院巡游"

    // Dog kinematics
    var dogX: Double = 540
    var dogY: Double = 675
    var dogZ: Double = 0
    var dogVZ: Double = 0
    var dogVX: Double = 0
    var dogVY: Double = 0
    var dogFlipX: Double = 1
    var dogState: DogState = .roam
    var dogTarget: (x: Double, y: Double, action: String?)? = nil
    var roamTimer: Double = 2.2
    var walkCycle: Double = 0
    var happyTimer: Double = 0
    var eatTimer: Double = 0

    var camTargetX: Double? = nil
    var camTargetY: Double? = nil
    var ball = YardBall()
    var bird = YardBird()
    var particles: [YardParticle] = []
    var ripples: [YardRipple] = []

    private var lastTick = Date()
    private var dustTimer: Double = 0

    var isSitting: Bool { dogState == .sit }

    func jumpToZone(_ zone: ForestYardZone) {
        followPet = false
        switch zone {
        case .yard:
            camTargetX = 470
            camTargetY = 635
        case .plaza:
            camTargetX = 1120
            camTargetY = 635
        case .slope:
            camTargetX = 1740
            camTargetY = 635
        }
    }

    func toggleFollow() {
        followPet.toggle()
        camTargetX = nil
        camTargetY = nil
    }

    func zoomBy(_ factor: Double) {
        targetZoom = min(1.32, max(0.56, targetZoom * factor))
    }

    func panBy(dx: Double, dy: Double, viewSize: CGSize) {
        followPet = false
        camTargetX = nil
        camTargetY = nil
        camX -= dx / zoom
        camY -= dy / zoom
        clampCamera(viewSize: viewSize)
    }

    func toggleAutoRoam() {
        autoRoam.toggle()
        if !autoRoam { statusText = "等待你的指令" }
    }

    func tossBall() {
        ball.active = true
        ball.x = dogX + dogFlipX * 30
        ball.y = dogY
        ball.z = 55
        let tx = min(1980, max(180, dogX + (Bool.random() ? 1 : -1) * Double.random(in: 220...420)))
        let ty = Double.random(in: 510...810)
        ball.vx = (tx - ball.x) * 1.05
        ball.vy = (ty - ball.y) * 1.05
        ball.vz = 175
        dogState = .chase
        dogTarget = nil
        followPet = true
        statusText = "追球玩耍中"
    }

    func sendToDish() {
        dogTarget = (Double(ForestYardGeometry.dishSpot.x), Double(ForestYardGeometry.dishSpot.y), "eat")
        dogState = .walk
        followPet = true
        statusText = "跑去碗边吃饭啦"
    }

    func sendToBed() {
        dogTarget = (Double(ForestYardGeometry.cushionSpot.x), Double(ForestYardGeometry.cushionSpot.y), "nap")
        dogState = .walk
        followPet = true
        statusText = "去软垫休息一会儿"
    }

    func sendHomeToSleep() {
        followPet = true
        if dogState == .homeSleep {
            spawnParticles(x: 345, y: 490, z: 20, kind: .heart, count: 4, color: Color(red: 0.91, green: 0.49, blue: 0.54))
            statusText = "在「大饼家」呼呼大睡 Zzz"
            return
        }
        dogTarget = (Double(ForestYardGeometry.doghouseDoor.x), Double(ForestYardGeometry.doghouseDoor.y), "home")
        dogState = .walk
        statusText = "跑回「大饼家」睡觉啦"
    }

    func triggerJump() {
        guard dogZ <= 1 else { return }
        if dogState == .sit || dogState == .homeSleep { dogState = .roam }
        dogVZ = 265
        spawnParticles(x: dogX, y: dogY, z: 6, kind: .dust, count: 5, color: Color.white.opacity(0.85))
        statusText = "开心蹦跶"
    }

    func toggleSit() {
        if dogState == .sit {
            dogState = .roam
            dogVZ = 165
            happyTimer = 0.85
            statusText = "精神抖擞地站起来啦"
        } else {
            dogState = .sit
            dogTarget = nil
            dogVX = 0
            dogVY = 0
            happyTimer = 0.7
            spawnParticles(x: dogX, y: dogY, z: 64, kind: .heart, count: 3, color: Color(red: 0.91, green: 0.49, blue: 0.54))
            statusText = "乖巧坐下"
        }
    }

    func walkTo(worldPoint: CGPoint) {
        let tx = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, Double(worldPoint.x)))
        let ty = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, Double(worldPoint.y)))
        dogTarget = (tx, ty, nil)
        dogState = .walk
        ripples.append(YardRipple(x: tx, y: ty))
        statusText = "小跑去你点的位置"
    }

    func reactPetted() {
        happyTimer = 1.8
        if dogZ <= 1 && dogState != .sit { dogVZ = 160 }
        spawnParticles(x: dogX, y: dogY, z: 75, kind: .heart, count: 6, color: Color(red: 0.91, green: 0.49, blue: 0.54))
        statusText = "被摸摸好开心"
    }

    func reactEnergyPulse() {
        happyTimer = 1.6
        if dogZ <= 1 && dogState != .sit { dogVZ = 155 }
        spawnParticles(x: dogX, y: dogY, z: 70, kind: .star, count: 7, color: Color(red: 1.0, green: 0.89, blue: 0.52))
        spawnParticles(x: 1120, y: 580, z: 40, kind: .star, count: 8, color: Color(red: 1.0, green: 0.89, blue: 0.52))
    }

    func reactScarf(_ scarf: ForestScarfOption) {
        happyTimer = 1.6
        if dogZ <= 1 { dogVZ = 145 }
        spawnParticles(x: dogX, y: dogY, z: 72, kind: scarf.sparkle ? .star : .heart, count: 6, color: scarf.lightColor)
        statusText = "戴上了「\(scarf.name)」围巾"
    }

    func reactSnack(_ sp: ForestTreeSpecies) {
        happyTimer = 2.4
        followPet = true
        spawnParticles(x: dogX, y: dogY, z: 50, kind: .crumb, count: 7, color: sp.fruitColor)
        spawnParticles(x: dogX, y: dogY, z: 78, kind: sp.rare ? .star : .heart, count: 6, color: sp.highlightColor)
        switch sp.id {
        case "peach":
            tossBall()
            statusText = "吃了蜜桃饼干，兴奋追球中"
        case "pear":
            sendToBed()
            statusText = "吃了雪梨糖，惬意去软垫打盹"
        case "orange", "starfruit":
            triggerJump()
            statusText = sp.id == "starfruit" ? "吃了星光酥，闪闪发光蹦高高" : "吃了甜橙软糖，活力蹦高高"
        case "cherry":
            dogState = .sit
            statusText = "吃了樱桃果酱饼，粘着你撒娇"
        default:
            statusText = "吃了苹果脆片，摇着尾巴转圈"
        }
    }

    func spawnParticles(x: Double, y: Double, z: Double, kind: YardParticle.Kind, count: Int, color: Color) {
        for _ in 0..<count {
            let ang = Double.random(in: 0..<(2 * .pi))
            particles.append(
                YardParticle(
                    kind: kind,
                    x: x + Double.random(in: -16...16),
                    y: y + Double.random(in: -8...8),
                    z: z + Double.random(in: 0...14),
                    vx: cos(ang) * Double.random(in: 20...52),
                    vy: sin(ang) * 14,
                    vz: (kind == .heart || kind == .star) ? Double.random(in: 42...70) : Double.random(in: 24...56),
                    maxLife: (kind == .heart || kind == .star) ? Double.random(in: 1.0...1.5) : Double.random(in: 0.45...0.72),
                    color: color,
                    size: (kind == .heart || kind == .star) ? Double.random(in: 8...12) : Double.random(in: 3.5...6)
                )
            )
        }
    }

    func step(now: Date, viewSize: CGSize, freezeDog: Bool = false) {
        let dt = min(0.05, max(0.004, now.timeIntervalSince(lastTick)))
        lastTick = now

        if happyTimer > 0 { happyTimer = max(0, happyTimer - dt) }
        if dustTimer > 0 { dustTimer -= dt }

        // Ball physics
        if ball.active {
            ball.x += ball.vx * dt
            ball.y += ball.vy * dt
            ball.vz -= 620 * dt
            ball.z += ball.vz * dt
            ball.spin += hypot(ball.vx, ball.vy) * dt * 0.06
            if ball.z <= 0 {
                ball.z = 0
                if abs(ball.vz) > 45 {
                    ball.vz = -ball.vz * 0.56
                } else {
                    ball.vz = 0
                }
                ball.vx *= pow(0.24, dt)
                ball.vy *= pow(0.24, dt)
            }
            ball.x = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, ball.x))
            ball.y = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, ball.y))
        }

        // Dog AI (paused while desktop Dabing is walking in so target landing coordinate stays steady)
        var desiredVX = 0.0
        var desiredVY = 0.0
        let walkSpd = 178.0
        let runSpd = 248.0
        if freezeDog {
            dogVX = 0
            dogVY = 0
            dogTarget = nil
            zoom += (targetZoom - zoom) * min(1, dt * 10)
            if followPet {
                camX += (dogX - camX) * min(1, dt * 6.0)
                camY += ((dogY - 32) - camY) * min(1, dt * 6.0)
            }
            clampCamera(viewSize: viewSize)
            return
        }

        if dogState == .eat {
            eatTimer -= dt
            dogFlipX = -1
            if Double.random(in: 0...1) < dt * 3.0 {
                spawnParticles(x: 260, y: 745, z: 16, kind: .crumb, count: 1, color: Color(red: 0.78, green: 0.55, blue: 0.29))
            }
            if eatTimer <= 0 {
                dogState = .roam
                happyTimer = 1.2
                spawnParticles(x: dogX, y: dogY, z: 70, kind: .heart, count: 4, color: Color(red: 0.91, green: 0.49, blue: 0.54))
                statusText = "吃饱啦，心情大好"
                roamTimer = 2.0
            }
        } else if dogState == .chase && ball.active {
            let dist = hypot(ball.x - dogX, ball.y - dogY)
            if dist < 44 && ball.z < 36 {
                let ang = Double.random(in: 0..<(2 * .pi))
                ball.vx = cos(ang) * 240
                ball.vy = sin(ang) * 130
                ball.vz = 135
                happyTimer = 0.85
                spawnParticles(x: ball.x, y: ball.y, z: 12, kind: .dust, count: 4, color: Color.white.opacity(0.8))
                if Double.random(in: 0...1) < 0.45 {
                    dogState = .roam
                    roamTimer = 2.2
                    statusText = "玩球真开心"
                }
            } else {
                desiredVX = ((ball.x - dogX) / max(1, dist)) * runSpd
                desiredVY = ((ball.y - dogY) / max(1, dist)) * runSpd * 0.76
            }
        } else if let tgt = dogTarget {
            let dist = hypot(tgt.x - dogX, tgt.y - dogY)
            if dist < 18 {
                let action = tgt.action
                dogTarget = nil
                if action == "eat" {
                    dogState = .eat
                    eatTimer = 2.6
                    dogFlipX = -1
                    statusText = "在碗边香喷喷吃饭"
                } else if action == "nap" {
                    dogState = .sit
                    roamTimer = 4.5
                    statusText = "在软垫上乖巧休息"
                } else if action == "home" {
                    dogState = .homeSleep
                    dogX = 345
                    dogY = 532
                    statusText = "回「大饼家」呼呼大睡啦 Zzz"
                } else {
                    dogState = .roam
                    roamTimer = Double.random(in: 2.4...4.2)
                    statusText = "停下看看院子风景"
                }
            } else {
                let spd = dist > 110 ? walkSpd : max(85, dist * 1.6)
                desiredVX = ((tgt.x - dogX) / dist) * spd
                desiredVY = ((tgt.y - dogY) / dist) * spd * 0.78
            }
        } else if dogState != .homeSleep && autoRoam {
            roamTimer -= dt
            if roamTimer <= 0 {
                if dogState == .sit {
                    dogState = .roam
                    roamTimer = 1.2
                } else {
                    let r = Double.random(in: 0...1)
                    if r < 0.16 {
                        dogTarget = (Double(ForestYardGeometry.dishSpot.x), Double(ForestYardGeometry.dishSpot.y), "eat")
                        dogState = .walk
                        statusText = "走回大饼家碗边进食"
                    } else if r < 0.30 {
                        dogTarget = (Double(ForestYardGeometry.cushionSpot.x), Double(ForestYardGeometry.cushionSpot.y), "nap")
                        dogState = .walk
                        statusText = "去软垫小窝打个盹"
                    } else {
                        let tx = Double.random(in: 220...1960)
                        let ty = Double.random(in: 500...830)
                        dogTarget = (tx, ty, nil)
                        dogState = .walk
                        if tx < 760 { statusText = "在大饼小院溜达" }
                        else if tx < 1420 { statusText = "绕着盆栽广场散步" }
                        else { statusText = "跑去阳光果坡探险" }
                    }
                }
            }
        }

        dogVX += (desiredVX - dogVX) * min(1, dt * 8.5)
        dogVY += (desiredVY - dogVY) * min(1, dt * 8.5)
        dogX = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, dogX + dogVX * dt))
        dogY = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, dogY + dogVY * dt))

        if dogZ > 0 || dogVZ > 0 {
            dogVZ -= 780 * dt
            dogZ += dogVZ * dt
            if dogZ <= 0 {
                dogZ = 0
                dogVZ = 0
                spawnParticles(x: dogX, y: dogY, z: 4, kind: .dust, count: 4, color: Color.white.opacity(0.8))
            }
        }

        let spd = hypot(dogVX, dogVY)
        if spd > 14 {
            walkCycle += dt * (5.5 + spd * 0.032)
            if abs(dogVX) > 6 { dogFlipX = dogVX >= 0 ? 1 : -1 }
            if dogZ <= 2 && dustTimer <= 0 {
                dustTimer = 0.30
                spawnParticles(x: dogX, y: dogY, z: 2, kind: .dust, count: 1, color: Color.white.opacity(0.75))
            }
        }

        // Little orchard bird
        bird.timer -= dt
        if bird.flying {
            bird.progress += dt * 0.45
            let t = min(1, max(0, bird.progress))
            let ease = t * t * (3 - 2 * t)
            bird.x = bird.startX + (bird.targetX - bird.startX) * ease
            bird.y = bird.startY + (bird.targetY - bird.startY) * ease
            bird.z = bird.startZ + (bird.targetZ - bird.startZ) * ease + sin(t * .pi) * 140
            if t >= 1 {
                bird.flying = false
                bird.timer = Double.random(in: 3.0...6.2)
            }
        } else if bird.timer <= 0 {
            bird.startX = bird.x
            bird.startY = bird.y
            bird.startZ = bird.z
            bird.progress = 0
            bird.flying = true
            if bird.z > 10 {
                bird.targetX = Double.random(in: 1280...1900)
                bird.targetY = Double.random(in: 660...800)
                bird.targetZ = 0
            } else {
                bird.targetX = 1755
                bird.targetY = 785
                bird.targetZ = 46
            }
            bird.flip = bird.targetX >= bird.startX ? 1 : -1
        }

        // Camera smooth tracking
        zoom += (targetZoom - zoom) * min(1, dt * 10)
        if followPet {
            camX += (dogX - camX) * min(1, dt * 4.5)
            camY += ((dogY - 32) - camY) * min(1, dt * 4.5)
        } else if let tx = camTargetX, let ty = camTargetY {
            camX += (tx - camX) * min(1, dt * 6.5)
            camY += (ty - camY) * min(1, dt * 6.5)
            if hypot(tx - camX, ty - camY) < 3 {
                camTargetX = nil
                camTargetY = nil
            }
        }
        clampCamera(viewSize: viewSize)

        // Particles & ripples
        if !particles.isEmpty {
            particles = particles.compactMap { p in
                var next = p
                next.life += dt
                guard next.life < next.maxLife else { return nil }
                next.x += next.vx * dt
                next.y += next.vy * dt
                next.z = max(0, next.z + next.vz * dt)
                if next.kind == .crumb { next.vz -= 260 * dt }
                return next
            }
        }
        if !ripples.isEmpty {
            ripples = ripples.compactMap { r in
                var next = r
                next.life += dt
                return next.life < next.maxLife ? next : nil
            }
        }
    }

    func clampCamera(viewSize: CGSize) {
        let vw = max(200, Double(viewSize.width))
        let vh = max(160, Double(viewSize.height))
        let halfW = (vw * 0.5) / zoom
        let halfH = (vh * 0.5) / zoom
        camX = (halfW * 2 >= ForestYardGeometry.worldW)
            ? ForestYardGeometry.worldW * 0.5
            : min(ForestYardGeometry.worldW - halfW, max(halfW, camX))
        let minCamY = min(ForestYardGeometry.worldH * 0.5, 165 + halfH)
        let maxCamY = max(ForestYardGeometry.worldH * 0.5, ForestYardGeometry.worldH - halfH)
        camY = min(maxCamY, max(minCamY, camY))
    }

    func screenToWorld(_ pt: CGPoint, viewSize: CGSize) -> CGPoint {
        let wx = (Double(pt.x) - Double(viewSize.width) * 0.5) / zoom + camX
        let wy = (Double(pt.y) - Double(viewSize.height) * 0.5) / zoom + camY
        return CGPoint(x: wx, y: wy)
    }
}

// MARK: - Main Floating Native Little Forest Modal Overlay

// MARK: - Shared 6-Stage Botanical Tree Renderer (Identical on Desktop Widget & Little Forest)

enum ForestTreeRenderer {
    private typealias V = SIMD2<Float>

    private struct Random {
        var state: UInt32
        mutating func next() -> Float {
            state &+= 0x6D2B79F5
            var t = state
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Float(t ^ (t >> 14)) / 4_294_967_296
        }
    }

    private struct Curve {
        var origin: V
        var control: V
        var end: V
        func at(_ t: Float) -> (point: V, angle: Float) {
            let m: Float = 1 - t
            let first = origin * (m * m) + control * (2 * m * t)
            let direction = (control - origin) * (2 * m) + (end - control) * (2 * t)
            return (first + end * (t * t), atan2(direction.y, direction.x))
        }
    }

    private struct Branch {
        let curve: Curve
        let radii: V
        let depth: Int
        let birth: Float
        let span: Float
        let parent: Int?
        let attachment: Float
        let phase: Float
    }

    private struct Leaf {
        let branch: Int
        let t: Float
        let angle: Float
        let size: Float
        let birth: Float
        let layer: Int
        var cotyledon = false
    }

    private struct Bloom {
        let branch: Int
        let t: Float
        let offset: V
        let size: Float
        let birth: Float
        var light = false
        var angle: Float = 0
    }

    private struct TreeProfile {
        let spread, reach, leader: Float
        var leafLength: Float = 1
        var leafWidth: Float = 1
        var flowerSize: Float = 1
        var flowerFade: Float = 0.48
        static let original = Self(spread: 1, reach: 1, leader: 0.54)

        static func species(_ id: String) -> Self {
            switch id {
            case "apple": return Self(spread: 1.12, reach: 1.04, leader: 0.51)
            case "peach": return Self(spread: 1.47, reach: 1.15, leader: 0.38, leafLength: 1.14, leafWidth: 0.55, flowerSize: 1.18, flowerFade: 0.9)
            case "pear": return Self(spread: 0.71, reach: 0.96, leader: 0.77, leafLength: 0.8, leafWidth: 1.13, flowerSize: 0.78, flowerFade: 0.83)
            case "orange": return Self(spread: 0.98, reach: 0.9, leader: 0.5)
            case "cherry": return Self(spread: 1.28, reach: 1.06, leader: 0.48)
            case "starfruit": return Self(spread: 1.16, reach: 1.09, leader: 0.6)
            default: return .original
            }
        }
    }

    private struct Blueprint {
        var branches: [Branch] = []
        var leaves: [Leaf] = []
        var flowers: [Bloom] = []
        var buds: [Bloom] = []
        let profile: TreeProfile

        init(seed: Int, profile: TreeProfile) {
            self.profile = profile
            var random = Random(state: UInt32(truncatingIfNeeded: seed == 0 ? 104729 : seed))
            let heading = -.pi / 2 + (random.next() - 0.5) * 0.14
            addBranch(&random, at: .zero, angle: heading, length: 152, thickness: 16,
                      depth: 0, birth: 0, span: 58, parent: nil, attachment: 0)
        }

        mutating func addBranch(_ random: inout Random, at start: V, angle: Float, length: Float,
                                thickness: Float, depth: Int, birth: Float, span: Float,
                                parent: Int?, attachment: Float) {
            let bend = (random.next() - 0.5) * (depth == 0 ? 0.24 : 0.42)
            let endAngle = angle + bend * 0.65 - (angle + .pi / 2) * (depth > 0 ? 0.14 : 0)
            let control = start + ForestTreeRenderer.unit(angle + bend * 0.55) * (length * 0.52)
            let curve = Curve(origin: start, control: control, end: start + ForestTreeRenderer.unit(endAngle) * length)
            let branch = Branch(curve: curve, radii: V(thickness, thickness * (depth == 0 ? 0.58 : 0.52)),
                                depth: depth, birth: birth, span: span, parent: parent,
                                attachment: attachment, phase: random.next() * 2 * .pi)
            let index = branches.count
            branches.append(branch)

            if depth == 0 {
                let sprouts: [(Float, Float, Float, Float)] = [(0.48, -1, 2, 18), (0.52, 1, 4, 19),
                                                               (0.78, -1, 12, 22), (0.82, 1, 16, 22)]
                for (t, side, birth, size) in sprouts {
                    leaves.append(Leaf(branch: index, t: t, angle: side * (0.85 + random.next() * 0.25),
                                       size: size, birth: birth, layer: 2, cotyledon: true))
                }
            }

            if depth < 3 {
                let count = depth == 0 ? 4 : depth == 1 ? 3 : 2
                for i in 0..<count {
                    let t = min(0.98, depth == 0 ? 0.44 + Float(i) * 0.175
                                : 0.42 + Float(i) * (0.52 / Float(max(1, count - 1))))
                    let (point, tangent) = curve.at(t)
                    let side: Float = (i.isMultiple(of: 2) ? -1 : 1) * (random.next() > 0.12 ? 1 : -1)
                    let spread: Float = (depth == 0 ? 0.56 : 0.50) + random.next() * 0.30
                    let heading = (tangent + side * spread * profile.spread) * 0.82 - Float.pi * 0.5 * 0.18
                    let childLength = length * (depth == 0 ? profile.reach : 1) * (depth == 0 ? 0.64 - Float(i) * 0.06 : 0.66 + random.next() * 0.12)
                    let childThickness = max(2.2, ForestTreeRenderer.mix(branch.radii.x, branch.radii.y, t) * 0.70)
                    let childBirth = birth + span * (0.35 + t * 0.55) + Float(depth * 12 + i * 7)
                    let childSpan = 38 + random.next() * 18
                    addBranch(&random, at: point, angle: heading, length: childLength, thickness: childThickness,
                              depth: depth + 1, birth: childBirth, span: childSpan, parent: index, attachment: t)
                }
                if depth == 0 {
                    let heading = -.pi / 2 + (random.next() - 0.5) * 0.22
                    addBranch(&random, at: curve.at(0.99).point, angle: heading, length: length * profile.leader,
                              thickness: branch.radii.y * 0.84, depth: 1, birth: 34, span: 42,
                              parent: index, attachment: 0.99)
                }
            }

            if depth > 0 {
                let count = depth == 1 ? 6 : depth == 2 ? 9 : 11
                for i in 0..<count {
                    let t = min(1, 0.25 + Float(i) / Float(count) * 0.75 + random.next() * 0.08)
                    let angle = (i.isMultiple(of: 2) ? -1 : 1) * (0.45 + random.next() * 0.95)
                    let size = (depth == 3 ? 13 : 16) + random.next() * 10
                    let leafBirth = min(255, birth + 10 + t * 42 + random.next() * 55)
                    leaves.append(Leaf(branch: index, t: t, angle: angle, size: size, birth: leafBirth, layer: i % 3))
                }
            }

            if depth >= 2 && random.next() > 0.22 {
                for _ in 0..<(depth == 3 ? 2 : 1) {
                    let t = 0.55 + random.next() * 0.43
                    let offset = V((random.next() - 0.5) * 14, (random.next() - 0.5) * 12)
                    let size = 6.5 + random.next() * 4
                    let flowerBirth = 152 + random.next() * 78
                    let light = random.next() > 0.45
                    let angle = random.next() * 2 * .pi
                    flowers.append(Bloom(branch: index, t: t, offset: offset, size: size,
                                         birth: flowerBirth, light: light, angle: angle))
                    if random.next() > 0.46 {
                        let budOffset = V((random.next() - 0.5) * 10, 5 + random.next() * 7)
                        let budSize = 4.8 + random.next() * 2.4
                        buds.append(Bloom(branch: index, t: t, offset: budOffset, size: budSize,
                                          birth: 228 + random.next() * 46))
                    }
                }
            }
        }
    }

    private struct LiveBranch {
        let curve: Curve
        let radii: V
        let growth: Float
        let sway: Float
        let depth: Int
    }

    private final class BlueprintCache: @unchecked Sendable {
        static let shared = BlueprintCache()
        private let lock = NSLock()
        private var storage: [String: Blueprint] = [:]

        func blueprint(seed: Int, speciesId: String, isPrimary: Bool) -> Blueprint {
            let key = "\(seed)|\(isPrimary ? "primary" : speciesId)"
            lock.lock()
            if let cached = storage[key] {
                lock.unlock()
                return cached
            }
            lock.unlock()
            let profile: TreeProfile = isPrimary ? .original : .species(speciesId)
            let built = Blueprint(seed: seed, profile: profile)
            lock.lock()
            storage[key] = built
            lock.unlock()
            return built
        }
    }

    private static func evaluateLive(
        blueprint: Blueprint,
        energyRaw: Int,
        wind: Float,
        time: Float
    ) -> (energy: Float, zoom: Float, live: [LiveBranch?], minPt: V, maxPt: V) {
        let amount = Float(max(0, energyRaw))
        let energy = 24 + min(300, amount) * (276.0 / 300.0)
        let zoom = (1.30 - smooth(0.05, 0.85, energy / 300) * 0.34) * 1.48
        var live: [LiveBranch?] = []
        live.reserveCapacity(blueprint.branches.count)
        var minimum = V(-40, -200)
        var maximum = V(40, -40)

        for branch in blueprint.branches {
            let fraction = smooth(branch.birth, branch.birth + branch.span, energy)
            guard fraction > 0.005 else { live.append(nil); continue }
            var start = branch.curve.origin
            var angle: Float = 0
            if let parent = branch.parent {
                guard let ancestor = live[parent], ancestor.growth >= branch.attachment * 0.9 else {
                    live.append(nil)
                    continue
                }
                start = ancestor.curve.at(min(1, branch.attachment / max(0.01, ancestor.growth))).point
                angle = ancestor.sway
            }
            let depth = Float(branch.depth)
            angle += wind * (depth + 0.5) * 0.018 * (0.4 + 0.6 * fraction)
                + sin(time * 1.6 + branch.phase) * 0.012 * depth
            let origin = branch.curve.origin
            let control = start + rotate((branch.curve.control - origin) * fraction, angle)
            let end = start + rotate((branch.curve.end - origin) * fraction, angle)
            let curve = Curve(origin: start, control: control, end: end)
            let thickness = fraction * (0.55 + 0.55 * smooth(0, 220, energy))
            live.append(LiveBranch(curve: curve, radii: branch.radii * thickness, growth: fraction,
                                   sway: angle, depth: branch.depth))
            if branch.depth > 0 {
                minimum = V(min(minimum.x, end.x), min(minimum.y, end.y))
                maximum = V(max(maximum.x, end.x), max(maximum.y, end.y))
            }
        }
        return (energy, zoom, live, minimum, maximum)
    }

    static func fruitHitPoints(
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool,
        ripeFruits: [ForestFruitInstance],
        wind: Double = 0
    ) -> [(fruit: ForestFruitInstance, point: CGPoint)] {
        guard !ripeFruits.isEmpty else { return [] }
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: Float(wind), time: 0)
        let width = max(120.0, Double(eval.maxPt.x - eval.minPt.x) * 0.55)
        let top = abs(min(-180.0, Double(eval.minPt.y)))
        let rootY = potted ? -78.0 : -2.0
        let treeScale = sc * Double(eval.zoom)
        return ripeFruits.map { f in
            let off = ForestYardGeometry.fruitBranchOffsets[f.branchSlot % ForestYardGeometry.fruitBranchOffsets.count]
            let fx = off.0 * width * 1.75 + wind * 14.0
            let fy = off.1 * top * 1.15 - 12.0
            return (f, CGPoint(x: x + fx * treeScale, y: y + rootY * sc + fy * treeScale))
        }
    }

    /// Tight silhouette hit-test path (pot + trunk + live foliage crown) so frameless desktop trees
    /// ignore hover, left-click, and right-click on transparent empty space around the plant.
    static func entityHitPath(
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool
    ) -> Path {
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: 0, time: 0)
        var path = Path()

        // 1. Smiling ceramic pot or soil mound
        if potted {
            path.addRoundedRect(
                in: CGRect(x: x - 98 * sc, y: y - 84 * sc, width: 196 * sc, height: 106 * sc),
                cornerSize: CGSize(width: 18 * sc, height: 18 * sc)
            )
        } else {
            path.addEllipse(in: CGRect(x: x - 62 * sc, y: y - 22 * sc, width: 124 * sc, height: 48 * sc))
        }

        // 2. Trunk & live botanical crown
        let rootY = y + (potted ? -78.0 : -2.0) * sc
        let treeScale = sc * Double(eval.zoom)

        if tree.stage <= 1 {
            path.addEllipse(in: CGRect(
                x: x - 46 * treeScale,
                y: rootY - 98 * treeScale,
                width: 92 * treeScale,
                height: 104 * treeScale
            ))
        } else {
            let trunkTopY = rootY + Double(eval.maxPt.y) * treeScale
            let trunkH = max(24 * treeScale, rootY - trunkTopY + 8 * treeScale)
            path.addRect(CGRect(
                x: x - 24 * treeScale,
                y: trunkTopY,
                width: 48 * treeScale,
                height: trunkH
            ))

            let crownMinX = x + (Double(eval.minPt.x) - 36.0) * treeScale
            let crownMaxX = x + (Double(eval.maxPt.x) + 36.0) * treeScale
            let crownMinY = rootY + (Double(eval.minPt.y) - 36.0) * treeScale
            let crownMaxY = rootY + (Double(eval.maxPt.y) + 28.0) * treeScale
            path.addEllipse(in: CGRect(
                x: crownMinX,
                y: crownMinY,
                width: max(60 * treeScale, crownMaxX - crownMinX),
                height: max(60 * treeScale, crownMaxY - crownMinY)
            ))
        }

        return path
    }

    static func drawTree(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool,
        ripeFruits: [ForestFruitInstance],
        timeSec: Double,
        wind: Double,
        showLabel: Bool = true
    ) {
        let sp = tree.species
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let time = Float(timeSec.truncatingRemainder(dividingBy: 3600))
        let windF = Float(wind)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: windF, time: time)

        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        // Ground shadow
        oval(ctx, at: CGPoint(x: 0, y: potted ? 26 : 4), rx: potted ? 148 : 118, ry: potted ? 20 : 28,
             color: hexColor(0x163830).opacity(potted ? 0.12 : 0.16))

        if potted {
            drawSmilingPot(ctx)
        } else {
            let ring = Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 46))
            ctx.fill(ring, with: .color(Color(red: 0.725, green: 0.545, blue: 0.357)))
            ctx.stroke(ring, with: .color(Color(red: 0.525, green: 0.376, blue: 0.231)), lineWidth: 2.5)
            ctx.fill(Path(ellipseIn: CGRect(x: -50, y: -17, width: 100, height: 34)), with: .color(Color(red: 0.482, green: 0.345, blue: 0.239)))
        }

        // Procedural Organic Tree (1:1 Xiaomi Growth OrchardDrawing)
        let rootY: CGFloat = potted ? -78 : -2
        var tCtx = ctx
        tCtx.translateBy(x: 0, y: rootY)
        tCtx.scaleBy(x: CGFloat(eval.zoom), y: CGFloat(eval.zoom))

        let leafTint = rgbHex(sp.leafTintHex, fallback: 0x1B8A5A)
        drawLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: 0, tint: leafTint, energy: eval.energy, wind: windF, time: time)
        for branch in eval.live.compactMap({ $0 }) {
            drawWood(tCtx, branch, energy: eval.energy)
        }
        for layer in 1...2 {
            drawLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: layer, tint: leafTint, energy: eval.energy, wind: windF, time: time)
        }

        // Lv.4+ 5-petal blossoms
        let petal = rgbHex(sp.petalHex, fallback: 0xFFF1F2)
        for bloom in blueprint.flowers {
            guard let branch = eval.live[bloom.branch] else { continue }
            let opening = smooth(bloom.birth, bloom.birth + 22, eval.energy)
            guard opening > 0.02 else { continue }
            let position = branch.curve.at(bloom.t).point + bloom.offset
            let opacity = Double(1 - smooth(255, 298, eval.energy) * blueprint.profile.flowerFade)
            drawFlower(tCtx, position, radius: bloom.size * opening * blueprint.profile.flowerSize,
                       angle: bloom.angle + branch.sway * 2,
                       petal: blendHex(petal, 0xFFFFFF, bloom.light ? 0.45 : 0), opacity: opacity)
        }

        // Lv.5 immature green fruit buds (also shown at Lv.6 while waiting for next ripe fruit)
        if tree.stage == 5 || (tree.stage >= 6 && ripeFruits.isEmpty) {
            for bud in blueprint.buds {
                guard let branch = eval.live[bud.branch] else { continue }
                let opening = smooth(bud.birth, bud.birth + 24, eval.energy)
                guard opening > 0.04 else { continue }
                let position = branch.curve.at(bud.t).point + V(bud.offset.x, bud.offset.y * opening)
                drawFruitGlyph(in: tCtx, x: CGFloat(position.x), y: CGFloat(position.y), r: CGFloat(bud.size * opening),
                               shape: .round, color: hexColor(0x7EC868), highlight: hexColor(0xD9F99D))
            }
        }

        // Floating growth sparkles around potted tree (green for Lv.2..5, golden for Lv.6 mature)
        if potted && tree.energy >= 30 {
            let sparkCount = min(7, max(2, tree.energy / 40))
            for i in 0..<sparkCount {
                let idx = Float(i)
                let angle = time * 0.45 + idx * 1.9
                let sx = cos(angle * 1.1) * Float(55 + (i % 3) * 26)
                let sy = -85 - Float((i * 19) % 105) + sin(time * 1.3 + idx) * 12
                let alpha = 0.22 + 0.30 * (0.5 + 0.5 * sin(time * 2 + idx * 2.1))
                let r = CGFloat(2.4 + Float(i % 2))
                oval(tCtx, at: CGPoint(x: CGFloat(sx), y: CGFloat(sy)), rx: r, ry: r,
                     color: hexColor(tree.stage >= 6 ? 0xF5B93B : 0x52D291).opacity(Double(alpha)))
            }
        }

        // Lv.6 Glowing Ripe Fruits swaying on branches
        let width = max(120.0, Double(eval.maxPt.x - eval.minPt.x) * 0.55)
        let top = abs(min(-180.0, Double(eval.minPt.y)))
        let fruitRadius: CGFloat = potted ? 12.0 : 10.5
        for f in ripeFruits {
            let off = ForestYardGeometry.fruitBranchOffsets[f.branchSlot % ForestYardGeometry.fruitBranchOffsets.count]
            let phase = Double(f.branchSlot)
            let fx = CGFloat(off.0 * width * 1.75 + wind * 14.0)
            let fy = CGFloat(off.1 * top * 1.15 - 12.0)
            let pulse = 0.5 + 0.5 * sin(timeSec * 2.6 + phase * 1.3)
            let rot = wind * 0.09 + sin(timeSec * 2.1 + phase) * 0.05
            drawFruitGlyph(in: tCtx, x: fx, y: fy, r: fruitRadius, species: sp, rotation: rot, glow: pulse)
        }

        if showLabel {
            let tagText = "\(sp.emoji) \(String(sp.name.prefix(4))) Lv.\(tree.stage)"
            let pillW: CGFloat = 112
            let pillH: CGFloat = 24
            let py: CGFloat = potted ? 24 : 16
            let pill = Path(roundedRect: CGRect(x: -pillW * 0.5, y: py, width: pillW, height: pillH), cornerRadius: 12)
            ctx.fill(pill, with: .color(Color(red: 1.0, green: 0.992, blue: 0.965).opacity(0.88)))
            ctx.stroke(pill, with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.16)), lineWidth: 1.4)
            ctx.draw(Text(tagText).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(red: 0.176, green: 0.318, blue: 0.259)), at: CGPoint(x: 0, y: py + pillH * 0.5))
        }
    }

    private static func drawSmilingPot(_ ctx: GraphicsContext) {
        var potCtx = ctx
        potCtx.translateBy(x: 0, y: -68)
        var pot = Path()
        pot.move(to: CGPoint(x: -90, y: 4))
        pot.addQuadCurve(to: CGPoint(x: -68, y: 86), control: CGPoint(x: -92, y: 68))
        pot.addLine(to: CGPoint(x: 68, y: 86))
        pot.addQuadCurve(to: CGPoint(x: 90, y: 4), control: CGPoint(x: 92, y: 68))
        pot.closeSubpath()
        potCtx.fill(pot, with: .linearGradient(Gradient(colors: [hexColor(0xFDF2DF), hexColor(0xDFB98E)]), startPoint: CGPoint(x: -86, y: 0), endPoint: CGPoint(x: 96, y: 86)))
        let rim = Path(roundedRect: CGRect(x: -98, y: -14, width: 196, height: 26), cornerRadius: 13)
        potCtx.fill(rim, with: .linearGradient(Gradient(colors: [hexColor(0xFFF7E8), hexColor(0xE8C79E)]), startPoint: CGPoint(x: -98, y: -14), endPoint: CGPoint(x: 98, y: 12)))
        let face = hexColor(0x5A3F2D)
        for side in [-1.0, 1.0] {
            oval(potCtx, at: CGPoint(x: side * 26, y: 44), rx: 4.5, ry: 4.5, color: face)
            oval(potCtx, at: CGPoint(x: side * 42, y: 51), rx: 9, ry: 5.5, color: hexColor(0xF4987E).opacity(0.45))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -10, y: 49))
        smile.addQuadCurve(to: CGPoint(x: 10, y: 49), control: CGPoint(x: 0, y: 60))
        potCtx.stroke(smile, with: .color(face), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        oval(potCtx, at: CGPoint(x: 0, y: -10), rx: 78, ry: 13, color: hexColor(0x7E593E))
        oval(potCtx, at: CGPoint(x: 0, y: -8), rx: 64, ry: 8, color: hexColor(0x684730))
    }

    private static func drawWood(_ context: GraphicsContext, _ branch: LiveBranch, energy: Float) {
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        left.reserveCapacity(8)
        right.reserveCapacity(8)
        for i in 0...7 {
            let t = Float(i) / 7
            let (vertex, angle) = branch.curve.at(t)
            let delta = unit(angle + .pi / 2) * mix(branch.radii.x, branch.radii.y, t)
            let lp = vertex + delta
            let rp = vertex - delta
            left.append(CGPoint(x: CGFloat(lp.x), y: CGFloat(lp.y)))
            right.append(CGPoint(x: CGFloat(rp.x), y: CGFloat(rp.y)))
        }
        let shape = Path { p in p.addLines(left + right.reversed()); p.closeSubpath() }
        let shade = smooth(28, 118, energy) * (branch.depth == 0 ? 1 : 0.72)
        context.fill(shape, with: .color(blendHex(0x3D9C68, 0x765239, shade)))
        if branch.depth <= 1 && branch.radii.x > 3 {
            let edge = Path { $0.addLines(Array(left[1..<7])) }
            context.stroke(edge, with: .color(hexColor(0xFFF8E2).opacity(0.2)),
                           style: StrokeStyle(lineWidth: max(1, CGFloat(branch.radii.x * 0.16)), lineCap: .round))
        }
    }

    private static func drawLeaves(
        _ context: GraphicsContext,
        blueprint: Blueprint,
        live: [LiveBranch?],
        layer: Int,
        tint: UInt32,
        energy: Float,
        wind: Float,
        time: Float
    ) {
        let palette: [UInt32] = [0x19724E, 0x28A16B, 0x52C284]
        let color = blendHex(palette[layer], tint, layer == 1 ? 0.35 : 0.22)
        for leaf in blueprint.leaves where leaf.layer == layer {
            guard let branch = live[leaf.branch] else { continue }
            let opening = smooth(leaf.birth, leaf.birth + 10, energy)
            let alpha = leaf.cotyledon ? 1 - smooth(85, 145, energy) : 1
            guard opening > 0.03, alpha > 0.02 else { continue }
            let (point, angle) = branch.curve.at(leaf.t)
            let flutter = sin(time * 2.6 + leaf.birth) * 0.06 * abs(wind + 0.3)
            var local = context
            local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
            local.rotate(by: .radians(Double(angle + leaf.angle + flutter)))
            if !leaf.cotyledon {
                local.scaleBy(x: CGFloat(blueprint.profile.leafLength), y: CGFloat(blueprint.profile.leafWidth))
            }
            let size = CGFloat(leaf.size * opening)
            let outline = Path { path in
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: size * 1.42, y: 0), control1: CGPoint(x: size * 0.38, y: -size * 0.52),
                              control2: CGPoint(x: size * 1.05, y: -size * 0.36))
                path.addCurve(to: .zero, control1: CGPoint(x: size * 1.05, y: size * 0.36),
                              control2: CGPoint(x: size * 0.38, y: size * 0.52))
                path.closeSubpath()
            }
            local.fill(outline, with: .color(color.opacity(Double(alpha))))
            let vein = Path { $0.addLines([CGPoint(x: size * 0.14, y: 0), CGPoint(x: size * 1.08, y: 0)]) }
            local.stroke(vein, with: .color(.white.opacity(Double(alpha) * 72 / 255)), lineWidth: max(0.8, size * 0.06))
        }
    }

    private static func drawFlower(
        _ context: GraphicsContext,
        _ point: V,
        radius: Float,
        angle: Float,
        petal: Color,
        opacity: Double
    ) {
        var local = context
        local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
        local.rotate(by: .radians(Double(angle)))
        let r = CGFloat(radius)
        for _ in 0..<5 {
            local.rotate(by: .degrees(72))
            oval(local, at: CGPoint(x: r * 0.65, y: 0), rx: r * 0.58, ry: r * 0.38, color: petal.opacity(opacity))
        }
        oval(local, at: .zero, rx: r * 0.34, ry: r * 0.34, color: hexColor(0xF6BC3B).opacity(opacity))
    }

    static func drawFruitGlyph(
        in rawCtx: GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        r: CGFloat,
        species: ForestTreeSpecies,
        rotation: Double = 0,
        glow: Double = 0
    ) {
        drawFruitGlyph(in: rawCtx, x: x, y: y, r: r, shape: species.shape,
                       color: species.fruitColor, highlight: species.highlightColor,
                       rotation: rotation, glow: glow)
    }

    private static func drawFruitGlyph(
        in rawCtx: GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        r: CGFloat,
        shape: ForestFruitShape,
        color: Color,
        highlight: Color,
        rotation: Double = 0,
        glow: Double = 0
    ) {
        var local = rawCtx
        local.translateBy(x: x, y: y)
        if glow > 0 {
            oval(local, at: .zero, rx: r * 1.5, ry: r * 1.5, color: highlight.opacity(0.18 + 0.16 * glow))
        }
        local.rotate(by: .radians(rotation))
        func p(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: px * r, y: py * r) }
        func dot(_ px: CGFloat, _ py: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ tint: Color) {
            oval(local, at: p(px, py), rx: rx * r, ry: ry * r, color: tint)
        }
        func stalk(_ top: CGFloat, _ end: CGFloat) {
            let path = Path { $0.addLines([p(0, top), p(0, end)]) }
            local.stroke(path, with: .color(hexColor(0x6C4D35)),
                         style: StrokeStyle(lineWidth: max(1.5, r * 0.16), lineCap: .round))
        }
        switch shape {
        case .twin:
            let path = Path {
                $0.move(to: p(-0.55, 0.15))
                $0.addQuadCurve(to: p(0, -1.25), control: p(-0.25, -1.05))
                $0.addQuadCurve(to: p(0.58, 0.28), control: p(0.32, -0.95))
            }
            local.stroke(path, with: .color(hexColor(0x5B7C47)),
                         style: StrokeStyle(lineWidth: max(1.6, r * 0.18), lineCap: .round))
            dot(-0.55, 0.28, 0.62, 0.62, color)
            dot(0.52, 0.42, 0.60, 0.60, color)
            dot(-0.72, 0.08, 0.18, 0.18, .white.opacity(0.6))
            dot(0.35, 0.22, 0.17, 0.17, .white.opacity(0.6))
        case .pear:
            stalk(-1.38, -0.85)
            let outline = Path {
                $0.move(to: p(0, -0.95))
                $0.addCurve(to: p(0.95, 0.25), control1: p(0.58, -0.90), control2: p(0.62, -0.22))
                $0.addCurve(to: p(0, 1.15), control1: p(1.08, 0.90), control2: p(0.48, 1.18))
                $0.addCurve(to: p(-0.95, 0.25), control1: p(-0.48, 1.18), control2: p(-1.08, 0.90))
                $0.addCurve(to: p(0, -0.95), control1: p(-0.62, -0.22), control2: p(-0.58, -0.90))
                $0.closeSubpath()
            }
            local.fill(outline, with: .color(color))
            dot(-0.32, 0.09, 0.20, 0.27, .white.opacity(0.6))
        case .peach:
            dot(0.425, -0.985, 0.375, 0.265, hexColor(0x2DA165))
            let outline = Path {
                $0.move(to: p(0, 1.12))
                $0.addCurve(to: p(0.36, -0.88), control1: p(1.15, 0.52), control2: p(1.12, -0.78))
                $0.addCurve(to: p(0, -0.68), control1: p(0.10, -0.92), control2: p(0, -0.68))
                $0.addCurve(to: p(-0.36, -0.88), control1: p(0, -0.68), control2: p(-0.10, -0.92))
                $0.addCurve(to: p(0, 1.12), control1: p(-1.12, -0.78), control2: p(-1.15, 0.52))
                $0.closeSubpath()
            }
            local.fill(outline, with: .color(color))
            dot(-0.38, -0.28, 0.26, 0.24, highlight.opacity(0.53))
        case .star:
            let star = Path { path in
                for i in 0..<10 {
                    let a = Double(i) * Double.pi / 5 - Double.pi / 2
                    let length = i.isMultiple(of: 2) ? 1.18 : 0.54
                    let vertex = p(cos(a) * length, sin(a) * length)
                    if i == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
                }
                path.closeSubpath()
            }
            local.fill(star, with: .color(color))
            dot(-0.18, -0.22, 0.24, 0.24, .white.opacity(0.69))
        case .round:
            stalk(-1.32, -0.72)
            dot(0.36, -1.03, 0.32, 0.21, hexColor(0x2AA468))
            dot(0, 0, 1, 1, color)
            dot(-0.31, -0.32, 0.25, 0.20, .white.opacity(0.56))
        }
    }

    private static func unit(_ angle: Float) -> V { V(cos(angle), sin(angle)) }
    private static func rotate(_ v: V, _ a: Float) -> V { V(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)) }
    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    private static func smooth(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - lo) / (hi - lo)))
        return t * t * (3 - 2 * t)
    }
    private static func rgbHex(_ value: String, fallback: UInt32) -> UInt32 {
        UInt32(value.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? fallback
    }
    private static func hexColor(_ color: UInt32) -> Color {
        Color(red: Double(color >> 16 & 255) / 255, green: Double(color >> 8 & 255) / 255, blue: Double(color & 255) / 255)
    }
    private static func blendHex(_ a: UInt32, _ b: UInt32, _ t: Float) -> Color {
        let r = UInt32(mix(Float(a >> 16 & 255), Float(b >> 16 & 255), t).rounded()) << 16
        let g = UInt32(mix(Float(a >> 8 & 255), Float(b >> 8 & 255), t).rounded()) << 8
        let bl = UInt32(mix(Float(a & 255), Float(b & 255), t).rounded())
        return hexColor(r | g | bl)
    }
    private static func oval(_ context: GraphicsContext, at center: CGPoint, rx: CGFloat, ry: CGFloat, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)), with: .color(color))
    }
}

// MARK: - Standalone Floating Overlay: 成长足迹 (Shared Growth Ledger)

@MainActor
struct NativeFootprintsOverlay: View {
    @ObservedObject var store: LittleForestStore
    let accent: Color
    var onOpenLittleForest: (() -> Void)? = nil
    let onClose: () -> Void

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture {
                    onClose()
                }

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                                .frame(width: 34, height: 34)
                            Image(systemName: "star.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color(red: 0.851, green: 0.467, blue: 0.024))
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text("成长足迹")
                                .font(.system(size: 17.5, weight: .bold))
                                .foregroundStyle(ink)
                            Text(store.snapshot.streakDays > 0
                                 ? "已经连续打卡 \(store.snapshot.streakDays) 天啦 · 与小森林、桌面专注时钟实时共享"
                                 : "每天安静学习一点点 · 与小森林、桌面专注时钟实时共享")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(greenDeep.opacity(0.9))
                        }
                    }

                    Spacer(minLength: 10)

                    if let onOpenLittleForest {
                        Button(action: onOpenLittleForest) {
                            Label("去小森林", systemImage: "tree.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(greenDeep)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(muted)
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.60), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("关闭成长足迹")
                }

                footprintsContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(18)
            .frame(maxWidth: 1040, maxHeight: 700)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 26, y: 10)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
        }
    }

    private var footprintsContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Band: Streak Hero + 7-Day Flower Sticker Book
                HStack(alignment: .top, spacing: 14) {
                    // Left Hero Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                                    .frame(width: 48, height: 48)
                                Image(systemName: "star.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Color(red: 0.851, green: 0.467, blue: 0.024))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.snapshot.streakDays > 0 ? "连续坚持 \(store.snapshot.streakDays) 天啦！" : "新的一周开始啦！")
                                    .font(.system(size: 16.5, weight: .bold))
                                    .foregroundStyle(ink)
                                Text(store.weekActiveDays > 0
                                     ? "每天安静学习一点点，小森林就会悄悄长大哦"
                                     : "完成今天的第一轮学习，点亮你的第一朵小花吧")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(muted)
                            }
                        }

                        HStack(spacing: 8) {
                            miniMetricBox(value: "\(store.weekFocusMinutes) 分", label: "本周专注")
                            miniMetricBox(value: "\(store.weekActiveDays) / 7 天", label: "本周点亮")
                            miniMetricBox(value: "\(store.snapshot.totalEnergy) 颗", label: "累计能量")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))

                    // Right 7-Day Sticker Book Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("本周小花贴纸本")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(ink)
                            Spacer()
                            Text("每完成一次学习，就能点亮一朵今日小花")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(muted)
                        }

                        let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
                        HStack(spacing: 8) {
                            ForEach(store.snapshot.weekDays) { day in
                                let isDone = day.rounds > 0
                                let isToday = day.id == todayIdx
                                let isPast = day.id < todayIdx
                                VStack(spacing: 6) {
                                    Text(day.label)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isToday ? Color(red: 0.706, green: 0.325, blue: 0.035) : muted)

                                    flowerStickerIcon(isDone: isDone, isToday: isToday, isPast: isPast)
                                        .frame(width: 40, height: 40)

                                    Text(isDone ? "\(day.focusMinutes)分" : (isToday ? "今天加油" : (isPast ? "休息日" : "待点亮")))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isDone ? greenDeep : muted)
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isDone
                                        ? Color(red: 0.886, green: 0.961, blue: 0.918).opacity(0.7)
                                        : (isToday ? Color(red: 0.996, green: 0.953, blue: 0.839).opacity(0.75) : Color.white.opacity(0.45)),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
                }

                // Bottom Band: 8 Growth Milestones Wall
                let badges = buildMilestones()
                let litCount = badges.filter(\.unlocked).count
                HStack {
                    Text("我的成长勋章墙")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ink)
                    Spacer()
                    Text("已点亮 \(litCount) / \(badges.count) 枚 · 与桌面专注时钟实时累计")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(muted)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(badges) { badge in
                        milestoneCard(badge)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func miniMetricBox(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(muted)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.94, green: 0.97, blue: 0.95), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func flowerStickerIcon(isDone: Bool, isToday: Bool, isPast: Bool) -> some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = min(size.width, size.height) * 0.45
            if isDone {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.882, green: 0.961, blue: 0.914)))
                for i in 0..<5 {
                    let a = Double(i) * 2 * .pi / 5 - .pi / 2
                    let px = c.x + CGFloat(cos(a)) * r * 0.42
                    let py = c.y + CGFloat(sin(a)) * r * 0.42
                    let pr = r * 0.25
                    ctx.fill(Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2)), with: .color(Color(red: 0.204, green: 0.827, blue: 0.600)))
                }
                let cr = r * 0.24
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - cr, y: c.y - cr, width: cr * 2, height: cr * 2)), with: .color(Color(red: 0.984, green: 0.749, blue: 0.141)))
            } else if isToday {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.996, green: 0.953, blue: 0.839)))
                var stem = Path()
                stem.move(to: CGPoint(x: c.x, y: c.y + r * 0.45))
                stem.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.15))
                ctx.stroke(stem, with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.36, y: c.y - r * 0.34, width: r * 0.34, height: r * 0.22)), with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.02, y: c.y - r * 0.28, width: r * 0.34, height: r * 0.22)), with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)))
            } else if isPast {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.06)))
                var arc = Path()
                arc.addArc(center: CGPoint(x: c.x, y: c.y + 2), radius: r * 0.36, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
                ctx.stroke(arc, with: .color(Color(red: 0.608, green: 0.690, blue: 0.647)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            } else {
                let circle = Path(ellipseIn: CGRect(x: c.x - r * 0.86, y: c.y - r * 0.86, width: r * 1.72, height: r * 1.72))
                ctx.stroke(circle, with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.18)), style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
            }
        }
    }

    private struct ForestMilestone: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let desc: String
        let bgHex: String
        let fgHex: String
        let unlocked: Bool
        let cur: Int
        let target: Int
        let unit: String
    }

    private func buildMilestones() -> [ForestMilestone] {
        let s = store.snapshot
        let picked = store.totalPickedFruits
        let species = store.unlockedSpeciesCount
        let activeDays = store.weekActiveDays
        return [
            ForestMilestone(id: "sprout", symbol: "leaf.fill", title: "初露新芽", desc: "完成第 1 次安静专注", bgHex: "#DFF4E8", fgHex: "#0B875B", unlocked: s.totalSessions >= 1 || s.totalEnergy >= 1, cur: min(1, s.totalSessions), target: 1, unit: "次"),
            ForestMilestone(id: "streak3", symbol: "star.fill", title: "连学 3 天小达人", desc: "连续 3 天给小树浇能量", bgHex: "#FEF3D6", fgHex: "#D97706", unlocked: s.streakDays >= 3, cur: min(3, s.streakDays), target: 3, unit: "天"),
            ForestMilestone(id: "fruit1", symbol: "apple.logo", title: "第一颗熟果", desc: "亲手摘下树上的成熟果子", bgHex: "#FDE8E8", fgHex: "#E05246", unlocked: picked >= 1, cur: min(1, picked), target: 1, unit: "颗"),
            ForestMilestone(id: "forest2", symbol: "tree.fill", title: "小森林园丁", desc: "种出 2 种不同的果树", bgHex: "#E0F2FE", fgHex: "#0284C7", unlocked: species >= 2, cur: min(2, species), target: 2, unit: "种"),
            ForestMilestone(id: "study", symbol: "book.fill", title: "字词小能手", desc: "完成英语跟读或语文听写", bgHex: "#EDE9FE", fgHex: "#7C3AED", unlocked: s.hasStudyActivity, cur: s.hasStudyActivity ? 1 : 0, target: 1, unit: "次"),
            ForestMilestone(id: "sun7", symbol: "sun.max.fill", title: "一周满花奖", desc: "单周点亮 7 朵成长小花", bgHex: "#FEF3C7", fgHex: "#D97706", unlocked: activeDays >= 7, cur: min(7, activeDays), target: 7, unit: "天"),
            ForestMilestone(id: "basket10", symbol: "basket.fill", title: "果篮满满", desc: "累计亲手采摘 10 颗果子", bgHex: "#FEE2E2", fgHex: "#DC2626", unlocked: picked >= 10, cur: min(10, picked), target: 10, unit: "颗"),
            ForestMilestone(id: "focus300", symbol: "bolt.fill", title: "专注小达人", desc: "累计安静专注达到 300 分钟", bgHex: "#DCFCE7", fgHex: "#15803D", unlocked: s.totalFocusMinutes >= 300, cur: min(300, s.totalFocusMinutes), target: 300, unit: "分"),
        ]
    }

    private func milestoneCard(_ ms: ForestMilestone) -> some View {
        let fg = ms.unlocked ? (Color(xiaoyaHex: ms.fgHex) ?? greenDeep) : Color(red: 0.557, green: 0.639, blue: 0.596)
        let bg = ms.unlocked ? (Color(xiaoyaHex: ms.bgHex) ?? Color.green.opacity(0.15)) : Color.primary.opacity(0.06)
        let frac = min(1.0, max(0.06, Double(ms.cur) / Double(max(1, ms.target))))

        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(bg)
                    .frame(width: 40, height: 40)
                Image(systemName: ms.symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(fg)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(ms.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(ms.unlocked ? ink : muted)
                    .lineLimit(1)
                Text(ms.desc)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(2)

                if ms.unlocked {
                    Text("已点亮")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(greenDeep)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                        .padding(.top, 2)
                } else {
                    HStack(spacing: 6) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(greenDeep.opacity(0.7)).frame(width: g.size.width * frac)
                            }
                        }
                        .frame(height: 5)
                        Text("\(ms.cur)/\(ms.target)\(ms.unit)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(muted)
                    }
                    .padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(Color.white.opacity(ms.unlocked ? 0.68 : 0.42), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.65), lineWidth: 1))
    }

}

// MARK: - Main Floating Native Little Forest Modal Overlay (2.5D 大饼大院子 + 果园 + 围巾工坊)

@MainActor
struct NativeLittleForestOverlay: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    let accent: Color
    var onOpenFootprints: (() -> Void)? = nil
    let onClose: () -> Void

    @StateObject private var yardSim = LittleForestYardSim()
    @State private var isFullscreen: Bool = false
    @State private var showBasketStrip: Bool = true
    @State private var showScarfDrawer: Bool = false
    @State private var pendingFruitChoice: ForestFruitInstance? = nil
    @State private var pendingSeedFeed: ForestFruitInstance? = nil
    @State private var inspectedTreeId: Int? = nil

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    var body: some View {
        let corner: CGFloat = isFullscreen ? 0 : 26
        return ZStack {
            if !isFullscreen {
                Color.black.opacity(0.24)
                    .ignoresSafeArea()
                    .onTapGesture {
                        onClose()
                    }
            }

            VStack(spacing: 12) {
                headerBar

                forestYardTab
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(isFullscreen ? 14 : 18)
            .frame(maxWidth: isFullscreen ? .infinity : 1120, maxHeight: isFullscreen ? .infinity : 760)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .shadow(color: .black.opacity(isFullscreen ? 0 : 0.22), radius: isFullscreen ? 0 : 26, y: isFullscreen ? 0 : 10)
            .padding(.horizontal, isFullscreen ? 0 : 24)
            .padding(.vertical, isFullscreen ? 0 : 24)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: isFullscreen)
            .overlay(alignment: .bottom) {
                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(ink.opacity(0.92), in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        .padding(.bottom, isFullscreen ? 24 : 42)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
                }
            }
            .overlay {
                if let fruit = pendingFruitChoice {
                    fruitChoiceDialog(fruit)
                } else if let seed = pendingSeedFeed {
                    seedFeedDialog(seed)
                } else if let treeId = inspectedTreeId,
                          let tree = store.snapshot.trees.first(where: { $0.id == treeId }) {
                    treeGrowthDialog(tree)
                }
            }
        }
        .onAppear {
            if !store.snapshot.unlockedScarves.contains(dabingPet.profile.scarfId) {
                store.snapshot.unlockedScarves.append(dabingPet.profile.scarfId)
            }
            store.snapshot.equippedScarf = dabingPet.profile.scarfId
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.886, green: 0.961, blue: 0.918))
                        .frame(width: 34, height: 34)
                    Image(systemName: "tree.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(greenDeep)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("小米的小森林")
                            .font(.system(size: 17.5, weight: .bold))
                            .foregroundStyle(ink)
                        Text("大饼已进园")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(greenDeep)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                    }
                    Text("与桌面同一棵小树、同一只大饼实时同步")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(greenDeep.opacity(0.9))
                }
            }

            Spacer(minLength: 10)

            if let onOpenFootprints {
                Button(action: onOpenFootprints) {
                    Label("成长足迹", systemImage: "star.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 0.706, green: 0.325, blue: 0.035))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(red: 0.996, green: 0.953, blue: 0.839), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    isFullscreen.toggle()
                }
            } label: {
                Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(ink)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.60), in: Circle())
            }
            .buttonStyle(.plain)
            .help(isFullscreen ? "退出全屏" : "全屏展开小森林")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(muted)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.60), in: Circle())
            }
            .buttonStyle(.plain)
            .help("关闭小森林（大饼将回到桌面）")
        }
    }

    private var forestYardTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 2.5D Interactive Courtyard Canvas with Xiaomi Growth In-Scene HUD
            ZStack {
                LittleForestYardCanvasView(
                    store: store,
                    dabingPet: dabingPet,
                    sim: yardSim,
                    onTapRipeFruit: { fruit in
                        showScarfDrawer = false
                        pendingFruitChoice = fruit
                    },
                    onTapFallenSeed: { seed in
                        showScarfDrawer = false
                        pendingSeedFeed = seed
                    },
                    onTapTree: { tree in
                        showScarfDrawer = false
                        inspectedTreeId = tree.id
                    },
                    onDismissDrawers: {
                        showScarfDrawer = false
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 18 : 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: isFullscreen ? 18 : 22, style: .continuous)
                        .stroke(Color.white.opacity(0.55), lineWidth: 1.2)
                )

                // Top-left & Top-right HUD Overlays
                VStack {
                    HStack(alignment: .top) {
                        // Left: Zone jumps + Whisper
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 5) {
                                ForEach(ForestYardZone.allCases) { zone in
                                    Button(zone.title) {
                                        yardSim.jumpToZone(zone)
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(ink)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.86), in: Capsule())
                                    .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                                }
                            }

                            Text(yardWhisperText)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ink.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.80), in: Capsule())
                        }

                        Spacer(minLength: 8)

                        // Right: Follow / Zoom + Orchard Chips
                        VStack(alignment: .trailing, spacing: 6) {
                            HStack(spacing: 5) {
                                Button {
                                    yardSim.toggleFollow()
                                } label: {
                                    Text("跟随大饼")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(yardSim.followPet ? .white : ink)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(yardSim.followPet ? greenDeep : Color.white.opacity(0.86), in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    yardSim.zoomBy(0.86)
                                } label: {
                                    Text("−")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(ink)
                                        .frame(width: 26, height: 26)
                                        .background(Color.white.opacity(0.86), in: Circle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    yardSim.zoomBy(1.16)
                                } label: {
                                    Text("+")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(ink)
                                        .frame(width: 26, height: 26)
                                        .background(Color.white.opacity(0.86), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 5) {
                                let bond = dabingPet.bondInfo
                                hudChip("种下 \(store.snapshot.trees.count)/\(LittleForestStore.maxTrees) 棵树", bg: Color(red: 0.875, green: 0.953, blue: 0.898), fg: greenDeep)
                                hudChip("果篮余 \(store.totalAvailableFruits) / 摘 \(store.totalPickedFruits)", bg: Color(red: 0.996, green: 0.953, blue: 0.839), fg: Color(red: 0.604, green: 0.345, blue: 0.047))
                                hudChip("Lv.\(bond.level) 亲密 \(bond.xp)", bg: Color(red: 0.992, green: 0.906, blue: 0.922), fg: Color(red: 0.745, green: 0.145, blue: 0.314))
                                hudChip(yardSim.statusText, bg: Color.white.opacity(0.86), fg: ink)
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    // Bottom-left Dabing HUD Dock + Bottom-right Star Dock
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            if showScarfDrawer {
                                scarfWorkshopDrawer
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }

                            HStack(spacing: 5) {
                                let activeScarf = dabingPet.scarfStyle
                                Button {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        showScarfDrawer.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(activeScarf.main)
                                            .frame(width: 9, height: 9)
                                        Text("围巾工坊")
                                            .font(.system(size: 11, weight: .bold))
                                    }
                                    .foregroundStyle(showScarfDrawer ? .white : ink)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(showScarfDrawer ? greenDeep : Color.white.opacity(0.88), in: Capsule())
                                }
                                .buttonStyle(.plain)

                                Divider().frame(height: 16)

                                yardActionPill("自动巡游", active: yardSim.autoRoam) { yardSim.toggleAutoRoam() }
                                yardActionPill("扔球", active: false) { yardSim.tossBall() }
                                yardActionPill("吃饭", active: false) { yardSim.sendToDish() }
                                yardActionPill("休息", active: false) { yardSim.sendToBed() }
                                yardActionPill("回家睡觉", active: false) { yardSim.sendHomeToSleep() }
                                yardActionPill("跳跃", active: false) { yardSim.triggerJump() }
                                yardActionPill(yardSim.isSitting ? "站起" : "坐下", active: yardSim.isSitting) { yardSim.toggleSit() }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.84), in: Capsule())
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        }

                        Spacer(minLength: 8)

                        // Bottom-right Star Feed Dock
                        HStack(spacing: 7) {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("手上小星星 \(store.snapshot.starBalance) 颗")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(Color(red: 0.604, green: 0.345, blue: 0.047))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.996, green: 0.953, blue: 0.839).opacity(0.95), in: Capsule())

                            Button {
                                if store.feedStarToPrimaryTree() {
                                    yardSim.reactEnergyPulse()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text("给小树用 1 颗（+\(LittleForestStore.energyPerStar) 能量）")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    store.snapshot.starBalance > 0
                                        ? Color(red: 0.851, green: 0.467, blue: 0.024)
                                        : Color.gray.opacity(0.45),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(store.snapshot.starBalance < 1)
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 320)

            // Bottom Atlas Row: 我的果篮收藏 (6 Species Cards, collapsible in fullscreen)
            HStack(spacing: 8) {
                Text("我的果篮收藏")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ink)
                Spacer()
                Text("点击有库存的果子可直接喂大饼零食")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(muted)
                if isFullscreen {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showBasketStrip.toggle()
                        }
                    } label: {
                        Label(showBasketStrip ? "收起果篮" : "展开果篮", systemImage: showBasketStrip ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(greenDeep)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.65), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            if showBasketStrip || !isFullscreen {
                HStack(spacing: 8) {
                    ForEach(ForestTreeSpecies.catalog) { sp in
                        atlasSpeciesCard(sp)
                    }
                }
            }
        }
    }

    private var yardWhisperText: String {
        if store.ripeFruitCount > 0 {
            return store.snapshot.trees.count < LittleForestStore.maxTrees
                ? "点一下熟果，可以摘进果篮，也可以落地育苗。"
                : "小森林种满啦，点一下熟果就能摘进果篮。"
        }
        let pt = store.primaryTree
        if pt.stage >= 6 {
            return "小树正在攒能量结新果，拖动画布带大饼逛逛院子吧！"
        }
        return "\(pt.species.name)：再浇 \(pt.remainingToNext) 颗学习能量就能\(pt.nextHint)啦！"
    }

    private func hudChip(_ text: String, bg: Color, fg: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }

    private func yardActionPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(active ? .white : ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(active ? greenDeep : Color.primary.opacity(0.06), in: Capsule())
    }

    private var scarfWorkshopDrawer: some View {
        HStack(spacing: 6) {
            Text("果染围巾工坊")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(muted)

            ForEach(ForestScarfOption.all) { scarf in
                let isEq = dabingPet.profile.scarfId == scarf.id
                let isUnl = store.snapshot.unlockedScarves.contains(scarf.id)
                let avail = scarf.speciesId.flatMap { store.snapshot.basket[$0]?.availableCount } ?? 0
                let badge = isEq ? "已戴" : (isUnl ? "换戴" : (avail > 0 ? "可染1果" : "需1果"))

                Button {
                    let result = store.selectOrDyeScarf(scarf)
                    if result.equipped {
                        yardSim.reactScarf(scarf)
                        dabingPet.applyLittleForestInteraction(
                            bondDelta: result.unlockedNow ? 3 : 1,
                            moodDelta: 6,
                            scarfId: scarf.id
                        )
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(scarf.mainColor).frame(width: 8, height: 8)
                        Text("\(scarf.name)·\(badge)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isEq ? .white : ink)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(isEq ? greenDeep : Color.white.opacity(0.9), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.92), in: Capsule())
        .shadow(color: .black.opacity(0.10), radius: 8, y: 2)
    }

    private func atlasSpeciesCard(_ sp: ForestTreeSpecies) -> some View {
        let treeCnt = store.snapshot.trees.filter { $0.speciesId == sp.id }.count
        let item = store.snapshot.basket[sp.id]
        let picked = item?.pickedCount ?? 0
        let avail = item?.availableCount ?? 0
        let unlocked = treeCnt > 0 || picked > 0
        let feedable = avail > 0
        let title = unlocked ? sp.fruitName : (sp.rare ? "稀有星光果" : "神秘果树")
        let pillText = feedable ? "余 \(avail) · 喂大饼" : (picked > 0 ? "累计摘 \(picked)" : (unlocked ? "成长结果中" : (sp.rare ? "彩蛋" : "待相遇")))

        return Button {
            guard feedable else { return }
            if let fed = store.feedSnackToDabing(speciesId: sp.id) {
                yardSim.reactSnack(fed)
                dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 8, energyDelta: 12)
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(unlocked ? sp.fruitColor.opacity(0.16) : Color.primary.opacity(0.06))
                        .frame(width: 38, height: 38)
                    Text(unlocked ? sp.emoji : "🌱")
                        .font(.system(size: 19))
                        .opacity(unlocked ? 1 : 0.45)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(unlocked ? ink : muted)
                        .lineLimit(1)

                    Text(pillText)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(
                            feedable
                                ? Color(red: 0.604, green: 0.345, blue: 0.047)
                                : (unlocked ? greenDeep : muted)
                        )
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            feedable
                                ? Color(red: 0.996, green: 0.953, blue: 0.839)
                                : (unlocked ? Color(red: 0.886, green: 0.961, blue: 0.918) : Color.primary.opacity(0.06)),
                            in: Capsule()
                        )
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(unlocked ? 0.68 : 0.42), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(feedable ? Color(red: 0.851, green: 0.467, blue: 0.024).opacity(0.45) : Color.white.opacity(0.65), lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
        .disabled(!feedable)
    }

    // MARK: In-Modal Dialogs (Pick vs Drop / Feed Star to Seed)

    private func fruitChoiceDialog(_ fruit: ForestFruitInstance) -> some View {
        ZStack {
            Color.black.opacity(0.24)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .onTapGesture { pendingFruitChoice = nil }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(fruit.species.emoji).font(.system(size: 24))
                    Text("怎么处理这颗\(fruit.species.fruitName)？")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ink)
                }
                Text("摘进果篮可以喂大饼零食或染围巾；落地育苗后攒满 \(LittleForestStore.sproutEnergyCost) 点能量就能长出新果树。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button("取消") { pendingFruitChoice = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.07), in: Capsule())

                    Spacer()

                    Button("摘进果篮") {
                        pendingFruitChoice = nil
                        if store.pickFruit(id: fruit.id) != nil {
                            yardSim.reactEnergyPulse()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.996, green: 0.953, blue: 0.839), in: Capsule())

                    if store.snapshot.trees.count < LittleForestStore.maxTrees {
                        Button("落地育苗") {
                            pendingFruitChoice = nil
                            _ = store.dropFruitToSprout(id: fruit.id)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(greenDeep, in: Capsule())
                    }
                }
            }
            .padding(20)
            .frame(width: 390)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
        }
    }

    private func seedFeedDialog(_ seed: ForestFruitInstance) -> some View {
        let need = max(1, LittleForestStore.sproutEnergyCost - seed.sproutEnergy)
        return ZStack {
            Color.black.opacity(0.24)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .onTapGesture { pendingSeedFeed = nil }

            VStack(alignment: .leading, spacing: 12) {
                Text("草地休眠果种")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color(red: 0.706, green: 0.325, blue: 0.035))
                Text("给这颗\(seed.species.fruitName)种喂 1 颗小星星？")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ink)
                Text("这颗果种还差 \(need) 点能量破土长出新树苗。你手上现有 \(store.snapshot.starBalance) 颗专注小星星，1 颗可直接注入 +\(LittleForestStore.energyPerStar) 点发芽能量。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer()
                    Button("暂不喂") { pendingSeedFeed = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.07), in: Capsule())

                    Button("喂 1 颗小星星（+\(LittleForestStore.energyPerStar) 发芽能量）") {
                        pendingSeedFeed = nil
                        let sprouted = store.feedStarToSeed(id: seed.id)
                        if sprouted != nil || store.snapshot.starBalance >= 0 {
                            yardSim.reactEnergyPulse()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(
                        store.snapshot.starBalance > 0 ? Color(red: 0.851, green: 0.467, blue: 0.024) : Color.gray.opacity(0.45),
                        in: Capsule()
                    )
                    .disabled(store.snapshot.starBalance < 1)
                }
            }
            .padding(20)
            .frame(width: 410)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
        }
    }

    private func treeGrowthDialog(_ tree: ForestTreeInstance) -> some View {
        let stageLabels = ["破土嫩芽", "舒展小苗", "枝繁小树", "满树开花", "青涩挂果", "硕果成熟"]
        let ripeCount = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }.count
        return ZStack {
            Color.black.opacity(0.22)
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 26, style: .continuous))
                .onTapGesture { inspectedTreeId = nil }

            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(tree.species.fruitColor.opacity(0.18))
                            .frame(width: 42, height: 42)
                        Text(tree.species.emoji).font(.system(size: 22))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(tree.species.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ink)
                            Text("Lv.\(tree.stage) \(tree.stageName)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(greenDeep)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                        }
                        Text(tree.stage >= 6
                             ? "树上现有 \(ripeCount) 颗熟果 · 再攒 \(tree.remainingToNext) 点能量结新果"
                             : "累计 \(tree.energy) 能量 · 再浇 \(tree.remainingToNext) 点就能「\(tree.nextHint)」")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    Button {
                        inspectedTreeId = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(muted)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.07), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 4) {
                    ForEach(1...6, id: \.self) { lv in
                        let reached = lv <= tree.stage
                        let isCur = lv == tree.stage
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(reached ? greenDeep : Color.primary.opacity(0.10))
                                .frame(height: 6)
                            Text(stageLabels[lv - 1])
                                .font(.system(size: 9.5, weight: isCur ? .bold : .medium))
                                .foregroundStyle(isCur ? greenDeep : (reached ? ink.opacity(0.75) : muted.opacity(0.75)))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        store.advanceTreeNextStagePreview(id: tree.id)
                        yardSim.reactEnergyPulse()
                    } label: {
                        Label(tree.stage >= 6 ? "结一颗新果（体验）" : "下一阶段（体验成长）", systemImage: "wand.and.stars")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(greenDeep)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        if store.feedStarToTree(id: tree.id) {
                            yardSim.reactEnergyPulse()
                        }
                    } label: {
                        Label("喂 1 颗小星星（+\(LittleForestStore.energyPerStar) 能量）", systemImage: "sparkles")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                store.snapshot.starBalance > 0 ? Color(red: 0.851, green: 0.467, blue: 0.024) : Color.gray.opacity(0.45),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.snapshot.starBalance < 1)
                }
            }
            .padding(18)
            .frame(width: 440)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.2), radius: 18, y: 8)
        }
    }
}

// MARK: - 2.5D Interactive Dabing Courtyard Canvas View

private struct LittleForestYardCanvasView: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    @ObservedObject var sim: LittleForestYardSim
    let onTapRipeFruit: (ForestFruitInstance) -> Void
    let onTapFallenSeed: (ForestFruitInstance) -> Void
    let onTapTree: (ForestTreeInstance) -> Void
    let onDismissDrawers: () -> Void

    @State private var lastDragTranslation: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let frameInRoot = geo.frame(in: .named("desktopRoot"))
            TimelineView(.animation(minimumInterval: 1.0 / 45.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { rawCtx, size in
                    drawYardScene(ctx: rawCtx, size: size, timeSec: t)
                }
                .onAppear {
                    sim.clampCamera(viewSize: geo.size)
                    publishYardAnchor(frameInRoot: frameInRoot, size: geo.size)
                }
                .onChange(of: timeline.date) { _, newDate in
                    let entering = (dabingPet.forestTransitionPhase == .entering)
                    sim.step(now: newDate, viewSize: geo.size, freezeDog: entering)
                    publishYardAnchor(frameInRoot: frameInRoot, size: geo.size)
                }
                .onChange(of: dabingPet.forestTransitionPhase) { oldPhase, newPhase in
                    if oldPhase == .entering && newPhase == .inside {
                        sim.dogFlipX = dabingPet.lastForestWalkFacingLeft ? -1 : 1
                        sim.dogVX = 0
                        sim.dogVY = 0
                        sim.roamTimer = 1.6
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { val in
                            let dx = Double(val.translation.width - lastDragTranslation.width)
                            let dy = Double(val.translation.height - lastDragTranslation.height)
                            lastDragTranslation = val.translation
                            sim.panBy(dx: dx, dy: dy, viewSize: geo.size)
                        }
                        .onEnded { _ in
                            lastDragTranslation = .zero
                        }
                )
                .onTapGesture { location in
                    onDismissDrawers()
                    handleTap(at: location, viewSize: geo.size)
                }
            }
        }
    }

    private func publishYardAnchor(frameInRoot: CGRect, size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        let sc = ForestYardGeometry.depthScale(y: sim.dogY)
        let localX = (sim.dogX - sim.camX) * sim.zoom + Double(size.width) * 0.5
        let localY = (sim.dogY - sim.dogZ * sc - sim.camY) * sim.zoom + Double(size.height) * 0.5
        let rootPt = CGPoint(
            x: frameInRoot.minX + CGFloat(localX),
            y: frameInRoot.minY + CGFloat(localY)
        )
        let yardScale = CGFloat(0.92 * sc * sim.zoom)
        dabingPet.updateForestAnchor(footPointInRoot: rootPt, scale: yardScale)
    }

    private func handleTap(at screenPt: CGPoint, viewSize: CGSize) {
        let wp = sim.screenToWorld(screenPt, viewSize: viewSize)

        // 1. Tap Dabing
        let dsc = ForestYardGeometry.depthScale(y: sim.dogY)
        if hypot(Double(wp.x) - sim.dogX, Double(wp.y) - (sim.dogY - sim.dogZ * dsc - 44 * dsc)) <= 62 * dsc {
            sim.reactPetted()
            store.petDabingInYard()
            dabingPet.applyLittleForestInteraction(bondDelta: 1, moodDelta: 4)
            dabingPet.performHaptic(.alignment)
            return
        }

        // 2. Tap Ripe Fruit
        for tree in store.snapshot.trees {
            let ripe = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
            guard !ripe.isEmpty else { continue }
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
            let hits = ForestTreeRenderer.fruitHitPoints(x: pos.x, y: pos.y, scale: sc, tree: tree, potted: pos.potted, ripeFruits: ripe)
            if let hit = hits.min(by: { hypot(Double(wp.x - $0.point.x), Double(wp.y - $0.point.y)) < hypot(Double(wp.x - $1.point.x), Double(wp.y - $1.point.y)) }),
               hypot(Double(wp.x - hit.point.x), Double(wp.y - hit.point.y)) <= 34 {
                onTapRipeFruit(hit.fruit)
                return
            }
        }

        // 3. Tap Fallen Seed
        for seed in store.snapshot.fruits where seed.state == .fallen {
            if hypot(Double(wp.x) - seed.groundX, Double(wp.y) - seed.groundY) <= 34 {
                onTapFallenSeed(seed)
                return
            }
        }

        // 3.5 Tap Any Tree -> open 6-stage tree growth inspector
        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
            if hypot(Double(wp.x) - pos.x, Double(wp.y) - (pos.y - 72 * sc)) <= 72 * sc {
                onTapTree(tree)
                return
            }
        }

        // 4. Tap Food Dish or Cushion
        if hypot(Double(wp.x) - 255, Double(wp.y) - 745) <= 46 {
            sim.sendToDish()
            return
        }
        if hypot(Double(wp.x) - Double(ForestYardGeometry.cushionSpot.x), Double(wp.y) - Double(ForestYardGeometry.cushionSpot.y)) <= 56 {
            sim.sendToBed()
            return
        }

        // 5. Tap Courtyard Ground -> walk Dabing there
        if Double(wp.y) >= ForestYardGeometry.groundMinY - 15 && Double(wp.y) <= ForestYardGeometry.groundMaxY + 25 {
            sim.walkTo(worldPoint: wp)
        }
    }

    // MARK: Master 2.5D Courtyard Renderer

    private func drawYardScene(ctx rawCtx: GraphicsContext, size: CGSize, timeSec: Double) {
        let vw = size.width
        let vh = size.height

        // 1. Parallax Sunlit Sky, Sun Glow, Clouds & Rolling Hills
        let skyRect = CGRect(x: 0, y: 0, width: vw, height: vh)
        rawCtx.fill(
            Path(skyRect),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.875, green: 0.949, blue: 0.918), Color(red: 0.969, green: 0.984, blue: 0.957)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: vh * 0.65)
            )
        )

        let sunX = vw * 0.82 - CGFloat(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.08
        let sunY = vh * 0.18
        rawCtx.fill(
            Path(ellipseIn: CGRect(x: sunX - 180, y: sunY - 180, width: 360, height: 360)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.957, blue: 0.776).opacity(0.55), Color.clear]),
                center: CGPoint(x: sunX, y: sunY),
                startRadius: 8,
                endRadius: 180
            )
        )

        // Drifting storybook clouds
        let cShift = CGFloat(-sim.camX * 0.14 + sin(timeSec * 0.12) * 16)
        drawCloud(in: rawCtx, cx: 240 + cShift, cy: vh * 0.17, r: 30)
        drawCloud(in: rawCtx, cx: 640 + cShift, cy: vh * 0.13, r: 24)
        drawCloud(in: rawCtx, cx: 1020 + cShift, cy: vh * 0.19, r: 32)

        // World-space transformed context
        var wCtx = rawCtx
        wCtx.translateBy(x: vw * 0.5, y: vh * 0.5)
        wCtx.scaleBy(x: sim.zoom, y: sim.zoom)
        wCtx.translateBy(x: -sim.camX, y: -sim.camY)

        drawCourtyardGround(in: wCtx, timeSec: timeSec)
        drawCushion(in: wCtx, x: Double(ForestYardGeometry.cushionSpot.x), y: Double(ForestYardGeometry.cushionSpot.y))

        // Depth-sorted entities (back-to-front by footY)
        struct DrawEntry {
            let footY: Double
            let draw: (GraphicsContext) -> Void
        }
        var queue: [DrawEntry] = [
            DrawEntry(footY: 525) { drawDoghouse(in: $0, x: 345, y: 525) },
            DrawEntry(footY: 745) { drawFoodDish(in: $0, x: 255, y: 745) },
            DrawEntry(footY: 795) { drawToyBasket(in: $0, x: 455, y: 795) },
            DrawEntry(footY: 765) { drawSideTable(in: $0, x: 635, y: 765) },
            DrawEntry(footY: 495) { drawGardenBench(in: $0, x: 960, y: 495) },
            DrawEntry(footY: 785) { drawBirdbath(in: $0, x: 1755, y: 785) },
            DrawEntry(footY: sim.dogY) { drawYardDabing(in: $0, timeSec: timeSec) },
            DrawEntry(footY: sim.bird.flying ? 9999 : sim.bird.y + 1) { drawBird(in: $0, timeSec: timeSec) },
        ]

        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let ripe = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
            queue.append(DrawEntry(footY: pos.y) { drawWorldTree(in: $0, tree: tree, ripeFruits: ripe, timeSec: timeSec) })
        }

        for seed in store.snapshot.fruits where seed.state == .fallen {
            queue.append(DrawEntry(footY: seed.groundY) { drawFallenSeed(in: $0, seed: seed, timeSec: timeSec) })
        }

        if sim.ball.active {
            queue.append(DrawEntry(footY: sim.ball.y) { drawYardBall(in: $0) })
        }

        queue.sort { $0.footY < $1.footY }
        for item in queue {
            item.draw(wCtx)
        }

        // Particles
        for p in sim.particles {
            let alpha = max(0, 1 - p.life / p.maxLife)
            let sc = ForestYardGeometry.depthScale(y: p.y)
            let py = p.y - p.z * sc
            var pCtx = wCtx
            pCtx.opacity = alpha
            switch p.kind {
            case .heart:
                pCtx.draw(Text("♥").font(.system(size: p.size * sc * 1.4, weight: .bold)).foregroundStyle(p.color), at: CGPoint(x: p.x, y: py))
            case .star:
                pCtx.draw(Text("✦").font(.system(size: p.size * sc * 1.4, weight: .bold)).foregroundStyle(p.color), at: CGPoint(x: p.x, y: py))
            case .dust, .crumb:
                let r = p.size * sc
                pCtx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: py - r, width: r * 2, height: r * 2)), with: .color(p.color))
            }
        }

        // 2. Bottom-right Minimap (exact Xiaomi Growth layout)
        drawMinimap(in: rawCtx, viewSize: size)
    }

    private func drawCloud(in ctx: GraphicsContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
        let color = Color.white.opacity(0.72)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 1.55, y: cy - r * 0.5, width: r * 1.4, height: r * 1.4)), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.15, y: cy - r * 0.52, width: r * 1.5, height: r * 1.5)), with: .color(color))
    }

    private func drawCourtyardGround(in ctx: GraphicsContext, timeSec: Double) {
        let groundRect = CGRect(x: 0, y: 415, width: ForestYardGeometry.worldW, height: ForestYardGeometry.worldH - 415)
        ctx.fill(
            Path(groundRect),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.710, green: 0.859, blue: 0.725), Color(red: 0.659, green: 0.831, blue: 0.682), Color(red: 0.765, green: 0.894, blue: 0.780)]),
                startPoint: CGPoint(x: 0, y: 415),
                endPoint: CGPoint(x: 0, y: ForestYardGeometry.worldH)
            )
        )

        // Soft sunlit lawn patches
        ctx.fill(Path(ellipseIn: CGRect(x: 150, y: 505, width: 640, height: 310)), with: .color(Color(red: 0.910, green: 0.969, blue: 0.839).opacity(0.24)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1400, y: 455, width: 680, height: 350)), with: .color(Color(red: 0.910, green: 0.969, blue: 0.839).opacity(0.24)))

        // Right Zone: Elevated 阳光果坡 terrace + wooden steps
        ctx.fill(Path(roundedRect: CGRect(x: 1425, y: 445, width: 680, height: 415), cornerRadius: 42), with: .color(Color(red: 0.592, green: 0.776, blue: 0.624)))
        ctx.fill(Path(roundedRect: CGRect(x: 1425, y: 435, width: 680, height: 405), cornerRadius: 42), with: .color(Color(red: 0.682, green: 0.847, blue: 0.698)))
        let step1 = Path(roundedRect: CGRect(x: 1404, y: 628, width: 22, height: 84), cornerRadius: 5)
        ctx.fill(step1, with: .color(Color(red: 0.784, green: 0.608, blue: 0.431)))
        ctx.stroke(step1, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)
        let step2 = Path(roundedRect: CGRect(x: 1422, y: 632, width: 22, height: 76), cornerRadius: 5)
        ctx.fill(step2, with: .color(Color(red: 0.851, green: 0.682, blue: 0.502)))
        ctx.stroke(step2, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)

        // Empty tree planting beds
        let usedSlots = Set(store.snapshot.trees.map(\.slot))
        for (idx, sl) in ForestYardGeometry.treeSlots.enumerated() where !usedSlots.contains(idx) && !sl.potted {
            let bed = Path(ellipseIn: CGRect(x: sl.x - 34, y: sl.y - 14, width: 68, height: 28))
            ctx.fill(bed, with: .color(Color(red: 0.604, green: 0.471, blue: 0.329).opacity(0.16)))
            ctx.stroke(bed, with: .color(Color(red: 0.525, green: 0.376, blue: 0.231).opacity(0.35)), style: StrokeStyle(lineWidth: 1.6, dash: [5, 5]))
        }

        // Back white picket fence
        ctx.fill(Path(CGRect(x: 70, y: 392, width: ForestYardGeometry.worldW - 140, height: 7)), with: .color(Color(red: 0.906, green: 0.871, blue: 0.796)))
        ctx.fill(Path(CGRect(x: 70, y: 412, width: ForestYardGeometry.worldW - 140, height: 7)), with: .color(Color(red: 0.906, green: 0.871, blue: 0.796)))
        var fx = 80.0
        while fx <= ForestYardGeometry.worldW - 80 {
            var post = Path()
            post.move(to: CGPoint(x: fx - 7, y: 428))
            post.addLine(to: CGPoint(x: fx - 7, y: 384))
            post.addLine(to: CGPoint(x: fx, y: 376))
            post.addLine(to: CGPoint(x: fx + 7, y: 384))
            post.addLine(to: CGPoint(x: fx + 7, y: 428))
            post.closeSubpath()
            ctx.fill(post, with: .color(Color(red: 0.953, green: 0.925, blue: 0.878)))
            ctx.stroke(post, with: .color(Color(red: 0.706, green: 0.647, blue: 0.549)), lineWidth: 1.2)
            fx += 34
        }

        // Center Zone: 盆栽广场 cobblestone oval
        let plazaOuter = Path(ellipseIn: CGRect(x: 1120 - 195, y: 665 - 108, width: 390, height: 216))
        ctx.fill(plazaOuter, with: .color(Color(red: 0.910, green: 0.875, blue: 0.788)))
        ctx.stroke(plazaOuter, with: .color(Color(red: 0.788, green: 0.741, blue: 0.635)), lineWidth: 3)
        ctx.fill(Path(ellipseIn: CGRect(x: 1120 - 165, y: 665 - 88, width: 330, height: 176)), with: .color(Color(red: 0.949, green: 0.922, blue: 0.851)))

        // Stepping stones connecting all 3 zones
        let stones: [(Double, Double, Double, Double)] = [
            (350, 610, 28, 15), (415, 645, 26, 14), (485, 678, 30, 15), (560, 682, 26, 14),
            (635, 672, 28, 14), (710, 668, 30, 15), (785, 666, 28, 14), (860, 666, 30, 15),
            (1345, 668, 28, 14), (1480, 670, 28, 14), (1555, 658, 26, 13), (1630, 675, 28, 14),
            (1710, 695, 26, 13), (1790, 682, 28, 14),
        ]
        for (sx, sy, rx, ry) in stones {
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry + 3, width: rx * 2, height: ry * 2)), with: .color(Color(red: 0.275, green: 0.376, blue: 0.290).opacity(0.14)))
            let st = Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry, width: rx * 2, height: ry * 2))
            ctx.fill(st, with: .color(Color(red: 0.937, green: 0.906, blue: 0.831)))
            ctx.stroke(st, with: .color(Color(red: 0.792, green: 0.749, blue: 0.655)), lineWidth: 1.4)
        }

        // Tap-to-walk ripples
        for rp in sim.ripples {
            let p = rp.life / rp.maxLife
            let sc = ForestYardGeometry.depthScale(y: rp.y)
            let rx = (12 + p * 34) * sc
            let ry = (5 + p * 14) * sc
            ctx.stroke(
                Path(ellipseIn: CGRect(x: rp.x - rx, y: rp.y - ry, width: rx * 2, height: ry * 2)),
                with: .color(Color(red: 0.361, green: 0.486, blue: 0.576).opacity((1 - p) * 0.8)),
                lineWidth: 2.2
            )
        }
    }

    private func drawDoghouse(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -96, y: -22, width: 204, height: 68)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.18)))

        let wall = Path(roundedRect: CGRect(x: -78, y: -96, width: 156, height: 104), cornerRadius: 8)
        ctx.fill(wall, with: .color(Color(red: 0.906, green: 0.788, blue: 0.624)))
        ctx.stroke(wall, with: .color(Color(red: 0.612, green: 0.471, blue: 0.322)), lineWidth: 2.4)

        var door = Path()
        door.move(to: CGPoint(x: -36, y: 8))
        door.addLine(to: CGPoint(x: -36, y: -42))
        door.addArc(center: CGPoint(x: 0, y: -42), radius: 36, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        door.addLine(to: CGPoint(x: 36, y: 8))
        door.closeSubpath()
        ctx.fill(door, with: .color(Color(red: 0.278, green: 0.212, blue: 0.169)))

        var roof = Path()
        roof.move(to: CGPoint(x: -98, y: -86))
        roof.addLine(to: CGPoint(x: -6, y: -158))
        roof.addLine(to: CGPoint(x: 94, y: -86))
        roof.addLine(to: CGPoint(x: 74, y: -76))
        roof.addLine(to: CGPoint(x: -6, y: -134))
        roof.addLine(to: CGPoint(x: -82, y: -76))
        roof.closeSubpath()
        ctx.fill(roof, with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.stroke(roof, with: .color(Color(red: 0.247, green: 0.353, blue: 0.431)), lineWidth: 2.6)

        let plate = Path(roundedRect: CGRect(x: -27, y: -107, width: 54, height: 18), cornerRadius: 9)
        ctx.fill(plate, with: .color(Color(red: 1.0, green: 0.976, blue: 0.933)))
        ctx.stroke(plate, with: .color(Color(red: 0.612, green: 0.471, blue: 0.322)), lineWidth: 1.5)
        ctx.draw(Text("大饼家").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 0.365, green: 0.259, blue: 0.176)), at: CGPoint(x: 0, y: -98))
    }

    private func drawCushion(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 54)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.14)))
        let outer = Path(ellipseIn: CGRect(x: -56, y: -26, width: 112, height: 48))
        ctx.fill(outer, with: .color(Color(red: 0.482, green: 0.616, blue: 0.690)))
        ctx.stroke(outer, with: .color(Color(red: 0.322, green: 0.439, blue: 0.522)), lineWidth: 2)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -21, width: 84, height: 34)), with: .color(Color(red: 0.976, green: 0.965, blue: 0.937)))
    }

    private func drawFoodDish(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -11, width: 84, height: 32)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.15)))
        let tray = Path(roundedRect: CGRect(x: -36, y: -12, width: 72, height: 18), cornerRadius: 6)
        ctx.fill(tray, with: .color(Color(red: 0.784, green: 0.608, blue: 0.431)))
        ctx.stroke(tray, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)
        ctx.fill(Path(ellipseIn: CGRect(x: -31, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4.5, y: -14.8, width: 23, height: 9.6)), with: .color(Color(red: 0.616, green: 0.847, blue: 0.902)))
    }

    private func drawToyBasket(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -30, y: -9, width: 60, height: 26)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.15)))
        var body = Path()
        body.move(to: CGPoint(x: -26, y: -20))
        body.addLine(to: CGPoint(x: -20, y: 4))
        body.addQuadCurve(to: CGPoint(x: 20, y: 4), control: CGPoint(x: 0, y: 12))
        body.addLine(to: CGPoint(x: 26, y: -20))
        body.closeSubpath()
        ctx.fill(body, with: .color(Color(red: 0.831, green: 0.639, blue: 0.416)))
        ctx.stroke(body, with: .color(Color(red: 0.600, green: 0.427, blue: 0.235)), lineWidth: 1.8)
    }

    private func drawSideTable(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -52, y: -18, width: 112, height: 48)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        for (lx, ly) in [(-34.0, -8.0), (34.0, -8.0), (0.0, 12.0)] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: ly - 44))
            leg.addLine(to: CGPoint(x: lx, y: ly))
            ctx.stroke(leg, with: .color(Color(red: 0.725, green: 0.427, blue: 0.235)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -54, y: -71, width: 108, height: 48)), with: .color(Color(red: 0.827, green: 0.514, blue: 0.298)))
        ctx.fill(Path(ellipseIn: CGRect(x: -46, y: -66.5, width: 92, height: 39)), with: .color(Color(red: 0.965, green: 0.980, blue: 0.988).opacity(0.9)))
    }

    private func drawGardenBench(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -72, y: -12, width: 144, height: 40)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        for lx in [-50.0, 50.0] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: -44))
            leg.addLine(to: CGPoint(x: lx, y: 6))
            ctx.stroke(leg, with: .color(Color(red: 0.282, green: 0.357, blue: 0.329)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        let back = Path(roundedRect: CGRect(x: -64, y: -50, width: 128, height: 16), cornerRadius: 4)
        ctx.fill(back, with: .color(Color(red: 0.847, green: 0.651, blue: 0.447)))
        ctx.stroke(back, with: .color(Color(red: 0.557, green: 0.396, blue: 0.239)), lineWidth: 1.8)
        let seat = Path(roundedRect: CGRect(x: -68, y: -26, width: 136, height: 16), cornerRadius: 4)
        ctx.fill(seat, with: .color(Color(red: 0.898, green: 0.722, blue: 0.525)))
        ctx.stroke(seat, with: .color(Color(red: 0.557, green: 0.396, blue: 0.239)), lineWidth: 1.8)
    }

    private func drawBirdbath(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -32, y: -7, width: 64, height: 26)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        let stem = Path(roundedRect: CGRect(x: -10, y: -44, width: 20, height: 48), cornerRadius: 6)
        ctx.fill(stem, with: .color(Color(red: 0.843, green: 0.855, blue: 0.831)))
        ctx.stroke(stem, with: .color(Color(red: 0.561, green: 0.596, blue: 0.569)), lineWidth: 1.8)
        let basin = Path(ellipseIn: CGRect(x: -34, y: -58, width: 68, height: 28))
        ctx.fill(basin, with: .color(Color(red: 0.843, green: 0.855, blue: 0.831)))
        ctx.stroke(basin, with: .color(Color(red: 0.561, green: 0.596, blue: 0.569)), lineWidth: 1.8)
        ctx.fill(Path(ellipseIn: CGRect(x: -27, y: -55, width: 54, height: 20)), with: .color(Color(red: 0.639, green: 0.851, blue: 0.902)))
    }

    private func drawBird(in rawCtx: GraphicsContext, timeSec: Double) {
        let b = sim.bird
        let sc = ForestYardGeometry.depthScale(y: b.y)
        let bx = b.x
        let by = b.y - b.z * sc
        let hop = !b.flying ? abs(sin(timeSec * 5.2)) * 4 : 0
        var ctx = rawCtx
        ctx.translateBy(x: bx, y: by - hop)
        ctx.scaleBy(x: b.flip * sc * 0.9, y: sc * 0.9)
        ctx.fill(Path(ellipseIn: CGRect(x: -14, y: -20, width: 28, height: 20)), with: .color(Color(red: 0.482, green: 0.651, blue: 0.678)))
        ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -15, width: 18, height: 14)), with: .color(Color(red: 1.0, green: 0.914, blue: 0.741)))
        var wingCtx = ctx
        wingCtx.translateBy(x: -2, y: -12)
        wingCtx.rotate(by: .radians(b.flying ? sin(timeSec * 22) * 0.85 : -0.1))
        wingCtx.fill(Path(ellipseIn: CGRect(x: -17, y: -7, width: 22, height: 10)), with: .color(Color(red: 0.337, green: 0.471, blue: 0.541)))
        ctx.fill(Path(ellipseIn: CGRect(x: 6, y: -15, width: 4.5, height: 4.5)), with: .color(Color(red: 0.145, green: 0.192, blue: 0.212)))
    }

    private func drawYardBall(in rawCtx: GraphicsContext) {
        let ball = sim.ball
        let sc = ForestYardGeometry.depthScale(y: ball.y)
        let r = 12 * sc
        let sh = max(0, 1 - ball.z / 180)
        rawCtx.fill(Path(ellipseIn: CGRect(x: ball.x - r * 1.1 * sh, y: ball.y - r * 0.45 * sh + 2, width: r * 2.2 * sh, height: r * 0.9 * sh)), with: .color(Color(red: 0.11, green: 0.25, blue: 0.19).opacity(0.20 * sh)))
        var ctx = rawCtx
        ctx.translateBy(x: ball.x, y: ball.y - ball.z * sc - r * 0.7)
        ctx.rotate(by: .radians(ball.spin))
        let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.fill(circle, with: .color(Color(red: 0.949, green: 0.722, blue: 0.400)))
        ctx.stroke(circle, with: .color(Color(red: 0.769, green: 0.514, blue: 0.196)), lineWidth: 1.6)
    }

    // MARK: Organic Multi-Stage Botanical Tree Renderer

    private func drawWorldTree(in rawCtx: GraphicsContext, tree: ForestTreeInstance, ripeFruits: [ForestFruitInstance], timeSec: Double) {
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
        let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: pos.x / ForestYardGeometry.worldW)
        ForestTreeRenderer.drawTree(
            in: rawCtx,
            x: pos.x,
            y: pos.y,
            scale: sc,
            tree: tree,
            potted: pos.potted,
            ripeFruits: ripeFruits,
            timeSec: timeSec,
            wind: wind,
            showLabel: true
        )
    }

    private func drawFallenSeed(in ctx: GraphicsContext, seed: ForestFruitInstance, timeSec: Double) {
        let sc = ForestYardGeometry.depthScale(y: seed.groundY)
        let r = CGFloat(11.5 * sc)
        let gx = CGFloat(seed.groundX)
        let gy = CGFloat(seed.groundY)

        ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 1.25, y: gy + r * 0.4, width: r * 2.5, height: r * 0.72)), with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.18)))

        let ringR = r * 1.55
        let ringPath = Path(ellipseIn: CGRect(x: gx - ringR, y: gy - ringR, width: ringR * 2, height: ringR * 2))
        ctx.stroke(ringPath, with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.18)), lineWidth: 3)

        let prog = min(1.0, Double(seed.sproutEnergy) / Double(LittleForestStore.sproutEnergyCost))
        if prog > 0.01 {
            var arc = Path()
            arc.addArc(center: CGPoint(x: gx, y: gy), radius: ringR, startAngle: .radians(-.pi / 2), endAngle: .radians(-.pi / 2 + prog * 2 * .pi), clockwise: false)
            ctx.stroke(arc, with: .color(Color(red: 0.063, green: 0.725, blue: 0.506)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }

        ForestTreeRenderer.drawFruitGlyph(in: ctx, x: gx, y: gy, r: r, species: seed.species)

        if seed.sproutEnergy > 0 {
            let pulse = CGFloat(0.8 + 0.2 * sin(timeSec * 3.2 + Double(seed.id)))
            ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 0.46 * pulse, y: gy - r * 1.15, width: r * 0.44 * pulse, height: r * 0.26)), with: .color(Color(red: 0.133, green: 0.773, blue: 0.369)))
            ctx.fill(Path(ellipseIn: CGRect(x: gx + r * 0.02, y: gy - r * 1.15, width: r * 0.44 * pulse, height: r * 0.26)), with: .color(Color(red: 0.133, green: 0.773, blue: 0.369)))
        }

        ctx.draw(
            Text("\(seed.sproutEnergy)/\(LittleForestStore.sproutEnergyCost)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(red: 0.149, green: 0.302, blue: 0.243)),
            at: CGPoint(x: gx, y: gy + ringR + 12)
        )
    }

    // MARK: Unified Knitted Plush Dabing in the Yard (Same Entity & Renderer as Desktop)

    private func drawYardDabing(in rawCtx: GraphicsContext, timeSec: Double) {
        guard dabingPet.forestTransitionPhase != .entering else { return }
        let sc = ForestYardGeometry.depthScale(y: sim.dogY)
        let isMoving = hypot(sim.dogVX, sim.dogVY) > 14
        let isSprinting = (sim.dogState == .chase)
        let facingLeft = sim.dogFlipX < 0

        let spriteMode: DabingPetMode
        let pose: DabingYardPose
        switch sim.dogState {
        case .homeSleep:
            spriteMode = .sleep
            pose = .sleep(flipX: false)
        case .sit:
            spriteMode = sim.happyTimer > 0 ? .petting : .rest
            pose = .sit(blissful: sim.happyTimer > 0)
        case .eat:
            spriteMode = .snack
            pose = .eat
        case .chase, .walk, .roam:
            if sim.happyTimer > 0 && !isMoving {
                spriteMode = .happy
                pose = .happy
            } else {
                spriteMode = isMoving ? .patrol : .rest
                pose = .walk(facingLeft: facingLeft, isWalking: isMoving, isSprinting: isSprinting)
            }
        }

        let renderer = DabingSpriteCanvas(
            timeSec: timeSec,
            mode: spriteMode,
            fetchPhase: .idle,
            focusActive: dabingPet.focusActive,
            settings: dabingPet.profile.settings,
            scarf: dabingPet.scarfStyle,
            flipX: facingLeft,
            isDragging: false,
            dragSwingAngle: 0,
            landingBounceAge: nil,
            pawSwatAge: nil,
            lookOffset: .zero,
            actionElapsed: sim.dogState == .eat ? max(0, 2.6 - sim.eatTimer) : 0,
            snackFlight: nil,
            particles: []
        )

        var ctx = rawCtx
        renderer.drawInWorld(
            in: &ctx,
            x: CGFloat(sim.dogX),
            y: CGFloat(sim.dogY - sim.dogZ * sc),
            scale: CGFloat(0.92 * sc),
            yardPose: pose
        )
    }

    // MARK: Bottom-Right Minimap

    private func drawMinimap(in ctx: GraphicsContext, viewSize: CGSize) {
        let mw: CGFloat = 136
        let mh: CGFloat = 42
        let mx = viewSize.width - mw - 14
        let my = viewSize.height - mh - 52

        let box = Path(roundedRect: CGRect(x: mx, y: my, width: mw, height: mh), cornerRadius: 11)
        ctx.fill(box, with: .color(Color(red: 1.0, green: 0.992, blue: 0.965).opacity(0.86)))
        ctx.stroke(box, with: .color(Color(red: 0.510, green: 0.620, blue: 0.549).opacity(0.55)), lineWidth: 1.4)

        // 3 zone tint blocks
        ctx.fill(Path(CGRect(x: mx + 4, y: my + 14, width: mw * 0.33, height: mh - 18)), with: .color(Color(red: 0.655, green: 0.800, blue: 0.839).opacity(0.25)))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.33, y: my + 14, width: mw * 0.30, height: mh - 18)), with: .color(Color(red: 0.910, green: 0.875, blue: 0.788).opacity(0.45)))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.63, y: my + 14, width: mw * 0.32, height: mh - 18)), with: .color(Color(red: 0.659, green: 0.831, blue: 0.682).opacity(0.38)))

        let toMx: (Double) -> CGFloat = { wx in mx + 4 + CGFloat(wx / ForestYardGeometry.worldW) * (mw - 8) }
        let toMy: (Double) -> CGFloat = { wy in my + 4 + CGFloat(wy / ForestYardGeometry.worldH) * (mh - 8) }

        for t in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(t.slot)
            let tx = toMx(pos.x)
            let ty = toMy(pos.y)
            ctx.fill(Path(ellipseIn: CGRect(x: tx - 3, y: ty - 3, width: 6, height: 6)), with: .color(t.isPrimary ? Color(red: 0.851, green: 0.420, blue: 0.576) : Color(red: 0.125, green: 0.400, blue: 0.306)))
        }

        let dx = toMx(sim.dogX)
        let dy = toMy(sim.dogY)
        let activeScarf = dabingPet.scarfStyle
        ctx.fill(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(activeScarf.main))
        ctx.stroke(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(.white), lineWidth: 1.2)

        // Viewport rectangle
        let vx0 = max(mx + 2, min(mx + mw - 10, toMx(sim.camX - (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vx1 = max(vx0 + 8, min(mx + mw - 2, toMx(sim.camX + (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vy0 = max(my + 2, min(my + mh - 8, toMy(sim.camY - (Double(viewSize.height) * 0.5) / sim.zoom)))
        let vy1 = max(vy0 + 6, min(my + mh - 2, toMy(sim.camY + (Double(viewSize.height) * 0.5) / sim.zoom)))
        ctx.stroke(Path(CGRect(x: vx0, y: vy0, width: vx1 - vx0, height: vy1 - vy0)), with: .color(Color(red: 0.863, green: 0.604, blue: 0.275)), lineWidth: 1.5)
    }
}
