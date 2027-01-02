import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Word Source Selection for Training

enum EnglishTrainingSource: Equatable, Hashable {
    case smartDue
    case wrongOnly
    case lookup
    case wordbook(bookId: String, bookCode: String, title: String, unitTag: String)
    case merged(sources: [EnglishTrainingSource])

    var label: String {
        switch self {
        case .smartDue: return "智能推荐"
        case .wrongOnly: return "错词本"
        case .lookup: return "查词本"
        case let .wordbook(_, _, title, unitTag):
            return unitTag.isEmpty ? title : "\(title) · \(unitTag)"
        case let .merged(sources):
            if sources.count == 1, let only = sources.first {
                return only.label
            }
            let titles = sources.prefix(2).map(\.label).joined(separator: " + ")
            return sources.count > 2 ? "\(titles) 等\(sources.count)项" : titles
        }
    }
}

enum EnglishTrainingPhase: Equatable {
    case loading
    case empty(String)
    case creationFailed(String)
    case active
    case completed(EnglishTrainingRoundSummary)
}

// MARK: - Unified Training Controller (9 Quick + Specialized Training Modes)

@MainActor
final class EnglishTrainingController: ObservableObject {
    private unowned let study: EnglishStudyController
    private let pairing: PlatformPairingClient

    // Shared configuration
    @Published var activeKind: EnglishTrainingKind = .selfCheck
    @Published var source: EnglishTrainingSource = .smartDue
    @Published var roundSize: Int = 10 // 10, 20, or 0 (all words in scope)
    @Published var availableTargetCount: Int = 0
    @Published var excludedThreeSkillsCount: Int = 0
    @Published private(set) var isFixedActivitySession: Bool = false
    @Published var soundEffectsEnabled: Bool = true {
        didSet { UserDefaults.standard.set(soundEffectsEnabled, forKey: "xiaoya.english.training.sfx") }
    }
    @Published var autoPlayAudio: Bool = true {
        didSet { UserDefaults.standard.set(autoPlayAudio, forKey: "xiaoya.english.training.autoplay") }
    }
    @Published var customSessionTitle: String? = nil

    // Shared round runtime state
    @Published var phase: EnglishTrainingPhase = .loading
    @Published var queue: [EnglishTrainingWordCard] = []
    @Published var currentIndex: Int = 0
    @Published var currentStreak: Int = 0
    @Published var maxStreak: Int = 0
    @Published var comboPulseId: Int = 0
    @Published var wrongShakeId: Int = 0
    @Published var correctCount: Int = 0
    @Published var wrongCardIds: [String] = []
    @Published var localDailyCounts: [EnglishTrainingKind: Int] = [:]

    // Challenge & Unit Treasure Map
    @Published var isChallengeMode: Bool = false
    @Published var bossWordIds: Set<String> = []
    @Published var comboBonusTriggered: Bool = false
    @Published var activeQuestTarget: EnglishUnitQuestTarget? = nil

    // Round Timing & Cross-Round Comparison
    @Published var elapsedSeconds: Int = 0
    @Published var lastRoundComparison: EnglishTrainingTimingComparison? = nil
    @Published var lastRoundRecentDurations: [Int] = []

    // 1. 单词自检 (Self Check)
    @Published var selfCheckRevealed: Bool = false
    @Published var selfCheckMarkedUnknown: Bool = false

    // 2. 单词速听 (Speed Listen)
    @Published var speedIsPlaying: Bool = false
    @Published var speedBlindMode: Bool = false
    @Published var speedPeekRevealed: Bool = false
    @Published var speedRate: Double = 1.0
    @Published var speedEnRepeats: Int = 2
    @Published var speedSpeakZh: Bool = true
    @Published var speedFlaggedIds: Set<String> = []

    // 3/4/5. 四选一专项 (enToZh / zhToEn / listenToZh)
    @Published var choiceQuestions: [EnglishTrainingChoiceQuestion] = []
    @Published var selectedChoiceOptionId: String? = nil

    // 6. 单词拼写 (Full Spelling)
    @Published var spellTyped: String = ""
    @Published var spellShowFirstLetter: Bool = true
    @Published var spellHintUsed: Bool = false
    @Published var spellEvaluation: EnglishSpellingEvaluation? = nil

    // 7. 组合拼写 (Chunk Assembly)
    @Published var chunkPuzzle: EnglishChunkPuzzle? = nil
    @Published var placedTileIds: [Int] = []
    @Published var chunkResult: Bool? = nil

    // 8. 填空拼写 (Cloze Spelling)
    @Published var clozeSlots: [EnglishClozeSlot] = []
    @Published var clozeAnswers: [Int: Character] = [:]
    @Published var clozeActiveBlankOrder: Int = 0
    @Published var clozeHintUsed: Bool = false
    @Published var clozeResult: Bool? = nil

    // 9. 读词填空 (Speak Cloze)
    @Published var speakingPrompt: EnglishSpeakingClozePrompt? = nil
    @Published var lastReward: EnglishSessionReward? = nil
    @Published var isRecordingSpeech: Bool = false
    @Published var isTranscribingSpeech: Bool = false
    @Published var voiceLevel: Double = 0
    @Published var lastTranscript: String = ""
    @Published var speakResult: Bool? = nil
    @Published var speakFeedbackMessage: String = ""
    @Published var speakMicUnavailable: Bool = false
    @Published var speakAttemptCount: Int = 0
    @Published var speakFailCount: Int = 0
    @Published var speakFailedTranscripts: [String] = []
    @Published var speakGuidanceExpanded: Bool = false

    // Internal tracking & async jobs
    private var poolCards: [EnglishTrainingWordCard] = []
    private var submittedItems: [EnglishSessionSubmitItem] = []
    private struct RoundRequest {
        let id: UUID
        let sessionKind: String
        let wordIds: [String]?
        let cards: [EnglishTrainingWordCard]
        let pool: [EnglishTrainingWordCard]
        let scope: EnglishPlanScope?
        let promptMode: String
    }

    private struct Submission: Codable {
        let sessionID: String
        let items: [EnglishSessionSubmitItem]
        let duration: Int
        let maxStreak: Int
        let refreshHomework: Bool
        let quest: EnglishUnitQuestTarget?
    }

    private struct QuestRequest {
        let bookId: String
        let bookCode: String
        let bookTitle: String
        let unitTag: String
        let target: EnglishUnitQuestTarget
        let title: String
    }

    private var roundID = UUID()
    private var request: RoundRequest?
    private var explicitTargetCards: [EnglishTrainingWordCard]? = nil
    private var activeQuestRequest: QuestRequest? = nil
    private var backendSessionId: String?
    private var pending: [Submission] = [] {
        didSet { pendingCount = pending.count }
    }
    private var syncRequest = UUID()
    @Published private(set) var pendingCount = 0
    @Published private(set) var syncing = false
    @Published private(set) var syncError: String?
    private var ownerKey: String { study.ownerKey ?? "device-local" }
    private var pendingKey: String { "xiaoya.english.pendingTraining.v1." + ownerKey }
    private var backendReviewPlanId: String? = nil
    private var backendPlanContext: String? = nil
    private var backendSessionDay: String? = nil
    private var roundStartedAt: Date = Date()
    private var lastKeyActionAt: Date = .distantPast
    private var autoAdvanceTask: Task<Void, Never>? = nil
    private var speedLoopTask: Task<Void, Never>? = nil
    private var backendCreateTask: Task<Void, Never>? = nil
    private var timerTask: Task<Void, Never>? = nil
    private var speechCapture: HanziAudioCapture? = nil
    private var audioLockToken: UUID? = nil
    private var voiceSessionId: UUID? = nil
    private var speechStopRequestedBeforeStart: Bool = false
    private var cachedBookEntries: [String: (fetchedAt: Date, cards: [EnglishTrainingWordCard])] = [:]
    private static let bookCacheTTL: TimeInterval = 10
    private var localMistakeCounts: [String: Int] = [:]

    private var timingHistoryKey: String { "xiaoya.english.trainingTimings.v2." + ownerKey }
    private var mistakeCountsKey: String { "xiaoya.english.trainingMistakes.v2." + ownerKey }

    init(study: EnglishStudyController, pairing: PlatformPairingClient) {
        self.study = study
        self.pairing = pairing
        if UserDefaults.standard.object(forKey: "xiaoya.english.training.sfx") != nil {
            self.soundEffectsEnabled = UserDefaults.standard.bool(forKey: "xiaoya.english.training.sfx")
        }
        if UserDefaults.standard.object(forKey: "xiaoya.english.training.autoplay") != nil {
            self.autoPlayAudio = UserDefaults.standard.bool(forKey: "xiaoya.english.training.autoplay")
        }
        loadLocalDailyCounts()
        loadLocalMistakeCounts()
    }

