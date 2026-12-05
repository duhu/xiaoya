import AppKit
import Combine
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Offline Dabing Voice Player (15 Clips Reused from Xiaomi Growth)

enum DabingVoiceCue: String, Sendable {
    case focusStart
    case distracted
    case interrupted
    case focusComplete
    case encourage
}

@MainActor
final class XiaoyaVoicePlayer {
    static let shared = XiaoyaVoicePlayer()

    var enabled: Bool = true
    private var activeSound: NSSound?
    private var textToClip: [String: String] = [:]

    private init() {
        loadIndex()
    }

    private func loadIndex() {
        guard let url = resolveResourceURL(name: "pet_voice_index", ext: "json"),
              let data = try? Data(contentsOf: url),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else {
            return
        }
        textToClip = map
    }

    func play(cue: DabingVoiceCue) {
        guard enabled else { return }
        let clipName: String
        switch cue {
        case .focusStart:
            clipName = ["pet_voice_01", "pet_voice_03", "pet_voice_08"].randomElement() ?? "pet_voice_03"
        case .distracted:
            clipName = ["pet_voice_06", "pet_voice_12"].randomElement() ?? "pet_voice_12"
        case .interrupted:
            clipName = "pet_voice_13"
        case .focusComplete:
            clipName = ["pet_voice_09", "pet_voice_10", "pet_voice_14"].randomElement() ?? "pet_voice_14"
        case .encourage:
            clipName = ["pet_voice_00", "pet_voice_02", "pet_voice_04", "pet_voice_05", "pet_voice_07", "pet_voice_11"].randomElement() ?? "pet_voice_00"
        }
        playClip(named: clipName)
    }

    func playIfIndexed(text: String) {
        guard enabled, let clipName = textToClip[text] else { return }
        playClip(named: clipName)
    }

    private func playClip(named clipName: String) {
        guard let url = resolveResourceURL(name: clipName, ext: "wav"),
              let sound = NSSound(contentsOf: url, byReference: true) else {
            return
        }
        activeSound?.stop()
        activeSound = sound
        sound.play()
    }

    private func resolveResourceURL(name: String, ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "PetVoices") {
            return url
        }
        return Bundle.main.url(forResource: name, withExtension: ext)
    }
}

// MARK: - Pending Offline Growth Event Queue (Ready for Platform Sync)

struct PendingGrowthEvent: Identifiable, Codable, Equatable, Sendable {
    let eventId: String
    let kind: String          // "focus_session" | "feed_star" | "pick_fruit" | "drop_fruit" | "feed_seed" | "feed_snack" | "dye_scarf" | "app_growth"
    let sourceAppId: String
    let createdAt: String
    let scope: PlatformGrowthScope?
    let payload: [String: String]

    var id: String { eventId }

    init(
        eventId: String = UUID().uuidString.lowercased(),
        kind: String,
        sourceAppId: String = "os.core",
        createdAt: String = ISO8601DateFormatter().string(from: Date()),
        scope: PlatformGrowthScope? = nil,
        payload: [String: String] = [:]
    ) {
        self.eventId = eventId
        self.kind = kind
        self.sourceAppId = sourceAppId
        self.createdAt = createdAt
        self.scope = scope
        self.payload = payload
    }
}

// MARK: - OS-Level Focus Session Service (Shared by Focus Widget & Phone Remote Control)

enum FocusSessionScreen: Equatable, Sendable {
    case setup
    case active
    case review
}

struct FocusSessionSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    let startMs: Double
    let endMs: Double
    let state: FocusClockState

    init(id: UUID = UUID(), startMs: Double, endMs: Double, state: FocusClockState) {
        self.id = id
        self.startMs = startMs
        self.endMs = endMs
        self.state = state
    }

    var durationMs: Double { max(0, endMs - startMs) }
}

struct FocusSessionTotals: Equatable, Sendable {
    let focusMs: Double
    let distractedMs: Double
    let interruptedMs: Double
    let totalMs: Double
    let longestFocusMs: Double
    let distractionCount: Int

