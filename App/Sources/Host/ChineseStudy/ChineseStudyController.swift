import AppKit
import AVFoundation
import Foundation
import os
import SwiftUI
import XiaoyaAI
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

enum ChineseStudyScreen: Equatable {
    case home
    case calendar
    case finalSprint
    case dictation
    case reading
    case recitation
    case handwriting
    case wordBank
}

enum ChineseRecitationPracticeMode: String, CaseIterable, Equatable {
    case listen = "listen"
    case fullWrite = "full_write"

    var title: String {
        switch self {
        case .listen: return "全文"
        case .fullWrite: return "默写"
        }
    }

    var icon: String {
        switch self {
        case .listen: return "book.fill"
        case .fullWrite: return "pencil.and.outline"
        }
    }
}

enum ChineseRecitationAnnotationScope: String, CaseIterable, Equatable {
    case textbookOnly = "textbook_only"
    case all = "all"

    var title: String {
        switch self {
        case .textbookOnly: return "仅课本原注"
        case .all: return "全部注释"
        }
    }
}

enum ChineseRecitationWriteStep: Equatable {
    case title
    case authorAndBody
    case annotations
    case readyToGrade
}

struct ChineseRecitationAnnotationEntry: Identifiable, Equatable {
    let originalIndex: Int
    let annotation: ChineseRecitationAnnotation
    var id: Int { originalIndex }
}

enum ChineseRecitationPhase: Equatable {
    case study
    case check
    case done
}

struct ChineseRecitationResultSummary: Equatable {
    let title: String
    let mode: ChineseRecitationPracticeMode
    let totalItems: Int
    let correctItems: Int
    let missedTitle: Bool
    let missedAuthor: Bool
    let missedIndices: [Int]
    let missedAnnotationIndices: [Int]
    let rewardMessage: String
    let fertilizer: Int

    var hasAnyMiss: Bool {
        missedTitle || missedAuthor || !missedIndices.isEmpty || !missedAnnotationIndices.isEmpty
    }
}

enum ChineseStudyCaptureMode: String, Identifiable, Equatable {
    case extractWords
    case gradeDictation
    case gradeRecitation
    case scoreHandwriting

    var id: String { rawValue }
}

enum ChineseStudyDictationPhase: Equatable {
    case ready
    case speak
    case grade
    case summary
}

enum ChineseDictationSection: Int, CaseIterable, Equatable {
    case words = 0
    case pinyin = 1
    case polyphone = 2

    var shortTitle: String {
        switch self {
        case .words: return "听写词语"
        case .pinyin: return "重点注音"
        case .polyphone: return "多音字"
        }
    }

    var badgeLabel: String {
        switch self {
        case .words: return "第一题 · 听音写汉字"
        case .pinyin: return "第二题 · 重点字注音"
        case .polyphone: return "第三题 · 多音字实战"
        }
    }
}

struct ChineseStudyDictationItem: Identifiable, Equatable {
    var id: String { text }
    let text: String
    let pinyin: String
    let contextWord: String
    let poolWordId: String?
    let lessonId: String?
    let sourceSummary: DictationWordSourceSummary
}

enum ChineseStudyStagedWordSource: String, Equatable {
    case voice
    case photo
    case manual
}

struct ChineseStudyStagedWordItem: Identifiable, Equatable {
    let id: UUID
    var text: String
    var pinyin: String
    var source: ChineseStudyStagedWordSource
    var isPending: Bool

    init(
        id: UUID = UUID(),
        text: String,
        pinyin: String = "",
        source: ChineseStudyStagedWordSource = .voice,
        isPending: Bool = false
    ) {
        self.id = id
        self.text = text
        self.pinyin = pinyin
        self.source = source
        self.isPending = isPending
    }
}

struct ChineseFlyingWordEvent: Identifiable, Equatable {
    let id: UUID
    let text: String

    init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

struct ChineseAIGradingDimensionState: Identifiable, Equatable {
    let key: String
    let label: String
    let checkTitles: [String]
    let mantra: String
    var score: Int?
    var tag: String
    var checks: [Bool]?
    var comment: String
    var id: String { key }

    static let defaultDimensions: [ChineseAIGradingDimensionState] = [
        .init(
            key: "grid", label: "占格",
            checkTitles: ["上面留空", "下面贴线不出格", "左右不撞线", "字占格 2/3 以上"],
            mantra: "先扣占格：出格比“难看”更扣分",
            score: nil, tag: "", checks: nil, comment: ""
        ),
        .init(
            key: "spacing", label: "字距",
            checkTitles: ["空半个字", "一排底部对齐", "没有粘连", "大小一致"],
            mantra: "两个字中间，塞得进“半个字”",
            score: nil, tag: "", checks: nil, comment: ""
        ),
        .init(
            key: "structure", label: "结构",
            checkTitles: ["左窄右宽 1/3", "上紧下松", "重心压中线", "部件不散"],
            mantra: "遮右看左该窄，遮下看上该紧",
            score: nil, tag: "", checks: nil, comment: ""
        ),
        .init(
            key: "mainStroke", label: "主笔",
            checkTitles: ["长横写足", "撇捺舒展", "竖是直的", "钩/斜钩拉出去"],
            mantra: "眯起眼睛找字里明显最长的那一笔",
            score: nil, tag: "", checks: nil, comment: ""
        ),
        .init(
            key: "neatness", label: "涂改",
            checkTitles: ["没有涂改", "错了只划一线", "无涂黑/圈掉", "无擦破重描"],
            mantra: "能“一划”解决的，不许涂黑",
            score: nil, tag: "", checks: nil, comment: ""
        ),
    ]
}

struct ChineseAIGradingVisualState: Equatable {
    let mode: ChineseStudyCaptureMode
    let imageData: Data?
    let pageImages: [Data]
    var stageLabel: String
    var progress: Double
    var isScanning: Bool
    var isComplete: Bool
    var errorMessage: String?
    var thinkingText: String
    var firstImpression: ChineseStudyFirstImpression?
    var paperType: String
    var tianzigeAlignMode: String
    var pageStats: ChineseStudyPageStats?
    var parentTip: String
    var overallComment: String
    var dimensions: [ChineseAIGradingDimensionState]
    var deductionAnnotations: [ChineseStudyDeductionAnnotation]
    var aiTotal: Int?
    var bestChars: [ChineseStudyBestChar]
    var fixChar: HandwritingFixChar?
    var nextFocusOneLiner: String
    var tomorrowGoalOptions: [ChineseStudyTomorrowGoalOption]
    var previousGoalCheck: ChineseStudyPreviousGoalCheck?
    var selectedTomorrowGoalId: String?
    var gradedWords: [ChineseStudyDictationAIGradeItem]
    var gradedRecitationItems: [ChineseRecitationAIGradeItem]
    var extractedCandidates: [ChineseStudyExtractedWordCandidate]
    var anchorCountUsed: Int

    static func initial(mode: ChineseStudyCaptureMode, imageData: Data, paperType: String = "") -> ChineseAIGradingVisualState {
        initial(mode: mode, pagesData: [imageData], paperType: paperType)
    }

    static func initial(mode: ChineseStudyCaptureMode, pagesData: [Data], paperType: String = "") -> ChineseAIGradingVisualState {
        let initialLabel: String
        switch mode {
        case .extractWords: initialLabel = "正在准备扫描课本页面…"
        case .gradeDictation:
            initialLabel = pagesData.count > 1 ? "正在准备跨 \(pagesData.count) 页扫描默写纸…" : "正在准备扫描默写纸…"
        case .gradeRecitation:
            initialLabel = pagesData.count > 1 ? "正在准备跨 \(pagesData.count) 页扫描诗词默写纸…" : "正在准备扫描诗词默写纸…"
        case .scoreHandwriting: initialLabel = "正在准备扫描作业本字迹…"
        }
        return ChineseAIGradingVisualState(
            mode: mode,
            imageData: pagesData.first,
            pageImages: pagesData,
            stageLabel: initialLabel,
            progress: 0.08,
            isScanning: true,
            isComplete: false,
            errorMessage: nil,
            thinkingText: "",
            firstImpression: nil,
            paperType: paperType,
            tianzigeAlignMode: "",
            pageStats: nil,
            parentTip: "",
            overallComment: "",
            dimensions: mode == .scoreHandwriting ? ChineseAIGradingDimensionState.defaultDimensions : [],
            deductionAnnotations: [],
            aiTotal: nil,
            bestChars: [],
            fixChar: nil,
            nextFocusOneLiner: "",
            tomorrowGoalOptions: [],
            previousGoalCheck: nil,
            selectedTomorrowGoalId: nil,
            gradedWords: [],
            gradedRecitationItems: [],
            extractedCandidates: [],
            anchorCountUsed: 0
        )
    }
}

/// Pure-kid controller for the native Chinese Study overlay.
/// Strictly reuses OS foundations: `XiaoyaDatabase` (via `PlatformPairingClient`), `HanziStrokeDatabase`,
/// `XiaoyaVoicePlayer` / `XiaoyaOSKernel.synthesizeSpeech`, `HanziAudioCapture` / `XiaoyaOSKernel.transcribeSpeech`,
/// `NativeHomeworkController`, and `XiaoyaOSKernel.growth`.
@MainActor
final class ChineseStudyController: ObservableObject {
    @Published var screen: ChineseStudyScreen = .home {
        didSet {
            if screen != .dictation {
                dictationPrefetchTask?.cancel()
                dictationPrefetchTask = nil
            }
            if oldValue == .reading && screen != .reading {
                stopReadingMedia()
            }
        }
    }
    @Published var snapshot: ChineseStudyLocalSnapshot
    @Published var scope: PlatformGrowthScope?

    // Dictation 3-part paper-pencil workout runtime (① 听写词语 ② 重点注音 ③ 多音字)
    @Published var dictationPhase: ChineseStudyDictationPhase = .speak {
        didSet {
            if dictationPhase != .speak {
                dictationPrefetchTask?.cancel()
                dictationPrefetchTask = nil
            }
        }
    }
    @Published var dictationSection: ChineseDictationSection = .words
    @Published var dictationQueue: [ChineseStudyDictationItem] = []
    @Published var currentIndex: Int = 0
    @Published var pinyinQueue: [LessonPinyinItem] = []
    @Published var pinyinIndex: Int = 0
    @Published var polyphoneQueue: [DictationPolyphoneQuestion] = []
    @Published var polyphoneIndex: Int = 0
    var polyphonePromptStyle: DictationPolyphoneMode {
        polyphoneQueue.indices.contains(polyphoneIndex) ? polyphoneQueue[polyphoneIndex].mode : .sentence
    }
    @Published var isWordMasked: Bool = true
    @Published var isAutoPlaying: Bool = false
    @Published var isDictationSpeaking: Bool = false
    @Published var dictationReadPass: Int = 0
    @Published var pauseCountdownSeconds: Int = 0
    /// Per-question verification map: `nil` = unchecked (neutral), `true` = correct, `false` = wrong.
    @Published var gradeMarks: [String: Bool] = [:]
    @Published var isComebackSession: Bool = false
    /// User-selected lesson IDs for free multi-lesson dictation (empty = today's scheduled plan).
    @Published var selectedDictationLessonIds: Set<String> = []
    @Published var activeSessionLessonIds: [String] = []
    @Published var activeSessionLessonTitles: [String] = []
    @Published var activeSessionIsCustomLessons: Bool = false

    // Parent Word-Bank Management & P0 Today Selection
    @Published var isParentWordManagerUnlocked: Bool = false
    @Published var onlyPinnedDictationMode: Bool = false
    @Published var isMutatingParentWords: Bool = false
    var requestParentPinAuth: ((@escaping @MainActor (Bool) -> Void) -> Void)?

    // Transparent Dictation Calendar
    @Published var dictationCalendar: PlatformDictationCalendarResponse? = nil
    @Published var isLoadingCalendar: Bool = false
    @Published var calendarStartDay: StudyDay? = nil

    // 15-Day Final Exam Sprint Challenge
    @Published var finalSprintProgress: [Int: ChineseFinalSprintDayProgress] = [:]
    @Published var selectedFinalSprintDay: Int = 1
    @Published var activeFinalSprintDay: Int? = nil
    @Published var activeFinalSprintSubKind: String? = nil

    // v2 AI Vision, Word Entry & Growth Receipts
    @Published var activeCaptureMode: ChineseStudyCaptureMode? = nil
    @Published var showWordEntrySheet: Bool = false
    @Published var isRunningAI: Bool = false
    @Published var aiStatusText: String = ""
    @Published var aiGradingVisual: ChineseAIGradingVisualState? = nil
    @Published var aiDictationGrade: ChineseStudyDictationAIGradeResponse? = nil
    @Published var lastDictationReward: ChineseStudyGrowthRewardReceipt? = nil
    @Published var lastHandwritingReward: ChineseStudyGrowthRewardReceipt? = nil
    @Published var extractedWordCandidates: [ChineseStudyExtractedWordCandidate] = []
    @Published var selectedExtractedWords: Set<String> = []
    @Published var manualWordsInput: String = ""
    @Published var stagedEntryWords: [ChineseStudyStagedWordItem] = []
    @Published var isVoiceWordLoopActive: Bool = false
    @Published var isVoiceWordSpeakingNow: Bool = false
    @Published var voiceAudioLevel: Double = 0
    @Published var voiceWordHint: String = ""
    @Published var highlightedStagedWordId: UUID? = nil
    @Published var inFlightVoiceWordCount: Int = 0
    @Published var flyingWordEvent: ChineseFlyingWordEvent? = nil

    // Handwriting 3-step wizard runtime & v3 paper/goal/weekly state
    @Published var handwritingStep: Int = 1 // 1...4
    @Published var expandedDimension: HandwritingDimension? = nil
    @Published var selectedPaperType: String = "" // "" = auto, or lined/tianzige/square/blank
    @Published var activeTomorrowGoal: ChineseStudyActiveTomorrowGoal? = nil
    @Published var handwritingWeeklyComparison: ChineseStudyWeeklyComparison? = nil
    @Published var isSavingTomorrowGoal: Bool = false
    @Published var dimChecks: [HandwritingDimension: [Bool]] = [
        .grid: [true, true, true, false],
        .spacing: [true, true, true, false],
        .structure: [false, true, false, true],
        .mainStroke: [true, true, true, false],
        .neatness: [true, true, true, true]
    ]

    // Mandatory Recitation & Poetry Writing runtime
    @Published var recitationItems: [ChineseRecitationItem] = []
    @Published var dueRecitationIds: [String] = []
    @Published var completedRecitationTodayIds: Set<String> = []
    @Published var selectedRecitationId: String? = nil
    @Published var recitationMode: ChineseRecitationPracticeMode = .listen
    @Published var recitationPhase: ChineseRecitationPhase = .study
    @Published var recitationWriteStep: ChineseRecitationWriteStep = .title
    @Published var recitationAnnotationScope: ChineseRecitationAnnotationScope = .textbookOnly
    @Published var isRecitationPeeking: Bool = false
    @Published var isRecitationSpeaking: Bool = false
    @Published var speakingRecitationLineIndex: Int? = nil
    @Published var recitationTitleMark: Bool? = nil
    @Published var recitationAuthorMark: Bool? = nil
    @Published var recitationLineMarks: [Int: Bool] = [:]
    @Published var recitationAnnotationMarks: [Int: Bool] = [:]
    @Published var aiRecitationGrade: ChineseRecitationAIGradeResponse? = nil
    @Published var isSubmittingRecitation: Bool = false
    @Published var lastRecitationSummary: ChineseRecitationResultSummary? = nil

    // Accompanied Reading Plan runtime
    @Published var readingToday: PlatformReadingTodayResponse? = nil
    @Published var isLoadingReading: Bool = false
    @Published var readingError: String? = nil
    @Published var readingQuiz = PlatformReadingQuizDraft()
    @Published private(set) var readingQuizPresented = false

    var readingSubmitted: Bool {
        lastReadingSubmitResponse != nil || readingToday?.status == "completed"
    }

    var activeReadingQuiz: PlatformReadingTodayResponse? {
        guard screen == .reading, readingQuizPresented, readingLibraryRoute == nil,
              let today = readingToday, today.submissionID != nil, let chapter = today.chapter,
              !chapter.questions.isEmpty, chapter.questions == readingQuiz.questions else { return nil }
        return today
    }
    @Published var readingAddedWords: Set<String> = []
    @Published var readingAddingWords: Set<String> = []
    @Published var readingUsedAudio: Bool = false
    @Published var readingUsedVideo: Bool = false
    @Published var readingStartedAt: Date? = nil
    @Published var isSubmittingReading: Bool = false
    @Published var readingSubmitFailed: Bool = false
    @Published var lastReadingSubmitResponse: PlatformReadingSessionResponse? = nil
    @Published var readingMediaStopSignal: Int = 0
    private var readingBaseURL: URL? = nil
    private var readingRefreshTask: Task<Void, Never>? = nil
    private var readingRefreshTaskId: UUID? = nil
    private var readingHomeworkTaskId: String?
    private var readingContext = UUID()
    @Published private(set) var readingLibraryRoute: PlatformReadingLibraryRoute?
    @Published private(set) var readingLibraryPage: PlatformReadingLibraryPage?
    @Published private(set) var readingLibraryError: String?
    private var readingLibraryTask: Task<Void, Never>?
    private var readingLibraryOpenedAt: Date?

    // Shared UI sheets & voice input
    @Published var inspectingStrokeWord: String? = nil
    @Published var showWorksheetPrintSheet: Bool = false
    @Published var showTodayDictationReport: Bool = false
    @Published var isRecordingVoiceNote: Bool = false
    @Published var activeVoiceTarget: String? = nil
    @Published var statusBanner: String? = nil

    private let pairing: PlatformPairingClient
    private weak var homework: NativeHomeworkController?

    func scanRelayConfiguration(title: String) async -> ExamCastRelayConfiguration? {
        guard let creds = await pairing.activeDeviceRelayCredentials() else { return nil }
        return ExamCastRelayConfiguration(baseURL: creds.baseURL, bearerToken: creds.bearerToken, title: title)
    }
    private var hasCompletedInitialLoad: Bool = false
    private var peekTask: Task<Void, Never>?
    private var autoPlayTimerTask: Task<Void, Never>?
    private var speakTask: Task<Void, Never>?
    private var dictationPrefetchTask: Task<Void, Never>?
    private var recitationSpeakTask: Task<Void, Never>?
    private var recitationPeekTask: Task<Void, Never>?
    private var activeAITask: Task<Void, Never>?
    private var activeAITaskId: UUID?
    private var voiceCapture: HanziAudioCapture?
    private var audioLockToken: UUID?
    private var voiceTargetCompletion: ((String) -> Void)?
    private var voiceSessionId: UUID?
    private var voiceWordLoopId: UUID?
    private var liveWordAudioEngine: AVAudioEngine?
    private var liveWordSegmenter: LiveVoiceWordSegmenterBox?
    private var voiceEntryEpoch: Int = 0
    private var pendingVoiceSegments: [(seq: Int, segment: VoiceWordSegment)] = []
    private var activeVoiceTasks: [Int: Task<Void, Never>] = [:]
    private var completedVoiceResults: [Int: [String]] = [:]
    private var nextVoiceSequenceId: Int = 1
    private var nextExpectedVoiceDeliverySeq: Int = 1
    private var isFlushingVoiceDeliveries: Bool = false
    private var speechGeneration: Int = 0

    init(pairing: PlatformPairingClient, homework: NativeHomeworkController? = nil) {
        self.pairing = pairing
        self.homework = homework
        let today = Self.localToday()
        self.snapshot = Self.starterSnapshot(day: today)
        let starterRecs = Self.starterRecitations(day: today)
        self.recitationItems = starterRecs
        self.dueRecitationIds = starterRecs
            .filter { $0.status == "active" && ($0.nextReviewDay ?? today.rawValue) <= today.rawValue }
            .map(\.id)
        self.selectedRecitationId = self.dueRecitationIds.first ?? starterRecs.first?.id
        self.finalSprintProgress = ChineseFinalSprintProgressStore.load(scopeKey: "local")
        self.selectedFinalSprintDay = ChineseFinalSprintCatalog.allLevels.first(where: {
            !(self.finalSprintProgress[$0.day]?.isCleared ?? false)
        })?.day ?? 15
    }

    func attachHomework(_ homework: NativeHomeworkController) {
        self.homework = homework
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        cancelActiveAITask()
        scope = newScope
        recitationItems = []
        dueRecitationIds = []
        completedRecitationTodayIds = []
        selectedRecitationId = nil
        selectedDictationLessonIds = []
        activeSessionLessonIds = []
        activeSessionLessonTitles = []
        activeSessionIsCustomLessons = false
        activeTomorrowGoal = nil
        handwritingWeeklyComparison = nil
        activeFinalSprintDay = nil
        activeFinalSprintSubKind = nil
        finalSprintProgress = ChineseFinalSprintProgressStore.load(scopeKey: newScope?.ownerKey ?? "local")
        selectedFinalSprintDay = ChineseFinalSprintCatalog.allLevels.first(where: {
            !(finalSprintProgress[$0.day]?.isCleared ?? false)
        })?.day ?? 15
        resetReading(taskId: nil)
        Task { await loadAndRefresh() }
    }

    private func resetReading(taskId: String?) {
        readingHomeworkTaskId = taskId
        stopReadingMedia()
        readingRefreshTask?.cancel()
        readingRefreshTask = nil
        readingRefreshTaskId = nil
        isLoadingReading = false
        readingBaseURL = nil
        readingToday = nil
        readingError = nil
        resetReadingProgress()
    }

    private func resetReadingProgress() {
        readingContext = UUID()
        isSubmittingReading = false
        readingQuizPresented = false
        readingQuiz = PlatformReadingQuizDraft(questions: readingToday?.chapter?.questions ?? [])
        readingAddedWords = []
        readingAddingWords = []
        readingUsedAudio = false
        readingUsedVideo = false
        readingStartedAt = nil
        readingSubmitFailed = false
        lastReadingSubmitResponse = nil
    }

