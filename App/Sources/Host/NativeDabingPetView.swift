import AppKit
import SwiftUI

// MARK: - Dabing Scarf Styles & Pet Profile

struct DabingScarfStyle: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let mainHex: String
    let darkHex: String
    let lightHex: String
    let sparkle: Bool

    var main: Color { Color(xiaoyaHex: mainHex) ?? .blue }
    var dark: Color { Color(xiaoyaHex: darkHex) ?? .blue }
    var light: Color { Color(xiaoyaHex: lightHex) ?? .blue }

    static let all: [DabingScarfStyle] = [
        DabingScarfStyle(id: "classic", name: "原版灰蓝", mainHex: "#5C7C93", darkHex: "#425D70", lightHex: "#7FA1B8", sparkle: false),
        DabingScarfStyle(id: "apple", name: "苹果红", mainHex: "#D9534F", darkHex: "#A53532", lightHex: "#F07D79", sparkle: false),
        DabingScarfStyle(id: "peach", name: "蜜桃粉", mainHex: "#E484A8", darkHex: "#B75B7D", lightHex: "#F6B2CB", sparkle: false),
        DabingScarfStyle(id: "orange", name: "甜橙橘", mainHex: "#E69238", darkHex: "#B3691A", lightHex: "#F6B66C", sparkle: false),
        DabingScarfStyle(id: "pear", name: "雪梨黄", mainHex: "#D4B038", darkHex: "#9E7E1B", lightHex: "#EAD06E", sparkle: false),
        DabingScarfStyle(id: "cherry", name: "樱桃红", mainHex: "#A8284B", darkHex: "#771530", lightHex: "#CE4E71", sparkle: false),
        DabingScarfStyle(id: "starfruit", name: "星光金", mainHex: "#DFAD2C", darkHex: "#A37912", lightHex: "#FFE382", sparkle: true),
    ]

    static func resolve(_ id: String) -> DabingScarfStyle {
        all.first { $0.id == id } ?? all[0]
    }
}

struct DabingBondInfo: Equatable, Sendable {
    let level: Int
    let xp: Int
    let progressInLevel: Int
    let nextLevelXp: Int
    let title: String

    private static let titles = [
        "暖心小伴",
        "针织好友",
        "贴心大饼",
        "伴学小队长",
        "森林挚友",
        "星光守护犬",
    ]

    static func compute(xp rawXp: Int) -> DabingBondInfo {
        let xp = max(0, rawXp)
        let level = 1 + xp / 25
        let title = titles[min(titles.count - 1, level - 1)]
        return DabingBondInfo(level: level, xp: xp, progressInLevel: xp % 25, nextLevelXp: 25, title: title)
    }
}

struct DabingPetProfile: Codable, Equatable, Sendable {
    private static let storageKey = "xiaoya.nativeDabingPet.profile.v1"

    var visible: Bool = true
    var scarfId: String = "classic"
    var mood: Double = 86
    var energy: Double = 82
    var hydration: Double = 78
    var fluff: Double = 84
    var bondXp: Int = 12
    var streakDays: Int = 0
    var lastCheckInDate: String? = nil
    var offsetXFromRight: Double = 28
    var offsetYFromBottom: Double = 86
    var flipX: Bool = false