    var focusPercent: Int {
        guard totalMs > 1 else { return 100 }
        return Int(round(min(1.0, max(0.0, focusMs / totalMs)) * 100.0))
    }
}

struct FocusSessionRecord: Equatable, Sendable {
    let goal: String
    let targetMinutes: Int
    let segments: [FocusSessionSegment]
    let totals: FocusSessionTotals
    let energyCells: Int
    let earnedStars: Int
}

struct FocusRemoteCommand: Equatable, Sendable {
    let commandId: String
    let action: String      // "start_focus" | "focus" | "distracted" | "interrupted" | "wait" | "finish" | "abort" | "encourage"
    let goal: String?
    let minutes: Int?
    let message: String?
}

@MainActor
final class FocusSessionService: ObservableObject {
    static let misTapMergeMs: Double = 3_000.0
    static let maxEnergyBuckets = 60
    static let bucketMs: Double = 60_000.0
    static let minBucketMs: Double = 25_000.0

    @Published var screen: FocusSessionScreen = .setup
    @Published var focusMinutes: Int = 25
    @Published var focusTag: String = "专注学习"
    @Published var soundEnabled: Bool = true
    @Published var currentState: FocusClockState = .focus
    @Published var closedSegments: [FocusSessionSegment] = []
    @Published var lastRecord: FocusSessionRecord? = nil
    @Published var todayRounds: Int = 0
    @Published var todayEnergy: Int = 0

    private var sessionStartUptime: TimeInterval = 0
    private var segmentStartMs: Double = 0
    private var overtimeNotified: Bool = false
    private var overtimeMonitorTask: Task<Void, Never>?

    var onSessionCompleted: ((FocusSessionRecord) -> Void)?
    var onStateChanged: ((FocusClockState, String, Bool) -> Void)?

    private static let dateKey = "xiaoya.focusService.todayDate"
    private static let roundsKey = "xiaoya.focusService.todayRounds"
    private static let energyKey = "xiaoya.focusService.todayEnergy"

    init() {
        loadTodayStats()
    }

    var targetMs: Double {
        Double(max(1, focusMinutes)) * 60_000.0
    }

    func currentElapsedMs() -> Double {
        guard screen == .active else { return 0 }
        return max(0, (ProcessInfo.processInfo.systemUptime - sessionStartUptime) * 1000.0)
    }

    func buildLiveSegments(elapsedMs: Double) -> [FocusSessionSegment] {
        var result = closedSegments
        if elapsedMs > segmentStartMs {
            result.append(FocusSessionSegment(startMs: segmentStartMs, endMs: elapsedMs, state: currentState))
        }
        return result
    }