    func loadAndRefresh() async {
        let today = Self.localToday()
        let expectedScope = scope
        let ownerKey = expectedScope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        if let cached = try? await pairing.loadChineseStudySnapshot(ownerKey: ownerKey) {
            guard scope == expectedScope else { return }
            snapshot = Self.rolloverToTodayIfNeeded(cached, today: today)
        } else if expectedScope == nil {
            guard scope == expectedScope else { return }
            snapshot = Self.starterSnapshot(day: today)
            try? await pairing.saveChineseStudySnapshot(snapshot, ownerKey: ownerKey)
        } else {
            // Paired family with empty local cache: show clean empty day instead of persisting fake seed-* IDs.
            guard scope == expectedScope else { return }
            snapshot = Self.emptySnapshot(day: today)
        }

        if let activeScope = expectedScope {
            // Drain pending offline actions first so remote refresh never clobbers unsynced kid progress.
            _ = await pairing.syncPendingChineseStudy()
            guard scope == expectedScope else { return }
            if let remoteDetail = try? await pairing.fetchChineseStudyTodayDetail(day: today, scope: activeScope) {
                guard scope == expectedScope else { return }
                snapshot = Self.rolloverToTodayIfNeeded(remoteDetail.snapshot, today: today)
                activeTomorrowGoal = remoteDetail.activeTomorrowGoal
                if !snapshot.todayHandwriting.paperType.isEmpty {
                    selectedPaperType = snapshot.todayHandwriting.paperType
                }
            }
            Task { @MainActor [weak self] in
                await self?.refreshHandwritingProgress()
            }
            Task { @MainActor [weak self] in
                await self?.loadDictationCalendar()
            }
            if let remoteRec = try? await pairing.fetchChineseRecitations(day: today) {
                guard scope == expectedScope else { return }
                applyRecitationSnapshot(remoteRec)
            } else if recitationItems.allSatisfy({ $0.id.hasPrefix("seed-rc-") }) {
                guard scope == expectedScope else { return }
                recitationItems = []
                dueRecitationIds = []
                completedRecitationTodayIds = []
                selectedRecitationId = nil
            }
        } else if recitationItems.isEmpty {
            let starterRecs = Self.starterRecitations(day: today)
            recitationItems = starterRecs
            dueRecitationIds = starterRecs
                .filter { $0.status == "active" && ($0.nextReviewDay ?? today.rawValue) <= today.rawValue }
                .map(\.id)
            selectedRecitationId = dueRecitationIds.first ?? starterRecs.first?.id
        }
        if screen == .dictation && dictationPhase == .ready && !isComebackSession {
            loadWorkout(activeDictationWorkout)
            dictationSection = availableDictationSections.first ?? .words
        }
        hasCompletedInitialLoad = true
    }

    private static func emptySnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
        ChineseStudyLocalSnapshot(day: day)
    }

    // MARK: - Derived Kid-Friendly State

