import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Kid-Friendly Growth Dashboard Overlay (成长看板)

enum GrowthDashboardTab: String, CaseIterable, Identifiable {
    case overview
    case cards
    case footprints
    case rules

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "我的成长"
        case .cards: return "我的卡册"
        case .footprints: return "足迹勋章"
        case .rules: return "怎么玩"
        }
    }

    var compactTitle: String {
        switch self {
        case .overview: return "成长"
        case .cards: return "卡册"
        case .footprints: return "足迹"
        case .rules: return "玩法"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles"
        case .cards: return "rectangle.stack"
        case .footprints: return "rosette"
        case .rules: return "questionmark.circle"
        }
    }
}

@MainActor
struct NativeFootprintsOverlay: View {
    @Binding var selectedTab: GrowthDashboardTab
    @ObservedObject var store: LittleForestStore
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    var onRequestParentPin: ((@escaping @MainActor (Bool) -> Void) -> Void)? = nil
    var onOpenGiftShop: (() -> Void)? = nil
    var onOpenLittleForest: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedCardID: String?
    @State private var expandedTopic: String?

    private var brandAccent: Color { accent }
    private var accentInk: Color { XiaoyaAccentContrast(brandAccent).onPaper }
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
            let badge: Int = tab == .overview ? store.dashboardBadgeCount : 0
            return XiaoyaWindowSidebarItem(
                id: tab.rawValue,
                title: tab.title,
                symbol: tab.symbol,
                badgeCount: badge,
                badgeIsWarning: badge > 0
            )
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.footprints)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1180, defaultHeight: 740, minWidth: 840, minHeight: 560, allowsMinimize: false, usesSidebarByDefault: true)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.footprints,
            title: "成长看板",
            subtitle: store.snapshot.streakDays > 0 ? "已坚持 \(store.snapshot.streakDays) 天" : selectedTab.title,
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
                            XiaoyaWindowSidebarFooterStatCard {
                                Label("连续 \(store.snapshot.streakDays) 天", systemImage: "flame")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(accentInk)
                            }
                        }
                        if let onOpenGiftShop {
                            XiaoyaWindowSidebarFooterAction(
                                title: store.redeemableGiftCount > 0 ? "礼物商城（可换）" : "去礼物商城",
                                symbol: "gift",
                                accent: brandAccent,
                                helpText: "打开礼物商城兑换心愿礼物与装扮"
                            ) {
                                onOpenGiftShop()
                            }
                        }
                        if let onOpenLittleForest {
                            XiaoyaWindowSidebarFooterAction(
                                title: "去小森林",
                                symbol: "tree",
                                accent: brandAccent,
                                helpText: "打开小米的小森林"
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
                                        album: album,
                                        accent: brandAccent,
                                        isOffline: store.cardSyncUnavailable,
                                        isIssuing: store.cardIssueInFlight,
                                        selection: $selectedCardID,
                                        requestParentPin: onRequestParentPin,
                                        issueManualCard: { requestId, cardId, qty, reason, note, examSubject, examScore in
                                            await XiaoyaOSKernel.shared.issueManualLearningCard(
                                                requestId: requestId,
                                                cardId: cardId,
                                                quantity: qty,
                                                reason: reason,
                                                note: note,
                                                examSubject: examSubject,
                                                examScore: examScore
                                            )
                                        },
                                        showGifts: { onOpenGiftShop?() },
                                        refresh: { await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform() }
                                    )
                                }
                            case .footprints:
                                footprintsTabContent
                            case .rules:
                                rulesTabContent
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
        }
        .task(id: selectedTab) {
            await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
        }
        .onChange(of: store.snapshot.cardOwnerKey) { _, owner in
            selectedCardID = nil
            if owner == nil && selectedTab == .cards { selectedTab = .overview }
        }
        .tint(brandAccent)
    }

    // MARK: - Tab 1: 我的成长 (Airy, Low-Text, Kid-First Visual Summary)

    private var overviewTabContent: some View {
        let s = store.snapshot
        let primaryTree = store.primaryTree
        let activeCampaigns = s.campaigns.filter(\.isActive)

        return VStack(alignment: .leading, spacing: 18) {
            // 1. Compact Status Strip + Quick Gift Shop Entry
            orchardStatusStrip

            // 2. Four Big, Scannable Hero Stat Tiles (Zero Dense Fine Print)
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14),
                ],
                spacing: 14
            ) {
                // Tile 1: Energy & Main Tree Level
                heroStatTile(
                    symbol: "bolt",
                    title: "成长能量",
                    value: "\(s.totalEnergy)",
                    unit: "颗",
                    foot: "主树 Lv.\(primaryTree.stage)",
                    highlighted: true
                ) {
                    XiaoyaProgressTrack(
                        value: Double(min(primaryTree.energy, 300)),
                        total: 300.0,
                        accent: brandAccent,
                        height: 4
                    )
                }

                // Tile 2: Learning Cards (interactive -> opens Card Album) or Tickets
                if let album = s.learningCards {
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                            selectedTab = .cards
                        }
                    } label: {
                        heroStatTile(
                            symbol: "rectangle.stack",
                            title: "我的卡册",
                            value: "\(album.wallet.available)",
                            unit: "张",
                            foot: "点亮 \(album.catalog.filter(\.isLit).count)/\(album.catalog.count)",
                            highlighted: false,
                            trailingChevron: true
                        )
                    }
                    .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: brandAccent, cornerRadius: 20))
                } else {
                    heroStatTile(
                        symbol: "ticket",
                        title: "装扮礼券",
                        value: "\(s.outfitTickets)",
                        unit: "张",
                        foot: "可换礼物",
                        highlighted: false
                    )
                }

                // Tile 3: Ripe Fruit Basket
                heroStatTile(
                    symbol: "basket",
                    title: "熟果果篮",
                    value: "\(store.totalAvailableFruits)",
                    unit: "颗",
                    foot: store.ripeFruitCount > 0 ? "树上 \(store.ripeFruitCount) 颗可摘" : "已摘 \(store.totalPickedFruits) 颗",
                    highlighted: false
                )

                // Tile 4: Stars & Fertilizer Pair
                heroStatTile(
                    symbol: "star",
                    title: "星星与肥料",
                    value: "\(s.starBalance)",
                    unit: "颗星",
                    foot: "肥料 \(s.fertilizerBalance) 袋",
                    highlighted: false
                )
            }

            // 3. Clean Visual Fruit Basket Shelf (Icon + Name + Count Only)
            VStack(alignment: .leading, spacing: 14) {
                XiaoyaSectionHeader(
                    title: "我的果篮",
                    symbol: "leaf",
                    trailingText: "共 \(store.totalAvailableFruits) 颗"
                )

                HStack(spacing: 0) {
                    ForEach(Array(ForestTreeSpecies.catalog.enumerated()), id: \.element.id) { idx, sp in
                        let avail = s.basket[sp.id]?.availableCount ?? 0
                        let picked = s.basket[sp.id]?.pickedCount ?? 0
                        let hasStock = avail > 0
                        let seen = hasStock || picked > 0

                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(hasStock ? brandAccent.opacity(0.10) : XiaoyaPalette.subtleSurface)
                                    .frame(width: 38, height: 38)
                                XiaoyaFruitGlyph(
                                    speciesId: sp.id,
                                    unlocked: seen,
                                    tint: hasStock ? accentInk : (seen ? ink : XiaoyaPalette.tertiaryInk),
                                    size: 22
                                )
                            }

                            Text(sp.fruitName)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: hasStock ? .semibold : .medium))
                                .foregroundStyle(hasStock ? ink : muted)
                                .lineLimit(1)

                            Text(hasStock ? "\(avail) 颗" : "0")
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: hasStock ? .bold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(hasStock ? accentInk : XiaoyaPalette.tertiaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)

                        if idx < ForestTreeSpecies.catalog.count - 1 {
                            XiaoyaHairlineDivider(vertical: true, inset: 12)
                                .frame(height: 54)
                        }
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 20, padding: 18)

            // 4. Bottom Visual Pair: Quests + Trees (Zero Verbose Copy)
            HStack(alignment: .top, spacing: 16) {
                if !activeCampaigns.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        XiaoyaSectionHeader(
                            title: "节日奇遇",
                            symbol: "flag",
                            trailingText: activeCampaigns.first.map { XiaoyaTextSanitizer.clean($0.title) },
                            tint: accentInk
                        )

                        let allQuests = activeCampaigns.flatMap(\.quests)
                        VStack(spacing: 14) {
                            ForEach(Array(allQuests.enumerated()), id: \.element.id) { qIdx, q in
                                if qIdx > 0 { XiaoyaHairlineDivider() }
                                HStack(alignment: .center, spacing: 14) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(alignment: .firstTextBaseline) {
                                            Text(XiaoyaTextSanitizer.clean(q.title))
                                                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                                                .foregroundStyle(ink)
                                                .lineLimit(1)
                                            Spacer(minLength: 8)
                                            if !q.claimable && !q.claimed {
                                                Text("\(q.currentValue)/\(q.targetValue)")
                                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(muted)
                                            }
                                        }
                                        XiaoyaProgressTrack(
                                            value: Double(min(q.currentValue, q.targetValue)),
                                            total: Double(max(1, q.targetValue)),
                                            accent: brandAccent,
                                            height: 5
                                        )
                                    }

                                    if q.claimed {
                                        XiaoyaStatusBadge(text: "已领奖", symbol: "checkmark", tint: muted)
                                    } else if q.claimable {
                                        Button("领奖励") {
                                            if let reward = store.claimQuestReward(questId: q.id),
                                               let oid = reward.outfitId,
                                               !oid.isEmpty,
                                               store.snapshot.unlockedOutfits.contains(oid),
                                               let outfit = store.snapshot.outfitCatalog.first(where: { $0.id == oid }) {
                                                guard store.equipUnlockedOutfit(outfit.id) else { return }
                                                XiaoyaOSKernel.shared.dabing.applyLittleForestInteraction(bondDelta: 3, moodDelta: 10, outfitId: oid)
                                            }
                                        }
                                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                                        .fixedSize()
                                    }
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
                        title: "我的果树",
                        symbol: "tree",
                        trailingText: "\(s.trees.count) 棵"
                    )

                    VStack(spacing: 13) {
                        ForEach(Array(s.trees.enumerated()), id: \.element.id) { idx, tree in
                            if idx > 0 { XiaoyaHairlineDivider() }
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    XiaoyaFruitGlyph(speciesId: tree.speciesId, unlocked: true, tint: accentInk, size: 18)
                                    Text(tree.species.name)
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("Lv.\(tree.stage)")
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(accentInk)
                                }
                                XiaoyaProgressTrack(
                                    value: Double(min(tree.energy, 300)),
                                    total: 300.0,
                                    accent: brandAccent,
                                    height: 4.5
                                )
                                Text(tree.stage >= 6 ? "再攒 \(tree.remainingToNext) 能量结新果" : "再攒 \(tree.remainingToNext) 能量升级")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                    .foregroundStyle(muted)
                            }
                        }
                    }
                }
                .frame(maxWidth: activeCampaigns.isEmpty ? .infinity : 370, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
            }
        }
    }

    private func heroStatTile<Accessory: View>(
        symbol: String,
        title: String,
        value: String,
        unit: String,
        foot: String,
        highlighted: Bool,
        trailingChevron: Bool = false,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(highlighted ? accentInk : muted)
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if trailingChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(XiaoyaType.rounded(30, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(highlighted ? accentInk : ink)
                Text(unit)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .foregroundStyle(muted)
            }

            accessory()

            Text(foot)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                .foregroundStyle(muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 16)
    }

    @ViewBuilder
    private var orchardStatusStrip: some View {
        let s = store.snapshot
        let hasClaimableQuest = store.claimableQuestCount > 0

        if !s.activePests.isEmpty {
            let names = s.activePests.prefix(3).map(\.label).joined(separator: "、")
            HStack(spacing: 12) {
                Image(systemName: "ant")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .frame(width: 28, height: 28)
                    .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Circle())
                Text("发现 \(s.activePests.count) 只错字虫（\(names)）· 默对就能捉虫")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer(minLength: 8)
                if let onOpenChineseStudy {
                    Button {
                        onOpenChineseStudy()
                    } label: {
                        Label("去捉虫", systemImage: "arrow.right")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                }
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 13, borderColor: XiaoyaPalette.statusCoral.opacity(0.28))
        } else if s.isThirsty {
            HStack(spacing: 12) {
                Image(systemName: "drop")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .frame(width: 28, height: 28)
                    .background(XiaoyaPalette.statusAmber.opacity(0.10), in: Circle())
                Text("小森林有点渴啦 · 完成一次学习就能浇水")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(ink)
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
            HStack(spacing: 10) {
                Circle()
                    .fill(brandAccent)
                    .frame(width: 7, height: 7)
                Text("果园很健康")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer()
                if let onOpenGiftShop {
                    if store.redeemableGiftCount > 0 && !hasClaimableQuest {
                        Button(action: onOpenGiftShop) {
                            Label("有 \(store.redeemableGiftCount) 份礼物可换", systemImage: "gift")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                    } else {
                        Button(action: onOpenGiftShop) {
                            Label("去礼物商城", systemImage: "gift")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Tab 3: 足迹勋章

    private var footprintsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Unified Weekly Rhythm Card
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(store.snapshot.streakDays > 0 ? "已连续坚持 \(store.snapshot.streakDays) 天" : "新的一周开始")
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(ink)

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
                .frame(width: 300, alignment: .leading)
                .padding(.trailing, 20)

                XiaoyaHairlineDivider(vertical: true, inset: 6)
                    .frame(height: 98)

                VStack(alignment: .leading, spacing: 12) {
                    XiaoyaSectionHeader(
                        title: "本周小花",
                        symbol: "calendar"
                    )

                    let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
                    HStack(spacing: 6) {
                        ForEach(store.snapshot.weekDays) { day in
                            let isDone = day.rounds > 0
                            let isToday = day.id == todayIdx
                            let isPast = day.id < todayIdx
                            VStack(spacing: 6) {
                                Text(day.label)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: isToday ? .semibold : .regular))
                                    .foregroundStyle(isToday ? accentInk : muted)

                                flowerStickerIcon(isDone: isDone, isToday: isToday, isPast: isPast)
                                    .frame(width: 32, height: 32)

                                Text(isDone ? "\(day.focusMinutes)分" : (isToday ? "今日" : (isPast ? "休息" : "—")))
                                    .font(.system(size: 13.5, weight: .regular, design: .monospaced))
                                    .foregroundStyle(isDone ? accentInk : XiaoyaPalette.tertiaryInk)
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
                    title: "成长勋章",
                    symbol: "rosette",
                    trailingText: "\(litCount) / \(badges.count)"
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

    // MARK: - Tab 4: 怎么玩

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
                        .foregroundStyle(accentInk)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 5) {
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
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(XiaoyaMenuRowButtonStyle(accent: brandAccent, baseFillOpacity: 0, subtleHover: true))
            .accessibilityLabel("\(title)\(answer)")
            .accessibilityValue(open ? "已展开" : "已收起")
            if open {
                details()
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
                .frame(width: 104, alignment: .leading)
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
                .padding(.bottom, 20)
        }
    }

    private func collectionRules(_ album: PlatformLearningCards) -> some View {
        let active = album.catalog.filter { !$0.isManualOnly && album.isActive($0) }
        let manual = album.catalog.filter { $0.isManualOnly && album.isActive($0) }
        let subjects = active.filter { $0.id != "010" }.map { XiaoyaTextSanitizer.clean($0.subject) }
        let manualSubjects = manual.map { XiaoyaTextSanitizer.clean($0.subject) }
        return ruleTopic("rectangle.stack", "守护兽卡怎么攒？",
                         (active.isEmpty && manual.isEmpty) ? "集卡暂停了，进度还在。" : "每天认真练习，攒满进度就得卡。") {
            if !subjects.isEmpty {
                ruleLine("可以练", subjects.joined(separator: "、"))
            }
            if active.contains(where: { $0.id == "010" }) {
                ruleLine("坚持卡", "做完一项练习或作业就记一天，不用连续。")
            }
            if !manualSubjects.isEmpty {
                ruleLine("专项挑战", "\(manualSubjects.joined(separator: "、"))（达标后家长验证，即可在「我的卡册」手动发卡）。")
            }
            ForEach(active.filter { $0.bonusCondition != nil }) { card in
                if let condition = card.bonusCondition {
                    ruleLine("\(XiaoyaTextSanitizer.clean(card.subject))加分", "\(condition)，多记 1 格。")
                }
            }
            if !active.isEmpty || !manual.isEmpty {
                ruleLine("看进度", "在「我的卡册」点科目就能看目标。")
            }
        }
    }

    private var rulesTabContent: some View {
        let s = store.snapshot
        let r = s.growthRules
        let minPct = Int(round(r.dictationMinAccuracy * 100))
        let excPct = Int(round(r.dictationExcellentAccuracy * 100))
        return VStack(alignment: .leading, spacing: 0) {
            ruleTopic("gift", "礼物怎么换？", "去顶部「礼物商城」挑好喜欢的礼物，点「立即兑换」马上生效！") {
                ruleLine("直接兑换", "攒够卡片、小星星、礼券、熟果或能量就能直接换。")
                ruleLine("能量礼物", "达到能量目标就能领，不扣能量。")
                ruleLine("大饼装扮", "在「礼物商城 → 大饼装扮」可以换新衣服和彩色围巾。")
            }
            XiaoyaHairlineDivider()
            if let album = s.learningCards {
                collectionRules(album)
                XiaoyaHairlineDivider()
            }
            ruleTopic("pencil.line", "默写怎么拿肥料？", "正确率达到 \(minPct)% 就能拿到肥料。") {
                ruleLine("达标", "至少 1 袋肥料，还能给小树加能量。")
                if s.cardsOnly {
                    ruleLine(excPct == 100 ? "全对" : "达到 \(excPct)%", "2 袋肥料。")
                } else {
                    ruleLine("优秀 / 全对", "2 袋肥料，还能拿到装扮礼券。")
                }
                ruleLine("没达标", "点「只重默错词」，重默达标就能拿回奖励。")
            }
            XiaoyaHairlineDivider()
            ruleTopic("pencil.tip", "练字怎么拿肥料？", "总分达到 \(r.handwritingMinScore) 分，卷面也有 2 分就行。") {
                ruleLine("达标", "至少 1 袋肥料，每天还能再练一次。")
                ruleLine("优秀", "达到 \(r.handwritingExcellentScore) 分能拿 2 袋肥料。")
            }
            XiaoyaHairlineDivider()
            ruleTopic("leaf", "小树怎么长大？", "做专注攒星星，去小森林喂小树。") {
                ruleLine("喂星星", "每颗加 \(LittleForestStore.energyPerStar) 点能量，长到 6 级就能结果。")
                ruleLine("撒肥料", "每袋加 \(r.fertilizerEnergy) 点能量。")
                if r.enablePests {
                    ruleLine("捉错字虫", "把错词默写对，小树恢复全速还能赢捉虫奖励。")
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }

    // MARK: - Helpers

    private func miniStat(value: String, unit: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(XiaoyaType.rounded(18, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                Text(unit)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(muted)
            }
            Text(label)
                .font(XiaoyaType.rounded(XiaoyaType.caption))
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
            ForestMilestone(id: "sprout", symbol: "leaf", title: "初露新芽", desc: "完成第 1 次专注", unlocked: s.totalSessions >= 1 || s.totalEnergy >= 1, cur: min(1, s.totalSessions), target: 1, unit: "次"),
            ForestMilestone(id: "streak3", symbol: "flame", title: "连学 3 天", desc: "连续 3 天浇能量", unlocked: s.streakDays >= 3, cur: min(3, s.streakDays), target: 3, unit: "天"),
            ForestMilestone(id: "fruit1", symbol: "sparkles", title: "第一颗熟果", desc: "摘下 1 颗熟果", unlocked: picked >= 1, cur: min(1, picked), target: 1, unit: "颗"),
            ForestMilestone(id: "forest2", symbol: "tree", title: "小森林园丁", desc: "种出 2 种果树", unlocked: species >= 2, cur: min(2, species), target: 2, unit: "种"),
            ForestMilestone(id: "study", symbol: "book", title: "字词小能手", desc: "完成听写或跟读", unlocked: s.hasStudyActivity, cur: s.hasStudyActivity ? 1 : 0, target: 1, unit: "次"),
            ForestMilestone(id: "sun7", symbol: "sun.max", title: "一周满花", desc: "单周点亮 7 朵花", unlocked: activeDays >= 7, cur: min(7, activeDays), target: 7, unit: "天"),
            ForestMilestone(id: "basket10", symbol: "basket", title: "果篮满满", desc: "累计摘 10 颗果", unlocked: picked >= 10, cur: min(10, picked), target: 10, unit: "颗"),
            ForestMilestone(id: "focus300", symbol: "bolt", title: "专注达人", desc: "累计专注 300 分", unlocked: s.totalFocusMinutes >= 300, cur: min(300, s.totalFocusMinutes), target: 300, unit: "分"),
        ]
    }

    private func milestoneRow(_ ms: ForestMilestone) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: ms.symbol)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(ms.unlocked ? accentInk : XiaoyaPalette.tertiaryInk)
                    .frame(width: 28, height: 28)
                    .background(
                        ms.unlocked ? brandAccent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                        in: Circle()
                    )

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(ms.title)
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(ms.unlocked ? ink : muted)
                        .lineLimit(1)
                    Text(ms.desc)
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }

            if ms.unlocked {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                    Text("已点亮")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                }
                .foregroundStyle(accentInk)
            } else {
                HStack(spacing: 8) {
                    XiaoyaProgressTrack(
                        value: Double(ms.cur),
                        total: Double(max(1, ms.target)),
                        accent: brandAccent.opacity(0.65),
                        height: 3.5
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