    func start(goal: String? = nil, minutes: Int? = nil) {
        if let goal {
            let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                focusTag = String(trimmed.prefix(16))
            }
        }
        if let minutes, (1...120).contains(minutes) {
            focusMinutes = minutes
        }
        sessionStartUptime = ProcessInfo.processInfo.systemUptime
        currentState = .focus
        segmentStartMs = 0
        closedSegments = []
        overtimeNotified = false
        screen = .active
        startOvertimeMonitor()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        XiaoyaVoicePlayer.shared.play(cue: .focusStart)
        onStateChanged?(.focus, focusTag, true)
    }

    func switchState(to nextState: FocusClockState) {
        guard screen == .active, nextState != currentState else { return }
        let endMs = currentElapsedMs()

        if (endMs - segmentStartMs) < Self.misTapMergeMs && !closedSegments.isEmpty {
            if let prev = closedSegments.last, prev.state == nextState {
                closedSegments.removeLast()
                segmentStartMs = prev.startMs
            }
        } else if endMs > segmentStartMs {
            closedSegments.append(FocusSessionSegment(startMs: segmentStartMs, endMs: endMs, state: currentState))
            segmentStartMs = endMs
        }

        currentState = nextState
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        if nextState == .distracted {
            XiaoyaVoicePlayer.shared.play(cue: .distracted)
        } else if nextState == .interrupted {
            XiaoyaVoicePlayer.shared.play(cue: .interrupted)
        }
        onStateChanged?(nextState, focusTag, true)
    }

    func toggleFocusDistractedQuickly() {
        switchState(to: currentState == .focus ? .distracted : .focus)
    }

    @discardableResult
    func finishAndReview() -> FocusSessionRecord {
        overtimeMonitorTask?.cancel()
        let endMs = currentElapsedMs()
        let finalSegments = buildLiveSegments(elapsedMs: endMs)
        let totals = Self.summarize(segments: finalSegments)
        let energyCells = Self.computeEnergyCells(segments: finalSegments, totalMs: totals.totalMs)
        let focusMinutesEarned = max(1, Int(round(totals.focusMs / 60_000.0)))
        let earnedStars = totals.focusMs >= 30_000 ? (focusMinutesEarned >= 10 ? 2 : 1) : 0

        let record = FocusSessionRecord(
            goal: focusTag,
            targetMinutes: focusMinutes,
            segments: finalSegments,
            totals: totals,
            energyCells: energyCells,
            earnedStars: earnedStars
        )
        lastRecord = record
        screen = .review

        if totals.totalMs >= 10_000 {
            recordTodayStats(energyCells: energyCells)
        }
        playGentleChime()
        XiaoyaVoicePlayer.shared.play(cue: .focusComplete)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)

        onStateChanged?(.focus, focusTag, false)
        if totals.focusMs >= 30_000 {
            onSessionCompleted?(record)
        }
        return record
    }

    func abort() {
        overtimeMonitorTask?.cancel()
        screen = .setup
        closedSegments = []
        segmentStartMs = 0
        currentState = .focus
        overtimeNotified = false
        onStateChanged?(.focus, focusTag, false)
    }

    func applyRemoteCommand(_ cmd: FocusRemoteCommand) {
        switch cmd.action.lowercased() {
        case "start", "start_focus":
            start(goal: cmd.goal, minutes: cmd.minutes)
        case "focus", "resume":
            if screen == .active {
                switchState(to: .focus)
            } else {
                start(goal: cmd.goal, minutes: cmd.minutes)
            }
        case "distracted":
            if screen == .active { switchState(to: .distracted) }
        case "interrupted", "wait", "pause":
            if screen == .active { switchState(to: .interrupted) }
        case "finish", "stop", "complete":
            if screen == .active { _ = finishAndReview() }
        case "abort", "cancel":
            if screen == .active { abort() }
        case "encourage":
            XiaoyaVoicePlayer.shared.play(cue: .encourage)
            DabingPetEventBus.shared.emit(PetCompanionEvent(
                sourceAppId: "remote.parent",
                event: .encourage,
                message: cmd.message ?? "爸爸妈妈在给你加油哦，继续保持专注！",
                rewardXp: 1,
                priority: .high
            ))
        default:
            break
        }
    }

    private func startOvertimeMonitor() {
        overtimeMonitorTask?.cancel()
        overtimeMonitorTask = Task { @MainActor [weak self] in
            while let self, self.screen == .active, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard self.screen == .active, !Task.isCancelled else { break }
                if !self.overtimeNotified && self.currentElapsedMs() >= self.targetMs {
                    self.overtimeNotified = true
                    self.playGentleChime()
                }
            }
        }
    }

    private func playGentleChime() {
        guard soundEnabled else { return }
        if let sound = NSSound(named: NSSound.Name("Glass")) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }

    private func loadTodayStats() {
        let today = Self.todayKey()
        guard UserDefaults.standard.string(forKey: Self.dateKey) == today else {
            todayRounds = 0
            todayEnergy = 0
            return
        }
        todayRounds = UserDefaults.standard.integer(forKey: Self.roundsKey)
        todayEnergy = UserDefaults.standard.integer(forKey: Self.energyKey)
    }

    private func recordTodayStats(energyCells: Int) {
        let today = Self.todayKey()
        if UserDefaults.standard.string(forKey: Self.dateKey) != today {
            todayRounds = 0
            todayEnergy = 0
        }
        todayRounds += 1
        todayEnergy += max(0, energyCells)
        UserDefaults.standard.set(today, forKey: Self.dateKey)
        UserDefaults.standard.set(todayRounds, forKey: Self.roundsKey)
        UserDefaults.standard.set(todayEnergy, forKey: Self.energyKey)
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func toCoreKind(_ state: FocusClockState) -> FocusSegmentKind {
        switch state {
        case .focus: return .focus
        case .distracted: return .distracted
        case .interrupted: return .interrupted
        }
    }

    static func summarize(segments: [FocusSessionSegment]) -> FocusSessionTotals {
        let samples = segments.map { FocusSegmentSample(startMs: $0.startMs, endMs: $0.endMs, kind: toCoreKind($0.state)) }
        let m = FocusSessionCalculator.summarize(segments: samples)
        return FocusSessionTotals(
            focusMs: m.focusMs,
            distractedMs: m.distractedMs,
            interruptedMs: m.interruptedMs,
            totalMs: m.totalMs,
            longestFocusMs: m.longestFocusMs,
            distractionCount: m.distractionCount
        )
    }

    static func computeEnergyCells(segments: [FocusSessionSegment], totalMs: Double) -> Int {
        let samples = segments.map { FocusSegmentSample(startMs: $0.startMs, endMs: $0.endMs, kind: toCoreKind($0.state)) }
        return FocusSessionCalculator.computeEnergyCells(segments: samples, totalMs: totalMs)
    }
}

