import SwiftUI
import XiaoyaUI

/// 与 Model/bakery.py 中的正交相机和图集格序对应。
enum BakeryArt: Int, CaseIterable {
    case flour, sugar, butter, bowl, spoon, oven, round, star, kitten

    static func cookie(_ shape: BakeryOrder.Biscuit) -> Self {
        shape == .star ? .star : .round
    }

    private static let sprites = allCases.map { item in
        IslandArt.sprite("Bakery", CGRect(x: item.rawValue % 3 * 512, y: item.rawValue / 3 * 512,
                                         width: 512, height: 512))
    }

    func view(_ size: CGFloat) -> some View {
        Self.sprites[rawValue].resizable().scaledToFit().frame(width: size, height: size)
            .shadow(color: Color.island(0x622C10).opacity(0.19), radius: 2, y: 3)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    static func friend(_ friend: BakeryOrder.Friend, size: CGFloat) -> some View {
        if friend == .kitten { kitten.view(size) }
        else { AdventureSprite.turtle.view(size) }
    }
}

struct BakeryPhoto: View {
    let order: BakeryOrder

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: -2) {
                IslandArt.dabing.resizable().scaledToFit().frame(width: 75, height: 74)
                BakeryArt.friend(order.friend, size: 76)
            }
            .overlay(alignment: .bottom) { BakeryArt.cookie(order.shape).view(45) }
            .frame(width: 169, height: 84)
            .background { IslandArt.lagoon.resizable() }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            Text("大饼和\(order.friend.title)的饼干派对").font(XiaoyaType.rounded(15, weight: .bold))
        }
        .padding(8)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: Color.deepSea.opacity(0.20), radius: 5, y: 4)
        .accessibilityElement(children: .combine)
    }
}

struct BakeryChoice: View {
    let session: IslandSession
    let gifting: Bool

    var body: some View {
        HStack {
            Button { session.panel = .wordMap } label: {
                Label("单词岛", systemImage: "chevron.left").padding(.horizontal, 14)
            }
            .buttonStyle(PearlButton())
            Spacer()
            Text("大饼的海岛面包房").font(XiaoyaType.rounded(20, weight: .bold))
        }
        HStack(spacing: 6) {
            if gifting { BakeryArt.cookie(session.biscuit).view(58) }
            Text(gifting ? "饼干出炉！送给谁呢？" : "今天想烤哪种饼干？")
                .font(XiaoyaType.rounded(29, weight: .heavy))
        }
        if !gifting {
            Text("跟打加食材，补字母搅拌，最后自己拼出三个词。")
                .font(XiaoyaType.rounded(17, weight: .semibold))
        }
        HStack(spacing: 16) {
            choice(first: true)
            choice(first: false)
        }
        Text("按数字键 1 或 2，也可以直接点图片")
            .font(XiaoyaType.rounded(16, weight: .bold)).foregroundStyle(Color.lagoon)
    }