    static func load() -> DabingPetProfile {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(DabingPetProfile.self, from: data) else {
            return DabingPetProfile()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

enum DabingPetMode: Equatable, Sendable {
    case sleep
    case rest
    case curious
    case happy
    case play
    case snack
    case patrol
    case drink
    case groom

    var displayLabel: String {
        switch self {
        case .sleep: return "打盹中"
        case .rest: return "乖乖陪你"
        case .curious: return "好奇张望"
        case .happy: return "超开心"
        case .play: return "玩毛线球"
        case .snack: return "吃零食"
        case .patrol: return "巡逻散步中"
        case .drink: return "喝温水中"
        case .groom: return "梳毛中"
        }
    }
}

struct DabingParticle: Identifiable {
    enum Kind { case heart, star, zzz, drop, dust }
    let id = UUID()
    let kind: Kind
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
    var life: Double = 0
    var maxLife: Double
    var size: Double
}

struct DabingYarnBall {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
    var radius: Double = 12
    var rotation: Double = 0
}

struct DabingSnackFlight {
    let emoji: String
    let line: String
    var progress: Double = 0
}

// MARK: - Dabing State Controller (No Per-Frame UserDefaults I/O)

@MainActor
final class NativeDabingPetController: ObservableObject {
    @Published var profile: DabingPetProfile = DabingPetProfile.load()
    @Published var mode: DabingPetMode = .rest
    @Published var speechText: String? = nil
    @Published var isHovered: Bool = false
    @Published var showScarfTray: Bool = false
    @Published var playCombo: Int = 0
    @Published var focusActive: Bool = false
    @Published var particles: [DabingParticle] = []
    @Published var yarnBall: DabingYarnBall? = nil
    @Published var snackFlight: DabingSnackFlight? = nil

    private var modeUntil: Date? = nil
    private var patrolTargetOffsetFromRight: Double? = nil
    private var speechDismissTask: Task<Void, Never>? = nil
    private var lastTickTime: Date = Date()
    private var zzzAccum: Double = 0
    private var dustAccum: Double = 0
    private var actionElapsed: Double = 0

    static let canvasWidth: CGFloat = 200
    static let canvasHeight: CGFloat = 164

    private static let snacks: [(emoji: String, line: String)] = [
        ("🍎", "咔嚓咔嚓！苹果脆片真香～"),
        ("🍑", "唔姆唔姆，桃子味好好吃！"),
        ("🍊", "酸酸甜甜，元气满满啦！"),
        ("🍐", "润润嗓子，陪你继续加油！"),
    ]

    private static let petLines = [
        "嘿嘿，摸头最舒服啦～",
        "尾巴摇起来啦，最喜欢你了！",
        "贴贴！再摸一下好不好？",
        "大饼感觉充满了能量！",
    ]
    private static let wakeLines = [
        "唔…睡得好香呀，伸个懒腰！",
        "早呀！大饼醒过来陪你啦～",
        "揉揉眼睛，今天也要开心学习哦！",
    ]
    private static let focusLines = [
        "嘘～大饼乖乖趴着，陪你专心长大",
        "认真的时候最酷啦，大饼帮你守着角落",
        "加油加油，大饼等你这轮结束一起玩！",
    ]
    private static let sleepLines = [
        "呼呼…去梦里追毛线球啦…",
        "困困的，先打个小盹哦…",
        "大饼在角落里安心睡着啦",
    ]

    var bondInfo: DabingBondInfo {
        DabingBondInfo.compute(xp: profile.bondXp)
    }

    var scarfStyle: DabingScarfStyle {
        DabingScarfStyle.resolve(profile.scarfId)
    }

    var isCheckedInToday: Bool {
        profile.lastCheckInDate == Self.todayDateKey()
    }

    func persistProfile() {
        profile.save()
    }

    func toggleVisible() {
        profile.visible.toggle()
        if profile.visible {
            triggerHappy("大饼跑出来陪你啦！", xpGain: 2, moodGain: 4)
        } else {
            showScarfTray = false
            isHovered = false
            persistProfile()
        }
    }

    func say(_ text: String, duration: Double = 3.2) {
        speechDismissTask?.cancel()
        speechText = text
        speechDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled else { return }
            self.speechText = nil
        }
    }

    func setFocusActive(_ active: Bool) {
        guard active != focusActive else { return }
        focusActive = active
        if active {
            yarnBall = nil
            patrolTargetOffsetFromRight = nil
            mode = .sleep
            modeUntil = nil
            say(Self.focusLines.randomElement() ?? "嘘～大饼乖乖陪你专注", duration: 3.4)
        }
    }

    func celebrateFocusComplete() {
        focusActive = false
        triggerHappy("太棒啦！！刚刚完成一轮专注，大饼为你欢呼！亲密 +10", xpGain: 10, moodGain: 15, duration: 4.2)
    }

    func celebrateTaskComplete(title: String) {
        guard profile.visible else { return }
        triggerHappy("完成「\(title)」啦！大饼给你比个心～", xpGain: 4, moodGain: 8, duration: 3.4)
    }

    func cancelPatrolForDrag() {
        patrolTargetOffsetFromRight = nil
        if mode == .sleep || mode == .patrol {
            mode = .curious
            say("哎呀被抱起来啦，要带我去哪个角落？", duration: 2.2)
        }
    }

    func commitDragPosition(offsetFromRight: Double, offsetFromBottom: Double, facingLeft: Bool?) {
        profile.offsetXFromRight = offsetFromRight
        profile.offsetYFromBottom = offsetFromBottom
        if let facingLeft {
            profile.flipX = facingLeft
        }
        persistProfile()
    }

    func handleTapOnPet() {
        if focusActive {
            spawnParticles(.heart, count: 3)
            say(Self.focusLines.randomElement() ?? "嘘～专注中哦", duration: 2.8)
            return
        }
        if mode == .sleep {
            mode = .curious
            modeUntil = Date().addingTimeInterval(4.0)
            spawnParticles(.star, count: 3)
            say(Self.wakeLines.randomElement() ?? "大饼醒过来啦！")
        } else if mode == .play {
            batYarnBall()
        } else {
            triggerHappy(Self.petLines.randomElement() ?? "摸头最舒服啦～", xpGain: 2, moodGain: 6)
        }
    }

    func performDailyCheckIn() {
        let today = Self.todayDateKey()
        if profile.lastCheckInDate == today {
            triggerHappy("今天已经打过卡啦（连续 \(profile.streakDays) 天），大饼给你比个心！", xpGain: 1, moodGain: 4)
            return
        }
        let prevLevel = bondInfo.level
        let yesterday = Self.yesterdayDateKey()
        profile.streakDays = (profile.lastCheckInDate == yesterday) ? (profile.streakDays + 1) : 1
        profile.lastCheckInDate = today
        let reward = 15 + min(10, max(0, (profile.streakDays - 1) * 2))
        profile.bondXp += reward
        profile.mood = min(100, profile.mood + 14)
        profile.energy = min(100, profile.energy + 10)
        mode = .happy
        modeUntil = Date().addingTimeInterval(4.2)
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        spawnParticles(.star, count: 8)
        spawnParticles(.heart, count: 6)
        let lvNote = bondInfo.level > prevLevel ? " 升级为 Lv.\(bondInfo.level)「\(bondInfo.title)」！" : ""
        say("✨ 今日打卡成功！连续 \(profile.streakDays) 天，亲密 +\(reward)！\(lvNote)", duration: 4.2)
        persistProfile()
    }

    func togglePatrol(stageWidth: CGFloat) {
        if focusActive {
            say("专注中大饼先乖乖守在角落，结束再去散步哦～")
            return
        }
        if mode == .patrol {
            mode = .rest
            patrolTargetOffsetFromRight = nil
            modeUntil = nil
            say("好呀，停下来歇一歇～", duration: 2.2)
            persistProfile()
            return
        }
        let maxOffset = max(60.0, Double(stageWidth - Self.canvasWidth - 28))
        let current = profile.offsetXFromRight
        let target: Double = current > maxOffset * 0.5
            ? Double.random(in: 24...max(44, maxOffset * 0.34))
            : Double.random(in: max(44, maxOffset * 0.66)...maxOffset)
        mode = .patrol
        patrolTargetOffsetFromRight = target
        modeUntil = Date().addingTimeInterval(15)
        yarnBall = nil
        profile.mood = min(100, profile.mood + 5)
        profile.energy = max(20, profile.energy - 3)
        profile.bondXp += 2
        say("哒哒哒～大饼去桌面巡逻散个步！")
        persistProfile()
    }

    func startOrBatYarn() {
        if focusActive {
            say("正在专注中呢，等这轮专注结束大饼再陪你玩毛线球！")
            return
        }
        if mode == .play, yarnBall != nil {
            batYarnBall()
            return
        }
        mode = .play
        playCombo = 1
        patrolTargetOffsetFromRight = nil
        modeUntil = Date().addingTimeInterval(14)
        yarnBall = DabingYarnBall(x: 42, y: 66, vx: 78, vy: -125)
        profile.mood = min(100, profile.mood + 8)
        profile.energy = max(20, profile.energy - 4)
        profile.bondXp += 3
        spawnParticles(.star, count: 4, x: 48, y: 72)
        say("耶！毛线球来啦，点毛线球或大饼一起颠球！")
        persistProfile()
    }

    func batYarnBall() {
        guard var ball = yarnBall else {
            startOrBatYarn()
            return
        }
        playCombo += 1
        modeUntil = Date().addingTimeInterval(12)
        ball.vx = (ball.x < Double(Self.canvasWidth) * 0.5 ? 1 : -1) * Double.random(in: 85...135)
        ball.vy = -Double.random(in: 135...185)
        yarnBall = ball
        profile.bondXp += 1
        spawnParticles(.star, count: 5, x: ball.x, y: ball.y)
        say("接住啦！漂亮！（连颠 ×\(playCombo)）", duration: 2.2)
        persistProfile()
    }

    func feedSnack() {
        let pick = Self.snacks.randomElement() ?? Self.snacks[0]
        mode = .snack
        modeUntil = Date().addingTimeInterval(3.2)
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        snackFlight = DabingSnackFlight(emoji: pick.emoji, line: pick.line, progress: 0)
        profile.mood = min(100, profile.mood + 7)
        profile.energy = min(100, profile.energy + 14)
        profile.bondXp += 3
        persistProfile()
    }

    func drinkWater() {
        mode = .drink
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(3.6)
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        profile.hydration = min(100, profile.hydration + 26)
        profile.energy = min(100, profile.energy + 8)
        profile.mood = min(100, profile.mood + 5)
        profile.bondXp += 3
        spawnParticles(.drop, count: 6, x: 64, y: 112)
        say("咕嘟咕嘟～小朋友也要记得喝口温水哦！", duration: 3.4)
        persistProfile()
    }

    func groomCoat() {
        mode = .groom
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(3.6)
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        profile.fluff = min(100, profile.fluff + 28)
        profile.mood = min(100, profile.mood + 10)
        profile.bondXp += 3
        spawnParticles(.star, count: 5)
        spawnParticles(.heart, count: 4)
        say("毛线梳得蓬松软乎乎，好舒服呀～", duration: 3.4)
        persistProfile()
    }

    func toggleSleep() {
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        if mode == .sleep {
            mode = .curious
            modeUntil = Date().addingTimeInterval(4.5)
            spawnParticles(.star, count: 3)
            say(Self.wakeLines.randomElement() ?? "大饼醒啦！")
        } else {
            mode = .sleep
            modeUntil = nil
            say(Self.sleepLines.randomElement() ?? "呼呼…先打个小盹")
        }
    }

    func selectScarf(_ style: DabingScarfStyle) {
        profile.scarfId = style.id
        showScarfTray = false
        triggerHappy("换上「\(style.name)」围巾啦，好看吗？", xpGain: 2, moodGain: 6)
    }

    func triggerHappy(_ line: String, xpGain: Int = 2, moodGain: Double = 6, duration: Double = 3.0) {
        let prevLevel = bondInfo.level
        mode = .happy
        modeUntil = Date().addingTimeInterval(duration)
        yarnBall = nil
        patrolTargetOffsetFromRight = nil
        profile.mood = min(100, profile.mood + moodGain)
        profile.bondXp += xpGain
        spawnParticles(.heart, count: 5)
        spawnParticles(.star, count: 4)
        if bondInfo.level > prevLevel {
            say("🎉 升级啦！亲密达到 Lv.\(bondInfo.level)「\(bondInfo.title)」！", duration: duration + 0.8)
        } else {
            say(line, duration: duration)
        }
        persistProfile()
    }

    func stepAnimation(now: Date, stageWidth: CGFloat, isDragging: Bool) {
        let dt = min(0.05, max(0.001, now.timeIntervalSince(lastTickTime)))
        lastTickTime = now

        if let until = modeUntil, now >= until {
            let wasPatrol = (mode == .patrol)
            modeUntil = nil
            yarnBall = nil
            patrolTargetOffsetFromRight = nil
            mode = focusActive ? .sleep : .rest
            if wasPatrol { persistProfile() }
        }

        if mode == .sleep {
            profile.energy = min(100, profile.energy + dt * 0.35)
            zzzAccum += dt
            if zzzAccum >= 1.5 {
                zzzAccum = 0
                spawnParticles(.zzz, count: 1, x: Double(Self.canvasWidth) * 0.58, y: Double(Self.canvasHeight) * 0.40)
            }
        }

        if mode == .patrol, !isDragging, let target = patrolTargetOffsetFromRight {
            let maxOffset = max(40.0, Double(stageWidth - Self.canvasWidth - 20))
            let delta = target - profile.offsetXFromRight
            let step = 78.0 * dt
            if abs(delta) <= step + 2 {
                profile.offsetXFromRight = min(maxOffset, max(16, target))
                patrolTargetOffsetFromRight = nil
                mode = .rest
                modeUntil = nil
                say("巡逻完毕！桌面一切安全，乖乖坐好～", duration: 2.5)
                persistProfile()
            } else {
                let dir: Double = delta > 0 ? 1 : -1
                profile.offsetXFromRight = min(maxOffset, max(16, profile.offsetXFromRight + dir * step))
                // Larger offsetXFromRight = moving LEFT on screen -> flipX = true
                profile.flipX = (dir > 0)
                dustAccum += dt
                if dustAccum >= 0.32 {
                    dustAccum = 0
                    spawnParticles(.dust, count: 1, x: Double(Self.canvasWidth) * (profile.flipX ? 0.66 : 0.34), y: Double(Self.canvasHeight) - 14)
                }
            }
        }

        if mode == .drink || mode == .groom {
            actionElapsed += dt
        }

        if mode == .play, var ball = yarnBall {
            ball.vy += 320 * dt
            ball.x += ball.vx * dt
            ball.y += ball.vy * dt
            ball.rotation += ball.vx * 0.03 * dt
            let floorY = Double(Self.canvasHeight) - 20
            if ball.y + ball.radius > floorY {
                ball.y = floorY - ball.radius
                ball.vy = -abs(ball.vy) * 0.72
                ball.vx *= 0.90
                if abs(ball.vy) < 30 { ball.vy = -90 }
            }
            if ball.x - ball.radius < 12 {
                ball.x = 12 + ball.radius
                ball.vx = abs(ball.vx) * 0.85
            } else if ball.x + ball.radius > Double(Self.canvasWidth) - 12 {
                ball.x = Double(Self.canvasWidth) - 12 - ball.radius
                ball.vx = -abs(ball.vx) * 0.85
            }
            profile.flipX = ball.x < Double(Self.canvasWidth) * 0.5
            yarnBall = ball
        }

        if var sf = snackFlight {
            sf.progress += dt * 1.45
            if sf.progress >= 1.0 {
                snackFlight = nil
                spawnParticles(.heart, count: 4)
                spawnParticles(.star, count: 5)
                say(sf.line, duration: 3.0)
            } else {
                snackFlight = sf
            }
        }

        if !particles.isEmpty {
            particles = particles.compactMap { p in
                var next = p
                next.life += dt
                guard next.life < next.maxLife else { return nil }
                let prog = next.life / next.maxLife
                if next.kind == .zzz {
                    next.x += sin(prog * 5) * 10 * dt
                    next.y -= 24 * dt
                } else if next.kind == .dust {
                    next.x += next.vx * dt
                    next.y -= 10 * dt
                } else {
                    next.x += next.vx * dt
                    next.y += next.vy * dt
                    next.vy += 45 * dt
                }
                return next
            }
        }
    }

    var currentActionElapsed: Double { actionElapsed }

    private func spawnParticles(_ kind: DabingParticle.Kind, count: Int, x: Double = 100, y: Double = 82) {
        for _ in 0..<count {
            let angle = -Double.pi / 2 + Double.random(in: -0.7...0.7)
            let speed = kind == .dust ? Double.random(in: 16...32) : Double.random(in: 26...64)
            particles.append(
                DabingParticle(
                    kind: kind,
                    x: x + Double.random(in: -14...14),
                    y: y + Double.random(in: -8...8),
                    vx: cos(angle) * speed,
                    vy: sin(angle) * speed - (kind == .dust ? 4 : 10),
                    maxLife: kind == .dust ? Double.random(in: 0.45...0.7) : Double.random(in: 0.85...1.45),
                    size: kind == .zzz ? Double.random(in: 11...15) : kind == .dust ? Double.random(in: 5...9) : Double.random(in: 10...15)
                )
            )
        }
    }

    private static func todayDateKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func yesterdayDateKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let y = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        return f.string(from: y)
    }
}

// MARK: - Floating Liquid Glass Dabing Overlay (Zero-Jitter Global Coordinate Drag)

@MainActor
struct NativeDabingPetOverlay: View {
    @ObservedObject var controller: NativeDabingPetController
    let isEditingDesktop: Bool
    let accent: Color
    let primaryInk: Color

