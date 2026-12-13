import AppKit
import Observation

@MainActor
@Observable
final class IslandSession {
    enum Panel { case map, pause, finish, wordMap, cutters }

    private(set) var spelling: SpellingRound?
    private(set) var words: WordHistory
    private(set) var biscuit: BakeryOrder.Biscuit = .star
    private(set) var gift: BakeryOrder?
    private(set) var pour: (ingredient: String, date: Date)?
    private(set) var stirred = Date.distantPast
    var choosingFriend: Bool {
        panel == .finish && resultsVisible && spelling?.isBakery == true && gift == nil
    }

    var complete: Bool { spelling?.isComplete ?? round.isComplete }
    var litKey: Character? {
        if let spelling { return spelling.highlighted }
        return showHint ? round.target : nil
    }

    private(set) var round: PracticeRound
    private(set) var level: Int
    private(set) var stars: [String: Int]
    var panel: Panel?
    private(set) var resultsVisible = false
    private(set) var depressed: Character?
    private(set) var sequence = 0
    private(set) var lastInput = Date()
    private(set) var lastPet = Date.distantPast
    private(set) var wokeAt = Date.distantPast
    // 指针由模型渲染循环自行采样，不让 SwiftUI 随着鼠标移动重绘整个舞台。
    @ObservationIgnored var petFrame = CGRect.zero
    @ObservationIgnored private var pointer: (position: CGPoint, moved: Date)?
    private var lastResult: Bool?
    private static let keyGaze = KeyboardLayout.gazeTargets(rows: IslandKeyboard.rows.map { row in
        row.map { ($0.key, Double($0.width)) }
    })
    private var tone: NSSound?
    private var history: KeyPracticeHistory
    private struct Coaching {
        var independentHits = 0
        var independentAttempts = 0
        var demonstration = false
        var revealed = false
        var tapped = false
        var attempted = false
        var wrong: Character?
    }
    private var coaching = Coaching()
    private var suspended: (round: PracticeRound, coaching: Coaching)?
    var wrong: Character? { spelling == nil ? coaching.wrong : nil }
    var independentHits: Int { coaching.independentHits }
    var independentAttempts: Int { coaching.independentAttempts }
    var showKeyboardTip: Bool { coaching.tapped }
    var guided: Bool {
        didSet {
            defaults.set(guided, forKey: "typingIsland.guided")
            coaching.tapped = false
            if guided, let key = round.target, !history.hasSeen(key) { coaching.demonstration = true }
        }
    }
    var sound: Bool {
        didSet {
            if !sound { tone?.stop() }
            defaults.set(sound, forKey: "typingIsland.sound")
        }
    }

    private let defaults: UserDefaults
    private var reviewing: Bool { round.lesson.id == "review" }
    var practiceKeys: [Character] { history.practiceKeys(at: Date()) }
    var showHint: Bool {
        coaching.attempted || coaching.tapped || (guided && (coaching.demonstration || coaching.revealed))
    }
    var pendingHint: Int? {
        spelling == nil && panel == nil && guided && !showHint && round.target != nil ? sequence : nil
    }
    var nextTitle: String {
        if suspended != nil { return "继续闯关" }
        return level + 1 < Lesson.all.count ? "下一关" : "返回关卡地图"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        words = defaults.data(forKey: "typingIsland.spelling").flatMap {
            try? JSONDecoder().decode(WordHistory.self, from: $0)
        } ?? WordHistory()
        let index = Lesson.all.firstIndex { $0.id == defaults.string(forKey: "typingIsland.level") } ?? 0
        level = index
        round = PracticeRound(lesson: Lesson.all[index])
        stars = defaults.dictionary(forKey: "typingIsland.stars") as? [String: Int] ?? [:]
        guided = defaults.object(forKey: "typingIsland.guided") as? Bool ?? true
        sound = defaults.object(forKey: "typingIsland.sound") as? Bool ?? true
        history = defaults.data(forKey: "typingIsland.history").flatMap {
            try? JSONDecoder().decode(KeyPracticeHistory.self, from: $0)
        } ?? KeyPracticeHistory()
        start(Lesson.all[index])
    }

    func select(_ index: Int) {
        level = index
        defaults.set(Lesson.all[index].id, forKey: "typingIsland.level")
        start(Lesson.all[index])
    }

    func canResume(_ index: Int) -> Bool {
        index == level && (suspended != nil || (!reviewing && !round.isComplete))
    }

    func openLevel(_ index: Int) {
        guard canResume(index) else { return select(index) }
        if spelling != nil {
            spelling = nil
            resetFeedback()
        }
        if let saved = suspended {
            round = saved.round
            coaching = saved.coaching
            suspended = nil
            // 原题的首次尝试已计入统计，回到原题时不重复显示练习前的红色错键。
            coaching.wrong = nil
            coaching.tapped = false
            resetFeedback()
        } else {
            panel = nil
        }
    }

