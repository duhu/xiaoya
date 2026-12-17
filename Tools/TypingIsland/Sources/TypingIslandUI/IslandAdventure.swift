import SwiftUI
import XiaoyaUI

/// 上半屏的海面。题目和路线都用 PracticeRound.hits，敲错键不会倒退或重复领奖。
struct IslandAdventure: View {
    let session: IslandSession
    let journey: IslandJourney
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = min(proxy.size.height, w * 0.205)
            let petSize = min(w * 0.175, h * 0.89)
            let paused = !active || reduceMotion || session.panel == .cutters || session.panel == .pause || session.panel == .map || session.panel == .wordMap
            let reviewing = journey.isReview
            let hasSettlement = !reviewing && journey.mode == .build && (5...7).contains {
                $0 != session.level && (session.stars[Lesson.all[$0].id] ?? 0) > 0
            }
            HStack(spacing: w * 0.025) {
                PetCloud(session: session)
                    .frame(width: petSize, height: petSize)
                    .onGeometryChange(for: CGRect.self) { geometry in
                        geometry.frame(in: .named("typingIslandStage"))
                    } action: { session.petFrame = $0 }
                TimelineView(.animation(minimumInterval: 1 / 24, paused: paused)) { frame in
                    let time = reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate
                    let age = reduceMotion ? 10 : max(0, frame.date.timeIntervalSince(session.lastInput))
                    let sea = SeaField(
                        width: w * 0.975 - petSize, height: h, time: time,
                        journey: journey, level: session.level, hasSettlement: hasSettlement
                    )
                    ZStack {
                        Ripples(time: time)
                        if reviewing {
                            // 复练共用海面与航线，只经过救生圈回港，不重演正式关卡的领奖。
                            sailToDock(sea)
                        } else {
                            switch journey.mode {
                            case .treasure: sailToDock(sea)
                            case .rescue: rescue(sea, age: age)
                            case .build: build(sea)
                            }
                        }
                        if !reviewing && journey.justCollected && age < 1.2 {
                            let p = journey.mode == .rescue ? sea.bubble(journey.collected - 1) : sea.point(journey.fraction)
                            SeaBurst(age: age, radius: h * 0.46).position(p)
                        }
                    }
                    .frame(width: sea.width, height: h)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(journey.objective)，已完成 \(journey.collected) / \(journey.milestones.count)")
                }
            }
            .position(x: w / 2, y: proxy.size.height / 2)
        }
    }

    private var motion: Animation {
        reduceMotion ? XiaoyaMotion.reduced : .spring(response: 0.46, dampingFraction: 0.78)
    }

    private func sailToDock(_ sea: SeaField) -> some View {
        let h = sea.height
        let goal = sea.destination
        let open = journey.opensChest
        return ZStack {
            route(sea)
            ForEach(journey.milestones.indices.dropLast(), id: \.self) { i in
                let p = sea.point(journey.milestones[i])
                marker(sea, point: p, index: i, sprite: session.spelling != nil ? .crate : (journey.isReview ? .buoy : .star))
            }
            AdventureSprite.dock.view(h * 0.65).position(x: goal.x, y: goal.y + h * 0.01)
            if !journey.isReview {
                (open ? AdventureSprite.treasure : .chest).view(h * 0.52)
                    .scaleEffect(open ? 1.17 : 1)
                    .animation(motion, value: open)
                    .position(x: goal.x, y: goal.y - h * 0.12)
            }
            if session.spelling == nil && !journey.isReview && session.level == 0 {
                AdventureSprite.key.view(h * 0.36)
                    .rotationEffect(.degrees(12 * sin(sea.time * 2)))
                    .position(x: goal.x - h * 0.27, y: goal.y - h * 0.31)
            }
            ship(sea)
        }
    }

    private func route(_ sea: SeaField) -> some View {
        let path = Path { line in
            line.move(to: sea.point(0))
            for n in 1...64 { line.addLine(to: sea.point(Double(n) / 64)) }
        }
        return ZStack {
            path.stroke(.white.opacity(0.91), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [5, 11]))
                .shadow(color: .deepSea.opacity(0.38), radius: 2, y: 1)
            path.trim(from: 0, to: journey.fraction)
                .stroke(Color.island(0xFFF087), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .animation(motion, value: journey.fraction)
        }
    }

    private func marker(_ sea: SeaField, point p: CGPoint, index: Int, sprite: AdventureSprite) -> some View {
        let collected = index < journey.collected
        let h = sea.height
        return ZStack {
            sea.wake(width: h * 0.42)
            if sprite == .star {
                AdventureSprite.buoy.view(h * 0.32).rotation3DEffect(.degrees(59), axis: (1, 0, 0))
            }
            if !collected {
                sprite.view(h * 0.34)
                    .shadow(color: .yellow.opacity(0.54), radius: sprite == .star ? 7 : 0)
                    .offset(y: -h * 0.21 + sin(sea.time * 2.7 + Double(index)) * 4)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: h * 0.18, weight: .bold))
                    .foregroundStyle(.white, Color.lagoon)
            }
        }
        .animation(motion, value: collected)
        .position(p)
    }

    private func ship(_ sea: SeaField) -> some View {
        let p = sea.point(journey.fraction)
        let h = sea.height
        let drift = sin(sea.time * 2.9)
        return ZStack {
            sea.wake(width: h * 0.75)
            AdventureSprite.boat.view(h * 0.65)
                .rotationEffect(.degrees(3.8 * drift), anchor: .bottom)
                .offset(y: -h * 0.275 + drift * 3)
        }
        .position(x: p.x - h * 0.04, y: p.y)
        .animation(motion, value: journey.fraction)
    }

    private func rescue(_ sea: SeaField, age: Double) -> some View {
        let side = min(sea.height * 0.66, sea.width * 0.80 / CGFloat(max(1, journey.milestones.count)))
        return ZStack {
            ForEach(journey.milestones.indices, id: \.self) { i in
                let p = sea.bubble(i)
                let freed = i < journey.collected
                let progress = sea.progress(at: i)
                let bob = sin(sea.time * 2.5 + Double(i) * 2)
                let justFreed = freed && journey.justCollected && i == journey.collected - 1
                let leap = justFreed ? sin(min(1, age / 0.75) * .pi) : 0
                ZStack {
                    sea.wake(width: side * 1.1).offset(y: side * 0.44)
                    if !freed {
                        Bubble(progress: progress, active: journey.collected == i)
                            .frame(width: side, height: side)
                            .transition(.scale(scale: 1.16).combined(with: .opacity))
                    }
                    sea.reward.view(side * (freed ? 0.82 : 0.69))
                        .rotationEffect(.degrees(bob * (freed ? 8 : 3)))
                        .offset(x: freed ? 6 * bob : 0, y: freed ? side * (0.06 - 0.38 * leap) : 2)
                    if freed {
                        AdventureSprite.star.view(side * 0.32)
                            .offset(x: side * 0.32, y: -side * 0.32)
                    }
                }
                .animation(motion, value: progress)
                .position(x: p.x, y: p.y + bob * 4)
            }
        }
    }

    private func build(_ sea: SeaField) -> some View {
        let h = sea.height
        let goal = sea.destination
        let progress = journey.fraction
        return ZStack {
            route(sea)
            ForEach(journey.milestones.indices.dropLast(), id: \.self) { i in
                marker(sea, point: sea.point(journey.milestones[i]), index: i, sprite: .crate)
            }
            if sea.hasSettlement {
                IslandSettlement(stars: session.stars, excludingLevel: session.level)
                    .frame(width: h * 1.08, height: h * 0.60)
                    .position(x: goal.x - h * 0.78, y: h * 0.40)
            }
            ZStack(alignment: .bottom) {
                AdventureSprite.sand.view(h * 0.89).offset(y: h * 0.31)
                sea.reward.view(h * 0.83)
                    .opacity(0.35)
                    .saturation(0.5)
                sea.reward.view(h * 0.83)
                    .mask(alignment: .bottom) {
                        Rectangle().frame(height: h * 0.83 * progress)
                    }
                    .animation(motion, value: progress)
                if progress > 0 && progress < 1 {
                    Image(systemName: "sparkles")
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundStyle(.white)
                        .shadow(color: .orange, radius: 3)
                        .offset(x: sin(sea.time * 2) * h * 0.15, y: -progress * h * 0.75)
                }
            }
            .position(x: goal.x, y: h * 0.43)
            ship(sea)
        }
    }
}