    var currentCard: EnglishTrainingWordCard? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    var currentChoiceQuestion: EnglishTrainingChoiceQuestion? {
        guard currentIndex >= 0, currentIndex < choiceQuestions.count else { return nil }
        return choiceQuestions[currentIndex]
    }

    var progressFraction: Double {
        guard !queue.isEmpty else { return 0 }
        let completedOffset: Int
        switch activeKind {
        case .selfCheck:
            completedOffset = selfCheckRevealed ? 0 : 0
        case .speedListen:
            completedOffset = 1
        case .enToZh, .zhToEn, .listenToZh, .listenToEn:
            completedOffset = selectedChoiceOptionId == nil ? 0 : 1
        case .spellFull:
            completedOffset = spellEvaluation == nil ? 0 : 1
        case .spellChunks:
            completedOffset = chunkResult == nil ? 0 : 1
        case .spellCloze:
            completedOffset = clozeResult == nil ? 0 : 1
        case .speakCloze:
            completedOffset = speakResult == true ? 1 : 0
        }
        return min(1.0, Double(currentIndex + completedOffset) / Double(queue.count))
    }

    var comboBannerText: String? {
        guard currentStreak >= 2 else { return nil }
        switch currentStreak {
        case 2: return "连对 ×2"
        case 3...4: return "连对 ×\(currentStreak) · 手感火热"
        case 5...7: return "连对 ×\(currentStreak) · 势不可挡"
        default: return "连对 ×\(currentStreak) · 单词超人"
        }
    }

    func todayCount(for kind: EnglishTrainingKind) -> Int {
        let serverCount = (study.snapshot?.sessions ?? []).filter {
            $0.status == "completed" && $0.kind == kind.rawValue
        }.count
        let localCount = localDailyCounts[kind] ?? 0
        return max(serverCount, localCount)
    }

    // MARK: - Lifecycle & Launch

    func invalidateBookCache() {
        cachedBookEntries.removeAll()
    }

    func stopAllActivity() {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        speedLoopTask?.cancel()
        speedLoopTask = nil
        timerTask?.cancel()
        timerTask = nil
        speedIsPlaying = false
        cancelSpeechRecording()
        study.stopSpeech()
    }

    func leaveRound() {
        stopAllActivity()
        roundID = UUID()
        request = nil
        isFixedActivitySession = false
        explicitTargetCards = nil
        activeQuestRequest = nil
        backendCreateTask?.cancel()
        backendCreateTask = nil
        backendSessionId = nil
        backendPlanContext = nil
        backendReviewPlanId = nil
        backendSessionDay = nil
        activeQuestTarget = nil
        phase = .loading
        queue = []
        poolCards = []
        choiceQuestions = []
        submittedItems = []
        lastReward = nil
    }

    func resetScope() {
        leaveRound()
        invalidateBookCache()
        source = .smartDue
        customSessionTitle = nil
        localMistakeCounts = [:]
        loadLocalMistakeCounts()
        loadLocalDailyCounts()
        syncRequest = UUID()
        syncing = false
        syncError = nil
        pending = []
        if study.ownerKey != nil, let data = UserDefaults.standard.data(forKey: pendingKey) {
            do {
                pending = try JSONDecoder().decode([Submission].self, from: data)
                syncPending()
            } catch {
                syncError = "无法读取本账号待同步的训练记录。"
            }
        }
    }

    func openActivity(
        kind: EnglishTrainingKind, sessionKind: String, wordIds: [String]?, title: String,
        sessionDay: String?, planContext: String? = nil, reviewPlanId: String? = nil,
        scope: EnglishPlanScope? = nil, promptMode: String? = nil
    ) {
        leaveRound()
        isFixedActivitySession = true
        isChallengeMode = false
        bossWordIds = []
        activeKind = kind
        customSessionTitle = title
        backendPlanContext = planContext
        backendReviewPlanId = reviewPlanId
        backendSessionDay = sessionDay
        availableTargetCount = wordIds?.count ?? 0
        excludedThreeSkillsCount = 0
        let prompt = promptMode ?? (kind == .listenToEn || kind == .listenToZh ? "en" : "zh")
        createRound(RoundRequest(id: roundID, sessionKind: sessionKind, wordIds: wordIds,
                                 cards: [], pool: [], scope: scope, promptMode: prompt))
    }

    func open(
        kind: EnglishTrainingKind,
        explicitCards: [EnglishTrainingWordCard]? = nil,
        reviewPlanId: String? = nil,
        title: String? = nil,
        planContext: String? = nil,
        sessionDay: String? = nil,
        respectRoundSize: Bool = false
    ) async {
        leaveRound()
        let openingID = roundID
        isChallengeMode = false
        bossWordIds = []
        comboBonusTriggered = false
        activeQuestTarget = nil
        activeKind = kind
        customSessionTitle = title
        backendReviewPlanId = reviewPlanId
        backendPlanContext = planContext
        backendSessionDay = sessionDay

        if let explicitCards, !explicitCards.isEmpty {
            isFixedActivitySession = true
            explicitTargetCards = explicitCards
            let eligible = EnglishTrainingEngine.filterCards(explicitCards, for: kind)
            availableTargetCount = eligible.count
            excludedThreeSkillsCount = max(0, explicitCards.count - eligible.count)
            if eligible.isEmpty {
                phase = .empty("当前范围均为三会词，\(kind.title)仅针对四会词；可切换英文选义、中文选词或听音选义练习。")
                return
            }
            let limit = (respectRoundSize && roundSize > 0) ? roundSize : eligible.count
            let picked = pickCardsForRound(from: eligible, limit: limit)
            let pool = mergePool(primary: explicitCards)
            startRound(with: picked, pool: pool)
            return
        }

        phase = .loading
        let resolved = await loadCardsForCurrentSource()
        guard openingID == roundID else { return }
        if resolved.targets.isEmpty {
            availableTargetCount = 0
            excludedThreeSkillsCount = 0
            phase = .empty("当前范围还没有单词，可切换上方词书，或在「今日默写」随手查几个词。")
            return
        }

        let eligibleTargets = EnglishTrainingEngine.filterCards(resolved.targets, for: kind)
        availableTargetCount = eligibleTargets.count
        excludedThreeSkillsCount = max(0, resolved.targets.count - eligibleTargets.count)
        if eligibleTargets.isEmpty {
            phase = .empty("当前范围均为三会词，\(kind.title)仅针对四会词；可切换英文选义、中文选词或听音选义练习。")
            return
        }

        let limit = roundSize > 0 ? roundSize : eligibleTargets.count
        let picked = pickCardsForRound(from: eligibleTargets, limit: limit)
        startRound(with: picked, pool: resolved.pool)
    }

    func openChallenge(kind: EnglishTrainingKind) async {
        leaveRound()
        let openingID = roundID
        isChallengeMode = true
        bossWordIds = []
        comboBonusTriggered = false
        activeQuestTarget = nil
        activeKind = kind
        customSessionTitle = "连击闯关 · \(kind.title)"
        backendReviewPlanId = nil

        phase = .loading
        let resolved = await loadCardsForCurrentSource()
        guard openingID == roundID else { return }
        if resolved.targets.isEmpty {
            availableTargetCount = 0
            excludedThreeSkillsCount = 0
            phase = .empty("当前范围还没有单词，可切换上方词书，或在「词库」挑选教材。")
            return
        }
        let eligibleTargets = EnglishTrainingEngine.filterCards(resolved.targets, for: kind)
        availableTargetCount = eligibleTargets.count
        excludedThreeSkillsCount = max(0, resolved.targets.count - eligibleTargets.count)
        if eligibleTargets.isEmpty {
            phase = .empty("当前范围均为三会词，\(kind.title)仅针对四会词；请切换到读/听/选类挑战。")
            return
        }
        let wrongPool = EnglishTrainingEngine.filterCards(
            study.mistakeWords.map(\.asTrainingCard),
            for: kind
        )
        let bossCards = Array(wrongPool.shuffled().prefix(2))
        let bossIds = Set(bossCards.map(\.id))
        let bossNames = Set(bossCards.map(\.normalizedWord))
        let fillerPool = eligibleTargets.filter { !bossNames.contains($0.normalizedWord) }.shuffled()
        let desiredRegular = max(0, 10 - bossCards.count)
        let chosenRegular = Array(fillerPool.prefix(desiredRegular))
        let roundCards = chosenRegular + bossCards
        guard !roundCards.isEmpty else {
            phase = .empty("当前范围还没有足够单词来发起挑战。")
            return
        }
        bossWordIds = bossIds
        startRound(with: roundCards, pool: mergePool(primary: roundCards + resolved.pool))
    }

