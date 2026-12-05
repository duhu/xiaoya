import AppKit
import SwiftUI
import XiaoyaCore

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

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "无"
        case .glasses: return "小眼镜"
        case .bow: return "蝴蝶结"
        case .sleepCap: return "小睡帽"
        case .sprout: return "小嫩芽"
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
    var reminderInterval: DabingReminderInterval = .fortyFiveMin
    var enableCircadianRhythm: Bool = true
    var enablePhysics: Bool = true
    var enableEyeTracking: Bool = true
    var enableHoverPetting: Bool = true
    var enableParticles: Bool = true
    var enableHaptics: Bool = true

    enum CodingKeys: String, CodingKey {
        case scalePreset, anglePreference, activityLevel, roamZone, moveSpeed
        case speechMode, focusBehavior, accessory, reminderInterval, enableCircadianRhythm
        case enablePhysics, enableEyeTracking, enableHoverPetting, enableParticles, enableHaptics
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
        reminderInterval = try c.decodeIfPresent(DabingReminderInterval.self, forKey: .reminderInterval) ?? .fortyFiveMin
        enableCircadianRhythm = try c.decodeIfPresent(Bool.self, forKey: .enableCircadianRhythm) ?? true
        enablePhysics = try c.decodeIfPresent(Bool.self, forKey: .enablePhysics) ?? true
        enableEyeTracking = try c.decodeIfPresent(Bool.self, forKey: .enableEyeTracking) ?? true
        enableHoverPetting = try c.decodeIfPresent(Bool.self, forKey: .enableHoverPetting) ?? true
        enableParticles = try c.decodeIfPresent(Bool.self, forKey: .enableParticles) ?? true
        enableHaptics = try c.decodeIfPresent(Bool.self, forKey: .enableHaptics) ?? true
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
    var settings: DabingPetSettings = DabingPetSettings()

    enum CodingKeys: String, CodingKey {
        case visible, scarfId, mood, energy, hydration, fluff, bondXp
        case streakDays, lastCheckInDate, offsetXFromRight, offsetYFromBottom, flipX, settings
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? true
        scarfId = try c.decodeIfPresent(String.self, forKey: .scarfId) ?? "classic"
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
    enum Kind { case heart, star, zzz, drop, dust, crumb }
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

// MARK: - Unified Companion Protocol Event Bus (Native Widgets + JS Bridge v2)

@MainActor
final class DabingPetEventBus {
    static let shared = DabingPetEventBus()

    private weak var controller: NativeDabingPetController?
    private var pendingEvents: [PetCompanionEvent] = []

    private init() {}

    func attach(_ controller: NativeDabingPetController) {
        self.controller = controller
        guard !pendingEvents.isEmpty else { return }
        let queued = pendingEvents
        pendingEvents.removeAll()
        for event in queued {
            controller.handleCompanionEvent(event)
        }
    }

    func emit(_ event: PetCompanionEvent) {
        if let controller {
            controller.handleCompanionEvent(event)
        } else {
            if pendingEvents.count >= 8 {
                pendingEvents.removeFirst()
            }
            pendingEvents.append(event)
        }
    }

    func currentStateSnapshot() -> JSONValue {
        if let controller {
            return controller.stateSnapshotJSON()
        }
        let profile = DabingPetProfile.load()
        let bond = DabingBondInfo.compute(xp: profile.bondXp)
        return .object([
            "visible": .bool(profile.visible),
            "mode": .string("rest"),
            "bondLevel": .number(Double(bond.level)),
            "bondTitle": .string(bond.title),
            "scarfId": .string(profile.scarfId),
            "accessory": .string(profile.settings.accessory.rawValue)
        ])
    }
}

// MARK: - Dabing State Controller

enum DabingForestTransitionPhase: Equatable, Sendable {
    case desktop
    case entering
    case inside
    case exiting
}

enum DabingFocusPerchPhase: Equatable, Sendable {
    case desktop
    case movingToPerch
    case perched
    case celebratingOnPerch
    case returningToDesktop
}

@MainActor
final class NativeDabingPetController: ObservableObject {
    @Published var profile: DabingPetProfile = DabingPetProfile.load()
    @Published var mode: DabingPetMode = .rest
    @Published var speechText: String? = nil
    @Published var isHovered: Bool = false
    @Published var showMenuPopover: Bool = false
    @Published var menuTab: Int = 0 // 0 = 互动操作, 1 = 宠物设置
    @Published var playCombo: Int = 0
    @Published var focusActive: Bool = false
    @Published var particles: [DabingParticle] = []
    @Published var yarnBall: DabingYarnBall? = nil
    @Published var fetchPhase: DabingFetchPhase = .idle
    @Published var snackFlight: DabingSnackFlight? = nil

    // Smooth 60fps physics & gaze state
    @Published var lookTarget: CGPoint = .zero
    @Published var smoothLook: CGPoint = .zero
    @Published var dragSwingAngle: Double = 0
    @Published var landingBounceAge: Double? = nil
    @Published var pawSwatAge: Double? = nil

    // Little Forest exact-coordinate walk-in / walk-out state (transient, never overwrites saved desktop position)
    @Published var forestTransitionPhase: DabingForestTransitionPhase = .desktop
    @Published var forestCurrentFootPoint: CGPoint? = nil // In desktopRoot coordinates (origin top-left)
    @Published var forestDrawScale: CGFloat? = nil        // Exact screen-space scale matching yard/desktop
    @Published var forestVisualFlipX: Bool? = nil
    @Published var forestWalkPhase: Double? = nil

    // Focus-card top-edge perch choreography (transient, preserves user's saved desktop spot)
    @Published var focusPerchPhase: DabingFocusPerchPhase = .desktop
    @Published var focusPerchFootPoint: CGPoint? = nil
    @Published var focusPerchFlipX: Bool? = nil
    private var focusPerchDustAccum: Double = 0

    // Live anchor reported by LittleForestYardCanvasView in desktopRoot coordinates
    var forestAnchorFootPoint: CGPoint? = nil
    var forestAnchorScale: CGFloat = 0.74
    var lastForestWalkFacingLeft: Bool = false

    var isTransitioningForest: Bool {
        forestTransitionPhase == .entering || forestTransitionPhase == .exiting
    }

    var isUsingFocusPerchPosition: Bool {
        focusPerchPhase != .desktop && focusPerchFootPoint != nil
    }

    var isPerchedOnFocusCard: Bool {
        focusPerchPhase == .perched
    }

    private var forestStartFootPoint: CGPoint = .zero
    private var forestStartScale: CGFloat = 0.98
    private var forestInitialDistance: Double = 1.0
    private var forestDustAccum: Double = 0

    private var modeUntil: Date? = nil
    private var patrolTargetX: Double? = nil
    private var patrolTargetY: Double? = nil
    private var visitingTreeOnArrival: DesktopLivingAnchor? = nil
    private var fetchOriginOffsetX: Double = 28
    private var fetchOriginOffsetY: Double = 86
    private var fetchPhaseElapsed: Double = 0
    private var speechDismissTask: Task<Void, Never>? = nil
    private var lastTickTime: Date = Date()
    private var zzzAccum: Double = 0
    private var dustAccum: Double = 0
    private var crumbAccum: Double = 0
    private var dropAccum: Double = 0
    private var groomSparkleAccum: Double = 0
    private var actionElapsed: Double = 0

    // External companion protocol guardrails (per-app XP minute cap & stage reference)
    private var externalXpLedger: [String: [(date: Date, amount: Int)]] = [:]
    private var lastStageSize: CGSize = CGSize(width: 1180, height: 760)

    // Autonomous idle AI, circadian rhythm & care reminder timers
    private var idleElapsed: Double = 0
    private var nextIdleActionDelay: Double = 32
    private var reminderElapsed: Double = 0
    private var nextReminderIsWater: Bool = true
    private var careDecayAccum: Double = 0

    // Drag pendulum spring state
    private var dragSwingVelocity: Double = 0
    private var targetDragSwing: Double = 0

    // Hover petting rub detector
    private var lastHoverPoint: CGPoint? = nil
    private var rubDistanceAccum: Double = 0
    private var rubDecayTimer: Double = 0
    private var pettingRewardAccum: Double = 0

    static let baseCanvasWidth: CGFloat = 200
    static let baseCanvasHeight: CGFloat = 164

    var effectiveCanvasWidth: CGFloat {
        Self.baseCanvasWidth * profile.settings.scalePreset.factor
    }

    var effectiveCanvasHeight: CGFloat {
        Self.baseCanvasHeight * profile.settings.scalePreset.factor
    }

    var isHiddenForFocus: Bool {
        focusActive && profile.settings.focusBehavior == .hide
    }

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
    private static let rubLines = [
        "呼噜呼噜～挠头顶太舒服啦…",
        "眯起眼睛享受中，别停呀～",
        "软乎乎的毛线被你揉蓬松啦！",
    ]
    private static let wakeLines = [
        "唔…睡得好香呀，伸个懒腰！",
        "早呀！大饼醒过来陪你啦～",
        "揉揉眼睛，今天也要开心学习哦！",
    ]
    private static let focusLines = [
        "嘘～大饼乖乖陪着你，专心长大",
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

    func desktopFootPoint(in stageSize: CGSize) -> CGPoint {
        let sf = profile.settings.scalePreset.factor
        let cw = effectiveCanvasWidth
        let ch = effectiveCanvasHeight
        let maxFromRight = max(20.0, Double(stageSize.width - cw - 20))
        let maxFromBottom = max(86.0, Double(stageSize.height - ch - 64))
        let clampedRight = min(maxFromRight, max(14.0, profile.offsetXFromRight))
        let clampedBottom = min(maxFromBottom, max(78.0, profile.offsetYFromBottom))
        return CGPoint(
            x: stageSize.width - CGFloat(clampedRight) - cw * 0.5,
            y: stageSize.height - CGFloat(clampedBottom) - 18.0 * sf
        )
    }

    func updateForestAnchor(footPointInRoot: CGPoint, scale: CGFloat) {
        guard footPointInRoot.x.isFinite, footPointInRoot.y.isFinite, scale > 0.1 else { return }
        forestAnchorFootPoint = footPointInRoot
        forestAnchorScale = scale
    }

    func beginEnterLittleForest() {
        guard profile.visible && !isHiddenForFocus else {
            forestTransitionPhase = .inside
            clearForestVisualOverrides()
            return
        }
        showMenuPopover = false
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        modeUntil = nil
        lastTickTime = Date()

        let sf = profile.settings.scalePreset.factor
        let startPt = forestCurrentFootPoint ?? desktopFootPoint(in: lastStageSize)
        let targetPt = forestAnchorFootPoint ?? CGPoint(x: lastStageSize.width * 0.5, y: lastStageSize.height * 0.56)

        forestStartFootPoint = startPt
        forestStartScale = forestDrawScale ?? (sf * 0.98)
        forestInitialDistance = max(1.0, hypot(Double(targetPt.x - startPt.x), Double(targetPt.y - startPt.y)))
        forestCurrentFootPoint = startPt
        forestDrawScale = forestStartScale
        forestVisualFlipX = (targetPt.x < startPt.x)
        lastForestWalkFacingLeft = forestVisualFlipX ?? false
        forestWalkPhase = forestWalkPhase ?? 0.0
        forestDustAccum = 0
        mode = .patrol
        forestTransitionPhase = .entering
        say("哒哒哒～我去小森林啦！", duration: 1.4, interactive: true)
    }

    func beginExitLittleForest() {
        guard profile.visible && !isHiddenForFocus else {
            forestTransitionPhase = .desktop
            clearForestVisualOverrides()
            return
        }
        lastTickTime = Date()
        let startPt = forestCurrentFootPoint ?? forestAnchorFootPoint ?? CGPoint(x: lastStageSize.width * 0.5, y: lastStageSize.height * 0.56)
        let targetPt = desktopFootPoint(in: lastStageSize)

        forestStartFootPoint = startPt
        forestStartScale = forestDrawScale ?? forestAnchorScale
        forestInitialDistance = max(1.0, hypot(Double(targetPt.x - startPt.x), Double(targetPt.y - startPt.y)))
        forestCurrentFootPoint = startPt
        forestDrawScale = forestStartScale
        forestVisualFlipX = (targetPt.x < startPt.x)
        lastForestWalkFacingLeft = forestVisualFlipX ?? false
        forestWalkPhase = forestWalkPhase ?? 0.0
        forestDustAccum = 0
        mode = .patrol
        forestTransitionPhase = .exiting
        say("溜达回桌面陪你啦～", duration: 2.0, interactive: true)
    }

    private func clearForestVisualOverrides() {
        forestCurrentFootPoint = nil
        forestDrawScale = nil
        forestVisualFlipX = nil
        forestWalkPhase = nil
    }

    func applyLittleForestInteraction(bondDelta: Int = 0, moodDelta: Double = 0, energyDelta: Double = 0, scarfId: String? = nil) {
        if bondDelta != 0 {
            profile.bondXp = max(0, profile.bondXp + bondDelta)
        }
        if moodDelta != 0 {
            profile.mood = min(100, max(0, profile.mood + moodDelta))
        }
        if energyDelta != 0 {
            profile.energy = min(100, max(0, profile.energy + energyDelta))
        }
        if let scarfId {
            profile.scarfId = scarfId
        }
        persistProfile()
    }

    func updateSettings(_ mutate: (inout DabingPetSettings) -> Void) {
        mutate(&profile.settings)
        if !profile.settings.enableParticles {
            particles.removeAll()
        }
        if !profile.settings.enableEyeTracking {
            lookTarget = .zero
            smoothLook = .zero
        }
        if focusActive {
            applyFocusBehaviorState()
        }
        persistProfile()
    }

    func resetSettings() {
        profile.settings = DabingPetSettings()
        persistProfile()
        say("已恢复大饼默认设置啦～", duration: 2.2, interactive: true)
    }

    func performHaptic(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard profile.settings.enableHaptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .default)
    }

    func toggleVisible() {
        profile.visible.toggle()
        if profile.visible {
            triggerHappy("大饼跑出来陪你啦！右键可以唤出菜单哦～", xpGain: 2, moodGain: 4)
        } else {
            showMenuPopover = false
            isHovered = false
            persistProfile()
        }
    }

    func say(_ text: String, duration: Double = 3.2, interactive: Bool = false) {
        switch profile.settings.speechMode {
        case .silent:
            return
        case .interactive:
            guard interactive else { return }
        case .frequent:
            break
        }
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
            patrolTargetX = nil
            patrolTargetY = nil
            applyFocusBehaviorState()
            if profile.settings.focusBehavior != .hide {
                say(Self.focusLines.randomElement() ?? "嘘～大饼乖乖陪你专注", duration: 3.4)
            }
        } else {
            mode = .rest
        }
    }

    private func applyFocusBehaviorState() {
        switch profile.settings.focusBehavior {
        case .sleep:
            mode = .sleep
            modeUntil = nil
        case .sitQuiet:
            mode = .rest
            modeUntil = nil
        case .hide:
            mode = .sleep
            modeUntil = nil
        }
    }

    func focusPerchTargetFootPoint(in stageSize: CGSize) -> CGPoint? {
        guard let rect = XiaoyaOSKernel.shared.environment.focusCardFrameInRoot,
              rect.width > 40, rect.height > 40 else {
            return nil
        }
        let sf = profile.settings.scalePreset.factor
        let x = min(stageSize.width - 54 * sf, max(54 * sf, rect.minX + min(rect.width * 0.68, rect.width - 54)))
        let y = max(66 * sf, rect.minY + 6 * sf)
        return CGPoint(x: x, y: y)
    }

    func beginFocusPerch(tag: String) {
        let wasActive = focusActive
        focusActive = true
        showMenuPopover = false
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        visitingTreeOnArrival = nil

        guard profile.visible && !isHiddenForFocus else {
            applyFocusBehaviorState()
            return
        }

        if focusPerchPhase == .perched || focusPerchPhase == .movingToPerch {
            mode = .sleep
            actionElapsed = 0
            modeUntil = nil
            if wasActive {
                say("好呀，回来继续「\(tag)」，大饼继续趴着陪你～", duration: 2.6)
            }
            return
        }

        if focusPerchTargetFootPoint(in: lastStageSize) != nil {
            focusPerchFootPoint = focusPerchFootPoint ?? desktopFootPoint(in: lastStageSize)
            focusPerchPhase = .movingToPerch
            focusPerchDustAccum = 0
            mode = .patrol
            modeUntil = nil
            say("嘘～大饼趴到专注框上面陪你「\(tag)」哦", duration: 3.0)
        } else {
            applyFocusBehaviorState()
            say(Self.focusLines.randomElement() ?? "嘘～大饼乖乖陪你专注", duration: 3.0)
        }
    }

    func reactToFocusDistracted(tag: String) {
        guard focusActive, profile.visible, !isHiddenForFocus else { return }
        mode = .curious
        modeUntil = Date().addingTimeInterval(4.5)
        spawnParticles(.star, count: 2, x: Double(Self.baseCanvasWidth) * 0.5, y: 66)
        say("嗯？走神啦？大饼抬头看看你，回来继续「\(tag)」吧～", duration: 3.2, interactive: true)
    }

    func reactToFocusInterrupted() {
        guard focusActive, profile.visible, !isHiddenForFocus else { return }
        mode = .stretch
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(2.3)
        spawnParticles(.star, count: 3, x: Double(Self.baseCanvasWidth) * 0.5, y: 74)
        say("先歇一会儿～大饼伸个懒腰在这儿等你回来哦", duration: 3.2, interactive: true)
    }

    func celebrateFocusFinishAndEyeRest(record: FocusSessionRecord) {
        focusActive = false
        performHaptic(.levelChange)
        let effectiveMins = max(1, Int(round(record.totals.focusMs / 60_000.0)))
        let hasFullReward = record.totals.focusMs >= 30_000
        let line = hasFullReward
            ? "太棒啦小米！完成 \(effectiveMins) 分钟「\(record.goal)」，收获 +\(record.energyCells) 能量！快站起来看看远处、活动活动身体吧～"
            : "专注结束啦小米！快站起来看看远处、伸伸胳膊活动一下吧～"
        let xpGain = hasFullReward ? 10 : 4
        let moodGain: Double = hasFullReward ? 15 : 8

        if focusPerchPhase == .perched || focusPerchPhase == .movingToPerch {
            focusPerchPhase = .celebratingOnPerch
            focusPerchFlipX = nil
        }
        triggerHappy(line, xpGain: xpGain, moodGain: moodGain, duration: 4.8)
    }

    func endFocusPerchWithoutCelebration() {
        focusActive = false
        modeUntil = nil
        if focusPerchPhase == .perched || focusPerchPhase == .movingToPerch || focusPerchPhase == .celebratingOnPerch {
            focusPerchPhase = .returningToDesktop
            mode = .patrol
        } else {
            mode = .rest
        }
    }

    func celebrateFocusComplete() {
        focusActive = false
        performHaptic(.levelChange)
        triggerHappy("太棒啦小米！专注完成啦，快去看看远处活动一下吧！亲密 +10", xpGain: 10, moodGain: 15, duration: 4.5)
    }

    func celebrateTaskComplete(title: String) {
        guard profile.visible else { return }
        performHaptic(.generic)
        triggerHappy("完成「\(title)」啦！大饼给你比个心～", xpGain: 4, moodGain: 8, duration: 3.4)
    }

    func stateSnapshotJSON() -> JSONValue {
        let bond = bondInfo
        return .object([
            "visible": .bool(profile.visible && !isHiddenForFocus),
            "mode": .string(mode.rawValue),
            "bondLevel": .number(Double(bond.level)),
            "bondTitle": .string(bond.title),
            "scarfId": .string(profile.scarfId),
            "accessory": .string(profile.settings.accessory.rawValue)
        ])
    }

    private func grantCappedXp(sourceAppId: String, requested: Int) -> Int {
        guard requested > 0 else { return 0 }
        if sourceAppId.hasPrefix("native.") {
            return min(15, requested)
        }
        let now = Date()
        let cutoff = now.addingTimeInterval(-60.0)
        var entries = (externalXpLedger[sourceAppId] ?? []).filter { $0.date > cutoff }
        let used = entries.reduce(0) { $0 + $1.amount }
        let remaining = max(0, 15 - used)
        let granted = min(5, min(requested, remaining))
        if granted > 0 {
            entries.append((date: now, amount: granted))
        }
        externalXpLedger[sourceAppId] = entries
        return granted
    }

    func handleCompanionEvent(_ event: PetCompanionEvent) {
        let customMsg = event.message?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nonEmptyMsg = (customMsg?.isEmpty == false) ? customMsg : nil

        switch event.event {
        case .focusStarted:
            setFocusActive(true)
            if let msg = nonEmptyMsg, profile.settings.focusBehavior != .hide {
                say(msg, duration: 3.4, interactive: false)
            }

        case .focusCompleted:
            focusActive = false
            performHaptic(.levelChange)
            let defaultXp = event.sourceAppId.hasPrefix("native.") ? 10 : 5
            let xp = grantCappedXp(sourceAppId: event.sourceAppId, requested: event.rewardXp ?? defaultXp)
            let xpSuffix = xp > 0 ? " 亲密 +\(xp)" : ""
            let line = nonEmptyMsg ?? "太棒啦！！刚刚完成一轮专注，大饼为你欢呼！\(xpSuffix)"
            triggerHappy(line, xpGain: xp, moodGain: 15, duration: 4.2)

        case .focusInterrupted:
            guard focusActive else { return }
            focusActive = false
            mode = .rest
            modeUntil = nil
            say(nonEmptyMsg ?? "先歇一会儿也没关系，准备好再继续哦～", duration: 2.8, interactive: true)

        case .taskCompleted:
            let xp = grantCappedXp(sourceAppId: event.sourceAppId, requested: event.rewardXp ?? 4)
            if focusActive {
                if xp > 0 {
                    profile.bondXp += xp
                    profile.mood = min(100, profile.mood + 4)
                    persistProfile()
                }
                spawnParticles(.heart, count: 2)
                return
            }
            guard profile.visible else {
                if xp > 0 { profile.bondXp += xp; persistProfile() }
                return
            }
            performHaptic(.generic)
            triggerHappy(nonEmptyMsg ?? "任务完成啦！大饼给你比个心～", xpGain: xp, moodGain: 8, duration: 3.4)

        case .milestoneAchieved:
            let xp = grantCappedXp(sourceAppId: event.sourceAppId, requested: event.rewardXp ?? 5)
            if focusActive {
                if xp > 0 {
                    profile.bondXp += xp
                    profile.mood = min(100, profile.mood + 6)
                    persistProfile()
                }
                spawnParticles(.star, count: 4)
                return
            }
            performHaptic(.levelChange)
            spawnParticles(.star, count: 8)
            spawnParticles(.heart, count: 6)
            triggerHappy(nonEmptyMsg ?? "太厉害啦！！解锁了新的学习里程碑！", xpGain: xp, moodGain: 14, duration: 4.4)

        case .breakSuggested:
            guard !focusActive, profile.visible else { return }
            performHaptic(.generic)
            if nextReminderIsWater {
                nextReminderIsWater = false
                mode = .drink
                actionElapsed = 0
                dropAccum = 0
                modeUntil = Date().addingTimeInterval(4.4)
                spawnParticles(.drop, count: 4, x: 54, y: 122)
                say(nonEmptyMsg ?? "💧 学了一阵啦，和大饼一起喝口温水歇歇吧！", duration: 4.2, interactive: true)
            } else {
                nextReminderIsWater = true
                mode = .stretch
                actionElapsed = 0
                modeUntil = Date().addingTimeInterval(2.2)
                spawnParticles(.star, count: 5)
                say(nonEmptyMsg ?? "👀 眼睛休息 20 秒看看远处，顺便伸个大懒腰吧！", duration: 4.2, interactive: true)
            }

        case .encourage:
            guard !focusActive, profile.visible else { return }
            let xp = grantCappedXp(sourceAppId: event.sourceAppId, requested: event.rewardXp ?? 1)
            if xp > 0 {
                profile.bondXp += xp
                profile.mood = min(100, profile.mood + 3)
                persistProfile()
            }
            mode = .curious
            modeUntil = Date().addingTimeInterval(3.6)
            spawnParticles(.heart, count: 3)
            say(nonEmptyMsg ?? "别着急，大饼一直在角落给你加油呢！", duration: 3.4, interactive: true)

        case .snackReward:
            guard !focusActive, profile.visible else { return }
            feedSnack()
            if let msg = nonEmptyMsg {
                say(msg, duration: 3.2, interactive: true)
            }

        case .playInvite:
            guard !focusActive, profile.visible else { return }
            throwYarnBall(stageSize: lastStageSize)
            if let msg = nonEmptyMsg {
                say(msg, duration: 3.0, interactive: true)
            }
        }
    }

    func beginDragLift() {
        showMenuPopover = false
        patrolTargetX = nil
        patrolTargetY = nil
        focusPerchPhase = .desktop
        focusPerchFootPoint = nil
        focusPerchFlipX = nil
        landingBounceAge = nil
        if mode == .sleep || mode == .patrol {
            mode = .curious
        }
        performHaptic(.alignment)
        say("哎呀被拎起来啦，要带我去哪个角落？", duration: 2.0, interactive: true)
    }

    func updateDragVelocity(dx: Double, dt: Double) {
        guard profile.settings.enablePhysics else {
            targetDragSwing = 0
            return
        }
        let vx = dx / max(0.008, dt)
        targetDragSwing = max(-0.42, min(0.42, -vx * 0.00048))
    }

    func commitDragPosition(offsetFromRight: Double, offsetFromBottom: Double, facingLeft: Bool?) {
        profile.offsetXFromRight = offsetFromRight
        profile.offsetYFromBottom = offsetFromBottom
        if let facingLeft {
            profile.flipX = facingLeft
        }
        targetDragSwing = 0
        if profile.settings.enablePhysics {
            landingBounceAge = 0
            spawnParticles(.dust, count: 3, x: Double(Self.baseCanvasWidth) * 0.5, y: Double(Self.baseCanvasHeight) - 16)
        }
        performHaptic(.alignment)
        persistProfile()
    }

    func handleCanvasHoverMove(localPoint: CGPoint, canvasSize: CGSize) {
        guard canvasSize.width > 1, canvasSize.height > 1 else { return }
        let nx = (localPoint.x / canvasSize.width) * 2.0 - 1.0
        let ny = (localPoint.y / canvasSize.height) * 2.0 - 1.0
        if profile.settings.enableEyeTracking {
            lookTarget = CGPoint(x: max(-1, min(1, nx)), y: max(-1, min(1, ny)))
        }

        if profile.settings.enableHoverPetting, !focusActive, mode != .patrol, mode != .play, mode != .drink, mode != .groom, mode != .snack {
            let inHeadZone = localPoint.y < canvasSize.height * 0.72 && abs(nx) < 0.72
            if inHeadZone, let prev = lastHoverPoint {
                let dx = Double(localPoint.x - prev.x)
                let dy = Double(localPoint.y - prev.y)
                let dist = hypot(dx, dy)
                if dist > 1.5 && dist < 45 {
                    rubDistanceAccum += dist
                    rubDecayTimer = 0.45
                    if rubDistanceAccum >= 52 {
                        if mode != .petting {
                            mode = .petting
                            modeUntil = Date().addingTimeInterval(1.1)
                            performHaptic(.alignment)
                            spawnParticles(.heart, count: 3, x: Double(Self.baseCanvasWidth) * 0.5, y: 58)
                            say(Self.rubLines.randomElement() ?? "呼噜呼噜～太舒服啦", duration: 2.4, interactive: true)
                        } else {
                            modeUntil = Date().addingTimeInterval(0.9)
                        }
                    }
                }
            }
            lastHoverPoint = localPoint
        }
    }

    func handleCanvasHoverExit() {
        lastHoverPoint = nil
        rubDistanceAccum = 0
        lookTarget = .zero
    }

    func handleTapOnPet(stageSize: CGSize) {
        performHaptic(.alignment)
        if focusActive {
            spawnParticles(.heart, count: 3)
            say(Self.focusLines.randomElement() ?? "嘘～专注中哦", duration: 2.8, interactive: true)
            return
        }
        if mode == .sleep {
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(1.65)
            spawnParticles(.star, count: 3)
            say(Self.wakeLines.randomElement() ?? "唔…伸个大懒腰，大饼醒过来啦！", interactive: true)
        } else if mode == .play {
            throwYarnBall(stageSize: stageSize)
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
        patrolTargetX = nil
        patrolTargetY = nil
        performHaptic(.levelChange)
        spawnParticles(.star, count: 8)
        spawnParticles(.heart, count: 6)
        let lvNote = bondInfo.level > prevLevel ? " 升级为 Lv.\(bondInfo.level)「\(bondInfo.title)」！" : ""
        say("✨ 今日打卡成功！连续 \(profile.streakDays) 天，亲密 +\(reward)！\(lvNote)", duration: 4.2, interactive: true)
        persistProfile()
    }

    func togglePatrol(stageSize: CGSize) {
        if focusActive {
            say("专注中大饼先乖乖陪你，结束再去散步哦～", interactive: true)
            return
        }
        if mode == .patrol {
            mode = .rest
            patrolTargetX = nil
            patrolTargetY = nil
            modeUntil = nil
            say("好呀，停下来歇一歇～", duration: 2.2, interactive: true)
            persistProfile()
            return
        }
        if profile.settings.roamZone == .corner {
            say("当前活动范围设为「仅角落」，右键进设置放开就能散步啦～", duration: 2.8, interactive: true)
            return
        }

        let maxX = max(60.0, Double(stageSize.width - effectiveCanvasWidth - 28))
        let maxY = max(92.0, Double(stageSize.height - effectiveCanvasHeight - 84))
        let currentX = profile.offsetXFromRight
        let targetX: Double = currentX > maxX * 0.5
            ? Double.random(in: 24...max(44, maxX * 0.34))
            : Double.random(in: max(44, maxX * 0.66)...maxX)

        let targetY: Double
        if profile.settings.roamZone == .fullDesktop {
            targetY = Double.random(in: 86...max(110, maxY * 0.82))
        } else {
            targetY = min(maxY, max(78, profile.offsetYFromBottom))
        }

        mode = .patrol
        patrolTargetX = targetX
        patrolTargetY = targetY
        modeUntil = Date().addingTimeInterval(18)
        yarnBall = nil
        profile.mood = min(100, profile.mood + 5)
        profile.energy = max(20, profile.energy - 3)
        profile.bondXp += 2
        say("哒哒哒～大饼去桌面巡逻散个步！", interactive: true)
        persistProfile()
    }

    func throwYarnBall(stageSize: CGSize) {
        if focusActive {
            say("正在专注中呢，等这轮专注结束大饼再陪你扔球追球！", interactive: true)
            return
        }
        let stageW = max(360.0, Double(stageSize.width))
        let stageH = max(260.0, Double(stageSize.height))
        let cw = Double(effectiveCanvasWidth)
        let sf = Double(profile.settings.scalePreset.factor)

        let petCenterX = stageW - profile.offsetXFromRight - cw * 0.5
        let petGroundY = stageH - profile.offsetYFromBottom - 18.0 * sf
        let ballFloorY = min(stageH - 84.0, max(160.0, petGroundY - 10.0))

        // Throw far toward whichever side has more desktop room
        let throwLeft = petCenterX > stageW * 0.48
        let dir: Double = throwLeft ? -1.0 : 1.0
        let availableSpan = throwLeft ? max(180.0, petCenterX - 60.0) : max(180.0, stageW - petCenterX - 60.0)
        let launchVx = dir * min(540.0, max(280.0, availableSpan * Double.random(in: 0.72...0.95)))
        let launchVy = -Double.random(in: 330.0...430.0)

        if mode != .play {
            playCombo = 1
            fetchOriginOffsetX = profile.offsetXFromRight
            fetchOriginOffsetY = profile.offsetYFromBottom
        } else {
            playCombo += 1
        }

        mode = .play
        fetchPhase = .watchingThrow
        fetchPhaseElapsed = 0
        patrolTargetX = nil
        patrolTargetY = nil
        pawSwatAge = nil
        modeUntil = Date().addingTimeInterval(22)
        profile.flipX = throwLeft
        yarnBall = DabingYarnBall(
            x: petCenterX + dir * 26.0,
            y: max(60.0, ballFloorY - 46.0),
            vx: launchVx,
            vy: launchVy,
            floorY: ballFloorY,
            radius: 14.0,
            rotation: 0
        )
        profile.mood = min(100, profile.mood + 6)
        profile.energy = max(20, profile.energy - 3)
        profile.bondXp += 2
        performHaptic(.alignment)
        spawnParticles(.star, count: 4, x: Double(Self.baseCanvasWidth) * (throwLeft ? 0.28 : 0.72), y: 74)
        say(playCombo == 1 ? "嗖——毛线球扔出去啦！大饼冲去追！！" : "再扔一次！大饼冲呀！！（第 \(playCombo) 回合）", duration: 2.6, interactive: true)
        persistProfile()
    }

    func feedSnack() {
        let pick = Self.snacks.randomElement() ?? Self.snacks[0]
        mode = .snack
        actionElapsed = 0
        crumbAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        snackFlight = DabingSnackFlight(emoji: pick.emoji, line: pick.line, progress: 0)
        profile.mood = min(100, profile.mood + 7)
        profile.energy = min(100, profile.energy + 14)
        profile.bondXp += 3
        performHaptic(.alignment)
        persistProfile()
    }

    func drinkWater() {
        mode = .drink
        actionElapsed = 0
        dropAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        profile.hydration = min(100, profile.hydration + 26)
        profile.energy = min(100, profile.energy + 8)
        profile.mood = min(100, profile.mood + 5)
        profile.bondXp += 3
        spawnParticles(.drop, count: 4, x: 54, y: 122)
        say("咕嘟咕嘟～喝完甩甩嘴边小水珠！", duration: 3.6, interactive: true)
        persistProfile()
    }

    func groomCoat() {
        mode = .groom
        actionElapsed = 0
        groomSparkleAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        profile.fluff = min(100, profile.fluff + 28)
        profile.mood = min(100, profile.mood + 10)
        profile.bondXp += 3
        spawnParticles(.star, count: 4, x: 100, y: 74)
        spawnParticles(.heart, count: 3, x: 108, y: 68)
        say("毛线梳得好舒服，后腿都蹬起来啦～最后抖一抖蓬松毛！", duration: 3.8, interactive: true)
        persistProfile()
    }

    func toggleSleep() {
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        if mode == .sleep {
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(1.65)
            spawnParticles(.star, count: 3)
            say(Self.wakeLines.randomElement() ?? "唔…伸个大懒腰，大饼醒啦！", interactive: true)
        } else {
            mode = .sleep
            actionElapsed = 0
            modeUntil = nil
            say(Self.sleepLines.randomElement() ?? "踩踩窝，先打个小盹哦…", interactive: true)
        }
    }

    func selectScarf(_ style: DabingScarfStyle) {
        profile.scarfId = style.id
        triggerHappy("换上「\(style.name)」围巾啦，好看吗？", xpGain: 2, moodGain: 6)
    }

    /// Cross-entity interaction: Dabing walks over to the desktop potted tree to inspect ripe fruit or nap in its shade.
    func visitDesktopTree(explicitCall: Bool = true) {
        guard profile.visible, !isHiddenForFocus, !isTransitioningForest else { return }
        if focusActive {
            if explicitCall { say("专注中大饼先乖乖陪你，结束再去树下玩哦～", interactive: true) }
            return
        }
        guard let tree = XiaoyaOSKernel.shared.environment.primaryDesktopTree else {
            if explicitCall { say("桌面上还没有摆小树呢，在「编辑桌面」里放一棵吧～", interactive: true) }
            return
        }
        let stageW = max(360.0, Double(lastStageSize.width))
        let stageH = max(260.0, Double(lastStageSize.height))
        let cw = Double(effectiveCanvasWidth)
        let sf = Double(profile.settings.scalePreset.factor)
        let maxX = max(40.0, stageW - cw - 20.0)
        let maxY = max(86.0, stageH - Double(effectiveCanvasHeight) - 64.0)

        // Stand cozily to the left or right of the potted tree (whichever side has more space)
        let standOnLeft = Double(tree.footPointInRoot.x) > stageW * 0.36
        let desiredFootX = Double(tree.footPointInRoot.x) + (standOnLeft ? -92.0 : 92.0)
        let desiredFootY = Double(tree.footPointInRoot.y) + 6.0

        let targetOffsetX = min(maxX, max(16.0, stageW - desiredFootX - cw * 0.5))
        let targetOffsetY = min(maxY, max(78.0, stageH - desiredFootY - 18.0 * sf))

        mode = .patrol
        patrolTargetX = targetOffsetX
        patrolTargetY = targetOffsetY
        visitingTreeOnArrival = tree
        modeUntil = Date().addingTimeInterval(18)
        yarnBall = nil
        if explicitCall {
            say(tree.hasRipeFruit ? "哒哒哒～大饼跑去看看熟果啦！" : "哒哒哒～大饼去小树旁边乘凉啦！", duration: 2.2, interactive: true)
        }
    }

    /// Cross-entity reaction: when the user feeds a star or picks fruit on the desktop tree, Dabing turns toward it and cheers.
    func reactToDesktopTreeEvent(message: String, xpGain: Int = 2, moodGain: Double = 6) {
        if let tree = XiaoyaOSKernel.shared.environment.primaryDesktopTree {
            let myFoot = desktopFootPoint(in: lastStageSize)
            profile.flipX = (tree.footPointInRoot.x < myFoot.x)
        }
        triggerHappy(message, xpGain: xpGain, moodGain: moodGain)
    }

    func triggerHappy(_ line: String, xpGain: Int = 2, moodGain: Double = 6, duration: Double = 3.0) {
        let prevLevel = bondInfo.level
        mode = .happy
        modeUntil = Date().addingTimeInterval(duration)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        visitingTreeOnArrival = nil
        profile.mood = min(100, profile.mood + moodGain)
        profile.bondXp += xpGain
        spawnParticles(.heart, count: 5)
        spawnParticles(.star, count: 4)
        if bondInfo.level > prevLevel {
            performHaptic(.levelChange)
            say("🎉 升级啦！亲密达到 Lv.\(bondInfo.level)「\(bondInfo.title)」！", duration: duration + 0.8, interactive: true)
        } else {
            say(line, duration: duration, interactive: true)
        }
        persistProfile()
    }

    func stepAnimation(now: Date, stageSize: CGSize, isDragging: Bool) {
        if stageSize.width > 100 && stageSize.height > 100 {
            lastStageSize = stageSize
        }
        let dt = min(0.05, max(0.001, now.timeIntervalSince(lastTickTime)))
        lastTickTime = now

        // 0. Little Forest true 2D walk to/from exact yard anchor (zero fade, seamless handoff)
        if forestTransitionPhase == .entering || forestTransitionPhase == .exiting {
            let sf = profile.settings.scalePreset.factor
            let desktopPt = desktopFootPoint(in: stageSize)
            let targetPt: CGPoint = forestTransitionPhase == .entering
                ? (forestAnchorFootPoint ?? CGPoint(x: stageSize.width * 0.5, y: stageSize.height * 0.56))
                : desktopPt
            let targetScale: CGFloat = forestTransitionPhase == .entering
                ? forestAnchorScale
                : (sf * 0.98)

            let curPt = forestCurrentFootPoint ?? forestStartFootPoint
            let dx = Double(targetPt.x - curPt.x)
            let dy = Double(targetPt.y - curPt.y)
            let dist = hypot(dx, dy)

            // Natural brisk patrol speed (~165-290 pt/s, gently adapting to large windows)
            let baseSpeed = max(165.0, profile.settings.moveSpeed.pointsPerSecond * 1.85)
            let walkSpeed = min(290.0, max(baseSpeed, forestInitialDistance / 1.75))
            let step = walkSpeed * dt

            if dist <= step + 2.0 {
                forestCurrentFootPoint = targetPt
                forestDrawScale = targetScale
                if forestTransitionPhase == .entering {
                    forestTransitionPhase = .inside
                    clearForestVisualOverrides()
                    if focusActive { applyFocusBehaviorState() } else { mode = .rest }
                } else {
                    forestTransitionPhase = .desktop
                    clearForestVisualOverrides()
                    if focusActive { applyFocusBehaviorState() } else { mode = .rest }
                }
                return
            }

            let nextPt = CGPoint(
                x: curPt.x + CGFloat((dx / dist) * step),
                y: curPt.y + CGFloat((dy / dist) * step)
            )
            forestCurrentFootPoint = nextPt

            // Smoothly interpolate sprite scale from startScale -> targetScale along the walk
            let totalDist = max(1.0, hypot(Double(targetPt.x - forestStartFootPoint.x), Double(targetPt.y - forestStartFootPoint.y)))
            let progress = min(1.0, max(0.0, 1.0 - dist / totalDist))
            forestDrawScale = forestStartScale + (targetScale - forestStartScale) * CGFloat(progress)

            // Distance-locked stride phase (~54pt per full cycle -> unmistakable leg stepping)
            forestWalkPhase = (forestWalkPhase ?? 0.0) + max(step * 0.116, dt * 12.0)
            if abs(dx) > 1.5 {
                let faceLeft = (dx < 0)
                forestVisualFlipX = faceLeft
                lastForestWalkFacingLeft = faceLeft
            }

            forestDustAccum += dt
            if forestDustAccum >= 0.24 {
                forestDustAccum = 0
                let facingLeft = forestVisualFlipX ?? false
                spawnParticles(
                    .dust,
                    count: 1,
                    x: Double(Self.baseCanvasWidth) * (facingLeft ? 0.66 : 0.34),
                    y: Double(Self.baseCanvasHeight) - 14
                )
            }

            if !particles.isEmpty {
                particles = particles.compactMap { p in
                    var next = p
                    next.life += dt
                    guard next.life < next.maxLife else { return nil }
                    next.x += next.vx * dt
                    next.y -= 10 * dt
                    return next
                }
            }
            return
        }

        // 1. Smooth gaze interpolation
        let gazeLerp = min(1.0, dt * 11.0)
        smoothLook = CGPoint(
            x: smoothLook.x + (lookTarget.x - smoothLook.x) * gazeLerp,
            y: smoothLook.y + (lookTarget.y - smoothLook.y) * gazeLerp
        )

        // 2. Spring-damper drag pendulum
        if isDragging && profile.settings.enablePhysics {
            let stiffness = 95.0
            let damping = 11.0
            let force = (targetDragSwing - dragSwingAngle) * stiffness - dragSwingVelocity * damping
            dragSwingVelocity += force * dt
            dragSwingAngle = max(-0.46, min(0.46, dragSwingAngle + dragSwingVelocity * dt))
            targetDragSwing *= max(0, 1.0 - dt * 6.5)
        } else if abs(dragSwingAngle) > 0.001 || abs(dragSwingVelocity) > 0.001 {
            dragSwingAngle *= max(0, 1.0 - dt * 14.0)
            dragSwingVelocity = 0
        }

        // 3. Landing bounce & paw swat decay
        if let age = landingBounceAge {
            let nextAge = age + dt
            landingBounceAge = nextAge >= 0.52 ? nil : nextAge
        }
        if let swat = pawSwatAge {
            let nextSwat = swat + dt
            pawSwatAge = nextSwat >= 0.36 ? nil : nextSwat
        }

        // 4. Hover petting decay & continuous reward
        if rubDecayTimer > 0 {
            rubDecayTimer -= dt
            if rubDecayTimer <= 0 {
                rubDistanceAccum = 0
            }
        }
        if mode == .petting {
            pettingRewardAccum += dt
            if pettingRewardAccum >= 1.15 {
                pettingRewardAccum = 0
                profile.mood = min(100, profile.mood + 2)
                profile.bondXp += 1
                spawnParticles(.heart, count: 2, x: Double(Self.baseCanvasWidth) * 0.5, y: 56)
                performHaptic(.alignment)
                persistProfile()
            }
        } else {
            pettingRewardAccum = 0
        }

        // 5. Mode expiration
        if let until = modeUntil, now >= until {
            let wasPatrol = (mode == .patrol)
            let prevMode = mode
            modeUntil = nil
            yarnBall = nil
            patrolTargetX = nil
            patrolTargetY = nil
            if focusPerchPhase == .celebratingOnPerch {
                focusPerchPhase = .returningToDesktop
                mode = .patrol
            } else if focusActive {
                if prevMode == .stretch {
                    // After stretching during 「等一下」, rest calmly with half-squint eyes waiting
                    mode = .rest
                } else {
                    applyFocusBehaviorState()
                }
            } else {
                mode = .rest
            }
            if wasPatrol { persistProfile() }
        }

        // 5b. Focus-card top-edge perch movement & smooth tracking
        if !isDragging && focusPerchPhase != .desktop {
            switch focusPerchPhase {
            case .movingToPerch:
                if let targetPt = focusPerchTargetFootPoint(in: stageSize) {
                    let curPt = focusPerchFootPoint ?? desktopFootPoint(in: stageSize)
                    let dx = Double(targetPt.x - curPt.x)
                    let dy = Double(targetPt.y - curPt.y)
                    let dist = hypot(dx, dy)
                    let walkSpeed = max(185.0, profile.settings.moveSpeed.pointsPerSecond * 2.1)
                    let step = walkSpeed * dt
                    if dist <= step + 2.5 {
                        focusPerchFootPoint = targetPt
                        focusPerchFlipX = nil
                        focusPerchPhase = .perched
                        landingBounceAge = 0
                        mode = .sleep
                        actionElapsed = 0
                        modeUntil = nil
                        spawnParticles(.heart, count: 2, x: Double(Self.baseCanvasWidth) * 0.5, y: 74)
                    } else {
                        focusPerchFootPoint = CGPoint(
                            x: curPt.x + CGFloat((dx / dist) * step),
                            y: curPt.y + CGFloat((dy / dist) * step)
                        )
                        if abs(dx) > 1.5 {
                            focusPerchFlipX = (dx < 0)
                        }
                        focusPerchDustAccum += dt
                        if focusPerchDustAccum >= 0.24 {
                            focusPerchDustAccum = 0
                            let facingLeft = focusPerchFlipX ?? false
                            spawnParticles(
                                .dust,
                                count: 1,
                                x: Double(Self.baseCanvasWidth) * (facingLeft ? 0.66 : 0.34),
                                y: Double(Self.baseCanvasHeight) - 14
                            )
                        }
                    }
                } else {
                    focusPerchPhase = .desktop
                    focusPerchFootPoint = nil
                    focusPerchFlipX = nil
                    applyFocusBehaviorState()
                }
            case .perched, .celebratingOnPerch:
                if let targetPt = focusPerchTargetFootPoint(in: stageSize) {
                    focusPerchFootPoint = targetPt
                }
            case .returningToDesktop:
                let targetPt = desktopFootPoint(in: stageSize)
                let curPt = focusPerchFootPoint ?? targetPt
                let dx = Double(targetPt.x - curPt.x)
                let dy = Double(targetPt.y - curPt.y)
                let dist = hypot(dx, dy)
                let walkSpeed = max(175.0, profile.settings.moveSpeed.pointsPerSecond * 1.95)
                let step = walkSpeed * dt
                if dist <= step + 2.5 {
                    focusPerchPhase = .desktop
                    focusPerchFootPoint = nil
                    focusPerchFlipX = nil
                    landingBounceAge = 0
                    mode = .rest
                } else {
                    focusPerchFootPoint = CGPoint(
                        x: curPt.x + CGFloat((dx / dist) * step),
                        y: curPt.y + CGFloat((dy / dist) * step)
                    )
                    if abs(dx) > 1.5 {
                        focusPerchFlipX = (dx < 0)
                    }
                    focusPerchDustAccum += dt
                    if focusPerchDustAccum >= 0.26 {
                        focusPerchDustAccum = 0
                        let facingLeft = focusPerchFlipX ?? false
                        spawnParticles(
                            .dust,
                            count: 1,
                            x: Double(Self.baseCanvasWidth) * (facingLeft ? 0.66 : 0.34),
                            y: Double(Self.baseCanvasHeight) - 14
                        )
                    }
                }
            case .desktop:
                break
            }
        }

        // 6. Sleep Zzz particles
        if mode == .sleep && !isHiddenForFocus {
            profile.energy = min(100, profile.energy + dt * 0.35)
            zzzAccum += dt
            if zzzAccum >= 1.5 {
                zzzAccum = 0
                spawnParticles(.zzz, count: 1, x: Double(Self.baseCanvasWidth) * 0.58, y: Double(Self.baseCanvasHeight) * 0.40)
            }
        }

        // 6b. Gentle long-session care stat decay + Autonomous Idle AI + Care Reminders
        if !isDragging && !isHiddenForFocus {
            careDecayAccum += dt
            if careDecayAccum >= 60.0 {
                careDecayAccum = 0
                if mode != .sleep {
                    profile.energy = max(38, profile.energy - 0.8)
                }
                profile.hydration = max(35, profile.hydration - 1.0)
                profile.fluff = max(40, profile.fluff - 0.6)
            }

            if profile.settings.reminderInterval != .off {
                reminderElapsed += dt
                if !focusActive && (mode == .rest || mode == .curious || mode == .sleep) && reminderElapsed >= profile.settings.reminderInterval.seconds {
                    reminderElapsed = 0
                    triggerCareReminder()
                }
            }

            if !focusActive && mode == .rest && !showMenuPopover {
                idleElapsed += dt
                if idleElapsed >= nextIdleActionDelay {
                    idleElapsed = 0
                    performAutonomousIdleAction(now: now, stageSize: stageSize)
                }
            } else if mode != .rest {
                idleElapsed = 0
            }
        }

        // 7. 1D/2D Patrol movement
        if mode == .patrol, !isDragging, let tx = patrolTargetX {
            let ty = patrolTargetY ?? profile.offsetYFromBottom
            let maxX = max(40.0, Double(stageSize.width - effectiveCanvasWidth - 20))
            let maxY = max(86.0, Double(stageSize.height - effectiveCanvasHeight - 64))
            let dx = tx - profile.offsetXFromRight
            let dy = ty - profile.offsetYFromBottom
            let dist = hypot(dx, dy)
            let step = profile.settings.moveSpeed.pointsPerSecond * dt

            if dist <= step + 2 {
                profile.offsetXFromRight = min(maxX, max(16, tx))
                profile.offsetYFromBottom = min(maxY, max(78, ty))
                patrolTargetX = nil
                patrolTargetY = nil
                if let tree = visitingTreeOnArrival {
                    visitingTreeOnArrival = nil
                    let myFoot = desktopFootPoint(in: stageSize)
                    profile.flipX = (tree.footPointInRoot.x < myFoot.x)
                    XiaoyaOSKernel.shared.environment.triggerTreePulse(.dabingVisit)
                    if tree.hasRipeFruit {
                        mode = .happy
                        modeUntil = Date().addingTimeInterval(3.8)
                        spawnParticles(.star, count: 5)
                        spawnParticles(.heart, count: 4)
                        say("汪！\(tree.speciesName)结熟果啦，点一下果子就能摘下来哦～", duration: 3.6, interactive: true)
                    } else {
                        mode = .rest
                        modeUntil = nil
                        spawnParticles(.heart, count: 3)
                        say("在\(tree.speciesName)旁边乘凉陪你学习，真舒服呀～", duration: 3.0)
                    }
                } else {
                    mode = .rest
                    modeUntil = nil
                    say("巡逻完毕！桌面一切安全，乖乖坐好～", duration: 2.5)
                }
                persistProfile()
            } else {
                let ux = dx / dist
                let uy = dy / dist
                profile.offsetXFromRight = min(maxX, max(16, profile.offsetXFromRight + ux * step))
                profile.offsetYFromBottom = min(maxY, max(78, profile.offsetYFromBottom + uy * step))
                if abs(ux) > 0.12 {
                    profile.flipX = (ux > 0)
                }
                dustAccum += dt
                if dustAccum >= 0.30 {
                    dustAccum = 0
                    spawnParticles(
                        .dust,
                        count: 1,
                        x: Double(Self.baseCanvasWidth) * (profile.flipX ? 0.66 : 0.34),
                        y: Double(Self.baseCanvasHeight) - 14
                    )
                }
            }
        }

        // 8. Multi-phase action timers & ambient particles
        if mode == .drink {
            let prev = actionElapsed
            actionElapsed += dt
            dropAccum += dt
            if actionElapsed < 2.35 && dropAccum >= 0.50 {
                dropAccum = 0
                spawnParticles(.drop, count: 1, x: 52, y: 126)
            } else if prev < 3.15 && actionElapsed >= 3.15 {
                performHaptic(.alignment)
                spawnParticles(.drop, count: 4, x: 86, y: 82)
            }
        } else if mode == .groom {
            let prev = actionElapsed
            actionElapsed += dt
            groomSparkleAccum += dt
            if actionElapsed < 2.85 && groomSparkleAccum >= 0.40 {
                groomSparkleAccum = 0
                spawnParticles(.star, count: 1, x: 96 + Double.random(in: -18...18), y: 74 + Double.random(in: -10...8))
            } else if prev < 2.95 && actionElapsed >= 2.95 {
                performHaptic(.alignment)
                spawnParticles(.star, count: 7, x: 100, y: 82)
                spawnParticles(.heart, count: 3, x: 100, y: 62)
            }
        } else if mode == .snack {
            let prev = actionElapsed
            actionElapsed += dt
            if snackFlight == nil && actionElapsed < 1.95 {
                crumbAccum += dt
                if crumbAccum >= 0.30 {
                    crumbAccum = 0
                    spawnParticles(.crumb, count: 2, x: 100, y: 88)
                }
            } else if snackFlight == nil && prev < 2.0 && actionElapsed >= 2.0 {
                spawnParticles(.heart, count: 3, x: 100, y: 66)
            }
        } else if mode == .sleep || mode == .stretch {
            actionElapsed += dt
        }

        // 9. Full-Stage Puppy Fetch Physics (Throw -> Sprint Chase -> Catch -> Carry Back in Mouth -> Celebrate)
        if mode == .play {
            fetchPhaseElapsed += dt
            let stageW = max(360.0, Double(stageSize.width))
            let cw = Double(effectiveCanvasWidth)
            let maxX = max(24.0, stageW - cw - 20.0)
            let petCenterX = stageW - profile.offsetXFromRight - cw * 0.5

            // Step stage yarn ball physics when ball is on the stage (not in mouth)
            if var ball = yarnBall {
                ball.vy += 760.0 * dt
                ball.x += ball.vx * dt
                ball.y += ball.vy * dt
                ball.rotation += ball.vx * 0.042 * dt

                if ball.y >= ball.floorY {
                    ball.y = ball.floorY
                    if abs(ball.vy) > 55.0 {
                        ball.vy = -abs(ball.vy) * 0.58
                        ball.vx *= 0.84
                    } else {
                        ball.vy = 0
                        ball.vx *= max(0, 1.0 - dt * 2.4)
                        if abs(ball.vx) < 8.0 { ball.vx = 0 }
                    }
                }
                if ball.x - ball.radius < 22.0 {
                    ball.x = 22.0 + ball.radius
                    ball.vx = abs(ball.vx) * 0.70
                } else if ball.x + ball.radius > stageW - 22.0 {
                    ball.x = stageW - 22.0 - ball.radius
                    ball.vx = -abs(ball.vx) * 0.70
                }
                yarnBall = ball
            }

            if !isDragging {
                switch fetchPhase {
                case .watchingThrow:
                    if let ball = yarnBall {
                        profile.flipX = ball.x < petCenterX
                    }
                    if fetchPhaseElapsed >= 0.24 {
                        fetchPhase = .chasing
                        fetchPhaseElapsed = 0
                    }

                case .chasing:
                    if let ball = yarnBall {
                        let targetOffsetFromRight = min(maxX, max(16.0, stageW - ball.x - cw * 0.5))
                        let deltaX = targetOffsetFromRight - profile.offsetXFromRight
                        let sprintSpeed = max(175.0, profile.settings.moveSpeed.pointsPerSecond * 1.95)
                        let step = sprintSpeed * dt

                        if abs(deltaX) <= 32.0 && ball.y >= ball.floorY - 48.0 {
                            fetchPhase = .catching
                            fetchPhaseElapsed = 0
                            pawSwatAge = 0
                            performHaptic(.alignment)
                            spawnParticles(.star, count: 6, x: Double(Self.baseCanvasWidth) * (profile.flipX ? 0.30 : 0.70), y: 118)
                        } else if abs(deltaX) > 3.0 {
                            let dir: Double = deltaX > 0 ? 1.0 : -1.0
                            profile.offsetXFromRight = min(maxX, max(16.0, profile.offsetXFromRight + dir * min(step, abs(deltaX))))
                            profile.flipX = (dir > 0)
                            dustAccum += dt
                            if dustAccum >= 0.16 {
                                dustAccum = 0
                                spawnParticles(.dust, count: 1, x: Double(Self.baseCanvasWidth) * (profile.flipX ? 0.68 : 0.32), y: Double(Self.baseCanvasHeight) - 14)
                            }
                        }
                    }

                case .catching:
                    if fetchPhaseElapsed >= 0.28 {
                        // Pick up yarn ball into mouth and trot proudly back!
                        yarnBall = nil
                        fetchPhase = .returning
                        fetchPhaseElapsed = 0
                        say("抓住啦！叼回去给你～", duration: 2.0, interactive: true)
                    }

                case .returning:
                    let homeX = min(maxX, max(16.0, fetchOriginOffsetX))
                    let deltaX = homeX - profile.offsetXFromRight
                    let trotSpeed = max(128.0, profile.settings.moveSpeed.pointsPerSecond * 1.38)
                    let step = trotSpeed * dt
                    if abs(deltaX) <= step + 4.0 {
                        profile.offsetXFromRight = homeX
                        fetchPhase = .returned
                        fetchPhaseElapsed = 0
                        modeUntil = Date().addingTimeInterval(5.5)
                        // Drop the yarn ball gently right in front of Dabing
                        let droppedCenterX = stageW - homeX - cw * 0.5
                        let sf = Double(profile.settings.scalePreset.factor)
                        let floorY = min(Double(stageSize.height) - 84.0, max(160.0, Double(stageSize.height) - profile.offsetYFromBottom - 28.0 * sf))
                        let dropDir: Double = profile.flipX ? -1.0 : 1.0
                        yarnBall = DabingYarnBall(
                            x: min(stageW - 36, max(36, droppedCenterX + dropDir * 44.0)),
                            y: floorY - 26.0,
                            vx: dropDir * 42.0,
                            vy: -115.0,
                            floorY: floorY,
                            radius: 14.0,
                            rotation: 0
                        )
                        performHaptic(.alignment)
                        spawnParticles(.heart, count: 4)
                        spawnParticles(.star, count: 4)
                        say("叼回来啦！点我或点毛线球再扔一次～（第 \(playCombo) 回合）", duration: 3.4, interactive: true)
                        persistProfile()
                    } else {
                        let dir: Double = deltaX > 0 ? 1.0 : -1.0
                        profile.offsetXFromRight = min(maxX, max(16.0, profile.offsetXFromRight + dir * step))
                        profile.flipX = (dir > 0)
                        dustAccum += dt
                        if dustAccum >= 0.24 {
                            dustAccum = 0
                            spawnParticles(.dust, count: 1, x: Double(Self.baseCanvasWidth) * (profile.flipX ? 0.66 : 0.34), y: Double(Self.baseCanvasHeight) - 14)
                        }
                    }

                case .returned, .idle:
                    break
                }
            }
        } else if fetchPhase != .idle {
            fetchPhase = .idle
        }

        // 10. Snack flight arc -> catch -> chewing transition
        if var sf = snackFlight {
            sf.progress += dt * 1.4
            if sf.progress >= 1.0 {
                snackFlight = nil
                actionElapsed = 0
                spawnParticles(.crumb, count: 4, x: 100, y: 86)
                spawnParticles(.heart, count: 3, x: 100, y: 66)
                performHaptic(.alignment)
                say(sf.line, duration: 3.0, interactive: true)
            } else {
                snackFlight = sf
            }
        }

        // 11. Particles update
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
                } else if next.kind == .crumb {
                    next.x += next.vx * dt
                    next.y += next.vy * dt
                    next.vy += 160 * dt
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
        guard profile.settings.enableParticles else { return }
        for _ in 0..<count {
            let angle = kind == .crumb
                ? Double.random(in: -Double.pi * 0.85 ... -Double.pi * 0.15)
                : (-Double.pi / 2 + Double.random(in: -0.7...0.7))
            let speed = kind == .dust ? Double.random(in: 16...32)
                : kind == .crumb ? Double.random(in: 35...72)
                : Double.random(in: 26...64)
            particles.append(
                DabingParticle(
                    kind: kind,
                    x: x + Double.random(in: -12...12),
                    y: y + Double.random(in: -6...6),
                    vx: cos(angle) * speed,
                    vy: sin(angle) * speed - (kind == .dust ? 4 : 10),
                    maxLife: kind == .dust ? Double.random(in: 0.45...0.7)
                        : kind == .crumb ? Double.random(in: 0.45...0.75)
                        : Double.random(in: 0.85...1.45),
                    size: kind == .zzz ? Double.random(in: 11...15)
                        : kind == .dust ? Double.random(in: 5...9)
                        : kind == .crumb ? Double.random(in: 3.5...5.5)
                        : Double.random(in: 10...15)
                )
            )
        }
    }

    private func performAutonomousIdleAction(now: Date, stageSize: CGSize) {
        let period = profile.settings.enableCircadianRhythm ? DabingDayPeriod.current(for: now) : .afternoon
        let activity = profile.settings.activityLevel

        switch activity {
        case .quiet:
            nextIdleActionDelay = Double.random(in: 75...115)
        case .balanced:
            nextIdleActionDelay = Double.random(in: 28...50)
        case .lively:
            nextIdleActionDelay = Double.random(in: 14...28)
        }

        if period == .night {
            mode = .sleep
            actionElapsed = 0
            modeUntil = nil
            say("夜深啦，早点休息哦，大饼先蜷起来陪你睡啦…", duration: 3.4)
            return
        }

        if activity == .quiet {
            if profile.energy < 55 || Bool.random() {
                mode = .sleep
                actionElapsed = 0
                modeUntil = Date().addingTimeInterval(Double.random(in: 45...90))
            } else {
                mode = .stretch
                actionElapsed = 0
                modeUntil = Date().addingTimeInterval(1.65)
            }
            return
        }

        let roll = Int.random(in: 0..<100)
        let canRoam = (profile.settings.roamZone != .corner)
        let roamThreshold = (activity == .lively) ? 45 : 28

        if canRoam, let tree = XiaoyaOSKernel.shared.environment.primaryDesktopTree {
            let visitChance = tree.hasRipeFruit ? 30 : 18
            if roll < visitChance {
                visitDesktopTree(explicitCall: false)
                return
            }
        }

        if canRoam && roll < roamThreshold {
            let maxX = max(60.0, Double(stageSize.width - effectiveCanvasWidth - 28))
            let maxY = max(92.0, Double(stageSize.height - effectiveCanvasHeight - 84))
            let delta = Double.random(in: -220...220)
            patrolTargetX = min(maxX, max(24, profile.offsetXFromRight + delta))
            if profile.settings.roamZone == .fullDesktop {
                patrolTargetY = min(maxY, max(82, profile.offsetYFromBottom + Double.random(in: -120...120)))
            } else {
                patrolTargetY = profile.offsetYFromBottom
            }
            mode = .patrol
            modeUntil = Date().addingTimeInterval(14)
            let strollLines: [String] = period == .morning
                ? ["早上的桌面好清爽，大饼溜达一圈～", "哒哒哒，巡逻一下今天的小角落！"]
                : ["活动一下小短腿～", "大饼换个舒服的角落陪你！"]
            if Int.random(in: 0..<100) < 55 {
                say(strollLines.randomElement() ?? "活动一下小短腿～", duration: 2.6)
            }
        } else if roll < roamThreshold + 24 {
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(1.65)
            if Int.random(in: 0..<100) < 50 {
                say("呼呀～伸个大懒腰真舒服！", duration: 2.4)
            }
        } else if roll < roamThreshold + 48 {
            mode = .curious
            modeUntil = Date().addingTimeInterval(3.8)
            if Int.random(in: 0..<100) < 45 {
                let chatLines: [String] = period == .evening
                    ? ["傍晚啦，今天的学习辛苦啦～", "要不要陪大饼玩一局扔毛线球？"]
                    : ["大饼在看你认真学习呢！", "右键大饼可以换围巾和头饰哦～"]
                say(chatLines.randomElement() ?? "大饼乖乖陪着你呢！", duration: 2.8)
            }
        } else if profile.energy < 65 || period == .afternoon {
            mode = .sleep
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(Double.random(in: 35...70))
            if Int.random(in: 0..<100) < 40 {
                say("有点暖洋洋的，大饼打个小盹哦…", duration: 2.6)
            }
        } else {
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(1.65)
        }
    }

    private func triggerCareReminder() {
        performHaptic(.generic)
        if nextReminderIsWater {
            nextReminderIsWater = false
            mode = .drink
            actionElapsed = 0
            dropAccum = 0
            modeUntil = Date().addingTimeInterval(4.4)
            spawnParticles(.drop, count: 4, x: 54, y: 122)
            say("💧 已经学习好一会儿啦，和大饼一起喝口温水吧！", duration: 4.5, interactive: true)
        } else {
            nextReminderIsWater = true
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(2.2)
            spawnParticles(.star, count: 5)
            say("👀 眼睛休息 20 秒看看远处，顺便和大饼伸个大懒腰吧！", duration: 4.5, interactive: true)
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

// MARK: - Floating Liquid Glass Dabing Overlay (Clean Desktop + Right-Click Floating Menu)

/// Tight entity-silhouette hit shape so Dabing only responds to hover, left-click, drag, and right-click
/// on his actual plush body rather than transparent margins around the sprite canvas.
private struct DabingEntityHitShape: Shape {
    let mode: DabingPetMode
    let anglePreference: DabingAnglePreference

    func path(in rect: CGRect) -> Path {
        let isCurled = (mode == .sleep) || ((mode == .rest || mode == .curious) && anglePreference == .curled)
        let isSide = (mode == .patrol || mode == .play || mode == .drink || mode == .stretch
            || ((mode == .rest || mode == .curious) && anglePreference == .side))
        if isCurled {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.14,
                y: rect.height * 0.44,
                width: rect.width * 0.72,
                height: rect.height * 0.48
            ))
        } else if isSide {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.16,
                y: rect.height * 0.22,
                width: rect.width * 0.68,
                height: rect.height * 0.70
            ))
        } else {
            return Path(ellipseIn: CGRect(
                x: rect.width * 0.23,
                y: rect.height * 0.18,
                width: rect.width * 0.54,
                height: rect.height * 0.74
            ))
        }
    }
}

@MainActor
struct NativeDabingPetOverlay: View {
    @ObservedObject var controller: NativeDabingPetController
    let isEditingDesktop: Bool
    var isHiddenForLittleForest: Bool = false
    var isSteppedAsideForApp: Bool = false
    let accent: Color
    let primaryInk: Color

    @StateObject private var rightClickMonitor = DesktopEntityRightClickMonitor()
    @State private var isDragging = false
    @State private var liveDragDelta: CGSize = .zero
    @State private var lastDragTranslationX: CGFloat = 0
    @State private var lastDragTimestamp: Date = Date()

    private var shouldStepAside: Bool {
        isSteppedAsideForApp && !controller.isTransitioningForest
    }

    var body: some View {
        GeometryReader { proxy in
            if controller.profile.visible && !controller.isHiddenForFocus && (!isHiddenForLittleForest || controller.isTransitioningForest) {
                let sf = controller.profile.settings.scalePreset.factor
                let cw = controller.effectiveCanvasWidth
                let ch = controller.effectiveCanvasHeight
                let maxFromRight = max(20.0, Double(proxy.size.width - cw - 20))
                let maxFromBottom = max(86.0, Double(proxy.size.height - ch - 64))
                let effectiveRight: Double = {
                    if controller.isTransitioningForest, let foot = controller.forestCurrentFootPoint {
                        return Double(proxy.size.width - foot.x - cw * 0.5)
                    }
                    if controller.isUsingFocusPerchPosition, let foot = controller.focusPerchFootPoint {
                        return Double(proxy.size.width - foot.x - cw * 0.5)
                    }
                    return min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(liveDragDelta.width)))
                }()
                let effectiveBottom: Double = {
                    if controller.isTransitioningForest, let foot = controller.forestCurrentFootPoint {
                        return Double(proxy.size.height - foot.y - 18.0 * sf)
                    }
                    if controller.isUsingFocusPerchPosition, let foot = controller.focusPerchFootPoint {
                        return Double(proxy.size.height - foot.y - 18.0 * sf)
                    }
                    return min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(liveDragDelta.height)))
                }()

                ZStack(alignment: .bottomTrailing) {
                    Color.clear

                    if controller.mode == .play && !controller.isTransitioningForest && !shouldStepAside, let ball = controller.yarnBall {
                        StageYarnBallView(ball: ball, scarf: controller.scarfStyle) {
                            controller.throwYarnBall(stageSize: proxy.size)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                        .opacity(isEditingDesktop ? 0.35 : 1.0)
                        .allowsHitTesting(!isEditingDesktop)
                    }

                    petCluster(
                        stageSize: proxy.size,
                        maxFromRight: maxFromRight,
                        maxFromBottom: maxFromBottom
                    )
                    .offset(x: -CGFloat(effectiveRight) + (shouldStepAside ? 72 : 0), y: -CGFloat(effectiveBottom))
                    .opacity(shouldStepAside ? 0.0 : (isEditingDesktop ? 0.35 : 1.0))
                    .animation(nil, value: effectiveRight)
                    .animation(nil, value: effectiveBottom)
                    .animation(.easeInOut(duration: 0.24), value: shouldStepAside)
                    .allowsHitTesting(!isEditingDesktop && !controller.isTransitioningForest && !shouldStepAside)
                }
                .coordinateSpace(name: "dabingStage")
                .onAppear {
                    DabingPetEventBus.shared.attach(controller)
                    rightClickMonitor.onRightClick = { [weak weakController = controller] in
                        guard let weakController, !isEditingDesktop, !shouldStepAside else { return }
                        weakController.showMenuPopover.toggle()
                    }
                    rightClickMonitor.start()
                }
                .onChange(of: shouldStepAside) { _, steppedAside in
                    if steppedAside {
                        controller.showMenuPopover = false
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
                    }
                }
                .onDisappear {
                    rightClickMonitor.stop()
                }
            }
        }
    }

    private var speechBubbleDownOffset: CGFloat {
        let sf = controller.profile.settings.scalePreset.factor
        let baseClearance: CGFloat = {
            if controller.mode == .happy {
                return 26
            }
            if controller.mode == .sleep || ((controller.mode == .rest || controller.mode == .curious) && controller.profile.settings.anglePreference == .curled) {
                return 72
            }
            if controller.mode == .stretch {
                return 66
            }
            return 42
        }()
        let acc = controller.profile.settings.accessory
        let accessoryHeadroom: CGFloat = (acc == .sprout || acc == .sleepCap || acc == .bow) ? 12 : 0
        return max(8, baseClearance - accessoryHeadroom) * sf
    }

    private func petCluster(stageSize: CGSize, maxFromRight: Double, maxFromBottom: Double) -> some View {
        let cw = controller.effectiveCanvasWidth
        let ch = controller.effectiveCanvasHeight

        return VStack(spacing: 0) {
            if let speech = controller.speechText, !speech.isEmpty {
                Text(speech)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .frame(maxWidth: 224)
                    .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .offset(y: speechBubbleDownOffset)
                    .animation(.easeInOut(duration: 0.22), value: speechBubbleDownOffset)
                    .allowsHitTesting(false)
                    .zIndex(10)
            }

            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let displayFlipX: Bool = {
                    if let forestFlip = controller.forestVisualFlipX {
                        return forestFlip
                    }
                    if let perchFlip = controller.focusPerchFlipX {
                        return perchFlip
                    }
                    if isDragging && abs(liveDragDelta.width) > 10 {
                        return liveDragDelta.width < 0
                    }
                    return controller.profile.flipX
                }()

                DabingSpriteCanvas(
                    timeSec: timeline.date.timeIntervalSinceReferenceDate,
                    mode: controller.mode,
                    fetchPhase: controller.fetchPhase,
                    focusActive: controller.focusActive,
                    isPerchedOnFocus: controller.isPerchedOnFocusCard,
                    settings: controller.profile.settings,
                    scarf: controller.scarfStyle,
                    flipX: displayFlipX,
                    isDragging: isDragging,
                    forestWalkPhase: controller.isTransitioningForest ? (controller.forestWalkPhase ?? 0.0) : nil,
                    forestDrawScale: controller.isTransitioningForest ? controller.forestDrawScale : nil,
                    dragSwingAngle: controller.dragSwingAngle,
                    landingBounceAge: controller.landingBounceAge,
                    pawSwatAge: controller.pawSwatAge,
                    lookOffset: controller.smoothLook,
                    actionElapsed: controller.currentActionElapsed,
                    snackFlight: controller.snackFlight,
                    particles: controller.particles
                )
                .frame(width: cw, height: ch)
                .contentShape(DabingEntityHitShape(mode: controller.mode, anglePreference: controller.profile.settings.anglePreference))
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let pt):
                        controller.isHovered = true
                        rightClickMonitor.isTargetHovered = true
                        controller.handleCanvasHoverMove(localPoint: pt, canvasSize: CGSize(width: cw, height: ch))
                    case .ended:
                        controller.isHovered = false
                        rightClickMonitor.isTargetHovered = false
                        controller.handleCanvasHoverExit()
                    }
                }
                .onChange(of: timeline.date) { _, newDate in
                    controller.stepAnimation(now: newDate, stageSize: stageSize, isDragging: isDragging)
                }
                .onTapGesture {
                    controller.handleTapOnPet(stageSize: stageSize)
                }
                .gesture(
                    DragGesture(minimumDistance: 5, coordinateSpace: .named("dabingStage"))
                        .onChanged { value in
                            let now = Date()
                            if !isDragging {
                                isDragging = true
                                lastDragTranslationX = value.translation.width
                                lastDragTimestamp = now
                                controller.beginDragLift()
                            } else {
                                let dx = Double(value.translation.width - lastDragTranslationX)
                                let dt = now.timeIntervalSince(lastDragTimestamp)
                                controller.updateDragVelocity(dx: dx, dt: dt)
                                lastDragTranslationX = value.translation.width
                                lastDragTimestamp = now
                            }
                            liveDragDelta = value.translation
                        }
                        .onEnded { value in
                            let finalRight = min(maxFromRight, max(14.0, controller.profile.offsetXFromRight - Double(value.translation.width)))
                            let finalBottom = min(maxFromBottom, max(78.0, controller.profile.offsetYFromBottom - Double(value.translation.height)))
                            let facingLeft: Bool? = abs(value.translation.width) > 10 ? (value.translation.width < 0) : nil
                            liveDragDelta = .zero
                            lastDragTranslationX = 0
                            isDragging = false
                            controller.commitDragPosition(
                                offsetFromRight: finalRight,
                                offsetFromBottom: finalBottom,
                                facingLeft: facingLeft
                            )
                        }
                )
                .popover(isPresented: $controller.showMenuPopover, arrowEdge: .top) {
                    DabingRightClickMenuPopover(
                        controller: controller,
                        stageSize: stageSize,
                        accent: accent
                    )
                }
            }
        }
    }
}

