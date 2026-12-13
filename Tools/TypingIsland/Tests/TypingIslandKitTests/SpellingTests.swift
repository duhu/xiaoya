import AppKit
import Testing
@testable import TypingIslandKit

@Suite("单词岛拼写和复习")
struct SpellingTests {
    private let today = Date(timeIntervalSinceReferenceDate: 820_000_000)

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: today)!
    }

    private func ready() throws -> SpellingRound {
        var game = try #require(SpellingRound(topic: .home, history: WordHistory(), at: today))
        for key in "CANDLECURTAINSINKDAN" { _ = game.apply(.letter(key)) }
        try #require(game.current?.phase == .spell)
        return game
    }

    @Test("九个主题的 216 词均能从实体键盘拼出，72 组都能完成，提示和复习不泄题")
    func content() throws {
        var history = WordHistory()
        var seen = Set<String>()
        #expect(WordTopic.allCases.count == 9)
        for topic in WordTopic.allCases {
            #expect(topic.groups.count == 8)
            for index in topic.groups.indices {
                if index < WordTopic.coreCount { #expect(history.nextGroup(topic) == index) }
                var game = try #require(SpellingRound(topic: topic, group: index, history: history, at: today))
                #expect((game.nextGroup == nil) == (index == 5 || index == 7))
                #expect(game.group == index)
                #expect(game.tasks.count == 9)
                #expect(game.total == 3)
                var previous = 0.0
                for task in game.tasks {
                    let word = task.word
                    #expect(word.letters.allSatisfy(KeyboardLayout.supports))
                    #expect(word.letters.indices.contains(word.gap))
                    #expect(word.review != word.example)
                    #expect(!word.meaning.isEmpty && !word.part.isEmpty)
                    #expect((2...12).contains(word.letters.count))
                    for sentence in [word.example, word.review] {
                        #expect(sentence.count { $0 == "_" } == 1)
                        #expect(!sentence.lowercased().contains(word.spelling))
                    }
                    switch task.phase {
                    case .copy:
                        seen.insert(word.spelling)
                        for key in word.letters {
                            #expect(game.highlighted == key)
                            #expect(game.apply(.letter(key)) == .correct)
                        }
                    case .gap:
                        #expect(game.highlighted == nil)
                        #expect(game.tiles.count { $0 == nil } == 1)
                        #expect(game.apply(.letter(word.letters[word.gap])) == .correct)
                    case .spell, .review:
                        #expect(game.tiles.allSatisfy { $0 == nil })
                        for key in word.letters {
                            #expect(game.highlighted == nil)
                            #expect(game.apply(.letter(key)) == .neutral)
                        }
                        #expect(game.apply(.enter) == .delivered)
                        #expect(game.sentence.contains(word.spelling))
                        history.record(try #require(game.results.last), at: today)
                        #expect(game.apply(.enter) == .neutral)
                    }
                    let journey = IslandJourney(spelling: game)
                    #expect(journey.fraction >= previous && journey.fraction <= 1)
                    previous = journey.fraction
                    #expect(journey.collected == game.delivered)
                }
                #expect(game.isComplete && game.independent == 3)
                #expect(previous == 1)
                history.finished(game)
            }
            #expect(history.learned(topic) == 24)
        }
        #expect(seen.count == 216)
        #expect(history.due(at: today).isEmpty)
        #expect(history.due(at: day(1)).count == 216)
        let review = try #require(SpellingRound(topic: nil, history: history, at: day(1)))
        #expect(review.total == 5 && !review.showsMeaning)
        #expect(review.tasks.allSatisfy { $0.phase == .review })
    }

    @Test("提交前手滑可以改，提交后不重复送达")
    func corrections() throws {
        var game = try ready()
        for key in "CANX" { #expect(game.apply(.letter(key)) == .neutral) }
        #expect(game.apply(.enter) == .neutral && game.attempts == 0)
        #expect(game.apply(.backspace) == .neutral)
        for key in "DLE" { _ = game.apply(.letter(key)) }
        #expect(game.apply(.enter) == .delivered)
        #expect(game.independent == 1 && game.delivered == 1)
        _ = game.apply(.letter("A"))
        _ = game.apply(.hint)
        _ = game.apply(.enter)
        #expect(game.independent == 1 && game.delivered == 1)
        #expect(game.current?.word.spelling == "curtain")
    }

    @Test("拼错可保留正确前缀，二次卡住切回跟打，提示或改正均不计独立")
    func retry() throws {
        var game = try ready()
        for key in "CANDEL" { _ = game.apply(.letter(key)) }
        #expect(game.apply(.enter) == .retry)
        #expect(game.typed == Array("CAND"))
        #expect(game.message?.contains("换个位置") == true)
        for key in "EX" { _ = game.apply(.letter(key)) }
        #expect(game.apply(.enter) == .retry)
        #expect(game.assisted && game.highlighted == "L")
        #expect(game.apply(.letter("X")) == .retry)
        for key in "LE" { _ = game.apply(.letter(key)) }
        #expect(game.apply(.enter) == .delivered)
        _ = game.apply(.enter)
        _ = game.apply(.hint)
        #expect(game.tiles.compactMap { $0 } == ["C"])
        for key in "CURTAIN" { _ = game.apply(.letter(key)) }
        #expect(game.apply(.enter) == .delivered)
        #expect(game.independent == 0 && game.delivered == 2)
    }

    @Test("复习遵循次日、三天、七天，同日不跳级，优先错词且不重复")
    func schedule() throws {
        var history = WordHistory()
        let words = WordTopic.home.groups[0]
        for word in words {
            let first = SpellingRound.Result(word: word, review: false, independent: word != words.last)
            history.record(first, at: today)
            history.record(.init(word: word, review: false, independent: true), at: today)
        }
        #expect(history.due(at: today).isEmpty)
        #expect(history.due(at: day(1)).first == words.last)
        var game = try #require(SpellingRound(topic: nil, history: history, at: day(1)))
        #expect(game.highlighted == nil && !game.showsMeaning)
        _ = game.apply(.hint)
        #expect(game.showsMeaning && game.highlighted == nil)
        _ = game.apply(.hint)
        #expect(game.highlighted == "S")
        let added = try #require(SpellingRound(topic: .home, history: history, at: day(1)))
        #expect(added.total == 5 && added.tasks.count == 11)
        #expect(added.tasks.filter { $0.phase == .review }.first?.word == words.last)
        let mixed = try #require(SpellingRound(topic: .home, group: 0, history: history, at: day(1)))
        #expect(mixed.tasks.count == 3 && mixed.tasks.allSatisfy { $0.phase == .review })
        let correct = SpellingRound.Result(word: words[0], review: true, independent: true)
        history.record(correct, at: day(1))
        history.record(correct, at: day(1))
        #expect(!history.due(at: day(3)).contains(words[0]))
        #expect(history.due(at: day(4)).contains(words[0]))
        history.record(correct, at: day(4))
        #expect(!history.due(at: day(10)).contains(words[0]))
        #expect(history.due(at: day(11)).contains(words[0]))
    }

    @Test("兼容十二词试玩进度，拓展组不打断核心组，越界不出题")
    func migration() throws {
        var history = WordHistory()
        for word in WordTopic.home.groups.prefix(2).joined() {
            history.record(.init(word: word, review: false, independent: true), at: today)
        }
        let loaded = try JSONDecoder().decode(WordHistory.self, from: JSONEncoder().encode(history))
        #expect(loaded.nextGroup(.home) == 2)
        #expect(loaded.learned(.home) == 6)
        #expect(loaded.nextGroup(.tech) == 0)
        #expect(SpellingRound(topic: .home, group: 8, history: loaded, at: today) == nil)
        #expect(SpellingRound(topic: .home, group: -1, history: loaded, at: today) == nil)
        #expect(SpellingRound(topic: nil, history: loaded, at: today) == nil)
        let extra = try #require(SpellingRound(topic: .home, group: 6, history: loaded, at: today))
        #expect(extra.nextGroup == 7)
    }

    @MainActor
    @Test("实体回车和退格、暂停、复习持久化与原八关相互隔离")
    func keyboard() throws {
        let name = "TypingIsland.WordTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let s = IslandSession(defaults: defaults)
        s.sound = false
        s.press("F")
        let original = defaults.data(forKey: "typingIsland.history")
        let oldStars = s.stars
        s.startWords(.home)
        try #require(s.spelling != nil)
        for key in "CANDLECURTAINSINKDAN" { s.press(key) }
        #expect(s.litKey == nil && s.pendingHint == nil)
        let pose = s.motionInput(now: Date(), celebrating: false, reduced: false)
        #expect(pose.gazeX == 0 && pose.gazeY == 0)
        func event(_ code: UInt16, repeatKey: Bool = false) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                          timestamp: 0, windowNumber: 0, context: nil, characters: "",
                                          charactersIgnoringModifiers: "", isARepeat: repeatKey, keyCode: code))
        }
        s.press("Q")
        #expect(s.handle(try event(51)))
        #expect(s.spelling?.typed.isEmpty == true)
        s.togglePause()
        s.press("Z")
        #expect(s.handle(try event(36)))
        #expect(s.panel == nil && s.spelling?.typed.isEmpty == true)
        for text in ["CANDLE", "CURTAIN", "SINK"] {
            for key in text { s.press(key) }
            #expect(s.handle(try event(36, repeatKey: true)))
            #expect(s.spelling?.solved == false)
            #expect(s.handle(try event(36)))
            #expect(s.spelling?.solved == true)
            #expect(s.handle(try event(76)))
        }
        #expect(s.complete && s.panel == .finish)
        #expect(s.spelling?.independent == 3)
        #expect(s.round.hits == 1 && s.stars == oldStars)
        #expect(defaults.data(forKey: "typingIsland.history") == original)
        let restored = IslandSession(defaults: defaults)
        #expect(restored.words.learned(.home) == 3)
        #expect(restored.words.nextGroup(.home) == 1)
        #expect(restored.words.nextGroup(.tech) == 0)
        s.openLevel(0)
        #expect(s.spelling == nil && s.round.hits == 1 && s.round.target == "J")
    }
}
