import Foundation
import Testing
@testable import TypingIslandKit

@Suite("小芽键盘岛")
struct PracticeTests {
    @Test("实体键盘按美式布局映射，忽略功能键和小键盘")
    func physicalKeys() {
        let rows: [([UInt16], String)] = [
            ([18, 19, 20, 21, 23, 22, 26, 28, 25, 29], "1234567890"),
            ([12, 13, 14, 15, 17, 16, 32, 34, 31, 35], "QWERTYUIOP"),
            ([0, 1, 2, 3, 5, 4, 38, 40, 37, 41], "ASDFGHJKL;"),
            ([6, 7, 8, 9, 11, 45, 46], "ZXCVBNM"),
            ([49], " ")
        ]
        for (codes, labels) in rows {
            #expect(codes.compactMap { KeyboardLayout.key(for: $0) } == Array(labels))
        }
        for code: UInt16 in [36, 48, 51, 53, 82, 83, 123] {
            #expect(KeyboardLayout.key(for: code) == nil)
        }
    }

    @Test("十指分区和空格的拇指提示")
    func fingering() {
        let groups: [Finger: String] = [
            .leftPinky: "1QAZ", .leftRing: "2WSX", .leftMiddle: "3EDC", .leftIndex: "45RTFGVB",
            .rightIndex: "67YUHJNM", .rightMiddle: "8IK", .rightRing: "9OL", .rightPinky: "0P;",
            .rightThumb: " "
        ]
        for (finger, letters) in groups {
            for letter in letters {
                #expect(KeyboardLayout.finger(for: letter) == finger)
            }
        }
        #expect(Set(Finger.allCases.map(\.title)).count == 10)
    }

    @Test("练习从 F、J 开始，覆盖字母、数字和空格，拼音按无声调拼写")
    func curriculum() throws {
        #expect(Set(Lesson.all.map(\.id)).count == 8)
        let first = try #require(Lesson.all.first)
        #expect(first.prompts.first?.keys == Array("FJFJ"))
        #expect(Set(first.prompts.flatMap(\.keys)) == Set("FJ "))
        let allKeys = Lesson.all.flatMap(\.prompts).flatMap(\.keys)
        #expect(Set(allKeys) == Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789; "))

        let pinyin = try #require(Lesson.all.first { $0.id == "pinyin" })
        for prompt in pinyin.prompts {
            #expect(prompt.hint.contains(" · "))
            #expect(prompt.keys.allSatisfy { $0.isASCII && $0.isUppercase })
        }
        #expect(pinyin.prompts.contains(Prompt("XIAONIAO", hint: "小鸟 · xiǎo niǎo")))
    }

    @Test("综合关每轮随机题都完整覆盖字母和数字")
    func voyage() {
        for _ in 0..<10 {
            let groups = Lesson.voyage().replayed().prompts.filter { $0.hint.isEmpty }
            let keys = groups.flatMap(\.keys).filter { $0 != " " }
            #expect(keys.sorted() == "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".sorted())
            #expect(groups.allSatisfy { $0.keys.count == 7 && $0.keys[3] == " " })
        }
    }

    @Test("重玩保留首关和每行的第一组示范，其余组换序不丢键位或空格")
    func replayDrills() {
        #expect(Lesson.all[0].replayed() == Lesson.all[0])
        for lesson in Lesson.all[1...4] {
            var previous = lesson
            for _ in 0..<12 {
                let replay = previous.replayed()
                #expect(replay.id == lesson.id)
                #expect(replay.prompts.first == lesson.prompts.first)
                #expect(replay.prompts != previous.prompts)
                let keys = replay.prompts.flatMap(\.keys)
                #expect(keys.sorted() == lesson.prompts.flatMap(\.keys).sorted())
                #expect(zip(keys, keys.dropFirst()).allSatisfy { $0 != $1 })
                #expect(replay.prompts.allSatisfy { (1...8).contains($0.keys.count) })
                previous = replay
            }
        }
    }