// MARK: - Unified OS Kernel (Single Source of Truth for Focus + Growth + Dabing)

typealias GrowthLedgerService = LittleForestStore
typealias DabingCompanionService = NativeDabingPetController

@MainActor
final class XiaoyaOSKernel: ObservableObject {
    static let shared = XiaoyaOSKernel()

    let focus: FocusSessionService
    let growth: GrowthLedgerService
    let dabing: DabingCompanionService
    let voice: XiaoyaVoicePlayer

    private var platformSync: PlatformDesktopSync?
    private var flushInFlight = false
    private var focusStateReportTask: Task<Void, Never>?

    private init() {
        self.focus = FocusSessionService()
        self.growth = GrowthLedgerService()
        self.dabing = DabingCompanionService()
        self.voice = XiaoyaVoicePlayer.shared
        wireInternalLoops()
    }

    private func wireInternalLoops() {
        DabingPetEventBus.shared.attach(dabing)

        focus.onStateChanged = { [weak self] state, tag, active in
            guard let self else { return }
            Task { await self.reportFocusStateToPlatform() }
            if active {
                self.startFocusStateHeartbeat()
            } else {
                self.focusStateReportTask?.cancel()
                self.focusStateReportTask = nil
            }
            if !active {
                DabingPetEventBus.shared.emit(PetCompanionEvent(
                    sourceAppId: "os.focus",
                    event: .focusInterrupted,
                    message: nil,
                    priority: .high
                ))
                return
            }
            switch state {
            case .focus:
                DabingPetEventBus.shared.emit(PetCompanionEvent(
                    sourceAppId: "os.focus",
                    event: .focusStarted,
                    message: "嘘～大饼乖乖陪你专注「\(tag)」",
                    priority: .high
                ))
            case .distracted:
                self.dabing.say("发现走神啦～轻轻把注意力拉回「\(tag)」吧！", duration: 2.6, interactive: false)
            case .interrupted:
                self.dabing.say("先处理手头小事，大饼在这儿等你回来～", duration: 2.4, interactive: false)
            }
        }

        focus.onSessionCompleted = { [weak self] record in
            guard let self else { return }
            let effectiveMins = max(1, Int(round(record.totals.focusMs / 60_000.0)))
            let energy = max(1, record.energyCells)
            self.growth.recordFocusSession(minutes: effectiveMins, energyCells: energy, goal: record.goal)
            DabingPetEventBus.shared.emit(PetCompanionEvent(
                sourceAppId: "os.focus",
                event: .focusCompleted,
                message: "太棒啦！！完成 \(effectiveMins) 分钟「\(record.goal)」，收获 +\(energy) 能量与 \(record.earnedStars) 颗小星星！",
                rewardXp: 10,
                priority: .high
            ))
            Task {
                await self.flushPendingGrowthEvents()
                await self.reportFocusStateToPlatform()
            }
        }
    }

