import SwiftUI

// MARK: - Faithful 1:1 Knitted Plush Dabing Canvas Renderer + Distinct Action Animations

struct StageYarnBallView: View {
    let ball: DabingYarnBall
    let scarf: DabingScarfStyle
    let onTap: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            let heightAboveFloor = max(0, ball.floorY - ball.y)
            let shScale = max(0.35, 1.0 - heightAboveFloor / 260.0)
            Ellipse()
                .fill(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.18 * shScale))
                .frame(width: CGFloat(ball.radius * 2.1 * shScale), height: CGFloat(ball.radius * 0.65 * shScale))
                .position(x: ball.x, y: ball.floorY + ball.radius * 0.9)
                .allowsHitTesting(false)

            Canvas { ctx, size in
                let r = min(size.width, size.height) * 0.44
                ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
                ctx.rotate(by: .radians(ball.rotation))
                let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
                ctx.fill(circle, with: .radialGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), center: CGPoint(x: -r * 0.3, y: -r * 0.3), startRadius: 1, endRadius: r * 1.2))
                ctx.stroke(circle, with: .color(scarf.dark), lineWidth: 1.4)
                var t1 = Path()
                t1.addArc(center: CGPoint(x: -2.5, y: -2.5), radius: r * 0.68, startAngle: .radians(0.2), endAngle: .radians(2.5), clockwise: false)
                ctx.stroke(t1, with: .color(.white.opacity(0.72)), lineWidth: 1.8)
                var t2 = Path()
                t2.addArc(center: CGPoint(x: 3.0, y: 2.5), radius: r * 0.56, startAngle: .radians(3.2), endAngle: .radians(5.6), clockwise: false)
                ctx.stroke(t2, with: .color(.white.opacity(0.72)), lineWidth: 1.8)
                var t3 = Path()
                t3.addArc(center: CGPoint(x: -1.0, y: 3.0), radius: r * 0.42, startAngle: .radians(1.0), endAngle: .radians(3.6), clockwise: false)
                ctx.stroke(t3, with: .color(scarf.light.opacity(0.85)), lineWidth: 1.3)
            }
            .frame(width: CGFloat(ball.radius * 2.4), height: CGFloat(ball.radius * 2.4))
            .contentShape(Circle())
            .position(x: ball.x, y: ball.y)
            .onTapGesture(perform: onTap)
            .help("点一下再把毛线球扔出去！")
        }
    }
}

enum DabingYardPose {
    case walk(facingLeft: Bool, isWalking: Bool, isSprinting: Bool)
    case sit(blissful: Bool)
    case eat
    case happy
    case drink, groom, stretch, cheer, wave, spin
    case sleep(flipX: Bool)
}

struct DabingSpriteCanvas: View {
    let timeSec: Double
    let mode: DabingPetMode
    let fetchPhase: DabingFetchPhase
    let focusActive: Bool
    var isPerchedOnFocus: Bool = false
    let settings: DabingPetSettings
    let scarf: DabingScarfStyle
    var outfitId: String = "none"
    let flipX: Bool
    let isDragging: Bool
    var forestWalkPhase: Double? = nil
    var forestDrawScale: CGFloat? = nil
    let dragSwingAngle: Double
    let landingBounceAge: Double?
    let pawSwatAge: Double?
    let lookOffset: CGPoint
    let actionElapsed: Double
    let snackFlight: DabingSnackFlight?
    let particles: [DabingParticle]
    var voiceVisualState: DabingVoiceVisualState = .none
    var voiceLevel: Double = 0
    var christmasSeason: Bool = false
    var activeFestival: XiaoyaActiveFestival = .none
    var isAirborne = false
    var trick: DabingTrick? = nil

    private var resolvedFestival: XiaoyaActiveFestival {
        activeFestival != .none ? activeFestival : (christmasSeason ? .christmas : .none)
    }

    /// Shared world-space renderer so Little Forest renders the exact same knitted plush Dabing
    /// (same V-knit stitches, flared boots, folded ears, tasseled scarf, and head accessories).
    func drawInWorld(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat, yardPose: DabingYardPose) {
        switch yardPose {
        case .walk(let facingLeft, let isWalking, let isSprinting):
            drawSideWalkingDabing(in: &ctx, x: x, y: y, scale: scale, facingLeft: facingLeft, isWalking: isWalking, isSprinting: isSprinting)
        case .sit(let blissful):
            drawThreeQuarterSeatedDabing(in: &ctx, x: x, y: y, scale: scale, blissful: blissful)
        case .eat:
            drawEatingSnackDabing(in: &ctx, x: x, y: y, scale: scale)
        case .happy, .cheer:
            drawFrontCheeringDabing(in: &ctx, x: x, y: y, scale: scale)
        case .drink:
            drawDrinkingDabing(in: &ctx, x: x, y: y, scale: scale)
        case .groom:
            drawGroomingDabing(in: &ctx, x: x, y: y, scale: scale)
        case .stretch:
            drawStretchingDabing(in: &ctx, x: x, y: y, scale: scale, facingLeft: flipX)
        case .wave:
            drawThreeQuarterSeatedDabing(in: &ctx, x: x, y: y, scale: scale, blissful: false, waving: true)
        case .spin:
            drawSpin(in: &ctx, x: x, y: y, scale: scale)
        case .sleep(let flipX):
            drawCurledCompanionDabing(in: &ctx, x: x, y: y, scale: scale, flipX: flipX)
        }
    }

    private let greyLight = Color(red: 0.863, green: 0.851, blue: 0.839)
    private let greyMain = Color(red: 0.784, green: 0.773, blue: 0.765)
    private let greyDark = Color(red: 0.671, green: 0.655, blue: 0.643)
    private let greyStroke = Color(red: 0.431, green: 0.412, blue: 0.400)
    private let knitMark = Color(red: 0.384, green: 0.361, blue: 0.345, opacity: 0.22)
    private let whiteMain = Color(red: 0.969, green: 0.957, blue: 0.933)
    private let whiteShade = Color(red: 0.902, green: 0.882, blue: 0.847)
    private let whiteKnit = Color(red: 0.651, green: 0.620, blue: 0.573, opacity: 0.24)
    private let blueSoft = Color(red: 0.647, green: 0.788, blue: 0.827)
    private let blueShade = Color(red: 0.533, green: 0.694, blue: 0.741)
    private let blueKnit = Color(red: 0.306, green: 0.471, blue: 0.518, opacity: 0.22)
    private let tasselLight = Color(red: 0.667, green: 0.659, blue: 0.667)
    private let tasselDark = Color(red: 0.529, green: 0.518, blue: 0.525)
    private let brown = Color(red: 0.541, green: 0.384, blue: 0.294)
    private let tonguePink = Color(red: 0.93, green: 0.50, blue: 0.54)
    private let eyeDark = Color(red: 0.141, green: 0.078, blue: 0.051)
    private let eyeRim = Color(red: 0.357, green: 0.208, blue: 0.125)
    private let blush = Color(red: 0.957, green: 0.596, blue: 0.494, opacity: 0.26)
    private let blushStrong = Color(red: 0.957, green: 0.486, blue: 0.434, opacity: 0.44)