// MARK: - Right-Click Floating Menu Popover (Actions + Care Status + Settings)

@MainActor
private struct DabingRightClickMenuPopover: View {
    @ObservedObject var controller: NativeDabingPetController
    let stageSize: CGSize
    let accent: Color

    private var s: DabingPetSettings { controller.profile.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header + Tab Switcher
            HStack(spacing: 8) {
                let bond = controller.bondInfo
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("大饼 · \(controller.mode.displayLabel)")
                            .font(.system(size: 13, weight: .bold))
                        Text("Lv.\(bond.level) \(bond.title)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: Capsule())
                    }
                    Text(controller.isCheckedInToday
                         ? "今日已打卡 · 连续 \(controller.profile.streakDays) 天 · 轻蹭头顶可撸毛"
                         : "今日未打卡 · 点「打卡」领亲密奖励")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }

            // Segmented Tab Bar
            HStack(spacing: 6) {
                tabButton("互动与照料", index: 0)
                tabButton("宠物设置", index: 1)
            }

            Divider()

            if controller.menuTab == 0 {
                actionsTabContent
            } else {
                settingsTabContent
            }
        }
        .padding(14)
        .frame(width: 312)
    }

    private func tabButton(_ title: String, index: Int) -> some View {
        let active = controller.menuTab == index
        return Button {
            controller.menuTab = index
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(active ? accent.opacity(0.20) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(active ? accent : Color.clear, lineWidth: 1.2)
                )
        }
        .buttonStyle(.plain)
    }

    private var actionsTabContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 4 Care Meters
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                miniMeter("心情", value: controller.profile.mood, color: Color(red: 0.89, green: 0.42, blue: 0.55))
                miniMeter("精力", value: controller.profile.energy, color: Color(red: 0.06, green: 0.72, blue: 0.50))
                miniMeter("水分", value: controller.profile.hydration, color: Color(red: 0.01, green: 0.52, blue: 0.78))
                miniMeter("蓬松", value: controller.profile.fluff, color: Color(red: 0.85, green: 0.47, blue: 0.02))
            }

            // Action Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                actionTile(
                    controller.isCheckedInToday ? "已打卡" : "打卡",
                    symbol: "checkmark.seal.fill",
                    highlight: !controller.isCheckedInToday
                ) {
                    controller.showMenuPopover = false
                    controller.performDailyCheckIn()
                }
                actionTile(
                    controller.mode == .patrol ? "停下" : "散步",
                    symbol: "figure.walk"
                ) {
                    controller.showMenuPopover = false
                    controller.togglePatrol(stageSize: stageSize)
                }
                actionTile("玩球", symbol: "circle.dotted.circle") {
                    controller.showMenuPopover = false
                    controller.throwYarnBall(stageSize: stageSize)
                }
                actionTile("零食", symbol: "birthday.cake.fill") {
                    controller.showMenuPopover = false
                    controller.feedSnack()
                }
                actionTile("喝水", symbol: "drop.fill") {
                    controller.showMenuPopover = false
                    controller.drinkWater()
                }
                actionTile("梳毛", symbol: "sparkles") {
                    controller.showMenuPopover = false
                    controller.groomCoat()
                }
                actionTile(
                    controller.mode == .sleep ? "叫醒" : "打盹",
                    symbol: controller.mode == .sleep ? "sun.max.fill" : "moon.zzz.fill"
                ) {
                    controller.showMenuPopover = false
                    controller.toggleSleep()
                }
                actionTile("收起", symbol: "eye.slash") {
                    controller.showMenuPopover = false
                    controller.toggleVisible()
                }
            }

            Divider()

            // Inline Scarf Picker
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("围巾装扮")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(controller.scarfStyle.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    ForEach(DabingScarfStyle.all) { style in
                        let active = style.id == controller.profile.scarfId
                        Button {
                            controller.selectScarf(style)
                        } label: {
                            Circle()
                                .fill(style.main)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle().stroke(active ? Color.primary : Color.white.opacity(0.65), lineWidth: active ? 2.4 : 1)
                                )
                                .shadow(color: active ? style.main.opacity(0.45) : .clear, radius: 4)
                        }
                        .buttonStyle(.plain)
                        .help(style.name)
                    }
                }
            }

            // Inline Head Accessory Picker
            VStack(alignment: .leading, spacing: 6) {
                Text("头饰配饰")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    ForEach(DabingAccessory.allCases) { acc in
                        optionChip(acc.label, selected: s.accessory == acc) {
                            controller.updateSettings { $0.accessory = acc }
                            controller.say(acc == .none ? "摘下头饰轻轻松松～" : "戴上「\(acc.label)」啦，精神吗？", duration: 2.2, interactive: true)
                        }
                    }
                }
            }
        }
    }

    private var settingsTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                settingChipRow(title: "体型大小") {
                    ForEach(DabingScalePreset.allCases) { item in
                        optionChip(item.label, selected: s.scalePreset == item) {
                            controller.updateSettings { $0.scalePreset = item }
                        }
                    }
                }

                settingChipRow(title: "待机视角") {
                    ForEach(DabingAnglePreference.allCases) { item in
                        optionChip(item.label, selected: s.anglePreference == item) {
                            controller.updateSettings { $0.anglePreference = item }
                        }
                    }
                }

                settingChipRow(title: "活动范围") {
                    ForEach(DabingRoamZone.allCases) { item in
                        optionChip(item.label, selected: s.roamZone == item) {
                            controller.updateSettings { $0.roamZone = item }
                        }
                    }
                }

                settingChipRow(title: "移动速度") {
                    ForEach(DabingMoveSpeed.allCases) { item in
                        optionChip(item.label, selected: s.moveSpeed == item) {
                            controller.updateSettings { $0.moveSpeed = item }
                        }
                    }
                }

                settingChipRow(title: "自主活跃度") {
                    ForEach(DabingActivityLevel.allCases) { item in
                        optionChip(item.label, selected: s.activityLevel == item) {
                            controller.updateSettings { $0.activityLevel = item }
                        }
                    }
                }

                settingChipRow(title: "对话气泡") {
                    ForEach(DabingSpeechMode.allCases) { item in
                        optionChip(item.label, selected: s.speechMode == item) {
                            controller.updateSettings { $0.speechMode = item }
                        }
                    }
                }

                settingChipRow(title: "专注期陪伴") {
                    ForEach(DabingFocusBehavior.allCases) { item in
                        optionChip(item.label, selected: s.focusBehavior == item) {
                            controller.updateSettings { $0.focusBehavior = item }
                        }
                    }
                }

                settingChipRow(title: "护眼与喝水提醒") {
                    ForEach(DabingReminderInterval.allCases) { item in
                        optionChip(item.label, selected: s.reminderInterval == item) {
                            controller.updateSettings { $0.reminderInterval = item }
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Text("生命感与交互体验")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    toggleRow("昼夜作息感知（夜晚自动静眠）", isOn: Binding(
                        get: { s.enableCircadianRhythm },
                        set: { v in controller.updateSettings { $0.enableCircadianRhythm = v } }
                    ))
                    toggleRow("拎起晃动与落地弹性", isOn: Binding(
                        get: { s.enablePhysics },
                        set: { v in controller.updateSettings { $0.enablePhysics = v } }
                    ))
                    toggleRow("眼神与头部跟随鼠标", isOn: Binding(
                        get: { s.enableEyeTracking },
                        set: { v in controller.updateSettings { $0.enableEyeTracking = v } }
                    ))
                    toggleRow("鼠标轻蹭头顶撸毛", isOn: Binding(
                        get: { s.enableHoverPetting },
                        set: { v in controller.updateSettings { $0.enableHoverPetting = v } }
                    ))
                    toggleRow("爱心 / 星星 / 足迹粒子", isOn: Binding(
                        get: { s.enableParticles },
                        set: { v in controller.updateSettings { $0.enableParticles = v } }
                    ))
                    toggleRow("触控板轻触感反馈", isOn: Binding(
                        get: { s.enableHaptics },
                        set: { v in controller.updateSettings { $0.enableHaptics = v } }
                    ))
                }

                HStack {
                    Spacer()
                    Button("恢复默认设置") {
                        controller.resetSettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                }
            }
            .padding(.trailing, 2)
        }
        .frame(maxHeight: 390)
    }

    private func miniMeter(_ label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(round(value)))")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule().fill(color).frame(width: g.size.width * min(1, max(0, value / 100)))
                }
            }
            .frame(height: 5)
        }
    }

    private func actionTile(_ title: String, symbol: String, highlight: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .foregroundStyle(highlight ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                highlight ? accent : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func settingChipRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                content()
            }
        }
    }

    private func optionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5)
            .background(
                selected ? accent.opacity(0.22) : Color.primary.opacity(0.07),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(selected ? accent : Color.clear, lineWidth: 1.2)
            )
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }
}