    @Test("英文和拼音重玩换词，保留字母覆盖，提示与实际按键一致", arguments: Lesson.all[5...6])
    func replayWords(lesson: Lesson) throws {
        let english = lesson.id == "words"
        var previous = lesson
        for _ in 0..<12 {
            let replay = previous.replayed()
            #expect(replay.id == lesson.id)
            #expect(replay.prompts.count == lesson.prompts.count)
            let hints = Set(replay.prompts.map(\.hint))
            #expect(hints != Set(previous.prompts.map(\.hint)))
            #expect(hints != Set(lesson.prompts.map(\.hint)))
            #expect(Set(lesson.prompts.flatMap(\.keys)).isSubset(of: Set(replay.prompts.flatMap(\.keys))))
            for (index, prompt) in replay.prompts.enumerated() {
                #expect((1...8).contains(prompt.keys.count))
                let parts = prompt.hint.components(separatedBy: " · ")
                try #require(parts.count == 2)
                let plain = parts[1].folding(options: .diacriticInsensitive, locale: nil)
                #expect((parts[1] == plain) == english)
                let space = english && index != replay.prompts.count - 1 ? " " : ""
                #expect(prompt.keys == Array(plain.filter { $0 != " " }.uppercased() + space))
            }
            previous = replay
        }
    }

    @Test("每组逐键推进，完成后冻结得分", arguments: Lesson.all)
    func complete(lesson: Lesson) {
        var round = PracticeRound(lesson: lesson)
        #expect(round.total > 0)
        #expect(round.stars == 0)
        for prompt in lesson.prompts {
            #expect((1...8).contains(prompt.keys.count))
            for (index, key) in prompt.keys.enumerated() {
                #expect(round.current == prompt)
                #expect(round.position == index)
                #expect(round.target == key)
                let accepted = round.press(key)
                #expect(accepted)
            }
        }
        #expect(round.isComplete)
        #expect(round.current == nil)
        #expect(round.target == nil)
        let accepted = round.press("F")
        #expect(!accepted)
        #expect(round.hits == round.total)
        #expect(round.bestStreak == round.total)
        #expect(round.mistakes == 0)
        #expect(round.accuracy == 100)
        #expect(round.stars == 3)
        #expect(round.reviewLesson() == nil)
    }

    @Test("按错不跳过，不支持的按键不扣分，针对易错目标键复习")
    func mistakesAndReview() throws {
        let lesson = try #require(Lesson.all.first)
        var round = PracticeRound(lesson: lesson)
        round.press("F")
        round.press("J")
        round.press("\n")
        #expect(round.streak == 2)
        #expect(round.mistakes == 0)
        for wrong: Character in ["D", "G"] {
            let accepted = round.press(wrong)
            #expect(!accepted)
            #expect(round.position == 2)
            #expect(round.target == "F")
            #expect(round.hits == 2)
            #expect(round.streak == 0)
            #expect(round.bestStreak == 2)
        }
        #expect(round.accuracy == 50)
        #expect(round.missedKeys == ["F"])
        #expect(round.reviewLesson() == nil)
        round.press("F")
        round.press("K")
        for key in lesson.prompts.flatMap(\.keys).dropFirst(3) {
            round.press(key)
        }
        #expect(round.accuracy == 80)
        #expect(round.stars == 2)
        #expect(round.missedKeys == ["F", "J"])
        let review = try #require(round.reviewLesson())
        #expect(review.id == "review")
        #expect(review.prompts.flatMap(\.keys) == Array("FJFJFJ"))
        complete(lesson: review)
    }

    @Test("多次重试仍可通关，只有一个易错键时穿插另一个定位键")
    func gentleRetry() throws {
        let lesson = try #require(Lesson.all.first)
        var round = PracticeRound(lesson: lesson)
        for _ in 0..<20 { round.press("D") }
        for key in lesson.prompts.flatMap(\.keys) { round.press(key) }
        #expect(round.stars == 1)
        let review = try #require(round.reviewLesson())
        #expect(review.prompts.flatMap(\.keys) == Array("FJF"))
    }

