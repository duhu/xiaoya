import AppKit
import SwiftUI

// MARK: - 2.5D Courtyard Geometry & Interactive Simulation Controller

enum ForestYardZone: String, CaseIterable, Identifiable, Sendable {
    case yard
    case plaza
    case slope
    case meadow
    case pavilion

    var id: String { rawValue }
    var title: String {
        switch self {
        case .yard: return "大饼小院"
        case .plaza: return "盆栽广场"
        case .slope: return "阳光果坡"
        case .meadow: return "晴空花原"
        case .pavilion: return "梅亭星畔"
        }
    }

    var symbol: String {
        switch self {
        case .yard: return "house"
        case .plaza: return "leaf"
        case .slope: return "sun.max"
        case .meadow: return "camera.macro"
        case .pavilion: return "sparkles"
        }
    }
}

struct ForestYardZoneSpec: Identifiable, Sendable {
    let zone: ForestYardZone
    let minX: Double
    let maxX: Double
    let cameraCenterX: Double
    let roamStatusText: String

    var id: String { zone.id }
    var width: Double { maxX - minX }
}

enum ForestSkyAtmosphere: String, CaseIterable, Identifiable, Sendable {
    case auto
    case morning
    case day
    case sunset
    case night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动天色"
        case .morning: return "晨光微亮"
        case .day: return "午后晴空"
        case .sunset: return "傍晚落霞"
        case .night: return "静谧星夜"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "clock"
        case .morning: return "sunrise"
        case .day: return "sun.max"
        case .sunset: return "sunset"
        case .night: return "moon.stars"
        }
    }

    var next: ForestSkyAtmosphere {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

enum ForestYardGeometry {
    /// Declarative, extensible horizontal zone layout.
    /// Existing Zones 1-3 preserve exact [0..2200] world coordinates so saved slots 0..8
    /// and ground seed coordinates remain 100% backward compatible.
    static let zones: [ForestYardZoneSpec] = [
        ForestYardZoneSpec(zone: .yard, minX: 0, maxX: 820, cameraCenterX: 470, roamStatusText: "在大饼小院溜达"),
        ForestYardZoneSpec(zone: .plaza, minX: 820, maxX: 1425, cameraCenterX: 1120, roamStatusText: "绕着盆栽广场散步"),
        ForestYardZoneSpec(zone: .slope, minX: 1425, maxX: 2200, cameraCenterX: 1760, roamStatusText: "跑去阳光果坡探险"),
        ForestYardZoneSpec(zone: .meadow, minX: 2200, maxX: 3120, cameraCenterX: 2670, roamStatusText: "在晴空花原追风赏花"),
        ForestYardZoneSpec(zone: .pavilion, minX: 3120, maxX: 4080, cameraCenterX: 3600, roamStatusText: "在梅亭星畔赏梅听风铃"),
    ]

    static var worldW: Double { zones.last?.maxX ?? 4080 }
    static let worldH: Double = 960
    static let groundMinY: Double = 445
    static let groundMaxY: Double = 885
    static let groundMinX: Double = 110
    static var groundMaxX: Double { worldW - 110 }
    static var dropMaxX: Double { worldW - 140 }

    /// Staggered 18-slot orchard layout:
    /// slots 0..14 preserve exact legacy coordinates; slots 15..17 expand into Zone 5 (梅亭星畔).
    static let treeSlots: [(x: Double, y: Double, potted: Bool, scale: Double)] = [
        (1120, 655, true, 0.64),   // 0: 盆栽广场中心（花盆主树）
        (1555, 480, false, 0.64),  // 1: 阳光果坡左上
        (2015, 495, false, 0.64),  // 2: 阳光果坡右上
        (1785, 645, false, 0.65),  // 3: 阳光果坡正中品字位
        (1520, 820, false, 0.63),  // 4: 阳光果坡左下前排
        (1345, 480, false, 0.63),  // 5: 广场右上后排草地
        (745, 490, false, 0.64),   // 6: 大饼院与广场之间后排草地
        (175, 515, false, 0.64),   // 7: 大饼屋左侧草地
        (875, 835, false, 0.64),   // 8: 广场左下前排草地
        (2460, 505, false, 0.64),  // 9: 晴空花原溪畔后排
        (2760, 495, false, 0.64),  // 10: 晴空花原远坡中位
        (3010, 535, false, 0.64),  // 11: 晴空花原右缘守望位
        (2585, 675, false, 0.66),  // 12: 晴空花原中景主位
        (2890, 685, false, 0.66),  // 13: 晴空花原右侧主位
        (2715, 830, false, 0.64),  // 14: 晴空花原前排野花位
        (3275, 515, false, 0.64),  // 15: 梅亭星畔左坡位
        (3930, 545, false, 0.64),  // 16: 梅亭星畔右竹坡位
        (3875, 795, false, 0.64),  // 17: 梅亭星畔前排赏花位
    ]

    static func zone(forWorldX x: Double) -> ForestYardZone {
        for spec in zones where x < spec.maxX {
            return spec.zone
        }
        return zones.last?.zone ?? .meadow
    }

    static func spec(for zone: ForestYardZone) -> ForestYardZoneSpec {
        zones.first(where: { $0.zone == zone }) ?? zones[0]
    }

    static func zone(forSlot slot: Int) -> ForestYardZone {
        zone(forWorldX: treeSlotPosition(slot).x)
    }

    static let dishSpot = CGPoint(x: 315, y: 748)
    static let cushionSpot = CGPoint(x: 525, y: 615)
    static let doghouseDoor = CGPoint(x: 345, y: 572)
    static let snowmanSpot = CGPoint(x: 790, y: 655)
    static let festiveStageSpot = CGPoint(x: 790, y: 655)
    static let pavilionSpot = CGPoint(x: 3580, y: 550)
    static let windChimeRackSpot = CGPoint(x: 3365, y: 695)
    static let fireworkStandSpot = CGPoint(x: 3735, y: 718)

    static func treeSlotPosition(_ slot: Int) -> (x: Double, y: Double, potted: Bool, scale: Double) {
        treeSlots[abs(slot) % treeSlots.count]
    }

    static func depthScale(y: Double) -> Double {
        let t = min(1, max(0, (y - groundMinY) / (groundMaxY - groundMinY)))
        let smooth = t * t * (3 - 2 * t)
        return 0.82 + smooth * 0.26
    }

    static func meadowWind(timeSec: Double, normX: Double) -> Double {
        let local = timeSec - normX * 2.6
        let gust = 0.5 + 0.5 * sin(local * 0.43 + 0.78 * sin(local * 0.19))
        return 0.13 * sin(local * 1.6) + gust * gust * (0.85 + 0.20 * sin(local * 2.4))
    }
}

struct YardParticle: Identifiable {
    enum Kind { case heart, star, dust, crumb, petal, snow }
    let id = UUID()
    let kind: Kind
    var x: Double
    var y: Double
    var z: Double
    var vx: Double
    var vy: Double
    var vz: Double
    var life: Double = 0
    var maxLife: Double
    var color: Color
    var size: Double
}

struct YardRipple: Identifiable {
    let id = UUID()
    let x: Double
    let y: Double
    var life: Double = 0
    let maxLife: Double = 0.65
}

struct YardGrowthRing: Identifiable {
    let id = UUID()
    let x: Double
    let y: Double
    let leveledUp: Bool
    var life: Double = 0
    let maxLife: Double = 1.15
}

struct YardFlyingFruit: Identifiable {
    let id = UUID()
    let species: ForestTreeSpecies
    let startX: Double
    let startY: Double
    var life: Double = 0
    let maxLife: Double = 0.72
}

struct YardFirework: Identifiable {
    let id = UUID()
    let x: Double
    let y: Double
    let peakHeight: Double
    let delay: Double
    let riseDuration: Double
    let burstDuration: Double
    let paletteIndex: Int
    let seed: Int
    var age: Double = 0

    var totalLife: Double { delay + riseDuration + burstDuration }
}

struct YardSkyLantern: Identifiable {
    let id = UUID()
    var x: Double
    let y: Double
    var z: Double
    let driftPhase: Double
    let scale: Double
    var age: Double = 0
    let maxLife: Double = 11.5
}

struct YardBall {
    var active = false
    var x: Double = 720
    var y: Double = 690
    var z: Double = 0
    var vx: Double = 0
    var vy: Double = 0
    var vz: Double = 0
    var spin: Double = 0
}

struct YardBird {
    var x: Double = 1755
    var y: Double = 785
    var z: Double = 46
    var flying = false
    var timer: Double = 3.5
    var startX: Double = 1755
    var startY: Double = 785
    var startZ: Double = 46
    var targetX: Double = 1755
    var targetY: Double = 785
    var targetZ: Double = 46
    var progress: Double = 0
    var flip: Double = -1
}

@MainActor
final class LittleForestYardSim: ObservableObject {
    enum DogState: Equatable {
        case roam, walk, sit, eat, chase, homeSleep
    }

    @Published var camX: Double = 760
    @Published var camY: Double = 590
    @Published var zoom: Double = 0.80
    @Published var targetZoom: Double = 0.80
    @Published var followPet: Bool = true
    @Published var autoRoam: Bool = true
    @Published var skyAtmosphere: ForestSkyAtmosphere = .auto
    @Published var statusText: String = "大饼正在小院巡游"

    // Dog kinematics
    var dogX: Double = 540
    var dogY: Double = 675
    var dogZ: Double = 0
    var dogVZ: Double = 0
    var dogVX: Double = 0
    var dogVY: Double = 0
    var dogFlipX: Double = 1
    var dogState: DogState = .roam
    var dogTarget: (x: Double, y: Double, action: String?)? = nil
    var roamTimer: Double = 2.2
    var walkCycle: Double = 0
    var happyTimer: Double = 0
    var eatTimer: Double = 0
    var snowmanWobbleTimer: Double = 0
    var chimeSwingTimer: Double = 0
    var festivePropBounceTimer: Double = 0

    var camTargetX: Double? = nil
    var camTargetY: Double? = nil
    var ball = YardBall()
    var bird = YardBird()
    var particles: [YardParticle] = []
    var ripples: [YardRipple] = []
    var growthRings: [YardGrowthRing] = []
    var flyingFruits: [YardFlyingFruit] = []
    var fireworks: [YardFirework] = []
    var skyLanterns: [YardSkyLantern] = []
    var windmillAngle: Double = 0

    private var lastTick = Date()
    private var dustTimer: Double = 0

    var isSitting: Bool { dogState == .sit }

    func jumpToZone(_ zone: ForestYardZone) {
        followPet = false
        camTargetX = ForestYardGeometry.spec(for: zone).cameraCenterX
        camTargetY = 590
    }

    func focusOnTree(slot: Int) {
        let pos = ForestYardGeometry.treeSlotPosition(slot)
        followPet = false
        camTargetX = pos.x
        camTargetY = max(480, min(720, pos.y - 36))
    }

    func focusOnWorldPoint(x: Double, y: Double) {
        followPet = false
        camTargetX = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, x))
        camTargetY = max(480, min(740, y - 24))
    }

    func toggleFollow() {
        followPet.toggle()
        camTargetX = nil
        camTargetY = nil
    }

    func zoomBy(_ factor: Double) {
        targetZoom = min(1.32, max(0.56, targetZoom * factor))
    }

    func panBy(dx: Double, dy: Double, viewSize: CGSize) {
        followPet = false
        camTargetX = nil
        camTargetY = nil
        camX -= dx / zoom
        camY -= dy / zoom
        clampCamera(viewSize: viewSize)
    }

    func toggleAutoRoam() {
        autoRoam.toggle()
        if !autoRoam { statusText = "等待你的指令" }
    }

    func tossBall() {
        ball.active = true
        ball.x = dogX + dogFlipX * 30
        ball.y = dogY
        ball.z = 55
        let tx = min(ForestYardGeometry.groundMaxX - 60, max(180, dogX + (Bool.random() ? 1 : -1) * Double.random(in: 220...440)))
        let ty = Double.random(in: 510...810)
        ball.vx = (tx - ball.x) * 1.05
        ball.vy = (ty - ball.y) * 1.05
        ball.vz = 175
        dogState = .chase
        dogTarget = nil
        followPet = true
        statusText = "追球玩耍中"
    }

    func sendToDish() {
        dogTarget = (Double(ForestYardGeometry.dishSpot.x), Double(ForestYardGeometry.dishSpot.y), "eat")
        dogState = .walk
        followPet = true
        statusText = "跑去碗边吃饭啦"
    }

    func sendToBed() {
        dogTarget = (Double(ForestYardGeometry.cushionSpot.x), Double(ForestYardGeometry.cushionSpot.y), "nap")
        dogState = .walk
        followPet = true
        statusText = "去软垫休息一会儿"
    }

    func sendHomeToSleep() {
        followPet = true
        if dogState == .homeSleep {
            spawnParticles(x: 345, y: 490, z: 20, kind: .heart, count: 4, color: Color(red: 0.91, green: 0.49, blue: 0.54))
            statusText = "在「大饼家」呼呼大睡 Zzz"
            return
        }
        dogTarget = (Double(ForestYardGeometry.doghouseDoor.x), Double(ForestYardGeometry.doghouseDoor.y), "home")
        dogState = .walk
        statusText = "跑回「大饼家」睡觉啦"
    }

    func triggerJump() {
        guard dogZ <= 1 else { return }
        if dogState == .sit || dogState == .homeSleep { dogState = .roam }
        dogVZ = 265
        spawnParticles(x: dogX, y: dogY, z: 6, kind: .dust, count: 5, color: Color.white.opacity(0.85))
        statusText = "开心蹦跶"
    }

    func toggleSit() {
        if dogState == .sit {
            dogState = .roam
            dogVZ = 165
            happyTimer = 0.85
            statusText = "精神抖擞地站起来啦"
        } else {
            dogState = .sit
            dogTarget = nil
            dogVX = 0
            dogVY = 0
            happyTimer = 0.7
            spawnParticles(x: dogX, y: dogY, z: 64, kind: .heart, count: 3, color: Color(red: 0.91, green: 0.49, blue: 0.54))
            statusText = "乖巧坐下"
        }
    }

    func walkTo(worldPoint: CGPoint) {
        let tx = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, Double(worldPoint.x)))
        let ty = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, Double(worldPoint.y)))
        dogTarget = (tx, ty, nil)
        dogState = .walk
        ripples.append(YardRipple(x: tx, y: ty))
        statusText = "小跑去你点的位置"
    }

    func reactPetted() {
        happyTimer = 1.8
        if dogZ <= 1 && dogState != .sit { dogVZ = 160 }
        spawnParticles(x: dogX, y: dogY, z: 75, kind: .heart, count: 6, color: Color(red: 0.91, green: 0.49, blue: 0.54))
        statusText = "被摸摸好开心"
    }

    func reactEnergyPulse() {
        happyTimer = 1.6
        if dogZ <= 1 && dogState != .sit { dogVZ = 155 }
        spawnParticles(x: dogX, y: dogY, z: 70, kind: .star, count: 7, color: Color(red: 1.0, green: 0.89, blue: 0.52))
        spawnParticles(x: 1120, y: 580, z: 40, kind: .star, count: 8, color: Color(red: 1.0, green: 0.89, blue: 0.52))
    }

    func triggerTreeGrowthFX(slot: Int, leveledUp: Bool = false) {
        let pos = ForestYardGeometry.treeSlotPosition(slot)
        growthRings.append(YardGrowthRing(x: pos.x, y: pos.y + (pos.potted ? 12 : 2), leveledUp: leveledUp))
        spawnParticles(
            x: pos.x,
            y: pos.y,
            z: pos.potted ? 95 : 55,
            kind: .star,
            count: leveledUp ? 12 : 6,
            color: leveledUp ? Color(red: 1.0, green: 0.84, blue: 0.36) : Color(red: 0.42, green: 0.86, blue: 0.62)
        )
        if leveledUp {
            spawnParticles(
                x: pos.x,
                y: pos.y,
                z: pos.potted ? 125 : 85,
                kind: .petal,
                count: 10,
                color: Color(red: 0.99, green: 0.84, blue: 0.89)
            )
        }
    }

    func triggerFruitPickedFX(fromWorldX: Double, fromWorldY: Double, species: ForestTreeSpecies) {
        flyingFruits.append(YardFlyingFruit(species: species, startX: fromWorldX, startY: fromWorldY))
        spawnParticles(x: fromWorldX, y: fromWorldY + 18, z: 24, kind: .star, count: 7, color: species.highlightColor)
        happyTimer = max(happyTimer, 1.4)
    }

    func reactScarf(_ scarf: ForestScarfOption) {
        happyTimer = 1.6
        if dogZ <= 1 { dogVZ = 145 }
        spawnParticles(x: dogX, y: dogY, z: 72, kind: scarf.sparkle ? .star : .heart, count: 6, color: scarf.lightColor)
        statusText = "戴上了「\(scarf.name)」围巾"
    }

    func triggerSnowmanWobble() {
        snowmanWobbleTimer = 1.45
        let spot = ForestYardGeometry.snowmanSpot
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 54, kind: .snow, count: 10, color: Color(red: 0.96, green: 0.985, blue: 1.0))
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 68, kind: .star, count: 4, color: Color(red: 1.0, green: 0.86, blue: 0.36))
    }

    func triggerWindChime() {
        chimeSwingTimer = 2.2
        happyTimer = max(happyTimer, 1.4)
        let spot = ForestYardGeometry.windChimeRackSpot
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 74, kind: .star, count: 8, color: Color(red: 1.0, green: 0.88, blue: 0.42))
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 62, kind: .petal, count: 7, color: Color(red: 0.96, green: 0.56, blue: 0.68))
        statusText = "听见梅亭风铃叮咚作响"
    }

    func launchFireworkVolley(fromWorldX x: Double, y: Double, count: Int = 3, releaseLantern: Bool = true) {
        festivePropBounceTimer = 1.2
        happyTimer = max(happyTimer, 2.2)
        if dogZ <= 1 && dogState != .sit && dogState != .homeSleep {
            dogVZ = 165
        }
        let burstCount = min(4, max(1, count))
        for i in 0..<burstCount {
            let spreadX = (Double(i) - Double(burstCount - 1) * 0.5) * 86.0 + Double.random(in: -22...22)
            fireworks.append(
                YardFirework(
                    x: x + spreadX,
                    y: y,
                    peakHeight: Double.random(in: 240...335),
                    delay: Double(i) * 0.24,
                    riseDuration: Double.random(in: 0.58...0.74),
                    burstDuration: 1.75,
                    paletteIndex: Int.random(in: 0..<5),
                    seed: Int.random(in: 17...997)
                )
            )
        }
        if releaseLantern {
            skyLanterns.append(
                YardSkyLantern(
                    x: x + Double.random(in: -28...28),
                    y: y,
                    z: 42,
                    driftPhase: Double.random(in: 0...(2 * .pi)),
                    scale: Double.random(in: 0.92...1.12)
                )
            )
            if skyLanterns.count > 12 {
                skyLanterns.removeFirst(skyLanterns.count - 12)
            }
        }
        spawnParticles(x: x, y: y, z: 36, kind: .star, count: 10, color: Color(red: 1.0, green: 0.86, blue: 0.34))
        statusText = "仰头看星愿烟花绽放"
    }

    func triggerSpringDrumBeat() {
        festivePropBounceTimer = 1.35
        happyTimer = max(happyTimer, 1.8)
        let spot = ForestYardGeometry.festiveStageSpot
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 58, kind: .star, count: 10, color: Color(red: 1.0, green: 0.84, blue: 0.28))
        spawnParticles(x: Double(spot.x), y: Double(spot.y), z: 48, kind: .petal, count: 8, color: Color(red: 0.94, green: 0.30, blue: 0.34))
        launchFireworkVolley(fromWorldX: Double(spot.x), y: Double(spot.y), count: 2, releaseLantern: true)
        statusText = "敲响新春福鼓，喜气洋洋"
    }

    func reactSnack(_ sp: ForestTreeSpecies) {
        happyTimer = 2.4
        followPet = true
        spawnParticles(x: dogX, y: dogY, z: 50, kind: .crumb, count: 7, color: sp.fruitColor)
        spawnParticles(x: dogX, y: dogY, z: 78, kind: sp.rare ? .star : .heart, count: 6, color: sp.highlightColor)
        switch sp.id {
        case "peach":
            tossBall()
            statusText = "吃了蜜桃饼干，兴奋追球中"
        case "pear":
            sendToBed()
            statusText = "吃了雪梨糖，惬意去软垫打盹"
        case "orange", "starfruit":
            triggerJump()
            statusText = sp.id == "starfruit" ? "吃了星光酥，闪闪发光蹦高高" : "吃了甜橙软糖，活力蹦高高"
        case "cherry":
            dogState = .sit
            statusText = "吃了樱桃果酱饼，粘着你撒娇"
        case "kumquat":
            triggerJump()
            statusText = "吃了蜜渍金桔糖，大吉大利蹦高高"
        default:
            statusText = "吃了苹果脆片，摇着尾巴转圈"
        }
    }

    func spawnParticles(x: Double, y: Double, z: Double, kind: YardParticle.Kind, count: Int, color: Color) {
        for _ in 0..<count {
            let ang = Double.random(in: 0..<(2 * .pi))
            particles.append(
                YardParticle(
                    kind: kind,
                    x: x + Double.random(in: -16...16),
                    y: y + Double.random(in: -8...8),
                    z: z + Double.random(in: 0...14),
                    vx: cos(ang) * Double.random(in: 20...52),
                    vy: sin(ang) * 14,
                    vz: (kind == .heart || kind == .star || kind == .snow) ? Double.random(in: 42...70) : Double.random(in: 24...56),
                    maxLife: (kind == .heart || kind == .star || kind == .snow) ? Double.random(in: 1.0...1.55) : Double.random(in: 0.45...0.72),
                    color: color,
                    size: (kind == .heart || kind == .star) ? Double.random(in: 8...12) : (kind == .snow ? Double.random(in: 6.5...9.5) : Double.random(in: 3.5...6))
                )
            )
        }
    }

    func step(now: Date, viewSize: CGSize, freezeDog: Bool = false) {
        let dt = min(0.05, max(0.004, now.timeIntervalSince(lastTick)))
        lastTick = now

        if happyTimer > 0 { happyTimer = max(0, happyTimer - dt) }
        if snowmanWobbleTimer > 0 { snowmanWobbleTimer = max(0, snowmanWobbleTimer - dt) }
        if chimeSwingTimer > 0 { chimeSwingTimer = max(0, chimeSwingTimer - dt) }
        if festivePropBounceTimer > 0 { festivePropBounceTimer = max(0, festivePropBounceTimer - dt) }
        if dustTimer > 0 { dustTimer -= dt }
        let windSpeed = 0.62 + max(0, ForestYardGeometry.meadowWind(timeSec: now.timeIntervalSinceReferenceDate, normX: 0.22)) * 1.15
        windmillAngle += dt * windSpeed

        // Ball physics
        if ball.active {
            ball.x += ball.vx * dt
            ball.y += ball.vy * dt
            ball.vz -= 620 * dt
            ball.z += ball.vz * dt
            ball.spin += hypot(ball.vx, ball.vy) * dt * 0.06
            if ball.z <= 0 {
                ball.z = 0
                if abs(ball.vz) > 45 {
                    ball.vz = -ball.vz * 0.56
                } else {
                    ball.vz = 0
                }
                ball.vx *= pow(0.24, dt)
                ball.vy *= pow(0.24, dt)
            }
            ball.x = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, ball.x))
            ball.y = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, ball.y))
        }

        // Dog AI (paused while desktop Dabing is walking in so target landing coordinate stays steady)
        // Keep the horizon and rear crowns in view without pushing the pet into the bottom controls.
        let headroom = min(85.0, viewSize.height * 0.13 / zoom)
        var desiredVX = 0.0
        var desiredVY = 0.0
        let walkSpd = 178.0
        let runSpd = 248.0
        if freezeDog {
            dogVX = 0
            dogVY = 0
            dogTarget = nil
            zoom += (targetZoom - zoom) * min(1, dt * 10)
            if followPet {
                camX += (dogX - camX) * min(1, dt * 6.0)
                camY += (dogY - headroom - camY) * min(1, dt * 6.0)
            }
            clampCamera(viewSize: viewSize)
            return
        }

        if dogState == .eat {
            eatTimer -= dt
            dogFlipX = -1
            if Double.random(in: 0...1) < dt * 3.0 {
                spawnParticles(x: 260, y: 745, z: 16, kind: .crumb, count: 1, color: Color(red: 0.78, green: 0.55, blue: 0.29))
            }
            if eatTimer <= 0 {
                dogState = .roam
                happyTimer = 1.2
                spawnParticles(x: dogX, y: dogY, z: 70, kind: .heart, count: 4, color: Color(red: 0.91, green: 0.49, blue: 0.54))
                statusText = "吃饱啦，心情大好"
                roamTimer = 2.0
            }
        } else if dogState == .chase && ball.active {
            let dist = hypot(ball.x - dogX, ball.y - dogY)
            if dist < 44 && ball.z < 36 {
                let ang = Double.random(in: 0..<(2 * .pi))
                ball.vx = cos(ang) * 240
                ball.vy = sin(ang) * 130
                ball.vz = 135
                happyTimer = 0.85
                spawnParticles(x: ball.x, y: ball.y, z: 12, kind: .dust, count: 4, color: Color.white.opacity(0.8))
                if Double.random(in: 0...1) < 0.45 {
                    dogState = .roam
                    roamTimer = 2.2
                    statusText = "玩球真开心"
                }
            } else {
                desiredVX = ((ball.x - dogX) / max(1, dist)) * runSpd
                desiredVY = ((ball.y - dogY) / max(1, dist)) * runSpd * 0.76
            }
        } else if let tgt = dogTarget {
            let dist = hypot(tgt.x - dogX, tgt.y - dogY)
            if dist < 18 {
                let action = tgt.action
                dogTarget = nil
                if action == "eat" {
                    dogState = .eat
                    eatTimer = 2.6
                    dogFlipX = -1
                    statusText = "在碗边香喷喷吃饭"
                } else if action == "nap" {
                    dogState = .sit
                    roamTimer = 4.5
                    statusText = "在软垫上乖巧休息"
                } else if action == "home" {
                    dogState = .homeSleep
                    dogX = 345
                    dogY = 532
                    statusText = "回「大饼家」呼呼大睡啦 Zzz"
                } else {
                    dogState = .roam
                    roamTimer = Double.random(in: 2.4...4.2)
                    statusText = "停下看看院子风景"
                }
            } else {
                let spd = dist > 110 ? walkSpd : max(85, dist * 1.6)
                desiredVX = ((tgt.x - dogX) / dist) * spd
                desiredVY = ((tgt.y - dogY) / dist) * spd * 0.78
            }
        } else if dogState != .homeSleep && autoRoam {
            roamTimer -= dt
            if roamTimer <= 0 {
                if dogState == .sit {
                    dogState = .roam
                    roamTimer = 1.2
                } else {
                    let r = Double.random(in: 0...1)
                    if r < 0.16 {
                        dogTarget = (Double(ForestYardGeometry.dishSpot.x), Double(ForestYardGeometry.dishSpot.y), "eat")
                        dogState = .walk
                        statusText = "走回大饼家碗边进食"
                    } else if r < 0.30 {
                        dogTarget = (Double(ForestYardGeometry.cushionSpot.x), Double(ForestYardGeometry.cushionSpot.y), "nap")
                        dogState = .walk
                        statusText = "去软垫小窝打个盹"
                    } else {
                        let tx = Double.random(in: 220...(ForestYardGeometry.groundMaxX - 100))
                        let ty = Double.random(in: 500...830)
                        dogTarget = (tx, ty, nil)
                        dogState = .walk
                        statusText = ForestYardGeometry.spec(for: ForestYardGeometry.zone(forWorldX: tx)).roamStatusText
                    }
                }
            }
        }

        dogVX += (desiredVX - dogVX) * min(1, dt * 8.5)
        dogVY += (desiredVY - dogVY) * min(1, dt * 8.5)
        dogX = min(ForestYardGeometry.groundMaxX, max(ForestYardGeometry.groundMinX, dogX + dogVX * dt))
        dogY = min(ForestYardGeometry.groundMaxY, max(ForestYardGeometry.groundMinY, dogY + dogVY * dt))

        if dogZ > 0 || dogVZ > 0 {
            dogVZ -= 780 * dt
            dogZ += dogVZ * dt
            if dogZ <= 0 {
                dogZ = 0
                dogVZ = 0
                spawnParticles(x: dogX, y: dogY, z: 4, kind: .dust, count: 4, color: Color.white.opacity(0.8))
            }
        }

        let spd = hypot(dogVX, dogVY)
        if spd > 14 {
            walkCycle += dt * (5.5 + spd * 0.032)
            if abs(dogVX) > 6 { dogFlipX = dogVX >= 0 ? 1 : -1 }
            if dogZ <= 2 && dustTimer <= 0 {
                dustTimer = 0.30
                spawnParticles(x: dogX, y: dogY, z: 2, kind: .dust, count: 1, color: Color.white.opacity(0.75))
            }
        }

        // Little orchard bird
        bird.timer -= dt
        if bird.flying {
            bird.progress += dt * 0.45
            let t = min(1, max(0, bird.progress))
            let ease = t * t * (3 - 2 * t)
            bird.x = bird.startX + (bird.targetX - bird.startX) * ease
            bird.y = bird.startY + (bird.targetY - bird.startY) * ease
            bird.z = bird.startZ + (bird.targetZ - bird.startZ) * ease + sin(t * .pi) * 140
            if t >= 1 {
                bird.flying = false
                bird.timer = Double.random(in: 3.0...6.2)
            }
        } else if bird.timer <= 0 {
            bird.startX = bird.x
            bird.startY = bird.y
            bird.startZ = bird.z
            bird.progress = 0
            bird.flying = true
            if bird.z > 10 {
                bird.targetX = Double.random(in: 1280...2840)
                bird.targetY = Double.random(in: 560...810)
                bird.targetZ = 0
            } else {
                bird.targetX = 1755
                bird.targetY = 785
                bird.targetZ = 46
            }
            bird.flip = bird.targetX >= bird.startX ? 1 : -1
        }

        // Camera smooth tracking
        zoom += (targetZoom - zoom) * min(1, dt * 10)
        if followPet {
            camX += (dogX - camX) * min(1, dt * 4.5)
            camY += (dogY - headroom - camY) * min(1, dt * 4.5)
        } else if let tx = camTargetX, let ty = camTargetY {
            camX += (tx - camX) * min(1, dt * 6.5)
            camY += (ty - camY) * min(1, dt * 6.5)
            if hypot(tx - camX, ty - camY) < 3 {
                camTargetX = nil
                camTargetY = nil
            }
        }
        clampCamera(viewSize: viewSize)

        // Particles, ripples, growth rings & flying picked fruits
        if !particles.isEmpty {
            particles = particles.compactMap { p in
                var next = p
                next.life += dt
                guard next.life < next.maxLife else { return nil }
                next.x += next.vx * dt
                next.y += next.vy * dt
                next.z = max(0, next.z + next.vz * dt)
                if next.kind == .crumb { next.vz -= 260 * dt }
                if next.kind == .petal {
                    next.vx += sin(next.life * 6.0) * 18 * dt
                    next.vz -= 42 * dt
                }
                return next
            }
        }
        if !ripples.isEmpty {
            ripples = ripples.compactMap { r in
                var next = r
                next.life += dt
                return next.life < next.maxLife ? next : nil
            }
        }
        if !growthRings.isEmpty {
            growthRings = growthRings.compactMap { g in
                var next = g
                next.life += dt
                return next.life < next.maxLife ? next : nil
            }
        }
        if !flyingFruits.isEmpty {
            flyingFruits = flyingFruits.compactMap { f in
                var next = f
                next.life += dt
                return next.life < next.maxLife ? next : nil
            }
        }
        if !fireworks.isEmpty {
            fireworks = fireworks.compactMap { fw in
                var next = fw
                next.age += dt
                return next.age < next.totalLife ? next : nil
            }
        }
        if !skyLanterns.isEmpty {
            skyLanterns = skyLanterns.compactMap { lantern in
                var next = lantern
                next.age += dt
                guard next.age < next.maxLife else { return nil }
                next.z += 38.0 * dt
                next.x += sin(next.age * 1.1 + next.driftPhase) * 14.0 * dt + 6.0 * dt
                return next
            }
        }
    }

    func clampCamera(viewSize: CGSize) {
        let vw = max(200, Double(viewSize.width))
        let vh = max(160, Double(viewSize.height))
        let halfW = (vw * 0.5) / zoom
        let halfH = (vh * 0.5) / zoom
        camX = (halfW * 2 >= ForestYardGeometry.worldW)
            ? ForestYardGeometry.worldW * 0.5
            : min(ForestYardGeometry.worldW - halfW, max(halfW, camX))
        let minCamY = min(ForestYardGeometry.worldH * 0.5, 165 + halfH)
        let maxCamY = max(ForestYardGeometry.worldH * 0.5, ForestYardGeometry.worldH - halfH)
        camY = min(maxCamY, max(minCamY, camY))
    }

    func screenToWorld(_ pt: CGPoint, viewSize: CGSize) -> CGPoint {
        let wx = (Double(pt.x) - Double(viewSize.width) * 0.5) / zoom + camX
        let wy = (Double(pt.y) - Double(viewSize.height) * 0.5) / zoom + camY
        return CGPoint(x: wx, y: wy)
    }
}