    func start(_ lesson: Lesson) {
        spelling = nil
        if lesson.id != "review" { suspended = nil }
        let replay = (stars[lesson.id] ?? 0) > 0
        let vocabularyKey = "typingIsland.wordSet.\(lesson.id)"
        let prepared = lesson.prepared(replay: replay, practiceKeys: practiceKeys,
                                       previousSet: defaults.object(forKey: vocabularyKey) as? Int)
        if let index = prepared.wordSetIndex { defaults.set(index, forKey: vocabularyKey) }
        round = PracticeRound(lesson: prepared)
        coaching = Coaching()
        prepareTarget()
        resetFeedback()
    }

    func practiceWeakKeys() {
        guard !reviewing, let drill = Lesson.review(for: practiceKeys) else { return }
        if !round.isComplete { suspended = (round, coaching) }
        start(drill)
    }

    private func resetFeedback() {
        sequence += 1
        resultsVisible = false
        depressed = nil
        lastInput = Date()
        lastPet = .distantPast
        wokeAt = .distantPast
        lastResult = nil
        pointer = nil
        panel = nil
    }

    private func prepareTarget() {
        coaching.attempted = false
        coaching.wrong = nil
        coaching.tapped = false
        coaching.revealed = false
        coaching.demonstration = guided && round.target.map { !history.hasSeen($0) } == true
    }

    func revealHint(for request: Int) {
        guard pendingHint == request else { return }
        pointer = nil
        coaching.revealed = true
    }

    func askForHelp() {
        if spelling != nil { return wordAction(.hint) }
        guard panel == nil, round.target != nil else { return }
        pointer = nil
        coaching.revealed = true
        coaching.tapped = true
    }

    func finishCelebration(for request: Int) {
        guard sequence == request, complete else { return }
        resultsVisible = true
    }

    func startWords(_ topic: WordTopic?, group: Int? = nil, at date: Date = Date(),
                    shape: BakeryOrder.Biscuit = .star, orderOnly: Bool = false) {
        guard let game = SpellingRound(topic: topic, group: group, history: words, at: date,
                                       orderOnly: orderOnly) else { return }
        biscuit = game.isOrder ? words.bakeryOrder?.shape ?? shape : shape
        gift = nil
        pour = nil
        stirred = .distantPast
        spelling = game
        resetFeedback()
    }

    func wordAction(_ action: SpellingRound.Action, at date: Date = Date()) {
        guard panel == nil, var game = spelling else { return }
        if case .letter(let key) = action {
            guard key.isASCII && key.isLetter && !game.solved else { return }
            depressed = key
        } else {
            depressed = nil
        }
        sequence += 1
        if date.timeIntervalSince(max(lastInput, lastPet)) >= DabingMotion.sleepDelay { wokeAt = date }
        lastInput = date
        pointer = nil
        let task = game.current
        let feedback = game.apply(action)
        if game.isBakery, feedback == .correct, let task {
            if task.phase == .copy && game.typed.isEmpty { pour = (task.word.spelling, date) }
            if task.phase == .gap { stirred = date }
        }
        spelling = game
        switch feedback {
        case .correct:
            lastResult = true
            play("Pop", volume: 0.25)
        case .retry:
            lastResult = false
            play("Tink", volume: 0.17)
        case .neutral:
            lastResult = nil
        case .delivered:
            lastResult = true
            if let result = game.results.last { words.record(result, at: date) }
            play("Hero", volume: 0.30)
        }
        if game.isComplete {
            words.finished(game)
            panel = .finish
            play("Glass", volume: 0.30)
        }
        if feedback == .delivered || game.isComplete { saveWords() }
    }

    func giveBiscuit(to friend: BakeryOrder.Friend) {
        guard choosingFriend else { return }
        gift = BakeryOrder(shape: biscuit, friend: friend)
        words.bakeryOrder = gift
        saveWords()
        play("Pop", volume: 0.3)
    }

    private func saveWords() {
        if let data = try? JSONEncoder().encode(words) {
            defaults.set(data, forKey: "typingIsland.spelling")
        }
    }

    func advance() {
        guard !choosingFriend else { return }
        if let spelling {
            if let topic = spelling.topic, let next = spelling.nextGroup {
                startWords(topic, group: next)
            } else { panel = .wordMap }
            return
        }
        if suspended != nil {
            openLevel(level)
        } else if level + 1 < Lesson.all.count {
            select(level + 1)
        } else {
            panel = .map
        }
    }

    func togglePause() {
        switch panel {
        case nil: panel = .pause
        case .pause: panel = nil
        case .cutters: panel = .wordMap
        case .map, .wordMap: panel = complete ? .finish : nil
        case .finish: panel = spelling == nil ? .map : .wordMap
        }
    }

