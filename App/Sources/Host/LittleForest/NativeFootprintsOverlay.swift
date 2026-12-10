import AppKit
import SwiftUI

// MARK: - Upgraded Growth Dashboard & Footprints Overlay (成长看板 · 资产、进度、礼物与规则说明书)

enum GrowthDashboardTab: String, CaseIterable, Identifiable {
    case overview
    case gifts
    case rules
    case footprints

    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "🎒 资产与进度"
        case .gifts: return "🎁 礼物与心愿"
        case .rules: return "📜 规则说明书"
        case .footprints: return "🏅 足迹与勋章"
        }
    }
}

@MainActor
struct NativeFootprintsOverlay: View {
    @ObservedObject var store: LittleForestStore
    let accent: Color
    var onOpenLittleForest: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @State private var selectedTab: GrowthDashboardTab = .overview
    @State private var pendingConfirmGift: ForestGiftItem? = nil
    @State private var redeemingGiftId: String? = nil

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)
    private let warmAmber = Color(red: 0.851, green: 0.467, blue: 0.024)
    private let coralRed = Color(red: 0.82, green: 0.20, blue: 0.22)
    private let skyBlue = Color(red: 0.12, green: 0.44, blue: 0.74)

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture {
                    onClose()
                }

            VStack(spacing: 12) {
                headerBar
                tabSwitcher

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        switch selectedTab {
                        case .overview:
                            overviewTabContent
                        case .gifts:
                            giftsTabContent
                        case .rules:
                            rulesTabContent
                        case .footprints:
                            footprintsTabContent
                        }
                    }
                    .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(18)
            .frame(maxWidth: 1080, maxHeight: 740)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 26, y: 10)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .overlay(alignment: .bottom) {
                if let toast = store.toastMessage {
                    Text(toast)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(ink.opacity(0.92), in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        .padding(.bottom, 38)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .alert(
                "向爸妈申请兑换心愿？",
                isPresented: Binding(
                    get: { pendingConfirmGift != nil },
                    set: { if !$0 { pendingConfirmGift = nil } }
                ),
                presenting: pendingConfirmGift
            ) { gift in
                Button("取消", role: .cancel) {
                    pendingConfirmGift = nil
                }
                Button("确认申请") {
                    let chosen = gift
                    pendingConfirmGift = nil
                    redeemingGiftId = chosen.id
                    Task { @MainActor in
                        await XiaoyaOSKernel.shared.redeemWishGift(chosen)
                        redeemingGiftId = nil
                    }
                }
            } message: { gift in
                if gift.costType == "energy" {
                    Text("即将申请「\(gift.emoji) \(gift.title)」（\(gift.costDisplayText)），不会扣除小树能量，提交后请等爸妈在后台确认兑现。")
                } else {
                    Text("即将申请「\(gift.emoji) \(gift.title)」，会先锁定扣除 \(gift.costDisplayText)；如果爸妈退回，资产会自动原路退还哦！")
                }
            }
        }
    }

    // MARK: - Header & Tab Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                        .frame(width: 36, height: 36)
                    Image(systemName: "chart.bar.doc.horizontal.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(warmAmber)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("我的成长看板")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(ink)
                    Text(store.snapshot.streakDays > 0
                         ? "已连续坚持 \(store.snapshot.streakDays) 天 · 资产、任务进度、心愿礼物与规则一目了然"
                         : "资产、节日任务进度、心愿礼物与规则说明书实时同步")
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
            .help("关闭成长看板")
        }
    }

    private var tabSwitcher: some View {
        HStack(spacing: 8) {
            ForEach(GrowthDashboardTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: .bold))
                        if tab == .overview && store.dashboardBadgeCount > 0 {
                            badgeDot("\(store.dashboardBadgeCount)", color: coralRed)
                        } else if tab == .gifts && store.pendingGiftCount > 0 {
                            badgeDot("\(store.pendingGiftCount)", color: warmAmber)
                        }
                    }
                    .foregroundStyle(isSelected ? .white : ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(isSelected ? greenDeep : Color.white.opacity(0.72), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    // MARK: - Tab 1: 资产与进度 (Asset Treasure Grid + Orchard Health + Campaigns + Trees)

    private var overviewTabContent: some View {
        let s = store.snapshot
        return VStack(alignment: .leading, spacing: 14) {
            // Orchard Health Status Banner
            orchardHealthBanner

            // 6 Treasure Asset Cards (能量 / 星星 / 果实 / 肥料 / 礼券 / 礼物与树苗)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                treasureCard(
                    emoji: "⚡",
                    title: "累计成长能量",
                    value: "\(s.totalEnergy) 颗",
                    detail: "已种 \(s.trees.count)/\(LittleForestStore.maxTrees) 棵树 · 主树 Lv.\(store.primaryTree.stage) \(store.primaryTree.stageName)",
                    bg: Color(red: 0.90, green: 0.96, blue: 1.0),
                    tint: skyBlue
                )
                treasureCard(
                    emoji: "🍎",
                    title: "熟果果篮",
                    value: "余 \(store.totalAvailableFruits) 颗",
                    detail: "累计摘果 \(store.totalPickedFruits) 颗 · 树上待摘 \(store.ripeFruitCount) 颗",
                    bg: Color(red: 1.0, green: 0.93, blue: 0.93),
                    tint: coralRed
                )
                treasureCard(
                    emoji: "🌿",
                    title: "成长肥料",
                    value: "\(s.fertilizerBalance) 袋",
                    detail: "每袋直接给小树 +\(s.growthRules.fertilizerEnergy) 能量（不减速）",
                    bg: Color(red: 0.89, green: 0.97, blue: 0.92),
                    tint: greenDeep
                )
                treasureCard(
                    emoji: "🎟️",
                    title: "装扮与心愿礼券",
                    value: "\(s.outfitTickets) 张",
                    detail: "可换大饼装扮，也可换爸妈心愿礼物",
                    bg: Color(red: 1.0, green: 0.96, blue: 0.86),
                    tint: warmAmber
                )
                treasureCard(
                    emoji: "⭐",
                    title: "专注小星星",
                    value: "\(s.starBalance) 颗",
                    detail: "喂树 +\(LittleForestStore.energyPerStar) 能量 · 也可兑心愿礼物",
                    bg: Color(red: 0.996, green: 0.953, blue: 0.88),
                    tint: warmAmber
                )
                treasureCard(
                    emoji: "🎁",
                    title: "礼物与收藏",
                    value: "已兑 \(store.fulfilledGiftCount) 份",
                    detail: "待爸妈兑现 \(store.pendingGiftCount) · 装扮 \(s.unlockedOutfits.count) 套 · 树苗 \(store.totalSeedCount)",
                    bg: Color(red: 0.96, green: 0.93, blue: 1.0),
                    tint: Color(red: 0.45, green: 0.24, blue: 0.78)
                )
            }

            // Fruit Species Breakdown Strip (shows exact counts per fruit!)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("🍎 各品种果实明细")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ink)
                    Spacer()
                    Text("成熟果子可摘进果篮喂大饼、染围巾或兑换心愿礼物")
                        .font(.system(size: 11))
                        .foregroundStyle(muted)
                }
                HStack(spacing: 8) {
                    ForEach(ForestTreeSpecies.catalog) { sp in
                        let item = s.basket[sp.id]
                        let avail = item?.availableCount ?? 0
                        let picked = item?.pickedCount ?? 0
                        VStack(spacing: 3) {
                            Text(sp.emoji).font(.system(size: 18))
                            Text(sp.fruitName)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            Text("余\(avail) / 摘\(picked)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(avail > 0 ? greenDeep : muted)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(avail > 0 ? 0.80 : 0.48), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            // Active Seasonal Campaigns & Quests
            let activeCampaigns = s.campaigns.filter(\.isActive)
            if !activeCampaigns.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("🎄 当前节日奇遇冲刺进度")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(ink)

                    ForEach(activeCampaigns) { camp in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(camp.title)
                                    .font(.system(size: 14, weight: .heavy))
                                    .foregroundStyle(coralRed)
                                Spacer()
                                Text("\(camp.startDate) ~ \(camp.endDate)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(muted)
                            }
                            if !camp.subtitle.isEmpty {
                                Text(camp.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(muted)
                            }
                            ForEach(camp.quests) { q in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(q.title)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(ink)
                                        Text(q.description)
                                            .font(.system(size: 11))
                                            .foregroundStyle(muted)
                                        ProgressView(
                                            value: Double(min(q.currentValue, q.targetValue)),
                                            total: Double(max(1, q.targetValue))
                                        )
                                        .tint(q.completed ? greenDeep : coralRed)
                                    }
                                    Spacer()
                                    if q.claimed {
                                        Text("已领奖 ✓")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(muted)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.primary.opacity(0.06), in: Capsule())
                                    } else if q.claimable {
                                        Button("🎁 领取奖励") {
                                            if let reward = store.claimQuestReward(questId: q.id),
                                               let oid = reward.outfitId,
                                               !oid.isEmpty,
                                               store.snapshot.unlockedOutfits.contains(oid),
                                               let outfit = store.snapshot.outfitCatalog.first(where: { $0.id == oid }) {
                                                _ = store.buyOrEquipOutfit(outfit)
                                                XiaoyaOSKernel.shared.dabing.applyLittleForestInteraction(bondDelta: 3, moodDelta: 10, outfitId: oid)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(coralRed, in: Capsule())
                                    } else {
                                        Text("\(q.currentValue) / \(q.targetValue)")
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundStyle(ink)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.white.opacity(0.85), in: Capsule())
                                    }
                                }
                                .padding(10)
                                .background(Color.white.opacity(0.80), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                        .padding(14)
                        .background(Color(red: 0.996, green: 0.953, blue: 0.945), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }

            // Planted Trees Growth Progress Strip
            VStack(alignment: .leading, spacing: 8) {
                Text("🌳 我的小森林果树进度（共 \(s.trees.count) 棵）")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ink)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(s.trees) { tree in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("\(tree.species.emoji) \(tree.species.name)")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(ink)
                                Spacer()
                                Text("Lv.\(tree.stage) \(tree.stageName)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(greenDeep)
                            }
                            ProgressView(value: Double(min(tree.energy, 300)), total: 300.0)
                                .tint(greenDeep)
                            Text(tree.stage >= 6 ? "已满级 · 能量 \(tree.energy)（再攒 \(tree.remainingToNext) 结新果）" : "能量 \(tree.energy)/300 · 再攒 \(tree.remainingToNext) \(tree.nextHint)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(muted)
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.74), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.60), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    @ViewBuilder
    private var orchardHealthBanner: some View {
        let s = store.snapshot
        if !s.activePests.isEmpty {
            HStack(spacing: 12) {
                Text("🐛").font(.system(size: 24))
                VStack(alignment: .leading, spacing: 2) {
                    let names = s.activePests.prefix(4).map(\.label).joined(separator: "、")
                    Text("果园警报：发现 \(s.activePests.count) 只顽固错字虫（\(names)）")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(coralRed)
                    Text("新获得的树能量暂时减速 50% 且暂停结熟果；去小芽语文默对即可捉虫并赢双倍肥料 + 礼券！")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer()
                if let onOpenChineseStudy {
                    Button("去小芽语文捉虫 →") {
                        onOpenChineseStudy()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(coralRed, in: Capsule())
                }
            }
            .padding(12)
            .background(Color(red: 1.0, green: 0.93, blue: 0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if s.isThirsty {
            HStack(spacing: 12) {
                Text("💧").font(.system(size: 24))
                VStack(alignment: .leading, spacing: 2) {
                    Text("小森林有点渴啦（已连续 \(s.daysInactive) 天未完成达标学习）")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(skyBlue)
                    Text("只要认真完成 1 次达标默写、写字或专注，小森林就会立刻恢复生机！")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer()
                if let onOpenChineseStudy {
                    Button("立刻去浇水 →") {
                        onOpenChineseStudy()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(skyBlue, in: Capsule())
                }
            }
            .padding(12)
            .background(Color(red: 0.90, green: 0.96, blue: 1.0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            HStack(spacing: 10) {
                Text("🌿").font(.system(size: 18))
                Text("果园状态：水润健康 · 全速成长中（没有错字毛毛虫，所有奖励 100% 到账！）")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(greenDeep)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(red: 0.89, green: 0.97, blue: 0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Tab 2: 礼物与心愿 (Real-World Wish Gifts + Redemptions + Virtual Collections)

    private var giftsTabContent: some View {
        let s = store.snapshot
        let activeGifts = s.gifts.filter(\.isActive)
        return VStack(alignment: .leading, spacing: 14) {
            // Section A: Real-World Parent Wish Gifts
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("🎁 爸爸妈妈的现实心愿礼物墙")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ink)
                        Text("攒够条件就可以点「申请兑换」，申请时会锁定对应礼券/果子/星星（累计能量里程碑不扣减），等爸妈在后台确认兑现！")
                            .font(.system(size: 11.5))
                            .foregroundStyle(muted)
                    }
                    Spacer()
                }

                if activeGifts.isEmpty {
                    Text("爸爸妈妈还没有添加心愿礼物，可以让爸妈在管理后台「今日成长」里添加你想要的礼物哦！")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .padding(18)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(activeGifts) { gift in
                            wishGiftCard(gift)
                        }
                    }
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            // Section B: My Redemption History
            if !s.giftRedemptions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("📬 我的心愿兑换记录")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(ink)
                    ForEach(s.giftRedemptions.prefix(12)) { red in
                        HStack(spacing: 10) {
                            Text(red.giftEmoji).font(.system(size: 20))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(red.giftTitle)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(ink)
                                if !red.parentNote.isEmpty {
                                    Text("爸妈留言：\(red.parentNote)")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(greenDeep)
                                }
                            }
                            Spacer()
                            redemptionStatusPill(red.status)
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }

            // Section C: Virtual Collections (Outfits, Scarves, Rare Seeds)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("✨ 我的虚拟装扮与稀有树苗收藏")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(ink)
                    Spacer()
                    if let onOpenLittleForest {
                        Button("去小森林换装 / 种树 →", action: onOpenLittleForest)
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(greenDeep)
                    }
                }
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("👗 大饼装扮（\(s.unlockedOutfits.count)/\(s.outfitCatalog.count)）")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(ink)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(s.outfitCatalog) { o in
                                let unlocked = s.unlockedOutfits.contains(o.id)
                                Text("\(o.emoji) \(o.name)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(unlocked ? greenDeep : muted)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(unlocked ? Color(red: 0.89, green: 0.97, blue: 0.92) : Color.primary.opacity(0.05), in: Capsule())
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("🌱 稀有树苗背包（共 \(store.totalSeedCount) 棵）")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(ink)
                        if s.seedInventory.isEmpty {
                            Text("完成节日奇遇任务即可赢取 🎄 圣诞星愿树等稀有树苗")
                                .font(.system(size: 11))
                                .foregroundStyle(muted)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], alignment: .leading, spacing: 6) {
                                ForEach(Array(s.seedInventory.keys.sorted()), id: \.self) { spId in
                                    let sp = ForestTreeSpecies.resolve(spId)
                                    Text("\(sp.emoji) \(sp.name) ×\(s.seedInventory[spId] ?? 0)")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .lineLimit(1)
                                        .foregroundStyle(coralRed)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(Color(red: 1.0, green: 0.93, blue: 0.92), in: Capsule())
                                }
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func wishGiftCard(_ gift: ForestGiftItem) -> some View {
        let cur = store.currentBalance(forCostType: gift.costType)
        let frac = min(1.0, Double(cur) / Double(max(1, gift.costAmount)))
        let canRedeem = store.canRedeemGift(gift)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(gift.emoji)
                    .font(.system(size: 28))
                    .frame(width: 44, height: 44)
                    .background(Color(red: 0.996, green: 0.953, blue: 0.88), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(gift.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ink)
                    Text(gift.costDisplayText)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(warmAmber)
                    if !gift.description.isEmpty {
                        Text(gift.description)
                            .font(.system(size: 11))
                            .foregroundStyle(muted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: frac, total: 1.0)
                    .tint(canRedeem ? greenDeep : warmAmber)
                HStack {
                    Text("当前进度：\(cur) / \(gift.costAmount)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(canRedeem ? greenDeep : muted)
                    Spacer()
                    if gift.isSoldOut {
                        Text("已达上限 ✓")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    } else {
                        let isBusy = redeemingGiftId == gift.id
                        Button(isBusy ? "申请中…" : (canRedeem ? "🎁 向爸妈申请兑换" : "还差 \(max(1, gift.costAmount - cur))")) {
                            pendingConfirmGift = gift
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(canRedeem ? .white : muted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(canRedeem ? greenDeep : Color.primary.opacity(0.08), in: Capsule())
                        .disabled(!canRedeem || isBusy)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(canRedeem ? greenDeep.opacity(0.35) : Color.white.opacity(0.7), lineWidth: 1.2)
        )
    }

    private func redemptionStatusPill(_ status: String) -> some View {
        let (text, fg, bg): (String, Color, Color) = {
            switch status {
            case "fulfilled": return ("✅ 爸妈已兑现", greenDeep, Color(red: 0.89, green: 0.97, blue: 0.92))
            case "rejected": return ("↩ 已退回（资产已还）", muted, Color.primary.opacity(0.07))
            default: return ("⏳ 等待爸妈确认", warmAmber, Color(red: 1.0, green: 0.95, blue: 0.84))
            }
        }()
        return Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }

    // MARK: - Tab 3: 规则说明书 (Kid-Friendly 3-Card Playbook Dynamically Synced to Backend Rules)

    private var rulesTabContent: some View {
        let r = store.snapshot.growthRules
        let minPct = Int(round(r.dictationMinAccuracy * 100))
        let excPct = Int(round(r.dictationExcellentAccuracy * 100))

        return VStack(alignment: .leading, spacing: 12) {
            Text("这些规则与爸爸妈妈在后台设置的最新参数完全同步，认真学每一项都有清清楚楚的回报！")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(muted)

            // Rule Card 1: How to earn rewards
            let goodScore = min(r.handwritingExcellentScore, max(r.handwritingMinScore, 18))
            let hwBullet: String = goodScore < r.handwritingExcellentScore
                ? "✍️ 写字 25 分打卡：≥ \(r.handwritingMinScore) 分（且涂改 ≥ 2 分）拿 1 袋肥料；≥ \(goodScore) 分或比上次进步额外 +1 张礼券；≥ \(r.handwritingExcellentScore) 分直接拿 2 袋肥料 + 2 张礼券！"
                : "✍️ 写字 25 分打卡：≥ \(r.handwritingMinScore) 分（且涂改 ≥ 2 分）拿 1 袋肥料；比上次进步额外 +1 张礼券；≥ \(r.handwritingExcellentScore) 分直接拿 2 袋肥料 + 2 张礼券！"
            rulePlaybookCard(
                emoji: "🌟",
                title: "一、怎么赚能量、肥料与礼券？",
                accentColor: greenDeep,
                bgColor: Color(red: 0.91, green: 0.98, blue: 0.94),
                bullets: [
                    "📝 字词默写：正确率 ≥ \(minPct)% 达标，拿基础能量 + 1 袋🌿肥料 + 节日任务进度 +1 天；达到 \(excPct)% 拿 2 袋肥料 + 1 张🎟️礼券；全对满分直接拿 2 袋肥料 + 2 张礼券！",
                    hwBullet,
                    "⏱️ 专注时钟：每次专注攒⚡能量和⭐小星星，喂给小树长大，满级 Lv.6 后就会结出🍎熟果。",
                    "🌿 成长肥料：在小森林点「撒肥料」，每袋直接给小树 +\(r.fertilizerEnergy) 能量（而且不怕毛毛虫减速）！"
                ]
            )

            // Rule Card 2: Quality gates & comeback challenge
            rulePlaybookCard(
                emoji: "🛡️",
                title: "二、为什么有时不发奖？怎么翻盘？",
                accentColor: warmAmber,
                bgColor: Color(red: 1.0, green: 0.96, blue: 0.89),
                bullets: [
                    "🎯 默写防敷衍门槛：如果本次默写正确率低于 \(minPct)%，不会发肥料和礼券，也不计入节日任务天数。",
                    "🔥 翻盘大机会：别灰心！先看笔顺复习错字，点「只重默错词」翻盘——只要翻盘正确率 ≥ 80%，立刻拿回奖励；错词全对更能赢得 2 袋肥料 + 2 张礼券！",
                    "✍️ 写字防潦草门槛：如果总分低于 \(r.handwritingMinScore) 分，或「卷面涂改」只有 1 分，本次暂不发奖；当天认真慢写一页重新打卡，达标后照样拿奖！",
                    "🎁 心愿礼物申请规则：用礼券 / 熟果 / 小星星换礼物时，提交申请会先锁定扣除对应数量；若爸妈退回申请，系统会自动原路退还，一分都不会丢。累计能量里程碑礼物不扣除能量！"
                ]
            )

            // Rule Card 3: Pests & Thirsty Orchard
            let card3Bullets: [String] = {
                var items: [String] = []
                if r.enablePests {
                    items.append("🐛 顽固错字毛毛虫：同一个词累计写错满 \(r.pestWrongThreshold) 次，主树上就会爬出一条错字毛毛虫，新获得的小树能量会减速 50% 并暂停结新果（绝不会删掉你已经长大的树！）。")
                    items.append("🦸 捉虫英雄奖：错字虫会自动排在今日听写最前面！只要把它默写对，毛毛虫立刻消失，果园恢复全速，还额外奖你 +2 袋肥料 + 2 张礼券 + 5 能量！")
                } else {
                    items.append("🐛 错字毛毛虫保护：爸爸妈妈当前暂时关闭了错字毛毛虫减速功能。")
                }
                items.append(
                    r.enableThirsty
                        ? "💧 果园缺水提醒：如果连续 \(r.thirstyDaysThreshold) 天没有完成任意 1 次达标学习，小森林树叶会变干渴、大饼会打盹；只要认真完成 1 次达标学习，立刻回水恢复生机！"
                        : "💧 果园缺水提醒：爸爸妈妈当前暂时关闭了缺水提醒。"
                )
                return items
            }()
            rulePlaybookCard(
                emoji: "🐛",
                title: "三、错字毛毛虫与果园浇水规则",
                accentColor: coralRed,
                bgColor: Color(red: 1.0, green: 0.93, blue: 0.92),
                bullets: card3Bullets
            )
        }
    }

    private func rulePlaybookCard(emoji: String, title: String, accentColor: Color, bgColor: Color, bullets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(emoji).font(.system(size: 18))
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(accentColor)
            }
            ForEach(bullets, id: \.self) { line in
                Text(line)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bgColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(accentColor.opacity(0.22), lineWidth: 1.2)
        )
    }

    // MARK: - Tab 4: 足迹与勋章 (Original 7-Day Sticker Book & 8 Milestones Preserved)

    private var footprintsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                                .frame(width: 48, height: 48)
                            Image(systemName: "star.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(warmAmber)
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
    }

    // MARK: - Shared Components

    private func treasureCard(emoji: String, title: String, value: String, detail: String, bg: Color, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(emoji).font(.system(size: 18))
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(muted)
                Spacer()
            }
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
            Text(detail)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ink.opacity(0.78))
                .lineLimit(2)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(tint.opacity(0.18), lineWidth: 1.1))
    }

    private func badgeDot(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color, in: Capsule())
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
                ctx.stroke(stem, with: .color(warmAmber), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.36, y: c.y - r * 0.34, width: r * 0.34, height: r * 0.22)), with: .color(warmAmber))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.02, y: c.y - r * 0.28, width: r * 0.34, height: r * 0.22)), with: .color(warmAmber))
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
