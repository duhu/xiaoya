struct IslandJourney: Sendable {
    enum Mode: Sendable { case treasure, rescue, build }

    private typealias Mission = (mode: Mode, objective: String, reward: String)
    private static let missions: [Mission] = [
        (.treasure, "一起出海找金钥匙", "金钥匙"),
        (.treasure, "一起打开海底宝箱", "宝箱"),
        (.rescue, "敲对按键救小鱼", "小鱼"),
        (.rescue, "敲对按键救海龟", "海龟"),
        (.rescue, "敲对按键救海豚", "海豚"),
        (.build, "一起种下椰树", "椰树"),
        (.build, "一起搭座小屋", "小屋"),
        (.build, "一起建造灯塔", "灯塔")
    ]

    let mode: Mode
    let isReview: Bool
    let opensChest: Bool
    let objective: String
    let reward: String
    let fraction: Double
    let milestones: [Double]
    let collected: Int
    let justCollected: Bool

    private static func mission(for level: Int) -> Mission {
        missions.indices.contains(level) ? missions[level] : missions[0]
    }

    static func reward(for level: Int) -> String {
        mission(for: level).reward
    }

    init(spelling game: SpellingRound) {
        mode = .treasure
        isReview = false
        opensChest = game.delivered == game.total
        objective = "送达单词"
        reward = "物资"
        // 每个独立拼写终点等距排列。跟打与补字母只推动当前航段，不重复送货。
        let ends = game.tasks.indices.filter { game.tasks[$0].whole }
        milestones = (1...game.total).map { Double($0) / Double(game.total) }
        collected = game.delivered
        justCollected = game.solved
        let progress: Double
        if game.solved { progress = 1 }
        else if let task = game.current, task.phase == .copy {
            progress = Double(game.typed.count) / Double(task.word.letters.count)
        } else { progress = 0 }
        if let leg = ends.firstIndex(where: { $0 >= game.index }) {
            let start = leg == 0 ? 0 : ends[leg - 1] + 1
            let within = (Double(game.index - start) + progress) / Double(ends[leg] + 1 - start)
            fraction = (Double(leg) + within) / Double(game.total)
        } else { fraction = 1 }
    }

    init(round: PracticeRound, level: Int) {
        // 回港保留原关卡的进度归属，只按练习题量布置航线，不承诺发放收藏。
        let mission = Self.mission(for: level)
        isReview = round.lesson.id == "review"
        opensChest = !isReview && level == 1 && round.isComplete
        mode = mission.mode
        objective = isReview ? "再找一次练过的键" : mission.objective
        reward = mission.reward

        var hits = 0
        var ends: [Int] = []
        for prompt in round.lesson.prompts where !prompt.keys.isEmpty {
            hits += prompt.keys.count
            ends.append(hits)
        }

        // 按组数等分并取最近的组末，确保每个词完整拼完才发奖励。
        let count = min(5, ends.count)
        let checkpoints = (0..<count).map { index in
            let group = ((index + 1) * ends.count + count / 2) / count
            return ends[group - 1]
        }
        let total = Double(max(round.total, 1))
        fraction = Double(round.hits) / total
        milestones = checkpoints.map { Double($0) / total }
        collected = checkpoints.count { $0 <= round.hits }
        justCollected = round.streak > 0 && checkpoints.contains(round.hits)
    }
}
