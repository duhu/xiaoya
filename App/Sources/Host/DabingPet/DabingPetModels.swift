import SwiftUI

enum DabingTrick: String, Sendable {
    case wave, spin, stretch

    var duration: Double {
        switch self {
        case .wave: 2.4
        case .spin: 2
        case .stretch: 1.9
        }
    }
}

enum DabingMenuTab: String, CaseIterable {
    case care = "互动"
    case wardrobe = "衣橱"
    case quests = "奇遇"
    case settings = "设置"
}

enum DabingAction: String, Sendable {
    case checkIn, walk, ball, snack, drink, groom, nap, diary
    case eat, rest, home, jump, sit, wave, spin, stretch, hide

    static let care: [Self] = [.checkIn, .walk, .ball, .nap, .snack, .drink, .groom, .diary]
    static let tricks: [Self] = [.wave, .spin, .stretch]
    static let yard: [Self] = [.eat, .rest, .home, .jump, .sit]
    static let shortcuts: [Self] = [.walk, .ball, .eat, .sit]

    func label(active: Bool) -> (text: String, icon: String) {
        switch self {
        case .checkIn: (active ? "已打卡" : "打卡", "checkmark.seal.fill")
        case .walk: (active ? "停下" : "散步", "figure.walk")
        case .ball: ("玩球", "circle.dotted.circle")
        case .snack: ("零食", "birthday.cake")
        case .drink: ("喝水", "drop")
        case .groom: ("梳毛", "sparkles")
        case .nap: active ? ("叫醒", "sun.max") : ("打盹", "moon.zzz")
        case .diary: ("通关日记", "book.closed")
        case .eat: ("吃饭", "fork.knife")
        case .rest: ("休息", "bed.double")
        case .home: ("回家睡觉", "house")
        case .jump: ("跳跃", "arrow.up")
        case .sit: (active ? "站起" : "坐下", "chair")
        case .wave: ("招手", "hand.wave")
        case .spin: ("转圈", "arrow.triangle.2.circlepath")
        case .stretch: ("伸懒腰", "figure.flexibility")
        case .hide: (active ? "收起桌面大饼" : "显示桌面大饼", active ? "eye.slash" : "eye")
        }
    }
}

// MARK: - Dabing Scarf Styles & Pet Settings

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
        DabingScarfStyle(id: "crimson_gold", name: "新春福红", mainHex: "#C92A2A", darkHex: "#8F1818", lightHex: "#F4C24D", sparkle: true),
        DabingScarfStyle(id: "starry_midnight", name: "跨年星蓝", mainHex: "#243B6B", darkHex: "#152547", lightHex: "#7FA8E8", sparkle: true),
    ]

    static func resolve(_ id: String) -> DabingScarfStyle {
        all.first { $0.id == id } ?? all[0]
    }
}

enum DabingScalePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case mini
    case standard
    case large

    var id: String { rawValue }
    var label: String {
        switch self {
        case .mini: return "迷你"
        case .standard: return "标准"
        case .large: return "大只"
        }
    }
    var factor: CGFloat {
        switch self {
        case .mini: return 0.78
        case .standard: return 1.0
        case .large: return 1.22
        }
    }
}

enum DabingAnglePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case front
    case side
    case curled

    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "智能切换"
        case .front: return "3/4 正面"
        case .side: return "侧身站姿"
        case .curled: return "蜷缩趴卧"
        }
    }
}

enum DabingActivityLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case quiet
    case balanced
    case lively

    var id: String { rawValue }
    var label: String {
        switch self {
        case .quiet: return "安静静伴"
        case .balanced: return "自然适中"
        case .lively: return "活泼好动"
        }
    }
}

enum DabingRoamZone: String, Codable, CaseIterable, Identifiable, Sendable {
    case corner
    case bottomEdge
    case fullDesktop

    var id: String { rawValue }
    var label: String {
        switch self {
        case .corner: return "仅角落"
        case .bottomEdge: return "底边巡逻"
        case .fullDesktop: return "全桌面漫游"
        }
    }
}

enum DabingMoveSpeed: String, Codable, CaseIterable, Identifiable, Sendable {
    case slow
    case normal
    case fast

