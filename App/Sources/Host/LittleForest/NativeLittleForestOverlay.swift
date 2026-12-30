import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Unified Restrained Native Little Forest Overlay (2.5D 大饼大院子 + 果园 + 围巾工坊)

@MainActor
struct NativeLittleForestOverlay: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    var onOpenGiftShop: (() -> Void)? = nil
    var onOpenFootprints: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var yardSim = LittleForestYardSim()
    @StateObject private var ambienceAudio = ForestAmbienceAudioEngine()
    @ObservedObject private var seasonalTheme = XiaoyaSeasonalTheme.shared
    @State private var showBasketStrip: Bool = true
    @State private var showScarfDrawer: Bool = false
    @State private var showWardrobeSheet: Bool = false
    @State private var activeZone: ForestYardZone = .yard
    @State private var pendingFruitChoice: ForestFruitInstance? = nil
    @State private var pendingSeedFeed: ForestFruitInstance? = nil
    @State private var inspectedTreeId: Int? = nil
    @State private var pendingPurchase: ForestCardPurchase?

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.littleForest)?.isFullscreen ?? false
    }

    private var brandAccent: Color { accent }
    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    private var zoneSegments: [XiaoyaSegmentItem] {
        ForestYardZone.allCases.map { zone in
            XiaoyaSegmentItem(id: zone.id, title: zone.title, symbol: zone.symbol)
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.littleForest)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1320, defaultHeight: 840, minWidth: 880, minHeight: 580, allowsMinimize: false)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.littleForest,
            title: "小米的小森林",
            subtitle: "与桌面小树、大饼实时同步",
            symbol: "tree",
            accent: brandAccent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            usePaperStage: false,
            stagePadding: 0,
            toastMessage: showWardrobeSheet ? nil : store.toastMessage,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.littleForest],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.littleForest)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.littleForest)
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.littleForest)
                }
            },
            onClose: {
                if showWardrobeSheet {
                    showWardrobeSheet = false
                } else {
                    onClose()
                }
            },
            headerTrailing: {
                Button {
                    showScarfDrawer = false
                    showWardrobeSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                        Text("奇遇与衣橱")
                        if store.claimableQuestCount > 0 {
                            Text("\(store.claimableQuestCount)")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(XiaoyaPalette.statusCoral, in: Capsule())
                        }
                    }
                }
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))

                if let onOpenGiftShop {
                    Button(action: onOpenGiftShop) {
                        HStack(spacing: 5) {
                            Label("礼物商城", systemImage: "gift")
                            if store.redeemableGiftCount > 0 {
                                Circle()
                                    .fill(XiaoyaPalette.statusAmber)
                                    .frame(width: 6, height: 6)
                            }
                        }
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))
                }

                if let onOpenFootprints {
                    Button(action: onOpenFootprints) {
                        Label("成长看板", systemImage: "chart.bar.doc.horizontal")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))
                }
            },
            content: {
                forestYardTab
            },
            overlayLayer: {
                if showWardrobeSheet {
                    wardrobeAndQuestsDialog
                } else if let fruit = pendingFruitChoice {
                    fruitChoiceDialog(fruit)
                } else if let seed = pendingSeedFeed {
                    seedFeedDialog(seed)
                } else if let treeId = inspectedTreeId,
                          let tree = store.snapshot.trees.first(where: { $0.id == treeId }) {
                    treeGrowthDialog(tree)
                }
            }
        )
        .onExitCommand {
            if showWardrobeSheet {
                showWardrobeSheet = false
            } else if pendingFruitChoice != nil {
                pendingFruitChoice = nil
            } else if pendingSeedFeed != nil {
                pendingSeedFeed = nil
            } else if inspectedTreeId != nil {
                inspectedTreeId = nil
            } else {
                onClose()
            }
        }
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: isFullscreen)
        .task {
            await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
        }
        .alert("用卡片解锁装扮？", isPresented: Binding(
            get: { pendingPurchase != nil },
            set: { if !$0 { pendingPurchase = nil } }
        ), presenting: pendingPurchase) { purchase in
            Button("取消", role: .cancel) {}
            Button("确认兑换") {
                Task { await confirmPurchase(purchase) }
            }
        } message: { purchase in
            Text("「\(purchase.title)」需要 \(purchase.amount) 张卡。换好后还可用 \(max(0, store.currentBalance(forCostType: "cards") - purchase.amount)) 张，之后换穿免费。")
        }
        .onAppear {
            if store.snapshot.cardsOnly {
                dabingPet.applyLittleForestInteraction(scarfId: store.snapshot.equippedScarf)
            } else {
                if !store.snapshot.unlockedScarves.contains(dabingPet.profile.scarfId) {
                    store.snapshot.unlockedScarves.append(dabingPet.profile.scarfId)
                }
                store.snapshot.equippedScarf = dabingPet.profile.scarfId
            }
            if store.snapshot.equippedOutfit != dabingPet.profile.outfitId {
                dabingPet.applyLittleForestInteraction(outfitId: store.snapshot.equippedOutfit)
            }
            ambienceAudio.setNightMode(ForestTimeOfDay.resolve(yardSim.skyAtmosphere) == .night)
        }
        .onChange(of: yardSim.skyAtmosphere) { _, newValue in
            ambienceAudio.setNightMode(ForestTimeOfDay.resolve(newValue) == .night)
        }
        .onDisappear {
            ambienceAudio.stop()
            ForestPainterlyAssetCache.shared.releaseCourtyardTiles()
        }
    }

    // MARK: - Main Courtyard Stage + Restrained Frosted HUD

    private var forestYardTab: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    onTapPest: {
                        if let onOpenChineseStudy {
                            onOpenChineseStudy()
                        } else {
                            store.showToast("去小芽语文把错字默写对，就能捉走毛毛虫拿双倍奖励。")
                        }
                    },
                    onDismissDrawers: {
                        showScarfDrawer = false
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 16 : 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: isFullscreen ? 16 : 20, style: .continuous)
                        .strokeBorder(XiaoyaPalette.whiteHighlight, lineWidth: 1)
                )

                // Restrained Neutral Frosted HUD Overlays
                VStack {
                    HStack(alignment: .top, spacing: 12) {
                        // Top-left: Zone switcher + whisper & optional alert (keeps center sky wide open, zero narrow-window collision)
                        VStack(alignment: .leading, spacing: 6) {
                            XiaoyaSegmentedControl(
                                items: zoneSegments,
                                selectedId: activeZone.id,
                                accent: brandAccent
                            ) { nextId in
                                if let zone = ForestYardZone.allCases.first(where: { $0.id == nextId }) {
                                    activeZone = zone
                                    yardSim.jumpToZone(zone)
                                }
                            }

                            Button {
                                if let seed = store.firstFallenSeed {
                                    activeZone = ForestYardGeometry.zone(forWorldX: seed.groundX)
                                    yardSim.focusOnWorldPoint(x: seed.groundX, y: seed.groundY)
                                    pendingSeedFeed = seed
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(brandAccent)
                                        .frame(width: 5.5, height: 5.5)
                                    Text(yardWhisperText)
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
                                        .foregroundStyle(ink)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .xiaoyaFrostedHUD(in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.firstFallenSeed == nil)
                            .xiaoyaPointerHover(enabled: store.firstFallenSeed != nil)

                            if !store.snapshot.activePests.isEmpty {
                                Button {
                                    onOpenChineseStudy?()
                                } label: {
                                    let names = store.snapshot.activePests.prefix(3).map(\.label).joined(separator: "、")
                                    HStack(spacing: 6) {
                                        Image(systemName: "ant")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.statusCoral)
                                        Text("发现 \(store.snapshot.activePests.count) 只错字虫（\(names)）· 减速 50% · 去捉虫")
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(XiaoyaPalette.statusCoral)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .xiaoyaFrostedHUD(in: Capsule(), borderTint: XiaoyaPalette.statusCoral.opacity(0.36))
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            } else if store.snapshot.isThirsty {
                                Button {
                                    onOpenChineseStudy?()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "drop")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.statusAmber)
                                        Text("小森林有点渴（已 \(store.snapshot.daysInactive) 天未学习）· 去浇水")
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(XiaoyaPalette.statusAmber)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .xiaoyaFrostedHUD(in: Capsule(), borderTint: XiaoyaPalette.statusAmber.opacity(0.36))
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }

                        Spacer(minLength: 8)

                        // Top-right: Translucent glass camera controls + unified single-row status strip
                        VStack(alignment: .trailing, spacing: 6) {
                            HStack(spacing: 6) {
                                Button {
                                    ambienceAudio.toggle()
                                } label: {
                                    Image(systemName: ambienceAudio.isEnabled ? "speaker.wave.2" : "speaker.slash")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .frame(width: 18)
                                }
                                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: ambienceAudio.isEnabled, compact: true))
                                .help(ambienceAudio.isEnabled ? "关闭自然微风与鸟鸣声" : "开启自然微风与鸟鸣声（默认静音）")

                                Button {
                                    yardSim.skyAtmosphere = yardSim.skyAtmosphere.next
                                } label: {
                                    Label(yardSim.skyAtmosphere.label, systemImage: yardSim.skyAtmosphere.symbol)
                                }
                                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: yardSim.skyAtmosphere != .auto, compact: true))
                                .help("切换小果园天色（自动随时间 / 晨光 / 晴空 / 落霞 / 星夜）")

                                Button {
                                    seasonalTheme.cycleMode()
                                } label: {
                                    Label(seasonalTheme.badgeLabel, systemImage: seasonalTheme.badgeSymbol)
                                }
                                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: seasonalTheme.isFestiveSeason, compact: true))
                                .help(seasonalTheme.tooltipText)

                                Button {
                                    yardSim.toggleFollow()
                                } label: {
                                    Label("跟随大饼", systemImage: yardSim.followPet ? "scope" : "location")
                                }
                                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: yardSim.followPet, compact: true))

                                HStack(spacing: 0) {
                                    Button {
                                        yardSim.zoomBy(0.86)
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(ink)
                                            .frame(width: 26, height: 24)
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()

                                    XiaoyaHairlineDivider(vertical: true)
                                        .frame(height: 11)

                                    Button {
                                        yardSim.zoomBy(1.16)
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(ink)
                                            .frame(width: 26, height: 24)
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                }
                                .xiaoyaFrostedHUD(in: Capsule())
                            }

                            let bond = dabingPet.bondInfo
                            HStack(spacing: 8) {
                                statusReadout(label: "果树", value: "\(store.snapshot.trees.count)/\(LittleForestStore.maxTrees)")
                                XiaoyaHairlineDivider(vertical: true).frame(height: 10)
                                statusReadout(label: "果篮", value: "\(store.totalAvailableFruits)/\(store.totalPickedFruits)")
                                XiaoyaHairlineDivider(vertical: true).frame(height: 10)
                                statusReadout(label: "亲密", value: "Lv.\(bond.level) · \(bond.xp)")
                                XiaoyaHairlineDivider(vertical: true).frame(height: 10)
                                Text(yardSim.statusText)
                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5.5)
                            .xiaoyaFrostedHUD(in: Capsule())
                        }
                    }

                    Spacer(minLength: 0)

                    // Bottom-left Translucent Dabing Dock + Bottom-right Feeding Controls
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 6) {
                            if showScarfDrawer {
                                scarfWorkshopDrawer
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }

                            HStack(spacing: 3) {
                                let activeScarf = dabingPet.scarfStyle
                                Button {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                        showScarfDrawer.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(activeScarf.main)
                                            .frame(width: 7, height: 7)
                                        Text("围巾工坊")
                                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                    }
                                    .foregroundStyle(showScarfDrawer ? XiaoyaAccentContrast(brandAccent).onPaper : ink)
                                    .padding(.horizontal, 9.5)
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(XiaoyaMenuRowButtonStyle(accent: brandAccent, baseFillOpacity: 0))

                                XiaoyaHairlineDivider(vertical: true)
                                    .frame(height: 13)
                                    .padding(.horizontal, 3)

                                yardActionPill("自动巡游", active: yardSim.autoRoam) { yardSim.toggleAutoRoam() }
                                yardActionPill("扔球", active: false) { yardSim.tossBall() }
                                yardActionPill("吃饭", active: false) { yardSim.sendToDish() }
                                yardActionPill("休息", active: false) { yardSim.sendToBed() }
                                yardActionPill("回家睡觉", active: false) { yardSim.sendHomeToSleep() }
                                yardActionPill("跳跃", active: false) { yardSim.triggerJump() }
                                yardActionPill(yardSim.isSitting ? "站起" : "坐下", active: yardSim.isSitting) { yardSim.toggleSit() }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4.5)
                            .xiaoyaFrostedHUD(in: Capsule())
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            if store.totalSeedCount > 0 {
                                Button {
                                    showWardrobeSheet = true
                                } label: {
                                    Label("稀有树苗 ×\(store.totalSeedCount)", systemImage: "leaf")
                                }
                                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, compact: true))
                            }

                            HStack(spacing: 6) {
                                HStack(spacing: 4) {
                                    Image(systemName: "star")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(muted)
                                    Text("小星星 \(store.snapshot.starBalance)")
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(ink)
                                }
                                .padding(.leading, 10)

                                Button {
                                    let prevStage = store.primaryTree.stage
                                    let targetSlot = store.primaryTree.slot
                                    if store.feedStarToPrimaryTree() {
                                        let leveledUp = store.primaryTree.stage > prevStage
                                        yardSim.reactEnergyPulse()
                                        yardSim.triggerTreeGrowthFX(slot: targetSlot, leveledUp: leveledUp)
                                        Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                                    }
                                } label: {
                                    Text("喂 1 颗 (+\(LittleForestStore.energyPerStar))")
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundStyle(store.snapshot.starBalance > 0 ? XiaoyaAccentContrast(brandAccent).onPaper : XiaoyaPalette.tertiaryInk)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4.5)
                                        .background(
                                            store.snapshot.starBalance > 0 ? brandAccent.opacity(0.11) : XiaoyaPalette.ink.opacity(0.04),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .disabled(store.snapshot.starBalance < 1)
                                .xiaoyaPointerHover(enabled: store.snapshot.starBalance > 0)
                                .padding(3)
                            }
                            .xiaoyaFrostedHUD(in: Capsule())

                            Button {
                                let prevStage = store.primaryTree.stage
                                let targetSlot = store.primaryTree.slot
                                if store.applyFertilizer() {
                                    let leveledUp = store.primaryTree.stage > prevStage
                                    yardSim.reactEnergyPulse()
                                    yardSim.triggerTreeGrowthFX(slot: targetSlot, leveledUp: leveledUp)
                                    dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 6)
                                    Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                                }
                            } label: {
                                Label("撒肥料 \(store.snapshot.fertilizerBalance) 袋 (+\(store.fertilizerEnergy))", systemImage: "leaf.fill")
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                            .disabled(store.snapshot.fertilizerBalance < 1)
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 330)

            // Bottom Unified Luminous Fruit Specimen Bar (Single sleek bar with vertical hairlines)
            HStack(spacing: 8) {
                XiaoyaSectionHeader(
                    title: "我的果篮收藏",
                    symbol: "basket",
                    trailingText: "点有库存的果子喂大饼，点成长中果树可定位查看"
                )
                if isFullscreen {
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                            showBasketStrip.toggle()
                        }
                    } label: {
                        Label(showBasketStrip ? "收起" : "展开", systemImage: showBasketStrip ? "chevron.down" : "chevron.up")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, compact: true))
                }
            }
            .padding(.horizontal, 4)

            if showBasketStrip || !isFullscreen {
                HStack(spacing: 0) {
                    ForEach(Array(ForestTreeSpecies.catalog.enumerated()), id: \.element.id) { idx, sp in
                        atlasSpeciesSlot(sp)
                        if idx < ForestTreeSpecies.catalog.count - 1 {
                            XiaoyaHairlineDivider(vertical: true, inset: 8)
                                .frame(height: 36)
                        }
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 16, padding: 6)
            }
        }
    }

    private func statusReadout(label: String, value: String) -> some View {
        HStack(spacing: 3.5) {
            Text(label)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
        }
    }

    private var yardWhisperText: String {
        if store.fallenSeedCount > 0 {
            return "草地上有 \(store.fallenSeedCount) 颗休眠果种，轻点定位去喂小星星破土发芽。"
        }
        if store.ripeFruitCount > 0 {
            return store.snapshot.trees.count < LittleForestStore.maxTrees
                ? "点一下熟果，可摘进果篮或落地育苗。"
                : "小森林已种满，点熟果即可摘进果篮。"
        }
        let pt = store.primaryTree
        if pt.stage >= 6 {
            return "小树正在攒能量结新果，拖动画布带大饼逛逛院子吧。"
        }
        return "\(pt.species.name)：再浇 \(pt.remainingToNext) 颗学习能量就能\(pt.nextHint)。"
    }

    private func yardActionPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? XiaoyaAccentContrast(brandAccent).onFill : ink.opacity(0.86))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(active ? brandAccent : Color.clear, in: Capsule())
            .xiaoyaPointerHover()
    }

    private func offer(_ product: ForestCardPurchase.Product, cost: Int?) {
        guard !store.cardPurchaseInFlight else { return }
        guard let cost, let album = store.snapshot.learningCards, album.cardsOnly else {
            store.showToast("暂时没有卡片价格，请稍后再试。")
            return
        }
        guard album.wallet.available >= cost else {
            store.showToast("还差 \(cost - album.wallet.available) 张卡，再攒一攒吧。")
            return
        }
        pendingPurchase = ForestCardPurchase(product: product, amount: cost)
    }

    private func confirmPurchase(_ purchase: ForestCardPurchase) async {
        guard await XiaoyaOSKernel.shared.redeemForestAsset(purchase) else { return }
        switch purchase.product {
        case .scarf(let scarf):
            yardSim.reactScarf(scarf)
            dabingPet.applyLittleForestInteraction(bondDelta: 3, moodDelta: 6, scarfId: scarf.id)
        case .outfit(let outfit):
            yardSim.reactEnergyPulse()
            dabingPet.applyLittleForestInteraction(bondDelta: 3, moodDelta: 8, outfitId: outfit.id)
        }
    }

    private var scarfWorkshopDrawer: some View {
        VStack(alignment: .leading, spacing: 8) {
            XiaoyaSectionHeader(
                title: store.snapshot.cardsOnly ? "卡片换围巾" : "果染围巾",
                symbol: "paintbrush",
                trailingText: store.snapshot.cardsOnly
                    ? "可用 \(store.currentBalance(forCostType: "cards")) 张卡" : nil
            )
            XiaoyaHairlineDivider()
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], spacing: 3) {
                ForEach(ForestScarfOption.all) { scarf in
                    scarfChoice(scarf)
                }
            }
        }
        .padding(14)
        .frame(width: 392)
        .xiaoyaFrostedHUD(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func scarfChoice(_ scarf: ForestScarfOption) -> some View {
        let wearing = dabingPet.profile.scarfId == scarf.id
        let unlocked = store.snapshot.unlockedScarves.contains(scarf.id)
        let count = scarf.speciesId.flatMap { store.snapshot.basket[$0]?.availableCount } ?? store.totalAvailableFruits
        let price = store.snapshot.learningCards?.price(for: "scarf")
        let legacyNeed = scarf.speciesId == nil ? "任 1 果" : "需 1 果"
        let cost = store.snapshot.cardsOnly ? price.map { "\($0) 张卡" } ?? "待定价" : (count > 0 ? "可染" : legacyNeed)

        return Group {
            if store.cardPurchaseInFlight {
                scarfLabel(scarf, wearing: wearing, unlocked: unlocked, cost: cost)
            } else {
                Button {
                    selectScarf(scarf, unlocked: unlocked, price: price)
                } label: {
                    scarfLabel(scarf, wearing: wearing, unlocked: unlocked, cost: cost)
                }
                .buttonStyle(XiaoyaMenuRowButtonStyle(accent: brandAccent, baseFillOpacity: 0))
            }
        }
    }

    private func selectScarf(_ scarf: ForestScarfOption, unlocked: Bool, price: Int?) {
        if !unlocked && store.snapshot.cardsOnly {
            offer(.scarf(scarf), cost: price)
            return
        }
        let result = store.selectOrDyeScarf(scarf)
        if result.equipped {
            yardSim.reactScarf(scarf)
            dabingPet.applyLittleForestInteraction(
                bondDelta: result.unlockedNow ? 3 : 1,
                moodDelta: 6,
                scarfId: scarf.id
            )
        }
    }

    private func scarfLabel(_ scarf: ForestScarfOption, wearing: Bool, unlocked: Bool, cost: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(scarf.mainColor).frame(width: 7, height: 7)
            Text(scarf.name)
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                .foregroundStyle(ink)
            Spacer(minLength: 2)
            Text(wearing ? "已戴" : unlocked ? "换戴" : cost)
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: wearing ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(wearing ? XiaoyaAccentContrast(brandAccent).onPaper : muted)
        }
        .padding(7)
        .contentShape(Rectangle())
    }

    private func atlasSpeciesSlot(_ sp: ForestTreeSpecies) -> some View {
        let speciesTrees = store.snapshot.trees.filter { $0.speciesId == sp.id }
        let locatableTree = speciesTrees.sorted { lhs, rhs in
            let lhsGrowing = lhs.stage < 6 ? 0 : 1
            let rhsGrowing = rhs.stage < 6 ? 0 : 1
            if lhsGrowing != rhsGrowing { return lhsGrowing < rhsGrowing }
            if lhs.energy != rhs.energy { return lhs.energy < rhs.energy }
            return lhs.id < rhs.id
        }.first
        let treeCnt = speciesTrees.count
        let item = store.snapshot.basket[sp.id]
        let picked = item?.pickedCount ?? 0
        let avail = item?.availableCount ?? 0
        let unlocked = treeCnt > 0 || picked > 0
        let feedable = avail > 0
        let canLocate = !feedable && locatableTree != nil
        let clickable = feedable || canLocate
        let title = unlocked ? sp.fruitName : (sp.id == "christmas" ? "稀有圣诞树" : (sp.id == "kumquat" ? "稀有金桔树" : (sp.rare ? "稀有星光果" : "神秘果树")))
        let statusText: String = {
            if feedable { return "余 \(avail) · 喂大饼" }
            if picked > 0 { return canLocate ? "累计摘 \(picked) · 查看" : "累计摘 \(picked)" }
            if unlocked { return canLocate ? "成长中 · 去看看" : "成长中" }
            return sp.rare ? "彩蛋" : "待相遇"
        }()

        return Button {
            if feedable {
                if let fed = store.feedSnackToDabing(speciesId: sp.id) {
                    yardSim.reactSnack(fed)
                    dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 8, energyDelta: 12)
                }
            } else if let tree = locatableTree {
                showScarfDrawer = false
                activeZone = ForestYardGeometry.zone(forSlot: tree.slot)
                yardSim.focusOnTree(slot: tree.slot)
                inspectedTreeId = tree.id
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    if feedable || canLocate {
                        Circle()
                            .fill(brandAccent.opacity(feedable ? 0.10 : 0.07))
                            .frame(width: 26, height: 26)
                    }
                    XiaoyaFruitGlyph(
                        speciesId: sp.id,
                        unlocked: unlocked,
                        tint: feedable ? brandAccent : (unlocked ? ink : XiaoyaPalette.tertiaryInk),
                        size: 17
                    )
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 13.5, weight: clickable ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(unlocked ? ink : muted)
                        .lineLimit(1)
                    Text(statusText)
                        .font(.system(size: 13, weight: clickable ? .medium : .regular, design: .rounded))
                        .foregroundStyle(feedable ? XiaoyaAccentContrast(brandAccent).onPaper : (canLocate ? muted : XiaoyaPalette.tertiaryInk))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                feedable ? brandAccent.opacity(0.055) : (canLocate ? XiaoyaPalette.ink.opacity(0.03) : Color.clear),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!clickable)
        .xiaoyaPointerHover(enabled: clickable)
        .help(feedable ? "点击喂大饼一颗\(sp.fruitName)" : (canLocate ? "点击定位到「\(sp.name)」并查看成长进度" : ""))
    }

    // MARK: - In-Modal Dialogs (Zero Emoji, Unified Single-Accent Craft)

    private func fruitChoiceDialog(_ fruit: ForestFruitInstance) -> some View {
        ZStack {
            Color.black.opacity(0.22)
                .onTapGesture { pendingFruitChoice = nil }

            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 9) {
                    XiaoyaFruitGlyph(speciesId: fruit.speciesId, unlocked: true, tint: brandAccent, size: 20)
                        .frame(width: 30, height: 30)
                        .background(brandAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("怎么处理这颗\(fruit.species.fruitName)？")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                }
                Text(store.snapshot.cardsOnly
                     ? "摘进果篮可以给大饼喂零食。落地育苗后攒满 \(LittleForestStore.sproutEnergyCost) 点能量就能长出新果树。"
                     : "摘进果篮可以喂大饼零食或染围巾。落地育苗后攒满 \(LittleForestStore.sproutEnergyCost) 点能量就能长出新果树。")
                    .font(.system(size: 15))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button("取消") { pendingFruitChoice = nil }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))

                    Spacer()

                    Button("摘进果篮") {
                        pendingFruitChoice = nil
                        let sourcePoint: CGPoint = {
                            if let tree = store.snapshot.trees.first(where: { $0.id == fruit.treeId }) {
                                let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
                                let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
                                let hits = ForestTreeRenderer.fruitHitPoints(x: pos.x, y: pos.y, scale: sc, tree: tree, potted: pos.potted, ripeFruits: [fruit])
                                if let pt = hits.first?.point { return pt }
                                return CGPoint(x: pos.x, y: pos.y - 110 * sc)
                            }
                            return CGPoint(x: 1120, y: 540)
                        }()
                        if let picked = store.pickFruit(id: fruit.id) {
                            yardSim.triggerFruitPickedFX(fromWorldX: Double(sourcePoint.x), fromWorldY: Double(sourcePoint.y), species: picked)
                            yardSim.reactEnergyPulse()
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))

                    if store.snapshot.trees.count < LittleForestStore.maxTrees {
                        Button("落地育苗") {
                            pendingFruitChoice = nil
                            if store.dropFruitToSprout(id: fruit.id) {
                                Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                            }
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                    }
                }
            }
            .padding(18)
            .frame(width: 390)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(XiaoyaPalette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        }
    }

    private func seedFeedDialog(_ seed: ForestFruitInstance) -> some View {
        let need = max(1, LittleForestStore.sproutEnergyCost - seed.sproutEnergy)
        return ZStack {
            Color.black.opacity(0.22)
                .onTapGesture { pendingSeedFeed = nil }

            VStack(alignment: .leading, spacing: 12) {
                XiaoyaStatusBadge(text: "草地休眠果种", symbol: "leaf", tint: brandAccent)
                Text("给这颗\(seed.species.fruitName)种喂 1 颗小星星？")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text("还差 \(need) 点能量破土长出新树苗。当前持有 \(store.snapshot.starBalance) 颗专注小星星，1 颗可直接注入 +\(LittleForestStore.energyPerStar) 点发芽能量。")
                    .font(.system(size: 15))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer()
                    Button("暂不喂") { pendingSeedFeed = nil }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))

                    Button("喂 1 颗小星星（+\(LittleForestStore.energyPerStar)）") {
                        pendingSeedFeed = nil
                        let sprouted = store.feedStarToSeed(id: seed.id)
                        if sprouted != nil {
                            activeZone = .plaza
                            yardSim.focusOnTree(slot: 0)
                            yardSim.triggerTreeGrowthFX(slot: 0, leveledUp: true)
                            yardSim.reactEnergyPulse()
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        } else if store.snapshot.starBalance >= 0 {
                            yardSim.reactEnergyPulse()
                        }
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                    .disabled(store.snapshot.starBalance < 1)
                }
            }
            .padding(18)
            .frame(width: 400)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(XiaoyaPalette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        }
    }

    private func treeGrowthDialog(_ tree: ForestTreeInstance) -> some View {
        let previewEnergy = [18, 56, 128, 204, 260, 300]
        let ripeCount = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }.count
        return ZStack {
            Color.black.opacity(0.22)
                .onTapGesture { inspectedTreeId = nil }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    XiaoyaFruitGlyph(speciesId: tree.speciesId, unlocked: true, tint: brandAccent, size: 20)
                        .frame(width: 32, height: 32)
                        .background(brandAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(tree.species.name)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            XiaoyaStatusBadge(text: "Lv.\(tree.stage) \(tree.stageName)", tint: brandAccent, showDot: false)
                            if tree.isPrimary {
                                XiaoyaStatusBadge(text: "桌面主树", symbol: "house", tint: brandAccent, showDot: false)
                            }
                        }
                        Text(
                            tree.stage >= 6
                                ? "树上现有 \(ripeCount) 颗熟果 · 再攒 \(tree.remainingToNext) 点能量结新果"
                                : "累计 \(tree.energy) 能量 · 再浇 \(tree.remainingToNext) 点就能「\(tree.nextHint)」"
                        )
                        .font(.system(size: 14))
                        .foregroundStyle(muted)
                    }
                    Spacer()
                    Button {
                        inspectedTreeId = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: true))
                }

                HStack(spacing: 4) {
                    ForEach(previewEnergy, id: \.self) { energy in
                        let lv = GrowthStageRules.stage(forEnergy: energy)
                        let reached = lv <= tree.stage
                        let isCur = lv == tree.stage
                        VStack(spacing: 4) {
                            ForestGrowthIllustration(tree: tree, energy: energy)
                                .equatable()
                                .frame(height: 58)
                                .opacity(reached ? 1 : 0.42)
                                .accessibilityHidden(true)
                            Capsule()
                                .fill(reached ? brandAccent : XiaoyaPalette.ink.opacity(0.10))
                                .frame(height: isCur ? 5 : 3)
                                .frame(height: 5)
                            Text(GrowthStageRules.stageName(forStage: lv))
                                .font(.system(size: 13, weight: isCur ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isCur ? brandAccent : (reached ? ink.opacity(0.75) : XiaoyaPalette.tertiaryInk))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(isCur ? "当前阶段" : (reached ? "已达成" : "未达成"))
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: tree.isPrimary ? "house.fill" : "arrow.left.arrow.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(tree.isPrimary ? brandAccent : muted)
                    Text(
                        tree.isPrimary
                            ? "当前种在盆栽广场花盆中，每日学习与专注能量都会自动浇给这棵树。"
                            : "设为桌面主树后，会搬进盆栽广场花盆并自动接收每日学习能量。"
                    )
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !tree.isPrimary {
                        Button("设为桌面主树") {
                            if store.setPrimaryTree(id: tree.id) {
                                activeZone = .plaza
                                yardSim.focusOnTree(slot: 0)
                                yardSim.triggerTreeGrowthFX(slot: 0, leveledUp: true)
                                yardSim.reactEnergyPulse()
                                Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))
                        .fixedSize()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(XiaoyaPalette.ink.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 8) {
#if DEBUG
                    Button {
                        store.advanceTreeNextStagePreview(id: tree.id)
                        yardSim.triggerTreeGrowthFX(slot: tree.slot, leveledUp: true)
                        yardSim.reactEnergyPulse()
                    } label: {
                        Label(tree.stage >= 6 ? "调试结新果" : "调试升阶段", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
#endif

                    Spacer()

                    Button {
                        let prevStage = tree.stage
                        let targetSlot = tree.slot
                        if store.feedStarToTree(id: tree.id) {
                            let newStage = store.snapshot.trees.first(where: { $0.id == tree.id })?.stage ?? prevStage
                            yardSim.triggerTreeGrowthFX(slot: targetSlot, leveledUp: newStage > prevStage)
                            yardSim.reactEnergyPulse()
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        }
                    } label: {
                        Label("喂星星 (+\(LittleForestStore.energyPerStar))", systemImage: "star")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: store.snapshot.starBalance > 0, compact: true))
                    .disabled(store.snapshot.starBalance < 1)

                    Button {
                        let prevStage = tree.stage
                        let targetSlot = tree.slot
                        if store.applyFertilizer(toTreeId: tree.id) {
                            let newStage = store.snapshot.trees.first(where: { $0.id == tree.id })?.stage ?? prevStage
                            yardSim.triggerTreeGrowthFX(slot: targetSlot, leveledUp: newStage > prevStage)
                            yardSim.reactEnergyPulse()
                            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                        }
                    } label: {
                        Label("撒肥料 (+\(store.fertilizerEnergy))", systemImage: "leaf.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                    .disabled(store.snapshot.fertilizerBalance < 1)
                }
            }
            .padding(18)
            .frame(width: 472)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(XiaoyaPalette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        }
    }

    private var wardrobeAndQuestsDialog: some View {
        let useCards = store.snapshot.cardsOnly
        let balance = store.currentBalance(forCostType: useCards ? "cards" : "tickets")
        return XiaoyaOverlayShell(
            title: "奇遇任务与大饼衣橱",
            subtitle: useCards ? "学习攒卡换装扮，完成任务赢树苗" : "完成学习赚取肥料与礼券，解锁装扮与稀有树苗",
            symbol: "sparkles",
            accent: brandAccent,
            maxWidth: 764,
            maxHeight: store.snapshot.campaigns.contains(where: \.isActive) || !store.snapshot.seedInventory.isEmpty ? 648 : 412,
            stagePadding: 18,
            toastMessage: store.toastMessage,
            closeHelp: "关闭衣橱",
            onClose: { showWardrobeSheet = false },
            center: { EmptyView() },
            trailing: {
                HStack(spacing: 12) {
                    Label("肥料 \(store.snapshot.fertilizerBalance) 袋", systemImage: "leaf")
                    XiaoyaHairlineDivider(vertical: true).frame(height: 16)
                    Label(useCards ? "可用 \(balance) 张卡" : "礼券 \(balance) 张",
                          systemImage: useCards ? "rectangle.stack" : "ticket")
                }
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ink)
            },
            content: {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.snapshot.campaigns.filter(\.isActive)) { camp in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(XiaoyaTextSanitizer.clean(camp.title))
                                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("\(camp.startDate) ~ \(camp.endDate)")
                                        .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(muted)
                                }
                                if !camp.subtitle.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(camp.subtitle))
                                        .font(XiaoyaType.rounded(XiaoyaType.body))
                                        .foregroundStyle(muted)
                                }
                                ForEach(camp.quests) { q in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(XiaoyaTextSanitizer.clean(q.title))
                                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                .foregroundStyle(ink)
                                            Text(XiaoyaTextSanitizer.clean(q.description))
                                                .font(XiaoyaType.rounded(XiaoyaType.body))
                                                .foregroundStyle(muted)
                                            XiaoyaProgressTrack(
                                                value: Double(min(q.currentValue, q.targetValue)),
                                                total: Double(max(1, q.targetValue)),
                                                accent: brandAccent,
                                                height: 3.5
                                            )
                                        }
                                        Spacer()
                                        if q.claimed {
                                            XiaoyaStatusBadge(text: "已领取", symbol: "checkmark", tint: muted)
                                        } else if q.claimable {
                                            Button("领取奖励") {
                                                if let reward = store.claimQuestReward(questId: q.id) {
                                                    yardSim.reactEnergyPulse()
                                                    if let oid = reward.outfitId,
                                                       !oid.isEmpty,
                                                       store.snapshot.unlockedOutfits.contains(oid),
                                                       let outfit = store.snapshot.outfitCatalog.first(where: { $0.id == oid }) {
                                                        _ = store.buyOrEquipOutfit(outfit)
                                                        dabingPet.applyLittleForestInteraction(bondDelta: 3, moodDelta: 10, outfitId: oid)
                                                    }
                                                }
                                            }
                                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent))
                                        } else {
                                            Text("\(q.currentValue) / \(q.targetValue)")
                                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(muted)
                                                .frame(minWidth: 60, alignment: .trailing)
                                        }
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                            XiaoyaHairlineDivider()
                        }

                        if !store.snapshot.seedInventory.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                XiaoyaSectionHeader(title: "稀有树苗背包", symbol: "leaf")
                                ForEach(Array(store.snapshot.seedInventory.keys.sorted()), id: \.self) { spId in
                                    let cnt = store.snapshot.seedInventory[spId] ?? 0
                                    if cnt > 0 {
                                        let sp = ForestTreeSpecies.resolve(spId)
                                        HStack(spacing: 10) {
                                            XiaoyaFruitGlyph(speciesId: sp.id, unlocked: true, tint: brandAccent, size: 18)
                                                .frame(width: 28, height: 28)
                                                .background(brandAccent.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text("\(sp.name)树苗 ×\(cnt)")
                                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ink)
                                                Text("种进小森林开启 6 阶段成长")
                                                    .font(XiaoyaType.rounded(XiaoyaType.body))
                                                    .foregroundStyle(muted)
                                            }
                                            Spacer()
                                            Button("种进小森林") {
                                                if store.plantSeed(speciesId: spId) != nil {
                                                    activeZone = .plaza
                                                    yardSim.focusOnTree(slot: 0)
                                                    yardSim.triggerTreeGrowthFX(slot: 0, leveledUp: true)
                                                    yardSim.reactEnergyPulse()
                                                    showWardrobeSheet = false
                                                    Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                                                }
                                            }
                                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent))
                                        }
                                        .padding(.vertical, 8)
                                    }
                                }
                            }
                            XiaoyaHairlineDivider()
                        }

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                XiaoyaSectionHeader(title: "大饼装扮衣橱", symbol: "tshirt")
                                Spacer(minLength: 4)
                                #if DEBUG
                                if dabingPet.profile.outfitId != store.snapshot.equippedOutfit {
                                    Button("还原已穿戴") {
                                        dabingPet.applyLittleForestInteraction(outfitId: store.snapshot.equippedOutfit)
                                        store.showToast("已还原为实际穿戴装扮")
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                                }
                                #endif
                            }
                            VStack(spacing: 0) {
                                ForEach(store.snapshot.outfitCatalog) { outfit in
                                    if outfit.id != store.snapshot.outfitCatalog.first?.id { XiaoyaHairlineDivider() }
                                    let isEq = store.snapshot.equippedOutfit == outfit.id
                                    let isUnl = store.snapshot.unlockedOutfits.contains(outfit.id)
                                    let price = store.snapshot.learningCards?.price(for: outfit.id)
                                    let requiredCost = store.snapshot.cardsOnly ? (price ?? Int.max) : outfit.ticketCost
                                    let canAfford = isUnl || balance >= requiredCost
                                    let cost = store.snapshot.cardsOnly ? price.map { "\($0) 张卡兑换" } ?? "待定价" : "\(outfit.ticketCost) 券兑换"
                                    let btnLabel = isEq ? "已穿戴" : (isUnl ? "换上" : cost)
                                    #if DEBUG
                                    let isPreviewing = !isEq && dabingPet.profile.outfitId == outfit.id
                                    #endif
                                    HStack(spacing: 9) {
                                        XiaoyaOutfitGlyph(outfitId: outfit.id)
                                            .foregroundStyle(isEq ? brandAccent : muted)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(XiaoyaTextSanitizer.clean(outfit.name))
                                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ink)
                                                #if DEBUG
                                                if isPreviewing {
                                                    Text("DEV 试穿中")
                                                        .font(XiaoyaType.rounded(13, weight: .bold))
                                                        .foregroundStyle(XiaoyaPalette.statusAmber)
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 1.5)
                                                        .background(XiaoyaPalette.statusAmber.opacity(0.14), in: Capsule())
                                                }
                                                #endif
                                            }
                                            Text(XiaoyaTextSanitizer.clean(outfit.description))
                                                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                                .foregroundStyle(muted)
                                                .lineSpacing(4)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 4)
                                        #if DEBUG
                                        if !isEq && !isUnl {
                                            Button(isPreviewing ? "试穿中" : "DEV 试穿") {
                                                dabingPet.applyLittleForestInteraction(outfitId: outfit.id)
                                                yardSim.reactEnergyPulse()
                                                showWardrobeSheet = false
                                                store.showToast("DEV 试穿「\(outfit.name)」中（不扣券、不入库）")
                                            }
                                            .buttonStyle(
                                                XiaoyaSecondaryButtonStyle(
                                                    accent: XiaoyaPalette.statusAmber,
                                                    emphasized: isPreviewing,
                                                    compact: true
                                                )
                                            )
                                            .fixedSize()
                                        }
                                        #endif
                                        if isEq {
                                            Button("卸下") {
                                                dabingPet.selectOutfit("none")
                                                yardSim.reactEnergyPulse()
                                            }
                                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                                            .fixedSize()
                                        } else if store.cardPurchaseInFlight {
                                            Text(btnLabel)
                                                .font(XiaoyaType.rounded(XiaoyaType.body))
                                                .foregroundStyle(muted)
                                        } else if canAfford {
                                            Button(btnLabel) {
                                                if !isUnl && store.snapshot.cardsOnly {
                                                    offer(.outfit(outfit), cost: price)
                                                    return
                                                }
                                                let res = store.buyOrEquipOutfit(outfit)
                                                if res.equipped {
                                                    dabingPet.applyLittleForestInteraction(
                                                        bondDelta: res.unlockedNow ? 3 : 1,
                                                        moodDelta: 8,
                                                        outfitId: outfit.id
                                                    )
                                                    yardSim.reactEnergyPulse()
                                                    Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
                                                }
                                            }
                                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true))
                                            .fixedSize()
                                        } else {
                                            Button {
                                                let unit = store.snapshot.cardsOnly ? "张卡" : "张礼券"
                                                let missing = max(1, requiredCost - balance)
                                                store.showToast("还差 \(missing) \(unit)就能兑换「\(outfit.name)」啦，继续学习攒起来！")
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Image(systemName: "lock")
                                                        .font(.system(size: 13, weight: .medium))
                                                    Text(btnLabel)
                                                        .font(XiaoyaType.rounded(14, weight: .medium))
                                                }
                                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                                .padding(.horizontal, 13)
                                                .padding(.vertical, 7)
                                                .background(XiaoyaPalette.subtleSurface, in: Capsule())
                                                .overlay(
                                                    Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.85)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                            .xiaoyaPointerHover()
                                            .fixedSize()
                                        }
                                    }
                                    .padding(.vertical, 8)
                                }
                            }
                        }
                    }
                }
            }
        )
    }
}

/// Static examples for the growth strip. Keep the actual tree's seed and never mutate its harvest.
private struct ForestGrowthIllustration: View, Equatable {
    let tree: ForestTreeInstance
    let energy: Int

    var body: some View {
        Canvas { ctx, size in
            var sample = tree
            sample.energy = energy
            let fruit: [ForestFruitInstance] = sample.stage == 6 ? (0..<3).map { slot in
                ForestFruitInstance(id: slot, treeId: tree.id, speciesId: tree.speciesId, branchSlot: slot,
                                    state: .ripe, sproutEnergy: 0, groundX: 0, groundY: 0)
            } : []
            ForestTreeRenderer.drawTree(
                in: ctx, x: size.width / 2, y: size.height - 5, scale: min(size.width / 456, size.height / 425),
                tree: sample, potted: false, ripeFruits: fruit, timeSec: 0, wind: 0, showLabel: false
            )
        }
    }
}