    /// Standard OS entry point for external `.xiaoyaapp` plugins and desktop widgets to report learning growth.
    func handleExternalGrowthEvent(
        sourceAppId: String,
        kind: String,
        minutes: Int = 0,
        energy: Int = 0,
        stars: Int = 0,
        note: String? = nil
    ) {
        growth.applyExternalGrowthEvent(
            sourceAppId: sourceAppId,
            kind: kind,
            minutes: minutes,
            energy: energy,
            stars: stars,
            note: note
        )
        let msg = note ?? "完成学习任务啦！小树能量悄悄长大了一点～"
        DabingPetEventBus.shared.emit(PetCompanionEvent(
            sourceAppId: sourceAppId,
            event: kind == "milestone" ? .milestoneAchieved : .taskCompleted,
            message: msg,
            rewardXp: min(6, max(2, stars * 2 + energy / 3)),
            priority: .normal
        ))
        Task { await flushPendingGrowthEvents() }
    }

    func attachPlatformSync(_ sync: PlatformDesktopSync) {
        self.platformSync = sync
        Task {
            await flushPendingGrowthEvents()
            await hydrateGrowthFromPlatform()
            await reportFocusStateToPlatform()
        }
    }

    func handleGrowthScopeChanged(_ scope: PlatformGrowthScope?) {
        growth.growthScope = scope
        if scope != nil {
            Task {
                await flushPendingGrowthEvents()
                await hydrateGrowthFromPlatform()
                await reportFocusStateToPlatform()
            }
        }
    }

    func handleRemoteCommand(_ payload: PlatformRemoteCommandPayload) {
        let cmd = FocusRemoteCommand(
            commandId: payload.commandId,
            action: payload.action,
            goal: payload.goal,
            minutes: payload.minutes,
            message: payload.message
        )
        focus.applyRemoteCommand(cmd)
    }

    func hydrateGrowthFromPlatform() async {
        guard let sync = platformSync, let scope = growth.growthScope else { return }
        if let remote = try? await sync.fetchGrowthSnapshot(scope: scope) {
            _ = growth.hydrateFromPlatform(remote, scope: scope)
        }
    }

    func reportFocusStateToPlatform() async {
        guard let sync = platformSync else { return }
        let isActive = focus.screen == .active
        let stateName: String
        if !isActive {
            stateName = "idle"
        } else {
            switch focus.currentState {
            case .focus: stateName = "focus"
            case .distracted: stateName = "distracted"
            case .interrupted: stateName = "interrupted"
            }
        }
        let payload = PlatformDeviceFocusStatePayload(
            active: isActive,
            state: stateName,
            goal: focus.focusTag,
            targetMinutes: focus.focusMinutes,
            elapsedSeconds: isActive ? Int(focus.currentElapsedMs() / 1000.0) : 0,
            activeAppId: nil
        )
        await sync.reportFocusState(payload)
    }

