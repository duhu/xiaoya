import AppKit
import SwiftUI

// MARK: - Main Floating Native Little Forest Modal Overlay (2.5D 大饼大院子 + 果园 + 围巾工坊)

@MainActor
struct NativeLittleForestOverlay: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    let accent: Color
    var onOpenFootprints: (() -> Void)? = nil
    var onOpenChineseStudy: (() -> Void)? = nil
    let onClose: () -> Void

    @StateObject private var yardSim = LittleForestYardSim()
    @State private var isFullscreen: Bool = false
    @State private var showBasketStrip: Bool = true
    @State private var showScarfDrawer: Bool = false
    @State private var showWardrobeSheet: Bool = false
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
        }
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

            Button {
                showScarfDrawer = false
                showWardrobeSheet = true
            } label: {
                HStack(spacing: 5) {
                    Text("🎄")
                    Text("奇遇与衣橱")
                        .font(.system(size: 12, weight: .bold))
                    if store.claimableQuestCount > 0 {
                        Text("\(store.claimableQuestCount)")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.red, in: Capsule())
                    }
                }
                .foregroundStyle(Color(red: 0.68, green: 0.14, blue: 0.18))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(red: 0.996, green: 0.918, blue: 0.910), in: Capsule())
            }
            .buttonStyle(.plain)

            if let onOpenFootprints {
                Button(action: onOpenFootprints) {
                    Label("成长看板", systemImage: "chart.bar.doc.horizontal.fill")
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
                    onTapPest: {
                        if let onOpenChineseStudy {
                            onOpenChineseStudy()
                        } else {
                            store.showToast("去小芽语文把错字默写对，就能捉走毛毛虫拿双倍奖励！")
                        }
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

                            if !store.snapshot.activePests.isEmpty {
                                Button {
                                    onOpenChineseStudy?()
                                } label: {
                                    let names = store.snapshot.activePests.prefix(3).map(\.label).joined(separator: "、")
                                    Text("🐛 发现 \(store.snapshot.activePests.count) 只顽固错字虫（\(names)），生长减速 50% · 点此去捉虫 →")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color(red: 0.72, green: 0.14, blue: 0.14))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color(red: 1.0, green: 0.93, blue: 0.91).opacity(0.95), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            } else if store.snapshot.isThirsty {
                                Button {
                                    onOpenChineseStudy?()
                                } label: {
                                    Text("💧 小森林有点渴（已 \(store.snapshot.daysInactive) 天未学习）· 完成一次默写或写字立刻回水 →")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color(red: 0.08, green: 0.36, blue: 0.64))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color(red: 0.90, green: 0.96, blue: 1.0).opacity(0.95), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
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

                        // Bottom-right Fertilizer & Star Feed Dock
                        HStack(spacing: 7) {
                            Button {
                                if store.applyFertilizer() {
                                    yardSim.reactEnergyPulse()
                                    dabingPet.applyLittleForestInteraction(bondDelta: 2, moodDelta: 6)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("🌿")
                                    Text("撒肥料 \(store.snapshot.fertilizerBalance) 袋 (+\(store.fertilizerEnergy))")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    store.snapshot.fertilizerBalance > 0
                                        ? greenDeep
                                        : Color.gray.opacity(0.45),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(store.snapshot.fertilizerBalance < 1)

                            if store.totalSeedCount > 0 {
                                Button {
                                    showWardrobeSheet = true
                                } label: {
                                    Text("🌱 稀有树苗 ×\(store.totalSeedCount)")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(Color(red: 0.78, green: 0.16, blue: 0.22), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("小星星 \(store.snapshot.starBalance)")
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
                                    Text("用 1 颗 (+\(LittleForestStore.energyPerStar))")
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
        let title = unlocked ? sp.fruitName : (sp.id == "christmas" ? "稀有圣诞树" : (sp.rare ? "稀有星光果" : "神秘果树"))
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
                        if store.applyFertilizer(toTreeId: tree.id) {
                            yardSim.reactEnergyPulse()
                        }
                    } label: {
                        Label("撒肥料 (+\(store.fertilizerEnergy))", systemImage: "leaf.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                store.snapshot.fertilizerBalance > 0 ? greenDeep : Color.gray.opacity(0.45),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.snapshot.fertilizerBalance < 1)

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

    private var wardrobeAndQuestsDialog: some View {
        ZStack {
            Color.black.opacity(0.28)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .onTapGesture { showWardrobeSheet = false }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("🎄 奇遇任务 · 大饼衣橱 · 稀有树苗")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ink)
                        Text("认真默写、写字赚取肥料与装扮礼券，给大饼换装、种出圣诞星愿树！")
                            .font(.system(size: 11.5))
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        hudChip("🌿 肥料 \(store.snapshot.fertilizerBalance)", bg: Color(red: 0.88, green: 0.96, blue: 0.91), fg: greenDeep)
                        hudChip("🎟️ 礼券 \(store.snapshot.outfitTickets)", bg: Color(red: 0.996, green: 0.95, blue: 0.84), fg: Color(red: 0.65, green: 0.34, blue: 0.04))
                    }
                    Button {
                        showWardrobeSheet = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(muted)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // 1. Seasonal Campaigns & Quests
                        ForEach(store.snapshot.campaigns.filter(\.isActive)) { camp in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(camp.title)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(Color(red: 0.72, green: 0.14, blue: 0.18))
                                    Spacer()
                                    Text("\(camp.startDate) ~ \(camp.endDate)")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(muted)
                                }
                                if !camp.subtitle.isEmpty {
                                    Text(camp.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(muted)
                                }
                                ForEach(camp.quests) { q in
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(q.title)
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundStyle(ink)
                                            Text(q.description)
                                                .font(.system(size: 11))
                                                .foregroundStyle(muted)
                                            ProgressView(value: Double(min(q.currentValue, q.targetValue)), total: Double(max(1, q.targetValue)))
                                                .tint(q.completed ? greenDeep : Color(red: 0.85, green: 0.24, blue: 0.22))
                                        }
                                        Spacer()
                                        if q.claimed {
                                            Text("已领取 ✓")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(muted)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(Color.primary.opacity(0.06), in: Capsule())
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
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(Color(red: 0.84, green: 0.16, blue: 0.20), in: Capsule())
                                        } else {
                                            Text("\(q.currentValue)/\(q.targetValue)")
                                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(ink)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(Color.white.opacity(0.8), in: Capsule())
                                        }
                                    }
                                    .padding(10)
                                    .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                            .padding(12)
                            .background(Color(red: 0.996, green: 0.953, blue: 0.945), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        // 2. Rare Tree Seed Inventory
                        if !store.snapshot.seedInventory.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("🌱 稀有树苗背包")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(ink)
                                ForEach(Array(store.snapshot.seedInventory.keys.sorted()), id: \.self) { spId in
                                    let cnt = store.snapshot.seedInventory[spId] ?? 0
                                    if cnt > 0 {
                                        let sp = ForestTreeSpecies.resolve(spId)
                                        HStack {
                                            Text(sp.emoji).font(.system(size: 22))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(sp.name)树苗 ×\(cnt)")
                                                    .font(.system(size: 12.5, weight: .bold))
                                                    .foregroundStyle(ink)
                                                Text("种进小森林立刻开启 6 阶段成长！")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(muted)
                                            }
                                            Spacer()
                                            Button("种进小森林") {
                                                if store.plantSeed(speciesId: spId) != nil {
                                                    yardSim.reactEnergyPulse()
                                                    showWardrobeSheet = false
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(greenDeep, in: Capsule())
                                        }
                                        .padding(10)
                                        .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                }
                            }
                        }

                        // 3. Dabing Wardrobe
                        VStack(alignment: .leading, spacing: 8) {
                            Text("👗 大饼装扮衣橱")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(ink)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(store.snapshot.outfitCatalog) { outfit in
                                    let isEq = store.snapshot.equippedOutfit == outfit.id
                                    let isUnl = store.snapshot.unlockedOutfits.contains(outfit.id)
                                    let btnLabel = isEq ? "已穿戴 ✓" : (isUnl ? "换上" : "🎟️ \(outfit.ticketCost) 券兑换")
                                    HStack(spacing: 8) {
                                        Text(outfit.emoji).font(.system(size: 24))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(outfit.name)
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundStyle(ink)
                                            Text(outfit.description)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(muted)
                                                .lineLimit(2)
                                        }
                                        Spacer(minLength: 4)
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
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(isEq ? .white : (isUnl ? greenDeep : Color(red: 0.65, green: 0.34, blue: 0.04)))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            isEq ? greenDeep : (isUnl ? Color(red: 0.88, green: 0.96, blue: 0.91) : Color(red: 0.996, green: 0.95, blue: 0.84)),
                                            in: Capsule()
                                        )
                                    }
                                    .padding(10)
                                    .background(Color.white.opacity(0.80), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 460)
            }
            .padding(18)
            .frame(width: 660)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.75), lineWidth: 1.2))
            .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        }
    }
}
