import AppKit
import Testing
@testable import TypingIslandKit

@MainActor
@Suite("实体键盘输入边界")
struct KeyboardInputTests {
    @Test("主键区标点有对应键帽，只有分号能出题")
    func punctuation() {
        let codes: [UInt16] = [50, 27, 24, 33, 30, 42, 39, 43, 47, 44]
        let keys = Array("\u{60}-=[]\\',./")
        #expect(codes.compactMap { KeyboardLayout.key(for: $0) } == keys)
        let caps = IslandKeyboard.rows.flatMap { $0.compactMap(\.key) }
        for key in keys {
            #expect(KeyboardLayout.isInputKey(key))
            #expect(!KeyboardLayout.supports(key))
            #expect(caps.count { $0 == key } == 1)
        }
        #expect(Lesson.review(for: keys) == nil)
        #expect(KeyboardLayout.supports(";"))
        #expect(KeyboardLayout.isInputKey(";"))
    }

    @Test("按到旁边的标点会打断连对，复习的仍是目标键")
    func neighboringKeys() {
        let lesson = Lesson(id: "test", title: "", detail: "", symbol: "", prompts: [Prompt("0P;M")])
        var round = PracticeRound(lesson: lesson)
        for (target, wrong) in zip("0P;M", "-[',") {
            round.press(wrong)
            #expect(round.target == target)
            #expect(round.streak == 0)
            round.press(target)
        }
        #expect(round.mistakes == 4)
        #expect(round.accuracy == 50)
        #expect(round.missedKeys == Array("0P;M"))
        #expect(round.reviewLesson()?.prompts.compactMap { $0.keys.first } == Array("0P;M"))
    }

    @Test("功能键、数字小键盘和非键盘字符不影响成绩")
    func unsupported() {
        for code: UInt16 in [36, 48, 51, 53, 76, 82, 83, 122, 123] {
            #expect(KeyboardLayout.key(for: code) == nil)
        }
        var round = PracticeRound(lesson: Lesson.all[0])
        round.press("F")
        for key in "\n\t汉→" {
            #expect(!KeyboardLayout.isInputKey(key))
            round.press(key)
        }
        #expect(round.mistakes == 0)
        #expect(round.streak == 1)
    }

    @Test("宿主编辑框接管标点和 Esc，普通按钮保持练习，抬键和鼠标事件放行")
    func editing() throws {
        let editor = NSTextView()
        editor.isFieldEditor = true
        let field = NSTextField()
        let button = NSButton()
        for code: UInt16 in [33, 53] {
            let down = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
            ))
            #expect(!KeyboardInput.shouldHandle(down, responder: field))
            #expect(!KeyboardInput.shouldHandle(down, responder: editor))
            #expect(KeyboardInput.shouldHandle(down, responder: button))
        }
        let up = try #require(NSEvent.keyEvent(
            with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3
        ))
        let mouse = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        ))
        #expect(!KeyboardInput.shouldHandle(up, responder: nil))
        #expect(!KeyboardInput.shouldHandle(mouse, responder: nil))
    }

    @Test("中文输入法下按到 M 右边的逗号，实体键帽压下并显示目标指法")
    func wrongKeyFeedback() throws {
        let suite = "cn.pang.typingIsland.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = IslandSession(defaults: defaults)
        session.sound = false
        session.guided = false
        session.start(Lesson(id: "test", title: "", detail: "", symbol: "", prompts: [Prompt("M")]))
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "，", charactersIgnoringModifiers: "，", isARepeat: false, keyCode: 43
        ))
        #expect(session.handle(event))
        #expect(session.wrong == ",")
        #expect(session.depressed == ",")
        #expect(session.round.mistakes == 1)
        #expect(session.round.target == "M")
        #expect(session.showHint)
        #expect(session.practiceKeys == ["M"])
        #expect(String.keyName(",") == "逗号")
        session.press("M")
        #expect(session.independentHits == 0)
        #expect(session.independentAttempts == 1)
        #expect(session.round.accuracy == 50)
        #expect(session.round.missedKeys == ["M"])
    }
}