    @State private var isDragging = false
    @State private var liveDragDelta: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            if controller.profile.visible {
                let maxFromRight = max(20.0, Double(proxy.size.width - NativeDabingPetController.canvasWidth - 20))
                let maxFromBottom = max(86.0, Double(proxy.size.height - NativeDabingPetController.canvasHeight - 64))
                let effectiveRight = min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(liveDragDelta.width)))
                let effectiveBottom = min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(liveDragDelta.height)))

                ZStack(alignment: .bottomTrailing) {
                    Color.clear

                    petCluster(
                        stageWidth: proxy.size.width,
                        maxFromRight: maxFromRight,
                        maxFromBottom: maxFromBottom
                    )
                    .padding(.trailing, CGFloat(effectiveRight))
                    .padding(.bottom, CGFloat(effectiveBottom))
                    .opacity(isEditingDesktop ? 0.35 : 1.0)
                    .allowsHitTesting(!isEditingDesktop)
                }
                .coordinateSpace(name: "dabingStage")
            }
        }
    }

    private func petCluster(stageWidth: CGFloat, maxFromRight: Double, maxFromBottom: Double) -> some View {
        VStack(spacing: 6) {
            if let speech = controller.speechText, !speech.isEmpty {
                Text(speech)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 220)
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if controller.isHovered && !isDragging {
                careStatusCard
            }

            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let displayFlipX: Bool = {
                    if isDragging && abs(liveDragDelta.width) > 10 {
                        return liveDragDelta.width < 0
                    }
                    return controller.profile.flipX
                }()
                DabingSpriteCanvas(
                    timeSec: timeline.date.timeIntervalSinceReferenceDate,
                    mode: controller.mode,
                    scarf: controller.scarfStyle,
                    flipX: displayFlipX,
                    actionElapsed: controller.currentActionElapsed,
                    yarnBall: controller.yarnBall,
                    snackFlight: controller.snackFlight,
                    particles: controller.particles
                )
                .frame(width: NativeDabingPetController.canvasWidth, height: NativeDabingPetController.canvasHeight)
                .scaleEffect(isDragging ? 1.04 : 1.0)
                .contentShape(Rectangle())
                .onChange(of: timeline.date) { _, newDate in
                    controller.stepAnimation(now: newDate, stageWidth: stageWidth, isDragging: isDragging)
                }
                .onTapGesture {
                    controller.handleTapOnPet()
                }
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .named("dabingStage"))
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                controller.cancelPatrolForDrag()
                            }
                            liveDragDelta = value.translation
                        }
                        .onEnded { value in
                            let finalRight = min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(value.translation.width)))
                            let finalBottom = min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(value.translation.height)))
                            let facingLeft: Bool? = abs(value.translation.width) > 10 ? (value.translation.width < 0) : nil
                            liveDragDelta = .zero
                            isDragging = false
                            controller.commitDragPosition(
                                offsetFromRight: finalRight,
                                offsetFromBottom: finalBottom,
                                facingLeft: facingLeft
                            )
                        }
                )
            }

            if controller.isHovered && !isDragging {
                if controller.showScarfTray {
                    scarfTrayView
                }
                actionBar(stageWidth: stageWidth)
            }
        }
        .onHover { hovering in
            controller.isHovered = hovering
            if !hovering {
                controller.showScarfTray = false
            }
        }
    }

    private var careStatusCard: some View {
        let bond = controller.bondInfo
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("大饼 · \(controller.mode.displayLabel)")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(primaryInk)
                Spacer()
                Text("Lv.\(bond.level) \(bond.title)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(accent.opacity(0.14), in: Capsule())
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                miniMeter("心情", value: controller.profile.mood, color: Color(red: 0.89, green: 0.42, blue: 0.55))
                miniMeter("精力", value: controller.profile.energy, color: Color(red: 0.06, green: 0.72, blue: 0.50))
                miniMeter("水分", value: controller.profile.hydration, color: Color(red: 0.01, green: 0.52, blue: 0.78))
                miniMeter("蓬松", value: controller.profile.fluff, color: Color(red: 0.85, green: 0.47, blue: 0.02))
            }

            Text(controller.isCheckedInToday
                 ? "今日已打卡 · 连续 \(controller.profile.streakDays) 天 · 围巾：\(controller.scarfStyle.name)"
                 : "今日未打卡 · 点「打卡」领亲密奖励")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(primaryInk.opacity(0.68))
                .lineLimit(1)
        }
        .padding(10)
        .frame(width: 218)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func miniMeter(_ label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.75))
                Spacer()
                Text("\(Int(round(value)))")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(primaryInk.opacity(0.7))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(color).frame(width: g.size.width * min(1, max(0, value / 100)))
                }
            }
            .frame(height: 4)
        }
    }

    private var scarfTrayView: some View {
        HStack(spacing: 7) {
            ForEach(DabingScarfStyle.all) { style in
                let active = style.id == controller.profile.scarfId
                Button {
                    controller.selectScarf(style)
                } label: {
                    Circle()
                        .fill(style.main)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle().stroke(active ? Color.white : Color.white.opacity(0.55), lineWidth: active ? 2.4 : 1)
                        )
                        .shadow(color: active ? style.main.opacity(0.5) : .clear, radius: 4)
                }
                .buttonStyle(.plain)
                .help(style.name)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .xiaoyaLiquidGlass(in: Capsule())
    }

    private func actionBar(stageWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                petChip(controller.isCheckedInToday ? "已打卡" : "打卡", highlight: !controller.isCheckedInToday) {
                    controller.performDailyCheckIn()
                }
                petChip(controller.mode == .patrol ? "停下" : "散步") {
                    controller.togglePatrol(stageWidth: stageWidth)
                }
                petChip("玩球") {
                    controller.startOrBatYarn()
                }
                petChip("零食") {
                    controller.feedSnack()
                }
                petChip("喝水") {
                    controller.drinkWater()
                }
            }
            HStack(spacing: 4) {
                petChip("梳毛") {
                    controller.groomCoat()
                }
                petChip(controller.mode == .sleep ? "叫醒" : "打盹") {
                    controller.toggleSleep()
                }
                petChip("围巾") {
                    controller.showScarfTray.toggle()
                }
                petChip("收起") {
                    controller.toggleVisible()
                }
            }
        }
        .padding(7)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func petChip(_ title: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(highlight ? Color.white : primaryInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(highlight ? accent : Color.white.opacity(0.45), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Faithful 1:1 Knitted Plush Dabing Canvas Renderer (ported from dabing_sprite.js)

private struct DabingSpriteCanvas: View {
    let timeSec: Double
    let mode: DabingPetMode
    let scarf: DabingScarfStyle
    let flipX: Bool
    let actionElapsed: Double
    let yarnBall: DabingYarnBall?
    let snackFlight: DabingSnackFlight?
    let particles: [DabingParticle]

    private let greyLight = Color(red: 0.863, green: 0.851, blue: 0.839)
    private let greyMain = Color(red: 0.784, green: 0.773, blue: 0.765)
    private let greyDark = Color(red: 0.671, green: 0.655, blue: 0.643)
    private let greyStroke = Color(red: 0.431, green: 0.412, blue: 0.400)
    private let knitMark = Color(red: 0.384, green: 0.361, blue: 0.345, opacity: 0.22)
    private let whiteMain = Color(red: 0.969, green: 0.957, blue: 0.933)
    private let whiteShade = Color(red: 0.902, green: 0.882, blue: 0.847)
    private let whiteKnit = Color(red: 0.651, green: 0.620, blue: 0.573, opacity: 0.24)
    private let blueSoft = Color(red: 0.647, green: 0.788, blue: 0.827)
    private let blueShade = Color(red: 0.533, green: 0.694, blue: 0.741)
    private let blueKnit = Color(red: 0.306, green: 0.471, blue: 0.518, opacity: 0.22)
    private let tasselLight = Color(red: 0.667, green: 0.659, blue: 0.667)
    private let tasselDark = Color(red: 0.529, green: 0.518, blue: 0.525)
    private let brown = Color(red: 0.541, green: 0.384, blue: 0.294)
    private let eyeDark = Color(red: 0.141, green: 0.078, blue: 0.051)
    private let eyeRim = Color(red: 0.357, green: 0.208, blue: 0.125)
    private let blush = Color(red: 0.957, green: 0.596, blue: 0.494, opacity: 0.26)

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width * 0.5
            let groundY = size.height - 18

            switch mode {
            case .patrol:
                drawSideWalkingDabing(in: &ctx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX)
            case .happy, .play, .snack:
                let hopX: CGFloat = (mode == .play && yarnBall != nil)
                    ? max(-14, min(14, CGFloat((yarnBall!.x - Double(cx)) * 0.22)))
                    : 0
                drawFrontCheeringDabing(in: &ctx, x: cx + hopX, y: groundY, scale: 0.98)
            case .sleep, .rest, .curious, .drink, .groom:
                drawCurledCompanionDabing(in: &ctx, x: cx, y: groundY, scale: 1.02, flipX: mode == .drink ? false : flipX)
            }

            if mode == .drink {
                drawWaterBowl(in: &ctx, x: cx - 50, y: groundY - 4)
            } else if mode == .groom {
                drawGroomBrush(in: &ctx, x: cx + CGFloat(sin(actionElapsed * 7.5) * 22), y: groundY - 56)
            }

            if mode == .play, let ball = yarnBall {
                var bCtx = ctx
                bCtx.translateBy(x: ball.x, y: ball.y)
                bCtx.rotate(by: .radians(ball.rotation))
                let r = CGFloat(ball.radius)
                bCtx.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(scarf.main))
                var t1 = Path()
                t1.addArc(center: CGPoint(x: -2, y: -2), radius: r * 0.65, startAngle: .radians(0.2), endAngle: .radians(2.4), clockwise: false)
                bCtx.stroke(t1, with: .color(.white.opacity(0.68)), lineWidth: 1.6)
                var t2 = Path()
                t2.addArc(center: CGPoint(x: 3, y: 2), radius: r * 0.55, startAngle: .radians(3.3), endAngle: .radians(5.6), clockwise: false)
                bCtx.stroke(t2, with: .color(.white.opacity(0.68)), lineWidth: 1.6)
            }

            if let sf = snackFlight {
                let u = min(1, max(0, sf.progress))
                let sx = 28 + (cx - 28) * u
                let sy = 36 + (groundY - 56 - 36) * u - sin(u * .pi) * 52
                ctx.draw(Text(sf.emoji).font(.system(size: 21)), at: CGPoint(x: sx, y: sy))
            }

            for p in particles {
                let alpha = max(0, 1 - p.life / p.maxLife)
                var pCtx = ctx
                pCtx.opacity = alpha
                switch p.kind {
                case .dust:
                    let r = CGFloat(p.size * (0.6 + (p.life / p.maxLife) * 0.5))
                    pCtx.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color(red: 0.71, green: 0.77, blue: 0.73).opacity(0.55))
                    )
                case .heart:
                    pCtx.draw(Text("♥").font(.system(size: p.size, weight: .bold)).foregroundStyle(Color(red: 0.89, green: 0.42, blue: 0.55)), at: CGPoint(x: p.x, y: p.y))
                case .star:
                    pCtx.draw(Text("✦").font(.system(size: p.size, weight: .bold)).foregroundStyle(Color(red: 0.89, green: 0.65, blue: 0.18)), at: CGPoint(x: p.x, y: p.y))
                case .zzz:
                    pCtx.draw(Text("z").font(.system(size: p.size, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.36, green: 0.49, blue: 0.58)), at: CGPoint(x: p.x, y: p.y))
                case .drop:
                    pCtx.draw(Text("💧").font(.system(size: p.size)), at: CGPoint(x: p.x, y: p.y))
                }
            }
        }
    }

    // MARK: 1. Authentic Side-Profile Walking Pose (facing +X, flipped when walking left)

    private func drawSideWalkingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool) {
        let walkCycle = timeSec * 11.5
        let swing = sin(walkCycle) * 0.36
        let jumpZ = CGFloat(abs(sin(walkCycle))) * 5.0
        let wag = sin(timeSec * 10.5) * 0.30
        let scarfSway = sin(timeSec * 8.0) * 0.11
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Ground shadow
        let shScale = max(0.68, 1.0 - jumpZ * 0.012)
        ctx.fill(
            Path(ellipseIn: CGRect(x: -38 * s * shScale, y: 4 * s - 11 * s * shScale, width: 76 * s * shScale, height: 22 * s * shScale)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
        )

        ctx.translateBy(x: 0, y: -jumpZ * s)
        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        // Far pair of flared bell-bottom legs
        drawFlaredKnitLeg(in: &ctx, x: -21 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: -swing * 0.85 + 0.18, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 15 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: swing * 0.85 - 0.06, isBack: true)

        // Curved knitted tail with glacier-blue pom-tip
        var tailCtx = ctx
        tailCtx.translateBy(x: -32 * s, y: -44 * s)
        tailCtx.rotate(by: .radians(-0.42 + wag))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -22 * s, y: -3 * s), control: CGPoint(x: -14 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -12 * s, y: 6 * s), control: CGPoint(x: -24 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -26.5 * s, y: -9.5 * s, width: 17 * s, height: 17 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -25 * s, y: -9 * s, width: 28 * s, height: 16 * s), step: 4.8 * s, color: knitMark)
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Authentic curved saddle-back knitted torso + upright cylindrical neck
        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -31 * s, y: -44 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 6 * s, y: -46 * s), control: CGPoint(x: -10 * s, y: -37 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 10 * s, y: -66 * s), control: CGPoint(x: 9 * s, y: -58 * s))
        torsoPath.addLine(to: CGPoint(x: 27 * s, y: -65 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 30 * s, y: -37 * s), control: CGPoint(x: 30 * s, y: -52 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 12 * s, y: -19 * s), control: CGPoint(x: 28 * s, y: -20 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -26 * s, y: -23 * s), control: CGPoint(x: -12 * s, y: -18 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -31 * s, y: -44 * s), control: CGPoint(x: -37 * s, y: -31 * s))
        torsoPath.closeSubpath()

        ctx.fill(
            torsoPath,
            with: .linearGradient(
                Gradient(colors: [greyLight, greyMain, greyDark]),
                startPoint: CGPoint(x: -34 * s, y: -64 * s),
                endPoint: CGPoint(x: 30 * s, y: -18 * s)
            )
        )
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -39 * s, y: -53 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -47 * s, width: 22 * s, height: 28 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -36 * s, y: -68 * s, width: 70 * s, height: 52 * s), step: 5.4 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // Near pair of flared bell-bottom legs
        drawFlaredKnitLeg(in: &ctx, x: -23 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: swing + 0.16, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 10 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: -swing - 0.04, isBack: false)

        // Knotted 2-tail scarf with grey yarn tassels around upright neck
        drawTwoTailScarf(in: &ctx, x: 19 * s, y: -54 * s, s: 28 * s, sway: scarfSway, longLen: 44 * s, shortLen: 21 * s, strokeW: strokeW)

        // Upright Real-Dabing Head FACING RIGHT (+X)!
        var headCtx = ctx
        headCtx.translateBy(x: 22 * s, y: -73 * s)
        headCtx.rotate(by: .radians(-0.08 + sin(walkCycle * 2) * 0.03))

        let headRect = CGRect(x: -19.5 * s, y: -20 * s, width: 39 * s, height: 38 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(
            headPath,
            with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 21 * s)
        )
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        // Big protruding ivory-white knitted muzzle ON THE RIGHT (+15.5)
        let muzRect = CGRect(x: 1 * s, y: -7.2 * s, width: 29 * s, height: 24.4 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(
            muzPath,
            with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s)
        )
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.8 * s, color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Cocoa oval nose + stitched smile on the right
        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: -2.6 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 24 * s, y: 3.5 * s))
        smile.addQuadCurve(to: CGPoint(x: 23 * s, y: 9.5 * s), control: CGPoint(x: 25 * s, y: 7.5 * s))
        smile.move(to: CGPoint(x: 14 * s, y: 8.2 * s))
        smile.addQuadCurve(to: CGPoint(x: 28.5 * s, y: 7.2 * s), control: CGPoint(x: 22 * s, y: 14 * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        // Happy walking eyes
        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.5 * s, r: 3.3 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 18.5 * s, y: -8.5 * s, r: 2.5 * s, style: .happy)

        // Stitched cocoa eyebrow
        var brow = Path()
        brow.addArc(center: CGPoint(x: 2.5 * s, y: -10.5 * s), radius: 5.2 * s, startAngle: .radians(-.pi * 0.92), endAngle: .radians(-.pi * 0.35), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))

        // Long folded teardrop ear swinging behind
        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -8 * s, s: 38 * s, rot: 0.24 + sin(walkCycle) * 0.08, dir: -1, strokeW: strokeW)
    }

    // MARK: 2. Authentic Front Cheering Pose (Happy / Play / Snack)

    private func drawFrontCheeringDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let jumpZ = CGFloat(abs(sin(timeSec * 8.5))) * 16.0
        let wag = sin(timeSec * 20) * 0.30
        let cheerWave = sin(timeSec * 16) * 0.40
        let scarfSway = sin(timeSec * 12) * 0.14
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        let shScale = max(0.66, 1.0 - jumpZ * 0.012)
        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s * shScale, y: 4 * s - 10 * s * shScale, width: 72 * s * shScale, height: 20 * s * shScale)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
        )

        ctx.translateBy(x: 0, y: -jumpZ * s)

        // Wagging tail behind
        var tailCtx = ctx
        tailCtx.translateBy(x: 19 * s, y: -36 * s)
        tailCtx.rotate(by: .radians(0.55 + wag * 1.2))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.80)

        // Standing back legs
        drawFlaredKnitLeg(in: &ctx, x: -13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: 0.10, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: -0.10, isBack: true)

        // Front rounded torso + centered glacier-blue chest patch
        let torsoRect = CGRect(x: -22 * s, y: -54 * s, width: 44 * s, height: 37 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 18 * s)
        ctx.fill(
            torsoPath,
            with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -22 * s, y: -54 * s), endPoint: CGPoint(x: 22 * s, y: -17 * s))
        )
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -13.5 * s, y: -48.5 * s, width: 27 * s, height: 29 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Joyfully raised waving arms
        for side in [-1.0, 1.0] {
            var armCtx = ctx
            armCtx.translateBy(x: CGFloat(side) * 20 * s, y: -41 * s)
            armCtx.rotate(by: .radians(side * (-2.18 + cheerWave)))
            drawFlaredKnitLeg(in: &armCtx, x: 0, y: 0, w: 15.5 * s, h: 26 * s, angle: 0, isBack: false)
        }

        // Scarf
        drawTwoTailScarf(in: &ctx, x: 0, y: -52 * s, s: 28 * s, sway: scarfSway, longLen: 38 * s, shortLen: 19 * s, strokeW: strokeW)

        // Centered Head + lifted ears
        let hy = -73 * s
        drawFoldedEar(in: &ctx, x: -18 * s, y: hy - 5 * s, s: 37 * s, rot: 0.36, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &ctx, x: 18 * s, y: hy - 5 * s, s: 37 * s, rot: -0.36, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: hy - 20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        ctx.fill(
            headPath,
            with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: hy - 8 * s), startRadius: 2 * s, endRadius: 22 * s)
        )
        ctx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        ctx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        // Centered ivory muzzle
        let my = hy + 7 * s
        let muzRect = CGRect(x: -15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        ctx.fill(
            muzPath,
            with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s)
        )
        ctx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.6 * s, color: whiteKnit)
        }
        ctx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        // Nose + smile
        let ny = my - 4.2 * s
        ctx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: 0, y: ny + 8.5 * s))
        smile.move(to: CGPoint(x: -6.8 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: 6.8 * s, y: ny + 6.8 * s), control: CGPoint(x: 0, y: ny + 12.2 * s))
        ctx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        // Dual rosy cheeks
        ctx.fill(Path(ellipseIn: CGRect(x: -14.8 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 7.2 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))

        // Dual happy eyes + eyebrows
        drawKnitEye(in: &ctx, x: -7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &ctx, x: 7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)

        var bL = Path()
        bL.addArc(center: CGPoint(x: -11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.85), endAngle: .radians(-.pi * 0.30), clockwise: false)
        ctx.stroke(bL, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        var bR = Path()
        bR.addArc(center: CGPoint(x: 11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.70), endAngle: .radians(-.pi * 0.15), clockwise: false)
        ctx.stroke(bR, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
    }

    // MARK: 3. Authentic Curled Companion Pose (Sleep / Rest / Curious / Drink / Groom)

    private func drawCurledCompanionDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat, flipX: Bool) {
        let s = 44.0 * scale
        let strokeW = max(1.25, s * 0.048)
        let isSleep = (mode == .sleep || mode == .groom)
        let isCurious = (mode == .curious)
        let isRest = (!isSleep && !isCurious)

        let breatheRate = isSleep ? 1.35 : isRest ? 1.75 : 2.15
        let breatheAmp = isSleep ? 0.038 : 0.025
        let breathe = CGFloat(sin(timeSec * breatheRate)) * s * breatheAmp
        let blink = isCurious && (timeSec.truncatingRemainder(dividingBy: 4.6) > 4.44)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        if flipX { ctx.scaleBy(x: -1, y: 1) }

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -s * 1.24, y: s * 0.06 - s * 0.28, width: s * 2.48, height: s * 0.56)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.14))
        )

        // Tail tucked along right hip
        var tailCtx = ctx
        tailCtx.translateBy(x: s * 0.86, y: -s * 0.24 - breathe * 0.4)
        tailCtx.rotate(by: .radians(0.22 + (isCurious ? sin(timeSec * 2.8) * 0.16 : sin(timeSec) * 0.05)))
        let tailRect = CGRect(x: -s * 0.16, y: -s * 0.24, width: s * 0.60, height: s * 0.28)
        let tailPath = Path(ellipseIn: tailRect)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: s * 0.17, y: -s * 0.35, width: s * 0.34, height: s * 0.34)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: tailRect, step: max(2.4, s * 0.14), color: knitMark)
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.90)

        // Curled torso + glacier-blue rump & chest patches
        let bodyY = -s * 0.37 - breathe * 0.5
        let bodyRy = s * 0.45 + breathe * 0.45
        let bodyRect = CGRect(x: s * 0.05 - s * 0.96, y: bodyY - bodyRy, width: s * 1.92, height: bodyRy * 2)
        let bodyPath = Path(ellipseIn: bodyRect)
        ctx.fill(
            bodyPath,
            with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -s * 0.8, y: bodyY - bodyRy), endPoint: CGPoint(x: s * 0.8, y: bodyY + bodyRy))
        )
        ctx.drawLayer { layer in
            layer.clip(to: bodyPath)
            layer.fill(Path(ellipseIn: CGRect(x: s * 0.48, y: bodyY - bodyRy * 0.80, width: s * 0.68, height: bodyRy * 1.24)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: -s * 0.86, y: bodyY - bodyRy * 0.30, width: s * 0.60, height: bodyRy * 1.04)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: bodyRect, step: max(2.5, s * 0.155), color: knitMark)
        }
        ctx.stroke(bodyPath, with: .color(greyStroke), lineWidth: strokeW)

        // Tucked ivory knitted boots
        for (px, py, isBack) in [(s * 0.44, -s * 0.03, true), (-s * 0.82, -s * 0.04, false), (-s * 0.34, -s * 0.01, false)] {
            let pr = CGRect(x: px - s * 0.29, y: py - s * 0.16, width: s * 0.58, height: s * 0.32)
            let pPath = Path(ellipseIn: pr)
            ctx.fill(pPath, with: .color(isBack ? whiteShade : whiteMain))
            ctx.drawLayer { layer in
                layer.clip(to: pPath)
                drawKnitStitches(in: &layer, rect: pr, step: max(2.4, s * 0.15), color: whiteKnit)
            }
            ctx.stroke(pPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)
        }

        // Knotted 2-tail scarf with tassels
        var scfCtx = ctx
        scfCtx.translateBy(x: -s * 0.30, y: -s * 0.38 - breathe * 0.45)
        scfCtx.rotate(by: .radians(-0.18))
        drawTwoTailScarf(in: &scfCtx, x: 0, y: 0, s: s * 0.82, sway: sin(timeSec * 1.4) * 0.035, longLen: s * 0.30, shortLen: s * 0.20, strokeW: strokeW, longAngle: -0.35)

        // Curled Head (facing LEFT)
        var headCtx = ctx
        let headX = isCurious ? -s * 0.56 : -s * 0.62
        let headY = isCurious ? (-s * 0.72 - breathe * 0.35) : isRest ? (-s * 0.54 - breathe * 0.45) : (-s * 0.45 - breathe * 0.55)
        let headTilt = isCurious ? (0.09 + sin(timeSec * 1.4) * 0.025) : isRest ? -0.02 : (-0.08 + sin(timeSec * 1.35) * 0.015)
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headTilt))

        if isCurious {
            drawFoldedEar(in: &headCtx, x: -s * 0.34, y: -s * 0.08, s: s * 0.78, rot: 0.24, dir: -1, strokeW: strokeW)
        }

        let headRect = CGRect(x: -s * 0.46, y: -s * 0.46, width: s * 0.92, height: s * 0.88)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(
            headPath,
            with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -s * 0.12, y: -s * 0.18), startRadius: s * 0.05, endRadius: s * 0.48)
        )
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: max(2.4, s * 0.145), color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        // Protruding ivory muzzle on left
        let muzzleX = isCurious ? -s * 0.14 : -s * 0.22
        let muzzleY = s * 0.16
        let muzRect = CGRect(x: muzzleX - s * 0.34, y: muzzleY - s * 0.25, width: s * 0.68, height: s * 0.50)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(
            muzPath,
            with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: muzzleX - s * 0.08, y: muzzleY - s * 0.08), startRadius: s * 0.03, endRadius: s * 0.36)
        )
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: max(2.3, s * 0.135), color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        // Cocoa oval nose + stitched smile
        let noseX = isCurious ? -s * 0.18 : -s * 0.32
        let noseY = s * 0.07
        headCtx.fill(Path(ellipseIn: CGRect(x: noseX - s * 0.09, y: noseY - s * 0.068, width: s * 0.18, height: s * 0.136)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: noseX, y: noseY + s * 0.062))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.18), control: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.14))
        smile.move(to: CGPoint(x: noseX - s * 0.12, y: noseY + s * 0.14))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.16, y: noseY + s * 0.14), control: CGPoint(x: noseX + s * 0.02, y: noseY + s * 0.25))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.25, s * 0.038), lineCap: .round))

        // Eyebrow & blush
        var brow = Path()
        brow.addArc(center: CGPoint(x: -s * 0.12, y: -s * 0.20), radius: s * 0.105, startAngle: .radians(-.pi * 0.78), endAngle: .radians(-.pi * 0.22), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, s * 0.034), lineCap: .round))
        headCtx.fill(Path(ellipseIn: CGRect(x: -s * 0.105, y: s * 0.06, width: s * 0.17, height: s * 0.10)), with: .color(blush))

        // Eyes
        if isCurious {
            drawKnitEye(in: &headCtx, x: -s * 0.25, y: -s * 0.11, r: s * 0.068, style: blink ? .blinking : .open)
            drawKnitEye(in: &headCtx, x: s * 0.04, y: -s * 0.12, r: s * 0.072, style: blink ? .blinking : .open)
        } else if isRest {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.09, r: s * 0.074, style: .halfSquint)
        } else {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.07, r: s * 0.080, style: .sleeping)
        }

        // Front teardrop ear
        let earRot = isCurious ? -0.18 : isRest ? -0.04 : 0.08
        drawFoldedEar(in: &headCtx, x: s * 0.27, y: -s * 0.14, s: s * 0.86, rot: earRot, dir: 1, strokeW: strokeW)
    }

    // MARK: Shared Authentic Primitives (Flared Bell-Bottom Leg, Folded Ear, Two-Tail Scarf + Tassels, Eyes)

    private enum EyeStyle { case open, happy, sleeping, halfSquint, blinking }

    private func drawKnitEye(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, r: CGFloat, style: EyeStyle) {
        switch style {
        case .happy:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y + r * 0.42), radius: r * 1.18, startAngle: .radians(.pi * 1.14), endAngle: .radians(.pi * 1.86), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.5, r * 0.46), lineCap: .round))
        case .sleeping:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y - r * 0.14), radius: r * 1.18, startAngle: .radians(.pi * 0.15), endAngle: .radians(.pi * 0.85), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.5, r * 0.44), lineCap: .round))
        case .halfSquint:
            var arc = Path()
            arc.addArc(center: CGPoint(x: x, y: y + r * 0.18), radius: r * 1.08, startAngle: .radians(.pi * 1.08), endAngle: .radians(.pi * 1.92), clockwise: false)
            ctx.stroke(arc, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.4, r * 0.40), lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.36, y: y + r * 0.18 - r * 0.36, width: r * 0.72, height: r * 0.72)), with: .color(eyeDark))
        case .blinking:
            var line = Path()
            line.move(to: CGPoint(x: x - r, y: y))
            line.addLine(to: CGPoint(x: x + r, y: y))
            ctx.stroke(line, with: .color(eyeDark), style: StrokeStyle(lineWidth: max(1.3, r * 0.42), lineCap: .round))
        case .open:
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 1.08, y: y - r * 1.08, width: r * 2.16, height: r * 2.16)), with: .color(eyeRim))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.88, y: y - r * 0.88, width: r * 1.76, height: r * 1.76)), with: .color(eyeDark))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.65, y: y - r * 0.67, width: r * 0.70, height: r * 0.70)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: x + r * 0.14, y: y + r * 0.12, width: r * 0.32, height: r * 0.32)), with: .color(.white.opacity(0.55)))
        }
    }

    private func drawFlaredKnitLeg(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, angle: Double, isBack: Bool) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(angle))

        let topW = w * 0.42
        let midW = w * 0.56
        let botW = w * 0.66
        let strokeW = max(1.1, w * 0.072)

        var legPath = Path()
        legPath.move(to: CGPoint(x: -topW, y: h * 0.02))
        legPath.addQuadCurve(to: CGPoint(x: topW, y: h * 0.02), control: CGPoint(x: 0, y: -h * 0.08))
        legPath.addQuadCurve(to: CGPoint(x: botW, y: h * 0.72), control: CGPoint(x: midW * 1.02, y: h * 0.48))
        legPath.addQuadCurve(to: CGPoint(x: 0, y: h * 1.03), control: CGPoint(x: botW * 1.04, y: h * 1.02))
        legPath.addQuadCurve(to: CGPoint(x: -botW, y: h * 0.72), control: CGPoint(x: -botW * 1.04, y: h * 1.02))
        legPath.addQuadCurve(to: CGPoint(x: -topW, y: h * 0.02), control: CGPoint(x: -midW * 1.02, y: h * 0.48))
        legPath.closeSubpath()

        ctx.fill(
            legPath,
            with: .linearGradient(
                Gradient(colors: [isBack ? greyDark : greyLight, isBack ? greyDark : greyMain, greyDark]),
                startPoint: CGPoint(x: -botW, y: 0),
                endPoint: CGPoint(x: botW, y: h)
            )
        )
        ctx.drawLayer { layer in
            layer.clip(to: legPath)
            drawKnitStitches(in: &layer, rect: CGRect(x: -botW, y: 0, width: botW * 2, height: h * 0.65), step: max(2.8, w * 0.24), color: knitMark)

            var boot = Path()
            boot.move(to: CGPoint(x: -botW * 1.25, y: h * 0.56))
            boot.addQuadCurve(to: CGPoint(x: botW * 1.25, y: h * 0.56), control: CGPoint(x: 0, y: h * 0.64))
            boot.addLine(to: CGPoint(x: botW * 1.25, y: h * 1.15))
            boot.addLine(to: CGPoint(x: -botW * 1.25, y: h * 1.15))
            boot.closeSubpath()
            layer.fill(
                boot,
                with: .linearGradient(Gradient(colors: [isBack ? whiteShade : whiteMain, whiteShade]), startPoint: CGPoint(x: -botW, y: h * 0.56), endPoint: CGPoint(x: botW, y: h * 1.05))
            )
            drawKnitStitches(in: &layer, rect: CGRect(x: -botW, y: h * 0.56, width: botW * 2, height: h * 0.5), step: max(2.8, w * 0.24), color: whiteKnit)

            var seam = Path()
            seam.move(to: CGPoint(x: -botW * 1.05, y: h * 0.56))
            seam.addQuadCurve(to: CGPoint(x: botW * 1.05, y: h * 0.56), control: CGPoint(x: 0, y: h * 0.64))
            layer.stroke(seam, with: .color(Color(red: 0.51, green: 0.48, blue: 0.45).opacity(0.38)), lineWidth: max(0.85, w * 0.055))
        }
        ctx.stroke(legPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))
    }

    private func drawFoldedEar(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, s: CGFloat, rot: Double, dir: CGFloat, strokeW: CGFloat) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(rot))
        if dir < 0 { ctx.scaleBy(x: -1, y: 1) }

        var innerPath = Path()
        innerPath.move(to: .zero)
        innerPath.addCurve(to: CGPoint(x: s * 0.16, y: s * 0.78), control1: CGPoint(x: s * 0.24, y: s * 0.14), control2: CGPoint(x: s * 0.34, y: s * 0.56))
        innerPath.addCurve(to: CGPoint(x: -s * 0.12, y: s * 0.34), control1: CGPoint(x: -s * 0.02, y: s * 0.88), control2: CGPoint(x: -s * 0.16, y: s * 0.66))
        innerPath.addQuadCurve(to: CGPoint(x: -s * 0.02, y: 0), control: CGPoint(x: -s * 0.09, y: s * 0.12))
        innerPath.closeSubpath()

        ctx.fill(
            innerPath,
            with: .linearGradient(Gradient(colors: [blueSoft, blueShade]), startPoint: CGPoint(x: -s * 0.12, y: 0), endPoint: CGPoint(x: s * 0.32, y: s * 0.80))
        )
        ctx.drawLayer { layer in
            layer.clip(to: innerPath)
            drawKnitStitches(in: &layer, rect: CGRect(x: -s * 0.20, y: 0, width: s * 0.56, height: s * 0.86), step: max(2.5, s * 0.145), color: blueKnit)
        }
        ctx.stroke(innerPath, with: .color(greyStroke), lineWidth: strokeW * 0.90)

        var foldPath = Path()
        foldPath.move(to: CGPoint(x: -s * 0.02, y: -s * 0.03))
        foldPath.addCurve(to: CGPoint(x: s * 0.22, y: s * 0.72), control1: CGPoint(x: s * 0.14, y: s * 0.04), control2: CGPoint(x: s * 0.32, y: s * 0.36))
        foldPath.addCurve(to: CGPoint(x: s * 0.10, y: -s * 0.05), control1: CGPoint(x: s * 0.36, y: s * 0.52), control2: CGPoint(x: s * 0.34, y: s * 0.14))
        foldPath.closeSubpath()
        ctx.fill(foldPath, with: .color(greyMain))
        ctx.stroke(foldPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)
    }

    private func drawTwoTailScarf(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, s: CGFloat, sway: Double, longLen: CGFloat, shortLen: CGFloat, strokeW: CGFloat, longAngle: Double = 0) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // 1. Long draping tail + tassels
        var longCtx = ctx
        longCtx.translateBy(x: s * 0.22, y: s * 0.08)
        longCtx.rotate(by: .radians(longAngle + sway * 0.55))
        var longPath = Path()
        longPath.move(to: CGPoint(x: -s * 0.13, y: 0))
        longPath.addQuadCurve(to: CGPoint(x: -s * 0.16, y: longLen), control: CGPoint(x: -s * 0.08, y: longLen * 0.5))
        longPath.addLine(to: CGPoint(x: s * 0.12, y: longLen * 0.98))
        longPath.addQuadCurve(to: CGPoint(x: s * 0.11, y: 0), control: CGPoint(x: s * 0.14, y: longLen * 0.48))
        longPath.closeSubpath()
        longCtx.fill(longPath, with: .linearGradient(Gradient(colors: [scarf.main, scarf.dark, scarf.main]), startPoint: CGPoint(x: -s * 0.14, y: 0), endPoint: CGPoint(x: s * 0.14, y: longLen)))
        longCtx.stroke(longPath, with: .color(greyStroke), lineWidth: strokeW * 0.84)
        drawKnitTassels(in: &longCtx, x: -s * 0.02, y: longLen * 0.99, width: s * 0.28, len: s * 0.26, sway: sway * 0.4)

        // 2. Short fluttering tail + tassels
        var shortCtx = ctx
        shortCtx.translateBy(x: s * 0.28, y: s * 0.04)
        shortCtx.rotate(by: .radians(-0.56 + longAngle * 0.4 + sway * 1.05))
        var shortPath = Path()
        shortPath.move(to: CGPoint(x: -s * 0.09, y: -s * 0.03))
        shortPath.addQuadCurve(to: CGPoint(x: s * 0.12, y: shortLen), control: CGPoint(x: s * 0.04, y: shortLen * 0.45))
        shortPath.addLine(to: CGPoint(x: -s * 0.12, y: shortLen * 0.96))
        shortPath.addQuadCurve(to: CGPoint(x: -s * 0.14, y: s * 0.03), control: CGPoint(x: -s * 0.12, y: shortLen * 0.46))
        shortPath.closeSubpath()
        shortCtx.fill(shortPath, with: .color(scarf.main))
        shortCtx.stroke(shortPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)
        drawKnitTassels(in: &shortCtx, x: 0, y: shortLen * 0.98, width: s * 0.24, len: s * 0.22, sway: sway * 0.7)

        // 3. Soft contoured neck wrap collar
        var wrapPath = Path()
        wrapPath.move(to: CGPoint(x: -s * 0.44, y: -s * 0.18))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.42, y: -s * 0.14), control: CGPoint(x: 0, y: -s * 0.06))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.40, y: s * 0.18), control: CGPoint(x: s * 0.50, y: s * 0.02))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: s * 0.14), control: CGPoint(x: 0, y: s * 0.28))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: -s * 0.18), control: CGPoint(x: -s * 0.52, y: -s * 0.02))
        wrapPath.closeSubpath()
        ctx.fill(wrapPath, with: .linearGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), startPoint: CGPoint(x: -s * 0.44, y: -s * 0.18), endPoint: CGPoint(x: s * 0.44, y: s * 0.24)))
        ctx.stroke(wrapPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // 4. Knotted tie puff
        let knotPath = Path(ellipseIn: CGRect(x: s * 0.11, y: -s * 0.07, width: s * 0.30, height: s * 0.26))
        ctx.fill(knotPath, with: .color(scarf.main))
        ctx.stroke(knotPath, with: .color(greyStroke), lineWidth: strokeW * 0.84)

        if scarf.sparkle {
            let spA = 0.55 + 0.45 * sin(timeSec * 3.4)
            ctx.fill(Path(ellipseIn: CGRect(x: -s * 0.19, y: -s * 0.03, width: s * 0.10, height: s * 0.10)), with: .color(Color(red: 1, green: 0.98, blue: 0.88).opacity(spA)))
            ctx.fill(Path(ellipseIn: CGRect(x: s * 0.10, y: s * 0.04, width: s * 0.08, height: s * 0.08)), with: .color(Color(red: 1, green: 0.98, blue: 0.88).opacity(spA)))
        }
    }

    private func drawKnitTassels(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat, len: CGFloat, sway: Double) {
        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        ctx.rotate(by: .radians(sway))
        let strands = 6
        for i in 0..<strands {
            let t = CGFloat(i) / CGFloat(strands - 1) - 0.5
            var strand = Path()
            strand.move(to: CGPoint(x: t * width * 0.88, y: 0))
            strand.addQuadCurve(
                to: CGPoint(x: t * width * 1.24 + CGFloat(sway * 9) + (i % 2 == 0 ? 0.5 : -0.5), y: len * (0.90 + CGFloat(i % 3) * 0.06)),
                control: CGPoint(x: t * width * 1.06 + CGFloat(sway * 5), y: len * 0.52)
            )
            ctx.stroke(strand, with: .color(i % 2 == 0 ? tasselLight : tasselDark), style: StrokeStyle(lineWidth: max(1.0, width * 0.145), lineCap: .round))
        }
    }

    private func drawKnitStitches(in ctx: inout GraphicsContext, rect: CGRect, step: CGFloat, color: Color) {
        guard step >= 2.2 else { return }
        var stitches = Path()
        var row = 0
        var y = rect.minY + step * 0.45
        while y < rect.maxY {
            let offset = (row % 2 == 0) ? 0 : step * 0.5
            row += 1
            var x = rect.minX + offset
            while x < rect.maxX {
                stitches.move(to: CGPoint(x: x - step * 0.24, y: y - step * 0.14))
                stitches.addLine(to: CGPoint(x: x, y: y + step * 0.18))
                stitches.addLine(to: CGPoint(x: x + step * 0.24, y: y - step * 0.14))
                x += step * 1.05
            }
            y += step * 0.86
        }
        ctx.stroke(stitches, with: .color(color), style: StrokeStyle(lineWidth: max(0.72, step * 0.145), lineCap: .round, lineJoin: .round))
    }

    private func drawWaterBowl(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat) {
        let bowl = Path(roundedRect: CGRect(x: x - 16, y: y - 12, width: 32, height: 14), cornerRadius: 6)
        ctx.fill(bowl, with: .color(.white))
        ctx.stroke(bowl, with: .color(blueShade), lineWidth: 1.5)
        ctx.fill(Path(ellipseIn: CGRect(x: x - 13, y: y - 14, width: 26, height: 7)), with: .color(Color(red: 0.49, green: 0.83, blue: 0.99)))
    }

    private func drawGroomBrush(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat) {
        var bCtx = ctx
        bCtx.translateBy(x: x, y: y)
        bCtx.rotate(by: .radians(sin(actionElapsed * 7.5) * 0.22 - 0.15))
        let handle = Path(roundedRect: CGRect(x: -20, y: -6, width: 36, height: 11), cornerRadius: 5)
        bCtx.fill(handle, with: .color(Color(red: 0.83, green: 0.64, blue: 0.45)))
        bCtx.stroke(handle, with: .color(brown), lineWidth: 1.4)
        let bristles = Path(roundedRect: CGRect(x: -16, y: 4, width: 24, height: 6), cornerRadius: 2)
        bCtx.fill(bristles, with: .color(whiteMain))
    }
}