    @Test("错过整排键位时只练前六个不同目标，每个目标都要重新定位")
    func reviewGroups() throws {
        let lesson = try #require(Lesson.all.first { $0.id == "home" })
        var round = PracticeRound(lesson: lesson)
        for key in lesson.prompts.flatMap(\.keys) {
            round.press("Q")
            round.press(key)
        }
        let review = try #require(round.reviewLesson())
        #expect(review.prompts.count == 6)
        #expect(review.prompts.compactMap { $0.keys.first } == Array(round.missedKeys.prefix(6)))
        for prompt in review.prompts {
            #expect(prompt.keys.count == 3)
            #expect(prompt.keys.first == prompt.keys.last)
        }
        let keys = review.prompts.flatMap(\.keys)
        #expect(zip(keys, keys.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test("跨局复习过滤无效键和重复项，保留传入顺序，兼容空格和分号")
    func savedReview() throws {
        #expect(Lesson.review(for: []) == nil)
        #expect(Lesson.review(for: Array("汉字\n!")) == nil)
        let review = try #require(Lesson.review(for: Array("!J  J;;0F8QZ")))
        #expect(review.id == "review")
        #expect(review.prompts.compactMap { $0.keys.first } == Array("J ;0F8"))
        let keys = review.prompts.flatMap(\.keys)
        #expect(zip(keys, keys.dropFirst()).allSatisfy { $0 != $1 })
        #expect(review.replayed() == review)
        complete(lesson: review)
    }

    @Test("易错目标先回到同手的食指定位键，F 和 J 则交替练习")
    func reviewAnchors() throws {
        let review = try #require(Lesson.review(for: Array("QPFJ 7")))
        #expect(review.prompts.map { String($0.keys) } == ["QFQ", "PJP", "FJF", "JFJ", " J ", "7J7"])
    }

    @Test("同日反复求助的目标轮流复练，跨启动保留次序，只差一次命中的键也能轮到")
    func assistedRotation() throws {
        var history = KeyPracticeHistory()
        let date = Date(timeIntervalSinceReferenceDate: 0)
        let first = Array("QWEASD")
        let second = Array(" 01234")
        for key in first + second { history.record(key, outcome: .assisted, at: date) }
        #expect(history.practiceKeys(at: date) == first)

        for key in first { history.record(key, outcome: .assisted, at: date) }
        history = try JSONDecoder().decode(KeyPracticeHistory.self, from: JSONEncoder().encode(history))
        #expect(history.practiceKeys(at: date) == second)
        for key in second { history.record(key, outcome: .assisted, at: date) }
        #expect(history.practiceKeys(at: date) == first)

        history.record("Q", outcome: .independent, at: date)
        #expect(!history.practiceKeys(at: date).contains("Q"))
        for key in (first + second).dropFirst() { history.record(key, outcome: .assisted, at: date) }
        #expect(history.practiceKeys(at: date).first == "Q")
        history.record("Q", outcome: .independent, at: date)
        #expect(!history.practiceKeys(at: date).contains("Q"))
    }

    @Test("旧存档可直接复练，困难键优先于普通到期键")
    func legacyHistory() throws {
        let data = Data("""
        {"entries":{
          "F":{"remaining":0,"struggled":false,"independent":0,"interval":1,"due":0},
          "Q":{"remaining":2,"struggled":true,"independent":0,"interval":1,"due":86400}
        }}
        """.utf8)
        var history = try JSONDecoder().decode(KeyPracticeHistory.self, from: data)
        let date = Date(timeIntervalSinceReferenceDate: 0)
        #expect(history.practiceKeys(at: date) == ["Q", "F"])
        for _ in 0..<2 { history.record("Q", outcome: .independent, at: date) }
        #expect(history.practiceKeys(at: date) == ["F"])
    }

    @Test("时区切换后已到期的键练对即移出，下一次复习按新时区安排")
    func timeZoneChange() throws {
        var shanghai = Calendar(identifier: .gregorian)
        shanghai.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let start = try #require(shanghai.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10)))
        let due = try #require(tokyo.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 1)))
        let next = try #require(tokyo.date(from: DateComponents(year: 2026, month: 12, day: 16)))

        var history = KeyPracticeHistory()
        history.record("F", outcome: .demonstration, at: start, calendar: shanghai)
        #expect(history.practiceKeys(at: due.addingTimeInterval(-1)).isEmpty)
        #expect(history.practiceKeys(at: due) == ["F"])
        history.record("F", outcome: .independent, at: due, calendar: tokyo)
        #expect(history.practiceKeys(at: due).isEmpty)
        #expect(history.practiceKeys(at: next.addingTimeInterval(-1)).isEmpty)
        #expect(history.practiceKeys(at: next) == ["F"])
    }
}
