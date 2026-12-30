import AppKit
import SwiftUI

// Test the live world position on mouse-down. The pet can move under a stationary pointer.
// Returning nil for every other event keeps the canvas tap, pan and neighbouring controls intact.
private struct YardDogSecondaryClick: NSViewRepresentable {
    let sim: LittleForestYardSim
    let onClick: () -> Void

    final class HitView: NSView {
        weak var sim: LittleForestYardSim?
        var onClick: (() -> Void)?
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let sim, let event = NSApp.currentEvent,
                  event.window === window, event.type == .rightMouseDown else { return nil }
            let local = convert(point, from: superview)
            guard visibleRect.contains(local) else { return nil }
            let world = sim.screenToWorld(local, viewSize: bounds.size)
            return sim.hitsDabing(at: world) ? self : nil
        }

        override func rightMouseDown(with event: NSEvent) {
            onClick?()
        }
    }

    func makeNSView(context: Context) -> HitView { HitView() }

    func updateNSView(_ view: HitView, context: Context) {
        view.sim = sim
        view.onClick = onClick
    }
}

// MARK: - 2.5D Interactive Painterly Dabing Courtyard Canvas View

struct LittleForestYardCanvasView: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    @ObservedObject var sim: LittleForestYardSim
    @ObservedObject private var assetCache = ForestPainterlyAssetCache.shared
    @ObservedObject private var seasonalTheme = XiaoyaSeasonalTheme.shared
    let onTapRipeFruit: (ForestFruitInstance) -> Void
    let onTapFallenSeed: (ForestFruitInstance) -> Void
    let onTapTree: (ForestTreeInstance) -> Void
    var onTapPest: (() -> Void)? = nil
    var onRightClickDog: (() -> Void)? = nil
    let onDismissDrawers: () -> Void

    @State private var lastDragTranslation: CGSize = .zero

    var body: some View {
        let _ = assetCache.revision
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
                    let tod = ForestTimeOfDay.resolve(sim.skyAtmosphere)
                    _ = assetCache.sceneAssets(for: tod)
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
                    // SwiftUI can report an unhandled secondary click as a tap on macOS.
                    guard NSApp.currentEvent?.type != .rightMouseUp else { return }
                    onDismissDrawers()
                    handleTap(at: location, viewSize: geo.size)
                }
                .overlay {
                    if let onRightClickDog, !dabingPet.isTransitioningForest {
                        YardDogSecondaryClick(sim: sim, onClick: onRightClickDog)
                    }
                }
                .accessibilityHint("点一下大饼摸摸它，右键打开互动菜单，拖动草地可逛小院。")
            }
        }
    }

    private func publishYardAnchor(frameInRoot: CGRect, size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        let localX = (sim.dogX - sim.camX) * sim.zoom + Double(size.width) * 0.5
        let localY = (sim.dogFootY - sim.camY) * sim.zoom + Double(size.height) * 0.5
        let rootPt = CGPoint(
            x: frameInRoot.minX + CGFloat(localX),
            y: frameInRoot.minY + CGFloat(localY)
        )
        dabingPet.updateForestAnchor(footPointInRoot: rootPt, scale: sim.dogScale * sim.zoom)
    }

    private func handleTap(at screenPt: CGPoint, viewSize: CGSize) {
        let wp = sim.screenToWorld(screenPt, viewSize: viewSize)

        // 1. Tap Dabing
        if !dabingPet.isTransitioningForest && sim.hitsDabing(at: wp) {
            sim.reactPetted()
            store.petDabingInYard()
            dabingPet.applyLittleForestInteraction(bondDelta: 1, moodDelta: 4)
            dabingPet.performHaptic(.alignment)
            return
        }

        // 1.5 Tap Caterpillar Pest on Primary Tree -> jump to Chinese Study
        if !store.snapshot.activePests.isEmpty,
           let primary = store.snapshot.trees.first(where: \.isPrimary) ?? store.snapshot.trees.first {
            let pos = ForestYardGeometry.treeSlotPosition(primary.slot)
            let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
            let pestWorldX = pos.x + 48 * sc
            let pestWorldY = pos.y + (pos.potted ? -168 : -112) * sc
            if hypot(Double(wp.x) - pestWorldX, Double(wp.y) - pestWorldY) <= 58 * sc {
                onTapPest?()
                return
            }
        }

        let treesFrontToBack = store.snapshot.trees.sorted {
            ForestYardGeometry.treeSlotPosition($0.slot).y > ForestYardGeometry.treeSlotPosition($1.slot).y
        }

        // 2. Tap Ripe Fruit (front-to-back matching draw order)
        for tree in treesFrontToBack {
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

        // 3.5 Tap Any Tree -> open 6-stage tree growth inspector (front-to-back matching draw order)
        for tree in treesFrontToBack {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
            if hypot(Double(wp.x) - pos.x, Double(wp.y) - (pos.y - 72 * sc)) <= 72 * sc {
                onTapTree(tree)
                return
            }
        }

        // 4. Tap Food Dish, Cushion, Seasonal Stage Prop, or Zone 5 Interactive Props
        let festival = seasonalTheme.activeFestival
        if festival != .none {
            let sm = ForestYardGeometry.festiveStageSpot
            let smSc = ForestYardGeometry.depthScale(y: Double(sm.y))
            if hypot(Double(wp.x) - Double(sm.x), Double(wp.y) - (Double(sm.y) - 42 * smSc)) <= 58 * smSc {
                switch festival {
                case .christmas:
                    sim.triggerSnowmanWobble()
                    dabingPet.performHaptic(.alignment)
                    if let chime = NSSound(named: NSSound.Name("Glass")) {
                        chime.volume = 0.28
                        chime.play()
                    }
                    let lines = [
                        "小雪人抖了抖身上的雪花，祝你圣诞快乐！",
                        "叮叮当！小雪人悄悄给你送来一点冬日好运～",
                        "小雪人围着暖红围巾，陪你和大饼一起长大！"
                    ]
                    store.showToast(lines.randomElement() ?? lines[0])
                case .newYear:
                    sim.launchFireworkVolley(fromWorldX: Double(sm.x), y: Double(sm.y), count: 3, releaseLantern: true)
                    dabingPet.performHaptic(.levelChange)
                    if let chime = NSSound(named: NSSound.Name("Hero")) {
                        chime.volume = 0.30
                        chime.play()
                    }
                    let lines = [
                        "砰！跨年星愿烟花升空啦，祝你新的一年闪闪发光！",
                        "2027 新岁启程！大饼和小森林陪你一起收获满满！",
                        "金色礼花绽放！元旦快乐，每天都要元气满满～"
                    ]
                    store.showToast(lines.randomElement() ?? lines[0])
                case .springFestival:
                    sim.triggerSpringDrumBeat()
                    dabingPet.performHaptic(.levelChange)
                    if let chime = NSSound(named: NSSound.Name("Hero")) {
                        chime.volume = 0.30
                        chime.play()
                    }
                    let lines = [
                        "咚咚锵！敲响新春福鼓，祝你新的一年大吉大利、学业棒棒！",
                        "红灯笼高高挂，福鼓一响，好运和好成绩全都来报到！",
                        "过年好呀！大饼摇头晃脑祝你新春快乐、万事顺意！"
                    ]
                    store.showToast(lines.randomElement() ?? lines[0])
                case .none:
                    break
                }
                return
            }
        }

        // 4b. Zone 5: Interactive Wish Wind Chime Rack
        let chimeSpot = ForestYardGeometry.windChimeRackSpot
        let chimeSc = ForestYardGeometry.depthScale(y: Double(chimeSpot.y))
        if hypot(Double(wp.x) - Double(chimeSpot.x), Double(wp.y) - (Double(chimeSpot.y) - 52 * chimeSc)) <= 56 * chimeSc {
            sim.triggerWindChime()
            dabingPet.performHaptic(.alignment)
            if let chime = NSSound(named: NSSound.Name("Glass")) {
                chime.volume = 0.28
                chime.play()
            }
            let chimeLines: [String] = festival == .springFestival
                ? [
                    "叮咚～风铃带着红绸福签轻轻摇晃：新岁平安喜乐！",
                    "清脆风铃响起，把你的新春心愿吹向漫天红梅～",
                    "福签微晃：认真坚持的每一天，都会开出最美的花！"
                ]
                : (festival == .newYear
                    ? [
                        "叮咚～跨年许愿风铃响起，祝你新的一年万事可期！",
                        "微风吹动星愿风铃，把你的 2027 新年目标记下来啦～",
                    ]
                    : [
                        "叮咚～清风拂过梅亭风铃，带来满满好心情！",
                        "许愿风铃轻轻摇晃，今天的专注也会顺顺利利～",
                        "风铃叮咚作响，大饼在亭边摇尾巴听得好开心！"
                    ])
            store.showToast(chimeLines.randomElement() ?? chimeLines[0])
            return
        }

        // 4c. Zone 5: Interactive Starlight Firework & Sky Lantern Terrace Stand
        let fwSpot = ForestYardGeometry.fireworkStandSpot
        let fwSc = ForestYardGeometry.depthScale(y: Double(fwSpot.y))
        if hypot(Double(wp.x) - Double(fwSpot.x), Double(wp.y) - (Double(fwSpot.y) - 34 * fwSc)) <= 56 * fwSc {
            sim.launchFireworkVolley(fromWorldX: Double(fwSpot.x), y: Double(fwSpot.y), count: 3, releaseLantern: true)
            dabingPet.performHaptic(.levelChange)
            if let chime = NSSound(named: NSSound.Name("Hero")) {
                chime.volume = 0.28
                chime.play()
            }
            let fwLines = [
                "嗖——星愿烟花在梅亭上空绽放啦，还有一盏许愿灯冉冉升空！",
                "漫天礼花为你点亮！快和大饼一起许个愿望吧～",
                "烟花升空，孔明灯飘向远山，今晚的小森林格外浪漫！"
            ]
            store.showToast(fwLines.randomElement() ?? fwLines[0])
            return
        }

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

    // MARK: - Master 2.5D Painterly Courtyard Renderer

    private func drawYardScene(ctx rawCtx: GraphicsContext, size: CGSize, timeSec: Double) {
        let vw = size.width
        let vh = size.height
        let tod = ForestTimeOfDay.resolve(sim.skyAtmosphere)
        let palette = ForestPainterlyPalette.forTimeOfDay(tod)
        let assets = assetCache.sceneAssets(for: tod)
        let festival = seasonalTheme.activeFestival

        // 1. Painterly Sky, Double Radial Sun Glow / Night Sky, Volumetric Cumulus Clouds & 3-Layer Parallax Mountains
        drawSkyAndHills(in: rawCtx, size: size, timeSec: timeSec, tod: tod, palette: palette, assets: assets, festival: festival)

        // World-space transformed context
        var wCtx = rawCtx
        wCtx.translateBy(x: vw * 0.5, y: vh * 0.5)
        wCtx.scaleBy(x: sim.zoom, y: sim.zoom)
        wCtx.translateBy(x: -sim.camX, y: -sim.camY)

        drawCourtyardGround(in: wCtx, viewSize: size, timeSec: timeSec, tod: tod, palette: palette, assets: assets, festival: festival)
        drawPicnicMat(in: wCtx, x: 1045, y: 848, palette: palette)
        drawLotusPond(in: wCtx, x: 1235, y: 835, timeSec: timeSec, tod: tod, palette: palette)
        drawAnimatedWildflowerAccents(in: wCtx, timeSec: timeSec, tod: tod, palette: palette)
        drawFallenTreePetals(in: wCtx)
        drawCushion(in: wCtx, x: Double(ForestYardGeometry.cushionSpot.x), y: Double(ForestYardGeometry.cushionSpot.y), palette: palette)

        // Tree growth celebratory ground rings
        for ring in sim.growthRings {
            let p = ring.life / ring.maxLife
            let sc = ForestYardGeometry.depthScale(y: ring.y)
            let rx = (32 + p * (ring.leveledUp ? 112 : 76)) * sc
            let ry = (14 + p * (ring.leveledUp ? 44 : 30)) * sc
            let col = ring.leveledUp
                ? Color(red: 0.96, green: 0.74, blue: 0.24)
                : Color(red: 0.22, green: 0.72, blue: 0.44)
            wCtx.stroke(
                Path(ellipseIn: CGRect(x: ring.x - rx, y: ring.y - ry, width: rx * 2, height: ry * 2)),
                with: .color(col.opacity((1 - p) * 0.78)),
                lineWidth: ring.leveledUp ? 3.2 : 2.2
            )
        }

        // Depth-sorted entities (back-to-front by footY)
        struct DrawEntry {
            let footY: Double
            let draw: (GraphicsContext) -> Void
        }
        let bridgeX = ForestPainterlyAssetCache.streamCenterX(worldY: 668)
        let pavSpot = ForestYardGeometry.pavilionSpot
        let chimeSpot = ForestYardGeometry.windChimeRackSpot
        let fwSpot = ForestYardGeometry.fireworkStandSpot
        var queue: [DrawEntry] = [
            DrawEntry(footY: 468) { drawWindmill(in: $0, x: 485, y: 468, timeSec: timeSec, tod: tod, palette: palette) },
            DrawEntry(footY: 525) { drawDoghouse(in: $0, x: 345, y: 525, timeSec: timeSec, tod: tod, palette: palette, festival: festival) },
            DrawEntry(footY: 588) { drawSignpost(in: $0, x: 1455, y: 588, title: "阳光果坡", tod: tod, palette: palette) },
            DrawEntry(footY: 616) { drawSignpost(in: $0, x: bridgeX - 118, y: 616, title: "晴空花原", tod: tod, palette: palette) },
            DrawEntry(footY: 608) { drawSignpost(in: $0, x: 3155, y: 608, title: "梅亭星畔", tod: tod, palette: palette) },
            DrawEntry(footY: 745) { drawFoodDish(in: $0, x: 255, y: 745, palette: palette) },
            DrawEntry(footY: 795) { drawToyBasket(in: $0, x: 455, y: 795, palette: palette) },
            DrawEntry(footY: 765) { drawSideTable(in: $0, x: 635, y: 765, palette: palette) },
            DrawEntry(footY: 495) { drawGardenBench(in: $0, x: 960, y: 495, tod: tod, palette: palette) },
            DrawEntry(footY: 785) { drawBirdbath(in: $0, x: 1755, y: 785, tod: tod, palette: palette) },
            DrawEntry(footY: 562) { drawGardenLantern(in: $0, x: 938, y: 562, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 0.0, palette: palette, festival: festival) },
            DrawEntry(footY: 752) { drawGardenLantern(in: $0, x: 956, y: 752, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 1.4, palette: palette, festival: festival) },
            DrawEntry(footY: 566) { drawGardenLantern(in: $0, x: 1304, y: 566, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 2.6, palette: palette, festival: festival) },
            DrawEntry(footY: 726) { drawGardenLantern(in: $0, x: 1396, y: 726, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 3.8, palette: palette, festival: festival) },
            DrawEntry(footY: 630) { drawGardenLantern(in: $0, x: bridgeX - 78, y: 630, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 1.9, palette: palette, festival: festival) },
            DrawEntry(footY: 696) { drawGardenLantern(in: $0, x: bridgeX + 82, y: 696, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 4.3, palette: palette, festival: festival) },
            // Zone 5: 梅亭星畔 (Bamboo, Winter Red Plum Trees, Viewing Pavilion, Wind Chime Rack, Starlight Firework Terrace)
            DrawEntry(footY: 488) { drawBambooCluster(in: $0, x: 3405, y: 488, timeSec: timeSec, tod: tod, seed: 11) },
            DrawEntry(footY: 496) { drawBambooCluster(in: $0, x: 3792, y: 496, timeSec: timeSec, tod: tod, seed: 29) },
            DrawEntry(footY: 522) { drawWinterPlumTree(in: $0, x: 3452, y: 522, timeSec: timeSec, tod: tod, palette: palette, flip: false, festival: festival) },
            DrawEntry(footY: 530) { drawWinterPlumTree(in: $0, x: 3748, y: 530, timeSec: timeSec, tod: tod, palette: palette, flip: true, festival: festival) },
            DrawEntry(footY: Double(pavSpot.y)) { drawViewingPavilion(in: $0, x: Double(pavSpot.x), y: Double(pavSpot.y), timeSec: timeSec, tod: tod, palette: palette, festival: festival) },
            DrawEntry(footY: 632) { drawGardenLantern(in: $0, x: 3245, y: 632, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 2.2, palette: palette, festival: festival) },
            DrawEntry(footY: 734) { drawGardenLantern(in: $0, x: 3530, y: 734, lit: tod.isLanternLit || festival == .springFestival, timeSec: timeSec, phase: 5.1, palette: palette, festival: festival) },
            DrawEntry(footY: Double(chimeSpot.y)) { drawWindChimeRack(in: $0, x: Double(chimeSpot.x), y: Double(chimeSpot.y), timeSec: timeSec, tod: tod, palette: palette, festival: festival) },
            DrawEntry(footY: Double(fwSpot.y)) { drawFireworkStand(in: $0, x: Double(fwSpot.x), y: Double(fwSpot.y), timeSec: timeSec, tod: tod, palette: palette, festival: festival) },
            DrawEntry(footY: sim.dogY) { drawYardDabing(in: $0, timeSec: timeSec) },
            DrawEntry(footY: sim.bird.flying ? 9999 : sim.bird.y + 1) { drawBird(in: $0, timeSec: timeSec) },
        ]

        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let ripe = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
            queue.append(DrawEntry(footY: pos.y) { drawWorldTree(in: $0, tree: tree, ripeFruits: ripe, timeSec: timeSec, tod: tod, festival: festival) })
        }

        for seed in store.snapshot.fruits where seed.state == .fallen {
            queue.append(DrawEntry(footY: seed.groundY) { drawFallenSeed(in: $0, seed: seed, timeSec: timeSec, palette: palette) })
        }

        let stageSpot = ForestYardGeometry.festiveStageSpot
        switch festival {
        case .christmas:
            queue.append(DrawEntry(footY: Double(stageSpot.y)) {
                drawWinterSnowman(in: $0, x: Double(stageSpot.x), y: Double(stageSpot.y), timeSec: timeSec, tod: tod, palette: palette)
            })
        case .newYear:
            queue.append(DrawEntry(footY: Double(stageSpot.y)) {
                drawNewYearFireworkBox(in: $0, x: Double(stageSpot.x), y: Double(stageSpot.y), timeSec: timeSec, tod: tod, palette: palette)
            })
        case .springFestival:
            queue.append(DrawEntry(footY: Double(stageSpot.y)) {
                drawSpringFestivalDrumAndStall(in: $0, x: Double(stageSpot.x), y: Double(stageSpot.y), timeSec: timeSec, tod: tod, palette: palette)
            })
        case .none:
            break
        }

        if sim.ball.active {
            queue.append(DrawEntry(footY: sim.ball.y) { drawYardBall(in: $0) })
        }

        queue.sort { $0.footY < $1.footY }
        for item in queue {
            item.draw(wCtx)
        }

        // Ambient meadow butterflies, sunlit floating pollen motes, fireflies & dandelion puffs
        drawAmbientWildlife(in: wCtx, timeSec: timeSec, tod: tod, palette: palette)

        // World-space interactive rising sky lanterns & soaring fireworks
        drawWorldSkyLanterns(in: wCtx, timeSec: timeSec)
        drawWorldFireworks(in: wCtx)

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
            case .petal:
                var petCtx = pCtx
                petCtx.translateBy(x: p.x, y: py)
                petCtx.rotate(by: .radians(p.life * 3.8 + p.x * 0.05))
                let rx = p.size * sc * 0.85
                let ry = p.size * sc * 0.45
                petCtx.fill(Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)), with: .color(p.color))
            case .dust, .crumb:
                let r = p.size * sc
                pCtx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: py - r, width: r * 2, height: r * 2)), with: .color(p.color))
            case .snow:
                drawVectorSnowflake(in: pCtx, x: p.x, y: py, radius: p.size * sc * 0.72, rotation: p.life * 2.2, color: p.color)
            }
        }

        switch festival {
        case .christmas:
            drawChristmasSnowfall(in: rawCtx, size: size, timeSec: timeSec, tod: tod)
        case .newYear:
            drawNewYearSparkleConfetti(in: rawCtx, size: size, timeSec: timeSec, tod: tod)
        case .springFestival:
            drawSpringBlossomAndLanternDrift(in: rawCtx, size: size, timeSec: timeSec, tod: tod)
        case .none:
            break
        }

        // 2. HUD-Safe Bottom-Edge Foreground Grass Framing Strip (taller in left/right corners, subtle in middle)
        if let fgImg = assets?.foregroundStrip {
            let fgH: CGFloat = 68
            rawCtx.draw(
                Image(decorative: fgImg, scale: 1.0),
                in: CGRect(x: 0, y: vh - fgH + 4, width: vw, height: fgH)
            )
        }

        // 3. Subtle Storybook Paper Grain Finish
        let grainImg = assetCache.paperGrain()
        var grainCtx = rawCtx
        grainCtx.opacity = 0.32
        grainCtx.fill(
            Path(CGRect(x: 0, y: 0, width: vw, height: vh)),
            with: .tiledImage(Image(decorative: grainImg, scale: 1.0), sourceRect: CGRect(x: 0, y: 0, width: 1, height: 1))
        )

        // 4. Parabolic flying picked fruits arching into bottom fruit basket
        for ff in sim.flyingFruits {
            let p = min(1.0, ff.life / ff.maxLife)
            let ease = 1 - pow(1 - p, 2.4)
            let startScreenX = (ff.startX - sim.camX) * sim.zoom + Double(vw) * 0.5
            let startScreenY = (ff.startY - sim.camY) * sim.zoom + Double(vh) * 0.5
            let endScreenX = Double(vw) * 0.44
            let endScreenY = Double(vh) - 18.0
            let fx = startScreenX + (endScreenX - startScreenX) * ease
            let fy = startScreenY + (endScreenY - startScreenY) * ease - sin(p * .pi) * 110.0
            let fruitR = CGFloat((14.5 - p * 4.5) * max(0.75, sim.zoom))
            var fCtx = rawCtx
            fCtx.opacity = p < 0.82 ? 1.0 : max(0, (1.0 - p) / 0.18)
            ForestTreeRenderer.drawFruitGlyph(
                in: fCtx,
                x: CGFloat(fx),
                y: CGFloat(fy),
                r: fruitR,
                species: ff.species,
                rotation: p * 1.4,
                glow: 0.9
            )
        }

        // 5. Bottom-right 4-Zone Minimap
        drawMinimap(in: rawCtx, viewSize: size, palette: palette)
    }

    // MARK: - Sky, Celestial Bodies, Volumetric Clouds & 3-Layer Parallax Mountains

    private func drawSkyAndHills(
        in rawCtx: GraphicsContext,
        size: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        assets: ForestPainterlyAssetCache.SceneAssets?,
        festival: XiaoyaActiveFestival
    ) {
        let vw = size.width
        let vh = size.height

        let skyStops = palette.skyStops.map { Gradient.Stop(color: $0.1.swiftUIColor, location: $0.0) }
        rawCtx.fill(
            Path(CGRect(x: 0, y: 0, width: vw, height: vh)),
            with: .linearGradient(Gradient(stops: skyStops), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: vh * 0.64))
        )

        if tod == .night {
            let moonX = vw * 0.78 - CGFloat(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.045
            let moonY = vh * 0.17
            // Crisp twinkling stars
            let starPts: [(CGFloat, CGFloat, CGFloat, Double)] = [
                (0.08, 0.09, 1.9, 0.2), (0.16, 0.15, 1.4, 1.1), (0.25, 0.08, 2.2, 2.3),
                (0.36, 0.14, 1.6, 0.7), (0.47, 0.09, 2.0, 1.9), (0.58, 0.17, 1.5, 3.1),
                (0.67, 0.09, 1.8, 2.6), (0.74, 0.13, 1.4, 0.9), (0.88, 0.14, 1.8, 0.4),
                (0.94, 0.08, 1.5, 1.5), (0.41, 0.21, 1.3, 2.8), (0.13, 0.23, 1.3, 1.7),
                (0.52, 0.22, 1.4, 0.5), (0.83, 0.22, 1.2, 2.1),
            ]
            for (sx, sy, r, ph) in starPts {
                let tw = 0.48 + 0.52 * (0.5 + 0.5 * sin(timeSec * 2.1 + ph))
                rawCtx.fill(Path(ellipseIn: CGRect(x: vw * sx - r, y: vh * sy - r, width: r * 2, height: r * 2)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(tw)))
            }
            // Occasional gentle shooting star across the upper night sky
            let meteorCycle = timeSec.truncatingRemainder(dividingBy: 18.0)
            if meteorCycle < 0.85 {
                let mp = meteorCycle / 0.85
                let mx = vw * (0.22 + CGFloat(mp) * 0.28)
                let my = vh * (0.07 + CGFloat(mp) * 0.11)
                let alpha = sin(mp * .pi) * 0.82
                var streak = Path()
                streak.move(to: CGPoint(x: mx, y: my))
                streak.addLine(to: CGPoint(x: mx - 48, y: my - 19))
                rawCtx.stroke(
                    streak,
                    with: .linearGradient(Gradient(colors: [Color(red: 1.0, green: 0.98, blue: 0.88).opacity(alpha), Color.clear]), startPoint: CGPoint(x: mx, y: my), endPoint: CGPoint(x: mx - 48, y: my - 19)),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
            }
            // Double soft moon halo + crisp geometric crescent moon
            let outerStops = palette.sunOuterGlow.map { Gradient.Stop(color: $0.1.swiftUIColor, location: $0.0) }
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: moonX - 150, y: moonY - 150, width: 300, height: 300)),
                with: .radialGradient(Gradient(stops: outerStops), center: CGPoint(x: moonX, y: moonY), startRadius: 8, endRadius: 150)
            )
            var crescent = Path()
            let mr: CGFloat = 20
            let startDeg: Double = 48
            let endDeg: Double = 236
            crescent.addArc(
                center: CGPoint(x: moonX, y: moonY),
                radius: mr,
                startAngle: .degrees(startDeg),
                endAngle: .degrees(endDeg),
                clockwise: false
            )
            crescent.addQuadCurve(
                to: CGPoint(
                    x: moonX + mr * CGFloat(cos(startDeg * .pi / 180.0)),
                    y: moonY + mr * CGFloat(sin(startDeg * .pi / 180.0))
                ),
                control: CGPoint(x: moonX - 11, y: moonY + 10)
            )
            crescent.closeSubpath()
            rawCtx.fill(crescent, with: .color(palette.sunDisc.swiftUIColor))
        } else {
            // Warm upper-left sun matching tree crown sunlight direction
            let sunX = vw * 0.22 - CGFloat(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.045
            let sunY = vh * (tod == .sunset ? 0.24 : 0.16)
            let outerR = max(240, min(380, vw * 0.28))
            let innerR = max(92, min(140, vw * 0.10))
            let outerStops = palette.sunOuterGlow.map { Gradient.Stop(color: $0.1.swiftUIColor, location: $0.0) }
            let innerStops = palette.sunInnerGlow.map { Gradient.Stop(color: $0.1.swiftUIColor, location: $0.0) }
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: sunX - outerR, y: sunY - outerR, width: outerR * 2, height: outerR * 2)),
                with: .radialGradient(Gradient(stops: outerStops), center: CGPoint(x: sunX, y: sunY), startRadius: 6, endRadius: outerR)
            )
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: sunX - innerR, y: sunY - innerR, width: innerR * 2, height: innerR * 2)),
                with: .radialGradient(Gradient(stops: innerStops), center: CGPoint(x: sunX, y: sunY), startRadius: 4, endRadius: innerR)
            )
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: sunX - 24, y: sunY - 24, width: 48, height: 48)),
                with: .color(palette.sunDisc.swiftUIColor)
            )
            // Subtle diagonal sunbeam fanning toward the lower-right meadow
            var beam = Path()
            beam.move(to: CGPoint(x: sunX - 24, y: sunY + 16))
            beam.addLine(to: CGPoint(x: sunX + 52, y: sunY + 12))
            beam.addLine(to: CGPoint(x: sunX + 320, y: vh * 0.64))
            beam.addLine(to: CGPoint(x: sunX + 160, y: vh * 0.64))
            beam.closeSubpath()
            rawCtx.fill(
                beam,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(tod == .sunset ? 0.16 : 0.14), Color.clear]),
                    startPoint: CGPoint(x: sunX, y: sunY),
                    endPoint: CGPoint(x: sunX + 240, y: vh * 0.64)
                )
            )
        }

        // Drifting painterly cumulus cloud sprites
        if let clouds = assets?.clouds, !clouds.isEmpty {
            let specs: [(baseX: CGFloat, yFrac: CGFloat, w: CGFloat, h: CGFloat, speed: Double, idx: Int)] = [
                (140, 0.11, 290, 145, 5.2, 0),
                (540, 0.18, 225, 112, 3.8, 1),
                (940, 0.09, 320, 158, 4.6, 2),
                (1380, 0.17, 250, 125, 3.3, 3),
                (1800, 0.10, 300, 150, 4.9, 4),
                (2240, 0.16, 235, 118, 4.1, 5),
            ]
            let span = max(2580, vw + 720)
            var cCtx = rawCtx
            cCtx.opacity = Double(palette.cloudAlphaScale)
            for sp in specs {
                let rawX = sp.baseX + CGFloat(timeSec * sp.speed) - CGFloat(sim.camX * 0.11)
                let wrapped = ((rawX.truncatingRemainder(dividingBy: span)) + span).truncatingRemainder(dividingBy: span) - 340
                let cy = vh * sp.yFrac
                cCtx.draw(
                    Image(decorative: clouds[sp.idx % clouds.count], scale: 1.0),
                    in: CGRect(x: wrapped, y: cy - sp.h * 0.42, width: sp.w, height: sp.h)
                )
            }
        } else {
            // Instant lightweight fallback while offscreen clouds finish baking (~100ms on first launch)
            let cShift = CGFloat(-sim.camX * 0.12 + sin(timeSec * 0.12) * 14)
            let fill = palette.cloudHighlight.withAlpha(0.85 * palette.cloudAlphaScale).swiftUIColor
            for (bx, yf, r) in [(220.0, 0.16, 30.0), (640.0, 0.13, 25.0), (1080.0, 0.18, 32.0), (1520.0, 0.14, 27.0)] {
                let cx = CGFloat(bx) + cShift
                let cy = vh * CGFloat(yf)
                let cr = CGFloat(r)
                rawCtx.fill(Path(ellipseIn: CGRect(x: cx - cr * 1.6, y: cy - cr * 0.65, width: cr * 3.2, height: cr * 1.4)), with: .color(fill))
                rawCtx.fill(Path(ellipseIn: CGRect(x: cx - cr * 0.85, y: cy - cr * 1.15, width: cr * 1.75, height: cr * 1.45)), with: .color(fill))
            }
        }

        // Distant gliding V-winged birds across the clear sky
        if tod != .night {
            drawDistantBirds(in: rawCtx, size: size, timeSec: timeSec, palette: palette)
        }

        // Ambient celebratory distant sky fireworks above the mountains during New Year & Spring Festival
        if festival == .newYear || festival == .springFestival {
            drawAmbientDistantFireworks(in: rawCtx, size: size, timeSec: timeSec, tod: tod, festival: festival)
        }

        // 3 independent parallax mountain & treeline strips aligned to world horizon y ≈ 414
        let horizonY = CGFloat((414.0 - sim.camY) * sim.zoom) + vh * 0.5
        let stripScale = CGFloat(max(0.88, min(1.22, sim.zoom)))

        if let assets {
            drawTiledStrip(
                in: rawCtx,
                image: assets.farMountainStrip,
                viewWidth: vw,
                stripWidth: 1800 * stripScale,
                stripHeight: 260 * stripScale,
                bottomY: horizonY + 34 * stripScale,
                offsetX: -CGFloat(sim.camX * 0.10)
            )
            drawTiledStrip(
                in: rawCtx,
                image: assets.midMountainStrip,
                viewWidth: vw,
                stripWidth: 1800 * stripScale,
                stripHeight: 240 * stripScale,
                bottomY: horizonY + 26 * stripScale,
                offsetX: -CGFloat(sim.camX * 0.19)
            )
            drawTiledStrip(
                in: rawCtx,
                image: assets.nearMountainStrip,
                viewWidth: vw,
                stripWidth: 1800 * stripScale,
                stripHeight: 220 * stripScale,
                bottomY: horizonY + 22 * stripScale,
                offsetX: -CGFloat(sim.camX * 0.30)
            )
        } else {
            // Instant smooth hill fallback while strips bake
            let farRect = CGRect(x: 0, y: horizonY - 120, width: vw, height: 150)
            rawCtx.fill(
                Path(farRect),
                with: .linearGradient(
                    Gradient(colors: [palette.farMountain.0.swiftUIColor, palette.nearMountain.1.swiftUIColor]),
                    startPoint: CGPoint(x: 0, y: horizonY - 120),
                    endPoint: CGPoint(x: 0, y: horizonY + 30)
                )
            )
        }

        // Soft valley atmospheric mist band right above the meadow horizon
        rawCtx.fill(
            Path(CGRect(x: 0, y: horizonY - 40, width: vw, height: 54)),
            with: .linearGradient(
                Gradient(colors: [Color.clear, palette.mistTint.swiftUIColor, Color.clear]),
                startPoint: CGPoint(x: 0, y: horizonY - 40),
                endPoint: CGPoint(x: 0, y: horizonY + 14)
            )
        )
    }

    private func drawTiledStrip(
        in ctx: GraphicsContext,
        image: CGImage,
        viewWidth: CGFloat,
        stripWidth: CGFloat,
        stripHeight: CGFloat,
        bottomY: CGFloat,
        offsetX: CGFloat
    ) {
        guard stripWidth > 10 else { return }
        let mod = ((offsetX.truncatingRemainder(dividingBy: stripWidth)) + stripWidth).truncatingRemainder(dividingBy: stripWidth)
        var x = mod - stripWidth
        let topY = bottomY - stripHeight
        let swiftUIImg = Image(decorative: image, scale: 1.0)
        while x < viewWidth + 4 {
            ctx.draw(swiftUIImg, in: CGRect(x: x, y: topY, width: stripWidth + 1, height: stripHeight))
            x += stripWidth
        }
    }

    private func drawDistantBirds(in ctx: GraphicsContext, size: CGSize, timeSec: Double, palette: ForestPainterlyPalette) {
        let vw = size.width
        let vh = size.height
        let birdSpecs: [(seedX: Double, yFrac: CGFloat, speed: Double, wingSpan: CGFloat, phase: Double)] = [
            (0.18, 0.19, 18.0, 9.5, 0.0),
            (0.21, 0.21, 17.5, 7.5, 0.9),
            (0.62, 0.15, 22.0, 8.5, 2.1),
            (0.65, 0.17, 21.0, 6.8, 3.0),
            (0.84, 0.23, 16.0, 7.2, 4.2),
        ]
        let span = Double(vw) + 280.0
        let strokeCol = palette.birdStroke.swiftUIColor
        for b in birdSpecs {
            let rawX = b.seedX * span + timeSec * b.speed - sim.camX * 0.08
            let bx = CGFloat(((rawX.truncatingRemainder(dividingBy: span)) + span).truncatingRemainder(dividingBy: span) - 140.0)
            let by = vh * b.yFrac + CGFloat(sin(timeSec * 0.9 + b.phase) * 7.0)
            let flap = CGFloat(sin(timeSec * 4.8 + b.phase) * 3.4)
            var vPath = Path()
            vPath.move(to: CGPoint(x: bx - b.wingSpan, y: by - flap))
            vPath.addQuadCurve(to: CGPoint(x: bx, y: by + 1.5), control: CGPoint(x: bx - b.wingSpan * 0.45, y: by - 3.0 - flap * 0.5))
            vPath.addQuadCurve(to: CGPoint(x: bx + b.wingSpan, y: by - flap), control: CGPoint(x: bx + b.wingSpan * 0.45, y: by - 3.0 - flap * 0.5))
            ctx.stroke(vPath, with: .color(strokeCol), style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: - Painterly Courtyard Meadow, Zone 4 Brook & Wooden Footbridge

    private func drawCourtyardGround(
        in ctx: GraphicsContext,
        viewSize: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        assets: ForestPainterlyAssetCache.SceneAssets?,
        festival: XiaoyaActiveFestival
    ) {
        let halfVisibleW = (Double(viewSize.width) * 0.5) / max(0.35, sim.zoom) + 220.0
        let visMinX = sim.camX - halfVisibleW
        let visMaxX = sim.camX + halfVisibleW

        // 1. Pre-baked meadow panorama, including wildflower clusters and the brook.
        if let tiles = assets?.meadowTiles, !tiles.isEmpty {
            for tile in tiles {
                let tileMaxX = tile.worldX + tile.worldWidth
                if tileMaxX < visMinX || tile.worldX > visMaxX { continue }
                ctx.draw(
                    Image(decorative: tile.image, scale: 1.0),
                    in: CGRect(x: tile.worldX - 0.5, y: tile.worldY, width: tile.worldWidth + 1.0, height: tile.worldHeight)
                )
            }
        } else {
            let meadowStops = palette.meadowGradient.map { Gradient.Stop(color: $0.1.swiftUIColor, location: $0.0) }
            ctx.fill(
                Path(CGRect(x: -600, y: 412, width: ForestYardGeometry.worldW + 1200, height: 740)),
                with: .linearGradient(
                    Gradient(stops: meadowStops),
                    startPoint: CGPoint(x: 0, y: 412),
                    endPoint: CGPoint(x: 0, y: 980)
                )
            )
        }

        // 2. Animated crystal-clear brook shimmer & arched wooden footbridge spanning the exact stream center
        if visMaxX > 2180 && visMinX < 2520 {
            drawAnimatedBrookShimmer(in: ctx, timeSec: timeSec, palette: palette)
            let bridgeX = ForestPainterlyAssetCache.streamCenterX(worldY: 668)
            drawWoodenFootbridge(in: ctx, centerX: bridgeX, centerY: 668, timeSec: timeSec, tod: tod, palette: palette, festival: festival)
        }

        // A shallow grass-lined bed with the back edge in shade and a lit front lip.
        let usedSlots = Set(store.snapshot.trees.map(\.slot))
        for (idx, sl) in ForestYardGeometry.treeSlots.enumerated() where !usedSlots.contains(idx) && !sl.potted {
            if sl.x + 60 < visMinX || sl.x - 60 > visMaxX { continue }
            var bed = ctx
            bed.translateBy(x: sl.x, y: sl.y)
            let sc = ForestYardGeometry.depthScale(y: sl.y)
            bed.scaleBy(x: sc, y: sc)
            let rim = Path(ellipseIn: CGRect(x: -30, y: -11, width: 60, height: 22))
            let shade = palette.emptyBedStroke.swiftUIColor
            let light = palette.emptyBedFill.withAlpha(0.62).swiftUIColor
            bed.fill(rim, with: .linearGradient(
                Gradient(colors: [shade, palette.emptyBedFill.swiftUIColor, light]),
                startPoint: CGPoint(x: -5, y: -11), endPoint: CGPoint(x: 0, y: 11)
            ))
            bed.stroke(rim, with: .color(shade.opacity(0.58)), lineWidth: 1)
            var lip = Path()
            lip.move(to: CGPoint(x: -27, y: 1))
            lip.addCurve(to: CGPoint(x: 24, y: 4), control1: CGPoint(x: -25, y: 10), control2: CGPoint(x: 10, y: 12))
            bed.stroke(lip, with: .color(light), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            for side in [-1.0, 1.0] {
                var tuft = Path()
                tuft.move(to: CGPoint(x: side * 24, y: 4))
                tuft.addQuadCurve(to: CGPoint(x: side * 20, y: -3), control: CGPoint(x: side * 21, y: 4))
                tuft.addLine(to: CGPoint(x: side * 25, y: 1))
                tuft.addLine(to: CGPoint(x: side * 28, y: -6))
                tuft.addQuadCurve(to: CGPoint(x: side * 26, y: 4), control: CGPoint(x: side * 29, y: 0))
                bed.fill(tuft, with: .color(shade))
            }
        }

        // 5. Cozy segmented picket fence ONLY behind Zone 1 (大饼小院) & Zone 2 (盆栽广场),
        //    leaving Zones 3–5 wide open to the painterly hills, woods & plum grove!
        drawCozyFenceSection(in: ctx, startX: -120, endX: 780, timeSec: timeSec, tod: tod, palette: palette, festival: festival)
        drawCozyFenceSection(in: ctx, startX: 845, endX: 1385, timeSec: timeSec, tod: tod, palette: palette, festival: festival)

        // 5b. Zone 5: 梅亭星畔 warm circular limestone terrace under & in front of the viewing pavilion
        if visMaxX > 3320 && visMinX < 3880 {
            drawStoneTerrace(in: ctx, center: CGPoint(x: 3580, y: 605), radiusX: 178, radiusY: 86, palette: palette)
            if festival == .springFestival || festival == .newYear {
                let haloCol = festival == .springFestival
                    ? Color(red: 1.0, green: 0.84, blue: 0.42).opacity(0.26)
                    : Color(red: 0.99, green: 0.92, blue: 0.56).opacity(0.24)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: 3580 - 110, y: 605 - 50, width: 220, height: 100)),
                    with: .radialGradient(Gradient(colors: [haloCol, .clear]), center: CGPoint(x: 3580, y: 605), startRadius: 8, endRadius: 110)
                )
            }
        }

        // 6. The potted tree sits in the warmest part of the flagstone plaza.
        if visMaxX > 900 && visMinX < 1340 {
            drawStoneTerrace(in: ctx, center: CGPoint(x: 1120, y: 665), radiusX: 196, radiusY: 109, palette: palette)
            ctx.fill(
                Path(ellipseIn: CGRect(x: 1120 - 110, y: 660 - 54, width: 220, height: 108)),
                with: .radialGradient(
                    Gradient(colors: [palette.plazaHalo.swiftUIColor, Color.clear]),
                    center: CGPoint(x: 1120, y: 660),
                    startRadius: 10,
                    endRadius: 110
                )
            )
        }

        // 7. Keep the two bridge landings and the planting beds clear.
        for (i, stone) in Self.steppingStones.enumerated() {
            if stone.x + 40 < visMinX || stone.x - 40 > visMaxX { continue }
            var slab = ctx
            slab.translateBy(x: stone.x, y: stone.y)
            slab.scaleBy(x: stone.radius / 28, y: stone.radius / 28)
            let shape = Self.stoneFaces[i % Self.stoneFaces.count]
            slab.fill(shape.offsetBy(dx: 4, dy: 6), with: .color(palette.stoneShadow.swiftUIColor))
            slab.fill(shape.offsetBy(dx: 0, dy: 3), with: .color(palette.stoneStroke.withAlpha(1).swiftUIColor))
            let warm = palette.stoneFill.blended(with: palette.bridgeWoodTop, factor: i.isMultiple(of: 3) ? 0.27 : 0.14)
            slab.fill(shape, with: .linearGradient(
                Gradient(colors: [palette.stoneFill.withAlpha(1).swiftUIColor, warm.withAlpha(1).swiftUIColor,
                                  warm.blended(with: palette.stoneStroke, factor: 0.48).withAlpha(1).swiftUIColor]),
                startPoint: CGPoint(x: -12, y: -10), endPoint: CGPoint(x: 10, y: 14)
            ))
            slab.stroke(shape, with: .linearGradient(
                Gradient(colors: [palette.plazaInnerFill.swiftUIColor, .clear, palette.stoneStroke.swiftUIColor]),
                startPoint: CGPoint(x: -4, y: -8), endPoint: CGPoint(x: 8, y: 11)
            ), lineWidth: 1.6)
        }

        // 8. Tap-to-walk ripples
        for rp in sim.ripples {
            let p = rp.life / rp.maxLife
            let sc = ForestYardGeometry.depthScale(y: rp.y)
            let rx = (12 + p * 34) * sc
            let ry = (5 + p * 14) * sc
            ctx.stroke(
                Path(ellipseIn: CGRect(x: rp.x - rx, y: rp.y - ry, width: rx * 2, height: ry * 2)),
                with: .color((tod == .night ? Color(red: 0.72, green: 0.92, blue: 1.0) : Color(red: 0.24, green: 0.62, blue: 0.84)).opacity((1 - p) * 0.85)),
                lineWidth: 2.2
            )
        }
    }

    private static let steppingStones: [(x: CGFloat, y: CGFloat, radius: CGFloat)] = [
        (350, 610, 26), (415, 645, 23), (485, 678, 29), (560, 682, 25),
        (635, 672, 28), (710, 668, 24), (785, 666, 27), (860, 666, 29),
        (1352, 668, 25), (1415, 670, 27), (1485, 670, 24), (1558, 658, 26), (1630, 675, 28),
        (1710, 695, 24), (1790, 690, 27), (1895, 678, 26), (1995, 672, 28), (2095, 668, 26),
        (2188, 668, 28), (2472, 670, 24), (2527, 682, 22), (2655, 674, 28), (2735, 686, 24),
        (2820, 680, 27), (2960, 674, 28), (3055, 668, 26), (3165, 666, 28), (3270, 674, 26),
        (3385, 666, 23), (3463, 687, 27), (3558, 711, 23), (3650, 701, 27)
    ]

    // A few rounded, hand-cut silhouettes, built once so camera motion never changes the edges.
    private static let stoneFaces: [Path] = {
        let outlines: [[(CGFloat, CGFloat)]] = [
            [(-29, -4), (-12, -14), (15, -12), (29, -3), (23, 10), (-8, 13), (-26, 8)],
            [(-25, -8), (-4, -12), (24, -9), (29, 3), (13, 13), (-17, 11), (-29, 3)],
            [(-30, 1), (-19, -12), (9, -14), (27, -5), (26, 8), (6, 12), (-22, 11)]
        ]
        return outlines.map { corners in
            var path = Path()
            for (i, corner) in corners.enumerated() {
                let next = corners[(i + 1) % corners.count]
                let before = CGPoint(x: corner.0 * 0.82 + next.0 * 0.18, y: corner.1 * 0.82 + next.1 * 0.18)
                if i == 0 { path.move(to: before) }
                path.addLine(to: CGPoint(x: corner.0 * 0.18 + next.0 * 0.82, y: corner.1 * 0.18 + next.1 * 0.82))
                let after = corners[(i + 2) % corners.count]
                path.addQuadCurve(
                    to: CGPoint(x: next.0 * 0.82 + after.0 * 0.18, y: next.1 * 0.82 + after.1 * 0.18),
                    control: CGPoint(x: next.0, y: next.1)
                )
            }
            path.closeSubpath()
            return path
        }
    }()

    // Shared by both terraces. Use staggered paving joints inside a ring of coping stones.
    private static let terraceJoints: (coping: Path, paving: Path) = {
        var coping = Path()
        for i in 0..<28 {
            let a = Double(i) * .pi / 14
            coping.move(to: CGPoint(x: 168 * cos(a), y: 92 * sin(a)))
            coping.addLine(to: CGPoint(x: 196 * cos(a), y: 109 * sin(a)))
        }
        var paving = Path()
        for row in -4...4 {
            let y = CGFloat(row) * 22 - 11
            paving.move(to: CGPoint(x: -170, y: y))
            paving.addLine(to: CGPoint(x: 170, y: y))
            for index in -3...3 {
                let x = CGFloat(54 * index + (row.isMultiple(of: 2) ? 12 : -15))
                paving.move(to: CGPoint(x: x, y: y))
                paving.addLine(to: CGPoint(x: x, y: y + 22))
            }
        }
        return (coping, paving)
    }()

    private func drawStoneTerrace(
        in rawCtx: GraphicsContext, center: CGPoint, radiusX: CGFloat, radiusY: CGFloat, palette: ForestPainterlyPalette
    ) {
        var ctx = rawCtx
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: radiusX / 196, y: radiusY / 109)
        let rim = Path(ellipseIn: CGRect(x: -196, y: -109, width: 392, height: 218))
        let field = Path(ellipseIn: CGRect(x: -168, y: -92, width: 336, height: 184))
        let mortar = palette.plazaFlagStroke.blended(with: palette.bridgeStroke, factor: 0.28)
        ctx.fill(rim.offsetBy(dx: 6, dy: 10), with: .color(palette.groundShadow.swiftUIColor))
        ctx.fill(rim.offsetBy(dx: 0, dy: 5), with: .color(mortar.withAlpha(1).swiftUIColor))
        ctx.fill(rim, with: .linearGradient(
            Gradient(colors: [palette.plazaFlagA.swiftUIColor, palette.plazaOuterFill.swiftUIColor,
                              palette.plazaOuterStroke.withAlpha(0.9).swiftUIColor]),
            startPoint: CGPoint(x: -96, y: -90), endPoint: CGPoint(x: 74, y: 128)
        ))
        ctx.stroke(Self.terraceJoints.coping, with: .color(mortar.withAlpha(0.65).swiftUIColor), lineWidth: 1.65)
        ctx.stroke(rim, with: .color(palette.plazaFlagA.swiftUIColor), lineWidth: 1.6)
        ctx.fill(field, with: .linearGradient(
            Gradient(colors: [palette.plazaInnerFill.swiftUIColor, palette.plazaFlagB.swiftUIColor]),
            startPoint: CGPoint(x: -75, y: -76), endPoint: CGPoint(x: 65, y: 95)
        ))
        ctx.stroke(field, with: .color(palette.plazaInnerStroke.withAlpha(0.94).swiftUIColor), lineWidth: 2.6)
        ctx.clip(to: field)
        ctx.stroke(Self.terraceJoints.paving.offsetBy(dx: 1, dy: 1.2), with: .color(palette.plazaInnerFill.swiftUIColor), lineWidth: 1.5)
        ctx.stroke(Self.terraceJoints.paving, with: .color(mortar.swiftUIColor), lineWidth: 1.15)
    }

    // Painted wood and glazed ceramics share the bridge and stone colours at each time of day.
    private struct YardMaterials {
        let cream, glaze, birch, oak, bark, blue, indigo, coral: Color

        init(_ palette: ForestPainterlyPalette) {
            let stone = palette.stoneFill.withAlpha(1)
            cream = stone.swiftUIColor
            glaze = stone.blended(with: palette.stoneStroke.withAlpha(1), factor: 0.78).swiftUIColor
            birch = palette.bridgeWoodTop.swiftUIColor
            oak = palette.bridgeWoodSide.swiftUIColor
            bark = palette.bridgeStroke.withAlpha(1).swiftUIColor
            let tint: (ForestRGBA, CGFloat)
            switch palette.timeOfDay {
            case .morning: tint = (ForestRGBA(hex: 0xFFE4BB), 0.08)
            case .day: tint = (stone, 0)
            case .sunset: tint = (ForestRGBA(hex: 0xFFB577), 0.18)
            case .night: tint = (ForestRGBA(hex: 0x233856), 0.58)
            }
            blue = ForestRGBA(hex: 0x74AFC6).blended(with: tint.0, factor: tint.1).swiftUIColor
            indigo = ForestRGBA(hex: 0x395E7C).blended(with: tint.0, factor: tint.1).swiftUIColor
            coral = ForestRGBA(hex: 0xDF7960).blended(with: tint.0, factor: tint.1).swiftUIColor
        }
    }

    private func yardPropContext(_ raw: GraphicsContext, x: Double, y: Double, extent: CGFloat) -> GraphicsContext? {
        let scale = ForestYardGeometry.depthScale(y: y)
        var ctx = raw
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: scale, y: scale)
        let bounds = CGRect(x: -extent, y: -extent, width: 2 * extent, height: 2 * extent)
        return ctx.clipBoundingRect.intersects(bounds) ? ctx : nil
    }

    // Transform the gradient together with its footprint so even the short edges fade to zero.
    private func yardWash(_ raw: GraphicsContext, x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat, color: Color) {
        var ctx = raw
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: 1, y: ry / rx)
        let wash = Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2))
        ctx.fill(wash, with: .radialGradient(
            Gradient(colors: [color, color.opacity(0.62), color.opacity(0)]),
            center: .zero, startRadius: 0, endRadius: rx
        ))
    }

    private func yardShadow(_ ctx: GraphicsContext, _ palette: ForestPainterlyPalette, rx: CGFloat, ry: CGFloat, y: CGFloat = 3) {
        let shadow = palette.groundShadow
        yardWash(ctx, x: rx * 0.18, y: y + ry * 0.25, rx: rx * 1.3, ry: ry * 1.27, color: shadow.swiftUIColor)
        yardWash(ctx, x: 0, y: y, rx: rx, ry: ry * 0.7, color: shadow.withAlpha(shadow.a * 1.6).swiftUIColor)
    }

    private func drawCozyFenceSection(
        in ctx: GraphicsContext,
        startX: Double,
        endX: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival
    ) {
        let isChristmas = (festival == .christmas)
        let width = endX - startX
        guard ctx.clipBoundingRect.intersects(CGRect(x: startX - 16, y: 360, width: width + 32, height: 84)) else { return }
        let edge = palette.fencePostStroke.withAlpha(0.72).swiftUIColor
        for y in [394.0, 413.0] {
            let rail = Path(roundedRect: CGRect(x: startX, y: y, width: width, height: 7.5), cornerRadius: 2)
            ctx.fill(rail, with: .linearGradient(
                Gradient(colors: [palette.fenceRail.swiftUIColor, palette.fenceRail.swiftUIColor, edge]),
                startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + 7.5)
            ))
        }
        var posts = Path()
        var sides = Path()
        var caps = Path()
        let postPitch = 34.0
        var fx = startX + 10
        while fx <= endX - 6 {
            let top = 380 + 1.7 * sin(fx * 0.078)
            let foot = max(425, ForestPainterlyAssetCache.horizonWaveY(worldX: fx) + 15)
            posts.move(to: CGPoint(x: fx - 6.5, y: foot))
            posts.addLine(to: CGPoint(x: fx - 6.5, y: top + 6))
            posts.addQuadCurve(to: CGPoint(x: fx, y: top), control: CGPoint(x: fx - 2, y: top))
            posts.addQuadCurve(to: CGPoint(x: fx + 6.5, y: top + 6), control: CGPoint(x: fx + 2, y: top))
            posts.addLine(to: CGPoint(x: fx + 6.5, y: foot))
            posts.closeSubpath()
            sides.move(to: CGPoint(x: fx + 5.2, y: top + 6))
            sides.addLine(to: CGPoint(x: fx + 5.2, y: foot - 1))
            if isChristmas {
                caps.move(to: CGPoint(x: fx - 7, y: top + 6))
                caps.addQuadCurve(to: CGPoint(x: fx + 7, y: top + 6), control: CGPoint(x: fx, y: top - 11))
                caps.addQuadCurve(to: CGPoint(x: fx - 7, y: top + 6), control: CGPoint(x: fx, y: top + 9))
                caps.closeSubpath()
            }
            fx += postPitch
        }
        let face = palette.fencePostFill.swiftUIColor
        ctx.fill(posts, with: .linearGradient(
            Gradient(colors: [face, face, palette.fencePostStroke.swiftUIColor]),
            startPoint: CGPoint(x: 0, y: 380), endPoint: CGPoint(x: 0, y: 439)
        ))
        ctx.stroke(posts, with: .color(edge.opacity(0.55)), lineWidth: 0.9)
        ctx.stroke(sides, with: .color(edge.opacity(0.48)), lineWidth: 2.1)
        if festival == .christmas {
            ctx.fill(caps, with: .color(Color(red: 0.96, green: 0.985, blue: 1.0).opacity(tod == .night ? 0.62 : 0.86)))
            // Draping evergreen garland + warm glowing fairy-light string across the wooden fence
            let isLit = (tod == .night || tod == .sunset)
            let span: Double = 68.0
            let bulbs: [Color] = [
                Color(red: 1.00, green: 0.86, blue: 0.42),
                Color(red: 0.94, green: 0.36, blue: 0.34),
                Color(red: 1.00, green: 0.72, blue: 0.32),
                Color(red: 0.98, green: 0.93, blue: 0.68),
            ]
            var sx = startX + 10
            var bulbIndex = 0
            while sx + span <= endX - 6 {
                let ex = sx + span
                let midX = (sx + ex) * 0.5
                var wire = Path()
                wire.move(to: CGPoint(x: sx, y: 392))
                wire.addQuadCurve(to: CGPoint(x: ex, y: 392), control: CGPoint(x: midX, y: 409))
                ctx.stroke(wire, with: .color(Color(red: 0.17, green: 0.44, blue: 0.28).opacity(tod == .night ? 0.82 : 0.78)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

                for step in 1...3 {
                    let t = Double(step) / 4.0
                    let inv = 1.0 - t
                    let bx = inv * inv * sx + 2 * inv * t * midX + t * t * ex
                    let by = inv * inv * 392.0 + 2 * inv * t * 409.0 + t * t * 392.0 + 2.0
                    let col = bulbs[bulbIndex % bulbs.count]
                    let pulse = 0.5 + 0.5 * sin(timeSec * 2.4 + Double(bulbIndex) * 0.95)
                    let glowR: CGFloat = isLit ? (10.5 + CGFloat(pulse) * 4.0) : (6.0 + CGFloat(pulse) * 2.0)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: bx - Double(glowR), y: by - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                        with: .radialGradient(
                            Gradient(colors: [col.opacity(isLit ? (0.48 + pulse * 0.24) : (0.24 + pulse * 0.14)), .clear]),
                            center: CGPoint(x: bx, y: by),
                            startRadius: 1,
                            endRadius: glowR
                        )
                    )
                    ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.6, y: by - 2.6, width: 5.2, height: 5.2)), with: .color(col))
                    ctx.fill(Path(ellipseIn: CGRect(x: bx - 1.0, y: by - 1.2, width: 1.8, height: 1.8)), with: .color(.white.opacity(0.85)))
                    bulbIndex += 1
                }
                sx += span
            }
            return
        }
        if festival == .newYear || festival == .springFestival {
            let spring = festival == .springFestival
            let cord = spring ? Color(red: 0.66, green: 0.23, blue: 0.17) : Color(red: 0.74, green: 0.57, blue: 0.30)
            // Center complete four-post spans, with both ends tied to pickets.
            let span = 4 * postPitch
            let gaps = max(0, Int((width - 16) / postPitch))
            let first = startX + 10 + Double((gaps % 4 + 1) / 2) * postPitch
            for index in 0..<(gaps / 4) {
                let sx = first + Double(index) * span
                let midX = sx + span * 0.5
                func onCord(_ t: Double) -> CGPoint {
                    CGPoint(x: sx + span * t, y: 387 + 40 * t * (1 - t))
                }
                var rope = Path()
                rope.move(to: onCord(0))
                rope.addQuadCurve(to: onCord(1), control: CGPoint(x: midX, y: 407))
                ctx.stroke(rope, with: .color(cord.opacity(0.86)), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                if !spring {
                    let blue = Color(red: 0.24, green: 0.43, blue: 0.60)
                    let gold = Color(red: 0.94, green: 0.73, blue: 0.35)
                    for (t, color) in [(0.34, blue), (0.66, gold)] {
                        let pin = onCord(t)
                        let flutter = sin(timeSec * 1.65 + pin.x * 0.025) * 1.1
                        var flag = Path()
                        flag.move(to: onCord(t - 5 / span))
                        flag.addLine(to: onCord(t + 5 / span))
                        flag.addLine(to: CGPoint(x: pin.x + flutter, y: pin.y + 10))
                        flag.closeSubpath()
                        ctx.fill(flag, with: .color(color.opacity(tod == .night ? 0.78 : 0.96)))
                    }
                }
                drawPaperLantern(
                    in: ctx, hook: onCord(0.5), scale: spring ? 0.40 : 0.34,
                    spring: spring, lit: tod.isLanternLit, timeSec: timeSec, phase: sx * 0.01
                )
            }
            return
        }
        let vineStem = tod == .night ? Color(red: 0.28, green: 0.64, blue: 0.50).opacity(0.76) : Color(red: 0.28, green: 0.62, blue: 0.34).opacity(0.76)
        let vineLeaf = tod == .night ? Color(red: 0.36, green: 0.72, blue: 0.56).opacity(0.84) : Color(red: 0.38, green: 0.74, blue: 0.40).opacity(0.86)
        let anchors = [225.0, 640.0, 1120.0].filter { $0 > startX + 55 && $0 < endX - 55 }
        for vx in anchors {
            var vine = Path()
            vine.move(to: CGPoint(x: vx - 46, y: 396))
            vine.addQuadCurve(to: CGPoint(x: vx, y: 409), control: CGPoint(x: vx - 22, y: 416))
            vine.addQuadCurve(to: CGPoint(x: vx + 46, y: 397), control: CGPoint(x: vx + 22, y: 417))
            ctx.stroke(vine, with: .color(vineStem), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
            for (lx, ly) in [(-30.0, 406.0), (-12.0, 410.0), (14.0, 410.0), (32.0, 405.0)] {
                ctx.fill(Path(ellipseIn: CGRect(x: vx + lx - 4.5, y: ly - 3, width: 9, height: 5.5)), with: .color(vineLeaf))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: vx - 3.2, y: 405.8, width: 6.4, height: 6.4)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.94)))
        }
    }

    private func drawAnimatedBrookShimmer(in ctx: GraphicsContext, timeSec: Double, palette: ForestPainterlyPalette) {
        let shimmerCol = palette.streamHighlight.swiftUIColor
        for i in 0..<11 {
            let flow = (timeSec * 0.14 + Double(i) * 0.091).truncatingRemainder(dividingBy: 1.0)
            let wy = 435.0 + flow * 490.0
            let cx = ForestPainterlyAssetCache.streamCenterX(worldY: wy)
            let hw = ForestPainterlyAssetCache.streamHalfWidth(worldY: wy)
            let lane = sin(Double(i) * 2.7) * hw * 0.45
            let alpha = sin(flow * .pi) * 0.62
            let len = min(12.0 + flow * 16.0, hw * 1.05)
            var streak = Path()
            streak.move(to: CGPoint(x: cx + lane - len * 0.45, y: wy))
            streak.addQuadCurve(
                to: CGPoint(x: cx + lane + len * 0.45, y: wy + 3.5),
                control: CGPoint(x: cx + lane, y: wy - 2.2)
            )
            ctx.stroke(streak, with: .color(shimmerCol.opacity(alpha)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }

    private func drawWoodenFootbridge(
        in rawCtx: GraphicsContext,
        centerX: Double,
        centerY: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival
    ) {
        var ctx = rawCtx
        ctx.translateBy(x: centerX, y: centerY)

        let wood = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 92, ry: 35, y: 16)
        yardWash(ctx, x: 5, y: 29, rx: 28, ry: 31, color: palette.groundShadow.withAlpha(0.4).swiftUIColor)

        // Arched wooden deck side beam
        var beam = Path()
        beam.move(to: CGPoint(x: -82, y: 12))
        beam.addQuadCurve(to: CGPoint(x: 82, y: 12), control: CGPoint(x: 0, y: -10))
        beam.addLine(to: CGPoint(x: 82, y: 24))
        beam.addQuadCurve(to: CGPoint(x: -82, y: 24), control: CGPoint(x: 0, y: 2))
        beam.closeSubpath()
        ctx.fill(beam, with: .linearGradient(
            Gradient(colors: [wood.bark, wood.oak, wood.bark]),
            startPoint: CGPoint(x: 0, y: 2), endPoint: CGPoint(x: 2, y: 23)
        ))
        ctx.stroke(beam, with: .color(wood.bark.opacity(0.75)), lineWidth: 1.2)

        // The rear rail sits behind the deck. The upper bevel follows the arch of each rail.
        func handrail(y: Double, front: Bool) {
            var rail = Path()
            rail.move(to: CGPoint(x: -76, y: y - 21))
            rail.addQuadCurve(to: CGPoint(x: 76, y: y - 21), control: CGPoint(x: 0, y: y - 41))
            let style = StrokeStyle(lineWidth: 5, lineCap: .round)
            ctx.stroke(rail.offsetBy(dx: 0, dy: 1.8), with: .color(wood.bark), style: style)
            ctx.stroke(rail, with: .color(front ? wood.birch : wood.oak), style: style)
            ctx.stroke(rail.offsetBy(dx: 0, dy: -1.5), with: .color(wood.cream.opacity(0.56)), lineWidth: 1.2)
            for px in [-72.0, -26.0, 26.0, 72.0] {
                let top = y - 27 - 10 * (1 - px * px / (76 * 76))
                let post = Path(roundedRect: CGRect(x: px - 4, y: top, width: 8, height: 30), cornerRadius: 2)
                ctx.fill(post, with: .linearGradient(
                    Gradient(colors: [wood.birch, wood.oak, wood.bark]),
                    startPoint: CGPoint(x: px - 4, y: top), endPoint: CGPoint(x: px + 4, y: top)
                ))
                ctx.fill(Path(ellipseIn: CGRect(x: px - 4, y: top - 0.8, width: 8, height: 3)), with: .color(wood.birch))
            }
        }
        handrail(y: -24, front: false)

        var planks = Path()
        var grain = Path()
        for i in -5...5 {
            let x = Double(i) * 14.7
            let top = -24 - 11 * (1 - x * x / (82 * 82))
            planks.addRoundedRect(in: CGRect(x: x - 6.8, y: top, width: 13.6, height: 38), cornerSize: CGSize(width: 2, height: 2))
            grain.move(to: CGPoint(x: x - 3.5, y: top + 3))
            grain.addQuadCurve(to: CGPoint(x: x - 4, y: top + 33), control: CGPoint(x: x, y: top + 20))
        }
        var decking = Path()
        decking.move(to: CGPoint(x: -81, y: -23))
        decking.addQuadCurve(to: CGPoint(x: 81, y: -23), control: CGPoint(x: 0, y: -45))
        decking.addLine(to: CGPoint(x: 81, y: 13))
        decking.addQuadCurve(to: CGPoint(x: -81, y: 13), control: CGPoint(x: 0, y: -9))
        decking.closeSubpath()
        ctx.fill(decking, with: .color(wood.bark))
        ctx.fill(planks, with: .linearGradient(
            Gradient(colors: [wood.birch, wood.cream, wood.birch, wood.oak]),
            startPoint: CGPoint(x: -25, y: -56), endPoint: CGPoint(x: 0, y: 12)
        ))
        ctx.stroke(grain, with: .color(wood.oak.opacity(0.45)), lineWidth: 1)
        handrail(y: 12, front: true)

        // The garden lamps already mark the other two corners.
        if festival == .springFestival || festival == .newYear {
            for (side, railY) in [(-1.0, 12.0), (1.0, -24.0)] {
                let hook = CGPoint(x: side * 90, y: railY - 39)
                var arm = Path()
                arm.move(to: CGPoint(x: side * 72, y: railY - 26))
                arm.addQuadCurve(to: hook, control: CGPoint(x: side * 72, y: railY - 46))
                ctx.stroke(arm, with: .color(wood.indigo), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                ctx.stroke(arm.offsetBy(dx: 0, dy: -0.6), with: .color(wood.birch), lineWidth: 1.1)
                drawPaperLantern(
                    in: ctx, hook: hook, scale: 0.58, spring: festival == .springFestival,
                    lit: tod.isLanternLit, timeSec: timeSec, phase: side * 0.8
                )
            }
        }
    }

    // MARK: - Courtyard Props (Softened Painterly Outlines)

    private func drawLotusPond(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 115) else { return }
        yardShadow(ctx, palette, rx: 96, ry: 44, y: 6)
        let stone = YardMaterials(palette)
        var rim = Path()
        rim.move(to: CGPoint(x: -94, y: 4))
        rim.addCurve(to: CGPoint(x: -11, y: -37), control1: CGPoint(x: -99, y: -20), control2: CGPoint(x: -57, y: -40))
        rim.addCurve(to: CGPoint(x: 94, y: -1), control1: CGPoint(x: 32, y: -33), control2: CGPoint(x: 88, y: -36))
        rim.addCurve(to: CGPoint(x: 20, y: 37), control1: CGPoint(x: 98, y: 22), control2: CGPoint(x: 56, y: 43))
        rim.addCurve(to: CGPoint(x: -94, y: 4), control1: CGPoint(x: -29, y: 29), control2: CGPoint(x: -85, y: 44))
        rim.closeSubpath()
        ctx.fill(rim.offsetBy(dx: 1, dy: 3), with: .color(palette.pondRimStroke.withAlpha(1).swiftUIColor))
        ctx.fill(rim, with: .linearGradient(
            Gradient(colors: [stone.cream, palette.pondRimFill.swiftUIColor, stone.glaze]),
            startPoint: CGPoint(x: -35, y: -24), endPoint: CGPoint(x: 36, y: 35)
        ))
        let water = rim.applying(CGAffineTransform(scaleX: 0.91, y: 0.81))
        ctx.fill(water, with: .linearGradient(
            Gradient(colors: [palette.pondWaterBot.swiftUIColor, palette.pondWaterTop.swiftUIColor, palette.pondWaterBot.swiftUIColor]),
            startPoint: CGPoint(x: -6, y: -28), endPoint: CGPoint(x: 5, y: 31)
        ))
        var reflection = ctx
        reflection.clip(to: water)
        reflection.stroke(water, with: .color(palette.groundShadow.swiftUIColor), lineWidth: 9)
        yardWash(reflection, x: -3, y: -16, rx: 51, ry: 16, color: palette.streamHighlight.swiftUIColor)

        for (idx, speed, phase, bodyCol) in [
            (0, 0.52, 0.0, Color(red: 0.95, green: 0.54, blue: 0.24)),
            (1, 0.44, 3.1, Color(red: 0.98, green: 0.74, blue: 0.34)),
        ] {
            let t = timeSec * speed + phase
            let kx = sin(t) * 44.0 + (idx == 0 ? 14.0 : -6.0)
            let ky = sin(t * 2.0) * 11.0 + (idx == 0 ? 4.0 : -4.0)
            let vx = cos(t) * 44.0 * speed
            let vy = cos(t * 2.0) * 22.0 * speed
            let heading = atan2(vy, vx)
            let wag = sin(timeSec * 8.5 + phase) * 0.28
            var kCtx = ctx
            kCtx.translateBy(x: kx, y: ky)
            kCtx.rotate(by: .radians(heading))
            kCtx.opacity = tod == .night ? 0.48 : 0.8
            kCtx.fill(Path(ellipseIn: CGRect(x: -7, y: -3.2, width: 14, height: 6.4)), with: .color(bodyCol))
            var tail = Path()
            tail.move(to: CGPoint(x: -6, y: 0))
            tail.addLine(to: CGPoint(x: -12, y: CGFloat(-3.5 + wag * 6)))
            tail.addLine(to: CGPoint(x: -12, y: CGFloat(3.5 + wag * 6)))
            tail.closeSubpath()
            kCtx.fill(tail, with: .color(bodyCol.opacity(0.85)))
        }

        let shine = palette.streamHighlight.swiftUIColor
        let shimmer = 0.5 + 0.25 * sin(timeSec * 2.3)
        ctx.fill(Path(ellipseIn: CGRect(x: 24, y: -15, width: 28, height: 3.5)), with: .color(shine.opacity(shimmer)))
        ctx.fill(Path(ellipseIn: CGRect(x: 32, y: -7, width: 16, height: 2.5)), with: .color(shine.opacity(shimmer * 0.8)))

        let rp = (timeSec * 0.42).truncatingRemainder(dividingBy: 1.0)
        let rrx = CGFloat(10 + rp * 34)
        let rry = CGFloat(4 + rp * 12)
        ctx.stroke(
            Path(ellipseIn: CGRect(x: 18 - rrx, y: 4 - rry, width: rrx * 2, height: rry * 2)),
            with: .color(shine.opacity(1 - rp)),
            lineWidth: 1.3
        )

        for (px, py, prx, pry) in [(-83.0, 14.0, 10.0, 6.0), (-69.0, 22.0, 8.0, 5.0),
                                   (76.0, -16.0, 11.0, 6.0), (86.0, -10.0, 7.0, 4.5), (88.0, 1.0, 5.0, 3.5)] {
            let rock = Path(ellipseIn: CGRect(x: px - prx, y: py - pry, width: prx * 2, height: pry * 2))
            ctx.fill(rock.offsetBy(dx: 1.5, dy: 2), with: .color(palette.pondRimStroke.withAlpha(1).swiftUIColor))
            ctx.fill(rock, with: .linearGradient(
                Gradient(colors: [stone.cream, palette.pondPebble.swiftUIColor, stone.glaze]),
                startPoint: CGPoint(x: px - 2, y: py - pry), endPoint: CGPoint(x: px, y: py + pry)
            ))
        }

        let bob = CGFloat(sin(timeSec * 1.6) * 1.4)
        var pad1 = Path()
        pad1.move(to: .zero)
        pad1.addArc(center: .zero, radius: 15, startAngle: .degrees(24), endAngle: .degrees(344), clockwise: false)
        pad1.closeSubpath()
        var p1Ctx = ctx
        p1Ctx.translateBy(x: -40, y: -4 + bob)
        p1Ctx.scaleBy(x: 1.15, y: 0.62)
        p1Ctx.fill(pad1.offsetBy(dx: 1, dy: 4), with: .color(palette.groundShadow.swiftUIColor))
        let leaf = tod == .night ? ForestRGBA(hex: 0x357C6F) : ForestRGBA(hex: 0x53A463)
        p1Ctx.fill(pad1, with: .linearGradient(
            Gradient(colors: [leaf.blended(with: palette.meadowGradient[1].1, factor: 0.5).swiftUIColor, leaf.swiftUIColor]),
            startPoint: CGPoint(x: -6, y: -10), endPoint: CGPoint(x: 1, y: 5)
        ))
        var second = ctx
        second.translateBy(x: -11, y: 11 - bob * 0.7)
        second.scaleBy(x: -0.92, y: 0.48)
        second.rotate(by: .radians(1.1))
        second.fill(pad1, with: .color(leaf.swiftUIColor))
        let lx: CGFloat = -40
        let ly: CGFloat = -6 + bob
        let pink = tod == .night ? Color(red: 0.69, green: 0.59, blue: 0.76) : Color(red: 0.99, green: 0.68, blue: 0.77)
        for ang in [-0.95, 0.95, -0.55, 0.55, 0.0] {
            var petal = ctx
            petal.translateBy(x: lx, y: ly)
            petal.rotate(by: .radians(ang))
            petal.fill(Path(ellipseIn: CGRect(x: -3.3, y: -12, width: 6.6, height: 14)), with: .linearGradient(
                Gradient(colors: [stone.cream, pink]),
                startPoint: CGPoint(x: 0, y: -12), endPoint: .zero
            ))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: lx - 3.5, y: ly - 4, width: 7, height: 5)), with: .color(palette.wildflowerCenter.swiftUIColor))
    }

    private func drawPicnicMat(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 76) else { return }
        let mat = YardMaterials(palette)
        var cloth = Path()
        cloth.move(to: CGPoint(x: -58, y: -18))
        cloth.addLine(to: CGPoint(x: 48, y: -24))
        cloth.addLine(to: CGPoint(x: 64, y: 18))
        cloth.addLine(to: CGPoint(x: -44, y: 24))
        cloth.closeSubpath()
        ctx.fill(cloth.offsetBy(dx: 3, dy: 4), with: .color(palette.groundShadow.swiftUIColor))
        ctx.fill(cloth.offsetBy(dx: 0, dy: 1.5), with: .color(mat.oak))
        ctx.fill(cloth, with: .color(mat.cream))
        var weave = ctx
        weave.clip(to: cloth)
        var warp = Path()
        var weft = Path()
        for x in stride(from: -46.0, through: 45, by: 16) {
            warp.move(to: CGPoint(x: x - 10, y: -26))
            warp.addLine(to: CGPoint(x: x + 10, y: 26))
        }
        for y in stride(from: -15.0, through: 15, by: 10) {
            weft.move(to: CGPoint(x: -65, y: y + 3.5))
            weft.addLine(to: CGPoint(x: 65, y: y - 3.5))
        }
        weave.stroke(warp, with: .color(mat.coral.opacity(0.4)), lineWidth: 7)
        weave.stroke(weft, with: .color(mat.coral.opacity(0.4)), lineWidth: 4.5)
        ctx.stroke(cloth, with: .color(mat.cream), lineWidth: 1.9)

        for side in [-1.0, 1.0] {
            var page = Path()
            page.move(to: CGPoint(x: -2, y: -7))
            page.addQuadCurve(to: CGPoint(x: -2 + side * 21, y: -6), control: CGPoint(x: side * 7, y: -11))
            page.addLine(to: CGPoint(x: 2 + side * 21, y: 11))
            page.addQuadCurve(to: CGPoint(x: 2, y: 10), control: CGPoint(x: side * 8, y: 7))
            page.closeSubpath()
            ctx.fill(page.offsetBy(dx: 0, dy: 2.5), with: .color(mat.bark))
            ctx.fill(page, with: .linearGradient(
                Gradient(colors: [mat.glaze, mat.cream]), startPoint: .zero, endPoint: CGPoint(x: side * 8, y: -1)
            ))
            ctx.stroke(page, with: .color(mat.glaze), lineWidth: 0.85)
            for y in [-3.0, 1.0, 5.0] {
                var ink = Path()
                ink.move(to: CGPoint(x: side * 4 + y * 0.22, y: y))
                ink.addQuadCurve(to: CGPoint(x: side * 17 + y * 0.22, y: y + 0.4), control: CGPoint(x: side * 9, y: y - 2))
                ctx.stroke(ink, with: .color(mat.bark.opacity(0.44)), lineWidth: 0.9)
            }
        }
        let cup = Path(ellipseIn: CGRect(x: 25, y: -12, width: 15, height: 9))
        ctx.fill(cup.offsetBy(dx: 2, dy: 6), with: .color(palette.groundShadow.swiftUIColor))
        ctx.stroke(Path(ellipseIn: CGRect(x: 36, y: -8, width: 7, height: 5)), with: .color(mat.cream), lineWidth: 2)
        ctx.fill(Path(roundedRect: CGRect(x: 25, y: -9, width: 15, height: 11), cornerRadius: 5), with: .color(mat.glaze))
        ctx.fill(cup, with: .color(mat.cream))
        ctx.fill(Path(ellipseIn: CGRect(x: 27, y: -10, width: 11, height: 5)), with: .color(mat.oak))
    }

    private func drawFallenTreePetals(in ctx: GraphicsContext) {
        for tree in store.snapshot.trees where tree.stage >= 4 {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let petalColor = tree.species.petalColor.opacity(0.66)
            for k in 0..<5 {
                let ang = Double(tree.seed % 17 + k) * 1.25
                let dist = (pos.potted ? 58.0 : 42.0) + Double((k * 13) % 24)
                let px = pos.x + cos(ang) * dist
                let py = pos.y + (pos.potted ? 22.0 : 8.0) + sin(ang) * (dist * 0.32)
                ctx.fill(Path(ellipseIn: CGRect(x: px - 3.4, y: py - 1.9, width: 6.8, height: 3.8)), with: .color(petalColor))
            }
        }
    }

    /// Subtle animated foreground wildflower accents swaying in the wind atop the pre-baked flower meadow.
    private func drawAnimatedWildflowerAccents(in ctx: GraphicsContext, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let tufts: [(Double, Double, Int)] = [
            (258, 456, 0), (598, 452, 2), (855, 456, 1), (1085, 454, 4),
            (1465, 458, 0), (1770, 456, 3), (2065, 464, 1), (695, 622, 0),
            (995, 792, 2), (1345, 748, 1), (1645, 765, 4), (1945, 760, 0),
            (2390, 532, 2), (2640, 565, 0), (2840, 512, 4), (2980, 590, 1),
            (2490, 792, 3), (2930, 825, 0),
        ]
        let stemColor = palette.wildflowerStem.swiftUIColor
        let leafColor = palette.wildflowerLeaf.withAlpha(0.75).swiftUIColor
        let centerColor = palette.wildflowerCenter.swiftUIColor
        for (idx, (wx, wy, petalIdx)) in tufts.enumerated() {
            let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: wx / ForestYardGeometry.worldW)
            let sway = CGFloat(wind * 3.0 + sin(timeSec * 2.2 + Double(idx)) * 1.4)
            let petal = palette.wildflowerPetals[petalIdx % palette.wildflowerPetals.count].swiftUIColor
            ctx.fill(Path(ellipseIn: CGRect(x: wx - 9, y: wy - 2.5, width: 10, height: 5)), with: .color(leafColor))
            for (ox, oy) in [(-4.5, -7.0), (4.5, -5.5)] {
                let fx = CGFloat(wx + ox) + sway * 0.55
                let fy = CGFloat(wy + oy)
                var stem = Path()
                stem.move(to: CGPoint(x: wx + ox * 0.6, y: wy))
                stem.addLine(to: CGPoint(x: fx, y: fy))
                ctx.stroke(stem, with: .color(stemColor), lineWidth: 1.3)
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 3.8, y: fy - 3.8, width: 7.6, height: 7.6)), with: .color(petal.opacity(tod == .night ? 0.78 : 0.94)))
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 1.5, y: fy - 1.5, width: 3.0, height: 3.0)), with: .color(centerColor))
            }
        }
    }

    private func drawYardWindow(_ ctx: GraphicsContext, rect: CGRect, corner: CGFloat, lit: Bool, paint: YardMaterials) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        if lit {
            yardWash(ctx, x: center.x, y: center.y, rx: 32, ry: 32, color: Color(red: 1, green: 0.76, blue: 0.36).opacity(0.54))
        }
        let pane = Path(roundedRect: rect, cornerRadius: corner)
        let glass = lit
            ? [Color(red: 1, green: 0.92, blue: 0.60), Color(red: 1, green: 0.69, blue: 0.30)]
            : [paint.blue, paint.cream]
        ctx.stroke(pane, with: .color(paint.oak), lineWidth: 5)
        ctx.fill(pane, with: .linearGradient(Gradient(colors: glass), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        var bars = Path()
        bars.move(to: CGPoint(x: rect.midX, y: rect.minY))
        bars.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        bars.move(to: CGPoint(x: rect.minX, y: rect.midY))
        bars.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        ctx.stroke(bars, with: .color(paint.cream.opacity(0.86)), lineWidth: 1.8)
        ctx.stroke(pane, with: .color(paint.bark.opacity(0.64)), lineWidth: 1.5)
    }

    private func drawWindmill(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 166) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 43, ry: 16)
        ctx.fill(Path(ellipseIn: CGRect(x: -33, y: -7, width: 66, height: 19)), with: .color(paint.glaze))

        var tower = Path()
        tower.move(to: CGPoint(x: -28, y: 3))
        tower.addLine(to: CGPoint(x: -18, y: -96))
        tower.addLine(to: CGPoint(x: 18, y: -96))
        tower.addLine(to: CGPoint(x: 28, y: 3))
        tower.addQuadCurve(to: CGPoint(x: -28, y: 3), control: CGPoint(x: 0, y: 14))
        tower.closeSubpath()
        ctx.fill(tower, with: .linearGradient(
            Gradient(colors: [paint.glaze, paint.cream, paint.cream, paint.glaze, paint.birch]),
            startPoint: CGPoint(x: -28, y: -50), endPoint: CGPoint(x: 25, y: -50)
        ))
        ctx.stroke(tower, with: .color(paint.bark.opacity(0.48)), lineWidth: 1.3)
        let door = Path(roundedRect: CGRect(x: -9, y: -19, width: 18, height: 27), cornerRadius: 7)
        ctx.fill(door, with: .linearGradient(Gradient(colors: [paint.bark, paint.oak]), startPoint: CGPoint(x: 0, y: -18), endPoint: CGPoint(x: 0, y: 8)))
        ctx.fill(Path(ellipseIn: CGRect(x: 3, y: -6, width: 3, height: 3)), with: .color(paint.cream))
        drawYardWindow(ctx, rect: CGRect(x: -7, y: -54, width: 14, height: 18), corner: 6, lit: tod.isLanternLit, paint: paint)

        var roof = Path()
        roof.move(to: CGPoint(x: -26, y: -92))
        roof.addQuadCurve(to: CGPoint(x: 0, y: -125), control: CGPoint(x: -18, y: -114))
        roof.addQuadCurve(to: CGPoint(x: 26, y: -92), control: CGPoint(x: 18, y: -114))
        roof.addQuadCurve(to: CGPoint(x: -26, y: -92), control: CGPoint(x: 0, y: -84))
        roof.closeSubpath()
        ctx.fill(roof, with: .linearGradient(Gradient(colors: [paint.blue, paint.indigo]), startPoint: CGPoint(x: -15, y: -101), endPoint: CGPoint(x: 19, y: -96)))
        ctx.stroke(roof, with: .color(paint.indigo), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        let flutter = sin(timeSec * 4.5) * 3
        ctx.fill(Path(CGRect(x: -1, y: -141, width: 2, height: 17)), with: .color(paint.bark))
        var pennant = Path()
        pennant.move(to: CGPoint(x: 0, y: -141))
        pennant.addQuadCurve(to: CGPoint(x: 19, y: -136 + flutter), control: CGPoint(x: 8, y: -143))
        pennant.addLine(to: CGPoint(x: 0, y: -131))
        pennant.closeSubpath()
        ctx.fill(pennant, with: .color(paint.coral))

        var hub = ctx
        hub.translateBy(x: 0, y: -96)
        hub.rotate(by: .radians(sim.windmillAngle))
        var sail = Path()
        sail.move(to: CGPoint(x: 0, y: -56))
        sail.addQuadCurve(to: CGPoint(x: 17, y: -55), control: CGPoint(x: 10, y: -58))
        sail.addQuadCurve(to: CGPoint(x: 10, y: -16), control: CGPoint(x: 17, y: -36))
        sail.addLine(to: CGPoint(x: 0, y: -18))
        sail.closeSubpath()
        var ribs = Path()
        ribs.move(to: CGPoint(x: 0, y: -43))
        ribs.addLine(to: CGPoint(x: 16, y: -42))
        ribs.move(to: CGPoint(x: 0, y: -30))
        ribs.addLine(to: CGPoint(x: 13, y: -29))
        for _ in 0..<4 {
            hub.fill(sail, with: .linearGradient(Gradient(colors: [paint.glaze, paint.cream, paint.cream]), startPoint: CGPoint(x: 0, y: -38), endPoint: CGPoint(x: 14, y: -36)))
            hub.stroke(sail, with: .color(paint.oak.opacity(0.78)), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            hub.stroke(ribs, with: .color(paint.oak.opacity(0.76)), lineWidth: 1.4)
            hub.fill(Path(roundedRect: CGRect(x: -1.6, y: -59, width: 3.2, height: 60), cornerRadius: 1.6), with: .color(paint.bark))
            hub.rotate(by: .radians(.pi / 2))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -7, y: -103, width: 14, height: 14)), with: .color(paint.bark))
        ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -101, width: 8, height: 8)), with: .color(paint.birch))
    }

    private func drawSignpost(in rawCtx: GraphicsContext, x: Double, y: Double, title: String, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 65) else { return }
        let wood = YardMaterials(palette)
        let textCol = tod == .night ? Color(red: 0.16, green: 0.23, blue: 0.30) : Color(red: 0.388, green: 0.267, blue: 0.169)
        yardShadow(ctx, palette, rx: 19, ry: 8, y: 1)
        let post = Path(roundedRect: CGRect(x: -5, y: -58, width: 10, height: 60), cornerRadius: 3)
        ctx.fill(post, with: .linearGradient(
            Gradient(colors: [wood.birch, wood.oak, wood.bark]),
            startPoint: CGPoint(x: -5, y: 0), endPoint: CGPoint(x: 5, y: 0)
        ))
        ctx.fill(Path(roundedRect: CGRect(x: -5, y: -31, width: 10, height: 10), cornerRadius: 2), with: .color(wood.bark.opacity(0.54)))

        var plank = Path()
        plank.move(to: CGPoint(x: -36, y: -52))
        plank.addLine(to: CGPoint(x: 34, y: -52))
        plank.addLine(to: CGPoint(x: 44, y: -40))
        plank.addLine(to: CGPoint(x: 34, y: -28))
        plank.addLine(to: CGPoint(x: -36, y: -28))
        plank.closeSubpath()
        ctx.fill(plank.offsetBy(dx: 1, dy: 2.8), with: .color(wood.bark))
        ctx.fill(plank, with: .linearGradient(
            Gradient(colors: [wood.cream, wood.cream, wood.glaze]),
            startPoint: CGPoint(x: 0, y: -52), endPoint: CGPoint(x: 3, y: -28)
        ))
        ctx.stroke(plank, with: .color(wood.oak), lineWidth: 1.2)
        ctx.draw(Text(title).font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(textCol), at: CGPoint(x: 1, y: -40))
    }

    private func drawGardenLantern(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        lit: Bool,
        timeSec: Double,
        phase: Double,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival = .none
    ) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 104) else { return }
        let festive = festival == .springFestival
        let paint = YardMaterials(palette)
        if lit {
            let flicker = 0.93 + 0.07 * sin(timeSec * 2.8 + phase)
            let strength = palette.timeOfDay.isLanternLit ? flicker : 0.32 * flicker
            let glow = festive ? Color(red: 1, green: 0.60, blue: 0.22) : Color(red: 1, green: 0.81, blue: 0.36)
            yardWash(ctx, x: 0, y: 1, rx: 54, ry: 17, color: glow.opacity(0.42 * strength))
            yardWash(ctx, x: 0, y: -35, rx: 52, ry: 52, color: glow.opacity(0.32 * strength))
            yardWash(ctx, x: 0, y: -35, rx: 23, ry: 23, color: glow.opacity(0.42 * strength))
        }

        yardShadow(ctx, palette, rx: 13, ry: 5, y: 1)
        let stem = Path(roundedRect: CGRect(x: -2.6, y: -31, width: 5.2, height: 33), cornerRadius: 2)
        ctx.fill(stem, with: .linearGradient(Gradient(colors: [paint.blue, paint.indigo, paint.indigo]), startPoint: CGPoint(x: -3, y: 0), endPoint: CGPoint(x: 3, y: 0)))
        ctx.fill(Path(roundedRect: CGRect(x: -6, y: -3, width: 12, height: 6), cornerRadius: 2), with: .color(paint.indigo))
        if festive {
            var fixture = ctx
            fixture.translateBy(x: 0, y: -37)
            fixture.scaleBy(x: 0.61, y: 0.61)
            drawPaperShade(in: fixture, spring: true, lit: palette.timeOfDay.isLanternLit)
            return
        }

        let lamp = Path(roundedRect: CGRect(x: -7.5, y: -43, width: 15, height: 16), cornerRadius: 3)
        let glass = lit ? [Color(red: 1, green: 0.99, blue: 0.84), Color(red: 1, green: 0.67, blue: 0.21)] : [paint.cream, paint.glaze]
        ctx.fill(lamp, with: .radialGradient(Gradient(colors: glass), center: CGPoint(x: -1.5, y: -34), startRadius: 2, endRadius: 12))
        ctx.stroke(lamp, with: .color(paint.indigo), lineWidth: 1.8)
        ctx.fill(Path(roundedRect: CGRect(x: -9, y: -29, width: 18, height: 3.4), cornerRadius: 1.7), with: .color(paint.indigo))
        var cap = Path()
        cap.move(to: CGPoint(x: -11, y: -42))
        cap.addQuadCurve(to: CGPoint(x: 0, y: -51), control: CGPoint(x: -5, y: -44))
        cap.addQuadCurve(to: CGPoint(x: 11, y: -42), control: CGPoint(x: 5, y: -44))
        cap.closeSubpath()
        ctx.fill(cap, with: .linearGradient(Gradient(colors: [paint.blue, paint.indigo, paint.indigo]), startPoint: CGPoint(x: -8, y: -46), endPoint: CGPoint(x: 8, y: -46)))
        ctx.fill(Path(ellipseIn: CGRect(x: -2.4, y: -52.5, width: 4.8, height: 4.8)), with: .color(paint.oak))
    }

    private func drawAmbientWildlife(in ctx: GraphicsContext, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        if tod == .night {
            // Luminous fireflies wandering across all 4 zones including Zone 4 brook & 晴空花原
            let anchors: [(Double, Double, Double)] = [
                (680, 610, 0.0), (1050, 560, 1.3), (1245, 795, 2.5), (1640, 580, 3.7),
                (1890, 625, 4.9), (2330, 580, 1.7), (2540, 650, 2.9), (2780, 565, 4.1), (2920, 720, 5.5),
            ]
            for (ax, ay, ph) in anchors {
                let fx = ax + sin(timeSec * 0.62 + ph) * 65
                let fy = ay + cos(timeSec * 0.85 + ph * 1.3) * 28
                let pulse = 0.45 + 0.55 * (0.5 + 0.5 * sin(timeSec * 2.8 + ph * 2.0))
                ctx.fill(
                    Path(ellipseIn: CGRect(x: fx - 14, y: fy - 14, width: 28, height: 28)),
                    with: .radialGradient(Gradient(colors: [Color(red: 0.98, green: 0.93, blue: 0.52).opacity(0.44 * pulse), Color.clear]), center: CGPoint(x: fx, y: fy), startRadius: 1, endRadius: 14)
                )
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 2.6, y: fy - 2.6, width: 5.2, height: 5.2)), with: .color(Color(red: 1.0, green: 0.97, blue: 0.72).opacity(0.92 * pulse)))
            }
        } else {
            // Sunlit floating pollen motes drifting softly in warm sunlight
            let pollenCol = palette.pollenTint.swiftUIColor
            for i in 0..<14 {
                let fi = Double(i)
                let progress = (timeSec * (0.018 + (fi.truncatingRemainder(dividingBy: 3)) * 0.005) + fi * 0.077).truncatingRemainder(dividingBy: 1.0)
                let px = 120.0 + progress * (ForestYardGeometry.worldW - 220.0)
                let py = 460.0 + (fi * 31.0).truncatingRemainder(dividingBy: 360.0) + sin(timeSec * 0.75 + fi * 1.9) * 20.0
                let alpha = sin(progress * .pi) * (0.35 + 0.35 * sin(timeSec * 2.1 + fi * 1.4))
                let r = CGFloat(1.6 + (fi.truncatingRemainder(dividingBy: 2.0)) * 0.85)
                ctx.fill(Path(ellipseIn: CGRect(x: px - Double(r), y: py - Double(r), width: Double(r * 2), height: Double(r * 2))), with: .color(pollenCol.opacity(max(0, alpha))))
            }

            // Delicate storybook butterflies meandering across orchard blossoms & 晴空花原
            let butterflies: [(Double, Double, Double, Color)] = [
                (1180, 540, 0.0, Color(red: 0.98, green: 0.86, blue: 0.48)),
                (1760, 520, 2.4, Color(red: 0.72, green: 0.88, blue: 0.98)),
                (2580, 560, 1.1, Color(red: 0.99, green: 0.78, blue: 0.86)),
                (2830, 650, 3.6, Color(red: 0.99, green: 0.92, blue: 0.56)),
            ]
            for (cx, cy, ph, wingColor) in butterflies {
                let bx = cx + sin(timeSec * 0.48 + ph) * 145 + cos(timeSec * 0.27 + ph) * 45
                let by = cy + sin(timeSec * 0.92 + ph * 1.4) * 44
                let flap = abs(sin(timeSec * 9.5 + ph))
                var bCtx = ctx
                bCtx.translateBy(x: bx, y: by)
                let w = CGFloat(5.5 * (0.35 + 0.65 * flap))
                bCtx.fill(Path(ellipseIn: CGRect(x: -w - 1, y: -5.5, width: w, height: 7.5)), with: .color(wingColor.opacity(0.88)))
                bCtx.fill(Path(ellipseIn: CGRect(x: 1, y: -5.5, width: w, height: 7.5)), with: .color(wingColor.opacity(0.88)))
                bCtx.fill(Path(ellipseIn: CGRect(x: -1, y: -4, width: 2, height: 7)), with: .color(Color(red: 0.35, green: 0.28, blue: 0.22)))
            }
        }

        // Gentle drifting dandelion puffs spanning all 4 zones
        for i in 0..<4 {
            let ph = Double(i) * 2.1
            let progress = (timeSec * 0.036 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1.0)
            let dx = 160 + progress * (ForestYardGeometry.worldW - 260)
            let dy = 390 + Double(i) * 52 + sin(timeSec * 0.9 + ph) * 24
            let alpha = sin(progress * .pi) * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 3.2, y: dy - 3.2, width: 6.4, height: 6.4)), with: .color(Color.white.opacity(alpha)))
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 1.2, y: dy - 1.2, width: 2.4, height: 2.4)), with: .color(Color(red: 0.95, green: 0.90, blue: 0.72).opacity(alpha)))
        }
    }

    private func drawDoghouse(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette, festival: XiaoyaActiveFestival = .none) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 212) else { return }
        let paint = YardMaterials(palette)
        let isChristmas = festival == .christmas
        yardShadow(ctx, palette, rx: 99, ry: 33, y: 12)

        var mat = Path()
        mat.move(to: CGPoint(x: -35, y: 7))
        mat.addLine(to: CGPoint(x: -43, y: 32))
        mat.addQuadCurve(to: CGPoint(x: 43, y: 32), control: CGPoint(x: 0, y: 38))
        mat.addLine(to: CGPoint(x: 35, y: 7))
        mat.closeSubpath()
        ctx.fill(mat, with: .linearGradient(Gradient(colors: [paint.bark, paint.birch]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 31)))
        ctx.stroke(mat, with: .color(paint.bark.opacity(0.74)), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        var stripe = Path()
        stripe.move(to: CGPoint(x: -41, y: 26))
        stripe.addQuadCurve(to: CGPoint(x: 41, y: 26), control: CGPoint(x: 0, y: 31))
        ctx.stroke(stripe, with: .color(paint.cream.opacity(0.85)), lineWidth: 3)

        let chimney = Path(roundedRect: CGRect(x: 34, y: -148, width: 20, height: 42), cornerRadius: 3)
        ctx.fill(chimney, with: .linearGradient(Gradient(colors: [paint.coral, paint.bark]), startPoint: CGPoint(x: 35, y: -140), endPoint: CGPoint(x: 54, y: -130)))
        ctx.fill(Path(roundedRect: CGRect(x: 31, y: -149, width: 26, height: 8), cornerRadius: 2), with: .color(paint.coral))
        if tod.isLanternLit || isChristmas {
            for k in 0..<3 {
                let p = (timeSec * 0.26 + Double(k) * 0.33).truncatingRemainder(dividingBy: 1.0)
                let px = 44.0 + sin(p * 4.0 + Double(k)) * 8.0 + p * 10.0
                let py = -154.0 - p * 38.0
                let r = CGFloat(7.0 + p * 10.5)
                yardWash(ctx, x: px, y: py, rx: r, ry: r, color: paint.cream.opacity((1 - p) * 0.52))
            }
        }

        // One continuous gable and wall stops the fence showing through behind the nameplate.
        var wall = Path()
        wall.move(to: CGPoint(x: -78, y: -88))
        wall.addLine(to: CGPoint(x: -6, y: -146))
        wall.addLine(to: CGPoint(x: 78, y: -88))
        wall.addLine(to: CGPoint(x: 78, y: 1))
        wall.addQuadCurve(to: CGPoint(x: 71, y: 8), control: CGPoint(x: 78, y: 8))
        wall.addLine(to: CGPoint(x: -71, y: 8))
        wall.addQuadCurve(to: CGPoint(x: -78, y: 1), control: CGPoint(x: -78, y: 8))
        wall.closeSubpath()
        ctx.fill(wall, with: .linearGradient(
            Gradient(colors: [paint.birch, paint.cream, paint.birch, paint.oak]),
            startPoint: CGPoint(x: -58, y: -116), endPoint: CGPoint(x: 103, y: 18)
        ))
        ctx.stroke(wall, with: .color(paint.bark.opacity(0.58)), lineWidth: 1.6)
        var seams = Path()
        for ly in [-72.0, -48.0, -24.0, 0] {
            seams.move(to: CGPoint(x: -77, y: ly))
            seams.addQuadCurve(to: CGPoint(x: 77, y: ly), control: CGPoint(x: 12, y: ly + 1.8))
        }
        ctx.stroke(seams, with: .color(paint.bark.opacity(0.35)), lineWidth: 1.5)
        var bevel = ctx
        bevel.translateBy(x: 0, y: 1.5)
        bevel.stroke(seams, with: .color(paint.cream.opacity(0.56)), lineWidth: 1)
        var underside = Path()
        underside.move(to: CGPoint(x: -77, y: -83))
        underside.addLine(to: CGPoint(x: -6, y: -134))
        underside.addLine(to: CGPoint(x: 76, y: -77))
        ctx.stroke(underside, with: .color(paint.bark.opacity(0.28)), style: StrokeStyle(lineWidth: 15, lineJoin: .round))

        if festival != .springFestival {
            let windows = festival == .newYear ? [-55.0, 55.0] : [55.0]
            for x in windows {
                let y: CGFloat = festival == .newYear ? -47 : -64
                drawYardWindow(ctx, rect: CGRect(x: x - 11, y: y, width: 22, height: 22), corner: 11, lit: tod.isLanternLit, paint: paint)
            }
        }
        var door = Path()
        door.move(to: CGPoint(x: -35, y: 8))
        door.addLine(to: CGPoint(x: -35, y: -41))
        door.addArc(center: CGPoint(x: 0, y: -41), radius: 35, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        door.addLine(to: CGPoint(x: 35, y: 8))
        ctx.stroke(door, with: .color(paint.cream), lineWidth: 13)
        ctx.stroke(door, with: .color(paint.bark), lineWidth: 6)
        door.closeSubpath()
        let interior = tod == .night ? Color(red: 0.09, green: 0.14, blue: 0.23) : Color(red: 0.26, green: 0.18, blue: 0.17)
        ctx.fill(door, with: .linearGradient(Gradient(colors: [interior, interior, paint.bark]), startPoint: CGPoint(x: 0, y: -64), endPoint: CGPoint(x: 0, y: 8)))
        ctx.fill(Path(roundedRect: CGRect(x: -38, y: 4, width: 76, height: 7), cornerRadius: 3), with: .color(paint.oak))
        ctx.fill(Path(roundedRect: CGRect(x: -39, y: 3, width: 78, height: 4), cornerRadius: 2), with: .color(paint.birch))

        var roof = Path()
        roof.move(to: CGPoint(x: -98, y: -86))
        roof.addLine(to: CGPoint(x: -12, y: -155))
        roof.addQuadCurve(to: CGPoint(x: 0, y: -155), control: CGPoint(x: -6, y: -160))
        roof.addLine(to: CGPoint(x: 94, y: -86))
        roof.addQuadCurve(to: CGPoint(x: 74, y: -76), control: CGPoint(x: 91, y: -72))
        roof.addLine(to: CGPoint(x: -6, y: -134))
        roof.addLine(to: CGPoint(x: -82, y: -76))
        roof.addQuadCurve(to: CGPoint(x: -98, y: -86), control: CGPoint(x: -95, y: -73))
        roof.closeSubpath()
        ctx.fill(roof, with: .linearGradient(Gradient(colors: [paint.blue, paint.indigo]), startPoint: CGPoint(x: -28, y: -138), endPoint: CGPoint(x: 6, y: -77)))
        ctx.stroke(roof, with: .color(paint.indigo.opacity(0.9)), lineWidth: 1.7)
        var ridge = Path()
        ridge.move(to: CGPoint(x: -93, y: -86))
        ridge.addLine(to: CGPoint(x: -6, y: -154))
        ridge.addLine(to: CGPoint(x: 88, y: -86))
        ctx.stroke(ridge, with: .color(paint.cream.opacity(0.45)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))

        if festival == .newYear || festival == .springFestival {
            if tod.isLanternLit {
                // A low light from inside, confined to the doorway and the mat.
                var threshold = ctx
                threshold.clip(to: door)
                yardWash(threshold, x: 0, y: 10, rx: 54, ry: 57, color: NewYearTrim.light.opacity(0.65))
                yardWash(ctx, x: 0, y: 12, rx: 70, ry: 36, color: NewYearTrim.light.opacity(0.48))
            }
            drawNewYearDoorway(in: ctx, spring: festival == .springFestival, lit: tod.isLanternLit, timeSec: timeSec)
            return
        }

        let plate = Path(roundedRect: CGRect(x: -28, y: -107, width: 56, height: 18), cornerRadius: 8)
        ctx.fill(plate, with: .color(paint.cream))
        ctx.stroke(plate, with: .color(paint.bark.opacity(0.66)), lineWidth: 1.2)
        let ink = tod == .night ? Color(red: 0.13, green: 0.20, blue: 0.26) : Color(red: 0.365, green: 0.247, blue: 0.161)
        ctx.draw(Text("大饼家").font(.system(size: 14, weight: .bold)).foregroundStyle(ink), at: CGPoint(x: 0, y: -98))

        if isChristmas {
            // Soft winter snow drift resting along the pitched blue roof + chimney rim
            let snowCol = Color(red: 0.965, green: 0.985, blue: 1.0).opacity(tod == .night ? 0.72 : 0.92)
            var roofSnow = Path()
            roofSnow.move(to: CGPoint(x: -97, y: -88))
            roofSnow.addLine(to: CGPoint(x: -6, y: -161))
            roofSnow.addLine(to: CGPoint(x: 93, y: -88))
            roofSnow.addQuadCurve(to: CGPoint(x: 68, y: -94), control: CGPoint(x: 82, y: -82))
            roofSnow.addQuadCurve(to: CGPoint(x: -6, y: -147), control: CGPoint(x: 32, y: -120))
            roofSnow.addQuadCurve(to: CGPoint(x: -74, y: -94), control: CGPoint(x: -40, y: -120))
            roofSnow.addQuadCurve(to: CGPoint(x: -97, y: -88), control: CGPoint(x: -88, y: -82))
            roofSnow.closeSubpath()
            ctx.fill(roofSnow, with: .color(snowCol))
            ctx.fill(Path(roundedRect: CGRect(x: 32, y: -151, width: 24, height: 6.5), cornerRadius: 3.2), with: .color(snowCol))

            // Festive miniature evergreen holly wreath with red bow next to nameplate
            let wx: CGFloat = -50
            let wy: CGFloat = -66
            let wreathRing = Path(ellipseIn: CGRect(x: wx - 11, y: wy - 11, width: 22, height: 22))
            ctx.stroke(wreathRing, with: .color(Color(red: 0.16, green: 0.49, blue: 0.28)), style: StrokeStyle(lineWidth: 5.5))
            ctx.stroke(wreathRing, with: .color(Color(red: 0.25, green: 0.62, blue: 0.36).opacity(0.75)), style: StrokeStyle(lineWidth: 2.2, dash: [3, 3]))
            for (bx, by) in [(-8.0, -5.0), (8.0, -4.0), (0.0, 10.5)] {
                ctx.fill(Path(ellipseIn: CGRect(x: wx + bx - 2.0, y: wy + by - 2.0, width: 4.0, height: 4.0)), with: .color(Color(red: 0.88, green: 0.20, blue: 0.24)))
            }
            var bowL = Path()
            bowL.move(to: CGPoint(x: wx, y: wy - 10))
            bowL.addCurve(to: CGPoint(x: wx, y: wy - 9), control1: CGPoint(x: wx - 9, y: wy - 16), control2: CGPoint(x: wx - 9, y: wy - 5))
            var bowR = Path()
            bowR.move(to: CGPoint(x: wx, y: wy - 10))
            bowR.addCurve(to: CGPoint(x: wx, y: wy - 9), control1: CGPoint(x: wx + 9, y: wy - 16), control2: CGPoint(x: wx + 9, y: wy - 5))
            ctx.fill(bowL, with: .color(Color(red: 0.86, green: 0.19, blue: 0.22)))
            ctx.fill(bowR, with: .color(Color(red: 0.86, green: 0.19, blue: 0.22)))
            ctx.fill(Path(ellipseIn: CGRect(x: wx - 2.2, y: wy - 12.2, width: 4.4, height: 4.4)), with: .color(Color(red: 0.98, green: 0.83, blue: 0.30)))
        }
    }

    private func drawNewYearDoorway(in ctx: GraphicsContext, spring: Bool, lit: Bool, timeSec: Double) {
        typealias Trim = NewYearTrim
        let frame = spring ? Trim.lacquer : Trim.ink
        let lettering = spring ? Trim.straw : Color.white
        let plate = Path(roundedRect: CGRect(x: -34, y: -107, width: 68, height: 20), cornerRadius: 8)
        ctx.fill(plate.offsetBy(dx: 0, dy: 2), with: .color(Trim.bronze.opacity(0.4)))
        ctx.fill(plate, with: .color(frame))
        ctx.stroke(plate, with: .color(Trim.gold), lineWidth: 1.5)
        ctx.draw(Text("大饼家").font(.system(size: 14, weight: .bold)).foregroundStyle(lettering), at: CGPoint(x: 0, y: -97))
        for x in [-28.0, 28.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: -98.5, width: 3, height: 3)), with: .color(Trim.gold))
        }

        var crest = ctx
        crest.translateBy(x: -5, y: -120)
        if spring {
            var tile = crest
            tile.rotate(by: .degrees(45))
            let diamond = Path(roundedRect: CGRect(x: -8.4, y: -8.4, width: 16.8, height: 16.8), cornerRadius: 1.3)
            tile.fill(diamond, with: .color(Trim.silk))
            tile.stroke(diamond, with: .color(Trim.gold), lineWidth: 1)
            crest.draw(Text("福").font(.system(size: 13, weight: .heavy)).foregroundStyle(Trim.straw), at: .zero)
            for (x, line) in [(53.0, "春归小院"), (-53.0, "福满人家")] {
                let scroll = Path(roundedRect: CGRect(x: x - 9, y: -68, width: 18, height: 65), cornerRadius: 2)
                ctx.fill(scroll.offsetBy(dx: 1, dy: 1.6), with: .color(Trim.bronze.opacity(0.42)))
                ctx.fill(scroll, with: .linearGradient(
                    Gradient(colors: [Trim.lacquer, Trim.silk, Trim.lacquer]),
                    startPoint: CGPoint(x: x, y: -68), endPoint: CGPoint(x: x, y: -3)
                ))
                ctx.stroke(scroll, with: .color(Trim.gold), lineWidth: 1.2)
                for (i, glyph) in line.enumerated() {
                    let text = Text(String(glyph)).font(.system(size: 13, weight: .bold)).foregroundStyle(Trim.straw)
                    ctx.draw(text, at: CGPoint(x: x, y: -58 + Double(i) * 15))
                }
            }
        } else {
            if lit { yardWash(crest, x: 0, y: 0, rx: 24, ry: 24, color: Trim.light.opacity(0.52)) }
            var star = Path()
            for i in 0..<10 {
                let angle = Double(i) * .pi / 5 - .pi / 2
                let r = i.isMultiple(of: 2) ? 10.8 : 5.8
                let tip = CGPoint(x: cos(angle) * r, y: sin(angle) * r)
                if i == 0 { star.move(to: tip) } else { star.addLine(to: tip) }
            }
            star.closeSubpath()
            crest.fill(star, with: .linearGradient(Gradient(colors: [Trim.straw, Trim.gold]), startPoint: CGPoint(x: 0, y: -6), endPoint: CGPoint(x: 0, y: 7)))
            crest.stroke(star, with: .color(Trim.bronze), style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))
        }
        for (x, phase) in [(-88.0, 0.0), (86.0, 0.65)] {
            drawPaperLantern(in: ctx, hook: CGPoint(x: x, y: -81), scale: 1, spring: spring, lit: lit, timeSec: timeSec, phase: phase)
        }
    }

    // The same dyed paper and brass fittings appear at three depths in the yard.
    private enum NewYearTrim {
        static let ink = ForestRGBA(hex: 0x294566).swiftUIColor
        static let lacquer = ForestRGBA(hex: 0xA32A27).swiftUIColor
        static let silk = ForestRGBA(hex: 0xE84530).swiftUIColor
        static let bronze = ForestRGBA(hex: 0x8C4926).swiftUIColor
        static let gold = ForestRGBA(hex: 0xF6B643).swiftUIColor
        static let straw = ForestRGBA(hex: 0xFFF1A8).swiftUIColor
        static let light = ForestRGBA(hex: 0xFFAA43).swiftUIColor
    }

    private func drawPaperLantern(
        in raw: GraphicsContext, hook: CGPoint, scale: CGFloat, spring: Bool,
        lit: Bool, timeSec: Double, phase: Double
    ) {
        typealias Trim = NewYearTrim
        let breeze = 1.68 * timeSec + phase
        var ctx = raw
        ctx.translateBy(x: hook.x, y: hook.y)
        ctx.scaleBy(x: scale, y: scale)
        let ring = Path(ellipseIn: CGRect(x: -2.8, y: -2.8, width: 5.6, height: 5.6))
        ctx.fill(ring, with: .color(Trim.gold))
        ctx.stroke(ring, with: .color(Trim.bronze), lineWidth: 1)
        // Rotate around the eyelet. The two ends of the bridle stay on the brass cap.
        ctx.rotate(by: .radians(sin(breeze) * 0.076 + sin(breeze * 0.57) * 0.024))
        var cord = Path()
        cord.move(to: CGPoint(x: -6, y: 15))
        cord.addLine(to: .zero)
        cord.addLine(to: CGPoint(x: 6, y: 15))
        ctx.stroke(cord, with: .color(Trim.bronze), lineWidth: 1.9)
        ctx.stroke(cord, with: .color(Trim.gold), lineWidth: 0.85)
        ctx.translateBy(x: 0, y: 28)
        if lit {
            yardWash(ctx, x: 0, y: 3, rx: 64, ry: 58, color: Trim.light.opacity(0.41 + 0.025 * sin(breeze)))
            yardWash(ctx, x: 0, y: 0, rx: 34, ry: 32, color: Trim.light.opacity(0.52))
        }

        drawPaperShade(in: ctx, spring: spring, lit: lit)

        // The silk trails slightly behind the shade as the wind changes direction.
        ctx.translateBy(x: 0, y: 15)
        ctx.rotate(by: .radians(sin(breeze - 0.62) * 0.14))
        var fringe = Path()
        fringe.move(to: CGPoint(x: -1.8, y: 3))
        fringe.addLine(to: CGPoint(x: -3.6, y: 16))
        fringe.addQuadCurve(to: CGPoint(x: 3.6, y: 16), control: CGPoint(x: 0, y: 18))
        fringe.addLine(to: CGPoint(x: 1.8, y: 3))
        fringe.closeSubpath()
        let threads = spring ? [Trim.gold, Trim.straw, Trim.gold, Trim.bronze] : [Trim.lacquer, Trim.silk, Trim.light, Trim.lacquer]
        ctx.fill(fringe, with: .linearGradient(Gradient(colors: threads), startPoint: CGPoint(x: -3, y: 0), endPoint: CGPoint(x: 3, y: 0)))
        let bead = Path(ellipseIn: CGRect(x: -2.8, y: -0.6, width: 5.6, height: 6))
        ctx.fill(bead, with: .color(spring ? Trim.silk : Trim.ink))
        ctx.stroke(bead, with: .color(Trim.gold), lineWidth: 1.1)
    }

    private func drawPaperShade(in ctx: GraphicsContext, spring: Bool, lit: Bool) {
        typealias Trim = NewYearTrim
        let radius: CGFloat = spring ? 17 : 15
        let shade = Path(ellipseIn: CGRect(x: -radius, y: -14, width: radius * 2, height: 28))
        let paper = lit
            ? [Trim.straw, Trim.light, Trim.silk, Trim.lacquer]
            : [ForestRGBA(hex: 0xFF9652).swiftUIColor, Trim.silk, Trim.lacquer]
        ctx.fill(shade, with: .radialGradient(
            Gradient(colors: paper), center: CGPoint(x: lit ? 0 : -4, y: lit ? 1 : -4),
            startRadius: 0, endRadius: radius + 2
        ))
        ctx.stroke(shade, with: .color(Trim.lacquer), lineWidth: 1.2)
        for width in [radius * 0.34, radius * 0.71] {
            let rib = Path(ellipseIn: CGRect(x: -width, y: -13.5, width: width * 2, height: 27))
            ctx.stroke(rib, with: .color(Trim.lacquer.opacity(0.44)), lineWidth: 1.5)
            ctx.stroke(rib.offsetBy(dx: -0.55, dy: 0), with: .color(Trim.straw.opacity(0.55)), lineWidth: 0.9)
        }
        let brass = Gradient(colors: [Trim.bronze, Trim.gold, Trim.straw, Trim.gold, Trim.bronze])
        for y in [-13.0, 13.0] {
            let rim = Path(roundedRect: CGRect(x: -8, y: y - 2, width: 16, height: 4), cornerRadius: 1.6)
            ctx.fill(rim, with: .linearGradient(brass, startPoint: CGPoint(x: -8, y: y), endPoint: CGPoint(x: 8, y: y)))
            ctx.stroke(rim, with: .color(Trim.bronze), lineWidth: 0.8)
        }
    }

    private func drawWinterSnowman(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette
    ) {
        let sc = ForestYardGeometry.depthScale(y: y)
        let wobblePhase = sim.snowmanWobbleTimer > 0 ? sin(sim.snowmanWobbleTimer * 22.0) * min(1.0, sim.snowmanWobbleTimer) * 0.13 : sin(timeSec * 1.1) * 0.014
        let bounceScale = sim.snowmanWobbleTimer > 0 ? (1.0 + abs(sin(sim.snowmanWobbleTimer * 14.0)) * 0.06 * min(1.0, sim.snowmanWobbleTimer)) : 1.0

        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        // Soft snow-mound ground shadow
        ctx.fill(Path(ellipseIn: CGRect(x: -36, y: -8, width: 74, height: 22)), with: .color(palette.groundShadow.swiftUIColor))

        ctx.rotate(by: .radians(wobblePhase))
        ctx.scaleBy(x: 1.0 / bounceScale, y: bounceScale)

        let snowLight = tod == .night ? Color(red: 0.84, green: 0.90, blue: 0.98) : Color(red: 0.985, green: 0.992, blue: 1.0)
        let snowShade = tod == .night ? Color(red: 0.62, green: 0.72, blue: 0.86) : Color(red: 0.82, green: 0.89, blue: 0.96)
        let outline = Color(red: 0.56, green: 0.68, blue: 0.80).opacity(0.55)

        // Twig arms
        let twigCol = Color(red: 0.46, green: 0.32, blue: 0.21)
        var armL = Path()
        armL.move(to: CGPoint(x: -24, y: -44))
        armL.addLine(to: CGPoint(x: -44, y: -56))
        armL.move(to: CGPoint(x: -38, y: -52))
        armL.addLine(to: CGPoint(x: -42, y: -62))
        var armR = Path()
        armR.move(to: CGPoint(x: 24, y: -44))
        armR.addLine(to: CGPoint(x: 45, y: -58))
        armR.move(to: CGPoint(x: 38, y: -53))
        armR.addLine(to: CGPoint(x: 45, y: -65))
        ctx.stroke(armL, with: .color(twigCol), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
        ctx.stroke(armR, with: .color(twigCol), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))

        // Lower body snowball
        let bodyRect = CGRect(x: -31, y: -54, width: 62, height: 56)
        ctx.fill(Path(ellipseIn: bodyRect), with: .linearGradient(Gradient(colors: [snowLight, snowShade]), startPoint: CGPoint(x: -22, y: -50), endPoint: CGPoint(x: 26, y: 2)))
        ctx.stroke(Path(ellipseIn: bodyRect), with: .color(outline), lineWidth: 1.3)

        // Charcoal coat buttons
        let coal = Color(red: 0.24, green: 0.23, blue: 0.27)
        for by in [-36.0, -24.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: -2.8, y: by - 2.8, width: 5.6, height: 5.6)), with: .color(coal))
        }

        // Head snowball
        let headRect = CGRect(x: -22, y: -88, width: 44, height: 42)
        ctx.fill(Path(ellipseIn: headRect), with: .linearGradient(Gradient(colors: [snowLight, snowShade]), startPoint: CGPoint(x: -16, y: -84), endPoint: CGPoint(x: 18, y: -46)))
        ctx.stroke(Path(ellipseIn: headRect), with: .color(outline), lineWidth: 1.3)

        // Cozy red knit scarf + fluttering tail
        let scarfRed = Color(red: 0.85, green: 0.20, blue: 0.24)
        let scarfBand = Path(roundedRect: CGRect(x: -21, y: -54, width: 42, height: 9.5), cornerRadius: 4.5)
        ctx.fill(scarfBand, with: .color(scarfRed))
        var scarfTail = Path()
        scarfTail.move(to: CGPoint(x: 9, y: -48))
        scarfTail.addQuadCurve(to: CGPoint(x: 18, y: -28), control: CGPoint(x: 20, y: -40))
        ctx.stroke(scarfTail, with: .color(scarfRed), style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
        var stripe = Path()
        stripe.move(to: CGPoint(x: -15, y: -49.2))
        stripe.addLine(to: CGPoint(x: 15, y: -49.2))
        ctx.stroke(stripe, with: .color(Color(red: 0.99, green: 0.94, blue: 0.82).opacity(0.8)), style: StrokeStyle(lineWidth: 1.8, dash: [4, 4]))

        // Eyes, rosy winter cheeks, carrot nose & smile
        for sx in [-7.5, 7.5] {
            ctx.fill(Path(ellipseIn: CGRect(x: sx - 2.3, y: -73 - 2.3, width: 4.6, height: 4.6)), with: .color(coal))
            ctx.fill(Path(ellipseIn: CGRect(x: sx * 1.65 - 4.0, y: -67 - 2.5, width: 8.0, height: 5.0)), with: .color(Color(red: 0.96, green: 0.58, blue: 0.58).opacity(0.45)))
        }
        var carrot = Path()
        carrot.move(to: CGPoint(x: 0, y: -69.5))
        carrot.addLine(to: CGPoint(x: 13.5, y: -65.5))
        carrot.addLine(to: CGPoint(x: 0, y: -63.5))
        carrot.closeSubpath()
        ctx.fill(carrot, with: .color(Color(red: 0.94, green: 0.48, blue: 0.16)))
        var smile = Path()
        smile.move(to: CGPoint(x: -6, y: -60))
        smile.addQuadCurve(to: CGPoint(x: 6, y: -60), control: CGPoint(x: 0, y: -55.5))
        ctx.stroke(smile, with: .color(coal), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        // Pine-green winter knit beanie + cream pom-pom
        var beanie = Path()
        beanie.move(to: CGPoint(x: -19, y: -82))
        beanie.addQuadCurve(to: CGPoint(x: 19, y: -82), control: CGPoint(x: 0, y: -112))
        beanie.closeSubpath()
        ctx.fill(beanie, with: .color(Color(red: 0.16, green: 0.48, blue: 0.30)))
        ctx.fill(Path(roundedRect: CGRect(x: -21, y: -86, width: 42, height: 7.5), cornerRadius: 3.6), with: .color(Color(red: 0.98, green: 0.96, blue: 0.92)))
        ctx.fill(Path(ellipseIn: CGRect(x: -5.5, y: -103, width: 11, height: 11)), with: .color(Color(red: 0.99, green: 0.97, blue: 0.93)))
    }

    private func drawVectorSnowflake(
        in ctx: GraphicsContext,
        x: Double,
        y: Double,
        radius: Double,
        rotation: Double,
        color: Color
    ) {
        var fCtx = ctx
        fCtx.translateBy(x: x, y: y)
        fCtx.rotate(by: .radians(rotation))
        var p = Path()
        for k in 0..<3 {
            let ang = Double(k) * .pi / 3.0
            let dx = cos(ang) * radius
            let dy = sin(ang) * radius
            p.move(to: CGPoint(x: -dx, y: -dy))
            p.addLine(to: CGPoint(x: dx, y: dy))
        }
        fCtx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: max(1.1, radius * 0.22), lineCap: .round))
        fCtx.fill(Path(ellipseIn: CGRect(x: -radius * 0.24, y: -radius * 0.24, width: radius * 0.48, height: radius * 0.48)), with: .color(.white.opacity(0.9)))
    }

    private func drawChristmasSnowfall(
        in ctx: GraphicsContext,
        size: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 40, h > 40 else { return }
        let baseAlpha = (tod == .night) ? 0.62 : 0.72
        let snowColor = Color(red: 0.97, green: 0.99, blue: 1.0)

        // Distant soft flakes (24) + foreground drifting flakes (14)
        for i in 0..<38 {
            let fi = Double(i)
            let isNear = i >= 24
            let speed = isNear ? (0.042 + Double(i % 4) * 0.009) : (0.024 + Double(i % 5) * 0.005)
            let seedX = ((fi * 0.61803398875 + 0.13).truncatingRemainder(dividingBy: 1.0))
            let phaseY = (timeSec * speed + (fi * 0.371).truncatingRemainder(dividingBy: 1.0)).truncatingRemainder(dividingBy: 1.0)
            let sway = sin(timeSec * (isNear ? 0.85 : 0.55) + fi * 1.7) * (isNear ? 22.0 : 12.0)
            let px = (seedX * w + sway).truncatingRemainder(dividingBy: w)
            let safeX = px < 0 ? px + w : px
            let py = phaseY * (h + 24.0) - 12.0
            let fade = min(1.0, phaseY * 6.0) * min(1.0, (1.0 - phaseY) * 5.0)
            let r = isNear ? (2.6 + Double(i % 3) * 0.8) : (1.5 + Double(i % 2) * 0.6)

            if isNear && i % 3 == 0 {
                drawVectorSnowflake(
                    in: ctx,
                    x: safeX,
                    y: py,
                    radius: r * 1.35,
                    rotation: timeSec * 0.4 + fi,
                    color: snowColor.opacity(baseAlpha * 0.78 * fade)
                )
            } else {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: safeX - r, y: py - r, width: r * 2, height: r * 2)),
                    with: .color(snowColor.opacity((isNear ? baseAlpha * 0.85 : baseAlpha * 0.52) * fade))
                )
            }
        }
    }

    private func drawCushion(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 96) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 62, ry: 24, y: 10)
        let base = Path(roundedRect: CGRect(x: -56, y: -23, width: 112, height: 47), cornerRadius: 23)
        ctx.fill(base, with: .color(paint.indigo))
        let rim = Path(roundedRect: CGRect(x: -56, y: -29, width: 112, height: 45), cornerRadius: 22)
        ctx.fill(rim, with: .linearGradient(Gradient(colors: [paint.blue, paint.blue, paint.indigo]), startPoint: CGPoint(x: -25, y: -28), endPoint: CGPoint(x: 31, y: 21)))
        ctx.stroke(rim, with: .color(paint.cream.opacity(0.66)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [5, 5]))
        let pillow = Path(roundedRect: CGRect(x: -43, y: -22, width: 86, height: 31), cornerRadius: 15)
        ctx.fill(pillow, with: .linearGradient(Gradient(colors: [paint.glaze, paint.cream, paint.cream]), startPoint: CGPoint(x: 0, y: -22), endPoint: CGPoint(x: 0, y: 10)))
        yardWash(ctx, x: 0, y: -5, rx: 28, ry: 11, color: paint.oak.opacity(0.30))
        ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -7, width: 8, height: 4)), with: .color(paint.glaze))
    }

    private func drawFoodDish(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 76) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 47, ry: 17, y: 6)
        ctx.fill(Path(roundedRect: CGRect(x: -39, y: -11, width: 78, height: 21), cornerRadius: 9), with: .color(paint.bark))
        ctx.fill(Path(roundedRect: CGRect(x: -39, y: -15, width: 78, height: 20), cornerRadius: 9), with: .color(paint.birch))
        for cx in [-18.0, 18.0] {
            var bowl = ctx
            bowl.translateBy(x: cx, y: -14)
            var body = Path()
            body.move(to: CGPoint(x: -16, y: 0))
            body.addQuadCurve(to: CGPoint(x: -10, y: 13), control: CGPoint(x: -15, y: 10))
            body.addQuadCurve(to: CGPoint(x: 10, y: 13), control: CGPoint(x: 0, y: 17))
            body.addQuadCurve(to: CGPoint(x: 16, y: 0), control: CGPoint(x: 15, y: 10))
            body.closeSubpath()
            bowl.fill(body, with: .linearGradient(Gradient(colors: [paint.blue, paint.blue, paint.indigo]), startPoint: CGPoint(x: -11, y: 0), endPoint: CGPoint(x: 13, y: 8)))
            bowl.fill(Path(ellipseIn: CGRect(x: -16, y: -7, width: 32, height: 14)), with: .color(paint.cream))
            let inside = Path(ellipseIn: CGRect(x: -13, y: -5, width: 26, height: 10))
            if cx < 0 {
                bowl.fill(inside, with: .color(paint.bark))
                for (px, py) in [(-7.0, 0.0), (0, -3), (7, 0), (0, 2)] {
                    bowl.fill(Path(ellipseIn: CGRect(x: px - 3, y: py - 2.4, width: 6, height: 4.8)), with: .color(paint.oak))
                }
            } else {
                bowl.fill(inside, with: .linearGradient(Gradient(colors: [palette.pondWaterBot.swiftUIColor, palette.pondWaterTop.swiftUIColor]), startPoint: CGPoint(x: 0, y: -5), endPoint: CGPoint(x: 0, y: 4)))
                bowl.fill(Path(ellipseIn: CGRect(x: -8, y: -3, width: 9, height: 2.5)), with: .color(palette.streamHighlight.swiftUIColor))
            }
        }
    }

    private func drawToyBasket(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 67) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 33, ry: 13, y: 6)
        let opening = Path(ellipseIn: CGRect(x: -28, y: -30, width: 56, height: 15))
        ctx.fill(opening, with: .color(paint.bark))
        ctx.stroke(opening, with: .color(paint.birch), lineWidth: 4)
        // The two balls sit behind the front lip, with a single broad strand on each.
        for (cx, cy, color) in [(-10.0, -27.0, paint.blue), (10.0, -31.0, paint.coral)] {
            var ball = ctx
            ball.translateBy(x: cx, y: cy)
            let shape = Path(ellipseIn: CGRect(x: -12, y: -12, width: 24, height: 24))
            ball.fill(shape, with: .color(color))
            yardWash(ball, x: -3, y: -5, rx: 7, ry: 7, color: paint.cream.opacity(0.47))
            var strand = Path()
            strand.move(to: CGPoint(x: -10, y: 5))
            strand.addQuadCurve(to: CGPoint(x: 6, y: -10), control: CGPoint(x: 4, y: 2))
            ball.stroke(strand, with: .color(paint.cream.opacity(0.75)), lineWidth: 2.6)
        }
        var body = Path()
        body.move(to: CGPoint(x: -27, y: -22))
        body.addLine(to: CGPoint(x: -21, y: 3))
        body.addQuadCurve(to: CGPoint(x: 21, y: 3), control: CGPoint(x: 0, y: 13))
        body.addLine(to: CGPoint(x: 27, y: -22))
        body.addQuadCurve(to: CGPoint(x: -27, y: -22), control: CGPoint(x: 0, y: -11))
        body.closeSubpath()
        ctx.fill(body, with: .linearGradient(Gradient(colors: [paint.oak, paint.birch, paint.oak, paint.bark]), startPoint: CGPoint(x: -27, y: 0), endPoint: CGPoint(x: 30, y: 3)))
        var weave = Path()
        for row in 0..<3 {
            let y = -16.0 + Double(row) * 7
            let w = 25.0 - Double(row) * 2
            weave.move(to: CGPoint(x: -w, y: y))
            weave.addQuadCurve(to: CGPoint(x: w, y: y), control: CGPoint(x: 0, y: y + 10))
        }
        ctx.stroke(weave, with: .color(paint.bark.opacity(0.58)), lineWidth: 1.5)
        var lip = Path()
        lip.move(to: CGPoint(x: -28, y: -22))
        lip.addQuadCurve(to: CGPoint(x: 28, y: -22), control: CGPoint(x: 0, y: -10))
        ctx.stroke(lip, with: .color(paint.oak), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        ctx.stroke(lip, with: .color(paint.birch), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func drawSideTable(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 100) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 59, ry: 25, y: 6)
        for (lx, ly) in [(-35.0, -7.0), (35, -7), (0, 13)] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx * 0.74, y: ly - 43))
            leg.addLine(to: CGPoint(x: lx, y: ly))
            let shade = Gradient(colors: [paint.bark, paint.oak])
            ctx.stroke(leg, with: .linearGradient(shade, startPoint: CGPoint(x: 0, y: ly - 32), endPoint: CGPoint(x: 0, y: ly)), style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
        let edge = Path(ellipseIn: CGRect(x: -54, y: -64, width: 108, height: 45))
        ctx.fill(edge, with: .linearGradient(Gradient(colors: [paint.oak, paint.bark]), startPoint: CGPoint(x: -32, y: 0), endPoint: CGPoint(x: 46, y: 0)))
        let top = Path(ellipseIn: CGRect(x: -54, y: -71, width: 108, height: 44))
        ctx.fill(top, with: .linearGradient(Gradient(colors: [paint.birch, paint.oak]), startPoint: CGPoint(x: -21, y: -64), endPoint: CGPoint(x: 50, y: -22)))
        ctx.stroke(top, with: .color(paint.cream.opacity(0.54)), lineWidth: 1.7)
        var grain = Path()
        grain.move(to: CGPoint(x: -41, y: -58))
        grain.addQuadCurve(to: CGPoint(x: 45, y: -55), control: CGPoint(x: 8, y: -54))
        grain.move(to: CGPoint(x: -43, y: -41))
        grain.addQuadCurve(to: CGPoint(x: 37, y: -40), control: CGPoint(x: -6, y: -44))
        ctx.stroke(grain, with: .color(paint.bark.opacity(0.39)), lineWidth: 1.3)

        yardWash(ctx, x: 7, y: -46, rx: 22, ry: 8, color: paint.bark.opacity(0.65))
        ctx.fill(Path(ellipseIn: CGRect(x: -16, y: -55, width: 33, height: 13)), with: .color(paint.glaze))
        ctx.stroke(Path(ellipseIn: CGRect(x: 6, y: -64, width: 11, height: 11)), with: .color(paint.cream), lineWidth: 3.5)
        let cup = Path(roundedRect: CGRect(x: -11, y: -66, width: 22, height: 18), cornerRadius: 6)
        ctx.fill(cup, with: .linearGradient(Gradient(colors: [paint.cream, paint.cream, paint.glaze]), startPoint: CGPoint(x: -8, y: -64), endPoint: CGPoint(x: 10, y: -55)))
        ctx.fill(Path(ellipseIn: CGRect(x: -11, y: -70, width: 22, height: 9)), with: .color(paint.cream))
        ctx.fill(Path(ellipseIn: CGRect(x: -8, y: -68, width: 16, height: 5)), with: .color(paint.bark))
        ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -59, width: 6, height: 6)), with: .color(paint.coral))
    }

    private func drawGardenBench(in rawCtx: GraphicsContext, x: Double, y: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 112) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 72, ry: 18, y: 8)
        var frame = Path()
        for side in [-1.0, 1.0] {
            frame.move(to: CGPoint(x: side * 48, y: -52))
            frame.addLine(to: CGPoint(x: side * 48, y: 0))
            frame.move(to: CGPoint(x: side * 48, y: -15))
            frame.addQuadCurve(to: CGPoint(x: side * 56, y: 9), control: CGPoint(x: side * 55, y: -6))
        }
        ctx.stroke(frame, with: .color(paint.indigo), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
        let back = Path(roundedRect: CGRect(x: -64, y: -54, width: 128, height: 22), cornerRadius: 5)
        ctx.fill(back, with: .linearGradient(Gradient(colors: [paint.birch, paint.oak]), startPoint: CGPoint(x: -8, y: -53), endPoint: CGPoint(x: 2, y: -29)))
        ctx.stroke(back, with: .color(paint.bark.opacity(0.65)), lineWidth: 1.5)
        for lx in [-48.0, 48.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: lx - 2.2, y: -45, width: 4.4, height: 4.4)), with: .color(paint.bark))
        }
        let front = Path(roundedRect: CGRect(x: -68, y: -21, width: 136, height: 12), cornerRadius: 4)
        ctx.fill(front, with: .color(paint.bark))
        var seat = Path()
        seat.move(to: CGPoint(x: -63, y: -27))
        seat.addLine(to: CGPoint(x: 63, y: -27))
        seat.addLine(to: CGPoint(x: 68, y: -17))
        seat.addLine(to: CGPoint(x: -68, y: -17))
        seat.closeSubpath()
        ctx.fill(seat, with: .linearGradient(Gradient(colors: [paint.oak, paint.birch]), startPoint: CGPoint(x: 0, y: -27), endPoint: CGPoint(x: 0, y: -17)))
        ctx.stroke(seat, with: .color(paint.birch), style: StrokeStyle(lineWidth: 3.4, lineJoin: .round))
    }

    private func drawBirdbath(in rawCtx: GraphicsContext, x: Double, y: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 82) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 32, ry: 13)
        let stone = Gradient(colors: [paint.glaze, paint.cream, paint.glaze])
        let foot = Path(ellipseIn: CGRect(x: -21, y: -6, width: 42, height: 14))
        ctx.fill(foot, with: .linearGradient(Gradient(colors: [paint.cream, paint.glaze]), startPoint: CGPoint(x: 0, y: -4), endPoint: CGPoint(x: 0, y: 5)))
        var stem = Path()
        stem.move(to: CGPoint(x: -13, y: -37))
        stem.addQuadCurve(to: CGPoint(x: -14, y: 1), control: CGPoint(x: -2, y: -12))
        stem.addQuadCurve(to: CGPoint(x: 14, y: 1), control: CGPoint(x: 0, y: 7))
        stem.addQuadCurve(to: CGPoint(x: 13, y: -37), control: CGPoint(x: 2, y: -12))
        stem.closeSubpath()
        ctx.fill(stem, with: .linearGradient(stone, startPoint: CGPoint(x: -12, y: 0), endPoint: CGPoint(x: 7, y: 0)))
        var basin = Path()
        basin.move(to: CGPoint(x: -34, y: -47))
        basin.addCurve(to: CGPoint(x: 34, y: -47), control1: CGPoint(x: -28, y: -16), control2: CGPoint(x: 28, y: -16))
        basin.closeSubpath()
        ctx.fill(basin, with: .linearGradient(stone, startPoint: CGPoint(x: -38, y: -44), endPoint: CGPoint(x: 22, y: -30)))
        let rim = Path(ellipseIn: CGRect(x: -35, y: -60, width: 70, height: 26))
        ctx.fill(rim, with: .color(paint.cream))
        ctx.stroke(rim, with: .color(paint.glaze), lineWidth: 1.6)
        let water = Path(ellipseIn: CGRect(x: -29, y: -56, width: 58, height: 18))
        let reflection = Gradient(colors: [palette.pondWaterBot.swiftUIColor, palette.pondWaterTop.swiftUIColor])
        ctx.fill(water, with: .linearGradient(reflection, startPoint: CGPoint(x: 0, y: -56), endPoint: CGPoint(x: 0, y: -39)))
        ctx.stroke(Path(ellipseIn: CGRect(x: -18, y: -52, width: 21, height: 6)), with: .color(palette.streamHighlight.swiftUIColor), lineWidth: 1.5)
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
        wingCtx.fill(Path(ellipseIn: CGRect(x: -17, y: -7, width: 22, height: 10)), with: .color(Color(red: 0.337, green: 0.514, blue: 0.549)))
        ctx.fill(Path(ellipseIn: CGRect(x: 6, y: -15, width: 4.5, height: 4.5)), with: .color(Color(red: 0.145, green: 0.192, blue: 0.212)))
    }

    private func drawYardBall(in rawCtx: GraphicsContext) {
        let ball = sim.ball
        let sc = ForestYardGeometry.depthScale(y: ball.y)
        let r = 15 * sc
        let sh = max(0.36, 1 - ball.z / 180)
        let scarf = dabingPet.scarfStyle
        yardWash(rawCtx, x: ball.x, y: ball.y + 2, rx: r * 1.4 * sh, ry: r * 0.58 * sh, color: Color(red: 0.11, green: 0.25, blue: 0.19).opacity(0.26 * sh))
        var ctx = rawCtx
        ctx.translateBy(x: ball.x, y: ball.y - ball.z * sc - r)
        let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.fill(circle, with: .radialGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), center: CGPoint(x: -r * 0.3, y: -r * 0.3), startRadius: 1, endRadius: r * 1.2))
        ctx.stroke(circle, with: .color(scarf.dark), lineWidth: 1.4)
        ctx.rotate(by: .radians(ball.spin))
        for i in 0..<3 {
            var thread = Path()
            thread.addArc(center: CGPoint(x: -2 * sc, y: -2 * sc), radius: r * 0.68, startAngle: .radians(0.2), endAngle: .radians(2.2), clockwise: false)
            ctx.stroke(thread, with: .color(i == 0 ? .white.opacity(0.78) : scarf.light), lineWidth: 1.6 * sc)
            ctx.rotate(by: .radians(.pi * 2 / 3))
        }
    }

    // MARK: - Painterly Botanical Tree & Fallen Seed Renderers

    private func drawWorldTree(
        in rawCtx: GraphicsContext,
        tree: ForestTreeInstance,
        ripeFruits: [ForestFruitInstance],
        timeSec: Double,
        tod: ForestTimeOfDay,
        festival: XiaoyaActiveFestival
    ) {
        let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
        let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
        // Include the widest wind-blown crown, its ground shadow and the tree label.
        let bounds = CGRect(x: pos.x - 280 * sc, y: pos.y - 510 * sc, width: 560 * sc, height: 580 * sc)
        guard rawCtx.clipBoundingRect.intersects(bounds) else { return }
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
            showLabel: true,
            thirsty: store.snapshot.isThirsty,
            activePestCount: store.snapshot.activePests.count,
            timeOfDay: tod,
            christmasSeason: festival == .christmas,
            activeFestival: festival
        )
    }

    private func drawFallenSeed(in ctx: GraphicsContext, seed: ForestFruitInstance, timeSec: Double, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: seed.groundY)
        let r = CGFloat(11.5 * sc)
        let gx = CGFloat(seed.groundX)
        let gy = CGFloat(seed.groundY)

        ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 1.25, y: gy + r * 0.4, width: r * 2.5, height: r * 0.72)), with: .color(palette.groundShadow.swiftUIColor))

        let ringR = r * 1.55
        let ringPath = Path(ellipseIn: CGRect(x: gx - ringR, y: gy - ringR, width: ringR * 2, height: ringR * 2))
        ctx.stroke(ringPath, with: .color(Color.white.opacity(0.42)), lineWidth: 3)

        let prog = min(1.0, Double(seed.sproutEnergy) / Double(LittleForestStore.sproutEnergyCost))
        if prog > 0.01 {
            var arc = Path()
            arc.addArc(center: CGPoint(x: gx, y: gy), radius: ringR, startAngle: .radians(-.pi / 2), endAngle: .radians(-.pi / 2 + prog * 2 * .pi), clockwise: false)
            ctx.stroke(arc, with: .color(Color(red: 0.063, green: 0.785, blue: 0.526)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }

        ForestTreeRenderer.drawFruitGlyph(in: ctx, x: gx, y: gy, r: r, species: seed.species)

        if seed.sproutEnergy > 0 {
            let pulse = CGFloat(0.8 + 0.2 * sin(timeSec * 3.2 + Double(seed.id)))
            ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 0.46 * pulse, y: gy - r * 1.15, width: r * 0.44 * pulse, height: r * 0.26)), with: .color(Color(red: 0.133, green: 0.773, blue: 0.369)))
            ctx.fill(Path(ellipseIn: CGRect(x: gx + r * 0.02, y: gy - r * 1.15, width: r * 0.44 * pulse, height: r * 0.26)), with: .color(Color(red: 0.133, green: 0.773, blue: 0.369)))
        }

        ctx.draw(
            Text("\(seed.sproutEnergy)/\(LittleForestStore.sproutEnergyCost)")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.seedTextColor.swiftUIColor),
            at: CGPoint(x: gx, y: gy + ringR + 12)
        )
    }

    // MARK: - Unified Knitted Plush Dabing in the Yard

    private func drawYardDabing(in rawCtx: GraphicsContext, timeSec: Double) {
        guard !dabingPet.isTransitioningForest else { return }
        let sc = sim.dogScale
        let isMoving = hypot(sim.dogVX, sim.dogVY) > 14
        let isSprinting = (sim.dogState == .chase)
        let facingLeft = sim.dogFlipX < 0

        let spriteMode: DabingPetMode
        let pose: DabingYardPose
        switch sim.dogState {
        case .homeSleep, .nap:
            spriteMode = .sleep
            pose = .sleep(flipX: sim.dogState == .nap && !facingLeft)
        case .sit:
            spriteMode = sim.happyTimer > 0 ? .petting : .rest
            pose = .sit(blissful: sim.happyTimer > 0)
        case .eat, .snack:
            spriteMode = .snack
            pose = .eat
        case .drink:
            spriteMode = .drink
            pose = .drink
        case .groom:
            spriteMode = .groom
            pose = .groom
        case .cheer:
            spriteMode = .happy
            pose = .cheer
        case .trick(let trick):
            spriteMode = trick == .stretch ? .stretch : .happy
            switch trick {
            case .wave: pose = .wave
            case .spin: pose = .spin
            case .stretch: pose = .stretch
            }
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
            outfitId: dabingPet.profile.outfitId,
            flipX: facingLeft,
            isDragging: false,
            dragSwingAngle: 0,
            landingBounceAge: nil,
            pawSwatAge: nil,
            lookOffset: .zero,
            actionElapsed: sim.actionElapsed,
            snackFlight: nil,
            particles: [],
            christmasSeason: seasonalTheme.isChristmasSeason,
            activeFestival: seasonalTheme.activeFestival,
            isAirborne: sim.dogZ > 0
        )

        var ctx = rawCtx
        if sim.dogZ > 0 {
            let weight = max(0.55, 1 - sim.dogZ / 130)
            yardWash(ctx, x: sim.dogX, y: sim.dogY + 4, rx: 45 * sc * weight, ry: 13 * sc * weight, color: Color(red: 0.09, green: 0.22, blue: 0.19).opacity(0.28 * weight))
        }
        renderer.drawInWorld(
            in: &ctx,
            x: CGFloat(sim.dogX),
            y: sim.dogFootY,
            scale: sc,
            yardPose: pose
        )
    }

    // MARK: - Bottom-Right Extensible 5-Zone Minimap

    private func drawMinimap(in ctx: GraphicsContext, viewSize: CGSize, palette: ForestPainterlyPalette) {
        let mw: CGFloat = 186
        let mh: CGFloat = 44
        let mx = viewSize.width - mw - 14
        let my = viewSize.height - mh - 52

        let box = Path(roundedRect: CGRect(x: mx, y: my, width: mw, height: mh), cornerRadius: 11)
        ctx.fill(box, with: .color(palette.minimapFill.swiftUIColor))
        ctx.stroke(box, with: .color(palette.minimapStroke.swiftUIColor), lineWidth: 1.3)

        let innerW = mw - 8
        let toMx: (Double) -> CGFloat = { wx in mx + 4 + CGFloat(wx / ForestYardGeometry.worldW) * innerW }
        let toMy: (Double) -> CGFloat = { wy in my + 4 + CGFloat(wy / ForestYardGeometry.worldH) * (mh - 8) }

        // Dynamic proportional zone tint blocks driven by ForestYardGeometry.zones
        for (idx, zoneSpec) in ForestYardGeometry.zones.enumerated() {
            let zx0 = toMx(zoneSpec.minX)
            let zx1 = toMx(zoneSpec.maxX)
            let col = palette.minimapZoneColors[idx % palette.minimapZoneColors.count].swiftUIColor
            ctx.fill(Path(CGRect(x: zx0, y: my + 14, width: max(2, zx1 - zx0), height: mh - 18)), with: .color(col))
        }

        for t in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(t.slot)
            let tx = toMx(pos.x)
            let ty = toMy(pos.y)
            ctx.fill(
                Path(ellipseIn: CGRect(x: tx - 3, y: ty - 3, width: 6, height: 6)),
                with: .color(t.isPrimary ? palette.minimapPrimaryTree.swiftUIColor : palette.minimapSecondaryTree.swiftUIColor)
            )
        }

        let dx = toMx(sim.dogX)
        let dy = toMy(sim.dogY)
        let activeScarf = dabingPet.scarfStyle
        ctx.fill(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(activeScarf.main))
        ctx.stroke(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(.white), lineWidth: 1.2)

        // Active camera viewport rectangle
        let vx0 = max(mx + 2, min(mx + mw - 10, toMx(sim.camX - (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vx1 = max(vx0 + 8, min(mx + mw - 2, toMx(sim.camX + (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vy0 = max(my + 2, min(my + mh - 8, toMy(sim.camY - (Double(viewSize.height) * 0.5) / sim.zoom)))
        let vy1 = max(vy0 + 6, min(my + mh - 2, toMy(sim.camY + (Double(viewSize.height) * 0.5) / sim.zoom)))
        ctx.stroke(Path(CGRect(x: vx0, y: vy0, width: vx1 - vx0, height: vy1 - vy0)), with: .color(Color(red: 0.863, green: 0.604, blue: 0.275)), lineWidth: 1.5)
    }

    // MARK: - Zone 5 (梅亭星畔) & New Year / Spring Festival Scenic Renderers

    private func drawMiniRedLantern(in ctx: GraphicsContext, x: Double, y: Double, scale s: Double) {
        let sc = CGFloat(s)
        var lCtx = ctx
        lCtx.translateBy(x: x, y: y)
        lCtx.scaleBy(x: sc, y: sc)
        // Cord
        var cord = Path()
        cord.move(to: CGPoint(x: 0, y: -14))
        cord.addLine(to: CGPoint(x: 0, y: -8))
        lCtx.stroke(cord, with: .color(Color(red: 0.96, green: 0.78, blue: 0.26)), lineWidth: 1.4)
        // Crimson ribbed globe
        let body = Path(ellipseIn: CGRect(x: -9.5, y: -8.5, width: 19, height: 15.5))
        lCtx.fill(
            body,
            with: .radialGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.46, blue: 0.28), Color(red: 0.86, green: 0.15, blue: 0.18), Color(red: 0.60, green: 0.08, blue: 0.11)]),
                center: CGPoint(x: -2.5, y: -2.5),
                startRadius: 1.5,
                endRadius: 11
            )
        )
        lCtx.stroke(body, with: .color(Color(red: 0.54, green: 0.09, blue: 0.11).opacity(0.8)), lineWidth: 1.0)
        lCtx.stroke(Path(ellipseIn: CGRect(x: -4.2, y: -8.0, width: 8.4, height: 14.5)), with: .color(Color(red: 0.99, green: 0.84, blue: 0.34).opacity(0.65)), lineWidth: 0.9)
        // Gold caps & hanging tassel
        lCtx.fill(Path(roundedRect: CGRect(x: -5.2, y: -9.8, width: 10.4, height: 2.8), cornerRadius: 1.2), with: .color(Color(red: 0.96, green: 0.78, blue: 0.26)))
        lCtx.fill(Path(roundedRect: CGRect(x: -4.8, y: 6.2, width: 9.6, height: 2.8), cornerRadius: 1.2), with: .color(Color(red: 0.96, green: 0.78, blue: 0.26)))
        var tassel = Path()
        tassel.move(to: CGPoint(x: 0, y: 8.8))
        tassel.addLine(to: CGPoint(x: 0, y: 17.5))
        lCtx.stroke(tassel, with: .color(Color(red: 0.96, green: 0.76, blue: 0.24)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    /// Zone 5 Centerpiece: Hand-painted traditional garden viewing pavilion (望星赏梅亭)
    private func drawViewingPavilion(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival
    ) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 242) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 137, ry: 32, y: 20)
        let stone = Gradient(colors: [paint.cream, paint.glaze])
        for (w, y, h) in [(120.0, -8.0, 29.0), (104, -20, 20), (31, 3, 12), (37, 15, 12)] {
            let block = Path(roundedRect: CGRect(x: -w, y: y, width: 2 * w, height: h), cornerRadius: min(6, h / 4))
            ctx.fill(block, with: .linearGradient(stone, startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + h * 0.68)))
            ctx.stroke(block, with: .color(paint.bark.opacity(0.42)), lineWidth: 1.2)
            ctx.fill(Path(roundedRect: CGRect(x: -w, y: y, width: 2 * w, height: h * 0.44), cornerRadius: 4), with: .color(paint.cream))
        }

        // Shade the timber under the eaves. Keep a clear opening above the entrance steps.
        let timber = tod == .night ? Color(red: 0.35, green: 0.19, blue: 0.20) : Color(red: 0.57, green: 0.26, blue: 0.18)
        let dark = tod == .night ? Color(red: 0.20, green: 0.14, blue: 0.20) : Color(red: 0.39, green: 0.17, blue: 0.15)
        let wood = Gradient(colors: [timber, paint.coral, timber, dark])
        for side in [-1.0, 1.0] {
            let px = side * 84
            ctx.fill(Path(CGRect(x: side * 65 - 5, y: -116, width: 10, height: 97)), with: .color(dark))
            let pillar = Path(CGRect(x: px - 7, y: -116, width: 14, height: 101))
            ctx.fill(pillar, with: .linearGradient(wood, startPoint: CGPoint(x: px - 7, y: 0), endPoint: CGPoint(x: px + 7, y: 0)))
            ctx.fill(Path(roundedRect: CGRect(x: px - 11, y: -22, width: 22, height: 11), cornerRadius: 3), with: .color(paint.glaze))
            ctx.fill(Path(roundedRect: CGRect(x: px - 9, y: -25, width: 18, height: 5), cornerRadius: 2), with: .color(paint.oak))
            var bracket = Path()
            bracket.move(to: CGPoint(x: px, y: -76))
            bracket.addQuadCurve(to: CGPoint(x: side * 45, y: -110), control: CGPoint(x: side * 78, y: -103))
            bracket.addLine(to: CGPoint(x: px, y: -110))
            bracket.closeSubpath()
            ctx.fill(bracket, with: .color(timber))
            ctx.fill(Path(roundedRect: CGRect(x: px - 15, y: -107, width: 30, height: 8), cornerRadius: 2), with: .color(paint.oak))
        }
        ctx.fill(Path(roundedRect: CGRect(x: -69, y: -56, width: 138, height: 7), cornerRadius: 3), with: .color(paint.bark))
        ctx.fill(Path(roundedRect: CGRect(x: -57, y: -35, width: 114, height: 9), cornerRadius: 3), with: .color(paint.oak))
        for start in [-84.0, 32.0] {
            for bx in stride(from: start + 8, through: start + 48, by: 13) {
                ctx.fill(Path(CGRect(x: bx - 2, y: -39, width: 4, height: 24)), with: .color(paint.bark))
            }
            let rail = Path(roundedRect: CGRect(x: start, y: -45, width: 52, height: 7), cornerRadius: 2.5)
            ctx.fill(rail, with: .linearGradient(Gradient(colors: [paint.birch, paint.bark]), startPoint: CGPoint(x: 0, y: -45), endPoint: CGPoint(x: 0, y: -38)))
        }
        let beam = Path(roundedRect: CGRect(x: -101, y: -122, width: 202, height: 17), cornerRadius: 4)
        ctx.fill(beam, with: .color(dark))
        ctx.fill(Path(CGRect(x: -95, y: -110, width: 190, height: 3)), with: .color(paint.oak))
        let sway = sin(timeSec * 2.0) * 2.6
        if tod.isLanternLit || festival == .springFestival || festival == .newYear {
            let light = Color(red: 1, green: 0.77, blue: 0.34)
            yardWash(ctx, x: sway, y: -84, rx: 48, ry: 49, color: light.opacity(tod.isLanternLit ? 0.52 : 0.22))
        }
        drawMiniRedLantern(in: ctx, x: sway, y: -84, scale: 1.2)

        // Both tiers share a curved fascia and fine raised seams that fan out with the roof pitch.
        let slate = tod == .night ? Color(red: 0.13, green: 0.25, blue: 0.34) : Color(red: 0.17, green: 0.35, blue: 0.39)
        let jade = tod == .night ? Color(red: 0.26, green: 0.42, blue: 0.48) : Color(red: 0.32, green: 0.55, blue: 0.55)
        func roofTier(peak: CGFloat, neck: CGFloat, width: CGFloat, edge: CGFloat, ribs: Int) {
            var roof = Path()
            roof.move(to: CGPoint(x: -width, y: edge - 13))
            roof.addQuadCurve(to: CGPoint(x: -neck, y: peak), control: CGPoint(x: -width * 0.74, y: edge - 16))
            roof.addLine(to: CGPoint(x: neck, y: peak))
            roof.addQuadCurve(to: CGPoint(x: width, y: edge - 13), control: CGPoint(x: width * 0.74, y: edge - 16))
            var lip = Path()
            lip.move(to: CGPoint(x: width, y: edge - 13))
            lip.addCurve(to: CGPoint(x: -width, y: edge - 13), control1: CGPoint(x: width * 0.77, y: edge + 5), control2: CGPoint(x: -width * 0.77, y: edge + 5))
            roof.addCurve(to: CGPoint(x: -width, y: edge - 13), control1: CGPoint(x: width * 0.77, y: edge + 5), control2: CGPoint(x: -width * 0.77, y: edge + 5))
            roof.closeSubpath()
            ctx.fill(roof, with: .linearGradient(Gradient(colors: [jade, slate]), startPoint: CGPoint(x: -width * 0.58, y: peak), endPoint: CGPoint(x: width * 0.72, y: edge)))
            var ridges = Path()
            for i in -ribs...ribs {
                let t = CGFloat(i) / CGFloat(ribs)
                ridges.move(to: CGPoint(x: neck * t * 0.88, y: peak + 3))
                ridges.addQuadCurve(to: CGPoint(x: width * 0.84 * t, y: edge - 6 * t * t), control: CGPoint(x: width * 0.43 * t, y: edge - 11))
            }
            ctx.stroke(ridges, with: .color(paint.cream.opacity(0.21)), lineWidth: 2.3)
            ctx.stroke(lip, with: .color(slate), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            ctx.stroke(lip, with: .color(paint.birch.opacity(0.84)), lineWidth: 1.8)
        }
        roofTier(peak: -166, neck: 68, width: 134, edge: -117, ribs: 7)
        roofTier(peak: -214, neck: 3, width: 86, edge: -155, ribs: 4)
        ctx.fill(Path(roundedRect: CGRect(x: -9, y: -217, width: 18, height: 6), cornerRadius: 3), with: .color(paint.oak))
        ctx.fill(Path(ellipseIn: CGRect(x: -5.5, y: -226, width: 11, height: 11)), with: .color(paint.birch))

        let plaque = Path(roundedRect: CGRect(x: -36, y: -122, width: 72, height: 22), cornerRadius: 5)
        ctx.fill(plaque, with: .color(festival == .springFestival ? timber : Color(red: 0.18, green: 0.29, blue: 0.34)))
        ctx.stroke(plaque, with: .color(paint.birch), lineWidth: 2)
        let plaqueTitle = festival == .springFestival ? "迎春亭" : (festival == .newYear ? "星愿亭" : "望星亭")
        ctx.draw(Text(plaqueTitle).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1, green: 0.91, blue: 0.67)), at: CGPoint(x: 0, y: -111))

        // Festival-specific pavilion roof accents
        if festival == .springFestival {
            let eaveSway = sin(timeSec * 2.3 + 0.8) * 2.4
            for ex in [-118.0, 118.0] {
                drawMiniRedLantern(in: ctx, x: ex + eaveSway, y: -108, scale: 0.92)
            }
        } else if festival == .newYear {
            // Twinkling champagne-gold starlight bulbs along lower roof eaves
            for (idx, bx) in [-108.0, -76, -46, 46, 76, 108].enumerated() {
                let by = -116.0 - 6 * pow(bx / 108, 2)
                let pulse = 0.55 + 0.45 * sin(timeSec * 3.0 + Double(idx) * 0.9)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bx - 8, y: by - 8, width: 16, height: 16)),
                    with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.46).opacity(0.45 * pulse), .clear]), center: CGPoint(x: bx, y: by), startRadius: 1, endRadius: 8)
                )
                ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.6, y: by - 2.6, width: 5.2, height: 5.2)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.52)))
            }
        } else if festival == .christmas {
            let snowCol = Color(red: 0.96, green: 0.985, blue: 1.0).opacity(tod == .night ? 0.65 : 0.88)
            var ridge = Path()
            ridge.move(to: CGPoint(x: -82, y: -161))
            ridge.addQuadCurve(to: CGPoint(x: 0, y: -214), control: CGPoint(x: -40, y: -178))
            ridge.addQuadCurve(to: CGPoint(x: 82, y: -161), control: CGPoint(x: 40, y: -178))
            ctx.stroke(ridge, with: .color(snowCol), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        }
    }

    /// Graceful swaying emerald bamboo cluster framing Zone 5's pavilion
    private func drawBambooCluster(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, seed: Int) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 190) else { return }
        let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: x / ForestYardGeometry.worldW)
        let dark = tod == .night ? Color(red: 0.13, green: 0.31, blue: 0.30) : Color(red: 0.21, green: 0.46, blue: 0.32)
        let green = tod == .night ? Color(red: 0.22, green: 0.47, blue: 0.41) : Color(red: 0.33, green: 0.60, blue: 0.36)
        let light = tod == .night ? Color(red: 0.36, green: 0.55, blue: 0.44) : Color(red: 0.58, green: 0.75, blue: 0.41)
        yardWash(ctx, x: 5, y: 2, rx: 49, ry: 11, color: dark.opacity(0.33))

        // A small fan of pointed leaves, repeated at alternating nodes on the swaying culms.
        struct Bamboo {
            static let spray: Path = {
                var path = Path()
                for (dx, dy) in [(18.0, -19.0), (30, -7), (23, 8)] {
                    path.move(to: .zero)
                    path.addQuadCurve(to: CGPoint(x: dx, y: dy), control: CGPoint(x: dx * 0.43, y: dy * 0.5 - 10))
                    path.addQuadCurve(to: .zero, control: CGPoint(x: dx * 0.48, y: dy * 0.5 + 3))
                    path.closeSubpath()
                }
                return path
            }()
        }
        let stalks: [(x: CGFloat, h: CGFloat, lean: CGFloat)] = [(-18, 119, -17), (-5, 144, -5), (8, 129, 12), (21, 100, 21)]
        var nodes = Path()
        var leaves = [Path(), Path(), Path()]
        for (i, st) in stalks.enumerated() {
            let tip = st.lean + wind * 6 + sin(timeSec * 1.8 + Double(seed + i)) * 2
            var stem = Path()
            stem.move(to: CGPoint(x: st.x, y: 1))
            stem.addQuadCurve(to: CGPoint(x: st.x + tip, y: -st.h), control: CGPoint(x: st.x + tip * 0.36, y: -st.h * 0.5))
            ctx.stroke(stem, with: .linearGradient(Gradient(colors: [dark, green, light]), startPoint: CGPoint(x: st.x, y: 0), endPoint: CGPoint(x: st.x, y: -st.h)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            for n in 1...5 {
                let t = CGFloat(n) * 0.2
                let nx = st.x + tip * (0.72 * t + 0.28 * t * t)
                let ny = -st.h * t
                nodes.move(to: CGPoint(x: nx - 3, y: ny))
                nodes.addLine(to: CGPoint(x: nx + 3, y: ny))
                guard n >= 2 else { continue }
                let sign: CGFloat = (n + i).isMultiple(of: 2) ? 1 : -1
                let size = 0.8 + 0.08 * CGFloat((i + n) % 4)
                let transform = CGAffineTransform(translationX: nx, y: ny).scaledBy(x: sign * size, y: size)
                leaves[(i + n) % 3].addPath(Bamboo.spray, transform: transform)
            }
        }
        ctx.stroke(nodes, with: .color(light), lineWidth: 2)
        for (path, tint) in zip(leaves, [dark, green, light]) { ctx.fill(path, with: .color(tint)) }
    }

    /// Sculptural winter crimson plum blossom tree (红梅) framing Zone 5's pavilion
    private func drawWinterPlumTree(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        flip: Bool,
        festival: XiaoyaActiveFestival
    ) {
        guard var ctx = yardPropContext(rawCtx, x: x, y: y, extent: 184) else { return }
        let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: x / ForestYardGeometry.worldW)
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 39, ry: 11)
        ctx.scaleBy(x: flip ? -1 : 1, y: 1)
        let bark = tod == .night ? Color(red: 0.21, green: 0.17, blue: 0.23) : Color(red: 0.35, green: 0.21, blue: 0.18)
        let sway = CGFloat(wind * (flip ? -3.5 : 3.5))

        var trunk = Path()
        trunk.move(to: CGPoint(x: -21, y: 3))
        trunk.addCurve(to: CGPoint(x: 5, y: -57), control1: CGPoint(x: -10, y: -9), control2: CGPoint(x: -18, y: -37))
        trunk.addQuadCurve(to: CGPoint(x: 6, y: -87), control: CGPoint(x: 17, y: -69))
        trunk.addQuadCurve(to: CGPoint(x: 16, y: -55), control: CGPoint(x: 23, y: -72))
        trunk.addCurve(to: CGPoint(x: 7, y: 3), control1: CGPoint(x: 3, y: -39), control2: CGPoint(x: -7, y: -9))
        trunk.addQuadCurve(to: CGPoint(x: -21, y: 3), control: CGPoint(x: -9, y: 7))
        ctx.fill(trunk, with: .linearGradient(Gradient(colors: [paint.bark, bark, bark]), startPoint: CGPoint(x: -14, y: -23), endPoint: CGPoint(x: 8, y: -12)))
        ctx.translateBy(x: 8, y: -57)
        ctx.rotate(by: .radians(sway / 91))
        ctx.translateBy(x: -8, y: 57)
        var limbs = Path()
        limbs.move(to: CGPoint(x: 10, y: -56))
        limbs.addQuadCurve(to: CGPoint(x: -22, y: -129), control: CGPoint(x: 14, y: -93))
        limbs.move(to: CGPoint(x: 8, y: -53))
        limbs.addQuadCurve(to: CGPoint(x: 54, y: -100), control: CGPoint(x: 40, y: -69))
        limbs.move(to: CGPoint(x: 3, y: -84))
        limbs.addQuadCurve(to: CGPoint(x: -58, y: -101), control: CGPoint(x: -29, y: -77))
        ctx.stroke(limbs, with: .color(bark), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        var twigs = Path()
        for (sx, sy, ex, ey) in [(-24.0, -85.0, -47.0, -132.0), (-49, -96, -77, -91), (-13, -116, -4, -151), (-9, -108, 23, -123), (35, -75, 38, -134), (41, -84, 64, -78), (-24, -84, -37, -68)] {
            twigs.move(to: CGPoint(x: sx, y: sy))
            twigs.addQuadCurve(to: CGPoint(x: ex, y: ey), control: CGPoint(x: sx + (ex - sx) * 0.75, y: sy - 7))
        }
        ctx.stroke(twigs, with: .color(bark), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

        // Cache the small five-lobed flowers by colour. Only the bough transform changes per frame.
        struct Plum {
            static let flowers: [Path] = {
                var bloom = Path()
                bloom.move(to: CGPoint(x: 0, y: -0.55))
                for i in 0..<5 {
                    let angle = CGFloat(i) * .pi * 0.4
                    let a = angle + .pi * 0.2
                    let b = angle + .pi * 0.4
                    bloom.addQuadCurve(to: CGPoint(x: sin(b) * 0.55, y: -cos(b) * 0.55), control: CGPoint(x: sin(a) * 1.74, y: -cos(a) * 1.74))
                }
                bloom.closeSubpath()
                var layers = [Path(), Path(), Path(), Path()]
                let groups: [(CGFloat, CGFloat)] = [(-60, -99), (-36, -119), (-37, -81), (-18, -100), (-10, -132), (10, -116), (37, -112), (48, -87), (23, -70)]
                for (i, center) in groups.enumerated() {
                    let shift = CGFloat(i % 3) * 0.7
                    for (j, radius) in [9.0, 7.0, 5.4, 8.4, 5.0].enumerated() {
                        let angle = shift + CGFloat(j) * 1.53
                        let d: CGFloat = j == 4 ? 0 : 9.5
                        let px = center.0 + cos(angle) * d
                        let py = center.1 + sin(angle) * d
                        let stamp = CGAffineTransform(translationX: px, y: py).rotated(by: angle).scaledBy(x: radius, y: radius)
                        layers[(i + j) % 3].addPath(bloom, transform: stamp)
                        if radius > 6 { layers[3].addEllipse(in: CGRect(x: px - 1.7, y: py - 1.7, width: 3.4, height: 3.4)) }
                    }
                }
                return layers
            }()
        }
        let tint = tod == .night ? 0.38 : 0.08
        let colors = [0xBA3759, 0xEC637B, 0xFFB1B4, 0xFFDD86] as [UInt32]
        for (path, hex) in zip(Plum.flowers, colors) {
            let color = ForestRGBA(hex: hex).blended(with: palette.bridgeWoodTop, factor: tint)
            ctx.fill(path, with: .color(color.swiftUIColor))
        }

        // Red wish ribbons flutter on plum branches during Spring Festival
        if festival == .springFestival {
            for (rx, ry) in [(-32.0, -90.0), (34.0, -84.0)] {
                let rSway = sin(timeSec * 3.4 + rx) * 3.2
                var rib = Path()
                rib.move(to: CGPoint(x: rx, y: ry))
                rib.addQuadCurve(to: CGPoint(x: rx + rSway, y: ry + 20), control: CGPoint(x: rx + rSway * 0.4, y: ry + 10))
                ctx.stroke(rib, with: .color(Color(red: 0.90, green: 0.18, blue: 0.22)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            }
        }
    }

    /// Zone 5 Interactive Prop: Wish Wind Chime Rack (许愿风铃架)
    private func drawWindChimeRack(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival
    ) {
        guard let ctx = yardPropContext(rawCtx, x: x, y: y, extent: 118) else { return }
        let paint = YardMaterials(palette)
        let wood = Gradient(colors: [paint.birch, paint.oak, paint.bark])
        yardShadow(ctx, palette, rx: 49, ry: 10)
        for px in [-38.0, 38.0] {
            let post = Path(roundedRect: CGRect(x: px - 4.5, y: -99, width: 9, height: 102), cornerRadius: 3)
            ctx.fill(post, with: .linearGradient(wood, startPoint: CGPoint(x: px - 5, y: 0), endPoint: CGPoint(x: px + 4, y: 0)))
            ctx.fill(Path(roundedRect: CGRect(x: px - 7, y: -6, width: 14, height: 10), cornerRadius: 3), with: .color(paint.glaze))
            ctx.fill(Path(roundedRect: CGRect(x: px - 7, y: -85, width: 14, height: 4), cornerRadius: 2), with: .color(paint.bark))
        }
        var bar = Path()
        bar.move(to: CGPoint(x: -51, y: -94))
        bar.addQuadCurve(to: CGPoint(x: 51, y: -94), control: CGPoint(x: 0, y: -86))
        ctx.stroke(bar, with: .linearGradient(wood, startPoint: CGPoint(x: 0, y: -98), endPoint: CGPoint(x: 0, y: -85)), style: StrokeStyle(lineWidth: 10, lineCap: .round))
        ctx.stroke(bar, with: .color(paint.cream.opacity(0.37)), lineWidth: 1.3)

        let swingBoost = sim.chimeSwingTimer > 0 ? sin(sim.chimeSwingTimer * 16.0) * min(1.0, sim.chimeSwingTimer) * 0.32 : 0.0
        let festive = festival == .springFestival
        let bellColors = festive ? [paint.coral, paint.birch, paint.coral, paint.birch] : [paint.blue, paint.coral, paint.birch, palette.midWoodTones[0].swiftUIColor]
        for i in 0..<4 {
            var chime = ctx
            let a = sin(timeSec * 2.1 + Double(i) * 0.85) * 0.08
            let long = i.isMultiple(of: 2)
            chime.translateBy(x: -25.5 + Double(i) * 17, y: -86)
            chime.rotate(by: .radians(a + swingBoost * (long ? 1 : -0.85)))
            let length: CGFloat = long ? 23 : 14
            chime.fill(Path(CGRect(x: -0.8, y: 0, width: 1.6, height: length + 19)), with: .color(paint.bark))
            chime.translateBy(x: 0, y: length)
            var dome = Path()
            dome.move(to: CGPoint(x: -7, y: 10))
            dome.addCurve(to: CGPoint(x: 7, y: 10), control1: CGPoint(x: -7, y: -7), control2: CGPoint(x: 7, y: -7))
            dome.closeSubpath()
            let glass = Gradient(colors: [paint.cream, bellColors[i]])
            chime.fill(dome, with: .radialGradient(glass, center: CGPoint(x: -2, y: 2), startRadius: 1, endRadius: 7))
            chime.stroke(dome, with: .color(paint.bark.opacity(0.65)), lineWidth: 1.2)
            chime.fill(Path(ellipseIn: CGRect(x: -7, y: 8, width: 14, height: 4)), with: .color(paint.bark))
            chime.fill(Path(ellipseIn: CGRect(x: -2.4, y: 10, width: 4.8, height: 4.8)), with: .color(paint.birch))
            chime.rotate(by: .radians(a * 1.6))
            let slip = Path(roundedRect: CGRect(x: -4, y: 18, width: 8, height: 22), cornerRadius: 1.6)
            chime.fill(slip, with: .color(festive ? paint.coral : paint.cream))
            chime.fill(Path(ellipseIn: CGRect(x: -2.1, y: 21, width: 4.2, height: 4.2)), with: .color(festive ? paint.birch : bellColors[i]))
            chime.fill(Path(CGRect(x: -3.8, y: 35, width: 7.6, height: 2)), with: .color(festive ? paint.birch : bellColors[i]))
        }
    }

    /// Zone 5 Interactive Prop: Starlight Firework & Sky Lantern Terrace Stand (星愿烟花台)
    private func drawFireworkStand(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette,
        festival: XiaoyaActiveFestival
    ) {
        guard var ctx = yardPropContext(rawCtx, x: x, y: y, extent: 109) else { return }
        let paint = YardMaterials(palette)
        yardShadow(ctx, palette, rx: 43, ry: 13, y: 5)
        let bounce = sim.festivePropBounceTimer > 0 ? (1.0 + abs(sin(sim.festivePropBounceTimer * 14.0)) * 0.08 * min(1.0, sim.festivePropBounceTimer)) : 1.0
        ctx.scaleBy(x: 1.0 / bounce, y: bounce)
        let wood = Gradient(colors: [paint.birch, paint.oak, paint.bark])
        ctx.fill(Path(ellipseIn: CGRect(x: -36, y: -34, width: 72, height: 19)), with: .color(paint.bark))

        // A fan of three paper rockets above a wooden box, with the label on its front face.
        let festive = festival == .springFestival
        let gold = Color(red: 1, green: 0.85, blue: 0.48)
        for i in -1...1 {
            var rocket = ctx
            rocket.translateBy(x: CGFloat(i) * 15, y: -19)
            rocket.rotate(by: .radians(Double(i) * 0.27))
            let length: CGFloat = i == 0 ? 43 : 31
            let paper = i == 0 && !festive ? paint.indigo : paint.coral
            let body = Path(roundedRect: CGRect(x: -7, y: -length, width: 14, height: length), cornerRadius: 2)
            rocket.fill(body, with: .color(paper))
            rocket.fill(body, with: .linearGradient(Gradient(colors: [paint.cream.opacity(0.35), .clear, paint.bark.opacity(0.38)]), startPoint: CGPoint(x: -7, y: 0), endPoint: CGPoint(x: 7, y: 0)))
            rocket.fill(Path(CGRect(x: -7, y: -length + 5, width: 14, height: 3)), with: .color(paint.birch))
            rocket.fill(Path(CGRect(x: -7, y: -length + 15, width: 14, height: 2)), with: .color(paint.birch))
            var cap = Path()
            cap.move(to: CGPoint(x: -10, y: -length))
            cap.addLine(to: CGPoint(x: 0, y: -length - 14))
            cap.addLine(to: CGPoint(x: 10, y: -length))
            cap.addQuadCurve(to: CGPoint(x: -10, y: -length), control: CGPoint(x: 0, y: -length + 3))
            rocket.fill(cap, with: .linearGradient(wood, startPoint: CGPoint(x: -6, y: 0), endPoint: CGPoint(x: 10, y: 0)))
            let spark = 0.62 + 0.38 * sin(timeSec * 3.8 + Double(i) * 1.4)
            yardWash(rocket, x: 0, y: -length - 15, rx: 9, ry: 9, color: gold.opacity((tod.isLanternLit ? 0.74 : 0.40) * spark))
            rocket.fill(Path(ellipseIn: CGRect(x: -2, y: -length - 17, width: 4, height: 4)), with: .color(gold.opacity(spark)))
        }
        let base = Path(roundedRect: CGRect(x: -35, y: -24, width: 70, height: 28), cornerRadius: 5)
        ctx.fill(base, with: .linearGradient(wood, startPoint: CGPoint(x: -26, y: -24), endPoint: CGPoint(x: 25, y: 6)))
        ctx.fill(Path(roundedRect: CGRect(x: -38, y: -27, width: 76, height: 7), cornerRadius: 3), with: .color(paint.birch))
        let tag = Path(roundedRect: CGRect(x: -31, y: -18, width: 62, height: 19), cornerRadius: 4)
        let enamel = festive ? Color(red: 0.67, green: 0.14, blue: 0.13) : Color(red: 0.17, green: 0.27, blue: 0.39)
        ctx.fill(tag, with: .color(enamel))
        ctx.stroke(tag, with: .color(gold), lineWidth: 1.3)
        ctx.draw(Text("点放烟花").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1, green: 0.94, blue: 0.75)), at: CGPoint(x: 0, y: -8.5))
    }

    /// Seasonal Front-Courtyard Interactive Prop (New Year): 跨年星光礼花箱
    private func drawNewYearFireworkBox(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette
    ) {
        let sc = ForestYardGeometry.depthScale(y: y)
        let bounce = sim.festivePropBounceTimer > 0 ? (1.0 + abs(sin(sim.festivePropBounceTimer * 15.0)) * 0.09 * min(1.0, sim.festivePropBounceTimer)) : 1.0
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -8, width: 84, height: 22)), with: .color(palette.groundShadow.swiftUIColor))
        ctx.scaleBy(x: 1.0 / bounce, y: bounce)

        let navyLight = Color(red: 0.22, green: 0.36, blue: 0.66)
        let navyDeep = Color(red: 0.12, green: 0.20, blue: 0.42)
        let gold = Color(red: 0.98, green: 0.82, blue: 0.30)

        // Gift-styled midnight-blue firework box
        let box = Path(roundedRect: CGRect(x: -32, y: -44, width: 64, height: 46), cornerRadius: 7)
        ctx.fill(box, with: .linearGradient(Gradient(colors: [navyLight, navyDeep]), startPoint: CGPoint(x: -28, y: -44), endPoint: CGPoint(x: 28, y: 2)))
        ctx.stroke(box, with: .color(gold), lineWidth: 1.6)

        // Vertical & horizontal gold ribbon bands
        ctx.fill(Path(CGRect(x: -5, y: -44, width: 10, height: 46)), with: .color(gold.opacity(0.92)))
        ctx.fill(Path(CGRect(x: -32, y: -27, width: 64, height: 9)), with: .color(gold.opacity(0.92)))

        // 3 celebratory rocket cones peeking out the top
        for (idx, rx) in [-16.0, 0.0, 16.0].enumerated() {
            let h = idx == 1 ? 26.0 : 19.0
            let tube = Path(roundedRect: CGRect(x: rx - 5, y: -44 - h, width: 10, height: h), cornerRadius: 2.5)
            ctx.fill(tube, with: .color(idx == 1 ? Color(red: 0.90, green: 0.24, blue: 0.28) : Color(red: 0.96, green: 0.72, blue: 0.22)))
            var cone = Path()
            cone.move(to: CGPoint(x: rx - 6.5, y: -44 - h))
            cone.addLine(to: CGPoint(x: rx, y: -56 - h))
            cone.addLine(to: CGPoint(x: rx + 6.5, y: -44 - h))
            cone.closeSubpath()
            ctx.fill(cone, with: .color(gold))
        }

        // Glowing 2027 plaque on front
        let plaque = Path(roundedRect: CGRect(x: -24, y: -33, width: 48, height: 20), cornerRadius: 6)
        ctx.fill(plaque, with: .color(navyDeep))
        ctx.stroke(plaque, with: .color(gold), lineWidth: 1.3)
        ctx.draw(Text("2027").font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1.0, green: 0.92, blue: 0.50)), at: CGPoint(x: 0, y: -23))

        // Twinkling halo above center rocket
        let tw = 0.55 + 0.45 * sin(timeSec * 4.5)
        ctx.fill(
            Path(ellipseIn: CGRect(x: -16, y: -96, width: 32, height: 32)),
            with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.46).opacity((tod.isLanternLit ? 0.65 : 0.42) * tw), .clear]), center: CGPoint(x: 0, y: -80), startRadius: 1, endRadius: 16)
        )
    }

    /// Seasonal Front-Courtyard Interactive Prop (Spring Festival): 新春大福鼓与糖葫芦架
    private func drawSpringFestivalDrumAndStall(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        timeSec: Double,
        tod: ForestTimeOfDay,
        palette: ForestPainterlyPalette
    ) {
        let sc = ForestYardGeometry.depthScale(y: y)
        let wobble = sim.festivePropBounceTimer > 0 ? sin(sim.festivePropBounceTimer * 24.0) * min(1.0, sim.festivePropBounceTimer) * 0.11 : 0.0
        let bounce = sim.festivePropBounceTimer > 0 ? (1.0 + abs(sin(sim.festivePropBounceTimer * 18.0)) * 0.08 * min(1.0, sim.festivePropBounceTimer)) : 1.0
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -50, y: -8, width: 100, height: 24)), with: .color(palette.groundShadow.swiftUIColor))

        // Miniature Tanghulu (candied hawthorn) rack perched cheerfully to the right!
        let standX: CGFloat = 38
        var pole = Path()
        pole.move(to: CGPoint(x: standX, y: 2))
        pole.addLine(to: CGPoint(x: standX, y: -58))
        ctx.stroke(pole, with: .color(Color(red: 0.58, green: 0.36, blue: 0.20)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
        ctx.fill(Path(ellipseIn: CGRect(x: standX - 9, y: -64, width: 18, height: 14)), with: .color(Color(red: 0.86, green: 0.66, blue: 0.36)))
        for ang in [-0.55, 0.0, 0.52] as [Double] {
            var thCtx = ctx
            thCtx.translateBy(x: standX, y: -58)
            thCtx.rotate(by: .radians(ang))
            var stick = Path()
            stick.move(to: .zero)
            stick.addLine(to: CGPoint(x: 0, y: -24))
            thCtx.stroke(stick, with: .color(Color(red: 0.84, green: 0.68, blue: 0.44)), lineWidth: 1.6)
            for k in 0..<3 {
                let by = -9.0 - Double(k) * 6.5
                thCtx.fill(Path(ellipseIn: CGRect(x: -3.6, y: by - 3.6, width: 7.2, height: 7.2)), with: .color(Color(red: 0.88, green: 0.14, blue: 0.18)))
                thCtx.fill(Path(ellipseIn: CGRect(x: -1.6, y: by - 2.0, width: 2.0, height: 2.0)), with: .color(.white.opacity(0.72)))
            }
        }

        // Ceremonial Crimson-Gold Spring Festival Drum (新春大福鼓)
        var dCtx = ctx
        dCtx.translateBy(x: -8, y: 0)
        dCtx.rotate(by: .radians(wobble))
        dCtx.scaleBy(x: 1.0 / bounce, y: bounce)

        let woodDark = Color(red: 0.46, green: 0.24, blue: 0.14)
        let drumRedLight = Color(red: 0.94, green: 0.22, blue: 0.22)
        let drumRedDeep = Color(red: 0.66, green: 0.10, blue: 0.12)
        let gold = Color(red: 0.98, green: 0.82, blue: 0.30)

        // Crossed wooden X-stand legs
        var legL = Path()
        legL.move(to: CGPoint(x: -24, y: 2))
        legL.addLine(to: CGPoint(x: 18, y: -38))
        var legR = Path()
        legR.move(to: CGPoint(x: 24, y: 2))
        legR.addLine(to: CGPoint(x: -18, y: -38))
        dCtx.stroke(legL, with: .color(woodDark), style: StrokeStyle(lineWidth: 6.0, lineCap: .round))
        dCtx.stroke(legR, with: .color(woodDark), style: StrokeStyle(lineWidth: 6.0, lineCap: .round))

        // Plump crimson drum barrel
        let barrel = Path(ellipseIn: CGRect(x: -32, y: -66, width: 64, height: 50))
        dCtx.fill(barrel, with: .linearGradient(Gradient(colors: [drumRedLight, drumRedDeep]), startPoint: CGPoint(x: -26, y: -64), endPoint: CGPoint(x: 26, y: -18)))
        dCtx.stroke(barrel, with: .color(gold), lineWidth: 1.6)

        // Cream parchment drumhead face with auspicious 「福」 character
        let face = Path(ellipseIn: CGRect(x: -22, y: -60, width: 44, height: 38))
        dCtx.fill(face, with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.97, blue: 0.88), Color(red: 0.94, green: 0.86, blue: 0.68)]), center: CGPoint(x: -4, y: -44), startRadius: 2, endRadius: 24))
        dCtx.stroke(face, with: .color(gold), lineWidth: 1.8)
        // Golden brass rivets around rim
        for k in 0..<8 {
            let ang = Double(k) * (.pi / 4.0)
            let rx = cos(ang) * 24.5
            let ry = -41.0 + sin(ang) * 21.0
            dCtx.fill(Path(ellipseIn: CGRect(x: rx - 2.0, y: ry - 2.0, width: 4.0, height: 4.0)), with: .color(gold))
        }
        dCtx.draw(Text("福").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.82, green: 0.15, blue: 0.18)), at: CGPoint(x: 0, y: -41))

        // Tiny glowing halo on drum at night/sunset
        if tod.isLanternLit {
            let pulse = 0.72 + 0.28 * sin(timeSec * 3.0)
            dCtx.fill(
                Path(ellipseIn: CGRect(x: -42, y: -80, width: 84, height: 76)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.74, blue: 0.34).opacity(0.24 * pulse), .clear]), center: CGPoint(x: 0, y: -42), startRadius: 10, endRadius: 42)
            )
        }
    }

    // MARK: - Interactive World Fireworks, Rising Sky Lanterns & Festival Atmosphere

    private static let fireworkPalettes: [[Color]] = [
        [Color(red: 1.00, green: 0.86, blue: 0.34), Color(red: 1.00, green: 0.95, blue: 0.72), Color(red: 0.98, green: 0.62, blue: 0.24)],
        [Color(red: 0.98, green: 0.36, blue: 0.40), Color(red: 1.00, green: 0.80, blue: 0.36), Color(red: 1.00, green: 0.68, blue: 0.76)],
        [Color(red: 0.44, green: 0.78, blue: 1.00), Color(red: 0.98, green: 0.92, blue: 0.54), Color(red: 0.76, green: 0.94, blue: 1.00)],
        [Color(red: 0.98, green: 0.56, blue: 0.78), Color(red: 1.00, green: 0.88, blue: 0.44), Color(red: 0.99, green: 0.74, blue: 0.56)],
        [Color(red: 0.40, green: 0.88, blue: 0.72), Color(red: 1.00, green: 0.90, blue: 0.48), Color(red: 0.82, green: 0.98, blue: 0.88)],
    ]

    private func drawWorldFireworks(in ctx: GraphicsContext) {
        guard !sim.fireworks.isEmpty else { return }
        for fw in sim.fireworks {
            let t = fw.age - fw.delay
            guard t >= 0 else { continue }
            let colors = Self.fireworkPalettes[fw.paletteIndex % Self.fireworkPalettes.count]
            let sc = ForestYardGeometry.depthScale(y: fw.y)
            let launchY = fw.y - 32 * sc
            let burstY = launchY - fw.peakHeight

            if t < fw.riseDuration {
                let p = t / fw.riseDuration
                let ease = 1.0 - pow(1.0 - p, 2.0)
                let ry = launchY + (burstY - launchY) * ease
                let prevY = launchY + (burstY - launchY) * max(0, ease - 0.14)
                var trail = Path()
                trail.move(to: CGPoint(x: fw.x, y: prevY))
                trail.addLine(to: CGPoint(x: fw.x, y: ry))
                ctx.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, colors[0].opacity(0.95)]), startPoint: CGPoint(x: fw.x, y: prevY), endPoint: CGPoint(x: fw.x, y: ry)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: fw.x - 4, y: ry - 4, width: 8, height: 8)), with: .color(.white))
            } else {
                let bt = t - fw.riseDuration
                let progress = min(1.0, bt / fw.burstDuration)
                let ease = 1.0 - pow(1.0 - min(1.0, bt / 0.85), 3.0)
                let fade = max(0.0, 1.0 - max(0.0, (progress - 0.25) / 0.75))

                // Soft central flash bloom
                if progress < 0.45 {
                    let flashR = CGFloat(24 + progress * 90)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: fw.x - Double(flashR), y: burstY - Double(flashR), width: Double(flashR * 2), height: Double(flashR * 2))),
                        with: .radialGradient(Gradient(colors: [colors[0].opacity((1.0 - progress / 0.45) * 0.45), .clear]), center: CGPoint(x: fw.x, y: burstY), startRadius: 2, endRadius: flashR)
                    )
                }

                // 24 radial sparkling firework trails
                let rayCount = 24
                for i in 0..<rayCount {
                    let h = Double(((fw.seed * 73 + i * 31) % 100)) / 100.0
                    let ang = (Double(i) / Double(rayCount)) * 2.0 * .pi + (h - 0.5) * 0.18
                    let maxR = (76.0 + h * 46.0)
                    let dist = maxR * ease
                    let grav = 46.0 * bt * bt
                    let px = fw.x + cos(ang) * dist
                    let py = burstY + sin(ang) * dist + grav
                    let prevDist = max(0, dist - 22.0 * (1.0 - progress))
                    let tx = fw.x + cos(ang) * prevDist
                    let ty = burstY + sin(ang) * prevDist + grav * 0.85
                    let col = colors[i % colors.count]

                    var streak = Path()
                    streak.move(to: CGPoint(x: tx, y: ty))
                    streak.addLine(to: CGPoint(x: px, y: py))
                    ctx.stroke(streak, with: .color(col.opacity(fade * 0.78)), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                    let dotR = CGFloat(2.2 + (1.0 - progress) * 2.2)
                    ctx.fill(Path(ellipseIn: CGRect(x: px - Double(dotR), y: py - Double(dotR), width: Double(dotR * 2), height: Double(dotR * 2))), with: .color(col.opacity(fade)))
                }
            }
        }
    }

    private func drawWorldSkyLanterns(in ctx: GraphicsContext, timeSec: Double) {
        guard !sim.skyLanterns.isEmpty else { return }
        for l in sim.skyLanterns {
            let p = l.age / l.maxLife
            let fade = min(1.0, p * 6.0) * min(1.0, (1.0 - p) * 4.0)
            let lx = l.x
            let ly = l.y - l.z
            let s = CGFloat(l.scale * (1.0 - p * 0.25))
            drawSkyLanternGlyph(in: ctx, x: lx, y: ly, scale: s, alpha: fade, timeSec: timeSec + l.driftPhase)
        }
    }

    private func drawSkyLanternGlyph(in ctx: GraphicsContext, x: Double, y: Double, scale s: CGFloat, alpha: Double, timeSec: Double) {
        let flicker = 0.82 + 0.18 * sin(timeSec * 4.2)
        var lCtx = ctx
        lCtx.opacity = alpha
        lCtx.translateBy(x: x, y: y)
        lCtx.scaleBy(x: s, y: s)

        // Warm atmospheric glow aura
        lCtx.fill(
            Path(ellipseIn: CGRect(x: -28, y: -32, width: 56, height: 56)),
            with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.32).opacity(0.45 * flicker), .clear]), center: CGPoint(x: 0, y: -4), startRadius: 3, endRadius: 28)
        )
        // Tapered translucent paper lantern dome
        var lantern = Path()
        lantern.move(to: CGPoint(x: -7, y: 10))
        lantern.addQuadCurve(to: CGPoint(x: -11, y: -12), control: CGPoint(x: -13, y: 0))
        lantern.addQuadCurve(to: CGPoint(x: 11, y: -12), control: CGPoint(x: 0, y: -22))
        lantern.addQuadCurve(to: CGPoint(x: 7, y: 10), control: CGPoint(x: 13, y: 0))
        lantern.closeSubpath()
        lCtx.fill(
            lantern,
            with: .radialGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.96, blue: 0.72), Color(red: 1.0, green: 0.62, blue: 0.22), Color(red: 0.84, green: 0.24, blue: 0.16)]),
                center: CGPoint(x: 0, y: 6),
                startRadius: 2,
                endRadius: 20
            )
        )
        lCtx.stroke(lantern, with: .color(Color(red: 0.76, green: 0.26, blue: 0.16).opacity(0.55)), lineWidth: 0.9)
        // Bright warm flame core at bottom opening
        lCtx.fill(Path(ellipseIn: CGRect(x: -3.2, y: 5.5, width: 6.4, height: 4.5)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.84)))
    }

    /// Subtle periodic distant horizon fireworks in the sky behind the mountains during New Year & Spring Festival
    private func drawAmbientDistantFireworks(
        in ctx: GraphicsContext,
        size: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay,
        festival: XiaoyaActiveFestival
    ) {
        let vw = Double(size.width)
        let vh = Double(size.height)
        guard vw > 80, vh > 80 else { return }
        let visibility = (tod == .night) ? 0.92 : (tod == .sunset ? 0.78 : 0.42)
        let slots: [(xFrac: Double, yFrac: Double, period: Double, offset: Double, palIdx: Int)] = [
            (0.24, 0.20, 6.4, 0.0, festival == .springFestival ? 1 : 0),
            (0.56, 0.16, 7.8, 2.5, festival == .springFestival ? 0 : 2),
            (0.80, 0.22, 7.0, 4.6, 1),
        ]
        for (idx, sp) in slots.enumerated() {
            let cyc = (timeSec + sp.offset).truncatingRemainder(dividingBy: sp.period)
            guard cyc < 2.1 else { continue }
            let bt = cyc
            let progress = bt / 2.1
            let ease = 1.0 - pow(1.0 - min(1.0, bt / 0.85), 3.0)
            let fade = max(0.0, 1.0 - max(0.0, (progress - 0.28) / 0.72)) * visibility
            let cx = vw * sp.xFrac - Double(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.03
            let cy = vh * sp.yFrac
            let colors = Self.fireworkPalettes[sp.palIdx % Self.fireworkPalettes.count]
            let rays = 14
            for k in 0..<rays {
                let ang = (Double(k) / Double(rays)) * 2.0 * .pi + Double(idx) * 0.25
                let dist = (38.0 + Double((k * 13) % 16)) * ease
                let grav = 16.0 * bt * bt
                let px = cx + cos(ang) * dist
                let py = cy + sin(ang) * dist + grav
                let tx = cx + cos(ang) * max(0, dist - 10.0 * (1.0 - progress))
                let ty = cy + sin(ang) * max(0, dist - 10.0 * (1.0 - progress)) + grav * 0.85
                var line = Path()
                line.move(to: CGPoint(x: tx, y: ty))
                line.addLine(to: CGPoint(x: px, y: py))
                ctx.stroke(line, with: .color(colors[k % colors.count].opacity(fade * 0.70)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: px - 1.7, y: py - 1.7, width: 3.4, height: 3.4)), with: .color(colors[k % colors.count].opacity(fade)))
            }
        }
    }

    /// Subtle screen-space champagne-gold stardust & ribbon sparkles during New Year's season
    private func drawNewYearSparkleConfetti(
        in ctx: GraphicsContext,
        size: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 40, h > 40 else { return }
        let colors: [Color] = [
            Color(red: 1.0, green: 0.88, blue: 0.40),
            Color(red: 0.99, green: 0.95, blue: 0.70),
            Color(red: 0.62, green: 0.82, blue: 1.0),
            Color(red: 0.98, green: 0.56, blue: 0.58),
        ]
        let baseAlpha = tod == .night ? 0.72 : 0.56
        for i in 0..<24 {
            let fi = Double(i)
            let speed = 0.022 + Double(i % 4) * 0.006
            let seedX = (fi * 0.61803398875 + 0.21).truncatingRemainder(dividingBy: 1.0)
            let phaseY = (timeSec * speed + (fi * 0.413).truncatingRemainder(dividingBy: 1.0)).truncatingRemainder(dividingBy: 1.0)
            let sway = sin(timeSec * 0.9 + fi * 1.9) * 18.0
            let px = ((seedX * w + sway).truncatingRemainder(dividingBy: w) + w).truncatingRemainder(dividingBy: w)
            let py = phaseY * (h + 24) - 12
            let fade = min(1.0, phaseY * 6.0) * min(1.0, (1.0 - phaseY) * 5.0) * baseAlpha
            let col = colors[i % colors.count]
            if i % 3 == 0 {
                // 4-point sparkling golden diamond
                let r = 3.2 + Double(i % 2) * 1.1
                var d = Path()
                d.move(to: CGPoint(x: px, y: py - r))
                d.addLine(to: CGPoint(x: px + r * 0.55, y: py))
                d.addLine(to: CGPoint(x: px, y: py + r))
                d.addLine(to: CGPoint(x: px - r * 0.55, y: py))
                d.closeSubpath()
                ctx.fill(d, with: .color(col.opacity(fade)))
            } else {
                var cCtx = ctx
                cCtx.translateBy(x: px, y: py)
                cCtx.rotate(by: .radians(timeSec * 1.4 + fi))
                cCtx.fill(Path(roundedRect: CGRect(x: -3.2, y: -1.4, width: 6.4, height: 2.8), cornerRadius: 1.2), with: .color(col.opacity(fade)))
            }
        }
    }

    /// Graceful crimson plum petals + warm rising ambient sky lanterns during Spring Festival
    private func drawSpringBlossomAndLanternDrift(
        in ctx: GraphicsContext,
        size: CGSize,
        timeSec: Double,
        tod: ForestTimeOfDay
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        guard w > 40, h > 40 else { return }

        // 1. Ambient warm sky lanterns gliding serenely in the upper sky
        let lanternOpacity = tod == .night ? 0.88 : (tod == .sunset ? 0.78 : 0.44)
        for i in 0..<5 {
            let fi = Double(i)
            let cycle = (timeSec * (0.016 + Double(i % 3) * 0.004) + fi * 0.21).truncatingRemainder(dividingBy: 1.0)
            let lx = ((fi * 0.22 + 0.09) * w + sin(timeSec * 0.35 + fi * 1.8) * 34.0 + cycle * 48.0).truncatingRemainder(dividingBy: w)
            let ly = h * (0.48 - cycle * 0.44)
            let fade = min(1.0, cycle * 5.0) * min(1.0, (1.0 - cycle) * 4.5) * lanternOpacity
            let s = CGFloat(0.55 + Double(i % 3) * 0.14)
            drawSkyLanternGlyph(in: ctx, x: lx, y: ly, scale: s, alpha: fade, timeSec: timeSec + fi)
        }

        // 2. Delicate crimson & blush plum petals + golden flecks drifting diagonally in the breeze
        let petalColors: [Color] = [
            Color(red: 0.94, green: 0.30, blue: 0.44),
            Color(red: 0.99, green: 0.62, blue: 0.72),
            Color(red: 1.00, green: 0.86, blue: 0.42),
        ]
        for i in 0..<22 {
            let fi = Double(i)
            let speed = 0.025 + Double(i % 4) * 0.006
            let seedX = (fi * 0.61803398875 + 0.07).truncatingRemainder(dividingBy: 1.0)
            let phaseY = (timeSec * speed + (fi * 0.317).truncatingRemainder(dividingBy: 1.0)).truncatingRemainder(dividingBy: 1.0)
            let driftX = phaseY * 90.0 + sin(timeSec * 1.1 + fi * 1.5) * 18.0
            let px = ((seedX * w + driftX).truncatingRemainder(dividingBy: w) + w).truncatingRemainder(dividingBy: w)
            let py = phaseY * (h + 24) - 12
            let fade = min(1.0, phaseY * 6.0) * min(1.0, (1.0 - phaseY) * 5.0) * (tod == .night ? 0.62 : 0.76)
            var pCtx = ctx
            pCtx.translateBy(x: px, y: py)
            pCtx.rotate(by: .radians(timeSec * 1.6 + fi * 1.2))
            pCtx.fill(Path(ellipseIn: CGRect(x: -3.6, y: -2.0, width: 7.2, height: 4.0)), with: .color(petalColors[i % petalColors.count].opacity(fade)))
        }
    }
}
