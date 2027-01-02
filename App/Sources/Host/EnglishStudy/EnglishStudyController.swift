import AppKit
import AVFoundation
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

struct EnglishUnitQuestTarget: Codable, Equatable, Sendable {
    let bookCode: String
    let unitTag: String
    let stage: Int // 1 = 识词, 2 = 拼搭, 3 = 默写
}

enum EnglishStudyScreen: Equatable, Hashable {
    case today
    case calendar
    case cards
    case mistakes
    case dictation
    case recognitionCheck
    case challenge
    case questMap
    case training(EnglishTrainingKind)

    var sidebarId: String {
        switch self {
        case .today: return "today"
        case .calendar: return "calendar"
        case .cards: return "cards"
        case .mistakes: return "mistakes"
        case .dictation: return "dictation"
        case .recognitionCheck: return "recognitionCheck"
        case .challenge: return "challenge"
        case .questMap: return "questMap"
        case let .training(kind): return kind.rawValue
        }
    }

    init?(sidebarId: String) {
        switch sidebarId {
        case "today": self = .today
        case "calendar": self = .calendar
        case "cards": self = .cards
        case "mistakes": self = .mistakes
        case "dictation": self = .dictation
        case "recognitionCheck": self = .recognitionCheck
        case "challenge": self = .challenge
        case "questMap": self = .questMap
        default:
            guard let kind = EnglishTrainingKind(rawValue: sidebarId) else { return nil }
            self = .training(kind)
        }
    }
}

enum EnglishRecognitionStep: Equatable {
    case listenPickMeaning
    case readAloudSelfCheck
    case completed
}

struct EnglishRecognitionSummary: Equatable {
    let total: Int
    let correct: Int
    let wrong: Int
    let newlyMastered: Int
    let wrongWords: [EnglishWordItem]
    let reward: EnglishSessionReward?
}

enum EnglishDictationPhase: Equatable {
    case setup
    case writing
    case checking
    case completed
}

enum EnglishPhotoWorkbenchPurpose: Equatable {
    case dictationGrading
    case wordExtraction
}

struct EnglishExtractedWordSelection: Identifiable, Equatable {
    let id: String
    var word: String
    var zh: String
    let pos: String
    let phoneticUs: String
    var masteryLevel: String
    let alreadyInMyWords: Bool
    let existingBooks: [String]
    var isSelected: Bool

    var isThreeSkills: Bool { masteryLevel == "three_skills" }

    var formattedImportLine: String {
        let levelText = isThreeSkills ? "三会" : "四会"
        let cleanZh = zh
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "，", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanZh.isEmpty {
            return "\(word), , \(levelText)"
        }
        return "\(word), \(cleanZh), \(levelText)"
    }
}

enum EnglishQuickQuizMode: String, CaseIterable, Equatable {
    case enToZh = "quick_zh"
    case zhAudioToEn = "quick_en"

    var title: String {
        switch self {
        case .enToZh: return "看英选义"
        case .zhAudioToEn: return "听音选词"
        }
    }

    var subtitle: String {
        switch self {
        case .enToZh: return "英文 → 三选一中文"
        case .zhAudioToEn: return "中文 + 美音 → 三选一英文"
        }
    }
}

struct EnglishDictationSummary: Equatable {
    let sessionId: String
    let sessionDay: String
    let promptMode: String
    let isWrongOnlyRetry: Bool
    let total: Int
    let correct: Int
    let wrong: Int
    let newlyMastered: Int
    let wrongWords: [EnglishWordItem]
    let reward: EnglishSessionReward?
}

struct EnglishActiveStudyActivityContext: Equatable {
    let stepKey: String
    let title: String
    let usesLegacyPlanQueue: Bool
    let launchWordIds: [String]
}

@MainActor
final class EnglishStudyController: NSObject, ObservableObject, XiaoyaWindowLifecycleDelegate {
    private let pairing: PlatformPairingClient
    weak var homework: NativeHomeworkController?
    private var scope: PlatformGrowthScope?
    var ownerKey: String? { scope?.ownerKey }
    private var practiceRequest = UUID()
    private var gradingTask: Task<Void, Never>?
    private var gradingRequest = UUID()
    private var photoIds: [String]?
    private var questSessionId: String?
    private var questOwner: String?
    private var pitchPlayer: PitchPreservedEnglishPlayer?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var splitTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var catalogRequest = UUID()
    private var lastAdvanceTime: Date = .distantPast
    private var dictationStartedAt: Date = Date()
    private var imageLoadingURLs: Set<String> = []
    private var phonicsAudioCache: [String: Data] = [:]

    @Published var screen: EnglishStudyScreen = .today {
        didSet {
            guard oldValue != screen else { return }
            practiceRequest = UUID()
            activeStudyActivity = nil
            if oldValue == .dictation { resetDictation() }
            if oldValue == .cards { isShowingFullBookshelf = false }
            if oldValue == .recognitionCheck { recognitionSession = nil }
            if case .training = oldValue { training.leaveRound() }
        }
    }
    @Published private(set) var activeStudyActivity: EnglishActiveStudyActivityContext? = nil
    @Published private(set) var isLaunchingStudyActivity: Bool = false
    @Published private(set) var todayActivityProgress = EnglishTodayActivityProgress()
    private var todayActivityProgressDay: String = ""
    private var refreshRequest = UUID()
    private var completionRevision = 0
    @Published var isLoading: Bool = false
    @Published var statusBanner: String? = nil
    @Published var snapshot: EnglishTodaySnapshot? = nil
    @Published var words: [EnglishWordItem] = []
    @Published var wordbooks: [EnglishWordbookSummary] = []
    @Published var wordbookCategories: [EnglishWordbookCategory] = []
    @Published private(set) var sidebarKeys: [String] = []
    @Published private(set) var isSavingShortcuts = false
    private var sidebarRequest = UUID()

    var sidebarShortcuts: [EnglishSidebarShortcut] {
        EnglishSidebarShortcut.resolve(sidebarKeys, in: wordbooks)
    }

    // Unified Wordbank ("全部词库") state
    @Published var selectedCatalogKey: String = "WRONG" // "WRONG" | "LOOKUP" | "CUSTOM" | "BOOK:<bookId>"
    @Published var selectedUnitTag: String = ""
    @Published var wordbankSearch: String = ""
    @Published var masteryLevelFilter: String = "all" // "all" | "four_skills" | "three_skills"
    @Published var customOnlyFilter: Bool = false
    @Published var isMultiSelectingWords: Bool = false
    @Published var isShowingFullBookshelf = false
    @Published var isShowingParentManagement = false
    @Published var selectedWordIdsForFirstLearn: Set<String> = []
    @Published var isStartingFirstLearn: Bool = false
    @Published var catalogWords: [EnglishWordItem] = []
    @Published var catalogTotal: Int = 0
    @Published var catalogCustomCount: Int = 0
    @Published var catalogOffset: Int = 0
    @Published var isLoadingCatalog: Bool = false
    let catalogPageSize: Int = 80

    // English Dynamic Calendar & Three-Skills Recognition Check
    @Published var englishCalendar: EnglishCalendarResponse? = nil
    @Published var isLoadingCalendar: Bool = false
    @Published var calendarStartDay: String? = nil
    @Published var recognitionTitle: String = "三会词听读认打卡"
    @Published var recognitionSession: EnglishSession? = nil
    @Published var recognitionWords: [EnglishWordItem] = []
    @Published var recognitionChoicesByWordId: [String: [String]] = [:]
    @Published var recognitionIndex: Int = 0
    @Published var recognitionStep: EnglishRecognitionStep = .listenPickMeaning
    @Published var recognitionListenPicked: String? = nil
    @Published var recognitionListenCorrect: Bool = false
    @Published var recognitionResults: [String: String] = [:] // wordId -> "correct" | "wrong"
    @Published var recognitionSummary: EnglishRecognitionSummary? = nil
    @Published var isSubmittingRecognition: Bool = false
    private var recognitionStartedAt: Date = Date()

    @Published var selectedWordId: String? = nil
    @Published var activeSyllableIndex: Int? = nil
    @Published var activePhonicsURL: String? = nil
    @Published var isSpeaking: Bool = false
    @Published var wordImages: [String: NSImage] = [:]

    // Lookup
    @Published var lookupQuery: String = ""
    @Published var isLookingUp: Bool = false
    @Published var lookupResult: EnglishLookupResponse? = nil

    // Dictation
    @Published var activeSessionTitle: String = ""
    @Published var dictationPhase: EnglishDictationPhase = .setup
    @Published var dictationPromptMode: String = "zh"
    @Published var dictationSession: EnglishSession? = nil
    @Published var dictationQueue: [EnglishWordItem] = []
    @Published var dictationIndex: Int = 0
    @Published private(set) var draft = EnglishDictationDraft()
    var unattemptedCount: Int { dictationQueue.count - draft.attempted.count }
    var canSubmitDictation: Bool {
        guard let session = dictationSession, dictationPhase == .checking,
              !isSubmittingDictation, !isGradingDictationPhoto else { return false }
        return draft.answers(for: session.wordIds) != nil
    }
    @Published var dictationSummary: EnglishDictationSummary? = nil
    @Published var isSubmittingDictation: Bool = false
    @Published private(set) var isWrongOnlyDictationRetry: Bool = false
    @Published private(set) var isStartingWrongRedictation: Bool = false

    // Dictation Photo AI Grading & Word Extraction (reuses ChinesePhotoGradingWorkbenchView)
    @Published var isShowingPhotoWorkbench: Bool = false
    @Published var photoWorkbenchPurpose: EnglishPhotoWorkbenchPurpose = .dictationGrading
    @Published var photoExtractDestination: EnglishWordAddDestination = .wordbook()
    @Published var isGradingDictationPhoto: Bool = false
    @Published var dictationPhotoError: String? = nil
    @Published var dictationPhotoPages: [Data] = []
    @Published var dictationAIGradeItems: [String: EnglishDictationAIGradeItem] = [:]
    @Published var dictationAIOverallComment: String? = nil
    @Published var isExtractingPhotoWords: Bool = false
    @Published var extractedPhotoWords: [EnglishExtractedWordSelection] = []
    @Published var photoExtractError: String? = nil
    @Published var photoExtractDurationMs: Int? = nil
    private var photoExtractTask: Task<Void, Never>? = nil
    static let maxDictationPhotoPages = 4
    lazy var photoWorkbenchController: ChineseStudyController = ChineseStudyController(pairing: pairing)

    // Challenge & Unit Treasure Map
    @Published var questStampsMap: [String: [Int]] = [:]
    @Published var selectedQuestBookCode: String = ""
    @Published var activeDictationQuest: EnglishUnitQuestTarget? = nil

    // Legacy v1 stamps had no account identity and cannot be assigned to a child safely.
    private var questStampsDefaultsKey: String? { ownerKey.map { "xiaoya.english.questStamps.v2." + $0 } }

    // Quick Quiz (legacy review-plan compatibility routed into EnglishTrainingController)
    lazy var training: EnglishTrainingController = EnglishTrainingController(study: self, pairing: pairing)

    init(pairing: PlatformPairingClient, homework: NativeHomeworkController? = nil) {
        self.pairing = pairing
        self.homework = homework
        super.init()
        loadQuestStamps()
    }

    private func questKey(bookCode: String, unitTag: String) -> String {
        "\(bookCode)::\(unitTag)"
    }

