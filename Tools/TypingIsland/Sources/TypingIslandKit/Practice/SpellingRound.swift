import Foundation

struct IslandWord: Decodable, Equatable, Sendable {
    let spelling: String
    let part: String
    let meaning: String
    let gap: Int
    let example: String
    let review: String

    var letters: [Character] { Array(spelling.uppercased()) }
}

private final class WordResource: NSObject {}

enum WordTopic: String, CaseIterable, Sendable {
    case style, tech, sport, health, food, home, mood, city, film

    static let coreCount = 6

    var title: String {
        switch self {
        case .style: "服装与细节"
        case .tech: "科技与电脑"
        case .sport: "体育与运动"
        case .health: "健康与意外"
        case .food: "食材与烹饪"
        case .home: "家居与环保"
        case .mood: "感受与情绪"
        case .city: "城市与旅行"
        case .film: "影视与故事"
        }
    }

    var groups: [[IslandWord]] { Self.bank[rawValue] ?? [] }

    private static let bank: [String: [[IslandWord]]] = {
        guard let url = Bundle(for: WordResource.self).url(forResource: "IslandWords", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let content = try? JSONDecoder().decode([String: [[IslandWord]]].self, from: data),
              allCases.allSatisfy({ content[$0.rawValue]?.count == 8 }) else { return [:] }
        return content
    }()
}

struct BakeryOrder: Codable, Equatable, Sendable {
    enum Biscuit: String, Codable, Sendable { case star, round }
    enum Friend: String, Codable, Sendable {
        case kitten, turtle
        var title: String { self == .kitten ? "小猫" : "海龟" }
    }
    let shape: Biscuit
    let friend: Friend
    static let ingredients = ["flour", "sugar", "butter"]
    static func contains(_ word: IslandWord) -> Bool { ingredients.contains(word.spelling) }
}

struct WordHistory: Codable, Sendable {
    // 只记最近一次送出的饼干，用同一对角色重现合影，无需保存屏幕图片。
    var bakeryOrder: BakeryOrder?

    func orderDue(at date: Date) -> [IslandWord] {
        guard bakeryOrder != nil else { return [] }
        return due(in: .food, at: date).filter(BakeryOrder.contains)
    }

    private struct Entry: Codable {
        var due: Date
        var interval: Int
        var needsHelp: Bool
    }
    private var entries: [String: Entry] = [:]
    private var nextGroups: [String: Int] = [:]

    func nextGroup(_ topic: WordTopic) -> Int {
        let index = nextGroups[topic.rawValue] ?? 0
        let groups = topic.groups
        let core = groups.prefix(WordTopic.coreCount)
        // 十二词试玩版练完两组后会回到第一组，扩容后优先从未完成的小组继续。
        guard core.indices.contains(index) else { return 0 }
        for step in 0..<core.count {
            let i = (index + step) % core.count
            if learned(in: core[i]) < core[i].count { return i }
        }
        return index
    }

    func learned(in group: [IslandWord]) -> Int {
        group.count { entries[$0.spelling] != nil }
    }

    func learned(_ topic: WordTopic) -> Int {
        topic.groups.joined().count { entries[$0.spelling] != nil }
    }

    func due(in topic: WordTopic? = nil, at date: Date) -> [IslandWord] {
        let words = (topic.map { [$0] } ?? WordTopic.allCases).flatMap { $0.groups.joined() }
        return words.compactMap { word -> (IslandWord, Entry)? in
            guard let entry = entries[word.spelling], entry.due <= date else { return nil }
            return (word, entry)
        }.sorted {
            if $0.1.needsHelp != $1.1.needsHelp { return $0.1.needsHelp }
            if $0.1.due != $1.1.due { return $0.1.due < $1.1.due }
            return $0.0.spelling < $1.0.spelling
        }.map(\.0)
    }

    mutating func record(_ result: SpellingRound.Result, at date: Date, calendar: Calendar = .current) {
        let word = result.word.spelling
        let old = entries[word]
        // 当天重玩不提前升级，也不让后来的成功抹掉一次需要复习的记录。
        if result.independent, let old, old.due > date { return }
        var interval = 1
        if result.review, result.independent, let old, old.due <= date {
            interval = old.interval == 1 ? 3 : 7
        }
        let day = calendar.startOfDay(for: date)
        guard let due = calendar.date(byAdding: .day, value: interval, to: day) else { return }
        entries[word] = Entry(due: due, interval: interval, needsHelp: !result.independent)
    }