    private func choice(first: Bool) -> some View {
        let friend: BakeryOrder.Friend = first ? .kitten : .turtle
        let shape: BakeryOrder.Biscuit = first ? .star : .round
        return Button {
            if gifting { session.giveBiscuit(to: friend) }
            else { session.startWords(.food, group: 0, shape: shape) }
        } label: {
            VStack(spacing: 6) {
                if gifting { BakeryArt.friend(friend, size: 140) }
                else { BakeryArt.cookie(shape).view(140) }
                HStack {
                    Text(first ? "1" : "2")
                        .frame(width: 30, height: 30)
                        .background(Color.lagoon.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    Text(gifting ? friend.title : (first ? "星星饼干" : "圆圆饼干"))
                }
                .font(XiaoyaType.rounded(20, weight: .heavy))
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .background(.white, in: RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .lagoon, cornerRadius: 24))
    }
}

/// 保持原有练习区和键盘，只替换海面。出题用的 index 决定已放入的食材，
/// 短动画不锁定键盘，也不负责更改进度。
struct BakeryStage: View {
    let session: IslandSession
    let game: SpellingRound
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.appearsActive) private var active

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = min(proxy.size.height, w * 0.205)
            let covered = session.panel != nil && (session.panel != .finish || session.resultsVisible)
            ZStack {
                counter(w, h)
                Button { session.pet() } label: {
                    DabingPetView(session: session)
                        .frame(width: h * 1.03, height: h * 1.03)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PearlButtonForPet())
                .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in session.pet() })
                .accessibilityLabel("摸摸大饼")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("typingIslandStage")) }
                    action: { session.petFrame = $0 }
                .position(x: w * 0.575, y: h * 0.477)

                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduced || !active || covered)) { tick in
                    let now = tick.date
                    let elapsed = reduced ? 10 : now.timeIntervalSince(session.lastInput)
                    let age = reduced ? 10 : now.timeIntervalSince(session.pour?.date ?? .distantPast)
                    let stir = reduced ? 10 : now.timeIntervalSince(session.stirred)
                    ZStack {
                        ingredients(w, h, age: age)
                        mixingBowl(w, h, stir: stir, age: age)
                        oven(w, h, elapsed: elapsed)
                    }
                    .frame(width: w, height: h)
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(game.isComplete ? "饼干出炉" : "海岛面包房，已拼好 \(game.delivered) 个词")
            }
            .frame(width: w, height: h)
            .position(x: w / 2, y: proxy.size.height / 2)
        }
    }

    private func counter(_ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack {
            Capsule().fill(Color.island(0xBA6330)).frame(height: h * 0.19).offset(y: h * 0.057)
            Capsule().fill(LinearGradient(colors: [.island(0xFFF1BB), .island(0xFFB863)],
                                         startPoint: .top, endPoint: .bottom))
                .frame(height: h * 0.20)
                .overlay(Capsule().strokeBorder(.white.opacity(0.65), lineWidth: 2))
            HStack(spacing: 0) {
                ForEach(0..<26, id: \.self) { i in
                    Capsule().fill(i.isMultiple(of: 2) ? Color.white : Color.island(0x27BDB1))
                        .frame(width: w * 0.034, height: h * 0.094)
                }
            }
            .offset(y: h * 0.11)
        }
        .frame(width: w * 0.95)
        .shadow(color: Color.deepSea.opacity(0.16), radius: 2, y: 3)
        .position(x: w * 0.5, y: h * 0.811)
    }

    @ViewBuilder
    private func ingredients(_ w: CGFloat, _ h: CGFloat, age: Double) -> some View {
        let task = game.current
        let back = task?.phase == .review && game.returningFriend != nil
        if back, let friend = game.returningFriend {
            BakeryArt.friend(friend, size: h * 0.84).position(x: w * 0.122, y: h * 0.51)
            Text("\(friend.title)的新订单")
                .font(XiaoyaType.rounded(min(22, h * 0.138), weight: .heavy))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.white, in: Capsule())
                .position(x: w * 0.289, y: h * 0.51)
        } else {
            ForEach(0..<3, id: \.self) { i in
                let name = BakeryOrder.ingredients[i]
                let current = task?.word.spelling == name
                let fraction = current && task?.phase == .copy ? CGFloat(game.typed.count) / CGFloat(name.count) : 0
                let x = w * (0.102 + CGFloat(i) * 0.113)
                let art = BakeryArt.allCases[i]
                let done = game.results.contains { $0.word.spelling == name }
                let size = h * (current ? 0.77 : 0.57)
                ZStack {
                    if current {
                        Circle().fill(.white.opacity(0.92))
                            .overlay(Circle().strokeBorder(Color.island(0xFFCA42), lineWidth: 4))
                            .frame(width: h * 0.74)
                    }
                    art.view(size * 0.93)
                    if done {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette).foregroundStyle(.white, Color.lagoon)
                            .font(.system(size: 22, weight: .heavy))
                            .offset(x: h * 0.18, y: h * 0.16)
                    }
                }
                .opacity(session.pour?.ingredient == name && age < 0.7 ? 0 : 1)
                .rotationEffect(.degrees(13 * fraction))
                .position(x: x + fraction * h * 0.129, y: h * (current ? 0.478 : 0.599) - h * 0.067 * fraction)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduced), value: fraction)
            }
        }
        if age >= 0, age < 0.75, let name = session.pour?.ingredient,
           let i = BakeryOrder.ingredients.firstIndex(of: name) {
            let u = min(1, age / 0.37)
            let start = w * (0.102 + CGFloat(i) * 0.113)
            BakeryArt.allCases[i].view(h * 0.49)
                .rotationEffect(.degrees(112 * u))
                .opacity(min(1, (0.75 - age) * 7))
                .position(x: start + (w * 0.425 - start) * u, y: h * (0.425 - 0.2 * sin(.pi * u)))
            ForEach(0..<15, id: \.self) { j in
                let t = (age - 0.27 - Double(j) * 0.016) / 0.26
                let r = h * (i == 2 ? 0.067 : 0.032)
                Circle().fill(i == 2 ? Color.yellow : Color.white)
                    .frame(width: r).opacity(t >= 0 && t <= 1 ? 1 : 0)
                    .position(x: w * 0.445 + h * (0.34 * t + 0.044 * sin(Double(j))),
                              y: h * (0.45 + 0.29 * t * t))
            }
        }
    }

    private func mixingBowl(_ w: CGFloat, _ h: CGFloat, stir: Double, age: Double) -> some View {
        let t = min(1, max(0, stir / 0.72))
        let count = game.tasks.prefix(game.index).count { $0.phase == .copy || $0.phase == .review }
        let full = count > (age < 0.43 ? 1 : 0) || game.solved
        return ZStack {
            BakeryArt.bowl.view(h * 0.80)
            if full {
                Ellipse().fill(LinearGradient(colors: [.island(0xFFFEEC), .island(0xF4BB66)],
                                               startPoint: .top, endPoint: .bottom))
                    .frame(width: h * 0.56, height: h * 0.135)
                    .offset(y: -h * 0.115)
            }
            BakeryArt.spoon.view(h * 0.44)
                .rotationEffect(.degrees(225 + 23 * sin(.pi * 2 * t)))
                .offset(x: h * (0.10 + 0.08 * sin(.pi * 2 * t)), y: -h * (0.166 + 0.025 * cos(.pi * 2 * t)))
        }
        .position(x: w * 0.501, y: h * 0.681)
    }

    private func oven(_ w: CGFloat, _ h: CGFloat, elapsed: Double) -> some View {
        let count = game.results.count { BakeryOrder.contains($0.word) }
        let cookie = BakeryArt.cookie(session.biscuit)
        let burst = game.isComplete ? min(1, max(0, elapsed / 0.6)) : 0
        return ZStack {
            BakeryArt.oven.view(h * 1.01)
            if count > 0 {
                Ellipse().fill(Color.orange.opacity(0.86)).frame(width: h * 0.55, height: h * 0.18)
                    .blur(radius: 8).offset(x: -h * 0.03, y: h * 0.157)
            }
            ForEach(0..<count, id: \.self) { i in
                cookie.view(h * 0.206)
                    .offset(x: h * (0.18 * CGFloat(i - 1) - 0.03), y: h * 0.174)
            }
            if game.isComplete {
                cookie.view(h * 0.72)
                    .scaleEffect(0.28 + 0.72 * burst)
                    .rotationEffect(.degrees(-15 * burst))
                    .offset(x: -h * 0.86 * burst, y: h * (0.16 - 0.31 * burst - 0.23 * sin(.pi * burst)))
            }
        }
        .position(x: w * 0.851, y: h * 0.458)
    }
}

private struct PearlButtonForPet: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduced ? 1 : configuration.isPressed ? 0.97 : hovered ? 1.04 : 1)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduced), value: hovered)
            .xiaoyaPointerHover { hovered = $0 }
    }
}