// MARK: - Faithful 1:1 Knitted Plush Dabing Canvas Renderer + Distinct Action Animations

private struct StageYarnBallView: View {
    let ball: DabingYarnBall
    let scarf: DabingScarfStyle
    let onTap: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            let heightAboveFloor = max(0, ball.floorY - ball.y)
            let shScale = max(0.35, 1.0 - heightAboveFloor / 260.0)
            Ellipse()
                .fill(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.18 * shScale))
                .frame(width: CGFloat(ball.radius * 2.1 * shScale), height: CGFloat(ball.radius * 0.65 * shScale))
                .position(x: ball.x, y: ball.floorY + ball.radius * 0.9)
                .allowsHitTesting(false)

            Canvas { ctx, size in
                let r = min(size.width, size.height) * 0.44
                ctx.translateBy(x: size.width * 0.5, y: size.height * 0.5)
                ctx.rotate(by: .radians(ball.rotation))
                let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
                ctx.fill(circle, with: .radialGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), center: CGPoint(x: -r * 0.3, y: -r * 0.3), startRadius: 1, endRadius: r * 1.2))
                ctx.stroke(circle, with: .color(scarf.dark), lineWidth: 1.4)
                var t1 = Path()
                t1.addArc(center: CGPoint(x: -2.5, y: -2.5), radius: r * 0.68, startAngle: .radians(0.2), endAngle: .radians(2.5), clockwise: false)
                ctx.stroke(t1, with: .color(.white.opacity(0.72)), lineWidth: 1.8)
                var t2 = Path()
                t2.addArc(center: CGPoint(x: 3.0, y: 2.5), radius: r * 0.56, startAngle: .radians(3.2), endAngle: .radians(5.6), clockwise: false)
                ctx.stroke(t2, with: .color(.white.opacity(0.72)), lineWidth: 1.8)
                var t3 = Path()
                t3.addArc(center: CGPoint(x: -1.0, y: 3.0), radius: r * 0.42, startAngle: .radians(1.0), endAngle: .radians(3.6), clockwise: false)
                ctx.stroke(t3, with: .color(scarf.light.opacity(0.85)), lineWidth: 1.3)
            }
            .frame(width: CGFloat(ball.radius * 2.4), height: CGFloat(ball.radius * 2.4))
            .contentShape(Circle())
            .position(x: ball.x, y: ball.y)
            .onTapGesture(perform: onTap)
            .help("点一下再把毛线球扔出去！")
        }
    }
}