    private func startFocusStateHeartbeat() {
        focusStateReportTask?.cancel()
        focusStateReportTask = Task { @MainActor [weak self] in
            while let self, self.focus.screen == .active, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard self.focus.screen == .active, !Task.isCancelled else { break }
                await self.reportFocusStateToPlatform()
            }
        }
    }

    func growthSummaryJSON() -> JSONValue {
        let s = growth.snapshot
        let tree = growth.primaryTree
        return .object([
            "starBalance": .number(Double(s.starBalance)),
            "totalEnergy": .number(Double(s.totalEnergy)),
            "totalSessions": .number(Double(s.totalSessions)),
            "totalFocusMinutes": .number(Double(s.totalFocusMinutes)),
            "streakDays": .number(Double(s.streakDays)),
            "treeCount": .number(Double(s.trees.count)),
            "ripeFruitCount": .number(Double(growth.ripeFruitCount)),
            "primaryTree": .object([
                "speciesId": .string(tree.speciesId),
                "speciesName": .string(tree.species.name),
                "stage": .number(Double(tree.stage)),
                "stageName": .string(tree.stageName),
                "energy": .number(Double(tree.energy)),
                "remainingToNext": .number(Double(tree.remainingToNext)),
            ])
        ])
    }

    func focusStateJSON() -> JSONValue {
        let isActive = focus.screen == .active
        let stateName: String
        if !isActive {
            stateName = "idle"
        } else {
            switch focus.currentState {
            case .focus: stateName = "focus"
            case .distracted: stateName = "distracted"
            case .interrupted: stateName = "interrupted"
            }
        }
        return .object([
            "active": .bool(isActive),
            "state": .string(stateName),
            "goal": .string(focus.focusTag),
            "targetMinutes": .number(Double(focus.focusMinutes)),
            "elapsedSeconds": .number(Double(isActive ? Int(focus.currentElapsedMs() / 1000.0) : 0)),
            "todayRounds": .number(Double(focus.todayRounds)),
            "todayEnergy": .number(Double(focus.todayEnergy)),
        ])
    }

    func flushPendingGrowthEvents() async {
        guard !flushInFlight, let sync = platformSync, let scope = growth.growthScope else { return }
        let pending = growth.pendingEvents(for: scope)
        guard !pending.isEmpty else { return }
        flushInFlight = true
        defer { flushInFlight = false }
        let wireEvents = pending.map {
            PlatformGrowthSyncEvent(
                eventId: $0.eventId,
                kind: $0.kind,
                sourceAppId: $0.sourceAppId,
                createdAt: $0.createdAt,
                payload: $0.payload
            )
        }
        if let response = try? await sync.syncGrowthEvents(wireEvents, scope: scope) {
            let confirmed = Set(response.appliedEventIds).union(response.skippedEventIds)
            growth.markEventsSynced(ids: confirmed, scope: scope)
        }
    }
}

// MARK: - Permanent Desktop Widget: 「我的小树」 (6-Stage Tree Progress + Feed Star + Enter Little Forest)