    var id: String { rawValue }
    var label: String {
        switch self {
        case .slow: return "慢悠悠"
        case .normal: return "正常"
        case .fast: return "欢快小跑"
        }
    }
    var pointsPerSecond: Double {
        switch self {
        case .slow: return 52
        case .normal: return 82
        case .fast: return 122
        }
    }
    var walkCadence: Double {
        switch self {
        case .slow: return 8.2
        case .normal: return 11.5
        case .fast: return 15.2
        }
    }
}

enum DabingSpeechMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case frequent
    case interactive
    case silent

    var id: String { rawValue }
    var label: String {
        switch self {
        case .frequent: return "常聊"
        case .interactive: return "仅互动"
        case .silent: return "静音"
        }
    }
}

enum DabingFocusBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case sleep
    case sitQuiet
    case hide

    var id: String { rawValue }
    var label: String {
        switch self {
        case .sleep: return "安静打盹"
        case .sitQuiet: return "乖乖陪读"
        case .hide: return "专注隐藏"
        }
    }
}

enum DabingAccessory: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case glasses
    case bow
    case sleepCap
    case sprout
    case lanternPin
    case starHeadband
    case plumBlossom

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "无"
        case .glasses: return "小眼镜"
        case .bow: return "蝴蝶结"
        case .sleepCap: return "小睡帽"
        case .sprout: return "小嫩芽"
        case .lanternPin: return "小灯笼"
        case .starHeadband: return "跨年星箍"
        case .plumBlossom: return "小红梅"
        }
    }
}

enum DabingReminderInterval: Int, Codable, CaseIterable, Identifiable, Sendable {
    case off = 0
    case thirtyMin = 30
    case fortyFiveMin = 45
    case sixtyMin = 60

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .off: return "关闭"
        case .thirtyMin: return "30分钟"
        case .fortyFiveMin: return "45分钟"
        case .sixtyMin: return "60分钟"
        }
    }
    var seconds: Double { Double(rawValue) * 60.0 }
}

enum DabingDayPeriod: Sendable {
    case morning, afternoon, evening, night

    static func current(for date: Date = Date()) -> DabingDayPeriod {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 6..<12: return .morning
        case 12..<18: return .afternoon
        case 18..<21: return .evening
        default: return .night
        }
    }
}

struct DabingPetSettings: Codable, Equatable, Sendable {
    var scalePreset: DabingScalePreset = .standard
    var anglePreference: DabingAnglePreference = .auto
    var activityLevel: DabingActivityLevel = .balanced
    var roamZone: DabingRoamZone = .bottomEdge
    var moveSpeed: DabingMoveSpeed = .normal
    var speechMode: DabingSpeechMode = .frequent
    var focusBehavior: DabingFocusBehavior = .sleep
    var accessory: DabingAccessory = .none
    var suppressHolidayCap: Bool = false
    var reminderInterval: DabingReminderInterval = .fortyFiveMin
    var enableCircadianRhythm: Bool = true
    var enablePhysics: Bool = true
    var enableEyeTracking: Bool = true
    var enableHoverPetting: Bool = true
    var enableParticles: Bool = true
    var enableHaptics: Bool = true
    var enableVoiceInteraction: Bool = true
    var enableVoiceHotkey: Bool = false

