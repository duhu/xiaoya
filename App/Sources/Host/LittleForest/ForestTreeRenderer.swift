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

    private struct TreeProfile {
        let spread, reach, leader: Float
        var leafLength: Float = 1
        var leafWidth: Float = 1
        var flowerSize: Float = 0.84
        var flowerFade: Float = 0.84
        var crownFullness: Float = 1.24
        static let original = Self(spread: 1, reach: 1, leader: 0.54)

        static func species(_ id: String) -> Self {
            switch id {
            case "apple": return Self(spread: 1.12, reach: 1.04, leader: 0.51, flowerSize: 0.82, flowerFade: 0.86, crownFullness: 1.30)
            case "peach": return Self(spread: 1.47, reach: 1.15, leader: 0.38, leafLength: 1.14, leafWidth: 0.55, flowerSize: 0.96, flowerFade: 0.74, crownFullness: 1.22)
            case "pear": return Self(spread: 0.71, reach: 0.96, leader: 0.77, leafLength: 0.8, leafWidth: 1.13, flowerSize: 0.74, flowerFade: 0.82, crownFullness: 1.20)
            case "orange": return Self(spread: 0.98, reach: 0.9, leader: 0.5, flowerSize: 0.78, flowerFade: 0.88, crownFullness: 1.28)
            case "cherry": return Self(spread: 1.28, reach: 1.06, leader: 0.48, flowerSize: 0.84, flowerFade: 0.84, crownFullness: 1.30)
            case "starfruit": return Self(spread: 1.16, reach: 1.09, leader: 0.6, flowerSize: 0.78, flowerFade: 0.86, crownFullness: 1.26)
            case "christmas": return Self(spread: 0.85, reach: 0.92, leader: 0.72)
            case "kumquat": return Self(spread: 1.02, reach: 0.94, leader: 0.56, leafLength: 0.88, leafWidth: 0.85, flowerSize: 0.76, flowerFade: 0.86, crownFullness: 1.32)
            default: return .original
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
            var random = Random(state: UInt32(truncatingIfNeeded: seed == 0 ? 104729 : seed))
            let heading = -.pi / 2 + (random.next() - 0.5) * 0.14
            addBranch(&random, at: .zero, angle: heading, length: 152, thickness: 16.5,
                      depth: 0, birth: 0, span: 58, parent: nil, attachment: 0)
            // Sort clusters within each layer bottom-to-top, right-to-left so sunlit upper-left
            // gouache bunches naturally overlap shaded lower-right bunches.
            clusters.sort { a, b in
                if a.layer != b.layer { return a.layer < b.layer }
                if a.exposure != b.exposure { return a.exposure < b.exposure }
                return a.birth < b.birth
            }
        }

        mutating func addBranch(_ random: inout Random, at start: V, angle: Float, length: Float,
                                thickness: Float, depth: Int, birth: Float, span: Float,
                                parent: Int?, attachment: Float) {
            let bend = (random.next() - 0.5) * (depth == 0 ? 0.24 : 0.42)
            let endAngle = angle + bend * 0.65 - (angle + .pi / 2) * (depth > 0 ? 0.14 : 0)
            let control = start + ForestTreeRenderer.unit(angle + bend * 0.55) * (length * 0.52)
            let curve = Curve(origin: start, control: control, end: start + ForestTreeRenderer.unit(endAngle) * length)
            let branch = Branch(curve: curve, radii: V(thickness, thickness * (depth == 0 ? 0.58 : 0.52)),
                                depth: depth, birth: birth, span: span, parent: parent,
                                attachment: attachment, phase: random.next() * 2 * .pi)
            let index = branches.count
            branches.append(branch)

            // Early Lv.1-2 tender cotyledon & sapling crown sprouts on the main stem
            if depth == 0 {
                let sprouts: [(Float, Float, Float, Float)] = [
                    (0.46, -1, 2, 18), (0.50, 1, 4, 19),
                    (0.74, -1, 10, 21), (0.78, 1, 14, 21),
                    (0.92, -1, 24, 20), (0.95, 1, 28, 20),
                ]
                for (t, side, birth, size) in sprouts {
                    leaves.append(Leaf(branch: index, t: t, angle: side * (0.85 + random.next() * 0.25),
                                       size: size, birth: birth, layer: 2, cotyledon: true))
                }
                // Soft young crown puff right at sapling tip so Lv.2-3 look lively and leafy
                clusters.append(CrownCluster(
                    branch: index,
                    t: 0.96,
                    offset: V(0, -14),
                    size: 56 * profile.crownFullness,
                    birth: 36,
                    layer: 2,
                    exposure: 2,
                    variant: 0,
                    phase: random.next() * 2 * .pi
                ))
            }

            if depth < 3 {
                let count = depth == 0 ? 4 : depth == 1 ? 3 : 2
                for i in 0..<count {
                    let t = min(0.98, depth == 0 ? 0.44 + Float(i) * 0.175
                                : 0.42 + Float(i) * (0.52 / Float(max(1, count - 1))))
                    let (point, tangent) = curve.at(t)
                    let side: Float = (i.isMultiple(of: 2) ? -1 : 1) * (random.next() > 0.12 ? 1 : -1)
                    let spread: Float = (depth == 0 ? 0.56 : 0.50) + random.next() * 0.30
                    let heading = (tangent + side * spread * profile.spread) * 0.82 - Float.pi * 0.5 * 0.18
                    let childLength = length * (depth == 0 ? profile.reach : 1) * (depth == 0 ? 0.64 - Float(i) * 0.06 : 0.66 + random.next() * 0.12)
                    let childThickness = max(2.2, ForestTreeRenderer.mix(branch.radii.x, branch.radii.y, t) * 0.70)
                    let childBirth = birth + span * (0.35 + t * 0.55) + Float(depth * 12 + i * 7)
                    let childSpan = 38 + random.next() * 18
                    addBranch(&random, at: point, angle: heading, length: childLength, thickness: childThickness,
                              depth: depth + 1, birth: childBirth, span: childSpan, parent: index, attachment: t)
                }
                if depth == 0 {
                    let heading = -.pi / 2 + (random.next() - 0.5) * 0.22
                    addBranch(&random, at: curve.at(0.99).point, angle: heading, length: length * profile.leader,
                              thickness: branch.radii.y * 0.84, depth: 1, birth: 34, span: 42,
                              parent: index, attachment: 0.99)
                }
            }

            // Delicate early-stage leaves & airy outer sprigs
            if depth > 0 {
                let leafCount = depth == 1 ? 4 : depth == 2 ? 5 : 6
                for i in 0..<leafCount {
                    let t = min(1, 0.28 + Float(i) / Float(leafCount) * 0.72 + random.next() * 0.06)
                    let angle = (i.isMultiple(of: 2) ? -1 : 1) * (0.45 + random.next() * 0.95)
                    let size = (depth == 3 ? 12.5 : 15.5) + random.next() * 8.0
                    let leafBirth = min(210, birth * 0.75 + 6 + t * 28 + random.next() * 32)
                    leaves.append(Leaf(branch: index, t: t, angle: angle, size: size, birth: leafBirth, layer: i % 3))
                }

                // Painterly gouache crown cluster sprites (creates lush Ghibli volumetric dome)
                let clusterCount = depth == 1 ? 3 : depth == 2 ? 4 : 3
                for c in 0..<clusterCount {
                    let t = min(1.0, (depth == 1 ? 0.52 : 0.36) + Float(c) / Float(max(1, clusterCount)) * 0.60 + (random.next() - 0.5) * 0.08)
                    let anchor = curve.at(t).point
                    let jitter = V((random.next() - 0.5) * (depth == 1 ? 26 : 22), (random.next() - 0.5) * 20)
                    let approx = anchor + jitter

                    // Sun comes from upper-left: higher (-y) and further left (-x) yields higher exposure
                    let heightFactor = max(0, min(1, (-approx.y - 110) / 165))
                    let sunSideFactor = max(0, min(1, (85 - approx.x) / 210))
                    let lightScore = heightFactor * 0.62 + sunSideFactor * 0.38 + (random.next() - 0.5) * 0.14

                    let layer: Int
                    let exposure: Int
                    if depth == 1 && c == 0 {
                        layer = 0 // deep rear shadow volume behind boughs
                        exposure = lightScore > 0.56 ? 1 : 0
                    } else if lightScore > 0.62 {
                        layer = 2 // sunlit top/left canopy clouds
                        exposure = lightScore > 0.76 ? 3 : 2
                    } else {
                        layer = 1 // mid lush foliage volume
                        exposure = lightScore > 0.45 ? 2 : 1
                    }

                    let baseSize: Float = depth == 1 ? 76 : depth == 2 ? 68 : 56
                    let size = (baseSize + random.next() * 20) * profile.crownFullness
                    let clusterBirth = min(172, max(28, birth * 0.62 + 10 + t * 26 + Float(layer) * 8 + random.next() * 24))
                    let variant = random.next() > 0.5 ? 1 : 0
                    clusters.append(CrownCluster(
                        branch: index,
                        t: t,
                        offset: jitter,
                        size: size,
                        birth: clusterBirth,
                        layer: layer,
                        exposure: exposure,
                        variant: variant,
                        phase: random.next() * 2 * .pi
                    ))
                }
            }

            // Lv.4+ blossoms & Lv.5 immature buds
            if depth >= 2 && random.next() > 0.22 {
                for _ in 0..<(depth == 3 ? 2 : 1) {
                    let t = 0.55 + random.next() * 0.43
                    let offset = V((random.next() - 0.5) * 14, (random.next() - 0.5) * 12)
                    let size = 6.5 + random.next() * 4
                    let flowerBirth = 152 + random.next() * 78
                    let light = random.next() > 0.45
                    let angle = random.next() * 2 * .pi
                    flowers.append(Bloom(branch: index, t: t, offset: offset, size: size,
                                         birth: flowerBirth, light: light, angle: angle))
                    if random.next() > 0.46 {
                        let budOffset = V((random.next() - 0.5) * 10, 5 + random.next() * 7)
                        let budSize = 4.8 + random.next() * 2.4
                        buds.append(Bloom(branch: index, t: t, offset: budOffset, size: budSize,
                                          birth: 228 + random.next() * 46))
                    }
                }
            }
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

        func blueprint(seed: Int, speciesId: String, isPrimary: Bool) -> Blueprint {
            let key = "\(seed)|\(isPrimary ? "primary" : speciesId)"
            lock.lock()
            if let cached = storage[key] {
                lock.unlock()
                return cached
            }
            lock.unlock()
            let profile: TreeProfile = isPrimary ? .original : .species(speciesId)
            let built = Blueprint(seed: seed, profile: profile)
            lock.lock()
            storage[key] = built
            lock.unlock()
            return built
        }
    }

    private static func evaluateLive(
        blueprint: Blueprint,
        energyRaw: Int,
        wind: Float,
        time: Float
    ) -> (energy: Float, zoom: Float, live: [LiveBranch?], minPt: V, maxPt: V) {
        let amount = Float(max(0, energyRaw))
        let energy = 24 + min(300, amount) * (276.0 / 300.0)
        let zoom = (1.30 - smooth(0.05, 0.85, energy / 300) * 0.34) * 1.48
        var live: [LiveBranch?] = []
        live.reserveCapacity(blueprint.branches.count)
        var minimum = V(-40, -200)
        var maximum = V(40, -40)

        for branch in blueprint.branches {
            let fraction = smooth(branch.birth, branch.birth + branch.span, energy)
            guard fraction > 0.005 else { live.append(nil); continue }
            var start = branch.curve.origin
            var angle: Float = 0
            if let parent = branch.parent {
                guard let ancestor = live[parent], ancestor.growth >= branch.attachment * 0.9 else {
                    live.append(nil)
                    continue
                }
                start = ancestor.curve.at(min(1, branch.attachment / max(0.01, ancestor.growth))).point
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
            if branch.depth > 0 {
                minimum = V(min(minimum.x, end.x), min(minimum.y, end.y))
                maximum = V(max(maximum.x, end.x), max(maximum.y, end.y))
            }
        }
        return (energy, zoom, live, minimum, maximum)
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
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: Float(wind), time: 0)
        let width = max(120.0, Double(eval.maxPt.x - eval.minPt.x) * 0.55)
        let top = abs(min(-180.0, Double(eval.minPt.y)))
        let rootY = potted ? -78.0 : -2.0
        let treeScale = sc * Double(eval.zoom)
        return ripeFruits.map { f in
            let off = ForestYardGeometry.fruitBranchOffsets[f.branchSlot % ForestYardGeometry.fruitBranchOffsets.count]
            let fx = off.0 * width * 1.75 + wind * 14.0
            let fy = off.1 * top * 1.15 - 12.0
            return (f, CGPoint(x: x + fx * treeScale, y: y + rootY * sc + fy * treeScale))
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
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: 0, time: 0)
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
        let treeScale = sc * Double(eval.zoom)

        if tree.stage <= 1 {
            path.addEllipse(in: CGRect(
                x: x - 46 * treeScale,
                y: rootY - 98 * treeScale,
                width: 92 * treeScale,
                height: 104 * treeScale
            ))
        } else {
            let trunkTopY = rootY + Double(eval.maxPt.y) * treeScale
            let trunkH = max(24 * treeScale, rootY - trunkTopY + 8 * treeScale)
            path.addRect(CGRect(
                x: x - 24 * treeScale,
                y: trunkTopY,
                width: 48 * treeScale,
                height: trunkH
            ))

            let crownMinX = x + (Double(eval.minPt.x) - 36.0) * treeScale
            let crownMaxX = x + (Double(eval.maxPt.x) + 36.0) * treeScale
            let crownMinY = rootY + (Double(eval.minPt.y) - 36.0) * treeScale
            let crownMaxY = rootY + (Double(eval.maxPt.y) + 28.0) * treeScale
            path.addEllipse(in: CGRect(
                x: crownMinX,
                y: crownMinY,
                width: max(60 * treeScale, crownMaxX - crownMinX),
                height: max(60 * treeScale, crownMaxY - crownMinY)
            ))
        }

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
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let time = Float(timeSec.truncatingRemainder(dividingBy: 3600))
        let windF = Float(wind)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: windF, time: time)
        let growthNorm = Double(smooth(24, 285, eval.energy))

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
        if tree.speciesId == "christmas" {
            drawChristmasPineTree(in: tCtx, stage: tree.stage, energy: tree.energy, timeSec: timeSec, wind: wind, timeOfDay: timeOfDay)
        } else {
            tCtx.scaleBy(x: CGFloat(eval.zoom), y: CGFloat(eval.zoom))

            let foliageRamp = ForestPainterlyPalette.foliageRamp(speciesId: tree.speciesId, timeOfDay: timeOfDay)
            let barkPalette = ForestPainterlyPalette.barkRibbons(timeOfDay: timeOfDay)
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
            for bloom in blueprint.flowers {
                guard let branch = eval.live[bloom.branch] else { continue }
                let opening = smooth(bloom.birth, bloom.birth + 22, eval.energy)
                guard opening > 0.02 else { continue }
                let position = branch.curve.at(bloom.t).point + bloom.offset
                let opacity = Double(1 - smooth(255, 298, eval.energy) * blueprint.profile.flowerFade)
                let basePetal = blendHex(petal, 0xFFFFFF, bloom.light ? 0.45 : 0)
                drawFlower(tCtx, position, radius: bloom.size * opening * blueprint.profile.flowerSize,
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
                                   shape: .round, color: hexColor(0x88CC5E), highlight: hexColor(0xE2F7A6))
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

            if eval.energy >= 24 {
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
        let width = max(120.0, Double(eval.maxPt.x - eval.minPt.x) * 0.55)
        let top = abs(min(-180.0, Double(eval.minPt.y)))
        let fruitRadius: CGFloat = potted ? 12.0 : 10.5
        for f in ripeFruits {
            let off = ForestYardGeometry.fruitBranchOffsets[f.branchSlot % ForestYardGeometry.fruitBranchOffsets.count]
            let phase = Double(f.branchSlot)
            let fx = CGFloat(off.0 * width * 1.75 + wind * 14.0)
            let fy = CGFloat(off.1 * top * 1.15 - 12.0)
            let pulse = 0.5 + 0.5 * sin(timeSec * 2.6 + phase * 1.3)
            let rot = wind * 0.09 + sin(timeSec * 2.1 + phase) * 0.05
            drawFruitGlyph(in: tCtx, x: fx, y: fy, r: fruitRadius, species: sp, rotation: rot, glow: pulse)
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
        let soilOuter: Color
        let soilInner: Color
        let rimStroke: Color
        switch timeOfDay {
        case .night:
            soilOuter = ForestRGBA(hex: 0x3D3E36, alpha: 0.78).swiftUIColor
            soilInner = ForestRGBA(hex: 0x2B2C27, alpha: 0.86).swiftUIColor
            rimStroke = ForestRGBA(hex: 0x525948, alpha: 0.45).swiftUIColor
        case .sunset:
            soilOuter = ForestRGBA(hex: 0x9C754A, alpha: 0.80).swiftUIColor
            soilInner = ForestRGBA(hex: 0x6E4C30, alpha: 0.86).swiftUIColor
            rimStroke = ForestRGBA(hex: 0x7A5738, alpha: 0.45).swiftUIColor
        default:
            soilOuter = ForestRGBA(hex: 0xA48758, alpha: 0.76).swiftUIColor
            soilInner = ForestRGBA(hex: 0x755738, alpha: 0.82).swiftUIColor
            rimStroke = ForestRGBA(hex: 0x7E6A42, alpha: 0.42).swiftUIColor
        }
        let ring = Path(ellipseIn: CGRect(x: -54, y: -16, width: 108, height: 36))
        ctx.fill(ring, with: .color(soilOuter))
        ctx.stroke(ring, with: .color(rimStroke), lineWidth: 1.8)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -12, width: 84, height: 26)), with: .color(soilInner))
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
            let drawSize = CGFloat(cluster.size * (0.36 + 0.64 * opening))
            let cx = CGFloat(anchor.x + swayX)
            let cy = CGFloat(anchor.y + swayY)

            var local = context
            local.opacity *= Double(min(1.0, opening * 1.15))
            local.draw(
                Image(decorative: cgSprite, scale: 1.0),
                in: CGRect(x: cx - drawSize * 0.5, y: cy - drawSize * 0.5, width: drawSize, height: drawSize)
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
        let rampIdx = layer == 0 ? 3 : layer == 1 ? 7 : 10
        let leafColor = ramp[min(rampIdx, ramp.count - 1)].swiftUIColor
        let veinColor = ramp[min(ramp.count - 1, rampIdx + 2)].withAlpha(0.36).swiftUIColor

        // As full gouache crown clusters bloom, keep delicate sprigs subtle on outer silhouette
        let matureFade: Float = 1.0 - smooth(135, 240, energy) * 0.45

        for leaf in blueprint.leaves where leaf.layer == layer {
            guard let branch = live[leaf.branch] else { continue }
            let opening = smooth(leaf.birth, leaf.birth + 12, energy)
            let alpha = leaf.cotyledon ? 1 - smooth(85, 145, energy) : matureFade
            guard opening > 0.03, alpha > 0.04 else { continue }
            let (point, angle) = branch.curve.at(leaf.t)
            let flutter = sin(time * 2.5 + leaf.birth) * 0.06 * abs(wind + 0.3)
            var local = context
            local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
            local.rotate(by: .radians(Double(angle + leaf.angle + flutter)))
            if !leaf.cotyledon {
                local.scaleBy(x: CGFloat(blueprint.profile.leafLength), y: CGFloat(blueprint.profile.leafWidth))
            }
            let size = CGFloat(leaf.size * opening)
            let outline = Path { path in
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: size * 1.40, y: 0), control1: CGPoint(x: size * 0.38, y: -size * 0.50),
                              control2: CGPoint(x: size * 1.04, y: -size * 0.35))
                path.addCurve(to: .zero, control1: CGPoint(x: size * 1.04, y: size * 0.35),
                              control2: CGPoint(x: size * 0.38, y: size * 0.50))
                path.closeSubpath()
            }
            local.fill(outline, with: .color(leafColor.opacity(Double(alpha))))
            let vein = Path { $0.addLines([CGPoint(x: size * 0.16, y: 0), CGPoint(x: size * 1.04, y: 0)]) }
            local.stroke(vein, with: .color(veinColor.opacity(Double(alpha))), lineWidth: max(0.75, size * 0.055))
        }
    }

    // MARK: - Painterly 6-Stage Christmas Star-Wish Pine Tree

    private static func drawChristmasPineTree(
        in rawCtx: GraphicsContext,
        stage: Int,
        energy: Int,
        timeSec: Double,
        wind: Double,
        timeOfDay: ForestTimeOfDay
    ) {
        let ctx = rawCtx
        let growth = min(1.0, max(0.28, Double(energy + 45) / 345.0))
        let sway = CGFloat(wind * 4.0)
        let ramp = ForestPainterlyPalette.foliageRamp(speciesId: "christmas", timeOfDay: timeOfDay)
        let bark = ForestPainterlyPalette.barkRibbons(timeOfDay: timeOfDay)

        // Painterly 3-band trunk
        let trunkH = CGFloat(38 + growth * 28)
        let trunkW = CGFloat(14 + growth * 12)
        let trunk = Path(roundedRect: CGRect(x: -trunkW * 0.5, y: -trunkH, width: trunkW, height: trunkH + 4), cornerRadius: 4)
        ctx.fill(trunk, with: .linearGradient(
            Gradient(colors: [bark[4].swiftUIColor, bark[2].swiftUIColor, bark[0].swiftUIColor]),
            startPoint: CGPoint(x: -trunkW * 0.5, y: 0),
            endPoint: CGPoint(x: trunkW * 0.5, y: 0)
        ))

        // Layered gouache evergreen tiers (2 tiers at Lv.1 -> 5 lush tiers at Lv.6)
        let tierCount = min(5, max(2, stage))
        let totalH = CGFloat(92 + growth * 145)
        let baseW = CGFloat(46 + growth * 70)
        let pineSun = ramp[9].swiftUIColor
        let pineMid = ramp[5].swiftUIColor
        let pineDeep = ramp[1].swiftUIColor
        let pineTip = ramp[11].swiftUIColor
        let nightBoost = (timeOfDay == .night || timeOfDay == .sunset) ? 1.35 : 1.0

        for i in 0..<tierCount {
            let frac = CGFloat(i) / CGFloat(max(1, tierCount))
            let bottomY = -trunkH * 0.65 - frac * (totalH * 0.72)
            let topY = bottomY - (totalH * 0.42) * (1.0 - frac * 0.22)
            let halfW = baseW * (1.0 - frac * 0.62)
            let xOff = sway * (0.25 + frac * 0.75)

            var tier = Path()
            tier.move(to: CGPoint(x: xOff, y: topY))
            tier.addQuadCurve(to: CGPoint(x: xOff + halfW, y: bottomY), control: CGPoint(x: xOff + halfW * 0.48, y: (topY + bottomY) * 0.56))
            tier.addQuadCurve(to: CGPoint(x: xOff, y: bottomY + 10), control: CGPoint(x: xOff + halfW * 0.45, y: bottomY + 12))
            tier.addQuadCurve(to: CGPoint(x: xOff - halfW, y: bottomY), control: CGPoint(x: xOff - halfW * 0.45, y: bottomY + 12))
            tier.addQuadCurve(to: CGPoint(x: xOff, y: topY), control: CGPoint(x: xOff - halfW * 0.48, y: (topY + bottomY) * 0.56))
            tier.closeSubpath()

            // Diagonal upper-left sunlit gouache gradient
            ctx.fill(tier, with: .linearGradient(
                Gradient(colors: [pineSun, pineMid, pineDeep]),
                startPoint: CGPoint(x: xOff - halfW * 0.65, y: topY),
                endPoint: CGPoint(x: xOff + halfW * 0.65, y: bottomY + 10)
            ))

            // Hand-painted pine-needle tuft brushwork along tier skirt
            let tuftCount = max(5, Int(halfW / 9))
            for t in 0..<tuftCount {
                let u = CGFloat(t) / CGFloat(max(1, tuftCount - 1)) * 2.0 - 1.0
                let tx = xOff + u * halfW * 0.88
                let ty = bottomY + (1.0 - abs(u)) * 8.0
                let tuftColor = u < -0.1 ? pineTip.opacity(0.65) : (u < 0.35 ? pineMid.opacity(0.75) : pineDeep.opacity(0.72))
                var stroke = Path()
                stroke.move(to: CGPoint(x: tx - u * 4, y: ty - 10))
                stroke.addQuadCurve(to: CGPoint(x: tx + u * 5, y: ty + 3), control: CGPoint(x: tx + u * 1.5, y: ty - 3))
                ctx.stroke(stroke, with: .color(tuftColor), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            }

            // Soft painterly snow frosting on tips (Lv.2+)
            if stage >= 2 {
                var snow = Path()
                snow.move(to: CGPoint(x: xOff - halfW * 0.90, y: bottomY + 1))
                snow.addQuadCurve(to: CGPoint(x: xOff + halfW * 0.90, y: bottomY + 1), control: CGPoint(x: xOff, y: bottomY + 11))
                ctx.stroke(snow, with: .color(Color(red: 0.96, green: 0.98, blue: 1.0).opacity(timeOfDay == .night ? 0.54 : 0.72)), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
            }

            // Warm twinkling fairy lights & glass baubles (Lv.3+)
            if stage >= 3 {
                let bulbs = max(2, 5 - i)
                let colors: [Color] = [hexColor(0xFDE047), hexColor(0xF87171), hexColor(0x60A5FA), hexColor(0xF9A8D4)]
                for b in 0..<bulbs {
                    let bf = (CGFloat(b) + 0.5) / CGFloat(bulbs)
                    let bx = xOff - halfW * 0.68 + bf * halfW * 1.36
                    let by = bottomY - 4 + sin(bf * .pi) * 6
                    let pulse = 0.55 + 0.45 * sin(timeSec * 3.6 + Double(i * 3 + b) * 1.3)
                    let col = colors[(i + b) % colors.count]
                    oval(ctx, at: CGPoint(x: bx, y: by), rx: 8.5 * CGFloat(nightBoost), ry: 8.5 * CGFloat(nightBoost), color: col.opacity(min(0.48, 0.24 * pulse * nightBoost)))
                    oval(ctx, at: CGPoint(x: bx, y: by), rx: 4.2, ry: 4.2, color: col)
                    oval(ctx, at: CGPoint(x: bx - 1.2, y: by - 1.2), rx: 1.3, ry: 1.3, color: .white.opacity(0.85))
                }
            }
        }

        // Glowing golden 5-point star topper (Lv.4+)
        if stage >= 4 {
            let starY = -trunkH * 0.65 - CGFloat(tierCount - 1) / CGFloat(max(1, tierCount)) * (totalH * 0.72) - (totalH * 0.42) * (1.0 - CGFloat(tierCount - 1) / CGFloat(max(1, tierCount)) * 0.22) - 4
            let pulse = 0.7 + 0.3 * sin(timeSec * 3.0)
            oval(ctx, at: CGPoint(x: sway, y: starY), rx: 24 * CGFloat(nightBoost), ry: 24 * CGFloat(nightBoost), color: hexColor(0xFDE047).opacity(min(0.55, 0.34 * pulse * nightBoost)))
            drawFruitGlyph(in: ctx, x: sway, y: starY, r: 14, shape: .star, color: hexColor(0xF59E0B), highlight: hexColor(0xFEF08A), glow: pulse)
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
        let branches = live.compactMap { $0 }.filter { $0.depth >= 1 }
        guard !branches.isEmpty else { return }
        let count = min(stage >= 5 ? 8 : 5, branches.count)
        let step = max(1, branches.count / count)
        var drawn = 0
        for idx in Swift.stride(from: 0, to: branches.count, by: step) {
            guard drawn < count else { break }
            let br = branches[idx]
            let pt = br.curve.at(drawn.isMultiple(of: 2) ? 0.72 : 0.86).point
            let kx = CGFloat(pt.x)
            let ky = CGFloat(pt.y) + 4.0
            let pulse = 0.5 + 0.5 * sin(timeSec * 2.4 + Double(drawn) * 1.1)
            let r: CGFloat = stage >= 5 ? 6.2 : 4.8
            drawFruitGlyph(
                in: ctx,
                x: kx,
                y: ky,
                r: r,
                shape: .kumquat,
                color: hexColor(0xF59E0B),
                highlight: hexColor(0xFDE047),
                glow: timeOfDay == .night ? pulse * 0.8 : pulse * 0.4
            )
            // Tiny auspicious crimson lucky ribbon on select kumquat twigs
            if drawn % 3 == 0 {
                let sway = CGFloat(sin(timeSec * 3.0 + Double(drawn)) * 2.2)
                var rib = Path()
                rib.move(to: CGPoint(x: kx + 4, y: ky - 5))
                rib.addQuadCurve(to: CGPoint(x: kx + 6 + sway, y: ky + 11), control: CGPoint(x: kx + 5 + sway * 0.4, y: ky + 3))
                ctx.stroke(rib, with: .color(Color(red: 0.88, green: 0.18, blue: 0.22).opacity(0.90)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            drawn += 1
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

        var pot = Path()
        pot.move(to: CGPoint(x: -90, y: 4))
        pot.addQuadCurve(to: CGPoint(x: -68, y: 86), control: CGPoint(x: -92, y: 68))
        pot.addLine(to: CGPoint(x: 68, y: 86))
        pot.addQuadCurve(to: CGPoint(x: 90, y: 4), control: CGPoint(x: 92, y: 68))
        pot.closeSubpath()
        potCtx.fill(pot, with: .linearGradient(
            Gradient(colors: [bodyA.swiftUIColor, bodyB.swiftUIColor]),
            startPoint: CGPoint(x: -86, y: 0),
            endPoint: CGPoint(x: 96, y: 86)
        ))
        potCtx.stroke(pot, with: .color(ForestRGBA(hex: 0x7C5B3E, alpha: 0.24).swiftUIColor), lineWidth: 1.4)

        // Soft upper-left ceramic glaze highlight
        var sheen = Path()
        sheen.move(to: CGPoint(x: -68, y: 18))
        sheen.addQuadCurve(to: CGPoint(x: -54, y: 68), control: CGPoint(x: -70, y: 45))
        potCtx.stroke(sheen, with: .color(.white.opacity(timeOfDay == .night ? 0.16 : 0.42)), style: StrokeStyle(lineWidth: 5, lineCap: .round))

        let rim = Path(roundedRect: CGRect(x: -98, y: -14, width: 196, height: 26), cornerRadius: 13)
        potCtx.fill(rim, with: .linearGradient(
            Gradient(colors: [rimA.swiftUIColor, rimB.swiftUIColor]),
            startPoint: CGPoint(x: -98, y: -14),
            endPoint: CGPoint(x: 98, y: 12)
        ))
        potCtx.stroke(rim, with: .color(ForestRGBA(hex: 0x7C5B3E, alpha: 0.20).swiftUIColor), lineWidth: 1.2)

        let face = timeOfDay == .night ? hexColor(0x3B3438) : hexColor(0x5A3F2D)
        for side in [-1.0, 1.0] {
            oval(potCtx, at: CGPoint(x: side * 26, y: 44), rx: 4.5, ry: 4.5, color: face)
            oval(potCtx, at: CGPoint(x: side * 42, y: 51), rx: 9, ry: 5.5, color: hexColor(0xF4987E).opacity(timeOfDay == .night ? 0.28 : 0.42))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -10, y: 49))
        smile.addQuadCurve(to: CGPoint(x: 10, y: 49), control: CGPoint(x: 0, y: 60))
        potCtx.stroke(smile, with: .color(face), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        oval(potCtx, at: CGPoint(x: 0, y: -10), rx: 78, ry: 13, color: hexColor(0x7E593E))
        oval(potCtx, at: CGPoint(x: 0, y: -8), rx: 64, ry: 8, color: hexColor(0x684730))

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
        var local = context
        local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
        local.rotate(by: .radians(Double(angle)))
        let r = CGFloat(radius)
        for _ in 0..<5 {
            local.rotate(by: .degrees(72))
            oval(local, at: CGPoint(x: r * 0.65, y: 0), rx: r * 0.58, ry: r * 0.38, color: petal.opacity(opacity))
        }
        oval(local, at: .zero, rx: r * 0.34, ry: r * 0.34, color: hexColor(0xF6BC3B).opacity(opacity))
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
                       rotation: rotation, glow: glow)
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
        glow: Double = 0
    ) {
        var local = rawCtx
        local.translateBy(x: x, y: y)
        if glow > 0 {
            oval(local, at: .zero, rx: r * 1.5, ry: r * 1.5, color: highlight.opacity(0.18 + 0.16 * glow))
        }
        local.rotate(by: .radians(rotation))
        func p(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: px * r, y: py * r) }
        func dot(_ px: CGFloat, _ py: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ tint: Color) {
            oval(local, at: p(px, py), rx: rx * r, ry: ry * r, color: tint)
        }
        func stalk(_ top: CGFloat, _ end: CGFloat) {
            let path = Path { $0.addLines([p(0, top), p(0, end)]) }
            local.stroke(path, with: .color(hexColor(0x6C4D35)),
                         style: StrokeStyle(lineWidth: max(1.5, r * 0.16), lineCap: .round))
        }
        switch shape {
        case .twin:
            let path = Path {
                $0.move(to: p(-0.55, 0.15))
                $0.addQuadCurve(to: p(0, -1.25), control: p(-0.25, -1.05))
                $0.addQuadCurve(to: p(0.58, 0.28), control: p(0.32, -0.95))
            }
            local.stroke(path, with: .color(hexColor(0x5B7C47)),
                         style: StrokeStyle(lineWidth: max(1.6, r * 0.18), lineCap: .round))
            dot(-0.55, 0.28, 0.62, 0.62, color)
            dot(0.52, 0.42, 0.60, 0.60, color)
            dot(-0.72, 0.08, 0.18, 0.18, .white.opacity(0.6))
            dot(0.35, 0.22, 0.17, 0.17, .white.opacity(0.6))
        case .pear:
            stalk(-1.38, -0.85)
            let outline = Path {
                $0.move(to: p(0, -0.95))
                $0.addCurve(to: p(0.95, 0.25), control1: p(0.58, -0.90), control2: p(0.62, -0.22))
                $0.addCurve(to: p(0, 1.15), control1: p(1.08, 0.90), control2: p(0.48, 1.18))
                $0.addCurve(to: p(-0.95, 0.25), control1: p(-0.48, 1.18), control2: p(-1.08, 0.90))
                $0.addCurve(to: p(0, -0.95), control1: p(-0.62, -0.22), control2: p(-0.58, -0.90))
                $0.closeSubpath()
            }
            local.fill(outline, with: .color(color))
            dot(-0.32, 0.09, 0.20, 0.27, .white.opacity(0.6))
        case .peach:
            dot(0.425, -0.985, 0.375, 0.265, hexColor(0x2DA165))
            let outline = Path {
                $0.move(to: p(0, 1.12))
                $0.addCurve(to: p(0.36, -0.88), control1: p(1.15, 0.52), control2: p(1.12, -0.78))
                $0.addCurve(to: p(0, -0.68), control1: p(0.10, -0.92), control2: p(0, -0.68))
                $0.addCurve(to: p(-0.36, -0.88), control1: p(0, -0.68), control2: p(-0.10, -0.92))
                $0.addCurve(to: p(0, 1.12), control1: p(-1.12, -0.78), control2: p(-1.15, 0.52))
                $0.closeSubpath()
            }
            local.fill(outline, with: .color(color))
            dot(-0.38, -0.28, 0.26, 0.24, highlight.opacity(0.53))
        case .star:
            let star = Path { path in
                for i in 0..<10 {
                    let a = Double(i) * Double.pi / 5 - Double.pi / 2
                    let length = i.isMultiple(of: 2) ? 1.18 : 0.54
                    let vertex = p(cos(a) * length, sin(a) * length)
                    if i == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
                }
                path.closeSubpath()
            }
            local.fill(star, with: .color(color))
            dot(-0.18, -0.22, 0.24, 0.24, .white.opacity(0.69))
        case .round:
            stalk(-1.32, -0.72)
            dot(0.36, -1.03, 0.32, 0.21, hexColor(0x2AA468))
            dot(0, 0, 1, 1, color)
            dot(-0.31, -0.32, 0.25, 0.20, .white.opacity(0.56))
        case .kumquat:
            stalk(-1.32, -0.82)
            dot(-0.34, -0.98, 0.30, 0.18, hexColor(0x1E874B))
            dot(0.36, -0.98, 0.32, 0.18, hexColor(0x28A15A))
            dot(0, 0.06, 0.82, 1.04, color)
            dot(-0.22, -0.24, 0.22, 0.32, highlight.opacity(0.75))
            dot(-0.24, -0.30, 0.12, 0.16, .white.opacity(0.72))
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
