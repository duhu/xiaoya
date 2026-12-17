import ImageIO
import SwiftUI
import XiaoyaUI

/// 可由独立窗口或其他 SwiftUI 宿主直接挂载。资源跟随 framework。
public struct TypingIslandView: View {
    @State private var session: IslandSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active

    public init(defaults: UserDefaults = .standard) {
        self.init(session: IslandSession(defaults: defaults))
    }

    init(session: IslandSession) {
        _session = State(initialValue: session)
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let unit = min(width / 18.2, (height - 76) / 11.0, 106)
            let fieldHeight = height - unit * 7.44 - 60
            let journey = session.spelling.map { IslandJourney(spelling: $0) }
                ?? IslandJourney(round: session.round, level: session.level)
            ZStack {
                IslandArt.background
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .accessibilityHidden(true)

                IslandArt.lagoon.resizable()
                    .frame(width: width, height: height * 0.69)
                    .mask(LinearGradient(stops: [
                        .init(color: .white, location: 0.72), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .frame(height: height, alignment: .top)
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    VoyageHeader(session: session, journey: journey)
                        .frame(width: min(width - 48, unit * 17.6), height: 44)
                        .padding(.top, 14)
                    Group {
                        if let game = session.spelling, game.kitchenVisible {
                            BakeryStage(session: session, game: game)
                        } else {
                            IslandAdventure(session: session, journey: journey)
                        }
                    }
                        .frame(width: min(width - 42, unit * 17.5), height: fieldHeight - 58)
                        .id(session.round.lesson.id)
                    Group {
                        if let game = session.spelling {
                            WordCoach(game: game, unit: unit)
                        } else {
                            LessonCoach(session: session, unit: unit)
                        }
                    }
                        .frame(height: unit * 1.80)
                        .padding(.bottom, unit * 0.21)
                    IslandKeyboard(
                        target: session.litKey,
                        depressed: session.depressed, wrong: session.wrong, unit: unit
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { session.askForHelp() }
                    .xiaoyaPointerHover()
                    .help(session.spelling == nil ? "点一下，看看这个键在哪里" : "点一下，向大饼求助")

                    coachingTip.frame(height: 60)
                }
                .frame(width: width, height: height)
                .coordinateSpace(name: "typingIslandStage")
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        if active && !reduceMotion { session.trackPointer(point) }
                    case .ended:
                        session.trackPointer(nil)
                    }
                }
                .allowsHitTesting(session.panel == nil)
                .accessibilityHidden(session.panel != nil)

                if let panel = session.panel, panel != .finish || session.resultsVisible {
                    IslandPanel(session: session, panel: panel)
                        .transition(.opacity)
                }
            }
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: session.panel)
        }
        .frame(minWidth: 900, minHeight: 600)
        .background(KeyboardInput(session: session))
        .environment(\.colorScheme, .light)
        .foregroundStyle(Color.deepSea)
        .task(id: active ? session.pendingHint : nil) {
            guard active, let request = session.pendingHint else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !Task.isCancelled else { return }
            session.revealHint(for: request)
        }
        .task(id: session.complete ? session.sequence : nil) {
            guard session.complete else { return }
            let request = session.sequence
            if !reduceMotion {
                do { try await Task.sleep(for: .milliseconds(1250)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            withAnimation(XiaoyaMotion.reduced) { session.finishCelebration(for: request) }
        }
        .task(id: session.sequence) {
            guard session.depressed != nil else { return }
            do { try await Task.sleep(for: .milliseconds(130)) } catch { return }
            session.release()
        }
    }

    private var coachingTip: some View {
        HStack(spacing: 9) {
            Image(systemName: "pawprint.fill")
                .foregroundStyle(Color.lagoon)
            Text(tip)
                .font(XiaoyaType.rounded(17, weight: .bold))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 9)
        .background(.white.opacity(0.94), in: Capsule())
        .shadow(color: Color.deepSea.opacity(0.16), radius: 5, y: 3)
    }

    private var tip: String {
        if let game = session.spelling {
            if game.isComplete {
                return game.isBakery && session.gift == nil ? "饼干出炉啦！想送给谁呢？" : "看看今天记住了哪些词"
            }
            if let message = game.message { return message }
            if game.solved { return "读一读完整的句子，再按回车继续" }
            if game.kitchenVisible {
                switch game.current?.phase {
                case .copy: return "跟着亮起的键打字，把食材倒进碗里"
                case .gap: return "补好标签上的字母，大饼就搅一搅"
                case .spell where !game.blanksFilled && !game.showsMeaning:
                    return "看图和句子拼出食材，点提示可以看中文"
                default: break
                }
            }
            switch game.current?.phase {
            case .copy: return "看看单词，跟着亮起的键帽打字母"
            case .gap: return "只敲缺少的那一个字母"
            case .spell, .review:
                if game.blanksFilled { return "检查一下，按回车把这个词交给大饼" }
                if game.assisted { return "跟着亮起的按键，和大饼一起拼完" }
                return game.showsMeaning ? "想不起来时，点右上角的提示" : "读句子猜一猜，点提示可以看中文"
            case nil: return "物资送到了"
            }
        }
        let round = session.round
        if round.isComplete {
            return round.lesson.id == "review" ? "回港练习完成，和大饼击个掌！" : "这一关完成啦，看看你收获了什么！"
        }
        if session.showKeyboardTip { return "在你面前的真实键盘上按一下，和大饼一起出发吧！" }
        if let wrong = session.wrong, let key = round.target {
            return "刚才按到了 \(String.keyName(wrong))，没关系，再找找 \(String.keyName(key))"
        }
        if !session.showHint {
            if !session.guided { return "自己找找看，需要帮忙就点一下屏幕上的键盘" }
            if round.lesson.id == "review" || round.current?.isPractice == true {
                return "食指回到 F 和 J，再找一次刚才的键"
            }
            return "先自己找找，想不起来就等大饼点亮键帽"
        }
        if let key = round.target, round.current?.isPractice == true {
            return "用\(KeyboardLayout.finger(for: key).title)按 \(String.keyName(key))，按完记得回到原位"
        }
        if round.target == " " { return "轻轻敲一下最长的空格键，食指留在 F 和 J 上" }
        switch round.lesson.id {
        case "anchors": return "摸摸 F 和 J 上的小横线，左手食指放 F，右手食指放 J"
        case "home": return "左手放在 A S D F，右手放在 J K L 和分号上"
        case "upper": return "手指向上伸一排，按完再回到中间那一排"
        case "lower": return "手指往下弯一点，其他手指尽量留在原位"
        case "digits": return "用键盘上方那一排数字键，按完记得让手指回家"
        case "words": return "照着单词一个字母一个字母敲，遇到空格就用拇指"
        case "pinyin": return "照着拼音连起来打，不用打声调，也不用切换输入法"
        case "review": return "和大饼一起再找一遍，每按对一次就更熟悉一点"
        default: return "眼睛看前面，双手放轻松，慢慢来"
        }
    }
}

private final class ResourceLocator: NSObject {}

enum IslandArt {
    static let background = load("Island")
    static let dabing = load("Dabing")
    static let lagoon = load("Lagoon")
    private static let atlases = ["Voyage", "Loot", "Bakery"].reduce(into: [String: CGImage]()) {
        $0[$1] = image(named: $1)
    }

    static func sprite(_ sheet: String, _ rect: CGRect) -> Image {
        guard let image = atlases[sheet]?.cropping(to: rect) else {
            assertionFailure("游戏图集无法读取")
            return dabing
        }
        return Image(decorative: image, scale: 1)
    }

    static func image(named name: String) -> CGImage? {
        guard let file = Bundle(for: ResourceLocator.self).url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func load(_ name: String) -> Image {
        guard let cgImage = image(named: name) else {
            assertionFailure("缺少键盘岛素材 \(name).png")
            return Image(systemName: "pawprint.fill")
        }
        return Image(decorative: cgImage, scale: 1)
    }
}

extension String {
    static func keyName(_ key: Character) -> String {
        switch key {
        case " ": "空格"
        case ",": "逗号"
        case ".": "句号"
        case ";": "分号"
        case "'": "单引号"
        case "/": "斜杠"
        case "\\": "反斜杠"
        case "[": "左方括号"
        case "]": "右方括号"
        case "-": "减号"
        case "=": "等号"
        case "\u{60}": "反引号"
        default: String(key)
        }
    }
}

extension Color {
    static func island(_ rgb: Int) -> Color {
        Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    static let deepSea = island(0x164967)
    static let lagoon = island(0x047D95)
}

struct PearlButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .font(XiaoyaType.rounded(17, weight: .bold))
            .frame(minWidth: 44, minHeight: 44)
            .background {
                Capsule().fill(Color.island(0x8BCADD)).offset(y: down ? 1 : 4)
                    .shadow(color: .deepSea.opacity(0.2), radius: 5, y: 3)
                Capsule().fill(hovered ? .white : Color.island(0xF7FDFF))
                    .overlay(Capsule().strokeBorder(.white, lineWidth: 2))
            }
            .contentShape(Capsule())
            .offset(y: down ? 3 : 0)
            .scaleEffect(hovered && !reduceMotion ? 1.045 : 1)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: down)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: hovered)
            .xiaoyaPointerHover { hovered = $0 }
    }
}

