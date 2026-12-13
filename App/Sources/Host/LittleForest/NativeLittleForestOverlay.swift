import AppKit
import SwiftUI

// MARK: - Unified Restrained Native Little Forest Overlay (2.5D 大饼大院子 + 果园 + 围巾工坊)

@MainActor
struct NativeLittleForestOverlay: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    let accent: Color
    var onOpenFootprints: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var yardSim = LittleForestYardSim()
    @State private var isFullscreen: Bool = false
    @State private var showBasketStrip: Bool = true
    @State private var showScarfDrawer: Bool = false
    @State private var showWardrobeSheet: Bool = false
    @State private var activeZone: ForestYardZone = .yard
    @State private var pendingFruitChoice: ForestFruitInstance? = nil
    @State private var pendingSeedFeed: ForestFruitInstance? = nil
    @State private var inspectedTreeId: Int? = nil

    private var brandAccent: Color { accent }
    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    private var zoneSegments: [XiaoyaSegmentItem] {
        ForestYardZone.allCases.map { zone in
            let symbol: String = {
                switch zone {
                case .yard: return "house"
                case .plaza: return "leaf"
                case .slope: return "sun.max"
                }
            }()
            return XiaoyaSegmentItem(id: zone.id, title: zone.title, symbol: symbol)
        }
    }

    var body: some View {
        XiaoyaOverlayShell(
            title: "小米的小森林",
            subtitle: "与桌面小树、大饼实时同步",
            symbol: "tree",
            accent: brandAccent,
            maxWidth: 1120,
            maxHeight: 750,
            isFullscreen: isFullscreen,
            usePaperStage: false,
            toastMessage: store.toastMessage,
            closeHelp: "关闭小森林（大饼将回到桌面）",
            onClose: onClose,
            center: {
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
            },
            trailing: {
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

                if let onOpenFootprints {
                    Button(action: onOpenFootprints) {
                        Label("成长看板", systemImage: "chart.bar.doc.horizontal")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent))
                }

                Button {
                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                        isFullscreen.toggle()
                    }
                } label: {
                    Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 30, tint: muted, circular: true))
                .help(isFullscreen ? "退出全屏" : "全屏展开小森林")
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
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: isFullscreen)
        .onAppear {
            if !store.snapshot.unlockedScarves.contains(dabingPet.profile.scarfId) {
                store.snapshot.unlockedScarves.append(dabingPet.profile.scarfId)
            }
            store.snapshot.equippedScarf = dabingPet.profile.scarfId
            if store.snapshot.equippedOutfit != dabingPet.profile.outfitId {
                dabingPet.applyLittleForestInteraction(outfitId: store.snapshot.equippedOutfit)
            }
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
                    HStack(alignment: .top, spacing: 8) {
                        // Top-left: Single frosted glass whisper + optional alert
                        VStack(alignment: .leading, spacing: 6) {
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
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundStyle(showScarfDrawer ? XiaoyaAccentContrast(brandAccent).onFill : ink)
                                    .padding(.horizontal, 9.5)
                                    .padding(.vertical, 5)
                                    .background(showScarfDrawer ? brandAccent : Color.white.opacity(0.35), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()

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
                                    if store.feedStarToPrimaryTree() {
                                        yardSim.reactEnergyPulse()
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
                                if store.applyFertilizer() {
                                    yardSim.reactEnergyPulse()
                                    dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 6)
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
                    trailingText: "点击有库存的果子可直接喂大饼零食"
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

    private var scarfWorkshopDrawer: some View {
        HStack(spacing: 5) {
            Text("果染围巾")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
                .padding(.leading, 4)

            ForEach(ForestScarfOption.all) { scarf in
                let isEq = dabingPet.profile.scarfId == scarf.id
                let isUnl = store.snapshot.unlockedScarves.contains(scarf.id)
                let avail = scarf.speciesId.flatMap { store.snapshot.basket[$0]?.availableCount } ?? 0
                let badge = isEq ? "已戴" : (isUnl ? "换戴" : (avail > 0 ? "可染" : "需1果"))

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
                        Circle().fill(scarf.mainColor).frame(width: 7, height: 7)
                        Text("\(scarf.name) · \(badge)")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(isEq ? XiaoyaAccentContrast(brandAccent).onFill : ink)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(isEq ? brandAccent : XiaoyaPalette.subtleSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .xiaoyaFrostedHUD(in: Capsule())
    }

    private func atlasSpeciesSlot(_ sp: ForestTreeSpecies) -> some View {
        let treeCnt = store.snapshot.trees.filter { $0.speciesId == sp.id }.count
        let item = store.snapshot.basket[sp.id]
        let picked = item?.pickedCount ?? 0
        let avail = item?.availableCount ?? 0
        let unlocked = treeCnt > 0 || picked > 0
        let feedable = avail > 0
        let title = unlocked ? sp.fruitName : (sp.id == "christmas" ? "稀有圣诞树" : (sp.rare ? "稀有星光果" : "神秘果树"))
        let statusText = feedable ? "余 \(avail) · 喂大饼" : (picked > 0 ? "累计摘 \(picked)" : (unlocked ? "成长中" : (sp.rare ? "彩蛋" : "待相遇")))

        return Button {
            guard feedable else { return }
            if let fed = store.feedSnackToDabing(speciesId: sp.id) {
                yardSim.reactSnack(fed)
                dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 8, energyDelta: 12)
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    if feedable {
                        Circle()
                            .fill(brandAccent.opacity(0.10))
                            .frame(width: 28, height: 28)
                    }
                    XiaoyaFruitGlyph(
                        speciesId: sp.id,
                        unlocked: unlocked,
                        tint: feedable ? brandAccent : (unlocked ? ink : XiaoyaPalette.tertiaryInk),
                        size: 18
                    )
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 14, weight: feedable ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(unlocked ? ink : muted)
                        .lineLimit(1)
                    Text(statusText)
                        .font(.system(size: 13.5, weight: feedable ? .medium : .regular, design: .rounded))
                        .foregroundStyle(feedable ? XiaoyaAccentContrast(brandAccent).onPaper : XiaoyaPalette.tertiaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                feedable ? brandAccent.opacity(0.055) : Color.clear,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!feedable)
        .xiaoyaPointerHover(enabled: feedable)
    }

    // MARK: - In-Modal Dialogs (Zero Emoji, Unified Single-Accent Craft)

    private func fruitChoiceDialog(_ fruit: ForestFruitInstance) -> some View {
        ZStack {
            Color.black.opacity(0.22)
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 26, style: .continuous))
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
                Text("摘进果篮可以喂大饼零食或染围巾；落地育苗后攒满 \(LittleForestStore.sproutEnergyCost) 点能量就能长出新果树。")
                    .font(.system(size: 15))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button("取消") { pendingFruitChoice = nil }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))

                    Spacer()

                    Button("摘进果篮") {
                        pendingFruitChoice = nil
                        if store.pickFruit(id: fruit.id) != nil {
                            yardSim.reactEnergyPulse()
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true, compact: true))

                    if store.snapshot.trees.count < LittleForestStore.maxTrees {
                        Button("落地育苗") {
                            pendingFruitChoice = nil
                            _ = store.dropFruitToSprout(id: fruit.id)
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
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 26, style: .continuous))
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
                        if sprouted != nil || store.snapshot.starBalance >= 0 {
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
        let stageLabels = ["破土嫩芽", "舒展小苗", "枝繁小树", "满树开花", "青涩挂果", "硕果成熟"]
        let ripeCount = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }.count
        return ZStack {
            Color.black.opacity(0.22)
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 26, style: .continuous))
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
                    ForEach(1...6, id: \.self) { lv in
                        let reached = lv <= tree.stage
                        let isCur = lv == tree.stage
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(reached ? brandAccent : XiaoyaPalette.ink.opacity(0.10))
                                .frame(height: 5)
                            Text(stageLabels[lv - 1])
                                .font(.system(size: 13, weight: isCur ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isCur ? brandAccent : (reached ? ink.opacity(0.75) : XiaoyaPalette.tertiaryInk))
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
                        Label(tree.stage >= 6 ? "结一颗新果" : "体验下一阶段", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))

                    Spacer()

                    Button {
                        if store.feedStarToTree(id: tree.id) {
                            yardSim.reactEnergyPulse()
                        }
                    } label: {
                        Label("喂星星 (+\(LittleForestStore.energyPerStar))", systemImage: "star")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: store.snapshot.starBalance > 0, compact: true))
                    .disabled(store.snapshot.starBalance < 1)

                    Button {
                        if store.applyFertilizer(toTreeId: tree.id) {
                            yardSim.reactEnergyPulse()
                        }
                    } label: {
                        Label("撒肥料 (+\(store.fertilizerEnergy))", systemImage: "leaf.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                    .disabled(store.snapshot.fertilizerBalance < 1)
                }
            }
            .padding(18)
            .frame(width: 450)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(XiaoyaPalette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        }
    }

    private var wardrobeAndQuestsDialog: some View {
        ZStack {
            Color.black.opacity(0.24)
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 26, style: .continuous))
                .onTapGesture { showWardrobeSheet = false }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(brandAccent)
                        .frame(width: 28, height: 28)
                        .background(brandAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("奇遇任务与大饼衣橱")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                        Text("完成学习赚取肥料与礼券，解锁装扮与稀有树苗")
                            .font(.system(size: 14))
                            .foregroundStyle(muted)
                    }
                    Spacer()

                    HStack(spacing: 8) {
                        Label("\(store.snapshot.fertilizerBalance)", systemImage: "leaf")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ink)
                            .help("成长肥料 \(store.snapshot.fertilizerBalance) 袋")
                        Divider().frame(height: 11).opacity(0.35)
                        Label("\(store.snapshot.outfitTickets)", systemImage: "ticket")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(ink)
                            .help("装扮礼券 \(store.snapshot.outfitTickets) 张")
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 1))

                    Button {
                        showWardrobeSheet = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: true))
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(store.snapshot.campaigns.filter(\.isActive)) { camp in
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    Text(XiaoyaTextSanitizer.clean(camp.title))
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    Text("\(camp.startDate) ~ \(camp.endDate)")
                                        .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(muted)
                                }
                                if !camp.subtitle.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(camp.subtitle))
                                        .font(.system(size: 14))
                                        .foregroundStyle(muted)
                                }
                                ForEach(camp.quests) { q in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(XiaoyaTextSanitizer.clean(q.title))
                                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                .foregroundStyle(ink)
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
                                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                                        } else {
                                            Text("\(q.currentValue)/\(q.targetValue)")
                                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(ink)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(XiaoyaPalette.cardSurface, in: Capsule())
                                        }
                                    }
                                    .padding(11)
                                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                            .xiaoyaPaperCard(cornerRadius: 14, padding: 13)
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
                                                    .font(.system(size: 14))
                                                    .foregroundStyle(muted)
                                            }
                                            Spacer()
                                            Button("种进小森林") {
                                                if store.plantSeed(speciesId: spId) != nil {
                                                    yardSim.reactEnergyPulse()
                                                    showWardrobeSheet = false
                                                }
                                            }
                                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandAccent, compact: true))
                                        }
                                        .padding(10)
                                        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }
                            }
                            .xiaoyaPaperCard(cornerRadius: 14, padding: 13)
                        }

                        VStack(alignment: .leading, spacing: 9) {
                            XiaoyaSectionHeader(title: "大饼装扮衣橱", symbol: "tshirt")
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(store.snapshot.outfitCatalog) { outfit in
                                    let isEq = store.snapshot.equippedOutfit == outfit.id
                                    let isUnl = store.snapshot.unlockedOutfits.contains(outfit.id)
                                    let btnLabel = isEq ? "已穿戴" : (isUnl ? "换上" : "\(outfit.ticketCost) 券兑换")
                                    HStack(spacing: 9) {
                                        Image(systemName: XiaoyaCollectionSymbols.outfitSymbol(for: outfit.id))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(isEq ? brandAccent : muted)
                                            .frame(width: 28, height: 28)
                                            .background(
                                                (isEq ? brandAccent : ink).opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            )
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(XiaoyaTextSanitizer.clean(outfit.name))
                                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                .foregroundStyle(ink)
                                            Text(XiaoyaTextSanitizer.clean(outfit.description))
                                                .font(.system(size: 13.5))
                                                .foregroundStyle(muted)
                                                .lineLimit(2)
                                        }
                                        Spacer(minLength: 4)
                                        if isEq {
                                            XiaoyaStatusBadge(text: "已穿戴", symbol: "checkmark", tint: brandAccent)
                                        } else {
                                            Button(btnLabel) {
                                                let res = store.buyOrEquipOutfit(outfit)
                                                if res.equipped {
                                                    dabingPet.applyLittleForestInteraction(
                                                        bondDelta: res.unlockedNow ? 3 : 1,
                                                        moodDelta: 8,
                                                        outfitId: outfit.id
                                                    )
                                                    yardSim.reactEnergyPulse()
                                                }
                                            }
                                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: isUnl, compact: true))
                                        }
                                    }
                                    .padding(10)
                                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(isEq ? brandAccent.opacity(0.28) : XiaoyaPalette.hairline, lineWidth: 1)
                                    )
                                }
                            }
                        }
                        .xiaoyaPaperCard(cornerRadius: 14, padding: 13)
                    }
                }
                .frame(maxHeight: 460)
            }
            .padding(18)
            .frame(width: 660)
            .background(XiaoyaPalette.stagePaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(XiaoyaPalette.whiteHighlight, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
        }
    }
}
