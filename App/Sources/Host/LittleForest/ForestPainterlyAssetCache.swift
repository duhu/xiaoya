import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Deterministic Seeded PRNG (LCG matching painterly procedural distribution)

struct ForestSeededRNG: Sendable {
    private var state: UInt32

    init(seed: UInt32) {
        self.state = seed
    }

    mutating func next() -> CGFloat {
        state = state &* 1_664_525 &+ 1_013_904_223
        return CGFloat(state) / 4_294_967_296.0
    }

    mutating func range(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        lo + (hi - lo) * next()
    }

    mutating func pick<T>(_ items: [T]) -> T {
        let idx = min(items.count - 1, Int(next() * CGFloat(items.count)))
        return items[idx]
    }
}

// MARK: - Offscreen Painterly Asset Bundle & Thread-Safe Cache

final class ForestPainterlyAssetCache: ObservableObject, @unchecked Sendable {
    static let shared = ForestPainterlyAssetCache()

    struct MeadowTile: Sendable {
        let worldX: Double
        let worldY: Double
        let worldWidth: Double
        let worldHeight: Double
        let image: CGImage
    }

    struct SceneAssets: Sendable {
        let timeOfDay: ForestTimeOfDay
        let clouds: [CGImage]
        let farMountainStrip: CGImage
        let midMountainStrip: CGImage
        let nearMountainStrip: CGImage
        let meadowTiles: [MeadowTile]
        let foregroundStrip: CGImage
    }

    struct CrownKey: Hashable, Sendable {
        let speciesId: String
        let timeOfDay: ForestTimeOfDay
    }

    /// Bumped on main actor whenever an async scene bake finishes so SwiftUI Canvas redraws.
    @MainActor @Published private(set) var revision: Int = 0

    private let lock = NSLock()
    private var sceneStorage: [ForestTimeOfDay: SceneAssets] = [:]
    private var sceneOrder: [ForestTimeOfDay] = []
    private var bakingTimes: Set<ForestTimeOfDay> = []
    private var crownStorage: [CrownKey: [CGImage]] = [:]
    private var shadowStorage: [ForestTimeOfDay: CGImage] = [:]
    private var cachedPaperGrain: CGImage?
    private let bakeQueue = DispatchQueue(label: "cn.pang.xiaoya.forest.painterly.bake", qos: .userInitiated, attributes: .concurrent)

    private init() {}

    // MARK: - Public Accessors

    func sceneAssets(for tod: ForestTimeOfDay) -> SceneAssets? {
        lock.lock()
        if let existing = sceneStorage[tod] {
            lock.unlock()
            return existing
        }
        let shouldStart = !bakingTimes.contains(tod)
        if shouldStart {
            bakingTimes.insert(tod)
        }
        lock.unlock()

        if shouldStart {
            bakeQueue.async { [weak self] in
                guard let self else { return }
                let built = Self.bakeSceneAssets(timeOfDay: tod)
                self.lock.lock()
                self.sceneStorage[tod] = built
                self.bakingTimes.remove(tod)
                self.sceneOrder.removeAll { $0 == tod }
                self.sceneOrder.append(tod)
                // Keep at most 2 time-of-day scene bundles resident (~30-40 MB ceiling)
                while self.sceneOrder.count > 2 {
                    let evicted = self.sceneOrder.removeFirst()
                    self.sceneStorage.removeValue(forKey: evicted)
                }
                self.lock.unlock()
                Task { @MainActor [weak self] in
                    self?.revision &+= 1
                }
            }
        }
        return nil
    }

    /// Release large courtyard meadow tiles when Little Forest window closes, while keeping
    /// compact tree crown sprites cached for the live desktop potted tree widget.
    func releaseCourtyardTiles() {
        lock.lock()
        sceneStorage.removeAll()
        sceneOrder.removeAll()
        lock.unlock()
    }

