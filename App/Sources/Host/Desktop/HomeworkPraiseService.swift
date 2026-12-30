import CryptoKit
import Foundation
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - AI Prompt Profile for Dabing's All-Clear Rainbow Praise

struct HomeworkRainbowPraisePromptProfile: XiaoyaAIPromptProfile {
    let scenarioId = "homework.all_clear_rainbow_praise"
    let capability: XiaoyaAICapability = .llm
    let maxTokens = 140
    let temperature = 0.80

    func buildSystemPrompt() -> String {
        """
        你是小学生「小米」的针织小胖狗伙伴「大饼」。小米刚刚把今天的全部作业清零了！
        请用欢快、真诚又俏皮的小狗口吻，写一句精炼的通关夸夸。

        \(XiaoyaAIFoundationGuardrails.textOnlyChildSafeFormatting)

        【夸夸写作要求】
        1. 简短有力：控制在 1 到 2 句话、总共 35～60 个汉字以内，朗朗上口，不要啰嗦。
        2. 抓 1～2 个真实细节去夸（如具体学科/作业名、提前完成或连胜天数），不要编造未出现的任务。
        3. 严禁输出任何 Emoji 表情符号、Markdown 标题、列表符号、引号包裹整段或内心独白。
        4. 只输出最终中文夸夸正文。
        """
    }
}

// MARK: - Pending Input & Active Celebration State

struct HomeworkPendingAllClearInput: Equatable, Sendable {
    let day: String
    let tasks: [HomeworkCompletedTaskSummary]
    let allDoneStars: Int
    let earlyStars: Int
    let bonusStars: Int
    let deadlineTime: String
    let isEarlyFinish: Bool
    let streakDays: Int
    let isPreview: Bool

    var signature: String {
        let ids = tasks.map(\.id).joined(separator: ",")
        return "\(day)|\(ids)|\(isPreview)"
    }
}

struct HomeworkAllClearCelebrationState: Identifiable, Equatable, Sendable {
    let id = UUID()
    let record: HomeworkPraiseRecord
    let dabingLeveledUpTo: Int?
    let isFirstClearToday: Bool
    let isReplay: Bool

    init(
        record: HomeworkPraiseRecord,
        dabingLeveledUpTo: Int?,
        isFirstClearToday: Bool,
        isReplay: Bool = false
    ) {
        self.record = record
        self.dabingLeveledUpTo = dabingLeveledUpTo
        self.isFirstClearToday = isFirstClearToday
        self.isReplay = isReplay
    }
}

private struct HomeworkPraiseGenerationResult: Sendable {
    let text: String
    let source: HomeworkPraiseSource
}

// MARK: - Persistent Praise Archive & Celebration Coordinator

@MainActor
final class HomeworkPraiseService: ObservableObject {
    @Published private(set) var records: [HomeworkPraiseRecord] = []
    @Published var activeCelebration: HomeworkAllClearCelebrationState?
    @Published var isArchivePresented: Bool = false

    private var claimLedger = HomeworkDailyBonusClaimLedger()
    private var currentOwnerKey: String?
    private var presentationID = UUID()
    private var prewarmSignature: String?
    private var prewarmTask: Task<HomeworkPraiseGenerationResult, Never>?
    private var pendingOverlayCelebration: HomeworkPendingAllClearInput?

    init() {
        loadFromDisk(for: nil)
    }

    var latestTodayRecord: HomeworkPraiseRecord? {
        let today = PlatformHomeworkTask.localDay()
        return records.first { $0.day == today }
    }

    func updateScope(_ scope: PlatformGrowthScope?) {
        let nextKey = scope?.ownerKey
        guard currentOwnerKey != nextKey else { return }
        cancelPrewarm()
        pendingOverlayCelebration = nil
        activeCelebration = nil
        presentationID = UUID()
        currentOwnerKey = nextKey
        loadFromDisk(for: nextKey)
    }

