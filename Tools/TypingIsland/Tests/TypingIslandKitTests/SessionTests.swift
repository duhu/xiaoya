import AppKit
import Testing
@testable import TypingIslandKit

@MainActor
@Suite("练习窗口交互")
struct SessionTests {
    @Test("独立框架能解码海岛和透明大饼图像")
    func art() throws {
        let island = try #require(IslandArt.image(named: "Island"))
        let dabing = try #require(IslandArt.image(named: "Dabing"))
        #expect(island.width > island.height)
        #expect(dabing.alphaInfo != .none)
        for name in ["Voyage", "Loot", "Lagoon"] {
            let image = try #require(IslandArt.image(named: name))
            if name != "Lagoon" { #expect(image.alphaInfo != .none) }
        }
        #expect(Set(Lesson.all.indices.map { AdventureSprite.reward(for: $0) }).count == 8)
    }

    @Test("抚摸唤醒休息中的大饼，不改变题目与得分")
    func pet() throws {
        try withSession { session, _ in
            let date = session.lastInput.addingTimeInterval(33)
            let idle = session.motionInput(now: date, celebrating: false, reduced: false)
            #expect(idle.idle >= DabingMotion.sleepDelay)
            #expect(idle.correct == nil)
            session.pet(at: date)
            #expect(session.wokeAt == date)
            let wake = session.motionInput(now: date.addingTimeInterval(0.25), celebrating: false, reduced: false)
            #expect(wake.petAge == 0.25 && wake.wakeAge == 0.25 && wake.idle == 0.25)
            #expect(wake.correct == nil)
            #expect(session.round.hits == 0)
            #expect(session.round.mistakes == 0)
            #expect(session.round.target == "F")
            session.togglePause()
            session.pet(at: date.addingTimeInterval(2))
            #expect(session.lastPet == date)
        }
    }

    @Test("新键跟随高亮，独立找键时不泄露答案，快速改正后回到正常反馈")
    func motionFeedback() throws {
        try withSession { session, _ in
            @MainActor func input() -> DabingMotion.Input {
                session.motionInput(now: session.lastInput, celebrating: false, reduced: false)
            }
            let first = input()
            #expect(first.correct == nil && first.gazeX < 0 && first.gazeY < 0)
            session.press("F")
            let next = input()
            #expect(next.correct == true && next.streak == 1 && next.gazeX > 0)
            session.press("J")
            #expect(input().gazeX == 0 && input().gazeY == 0)
            session.revealHint(for: try #require(session.pendingHint))
            #expect(input().gazeX == first.gazeX)
            session.guided = false
            #expect(input().gazeX == 0 && input().gazeY == 0)
            session.press("D")
            let miss = input()
            #expect(miss.correct == false && miss.gazeX == first.gazeX)
            session.press("F")
            let correction = input()
            #expect(correction.correct == true && correction.streak == 1 && correction.keyAge == 0)
            #expect(correction.gazeX == 0)
            session.askForHelp()
            #expect(input().gazeX == next.gazeX)
            session.start(session.round.lesson)
            #expect(input().correct == nil)
        }
    }

    @Test("以云朵中心跟随鼠标，静止后渐回键盘，不影响练习或睡眠计时")
    func pointerTracking() throws {
        try withSession { session, _ in
            let start = session.lastInput
            @MainActor func input(_ elapsed: Double, reduced: Bool = false) -> DabingMotion.Input {
                session.motionInput(now: start.addingTimeInterval(elapsed), celebrating: false, reduced: reduced)
            }
            let keyboard = input(0)
            session.petFrame = CGRect(x: 130, y: 20, width: 160, height: 160)
            let corner = CGPoint(x: 290, y: 20)
            session.trackPointer(corner, at: start)
            let moved = input(0.1)
            #expect(moved.gazeX > 0.5 && moved.gazeY > 0.5)
            #expect(input(0.1, reduced: true).gazeX == keyboard.gazeX)
            session.trackPointer(corner, at: start.addingTimeInterval(0.7))
            let settling = input(0.85)
            #expect(settling.gazeX < moved.gazeX && settling.gazeX > keyboard.gazeX)
            #expect(input(1.3).gazeX == keyboard.gazeX)
            session.trackPointer(CGPoint(x: 40, y: 200), at: start.addingTimeInterval(2))
            #expect(input(2).gazeX < -0.5 && input(2).gazeY < -0.5)
            session.trackPointer(nil)
            #expect(input(2).gazeX == keyboard.gazeX)
            #expect(input(33).idle == 33)
            #expect(session.round.hits == 0 && session.round.mistakes == 0)
        }
    }

    private func withSession(_ check: (IslandSession, UserDefaults) throws -> Void) throws {
        let suite = "cn.pang.typingIsland.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = IslandSession(defaults: defaults)
        session.sound = false
        try check(session, defaults)
    }

    @Test("键盘的 5 行宽度一致，所有练习键都有且仅有一个对应的键帽")
    func layout() {
        let rows = IslandKeyboard.rows
        #expect(rows.count == 5)
        for row in rows { #expect(row.map(\.width).reduce(0, +) == 15) }
        let displayed = rows.flatMap { $0.compactMap(\.key) }
        let gaze = KeyboardLayout.gazeTargets(rows: rows.map { row in row.map { ($0.key, Double($0.width)) } })
        for key in Set(Lesson.all.flatMap(\.prompts).flatMap(\.keys)) {
            #expect(displayed.filter { $0 == key }.count == 1)
            #expect(gaze[key] != nil)
        }
        let ys = "1QAZ ".compactMap { gaze[$0]?.y }
        #expect(zip(ys, ys.dropFirst()).allSatisfy { $0 > $1 })
        #expect(gaze.values.allSatisfy { (-1...1).contains($0.x) && (-1...0).contains($0.y) })
    }

    @Test("只按键码判断，长按不连发，系统快捷键不截获，暂停期间不计分")
    func events() throws {
        try withSession { session, _ in
            func event(_ code: UInt16, flags: NSEvent.ModifierFlags = [], repeated: Bool = false) throws -> NSEvent {
                try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                             timestamp: 0, windowNumber: 0, context: nil, characters: "无",
                                             charactersIgnoringModifiers: "无", isARepeat: repeated, keyCode: code))
            }
            for flags: NSEvent.ModifierFlags in [.command, .control, .option] {
                let modified = try event(3, flags: flags)
                #expect(!session.handle(modified))
            }
            let f = try event(3)
            let esc = try event(53)
            #expect(session.handle(esc))
            #expect(!session.handle(f))
            #expect(session.round.hits == 0)
            #expect(session.handle(esc))
            #expect(session.handle(f))
            let held = try event(3, repeated: true)
            #expect(session.handle(held))
            #expect(session.round.hits == 1)
            #expect(session.round.mistakes == 0)
        }
    }

    @Test("出错后重新提示，复习不覆盖关卡成绩，关闭后保留最佳成绩和关卡")
    func review() throws {
        try withSession { session, defaults in
            session.guided = false
            #expect(!session.showHint)
            let first = session.round.lesson
            session.press("D")
            #expect(session.showHint)
            for key in first.prompts.flatMap(\.keys) { session.press(key) }
            #expect(session.panel == .finish)
            #expect(session.stars[first.id] == 2)
            let review = try #require(session.round.reviewLesson())
            session.start(review)
            for key in review.prompts.flatMap(\.keys) { session.press(key) }
            #expect(session.stars == [first.id: 2])
            session.advance()
            let restored = IslandSession(defaults: defaults)
            #expect(restored.level == 1)
            #expect(restored.stars == [first.id: 2])
            #expect(!restored.guided)
            #expect(!restored.sound)
        }
    }

    @Test("演示不计入独立找键，延时提示、重试和手动求助不计为独立命中")
    func guidance() throws {
        try withSession { session, _ in
            for key in "FJ" {
                #expect(session.showHint)
                #expect(session.pendingHint == nil)
                session.press(key)
            }
            #expect(session.independentAttempts == 0)
            #expect(!session.showHint)
            let old = try #require(session.pendingHint)
            session.press("F")
            session.revealHint(for: old)
            #expect(!session.showHint)
            let request = try #require(session.pendingHint)
            session.togglePause()
            session.revealHint(for: request)
            #expect(!session.showHint)
            session.togglePause()
            session.revealHint(for: request)
            #expect(session.showHint)
            session.press("J")
            #expect(session.practiceKeys == ["J"])
            session.press("D")
            session.press("D")
            #expect(session.showHint)
            session.press("F")
            #expect(session.independentAttempts == 3)
            #expect(session.independentHits == 1)
            session.press(" ")
            session.askForHelp()
            #expect(session.showHint)
            session.guided = false
            #expect(!session.showHint)
            session.press("J")
            #expect(session.independentAttempts == 4)
            #expect(session.independentHits == 1)
            #expect(session.round.mistakes == 2)
        }
    }

    @Test("从地图复练易错键后还原未完成的关卡与统计，保留已显示过的提示")
    func detour() throws {
        try withSession { session, _ in
            for key in "FJF" { session.press(key) }
            session.press("K")
            session.panel = .map
            session.practiceWeakKeys()
            #expect(session.round.lesson.id == "review")
            #expect(session.round.current?.keys == Array("JFJ"))
            #expect(session.nextTitle == "继续闯关")
            for key in "JFJ" { session.press(key) }
            #expect(session.panel == .finish)
            #expect(session.practiceKeys.isEmpty)
            session.advance()
            #expect(session.panel == nil)
            #expect(session.round.lesson.id == "anchors")
            #expect(session.round.hits == 3)
            #expect(session.round.mistakes == 1)
            #expect(session.round.target == "J")
            #expect(session.wrong == nil)
            #expect(session.showHint)
            session.press("J")
            #expect(session.independentHits == 1)
            #expect(session.independentAttempts == 2)
            #expect(session.stars.isEmpty)
        }
    }

    @Test("通过地图点原关也会继续练习，既不丢进度也不重复计算首次尝试", arguments: [false, true])
    func resumeFromMap(completeReview: Bool) throws {
        try withSession { session, _ in
            session.select(3)
            for key in "ZXCVBNM" { session.press(key) }
            let target = try #require(session.round.target)
            session.press("A")
            let attempts = session.independentAttempts
            let hits = session.independentHits
            let total = session.round.total
            session.panel = .map
            session.practiceWeakKeys()
            #expect(session.round.lesson.id == "review")
            if completeReview {
                for key in session.round.lesson.prompts.flatMap(\.keys) { session.press(key) }
                #expect(session.round.isComplete)
            }
            session.panel = .map
            #expect(session.canResume(3))
            #expect(!session.canResume(0))
            session.openLevel(3)
            #expect(session.panel == nil)
            #expect(session.round.hits == 7)
            #expect(session.round.total == total)
            #expect(session.round.target == target)
            #expect(session.round.mistakes == 1)
            #expect(session.wrong == nil)
            #expect(session.showHint)
            session.press(target)
            #expect(session.round.hits == 8)
            #expect(session.independentAttempts == attempts)
            #expect(session.independentHits == hits)
        }
    }

    @Test("庆祝时回车和 Esc 不跳关，结算出现后回车才能前进")
    func celebration() throws {
        try withSession { session, _ in
            let returnKey = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: 36))
            let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: 53))
            for key in session.round.lesson.prompts.flatMap(\.keys) { session.press(key) }
            let ticket = session.sequence
            let motion = session.motionInput(now: session.lastInput, celebrating: false, reduced: false)
            #expect(motion.celebrating && motion.correct == true)
            #expect(!session.resultsVisible)
            #expect(session.handle(returnKey))
            #expect(session.handle(escape))
            #expect(session.panel == .finish)
            #expect(session.level == 0)
            session.finishCelebration(for: ticket)
            #expect(session.resultsVisible)
            #expect(session.handle(returnKey))
            #expect(session.panel == nil)
            #expect(session.level == 1)
            session.finishCelebration(for: ticket)
            #expect(!session.resultsVisible)
        }
    }

    @Test("从地图重玩或重新启动时，英文和拼音不会沿用上一套词", arguments: [5, 6])
    func nextWordSet(level: Int) throws {
        try withSession { session, defaults in
            session.select(level)
            for key in session.round.lesson.prompts.flatMap(\.keys) { session.press(key) }
            #expect(session.stars.count == 1)
            var previous = Set(session.round.lesson.prompts.map(\.hint))
            for _ in 0..<20 {
                session.panel = .map
                session.openLevel(level)
                let current = Set(session.round.lesson.prompts.map(\.hint))
                #expect(current != previous)
                for key in session.round.lesson.prompts.flatMap(\.keys) { session.press(key) }
                previous = current
            }
            let restored = IslandSession(defaults: defaults)
            #expect(Set(restored.round.lesson.prompts.map(\.hint)) != previous)
        }
    }

    @Test("只保存找错的目标键，跨启动混入下一轮完整题组，重开不会重复叠加")
    func interleaved() throws {
        try withSession { session, defaults in
            session.select(2)
            session.press("W")
            session.press("Q")
            session.select(5)
            let restored = IslandSession(defaults: defaults)
            #expect(restored.level == 5)
            #expect(restored.practiceKeys == ["Q"])
            for _ in 0..<3 {
                let prompts = restored.round.lesson.prompts
                #expect(prompts[1].keys == Array("QFQ"))
                #expect(prompts.filter { !$0.isPractice } == Lesson.all[5].prompts)
                #expect(prompts.count == Lesson.all[5].prompts.count + 1)
                restored.start(restored.round.lesson)
            }
            for key in restored.round.lesson.prompts.flatMap(\.keys) { restored.press(key) }
            #expect(restored.practiceKeys.isEmpty)
            #expect(restored.round.stars == 3)
            let earned = restored.stars
            var previous = restored.round.lesson
            for _ in 0..<8 {
                restored.start(previous)
                #expect(restored.round.lesson.prompts.filter(\.isPractice).isEmpty)
                #expect(Set(previous.prompts.map(\.hint)) != Set(restored.round.lesson.prompts.map(\.hint)))
                previous = restored.round.lesson
            }
            #expect(restored.stars == earned)
        }
    }

    @Test("纯示范也能通关，独立成绩仍然分开计算，所有收藏跨启动保留")
    func collection() throws {
        try withSession { session, defaults in
            for level in Lesson.all.indices {
                session.select(level)
                for key in session.round.lesson.prompts.flatMap(\.keys) {
                    session.askForHelp()
                    session.press(key)
                }
                #expect(session.panel == .finish)
                #expect(session.round.accuracy == 100)
                #expect(session.independentHits == 0)
                #expect(session.independentAttempts > 0)
            }
            let restored = IslandSession(defaults: defaults)
            #expect(restored.stars.count == 8)
            #expect(restored.stars.values.allSatisfy { $0 == 3 })
            #expect(restored.practiceKeys.count == 6)
            #expect(restored.round.lesson.prompts.filter(\.isPractice).count == 2)
        }
    }

    @Test("用本地日历安排次日、三天和七天复练，同日多次敲击不会跳过次日")
    func intervals() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        func date(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: day)!
        }
        var history = KeyPracticeHistory()
        history.record("F", outcome: .demonstration, at: day, calendar: calendar)
        history.record("Q", outcome: .assisted, at: day, calendar: calendar)
        #expect(history.practiceKeys(at: day) == ["Q"])
        for _ in 0..<3 { history.record("Q", outcome: .independent, at: day, calendar: calendar) }
        #expect(history.practiceKeys(at: date(1).addingTimeInterval(-1)).isEmpty)
        #expect(history.practiceKeys(at: date(1)) == ["Q", "F"])
        history.record("Q", outcome: .independent, at: date(1), calendar: calendar)
        #expect(history.practiceKeys(at: date(3)) == ["F"])
        #expect(history.practiceKeys(at: date(4)) == ["F", "Q"])
        history.record("Q", outcome: .independent, at: date(4), calendar: calendar)
        #expect(history.practiceKeys(at: date(10)) == ["F"])
        #expect(history.practiceKeys(at: date(11)) == ["F", "Q"])
        history.record("Q", outcome: .assisted, at: date(11), calendar: calendar)
        #expect(history.practiceKeys(at: date(11)).first == "Q")
    }
}