    func paperGrain() -> CGImage {
        lock.lock()
        if let cached = cachedPaperGrain {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let built = Self.bakePaperGrain()
        lock.lock()
        cachedPaperGrain = built
        lock.unlock()
        return built
    }

    func dappledShadow(for tod: ForestTimeOfDay) -> CGImage {
        lock.lock()
        if let cached = shadowStorage[tod] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let built = Self.bakeDappledShadow(timeOfDay: tod)
        lock.lock()
        shadowStorage[tod] = built
        lock.unlock()
        return built
    }

    /// 8 gouache crown cluster sprites (4 sunlight exposure levels x 2 organic variants).
    func crownSprites(speciesId: String, timeOfDay: ForestTimeOfDay) -> [CGImage] {
        let key = CrownKey(speciesId: speciesId, timeOfDay: timeOfDay)
        lock.lock()
        if let cached = crownStorage[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let built = Self.bakeCrownAtlas(speciesId: speciesId, timeOfDay: timeOfDay)
        lock.lock()
        crownStorage[key] = built
        // Cap species-timeOfDay atlases cleanly
        if crownStorage.count > 24 {
            let removable = crownStorage.keys.filter { $0.timeOfDay != timeOfDay }
            for k in removable.prefix(8) {
                crownStorage.removeValue(forKey: k)
            }
        }
        lock.unlock()
        return built
    }

    // MARK: - Terrain Contour Helpers (Shared between Meadow Bake & Live Canvas)

    static func horizonWaveY(worldX: Double) -> Double {
        412.0 + 7.5 * sin(worldX / 460.0 - 1.1) + 3.2 * sin(worldX / 190.0 + 0.5)
    }

    /// Center X of the Zone 4 meadow brook as a graceful perspective S-curve emerging from the distant valley.
    static func streamCenterX(worldY: Double) -> Double {
        let t = max(0, min(1, (worldY - 410.0) / 550.0))
        return 2334.0 + sin(t * 3.35 - 0.75) * 46.0 - (1.0 - t) * 18.0
    }

    static func streamHalfWidth(worldY: Double) -> Double {
        let t = max(0, min(1, (worldY - 410.0) / 550.0))
        return 5.5 + t * 11.0 + t * t * 30.0 + sin(t * 5.2) * 1.8 * t
    }

    // MARK: - CoreGraphics Drawing Primitives (Top-Left Origin)

    private static let colorSpace = CGColorSpaceCreateDeviceRGB()

    private static func makeFlippedContext(pixelWidth: Int, pixelHeight: Int) -> CGContext? {
        guard let ctx = CGContext(
            data: nil,
            width: max(1, pixelWidth),
            height: max(1, pixelHeight),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.translateBy(x: 0, y: CGFloat(pixelHeight))
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    private static func fillEllipse(
        _ ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        rx: CGFloat,
        ry: CGFloat,
        color: CGColor,
        angle: CGFloat = 0
    ) {
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        if angle != 0 {
            ctx.rotate(by: angle)
        }
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
        ctx.restoreGState()
    }

    private static func drawLinearGradient(
        _ ctx: CGContext,
        in rect: CGRect,
        stops: [(CGFloat, ForestRGBA)],
        start: CGPoint,
        end: CGPoint
    ) {
        let colors = stops.map { $0.1.cgColor } as CFArray
        let locs = stops.map { $0.0 }
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locs) else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private static func drawSoftRadialClearing(
        _ ctx: CGContext,
        centerX: CGFloat,
        centerY: CGFloat,
        rx: CGFloat,
        ry: CGFloat,
        color: ForestRGBA
    ) {
        let stops: [CGFloat] = [0.0, 0.52, 1.0]
        let colors = [
            color.cgColor,
            color.withAlpha(color.a * 0.48).cgColor,
            color.withAlpha(0.0).cgColor,
        ] as CFArray
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: stops) else { return }
        ctx.saveGState()
        ctx.translateBy(x: centerX, y: centerY)
        ctx.scaleBy(x: rx, y: ry)
        ctx.drawRadialGradient(
            grad,
            startCenter: .zero,
            startRadius: 0,
            endCenter: .zero,
            endRadius: 1.0,
            options: []
        )
        ctx.restoreGState()
    }

    private static func drawPointedDab(
        _ ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        len: CGFloat,
        w: CGFloat,
        angle: CGFloat,
        color: CGColor
    ) {
        let dx = cos(angle) * len
        let dy = sin(angle) * len
        let px = -sin(angle) * w
        let py = cos(angle) * w
        ctx.setFillColor(color)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x - dx, y: y - dy))
        ctx.addQuadCurve(to: CGPoint(x: x + dx, y: y + dy), control: CGPoint(x: x + px * 1.65, y: y + py * 1.65))
        ctx.addQuadCurve(to: CGPoint(x: x - dx, y: y - dy), control: CGPoint(x: x - px * 1.65, y: y - py * 1.65))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawGrassBlade(
        _ ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        h: CGFloat,
        w: CGFloat,
        tiltFactor: CGFloat,
        color: CGColor
    ) {
        let tilt = h * tiltFactor
        ctx.setFillColor(color)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x - w, y: y))
        ctx.addQuadCurve(to: CGPoint(x: x + tilt, y: y - h), control: CGPoint(x: x + tilt * 0.28, y: y - h * 0.66))
        ctx.addLine(to: CGPoint(x: x + w * 0.56, y: y))
        ctx.closePath()
        ctx.fillPath()
    }