    var todayWorkout: DictationWorkout {
        EbbinghausScheduler.buildWorkout(
            lessons: snapshot.lessons,
            words: snapshot.words + (snapshot.exerciseReviews ?? []),
            today: snapshot.day,
            rules: snapshot.rules,
            activePestKeys: Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey))
        )
    }

    var todayDictationItems: [ChineseStudyDictationItem] { wordItems(todayWorkout.words) }

    /// All scheduled lessons that carry dictation content (unrestricted by date or completion status).
    var selectableDictationLessons: [DictationLesson] {
        snapshot.lessons
            .filter {
                $0.mode == .wordList
                    && $0.status != .skipped
                    && (!$0.words.isEmpty || !$0.pinyinItems.isEmpty || !$0.polyphoneItems.isEmpty)
            }
            .sorted { ($0.lessonNo, $0.scheduledDay, $0.id) < ($1.lessonNo, $1.scheduledDay, $1.id) }
    }

    var selectedDictationLessons: [DictationLesson] {
        guard !selectedDictationLessonIds.isEmpty else { return [] }
        return selectableDictationLessons.filter { selectedDictationLessonIds.contains($0.id) }
    }

    var isCustomLessonSelectionActive: Bool {
        !selectedDictationLessons.isEmpty
    }

    var pinnedWordsForToday: [DictationWord] {
        (snapshot.words + (snapshot.exerciseReviews ?? []))
            .filter { ($0.pinnedDay.map { $0 <= snapshot.day } ?? false) && $0.status != .ignored }
            .sorted { lhs, rhs in
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lhs.srsStage != rhs.srsStage { return lhs.srsStage < rhs.srsStage }
                return lhs.text < rhs.text
            }
    }

    var missedDictationLessons: [DictationLesson] {
        snapshot.lessons
            .filter { $0.scheduledDay < snapshot.day && $0.status == .pending }
            .sorted { ($0.scheduledDay, $0.lessonNo) < ($1.scheduledDay, $1.lessonNo) }
    }

    func openDictationCalendar() {
        stopDictationPlayback()
        stopRecitationPlayback()
        stopVoiceNoteCapture()
        screen = .calendar
        Task { await loadDictationCalendar(startDay: calendarStartDay) }
    }

    // MARK: - 15-Day Final Exam Sprint Challenge

    private var finalSprintScopeKey: String {
        scope?.ownerKey ?? "local"
    }

    var finalSprintClearedCount: Int {
        ChineseFinalSprintCatalog.allLevels.filter { finalSprintProgress(for: $0.day).isCleared }.count
    }

    var nextUnclearedFinalSprintDay: Int {
        ChineseFinalSprintCatalog.allLevels.first(where: { !finalSprintProgress(for: $0.day).isCleared })?.day ?? 15
    }

    func finalSprintProgress(for day: Int) -> ChineseFinalSprintDayProgress {
        finalSprintProgress[day] ?? ChineseFinalSprintDayProgress()
    }

    func openFinalSprintWorkspace() {
        stopDictationPlayback()
        stopRecitationPlayback()
        stopVoiceNoteCapture()
        screen = .finalSprint
    }

    func resolvedPinyin(for word: String) -> String {
        if let pool = snapshot.words.first(where: { $0.text == word }), !pool.pinyin.isEmpty {
            return pool.pinyin
        }
        return Self.lookupPinyin(for: word)
    }

    func matchingRecitationItem(for level: ChineseFinalSprintLevel) -> ChineseRecitationItem? {
        let target = level.recitation.matchTitle
        if let exact = recitationItems.first(where: { $0.title == target }) {
            return exact
        }
        let short = level.recitation.title
        return recitationItems.first(where: { $0.title.contains(short) || short.contains($0.title) })
    }

    func startFinalSprintDictation(day: Int, seasonWordsOnly: Bool = false) {
        guard let level = ChineseFinalSprintCatalog.level(for: day) else { return }
        let rawWords = seasonWordsOnly ? level.recitation.dictationWords : level.words
        guard !rawWords.isEmpty else { return }

        let wordByText = Dictionary(snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        var workout = DictationWorkout()
        workout.words = rawWords.map { text in
            let existing = wordByText[text]
            return TodayDictationPrompt(
                text: text,
                poolWordId: existing?.id,
                lessonId: existing?.lessonId,
                isSupplement: false,
                isReview: false,
                isPinned: false,
                bucket: .lesson,
                reason: "期末闯关·第\(day)天 \(level.name)"
            )
        }
        selectedFinalSprintDay = day
        activeFinalSprintDay = day
        activeFinalSprintSubKind = seasonWordsOnly ? "seasons" : "words"
        let title = seasonWordsOnly
            ? "期末闯关 · 第 \(day) 天四季词语"
            : "期末闯关 · 第 \(day) 天 \(level.name)"
        prepareDictation(
            workout,
            isComeback: false,
            lessonIds: [],
            lessonTitles: [title],
            isCustomLessons: true
        )
    }

    func openFinalSprintRecitation(day: Int, startWrite: Bool = false) {
        guard let level = ChineseFinalSprintCatalog.level(for: day),
              let matched = matchingRecitationItem(for: level) else { return }
        selectedFinalSprintDay = day
        openRecitationWorkspace(selectingId: matched.id)
        if startWrite {
            recitationMode = .fullWrite
        }
    }

    func toggleFinalSprintWordsDone(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.wordsDone.toggle()
        prog.wordsCompletedDay = prog.wordsDone ? snapshot.day.rawValue : nil
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.wordsDone ? "已打卡第 \(day) 天「\(level.name)」词语默写" : "已取消第 \(day) 天词语打卡")
        }
    }

    func toggleFinalSprintRecitationDone(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.recitationDone.toggle()
        prog.recitationCompletedDay = prog.recitationDone ? snapshot.day.rawValue : nil
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.recitationDone ? "已打卡第 \(day) 天\(level.recitation.shortLabel)背默" : "已取消第 \(day) 天背默打卡")
        }
    }

    func toggleFinalSprintParentSign(day: Int) {
        var prog = finalSprintProgress(for: day)
        prog.parentSigned.toggle()
        if prog.parentSigned {
            prog.parentSignedDay = snapshot.day.rawValue
            prog.wordsDone = true
            prog.recitationDone = true
            if prog.wordsCompletedDay == nil { prog.wordsCompletedDay = snapshot.day.rawValue }
            if prog.recitationCompletedDay == nil { prog.recitationCompletedDay = snapshot.day.rawValue }
        } else {
            prog.parentSignedDay = nil
        }
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        if let level = ChineseFinalSprintCatalog.level(for: day) {
            showBanner(prog.parentSigned ? "家长已签章通关：第 \(day) 天「\(level.name)」" : "已撤销第 \(day) 天家长签章")
        }
    }

    private func recordFinalSprintDictationOutcome(day: Int, subKind: String?, total: Int, correct: Int, passed: Bool) {
        var prog = finalSprintProgress(for: day)
        if subKind == "seasons" {
            if passed {
                prog.recitationDone = true
                prog.recitationCompletedDay = snapshot.day.rawValue
            }
        } else {
            prog.wordsLastCorrect = correct
            prog.wordsLastTotal = total
            if passed {
                prog.wordsDone = true
                prog.wordsCompletedDay = snapshot.day.rawValue
            }
        }
        finalSprintProgress[day] = prog
        ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
    }

    private func markFinalSprintRecitationCompletedIfMatched(title: String, day: String) {
        let matchedLevels = ChineseFinalSprintCatalog.allLevels.filter { level in
            level.recitation.matchTitle == title
                || title.contains(level.recitation.title)
                || level.recitation.title.contains(title)
        }
        guard !matchedLevels.isEmpty else { return }
        var changed = false
        for level in matchedLevels {
            var prog = finalSprintProgress(for: level.day)
            if !prog.recitationDone {
                prog.recitationDone = true
                prog.recitationCompletedDay = day
                finalSprintProgress[level.day] = prog
                changed = true
            }
        }
        if changed {
            ChineseFinalSprintProgressStore.save(finalSprintProgress, scopeKey: finalSprintScopeKey)
        }
    }

    func loadDictationCalendar(startDay: StudyDay? = nil, days: Int = 28) async {
        guard scope != nil else { return }
        if let startDay {
            calendarStartDay = startDay
        }
        let targetStart = startDay ?? calendarStartDay
        isLoadingCalendar = true
        defer { isLoadingCalendar = false }
        if let res = try? await pairing.fetchChineseDictationCalendar(
            startDay: targetStart,
            days: days,
            today: snapshot.day
        ) {
            dictationCalendar = res
            if calendarStartDay == nil, let parsed = StudyDay(res.startDay) {
                calendarStartDay = parsed
            }
        }
    }

    func startMissedLessonDictation(_ lessonId: String) {
        selectedDictationLessonIds = [lessonId]
        onlyPinnedDictationMode = false
        startDictation()
    }

    var activeDictationWorkout: DictationWorkout {
        if onlyPinnedDictationMode && !pinnedWordsForToday.isEmpty {
            return EbbinghausScheduler.buildPinnedOnlyWorkout(
                words: snapshot.words + (snapshot.exerciseReviews ?? []),
                today: snapshot.day
            )
        }
        let chosen = selectedDictationLessons
        if !chosen.isEmpty {
            return EbbinghausScheduler.buildLessonWorkout(
                lessons: chosen,
                words: snapshot.words + (snapshot.exerciseReviews ?? []),
                today: snapshot.day,
                rules: snapshot.rules,
                activePestKeys: Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey)),
                allLessons: snapshot.lessons
            )
        }
        return todayWorkout
    }

    /// Number of genuine due reviews deferred beyond `dailyReviewLimit` (or `dailyTargetMax` for non-errors).
    var activeDeferredDueReviewCount: Int {
        EbbinghausScheduler.deferredDueReviewCount(
            lessons: snapshot.lessons,
            words: snapshot.words + (snapshot.exerciseReviews ?? []),
            today: snapshot.day,
            workout: activeDictationWorkout
        )
    }

    /// Scheduled word-list lessons for today that are still `pending` (e.g. when child submitted a custom lesson earlier).
    var pendingTodayScheduledWordLessons: [DictationLesson] {
        snapshot.lessons
            .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
            .sorted { ($0.lessonNo, $0.id) < ($1.lessonNo, $1.id) }
    }

    static func formattedLessonDisplayTitle(_ lesson: DictationLesson) -> String {
        let cleanTitle = XiaoyaTextSanitizer.clean(lesson.title).trimmingCharacters(in: .whitespacesAndNewlines)
        let compactPrefix = "第\(lesson.lessonNo)课"
        let spacedPrefix = "第 \(lesson.lessonNo) 课"
        if cleanTitle.hasPrefix(compactPrefix) || cleanTitle.hasPrefix(spacedPrefix) {
            return cleanTitle
        }
        return "\(compactPrefix) \(cleanTitle)"
    }

    static func strippedLessonTitle(_ lesson: DictationLesson) -> String {
        let cleanTitle = XiaoyaTextSanitizer.clean(lesson.title).trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["第\(lesson.lessonNo)课", "第 \(lesson.lessonNo) 课"] {
            if cleanTitle.hasPrefix(prefix) {
                let rest = cleanTitle.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: " ·:：-"))
                return rest.isEmpty ? cleanTitle : rest
            }
        }
        return cleanTitle
    }

    var activeDictationItems: [ChineseStudyDictationItem] {
        wordItems(activeDictationWorkout.words)
    }

    struct TodayReviewPreviewItem: Identifiable, Equatable {
        let id: String
        let textKey: String
        let label: String
        let isError: Bool
        let isOverdue: Bool
        let overdueDays: Int
        let wrongCount: Int
        let isPest: Bool
        let displaySource: DictationWordDisplaySource
    }

    enum ReviewScheduleTone: Equatable {
        case urgent
        case soon
        case scheduled
        case mastered
        case muted
    }

    struct WordReviewScheduleDisplay: Equatable {
        let text: String
        let detail: String
        let tone: ReviewScheduleTone
        let symbol: String
    }

    /// All due-review items included in the currently active dictation plan (today's schedule OR selected lessons),
    /// sorted with error words and overdue items first.
    struct ActiveWorkoutSourceCounts: Equatable {
        let pinned: Int
        let lesson: Int
        let errorReview: Int
        let weeklyRollover: Int
        let lookupIntake: Int
        var total: Int { pinned + lesson + errorReview + weeklyRollover + lookupIntake }
    }

    var activeWorkoutSourceCounts: ActiveWorkoutSourceCounts {
        let w = activeDictationWorkout
        var pinned = w.pinnedExerciseKeys.count
        var lesson = 0
        var errorReview = 0
        var weeklyRollover = 0
        var lookupIntake = 0
        for p in w.words {
            switch p.bucket {
            case .pinned: pinned += 1
            case .lesson: lesson += 1
            case .errorReview: errorReview += 1
            case .weeklyRollover: weeklyRollover += 1
            case .lookupIntake: lookupIntake += 1
            }
        }
        // Account for pinyin & polyphone exercises
        let allExKeys = w.pinyin.map { DictationExercise.pinyin(item: $0).text }
            + w.polyphones.map(\.id)
        for key in allExKeys {
            if w.pinnedExerciseKeys.contains(key) { continue }
            if w.reviewExerciseKeys.contains(key) {
                errorReview += 1
            } else {
                lesson += 1
            }
        }
        return ActiveWorkoutSourceCounts(
            pinned: pinned,
            lesson: lesson,
            errorReview: errorReview,
            weeklyRollover: weeklyRollover,
            lookupIntake: lookupIntake
        )
    }

    var activeDueReviewPreviewItems: [TodayReviewPreviewItem] {
        dueReviewPreviewItems(for: activeDictationWorkout)
    }

    /// All due-review items included in today's default dictation plan.
    var todayDueReviewPreviewItems: [TodayReviewPreviewItem] {
        dueReviewPreviewItems(for: todayWorkout)
    }

    private func dueReviewPreviewItems(for workout: DictationWorkout) -> [TodayReviewPreviewItem] {
        let today = snapshot.day
        let allPoolWords = snapshot.words + (snapshot.exerciseReviews ?? [])
        let byText = Dictionary(allPoolWords.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let pestKeys = Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey))
        var items: [TodayReviewPreviewItem] = []

        func makeItem(key: String, label: String, poolWord: DictationWord?) -> TodayReviewPreviewItem {
            let wrongCount = poolWord?.wrongCount ?? 0
            let isError = wrongCount > 0 || (poolWord?.sources.contains(.dictationError) ?? false)
            let overdueDays = poolWord?.nextReviewDay.map { max(0, today.daysSince($0)) } ?? 0
            return TodayReviewPreviewItem(
                id: poolWord?.id ?? key,
                textKey: key,
                label: label,
                isError: isError,
                isOverdue: overdueDays > 0,
                overdueDays: overdueDays,
                wrongCount: wrongCount,
                isPest: pestKeys.contains(key),
                displaySource: poolWord?.displaySource ?? .lesson
            )
        }

        for prompt in workout.words where prompt.isReview {
            items.append(makeItem(key: prompt.text, label: prompt.text, poolWord: byText[prompt.text]))
        }
        for py in workout.pinyin {
            let key = DictationExercise.pinyin(item: py).text
            if workout.reviewExerciseKeys.contains(key) {
                items.append(makeItem(key: key, label: "注音·\(py.word)", poolWord: byText[key]))
            }
        }
        for poly in workout.polyphones {
            let key = DictationExercise.polyphone(item: poly.item, mode: poly.mode).text
            if workout.reviewExerciseKeys.contains(key) {
                items.append(makeItem(key: key, label: "多音字·\(poly.item.char)", poolWord: byText[key]))
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.isError != rhs.isError { return lhs.isError }
            if lhs.isPest != rhs.isPest { return lhs.isPest }
            if lhs.isOverdue != rhs.isOverdue { return lhs.isOverdue }
            if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
            return lhs.label < rhs.label
        }
    }

    /// Non-review items from the active dictation workout (today's scheduled lesson or user-selected lessons).
    var activeLessonPreviewLabels: [String] {
        let workout = activeDictationWorkout
        let wordLabels = workout.words.filter { !$0.isReview }.map(\.text)
        let pinyinLabels = workout.pinyin.compactMap { py -> String? in
            let key = DictationExercise.pinyin(item: py).text
            return workout.reviewExerciseKeys.contains(key) ? nil : "注音·\(py.word)"
        }
        let polyLabels = workout.polyphones.compactMap { poly -> String? in
            let key = DictationExercise.polyphone(item: poly.item, mode: poly.mode).text
            return workout.reviewExerciseKeys.contains(key) ? nil : "多音字·\(poly.item.char)"
        }
        return wordLabels + pinyinLabels + polyLabels
    }

    /// Due reviews still pending today even after a dictation session was already submitted (e.g. parent queued a retest).
    var remainingTodayDueReviewItems: [TodayReviewPreviewItem] {
        let today = snapshot.day
        let allPoolWords = snapshot.words + (snapshot.exerciseReviews ?? [])
        let byText = Dictionary(allPoolWords.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        return todayDueReviewPreviewItems.filter { item in
            guard let word = byText[item.textKey] else { return false }
            guard word.status == .active else { return false }
            return (word.nextReviewDay ?? today) <= today && word.lastAdvancedDay != today
        }
    }

    private func isUntouchedLessonVocabulary(_ word: DictationWord) -> Bool {
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if EbbinghausScheduler.isUntouchedBoundLessonWord(word, lessonById: lessonById) {
            return true
        }
        return word.wrongCount == 0
            && word.srsStage == 0
            && word.lastAdvancedDay == nil
            && word.lessonId != nil
            && Set(word.sources).isSubset(of: [.lessonImport])
    }

    /// Text keys of all words/exercises actually included in today's dictation plan.
    var todayPlannedWordKeys: Set<String> {
        let workout = activeDictationWorkout
        var keys = Set(workout.words.map(\.text))
        for py in workout.pinyin {
            keys.insert(DictationExercise.pinyin(item: py).text)
        }
        for poly in workout.polyphones {
            keys.insert(DictationExercise.polyphone(item: poly.item, mode: poly.mode).text)
        }
        return keys
    }

    func reviewScheduleDisplay(
        for word: DictationWord,
        todayPlannedKeys: Set<String>? = nil
    ) -> WordReviewScheduleDisplay {
        let today = snapshot.day
        let stageRound = word.srsStage + 1
        if word.pinnedDay == today && word.status != .ignored {
            return WordReviewScheduleDisplay(
                text: "今日必默",
                detail: "家长已加入今日默写单（优先必出）",
                tone: .urgent,
                symbol: "pin.fill"
            )
        }
        switch word.status {
        case .mastered:
            return WordReviewScheduleDisplay(
                text: "已掌握",
                detail: "全部过关，无需再默",
                tone: .mastered,
                symbol: "checkmark.circle.fill"
            )
        case .ignored:
            return WordReviewScheduleDisplay(
                text: "已剔除",
                detail: "已从复习计划中剔除",
                tone: .muted,
                symbol: "minus.circle"
            )
        case .active:
            let untouchedNewLesson = isUntouchedLessonVocabulary(word)
            let inTodayPlan = (todayPlannedKeys ?? todayPlannedWordKeys).contains(word.text)
            let isErrorWord = word.wrongCount > 0 || word.sources.contains(.dictationError)

            if EbbinghausScheduler.isPureHanziLookup(word) {
                return WordReviewScheduleDisplay(
                    text: "查字候选",
                    detail: "问生字查过，家长可按需加入今日默写",
                    tone: .muted,
                    symbol: "magnifyingglass"
                )
            }

            guard let nextDay = word.nextReviewDay else {
                if untouchedNewLesson {
                    return WordReviewScheduleDisplay(
                        text: "今日首默",
                        detail: "\(today.rawValue) · 第 \(stageRound) 轮",
                        tone: .soon,
                        symbol: "book.closed"
                    )
                }
                if inTodayPlan {
                    return WordReviewScheduleDisplay(
                        text: isErrorWord ? "今日重默" : "今日待默",
                        detail: "今日计划 · 第 \(stageRound) 轮",
                        tone: isErrorWord ? .urgent : .soon,
                        symbol: "clock.arrow.circlepath"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "排队待默",
                    detail: "按记忆曲线分批安排 · 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "clock"
                )
            }
            let overdue = today.daysSince(nextDay)
            if untouchedNewLesson {
                if overdue > 0 {
                    return WordReviewScheduleDisplay(
                        text: "待首默",
                        detail: "新课词语 · 可通过「选课默写」学习",
                        tone: .muted,
                        symbol: "book.closed"
                    )
                }
                if overdue == 0 {
                    return WordReviewScheduleDisplay(
                        text: "今日首默",
                        detail: "\(nextDay.rawValue)（今天新课）",
                        tone: .soon,
                        symbol: "book.closed"
                    )
                }
                if overdue == -1 {
                    return WordReviewScheduleDisplay(
                        text: "明天首默",
                        detail: "\(nextDay.rawValue)（明天新课）",
                        tone: .scheduled,
                        symbol: "calendar"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "\(Self.shortMonthDay(nextDay))首默",
                    detail: "\(nextDay.rawValue)（\(-overdue) 天后新课）",
                    tone: .scheduled,
                    symbol: "calendar"
                )
            }
            if overdue >= 0 {
                if inTodayPlan {
                    return WordReviewScheduleDisplay(
                        text: isErrorWord ? "今日重默" : "今日待默",
                        detail: "今日计划 · 第 \(stageRound) 轮",
                        tone: isErrorWord ? .urgent : .soon,
                        symbol: "clock.arrow.circlepath"
                    )
                }
                return WordReviewScheduleDisplay(
                    text: "排队待默",
                    detail: "按记忆曲线分批安排 · 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "clock"
                )
            }
            if overdue == -1 {
                return WordReviewScheduleDisplay(
                    text: "明天重默",
                    detail: "\(nextDay.rawValue)（明天）· 第 \(stageRound) 轮",
                    tone: .scheduled,
                    symbol: "calendar.badge.clock"
                )
            }
            let daysAhead = -overdue
            return WordReviewScheduleDisplay(
                text: "\(Self.shortMonthDay(nextDay))重默",
                detail: "\(nextDay.rawValue)（\(daysAhead) 天后）· 第 \(stageRound) 轮",
                tone: .scheduled,
                symbol: "calendar"
            )
        }
    }

    func sortedWordBankWords(
        _ words: [DictationWord],
        todayPlannedKeys: Set<String>? = nil
    ) -> [DictationWord] {
        let today = snapshot.day
        let planned = todayPlannedKeys ?? todayPlannedWordKeys
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return words.sorted { lhs, rhs in
            let lActive = lhs.status == .active
            let rActive = rhs.status == .active
            if lActive != rActive { return lActive }
            if lActive {
                let lPlanned = planned.contains(lhs.text)
                let rPlanned = planned.contains(rhs.text)
                if lPlanned != rPlanned { return lPlanned }
                let lErr = lhs.wrongCount > 0 || lhs.sources.contains(.dictationError)
                let rErr = rhs.wrongCount > 0 || rhs.sources.contains(.dictationError)
                if lErr != rErr { return lErr }
                let lUntouched = EbbinghausScheduler.isUntouchedBoundLessonWord(lhs, lessonById: lessonById)
                let rUntouched = EbbinghausScheduler.isUntouchedBoundLessonWord(rhs, lessonById: lessonById)
                let lDay = lhs.nextReviewDay ?? today
                let rDay = rhs.nextReviewDay ?? today
                let lDueNow = !lUntouched && lDay <= today
                let rDueNow = !rUntouched && rDay <= today
                if lDueNow != rDueNow { return lDueNow }
                let lBucket = lDay < today ? today : lDay
                let rBucket = rDay < today ? today : rDay
                if lBucket != rBucket { return lBucket < rBucket }
                if lUntouched != rUntouched { return !lUntouched }
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lDay != rDay { return lDay < rDay }
            }
            return lhs.text < rhs.text
        }
    }

    private static func shortMonthDay(_ day: StudyDay) -> String {
        let parts = day.rawValue.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), let d = Int(parts[2]) else {
            return day.rawValue
        }
        return "\(month)月\(d)日"
    }

    var activePrintTitleHint: String? {
        let chosen = selectedDictationLessons
        guard !chosen.isEmpty else { return nil }
        if chosen.count == 1, let only = chosen.first {
            return Self.formattedLessonDisplayTitle(only)
        }
        let nums = chosen.prefix(3).map { "第\($0.lessonNo)课" }.joined(separator: "、")
        let suffix = chosen.count > 3 ? "等共\(chosen.count)课" : ""
        return "选课合并（\(nums)\(suffix)）"
    }

    func lessonQuestionCount(_ lesson: DictationLesson) -> Int {
        lesson.words.count + lesson.pinyinItems.count + lesson.polyphoneItems.count
    }

    func applySelectedDictationLessons(_ ids: Set<String>) {
        let validIds = Set(selectableDictationLessons.map(\.id))
        selectedDictationLessonIds = ids.intersection(validIds)
    }

    func clearSelectedDictationLessons() {
        selectedDictationLessonIds = []
    }

    func wordSourceSummary(
        for poolWord: DictationWord?,
        lessonId: String? = nil,
        isReview: Bool = false,
        isPest: Bool = false
    ) -> DictationWordSourceSummary {
        let effectiveLessonId = lessonId ?? poolWord?.lessonId
        let lesson = effectiveLessonId.flatMap { lid in snapshot.lessons.first(where: { $0.id == lid }) }
        return DictationWordSourceSummary.resolve(
            poolWord: poolWord,
            lesson: lesson,
            isReview: isReview,
            isPest: isPest
        )
    }

    private func wordItems(_ prompts: [TodayDictationPrompt]) -> [ChineseStudyDictationItem] {
        let wordById = Dictionary(snapshot.words.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wordByText = Dictionary(snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })
        let lessonById = Dictionary(snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pestKeys = Set(XiaoyaOSKernel.shared.growth.snapshot.activePests.map(\.refKey))
        return prompts.map { prompt in
            let pool = prompt.poolWordId.flatMap { wordById[$0] } ?? wordByText[prompt.text]
            let effectiveLessonId = prompt.lessonId ?? pool?.lessonId
            let lesson = effectiveLessonId.flatMap { lessonById[$0] }
            let py = (pool?.pinyin.isEmpty == false) ? pool!.pinyin : Self.lookupPinyin(for: prompt.text)
            let ctx: String = {
                if let c = pool?.contextWord, !c.isEmpty { return c }
                if let lesson { return lesson.title }
                return Self.lookupContextWord(for: prompt.text)
            }()
            let summary = DictationWordSourceSummary.resolve(
                poolWord: pool,
                lesson: lesson,
                isReview: prompt.isReview,
                isPest: pestKeys.contains(prompt.text)
            )
            return ChineseStudyDictationItem(
                text: prompt.text,
                pinyin: py,
                contextWord: ctx,
                poolWordId: prompt.poolWordId ?? pool?.id,
                lessonId: effectiveLessonId,
                sourceSummary: summary
            )
        }
    }

    var todayCheckinLessonTitles: [String] {
        snapshot.lessons
            .filter { $0.scheduledDay == snapshot.day && $0.mode == .checkinOnly && $0.status == .pending }
            .map { $0.title.split(separator: " ").first.map(String.init) ?? $0.title }
    }

    var todayScheduledWordLessonTitles: [String] {
        snapshot.lessons
            .filter {
                $0.scheduledDay == snapshot.day
                    && $0.status != .skipped
                    && !($0.status == .completed && $0.completedDay != nil && $0.completedDay! < snapshot.day)
            }
            .sorted { $0.lessonNo < $1.lessonNo }
            .map(\.title)
    }

    var activeYesterdayFix: ChineseStudyYesterdayFixState? {
        snapshot.yesterdayFix
    }

    var todaySubmittedDictationItems: [DictationSessionItem] {
        snapshot.todaySession.items
    }

    var todayDictationWrongTexts: [String] {
        todaySubmittedDictationItems
            .filter { $0.kidWrong || $0.parentOverrideWrong }
            .map(\.text)
    }

    var todayDictationCorrectCount: Int {
        todaySubmittedDictationItems
            .filter { !$0.kidWrong && !$0.parentOverrideWrong }
            .count
    }

    var isRecitationHomeDone: Bool {
        if !completedRecitationTodayIds.isEmpty && recitationPendingDueCount == 0 {
            return true
        }
        return !recitationItems.isEmpty && dueRecitationIds.isEmpty && !completedRecitationTodayIds.isEmpty
    }

    var totalHomeTasks: Int {
        2
    }

    var completedHomeTasks: Int {
        var count = 0
        if snapshot.todaySession.submitted { count += 1 }
        if isRecitationHomeDone { count += 1 }
        return count
    }

    struct HomeNextStep: Equatable {
        let title: String
        let icon: String
    }

    var recommendedHomeNextStep: HomeNextStep {
        if !snapshot.todaySession.submitted {
            let activeCount = activeDictationWorkout.count
            if activeCount > 0 {
                let prefix = isCustomLessonSelectionActive ? "第 1 步：选课默写" : "第 1 步：开始默写"
                return HomeNextStep(title: "\(prefix)（\(activeCount) 题）", icon: "play.fill")
            }
            return HomeNextStep(title: "第 1 步：语音录生词", icon: "mic.fill")
        }
        if !isRecitationHomeDone {
            if let firstDueId = todayFocusedRecitationIds.first,
               let item = recitationItems.first(where: { $0.id == firstDueId }) {
                return HomeNextStep(title: "第 2 步：背《\(item.title)》", icon: "text.book.closed.fill")
            }
            if let first = recitationItems.first {
                return HomeNextStep(title: "第 2 步：读《\(first.title)》", icon: "text.book.closed.fill")
            }
            return HomeNextStep(title: "第 2 步：诗文背默", icon: "text.book.closed.fill")
        }
        if !todaySubmittedDictationItems.isEmpty {
            return HomeNextStep(title: "查看今日默写成绩单", icon: "doc.text.magnifyingglass")
        }
        return HomeNextStep(title: "逛逛词库与诗文", icon: "books.vertical.fill")
    }

    func performRecommendedHomeNextStep() {
        if !snapshot.todaySession.submitted {
            if activeDictationWorkout.count > 0 {
                startDictation()
            } else {
                prepareWordEntryStudio()
            }
            return
        }
        if !isRecitationHomeDone {
            openRecitationWorkspace()
            return
        }
        if !todaySubmittedDictationItems.isEmpty {
            showTodayDictationReport = true
        } else {
            screen = .wordBank
        }
    }

    func startRedictationFromTodayReport(wrongOnly: Bool) {
        let workout = DictationWorkout.replay(todaySubmittedDictationItems, wrongOnly: wrongOnly)
        guard workout.count > 0 else { return }
        showTodayDictationReport = false
        let comebackLessonIds: [String] = {
            if !activeSessionLessonIds.isEmpty { return activeSessionLessonIds }
            return snapshot.lessons
                .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                .map(\.id)
        }()
        prepareDictation(workout, isComeback: true, lessonIds: comebackLessonIds, lessonTitles: [], isCustomLessons: false)
    }

    // MARK: - Parent Word-Bank Management & P0 Today Selection

    func unlockParentWordManager(onUnlocked: (() -> Void)? = nil) {
        if isParentWordManagerUnlocked {
            onUnlocked?()
            return
        }
        guard let requestParentPinAuth else {
            isParentWordManagerUnlocked = true
            onUnlocked?()
            return
        }
        requestParentPinAuth { [weak self] granted in
            guard let self, granted else { return }
            self.isParentWordManagerUnlocked = true
            self.showBanner("已进入家长词库管理模式")
            onUnlocked?()
        }
    }

    func lockParentWordManager() {
        isParentWordManagerUnlocked = false
        showBanner("已退出家长管理模式")
    }

    private func upsertLocalWord(_ updated: DictationWord) {
        if updated.exercise != nil {
            var exercises = snapshot.exerciseReviews ?? []
            if let idx = exercises.firstIndex(where: { $0.id == updated.id }) {
                exercises[idx] = updated
            } else {
                exercises.append(updated)
            }
            snapshot.exerciseReviews = exercises
        } else {
            if let idx = snapshot.words.firstIndex(where: { $0.id == updated.id }) {
                snapshot.words[idx] = updated
            } else {
                snapshot.words.insert(updated, at: 0)
            }
        }
    }

    private func removeLocalWords(ids: Set<String>) {
        snapshot.words.removeAll { ids.contains($0.id) }
        if var exercises = snapshot.exerciseReviews {
            exercises.removeAll { ids.contains($0.id) }
            snapshot.exerciseReviews = exercises
        }
    }

    @discardableResult
    func parentAddWords(
        rawText: String = "",
        entries: [PlatformChineseStudyWordCreateEntry] = [],
        source: DictationWordSource = .lessonImport,
        pinToday: Bool = false,
        gradeTerm: String = "",
        unitTag: String = "",
        lessonTag: String = "",
        wordKind: String = "vocab",
        lessonId: String? = nil
    ) async -> Bool {
        guard !isMutatingParentWords else { return false }
        isMutatingParentWords = true
        defer { isMutatingParentWords = false }

        if scope != nil {
            do {
                let res = try await pairing.addChineseStudyParentWords(
                    rawText: rawText,
                    entries: entries,
                    source: source.rawValue,
                    day: snapshot.day,
                    pinToday: pinToday,
                    gradeTerm: gradeTerm,
                    unitTag: unitTag,
                    lessonTag: lessonTag,
                    wordKind: wordKind,
                    lessonId: lessonId
                )
                if let savedWords = res.words {
                    for w in savedWords { upsertLocalWord(w) }
                }
                persistSnapshot()
                await loadAndRefresh()
                await homework?.refresh()
                showBanner(pinToday ? "已添加 \(res.count) 个词并加入今日默写" : "已添加 \(res.count) 个词到词库")
                return true
            } catch {
                showBanner("添加失败：\(error.localizedDescription)")
                return false
            }
        } else {
            let parsedFromText = BulkWordParser.parse(rawText).map { PlatformChineseStudyWordCreateEntry(text: $0) }
            let allEntries = entries + parsedFromText
            guard !allEntries.isEmpty else { return false }
            for entry in allEntries {
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let word = DictationWord(
                    id: "dw_\(UUID().uuidString.prefix(12).lowercased())",
                    text: text,
                    pinyin: (entry.pinyin?.isEmpty == false ? entry.pinyin! : Self.lookupPinyin(for: text)),
                    contextWord: entry.contextWord ?? "",
                    tip: entry.tip ?? "",
                    lessonId: entry.lessonId ?? lessonId,
                    gradeTerm: entry.gradeTerm ?? gradeTerm,
                    unitTag: entry.unitTag ?? unitTag,
                    lessonTag: entry.lessonTag ?? lessonTag,
                    wordKind: entry.wordKind ?? wordKind,
                    confusableGroup: entry.confusableGroup ?? "",
                    sources: [source],
                    status: .active,
                    srsStage: 0,
                    nextReviewDay: pinToday ? snapshot.day : snapshot.day.addingDays(1),
                    pinnedDay: pinToday ? snapshot.day : nil,
                    wrongCount: source == .dictationError ? 1 : 0,
                    lastWrongDay: source == .dictationError ? snapshot.day : nil
                )
                upsertLocalWord(word)
            }
            persistSnapshot()
            showBanner(pinToday ? "已添加 \(allEntries.count) 个词并加入今日默写" : "已添加 \(allEntries.count) 个词到词库")
            return true
        }
    }

    @discardableResult
    func parentUpdateWord(wordId: String, patch: PlatformChineseStudyWordPatchRequest, successMessage: String? = nil) async -> Bool {
        guard !isMutatingParentWords else { return false }
        isMutatingParentWords = true
        defer { isMutatingParentWords = false }

        if scope != nil {
            do {
                let updated = try await pairing.updateChineseStudyWord(wordId: wordId, patch: patch)
                upsertLocalWord(updated)
                persistSnapshot()
                await homework?.refresh()
                await loadDictationCalendar()
                if let successMessage { showBanner(successMessage) }
                return true
            } catch {
                showBanner("保存失败：\(error.localizedDescription)")
                return false
            }
        } else {
            guard let idx = snapshot.words.firstIndex(where: { $0.id == wordId }) else { return false }
            var w = snapshot.words[idx]
            if let t = patch.text, !t.isEmpty { w.text = t }
            if let py = patch.pinyin { w.pinyin = py }
            if let ctx = patch.contextWord { w.contextWord = ctx }
            if let tip = patch.tip { w.tip = tip }
            if let g = patch.gradeTerm { w.gradeTerm = g }
            if let u = patch.unitTag { w.unitTag = u }
            if let l = patch.lessonTag { w.lessonTag = l }
            if let k = patch.wordKind { w.wordKind = k }
            if let cg = patch.confusableGroup { w.confusableGroup = cg }
            if let st = patch.status, let parsed = DictationWordStatus(rawValue: st) { w.status = parsed }
            if let stage = patch.srsStage { w.srsStage = max(0, stage) }
            if let nrd = patch.nextReviewDay { w.nextReviewDay = StudyDay(nrd) }
            if patch.action == "pin_today" {
                if w.status == .ignored { w.status = .active }
                w.pinnedDay = snapshot.day
            } else if patch.action == "unpin_today" {
                w.pinnedDay = nil
            } else if patch.action == "retest" {
                w.status = .active
                w.srsStage = 0
                w.nextReviewDay = snapshot.day
                w.pinnedDay = snapshot.day
                w.lastAdvancedDay = nil
            }
            snapshot.words[idx] = w
            persistSnapshot()
            if let successMessage { showBanner(successMessage) }
            return true
        }
    }

    @discardableResult
    func parentDeleteWord(wordId: String, wordText: String) async -> Bool {
        guard !isMutatingParentWords else { return false }
        isMutatingParentWords = true
        defer { isMutatingParentWords = false }

        if scope != nil {
            do {
                _ = try await pairing.deleteChineseStudyWord(wordId: wordId)
                removeLocalWords(ids: [wordId])
                persistSnapshot()
                await homework?.refresh()
                await loadDictationCalendar()
                showBanner("已删除「\(XiaoyaTextSanitizer.clean(wordText))」")
                return true
            } catch {
                showBanner("删除失败：\(error.localizedDescription)")
                return false
            }
        } else {
            removeLocalWords(ids: [wordId])
            persistSnapshot()
            showBanner("已删除「\(XiaoyaTextSanitizer.clean(wordText))」")
            return true
        }
    }

    @discardableResult
    func parentBatchActionWords(action: String, wordIds: [String], successMessage: String) async -> Bool {
        let uniqueIds = Array(Set(wordIds))
        guard !uniqueIds.isEmpty, !isMutatingParentWords else { return false }
        isMutatingParentWords = true
        defer { isMutatingParentWords = false }

        if scope != nil {
            do {
                let res = try await pairing.batchActionChineseStudyWords(
                    action: action,
                    wordIds: uniqueIds,
                    day: snapshot.day
                )
                if action == "delete" {
                    removeLocalWords(ids: Set(res.deletedIds ?? uniqueIds))
                } else if let updated = res.words {
                    for w in updated { upsertLocalWord(w) }
                }
                if onlyPinnedDictationMode && pinnedWordsForToday.isEmpty {
                    onlyPinnedDictationMode = false
                }
                persistSnapshot()
                await homework?.refresh()
                await loadDictationCalendar()
                showBanner(successMessage)
                return true
            } catch {
                showBanner("操作失败：\(error.localizedDescription)")
                return false
            }
        } else {
            let idSet = Set(uniqueIds)
            if action == "delete" {
                removeLocalWords(ids: idSet)
            } else {
                for idx in snapshot.words.indices where idSet.contains(snapshot.words[idx].id) {
                    switch action {
                    case "pin_today":
                        if snapshot.words[idx].status == .ignored { snapshot.words[idx].status = .active }
                        snapshot.words[idx].pinnedDay = snapshot.day
                    case "unpin_today":
                        snapshot.words[idx].pinnedDay = nil
                    case "retest":
                        snapshot.words[idx].status = .active
                        snapshot.words[idx].srsStage = 0
                        snapshot.words[idx].nextReviewDay = snapshot.day
                        snapshot.words[idx].pinnedDay = snapshot.day
                        snapshot.words[idx].lastAdvancedDay = nil
                    case "mark_mastered":
                        snapshot.words[idx].status = .mastered
                        snapshot.words[idx].nextReviewDay = nil
                        snapshot.words[idx].pinnedDay = nil
                    case "mark_ignored":
                        snapshot.words[idx].status = .ignored
                        snapshot.words[idx].nextReviewDay = nil
                        snapshot.words[idx].pinnedDay = nil
                    default:
                        break
                    }
                }
            }
            if onlyPinnedDictationMode && pinnedWordsForToday.isEmpty {
                onlyPinnedDictationMode = false
            }
            persistSnapshot()
            showBanner(successMessage)
            return true
        }
    }

    /// Instant Dock quick-action: jump straight into today's dictation (or today's completed report if done, or word entry if empty).
    func openQuickTodayDictation() {
        stopDictationPlayback()
        stopRecitationPlayback()
        selectedDictationLessonIds = []
        showWordEntrySheet = false
        showTodayDictationReport = false
        if hasCompletedInitialLoad {
            dispatchQuickTodayDictationNow()
        } else {
            screen = .home
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.loadAndRefresh()
                self.dispatchQuickTodayDictationNow()
            }
        }
    }

    private func dispatchQuickTodayDictationNow() {
        if todayWorkout.count > 0 {
            startDictation()
        } else if snapshot.todaySession.submitted && !todaySubmittedDictationItems.isEmpty {
            screen = .home
            showTodayDictationReport = true
        } else {
            screen = .home
            prepareWordEntryStudio()
            showBanner("今天还没有词单，先开口说或拍课本加几个词吧")
        }
    }

    // MARK: - Accompanied Reading Plan Runtime

    func openQuickTodayReading(taskId: String? = nil) {
        showReadingLibrary(nil)
        stopDictationPlayback()
        stopRecitationPlayback()
        stopVoiceNoteCapture()
        inspectingStrokeWord = nil
        showWordEntrySheet = false
        showTodayDictationReport = false
        if readingHomeworkTaskId != taskId || (readingToday != nil && readingToday?.day != Self.localToday().rawValue) {
            resetReading(taskId: taskId)
        }
        screen = .reading
        startReadingRefreshIfNeeded()
    }

    func stopReadingMedia() {
        showReadingLibrary(nil)
        readingMediaStopSignal &+= 1
    }

    /// A library visit never replaces the assignment, its answers or its submission ID.
    func showReadingLibrary(_ route: PlatformReadingLibraryRoute?) {
        guard route != nil || readingLibraryRoute != nil else { return }
        readingLibraryTask?.cancel()
        readingLibraryTask = nil
        readingLibraryPage = nil
        readingLibraryError = nil
        readingLibraryRoute = route
        guard let route else {
            // The assignment may have finished loading after the child entered the library.
            if let opened = readingLibraryOpenedAt, let started = readingStartedAt {
                let pausedSeconds = Date().timeIntervalSince(max(opened, started))
                readingStartedAt = started.addingTimeInterval(max(0, pausedSeconds))
            }
            readingLibraryOpenedAt = nil
            return
        }
        if readingLibraryOpenedAt == nil { readingLibraryOpenedAt = Date() }
        let expectedScope = scope
        readingLibraryTask = Task { [weak self, pairing] in
            do {
                let page = try await pairing.fetchReadingLibrary(route)
                let baseURL = await pairing.activeDeviceRelayCredentials()?.baseURL
                guard !Task.isCancelled, let self, scope == expectedScope, readingLibraryRoute == route else { return }
                readingBaseURL = baseURL
                readingLibraryPage = page
            } catch {
                guard !Task.isCancelled, let self, scope == expectedScope, readingLibraryRoute == route else { return }
                readingLibraryError = error.localizedDescription
            }
        }
    }

    func resolveReadingMediaURL(_ path: String) -> URL? {
        if let direct = URL(string: path), direct.scheme != nil {
            return direct
        }
        guard let base = readingBaseURL else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    @discardableResult
    private func startReadingRefreshIfNeeded() -> Task<Void, Never> {
        if let existing = readingRefreshTask {
            return existing
        }
        let expectedScope = scope
        let taskId = UUID()
        readingRefreshTaskId = taskId
        isLoadingReading = true
        readingError = nil
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performRefreshReadingToday(expectedScope: expectedScope, taskId: taskId)
        }
        readingRefreshTask = task
        return task
    }

    func refreshReadingToday() async {
        let task = startReadingRefreshIfNeeded()
        await task.value
    }

    private func performRefreshReadingToday(expectedScope: PlatformGrowthScope?, taskId: UUID) async {
        guard scope == expectedScope, readingRefreshTaskId == taskId else { return }
        let homeworkTaskId = readingHomeworkTaskId
        defer {
            if readingRefreshTaskId == taskId {
                readingRefreshTask = nil
                readingRefreshTaskId = nil
                if scope == expectedScope {
                    isLoadingReading = false
                }
            }
        }
        if let creds = await pairing.activeDeviceRelayCredentials() {
            guard scope == expectedScope, readingRefreshTaskId == taskId else { return }
            readingBaseURL = creds.baseURL
        }
        do {
            let today = try await pairing.fetchReadingToday(day: Self.localToday().rawValue, taskId: homeworkTaskId)
            guard scope == expectedScope, readingRefreshTaskId == taskId else { return }
            let keepDraft = today.submissionID != nil
                && readingToday?.submissionID == today.submissionID
                && today.chapter?.questions == readingQuiz.questions
                && (today.status == "pending" || (readingSubmitted && today.status == "completed"))
            readingToday = today
            let serverAddedWords = Set(today.chapter?.words.filter(\.inWordBank).map(\.text) ?? [])
            if keepDraft {
                readingAddedWords.formUnion(serverAddedWords)
                if readingStartedAt == nil {
                    readingStartedAt = Date()
                }
            } else {
                resetReadingProgress()
                readingAddedWords = serverAddedWords
                readingStartedAt = Date()
            }
        } catch {
            guard scope == expectedScope, readingRefreshTaskId == taskId else { return }
            if case PlatformPairingError.rejected(code: "READING_SCHEDULE_CHANGED", message: _) = error {
                resetReading(taskId: homeworkTaskId)
            }
            readingError = error.localizedDescription
        }
    }

    func addReadingWordToBank(_ word: PlatformReadingWord) async {
        guard readingLibraryRoute == nil, !word.text.isEmpty else { return }
        guard !readingAddedWords.contains(word.text),
              !word.inWordBank,
              !readingAddingWords.contains(word.text) else { return }
        let context = readingContext
        let effectiveDay = (readingToday?.day.isEmpty == false ? readingToday?.day : nil) ?? Self.localToday().rawValue
        let bookTitle = readingToday?.book?.title ?? ""
        let chapterTitle = readingToday?.chapter?.title ?? ""
        readingAddingWords.insert(word.text)
        defer {
            if readingContext == context {
                readingAddingWords.remove(word.text)
            }
        }
        let req = PlatformReadingAddWordRequest(
            text: word.text,
            pinyin: word.pinyin,
            meaning: word.meaning,
            bookTitle: bookTitle,
            chapterTitle: chapterTitle,
            day: effectiveDay
        )
        do {
            let resp = try await pairing.addReadingWord(req)
            guard readingContext == context else { return }
            readingAddedWords.insert(word.text)
            if var today = readingToday, var ch = today.chapter,
               let idx = ch.words.firstIndex(where: { $0.text == word.text }) {
                ch.words[idx].inWordBank = true
                today.chapter = ch
                readingToday = today
            }
            let displayWord = XiaoyaTextSanitizer.clean(word.text)
            if resp.alreadyExists {
                showBanner("「\(displayWord)」已在默写词库中")
            } else {
                showBanner("已将「\(displayWord)」加入默写词库")
            }
            await loadAndRefresh()
        } catch {
            guard readingContext == context else { return }
            showBanner("加入词库失败：\(error.localizedDescription)")
        }
    }

    func openReadingQuiz() {
        guard !isSubmittingReading, readingLibraryRoute == nil, let today = readingToday,
              today.submissionID != nil, let chapter = today.chapter, !chapter.questions.isEmpty else { return }
        if readingQuiz.questions != chapter.questions {
            readingQuiz = PlatformReadingQuizDraft(questions: chapter.questions)
        }
        stopReadingMedia()
        readingQuizPresented = true
        // A parent may have bound or replaced the original while the child was reading.
        // Refresh the page references without discarding choices for unchanged questions.
        startReadingRefreshIfNeeded()
    }

    func readingPage(_ page: PlatformReadingSourcePage) async throws -> Data {
        guard let day = activeReadingQuiz, let chapter = day.chapter,
              chapter.sourcePages?.contains(page) == true else { throw CancellationError() }
        let context = readingContext
        let data = try await pairing.fetchReadingPage(chapterID: chapter.id, page: page)
        try Task.checkCancellation()
        guard context == readingContext, activeReadingQuiz?.submissionID == day.submissionID,
              activeReadingQuiz?.chapter?.sourcePages?.contains(page) == true else { throw CancellationError() }
        return data
    }

    func pauseReadingQuiz() {
        guard !isSubmittingReading else { return }
        readingQuizPresented = false
    }

    func selectReadingAnswer(questionIndex: Int, optionIndex: Int) {
        guard activeReadingQuiz?.status == "pending", !readingSubmitted, !isSubmittingReading else { return }
        readingQuiz.choose(questionIndex: questionIndex, optionIndex: optionIndex)
    }

    func submitReadingSession(for today: PlatformReadingTodayResponse) async {
        guard readingLibraryRoute == nil, !isSubmittingReading, lastReadingSubmitResponse == nil,
              let sessionId = today.submissionID, readingToday?.submissionID == sessionId,
              readingToday?.status == "pending",
              let book = today.book,
              let chapter = today.chapter, chapter.questions == readingToday?.chapter?.questions else { return }
        let answers: [PlatformReadingAnswerInput]
        if chapter.questions.isEmpty {
            answers = []
        } else {
            guard activeReadingQuiz?.submissionID == sessionId,
                  let checked = readingQuiz.checkedAnswers else { return }
            answers = checked
        }
        let expectedScope = scope
        let context = readingContext
        let homeworkTaskId = readingHomeworkTaskId
        isSubmittingReading = true
        readingSubmitFailed = false
        defer {
            if readingContext == context {
                isSubmittingReading = false
            }
        }
        let durationSeconds = max(0, Int(Date().timeIntervalSince(readingStartedAt ?? Date())))
        let payload = PlatformReadingSessionRequest(
            sessionId: sessionId,
            day: today.day,
            scheduleId: today.scheduleId,
            bookId: book.id,
            chapterId: chapter.id,
            usedAudio: readingUsedAudio,
            usedVideo: readingUsedVideo,
            durationSeconds: durationSeconds,
            answers: answers,
            addedWords: Array(readingAddedWords).sorted()
        )
        do {
            let resp = try await pairing.submitReadingSession(payload)
            guard scope == expectedScope else { return }
            if readingContext == context {
                lastReadingSubmitResponse = resp
                if let refreshed = try? await pairing.fetchReadingToday(day: today.day, taskId: homeworkTaskId),
                   readingContext == context, refreshed.submissionID == sessionId {
                    readingToday = refreshed
                }
            }
            guard scope == expectedScope else { return }
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
            await homework?.refresh()
            guard readingContext == context else { return }
            if resp.growthReward.qualified && !resp.growthReward.duplicate {
                showBanner("今日阅读完成！小芽能量 +\(resp.growthReward.energy)，星星 +\(resp.growthReward.stars)")
            } else {
                showBanner("今日阅读打卡完成！")
            }
        } catch {
            guard readingContext == context else { return }
            if case PlatformPairingError.rejected(code: "READING_SCHEDULE_CHANGED", message: let message) = error {
                resetReading(taskId: homeworkTaskId)
                readingError = message
                await homework?.refresh()
                return
            }
            readingSubmitFailed = true
            showBanner("提交阅读打卡失败：\(error.localizedDescription)")
        }
    }

    /// Instant Dock quick-action: jump straight into the live voice/photo word-entry studio.
    func openQuickWordEntry() {
        stopDictationPlayback()
        stopRecitationPlayback()
        showTodayDictationReport = false
        screen = .home
        prepareWordEntryStudio()
    }

    var currentDictationItem: ChineseStudyDictationItem? {
        guard dictationQueue.indices.contains(currentIndex) else { return nil }
        return dictationQueue[currentIndex]
    }

    var dictationExercises: [DictationExercise] {
        pinyinQueue.map { .pinyin(item: $0) } + polyphoneQueue.map(\.exercise)
    }

    var availableDictationSections: [ChineseDictationSection] {
        var res: [ChineseDictationSection] = []
        if !dictationQueue.isEmpty { res.append(.words) }
        if !pinyinQueue.isEmpty { res.append(.pinyin) }
        if !polyphoneQueue.isEmpty { res.append(.polyphone) }
        return res
    }

    var currentPinyinItem: LessonPinyinItem? {
        guard pinyinQueue.indices.contains(pinyinIndex) else { return nil }
        return pinyinQueue[pinyinIndex]
    }

    var currentPolyphoneItem: LessonPolyphoneItem? {
        guard polyphoneQueue.indices.contains(polyphoneIndex) else { return nil }
        return polyphoneQueue[polyphoneIndex].item
    }

    // MARK: - Task 1: Yesterday's 1 Fix Char

    func toggleYesterdayFixDone() {
        guard var fix = snapshot.yesterdayFix else { return }
        fix.practicedToday.toggle()
        snapshot.yesterdayFix = fix
        if fix.practicedToday {
            if !snapshot.practicedFixRecordIds.contains(fix.recordId) {
                snapshot.practicedFixRecordIds.append(fix.recordId)
            }
            if scope == nil {
                _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                    sourceAppId: "chinese-dictation",
                    kind: "yesterday_fix",
                    minutes: 2,
                    energy: 1,
                    stars: 0,
                    note: "练写「\(fix.fixChar.char)」\(fix.fixChar.practiceCount)遍",
                    eventId: "chinese-fix-\(snapshot.day.rawValue)-\(fix.recordId)"
                )
            } else if !fix.recordId.hasPrefix("seed-") {
                let payload = ChineseStudyYesterdayFixPayload(recordId: fix.recordId, day: snapshot.day)
                enqueueOutbox(eventId: "fix-\(snapshot.day.rawValue)-\(fix.recordId)", kind: .completeYesterdayFix, encodable: payload)
            }
            showBanner("真棒！「\(fix.fixChar.char)」练完啦，小芽能量 +1")
        }
        persistSnapshot()
    }

    // MARK: - Task 2: Paper-Pencil Dictation

    func startDictation() {
        activeFinalSprintDay = nil
        activeFinalSprintSubKind = nil
        if onlyPinnedDictationMode && !pinnedWordsForToday.isEmpty {
            prepareDictation(
                activeDictationWorkout,
                isComeback: false,
                lessonIds: [],
                lessonTitles: ["家长今日指定词单"],
                isCustomLessons: true
            )
            return
        }
        let chosen = selectedDictationLessons
        if !chosen.isEmpty {
            let titles = chosen.map { Self.formattedLessonDisplayTitle($0) }
            prepareDictation(
                activeDictationWorkout,
                isComeback: false,
                lessonIds: chosen.map(\.id),
                lessonTitles: titles,
                isCustomLessons: true
            )
        } else {
            let todayIds = snapshot.lessons
                .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                .map(\.id)
            prepareDictation(
                todayWorkout,
                isComeback: false,
                lessonIds: todayIds,
                lessonTitles: todayScheduledWordLessonTitles,
                isCustomLessons: false
            )
        }
    }

    private func loadWorkout(_ workout: DictationWorkout) {
        dictationQueue = wordItems(workout.words)
        pinyinQueue = workout.pinyin
        polyphoneQueue = workout.polyphones
    }

    private func prepareDictation(
        _ workout: DictationWorkout,
        isComeback: Bool,
        lessonIds: [String] = [],
        lessonTitles: [String] = [],
        isCustomLessons: Bool = false
    ) {
        stopDictationPlayback()
        loadWorkout(workout)
        currentIndex = 0
        pinyinIndex = 0
        polyphoneIndex = 0
        isWordMasked = true
        gradeMarks = [:]
        aiDictationGrade = nil
        lastDictationReward = nil
        isComebackSession = isComeback
        activeSessionLessonIds = lessonIds
        activeSessionLessonTitles = lessonTitles
        activeSessionIsCustomLessons = isCustomLessons
        dictationSection = availableDictationSections.first ?? .words
        isAutoPlaying = false
        dictationPhase = .ready
        screen = .dictation
    }

    func beginDictationSpeaking() {
        guard screen == .dictation else { return }
        dictationPhase = .speak
        guard !availableDictationSections.isEmpty else { return }
        let isAuto = snapshot.rules.dictationAdvanceMode == .auto
        isAutoPlaying = isAuto
        presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
        if !dictationQueue.isEmpty {
            startDictationPrefetch(words: dictationQueue.map { spokenDictationPrompt(for: $0) })
        }
    }

    /// Adds words from kid voice / photo extraction / manual input into local pool + platform backend.
    @discardableResult
    func addWordsFromKid(_ rawWords: [String], note: String = "孩子端录入") async -> Int {
        let cleaned = BulkWordParser.parse(rawWords.joined(separator: "、"))
        guard !cleaned.isEmpty else { return 0 }
        let existingTexts = Set(snapshot.words.map(\.text))
        var newlyAdded = 0
        for token in cleaned {
            if let idx = snapshot.words.firstIndex(where: { $0.text == token }) {
                if snapshot.words[idx].status != .active {
                    snapshot.words[idx].status = .active
                    snapshot.words[idx].nextReviewDay = snapshot.day
                    newlyAdded += 1
                }
            } else if !existingTexts.contains(token) {
                let word = DictationWord(
                    id: "dw_\(UUID().uuidString.prefix(12).lowercased())",
                    text: token,
                    pinyin: Self.lookupPinyin(for: token),
                    contextWord: Self.lookupContextWord(for: token),
                    sources: [.homeworkPinyin],
                    status: .active,
                    srsStage: 0,
                    nextReviewDay: snapshot.day
                )
                snapshot.words.append(word)
                newlyAdded += 1
            }
        }
        persistSnapshot()

        if scope != nil {
            do {
                _ = try await pairing.addChineseStudyWords(words: cleaned, day: snapshot.day, note: note)
                if let activeScope = scope,
                   let remote = try? await pairing.fetchChineseStudyToday(day: snapshot.day, scope: activeScope) {
                    snapshot = Self.rolloverToTodayIfNeeded(remote, today: snapshot.day)
                    persistSnapshot()
                }
                showBanner("已加入 \(cleaned.count) 个词到今日默写词库")
            } catch {
                // Persist offline addWords action to outbox so next online sync uploads them instead of wiping!
                let outboxPayload = ChineseStudyAddWordsPayload(words: cleaned, day: snapshot.day, note: note)
                enqueueOutbox(
                    eventId: "addwords-\(snapshot.day.rawValue)-\(UUID().uuidString.prefix(8).lowercased())",
                    kind: .addWords,
                    encodable: outboxPayload
                )
                showBanner("已先加入本机词库（\(cleaned.count) 词），联网后自动同步")
            }
        } else {
            showBanner("已加入 \(cleaned.count) 个词到今日默写词库")
        }
        return max(newlyAdded, cleaned.count)
    }

    func cancelActiveAITask() {
        activeAITask?.cancel()
        activeAITask = nil
        activeAITaskId = nil
        isRunningAI = false
        aiStatusText = ""
        aiGradingVisual = nil
    }

    func dismissAIGradingVisualAndContinue() {
        guard let state = aiGradingVisual else { return }
        let mode = state.mode
        let succeeded = state.isComplete && state.errorMessage == nil
        aiGradingVisual = nil
        isRunningAI = false
        aiStatusText = ""
        switch mode {
        case .extractWords:
            showWordEntrySheet = true
            if succeeded {
                let count = extractedWordCandidates.count
                if count == 0 {
                    voiceWordHint = "照片里没有识别到明显词语，可以直接开口说"
                    showBanner("照片里没有识别到明显词语，可以直接开口说")
                } else {
                    voiceWordHint = "已从课本识出 \(count) 个词语，点词卡可以微调"
                    showBanner("识取到 \(count) 个词语，核对后一键加入！")
                }
            }
        case .gradeDictation:
            dictationPhase = .grade
            screen = .dictation
            if succeeded, let graded = aiDictationGrade {
                showBanner("AI 批改完成：对 \(graded.correctCount)/\(graded.totalCount) 题，核对无误就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动批改，可直接逐题改判")
            }
        case .gradeRecitation:
            recitationPhase = .check
            recitationMode = .fullWrite
            screen = .recitation
            if succeeded, let graded = aiRecitationGrade {
                showBanner("诗词 AI 批改完成：对 \(graded.correctCount)/\(graded.totalCount) 项，核对无误就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动对答案，可逐项勾选对了或错了")
            }
        case .scoreHandwriting:
            handwritingStep = 1
            screen = .handwriting
            if succeeded, let total = snapshot.todayHandwriting.aiTotal {
                showBanner("AI 打分完成：\(total)/25 分，确认一下就可以交卷啦")
            } else if !succeeded {
                showBanner("已切换手动自评，可直接勾选五维得分")
            }
        }
    }

    private func applyAIStreamEvent(
        _ event: ChineseStudyAIStreamEvent,
        expectedScope: PlatformGrowthScope?,
        taskId: UUID
    ) {
        guard activeAITaskId == taskId, scope == expectedScope, var state = aiGradingVisual else { return }
        switch event {
        case let .stage(_, label, progress):
            state.stageLabel = label
            state.progress = max(state.progress, min(0.99, progress))
            aiStatusText = label
        case let .thinkingDelta(delta):
            let combined = state.thinkingText + delta
            state.thinkingText = combined.count > 1800 ? String(combined.suffix(1800)) : combined
        case let .firstImpression(imp):
            state.firstImpression = imp
        case let .pageStats(stats):
            state.pageStats = stats
        case let .wordItem(item):
            if let idx = state.gradedWords.firstIndex(where: { $0.text == item.text }) {
                state.gradedWords[idx] = item
            } else {
                state.gradedWords.append(item)
            }
        case let .recitationItem(item):
            if let idx = state.gradedRecitationItems.firstIndex(where: { $0.id == item.id }) {
                state.gradedRecitationItems[idx] = item
            } else {
                state.gradedRecitationItems.append(item)
            }
        case let .handwritingDimension(dimension, score, tag, checks, comment):
            if let idx = state.dimensions.firstIndex(where: { $0.key == dimension }) {
                state.dimensions[idx].score = score
                if !tag.isEmpty {
                    state.dimensions[idx].tag = tag
                }
                if let checks, checks.count == 4 {
                    state.dimensions[idx].checks = checks
                }
                if !comment.isEmpty {
                    state.dimensions[idx].comment = comment
                }
            }
            let scoredCount = state.dimensions.filter { $0.score != nil }.count
            if scoredCount > 0 {
                state.aiTotal = state.dimensions.compactMap(\.score).reduce(0, +)
            }
        case let .deduction(ann):
            if let idx = state.deductionAnnotations.firstIndex(where: { $0.index == ann.index }) {
                state.deductionAnnotations[idx] = ann
            } else {
                state.deductionAnnotations.append(ann)
                state.deductionAnnotations.sort { $0.index < $1.index }
            }
        case let .bestChar(best):
            if !state.bestChars.contains(where: { $0.char == best.char }) && state.bestChars.count < 3 {
                state.bestChars.append(best)
            }
        case let .fixChar(fix):
            state.fixChar = fix
        case let .tomorrowGoal(goal):
            if !state.tomorrowGoalOptions.contains(where: { $0.id == goal.id }) {
                state.tomorrowGoalOptions.append(goal)
            }
        case let .previousGoalCheck(check):
            state.previousGoalCheck = check
        case let .parentTip(tip):
            state.parentTip = tip
        case let .wordCandidate(candidate):
            if !state.extractedCandidates.contains(where: { $0.text == candidate.text }) {
                state.extractedCandidates.append(candidate)
            }
        }
        aiGradingVisual = state
    }

    func handleCapturedDictationPages(_ photos: [XiaoyaDeskCapturedPhoto]) {
        let pages = Array(photos.prefix(4))
        guard !pages.isEmpty else { return }
        let pagesData = pages.map(\.jpegData)
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        isRunningAI = true
        aiGradingVisual = .initial(mode: .gradeDictation, pagesData: pagesData)
        aiStatusText = pagesData.count > 1
            ? "小芽正在跨 \(pagesData.count) 页逐题批改你的默写纸…"
            : "小芽正在逐题批改你的默写纸…"
        let exercises = dictationExercises
        let targets = dictationQueue.map(\.text)
        activeAITask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.activeAITaskId == taskId {
                    self.isRunningAI = false
                    self.activeAITask = nil
                    self.activeAITaskId = nil
                }
            }
            do {
                let graded = try await self.pairing.streamAIGradeChineseDictation(
                    imagesData: pagesData,
                    targetWords: targets,
                    exercises: exercises,
                    onEvent: { [weak self] event in
                        await MainActor.run {
                            self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                        }
                    }
                )
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                self.gradeMarks = try graded.validatedMarks(targetWords: targets, exercises: exercises)
                self.aiDictationGrade = graded
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.gradedWords = graded.items
                    state.overallComment = graded.overallComment
                    state.stageLabel = "批改完成：对 \(graded.correctCount)/\(graded.totalCount) 题"
                    self.aiGradingVisual = state
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = false
                    state.errorMessage = "AI 批改暂不可用：\(error.localizedDescription)"
                    state.stageLabel = "AI 批改未能完成"
                    self.aiGradingVisual = state
                }
            }
        }
    }

    func handleCapturedRecitationPages(_ photos: [XiaoyaDeskCapturedPhoto]) {
        let pages = Array(photos.prefix(4))
        guard !pages.isEmpty, let item = selectedRecitation else { return }
        let pagesData = pages.map(\.jpegData)
        let activeAnns = activeRecitationAnnotations(for: item)
        let annTargets = activeAnns.map {
            ChineseRecitationAIGradeAnnotationTarget(
                index: $0.originalIndex,
                term: $0.annotation.term,
                meaning: $0.annotation.meaning
            )
        }
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        let expectedRecitationId = item.id
        isRunningAI = true
        aiGradingVisual = .initial(mode: .gradeRecitation, pagesData: pagesData)
        aiStatusText = pagesData.count > 1
            ? "小芽正在跨 \(pagesData.count) 页逐项批改《\(item.title)》…"
            : "小芽正在逐项批改《\(item.title)》…"
        activeAITask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.activeAITaskId == taskId {
                    self.isRunningAI = false
                    self.activeAITask = nil
                    self.activeAITaskId = nil
                }
            }
            do {
                let graded = try await self.pairing.streamAIGradeChineseRecitation(
                    imagesData: pagesData,
                    title: item.title,
                    author: item.author,
                    bodyLines: item.bodyLines,
                    annotations: annTargets,
                    onEvent: { [weak self] event in
                        await MainActor.run {
                            self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                        }
                    }
                )
                guard !Task.isCancelled,
                      self.activeAITaskId == taskId,
                      self.scope == expectedScope,
                      self.selectedRecitation?.id == expectedRecitationId else { return }
                self.applyRecitationAIGrade(graded, for: item)
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = true
                    state.progress = 1.0
                    state.gradedRecitationItems = graded.items
                    state.overallComment = graded.overallComment
                    state.stageLabel = "批改完成：对 \(graded.correctCount)/\(graded.totalCount) 项"
                    self.aiGradingVisual = state
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                if var state = self.aiGradingVisual {
                    state.isScanning = false
                    state.isComplete = false
                    state.errorMessage = "诗词 AI 批改暂不可用：\(error.localizedDescription)"
                    state.stageLabel = "AI 批改未能完成"
                    self.aiGradingVisual = state
                }
            }
        }
    }

    func handleCapturedPhoto(_ photo: XiaoyaDeskCapturedPhoto, mode: ChineseStudyCaptureMode) {
        if mode == .gradeDictation {
            handleCapturedDictationPages([photo])
            return
        }
        if mode == .gradeRecitation {
            handleCapturedRecitationPages([photo])
            return
        }
        activeCaptureMode = nil
        activeAITask?.cancel()
        let taskId = UUID()
        activeAITaskId = taskId
        let expectedScope = scope
        isRunningAI = true
        aiGradingVisual = .initial(mode: mode, imageData: photo.jpegData, paperType: mode == .scoreHandwriting ? selectedPaperType : "")
        switch mode {
        case .extractWords:
            aiStatusText = "小芽正在从照片中识取生字词语…"
            activeAITask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.activeAITaskId == taskId {
                        self.isRunningAI = false
                        self.activeAITask = nil
                        self.activeAITaskId = nil
                    }
                }
                do {
                    let candidates = try await self.pairing.streamExtractChineseStudyWords(
                        imageData: photo.jpegData,
                        mimeType: photo.mimeType,
                        onEvent: { [weak self] event in
                            await MainActor.run {
                                self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                            }
                        }
                    )
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    self.extractedWordCandidates = candidates
                    self.selectedExtractedWords = Set(candidates.map(\.text))
                    self.appendPhotoExtractedWordsToStage(candidates)
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = true
                        state.progress = 1.0
                        state.extractedCandidates = candidates
                        state.stageLabel = candidates.isEmpty ? "未识别到明显词语" : "已识取 \(candidates.count) 个词语"
                        state.overallComment = candidates.isEmpty
                            ? "照片里没有识别到明显词语，可以直接开口说或手动输入。"
                            : "已定位并识取 \(candidates.count) 个词语，确认后即可加入词库。"
                        self.aiGradingVisual = state
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = false
                        state.errorMessage = "识词失败：\(error.localizedDescription)"
                        state.stageLabel = "识词未能完成"
                        self.aiGradingVisual = state
                    }
                }
            }

        case .gradeDictation, .gradeRecitation:
            break

        case .scoreHandwriting:
            aiStatusText = "小芽正在按 25 分五维量表批改作业本…"
            let checkId = snapshot.todayHandwriting.checkId
            let day = snapshot.day
            let chosenPaper = selectedPaperType
            activeAITask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.activeAITaskId == taskId {
                        self.isRunningAI = false
                        self.activeAITask = nil
                        self.activeAITaskId = nil
                    }
                }
                do {
                    // Upload photo first so parents can inspect the exact page in Admin too
                    if let uploadedURL = try? await self.pairing.uploadChineseHandwritingPhoto(
                        checkId: checkId, day: day, imageData: photo.jpegData, mimeType: photo.mimeType
                    ) {
                        guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                        if !self.snapshot.todayHandwriting.photoURLs.contains(uploadedURL) {
                            self.snapshot.todayHandwriting.photoURLs.append(uploadedURL)
                        }
                    }
                    let scored = try await self.pairing.streamAIScoreChineseHandwriting(
                        checkId: checkId,
                        day: day,
                        imageData: photo.jpegData,
                        mimeType: photo.mimeType,
                        paperType: chosenPaper,
                        onEvent: { [weak self] event in
                            await MainActor.run {
                                self?.applyAIStreamEvent(event, expectedScope: expectedScope, taskId: taskId)
                            }
                        }
                    )
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    let resolvedPaper = !scored.paperType.isEmpty ? scored.paperType : chosenPaper
                    self.snapshot.todayHandwriting.paperType = resolvedPaper
                    self.snapshot.todayHandwriting.aiScores = scored.aiScores
                    self.snapshot.todayHandwriting.aiTotal = scored.aiTotal
                    self.snapshot.todayHandwriting.aiFeedback = ChineseStudyAIFeedback(
                        firstImpression: scored.firstImpression,
                        paperType: resolvedPaper,
                        tianzigeAlignMode: scored.tianzigeAlignMode,
                        pageStats: scored.pageStats,
                        dimensionChecks: scored.dimensionChecks,
                        dimensionTags: scored.dimensionTags,
                        dimensionComments: scored.dimensionComments,
                        deductionAnnotations: scored.deductionAnnotations,
                        bestChars: Array(scored.bestChars.prefix(3)),
                        suggestedFixChar: scored.suggestedFixChar,
                        nextFocusOneLiner: scored.nextFocusOneLiner,
                        tomorrowGoalOptions: scored.tomorrowGoalOptions,
                        previousGoalCheck: scored.previousGoalCheck,
                        parentTip: scored.parentTip,
                        overallComment: scored.overallComment,
                        anchorCountUsed: scored.anchorCountUsed
                    )
                    // Pre-fill selfScores, 20-checkbox dimChecks, bestChars, and kidFixChar from AI
                    self.snapshot.todayHandwriting.selfScores = scored.aiScores
                    for (dimKey, flags) in scored.dimensionChecks where flags.count == 4 {
                        switch dimKey {
                        case "grid": self.dimChecks[.grid] = flags
                        case "spacing": self.dimChecks[.spacing] = flags
                        case "structure": self.dimChecks[.structure] = flags
                        case "mainStroke", "main_stroke": self.dimChecks[.mainStroke] = flags
                        case "neatness": self.dimChecks[.neatness] = flags
                        default: break
                        }
                    }
                    if !scored.bestChars.isEmpty {
                        self.snapshot.todayHandwriting.bestChars = Array(scored.bestChars.prefix(3))
                    }
                    if let fix = scored.suggestedFixChar, !fix.char.isEmpty {
                        self.snapshot.todayHandwriting.kidFixChar = fix
                    }
                    self.persistSnapshot()
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = true
                        state.progress = 1.0
                        state.firstImpression = scored.firstImpression
                        state.paperType = resolvedPaper
                        state.tianzigeAlignMode = scored.tianzigeAlignMode
                        state.pageStats = scored.pageStats
                        state.deductionAnnotations = scored.deductionAnnotations
                        state.aiTotal = scored.aiTotal
                        state.anchorCountUsed = scored.anchorCountUsed
                        state.parentTip = scored.parentTip
                        state.overallComment = scored.overallComment
                        state.bestChars = Array(scored.bestChars.prefix(3))
                        state.fixChar = scored.suggestedFixChar
                        state.nextFocusOneLiner = scored.nextFocusOneLiner
                        state.tomorrowGoalOptions = scored.tomorrowGoalOptions
                        state.previousGoalCheck = scored.previousGoalCheck
                        state.selectedTomorrowGoalId = self.snapshot.todayHandwriting.selectedTomorrowGoal?.id
                        state.stageLabel = "评分完成：\(scored.aiTotal)/25 分"
                        for idx in state.dimensions.indices {
                            let key = state.dimensions[idx].key
                            switch key {
                            case "grid": state.dimensions[idx].score = scored.aiScores.grid
                            case "spacing": state.dimensions[idx].score = scored.aiScores.spacing
                            case "structure": state.dimensions[idx].score = scored.aiScores.structure
                            case "mainStroke": state.dimensions[idx].score = scored.aiScores.mainStroke
                            case "neatness": state.dimensions[idx].score = scored.aiScores.neatness
                            default: break
                            }
                            if let checks = scored.dimensionChecks[key], checks.count == 4 {
                                state.dimensions[idx].checks = checks
                            }
                            if let tag = scored.dimensionTags[key], !tag.isEmpty {
                                state.dimensions[idx].tag = tag
                            }
                            if let comment = scored.dimensionComments[key], !comment.isEmpty {
                                state.dimensions[idx].comment = comment
                            }
                        }
                        self.aiGradingVisual = state
                    }
                    Task { @MainActor [weak self] in
                        await self?.refreshHandwritingProgress()
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled, self.activeAITaskId == taskId, self.scope == expectedScope else { return }
                    if var state = self.aiGradingVisual {
                        state.isScanning = false
                        state.isComplete = false
                        state.errorMessage = "AI 写字评分暂不可用：\(error.localizedDescription)"
                        state.stageLabel = "AI 评分未能完成"
                        self.aiGradingVisual = state
                    }
                }
            }
        }
    }

    func setAdvanceMode(_ mode: DictationAdvanceMode) {
        stopDictationPlayback()
        snapshot.rules.dictationAdvanceMode = mode
        persistSnapshot()
        if screen == .dictation && dictationPhase == .speak && mode == .auto {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        }
    }

    /// Expands single-character entries into natural teacher-style prompts (e.g. "温" -> "温暖的温")
    /// so TTS sounds natural and kids know which homophone to write; multi-character words stay pure.
    func spokenDictationPrompt(for item: ChineseStudyDictationItem) -> String {
        spokenPromptForText(item.text, preferredContext: item.contextWord, preferredPinyin: item.pinyin)
    }

    private func spokenPromptForText(_ rawText: String, preferredContext: String = "", preferredPinyin: String = "") -> String {
        let word = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard word.count == 1 else { return word }

        // 1. Prefer an explicit 2~4 char context word containing this character (e.g. "好，好人的好。")
        let ctx = preferredContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if ctx.count >= 2 && ctx.count <= 4 && ctx.contains(word) {
            return "\(word)，\(ctx)的\(word)。"
        }
        // 2. Look up a crisp familiar Mandarin word from HanziStrokeDatabase
        let py = preferredPinyin.isEmpty ? Self.lookupPinyin(for: word) : preferredPinyin
        if let related = HanziStrokeDatabase.shared.relatedWords(character: word, pinyin: py, limit: 6)
            .first(where: { $0.count >= 2 && $0.count <= 4 && $0.contains(word) }) {
            return "\(word)，\(related)的\(word)。"
        }
        // 3. Fallback to any multi-character word in the kid's own word pool containing this character
        if let poolMatch = snapshot.words.first(where: { $0.text.count >= 2 && $0.text.count <= 4 && $0.text.contains(word) }) {
            return "\(word)，\(poolMatch.text)的\(word)。"
        }
        // 4. Last resort: add natural phrasing + period so TTS closes prosody cleanly
        return "\(word)，\(word)字的\(word)。"
    }

    func speakPlainText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let spoken = spokenPromptForText(trimmed)
        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            if let prepared = await self.resolveDictationAudio(for: spoken, generation: gen),
               !Task.isCancelled, self.speechGeneration == gen {
                XiaoyaVoicePlayer.shared.playAudioData(
                    prepared.data,
                    bypassFocusMute: true,
                    playbackRate: prepared.playbackSpeed,
                    padLeadTailSilence: true
                )
                return
            }
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            if XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
            }
            XiaoyaVoicePlayer.shared.speakSystemFallback(spoken, bypassFocusMute: true, rateFactor: 0.92, pitchMultiplier: 1.0)
        }
    }

    /// Reads ONLY the current word at full loud clear volume (expanding single characters to e.g. "温暖的温"),
    /// waits exactly 1.0s, reads a second time, and then waits quietly (manual) or triggers countdown (auto).
    func speakCurrentWord(autoAdvanceAfter: Bool) {
        guard let item = currentDictationItem else { return }
        let word = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        let spokenText = spokenDictationPrompt(for: item)

        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = 0
        isDictationSpeaking = true
        dictationReadPass = 1

        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isDictationSpeaking = false
                    self.dictationReadPass = 0
                }
            }

            // Prepare cached or platform TTS audio once so both passes play instantaneously at full volume
            let preparedAudio = await self.resolveDictationAudio(for: spokenText, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            if preparedAudio == nil && XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
            }

            // Pass 1: Read current word loudly & clearly
            self.dictationReadPass = 1
            await self.playSingleDictationPass(word: spokenText, preparedAudio: preparedAudio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            // Exact 1.0 second natural pause before repeating
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            // Pass 2: Read current word a second time
            self.dictationReadPass = 2
            await self.playSingleDictationPass(word: spokenText, preparedAudio: preparedAudio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            self.isDictationSpeaking = false
            self.dictationReadPass = 0

            if autoAdvanceAfter && self.isAutoPlaying && self.snapshot.rules.dictationAdvanceMode == .auto {
                self.startDynamicPauseCountdown(for: word)
            }
        }
    }

    private func resolveDictationAudio(for word: String, generation gen: Int) async -> (data: Data, playbackSpeed: Float)? {
        if !XiaoyaOSKernel.shared.hasPlatformTTSConfigured && scope != nil {
            await XiaoyaOSKernel.shared.refreshModelRegistry()
            guard !Task.isCancelled, speechGeneration == gen else { return nil }
        }
        guard XiaoyaOSKernel.shared.hasPlatformTTSConfigured else { return nil }
        let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
        let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: "dictation", modelRevision: modelRev)
        if let cached = XiaoyaVoicePlayer.shared.cachedAudioData(text: word, voiceId: cacheScope) {
            let speed = XiaoyaVoicePlayer.shared.resolvedPlaybackSpeed(forRole: "dictation", modelRevision: modelRev)
            return (cached, speed)
        }
        for attempt in 1...2 {
            do {
                let req = PlatformSpeechTTSRequest(text: word, voiceProfile: "dictation", style: "clear", format: "wav")
                let tts = try await XiaoyaOSKernel.shared.synthesizeSpeech(req)
                guard !Task.isCancelled, speechGeneration == gen else { return nil }
                let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
                    tts.voiceId,
                    playbackSpeed: tts.playbackSpeed,
                    forRole: "dictation",
                    modelRevision: modelRev
                )
                XiaoyaVoicePlayer.shared.storeCachedAudio(tts.audioData, text: word, voiceId: resolvedScope, mimeType: tts.mimeType)
                return (tts.audioData, tts.playbackSpeed)
            } catch {
                NSLog("[ChineseStudy] Dictation TTS attempt %d failed for '%@': %@", attempt, word, error.localizedDescription)
                guard attempt < 2, !Task.isCancelled, speechGeneration == gen else { return nil }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, speechGeneration == gen else { return nil }
            }
        }
        return nil
    }

    /// Quietly warms the local LRU disk cache for upcoming dictation words so switching words has zero wait.
    private func startDictationPrefetch(words: [String]) {
        dictationPrefetchTask?.cancel()
        let uniqueUpcoming = Array(words.dropFirst().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        guard !uniqueUpcoming.isEmpty else { return }
        dictationPrefetchTask = Task { @MainActor [weak self] in
            // Yield slightly so the very first word starts synthesizing immediately without contention.
            try? await Task.sleep(for: .milliseconds(650))
            guard let self, !Task.isCancelled, self.screen == .dictation else { return }
            if !XiaoyaOSKernel.shared.hasPlatformTTSConfigured && self.scope != nil {
                await XiaoyaOSKernel.shared.refreshModelRegistry()
            }
            guard !Task.isCancelled, self.screen == .dictation, XiaoyaOSKernel.shared.hasPlatformTTSConfigured else { return }
            var seen = Set<String>()
            for word in uniqueUpcoming {
                guard !Task.isCancelled, self.screen == .dictation else { break }
                guard seen.insert(word).inserted else { continue }
                let modelRev = XiaoyaOSKernel.shared.modelRegistryRevision
                let cacheScope = XiaoyaVoicePlayer.shared.cacheScope(forRole: "dictation", modelRevision: modelRev)
                if XiaoyaVoicePlayer.shared.cachedAudioData(text: word, voiceId: cacheScope) != nil {
                    continue
                }
                do {
                    let req = PlatformSpeechTTSRequest(text: word, voiceProfile: "dictation", style: "clear", format: "wav")
                    let tts = try await XiaoyaOSKernel.shared.synthesizeSpeech(req)
                    guard !Task.isCancelled, self.screen == .dictation else { break }
                    let resolvedScope = XiaoyaVoicePlayer.shared.recordResolvedVoiceId(
                        tts.voiceId,
                        playbackSpeed: tts.playbackSpeed,
                        forRole: "dictation",
                        modelRevision: modelRev
                    )
                    XiaoyaVoicePlayer.shared.storeCachedAudio(tts.audioData, text: word, voiceId: resolvedScope, mimeType: tts.mimeType)
                } catch {
                    // Stop background warming on transient failure; active word playback still retries on demand.
                    break
                }
            }
        }
    }

    private func playSingleDictationPass(
        word: String,
        preparedAudio: (data: Data, playbackSpeed: Float)?,
        generation gen: Int
    ) async {
        guard !Task.isCancelled, speechGeneration == gen else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var resumed = false
            let finishOnce: @MainActor () -> Void = {
                guard !resumed else { return }
                resumed = true
                continuation.resume()
            }
            if let preparedAudio {
                let started = XiaoyaVoicePlayer.shared.playAudioData(
                    preparedAudio.data,
                    bypassFocusMute: true,
                    volume: 1.0,
                    playbackRate: preparedAudio.playbackSpeed,
                    padLeadTailSilence: true,
                    onFinish: finishOnce
                )
                if !started {
                    finishOnce()
                }
            } else {
                let started = XiaoyaVoicePlayer.shared.speakSystemFallback(
                    word,
                    bypassFocusMute: true,
                    rateFactor: 0.92,
                    pitchMultiplier: 1.0,
                    volume: 1.0,
                    onFinish: finishOnce
                )
                if !started {
                    finishOnce()
                }
            }
        }
    }

    func presentCurrentWorkoutItem(autoAdvanceAfter: Bool) {
        switch dictationSection {
        case .words:
            speakCurrentWord(autoAdvanceAfter: autoAdvanceAfter)
        case .pinyin:
            // Never pronounce Part 2's character/word aloud so the kid genuinely recalls its pinyin!
            speakTask?.cancel()
            autoPlayTimerTask?.cancel()
            isDictationSpeaking = false
            dictationReadPass = 0
            pauseCountdownSeconds = 0
            if autoAdvanceAfter && isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto {
                startWorkoutCountdown(seconds: 10)
            }
        case .polyphone:
            if polyphonePromptStyle == .sentence {
                speakCurrentPolyphoneSentence(autoAdvanceAfter: autoAdvanceAfter)
            } else {
                speakTask?.cancel()
                autoPlayTimerTask?.cancel()
                isDictationSpeaking = false
                dictationReadPass = 0
                pauseCountdownSeconds = 0
                if autoAdvanceAfter && isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto {
                    startWorkoutCountdown(seconds: 10)
                }
            }
        }
    }

    func speakCurrentPolyphoneSentence(autoAdvanceAfter: Bool) {
        guard let item = currentPolyphoneItem else { return }
        let sentence = item.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }

        speechGeneration += 1
        let gen = speechGeneration
        speakTask?.cancel()
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = 0
        isDictationSpeaking = true
        dictationReadPass = 1

        speakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isDictationSpeaking = false
                    self.dictationReadPass = 0
                }
            }
            let audio = await self.resolveDictationAudio(for: sentence, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            if audio == nil && XiaoyaOSKernel.shared.hasPlatformTTSConfigured {
                self.showBanner("云端报读暂时超时，本次已临时切换本机读词")
            }
            await self.playSingleDictationPass(word: sentence, preparedAudio: audio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            self.isDictationSpeaking = false
            self.dictationReadPass = 0

            if autoAdvanceAfter && self.isAutoPlaying && self.snapshot.rules.dictationAdvanceMode == .auto {
                self.startWorkoutCountdown(seconds: 10)
            }
        }
    }

    func setPolyphonePromptStyle(_ style: DictationPolyphoneMode) {
        guard polyphoneQueue.indices.contains(polyphoneIndex), style != polyphonePromptStyle else { return }
        let current = polyphoneQueue[polyphoneIndex]
        let replacement = DictationPolyphoneQuestion(item: current.item, mode: style)
        guard !polyphoneQueue.contains(where: { $0.id == replacement.id }) else {
            showBanner("本次已有这道题，请按当前模式作答")
            return
        }
        stopDictationPlayback()
        gradeMarks[current.id] = nil
        polyphoneQueue[polyphoneIndex] = replacement
        aiDictationGrade = nil
        isWordMasked = true
        if dictationSection == .polyphone && dictationPhase == .speak {
            let isAuto = snapshot.rules.dictationAdvanceMode == .auto
            isAutoPlaying = isAuto
            presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
        }
    }

    func jumpToDictationSection(_ section: ChineseDictationSection) {
        guard availableDictationSections.contains(section) else { return }
        stopDictationPlayback()
        dictationSection = section
        isWordMasked = true
        let isAuto = snapshot.rules.dictationAdvanceMode == .auto
        isAutoPlaying = isAuto
        presentCurrentWorkoutItem(autoAdvanceAfter: isAuto)
    }

    func togglePlayOrSpeakCurrent() {
        if snapshot.rules.dictationAdvanceMode == .manual {
            presentCurrentWorkoutItem(autoAdvanceAfter: false)
        } else if isAutoPlaying {
            stopDictationPlayback()
        } else {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        }
    }

    var isAtVeryFirstWorkoutItem: Bool {
        guard let firstSection = availableDictationSections.first else { return true }
        if dictationSection != firstSection { return false }
        switch dictationSection {
        case .words: return currentIndex == 0
        case .pinyin: return pinyinIndex == 0
        case .polyphone: return polyphoneIndex == 0
        }
    }

    var isAtVeryLastWorkoutItem: Bool {
        guard let lastSection = availableDictationSections.last else { return true }
        if dictationSection != lastSection { return false }
        switch dictationSection {
        case .words: return currentIndex >= max(0, dictationQueue.count - 1)
        case .pinyin: return pinyinIndex >= max(0, pinyinQueue.count - 1)
        case .polyphone: return polyphoneIndex >= max(0, polyphoneQueue.count - 1)
        }
    }

    func moveToPreviousWord() {
        stopDictationPlayback()
        isWordMasked = true
        let sections = availableDictationSections
        switch dictationSection {
        case .words:
            guard currentIndex > 0 else { return }
            currentIndex -= 1
        case .pinyin:
            if pinyinIndex > 0 {
                pinyinIndex -= 1
            } else if let idx = sections.firstIndex(of: .pinyin), idx > 0 {
                let prev = sections[idx - 1]
                dictationSection = prev
                if prev == .words { currentIndex = max(0, dictationQueue.count - 1) }
            } else {
                return
            }
        case .polyphone:
            if polyphoneIndex > 0 {
                polyphoneIndex -= 1
            } else if let idx = sections.firstIndex(of: .polyphone), idx > 0 {
                let prev = sections[idx - 1]
                dictationSection = prev
                if prev == .pinyin { pinyinIndex = max(0, pinyinQueue.count - 1) }
                else if prev == .words { currentIndex = max(0, dictationQueue.count - 1) }
            } else {
                return
            }
        }
        if snapshot.rules.dictationAdvanceMode == .manual {
            presentCurrentWorkoutItem(autoAdvanceAfter: false)
        }
    }

    func moveToNextWord() {
        let wasAuto = isAutoPlaying && snapshot.rules.dictationAdvanceMode == .auto
        stopDictationPlayback()
        isWordMasked = true
        let sections = availableDictationSections
        switch dictationSection {
        case .words:
            if currentIndex < dictationQueue.count - 1 {
                currentIndex += 1
            } else if let idx = sections.firstIndex(of: .words), idx + 1 < sections.count {
                let next = sections[idx + 1]
                dictationSection = next
                if next == .pinyin {
                    pinyinIndex = 0
                    showBanner("第一题写完啦！进入第二题：给重点字注音")
                } else if next == .polyphone {
                    polyphoneIndex = 0
                    showBanner("第一题写完啦！进入多音字实战")
                }
            } else {
                dictationPhase = .grade
                return
            }
        case .pinyin:
            if pinyinIndex < pinyinQueue.count - 1 {
                pinyinIndex += 1
            } else if let idx = sections.firstIndex(of: .pinyin), idx + 1 < sections.count {
                let next = sections[idx + 1]
                dictationSection = next
                if next == .polyphone {
                    polyphoneIndex = 0
                    showBanner("注音写完啦！进入第三题：多音字实战")
                }
            } else {
                dictationPhase = .grade
                return
            }
        case .polyphone:
            if polyphoneIndex < polyphoneQueue.count - 1 {
                polyphoneIndex += 1
            } else {
                dictationPhase = .grade
                return
            }
        }
        if wasAuto {
            isAutoPlaying = true
            presentCurrentWorkoutItem(autoAdvanceAfter: true)
        } else if snapshot.rules.dictationAdvanceMode == .manual {
            presentCurrentWorkoutItem(autoAdvanceAfter: false)
        }
    }

    func peekWordForThreeSeconds() {
        peekTask?.cancel()
        if !isWordMasked {
            isWordMasked = true
            return
        }
        isWordMasked = false
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.isWordMasked = true
        }
    }

    func stopDictationPlayback() {
        speechGeneration += 1
        isAutoPlaying = false
        isDictationSpeaking = false
        dictationReadPass = 0
        pauseCountdownSeconds = 0
        speakTask?.cancel()
        speakTask = nil
        autoPlayTimerTask?.cancel()
        autoPlayTimerTask = nil
        peekTask?.cancel()
        peekTask = nil
        XiaoyaVoicePlayer.shared.stop()
    }

    private func startDynamicPauseCountdown(for wordText: String) {
        let totalSeconds = EbbinghausScheduler.dynamicPauseSeconds(for: wordText, rules: snapshot.rules)
        startWorkoutCountdown(seconds: totalSeconds)
    }

    private func startWorkoutCountdown(seconds: Int) {
        autoPlayTimerTask?.cancel()
        pauseCountdownSeconds = max(3, seconds)
        autoPlayTimerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.pauseCountdownSeconds > 0 && !Task.isCancelled && self.isAutoPlaying {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, self.isAutoPlaying else { return }
                self.pauseCountdownSeconds -= 1
            }
            guard !Task.isCancelled, self.isAutoPlaying else { return }
            if !self.isAtVeryLastWorkoutItem {
                self.moveToNextWord()
            } else {
                self.stopDictationPlayback()
                self.showBanner("全部题目做完啦！点「去对答案」逐项核对吧")
            }
        }
    }

    var totalWorkoutCheckItems: Int {
        dictationQueue.count + pinyinQueue.count + polyphoneQueue.count
    }

    private var questionKeys: [String] {
        dictationQueue.map(\.text) + dictationExercises.map(\.text)
    }

    var gradedWordCount: Int { questionKeys.filter { gradeMarks[$0] != nil }.count }
    var ungradedWordCount: Int { totalWorkoutCheckItems - gradedWordCount }
    var allDictationWordsGraded: Bool { totalWorkoutCheckItems > 0 && ungradedWordCount == 0 }
    var totalWorkoutWrongCount: Int { questionKeys.filter { gradeMarks[$0] == false }.count }

    func setGradeMark(for text: String, isCorrect: Bool) {
        gradeMarks[text] = isCorrect
    }

    func submitDictationGrading() {
        stopDictationPlayback()
        guard allDictationWordsGraded else { return }
        let attempts = dictationQueue.map {
            DictationAttemptInput(text: $0.text, isWrong: gradeMarks[$0.text] == false, lessonId: $0.lessonId)
        } + dictationExercises.map {
            DictationAttemptInput(text: $0.text, isWrong: gradeMarks[$0.text] == false, exercise: $0)
        }
        // Generate a fresh sessionId when re-running dictation ("再听一遍") so the backend records the new attempt.
        let sessionId: String
        if snapshot.todaySession.submitted {
            sessionId = "sess-\(snapshot.day.rawValue)-\(UUID().uuidString.prefix(8).lowercased())"
        } else {
            sessionId = snapshot.todaySession.sessionId
        }
        let outcome = EbbinghausScheduler.applyDictationResults(
            words: snapshot.words + (snapshot.exerciseReviews ?? []),
            attempts: attempts,
            today: snapshot.day,
            sessionId: sessionId,
            rules: snapshot.rules
        )
        snapshot.words = outcome.updatedWords.filter { $0.exercise == nil }
        snapshot.exerciseReviews = outcome.updatedWords.filter { $0.exercise != nil }
        snapshot.todaySession = ChineseStudyTodaySessionState(
            sessionId: sessionId,
            day: snapshot.day,
            submitted: true,
            items: outcome.sessionItems
        )

        let targetLessonIdSet: Set<String>
        if activeSessionIsCustomLessons {
            targetLessonIdSet = Set(activeSessionLessonIds)
        } else if !isComebackSession {
            targetLessonIdSet = Set(
                snapshot.lessons
                    .filter { $0.scheduledDay == snapshot.day && $0.mode == .wordList && $0.status == .pending }
                    .map(\.id)
            )
        } else {
            targetLessonIdSet = Set(activeSessionLessonIds)
        }

        let correctCount = attempts.filter { !$0.isWrong }.count
        let accuracy = attempts.isEmpty ? 0.0 : Double(correctCount) / Double(attempts.count)
        let minAccuracy = isComebackSession
            ? 0.80
            : XiaoyaOSKernel.shared.growth.snapshot.growthRules.dictationMinAccuracy
        let sessionPassed = !attempts.isEmpty && accuracy >= minAccuracy

        var sessionLessonIds: [String] = []
        for idx in snapshot.lessons.indices {
            let lid = snapshot.lessons[idx].id
            if targetLessonIdSet.contains(lid) {
                if sessionPassed && snapshot.lessons[idx].status == .pending {
                    snapshot.lessons[idx].status = .completed
                    snapshot.lessons[idx].completedDay = snapshot.day
                }
                sessionLessonIds.append(lid)
            }
        }
        let submittedSessionKind = activeSessionIsCustomLessons ? "lesson" : "combined"
        if activeSessionIsCustomLessons {
            selectedDictationLessonIds = []
        }

        if let sprintDay = activeFinalSprintDay {
            recordFinalSprintDictationOutcome(
                day: sprintDay,
                subKind: activeFinalSprintSubKind,
                total: attempts.count,
                correct: correctCount,
                passed: sessionPassed
            )
        }

        dictationPhase = .summary

        if scope == nil {
            let energy = max(1, correctCount / 2)
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "dictation_complete",
                minutes: 8,
                energy: energy,
                stars: 1,
                note: "今日默写 \(attempts.count) 题，对 \(correctCount) 题",
                eventId: "chinese-dictation-\(snapshot.day.rawValue)"
            )
            if sessionPassed {
                completeLinkedHomeworkIfPresent(id: "dictation-plan-\(snapshot.day.rawValue)")
            }
        } else {
            let payload = ChineseStudyDictationSessionPayload(
                sessionId: sessionId,
                day: snapshot.day,
                lessonIds: sessionLessonIds.filter { !$0.hasPrefix("seed-") },
                attempts: attempts.map {
                    ChineseStudyDictationAttemptPayload(
                        text: $0.text,
                        isWrong: $0.isWrong,
                        lessonId: ($0.lessonId?.hasPrefix("seed-") == true) ? nil : $0.lessonId,
                        exercise: $0.exercise
                    )
                },
                isComeback: isComebackSession ? true : nil,
                kind: submittedSessionKind
            )
            let eventId = "dict-\(sessionId)"
            let activeScope = scope
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let receipt = try await self.pairing.submitChineseDictationSessionDirect(payload, idempotencyKey: eventId)
                    self.lastDictationReward = receipt
                    await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                    if let activeScope, let growthSnap = try? await self.pairing.fetchGrowthSnapshot(scope: activeScope) {
                        XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growthSnap, scope: activeScope)
                    }
                    await self.homework?.refresh()
                    await self.loadDictationCalendar()
                } catch {
                    self.enqueueOutbox(eventId: eventId, kind: .submitDictationSession, encodable: payload)
                }
            }
        }
        persistSnapshot()
    }

    // MARK: - Task 3: Handwriting 25-Point Self-Check

    func startHandwritingCheck() {
        stopDictationPlayback()
        handwritingStep = snapshot.todayHandwriting.selfSubmitted ? 4 : 1
        screen = .handwriting
    }

    func toggleHomeworkType(_ tag: HomeworkTypeTag) {
        var types = snapshot.todayHandwriting.homeworkTypes
        if let idx = types.firstIndex(of: tag) {
            if types.count > 1 { types.remove(at: idx) }
        } else {
            types.append(tag)
        }
        snapshot.todayHandwriting.homeworkTypes = types
        persistSnapshot()
    }

    func setSelfScore(_ value: Int, for dim: HandwritingDimension) {
        switch dim {
        case .grid: snapshot.todayHandwriting.selfScores.grid = min(5, max(1, value))
        case .spacing: snapshot.todayHandwriting.selfScores.spacing = min(5, max(1, value))
        case .structure: snapshot.todayHandwriting.selfScores.structure = min(5, max(1, value))
        case .mainStroke: snapshot.todayHandwriting.selfScores.mainStroke = min(5, max(1, value))
        case .neatness: snapshot.todayHandwriting.selfScores.neatness = min(5, max(1, value))
        }
        persistSnapshot()
    }

    func addBestCharSlotIfAllowed() {
        guard snapshot.todayHandwriting.bestChars.count < 3 else { return }
        snapshot.todayHandwriting.bestChars.append(ChineseStudyBestChar(char: "", tag: "占格稳"))
        persistSnapshot()
    }

    func selectTomorrowGoal(_ option: ChineseStudyTomorrowGoalOption) {
        snapshot.todayHandwriting.selectedTomorrowGoal = option
        if var visual = aiGradingVisual {
            visual.selectedTomorrowGoalId = option.id
            aiGradingVisual = visual
        }
        activeTomorrowGoal = ChineseStudyActiveTomorrowGoal(
            id: option.id,
            dimension: option.dimension,
            dimensionName: option.dimensionName,
            title: option.title,
            targetRule: option.targetRule,
            strictnessLevel: option.strictnessLevel,
            selectedDay: snapshot.day.rawValue
        )
        persistSnapshot()
        showBanner("已选定明天目标：\(option.title)")

        guard scope != nil else { return }
        let checkId = snapshot.todayHandwriting.checkId
        let day = snapshot.day
        let expectedScope = scope
        isSavingTomorrowGoal = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isSavingTomorrowGoal = false }
            do {
                let resp = try await self.pairing.selectChineseTomorrowGoal(checkId: checkId, day: day, goal: option)
                guard self.scope == expectedScope else { return }
                self.snapshot.todayHandwriting.selectedTomorrowGoal = resp.selectedTomorrowGoal
                self.persistSnapshot()
            } catch {
                // Keep local selection; it will also be sent when submitting handwriting self-check.
            }
        }
    }

    func refreshHandwritingProgress() async {
        guard let expectedScope = scope else { return }
        if let resp = try? await pairing.fetchChineseHandwritingProgress(days: 21, endDay: snapshot.day) {
            guard scope == expectedScope else { return }
            handwritingWeeklyComparison = resp.weeklyComparison
        }
    }

    func submitHandwritingSelfCheck() {
        lastHandwritingReward = nil
        snapshot.todayHandwriting.selfSubmitted = true
        handwritingStep = 4

        let draft = snapshot.todayHandwriting
        let record = HandwritingCheckRecord(
            id: draft.checkId,
            checkDay: snapshot.day,
            homeworkTypes: draft.homeworkTypes,
            selfScores: draft.selfScores,
            parentScores: nil,
            kidFixChar: draft.kidFixChar,
            parentFixChar: nil
        )
        if let idx = snapshot.history.firstIndex(where: { $0.id == draft.checkId }) {
            snapshot.history[idx] = record
        } else {
            snapshot.history.append(record)
        }

        if scope == nil {
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "handwriting_self_check",
                minutes: 5,
                energy: 2,
                stars: 1,
                note: "写字五项自检 \(draft.selfScores.total)/25 分",
                eventId: "chinese-handwriting-\(snapshot.day.rawValue)"
            )
            completeLinkedHomeworkIfPresent(id: "handwriting-check-\(snapshot.day.rawValue)")
        } else {
            let resolvedPaper = !draft.paperType.isEmpty ? draft.paperType : (selectedPaperType.isEmpty ? nil : selectedPaperType)
            let payload = ChineseStudyHandwritingCheckPayload(
                checkId: draft.checkId,
                day: snapshot.day,
                homeworkTypes: draft.homeworkTypes,
                selfScores: draft.selfScores,
                bestChars: Array(draft.bestChars.prefix(3)),
                kidFixChar: draft.kidFixChar,
                paperType: resolvedPaper,
                selectedTomorrowGoal: draft.selectedTomorrowGoal
            )
            let eventId = "hw-\(draft.checkId)-\(UUID().uuidString.prefix(8).lowercased())"
            let activeScope = scope
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let receipt = try await self.pairing.submitChineseHandwritingCheckDirect(payload, idempotencyKey: eventId)
                    self.lastHandwritingReward = receipt
                    await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                    if let activeScope, let growthSnap = try? await self.pairing.fetchGrowthSnapshot(scope: activeScope) {
                        XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growthSnap, scope: activeScope)
                    }
                } catch {
                    self.enqueueOutbox(eventId: eventId, kind: .submitHandwritingCheck, encodable: payload)
                }
            }
        }
        persistSnapshot()
        showBanner("交卷啦！已发给爸爸妈妈的小芽后台")
    }

    // MARK: - Reused OS Voice Input (ASR via XiaoyaAudioCaptureCoordinator + HanziAudioCapture + XiaoyaOSKernel)

    func toggleVoiceNote(targetId: String, onTranscript: @escaping (String) -> Void) {
        if isRecordingVoiceNote {
            stopVoiceNoteCapture()
            return
        }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .chineseStudy) else {
            showBanner("麦克风正被占用，稍等一下再说哦")
            return
        }
        audioLockToken = lockToken
        let currentSessionId = UUID()
        voiceSessionId = currentSessionId
        activeVoiceTarget = targetId
        voiceTargetCompletion = onTranscript
        XiaoyaVoicePlayer.shared.stop()

        Task { @MainActor [weak self] in
            guard let self, self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceSessionId == currentSessionId, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.cleanupVoiceLock()
                    self.showBanner("请先在系统设置允许小芽使用麦克风")
                    return
                }
            } else if status != .authorized {
                self.cleanupVoiceLock()
                self.showBanner("请先在系统设置允许小芽使用麦克风")
                return
            }
            do {
                let capture = try HanziAudioCapture()
                self.voiceCapture = capture
                self.isRecordingVoiceNote = true
                try capture.start(onLevel: { _ in }) { [weak self] result in
                    self?.handleVoiceCaptureFinished(result, sessionId: currentSessionId)
                }
            } catch {
                self.cleanupVoiceLock()
                self.showBanner("暂时无法开启麦克风，请直接点选快捷句")
            }
        }
    }

    private nonisolated static func requestMicAccessNonisolated() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func stopVoiceNoteCapture() {
        voiceCapture?.stop()
    }

    // MARK: - Live Real-Time Streaming Voice Word Studio (In-Process AVAudioEngine + Micro-Pause Slicer)

    func prepareWordEntryStudio() {
        extractedWordCandidates = []
        selectedExtractedWords = []
        manualWordsInput = ""
        stagedEntryWords = []
        voiceWordHint = ""
        highlightedStagedWordId = nil
        resetVoiceWordPipeline()
        showWordEntrySheet = true
    }

    func toggleVoiceWordLoop() {
        if isVoiceWordLoopActive {
            stopVoiceWordLoop(cancelPendingFinal: false)
        } else {
            startVoiceWordLoop()
        }
    }

    func startVoiceWordLoop() {
        if isRecordingVoiceNote {
            stopVoiceNoteCapture()
        }
        guard !isVoiceWordLoopActive else { return }
        guard let lockToken = XiaoyaAudioCaptureCoordinator.shared.acquire(owner: .chineseStudy) else {
            voiceWordHint = "麦克风正被占用，稍等一下再试"
            showBanner("麦克风正被占用，稍等一下再说哦")
            return
        }
        audioLockToken = lockToken
        let loopId = UUID()
        voiceWordLoopId = loopId
        isVoiceWordLoopActive = true
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0
        voiceWordHint = "正在听，连续说出词语，说一个飞出一个…"
        XiaoyaVoicePlayer.shared.stop()

        Task { @MainActor [weak self] in
            guard let self, self.voiceWordLoopId == loopId, self.audioLockToken == lockToken else { return }
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await Self.requestMicAccessNonisolated()
                guard self.voiceWordLoopId == loopId, self.audioLockToken == lockToken else { return }
                if !granted {
                    self.releaseVoiceWordLoopLock()
                    self.voiceWordHint = "请先在系统设置允许小芽使用麦克风"
                    self.showBanner("请先在系统设置允许小芽使用麦克风")
                    return
                }
            } else if status != .authorized {
                self.releaseVoiceWordLoopLock()
                self.voiceWordHint = "请先在系统设置允许小芽使用麦克风"
                self.showBanner("请先在系统设置允许小芽使用麦克风")
                return
            }
            self.beginLiveWordAudioEngine(loopId: loopId)
        }
    }

    func stopVoiceWordLoop(cancelPendingFinal: Bool = false) {
        let segmenter = liveWordSegmenter
        teardownLiveWordAudioEngineOnly()
        isVoiceWordLoopActive = false
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0

        if cancelPendingFinal {
            resetVoiceWordPipeline()
            releaseVoiceWordLoopLock()
            return
        }

        // Flush a final segment if the child stopped right after finishing a word.
        if let segmenter {
            if let finalSegment = segmenter.flushFinalIfNeeded() {
                enqueueLiveWordSegment(finalSegment)
            }
            nextVoiceSequenceId = max(nextVoiceSequenceId, segmenter.currentNextSequenceId())
        }
        releaseVoiceWordLoopLock()
        voiceWordHint = stagedEntryWords.isEmpty
            ? "已暂停收音，随时点麦克风继续"
            : "已暂停收音，点右侧词卡可随时改错字"
    }

    private func beginLiveWordAudioEngine(loopId: UUID) {
        guard isVoiceWordLoopActive, voiceWordLoopId == loopId else {
            releaseVoiceWordLoopLock()
            return
        }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            releaseVoiceWordLoopLock()
            voiceWordHint = "未检测到可用的麦克风设备"
            showBanner("未检测到可用的麦克风输入设备")
            return
        }

        let epoch = voiceEntryEpoch
        let segmenter = LiveVoiceWordSegmenterBox(
            sampleRate: format.sampleRate,
            initialSequenceId: nextVoiceSequenceId
        )
        self.liveWordSegmenter = segmenter
        self.liveWordAudioEngine = engine

        Self.installLiveWordPCMStreamTap(
            on: inputNode,
            format: format,
            segmenter: segmenter,
            controller: self,
            loopId: loopId,
            epoch: epoch
        )

        do {
            engine.prepare()
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.liveWordAudioEngine = nil
            self.liveWordSegmenter = nil
            releaseVoiceWordLoopLock()
            voiceWordHint = "暂时无法开启麦克风，可以直接键盘输入或拍课本"
            showBanner("暂时无法开启麦克风：\(error.localizedDescription)")
        }
    }

    private func handleLiveWordTick(_ update: VoiceWordSegmenterTick, loopId: UUID, epoch: Int) {
        // Gate emitted segments by voiceEntryEpoch so stopVoiceWordLoop(cancelPendingFinal: false)
        // never drops an already-emitted tail segment, while cancelPendingFinal: true advances epoch to drop it.
        guard voiceEntryEpoch == epoch, showWordEntrySheet else { return }
        if let segment = update.emittedSegment {
            enqueueLiveWordSegment(segment)
        }
        guard isVoiceWordLoopActive, voiceWordLoopId == loopId else { return }
        voiceAudioLevel = voiceAudioLevel * 0.45 + update.level * 0.55
        if isVoiceWordSpeakingNow != update.isSpeaking {
            isVoiceWordSpeakingNow = update.isSpeaking
            if update.isSpeaking {
                voiceWordHint = "听到了！继续念下一个词…"
            }
        }
        if update.didIdleTimeout {
            stopVoiceWordLoop(cancelPendingFinal: false)
            voiceWordHint = "好一会儿没说话，已自动暂停，点麦克风可继续"
        }
    }

    /// Strictly `nonisolated` CoreAudio tap creator per AGENTS.md §6.5 (no `@MainActor` closure capture on audio thread).
    /// Delivers ticks to MainActor via `DispatchQueue.main.async` to preserve strict FIFO ordering.
    private nonisolated static func installLiveWordPCMStreamTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        segmenter: LiveVoiceWordSegmenterBox,
        controller: ChineseStudyController,
        loopId: UUID,
        epoch: Int
    ) {
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak controller] buffer, _ in
            guard let ch0 = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let update = segmenter.ingest(pointer: ch0, count: count)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    controller?.handleLiveWordTick(update, loopId: loopId, epoch: epoch)
                }
            }
        }
    }

    private func teardownLiveWordAudioEngineOnly() {
        if let engine = liveWordAudioEngine {
            engine.inputNode.removeTap(onBus: 0)
            if engine.isRunning {
                engine.stop()
            }
        }
        liveWordAudioEngine = nil
        liveWordSegmenter = nil
    }

    private func resetVoiceWordPipeline() {
        voiceEntryEpoch &+= 1
        for task in activeVoiceTasks.values {
            task.cancel()
        }
        activeVoiceTasks.removeAll()
        pendingVoiceSegments.removeAll()
        completedVoiceResults.removeAll()
        nextVoiceSequenceId = 1
        nextExpectedVoiceDeliverySeq = 1
        isFlushingVoiceDeliveries = false
        inFlightVoiceWordCount = 0
        flyingWordEvent = nil
    }

    private func updateInFlightVoiceWordCount() {
        inFlightVoiceWordCount = activeVoiceTasks.count + pendingVoiceSegments.count
    }

    /// Dispatches isolated pause-cut speech segments with up to 2 concurrent local ASR calls
    /// while delivering recognized cards strictly in spoken order (zero merging across pauses).
    private func enqueueLiveWordSegment(_ segment: VoiceWordSegment) {
        let seq = segment.sequenceId
        nextVoiceSequenceId = max(nextVoiceSequenceId, seq + 1)
        guard activeVoiceTasks[seq] == nil,
              completedVoiceResults[seq] == nil,
              !pendingVoiceSegments.contains(where: { $0.seq == seq }) else {
            return
        }
        pendingVoiceSegments.append((seq: seq, segment: segment))
        pendingVoiceSegments.sort { $0.seq < $1.seq }
        updateInFlightVoiceWordCount()
        pumpVoiceSegmentWorkers()
    }

    private func pumpVoiceSegmentWorkers() {
        let maxConcurrency = 2
        while activeVoiceTasks.count < maxConcurrency && !pendingVoiceSegments.isEmpty {
            guard showWordEntrySheet else {
                resetVoiceWordPipeline()
                return
            }
            let item = pendingVoiceSegments.removeFirst()
            let epoch = voiceEntryEpoch
            let seq = item.seq
            let segment = item.segment

            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                let wavData = await Task.detached(priority: .userInitiated) {
                    Self.encodeHighFidelitySpeechWAV(samples: segment.samples, sourceSampleRate: segment.sampleRate)
                }.value

                guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }

                var parsedTokens: [String] = []
                if wavData.count > 4000 {
                    do {
                        let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                        guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }
                        parsedTokens = BulkWordParser.parse(res.text)
                    } catch is CancellationError {
                        return
                    } catch {
                        if self.voiceEntryEpoch == epoch, self.showWordEntrySheet {
                            self.voiceWordHint = "语音模型暂时繁忙，可稍等再说或直接在下方打字"
                        }
                    }
                }

                guard !Task.isCancelled, self.voiceEntryEpoch == epoch, self.showWordEntrySheet else { return }
                self.activeVoiceTasks.removeValue(forKey: seq)
                self.completedVoiceResults[seq] = parsedTokens
                self.updateInFlightVoiceWordCount()
                self.pumpVoiceSegmentWorkers()
                await self.flushOrderedVoiceDeliveries(epoch: epoch)
            }
            activeVoiceTasks[seq] = task
        }
        updateInFlightVoiceWordCount()
    }

    private func flushOrderedVoiceDeliveries(epoch: Int) async {
        guard !isFlushingVoiceDeliveries else { return }
        isFlushingVoiceDeliveries = true
        defer { isFlushingVoiceDeliveries = false }

        while let tokens = completedVoiceResults.removeValue(forKey: nextExpectedVoiceDeliverySeq) {
            nextExpectedVoiceDeliverySeq += 1
            for (offset, token) in tokens.enumerated() {
                if offset > 0 {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                guard !Task.isCancelled, showWordEntrySheet, voiceEntryEpoch == epoch else { return }
                flyInRecognizedWord(token, source: .voice)
            }
        }
    }

    @discardableResult
    private func flyInRecognizedWord(_ token: String, source: ChineseStudyStagedWordSource) -> UUID? {
        if let existing = stagedEntryWords.first(where: { !$0.isPending && $0.text == token }) {
            flashHighlightedStagedWord(existing.id)
            voiceWordHint = "「\(token)」已经在右侧词卡里啦"
            return existing.id
        }

        // Land the card immediately for snappy feedback while playing the flying badge cue in parallel.
        let fly = ChineseFlyingWordEvent(text: token)
        flyingWordEvent = fly

        let item = ChineseStudyStagedWordItem(
            text: token,
            pinyin: Self.lookupPinyin(for: token),
            source: source,
            isPending: false
        )
        stagedEntryWords.append(item)
        flashHighlightedStagedWord(item.id)
        voiceWordHint = isVoiceWordLoopActive
            ? "已收进「\(token)」，继续说下一个词～"
            : "已收进「\(token)」"

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if self?.flyingWordEvent?.id == fly.id {
                self?.flyingWordEvent = nil
            }
        }
        return item.id
    }

    /// Anti-aliased box-averaged downsampling to 16kHz + gentle peak gain normalization + clean
    /// leading/trailing silence padding so Qwen-ASR receives studio-clear speech even from quiet Mac mics.
    private nonisolated static func encodeHighFidelitySpeechWAV(samples: [Float], sourceSampleRate: Double) -> Data {
        guard !samples.isEmpty, sourceSampleRate > 0 else { return Data() }
        let targetRate = 16_000
        let ratio = sourceSampleRate / Double(targetRate)
        let outCount = max(1, Int(Double(samples.count) / ratio))
        var downsampled = [Float](repeating: 0, count: outCount)

        if ratio > 1.05 {
            // Anti-aliasing box-filter decimation eliminates high-frequency sibilant aliasing (s/sh/x/f/h)
            for i in 0..<outCount {
                let start = min(samples.count - 1, Int(Double(i) * ratio))
                let end = min(samples.count, max(start + 1, Int(Double(i + 1) * ratio)))
                var sum: Float = 0
                for j in start..<end {
                    sum += samples[j]
                }
                downsampled[i] = sum / Float(end - start)
            }
        } else {
            for i in 0..<outCount {
                let idx = min(samples.count - 1, Int(Double(i) * ratio))
                downsampled[i] = samples[idx]
            }
        }

        // Gentle peak normalization toward 0.78 (max 5.5x gain) so normal desktop speaking distance stays crystal clear
        var peak: Float = 0
        for s in downsampled {
            let a = abs(s)
            if a > peak { peak = a }
        }
        if peak > 0.015 && peak < 0.72 {
            let gain = min(Float(5.5), Float(0.78) / peak)
            for i in 0..<downsampled.count {
                downsampled[i] = max(-0.98, min(0.98, downsampled[i] * gain))
            }
        }

        // Pad 60ms leading + 80ms trailing digital silence (segmenter already preserves ~200ms pre-roll & ~120ms tail)
        let leadPad = [Float](repeating: 0, count: Int(Double(targetRate) * 0.06))
        let tailPad = [Float](repeating: 0, count: Int(Double(targetRate) * 0.08))
        var padded = [Float]()
        padded.reserveCapacity(leadPad.count + downsampled.count + tailPad.count)
        padded.append(contentsOf: leadPad)
        padded.append(contentsOf: downsampled)
        padded.append(contentsOf: tailPad)

        return XiaoyaAIWAVEncoder.encodeMono16BitWAV(
            samples: padded,
            sourceSampleRate: Double(targetRate),
            targetSampleRate: targetRate
        )
    }

    private func releaseVoiceWordLoopLock() {
        teardownLiveWordAudioEngineOnly()
        voiceWordLoopId = nil
        isVoiceWordLoopActive = false
        isVoiceWordSpeakingNow = false
        voiceAudioLevel = 0
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
    }

    private func flashHighlightedStagedWord(_ id: UUID) {
        highlightedStagedWordId = id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            if self?.highlightedStagedWordId == id {
                self?.highlightedStagedWordId = nil
            }
        }
    }

    private func appendPhotoExtractedWordsToStage(_ candidates: [ChineseStudyExtractedWordCandidate]) {
        let existing = Set(stagedEntryWords.filter { !$0.isPending }.map(\.text))
        for cand in candidates {
            let cleaned = BulkWordParser.parse(cand.text).first ?? cand.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, !existing.contains(cleaned),
                  !stagedEntryWords.contains(where: { !$0.isPending && $0.text == cleaned }) else { continue }
            let py = cand.pinyin.isEmpty ? Self.lookupPinyin(for: cleaned) : cand.pinyin
            stagedEntryWords.append(
                ChineseStudyStagedWordItem(text: cleaned, pinyin: py, source: .photo, isPending: false)
            )
        }
    }

    func stageManualWordInput() {
        let tokens = BulkWordParser.parse(manualWordsInput)
        manualWordsInput = ""
        guard !tokens.isEmpty else { return }
        var lastAddedId: UUID? = nil
        for token in tokens {
            if let existing = stagedEntryWords.first(where: { !$0.isPending && $0.text == token }) {
                flashHighlightedStagedWord(existing.id)
                continue
            }
            let item = ChineseStudyStagedWordItem(
                text: token,
                pinyin: Self.lookupPinyin(for: token),
                source: .manual,
                isPending: false
            )
            stagedEntryWords.append(item)
            lastAddedId = item.id
        }
        if let lastAddedId {
            flashHighlightedStagedWord(lastAddedId)
        }
    }

    func updateStagedWord(id: UUID, newText: String) {
        let cleaned = BulkWordParser.parse(newText).first ?? newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = stagedEntryWords.firstIndex(where: { $0.id == id }) else { return }
        if cleaned.isEmpty {
            stagedEntryWords.remove(at: idx)
            return
        }
        if stagedEntryWords.contains(where: { $0.id != id && !$0.isPending && $0.text == cleaned }) {
            stagedEntryWords.remove(at: idx)
            voiceWordHint = "「\(cleaned)」已存在，已自动去重"
            return
        }
        stagedEntryWords[idx].text = cleaned
        stagedEntryWords[idx].pinyin = Self.lookupPinyin(for: cleaned)
    }

    func removeStagedWord(id: UUID) {
        stagedEntryWords.removeAll { $0.id == id }
    }

    func clearStagedWords() {
        stagedEntryWords.removeAll { !$0.isPending }
    }

    var readyStagedWordCount: Int {
        stagedEntryWords.filter { !$0.isPending && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    func commitStagedWords() async {
        stopVoiceWordLoop(cancelPendingFinal: true)
        if !manualWordsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stageManualWordInput()
        }
        let words = stagedEntryWords
            .filter { !$0.isPending }
            .map(\.text)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !words.isEmpty else { return }
        let sources = Set(stagedEntryWords.filter { !$0.isPending }.map(\.source))
        let note: String
        if sources == [.photo] {
            note = "拍照识词加入"
        } else if sources == [.voice] {
            note = "语音录入加入"
        } else {
            note = "孩子端录入"
        }
        stagedEntryWords = []
        showWordEntrySheet = false
        _ = await addWordsFromKid(words, note: note)
    }

    private func handleVoiceCaptureFinished(_ result: Result<Data, HanziAudioCapture.Failure>, sessionId: UUID) {
        guard voiceSessionId == sessionId else { return }
        isRecordingVoiceNote = false
        voiceCapture = nil
        let completion = voiceTargetCompletion
        cleanupVoiceLock()
        guard case let .success(wavData) = result, wavData.count > 4000 else {
            showBanner("没有听清，再点一次说慢一点吧")
            return
        }
        Task { @MainActor [weak self] in
            do {
                let res = try await XiaoyaOSKernel.shared.transcribeSpeech(wavData)
                let text = res.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    completion?(text)
                    self?.showBanner("已转写填入：「\(text)」")
                } else {
                    self?.showBanner("没有听清，再试一次或点选快捷句")
                }
            } catch {
                self?.showBanner("语音转写暂不可用，可直接点选快捷句或键盘输入")
            }
        }
    }

    private func cleanupVoiceLock() {
        voiceSessionId = nil
        XiaoyaAudioCaptureCoordinator.shared.release(token: audioLockToken)
        audioLockToken = nil
        activeVoiceTarget = nil
        voiceTargetCompletion = nil
        isRecordingVoiceNote = false
    }

    func cleanupOnClose() {
        readingQuizPresented = false
        cancelActiveAITask()
        stopDictationPlayback()
        stopRecitationPlayback()
        stopReadingMedia()
        stopVoiceWordLoop(cancelPendingFinal: true)
        showTodayDictationReport = false
        voiceSessionId = nil
        if let capture = voiceCapture {
            voiceCapture = nil
            capture.stop()
        }
        cleanupVoiceLock()
    }

    // MARK: - Mandatory Recitation & Poetry Writing Studio

    var selectedRecitation: ChineseRecitationItem? {
        if let id = selectedRecitationId, let found = recitationItems.first(where: { $0.id == id }) {
            return found
        }
        return recitationItems.first
    }

    static let dailyRecitationGoalLimit = 2

    /// Today's calm, capped list of mandatory recitations (at most 2/day, counting items already done today).
    var todayFocusedRecitationIds: [String] {
        EbbinghausScheduler.dailyFocusedRecitationIds(
            allDueIds: dueRecitationIds,
            completedTodayIds: completedRecitationTodayIds,
            dailyLimit: Self.dailyRecitationGoalLimit
        )
    }

    var recitationPendingDueCount: Int {
        todayFocusedRecitationIds.count
    }

    var isImmersiveRecitationWriting: Bool {
        screen == .recitation && recitationMode == .fullWrite && recitationPhase == .study
    }

    func activeRecitationAnnotations(for item: ChineseRecitationItem) -> [ChineseRecitationAnnotationEntry] {
        let all = item.annotations.enumerated().map {
            ChineseRecitationAnnotationEntry(originalIndex: $0.offset, annotation: $0.element)
        }
        if recitationAnnotationScope == .textbookOnly && item.hasTextbookAnnotations {
            return all.filter(\.annotation.isTextbook)
        }
        return all
    }

    var currentRecitationAnnotations: [ChineseRecitationAnnotationEntry] {
        guard let item = selectedRecitation else { return [] }
        return activeRecitationAnnotations(for: item)
    }

    var totalRecitationCheckItemCount: Int {
        guard let item = selectedRecitation else { return 0 }
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return 1 + (hasAuthor ? 1 : 0) + item.bodyLines.count + activeRecitationAnnotations(for: item).count
    }

    var unmarkedRecitationItemCount: Int {
        guard let item = selectedRecitation else { return 0 }
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var marked = 0
        if recitationTitleMark != nil { marked += 1 }
        if hasAuthor && recitationAuthorMark != nil { marked += 1 }
        marked += (0..<item.bodyLines.count).filter { recitationLineMarks[$0] != nil }.count
        let activeAnns = activeRecitationAnnotations(for: item)
        marked += activeAnns.filter { recitationAnnotationMarks[$0.originalIndex] != nil }.count
        return max(0, totalRecitationCheckItemCount - marked)
    }

    var allRecitationItemsMarked: Bool {
        guard selectedRecitation != nil, totalRecitationCheckItemCount > 0 else { return false }
        return unmarkedRecitationItemCount == 0
    }

    func aiRecitationGradeItem(id: String) -> ChineseRecitationAIGradeItem? {
        aiRecitationGrade?.items.first(where: { $0.id == id })
    }

    private func applyRecitationSnapshot(_ remote: ChineseRecitationDeviceSnapshot) {
        recitationItems = remote.items
        dueRecitationIds = remote.dueItemIds
        completedRecitationTodayIds = Set(remote.completedTodayIds)
        if let current = selectedRecitationId, remote.items.contains(where: { $0.id == current }) {
            return
        }
        let firstUnfinishedDue = todayFocusedRecitationIds.first
            ?? remote.dueItemIds.first(where: { !completedRecitationTodayIds.contains($0) })
        selectedRecitationId = firstUnfinishedDue ?? remote.dueItemIds.first ?? remote.items.first?.id
    }

    private func resetRecitationDraftState() {
        recitationTitleMark = nil
        recitationAuthorMark = nil
        recitationLineMarks = [:]
        recitationAnnotationMarks = [:]
        aiRecitationGrade = nil
        isRecitationPeeking = false
    }

    func openRecitationWorkspace(selectingId: String? = nil) {
        stopDictationPlayback()
        stopVoiceNoteCapture()
        stopRecitationPlayback()
        if let selectingId, recitationItems.contains(where: { $0.id == selectingId }) {
            selectedRecitationId = selectingId
        } else if selectedRecitationId == nil || !recitationItems.contains(where: { $0.id == selectedRecitationId }) {
            let firstUnfinishedDue = todayFocusedRecitationIds.first
                ?? dueRecitationIds.first(where: { !completedRecitationTodayIds.contains($0) })
            selectedRecitationId = firstUnfinishedDue ?? dueRecitationIds.first ?? recitationItems.first?.id
        }
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
        screen = .recitation
    }

    func selectRecitation(id: String) {
        stopRecitationPlayback()
        selectedRecitationId = id
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
    }

    func setRecitationMode(_ mode: ChineseRecitationPracticeMode) {
        if mode == .fullWrite {
            startRecitationWrite()
            return
        }
        stopRecitationPlayback()
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
    }

    func setRecitationAnnotationScope(_ scope: ChineseRecitationAnnotationScope) {
        guard recitationAnnotationScope != scope else { return }
        recitationAnnotationScope = scope
        if recitationWriteStep == .annotations && currentRecitationAnnotations.isEmpty {
            recitationWriteStep = .readyToGrade
        }
    }

    func startRecitationWrite() {
        guard selectedRecitation != nil else { return }
        stopDictationPlayback()
        stopVoiceNoteCapture()
        stopRecitationPlayback()
        recitationMode = .fullWrite
        recitationPhase = .study
        recitationWriteStep = .title
        resetRecitationDraftState()
        lastRecitationSummary = nil
        speakCurrentRecitationWriteStep()
    }

    func exitRecitationWrite() {
        stopRecitationPlayback()
        recitationMode = .listen
        recitationPhase = .study
        recitationWriteStep = .title
        isRecitationPeeking = false
    }

    func advanceRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        isRecitationPeeking = false
        let anns = activeRecitationAnnotations(for: item)
        switch recitationWriteStep {
        case .title:
            recitationWriteStep = .authorAndBody
            speakCurrentRecitationWriteStep()
        case .authorAndBody:
            if !anns.isEmpty {
                recitationWriteStep = .annotations
                stopRecitationPlayback()
            } else {
                recitationWriteStep = .readyToGrade
                stopRecitationPlayback()
            }
        case .annotations:
            recitationWriteStep = .readyToGrade
            stopRecitationPlayback()
        case .readyToGrade:
            openRecitationPhotoGrading()
        }
    }

    func retreatRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        isRecitationPeeking = false
        let anns = activeRecitationAnnotations(for: item)
        switch recitationWriteStep {
        case .title:
            repeatCurrentRecitationPrompt()
        case .authorAndBody:
            recitationWriteStep = .title
            speakCurrentRecitationWriteStep()
        case .annotations:
            recitationWriteStep = .authorAndBody
            stopRecitationPlayback()
        case .readyToGrade:
            if !anns.isEmpty {
                recitationWriteStep = .annotations
                stopRecitationPlayback()
            } else {
                recitationWriteStep = .authorAndBody
                stopRecitationPlayback()
            }
        }
    }

    func repeatCurrentRecitationPrompt() {
        speakCurrentRecitationWriteStep()
    }

    func openRecitationPhotoGrading() {
        guard selectedRecitation != nil else { return }
        stopRecitationPlayback()
        activeCaptureMode = .gradeRecitation
    }

    private func spokenRecitationText(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "鹿柴", with: "鹿寨")
            .replacingOccurrences(of: "［", with: " ")
            .replacingOccurrences(of: "］", with: " ")
            .replacingOccurrences(of: "[", with: " ")
            .replacingOccurrences(of: "]", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func speakRecitationPromptText(_ text: String) {
        let clean = spokenRecitationText(text)
        guard !clean.isEmpty else { return }
        stopRecitationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = nil
        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let audio = await self.resolveDictationAudio(for: clean, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: clean, preparedAudio: audio, generation: gen)
        }
    }

    func speakCurrentRecitationWriteStep() {
        guard let item = selectedRecitation else { return }
        switch recitationWriteStep {
        case .title:
            speakRecitationPromptText("请默写标题，\(item.title)")
        case .authorAndBody:
            let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            speakRecitationPromptText(hasAuthor ? "请默写作者和正文" : "请默写正文")
        case .annotations:
            stopRecitationPlayback()
        case .readyToGrade:
            speakRecitationPromptText("默写完成，可以拍照批改对答案啦")
        }
    }

    func speakRecitationLine(index: Int) {
        guard let item = selectedRecitation, item.bodyLines.indices.contains(index) else { return }
        let line = spokenRecitationText(item.bodyLines[index])
        guard !line.isEmpty else { return }
        stopRecitationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = index
        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let audio = await self.resolveDictationAudio(for: line, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: line, preparedAudio: audio, generation: gen)
        }
    }

    func speakRecitationFull() {
        if isRecitationSpeaking {
            stopRecitationPlayback()
            return
        }
        guard let item = selectedRecitation, !item.bodyLines.isEmpty else { return }
        stopDictationPlayback()
        speechGeneration += 1
        let gen = speechGeneration
        isRecitationSpeaking = true
        speakingRecitationLineIndex = nil

        recitationSpeakTask = Task { @MainActor [weak self] in
            guard let self, self.speechGeneration == gen else { return }
            defer {
                if self.speechGeneration == gen {
                    self.isRecitationSpeaking = false
                    self.speakingRecitationLineIndex = nil
                }
            }
            let header = self.spokenRecitationText(item.author.isEmpty ? item.title : "\(item.title)，\(item.author)")
            let headerAudio = await self.resolveDictationAudio(for: header, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            await self.playSingleDictationPass(word: header, preparedAudio: headerAudio, generation: gen)
            guard !Task.isCancelled, self.speechGeneration == gen else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, self.speechGeneration == gen else { return }

            for (idx, rawLine) in item.bodyLines.enumerated() {
                let line = self.spokenRecitationText(rawLine)
                guard !line.isEmpty else { continue }
                self.speakingRecitationLineIndex = idx
                let audio = await self.resolveDictationAudio(for: line, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
                await self.playSingleDictationPass(word: line, preparedAudio: audio, generation: gen)
                guard !Task.isCancelled, self.speechGeneration == gen else { return }
                if idx < item.bodyLines.count - 1 {
                    try? await Task.sleep(for: .milliseconds(550))
                    guard !Task.isCancelled, self.speechGeneration == gen else { return }
                }
            }
        }
    }

    func stopRecitationPlayback() {
        speechGeneration += 1
        isRecitationSpeaking = false
        speakingRecitationLineIndex = nil
        isRecitationPeeking = false
        recitationSpeakTask?.cancel()
        recitationSpeakTask = nil
        recitationPeekTask?.cancel()
        recitationPeekTask = nil
        XiaoyaVoicePlayer.shared.stop()
    }

    func peekRecitationForThreeSeconds() {
        recitationPeekTask?.cancel()
        if isRecitationPeeking {
            isRecitationPeeking = false
            return
        }
        isRecitationPeeking = true
        recitationPeekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.isRecitationPeeking = false
        }
    }

    func startRecitationSelfCheck(preserveExistingMarks: Bool = false) {
        stopRecitationPlayback()
        if !preserveExistingMarks {
            resetRecitationDraftState()
        }
        recitationMode = .fullWrite
        recitationPhase = .check
    }

    func applyRecitationAIGrade(_ graded: ChineseRecitationAIGradeResponse, for item: ChineseRecitationItem) {
        aiRecitationGrade = graded
        recitationTitleMark = nil
        recitationAuthorMark = nil
        recitationLineMarks = [:]
        recitationAnnotationMarks = [:]
        for entry in graded.items {
            let isCorrect = !entry.isWrong
            switch entry.section {
            case "title":
                recitationTitleMark = isCorrect
            case "author":
                recitationAuthorMark = isCorrect
            case "body":
                if item.bodyLines.indices.contains(entry.index) {
                    recitationLineMarks[entry.index] = isCorrect
                }
            case "annotation":
                if item.annotations.indices.contains(entry.index) {
                    recitationAnnotationMarks[entry.index] = isCorrect
                }
            default:
                break
            }
        }
    }

    func setRecitationTitleMark(_ isCorrect: Bool) {
        recitationTitleMark = isCorrect
    }

    func setRecitationAuthorMark(_ isCorrect: Bool) {
        recitationAuthorMark = isCorrect
    }

    func setRecitationLineMark(index: Int, isCorrect: Bool) {
        recitationLineMarks[index] = isCorrect
    }

    func setRecitationAnnotationMark(originalIndex: Int, isCorrect: Bool) {
        recitationAnnotationMarks[originalIndex] = isCorrect
    }

    func markAllUncheckedRecitationCorrect() {
        guard let item = selectedRecitation else { return }
        if recitationTitleMark == nil { recitationTitleMark = true }
        if !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && recitationAuthorMark == nil {
            recitationAuthorMark = true
        }
        for idx in item.bodyLines.indices where recitationLineMarks[idx] == nil {
            recitationLineMarks[idx] = true
        }
        for entry in activeRecitationAnnotations(for: item) where recitationAnnotationMarks[entry.originalIndex] == nil {
            recitationAnnotationMarks[entry.originalIndex] = true
        }
    }

    func submitRecitationSession() async {
        guard let item = selectedRecitation, !isSubmittingRecitation else { return }
        if recitationMode != .listen && !allRecitationItemsMarked {
            showBanner("还有 \(unmarkedRecitationItemCount) 项未核对，请逐项点「对了」或「错了」")
            return
        }
        stopRecitationPlayback()
        isSubmittingRecitation = true
        defer { isSubmittingRecitation = false }

        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeAnns = activeRecitationAnnotations(for: item)
        let missedTitle: Bool
        let missedAuthor: Bool
        let missedIndices: [Int]
        let missedAnnotationIndices: [Int]
        let totalItems: Int
        let annotationTotal: Int

        if recitationMode == .listen {
            missedTitle = false
            missedAuthor = false
            missedIndices = []
            missedAnnotationIndices = []
            annotationTotal = 0
            totalItems = max(1, item.bodyLines.count)
        } else {
            missedTitle = (recitationTitleMark == false)
            missedAuthor = hasAuthor && (recitationAuthorMark == false)
            missedIndices = (0..<item.bodyLines.count).filter { recitationLineMarks[$0] == false }
            missedAnnotationIndices = activeAnns
                .map(\.originalIndex)
                .filter { recitationAnnotationMarks[$0] == false }
                .sorted()
            annotationTotal = activeAnns.count
            totalItems = max(1, 1 + (hasAuthor ? 1 : 0) + item.bodyLines.count + annotationTotal)
        }
        let missedTotal = (missedTitle ? 1 : 0) + (missedAuthor ? 1 : 0) + missedIndices.count + missedAnnotationIndices.count
        let correctItems = max(0, totalItems - missedTotal)
        let allCorrect = (missedTotal == 0)
        let today = snapshot.day

        if scope != nil && !item.id.hasPrefix("seed-rc-") {
            do {
                let req = ChineseRecitationSessionRequest(
                    itemId: item.id,
                    day: today.rawValue,
                    mode: recitationMode.rawValue,
                    missedIndices: missedIndices,
                    missedTitle: missedTitle,
                    missedAuthor: missedAuthor,
                    missedAnnotationIndices: missedAnnotationIndices,
                    annotationTotal: annotationTotal
                )
                let res = try await pairing.submitChineseRecitationSession(req)
                if let idx = recitationItems.firstIndex(where: { $0.id == res.item.id }) {
                    recitationItems[idx] = res.item
                }
                completedRecitationTodayIds.insert(item.id)
                if allCorrect || recitationMode == .listen {
                    dueRecitationIds.removeAll { $0 == item.id }
                }
                markFinalSprintRecitationCompletedIfMatched(title: item.title, day: today.rawValue)
                let fallbackMsg = recitationMode == .listen
                    ? "完成《\(item.title)》全文听读，小芽能量 +2"
                    : "完成《\(item.title)》默写（对 \(correctItems)/\(totalItems) 项），小芽能量 +\(allCorrect ? 3 : 2)"
                let msg = res.reward?.message ?? fallbackMsg
                lastRecitationSummary = ChineseRecitationResultSummary(
                    title: item.title,
                    mode: recitationMode,
                    totalItems: totalItems,
                    correctItems: correctItems,
                    missedTitle: missedTitle,
                    missedAuthor: missedAuthor,
                    missedIndices: res.missedIndices,
                    missedAnnotationIndices: missedAnnotationIndices,
                    rewardMessage: msg,
                    fertilizer: res.reward?.fertilizer ?? 0
                )
                recitationPhase = .done
                showBanner(msg)
                Task {
                    await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                }
                return
            } catch {
                // Fall through to local offline update so kid progress is never lost
            }
        }

        // Offline / starter fallback: update local SRS state & award local growth energy
        let intervals = [1, 2, 4, 7, 15]
        if let idx = recitationItems.firstIndex(where: { $0.id == item.id }) {
            var updated = recitationItems[idx]
            updated.reviewCount += 1
            updated.lastReviewedDay = today.rawValue
            if recitationMode != .listen {
                if allCorrect {
                    let nextStage = updated.srsStage + 1
                    updated.srsStage = nextStage
                    if nextStage >= intervals.count {
                        updated.status = "mastered"
                        updated.nextReviewDay = nil
                    } else {
                        updated.status = "active"
                        updated.nextReviewDay = today.addingDays(intervals[nextStage]).rawValue
                    }
                } else {
                    updated.srsStage = 0
                    updated.status = "active"
                    updated.nextReviewDay = today.addingDays(1).rawValue
                }
            }
            recitationItems[idx] = updated
        }
        completedRecitationTodayIds.insert(item.id)
        if allCorrect || recitationMode == .listen {
            dueRecitationIds.removeAll { $0 == item.id }
        }
        markFinalSprintRecitationCompletedIfMatched(title: item.title, day: today.rawValue)
        let energy = (allCorrect && recitationMode != .listen) ? 3 : 2
        let noteText = recitationMode == .listen
            ? "完成《\(item.title)》全文听读"
            : "完成《\(item.title)》默写（对 \(correctItems)/\(totalItems) 项）"
        if scope == nil {
            _ = XiaoyaOSKernel.shared.growth.applyExternalGrowthEvent(
                sourceAppId: "chinese-dictation",
                kind: "recitation",
                minutes: 5,
                energy: energy,
                stars: allCorrect ? 1 : 0,
                note: noteText,
                eventId: "chinese-recitation-\(today.rawValue)-\(item.id)"
            )
        }
        let msg = "\(noteText)，小芽能量 +\(energy)"
        lastRecitationSummary = ChineseRecitationResultSummary(
            title: item.title,
            mode: recitationMode,
            totalItems: totalItems,
            correctItems: correctItems,
            missedTitle: missedTitle,
            missedAuthor: missedAuthor,
            missedIndices: missedIndices,
            missedAnnotationIndices: missedAnnotationIndices,
            rewardMessage: msg,
            fertilizer: 0
        )
        recitationPhase = .done
        showBanner(msg)
    }

    func moveToNextDueRecitation() {
        let currentId = selectedRecitationId
        if let nextFocused = todayFocusedRecitationIds.first(where: { $0 != currentId }) {
            selectRecitation(id: nextFocused)
            return
        }
        if let nextDue = dueRecitationIds.first(where: { $0 != currentId && !completedRecitationTodayIds.contains($0) }) {
            selectRecitation(id: nextDue)
            return
        }
        if let nextAny = recitationItems.first(where: { $0.id != currentId && !completedRecitationTodayIds.contains($0.id) }) {
            selectRecitation(id: nextAny.id)
            return
        }
        recitationMode = .listen
        recitationPhase = .study
    }

    private static func starterRecitations(day: StudyDay) -> [ChineseRecitationItem] {
        [
            ChineseRecitationItem(
                id: "seed-rc-shanxing",
                title: "山行",
                author: "[唐] 杜牧",
                category: .poem,
                gradeTerm: "三年级上册",
                unitTag: "第二单元",
                lessonTag: "第4课 古诗三首",
                bodyLines: [
                    "远上寒山石径斜，",
                    "白云生处有人家。",
                    "停车坐爱枫林晚，",
                    "霜叶红于二月花。"
                ],
                clozeLines: [
                    "远上寒山____，",
                    "____有人家。",
                    "停车坐爱____，",
                    "霜叶____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "寒山", meaning: "深秋时节的山。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "石径", meaning: "石头小路。"),
                    ChineseRecitationAnnotation(term: "生处", meaning: "白云产生、缭绕的地方。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "坐", meaning: "因为。", isTextbook: true)
                ],
                translation: "沿着弯弯曲曲的石头小路登上深秋的寒山，在白云缭绕的地方有人家居住。停下马车是因为喜爱深秋枫林的晚景，经霜打过的枫叶比二月的春花还要红艳。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-baidicheng",
                title: "早发白帝城",
                author: "[唐] 李白",
                category: .poem,
                gradeTerm: "三年级上册",
                unitTag: "第六单元",
                lessonTag: "语文园地六",
                bodyLines: [
                    "朝辞白帝彩云间，",
                    "千里江陵一日还。",
                    "两岸猿声啼不住，",
                    "轻舟已过万重山。"
                ],
                clozeLines: [
                    "朝辞白帝____，",
                    "千里江陵____。",
                    "两岸猿声____，",
                    "轻舟已过____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "辞", meaning: "告别。"),
                    ChineseRecitationAnnotation(term: "还", meaning: "归来，返回。"),
                    ChineseRecitationAnnotation(term: "啼", meaning: "啼叫。")
                ],
                translation: "清晨告别高入彩云之间的白帝城，千里之外的江陵一天就能到达。两岸猿猴的啼叫声还在耳边不停地回响，轻快的小船已经驶过层层叠叠的万重高山。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-simaguang",
                title: "司马光",
                author: "《宋史·司马光传》",
                category: .classical,
                gradeTerm: "三年级上册",
                unitTag: "第八单元",
                lessonTag: "第24课 司马光",
                bodyLines: [
                    "群儿戏于庭，一儿登瓮，足跌没水中。",
                    "众皆弃去，光持石击瓮破之，水迸，儿得活。"
                ],
                clozeLines: [
                    "群儿戏于庭，____，足跌没水中。",
                    "众皆弃去，____，水迸，____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "庭", meaning: "庭院。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "瓮", meaning: "口小肚大的陶器。大口为缸，小口为瓮。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "皆", meaning: "全，都。", isTextbook: true),
                    ChineseRecitationAnnotation(term: "迸", meaning: "涌出，喷出。", isTextbook: true)
                ],
                translation: "一群孩子在庭院中玩耍，一个小孩爬上水瓮，失足跌落水中被淹没。其他孩子都吓跑了，只有司马光拿起石头砸破水瓮，水喷涌而出，落水的小孩因此得救。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(1).rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-qiutian",
                title: "秋天的雨（第2自然段）",
                author: "陶金鸿",
                category: .passage,
                gradeTerm: "三上",
                unitTag: "第二单元",
                lessonTag: "第6课 秋天的雨",
                bodyLines: [
                    "秋天的雨，有一盒五彩缤纷的颜料。",
                    "你看，它把黄色给了银杏树，黄黄的叶子像一把把小扇子，扇哪扇哪，扇走了夏天的炎热。",
                    "它把红色给了枫树，红红的枫叶像一枚枚邮票，飘哇飘哇，邮来了秋天的凉爽。"
                ],
                clozeLines: [
                    "秋天的雨，有一盒____的颜料。",
                    "你看，它把黄色给了银杏树，黄黄的叶子像____，扇哪扇哪，扇走了____。",
                    "它把红色给了枫树，红红的枫叶像____，飘哇飘哇，邮来了____。"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "五彩缤纷", meaning: "形容色彩繁多而艳丽。")
                ],
                translation: "用比喻和拟人的手法，写出秋雨给银杏树、枫树带来的绚丽色彩与秋日凉爽。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(2).rawValue
            ),
            ChineseRecitationItem(
                id: "seed-rc-mingyan3",
                title: "语文园地三·日积月累（名言）",
                author: "《论语》《墨子》《孟子》《荀子》",
                category: .proverb,
                gradeTerm: "三上",
                unitTag: "第三单元",
                lessonTag: "语文园地三",
                bodyLines: [
                    "不迁怒，不贰过。（《论语》）",
                    "爱人若爱其身。（《墨子》）",
                    "仁者爱人，有礼者敬人。（《孟子》）",
                    "与人善言，暖于布帛；伤人以言，深于矛戟。（《荀子》）"
                ],
                clozeLines: [
                    "不迁怒，____。（《论语》）",
                    "爱人若____。（《墨子》）",
                    "____，有礼者敬人。（《孟子》）",
                    "与人____，暖于布帛；____，深于矛戟。（《荀子》）"
                ],
                annotations: [
                    ChineseRecitationAnnotation(term: "不迁怒，不贰过", meaning: "不把怒气发泄到别人身上，不重复犯同样的错误。")
                ],
                translation: "四句先秦经典仁爱与待人名言，教导我们不迁怒、不重犯错，以仁爱和礼貌对待他人、口出善言。",
                status: "active",
                srsStage: 0,
                nextReviewDay: day.addingDays(3).rawValue
            )
        ]
    }

    // MARK: - Helpers (Persistence, Homework Sync, Offline Hanzi Lookup)

    func persistSnapshot() {
        let copy = snapshot
        let ownerKey = scope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        Task {
            try? await pairing.saveChineseStudySnapshot(copy, ownerKey: ownerKey)
        }
    }

    private func enqueueOutbox<T: Encodable>(eventId: String, kind: ChineseStudyOutboxKind, encodable: T) {
        guard let data = try? JSONEncoder().encode(encodable) else { return }
        let ownerKey = scope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        let item = ChineseStudyOutboxItem(eventId: eventId, kind: kind, payload: data)
        Task {
            try? await pairing.enqueueChineseStudyAction(item, ownerKey: ownerKey)
            if await pairing.syncPendingChineseStudy() {
                await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
                await homework?.refresh()
            }
        }
    }

    private func completeLinkedHomeworkIfPresent(id: String) {
        guard let homework else { return }
        if homework.items.contains(where: { $0.id == id && $0.status == .pending }) {
            homework.scheduleComplete(id: id) { _ in }
        }
        Task { await homework.refresh() }
    }

    func showBanner(_ text: String) {
        statusBanner = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            if self?.statusBanner == text { self?.statusBanner = nil }
        }
    }

    static func localToday() -> StudyDay {
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        return StudyDay(year: comps.year ?? 2026, month: comps.month ?? 12, day: comps.day ?? 9)
    }

    static func lookupPinyin(for word: String) -> String {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let mutable = NSMutableString(string: trimmed)
        if CFStringTransform(mutable, nil, kCFStringTransformToLatin, false) {
            let transformed = (mutable as String)
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if !transformed.isEmpty && transformed != trimmed {
                return transformed
            }
        }
        let parts = trimmed.map { ch -> String in
            let s = String(ch)
            return HanziStrokeDatabase.shared.getPinyins(s).first ?? ""
        }.filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    static func lookupContextWord(for word: String) -> String {
        guard let first = word.first else { return word }
        let s = String(first)
        let py = HanziStrokeDatabase.shared.getPinyins(s).first ?? ""
        return HanziStrokeDatabase.shared.relatedWords(character: s, pinyin: py, limit: 2).first ?? word
    }

    private static func rolloverToTodayIfNeeded(_ saved: ChineseStudyLocalSnapshot, today: StudyDay) -> ChineseStudyLocalSnapshot {
        guard saved.day != today else { return saved }
        var next = saved
        next.day = today
        next.todaySession = ChineseStudyTodaySessionState(day: today)
        next.todayHandwriting = ChineseStudyHandwritingDraftState(checkDay: today)
        let practiced = Set(saved.practicedFixRecordIds)
        if let resolved = HandwritingScoringEngine.resolveYesterdayFix(
            historyBeforeToday: saved.history.filter { $0.checkDay < today },
            practicedRecordIds: practiced
        ) {
            next.yesterdayFix = ChineseStudyYesterdayFixState(recordId: resolved.recordId, fixChar: resolved.fixChar, practicedToday: false)
        } else {
            next.yesterdayFix = nil
        }
        return next
    }

    private static func starterSnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
        let starterFix = HandwritingFixChar(
            char: "橘",
            issueDimension: .structure,
            howToFix: "木字旁写瘦一点（占左 1/3），最后一竖压竖中线",
            practiceCount: 3,
            tomorrowRule: "木字旁收窄到 1/3，最后一竖压中线"
        )
        let words: [DictationWord] = [
            DictationWord(id: "seed-1", text: "暴风雨", pinyin: "bào fēng yǔ", contextWord: "暴风雨来了", tip: "底是氺不是水", sources: [.dictationError], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 2),
            DictationWord(id: "seed-2", text: "蜡烛", pinyin: "là zhú", contextWord: "点亮一根小蜡烛", tip: "虫字旁，别写成月", sources: [.dictationError], status: .active, srsStage: 1, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-3", text: "蝴蝶", coreChar: "蝶", pinyin: "hú dié", contextWord: "五彩的蝴蝶", tip: "右边世别少一竖", sources: [.hanziLookup], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-4", text: "奶酪", pinyin: "nǎi lào", contextWord: "一块大奶酪", tip: "酉里有一短横别漏", sources: [.lessonImport, .dictationError], status: .active, srsStage: 0, nextReviewDay: day, wrongCount: 1),
            DictationWord(id: "seed-5", text: "温暖", pinyin: "wēn nuǎn", contextWord: "温暖的阳光", tip: "爰中间是短横", sources: [.homeworkPinyin], status: .active, srsStage: 1, nextReviewDay: day, wrongCount: 1)
        ]
        let lessons: [DictationLesson] = [
            DictationLesson(
                id: "seed-l11",
                lessonNo: 1,
                title: "第1课 大青树下的小学",
                scheduledDay: day,
                mode: .wordList,
                sourceBook: "教材帮三上",
                words: [
                    LessonWordEntry(text: "奶酪"),
                    LessonWordEntry(text: "宣布"),
                    LessonWordEntry(text: "诱人"),
                    LessonWordEntry(text: "犹豫", isSupplement: true)
                ],
                pinyinItems: [
                    LessonPinyinItem(char: "绒", word: "绒球花", pinyin: "róng"),
                    LessonPinyinItem(char: "昂", word: "高昂", pinyin: "áng"),
                    LessonPinyinItem(char: "墙", word: "墙壁", pinyin: "qiáng"),
                    LessonPinyinItem(char: "晃", word: "摇晃", pinyin: "huàng")
                ],
                polyphoneItems: [
                    LessonPolyphoneItem(
                        char: "假",
                        readings: [
                            LessonPolyphoneReading(pinyin: "jià", words: ["放假", "假期"]),
                            LessonPolyphoneReading(pinyin: "jiǎ", words: ["真假", "假装"])
                        ],
                        sentence: "放假了，我开心地跳起来，可不是假装的。",
                        answers: ["jià", "jiǎ"]
                    ),
                    LessonPolyphoneItem(
                        char: "少",
                        readings: [
                            LessonPolyphoneReading(pinyin: "shào", words: ["少年", "少女"]),
                            LessonPolyphoneReading(pinyin: "shǎo", words: ["多少", "很少"])
                        ],
                        sentence: "这位少年读过很多书，写的错别字很少。",
                        answers: ["shào", "shǎo"]
                    )
                ]
            ),
            DictationLesson(
                id: "seed-l12",
                lessonNo: 12,
                title: "第12课 总也倒不了的老屋",
                scheduledDay: day,
                mode: .checkinOnly,
                sourceBook: "家长报词"
            )
        ]
        return ChineseStudyLocalSnapshot(
            day: day,
            words: words,
            lessons: lessons,
            yesterdayFix: ChineseStudyYesterdayFixState(recordId: "seed-prev-fix", fixChar: starterFix, practicedToday: false)
        )
    }
}