private struct SeaField {
    let width: CGFloat
    let height: CGFloat
    let time: Double
    let journey: IslandJourney
    let level: Int
    let hasSettlement: Bool
    var reward: AdventureSprite { .reward(for: level) }
    var destination: CGPoint { CGPoint(x: width * 0.91, y: height * 0.70) }

    func point(_ fraction: Double) -> CGPoint {
        CGPoint(x: width * 0.09 + fraction * (width * 0.82 - height * (hasSettlement ? 1.45 : 0.68)),
                y: height * (0.701 + 0.098 * sin(fraction * .pi * 2)))
    }

    func bubble(_ index: Int) -> CGPoint {
        let fraction = (CGFloat(index) + 0.5) / CGFloat(max(1, journey.milestones.count))
        return CGPoint(x: width * fraction, y: height * (index.isMultiple(of: 2) ? 0.57 : 0.43))
    }

    func progress(at index: Int) -> Double {
        let start = index == 0 ? 0 : journey.milestones[index - 1]
        return min(1, max(0, (journey.fraction - start) / (journey.milestones[index] - start)))
    }

    func wake(width: CGFloat) -> some View {
        ZStack {
            Ellipse().fill(Color.deepSea.opacity(0.27))
                .frame(width: width, height: width * 0.14).blur(radius: 2)
            ForEach(0..<2) { i in
                let size = width * (1.04 + 0.07 * sin(time * 3) + CGFloat(i) * 0.14)
                Ellipse().stroke(.white.opacity(0.74 - Double(i) * 0.4), lineWidth: 2)
                    .frame(width: size, height: size * 0.18)
            }
        }
    }
}