    private static func drawWildflower(
        _ ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        s: CGFloat,
        rng: inout ForestSeededRNG,
        palette: ForestPainterlyPalette
    ) {
        let height = s * rng.range(9, 16)
        let lean = height * rng.range(-0.26, 0.32)
        let u = x + lean
        let v = y - height
        let petalCol = rng.pick(palette.wildflowerPetals)
        ctx.setStrokeColor(palette.wildflowerStem.cgColor)
        ctx.setLineWidth(max(0.6, s * 0.76))
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: u, y: v))
        ctx.strokePath()

        let leaf = palette.wildflowerLeaf.cgColor
        drawPointedDab(ctx, x: x + lean * 0.36 - 2 * s, y: y - height * 0.44, len: s * 3.4, w: s * 1.6, angle: 0.6, color: leaf)
        drawPointedDab(ctx, x: x + lean * 0.22 + 2 * s, y: y - height * 0.30, len: s * 3.0, w: s * 1.5, angle: -0.55, color: leaf)
        let petalCount = rng.pick([5, 6, 7])
        let baseAngle = rng.range(0, .pi * 2)
        let cgPetal = petalCol.cgColor
        for i in 0..<petalCount {
            let a = CGFloat(i) / CGFloat(petalCount) * .pi * 2 + baseAngle
            fillEllipse(ctx, x: u + cos(a) * s * 1.85, y: v + sin(a) * s * 1.22, rx: 1.72 * s, ry: 0.94 * s, color: cgPetal, angle: a)
        }
        let centerCol = (petalCount == 6) ? palette.wildflowerCenterWarm : palette.wildflowerCenter
        fillEllipse(ctx, x: u, y: v, rx: s * 1.25, ry: s * 0.95, color: centerCol.cgColor)
    }

    private static func drawDistantWoodCluster(
        _ ctx: CGContext,
        x: CGFloat,
        y: CGFloat,
        s: CGFloat,
        tones: [CGColor],
        rng: inout ForestSeededRNG
    ) {
        let baseTone = rng.pick(tones)
        fillEllipse(ctx, x: x, y: y, rx: s * 1.1, ry: s * 0.86, color: baseTone)
        for _ in 0..<11 {
            let u = rng.range(-1, 1)
            let v = rng.range(0.25, 1.08) * sqrt(max(0.01, 1 - u * u))
            let hue = v > 0.68 ? rng.pick(tones) : baseTone
            fillEllipse(ctx, x: x + s * u, y: y - s * v, rx: s * rng.range(0.20, 0.50), ry: s * rng.range(0.22, 0.50), color: hue)
            for _ in 0..<10 {
                fillEllipse(
                    ctx,
                    x: x + s * (u + rng.range(-0.42, 0.38)),
                    y: y - s * (v + rng.range(-0.40, 0.44)),
                    rx: s * rng.range(0.05, 0.14),
                    ry: s * rng.range(0.06, 0.16),
                    color: hue
                )
            }
        }
    }

    // MARK: - Scene Baking

    private static func bakeSceneAssets(timeOfDay: ForestTimeOfDay) -> SceneAssets {
        let palette = ForestPainterlyPalette.forTimeOfDay(timeOfDay)
        let clouds = (0..<6).map { idx in
            bakeCloudSprite(seed: UInt32(3184 + idx * 719), palette: palette)
        }
        let farStrip = bakeMountainStrip(
            width: 1800,
            height: 260,
            baseY: 162,
            amp: 78,
            ridgeSeed: 4.0,
            rngSeed: 1021,
            colors: palette.farMountain,
            woodTones: nil,
            includeCottage: true,
            palette: palette
        )
        let midStrip = bakeMountainStrip(
            width: 1800,
            height: 240,
            baseY: 158,
            amp: 60,
            ridgeSeed: 1.73,
            rngSeed: 2053,
            colors: palette.midMountain,
            woodTones: palette.farWoodTones,
            includeCottage: false,
            palette: palette
        )
        let nearStrip = bakeNearHillAndWoodsStrip(width: 1800, height: 220, palette: palette)

        // Single seamless panoramic meadow texture spanning x = -600 .. 4680 (5280x750 across all 5 zones, zero seams)
        let panoTile = MeadowTile(
            worldX: -600,
            worldY: 390,
            worldWidth: 5280,
            worldHeight: 750,
            image: bakeMeadowTile(
                worldX: -600,
                worldY: 390,
                worldWidth: 5280,
                worldHeight: 750,
                tileIndex: 0,
                palette: palette
            )
        )
        let tiles: [MeadowTile] = [panoTile]

        let fgStrip = bakeForegroundGrassStrip(palette: palette)

        return SceneAssets(
            timeOfDay: timeOfDay,
            clouds: clouds,
            farMountainStrip: farStrip,
            midMountainStrip: midStrip,
            nearMountainStrip: nearStrip,
            meadowTiles: tiles,
            foregroundStrip: fgStrip
        )
    }

    /// Painterly cumulus cloud sprite built from 27 depth-sorted lobes, broken sunlit edges,
    /// warm-to-cool vertical gradient, and 120 horizontal wispy brush streaks.
    private static func bakeCloudSprite(seed: UInt32, palette: ForestPainterlyPalette) -> CGImage {
        let pw = 360
        let ph = 180
        guard let ctx = makeFlippedContext(pixelWidth: pw, pixelHeight: ph) else {
            return fallbackImage()
        }
        var rng = ForestSeededRNG(seed: seed)
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(pw) * 0.5, y: CGFloat(ph) * 0.72)
        ctx.scaleBy(x: CGFloat(pw) * 0.31, y: CGFloat(ph) * 0.62)

        var lobes: [(CGFloat, CGFloat, CGFloat)] = []
        lobes.reserveCapacity(27)
        for _ in 0..<27 {
            let u = rng.range(-1.0, 1.0)
            let v = (1.0 - u * u) * rng.range(0.48, 1.0)
            let size = rng.range(0.10, 0.24)
            lobes.append((u, v, size))
        }
        lobes.sort { $0.1 > $1.1 }

        let hlColor = palette.cloudHighlight.cgColor
        let gradColors = palette.cloudGradient.map { $0.1.cgColor } as CFArray
        let gradLocs = palette.cloudGradient.map { $0.0 }
        let cloudGrad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: gradLocs)

        for (u, v, size) in lobes {
            let top = -v * 0.78
            for _ in 0..<18 {
                let a = rng.range(0, .pi * 2)
                let rad = rng.range(0.30, 1.0)
                let s = size * rng.range(0.16, 0.60)
                fillEllipse(
                    ctx,
                    x: u + cos(a) * size * rad,
                    y: top + sin(a) * size * rad * 1.55,
                    rx: s,
                    ry: s * 1.60,
                    color: hlColor
                )
            }
            let rx = size * 1.25
            let ry = -top * 0.52 + size * 1.48
            let cy = top * 0.59
            ctx.saveGState()
            let lobeRect = CGRect(x: u - rx, y: cy - ry, width: rx * 2, height: ry * 2)
            ctx.addEllipse(in: lobeRect)
            ctx.clip()
            if let cloudGrad {
                ctx.drawLinearGradient(
                    cloudGrad,
                    start: CGPoint(x: 0, y: top - size),
                    end: CGPoint(x: 0, y: 0.14),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()
        }

        let wispColors = palette.cloudWisps.map { $0.withAlpha($0.a * 0.55).cgColor }
        for _ in 0..<58 {
            let u = rng.range(-0.92, 0.92)
            let edgeFade = max(0.25, 1.0 - abs(u) * 0.65)
            fillEllipse(
                ctx,
                x: u,
                y: rng.range(-0.08, 0.12),
                rx: rng.range(0.06, 0.22) * edgeFade,
                ry: rng.range(0.016, 0.048),
                color: rng.pick(wispColors)
            )
        }
        ctx.restoreGState()
        return ctx.makeImage() ?? fallbackImage()
    }

    /// Panoramic organic mountain ridge with vertical atmospheric haze gradient.
    private static func bakeMountainStrip(
        width: Int,
        height: Int,
        baseY: CGFloat,
        amp: CGFloat,
        ridgeSeed: CGFloat,
        rngSeed: UInt32,
        colors: (ForestRGBA, ForestRGBA),
        woodTones: [ForestRGBA]?,
        includeCottage: Bool,
        palette: ForestPainterlyPalette
    ) -> CGImage {
        guard let ctx = makeFlippedContext(pixelWidth: width, pixelHeight: height) else {
            return fallbackImage()
        }
        var rng = ForestSeededRNG(seed: rngSeed)
        let w = CGFloat(width)
        let h = CGFloat(height)

        var points: [CGPoint] = []
        points.reserveCapacity(width / 3 + 4)
        var drift: CGFloat = 0
        var x: CGFloat = 0
        while x <= w + 4 {
            let t = x / w
            drift = drift * 0.91 + rng.range(-1.5, 1.5)
            // Seamless periodic frequencies + gentle elevation envelope
            let a = t * .pi * 4.0 + ridgeSeed
            let k = sin(a) * 0.34 + sin(a * 2.0 + 0.7) * 0.16 + sin(a * 4.0 + 1.3) * 0.075 + sin(a * 9.0 + 0.2) * 0.032
            let y = baseY + amp * (k - 0.18 * cos(t * .pi * 2.0)) + drift
            points.append(CGPoint(x: x, y: y))
            x += 3
        }

        ctx.saveGState()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: h))
        for p in points {
            ctx.addLine(to: p)
        }
        ctx.addLine(to: CGPoint(x: w, y: h))
        ctx.closePath()
        ctx.clip()

        let gradColors = [colors.0.cgColor, colors.1.cgColor] as CFArray
        let gradLocs: [CGFloat] = [0.0, 1.0]
        if let grad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: gradLocs) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: baseY - amp),
                end: CGPoint(x: 0, y: h),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        // Tiny nostalgic distant hillside cottage on far ridge (continuity with existing Little Forest)
        if includeCottage, points.count > 120 {
            let cotIdx = Int(CGFloat(points.count) * 0.34)
            let anchor = points[cotIdx]
            let cx = anchor.x
            let cy = anchor.y + 4
            ctx.setFillColor(palette.cottageWall.cgColor)
            ctx.fill(CGRect(x: cx - 10, y: cy - 11, width: 20, height: 13))
            ctx.setFillColor(palette.cottageRoof.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx - 13, y: cy - 10))
            ctx.addLine(to: CGPoint(x: cx, y: cy - 20))
            ctx.addLine(to: CGPoint(x: cx + 13, y: cy - 10))
            ctx.closePath()
            ctx.fillPath()
            if palette.timeOfDay.isLanternLit {
                ctx.setFillColor(ForestRGBA(hex: 0xFFE88A, alpha: 0.95).cgColor)
                ctx.fill(CGRect(x: cx - 3, y: cy - 7, width: 5, height: 5))
            }
        }

        if let woodTones {
            let cgTones = woodTones.map(\.cgColor)
            var wx: CGFloat = 0
            while wx < w {
                let wy = h - 22 + 10 * sin(wx / w * .pi * 6.0)
                drawDistantWoodCluster(ctx, x: wx, y: wy, s: rng.range(7, 19), tones: cgTones, rng: &rng)
                wx += rng.range(6, 15)
            }
        }

        return ctx.makeImage() ?? fallbackImage()
    }

    /// Near atmospheric mountain ridge + layered sunlit rolling hills + painterly woods.
    private static func bakeNearHillAndWoodsStrip(width: Int, height: Int, palette: ForestPainterlyPalette) -> CGImage {
        guard let ctx = makeFlippedContext(pixelWidth: width, pixelHeight: height) else {
            return fallbackImage()
        }
        var rng = ForestSeededRNG(seed: 4409)
        let w = CGFloat(width)
        let h = CGFloat(height)

        // Near atmospheric mountain
        ctx.saveGState()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 0, y: h))
        var drift: CGFloat = 0
        var x: CGFloat = 0
        while x <= w + 4 {
            let t = x / w
            drift = drift * 0.90 + rng.range(-1.3, 1.3)
            let a = t * .pi * 4.0 + 6.0
            let k = sin(a) * 0.34 + sin(a * 2.0 + 0.4) * 0.15 + sin(a * 4.0 + 1.1) * 0.07
            let y = 112 + 48 * k + drift
            ctx.addLine(to: CGPoint(x: x, y: y))
            x += 3
        }
        ctx.addLine(to: CGPoint(x: w, y: h))
        ctx.closePath()
        ctx.clip()
        let mColors = [palette.nearMountain.0.cgColor, palette.nearMountain.1.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: mColors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 60), end: CGPoint(x: 0, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.restoreGState()

        // Two gentle sunlit mid-ground hill bands
        for layerIdx in 0..<2 {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 0, y: h))
            var hx: CGFloat = 0
            while hx <= w + 4 {
                let t = hx / w
                let base: CGFloat = layerIdx == 0 ? 156 : 176
                let wave = layerIdx == 0
                    ? 16 * sin(t * .pi * 4.0 + 2.0) + 6 * sin(t * .pi * 8.0)
                    : 14 * cos(t * .pi * 6.0 + 0.6) + 5 * sin(t * .pi * 10.0)
                ctx.addLine(to: CGPoint(x: hx, y: base + wave))
                hx += 4
            }
            ctx.addLine(to: CGPoint(x: w, y: h))
            ctx.closePath()
            ctx.setFillColor(layerIdx == 0 ? palette.midHillTones.0.cgColor : palette.midHillTones.1.cgColor)
            ctx.fillPath()
        }

        // Lush mid-ground wood clusters nestled along the hills
        let midWoods = palette.midWoodTones.map(\.cgColor)
        for _ in 0..<110 {
            let wx = rng.range(0, w)
            let t = wx / w
            if sin(t * .pi * 14.0 + 0.4) > -0.45 {
                let wy = 186 + 11 * cos(t * .pi * 6.0) + rng.range(-6, 10)
                drawDistantWoodCluster(ctx, x: wx, y: wy, s: rng.range(8, 23), tones: midWoods, rng: &rng)
            }
        }

        // Soft luminous horizon mist along the base
        drawLinearGradient(
            ctx,
            in: CGRect(x: 0, y: h - 42, width: w, height: 42),
            stops: [(0.0, palette.mistTint.withAlpha(0)), (0.65, palette.mistTint), (1.0, palette.mistTint.withAlpha(0))],
            start: CGPoint(x: 0, y: h - 42),
            end: CGPoint(x: 0, y: h)
        )

        return ctx.makeImage() ?? fallbackImage()
    }

    /// World-space gouache meadow tile with seamless cross-tile contours, brushwork,
    /// perspective grass blades, sunlit orchard hill, Zone 4 brook, and clustered wildflowers.
    private static func bakeMeadowTile(
        worldX: Double,
        worldY: Double,
        worldWidth: Double,
        worldHeight: Double,
        tileIndex: Int,
        palette: ForestPainterlyPalette
    ) -> CGImage {
        let scale: CGFloat = 1.25
        let pw = Int((CGFloat(worldWidth) * scale).rounded())
        let ph = Int((CGFloat(worldHeight) * scale).rounded())
        guard let ctx = makeFlippedContext(pixelWidth: pw, pixelHeight: ph) else {
            return fallbackImage()
        }
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: CGFloat(-worldX), y: CGFloat(-worldY))

        let minX = worldX
        let maxX = worldX + worldWidth
        let bottomY = worldY + worldHeight

        // 1. Undulating horizon silhouette filled with 5-stop sunlit meadow gradient
        ctx.saveGState()
        ctx.beginPath()
        ctx.move(to: CGPoint(x: minX - 4, y: bottomY))
        var sx = minX - 4
        while sx <= maxX + 4 {
            ctx.addLine(to: CGPoint(x: sx, y: horizonWaveY(worldX: sx)))
            sx += 4
        }
        ctx.addLine(to: CGPoint(x: maxX + 4, y: bottomY))
        ctx.closePath()
        ctx.clip()

        drawLinearGradient(
            ctx,
            in: CGRect(x: minX - 4, y: worldY, width: worldWidth + 8, height: worldHeight),
            stops: palette.meadowGradient,
            start: CGPoint(x: 0, y: 410),
            end: CGPoint(x: 0, y: 980)
        )

        // 2. Feathered radial sunlit clearings (seamless across tile boundaries, zero hard oval edges)
        let sunBase = palette.meadowBrushStrokes[0].withAlpha(palette.timeOfDay == .night ? 0.11 : 0.24)
        let orchardWarm = ForestRGBA(hex: 0xF1F68E, alpha: palette.timeOfDay == .night ? 0.06 : 0.18)
        let clearings: [(CGFloat, CGFloat, CGFloat, CGFloat, ForestRGBA)] = [
            (470, 645, 390, 195, sunBase),
            (1790, 610, 480, 235, orchardWarm),
            (2760, 635, 460, 225, sunBase),
            (3600, 620, 440, 220, orchardWarm),
        ]
        for (cx, cy, rx, ry, col) in clearings {
            if Double(cx + rx) > minX - 10 && Double(cx - rx) < maxX + 10 {
                drawSoftRadialClearing(ctx, centerX: cx, centerY: cy, rx: rx, ry: ry, color: col)
            }
        }

        // 3. Broad washes carry the light across the grass. Keep short marks off the path.
        let pathY: CGFloat = 670
        let widthFactor = max(1.0, worldWidth / 720.0)
        var rng = ForestSeededRNG(seed: UInt32(8191 + tileIndex * 1307))
        for _ in 0..<Int(22 * widthFactor) {
            let x = rng.range(minX, maxX)
            let y = rng.range(worldY, bottomY)
            let tint = rng.pick(palette.meadowBrushStrokes)
            drawSoftRadialClearing(
                ctx, centerX: x, centerY: y, rx: rng.range(100, 275), ry: rng.range(26, 84),
                color: tint.withAlpha(tint.a * 0.64)
            )
        }
        let brushColors = palette.meadowBrushStrokes.map { $0.withAlpha($0.a * 0.46).cgColor }
        for _ in 0..<Int(115 * widthFactor) {
            let x = rng.range(minX, maxX)
            let y = rng.range(worldY, bottomY)
            if abs(y - pathY) < 90 { continue }
            drawPointedDab(
                ctx, x: x, y: y, len: rng.range(12, 46), w: rng.range(1.8, 5.4),
                angle: 0.045 * sin(x / 240), color: rng.pick(brushColors)
            )
        }

        // 4. The brook sits above the washes and below the grasses on its banks.
        if maxX > 2180 && minX < 2520 {
            bakeMeadowBrook(in: ctx, palette: palette)
        }

        // 5. Group blades into tufts and taper their density toward the path.
        let bladeColors = palette.meadowGrassBlades.map { $0.withAlpha($0.a * 0.58).cgColor }
        for _ in 0..<Int(180 * widthFactor) {
            let x = rng.range(minX, maxX)
            let y = rng.range(468, bottomY)
            let pathDistance = abs(y - pathY)
            guard rng.range(50, 160) < pathDistance,
                  !isInsideStreamWater(x: x, y: y), !isInsidePlazaStone(x: x, y: y),
                  !isNearMajorProp(x: x, y: y) else { continue }
            let depth = (y - 410) / 550
            let h = (4 + 9 * depth) * rng.range(0.65, 1.1)
            let color = rng.pick(bladeColors)
            for side in [-1.0, 0.0, 1.0] {
                drawGrassBlade(
                    ctx, x: x + side * h * 0.22, y: y,
                    h: h * (side == 0 ? 1 : 0.68), w: h * 0.16,
                    tiltFactor: side * 0.46 + rng.range(-0.08, 0.22), color: color
                )
            }
        }

        // 6. Anchor flowers in world space, concentrating them along the brook and in 晴空花原.
        let flowerBeds: [(x: CGFloat, y: CGFloat, count: Int)] = [
            (108, 806, 3), (420, 887, 4), (676, 523, 3), (768, 802, 3),
            (970, 914, 3), (1395, 866, 4), (1640, 920, 3), (2040, 804, 3),
            (2220, 530, 3), (2288, 844, 5), (2440, 788, 3), (2460, 910, 5),
            (2560, 872, 3), (2604, 558, 3), (2840, 893, 5), (2960, 828, 4),
            (3085, 566, 3), (3150, 918, 3), (3410, 832, 3), (3790, 884, 4),
        ]
        ctx.setAlpha(palette.timeOfDay == .night ? 0.55 : 0.90)
        for bed in flowerBeds {
            let scale = rng.range(1.25, 1.58) * (bed.y < 600 ? 0.76 : 1.0)
            drawSoftRadialClearing(
                ctx, centerX: bed.x, centerY: bed.y, rx: CGFloat(bed.count) * 7 * scale, ry: 8 * scale,
                color: palette.groundShadow
            )
            for i in 0..<bed.count {
                let offset = CGFloat(i) - CGFloat(bed.count - 1) / 2
                let x = bed.x + offset * 9 * scale + rng.range(-2, 2)
                let y = bed.y + (i.isMultiple(of: 2) ? -3 : 3) * scale + rng.range(-3, 3)
                drawWildflower(ctx, x: x, y: y, s: scale * rng.range(0.88, 1.2), rng: &rng, palette: palette)
            }
        }

        ctx.restoreGState()
        return ctx.makeImage() ?? fallbackImage()
    }

    private static func bakeMeadowBrook(in ctx: CGContext, palette: ForestPainterlyPalette) {
        let minY: Double = 408
        let maxY: Double = 1140
        let steps = 44

        func traceBand(extraWidth: Double) -> CGPath {
            let path = CGMutablePath()
            var leftPts: [CGPoint] = []
            var rightPts: [CGPoint] = []
            leftPts.reserveCapacity(steps + 1)
            rightPts.reserveCapacity(steps + 1)
            for i in 0...steps {
                let y = minY + (maxY - minY) * Double(i) / Double(steps)
                let cx = streamCenterX(worldY: y)
                let hw = streamHalfWidth(worldY: y) + extraWidth
                leftPts.append(CGPoint(x: cx - hw, y: y))
                rightPts.append(CGPoint(x: cx + hw, y: y))
            }
            path.move(to: leftPts[0])
            for p in leftPts.dropFirst() { path.addLine(to: p) }
            for p in rightPts.reversed() { path.addLine(to: p) }
            path.closeSubpath()
            return path
        }

        // Sandy pebble bank rim (perspective-tapered)
        ctx.saveGState()
        ctx.addPath(traceBand(extraWidth: 8.5))
        ctx.setFillColor(palette.streamBankFill.withAlpha(0.84).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Translucent brook water gradient
        ctx.saveGState()
        ctx.addPath(traceBand(extraWidth: 0))
        ctx.clip()
        drawLinearGradient(
            ctx,
            in: CGRect(x: 2180, y: minY, width: 340, height: maxY - minY),
            stops: [(0.0, palette.streamWaterTop), (1.0, palette.streamWaterBot)],
            start: CGPoint(x: 2320, y: minY),
            end: CGPoint(x: 2320, y: maxY)
        )
        ctx.restoreGState()

        // Soft sunlit horizon haze blending BOTH sandy banks and stream top gently into the distant meadow horizon
        ctx.saveGState()
        ctx.addPath(traceBand(extraWidth: 10))
        ctx.clip()
        let topGrass = palette.meadowGradient[0].1
        drawLinearGradient(
            ctx,
            in: CGRect(x: 2180, y: minY, width: 340, height: 64),
            stops: [(0.0, topGrass.withAlpha(0.98)), (0.50, topGrass.withAlpha(0.55)), (1.0, topGrass.withAlpha(0.0))],
            start: CGPoint(x: 2320, y: minY),
            end: CGPoint(x: 2320, y: minY + 64)
        )
        ctx.restoreGState()

        // Perspective-scaled shoreline pebbles & bank grass reeds
        var prng = ForestSeededRNG(seed: 5517)
        let pebbleCol = palette.pondPebble.cgColor
        let reedCol = palette.meadowGrassBlades[min(2, palette.meadowGrassBlades.count - 1)].cgColor
        for i in 0..<28 {
            let t = Double(i) / 27.0
            let y = 448.0 + t * 520.0 + Double(prng.range(-6, 6))
            let side: Double = i.isMultiple(of: 2) ? -1 : 1
            let cx = streamCenterX(worldY: y) + side * (streamHalfWidth(worldY: y) + Double(prng.range(2, 7)))
            let pScale = CGFloat(0.45 + t * 0.85)
            fillEllipse(ctx, x: CGFloat(cx), y: CGFloat(y), rx: prng.range(4.0, 8.2) * pScale, ry: prng.range(2.2, 4.4) * pScale, color: pebbleCol)
            if i.isMultiple(of: 3) {
                for b in -1...1 {
                    drawGrassBlade(
                        ctx,
                        x: CGFloat(cx + Double(b) * 3.0),
                        y: CGFloat(y + 2),
                        h: prng.range(7, 14) * pScale,
                        w: 1.5 * pScale,
                        tiltFactor: CGFloat(side * 0.25) + prng.range(-0.2, 0.2),
                        color: reedCol
                    )
                }
            }
        }
    }

    private static func isInsideStreamWater(x: Double, y: Double) -> Bool {
        guard x > 2200 && x < 2480 && y > 405 else { return false }
        let cx = streamCenterX(worldY: y)
        let hw = streamHalfWidth(worldY: y) + 4.5
        return abs(x - cx) < hw
    }

    private static func isInsidePlazaStone(x: Double, y: Double) -> Bool {
        let dx = (x - 1120.0) / 188.0
        let dy = (y - 665.0) / 102.0
        return (dx * dx + dy * dy) < 1.0
    }

    private static func isNearMajorProp(x: Double, y: Double) -> Bool {
        // Lotus pond
        if hypot((x - 1235.0) / 102.0, (y - 835.0) / 44.0) < 1.0 { return true }
        // Doghouse
        if hypot((x - 345.0) / 105.0, (y - 525.0) / 60.0) < 1.0 { return true }
        // Picnic mat
        if hypot((x - 1045.0) / 72.0, (y - 848.0) / 36.0) < 1.0 { return true }
        // Zone 5 pavilion plinth & stone patio
        if hypot((x - 3580.0) / 145.0, (y - 575.0) / 76.0) < 1.0 { return true }
        return false
    }

    /// Bottom-edge framing foreground grass strip, gently lower in the middle so bottom HUD controls stay clear.
    private static func bakeForegroundGrassStrip(palette: ForestPainterlyPalette) -> CGImage {
        let pw = 1600
        let ph = 72
        guard let ctx = makeFlippedContext(pixelWidth: pw, pixelHeight: ph) else {
            return fallbackImage()
        }
        var rng = ForestSeededRNG(seed: 78)
        let w = CGFloat(pw)
        let h = CGFloat(ph)
        let blades = palette.foregroundGrassBlades.map(\.cgColor)

        for _ in 0..<720 {
            let x = rng.range(0, w)
            let edgeFactor = abs(x / w - 0.5) * 2
            let heightScale = edgeFactor * edgeFactor
            let bh = rng.range(18, 52) * heightScale
            let bw = rng.range(1.6, 4.2) * (0.6 + 0.4 * heightScale)
            let y = h + rng.range(0, 8)
            drawGrassBlade(ctx, x: x, y: y, h: bh, w: bw, tiltFactor: rng.range(-0.55, 0.72), color: rng.pick(blades))
        }

        // Delicate foreground daisies along the far left/right corners only
        ctx.setAlpha(palette.timeOfDay == .night ? 0.55 : 0.95)
        for anchor in [w * 0.06, w * 0.91] {
            for i in -1...1 {
                drawWildflower(ctx, x: anchor + CGFloat(i) * 21, y: h, s: rng.range(1.45, 2.1), rng: &rng, palette: palette)
            }
        }

        return ctx.makeImage() ?? fallbackImage()
    }

    /// Seamless 180x180 subtle paper texture (alpha 0..10/255) for warm storybook finish.
    private static func bakePaperGrain() -> CGImage {
        let dim = 180
        var bytes = [UInt8](repeating: 0, count: dim * dim * 4)
        var rng = ForestSeededRNG(seed: 27)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let bright: UInt8 = rng.next() < 0.5 ? 0 : 255
            let alpha = UInt8(min(11, Int(rng.next() * 11.0)))
            // Premultiplied RGBA
            let premul: UInt8 = bright == 255 ? alpha : 0
            bytes[i] = premul
            bytes[i + 1] = premul
            bytes[i + 2] = premul
            bytes[i + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let img = CGImage(
                width: dim,
                height: dim,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: dim * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              )
        else {
            return fallbackImage()
        }
        return img
    }

    /// Soft translucent dappled sunlight shadow (feathered radial base + airy leaf-dapple strokes + sunlit pinholes).
    private static func bakeDappledShadow(timeOfDay: ForestTimeOfDay) -> CGImage {
        let pw = 520
        let ph = 140
        guard let ctx = makeFlippedContext(pixelWidth: pw, pixelHeight: ph) else {
            return fallbackImage()
        }
        let palette = ForestPainterlyPalette.forTimeOfDay(timeOfDay)
        var rng = ForestSeededRNG(seed: 507)
        let cx = CGFloat(pw) * 0.5
        let cy = CGFloat(ph) * 0.52

        // 1. Soft feathered radial shadow base (never saturates to an opaque ink puddle)
        let baseAlpha = min(0.32, palette.dappledShadowAlpha * 0.62)
        drawSoftRadialClearing(
            ctx,
            centerX: cx,
            centerY: cy,
            rx: 215,
            ry: 50,
            color: palette.dappledShadowTint.withAlpha(baseAlpha)
        )

        // 2. Subtle layered foliage shadow flecks (very low alpha per stroke so translucency is preserved)
        let leafCol = palette.dappledShadowTint.withAlpha(0.032).cgColor
        for _ in 0..<520 {
            let a = rng.range(0, .pi * 2)
            let d = sqrt(rng.next())
            if d > 0.72 && rng.next() < 0.42 { continue }
            let x = cx + cos(a) * d * 192
            let y = cy + sin(a) * d * 42
            fillEllipse(
                ctx,
                x: x,
                y: y,
                rx: rng.range(5.0, 22.0),
                ry: rng.range(1.6, 5.2),
                color: leafCol,
                angle: 0.04
            )
        }

        // 3. Carve soft sunlit dappled light pinholes filtering through canopy leaves
        ctx.saveGState()
        ctx.setBlendMode(.destinationOut)
        let holeCol = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.24)
        for _ in 0..<95 {
            let a = rng.range(0, .pi * 2)
            let d = rng.range(0.18, 0.85)
            let x = cx + cos(a) * d * 172
            let y = cy + sin(a) * d * 34
            fillEllipse(ctx, x: x, y: y, rx: rng.range(4.0, 12.0), ry: rng.range(1.4, 3.6), color: holeCol)
        }
        ctx.restoreGState()

        return ctx.makeImage() ?? fallbackImage()
    }

    /// Bake 8 painterly foliage cluster sprites (4 exposure levels x 2 organic variants) for a species.
    private static func bakeCrownAtlas(speciesId: String, timeOfDay: ForestTimeOfDay) -> [CGImage] {
        let ramp = ForestPainterlyPalette.foliageRamp(speciesId: speciesId, timeOfDay: timeOfDay).map(\.cgColor)
        let speciesHash = UInt32(speciesId.utf8.reduce(203) { ($0 &* 31) &+ UInt32($1) })
        var sprites: [CGImage] = []
        sprites.reserveCapacity(8)
        for exposure in 0..<4 {
            for variant in 0..<2 {
                let seed = speciesHash &+ UInt32(exposure * 997 + variant * 353)
                sprites.append(bakeSingleCrownSprite(exposure: CGFloat(exposure), ramp: ramp, seed: seed))
            }
        }
        return sprites
    }

    private static func bakeSingleCrownSprite(exposure: CGFloat, ramp: [CGColor], seed: UInt32) -> CGImage {
        let dim = 168
        let radius: CGFloat = 46
        guard let ctx = makeFlippedContext(pixelWidth: dim, pixelHeight: dim) else {
            return fallbackImage()
        }
        var rng = ForestSeededRNG(seed: seed)
        ctx.translateBy(x: CGFloat(dim) * 0.5, y: CGFloat(dim) * 0.5)

        // Build mass from overlapping bunches sorted bottom-right (shade) to top-left (sunlit)
        var bunches: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 0.66)]
        bunches.reserveCapacity(25)
        for j in 0..<14 {
            let a = CGFloat(j) / 14.0 * .pi * 2.0
            let d = rng.range(0.52, 0.82)
            bunches.append((cos(a) * d, sin(a) * d * 0.72, rng.range(0.26, 0.45)))
        }
        for _ in 0..<10 {
            let a = rng.range(0, .pi * 2.0)
            let d = rng.range(0.15, 0.67)
            bunches.append((cos(a) * d, sin(a) * d * 0.75, rng.range(0.21, 0.47)))
        }
        bunches.sort { ($0.1 + 0.35 * $0.0) > ($1.1 + 0.35 * $1.0) }

        func tone(_ value: CGFloat) -> CGColor {
            let idx = max(0, min(ramp.count - 1, Int(floor(value))))
            return ramp[idx]
        }

        for (u, v, s) in bunches {
            let x = radius * u
            let y = radius * v
            let size = radius * s
            let brightness = exposure * 1.12 + 1.35 - 3.1 * v - u * 1.3 + rng.range(-0.85, 0.80)
            fillEllipse(ctx, x: x, y: y, rx: size * 0.86, ry: size * 0.59, color: tone(brightness - 0.6), angle: -0.25)

            for _ in 0..<24 {
                let a = rng.range(0, .pi * 2.0)
                let d = rng.range(0.49, 0.91)
                let k = cos(a) * d
                let j = sin(a) * d
                fillEllipse(
                    ctx,
                    x: x + k * size,
                    y: y + j * size * 0.73,
                    rx: size * rng.range(0.125, 0.31),
                    ry: size * rng.range(0.10, 0.23),
                    color: tone(brightness - 0.68 - j * 1.9 - k * 0.78 + rng.range(-0.5, 0.5)),
                    angle: rng.range(-1, 1)
                )
            }

            for i in 0..<105 {
                let a = rng.range(0, .pi * 2.0)
                let d = sqrt(rng.next()) * (i < 86 ? 1.02 : 1.30)
                let k = cos(a) * d
                let j = sin(a) * d
                let value = brightness + 0.52 - 2.08 * j - 0.78 * k + rng.range(-1.35, 1.70)
                let len = rng.range(1.6, 4.8) * 0.88
                drawPointedDab(
                    ctx,
                    x: x + k * size,
                    y: y + j * size * 0.75,
                    len: len,
                    w: len * rng.range(0.38, 0.78),
                    angle: rng.range(-1.6, 1.1),
                    color: tone(value)
                )
            }
        }

        return ctx.makeImage() ?? fallbackImage()
    }

    private static func fallbackImage() -> CGImage {
        let ctx = CGContext(
            data: nil,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return ctx.makeImage()!
    }
}