    func openQuestStage(
        kind: EnglishTrainingKind,
        bookId: String,
        bookCode: String,
        bookTitle: String,
        unitTag: String,
        target: EnglishUnitQuestTarget,
        title: String
    ) async {
        leaveRound()
        let openingID = roundID
        isFixedActivitySession = true
        activeQuestRequest = QuestRequest(
            bookId: bookId,
            bookCode: bookCode,
            bookTitle: bookTitle,
            unitTag: unitTag,
            target: target,
            title: title
        )
        isChallengeMode = false
        bossWordIds = []
        comboBonusTriggered = false
        activeQuestTarget = target
        activeKind = kind
        customSessionTitle = title
        backendReviewPlanId = nil
        source = .wordbook(bookId: bookId, bookCode: bookCode, title: bookTitle, unitTag: unitTag)

        phase = .loading
        let cards = await fetchWordbookCards(bookId: bookId, unitTag: unitTag)
        guard openingID == roundID else { return }
        if cards.isEmpty {
            availableTargetCount = 0
            excludedThreeSkillsCount = 0
            phase = .empty("该单元暂无词条，请换一个单元试试。")
            return
        }
        let eligible = EnglishTrainingEngine.filterCards(cards, for: kind)
        availableTargetCount = eligible.count
        excludedThreeSkillsCount = max(0, cards.count - eligible.count)
        if eligible.isEmpty {
            phase = .empty("该单元目前均为三会词，\(kind.title)仅针对四会词。")
            return
        }
        let cap = target.stage == 2 ? 8 : 10
        let picked = Array(eligible.shuffled().prefix(min(cap, eligible.count)))
        startRound(with: picked, pool: mergePool(primary: cards + study.words.map(\.asTrainingCard)))
    }

    var currentCardIsBoss: Bool {
        guard isChallengeMode, let card = currentCard else { return false }
        return bossWordIds.contains(card.id)
    }

    var defeatedBossCount: Int {
        guard isChallengeMode, !bossWordIds.isEmpty else { return 0 }
        let wrongSet = Set(wrongCardIds)
        return queue.filter { bossWordIds.contains($0.id) && !wrongSet.contains($0.id) }.count
    }

    func restartRound() async {
        if let request, request.cards.isEmpty {
            openActivity(kind: activeKind, sessionKind: request.sessionKind, wordIds: request.wordIds,
                         title: customSessionTitle ?? activeKind.title, sessionDay: backendSessionDay,
                         planContext: backendPlanContext, reviewPlanId: backendReviewPlanId,
                         scope: request.scope, promptMode: request.promptMode)
        } else if let quest = activeQuestRequest {
            await openQuestStage(
                kind: activeKind,
                bookId: quest.bookId,
                bookCode: quest.bookCode,
                bookTitle: quest.bookTitle,
                unitTag: quest.unitTag,
                target: quest.target,
                title: quest.title
            )
        } else if let explicit = explicitTargetCards, !explicit.isEmpty {
            await open(
                kind: activeKind,
                explicitCards: explicit,
                reviewPlanId: backendReviewPlanId,
                title: customSessionTitle,
                planContext: backendPlanContext,
                sessionDay: backendSessionDay,
                respectRoundSize: roundSize > 0
            )
        } else if isChallengeMode {
            await openChallenge(kind: activeKind)
        } else {
            await open(kind: activeKind, reviewPlanId: backendReviewPlanId, title: customSessionTitle)
        }
    }

    func practiceWrongCards(_ wrongCards: [EnglishTrainingWordCard]) async {
        guard !wrongCards.isEmpty else {
            await restartRound()
            return
        }
        await open(
            kind: activeKind,
            explicitCards: wrongCards,
            title: "\(activeKind.title) · 错词强化"
        )
    }

    func changeSource(_ nextSource: EnglishTrainingSource) async {
        source = nextSource
        customSessionTitle = nil
        backendReviewPlanId = nil
        if isChallengeMode {
            await openChallenge(kind: activeKind)
        } else {
            await open(kind: activeKind)
        }
    }

    func changeRoundSize(_ nextSize: Int) async {
        guard !isFixedActivitySession, !isChallengeMode else { return }
        roundSize = nextSize
        if let explicit = explicitTargetCards, !explicit.isEmpty {
            await open(
                kind: activeKind,
                explicitCards: explicit,
                reviewPlanId: backendReviewPlanId,
                title: customSessionTitle,
                planContext: backendPlanContext,
                sessionDay: backendSessionDay,
                respectRoundSize: true
            )
            return
        }
        await open(kind: activeKind)
    }

    private func startRound(with targets: [EnglishTrainingWordCard], pool: [EnglishTrainingWordCard]) {
        var seen = Set<String>()
        let cards = Array(targets.filter { seen.insert($0.normalizedWord).inserted }.prefix(200))
        let prompt = activeKind == .listenToZh || activeKind == .listenToEn ? "en" : "zh"
        createRound(RoundRequest(id: roundID, sessionKind: activeKind.rawValue, wordIds: cards.map(\.id),
                                 cards: cards, pool: pool, scope: nil, promptMode: prompt))
    }

    func retryCreation() {
        guard case .creationFailed = phase, let request else { return }
        createRound(request)
    }