    func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if (panel == .cutters || choosingFriend), let key = KeyboardLayout.key(for: event.keyCode),
           key == "1" || key == "2" {
            if !event.isARepeat {
                if panel == .cutters { startWords(.food, group: 0, shape: key == "1" ? .star : .round) }
                else { giveBiscuit(to: key == "1" ? .kitten : .turtle) }
            }
            return true
        }
        switch event.keyCode {
        case 53: // Escape
            if panel == .finish && !resultsVisible { return true }
            if !event.isARepeat { togglePause() }
        case 51 where spelling != nil && panel == nil:
            if !event.isARepeat { wordAction(.backspace) }
        case 36, 76: // Return / 小键盘 Enter
            if panel == .finish && !resultsVisible { return true }
            if !event.isARepeat {
                if panel == .finish { advance() }
                else if panel == .pause { togglePause() }
                else if panel == nil && spelling != nil { wordAction(.enter) }
                else { return false }
            }
        default:
            guard panel == nil, let key = KeyboardLayout.key(for: event.keyCode) else { return false }
            if !event.isARepeat { press(key) }
        }
        return true
    }

    func press(_ key: Character) {
        if spelling != nil { return wordAction(.letter(key)) }
        guard panel == nil, KeyboardLayout.isInputKey(key), let target = round.target else { return }
        let now = Date()
        if now.timeIntervalSince(max(lastInput, lastPet)) >= DabingMotion.sleepDelay { wokeAt = now }
        lastInput = now
        pointer = nil
        if !coaching.attempted {
            coaching.attempted = true
            let outcome: KeyPracticeHistory.Outcome
            if coaching.demonstration {
                outcome = key == target ? .demonstration : .assisted
            } else {
                coaching.independentAttempts += 1
                outcome = key == target && !coaching.revealed ? .independent : .assisted
                if outcome == .independent { coaching.independentHits += 1 }
            }
            history.record(target, outcome: outcome, at: lastInput)
            if let data = try? JSONEncoder().encode(history) {
                defaults.set(data, forKey: "typingIsland.history")
            }
        }
        coaching.tapped = false
        sequence += 1
        depressed = key
        let hit = round.press(key)
        lastResult = hit
        if hit { prepareTarget() }
        else { coaching.wrong = key }
        let collected = IslandJourney(round: round, level: level).justCollected
        play(round.isComplete ? "Glass" : collected ? "Hero" : hit ? "Pop" : "Tink", volume: hit ? 0.32 : 0.18)
        if round.isComplete {
            panel = .finish
            if !reviewing {
                let id = round.lesson.id
                stars[id] = max(stars[id] ?? 0, round.stars)
                defaults.set(stars, forKey: "typingIsland.stars")
            }
        }
    }

    func release() {
        depressed = nil
    }

    func pet(at date: Date = Date()) {
        guard panel == nil, date.timeIntervalSince(lastPet) > 0.65 else { return }
        if date.timeIntervalSince(max(lastInput, lastPet)) >= DabingMotion.sleepDelay { wokeAt = date }
        lastPet = date
        play("Purr", volume: 0.22)
    }

    func trackPointer(_ point: CGPoint?, at date: Date = Date()) {
        guard panel == nil, let point else {
            pointer = nil
            return
        }
        if pointer?.position != point { pointer = (point, date) }
    }

    func motionInput(now: Date, celebrating: Bool, reduced: Bool) -> DabingMotion.Input {
        func age(_ date: Date) -> Double { max(0, now.timeIntervalSince(date)) }
        // 只看已经点亮的目标。自己找键或等待提示时，不借大饼的视线透露位置。
        var gaze = (x: 0.0, y: 0.0)
        if let key = litKey, let target = Self.keyGaze[key] { gaze = target }
        if !reduced, panel == nil, let pointer, !petFrame.isEmpty {
            // 指针停住后先保持注视，再平滑地回到示范键位；舞台 Y 轴向下。
            let u = min(1, max(0, (age(pointer.moved) - 0.42) / 0.78))
            let weight = 1 - u * u * (3 - 2 * u)
            let dx = (pointer.position.x - petFrame.midX) / (petFrame.width * 0.65)
            let dy = (petFrame.midY - pointer.position.y) / (petFrame.height * 0.65)
            gaze.x += weight * (dx / sqrt(1 + dx * dx) - gaze.x)
            gaze.y += weight * (dy / sqrt(1 + dy * dy) - gaze.y)
        }
        let pet = lastPet > lastInput
        let result = pet ? nil : lastResult
        return DabingMotion.Input(
            gazeX: gaze.x, gazeY: gaze.y, idle: age(max(lastInput, lastPet)),
            petAge: pet ? age(lastPet) : 100, wakeAge: min(100, age(wokeAt)),
            keyAge: result == nil ? 100 : age(lastInput), correct: result, streak: spelling?.streak ?? round.streak,
            celebrating: celebrating || complete, reduced: reduced,
            stirAge: spelling?.isBakery == true ? age(stirred) : 100
        )
    }

    private func play(_ name: String, volume: Float) {
        guard sound else { return }
        tone?.stop()
        tone = NSSound(named: NSSound.Name(name))?.copy() as? NSSound
        tone?.volume = volume
        tone?.play()
    }
}
