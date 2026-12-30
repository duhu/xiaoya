import SwiftUI

// MARK: - Shared 6-Stage Painterly Botanical Tree Renderer (Identical on Desktop Widget & Little Forest)

enum ForestTreeRenderer {
    private typealias V = SIMD2<Float>

    private struct Random {
        var state: UInt32
        mutating func next() -> Float {
            state &+= 0x6D2B79F5
            var t = state
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return Float(t ^ (t >> 14)) / 4_294_967_296
        }
    }

    private struct Curve {
        var origin: V
        var control: V
        var end: V
        func at(_ t: Float) -> (point: V, angle: Float) {
            let m: Float = 1 - t
            let first = origin * (m * m) + control * (2 * m * t)
            let direction = (control - origin) * (2 * m) + (end - control) * (2 * t)
            return (first + end * (t * t), atan2(direction.y, direction.x))
        }
    }

    private struct Branch {
        let curve: Curve
        let radii: V
        let depth: Int
        let birth: Float
        let span: Float
        let parent: Int?
        let attachment: Float
        let phase: Float
    }

    private struct Leaf {
        let branch: Int
        let t: Float
        let angle: Float
        let size: Float
        let birth: Float
        let layer: Int
        var cotyledon = false
    }

    private struct CrownCluster {
        let branch: Int
        let t: Float
        let offset: V
        let size: Float
        let birth: Float
        let layer: Int       // 0 = rear behind wood, 1 = mid canopy, 2 = sunlit upper canopy
        let exposure: Int    // 0 = deep shade, 1 = mid, 2 = warm lit, 3 = sunlit crown tip
        let variant: Int     // 0 or 1
        let phase: Float

        func diameter(opening: Float, energy: Float) -> CGFloat {
            // Young crowns leave space between forks, filling in as the tree flowers.
            let fullness = 0.72 + 0.28 * smooth(90, 195, energy)
            return CGFloat(size * (0.36 + 0.64 * opening) * fullness)
        }
    }

    private struct Bloom {
        let branch: Int
        let t: Float
        let offset: V
        let size: Float
        let birth: Float
        var light = false
        var angle: Float = 0
    }

    /// Crown centres in local points, measured up from the soil. The first pair
    /// defines the main forks. The first six tips also carry the six fruit slots.
    private struct TreeProfile {
        let trunk, girth, bend, fork: Float
        let leafLength, leafWidth, aspect: Float
        let centres: [(x: Float, height: Float, radius: Float)]

        static func species(_ id: String) -> Self {
            switch id {
            case "peach": // Low, open vase with a gap between the two fans.
                return Self(trunk: 115, girth: 12, bend: 17, fork: 0.39, leafLength: 1.38, leafWidth: 0.64, aspect: 0.74,
                            centres: [(-82, 132, 56), (88, 127, 54), (-63, 209, 54), (49, 172, 52),
                                      (-31, 154, 46), (107, 196, 51), (-112, 174, 52), (9, 116, 40)])
            case "pear": // Upright leader with a narrow spire.
                return Self(trunk: 192, girth: 12, bend: -6, fork: 0.46, leafLength: 0.88, leafWidth: 1.24, aspect: 1.1,
                            centres: [(-50, 130, 49), (54, 139, 47), (0, 246, 40), (3, 120, 47),
                                      (-32, 196, 49), (32, 195, 44), (0, 160, 52)])
            case "orange": // Short bole and a dense cushion of glossy leaves.
                return Self(trunk: 116, girth: 15, bend: -11, fork: 0.44, leafLength: 0.85, leafWidth: 1.12, aspect: 1,
                            centres: [(-62, 119, 54), (60, 117, 54), (-9, 190, 49), (0, 99, 47),
                                      (-53, 169, 50), (52, 166, 52), (1, 141, 47)])
            case "cherry": // Raised umbrella with two overhanging ends.
                return Self(trunk: 168, girth: 13, bend: 22, fork: 0.53, leafLength: 1.08, leafWidth: 0.90, aspect: 0.69,
                            centres: [(-98, 153, 61), (103, 145, 60), (-8, 224, 61), (14, 160, 63),
                                      (-54, 197, 65), (68, 194, 65), (-119, 131, 37), (125, 122, 37)])
            case "starfruit": // Alternating shelves, ending in a luminous topknot.
                return Self(trunk: 182, girth: 11, bend: -24, fork: 0.32, leafLength: 1.14, leafWidth: 0.82, aspect: 0.70,
                            centres: [(-77, 124, 63), (74, 139, 60), (-4, 244, 51), (2, 112, 48),
                                      (-44, 192, 58), (44, 203, 52), (12, 166, 37)])
            case "kumquat": // A compact standard above a long, curving stem.
                return Self(trunk: 167, girth: 10, bend: 24, fork: 0.66, leafLength: 0.73, leafWidth: 0.83, aspect: 0.86,
                            centres: [(-58, 152, 42), (57, 155, 43), (9, 216, 49), (0, 136, 43),
                                      (-45, 202, 47), (56, 204, 40), (0, 175, 51)])
            default: // Apple: broad round crown, a slight dip on the right.
                return Self(trunk: 153, girth: 16, bend: -12, fork: 0.44, leafLength: 1, leafWidth: 1, aspect: 0.94,
                            centres: [(-71, 155, 64), (78, 148, 59), (-13, 229, 65), (1, 131, 56),
                                      (-66, 207, 56), (56, 206, 60), (0, 179, 68)])
            }
        }
    }

    private struct Blueprint {
        var branches: [Branch] = []
        var leaves: [Leaf] = []
        var clusters: [CrownCluster] = []
        var flowers: [Bloom] = []
        var buds: [Bloom] = []
        let profile: TreeProfile

        init(seed: Int, profile: TreeProfile) {
            self.profile = profile
            var rng = Random(state: UInt32(truncatingIfNeeded: seed == 0 ? 104729 : seed))
            let lean = (rng.next() - 0.5) * 16
            let stem = Curve(origin: .zero, control: V(profile.bend, -profile.trunk * 0.52), end: V(lean, -profile.trunk))
            branches.append(Branch(curve: stem, radii: V(profile.girth, 3), depth: 0,
                                   birth: -47, span: 142, parent: nil, attachment: 0, phase: rng.next() * 6))

            // A terminal bud and two staggered pairs grow with the leading shoot.
            for (i, t) in [Float(0.96), 1, 0.60, 0.68, 1].enumerated() {
                let side: Float = i.isMultiple(of: 2) ? -1 : 1
                let angle: Float = i == 4 ? 0.12 : side * (0.94 + rng.next() * 0.30)
                leaves.append(Leaf(branch: 0, t: t, angle: angle, size: i == 4 ? 21 : 28,
                                   birth: [-18, -14, 7, 13, 20][i], layer: 2, cotyledon: true))
            }

            let tallest = profile.centres.map(\.height).max() ?? 220
            for (i, site) in profile.centres.enumerated() {
                let side: Float = site.x < 0 ? -1 : 1
                let onFork = i >= 2 && abs(site.x) > 38
                let parent = onFork ? (side < 0 ? 1 : 2) : 0
                let joint: Float = i < 2 ? profile.fork + Float(i) * 0.08 : (onFork ? 0.68 : 0.88)
                let start = branches[parent].curve.at(joint).point
                let end = V(site.x + (rng.next() - 0.5) * 14 + lean, -site.height + (rng.next() - 0.5) * 13)
                let elbow = start + (end - start) * 0.52 + V(side * (i < 2 ? 16 : 7), i < 2 ? 12 : -5)
                let curve = Curve(origin: start, control: elbow, end: end)
                let birth: Float = i < 2 ? 18 + Float(i) * 6 : 44 + rng.next() * 18
                let index = branches.count
                branches.append(Branch(curve: curve, radii: V(profile.girth * (i < 2 ? 0.54 : 0.26), 1.2),
                                       depth: onFork ? 2 : 1, birth: birth, span: 56,
                                       parent: parent, attachment: joint, phase: rng.next() * 6))

                for j in 0..<4 {
                    let sign: Float = j.isMultiple(of: 2) ? -1 : 1
                    leaves.append(Leaf(branch: index, t: 0.57 + Float(j) * 0.14, angle: sign * (0.7 + rng.next() * 0.56),
                                       size: 16 + rng.next() * 7, birth: birth + Float(j) * 4, layer: j % 3))
                }

                let upper = site.height > tallest * 0.76
                let exposure = (upper ? 2 : 1) + (site.x < 0 ? 1 : 0)
                let radius = site.radius * (0.96 + rng.next() * 0.08)
                // A dark inner cushion sits behind each branch, a lit lobe at the tip.
                for rear in [true, false] {
                    clusters.append(CrownCluster(
                        branch: index, t: rear ? 0.76 : 1, offset: rear ? V(0, 6) : .zero,
                        size: radius * (rear ? 2.0 : 2.34), birth: birth + (rear ? 22 : 29),
                        layer: rear ? 0 : (upper ? 2 : 1), exposure: rear ? 0 : exposure,
                        variant: rng.next() > 0.5 ? 1 : 0, phase: rng.next() * 6
                    ))
                }
                // Blossoms open in small sprays, offset from the fruit-bearing centre.
                let sideX = (rng.next() - 0.5) * radius * 0.9
                for j in 0..<4 {
                    let a = Float(j) * 2.4 + rng.next() * 0.42
                    let d = (j == 0 ? 0 : 13 + rng.next() * 6)
                    let offset = V(sideX + cos(a) * d, (sin(a) * d - 8) * profile.aspect)
                    flowers.append(Bloom(branch: index, t: 1, offset: offset, size: 6.5 + rng.next() * 3.0,
                                         birth: j == 0 ? 138 : 150 + rng.next() * 39, light: j == 1, angle: a))
                }
                buds.append(Bloom(branch: index, t: 1, offset: V(0, 8), size: 8 + rng.next() * 2, birth: 220 + rng.next() * 14))
            }
            clusters.sort { $0.exposure < $1.exposure }
        }
    }

    private struct LiveBranch {
        let curve: Curve
        let radii: V
        let growth: Float
        let sway: Float
        let depth: Int
        let phase: Float
    }

    private final class BlueprintCache: @unchecked Sendable {
        static let shared = BlueprintCache()
        private let lock = NSLock()
        private var storage: [String: Blueprint] = [:]

        func blueprint(seed: Int, speciesId: String) -> Blueprint {
            let key = "\(seed)|\(speciesId)"
            lock.lock()
            if let cached = storage[key] {
                lock.unlock()
                return cached
            }
            lock.unlock()
            let profile = TreeProfile.species(speciesId)
            let built = Blueprint(seed: seed, profile: profile)
            lock.lock()
            storage[key] = built
            lock.unlock()
            return built
        }
    }

    private struct TreePose {
        let energy: Float
        let zoom: Double
        let live: [LiveBranch?]
        let isPine: Bool
        let wind: Float

        // Both drawing and picking follow the same local anchors, including the
        // smaller evergreen, which does not use the orchard branch layout.
        func fruitPoint(slot: Int) -> CGPoint {
            let i = max(0, slot) % 6
            if isPine {
                let sites: [V] = [V(-60, -67), V(52, -81), V(-32, -120), V(31, -143), V(-16, -181), V(2, -213)]
                let p = sites[i]
                return CGPoint(x: CGFloat(p.x + wind * 2), y: CGFloat(p.y))
            }
            let tip = live[i + 1]?.curve.end ?? live[0]?.curve.end ?? .zero
            return CGPoint(x: CGFloat(tip.x + wind * 3.8), y: CGFloat(tip.y + 9))
        }
    }

