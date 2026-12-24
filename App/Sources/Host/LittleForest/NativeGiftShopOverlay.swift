import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Standalone Kid-Friendly Gift Shop Window (礼物商城)

enum GiftShopTab: String, CaseIterable, Identifiable {
    case wishes
    case dabing
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wishes: return "心愿礼物"
        case .dabing: return "大饼装扮"
        case .history: return "我的兑换"
        }
    }

    var symbol: String {
        switch self {
        case .wishes: return "gift"
        case .dabing: return "tshirt"
        case .history: return "bag"
        }
    }
}

@MainActor
struct NativeGiftShopOverlay: View {
    @Binding var selectedTab: GiftShopTab
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: DabingCompanionService
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    var onOpenCardAlbum: (() -> Void)? = nil
    var onOpenLittleForest: (() -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pendingConfirmGift: ForestGiftItem? = nil
    @State private var pendingCardPurchase: ForestCardPurchase? = nil
    @State private var redeemingGiftId: String? = nil

    private var brandAccent: Color { accent }
    private var accentInk: Color { XiaoyaAccentContrast(brandAccent).onPaper }
    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.giftShop)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.giftShop)
    }

    private var sidebarItems: [XiaoyaWindowSidebarItem] {
        GiftShopTab.allCases.map { tab in
            let badge: Int = {
                switch tab {
                case .wishes: return store.redeemableGiftCount
                case .dabing, .history: return 0
                }
            }()
            return XiaoyaWindowSidebarItem(
                id: tab.rawValue,
                title: tab.title,
                symbol: tab.symbol,
                badgeCount: badge,
                badgeIsWarning: false
            )
        }
    }

    private var sortedVisibleGifts: [ForestGiftItem] {
        store.visibleGifts.sorted { lhs, rhs in
            let lReady = store.canRedeemGift(lhs)
            let rReady = store.canRedeemGift(rhs)
            if lReady != rReady { return lReady }
            if lhs.isSoldOut != rhs.isSoldOut { return !lhs.isSoldOut }
            let lRatio = Double(store.currentBalance(forCostType: lhs.costType)) / Double(max(1, lhs.costAmount))
            let rRatio = Double(store.currentBalance(forCostType: rhs.costType)) / Double(max(1, rhs.costAmount))
            if abs(lRatio - rRatio) > 0.001 { return lRatio > rRatio }
            return lhs.costAmount < rhs.costAmount
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.giftShop)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1180, defaultHeight: 760, minWidth: 860, minHeight: 580, allowsMinimize: false, usesSidebarByDefault: true)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.giftShop,
            title: "礼物商城",
            subtitle: store.redeemableGiftCount > 0 ? "\(store.redeemableGiftCount) 份礼物现在就能换" : "挑一份喜欢的心愿礼物",
            symbol: "gift",
            accent: brandAccent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: true,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: true,
            stagePadding: 22,
            toastMessage: store.toastMessage,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.giftShop],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.giftShop)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.giftShop)
            },
            onToggleSidebar: {
                windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.giftShop)
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.giftShop)
                }
            },
            onClose: onClose,
            sidebar: {
                XiaoyaWindowSidebar(
                    items: sidebarItems,
                    selectedId: selectedTab.rawValue,
                    accent: brandAccent,
                    onSelect: { nextId in
                        if let tab = GiftShopTab(rawValue: nextId) {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                selectedTab = tab
                            }
                        }
                    }
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        XiaoyaHairlineDivider()
                        if store.snapshot.learningCards != nil, let onOpenCardAlbum {
                            XiaoyaWindowSidebarFooterAction(
                                title: "我的卡册",
                                symbol: "rectangle.stack",
                                accent: brandAccent,
                                helpText: "查看守护兽卡进度"
                            ) {
                                onOpenCardAlbum()
                            }
                        }
                        if let onOpenLittleForest {
                            XiaoyaWindowSidebarFooterAction(
                                title: "去小森林",
                                symbol: "tree",
                                accent: brandAccent,
                                helpText: "去小森林看小树和大饼"
                            ) {
                                onOpenLittleForest()
                            }
                        }
                    }
                }
            },
            headerLeading: {
                if !isSidebarCollapsed {
                    Text(selectedTab.title)
                        .font(XiaoyaType.rounded(18, weight: .bold))
                        .foregroundStyle(ink)
                        .padding(.leading, 4)
                }
            },
            headerTrailing: {
                Button {
                    Task {
                        await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                        await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: muted, circular: true))
                .help("刷新商城")
                .accessibilityLabel("刷新礼物商城")
            },
            content: {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if selectedTab != .history {
                            walletBar
                        }
                        switch selectedTab {
                        case .wishes:
                            wishesShowcaseContent
                        case .dabing:
                            dabingShopContent
                        case .history:
                            redemptionHistoryContent
                        }
                    }
                    .padding(.bottom, 10)
                }
                .id(selectedTab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .task(id: selectedTab) {
            await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
        }
        .onChange(of: store.snapshot.cardOwnerKey) { _, _ in
            pendingConfirmGift = nil
            pendingCardPurchase = nil
        }
        .alert(
            "确定现在兑换吗？",
            isPresented: Binding(
                get: { pendingConfirmGift != nil },
                set: { if !$0 { pendingConfirmGift = nil } }
            ),
            presenting: pendingConfirmGift
        ) { gift in
            Button("再想想", role: .cancel) {
                pendingConfirmGift = nil
            }
            Button("马上兑换") {
                let chosen = gift
                pendingConfirmGift = nil
                redeemingGiftId = chosen.id
                Task { @MainActor in
                    _ = await XiaoyaOSKernel.shared.redeemWishGift(chosen)
                    redeemingGiftId = nil
                }
            }
        } message: { gift in
            let title = XiaoyaTextSanitizer.clean(gift.title)
            let cost = XiaoyaCollectionSymbols.cleanCostText(costType: gift.costType, amount: gift.costAmount)
            if gift.costType == "energy" {
                Text("「\(title)」\n达到 \(gift.costAmount) 成长能量就能领，不扣能量。")
            } else {
                let current = store.currentBalance(forCostType: gift.costType)
                let remain = max(0, current - gift.costAmount)
                Text("「\(title)」\n需要 \(cost)，换完还剩 \(remain)。")
            }
        }
        .alert(
            "用守护兽卡兑换装扮？",
            isPresented: Binding(
                get: { pendingCardPurchase != nil },
                set: { if !$0 { pendingCardPurchase = nil } }
            ),
            presenting: pendingCardPurchase
        ) { purchase in
            Button("再想想", role: .cancel) {
                pendingCardPurchase = nil
            }
            Button("马上兑换") {
                let chosen = purchase
                pendingCardPurchase = nil
                Task { @MainActor in
                    let ok = await XiaoyaOSKernel.shared.redeemForestAsset(chosen)
                    guard ok else { return }
                    switch chosen.product {
                    case .outfit(let outfit):
                        dabingPet.applyLittleForestInteraction(bondDelta: 3, moodDelta: 12, outfitId: outfit.id)
                        store.activeGiftCelebration = GiftCelebrationEvent(
                            title: chosen.title,
                            costLabel: "已使用 \(chosen.amount) 张守护兽卡",
                            subtitle: "新装扮已经穿在大饼身上啦！",
                            kind: .outfit(outfitId: outfit.id)
                        )
                    case .scarf(let scarf):
                        dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 10, scarfId: scarf.id)
                        store.activeGiftCelebration = GiftCelebrationEvent(
                            title: chosen.title,
                            costLabel: "已使用 \(chosen.amount) 张守护兽卡",
                            subtitle: "新围巾已经给大饼系上啦！",
                            kind: .scarf(scarfId: scarf.id)
                        )
                    }
                }
            }
        } message: { purchase in
            let remain = max(0, (store.snapshot.learningCards?.wallet.available ?? 0) - purchase.amount)
            Text("「\(purchase.title)」\n需要 \(purchase.amount) 张守护兽卡，换完还剩 \(remain) 张。")
        }
        .tint(brandAccent)
    }

    // MARK: - Top Wallet Bar (Oversized Scannable Kid Counters)

    private var walletBar: some View {
        let s = store.snapshot
        let showCards = s.learningCards != nil
        let showLegacy = !s.cardsOnly

        return HStack(spacing: 0) {
            if showCards, let album = s.learningCards {
                walletCounter(
                    symbol: "rectangle.stack",
                    label: "守护兽卡",
                    value: "\(album.wallet.available)",
                    unit: "张",
                    highlighted: true
                )
            }

            if showLegacy {
                if showCards {
                    XiaoyaHairlineDivider(vertical: true, inset: 8)
                        .frame(height: 44)
                }
                walletCounter(
                    symbol: "ticket",
                    label: "礼券",
                    value: "\(s.outfitTickets)",
                    unit: "张",
                    highlighted: !showCards
                )
                XiaoyaHairlineDivider(vertical: true, inset: 8)
                    .frame(height: 44)
                walletCounter(
                    symbol: "star",
                    label: "小星星",
                    value: "\(s.starBalance)",
                    unit: "颗",
                    highlighted: false
                )
                XiaoyaHairlineDivider(vertical: true, inset: 8)
                    .frame(height: 44)
                walletCounter(
                    symbol: "basket",
                    label: "熟果",
                    value: "\(store.totalAvailableFruits)",
                    unit: "颗",
                    highlighted: false
                )
                XiaoyaHairlineDivider(vertical: true, inset: 8)
                    .frame(height: 44)
                walletCounter(
                    symbol: "bolt",
                    label: "能量",
                    value: "\(s.totalEnergy)",
                    unit: "",
                    highlighted: false
                )
            }
        }
        .frame(maxWidth: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 16)
    }

    private func walletCounter(
        symbol: String,
        label: String,
        value: String,
        unit: String,
        highlighted: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(highlighted ? accentInk : muted)
                .frame(width: 30, height: 30)
                .background(
                    highlighted ? brandAccent.opacity(0.11) : XiaoyaPalette.subtleSurface,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(XiaoyaType.rounded(22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(highlighted ? accentInk : ink)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
    }

    // MARK: - Tab 1: 心愿礼物橱窗

    private var wishesShowcaseContent: some View {
        let gifts = sortedVisibleGifts
        let firstReadyId = gifts.first(where: { store.canRedeemGift($0) })?.id

        return Group {
            if gifts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "gift")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(muted)
                    Text("商城还没有上架心愿礼物")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("让爸妈在家庭后台添加喜欢的礼物吧")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 16),
                        GridItem(.flexible(), spacing: 16),
                    ],
                    spacing: 16
                ) {
                    ForEach(gifts) { gift in
                        wishGiftCard(gift, isFeaturedPrimary: gift.id == firstReadyId)
                    }
                }
            }
        }
    }

    private func wishGiftCard(_ gift: ForestGiftItem, isFeaturedPrimary: Bool) -> some View {
        let title = XiaoyaTextSanitizer.clean(gift.title)
        let desc = XiaoyaTextSanitizer.clean(gift.description)
        let current = store.currentBalance(forCostType: gift.costType)
        let canRedeem = store.canRedeemGift(gift)
        let costLabel = shortCostText(costType: gift.costType, amount: gift.costAmount)
        let isBusy = redeemingGiftId != nil || store.cardPurchaseInFlight

        return VStack(alignment: .leading, spacing: 14) {
            // Top row: Icon + Status badge
            HStack(alignment: .center, spacing: 10) {
                XiaoyaGiftGlyph(costType: gift.costType)
                    .foregroundStyle(canRedeem ? accentInk : muted)
                    .frame(width: 30, height: 30)
                    .background(
                        canRedeem ? brandAccent.opacity(0.11) : XiaoyaPalette.subtleSurface,
                        in: Circle()
                    )

                Spacer()

                if gift.isSoldOut {
                    XiaoyaStatusBadge(text: "已换满", symbol: "checkmark", tint: muted)
                } else if canRedeem {
                    XiaoyaStatusBadge(text: "可兑换", symbol: "sparkles", tint: accentInk)
                } else {
                    let missing = max(1, gift.costAmount - current)
                    Text("还差 \(missing)\(shortUnit(for: gift.costType))")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(muted)
                }
            }

            // Title & optional concise description
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(XiaoyaType.rounded(19, weight: .bold))
                    .foregroundStyle(ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if !desc.isEmpty {
                    Text(desc)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 4)

            // Progress bar when saving up
            if !canRedeem && !gift.isSoldOut {
                XiaoyaProgressTrack(
                    value: Double(min(current, gift.costAmount)),
                    total: Double(max(1, gift.costAmount)),
                    accent: brandAccent.opacity(0.75),
                    height: 5
                )
            }

            // Bottom row: Price + Redeem button
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(costLabel)
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(canRedeem ? accentInk : ink)
                    if gift.stockLimit > 0 {
                        Text("已换 \(gift.redeemedCount)/\(gift.stockLimit) 次")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    } else if gift.costType == "energy" {
                        Text("达标即领 · 不扣能量")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }

                Spacer(minLength: 8)

                if gift.isSoldOut {
                    EmptyView()
                } else if canRedeem {
                    if isBusy {
                        Text(redeemingGiftId == gift.id ? "兑换中…" : "请稍候")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                            .foregroundStyle(muted)
                    } else if isFeaturedPrimary {
                        Button("立即兑换") {
                            pendingConfirmGift = gift
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent))
                        .fixedSize()
                    } else {
                        Button("立即兑换") {
                            pendingConfirmGift = gift
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true))
                        .fixedSize()
                    }
                } else {
                    Text("\(min(current, gift.costAmount))/\(gift.costAmount)")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 162, alignment: .topLeading)
        .xiaoyaPaperCard(
            cornerRadius: 20,
            padding: 18,
            borderColor: canRedeem ? brandAccent.opacity(0.32) : nil
        )
    }

    // MARK: - Tab 2: 大饼装扮与围巾

    private var dabingShopContent: some View {
        let s = store.snapshot
        let useCards = s.cardsOnly
        let cardBalance = s.learningCards?.wallet.available ?? 0

        return VStack(alignment: .leading, spacing: 18) {
            // Section 1: Outfits
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "大饼套装",
                    symbol: "tshirt",
                    trailingText: "已拥有 \(s.unlockedOutfits.count)/\(s.outfitCatalog.count)"
                )

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 14),
                        GridItem(.flexible(), spacing: 14),
                    ],
                    spacing: 14
                ) {
                    ForEach(s.outfitCatalog) { outfit in
                        outfitCard(outfit, useCards: useCards, cardBalance: cardBalance)
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 18)

            // Section 2: Scarves
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "大饼彩色围巾",
                    symbol: "paintpalette",
                    trailingText: "已拥有 \(s.unlockedScarves.count)/\(ForestScarfOption.all.count)"
                )

                LazyVGrid(
                    columns: [
                        GridItem(.adaptive(minimum: 220), spacing: 12),
                    ],
                    spacing: 12
                ) {
                    ForEach(ForestScarfOption.all) { scarf in
                        scarfCard(scarf, useCards: useCards, cardBalance: cardBalance)
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
        }
    }

    private func outfitCard(_ outfit: ForestOutfitOption, useCards: Bool, cardBalance: Int) -> some View {
        let s = store.snapshot
        let isEquipped = s.equippedOutfit == outfit.id
        let isUnlocked = s.unlockedOutfits.contains(outfit.id)
        let cardPrice = s.learningCards?.price(for: outfit.id)
        let requiredCost = useCards ? (cardPrice ?? Int.max) : outfit.ticketCost
        let balance = useCards ? cardBalance : s.outfitTickets
        let canAfford = isUnlocked || balance >= requiredCost
        let costText = useCards ? (cardPrice.map { "\($0) 张卡" } ?? "暂未定价") : "\(outfit.ticketCost) 张礼券"

        return HStack(spacing: 14) {
            XiaoyaOutfitGlyph(outfitId: outfit.id)
                .foregroundStyle(isEquipped ? accentInk : (isUnlocked ? ink : muted))
                .frame(width: 30, height: 30)
                .background(
                    isEquipped ? brandAccent.opacity(0.11) : XiaoyaPalette.subtleSurface,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(XiaoyaTextSanitizer.clean(outfit.name))
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text(isUnlocked ? "已解锁 · 随时换穿" : costText)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .foregroundStyle(isUnlocked ? muted : (canAfford ? accentInk : muted))
            }

            Spacer(minLength: 8)

            if isEquipped {
                Button("卸下") {
                    dabingPet.selectOutfit("none")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                .fixedSize()
            } else if isUnlocked {
                Button("换上") {
                    let res = store.buyOrEquipOutfit(outfit)
                    if res.equipped {
                        dabingPet.applyLittleForestInteraction(bondDelta: 1, moodDelta: 8, outfitId: outfit.id)
                        Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                .fixedSize()
            } else if store.cardPurchaseInFlight {
                Text("请稍候")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(muted)
            } else if canAfford {
                Button("兑换") {
                    if useCards, let price = cardPrice {
                        pendingCardPurchase = ForestCardPurchase(product: .outfit(outfit), amount: price)
                    } else {
                        let res = store.buyOrEquipOutfit(outfit)
                        if res.equipped {
                            dabingPet.applyLittleForestInteraction(bondDelta: 3, moodDelta: 12, outfitId: outfit.id)
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                            if res.unlockedNow {
                                store.activeGiftCelebration = GiftCelebrationEvent(
                                    title: XiaoyaTextSanitizer.clean(outfit.name),
                                    costLabel: "已使用 \(outfit.ticketCost) 张礼券",
                                    subtitle: "新装扮已经穿在大饼身上啦！",
                                    kind: .outfit(outfitId: outfit.id)
                                )
                            }
                        }
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))
                .fixedSize()
            } else {
                let missing = max(1, requiredCost - balance)
                Text("差 \(missing)")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
        .padding(14)
        .background(
            isEquipped ? brandAccent.opacity(0.05) : XiaoyaPalette.subtleSurface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isEquipped ? brandAccent.opacity(0.28) : XiaoyaPalette.hairline, lineWidth: 1)
        )
    }

    private func scarfCard(_ scarf: ForestScarfOption, useCards: Bool, cardBalance: Int) -> some View {
        let s = store.snapshot
        let isEquipped = s.equippedScarf == scarf.id
        let isUnlocked = s.unlockedScarves.contains(scarf.id) || scarf.speciesId == nil
        let cardPrice = s.learningCards?.price(for: "scarf")
        let fruitCount = scarf.speciesId.map { s.basket[$0]?.availableCount ?? 0 } ?? 1
        let canAfford: Bool = {
            if isUnlocked { return true }
            if useCards { return cardPrice.map { cardBalance >= $0 } ?? false }
            return fruitCount >= 1
        }()
        let costLabel: String = {
            if isUnlocked { return "已拥有" }
            if useCards { return cardPrice.map { "\($0) 张卡" } ?? "暂未定价" }
            if let spId = scarf.speciesId {
                return "1 颗\(ForestTreeSpecies.resolve(spId).fruitName)"
            }
            return "免费"
        }()

        return HStack(spacing: 12) {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [scarf.lightColor, scarf.mainColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 26, height: 26)
                .overlay(Circle().stroke(Color.white.opacity(0.75), lineWidth: 1.5))

            VStack(alignment: .leading, spacing: 2) {
                Text(scarf.name)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text(costLabel)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(isUnlocked ? muted : (canAfford ? accentInk : muted))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isEquipped {
                Image(systemName: "checkmark")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(accentInk)
            } else if isUnlocked {
                Button("换上") {
                    let res = store.selectOrDyeScarf(scarf)
                    if res.equipped {
                        dabingPet.applyLittleForestInteraction(bondDelta: 1, moodDelta: 6, scarfId: scarf.id)
                        Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                .fixedSize()
            } else if canAfford && !store.cardPurchaseInFlight {
                Button("兑换") {
                    if useCards, let price = cardPrice {
                        pendingCardPurchase = ForestCardPurchase(product: .scarf(scarf), amount: price)
                    } else {
                        let res = store.selectOrDyeScarf(scarf)
                        if res.equipped {
                            dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 10, scarfId: scarf.id)
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                            if res.unlockedNow {
                                store.activeGiftCelebration = GiftCelebrationEvent(
                                    title: "\(scarf.name)围巾",
                                    costLabel: "已使用 \(costLabel)",
                                    subtitle: "新围巾已经给大饼系上啦！",
                                    kind: .scarf(scarfId: scarf.id)
                                )
                            }
                        }
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))
                .fixedSize()
            } else {
                Image(systemName: "lock")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(
            isEquipped ? brandAccent.opacity(0.05) : XiaoyaPalette.subtleSurface,
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(isEquipped ? brandAccent.opacity(0.28) : XiaoyaPalette.hairline, lineWidth: 1)
        )
    }

    // MARK: - Tab 3: 我的兑换记录

    private var redemptionHistoryContent: some View {
        let records = store.snapshot.giftRedemptions

        return Group {
            if records.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "bag")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(muted)
                    Text("还没有兑换过礼物")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(ink)
                    Text("攒够卡片、星星或熟果，就可以挑喜欢的礼物啦")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(records.prefix(30).enumerated()), id: \.element.id) { idx, red in
                        if idx > 0 { XiaoyaHairlineDivider() }
                        HStack(spacing: 14) {
                            XiaoyaGiftGlyph(costType: red.costType)
                                .foregroundStyle(red.status == "fulfilled" ? accentInk : muted)
                                .frame(width: 28, height: 28)
                                .background(
                                    red.status == "fulfilled" ? brandAccent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                                    in: Circle()
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(XiaoyaTextSanitizer.clean(red.giftTitle))
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                                    .foregroundStyle(ink)
                                HStack(spacing: 8) {
                                    Text(shortCostText(costType: red.costType, amount: red.costAmount))
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                        .foregroundStyle(muted)
                                    if red.requestedAt > 0 {
                                        let time = Date(timeIntervalSince1970: TimeInterval(red.requestedAt))
                                        Text("·")
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                        Text(time, format: .dateTime.month(.defaultDigits).day().hour().minute())
                                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                            .monospacedDigit()
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    }
                                }
                                if !red.parentNote.isEmpty {
                                    Text("爸妈留言：\(XiaoyaTextSanitizer.clean(red.parentNote))")
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                        .foregroundStyle(muted)
                                }
                            }

                            Spacer(minLength: 8)

                            statusBadge(red.status)
                        }
                        .padding(.vertical, 12)
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
            }
        }
    }

    private func statusBadge(_ status: String) -> some View {
        switch status {
        case "fulfilled":
            return XiaoyaStatusBadge(text: "已兑换", symbol: "checkmark.circle", tint: accentInk)
        case "rejected":
            return XiaoyaStatusBadge(text: "已退回", symbol: "arrow.uturn.backward", tint: muted)
        default:
            return XiaoyaStatusBadge(text: "待确认", symbol: "clock", tint: XiaoyaPalette.statusAmber)
        }
    }

    private func shortCostText(costType: String, amount: Int) -> String {
        switch costType {
        case "cards": return "\(amount) 张卡"
        case "tickets": return "\(amount) 张礼券"
        case "stars": return "\(amount) 颗星星"
        case "fruits": return "\(amount) 颗熟果"
        case "energy": return "\(amount) 能量"
        default: return XiaoyaCollectionSymbols.cleanCostText(costType: costType, amount: amount)
        }
    }

    private func shortUnit(for costType: String) -> String {
        switch costType {
        case "cards", "tickets": return "张"
        case "stars", "fruits": return "颗"
        default: return ""
        }
    }
}