    private func createRound(_ request: RoundRequest) {
        self.request = request
        phase = .loading
        let owner = ownerKey
        backendCreateTask = Task { @MainActor [weak self] in
            guard let self, self.roundID == request.id, !Task.isCancelled else { return }
            do {
                let response = try await self.pairing.createEnglishSession(
                    kind: request.sessionKind, reviewPlanId: self.backendReviewPlanId,
                    promptMode: request.promptMode, wordIds: request.wordIds, scope: request.scope,
                    sessionDay: self.backendSessionDay, planContext: self.backendPlanContext,
                    clientSessionId: request.id.uuidString
                )
                guard self.roundID == request.id, self.ownerKey == owner, !Task.isCancelled else { return }
                let words = try response.verifiedWords(requested: request.wordIds, cards: request.cards)
                let cards = words.map(\.asTrainingCard)
                guard response.session.kind == request.sessionKind, response.session.status == "in_progress",
                      EnglishTrainingEngine.filterCards(cards, for: self.activeKind).count == cards.count else {
                    throw PlatformPairingError.rejected(code: "ENGLISH_SESSION_MISMATCH", message: "本轮题型已变化，请刷新后重试。")
                }
                if self.activeKind.isChoiceMode && self.activeKind != .listenToEn,
                   let missing = cards.first(where: { $0.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    self.phase = .creationFailed("「\(missing.word)」缺少中文释义。请在词库补充后重开，本项进度已保留。")
                    return
                }
                let bosses = Set(request.cards.filter { self.bossWordIds.contains($0.id) }.map(\.normalizedWord))
                self.bossWordIds = Set(cards.filter { bosses.contains($0.normalizedWord) }.map(\.id))
                if request.cards.isEmpty {
                    self.availableTargetCount = cards.count
                }
                self.backendSessionId = response.session.id
                self.activateRound(with: cards, pool: self.mergePool(primary: cards + request.pool))
            } catch {
                guard self.roundID == request.id, self.ownerKey == owner, !Task.isCancelled else { return }
                self.phase = .creationFailed(error.localizedDescription)
            }
        }
    }

    private func activateRound(with targets: [EnglishTrainingWordCard], pool: [EnglishTrainingWordCard]) {
        queue = targets
        poolCards = pool
        comboBonusTriggered = false
        currentIndex = 0
        currentStreak = 0
        maxStreak = 0
        correctCount = 0
        wrongCardIds = []
        submittedItems = []
        roundStartedAt = Date()
        elapsedSeconds = 0
        lastRoundComparison = nil
        lastRoundRecentDurations = []

        if activeKind.isChoiceMode {
            choiceQuestions = EnglishTrainingEngine.buildChoiceQuestions(
                targets: targets,
                pool: pool,
                optionCount: request?.sessionKind.hasPrefix("quick_") == true ? 3 : 4
            )
        } else {
            choiceQuestions = []
        }

        speedFlaggedIds = []
        speedPeekRevealed = false
        speedIsPlaying = false
        phase = .active
        startRoundTimer()
        prepareCurrentItem()
    }

    private func prepareCurrentItem() {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        cancelSpeechRecording()
        study.stopSpeech()

        // Reset per-question states
        selfCheckRevealed = false
        selfCheckMarkedUnknown = false
        speedPeekRevealed = false
        selectedChoiceOptionId = nil
        spellTyped = ""
        spellHintUsed = false
        spellEvaluation = nil
        placedTileIds = []
        chunkResult = nil
        clozeAnswers = [:]
        clozeActiveBlankOrder = 0
        clozeHintUsed = false
        clozeResult = nil
        lastTranscript = ""
        speakResult = nil
        speakFeedbackMessage = ""
        speakMicUnavailable = false
        speakAttemptCount = 0
        speakFailCount = 0
        speakFailedTranscripts = []
        speakGuidanceExpanded = false

        guard let card = currentCard else { return }

        switch activeKind {
        case .selfCheck:
            if autoPlayAudio { study.speakWord(card.word) }
        case .speedListen:
            break
        case .enToZh:
            if autoPlayAudio { study.speakWord(card.word) }
        case .zhToEn:
            break // Don't spoil English spelling via audio before choosing
        case .listenToZh, .listenToEn:
            study.speakWord(card.word)
        case .spellFull:
            if autoPlayAudio { study.speakWord(card.word) }
        case .spellChunks:
            chunkPuzzle = EnglishTrainingEngine.buildChunkPuzzle(for: card)
            if autoPlayAudio { study.speakWord(card.word) }
        case .spellCloze:
            clozeSlots = EnglishTrainingEngine.buildClozeSlots(for: card.word)
            clozeActiveBlankOrder = 0
            if autoPlayAudio { study.speakWord(card.word) }
        case .speakCloze:
            speakingPrompt = EnglishTrainingEngine.buildSpeakingClozePrompt(for: card)
        }
    }

    // MARK: - Word Source Resolution

    private func loadCardsForCurrentSource() async -> (targets: [EnglishTrainingWordCard], pool: [EnglishTrainingWordCard]) {
        await loadCards(for: source)
    }

    private func loadCards(for targetSource: EnglishTrainingSource) async -> (targets: [EnglishTrainingWordCard], pool: [EnglishTrainingWordCard]) {
        let personalCards = study.words.map(\.asTrainingCard)

        switch targetSource {
        case .smartDue:
            if personalCards.count >= 5 {
                let prioritized = personalCards.sorted { lhs, rhs in
                    let lr = statusPriority(lhs.status)
                    let rr = statusPriority(rhs.status)
                    if lr != rr { return lr < rr }
                    let lm = lhs.wrongCount + (localMistakeCounts[lhs.normalizedWord.lowercased()] ?? 0)
                    let rm = rhs.wrongCount + (localMistakeCounts[rhs.normalizedWord.lowercased()] ?? 0)
                    return lm > rm
                }
                return (prioritized, mergePool(primary: prioritized))
            }
            // When personal pool is empty or too small (<5 words, e.g. only 1 word in today's dictation),
            // keep personal words first and top up from the first textbook wordbook so kids never get stuck on 1 word.
            var combined = personalCards.sorted { lhs, rhs in
                let lr = statusPriority(lhs.status)
                let rr = statusPriority(rhs.status)
                if lr != rr { return lr < rr }
                let lm = lhs.wrongCount + (localMistakeCounts[lhs.normalizedWord.lowercased()] ?? 0)
                let rm = rhs.wrongCount + (localMistakeCounts[rhs.normalizedWord.lowercased()] ?? 0)
                return lm > rm
            }
            if let firstBook = study.wordbooks.first {
                let bookCards = await fetchWordbookCards(bookId: firstBook.id, unitTag: "")
                let seen = Set(combined.map { $0.normalizedWord.lowercased() })
                combined.append(contentsOf: bookCards.filter { !seen.contains($0.normalizedWord.lowercased()) })
            }
            return (combined, mergePool(primary: combined))

        case .wrongOnly:
            let wrong = study.mistakeWords.map(\.asTrainingCard)
            return (wrong, mergePool(primary: wrong + personalCards))

        case .lookup:
            let lookup = study.words.filter { $0.sourceType == "lookup" }.map(\.asTrainingCard)
            return (lookup, mergePool(primary: lookup + personalCards))

        case let .wordbook(bookId, _, _, unitTag):
            let bookCards = await fetchWordbookCards(bookId: bookId, unitTag: unitTag)
            return (bookCards, mergePool(primary: bookCards + personalCards))

        case let .merged(sources):
            var seen = Set<String>()
            var combined: [EnglishTrainingWordCard] = []
            for sub in sources {
                let resolved = await loadCards(for: sub)
                for card in resolved.targets {
                    let key = card.normalizedWord.lowercased()
                    if seen.insert(key).inserted {
                        combined.append(card)
                    }
                }
            }
            return (combined, mergePool(primary: combined + personalCards))
        }
    }

    private func fetchWordbookCards(bookId: String, unitTag: String) async -> [EnglishTrainingWordCard] {
        let owner = ownerKey
        let cacheKey = "\(bookId)|\(unitTag)"
        if let hit = cachedBookEntries[cacheKey],
           !hit.cards.isEmpty,
           Date().timeIntervalSince(hit.fetchedAt) < Self.bookCacheTTL {
            return hit.cards
        }
        do {
            let pageSize = 200
            let maxFetch = 2000
            var offset = 0
            var collected: [EnglishTrainingWordCard] = []
            var seenNorms: Set<String> = []
            while offset < maxFetch {
                let res = try await pairing.fetchEnglishWordbookEntries(
                    bookId: bookId,
                    unit: unitTag,
                    query: "",
                    limit: pageSize,
                    offset: offset
                )
                for entry in res.entries {
                    let card = entry.asWordItem.asTrainingCard
                    if seenNorms.insert(card.normalizedWord).inserted {
                        collected.append(card)
                    }
                }
                offset += res.entries.count
                if res.entries.isEmpty || offset >= res.total {
                    break
                }
            }
            guard ownerKey == owner else { return [] }
            cachedBookEntries[cacheKey] = (fetchedAt: Date(), cards: collected)
            return collected
        } catch {
            if ownerKey == owner { study.showBanner("加载所选词书失败，请重试。") }
            return []
        }
    }

    private func mergePool(primary: [EnglishTrainingWordCard]) -> [EnglishTrainingWordCard] {
        var seen: Set<String> = []
        var merged: [EnglishTrainingWordCard] = []
        for card in primary + study.words.map(\.asTrainingCard) + study.catalogWords.map(\.asTrainingCard) {
            if seen.insert(card.normalizedWord).inserted {
                merged.append(card)
            }
        }
        return merged
    }

    private func pickCardsForRound(from targets: [EnglishTrainingWordCard], limit: Int) -> [EnglishTrainingWordCard] {
        guard targets.count > limit else {
            return activeKind == .speedListen ? targets : targets.shuffled()
        }
        // Keep wrong/learning priority in the front half, then shuffle for variety
        if source == .smartDue {
            let urgent = targets.filter { $0.status == "wrong" || $0.status == "learning" }
            let rest = targets.filter { $0.status != "wrong" && $0.status != "learning" }.shuffled()
            let combined = Array((urgent.shuffled() + rest).prefix(limit))
            return activeKind == .speedListen ? combined : combined.shuffled()
        }
        return Array(targets.shuffled().prefix(limit))
    }

    private func statusPriority(_ status: String) -> Int {
        switch status {
        case "wrong": return 0
        case "learning": return 1
        case "new": return 2
        default: return 3
        }
    }

    // MARK: - Recording Outcomes & Round Progression

    private func recordOutcome(card: EnglishTrainingWordCard, isCorrect: Bool, selectedOption: String? = nil) {
        // Retrying a miss is practice. Keep the first attempt as the single graded answer.
        guard submittedItems.last?.wordId != card.id else { return }
        let attempts: Int? = (activeKind == .speakCloze && speakAttemptCount > 0) ? speakAttemptCount : nil
        let failed: [String]? = (activeKind == .speakCloze && !speakFailedTranscripts.isEmpty) ? speakFailedTranscripts : nil
        submittedItems.append(
            EnglishSessionSubmitItem(
                wordId: card.id,
                result: isCorrect ? "correct" : "wrong",
                selectedOption: selectedOption,
                attempts: attempts,
                failedTranscripts: failed
            )
        )
        if isCorrect {
            correctCount += 1
            currentStreak += 1
            if currentStreak > maxStreak { maxStreak = currentStreak }
            if currentStreak == 5 && !comboBonusTriggered {
                comboBonusTriggered = true
            }
            comboPulseId += 1
            if soundEffectsEnabled {
                EnglishTrainingSoundFX.shared.playCorrect(streak: currentStreak)
            }
        } else {
            currentStreak = 0
            wrongShakeId += 1
            if !wrongCardIds.contains(card.id) {
                wrongCardIds.append(card.id)
            }
            recordLocalMistake(for: card)
            if soundEffectsEnabled {
                EnglishTrainingSoundFX.shared.playWrong()
            }
        }
    }

    func advanceToNext() {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = nil
        guard phase == .active else { return }
        guard activeKind == .speedListen || submittedItems.last?.wordId == currentCard?.id else { return }
        if currentIndex < queue.count - 1 {
            currentIndex += 1
            prepareCurrentItem()
        } else {
            finishRound()
        }
    }

    private func scheduleAutoAdvance(delayMs: Int) {
        autoAdvanceTask?.cancel()
        autoAdvanceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self, self.phase == .active else { return }
            self.advanceToNext()
        }
    }