    func prewarmRainbowPraise(for input: HomeworkPendingAllClearInput) {
        let sig = input.signature
        if prewarmSignature == sig, prewarmTask != nil {
            return
        }
        prewarmTask?.cancel()
        prewarmSignature = sig
        let context = makeContext(
            from: input,
            dabingBonusXp: (!input.isPreview && !claimLedger.hasClaimedDabingMega(on: input.day)) ? 20 : 0,
            treeBonusEnergy: (!input.isPreview && !claimLedger.hasClaimedTreeEnergy(on: input.day)) ? 5 : 0
        )
        prewarmTask = Task { @MainActor [weak self] in
            guard let self else {
                return HomeworkPraiseGenerationResult(
                    text: HomeworkPraiseCatalog.fallbackRainbowPraise(for: context),
                    source: .fallback
                )
            }
            return await self.generateRainbowPraise(for: context)
        }
    }

    func cancelPrewarm() {
        prewarmTask?.cancel()
        prewarmTask = nil
        prewarmSignature = nil
    }

    func triggerCelebration(
        for input: HomeworkPendingAllClearInput,
        isOverlayBlockingDesktop: Bool
    ) async {
        if isOverlayBlockingDesktop {
            pendingOverlayCelebration = input
            prewarmRainbowPraise(for: input)
            return
        }
        await presentCelebrationNow(input: input)
    }

    func flushPendingCelebrationIfNeeded(isOverlayBlockingDesktop: Bool) async {
        guard !isOverlayBlockingDesktop, let pending = pendingOverlayCelebration else { return }
        pendingOverlayCelebration = nil
        await presentCelebrationNow(input: pending)
    }