private struct Bubble: View {
    let progress: Double
    let active: Bool

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [.white.opacity(0.74), .white.opacity(0.08), .cyan.opacity(0.45)],
                                 startPoint: .topLeading, endPoint: .bottom))
            .overlay(Circle().strokeBorder(.white.opacity(0.87), lineWidth: 2.5))
            .overlay {
                Circle().trim(from: 0, to: progress)
                    .stroke(.yellow, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .overlay {
                Circle().trim(from: 0.60, to: 0.71).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .padding(10)
            }
            .shadow(color: active ? .yellow : .deepSea.opacity(0.4), radius: active ? 12 : 4)
    }
}

private struct SeaBurst: View {
    let age: Double
    let radius: CGFloat

    var body: some View {
        let t = min(1, age / 1.15)
        ZStack {
            ForEach(0..<9, id: \.self) { i in
                let angle = Double(i) * 2 * .pi / 9
                let distance = radius * (1 - pow(1 - t, 3))
                Image(systemName: i.isMultiple(of: 2) ? "star.fill" : "sparkle")
                    .font(.system(size: i.isMultiple(of: 2) ? 20 : 15, weight: .bold))
                    .foregroundStyle(i.isMultiple(of: 2) ? .yellow : .white)
                    .rotationEffect(.degrees(80 * t))
                    .shadow(color: .orange, radius: 1.5)
                    .offset(x: distance * cos(angle), y: distance * sin(angle) - radius * 1.4 * t * (1 - t))
            }
        }
        .opacity(1 - t * t)
    }
}

private struct Ripples: View {
    let time: Double
    var body: some View {
        Canvas { context, size in
            for i in 0..<22 {
                let x = CGFloat(i * 37 % 103) / 103 * size.width
                let y = CGFloat(i * 13 % 23) / 40 * size.height + size.height * 0.37
                let gleam = (sin(time * 2 + Double(i) * 4.32) + 1) / 2
                let rect = CGRect(x: x + gleam * 12, y: y, width: gleam * 23 + 4, height: 2.3)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(gleam * 0.83)))
            }
        }
    }
}
