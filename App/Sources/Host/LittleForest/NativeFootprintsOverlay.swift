import AppKit
import SwiftUI

// MARK: - Editorial Luminous Growth Dashboard & Footprints Overlay (成长看板)

enum GrowthDashboardTab: String, CaseIterable, Identifiable {
    case overview
    case gifts
    case rules
    case footprints

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "资产与进度"
        case .gifts: return "礼物与心愿"
        case .rules: return "规则说明"
        case .footprints: return "足迹与勋章"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .gifts: return "gift"
        case .rules: return "doc.text"
        case .footprints: return "rosette"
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: GrowthDashboardTab = .overview
    @State private var pendingConfirmGift: ForestGiftItem? = nil
    @State private var redeemingGiftId: String? = nil

    private var brandAccent: Color { accent }
    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    private var segmentItems: [XiaoyaSegmentItem] {
        GrowthDashboardTab.allCases.map { tab in
            let badge: Int = {
                switch tab {
                case .overview: return store.dashboardBadgeCount
                case .gifts: return store.pendingGiftCount
                case .rules, .footprints: return 0
                }
            }()
            return XiaoyaSegmentItem(id: tab.rawValue, title: tab.title, symbol: tab.symbol, badgeCount: badge)
        }
    }

    var body: some View {
        XiaoyaOverlayShell(
            title: "成长看板",
            subtitle: store.snapshot.streakDays > 0 ? "已连续坚持 \(store.snapshot.streakDays) 天" : "资产与进度实时同步",
            symbol: "chart.bar.doc.horizontal",
            accent: brandAccent,
            maxWidth: 1060,
            maxHeight: 720,
            usePaperStage: true,
            stagePadding: 22,
            toastMessage: store.toastMessage,
            closeHelp: "关闭成长看板",
            onClose: onClose,
            center: {
                XiaoyaSegmentedControl(
                    items: segmentItems,
                    selectedId: selectedTab.rawValue,
                    accent: brandAccent
                ) { nextId in
                    if let tab = GrowthDashboardTab(rawValue: nextId) {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                            selectedTab = tab
                        }
                    }
                }
            },
            trailing: {
                if let onOpenLittleForest {
                    Button(action: onOpenLittleForest) {
                        Label("去小森林", systemImage: "tree")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))
                }
            },
            content: {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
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
                    .padding(.bottom, 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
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
            let title = XiaoyaTextSanitizer.clean(gift.title)
            let cost = XiaoyaCollectionSymbols.cleanCostText(costType: gift.costType, amount: gift.costAmount)
            if gift.costType == "energy" {
                Text("即将申请「\(title)」（\(cost)），不会扣除小树能量，提交后请等爸妈在后台确认兑现。")
            } else {
                Text("即将申请「\(title)」，会先锁定扣除 \(cost)；如果爸妈退回，资产会自动原路退还。")
            }
        }
    }

    // MARK: - Tab 1: 资产与进度 (Editorial Growth Journal Layout — Zero Box-in-Box Clutter)

