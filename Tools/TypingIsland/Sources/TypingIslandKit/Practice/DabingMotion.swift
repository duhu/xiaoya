import Foundation

/// 每只大饼独立持有一个控制器。时间和事件年龄均以秒为单位。
struct DabingMotion: Sendable {
    static let sleepDelay = 26.0

    struct Input: Sendable {
        var gazeX = 0.0
        var gazeY = 0.0
        var idle = 0.0
        var petAge = 100.0
        var wakeAge = 100.0
        var keyAge = 100.0
        var correct: Bool?
        var streak = 0
        var celebrating = false
        var reduced = false
        var stirAge = 100.0
    }

    /// 角度为弧度，L、R 按观众左右。视线、挥手、呼吸、尾巴在 -1...1，其余权重在 0...1。
    struct Frame: Equatable, Sendable {
        var gazeX = 0.0, gazeY = 0.0
        var headYaw = 0.0, headPitch = 0.0, headRoll = 0.0
        var bodyRoll = 0.0, bodyPitch = 0.0
        var earSwingL = 0.0, earSwingR = 0.0, scarfSwing = 0.0
        var armL = 0.0, armR = 0.0, wave = 0.0
        var breath = 0.0, tail = 0.0, blink = 0.0, mouth = 0.0
        var smile = 0.0, jump = 0.0, sleep = 0.0
    }

    private var frame = Frame()
    private var previous = Input()
    private var lastTime: Double?
    private var nodStart = -Double.infinity
    private var waveStart = -Double.infinity
    private var cheerStart = -Double.infinity
    private var yaw = Joint(), pitch = Joint(), roll = Joint()
    private var leftEar = Joint(), rightEar = Joint(), scarf = Joint()

