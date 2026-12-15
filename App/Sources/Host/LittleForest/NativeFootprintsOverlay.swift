import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Editorial Luminous Growth Dashboard & Footprints Overlay (成长看板)

enum GrowthDashboardTab: String, CaseIterable, Identifiable {
    case overview
    case cards
    case gifts
    case rules
    case footprints

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "资产与进度"
        case .cards: return "我的卡册"
        case .gifts: return "礼物与心愿"
        case .rules: return "规则说明"
        case .footprints: return "足迹与勋章"
        }
    }

    var compactTitle: String {
        switch self {
        case .overview: return "总览"
        case .cards: return "卡册"
        case .gifts: return "礼物"
        case .rules: return "规则"
        case .footprints: return "足迹"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .cards: return "rectangle.stack"
        case .gifts: return "gift"
        case .rules: return "doc.text"
        case .footprints: return "rosette"
        }
    }
}

@MainActor
struct NativeFootprintsOverlay: View {
    @Binding var selectedTab: GrowthDashboardTab
    @ObservedObject var store: LittleForestStore
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    var onOpenLittleForest: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedCardID: String?
    @State private var expandedTopic: String?
    @State private var describedGiftID: String?
    @State private var pendingConfirmGift: ForestGiftItem? = nil
    @State private var redeemingGiftId: String? = nil

