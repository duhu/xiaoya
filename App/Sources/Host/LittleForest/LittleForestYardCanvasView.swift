import AppKit
import SwiftUI

// MARK: - 2.5D Interactive Dabing Courtyard Canvas View

struct LittleForestYardCanvasView: View {
    @ObservedObject var store: LittleForestStore
    @ObservedObject var dabingPet: NativeDabingPetController
    @ObservedObject var sim: LittleForestYardSim
    let onTapRipeFruit: (ForestFruitInstance) -> Void
    let onTapFallenSeed: (ForestFruitInstance) -> Void
    let onTapTree: (ForestTreeInstance) -> Void
    var onTapPest: (() -> Void)? = nil
    let onDismissDrawers: () -> Void

    @State private var lastDragTranslation: CGSize = .zero

    var body: some View {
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

        // 2. Tap Ripe Fruit
        for tree in store.snapshot.trees {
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

        // 3.5 Tap Any Tree -> open 6-stage tree growth inspector
        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let sc = ForestYardGeometry.depthScale(y: pos.y) * pos.scale
            if hypot(Double(wp.x) - pos.x, Double(wp.y) - (pos.y - 72 * sc)) <= 72 * sc {
                onTapTree(tree)
                return
            }
        }

        // 4. Tap Food Dish or Cushion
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

    // MARK: Master 2.5D Courtyard Renderer

    private func drawYardScene(ctx rawCtx: GraphicsContext, size: CGSize, timeSec: Double) {
        let vw = size.width
        let vh = size.height

        // 1. Parallax Sunlit Sky, Sun Glow, Clouds & Rolling Hills
        let skyRect = CGRect(x: 0, y: 0, width: vw, height: vh)
        rawCtx.fill(
            Path(skyRect),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.875, green: 0.949, blue: 0.918), Color(red: 0.969, green: 0.984, blue: 0.957)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: vh * 0.65)
            )
        )

        let sunX = vw * 0.82 - CGFloat(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.08
        let sunY = vh * 0.18
        rawCtx.fill(
            Path(ellipseIn: CGRect(x: sunX - 180, y: sunY - 180, width: 360, height: 360)),
            with: .radialGradient(
                Gradient(colors: [Color(red: 1.0, green: 0.957, blue: 0.776).opacity(0.55), Color.clear]),
                center: CGPoint(x: sunX, y: sunY),
                startRadius: 8,
                endRadius: 180
            )
        )

        // Drifting storybook clouds
        let cShift = CGFloat(-sim.camX * 0.14 + sin(timeSec * 0.12) * 16)
        drawCloud(in: rawCtx, cx: 240 + cShift, cy: vh * 0.17, r: 30)
        drawCloud(in: rawCtx, cx: 640 + cShift, cy: vh * 0.13, r: 24)
        drawCloud(in: rawCtx, cx: 1020 + cShift, cy: vh * 0.19, r: 32)

        // World-space transformed context
        var wCtx = rawCtx
        wCtx.translateBy(x: vw * 0.5, y: vh * 0.5)
        wCtx.scaleBy(x: sim.zoom, y: sim.zoom)
        wCtx.translateBy(x: -sim.camX, y: -sim.camY)

        drawCourtyardGround(in: wCtx, timeSec: timeSec)
        drawCushion(in: wCtx, x: Double(ForestYardGeometry.cushionSpot.x), y: Double(ForestYardGeometry.cushionSpot.y))

        // Depth-sorted entities (back-to-front by footY)
        struct DrawEntry {
            let footY: Double
            let draw: (GraphicsContext) -> Void
        }
        var queue: [DrawEntry] = [
            DrawEntry(footY: 525) { drawDoghouse(in: $0, x: 345, y: 525) },
            DrawEntry(footY: 745) { drawFoodDish(in: $0, x: 255, y: 745) },
            DrawEntry(footY: 795) { drawToyBasket(in: $0, x: 455, y: 795) },
            DrawEntry(footY: 765) { drawSideTable(in: $0, x: 635, y: 765) },
            DrawEntry(footY: 495) { drawGardenBench(in: $0, x: 960, y: 495) },
            DrawEntry(footY: 785) { drawBirdbath(in: $0, x: 1755, y: 785) },
            DrawEntry(footY: sim.dogY) { drawYardDabing(in: $0, timeSec: timeSec) },
            DrawEntry(footY: sim.bird.flying ? 9999 : sim.bird.y + 1) { drawBird(in: $0, timeSec: timeSec) },
        ]

        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let ripe = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
            queue.append(DrawEntry(footY: pos.y) { drawWorldTree(in: $0, tree: tree, ripeFruits: ripe, timeSec: timeSec) })
        }

        for seed in store.snapshot.fruits where seed.state == .fallen {
            queue.append(DrawEntry(footY: seed.groundY) { drawFallenSeed(in: $0, seed: seed, timeSec: timeSec) })
        }

        if sim.ball.active {
            queue.append(DrawEntry(footY: sim.ball.y) { drawYardBall(in: $0) })
        }

        queue.sort { $0.footY < $1.footY }
        for item in queue {
            item.draw(wCtx)
        }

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
            case .dust, .crumb:
                let r = p.size * sc
                pCtx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: py - r, width: r * 2, height: r * 2)), with: .color(p.color))
            }
        }

        // 2. Bottom-right Minimap (exact Xiaomi Growth layout)
        drawMinimap(in: rawCtx, viewSize: size)
    }

    private func drawCloud(in ctx: GraphicsContext, cx: CGFloat, cy: CGFloat, r: CGFloat) {
        let color = Color.white.opacity(0.72)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 1.55, y: cy - r * 0.5, width: r * 1.4, height: r * 1.4)), with: .color(color))
        ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.15, y: cy - r * 0.52, width: r * 1.5, height: r * 1.5)), with: .color(color))
    }

    private func drawCourtyardGround(in ctx: GraphicsContext, timeSec: Double) {
        let groundRect = CGRect(x: 0, y: 415, width: ForestYardGeometry.worldW, height: ForestYardGeometry.worldH - 415)
        ctx.fill(
            Path(groundRect),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.710, green: 0.859, blue: 0.725), Color(red: 0.659, green: 0.831, blue: 0.682), Color(red: 0.765, green: 0.894, blue: 0.780)]),
                startPoint: CGPoint(x: 0, y: 415),
                endPoint: CGPoint(x: 0, y: ForestYardGeometry.worldH)
            )
        )

        // Soft sunlit lawn patches
        ctx.fill(Path(ellipseIn: CGRect(x: 150, y: 505, width: 640, height: 310)), with: .color(Color(red: 0.910, green: 0.969, blue: 0.839).opacity(0.24)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1400, y: 455, width: 680, height: 350)), with: .color(Color(red: 0.910, green: 0.969, blue: 0.839).opacity(0.24)))

        // Right Zone: Elevated 阳光果坡 terrace + wooden steps
        ctx.fill(Path(roundedRect: CGRect(x: 1425, y: 445, width: 680, height: 415), cornerRadius: 42), with: .color(Color(red: 0.592, green: 0.776, blue: 0.624)))
        ctx.fill(Path(roundedRect: CGRect(x: 1425, y: 435, width: 680, height: 405), cornerRadius: 42), with: .color(Color(red: 0.682, green: 0.847, blue: 0.698)))
        let step1 = Path(roundedRect: CGRect(x: 1404, y: 628, width: 22, height: 84), cornerRadius: 5)
        ctx.fill(step1, with: .color(Color(red: 0.784, green: 0.608, blue: 0.431)))
        ctx.stroke(step1, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)
        let step2 = Path(roundedRect: CGRect(x: 1422, y: 632, width: 22, height: 76), cornerRadius: 5)
        ctx.fill(step2, with: .color(Color(red: 0.851, green: 0.682, blue: 0.502)))
        ctx.stroke(step2, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)

        // Empty tree planting beds
        let usedSlots = Set(store.snapshot.trees.map(\.slot))
        for (idx, sl) in ForestYardGeometry.treeSlots.enumerated() where !usedSlots.contains(idx) && !sl.potted {
            let bed = Path(ellipseIn: CGRect(x: sl.x - 34, y: sl.y - 14, width: 68, height: 28))
            ctx.fill(bed, with: .color(Color(red: 0.604, green: 0.471, blue: 0.329).opacity(0.16)))
            ctx.stroke(bed, with: .color(Color(red: 0.525, green: 0.376, blue: 0.231).opacity(0.35)), style: StrokeStyle(lineWidth: 1.6, dash: [5, 5]))
        }

        // Back white picket fence
        ctx.fill(Path(CGRect(x: 70, y: 392, width: ForestYardGeometry.worldW - 140, height: 7)), with: .color(Color(red: 0.906, green: 0.871, blue: 0.796)))
        ctx.fill(Path(CGRect(x: 70, y: 412, width: ForestYardGeometry.worldW - 140, height: 7)), with: .color(Color(red: 0.906, green: 0.871, blue: 0.796)))
        var fx = 80.0
        while fx <= ForestYardGeometry.worldW - 80 {
            var post = Path()
            post.move(to: CGPoint(x: fx - 7, y: 428))
            post.addLine(to: CGPoint(x: fx - 7, y: 384))
            post.addLine(to: CGPoint(x: fx, y: 376))
            post.addLine(to: CGPoint(x: fx + 7, y: 384))
            post.addLine(to: CGPoint(x: fx + 7, y: 428))
            post.closeSubpath()
            ctx.fill(post, with: .color(Color(red: 0.953, green: 0.925, blue: 0.878)))
            ctx.stroke(post, with: .color(Color(red: 0.706, green: 0.647, blue: 0.549)), lineWidth: 1.2)
            fx += 34
        }

        // Center Zone: 盆栽广场 cobblestone oval
        let plazaOuter = Path(ellipseIn: CGRect(x: 1120 - 195, y: 665 - 108, width: 390, height: 216))
        ctx.fill(plazaOuter, with: .color(Color(red: 0.910, green: 0.875, blue: 0.788)))
        ctx.stroke(plazaOuter, with: .color(Color(red: 0.788, green: 0.741, blue: 0.635)), lineWidth: 3)
        ctx.fill(Path(ellipseIn: CGRect(x: 1120 - 165, y: 665 - 88, width: 330, height: 176)), with: .color(Color(red: 0.949, green: 0.922, blue: 0.851)))

        // Stepping stones connecting all 3 zones
        let stones: [(Double, Double, Double, Double)] = [
            (350, 610, 28, 15), (415, 645, 26, 14), (485, 678, 30, 15), (560, 682, 26, 14),
            (635, 672, 28, 14), (710, 668, 30, 15), (785, 666, 28, 14), (860, 666, 30, 15),
            (1345, 668, 28, 14), (1480, 670, 28, 14), (1555, 658, 26, 13), (1630, 675, 28, 14),
            (1710, 695, 26, 13), (1790, 682, 28, 14),
        ]
        for (sx, sy, rx, ry) in stones {
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry + 3, width: rx * 2, height: ry * 2)), with: .color(Color(red: 0.275, green: 0.376, blue: 0.290).opacity(0.14)))
            let st = Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry, width: rx * 2, height: ry * 2))
            ctx.fill(st, with: .color(Color(red: 0.937, green: 0.906, blue: 0.831)))
            ctx.stroke(st, with: .color(Color(red: 0.792, green: 0.749, blue: 0.655)), lineWidth: 1.4)
        }

        // Tap-to-walk ripples
        for rp in sim.ripples {
            let p = rp.life / rp.maxLife
            let sc = ForestYardGeometry.depthScale(y: rp.y)
            let rx = (12 + p * 34) * sc
            let ry = (5 + p * 14) * sc
            ctx.stroke(
                Path(ellipseIn: CGRect(x: rp.x - rx, y: rp.y - ry, width: rx * 2, height: ry * 2)),
                with: .color(Color(red: 0.361, green: 0.486, blue: 0.576).opacity((1 - p) * 0.8)),
                lineWidth: 2.2
            )
        }
    }

    private func drawDoghouse(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -96, y: -22, width: 204, height: 68)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.18)))

        let wall = Path(roundedRect: CGRect(x: -78, y: -96, width: 156, height: 104), cornerRadius: 8)
        ctx.fill(wall, with: .color(Color(red: 0.906, green: 0.788, blue: 0.624)))
        ctx.stroke(wall, with: .color(Color(red: 0.612, green: 0.471, blue: 0.322)), lineWidth: 2.4)

        var door = Path()
        door.move(to: CGPoint(x: -36, y: 8))
        door.addLine(to: CGPoint(x: -36, y: -42))
        door.addArc(center: CGPoint(x: 0, y: -42), radius: 36, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
        door.addLine(to: CGPoint(x: 36, y: 8))
        door.closeSubpath()
        ctx.fill(door, with: .color(Color(red: 0.278, green: 0.212, blue: 0.169)))

        var roof = Path()
        roof.move(to: CGPoint(x: -98, y: -86))
        roof.addLine(to: CGPoint(x: -6, y: -158))
        roof.addLine(to: CGPoint(x: 94, y: -86))
        roof.addLine(to: CGPoint(x: 74, y: -76))
        roof.addLine(to: CGPoint(x: -6, y: -134))
        roof.addLine(to: CGPoint(x: -82, y: -76))
        roof.closeSubpath()
        ctx.fill(roof, with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.stroke(roof, with: .color(Color(red: 0.247, green: 0.353, blue: 0.431)), lineWidth: 2.6)

        let plate = Path(roundedRect: CGRect(x: -27, y: -107, width: 54, height: 18), cornerRadius: 9)
        ctx.fill(plate, with: .color(Color(red: 1.0, green: 0.976, blue: 0.933)))
        ctx.stroke(plate, with: .color(Color(red: 0.612, green: 0.471, blue: 0.322)), lineWidth: 1.5)
        ctx.draw(Text("大饼家").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(red: 0.365, green: 0.259, blue: 0.176)), at: CGPoint(x: 0, y: -98))
    }

    private func drawCushion(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 54)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.14)))
        let outer = Path(ellipseIn: CGRect(x: -56, y: -26, width: 112, height: 48))
        ctx.fill(outer, with: .color(Color(red: 0.482, green: 0.616, blue: 0.690)))
        ctx.stroke(outer, with: .color(Color(red: 0.322, green: 0.439, blue: 0.522)), lineWidth: 2)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -21, width: 84, height: 34)), with: .color(Color(red: 0.976, green: 0.965, blue: 0.937)))
    }

    private func drawFoodDish(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -11, width: 84, height: 32)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.15)))
        let tray = Path(roundedRect: CGRect(x: -36, y: -12, width: 72, height: 18), cornerRadius: 6)
        ctx.fill(tray, with: .color(Color(red: 0.784, green: 0.608, blue: 0.431)))
        ctx.stroke(tray, with: .color(Color(red: 0.545, green: 0.396, blue: 0.263)), lineWidth: 1.6)
        ctx.fill(Path(ellipseIn: CGRect(x: -31, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.361, green: 0.486, blue: 0.576)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4.5, y: -14.8, width: 23, height: 9.6)), with: .color(Color(red: 0.616, green: 0.847, blue: 0.902)))
    }

    private func drawToyBasket(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -30, y: -9, width: 60, height: 26)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.15)))
        var body = Path()
        body.move(to: CGPoint(x: -26, y: -20))
        body.addLine(to: CGPoint(x: -20, y: 4))
        body.addQuadCurve(to: CGPoint(x: 20, y: 4), control: CGPoint(x: 0, y: 12))
        body.addLine(to: CGPoint(x: 26, y: -20))
        body.closeSubpath()
        ctx.fill(body, with: .color(Color(red: 0.831, green: 0.639, blue: 0.416)))
        ctx.stroke(body, with: .color(Color(red: 0.600, green: 0.427, blue: 0.235)), lineWidth: 1.8)
    }

    private func drawSideTable(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -52, y: -18, width: 112, height: 48)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        for (lx, ly) in [(-34.0, -8.0), (34.0, -8.0), (0.0, 12.0)] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: ly - 44))
            leg.addLine(to: CGPoint(x: lx, y: ly))
            ctx.stroke(leg, with: .color(Color(red: 0.725, green: 0.427, blue: 0.235)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -54, y: -71, width: 108, height: 48)), with: .color(Color(red: 0.827, green: 0.514, blue: 0.298)))
        ctx.fill(Path(ellipseIn: CGRect(x: -46, y: -66.5, width: 92, height: 39)), with: .color(Color(red: 0.965, green: 0.980, blue: 0.988).opacity(0.9)))
    }

    private func drawGardenBench(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -72, y: -12, width: 144, height: 40)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        for lx in [-50.0, 50.0] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: -44))
            leg.addLine(to: CGPoint(x: lx, y: 6))
            ctx.stroke(leg, with: .color(Color(red: 0.282, green: 0.357, blue: 0.329)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        let back = Path(roundedRect: CGRect(x: -64, y: -50, width: 128, height: 16), cornerRadius: 4)
        ctx.fill(back, with: .color(Color(red: 0.847, green: 0.651, blue: 0.447)))
        ctx.stroke(back, with: .color(Color(red: 0.557, green: 0.396, blue: 0.239)), lineWidth: 1.8)
        let seat = Path(roundedRect: CGRect(x: -68, y: -26, width: 136, height: 16), cornerRadius: 4)
        ctx.fill(seat, with: .color(Color(red: 0.898, green: 0.722, blue: 0.525)))
        ctx.stroke(seat, with: .color(Color(red: 0.557, green: 0.396, blue: 0.239)), lineWidth: 1.8)
    }

    private func drawBirdbath(in rawCtx: GraphicsContext, x: Double, y: Double) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -32, y: -7, width: 64, height: 26)), with: .color(Color(red: 0.125, green: 0.267, blue: 0.204).opacity(0.16)))
        let stem = Path(roundedRect: CGRect(x: -10, y: -44, width: 20, height: 48), cornerRadius: 6)
        ctx.fill(stem, with: .color(Color(red: 0.843, green: 0.855, blue: 0.831)))
        ctx.stroke(stem, with: .color(Color(red: 0.561, green: 0.596, blue: 0.569)), lineWidth: 1.8)
        let basin = Path(ellipseIn: CGRect(x: -34, y: -58, width: 68, height: 28))
        ctx.fill(basin, with: .color(Color(red: 0.843, green: 0.855, blue: 0.831)))
        ctx.stroke(basin, with: .color(Color(red: 0.561, green: 0.596, blue: 0.569)), lineWidth: 1.8)
        ctx.fill(Path(ellipseIn: CGRect(x: -27, y: -55, width: 54, height: 20)), with: .color(Color(red: 0.639, green: 0.851, blue: 0.902)))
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
        wingCtx.fill(Path(ellipseIn: CGRect(x: -17, y: -7, width: 22, height: 10)), with: .color(Color(red: 0.337, green: 0.471, blue: 0.541)))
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
        ctx.stroke(circle, with: .color(Color(red: 0.769, green: 0.514, blue: 0.196)), lineWidth: 1.6)
    }

    // MARK: Organic Multi-Stage Botanical Tree Renderer

    private func drawWorldTree(in rawCtx: GraphicsContext, tree: ForestTreeInstance, ripeFruits: [ForestFruitInstance], timeSec: Double) {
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
            activePestCount: store.snapshot.activePests.count
        )
    }

    private func drawFallenSeed(in ctx: GraphicsContext, seed: ForestFruitInstance, timeSec: Double) {
        let sc = ForestYardGeometry.depthScale(y: seed.groundY)
        let r = CGFloat(11.5 * sc)
        let gx = CGFloat(seed.groundX)
        let gy = CGFloat(seed.groundY)

        ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 1.25, y: gy + r * 0.4, width: r * 2.5, height: r * 0.72)), with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.18)))

        let ringR = r * 1.55
        let ringPath = Path(ellipseIn: CGRect(x: gx - ringR, y: gy - ringR, width: ringR * 2, height: ringR * 2))
        ctx.stroke(ringPath, with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.18)), lineWidth: 3)

        let prog = min(1.0, Double(seed.sproutEnergy) / Double(LittleForestStore.sproutEnergyCost))
        if prog > 0.01 {
            var arc = Path()
            arc.addArc(center: CGPoint(x: gx, y: gy), radius: ringR, startAngle: .radians(-.pi / 2), endAngle: .radians(-.pi / 2 + prog * 2 * .pi), clockwise: false)
            ctx.stroke(arc, with: .color(Color(red: 0.063, green: 0.725, blue: 0.506)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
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
                .foregroundStyle(Color(red: 0.149, green: 0.302, blue: 0.243)),
            at: CGPoint(x: gx, y: gy + ringR + 12)
        )
    }

    // MARK: Unified Knitted Plush Dabing in the Yard (Same Entity & Renderer as Desktop)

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
            particles: []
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

    // MARK: Bottom-Right Minimap

    private func drawMinimap(in ctx: GraphicsContext, viewSize: CGSize) {
        let mw: CGFloat = 136
        let mh: CGFloat = 42
        let mx = viewSize.width - mw - 14
        let my = viewSize.height - mh - 52

        let box = Path(roundedRect: CGRect(x: mx, y: my, width: mw, height: mh), cornerRadius: 11)
        ctx.fill(box, with: .color(Color(red: 1.0, green: 0.992, blue: 0.965).opacity(0.86)))
        ctx.stroke(box, with: .color(Color(red: 0.510, green: 0.620, blue: 0.549).opacity(0.55)), lineWidth: 1.4)

        // 3 zone tint blocks
        ctx.fill(Path(CGRect(x: mx + 4, y: my + 14, width: mw * 0.33, height: mh - 18)), with: .color(Color(red: 0.655, green: 0.800, blue: 0.839).opacity(0.25)))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.33, y: my + 14, width: mw * 0.30, height: mh - 18)), with: .color(Color(red: 0.910, green: 0.875, blue: 0.788).opacity(0.45)))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.63, y: my + 14, width: mw * 0.32, height: mh - 18)), with: .color(Color(red: 0.659, green: 0.831, blue: 0.682).opacity(0.38)))

        let toMx: (Double) -> CGFloat = { wx in mx + 4 + CGFloat(wx / ForestYardGeometry.worldW) * (mw - 8) }
        let toMy: (Double) -> CGFloat = { wy in my + 4 + CGFloat(wy / ForestYardGeometry.worldH) * (mh - 8) }

        for t in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(t.slot)
            let tx = toMx(pos.x)
            let ty = toMy(pos.y)
            ctx.fill(Path(ellipseIn: CGRect(x: tx - 3, y: ty - 3, width: 6, height: 6)), with: .color(t.isPrimary ? Color(red: 0.851, green: 0.420, blue: 0.576) : Color(red: 0.125, green: 0.400, blue: 0.306)))
        }

        let dx = toMx(sim.dogX)
        let dy = toMy(sim.dogY)
        let activeScarf = dabingPet.scarfStyle
        ctx.fill(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(activeScarf.main))
        ctx.stroke(Path(ellipseIn: CGRect(x: dx - 4, y: dy - 4, width: 8, height: 8)), with: .color(.white), lineWidth: 1.2)

        // Viewport rectangle
        let vx0 = max(mx + 2, min(mx + mw - 10, toMx(sim.camX - (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vx1 = max(vx0 + 8, min(mx + mw - 2, toMx(sim.camX + (Double(viewSize.width) * 0.5) / sim.zoom)))
        let vy0 = max(my + 2, min(my + mh - 8, toMy(sim.camY - (Double(viewSize.height) * 0.5) / sim.zoom)))
        let vy1 = max(vy0 + 6, min(my + mh - 2, toMy(sim.camY + (Double(viewSize.height) * 0.5) / sim.zoom)))
        ctx.stroke(Path(CGRect(x: vx0, y: vy0, width: vx1 - vx0, height: vy1 - vy0)), with: .color(Color(red: 0.863, green: 0.604, blue: 0.275)), lineWidth: 1.5)
    }
}