enum DabingYardPose {
    case walk(facingLeft: Bool, isWalking: Bool, isSprinting: Bool)
    case sit(blissful: Bool)
    case eat
    case happy
    case sleep(flipX: Bool)
}

struct DabingSpriteCanvas: View {
    let timeSec: Double
    let mode: DabingPetMode
    let fetchPhase: DabingFetchPhase
    let focusActive: Bool
    var isPerchedOnFocus: Bool = false
    let settings: DabingPetSettings
    let scarf: DabingScarfStyle
    let flipX: Bool
    let isDragging: Bool
    var forestWalkPhase: Double? = nil
    var forestDrawScale: CGFloat? = nil
    let dragSwingAngle: Double
    let landingBounceAge: Double?
    let pawSwatAge: Double?
    let lookOffset: CGPoint
    let actionElapsed: Double
    let snackFlight: DabingSnackFlight?
    let particles: [DabingParticle]

    /// Shared world-space renderer so Little Forest renders the exact same knitted plush Dabing
    /// (same V-knit stitches, flared boots, folded ears, tasseled scarf, and head accessories).
    func drawInWorld(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat, yardPose: DabingYardPose) {
        switch yardPose {
        case .walk(let facingLeft, let isWalking, let isSprinting):
            drawSideWalkingDabing(in: &ctx, x: x, y: y, scale: scale, facingLeft: facingLeft, isWalking: isWalking, isSprinting: isSprinting)
        case .sit(let blissful):
            drawThreeQuarterSeatedDabing(in: &ctx, x: x, y: y, scale: scale, blissful: blissful)
        case .eat:
            drawEatingSnackDabing(in: &ctx, x: x, y: y, scale: scale)
        case .happy:
            drawFrontCheeringDabing(in: &ctx, x: x, y: y, scale: scale)
        case .sleep(let flipX):
            drawCurledCompanionDabing(in: &ctx, x: x, y: y, scale: scale, flipX: flipX)
        }
    }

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
    private let tonguePink = Color(red: 0.93, green: 0.50, blue: 0.54)
    private let eyeDark = Color(red: 0.141, green: 0.078, blue: 0.051)
    private let eyeRim = Color(red: 0.357, green: 0.208, blue: 0.125)
    private let blush = Color(red: 0.957, green: 0.596, blue: 0.494, opacity: 0.26)
    private let blushStrong = Color(red: 0.957, green: 0.486, blue: 0.434, opacity: 0.44)

