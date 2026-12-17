import SwiftUI
import XiaoyaUI

struct WordCoach: View {
    let game: SpellingRound
    let unit: CGFloat

    var body: some View {
        HStack(spacing: unit * 0.25) {
            if let task = game.current {
                VStack(spacing: 4) {
                    Text(stage(task)).foregroundStyle(Color.lagoon)
                        .font(XiaoyaType.rounded(max(15, unit * 0.30), weight: .bold))
                    Text(game.showsMeaning ? task.word.meaning : (game.picturePrompt ? "看图猜词" : "看句子猜词"))
                        .font(XiaoyaType.rounded(unit * 0.46, weight: .heavy))
                }
                .frame(width: unit * 3.3)
                let count = CGFloat(task.word.letters.count)
                let tileWidth = min(unit * 0.9, unit * (8.36 / count - 0.08))
                let cursor = task.phase == .gap ? task.word.gap : game.typed.count
                VStack(spacing: unit * 0.10) {
                    Text(game.sentence)
                        .font(XiaoyaType.rounded(unit * 0.34, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.83)
                        .frame(width: unit * 8.4)
                    HStack(spacing: unit * 0.08) {
                        ForEach(game.tiles.indices, id: \.self) { i in
                            let typed = task.phase != .gap && i < cursor
                            let active = i == cursor
                            let confirmed = game.solved || (typed && (task.phase == .copy || game.assisted))
                            let ink = confirmed ? Color.island(0x0D7059) : Color.deepSea
                            let tile = RoundedRectangle(cornerRadius: unit * 0.20)
                            Text(game.tiles[i].map { String($0).lowercased() } ?? "_")
                                .font(XiaoyaType.rounded(min(unit * 0.52, tileWidth * 0.90), weight: .heavy))
                                .foregroundStyle(ink)
                                .frame(width: tileWidth, height: unit * 0.85)
                                .background {
                                    tile.fill(confirmed ? Color.island(0x58C5AC) : Color.island(0xACD6E5))
                                        .offset(y: 4)
                                    tile.fill(confirmed ? Color.island(0xC6F5DD) :
                                                active ? Color.island(0xFFDF72) : Color.island(0xE6F5FB))
                                }
                                .offset(y: active ? -3 : 0)
                        }
                    }
                    .frame(width: unit * 8.0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(game.tiles.map { $0.map(String.init) ?? "空格" }.joined(separator: " "))
                }
                Group {
                    if let key = game.highlighted {
                        let finger = KeyboardLayout.finger(for: key)
                        HStack(spacing: 6) {
                            FingerGuide(finger: finger)
                                .frame(width: unit * 2.1, height: unit)
                                .accessibilityHidden(true)
                            VStack(spacing: 2) {
                                Text("按 \(String(key))").fontWeight(.heavy)
                                Text(finger.title)
                            }
                        }
                    } else if game.solved {
                        Label("回车继续", systemImage: "checkmark.circle.fill")
                    } else if game.blanksFilled {
                        Label("回车提交", systemImage: "return")
                    } else if task.phase == .gap {
                        Text("补上缺的字母")
                    } else {
                        VStack(spacing: 4) {
                            Text("打完按回车")
                            Text("delete 可修改").font(XiaoyaType.rounded(max(14, unit * 0.27), weight: .semibold))
                        }
                    }
                }
                .foregroundStyle(Color.lagoon)
                .font(XiaoyaType.rounded(unit * 0.33, weight: .bold))
                .frame(width: unit * 4.1)
            } else {
                Text(game.isBakery ? "饼干出炉啦！" : game.isOrder ? "订单完成啦！" : "物资送到了！").font(XiaoyaType.rounded(25, weight: .heavy))
            }
        }
        .frame(width: unit * 16.45, height: unit * 1.68)
        .background(.white, in: RoundedRectangle(cornerRadius: unit * 0.48))
        .shadow(color: Color.deepSea.opacity(0.17), radius: 6, y: 5)
    }

    private func stage(_ task: SpellingRound.Task) -> String {
        if game.solved { return "拼对啦" }
        if game.assisted { return "一起再拼" }
        switch task.phase {
        case .copy: return "跟打 · " + task.word.part
        case .gap: return "补字母"
        case .spell: return "自己拼"
        case .review: return "隔天复习"
        }
    }
}


private extension WordTopic {
    var icon: String {
        switch self {
        case .style: "tshirt.fill"
        case .tech: "desktopcomputer"
        case .sport: "figure.run"
        case .health: "cross.case.fill"
        case .food: "fork.knife"
        case .home: "house.fill"
        case .mood: "face.smiling"
        case .city: "tram.fill"
        case .film: "film.fill"
        }
    }
}

struct WordMap: View {
    let session: IslandSession
    @State private var selected: WordTopic?

    var body: some View {
        let now = Date()
        let due = session.words.due(at: now)
        let orderCount = session.words.orderDue(at: now).count
        HStack {
            Button {
                if selected == nil { session.panel = .map } else { selected = nil }
            } label: {
                Label(selected == nil ? "冒险地图" : "全部主题", systemImage: "chevron.left")
                    .padding(.horizontal, 13)
            }
            .buttonStyle(PearlButton())
            Spacer()
            Text(selected?.title ?? "大饼的单词岛").font(XiaoyaType.rounded(25, weight: .heavy))
            Spacer()
            Button { session.togglePause() } label: { Image(systemName: "xmark") }
                .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: .deepSea, circular: true))
                .accessibilityLabel("返回")
                .frame(width: 115, alignment: .trailing)
        }
        if let topic = selected {
            Text("每组 3 个词，先跟打，再补字母，最后自己拼。拓展组可以自由选。")
                .font(XiaoyaType.rounded(16, weight: .bold))
            VStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 12) {
                        ForEach(topic.groups.indices.filter { $0 / 3 == row }, id: \.self) { index in
                            groupTile(topic, index: index)
                        }
                    }
                }
            }
        } else if WordTopic.allCases.contains(where: { $0.groups.isEmpty }) {
            Text("没有读到单词表，请重新打开完整的游戏。").font(XiaoyaType.rounded(18))
        } else {
            let total = WordTopic.allCases.reduce(0) { $0 + $1.groups.joined().count }
            Text("选个主题，做饼干或送物资。共 \(total) 个词，每次学 3 个。")
                .font(XiaoyaType.rounded(17, weight: .bold))
            VStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 12) {
                        ForEach(WordTopic.allCases.dropFirst(row * 3).prefix(3), id: \.self) { topic in
                            topicTile(topic, now: now)
                        }
                    }
                }
            }
        }
        HStack {
            if let order = session.words.bakeryOrder, orderCount > 0 {
                Button("\(order.friend.title)的新订单（\(orderCount) 个词）") {
                    session.startWords(nil, orderOnly: true)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            }
            if due.isEmpty {
                Text("今天没有到期的词，学完明天再来试试。")
                    .font(XiaoyaType.rounded(16, weight: .semibold))
            } else if due.count > orderCount {
                Button("复习到期的词（\(min(5, due.count)) 个）") { session.startWords(nil) }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            }
            Spacer()
            if let game = session.spelling, !game.isComplete {
                Button("继续 \(game.title)") { session.togglePause() }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: .lagoon))
            }
        }
        .frame(height: 44)
    }

    private func topicTile(_ topic: WordTopic, now: Date) -> some View {
        let learned = session.words.learned(topic)
        let count = topic.groups.joined().count
        let pending = session.words.due(in: topic, at: now).count
        return Button { selected = topic } label: {
            HStack(spacing: 12) {
                Image(systemName: topic.icon)
                    .font(.system(size: 19, weight: .bold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(Color.lagoon)
                    .background(Color.island(0xE0F6FB), in: Circle())
                VStack(alignment: .leading, spacing: 7) {
                    Text(topic == .food ? "食材与烹饪 · 面包房" : topic.title).lineLimit(1).minimumScaleFactor(0.78).font(XiaoyaType.rounded(20, weight: .heavy))
                    Text("已学 \(learned)/\(count)  ·  待复习 \(pending)")
                        .font(XiaoyaType.rounded(15, weight: .semibold)).foregroundStyle(Color.lagoon)
                    GeometryReader { bar in
                        Capsule().fill(Color.island(0xD9EFF4))
                        Capsule().fill(Color.lagoon)
                            .frame(width: bar.size.width * CGFloat(learned) / CGFloat(max(1, count)))
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 15)
            .frame(maxWidth: .infinity).frame(height: 102)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .lagoon, cornerRadius: 20))
    }

    private func groupTile(_ topic: WordTopic, index: Int) -> some View {
        let words = topic.groups[index]
        let learned = session.words.learned(in: words)
        let extra = index >= WordTopic.coreCount
        let suggested = session.words.nextGroup(topic) == index && learned < words.count
        let tile = RoundedRectangle(cornerRadius: 20)
        return Button {
            if topic == .food && index == 0 { session.panel = .cutters }
            else { session.startWords(topic, group: index) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(topic == .food && index == 0 ? "第 1 组 · 面包房" : "\(extra ? "拓展" : "核心") · 第 \(index + 1) 组")
                        .font(XiaoyaType.rounded(18, weight: .heavy))
                    Spacer()
                    if suggested {
                        Text("推荐").font(XiaoyaType.rounded(15, weight: .bold)).foregroundStyle(Color.lagoon)
                    } else if learned == words.count {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.lagoon)
                            .accessibilityLabel("已学完")
                    } else {
                        Text("\(learned)/\(words.count)").font(XiaoyaType.rounded(15, weight: .bold))
                    }
                }
                Text(words.map(\.meaning).joined(separator: " · "))
                    .font(XiaoyaType.rounded(16, weight: .semibold)).foregroundStyle(Color.lagoon)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 15).frame(maxWidth: .infinity).frame(height: 102)
            .background(.white, in: tile)
            .overlay(tile.strokeBorder(suggested ? Color.lagoon : .clear, lineWidth: 2))
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: .lagoon, cornerRadius: 20))
    }
}
struct WordResults: View {
    let session: IslandSession
    let game: SpellingRound