    private func loadQuestStamps() {
        questStampsMap = [:]
        if let key = questStampsDefaultsKey, let raw = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: [Int]].self, from: raw) {
            questStampsMap = decoded
        }
    }

    private func saveQuestStamps() {
        if let key = questStampsDefaultsKey, let encoded = try? JSONEncoder().encode(questStampsMap) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    func questStamps(bookCode: String, unitTag: String) -> Set<Int> {
        Set(questStampsMap[questKey(bookCode: bookCode, unitTag: unitTag)] ?? [])
    }

    func isQuestUnitCleared(bookCode: String, unitTag: String) -> Bool {
        let stamps = questStamps(bookCode: bookCode, unitTag: unitTag)
        return stamps.contains(1) && stamps.contains(2) && stamps.contains(3)
    }

    func clearedQuestUnitsCount(for book: EnglishWordbookSummary) -> Int {
        (book.units ?? []).filter { isQuestUnitCleared(bookCode: book.code, unitTag: $0.unitTag) }.count
    }

    func recordQuestStageCleared(bookCode: String, unitTag: String, stage: Int) {
        guard ownerKey != nil, (1...3).contains(stage) else { return }
        let key = questKey(bookCode: bookCode, unitTag: unitTag)
        var current = Set(questStampsMap[key] ?? [])
        let wasCleared = current.count == 3
        current.insert(stage)
        questStampsMap[key] = current.sorted()
        saveQuestStamps()
        if !wasCleared && current.count == 3 {
            showBanner("恭喜通关 \(bookCode) \(unitTag)！已点亮金星通关章")
        } else {
            let label = stage == 1 ? "识词关" : (stage == 2 ? "拼搭关" : "默写关")
            showBanner("已盖章：\(bookCode) \(unitTag) · \(label)")
        }
    }

    func launchQuestStage(book: EnglishWordbookSummary, unit: EnglishWordbookUnitSummary, stage: Int) {
        stopSpeech()
        let target = EnglishUnitQuestTarget(bookCode: book.code, unitTag: unit.unitTag, stage: stage)
        if stage == 3 {
            let scope = EnglishPlanScope(
                book: book.code,
                units: [unit.unitTag],
                orderMode: unit.count > 12 ? "random" : "sequential",
                limit: min(12, max(1, unit.count)),
                includeMastered: true
            )
            Task {
                await startDictation(
                    kind: "dictation_once",
                    scope: scope,
                    title: "寻宝第 3 关 · \(book.code) \(unit.unitTag)",
                    quest: target
                )
            }
        } else {
            activeDictationQuest = nil
            let kind: EnglishTrainingKind = stage == 1 ? .enToZh : .spellChunks
            let title = stage == 1
                ? "寻宝第 1 关 · \(book.code) \(unit.unitTag)"
                : "寻宝第 2 关 · \(book.code) \(unit.unitTag)"
            screen = .training(kind)
            activeStudyActivity = nil
            Task {
                await training.openQuestStage(
                    kind: kind,
                    bookId: book.id,
                    bookCode: book.code,
                    bookTitle: book.title,
                    unitTag: unit.unitTag,
                    target: target,
                    title: title
                )
            }
        }
    }

    func launchChallenge(kind: EnglishTrainingKind) {
        stopSpeech()
        activeDictationQuest = nil
        screen = .training(kind)
        activeStudyActivity = nil
        Task {
            await training.openChallenge(kind: kind)
        }
    }

    var counts: EnglishTodayCounts {
        snapshot?.counts ?? .empty
    }

    var settings: EnglishSettings {
        snapshot?.settings ?? .defaultValue
    }

    var visibleWordbooks: [EnglishWordbookSummary] {
        wordbooks.filter { !$0.effectiveIsHidden }
    }

    var hiddenWordbooks: [EnglishWordbookSummary] {
        wordbooks.filter { $0.effectiveIsHidden }
    }

    var pinnedWordbooks: [EnglishWordbookSummary] {
        visibleWordbooks.filter { $0.effectiveIsPinned }
    }

    var totalPublicWordCount: Int {
        let pool = visibleWordbooks.isEmpty ? wordbooks : visibleWordbooks
        return pool.reduce(0) { $0 + $1.wordCount }
    }

    var mistakeWords: [EnglishWordItem] {
        words.filter(\.needsMistakeReview)
    }

    var lookupWordCount: Int {
        words.filter { $0.sourceType == "lookup" }.count
    }

    var customWordCount: Int {
        words.filter { $0.sourceType == "custom" }.count
    }

    var activeWordbook: EnglishWordbookSummary? {
        guard selectedCatalogKey.hasPrefix("BOOK:") else { return nil }
        let bid = String(selectedCatalogKey.dropFirst(5))
        return wordbooks.first(where: { $0.id == bid })
    }

    var selectedWord: EnglishWordItem? {
        if let id = selectedWordId {
            if let hit = catalogWords.first(where: { $0.id == id }) { return hit }
            if activeWordbook == nil, let hit = words.first(where: { $0.id == id }) { return hit }
        }
        return catalogWords.first ?? (activeWordbook == nil ? words.first : nil)
    }

    var todayStudyActivities: [EnglishStudyActivity] {
        snapshot?.availableActivities ?? []
    }

    var todayStudySummary: EnglishStudySummary? {
        snapshot?.availableSummary
    }

    var todayPendingTaskCount: Int {
        todayStudyActivities.filter { !$0.isCompleted && $0.canLaunch }.count
    }

    var paperActivities: [EnglishStudyActivity] {
        todayStudyActivities.filter { $0.isPaperDictation && !$0.isCompleted && $0.canLaunch }
    }

    var nextTodayStudyActivityAfterCurrent: EnglishStudyActivity? {
        guard let active = activeStudyActivity else { return nil }
        return todayActivityProgress.nextPendingActivity(
            in: todayStudyActivities,
            after: active.stepKey
        )
    }

    func recordActiveStudyActivityCompleted(wordIds: [String]) {
        guard let active = activeStudyActivity else { return }
        let day = snapshot?.day ?? Self.todayDayKeyString
        if todayActivityProgressDay != day {
            todayActivityProgress = EnglishTodayActivityProgress()
            todayActivityProgressDay = day
        }
        let combined = Array(Set(active.launchWordIds).union(wordIds))
        completionRevision += 1
        todayActivityProgress.recordCompleted(
            stepKey: active.stepKey,
            wordIds: combined,
            usesLegacyPlanQueue: active.usesLegacyPlanQueue
        )
    }

    func startTodayPaperDictation() async {
        guard let activity = paperActivities.first else {
            showBanner("今日没有待完成的纸上默写")
            return
        }
        await startStudyActivity(activity)
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        cleanupOnClose()
        catalogRequest = UUID()
        isLoadingCatalog = false
        sidebarRequest = UUID()
        sidebarKeys = []
        isSavingShortcuts = false
        scope = newScope
        screen = .today
        activeStudyActivity = nil
        isLaunchingStudyActivity = false
        todayActivityProgress = EnglishTodayActivityProgress()
        todayActivityProgressDay = ""
        loadQuestStamps()
        training.resetScope()
        englishCalendar = nil
        isLoadingCalendar = false
        isLoading = false
        selectedQuestBookCode = ""
        selectedWordId = nil
        selectedWordIdsForFirstLearn = []
        selectedCatalogKey = "WRONG"
        selectedUnitTag = ""
        extractedPhotoWords = []
        statusBanner = nil
        snapshot = nil
        words = []
        wordbooks = []
        wordbookCategories = []
        catalogWords = []
        catalogTotal = 0
        catalogCustomCount = 0
        wordImages = [:]
        lookupResult = nil
        training.invalidateBookCache()
    }

    func refreshAll() async {
        let currentOwner = ownerKey
        let sidebarRevision = sidebarRequest
        let revision = completionRevision
        let request = UUID()
        refreshRequest = request
        isLoading = true
        defer { if ownerKey == currentOwner, refreshRequest == request { isLoading = false } }
        training.invalidateBookCache()
        do {
            async let todayTask = pairing.fetchEnglishToday()
            async let wordsTask = pairing.fetchEnglishWords()
            let today = try await todayTask
            let allWords = try await wordsTask
            guard currentOwner == ownerKey, refreshRequest == request else { return }
            snapshot = today
            if sidebarRequest == sidebarRevision, !isSavingShortcuts {
                sidebarKeys = today.settings.sidebarShortcuts ?? []
            }
            // Another device may restart the same words on the same day.
            // Keep optimistic completions only while uploads or newer answers are pending.
            if todayActivityProgressDay != today.day || (training.pendingCount == 0 && revision == completionRevision) {
                todayActivityProgress = EnglishTodayActivityProgress()
                todayActivityProgressDay = today.day
            }
            words = allWords
            if let booksFromToday = today.wordbooks, !booksFromToday.isEmpty {
                wordbooks = booksFromToday
                if let catsFromToday = today.wordbookCategories, !catsFromToday.isEmpty {
                    wordbookCategories = catsFromToday
                } else if let catalog = try? await pairing.fetchEnglishWordbookCatalog() {
                    guard currentOwner == ownerKey, refreshRequest == request else { return }
                    if let cats = catalog.categories, !cats.isEmpty {
                        wordbookCategories = cats
                    }
                }
            } else if let catalog = try? await pairing.fetchEnglishWordbookCatalog() {
                guard currentOwner == ownerKey, refreshRequest == request else { return }
                wordbooks = catalog.wordbooks
                wordbookCategories = catalog.categories ?? []
            }
            if dictationPhase == .setup { dictationPromptMode = today.settings.defaultPromptMode }
            let preferredPool = visibleWordbooks.isEmpty ? wordbooks : visibleWordbooks
            if selectedCatalogKey == "WRONG", mistakeWords.isEmpty, let firstBook = preferredPool.first {
                selectedCatalogKey = "BOOK:\(firstBook.id)"
            } else if selectedCatalogKey.hasPrefix("BOOK:") {
                let bid = String(selectedCatalogKey.dropFirst(5))
                if let currentBook = wordbooks.first(where: { $0.id == bid }), currentBook.effectiveIsHidden {
                    if let fallback = visibleWordbooks.first {
                        selectedCatalogKey = "BOOK:\(fallback.id)"
                        selectedUnitTag = ""
                    } else {
                        selectedCatalogKey = "WRONG"
                        selectedUnitTag = ""
                    }
                }
            }
            await loadCatalogEntries(resetOffset: false)
        } catch {
            guard currentOwner == ownerKey, refreshRequest == request else { return }
            showBanner(error.localizedDescription)
        }
    }

    func saveMistake(_ change: EnglishMistakeChange) async throws -> String {
        guard let owner = ownerKey else { throw CancellationError() }
        let id = try await pairing.saveEnglishMistake(change)
        guard ownerKey == owner else { throw CancellationError() }
        await refreshAll()
        if ownerKey == owner, englishCalendar != nil {
            await loadEnglishCalendar(startDay: calendarStartDay)
        }
        guard ownerKey == owner else { throw CancellationError() }
        await homework?.refresh()
        guard ownerKey == owner else { throw CancellationError() }
        return id
    }

    func batchAddMistakes(
        wordIds: [String],
        lines: String,
        masteryLevel: String = "four_skills"
    ) async throws -> EnglishMistakeBatchAddResponse {
        guard let owner = ownerKey else { throw CancellationError() }
        let res = try await pairing.batchAddEnglishMistakes(
            wordIds: wordIds,
            lines: lines,
            masteryLevel: masteryLevel,
            autoEnrich: true
        )
        guard ownerKey == owner else { throw CancellationError() }
        showBanner("已收录 \(res.addedCount) 个错词并开启 7 次巩固曲线")
        await refreshAll()
        if ownerKey == owner, englishCalendar != nil {
            await loadEnglishCalendar(startDay: calendarStartDay)
        }
        guard ownerKey == owner else { throw CancellationError() }
        await homework?.refresh()
        guard ownerKey == owner else { throw CancellationError() }
        return res
    }

    func refreshSidebarShortcuts() async {
        guard let owner = ownerKey, !isSavingShortcuts else { return }
        let token = UUID()
        sidebarRequest = token
        guard let keys = try? await pairing.englishSidebarShortcuts(),
              owner == ownerKey, token == sidebarRequest else { return }
        sidebarKeys = keys
        if keys.contains(where: { key in
            key.hasPrefix("BOOK:") && !wordbooks.contains { "BOOK:" + $0.id == key }
        }) {
            await reloadWordbookCatalog()
        }
    }

    @discardableResult
    func saveSidebarShortcuts(adding: [String], removing: [String]) async -> Bool {
        guard let owner = ownerKey, !isSavingShortcuts else { return false }
        let token = UUID()
        sidebarRequest = token
        isSavingShortcuts = true
        defer {
            if token == sidebarRequest {
                sidebarRequest = UUID()
                isSavingShortcuts = false
            }
        }
        do {
            let keys = try await pairing.englishSidebarShortcuts(adding: adding, removing: removing)
            guard owner == ownerKey, token == sidebarRequest else { return false }
            sidebarKeys = keys
            return true
        } catch {
            guard owner == ownerKey, token == sidebarRequest else { return false }
            showBanner("侧边栏保存失败：\(error.localizedDescription)")
            return false
        }
    }

    func openSidebarShortcut(_ shortcut: EnglishSidebarShortcut) {
        guard sidebarKeys.contains(shortcut.id) else { return }
        training.stopAllActivity()
        stopSpeech()
        switch shortcut {
        case .mistakes:
            screen = .mistakes
        case .book:
            isShowingFullBookshelf = false
            isMultiSelectingWords = false
            wordbankSearch = ""
            masteryLevelFilter = "all"
            screen = .cards
            selectCatalog(shortcut.id)
        }
    }

    func selectCatalog(_ key: String, unitTag: String = "") {
        catalogRequest = UUID()
        selectedWordId = nil
        catalogWords = []
        catalogTotal = 0
        catalogCustomCount = 0
        selectedCatalogKey = key
        isLoadingCatalog = activeWordbook != nil
        selectedUnitTag = unitTag
        customOnlyFilter = false
        selectedWordIdsForFirstLearn.removeAll()
        catalogOffset = 0
        Task { await loadCatalogEntries(resetOffset: true) }
    }

    func selectUnit(_ unitTag: String) {
        selectedUnitTag = unitTag
        catalogOffset = 0
        Task { await loadCatalogEntries(resetOffset: true) }
    }

    func searchWordbank() {
        catalogOffset = 0
        Task { await loadCatalogEntries(resetOffset: true) }
    }

    func pageCatalog(delta: Int) {
        let next = max(0, catalogOffset + delta * catalogPageSize)
        guard next < max(1, catalogTotal) else { return }
        catalogOffset = next
        Task { await loadCatalogEntries(resetOffset: false) }
    }

    func openWordbankForScope(bookCode: String, unitTag: String = "") {
        if let book = wordbooks.first(where: { $0.code.caseInsensitiveCompare(bookCode) == .orderedSame }) {
            selectedCatalogKey = "BOOK:\(book.id)"
            selectedUnitTag = unitTag
            catalogOffset = 0
            wordbankSearch = ""
            screen = .cards
            Task { await loadCatalogEntries(resetOffset: true) }
        } else {
            screen = .cards
        }
    }

    func loadCatalogEntries(resetOffset: Bool) async {
        let request = UUID()
        catalogRequest = request
        if resetOffset { catalogOffset = 0 }
        let query = wordbankSearch.trimmingCharacters(in: .whitespacesAndNewlines)

        if let book = activeWordbook {
            let currentOwner = ownerKey
            isLoadingCatalog = true
            defer { if catalogRequest == request { isLoadingCatalog = false } }
            do {
                let res = try await pairing.fetchEnglishWordbookEntries(
                    bookId: book.id,
                    unit: selectedUnitTag,
                    query: query,
                    masteryLevel: masteryLevelFilter == "all" ? "" : masteryLevelFilter,
                    customOnly: customOnlyFilter,
                    limit: catalogPageSize,
                    offset: catalogOffset
                )
                guard currentOwner == ownerKey, request == catalogRequest,
                      activeWordbook?.id == book.id, !Task.isCancelled else { return }
                catalogWords = res.entries.map(\.asWordItem)
                catalogTotal = res.total
                catalogCustomCount = res.customCount ?? catalogWords.filter { $0.isCustomAdded == true }.count
            } catch {
                guard currentOwner == ownerKey, request == catalogRequest,
                      activeWordbook?.id == book.id, !Task.isCancelled else { return }
                showBanner("加载词书失败：\(error.localizedDescription)")
            }
        } else {
            isLoadingCatalog = false
            var filtered = words
            if selectedCatalogKey == "WRONG" {
                filtered = mistakeWords
            } else if selectedCatalogKey == "LOOKUP" {
                filtered = filtered.filter { $0.sourceType == "lookup" }
            } else if selectedCatalogKey == "CUSTOM" {
                filtered = filtered.filter { $0.sourceType == "custom" }
            }
            if masteryLevelFilter == "four_skills" {
                filtered = filtered.filter { !$0.isThreeSkills }
            } else if masteryLevelFilter == "three_skills" {
                filtered = filtered.filter { $0.isThreeSkills }
            }
            if !query.isEmpty {
                let lower = query.lowercased()
                filtered = filtered.filter {
                    $0.normalizedWord.contains(lower) || $0.zhSummary.lowercased().contains(lower)
                }
            }
            catalogCustomCount = filtered.filter { $0.isCustomAdded == true || $0.sourceType == "custom" }.count
            if customOnlyFilter {
                filtered = filtered.filter { $0.isCustomAdded == true || $0.sourceType == "custom" }
            }
            catalogTotal = filtered.count
            let start = min(catalogOffset, max(0, filtered.count - 1))
            let end = min(filtered.count, start + catalogPageSize)
            catalogWords = filtered.isEmpty ? [] : Array(filtered[start..<end])
        }

        if selectedWordId == nil || !catalogWords.contains(where: { $0.id == selectedWordId }) {
            selectedWordId = catalogWords.first?.id
        }
        if let curr = selectedWord {
            loadImageIfNeeded(for: curr)
        }
    }

    func showBanner(_ message: String) {
        statusBanner = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            if self?.statusBanner == message {
                self?.statusBanner = nil
            }
        }
    }

    // MARK: - Word Cards & Images

    func selectWord(_ word: EnglishWordItem) {
        stopSpeech()
        selectedWordId = word.id
        loadImageIfNeeded(for: word)
    }

    func stepWord(offset: Int) {
        let pool = catalogWords.isEmpty && activeWordbook == nil ? words : catalogWords
        guard !pool.isEmpty else { return }
        let idx = pool.firstIndex(where: { $0.id == selectedWord?.id }) ?? 0
        let next = (idx + offset + pool.count) % pool.count
        selectWord(pool[next])
    }

    func loadImageIfNeeded(for word: EnglishWordItem) {
        let urlPath = word.imageUrl
        guard !urlPath.isEmpty, wordImages[urlPath] == nil, !imageLoadingURLs.contains(urlPath) else { return }
        imageLoadingURLs.insert(urlPath)
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.imageLoadingURLs.remove(urlPath) }
            do {
                let data = try await self.pairing.fetchEnglishAssetData(assetUrlPath: urlPath)
                if let image = NSImage(data: data) {
                    self.wordImages[urlPath] = image
                }
            } catch {
                // Keep graceful vector placeholder on transient fetch errors.
            }
        }
    }

    func toggleSkim(for word: EnglishWordItem) async {
        do {
            let updated = try await pairing.setEnglishWordSkimmed(wordId: word.id, skimmed: !word.familiarSkimmed)
            if let idx = words.firstIndex(where: { $0.id == updated.id }) {
                words[idx] = updated
            }
            if let idx = catalogWords.firstIndex(where: { $0.id == updated.id }) {
                catalogWords[idx] = updated
            }
            showBanner(updated.familiarSkimmed ? "已标认读跳过（仍须纸上默写验证）" : "已取消认读跳过")
        } catch {
            showBanner("操作失败：\(error.localizedDescription)")
        }
    }

    // MARK: - v2 Wordbank Add, Four/Three-Skills Switch, Calendar & Three-Skills Check

    static var todayDayKeyString: String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    func importCustomWords(
        tagBook: String,
        tagUnit: String,
        lines: String,
        masteryLevel: String,
        addToDay: String? = nil
    ) async -> Bool {
        let trimmed = lines.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            let res = try await pairing.importEnglishWords(
                tagBook: tagBook,
                tagUnit: tagUnit,
                lines: trimmed,
                masteryLevel: masteryLevel,
                addToDay: addToDay
            )
            let msg = res.createdCount > 0
                ? "已添加 \(res.createdCount) 词\(res.updatedCount > 0 ? "、更新 \(res.updatedCount) 词" : "")"
                : "已更新 \(res.updatedCount) 词"
            if let addToDay {
                if addToDay == (snapshot?.day ?? Self.todayDayKeyString) {
                    todayActivityProgress = EnglishTodayActivityProgress()
                }
                showBanner("\(msg)，并已排入 \(addToDay) 日历")
            } else {
                showBanner(msg)
            }
            catalogOffset = 0
            await refreshAll()
            if englishCalendar != nil {
                await loadEnglishCalendar(startDay: calendarStartDay)
            }
            if addToDay != nil {
                await homework?.refresh()
            }
            return true
        } catch {
            showBanner("添加失败：\(error.localizedDescription)")
            return false
        }
    }

    func appendToCustomWordbook(
        existingBookId: String?,
        newBookTitle: String?,
        tagUnit: String,
        lines: String,
        masteryLevel: String,
        addToDay: String? = nil
    ) async -> EnglishWordbookSummary? {
        let trimmed = lines.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            var resolvedBookId = (existingBookId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedTitle = ""
            if resolvedBookId.isEmpty {
                let cleanTitle = (newBookTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanTitle.isEmpty else {
                    showBanner("请输入新自定义词本名称")
                    return nil
                }
                let created = try await pairing.createCustomEnglishWordbook(title: cleanTitle)
                resolvedBookId = created.id
                resolvedTitle = created.title
            }
            let res = try await pairing.appendEnglishWordbookEntries(
                bookId: resolvedBookId,
                tagUnit: tagUnit,
                lines: trimmed,
                masteryLevel: masteryLevel,
                addToDay: addToDay
            )
            let title = res.wordbook?.title ?? (resolvedTitle.isEmpty ? "自定义词本" : resolvedTitle)
            let msg = "已写入「\(title)」：新增 \(res.addedCount) 词\(res.updatedCount > 0 ? "、更新 \(res.updatedCount) 词" : "")"
            if let addToDay {
                if addToDay == (snapshot?.day ?? Self.todayDayKeyString) {
                    todayActivityProgress = EnglishTodayActivityProgress()
                }
                showBanner("\(msg)，并已排入 \(addToDay) 日历")
            } else {
                showBanner(msg)
            }
            catalogOffset = 0
            await refreshAll()
            if englishCalendar != nil {
                await loadEnglishCalendar(startDay: calendarStartDay)
            }
            if addToDay != nil {
                await homework?.refresh()
            }
            return res.wordbook ?? wordbooks.first(where: { $0.id == resolvedBookId })
        } catch {
            showBanner("写入自定义词本失败：\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Wordbook Shelf & Category Maintenance (Client Parent Controls)

    func reloadWordbookCatalog() async {
        let owner = ownerKey
        do {
            let catalog = try await pairing.fetchEnglishWordbookCatalog()
            guard owner == ownerKey else { return }
            wordbooks = catalog.wordbooks
            if let cats = catalog.categories, !cats.isEmpty {
                wordbookCategories = cats
            }
            training.invalidateBookCache()
        } catch {
            showBanner("刷新词库书架失败：\(error.localizedDescription)")
        }
    }

    func createWordbook(
        title: String,
        description: String = "",
        categoryId: String? = nil,
        isPinned: Bool = true,
        coverColor: String? = nil
    ) async -> EnglishWordbookSummary? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            showBanner("请输入新词书名称")
            return nil
        }
        do {
            let created = try await pairing.createCustomEnglishWordbook(
                title: cleanTitle,
                description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                categoryId: categoryId,
                isPinned: isPinned,
                coverColor: coverColor
            )
            await reloadWordbookCatalog()
            selectedCatalogKey = "BOOK:\(created.id)"
            selectedUnitTag = ""
            catalogOffset = 0
            await loadCatalogEntries(resetOffset: true)
            showBanner("已创建词书「\(created.title)」")
            return wordbooks.first(where: { $0.id == created.id }) ?? created
        } catch {
            showBanner("创建词书失败：\(error.localizedDescription)")
            return nil
        }
    }

    func updateWordbookMeta(
        _ wb: EnglishWordbookSummary,
        title: String? = nil,
        description: String? = nil,
        categoryId: String? = nil,
        isPinned: Bool? = nil,
        isHidden: Bool? = nil,
        coverColor: String? = nil
    ) async -> Bool {
        do {
            _ = try await pairing.updateEnglishWordbookMeta(
                bookId: wb.id,
                title: title,
                description: description,
                categoryId: categoryId,
                isPinned: isPinned,
                isHidden: isHidden,
                coverColor: coverColor
            )
            await reloadWordbookCatalog()
            if isHidden == true, selectedCatalogKey == "BOOK:\(wb.id)" {
                if let next = visibleWordbooks.first {
                    selectCatalog("BOOK:\(next.id)")
                } else {
                    selectCatalog("WRONG")
                }
            }
            return true
        } catch {
            showBanner("保存词书设置失败：\(error.localizedDescription)")
            return false
        }
    }

    func toggleWordbookPinned(_ wb: EnglishWordbookSummary) async {
        let nextPinned = !wb.effectiveIsPinned
        let ok = await updateWordbookMeta(wb, isPinned: nextPinned, isHidden: nextPinned ? false : nil)
        if ok {
            showBanner(nextPinned ? "已将「\(wb.title)」设为推荐置顶" : "已取消「\(wb.title)」置顶")
        }
    }

    func toggleWordbookHidden(_ wb: EnglishWordbookSummary) async {
        let nextHidden = !wb.effectiveIsHidden
        let ok = await updateWordbookMeta(wb, isPinned: nextHidden ? false : nil, isHidden: nextHidden)
        if ok {
            showBanner(nextHidden ? "已隐藏「\(wb.title)」，可在整理书架中随时恢复" : "已恢复显示「\(wb.title)」")
        }
    }

    func moveWordbookOrder(_ wb: EnglishWordbookSummary, delta: Int, pinnedGroup: Bool) async {
        let group = visibleWordbooks.filter { $0.effectiveIsPinned == pinnedGroup }
        guard let idx = group.firstIndex(where: { $0.id == wb.id }) else { return }
        let target = idx + delta
        guard target >= 0, target < group.count else { return }
        var reordered = group
        let moved = reordered.remove(at: idx)
        reordered.insert(moved, at: target)
        let pinnedIds = pinnedGroup
            ? reordered.map(\.id)
            : visibleWordbooks.filter(\.effectiveIsPinned).map(\.id)
        let normalIds = pinnedGroup
            ? visibleWordbooks.filter { !$0.effectiveIsPinned }.map(\.id)
            : reordered.map(\.id)
        let hiddenIds = hiddenWordbooks.map(\.id)
        do {
            wordbooks = try await pairing.reorderEnglishWordbooks(bookIds: pinnedIds + normalIds + hiddenIds)
            showBanner("已调整「\(moved.title)」排序")
        } catch {
            showBanner("调整排序失败：\(error.localizedDescription)")
        }
    }

    func saveWordbookCategories(_ items: [(id: String, name: String)]) async -> Bool {
        let cleaned = items
            .map { (id: $0.id, name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.name.isEmpty }
        guard !cleaned.isEmpty else {
            showBanner("请至少保留一个词库分类")
            return false
        }
        do {
            let res = try await pairing.saveEnglishWordbookCategories(cleaned)
            wordbooks = res.wordbooks
            if let cats = res.categories {
                wordbookCategories = cats
            }
            showBanner("已保存词库分类")
            return true
        } catch {
            showBanner("保存分类失败：\(error.localizedDescription)")
            return false
        }
    }

    func deleteCustomWordbook(_ wb: EnglishWordbookSummary) async -> Bool {
        do {
            try await pairing.deleteCustomEnglishWordbook(bookId: wb.id)
            await reloadWordbookCatalog()
            if selectedCatalogKey == "BOOK:\(wb.id)" {
                if let next = visibleWordbooks.first {
                    selectCatalog("BOOK:\(next.id)")
                } else {
                    selectCatalog("WRONG")
                }
            }
            showBanner("已删除自定义词书「\(wb.title)」")
            return true
        } catch {
            showBanner("删除词书失败：\(error.localizedDescription)")
            return false
        }
    }

    func toggleWordMasteryLevel(_ word: EnglishWordItem) async {
        let nextLevel = word.isThreeSkills ? "four_skills" : "three_skills"
        let prevNormalized = word.normalizedWord
        do {
            let isChildRow = words.contains(where: { $0.id == word.id })
            if isChildRow {
                try await pairing.setEnglishWordsMasteryLevel(
                    wordIds: [word.id],
                    masteryLevel: nextLevel
                )
            } else {
                let bookCode = activeWordbook?.code ?? word.tagBook
                try await pairing.setEnglishWordsMasteryLevel(
                    bookCode: bookCode,
                    words: [word.word],
                    masteryLevel: nextLevel
                )
            }
            showBanner("已将「\(word.word)」设为\(nextLevel == "three_skills" ? "三会（听读认，不进默写）" : "四会（听·说·读·写）")")
            await refreshAll()
            // Preserve selection on the same word even if auto-adopt switched its ID from entryId to personalWordId
            if let matched = catalogWords.first(where: { $0.normalizedWord == prevNormalized })
                ?? words.first(where: { $0.normalizedWord == prevNormalized }) {
                selectedWordId = matched.id
            }
            if englishCalendar != nil {
                await loadEnglishCalendar(startDay: calendarStartDay)
            }
        } catch {
            showBanner("切换四会/三会失败：\(error.localizedDescription)")
        }
    }

    func searchCalendarWords(_ query: String, offset: Int) async throws -> EnglishCalendarWordPage {
        try await pairing.searchEnglishCalendarWords(query: query, offset: offset)
    }

    func pinWordToCalendar(_ word: EnglishWordItem, day: String? = nil) async {
        let targetWordId = word.selectionID
        _ = await pinCalendarWord(id: targetWordId, text: word.word, day: day ?? snapshot?.day ?? Self.todayDayKeyString)
    }

    func pinCalendarWords(ids: [String], day targetDay: String) async -> Bool {
        let uniqueIds = Array(NSOrderedSet(array: ids)) as? [String] ?? ids
        guard !uniqueIds.isEmpty else { return false }
        let todayKey = snapshot?.day ?? Self.todayDayKeyString
        do {
            try await pairing.mutateEnglishCalendar(
                EnglishCalendarMutateRequest(action: "pin_words", wordIds: uniqueIds, day: targetDay)
            )
            if targetDay == todayKey {
                todayActivityProgress = EnglishTodayActivityProgress()
            }
            showBanner("已将 \(uniqueIds.count) 个词排入 \(targetDay) 日历")
            await refreshAll()
            await loadEnglishCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            return true
        } catch {
            showBanner("排入日历失败：\(error.localizedDescription)")
            return false
        }
    }

    func pinCalendarWord(id: String, text: String, day targetDay: String) async -> Bool {
        let todayKey = snapshot?.day ?? Self.todayDayKeyString
        do {
            try await pairing.mutateEnglishCalendar(
                EnglishCalendarMutateRequest(action: "pin_word", wordId: id, day: targetDay)
            )
            if targetDay == todayKey {
                todayActivityProgress = EnglishTodayActivityProgress()
            }
            showBanner("已将「\(text)」加入 \(targetDay) 日历")
            await refreshAll()
            await loadEnglishCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            return true
        } catch {
            showBanner("加入日历失败：\(error.localizedDescription)")
            return false
        }
    }

    func loadEnglishCalendar(startDay: String? = nil, days: Int = 28) async {
        let currentOwner = ownerKey
        isLoadingCalendar = true
        defer { if currentOwner == ownerKey { isLoadingCalendar = false } }
        calendarStartDay = startDay
        do {
            let calendar = try await pairing.fetchEnglishCalendar(startDay: startDay, days: days)
            guard currentOwner == ownerKey, calendarStartDay == startDay else { return }
            englishCalendar = calendar
        } catch {
            guard currentOwner == ownerKey else { return }
            showBanner("加载英文日历失败：\(error.localizedDescription)")
        }
    }

    func createBatchPlan(_ request: EnglishBatchPlanRequest) async -> EnglishBatchPlanResponse? {
        do {
            let res = try await pairing.createEnglishBatchPlan(request)
            if !request.dryRun {
                showBanner("已生成「\(res.title)」共 \(res.slotCount) 天计划（\(res.totalWords) 词）")
                await refreshAll()
                await loadEnglishCalendar(startDay: calendarStartDay)
                await homework?.refresh()
            }
            return res
        } catch {
            showBanner("制定计划失败：\(error.localizedDescription)")
            return nil
        }
    }

    func startFirstLearn(
        wordIds: [String],
        title: String,
        mode: String = "full_4step",
        lines: String? = nil,
        bookCode: String? = nil,
        unitTag: String? = nil,
        masteryLevel: String? = nil
    ) async -> EnglishFirstLearnResponse? {
        guard !wordIds.isEmpty || !(lines?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) else {
            showBanner("请先选择要加入今日学习的单词")
            return nil
        }
        isStartingFirstLearn = true
        defer { isStartingFirstLearn = false }
        let todayStr = snapshot?.day ?? Self.todayDayKeyString
        do {
            let res = try await pairing.startEnglishFirstLearn(
                EnglishFirstLearnRequest(
                    wordIds: wordIds.isEmpty ? nil : wordIds,
                    lines: lines,
                    bookCode: bookCode,
                    unitTag: unitTag,
                    masteryLevel: masteryLevel,
                    studyDay: todayStr,
                    title: title,
                    mode: mode
                )
            )
            selectedWordIdsForFirstLearn.removeAll()
            isMultiSelectingWords = false
            todayActivityProgress = EnglishTodayActivityProgress()
            let repeated = res.restartedCount ?? 0
            let detail = repeated > 0 ? "，其中 \\(repeated) 词重新练习" : ""
            showBanner("今日已安排 \\(res.wordCount) 词\\(detail)")
            await refreshAll()
            await loadEnglishCalendar(startDay: calendarStartDay)
            await homework?.refresh()
            screen = .today
            return res
        } catch {
            showBanner("生成今日学习失败：\(error.localizedDescription)")
            return nil
        }
    }

    func mutateEnglishCalendar(_ payload: EnglishCalendarMutateRequest, successMessage: String) async {
        do {
            try await pairing.mutateEnglishCalendar(payload)
            showBanner(successMessage)
            await refreshAll()
            await loadEnglishCalendar(startDay: calendarStartDay)
            await homework?.refresh()
        } catch {
            showBanner("调整日历失败：\(error.localizedDescription)")
        }
    }

    func resolvedSchedule(for word: EnglishWordItem) -> (day: String, bucket: String, reason: String, isOverdue: Bool)? {
        if let sched = englishCalendar?.wordSchedule?[word.id], !sched.plannedDay.isEmpty {
            return (sched.plannedDay, sched.bucket, sched.reason, sched.isOverdue)
        }
        if let pDay = word.plannedDay, !pDay.isEmpty {
            return (pDay, word.plannedBucket ?? "", word.plannedReason ?? "", word.plannedIsOverdue ?? false)
        }
        return nil
    }

    func startCatchUpSlot(wordIds: [String], title: String, isThreeSkillsOnly: Bool = false) async {
        let todayStr = englishCalendar?.today ?? snapshot?.day ?? Self.todayDayKeyString
        guard !wordIds.isEmpty else {
            showBanner("该逾期批次暂无可补默词汇")
            return
        }
        if isThreeSkillsOnly {
            await startRecognitionCheck(wordIds: wordIds, title: "补测 · \(title)", sessionDay: todayStr)
        } else {
            let scope = EnglishPlanScope(wordIds: wordIds, includeMastered: false)
            await startDictation(kind: "dictation_daily", scope: scope, title: "补默 · \(title)", sessionDay: todayStr)
        }
    }

    func startRecognitionCheck(
        wordIds: [String],
        title: String = "三会词听读认打卡",
        sessionDay: String? = nil,
        planContext: String? = nil,
        studyActivity: EnglishActiveStudyActivityContext? = nil
    ) async {
        stopSpeech()
        guard !wordIds.isEmpty else {
            showBanner("当前没有可打卡的三会词")
            return
        }
        let request = UUID()
        practiceRequest = request
        let ids = Array(wordIds.prefix(40))
        do {
            let res = try await pairing.createEnglishSession(
                kind: "recognition_check", promptMode: "en", wordIds: ids,
                sessionDay: sessionDay, planContext: planContext, clientSessionId: request.uuidString
            )
            guard practiceRequest == request else { return }
            let ordered = try res.verifiedWords(requested: ids)
            isSubmittingRecognition = false
            recognitionTitle = title
            recognitionSession = res.session
            recognitionWords = ordered
            recognitionIndex = 0
            recognitionStep = .listenPickMeaning
            recognitionListenPicked = nil
            recognitionListenCorrect = false
            recognitionResults = [:]
            recognitionSummary = nil
            recognitionStartedAt = Date()

            let allMeanings = Array(Set((words + res.words).map(\.zhSummary).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }))
            var choicesMap: [String: [String]] = [:]
            for w in res.words {
                let targetZh = w.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（暂无释义）" : w.zhSummary
                var distractors = allMeanings.filter { $0 != targetZh }.shuffled().prefix(3)
                while distractors.count < 3 {
                    let fallbacks = ["宇宙飞船", "星期三", "图书馆", "勇敢的", "博物馆", "练习本"]
                    if let extra = fallbacks.first(where: { $0 != targetZh && !distractors.contains($0) }) {
                        distractors.append(extra)
                    } else {
                        break
                    }
                }
                choicesMap[w.id] = ([targetZh] + distractors).shuffled()
            }
            recognitionChoicesByWordId = choicesMap
            screen = .recognitionCheck
            activeStudyActivity = studyActivity
            if let first = ordered.first {
                speakWord(first.word)
            }
        } catch {
            guard practiceRequest == request else { return }
            showBanner("启动三会打卡失败：\(error.localizedDescription)")
        }
    }

    func pickRecognitionMeaning(_ choice: String) {
        guard recognitionStep == .listenPickMeaning, recognitionIndex < recognitionWords.count else { return }
        let word = recognitionWords[recognitionIndex]
        let expected = word.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（暂无释义）" : word.zhSummary
        recognitionListenPicked = choice
        recognitionListenCorrect = (choice == expected)
        recognitionStep = .readAloudSelfCheck
        speakWord(word.word)
    }

    func completeRecognitionCurrentWord(canReadAloud: Bool) {
        guard !isSubmittingRecognition, recognitionStep == .readAloudSelfCheck, recognitionIndex < recognitionWords.count else { return }
        let word = recognitionWords[recognitionIndex]
        let passed = recognitionListenCorrect && canReadAloud
        recognitionResults[word.id] = passed ? "correct" : "wrong"
        if recognitionIndex < recognitionWords.count - 1 {
            recognitionIndex += 1
            recognitionListenPicked = nil
            recognitionListenCorrect = false
            recognitionStep = .listenPickMeaning
            speakWord(recognitionWords[recognitionIndex].word)
        } else {
            Task { await submitRecognitionCheck() }
        }
    }

    func submitRecognitionCheck() async {
        guard let session = recognitionSession, !isSubmittingRecognition else { return }
        isSubmittingRecognition = true
        defer { if recognitionSession?.id == session.id { isSubmittingRecognition = false } }
        let items = recognitionWords.compactMap { word in
            recognitionResults[word.id].map { EnglishSessionSubmitItem(wordId: word.id, result: $0) }
        }
        guard items.count == recognitionWords.count else { return }
        let duration = max(0, Int(Date().timeIntervalSince(recognitionStartedAt)))
        do {
            let res = try await pairing.submitEnglishSession(
                sessionId: session.id,
                items: items,
                durationSec: duration
            )
            guard recognitionSession?.id == session.id else { return }
            let wrongList = recognitionWords.filter { recognitionResults[$0.id] == "wrong" }
            recognitionSummary = EnglishRecognitionSummary(
                total: recognitionWords.count,
                correct: res.session.correctCount,
                wrong: res.session.wrongCount,
                newlyMastered: res.newlyMastered ?? 0,
                wrongWords: wrongList,
                reward: res.reward
            )
            recordActiveStudyActivityCompleted(wordIds: recognitionWords.map(\.id))
            recognitionStep = .completed
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
            await refreshAll()
            if englishCalendar != nil {
                await loadEnglishCalendar(startDay: calendarStartDay)
            }
            await homework?.refresh()
        } catch {
            guard recognitionSession?.id == session.id else { return }
            showBanner("提交三会打卡失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Lookup

    func performLookup(_ overrideQuery: String? = nil) async {
        let raw = (overrideQuery ?? lookupQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        lookupQuery = raw
        isLookingUp = true
        defer { isLookingUp = false }
        do {
            let res = try await pairing.lookupEnglishWord(raw)
            lookupResult = res
            loadImageIfNeeded(for: res.word)
            if res.isNew && res.saved {
                if !words.contains(where: { $0.id == res.word.id }) {
                    words.insert(res.word, at: 0)
                }
                showBanner("已查词并自动存入查词本「\(res.word.word)」")
                Task { await refreshAll() }
            }
        } catch {
            showBanner("查词失败：\(error.localizedDescription)")
        }
    }

    func openLookupInCards() {
        guard let item = lookupResult?.word else { return }
        selectedCatalogKey = "LOOKUP"
        selectedUnitTag = ""
        wordbankSearch = ""
        if !words.contains(where: { $0.id == item.id }) {
            words.insert(item, at: 0)
        }
        if !catalogWords.contains(where: { $0.id == item.id }) {
            catalogWords.insert(item, at: 0)
        }
        selectWord(item)
        screen = .cards
    }

    // MARK: - Speech (Studio US Dict Audio / Qwen3-TTS + Pitch-Preserved Single-Track Engine)

    func stopSpeech() {
        splitTask?.cancel()
        splitTask = nil
        speakTask?.cancel()
        speakTask = nil
        pitchPlayer?.stop()
        pitchPlayer = nil
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        activeSyllableIndex = nil
        activePhonicsURL = nil
        isSpeaking = false
    }

    func playPhonicsTip(_ tip: EnglishPhonicsTip) {
        guard let urlPath = tip.playableAudioUrl else { return }
        stopSpeech()
        activePhonicsURL = urlPath
        isSpeaking = true
        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let audioData: Data
                if let cached = self.phonicsAudioCache[urlPath] {
                    audioData = cached
                } else {
                    let fetched = try await self.pairing.fetchEnglishAssetData(assetUrlPath: urlPath)
                    guard !Task.isCancelled else { return }
                    self.phonicsAudioCache[urlPath] = fetched
                    audioData = fetched
                }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: audioData, mimeType: "audio/mpeg")
                guard !Task.isCancelled else { return }
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: 1.0)
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.activePhonicsURL = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.activePhonicsURL = nil
                self.isSpeaking = false
                self.showBanner("音素音频暂时无法播放，请确认家庭后台已更新")
            }
        }
    }

    private func resolveSpeechAudio(for cleaned: String, speed: Double, role: String) async throws -> (data: Data, mimeType: String, playbackSpeed: Float) {
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: role, modelRevision: modelRev)
        if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: cleaned, voiceId: cacheScope) {
            let inferredMime = cached.prefix(4) == Data("RIFF".utf8) ? "audio/wav" : "audio/mpeg"
            return (cached, inferredMime, Float(min(1.3, max(0.7, speed))))
        }
        let tts = try await pairing.synthesizeEnglishSpeech(text: cleaned, speed: speed, voiceProfile: role)
        guard !Task.isCancelled else { throw CancellationError() }
        let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
            tts.voiceId,
            playbackSpeed: tts.playbackSpeed,
            forRole: role,
            modelRevision: modelRev,
            isFailover: tts.isFailover
        )
        XiaoyaVoicePlayer.shared.storeCachedAudio(
            tts.audioData,
            text: cleaned,
            voiceId: resolvedScope,
            mimeType: tts.mimeType
        )
        return (tts.audioData, tts.mimeType, tts.playbackSpeed)
    }

    func speakWord(_ text: String, rate: Double? = nil, repeats: Int = 1) {
        speakText(text, role: "english_us", rate: rate, repeats: repeats, offlineLang: "en-US")
    }

    func speakSentence(_ text: String) {
        speakText(text, role: "english_us", rate: settings.ttsRate, repeats: 1, offlineLang: "en-US")
    }

    func speakChinesePrompt(_ text: String, repeats: Int = 1) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        speakText(cleaned, role: "dictation", rate: settings.ttsRate, repeats: repeats, offlineLang: "zh-CN")
    }

    func speakWordAndWait(_ text: String, rate: Double? = nil, repeats: Int = 1) async {
        await speakTextAndWait(text, role: "english_us", rate: rate, repeats: repeats, offlineLang: "en-US")
    }

    func speakChineseAndWait(_ text: String) async {
        await speakTextAndWait(text, role: "dictation", rate: settings.ttsRate, repeats: 1, offlineLang: "zh-CN")
    }

    private func speakTextAndWait(_ text: String, role: String, rate: Double?, repeats: Int, offlineLang: String) async {
        stopSpeech()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSpeaking = true
        let targetSpeed = min(1.3, max(0.7, rate ?? settings.ttsRate))
        let totalRepeats = max(1, min(5, repeats))
        do {
            let resolved = try await resolveSpeechAudio(for: cleaned, speed: targetSpeed, role: role)
            guard !Task.isCancelled else { return }
            let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
            guard !Task.isCancelled else { return }
            let player = PitchPreservedEnglishPlayer()
            self.pitchPlayer = player
            let clampedRate = Float(min(1.3, max(0.7, targetSpeed)))
            for pass in 0..<totalRepeats {
                guard !Task.isCancelled else { return }
                try await player.play(decoded.buffer, rate: clampedRate)
                if pass < totalRepeats - 1 {
                    try await Task.sleep(for: .milliseconds(550))
                }
            }
            if self.pitchPlayer === player {
                self.pitchPlayer = nil
                self.isSpeaking = false
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            speakOffline(cleaned, rate: Float(min(0.55, max(0.32, targetSpeed * 0.50))), language: offlineLang)
            let estMs = max(700, cleaned.count * 130 + 380) * totalRepeats
            try? await Task.sleep(for: .milliseconds(estMs))
        }
    }

    func speakDictationPrompt(for word: EnglishWordItem, repeats: Int? = nil) {
        let count = max(1, min(5, repeats ?? settings.ttsRepeats))
        if dictationPromptMode == "zh" {
            let zhText = word.zhSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !zhText.isEmpty {
                speakChinesePrompt(zhText, repeats: count)
            }
        } else {
            speakWord(word.word, repeats: count)
        }
    }

    func replayCurrentDictationPrompt() {
        guard dictationPhase == .writing, dictationIndex < dictationQueue.count else { return }
        speakDictationPrompt(for: dictationQueue[dictationIndex], repeats: 1)
    }

    private func speakText(_ text: String, role: String, rate: Double?, repeats: Int, offlineLang: String) {
        stopSpeech()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        isSpeaking = true
        let targetSpeed = min(1.3, max(0.7, rate ?? settings.ttsRate))
        let totalRepeats = max(1, min(5, repeats))
        speakTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveSpeechAudio(for: cleaned, speed: targetSpeed, role: role)
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }
                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                let clampedRate = Float(min(1.3, max(0.7, targetSpeed)))
                for pass in 0..<totalRepeats {
                    guard !Task.isCancelled else { return }
                    try await player.play(decoded.buffer, rate: clampedRate)
                    if pass < totalRepeats - 1 {
                        try await Task.sleep(for: .milliseconds(650))
                    }
                }
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[EnglishStudy] Speech playback (%@) failed, falling back to offline voice: %@", role, error.localizedDescription)
                self.speakOffline(cleaned, rate: Float(min(0.55, max(0.32, targetSpeed * 0.50))), language: offlineLang)
            }
        }
    }

    func speakSyllables(for word: EnglishWordItem) {
        stopSpeech()
        let cleaned = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let chunks = word.displayChunks.isEmpty ? [cleaned] : word.displayChunks
        let normalRate = Float(min(1.3, max(0.7, settings.ttsRate)))
        let slowRate: Float = 0.62
        isSpeaking = true

        splitTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.resolveSpeechAudio(for: cleaned, speed: Double(normalRate), role: "english_us")
                guard !Task.isCancelled else { return }
                let decoded = try PitchPreservedEnglishPlayer.decodeAudio(data: resolved.data, mimeType: resolved.mimeType)
                guard !Task.isCancelled else { return }

                let vowels = CharacterSet(charactersIn: "aeiouyAEIOUY")
                let weights = chunks.map { chunk -> Double in
                    let vowelCount = chunk.unicodeScalars.filter { vowels.contains($0) }.count
                    return max(1.5, Double(chunk.count) + Double(vowelCount) * 0.6)
                }
                let totalWeight = max(1.0, weights.reduce(0, +))

                let slowStart = max(0.0, decoded.speechStart / Double(slowRate))
                let slowEnd = max(slowStart + 0.35, decoded.speechEnd / Double(slowRate))
                let slowSpan = slowEnd - slowStart

                let highlightTask = Task { @MainActor [weak self] in
                    if slowStart > 0.02 {
                        try? await Task.sleep(for: .seconds(slowStart))
                    }
                    for (idx, w) in weights.enumerated() {
                        if Task.isCancelled { break }
                        self?.activeSyllableIndex = idx
                        let sliceSec = max(0.18, slowSpan * (w / totalWeight))
                        try? await Task.sleep(for: .seconds(sliceSec))
                    }
                }

                let player = PitchPreservedEnglishPlayer()
                self.pitchPlayer = player
                try await player.play(decoded.buffer, rate: slowRate)
                highlightTask.cancel()
                guard !Task.isCancelled else { return }
                self.activeSyllableIndex = nil

                try await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled else { return }

                try await player.play(decoded.buffer, rate: normalRate)
                if self.pitchPlayer === player {
                    self.pitchPlayer = nil
                    self.activeSyllableIndex = nil
                    self.isSpeaking = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[EnglishStudy] Same-track syllable slow read failed, falling back to whole-word en-US voice: %@", error.localizedDescription)
                let fallbackTask = Task { @MainActor [weak self] in
                    let estMs = max(700, cleaned.count * 135)
                    let stepMs = max(220, estMs / max(1, chunks.count))
                    for idx in chunks.indices {
                        if Task.isCancelled { break }
                        self?.activeSyllableIndex = idx
                        try? await Task.sleep(for: .milliseconds(stepMs))
                    }
                }
                self.speakOffline(cleaned, rate: 0.36, language: "en-US")
                let waitSlowMs = max(900, cleaned.count * 165 + 450)
                try? await Task.sleep(for: .milliseconds(waitSlowMs))
                fallbackTask.cancel()
                guard !Task.isCancelled else { return }
                self.activeSyllableIndex = nil
                self.speakOffline(cleaned, rate: 0.48, language: "en-US")
            }
        }
    }

    private static let roboticEnglishVoiceNames: Set<String> = [
        "eddy", "flo", "grandma", "grandpa", "reed", "rocko", "sandy", "shelley",
        "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
        "good news", "jester", "junior", "kathy", "organ", "superstar",
        "trinoids", "whisper", "wobble", "zarvox", "ralph", "fred", "bruce",
    ]

    private static let preferredEnglishNames: [String] = [
        "samantha", "ava", "zoe", "allison", "nicky", "alex",
    ]

    private static func isRoboticSystemVoice(_ voice: AVSpeechSynthesisVoice) -> Bool {
        let idLower = voice.identifier.lowercased()
        if idLower.contains("eloquence") || idLower.contains("speech.synthesis.voice") {
            return true
        }
        let nameLower = voice.name.lowercased()
        if roboticEnglishVoiceNames.contains(nameLower) {
            return true
        }
        let nameHead = nameLower.split(separator: " ").first.map(String.init) ?? ""
        return roboticEnglishVoiceNames.contains(nameHead)
    }

    static func preferredEnglishUSVoice() -> AVSpeechSynthesisVoice? {
        let allUS = AVSpeechSynthesisVoice.speechVoices().filter {
            let lang = $0.language.lowercased()
            return lang == "en-us" || lang == "en_us"
        }
        let natural = allUS.filter { !isRoboticSystemVoice($0) }
        let candidates = natural.isEmpty ? allUS : natural
        if let siriPremium = candidates.first(where: { $0.identifier.lowercased().contains("siri") && $0.quality == .premium }) {
            return siriPremium
        }
        if let premium = candidates.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let siri = candidates.first(where: { $0.identifier.lowercased().contains("siri") }) {
            return siri
        }
        if let enhanced = candidates.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        for preferred in preferredEnglishNames {
            if let hit = candidates.first(where: { $0.name.lowercased().contains(preferred) }) {
                return hit
            }
        }
        return candidates.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    private func speakOffline(_ text: String, rate: Float, language: String = "en-US") {
        let utterance = AVSpeechUtterance(string: text)
        if language.lowercased().hasPrefix("zh") {
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        } else {
            utterance.voice = Self.preferredEnglishUSVoice()
        }
        utterance.rate = rate
        speechSynthesizer.speak(utterance)
        Task { @MainActor [weak self] in
            let ms = max(550, text.count * 120 + 300)
            try? await Task.sleep(for: .milliseconds(ms))
            if self?.pitchPlayer == nil && self?.speechSynthesizer.isSpeaking == false && self?.activeSyllableIndex == nil {
                self?.isSpeaking = false
            }
        }
    }

    // MARK: - Unified Today Study Activities & Paper Dictation

    func startStudyActivity(_ activity: EnglishStudyActivity) async {
        guard !isLaunchingStudyActivity else { return }
        let ids = activity.launchWordIds
        guard activity.canLaunch else {
            showBanner("该项今日学习暂无待练词汇")
            return
        }
        isLaunchingStudyActivity = true
        defer { isLaunchingStudyActivity = false }
        let day = snapshot?.day ?? Self.todayDayKeyString
        let label = "今日学习 · \(activity.title)"
        let context: String? = activity.isPlan ? nil : "calendar_stage"
        let activityContext = EnglishActiveStudyActivityContext(
            stepKey: activity.stepKey,
            title: activity.title,
            usesLegacyPlanQueue: activity.usesLegacyPlanQueue,
            launchWordIds: ids
        )
        if let quick = EnglishQuickQuizMode(rawValue: activity.sessionKind) {
            await startQuickQuiz(mode: quick, reviewPlanId: activity.reviewPlanId, title: label,
                                 ids: ids, sessionDay: day, promptMode: activity.promptMode,
                                 studyActivity: activityContext)
            return
        }
        switch activity.mode {
        case "dictation":
            await startDictation(
                kind: activity.sessionKind, planId: activity.planId, reviewPlanId: activity.reviewPlanId,
                wordIds: activity.usesLegacyPlanQueue ? nil : ids, title: label,
                promptModeOverride: activity.promptMode, sessionDay: day, planContext: context,
                studyActivity: activityContext
            )
        case "recognition":
            await startRecognitionCheck(wordIds: ids, title: label, sessionDay: day, planContext: context,
                                        studyActivity: activityContext)
        case "en_to_zh", "zh_to_en", "listen_to_zh", "listen_to_en":
            guard let kind = EnglishTrainingKind(rawValue: activity.sessionKind) else {
                showBanner("当前版本暂不支持此学习方式")
                return
            }
            screen = .training(kind)
            activeStudyActivity = activityContext
            training.openActivity(kind: kind, sessionKind: activity.sessionKind, wordIds: ids,
                                  title: label, sessionDay: day, planContext: context)
        default:
            showBanner("当前版本暂不支持此学习方式")
        }
    }

    func startPrimaryTodayTask() async {
        let available = todayStudyActivities.filter { $0.canLaunch }
        guard let next = available.first(where: { !$0.isCompleted }) ?? available.first else {
            showBanner("今日学习清单已清空")
            return
        }
        await startStudyActivity(next)
    }

    func startDictation(
        kind: String = "dictation_daily",
        planId: String? = nil,
        reviewPlanId: String? = nil,
        wordIds: [String]? = nil,
        scope: EnglishPlanScope? = nil,
        title: String? = nil,
        promptModeOverride: String? = nil,
        sessionDay: String? = nil,
        planContext: String? = nil,
        sourceSessionId: String? = nil,
        isWrongOnlyRetry: Bool = false,
        quest: EnglishUnitQuestTarget? = nil,
        studyActivity: EnglishActiveStudyActivityContext? = nil
    ) async {
        resetDictation()
        let request = practiceRequest
        let effectivePrompt = (promptModeOverride == "en" || promptModeOverride == "zh")
            ? promptModeOverride!
            : dictationPromptMode
        dictationPromptMode = effectivePrompt
        do {
            let res = try await pairing.createEnglishSession(
                kind: kind,
                planId: planId,
                reviewPlanId: reviewPlanId,
                promptMode: effectivePrompt,
                wordIds: wordIds,
                scope: scope,
                sessionDay: sessionDay,
                planContext: planContext,
                clientSessionId: request.uuidString,
                sourceSessionId: sourceSessionId
            )
            guard practiceRequest == request else { return }
            let ordered = try res.verifiedWords(requested: wordIds)
            activeDictationQuest = quest
            questSessionId = quest == nil ? nil : res.session.id
            questOwner = ownerKey
            isWrongOnlyDictationRetry = isWrongOnlyRetry
            activeSessionTitle = title ?? "今日纸上默写"
            dictationPromptMode = res.session.promptMode
            dictationSession = res.session
            dictationQueue = ordered
            dictationIndex = 0
            lastAdvanceTime = .distantPast
            dictationStartedAt = Date()
            dictationPhase = .writing
            screen = .dictation
            activeStudyActivity = studyActivity
            if let first = ordered.first {
                speakDictationPrompt(for: first)
            }
        } catch {
            guard practiceRequest == request else { return }
            showBanner(error.localizedDescription)
        }
    }

    func retryWrongDictationWords() async {
        guard !isStartingWrongRedictation,
              dictationPhase == .completed,
              let summary = dictationSummary else { return }
        let wrongIds = EnglishWrongDictationRetryHelper.orderedUniqueWordIds(from: summary.wrongWords)
        guard !wrongIds.isEmpty else { return }
        isStartingWrongRedictation = true
        defer { isStartingWrongRedictation = false }

        let preservedActivity = activeStudyActivity
        let nextTitle = EnglishWrongDictationRetryHelper.retryTitle(from: activeSessionTitle)
        let promptMode = (summary.promptMode == "en" || summary.promptMode == "zh")
            ? summary.promptMode
            : dictationPromptMode
        let request = UUID()
        practiceRequest = request
        do {
            let res = try await pairing.createEnglishSession(
                kind: "dictation_once",
                promptMode: promptMode,
                wordIds: wrongIds,
                sessionDay: summary.sessionDay,
                planContext: "manual_drill",
                clientSessionId: request.uuidString,
                sourceSessionId: summary.sessionId
            )
            guard practiceRequest == request else { return }
            let ordered = try res.verifiedWords(requested: wrongIds)
            stopSpeech()
            clearDictationPhotoGrading()
            activeDictationQuest = nil
            questSessionId = nil
            questOwner = nil
            dictationSummary = nil
            draft = EnglishDictationDraft()
            isSubmittingDictation = false
            isWrongOnlyDictationRetry = true
            activeSessionTitle = nextTitle
            dictationPromptMode = res.session.promptMode
            dictationSession = res.session
            dictationQueue = ordered
            dictationIndex = 0
            lastAdvanceTime = .distantPast
            dictationStartedAt = Date()
            dictationPhase = .writing
            screen = .dictation
            activeStudyActivity = preservedActivity
            if let first = ordered.first {
                speakDictationPrompt(for: first)
            }
        } catch {
            guard practiceRequest == request else { return }
            showBanner("启动错词重默失败：\(error.localizedDescription)")
        }
    }

    func resetDictation() {
        stopSpeech()
        practiceRequest = UUID()
        if screen == .dictation {
            activeStudyActivity = nil
        }
        activeDictationQuest = nil
        questSessionId = nil
        questOwner = nil
        dictationSession = nil
        dictationQueue = []
        dictationIndex = 0
        draft = EnglishDictationDraft()
        dictationSummary = nil
        dictationPhase = .setup
        isSubmittingDictation = false
        isWrongOnlyDictationRetry = false
        isStartingWrongRedictation = false
        clearDictationPhotoGrading()
    }

    func advanceDictation(markSkipped: Bool) {
        guard dictationPhase == .writing, !dictationQueue.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAdvanceTime) >= 0.35 else { return }
        lastAdvanceTime = now

        let curr = dictationQueue[dictationIndex]
        draft.advance(curr.id, skipped: markSkipped)
        if dictationIndex < dictationQueue.count - 1 {
            dictationIndex += 1
            speakDictationPrompt(for: dictationQueue[dictationIndex])
        } else {
            enterDictationCheck()
        }
    }

    func enterDictationCheck() {
        guard dictationPhase == .writing else { return }
        stopSpeech()
        dictationPhase = .checking
    }

    func continueDictation() {
        guard dictationPhase == .checking,
              let next = dictationQueue.firstIndex(where: { !draft.attempted.contains($0.id) }) else { return }
        dictationIndex = next
        lastAdvanceTime = .distantPast
        dictationPhase = .writing
        speakDictationPrompt(for: dictationQueue[next])
    }

    func markDictation(_ id: String, wrong: Bool) {
        guard dictationPhase == .checking, !isSubmittingDictation else { return }
        draft.mark(id, wrong: wrong)
    }

    func submitDictation() async {
        guard canSubmitDictation, let session = dictationSession, let items = draft.answers(for: session.wordIds) else { return }
        isSubmittingDictation = true
        defer { if dictationSession?.id == session.id { isSubmittingDictation = false } }
        let duration = max(0, Int(Date().timeIntervalSince(dictationStartedAt)))
        do {
            let res = try await pairing.submitEnglishSession(
                sessionId: session.id,
                items: items,
                durationSec: duration,
                photoIds: photoIds
            )
            guard dictationSession?.id == session.id, res.session.id == session.id else { return }
            let wrongList = dictationQueue.filter { draft.results[$0.id] == "wrong" }
            dictationSummary = EnglishDictationSummary(
                sessionId: res.session.id,
                sessionDay: res.session.sessionDay,
                promptMode: res.session.promptMode,
                isWrongOnlyRetry: isWrongOnlyDictationRetry,
                total: dictationQueue.count,
                correct: res.session.correctCount,
                wrong: res.session.wrongCount,
                newlyMastered: res.newlyMastered ?? 0,
                wrongWords: wrongList,
                reward: res.reward
            )
            if let quest = activeDictationQuest, quest.stage == 3, questOwner == ownerKey, questSessionId == session.id,
               res.session.wordIds == session.wordIds, res.session.status == "completed" {
                activeDictationQuest = nil
                let passBar = max(1, (dictationQueue.count + 1) / 2)
                if res.session.correctCount >= passBar {
                    recordQuestStageCleared(bookCode: quest.bookCode, unitTag: quest.unitTag, stage: 3)
                }
            }
            if !isWrongOnlyDictationRetry {
                recordActiveStudyActivityCompleted(wordIds: dictationQueue.map(\.id))
            }
            dictationPhase = .completed
            clearDictationPhotoGrading()
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
            await refreshAll()
            if englishCalendar != nil {
                await loadEnglishCalendar(startDay: calendarStartDay)
            }
            await homework?.refresh()
        } catch {
            guard dictationSession?.id == session.id else { return }
            showBanner("提交失败：\(error.localizedDescription)")
        }
    }

    func scanRelayConfiguration(title: String) async -> ExamCastRelayConfiguration? {
        guard let creds = await pairing.activeDeviceRelayCredentials() else { return nil }
        return ExamCastRelayConfiguration(baseURL: creds.baseURL, bearerToken: creds.bearerToken, title: title)
    }

    func cancelPhotoAnalysis() {
        gradingRequest = UUID()
        gradingTask?.cancel()
        gradingTask = nil
        photoExtractTask?.cancel()
        photoExtractTask = nil
        isExtractingPhotoWords = false
        if isGradingDictationPhoto { dictationPhotoError = "已停止分析，可重试或手动核对" }
        isGradingDictationPhoto = false
    }

    func clearDictationPhotoGrading() {
        cancelPhotoAnalysis()
        draft.clearSuggestions()
        photoIds = nil
        dictationPhotoPages = []
        dictationAIGradeItems = [:]
        dictationAIOverallComment = nil
        dictationPhotoError = nil
        isGradingDictationPhoto = false
        isShowingPhotoWorkbench = false
        photoWorkbenchController.aiGradingVisual = nil
        photoWorkbenchController.activeCaptureMode = nil
    }

    func openPhotoGradingWorkbench() {
        guard dictationPhase == .checking, !isSubmittingDictation, unattemptedCount == 0,
              !dictationQueue.isEmpty else { return }
        stopSpeech()
        photoWorkbenchPurpose = .dictationGrading
        photoWorkbenchController.aiGradingVisual = nil
        photoWorkbenchController.activeCaptureMode = .gradeDictation
        isShowingPhotoWorkbench = true
    }

    func openPhotoWordExtractWorkbench(destination: EnglishWordAddDestination? = nil) {
        stopSpeech()
        photoExtractTask?.cancel()
        photoExtractTask = nil
        isExtractingPhotoWords = false
        extractedPhotoWords = []
        photoExtractError = nil
        photoExtractDurationMs = nil
        photoWorkbenchPurpose = .wordExtraction
        photoExtractDestination = destination ?? .wordbook(
            initialBookCode: activeWordbook?.code ?? (wordbooks.first?.code ?? ""),
            initialUnitTag: selectedUnitTag
        )
        photoWorkbenchController.aiGradingVisual = nil
        photoWorkbenchController.activeCaptureMode = .extractWords
        isShowingPhotoWorkbench = true
    }

    func resetPhotoWordExtraction() {
        photoExtractTask?.cancel()
        photoExtractTask = nil
        isExtractingPhotoWords = false
        extractedPhotoWords = []
        photoExtractError = nil
        photoExtractDurationMs = nil
        photoWorkbenchController.aiGradingVisual = nil
        photoWorkbenchController.activeCaptureMode = .extractWords
    }

    func dismissPhotoGradingWorkbench() {
        cancelPhotoAnalysis()
        isShowingPhotoWorkbench = false
        photoWorkbenchController.activeCaptureMode = nil
        photoWorkbenchController.aiGradingVisual = nil
    }

    func extractWordsFromImages(_ imagesData: [Data]) async throws -> [EnglishExtractedWordSelection] {
        let limited = Array(imagesData.prefix(Self.maxDictationPhotoPages))
        let res = try await pairing.extractEnglishWordsFromImages(imagesData: limited)
        return res.candidates.map { cand in
            EnglishExtractedWordSelection(
                id: cand.id,
                word: cand.word,
                zh: cand.zh,
                pos: cand.pos,
                phoneticUs: cand.phoneticUs,
                masteryLevel: cand.masteryLevel == "three_skills" ? "three_skills" : "four_skills",
                alreadyInMyWords: cand.alreadyInMyWords,
                existingBooks: cand.existingBooks,
                isSelected: true
            )
        }
    }

    func handleWorkbenchExtractedWordPhoto(_ photo: XiaoyaDeskCapturedPhoto) {
        photoExtractTask?.cancel()
        photoExtractError = nil
        extractedPhotoWords = []
        photoExtractDurationMs = nil
        isExtractingPhotoWords = true

        photoWorkbenchController.activeCaptureMode = nil
        var initial = ChineseAIGradingVisualState.initial(mode: .extractWords, pagesData: [photo.jpegData])
        initial.stageLabel = "小芽正在识别照片中的英语词汇…"
        initial.progress = 0.30
        photoWorkbenchController.aiGradingVisual = initial

        photoExtractTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.isExtractingPhotoWords = false
                    self.photoExtractTask = nil
                }
            }
            do {
                let res = try await self.pairing.extractEnglishWordsFromImages(imagesData: [photo.jpegData])
                guard !Task.isCancelled else { return }
                let items = res.candidates.map { cand in
                    EnglishExtractedWordSelection(
                        id: cand.id,
                        word: cand.word,
                        zh: cand.zh,
                        pos: cand.pos,
                        phoneticUs: cand.phoneticUs,
                        masteryLevel: cand.masteryLevel == "three_skills" ? "three_skills" : "four_skills",
                        alreadyInMyWords: cand.alreadyInMyWords,
                        existingBooks: cand.existingBooks,
                        isSelected: true
                    )
                }
                self.extractedPhotoWords = items
                self.photoExtractDurationMs = res.durationMs
                if var state = self.photoWorkbenchController.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.stageLabel = items.isEmpty
                        ? "未识别到明确英文单词，可重拍或换图"
                        : "识别完成：共提取 \(items.count) 词，请勾选后录入单词本"
                    self.photoWorkbenchController.aiGradingVisual = state
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.photoExtractError = error.localizedDescription
                if var state = self.photoWorkbenchController.aiGradingVisual {
                    state.isScanning = false
                    state.errorMessage = error.localizedDescription
                    state.stageLabel = "拍照识词失败，请重拍或换图重试"
                    self.photoWorkbenchController.aiGradingVisual = state
                }
            }
        }
    }

    func handleWorkbenchCapturedPages(_ photos: [XiaoyaDeskCapturedPhoto]) {
        guard isShowingPhotoWorkbench, photoWorkbenchPurpose == .dictationGrading else { return }
        startPhotoAnalysis(pages: photos.map(\.jpegData))
    }

    func regradeDictationPhotos() {
        startPhotoAnalysis(pages: dictationPhotoPages)
    }

    private func startPhotoAnalysis(pages: [Data]) {
        guard let session = dictationSession, dictationPhase == .checking, !isSubmittingDictation,
              !pages.isEmpty, !dictationQueue.isEmpty, unattemptedCount == 0 else { return }
        guard pages.count <= Self.maxDictationPhotoPages else {
            showBanner("单次英语默写最多支持 \(Self.maxDictationPhotoPages) 页，请调整后再试。")
            return
        }
        cancelPhotoAnalysis()
        let request = gradingRequest
        let owner = ownerKey
        draft.clearSuggestions()
        photoIds = nil
        dictationAIGradeItems = [:]
        dictationAIOverallComment = nil
        dictationPhotoPages = pages
        dictationPhotoError = nil
        isGradingDictationPhoto = true
        if isShowingPhotoWorkbench {
            photoWorkbenchController.activeCaptureMode = nil
            var initial = ChineseAIGradingVisualState.initial(mode: .gradeDictation, pagesData: pages)
            initial.stageLabel = "小芽正在识别 \(pages.count) 页手写英文…"
            initial.progress = 0.25
            photoWorkbenchController.aiGradingVisual = initial
        }
        let targets = dictationQueue.map {
            EnglishDictationAIGradeTarget(id: $0.id, word: $0.word, zh: $0.zhSummary)
        }
        gradingTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            @MainActor func current() -> Bool {
                !Task.isCancelled && self.gradingRequest == request && self.dictationSession?.id == session.id
                    && self.ownerKey == owner && self.dictationPhase == .checking
            }
            defer {
                if current() {
                    self.isGradingDictationPhoto = false
                    self.gradingTask = nil
                }
            }
            do {
                let response = try await self.pairing.gradeEnglishDictationFromImages(imagesData: pages, targetWords: targets)
                guard current() else { return }
                let decisions = response.decisions(for: targets, pageCount: pages.count)
                if let ids = response.photoIds, !ids.isEmpty {
                    guard ids.count == pages.count, !ids.contains(""), Set(ids).count == ids.count else {
                        throw PlatformPairingError.rejected(code: "ENGLISH_PHOTO_MISMATCH", message: "照片归档页数异常，请重新识别。")
                    }
                    self.photoIds = ids
                }
                self.draft.applySuggestions(decisions)
                self.dictationAIGradeItems = decisions
                let pending = targets.count - decisions.count
                let comment = pending > 0 ? "还有 \(pending) 词需要人工核对" : response.overallComment
                self.dictationAIOverallComment = comment
                if var state = self.photoWorkbenchController.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.gradedWords = targets.map { target in
                        let item = decisions[target.id]
                        return ChineseStudyDictationAIGradeItem(
                            text: target.word, isWrong: item?.isWrong == true,
                            recognizedText: item?.recognizedText ?? "",
                            errorType: item?.errorType ?? "needs_review",
                            reason: item?.reason ?? "未能可靠识别，请对照原图核对",
                            pageIndex: item?.pageIndex, bbox: item?.bbox, needsReview: item == nil
                        )
                    }
                    state.overallComment = comment
                    state.stageLabel = "已识别 \(decisions.count)/\(targets.count) 词 · 待核对 \(pending) 词"
                    self.photoWorkbenchController.aiGradingVisual = state
                }
            } catch {
                guard current() else { return }
                self.dictationPhotoError = error.localizedDescription
                if var state = self.photoWorkbenchController.aiGradingVisual {
                    state.isScanning = false
                    state.errorMessage = error.localizedDescription
                    state.stageLabel = "识别未完成，可重试或手动核对"
                    self.photoWorkbenchController.aiGradingVisual = state
                }
            }
        }
    }

    // MARK: - Training Launcher (9 Quick & Specialized Modes)

    func openTraining(
        _ kind: EnglishTrainingKind,
        explicitCards: [EnglishTrainingWordCard]? = nil,
        reviewPlanId: String? = nil,
        title: String? = nil,
        planContext: String? = nil,
        sessionDay: String? = nil
    ) {
        stopSpeech()
        screen = .training(kind)
        activeStudyActivity = nil
        Task {
            await training.open(
                kind: kind,
                explicitCards: explicitCards,
                reviewPlanId: reviewPlanId,
                title: title,
                planContext: planContext,
                sessionDay: sessionDay
            )
        }
    }

    func startQuickQuiz(
        mode: EnglishQuickQuizMode? = nil,
        reviewPlanId: String? = nil,
        scope: EnglishPlanScope? = nil,
        title: String? = nil,
        ids: [String]? = nil,
        sessionDay: String? = nil,
        promptMode: String? = nil,
        studyActivity: EnglishActiveStudyActivityContext? = nil
    ) async {
        stopSpeech()
        let mode = mode ?? .enToZh
        let kind: EnglishTrainingKind = mode == .zhAudioToEn ? .listenToEn : .enToZh
        screen = .training(kind)
        activeStudyActivity = studyActivity
        training.openActivity(
            kind: kind, sessionKind: mode.rawValue, wordIds: ids, title: title ?? mode.title,
            sessionDay: sessionDay, reviewPlanId: reviewPlanId, scope: scope, promptMode: promptMode
        )
    }

    // MARK: - Lifecycle

    func cleanupOnClose() {
        isShowingParentManagement = false
        training.leaveRound()
        dismissPhotoGradingWorkbench()
        resetDictation()
        activeStudyActivity = nil
        isLaunchingStudyActivity = false
        recognitionSession = nil
        recognitionWords = []
        recognitionResults = [:]
        recognitionChoicesByWordId = [:]
        recognitionSummary = nil
        screen = .today
    }

    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        if !restoredFromBackground || snapshot == nil {
            Task { await refreshAll() }
        } else {
            Task { await refreshSidebarShortcuts() }
        }
    }

    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        isShowingParentManagement = false
        training.stopAllActivity()
        stopSpeech()
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if resources.contains(.audioPlayback) {
            training.stopAllActivity()
            stopSpeech()
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        cleanupOnClose()
    }

    func windowHandleEscapeKey() -> Bool {
        if screen == .dictation && dictationPhase == .writing {
            enterDictationCheck()
            return true
        }
        return false
    }

    func windowCloseConfirmation() -> XiaoyaWindowCloseConfirmation? {
        nil
    }
}