private struct VoyageHeader: View {
    let session: IslandSession
    let journey: IslandJourney
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Button {
                session.panel = session.spelling == nil ? .map : .wordMap
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "map.fill").foregroundStyle(Color.lagoon)
                    if let game = session.spelling {
                        Text(game.title)
                    } else {
                        if !journey.isReview { Text("第 \(session.level + 1) 关") }
                        Text(session.round.lesson.title)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .heavy))
                }
                .padding(.horizontal, 17)
            }
            .help("关卡地图")
            Spacer()
            if let game = session.spelling {
                Button { session.askForHelp() } label: {
                    Label("提示", systemImage: "lightbulb.fill").padding(.horizontal, 13)
                }
                .disabled(game.solved || game.current?.phase == .copy || game.assisted)
            } else {
                Button {
                    session.guided.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: session.guided ? "lightbulb.fill" : "lightbulb.slash")
                            .foregroundStyle(session.guided ? Color.island(0xDB8400) : .deepSea)
                        Text(session.guided ? "自动提示" : "自己找键")
                    }
                    .padding(.horizontal, 14)
                }
                .help(session.guided ? "新键先示范，再遇到时等 3 秒才亮。点一下关掉自动提示" : "打开自动键位和指法提示")
            }
            Button { session.sound.toggle() } label: {
                Image(systemName: session.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }
            .accessibilityLabel(session.sound ? "关闭音效" : "打开音效")
            .help(session.sound ? "关闭音效" : "打开音效")
            Button { session.togglePause() } label: {
                Image(systemName: "pause.fill")
            }
            .accessibilityLabel("暂停")
            .help("暂停或重新开始（Esc）")
        }
        .buttonStyle(PearlButton())
        .overlay {
            HStack(spacing: 11) {
                let kitchen = session.spelling?.kitchenProgress
                if kitchen != nil {
                    BakeryArt.cookie(session.biscuit).view(36)
                } else if session.spelling != nil {
                    AdventureSprite.crate.view(34)
                } else if journey.isReview {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                        .font(.system(size: 24, weight: .semibold)).foregroundStyle(Color.lagoon)
                        .frame(width: 35, height: 35)
                } else {
                    AdventureSprite.reward(for: session.level).image
                        .resizable().scaledToFit().frame(width: 35, height: 35)
                }
                Text(kitchen?.step ?? journey.objective).font(XiaoyaType.rounded(18, weight: .heavy))
                Capsule().fill(Color.deepSea.opacity(0.17)).frame(width: 2, height: 20)
                Text("\(kitchen?.count ?? session.spelling?.delivered ?? session.round.hits) / \(kitchen?.total ?? session.spelling?.total ?? session.round.total)")
                    .monospacedDigit()
                    .font(XiaoyaType.rounded(18, weight: .heavy))
                    .foregroundStyle(Color.lagoon)
                    .contentTransition(.numericText())
            }
            .padding(.leading, 9)
            .padding(.trailing, 18)
            .frame(height: 44)
            .background(.white.opacity(0.95), in: Capsule())
            .shadow(color: Color.deepSea.opacity(0.18), radius: 4, y: 3)
            .allowsHitTesting(false)
        }
    }
}