    mutating func finished(_ round: SpellingRound) {
        guard round.isComplete, let topic = round.topic else { return }
        // 拓展词自选，不改变核心组的推荐进度。
        guard round.group < WordTopic.coreCount else { return }
        nextGroups[topic.rawValue] = (round.group + 1) % WordTopic.coreCount
    }
}

struct SpellingRound: Sendable {
    enum Phase: Sendable { case copy, gap, spell, review }
    struct Task: Sendable {
        let word: IslandWord
        let phase: Phase
        var whole: Bool { phase == .spell || phase == .review }
    }
    struct Result: Sendable {
        let word: IslandWord
        let review: Bool
        let independent: Bool
    }
    enum Action { case letter(Character), backspace, enter, hint }
    enum Feedback { case neutral, correct, retry, delivered }

    let topic: WordTopic?
    let group: Int
    let tasks: [Task]
    let total: Int
    private(set) var index = 0
    private(set) var typed: [Character] = []
    private(set) var hints = 0
    private var revealedPosition: Int?
    private(set) var attempts = 0
    private(set) var message: String?
    private(set) var solved = false
    private(set) var results: [Result] = []
    private(set) var streak = 0
    var current: Task? { tasks.indices.contains(index) ? tasks[index] : nil }
    var isComplete: Bool { index == tasks.count }
    var isBakery: Bool { topic == .food && group == 0 }
    var isOrder: Bool { topic == nil && tasks.allSatisfy { BakeryOrder.contains($0.word) } && returningFriend != nil }
    var kitchenVisible: Bool { isOrder || isBakery }

    var kitchenProgress: (step: String, count: Int, total: Int)? {
        guard kitchenVisible else { return nil }
        if let phase = current?.phase, phase == .copy || phase == .gap {
            let count = tasks.prefix(index).count { $0.phase == phase }
            return (phase == .copy ? "加食材" : "搅一搅", count, tasks.count { $0.phase == phase })
        }
        return (isOrder ? "补齐订单" : "烤饼干", delivered, total)
    }
    let returningFriend: BakeryOrder.Friend?
    var title: String {
        if isBakery { return "海岛面包房" }
        if isOrder { return "回头客订单" }
        return topic.map { "\($0.title) · 第 \(group + 1) 组" } ?? "到期复习"
    }
    var nextGroup: Int? {
        guard let topic, group + 1 != WordTopic.coreCount, group + 1 < topic.groups.count else { return nil }
        return group + 1
    }
    var delivered: Int { results.count }
    var independent: Int { results.count(where: \.independent) }
    var blanksFilled: Bool { typed.count == current?.word.letters.count }
    var assisted: Bool { hints >= 3 || attempts >= 2 }

    init?(topic: WordTopic?, group requested: Int? = nil, history: WordHistory, at date: Date,
          orderOnly: Bool = false) {
        self.topic = topic
        returningFriend = history.bakeryOrder?.friend
        let due = orderOnly ? history.orderDue(at: date) : history.due(in: topic, at: date)
        var deck: [Task] = []
        if let topic {
            let selected = requested ?? history.nextGroup(topic)
            guard topic.groups.indices.contains(selected) else { return nil }
            group = selected
            let words = topic.groups[selected]
            // 到期词先回忆，不在测试它之前展示答案。题组内的旧词只算一次。
            // 面包房只用食谱里的三样材料。其他到期词仍可从单词岛复习。
            let additional = due.filter { !words.contains($0) }.prefix(topic == .food && selected == 0 ? 0 : 2)
            let new = words.filter { !due.contains($0) }
            let old = words.filter { due.contains($0) } + additional
            for phase in [Phase.copy, .gap, .spell] {
                deck += new.map { Task(word: $0, phase: phase) }
            }
            for (offset, word) in old.enumerated() {
                deck.insert(Task(word: word, phase: .review), at: min(deck.count, 2 * offset + 1))
            }
        } else {
            group = 0
            deck = due.prefix(5).map { Task(word: $0, phase: .review) }
        }
        guard !deck.isEmpty else { return nil }
        tasks = deck
        total = deck.count(where: \.whole)
    }