struct DecodedEnglishAudio {
    let buffer: AVAudioPCMBuffer
    let speechStart: Double
    let speechEnd: Double
    let totalDuration: Double
}

@MainActor
final class PitchPreservedEnglishPlayer {
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var activeFinish: (@Sendable () -> Void)?

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }

    static func decodeAudio(data: Data, mimeType: String) throws -> DecodedEnglishAudio {
        let ext: String
        if data.prefix(4) == Data("RIFF".utf8) || mimeType.lowercased().contains("wav") {
            ext = "wav"
        } else if data.count >= 8 && data[data.startIndex + 4 ..< data.startIndex + 8] == Data("ftyp".utf8) {
            ext = "m4a"
        } else {
            ext = "mp3"
        }

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xiaoya-en-\(UUID().uuidString).\(ext)")
        try data.write(to: tmpURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let file = try AVAudioFile(forReading: tmpURL)
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(max(1, file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw NSError(domain: "EnglishStudyAudio", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法创建音频缓冲区"])
        }
        try file.read(into: buffer)

        let sampleRate = max(1.0, format.sampleRate)
        let totalFrames = Int(buffer.frameLength)
        let totalDuration = Double(totalFrames) / sampleRate

        var speechStart = 0.0
        var speechEnd = totalDuration
        if let channelData = buffer.floatChannelData, totalFrames > 0 {
            let samples = channelData[0]
            let threshold: Float = 0.012
            var firstActive: Int?
            var lastActive: Int?
            for idx in 0..<totalFrames {
                if abs(samples[idx]) > threshold {
                    if firstActive == nil { firstActive = idx }
                    lastActive = idx
                }
            }
            if let first = firstActive, let last = lastActive, last > first {
                speechStart = Double(first) / sampleRate
                speechEnd = Double(last) / sampleRate
            }
        }

        return DecodedEnglishAudio(
            buffer: buffer,
            speechStart: speechStart,
            speechEnd: max(speechStart + 0.05, speechEnd),
            totalDuration: max(0.05, totalDuration)
        )
    }

    func stop() {
        let finish = activeFinish
        activeFinish = nil
        playerNode?.stop()
        engine?.stop()
        playerNode = nil
        engine = nil
        finish?()
    }

    func play(_ buffer: AVAudioPCMBuffer, rate: Float) async throws {
        stop()
        let clampedRate = min(2.0, max(0.5, rate))
        let engine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        engine.attach(playerNode)

        if abs(clampedRate - 1.0) > 0.01 {
            let timePitch = AVAudioUnitTimePitch()
            timePitch.rate = clampedRate
            timePitch.pitch = 0
            timePitch.overlap = 16.0
            engine.attach(timePitch)
            engine.connect(playerNode, to: timePitch, format: buffer.format)
            engine.connect(timePitch, to: engine.mainMixerNode, format: buffer.format)
        } else {
            engine.connect(playerNode, to: engine.mainMixerNode, format: buffer.format)
        }

        try engine.start()
        self.engine = engine
        self.playerNode = playerNode

        let once = OnceFlag()
        let sampleRate = max(1.0, buffer.format.sampleRate)
        let expectedSec = (Double(buffer.frameLength) / sampleRate) / Double(clampedRate)

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let finishOnce: @Sendable () -> Void = {
                    if once.claim() {
                        continuation.resume()
                    }
                }
                self.activeFinish = finishOnce
                playerNode.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        if self?.playerNode === playerNode {
                            self?.activeFinish = nil
                            playerNode.stop()
                            engine.stop()
                            self?.playerNode = nil
                            self?.engine = nil
                        }
                        finishOnce()
                    }
                }
                playerNode.play()

                let watchdogSec = max(1.8, expectedSec + 1.2)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(watchdogSec))
                    guard self?.playerNode === playerNode else { return }
                    self?.stop()
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                if self?.playerNode === playerNode {
                    self?.stop()
                }
            }
        }
    }
}
