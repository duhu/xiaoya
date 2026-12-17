import SwiftUI
import XiaoyaUI

private func earned(_ level: Int, in stars: [String: Int]) -> Bool {
    (stars[Lesson.all[level].id] ?? 0) > 0
}

/// 透明岛屿。施工中的建筑由关卡场景绘制，这里只展示已经完成的部分。
struct IslandSettlement: View {
    let stars: [String: Int]
    var excludingLevel: Int? = nil

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height, proxy.size.width / 1.8)
            let width = height * 1.8
            let buildings = (5...7).filter { $0 != excludingLevel && earned($0, in: stars) }
            ZStack {
                AdventureSprite.sand.image.resizable()
                    .frame(width: width, height: height * 0.47)
                    .shadow(color: .deepSea.opacity(0.27), radius: height * 0.04, y: height * 0.035)
                    .position(x: width / 2, y: height * 0.765)

                ForEach(buildings.indices, id: \.self) { position in
                    let level = buildings[position]
                    let spacing = buildings.count == 2 ? 0.32 : 0.25
                    let offset = CGFloat(position) - CGFloat(buildings.count - 1) * 0.5
                    let size = height * (level == 7 ? 0.72 : 0.64)
                    let ground = height * (level == 6 ? 0.84 : 0.75)
                    AdventureSprite.reward(for: level).image.resizable().scaledToFit()
                        .frame(width: size, height: size)
                        .shadow(color: .brown.opacity(0.23), radius: height * 0.018, y: height * 0.012)
                        .position(x: width * (0.5 + spacing * offset), y: ground - size / 2)
                        .zIndex(level == 6 ? 1 : 0)
                }
            }
            .frame(width: width, height: height)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityHidden(true)
    }
}

/// 用已经获得的星星还原海岛，重玩和复习都不会让伙伴消失。
struct GrowingIsland: View {
    let stars: [String: Int]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    private var nextVisit: String {
        guard let level = Lesson.all.indices.first(where: { !earned($0, in: stars) }) else {
            return "小岛建好啦！大饼和海里的朋友们都在这里。"
        }
        if level == 0 { return "去第 1 关找金钥匙，带回这座小岛吧！" }
        let reward = IslandJourney.reward(for: level)
        switch level {
        case 1: return "去第 2 关打开宝箱，把宝藏带回码头。"
        case 2...4: return "去第 \(level + 1) 关救出\(reward)，让它来岛边玩吧！"
        case 5: return "去第 6 关种一棵椰树，给大饼遮遮太阳。"
        case 6: return "去第 7 关搭一座小屋，给大饼安个家。"
        default: return "去第 8 关点亮灯塔，为小船引路。"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let buildings = (5...7).count { earned($0, in: stars) }
            let petX: CGFloat = switch buildings {
            case 0, 2: 0.50
            default: 0.61
            }
            ZStack {
                IslandArt.lagoon.resizable().frame(width: w, height: h)
                IslandSettlement(stars: stars)
                    .frame(width: w * 0.56, height: w * 0.56 / 1.8)
                    .position(x: w * 0.5, y: h * 0.37)
                IslandArt.dabing.resizable().scaledToFit()
                    .frame(height: h * (buildings > 0 ? 0.19 : 0.36))
                    .shadow(color: .brown.opacity(0.3), radius: 3, y: 3)
                    .position(x: w * petX, y: h * (buildings > 0 ? 0.51 : 0.40))
                AdventureSprite.dock.view(h * 0.29)
                    .position(x: w * 0.216, y: h * 0.584)
                if earned(1, in: stars) {
                    AdventureSprite.treasure.view(h * 0.205)
                        .position(x: w * 0.216, y: h * 0.494)
                }
                if earned(0, in: stars) {
                    AdventureSprite.key.view(h * 0.15)
                        .rotationEffect(.degrees(-14))
                        .position(x: w * (earned(1, in: stars) ? 0.151 : 0.216), y: h * 0.454)
                }
                TimelineView(.animation(minimumInterval: 1 / 24, paused: !active || reduceMotion)) { frame in
                    let time = reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate
                    ZStack {
                        floating(.boat, size: h * 0.265, phase: time * 1.7)
                            .position(x: w * 0.86, y: h * 0.41)
                        if earned(2, in: stars) {
                            floating(.fish, size: h * 0.178, phase: time * 2.4)
                                .position(x: w * (0.227 + 0.085 * sin(time * 0.66)), y: h * 0.779)
                        }
                        if earned(3, in: stars) {
                            floating(.turtle, size: h * 0.205, phase: time * 1.8)
                                .position(x: w * (0.50 + 0.065 * sin(time * 0.52)), y: h * 0.761)
                        }
                        if earned(4, in: stars) {
                            floating(.dolphin, size: h * 0.252, phase: time * 2.1)
                                .scaleEffect(x: -1, y: 1)
                                .position(x: w * (0.77 + 0.075 * sin(time * 0.54)), y: h * 0.725)
                        }
                    }
                }
                Label(nextVisit, systemImage: "pawprint.fill")
                    .font(XiaoyaType.rounded(16, weight: .bold))
                    .foregroundStyle(Color.deepSea)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(.white.opacity(0.95), in: Capsule())
                    .position(x: w / 2, y: h * 0.926)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("我的小岛")
        .accessibilityValue(Lesson.all.indices.filter { earned($0, in: stars) }
            .map { IslandJourney.reward(for: $0) }.joined(separator: "、") + "。" + nextVisit)
    }

    private func floating(_ sprite: AdventureSprite, size: CGFloat, phase: Double) -> some View {
        let wave = sin(phase)
        let leap = sprite == .dolphin ? pow(max(0, wave), 2) : 0
        return ZStack {
            Ellipse().fill(Color.deepSea.opacity(0.29))
                .frame(width: size * 0.87, height: size * 0.12).blur(radius: 3)
                .offset(y: size * 0.40)
            Ellipse().stroke(.white.opacity(0.8), lineWidth: 1.4)
                .frame(width: size * (1.15 + wave * 0.08), height: size * 0.16)
                .offset(y: size * 0.40)
            sprite.view(size)
                .rotationEffect(.degrees((sprite == .boat ? 3 : 6) * wave))
                .offset(y: size * (wave * 0.048 - leap * 0.27))
        }
    }
}
