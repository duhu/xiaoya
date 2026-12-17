import AppKit
import Testing
@testable import TypingIslandKit

@Suite("海岛面包房")
@MainActor
struct BakeryTests {
    private let today = Date(timeIntervalSinceReferenceDate: 820_000_000)
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: today)! }

    private func key(_ code: UInt16, repeated: Bool = false) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                      timestamp: 0, windowNumber: 0, context: nil, characters: "",
                                      charactersIgnoringModifiers: "", isARepeat: repeated, keyCode: code))
    }

    @Test("食谱、图集和旧存档兼容")
    func resources() throws {
        let atlas = try #require(IslandArt.image(named: "Bakery"))
        #expect(atlas.width == 1536 && atlas.height == 1536)
        #expect(BakeryArt.allCases.count == 9)
        #expect(WordTopic.food.groups[0].map(\.spelling) == BakeryOrder.ingredients)
        let json = Data(#"{"entries":{"flour":{"due":1,"interval":1,"needsHelp":false}},"nextGroups":{}}"#.utf8)
        let history = try JSONDecoder().decode(WordHistory.self, from: json)
        #expect(history.bakeryOrder == nil && history.learned(.food) == 1)
        #expect(history.orderDue(at: today).isEmpty)
    }

    @Test("选形状、快速打字、暂停、求助、送出与次日订单", arguments: [false, true])
    func party(round: Bool) throws {
        let name = "TypingIsland.BakeryTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let s = IslandSession(defaults: defaults)
        s.sound = false
        s.panel = .cutters
        #expect(s.handle(try key(53)))
        #expect(s.panel == .wordMap)
        s.panel = .cutters
        let number: UInt16 = round ? 19 : 18
        #expect(s.handle(try key(number, repeated: true)))
        #expect(s.spelling == nil)
        #expect(s.handle(try key(number)))
        let expected = BakeryOrder(shape: round ? .round : .star, friend: round ? .turtle : .kitten)
        #expect(s.biscuit == expected.shape)
        #expect(s.spelling?.kitchenProgress?.step == "加食材")
        func type(_ text: String) {
            for c in text { s.wordAction(.letter(c), at: today) }
        }
        s.togglePause()
        type("flour")
        #expect(s.pour == nil)
        s.togglePause()
        type("flour")
        #expect(s.pour?.ingredient == "flour" && s.spelling?.kitchenProgress?.count == 1)
        type("sugarbutter")
        #expect(s.pour?.ingredient == "butter")
        #expect(s.spelling?.kitchenProgress?.step == "搅一搅")
        type("uu")
        #expect(s.stirred == today && s.spelling?.kitchenProgress?.count == 2)
        type("t")
        #expect(s.spelling?.kitchenProgress?.step == "烤饼干")
        #expect(s.spelling?.showsMeaning == false)
        s.askForHelp()
        #expect(s.spelling?.showsMeaning == true && s.litKey == nil)
        s.askForHelp()
        #expect(s.litKey == "F")
        for word in BakeryOrder.ingredients {
            type(word)
            s.wordAction(.enter, at: today)
            try #require(s.spelling?.solved == true)
            s.wordAction(.enter, at: today)
        }
        #expect(s.spelling?.independent == 2 && s.complete)
        s.finishCelebration(for: s.sequence)
        #expect(s.choosingFriend)
        #expect(s.handle(try key(36)))
        #expect(s.choosingFriend)
        #expect(s.handle(try key(number)))
        #expect(s.gift == expected && !s.choosingFriend)
        s.giveBiscuit(to: round ? .kitten : .turtle)
        let restored = IslandSession(defaults: defaults)
        #expect(restored.words.bakeryOrder == expected)
        #expect(restored.words.orderDue(at: today).isEmpty)
        restored.startWords(nil, at: today, orderOnly: true)
        #expect(restored.spelling == nil)
        restored.startWords(nil, at: tomorrow, orderOnly: true)
        let game = try #require(restored.spelling)
        #expect(game.isOrder && game.tasks.count == 3)
        #expect(game.returningFriend == expected.friend && restored.biscuit == expected.shape)
        #expect(game.current?.word.spelling == "flour" && !game.showsMeaning)
        #expect(game.sentence == "The baker weighs the white ______.")
        for task in game.tasks {
            for c in task.word.letters { restored.wordAction(.letter(c), at: tomorrow) }
            restored.wordAction(.enter, at: tomorrow)
            restored.wordAction(.enter, at: tomorrow)
        }
        restored.finishCelebration(for: restored.sequence)
        #expect(restored.complete && !restored.choosingFriend)
        #expect(restored.words.orderDue(at: tomorrow).isEmpty)
        #expect(restored.stars.isEmpty && defaults.data(forKey: "typingIsland.history") == nil)
    }

    @Test("订单只复习到期食材，其他组和普通复习保留原规则")
    func order() throws {
        var history = WordHistory()
        history.bakeryOrder = .init(shape: .round, friend: .turtle)
        for word in [WordTopic.food.groups[0][1], WordTopic.food.groups[1][0], WordTopic.tech.groups[0][0]] {
            history.record(.init(word: word, review: false, independent: false), at: today)
        }
        let order = try #require(SpellingRound(topic: nil, history: history, at: tomorrow, orderOnly: true))
        #expect(order.total == 1 && order.current?.word.spelling == "sugar")
        let mixed = try #require(SpellingRound(topic: nil, history: history, at: tomorrow))
        #expect(mixed.total == 3 && !mixed.kitchenVisible)
        let bake = try #require(SpellingRound(topic: .food, group: 0, history: history, at: tomorrow))
        #expect(bake.total == 3 && bake.tasks.count == 7 && bake.isBakery)
        let other = try #require(SpellingRound(topic: .food, group: 1, history: history, at: tomorrow))
        #expect(other.total == 4 && !other.kitchenVisible)
    }
}
