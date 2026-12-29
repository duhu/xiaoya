import AppKit
import SwiftUI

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
        drawPicnicMat(in: wCtx, x: 1045, y: 848)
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
        grainCtx.opacity = 0.78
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

        // 1. Pre-baked painterly meadow tiles (6 seamless 720pt tiles with grass blades, wildflowers, orchard slope & Zone 4 brook)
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

        // 3. Empty tree planting rings across all 18 slots (softened clover rings + warm pebbles)
        let usedSlots = Set(store.snapshot.trees.map(\.slot))
        for (idx, sl) in ForestYardGeometry.treeSlots.enumerated() where !usedSlots.contains(idx) && !sl.potted {
            if sl.x + 60 < visMinX || sl.x - 60 > visMaxX { continue }
            let bed = Path(ellipseIn: CGRect(x: sl.x - 36, y: sl.y - 15, width: 72, height: 30))
            ctx.fill(bed, with: .color(palette.emptyBedFill.swiftUIColor))
            ctx.stroke(bed, with: .color(palette.emptyBedStroke.swiftUIColor), style: StrokeStyle(lineWidth: 1.35, dash: [4, 4]))
            for k in 0..<8 {
                let ang = Double(k) * (.pi / 4.0) + 0.2
                let px = sl.x + cos(ang) * 37.0
                let py = sl.y + sin(ang) * 15.5
                ctx.fill(Path(ellipseIn: CGRect(x: px - 4.0, y: py - 2.5, width: 8.0, height: 5.0)), with: .color(palette.emptyBedPebble.swiftUIColor))
            }
        }

        // 5. Cozy segmented picket fence ONLY behind Zone 1 (大饼小院) & Zone 2 (盆栽广场),
        //    leaving Zones 3–5 wide open to the painterly hills, woods & plum grove!
        drawCozyFenceSection(in: ctx, startX: -120, endX: 780, timeSec: timeSec, tod: tod, palette: palette, festival: festival)
        drawCozyFenceSection(in: ctx, startX: 845, endX: 1385, timeSec: timeSec, tod: tod, palette: palette, festival: festival)

        // 5b. Zone 5: 梅亭星畔 warm circular limestone terrace under & in front of the viewing pavilion
        if visMaxX > 3320 && visMinX < 3880 {
            let terraceOuter = Path(ellipseIn: CGRect(x: 3580 - 178, y: 605 - 86, width: 356, height: 172))
            ctx.fill(terraceOuter, with: .color(palette.plazaOuterFill.withAlpha(0.76).swiftUIColor))
            ctx.stroke(terraceOuter, with: .color(palette.plazaOuterStroke.withAlpha(0.65).swiftUIColor), lineWidth: 1.8)
            let terraceInner = Path(ellipseIn: CGRect(x: 3580 - 144, y: 605 - 66, width: 288, height: 132))
            ctx.fill(terraceInner, with: .color(palette.plazaInnerFill.withAlpha(0.84).swiftUIColor))
            ctx.stroke(terraceInner, with: .color(palette.plazaInnerStroke.withAlpha(0.62).swiftUIColor), lineWidth: 1.1)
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

        // 6. Center Zone: 盆栽广场 limestone-cream cobblestone oval + soft centerpiece halo
        if visMaxX > 900 && visMinX < 1340 {
            let plazaOuter = Path(ellipseIn: CGRect(x: 1120 - 196, y: 665 - 109, width: 392, height: 218))
            ctx.fill(plazaOuter, with: .color(palette.plazaOuterFill.swiftUIColor))
            ctx.stroke(plazaOuter, with: .color(palette.plazaOuterStroke.withAlpha(0.70).swiftUIColor), lineWidth: 2.0)
            for k in 0..<24 {
                let ang = Double(k) * (.pi / 12.0)
                let bx = 1120.0 + cos(ang) * 180.0
                let by = 665.0 + sin(ang) * 98.0
                let flag = Path(ellipseIn: CGRect(x: bx - 14, y: by - 8, width: 28, height: 16))
                ctx.fill(flag, with: .color(k.isMultiple(of: 2) ? palette.plazaFlagA.swiftUIColor : palette.plazaFlagB.swiftUIColor))
                ctx.stroke(flag, with: .color(palette.plazaFlagStroke.swiftUIColor), lineWidth: 0.9)
            }
            let plazaInner = Path(ellipseIn: CGRect(x: 1120 - 160, y: 665 - 84, width: 320, height: 168))
            ctx.fill(plazaInner, with: .color(palette.plazaInnerFill.swiftUIColor))
            ctx.stroke(plazaInner, with: .color(palette.plazaInnerStroke.withAlpha(0.75).swiftUIColor), lineWidth: 1.2)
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

        // 7. Stepping stones connecting all 4 zones (through the footbridge into 晴空花原)
        let stones: [(Double, Double, Double, Double)] = [
            // Zone 1 -> Zone 2
            (350, 610, 28, 15), (415, 645, 26, 14), (485, 678, 30, 15), (560, 682, 26, 14),
            (635, 672, 28, 14), (710, 668, 30, 15), (785, 666, 28, 14), (860, 666, 30, 15),
            // Zone 2 -> Zone 3
            (1345, 668, 28, 14), (1415, 670, 27, 13.5), (1485, 670, 28, 14), (1558, 658, 26, 13), (1630, 675, 28, 14),
            (1710, 695, 26, 13), (1790, 682, 28, 14),
            // Zone 3 -> Footbridge -> Zone 4 (晴空花原) -> Zone 5 (梅亭星畔)
            (1895, 678, 26, 13), (1995, 672, 28, 14), (2095, 668, 26, 13), (2188, 668, 28, 14),
            (2446, 672, 28, 14), (2535, 682, 26, 13), (2625, 674, 28, 14), (2720, 686, 26, 13),
            (2830, 680, 27, 13.5), (2940, 674, 28, 14), (3055, 668, 26, 13), (3165, 666, 28, 14),
            (3270, 674, 26, 13), (3385, 666, 26, 13), (3495, 684, 27, 13.5), (3620, 692, 27, 13.5),
            (3735, 704, 25, 12.5),
        ]
        for (sx, sy, rx, ry) in stones {
            if sx + 40 < visMinX || sx - 40 > visMaxX { continue }
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry + 3, width: rx * 2, height: ry * 2)), with: .color(palette.stoneShadow.swiftUIColor))
            let st = Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry, width: rx * 2, height: ry * 2))
            ctx.fill(st, with: .color(palette.stoneFill.swiftUIColor))
            ctx.stroke(st, with: .color(palette.stoneStroke.withAlpha(0.65).swiftUIColor), lineWidth: 1.1)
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
        ctx.fill(Path(CGRect(x: startX, y: 394, width: width, height: 6.5)), with: .color(palette.fenceRail.swiftUIColor))
        ctx.fill(Path(CGRect(x: startX, y: 413, width: width, height: 6.5)), with: .color(palette.fenceRail.swiftUIColor))
        var fx = startX + 10
        while fx <= endX - 6 {
            var post = Path()
            post.move(to: CGPoint(x: fx - 6.5, y: 428))
            post.addLine(to: CGPoint(x: fx - 6.5, y: 386))
            post.addLine(to: CGPoint(x: fx, y: 378))
            post.addLine(to: CGPoint(x: fx + 6.5, y: 386))
            post.addLine(to: CGPoint(x: fx + 6.5, y: 428))
            post.closeSubpath()
            ctx.fill(post, with: .color(palette.fencePostFill.swiftUIColor))
            ctx.stroke(post, with: .color(palette.fencePostStroke.withAlpha(0.62).swiftUIColor), lineWidth: 1.0)
            if isChristmas {
                // Soft painterly snow cap resting on picket tip
                var cap = Path()
                cap.move(to: CGPoint(x: fx - 7.0, y: 386.5))
                cap.addLine(to: CGPoint(x: fx, y: 377.0))
                cap.addLine(to: CGPoint(x: fx + 7.0, y: 386.5))
                cap.addQuadCurve(to: CGPoint(x: fx - 7.0, y: 386.5), control: CGPoint(x: fx, y: 389.5))
                cap.closeSubpath()
                ctx.fill(cap, with: .color(Color(red: 0.96, green: 0.985, blue: 1.0).opacity(tod == .night ? 0.62 : 0.86)))
            }
            fx += 34
        }
        if festival == .christmas {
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
        if festival == .newYear {
            // New Year champagne-gold starlight wire & fluttering navy-gold celebratory pennants
            let isLit = (tod == .night || tod == .sunset)
            let span: Double = 68.0
            let flagColors: [Color] = [
                Color(red: 0.16, green: 0.29, blue: 0.56),
                Color(red: 0.96, green: 0.78, blue: 0.26),
                Color(red: 0.92, green: 0.36, blue: 0.38),
                Color(red: 0.98, green: 0.93, blue: 0.72),
            ]
            var sx = startX + 10
            var flagIdx = 0
            while sx + span <= endX - 6 {
                let ex = sx + span
                let midX = (sx + ex) * 0.5
                var wire = Path()
                wire.move(to: CGPoint(x: sx, y: 391))
                wire.addQuadCurve(to: CGPoint(x: ex, y: 391), control: CGPoint(x: midX, y: 407))
                ctx.stroke(wire, with: .color(Color(red: 0.88, green: 0.70, blue: 0.24).opacity(0.82)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

                for step in 1...3 {
                    let t = Double(step) / 4.0
                    let inv = 1.0 - t
                    let bx = inv * inv * sx + 2 * inv * t * midX + t * t * ex
                    let by = inv * inv * 391.0 + 2 * inv * t * 407.0 + t * t * 391.0
                    let sway = sin(timeSec * 2.8 + Double(flagIdx) * 0.9) * 1.8
                    var flag = Path()
                    flag.move(to: CGPoint(x: bx - 5.2, y: by))
                    flag.addLine(to: CGPoint(x: bx + 5.2, y: by))
                    flag.addLine(to: CGPoint(x: bx + sway, y: by + 11.5))
                    flag.closeSubpath()
                    ctx.fill(flag, with: .color(flagColors[flagIdx % flagColors.count].opacity(0.92)))
                    if step == 2 {
                        let pulse = 0.55 + 0.45 * sin(timeSec * 3.0 + Double(flagIdx))
                        let glowR: CGFloat = isLit ? 9.5 : 5.5
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: bx - Double(glowR), y: by - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                            with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.46).opacity(isLit ? 0.50 * pulse : 0.24 * pulse), .clear]), center: CGPoint(x: bx, y: by), startRadius: 1, endRadius: glowR)
                        )
                        ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.2, y: by - 2.2, width: 4.4, height: 4.4)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.52)))
                    }
                    flagIdx += 1
                }
                sx += span
            }
            return
        }
        if festival == .springFestival {
            // Festive crimson cord & swaying glowing red palace lanterns along the wooden fence
            let isLit = (tod == .night || tod == .sunset)
            let span: Double = 68.0
            var sx = startX + 10
            var lIdx = 0
            while sx + span <= endX - 6 {
                let ex = sx + span
                let midX = (sx + ex) * 0.5
                var cord = Path()
                cord.move(to: CGPoint(x: sx, y: 390))
                cord.addQuadCurve(to: CGPoint(x: ex, y: 390), control: CGPoint(x: midX, y: 404))
                ctx.stroke(cord, with: .color(Color(red: 0.84, green: 0.18, blue: 0.20).opacity(0.86)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

                let lx = midX
                let ly = 403.5
                let sway = sin(timeSec * 2.2 + Double(lIdx) * 1.1) * 1.6
                let pulse = 0.72 + 0.28 * sin(timeSec * 2.6 + Double(lIdx) * 0.8)
                let glowR: CGFloat = isLit ? 15.0 : 8.5
                ctx.fill(
                    Path(ellipseIn: CGRect(x: lx + sway - Double(glowR), y: ly + 6 - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                    with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.58, blue: 0.22).opacity((isLit ? 0.48 : 0.22) * pulse), .clear]), center: CGPoint(x: lx + sway, y: ly + 6), startRadius: 1, endRadius: glowR)
                )
                drawMiniRedLantern(in: ctx, x: lx + sway, y: ly + 5.5, scale: 0.72)
                lIdx += 1
                sx += span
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
            let len = 12.0 + flow * 16.0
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

        // Soft cast shadow on water beneath bridge
        ctx.fill(
            Path(ellipseIn: CGRect(x: -78, y: -14, width: 156, height: 58)),
            with: .color(palette.groundShadow.withAlpha(0.28).swiftUIColor)
        )

        // Arched wooden deck side beam
        var beam = Path()
        beam.move(to: CGPoint(x: -82, y: 12))
        beam.addQuadCurve(to: CGPoint(x: 82, y: 12), control: CGPoint(x: 0, y: -10))
        beam.addLine(to: CGPoint(x: 82, y: 24))
        beam.addQuadCurve(to: CGPoint(x: -82, y: 24), control: CGPoint(x: 0, y: 2))
        beam.closeSubpath()
        ctx.fill(beam, with: .color(palette.bridgeWoodSide.swiftUIColor))
        ctx.stroke(beam, with: .color(palette.bridgeStroke.withAlpha(0.65).swiftUIColor), lineWidth: 1.2)

        // Individual curved warm wooden planks across the span
        let plankCount = 11
        for i in 0..<plankCount {
            let t = (Double(i) + 0.5) / Double(plankCount)
            let x = -74.0 + t * 148.0
            let arch = -sin(t * .pi) * 11.0
            let plank = Path(roundedRect: CGRect(x: x - 6.2, y: arch - 24, width: 12.4, height: 38), cornerRadius: 2.5)
            let shade = i.isMultiple(of: 2) ? palette.bridgeWoodTop : palette.bridgeWoodTop.blended(with: palette.bridgeWoodSide, factor: 0.22)
            ctx.fill(plank, with: .color(shade.swiftUIColor))
            ctx.stroke(plank, with: .color(palette.bridgeStroke.withAlpha(0.50).swiftUIColor), lineWidth: 0.95)
        }

        // Back & front handrail posts + gently arched rails
        let postXs: [CGFloat] = [-72, -26, 26, 72]
        for (railY, isFront) in [(-24.0, false), (12.0, true)] {
            for px in postXs {
                let u = Double((px + 74) / 148)
                let arch = -sin(u * .pi) * 11.0
                let post = Path(roundedRect: CGRect(x: px - 3.5, y: CGFloat(railY + arch) - 26, width: 7, height: 28), cornerRadius: 2)
                ctx.fill(post, with: .color(palette.bridgeWoodSide.swiftUIColor))
                ctx.stroke(post, with: .color(palette.bridgeStroke.withAlpha(0.58).swiftUIColor), lineWidth: 0.9)
            }
            var rail = Path()
            rail.move(to: CGPoint(x: -74, y: CGFloat(railY) - 21))
            rail.addQuadCurve(to: CGPoint(x: 74, y: CGFloat(railY) - 21), control: CGPoint(x: 0, y: CGFloat(railY) - 36))
            ctx.stroke(rail, with: .color(isFront ? palette.bridgeWoodTop.swiftUIColor : palette.bridgeWoodSide.swiftUIColor), style: StrokeStyle(lineWidth: 4.8, lineCap: .round))
            ctx.stroke(rail, with: .color(palette.bridgeStroke.withAlpha(0.45).swiftUIColor), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
        }

        // Festive lanterns or starlight bulbs perched on bridge corner posts
        if festival == .springFestival || festival == .newYear {
            let isLit = (tod == .night || tod == .sunset)
            for (idx, px) in [-72.0, 72.0].enumerated() {
                for ry in [-24.0, 12.0] {
                    let topY = ry - 27.0
                    let pulse = 0.65 + 0.35 * sin(timeSec * 2.6 + Double(idx) * 1.4)
                    if festival == .springFestival {
                        let glowR: CGFloat = isLit ? 14 : 8
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: px - Double(glowR), y: topY - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                            with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.24).opacity((isLit ? 0.50 : 0.24) * pulse), .clear]), center: CGPoint(x: px, y: topY), startRadius: 1, endRadius: glowR)
                        )
                        drawMiniRedLantern(in: ctx, x: px, y: topY - 2, scale: 0.68)
                    } else {
                        let glowR: CGFloat = isLit ? 12 : 7
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: px - Double(glowR), y: topY - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                            with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.46).opacity((isLit ? 0.52 : 0.28) * pulse), .clear]), center: CGPoint(x: px, y: topY), startRadius: 1, endRadius: glowR)
                        )
                        ctx.fill(Path(ellipseIn: CGRect(x: px - 3.6, y: topY - 3.6, width: 7.2, height: 7.2)), with: .color(Color(red: 1.0, green: 0.90, blue: 0.44)))
                    }
                }
            }
        }
    }

    // MARK: - Courtyard Props (Softened Painterly Outlines)

    private func drawLotusPond(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        let rim = Path(ellipseIn: CGRect(x: -94, y: -36, width: 188, height: 74))
        ctx.fill(rim, with: .color(palette.pondRimFill.swiftUIColor))
        ctx.stroke(rim, with: .color(palette.pondRimStroke.withAlpha(0.65).swiftUIColor), lineWidth: 1.5)

        let water = Path(ellipseIn: CGRect(x: -82, y: -28, width: 164, height: 58))
        ctx.fill(water, with: .linearGradient(Gradient(colors: [palette.pondWaterTop.swiftUIColor, palette.pondWaterBot.swiftUIColor]), startPoint: CGPoint(x: 0, y: -28), endPoint: CGPoint(x: 0, y: 30)))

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
            kCtx.opacity = 0.76
            kCtx.fill(Path(ellipseIn: CGRect(x: -7, y: -3.2, width: 14, height: 6.4)), with: .color(bodyCol))
            var tail = Path()
            tail.move(to: CGPoint(x: -6, y: 0))
            tail.addLine(to: CGPoint(x: -12, y: CGFloat(-3.5 + wag * 6)))
            tail.addLine(to: CGPoint(x: -12, y: CGFloat(3.5 + wag * 6)))
            tail.closeSubpath()
            kCtx.fill(tail, with: .color(bodyCol.opacity(0.85)))
        }

        let shimmer = 0.22 + 0.14 * sin(timeSec * 2.3)
        ctx.fill(Path(ellipseIn: CGRect(x: 24, y: -15, width: 28, height: 5)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(shimmer)))
        ctx.fill(Path(ellipseIn: CGRect(x: 32, y: -7, width: 16, height: 3.5)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(shimmer * 0.8)))

        let rp = (timeSec * 0.42).truncatingRemainder(dividingBy: 1.0)
        let rrx = CGFloat(10 + rp * 34)
        let rry = CGFloat(4 + rp * 12)
        ctx.stroke(
            Path(ellipseIn: CGRect(x: 18 - rrx, y: 4 - rry, width: rrx * 2, height: rry * 2)),
            with: .color(Color.white.opacity((1 - rp) * 0.50)),
            lineWidth: 1.4
        )

        for (px, py, prx, pry) in [(-78.0, 14.0, 10.0, 6.0), (-64.0, 22.0, 8.0, 5.0), (74.0, -14.0, 9.0, 5.5), (82.0, 6.0, 7.5, 4.5)] {
            ctx.fill(Path(ellipseIn: CGRect(x: px - prx, y: py - pry, width: prx * 2, height: pry * 2)), with: .color(palette.pondPebble.swiftUIColor))
        }

        let bob = CGFloat(sin(timeSec * 1.6) * 1.4)
        var pad1 = Path()
        pad1.move(to: .zero)
        pad1.addArc(center: .zero, radius: 15, startAngle: .degrees(24), endAngle: .degrees(344), clockwise: false)
        pad1.closeSubpath()
        var p1Ctx = ctx
        p1Ctx.translateBy(x: -40, y: -4 + bob)
        p1Ctx.scaleBy(x: 1.15, y: 0.62)
        p1Ctx.fill(pad1, with: .color(tod == .night ? Color(red: 0.18, green: 0.44, blue: 0.36) : Color(red: 0.275, green: 0.635, blue: 0.420)))
        ctx.fill(Path(ellipseIn: CGRect(x: -24, y: 4 - bob * 0.7, width: 26, height: 14)), with: .color(tod == .night ? Color(red: 0.22, green: 0.49, blue: 0.40) : Color(red: 0.325, green: 0.698, blue: 0.456)))
        let lx: CGFloat = -40
        let ly: CGFloat = -6 + bob
        for ang in [-0.62, -0.22, 0.22, 0.62] {
            var pCtx = ctx
            pCtx.translateBy(x: lx, y: ly)
            pCtx.rotate(by: .radians(ang))
            pCtx.fill(Path(ellipseIn: CGRect(x: -5.0, y: -11, width: 10, height: 14)), with: .color(Color(red: 0.992, green: 0.875, blue: 0.914)))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: lx - 3.5, y: ly - 4, width: 7, height: 5)), with: .color(Color(red: 0.969, green: 0.804, blue: 0.341)))
    }

    private func drawPicnicMat(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        var cloth = Path()
        cloth.move(to: CGPoint(x: -58, y: -18))
        cloth.addLine(to: CGPoint(x: 48, y: -24))
        cloth.addLine(to: CGPoint(x: 64, y: 18))
        cloth.addLine(to: CGPoint(x: -44, y: 24))
        cloth.closeSubpath()
        ctx.fill(cloth, with: .color(Color(red: 1.000, green: 0.980, blue: 0.941)))
        ctx.stroke(cloth, with: .color(Color(red: 0.902, green: 0.761, blue: 0.635).opacity(0.65)), lineWidth: 1.3)
        for step in stride(from: -30.0, through: 36.0, by: 22.0) {
            var stripe = Path()
            stripe.move(to: CGPoint(x: step - 10, y: -20))
            stripe.addLine(to: CGPoint(x: step + 6, y: 20))
            ctx.stroke(stripe, with: .color(Color(red: 0.949, green: 0.725, blue: 0.616).opacity(0.28)), lineWidth: 6)
        }

        var leftPage = Path()
        leftPage.move(to: CGPoint(x: -24, y: -4))
        leftPage.addLine(to: CGPoint(x: -2, y: -7))
        leftPage.addLine(to: CGPoint(x: 2, y: 9))
        leftPage.addLine(to: CGPoint(x: -18, y: 12))
        leftPage.closeSubpath()
        ctx.fill(leftPage, with: .color(Color.white))
        ctx.stroke(leftPage, with: .color(Color(red: 0.72, green: 0.68, blue: 0.62).opacity(0.65)), lineWidth: 0.9)
        var rightPage = Path()
        rightPage.move(to: CGPoint(x: -2, y: -7))
        rightPage.addLine(to: CGPoint(x: 20, y: -5))
        rightPage.addLine(to: CGPoint(x: 24, y: 11))
        rightPage.addLine(to: CGPoint(x: 2, y: 9))
        rightPage.closeSubpath()
        ctx.fill(rightPage, with: .color(Color(red: 0.992, green: 0.984, blue: 0.961)))
        ctx.stroke(rightPage, with: .color(Color(red: 0.72, green: 0.68, blue: 0.62).opacity(0.65)), lineWidth: 0.9)

        ctx.fill(Path(ellipseIn: CGRect(x: 24, y: -11, width: 15, height: 10)), with: .color(Color(red: 0.97, green: 0.96, blue: 0.93)))
        ctx.stroke(Path(ellipseIn: CGRect(x: 24, y: -11, width: 15, height: 10)), with: .color(Color(red: 0.74, green: 0.68, blue: 0.60).opacity(0.65)), lineWidth: 1.0)
        ctx.fill(Path(ellipseIn: CGRect(x: 26.5, y: -9.5, width: 10, height: 6.2)), with: .color(Color(red: 0.78, green: 0.58, blue: 0.36)))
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
            (2485, 520, 2), (2640, 585, 0), (2790, 510, 4), (2910, 625, 1),
            (2560, 755, 3), (2840, 770, 0),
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

    private func drawWindmill(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -44, y: -8, width: 92, height: 26)), with: .color(palette.groundShadow.swiftUIColor))
        let plinth = Path(ellipseIn: CGRect(x: -32, y: -6, width: 64, height: 18))
        ctx.fill(plinth, with: .color(Color(red: 0.945, green: 0.929, blue: 0.886)))
        ctx.stroke(plinth, with: .color(Color(red: 0.780, green: 0.753, blue: 0.690).opacity(0.62)), lineWidth: 1.1)

        var tower = Path()
        tower.move(to: CGPoint(x: -28, y: 4))
        tower.addLine(to: CGPoint(x: -18, y: -96))
        tower.addLine(to: CGPoint(x: 18, y: -96))
        tower.addLine(to: CGPoint(x: 28, y: 4))
        tower.closeSubpath()
        ctx.fill(tower, with: .linearGradient(Gradient(colors: [Color(red: 1.000, green: 0.988, blue: 0.953), Color(red: 0.955, green: 0.922, blue: 0.858)]), startPoint: CGPoint(x: -24, y: -50), endPoint: CGPoint(x: 24, y: -50)))
        ctx.stroke(tower, with: .color(Color(red: 0.757, green: 0.663, blue: 0.545).opacity(0.58)), lineWidth: 1.4)

        let winRect = Path(roundedRect: CGRect(x: -7, y: -56, width: 14, height: 20), cornerRadius: 6)
        ctx.fill(winRect, with: .color(tod.isLanternLit ? Color(red: 1.0, green: 0.91, blue: 0.56) : Color(red: 0.486, green: 0.745, blue: 0.882)))
        ctx.stroke(winRect, with: .color(Color(red: 0.663, green: 0.545, blue: 0.424).opacity(0.65)), lineWidth: 1.1)
        if tod.isLanternLit {
            ctx.fill(
                Path(ellipseIn: CGRect(x: -24, y: -70, width: 48, height: 48)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.52).opacity(0.32), Color.clear]), center: CGPoint(x: 0, y: -46), startRadius: 4, endRadius: 24)
            )
        }

        var roof = Path()
        roof.move(to: CGPoint(x: -24, y: -94))
        roof.addLine(to: CGPoint(x: 0, y: -124))
        roof.addLine(to: CGPoint(x: 24, y: -94))
        roof.closeSubpath()
        ctx.fill(roof, with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.stroke(roof, with: .color(Color(red: 0.196, green: 0.408, blue: 0.592).opacity(0.60)), lineWidth: 1.4)
        let flutter = CGFloat(sin(timeSec * 4.5) * 3.0)
        var pennant = Path()
        pennant.move(to: CGPoint(x: 0, y: -124))
        pennant.addLine(to: CGPoint(x: 0, y: -138))
        pennant.addLine(to: CGPoint(x: 16, y: -133 + flutter))
        pennant.addLine(to: CGPoint(x: 0, y: -129))
        pennant.closeSubpath()
        ctx.fill(pennant, with: .color(Color(red: 0.941, green: 0.424, blue: 0.369)))

        var hubCtx = ctx
        hubCtx.translateBy(x: 0, y: -96)
        hubCtx.rotate(by: .radians(sim.windmillAngle))
        for i in 0..<4 {
            var bladeCtx = hubCtx
            bladeCtx.rotate(by: .radians(Double(i) * .pi * 0.5))
            var arm = Path()
            arm.move(to: .zero)
            arm.addLine(to: CGPoint(x: 0, y: -58))
            bladeCtx.stroke(arm, with: .color(Color(red: 0.678, green: 0.486, blue: 0.298)), style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
            let sail = Path(roundedRect: CGRect(x: 2, y: -56, width: 15, height: 38), cornerRadius: 3)
            bladeCtx.fill(sail, with: .color(Color(red: 1.000, green: 0.996, blue: 0.976).opacity(0.95)))
            bladeCtx.stroke(sail, with: .color(Color(red: 0.824, green: 0.745, blue: 0.624).opacity(0.65)), lineWidth: 1.0)
            for ry in [-46.0, -34.0, -24.0] {
                var rib = Path()
                rib.move(to: CGPoint(x: 2, y: ry))
                rib.addLine(to: CGPoint(x: 17, y: ry))
                bladeCtx.stroke(rib, with: .color(Color(red: 0.824, green: 0.745, blue: 0.624).opacity(0.55)), lineWidth: 0.9)
            }
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -102, width: 12, height: 12)), with: .color(Color(red: 0.678, green: 0.486, blue: 0.298)))
    }

    private func drawSignpost(in rawCtx: GraphicsContext, x: Double, y: Double, title: String, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        let postFill = tod == .night ? Color(red: 0.45, green: 0.46, blue: 0.48) : Color(red: 0.855, green: 0.659, blue: 0.424)
        let plankFill = tod == .night ? Color(red: 0.72, green: 0.77, blue: 0.82) : Color(red: 1.000, green: 0.969, blue: 0.902)
        let strokeCol = tod == .night ? Color(red: 0.34, green: 0.41, blue: 0.48).opacity(0.75) : Color(red: 0.678, green: 0.498, blue: 0.306).opacity(0.62)
        let textCol = tod == .night ? Color(red: 0.16, green: 0.23, blue: 0.30) : Color(red: 0.388, green: 0.267, blue: 0.169)

        ctx.fill(Path(ellipseIn: CGRect(x: -18, y: -4, width: 36, height: 12)), with: .color(palette.groundShadow.swiftUIColor))
        let post = Path(roundedRect: CGRect(x: -5, y: -58, width: 10, height: 60), cornerRadius: 3)
        ctx.fill(post, with: .color(postFill))
        ctx.stroke(post, with: .color(strokeCol), lineWidth: 1.2)

        var plank = Path()
        plank.move(to: CGPoint(x: -36, y: -52))
        plank.addLine(to: CGPoint(x: 34, y: -52))
        plank.addLine(to: CGPoint(x: 44, y: -40))
        plank.addLine(to: CGPoint(x: 34, y: -28))
        plank.addLine(to: CGPoint(x: -36, y: -28))
        plank.closeSubpath()
        ctx.fill(plank, with: .color(plankFill))
        ctx.stroke(plank, with: .color(strokeCol), lineWidth: 1.2)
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
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -12, y: -3, width: 24, height: 9)), with: .color(palette.groundShadow.swiftUIColor))
        let stem = Path(roundedRect: CGRect(x: -3, y: -30, width: 6, height: 32), cornerRadius: 2)
        ctx.fill(stem, with: .color(Color(red: 0.32, green: 0.40, blue: 0.43)))
        if festival == .springFestival {
            drawMiniRedLantern(in: ctx, x: 0, y: -36, scale: 1.05)
        } else {
            let lamp = Path(roundedRect: CGRect(x: -7, y: -42, width: 14, height: 14), cornerRadius: 4)
            ctx.fill(lamp, with: .color(lit ? Color(red: 1.0, green: 0.93, blue: 0.62) : Color(red: 0.98, green: 0.99, blue: 0.96)))
            ctx.stroke(lamp, with: .color(Color(red: 0.32, green: 0.40, blue: 0.43).opacity(0.70)), lineWidth: 1.2)
            let cap = Path(roundedRect: CGRect(x: -9, y: -45, width: 18, height: 4), cornerRadius: 2)
            ctx.fill(cap, with: .color(Color(red: 0.26, green: 0.34, blue: 0.38)))
        }

        if lit {
            let flicker = 0.88 + 0.12 * sin(timeSec * 2.8 + phase)
            let haloR: CGFloat = CGFloat(64.0 * flicker)
            let glowTint = festival == .springFestival
                ? Color(red: 1.0, green: 0.62, blue: 0.28)
                : Color(red: 1.0, green: 0.90, blue: 0.52)
            ctx.fill(
                Path(ellipseIn: CGRect(x: -44, y: -12, width: 88, height: 28)),
                with: .radialGradient(
                    Gradient(colors: [glowTint.opacity(0.42 * flicker), Color.clear]),
                    center: CGPoint(x: 0, y: 2),
                    startRadius: 2,
                    endRadius: 44
                )
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: -haloR, y: -35 - haloR, width: haloR * 2, height: haloR * 2)),
                with: .radialGradient(
                    Gradient(colors: [glowTint.opacity(0.52 * flicker), Color.clear]),
                    center: CGPoint(x: 0, y: -35),
                    startRadius: 4,
                    endRadius: haloR
                )
            )
        }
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
        let isChristmas = (festival == .christmas)
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -96, y: -22, width: 204, height: 68)), with: .color(palette.groundShadow.swiftUIColor))

        let mat = Path(roundedRect: CGRect(x: -38, y: 12, width: 76, height: 22), cornerRadius: 6)
        ctx.fill(mat, with: .color(Color(red: 0.929, green: 0.788, blue: 0.588)))
        ctx.stroke(mat, with: .color(Color(red: 0.729, green: 0.569, blue: 0.388).opacity(0.62)), lineWidth: 1.2)

        let chimney = Path(roundedRect: CGRect(x: 34, y: -148, width: 20, height: 34), cornerRadius: 3)
        ctx.fill(chimney, with: .color(Color(red: 0.882, green: 0.588, blue: 0.459)))
        ctx.stroke(chimney, with: .color(Color(red: 0.663, green: 0.412, blue: 0.314).opacity(0.60)), lineWidth: 1.2)
        if tod.isLanternLit || isChristmas {
            for k in 0..<3 {
                let p = (timeSec * 0.26 + Double(k) * 0.33).truncatingRemainder(dividingBy: 1.0)
                let px = 44.0 + sin(p * 4.0 + Double(k)) * 8.0 + p * 10.0
                let py = -154.0 - p * 38.0
                let r = CGFloat(5.0 + p * 7.5)
                ctx.fill(Path(ellipseIn: CGRect(x: px - Double(r), y: py - Double(r), width: Double(r * 2), height: Double(r * 2))), with: .color(Color.white.opacity((1 - p) * 0.38)))
            }
        }

        let wall = Path(roundedRect: CGRect(x: -78, y: -96, width: 156, height: 104), cornerRadius: 8)
        ctx.fill(wall, with: .color(Color(red: 0.976, green: 0.894, blue: 0.753)))
        for ly in [-72.0, -48.0, -24.0] {
            var seam = Path()
            seam.move(to: CGPoint(x: -76, y: ly))
            seam.addLine(to: CGPoint(x: 76, y: ly))
            ctx.stroke(seam, with: .color(Color(red: 0.816, green: 0.678, blue: 0.494).opacity(0.42)), lineWidth: 1.0)
        }
        ctx.stroke(wall, with: .color(Color(red: 0.722, green: 0.549, blue: 0.365).opacity(0.62)), lineWidth: 1.6)

        let porthole = Path(ellipseIn: CGRect(x: 44, y: -64, width: 22, height: 22))
        ctx.fill(porthole, with: .color(tod.isLanternLit ? Color(red: 1.0, green: 0.92, blue: 0.58) : Color(red: 0.64, green: 0.85, blue: 0.94)))
        ctx.stroke(porthole, with: .color(Color(red: 0.678, green: 0.514, blue: 0.341).opacity(0.65)), lineWidth: 1.4)
        if tod.isLanternLit {
            ctx.fill(
                Path(ellipseIn: CGRect(x: 24, y: -84, width: 62, height: 62)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.52).opacity(0.38), Color.clear]), center: CGPoint(x: 55, y: -53), startRadius: 4, endRadius: 31)
            )
        }

        var door = Path()
        door.move(to: CGPoint(x: -36, y: 8))
        door.addLine(to: CGPoint(x: -36, y: -42))
        door.addArc(center: CGPoint(x: 0, y: -42), radius: 36, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        door.addLine(to: CGPoint(x: 36, y: 8))
        door.closeSubpath()
        ctx.fill(door, with: .color(Color(red: 0.255, green: 0.212, blue: 0.196)))

        var roof = Path()
        roof.move(to: CGPoint(x: -98, y: -86))
        roof.addLine(to: CGPoint(x: -6, y: -158))
        roof.addLine(to: CGPoint(x: 94, y: -86))
        roof.addLine(to: CGPoint(x: 74, y: -76))
        roof.addLine(to: CGPoint(x: -6, y: -134))
        roof.addLine(to: CGPoint(x: -82, y: -76))
        roof.closeSubpath()
        ctx.fill(roof, with: .linearGradient(Gradient(colors: [Color(red: 0.337, green: 0.592, blue: 0.796), Color(red: 0.251, green: 0.490, blue: 0.706)]), startPoint: CGPoint(x: 0, y: -158), endPoint: CGPoint(x: 0, y: -76)))
        ctx.stroke(roof, with: .color(Color(red: 0.180, green: 0.376, blue: 0.561).opacity(0.60)), lineWidth: 1.7)

        let plate = Path(roundedRect: CGRect(x: -27, y: -107, width: 54, height: 18), cornerRadius: 9)
        ctx.fill(plate, with: .color(Color(red: 1.0, green: 0.992, blue: 0.969)))
        ctx.stroke(plate, with: .color(Color(red: 0.722, green: 0.549, blue: 0.365).opacity(0.62)), lineWidth: 1.2)
        ctx.draw(Text("大饼家").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(red: 0.365, green: 0.247, blue: 0.161)), at: CGPoint(x: 0, y: -98))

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
        } else if festival == .newYear {
            // Festive New Year starlight bunting draped across the blue roof eaves + glowing 2027 plaque
            let colors: [Color] = [
                Color(red: 0.99, green: 0.84, blue: 0.32),
                Color(red: 0.16, green: 0.29, blue: 0.56),
                Color(red: 0.94, green: 0.36, blue: 0.38),
                Color(red: 0.99, green: 0.92, blue: 0.58),
            ]
            var wire = Path()
            wire.move(to: CGPoint(x: -76, y: -86))
            wire.addQuadCurve(to: CGPoint(x: 74, y: -86), control: CGPoint(x: 0, y: -70))
            ctx.stroke(wire, with: .color(Color(red: 0.96, green: 0.80, blue: 0.30)), lineWidth: 1.5)
            for k in 0..<7 {
                let t = Double(k + 1) / 8.0
                let inv = 1.0 - t
                let fx = inv * inv * -76.0 + 2 * inv * t * 0.0 + t * t * 74.0
                let fy = inv * inv * -86.0 + 2 * inv * t * -70.0 + t * t * -86.0
                let sway = sin(timeSec * 3.0 + Double(k)) * 1.4
                var pennant = Path()
                pennant.move(to: CGPoint(x: fx - 6.0, y: fy))
                pennant.addLine(to: CGPoint(x: fx + 6.0, y: fy))
                pennant.addLine(to: CGPoint(x: fx + sway, y: fy + 12.5))
                pennant.closeSubpath()
                ctx.fill(pennant, with: .color(colors[k % colors.count]))
            }
            // Golden New Year star medallion next to door
            let badge = Path(roundedRect: CGRect(x: -66, y: -74, width: 28, height: 18), cornerRadius: 5)
            ctx.fill(badge, with: .color(Color(red: 0.16, green: 0.28, blue: 0.54)))
            ctx.stroke(badge, with: .color(Color(red: 0.99, green: 0.84, blue: 0.32)), lineWidth: 1.3)
            var yrCtx = ctx
            yrCtx.translateBy(x: -52, y: -65)
            yrCtx.scaleBy(x: 0.76, y: 0.76)
            yrCtx.draw(Text("2027").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1.0, green: 0.90, blue: 0.44)), at: .zero)
        } else if festival == .springFestival {
            // Traditional crimson Spring Festival couplets flanking the arched door + golden diamond 福 plaque + pair of red lanterns
            let cRed = Color(red: 0.84, green: 0.16, blue: 0.18)
            let cGold = Color(red: 0.98, green: 0.83, blue: 0.32)
            // Left & right vertical couplet scrolls
            for cx in [-48.0, 48.0] {
                let scroll = Path(roundedRect: CGRect(x: cx - 6.5, y: -58, width: 13, height: 56), cornerRadius: 2.5)
                ctx.fill(scroll, with: .color(cRed))
                ctx.stroke(scroll, with: .color(cGold), lineWidth: 1.0)
                // Delicate golden calligraphy brush marks
                for row in 0..<4 {
                    let ry = -49.0 + Double(row) * 12.0
                    var mark = Path()
                    mark.move(to: CGPoint(x: cx - 3.2, y: ry))
                    mark.addLine(to: CGPoint(x: cx + 3.2, y: ry + 1.2))
                    mark.move(to: CGPoint(x: cx, y: ry - 2.6))
                    mark.addLine(to: CGPoint(x: cx - 1.2, y: ry + 3.2))
                    ctx.stroke(mark, with: .color(cGold.opacity(0.92)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                }
            }
            // Horizontal banner (横批) above doorway
            let banner = Path(roundedRect: CGRect(x: -28, y: -88, width: 56, height: 13), cornerRadius: 2.5)
            ctx.fill(banner, with: .color(cRed))
            ctx.stroke(banner, with: .color(cGold), lineWidth: 1.0)
            var bTxtCtx = ctx
            bTxtCtx.translateBy(x: 0, y: -81.5)
            bTxtCtx.scaleBy(x: 0.72, y: 0.72)
            bTxtCtx.draw(Text("万事顺意").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(cGold), at: .zero)

            // Auspicious diamond 福 plaque perched neatly at roof gable peak
            var fuDiamond = Path()
            fuDiamond.move(to: CGPoint(x: -6, y: -131))
            fuDiamond.addLine(to: CGPoint(x: 6, y: -119))
            fuDiamond.addLine(to: CGPoint(x: -6, y: -107))
            fuDiamond.addLine(to: CGPoint(x: -18, y: -119))
            fuDiamond.closeSubpath()
            ctx.fill(fuDiamond, with: .color(cRed))
            ctx.stroke(fuDiamond, with: .color(cGold), lineWidth: 1.2)
            var fuTxtCtx = ctx
            fuTxtCtx.translateBy(x: -6, y: -119)
            fuTxtCtx.scaleBy(x: 0.84, y: 0.84)
            fuTxtCtx.draw(Text("福").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(cGold), at: .zero)

            // Pair of swaying glowing red palace lanterns hung under left & right roof eaves
            let sway = sin(timeSec * 2.4) * 2.2
            for lx in [-78.0, 74.0] {
                let glowR: CGFloat = tod.isLanternLit ? 22 : 12
                ctx.fill(
                    Path(ellipseIn: CGRect(x: lx + sway - Double(glowR), y: -71 - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                    with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.60, blue: 0.24).opacity(tod.isLanternLit ? 0.52 : 0.24), .clear]), center: CGPoint(x: lx + sway, y: -71), startRadius: 2, endRadius: glowR)
                )
                drawMiniRedLantern(in: ctx, x: lx + sway, y: -71, scale: 1.0)
            }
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
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 54)), with: .color(palette.groundShadow.swiftUIColor))
        let outer = Path(ellipseIn: CGRect(x: -56, y: -26, width: 112, height: 48))
        ctx.fill(outer, with: .color(Color(red: 0.388, green: 0.655, blue: 0.808)))
        ctx.stroke(outer, with: .color(Color(red: 0.255, green: 0.486, blue: 0.635).opacity(0.62)), lineWidth: 1.4)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -21, width: 84, height: 34)), with: .color(Color(red: 1.000, green: 0.992, blue: 0.969)))
    }

    private func drawFoodDish(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -11, width: 84, height: 32)), with: .color(palette.groundShadow.swiftUIColor))
        let tray = Path(roundedRect: CGRect(x: -36, y: -12, width: 72, height: 18), cornerRadius: 6)
        ctx.fill(tray, with: .color(Color(red: 0.910, green: 0.741, blue: 0.522)))
        ctx.stroke(tray, with: .color(Color(red: 0.678, green: 0.498, blue: 0.314).opacity(0.62)), lineWidth: 1.2)
        ctx.fill(Path(ellipseIn: CGRect(x: -31, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4.5, y: -14.8, width: 23, height: 9.6)), with: .color(Color(red: 0.522, green: 0.878, blue: 0.965)))
    }

    private func drawToyBasket(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -30, y: -9, width: 60, height: 26)), with: .color(palette.groundShadow.swiftUIColor))
        var body = Path()
        body.move(to: CGPoint(x: -26, y: -20))
        body.addLine(to: CGPoint(x: -20, y: 4))
        body.addQuadCurve(to: CGPoint(x: 20, y: 4), control: CGPoint(x: 0, y: 12))
        body.addLine(to: CGPoint(x: 26, y: -20))
        body.closeSubpath()
        ctx.fill(body, with: .color(Color(red: 0.933, green: 0.745, blue: 0.486)))
        ctx.stroke(body, with: .color(Color(red: 0.706, green: 0.514, blue: 0.286).opacity(0.62)), lineWidth: 1.3)
    }

    private func drawSideTable(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -52, y: -18, width: 112, height: 48)), with: .color(palette.groundShadow.swiftUIColor))
        for (lx, ly) in [(-34.0, -8.0), (34.0, -8.0), (0.0, 12.0)] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: ly - 44))
            leg.addLine(to: CGPoint(x: lx, y: ly))
            ctx.stroke(leg, with: .color(Color(red: 0.808, green: 0.529, blue: 0.306)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -54, y: -71, width: 108, height: 48)), with: .color(Color(red: 0.902, green: 0.620, blue: 0.376)))
        ctx.fill(Path(ellipseIn: CGRect(x: -46, y: -66.5, width: 92, height: 39)), with: .color(Color(red: 0.996, green: 0.992, blue: 0.976).opacity(0.96)))
    }

    private func drawGardenBench(in rawCtx: GraphicsContext, x: Double, y: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        let woodA = tod == .night ? Color(red: 0.56, green: 0.57, blue: 0.59) : Color(red: 0.929, green: 0.745, blue: 0.514)
        let woodB = tod == .night ? Color(red: 0.62, green: 0.64, blue: 0.66) : Color(red: 0.965, green: 0.808, blue: 0.588)
        let woodStroke = tod == .night ? Color(red: 0.34, green: 0.39, blue: 0.46).opacity(0.68) : Color(red: 0.678, green: 0.498, blue: 0.306).opacity(0.62)
        ctx.fill(Path(ellipseIn: CGRect(x: -72, y: -12, width: 144, height: 40)), with: .color(palette.groundShadow.swiftUIColor))
        for lx in [-50.0, 50.0] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: -44))
            leg.addLine(to: CGPoint(x: lx, y: 6))
            ctx.stroke(leg, with: .color(Color(red: 0.282, green: 0.392, blue: 0.416)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        let back = Path(roundedRect: CGRect(x: -64, y: -50, width: 128, height: 16), cornerRadius: 4)
        ctx.fill(back, with: .color(woodA))
        ctx.stroke(back, with: .color(woodStroke), lineWidth: 1.3)
        let seat = Path(roundedRect: CGRect(x: -68, y: -26, width: 136, height: 16), cornerRadius: 4)
        ctx.fill(seat, with: .color(woodB))
        ctx.stroke(seat, with: .color(woodStroke), lineWidth: 1.3)
    }

    private func drawBirdbath(in rawCtx: GraphicsContext, x: Double, y: Double, tod: ForestTimeOfDay, palette: ForestPainterlyPalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        let stoneFill = tod == .night ? Color(red: 0.64, green: 0.72, blue: 0.80) : Color(red: 0.961, green: 0.973, blue: 0.965)
        let stoneStroke = tod == .night ? Color(red: 0.42, green: 0.52, blue: 0.62).opacity(0.70) : Color(red: 0.729, green: 0.784, blue: 0.773).opacity(0.62)
        let waterFill = tod == .night ? palette.pondWaterTop.swiftUIColor : Color(red: 0.459, green: 0.863, blue: 0.941)
        ctx.fill(Path(ellipseIn: CGRect(x: -32, y: -7, width: 64, height: 26)), with: .color(palette.groundShadow.swiftUIColor))
        let stem = Path(roundedRect: CGRect(x: -10, y: -44, width: 20, height: 48), cornerRadius: 6)
        ctx.fill(stem, with: .color(stoneFill))
        ctx.stroke(stem, with: .color(stoneStroke), lineWidth: 1.3)
        let basin = Path(ellipseIn: CGRect(x: -34, y: -58, width: 68, height: 28))
        ctx.fill(basin, with: .color(stoneFill))
        ctx.stroke(basin, with: .color(stoneStroke), lineWidth: 1.3)
        ctx.fill(Path(ellipseIn: CGRect(x: -27, y: -55, width: 54, height: 20)), with: .color(waterFill))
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
        let r = 12 * sc
        let sh = max(0, 1 - ball.z / 180)
        rawCtx.fill(Path(ellipseIn: CGRect(x: ball.x - r * 1.1 * sh, y: ball.y - r * 0.45 * sh + 2, width: r * 2.2 * sh, height: r * 0.9 * sh)), with: .color(Color(red: 0.11, green: 0.25, blue: 0.19).opacity(0.20 * sh)))
        var ctx = rawCtx
        ctx.translateBy(x: ball.x, y: ball.y - ball.z * sc - r * 0.7)
        ctx.rotate(by: .radians(ball.spin))
        let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.fill(circle, with: .color(Color(red: 0.949, green: 0.722, blue: 0.400)))
        ctx.stroke(circle, with: .color(Color(red: 0.769, green: 0.514, blue: 0.196).opacity(0.75)), lineWidth: 1.4)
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
            outfitId: dabingPet.profile.outfitId,
            flipX: facingLeft,
            isDragging: false,
            dragSwingAngle: 0,
            landingBounceAge: nil,
            pawSwatAge: nil,
            lookOffset: .zero,
            actionElapsed: sim.dogState == .eat ? max(0, 2.6 - sim.eatTimer) : 0,
            snackFlight: nil,
            particles: [],
            christmasSeason: seasonalTheme.isChristmasSeason,
            activeFestival: seasonalTheme.activeFestival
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
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        // Ground shadow
        ctx.fill(Path(ellipseIn: CGRect(x: -136, y: -14, width: 272, height: 64)), with: .color(palette.groundShadow.swiftUIColor))

        // Two-tier warm limestone stepped plinth
        let stoneA = tod == .night ? Color(red: 0.56, green: 0.65, blue: 0.74) : Color(red: 0.95, green: 0.93, blue: 0.87)
        let stoneB = tod == .night ? Color(red: 0.42, green: 0.50, blue: 0.60) : Color(red: 0.85, green: 0.81, blue: 0.73)
        let stoneStroke = Color(red: 0.62, green: 0.56, blue: 0.48).opacity(0.55)

        let base1 = Path(roundedRect: CGRect(x: -120, y: -6, width: 240, height: 28), cornerRadius: 8)
        ctx.fill(base1, with: .linearGradient(Gradient(colors: [stoneA, stoneB]), startPoint: CGPoint(x: 0, y: -6), endPoint: CGPoint(x: 0, y: 22)))
        ctx.stroke(base1, with: .color(stoneStroke), lineWidth: 1.2)

        let base2 = Path(roundedRect: CGRect(x: -102, y: -18, width: 204, height: 18), cornerRadius: 6)
        ctx.fill(base2, with: .color(stoneA))
        ctx.stroke(base2, with: .color(stoneStroke), lineWidth: 1.1)

        // Front central stone entry steps
        let step1 = Path(roundedRect: CGRect(x: -32, y: 12, width: 64, height: 14), cornerRadius: 3)
        ctx.fill(step1, with: .color(stoneA))
        ctx.stroke(step1, with: .color(stoneStroke), lineWidth: 1.0)

        // Cozy wooden interior bench & back railing
        let pillarMain = tod == .night ? Color(red: 0.52, green: 0.22, blue: 0.22) : Color(red: 0.74, green: 0.24, blue: 0.22)
        let pillarDark = tod == .night ? Color(red: 0.34, green: 0.14, blue: 0.15) : Color(red: 0.52, green: 0.15, blue: 0.14)
        let woodWarm = tod == .night ? Color(red: 0.58, green: 0.44, blue: 0.36) : Color(red: 0.86, green: 0.66, blue: 0.44)

        // Back pillars (slightly recessed)
        for px in [-66.0, 66.0] {
            let p = Path(roundedRect: CGRect(x: px - 5.5, y: -122, width: 11, height: 106), cornerRadius: 3)
            ctx.fill(p, with: .color(pillarDark))
        }
        // Back balustrade + cozy bench
        let backRail = Path(roundedRect: CGRect(x: -72, y: -46, width: 144, height: 6), cornerRadius: 2.5)
        ctx.fill(backRail, with: .color(woodWarm))
        let bench = Path(roundedRect: CGRect(x: -54, y: -32, width: 108, height: 9), cornerRadius: 3)
        ctx.fill(bench, with: .color(woodWarm))
        ctx.stroke(bench, with: .color(pillarDark.opacity(0.45)), lineWidth: 1.0)

        // Front main vermilion timber columns
        for px in [-84.0, 84.0] {
            let col = Path(roundedRect: CGRect(x: px - 6.5, y: -128, width: 13, height: 114), cornerRadius: 3)
            ctx.fill(col, with: .linearGradient(Gradient(colors: [pillarMain, pillarDark]), startPoint: CGPoint(x: px - 6.5, y: -120), endPoint: CGPoint(x: px + 6.5, y: -120)))
            ctx.stroke(col, with: .color(pillarDark.opacity(0.65)), lineWidth: 1.0)
            // Carved stone column plinth
            ctx.fill(Path(roundedRect: CGRect(x: px - 9.5, y: -20, width: 19, height: 8), cornerRadius: 2.5), with: .color(stoneB))
        }

        // Front side railings (leaving center steps open)
        for (rx0, rx1) in [(-82.0, -34.0), (34.0, 82.0)] {
            let rail = Path(roundedRect: CGRect(x: rx0, y: -44, width: rx1 - rx0, height: 6), cornerRadius: 2.5)
            ctx.fill(rail, with: .color(woodWarm))
            ctx.stroke(rail, with: .color(pillarDark.opacity(0.5)), lineWidth: 0.9)
            for bx in stride(from: rx0 + 8, through: rx1 - 6, by: 14) {
                ctx.fill(Path(CGRect(x: bx - 2, y: -38, width: 4, height: 22)), with: .color(woodWarm.opacity(0.9)))
            }
        }

        // Carved timber lintel beam + golden-framed pavilion nameplate ("望星亭")
        let beam = Path(roundedRect: CGRect(x: -94, y: -132, width: 188, height: 14), cornerRadius: 3.5)
        ctx.fill(beam, with: .color(pillarMain))
        ctx.stroke(beam, with: .color(Color(red: 0.95, green: 0.78, blue: 0.34).opacity(0.65)), lineWidth: 1.1)

        // Central hanging palace lantern beneath the beam (always warmly lit at sunset/night or Spring Festival)
        let centerLit = tod.isLanternLit || festival == .springFestival || festival == .newYear
        let lanternSway = sin(timeSec * 2.0) * 2.6
        if centerLit {
            let glowR: CGFloat = tod.isLanternLit ? 46 : 24
            let gCol = festival == .springFestival
                ? Color(red: 1.0, green: 0.62, blue: 0.24)
                : Color(red: 1.0, green: 0.88, blue: 0.48)
            ctx.fill(
                Path(ellipseIn: CGRect(x: lanternSway - Double(glowR), y: -96 - Double(glowR), width: Double(glowR * 2), height: Double(glowR * 2))),
                with: .radialGradient(Gradient(colors: [gCol.opacity(tod.isLanternLit ? 0.50 : 0.26), .clear]), center: CGPoint(x: lanternSway, y: -96), startRadius: 3, endRadius: glowR)
            )
        }
        drawMiniRedLantern(in: ctx, x: lanternSway, y: -96, scale: 1.12)

        // Sweeping double-eave upturned storybook roof (slate-jade tiles with warm gold ridge trim)
        let roofLight = tod == .night ? Color(red: 0.22, green: 0.40, blue: 0.48) : Color(red: 0.24, green: 0.50, blue: 0.52)
        let roofDeep = tod == .night ? Color(red: 0.12, green: 0.24, blue: 0.32) : Color(red: 0.14, green: 0.34, blue: 0.38)
        let roofStroke = Color(red: 0.10, green: 0.24, blue: 0.28).opacity(0.75)

        // Lower sweeping roof tier
        var lowerRoof = Path()
        lowerRoof.move(to: CGPoint(x: -136, y: -124))
        lowerRoof.addQuadCurve(to: CGPoint(x: -74, y: -164), control: CGPoint(x: -102, y: -136))
        lowerRoof.addLine(to: CGPoint(x: 74, y: -164))
        lowerRoof.addQuadCurve(to: CGPoint(x: 136, y: -124), control: CGPoint(x: 102, y: -136))
        lowerRoof.addQuadCurve(to: CGPoint(x: 106, y: -116), control: CGPoint(x: 124, y: -112))
        lowerRoof.addLine(to: CGPoint(x: -106, y: -116))
        lowerRoof.addQuadCurve(to: CGPoint(x: -136, y: -124), control: CGPoint(x: -124, y: -112))
        lowerRoof.closeSubpath()
        ctx.fill(lowerRoof, with: .linearGradient(Gradient(colors: [roofLight, roofDeep]), startPoint: CGPoint(x: -80, y: -164), endPoint: CGPoint(x: 80, y: -116)))
        ctx.stroke(lowerRoof, with: .color(roofStroke), lineWidth: 1.5)

        // Upper graceful pyramid tier with upturned corner tips
        var upperRoof = Path()
        upperRoof.move(to: CGPoint(x: -88, y: -160))
        upperRoof.addQuadCurve(to: CGPoint(x: 0, y: -214), control: CGPoint(x: -44, y: -176))
        upperRoof.addQuadCurve(to: CGPoint(x: 88, y: -160), control: CGPoint(x: 44, y: -176))
        upperRoof.addQuadCurve(to: CGPoint(x: 0, y: -154), control: CGPoint(x: 44, y: -152))
        upperRoof.addQuadCurve(to: CGPoint(x: -88, y: -160), control: CGPoint(x: -44, y: -152))
        upperRoof.closeSubpath()
        ctx.fill(upperRoof, with: .linearGradient(Gradient(colors: [roofLight, roofDeep]), startPoint: CGPoint(x: -50, y: -214), endPoint: CGPoint(x: 50, y: -154)))
        ctx.stroke(upperRoof, with: .color(roofStroke), lineWidth: 1.5)

        // Golden roof finial pearl at apex
        ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -224, width: 12, height: 12)), with: .color(Color(red: 0.96, green: 0.78, blue: 0.28)))
        ctx.stroke(Path(ellipseIn: CGRect(x: -6, y: -224, width: 12, height: 12)), with: .color(Color(red: 0.70, green: 0.48, blue: 0.10)), lineWidth: 1.1)

        // Pavilion carved wooden nameplate
        let plaque = Path(roundedRect: CGRect(x: -36, y: -140, width: 72, height: 22), cornerRadius: 6)
        ctx.fill(plaque, with: .color(festival == .springFestival ? Color(red: 0.80, green: 0.14, blue: 0.16) : Color(red: 0.18, green: 0.29, blue: 0.34)))
        ctx.stroke(plaque, with: .color(Color(red: 0.97, green: 0.82, blue: 0.34)), lineWidth: 1.5)
        let plaqueTitle = festival == .springFestival ? "迎春亭" : (festival == .newYear ? "星愿亭" : "望星亭")
        ctx.draw(Text(plaqueTitle).font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.99, green: 0.90, blue: 0.56)), at: CGPoint(x: 0, y: -129))

        // Festival-specific pavilion roof accents
        if festival == .springFestival {
            let eaveSway = sin(timeSec * 2.3 + 0.8) * 2.4
            for ex in [-118.0, 118.0] {
                drawMiniRedLantern(in: ctx, x: ex + eaveSway, y: -108, scale: 0.92)
            }
        } else if festival == .newYear {
            // Twinkling champagne-gold starlight bulbs along lower roof eaves
            for idx in 0..<7 {
                let bx = -108.0 + Double(idx) * 36.0
                let by = -117.0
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
        let sc = ForestYardGeometry.depthScale(y: y)
        let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: x / ForestYardGeometry.worldW)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        let culmDark = tod == .night ? Color(red: 0.14, green: 0.36, blue: 0.30) : Color(red: 0.24, green: 0.56, blue: 0.34)
        let culmLight = tod == .night ? Color(red: 0.24, green: 0.52, blue: 0.42) : Color(red: 0.44, green: 0.74, blue: 0.42)
        let leafCol = tod == .night ? Color(red: 0.20, green: 0.48, blue: 0.40) : Color(red: 0.34, green: 0.68, blue: 0.36)

        let stalks: [(dx: CGFloat, h: CGFloat, w: CGFloat, lean: CGFloat)] = [
            (-16, 128, 5.2, -7), (-4, 152, 6.0, 4), (10, 136, 5.4, 9), (22, 110, 4.6, 13),
        ]
        for (i, st) in stalks.enumerated() {
            let sway = CGFloat(wind * 6.5 + sin(timeSec * 1.8 + Double(seed + i)) * 2.2)
            let topX = st.dx + st.lean + sway
            let topY = -st.h
            var stalk = Path()
            stalk.move(to: CGPoint(x: st.dx, y: 2))
            stalk.addQuadCurve(to: CGPoint(x: topX, y: topY), control: CGPoint(x: st.dx + st.lean * 0.45 + sway * 0.4, y: -st.h * 0.52))
            ctx.stroke(stalk, with: .color(i.isMultiple(of: 2) ? culmDark : culmLight), style: StrokeStyle(lineWidth: st.w, lineCap: .round))

            // Bamboo nodes & delicate leaves along upper half
            for nodeIdx in 1...4 {
                let t = CGFloat(nodeIdx) / 5.0
                let nx = st.dx + (topX - st.dx) * t
                let ny = -st.h * t
                var ring = Path()
                ring.move(to: CGPoint(x: nx - st.w * 0.65, y: ny))
                ring.addLine(to: CGPoint(x: nx + st.w * 0.65, y: ny))
                ctx.stroke(ring, with: .color(Color.white.opacity(tod == .night ? 0.20 : 0.42)), lineWidth: 1.3)

                if nodeIdx >= 2 {
                    for dir in [-1.0, 1.0] as [CGFloat] {
                        var leaf = Path()
                        leaf.move(to: CGPoint(x: nx, y: ny))
                        leaf.addQuadCurve(to: CGPoint(x: nx + dir * 20, y: ny - 8 + dir * 4), control: CGPoint(x: nx + dir * 10, y: ny - 10))
                        leaf.addQuadCurve(to: CGPoint(x: nx, y: ny), control: CGPoint(x: nx + dir * 10, y: ny - 2))
                        ctx.fill(leaf, with: .color(leafCol.opacity(0.88)))
                    }
                }
            }
        }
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
        let sc = ForestYardGeometry.depthScale(y: y)
        let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: x / ForestYardGeometry.worldW)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: (flip ? -1 : 1) * sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -44, y: -8, width: 88, height: 22)), with: .color(palette.groundShadow.swiftUIColor))

        let barkCol = tod == .night ? Color(red: 0.24, green: 0.20, blue: 0.24) : Color(red: 0.36, green: 0.24, blue: 0.20)
        let sway = CGFloat(wind * 3.5)

        // Gnarled artistic trunk & reaching boughs
        var trunk = Path()
        trunk.move(to: CGPoint(x: -6, y: 2))
        trunk.addQuadCurve(to: CGPoint(x: 10, y: -58), control: CGPoint(x: -10, y: -32))
        trunk.addQuadCurve(to: CGPoint(x: -18 + sway * 0.6, y: -116), control: CGPoint(x: 12, y: -86))
        ctx.stroke(trunk, with: .color(barkCol), style: StrokeStyle(lineWidth: 10.5, lineCap: .round))

        var boughR = Path()
        boughR.move(to: CGPoint(x: 6, y: -56))
        boughR.addQuadCurve(to: CGPoint(x: 52 + sway, y: -96), control: CGPoint(x: 34, y: -64))
        ctx.stroke(boughR, with: .color(barkCol), style: StrokeStyle(lineWidth: 6.2, lineCap: .round))

        var boughL = Path()
        boughL.move(to: CGPoint(x: -4, y: -82))
        boughL.addQuadCurve(to: CGPoint(x: -54 + sway, y: -108), control: CGPoint(x: -28, y: -82))
        ctx.stroke(boughL, with: .color(barkCol), style: StrokeStyle(lineWidth: 5.2, lineCap: .round))

        // Lush clusters of crimson & blush-pink plum blossoms
        let blossomDark = tod == .night ? Color(red: 0.72, green: 0.22, blue: 0.38) : Color(red: 0.88, green: 0.22, blue: 0.38)
        let blossomMid = tod == .night ? Color(red: 0.84, green: 0.42, blue: 0.56) : Color(red: 0.96, green: 0.46, blue: 0.60)
        let blossomLight = tod == .night ? Color(red: 0.94, green: 0.70, blue: 0.78) : Color(red: 1.0, green: 0.82, blue: 0.88)
        let clusters: [(CGFloat, CGFloat, CGFloat)] = [
            (-48, -108, 16), (-28, -94, 15), (-16, -120, 19), (6, -110, 17),
            (28, -88, 16), (48, -98, 18), (18, -72, 14), (-34, -120, 14), (36, -112, 15),
        ]
        for (idx, (bx, by, br)) in clusters.enumerated() {
            let cx = bx + sway * 0.8
            let cy = by + CGFloat(sin(timeSec * 1.9 + Double(idx)) * 1.4)
            ctx.fill(Path(ellipseIn: CGRect(x: cx - br, y: cy - br * 0.78, width: br * 2, height: br * 1.56)), with: .color(blossomDark.opacity(0.86)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - br * 0.75, y: cy - br * 0.68, width: br * 1.45, height: br * 1.15)), with: .color(blossomMid.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - br * 0.45, y: cy - br * 0.55, width: br * 0.85, height: br * 0.72)), with: .color(blossomLight.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.0, y: cy - 2.0, width: 4.0, height: 4.0)), with: .color(Color(red: 1.0, green: 0.88, blue: 0.36)))
        }

        // Red wish ribbons flutter on plum branches during Spring Festival
        if festival == .springFestival {
            for (rx, ry) in [(-32.0, -90.0), (34.0, -84.0)] {
                let rSway = sin(timeSec * 3.4 + rx) * 3.2
                var rib = Path()
                rib.move(to: CGPoint(x: rx + Double(sway * 0.6), y: ry))
                rib.addQuadCurve(to: CGPoint(x: rx + Double(sway * 0.6) + rSway, y: ry + 20), control: CGPoint(x: rx + Double(sway * 0.6) + rSway * 0.4, y: ry + 10))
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
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -50, y: -8, width: 100, height: 22)), with: .color(palette.groundShadow.swiftUIColor))

        let woodMain = tod == .night ? Color(red: 0.48, green: 0.36, blue: 0.30) : Color(red: 0.74, green: 0.52, blue: 0.34)
        let woodDark = tod == .night ? Color(red: 0.32, green: 0.24, blue: 0.22) : Color(red: 0.54, green: 0.36, blue: 0.22)

        // Two timber posts + overhanging top lintel bar
        for px in [-38.0, 38.0] {
            let post = Path(roundedRect: CGRect(x: px - 4.5, y: -92, width: 9, height: 96), cornerRadius: 3)
            ctx.fill(post, with: .color(woodMain))
            ctx.stroke(post, with: .color(woodDark), lineWidth: 1.1)
        }
        let bar = Path(roundedRect: CGRect(x: -48, y: -96, width: 96, height: 10), cornerRadius: 4)
        ctx.fill(bar, with: .color(woodMain))
        ctx.stroke(bar, with: .color(woodDark), lineWidth: 1.1)

        // 4 hanging glass/ceramic wind chimes with swaying wish ribbons
        let swingBoost = sim.chimeSwingTimer > 0 ? sin(sim.chimeSwingTimer * 16.0) * min(1.0, sim.chimeSwingTimer) * 0.32 : 0.0
        let bellColors: [Color] = festival == .springFestival
            ? [
                Color(red: 0.88, green: 0.18, blue: 0.22),
                Color(red: 0.96, green: 0.76, blue: 0.24),
                Color(red: 0.90, green: 0.22, blue: 0.26),
                Color(red: 0.96, green: 0.76, blue: 0.24),
            ]
            : [
                Color(red: 0.68, green: 0.88, blue: 0.96),
                Color(red: 0.99, green: 0.82, blue: 0.86),
                Color(red: 0.98, green: 0.90, blue: 0.56),
                Color(red: 0.76, green: 0.92, blue: 0.80),
            ]
        let slipColors: [Color] = festival == .springFestival
            ? [Color(red: 0.90, green: 0.18, blue: 0.22), Color(red: 0.98, green: 0.82, blue: 0.30)]
            : [Color(red: 1.0, green: 0.97, blue: 0.90), Color(red: 0.99, green: 0.88, blue: 0.91)]

        for i in 0..<4 {
            let cx = -25.5 + Double(i) * 17.0
            let naturalSway = sin(timeSec * 2.1 + Double(i) * 0.85) * 0.08
            var cCtx = ctx
            cCtx.translateBy(x: cx, y: -86)
            cCtx.rotate(by: .radians(naturalSway + swingBoost * (i.isMultiple(of: 2) ? 1.0 : -0.85)))

            var string = Path()
            string.move(to: .zero)
            string.addLine(to: CGPoint(x: 0, y: 12))
            cCtx.stroke(string, with: .color(Color.white.opacity(0.75)), lineWidth: 1.0)

            // Bell dome
            var bell = Path()
            bell.move(to: CGPoint(x: -6.5, y: 24))
            bell.addQuadCurve(to: CGPoint(x: 6.5, y: 24), control: CGPoint(x: 0, y: 8))
            bell.closeSubpath()
            cCtx.fill(bell, with: .color(bellColors[i]))
            cCtx.stroke(bell, with: .color(Color.white.opacity(0.7)), lineWidth: 0.9)

            // Hanging wish card / ribbon slip
            let slip = Path(roundedRect: CGRect(x: -3.4, y: 27, width: 6.8, height: 19), cornerRadius: 1.5)
            cCtx.fill(slip, with: .color(slipColors[i % slipColors.count]))
            cCtx.stroke(slip, with: .color(Color(red: 0.82, green: 0.62, blue: 0.44).opacity(0.55)), lineWidth: 0.8)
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
        let sc = ForestYardGeometry.depthScale(y: y)
        let bounce = sim.festivePropBounceTimer > 0 ? (1.0 + abs(sin(sim.festivePropBounceTimer * 14.0)) * 0.08 * min(1.0, sim.festivePropBounceTimer)) : 1.0
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -40, y: -8, width: 80, height: 22)), with: .color(palette.groundShadow.swiftUIColor))

        ctx.scaleBy(x: 1.0 / bounce, y: bounce)

        // Warm wooden & stone circular launch pedestal
        let stone = tod == .night ? Color(red: 0.56, green: 0.64, blue: 0.72) : Color(red: 0.94, green: 0.91, blue: 0.85)
        let pedestal = Path(roundedRect: CGRect(x: -32, y: -22, width: 64, height: 24), cornerRadius: 6)
        ctx.fill(pedestal, with: .color(stone))
        ctx.stroke(pedestal, with: .color(Color(red: 0.64, green: 0.58, blue: 0.50).opacity(0.6)), lineWidth: 1.2)

        // Festive firework tubes in red, navy-gold & amber
        let tubes: [(dx: CGFloat, h: CGFloat, col: Color)] = [
            (-16, 30, Color(red: 0.86, green: 0.22, blue: 0.24)),
            (-4, 38, Color(red: 0.18, green: 0.32, blue: 0.60)),
            (8, 34, Color(red: 0.94, green: 0.68, blue: 0.22)),
            (19, 27, Color(red: 0.86, green: 0.22, blue: 0.24)),
        ]
        for (idx, tb) in tubes.enumerated() {
            let r = Path(roundedRect: CGRect(x: tb.dx - 5, y: -22 - tb.h, width: 10, height: tb.h), cornerRadius: 2.5)
            ctx.fill(r, with: .color(tb.col))
            ctx.stroke(r, with: .color(Color(red: 0.98, green: 0.84, blue: 0.36)), lineWidth: 1.0)
            // Sparkling fuse glow tip
            let spark = 0.55 + 0.45 * sin(timeSec * 6.0 + Double(idx) * 1.4)
            ctx.fill(
                Path(ellipseIn: CGRect(x: tb.dx - 5, y: -24 - tb.h - 5, width: 10, height: 10)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.46).opacity(0.70 * spark), .clear]), center: CGPoint(x: tb.dx, y: -24 - tb.h), startRadius: 0.5, endRadius: 5)
            )
        }

        // Small inviting label tag ("点放烟花")
        let tag = Path(roundedRect: CGRect(x: -30, y: -15, width: 60, height: 15), cornerRadius: 7.5)
        ctx.fill(tag, with: .color(festival == .springFestival ? Color(red: 0.84, green: 0.16, blue: 0.18) : Color(red: 0.18, green: 0.30, blue: 0.54)))
        ctx.stroke(tag, with: .color(Color(red: 0.98, green: 0.84, blue: 0.36)), lineWidth: 1.0)
        var tagTxtCtx = ctx
        tagTxtCtx.translateBy(x: 0, y: -7.5)
        tagTxtCtx.scaleBy(x: 0.76, y: 0.76)
        tagTxtCtx.draw(Text("点放烟花").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1.0, green: 0.92, blue: 0.58)), at: .zero)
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