    private static func evaluateLive(
        blueprint: Blueprint,
        tree: ForestTreeInstance,
        wind: Float,
        time: Float
    ) -> TreePose {
        let energy = Float(min(300, max(0, tree.energy)))
        if tree.speciesId == "christmas" {
            return TreePose(energy: energy, zoom: 0.21 + 0.79 * Double(energy) / 300, live: [], isPine: true, wind: wind)
        }
        // Keep growing after the forks have formed. Cap the mature size for the desktop growth pulse.
        let zoom = 0.93 + 0.32 * Double(smooth(86, 270, energy))
        var live: [LiveBranch?] = []
        live.reserveCapacity(blueprint.branches.count)

        for branch in blueprint.branches {
            let fraction = smooth(branch.birth, branch.birth + branch.span, energy)
            guard fraction > 0.005 else { live.append(nil); continue }
            var start = branch.curve.origin
            var angle: Float = 0
            if let parent = branch.parent {
                guard let ancestor = live[parent] else {
                    live.append(nil)
                    continue
                }
                start = ancestor.curve.at(branch.attachment).point
                angle = ancestor.sway
            }
            let depth = Float(branch.depth)
            angle += wind * (depth + 0.5) * 0.018 * (0.4 + 0.6 * fraction)
                + sin(time * 1.55 + branch.phase) * 0.011 * depth
            let origin = branch.curve.origin
            let control = start + rotate((branch.curve.control - origin) * fraction, angle)
            let end = start + rotate((branch.curve.end - origin) * fraction, angle)
            let curve = Curve(origin: start, control: control, end: end)
            let thickness = fraction * (0.55 + 0.55 * smooth(0, 220, energy))
            live.append(LiveBranch(curve: curve, radii: branch.radii * thickness, growth: fraction,
                                   sway: angle, depth: branch.depth, phase: branch.phase))
        }
        return TreePose(energy: energy, zoom: zoom, live: live, isPine: false, wind: wind)
    }

