import SwiftUI

// MARK: - Shared 6-Stage Botanical Tree Renderer (Identical on Desktop Widget & Little Forest)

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
        var flowerSize: Float = 1
        var flowerFade: Float = 0.48
        static let original = Self(spread: 1, reach: 1, leader: 0.54)

        static func species(_ id: String) -> Self {
            switch id {
            case "apple": return Self(spread: 1.12, reach: 1.04, leader: 0.51)
            case "peach": return Self(spread: 1.47, reach: 1.15, leader: 0.38, leafLength: 1.14, leafWidth: 0.55, flowerSize: 1.18, flowerFade: 0.9)
            case "pear": return Self(spread: 0.71, reach: 0.96, leader: 0.77, leafLength: 0.8, leafWidth: 1.13, flowerSize: 0.78, flowerFade: 0.83)
            case "orange": return Self(spread: 0.98, reach: 0.9, leader: 0.5)
            case "cherry": return Self(spread: 1.28, reach: 1.06, leader: 0.48)
            case "starfruit": return Self(spread: 1.16, reach: 1.09, leader: 0.6)
            case "christmas": return Self(spread: 0.85, reach: 0.92, leader: 0.72)
            default: return .original
            }
        }
    }

    private struct Blueprint {
        var branches: [Branch] = []
        var leaves: [Leaf] = []
        var flowers: [Bloom] = []
        var buds: [Bloom] = []
        let profile: TreeProfile

        init(seed: Int, profile: TreeProfile) {
            self.profile = profile
            var random = Random(state: UInt32(truncatingIfNeeded: seed == 0 ? 104729 : seed))
            let heading = -.pi / 2 + (random.next() - 0.5) * 0.14
            addBranch(&random, at: .zero, angle: heading, length: 152, thickness: 16,
                      depth: 0, birth: 0, span: 58, parent: nil, attachment: 0)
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

            if depth == 0 {
                let sprouts: [(Float, Float, Float, Float)] = [(0.48, -1, 2, 18), (0.52, 1, 4, 19),
                                                               (0.78, -1, 12, 22), (0.82, 1, 16, 22)]
                for (t, side, birth, size) in sprouts {
                    leaves.append(Leaf(branch: index, t: t, angle: side * (0.85 + random.next() * 0.25),
                                       size: size, birth: birth, layer: 2, cotyledon: true))
                }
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

            if depth > 0 {
                let count = depth == 1 ? 6 : depth == 2 ? 9 : 11
                for i in 0..<count {
                    let t = min(1, 0.25 + Float(i) / Float(count) * 0.75 + random.next() * 0.08)
                    let angle = (i.isMultiple(of: 2) ? -1 : 1) * (0.45 + random.next() * 0.95)
                    let size = (depth == 3 ? 13 : 16) + random.next() * 10
                    let leafBirth = min(255, birth + 10 + t * 42 + random.next() * 55)
                    leaves.append(Leaf(branch: index, t: t, angle: angle, size: size, birth: leafBirth, layer: i % 3))
                }
            }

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
                + sin(time * 1.6 + branch.phase) * 0.012 * depth
            let origin = branch.curve.origin
            let control = start + rotate((branch.curve.control - origin) * fraction, angle)
            let end = start + rotate((branch.curve.end - origin) * fraction, angle)
            let curve = Curve(origin: start, control: control, end: end)
            let thickness = fraction * (0.55 + 0.55 * smooth(0, 220, energy))
            live.append(LiveBranch(curve: curve, radii: branch.radii * thickness, growth: fraction,
                                   sway: angle, depth: branch.depth))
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
        activePestCount: Int = 0
    ) {
        let sp = tree.species
        let blueprint = BlueprintCache.shared.blueprint(seed: tree.seed, speciesId: tree.speciesId, isPrimary: tree.isPrimary)
        let time = Float(timeSec.truncatingRemainder(dividingBy: 3600))
        let windF = Float(wind)
        let eval = evaluateLive(blueprint: blueprint, energyRaw: tree.energy, wind: windF, time: time)

        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        if thirsty {
            ctx.opacity = 0.84
        }

        // Ground shadow
        oval(ctx, at: CGPoint(x: 0, y: potted ? 26 : 4), rx: potted ? 148 : 118, ry: potted ? 20 : 28,
             color: hexColor(0x163830).opacity(potted ? 0.12 : 0.16))

        if potted {
            drawSmilingPot(ctx)
        } else {
            let ring = Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 46))
            ctx.fill(ring, with: .color(Color(red: 0.725, green: 0.545, blue: 0.357)))
            ctx.stroke(ring, with: .color(Color(red: 0.525, green: 0.376, blue: 0.231)), lineWidth: 2.5)
            ctx.fill(Path(ellipseIn: CGRect(x: -50, y: -17, width: 100, height: 34)), with: .color(Color(red: 0.482, green: 0.345, blue: 0.239)))
        }

        // Procedural Organic Tree or Bespoke 6-Stage Christmas Star-Wish Pine Tree
        let rootY: CGFloat = potted ? -78 : -2
        var tCtx = ctx
        tCtx.translateBy(x: 0, y: rootY)
        if tree.speciesId == "christmas" {
            drawChristmasPineTree(in: tCtx, stage: tree.stage, energy: tree.energy, timeSec: timeSec, wind: wind)
        } else {
            tCtx.scaleBy(x: CGFloat(eval.zoom), y: CGFloat(eval.zoom))

            let leafTint = rgbHex(sp.leafTintHex, fallback: 0x1B8A5A)
            drawLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: 0, tint: leafTint, energy: eval.energy, wind: windF, time: time)
            for branch in eval.live.compactMap({ $0 }) {
                drawWood(tCtx, branch, energy: eval.energy)
            }
            for layer in 1...2 {
                drawLeaves(tCtx, blueprint: blueprint, live: eval.live, layer: layer, tint: leafTint, energy: eval.energy, wind: windF, time: time)
            }

            // Lv.4+ 5-petal blossoms
            let petal = rgbHex(sp.petalHex, fallback: 0xFFF1F2)
            for bloom in blueprint.flowers {
                guard let branch = eval.live[bloom.branch] else { continue }
                let opening = smooth(bloom.birth, bloom.birth + 22, eval.energy)
                guard opening > 0.02 else { continue }
                let position = branch.curve.at(bloom.t).point + bloom.offset
                let opacity = Double(1 - smooth(255, 298, eval.energy) * blueprint.profile.flowerFade)
                drawFlower(tCtx, position, radius: bloom.size * opening * blueprint.profile.flowerSize,
                           angle: bloom.angle + branch.sway * 2,
                           petal: blendHex(petal, 0xFFFFFF, bloom.light ? 0.45 : 0), opacity: opacity)
            }

            // Lv.5 immature green fruit buds (also shown at Lv.6 while waiting for next ripe fruit)
            if tree.stage == 5 || (tree.stage >= 6 && ripeFruits.isEmpty) {
                for bud in blueprint.buds {
                    guard let branch = eval.live[bud.branch] else { continue }
                    let opening = smooth(bud.birth, bud.birth + 24, eval.energy)
                    guard opening > 0.04 else { continue }
                    let position = branch.curve.at(bud.t).point + V(bud.offset.x, bud.offset.y * opening)
                    drawFruitGlyph(in: tCtx, x: CGFloat(position.x), y: CGFloat(position.y), r: CGFloat(bud.size * opening),
                                   shape: .round, color: hexColor(0x7EC868), highlight: hexColor(0xD9F99D))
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
                     color: hexColor(tree.stage >= 6 ? 0xF5B93B : 0x52D291).opacity(Double(alpha)))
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
            ctx.fill(drop, with: .color(Color(red: 0.25, green: 0.56, blue: 0.78).opacity(0.22)))
            ctx.stroke(drop, with: .color(Color(red: 0.20, green: 0.48, blue: 0.70)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }

        if showLabel {
            let tagText = "\(String(sp.name.prefix(4))) · Lv.\(tree.stage)"
            let pillW: CGFloat = 104
            let pillH: CGFloat = 22
            let py: CGFloat = potted ? 24 : 16
            let pill = Path(roundedRect: CGRect(x: -pillW * 0.5, y: py, width: pillW, height: pillH), cornerRadius: 11)
            ctx.fill(pill, with: .color(Color(red: 1.0, green: 0.996, blue: 0.985).opacity(0.90)))
            ctx.stroke(pill, with: .color(Color(red: 0.086, green: 0.220, blue: 0.188).opacity(0.14)), lineWidth: 1)
            ctx.draw(Text(tagText).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.14, green: 0.28, blue: 0.23)), at: CGPoint(x: 0, y: py + pillH * 0.5))
        }
    }

    private static func drawChristmasPineTree(in rawCtx: GraphicsContext, stage: Int, energy: Int, timeSec: Double, wind: Double) {
        var ctx = rawCtx
        let growth = min(1.0, max(0.28, Double(energy + 45) / 345.0))
        let sway = CGFloat(wind * 4.0)

        // Sturdy trunk
        let trunkH = CGFloat(38 + growth * 28)
        let trunkW = CGFloat(14 + growth * 12)
        let trunk = Path(roundedRect: CGRect(x: -trunkW * 0.5, y: -trunkH, width: trunkW, height: trunkH + 4), cornerRadius: 4)
        ctx.fill(trunk, with: .linearGradient(Gradient(colors: [hexColor(0x8D5B34), hexColor(0x5C3A1E)]), startPoint: CGPoint(x: -trunkW * 0.5, y: 0), endPoint: CGPoint(x: trunkW * 0.5, y: 0)))

        // Layered pine tiers (2 tiers at Lv.1 -> 5 lush tiers at Lv.6)
        let tierCount = min(5, max(2, stage))
        let totalH = CGFloat(92 + growth * 145)
        let baseW = CGFloat(44 + growth * 68)
        let pineLight = hexColor(0x1E8449)
        let pineMid = hexColor(0x145A32)
        let pineDark = hexColor(0x0E3E23)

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

            ctx.fill(tier, with: .linearGradient(Gradient(colors: [pineLight, pineMid, pineDark]), startPoint: CGPoint(x: xOff, y: topY), endPoint: CGPoint(x: xOff, y: bottomY + 10)))

            // Snow frosting on tips (Lv.2+)
            if stage >= 2 {
                var snow = Path()
                snow.move(to: CGPoint(x: xOff - halfW * 0.92, y: bottomY + 1))
                snow.addQuadCurve(to: CGPoint(x: xOff + halfW * 0.92, y: bottomY + 1), control: CGPoint(x: xOff, y: bottomY + 12))
                ctx.stroke(snow, with: .color(.white.opacity(0.68)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }

            // Warm twinkling fairy lights & glass baubles (Lv.3+)
            if stage >= 3 {
                let bulbs = max(2, 5 - i)
                let colors: [Color] = [hexColor(0xFDE047), hexColor(0xEF4444), hexColor(0x38BDF8), hexColor(0xF472B6)]
                for b in 0..<bulbs {
                    let bf = (CGFloat(b) + 0.5) / CGFloat(bulbs)
                    let bx = xOff - halfW * 0.68 + bf * halfW * 1.36
                    let by = bottomY - 4 + sin(bf * .pi) * 6
                    let pulse = 0.55 + 0.45 * sin(timeSec * 3.6 + Double(i * 3 + b) * 1.3)
                    let col = colors[(i + b) % colors.count]
                    oval(ctx, at: CGPoint(x: bx, y: by), rx: 7.5, ry: 7.5, color: col.opacity(0.24 * pulse))
                    oval(ctx, at: CGPoint(x: bx, y: by), rx: 4.2, ry: 4.2, color: col)
                    oval(ctx, at: CGPoint(x: bx - 1.2, y: by - 1.2), rx: 1.3, ry: 1.3, color: .white.opacity(0.85))
                }
            }
        }

        // Glowing golden 5-point star topper (Lv.4+)
        if stage >= 4 {
            let starY = -trunkH * 0.65 - CGFloat(tierCount - 1) / CGFloat(max(1, tierCount)) * (totalH * 0.72) - (totalH * 0.42) * (1.0 - CGFloat(tierCount - 1) / CGFloat(max(1, tierCount)) * 0.22) - 4
            let pulse = 0.7 + 0.3 * sin(timeSec * 3.0)
            oval(ctx, at: CGPoint(x: sway, y: starY), rx: 22, ry: 22, color: hexColor(0xFDE047).opacity(0.32 * pulse))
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
        // Cute eyes on head segment
        oval(ctx, at: CGPoint(x: baseX + 2.5, y: baseY - 2), rx: 1.6, ry: 1.6, color: .black)
        // Badge pill
        let pill = Path(roundedRect: CGRect(x: baseX - 36, y: baseY - 30 + wiggle * 0.3, width: 68, height: 20), cornerRadius: 10)
        ctx.fill(pill, with: .color(Color(red: 1.0, green: 0.97, blue: 0.96).opacity(0.94)))
        ctx.stroke(pill, with: .color(Color(red: 0.76, green: 0.26, blue: 0.23).opacity(0.45)), lineWidth: 1)
        ctx.draw(Text("错字虫 ×\(count)").font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.76, green: 0.26, blue: 0.23)), at: CGPoint(x: baseX - 2, y: baseY - 20 + wiggle * 0.3))
    }

    private static func drawSmilingPot(_ ctx: GraphicsContext) {
        var potCtx = ctx
        potCtx.translateBy(x: 0, y: -68)
        var pot = Path()
        pot.move(to: CGPoint(x: -90, y: 4))
        pot.addQuadCurve(to: CGPoint(x: -68, y: 86), control: CGPoint(x: -92, y: 68))
        pot.addLine(to: CGPoint(x: 68, y: 86))
        pot.addQuadCurve(to: CGPoint(x: 90, y: 4), control: CGPoint(x: 92, y: 68))
        pot.closeSubpath()
        potCtx.fill(pot, with: .linearGradient(Gradient(colors: [hexColor(0xFDF2DF), hexColor(0xDFB98E)]), startPoint: CGPoint(x: -86, y: 0), endPoint: CGPoint(x: 96, y: 86)))
        let rim = Path(roundedRect: CGRect(x: -98, y: -14, width: 196, height: 26), cornerRadius: 13)
        potCtx.fill(rim, with: .linearGradient(Gradient(colors: [hexColor(0xFFF7E8), hexColor(0xE8C79E)]), startPoint: CGPoint(x: -98, y: -14), endPoint: CGPoint(x: 98, y: 12)))
        let face = hexColor(0x5A3F2D)
        for side in [-1.0, 1.0] {
            oval(potCtx, at: CGPoint(x: side * 26, y: 44), rx: 4.5, ry: 4.5, color: face)
            oval(potCtx, at: CGPoint(x: side * 42, y: 51), rx: 9, ry: 5.5, color: hexColor(0xF4987E).opacity(0.45))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: -10, y: 49))
        smile.addQuadCurve(to: CGPoint(x: 10, y: 49), control: CGPoint(x: 0, y: 60))
        potCtx.stroke(smile, with: .color(face), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        oval(potCtx, at: CGPoint(x: 0, y: -10), rx: 78, ry: 13, color: hexColor(0x7E593E))
        oval(potCtx, at: CGPoint(x: 0, y: -8), rx: 64, ry: 8, color: hexColor(0x684730))
    }

    private static func drawWood(_ context: GraphicsContext, _ branch: LiveBranch, energy: Float) {
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        left.reserveCapacity(8)
        right.reserveCapacity(8)
        for i in 0...7 {
            let t = Float(i) / 7
            let (vertex, angle) = branch.curve.at(t)
            let delta = unit(angle + .pi / 2) * mix(branch.radii.x, branch.radii.y, t)
            let lp = vertex + delta
            let rp = vertex - delta
            left.append(CGPoint(x: CGFloat(lp.x), y: CGFloat(lp.y)))
            right.append(CGPoint(x: CGFloat(rp.x), y: CGFloat(rp.y)))
        }
        let shape = Path { p in p.addLines(left + right.reversed()); p.closeSubpath() }
        let shade = smooth(28, 118, energy) * (branch.depth == 0 ? 1 : 0.72)
        context.fill(shape, with: .color(blendHex(0x3D9C68, 0x765239, shade)))
        if branch.depth <= 1 && branch.radii.x > 3 {
            let edge = Path { $0.addLines(Array(left[1..<7])) }
            context.stroke(edge, with: .color(hexColor(0xFFF8E2).opacity(0.2)),
                           style: StrokeStyle(lineWidth: max(1, CGFloat(branch.radii.x * 0.16)), lineCap: .round))
        }
    }

    private static func drawLeaves(
        _ context: GraphicsContext,
        blueprint: Blueprint,
        live: [LiveBranch?],
        layer: Int,
        tint: UInt32,
        energy: Float,
        wind: Float,
        time: Float
    ) {
        let palette: [UInt32] = [0x19724E, 0x28A16B, 0x52C284]
        let color = blendHex(palette[layer], tint, layer == 1 ? 0.35 : 0.22)
        for leaf in blueprint.leaves where leaf.layer == layer {
            guard let branch = live[leaf.branch] else { continue }
            let opening = smooth(leaf.birth, leaf.birth + 10, energy)
            let alpha = leaf.cotyledon ? 1 - smooth(85, 145, energy) : 1
            guard opening > 0.03, alpha > 0.02 else { continue }
            let (point, angle) = branch.curve.at(leaf.t)
            let flutter = sin(time * 2.6 + leaf.birth) * 0.06 * abs(wind + 0.3)
            var local = context
            local.translateBy(x: CGFloat(point.x), y: CGFloat(point.y))
            local.rotate(by: .radians(Double(angle + leaf.angle + flutter)))
            if !leaf.cotyledon {
                local.scaleBy(x: CGFloat(blueprint.profile.leafLength), y: CGFloat(blueprint.profile.leafWidth))
            }
            let size = CGFloat(leaf.size * opening)
            let outline = Path { path in
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: size * 1.42, y: 0), control1: CGPoint(x: size * 0.38, y: -size * 0.52),
                              control2: CGPoint(x: size * 1.05, y: -size * 0.36))
                path.addCurve(to: .zero, control1: CGPoint(x: size * 1.05, y: size * 0.36),
                              control2: CGPoint(x: size * 0.38, y: size * 0.52))
                path.closeSubpath()
            }
            local.fill(outline, with: .color(color.opacity(Double(alpha))))
            let vein = Path { $0.addLines([CGPoint(x: size * 0.14, y: 0), CGPoint(x: size * 1.08, y: 0)]) }
            local.stroke(vein, with: .color(.white.opacity(Double(alpha) * 72 / 255)), lineWidth: max(0.8, size * 0.06))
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