@MainActor
struct NativeGlassMyTreeWidget: View {
    @ObservedObject var growth: GrowthLedgerService
    @ObservedObject var dabing: DabingCompanionService
    let accent: Color
    let width: CGFloat
    let height: CGFloat
    let onOpenLittleForest: () -> Void

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)
    private let amberDeep = Color(red: 0.851, green: 0.467, blue: 0.024)

    var body: some View {
        let tree = growth.primaryTree
        let isCompact = height < 190 || width < 235
        let stageProgress = stageFraction(for: tree)
        let ripeCount = growth.ripeFruitCount

        VStack(alignment: .leading, spacing: isCompact ? 7 : 10) {
            // Header
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.886, green: 0.961, blue: 0.918))
                        .frame(width: 24, height: 24)
                    Text(tree.species.emoji)
                        .font(.system(size: 13))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(tree.species.name)
                        .font(.system(size: isCompact ? 12.5 : 13.5, weight: .bold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    Text("Lv.\(tree.stage) \(tree.stageName)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(greenDeep)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(growth.snapshot.starBalance)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.604, green: 0.345, blue: 0.047))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color(red: 0.996, green: 0.953, blue: 0.839), in: Capsule())
            }

            // Center Mini Botanical Preview + Progress Info
            HStack(spacing: 10) {
                miniTreeBadge(tree: tree, ripeCount: ripeCount)
                    .frame(width: isCompact ? 56 : 74, height: isCompact ? 56 : 74)

                VStack(alignment: .leading, spacing: 5) {
                    Text(tree.stage >= 6
                         ? (ripeCount > 0 ? "树上挂着 \(ripeCount) 颗熟果，去摘进果篮吧！" : "已成熟！再攒 \(tree.remainingToNext) 能量结新果")
                         : "累计 \(tree.energy) 能量 · 再浇 \(tree.remainingToNext) 点\(tree.nextHint)")
                        .font(.system(size: isCompact ? 10.5 : 11.5, weight: .semibold))
                        .foregroundStyle(ink.opacity(0.86))
                        .lineLimit(2)

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.09))
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.063, green: 0.725, blue: 0.506), greenDeep],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, g.size.width * stageProgress))
                        }
                    }
                    .frame(height: 6)

                    HStack(spacing: 8) {
                        Text("连学 \(growth.snapshot.streakDays) 天")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(muted)
                        Text("·")
                            .foregroundStyle(muted.opacity(0.5))
                        Text("果园 \(growth.snapshot.trees.count)/\(LittleForestStore.maxTrees) 棵")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(muted)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            // Bottom Actions: Feed 1 Star (+3 Energy) & Enter Little Forest
            HStack(spacing: 7) {
                Button {
                    if growth.feedStarToPrimaryTree() {
                        dabing.triggerHappy("给小树喂了 1 颗专注小星星，能量 +3！", xpGain: 2, moodGain: 6)
                        XiaoyaVoicePlayer.shared.play(cue: .encourage)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(isCompact ? "喂 1 星" : "喂 1 颗星 (+3)")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        growth.snapshot.starBalance > 0 ? amberDeep : Color.gray.opacity(0.45),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(growth.snapshot.starBalance < 1)

                Button(action: onOpenLittleForest) {
                    HStack(spacing: 4) {
                        Image(systemName: "tree.fill")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("进小森林")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(greenDeep)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(isCompact ? 12 : 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func stageFraction(for tree: ForestTreeInstance) -> Double {
        GrowthStageRules.stageFraction(energy: tree.energy, fruitCycleEnergy: tree.fruitCycleEnergy)
    }

    private func miniTreeBadge(tree: ForestTreeInstance, ripeCount: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.89, green: 0.96, blue: 0.92), Color(red: 0.97, green: 0.98, blue: 0.95)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            Canvas { ctx, size in
                let cx = size.width * 0.5
                let baseY = size.height * 0.84
                // Cream pot
                let pot = Path(roundedRect: CGRect(x: cx - 15, y: baseY - 12, width: 30, height: 14), cornerRadius: 5)
                ctx.fill(pot, with: .color(Color(red: 0.94, green: 0.84, blue: 0.71)))
                // Trunk / sprout
                if tree.stage == 1 {
                    var stem = Path()
                    stem.move(to: CGPoint(x: cx, y: baseY - 12))
                    stem.addLine(to: CGPoint(x: cx, y: baseY - 26))
                    ctx.stroke(stem, with: .color(greenDeep), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 10, y: baseY - 31, width: 10, height: 6)), with: .color(Color(red: 0.32, green: 0.76, blue: 0.50)))
                    ctx.fill(Path(ellipseIn: CGRect(x: cx, y: baseY - 30, width: 10, height: 6)), with: .color(Color(red: 0.32, green: 0.76, blue: 0.50)))
                } else {
                    let stage = CGFloat(tree.stage)
                    let h: CGFloat = 14 + stage * 4
                    var trunk = Path()
                    trunk.move(to: CGPoint(x: cx, y: baseY - 12))
                    trunk.addLine(to: CGPoint(x: cx, y: baseY - 12 - h))
                    ctx.stroke(trunk, with: .color(Color(red: 0.46, green: 0.32, blue: 0.22)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                    let r: CGFloat = 10 + stage * 2.2
                    let cy = baseY - 14 - h
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r * 0.85, width: r * 2, height: r * 1.7)), with: .color(tree.species.leafTint))
                    if tree.stage >= 4 {
                        for (dx, dy) in [(-r * 0.45, -2.0), (r * 0.42, -5.0), (0.0, -r * 0.45)] {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx + dx - 2.5, y: cy + dy - 2.5, width: 5, height: 5)), with: .color(tree.species.petalColor))
                        }
                    }
                    if tree.stage >= 6 || ripeCount > 0 {
                        for (dx, dy) in [(-r * 0.42, 2.0), (r * 0.38, 1.0)] {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx + dx - 3.5, y: cy + dy - 3.5, width: 7, height: 7)), with: .color(tree.species.fruitColor))
                        }
                    }
                }
            }
        }
    }
}
