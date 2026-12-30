import AppKit
import SwiftUI
import XiaoyaCore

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
    @Published var mode: DabingPetMode = .rest { didSet { trick = nil } }
    private(set) var trick: DabingTrick?
    @Published var speechText: String? = nil
    @Published var isHovered: Bool = false
    @Published var showMenuPopover: Bool = false
    @Published var menuTab: DabingMenuTab = .care
    @Published var playCombo: Int = 0
    @Published var focusActive: Bool = false
    @Published var voiceVisualState: DabingVoiceVisualState = .none
    @Published var voiceLevel: Double = 0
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
    private static let christmasPetLines = [
        "叮叮当！圣诞周摸摸头，沾一点冬日好运气～",
        "圣诞节快到啦，认真学习的孩子圣诞袜会鼓鼓的！",
        "今天小森林的树梢亮晶晶的，一起去攒颗小星星吧！",
        "戴上暖暖小红帽陪你学习，尾巴摇成小风扇啦！",
    ]
    private static let christmasPeakPetLines = [
        "叮叮当，圣诞快乐呀！大饼一直陪着你长大～",
        "圣诞节最开心的事，就是和你一起在小森林看雪！",
        "祝你圣诞快乐！快去礼物商城看看心愿礼物吧～",
    ]
    private static let rubLines = [
        "呼噜呼噜～挠头顶太舒服啦…",
        "眯起眼睛享受中，别停呀～",
        "软乎乎的毛线被你揉蓬松啦！",
    ]
    private static let christmasRubLines = [
        "呼噜呼噜～头顶的小绒球被你揉得一晃一晃的～",
        "暖暖的毛线帽配上你的摸摸头，冬天一点也不冷啦！",
    ]
    private static let wakeLines = [
        "唔…睡得好香呀，伸个懒腰！",
        "早呀！大饼醒过来陪你啦～",
        "揉揉眼睛，今天也要开心学习哦！",
    ]
    private static let christmasWakeLines = [
        "叮叮当！大饼戴着小红帽醒过来陪你过圣诞周啦～",
        "外面的小森林在下轻雪呢，今天也一起元气满满吧！",
    ]

    private static let newYearPetLines = [
        "新年到啦！摸摸大饼沾满跨年好运气～",
        "元旦快乐呀！新的一年大饼继续陪你一路发光！",
        "小森林里可以放跨年烟花啦，快去梅亭星畔看看吧！",
        "新岁新气象，认真学习的小米一定越来越棒！",
    ]
    private static let springPetLines = [
        "过年好呀！大饼给你拜年啦，祝你聪明快乐、万事顺意！",
        "咚咚锵！小森林挂满红灯笼啦，快去敲敲福鼓放烟花吧～",
        "新年摸摸大饼头，新学期顺顺利利不用愁！",
        "大吉大利！小森林里的新春金桔树也在等你一起长大呢～",
    ]
    private static let newYearRubLines = [
        "呼噜呼噜～跨年摸摸头，新的一年精力满满啦～",
        "软乎乎的大饼收到你的新年祝福啦，贴贴！",
    ]
    private static let springRubLines = [
        "呼噜呼噜～被你揉得喜气洋洋的，尾巴都摇出年味儿啦！",
        "福气满满！大饼头顶的小饰品被你摸得一晃一晃的～",
    ]
    private static let newYearWakeLines = [
        "早呀！新年的第一缕阳光照进小森林啦，大饼元气满满！",
        "元旦快乐～伸个大懒腰，一起开启元气满满的新一年！",
    ]
    private static let springWakeLines = [
        "过年好呀！大饼睡醒来给你拜早年啦，伸个大懒腰～",
        "咚咚锵！外面挂着红灯笼真喜庆，大饼精神抖擞陪你学习！",
    ]

    private func pickPetLine() -> String {
        let theme = XiaoyaSeasonalTheme.shared
        switch theme.activeFestival {
        case .christmas:
            if theme.isChristmasPeak {
                let pool = Self.christmasPeakPetLines + Self.christmasPetLines
                return pool.randomElement() ?? "圣诞快乐呀！"
            }
            let pool = Self.christmasPetLines + Self.petLines.prefix(1)
            return pool.randomElement() ?? "叮叮当！圣诞快乐呀～"
        case .newYear:
            let pool = Self.newYearPetLines + Self.petLines.prefix(1)
            return pool.randomElement() ?? "元旦快乐呀！"
        case .springFestival:
            let pool = Self.springPetLines + Self.petLines.prefix(1)
            return pool.randomElement() ?? "过年好呀！大饼给你拜年啦～"
        case .none:
            return Self.petLines.randomElement() ?? "摸头最舒服啦～"
        }
    }

    private func pickRubLine() -> String {
        switch XiaoyaSeasonalTheme.shared.activeFestival {
        case .christmas:
            let pool = Self.christmasRubLines + Self.rubLines.prefix(1)
            return pool.randomElement() ?? "呼噜呼噜～太舒服啦"
        case .newYear:
            let pool = Self.newYearRubLines + Self.rubLines.prefix(1)
            return pool.randomElement() ?? "呼噜呼噜～新年贴贴"
        case .springFestival:
            let pool = Self.springRubLines + Self.rubLines.prefix(1)
            return pool.randomElement() ?? "呼噜呼噜～喜气洋洋"
        case .none:
            return Self.rubLines.randomElement() ?? "呼噜呼噜～太舒服啦"
        }
    }

    private func pickWakeLine() -> String {
        switch XiaoyaSeasonalTheme.shared.activeFestival {
        case .christmas:
            return Self.christmasWakeLines.randomElement() ?? "叮叮当！大饼醒过来陪你啦～"
        case .newYear:
            return Self.newYearWakeLines.randomElement() ?? "元旦快乐～大饼醒过来陪你啦！"
        case .springFestival:
            return Self.springWakeLines.randomElement() ?? "过年好呀！大饼精神抖擞醒过来啦～"
        case .none:
            return Self.wakeLines.randomElement() ?? "唔…伸个大懒腰，大饼醒过来啦！"
        }
    }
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

    var currentStageSize: CGSize {
        lastStageSize
    }

    func setVoiceVisual(state: DabingVoiceVisualState, level: Double) {
        let clamped = min(1.0, max(0.0, level))
        if voiceVisualState != state {
            voiceVisualState = state
        }
        voiceLevel = clamped
    }

    func spawnVoiceParticles(_ kind: DabingParticle.Kind, count: Int) {
        spawnParticles(kind, count: count)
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

    func applyLittleForestInteraction(bondDelta: Int = 0, moodDelta: Double = 0, energyDelta: Double = 0, scarfId: String? = nil, outfitId: String? = nil) {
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
        if let outfitId {
            profile.outfitId = outfitId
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

    func say(_ text: String, duration: Double = 3.2, interactive: Bool = false, forceDisplay: Bool = false) {
        if !forceDisplay {
            switch profile.settings.speechMode {
            case .silent:
                return
            case .interactive:
                guard interactive else { return }
            case .frequent:
                break
            }
        }
        speechDismissTask?.cancel()
        speechText = text
        speechDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled else { return }
            self.speechText = nil
        }
    }

    /// Shows a speech bubble pinned across TTS synthesis + audio playback (with a 30s safety ceiling).
    func sayPinned(_ text: String, maxDuration: Double = 30.0) {
        speechDismissTask?.cancel()
        speechText = text
        speechDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(maxDuration))
            guard let self, !Task.isCancelled else { return }
            self.speechText = nil
        }
    }

    /// Schedules a gentle fade-out once speech playback finishes.
    func scheduleBubbleDismiss(after seconds: Double = 1.4, matchingText expected: String? = nil) {
        if let expected, speechText != expected { return }
        speechDismissTask?.cancel()
        speechDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            if let expected, self.speechText != expected { return }
            self.speechText = nil
        }
    }

    func dismissBubble() {
        speechDismissTask?.cancel()
        speechDismissTask = nil
        speechText = nil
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

    func celebrateFocusFinishAndAskRest(record: FocusSessionRecord) {
        focusActive = false
        performHaptic(.levelChange)
        let effectiveMins = max(1, Int(round(record.totals.focusMs / 60_000.0)))
        let hasFullReward = record.totals.focusMs >= 30_000
        let line = hasFullReward
            ? "完成 \(effectiveMins) 分钟专注，收获 +\(record.energyCells) 能量！要不要休息几分钟再回来呀？"
            : "这一轮专注完成啦！要不要休息几分钟再回来继续学习呀？"
        let xpGain = hasFullReward ? 10 : 4
        let moodGain: Double = hasFullReward ? 15 : 8

        if focusPerchPhase == .perched || focusPerchPhase == .movingToPerch {
            focusPerchPhase = .celebratingOnPerch
            focusPerchFlipX = nil
        }
        triggerHappy(line, xpGain: xpGain, moodGain: moodGain, duration: 5.8)
    }

    func reactToRestStarted(minutes: Int) {
        focusActive = false
        guard profile.visible else { return }
        mode = .stretch
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(2.4)
        say("去喝口水、看看远处吧～\(minutes) 分钟后大饼准时叫你回来！", duration: 3.6, interactive: true)
    }

    func reactToRestAlarmRing() {
        focusActive = false
        performHaptic(.levelChange)
        guard profile.visible else { return }
        mode = .happy
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(3.2)
        spawnParticles(.star, count: 5, x: Double(Self.baseCanvasWidth) * 0.5, y: 70)
        say("休息时间到啦！喝口水，回来继续学习吧～", duration: 5.0, interactive: true, forceDisplay: true)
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

    /// Grants the daily homework all-clear bonus to Dabing (bond XP, mood/energy refill, and happy celebration).
    /// Returns the actual XP granted and the new level if Dabing leveled up.
    @discardableResult
    func grantHomeworkAllClearMegaReward(xpGain: Int = 20) -> (xpGranted: Int, leveledUpTo: Int?) {
        let prevLevel = bondInfo.level
        let clampedXp = max(0, xpGain)
        if clampedXp > 0 {
            profile.bondXp += clampedXp
        }
        profile.mood = 100
        profile.energy = 100
        profile.hydration = max(profile.hydration, 90)
        profile.fluff = max(profile.fluff, 90)
        mode = .happy
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(5.5)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        performHaptic(.levelChange)
        spawnParticles(.star, count: 10)
        spawnParticles(.heart, count: 8)
        persistProfile()
        let nextLevel = bondInfo.level
        return (clampedXp, nextLevel > prevLevel ? nextLevel : nil)
    }

    /// Launches a celebratory snack treat on the desktop after the fullscreen celebration closes.
    func triggerCelebrationTreatIfVisible() {
        guard profile.visible, !focusActive else { return }
        let pick = Self.snacks.randomElement() ?? Self.snacks[0]
        mode = .snack
        actionElapsed = 0
        crumbAccum = 0
        modeUntil = Date().addingTimeInterval(4.2)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        snackFlight = DabingSnackFlight(emoji: pick.emoji, line: "通关特供小零食到啦！\(pick.line)", progress: 0)
        performHaptic(.alignment)
        persistProfile()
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
                say(nonEmptyMsg ?? "学了一阵啦，和大饼一起喝口温水歇歇吧！", duration: 4.2, interactive: true)
            } else {
                nextReminderIsWater = true
                mode = .stretch
                actionElapsed = 0
                modeUntil = Date().addingTimeInterval(2.2)
                spawnParticles(.star, count: 5)
                say(nonEmptyMsg ?? "眼睛休息 20 秒看看远处，顺便伸个大懒腰吧！", duration: 4.2, interactive: true)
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
                            if XiaoyaSeasonalTheme.shared.isChristmasSeason {
                                spawnParticles(.snow, count: 3, x: Double(Self.baseCanvasWidth) * 0.5, y: 46)
                            }
                            say(pickRubLine(), duration: 2.4, interactive: true)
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
            switch XiaoyaSeasonalTheme.shared.activeFestival {
            case .christmas:
                spawnParticles(.snow, count: 3)
            case .newYear, .springFestival:
                spawnParticles(.star, count: 4)
            case .none:
                break
            }
            say(pickWakeLine(), interactive: true)
        } else if mode == .play {
            throwYarnBall(stageSize: stageSize)
        } else {
            if XiaoyaSeasonalTheme.shared.isChristmasSeason {
                spawnParticles(.snow, count: 3)
            }
            triggerHappy(pickPetLine(), xpGain: 2, moodGain: 6)
        }
    }

    func isActive(_ action: DabingAction, yard: LittleForestYardSim?) -> Bool {
        switch action {
        case .checkIn: isCheckedInToday
        case .walk: yard?.isWalking ?? (mode == .patrol)
        case .nap: yard?.isNapping ?? (mode == .sleep)
        case .sit: yard?.isSitting ?? false
        case .hide: profile.visible
        default: false
        }
    }

    // The two scenes share care and rewards, but only the visible scene animates the dog.
    func performMenuAction(_ action: DabingAction, yard: LittleForestYardSim? = nil) {
        guard !isTransitioningForest else { return }
        switch action {
        case .diary:
            XiaoyaOSKernel.shared.homeworkPraise.openArchive()
            return
        case .hide:
            if yard == nil {
                toggleVisible()
            } else {
                profile.visible.toggle()
                persistProfile()
            }
            return
        case .checkIn:
            performDailyCheckIn(inYard: yard != nil)
        case .walk, .ball:
            if let yard {
                if focusActive && (action == .ball || !yard.isWalking) {
                    XiaoyaOSKernel.shared.growth.showToast("专注结束后，再和大饼一起玩吧。")
                    return
                }
                if action == .ball || !yard.isWalking { rewardPlay(ball: action == .ball) }
            } else if action == .walk {
                togglePatrol(stageSize: lastStageSize)
            } else {
                throwYarnBall(stageSize: lastStageSize)
            }
        case .snack: feedSnack(inYard: yard != nil)
        case .drink: drinkWater(inYard: yard != nil)
        case .groom: groomCoat(inYard: yard != nil)
        case .nap: if yard == nil { toggleSleep() }
        case .wave: if yard == nil { performTrick(.wave) }
        case .spin: if yard == nil { performTrick(.spin) }
        case .stretch: if yard == nil { performTrick(.stretch) }
        case .eat, .rest, .home, .jump, .sit: break
        }
        yard?.performDabingAction(action)
    }

    private func performTrick(_ move: DabingTrick) {
        patrolTargetX = nil
        patrolTargetY = nil
        visitingTreeOnArrival = nil
        yarnBall = nil
        snackFlight = nil
        mode = .stretch
        trick = move
        actionElapsed = 0
        modeUntil = Date().addingTimeInterval(move.duration)
        performHaptic()
    }

    private func rewardPlay(ball: Bool) {
        profile.mood = min(100, profile.mood + (ball ? 6 : 5))
        profile.energy = max(20, profile.energy - 3)
        profile.bondXp += 2
        persistProfile()
    }

    func performDailyCheckIn(inYard: Bool = false) {
        let today = Self.todayDateKey()
        if profile.lastCheckInDate == today {
            if inYard {
                applyLittleForestInteraction(bondDelta: 1, moodDelta: 4)
                return
            }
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
        if inYard {
            performHaptic(.levelChange)
            persistProfile()
            return
        }
        mode = .happy
        modeUntil = Date().addingTimeInterval(4.2)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        performHaptic(.levelChange)
        spawnParticles(.star, count: 8)
        spawnParticles(.heart, count: 6)
        let lvNote = bondInfo.level > prevLevel ? " 升级为 Lv.\(bondInfo.level)「\(bondInfo.title)」！" : ""
        say("今日打卡成功！连续 \(profile.streakDays) 天，亲密 +\(reward)！\(lvNote)", duration: 4.2, interactive: true)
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
        say("哒哒哒～大饼去桌面巡逻散个步！", interactive: true)
        rewardPlay(ball: false)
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
        performHaptic(.alignment)
        spawnParticles(.star, count: 4, x: Double(Self.baseCanvasWidth) * (throwLeft ? 0.28 : 0.72), y: 74)
        say(playCombo == 1 ? "嗖——毛线球扔出去啦！大饼冲去追！！" : "再扔一次！大饼冲呀！！（第 \(playCombo) 回合）", duration: 2.6, interactive: true)
        rewardPlay(ball: true)
    }

    func feedSnack(inYard: Bool = false) {
        profile.mood = min(100, profile.mood + 7)
        profile.energy = min(100, profile.energy + 14)
        profile.bondXp += 3
        if inYard { persistProfile(); return }
        let pick = Self.snacks.randomElement() ?? Self.snacks[0]
        mode = .snack
        actionElapsed = 0
        crumbAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        snackFlight = DabingSnackFlight(emoji: pick.emoji, line: pick.line, progress: 0)
        performHaptic(.alignment)
        persistProfile()
    }

    func drinkWater(inYard: Bool = false) {
        profile.hydration = min(100, profile.hydration + 26)
        profile.energy = min(100, profile.energy + 8)
        profile.mood = min(100, profile.mood + 5)
        profile.bondXp += 3
        if inYard { persistProfile(); return }
        mode = .drink
        actionElapsed = 0
        dropAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
        spawnParticles(.drop, count: 4, x: 54, y: 122)
        say("咕嘟咕嘟～喝完甩甩嘴边小水珠！", duration: 3.6, interactive: true)
        persistProfile()
    }

    func groomCoat(inYard: Bool = false) {
        profile.fluff = min(100, profile.fluff + 28)
        profile.mood = min(100, profile.mood + 10)
        profile.bondXp += 3
        if inYard { persistProfile(); return }
        mode = .groom
        actionElapsed = 0
        groomSparkleAccum = 0
        modeUntil = Date().addingTimeInterval(4.4)
        yarnBall = nil
        patrolTargetX = nil
        patrolTargetY = nil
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
            switch XiaoyaSeasonalTheme.shared.activeFestival {
            case .christmas:
                spawnParticles(.snow, count: 3)
            case .newYear, .springFestival:
                spawnParticles(.star, count: 4)
            case .none:
                break
            }
            say(pickWakeLine(), interactive: true)
        } else {
            mode = .sleep
            actionElapsed = 0
            modeUntil = nil
            say(Self.sleepLines.randomElement() ?? "踩踩窝，先打个小盹哦…", interactive: true)
        }
    }

    func syncForestWardrobe(from snapshot: LittleForestSnapshot) {
        guard profile.scarfId != snapshot.equippedScarf || profile.outfitId != snapshot.equippedOutfit else { return }
        applyLittleForestInteraction(scarfId: snapshot.equippedScarf, outfitId: snapshot.equippedOutfit)
    }

    /// Both the dashboard and the pet menu claim through the ledger before showing a reward.
    @discardableResult
    func claimForestQuest(_ questId: String, in growth: LittleForestStore) -> Bool {
        guard !growth.cardPurchaseInFlight, let reward = growth.claimQuestReward(questId: questId) else { return false }
        if let id = reward.outfitId, !id.isEmpty, id != "none",
           growth.snapshot.outfitCatalog.contains(where: { $0.id == id }),
           growth.equipUnlockedOutfit(id) {
            // This is a reward, so don't also award the usual outfit-change bonus.
            applyLittleForestInteraction(bondDelta: 3, moodDelta: 10, outfitId: id)
        }
        Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
        return true
    }

    @discardableResult
    func selectScarf(_ style: DabingScarfStyle) -> Bool {
        let growth = XiaoyaOSKernel.shared.growth
        guard growth.snapshot.unlockedScarves.contains(style.id) else {
            say("先去礼物商城解锁「\(style.name)」围巾吧。", interactive: true)
            return false
        }
        let changing = growth.snapshot.equippedScarf != style.id
        guard growth.equipUnlockedScarf(style.id) else { return false }
        profile.scarfId = style.id
        if changing {
            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
            triggerHappy("换上「\(style.name)」围巾啦，好看吗？", xpGain: 1, moodGain: 6)
        } else {
            persistProfile()
        }
        return true
    }

    @discardableResult
    func selectOutfit(_ outfitId: String) -> Bool {
        let trimmed = outfitId.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? "none" : trimmed
        let growth = XiaoyaOSKernel.shared.growth
        let changing = growth.snapshot.equippedOutfit != target
        guard growth.equipUnlockedOutfit(target) else { return false }
        profile.outfitId = target
        if changing {
            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
        }
        if target == "none" {
            profile.settings.suppressHolidayCap = true
            persistProfile()
            say("摘下帽子和套装，轻轻松松啦～", duration: 2.2, interactive: true)
        } else if changing {
            let name = growth.snapshot.outfitCatalog.first(where: { $0.id == target })?.name ?? "新套装"
            triggerHappy("换上「\(name)」啦，精神吗？", xpGain: 1, moodGain: 6)
        } else {
            persistProfile()
        }
        return true
    }

    @discardableResult
    func selectAccessory(_ acc: DabingAccessory) -> Bool {
        let growth = XiaoyaOSKernel.shared.growth
        // Save the conflicting outfit removal before changing any local appearance settings.
        let wearingOutfit = growth.snapshot.equippedOutfit != "none" || profile.outfitId != "none"
        if acc != .none && acc != .glasses && wearingOutfit {
            guard growth.unequipOutfit() else { return false }
            profile.outfitId = "none"
            Task { await XiaoyaOSKernel.shared.flushPendingGrowthEvents() }
        }
        updateSettings {
            $0.accessory = acc
            if acc != .glasses && !(acc == .none && wearingOutfit) { $0.suppressHolidayCap = true }
        }
        if acc == .none {
            say("摘下配饰，轻轻松松～", duration: 2.2, interactive: true)
        } else {
            say("戴上「\(acc.label)」啦，精神吗？", duration: 2.2, interactive: true)
        }
        return true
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
            say("升级啦！亲密达到 Lv.\(bondInfo.level)「\(bondInfo.title)」！", duration: duration + 0.8, interactive: true)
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
            say("已经学习好一会儿啦，和大饼一起喝口温水吧！", duration: 4.5, interactive: true)
        } else {
            nextReminderIsWater = true
            mode = .stretch
            actionElapsed = 0
            modeUntil = Date().addingTimeInterval(2.2)
            spawnParticles(.star, count: 5)
            say("眼睛休息 20 秒看看远处，顺便和大饼伸个大懒腰吧！", duration: 4.5, interactive: true)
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