    mutating func update(time: Double, input: Input) -> Frame {
        let dt = lastTime.map { max(0, time - $0) } ?? 1
        defer { lastTime = time; previous = input }
        let still = input.reduced
        let snap = still || previous.reduced || dt > 0.4
        let phase = still ? 0 : time
        let cycle = phase.truncatingRemainder(dividingBy: 11.7)
        func follow(_ current: Double, _ target: Double, _ rate: Double) -> Double {
            snap ? target : target + (current - target) * exp(-rate * dt)
        }

        // 用事件年龄发现新按键。连打时旧动作走完自己的节奏，不跟着每次敲键从头播放。
        let newKey = input.keyAge < previous.keyAge || input.streak != previous.streak || input.correct != previous.correct
        if newKey, input.correct == true, input.keyAge < 0.6 {
            let onset = time - input.keyAge
            if onset - nodStart > 0.56 { nodStart = onset }
            if input.streak > 0, input.streak.isMultiple(of: 4), onset - waveStart > 1.6 {
                waveStart = onset
            }
        }
        if input.celebrating && !previous.celebrating { cheerStart = time }

        let cheer = input.celebrating ? 1.0 : 0.0
        let cheerAge = time - cheerStart
        let pet = (1 - cheer) * (1 - smooth(input.petAge, 0.88, 1.58))
        let wake = still ? 0 : pulse(input.wakeAge, 0.05, 0.38, 0.65, 1.17)
        let rest = (1 - cheer) * (1 - pet)
        let idle = min(input.idle, input.wakeAge, input.petAge, input.keyAge)
        let yawn = still ? 0 : rest * pulse(idle, 23.5, 24.4, 24.9, 25.8)
        let settling = still && idle >= Self.sleepDelay ? 1.0 : smooth(idle, Self.sleepDelay, Self.sleepDelay + 1.5)
        frame.sleep = follow(frame.sleep, rest * settling, 8)
        let alert = 1 - frame.sleep
        let attentive = alert * rest
        let unsure = input.correct == false ? attentive * (1 - smooth(input.keyAge, 0.47, 1.05)) : 0
        let happy = input.correct == true ? attentive * (1 - smooth(input.keyAge, 0.26, 0.84)) : 0

        // 眼睛先定位，颈部、躯干再追上。待机时只做小范围扫视。
        let drift = still ? 0 : smooth(idle, 2.0, 4.0) * attentive
        let lookX = limit(input.gazeX) * attentive + drift * 0.19 * sin(phase * 1.31)
        let lookY = limit(input.gazeY) * attentive + drift * 0.12 * sin(phase * 1.04) - unsure * 0.48
        frame.gazeX = follow(frame.gazeX, limit(lookX), 25)
        frame.gazeY = follow(frame.gazeY, limit(lookY), 25)
        frame.breath = still ? 0 : sin(phase * 2.56) * alert + sin(phase * 1.75) * frame.sleep
        let wag = (0.64 + 0.28 * happy + 0.28 * pet + 0.31 * cheer) * alert
        frame.tail = follow(frame.tail, wag * sin(phase * 3.24), 12)

        let nodAge = time - nodStart
        let nod = still ? 0 : attentive * (1 - unsure) * (
            -0.22 * pulse(nodAge, 0, 0.10, 0.13, 0.27) + 0.08 * pulse(nodAge, 0.22, 0.32, 0.36, 0.50)
        )
        let lean = 0.09 * cheer * sin(phase * 5.2) + (0.035 * alert + 0.07 * drift) * sin(phase * 1.45)
        let tilt = 0.26 * pet - 0.16 * unsure + 0.15 * frame.sleep + lean - 0.055 * frame.gazeX
        let lift = 0.20 * frame.gazeY - 0.22 * unsure - 0.29 * frame.sleep + 0.16 * yawn + 0.16 * wake
        let jointStep = snap ? 1 : dt
        let pitchTarget = lift + nod + 0.10 * cheer + 0.064 * pet + 0.02 * frame.breath
        frame.headYaw = yaw.follow(0.38 * frame.gazeX, rate: 13, dt: jointStep)
        frame.headRoll = roll.follow(limit(tilt, 0.28), rate: 14, dt: jointStep)
        frame.headPitch = pitch.follow(max(-0.34, min(0.26, pitchTarget)), rate: 18, dt: jointStep)
        frame.bodyRoll = follow(frame.bodyRoll, 0.44 * frame.headRoll, 8)
        let bow = 0.36 * frame.sleep + 0.09 * unsure - 0.12 * wake - 0.24 * nod + 0.021 * frame.breath
        frame.bodyPitch = follow(frame.bodyPitch, bow, 10)

        // 耳尖会落后于头部转动，在头停下后继续摆动。围巾的回弹更慢。
        let sway = 0.034 * yaw.velocity - 0.042 * roll.velocity
        let droop = 0.22 * frame.sleep + 0.145 * pet + 0.08 * unsure - 0.07 * wake + 0.038 * pitch.velocity
        let flick = 0.22 * attentive * pulse(cycle, 1.14, 1.23, 1.28, 1.42)
        frame.earSwingL = limit(leftEar.follow(droop + sway + flick, rate: 15, damping: 0.52, dt: jointStep), 0.30)
        frame.earSwingR = limit(rightEar.follow(droop - sway, rate: 14, damping: 0.54, dt: jointStep), 0.30)
        let breeze = still ? 0 : 0.06 * alert * sin(phase * 2.35)
        let scarfAngle = breeze - 0.30 * frame.headYaw - 0.063 * yaw.velocity - frame.bodyRoll
        frame.scarfSwing = limit(scarf.follow(scarfAngle, rate: 10, damping: 0.61, dt: jointStep), 0.36)

        // 眨眼闭合快，睁眼稍慢。打哈欠、抚摸和睡眠共用眼睑。
        let blink = pulse(cycle, 2.48, 2.56, 2.62, 2.77) + pulse(cycle, 6.91, 6.99, 7.04, 7.18)
            + pulse(cycle, 9.82, 9.90, 9.96, 10.10)
        let lids = max(0.94 * pet, 0.83 * yawn, rest * smooth(idle, 25.3, 26.25), frame.sleep)
        frame.blink = follow(frame.blink, max(lids, blink), 38)
        frame.smile = follow(frame.smile, max(happy, pet, cheer, 0.47 * (1 - unsure) * alert), 10)
        frame.mouth = follow(frame.mouth, max(yawn, 0.78 * cheer, 0.34 * happy, 0.18 * pet, 0.28 * wake), 12)

        let waving = still ? 0 : attentive * (1 - unsure) * pulse(time - waveStart, 0, 0.20, 0.91, 1.23)
        frame.armL = follow(frame.armL, max(0.94 * cheer, 0.78 * wake, 0.14 * pet), 13)
        frame.armR = follow(frame.armR, max(cheer, waving, 0.78 * wake, 0.25 * pet), 13)
        frame.wave = follow(frame.wave, max(cheer, waving) * sin(phase * 9.6), 18)
        if !still && input.stirAge < 0.72 {
            let t = input.stirAge / 0.72
            let weight = sin(.pi * t)
            frame.armL += (0.35 + 0.13 * sin(.pi * 2 * t) - frame.armL) * weight
            frame.wave += (cos(.pi * 2 * t) - frame.wave) * weight
        }
        // 起跳与落地遵循抛物线，落地后只有一次较小的弹跳。
        frame.jump = 0
        if !still && input.celebrating {
            frame.jump = arc(cheerAge - 0.12, duration: 0.54) + 0.23 * arc(cheerAge - 0.66, duration: 0.28)
        }
        return frame
    }

    /// 解析求解欠阻尼弹簧。不累加欧拉积分误差，低刷新率下也能稳定跟随。
    private struct Joint: Sendable {
        var angle = 0.0
        var velocity = 0.0

        mutating func follow(_ target: Double, rate: Double, damping: Double = 0.8, dt: Double) -> Double {
            guard dt < 0.4 else {
                angle = target
                velocity = 0
                return angle
            }
            let drag = damping * rate
            let frequency = sqrt(rate * rate - drag * drag)
            let distance = angle - target
            let cosine = cos(frequency * dt)
            let sine = sin(frequency * dt) / frequency
            let decay = exp(-drag * dt)
            angle = target + decay * (distance * cosine + (velocity + drag * distance) * sine)
            velocity = decay * (velocity * cosine - (velocity * drag + rate * rate * distance) * sine)
            return angle
        }
    }

    private func limit(_ x: Double, _ bound: Double = 1) -> Double {
        max(-bound, min(bound, x))
    }

    private func smooth(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let x = min(1, max(0, (time - start) / (end - start)))
        return x * x * (3 - 2 * x)
    }

    private func pulse(_ t: Double, _ start: Double, _ peak: Double, _ hold: Double, _ end: Double) -> Double {
        smooth(t, start, peak) * (1 - smooth(t, hold, end))
    }

    private func arc(_ elapsed: Double, duration: Double) -> Double {
        let t = min(1, max(0, elapsed / duration))
        return 4 * t * (1 - t)
    }
}