    private var overviewTabContent: some View {
        let s = store.snapshot
        let primaryTree = store.primaryTree
        return VStack(alignment: .leading, spacing: 18) {
            // 1. Quiet Top Status Whisper (Unboxed when healthy)
            orchardStatusStrip

            // 2. Single Luminous Asset Ledger Card (Hero Focal Metric + Hairline-Separated Ledger)
            HStack(alignment: .center, spacing: 0) {
                // Left Focal Anchor: Cumulative Energy & Primary Tree
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(brandAccent)
                        Text("累计成长能量")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(s.totalEnergy)")
                            .font(.system(size: 36, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(brandAccent)
                        Text("颗")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        XiaoyaProgressTrack(
                            value: Double(min(primaryTree.energy, 300)),
                            total: 300.0,
                            accent: brandAccent,
                            height: 4
                        )
                        HStack {
                            Text("主树 Lv.\(primaryTree.stage) \(primaryTree.stageName)")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(ink)
                            Spacer()
                            Text("已种 \(s.trees.count)/\(LittleForestStore.maxTrees) 棵")
                                .font(.system(size: 11, weight: .regular, design: .monospaced))
                                .foregroundStyle(muted)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(width: 256, alignment: .leading)
                .padding(.trailing, 24)

                XiaoyaHairlineDivider(vertical: true, inset: 4)
                    .frame(height: 124)

                // Right Ledger: 5 Crisp Hairline-Separated Metrics (Zero Individual Boxes)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ledgerCell(
                            symbol: "basket",
                            title: "熟果果篮",
                            value: "\(store.totalAvailableFruits)",
                            unit: "颗可用",
                            caption: "累计摘 \(store.totalPickedFruits) · 树上待摘 \(store.ripeFruitCount)"
                        )
                        XiaoyaHairlineDivider(vertical: true, inset: 6)
                            .frame(height: 52)
                        ledgerCell(
                            symbol: "leaf",
                            title: "成长肥料",
                            value: "\(s.fertilizerBalance)",
                            unit: "袋",
                            caption: "每袋 +\(s.growthRules.fertilizerEnergy) 能量 · 不减速"
                        )
                        XiaoyaHairlineDivider(vertical: true, inset: 6)
                            .frame(height: 52)
                        ledgerCell(
                            symbol: "ticket",
                            title: "装扮与心愿礼券",
                            value: "\(s.outfitTickets)",
                            unit: "张",
                            caption: "可换大饼装扮或心愿"
                        )
                    }
                    .padding(.bottom, 14)

                    XiaoyaHairlineDivider(inset: 16)

                    HStack(spacing: 0) {
                        ledgerCell(
                            symbol: "star",
                            title: "专注小星星",
                            value: "\(s.starBalance)",
                            unit: "颗",
                            caption: "喂树 +\(LittleForestStore.energyPerStar) 能量 · 可兑礼物"
                        )
                        XiaoyaHairlineDivider(vertical: true, inset: 6)
                            .frame(height: 52)
                        ledgerCell(
                            symbol: "gift",
                            title: "心愿礼物与收藏",
                            value: "\(store.fulfilledGiftCount)",
                            unit: "份已兑",
                            caption: "待兑现 \(store.pendingGiftCount) · 装扮 \(s.unlockedOutfits.count) 套 · 树苗 \(store.totalSeedCount)"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, 14)
                }
                .padding(.leading, 8)
                .frame(maxWidth: .infinity)
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 20)

            // 3. Botanical Fruit Specimen Shelf (Airy Hairline Strip, Zero Box Clutter)
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "各品种果实图鉴",
                    symbol: "leaf",
                    trailingText: "成熟果子可摘进果篮喂大饼、染围巾或兑换心愿"
                )

                HStack(spacing: 0) {
                    ForEach(Array(ForestTreeSpecies.catalog.enumerated()), id: \.element.id) { idx, sp in
                        let item = s.basket[sp.id]
                        let avail = item?.availableCount ?? 0
                        let picked = item?.pickedCount ?? 0
                        let hasStock = avail > 0
                        let seen = hasStock || picked > 0

                        VStack(spacing: 7) {
                            ZStack {
                                if hasStock {
                                    Circle()
                                        .fill(brandAccent.opacity(0.09))
                                        .frame(width: 34, height: 34)
                                }
                                XiaoyaFruitGlyph(
                                    speciesId: sp.id,
                                    unlocked: seen,
                                    tint: hasStock ? brandAccent : (seen ? ink : XiaoyaPalette.tertiaryInk),
                                    size: 21
                                )
                            }
                            .frame(height: 34)

                            Text(sp.fruitName)
                                .font(.system(size: 11.5, weight: hasStock ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(hasStock ? ink : muted)
                                .lineLimit(1)

                            Text("余\(avail) · 摘\(picked)")
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(hasStock ? brandAccent : XiaoyaPalette.tertiaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)

                        if idx < ForestTreeSpecies.catalog.count - 1 {
                            XiaoyaHairlineDivider(vertical: true, inset: 10)
                                .frame(height: 54)
                        }
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 18)

            // 4. Bottom Editorial Pair: Seasonal Campaigns + Forest Trees
            let activeCampaigns = s.campaigns.filter(\.isActive)
            HStack(alignment: .top, spacing: 16) {
                if !activeCampaigns.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        XiaoyaSectionHeader(
                            title: "当前节日奇遇",
                            symbol: "flag",
                            tint: brandAccent
                        )

                        ForEach(Array(activeCampaigns.enumerated()), id: \.element.id) { cIdx, camp in
                            if cIdx > 0 {
                                XiaoyaHairlineDivider()
                            }
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(XiaoyaTextSanitizer.clean(camp.title))
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("\(camp.startDate) ~ \(camp.endDate)")
                                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                                if !camp.subtitle.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(camp.subtitle))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(muted)
                                }

                                ForEach(Array(camp.quests.enumerated()), id: \.element.id) { qIdx, q in
                                    if qIdx > 0 {
                                        XiaoyaHairlineDivider()
                                    }
                                    HStack(alignment: .center, spacing: 14) {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(alignment: .firstTextBaseline) {
                                                Text(XiaoyaTextSanitizer.clean(q.title))
                                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ink)
                                                Spacer()
                                                if !q.claimable && !q.claimed {
                                                    Text("\(q.currentValue) / \(q.targetValue)")
                                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                        .foregroundStyle(muted)
                                                }
                                            }
                                            Text(XiaoyaTextSanitizer.clean(q.description))
                                                .font(.system(size: 11))
                                                .foregroundStyle(muted)
                                            XiaoyaProgressTrack(
                                                value: Double(min(q.currentValue, q.targetValue)),
                                                total: Double(max(1, q.targetValue)),
                                                accent: brandAccent,
                                                height: 3.5
                                            )
                                        }
                                        if q.claimed {
                                            XiaoyaStatusBadge(text: "已领奖", symbol: "checkmark", tint: muted)
                                        } else if q.claimable {
                                            Button("领取奖励") {
                                                if let reward = store.claimQuestReward(questId: q.id),
                                                   let oid = reward.outfitId,
                                                   !oid.isEmpty,
                                                   store.snapshot.unlockedOutfits.contains(oid),
                                                   let outfit = store.snapshot.outfitCatalog.first(where: { $0.id == oid }) {
                                                    _ = store.buyOrEquipOutfit(outfit)
                                                    XiaoyaOSKernel.shared.dabing.applyLittleForestInteraction(bondDelta: 3, moodDelta: 10, outfitId: oid)
                                                }
                                            }
                                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
                }

                // Planted Trees Card
                VStack(alignment: .leading, spacing: 14) {
                    XiaoyaSectionHeader(
                        title: "小森林果树进度",
                        symbol: "tree",
                        trailingText: "共 \(s.trees.count) 棵"
                    )

                    VStack(spacing: 12) {
                        ForEach(Array(s.trees.enumerated()), id: \.element.id) { idx, tree in
                            if idx > 0 {
                                XiaoyaHairlineDivider()
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    XiaoyaFruitGlyph(speciesId: tree.speciesId, unlocked: true, tint: brandAccent, size: 17)
                                    Text(tree.species.name)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("Lv.\(tree.stage) · \(tree.stageName)")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundStyle(brandAccent)
                                }
                                XiaoyaProgressTrack(
                                    value: Double(min(tree.energy, 300)),
                                    total: 300.0,
                                    accent: brandAccent,
                                    height: 3.5
                                )
                                Text(
                                    tree.stage >= 6
                                        ? "已满级 · 能量 \(tree.energy) · 再攒 \(tree.remainingToNext) 结新果"
                                        : "能量 \(tree.energy)/300 · 再攒 \(tree.remainingToNext) \(tree.nextHint)"
                                )
                                .font(.system(size: 11))
                                .foregroundStyle(muted)
                            }
                        }
                    }
                }
                .frame(maxWidth: activeCampaigns.isEmpty ? .infinity : 360, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
            }
        }
    }

    private func ledgerCell(
        symbol: String,
        title: String,
        value: String,
        unit: String,
        caption: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3.5) {
                Text(value)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                Text(unit)
                    .font(.system(size: 11, weight: .regular, design: .rounded))
                    .foregroundStyle(muted)
            }
            Text(caption)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var orchardStatusStrip: some View {
        let s = store.snapshot
        if !s.activePests.isEmpty {
            let names = s.activePests.prefix(4).map(\.label).joined(separator: "、")
            HStack(spacing: 12) {
                Image(systemName: "ant")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .frame(width: 28, height: 28)
                    .background(XiaoyaPalette.statusCoral.opacity(0.09), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("发现 \(s.activePests.count) 只顽固错字虫（\(names)）")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("树能量暂时减速 50% 且暂停结熟果 · 去小芽语文默对即可捉虫并赢双倍奖励")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer(minLength: 8)
                if let onOpenChineseStudy {
                    Button {
                        onOpenChineseStudy()
                    } label: {
                        Label("去小芽语文捉虫", systemImage: "arrow.right")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                }
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 13, borderColor: XiaoyaPalette.statusCoral.opacity(0.28))
        } else if s.isThirsty {
            HStack(spacing: 12) {
                Image(systemName: "drop")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .frame(width: 28, height: 28)
                    .background(XiaoyaPalette.statusAmber.opacity(0.09), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("小森林有点渴（已连续 \(s.daysInactive) 天未完成达标学习）")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("认真完成 1 次达标默写、写字或专注，小森林就会立刻恢复生机")
                        .font(.system(size: 11.5))
                        .foregroundStyle(muted)
                }
                Spacer(minLength: 8)
                if let onOpenChineseStudy {
                    Button {
                        onOpenChineseStudy()
                    } label: {
                        Label("去浇水", systemImage: "arrow.right")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                }
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 13, borderColor: XiaoyaPalette.statusAmber.opacity(0.28))
        } else {
            // Unboxed serene editorial status line
            HStack(spacing: 8) {
                Circle()
                    .fill(brandAccent)
                    .frame(width: 6, height: 6)
                Text("果园水润健康 · 全速成长中")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                Text("·")
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                Text("无错字虫干扰，所有学习奖励 100% 到账")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(muted)
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Tab 2: 礼物与心愿

    private var giftsTabContent: some View {
        let s = store.snapshot
        let activeGifts = s.gifts.filter(\.isActive)
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "爸爸妈妈的现实心愿礼物墙",
                    symbol: "gift",
                    trailingText: "攒够条件可申请兑换，由爸妈在后台确认兑现",
                    tint: brandAccent
                )

                if activeGifts.isEmpty {
                    Text("爸爸妈妈还没有添加心愿礼物，可以在管理后台「今日成长」里添加。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(muted)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
                        spacing: 16
                    ) {
                        ForEach(activeGifts) { gift in
                            wishGiftRow(gift)
                        }
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 20)

            if !s.giftRedemptions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    XiaoyaSectionHeader(title: "心愿兑换记录", symbol: "tray.full")
                    VStack(spacing: 0) {
                        ForEach(Array(s.giftRedemptions.prefix(12).enumerated()), id: \.element.id) { idx, red in
                            if idx > 0 { XiaoyaHairlineDivider() }
                            HStack(spacing: 12) {
                                Image(systemName: XiaoyaCollectionSymbols.giftSymbol(for: red.costType))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(brandAccent)
                                    .frame(width: 26, height: 26)
                                    .background(brandAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(XiaoyaTextSanitizer.clean(red.giftTitle))
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                    if !red.parentNote.isEmpty {
                                        Text("爸妈留言：\(XiaoyaTextSanitizer.clean(red.parentNote))")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(muted)
                                    }
                                }
                                Spacer()
                                redemptionStatusPill(red.status)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
            }

            // Virtual Collections: Outfits & Rare Seeds separated by a hairline
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    XiaoyaSectionHeader(title: "虚拟装扮与稀有树苗收藏", symbol: "sparkles")
                    if let onOpenLittleForest {
                        Button("去小森林换装 / 种树", action: onOpenLittleForest)
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))
                    }
                }

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("大饼装扮（\(s.unlockedOutfits.count)/\(s.outfitCatalog.count)）")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(s.outfitCatalog) { o in
                                let unlocked = s.unlockedOutfits.contains(o.id)
                                HStack(spacing: 6) {
                                    Image(systemName: XiaoyaCollectionSymbols.outfitSymbol(for: o.id))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(unlocked ? brandAccent : XiaoyaPalette.tertiaryInk)
                                    Text(XiaoyaTextSanitizer.clean(o.name))
                                        .font(.system(size: 11.5, weight: unlocked ? .medium : .regular, design: .rounded))
                                        .foregroundStyle(unlocked ? ink : muted)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    unlocked ? brandAccent.opacity(0.07) : XiaoyaPalette.subtleSurface,
                                    in: Capsule()
                                )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    XiaoyaHairlineDivider(vertical: true, inset: 4)
                        .frame(minHeight: 72)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("稀有树苗背包（共 \(store.totalSeedCount) 棵）")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                        if s.seedInventory.isEmpty {
                            Text("完成节日奇遇任务即可赢取稀有树苗")
                                .font(.system(size: 11.5))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                .padding(.top, 4)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], alignment: .leading, spacing: 8) {
                                ForEach(Array(s.seedInventory.keys.sorted()), id: \.self) { spId in
                                    let sp = ForestTreeSpecies.resolve(spId)
                                    HStack(spacing: 6) {
                                        XiaoyaFruitGlyph(speciesId: sp.id, unlocked: true, tint: brandAccent, size: 15)
                                        Text("\(sp.name) ×\(s.seedInventory[spId] ?? 0)")
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(brandAccent.opacity(0.07), in: Capsule())
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
        }
    }

    private func wishGiftRow(_ gift: ForestGiftItem) -> some View {
        let cur = store.currentBalance(forCostType: gift.costType)
        let frac = min(1.0, Double(cur) / Double(max(1, gift.costAmount)))
        let canRedeem = store.canRedeemGift(gift)
        let costText = XiaoyaCollectionSymbols.cleanCostText(costType: gift.costType, amount: gift.costAmount)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: XiaoyaCollectionSymbols.giftSymbol(for: gift.costType))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(canRedeem ? brandAccent : muted)
                    .frame(width: 28, height: 28)
                    .background(
                        (canRedeem ? brandAccent : ink).opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(XiaoyaTextSanitizer.clean(gift.title))
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Text(costText)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(canRedeem ? brandAccent : muted)
                    if !gift.description.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(gift.description))
                            .font(.system(size: 11))
                            .foregroundStyle(muted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 7) {
                XiaoyaProgressTrack(value: frac, total: 1.0, accent: brandAccent, height: 3.5)
                HStack {
                    Text("\(cur) / \(gift.costAmount)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(canRedeem ? brandAccent : muted)
                    Spacer()
                    if gift.isSoldOut {
                        XiaoyaStatusBadge(text: "已达上限", symbol: "checkmark", tint: muted)
                    } else {
                        let isBusy = redeemingGiftId == gift.id
                        if canRedeem {
                            Button(isBusy ? "申请中…" : "申请兑换") {
                                pendingConfirmGift = gift
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                            .disabled(isBusy)
                        } else {
                            Text("还差 \(max(1, gift.costAmount - cur))")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func redemptionStatusPill(_ status: String) -> some View {
        switch status {
        case "fulfilled":
            return XiaoyaStatusBadge(text: "爸妈已兑现", symbol: "checkmark.circle", tint: brandAccent)
        case "rejected":
            return XiaoyaStatusBadge(text: "已退回", symbol: "arrow.uturn.backward", tint: muted)
        default:
            return XiaoyaStatusBadge(text: "待爸妈确认", symbol: "clock", tint: XiaoyaPalette.statusAmber)
        }
    }

    // MARK: - Tab 3: 规则说明

    private var rulesTabContent: some View {
        let r = store.snapshot.growthRules
        let minPct = Int(round(r.dictationMinAccuracy * 100))
        let excPct = Int(round(r.dictationExcellentAccuracy * 100))
        let goodScore = min(r.handwritingExcellentScore, max(r.handwritingMinScore, 18))
        let hwBullet: String = goodScore < r.handwritingExcellentScore
            ? "写字 25 分打卡：≥ \(r.handwritingMinScore) 分（且涂改 ≥ 2 分）拿 1 袋肥料；≥ \(goodScore) 分或比上次进步额外 +1 张礼券；≥ \(r.handwritingExcellentScore) 分直接拿 2 袋肥料 + 2 张礼券。"
            : "写字 25 分打卡：≥ \(r.handwritingMinScore) 分（且涂改 ≥ 2 分）拿 1 袋肥料；比上次进步额外 +1 张礼券；≥ \(r.handwritingExcellentScore) 分直接拿 2 袋肥料 + 2 张礼券。"

        let card3Bullets: [String] = {
            var items: [String] = []
            if r.enablePests {
                items.append("顽固错字毛毛虫：同一个词累计写错满 \(r.pestWrongThreshold) 次，主树上就会出现错字毛毛虫，新获得的树能量暂时减速 50% 并暂停结新果（绝不会删掉已经长大的树）。")
                items.append("捉虫奖励：错字虫会自动排在今日听写最前面，默写正确后毛毛虫立即消失、果园恢复全速，额外奖励 +2 袋肥料 + 2 张礼券 + 5 能量。")
            } else {
                items.append("错字毛毛虫保护：爸爸妈妈当前暂时关闭了错字毛毛虫减速功能。")
            }
            items.append(
                r.enableThirsty
                    ? "果园缺水提醒：连续 \(r.thirstyDaysThreshold) 天未完成任意 1 次达标学习，小森林会变干渴、大饼会打盹；认真完成 1 次达标学习即可立刻恢复生机。"
                    : "果园缺水提醒：爸爸妈妈当前暂时关闭了缺水提醒。"
            )
            return items
        }()

        return VStack(alignment: .leading, spacing: 14) {
            Text("以下规则与家庭后台最新配置实时同步，认真完成每一项学习都有清晰回报。")
                .font(.system(size: 12))
                .foregroundStyle(muted)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 20) {
                ruleSection(
                    symbol: "sparkles",
                    title: "一、怎么赚能量、肥料与礼券",
                    indicatorTint: brandAccent,
                    bullets: [
                        "字词默写：正确率 ≥ \(minPct)% 达标，获得基础能量 + 1 袋肥料 + 节日任务进度 +1 天；达到 \(excPct)% 获得 2 袋肥料 + 1 张礼券；全对满分直接获得 2 袋肥料 + 2 张礼券。",
                        hwBullet,
                        "专注时钟：每次专注攒能量与小星星，喂给小树长大，满级 Lv.6 后结出熟果。",
                        "成长肥料：在小森林点「撒肥料」，每袋直接给小树 +\(r.fertilizerEnergy) 能量（不受毛毛虫减速影响）。"
                    ]
                )

                XiaoyaHairlineDivider()

                ruleSection(
                    symbol: "shield",
                    title: "二、防敷衍门槛与翻盘机会",
                    indicatorTint: XiaoyaPalette.statusAmber,
                    bullets: [
                        "默写门槛：若本次默写正确率低于 \(minPct)%，暂不发放肥料与礼券，也不计入节日任务天数。",
                        "错词翻盘：先看笔顺复习错字，点「只重默错词」翻盘——正确率 ≥ 80% 即可拿回奖励；错词全对直接赢得 2 袋肥料 + 2 张礼券。",
                        "写字门槛：若总分低于 \(r.handwritingMinScore) 分，或「卷面涂改」仅 1 分，本次暂不发奖；当天认真慢写一页重新打卡达标后照常发奖。",
                        "心愿礼物：用礼券 / 熟果 / 小星星兑换时，提交会先锁定对应数量；若爸妈退回申请，系统自动原路退还。累计能量里程碑礼物不扣除能量。"
                    ]
                )

                XiaoyaHairlineDivider()

                ruleSection(
                    symbol: "leaf",
                    title: "三、错字毛毛虫与果园浇水规则",
                    indicatorTint: XiaoyaPalette.statusCoral,
                    bullets: card3Bullets
                )
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 22)
        }
    }

    private func ruleSection(symbol: String, title: String, indicatorTint: Color, bullets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(indicatorTint)
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
            }

            VStack(alignment: .leading, spacing: 7) {
                ForEach(bullets, id: \.self) { line in
                    HStack(alignment: .top, spacing: 9) {
                        Circle()
                            .fill(indicatorTint.opacity(0.45))
                            .frame(width: 4, height: 4)
                            .padding(.top, 6.5)
                        Text(line)
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(ink.opacity(0.84))
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.leading, 4)
        }
    }

    // MARK: - Tab 4: 足迹与勋章

    private var footprintsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Unified Weekly Rhythm Card (Left Streak Summary + Hairline + Right 7-Day Flower Calendar)
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.snapshot.streakDays > 0 ? "已连续坚持 \(store.snapshot.streakDays) 天" : "新的一周开始")
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                        Text(
                            store.weekActiveDays > 0
                                ? "每天安静学习一点点，小森林就会悄悄长大"
                                : "完成今天的第一轮学习，点亮你的第一朵小花"
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(muted)
                    }

                    HStack(spacing: 0) {
                        miniStat(value: "\(store.weekFocusMinutes)", unit: "分", label: "本周专注")
                        XiaoyaHairlineDivider(vertical: true, inset: 4)
                            .frame(height: 32)
                        miniStat(value: "\(store.weekActiveDays)/7", unit: "天", label: "本周点亮")
                        XiaoyaHairlineDivider(vertical: true, inset: 4)
                            .frame(height: 32)
                        miniStat(value: "\(store.snapshot.totalEnergy)", unit: "颗", label: "累计能量")
                    }
                }
                .frame(width: 310, alignment: .leading)
                .padding(.trailing, 20)

                XiaoyaHairlineDivider(vertical: true, inset: 6)
                    .frame(height: 112)

                VStack(alignment: .leading, spacing: 12) {
                    XiaoyaSectionHeader(
                        title: "本周小花贴纸本",
                        symbol: "calendar",
                        trailingText: "每次学习点亮今日小花"
                    )

                    let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
                    HStack(spacing: 6) {
                        ForEach(store.snapshot.weekDays) { day in
                            let isDone = day.rounds > 0
                            let isToday = day.id == todayIdx
                            let isPast = day.id < todayIdx
                            VStack(spacing: 6) {
                                Text(day.label)
                                    .font(.system(size: 11, weight: isToday ? .semibold : .regular, design: .rounded))
                                    .foregroundStyle(isToday ? brandAccent : muted)

                                flowerStickerIcon(isDone: isDone, isToday: isToday, isPast: isPast)
                                    .frame(width: 32, height: 32)

                                Text(isDone ? "\(day.focusMinutes)分" : (isToday ? "今日" : (isPast ? "休息" : "—")))
                                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                                    .foregroundStyle(isDone ? brandAccent : XiaoyaPalette.tertiaryInk)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                isToday ? brandAccent.opacity(0.055) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                    }
                }
                .padding(.leading, 22)
                .frame(maxWidth: .infinity)
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 20)

            let badges = buildMilestones()
            let litCount = badges.filter(\.unlocked).count
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "成长勋章墙",
                    symbol: "rosette",
                    trailingText: "已点亮 \(litCount) / \(badges.count) 枚"
                )

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 16),
                        GridItem(.flexible(), spacing: 16),
                        GridItem(.flexible(), spacing: 16),
                        GridItem(.flexible(), spacing: 16),
                    ],
                    spacing: 16
                ) {
                    ForEach(badges) { badge in
                        milestoneRow(badge)
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
        }
    }

    private func miniStat(value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                Text(unit)
                    .font(.system(size: 10.5))
                    .foregroundStyle(muted)
            }
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }

    private func flowerStickerIcon(isDone: Bool, isToday: Bool, isPast: Bool) -> some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = min(size.width, size.height) * 0.44
            if isDone {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                    with: .color(brandAccent.opacity(0.11))
                )
                for i in 0..<5 {
                    let a = Double(i) * 2 * .pi / 5 - .pi / 2
                    let px = c.x + CGFloat(cos(a)) * r * 0.36
                    let py = c.y + CGFloat(sin(a)) * r * 0.36
                    let pr = r * 0.21
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2)),
                        with: .color(brandAccent.opacity(0.86))
                    )
                }
                let cr = r * 0.19
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - cr, y: c.y - cr, width: cr * 2, height: cr * 2)),
                    with: .color(.white)
                )
            } else if isToday {
                let circle = Path(ellipseIn: CGRect(x: c.x - r * 0.84, y: c.y - r * 0.84, width: r * 1.68, height: r * 1.68))
                ctx.stroke(circle, with: .color(brandAccent.opacity(0.55)), style: StrokeStyle(lineWidth: 1.3))
                var stem = Path()
                stem.move(to: CGPoint(x: c.x, y: c.y + r * 0.36))
                stem.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.14))
                ctx.stroke(stem, with: .color(brandAccent), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.32, y: c.y - r * 0.28, width: r * 0.30, height: r * 0.18)), with: .color(brandAccent))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.02, y: c.y - r * 0.24, width: r * 0.30, height: r * 0.18)), with: .color(brandAccent))
            } else if isPast {
                var line = Path()
                line.move(to: CGPoint(x: c.x - r * 0.28, y: c.y))
                line.addLine(to: CGPoint(x: c.x + r * 0.28, y: c.y))
                ctx.stroke(line, with: .color(XiaoyaPalette.tertiaryInk), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            } else {
                let circle = Path(ellipseIn: CGRect(x: c.x - r * 0.78, y: c.y - r * 0.78, width: r * 1.56, height: r * 1.56))
                ctx.stroke(circle, with: .color(XiaoyaPalette.ink.opacity(0.12)), style: StrokeStyle(lineWidth: 1.1, dash: [2.5, 2.5]))
            }
        }
    }

    private struct ForestMilestone: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let desc: String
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
            ForestMilestone(id: "sprout", symbol: "leaf", title: "初露新芽", desc: "完成第 1 次安静专注", unlocked: s.totalSessions >= 1 || s.totalEnergy >= 1, cur: min(1, s.totalSessions), target: 1, unit: "次"),
            ForestMilestone(id: "streak3", symbol: "flame", title: "连学 3 天小达人", desc: "连续 3 天给小树浇能量", unlocked: s.streakDays >= 3, cur: min(3, s.streakDays), target: 3, unit: "天"),
            ForestMilestone(id: "fruit1", symbol: "sparkles", title: "第一颗熟果", desc: "亲手摘下树上的成熟果子", unlocked: picked >= 1, cur: min(1, picked), target: 1, unit: "颗"),
            ForestMilestone(id: "forest2", symbol: "tree", title: "小森林园丁", desc: "种出 2 种不同的果树", unlocked: species >= 2, cur: min(2, species), target: 2, unit: "种"),
            ForestMilestone(id: "study", symbol: "book", title: "字词小能手", desc: "完成英语跟读或语文听写", unlocked: s.hasStudyActivity, cur: s.hasStudyActivity ? 1 : 0, target: 1, unit: "次"),
            ForestMilestone(id: "sun7", symbol: "sun.max", title: "一周满花奖", desc: "单周点亮 7 朵成长小花", unlocked: activeDays >= 7, cur: min(7, activeDays), target: 7, unit: "天"),
            ForestMilestone(id: "basket10", symbol: "basket", title: "果篮满满", desc: "累计亲手采摘 10 颗果子", unlocked: picked >= 10, cur: min(10, picked), target: 10, unit: "颗"),
            ForestMilestone(id: "focus300", symbol: "bolt", title: "专注小达人", desc: "累计安静专注达到 300 分钟", unlocked: s.totalFocusMinutes >= 300, cur: min(300, s.totalFocusMinutes), target: 300, unit: "分"),
        ]
    }

    private func milestoneRow(_ ms: ForestMilestone) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: ms.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ms.unlocked ? brandAccent : XiaoyaPalette.tertiaryInk)
                    .frame(width: 28, height: 28)
                    .background(
                        ms.unlocked ? brandAccent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                        in: Circle()
                    )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(ms.title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ms.unlocked ? ink : muted)
                        .lineLimit(1)
                    Text(ms.desc)
                        .font(.system(size: 10.5))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }

            if ms.unlocked {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                    Text("已点亮")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                }
                .foregroundStyle(brandAccent)
            } else {
                HStack(spacing: 8) {
                    XiaoyaProgressTrack(
                        value: Double(ms.cur),
                        total: Double(max(1, ms.target)),
                        accent: brandAccent.opacity(0.65),
                        height: 3
                    )
                    Text("\(ms.cur)/\(ms.target)\(ms.unit)")
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