    private var brandAccent: Color { accent }
    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.footprints)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.footprints)
    }

    private var sidebarItems: [XiaoyaWindowSidebarItem] {
        GrowthDashboardTab.allCases.filter { $0 != .cards || store.snapshot.learningCards != nil }.map { tab in
            let badge: Int = {
                switch tab {
                case .overview: return store.dashboardBadgeCount
                case .gifts: return store.pendingGiftCount
                case .rules, .cards, .footprints: return 0
                }
            }()
            return XiaoyaWindowSidebarItem(
                id: tab.rawValue,
                title: tab.title,
                symbol: tab.symbol,
                badgeCount: badge,
                badgeIsWarning: badge > 0 && tab != .gifts
            )
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.footprints)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1180, defaultHeight: 740, minWidth: 840, minHeight: 560, allowsMinimize: false, usesSidebarByDefault: true)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.footprints,
            title: "成长看板",
            subtitle: store.snapshot.streakDays > 0 ? "连续坚持 \(store.snapshot.streakDays) 天" : selectedTab.title,
            symbol: "chart.bar.doc.horizontal",
            accent: brandAccent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: true,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: true,
            stagePadding: 22,
            toastMessage: store.toastMessage,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.footprints],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.footprints)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.footprints)
            },
            onToggleSidebar: {
                windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.footprints)
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.footprints)
                }
            },
            onClose: onClose,
            sidebar: {
                XiaoyaWindowSidebar(
                    sectionLabel: "成长空间",
                    items: sidebarItems,
                    selectedId: selectedTab.rawValue,
                    accent: brandAccent,
                    onSelect: { nextId in
                        if let tab = GrowthDashboardTab(rawValue: nextId) {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                selectedTab = tab
                            }
                        }
                    }
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        XiaoyaHairlineDivider()
                        if store.snapshot.streakDays > 0 {
                            Label("连续坚持 \(store.snapshot.streakDays) 天", systemImage: "flame")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(brandAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        if let onOpenLittleForest {
                            Button(action: onOpenLittleForest) {
                                Label("去小森林", systemImage: "tree")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))
                        }
                    }
                }
            },
            headerLeading: {
                if !isSidebarCollapsed {
                    Text(selectedTab.title)
                        .font(XiaoyaType.rounded(17.5, weight: .bold))
                        .foregroundStyle(ink)
                        .padding(.leading, 4)
                }
            },
            headerTrailing: {
                EmptyView()
            },
            content: {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            switch selectedTab {
                            case .overview:
                                overviewTabContent
                            case .cards:
                                if let album = store.snapshot.learningCards {
                                    ForestCardAlbum(
                                        album: album, accent: brandAccent, isOffline: store.cardSyncUnavailable,
                                        selection: $selectedCardID,
                                        showGifts: { selectedTab = .gifts },
                                        refresh: { await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform() }
                                    )
                                }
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
                    .id(selectedTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: expandedTopic) { _, title in
                        guard let title else { return }
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                            proxy.scrollTo(title)
                        }
                    }
                }
            }
        )
        .onChange(of: selectedTab) { _, _ in
            expandedTopic = nil
            describedGiftID = nil
        }
        .task(id: selectedTab) {
            await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
        }
        .onChange(of: store.snapshot.cardOwnerKey) { _, owner in
            pendingConfirmGift = nil
            selectedCardID = nil
            if owner == nil && selectedTab == .cards { selectedTab = .overview }
        }
        .alert(
            pendingConfirmGift?.isRepeatRequest == true ? "再申请一份？" : "向爸妈申请礼物？",
            isPresented: Binding(
                get: { pendingConfirmGift != nil },
                set: { if !$0 { pendingConfirmGift = nil } }
            ),
            presenting: pendingConfirmGift
        ) { gift in
            Button("取消", role: .cancel) {
                pendingConfirmGift = nil
            }
            Button(gift.isRepeatRequest ? "确认再申请" : "确认申请") {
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
            if gift.costType == "cards" {
                let remaining = max(0, store.currentBalance(forCostType: "cards") - gift.costAmount)
                if gift.isRepeatRequest {
                    Text("「\(title)」已有 \(gift.pendingCount) 份等爸妈确认。\n再锁定 \(gift.costAmount) 张，还能用 \(remaining) 张。")
                } else {
                    Text("「\(title)」\n先锁定 \(gift.costAmount) 张，还能用 \(remaining) 张。\n爸妈退回，卡就还给你。")
                }
            } else if gift.costType == "energy" {
                Text("「\(title)」\n达到 \(gift.costAmount) 能量就能申请，不扣能量。")
            } else {
                Text("「\(title)」\n先锁定 \(cost)。爸妈退回，就还给你。")
            }
        }
        .tint(brandAccent)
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
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(brandAccent)
                        Text("累计成长能量")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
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
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(ink)
                            Spacer()
                            Text("已种 \(s.trees.count)/\(LittleForestStore.maxTrees) 棵")
                                .font(.system(size: 14, weight: .regular, design: .monospaced))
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
                        if let album = s.learningCards {
                            Button { selectedTab = .cards } label: {
                                ledgerCell(
                                    symbol: "rectangle.stack", title: "我的卡册", value: "\(album.wallet.available)",
                                    unit: "张可用", caption: "已点亮 \(album.catalog.filter(\.isLit).count) 种 · 查看进度"
                                )
                            }
                            .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: brandAccent))
                        } else {
                            ledgerCell(symbol: "ticket", title: "装扮与心愿礼券", value: "\(s.outfitTickets)",
                                       unit: "张", caption: "可换大饼装扮或心愿")
                        }
                    }
                    .padding(.bottom, 14)

                    XiaoyaHairlineDivider(inset: 16)

                    HStack(spacing: 0) {
                        ledgerCell(
                            symbol: "star",
                            title: "专注小星星",
                            value: "\(s.starBalance)",
                            unit: "颗",
                            caption: s.cardsOnly ? "每颗给树加 \(LittleForestStore.energyPerStar) 能量" : "喂树 +\(LittleForestStore.energyPerStar) 能量 · 可兑礼物"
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
                                .font(.system(size: 14, weight: hasStock ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(hasStock ? ink : muted)
                                .lineLimit(1)

                            Text("余\(avail) · 摘\(picked)")
                                .font(.system(size: 13.5, weight: .regular, design: .monospaced))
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
                                        .font(.system(size: 13.5, weight: .regular, design: .monospaced))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                                if !camp.subtitle.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(camp.subtitle))
                                        .font(.system(size: 14))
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
                                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ink)
                                                Spacer()
                                                if !q.claimable && !q.claimed {
                                                    Text("\(q.currentValue) / \(q.targetValue)")
                                                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                                                        .foregroundStyle(muted)
                                                }
                                            }
                                            Text(XiaoyaTextSanitizer.clean(q.description))
                                                .font(.system(size: 14))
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
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("Lv.\(tree.stage) · \(tree.stageName)")
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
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
                                .font(.system(size: 14))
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
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                Text(title)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3.5) {
                Text(value)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                Text(unit)
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(muted)
            }
            Text(caption)
                .font(.system(size: 13.5, weight: .regular))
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
                        .font(.system(size: 14))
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
                        .font(.system(size: 14))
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
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                Text("·")
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                Text("无错字虫干扰，所有学习奖励 100% 到账")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(muted)
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Tab 2: 礼物与心愿

    private var giftsTabContent: some View {
        let s = store.snapshot
        let activeGifts = s.gifts.filter { $0.isActive && ($0.costType == "cards") == s.cardsOnly }
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "心愿单",
                    symbol: "gift",
                    trailingText: s.cardsOnly
                        ? "\(store.cardSyncUnavailable ? "上次可用" : "可用") \(s.learningCards?.wallet.available ?? 0) 张卡"
                        : "挑好礼物，等爸妈确认",
                    tint: brandAccent
                )

                if activeGifts.isEmpty {
                    Text("和爸妈一起选一份礼物吧。")
                        .font(.system(size: 15))
                        .foregroundStyle(muted)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(activeGifts) { gift in
                            if gift.id != activeGifts.first?.id { XiaoyaHairlineDivider() }
                            wishGiftRow(gift)
                        }
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 20)

            if !s.giftRedemptions.isEmpty {
                let pending = store.pendingGiftCount
                topic(symbol: "tray.full", title: "申请记录",
                      answer: pending > 0 ? "\(pending) 份等爸妈确认" : "看看换过的礼物") {
                    VStack(spacing: 0) {
                        ForEach(Array(s.giftRedemptions.prefix(12).enumerated()), id: \.element.id) { idx, red in
                            if idx > 0 { XiaoyaHairlineDivider() }
                            HStack(spacing: 12) {
                                XiaoyaGiftGlyph(costType: red.costType).foregroundStyle(muted)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(XiaoyaTextSanitizer.clean(red.giftTitle))
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                    if red.costType == "cards" {
                                        Text("\(red.costAmount) 张卡 · \(red.status == "pending" ? "已锁定" : red.status == "fulfilled" ? "已使用" : "已退回")")
                                            .font(XiaoyaType.rounded(XiaoyaType.subhead)).foregroundStyle(muted)
                                    }
                                    if !red.parentNote.isEmpty {
                                        Text("爸妈留言  \(XiaoyaTextSanitizer.clean(red.parentNote))")
                                            .font(XiaoyaType.rounded(XiaoyaType.body))
                                            .lineSpacing(4)
                                            .foregroundStyle(muted)
                                    }
                                }
                                Spacer()
                                if red.requestedAt > 0 {
                                    let time = Date(timeIntervalSince1970: TimeInterval(red.requestedAt))
                                    Text(time, format: .dateTime.month(.defaultDigits).day().hour().minute().second())
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                        .monospacedDigit()
                                        .foregroundStyle(muted)
                                        .fixedSize()
                                        .accessibilityLabel("申请时间 \(time.formatted(date: .numeric, time: .standard))")
                                }
                                redemptionStatusPill(red.status)
                            }
                            .padding(.vertical, 10)
                        }
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 20, padding: 16)
            }

            topic(symbol: "sparkles", title: "我的收藏",
                  answer: "\(s.unlockedOutfits.count) 件装扮  ·  \(store.totalSeedCount) 棵树苗") {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("大饼装扮（\(s.unlockedOutfits.count)/\(s.outfitCatalog.count)）")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(ink)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                            ForEach(s.outfitCatalog) { outfit in
                                let unlocked = s.unlockedOutfits.contains(outfit.id)
                                HStack(spacing: 6) {
                                    XiaoyaOutfitGlyph(outfitId: outfit.id)
                                        .foregroundStyle(unlocked ? brandAccent : muted)
                                    Text(XiaoyaTextSanitizer.clean(outfit.name))
                                        .font(XiaoyaType.rounded(XiaoyaType.body))
                                        .foregroundStyle(unlocked ? ink : muted)
                                    if unlocked {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(brandAccent)
                                            .accessibilityLabel("已拥有")
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    XiaoyaHairlineDivider(vertical: true, inset: 4)
                        .frame(minHeight: 72)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("稀有树苗（共 \(store.totalSeedCount) 棵）")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(ink)
                        if s.seedInventory.isEmpty {
                            Text("完成节日奇遇任务，就能获得稀有树苗。")
                                .font(XiaoyaType.rounded(XiaoyaType.body))
                                .foregroundStyle(muted)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 10)], alignment: .leading, spacing: 12) {
                                ForEach(s.seedInventory.keys.sorted(), id: \.self) { spId in
                                    let sp = ForestTreeSpecies.resolve(spId)
                                    HStack(spacing: 6) {
                                        XiaoyaFruitGlyph(speciesId: sp.id, unlocked: true, tint: brandAccent, size: 20)
                                        Text("\(sp.name) ×\(s.seedInventory[spId] ?? 0)")
                                            .font(XiaoyaType.rounded(XiaoyaType.body))
                                            .foregroundStyle(ink)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 16)
        }
    }

    private func wishGiftRow(_ gift: ForestGiftItem) -> some View {
        let current = store.currentBalance(forCostType: gift.costType)
        let canRedeem = store.canRedeemGift(gift)
        let isCardGift = gift.costType == "cards"
        let cost = XiaoyaCollectionSymbols.cleanCostText(costType: gift.costType, amount: gift.costAmount)

        return HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                let title = XiaoyaTextSanitizer.clean(gift.title)
                let description = XiaoyaTextSanitizer.clean(gift.description)
                HStack(spacing: 6) {
                    Text(title)
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .lineSpacing(4)
                        .foregroundStyle(ink)
                    if !description.isEmpty {
                        Button {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                describedGiftID = describedGiftID == gift.id ? nil : gift.id
                            }
                        } label: {
                            Image(systemName: "info.circle").font(.system(size: 15, weight: .medium))
                        }
                        .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: true))
                        .accessibilityLabel("「\(title)」的说明")
                        .accessibilityValue(describedGiftID == gift.id ? "已展开" : "已收起")
                    }
                }
                if gift.isRepeatRequest {
                    Text("已有 \(gift.pendingCount) 份等爸妈确认")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                }
                if describedGiftID == gift.id && !description.isEmpty {
                    Text(description)
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .lineSpacing(4)
                        .foregroundStyle(muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) {
                XiaoyaGiftGlyph(costType: gift.costType)
                Text(isCardGift ? "\(gift.costAmount) 张卡" : cost)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(ink)
            .frame(width: isCardGift ? 106 : 182, alignment: .leading)

            Group {
                if gift.isSoldOut {
                    XiaoyaStatusBadge(text: "已达上限", symbol: "checkmark", tint: muted)
                } else if canRedeem {
                    if redeemingGiftId != nil || store.cardPurchaseInFlight {
                        Text(redeemingGiftId == gift.id ? "申请中…" : "请稍候")
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .foregroundStyle(muted)
                            .frame(minHeight: 39)
                    } else {
                        let action = gift.isRepeatRequest ? "再申请一份" : "申请"
                        Button(action) { pendingConfirmGift = gift }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent))
                            .fixedSize()
                            .accessibilityLabel("\(action)，\(XiaoyaTextSanitizer.clean(gift.title))，\(cost)")
                            .accessibilityHint(gift.isRepeatRequest ? "已有 \(gift.pendingCount) 份待确认" : "查看确认信息")
                    }
                } else {
                    let shortfall = max(0, gift.costAmount - current)
                    VStack(spacing: 7) {
                        Text(isCardGift ? "还差 \(shortfall) 张" : "还差 \(shortfall)")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                            .foregroundStyle(muted)
                            .monospacedDigit()
                        XiaoyaProgressTrack(value: Double(current), total: Double(gift.costAmount), accent: brandAccent)
                            .frame(width: 86)
                    }
                }
            }
            .frame(width: 124)
        }
        .padding(.vertical, 12)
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

    // One short answer per topic. Open the row to see the current targets and exceptions.
    private func topic<Details: View>(
        symbol: String, title: String, answer: String, @ViewBuilder details: () -> Details
    ) -> some View {
        let open = expandedTopic == title
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    expandedTopic = open ? nil : title
                }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(XiaoyaAccentContrast(brandAccent).onPaper)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                            .foregroundStyle(ink)
                        Text(answer)
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 10)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.leading, 6)
                .padding(.trailing, 16)
                .padding(.vertical, selectedTab == .rules ? 18 : 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(XiaoyaMenuRowButtonStyle(accent: brandAccent, baseFillOpacity: 0, subtleHover: true))
            .accessibilityLabel("\(title)\(selectedTab == .rules ? "" : "，")\(answer)")
            .accessibilityValue(open ? "已展开" : "已收起")
            .accessibilityHint(open ? "收起详情" : "展开详情")
            if open {
                details()
                    .padding(.top, selectedTab == .rules ? 0 : 12)
                    .transition(.opacity)
            }
        }
        .id(title)
    }

    private func ruleLine(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 108, alignment: .leading)
            Text(text)
                .font(XiaoyaType.rounded(XiaoyaType.body))
                .foregroundStyle(muted)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func ruleTopic<Details: View>(
        _ symbol: String, _ title: String, _ answer: String, @ViewBuilder details: () -> Details
    ) -> some View {
        topic(symbol: symbol, title: title, answer: answer) {
            VStack(alignment: .leading, spacing: 12, content: details)
                .padding(.leading, 46)
                .padding(.trailing, 32)
                .padding(.bottom, 22)
        }
    }

    private func collectionRules(_ album: PlatformLearningCards) -> some View {
        let active = album.catalog.filter { album.isActive($0) }
        let subjects = active.filter { $0.id != "010" }.map { XiaoyaTextSanitizer.clean($0.subject) }
        return ruleTopic("rectangle.stack", "卡片怎么攒？",
                         active.isEmpty ? "集卡暂停了，进度还在。" : "每项每天记一次，攒满进度就得卡。") {
            if !subjects.isEmpty {
                ruleLine("可以练", subjects.joined(separator: "、"))
            }
            if active.contains(where: { $0.id == "010" }) {
                ruleLine("坚持卡", "做完一项练习或作业就记一天，不用连续。")
            }
            ForEach(active.filter { $0.bonusCondition != nil }) { card in
                if let condition = card.bonusCondition {
                    ruleLine("\(XiaoyaTextSanitizer.clean(card.subject))加分", "\(condition)，多记 1 格。每轮一次。")
                }
            }
            if !active.isEmpty {
                ruleLine("看进度", "在「我的卡册」点科目看目标。多攒的进度留到下一轮。")
            }
            ruleLine("果园和卡册", "分开算。没拿到果园奖励，完成集卡任务也能攒卡。")
        }
    }

    private var rulesTabContent: some View {
        let s = store.snapshot
        let r = s.growthRules
        let minPct = Int(round(r.dictationMinAccuracy * 100))
        let excPct = Int(round(r.dictationExcellentAccuracy * 100))
        let goodScore = max(r.handwritingMinScore, 18)
        return VStack(alignment: .leading, spacing: 0) {
            if let album = s.learningCards {
                collectionRules(album)
                XiaoyaHairlineDivider()
            }
            ruleTopic("gift", "礼物怎么换？", s.cardsOnly
                      ? "攒够卡，选好礼物，点「申请」等爸妈确认。"
                      : "选好礼物，点「申请」等爸妈确认。") {
                if s.cardsOnly {
                    ruleLine("一起用", "不同的卡可以一起用。第一张也能换，图鉴一直亮着。")
                    ruleLine("等确认", "申请时先锁定卡片。爸妈兑现才花掉，退回就能再用。")
                    ruleLine("换装扮", "在小森林用卡换围巾和衣服。穿回已有的装扮免费。")
                } else {
                    ruleLine("等确认", "礼券、熟果或星星会先锁定。爸妈退回，就能再用。")
                    ruleLine("能量礼物", "攒够能量就能申请，不扣能量。")
                    if s.learningCards != nil {
                        ruleLine("用卡换", "现在先攒卡，等爸妈开启卡片兑换。")
                    }
                }
            }
            XiaoyaHairlineDivider()
            ruleTopic("pencil.line", "默写怎么拿肥料？", "正确率达到 \(minPct)% 就能拿到肥料。") {
                ruleLine("达标", "至少 1 袋肥料，还能给小树加能量，节日默写任务记一天。")
                if s.cardsOnly {
                    ruleLine(excPct == 100 ? "全对" : "达到 \(excPct)%", "2 袋肥料。")
                } else if excPct < 100 {
                    ruleLine("达到 \(excPct)%", "2 袋肥料和 1 张礼券。")
                }
                if !s.cardsOnly { ruleLine("全对", "2 袋肥料和 2 张礼券。") }
                ruleLine("没达标", "先看笔顺，再点「只重默错词」。重默达到 80% 就能拿回奖励。")
            }
            XiaoyaHairlineDivider()
            ruleTopic("pencil.tip", "练字怎么拿肥料？",
                      "总分至少 \(r.handwritingMinScore) 分，卷面也要有 2 分。") {
                ruleLine("达标", "至少 1 袋肥料。当天还可以再练一次。")
                if !s.cardsOnly {
                    ruleLine("有进步", goodScore < r.handwritingExcellentScore
                             ? "达标后，比上次有进步或达到 \(goodScore) 分，能多拿 1 张礼券。"
                             : "达标后，比上次有进步，能多拿 1 张礼券。")
                }
                ruleLine("达到 \(r.handwritingExcellentScore) 分", s.cardsOnly
                         ? "卷面也达标，就能拿到 2 袋肥料。"
                         : "卷面也达标，就能拿到 2 袋肥料和 2 张礼券。")
            }
            XiaoyaHairlineDivider()
            ruleTopic("leaf", "小树怎么长大？", "做专注攒星星，再去小森林喂小树。") {
                ruleLine("喂星星", "每颗加 \(LittleForestStore.energyPerStar) 点能量。小树长到 6 级就能结果。")
                ruleLine("撒肥料", "每袋加 \(r.fertilizerEnergy) 点能量，有虫也不减。")
                if r.enablePests {
                    ruleLine("毛毛虫", "同一个词写错 \(r.pestWrongThreshold) 次就会来虫。小树得到的新能量减半，暂停结果。")
                    ruleLine("捉虫", s.cardsOnly
                             ? "把那个词默写对，小树就恢复了。捉虫奖励有 2 袋肥料和 5 点能量。"
                             : "把那个词默写对，小树就恢复了。捉虫奖励有 2 袋肥料、2 张礼券和 5 点能量。")
                } else {
                    ruleLine("毛毛虫", "爸妈已关闭毛毛虫减速。")
                }
                ruleLine("小树口渴", r.enableThirsty
                         ? "连续 \(r.thirstyDaysThreshold) 天没达标，小树就会渴。再达标一次就好。"
                         : "爸妈已关闭缺水提醒。")
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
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
                        .font(.system(size: 15))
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
                                    .font(.system(size: 14, weight: isToday ? .semibold : .regular, design: .rounded))
                                    .foregroundStyle(isToday ? brandAccent : muted)

                                flowerStickerIcon(isDone: isDone, isToday: isToday, isPast: isPast)
                                    .frame(width: 32, height: 32)

                                Text(isDone ? "\(day.focusMinutes)分" : (isToday ? "今日" : (isPast ? "休息" : "—")))
                                    .font(.system(size: 13.5, weight: .regular, design: .monospaced))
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

            HomeworkPraiseDiarySection(
                praiseService: XiaoyaOSKernel.shared.homeworkPraise,
                dabingVoice: XiaoyaOSKernel.shared.dabingVoice,
                accent: brandAccent
            )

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
                    .font(.system(size: 13.5))
                    .foregroundStyle(muted)
            }
            Text(label)
                .font(.system(size: 13.5))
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
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(ms.unlocked ? ink : muted)
                        .lineLimit(1)
                    Text(ms.desc)
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }

            if ms.unlocked {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                    Text("已点亮")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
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
                        .font(.system(size: 13, weight: .regular, design: .monospaced))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