    var highlighted: Character? {
        guard let current, !solved else { return nil }
        let letters = current.word.letters
        switch current.phase {
        case .gap: return hints > 0 || attempts > 0 ? letters[current.word.gap] : nil
        case .copy: return letters[typed.count]
        case .spell, .review:
            guard typed.count < letters.count, revealedPosition == typed.count || assisted else { return nil }
            return letters[typed.count]
        }
    }

    var showsMeaning: Bool {
        (!picturePrompt && current?.phase != .review) || hints > 0 || attempts > 0 || solved
    }

    var picturePrompt: Bool {
        isBakery && current?.phase == .spell
    }

    /// 题面只接收允许展示的字母。整词提交以前不按正确性着色或发声。
    var tiles: [Character?] {
        guard let current else { return [] }
        return current.word.letters.enumerated().map { i, letter in
            switch current.phase {
            case .copy: return letter
            case .gap: return i == current.word.gap && highlighted == nil ? nil : letter
            case .spell, .review:
                if typed.indices.contains(i) { return typed[i] }
                if assisted || i == revealedPosition { return letter }
                return nil
            }
        }
    }

    var sentence: String {
        guard let current else { return "" }
        let text = current.phase == .review ? current.word.review : current.word.example
        let reveal = solved || current.phase == .copy
        return text.replacingOccurrences(of: "_", with: reveal ? current.word.spelling : "______")
    }

    private mutating func next() {
        index += 1
        typed = []
        hints = 0
        revealedPosition = nil
        attempts = 0
        message = nil
        solved = false
    }

    private mutating func retry(_ explanation: String) -> Feedback {
        streak = 0
        message = explanation
        return .retry
    }

    mutating func apply(_ action: Action) -> Feedback {
        guard let current else { return .neutral }
        if solved {
            if case .enter = action { next() }
            return .neutral
        }
        let letters = current.word.letters
        message = nil
        switch action {
        case .hint:
            guard current.phase != .copy else { return .neutral }
            hints = min(3, hints + 1)
            if current.whole && (hints >= 2 || (current.phase == .spell && !picturePrompt)) {
                typed = Array(typed.prefix(whileMatching: letters))
                revealedPosition = typed.count
            }
        case .backspace:
            if current.whole && !typed.isEmpty { typed.removeLast() }
        case .letter(let key):
            guard key.isASCII, key.isLetter else { return .neutral }
            let key = Character(key.uppercased())
            if current.phase == .gap {
                guard key == letters[current.word.gap] else {
                    attempts += 1
                    return retry("看亮起的键，补上缺少的字母")
                }
                next()
                streak += 1
                return .correct
            }
            guard typed.count < letters.count else {
                message = "按回车提交，或用 delete 改一改"
                return .neutral
            }
            if current.phase == .copy || assisted {
                guard letters[typed.count] == key else { return retry("找一找键盘上亮起的字母") }
                typed.append(key)
                if current.phase == .copy && typed.count == letters.count { next() }
                streak += 1
                return .correct
            }
            typed.append(key)
        case .enter:
            guard current.whole else { return .neutral }
            guard typed.count == letters.count else {
                message = "还差 \(letters.count - typed.count) 个字母，填满再按回车"
                return .neutral
            }
            guard typed == letters else {
                attempts += 1
                let prefix = typed.prefix(whileMatching: letters)
                let swapped = letters.count - prefix.count == 2 && typed.suffix(2).reversed().elementsEqual(letters.suffix(2))
                typed = Array(prefix)
                if assisted { return retry("跟着大饼，把剩下的字母打完吧") }
                return retry(swapped ? "最后两个字母换个位置试试" : "从第 \(typed.count + 1) 个字母再试试，点提示可以求助")
            }
            solved = true
            results.append(.init(word: current.word, review: current.phase == .review,
                                 independent: hints == 0 && attempts == 0))
            streak += 1
            return .delivered
        }
        return .neutral
    }
}

private extension Array where Element == Character {
    func prefix(whileMatching answer: [Character]) -> ArraySlice<Character> {
        prefix(zip(self, answer).prefix { $0 == $1 }.count)
    }
}