    func finishRound() {
        guard phase == .active, let sessionID = backendSessionId, !queue.isEmpty else { return }
        stopAllActivity()
        let duration = max(1, Int(Date().timeIntervalSince(roundStartedAt)))
        elapsedSeconds = duration

        // Speed listen builds outcomes from flagged words
        if activeKind == .speedListen && submittedItems.isEmpty {
            var corr = 0
            var wrongIds: [String] = []
            for card in queue {
                let flagged = speedFlaggedIds.contains(card.id)
                submittedItems.append(
                    EnglishSessionSubmitItem(wordId: card.id, result: flagged ? "wrong" : "correct")
                )
                if flagged {
                    wrongIds.append(card.id)
                } else {
                    corr += 1
                }
            }
            correctCount = corr
            wrongCardIds = wrongIds
            maxStreak = max(maxStreak, corr)
        }

        guard submittedItems.map(\.wordId) == queue.map(\.id) else {
            study.showBanner("本轮仍有未完成的题，请继续作答。")
            return
        }
        let wrongSet = Set(wrongCardIds)
        let wrongCards = queue.filter { wrongSet.contains($0.id) }
        let summary = EnglishTrainingEngine.makeSummary(
            kind: activeKind,
            total: queue.count,
            correct: correctCount,
            maxStreak: maxStreak,
            durationSec: duration,
            wrongCards: wrongCards
        )
        study.recordActiveStudyActivityCompleted(wordIds: queue.map(\.id))
        phase = .completed(summary)
        recordAndCompareRoundTiming(
            kind: activeKind,
            total: queue.count,
            correct: correctCount,
            durationSec: duration
        )
        incrementLocalDailyCount(for: activeKind)
        pending.append(Submission(
            sessionID: sessionID, items: submittedItems, duration: duration, maxStreak: maxStreak,
            refreshHomework: backendPlanContext != nil || backendReviewPlanId != nil, quest: activeQuestTarget
        ))
        activeQuestTarget = nil
        savePending()
        if soundEffectsEnabled {
            EnglishTrainingSoundFX.shared.playVictory()
        }
        syncPending()
    }

    // MARK: - 1. 单词自检 (Self Check)

    func selfCheckKnow() {
        guard activeKind == .selfCheck, phase == .active, let card = currentCard else { return }
        recordOutcome(card: card, isCorrect: true)
        advanceToNext()
    }

    func selfCheckDontKnow() {
        guard activeKind == .selfCheck, phase == .active, let card = currentCard else { return }
        if !selfCheckRevealed {
            selfCheckRevealed = true
            selfCheckMarkedUnknown = true
            recordOutcome(card: card, isCorrect: false)
            study.speakWord(card.word)
        } else {
            recordOutcome(card: card, isCorrect: false)
            advanceToNext()
        }
    }

    func selfCheckSpaceAction() {
        guard activeKind == .selfCheck, phase == .active, let card = currentCard else { return }
        if !selfCheckRevealed {
            selfCheckRevealed = true
            if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
            study.speakWord(card.word)
        } else {
            // If child peeked via Space without hitting "不认识", count as reviewed & advance
            if !selfCheckMarkedUnknown {
                recordOutcome(card: card, isCorrect: true)
            }
            advanceToNext()
        }
    }

    // MARK: - 2. 单词速听 (Speed Listen)

    func toggleSpeedPlay() {
        guard activeKind == .speedListen, phase == .active, !queue.isEmpty else { return }
        if speedIsPlaying {
            pauseSpeedListen()
        } else {
            startSpeedListenLoop()
        }
    }

    func pauseSpeedListen() {
        speedIsPlaying = false
        speedLoopTask?.cancel()
        speedLoopTask = nil
        study.stopSpeech()
    }

    func stepSpeedListen(delta: Int) {
        guard activeKind == .speedListen, phase == .active, !queue.isEmpty else { return }
        let wasPlaying = speedIsPlaying
        pauseSpeedListen()
        let next = max(0, min(queue.count - 1, currentIndex + delta))
        currentIndex = next
        speedPeekRevealed = false
        if wasPlaying {
            startSpeedListenLoop()
        } else if let card = currentCard {
            study.speakWord(card.word, rate: speedRate)
        }
    }

    func toggleSpeedBlindMode() {
        speedBlindMode.toggle()
        speedPeekRevealed = false
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
    }

    func toggleSpeedFlagCurrent() {
        guard let card = currentCard else { return }
        if speedFlaggedIds.contains(card.id) {
            speedFlaggedIds.remove(card.id)
        } else {
            speedFlaggedIds.insert(card.id)
        }
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
    }

