import SwiftUI
import XiaoyaUI

struct IslandPanel: View {
    let session: IslandSession
    let panel: IslandSession.Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrating = false
    @State private var showingIsland = false

    private var reviewing: Bool { session.round.lesson.id == "review" }
    private var scores: [Int] { Lesson.all.map { session.stars[$0.id] ?? 0 } }
    private var collected: Int { scores.count { $0 > 0 } }
    private var mapMessage: String {
        if showingIsland { return collected == Lesson.all.count ? "所有伙伴都到家啦！" : "每过一关，小岛就有新变化。" }
        if scores.allSatisfy({ $0 == 3 }) { return "全岛的星星都亮啦！" }
        if collected == Lesson.all.count { return "收藏集齐啦，再来摘星吧！" }
        return "选一关，点亮你的海岛收藏。"
    }

    var body: some View {
        ZStack {
            Color.deepSea.opacity(0.47).ignoresSafeArea()

            VStack(spacing: panel == .pause ? 20 : 14) {
                switch panel {
                case .map: map
                case .pause: pause
                case .wordMap: WordMap(session: session)
                case .cutters: BakeryChoice(session: session, gifting: false)
                case .finish:
                    if let game = session.spelling {
                        if session.choosingFriend { BakeryChoice(session: session, gifting: true) }
                        else { WordResults(session: session, game: game) }
                    } else { finish }
                }
            }
            .padding(24)
            .frame(width: panel == .map || panel == .wordMap ? 844 : 618)
            .background {
                let frame = RoundedRectangle(cornerRadius: 34, style: .continuous)
                frame.fill(Color.white)
                    .overlay {
                        GeometryReader { proxy in
                            IslandArt.background
                                .resizable()
                                .scaledToFill()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .opacity(panel == .map ? 0.32 : 0.18)
                                .clipShape(frame)
                        }
                    }
                    .overlay(frame.strokeBorder(.white, lineWidth: 3))
                    .shadow(color: Color.deepSea.opacity(0.24), radius: 20, y: 12)
            }
        }
        .onChange(of: panel) { showingIsland = false }
    }

    // MARK: - 冒险地图