    var body: some View {
        Canvas { rawCtx, _ in
            let sf = settings.scalePreset.factor
            var ctx = rawCtx
            ctx.scaleBy(x: sf, y: sf)

            let logicalW = NativeDabingPetController.baseCanvasWidth
            let logicalH = NativeDabingPetController.baseCanvasHeight
            let cx = logicalW * 0.5
            let groundY = logicalH - 18

            // Compute landing squash & stretch anchored at groundY
            var petCtx = ctx
            if let age = landingBounceAge, settings.enablePhysics {
                let damp = exp(-7.5 * age) * cos(age * 20.0)
                let squashX = CGFloat(1.0 + 0.14 * damp)
                let squashY = CGFloat(1.0 - 0.14 * damp)
                petCtx.translateBy(x: cx, y: groundY)
                petCtx.scaleBy(x: squashX, y: squashY)
                petCtx.translateBy(x: -cx, y: -groundY)
            }

            if let walkPhase = forestWalkPhase {
                let spriteScale = (forestDrawScale ?? (sf * 0.98)) / max(0.01, sf)
                drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: spriteScale, facingLeft: flipX, isWalking: true, isSprinting: false, explicitWalkCycle: walkPhase)
            } else if isDragging && settings.enablePhysics {
                drawDanglingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, swingAngle: dragSwingAngle)
            } else {
                switch mode {
                case .patrol:
                    drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true)
                case .play:
                    switch fetchPhase {
                    case .watchingThrow:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: false)
                    case .chasing:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true, isSprinting: true)
                    case .catching:
                        drawPlayingYarnDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX)
                    case .returning:
                        drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: true, isSprinting: false, carryingBallInMouth: true)
                    case .returned, .idle:
                        drawFrontCheeringDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                    }
                case .snack:
                    drawEatingSnackDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                case .drink:
                    drawDrinkingDabing(in: &petCtx, x: cx + 16, y: groundY, scale: 0.98)
                case .groom:
                    drawGroomingDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0)
                case .stretch:
                    drawStretchingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX)
                case .happy:
                    drawFrontCheeringDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98)
                case .petting:
                    drawThreeQuarterSeatedDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0, blissful: true)
                case .sleep:
                    drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                case .rest, .curious:
                    if isPerchedOnFocus {
                        drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                    } else {
                        switch settings.anglePreference {
                        case .curled:
                            drawCurledCompanionDabing(in: &petCtx, x: cx, y: groundY, scale: 1.02, flipX: flipX)
                        case .side:
                            drawSideWalkingDabing(in: &petCtx, x: cx, y: groundY, scale: 0.98, facingLeft: flipX, isWalking: false)
                        case .auto, .front:
                            drawThreeQuarterSeatedDabing(in: &petCtx, x: cx, y: groundY, scale: 1.0, blissful: false)
                        }
                    }
                }
            }

            // Props drawn in front when appropriate
            if mode == .drink && actionElapsed < 3.4 {
                drawWaterBowl(in: &ctx, x: cx - 44, y: groundY - 2)
            } else if mode == .groom && actionElapsed < 2.85 {
                let sweep = sin(actionElapsed * 6.8)
                let bx = cx + CGFloat(sweep * 26)
                let by = groundY - 68 + CGFloat(abs(sweep) * 8)
                drawGroomBrush(in: &ctx, x: bx, y: by, angle: sweep * 0.28 - 0.12)
            }

            if let sf = snackFlight {
                let u = min(1, max(0, sf.progress))
                let sx = 24 + (cx - 24) * u
                let sy = 40 + (groundY - 62 - 40) * u - sin(u * .pi) * 54
                ctx.draw(Text(sf.emoji).font(.system(size: 22)), at: CGPoint(x: sx, y: sy))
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
                case .crumb:
                    let r = CGFloat(p.size * 0.5)
                    pCtx.fill(
                        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                        with: .color(Color(red: 0.90, green: 0.66, blue: 0.34))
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

    // MARK: A. Dedicated Playing-Yarn Pose (Dynamic Ball Tracking + Paw Swat + Pounce Lean)

    private func drawPlayingYarnDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool) {
        let shiftX: CGFloat = 0
        let swatPulse: Double = {
            guard let age = pawSwatAge else { return 0.5 }
            return sin(min(1.0, age / 0.36) * .pi)
        }()
        let crouch = CGFloat(4.5) * s
        let wag = sin(timeSec * 18.0) * 0.34
        let strokeW = max(1.15, 1.55 * s)
        let headAim: Double = 0.22

        var ctx = rootCtx
        ctx.translateBy(x: x + shiftX, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 4 * s - 10 * s, width: 72 * s, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
        )

        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        // Back legs planted in athletic pounce stance
        drawFlaredKnitLeg(in: &ctx, x: -20 * s, y: -26 * s + crouch * 0.4, w: 18 * s, h: 31 * s, angle: 0.26, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: -24 * s, y: -25 * s + crouch * 0.4, w: 18.5 * s, h: 31 * s, angle: 0.14, isBack: false)

        // Fast wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: -30 * s, y: -42 * s + crouch * 0.5)
        tailCtx.rotate(by: .radians(-0.55 + wag))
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
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Forward-leaning torso (pounce angle)
        var bodyCtx = ctx
        bodyCtx.translateBy(x: 0, y: crouch * 0.6)
        bodyCtx.rotate(by: .radians(0.08 - swatPulse * 0.14))

        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -30 * s, y: -42 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 6 * s, y: -46 * s), control: CGPoint(x: -10 * s, y: -37 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 11 * s, y: -66 * s), control: CGPoint(x: 10 * s, y: -58 * s))
        torsoPath.addLine(to: CGPoint(x: 27 * s, y: -64 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 30 * s, y: -37 * s), control: CGPoint(x: 30 * s, y: -52 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 12 * s, y: -19 * s), control: CGPoint(x: 28 * s, y: -20 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -25 * s, y: -23 * s), control: CGPoint(x: -12 * s, y: -18 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -30 * s, y: -42 * s), control: CGPoint(x: -35 * s, y: -31 * s))
        torsoPath.closeSubpath()
        bodyCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -32 * s, y: -64 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -38 * s, y: -52 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -47 * s, width: 22 * s, height: 28 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -35 * s, y: -66 * s, width: 68 * s, height: 50 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // Far front paw braced; Near front paw SWATTING UPWARD toward the yarn ball!
        drawFlaredKnitLeg(in: &bodyCtx, x: 14 * s, y: -27 * s, w: 17.5 * s, h: 31 * s, angle: -0.18, isBack: true)
        let swatAngle = -0.85 - swatPulse * 1.45 - max(0, -headAim) * 0.65
        drawFlaredKnitLeg(in: &bodyCtx, x: 16 * s, y: -34 * s, w: 18.5 * s, h: 30 * s, angle: swatAngle, isBack: false)

        // Scarf fluttering eagerly
        drawTwoTailScarf(in: &bodyCtx, x: 19 * s, y: -54 * s, s: 28 * s, sway: sin(timeSec * 12) * 0.14 + swatPulse * 0.2, longLen: 42 * s, shortLen: 20 * s, strokeW: strokeW)

        // Head locked onto the yarn ball!
        var headCtx = bodyCtx
        headCtx.translateBy(x: 22 * s, y: -72 * s)
        headCtx.rotate(by: .radians(headAim))

        let headRect = CGRect(x: -19.5 * s, y: -20 * s, width: 39 * s, height: 38 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 21 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.2 * s, width: 29 * s, height: 24.4 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Nose + excited open playful grin
        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: -2.6 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var mouth = Path()
        mouth.move(to: CGPoint(x: 24 * s, y: 3.5 * s))
        mouth.addLine(to: CGPoint(x: 23.5 * s, y: 8.0 * s))
        mouth.move(to: CGPoint(x: 15 * s, y: 7.5 * s))
        mouth.addQuadCurve(to: CGPoint(x: 28 * s, y: 7.0 * s), control: CGPoint(x: 22 * s, y: 13.5 * s))
        headCtx.stroke(mouth, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        // Playful little tongue peeking out
        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: 8.5 * s, width: 5.2 * s, height: 4.5 * s)), with: .color(tonguePink))

        // Wide focused eyes tracking the ball
        let gaze = CGPoint(x: 0.65, y: max(-0.85, min(0.6, sin(headAim))))
        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.5 * s, r: 3.5 * s, style: .open, gaze: gaze)
        drawKnitEye(in: &headCtx, x: 18.5 * s, y: -8.5 * s, r: 2.7 * s, style: .open, gaze: gaze)

        // Ear perked back with excitement
        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -9 * s, s: 38 * s, rot: 0.42 + swatPulse * 0.25, dir: -1, strokeW: strokeW)
    }

    // MARK: B. Dedicated Eating-Snack Pose (Phase 1: Catch -> Phase 2: Chomping -> Phase 3: Lip-Licking Bliss)

    private func drawEatingSnackDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let isCatching = (snackFlight != nil)
        let isLicking = (!isCatching && actionElapsed >= 1.95)
        let chewPhase = sin(timeSec * 16.5)
        let chewPuff = (isCatching || isLicking) ? 0.0 : max(0, chewPhase)
        let headBob = isCatching ? -4.0 * s : (isLicking ? sin(timeSec * 4.5) * 1.6 * s : CGFloat(abs(chewPhase)) * 3.4 * s)
        let wag = sin(timeSec * (isCatching ? 14 : (isLicking ? 11 : 18))) * 0.28
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        // Tail wagging happily
        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        // Seated back feet
        for (px, py, rot) in [(-22 * s, -9 * s, -0.18), (22 * s, -9 * s, 0.18)] {
            var footCtx = ctx
            footCtx.translateBy(x: px, y: py)
            footCtx.rotate(by: .radians(rot))
            let fp = Path(ellipseIn: CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s))
            footCtx.fill(fp, with: .color(whiteShade))
            footCtx.stroke(fp, with: .color(greyStroke), lineWidth: strokeW * 0.85)
        }

        // Torso
        let torsoRect = CGRect(x: -24 * s, y: -54 * s, width: 48 * s, height: 42 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Front paws: raised eagerly while catching, or patting tummy/holding crumbs while chewing!
        if isCatching {
            drawFlaredKnitLeg(in: &ctx, x: -18 * s, y: -38 * s, w: 15 * s, h: 25 * s, angle: 1.55, isBack: false)
            drawFlaredKnitLeg(in: &ctx, x: 18 * s, y: -38 * s, w: 15 * s, h: 25 * s, angle: -1.55, isBack: false)
        } else {
            let pat = sin(timeSec * 12) * 0.12
            drawFlaredKnitLeg(in: &ctx, x: -13 * s, y: -30 * s, w: 15.5 * s, h: 27 * s, angle: -0.35 + pat, isBack: false)
            drawFlaredKnitLeg(in: &ctx, x: 13 * s, y: -30 * s, w: 15.5 * s, h: 27 * s, angle: 0.35 - pat, isBack: false)
        }

        // Scarf
        drawTwoTailScarf(in: &ctx, x: 0, y: -51 * s, s: 28 * s, sway: sin(timeSec * 6) * 0.06, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        // Head
        var headCtx = ctx
        let headTilt = isCatching ? -0.14 : sin(timeSec * 8.2) * 0.06
        headCtx.translateBy(x: isCatching ? -4 * s : 0, y: -72 * s + headBob)
        headCtx.rotate(by: .radians(headTilt))

        let earPerky = isCatching ? 0.34 : 0.16 + chewPuff * 0.10
        drawFoldedEar(in: &headCtx, x: -18 * s, y: -6 * s, s: 37 * s, rot: earPerky, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -6 * s, s: 37 * s, rot: -earPerky, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        // Muzzle puffs wider when chewing!
        let puffW = CGFloat(chewPuff) * 4.5 * s
        let puffH = CGFloat(chewPuff) * 2.2 * s
        let my = 7 * s
        let muzRect = CGRect(x: -15 * s - puffW * 0.5, y: my - 11.5 * s - puffH * 0.3, width: 30 * s + puffW, height: 23 * s + puffH)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 17 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        // Nose + Catching "O" mouth OR Chewing munching mouth
        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))

        if isCatching {
            // Wide open "Aah!" catching mouth
            let openRect = CGRect(x: -5.5 * s, y: ny + 4.0 * s, width: 11.0 * s, height: 9.5 * s)
            headCtx.fill(Path(ellipseIn: openRect), with: .color(Color(red: 0.45, green: 0.18, blue: 0.18)))
            headCtx.fill(Path(ellipseIn: CGRect(x: -3.2 * s, y: ny + 8.5 * s, width: 6.4 * s, height: 4.5 * s)), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: openRect), with: .color(brown), lineWidth: 1.3 * s)
        } else if isLicking {
            var smile = Path()
            smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
            smile.addLine(to: CGPoint(x: 0, y: ny + 7.2 * s))
            smile.move(to: CGPoint(x: -7.2 * s, y: ny + 6.6 * s))
            smile.addQuadCurve(to: CGPoint(x: 7.2 * s, y: ny + 6.6 * s), control: CGPoint(x: 0, y: ny + 12.2 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
            let lickSweep = CGFloat(sin(timeSec * 8.5)) * 7.5 * s
            let lickUp = CGFloat(abs(sin(timeSec * 8.5))) * 3.2 * s
            let tongueRect = CGRect(x: lickSweep - 3.2 * s, y: ny + 5.2 * s - lickUp, width: 6.4 * s, height: 6.8 * s)
            headCtx.fill(Path(ellipseIn: tongueRect), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: tongueRect), with: .color(brown.opacity(0.6)), lineWidth: 0.9 * s)
        } else {
            let jawOpen = CGFloat(chewPuff) * 3.8 * s
            var chew = Path()
            chew.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
            chew.addLine(to: CGPoint(x: 0, y: ny + 6.8 * s))
            chew.move(to: CGPoint(x: -7.5 * s, y: ny + 6.5 * s))
            chew.addQuadCurve(to: CGPoint(x: 7.5 * s, y: ny + 6.5 * s), control: CGPoint(x: 0, y: ny + 10.5 * s + jawOpen))
            headCtx.stroke(chew, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        }

        // Cheeks & Eyes
        headCtx.fill(Path(ellipseIn: CGRect(x: -15.5 * s - puffW * 0.3, y: 1.2 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(isCatching ? blush : blushStrong))
        headCtx.fill(Path(ellipseIn: CGRect(x: 7.3 * s + puffW * 0.3, y: 1.2 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(isCatching ? blush : blushStrong))

        if isCatching {
            // Sparkling wide eyes looking up-left at incoming snack
            let gaze = CGPoint(x: -0.65, y: -0.75)
            drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.6 * s, style: .open, gaze: gaze)
            drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.6 * s, style: .open, gaze: gaze)
        } else {
            drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
            drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
        }
    }

    // MARK: C. Dedicated Drinking-Water Pose (Phase 1: Bow & Lap -> Phase 2: Lift & Swallow -> Phase 3: Puppy Head-Shake!)

    private func drawDrinkingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let isLapping = actionElapsed < 2.35
        let isShaking = actionElapsed >= 3.05
        let liftT = isLapping ? 0.0 : min(1.0, (actionElapsed - 2.35) / 0.55)
        let lapWave = sin(timeSec * 8.2)
        let dip = isLapping ? CGFloat(max(0, lapWave)) : 0.0
        let headShake = isShaking ? sin(timeSec * 36.0) * 0.34 : 0.0
        let wag = sin(timeSec * (isShaking ? 15.0 : 5.2)) * (isShaking ? 0.28 : 0.16)
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Ground shadow
        ctx.fill(
            Path(ellipseIn: CGRect(x: -38 * s, y: 4 * s - 10 * s, width: 76 * s, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        // Face LEFT toward the water bowl (x - 60)
        ctx.scaleBy(x: -1, y: 1)

        // Planted standing legs leaning slightly forward
        drawFlaredKnitLeg(in: &ctx, x: -20 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: 0.10, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 14 * s, y: -27 * s, w: 18 * s, h: 31 * s, angle: -0.18, isBack: true)

        // Gently wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: -32 * s, y: -44 * s)
        tailCtx.rotate(by: .radians(-0.35 + wag))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: 0, y: -4 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -21 * s, y: -3 * s), control: CGPoint(x: -13 * s, y: -10 * s))
        tailPath.addQuadCurve(to: CGPoint(x: -11 * s, y: 6 * s), control: CGPoint(x: -23 * s, y: 5 * s))
        tailPath.addQuadCurve(to: CGPoint(x: 2 * s, y: 3 * s), control: CGPoint(x: -3 * s, y: 5 * s))
        tailPath.closeSubpath()
        tailCtx.fill(tailPath, with: .color(greyMain))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -25.5 * s, y: -9.5 * s, width: 16 * s, height: 16 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Torso tilted forward toward bowl
        var bodyCtx = ctx
        bodyCtx.rotate(by: .radians(0.16 + Double(dip) * 0.05))

        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -31 * s, y: -44 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 6 * s, y: -44 * s), control: CGPoint(x: -10 * s, y: -38 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 14 * s, y: -54 * s), control: CGPoint(x: 11 * s, y: -50 * s))
        torsoPath.addLine(to: CGPoint(x: 31 * s, y: -46 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 30 * s, y: -28 * s), control: CGPoint(x: 32 * s, y: -38 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 12 * s, y: -19 * s), control: CGPoint(x: 26 * s, y: -20 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -26 * s, y: -23 * s), control: CGPoint(x: -12 * s, y: -18 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -31 * s, y: -44 * s), control: CGPoint(x: -37 * s, y: -31 * s))
        torsoPath.closeSubpath()
        bodyCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -34 * s, y: -56 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -39 * s, y: -53 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -43 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -36 * s, y: -56 * s, width: 70 * s, height: 42 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // Near legs
        drawFlaredKnitLeg(in: &ctx, x: -23 * s, y: -27 * s, w: 19 * s, h: 33 * s, angle: 0.08, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 9 * s, y: -26 * s, w: 19 * s, h: 31 * s, angle: -0.14, isBack: false)

        // Scarf around lowered neck
        drawTwoTailScarf(in: &bodyCtx, x: 22 * s, y: -44 * s, s: 27 * s, sway: Double(dip) * 0.14, longLen: 34 * s, shortLen: 18 * s, strokeW: strokeW)

        // Head smoothly lifts from water bowl -> swallows -> shakes off water droplets!
        var headCtx = ctx
        let headX = (35.0 - liftT * 11.0) * s
        let headY = (-34.0 - liftT * 32.0) * s + dip * 10.0 * s
        let headRot = (0.68 * (1.0 - liftT)) + Double(dip) * 0.24 + headShake
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headRot))

        let headRect = CGRect(x: -19 * s, y: -19.5 * s, width: 38 * s, height: 37 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 20 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.0 * s, width: 28 * s, height: 23.5 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        if isLapping && dip > 0.22 {
            let tongueLen = (dip - 0.22) * 14.0 * s
            let tPath = Path(roundedRect: CGRect(x: 22 * s, y: 6.5 * s, width: 5.6 * s, height: max(3.5 * s, tongueLen)), cornerRadius: 2.8 * s)
            headCtx.fill(tPath, with: .color(tonguePink))
            headCtx.stroke(tPath, with: .color(brown.opacity(0.65)), lineWidth: 0.9 * s)
        }

        headCtx.fill(Path(ellipseIn: CGRect(x: 19.5 * s, y: -2.6 * s, width: 7.8 * s, height: 6.0 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 23.5 * s, y: 3.5 * s))
        smile.addQuadCurve(to: CGPoint(x: 22.5 * s, y: 8.5 * s), control: CGPoint(x: 24.5 * s, y: 6.5 * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.5 * s), lineCap: .round))

        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.2 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 18.0 * s, y: -8.0 * s, r: 2.4 * s, style: .happy)

        let earAngle = isShaking ? (0.45 + headShake * 1.9) : (-0.45 * (1.0 - liftT) + 0.22 * liftT - Double(dip) * 0.14)
        drawFoldedEar(in: &headCtx, x: -9.5 * s, y: -6 * s, s: 37 * s, rot: earAngle, dir: -1, strokeW: strokeW)
    }

    // MARK: D. Dedicated Grooming Pose (Phase 1: Brush + Happy Leg Kick -> Phase 2: Full-Body Plush Fluff-Shake!)

    private func drawGroomingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat) {
        let isFluffShake = actionElapsed >= 2.85
        let brushWave = isFluffShake ? sin(timeSec * 32.0) * 1.35 : sin(actionElapsed * 6.8)
        let fluffPuff = isFluffShake ? CGFloat(0.11 + abs(sin(timeSec * 24.0)) * 0.05) : CGFloat(abs(brushWave)) * 0.075
        let legKick = isFluffShake ? 0.0 : sin(timeSec * 15.0) * 0.34
        let wag = sin(timeSec * (isFluffShake ? 22.0 : 14.0)) * 0.32
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        if isFluffShake {
            ctx.scaleBy(x: 1.0 + fluffPuff, y: 1.0 + fluffPuff * 0.55)
        } else {
            ctx.scaleBy(x: 1.0 + fluffPuff, y: 1.0 - fluffPuff * 0.85)
        }

        // Wagging tail
        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        // Left back leg kicking happily in the air! Right back leg planted.
        var kickFootCtx = ctx
        kickFootCtx.translateBy(x: -22 * s, y: -14 * s)
        kickFootCtx.rotate(by: .radians(-0.48 + legKick))
        let kfp = Path(ellipseIn: CGRect(x: -11.5 * s, y: -7 * s, width: 23 * s, height: 14 * s))
        kickFootCtx.fill(kfp, with: .color(whiteMain))
        kickFootCtx.stroke(kfp, with: .color(greyStroke), lineWidth: strokeW * 0.85)

        var plantedFootCtx = ctx
        plantedFootCtx.translateBy(x: 22 * s, y: -9 * s)
        plantedFootCtx.rotate(by: .radians(0.18))
        let pfp = Path(ellipseIn: CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s))
        plantedFootCtx.fill(pfp, with: .color(whiteShade))
        plantedFootCtx.stroke(pfp, with: .color(greyStroke), lineWidth: strokeW * 0.85)

        // Plump torso leaning into the brush
        var leanCtx = ctx
        leanCtx.rotate(by: .radians(brushWave * 0.055))

        let torsoRect = CGRect(x: -24 * s, y: -54 * s, width: 48 * s, height: 42 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        leanCtx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        leanCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        leanCtx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        // Front legs planted
        drawFlaredKnitLeg(in: &leanCtx, x: -11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: 0.06, isBack: false)
        drawFlaredKnitLeg(in: &leanCtx, x: 11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: -0.06, isBack: false)

        // Scarf
        drawTwoTailScarf(in: &leanCtx, x: 0, y: -51 * s, s: 28 * s, sway: brushWave * 0.08, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        // Blissful head leaning into the brush
        var headCtx = leanCtx
        headCtx.translateBy(x: CGFloat(brushWave * 3.0) * s, y: -71 * s)
        headCtx.rotate(by: .radians(brushWave * 0.09))

        drawFoldedEar(in: &headCtx, x: -18 * s, y: -5 * s, s: 37 * s, rot: 0.24 - brushWave * 0.12, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -5 * s, s: 37 * s, rot: -0.24 - brushWave * 0.12, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = 7 * s
        let muzRect = CGRect(x: -15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: 0, y: ny + 8.0 * s))
        smile.move(to: CGPoint(x: -6.8 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: 6.8 * s, y: ny + 6.8 * s), control: CGPoint(x: 0, y: ny + 13.0 * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        // Strong rosy blush + blissful closed happy eyes
        headCtx.fill(Path(ellipseIn: CGRect(x: -15.0 * s, y: 1.5 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(blushStrong))
        headCtx.fill(Path(ellipseIn: CGRect(x: 6.8 * s, y: 1.5 * s, width: 8.2 * s, height: 5.0 * s)), with: .color(blushStrong))
        drawKnitEye(in: &headCtx, x: -7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 7.6 * s, y: -5.4 * s, r: 3.4 * s, style: .happy)
    }

    // MARK: E. Dedicated Puppy Play-Bow Morning Stretch & Big Yawn (Hip-Anchored Kinematic Rig)

    private func drawStretchingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool) {
        let prog = min(1.0, max(0.0, actionElapsed / 1.55))
        let stretchAmt = CGFloat(sin(prog * .pi))
        let yawnOpen = CGFloat(max(0, sin(min(1.0, max(0.0, (prog - 0.18) / 0.62)) * .pi)))
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        // Soft ground shadow widens slightly as front paws slide forward
        let shW = (84 + stretchAmt * 14) * s
        ctx.fill(
            Path(ellipseIn: CGRect(x: -shW * 0.46, y: 4 * s - 10 * s, width: shW, height: 20 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        // Single hip pivot keeps rear legs, tail, arched torso, front legs, scarf, and head welded together
        let hipX = (-24 - stretchAmt * 3) * s
        let hipY = (-32 - stretchAmt * 4.5) * s
        let bowAngle = 0.16 + Double(stretchAmt) * 0.24

        // 1. Far rear leg planted at ground from hip joint
        drawFlaredKnitLeg(
            in: &ctx,
            x: hipX + 4 * s,
            y: hipY + 1 * s,
            w: 18 * s,
            h: (34 + stretchAmt * 4) * s,
            angle: 0.10 + Double(stretchAmt) * 0.06,
            isBack: true
        )

        // 2. Body coordinate space anchored directly at the hip joint
        var bodyCtx = ctx
        bodyCtx.translateBy(x: hipX, y: hipY)
        bodyCtx.rotate(by: .radians(bowAngle))

        // Far front leg attached directly to the front shoulder inside bodyCtx (slides forward cleanly)
        let farFrontAngle = -bowAngle - 0.74 - Double(stretchAmt) * 0.42
        drawFlaredKnitLeg(
            in: &bodyCtx,
            x: 42 * s,
            y: 2 * s,
            w: 17 * s,
            h: 32 * s,
            angle: farFrontAngle,
            isBack: true
        )

        // Tail anchored right at the rump inside bodyCtx
        var tailCtx = bodyCtx
        tailCtx.translateBy(x: -11 * s, y: -11 * s)
        tailCtx.rotate(by: .radians(-0.78 - Double(stretchAmt) * 0.25 + sin(timeSec * 8) * 0.18))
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
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        // Plump, continuous knitted torso spanning from rump (-13, -14) to chest/neck (+50, -14..+10)
        let backDip = stretchAmt * 5.5 * s
        var torsoPath = Path()
        torsoPath.move(to: CGPoint(x: -11 * s, y: -14 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 34 * s, y: -16 * s), control: CGPoint(x: 12 * s, y: -7 * s + backDip))
        torsoPath.addQuadCurve(to: CGPoint(x: 49 * s, y: -10 * s), control: CGPoint(x: 44 * s, y: -17 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: 48 * s, y: 9 * s), control: CGPoint(x: 54 * s, y: 0))
        torsoPath.addQuadCurve(to: CGPoint(x: 24 * s, y: 12 * s), control: CGPoint(x: 39 * s, y: 13 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -7 * s, y: 9 * s), control: CGPoint(x: 8 * s, y: 11 * s))
        torsoPath.addQuadCurve(to: CGPoint(x: -11 * s, y: -14 * s), control: CGPoint(x: -18 * s, y: -2 * s))
        torsoPath.closeSubpath()

        bodyCtx.fill(
            torsoPath,
            with: .linearGradient(
                Gradient(colors: [greyLight, greyMain, greyDark]),
                startPoint: CGPoint(x: -14 * s, y: -18 * s),
                endPoint: CGPoint(x: 52 * s, y: 14 * s)
            )
        )
        bodyCtx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -18 * s, y: -20 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 32 * s, y: -12 * s, width: 24 * s, height: 26 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -16 * s, y: -18 * s, width: 70 * s, height: 34 * s), step: 5.4 * s, color: knitMark)
        }
        bodyCtx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        // 3. Near front leg attached at front shoulder inside bodyCtx (in front of torso)
        let nearFrontAngle = -bowAngle - 0.64 - Double(stretchAmt) * 0.42
        drawFlaredKnitLeg(
            in: &bodyCtx,
            x: 37 * s,
            y: 3 * s,
            w: 18 * s,
            h: 32 * s,
            angle: nearFrontAngle,
            isBack: false
        )

        // 4. Near rear leg anchored at hip joint in world space (stays firmly planted on ground)
        drawFlaredKnitLeg(
            in: &ctx,
            x: hipX - 1 * s,
            y: hipY + 2 * s,
            w: 19 * s,
            h: (34 + stretchAmt * 4) * s,
            angle: 0.05 + Double(stretchAmt) * 0.05,
            isBack: false
        )

        // 5. Scarf & Head anchored directly to the torso's neck inside bodyCtx (zero gap!)
        drawTwoTailScarf(
            in: &bodyCtx,
            x: 42 * s,
            y: -10 * s,
            s: 27 * s,
            sway: 0.10 + Double(stretchAmt) * 0.08,
            longLen: 32 * s,
            shortLen: 17 * s,
            strokeW: strokeW,
            longAngle: -bowAngle * 0.7
        )

        var headCtx = bodyCtx
        headCtx.translateBy(x: 47 * s, y: -22 * s)
        headCtx.rotate(by: .radians(-bowAngle * 0.85 - 0.06 - Double(yawnOpen) * 0.16))

        let headRect = CGRect(x: -19 * s, y: -19.5 * s, width: 38 * s, height: 37 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 20 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.0 * s, width: 28 * s, height: 23.5 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        headCtx.fill(Path(ellipseIn: CGRect(x: 19.5 * s, y: -2.6 * s, width: 7.8 * s, height: 6.0 * s)), with: .color(brown))
        if yawnOpen > 0.15 {
            let yh = (4.5 + yawnOpen * 8.5) * s
            let yawnRect = CGRect(x: 16.5 * s, y: 4.5 * s, width: 9.5 * s, height: yh)
            headCtx.fill(Path(ellipseIn: yawnRect), with: .color(Color(red: 0.45, green: 0.18, blue: 0.18)))
            headCtx.fill(Path(ellipseIn: CGRect(x: 18.5 * s, y: 5.5 * s + yh * 0.45, width: 5.8 * s, height: yh * 0.48)), with: .color(tonguePink))
            headCtx.stroke(Path(ellipseIn: yawnRect), with: .color(brown), lineWidth: 1.2 * s)
        } else {
            var smile = Path()
            smile.move(to: CGPoint(x: 23.5 * s, y: 3.5 * s))
            smile.addQuadCurve(to: CGPoint(x: 22.5 * s, y: 8.5 * s), control: CGPoint(x: 24.5 * s, y: 6.5 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.5 * s), lineCap: .round))
        }

        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.2 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &headCtx, x: 18.0 * s, y: -8.0 * s, r: 2.4 * s, style: .happy)
        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -8 * s, s: 37 * s, rot: 0.30 + Double(stretchAmt) * 0.14, dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7.0 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: 0. Physics-Lifted Dangling Pose (when dragged)

    private func drawDanglingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, swingAngle: Double) {
        let kick = sin(timeSec * 15.0) * 0.24
        let earFlop = sin(timeSec * 11.0) * 0.10
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.fill(
            Path(ellipseIn: CGRect(x: x - 26 * s, y: y - 4 * s, width: 52 * s, height: 13 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.10))
        )

        let pivotY = y - 82 * s
        ctx.translateBy(x: x, y: pivotY)
        ctx.rotate(by: .radians(swingAngle))
        ctx.translateBy(x: 0, y: 74 * s)

        var tailCtx = ctx
        tailCtx.translateBy(x: 16 * s, y: -34 * s)
        tailCtx.rotate(by: .radians(0.65 + sin(timeSec * 16) * 0.28))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -16 * s, width: 11 * s, height: 18 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -19.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.80)

        drawFlaredKnitLeg(in: &ctx, x: -12 * s, y: -22 * s, w: 16.5 * s, h: 29 * s, angle: 0.16 + kick + swingAngle * 0.35, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 12 * s, y: -22 * s, w: 16.5 * s, h: 29 * s, angle: -0.16 - kick + swingAngle * 0.35, isBack: true)

        let torsoRect = CGRect(x: -20 * s, y: -56 * s, width: 40 * s, height: 40 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 17 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -20 * s, y: -56 * s), endPoint: CGPoint(x: 20 * s, y: -16 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -12.5 * s, y: -50 * s, width: 25 * s, height: 29 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        drawFlaredKnitLeg(in: &ctx, x: -19 * s, y: -44 * s, w: 15 * s, h: 25 * s, angle: 0.45 - kick * 0.9 + swingAngle * 0.4, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 19 * s, y: -44 * s, w: 15 * s, h: 25 * s, angle: -0.45 + kick * 0.9 + swingAngle * 0.4, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 0, y: -54 * s, s: 28 * s, sway: swingAngle * 0.85 + sin(timeSec * 10) * 0.08, longLen: 38 * s, shortLen: 19 * s, strokeW: strokeW)

        let hy = -74 * s
        drawFoldedEar(in: &ctx, x: -18 * s, y: hy - 5 * s, s: 37 * s, rot: 0.24 + earFlop + swingAngle * 0.25, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &ctx, x: 18 * s, y: hy - 5 * s, s: 37 * s, rot: -0.24 - earFlop + swingAngle * 0.25, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: hy - 20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        ctx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: hy - 8 * s), startRadius: 2 * s, endRadius: 22 * s))
        ctx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        ctx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = hy + 7 * s
        let muzRect = CGRect(x: -14.5 * s, y: my - 11 * s, width: 29 * s, height: 22 * s)
        let muzPath = Path(ellipseIn: muzRect)
        ctx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 15 * s))
        ctx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        ctx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        ctx.stroke(Path(ellipseIn: CGRect(x: -2.8 * s, y: ny + 4.5 * s, width: 5.6 * s, height: 4.8 * s)), with: .color(brown), lineWidth: max(1.2, 1.45 * s))

        drawKnitEye(in: &ctx, x: -7.5 * s, y: hy - 5.2 * s, r: 3.4 * s, style: .open, gaze: CGPoint(x: -swingAngle * 1.4, y: 0.45))
        drawKnitEye(in: &ctx, x: 7.5 * s, y: hy - 5.2 * s, r: 3.4 * s, style: .open, gaze: CGPoint(x: -swingAngle * 1.4, y: 0.45))
        ctx.fill(Path(ellipseIn: CGRect(x: -14.8 * s, y: hy + 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 7.2 * s, y: hy + 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
    }

    // MARK: 1. 3/4 Seated Companion Pose (Eye-Tracking + Head Tilt + Petting Bliss)

    private func drawThreeQuarterSeatedDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, blissful: Bool) {
        let breathe = CGFloat(sin(timeSec * (blissful ? 3.2 : 2.0))) * 1.6 * s
        let wagSpeed = blissful ? 16.5 : 4.2
        let wagAmp = blissful ? 0.36 : 0.16
        let wag = sin(timeSec * wagSpeed) * wagAmp
        let blink = !blissful && (timeSec.truncatingRemainder(dividingBy: 4.3) > 4.14)
        let strokeW = max(1.15, 1.55 * s)

        let gx = settings.enableEyeTracking ? lookOffset.x : 0
        let gy = settings.enableEyeTracking ? lookOffset.y : 0
        let headTilt = Double(gx) * 0.11 + (blissful ? sin(timeSec * 5.0) * 0.06 : sin(timeSec * 1.3) * 0.025)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        ctx.fill(
            Path(ellipseIn: CGRect(x: -36 * s, y: 3 * s - 9.5 * s, width: 72 * s, height: 19 * s)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.15))
        )

        var tailCtx = ctx
        tailCtx.translateBy(x: 21 * s, y: -22 * s - breathe * 0.3)
        tailCtx.rotate(by: .radians(0.68 + wag))
        let tailPath = Path(roundedRect: CGRect(x: -5.5 * s, y: -18 * s, width: 11 * s, height: 20 * s), cornerRadius: 5.5 * s)
        tailCtx.fill(tailPath, with: .color(greyDark))
        tailCtx.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.fill(Path(ellipseIn: CGRect(x: -6.5 * s, y: -21.5 * s, width: 13 * s, height: 13 * s)), with: .color(blueSoft))
        }
        tailCtx.stroke(tailPath, with: .color(greyStroke), lineWidth: strokeW * 0.82)

        for (px, py, rot) in [(-22 * s, -9 * s, -0.18), (22 * s, -9 * s, 0.18)] {
            var footCtx = ctx
            footCtx.translateBy(x: px, y: py)
            footCtx.rotate(by: .radians(rot))
            let fr = CGRect(x: -11 * s, y: -7 * s, width: 22 * s, height: 14 * s)
            let fp = Path(ellipseIn: fr)
            footCtx.fill(fp, with: .color(whiteShade))
            footCtx.drawLayer { layer in
                layer.clip(to: fp)
                drawKnitStitches(in: &layer, rect: fr, step: 4.5 * s, color: whiteKnit)
            }
            footCtx.stroke(fp, with: .color(greyStroke), lineWidth: strokeW * 0.85)
        }

        let torsoRect = CGRect(x: -24 * s, y: -54 * s - breathe * 0.5, width: 48 * s, height: 42 * s + breathe * 0.5)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 21 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -24 * s, y: -54 * s), endPoint: CGPoint(x: 24 * s, y: -12 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -14 * s, y: -49 * s - breathe * 0.4, width: 28 * s, height: 31 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        drawFlaredKnitLeg(in: &ctx, x: -11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: 0.05, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 11.5 * s, y: -28 * s, w: 16 * s, h: 29 * s, angle: -0.05, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 0, y: -51 * s - breathe * 0.6, s: 28 * s, sway: sin(timeSec * 2.2) * 0.045, longLen: 36 * s, shortLen: 18 * s, strokeW: strokeW)

        var headCtx = ctx
        let headX = gx * 3.5 * s
        let headY = -72 * s - breathe * 0.8 + gy * 2.2 * s + (blissful ? 2.5 * s : 0)
        headCtx.translateBy(x: headX, y: headY)
        headCtx.rotate(by: .radians(headTilt))

        let earLift = blissful ? 0.14 : (mode == .curious ? 0.16 : 0.0)
        drawFoldedEar(in: &headCtx, x: -18 * s, y: -6 * s, s: 37 * s, rot: 0.16 + earLift - Double(gx) * 0.06, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &headCtx, x: 18 * s, y: -6 * s, s: 37 * s, rot: -0.16 - earLift - Double(gx) * 0.06, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: -20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 22 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let mx = gx * 2.4 * s
        let my = 7 * s + gy * 1.5 * s
        let muzRect = CGRect(x: mx - 15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: mx - 3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.6 * s, color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        headCtx.fill(Path(ellipseIn: CGRect(x: mx - 4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: mx, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: mx, y: ny + 8.0 * s))
        smile.move(to: CGPoint(x: mx - 6.4 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: mx + 6.4 * s, y: ny + 6.8 * s), control: CGPoint(x: mx, y: ny + (blissful ? 13.0 : 11.2) * s))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        let cheekColor = blissful ? blushStrong : blush
        headCtx.fill(Path(ellipseIn: CGRect(x: mx - 14.8 * s, y: 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(cheekColor))
        headCtx.fill(Path(ellipseIn: CGRect(x: mx + 7.2 * s, y: 1.5 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(cheekColor))

        let eyeStyle: EyeStyle = blissful ? .happy : (blink ? .blinking : .open)
        let gazeVec = CGPoint(x: gx, y: gy)
        drawKnitEye(in: &headCtx, x: mx - 7.6 * s, y: -5.4 * s + gy * 1.1 * s, r: 3.3 * s, style: eyeStyle, gaze: gazeVec)
        drawKnitEye(in: &headCtx, x: mx + 7.6 * s, y: -5.4 * s + gy * 1.1 * s, r: 3.3 * s, style: eyeStyle, gaze: gazeVec)

        var bL = Path()
        bL.addArc(center: CGPoint(x: mx - 11.2 * s, y: -9.8 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.85), endAngle: .radians(-.pi * 0.30), clockwise: false)
        headCtx.stroke(bL, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        var bR = Path()
        bR.addArc(center: CGPoint(x: mx + 11.2 * s, y: -9.8 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.70), endAngle: .radians(-.pi * 0.15), clockwise: false)
        headCtx.stroke(bR, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        drawHeadAccessory(in: &headCtx, cx: mx, eyeY: -5.4 * s + gy * 1.1 * s, topY: -20.0 * s, scale: s, isSide: false)
    }

    // MARK: 2. Authentic Side-Profile Walking / Standing Pose

    private func drawSideWalkingDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale s: CGFloat, facingLeft: Bool, isWalking: Bool, isSprinting: Bool = false, carryingBallInMouth: Bool = false, explicitWalkCycle: Double? = nil) {
        let cadence = isSprinting ? 17.5 : (carryingBallInMouth ? 13.5 : settings.moveSpeed.walkCadence)
        let walkCycle = explicitWalkCycle ?? (timeSec * cadence)
        let strideAmp: Double = explicitWalkCycle != nil ? 0.50 : (isSprinting ? 0.50 : 0.36)
        let stepBounce: CGFloat = explicitWalkCycle != nil ? 7.5 : (isSprinting ? 9.5 : 5.0)
        let swing = isWalking ? sin(walkCycle) * strideAmp : 0.0
        let jumpZ = isWalking ? CGFloat(abs(sin(walkCycle))) * stepBounce : CGFloat(sin(timeSec * 2.0)) * 0.9
        let wag = sin(timeSec * (isSprinting ? 18.0 : (isWalking ? 10.5 : 4.2))) * (isSprinting ? 0.38 : (isWalking ? 0.30 : 0.16))
        let scarfSway = sin(timeSec * (isSprinting ? 14.0 : (isWalking ? 8.0 : 2.4))) * (isSprinting ? 0.22 : (isWalking ? 0.11 : 0.04))
        let blink = !isWalking && (timeSec.truncatingRemainder(dividingBy: 4.5) > 4.35)
        let strokeW = max(1.15, 1.55 * s)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)

        let shScale = max(0.68, 1.0 - max(0, jumpZ) * 0.012)
        ctx.fill(
            Path(ellipseIn: CGRect(x: -38 * s * shScale, y: 4 * s - 11 * s * shScale, width: 76 * s * shScale, height: 22 * s * shScale)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.16))
        )

        ctx.translateBy(x: 0, y: -jumpZ * s)
        if facingLeft { ctx.scaleBy(x: -1, y: 1) }

        drawFlaredKnitLeg(in: &ctx, x: -21 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: -swing * 0.85 + 0.14, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 15 * s, y: -28 * s, w: 18 * s, h: 32 * s, angle: swing * 0.85 - 0.05, isBack: true)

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

        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -34 * s, y: -64 * s), endPoint: CGPoint(x: 30 * s, y: -18 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -39 * s, y: -53 * s, width: 22 * s, height: 26 * s)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: 13 * s, y: -47 * s, width: 22 * s, height: 28 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: CGRect(x: -36 * s, y: -68 * s, width: 70 * s, height: 52 * s), step: 5.4 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), style: StrokeStyle(lineWidth: strokeW, lineJoin: .round))

        drawFlaredKnitLeg(in: &ctx, x: -23 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: swing + 0.12, isBack: false)
        drawFlaredKnitLeg(in: &ctx, x: 10 * s, y: -27 * s, w: 19.5 * s, h: 33 * s, angle: -swing - 0.03, isBack: false)

        drawTwoTailScarf(in: &ctx, x: 19 * s, y: -54 * s, s: 28 * s, sway: scarfSway, longLen: 44 * s, shortLen: 21 * s, strokeW: strokeW)

        var headCtx = ctx
        headCtx.translateBy(x: 22 * s, y: -73 * s)
        headCtx.rotate(by: .radians(-0.08 + (isWalking ? sin(walkCycle * 2) * 0.03 : sin(timeSec * 1.4) * 0.02)))

        let headRect = CGRect(x: -19.5 * s, y: -20 * s, width: 39 * s, height: 38 * s)
        let headPath = Path(ellipseIn: headRect)
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: -8 * s), startRadius: 2 * s, endRadius: 21 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzRect = CGRect(x: 1 * s, y: -7.2 * s, width: 29 * s, height: 24.4 * s)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: 12 * s, y: 1 * s), startRadius: 1 * s, endRadius: 15 * s))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.8 * s, color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

        headCtx.fill(Path(ellipseIn: CGRect(x: 20 * s, y: -2.6 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        if carryingBallInMouth {
            // Yarn ball held proudly right in Dabing's mouth!
            let br = 10.5 * s
            let bx = 26.5 * s
            let by = 9.5 * s
            let ballCircle = Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2))
            headCtx.fill(ballCircle, with: .radialGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), center: CGPoint(x: bx - 3 * s, y: by - 3 * s), startRadius: 1, endRadius: br * 1.2))
            headCtx.stroke(ballCircle, with: .color(scarf.dark), lineWidth: 1.2 * s)
            var bt = Path()
            bt.addArc(center: CGPoint(x: bx - 1.5 * s, y: by - 1.5 * s), radius: br * 0.6, startAngle: .radians(0.2), endAngle: .radians(2.5), clockwise: false)
            headCtx.stroke(bt, with: .color(.white.opacity(0.7)), lineWidth: 1.4 * s)
        } else {
            var smile = Path()
            smile.move(to: CGPoint(x: 24 * s, y: 3.5 * s))
            smile.addQuadCurve(to: CGPoint(x: 23 * s, y: 9.5 * s), control: CGPoint(x: 25 * s, y: 7.5 * s))
            smile.move(to: CGPoint(x: 14 * s, y: 8.2 * s))
            smile.addQuadCurve(to: CGPoint(x: 28.5 * s, y: 7.2 * s), control: CGPoint(x: 22 * s, y: 14 * s))
            headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))
        }

        let sideEye: EyeStyle = isWalking ? .happy : (blink ? .blinking : .open)
        let localGaze = settings.enableEyeTracking ? CGPoint(x: facingLeft ? -lookOffset.x : lookOffset.x, y: lookOffset.y) : .zero
        drawKnitEye(in: &headCtx, x: 8.5 * s, y: -6.5 * s, r: 3.3 * s, style: sideEye, gaze: localGaze)
        drawKnitEye(in: &headCtx, x: 18.5 * s, y: -8.5 * s, r: 2.5 * s, style: sideEye, gaze: localGaze)

        var brow = Path()
        brow.addArc(center: CGPoint(x: 2.5 * s, y: -10.5 * s), radius: 5.2 * s, startAngle: .radians(-.pi * 0.92), endAngle: .radians(-.pi * 0.35), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))

        drawFoldedEar(in: &headCtx, x: -10.5 * s, y: -8 * s, s: 38 * s, rot: 0.24 + (isWalking ? sin(walkCycle) * 0.08 : 0), dir: -1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: 4 * s, eyeY: -7.0 * s, topY: -19.5 * s, scale: s, isSide: true)
    }

    // MARK: 3. Front Cheering Pose (Happy Celebration)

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

        drawFlaredKnitLeg(in: &ctx, x: -13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: 0.10, isBack: true)
        drawFlaredKnitLeg(in: &ctx, x: 13 * s, y: -24 * s, w: 17 * s, h: 28 * s, angle: -0.10, isBack: true)

        let torsoRect = CGRect(x: -22 * s, y: -54 * s, width: 44 * s, height: 37 * s)
        let torsoPath = Path(roundedRect: torsoRect, cornerRadius: 18 * s)
        ctx.fill(torsoPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -22 * s, y: -54 * s), endPoint: CGPoint(x: 22 * s, y: -17 * s)))
        ctx.drawLayer { layer in
            layer.clip(to: torsoPath)
            layer.fill(Path(ellipseIn: CGRect(x: -13.5 * s, y: -48.5 * s, width: 27 * s, height: 29 * s)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: torsoRect, step: 5.2 * s, color: knitMark)
        }
        ctx.stroke(torsoPath, with: .color(greyStroke), lineWidth: strokeW)

        for side in [-1.0, 1.0] {
            var armCtx = ctx
            armCtx.translateBy(x: CGFloat(side) * 20 * s, y: -41 * s)
            armCtx.rotate(by: .radians(side * (-2.18 + cheerWave)))
            drawFlaredKnitLeg(in: &armCtx, x: 0, y: 0, w: 15.5 * s, h: 26 * s, angle: 0, isBack: false)
        }

        drawTwoTailScarf(in: &ctx, x: 0, y: -52 * s, s: 28 * s, sway: scarfSway, longLen: 38 * s, shortLen: 19 * s, strokeW: strokeW)

        let hy = -73 * s
        drawFoldedEar(in: &ctx, x: -18 * s, y: hy - 5 * s, s: 37 * s, rot: 0.36, dir: -1, strokeW: strokeW)
        drawFoldedEar(in: &ctx, x: 18 * s, y: hy - 5 * s, s: 37 * s, rot: -0.36, dir: 1, strokeW: strokeW)

        let headRect = CGRect(x: -20 * s, y: hy - 20.5 * s, width: 40 * s, height: 39 * s)
        let headPath = Path(ellipseIn: headRect)
        ctx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -5 * s, y: hy - 8 * s), startRadius: 2 * s, endRadius: 22 * s))
        ctx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: 5.0 * s, color: knitMark)
        }
        ctx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let my = hy + 7 * s
        let muzRect = CGRect(x: -15 * s, y: my - 11.5 * s, width: 30 * s, height: 23 * s)
        let muzPath = Path(ellipseIn: muzRect)
        ctx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: -3 * s, y: my - 3 * s), startRadius: 1 * s, endRadius: 16 * s))
        ctx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: 4.6 * s, color: whiteKnit)
        }
        ctx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let ny = my - 4.2 * s
        ctx.fill(Path(ellipseIn: CGRect(x: -4.0 * s, y: ny - 3.1 * s, width: 8.0 * s, height: 6.2 * s)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: 0, y: ny + 3.0 * s))
        smile.addLine(to: CGPoint(x: 0, y: ny + 8.5 * s))
        smile.move(to: CGPoint(x: -6.8 * s, y: ny + 6.8 * s))
        smile.addQuadCurve(to: CGPoint(x: 6.8 * s, y: ny + 6.8 * s), control: CGPoint(x: 0, y: ny + 12.2 * s))
        ctx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, 1.55 * s), lineCap: .round))

        ctx.fill(Path(ellipseIn: CGRect(x: -14.8 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 7.2 * s, y: hy + 1.7 * s, width: 7.6 * s, height: 4.6 * s)), with: .color(blush))

        drawKnitEye(in: &ctx, x: -7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)
        drawKnitEye(in: &ctx, x: 7.5 * s, y: hy - 5.5 * s, r: 3.2 * s, style: .happy)

        var bL = Path()
        bL.addArc(center: CGPoint(x: -11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.85), endAngle: .radians(-.pi * 0.30), clockwise: false)
        ctx.stroke(bL, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        var bR = Path()
        bR.addArc(center: CGPoint(x: 11.5 * s, y: hy - 9.5 * s), radius: 4.8 * s, startAngle: .radians(-.pi * 0.70), endAngle: .radians(-.pi * 0.15), clockwise: false)
        ctx.stroke(bR, with: .color(brown), style: StrokeStyle(lineWidth: max(1.1, 1.4 * s), lineCap: .round))
        drawHeadAccessory(in: &ctx, cx: 0, eyeY: hy - 5.5 * s, topY: hy - 20.0 * s, scale: s, isSide: false)
    }

    // MARK: 4. Curled Companion Pose (Sleep / Curled Rest)

    private func drawCurledCompanionDabing(in rootCtx: inout GraphicsContext, x: CGFloat, y: CGFloat, scale: CGFloat, flipX: Bool) {
        let s = 44.0 * scale
        let strokeW = max(1.25, s * 0.048)
        let isSleep = (mode == .sleep)
        let isCurious = (mode == .curious)
        let isRest = (!isSleep && !isCurious)

        let breatheRate = isSleep ? 1.35 : isRest ? 1.75 : 2.15
        let breatheAmp = isSleep ? 0.038 : 0.025
        let breathe = CGFloat(sin(timeSec * breatheRate)) * s * breatheAmp
        let blink = isCurious && (timeSec.truncatingRemainder(dividingBy: 4.6) > 4.44)

        var ctx = rootCtx
        ctx.translateBy(x: x, y: y)
        if flipX { ctx.scaleBy(x: -1, y: 1) }

        ctx.fill(
            Path(ellipseIn: CGRect(x: -s * 1.24, y: s * 0.06 - s * 0.28, width: s * 2.48, height: s * 0.56)),
            with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.14))
        )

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

        let bodyY = -s * 0.37 - breathe * 0.5
        let bodyRy = s * 0.45 + breathe * 0.45
        let bodyRect = CGRect(x: s * 0.05 - s * 0.96, y: bodyY - bodyRy, width: s * 1.92, height: bodyRy * 2)
        let bodyPath = Path(ellipseIn: bodyRect)
        ctx.fill(bodyPath, with: .linearGradient(Gradient(colors: [greyLight, greyMain, greyDark]), startPoint: CGPoint(x: -s * 0.8, y: bodyY - bodyRy), endPoint: CGPoint(x: s * 0.8, y: bodyY + bodyRy)))
        ctx.drawLayer { layer in
            layer.clip(to: bodyPath)
            layer.fill(Path(ellipseIn: CGRect(x: s * 0.48, y: bodyY - bodyRy * 0.80, width: s * 0.68, height: bodyRy * 1.24)), with: .color(blueSoft))
            layer.fill(Path(ellipseIn: CGRect(x: -s * 0.86, y: bodyY - bodyRy * 0.30, width: s * 0.60, height: bodyRy * 1.04)), with: .color(blueSoft))
            drawKnitStitches(in: &layer, rect: bodyRect, step: max(2.5, s * 0.155), color: knitMark)
        }
        ctx.stroke(bodyPath, with: .color(greyStroke), lineWidth: strokeW)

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

        var scfCtx = ctx
        scfCtx.translateBy(x: -s * 0.30, y: -s * 0.38 - breathe * 0.45)
        scfCtx.rotate(by: .radians(-0.18))
        drawTwoTailScarf(in: &scfCtx, x: 0, y: 0, s: s * 0.82, sway: sin(timeSec * 1.4) * 0.035, longLen: s * 0.30, shortLen: s * 0.20, strokeW: strokeW, longAngle: -0.35)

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
        headCtx.fill(headPath, with: .radialGradient(Gradient(colors: [greyLight, greyMain, greyDark]), center: CGPoint(x: -s * 0.12, y: -s * 0.18), startRadius: s * 0.05, endRadius: s * 0.48))
        headCtx.drawLayer { layer in
            layer.clip(to: headPath)
            drawKnitStitches(in: &layer, rect: headRect, step: max(2.4, s * 0.145), color: knitMark)
        }
        headCtx.stroke(headPath, with: .color(greyStroke), lineWidth: strokeW)

        let muzzleX = isCurious ? -s * 0.14 : -s * 0.22
        let muzzleY = s * 0.16
        let muzRect = CGRect(x: muzzleX - s * 0.34, y: muzzleY - s * 0.25, width: s * 0.68, height: s * 0.50)
        let muzPath = Path(ellipseIn: muzRect)
        headCtx.fill(muzPath, with: .radialGradient(Gradient(colors: [.white, whiteMain, whiteShade]), center: CGPoint(x: muzzleX - s * 0.08, y: muzzleY - s * 0.08), startRadius: s * 0.03, endRadius: s * 0.36))
        headCtx.drawLayer { layer in
            layer.clip(to: muzPath)
            drawKnitStitches(in: &layer, rect: muzRect, step: max(2.3, s * 0.135), color: whiteKnit)
        }
        headCtx.stroke(muzPath, with: .color(greyStroke), lineWidth: strokeW * 0.86)

        let noseX = isCurious ? -s * 0.18 : -s * 0.32
        let noseY = s * 0.07
        headCtx.fill(Path(ellipseIn: CGRect(x: noseX - s * 0.09, y: noseY - s * 0.068, width: s * 0.18, height: s * 0.136)), with: .color(brown))
        var smile = Path()
        smile.move(to: CGPoint(x: noseX, y: noseY + s * 0.062))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.18), control: CGPoint(x: noseX + s * 0.01, y: noseY + s * 0.14))
        smile.move(to: CGPoint(x: noseX - s * 0.12, y: noseY + s * 0.14))
        smile.addQuadCurve(to: CGPoint(x: noseX + s * 0.16, y: noseY + s * 0.14), control: CGPoint(x: noseX + s * 0.02, y: noseY + s * 0.25))
        headCtx.stroke(smile, with: .color(brown), style: StrokeStyle(lineWidth: max(1.25, s * 0.038), lineCap: .round))

        var brow = Path()
        brow.addArc(center: CGPoint(x: -s * 0.12, y: -s * 0.20), radius: s * 0.105, startAngle: .radians(-.pi * 0.78), endAngle: .radians(-.pi * 0.22), clockwise: false)
        headCtx.stroke(brow, with: .color(brown), style: StrokeStyle(lineWidth: max(1.2, s * 0.034), lineCap: .round))
        headCtx.fill(Path(ellipseIn: CGRect(x: -s * 0.105, y: s * 0.06, width: s * 0.17, height: s * 0.10)), with: .color(blush))

        let localGaze = settings.enableEyeTracking ? CGPoint(x: flipX ? -lookOffset.x : lookOffset.x, y: lookOffset.y) : .zero
        if isCurious {
            drawKnitEye(in: &headCtx, x: -s * 0.25, y: -s * 0.11, r: s * 0.068, style: blink ? .blinking : .open, gaze: localGaze)
            drawKnitEye(in: &headCtx, x: s * 0.04, y: -s * 0.12, r: s * 0.072, style: blink ? .blinking : .open, gaze: localGaze)
        } else if isRest {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.09, r: s * 0.074, style: .halfSquint)
        } else {
            drawKnitEye(in: &headCtx, x: -s * 0.18, y: -s * 0.07, r: s * 0.080, style: .sleeping)
        }

        let dreamTwitch = isSleep && (timeSec.truncatingRemainder(dividingBy: 7.2) > 6.75) ? sin(timeSec * 30.0) * 0.10 : 0.0
        let earRot = (isCurious ? -0.18 : isRest ? -0.04 : 0.08) + dreamTwitch
        drawFoldedEar(in: &headCtx, x: s * 0.27, y: -s * 0.14, s: s * 0.86, rot: earRot, dir: 1, strokeW: strokeW)
        drawHeadAccessory(in: &headCtx, cx: -s * 0.04, eyeY: -s * 0.10, topY: -s * 0.45, scale: s / 44.0, isSide: true)
    }

    // MARK: Head Accessories (Study Glasses / Bow / Sleep Cap / Little Sprout)

    private var activeAccessory: DabingAccessory {
        if settings.accessory == .none && focusActive && settings.focusBehavior == .sitQuiet {
            return .glasses
        }
        return settings.accessory
    }

    private func drawHeadAccessory(in ctx: inout GraphicsContext, cx: CGFloat, eyeY: CGFloat, topY: CGFloat, scale s: CGFloat, isSide: Bool) {
        switch activeAccessory {
        case .none:
            return
        case .glasses:
            let frameColor = Color(red: 0.34, green: 0.24, blue: 0.16)
            let lensTint = Color.white.opacity(0.24)
            if isSide {
                let r = 6.2 * s
                let lx = cx + 5.5 * s
                let lens = Path(ellipseIn: CGRect(x: lx - r, y: eyeY - r, width: r * 2, height: r * 2))
                ctx.fill(lens, with: .color(lensTint))
                ctx.stroke(lens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                var arm = Path()
                arm.move(to: CGPoint(x: lx - r, y: eyeY))
                arm.addLine(to: CGPoint(x: lx - r - 11 * s, y: eyeY - 1.5 * s))
                ctx.stroke(arm, with: .color(frameColor), lineWidth: max(1.0, 1.3 * s))
            } else {
                let r = 6.2 * s
                let sep = 7.6 * s
                let leftLens = Path(ellipseIn: CGRect(x: cx - sep - r, y: eyeY - r, width: r * 2, height: r * 2))
                let rightLens = Path(ellipseIn: CGRect(x: cx + sep - r, y: eyeY - r, width: r * 2, height: r * 2))
                ctx.fill(leftLens, with: .color(lensTint))
                ctx.fill(rightLens, with: .color(lensTint))
                ctx.stroke(leftLens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                ctx.stroke(rightLens, with: .color(frameColor), lineWidth: max(1.1, 1.45 * s))
                var bridge = Path()
                bridge.move(to: CGPoint(x: cx - sep + r, y: eyeY))
                bridge.addQuadCurve(to: CGPoint(x: cx + sep - r, y: eyeY), control: CGPoint(x: cx, y: eyeY - 2.2 * s))
                ctx.stroke(bridge, with: .color(frameColor), lineWidth: max(1.0, 1.35 * s))
            }
        case .bow:
            var bCtx = ctx
            bCtx.translateBy(x: cx + (isSide ? -4 * s : 11 * s), y: topY + 2 * s)
            bCtx.rotate(by: .radians(isSide ? -0.18 : 0.24))
            let bowMain = Color(red: 0.91, green: 0.42, blue: 0.56)
            let bowDark = Color(red: 0.72, green: 0.26, blue: 0.40)
            var leftWing = Path()
            leftWing.move(to: .zero)
            leftWing.addQuadCurve(to: CGPoint(x: -11 * s, y: -5 * s), control: CGPoint(x: -6 * s, y: -8 * s))
            leftWing.addQuadCurve(to: CGPoint(x: -10 * s, y: 5 * s), control: CGPoint(x: -13 * s, y: 0))
            leftWing.closeSubpath()
            var rightWing = Path()
            rightWing.move(to: .zero)
            rightWing.addQuadCurve(to: CGPoint(x: 11 * s, y: -5 * s), control: CGPoint(x: 6 * s, y: -8 * s))
            rightWing.addQuadCurve(to: CGPoint(x: 10 * s, y: 5 * s), control: CGPoint(x: 13 * s, y: 0))
            rightWing.closeSubpath()
            bCtx.fill(leftWing, with: .color(bowMain))
            bCtx.fill(rightWing, with: .color(bowMain))
            bCtx.stroke(leftWing, with: .color(bowDark), lineWidth: 1.0 * s)
            bCtx.stroke(rightWing, with: .color(bowDark), lineWidth: 1.0 * s)
            bCtx.fill(Path(ellipseIn: CGRect(x: -3 * s, y: -3 * s, width: 6 * s, height: 6 * s)), with: .color(bowDark))
        case .sleepCap:
            var cCtx = ctx
            cCtx.translateBy(x: cx, y: topY + 3 * s)
            var cap = Path()
            cap.move(to: CGPoint(x: -15 * s, y: 2 * s))
            cap.addQuadCurve(to: CGPoint(x: 14 * s, y: 2 * s), control: CGPoint(x: 0, y: -18 * s))
            cap.addQuadCurve(to: CGPoint(x: -15 * s, y: 2 * s), control: CGPoint(x: 0, y: 5 * s))
            cap.closeSubpath()
            cCtx.fill(cap, with: .linearGradient(Gradient(colors: [blueSoft, scarf.main]), startPoint: CGPoint(x: -14 * s, y: -12 * s), endPoint: CGPoint(x: 14 * s, y: 4 * s)))
            cCtx.stroke(cap, with: .color(greyStroke), lineWidth: 1.1 * s)
            var tail = Path()
            tail.move(to: CGPoint(x: 2 * s, y: -11 * s))
            tail.addQuadCurve(to: CGPoint(x: -18 * s, y: -5 * s), control: CGPoint(x: -10 * s, y: -16 * s))
            cCtx.stroke(tail, with: .color(scarf.main), style: StrokeStyle(lineWidth: 5.5 * s, lineCap: .round))
            let cuff = Path(roundedRect: CGRect(x: -16 * s, y: -1.5 * s, width: 31 * s, height: 6 * s), cornerRadius: 3 * s)
            cCtx.fill(cuff, with: .color(whiteMain))
            cCtx.stroke(cuff, with: .color(greyStroke), lineWidth: 1.0 * s)
            let pom = Path(ellipseIn: CGRect(x: -23 * s, y: -9 * s, width: 8.5 * s, height: 8.5 * s))
            cCtx.fill(pom, with: .color(whiteMain))
            cCtx.stroke(pom, with: .color(greyStroke), lineWidth: 1.0 * s)
        case .sprout:
            var sCtx = ctx
            let sway = sin(timeSec * 3.4) * 0.12
            sCtx.translateBy(x: cx, y: topY + 1 * s)
            sCtx.rotate(by: .radians(sway))
            let stemColor = Color(red: 0.25, green: 0.62, blue: 0.34)
            let leafLight = Color(red: 0.44, green: 0.80, blue: 0.46)
            var stem = Path()
            stem.move(to: .zero)
            stem.addQuadCurve(to: CGPoint(x: 0, y: -12 * s), control: CGPoint(x: 2.5 * s, y: -6 * s))
            sCtx.stroke(stem, with: .color(stemColor), style: StrokeStyle(lineWidth: 2.0 * s, lineCap: .round))
            var leafL = Path()
            leafL.move(to: CGPoint(x: 0, y: -10 * s))
            leafL.addQuadCurve(to: CGPoint(x: -10 * s, y: -16 * s), control: CGPoint(x: -6 * s, y: -18 * s))
            leafL.addQuadCurve(to: CGPoint(x: 0, y: -10 * s), control: CGPoint(x: -5 * s, y: -8 * s))
            var leafR = Path()
            leafR.move(to: CGPoint(x: 0, y: -11 * s))
            leafR.addQuadCurve(to: CGPoint(x: 10 * s, y: -17 * s), control: CGPoint(x: 6 * s, y: -19 * s))
            leafR.addQuadCurve(to: CGPoint(x: 0, y: -11 * s), control: CGPoint(x: 5 * s, y: -9 * s))
            sCtx.fill(leafL, with: .color(leafLight))
            sCtx.fill(leafR, with: .color(leafLight))
            sCtx.stroke(leafL, with: .color(stemColor), lineWidth: 1.0 * s)
            sCtx.stroke(leafR, with: .color(stemColor), lineWidth: 1.0 * s)
        }
    }

    // MARK: Shared Authentic Primitives

    private enum EyeStyle { case open, happy, sleeping, halfSquint, blinking }

    private func drawKnitEye(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, r: CGFloat, style: EyeStyle, gaze: CGPoint = .zero) {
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
            let gx = max(-1, min(1, gaze.x)) * r * 0.28
            let gy = max(-1, min(1, gaze.y)) * r * 0.26
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 1.08, y: y - r * 1.08, width: r * 2.16, height: r * 2.16)), with: .color(eyeRim))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.88 + gx * 0.5, y: y - r * 0.88 + gy * 0.5, width: r * 1.76, height: r * 1.76)), with: .color(eyeDark))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.65 + gx, y: y - r * 0.67 + gy, width: r * 0.70, height: r * 0.70)), with: .color(.white))
            ctx.fill(Path(ellipseIn: CGRect(x: x + r * 0.14 + gx * 0.7, y: y + r * 0.12 + gy * 0.7, width: r * 0.32, height: r * 0.32)), with: .color(.white.opacity(0.55)))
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

        ctx.fill(legPath, with: .linearGradient(Gradient(colors: [isBack ? greyDark : greyLight, isBack ? greyDark : greyMain, greyDark]), startPoint: CGPoint(x: -botW, y: 0), endPoint: CGPoint(x: botW, y: h)))
        ctx.drawLayer { layer in
            layer.clip(to: legPath)
            drawKnitStitches(in: &layer, rect: CGRect(x: -botW, y: 0, width: botW * 2, height: h * 0.65), step: max(2.8, w * 0.24), color: knitMark)

            var boot = Path()
            boot.move(to: CGPoint(x: -botW * 1.25, y: h * 0.56))
            boot.addQuadCurve(to: CGPoint(x: botW * 1.25, y: h * 0.56), control: CGPoint(x: 0, y: h * 0.64))
            boot.addLine(to: CGPoint(x: botW * 1.25, y: h * 1.15))
            boot.addLine(to: CGPoint(x: -botW * 1.25, y: h * 1.15))
            boot.closeSubpath()
            layer.fill(boot, with: .linearGradient(Gradient(colors: [isBack ? whiteShade : whiteMain, whiteShade]), startPoint: CGPoint(x: -botW, y: h * 0.56), endPoint: CGPoint(x: botW, y: h * 1.05)))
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

        ctx.fill(innerPath, with: .linearGradient(Gradient(colors: [blueSoft, blueShade]), startPoint: CGPoint(x: -s * 0.12, y: 0), endPoint: CGPoint(x: s * 0.32, y: s * 0.80)))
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

        var wrapPath = Path()
        wrapPath.move(to: CGPoint(x: -s * 0.44, y: -s * 0.18))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.42, y: -s * 0.14), control: CGPoint(x: 0, y: -s * 0.06))
        wrapPath.addQuadCurve(to: CGPoint(x: s * 0.40, y: s * 0.18), control: CGPoint(x: s * 0.50, y: s * 0.02))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: s * 0.14), control: CGPoint(x: 0, y: s * 0.28))
        wrapPath.addQuadCurve(to: CGPoint(x: -s * 0.44, y: -s * 0.18), control: CGPoint(x: -s * 0.52, y: -s * 0.02))
        wrapPath.closeSubpath()
        ctx.fill(wrapPath, with: .linearGradient(Gradient(colors: [scarf.light, scarf.main, scarf.dark]), startPoint: CGPoint(x: -s * 0.44, y: -s * 0.18), endPoint: CGPoint(x: s * 0.44, y: s * 0.24)))
        ctx.stroke(wrapPath, with: .color(greyStroke), lineWidth: strokeW * 0.88)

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
        let bowl = Path(roundedRect: CGRect(x: x - 18, y: y - 13, width: 36, height: 15), cornerRadius: 7)
        ctx.fill(bowl, with: .color(.white))
        ctx.stroke(bowl, with: .color(blueShade), lineWidth: 1.5)
        ctx.fill(Path(ellipseIn: CGRect(x: x - 15, y: y - 15, width: 30, height: 8)), with: .color(Color(red: 0.49, green: 0.83, blue: 0.99)))
        // Expanding water ripple synced with lapping!
        let ripple = CGFloat(timeSec.truncatingRemainder(dividingBy: 0.76) / 0.76)
        let rw = 6 + ripple * 20
        let rh = 2 + ripple * 4.5
        ctx.stroke(
            Path(ellipseIn: CGRect(x: x - rw * 0.5, y: y - 11 - rh * 0.5, width: rw, height: rh)),
            with: .color(.white.opacity(Double(1.0 - ripple) * 0.75)),
            lineWidth: 1.1
        )
    }

    private func drawGroomBrush(in ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, angle: Double) {
        var bCtx = ctx
        bCtx.translateBy(x: x, y: y)
        bCtx.rotate(by: .radians(angle))
        let handle = Path(roundedRect: CGRect(x: -20, y: -6, width: 38, height: 11), cornerRadius: 5.5)
        bCtx.fill(handle, with: .color(Color(red: 0.83, green: 0.64, blue: 0.45)))
        bCtx.stroke(handle, with: .color(brown), lineWidth: 1.4)
        let bristles = Path(roundedRect: CGRect(x: -16, y: 4, width: 24, height: 6.5), cornerRadius: 2.5)
        bCtx.fill(bristles, with: .color(whiteMain))
        bCtx.stroke(bristles, with: .color(greyStroke.opacity(0.6)), lineWidth: 0.9)
    }
}