    enum CodingKeys: String, CodingKey {
        case scalePreset, anglePreference, activityLevel, roamZone, moveSpeed
        case speechMode, focusBehavior, accessory, suppressHolidayCap, reminderInterval, enableCircadianRhythm
        case enablePhysics, enableEyeTracking, enableHoverPetting, enableParticles, enableHaptics
        case enableVoiceInteraction, enableVoiceHotkey
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scalePreset = try c.decodeIfPresent(DabingScalePreset.self, forKey: .scalePreset) ?? .standard
        anglePreference = try c.decodeIfPresent(DabingAnglePreference.self, forKey: .anglePreference) ?? .auto
        activityLevel = try c.decodeIfPresent(DabingActivityLevel.self, forKey: .activityLevel) ?? .balanced
        roamZone = try c.decodeIfPresent(DabingRoamZone.self, forKey: .roamZone) ?? .bottomEdge
        moveSpeed = try c.decodeIfPresent(DabingMoveSpeed.self, forKey: .moveSpeed) ?? .normal
        speechMode = try c.decodeIfPresent(DabingSpeechMode.self, forKey: .speechMode) ?? .frequent
        focusBehavior = try c.decodeIfPresent(DabingFocusBehavior.self, forKey: .focusBehavior) ?? .sleep
        accessory = try c.decodeIfPresent(DabingAccessory.self, forKey: .accessory) ?? .none
        suppressHolidayCap = try c.decodeIfPresent(Bool.self, forKey: .suppressHolidayCap) ?? false
        reminderInterval = try c.decodeIfPresent(DabingReminderInterval.self, forKey: .reminderInterval) ?? .fortyFiveMin
        enableCircadianRhythm = try c.decodeIfPresent(Bool.self, forKey: .enableCircadianRhythm) ?? true
        enablePhysics = try c.decodeIfPresent(Bool.self, forKey: .enablePhysics) ?? true
        enableEyeTracking = try c.decodeIfPresent(Bool.self, forKey: .enableEyeTracking) ?? true
        enableHoverPetting = try c.decodeIfPresent(Bool.self, forKey: .enableHoverPetting) ?? true
        enableParticles = try c.decodeIfPresent(Bool.self, forKey: .enableParticles) ?? true
        enableHaptics = try c.decodeIfPresent(Bool.self, forKey: .enableHaptics) ?? true
        enableVoiceInteraction = try c.decodeIfPresent(Bool.self, forKey: .enableVoiceInteraction) ?? true
        enableVoiceHotkey = try c.decodeIfPresent(Bool.self, forKey: .enableVoiceHotkey) ?? false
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
    var outfitId: String = "none"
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
    var settings: DabingPetSettings = DabingPetSettings()

    enum CodingKeys: String, CodingKey {
        case visible, scarfId, outfitId, mood, energy, hydration, fluff, bondXp
        case streakDays, lastCheckInDate, offsetXFromRight, offsetYFromBottom, flipX, settings
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? true
        scarfId = try c.decodeIfPresent(String.self, forKey: .scarfId) ?? "classic"
        outfitId = try c.decodeIfPresent(String.self, forKey: .outfitId) ?? "none"
        mood = try c.decodeIfPresent(Double.self, forKey: .mood) ?? 86
        energy = try c.decodeIfPresent(Double.self, forKey: .energy) ?? 82
        hydration = try c.decodeIfPresent(Double.self, forKey: .hydration) ?? 78
        fluff = try c.decodeIfPresent(Double.self, forKey: .fluff) ?? 84
        bondXp = try c.decodeIfPresent(Int.self, forKey: .bondXp) ?? 12
        streakDays = try c.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0
        lastCheckInDate = try c.decodeIfPresent(String.self, forKey: .lastCheckInDate)
        offsetXFromRight = try c.decodeIfPresent(Double.self, forKey: .offsetXFromRight) ?? 28
        offsetYFromBottom = try c.decodeIfPresent(Double.self, forKey: .offsetYFromBottom) ?? 86
        flipX = try c.decodeIfPresent(Bool.self, forKey: .flipX) ?? false
        settings = try c.decodeIfPresent(DabingPetSettings.self, forKey: .settings) ?? DabingPetSettings()
    }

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

enum DabingPetMode: String, Equatable, Sendable {
    case sleep
    case rest
    case curious
    case happy
    case petting
    case play
    case snack
    case patrol
    case drink
    case groom
    case stretch

    var displayLabel: String {
        switch self {
        case .sleep: return "打盹中"
        case .rest: return "乖乖陪你"
        case .curious: return "好奇张望"
        case .happy: return "超开心"
        case .petting: return "被撸得好舒服"
        case .play: return "玩毛线球"
        case .snack: return "吃零食"
        case .patrol: return "巡逻散步中"
        case .drink: return "喝温水中"
        case .groom: return "梳毛中"
        case .stretch: return "伸懒腰中"
        }
    }
}

struct DabingParticle: Identifiable {
    enum Kind { case heart, star, zzz, drop, dust, crumb, snow }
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

enum DabingFetchPhase: Equatable, Sendable {
    case idle
    case watchingThrow
    case chasing
    case catching
    case returning
    case returned
}

struct DabingYarnBall {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
    var floorY: Double
    var radius: Double = 14
    var rotation: Double = 0
}

struct DabingSnackFlight {
    let emoji: String
    let line: String
    var progress: Double = 0
}

enum DabingVoiceVisualState: String, Equatable, Sendable {
    case none
    case listening
    case thinking
    case speaking
}
