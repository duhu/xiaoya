import Testing
@testable import TypingIslandKit

@Suite("键盘岛冒险进度")
struct IslandJourneyTests {
    @Test("八关的场景、目标和地图奖励一一对应")
    func missions() {
        let modes: [IslandJourney.Mode] = [.treasure, .treasure, .rescue, .rescue, .rescue, .build, .build, .build]
        let rewards = ["金钥匙", "宝箱", "小鱼", "海龟", "海豚", "椰树", "小屋", "灯塔"]
        #expect(Lesson.all.count == rewards.count)
        for (level, lesson) in Lesson.all.enumerated() {
            let journey = IslandJourney(round: PracticeRound(lesson: lesson), level: level)
            #expect(journey.mode == modes[level])
            #expect(journey.reward == rewards[level])
            #expect(journey.reward == IslandJourney.reward(for: level))
            #expect(journey.objective.count <= 10)
            #expect(journey.objective.contains(journey.reward))
        }
    }

    @Test("按实际键数推进，只在题组末尾收集，终点是最后一个节点", arguments: Lesson.all.indices)
    func progress(level: Int) {
        var round = PracticeRound(lesson: Lesson.all[level])
        let start = IslandJourney(round: round, level: level)
        #expect(start.fraction == 0)
        #expect(start.collected == 0)
        #expect(!start.justCollected)
        #expect(start.milestones.count == min(round.lesson.prompts.count, 5))
        #expect(start.milestones.last == 1)
        #expect(start.milestones == Set(start.milestones).sorted())

        var collected = 0
        for key in round.lesson.prompts.flatMap(\.keys) {
            round.press(key)
            let journey = IslandJourney(round: round, level: level)
            #expect(journey.fraction == Double(round.hits) / Double(round.total))
            #expect(journey.milestones == start.milestones)
            if journey.justCollected {
                #expect(round.position == 0)
                #expect(start.milestones[collected] == journey.fraction)
                collected += 1
            }
            #expect(journey.collected == collected)
        }
        #expect(collected == start.milestones.count)
    }

    @Test("长关按题组等分，错按不会再次触发刚领取的奖励")
    func checkpoints() {
        let lesson = Lesson(id: "long", title: "", detail: "", symbol: "", prompts: Array(repeating: Prompt("F"), count: 9))
        var round = PracticeRound(lesson: lesson)
        round.press("F")
        round.press("F")
        let hit = IslandJourney(round: round, level: 7)
        #expect(hit.milestones == [2, 4, 5, 7, 9].map { Double($0) / 9 })
        #expect(hit.justCollected)
        round.press("J")
        let miss = IslandJourney(round: round, level: 7)
        #expect(!miss.justCollected)
        #expect(miss.collected == 1)
        #expect(miss.fraction == hit.fraction)
    }

    @Test("短复习沿用原关卡场景，空题没有进度或奖励节点")
    func reviewAndEmpty() {
        for prompts in [[Prompt("FJ")], [Prompt("FJ"), Prompt("F")], [], [Prompt("")]] {
            let review = Lesson(id: "review", title: "", detail: "", symbol: "", prompts: prompts)
            var round = PracticeRound(lesson: review)
            for key in prompts.flatMap(\.keys) { round.press(key) }
            let journey = IslandJourney(round: round, level: 4)
            #expect(journey.mode == .rescue)
            #expect(journey.isReview)
            #expect(!journey.objective.contains(journey.reward))
            #expect(journey.reward == "海豚")
            #expect(journey.collected == prompts.filter { !$0.keys.isEmpty }.count)
            #expect(journey.milestones.count == journey.collected)
            #expect(journey.fraction == (round.total > 0 ? 1 : 0))
            #expect(journey.justCollected == (round.total > 0))
        }
    }

    @Test("第一关只拿钥匙，只有第二关正式通关才打开宝箱，复练不承诺奖品")
    func treasure() throws {
        let review = try #require(Lesson.review(for: ["M"]))
        for (level, lesson) in [(0, Lesson.all[0]), (1, Lesson.all[1]), (1, review)] {
            var round = PracticeRound(lesson: lesson)
            for key in lesson.prompts.flatMap(\.keys) {
                #expect(!IslandJourney(round: round, level: level).opensChest)
                round.press(key)
            }
            let end = IslandJourney(round: round, level: level)
            #expect(end.opensChest == (lesson.id == "home"))
            if end.isReview { #expect(!end.objective.contains("宝箱")) }
        }
    }
}