    var body: some View {
        let review = game.results.filter(\.review)
        if let photo = session.gift ?? (game.isOrder ? session.words.bakeryOrder : nil) {
            BakeryPhoto(order: photo)
            Text(game.isOrder ? "\(photo.friend.title)的订单完成啦！" : "\(photo.friend.title)收到饼干啦！")
                .font(XiaoyaType.rounded(27, weight: .heavy))
        } else {
            DabingPetView(session: session, celebrating: true).frame(width: 125, height: 125)
            Text("送达 \(game.total) 箱物资！").font(XiaoyaType.rounded(29, weight: .heavy))
        }
        HStack(spacing: 24) {
            Text("独立拼对 \(game.independent) / \(game.total)")
            if !review.isEmpty {
                Text("隔天记得 \(review.count(where: \.independent)) / \(review.count)")
            }
        }
        .font(XiaoyaType.rounded(18, weight: .bold))
        VStack(spacing: 7) {
            ForEach(game.results, id: \.word.spelling) { result in
                HStack {
                    Text(result.word.spelling).frame(width: 142, alignment: .leading)
                    Text(result.word.meaning)
                    Spacer()
                    Text(result.independent ? "自己拼对" : "明天再练")
                        .foregroundStyle(Color.lagoon)
                }
            }
        }
        .font(XiaoyaType.rounded(17, weight: .bold))
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        HStack(spacing: 12) {
            Button("冒险地图") { session.panel = .map }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            if game.nextGroup != nil {
                Button("换个主题") { session.panel = .wordMap }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: .lagoon))
            }
            Button(game.nextGroup == nil ? "返回单词岛" : "下一组") { session.advance() }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: .lagoon))
        }
    }
}
