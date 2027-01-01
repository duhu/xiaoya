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
                dictationPrefetchKey = ""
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
            if dictationPhase != .speak && dictationPhase != .ready {
                dictationPrefetchTask?.cancel()
                dictationPrefetchTask = nil
                dictationPrefetchKey = ""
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
    /// Indices in `dictationQueue` whose audio has genuinely played (guards against silent skips).
    @Published var spokenWordIndices: Set<Int> = []
    /// Per-question verification map: `nil` = unchecked (neutral), `true` = correct, `false` = wrong.
    @Published var gradeMarks: [String: Bool] = [:]
    @Published var isComebackSession: Bool = false
    /// User-selected lesson IDs for free multi-lesson dictation (empty = today's scheduled plan).
    @Published var selectedDictationLessonIds: Set<String> = []
    var activeSourceSessionId: String?
    var lastSubmittedSessionId: String?
    @Published var rejectedStudyAction: (eventId: String, reason: String)?
    @Published var retryingStudyAction = false
    private var parentWordRetry: (fields: [String?], words: [PlatformChineseStudyWordCreateEntry], eventId: String)?
    @Published var dictationDelivery: ChineseStudyDeliveryState?
    var recitationSessionId = UUID().uuidString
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
    @Published var lastSubmittedDictationItems: [DictationSessionItem] = []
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
    @Published var readingQuizPresented = false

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
    var readingBaseURL: URL? = nil
    var readingRefreshTask: Task<Void, Never>? = nil
    var readingRefreshTaskId: UUID? = nil
    var readingHomeworkTaskId: String?
    var readingContext = UUID()
    @Published private(set) var readingLibraryRoute: PlatformReadingLibraryRoute?
    @Published private(set) var readingLibraryPage: PlatformReadingLibraryPage?
    @Published private(set) var readingLibraryError: String?
    var readingLibraryTask: Task<Void, Never>?
    var readingLibraryOpenedAt: Date?

    // Shared UI sheets & voice input
    @Published var inspectingStrokeWord: String? = nil
    @Published var showWorksheetPrintSheet: Bool = false
    @Published var showTodayDictationReport: Bool = false
    @Published var isRecordingVoiceNote: Bool = false
    @Published var activeVoiceTarget: String? = nil
    @Published var statusBanner: String? = nil

    let pairing: PlatformPairingClient
    weak var homework: NativeHomeworkController?

    func scanRelayConfiguration(title: String) async -> ExamCastRelayConfiguration? {
        guard let creds = await pairing.activeDeviceRelayCredentials() else { return nil }
        return ExamCastRelayConfiguration(baseURL: creds.baseURL, bearerToken: creds.bearerToken, title: title)
    }
    var hasCompletedInitialLoad: Bool = false
    var peekTask: Task<Void, Never>?
    var autoPlayTimerTask: Task<Void, Never>?
    var speakTask: Task<Void, Never>?
    var dictationPrefetchTask: Task<Void, Never>?
    var dictationPrefetchKey: String = ""
    var inFlightDictationTTS: [String: Task<(data: Data, playbackSpeed: Float)?, Never>] = [:]
    var recitationSpeakTask: Task<Void, Never>?
    var recitationPeekTask: Task<Void, Never>?
    var activeAITask: Task<Void, Never>?
    var activeAITaskId: UUID?
    var voiceCapture: HanziAudioCapture?
    var audioLockToken: UUID?
    var voiceTargetCompletion: ((String) -> Void)?
    var voiceSessionId: UUID?
    var voiceWordLoopId: UUID?
    var liveWordAudioEngine: AVAudioEngine?
    var liveWordSegmenter: LiveVoiceWordSegmenterBox?
    var voiceEntryEpoch: Int = 0
    var pendingVoiceSegments: [(seq: Int, segment: VoiceWordSegment)] = []
    var activeVoiceTasks: [Int: Task<Void, Never>] = [:]
    var completedVoiceResults: [Int: [String]] = [:]
    var nextVoiceSequenceId: Int = 1
    var nextExpectedVoiceDeliverySeq: Int = 1
    var isFlushingVoiceDeliveries: Bool = false
    var speechGeneration: Int = 0
    var lastDictationStepUptime: TimeInterval = 0
    var currentWordPresentedUptime: TimeInterval = 0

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
        stopDictationPlayback()
        screen = .home
        gradeMarks = [:]
        aiDictationGrade = nil
        dictationQueue = []
        pinyinQueue = []
        polyphoneQueue = []
        lastHandwritingReward = nil
        recitationSessionId = UUID().uuidString
        scope = newScope
        snapshot = Self.emptySnapshot(day: Self.localToday())
        recitationItems = []
        dueRecitationIds = []
        completedRecitationTodayIds = []
        selectedRecitationId = nil
        selectedDictationLessonIds = []
        activeSessionLessonIds = []
        activeSourceSessionId = nil
        lastSubmittedSessionId = nil
        parentWordRetry = nil
        rejectedStudyAction = nil
        retryingStudyAction = false
        dictationDelivery = nil
        activeSessionLessonTitles = []
        activeSessionIsCustomLessons = false
        lastSubmittedDictationItems = []
        lastDictationReward = nil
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

    func resetReading(taskId: String?) {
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

    func resetReadingProgress() {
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
            await refreshRejectedAction(activeScope)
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
        // Refresh an open `.ready` preview if server prompts or scheduled lessons changed,
        // while never disrupting an active `.speak` / `.grade` / `.summary` practice session.
        if screen == .dictation && dictationPhase == .ready && !isComebackSession
            && !activeSessionIsCustomLessons && activeFinalSprintDay == nil {
            let refreshedWorkout = todayWorkout
            let refreshedLessonIds = pendingTodayScheduledWordLessons.map(\.id)
            let stagedDiffers = dictationQueue.map(\.text) != refreshedWorkout.words.map(\.text)
                || pinyinQueue != refreshedWorkout.pinyin
                || polyphoneQueue != refreshedWorkout.polyphones
                || activeSessionLessonIds != refreshedLessonIds
            if availableDictationSections.isEmpty || (stagedDiffers && refreshedWorkout.count > 0) {
                startDictation()
            }
        }
        hasCompletedInitialLoad = true
    }

    static func emptySnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
        ChineseStudyLocalSnapshot(day: day)
    }

    // MARK: - Derived Kid-Friendly State

    var todayWorkout: DictationWorkout {
        if let planned = snapshot.plannedWorkout { return planned }
        return EbbinghausScheduler.buildWorkout(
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

    func upsertLocalWord(_ updated: DictationWord) {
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

    func removeLocalWords(ids: Set<String>) {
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

        if let owner = scope {
            let fields: [String?] = [rawText, source.rawValue, snapshot.day.rawValue, String(pinToday),
                                     gradeTerm, unitTag, lessonTag, wordKind, lessonId]
            if parentWordRetry?.fields != fields || parentWordRetry?.words != entries {
                parentWordRetry = (fields, entries, UUID().uuidString)
            }
            guard let eventId = parentWordRetry?.eventId else { return false }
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
                    lessonId: lessonId,
                    eventId: eventId,
                    expectedScope: owner
                )
                guard scope == owner else { return false }
                parentWordRetry = nil
                if let savedWords = res.words {
                    for w in savedWords { upsertLocalWord(w) }
                }
                persistSnapshot()
                await loadAndRefresh()
                await homework?.refresh()
                guard scope == owner else { return false }
                showBanner(pinToday ? "已添加 \(res.count) 个词并加入今日默写" : "已添加 \(res.count) 个词到词库")
                return true
            } catch {
                guard scope == owner else { return false }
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
        let needsRefresh = !hasCompletedInitialLoad
            || snapshot.day != Self.localToday()
            || (scope != nil && snapshot.dictationPrompts == nil)
        if !needsRefresh {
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

    func dispatchQuickTodayDictationNow() {
        selectedDictationLessonIds = []
        onlyPinnedDictationMode = false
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
    func startReadingRefreshIfNeeded() -> Task<Void, Never> {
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

    func performRefreshReadingToday(expectedScope: PlatformGrowthScope?, taskId: UUID) async {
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
        let draft = snapshot.todayHandwriting
        if let owner = scope {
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
            do {
                let item = ChineseStudyOutboxItem(eventId: eventId, kind: .submitHandwritingCheck,
                                                  payload: try JSONEncoder().encode(payload))
                try pairing.persistStudyAction(item, ownerKey: owner.ownerKey)
            } catch {
                showBanner("自检未保存，请保留本页并重试")
                return
            }
            Task {
                let result = try? await pairing.flushStudyAction(key: eventId, scope: owner)
                await refreshRejectedAction(owner)
                guard scope == owner, result?.state == .confirmed else { return }
                if snapshot.todayHandwriting.checkId == draft.checkId { lastHandwritingReward = result?.reward }
                await XiaoyaOSKernel.shared.flushPendingGrowthEvents()
                if let growth = try? await pairing.fetchGrowthSnapshot(scope: owner), scope == owner {
                    XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growth, scope: owner)
                }
                await homework?.refresh()
            }
        }
        snapshot.todayHandwriting.selfSubmitted = true
        handwritingStep = 4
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
        }
        persistSnapshot()
        showBanner(scope == nil ? "写字自检已完成" : "自检已保存，正在同步给家长")
    }

    func refreshRejectedAction(_ owner: PlatformGrowthScope) async {
        let action = try? await pairing.firstRejectedStudyAction(scope: owner)
        guard scope == owner else { return }
        rejectedStudyAction = action
    }

    func retryRejectedAction() async {
        guard let owner = scope, let action = rejectedStudyAction, !retryingStudyAction else { return }
        retryingStudyAction = true
        defer { if scope == owner { retryingStudyAction = false } }
        do {
            let result = try await pairing.flushStudyAction(key: action.eventId, scope: owner, retry: true)
            guard scope == owner else { return }
            if let id = lastSubmittedSessionId, action.eventId == "dict-" + id {
                dictationDelivery = result.state
            }
            switch result.state {
            case .confirmed:
                showBanner("平台已确认收到记录")
                await loadAndRefresh()
                await homework?.refresh()
            case .pending: showBanner("记录仍保存在本机，等待同步")
            case .rejected(let reason): showBanner(reason)
            }
            await refreshRejectedAction(owner)
        } catch {
            if scope == owner { showBanner("未能重试，记录仍保存在本机") }
        }
    }

    // MARK: - Helpers (Persistence,    // MARK: - Helpers (Persistence, Homework Sync, Offline Hanzi Lookup)

    func persistSnapshot() {
        let copy = snapshot
        let ownerKey = scope?.ownerKey ?? PlatformPairingClient.localChineseStudyOwnerKey
        Task {
            try? await pairing.saveChineseStudySnapshot(copy, ownerKey: ownerKey)
        }
    }

    func enqueueOutbox<T: Encodable>(eventId: String, kind: ChineseStudyOutboxKind, encodable: T) {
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

    func completeLinkedHomeworkIfPresent(id: String) {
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

    static func rolloverToTodayIfNeeded(_ saved: ChineseStudyLocalSnapshot, today: StudyDay) -> ChineseStudyLocalSnapshot {
        guard saved.day != today else { return saved }
        var next = saved
        next.day = today
        next.dictationPrompts = nil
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

    static func starterSnapshot(day: StudyDay) -> ChineseStudyLocalSnapshot {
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

final class LiveVoiceWordSegmenterBox: @unchecked Sendable {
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