    @ViewBuilder
    private var map: some View {
        let practiceKeys = session.practiceKeys
        HStack(spacing: 11) {
            IslandArt.dabing.resizable().scaledToFit().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(showingIsland ? "我的小岛" : "大饼的冒险地图")
                    .font(XiaoyaType.rounded(24, weight: .heavy))
                Text(mapMessage)
                    .font(XiaoyaType.rounded(15, weight: .semibold))
            }
            Spacer(minLength: 0)
            Button {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    showingIsland.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showingIsland ? "map.fill" : "beach.umbrella.fill")
                        .foregroundStyle(Color.lagoon)
                    Text(showingIsland ? "关卡地图" : "我的小岛")
                }
                .padding(.horizontal, 13)
            }
            .buttonStyle(PearlButton())
            if session.spelling == nil && !reviewing && !practiceKeys.isEmpty {
                Button { session.practiceWeakKeys() } label: {
                    Text("复练 \(practiceKeys.count) 键").padding(.horizontal, 14)
                }
                .buttonStyle(PearlButton())
                .help("再找一找这些键  " + practiceKeys.map(String.keyName).joined(separator: "  "))
            }
            HStack(spacing: 8) {
                Text("收藏 \(collected) / \(Lesson.all.count)")
                Divider().frame(height: 19)
                Image(systemName: "star.fill").foregroundStyle(Color.island(0xF5A014))
                Text("\(scores.reduce(0, +)) / \(Lesson.all.count * 3)")
            }
            .font(XiaoyaType.rounded(17, weight: .heavy))
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.white.opacity(0.92), in: Capsule())
            Button { session.togglePause() } label: { Image(systemName: "xmark") }
                .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: .deepSea, circular: true))
                .accessibilityLabel("返回")
        }
        .frame(height: 64)

        if showingIsland {
            GrowingIsland(stars: session.stars)
                .frame(height: 400)
                .overlay(alignment: .topLeading) {
                    if let order = session.words.bakeryOrder {
                        BakeryPhoto(order: order).rotationEffect(.degrees(-4)).padding(14)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(.white, lineWidth: 2))
        } else {
            chapter("寻宝", symbol: "map.fill", levels: 0...1)
            chapter("救援", symbol: "lifepreserver.fill", levels: 2...4)
            chapter("建岛", symbol: "house.fill", levels: 5...7)
        }
    }

    private func chapter(_ title: String, symbol: String, levels: ClosedRange<Int>) -> some View {
        let won = scores[levels].count { $0 > 0 }
        return HStack(spacing: 12) {
            VStack(spacing: 5) {
                Image(systemName: won == levels.count ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(Color.lagoon)
                Text(title).font(XiaoyaType.rounded(21, weight: .heavy))
                Text("\(won) / \(levels.count)").font(XiaoyaType.rounded(15, weight: .bold))
            }
            .frame(width: 78, height: 106)
            .background(.white.opacity(0.77), in: Capsule())
            ForEach(levels, id: \.self) { index in
                destination(index)
            }
            if levels.lowerBound == 0 {
                Button { session.panel = .wordMap } label: {
                    VStack(spacing: 5) {
                        HStack {
                            AdventureSprite.boat.view(68)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("单词岛").font(XiaoyaType.rounded(21, weight: .heavy))
                                Text("PU5 · 拼写").font(XiaoyaType.rounded(16, weight: .bold))
                                    .foregroundStyle(Color.lagoon)
                            }
                        }
                        Text("做饼干，帮大饼送货")
                            .font(XiaoyaType.rounded(15, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 124)
                    .background(.white, in: RoundedRectangle(cornerRadius: 21))
                    .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(Color.lagoon, lineWidth: 2))
                }
                .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .lagoon, cornerRadius: 21))
            }
        }
    }

    private func destination(_ index: Int) -> some View {
        let lesson = Lesson.all[index]
        let current = session.canResume(index)
        let score = session.stars[lesson.id] ?? 0
        let tile = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return Button {
            session.openLevel(index)
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 8) {
                    souvenir(index, size: 75, earned: score > 0)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(index + 1)  \(lesson.title)")
                            .font(XiaoyaType.rounded(18, weight: .heavy))
                        Text(action(index) + IslandJourney.reward(for: index))
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(Color.lagoon)
                        HStack(spacing: 8) {
                            stars(score, size: 15)
                            if current {
                                Text("继续")
                                    .font(XiaoyaType.rounded(14, weight: .heavy))
                                    .foregroundStyle(Color.lagoon)
                            }
                        }
                    }
                }
                Text(lesson.detail).font(XiaoyaType.rounded(14.5, weight: .medium))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 124)
            .background(.white.opacity(0.96), in: tile)
            .overlay {
                tile.strokeBorder(current ? Color.lagoon : .white, lineWidth: current ? 3 : 1.5)
            }
            .shadow(color: Color.deepSea.opacity(0.11), radius: 4, y: 3)
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .lagoon, cornerRadius: 21))
        .accessibilityHint(current ? "继续当前进度" : "开始第 \(index + 1) 关")
    }

    private func action(_ index: Int) -> String {
        switch index {
        case 0: "找到"
        case 1: "打开"
        case 2...4: "救出"
        case 5: "种下"
        default: "建好"
        }
    }

    private func souvenir(_ index: Int, size: CGFloat, earned: Bool) -> some View {
        AdventureSprite.reward(for: index).image.resizable().scaledToFit()
            .frame(width: size, height: size)
            .saturation(earned ? 1 : 0.45)
            .opacity(earned ? 1 : 0.43)
            .shadow(color: Color.deepSea.opacity(earned ? 0.18 : 0), radius: 3, y: 3)
            .background {
                if earned {
                    Circle().fill(.radialGradient(colors: [.island(0xFFE18B), .clear], center: .center,
                                                  startRadius: size * 0.22, endRadius: size * 0.5))
                }
            }
            .accessibilityLabel((earned ? "已收集" : "待收集") + IslandJourney.reward(for: index))
    }

    // MARK: - 暂停与结算

    @ViewBuilder
    private var pause: some View {
        IslandArt.dabing.resizable().scaledToFit().frame(width: 140, height: 140)
        Text("靠岸啦，和大饼歇一歇")
            .font(XiaoyaType.rounded(27, weight: .heavy))
        HStack(spacing: 14) {
            Image(systemName: "sailboat.fill").foregroundStyle(Color.lagoon)
            if let game = session.spelling {
                Text(game.title)
                Text("拼好 \(game.delivered) / \(game.total) 个词")
            } else {
                Text(session.round.lesson.title)
                Text("已按对 \(session.round.hits) / \(session.round.total) 次")
            }
        }
        .font(XiaoyaType.rounded(17, weight: .bold))
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.white, in: Capsule())
        Text("放松双手，看看远处，准备好再继续。")
            .font(XiaoyaType.rounded(18, weight: .medium))
        HStack(spacing: 12) {
            mapButton
            if session.spelling == nil {
                Button("重新开始") { session.start(session.round.lesson) }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            } else {
                Button("单词岛") { session.panel = .wordMap }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            }
            Button("继续练习") { session.togglePause() }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: .lagoon))
        }
    }

    @ViewBuilder
    private var finish: some View {
        let round = session.round
        let level = session.level
        let achievements = scores
        HStack(spacing: 18) {
            DabingPetView(session: session, celebrating: true)
                .frame(width: 144, height: 144)
            if !reviewing {
                souvenir(level, size: 130, earned: true)
                    .scaleEffect(celebrating || reduceMotion ? 1 : 0.25)
                    .rotationEffect(.degrees(celebrating || reduceMotion ? 0 : -15))
                    .animation(XiaoyaMotion.resolve(.spring(duration: 0.6, bounce: 0.42), reduceMotion: reduceMotion),
                               value: celebrating)
                    .background {
                        if !reduceMotion {
                            ForEach(0..<10, id: \.self) { index in
                                Image(systemName: "sparkle")
                                    .font(.system(size: index.isMultiple(of: 2) ? 17 : 13, weight: .bold))
                                    .foregroundStyle(Color.island(0xFFA41D))
                                    .offset(y: celebrating ? -85 : -32)
                                    .rotationEffect(.degrees(Double(index) * 36 + 18))
                                    .opacity(celebrating ? 0 : 1)
                                    .animation(.easeOut(duration: 0.8).delay(0.14), value: celebrating)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
            }
        }
        .onAppear { celebrating = true }
        .onDisappear { celebrating = false }

        if !reviewing {
            HStack(spacing: 15) {
                Text("按正确率评星")
                stars(round.stars, size: 28, animated: true)
                Text("\(round.accuracy)%")
            }
            .font(XiaoyaType.rounded(18, weight: .heavy))
        }
        Text(reviewing ? "回港练习完成！" : "\(action(level))\(IslandJourney.reward(for: level))啦！")
            .font(XiaoyaType.rounded(29, weight: .heavy))

        if !reviewing {
            HStack(spacing: 9) {
                Text("收藏 \(collected) / \(Lesson.all.count)")
                    .font(XiaoyaType.rounded(17, weight: .bold))
                ForEach(Lesson.all.indices, id: \.self) { index in
                    souvenir(index, size: 43, earned: achievements[index] > 0)
                        .overlay {
                            if index == level {
                                Circle().strokeBorder(Color.island(0xF5A014), lineWidth: 2.5)
                            }
                        }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(.white.opacity(0.9), in: Capsule())
        }
        VStack(spacing: 7) {
            HStack(spacing: 30) {
                Text("按对 \(round.hits) 次")
                if reviewing { Text("正确率 \(round.accuracy)%") }
                Text("最长连对 \(round.bestStreak) 次")
            }
            Group {
                if session.independentAttempts > 0 {
                    Text("键帽亮起前，第一次就按对了 \(session.independentHits) 次（共 \(session.independentAttempts) 次机会）")
                } else {
                    Text("这轮全是新键示范，下次再试试自己找键。")
                }
            }
            .foregroundStyle(Color.lagoon)
        }
        .font(XiaoyaType.rounded(17, weight: .bold))
        if !round.missedKeys.isEmpty {
            let names = round.missedKeys.prefix(6).map(String.keyName).joined(separator: "  ")
            Text("可以先练练  \(names)")
                .font(XiaoyaType.rounded(17, weight: .medium))
                .multilineTextAlignment(.center)
        }
        HStack(spacing: 10) {
            if !reviewing && round.lesson.id == "words" {
                Button("去单词岛") { session.panel = .wordMap }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            } else if level + 1 < Lesson.all.count { mapButton }
            Button("再玩一次") { session.start(round.lesson) }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            if let review = round.reviewLesson() {
                Button("练易错键") { session.start(review) }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            }
            Button(session.nextTitle) { session.advance() }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: .lagoon))
        }
    }

    private var mapButton: some View {
        Button("关卡地图") { session.panel = .map }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
    }

    private func stars(_ count: Int, size: CGFloat, animated: Bool = false) -> some View {
        HStack(spacing: size * 0.22) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: "star.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(index < count ? Color.island(0xFFB027) : .island(0xD1E2EC))
                    .scaleEffect(animated && !reduceMotion && !celebrating && index < count ? 0.01 : 1)
                    .animation(.spring(duration: 0.4, bounce: 0.38).delay(0.2 + 0.12 * Double(index)),
                               value: celebrating)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) 颗星")
    }
}