    func dismissCelebration(triggerDabingTreat: Bool = true) {
        guard let current = activeCelebration else { return }
        XiaoyaOSKernel.shared.dabingVoice.stopProactiveIfSpeaking()
        withAnimation(.easeInOut(duration: 0.24)) {
            activeCelebration = nil
        }
        if triggerDabingTreat && current.isFirstClearToday {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(260))
                XiaoyaOSKernel.shared.dabing.triggerCelebrationTreatIfVisible()
            }
        }
    }

    func replayPraiseVoice(_ text: String) {
        let clean = HomeworkPraiseCatalog.sanitizeText(text)
        guard !clean.isEmpty else { return }
        let voice = XiaoyaOSKernel.shared.dabingVoice
        guard voice.state == .idle || voice.state == .speaking else { return }
        voice.speakProactive(
            clean,
            emotion: .happy,
            cacheable: false,
            showBubble: false
        )
    }

    /// Replays a saved day's fullscreen celebration (fireworks, Dabing cheer, and praise audio)
    /// without granting any duplicate rewards or modifying records.
    func replayCelebration(for record: HomeworkPraiseRecord) {
        XiaoyaOSKernel.shared.dabingVoice.stopProactiveIfSpeaking()
        let nextState = HomeworkAllClearCelebrationState(
            record: record,
            dabingLeveledUpTo: nil,
            isFirstClearToday: false,
            isReplay: true
        )
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            activeCelebration = nextState
        }
        HomeworkBlockSoundPlayer.shared.play(.allCleared)

        let voice = XiaoyaOSKernel.shared.dabingVoice
        let replayId = nextState.id
        if XiaoyaOSKernel.shared.focus.screen != .active,
           voice.state == .idle || voice.state == .speaking,
           !voice.isFollowUpListeningOrRecognizing {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                guard self.activeCelebration?.id == replayId else { return }
                voice.speakProactive(
                    record.praiseText,
                    emotion: .happy,
                    cacheable: false,
                    showBubble: false
                )
            }
        }
    }

    func openArchive() {
        isArchivePresented = true
    }

    func closeArchive() {
        XiaoyaOSKernel.shared.dabingVoice.stopProactiveIfSpeaking()
        isArchivePresented = false
    }

    // MARK: - Private Presentation & Reward Settlement

    private func presentCelebrationNow(input: HomeworkPendingAllClearInput) async {
        let request = UUID()
        presentationID = request
        let owner = currentOwnerKey
        let day = input.day
        let firstDabingMega = input.isPreview
            ? !records.contains { $0.day == day }
            : !claimLedger.hasClaimedDabingMega(on: day)
        let firstTreeBonus = input.isPreview
            ? !records.contains { $0.day == day }
            : !claimLedger.hasClaimedTreeEnergy(on: day)

        let dabingXpToGrant = firstDabingMega ? 20 : 0
        let treeEnergyToGrant = firstTreeBonus ? 5 : 0

        let context = makeContext(
            from: input,
            dabingBonusXp: dabingXpToGrant,
            treeBonusEnergy: treeEnergyToGrant
        )

        let generation: HomeworkPraiseGenerationResult
        if prewarmSignature == input.signature, let existingTask = prewarmTask {
            let prewarmed = await existingTask.value
            if prewarmed.source == .ai {
                generation = prewarmed
            } else {
                generation = HomeworkPraiseGenerationResult(
                    text: HomeworkPraiseCatalog.fallbackRainbowPraise(for: context),
                    source: .fallback
                )
            }
        } else {
            generation = await generateRainbowPraise(for: context)
        }
        guard owner == currentOwnerKey, presentationID == request, !Task.isCancelled else { return }
        prewarmTask = nil
        prewarmSignature = nil

        var leveledUpTo: Int?
        if input.isPreview {
            let result = XiaoyaOSKernel.shared.dabing.grantHomeworkAllClearMegaReward(xpGain: firstDabingMega ? 8 : 0)
            leveledUpTo = result.leveledUpTo
        } else {
            let result = XiaoyaOSKernel.shared.dabing.grantHomeworkAllClearMegaReward(xpGain: dabingXpToGrant)
            leveledUpTo = result.leveledUpTo
            if firstTreeBonus {
                let applied = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                    sourceAppId: "os.homework",
                    kind: "homework_all_clear",
                    minutes: 0,
                    energy: treeEnergyToGrant,
                    stars: 0,
                    note: "今日作业全部清空能量加餐",
                    eventId: "homework-all-clear-\(day)"
                )
                if applied {
                    Task {
                        await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                    }
                }
            }
            claimLedger.markClaimed(
                day: day,
                includeDabingMega: firstDabingMega,
                includeTreeEnergy: firstTreeBonus
            )
        }

        let record = HomeworkPraiseRecord(
            day: day,
            completedAt: Date(),
            tasks: input.tasks,
            totalEstimatedMinutes: context.totalEstimatedMinutes,
            totalActualMinutes: context.totalActualMinutes,
            bonusStars: input.bonusStars,
            allDoneStars: input.allDoneStars,
            earlyStars: input.earlyStars,
            deadlineTime: input.deadlineTime,
            isEarlyFinish: input.isEarlyFinish,
            dabingBonusXp: dabingXpToGrant,
            treeBonusEnergy: treeEnergyToGrant,
            streakDays: input.streakDays,
            praiseText: generation.text,
            praiseSource: generation.source,
            isPreview: input.isPreview
        )

        records = HomeworkPraiseCatalog.upsertDailyRecord(record, into: records)
        saveToDisk(for: owner)

        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            activeCelebration = HomeworkAllClearCelebrationState(
                record: record,
                dabingLeveledUpTo: leveledUpTo,
                isFirstClearToday: firstDabingMega
            )
        }

        HomeworkBlockSoundPlayer.shared.play(.allCleared)

        let voice = XiaoyaOSKernel.shared.dabingVoice
        if XiaoyaOSKernel.shared.focus.screen != .active,
           voice.state == .idle || voice.state == .speaking,
           !voice.isFollowUpListeningOrRecognizing {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                guard self.presentationID == request, self.activeCelebration?.record.day == day else { return }
                voice.speakProactive(
                    record.praiseText,
                    emotion: .happy,
                    cacheable: false,
                    showBubble: false
                )
            }
        }
    }

    private func makeContext(
        from input: HomeworkPendingAllClearInput,
        dabingBonusXp: Int,
        treeBonusEnergy: Int
    ) -> HomeworkCelebrationContext {
        let periodLabel: String = {
            switch DabingDayPeriod.current() {
            case .morning: return "上午"
            case .afternoon: return "下午"
            case .evening: return "傍晚"
            case .night: return "晚上"
            }
        }()
        return HomeworkCelebrationContext(
            day: input.day,
            tasks: input.tasks,
            allDoneStars: input.allDoneStars,
            earlyStars: input.earlyStars,
            bonusStars: input.bonusStars,
            deadlineTime: input.deadlineTime,
            isEarlyFinish: input.isEarlyFinish,
            streakDays: input.streakDays,
            dabingBonusXp: dabingBonusXp,
            treeBonusEnergy: treeBonusEnergy,
            dayPeriodLabel: periodLabel,
            isPreview: input.isPreview
        )
    }

    // MARK: - AI Rainbow Praise Generation + Timeout Fallback

    private func generateRainbowPraise(for context: HomeworkCelebrationContext) async -> HomeworkPraiseGenerationResult {
        let fallback = HomeworkPraiseCatalog.fallbackRainbowPraise(for: context)
        let profile = HomeworkRainbowPraisePromptProfile()
        let taskLines = context.tasks.prefix(8).map { task in
            let mins = task.actualMinutes > 0 ? task.actualMinutes : task.estimatedMinutes
            return "- \(task.displayLabel)（约 \(mins) 分钟）"
        }.joined(separator: "\n")

        let earlyText = context.isEarlyFinish ? "在 \(context.deadlineTime) 前提前全部完成" : "今日全部收官"
        let starText = context.bonusStars > 0 ? "获得额外星星奖励 \(context.bonusStars) 颗" : "已完成今日任务"
        let streakText = context.streakDays >= 2 ? "已连续学习打卡 \(context.streakDays) 天" : ""

        let userPrompt = """
        当前时段：\(context.dayPeriodLabel)
        今日完成情况：共 \(context.tasks.count) 项作业（\(earlyText)），合计投入约 \(context.effectiveMinutes) 分钟，\(starText)。\(streakText)
        已完成作业列表：
        \(taskLines)

        请用大饼的口吻夸夸小米吧！
        """

        let request = XiaoyaAIChatRequest(
            capability: profile.capability,
            scenarioId: profile.scenarioId,
            messages: [
                XiaoyaAIMessage(role: .system, text: profile.buildSystemPrompt()),
                XiaoyaAIMessage(role: .user, text: userPrompt),
            ],
            temperature: profile.temperature,
            maxTokens: profile.maxTokens
        )

        guard let stream = try? await XiaoyaOSKernel.shared.streamAIChat(request) else {
            return HomeworkPraiseGenerationResult(text: fallback, source: .fallback)
        }

        let aiText: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                do {
                    var raw = ""
                    var filter = XiaoyaAIReasoningStreamFilter()
                    for try await event in stream {
                        try Task.checkCancellation()
                        if case let .delta(chunk) = event {
                            raw += filter.push(chunk)
                        }
                    }
                    raw += filter.flush()
                    let sanitized = HomeworkPraiseCatalog.sanitizeText(XiaoyaAIReasoningStreamFilter.sanitize(raw))
                    return sanitized.count >= 18 ? sanitized : nil
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(3600))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            if let first, !first.isEmpty {
                return first
            }
            return nil
        }

        if let aiText {
            return HomeworkPraiseGenerationResult(text: aiText, source: .ai)
        }
        return HomeworkPraiseGenerationResult(text: fallback, source: .fallback)
    }

    // MARK: - Disk Persistence (App Environment Isolated)

    private func storageURL(for ownerKey: String?) -> URL {
        let dir = XiaoyaAppEnvironment.userDataDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suffix: String
        if let ownerKey, !ownerKey.isEmpty {
            let hash = SHA256.hash(data: Data(ownerKey.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
            suffix = hash
        } else {
            suffix = "local"
        }
        return dir.appendingPathComponent("dabing_praise_records_\(suffix).json")
    }

    private func loadFromDisk(for ownerKey: String?) {
        let url = storageURL(for: ownerKey)
        guard let data = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(HomeworkPraiseArchiveEnvelope.self, from: data) else {
            records = []
            claimLedger = HomeworkDailyBonusClaimLedger()
            return
        }
        records = envelope.records.sorted { lhs, rhs in
            if lhs.day != rhs.day { return lhs.day > rhs.day }
            return lhs.completedAt > rhs.completedAt
        }
        claimLedger = envelope.claimLedger
    }

    private func saveToDisk(for ownerKey: String?) {
        let url = storageURL(for: ownerKey)
        let envelope = HomeworkPraiseArchiveEnvelope(records: records, claimLedger: claimLedger)
        if let data = try? JSONEncoder().encode(envelope) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
