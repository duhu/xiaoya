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

    private enum ForestTimeOfDay {
        case morning, day, sunset, night

        static func resolve(_ preference: ForestSkyAtmosphere) -> ForestTimeOfDay {
            switch preference {
            case .morning: return .morning
            case .day: return .day
            case .sunset: return .sunset
            case .night: return .night
            case .auto:
                let hour = Calendar.current.component(.hour, from: Date())
                switch hour {
                case 6..<9: return .morning
                case 9..<17: return .day
                case 17..<19: return .sunset
                default: return .night
                }
            }
        }

        var isLanternLit: Bool { self == .sunset || self == .night }
    }

    /// Clean, luminous storybook palette per time-of-day (Ghibli / Animal Crossing clarity).
    /// Each surface owns its own harmonious day/sunset/night tones — zero muddy screen-wide veil.
    private struct ForestScenePalette {
        let skyColors: [Color]
        let cloudFill: Color
        let cloudBelly: Color
        let farHillTop: Color
        let farHillBot: Color
        let midHillTop: Color
        let midHillBot: Color
        let ridgeTint: Color
        let cottageWall: Color
        let cottageRoof: Color
        let mistColor: Color
        let grassColors: [Color]
        let grassDapple: Color
        let grassTuftStroke: Color
        let terraceSide: Color
        let terraceTopColors: [Color]
        let terraceRim: Color
        let terraceTick: Color
        let fenceRail: Color
        let fencePostFill: Color
        let fencePostStroke: Color
        let plazaOuterFill: Color
        let plazaOuterStroke: Color
        let plazaFlagA: Color
        let plazaFlagB: Color
        let plazaFlagStroke: Color
        let plazaInnerFill: Color
        let plazaInnerStroke: Color
        let plazaHalo: Color
        let stoneShadow: Color
        let stoneFill: Color
        let stoneStroke: Color
        let emptyBedFill: Color
        let emptyBedStroke: Color
        let emptyBedPebble: Color
        let pondRimFill: Color
        let pondRimStroke: Color
        let pondPebble: Color
        let pondWaterTop: Color
        let pondWaterBot: Color
        let groundShadow: Color
        let seedTextColor: Color
        let minimapFill: Color
        let minimapStroke: Color
        let minimapZoneLeft: Color
        let minimapZoneMid: Color
        let minimapZoneRight: Color
        let minimapPrimaryTree: Color
        let minimapSecondaryTree: Color

        static func forTimeOfDay(_ tod: ForestTimeOfDay) -> ForestScenePalette {
            switch tod {
            case .morning:
                return ForestScenePalette(
                    skyColors: [
                        Color(red: 0.545, green: 0.808, blue: 0.969),
                        Color(red: 0.835, green: 0.945, blue: 0.988),
                        Color(red: 1.000, green: 0.949, blue: 0.867),
                    ],
                    cloudFill: Color(red: 1.000, green: 0.996, blue: 0.984).opacity(0.92),
                    cloudBelly: Color(red: 0.882, green: 0.941, blue: 0.980).opacity(0.75),
                    farHillTop: Color(red: 0.576, green: 0.804, blue: 0.788).opacity(0.82),
                    farHillBot: Color(red: 0.482, green: 0.745, blue: 0.722).opacity(0.86),
                    midHillTop: Color(red: 0.580, green: 0.847, blue: 0.549).opacity(0.94),
                    midHillBot: Color(red: 0.471, green: 0.776, blue: 0.459).opacity(0.96),
                    ridgeTint: Color(red: 0.376, green: 0.659, blue: 0.616).opacity(0.54),
                    cottageWall: Color(red: 1.000, green: 0.984, blue: 0.949).opacity(0.92),
                    cottageRoof: Color(red: 0.910, green: 0.514, blue: 0.424).opacity(0.85),
                    mistColor: Color(red: 1.000, green: 0.980, blue: 0.933).opacity(0.36),
                    grassColors: [
                        Color(red: 0.706, green: 0.898, blue: 0.533),
                        Color(red: 0.588, green: 0.839, blue: 0.463),
                        Color(red: 0.686, green: 0.882, blue: 0.522),
                    ],
                    grassDapple: Color(red: 0.965, green: 0.988, blue: 0.737).opacity(0.32),
                    grassTuftStroke: Color(red: 0.376, green: 0.690, blue: 0.369).opacity(0.46),
                    terraceSide: Color(red: 0.396, green: 0.694, blue: 0.388),
                    terraceTopColors: [
                        Color(red: 0.745, green: 0.914, blue: 0.557),
                        Color(red: 0.612, green: 0.851, blue: 0.478),
                    ],
                    terraceRim: Color(red: 0.925, green: 0.984, blue: 0.761).opacity(0.74),
                    terraceTick: Color(red: 0.949, green: 0.929, blue: 0.867).opacity(0.42),
                    fenceRail: Color(red: 0.988, green: 0.976, blue: 0.949),
                    fencePostFill: Color(red: 1.000, green: 0.992, blue: 0.973),
                    fencePostStroke: Color(red: 0.835, green: 0.796, blue: 0.729),
                    plazaOuterFill: Color(red: 0.965, green: 0.941, blue: 0.882),
                    plazaOuterStroke: Color(red: 0.847, green: 0.808, blue: 0.729),
                    plazaFlagA: Color(red: 0.992, green: 0.976, blue: 0.937),
                    plazaFlagB: Color(red: 0.973, green: 0.953, blue: 0.902),
                    plazaFlagStroke: Color(red: 0.863, green: 0.824, blue: 0.749).opacity(0.65),
                    plazaInnerFill: Color(red: 1.000, green: 0.988, blue: 0.957),
                    plazaInnerStroke: Color(red: 0.886, green: 0.851, blue: 0.780),
                    plazaHalo: Color(red: 1.000, green: 0.984, blue: 0.878).opacity(0.48),
                    stoneShadow: Color(red: 0.204, green: 0.467, blue: 0.255).opacity(0.14),
                    stoneFill: Color(red: 0.992, green: 0.976, blue: 0.937),
                    stoneStroke: Color(red: 0.859, green: 0.820, blue: 0.745),
                    emptyBedFill: Color(red: 0.878, green: 0.957, blue: 0.741).opacity(0.38),
                    emptyBedStroke: Color(red: 0.443, green: 0.729, blue: 0.424).opacity(0.45),
                    emptyBedPebble: Color(red: 0.980, green: 0.969, blue: 0.933).opacity(0.88),
                    pondRimFill: Color(red: 0.973, green: 0.953, blue: 0.902),
                    pondRimStroke: Color(red: 0.835, green: 0.796, blue: 0.718),
                    pondPebble: Color(red: 0.929, green: 0.906, blue: 0.847),
                    pondWaterTop: Color(red: 0.459, green: 0.855, blue: 0.933),
                    pondWaterBot: Color(red: 0.259, green: 0.729, blue: 0.839),
                    groundShadow: Color(red: 0.125, green: 0.369, blue: 0.227).opacity(0.14),
                    seedTextColor: Color(red: 0.125, green: 0.353, blue: 0.224),
                    minimapFill: Color(red: 1.000, green: 0.996, blue: 0.980).opacity(0.90),
                    minimapStroke: Color(red: 0.463, green: 0.678, blue: 0.569).opacity(0.55),
                    minimapZoneLeft: Color(red: 0.557, green: 0.839, blue: 0.925).opacity(0.28),
                    minimapZoneMid: Color(red: 0.976, green: 0.945, blue: 0.867).opacity(0.58),
                    minimapZoneRight: Color(red: 0.620, green: 0.863, blue: 0.514).opacity(0.42),
                    minimapPrimaryTree: Color(red: 0.882, green: 0.388, blue: 0.549),
                    minimapSecondaryTree: Color(red: 0.145, green: 0.514, blue: 0.341)
                )

            case .day:
                return ForestScenePalette(
                    skyColors: [
                        Color(red: 0.478, green: 0.796, blue: 0.980),
                        Color(red: 0.769, green: 0.925, blue: 0.996),
                        Color(red: 0.937, green: 0.984, blue: 1.000),
                    ],
                    cloudFill: Color.white.opacity(0.94),
                    cloudBelly: Color(red: 0.847, green: 0.937, blue: 0.988).opacity(0.80),
                    farHillTop: Color(red: 0.541, green: 0.792, blue: 0.769).opacity(0.84),
                    farHillBot: Color(red: 0.439, green: 0.733, blue: 0.706).opacity(0.88),
                    midHillTop: Color(red: 0.525, green: 0.824, blue: 0.506).opacity(0.94),
                    midHillBot: Color(red: 0.416, green: 0.745, blue: 0.416).opacity(0.96),
                    ridgeTint: Color(red: 0.341, green: 0.635, blue: 0.608).opacity(0.56),
                    cottageWall: Color(red: 1.000, green: 0.988, blue: 0.957).opacity(0.94),
                    cottageRoof: Color(red: 0.902, green: 0.478, blue: 0.396).opacity(0.88),
                    mistColor: Color.white.opacity(0.38),
                    grassColors: [
                        Color(red: 0.659, green: 0.882, blue: 0.486),
                        Color(red: 0.545, green: 0.816, blue: 0.416),
                        Color(red: 0.639, green: 0.863, blue: 0.471),
                    ],
                    grassDapple: Color(red: 0.894, green: 0.976, blue: 0.643).opacity(0.34),
                    grassTuftStroke: Color(red: 0.341, green: 0.659, blue: 0.337).opacity(0.46),
                    terraceSide: Color(red: 0.353, green: 0.659, blue: 0.357),
                    terraceTopColors: [
                        Color(red: 0.698, green: 0.898, blue: 0.510),
                        Color(red: 0.569, green: 0.831, blue: 0.427),
                    ],
                    terraceRim: Color(red: 0.898, green: 0.976, blue: 0.722).opacity(0.76),
                    terraceTick: Color(red: 0.949, green: 0.933, blue: 0.875).opacity(0.44),
                    fenceRail: Color(red: 0.988, green: 0.980, blue: 0.957),
                    fencePostFill: Color(red: 1.000, green: 0.996, blue: 0.984),
                    fencePostStroke: Color(red: 0.824, green: 0.792, blue: 0.733),
                    plazaOuterFill: Color(red: 0.961, green: 0.937, blue: 0.882),
                    plazaOuterStroke: Color(red: 0.839, green: 0.804, blue: 0.729),
                    plazaFlagA: Color(red: 0.992, green: 0.980, blue: 0.945),
                    plazaFlagB: Color(red: 0.969, green: 0.953, blue: 0.906),
                    plazaFlagStroke: Color(red: 0.855, green: 0.820, blue: 0.753).opacity(0.65),
                    plazaInnerFill: Color(red: 1.000, green: 0.992, blue: 0.965),
                    plazaInnerStroke: Color(red: 0.878, green: 0.847, blue: 0.784),
                    plazaHalo: Color(red: 1.000, green: 0.984, blue: 0.882).opacity(0.46),
                    stoneShadow: Color(red: 0.184, green: 0.447, blue: 0.227).opacity(0.14),
                    stoneFill: Color(red: 0.992, green: 0.980, blue: 0.945),
                    stoneStroke: Color(red: 0.851, green: 0.816, blue: 0.749),
                    emptyBedFill: Color(red: 0.855, green: 0.949, blue: 0.706).opacity(0.36),
                    emptyBedStroke: Color(red: 0.412, green: 0.706, blue: 0.396).opacity(0.46),
                    emptyBedPebble: Color(red: 0.980, green: 0.973, blue: 0.941).opacity(0.88),
                    pondRimFill: Color(red: 0.969, green: 0.953, blue: 0.906),
                    pondRimStroke: Color(red: 0.827, green: 0.792, blue: 0.722),
                    pondPebble: Color(red: 0.922, green: 0.902, blue: 0.851),
                    pondWaterTop: Color(red: 0.412, green: 0.839, blue: 0.925),
                    pondWaterBot: Color(red: 0.220, green: 0.706, blue: 0.824),
                    groundShadow: Color(red: 0.110, green: 0.345, blue: 0.212).opacity(0.14),
                    seedTextColor: Color(red: 0.118, green: 0.341, blue: 0.216),
                    minimapFill: Color(red: 1.000, green: 0.996, blue: 0.984).opacity(0.90),
                    minimapStroke: Color(red: 0.443, green: 0.675, blue: 0.569).opacity(0.55),
                    minimapZoneLeft: Color(red: 0.522, green: 0.827, blue: 0.933).opacity(0.28),
                    minimapZoneMid: Color(red: 0.976, green: 0.949, blue: 0.875).opacity(0.58),
                    minimapZoneRight: Color(red: 0.580, green: 0.847, blue: 0.478).opacity(0.42),
                    minimapPrimaryTree: Color(red: 0.882, green: 0.388, blue: 0.549),
                    minimapSecondaryTree: Color(red: 0.145, green: 0.514, blue: 0.341)
                )

            case .sunset:
                return ForestScenePalette(
                    skyColors: [
                        Color(red: 0.467, green: 0.647, blue: 0.894),
                        Color(red: 0.984, green: 0.725, blue: 0.588),
                        Color(red: 1.000, green: 0.894, blue: 0.678),
                    ],
                    cloudFill: Color(red: 1.000, green: 0.949, blue: 0.886).opacity(0.88),
                    cloudBelly: Color(red: 0.969, green: 0.788, blue: 0.690).opacity(0.74),
                    farHillTop: Color(red: 0.506, green: 0.616, blue: 0.733).opacity(0.84),
                    farHillBot: Color(red: 0.424, green: 0.545, blue: 0.659).opacity(0.88),
                    midHillTop: Color(red: 0.565, green: 0.753, blue: 0.467).opacity(0.94),
                    midHillBot: Color(red: 0.447, green: 0.659, blue: 0.384).opacity(0.96),
                    ridgeTint: Color(red: 0.369, green: 0.494, blue: 0.608).opacity(0.54),
                    cottageWall: Color(red: 1.000, green: 0.945, blue: 0.867).opacity(0.90),
                    cottageRoof: Color(red: 0.843, green: 0.424, blue: 0.365).opacity(0.86),
                    mistColor: Color(red: 1.000, green: 0.906, blue: 0.757).opacity(0.32),
                    grassColors: [
                        Color(red: 0.675, green: 0.816, blue: 0.459),
                        Color(red: 0.561, green: 0.749, blue: 0.388),
                        Color(red: 0.635, green: 0.792, blue: 0.435),
                    ],
                    grassDapple: Color(red: 1.000, green: 0.902, blue: 0.600).opacity(0.28),
                    grassTuftStroke: Color(red: 0.369, green: 0.592, blue: 0.314).opacity(0.46),
                    terraceSide: Color(red: 0.380, green: 0.604, blue: 0.341),
                    terraceTopColors: [
                        Color(red: 0.714, green: 0.835, blue: 0.482),
                        Color(red: 0.588, green: 0.765, blue: 0.408),
                    ],
                    terraceRim: Color(red: 1.000, green: 0.922, blue: 0.690).opacity(0.72),
                    terraceTick: Color(red: 0.961, green: 0.882, blue: 0.784).opacity(0.42),
                    fenceRail: Color(red: 0.988, green: 0.941, blue: 0.878),
                    fencePostFill: Color(red: 1.000, green: 0.965, blue: 0.914),
                    fencePostStroke: Color(red: 0.835, green: 0.745, blue: 0.651),
                    plazaOuterFill: Color(red: 0.969, green: 0.910, blue: 0.824),
                    plazaOuterStroke: Color(red: 0.839, green: 0.757, blue: 0.655),
                    plazaFlagA: Color(red: 0.996, green: 0.953, blue: 0.890),
                    plazaFlagB: Color(red: 0.976, green: 0.925, blue: 0.847),
                    plazaFlagStroke: Color(red: 0.855, green: 0.776, blue: 0.682).opacity(0.65),
                    plazaInnerFill: Color(red: 1.000, green: 0.969, blue: 0.914),
                    plazaInnerStroke: Color(red: 0.882, green: 0.812, blue: 0.722),
                    plazaHalo: Color(red: 1.000, green: 0.914, blue: 0.663).opacity(0.50),
                    stoneShadow: Color(red: 0.251, green: 0.408, blue: 0.220).opacity(0.16),
                    stoneFill: Color(red: 0.996, green: 0.953, blue: 0.890),
                    stoneStroke: Color(red: 0.855, green: 0.776, blue: 0.682),
                    emptyBedFill: Color(red: 0.949, green: 0.914, blue: 0.678).opacity(0.32),
                    emptyBedStroke: Color(red: 0.490, green: 0.663, blue: 0.369).opacity(0.45),
                    emptyBedPebble: Color(red: 0.988, green: 0.945, blue: 0.878).opacity(0.86),
                    pondRimFill: Color(red: 0.976, green: 0.925, blue: 0.851),
                    pondRimStroke: Color(red: 0.831, green: 0.753, blue: 0.659),
                    pondPebble: Color(red: 0.933, green: 0.875, blue: 0.796),
                    pondWaterTop: Color(red: 0.459, green: 0.761, blue: 0.859),
                    pondWaterBot: Color(red: 0.278, green: 0.608, blue: 0.745),
                    groundShadow: Color(red: 0.165, green: 0.314, blue: 0.204).opacity(0.16),
                    seedTextColor: Color(red: 0.161, green: 0.329, blue: 0.204),
                    minimapFill: Color(red: 1.000, green: 0.984, blue: 0.953).opacity(0.90),
                    minimapStroke: Color(red: 0.745, green: 0.616, blue: 0.506).opacity(0.55),
                    minimapZoneLeft: Color(red: 0.569, green: 0.749, blue: 0.867).opacity(0.28),
                    minimapZoneMid: Color(red: 0.980, green: 0.914, blue: 0.816).opacity(0.58),
                    minimapZoneRight: Color(red: 0.643, green: 0.788, blue: 0.459).opacity(0.42),
                    minimapPrimaryTree: Color(red: 0.882, green: 0.388, blue: 0.549),
                    minimapSecondaryTree: Color(red: 0.169, green: 0.486, blue: 0.314)
                )

            case .night:
                return ForestScenePalette(
                    skyColors: [
                        Color(red: 0.086, green: 0.145, blue: 0.294),
                        Color(red: 0.141, green: 0.243, blue: 0.455),
                        Color(red: 0.220, green: 0.376, blue: 0.604),
                    ],
                    cloudFill: Color(red: 0.765, green: 0.871, blue: 0.988).opacity(0.24),
                    cloudBelly: Color(red: 0.490, green: 0.659, blue: 0.878).opacity(0.18),
                    farHillTop: Color(red: 0.169, green: 0.310, blue: 0.455).opacity(0.90),
                    farHillBot: Color(red: 0.125, green: 0.251, blue: 0.376).opacity(0.94),
                    midHillTop: Color(red: 0.184, green: 0.400, blue: 0.408).opacity(0.96),
                    midHillBot: Color(red: 0.141, green: 0.333, blue: 0.349).opacity(0.98),
                    ridgeTint: Color(red: 0.110, green: 0.235, blue: 0.353).opacity(0.68),
                    cottageWall: Color(red: 0.686, green: 0.765, blue: 0.863).opacity(0.82),
                    cottageRoof: Color(red: 0.376, green: 0.424, blue: 0.569).opacity(0.88),
                    mistColor: Color(red: 0.659, green: 0.824, blue: 0.980).opacity(0.18),
                    grassColors: [
                        Color(red: 0.224, green: 0.471, blue: 0.431),
                        Color(red: 0.184, green: 0.412, blue: 0.384),
                        Color(red: 0.216, green: 0.455, blue: 0.416),
                    ],
                    grassDapple: Color(red: 0.533, green: 0.824, blue: 0.784).opacity(0.16),
                    grassTuftStroke: Color(red: 0.125, green: 0.314, blue: 0.298).opacity(0.55),
                    terraceSide: Color(red: 0.125, green: 0.306, blue: 0.302),
                    terraceTopColors: [
                        Color(red: 0.251, green: 0.506, blue: 0.455),
                        Color(red: 0.196, green: 0.435, blue: 0.400),
                    ],
                    terraceRim: Color(red: 0.522, green: 0.808, blue: 0.761).opacity(0.45),
                    terraceTick: Color(red: 0.745, green: 0.835, blue: 0.902).opacity(0.28),
                    fenceRail: Color(red: 0.816, green: 0.882, blue: 0.941),
                    fencePostFill: Color(red: 0.882, green: 0.929, blue: 0.969),
                    fencePostStroke: Color(red: 0.545, green: 0.663, blue: 0.776),
                    plazaOuterFill: Color(red: 0.749, green: 0.824, blue: 0.886),
                    plazaOuterStroke: Color(red: 0.545, green: 0.647, blue: 0.741),
                    plazaFlagA: Color(red: 0.827, green: 0.886, blue: 0.933),
                    plazaFlagB: Color(red: 0.780, green: 0.847, blue: 0.902),
                    plazaFlagStroke: Color(red: 0.588, green: 0.686, blue: 0.776).opacity(0.65),
                    plazaInnerFill: Color(red: 0.875, green: 0.922, blue: 0.957),
                    plazaInnerStroke: Color(red: 0.663, green: 0.753, blue: 0.831),
                    plazaHalo: Color(red: 1.000, green: 0.914, blue: 0.635).opacity(0.36),
                    stoneShadow: Color(red: 0.071, green: 0.184, blue: 0.204).opacity(0.26),
                    stoneFill: Color(red: 0.835, green: 0.894, blue: 0.941),
                    stoneStroke: Color(red: 0.588, green: 0.690, blue: 0.780),
                    emptyBedFill: Color(red: 0.376, green: 0.647, blue: 0.600).opacity(0.24),
                    emptyBedStroke: Color(red: 0.569, green: 0.831, blue: 0.784).opacity(0.42),
                    emptyBedPebble: Color(red: 0.808, green: 0.878, blue: 0.933).opacity(0.75),
                    pondRimFill: Color(red: 0.780, green: 0.847, blue: 0.902),
                    pondRimStroke: Color(red: 0.545, green: 0.647, blue: 0.741),
                    pondPebble: Color(red: 0.706, green: 0.784, blue: 0.855),
                    pondWaterTop: Color(red: 0.145, green: 0.353, blue: 0.545),
                    pondWaterBot: Color(red: 0.086, green: 0.239, blue: 0.400),
                    groundShadow: Color(red: 0.047, green: 0.149, blue: 0.188).opacity(0.24),
                    seedTextColor: Color(red: 0.949, green: 0.980, blue: 0.961),
                    minimapFill: Color(red: 0.133, green: 0.220, blue: 0.353).opacity(0.88),
                    minimapStroke: Color(red: 0.522, green: 0.718, blue: 0.878).opacity(0.55),
                    minimapZoneLeft: Color(red: 0.243, green: 0.435, blue: 0.635).opacity(0.42),
                    minimapZoneMid: Color(red: 0.686, green: 0.784, blue: 0.878).opacity(0.48),
                    minimapZoneRight: Color(red: 0.220, green: 0.506, blue: 0.467).opacity(0.52),
                    minimapPrimaryTree: Color(red: 1.000, green: 0.569, blue: 0.686),
                    minimapSecondaryTree: Color(red: 0.420, green: 0.922, blue: 0.639)
                )
            }
        }
    }

    // MARK: Master 2.5D Courtyard Renderer

    private func drawYardScene(ctx rawCtx: GraphicsContext, size: CGSize, timeSec: Double) {
        let vw = size.width
        let vh = size.height
        let tod = ForestTimeOfDay.resolve(sim.skyAtmosphere)
        let palette = ForestScenePalette.forTimeOfDay(tod)

        // 1. Time-of-Day Storybook Sky, Celestial Glow, Clouds & Layered Parallax Rolling Hills
        drawSkyAndHills(in: rawCtx, size: size, timeSec: timeSec, tod: tod, palette: palette)

        // World-space transformed context
        var wCtx = rawCtx
        wCtx.translateBy(x: vw * 0.5, y: vh * 0.5)
        wCtx.scaleBy(x: sim.zoom, y: sim.zoom)
        wCtx.translateBy(x: -sim.camX, y: -sim.camY)

        drawCourtyardGround(in: wCtx, timeSec: timeSec, tod: tod, palette: palette)
        drawPicnicMat(in: wCtx, x: 1045, y: 848)
        drawLotusPond(in: wCtx, x: 1235, y: 835, timeSec: timeSec, tod: tod, palette: palette)
        drawWildflowers(in: wCtx, timeSec: timeSec, tod: tod)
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
                : Color(red: 0.16, green: 0.72, blue: 0.48)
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
        var queue: [DrawEntry] = [
            DrawEntry(footY: 468) { drawWindmill(in: $0, x: 485, y: 468, timeSec: timeSec, tod: tod, palette: palette) },
            DrawEntry(footY: 525) { drawDoghouse(in: $0, x: 345, y: 525, timeSec: timeSec, tod: tod, palette: palette) },
            DrawEntry(footY: 588) { drawOrchardSignpost(in: $0, x: 1455, y: 588, palette: palette) },
            DrawEntry(footY: 745) { drawFoodDish(in: $0, x: 255, y: 745, palette: palette) },
            DrawEntry(footY: 795) { drawToyBasket(in: $0, x: 455, y: 795, palette: palette) },
            DrawEntry(footY: 765) { drawSideTable(in: $0, x: 635, y: 765, palette: palette) },
            DrawEntry(footY: 495) { drawGardenBench(in: $0, x: 960, y: 495, palette: palette) },
            DrawEntry(footY: 785) { drawBirdbath(in: $0, x: 1755, y: 785, palette: palette) },
            DrawEntry(footY: 562) { drawGardenLantern(in: $0, x: 938, y: 562, lit: tod.isLanternLit, timeSec: timeSec, phase: 0.0, palette: palette) },
            DrawEntry(footY: 752) { drawGardenLantern(in: $0, x: 956, y: 752, lit: tod.isLanternLit, timeSec: timeSec, phase: 1.4, palette: palette) },
            DrawEntry(footY: 566) { drawGardenLantern(in: $0, x: 1304, y: 566, lit: tod.isLanternLit, timeSec: timeSec, phase: 2.6, palette: palette) },
            DrawEntry(footY: 726) { drawGardenLantern(in: $0, x: 1396, y: 726, lit: tod.isLanternLit, timeSec: timeSec, phase: 3.8, palette: palette) },
            DrawEntry(footY: sim.dogY) { drawYardDabing(in: $0, timeSec: timeSec) },
            DrawEntry(footY: sim.bird.flying ? 9999 : sim.bird.y + 1) { drawBird(in: $0, timeSec: timeSec) },
        ]

        for tree in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let ripe = store.snapshot.fruits.filter { $0.treeId == tree.id && $0.state == .ripe }
            queue.append(DrawEntry(footY: pos.y) { drawWorldTree(in: $0, tree: tree, ripeFruits: ripe, timeSec: timeSec) })
        }

        for seed in store.snapshot.fruits where seed.state == .fallen {
            queue.append(DrawEntry(footY: seed.groundY) { drawFallenSeed(in: $0, seed: seed, timeSec: timeSec, palette: palette) })
        }

        if sim.ball.active {
            queue.append(DrawEntry(footY: sim.ball.y) { drawYardBall(in: $0) })
        }

        queue.sort { $0.footY < $1.footY }
        for item in queue {
            item.draw(wCtx)
        }

        // Ambient meadow butterflies (day/morning/sunset) or luminous fireflies (night) + dandelion puffs
        drawAmbientWildlife(in: wCtx, timeSec: timeSec, tod: tod)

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
            }
        }

        // Parabolic flying picked fruits arching into bottom fruit basket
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

        // 2. Bottom-right Minimap (exact Xiaomi Growth layout)
        drawMinimap(in: rawCtx, viewSize: size, palette: palette)
    }

    private func drawSkyAndHills(in rawCtx: GraphicsContext, size: CGSize, timeSec: Double, tod: ForestTimeOfDay, palette: ForestScenePalette) {
        let vw = size.width
        let vh = size.height
        rawCtx.fill(
            Path(CGRect(x: 0, y: 0, width: vw, height: vh)),
            with: .linearGradient(Gradient(colors: palette.skyColors), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: vh * 0.62))
        )

        let sunX = vw * 0.80 - CGFloat(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.08
        let sunY = vh * (tod == .sunset ? 0.24 : 0.17)
        if tod == .night {
            // Crisp twinkling stars + warm crescent moon
            let starPts: [(CGFloat, CGFloat, CGFloat, Double)] = [
                (0.09, 0.09, 1.9, 0.2), (0.17, 0.15, 1.4, 1.1), (0.26, 0.08, 2.2, 2.3),
                (0.37, 0.14, 1.6, 0.7), (0.48, 0.09, 2.0, 1.9), (0.59, 0.17, 1.5, 3.1),
                (0.68, 0.09, 1.8, 2.6), (0.76, 0.13, 1.4, 0.9), (0.89, 0.14, 1.8, 0.4),
                (0.94, 0.08, 1.5, 1.5), (0.42, 0.21, 1.3, 2.8), (0.14, 0.23, 1.3, 1.7),
            ]
            for (sx, sy, r, ph) in starPts {
                let tw = 0.50 + 0.50 * (0.5 + 0.5 * sin(timeSec * 2.1 + ph))
                rawCtx.fill(Path(ellipseIn: CGRect(x: vw * sx - r, y: vh * sy - r, width: r * 2, height: r * 2)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(tw)))
            }
            // Occasional gentle shooting star across the upper night sky
            let meteorCycle = timeSec.truncatingRemainder(dividingBy: 18.0)
            if meteorCycle < 0.85 {
                let mp = meteorCycle / 0.85
                let mx = vw * (0.24 + CGFloat(mp) * 0.28)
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
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: sunX - 118, y: sunY - 118, width: 236, height: 236)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.97, blue: 0.82).opacity(0.32), Color.clear]), center: CGPoint(x: sunX, y: sunY), startRadius: 8, endRadius: 118)
            )
            // True geometric vector crescent moon (zero opaque cutout smudge over the glow halo)
            var crescent = Path()
            let mr: CGFloat = 20
            let startDeg: Double = 48
            let endDeg: Double = 236
            crescent.addArc(
                center: CGPoint(x: sunX, y: sunY),
                radius: mr,
                startAngle: .degrees(startDeg),
                endAngle: .degrees(endDeg),
                clockwise: false
            )
            crescent.addQuadCurve(
                to: CGPoint(
                    x: sunX + mr * CGFloat(cos(startDeg * .pi / 180.0)),
                    y: sunY + mr * CGFloat(sin(startDeg * .pi / 180.0))
                ),
                control: CGPoint(x: sunX - 11, y: sunY + 10)
            )
            crescent.closeSubpath()
            rawCtx.fill(crescent, with: .color(Color(red: 1.0, green: 0.976, blue: 0.851)))
        } else {
            let glowColor: Color = tod == .sunset
                ? Color(red: 1.0, green: 0.84, blue: 0.54).opacity(0.68)
                : Color(red: 1.0, green: 0.973, blue: 0.808).opacity(0.64)
            rawCtx.fill(
                Path(ellipseIn: CGRect(x: sunX - 210, y: sunY - 210, width: 420, height: 420)),
                with: .radialGradient(Gradient(colors: [glowColor, Color.clear]), center: CGPoint(x: sunX, y: sunY), startRadius: 10, endRadius: 210)
            )
            // Soft diagonal storybook sunbeams
            var beam = Path()
            beam.move(to: CGPoint(x: sunX - 35, y: sunY + 10))
            beam.addLine(to: CGPoint(x: sunX + 55, y: sunY + 10))
            beam.addLine(to: CGPoint(x: sunX - 150, y: vh * 0.62))
            beam.addLine(to: CGPoint(x: sunX - 285, y: vh * 0.62))
            beam.closeSubpath()
            rawCtx.fill(beam, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.18), Color.clear]), startPoint: CGPoint(x: sunX, y: sunY), endPoint: CGPoint(x: sunX - 180, y: vh * 0.62)))
        }

        // Drifting storybook clouds
        let cShift = CGFloat(-sim.camX * 0.14 + sin(timeSec * 0.12) * 16)
        drawCloud(in: rawCtx, cx: 240 + cShift, cy: vh * 0.17, r: 30, fill: palette.cloudFill, belly: palette.cloudBelly)
        drawCloud(in: rawCtx, cx: 640 + cShift, cy: vh * 0.13, r: 24, fill: palette.cloudFill, belly: palette.cloudBelly)
        drawCloud(in: rawCtx, cx: 1020 + cShift, cy: vh * 0.19, r: 32, fill: palette.cloudFill, belly: palette.cloudBelly)
        drawCloud(in: rawCtx, cx: 1420 + cShift, cy: vh * 0.14, r: 26, fill: palette.cloudFill, belly: palette.cloudBelly)
        drawCloud(in: rawCtx, cx: 1840 + cShift, cy: vh * 0.18, r: 29, fill: palette.cloudFill, belly: palette.cloudBelly)
        drawCloud(in: rawCtx, cx: 2240 + cShift, cy: vh * 0.13, r: 25, fill: palette.cloudFill, belly: palette.cloudBelly)

        // Layered parallax rolling hills aligned with world horizon y = 415
        let horizonY = CGFloat((415.0 - sim.camY) * sim.zoom) + vh * 0.5
        let farShift = CGFloat(-(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.16)
        let nearShift = CGFloat(-(sim.camX - ForestYardGeometry.worldW * 0.5) * 0.30)

        var farHill = Path()
        farHill.move(to: CGPoint(x: -120, y: horizonY + 24))
        farHill.addCurve(to: CGPoint(x: vw * 0.45 + farShift, y: horizonY - 66), control1: CGPoint(x: vw * 0.12 + farShift, y: horizonY - 78), control2: CGPoint(x: vw * 0.28 + farShift, y: horizonY - 84))
        farHill.addCurve(to: CGPoint(x: vw + 160, y: horizonY - 30), control1: CGPoint(x: vw * 0.66 + farShift, y: horizonY - 38), control2: CGPoint(x: vw * 0.84 + farShift, y: horizonY - 92))
        farHill.addLine(to: CGPoint(x: vw + 160, y: horizonY + 36))
        farHill.addLine(to: CGPoint(x: -120, y: horizonY + 36))
        farHill.closeSubpath()
        rawCtx.fill(farHill, with: .linearGradient(Gradient(colors: [palette.farHillTop, palette.farHillBot]), startPoint: CGPoint(x: 0, y: horizonY - 90), endPoint: CGPoint(x: 0, y: horizonY + 24)))

        // Distant miniature pine tree clusters & tiny hillside cottage silhouette on far ridge
        for (rx, ryOff, h) in [(0.18, -56.0, 20.0), (0.20, -58.0, 26.0), (0.22, -55.0, 18.0), (0.76, -54.0, 24.0), (0.785, -57.0, 28.0), (0.81, -52.0, 19.0)] {
            let px = vw * rx + farShift
            let py = horizonY + ryOff
            var pine = Path()
            pine.move(to: CGPoint(x: px, y: py - h))
            pine.addLine(to: CGPoint(x: px + h * 0.34, y: py))
            pine.addLine(to: CGPoint(x: px - h * 0.34, y: py))
            pine.closeSubpath()
            rawCtx.fill(pine, with: .color(palette.ridgeTint))
        }

        // Tiny storybook distant cottage on far left-center hill
        let cotX = vw * 0.35 + farShift
        let cotY = horizonY - 67
        rawCtx.fill(Path(CGRect(x: cotX - 10, y: cotY - 10, width: 20, height: 12)), with: .color(palette.cottageWall))
        var cotRoof = Path()
        cotRoof.move(to: CGPoint(x: cotX - 13, y: cotY - 9))
        cotRoof.addLine(to: CGPoint(x: cotX, y: cotY - 19))
        cotRoof.addLine(to: CGPoint(x: cotX + 13, y: cotY - 9))
        cotRoof.closeSubpath()
        rawCtx.fill(cotRoof, with: .color(palette.cottageRoof))
        if tod.isLanternLit {
            rawCtx.fill(Path(CGRect(x: cotX - 3, y: cotY - 6, width: 5, height: 5)), with: .color(Color(red: 1.0, green: 0.91, blue: 0.56).opacity(0.95)))
        }

        var midHill = Path()
        midHill.move(to: CGPoint(x: -160, y: horizonY + 28))
        midHill.addCurve(to: CGPoint(x: vw * 0.38 + nearShift, y: horizonY - 30), control1: CGPoint(x: vw * 0.10 + nearShift, y: horizonY - 46), control2: CGPoint(x: vw * 0.25 + nearShift, y: horizonY - 12))
        midHill.addCurve(to: CGPoint(x: vw * 0.78 + nearShift, y: horizonY - 38), control1: CGPoint(x: vw * 0.54 + nearShift, y: horizonY - 54), control2: CGPoint(x: vw * 0.68 + nearShift, y: horizonY - 48))
        midHill.addCurve(to: CGPoint(x: vw + 180, y: horizonY - 8), control1: CGPoint(x: vw * 0.90 + nearShift, y: horizonY - 26), control2: CGPoint(x: vw + 60, y: horizonY - 32))
        midHill.addLine(to: CGPoint(x: vw + 180, y: horizonY + 36))
        midHill.addLine(to: CGPoint(x: -160, y: horizonY + 36))
        midHill.closeSubpath()
        rawCtx.fill(midHill, with: .linearGradient(Gradient(colors: [palette.midHillTop, palette.midHillBot]), startPoint: CGPoint(x: 0, y: horizonY - 50), endPoint: CGPoint(x: 0, y: horizonY + 28)))

        // Soft dreamy meadow mist along the distant horizon behind the picket fence
        rawCtx.fill(
            Path(CGRect(x: 0, y: horizonY - 26, width: vw, height: 34)),
            with: .linearGradient(Gradient(colors: [Color.clear, palette.mistColor, Color.clear]), startPoint: CGPoint(x: 0, y: horizonY - 26), endPoint: CGPoint(x: 0, y: horizonY + 8))
        )
    }

    private func drawCloud(in ctx: GraphicsContext, cx: CGFloat, cy: CGFloat, r: CGFloat, fill: Color, belly: Color) {
        // Soft sky-tinted lower belly + fluffy sunlit cloud puffs
        ctx.fill(Path(roundedRect: CGRect(x: cx - r * 1.48, y: cy + r * 0.08, width: r * 3.05, height: r * 0.85), cornerRadius: r * 0.42), with: .color(belly))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(fill))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r * 1.55, y: cy - r * 0.5, width: r * 1.4, height: r * 1.4)), with: .color(fill))
        ctx.fill(Path(ellipseIn: CGRect(x: cx + r * 0.15, y: cy - r * 0.52, width: r * 1.5, height: r * 1.5)), with: .color(fill))
    }

    private func drawCourtyardGround(in ctx: GraphicsContext, timeSec: Double, tod: ForestTimeOfDay, palette: ForestScenePalette) {
        // Generous edge bleed keeps lawn seamless at minimum zoom (0.56x) and ultrawide fullscreen
        let bleedX: Double = 1600
        let bleedBottom: Double = 1400
        let groundRect = CGRect(
            x: -bleedX,
            y: 415,
            width: ForestYardGeometry.worldW + bleedX * 2,
            height: ForestYardGeometry.worldH - 415 + bleedBottom
        )
        ctx.fill(
            Path(groundRect),
            with: .linearGradient(
                Gradient(colors: palette.grassColors),
                startPoint: CGPoint(x: 0, y: 415),
                endPoint: CGPoint(x: 0, y: ForestYardGeometry.worldH)
            )
        )

        // Soft sunlit (or moonlit) lawn dapples & gentle painterly grass tufts
        ctx.fill(Path(ellipseIn: CGRect(x: 150, y: 505, width: 640, height: 310)), with: .color(palette.grassDapple))
        ctx.fill(Path(ellipseIn: CGRect(x: 1400, y: 455, width: 680, height: 350)), with: .color(palette.grassDapple))
        let grassTufts: [(Double, Double)] = [
            (190, 625), (310, 685), (440, 565), (590, 725), (725, 585), (815, 720),
            (1020, 545), (1250, 540), (1375, 765), (1495, 595), (1665, 565), (1895, 610),
            (1960, 740), (1685, 815), (1145, 795), (675, 840), (355, 835),
        ]
        for (gx, gy) in grassTufts {
            var tuft = Path()
            tuft.move(to: CGPoint(x: gx - 6, y: gy))
            tuft.addQuadCurve(to: CGPoint(x: gx - 9, y: gy - 7), control: CGPoint(x: gx - 7, y: gy - 4))
            tuft.move(to: CGPoint(x: gx, y: gy))
            tuft.addQuadCurve(to: CGPoint(x: gx + 1, y: gy - 9), control: CGPoint(x: gx - 1, y: gy - 5))
            tuft.move(to: CGPoint(x: gx + 6, y: gy))
            tuft.addQuadCurve(to: CGPoint(x: gx + 9, y: gy - 6), control: CGPoint(x: gx + 7, y: gy - 3))
            ctx.stroke(tuft, with: .color(palette.grassTuftStroke), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }

        // Right Zone: Elevated 阳光果坡 terrace + crisp sunlit rim + warm honey-oak steps
        ctx.fill(Path(roundedRect: CGRect(x: 1425, y: 447, width: 680, height: 413), cornerRadius: 42), with: .color(palette.terraceSide))
        let terraceTop = Path(roundedRect: CGRect(x: 1425, y: 435, width: 680, height: 405), cornerRadius: 42)
        ctx.fill(terraceTop, with: .linearGradient(Gradient(colors: palette.terraceTopColors), startPoint: CGPoint(x: 1425, y: 435), endPoint: CGPoint(x: 1425, y: 840)))
        ctx.stroke(terraceTop, with: .color(palette.terraceRim), lineWidth: 2.0)
        // Subtle terrace embankment grass-wall stone ticks along front rim
        for sx in stride(from: 1485.0, through: 2045.0, by: 56.0) {
            ctx.fill(Path(roundedRect: CGRect(x: sx, y: 843, width: 24, height: 7), cornerRadius: 3), with: .color(palette.terraceTick))
        }
        let step1 = Path(roundedRect: CGRect(x: 1404, y: 628, width: 22, height: 84), cornerRadius: 5)
        ctx.fill(step1, with: .color(Color(red: 0.902, green: 0.729, blue: 0.494)))
        ctx.stroke(step1, with: .color(Color(red: 0.678, green: 0.498, blue: 0.306)), lineWidth: 1.5)
        let step2 = Path(roundedRect: CGRect(x: 1422, y: 632, width: 22, height: 76), cornerRadius: 5)
        ctx.fill(step2, with: .color(Color(red: 0.945, green: 0.792, blue: 0.573)))
        ctx.stroke(step2, with: .color(Color(red: 0.678, green: 0.498, blue: 0.306)), lineWidth: 1.5)
        for py in [626.0, 706.0] {
            let cap = Path(ellipseIn: CGRect(x: 1403, y: py - 5, width: 12, height: 12))
            ctx.fill(cap, with: .color(Color(red: 0.875, green: 0.686, blue: 0.443)))
            ctx.stroke(cap, with: .color(Color(red: 0.647, green: 0.467, blue: 0.278)), lineWidth: 1.3)
        }

        // Empty tree planting beds (clean clover-meadow rings bordered by creamy garden pebbles)
        let usedSlots = Set(store.snapshot.trees.map(\.slot))
        for (idx, sl) in ForestYardGeometry.treeSlots.enumerated() where !usedSlots.contains(idx) && !sl.potted {
            let bed = Path(ellipseIn: CGRect(x: sl.x - 36, y: sl.y - 15, width: 72, height: 30))
            ctx.fill(bed, with: .color(palette.emptyBedFill))
            ctx.stroke(bed, with: .color(palette.emptyBedStroke), style: StrokeStyle(lineWidth: 1.4, dash: [4, 4]))
            for k in 0..<8 {
                let ang = Double(k) * (.pi / 4.0) + 0.2
                let px = sl.x + cos(ang) * 37.0
                let py = sl.y + sin(ang) * 15.5
                ctx.fill(Path(ellipseIn: CGRect(x: px - 4.2, y: py - 2.6, width: 8.4, height: 5.2)), with: .color(palette.emptyBedPebble))
            }
        }

        // Back creamy-white picket fence + fresh trailing garden ivy vines (extended for zoom-out continuity)
        ctx.fill(Path(CGRect(x: -520, y: 392, width: ForestYardGeometry.worldW + 1040, height: 7)), with: .color(palette.fenceRail))
        ctx.fill(Path(CGRect(x: -520, y: 412, width: ForestYardGeometry.worldW + 1040, height: 7)), with: .color(palette.fenceRail))
        var fx = -498.0
        while fx <= ForestYardGeometry.worldW + 498 {
            var post = Path()
            post.move(to: CGPoint(x: fx - 7, y: 428))
            post.addLine(to: CGPoint(x: fx - 7, y: 384))
            post.addLine(to: CGPoint(x: fx, y: 376))
            post.addLine(to: CGPoint(x: fx + 7, y: 384))
            post.addLine(to: CGPoint(x: fx + 7, y: 428))
            post.closeSubpath()
            ctx.fill(post, with: .color(palette.fencePostFill))
            ctx.stroke(post, with: .color(palette.fencePostStroke), lineWidth: 1.1)
            fx += 34
        }
        let vineStem = tod == .night ? Color(red: 0.28, green: 0.64, blue: 0.50).opacity(0.84) : Color(red: 0.25, green: 0.64, blue: 0.36).opacity(0.82)
        let vineLeaf = tod == .night ? Color(red: 0.36, green: 0.72, blue: 0.56).opacity(0.88) : Color(red: 0.34, green: 0.74, blue: 0.42).opacity(0.90)
        for vx in [225.0, 660.0, 1140.0, 1660.0, 1980.0] {
            var vine = Path()
            vine.move(to: CGPoint(x: vx - 46, y: 394))
            vine.addQuadCurve(to: CGPoint(x: vx, y: 407), control: CGPoint(x: vx - 22, y: 414))
            vine.addQuadCurve(to: CGPoint(x: vx + 46, y: 395), control: CGPoint(x: vx + 22, y: 415))
            ctx.stroke(vine, with: .color(vineStem), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            for (lx, ly) in [(-30.0, 404.0), (-12.0, 408.0), (14.0, 408.0), (32.0, 403.0)] {
                ctx.fill(Path(ellipseIn: CGRect(x: vx + lx - 4.5, y: ly - 3, width: 9, height: 5.5)), with: .color(vineLeaf))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: vx - 3.2, y: 403.8, width: 6.4, height: 6.4)), with: .color(Color(red: 1.0, green: 0.90, blue: 0.93)))
        }

        // Center Zone: 盆栽广场 clean limestone-cream cobblestone oval + sunlit/lantern centerpiece glow
        let plazaOuter = Path(ellipseIn: CGRect(x: 1120 - 196, y: 665 - 109, width: 392, height: 218))
        ctx.fill(plazaOuter, with: .color(palette.plazaOuterFill))
        ctx.stroke(plazaOuter, with: .color(palette.plazaOuterStroke), lineWidth: 2.6)
        // Radial border flagstones
        for k in 0..<24 {
            let ang = Double(k) * (.pi / 12.0)
            let bx = 1120.0 + cos(ang) * 180.0
            let by = 665.0 + sin(ang) * 98.0
            let flag = Path(ellipseIn: CGRect(x: bx - 14, y: by - 8, width: 28, height: 16))
            ctx.fill(flag, with: .color(k.isMultiple(of: 2) ? palette.plazaFlagA : palette.plazaFlagB))
            ctx.stroke(flag, with: .color(palette.plazaFlagStroke), lineWidth: 1.0)
        }
        let plazaInner = Path(ellipseIn: CGRect(x: 1120 - 160, y: 665 - 84, width: 320, height: 168))
        ctx.fill(plazaInner, with: .color(palette.plazaInnerFill))
        ctx.stroke(plazaInner, with: .color(palette.plazaInnerStroke), lineWidth: 1.4)
        // Warm subtle centerpiece halo around the potted primary tree
        ctx.fill(
            Path(ellipseIn: CGRect(x: 1120 - 110, y: 660 - 54, width: 220, height: 108)),
            with: .radialGradient(
                Gradient(colors: [palette.plazaHalo, Color.clear]),
                center: CGPoint(x: 1120, y: 660),
                startRadius: 10,
                endRadius: 110
            )
        )

        // Stepping stones connecting all 3 zones
        let stones: [(Double, Double, Double, Double)] = [
            (350, 610, 28, 15), (415, 645, 26, 14), (485, 678, 30, 15), (560, 682, 26, 14),
            (635, 672, 28, 14), (710, 668, 30, 15), (785, 666, 28, 14), (860, 666, 30, 15),
            (1345, 668, 28, 14), (1480, 670, 28, 14), (1555, 658, 26, 13), (1630, 675, 28, 14),
            (1710, 695, 26, 13), (1790, 682, 28, 14),
        ]
        for (sx, sy, rx, ry) in stones {
            ctx.fill(Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry + 3, width: rx * 2, height: ry * 2)), with: .color(palette.stoneShadow))
            let st = Path(ellipseIn: CGRect(x: sx - rx, y: sy - ry, width: rx * 2, height: ry * 2))
            ctx.fill(st, with: .color(palette.stoneFill))
            ctx.stroke(st, with: .color(palette.stoneStroke), lineWidth: 1.3)
        }

        // Tap-to-walk ripples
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

    private func drawLotusPond(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        // Clean sand-stone bank rim
        let rim = Path(ellipseIn: CGRect(x: -94, y: -36, width: 188, height: 74))
        ctx.fill(rim, with: .color(palette.pondRimFill))
        ctx.stroke(rim, with: .color(palette.pondRimStroke), lineWidth: 1.8)

        // Crystal-clear translucent pond water
        let water = Path(ellipseIn: CGRect(x: -82, y: -28, width: 164, height: 58))
        ctx.fill(water, with: .linearGradient(Gradient(colors: [palette.pondWaterTop, palette.pondWaterBot]), startPoint: CGPoint(x: 0, y: -28), endPoint: CGPoint(x: 0, y: 30)))

        // Two tiny golden-orange koi fish lazily swimming a figure-8 path under the water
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

        // Subtle celestial shimmer reflection on water surface
        let shimmer = 0.22 + 0.14 * sin(timeSec * 2.3)
        ctx.fill(Path(ellipseIn: CGRect(x: 24, y: -15, width: 28, height: 5)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(shimmer)))
        ctx.fill(Path(ellipseIn: CGRect(x: 32, y: -7, width: 16, height: 3.5)), with: .color(Color(red: 1.0, green: 0.98, blue: 0.88).opacity(shimmer * 0.8)))

        // Gentle concentric water ripple
        let rp = (timeSec * 0.42).truncatingRemainder(dividingBy: 1.0)
        let rrx = CGFloat(10 + rp * 34)
        let rry = CGFloat(4 + rp * 12)
        ctx.stroke(
            Path(ellipseIn: CGRect(x: 18 - rrx, y: 4 - rry, width: rrx * 2, height: rry * 2)),
            with: .color(Color.white.opacity((1 - rp) * 0.52)),
            lineWidth: 1.5
        )

        // Decorative shoreline pebbles
        for (px, py, prx, pry) in [(-78.0, 14.0, 10.0, 6.0), (-64.0, 22.0, 8.0, 5.0), (74.0, -14.0, 9.0, 5.5), (82.0, 6.0, 7.5, 4.5)] {
            ctx.fill(Path(ellipseIn: CGRect(x: px - prx, y: py - pry, width: prx * 2, height: pry * 2)), with: .color(palette.pondPebble))
        }

        // Two notched lotus lily pads + blush water lily
        let bob = CGFloat(sin(timeSec * 1.6) * 1.4)
        var pad1 = Path()
        pad1.move(to: .zero)
        pad1.addArc(center: .zero, radius: 15, startAngle: .degrees(24), endAngle: .degrees(344), clockwise: false)
        pad1.closeSubpath()
        var p1Ctx = ctx
        p1Ctx.translateBy(x: -40, y: -4 + bob)
        p1Ctx.scaleBy(x: 1.15, y: 0.62)
        p1Ctx.fill(pad1, with: .color(Color(red: 0.275, green: 0.635, blue: 0.443)))
        ctx.fill(Path(ellipseIn: CGRect(x: -24, y: 4 - bob * 0.7, width: 26, height: 14)), with: .color(Color(red: 0.325, green: 0.698, blue: 0.486)))
        // Blush water lily petals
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

        // Soft warm gingham picnic cloth (slanted perspective parallelogram)
        var cloth = Path()
        cloth.move(to: CGPoint(x: -58, y: -18))
        cloth.addLine(to: CGPoint(x: 48, y: -24))
        cloth.addLine(to: CGPoint(x: 64, y: 18))
        cloth.addLine(to: CGPoint(x: -44, y: 24))
        cloth.closeSubpath()
        ctx.fill(cloth, with: .color(Color(red: 1.000, green: 0.980, blue: 0.941)))
        ctx.stroke(cloth, with: .color(Color(red: 0.902, green: 0.761, blue: 0.635)), lineWidth: 1.5)
        // Delicate gingham stripes
        for step in stride(from: -30.0, through: 36.0, by: 22.0) {
            var stripe = Path()
            stripe.move(to: CGPoint(x: step - 10, y: -20))
            stripe.addLine(to: CGPoint(x: step + 6, y: 20))
            ctx.stroke(stripe, with: .color(Color(red: 0.949, green: 0.725, blue: 0.616).opacity(0.30)), lineWidth: 6)
        }

        // Open storybook on the picnic blanket
        var leftPage = Path()
        leftPage.move(to: CGPoint(x: -24, y: -4))
        leftPage.addLine(to: CGPoint(x: -2, y: -7))
        leftPage.addLine(to: CGPoint(x: 2, y: 9))
        leftPage.addLine(to: CGPoint(x: -18, y: 12))
        leftPage.closeSubpath()
        ctx.fill(leftPage, with: .color(Color.white))
        ctx.stroke(leftPage, with: .color(Color(red: 0.72, green: 0.68, blue: 0.62)), lineWidth: 1.0)
        var rightPage = Path()
        rightPage.move(to: CGPoint(x: -2, y: -7))
        rightPage.addLine(to: CGPoint(x: 20, y: -5))
        rightPage.addLine(to: CGPoint(x: 24, y: 11))
        rightPage.addLine(to: CGPoint(x: 2, y: 9))
        rightPage.closeSubpath()
        ctx.fill(rightPage, with: .color(Color(red: 0.992, green: 0.984, blue: 0.961)))
        ctx.stroke(rightPage, with: .color(Color(red: 0.72, green: 0.68, blue: 0.62)), lineWidth: 1.0)

        // Small warm ceramic teacup beside the book
        ctx.fill(Path(ellipseIn: CGRect(x: 24, y: -11, width: 15, height: 10)), with: .color(Color(red: 0.97, green: 0.96, blue: 0.93)))
        ctx.stroke(Path(ellipseIn: CGRect(x: 24, y: -11, width: 15, height: 10)), with: .color(Color(red: 0.74, green: 0.68, blue: 0.60)), lineWidth: 1.2)
        ctx.fill(Path(ellipseIn: CGRect(x: 26.5, y: -9.5, width: 10, height: 6.2)), with: .color(Color(red: 0.78, green: 0.58, blue: 0.36)))
    }

    private func drawFallenTreePetals(in ctx: GraphicsContext) {
        for tree in store.snapshot.trees where tree.stage >= 4 {
            let pos = ForestYardGeometry.treeSlotPosition(tree.slot)
            let petalColor = tree.species.petalColor.opacity(0.68)
            for k in 0..<5 {
                let ang = Double(tree.seed % 17 + k) * 1.25
                let dist = (pos.potted ? 58.0 : 42.0) + Double((k * 13) % 24)
                let px = pos.x + cos(ang) * dist
                let py = pos.y + (pos.potted ? 22.0 : 8.0) + sin(ang) * (dist * 0.32)
                ctx.fill(Path(ellipseIn: CGRect(x: px - 3.4, y: py - 1.9, width: 6.8, height: 3.8)), with: .color(petalColor))
            }
        }
    }

    private func drawWildflowers(in ctx: GraphicsContext, timeSec: Double, tod: ForestTimeOfDay) {
        let tufts: [(Double, Double, Color)] = [
            (258, 456, Color(red: 1.0, green: 0.97, blue: 0.76)),
            (598, 452, Color(red: 1.0, green: 0.91, blue: 0.95)),
            (855, 456, Color(red: 1.0, green: 0.98, blue: 0.86)),
            (1085, 454, Color(red: 0.93, green: 0.96, blue: 1.0)),
            (1465, 458, Color(red: 1.0, green: 0.97, blue: 0.76)),
            (1770, 456, Color(red: 1.0, green: 0.91, blue: 0.95)),
            (2065, 464, Color(red: 1.0, green: 0.98, blue: 0.86)),
            (695, 622, Color(red: 1.0, green: 0.97, blue: 0.76)),
            (995, 792, Color(red: 1.0, green: 0.92, blue: 0.96)),
            (1345, 748, Color(red: 1.0, green: 0.98, blue: 0.86)),
            (1645, 765, Color(red: 0.93, green: 0.96, blue: 1.0)),
            (1945, 760, Color(red: 1.0, green: 0.97, blue: 0.76)),
        ]
        let leafA = tod == .night ? Color(red: 0.24, green: 0.58, blue: 0.49).opacity(0.76) : Color(red: 0.30, green: 0.69, blue: 0.38).opacity(0.72)
        let leafB = tod == .night ? Color(red: 0.31, green: 0.66, blue: 0.55).opacity(0.76) : Color(red: 0.38, green: 0.76, blue: 0.44).opacity(0.72)
        let stemColor = tod == .night ? Color(red: 0.26, green: 0.60, blue: 0.49) : Color(red: 0.27, green: 0.64, blue: 0.35)
        for (idx, (wx, wy, petal)) in tufts.enumerated() {
            let wind = ForestYardGeometry.meadowWind(timeSec: timeSec, normX: wx / ForestYardGeometry.worldW)
            let sway = CGFloat(wind * 3.0 + sin(timeSec * 2.2 + Double(idx)) * 1.4)
            // Soft clover leaf base
            ctx.fill(Path(ellipseIn: CGRect(x: wx - 11, y: wy - 3, width: 12, height: 6)), with: .color(leafA))
            ctx.fill(Path(ellipseIn: CGRect(x: wx - 1, y: wy - 2, width: 12, height: 6)), with: .color(leafB))
            // Two tiny blossoms
            for (ox, oy) in [(-5.0, -7.0), (5.0, -5.0)] {
                let fx = CGFloat(wx + ox) + sway * 0.55
                let fy = CGFloat(wy + oy)
                var stem = Path()
                stem.move(to: CGPoint(x: wx + ox * 0.6, y: wy))
                stem.addLine(to: CGPoint(x: fx, y: fy))
                ctx.stroke(stem, with: .color(stemColor), lineWidth: 1.4)
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 4.2, y: fy - 4.2, width: 8.4, height: 8.4)), with: .color(petal))
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 1.8, y: fy - 1.8, width: 3.6, height: 3.6)), with: .color(Color(red: 0.99, green: 0.80, blue: 0.28)))
            }
        }
    }

    private func drawWindmill(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        // Shadow + clean limestone base plinth
        ctx.fill(Path(ellipseIn: CGRect(x: -44, y: -8, width: 92, height: 26)), with: .color(palette.groundShadow))
        let plinth = Path(ellipseIn: CGRect(x: -32, y: -6, width: 64, height: 18))
        ctx.fill(plinth, with: .color(Color(red: 0.945, green: 0.929, blue: 0.886)))
        ctx.stroke(plinth, with: .color(Color(red: 0.780, green: 0.753, blue: 0.690)), lineWidth: 1.3)

        // Tapered warm cream stucco tower
        var tower = Path()
        tower.move(to: CGPoint(x: -28, y: 4))
        tower.addLine(to: CGPoint(x: -18, y: -96))
        tower.addLine(to: CGPoint(x: 18, y: -96))
        tower.addLine(to: CGPoint(x: 28, y: 4))
        tower.closeSubpath()
        ctx.fill(tower, with: .linearGradient(Gradient(colors: [Color(red: 1.000, green: 0.988, blue: 0.953), Color(red: 0.969, green: 0.937, blue: 0.875)]), startPoint: CGPoint(x: -24, y: -50), endPoint: CGPoint(x: 24, y: -50)))
        ctx.stroke(tower, with: .color(Color(red: 0.757, green: 0.663, blue: 0.545)), lineWidth: 1.8)

        // Small arched window (glows softly warm at dusk/night)
        let winRect = Path(roundedRect: CGRect(x: -7, y: -56, width: 14, height: 20), cornerRadius: 6)
        ctx.fill(winRect, with: .color(tod.isLanternLit ? Color(red: 1.0, green: 0.91, blue: 0.56) : Color(red: 0.486, green: 0.745, blue: 0.882)))
        ctx.stroke(winRect, with: .color(Color(red: 0.663, green: 0.545, blue: 0.424)), lineWidth: 1.2)
        if tod.isLanternLit {
            ctx.fill(
                Path(ellipseIn: CGRect(x: -24, y: -70, width: 48, height: 48)),
                with: .radialGradient(Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.52).opacity(0.32), Color.clear]), center: CGPoint(x: 0, y: -46), startRadius: 4, endRadius: 24)
            )
        }

        // Fresh coastal-blue cap roof + cheerful coral pennant
        var roof = Path()
        roof.move(to: CGPoint(x: -24, y: -94))
        roof.addLine(to: CGPoint(x: 0, y: -124))
        roof.addLine(to: CGPoint(x: 24, y: -94))
        roof.closeSubpath()
        ctx.fill(roof, with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.stroke(roof, with: .color(Color(red: 0.196, green: 0.408, blue: 0.592)), lineWidth: 1.8)
        let flutter = CGFloat(sin(timeSec * 4.5) * 3.0)
        var pennant = Path()
        pennant.move(to: CGPoint(x: 0, y: -124))
        pennant.addLine(to: CGPoint(x: 0, y: -138))
        pennant.addLine(to: CGPoint(x: 16, y: -133 + flutter))
        pennant.addLine(to: CGPoint(x: 0, y: -129))
        pennant.closeSubpath()
        ctx.fill(pennant, with: .color(Color(red: 0.941, green: 0.424, blue: 0.369)))

        // 4 Rotating snowy-cream canvas sails with warm honey-oak lattice crossbars
        var hubCtx = ctx
        hubCtx.translateBy(x: 0, y: -96)
        hubCtx.rotate(by: .radians(sim.windmillAngle))
        for i in 0..<4 {
            var bladeCtx = hubCtx
            bladeCtx.rotate(by: .radians(Double(i) * .pi * 0.5))
            var arm = Path()
            arm.move(to: .zero)
            arm.addLine(to: CGPoint(x: 0, y: -58))
            bladeCtx.stroke(arm, with: .color(Color(red: 0.678, green: 0.486, blue: 0.298)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            let sail = Path(roundedRect: CGRect(x: 2, y: -56, width: 15, height: 38), cornerRadius: 3)
            bladeCtx.fill(sail, with: .color(Color(red: 1.000, green: 0.996, blue: 0.976).opacity(0.95)))
            bladeCtx.stroke(sail, with: .color(Color(red: 0.824, green: 0.745, blue: 0.624)), lineWidth: 1.1)
            for ry in [-46.0, -34.0, -24.0] {
                var rib = Path()
                rib.move(to: CGPoint(x: 2, y: ry))
                rib.addLine(to: CGPoint(x: 17, y: ry))
                bladeCtx.stroke(rib, with: .color(Color(red: 0.824, green: 0.745, blue: 0.624).opacity(0.65)), lineWidth: 1.0)
            }
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -6, y: -102, width: 12, height: 12)), with: .color(Color(red: 0.678, green: 0.486, blue: 0.298)))
    }

    private func drawOrchardSignpost(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -18, y: -4, width: 36, height: 12)), with: .color(palette.groundShadow))
        let post = Path(roundedRect: CGRect(x: -5, y: -58, width: 10, height: 60), cornerRadius: 3)
        ctx.fill(post, with: .color(Color(red: 0.855, green: 0.659, blue: 0.424)))
        ctx.stroke(post, with: .color(Color(red: 0.635, green: 0.455, blue: 0.267)), lineWidth: 1.5)

        var plank = Path()
        plank.move(to: CGPoint(x: -34, y: -52))
        plank.addLine(to: CGPoint(x: 34, y: -52))
        plank.addLine(to: CGPoint(x: 44, y: -40))
        plank.addLine(to: CGPoint(x: 34, y: -28))
        plank.addLine(to: CGPoint(x: -34, y: -28))
        plank.closeSubpath()
        ctx.fill(plank, with: .color(Color(red: 1.000, green: 0.969, blue: 0.902)))
        ctx.stroke(plank, with: .color(Color(red: 0.678, green: 0.498, blue: 0.306)), lineWidth: 1.5)
        ctx.draw(Text("阳光果坡").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.388, green: 0.267, blue: 0.169)), at: CGPoint(x: 2, y: -40))
    }

    private func drawGardenLantern(in rawCtx: GraphicsContext, x: Double, y: Double, lit: Bool, timeSec: Double, phase: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -12, y: -3, width: 24, height: 9)), with: .color(palette.groundShadow))
        let stem = Path(roundedRect: CGRect(x: -3, y: -30, width: 6, height: 32), cornerRadius: 2)
        ctx.fill(stem, with: .color(Color(red: 0.30, green: 0.39, blue: 0.42)))
        let lamp = Path(roundedRect: CGRect(x: -7, y: -42, width: 14, height: 14), cornerRadius: 4)
        ctx.fill(lamp, with: .color(lit ? Color(red: 1.0, green: 0.93, blue: 0.62) : Color(red: 0.98, green: 0.99, blue: 0.96)))
        ctx.stroke(lamp, with: .color(Color(red: 0.30, green: 0.39, blue: 0.42)), lineWidth: 1.4)
        let cap = Path(roundedRect: CGRect(x: -9, y: -45, width: 18, height: 4), cornerRadius: 2)
        ctx.fill(cap, with: .color(Color(red: 0.24, green: 0.33, blue: 0.37)))

        if lit {
            let flicker = 0.88 + 0.12 * sin(timeSec * 2.8 + phase)
            let haloR: CGFloat = CGFloat(64.0 * flicker)
            // Warm cozy golden glow pool cast onto the ground beneath the lantern
            ctx.fill(
                Path(ellipseIn: CGRect(x: -44, y: -12, width: 88, height: 28)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.91, blue: 0.56).opacity(0.42 * flicker), Color.clear]),
                    center: CGPoint(x: 0, y: 2),
                    startRadius: 2,
                    endRadius: 44
                )
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: -haloR, y: -35 - haloR, width: haloR * 2, height: haloR * 2)),
                with: .radialGradient(
                    Gradient(colors: [Color(red: 1.0, green: 0.89, blue: 0.50).opacity(0.52 * flicker), Color.clear]),
                    center: CGPoint(x: 0, y: -35),
                    startRadius: 4,
                    endRadius: haloR
                )
            )
        }
    }

    private func drawAmbientWildlife(in ctx: GraphicsContext, timeSec: Double, tod: ForestTimeOfDay) {
        if tod == .night {
            // Soft floating fireflies over the meadow
            let anchors: [(Double, Double, Double)] = [
                (680, 610, 0.0), (1050, 560, 1.3), (1245, 795, 2.5), (1640, 580, 3.7), (1890, 625, 4.9),
            ]
            for (ax, ay, ph) in anchors {
                let fx = ax + sin(timeSec * 0.62 + ph) * 65
                let fy = ay + cos(timeSec * 0.85 + ph * 1.3) * 28
                let pulse = 0.45 + 0.55 * (0.5 + 0.5 * sin(timeSec * 2.8 + ph * 2.0))
                ctx.fill(
                    Path(ellipseIn: CGRect(x: fx - 14, y: fy - 14, width: 28, height: 28)),
                    with: .radialGradient(Gradient(colors: [Color(red: 0.98, green: 0.93, blue: 0.52).opacity(0.42 * pulse), Color.clear]), center: CGPoint(x: fx, y: fy), startRadius: 1, endRadius: 14)
                )
                ctx.fill(Path(ellipseIn: CGRect(x: fx - 2.6, y: fy - 2.6, width: 5.2, height: 5.2)), with: .color(Color(red: 1.0, green: 0.97, blue: 0.72).opacity(0.9 * pulse)))
            }
        } else {
            // Two delicate storybook butterflies meandering across orchard blossoms
            let butterflies: [(Double, Double, Double, Color)] = [
                (1180, 540, 0.0, Color(red: 0.98, green: 0.86, blue: 0.48)),
                (1760, 520, 2.4, Color(red: 0.72, green: 0.88, blue: 0.98)),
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

        // Gentle drifting dandelion puffs
        for i in 0..<3 {
            let ph = Double(i) * 2.1
            let progress = (timeSec * 0.045 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
            let dx = 160 + progress * 1900
            let dy = 390 + Double(i) * 55 + sin(timeSec * 0.9 + ph) * 24
            let alpha = sin(progress * .pi) * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 3.2, y: dy - 3.2, width: 6.4, height: 6.4)), with: .color(Color.white.opacity(alpha)))
            ctx.fill(Path(ellipseIn: CGRect(x: dx - 1.2, y: dy - 1.2, width: 2.4, height: 2.4)), with: .color(Color(red: 0.95, green: 0.90, blue: 0.72).opacity(alpha)))
        }
    }

    private func drawDoghouse(in rawCtx: GraphicsContext, x: Double, y: Double, timeSec: Double, tod: ForestTimeOfDay, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)

        ctx.fill(Path(ellipseIn: CGRect(x: -96, y: -22, width: 204, height: 68)), with: .color(palette.groundShadow))

        // Woven welcome doormat in front of doorway
        let mat = Path(roundedRect: CGRect(x: -38, y: 12, width: 76, height: 22), cornerRadius: 6)
        ctx.fill(mat, with: .color(Color(red: 0.929, green: 0.788, blue: 0.588)))
        ctx.stroke(mat, with: .color(Color(red: 0.729, green: 0.569, blue: 0.388)), lineWidth: 1.4)

        // Miniature warm terracotta chimney on right roof slope + gentle cozy evening puffs
        let chimney = Path(roundedRect: CGRect(x: 34, y: -148, width: 20, height: 34), cornerRadius: 3)
        ctx.fill(chimney, with: .color(Color(red: 0.882, green: 0.588, blue: 0.459)))
        ctx.stroke(chimney, with: .color(Color(red: 0.663, green: 0.412, blue: 0.314)), lineWidth: 1.5)
        if tod.isLanternLit {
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
        // Subtle horizontal timber plank lines
        for ly in [-72.0, -48.0, -24.0] {
            var seam = Path()
            seam.move(to: CGPoint(x: -76, y: ly))
            seam.addLine(to: CGPoint(x: 76, y: ly))
            ctx.stroke(seam, with: .color(Color(red: 0.816, green: 0.678, blue: 0.494).opacity(0.45)), lineWidth: 1.1)
        }
        ctx.stroke(wall, with: .color(Color(red: 0.722, green: 0.549, blue: 0.365)), lineWidth: 2.2)

        // Cozy round side porthole window (warmly lit at dusk/night)
        let porthole = Path(ellipseIn: CGRect(x: 44, y: -64, width: 22, height: 22))
        ctx.fill(porthole, with: .color(tod.isLanternLit ? Color(red: 1.0, green: 0.92, blue: 0.58) : Color(red: 0.64, green: 0.85, blue: 0.94)))
        ctx.stroke(porthole, with: .color(Color(red: 0.678, green: 0.514, blue: 0.341)), lineWidth: 1.7)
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
        ctx.stroke(roof, with: .color(Color(red: 0.180, green: 0.376, blue: 0.561)), lineWidth: 2.3)

        let plate = Path(roundedRect: CGRect(x: -27, y: -107, width: 54, height: 18), cornerRadius: 9)
        ctx.fill(plate, with: .color(Color(red: 1.0, green: 0.992, blue: 0.969)))
        ctx.stroke(plate, with: .color(Color(red: 0.722, green: 0.549, blue: 0.365)), lineWidth: 1.4)
        ctx.draw(Text("大饼家").font(.system(size: 14, weight: .bold)).foregroundStyle(Color(red: 0.365, green: 0.247, blue: 0.161)), at: CGPoint(x: 0, y: -98))
    }

    private func drawCushion(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -62, y: -21, width: 124, height: 54)), with: .color(palette.groundShadow))
        let outer = Path(ellipseIn: CGRect(x: -56, y: -26, width: 112, height: 48))
        ctx.fill(outer, with: .color(Color(red: 0.388, green: 0.655, blue: 0.808)))
        ctx.stroke(outer, with: .color(Color(red: 0.255, green: 0.486, blue: 0.635)), lineWidth: 1.8)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -21, width: 84, height: 34)), with: .color(Color(red: 1.000, green: 0.992, blue: 0.969)))
    }

    private func drawFoodDish(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -42, y: -11, width: 84, height: 32)), with: .color(palette.groundShadow))
        let tray = Path(roundedRect: CGRect(x: -36, y: -12, width: 72, height: 18), cornerRadius: 6)
        ctx.fill(tray, with: .color(Color(red: 0.910, green: 0.741, blue: 0.522)))
        ctx.stroke(tray, with: .color(Color(red: 0.678, green: 0.498, blue: 0.314)), lineWidth: 1.5)
        ctx.fill(Path(ellipseIn: CGRect(x: -31, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.fill(Path(ellipseIn: CGRect(x: 1, y: -17, width: 30, height: 14)), with: .color(Color(red: 0.306, green: 0.557, blue: 0.761)))
        ctx.fill(Path(ellipseIn: CGRect(x: 4.5, y: -14.8, width: 23, height: 9.6)), with: .color(Color(red: 0.522, green: 0.878, blue: 0.965)))
    }

    private func drawToyBasket(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -30, y: -9, width: 60, height: 26)), with: .color(palette.groundShadow))
        var body = Path()
        body.move(to: CGPoint(x: -26, y: -20))
        body.addLine(to: CGPoint(x: -20, y: 4))
        body.addQuadCurve(to: CGPoint(x: 20, y: 4), control: CGPoint(x: 0, y: 12))
        body.addLine(to: CGPoint(x: 26, y: -20))
        body.closeSubpath()
        ctx.fill(body, with: .color(Color(red: 0.933, green: 0.745, blue: 0.486)))
        ctx.stroke(body, with: .color(Color(red: 0.706, green: 0.514, blue: 0.286)), lineWidth: 1.7)
    }

    private func drawSideTable(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -52, y: -18, width: 112, height: 48)), with: .color(palette.groundShadow))
        for (lx, ly) in [(-34.0, -8.0), (34.0, -8.0), (0.0, 12.0)] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: ly - 44))
            leg.addLine(to: CGPoint(x: lx, y: ly))
            ctx.stroke(leg, with: .color(Color(red: 0.808, green: 0.529, blue: 0.306)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: -54, y: -71, width: 108, height: 48)), with: .color(Color(red: 0.902, green: 0.620, blue: 0.376)))
        ctx.fill(Path(ellipseIn: CGRect(x: -46, y: -66.5, width: 92, height: 39)), with: .color(Color(red: 0.996, green: 0.992, blue: 0.976).opacity(0.96)))
    }

    private func drawGardenBench(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -72, y: -12, width: 144, height: 40)), with: .color(palette.groundShadow))
        for lx in [-50.0, 50.0] {
            var leg = Path()
            leg.move(to: CGPoint(x: lx, y: -44))
            leg.addLine(to: CGPoint(x: lx, y: 6))
            ctx.stroke(leg, with: .color(Color(red: 0.282, green: 0.392, blue: 0.416)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        let back = Path(roundedRect: CGRect(x: -64, y: -50, width: 128, height: 16), cornerRadius: 4)
        ctx.fill(back, with: .color(Color(red: 0.929, green: 0.745, blue: 0.514)))
        ctx.stroke(back, with: .color(Color(red: 0.678, green: 0.498, blue: 0.306)), lineWidth: 1.6)
        let seat = Path(roundedRect: CGRect(x: -68, y: -26, width: 136, height: 16), cornerRadius: 4)
        ctx.fill(seat, with: .color(Color(red: 0.965, green: 0.808, blue: 0.588)))
        ctx.stroke(seat, with: .color(Color(red: 0.678, green: 0.498, blue: 0.306)), lineWidth: 1.6)
    }

    private func drawBirdbath(in rawCtx: GraphicsContext, x: Double, y: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: y)
        var ctx = rawCtx
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: sc, y: sc)
        ctx.fill(Path(ellipseIn: CGRect(x: -32, y: -7, width: 64, height: 26)), with: .color(palette.groundShadow))
        let stem = Path(roundedRect: CGRect(x: -10, y: -44, width: 20, height: 48), cornerRadius: 6)
        ctx.fill(stem, with: .color(Color(red: 0.961, green: 0.973, blue: 0.965)))
        ctx.stroke(stem, with: .color(Color(red: 0.729, green: 0.784, blue: 0.773)), lineWidth: 1.6)
        let basin = Path(ellipseIn: CGRect(x: -34, y: -58, width: 68, height: 28))
        ctx.fill(basin, with: .color(Color(red: 0.961, green: 0.973, blue: 0.965)))
        ctx.stroke(basin, with: .color(Color(red: 0.729, green: 0.784, blue: 0.773)), lineWidth: 1.6)
        ctx.fill(Path(ellipseIn: CGRect(x: -27, y: -55, width: 54, height: 20)), with: .color(Color(red: 0.459, green: 0.863, blue: 0.941)))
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

    private func drawFallenSeed(in ctx: GraphicsContext, seed: ForestFruitInstance, timeSec: Double, palette: ForestScenePalette) {
        let sc = ForestYardGeometry.depthScale(y: seed.groundY)
        let r = CGFloat(11.5 * sc)
        let gx = CGFloat(seed.groundX)
        let gy = CGFloat(seed.groundY)

        ctx.fill(Path(ellipseIn: CGRect(x: gx - r * 1.25, y: gy + r * 0.4, width: r * 2.5, height: r * 0.72)), with: .color(palette.groundShadow))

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
                .foregroundStyle(palette.seedTextColor),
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

    private func drawMinimap(in ctx: GraphicsContext, viewSize: CGSize, palette: ForestScenePalette) {
        let mw: CGFloat = 136
        let mh: CGFloat = 42
        let mx = viewSize.width - mw - 14
        let my = viewSize.height - mh - 52

        let box = Path(roundedRect: CGRect(x: mx, y: my, width: mw, height: mh), cornerRadius: 11)
        ctx.fill(box, with: .color(palette.minimapFill))
        ctx.stroke(box, with: .color(palette.minimapStroke), lineWidth: 1.4)

        // 3 zone tint blocks
        ctx.fill(Path(CGRect(x: mx + 4, y: my + 14, width: mw * 0.33, height: mh - 18)), with: .color(palette.minimapZoneLeft))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.33, y: my + 14, width: mw * 0.30, height: mh - 18)), with: .color(palette.minimapZoneMid))
        ctx.fill(Path(CGRect(x: mx + 4 + mw * 0.63, y: my + 14, width: mw * 0.32, height: mh - 18)), with: .color(palette.minimapZoneRight))

        let toMx: (Double) -> CGFloat = { wx in mx + 4 + CGFloat(wx / ForestYardGeometry.worldW) * (mw - 8) }
        let toMy: (Double) -> CGFloat = { wy in my + 4 + CGFloat(wy / ForestYardGeometry.worldH) * (mh - 8) }

        for t in store.snapshot.trees {
            let pos = ForestYardGeometry.treeSlotPosition(t.slot)
            let tx = toMx(pos.x)
            let ty = toMy(pos.y)
            ctx.fill(Path(ellipseIn: CGRect(x: tx - 3, y: ty - 3, width: 6, height: 6)), with: .color(t.isPrimary ? palette.minimapPrimaryTree : palette.minimapSecondaryTree))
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