    var body: some View {
        Canvas { rawCtx, _ in
            let sf = settings.scalePreset.factor
            var ctx = rawCtx
            ctx.scaleBy(x: sf, y: sf)

            let logicalW = NativeDabingPetController.baseCanvasWidth
            let logicalH = NativeDabingPetController.baseCanvasHeight
            let cx = logicalW * 0.5
            let groundY = logicalH - 18

            // Compute landing squash & stretch anchored at groundY
            var petCtx = ctx
            if let age = landingBounceAge, settings.enablePhysics {
                let damp = exp(-7.5 * age) * cos(age * 20.0)
                let squashX = CGFloat(1.0 + 0.14 * damp)
                let squashY = CGFloat(1.0 - 0.14 * damp)
                petCtx.translateBy(x: cx, y: groundY)
                petCtx.scaleBy(x: squashX, y: squashY)
                petCtx.translateBy(x: -cx, y: -groundY)
            }

            if let walkPhase = forestWalkPhase {
                let spriteScale = (forestDrawScale ?? (sf * 0.98)) / max(0.01, sf)
                drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: spriteScale, facingLeft: flipX, isWalking: true, isSprinting: false, explicitWalkCycle: walkPhase)
            } else if isDragging && settings.enablePhysics {
                drawDanglingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, swingAngle: dragSwingAngle)
            } else if let trick {
                let pose: DabingYardPose
                switch trick {
                case .wave: pose = .wave
                case .spin: pose = .spin
                case .stretch: pose = .stretch
                }
                drawInWorld(in: &petCtx, x: cx, y: groundY, scale: 0.98, yardPose: pose)
            } else {
                switch mode {
                case .patrol:
                    drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true)
                case .play:
                    switch fetchPhase {
                    case .watchingThrow:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: false)
                    case .chasing:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true, isSprinting: true)
                    case .catching:
                        drawPlayingYarnDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX)
                    case .returning:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true, isSprinting: false, carryingBallInMouth: true)
                    case .returned, .idle:
                        drawFrontCheeringDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                    }
                case .snack:
                    drawEatingSnackDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                case .drink:
                    drawDrinkingDabing(in: &petCtx, x: cx + 16, y: groundY, scale: 0.98)
                case .groom:
                    drawGroomingDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0)
                case .stretch:
                    drawStretchingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX)
                case .happy:
                    drawFrontCheeringDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                case .petting:
                    drawThreeQuarterSeatedDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0, blissful: true)
                case .sleep:
                    drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                case .rest, .curious:
                    if voiceVisualState != .none && !isPerchedOnFocus {
                        drawThreeQuarterSeatedDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0, blissful: false)
                    } else if isPerchedOnFocus {
                        drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                    } else {
                        switch settings.anglePreference {
                        case .curled:
                            drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                        case .side:
                            drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: false)
                        case .auto, .front:
                            drawThreeQuarterSeatedDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0, blissful: false)
                        }
                    }
                }
            }

            if let sf = snackFlight {
                let u = min(1, max(0, sf.progress))
                let sx = 24 + (cx - 24) * u
                let sy = 40 + (groundY - 62 - 40) * u - sin(u * .pi) * 54
                ctx.draw(Text(sf.emoji).font(.system(size: 22)), at: CGPoint(x: sx, y: sy))
            }

            for p in particles {
                let alpha = max(0, 1 - p.life / p.maxLife)
                var pCtx = ctx
                pCtx.opacity = alpha
                switch p.kind {
                case .dust:
                    let r = CGFloat(p.size * (0.6 + (p.life / p.maxLife) * 0.5))
                    pCtx.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color(red: 0.71, green: 0.77, blue: 0.73).opacity(0.55))
                    )
                case .crumb:
                    let r = CGFloat(p.size * 0.5)
                    pCtx.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color(red: 0.90, green: 0.66, blue: 0.34))
                    )
                case .heart:
                    pCtx.draw(Text("♥").font(.system(size: p.size, weight: .bold)).foregroundStyle(Color(red: 0.89, green: 0.42, blue: 0.55)), at: CGPoint(x: p.x, y: p.y))
                case .star:
                    pCtx.draw(Text("✦").font(.system(size: p.size, weight: .bold)).foregroundStyle(Color(red: 0.89, green: 0.65, blue: 0.18)), at: CGPoint(x: p.x, y: p.y))
                case .zzz:
                    pCtx.draw(Text("z").font(.system(size: p.size, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.36, green: 0.49, blue: 0.58)), at: CGPoint(x: p.x, y: p.y))
                case .drop:
                    let r = CGFloat(p.size * 0.42)
                    var drop = Path()
                    drop.move(to: CGPoint(x: p.x, y: p.y - r * 1.35))
                    drop.addQuadCurve(
                        to: CGPoint(x: p.x, y: p.y + r),
                        control: CGPoint(x: p.x + r * 1.15, y: p.y + r * 0.35)
                    )
                    drop.addQuadCurve(
                        to: CGPoint(x: p.x, y: p.y - r * 1.35),
                        control: CGPoint(x: p.x - r * 1.15, y: p.y + r * 0.35)
                    )
                    pCtx.fill(drop, with: .color(Color(red: 0.28, green: 0.64, blue: 0.90)))
                case .snow:
                    let r = CGFloat(p.size * 0.48)
                    var sfCtx = pCtx
                    sfCtx.translateBy(x: p.x, y: p.y)
                    sfCtx.rotate(by: .radians(p.life * 2.4))
                    var sp = Path()
                    for k in 0..<3 {
                        let ang = Double(k) * .pi / 3.0
                        let dx = CGFloat(cos(ang)) * r
                        let dy = CGFloat(sin(ang)) * r
                        sp.move(to: CGPoint(x: -dx, y: -dy))
                        sp.addLine(to: CGPoint(x: dx, y: dy))
                    }
                    sfCtx.stroke(sp, with: .color(Color(red: 0.72, green: 0.87, blue: 0.99)), style: StrokeStyle(lineWidth: max(1.2, r * 0.28), lineCap: .round))
                    sfCtx.fill(Path(ellipseIn: CGRect(x: -r * 0.28, y: -r * 0.28, width: r * 0.56, height: r * 0.56)), with: .color(.white))
                }
            }
        }
    }

    // MARK: A. Dedicated Playing-Yarn Pose (Dynamic Ball Tracking + Paw Swat + Pounce Lean)

    private func drawPlayingYarnDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool) {
        let shiftX: CGFloat = 0
        let swatPulse: Double = {
            guard let age = pawSwatAge else { return 0.5 }
            return sin(min(1.0, age / 0.36) * .pi)
        }()
        let crouch = CGFloat(4.5) * s
        let wag = sin(timeSec * 18.0) * 0.34
        let strokeW = max(1.15, 1.55 * s)
        let headAim: Double = 0.22

        var ctx = rootCtx
        ctx.translateBy(x: x + shiftX, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 4 * s - 10 * s, width: 72 * s, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
        )

        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        // Back legs planted in athletic pounce stance
        drawFlaredKnitLeg(in: &ctx, x: -20 * s, y: -26 * s + crouch * 0.4, w: 18 * s, h: 31 * s, angle: 0.26, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: -24 * s, y: -25 * s + crouch * 0.4, w: 18.5 * s, h: 31 * s, angle: 0.14, isBack: false)

        // Fast wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: -30 * s, y: -42 * s + crouch * 0.5)
        tailCtx.rotate(by: .radians(-0.55 + wag))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -22 * s, y: -3 * s), control: CGPoint(x: -14 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -12 * s, y: 6 * s), control: CGPoint(x: -24 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -26.5 * s, y: -9.5 * s, width: 17 * s, height: 17 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Forward-leaning torso (pounce angle)
        var bodyCtx = ctx
        bodyCtx.translateBy(x: 0, y: crouch * 0.6)
        bodyCtx.rotate(by: .radians(0.08 - swatPulse * 0.14))

        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -30 * s, y: -42 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 6 * s, y: -46 * s), control: CGPoint(x: -10 * s, y: -37 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 11 * s, y: -66 * s), control: CGPoint(x: 10 * s, y: -58 * s))
        torsoPath.addLine(to: CGPoint(x: 27 * s, y: -64 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 30 * s, y: -37 * s), control: CGPoint(x: 30 * s, y: -52 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 12 * s, y: -19 * s), control: CGPoint(x: 28 * s, y: -20 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -25 * s, y: -23 * s), control: CGPoint(x: -12 * s, y: -18 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -30 * s, y: -42 * s), control: CGPoint(x: -35 * s, y: -31 * s))
        torsoPath.closeSubpath()
        bodyCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -32 * s, y: -64 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -38 * s, y: -52 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -47 * s, width: 22 * s, height: 28 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -35 * s, y: -66 * s, width: 68 * s, height: 50 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // Far front paw braced; Near front paw SWATTING UPWARD toward the yarn ball!
        drawFlaredKnitLeg(in: &bodyCtx, x: 14 * s, y: -27 * s, w: 17.5 * s, h: 31 * s, angle: -0.18, isBack: true)
        let swatAngle = -0.85 - swatPulse * 1.45 - max(0, -headAim) * 0.65
        drawFlaredKnitLeg(in: &bodyCtx, x: 16 * s, y: -34 * s, w: 18.5 * s, h: 30 * s, angle: swatAngle, isBack: false)

        // Scarf fluttering eagerly
        drawTwoTailScarf(in: &bodyCtx, x: 19 * s, y: -54 * s, s: 28 * s, sway: sin(timeSec * 12) * 0.14 + swatPulse * 0.2, longLen: 42 * s, shortLen: 20 * s, strokeW: strokeW)

        // Head locked onto the yarn ball!
        var headCtx = bodyCtx
        headCtx.translateBy(x: 22 * s, y: -72 * s)
        headCtx.rotate(by: .radians(headAim))

        let headRect = CGRect(x: -19.5 * s, y: -20 * s, width: 39 * s, height: 38 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 21 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.2 * s, width: 29 * s, height: 24.4 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Nose + excited open playful grin
        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: -2.6 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var mouth = Path()
        mouth.move(to: CGPoint(x: 24 * s, y: 3.5 * s))
        mouth.addLine(to: CGPoint(x: 23.5 * s, y: 8.0 * s))
        mouth.move(to: CGPoint(x: 15 * s, y: 7.5 * s))
        mouth.addQuadCurve(to: CGPoint(x: 28 * s, y: 7.0 * s), control: CGPoint(x: 22 * s, y: 13.5 * s))
        headCtx.stroke(mouth, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        // Playful little tongue peeking out
        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: 8.5 * s, width: 5.2 * s, height: 4.5 * s)), with: .color(tonguePink))

        // Wide focused eyes tracking the ball
        let gaze = CGPoint(x: 0.65, y: max(-0.85, min(0.6, sin(headAim))))
        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.5 * s, r: 3.5 * s, style: .open, gaze: gaze)
        drawKnitEye(in: &headCtx, x: 18.5 * s, y: -8.5 * s, r: 2.7 * s, style: .open, gaze: gaze)

        // Ear perked back with excitement
        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -9 * s, s: 38 * s, rot: 0.42 + swatPulse * 0.25, dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: B. Dedicated Eating-Snack Pose (Phase 1: Catch -> Phase 2: Chomping -> Phase 3: Lip-Licking Bliss)

    private func drawEatingSnackDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let isCatching = (snackFlight != nil)
        let isLicking = (!isCatching && actionElapsed >= 1.95)
        let chewPhase = sin(timeSec * 16.5)
        let chewPuff = (isCatching || isLicking) ? 0.0 : max(0, chewPhase)
        let headBob = isCatching ? -4.0 * s : (isLicking ? sin(timeSec * 4.5) * 1.6 * s : CGFloat(abs(chewPhase)) * 3.4 * s)
        let wag = sin(timeSec * (isCatching ? 14 : (isLicking ? 11 : 18))) * 0.28
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        // Tail wagging happily
        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        // Seated back feet
        for (px, py, rot) in [(-20 * s, -11 * s, -0.18), (20 * s, -11 * s, 0.18)] {
            var footCtx = ctx
            footCtx.translateBy(x: px, y: py)
            footCtx.rotate(by: .radians(rot))
            let fp = Path(ellipseIn: CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s))
            footCtx.fill(fp, with: .color(whiteShade))
            footCtx.stroke(fp, with: .color(greyStroke), lineWidth: strokeW * 0.85)
        }

        // Torso
        let torsoRect = CGRect(x: -24 * s, y: -54 * s, width: 48 * s, height: 42 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Front paws: raised eagerly while catching, or patting tummy/holding crumbs while chewing!
        if isCatching {
            drawFlaredKnitLeg(in: &ctx, x: -18 * s, y: -38 * s, w: 15 * s, h: 25 * s, angle: 1.55, isBack: false)
            drawFlaredKnitLeg(in: &ctx, x: 18 * s, y: -38 * s, w: 15 * s, h: 25 * s, angle: -1.55, isBack: false)
        } else {
            let pat = sin(timeSec * 12) * 0.12
            drawFlaredKnitLeg(in: &ctx, x: -13 * s, y: -30 * s, w: 15.5 * s, h: 27 * s, angle: -0.35 + pat, isBack: false)
            drawFlaredKnitLeg(in: &ctx, x: 13 * s, y: -30 * s, w: 15.5 * s, h: 27 * s, angle: 0.35 - pat, isBack: false)
        }

        // Scarf
        drawTwoTailScarf(in: &ctx, x: 0, y: -51 * s, s: 28 * s, sway: sin(timeSec * 6) * 0.06, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        // Head
        var headCtx = ctx
        let headTilt = isCatching ? -0.14 : sin(timeSec * 8.2) * 0.06
        headCtx.translateBy(x: isCatching ? -4 * s : 0, y: -72 * s + headBob)
        headCtx.rotate(by: .radians(headTilt))

        let earPerky = isCatching ? 0.34 : 0.16 + chewPuff * 0.10
        drawFoldedEar(in: &headCtx, x: -18 * s, y: -6 * s, s: 37 * s, rot: earPerky, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -6 * s, s: 37 * s, rot: -earPerky, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        // Muzzle puffs wider when chewing!
        let puffW = CGFloat(chewPuff) * 4.5 * s
        let puffH = CGFloat(chewPuff) * 2.2 * s
        let my = 7 * s
        let muzRect = CGRect(x: -15 * s - puffW * 0.5, y: my - 11.5 * s - puffH * 0.3, width: 30 * s + puffW, height: 23 * s + puffH)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 17 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        // Nose + Catching "O" mouth OR Chewing munching mouth
        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))

        if isCatching {
            // Wide open "Aah!" catching mouth
            let openRect = CGRect(x: -5.5 * s, y: ny + 4.0 * s, width: 11.0 * s, height: 9.5 * s)
            headCtx.fill(Path(ellipseIn: openRect), with: .color(Color(red: 0.45, green: 0.18, blue: 0.18)))
            headCtx.fill(Path(ellipseIn: CGRect(x: -3.2 * s, y: ny + 8.5 * s, width: 6.4 * s, height: 4.5 * s)), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: openRect), with: .color(brown), lineWidth: 1.3 * s)
        } else if isLicking {
            var smile = Path()
            smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
            smile.addLine(to: CGPoint(x: 0, y: ny + 7.2 * s))
            smile.move(to: CGPoint(x: -7.2 * s, y: ny + 6.6 * s))
            smile.addQuadCurve(to: CGPoint(x: 7.2 * s, y: ny + 6.6 * s), control: CGPoint(x: 0, y: ny + 12.2 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
            let lickSweep = CGFloat(sin(timeSec * 8.5)) * 7.5 * s
            let lickUp = CGFloat(abs(sin(timeSec * 8.5))) * 3.2 * s
            let tongueRect = CGRect(x: lickSweep - 3.2 * s, y: ny + 5.2 * s - lickUp, width: 6.4 * s, height: 6.8 * s)
            headCtx.fill(Path(ellipseIn: tongueRect), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: tongueRect), with: .color(brown.opacity(0.6)), lineWidth: 0.9 * s)
        } else {
            let jawOpen = CGFloat(chewPuff) * 3.8 * s
            var chew = Path()
            chew.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
            chew.addLine(to: CGPoint(x: 0, y: ny + 6.8 * s))
            chew.move(to: CGPoint(x: -7.5 * s, y: ny + 6.5 * s))
            chew.addQuadCurve(to: CGPoint(x: 7.5 * s, y: ny + 6.5 * s), control: CGPoint(x: 0, y: ny + 10.5 * s + jawOpen))
            headCtx.stroke(chew, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        }

        // Cheeks & Eyes
        headCtx.fill(Path(ellipseIn: CGRect(x: -15.5 * s - puffW * 0.3, y: 1.2 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(isCatching ? blush : blushStrong))
        headCtx.fill(Path(ellipseIn: CGRect(x: 7.3 * s + puffW * 0.3, y: 1.2 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(isCatching ? blush : blushStrong))

        if isCatching {
            // Sparkling wide eyes looking up-left at incoming snack
            let gaze = CGPoint(x: -0.65, y: -0.75)
            drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.6 * s, style: .open, gaze: gaze)
            drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.6 * s, style: .open, gaze: gaze)
        } else {
            drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
            drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
        }
        drawHeadAccessory(in: &headCtx, cx: 0, eyeY: -5.4 * s, topY: -20.0 * s, scale: s, isSide: false)
    }

    // MARK: C. Dedicated Drinking-Water Pose (Phase 1: Bow & Lap -> Phase 2: Lift & Swallow -> Phase 3: Puppy Head-Shake!)

    private func ease(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (actionElapsed - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    private func drawDrinkingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let lift = ease(2.35, 2.95) + 0.72 * (1 - ease(0, 0.38))
        let lap = 0.5 + 0.5 * cos((actionElapsed - 0.53) * 10.0)
        let dip = lap * ease(0.20, 0.45) * (1 - ease(2.20, 2.4))
        let shake = ease(3.03, 3.18) * (1 - ease(3.56, 4.05))
        let headShake = sin((actionElapsed - 3.03) * 26) * 0.24 * shake
        let wag = sin(timeSec * 6.2) * (0.16 + shake * 0.18)
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -38 * s, y: 4 * s - 10 * s, width: 76 * s, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        // Draw the bowl first so the tongue can touch the surface without vanishing behind the rim.
        if actionElapsed < 3.75 {
            var bowl = ctx
            bowl.scaleBy(x: s, y: s)
            bowl.opacity *= 1 - ease(3.2, 3.75)
            drawWaterBowl(in: &bowl, x: -55, y: -2)
        }
        ctx.scaleBy(x: -1, y: 1)

        // Planted standing legs leaning slightly forward
        drawFlaredKnitLeg(in: &ctx, x: -15 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: 0.10, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 20 * s, y: -27 * s, w: 18 * s, h: 31 * s, angle: -0.18, isBack: true)

        // Gently wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: -26 * s, y: -39 * s)
        tailCtx.rotate(by: .radians(-0.35 + wag))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -21 * s, y: -3 * s), control: CGPoint(x: -13 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -11 * s, y: 6 * s), control: CGPoint(x: -23 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -25.5 * s, y: -9.5 * s, width: 16 * s, height: 16 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Feet and tail share the hip anchor. Only the neck and shoulders follow the head.
        let shoulder = CGFloat(27 - lift * 7)
        let neckY = CGFloat(-41 - lift * 10 + dip * 1.4)
        let bodyCtx = ctx
        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -31 * s, y: -42 * s))
        torsoPath.addCurve(to: CGPoint(x: (shoulder - 10) * s, y: (neckY - 5) * s),
                           control1: CGPoint(x: -22 * s, y: -51 * s), control2: CGPoint(x: 5 * s, y: -35 * s))
        torsoPath.addLine(to: CGPoint(x: (shoulder + 10) * s, y: (neckY - 4) * s))
        torsoPath.addCurve(to: CGPoint(x: 20 * s, y: -20 * s),
                           control1: CGPoint(x: (shoulder + 11) * s, y: -33 * s), control2: CGPoint(x: 30 * s, y: -23 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -23 * s, y: -20 * s), control: CGPoint(x: 0, y: -14 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -31 * s, y: -42 * s), control: CGPoint(x: -38 * s, y: -22 * s))
        torsoPath.closeSubpath()
        bodyCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -34 * s, y: -56 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -39 * s, y: -53 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -43 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -36 * s, y: -56 * s, width: 70 * s, height: 42 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // Near legs
        drawFlaredKnitLeg(in: &ctx, x: -22 * s, y: -27 * s, w: 19 * s, h: 33 * s, angle: 0.08, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 12 * s, y: -26 * s, w: 19 * s, h: 31 * s, angle: -0.14, isBack: false)

        // Scarf around lowered neck
        var collar = ctx
        collar.translateBy(x: shoulder * s, y: neckY * s)
        collar.rotate(by: .radians(0.65 * (1 - lift)))
        drawTwoTailScarf(in: &collar, x: 0, y: 0, s: 27 * s, sway: dip * 0.09, longLen: 30 * s,
                         shortLen: 16 * s, strokeW: strokeW, longAngle: -0.24 * (1 - lift))

        // Head smoothly lifts from water bowl -> swallows -> shakes off water droplets!
        var headCtx = ctx
        let headX = (42 - lift * 18) * s
        let headY = (-43 - lift * 23 + dip * 3.5) * s
        let headRot = 0.53 * (1 - lift) + dip * 0.05 + headShake
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headRot))

        let headRect = CGRect(x: -19 * s, y: -19.5 * s, width: 38 * s, height: 37 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 20 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.0 * s, width: 28 * s, height: 23.5 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        if dip > 0.12 {
            let tongueLen = (3 + dip * 6.1) * s
            let tPath = Path(roundedRect: CGRect(x: 22 * s, y: 6.5 * s, width: 5.6 * s, height: max(3.5 * s, tongueLen)), cornerRadius: 2.8 * s)
            headCtx.fill(tPath, with: .color(tonguePink))
            headCtx.stroke(tPath, with: .color(brown.opacity(0.65)), lineWidth: 0.9 * s)
        }

        headCtx.fill(Path(ellipseIn: CGRect(x: 19.5 * s, y: -2.6 * s, width: 7.8 * s, height: 6.0 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 23.5 * s, y: 3.5 * s))
        smile.addQuadCurve(to: CGPoint(x: 22.5 * s, y: 8.5 * s), control: CGPoint(x: 24.5 * s, y: 6.5 * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.5 * s), lineCap: .round))

        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.2 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 18.0 * s, y: -8.0 * s, r: 2.4 * s, style: .happy)

        let earAngle = -0.34 * (1 - lift) + 0.22 * lift - dip * 0.06 + headShake * 1.6
        drawFoldedEar(in: &headCtx, x: -9.5 * s, y: -6 * s, s: 37 * s, rot: earAngle, dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: D. Dedicated Grooming Pose (Phase 1: Brush + Happy Leg Kick -> Phase 2: Full-Body Plush Fluff-Shake!)

    private func drawGroomingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let isFluffShake = actionElapsed >= 2.85
        let brushWave = isFluffShake ? sin(timeSec * 32.0) * 1.35 : sin(actionElapsed * 6.8)
        let fluffPuff = isFluffShake ? CGFloat(0.11 + abs(sin(timeSec * 24.0)) * 0.05) : CGFloat(abs(brushWave)) * 0.075
        let legKick = isFluffShake ? 0.0 : sin(timeSec * 15.0) * 0.34
        let wag = sin(timeSec * (isFluffShake ? 22.0 : 14.0)) * 0.32
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        if isFluffShake {
            ctx.scaleBy(x: 1.0 + fluffPuff, y: 1.0 + fluffPuff * 0.55)
        } else {
            ctx.scaleBy(x: 1.0 + fluffPuff, y: 1.0 - fluffPuff * 0.85)
        }

        // Wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        // Left back leg kicking happily in the air! Right back leg planted.
        var kickFootCtx = ctx
        kickFootCtx.translateBy(x: -22 * s, y: -14 * s)
        kickFootCtx.rotate(by: .radians(-0.48 + legKick))
        let kfp = Path(ellipseIn: CGRect(x: -11.5 * s, y: -7 * s, width: 23 * s, height: 14 * s))
        kickFootCtx.fill(kfp, with: .color(whiteMain))
        kickFootCtx.stroke(kfp, with: .color(greyStroke), lineWidth: strokeW * 0.85)

        var plantedFootCtx = ctx
        plantedFootCtx.translateBy(x: 22 * s, y: -9 * s)
        plantedFootCtx.rotate(by: .radians(0.18))
        let pfp = Path(ellipseIn: CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s))
        plantedFootCtx.fill(pfp, with: .color(whiteShade))
        plantedFootCtx.stroke(pfp, with: .color(greyStroke), lineWidth: strokeW * 0.85)

        // Plump torso leaning into the brush
        var leanCtx = ctx
        leanCtx.rotate(by: .radians(brushWave * 0.055))

        let torsoRect = CGRect(x: -24 * s, y: -54 * s, width: 48 * s, height: 42 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        leanCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        leanCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        leanCtx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Front legs planted
        drawFlaredKnitLeg(in: &leanCtx, x: -11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: 0.06, isBack: false)
        drawFlaredKnitLeg(in: &leanCtx, x: 11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: -0.06, isBack: false)

        // Scarf
        drawTwoTailScarf(in: &leanCtx, x: 0, y: -51 * s, s: 28 * s, sway: brushWave * 0.08, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        // Blissful head leaning into the brush
        var headCtx = leanCtx
        headCtx.translateBy(x: CGFloat(brushWave * 3.0) * s, y: -71 * s)
        headCtx.rotate(by: .radians(brushWave * 0.09))

        drawFoldedEar(in: &headCtx, x: -18 * s, y: -5 * s, s: 37 * s, rot: 0.24 - brushWave * 0.12, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -5 * s, s: 37 * s, rot: -0.24 - brushWave * 0.12, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = 7 * s
        let muzRect = CGRect(x: -15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: 0, y: ny + 8.0 * s))
        smile.move(to: CGPoint(x: -6.8 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: 6.8 * s, y: ny + 6.8 * s), control: CGPoint(x: 0, y: ny + 13.0 * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        // Strong rosy blush + blissful closed happy eyes
        headCtx.fill(Path(ellipseIn: CGRect(x: -15.0 * s, y: 1.5 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(blushStrong))
        headCtx.fill(Path(ellipseIn: CGRect(x: 6.8 * s, y: 1.5 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(blushStrong))
        drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
        drawHeadAccessory(in: &headCtx, cx: 0, eyeY: -5.4 * s, topY: -20 * s, scale: s, isSide: false)

        if !isFluffShake {
            var brush = leanCtx
            brush.scaleBy(x: s, y: s)
            brush.opacity *= min(1, max(0, (2.85 - actionElapsed) * 5))
            drawGroomBrush(in: &brush, x: -28 + brushWave * 6, y: -46 + brushWave * 11, angle: -1.1 + brushWave * 0.23)
        }
    }

    // MARK: E. Dedicated Puppy Play-Bow Morning Stretch & Big Yawn (Hip-Anchored Kinematic Rig)

    private func drawStretchingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool) {
        let prog = min(1.0, max(0.0, actionElapsed / 1.55))
        let stretchAmt = CGFloat(sin(prog * .pi))
        let yawnOpen = CGFloat(max(0, sin(min(1.0, max(0.0, (prog - 0.18) / 0.62)) * .pi)))
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Soft ground shadow widens slightly as front paws slide forward
        let shW = (84 + stretchAmt * 14) * s
        ctx.fill(
            Path(ellipseIn: CGRect(x: -shW * 0.46, y: 4 * s - 10 * s, width: shW, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        // Single hip pivot keeps rear legs, tail, arched torso, front legs, scarf, and head welded together
        let hipX = (-24 - stretchAmt * 3) * s
        let hipY = (-32 - stretchAmt * 4.5) * s
        let bowAngle = 0.16 + Double(stretchAmt) * 0.24

        // 1. Far rear leg planted at ground from hip joint
        drawFlaredKnitLeg(
            in: &ctx,
            x: hipX + 4 * s,
            y: hipY + 1 * s,
            w: 18 * s,
            h: (34 + stretchAmt * 4) * s,
            angle: 0.10 + Double(stretchAmt) * 0.06,
            isBack: true
        )

        // 2. Body coordinate space anchored directly at the hip joint
        var bodyCtx = ctx
        bodyCtx.translateBy(x: hipX, y: hipY)
        bodyCtx.rotate(by: .radians(bowAngle))

        // Far front leg attached directly to the front shoulder inside bodyCtx (slides forward cleanly)
        let farFrontAngle = -bowAngle - 0.74 - Double(stretchAmt) * 0.42
        drawFlaredKnitLeg(
            in: &bodyCtx,
            x: 42 * s,
            y: 2 * s,
            w: 17 * s,
            h: 32 * s,
            angle: farFrontAngle,
            isBack: true
        )

        // Tail anchored right at the rump inside bodyCtx
        var tailCtx = bodyCtx
        tailCtx.translateBy(x: -11 * s, y: -11 * s)
        tailCtx.rotate(by: .radians(-0.78 - Double(stretchAmt) * 0.25 + sin(timeSec * 8) * 0.18))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -22 * s, y: -3 * s), control: CGPoint(x: -14 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -12 * s, y: 6 * s), control: CGPoint(x: -24 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -26.5 * s, y: -9.5 * s, width: 17 * s, height: 17 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Plump, continuous knitted torso spanning from rump (-13, -14) to chest/neck (+50, -14..+10)
        let backDip = stretchAmt * 5.5 * s
        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -11 * s, y: -14 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 34 * s, y: -16 * s), control: CGPoint(x: 12 * s, y: -7 * s + backDip))
        torsoPath.addQuadCurve(to: CGPoint(x: 49 * s, y: -10 * s), control: CGPoint(x: 44 * s, y: -17 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 48 * s, y: 9 * s), control: CGPoint(x: 54 * s, y: 0))
        torsoPath.addQuadCurve(to: CGPoint(x: 24 * s, y: 12 * s), control: CGPoint(x: 39 * s, y: 13 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -7 * s, y: 9 * s), control: CGPoint(x: 8 * s, y: 11 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -11 * s, y: -14 * s), control: CGPoint(x: -18 * s, y: -2 * s))
        torsoPath.closeSubpath()

        bodyCtx.fill(
            torsoPath,
            with: .linearGradient(
                Gradient(colors: [greyLight, greyMain, greyDark]),
                startPoint: CGPoint(x: -14 * s, y: -18 * s),
                endPoint: CGPoint(x: 52 * s, y: 14 * s)
            )
        )
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -18 * s, y: -20 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 32 * s, y: -12 * s, width: 24 * s, height: 26 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -16 * s, y: -18 * s, width: 70 * s, height: 34 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // 3. Near front leg attached at front shoulder inside bodyCtx (in front of torso)
        let nearFrontAngle = -bowAngle - 0.64 - Double(stretchAmt) * 0.42
        drawFlaredKnitLeg(
            in: &bodyCtx,
            x: 37 * s,
            y: 3 * s,
            w: 18 * s,
            h: 32 * s,
            angle: nearFrontAngle,
            isBack: false
        )

        // 4. Near rear leg anchored at hip joint in world space (stays firmly planted on ground)
        drawFlaredKnitLeg(
            in: &ctx,
            x: hipX - 1 * s,
            y: hipY + 2 * s,
            w: 19 * s,
            h: (34 + stretchAmt * 4) * s,
            angle: 0.05 + Double(stretchAmt) * 0.05,
            isBack: false
        )

        // 5. Scarf & Head anchored directly to the torso's neck inside bodyCtx (zero gap!)
        drawTwoTailScarf(
            in: &bodyCtx,
            x: 42 * s,
            y: -10 * s,
            s: 27 * s,
            sway: 0.10 + Double(stretchAmt) * 0.08,
            longLen: 32 * s,
            shortLen: 17 * s,
            strokeW: strokeW,
            longAngle: -bowAngle * 0.7
        )

        var headCtx = bodyCtx
        headCtx.translateBy(x: 47 * s, y: -22 * s)
        headCtx.rotate(by: .radians(-bowAngle * 0.85 - 0.06 - Double(yawnOpen) * 0.16))

        let headRect = CGRect(x: -19 * s, y: -19.5 * s, width: 38 * s, height: 37 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 20 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.0 * s, width: 28 * s, height: 23.5 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        headCtx.fill(Path(ellipseIn: CGRect(x: 19.5 * s, y: -2.6 * s, width: 7.8 * s, height: 6.0 * s)), with: .color(brown))
        if yawnOpen > 0.15 {
            let yh = (4.5 + yawnOpen * 8.5) * s
            let yawnRect = CGRect(x: 16.5 * s, y: 4.5 * s, width: 9.5 * s, height: yh)
            headCtx.fill(Path(ellipseIn: yawnRect), with: .color(Color(red: 0.45, green: 0.18, blue: 0.18)))
            headCtx.fill(Path(ellipseIn: CGRect(x: 18.5 * s, y: 5.5 * s + yh * 0.45, width: 5.8 * s, height: yh * 0.48)), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: yawnRect), with: .color(brown), lineWidth: 1.2 * s)
        } else {
            var smile = Path()
            smile.move(to: CGPoint(x: 23.5 * s, y: 3.5 * s))
            smile.addQuadCurve(to: CGPoint(x: 22.5 * s, y: 8.5 * s), control: CGPoint(x: 24.5 * s, y: 6.5 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.5 * s), lineCap: .round))
        }

        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.2 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 18.0 * s, y: -8.0 * s, r: 2.4 * s, style: .happy)
        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -8 * s, s: 37 * s, rot: 0.30 + Double(stretchAmt) * 0.14, dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7.0 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: 0. Physics-Lifted Dangling Pose (when dragged)

    private func drawDanglingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, swingAngle: Double) {
        let kick = sin(timeSec * 15.0) * 0.24
        let earFlop = sin(timeSec * 11.0) * 0.10
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.fill(
            Path(ellipseIn: CGRect(x: x - 26 * s, y: y - 4 * s, width: 52 * s, height: 13 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.10))
        )

        let pivotY = y - 82 * s
        ctx.translateBy(x: x, y: pivotY)
        ctx.rotate(by: .radians(swingAngle))
        ctx.translateBy(x: 0, y: 74 * s)

        var tailCtx = ctx
        tailCtx.translateBy(x: 16 * s, y: -34 * s)
        tailCtx.rotate(by: .radians(0.65 + sin(timeSec * 16) * 0.28))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -16 * s, width: 11 * s, height: 18 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -19.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.80)

        drawFlaredKnitLeg(in: &ctx, x: -12 * s, y: -22 * s, w: 16.5 * s, h: 29 * s, angle: 0.16 + kick + swingAngle * 0.35, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 12 * s, y: -22 * s, w: 16.5 * s, h: 29 * s, angle: -0.16 - kick + swingAngle * 0.35, isBack: true)

        let torsoRect = CGRect(x: -20 * s, y: -56 * s, width: 40 * s, height: 40 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 17 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -20 * s, y: -56 * s), endPoint: CGPoint(x: 20 * s, y: -16 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -12.5 * s, y: -50 * s, width: 25 * s, height: 29 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        drawFlaredKnitLeg(in: &ctx, x: -19 * s, y: -44 * s, w: 15 * s, h: 25 * s, angle: 0.45 - kick * 0.9 + swingAngle * 0.4, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 19 * s, y: -44 * s, w: 15 * s, h: 25 * s, angle: -0.45 + kick * 0.9 + swingAngle * 0.4, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 0, y: -54 * s, s: 28 * s, sway: swingAngle * 0.85 + sin(timeSec * 10) * 0.08, longLen: 38 * s, shortLen: 19 * s, strokeW: strokeW)

        let hy = -74 * s
        drawFoldedEar(in: &ctx, x: -18 * s, y: hy - 5 * s, s: 37 * s, rot: 0.24 + earFlop + swingAngle * 0.25, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &ctx, x: 18 * s, y: hy - 5 * s, s: 37 * s, rot: -0.24 - earFlop + swingAngle * 0.25, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: hy - 20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        ctx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: hy - 8 * s), startRadius: 2 * s, endRadius: 22 * s))
        ctx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        ctx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = hy + 7 * s
        let muzRect = CGRect(x: -14.5 * s, y: my - 11 * s, width: 29 * s, height: 22 * s)
        let muzPath = Path(ellipseIn: muzRect)
        ctx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 15 * s))
        ctx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        ctx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        ctx.stroke(Path(ellipseIn: CGRect(x: -2.8 * s, y: ny + 4.5 * s, width: 5.6 * s, height: 4.8 * s)), with: .color(brown), lineWidth: max(1.2, 1.45 * s))

        drawKnitEye(in: &ctx, x: -7.5 * s, y: hy - 5.2 * s, r: 3.4 * s, style: .open, gaze: CGPoint(x: -swingAngle * 1.4, y: 0.45))
        drawKnitEye(in: &ctx, x: 7.5 * s, y: hy - 5.2 * s, r: 3.4 * s, style: .open, gaze: CGPoint(x: -swingAngle * 1.4, y: 0.45))
        ctx.fill(Path(ellipseIn: CGRect(x: -14.8 * s, y: hy + 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 7.2 * s, y: hy + 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        drawHeadAccessory(in: &ctx, cx: 0, eyeY: hy - 5.2 * s, topY: hy - 20 * s, scale: s, isSide: false)
    }

    // MARK: 1. 3/4 Seated Companion Pose (Eye-Tracking + Head Tilt + Petting Bliss)

    private func drawThreeQuarterSeatedDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, blissful: Bool, waving: Bool = false) {
        let raised = waving ? ease(0.04, 0.48) * (1 - ease(1.90, 2.38)) : 0
        let wave = sin((actionElapsed - 0.48) * .pi * 4) * raised
        let breathe = CGFloat(sin(timeSec * (blissful ? 3.2 : 2.0))) * 1.6 * s
        let wagSpeed = (blissful || waving) ? 16.5 : 4.2
        let wagAmp = blissful ? 0.36 : 0.16
        let wag = sin(timeSec * wagSpeed) * wagAmp
        let blink = !blissful && (timeSec.truncatingRemainder(dividingBy: 4.3) > 4.14)
        let strokeW = max(1.15, 1.55 * s)

        let gx = settings.enableEyeTracking ? lookOffset.x : 0
        let gy = settings.enableEyeTracking ? lookOffset.y : 0
        let voiceTilt: Double = switch voiceVisualState {
        case .listening: -0.06 + sin(timeSec * 5.0) * 0.025
        case .thinking: 0.16 + sin(timeSec * 2.1) * 0.035
        case .speaking: sin(timeSec * 6.5) * (0.03 + voiceLevel * 0.04)
        case .none: 0
        }
        let headTilt = Double(gx) * 0.11 + (blissful ? sin(timeSec * 5.0) * 0.06 : sin(timeSec * 1.3) * 0.025) + voiceTilt + raised * 0.12 - wave * 0.045

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s - breathe * 0.3)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        for (px, py, rot) in [(-22 * s, -9 * s, -0.18), (22 * s, -9 * s, 0.18)] {
            var footCtx = ctx
            footCtx.translateBy(x: px, y: py)
            footCtx.rotate(by: .radians(rot))
            let fr = CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s)
            let fp = Path(ellipseIn: fr)
            footCtx.fill(fp, with: .color(whiteShade))
            footCtx.drawLayer { layer in
                layer.clip(to: fp)
                drawKnitStitches(in: &layer, rect: fr, step: 4.5 * s, color: whiteKnit)
            }
            footCtx.stroke(fp, with: .color(greyStroke), lineWidth: strokeW * 0.85)
        }

        let torsoRect = CGRect(x: -24 * s, y: -54 * s - breathe * 0.5, width: 48 * s, height: 42 * s + breathe * 0.5)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s - breathe * 0.4, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Lift one foreleg from its shoulder, then turn the soft paw pad towards the viewer.
        var paw = ctx
        paw.translateBy(x: (-11.5 - raised * 5) * s, y: (-28 - raised * 12) * s)
        paw.rotate(by: .radians(0.05 + 1.99 * raised + 0.29 * wave))
        drawFlaredKnitLeg(in: &paw, x: 0, y: 0, w: 16 * s, h: 29 * s, angle: 0, isBack: false)
        if raised > 0 {
            paw.opacity *= raised
            let pad = Color(red: 0.85, green: 0.46, blue: 0.42)
            paw.fill(Path(ellipseIn: CGRect(x: -4 * s, y: 18.2 * s, width: 8 * s, height: 5.8 * s)), with: .color(pad))
            for toe: CGFloat in [-1, 0, 1] {
                let rect = CGRect(x: (toe * 5.2 - 1.6) * s, y: (25.2 - abs(toe) * 1.6) * s, width: 3.2 * s, height: 3.2 * s)
                paw.fill(Path(ellipseIn: rect), with: .color(pad))
            }
        }
        drawFlaredKnitLeg(in: &ctx, x: 11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: -0.05, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 0, y: -51 * s - breathe * 0.6, s: 28 * s, sway: sin(timeSec * 2.2) * 0.045, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        var headCtx = ctx
        let headX = (gx * 3.5 + raised * 3) * s
        let headY = -72 * s - breathe * 0.8 + gy * 2.2 * s + (blissful ? 2.5 * s : 0)
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headTilt))

        let baseEarLift = blissful ? 0.14 : (mode == .curious ? 0.16 : 0.0)
        let leftEarVoiceLift: Double = switch voiceVisualState {
        case .listening: 0.24 + voiceLevel * 0.24
        case .thinking: 0.18
        case .speaking: 0.10 + voiceLevel * 0.12
        case .none: 0
        }
        let rightEarVoiceLift: Double = switch voiceVisualState {
        case .listening: 0.24 + voiceLevel * 0.24
        case .thinking: 0.02
        case .speaking: 0.10 + voiceLevel * 0.12
        case .none: 0
        }
        drawFoldedEar(in: &headCtx, x: -18 * s, y: -6 * s, s: 37 * s, rot: 0.16 + baseEarLift + leftEarVoiceLift - Double(gx) * 0.06, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -6 * s, s: 37 * s, rot: -0.16 - baseEarLift - rightEarVoiceLift - Double(gx) * 0.06, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let mx = gx * 2.4 * s
        let my = 7 * s + gy * 1.5 * s
        let muzRect = CGRect(x: mx - 15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: mx - 3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.6 * s, color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: mx - 4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        if voiceVisualState == .speaking {
            let levelPulse = max(0.18, min(1.0, voiceLevel + abs(sin(timeSec * 14.0)) * 0.22))
            let mouthW = (7.2 + levelPulse * 4.4) * s
            let mouthH = (3.4 + levelPulse * 6.4) * s
            let mouthRect = CGRect(x: mx - mouthW * 0.5, y: ny + 4.8 * s, width: mouthW, height: mouthH)
            let mouthPath = Path(ellipseIn: mouthRect)
            headCtx.fill(mouthPath, with: .color(brown))
            let tongueRect = CGRect(
                x: mx - mouthW * 0.34,
                y: mouthRect.midY,
                width: mouthW * 0.68,
                height: mouthH * 0.45
            )
            headCtx.fill(Path(ellipseIn: tongueRect), with: .color(tonguePink))
            headCtx.stroke(mouthPath, with: .color(brown), lineWidth: max(1.1, 1.35 * s))
        } else {
            var smile = Path()
            smile.move(to: CGPoint(x: mx, y: ny + 3.0 * s))
            smile.addLine(to: CGPoint(x: mx, y: ny + 8.0 * s))
            smile.move(to: CGPoint(x: mx - 6.4 * s, y: ny + 6.8 * s))
            smile.addQuadCurve(to: CGPoint(x: mx + 6.4 * s, y: ny + 6.8 * s), control: CGPoint(x: mx, y: ny + (blissful ? 13.0 : 11.2) * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        }

        let cheekColor = blissful ? blushStrong : blush
        headCtx.fill(Path(ellipseIn: CGRect(x: mx - 14.8 * s, y: 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(cheekColor))
        headCtx.fill(Path(ellipseIn: CGRect(x: mx + 7.2 * s, y: 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(cheekColor))

        let eyeStyle: EyeStyle = blissful || (waving && raised > 0.86) ? .happy : (blink ? .blinking : .open)
        let gazeVec = CGPoint(x: gx, y: gy)
        drawKnitEye(in: &headCtx, x: mx - 7.6 * s, y: -5.4 * s + gy * 1.1 * s, r: 3.3 * s, style: eyeStyle, gaze: gazeVec)
        drawKnitEye(in: &headCtx, x: mx + 7.6 * s, y: -5.4 * s + gy * 1.1 * s, r: 3.3 * s, style: eyeStyle, gaze: gazeVec)

        var bL = Path()
        bL.addArc(center: CGPoint(x: mx - 11.2 * s, y: -9.8 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.85), endAngle: .radians(-.pi * 0.30), clockwise: false)
        headCtx.stroke(bL, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        var bR = Path()
        bR.addArc(center: CGPoint(x: mx + 11.2 * s, y: -9.8 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.70), endAngle: .radians(-.pi * 0.15), clockwise: false)
        headCtx.stroke(bR, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        drawHeadAccessory(in: &headCtx, cx: mx, eyeY: -5.4 * s + gy * 1.1 * s, topY: -20.0 * s, scale: s, isSide: false)
    }

    // MARK: - Happy turn

    /// Project four stepping paws around a fixed centre. The muzzle leads the turn,
    /// while the ears and tail trail behind and pass behind the body in profile.
    private func drawSpin(in root: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat) {
        let progress = ease(0.06, 1.92)
        let angle = progress * 2 * .pi
        let speed = sin(progress * .pi)
        let phase = angle * 3
        let side = CGFloat(sin(angle))
        let front = CGFloat(cos(angle))
        let width = 23 + 9 * abs(side)
        var ctx = root
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: scale, y: scale)
        if !isAirborne {
            let shadow = Path(ellipseIn: CGRect(x: -width - 6, y: -7, width: width * 2 + 12, height: 18))
            ctx.fill(shadow, with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.14)))
        }
        let bounce = abs(sin(phase)) * 3.5 * speed
        ctx.translateBy(x: 0, y: -bounce)
        var paws: [(x: CGFloat, z: CGFloat, step: Double)] = []
        for length: CGFloat in [-1, 1] {
            for across: CGFloat in [-1, 1] {
                let step = length * across * sin(phase)
                let px = 17 * length * side + 11 * across * front
                let pz = 17 * length * front - 11 * across * side
                paws.append((px, pz, step))
            }
        }
        paws.sort { $0.z < $1.z }
        func leg(_ p: (x: CGFloat, z: CGFloat, step: Double)) {
            let rise = 7 * max(0, p.step) * speed
            let length = 29 + p.z * 0.18 - rise + bounce
            let stride = p.z / 18 * cos(phase) * speed
            drawFlaredKnitLeg(in: &ctx, x: p.x, y: -28, w: 17, h: length, angle: -stride * 0.32, isBack: p.z < 0)
        }
        func tail() {
            var tail = ctx
            tail.translateBy(x: -24 * side, y: -36)
            tail.rotate(by: .radians(-side * 1.12 + 0.39 * sin(actionElapsed * 13) - front * speed * 0.62))
            let outline = Path(roundedRect: CGRect(x: -6, y: -26, width: 12, height: 30), cornerRadius: 6)
            tail.fill(outline, with: .color(greyMain))
            tail.fill(Path(ellipseIn: CGRect(x: -6, y: -26, width: 12, height: 14)), with: .color(blueSoft))
            tail.stroke(outline, with: .color(greyStroke), lineWidth: 1.45)
        }
        if front >= 0 { tail() }
        for p in paws.prefix(2) { leg(p) }

        let bodyRect = CGRect(x: -width, y: -49, width: 2 * width, height: 32)
        let body = Path(roundedRect: bodyRect, cornerRadius: 15)
        let neckX = 19 * side
        var neck = Path()
        neck.move(to: CGPoint(x: neckX - 11, y: -64))
        neck.addLine(to: CGPoint(x: neckX + 11, y: -64))
        neck.addLine(to: CGPoint(x: neckX + 12, y: -34))
        neck.addLine(to: CGPoint(x: neckX - 12, y: -34))
        neck.closeSubpath()
        let coat = body.union(neck)
        ctx.fill(coat, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]),
                                            startPoint: CGPoint(x: -width, y: -52), endPoint: CGPoint(x: width, y: -18)))
        ctx.drawLayer { layer in
            layer.clip(to: coat)
            layer.fill(Path(ellipseIn: CGRect(x: neckX - 13, y: -49, width: 26, height: 31)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: bodyRect, step: 5.2, color: knitMark)
        }
        ctx.stroke(coat, with: .color(greyStroke), lineWidth: 1.55)
        for p in paws.suffix(2) { leg(p) }
        if front < 0 { tail() }

        drawTwoTailScarf(in: &ctx, x: neckX, y: -52, s: 28, sway: sin(phase) * 0.12,
                         longLen: 34, shortLen: 18, strokeW: 1.45, longAngle: speed * (0.4 + 0.65 * front))
        let turn = angle + 0.28 * speed
        var head = ctx
        head.translateBy(x: neckX + 3 * sin(turn), y: -71 + 2 * cos(phase))
        head.rotate(by: .radians(0.13 * speed))
        drawTurningHead(in: head, angle: turn, speed: speed)
    }

    private func drawTurningHead(in scene: GraphicsContext, angle: Double, speed: Double) {
        var ctx = scene
        let side = CGFloat(sin(angle))
        let front = CGFloat(cos(angle))
        func ear(_ dir: CGFloat) {
            let lift = speed * (0.32 + 0.16 * dir * side)
            let ex = 17 * dir * front - 9 * side
            let outward: CGFloat = ex < 0 ? -1 : 1
            drawFoldedEar(in: &ctx, x: ex, y: -6, s: 37, rot: -outward * (0.17 + lift) + speed * 0.12,
                          dir: outward, strokeW: 1.5)
        }
        let showPin = settings.accessory == .lanternPin && resolvedLook.accessory == .lanternPin
        func pin() {
            let px = 14 * front - 8 * side
            drawLanternPin(in: ctx, x: px, y: -12, side: px < 0 ? -1 : 1, scale: 1)
        }
        for dir: CGFloat in [-1, 1] where -dir * side <= 0.35 { ear(dir) }
        if showPin && side > 0.34 { pin() }
        let rect = CGRect(x: -20, y: -20, width: 40, height: 38)
        let head = Path(ellipseIn: rect)
        ctx.fill(head, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]),
                                            center: CGPoint(x: -5, y: -8), startRadius: 2, endRadius: 22))
        ctx.drawLayer { layer in
            layer.clip(to: head)
            drawKnitStitches(in: &layer, rect: rect, step: 5, color: knitMark)
        }
        ctx.stroke(head, with: .color(greyStroke), lineWidth: 1.5)
        if front > -0.48 {
            let visibility = min(1, (front + 0.48) * 2.1)
            let mx = side * 15
            let mw = 15 * visibility
            let muzzle = Path(ellipseIn: CGRect(x: mx - mw, y: -6, width: mw * 2, height: 23))
            ctx.fill(muzzle, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]),
                                                  center: CGPoint(x: mx - 3, y: 1), startRadius: 1, endRadius: 16))
            ctx.stroke(muzzle, with: .color(greyStroke), lineWidth: 1.35)
            let nx = mx + side * 7 * visibility
            ctx.fill(Path(ellipseIn: CGRect(x: nx - 4 * visibility, y: -1.8, width: 8 * visibility, height: 6)), with: .color(brown))
            let mouth = Path { p in
                p.move(to: CGPoint(x: nx, y: 4))
                p.addLine(to: CGPoint(x: nx, y: 10))
                p.move(to: CGPoint(x: nx - 6 * visibility, y: 8))
                p.addQuadCurve(to: CGPoint(x: nx + 6 * visibility, y: 8), control: CGPoint(x: nx, y: 13))
            }
            ctx.stroke(mouth, with: .color(brown), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            for dir: CGFloat in [-1, 1] where front > 0.32 * dir * side {
                let ex = 14 * side + dir * (7.6 - abs(side) * 2.7)
                drawKnitEye(in: &ctx, x: ex, y: -6, r: 3.25, style: speed > 0.2 ? .happy : .open)
            }
        }
        for dir: CGFloat in [-1, 1] where -dir * side > 0.35 { ear(dir) }
        if showPin {
            if side <= 0.34 { pin() }
            return
        }
        if side < 0 { ctx.scaleBy(x: -1, y: 1) }
        let profile = abs(side) > 0.65
        drawHeadAccessory(in: &ctx, cx: profile ? 4 : 0, eyeY: -6, topY: -20, scale: 1,
                          isSide: profile, facingAway: front < -0.26)
    }

    // MARK: 2. Authentic Side-Profile Walking / Standing Pose

    private func drawSideWalkingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool, isWalking: Bool, isSprinting: Bool = false, carryingBallInMouth: Bool = false, explicitWalkCycle: Double? = nil) {
        let cadence = isSprinting ? 17.5 : (carryingBallInMouth ? 13.5 : settings.moveSpeed.walkCadence)
        let walkCycle = explicitWalkCycle ?? (timeSec * cadence)
        let strideAmp: Double = explicitWalkCycle != nil ? 0.50 : (isSprinting ? 0.50 : 0.36)
        let stepBounce: CGFloat = explicitWalkCycle != nil ? 7.5 : (isSprinting ? 9.5 : 5.0)
        let swing = isWalking ? sin(walkCycle) * strideAmp : 0.0
        let jumpZ = isWalking ? CGFloat(abs(sin(walkCycle))) * stepBounce : CGFloat(sin(timeSec * 2.0)) * 0.9
        let wag = sin(timeSec * (isSprinting ? 18.0 : (isWalking ? 10.5 : 4.2))) * (isSprinting ? 0.38 : (isWalking ? 0.30 : 0.16))
        let scarfSway = sin(timeSec * (isSprinting ? 14.0 : (isWalking ? 8.0 : 2.4))) * (isSprinting ? 0.22 : (isWalking ? 0.11 : 0.04))
        let blink = !isWalking && (timeSec.truncatingRemainder(dividingBy: 4.5) > 4.35)
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        if !isAirborne {
            let shScale = max(0.68, 1.0 - max(0, jumpZ) * 0.012)
            ctx.fill(
                Path(ellipseIn: CGRect(x: -38 * s * shScale, y: 4 * s - 11 * s * shScale, width: 76 * s * shScale, height: 22 * s * shScale)),
                with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
            )
        }

        ctx.translateBy(x: 0, y: -jumpZ * s)
        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        drawFlaredKnitLeg(in: &ctx, x: -21 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: -swing * 0.85 + 0.14, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 15 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: swing * 0.85 - 0.05, isBack: true)

        var tailCtx = ctx
        tailCtx.translateBy(x: -32 * s, y: -44 * s)
        tailCtx.rotate(by: .radians(-0.42 + wag))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -22 * s, y: -3 * s), control: CGPoint(x: -14 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -12 * s, y: 6 * s), control: CGPoint(x: -24 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -26.5 * s, y: -9.5 * s, width: 17 * s, height: 17 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -25 * s, y: -9 * s, width: 28 * s, height: 16 * s), step: 4.8 * s, color: knitMark)
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -31 * s, y: -44 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 6 * s, y: -46 * s), control: CGPoint(x: -10 * s, y: -37 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 10 * s, y: -66 * s), control: CGPoint(x: 9 * s, y: -58 * s))
        torsoPath.addLine(to: CGPoint(x: 27 * s, y: -65 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 30 * s, y: -37 * s), control: CGPoint(x: 30 * s, y: -52 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 12 * s, y: -19 * s), control: CGPoint(x: 28 * s, y: -20 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -26 * s, y: -23 * s), control: CGPoint(x: -12 * s, y: -18 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -31 * s, y: -44 * s), control: CGPoint(x: -37 * s, y: -31 * s))
        torsoPath.closeSubpath()

        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -34 * s, y: -64 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -39 * s, y: -53 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -47 * s, width: 22 * s, height: 28 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -36 * s, y: -68 * s, width: 70 * s, height: 52 * s), step: 5.4 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        drawFlaredKnitLeg(in: &ctx, x: -23 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: swing + 0.12, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 10 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: -swing - 0.03, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 19 * s, y: -54 * s, s: 28 * s, sway: scarfSway, longLen: 44 * s, shortLen: 21 * s, strokeW: strokeW)

        var headCtx = ctx
        headCtx.translateBy(x: 22 * s, y: -73 * s)
        headCtx.rotate(by: .radians(-0.08 + (isWalking ? sin(walkCycle * 2) * 0.03 : sin(timeSec * 1.4) * 0.02)))

        let headRect = CGRect(x: -19.5 * s, y: -20 * s, width: 39 * s, height: 38 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 21 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.2 * s, width: 29 * s, height: 24.4 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.8 * s, color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: -2.6 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        if carryingBallInMouth {
            // Yarn ball held proudly right in Dabing's mouth!
            let br = 10.5 * s
            let bx = 26.5 * s
            let by = 9.5 * s
            let ballCircle = Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2))
            headCtx.fill(ballCircle, with: .radialGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), center: CGPoint(x: bx - 3 * s, y: by - 3 * s), startRadius: 1, endRadius: br * 1.2))
            headCtx.stroke(ballCircle, with: .color(scarf.dark), lineWidth: 1.2 * s)
            var bt = Path()
            bt.addArc(center: CGPoint(x: bx - 1.5 * s, y: by - 1.5 * s), radius: br * 0.6, startAngle: .radians(0.2), endAngle: .radians(2.5), clockwise: false)
            headCtx.stroke(bt, with: .color(.white.opacity(0.7)), lineWidth: 1.4 * s)
        } else {
            var smile = Path()
            smile.move(to: CGPoint(x: 24 * s, y: 3.5 * s))
            smile.addQuadCurve(to: CGPoint(x: 23 * s, y: 9.5 * s), control: CGPoint(x: 25 * s, y: 7.5 * s))
            smile.move(to: CGPoint(x: 14 * s, y: 8.2 * s))
            smile.addQuadCurve(to: CGPoint(x: 28.5 * s, y: 7.2 * s), control: CGPoint(x: 22 * s, y: 14 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        }

        let sideEye: EyeStyle = isWalking ? .happy : (blink ? .blinking : .open)
        let localGaze = settings.enableEyeTracking ? CGPoint(x: facingLeft ? -lookOffset.x : lookOffset.x, y: lookOffset.y) : .zero
        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.5 * s, r: 3.3 * s, style: sideEye, gaze: localGaze)
        drawKnitEye(in: &headCtx, x: 18.5 * s, y: -8.5 * s, r: 2.5 * s, style: sideEye, gaze: localGaze)

        var brow = Path()
        brow.addArc(center: CGPoint(x: 2.5 * s, y: -10.5 * s), radius: 5.2 * s, startAngle: .radians(-.pi * 0.92), endAngle: .radians(-.pi * 0.35), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))

        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -8 * s, s: 38 * s, rot: 0.24 + (isWalking ? sin(walkCycle) * 0.08 : 0), dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7.0 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: 3. Front Cheering Pose (Happy Celebration)

    private func drawFrontCheeringDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let jumpZ = CGFloat(abs(sin(timeSec * 8.5))) * 16.0
        let wag = sin(timeSec * 20) * 0.30
        let cheerWave = sin(timeSec * 16) * 0.40
        let scarfSway = sin(timeSec * 12) * 0.14
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        if !isAirborne {
            let shScale = max(0.66, 1.0 - jumpZ * 0.012)
            ctx.fill(
                Path(ellipseIn: CGRect(x: -36 * s * shScale, y: 4 * s - 10 * s * shScale, width: 72 * s * shScale, height: 20 * s * shScale)),
                with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
            )
        }

        ctx.translateBy(x: 0, y: -jumpZ * s)

        var tailCtx = ctx
        tailCtx.translateBy(x: 19 * s, y: -36 * s)
        tailCtx.rotate(by: .radians(0.55 + wag * 1.2))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.80)

        drawFlaredKnitLeg(in: &ctx, x: -13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: 0.10, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: -0.10, isBack: true)

        let torsoRect = CGRect(x: -22 * s, y: -54 * s, width: 44 * s, height: 37 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 18 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -22 * s, y: -54 * s), endPoint: CGPoint(x: 22 * s, y: -17 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -13.5 * s, y: -48.5 * s, width: 27 * s, height: 29 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        for side in [-1.0, 1.0] {
            var armCtx = ctx
            armCtx.translateBy(x: CGFloat(side) * 20 * s, y: -41 * s)
            armCtx.rotate(by: .radians(side * (-2.18 + cheerWave)))
            drawFlaredKnitLeg(in: &armCtx, x: 0, y: 0, w: 15.5 * s, h: 26 * s, angle: 0, isBack: false)
        }

        drawTwoTailScarf(in: &ctx, x: 0, y: -52 * s, s: 28 * s, sway: scarfSway, longLen: 38 * s, shortLen: 19 * s, strokeW: strokeW)

        let hy = -73 * s
        drawFoldedEar(in: &ctx, x: -18 * s, y: hy - 5 * s, s: 37 * s, rot: 0.36, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &ctx, x: 18 * s, y: hy - 5 * s, s: 37 * s, rot: -0.36, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: hy - 20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        ctx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: hy - 8 * s), startRadius: 2 * s, endRadius: 22 * s))
        ctx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        ctx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = hy + 7 * s
        let muzRect = CGRect(x: -15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        ctx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        ctx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.6 * s, color: whiteKnit)
        }
        ctx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        ctx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: 0, y: ny + 8.5 * s))
        smile.move(to: CGPoint(x: -6.8 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: 6.8 * s, y: ny + 6.8 * s), control: CGPoint(x: 0, y: ny + 12.2 * s))
        ctx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        ctx.fill(Path(ellipseIn: CGRect(x: -14.8 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 7.2 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))

        drawKnitEye(in: &ctx, x: -7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &ctx, x: 7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)

        var bL = Path()
        bL.addArc(center: CGPoint(x: -11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.85), endAngle: .radians(-.pi * 0.30), clockwise: false)
        ctx.stroke(bL, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        var bR = Path()
        bR.addArc(center: CGPoint(x: 11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.70), endAngle: .radians(-.pi * 0.15), clockwise: false)
        ctx.stroke(bR, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        drawHeadAccessory(in: &ctx, cx: 0, eyeY: hy - 5.5 * s, topY: hy - 20.0 * s, scale: s, isSide: false)
    }

    // MARK: 4. Curled Companion Pose (Sleep / Curled Rest)

    private func drawCurledCompanionDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat, flipX: Bool) {
        let s = 44.0 * scale
        let strokeW = max(1.25, s * 0.048)
        let isSleep = (mode == .sleep)
        let isCurious = (mode == .curious)
        let isRest = (!isSleep && !isCurious)

        let breatheRate = isSleep ? 1.35 : isRest ? 1.75 : 2.15
        let breatheAmp = isSleep ? 0.038 : 0.025
        let breathe = CGFloat(sin(timeSec * breatheRate)) * s * breatheAmp
        let blink = isCurious && (timeSec.truncatingRemainder(dividingBy: 4.6) > 4.44)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        if flipX { ctx.scaleBy(x: -1, y: 1) }

        ctx.fill(
            Path(ellipseIn: CGRect(x: -s * 1.24, y: s * 0.06 - s * 0.28, width: s * 2.48, height: s * 0.56)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.14))
        )

        var tailCtx = ctx
        tailCtx.translateBy(x: s * 0.86, y: -s * 0.24 - breathe * 0.4)
        tailCtx.rotate(by: .radians(0.22 + (isCurious ? sin(timeSec * 2.8) * 0.16 : sin(timeSec) * 0.05)))
        let tailRect = CGRect(x: -s * 0.16, y: -s * 0.24, width: s * 0.60, height: s * 0.28)
        let tailPath = Path(ellipseIn: tailRect)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: s * 0.17, y: -s * 0.35, width: s * 0.34, height: s * 0.34)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: tailRect, step: max(2.4, s * 0.14), color: knitMark)
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.90)

        let bodyY = -s * 0.37 - breathe * 0.5
        let bodyRy = s * 0.45 + breathe * 0.45
        let bodyRect = CGRect(x: s * 0.05 - s * 0.96, y: bodyY - bodyRy, width: s * 1.92, height: bodyRy * 2)
        let bodyPath = Path(ellipseIn: bodyRect)
        ctx.fill(bodyPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -s * 0.8, y: bodyY - bodyRy), endPoint: CGPoint(x: s * 0.8, y: bodyY + bodyRy)))
        ctx.drawLayer { layer in
            layer.clip(to: bodyPath)
            layer.fill(Path(ellipseIn: CGRect(x: s * 0.48, y: bodyY - bodyRy * 0.80, width: s * 0.68, height: bodyRy * 1.24)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: -s * 0.86, y: bodyY - bodyRy * 0.30, width: s * 0.60, height: bodyRy * 1.04)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: bodyRect, step: max(2.5, s * 0.155), color: knitMark)
        }
        ctx.stroke(bodyPath, with: .color(greyStroke), lineWidth: strokeW)

        for (px, py, isBack) in [(s * 0.44, -s * 0.03, true), (-s * 0.82, -s * 0.04, false), (-s * 0.34, -s * 0.01, false)] {
            let pr = CGRect(x: px - s * 0.29, y: py - s * 0.16, width: s * 0.58, height: s * 0.32)
            let pPath = Path(ellipseIn: pr)
            ctx.fill(pPath, with: .color(isBack ? whiteShade : whiteMain))
            ctx.drawLayer { layer in
                layer.clip(to: pPath)
                drawKnitStitches(in: &layer, rect: pr, step: max(2.4, s * 0.15), color: whiteKnit)
            }
            ctx.stroke(pPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)
        }

        var scfCtx = ctx
        scfCtx.translateBy(x: -s * 0.30, y: -s * 0.38 - breathe * 0.45)
        scfCtx.rotate(by: .radians(-0.18))
        drawTwoTailScarf(in: &scfCtx, x: 0, y: 0, s: s * 0.82, sway: sin(timeSec * 1.4) * 0.035, longLen: s * 0.30, shortLen: s * 0.20, strokeW: strokeW, longAngle: -0.35)

        var headCtx = ctx
        let headX = isCurious ? -s * 0.56 : -s * 0.62
        let headY = isCurious ? (-s * 0.72 - breathe * 0.35) : isRest ? (-s * 0.54 - breathe * 0.45) : (-s * 0.45 - breathe * 0.55)
        let headTilt = isCurious ? (0.09 + sin(timeSec * 1.4) * 0.025) : isRest ? -0.02 : (-0.08 + sin(timeSec * 1.35) * 0.015)
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headTilt))

        if isCurious {
            drawFoldedEar(in: &headCtx, x: -s * 0.34, y: -s * 0.08, s: s * 0.78, rot: 0.24, dir: -1, strokeW: strokeW)
        }

        let headRect = CGRect(x: -s * 0.46, y: -s * 0.46, width: s * 0.92, height: s * 0.88)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -s * 0.12, y: -s * 0.18), startRadius: s * 0.05, endRadius: s * 0.48))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: max(2.4, s * 0.145), color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzzleX = isCurious ? -s * 0.14 : -s * 0.22
        let muzzleY = s * 0.16
        let muzRect = CGRect(x: muzzleX - s * 0.34, y: muzzleY - s * 0.25, width: s * 0.68, height: s * 0.50)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: muzzleX - s * 0.08, y: muzzleY - s * 0.08), startRadius: s * 0.03, endRadius: s * 0.36))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: max(2.3, s * 0.135), color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let noseX = isCurious ? -s * 0.18 : -s * 0.32
        let noseY = s * 0.07
        headCtx.fill(Path(ellipseIn: CGRect(x: noseX - s * 0.09, y: noseY - s * 0.068, width: s * 0.18, height: s * 0.136)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: noseX, y: noseY + s * 0.062))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.18), control: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.14))
        smile.move(to: CGPoint(x: noseX - s * 0.12, y: noseY + s * 0.14))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.16, y: noseY + s * 0.14), control: CGPoint(x: noseX + s * 0.02, y: noseY + s * 0.25))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.25, s * 0.038), lineCap: .round))

        var brow = Path()
        brow.addArc(center: CGPoint(x: -s * 0.12, y: -s * 0.20), radius: s * 0.105, startAngle: .radians(-.pi * 0.78), endAngle: .radians(-.pi * 0.22), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, s * 0.034), lineCap: .round))
        headCtx.fill(Path(ellipseIn: CGRect(x: -s * 0.105, y: s * 0.06, width: s * 0.17, height: s * 0.10)), with: .color(blush))

        let localGaze = settings.enableEyeTracking ? CGPoint(x: flipX ? -lookOffset.x : lookOffset.x, y: lookOffset.y) : .zero
        if isCurious {
            drawKnitEye(in: &headCtx, x: -s * 0.25, y: -s * 0.11, r: s * 0.068, style: blink ? .blinking : .open, gaze: localGaze)
            drawKnitEye(in: &headCtx, x: s * 0.04, y: -s * 0.12, r: s * 0.072, style: blink ? .blinking : .open, gaze: localGaze)
        } else if isRest {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.09, r: s * 0.074, style: .halfSquint)
        } else {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.07, r: s * 0.080, style: .sleeping)
        }

        let dreamTwitch = isSleep && (timeSec.truncatingRemainder(dividingBy: 7.2) > 6.75) ? sin(timeSec * 30.0) * 0.10 : 0.0
        let earRot = (isCurious ? -0.18 : isRest ? -0.04 : 0.08) + dreamTwitch
        drawFoldedEar(in: &headCtx, x: s * 0.27, y: -s * 0.14, s: s * 0.86, rot: earRot, dir: 1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: -s * 0.04, eyeY: -s * 0.10, topY: -s * 0.45, scale: s / 44.0, isSide: true)
    }

    // MARK: Head Accessories (Study Glasses / Bow / Sleep Cap / Little Sprout)

    private var resolvedLook: DabingResolvedLook {
        DabingLookResolver.resolve(
            outfitId: outfitId,
            accessory: settings.accessory,
            focusActive: focusActive,
            focusBehavior: settings.focusBehavior,
            activeFestival: resolvedFestival,
            suppressHolidayCap: settings.suppressHolidayCap
        )
    }

    private func drawHeadAccessory(in ctx: inout GraphicsContext, cx: CGFloat, eyeY: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool, facingAway: Bool = false) {
        let resolved = resolvedLook
        if resolved.outfitId != "none" {
            drawSeasonalOutfitOverlay(in: &ctx, outfitId: resolved.outfitId, cx: cx, eyeY: eyeY, topY: topY, scale: s, isSide: isSide)
        } else {
            switch resolved.festiveMiniCap {
            case .christmas:
                drawFestiveMiniSantaCap(in: &ctx, cx: cx, topY: topY, scale: s, isSide: isSide)
            case .newYear:
                drawFestiveMiniNewYearCap(in: &ctx, cx: cx, topY: topY, scale: s, isSide: isSide)
            case .springFestival:
                drawFestiveMiniSpringCap(in: &ctx, cx: cx, topY: topY, scale: s, isSide: isSide)
            case .none:
                break
            }
        }
        switch resolved.accessory {
        case .none:
            return
        case .glasses:
            guard !facingAway else { return }
            let frameColor = Color(red: 0.34, green: 0.24, blue: 0.16)
            let lensTint = Color.white.opacity(0.24)
            if isSide {
                let r = 6.2 * s
                let lx = cx + 5.5 * s
                let lens = Path(ellipseIn: CGRect(x: lx - r, y: eyeY - r, width: r * 2, height: r * 2))
                ctx.fill(lens, with: .color(lensTint))
                ctx.stroke(lens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                var arm = Path()
                arm.move(to: CGPoint(x: lx - r, y: eyeY))
                arm.addLine(to: CGPoint(x: lx - r - 11 * s, y: eyeY - 1.5 * s))
                ctx.stroke(arm, with: .color(frameColor), lineWidth: max(1.0, 1.3 * s))
            } else {
                let r = 6.2 * s
                let sep = 7.6 * s
                let leftLens = Path(ellipseIn: CGRect(x: cx - sep - r, y: eyeY - r, width: r * 2, height: r * 2))
                let rightLens = Path(ellipseIn: CGRect(x: cx + sep - r, y: eyeY - r, width: r * 2, height: r * 2))
                ctx.fill(leftLens, with: .color(lensTint))
                ctx.fill(rightLens, with: .color(lensTint))
                ctx.stroke(leftLens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                ctx.stroke(rightLens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                var bridge = Path()
                bridge.move(to: CGPoint(x: cx - sep + r, y: eyeY))
                bridge.addQuadCurve(to: CGPoint(x: cx + sep - r, y: eyeY), control: CGPoint(x: cx, y: eyeY - 2.2 * s))
                ctx.stroke(bridge, with: .color(frameColor), lineWidth: max(1.0, 1.35 * s))
            }
        case .bow:
            var bCtx = ctx
            bCtx.translateBy(x: cx + (isSide ? -4 * s : 11 * s), y: topY + 2 * s)
            bCtx.rotate(by: .radians(isSide ? -0.18 : 0.24))
            let bowMain = Color(red: 0.91, green: 0.42, blue: 0.56)
            let bowDark = Color(red: 0.72, green: 0.26, blue: 0.40)
            var leftWing = Path()
            leftWing.move(to: .zero)
            leftWing.addQuadCurve(to: CGPoint(x: -11 * s, y: -5 * s), control: CGPoint(x: -6 * s, y: -8 * s))
            leftWing.addQuadCurve(to: CGPoint(x: -10 * s, y: 5 * s), control: CGPoint(x: -13 * s, y: 0))
            leftWing.closeSubpath()
            var rightWing = Path()
            rightWing.move(to: .zero)
            rightWing.addQuadCurve(to: CGPoint(x: 11 * s, y: -5 * s), control: CGPoint(x: 6 * s, y: -8 * s))
            rightWing.addQuadCurve(to: CGPoint(x: 10 * s, y: 5 * s), control: CGPoint(x: 13 * s, y: 0))
            rightWing.closeSubpath()
            bCtx.fill(leftWing, with: .color(bowMain))
            bCtx.fill(rightWing, with: .color(bowMain))
            bCtx.stroke(leftWing, with: .color(bowDark), lineWidth: 1.0 * s)
            bCtx.stroke(rightWing, with: .color(bowDark), lineWidth: 1.0 * s)
            bCtx.fill(Path(ellipseIn: CGRect(x: -3 * s, y: -3 * s, width: 6 * s, height: 6 * s)), with: .color(bowDark))
        case .sleepCap:
            var cCtx = ctx
            cCtx.translateBy(x: cx, y: topY + 3 * s)
            var cap = Path()
            cap.move(to: CGPoint(x: -15 * s, y: 2 * s))
            cap.addQuadCurve(to: CGPoint(x: 14 * s, y: 2 * s), control: CGPoint(x: 0, y: -18 * s))
            cap.addQuadCurve(to: CGPoint(x: -15 * s, y: 2 * s), control: CGPoint(x: 0, y: 5 * s))
            cap.closeSubpath()
            cCtx.fill(cap, with: .linearGradient(Gradient(colors: [blueSoft, scarf.main]), startPoint: CGPoint(x: -14 * s, y: -12 * s), endPoint: CGPoint(x: 14 * s, y: 4 * s)))
            cCtx.stroke(cap, with: .color(greyStroke), lineWidth: 1.1 * s)
            var tail = Path()
            tail.move(to: CGPoint(x: 2 * s, y: -11 * s))
            tail.addQuadCurve(to: CGPoint(x: -18 * s, y: -5 * s), control: CGPoint(x: -10 * s, y: -16 * s))
            cCtx.stroke(tail, with: .color(scarf.main), style: StrokeStyle(lineWidth: 5.5 * s, lineCap: .round))
            let cuff = Path(roundedRect: CGRect(x: -16 * s, y: -1.5 * s, width: 31 * s, height: 6 * s), cornerRadius: 3 * s)
            cCtx.fill(cuff, with: .color(whiteMain))
            cCtx.stroke(cuff, with: .color(greyStroke), lineWidth: 1.0 * s)
            let pom = Path(ellipseIn: CGRect(x: -23 * s, y: -9 * s, width: 8.5 * s, height: 8.5 * s))
            cCtx.fill(pom, with: .color(whiteMain))
            cCtx.stroke(pom, with: .color(greyStroke), lineWidth: 1.0 * s)
        case .sprout:
            var sCtx = ctx
            let sway = sin(timeSec * 3.4) * 0.12
            sCtx.translateBy(x: cx, y: topY + 1 * s)
            sCtx.rotate(by: .radians(sway))
            let stemColor = Color(red: 0.25, green: 0.62, blue: 0.34)
            let leafLight = Color(red: 0.44, green: 0.80, blue: 0.46)
            var stem = Path()
            stem.move(to: .zero)
            stem.addQuadCurve(to: CGPoint(x: 0, y: -12 * s), control: CGPoint(x: 2.5 * s, y: -6 * s))
            sCtx.stroke(stem, with: .color(stemColor), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
            var leafL = Path()
            leafL.move(to: CGPoint(x: 0, y: -10 * s))
            leafL.addQuadCurve(to: CGPoint(x: -10 * s, y: -16 * s), control: CGPoint(x: -6 * s, y: -18 * s))
            leafL.addQuadCurve(to: CGPoint(x: 0, y: -10 * s), control: CGPoint(x: -5 * s, y: -8 * s))
            var leafR = Path()
            leafR.move(to: CGPoint(x: 0, y: -11 * s))
            leafR.addQuadCurve(to: CGPoint(x: 10 * s, y: -17 * s), control: CGPoint(x: 6 * s, y: -19 * s))
            leafR.addQuadCurve(to: CGPoint(x: 0, y: -11 * s), control: CGPoint(x: 5 * s, y: -9 * s))
            sCtx.fill(leafL, with: .color(leafLight))
            sCtx.fill(leafR, with: .color(leafLight))
            sCtx.stroke(leafL, with: .color(stemColor), lineWidth: 1.0 * s)
            sCtx.stroke(leafR, with: .color(stemColor), lineWidth: 1.0 * s)

        case .lanternPin:
            let side: CGFloat = isSide && cx > 0 ? -1 : 1
            let pinX = cx + (isSide ? 16 : 13) * s * side
            drawLanternPin(in: ctx, x: pinX, y: topY + 7 * s, side: side, scale: s)

        case .starHeadband:
            // Festive New Year spring headband with twin bouncing golden stars
            var hCtx = ctx
            hCtx.translateBy(x: cx, y: topY + 3.2 * s)
            let bandW: CGFloat = isSide ? 11.0 * s : 16.5 * s
            var band = Path()
            band.move(to: CGPoint(x: -bandW, y: 2.5 * s))
            band.addQuadCurve(to: CGPoint(x: bandW, y: 2.5 * s), control: CGPoint(x: 0, y: -4.2 * s))
            hCtx.stroke(band, with: .color(Color(red: 0.17, green: 0.28, blue: 0.54)), style: StrokeStyle(lineWidth: 3.0 * s, lineCap: .round))
            hCtx.stroke(band, with: .color(Color(red: 0.98, green: 0.83, blue: 0.34).opacity(0.85)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round, dash: [2.5 * s, 2.5 * s]))

            let bounceL = CGFloat(sin(timeSec * 4.8) * 1.4) * s
            let bounceR = CGFloat(sin(timeSec * 4.8 + 1.1) * 1.4) * s
            let stalks: [(CGFloat, CGFloat, CGFloat, CGFloat)] = isSide
                ? [(-2.5 * s, -1.5 * s, -6.5 * s, -14.5 * s + bounceL), (2.5 * s, -1.5 * s, 6.5 * s, -13.5 * s + bounceR)]
                : [(-7.5 * s, -0.5 * s, -12.5 * s, -14.5 * s + bounceL), (7.5 * s, -0.5 * s, 12.5 * s, -14.5 * s + bounceR)]
            for (idx, (bx, by, tx, ty)) in stalks.enumerated() {
                var wire = Path()
                wire.move(to: CGPoint(x: bx, y: by))
                wire.addQuadCurve(to: CGPoint(x: tx, y: ty), control: CGPoint(x: (bx + tx) * 0.5 + (idx == 0 ? -2.2 : 2.2) * s, y: (by + ty) * 0.5))
                hCtx.stroke(wire, with: .color(Color(red: 0.92, green: 0.72, blue: 0.22)), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
                let twinkle = 0.65 + 0.35 * sin(timeSec * 5.0 + Double(idx) * 1.7)
                let starR: CGFloat = (idx == 0 ? 5.6 : 4.8) * s
                hCtx.fill(
                    Path(ellipseIn: CGRect(x: tx - starR * 1.5, y: ty - starR * 1.5, width: starR * 3.0, height: starR * 3.0)),
                    with: .radialGradient(
                        Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.42).opacity(0.45 * twinkle), .clear]),
                        center: CGPoint(x: tx, y: ty),
                        startRadius: 1,
                        endRadius: starR * 1.5
                    )
                )
                let star = fivePointStarPath(center: CGPoint(x: tx, y: ty), outerR: starR, innerR: starR * 0.45)
                hCtx.fill(star, with: .color(Color(red: 1.0, green: 0.87, blue: 0.30)))
                hCtx.stroke(star, with: .color(Color(red: 0.72, green: 0.48, blue: 0.08)), lineWidth: 0.85 * s)
            }

        case .plumBlossom:
            // Delicate winter crimson plum blossom hairpin with twig, 5 petals & bud
            var pCtx = ctx
            let flutter = sin(timeSec * 2.6) * 0.05
            pCtx.translateBy(x: cx + (isSide ? -4 * s : 11.5 * s), y: topY + 2.2 * s)
            pCtx.rotate(by: .radians((isSide ? -0.15 : 0.22) + flutter))
            // Tiny dark plum branch & leaf
            var twig = Path()
            twig.move(to: CGPoint(x: -9.5 * s, y: 2.5 * s))
            twig.addQuadCurve(to: CGPoint(x: 9.0 * s, y: -3.8 * s), control: CGPoint(x: 0, y: -1.2 * s))
            pCtx.stroke(twig, with: .color(Color(red: 0.38, green: 0.24, blue: 0.18)), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
            // Tiny unopened crimson bud at twig tip
            pCtx.fill(Path(ellipseIn: CGRect(x: 6.2 * s, y: -6.4 * s, width: 4.2 * s, height: 4.2 * s)), with: .color(Color(red: 0.88, green: 0.22, blue: 0.36)))
            // Jade leaf accent
            var leaf = Path()
            leaf.move(to: CGPoint(x: -4.5 * s, y: 0.5 * s))
            leaf.addQuadCurve(to: CGPoint(x: -10.5 * s, y: -4.8 * s), control: CGPoint(x: -9.5 * s, y: 0.5 * s))
            leaf.addQuadCurve(to: CGPoint(x: -4.5 * s, y: 0.5 * s), control: CGPoint(x: -6.0 * s, y: -4.2 * s))
            pCtx.fill(leaf, with: .color(Color(red: 0.28, green: 0.64, blue: 0.40)))
            // 5 rounded plum blossom petals
            let petalOuter = Color(red: 0.90, green: 0.24, blue: 0.40)
            let petalInner = Color(red: 0.98, green: 0.62, blue: 0.72)
            for k in 0..<5 {
                let ang = Double(k) * (2.0 * .pi / 5.0) - .pi / 2.0
                let px = CGFloat(cos(ang)) * 4.4 * s
                let py = CGFloat(sin(ang)) * 4.4 * s - 2.0 * s
                let petalRect = CGRect(x: px - 3.6 * s, y: py - 3.6 * s, width: 7.2 * s, height: 7.2 * s)
                pCtx.fill(
                    Path(ellipseIn: petalRect),
                    with: .radialGradient(Gradient(colors: [petalInner, petalOuter]), center: CGPoint(x: px, y: py), startRadius: 0.5, endRadius: 4.0 * s)
                )
            }
            // Golden center & tiny stamen dots
            pCtx.fill(Path(ellipseIn: CGRect(x: -2.0 * s, y: -4.0 * s, width: 4.0 * s, height: 4.0 * s)), with: .color(Color(red: 1.0, green: 0.86, blue: 0.32)))
        }
    }

    private func fivePointStarPath(center: CGPoint, outerR: CGFloat, innerR: CGFloat) -> Path {
        var star = Path()
        for i in 0..<10 {
            let ang = -Double.pi / 2.0 + Double(i) * Double.pi / 5.0
            let rad = (i % 2 == 0) ? outerR : innerR
            let pt = CGPoint(x: center.x + CGFloat(cos(ang)) * rad, y: center.y + CGFloat(sin(ang)) * rad)
            if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
        }
        star.closeSubpath()
        return star
    }

    /// A plum blossom clasp holds the cord off the ear. Gravity keeps the lantern
    /// upright when the head tilts, while its silk fringe trails the heavier body.
    private func drawLanternPin(in context: GraphicsContext, x: CGFloat, y: CGFloat, side: CGFloat, scale: CGFloat) {
        let wine = Color(red: 0.55, green: 0.10, blue: 0.12)
        let vermilion = Color(red: 0.88, green: 0.18, blue: 0.14)
        let amber = Color(red: 0.99, green: 0.66, blue: 0.18)
        let gold = Color(red: 1, green: 0.88, blue: 0.47)
        let brass = Color(red: 0.59, green: 0.31, blue: 0.08)
        var clip = context
        clip.translateBy(x: x, y: y)
        clip.scaleBy(x: side * scale, y: scale)
        let hook = CGPoint(x: 10.5, y: 0.75)
        let clasp = Path { path in
            path.move(to: CGPoint(x: -1, y: 1))
            path.addQuadCurve(to: hook, control: CGPoint(x: 8, y: -4))
        }
        clip.stroke(clasp, with: .color(brass), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        clip.stroke(clasp, with: .color(gold), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))
        for _ in 0..<5 {
            clip.rotate(by: .degrees(72))
            let petal = Path(ellipseIn: CGRect(x: -1.8, y: -4.2, width: 3.6, height: 4.7))
            clip.fill(petal, with: .color(vermilion))
            clip.stroke(petal, with: .color(wine), lineWidth: 0.45)
        }
        clip.fill(Path(ellipseIn: CGRect(x: -1.7, y: -1.7, width: 3.4, height: 3.4)), with: .color(gold))

        var pin = clip
        pin.translateBy(x: hook.x, y: hook.y)
        let gravity = pin.transform.inverted()
        let down = atan2(-gravity.c, gravity.d)
        let swing = sin(3.6 * timeSec) * 0.095 + sin(5.2 * timeSec) * 0.04
        pin.rotate(by: .radians(down + swing))
        let loop = Path { path in
            path.move(to: CGPoint(x: -2.6, y: 6))
            path.addQuadCurve(to: .zero, control: CGPoint(x: -1.6, y: 3))
            path.addQuadCurve(to: CGPoint(x: 2.6, y: 6), control: CGPoint(x: 1.6, y: 3))
        }
        pin.stroke(loop, with: .color(wine), lineWidth: 1.2)
        pin.fill(Path(ellipseIn: CGRect(x: -1.25, y: -1.25, width: 2.5, height: 2.5)), with: .color(amber))
        let silk = Path(roundedRect: CGRect(x: -6.9, y: 5.5, width: 13.8, height: 11.5), cornerRadius: 5)
        pin.fill(silk, with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.61, blue: 0.28), vermilion, wine]),
            center: CGPoint(x: -1.3, y: 10.1), startRadius: 0.4, endRadius: 7.5
        ))
        pin.stroke(silk, with: .color(wine), lineWidth: 0.95)
        for direction: CGFloat in [-1, 1] {
            let rib = Path { path in
                path.move(to: CGPoint(x: direction * 1.8, y: 5.9))
                path.addQuadCurve(to: CGPoint(x: direction * 1.8, y: 16.3),
                                  control: CGPoint(x: direction * 5.6, y: 11.2))
            }
            pin.stroke(rib, with: .color(gold.opacity(0.70)), lineWidth: 0.76)
        }
        for cy: CGFloat in [5, 16.8] {
            let cap = Path(roundedRect: CGRect(x: -3.8, y: cy - 1.1, width: 7.6, height: 2.2), cornerRadius: 0.75)
            pin.fill(cap, with: .linearGradient(Gradient(colors: [amber, gold, amber]),
                                                startPoint: CGPoint(x: -3.8, y: cy), endPoint: CGPoint(x: 3.8, y: cy)))
            pin.stroke(cap, with: .color(brass), lineWidth: 0.65)
        }
        pin.translateBy(x: 0, y: 18)
        pin.rotate(by: .radians(sin(timeSec * 3.6 - 1.1) * 0.18 - swing * 0.5))
        for i: CGFloat in [-1, 0, 1] {
            let strand = Path { p in
                p.move(to: .zero)
                p.addQuadCurve(to: CGPoint(x: 2 * i, y: 7 - abs(i)),
                               control: CGPoint(x: i, y: 4))
            }
            pin.stroke(strand, with: .color(i == 0 ? vermilion : wine),
                       style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
        }
        pin.fill(Path(ellipseIn: CGRect(x: -1.5, y: 0, width: 3, height: 2.4)), with: .color(gold))
    }

    private func drawFestiveMiniNewYearCap(in ctx: inout GraphicsContext, cx: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool) {
        var hCtx = ctx
        hCtx.translateBy(x: cx, y: topY + 2.5 * s)
        let navyTop = Color(red: 0.22, green: 0.37, blue: 0.68)
        let navyDeep = Color(red: 0.10, green: 0.18, blue: 0.38)
        let gold = Color(red: 0.99, green: 0.84, blue: 0.32)
        let sway = sin(timeSec * 3.0) * 0.9 * s

        var cone = Path()
        cone.move(to: CGPoint(x: -11.5 * s, y: 1.2 * s))
        cone.addLine(to: CGPoint(x: (isSide ? -1.5 : 1.5) * s + sway * 0.4, y: -18.5 * s))
        cone.addLine(to: CGPoint(x: 11.5 * s, y: 1.2 * s))
        cone.addQuadCurve(to: CGPoint(x: -11.5 * s, y: 1.2 * s), control: CGPoint(x: 0, y: 3.8 * s))
        cone.closeSubpath()
        hCtx.fill(cone, with: .linearGradient(Gradient(colors: [navyTop, navyDeep]), startPoint: CGPoint(x: -10 * s, y: -14 * s), endPoint: CGPoint(x: 10 * s, y: 3 * s)))
        hCtx.stroke(cone, with: .color(gold.opacity(0.85)), lineWidth: 1.0 * s)

        // Diagonal golden celebratory stripe
        var stripe = Path()
        stripe.move(to: CGPoint(x: -7.5 * s, y: -2.0 * s))
        stripe.addLine(to: CGPoint(x: 4.5 * s, y: -8.2 * s))
        hCtx.stroke(stripe, with: .color(gold.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6 * s, lineCap: .round))

        // Champagne-gold ruffled brim
        let brim = Path(roundedRect: CGRect(x: -13.0 * s, y: -1.4 * s, width: 26.0 * s, height: 5.0 * s), cornerRadius: 2.5 * s)
        hCtx.fill(brim, with: .color(gold))
        hCtx.stroke(brim, with: .color(Color(red: 0.72, green: 0.50, blue: 0.10)), lineWidth: 0.85 * s)

        // Sparkling star topper
        let topX = (isSide ? -1.5 : 1.5) * s + sway * 0.4
        let topYStar = -19.2 * s
        let star = fivePointStarPath(center: CGPoint(x: topX, y: topYStar), outerR: 4.8 * s, innerR: 2.1 * s)
        hCtx.fill(star, with: .color(Color(red: 1.0, green: 0.92, blue: 0.46)))
        hCtx.stroke(star, with: .color(Color(red: 0.76, green: 0.52, blue: 0.08)), lineWidth: 0.8 * s)
    }

    private func drawFestiveMiniSpringCap(in ctx: inout GraphicsContext, cx: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool) {
        var hCtx = ctx
        hCtx.translateBy(x: cx, y: topY + 2.8 * s)
        let redLight = Color(red: 0.94, green: 0.24, blue: 0.24)
        let redDeep = Color(red: 0.68, green: 0.10, blue: 0.14)
        let gold = Color(red: 0.98, green: 0.82, blue: 0.30)

        var dome = Path()
        dome.move(to: CGPoint(x: -13.2 * s, y: 1.2 * s))
        dome.addQuadCurve(to: CGPoint(x: 13.2 * s, y: 1.2 * s), control: CGPoint(x: 0, y: -17.5 * s))
        dome.closeSubpath()
        hCtx.fill(dome, with: .linearGradient(Gradient(colors: [redLight, redDeep]), startPoint: CGPoint(x: -10 * s, y: -12 * s), endPoint: CGPoint(x: 10 * s, y: 2 * s)))
        hCtx.stroke(dome, with: .color(redDeep), lineWidth: 0.95 * s)

        // Golden brocade brim
        let brim = Path(roundedRect: CGRect(x: -14.2 * s, y: -1.4 * s, width: 28.4 * s, height: 5.0 * s), cornerRadius: 2.5 * s)
        hCtx.fill(brim, with: .color(gold))
        hCtx.stroke(brim, with: .color(Color(red: 0.68, green: 0.44, blue: 0.08)), lineWidth: 0.85 * s)

        // Mini gold diamond luck emblem on front
        let mx: CGFloat = isSide ? 3.0 * s : 0
        var diamond = Path()
        diamond.move(to: CGPoint(x: mx, y: -8.6 * s))
        diamond.addLine(to: CGPoint(x: mx + 3.4 * s, y: -5.2 * s))
        diamond.addLine(to: CGPoint(x: mx, y: -1.8 * s))
        diamond.addLine(to: CGPoint(x: mx - 3.4 * s, y: -5.2 * s))
        diamond.closeSubpath()
        hCtx.fill(diamond, with: .color(gold))

        // Red silk button knot on crown + tiny swaying tassel
        hCtx.fill(Path(ellipseIn: CGRect(x: -2.8 * s, y: -11.4 * s, width: 5.6 * s, height: 5.0 * s)), with: .color(redLight))
        hCtx.stroke(Path(ellipseIn: CGRect(x: -2.8 * s, y: -11.4 * s, width: 5.6 * s, height: 5.0 * s)), with: .color(gold), lineWidth: 0.85 * s)
        let sway = CGFloat(sin(timeSec * 3.2) * 1.4) * s
        var tassel = Path()
        let tx = (isSide ? -12.0 : 12.0) * s
        tassel.move(to: CGPoint(x: tx, y: 2.4 * s))
        tassel.addQuadCurve(to: CGPoint(x: tx + (isSide ? -2.5 : 2.5) * s + sway, y: 10.5 * s), control: CGPoint(x: tx + sway * 0.5, y: 6.5 * s))
        hCtx.stroke(tassel, with: .color(gold), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
    }

    private func drawFestiveMiniSantaCap(in ctx: inout GraphicsContext, cx: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool) {
        var hCtx = ctx
        hCtx.translateBy(x: cx, y: topY + 2.5 * s)
        let capRed = Color(red: 0.86, green: 0.19, blue: 0.23)
        let capDark = Color(red: 0.64, green: 0.11, blue: 0.15)
        let sway = sin(timeSec * 2.8) * 1.1 * s

        var dome = Path()
        dome.move(to: CGPoint(x: -14.0 * s, y: 1.2 * s))
        dome.addQuadCurve(to: CGPoint(x: 14.0 * s, y: 1.2 * s), control: CGPoint(x: (isSide ? -2.0 : 2.0) * s, y: -21.0 * s))
        dome.addQuadCurve(to: CGPoint(x: -14.0 * s, y: 1.2 * s), control: CGPoint(x: 0, y: 4.0 * s))
        dome.closeSubpath()
        hCtx.fill(
            dome,
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.95, green: 0.29, blue: 0.30), capRed, capDark]),
                startPoint: CGPoint(x: -12 * s, y: -14 * s),
                endPoint: CGPoint(x: 12 * s, y: 4 * s)
            )
        )
        hCtx.stroke(dome, with: .color(capDark.opacity(0.85)), lineWidth: 1.0 * s)

        // Subtle knitted rib accent
        var rib = Path()
        rib.move(to: CGPoint(x: -7 * s, y: -1 * s))
        rib.addQuadCurve(to: CGPoint(x: 0, y: -11 * s), control: CGPoint(x: -4 * s, y: -7 * s))
        hCtx.stroke(rib, with: .color(Color.white.opacity(0.24)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))

        // Fluffy white brim
        let brim = Path(roundedRect: CGRect(x: -15.5 * s, y: -1.8 * s, width: 31.0 * s, height: 6.4 * s), cornerRadius: 3.2 * s)
        hCtx.fill(brim, with: .color(whiteMain))
        hCtx.stroke(brim, with: .color(greyStroke.opacity(0.65)), lineWidth: 0.95 * s)

        // Tiny holly-leaf + golden berry dot on the brim corner
        let bx = (isSide ? -9.5 : 9.5) * s
        hCtx.fill(Path(ellipseIn: CGRect(x: bx - 2.2 * s, y: -0.6 * s, width: 4.4 * s, height: 4.4 * s)), with: .color(Color(red: 0.20, green: 0.56, blue: 0.34)))
        hCtx.fill(Path(ellipseIn: CGRect(x: bx - 1.2 * s, y: 0.2 * s, width: 2.4 * s, height: 2.4 * s)), with: .color(Color(red: 0.98, green: 0.82, blue: 0.26)))

        // Bouncy white pom-pom at peak
        let pomX = (isSide ? -4.5 : 4.5) * s + sway * 0.55
        let pomY = -15.5 * s + abs(sway) * 0.25
        let pom = Path(ellipseIn: CGRect(x: pomX - 4.0 * s, y: pomY - 4.0 * s, width: 8.0 * s, height: 8.0 * s))
        hCtx.fill(pom, with: .color(whiteMain))
        hCtx.stroke(pom, with: .color(greyStroke.opacity(0.6)), lineWidth: 0.95 * s)
    }

    private func drawSeasonalOutfitOverlay(in ctx: inout GraphicsContext, outfitId: String, cx: CGFloat, eyeY: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool) {
        switch outfitId {
        case "santa_suit":
            // Festive red Santa hat with plush white fur trim, drooping tail & golden jingle bell
            var hCtx = ctx
            hCtx.translateBy(x: cx, y: topY + 2.5 * s)
            let santaRed = Color(red: 0.84, green: 0.14, blue: 0.18)
            let santaDark = Color(red: 0.62, green: 0.08, blue: 0.12)
            var cone = Path()
            cone.move(to: CGPoint(x: -16.5 * s, y: 1.5 * s))
            cone.addQuadCurve(to: CGPoint(x: 16.5 * s, y: 1.5 * s), control: CGPoint(x: -1 * s, y: -24 * s))
            cone.addQuadCurve(to: CGPoint(x: -16.5 * s, y: 1.5 * s), control: CGPoint(x: 0, y: 5 * s))
            cone.closeSubpath()
            hCtx.fill(cone, with: .linearGradient(Gradient(colors: [Color(red: 0.94, green: 0.24, blue: 0.24), santaRed, santaDark]), startPoint: CGPoint(x: -14 * s, y: -16 * s), endPoint: CGPoint(x: 15 * s, y: 5 * s)))
            hCtx.stroke(cone, with: .color(santaDark), lineWidth: 1.1 * s)

            // Drooping hat tail swaying gently
            let tailSway = sin(timeSec * 3.0) * 1.4 * s
            var tail = Path()
            tail.move(to: CGPoint(x: 2 * s, y: -14 * s))
            tail.addQuadCurve(to: CGPoint(x: (isSide ? -20 : 20) * s, y: -5 * s + tailSway), control: CGPoint(x: (isSide ? -12 : 13) * s, y: -21 * s))
            hCtx.stroke(tail, with: .color(santaRed), style: StrokeStyle(lineWidth: 6.2 * s, lineCap: .round))

            // Fluffy white fur cuff
            let cuff = Path(roundedRect: CGRect(x: -18 * s, y: -2.2 * s, width: 36 * s, height: 7.2 * s), cornerRadius: 3.6 * s)
            hCtx.fill(cuff, with: .color(whiteMain))
            hCtx.stroke(cuff, with: .color(greyStroke.opacity(0.65)), lineWidth: 1.0 * s)

            // Fluffy white pom-pom at tip
            let pomX: CGFloat = (isSide ? -23.5 : 16.5) * s
            let pom = Path(ellipseIn: CGRect(x: pomX, y: -9 * s + tailSway, width: 8.8 * s, height: 8.8 * s))
            hCtx.fill(pom, with: .color(whiteMain))
            hCtx.stroke(pom, with: .color(greyStroke.opacity(0.6)), lineWidth: 1.0 * s)

            // Tiny festive red-white cape collar accent beneath chin
            let collarY = (eyeY - topY) + 18 * s
            var cape = Path()
            cape.move(to: CGPoint(x: -15 * s, y: collarY))
            cape.addQuadCurve(to: CGPoint(x: 15 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 11 * s))
            cape.addQuadCurve(to: CGPoint(x: -15 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 3 * s))
            cape.closeSubpath()
            hCtx.fill(cape, with: .color(santaRed.opacity(0.92)))
            hCtx.stroke(cape, with: .color(whiteMain), lineWidth: 1.6 * s)
            // Golden jingle bell
            let bell = Path(ellipseIn: CGRect(x: -2.6 * s, y: collarY + 2.4 * s, width: 5.2 * s, height: 5.2 * s))
            hCtx.fill(bell, with: .color(Color(red: 0.98, green: 0.80, blue: 0.20)))
            hCtx.stroke(bell, with: .color(Color(red: 0.68, green: 0.45, blue: 0.06)), lineWidth: 0.9 * s)
            if christmasSeason {
                let twinkle = 0.45 + 0.55 * sin(timeSec * 3.4)
                let gR = 7.5 * s
                hCtx.fill(
                    Path(ellipseIn: CGRect(x: -gR, y: collarY + 5.0 * s - gR, width: gR * 2, height: gR * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color(red: 1.0, green: 0.90, blue: 0.42).opacity(0.42 * twinkle), .clear]),
                        center: CGPoint(x: 0, y: collarY + 5.0 * s),
                        startRadius: 1,
                        endRadius: gR
                    )
                )
            }

        case "winter_cape":
            // Cozy sky-blue knit winter beret + snowflake emblem + sparkling ice cape trim
            var wCtx = ctx
            wCtx.translateBy(x: cx, y: topY + 2.5 * s)
            let iceTop = Color(red: 0.45, green: 0.78, blue: 0.96)
            let iceDeep = Color(red: 0.20, green: 0.50, blue: 0.78)
            let beret = Path(ellipseIn: CGRect(x: -16 * s, y: -11 * s, width: 32 * s, height: 14 * s))
            wCtx.fill(beret, with: .linearGradient(Gradient(colors: [iceTop, iceDeep]), startPoint: CGPoint(x: -12 * s, y: -11 * s), endPoint: CGPoint(x: 12 * s, y: 4 * s)))
            wCtx.stroke(beret, with: .color(whiteMain), lineWidth: 1.2 * s)
            // Little pom on top
            let topPom = Path(ellipseIn: CGRect(x: -3.5 * s, y: -15.5 * s, width: 7 * s, height: 7 * s))
            wCtx.fill(topPom, with: .color(whiteMain))
            // Snowflake collar trim
            let collarY = (eyeY - topY) + 18 * s
            var cape = Path()
            cape.move(to: CGPoint(x: -15 * s, y: collarY))
            cape.addQuadCurve(to: CGPoint(x: 15 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 10 * s))
            cape.addQuadCurve(to: CGPoint(x: -15 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 3 * s))
            cape.closeSubpath()
            wCtx.fill(cape, with: .color(iceDeep.opacity(0.90)))
            wCtx.stroke(cape, with: .color(whiteMain), lineWidth: 1.5 * s)
            // Crisp 6-spoke vector snowflake emblem on beret (zero native emoji)
            let sfCenter = CGPoint(x: 0, y: -4.2 * s)
            let sfR = 3.2 * s
            var sfPath = Path()
            for k in 0..<3 {
                let angle = Double(k) * (.pi / 3.0)
                let dx = CGFloat(cos(angle)) * sfR
                let dy = CGFloat(sin(angle)) * sfR
                sfPath.move(to: CGPoint(x: sfCenter.x - dx, y: sfCenter.y - dy))
                sfPath.addLine(to: CGPoint(x: sfCenter.x + dx, y: sfCenter.y + dy))
            }
            wCtx.stroke(sfPath, with: .color(.white.opacity(0.95)), style: StrokeStyle(lineWidth: max(0.9, 1.05 * s), lineCap: .round))

        case "star_crown":
            // Golden 3-point star crown with sparkling jewels
            var kCtx = ctx
            let floatY = sin(timeSec * 3.8) * 1.0 * s
            kCtx.translateBy(x: cx, y: topY - 1.5 * s + floatY)
            var crown = Path()
            crown.move(to: CGPoint(x: -13 * s, y: 2 * s))
            crown.addLine(to: CGPoint(x: -15 * s, y: -11 * s))
            crown.addLine(to: CGPoint(x: -6 * s, y: -5 * s))
            crown.addLine(to: CGPoint(x: 0, y: -15 * s))
            crown.addLine(to: CGPoint(x: 6 * s, y: -5 * s))
            crown.addLine(to: CGPoint(x: 15 * s, y: -11 * s))
            crown.addLine(to: CGPoint(x: 13 * s, y: 2 * s))
            crown.closeSubpath()
            kCtx.fill(crown, with: .linearGradient(Gradient(colors: [Color(red: 1.0, green: 0.92, blue: 0.44), Color(red: 0.92, green: 0.67, blue: 0.12)]), startPoint: CGPoint(x: 0, y: -15 * s), endPoint: CGPoint(x: 0, y: 3 * s)))
            kCtx.stroke(crown, with: .color(Color(red: 0.65, green: 0.43, blue: 0.05)), lineWidth: 1.15 * s)
            // Center ruby gem
            kCtx.fill(Path(ellipseIn: CGRect(x: -2.5 * s, y: -4.5 * s, width: 5 * s, height: 5 * s)), with: .color(Color(red: 0.90, green: 0.20, blue: 0.34)))
            // Twinkle sparkle
            let tw = 0.55 + 0.45 * sin(timeSec * 5.2)
            var spCtx = kCtx
            spCtx.opacity = tw
            spCtx.draw(Text("✦").font(.system(size: max(6, 8 * s), weight: .bold)).foregroundStyle(Color(red: 1.0, green: 0.95, blue: 0.55)), at: CGPoint(x: 0, y: -19 * s))

        case "newyear_tophat":
            // Midnight-blue & champagne-gold New Year velvet top hat + golden bow tie & starry capelet
            var nCtx = ctx
            nCtx.translateBy(x: cx, y: topY + 2.5 * s)
            let navyLight = Color(red: 0.21, green: 0.35, blue: 0.66)
            let navyMain = Color(red: 0.13, green: 0.22, blue: 0.45)
            let navyDeep = Color(red: 0.08, green: 0.13, blue: 0.28)
            let goldLight = Color(red: 1.00, green: 0.91, blue: 0.52)
            let goldMain = Color(red: 0.94, green: 0.74, blue: 0.22)
            let goldDark = Color(red: 0.66, green: 0.46, blue: 0.08)

            var hatCtx = nCtx
            hatCtx.rotate(by: .radians(isSide ? -0.05 : -0.07))
            // Slightly flared tapered crown
            var crown = Path()
            crown.move(to: CGPoint(x: -12.5 * s, y: 0.5 * s))
            crown.addLine(to: CGPoint(x: -14.8 * s, y: -20.5 * s))
            crown.addQuadCurve(to: CGPoint(x: 14.8 * s, y: -20.5 * s), control: CGPoint(x: 0, y: -23.5 * s))
            crown.addLine(to: CGPoint(x: 12.5 * s, y: 0.5 * s))
            crown.closeSubpath()
            hatCtx.fill(crown, with: .linearGradient(Gradient(colors: [navyLight, navyMain, navyDeep]), startPoint: CGPoint(x: -14 * s, y: -20 * s), endPoint: CGPoint(x: 14 * s, y: 1 * s)))
            hatCtx.stroke(crown, with: .color(navyDeep), lineWidth: 1.05 * s)

            // Champagne-gold satin ribbon band
            var band = Path()
            band.move(to: CGPoint(x: -12.8 * s, y: -5.4 * s))
            band.addQuadCurve(to: CGPoint(x: 12.8 * s, y: -5.4 * s), control: CGPoint(x: 0, y: -3.2 * s))
            band.addLine(to: CGPoint(x: 12.5 * s, y: 0.5 * s))
            band.addQuadCurve(to: CGPoint(x: -12.5 * s, y: 0.5 * s), control: CGPoint(x: 0, y: 2.6 * s))
            band.closeSubpath()
            hatCtx.fill(band, with: .linearGradient(Gradient(colors: [goldLight, goldMain, goldDark]), startPoint: CGPoint(x: -12 * s, y: -5 * s), endPoint: CGPoint(x: 12 * s, y: 2 * s)))

            // Gently curved brim with golden edge
            let brim = Path(ellipseIn: CGRect(x: -20.5 * s, y: -2.4 * s, width: 41.0 * s, height: 7.4 * s))
            hatCtx.fill(brim, with: .linearGradient(Gradient(colors: [navyLight, navyDeep]), startPoint: CGPoint(x: -18 * s, y: -2 * s), endPoint: CGPoint(x: 18 * s, y: 5 * s)))
            hatCtx.stroke(brim, with: .color(goldMain.opacity(0.85)), lineWidth: 1.15 * s)

            // Glowing starburst emblem & constellation dots on the hat crown
            let pulse = 0.65 + 0.35 * sin(timeSec * 4.2)
            let sx: CGFloat = isSide ? 4.2 * s : 0
            let sy: CGFloat = -12.4 * s
            hatCtx.fill(
                Path(ellipseIn: CGRect(x: sx - 7.5 * s, y: sy - 7.5 * s, width: 15 * s, height: 15 * s)),
                with: .radialGradient(Gradient(colors: [goldLight.opacity(0.42 * pulse), .clear]), center: CGPoint(x: sx, y: sy), startRadius: 1, endRadius: 7.5 * s)
            )
            let star = fivePointStarPath(center: CGPoint(x: sx, y: sy), outerR: 5.0 * s, innerR: 2.2 * s)
            hatCtx.fill(star, with: .color(goldLight))
            hatCtx.stroke(star, with: .color(goldDark), lineWidth: 0.75 * s)
            hatCtx.fill(Path(ellipseIn: CGRect(x: sx - 8.5 * s, y: sy - 3.2 * s, width: 2.0 * s, height: 2.0 * s)), with: .color(goldLight.opacity(0.85 * pulse)))
            hatCtx.fill(Path(ellipseIn: CGRect(x: sx + 7.0 * s, y: sy + 1.5 * s, width: 1.8 * s, height: 1.8 * s)), with: .color(goldLight.opacity(0.85 * pulse)))

            // Starry navy collar capelet & golden bow tie beneath chin
            let collarY = (eyeY - topY) + 18 * s
            var cape = Path()
            cape.move(to: CGPoint(x: -15.5 * s, y: collarY))
            cape.addQuadCurve(to: CGPoint(x: 15.5 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 11 * s))
            cape.addQuadCurve(to: CGPoint(x: -15.5 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 3.2 * s))
            cape.closeSubpath()
            nCtx.fill(cape, with: .color(navyMain.opacity(0.94)))
            nCtx.stroke(cape, with: .color(goldMain), lineWidth: 1.45 * s)

            // Crisp golden pleated bow tie
            var bowL = Path()
            bowL.move(to: CGPoint(x: 0, y: collarY + 4.4 * s))
            bowL.addLine(to: CGPoint(x: -6.8 * s, y: collarY + 1.4 * s))
            bowL.addLine(to: CGPoint(x: -6.8 * s, y: collarY + 7.4 * s))
            bowL.closeSubpath()
            var bowR = Path()
            bowR.move(to: CGPoint(x: 0, y: collarY + 4.4 * s))
            bowR.addLine(to: CGPoint(x: 6.8 * s, y: collarY + 1.4 * s))
            bowR.addLine(to: CGPoint(x: 6.8 * s, y: collarY + 7.4 * s))
            bowR.closeSubpath()
            nCtx.fill(bowL, with: .color(goldMain))
            nCtx.fill(bowR, with: .color(goldMain))
            nCtx.stroke(bowL, with: .color(goldDark), lineWidth: 0.8 * s)
            nCtx.stroke(bowR, with: .color(goldDark), lineWidth: 0.8 * s)
            nCtx.fill(Path(ellipseIn: CGRect(x: -2.2 * s, y: collarY + 2.4 * s, width: 4.4 * s, height: 4.0 * s)), with: .color(goldLight))

        case "fortune_tang":
            // Traditional auspicious red-gold Chinese melon cap (瓜皮帽) + Tang brocade mandarin collar & frog clasp
            var tCtx = ctx
            tCtx.translateBy(x: cx, y: topY + 3.0 * s)
            let tangRedLight = Color(red: 0.93, green: 0.24, blue: 0.22)
            let tangRed = Color(red: 0.78, green: 0.13, blue: 0.15)
            let tangDeep = Color(red: 0.56, green: 0.08, blue: 0.10)
            let goldLight = Color(red: 1.00, green: 0.88, blue: 0.42)
            let goldMain = Color(red: 0.93, green: 0.72, blue: 0.18)
            let goldDark = Color(red: 0.64, green: 0.42, blue: 0.06)

            // Segmented crimson silk melon dome
            var dome = Path()
            dome.move(to: CGPoint(x: -16.2 * s, y: 1.5 * s))
            dome.addQuadCurve(to: CGPoint(x: 16.2 * s, y: 1.5 * s), control: CGPoint(x: 0, y: -22.0 * s))
            dome.closeSubpath()
            tCtx.fill(dome, with: .linearGradient(Gradient(colors: [tangRedLight, tangRed, tangDeep]), startPoint: CGPoint(x: -14 * s, y: -14 * s), endPoint: CGPoint(x: 14 * s, y: 3 * s)))
            tCtx.stroke(dome, with: .color(tangDeep), lineWidth: 1.05 * s)

            // Subtle silk panel seams
            for seamX in [-6.5, 6.5] as [CGFloat] {
                var seam = Path()
                seam.move(to: CGPoint(x: 0, y: -11.5 * s))
                seam.addQuadCurve(to: CGPoint(x: seamX * s, y: 0.5 * s), control: CGPoint(x: seamX * 0.75 * s, y: -7.5 * s))
                tCtx.stroke(seam, with: .color(goldMain.opacity(0.42)), lineWidth: 0.9 * s)
            }

            // Gold-brocade banded rim
            let cuff = Path(roundedRect: CGRect(x: -17.4 * s, y: -1.8 * s, width: 34.8 * s, height: 6.2 * s), cornerRadius: 3.1 * s)
            tCtx.fill(cuff, with: .linearGradient(Gradient(colors: [goldLight, goldMain, goldDark]), startPoint: CGPoint(x: -16 * s, y: -1.5 * s), endPoint: CGPoint(x: 16 * s, y: 4.5 * s)))
            tCtx.stroke(cuff, with: .color(goldDark), lineWidth: 0.95 * s)
            var cuffLine = Path()
            cuffLine.move(to: CGPoint(x: -13.5 * s, y: 1.3 * s))
            cuffLine.addLine(to: CGPoint(x: 13.5 * s, y: 1.3 * s))
            tCtx.stroke(cuffLine, with: .color(tangRed.opacity(0.75)), style: StrokeStyle(lineWidth: 1.1 * s, dash: [2.8 * s, 2.8 * s]))

            // Forehead golden medallion with crimson fortune diamond
            let fx: CGFloat = isSide ? 4.5 * s : 0
            let medallion = Path(ellipseIn: CGRect(x: fx - 4.4 * s, y: -8.6 * s, width: 8.8 * s, height: 8.8 * s))
            tCtx.fill(medallion, with: .color(goldLight))
            tCtx.stroke(medallion, with: .color(goldDark), lineWidth: 0.9 * s)
            var innerD = Path()
            innerD.move(to: CGPoint(x: fx, y: -7.1 * s))
            innerD.addLine(to: CGPoint(x: fx + 2.8 * s, y: -4.2 * s))
            innerD.addLine(to: CGPoint(x: fx, y: -1.3 * s))
            innerD.addLine(to: CGPoint(x: fx - 2.8 * s, y: -4.2 * s))
            innerD.closeSubpath()
            tCtx.fill(innerD, with: .color(tangRed))

            // Top silk button knot + swaying braided side tassel
            tCtx.fill(Path(ellipseIn: CGRect(x: -3.4 * s, y: -14.5 * s, width: 6.8 * s, height: 5.8 * s)), with: .color(tangRedLight))
            tCtx.stroke(Path(ellipseIn: CGRect(x: -3.4 * s, y: -14.5 * s, width: 6.8 * s, height: 5.8 * s)), with: .color(goldLight), lineWidth: 1.0 * s)
            let sway = CGFloat(sin(timeSec * 3.1) * 1.5) * s
            let tx: CGFloat = (isSide ? -15.5 : 15.5) * s
            var braid = Path()
            braid.move(to: CGPoint(x: tx, y: 2.8 * s))
            braid.addQuadCurve(to: CGPoint(x: tx + (isSide ? -3.0 : 3.0) * s + sway, y: 14.5 * s), control: CGPoint(x: tx + sway * 0.5, y: 8.5 * s))
            tCtx.stroke(braid, with: .color(tangRed), style: StrokeStyle(lineWidth: 2.3 * s, lineCap: .round))
            tCtx.fill(Path(ellipseIn: CGRect(x: tx + (isSide ? -3.0 : 3.0) * s + sway - 2.2 * s, y: 12.6 * s, width: 4.4 * s, height: 4.4 * s)), with: .color(goldMain))

            // Mandarin brocade collar & traditional golden frog clasp (盘扣)
            let collarY = (eyeY - topY) + 18 * s
            var collar = Path()
            collar.move(to: CGPoint(x: -16.0 * s, y: collarY))
            collar.addQuadCurve(to: CGPoint(x: 16.0 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 11.5 * s))
            collar.addQuadCurve(to: CGPoint(x: -16.0 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 3.0 * s))
            collar.closeSubpath()
            tCtx.fill(collar, with: .color(tangRed.opacity(0.95)))
            tCtx.stroke(collar, with: .color(goldMain), lineWidth: 1.5 * s)
            // Traditional horizontal golden frog clasp
            var frog = Path()
            frog.move(to: CGPoint(x: -5.4 * s, y: collarY + 5.2 * s))
            frog.addLine(to: CGPoint(x: 5.4 * s, y: collarY + 5.2 * s))
            tCtx.stroke(frog, with: .color(goldLight), style: StrokeStyle(lineWidth: 1.8 * s, lineCap: .round))
            tCtx.fill(Path(ellipseIn: CGRect(x: -1.8 * s, y: collarY + 3.4 * s, width: 3.6 * s, height: 3.6 * s)), with: .color(goldLight))
            tCtx.fill(Path(ellipseIn: CGRect(x: -6.4 * s, y: collarY + 3.8 * s, width: 2.8 * s, height: 2.8 * s)), with: .color(goldMain))
            tCtx.fill(Path(ellipseIn: CGRect(x: 3.6 * s, y: collarY + 3.8 * s, width: 2.8 * s, height: 2.8 * s)), with: .color(goldMain))

        case "spring_lion":
            // Adorable plush Chinese Lion Dance hood (新春醒狮贺岁装) + auspicious cloud cape & golden bell
            var lCtx = ctx
            lCtx.translateBy(x: cx, y: topY + 3.6 * s)
            let lionRedLight = Color(red: 0.96, green: 0.25, blue: 0.22)
            let lionRed = Color(red: 0.82, green: 0.13, blue: 0.15)
            let lionDeep = Color(red: 0.58, green: 0.08, blue: 0.10)
            let goldLight = Color(red: 1.00, green: 0.91, blue: 0.48)
            let goldMain = Color(red: 0.95, green: 0.75, blue: 0.18)
            let goldDark = Color(red: 0.68, green: 0.45, blue: 0.06)
            let earWiggle = sin(timeSec * 4.4) * 0.10

            // Twin perky lion ears wiggling joyfully behind the dome
            for side in [-1.0, 1.0] as [CGFloat] {
                var eCtx = lCtx
                eCtx.translateBy(x: side * (isSide ? 9.5 : 13.5) * s, y: -11.5 * s)
                eCtx.rotate(by: .radians(Double(side) * (0.28 + earWiggle)))
                let outerEar = Path(ellipseIn: CGRect(x: -5.2 * s, y: -6.5 * s, width: 10.4 * s, height: 11.0 * s))
                eCtx.fill(outerEar, with: .color(lionRed))
                eCtx.stroke(outerEar, with: .color(goldMain), lineWidth: 1.15 * s)
                let innerEar = Path(ellipseIn: CGRect(x: -2.8 * s, y: -3.8 * s, width: 5.6 * s, height: 6.2 * s))
                eCtx.fill(innerEar, with: .color(goldLight))
            }

            // Plush crimson lion hood dome
            var hood = Path()
            hood.move(to: CGPoint(x: -17.5 * s, y: 1.6 * s))
            hood.addCurve(to: CGPoint(x: 17.5 * s, y: 1.6 * s), control1: CGPoint(x: -17.5 * s, y: -22.0 * s), control2: CGPoint(x: 17.5 * s, y: -22.0 * s))
            hood.closeSubpath()
            lCtx.fill(hood, with: .linearGradient(Gradient(colors: [lionRedLight, lionRed, lionDeep]), startPoint: CGPoint(x: -15 * s, y: -17 * s), endPoint: CGPoint(x: 15 * s, y: 4 * s)))
            lCtx.stroke(hood, with: .color(lionDeep), lineWidth: 1.1 * s)

            // Fluffy cream-white & golden fur pom-pom ruff along the brow
            let ruffPositions: [CGFloat] = [-14.0, -7.2, 0.0, 7.2, 14.0]
            for rx in ruffPositions {
                let puff = Path(ellipseIn: CGRect(x: rx * s - 4.8 * s, y: -2.4 * s, width: 9.6 * s, height: 7.4 * s))
                lCtx.fill(puff, with: .color(whiteMain))
                lCtx.stroke(puff, with: .color(goldMain.opacity(0.65)), lineWidth: 0.85 * s)
            }

            // Cute miniature lion eyes & golden brow scrolls on the hood front
            let faceOffset: CGFloat = isSide ? 3.5 * s : 0
            let eyeSep: CGFloat = isSide ? 5.2 * s : 6.6 * s
            for side in [-1.0, 1.0] as [CGFloat] {
                let ex = faceOffset + side * eyeSep
                let ey = -7.2 * s
                lCtx.fill(Path(ellipseIn: CGRect(x: ex - 3.3 * s, y: ey - 3.3 * s, width: 6.6 * s, height: 6.6 * s)), with: .color(whiteMain))
                lCtx.stroke(Path(ellipseIn: CGRect(x: ex - 3.3 * s, y: ey - 3.3 * s, width: 6.6 * s, height: 6.6 * s)), with: .color(goldMain), lineWidth: 0.9 * s)
                lCtx.fill(Path(ellipseIn: CGRect(x: ex - 1.7 * s, y: ey - 1.7 * s, width: 3.4 * s, height: 3.4 * s)), with: .color(eyeDark))
                lCtx.fill(Path(ellipseIn: CGRect(x: ex - 0.9 * s, y: ey - 1.4 * s, width: 1.2 * s, height: 1.2 * s)), with: .color(.white))
            }
            // Golden forehead mirror / auspicious emblem
            let mirror = Path(ellipseIn: CGRect(x: faceOffset - 3.0 * s, y: -15.5 * s, width: 6.0 * s, height: 6.0 * s))
            lCtx.fill(mirror, with: .radialGradient(Gradient(colors: [.white, goldLight, goldMain]), center: CGPoint(x: faceOffset - 0.8 * s, y: -13.2 * s), startRadius: 0.5, endRadius: 3.4 * s))
            lCtx.stroke(mirror, with: .color(goldDark), lineWidth: 0.85 * s)

            // Bouncy golden plush pom-pom atop the lion crown
            let pomBob = CGFloat(sin(timeSec * 4.2) * 1.1) * s
            let topPom = Path(ellipseIn: CGRect(x: -4.2 * s, y: -22.8 * s + pomBob, width: 8.4 * s, height: 8.4 * s))
            lCtx.fill(topPom, with: .radialGradient(Gradient(colors: [goldLight, goldMain]), center: CGPoint(x: -1.2 * s, y: -19.8 * s + pomBob), startRadius: 1, endRadius: 4.6 * s))
            lCtx.stroke(topPom, with: .color(goldDark), lineWidth: 0.9 * s)

            // Auspicious cloud capelet & golden jingle bell
            let collarY = (eyeY - topY) + 18 * s
            var cape = Path()
            cape.move(to: CGPoint(x: -16.5 * s, y: collarY))
            cape.addQuadCurve(to: CGPoint(x: 16.5 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 12 * s))
            cape.addQuadCurve(to: CGPoint(x: -16.5 * s, y: collarY), control: CGPoint(x: 0, y: collarY + 3.2 * s))
            cape.closeSubpath()
            lCtx.fill(cape, with: .color(lionRed.opacity(0.95)))
            lCtx.stroke(cape, with: .color(goldLight), lineWidth: 1.7 * s)
            let bell = Path(ellipseIn: CGRect(x: -3.2 * s, y: collarY + 2.4 * s, width: 6.4 * s, height: 6.4 * s))
            lCtx.fill(bell, with: .radialGradient(Gradient(colors: [goldLight, goldMain]), center: CGPoint(x: -0.8 * s, y: collarY + 4.4 * s), startRadius: 0.5, endRadius: 3.6 * s))
            lCtx.stroke(bell, with: .color(goldDark), lineWidth: 0.95 * s)

        default:
            break
        }
    }

    // MARK: Shared Authentic Primitives

    private enum EyeStyle { case open, happy, sleeping, halfSquint, blinking }

    private func drawKnitEye(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, r: CGFloat, style: EyeStyle, gaze: CGPoint = .zero) {
        switch style {
        case .happy:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y + r * 0.42), radius: r * 1.18, startAngle: .radians(.pi * 1.14), endAngle: .radians(.pi * 1.86), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.5, r * 0.46), lineCap: .round))
        case .sleeping:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y - r * 0.14), radius: r * 1.18, startAngle: .radians(.pi * 0.15), endAngle: .radians(.pi * 0.85), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.5, r * 0.44), lineCap: .round))
        case .halfSquint:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y + r * 0.18), radius: r * 1.08, startAngle: .radians(.pi * 1.08), endAngle: .radians(.pi * 1.92), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.4, r * 0.40), lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.36, y: y + r * 0.18 - r * 0.36, width: r * 0.72, height: r * 0.72)), with: .color(eyeDark))
        case .blinking:
            var line = Path()
            line.move(to: CGPoint(x: x - r, y: y))
            line.addLine(to: CGPoint(x: x + r, y: y))
            ctx.stroke(line, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.3, r * 0.42), lineCap: .round))
        case .open:
            let gx = max(-1, min(1, gaze.x)) * r * 0.28
            let gy = max(-1, min(1, gaze.y)) * r * 0.26
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 1.08, y: y - r * 1.08, width: r * 2.16, height: r * 2.16)), with: .color(eyeRim))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.88 + gx * 0.5, y: y - r * 0.88 + gy * 0.5, width: r * 1.76, height: r * 1.76)), with: .color(eyeDark))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.65 + gx, y: y - r * 0.67 + gy, width: r * 0.70, height: r * 0.70)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: x + r * 0.14 + gx * 0.7, y: y + r * 0.12 + gy * 0.7, width: r * 0.32, height: r * 0.32)), with: .color(.white.opacity(0.55)))
        }
    }

    private func drawFlaredKnitLeg(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, angle: Double, isBack: Bool) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(angle))

        let topW = w * 0.42
        let midW = w * 0.56
        let botW = w * 0.66
        let strokeW = max(1.1, w * 0.072)

        var legPath = Path()
        legPath.move(to: CGPoint(x: -topW, y: h * 0.02))
        legPath.addQuadCurve(to: CGPoint(x: topW, y: h * 0.02), control: CGPoint(x: 0, y: -h * 0.08))
        legPath.addQuadCurve(to: CGPoint(x: botW, y: h * 0.72), control: CGPoint(x: midW * 1.02, y: h * 0.48))
        legPath.addQuadCurve(to: CGPoint(x: 0, y: h * 1.03), control: CGPoint(x: botW * 1.04, y: h * 1.02))
        legPath.addQuadCurve(to: CGPoint(x: -botW, y: h * 0.72), control: CGPoint(x: -botW * 1.04, y: h * 1.02))
        legPath.addQuadCurve(to: CGPoint(x: -topW, y: h * 0.02), control: CGPoint(x: -midW * 1.02, y: h * 0.48))
        legPath.closeSubpath()

        ctx.fill(legPath, with: .linearGradient(Gradient(colors: [isBack ? greyDark : greyLight, isBack ? greyDark : greyMain, greyDark]), startPoint: CGPoint(x: -botW, y: 0), endPoint: CGPoint(x: botW, y: h)))
        ctx.drawLayer { layer in
            layer.clip(to: legPath)
            drawKnitStitches(in: &layer, rect: CGRect(x: -botW, y: 0, width: botW * 2, height: h * 0.65), step: max(2.8, w * 0.24), color: knitMark)

            var boot = Path()
            boot.move(to: CGPoint(x: -botW * 1.25, y: h * 0.56))
            boot.addQuadCurve(to: CGPoint(x: botW * 1.25, y: h * 0.56), control: CGPoint(x: 0, y: h * 0.64))
            boot.addLine(to: CGPoint(x: botW * 1.25, y: h * 1.15))
            boot.addLine(to: CGPoint(x: -botW * 1.25, y: h * 1.15))
            boot.closeSubpath()
            layer.fill(boot, with: .linearGradient(Gradient(colors: [isBack ? whiteShade : whiteMain, whiteShade]), startPoint: CGPoint(x: -botW, y: h * 0.56), endPoint: CGPoint(x: botW, y: h * 1.05)))
            drawKnitStitches(in: &layer, rect: CGRect(x: -botW, y: h * 0.56, width: botW * 2, height: h * 0.5), step: max(2.8, w * 0.24), color: whiteKnit)

            var seam = Path()
            seam.move(to: CGPoint(x: -botW * 1.05, y: h * 0.56))
            seam.addQuadCurve(to: CGPoint(x: botW * 1.05, y: h * 0.56), control: CGPoint(x: 0, y: h * 0.64))
            layer.stroke(seam, with: .color(Color(red: 0.51, green: 0.48, blue: 0.45).opacity(0.38)), lineWidth: max(0.85, w * 0.055))
        }
        ctx.stroke(legPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))
    }

    private func drawFoldedEar(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, s: CGFloat, rot: Double, dir: CGFloat, strokeW: CGFloat) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(rot))
        if dir < 0 { ctx.scaleBy(x: -1, y: 1) }

        var innerPath = Path()
        innerPath.move(to: .zero)
        innerPath.addCurve(to: CGPoint(x: s * 0.16, y: s * 0.78), control1: CGPoint(x: s * 0.24, y: s * 0.14), control2: CGPoint(x: s * 0.34, y: s * 0.56))
        innerPath.addCurve(to: CGPoint(x: -s * 0.12, y: s * 0.34), control1: CGPoint(x: -s * 0.02, y: s * 0.88), control2: CGPoint(x: -s * 0.16, y: s * 0.66))
        innerPath.addQuadCurve(to: CGPoint(x: -s * 0.02, y: 0), control: CGPoint(x: -s * 0.09, y: s * 0.12))
        innerPath.closeSubpath()

        ctx.fill(innerPath, with: .linearGradient(Gradient(colors: [blueSoft, blueShade]), startPoint: CGPoint(x: -s * 0.12, y: 0), endPoint: CGPoint(x: s * 0.32, y: s * 0.80)))
        ctx.drawLayer { layer in
            layer.clip(to: innerPath)
            drawKnitStitches(in: &layer, rect: CGRect(x: -s * 0.20, y: 0, width: s * 0.56, height: s * 0.86), step: max(2.5, s * 0.145), color: blueKnit)
        }
        ctx.stroke(innerPath, with: .color(greyStroke), lineWidth: strokeW * 0.90)

        var foldPath = Path()
        foldPath.move(to: CGPoint(x: -s * 0.02, y: -s * 0.03))
        foldPath.addCurve(to: CGPoint(x: s * 0.22, y: s * 0.72), control1: CGPoint(x: s * 0.14, y: s * 0.04), control2: CGPoint(x: s * 0.32, y: s * 0.36))
        foldPath.addCurve(to: CGPoint(x: s * 0.10, y: -s * 0.05), control1: CGPoint(x: s * 0.36, y: s * 0.52), control2: CGPoint(x: s * 0.34, y: s * 0.14))
        foldPath.closeSubpath()
        ctx.fill(foldPath, with: .color(greyMain))
        ctx.stroke(foldPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)
    }

    private func drawTwoTailScarf(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, s: CGFloat, sway: Double, longLen: CGFloat, shortLen: CGFloat, strokeW: CGFloat, longAngle: Double = 0) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        var longCtx = ctx
        longCtx.translateBy(x: s * 0.22, y: s * 0.08)
        longCtx.rotate(by: .radians(longAngle + sway * 0.55))
        var longPath = Path()
        longPath.move(to: CGPoint(x: -s * 0.13, y: 0))
        longPath.addQuadCurve(to: CGPoint(x: -s * 0.16, y: longLen), control: CGPoint(x: -s * 0.08, y: longLen * 0.5))
        longPath.addLine(to: CGPoint(x: s * 0.12, y: longLen * 0.98))
        longPath.addQuadCurve(to: CGPoint(x: s * 0.11, y: 0), control: CGPoint(x: s * 0.14, y: longLen * 0.48))
        longPath.closeSubpath()
        longCtx.fill(longPath, with: .linearGradient(Gradient(colors: [scarf.main, scarf.dark, scarf.main]), startPoint: CGPoint(x: -s * 0.14, y: 0), endPoint: CGPoint(x: s * 0.14, y: longLen)))
        longCtx.stroke(longPath, with: .color(greyStroke), lineWidth: strokeW * 0.84)
        drawKnitTassels(in: &longCtx, x: -s * 0.02, y: longLen * 0.99, width: s * 0.28, len: s * 0.26, sway: sway * 0.4)

        var shortCtx = ctx
        shortCtx.translateBy(x: s * 0.28, y: s * 0.04)
        shortCtx.rotate(by: .radians(-0.56 + longAngle * 0.4 + sway * 1.05))
        var shortPath = Path()
        shortPath.move(to: CGPoint(x: -s * 0.09, y: -s * 0.03))
        shortPath.addQuadCurve(to: CGPoint(x: s * 0.12, y: shortLen), control: CGPoint(x: s * 0.04, y: shortLen * 0.45))
        shortPath.addLine(to: CGPoint(x: -s * 0.12, y: shortLen * 0.96))
        shortPath.addQuadCurve(to: CGPoint(x: -s * 0.14, y: s * 0.03), control: CGPoint(x: -s * 0.12, y: shortLen * 0.46))
        shortPath.closeSubpath()
        shortCtx.fill(shortPath, with: .color(scarf.main))
        shortCtx.stroke(shortPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)
        drawKnitTassels(in: &shortCtx, x: 0, y: shortLen * 0.98, width: s * 0.24, len: s * 0.22, sway: sway * 0.7)

        var wrapPath = Path()
        wrapPath.move(to: CGPoint(x: -s * 0.44, y: -s * 0.18))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.42, y: -s * 0.14), control: CGPoint(x: 0, y: -s * 0.06))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.40, y: s * 0.18), control: CGPoint(x: s * 0.50, y: s * 0.02))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: s * 0.14), control: CGPoint(x: 0, y: s * 0.28))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: -s * 0.18), control: CGPoint(x: -s * 0.52, y: -s * 0.02))
        wrapPath.closeSubpath()
        ctx.fill(wrapPath, with: .linearGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), startPoint: CGPoint(x: -s * 0.44, y: -s * 0.18), endPoint: CGPoint(x: s * 0.44, y: s * 0.24)))
        ctx.stroke(wrapPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        let knotPath = Path(ellipseIn: CGRect(x: s * 0.11, y: -s * 0.07, width: s * 0.30, height: s * 0.26))
        ctx.fill(knotPath, with: .color(scarf.main))
        ctx.stroke(knotPath, with: .color(greyStroke), lineWidth: strokeW * 0.84)

        if scarf.sparkle {
            let spA = 0.55 + 0.45 * sin(timeSec * 3.4)
            let sparkleCol: Color = scarf.id == "crimson_gold"
                ? Color(red: 1.0, green: 0.89, blue: 0.42)
                : (scarf.id == "starry_midnight" ? Color(red: 0.92, green: 0.97, blue: 1.0) : Color(red: 1, green: 0.98, blue: 0.88))
            ctx.fill(Path(ellipseIn: CGRect(x: -s * 0.19, y: -s * 0.03, width: s * 0.10, height: s * 0.10)), with: .color(sparkleCol.opacity(spA)))
            ctx.fill(Path(ellipseIn: CGRect(x: s * 0.10, y: s * 0.04, width: s * 0.08, height: s * 0.08)), with: .color(sparkleCol.opacity(spA)))
            if scarf.id == "crimson_gold" {
                // Festive golden brocade stripe along the wrap
                var trim = Path()
                trim.move(to: CGPoint(x: -s * 0.34, y: s * 0.01))
                trim.addQuadCurve(to: CGPoint(x: s * 0.32, y: s * 0.02), control: CGPoint(x: 0, y: s * 0.10))
                ctx.stroke(trim, with: .color(sparkleCol.opacity(0.72)), style: StrokeStyle(lineWidth: max(1.0, s * 0.055), lineCap: .round, dash: [s * 0.10, s * 0.09]))
            } else if scarf.id == "starry_midnight" {
                // Tiny twinkling star accent on midnight-blue scarf
                ctx.fill(Path(ellipseIn: CGRect(x: -s * 0.04, y: s * 0.06, width: s * 0.075, height: s * 0.075)), with: .color(Color(red: 1.0, green: 0.90, blue: 0.46).opacity(spA)))
            }
        }
    }

    private func drawKnitTassels(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat, len: CGFloat, sway: Double) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(sway))
        let strands = 6
        for i in 0..<strands {
            let t = CGFloat(i) / CGFloat(strands - 1) - 0.5
            var strand = Path()
            strand.move(to: CGPoint(x: t * width * 0.88, y: 0))
            strand.addQuadCurve(
                to: CGPoint(x: t * width * 1.24 + CGFloat(sway * 9) + (i % 2 == 0 ? 0.5 : -0.5), y: len * (0.90 + CGFloat(i % 3) * 0.06)),
                control: CGPoint(x: t * width * 1.06 + CGFloat(sway * 5), y: len * 0.52)
            )
            ctx.stroke(strand, with: .color(i % 2 == 0 ? tasselLight : tasselDark), style: StrokeStyle(lineWidth: max(1.0, width * 0.145), lineCap: .round))
        }
    }

    private func drawKnitStitches(in ctx: inout GraphicsContext, rect: CGRect, step: CGFloat, color: Color) {
        guard step >= 2.2 else { return }
        var stitches = Path()
        var row = 0
        var y = rect.minY + step * 0.45
        while y < rect.maxY {
            let offset = (row % 2 == 0) ? 0 : step * 0.5
            row += 1
            var x = rect.minX + offset
            while x < rect.maxX {
                stitches.move(to: CGPoint(x: x - step * 0.24, y: y - step * 0.14))
                stitches.addLine(to: CGPoint(x: x, y: y + step * 0.18))
                stitches.addLine(to: CGPoint(x: x + step * 0.24, y: y - step * 0.14))
                x += step * 1.05
            }
            y += step * 0.86
        }
        ctx.stroke(stitches, with: .color(color), style: StrokeStyle(lineWidth: max(0.72, step * 0.145), lineCap: .round, lineJoin: .round))
    }

    private func drawWaterBowl(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat) {
        var bowl = ctx
        bowl.translateBy(x: x, y: y)
        let shadow = Path(ellipseIn: CGRect(x: -20, y: -2, width: 40, height: 9))
        bowl.fill(shadow, with: .color(blueKnit.opacity(0.68)))
        let body = Path { p in
            p.move(to: CGPoint(x: -18, y: -11))
            p.addQuadCurve(to: CGPoint(x: -13, y: 1), control: CGPoint(x: -18, y: -2))
            p.addQuadCurve(to: CGPoint(x: 13, y: 1), control: CGPoint(x: 0, y: 5))
            p.addQuadCurve(to: CGPoint(x: 18, y: -11), control: CGPoint(x: 18, y: -2))
        }
        bowl.fill(body, with: .linearGradient(Gradient(colors: [blueSoft, .white, whiteMain, blueShade]),
                                              startPoint: CGPoint(x: -18, y: -8), endPoint: CGPoint(x: 19, y: -1)))
        bowl.stroke(body, with: .color(scarf.dark.opacity(0.68)), lineWidth: 1.2)
        let rim = Path(ellipseIn: CGRect(x: -18.5, y: -16, width: 37, height: 10))
        bowl.fill(rim, with: .color(whiteMain))
        bowl.stroke(rim, with: .color(blueShade), lineWidth: 1.3)
        let water = Path(ellipseIn: CGRect(x: -15.5, y: -14.9, width: 31, height: 7.5))
        let blue = Color(red: 0.28, green: 0.66, blue: 0.87)
        bowl.fill(water, with: .linearGradient(Gradient(colors: [blue, Color(red: 0.65, green: 0.89, blue: 0.97)]),
                                               startPoint: CGPoint(x: 0, y: -15), endPoint: CGPoint(x: 0, y: -7.5)))
        if actionElapsed >= 0.5 && actionElapsed < 2.94 {
            let ripple = ((actionElapsed - 0.5) * 10 / (2 * .pi)).truncatingRemainder(dividingBy: 1)
            let width = CGFloat(6 + ripple * 22)
            let ring = Path(ellipseIn: CGRect(x: -width * 0.5, y: -11 - width * 0.1, width: width, height: width * 0.2))
            bowl.stroke(ring, with: .color(.white.opacity(0.94 * (1 - ripple))), lineWidth: 1)
        }
    }

    private func drawGroomBrush(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, angle: Double) {
        var bCtx = ctx
        bCtx.translateBy(x: x, y: y)
        bCtx.rotate(by: .radians(angle))
        for x in stride(from: -16, through: 4, by: 4) {
            let tuft = Path(roundedRect: CGRect(x: x, y: 1, width: 3, height: 9), cornerRadius: 1.5)
            bCtx.fill(tuft, with: .color(whiteMain))
            bCtx.stroke(tuft, with: .color(brown.opacity(0.55)), lineWidth: 0.75)
        }
        let handle = Path(roundedRect: CGRect(x: -20, y: -5, width: 35, height: 9), cornerRadius: 4.5)
        bCtx.fill(handle, with: .linearGradient(
            Gradient(colors: [Color(red: 0.98, green: 0.84, blue: 0.62), Color(red: 0.78, green: 0.51, blue: 0.31)]),
            startPoint: CGPoint(x: 0, y: -5), endPoint: CGPoint(x: 0, y: 4)
        ))
        bCtx.stroke(handle, with: .color(brown), lineWidth: 1.25)
        bCtx.fill(Path(ellipseIn: CGRect(x: 8, y: -2.5, width: 4, height: 4)), with: .color(brown))
    }
}
