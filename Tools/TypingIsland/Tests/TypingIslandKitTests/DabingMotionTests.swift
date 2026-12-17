import Testing
@testable import TypingIslandKit

@Suite("大饼骨骼动作")
struct DabingMotionTests {
    private func sample(_ seconds: Int, fps: Int = 60,
                        input: (Double) -> DabingMotion.Input) -> [DabingMotion.Frame] {
        var motion = DabingMotion()
        return (0...(fps * seconds)).map { index in
            let time = Double(index) / Double(fps)
            return motion.update(time: time, input: input(time))
        }
    }

    @Test("眼睛先跟随，头和配饰随后跟上，低帧率仍然稳定", arguments: [24, 60, 120])
    func follow(fps: Int) {
        let frames = sample(1, fps: fps) { t in
            t == 0 ? .init() : .init(gazeX: 1, gazeY: 0.8)
        }
        let start = frames[fps / 12]
        #expect(start.gazeX > 0.8)
        #expect(start.headYaw > 0 && start.headYaw < 0.15)
        #expect(abs(start.scarfSwing) < 0.05)
        let middle = frames[fps / 4]
        #expect(middle.headYaw > 0.25)
        #expect(middle.headPitch > 0.08)
        #expect(middle.earSwingL > middle.earSwingR)
        #expect(middle.scarfSwing < -0.06)
        #expect(abs(frames[fps].headYaw - 0.38) < 0.01)
    }

    @Test("待机会呼吸、眨眼、打哈欠和趴下，唤醒后伸懒腰")
    func nap() {
        let frames = sample(31) { t in
            t < 29 ? .init(idle: t) : .init(idle: t - 29, wakeAge: t - 29)
        }
        #expect(frames[36].breath > 0.9)
        #expect(frames[156].blink > 0.9)
        #expect(frames[180].blink < 0.01)
        #expect(frames[1470].mouth > 0.9)
        #expect(frames[26 * 60].sleep == 0)
        let asleep = frames[28 * 60]
        #expect(asleep.sleep > 0.99 && asleep.blink > 0.99)
        #expect(asleep.headPitch < -0.2 && asleep.bodyPitch > 0.3)
        let waking = frames[29 * 60 + 30]
        #expect(waking.sleep < 0.05 && waking.headPitch > 0.08)
        #expect(waking.armL > 0.65 && waking.armR > 0.65)
        #expect(frames[31 * 60].armL < 0.01)
    }

    @Test("抚摸会歪头眯眼，失误会低头，连对才挥爪")
    func expressions() {
        let pet = sample(2) { .init(petAge: $0) }
        #expect(pet[30].headRoll > 0.2 && pet[30].blink > 0.85 && pet[30].smile > 0.95)
        #expect(pet[120].blink < 0.05)
        let missed = sample(2) { .init(keyAge: $0, correct: false) }
        #expect(missed[18].headPitch < -0.22 && missed[18].smile < 0.1)
        #expect(missed[120].headPitch > -0.05)
        let single = sample(1) { .init(keyAge: $0, correct: true, streak: 1) }
        #expect(single[12].headPitch < -0.12 && single[26].headPitch > 0.04)
        #expect(single.allSatisfy { $0.armR == 0 && $0.jump == 0 })
        let fourth = sample(2) { .init(keyAge: $0, correct: true, streak: 4) }
        #expect(fourth[30].armR > 0.9 && abs(fourth[30].wave) > 0.5)
        #expect(fourth[120].armR < 0.01)
    }

    @Test("连续快速输入时不会每键重启动作，关节变化有界")
    func rapidTyping() {
        let frames = sample(5) { time in
            let n = Int(time * 10)
            return .init(gazeX: n.isMultiple(of: 2) ? 1 : -1, keyAge: time - Double(n) / 10,
                         correct: true, streak: n + 1)
        }
        let pairs = zip(frames, frames.dropFirst())
        let waves = pairs.filter { $0.armR < 0.5 && $1.armR >= 0.5 }
        let nods = pairs.filter { $0.headPitch > -0.10 && $1.headPitch <= -0.10 }
        #expect((2...3).contains(waves.count))
        #expect((5...9).contains(nods.count))
        #expect(pairs.allSatisfy { abs($0.headYaw - $1.headYaw) < 0.09 })
        #expect(frames.allSatisfy { abs($0.earSwingL) <= 0.3 && abs($0.earSwingR) <= 0.3 })
        #expect(frames.allSatisfy { abs($0.scarfSwing) <= 0.36 && $0.jump == 0 })
    }

    @Test("欢呼时跳起再落地，减弱动态效果时保留静态表情")
    func celebration() {
        let frames = sample(2) { _ in .init(celebrating: true) }
        #expect(frames[23].jump > 0.98)
        #expect(frames[48].jump > 0.2 && frames[48].jump < 0.25)
        #expect(frames[60].jump == 0 && frames[120].jump == 0)
        let quiet = sample(3) { _ in .init(celebrating: true, reduced: true) }
        #expect(quiet.allSatisfy { $0 == quiet[0] })
        #expect(quiet[0].jump == 0 && quiet[0].wave == 0 && quiet[0].breath == 0)
        #expect(quiet[0].armL > 0.9 && quiet[0].armR > 0.9 && quiet[0].smile == 1)
    }
}