    private func startSpeedListenLoop() {
        speedLoopTask?.cancel()
        speedIsPlaying = true
        speedLoopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.speedIsPlaying && self.phase == .active {
                guard let card = self.currentCard else { break }
                await self.study.speakWordAndWait(card.word, rate: self.speedRate, repeats: self.speedEnRepeats)
                if Task.isCancelled || !self.speedIsPlaying { break }

                try? await Task.sleep(for: .milliseconds(650))
                if Task.isCancelled || !self.speedIsPlaying { break }

                if self.speedSpeakZh && !card.zhSummary.isEmpty {
                    await self.study.speakChineseAndWait(card.zhSummary)
                    if Task.isCancelled || !self.speedIsPlaying { break }
                }

                try? await Task.sleep(for: .milliseconds(850))
                if Task.isCancelled || !self.speedIsPlaying { break }

                if self.currentIndex < self.queue.count - 1 {
                    self.currentIndex += 1
                    self.speedPeekRevealed = false
                } else {
                    self.finishRound()
                    break
                }
            }
        }
    }

    // MARK: - 3/4/5. 四选一专项 (enToZh / zhToEn / listenToZh)

    func selectChoice(option: EnglishTrainingChoiceOption) {
        guard activeKind.isChoiceMode,
              phase == .active,
              selectedChoiceOptionId == nil,
              let question = currentChoiceQuestion else { return }

        selectedChoiceOptionId = option.id
        recordOutcome(card: question.card, isCorrect: option.isCorrect, selectedOption: option.wordId)

        if activeKind == .zhToEn || !option.isCorrect {
            study.speakWord(question.card.word)
        }

        if option.isCorrect {
            scheduleAutoAdvance(delayMs: activeKind == .zhToEn ? 850 : 620)
        }
    }

    func selectChoiceByNumber(_ oneBasedIndex: Int) {
        guard let question = currentChoiceQuestion else { return }
        let idx = oneBasedIndex - 1
        guard idx >= 0, idx < question.options.count else { return }
        selectChoice(option: question.options[idx])
    }

    // MARK: - 6. 单词拼写 (Full Spelling)

    func appendSpellCharacter(_ ch: Character) {
        guard activeKind == .spellFull, phase == .active, spellEvaluation == nil, let card = currentCard else { return }
        let maxLen = card.word.trimmingCharacters(in: .whitespacesAndNewlines).count
        guard spellTyped.count < maxLen else { return }
        spellTyped.append(ch)
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
    }

    func deleteSpellCharacter() {
        guard activeKind == .spellFull, phase == .active, spellEvaluation == nil else { return }
        guard !spellTyped.isEmpty else { return }
        spellTyped.removeLast()
    }

    func revealSpellHintLetter() {
        guard activeKind == .spellFull, phase == .active, spellEvaluation == nil, let card = currentCard else { return }
        let targetChars = Array(card.word.trimmingCharacters(in: .whitespacesAndNewlines))
        let typedChars = Array(spellTyped)

        // Find first position where typed differs or hasn't reached yet
        var prefixLen = 0
        while prefixLen < typedChars.count && prefixLen < targetChars.count {
            if String(typedChars[prefixLen]).caseInsensitiveCompare(String(targetChars[prefixLen])) != .orderedSame {
                break
            }
            prefixLen += 1
        }
        guard prefixLen < targetChars.count else { return }
        spellTyped = String(targetChars[0...prefixLen])
        spellHintUsed = true
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
    }

    func submitOrAdvanceSpellFull() {
        guard activeKind == .spellFull, phase == .active, let card = currentCard else { return }
        if spellEvaluation != nil {
            advanceToNext()
            return
        }
        guard !spellTyped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let eval = EnglishTrainingEngine.evaluateSpelling(expected: card.word, typed: spellTyped)
        spellEvaluation = eval
        let passed = eval.isExactMatch && !spellHintUsed
        recordOutcome(card: card, isCorrect: passed, selectedOption: eval.typedWord)
        study.speakWord(card.word)
        if eval.isExactMatch {
            scheduleAutoAdvance(delayMs: 760)
        }
    }

    func retryCurrentSpellFull() {
        guard activeKind == .spellFull, phase == .active, let card = currentCard else { return }
        autoAdvanceTask?.cancel()
        spellTyped = ""
        spellEvaluation = nil
        study.speakWord(card.word)
    }

    // MARK: - 7. 组合拼写 (Chunk Assembly)

    func tapChunkTile(id tileId: Int) {
        guard activeKind == .spellChunks,
              phase == .active,
              chunkResult == nil,
              let puzzle = chunkPuzzle,
              let card = currentCard else { return }

        if let existingIdx = placedTileIds.firstIndex(of: tileId) {
            placedTileIds.remove(at: existingIdx)
            if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
            return
        }

        placedTileIds.append(tileId)
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }

        if placedTileIds.count == puzzle.shuffledTiles.count {
            let built = placedTileIds.compactMap { tid in
                puzzle.shuffledTiles.first(where: { $0.id == tid })?.text
            }.joined()
            let target = puzzle.targetChunks.joined()
            let isRight = built.caseInsensitiveCompare(target) == .orderedSame
            chunkResult = isRight
            recordOutcome(card: card, isCorrect: isRight, selectedOption: built)
            study.speakWord(card.word)
            if isRight {
                scheduleAutoAdvance(delayMs: 720)
            }
        }
    }

    func tapChunkByNumber(_ oneBasedIndex: Int) {
        guard let puzzle = chunkPuzzle else { return }
        let idx = oneBasedIndex - 1
        guard idx >= 0, idx < puzzle.shuffledTiles.count else { return }
        let tile = puzzle.shuffledTiles[idx]
        guard !placedTileIds.contains(tile.id) else { return }
        tapChunkTile(id: tile.id)
    }

    func undoLastChunkTile() {
        guard activeKind == .spellChunks, phase == .active, chunkResult == nil else { return }
        guard !placedTileIds.isEmpty else { return }
        placedTileIds.removeLast()
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }
    }

    // MARK: - 8. 填空拼写 (Cloze Spelling)

    private var clozeBlankCount: Int {
        clozeSlots.filter(\.isBlank).count
    }

    func inputClozeCharacter(_ ch: Character) {
        guard activeKind == .spellCloze,
              phase == .active,
              clozeResult == nil,
              let card = currentCard else { return }
        let totalBlanks = clozeBlankCount
        guard totalBlanks > 0 else { return }

        let targetBlank = min(max(0, clozeActiveBlankOrder), totalBlanks - 1)
        clozeAnswers[targetBlank] = ch
        if soundEffectsEnabled { EnglishTrainingSoundFX.shared.playTileTap() }

        if let nextEmpty = (0..<totalBlanks).first(where: { clozeAnswers[$0] == nil }) {
            clozeActiveBlankOrder = nextEmpty
        } else {
            evaluateClozeSpelling(card: card)
        }
    }

    func deleteClozeCharacter() {
        guard activeKind == .spellCloze, phase == .active, clozeResult == nil else { return }
        let totalBlanks = clozeBlankCount
        guard totalBlanks > 0 else { return }
        if clozeAnswers[clozeActiveBlankOrder] != nil {
            clozeAnswers[clozeActiveBlankOrder] = nil
        } else if clozeActiveBlankOrder > 0 {
            clozeActiveBlankOrder -= 1
            clozeAnswers[clozeActiveBlankOrder] = nil
        }
    }

    func revealClozeHint() {
        guard activeKind == .spellCloze, phase == .active, clozeResult == nil, let card = currentCard else { return }
        guard let slot = clozeSlots.first(where: { $0.blankOrder == clozeActiveBlankOrder }) else { return }
        clozeHintUsed = true
        inputClozeCharacter(slot.expected)
        _ = card
    }

    func submitOrAdvanceCloze() {
        guard activeKind == .spellCloze, phase == .active, let card = currentCard else { return }
        if clozeResult != nil {
            advanceToNext()
            return
        }
        evaluateClozeSpelling(card: card)
    }

    private func evaluateClozeSpelling(card: EnglishTrainingWordCard) {
        let blanks = clozeSlots.filter(\.isBlank)
        let allExact = blanks.allSatisfy { slot in
            guard let order = slot.blankOrder, let typed = clozeAnswers[order] else { return false }
            return String(typed).caseInsensitiveCompare(String(slot.expected)) == .orderedSame
        }
        clozeResult = allExact
        recordOutcome(card: card, isCorrect: allExact && !clozeHintUsed)
        study.speakWord(card.word)
        if allExact {
            scheduleAutoAdvance(delayMs: 740)
        }
    }

    // MARK: - 9. 读词填空 (Speak Cloze via HanziAudioCapture + Local Qwen3-ASR)

    func toggleSpeakingRecording() {
        if isRecordingSpeech {
            stopSpeakingRecording()
        } else {
            startSpeakingRecording()
        }
    }

    func startSpeakingRecording() {
        guard activeKind == .speakCloze,
              phase == .active,
              !isRecordingSpeech,
              !isTranscribingSpeech,
              speakResult != true else { return }

        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .englishStudy) else {
            speakFeedbackMessage = "麦克风正被占用，稍等一下再读哦"
            return
        }
        audioLockToken = lockToken
        let sid = UUID()
        voiceSessionId = sid
        speechStopRequestedBeforeStart = false
        study.stopSpeech()
        XiaoyaVoicePlayer.shared.stop()
        speakResult = nil
        speakFeedbackMessage = "正在倾听，请大声读出这个单词…"
        voiceLevel = 0.08

        Task { @MainActor [weak self] in
            guard let self, self.voiceSessionId == sid, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceSessionId == sid, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.releaseVoiceLock()
                    self.speakMicUnavailable = true
                    self.speakFeedbackMessage = "未授权麦克风，可点「听示范」跟读后点「我已读准」"
                    return
                }
            } else if status != .authorized {
                self.releaseVoiceLock()
                self.speakMicUnavailable = true
                self.speakFeedbackMessage = "请在系统设置允许麦克风，或跟读后点「我已读准」"
                return
            }

            guard self.voiceSessionId == sid, !self.speechStopRequestedBeforeStart else {
                self.releaseVoiceLock()
                return
            }
            do {
                let capture = try HanziAudioCapture()
                self.speechCapture = capture
                self.isRecordingSpeech = true
                try capture.start(onLevel: { [weak self] level in
                    self?.voiceLevel = level
                }) { [weak self] result in
                    self?.handleSpeechCaptureFinished(result, sessionId: sid)
                }
            } catch {
                self.releaseVoiceLock()
                self.speakMicUnavailable = true
                self.speakFeedbackMessage = "麦克风暂不可用，可点「听示范」跟读后点「我已读准」"
            }
        }
    }

    func stopSpeakingRecording() {
        if isRecordingSpeech {
            speechCapture?.stop()
        } else if voiceSessionId != nil {
            speechStopRequestedBeforeStart = true
            cancelSpeechRecording()
            speakFeedbackMessage = "按住空格稍微久一点再松开哦"
        }
    }

    func markSpeakClozeSelfPassed() {
        guard activeKind == .speakCloze, phase == .active, let card = currentCard else { return }
        guard speakResult != true else {
            advanceToNext()
            return
        }
        cancelSpeechRecording()
        speakResult = true
        speakFeedbackMessage = "已确认读准！标准发音再巩固一遍"
        recordOutcome(card: card, isCorrect: true, selectedOption: "self_confirmed")
        study.speakWord(card.word)
        scheduleAutoAdvance(delayMs: 1_050)
    }

    func skipSpeakClozeWord() {
        guard activeKind == .speakCloze, phase == .active, let card = currentCard else { return }
        cancelSpeechRecording()
        if speakResult != true {
            recordOutcome(card: card, isCorrect: false, selectedOption: "skipped")
        }
        advanceToNext()
    }

    private func handleSpeechCaptureFinished(_ result: Result<Data, HanziAudioCapture.Failure>, sessionId: UUID) {
        guard voiceSessionId == sessionId else { return }
        isRecordingSpeech = false
        speechCapture = nil
        voiceLevel = 0
        releaseVoiceLock()

        guard case let .success(wavData) = result, wavData.count > 2_400 else {
            speakFeedbackMessage = "声音太短啦，按住空格大声读一遍试试"
            return
        }
        guard let card = currentCard else { return }

        isTranscribingSpeech = true
        speakFeedbackMessage = "正在听辨你的发音…"
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isTranscribingSpeech = false }
            do {
                let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData, language: "en")
                guard self.phase == .active, self.currentCard?.id == card.id else { return }
                let text = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.speakAttemptCount += 1
                self.lastTranscript = text
                let matchedTarget = self.speakingPrompt?.matchedTargetInSentence ?? card.word
                let isMatch = EnglishTrainingEngine.matchesSpokenAnswer(transcript: text, expectedWord: card.word)
                    || EnglishTrainingEngine.matchesSpokenAnswer(transcript: text, expectedWord: matchedTarget)

                if isMatch {
                    self.speakResult = true
                    self.speakGuidanceExpanded = false
                    self.speakFeedbackMessage = "读得太棒啦！「\(card.word)」"
                    self.recordOutcome(card: card, isCorrect: true, selectedOption: text)
                    self.study.speakWord(card.word)
                    self.scheduleAutoAdvance(delayMs: 1_150)
                } else {
                    self.speakResult = false
                    self.speakFailCount += 1
                    if !text.isEmpty && self.speakFailedTranscripts.count < 5 && self.speakFailedTranscripts.last != text {
                        self.speakFailedTranscripts.append(text)
                    }
                    if self.speakFailCount >= 3 {
                        let justUnlocked = !self.speakGuidanceExpanded
                        self.speakGuidanceExpanded = true
                        if text.isEmpty {
                            self.speakFeedbackMessage = "没关系，先跟着下面的拆音慢读一遍，再试或点「我已读准」"
                        } else {
                            self.speakFeedbackMessage = "刚才听到「\(text)」。没关系，跟着下面拆音慢读一遍！"
                        }
                        if justUnlocked {
                            self.study.speakWord(card.word, rate: 0.68)
                        }
                    } else if text.isEmpty {
                        self.speakFeedbackMessage = "没有听清，靠近麦克风再大声读一遍吧"
                    } else {
                        self.speakFeedbackMessage = "听到「\(text)」，再试一遍（R 听示范 · S 慢速）"
                    }
                    self.wrongShakeId += 1
                    if self.soundEffectsEnabled { EnglishTrainingSoundFX.shared.playWrong() }
                }
            } catch {
                self.speakFeedbackMessage = "语音识别刚才开小差了，可再按 Space 重试，或按 S 跟读后按 K 通过"
            }
        }
    }

    private func cancelSpeechRecording() {
        voiceSessionId = nil
        isRecordingSpeech = false
        isTranscribingSpeech = false
        voiceLevel = 0
        if let capture = speechCapture {
            speechCapture = nil
            capture.stop()
        }
        releaseVoiceLock()
    }

    private func releaseVoiceLock() {
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    private nonisolated static func requestMicAccessNonisolated() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    // MARK: - Audio Replay Helpers

    func replayCurrentAudio(slow: Bool = false) {
        guard let card = currentCard else { return }
        if slow {
            study.speakWord(card.word, rate: 0.68)
        } else {
            study.speakWord(card.word)
        }
    }

    func replayCurrentSentenceOrWord() {
        guard let card = currentCard else { return }
        if speakingPrompt?.hasSentenceCloze == true && !card.exampleEn.isEmpty {
            study.speakSentence(card.exampleEn)
        } else {
            study.speakWord(card.word)
        }
    }

    // MARK: - Unified Keyboard Dispatcher (Safe for Typing & Non-Typing Modes)

    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard phase == .active else {
            // On summary screen, Enter / Space advances to next today activity (or restarts round)
            if case .completed = phase, event.keyCode == 36 || event.keyCode == 49 {
                let now = Date()
                guard now.timeIntervalSince(lastKeyActionAt) >= 0.35 else { return true }
                lastKeyActionAt = now
                if study.activeStudyActivity != nil {
                    if let next = study.nextTodayStudyActivityAfterCurrent {
                        Task { await study.startStudyActivity(next) }
                    } else {
                        study.screen = .today
                    }
                } else {
                    Task { await restartRound() }
                }
                return true
            }
            return false
        }

        // Never hijack when user is actively typing in an NSTextView (e.g., lookup/search field)
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
            return false
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let keyCode = event.keyCode
        let lower = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Allow Cmd+R for audio replay everywhere (essential for typing modes!)
        if mods.contains(.command) {
            if lower == "r" {
                replayCurrentAudio(slow: false)
                return true
            }
            return false
        }
        if mods.contains(.control) || mods.contains(.option) {
            return false
        }

        // Escape is left to XiaoyaWindowManager
        if keyCode == 53 { return false }

        // Mode-specific keyboard handling
        switch activeKind {
        case .selfCheck:
            guard !event.isARepeat else { return true }
            if keyCode == 49 || keyCode == 36 { // Space / Return
                selfCheckSpaceAction()
                return true
            }
            if lower == "1" || keyCode == 124 { // 1 or Right Arrow
                selfCheckKnow()
                return true
            }
            if lower == "2" || keyCode == 123 { // 2 or Left Arrow
                selfCheckDontKnow()
                return true
            }
            if lower == "r" {
                replayCurrentAudio()
                return true
            }
            return false

        case .speedListen:
            guard !event.isARepeat else { return true }
            if keyCode == 49 { // Space
                toggleSpeedPlay()
                return true
            }
            if keyCode == 123 { // Left
                stepSpeedListen(delta: -1)
                return true
            }
            if keyCode == 124 { // Right
                stepSpeedListen(delta: 1)
                return true
            }
            if lower == "h" {
                toggleSpeedBlindMode()
                return true
            }
            if lower == "r" {
                replayCurrentAudio()
                return true
            }
            if lower == "s" {
                toggleSpeedFlagCurrent()
                return true
            }
            return false

        case .enToZh, .zhToEn, .listenToZh, .listenToEn:
            guard !event.isARepeat else { return true }
            if let num = Int(lower), (1...4).contains(num) {
                selectChoiceByNumber(num)
                return true
            }
            if keyCode == 49 || keyCode == 36 { // Space / Return
                if selectedChoiceOptionId != nil {
                    advanceToNext()
                    return true
                }
                if activeKind == .listenToZh || activeKind == .listenToEn {
                    replayCurrentAudio()
                    return true
                }
            }
            if lower == "r" {
                if activeKind != .zhToEn || selectedChoiceOptionId != nil {
                    replayCurrentAudio(slow: false)
                }
                return true
            }
            if lower == "s" && (activeKind == .listenToZh || activeKind == .listenToEn) {
                replayCurrentAudio(slow: true)
                return true
            }
            return false

        case .spellFull:
            if keyCode == 36 { // Return
                guard !event.isARepeat else { return true }
                if mods.contains(.shift) && spellEvaluation != nil {
                    retryCurrentSpellFull()
                } else {
                    submitOrAdvanceSpellFull()
                }
                return true
            }
            if keyCode == 51 { // Backspace
                deleteSpellCharacter()
                return true
            }
            if keyCode == 48 { // Tab -> hint 1 letter
                guard !event.isARepeat else { return true }
                revealSpellHintLetter()
                return true
            }
            if keyCode == 49 { // Space -> allow space inside phrase words, or advance after evaluated
                if spellEvaluation != nil {
                    guard !event.isARepeat else { return true }
                    advanceToNext()
                    return true
                }
                if let w = currentCard?.word, w.contains(" ") {
                    appendSpellCharacter(" ")
                    return true
                }
                return false
            }
            if lower.count == 1, let ch = lower.first, (ch.isASCII && (ch.isLetter || ch == "-" || ch == "'")) {
                appendSpellCharacter(ch)
                return true
            }
            return false

        case .spellChunks:
            guard !event.isARepeat else { return true }
            if let num = Int(lower), (1...9).contains(num) {
                tapChunkByNumber(num)
                return true
            }
            if keyCode == 51 { // Backspace
                undoLastChunkTile()
                return true
            }
            if keyCode == 49 || keyCode == 36 {
                if chunkResult != nil {
                    advanceToNext()
                    return true
                }
            }
            if lower == "r" {
                replayCurrentAudio()
                return true
            }
            return false

        case .spellCloze:
            if keyCode == 36 { // Return
                guard !event.isARepeat else { return true }
                submitOrAdvanceCloze()
                return true
            }
            if keyCode == 49 && clozeResult != nil {
                guard !event.isARepeat else { return true }
                advanceToNext()
                return true
            }
            if keyCode == 51 { // Backspace
                deleteClozeCharacter()
                return true
            }
            if keyCode == 48 { // Tab -> hint current blank
                guard !event.isARepeat else { return true }
                revealClozeHint()
                return true
            }
            if lower.count == 1, let ch = lower.first, ch.isASCII && ch.isLetter {
                inputClozeCharacter(ch)
                return true
            }
            return false

        case .speakCloze:
            if keyCode == 49 { // Hold Space to speak!
                if !event.isARepeat {
                    if speakResult == true {
                        advanceToNext()
                    } else {
                        startSpeakingRecording()
                    }
                }
                return true
            }
            guard !event.isARepeat else { return true }
            if keyCode == 36 { // Return
                if speakResult == true {
                    advanceToNext()
                    return true
                }
            }
            if lower == "r" {
                replayCurrentAudio()
                return true
            }
            if lower == "s" {
                replayCurrentAudio(slow: true)
                return true
            }
            if lower == "k" {
                markSpeakClozeSelfPassed()
                return true
            }
            return false
        }
    }

    func handleKeyUp(_ event: NSEvent) -> Bool {
        guard activeKind == .speakCloze, phase == .active else { return false }
        if event.keyCode == 49 && (isRecordingSpeech || voiceSessionId != nil) {
            stopSpeakingRecording()
            return true
        }
        return false
    }

    // MARK: - Frozen submissions, retried with the original session ID even after leaving the round

    private func savePending() {
        guard study.ownerKey != nil else { return }
        if pending.isEmpty {
            UserDefaults.standard.removeObject(forKey: pendingKey)
        } else if let encoded = try? JSONEncoder().encode(pending) {
            UserDefaults.standard.set(encoded, forKey: pendingKey)
        } else {
            syncError = "待同步记录暂时无法保存到本机，请在退出前重试。"
        }
    }

    func syncPending() {
        guard !syncing, !pending.isEmpty else { return }
        syncing = true
        syncError = nil
        let token = syncRequest
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.syncRequest == token { self.syncing = false } }
            var tried = Set<String>()
            while self.syncRequest == token, let item = self.pending.first(where: { !tried.contains($0.sessionID) }) {
                tried.insert(item.sessionID)
                do {
                    let response = try await self.pairing.submitEnglishSession(
                        sessionId: item.sessionID, items: item.items, durationSec: item.duration, maxStreak: item.maxStreak
                    )
                    guard self.syncRequest == token else { return }
                    let session = response.session
                    guard session.id == item.sessionID, session.status == "completed",
                          session.wordIds == item.items.map(\.wordId) else {
                        throw PlatformPairingError.rejected(code: "ENGLISH_SESSION_MISMATCH", message: "本轮回执词表不一致，请重试。")
                    }
                    if self.backendSessionId == session.id { self.lastReward = response.reward }
                    if let quest = item.quest, session.correctCount * 100 >= item.items.count * 60 {
                        self.study.recordQuestStageCleared(bookCode: quest.bookCode, unitTag: quest.unitTag, stage: quest.stage)
                    }
                    self.pending.removeAll { $0.sessionID == item.sessionID }
                    self.savePending()
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                    guard self.syncRequest == token else { return }
                    await self.study.refreshAll()
                    guard self.syncRequest == token else { return }
                    if item.refreshHomework {
                        await self.study.homework?.refresh()
                        if self.syncRequest == token, self.study.englishCalendar != nil {
                            await self.study.loadEnglishCalendar(startDay: self.study.calendarStartDay)
                        }
                    }
                } catch {
                    guard self.syncRequest == token else { return }
                    self.syncError = error.localizedDescription
                }
            }
        }
    }

    private func todayKeyPrefix() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "xiaoya.english.trainDaily.\(ownerKey).\(f.string(from: Date()))."
    }

    private func loadLocalDailyCounts() {
        let prefix = todayKeyPrefix()
        var map: [EnglishTrainingKind: Int] = [:]
        for kind in EnglishTrainingKind.allCases {
            map[kind] = UserDefaults.standard.integer(forKey: prefix + kind.rawValue)
        }
        localDailyCounts = map
    }

    private func incrementLocalDailyCount(for kind: EnglishTrainingKind) {
        let next = (localDailyCounts[kind] ?? 0) + 1
        localDailyCounts[kind] = next
        UserDefaults.standard.set(next, forKey: todayKeyPrefix() + kind.rawValue)
    }

    private func startRoundTimer() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.phase == .active else { break }
                self.elapsedSeconds = max(0, Int(Date().timeIntervalSince(self.roundStartedAt)))
            }
        }
    }

    private func loadLocalMistakeCounts() {
        if let saved = UserDefaults.standard.dictionary(forKey: mistakeCountsKey) as? [String: Int] {
            localMistakeCounts = saved
        }
    }

    private func recordLocalMistake(for card: EnglishTrainingWordCard) {
        let key = card.normalizedWord.lowercased()
        guard !key.isEmpty else { return }
        localMistakeCounts[key] = (localMistakeCounts[key] ?? 0) + 1
        UserDefaults.standard.set(localMistakeCounts, forKey: mistakeCountsKey)
    }

    private func timingBucketKey(kind: EnglishTrainingKind, total: Int) -> String {
        "\(kind.rawValue):\(total)"
    }

    private func loadTimingHistory() -> [String: [EnglishTrainingRoundTimingRecord]] {
        guard let data = UserDefaults.standard.data(forKey: timingHistoryKey),
              let decoded = try? JSONDecoder().decode([String: [EnglishTrainingRoundTimingRecord]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func recordAndCompareRoundTiming(kind: EnglishTrainingKind, total: Int, correct: Int, durationSec: Int) {
        guard total > 0 else { return }
        var history = loadTimingHistory()
        let key = timingBucketKey(kind: kind, total: total)
        var bucket = history[key] ?? []

        let previous = bucket.last
        let prevBest = bucket.map(\.durationSec).min()
        let isNewBest = prevBest.map { durationSec < $0 } ?? false
        let bestSec = prevBest.map { min($0, durationSec) } ?? durationSec
        let delta = previous.map { durationSec - $0.durationSec }

        let entry = EnglishTrainingRoundTimingRecord(
            durationSec: durationSec,
            total: total,
            correct: correct,
            recordedAt: Date().timeIntervalSince1970
        )
        bucket.append(entry)
        if bucket.count > 20 {
            bucket.removeFirst(bucket.count - 20)
        }
        history[key] = bucket
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: timingHistoryKey)
        }

        lastRoundComparison = EnglishTrainingTimingComparison(
            currentSec: durationSec,
            previousSec: previous?.durationSec,
            bestSec: bestSec,
            deltaFromPreviousSec: delta,
            isNewBest: isNewBest,
            roundNumber: bucket.count
        )
        lastRoundRecentDurations = bucket.suffix(4).map(\.durationSec)
    }
}

