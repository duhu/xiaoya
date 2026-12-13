struct PracticeRound: Sendable {
    let lesson: Lesson
    let total: Int
    private var promptIndex = 0
    private(set) var position = 0
    private(set) var hits = 0
    private(set) var mistakes = 0
    private(set) var streak = 0
    private(set) var bestStreak = 0
    private(set) var missedKeys: [Character] = []

    init(lesson: Lesson) {
        self.lesson = lesson
        total = lesson.prompts.reduce(0) { $0 + $1.keys.count }
    }

    var current: Prompt? {
        isComplete ? nil : lesson.prompts[promptIndex]
    }

    var target: Character? { current?.keys[position] }
    var isComplete: Bool { hits == total }

    var accuracy: Int {
        let attempts = hits + mistakes
        return attempts == 0 ? 100 : hits * 100 / attempts
    }

    var stars: Int {
        guard isComplete, total > 0 else { return 0 }
        if mistakes == 0 { return 3 }
        return accuracy >= 80 ? 2 : 1
    }

    @discardableResult
    mutating func press(_ key: Character) -> Bool {
        guard let current, KeyboardLayout.isInputKey(key) else { return false }
        let expected = current.keys[position]
        guard key == expected else {
            mistakes += 1
            streak = 0
            if !missedKeys.contains(expected) { missedKeys.append(expected) }
            return false
        }

        hits += 1
        streak += 1
        bestStreak = max(streak, bestStreak)
        position += 1
        if position == current.keys.count {
            position = 0
            promptIndex += 1
        }
        return true
    }

    func reviewLesson() -> Lesson? {
        isComplete ? Lesson.review(for: missedKeys) : nil
    }
}