// MARK: - Lock-Protected Wrapper around XiaoyaCore's VoiceWordPauseSegmenter

private final class LiveVoiceWordSegmenterBox: @unchecked Sendable {
    private struct State {
        var segmenter: VoiceWordPauseSegmenter
        var nextSequenceId: Int
    }

    private let lock: OSAllocatedUnfairLock<State>

    init(sampleRate: Double, initialSequenceId: Int = 1) {
        self.lock = OSAllocatedUnfairLock(initialState: State(
            segmenter: VoiceWordPauseSegmenter(sampleRate: sampleRate, initialSequenceId: initialSequenceId),
            nextSequenceId: initialSequenceId
        ))
    }

    func ingest(pointer: UnsafePointer<Float>, count: Int) -> VoiceWordSegmenterTick {
        guard count > 0 else {
            return VoiceWordSegmenterTick(level: 0, isSpeaking: false, emittedSegment: nil, didIdleTimeout: false)
        }
        let samples = Array(UnsafeBufferPointer(start: pointer, count: count))
        return lock.withLock { state in
            let tick = state.segmenter.ingest(samples: samples)
            if let emitted = tick.emittedSegment {
                state.nextSequenceId = max(state.nextSequenceId, emitted.sequenceId + 1)
            }
            return tick
        }
    }

    func flushFinalIfNeeded() -> VoiceWordSegment? {
        lock.withLock { state in
            let segment = state.segmenter.flushFinalIfNeeded()
            if let segment {
                state.nextSequenceId = max(state.nextSequenceId, segment.sequenceId + 1)
            }
            return segment
        }
    }

    func currentNextSequenceId() -> Int {
        lock.withLock { $0.nextSequenceId }
    }
}