    static func fruitHitPoints(
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool,
        ripeFruits: [ForestFruitInstance],
        wind: Double = 0
    ) -> [(fruit: ForestFruitInstance, point: CGPoint)] {
        guard !ripeFruits.isEmpty else { return [] }
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId)
        let pose = evaluateLive(blueprint: blueprint, tree: tree, wind: Float(wind), time: 0)
        let rootY = y + (potted ? -78.0 : -2.0) * sc
        return ripeFruits.map { f in
            let local = pose.fruitPoint(slot: f.branchSlot)
            return (f, CGPoint(x: x + local.x * sc * pose.zoom, y: rootY + local.y * sc * pose.zoom))
        }
    }

    /// Tight silhouette hit-test path (pot + trunk + live foliage crown) so frameless desktop trees
    /// ignore hover, left-click, and right-click on transparent empty space around the plant.
    static func entityHitPath(
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool
    ) -> Path {
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId)
        let eval = evaluateLive(blueprint: blueprint, tree: tree, wind: 0, time: 0)
        var path = Path()

        // 1. Smiling ceramic pot or soil mound
        if potted {
            path.addRoundedRect(
                in: CGRect(x: x - 98 * sc, y: y - 84 * sc, width: 196 * sc, height: 106 * sc),
                cornerSize: CGSize(width: 18 * sc, height: 18 * sc)
            )
        } else {
            path.addEllipse(in: CGRect(x: x - 62 * sc, y: y - 22 * sc, width: 124 * sc, height: 48 * sc))
        }

        // 2. Trunk & live botanical crown
        let rootY = y + (potted ? -78.0 : -2.0) * sc
        let treeScale = sc * eval.zoom
        var crown = Path()
        if eval.isPine {
            let layers = Double(min(5, max(2, tree.stage)))
            let tip = -43 - (1 - 1 / layers) * 171 - 100 * (1 - (1 - 1 / layers) * 0.22)
            crown.addLines([CGPoint(x: -122, y: -27), CGPoint(x: -34, y: tip - 12),
                            CGPoint(x: 34, y: tip - 12), CGPoint(x: 122, y: -27)])
            crown.closeSubpath()
            crown.addRect(CGRect(x: -18, y: -43, width: 36, height: 44))
        } else {
            var wood = Path()
            for branch in eval.live.compactMap({ $0 }) {
                let c = branch.curve
                var limb = Path()
                limb.move(to: CGPoint(x: CGFloat(c.origin.x), y: CGFloat(c.origin.y)))
                limb.addQuadCurve(to: CGPoint(x: CGFloat(c.end.x), y: CGFloat(c.end.y)),
                                  control: CGPoint(x: CGFloat(c.control.x), y: CGFloat(c.control.y)))
                wood.addPath(limb.strokedPath(StrokeStyle(lineWidth: branch.depth == 0 ? 39 : 20, lineCap: .round)))
                if tree.stage < 3 {
                    crown.addEllipse(in: CGRect(x: CGFloat(c.end.x) - 36, y: CGFloat(c.end.y) - 32, width: 72, height: 56))
                }
            }
            for cluster in blueprint.clusters {
                guard let branch = eval.live[cluster.branch] else { continue }
                let opening = smooth(cluster.birth, cluster.birth + 46, eval.energy)
                guard opening > 0.04 else { continue }
                let center = branch.curve.at(cluster.t).point + cluster.offset * opening
                let rx = cluster.diameter(opening: opening, energy: eval.energy) * 0.43
                let ry = rx * CGFloat(blueprint.profile.aspect)
                crown.addEllipse(in: CGRect(x: CGFloat(center.x) - rx, y: CGFloat(center.y) - ry, width: 2 * rx, height: 2 * ry))
            }
            // Stroked outlines can wind opposite to ellipses and cancel taps at branch tips.
            crown = crown.union(wood)
        }
        path.addPath(crown, transform: CGAffineTransform(translationX: x, y: rootY).scaledBy(x: treeScale, y: treeScale))
        return path
    }

    static func drawTree(
        in rawCtx: GraphicsContext,
        x: Double,
        y: Double,
        scale sc: Double,
        tree: ForestTreeInstance,
        potted: Bool,
        ripeFruits: [ForestFruitInstance],
        timeSec: Double,
        wind: Double,
        showLabel: Bool = true,
        thirsty: Bool = false,
        activePestCount: Int = 0,
        timeOfDay: ForestTimeOfDay = .day,
        christmasSeason: Bool = false,
        activeFestival: XiaoyaActiveFestival = .none
    ) {
        let resolvedFestival: XiaoyaActiveFestival = activeFestival != .none ? activeFestival : (christmasSeason ? .christmas : .none)
        let sp = tree.species
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId)
        let time = Float(timeSec.truncatingRemainder(dividingBy: 3600))
        let windF = Float(wind)
        let eval = evaluateLive(blueprint: blueprint, tree: tree, wind: windF, time: time)
        let growthNorm = Double(smooth(0, 230, eval.energy))

        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        if thirsty {
            ctx.opacity = 0.84
        }

        // 1. Soft translucent dappled sunlight ground shadow (scales smoothly with growth)
        let shadowImage = ForestPainterlyAssetCache.shared.dappledShadow(for: timeOfDay)
        var shadowCtx = ctx
        shadowCtx.opacity *= potted ? 0.68 : 0.88
        if potted {
            let sw = CGFloat(236 + growthNorm * 56)
            let sh = CGFloat(46 + growthNorm * 14)
            shadowCtx.draw(
                Image(decorative: shadowImage, scale: 1.0),
                in: CGRect(x: -sw * 0.46 + 10, y: 24 - sh * 0.5, width: sw, height: sh)
            )
            drawSmilingPot(ctx, timeOfDay: timeOfDay, activeFestival: resolvedFestival)
        } else {
            let sw = CGFloat(156 + growthNorm * 224)
            let sh = CGFloat(44 + growthNorm * 54)
            shadowCtx.draw(
                Image(decorative: shadowImage, scale: 1.0),
                in: CGRect(x: -sw * 0.42 + 22, y: 8 - sh * 0.46, width: sw, height: sh)
            )
            drawSoftPlantingMound(ctx, timeOfDay: timeOfDay)
        }

        // 2. Procedural Painterly Tree or Bespoke 6-Stage Painterly Christmas Pine Tree
        let rootY: CGFloat = potted ? -78 : -2
        var tCtx = ctx
        tCtx.translateBy(x: 0, y: rootY)
        tCtx.scaleBy(x: eval.zoom, y: eval.zoom)
        if eval.isPine {
            drawChristmasPineTree(in: tCtx, stage: tree.stage, timeSec: timeSec, wind: wind, timeOfDay: timeOfDay)
        } else {
            let foliageRamp = ForestPainterlyPalette.foliageRamp(speciesId: tree.speciesId, timeOfDay: timeOfDay)
            let barkPalette = ForestPainterlyPalette.barkRibbons(timeOfDay: timeOfDay, speciesId: sp.id)
            let crownSprites = ForestPainterlyAssetCache.shared.crownSprites(speciesId: tree.speciesId, timeOfDay: timeOfDay)

            // Back foliage layer (deep shaded crown volume behind wood)
            drawCrownClusters(tCtx, blueprint: blueprint, live: eval.live, layer: 0, sprites: crownSprites, energy: eval.energy, wind: windF, time: time)
            drawSprigLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: 0, ramp: foliageRamp, energy: eval.energy, wind: windF, time: time)

            // Organic root flare for ground-planted trees
            if !potted && eval.energy > 42 {
                drawRootFlare(tCtx, energy: eval.energy, barkPalette: barkPalette)
            }

            // 5-ribbon painterly wood trunk & boughs
            for branch in eval.live.compactMap({ $0 }) {
                drawWood(tCtx, branch, energy: eval.energy, barkPalette: barkPalette, timeOfDay: timeOfDay)
            }

            // Mid & sunlit upper crown gouache clusters + delicate outer leaf sprigs
            drawCrownClusters(tCtx, blueprint: blueprint, live: eval.live, layer: 1, sprites: crownSprites, energy: eval.energy, wind: windF, time: time)
            drawSprigLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: 1, ramp: foliageRamp, energy: eval.energy, wind: windF, time: time)
            drawCrownClusters(tCtx, blueprint: blueprint, live: eval.live, layer: 2, sprites: crownSprites, energy: eval.energy, wind: windF, time: time)
            drawSprigLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: 2, ramp: foliageRamp, energy: eval.energy, wind: windF, time: time)

            // Root-collar grass tufts blending tree trunk seamlessly into the meadow
            if !potted {
                drawRootCollarGrass(tCtx, timeOfDay: timeOfDay)
            }

            // Lv.4+ 5-petal blossoms
            let petal = rgbHex(sp.petalHex, fallback: 0xFFF1F2)
            let keepsBlossoms = tree.speciesId == "peach" || tree.speciesId == "cherry"
            for bloom in blueprint.flowers where tree.stage >= 4 {
                guard let branch = eval.live[bloom.branch] else { continue }
                let opening = smooth(bloom.birth, bloom.birth + 22, eval.energy)
                guard opening > 0.02 else { continue }
                let position = branch.curve.at(bloom.t).point + bloom.offset
                let opacity = Double(1 - smooth(220, 274, eval.energy) * (keepsBlossoms ? 0.48 : 1))
                guard opacity > 0.01 else { continue }
                let basePetal = blendHex(petal, 0xFFFFFF, bloom.light ? 0.45 : 0)
                drawFlower(tCtx, position, radius: bloom.size * opening,
                           angle: bloom.angle + branch.sway * 2,
                           petal: basePetal, opacity: opacity * (timeOfDay == .night ? 0.78 : 1.0))
            }

            // Lv.5 immature green fruit buds (also shown at Lv.6 while waiting for next ripe fruit)
            if tree.stage == 5 || (tree.stage >= 6 && ripeFruits.isEmpty) {
                for bud in blueprint.buds {
                    guard let branch = eval.live[bud.branch] else { continue }
                    let opening = smooth(bud.birth, bud.birth + 24, eval.energy)
                    guard opening > 0.04 else { continue }
                    let position = branch.curve.at(bud.t).point + V(bud.offset.x, bud.offset.y * opening)
                    drawFruitGlyph(in: tCtx, x: CGFloat(position.x), y: CGFloat(position.y), r: CGFloat(bud.size * opening),
                                   shape: sp.shape, color: hexColor(0x88CC5E), highlight: hexColor(0xE2F7A6),
                                   isApple: sp.id == "apple")
                }
            }

            if tree.speciesId == "kumquat" && tree.stage >= 3 {
                drawKumquatTreeOrnaments(
                    in: tCtx,
                    live: eval.live,
                    stage: tree.stage,
                    timeSec: timeSec,
                    timeOfDay: timeOfDay
                )
            }

            if tree.stage >= 2 {
                switch resolvedFestival {
                case .christmas:
                    drawChristmasFruitTreeDecorations(
                        in: tCtx,
                        blueprint: blueprint,
                        live: eval.live,
                        energy: eval.energy,
                        stage: tree.stage,
                        timeSec: timeSec,
                        timeOfDay: timeOfDay
                    )
                case .newYear:
                    drawNewYearFruitTreeDecorations(
                        in: tCtx,
                        live: eval.live,
                        stage: tree.stage,
                        timeSec: timeSec,
                        timeOfDay: timeOfDay
                    )
                case .springFestival:
                    drawSpringFestivalFruitTreeDecorations(
                        in: tCtx,
                        live: eval.live,
                        stage: tree.stage,
                        timeSec: timeSec,
                        timeOfDay: timeOfDay
                    )
                case .none:
                    break
                }
            }
        }

        // Floating growth sparkles around potted tree (green for Lv.2..5, golden for Lv.6 mature)
        if potted && tree.energy >= 30 {
            let sparkCount = min(7, max(2, tree.energy / 40))
            for i in 0..<sparkCount {
                let idx = Float(i)
                let angle = time * 0.45 + idx * 1.9
                let sx = cos(angle * 1.1) * Float(55 + (i % 3) * 26)
                let sy = -85 - Float((i * 19) % 105) + sin(time * 1.3 + idx) * 12
                let alpha = 0.22 + 0.30 * (0.5 + 0.5 * sin(time * 2 + idx * 2.1))
                let r = CGFloat(2.4 + Float(i % 2))
                oval(tCtx, at: CGPoint(x: CGFloat(sx), y: CGFloat(sy)), rx: r, ry: r,
                     color: hexColor(tree.stage >= 6 ? 0xF5B93B : 0x73D27E).opacity(Double(alpha)))
            }
        }

        // Lv.6 Glowing Ripe Fruits swaying on branches
        let fruitRadius: CGFloat = potted ? 14 : 12.5
        for f in ripeFruits {
            let point = eval.fruitPoint(slot: f.branchSlot)
            let phase = Double(f.branchSlot)
            let pulse = 0.5 + 0.5 * sin(timeSec * 2.6 + phase * 1.3)
            let rot = wind * 0.09 + sin(timeSec * 2.1 + phase) * 0.05
            drawFruitGlyph(in: tCtx, x: point.x, y: point.y, r: fruitRadius, species: sp, rotation: rot, glow: pulse)
        }

        if activePestCount > 0 && tree.isPrimary {
            drawCaterpillarPest(in: ctx, count: activePestCount, potted: potted, timeSec: timeSec)
        }
        if thirsty && tree.isPrimary {
            let bob = CGFloat(sin(timeSec * 2.4) * 3.0)
            let dx: CGFloat = 52
            let dy: CGFloat = (potted ? -210 : -150) + bob
            var drop = Path()
            drop.move(to: CGPoint(x: dx, y: dy - 9))
            drop.addCurve(to: CGPoint(x: dx - 6.5, y: dy + 2), control1: CGPoint(x: dx - 3.5, y: dy - 4), control2: CGPoint(x: dx - 6.5, y: dy - 1))
            drop.addArc(center: CGPoint(x: dx, y: dy + 2), radius: 6.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
            drop.addCurve(to: CGPoint(x: dx, y: dy - 9), control1: CGPoint(x: dx + 6.5, y: dy - 1), control2: CGPoint(x: dx + 3.5, y: dy - 4))
            drop.closeSubpath()
            ctx.fill(drop, with: .color(Color(red: 0.25, green: 0.56, blue: 0.78).opacity(0.24)))
            ctx.stroke(drop, with: .color(Color(red: 0.20, green: 0.48, blue: 0.70)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }

        if showLabel {
            let tagText = "\(String(sp.name.prefix(4))) · Lv.\(tree.stage)"
            let pillW: CGFloat = 108
            let pillH: CGFloat = 23
            let py: CGFloat = potted ? 24 : 18
            let pill = Path(roundedRect: CGRect(x: -pillW * 0.5, y: py, width: pillW, height: pillH), cornerRadius: 11.5)
            let pillFill = timeOfDay == .night
                ? Color(red: 0.14, green: 0.22, blue: 0.30).opacity(0.88)
                : Color(red: 1.0, green: 0.996, blue: 0.976).opacity(0.90)
            let pillStroke = timeOfDay == .night
                ? Color.white.opacity(0.18)
                : Color(red: 0.18, green: 0.34, blue: 0.22).opacity(0.16)
            let labelInk = timeOfDay == .night
                ? Color(red: 0.90, green: 0.95, blue: 0.98)
                : Color(red: 0.15, green: 0.28, blue: 0.21)
            ctx.fill(pill, with: .color(pillFill))
            ctx.stroke(pill, with: .color(pillStroke), lineWidth: 1)
            ctx.draw(Text(tagText).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(labelInk), at: CGPoint(x: 0, y: py + pillH * 0.5))
        }
    }

    // MARK: - Painterly Planting Bed, Root Flare & Bark

    private static func drawSoftPlantingMound(_ ctx: GraphicsContext, timeOfDay: ForestTimeOfDay) {
        let palette = ForestPainterlyPalette.forTimeOfDay(timeOfDay)
        let bark = ForestPainterlyPalette.barkRibbons(timeOfDay: timeOfDay)
        let turf = Path(ellipseIn: CGRect(x: -46, y: -12, width: 92, height: 29))
        ctx.fill(turf, with: .linearGradient(
            Gradient(colors: [palette.meadowGradient[4].1.swiftUIColor, palette.meadowGradient[2].1.swiftUIColor]),
            startPoint: CGPoint(x: 0, y: -10), endPoint: CGPoint(x: 0, y: 16)
        ))
        let earth = Path(ellipseIn: CGRect(x: -33, y: -10, width: 66, height: 21))
        ctx.fill(earth, with: .linearGradient(
            Gradient(colors: [bark[0].swiftUIColor, bark[3].swiftUIColor]),
            startPoint: CGPoint(x: 2, y: -10), endPoint: CGPoint(x: -3, y: 14)
        ))
    }

    private static func drawRootFlare(_ ctx: GraphicsContext, energy: Float, barkPalette: [ForestRGBA]) {
        let strength = smooth(42, 195, energy)
        guard strength > 0.02 else { return }
        let shade = barkPalette[0].swiftUIColor
        let mid = barkPalette[2].swiftUIColor
        let lit = barkPalette[4].swiftUIColor

        let roots: [(startX: CGFloat, ctrlX: CGFloat, endX: CGFloat, endY: CGFloat, width: CGFloat, isLit: Bool)] = [
            (-5, -13, -24, 5.5, 5.2, true),
            (-2, -6, -12, 8.0, 4.4, true),
            (2, 7, 13, 8.2, 4.6, false),
            (5, 14, 24, 5.0, 5.0, false),
        ]
        for r in roots {
            let s = CGFloat(strength)
            let p = Path { path in
                path.move(to: CGPoint(x: r.startX * s, y: -14 * s))
                path.addQuadCurve(
                    to: CGPoint(x: r.endX * s, y: r.endY * s),
                    control: CGPoint(x: r.ctrlX * s, y: -2 * s)
                )
            }
            ctx.stroke(p, with: .color(shade), style: StrokeStyle(lineWidth: r.width * s, lineCap: .round))
            ctx.stroke(p, with: .color(r.isLit ? lit.opacity(0.75) : mid.opacity(0.8)), style: StrokeStyle(lineWidth: r.width * 0.48 * s, lineCap: .round))
        }
    }

    private static func drawRootCollarGrass(_ ctx: GraphicsContext, timeOfDay: ForestTimeOfDay) {
        let palette = ForestPainterlyPalette.forTimeOfDay(timeOfDay)
        let bladeDark = palette.meadowGrassBlades[min(1, palette.meadowGrassBlades.count - 1)].swiftUIColor
        let bladeLit = palette.meadowGrassBlades[min(3, palette.meadowGrassBlades.count - 1)].swiftUIColor
        let tufts: [(x: CGFloat, lean: CGFloat, h: CGFloat, lit: Bool)] = [
            (-26, -4, 9, true), (-21, -2, 11, false), (-14, -3, 10, true),
            (-7, -1, 8, false), (7, 2, 9, false), (14, 3, 11, true),
            (20, 4, 9, false), (26, 5, 8, true),
        ]
        for t in tufts {
            let p = Path { path in
                path.move(to: CGPoint(x: t.x, y: 4))
                path.addQuadCurve(
                    to: CGPoint(x: t.x + t.lean, y: 4 - t.h),
                    control: CGPoint(x: t.x + t.lean * 0.3, y: 4 - t.h * 0.55)
                )
            }
            ctx.stroke(p, with: .color(t.lit ? bladeLit : bladeDark), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }

    private static func drawWood(
        _ context: GraphicsContext,
        _ branch: LiveBranch,
        energy: Float,
        barkPalette: [ForestRGBA],
        timeOfDay: ForestTimeOfDay
    ) {
        let steps = branch.depth == 0 ? 10 : 7
        var centers: [V] = []
        var normals: [V] = []
        var radii: [Float] = []
        centers.reserveCapacity(steps + 1)
        normals.reserveCapacity(steps + 1)
        radii.reserveCapacity(steps + 1)

        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let (vertex, angle) = branch.curve.at(t)
            // In Y-down coordinates with upward trunk (angle ≈ -π/2):
            // unit(angle + π/2) points RIGHT (shade side); -normal points LEFT (sunlit side)
            let normal = unit(angle + .pi / 2)
            let radius = mix(branch.radii.x, branch.radii.y, t) * (branch.depth == 0 && i == 0 ? 1.18 : 1.0)
            centers.append(vertex)
            normals.append(normal)
            radii.append(radius)
        }

        let woodMaturity = CGFloat(smooth(26, 125, energy) * (branch.depth == 0 ? 1.0 : 0.78))
        let saplingGreen: ForestRGBA = timeOfDay == .night
            ? ForestRGBA(hex: 0x265446)
            : ForestRGBA(hex: 0x4E9B56)

        // 5 painterly cross-section ribbons: full width dark shade -> narrow sunlit warm left edge
        let ribbonBands: [(leftFrac: Float, rightFrac: Float, paletteIdx: Int)] = [
            (-1.00, 1.00, 0),   // deep bark shade (full silhouette)
            (-0.98, 0.52, 1),   // cool mid-dark wood
            (-0.95, 0.14, 2),   // rich warm bark midtone
            (-0.92, -0.24, 3),  // sunlit warm cinnamon wood
            (-0.88, -0.58, 4),  // sunlit ochre rim highlight on left
        ]

        let bandCount = branch.depth <= 1 ? ribbonBands.count : 3
        for b in 0..<bandCount {
            let band = ribbonBands[b]
            var leftPts: [CGPoint] = []
            var rightPts: [CGPoint] = []
            leftPts.reserveCapacity(steps + 1)
            rightPts.reserveCapacity(steps + 1)
            for i in 0...steps {
                let c = centers[i]
                let n = normals[i]
                let r = radii[i]
                let lp = c + n * (r * band.leftFrac)
                let rp = c + n * (r * band.rightFrac)
                leftPts.append(CGPoint(x: CGFloat(lp.x), y: CGFloat(lp.y)))
                rightPts.append(CGPoint(x: CGFloat(rp.x), y: CGFloat(rp.y)))
            }
            let shape = Path { p in
                p.addLines(leftPts + rightPts.reversed())
                p.closeSubpath()
            }
            let target = barkPalette[min(band.paletteIdx, barkPalette.count - 1)]
            let color = saplingGreen.blended(with: target, factor: woodMaturity).swiftUIColor
            context.fill(shape, with: .color(color))
        }

        // Subtle longitudinal bark fissure strokes & sunlit flecks on mature trunks and primary boughs
        if branch.depth <= 1 && branch.radii.x > 4.2 && woodMaturity > 0.35 {
            let fissureColor = barkPalette[0].withAlpha(0.45 * woodMaturity).swiftUIColor
            let fleckColor = barkPalette[4].withAlpha(0.38 * woodMaturity).swiftUIColor
            let offsets: [Float] = branch.depth == 0 ? [-0.46, -0.08, 0.34] : [-0.28, 0.24]
            for (idx, off) in offsets.enumerated() {
                let startI = idx == 0 ? 1 : 2
                let endI = max(startI + 1, steps - 1)
                var pts: [CGPoint] = []
                for i in startI...endI {
                    let wobble = sin(Float(i) * 1.4 + branch.phase + Float(idx) * 2.1) * 0.08
                    let p = centers[i] + normals[i] * (radii[i] * (off + wobble))
                    pts.append(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)))
                }
                let line = Path { $0.addLines(pts) }
                context.stroke(
                    line,
                    with: .color(off < -0.2 ? fleckColor : fissureColor),
                    style: StrokeStyle(lineWidth: max(0.85, CGFloat(branch.radii.x * 0.095)), lineCap: .round)
                )
            }
        }
    }

    // MARK: - Painterly Gouache Crown Clusters & Delicate Sprig Leaves

    private static func drawCrownClusters(
        _ context: GraphicsContext,
        blueprint: Blueprint,
        live: [LiveBranch?],
        layer: Int,
        sprites: [CGImage],
        energy: Float,
        wind: Float,
        time: Float
    ) {
        guard !sprites.isEmpty else { return }
        for cluster in blueprint.clusters where cluster.layer == layer {
            guard let branch = live[cluster.branch] else { continue }
            let opening = smooth(cluster.birth, cluster.birth + 46, energy)
            guard opening > 0.04 else { continue }

            let anchor = branch.curve.at(cluster.t).point + cluster.offset * opening
            let swayX = sin(time * 0.94 + cluster.phase) * (1.8 + abs(wind) * 2.4) + wind * 3.8
            let swayY = cos(time * 0.82 + cluster.phase) * 0.85

            let spriteIdx = min(sprites.count - 1, max(0, cluster.exposure * 2 + cluster.variant))
            let cgSprite = sprites[spriteIdx]
            let drawSize = cluster.diameter(opening: opening, energy: energy)
            let height = drawSize * CGFloat(blueprint.profile.aspect)
            let cx = CGFloat(anchor.x + swayX)
            let cy = CGFloat(anchor.y + swayY)

            var local = context
            local.opacity *= Double(min(1.0, opening * 1.15))
            local.draw(
                Image(decorative: cgSprite, scale: 1.0),
                in: CGRect(x: cx - drawSize * 0.5, y: cy - height * 0.5, width: drawSize, height: height)
            )
        }
    }

    private static func drawSprigLeaves(
        _ context: GraphicsContext,
        blueprint: Blueprint,
        live: [LiveBranch?],
        layer: Int,
        ramp: [ForestRGBA],
        energy: Float,
        wind: Float,
        time: Float
    ) {
        let rampIdx = layer == 0 ? 3 : layer == 1 ? 6 : 8
        let leafColor = ramp[min(rampIdx, ramp.count - 1)].swiftUIColor
        let veinColor = ramp[min(ramp.count - 1, rampIdx + 2)].withAlpha(0.36).swiftUIColor

        // Young shoots give way to the painted leaf masses.
        let matureFade: Float = 1 - smooth(75, 129, energy)
        guard matureFade > 0.01 else { return }

        for leaf in blueprint.leaves where leaf.layer == layer {
            guard let branch = live[leaf.branch] else { continue }
            let opening = smooth(leaf.birth, leaf.birth + 12, energy)
            let alpha = leaf.cotyledon ? 1 - smooth(60, 110, energy) : matureFade * min(1, branch.growth * 3)
            guard opening > 0.03, alpha > 0.04 else { continue }
            let (point, angle) = branch.curve.at(leaf.t)
            let flutter = sin(time * 2.5 + leaf.birth) * 0.06 * abs(wind + 0.3)
            var local = context
            local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
            local.rotate(by: .radians(Double(angle + leaf.angle + flutter)))
            local.scaleBy(x: CGFloat(blueprint.profile.leafLength), y: CGFloat(blueprint.profile.leafWidth))
            let size = CGFloat(leaf.size * opening)
            let outline = Path { path in
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: size * 1.40, y: 0), control1: CGPoint(x: size * 0.38, y: -size * 0.50),
                              control2: CGPoint(x: size * 1.04, y: -size * 0.35))
                path.addCurve(to: .zero, control1: CGPoint(x: size * 1.04, y: size * 0.35),
                              control2: CGPoint(x: size * 0.38, y: size * 0.50))
                path.closeSubpath()
            }
            local.opacity *= Double(alpha)
            let shade = ramp[leaf.cotyledon ? 3 : max(0, rampIdx - 3)].swiftUIColor
            local.fill(outline, with: .linearGradient(Gradient(colors: [shade, leafColor]),
                        startPoint: .zero, endPoint: CGPoint(x: size * 1.3, y: -size * 0.15)))
            let vein = Path { $0.addLines([CGPoint(x: size * 0.16, y: 0), CGPoint(x: size * 1.04, y: 0)]) }
            local.stroke(vein, with: .color(veinColor), lineWidth: max(0.75, size * 0.055))
        }
    }

    // MARK: - Painterly 6-Stage Christmas Star-Wish Pine Tree

    private static func drawChristmasPineTree(
        in rawCtx: GraphicsContext,
        stage: Int,
        timeSec: Double,
        wind: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        let ctx = rawCtx
        let sway = CGFloat(wind * 4.0)
        let ramp = ForestPainterlyPalette.foliageRamp(speciesId: "christmas", timeOfDay: timeOfDay)
        let bark = ForestPainterlyPalette.barkRibbons(timeOfDay: timeOfDay)
        let trunk = Path { p in
            p.move(to: CGPoint(x: -16, y: 1))
            p.addQuadCurve(to: CGPoint(x: -9, y: -67), control: CGPoint(x: -10, y: -18))
            p.addLine(to: CGPoint(x: 9, y: -67))
            p.addQuadCurve(to: CGPoint(x: 16, y: 1), control: CGPoint(x: 10, y: -16))
            p.addQuadCurve(to: CGPoint(x: -16, y: 1), control: CGPoint(x: 0, y: 6))
        }
        ctx.fill(trunk, with: .linearGradient(
            Gradient(colors: [bark[4].swiftUIColor, bark[2].swiftUIColor, bark[0].swiftUIColor]),
            startPoint: CGPoint(x: -13, y: -26), endPoint: CGPoint(x: 12, y: -22)
        ))

        let tiers = min(5, max(2, stage))
        let snow = timeOfDay == .night ? hexColor(0xC8DBEE) : hexColor(0xFFFEF6)
        let snowShade = timeOfDay == .night ? hexColor(0x7594B3) : hexColor(0xBADADB)
        let lamps = [hexColor(0xFFD579), hexColor(0xFF8C78), hexColor(0xFFF4C6)]
        var tip = CGPoint.zero
        for index in 0..<tiers {
            let f = CGFloat(index) / CGFloat(tiers)
            let base = -43 - f * 171
            let height = 100 * (1 - f * 0.22)
            let w = 116 * (1 - f * 0.62)
            let x = sway * (0.25 + f * 0.75)
            tip = CGPoint(x: x, y: base - height)

            // The branches curl up at the ends. Each tier casts a cool shadow on the one below.
            func edge(_ u: CGFloat) -> CGPoint {
                CGPoint(x: x + w * u, y: base + 10 - 14 * u * u + 2 * sin(8 * u + f * 10))
            }
            let count = max(5, Int(w / 10))
            var tier = Path()
            tier.move(to: tip)
            tier.addQuadCurve(to: edge(-1), control: CGPoint(x: x - 0.42 * w, y: base - 0.31 * height))
            for i in 0..<count {
                let u = -1 + 2 * CGFloat(i + 1) / CGFloat(count)
                let middle = edge(u - 1 / CGFloat(count))
                tier.addQuadCurve(to: edge(u), control: CGPoint(x: middle.x, y: middle.y - 9))
            }
            tier.addQuadCurve(to: tip, control: CGPoint(x: x + 0.46 * w, y: base - 0.35 * height))
            tier.closeSubpath()
            var shade = ctx
            shade.translateBy(x: 2, y: 5)
            shade.fill(tier, with: .color(ramp[0].swiftUIColor.opacity(0.35)))
            ctx.fill(tier, with: .linearGradient(
                Gradient(colors: [ramp[9].swiftUIColor, ramp[5].swiftUIColor, ramp[1].swiftUIColor]),
                startPoint: CGPoint(x: x - w * 0.64, y: tip.y + 15),
                endPoint: CGPoint(x: x + w * 0.49, y: base + 8)
            ))

            // Group the needles in small fans, with a broken snow ledge above them.
            for i in 0...count {
                let u = -1 + 2 * CGFloat(i) / CGFloat(count)
                let end = edge(u)
                let fork = CGPoint(x: end.x - u * 18, y: end.y - 24 - 4 * cos(u * 9))
                var sprig = Path()
                sprig.move(to: fork)
                sprig.addQuadCurve(to: end, control: CGPoint(x: end.x - 6, y: end.y - 8))
                sprig.addQuadCurve(to: fork, control: CGPoint(x: end.x + 9, y: end.y - 9))
                let tone = (u < -0.2 ? 7 : u < 0.35 ? 5 : 3) + (i % 2)
                ctx.fill(sprig, with: .color(ramp[tone].swiftUIColor))
                var needles = Path()
                for k in [-1, 1] {
                    needles.move(to: fork)
                    needles.addLine(to: CGPoint(x: end.x + CGFloat(k) * 5, y: end.y - 3))
                }
                ctx.stroke(needles, with: .color(ramp[tone + 1].swiftUIColor.opacity(0.8)),
                           style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                guard stage >= 2, (i + index) % 4 != 2 else { continue }
                let capX = end.x - u * 10
                let capY = end.y - 12
                let cap = Path { p in
                    p.move(to: CGPoint(x: capX - 11, y: capY))
                    p.addCurve(to: CGPoint(x: capX + 10, y: capY - 1),
                               control1: CGPoint(x: capX - 7, y: capY - 8),
                               control2: CGPoint(x: capX + 6, y: capY - 7))
                    p.addQuadCurve(to: CGPoint(x: capX - 11, y: capY), control: CGPoint(x: capX + 5, y: capY + 5))
                }
                ctx.fill(cap, with: .linearGradient(
                    Gradient(colors: [snow, snowShade]), startPoint: CGPoint(x: capX, y: capY - 4),
                    endPoint: CGPoint(x: capX + 1, y: capY + 3)
                ))
            }

            if stage >= 3 {
                let count = max(2, 5 - index)
                for i in 0..<count {
                    let u = 1.4 * (CGFloat(i) + 0.5) / CGFloat(count) - 0.7
                    let pt = CGPoint(x: x + u * w, y: base + 2 - u * u * 12)
                    let pulse = 0.5 + 0.5 * sin(timeSec * 2.7 + Double(index * 3 + i) * 1.3)
                    let col = lamps[(i + index) % lamps.count]
                    oval(ctx, at: pt, rx: 3.1, ry: 3.7, color: col.opacity(0.78 + pulse * 0.22))
                    oval(ctx, at: CGPoint(x: pt.x - 0.8, y: pt.y - 0.9), rx: 1.5, ry: 1.5, color: .white.opacity(0.52 + pulse * 0.44))
                }
            }
        }

        if stage >= 4 {
            let pulse = 0.7 + 0.3 * sin(timeSec * 3.0)
            let star = CGPoint(x: tip.x, y: tip.y - 4)
            let light = hexColor(0xFFDA6F).opacity(0.43 * pulse)
            let radius: CGFloat = timeOfDay == .night ? 36 : 28
            ctx.fill(Path(ellipseIn: CGRect(x: star.x - radius, y: star.y - radius, width: radius * 2, height: radius * 2)),
                     with: .radialGradient(Gradient(colors: [light, .clear]), center: star, startRadius: 3, endRadius: radius))
            drawFruitGlyph(in: ctx, x: star.x, y: star.y, r: 14, shape: .star, color: hexColor(0xF59E0B),
                           highlight: hexColor(0xFEF08A), glow: pulse)
        }
    }

    private static func drawCaterpillarPest(in ctx: GraphicsContext, count: Int, potted: Bool, timeSec: Double) {
        let baseX: CGFloat = 54
        let baseY: CGFloat = potted ? -168 : -112
        let wiggle = CGFloat(sin(timeSec * 5.2) * 3.5)
        let segColor = Color(red: 0.48, green: 0.78, blue: 0.24)
        let segDark = Color(red: 0.28, green: 0.54, blue: 0.14)
        for i in 0..<4 {
            let sx = baseX - CGFloat(i) * 9.5
            let sy = baseY + CGFloat(sin(timeSec * 5.2 + Double(i) * 0.9)) * 2.5
            let r: CGFloat = i == 0 ? 7.5 : 6.0
            let seg = Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2))
            ctx.fill(seg, with: .color(i == 0 ? Color(red: 0.62, green: 0.86, blue: 0.30) : segColor))
            ctx.stroke(seg, with: .color(segDark), lineWidth: 1.2)
        }
        oval(ctx, at: CGPoint(x: baseX + 2.5, y: baseY - 2), rx: 1.6, ry: 1.6, color: .black)
        let pill = Path(roundedRect: CGRect(x: baseX - 36, y: baseY - 30 + wiggle * 0.3, width: 72, height: 22), cornerRadius: 11)
        ctx.fill(pill, with: .color(Color(red: 1.0, green: 0.97, blue: 0.96).opacity(0.94)))
        ctx.stroke(pill, with: .color(Color(red: 0.76, green: 0.26, blue: 0.23).opacity(0.45)), lineWidth: 1)
        ctx.draw(Text("错字虫 ×\(count)").font(.system(size: 13.5, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.76, green: 0.26, blue: 0.23)), at: CGPoint(x: baseX, y: baseY - 19 + wiggle * 0.3))
    }

    private static func drawChristmasFruitTreeDecorations(
        in ctx: GraphicsContext,
        blueprint: Blueprint,
        live: [LiveBranch?],
        energy: Float,
        stage: Int,
        timeSec: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        let isWarmGlow = (timeOfDay == .night || timeOfDay == .sunset)

        // 1. Soft painterly snow frosting highlights resting lightly on upper crown clusters
        let upperClusters = blueprint.clusters.filter { $0.layer == 2 }
        if !upperClusters.isEmpty {
            let strideStep = max(1, upperClusters.count / 5)
            for idx in Swift.stride(from: 0, to: upperClusters.count, by: strideStep).prefix(5) {
                let cluster = upperClusters[idx]
                guard let branch = live[cluster.branch] else { continue }
                let opening = smooth(cluster.birth, cluster.birth + 24, energy)
                guard opening > 0.25 else { continue }
                let pt = branch.curve.at(cluster.t).point + cluster.offset
                let rx = CGFloat(cluster.size * opening) * 0.42
                let ry = CGFloat(cluster.size * opening) * 0.16
                var frost = Path()
                frost.move(to: CGPoint(x: CGFloat(pt.x) - rx * 0.85, y: CGFloat(pt.y) - ry * 1.4))
                frost.addQuadCurve(
                    to: CGPoint(x: CGFloat(pt.x) + rx * 0.85, y: CGFloat(pt.y) - ry * 1.2),
                    control: CGPoint(x: CGFloat(pt.x), y: CGFloat(pt.y) - ry * 2.6)
                )
                ctx.stroke(
                    frost,
                    with: .color(Color(red: 0.97, green: 0.985, blue: 1.0).opacity(isWarmGlow ? 0.42 : 0.64)),
                    style: StrokeStyle(lineWidth: max(2.2, ry * 0.55), lineCap: .round)
                )
            }
        }

        // 2. Warm fairy-light bulbs nestled along outer branches
        let bulbPalette: [Color] = [
            Color(red: 1.00, green: 0.88, blue: 0.44), // warm gold
            Color(red: 0.94, green: 0.36, blue: 0.34), // festive ruby
            Color(red: 1.00, green: 0.72, blue: 0.34), // cozy amber
            Color(red: 1.00, green: 0.94, blue: 0.66), // champagne glow
        ]
        let candidateBranches = live.compactMap { $0 }.filter { $0.depth >= 1 }
        let bulbsTarget = min(7, max(3, candidateBranches.count))
        if bulbsTarget > 0 {
            let step = max(1, candidateBranches.count / bulbsTarget)
            var drawn = 0
            for idx in Swift.stride(from: 0, to: candidateBranches.count, by: step) {
                guard drawn < bulbsTarget else { break }
                let br = candidateBranches[idx]
                let tVal: Float = drawn % 2 == 0 ? 0.68 : 0.84
                let pt = br.curve.at(tVal).point
                let col = bulbPalette[drawn % bulbPalette.count]
                let twinkle = 0.5 + 0.5 * sin(timeSec * 2.5 + Double(drawn) * 1.35)
                let bx = CGFloat(pt.x)
                let by = CGFloat(pt.y) + 3.0

                // Soft breathing aura
                let haloR: CGFloat = isWarmGlow ? (12.5 + CGFloat(twinkle) * 5.0) : (8.5 + CGFloat(twinkle) * 3.0)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bx - haloR, y: by - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [col.opacity(isWarmGlow ? (0.48 + twinkle * 0.24) : (0.28 + twinkle * 0.16)), .clear]),
                        center: CGPoint(x: bx, y: by),
                        startRadius: 1,
                        endRadius: haloR
                    )
                )
                // Tiny warm cap & glowing glass bulb
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bx - 3.6, y: by - 3.6, width: 7.2, height: 7.2)),
                    with: .color(col.opacity(0.88 + twinkle * 0.12))
                )
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bx - 1.5, y: by - 1.8, width: 2.6, height: 2.6)),
                    with: .color(Color.white.opacity(0.82))
                )
                drawn += 1
            }
        }

        // 3. Delicate golden star ornament perched softly near crown apex (Lv.4+)
        if stage >= 4, let topBranch = live.compactMap({ $0 }).min(by: { $0.curve.end.y < $1.curve.end.y }) {
            let tip = topBranch.curve.end
            let sx = CGFloat(tip.x)
            let sy = CGFloat(tip.y) - 18
            let pulse = 0.5 + 0.5 * sin(timeSec * 2.8)
            let glowR: CGFloat = isWarmGlow ? 20 : 14
            ctx.fill(
                Path(ellipseIn: CGRect(x: sx - glowR, y: sy - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.44).opacity(isWarmGlow ? (0.52 + pulse * 0.22) : (0.30 + pulse * 0.14)), .clear]),
                    center: CGPoint(x: sx, y: sy),
                    startRadius: 2,
                    endRadius: glowR
                )
            )
            var star = Path()
            let outerR: CGFloat = 9.5
            let innerR: CGFloat = 4.2
            for i in 0..<10 {
                let ang = -Double.pi / 2 + Double(i) * Double.pi / 5
                let rad = (i % 2 == 0) ? outerR : innerR
                let px = sx + CGFloat(cos(ang)) * rad
                let py = sy + CGFloat(sin(ang)) * rad
                if i == 0 { star.move(to: CGPoint(x: px, y: py)) } else { star.addLine(to: CGPoint(x: px, y: py)) }
            }
            star.closeSubpath()
            ctx.fill(star, with: .color(Color(red: 0.99, green: 0.85, blue: 0.30)))
            ctx.stroke(star, with: .color(Color(red: 0.78, green: 0.54, blue: 0.12).opacity(0.75)), lineWidth: 1.0)
        }
    }

    private static func drawKumquatTreeOrnaments(
        in ctx: GraphicsContext,
        live: [LiveBranch?],
        stage: Int,
        timeSec: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        // Keep the ribbons distinct from collectible kumquats, even at small sizes.
        let red = hexColor(timeOfDay == .night ? 0xCF4142 : 0xE44332)
        let branches = live.compactMap { $0 }.filter { $0.depth == 1 && $0.growth > 0.5 }
        for side: Float in [-1, 1] {
            guard stage >= 4 || side < 0,
                  let branch = branches.first(where: { $0.curve.end.x * side > 12 }) else { continue }
            let pt = branch.curve.at(side < 0 ? 0.76 : 0.93).point
            var knot = ctx
            knot.translateBy(x: CGFloat(pt.x), y: CGFloat(pt.y))
            knot.rotate(by: .radians(0.13 * sin(timeSec * 1.7 + Double(branch.phase))))
            for dir: CGFloat in [-1, 1] {
                let length: CGFloat = dir < 0 ? 16 : 21
                let silk = Path { p in
                    p.move(to: CGPoint(x: 0, y: 0))
                    p.addQuadCurve(to: CGPoint(x: 6 * dir, y: length),
                                   control: CGPoint(x: 1 * dir, y: length * 0.66))
                    p.addLine(to: CGPoint(x: 10 * dir, y: length - 2))
                    p.addQuadCurve(to: CGPoint(x: 2 * dir, y: 0),
                                   control: CGPoint(x: 5 * dir, y: length * 0.5))
                }
                knot.fill(silk, with: .color(dir < 0 ? hexColor(0xAC2A29) : red))
                let loop = Path { p in
                    p.move(to: .zero)
                    p.addCurve(to: CGPoint(x: 0, y: 2), control1: CGPoint(x: dir * 13, y: -12),
                               control2: CGPoint(x: dir * 12, y: 6))
                }
                knot.stroke(loop, with: .color(red), lineWidth: 3.2)
            }
            knot.fill(Path(roundedRect: CGRect(x: -2, y: -2, width: 4, height: 6), cornerRadius: 1),
                      with: .color(hexColor(0xFFCD62)))
        }
    }

    private static func drawNewYearFruitTreeDecorations(
        in ctx: GraphicsContext,
        live: [LiveBranch?],
        stage: Int,
        timeSec: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        let isWarmGlow = (timeOfDay == .night || timeOfDay == .sunset)
        let bulbPalette: [Color] = [
            Color(red: 1.00, green: 0.90, blue: 0.46), // champagne gold
            Color(red: 0.62, green: 0.82, blue: 1.00), // starlight blue
            Color(red: 1.00, green: 0.96, blue: 0.74), // ivory gold
            Color(red: 0.98, green: 0.68, blue: 0.34), // warm amber
        ]
        let candidateBranches = live.compactMap { $0 }.filter { $0.depth >= 1 }
        let bulbsTarget = min(7, max(3, candidateBranches.count))
        if bulbsTarget > 0 {
            let step = max(1, candidateBranches.count / bulbsTarget)
            var drawn = 0
            for idx in Swift.stride(from: 0, to: candidateBranches.count, by: step) {
                guard drawn < bulbsTarget else { break }
                let br = candidateBranches[idx]
                let pt = br.curve.at(drawn.isMultiple(of: 2) ? 0.70 : 0.85).point
                let col = bulbPalette[drawn % bulbPalette.count]
                let twinkle = 0.5 + 0.5 * sin(timeSec * 3.0 + Double(drawn) * 1.4)
                let bx = CGFloat(pt.x)
                let by = CGFloat(pt.y) + 4.0
                let haloR: CGFloat = isWarmGlow ? (12.0 + CGFloat(twinkle) * 4.5) : (8.0 + CGFloat(twinkle) * 2.5)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: bx - haloR, y: by - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(Gradient(colors: [col.opacity(isWarmGlow ? (0.50 + twinkle * 0.24) : (0.28 + twinkle * 0.14)), .clear]), center: CGPoint(x: bx, y: by), startRadius: 1, endRadius: haloR)
                )
                // Tiny hanging golden star ornament
                var star = Path()
                for i in 0..<10 {
                    let ang = -Double.pi / 2 + Double(i) * Double.pi / 5
                    let rad: CGFloat = (i % 2 == 0) ? 4.8 : 2.1
                    let px = bx + CGFloat(cos(ang)) * rad
                    let py = by + CGFloat(sin(ang)) * rad
                    if i == 0 { star.move(to: CGPoint(x: px, y: py)) } else { star.addLine(to: CGPoint(x: px, y: py)) }
                }
                star.closeSubpath()
                ctx.fill(star, with: .color(col))
                drawn += 1
            }
        }
        if stage >= 4, let topBranch = live.compactMap({ $0 }).min(by: { $0.curve.end.y < $1.curve.end.y }) {
            let tip = topBranch.curve.end
            let sx = CGFloat(tip.x)
            let sy = CGFloat(tip.y) - 18
            let pulse = 0.5 + 0.5 * sin(timeSec * 3.2)
            let glowR: CGFloat = isWarmGlow ? 22 : 15
            ctx.fill(
                Path(ellipseIn: CGRect(x: sx - glowR, y: sy - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.52).opacity(isWarmGlow ? (0.55 + pulse * 0.24) : (0.32 + pulse * 0.16)), .clear]), center: CGPoint(x: sx, y: sy), startRadius: 2, endRadius: glowR)
            )
            drawFruitGlyph(in: ctx, x: sx, y: sy, r: 8.5, shape: .star, color: hexColor(0xF5B82E), highlight: hexColor(0xFFF3A8), glow: pulse)
        }
    }

    private static func drawSpringFestivalFruitTreeDecorations(
        in ctx: GraphicsContext,
        live: [LiveBranch?],
        stage: Int,
        timeSec: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        let isWarmGlow = (timeOfDay == .night || timeOfDay == .sunset)
        let candidateBranches = live.compactMap { $0 }.filter { $0.depth >= 1 }
        let itemsTarget = min(6, max(3, candidateBranches.count))
        guard itemsTarget > 0 else { return }
        let step = max(1, candidateBranches.count / itemsTarget)
        var drawn = 0
        for idx in Swift.stride(from: 0, to: candidateBranches.count, by: step) {
            guard drawn < itemsTarget else { break }
            let br = candidateBranches[idx]
            let pt = br.curve.at(drawn.isMultiple(of: 2) ? 0.68 : 0.84).point
            let lx = CGFloat(pt.x)
            let ly = CGFloat(pt.y) + 8.0
            let sway = CGFloat(sin(timeSec * 2.4 + Double(drawn) * 1.1) * 1.8)
            if drawn % 2 == 0 {
                // Miniature glowing crimson lantern dangling from branch
                let pulse = 0.65 + 0.35 * sin(timeSec * 2.6 + Double(drawn))
                let haloR: CGFloat = isWarmGlow ? 14 : 8.5
                ctx.fill(
                    Path(ellipseIn: CGRect(x: lx + sway - haloR, y: ly - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.62, blue: 0.24).opacity((isWarmGlow ? 0.52 : 0.24) * pulse), .clear]), center: CGPoint(x: lx + sway, y: ly), startRadius: 1, endRadius: haloR)
                )
                let globe = Path(ellipseIn: CGRect(x: lx + sway - 5.2, y: ly - 4.4, width: 10.4, height: 8.8))
                ctx.fill(globe, with: .color(Color(red: 0.88, green: 0.16, blue: 0.18)))
                ctx.stroke(globe, with: .color(Color(red: 0.98, green: 0.82, blue: 0.32).opacity(0.75)), lineWidth: 0.9)
                ctx.fill(Path(roundedRect: CGRect(x: lx + sway - 2.8, y: ly - 5.4, width: 5.6, height: 1.8), cornerRadius: 0.8), with: .color(Color(red: 0.98, green: 0.82, blue: 0.30)))
                ctx.fill(Path(roundedRect: CGRect(x: lx + sway - 2.6, y: ly + 4.0, width: 5.2, height: 1.6), cornerRadius: 0.8), with: .color(Color(red: 0.98, green: 0.82, blue: 0.30)))
                var tassel = Path()
                tassel.move(to: CGPoint(x: lx + sway, y: ly + 5.6))
                tassel.addLine(to: CGPoint(x: lx + sway * 1.4, y: ly + 11.2))
                ctx.stroke(tassel, with: .color(Color(red: 0.98, green: 0.80, blue: 0.28)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            } else {
                // Auspicious red wish ribbon fluttering in the breeze
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: lx, y: ly - 5))
                ribbon.addQuadCurve(to: CGPoint(x: lx + sway * 1.6, y: ly + 11), control: CGPoint(x: lx + sway * 0.6, y: ly + 3))
                ctx.stroke(ribbon, with: .color(Color(red: 0.90, green: 0.18, blue: 0.22)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: lx - 1.8, y: ly - 6.8, width: 3.6, height: 3.6)), with: .color(Color(red: 0.98, green: 0.84, blue: 0.32)))
            }
            drawn += 1
        }
        if stage >= 4, let topBranch = live.compactMap({ $0 }).min(by: { $0.curve.end.y < $1.curve.end.y }) {
            let tip = topBranch.curve.end
            let sx = CGFloat(tip.x)
            let sy = CGFloat(tip.y) - 16
            var diamond = Path()
            diamond.move(to: CGPoint(x: sx, y: sy - 8.5))
            diamond.addLine(to: CGPoint(x: sx + 8.5, y: sy))
            diamond.addLine(to: CGPoint(x: sx, y: sy + 8.5))
            diamond.addLine(to: CGPoint(x: sx - 8.5, y: sy))
            diamond.closeSubpath()
            ctx.fill(diamond, with: .color(Color(red: 0.86, green: 0.15, blue: 0.18)))
            ctx.stroke(diamond, with: .color(Color(red: 0.98, green: 0.84, blue: 0.34)), lineWidth: 1.3)
        }
    }

    private static func drawSmilingPot(_ ctx: GraphicsContext, timeOfDay: ForestTimeOfDay, activeFestival: XiaoyaActiveFestival = .none) {
        let christmasSeason = (activeFestival == .christmas)
        var potCtx = ctx
        potCtx.translateBy(x: 0, y: -68)

        let bodyA: ForestRGBA
        let bodyB: ForestRGBA
        let rimA: ForestRGBA
        let rimB: ForestRGBA
        switch timeOfDay {
        case .night:
            bodyA = ForestRGBA(hex: 0xB8B8C2)
            bodyB = ForestRGBA(hex: 0x7A7E8C)
            rimA = ForestRGBA(hex: 0xC6C8D2)
            rimB = ForestRGBA(hex: 0x898E9D)
        case .sunset:
            bodyA = ForestRGBA(hex: 0xFDE8CE)
            bodyB = ForestRGBA(hex: 0xD49F72)
            rimA = ForestRGBA(hex: 0xFFF2DF)
            rimB = ForestRGBA(hex: 0xE0AE82)
        default:
            bodyA = ForestRGBA(hex: 0xFDF3E2)
            bodyB = ForestRGBA(hex: 0xDCB88E)
            rimA = ForestRGBA(hex: 0xFFF9EC)
            rimB = ForestRGBA(hex: 0xE7C69D)
        }

        let night = timeOfDay == .night
        let shade = hexColor(night ? 0x333951 : 0x945637)
        let glint = Color.white.opacity(night ? 0.32 : 0.72)
        let edge = shade.opacity(0.32)
        let foot = Path(roundedRect: CGRect(x: -60, y: 75, width: 120, height: 15), cornerRadius: 7)
        oval(potCtx, at: CGPoint(x: 3, y: 89), rx: 61, ry: 5, color: shade.opacity(0.22))
        potCtx.fill(foot, with: .linearGradient(
            Gradient(colors: [bodyB.swiftUIColor, bodyA.swiftUIColor, bodyB.swiftUIColor, shade]),
            startPoint: CGPoint(x: -60, y: 76), endPoint: CGPoint(x: 60, y: 92)
        ))
        potCtx.stroke(foot, with: .color(edge), lineWidth: 1.5)

        // The glaze has a broad reflection on the left and a narrow one along the shaded edge.
        var pot = Path()
        pot.move(to: CGPoint(x: -90, y: 1))
        pot.addCurve(to: CGPoint(x: -53, y: 81), control1: CGPoint(x: -89, y: 51), control2: CGPoint(x: -79, y: 77))
        pot.addQuadCurve(to: CGPoint(x: 53, y: 81), control: CGPoint(x: 0, y: 88))
        pot.addCurve(to: CGPoint(x: 90, y: 1), control1: CGPoint(x: 79, y: 77), control2: CGPoint(x: 89, y: 51))
        pot.closeSubpath()
        potCtx.fill(pot, with: .linearGradient(
            Gradient(colors: [
                bodyB.swiftUIColor, rimA.swiftUIColor, bodyA.swiftUIColor, bodyA.swiftUIColor,
                rimB.swiftUIColor, bodyB.swiftUIColor, rimB.swiftUIColor,
            ]),
            startPoint: CGPoint(x: -90, y: 22), endPoint: CGPoint(x: 88, y: 39)
        ))
        potCtx.fill(pot, with: .linearGradient(
            Gradient(stops: [
                .init(color: shade.opacity(0.41), location: 0),
                .init(color: shade.opacity(0.06), location: 0.22),
                .init(color: .clear, location: 0.50),
                .init(color: shade.opacity(0.24), location: 1),
            ]),
            startPoint: CGPoint(x: 0, y: 10), endPoint: CGPoint(x: 0, y: 85)
        ))
        potCtx.stroke(pot, with: .color(edge), lineWidth: 1.4)
        let sheen = Path { p in
            p.move(to: CGPoint(x: -72, y: 25))
            p.addQuadCurve(to: CGPoint(x: -62, y: 62), control: CGPoint(x: -71, y: 51))
            p.addQuadCurve(to: CGPoint(x: -65, y: 25), control: CGPoint(x: -64, y: 46))
        }
        potCtx.fill(sheen, with: .color(glint))
        oval(potCtx, at: CGPoint(x: -58, y: 65), rx: 2.9, ry: 2.2, color: glint)

        // Curved rolled rim with a recessed bed of soil at trunk height.
        let rim = Path(roundedRect: CGRect(x: -98, y: -13, width: 196, height: 29), cornerRadius: 14)
        potCtx.fill(rim, with: .linearGradient(
            Gradient(colors: [rimB.swiftUIColor, rimA.swiftUIColor, bodyA.swiftUIColor, rimB.swiftUIColor, bodyB.swiftUIColor]),
            startPoint: CGPoint(x: -98, y: -8), endPoint: CGPoint(x: 98, y: 9)
        ))
        potCtx.stroke(rim, with: .color(edge), lineWidth: 1.4)
        oval(potCtx, at: CGPoint(x: 0, y: -10), rx: 95, ry: 16.5, color: rimA.swiftUIColor)
        let bed = Path(ellipseIn: CGRect(x: -81, y: -23, width: 162, height: 24))
        potCtx.fill(bed, with: .linearGradient(
            Gradient(colors: [hexColor(0x492E24), hexColor(night ? 0x665056 : 0x956044), hexColor(0x543627)]),
            startPoint: CGPoint(x: 0, y: -23), endPoint: CGPoint(x: 1, y: 0)
        ))
        potCtx.stroke(bed, with: .color(shade.opacity(0.6)), lineWidth: 2)
        oval(potCtx, at: CGPoint(x: 9, y: -9), rx: 36, ry: 6, color: hexColor(0x311C16).opacity(0.42))
        for (px, py, radius) in [(-62.0, -9.0, 4.0), (-44, -14, 6), (-32, -7, 3), (55, -9, 5)] {
            oval(potCtx, at: CGPoint(x: px, y: py), rx: radius, ry: 2.1, color: hexColor(0xF3B876).opacity(night ? 0.21 : 0.44))
        }
        var lip = Path()
        lip.move(to: CGPoint(x: -90, y: -8))
        lip.addQuadCurve(to: CGPoint(x: -37, y: 4), control: CGPoint(x: -83, y: 1))
        potCtx.stroke(lip, with: .color(glint), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))

        let face = hexColor(night ? 0x352F3B : 0x503126)
        for side: CGFloat in [-1, 1] {
            oval(potCtx, at: CGPoint(x: side * 25, y: 43), rx: 4.9, ry: 5.7, color: face)
            oval(potCtx, at: CGPoint(x: side * 25 - 1.2, y: 41.4), rx: 1.65, ry: 1.65, color: .white.opacity(0.89))
            let blush = Path(ellipseIn: CGRect(x: side * 41 - 11, y: 45, width: 22, height: 13))
            potCtx.fill(blush, with: .radialGradient(
                Gradient(colors: [hexColor(0xF4836B).opacity(night ? 0.41 : 0.67), .clear]),
                center: CGPoint(x: side * 41, y: 51.5), startRadius: 1, endRadius: 12
            ))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -10, y: 49))
        smile.addCurve(to: CGPoint(x: 10, y: 49), control1: CGPoint(x: -6, y: 58), control2: CGPoint(x: 6, y: 58))
        potCtx.stroke(smile, with: .color(face), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))

        // Festival ribbons sit on the front of the rim, clear of the soil.
        potCtx.translateBy(x: 0, y: 7)

        if christmasSeason {
            // Cozy warm-crimson Christmas ribbon along the ceramic rim (keeps smiling face clear)
            let ribbonRed = timeOfDay == .night
                ? Color(red: 0.74, green: 0.18, blue: 0.22)
                : Color(red: 0.85, green: 0.21, blue: 0.24)
            let ribbonDark = Color(red: 0.58, green: 0.11, blue: 0.14)
            let band = Path(roundedRect: CGRect(x: -95, y: -4.5, width: 190, height: 10.5), cornerRadius: 5.2)
            potCtx.fill(band, with: .linearGradient(
                Gradient(colors: [Color(red: 0.92, green: 0.28, blue: 0.30), ribbonRed, ribbonDark]),
                startPoint: CGPoint(x: -95, y: -4.5),
                endPoint: CGPoint(x: 95, y: 6)
            ))
            // Fine golden trim stitch on ribbon
            var trim = Path()
            trim.move(to: CGPoint(x: -90, y: 0.8))
            trim.addLine(to: CGPoint(x: 90, y: 0.8))
            potCtx.stroke(trim, with: .color(Color(red: 0.99, green: 0.86, blue: 0.44).opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))

            // Hand-painted 2-loop festive bow at right-front rim
            let bx: CGFloat = 52
            let by: CGFloat = 1.5
            var tailL = Path()
            tailL.move(to: CGPoint(x: bx - 2, y: by + 3))
            tailL.addQuadCurve(to: CGPoint(x: bx - 15, y: by + 24), control: CGPoint(x: bx - 10, y: by + 13))
            var tailR = Path()
            tailR.move(to: CGPoint(x: bx + 2, y: by + 3))
            tailR.addQuadCurve(to: CGPoint(x: bx + 13, y: by + 23), control: CGPoint(x: bx + 10, y: by + 13))
            potCtx.stroke(tailL, with: .color(ribbonRed), style: StrokeStyle(lineWidth: 6.0, lineCap: .round))
            potCtx.stroke(tailR, with: .color(ribbonRed), style: StrokeStyle(lineWidth: 6.0, lineCap: .round))

            var loopL = Path()
            loopL.move(to: CGPoint(x: bx, y: by))
            loopL.addCurve(to: CGPoint(x: bx, y: by + 2), control1: CGPoint(x: bx - 22, y: by - 14), control2: CGPoint(x: bx - 21, y: by + 14))
            var loopR = Path()
            loopR.move(to: CGPoint(x: bx, y: by))
            loopR.addCurve(to: CGPoint(x: bx, y: by + 2), control1: CGPoint(x: bx + 22, y: by - 14), control2: CGPoint(x: bx + 21, y: by + 14))
            potCtx.fill(loopL, with: .color(ribbonRed))
            potCtx.fill(loopR, with: .color(ribbonRed))
            potCtx.stroke(loopL, with: .color(ribbonDark.opacity(0.55)), lineWidth: 1.1)
            potCtx.stroke(loopR, with: .color(ribbonDark.opacity(0.55)), lineWidth: 1.1)

            // Center knot + tiny golden jingle bell
            let knot = Path(ellipseIn: CGRect(x: bx - 5.2, y: by - 4.2, width: 10.4, height: 9.2))
            potCtx.fill(knot, with: .color(ribbonDark))
            let bell = Path(ellipseIn: CGRect(x: bx - 3.0, y: by + 4.2, width: 6.0, height: 6.0))
            potCtx.fill(bell, with: .color(Color(red: 0.99, green: 0.84, blue: 0.30)))
            potCtx.stroke(bell, with: .color(Color(red: 0.72, green: 0.50, blue: 0.10).opacity(0.75)), lineWidth: 0.9)

            // Soft snow frost kisses along pot rim shoulders
            for (sx, sw) in [(-80.0, 26.0), (14.0, 22.0)] {
                let frost = Path(roundedRect: CGRect(x: sx, y: -15.5, width: sw, height: 5.5), cornerRadius: 2.8)
                potCtx.fill(frost, with: .color(Color(red: 0.98, green: 0.99, blue: 1.0).opacity(timeOfDay == .night ? 0.55 : 0.82)))
            }
        } else if activeFestival == .newYear {
            // Champagne-gold & midnight-blue satin ribbon + golden star clasp on the pot rim
            let navy = Color(red: 0.16, green: 0.28, blue: 0.54)
            let gold = Color(red: 0.98, green: 0.82, blue: 0.30)
            let band = Path(roundedRect: CGRect(x: -95, y: -4.5, width: 190, height: 10.0), cornerRadius: 5.0)
            potCtx.fill(band, with: .linearGradient(Gradient(colors: [Color(red: 0.24, green: 0.40, blue: 0.72), navy]), startPoint: CGPoint(x: -95, y: -4.5), endPoint: CGPoint(x: 95, y: 5.5)))
            var stitch = Path()
            stitch.move(to: CGPoint(x: -88, y: 0.5))
            stitch.addLine(to: CGPoint(x: 88, y: 0.5))
            potCtx.stroke(stitch, with: .color(gold.opacity(0.82)), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
            drawFruitGlyph(in: potCtx, x: 52, y: 1.0, r: 9.0, shape: .star, color: gold, highlight: Color(red: 1.0, green: 0.95, blue: 0.66), glow: 0.6)
        } else if activeFestival == .springFestival {
            // Festive crimson brocade sash + traditional Chinese knot & golden tassels
            let cRed = timeOfDay == .night ? Color(red: 0.74, green: 0.15, blue: 0.18) : Color(red: 0.86, green: 0.16, blue: 0.18)
            let cGold = Color(red: 0.98, green: 0.84, blue: 0.34)
            let band = Path(roundedRect: CGRect(x: -95, y: -4.5, width: 190, height: 10.5), cornerRadius: 5.2)
            potCtx.fill(band, with: .color(cRed))
            potCtx.stroke(band, with: .color(cGold.opacity(0.75)), lineWidth: 1.2)
            // Chinese knot diamond at right-front rim
            let kx: CGFloat = 54
            let ky: CGFloat = 10
            var knot = Path()
            knot.move(to: CGPoint(x: kx, y: ky - 11))
            knot.addLine(to: CGPoint(x: kx + 11, y: ky))
            knot.addLine(to: CGPoint(x: kx, y: ky + 11))
            knot.addLine(to: CGPoint(x: kx - 11, y: ky))
            knot.closeSubpath()
            potCtx.fill(knot, with: .color(cRed))
            potCtx.stroke(knot, with: .color(cGold), lineWidth: 1.6)
            // Hanging silk tassels
            var t1 = Path()
            t1.move(to: CGPoint(x: kx - 3, y: ky + 11))
            t1.addLine(to: CGPoint(x: kx - 5, y: ky + 30))
            var t2 = Path()
            t2.move(to: CGPoint(x: kx + 3, y: ky + 11))
            t2.addLine(to: CGPoint(x: kx + 5, y: ky + 30))
            potCtx.stroke(t1, with: .color(cRed), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            potCtx.stroke(t2, with: .color(cRed), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            potCtx.fill(Path(ellipseIn: CGRect(x: kx - 3.5, y: ky + 8.5, width: 7, height: 5)), with: .color(cGold))
        }
    }

    private static func drawFlower(
        _ context: GraphicsContext,
        _ point: V,
        radius: Float,
        angle: Float,
        petal: Color,
        opacity: Double
    ) {
        guard radius > 0.18, opacity > 0.025 else { return }
        var local = context
        local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
        local.scaleBy(x: CGFloat(radius), y: CGFloat(radius) * CGFloat(0.84 + 0.13 * cos(angle)))
        local.opacity *= opacity
        // Two soft lobes at each petal tip. One outline allows light to cross the entire flower.
        var blossom = Path()
        func pt(_ theta: CGFloat, _ length: CGFloat) -> CGPoint {
            CGPoint(x: cos(theta) * length, y: sin(theta) * length)
        }
        for i in 0..<5 {
            let a = CGFloat(angle) + CGFloat(i) * 2 * .pi / 5
            let length: CGFloat = i.isMultiple(of: 2) ? 1.14 : 1.03
            if i == 0 { blossom.move(to: pt(a - .pi / 5, 0.39)) }
            blossom.addCurve(to: pt(a, length), control1: pt(a - 0.70, 1.13), control2: pt(a - 0.22, length * 1.29))
            blossom.addCurve(to: pt(a + .pi / 5, 0.39), control1: pt(a + 0.21, length * 1.28), control2: pt(a + 0.7, 1.09))
        }
        blossom.closeSubpath()
        local.fill(blossom, with: .linearGradient(
            Gradient(colors: [.white, petal, petal, hexColor(0xF5BDAB)]),
            startPoint: CGPoint(x: -0.7, y: -0.98), endPoint: CGPoint(x: 0.44, y: 1.22)
        ))
        oval(local, at: .zero, rx: 0.33, ry: 0.32, color: hexColor(0xE78F36))
        oval(local, at: CGPoint(x: -0.06, y: -0.08), rx: 0.23, ry: 0.2, color: hexColor(0xFFE478))
    }

    static func drawFruitGlyph(
        in rawCtx: GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        r: CGFloat,
        species: ForestTreeSpecies,
        rotation: Double = 0,
        glow: Double = 0
    ) {
        drawFruitGlyph(in: rawCtx, x: x, y: y, r: r, shape: species.shape,
                       color: species.fruitColor, highlight: species.highlightColor,
                       rotation: rotation, glow: glow, isApple: species.id == "apple")
    }

    private static func drawFruitGlyph(
        in rawCtx: GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        r: CGFloat,
        shape: ForestFruitShape,
        color: Color,
        highlight: Color,
        rotation: Double = 0,
        glow: Double = 0,
        isApple: Bool = false
    ) {
        guard r > 0 else { return }
        var local = rawCtx
        local.translateBy(x: x, y: y)
        local.rotate(by: .radians(rotation))
        local.scaleBy(x: r, y: r)
        let shadow = hexColor(0x62272D)
        let white = Color.white.opacity(0.68 + 0.29 * glow)
        func p(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: px, y: py) }
        func dot(_ px: CGFloat, _ py: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ tint: Color) {
            oval(local, at: p(px, py), rx: rx, ry: ry, color: tint)
        }
        func twig(_ y: CGFloat, _ direction: CGFloat = 1) {
            let stem = Path { path in
                path.move(to: p(0, y + 0.11))
                path.addQuadCurve(to: p(-0.15 * direction, y - 0.47), control: p(0.03 * direction, y - 0.27))
            }
            local.stroke(stem, with: .color(hexColor(0x69422D)), style: StrokeStyle(lineWidth: 0.14, lineCap: .round))
            let leaf = Path { path in
                path.move(to: p(-0.03 * direction, y - 0.22))
                path.addQuadCurve(to: p(0.83 * direction, y - 0.5), control: p(0.21 * direction, y - 0.81))
                path.addQuadCurve(to: p(-0.03 * direction, y - 0.22), control: p(0.63 * direction, y - 0.03))
            }
            local.fill(leaf, with: .linearGradient(
                Gradient(colors: [hexColor(0xB5D660), hexColor(0x277140)]),
                startPoint: p(0.34 * direction, y - 0.6), endPoint: p(0.43 * direction, y - 0.16)
            ))
        }

        // Model each fruit with a broad lit shoulder, shaded base and a small moving reflection.
        func skin(_ outline: Path, center: CGPoint = .zero, scale: CGFloat = 1) {
            let light = CGPoint(x: center.x - 0.39 * scale, y: center.y - 0.46 * scale)
            local.fill(outline, with: .radialGradient(
                Gradient(colors: [highlight, color, color]), center: light, startRadius: 0, endRadius: 1.46 * scale
            ))
            local.fill(outline, with: .linearGradient(
                Gradient(stops: [
                    .init(color: .clear, location: 0.40),
                    .init(color: shadow.opacity(0.34), location: 0.87),
                    .init(color: highlight.opacity(0.26), location: 1),
                ]),
                startPoint: light, endPoint: p(center.x + 0.64 * scale, center.y + 0.81 * scale)
            ))
            local.stroke(outline, with: .color(shadow.opacity(0.42)), style: StrokeStyle(lineWidth: 0.075, lineJoin: .round))
        }
        func glint(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 1) {
            let ray = Path { path in
                path.move(to: p(x - 0.14 * size, y + 0.11 * size))
                path.addQuadCurve(to: p(x + 0.06 * size, y - 0.12 * size), control: p(x - 0.1 * size, y - 0.06 * size))
            }
            local.stroke(ray, with: .color(white), style: StrokeStyle(lineWidth: size * (0.17 + 0.06 * glow), lineCap: .round))
            if glow > 0 {
                dot(x + 0.29 * size, y - 0.18 * size, 0.069 * size, 0.069 * size, .white.opacity(glow))
            }
        }

        switch shape {
        case .twin:
            let stems = Path { path in
                path.move(to: p(-0.55, 0.15))
                path.addQuadCurve(to: p(0, -1.10), control: p(-0.25, -1.05))
                path.addQuadCurve(to: p(0.58, 0.28), control: p(0.32, -0.95))
            }
            local.stroke(stems, with: .color(hexColor(0x749640)), style: StrokeStyle(lineWidth: 0.14, lineCap: .round))
            twig(-0.94)
            for (x, y) in [(-0.54, 0.24), (0.51, 0.44)] {
                let berry = Path(ellipseIn: CGRect(x: x - 0.62, y: y - 0.61, width: 1.24, height: 1.22))
                skin(berry, center: p(x, y), scale: 0.62)
                glint(x - 0.22, y - 0.26, 0.7)
            }
        case .pear:
            twig(-0.93, -1)
            let pear = Path { path in
                path.move(to: p(0, -0.98))
                path.addCurve(to: p(0.94, 0.30), control1: p(0.50, -0.98), control2: p(0.37, -0.32))
                path.addCurve(to: p(0, 1.13), control1: p(1.04, 0.87), control2: p(0.53, 1.13))
                path.addCurve(to: p(-0.94, 0.30), control1: p(-0.52, 1.13), control2: p(-1.06, 0.89))
                path.addCurve(to: p(0, -0.98), control1: p(-0.44, -0.36), control2: p(-0.52, -0.98))
                path.closeSubpath()
            }
            skin(pear, center: p(0, 0.11))
            glint(-0.39, 0.01)
        case .peach:
            twig(-0.68)
            let peach = Path { path in
                path.move(to: p(0, 1.10))
                path.addCurve(to: p(0.40, -0.88), control1: p(1.26, 0.54), control2: p(1.21, -0.80))
                path.addQuadCurve(to: p(0, -0.70), control: p(0.18, -0.90))
                path.addQuadCurve(to: p(-0.40, -0.88), control: p(-0.18, -0.90))
                path.addCurve(to: p(0, 1.10), control1: p(-1.21, -0.80), control2: p(-1.26, 0.54))
            }
            skin(peach)
            let fold = Path { path in
                path.move(to: p(0, -0.71))
                path.addQuadCurve(to: p(0.16, 0.57), control: p(0.39, -0.25))
            }
            local.stroke(fold, with: .color(shadow.opacity(0.27)), style: StrokeStyle(lineWidth: 0.1, lineCap: .round))
            glint(-0.48, -0.38)
        case .star:
            let star = Path { path in
                for i in 0..<10 {
                    let a = CGFloat(i) * .pi / 5 - .pi / 2
                    let length: CGFloat = i.isMultiple(of: 2) ? 1.18 : 0.59
                    let vertex = p(cos(a) * length, sin(a) * length)
                    if i == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
                }
                path.closeSubpath()
            }
            skin(star)
            local.stroke(star, with: .color(highlight.opacity(0.85)), style: StrokeStyle(lineWidth: 0.09, lineJoin: .round))
            dot(-0.16, -0.21, 0.155, 0.14, white)
        case .round where isApple:
            let apple = Path { path in
                path.move(to: p(0, -0.68))
                path.addCurve(to: p(1.01, -0.21), control1: p(0.50, -1.13), control2: p(1.03, -0.74))
                path.addCurve(to: p(0, 0.88), control1: p(0.97, 0.61), control2: p(0.48, 1.25))
                path.addCurve(to: p(-1.01, -0.21), control1: p(-0.57, 1.24), control2: p(-1.0, 0.5))
                path.addCurve(to: p(0, -0.68), control1: p(-1.01, -0.77), control2: p(-0.49, -1.08))
            }
            skin(apple)
            twig(-0.70)
            glint(-0.51, -0.42)
        case .round:
            twig(-0.90, -1)
            skin(Path(ellipseIn: CGRect(x: -1, y: -0.95, width: 2, height: 1.92)))
            glint(-0.45, -0.41)
            dot(0.53, 0.29, 0.075, 0.07, highlight.opacity(0.71))
            dot(0.32, 0.51, 0.052, 0.054, highlight.opacity(0.57))
        case .kumquat:
            twig(-0.90)
            twig(-0.90, -1)
            skin(Path(ellipseIn: CGRect(x: -0.78, y: -0.96, width: 1.56, height: 2.06)))
            glint(-0.31, -0.34)
        }
    }

    private static func unit(_ angle: Float) -> V { V(cos(angle), sin(angle)) }
    private static func rotate(_ v: V, _ a: Float) -> V { V(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)) }
    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    private static func smooth(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - lo) / (hi - lo)))
        return t * t * (3 - 2 * t)
    }
    private static func rgbHex(_ value: String, fallback: UInt32) -> UInt32 {
        UInt32(value.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? fallback
    }
    private static func hexColor(_ color: UInt32) -> Color {
        Color(red: Double(color >> 16 & 255) / 255, green: Double(color >> 8 & 255) / 255, blue: Double(color & 255) / 255)
    }
    private static func blendHex(_ a: UInt32, _ b: UInt32, _ t: Float) -> Color {
        let r = UInt32(mix(Float(a >> 16 & 255), Float(b >> 16 & 255), t).rounded()) << 16
        let g = UInt32(mix(Float(a >> 8 & 255), Float(b >> 8 & 255), t).rounded()) << 8
        let bl = UInt32(mix(Float(a & 255), Float(b & 255), t).rounded())
        return hexColor(r | g | bl)
    }
    private static func oval(_ context: GraphicsContext, at center: CGPoint, rx: CGFloat, ry: CGFloat, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)), with: .color(color))
    }
}