struct EnglishTrainingRoundTimingRecord: Codable, Sendable {
    let durationSec: Int
    let total: Int
    let correct: Int
    let recordedAt: TimeInterval
}

struct EnglishTrainingTimingComparison: Sendable {
    let currentSec: Int
    let previousSec: Int?
    let bestSec: Int
    let deltaFromPreviousSec: Int? // negative means faster than previous round
    let isNewBest: Bool
    let roundNumber: Int
}

func formatEnglishTrainingDuration(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    let m = clamped / 60
    let s = clamped % 60
    return String(format: "%02d:%02d", m, s)
}

// MARK: - Word Mapping Extension

extension EnglishWordItem {
    var asTrainingCard: EnglishTrainingWordCard {
        EnglishTrainingWordCard(
            id: selectionID,
            word: word,
            normalizedWord: normalizedWord,
            phoneticUs: phoneticUs,
            primaryPos: primaryPos,
            zhSummary: zhSummary,
            chunks: displayChunks,
            exampleEn: exampleEn,
            exampleZh: exampleZh,
            tagBook: tagBook,
            tagUnit: tagUnit,
            status: status,
            masteryLevel: masteryLevel ?? "four_skills",
            wrongCount: wrongCount,
            structureHint: structureHint,
            phonicsNotes: phonics.map {
                EnglishTrainingPhonicsNote(part: $0.part, ipa: $0.ipa, tip: $0.tip)
            }
        )
    }
}
