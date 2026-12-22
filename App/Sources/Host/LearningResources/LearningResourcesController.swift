import AppKit
import Combine
import Foundation
import PDFKit
import XiaoyaCore
import XiaoyaPlatform

enum LearningResourcesTab: String, CaseIterable, Identifiable {
    case today
    case library

    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return "今日伴读"
        case .library: return "全部资料"
        }
    }
}

enum LearningSidebarFilter: Equatable {
    case all
    case type(String)
    case subject(String)
    case folder(String)

    var breadcrumbTitle: String {
        switch self {
        case .all: return "全部资料"
        case .type(let t):
            switch t {
            case "book": return "精读伴读书"
            case "pdf": return "课本与讲义"
            case "image_set": return "图片资料"
            case "media": return "视频与音频"
            default: return t
            }
        case .subject(let s): return s
        case .folder(let f): return f
        }
    }
}

enum LearningBrowserViewMode: String {
    case grid
    case list
}

enum PaperReadingStagePhase: Equatable {
    case reading
    case confirmPages
    case review
}

enum LearningSidebarDestination: Equatable, Hashable {
    case today
    case books
    case allFiles
    case fileKind(String)
    case uncategorized
    case folder(String)
}

struct LearningBookVolumeEntry: Identifiable, Equatable {
    let item: PlatformLearningResourceItem
    let volumeLabel: String
    let volumeOrder: Int

    var id: String { item.id }
}

struct LearningBookSeriesGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let isMultiVolume: Bool
    let volumes: [LearningBookVolumeEntry]

    var primaryBook: PlatformLearningResourceItem? { volumes.first?.item }
    var author: String { primaryBook?.author ?? "" }
    var gradeTerm: String { primaryBook?.gradeTerm ?? "" }
    var folder: String { primaryBook?.folder ?? "" }
    var subject: String { primaryBook?.subject ?? "" }
    var totalLessons: Int { volumes.reduce(0) { $0 + $1.item.lessonCount } }
    var totalChapters: Int { volumes.reduce(0) { $0 + $1.item.chapterCount } }
    var pdfBoundCount: Int { volumes.filter { $0.item.originalPDF != nil }.count }
}

struct LearningImageGalleryContext: Equatable, Identifiable {
    let id = UUID()
    let files: [PlatformLearningFile]
    var currentIndex: Int

    var currentFile: PlatformLearningFile? {
        guard files.indices.contains(currentIndex) else { return nil }
        return files[currentIndex]
    }
}

struct LearningPDFReaderContext: Equatable, Identifiable {
    enum Mode: Equatable {
        case bookPreview(bookId: String, pdfSummary: PlatformResourcePDFSummary, allowFullPreview: Bool, initialPage: Int)
        case learningFile(file: PlatformLearningFile, initialPage: Int)
        case questionReference(logId: String, question: PlatformPaperQuestion, pdfRevision: String?)
    }

    let id = UUID()
    let title: String
    let mode: Mode
}

struct LearningFullscreenVideoContext: Equatable, Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let mediaPath: String
    let durationSeconds: Int
    let lessonParts: [PlatformLessonPart]
    let targetPartIds: Set<String>
    let mediaPlaylist: [PlatformResourceUnit]
    var activeMediaItemId: String?
}

struct PaperReadingStageContext: Equatable {
    let book: PlatformResourceHeader
    let lesson: PlatformResourceUnit?
    let schedule: PlatformPaperScheduleItem?
    let activeBookmark: PlatformPaperBookmark?
    let coveredPages: Set<Int>
    var mode: String
    let startedAt: Date
    var usedAudio: Bool = false
    var usedVideo: Bool = false
    var phase: PaperReadingStagePhase = .reading

    // Step 1 state
    let suggestedPages: Set<Int>
    var selectedPages: Set<Int>
    var bookmarkPageText: String = ""
    var bookmarkNote: String = ""
    var pendingLogId: String = "plog-\(UUID().uuidString.prefix(12).lowercased())"

    // Step 2 state
    var activeLog: PlatformPaperLog?
    var pendingSubmitId: String = "psub-\(UUID().uuidString.prefix(12).lowercased())"
    var selectedAnswers: [String: Int] = [:]
    var completeScheduleChecked: Bool
    var lastReviewResult: PlatformPaperReviewSubmitResponse?

    var isFreeReading: Bool { schedule == nil }

    var pageBounds: ClosedRange<Int> {
        let start = max(1, book.bodyPageStart ?? 1)
        let end = max(start, book.bodyPageEnd ?? max(start + 24, (lesson?.parts.map(\.pageEnd).max() ?? start + 24)))
        return start...min(start + 299, end)
    }

    var sortedSelectedPages: [Int] {
        selectedPages.sorted()
    }

    var newCoverageCount: Int {
        selectedPages.filter { !coveredPages.contains($0) }.count
    }

    var repeatCount: Int {
        selectedPages.filter { coveredPages.contains($0) }.count
    }
}

@MainActor
final class LearningResourcesController: ObservableObject {
    let pairing: PlatformPairingClient
    private weak var homework: NativeHomeworkController?

    @Published var activeTab: LearningResourcesTab = .library {
        didSet {
            if activeTab == .today && sidebarDestination != .today {
                sidebarDestination = .today
            } else if activeTab == .library && sidebarDestination == .today {
                sidebarDestination = (!learningFiles.isEmpty || bookResources.isEmpty) ? .allFiles : .books
            }
        }
    }
    @Published var sidebarDestination: LearningSidebarDestination = .allFiles
    @Published var sidebarFilter: LearningSidebarFilter = .all
    @Published var searchQuery: String = ""
    @Published var viewMode: LearningBrowserViewMode = .grid

    @Published var isLoadingLibrary = false
    @Published var isLoadingDetail = false
    @Published var isSubmittingStage = false
    @Published var errorMessage: String?
    @Published var bannerNotice: String?

    @Published var resources: [PlatformLearningResourceItem] = []
    @Published var facets: PlatformLearningLibraryFacets = .init()
    @Published var paperToday: PlatformPaperTodayResponse?
    @Published var openedResource: PlatformLearningResourceDetailResponse?
    @Published var selectedBookSeriesId: String? = nil
    @Published var stage: PaperReadingStageContext?

    // Standard flat-folder learning files state
    @Published var learningFolders: [PlatformLearningFolder] = []
    @Published var learningFiles: [PlatformLearningFile] = []
    @Published var totalLearningFiles: Int = 0
    @Published var uncategorizedFileCount: Int = 0
    @Published var fileKindCounts: [String: Int] = [:]

    // Parent PIN-unlocked file management mode
    @Published var isParentManageUnlocked: Bool = false
    @Published var isUploadingFiles: Bool = false
    @Published var uploadProgressText: String?
    @Published var uploadProgressFraction: Double = 0
    var requestParentPinAuth: ((@escaping @MainActor (Bool) -> Void) -> Void)?
    private var parentAutoLockTask: Task<Void, Never>?
    private static let parentManageLockSeconds: UInt64 = 15 * 60

    // Viewers state
    @Published var fullscreenVideo: LearningFullscreenVideoContext?
    @Published var pdfReader: LearningPDFReaderContext?
    @Published var imageGallery: LearningImageGalleryContext?
    @Published var openedAudioFile: PlatformLearningFile?
    @Published var addedWordTexts: Set<String> = []

    let mediaPlayer = ChineseReadingMediaPlayerModel()

    // Bounded in-memory + persistent disk thumbnail cache for file grid cards (image + PDF cover page 1).
    private var thumbnailCache: [String: NSImage] = [:]
    private var thumbnailCacheOrder: [String] = []
    private var inFlightThumbnails: [String: Task<NSImage?, Never>] = [:]
    private static let maxThumbnailCacheEntries = 96
    private nonisolated static let maxDiskThumbnailFiles = 300
    private nonisolated static let maxDiskThumbnailBytes: Int64 = 40 * 1024 * 1024

    // Bounded in-memory LRU caches (non-@Published to avoid overlay re-render storms; purged on close).
    private var pdfPageCache: [String: Data] = [:]
    private var pdfPageCacheOrder: [String] = []
    private var pdfPageCacheBytes: Int = 0
    private static let maxPDFPageCacheEntries = 10
    private static let maxPDFPageCacheBytes = 24 * 1024 * 1024

    private struct CachedImageEntry {
        let image: NSImage
        let estimatedBytes: Int
    }

    private var imageDataCache: [String: CachedImageEntry] = [:]
    private var imageCacheOrder: [String] = []
    private var imageCacheEstimatedBytes: Int = 0
    private static let maxImageCacheEntries = 12
    private static let maxImageCacheBytes = 48 * 1024 * 1024

    private var scope: PlatformGrowthScope?
    private var mediaLoadTask: Task<Void, Never>?
    private var mediaLoadToken: UInt64 = 0
    private var activeMediaLoadPath: String?
    private var activeMediaLoadStartsPlayback = false
    private var hasAutoSelectedInitialTab = false

    init(pairing: PlatformPairingClient, homework: NativeHomeworkController? = nil) {
        self.pairing = pairing
        self.homework = homework
    }

    private func cancelMediaLoad() {
        mediaLoadTask?.cancel()
        mediaLoadTask = nil
        mediaLoadToken &+= 1
        activeMediaLoadPath = nil
        activeMediaLoadStartsPlayback = false
    }

    private func startMediaLoad(
        path: String,
        startsPlayback: Bool,
        action: @escaping @MainActor (LearningResourcesController, URL) -> Void
    ) {
        cancelMediaLoad()
        let token = mediaLoadToken
        activeMediaLoadPath = path
        activeMediaLoadStartsPlayback = startsPlayback
        mediaLoadTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.mediaLoadToken == token {
                    self.mediaLoadTask = nil
                    self.activeMediaLoadPath = nil
                    self.activeMediaLoadStartsPlayback = false
                }
            }
            guard let url = await self.pairing.resolveReadingMediaURL(path), !Task.isCancelled else { return }
            action(self, url)
        }
    }

    func stopAndReleaseMedia() {
        cancelMediaLoad()
        mediaPlayer.stopAndRelease()
    }

    private func purgeMemoryCaches() {
        pdfPageCache.removeAll(keepingCapacity: false)
        pdfPageCacheOrder.removeAll(keepingCapacity: false)
        pdfPageCacheBytes = 0
        imageDataCache.removeAll(keepingCapacity: false)
        imageCacheOrder.removeAll(keepingCapacity: false)
        imageCacheEstimatedBytes = 0
        for task in inFlightThumbnails.values { task.cancel() }
        inFlightThumbnails.removeAll(keepingCapacity: false)
        thumbnailCache.removeAll(keepingCapacity: false)
        thumbnailCacheOrder.removeAll(keepingCapacity: false)
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        scope = newScope
        stopAndReleaseMedia()
        lockParentManageMode()
        openedResource = nil
        stage = nil
        fullscreenVideo = nil
        pdfReader = nil
        imageGallery = nil
        openedAudioFile = nil
        purgeMemoryCaches()
        resources = []
        learningFolders = []
        learningFiles = []
        totalLearningFiles = 0
        uncategorizedFileCount = 0
        fileKindCounts = [:]
        paperToday = nil
        errorMessage = nil
        hasAutoSelectedInitialTab = false
    }

    func cleanupOnClose() {
        stopAndReleaseMedia()
        lockParentManageMode()
        fullscreenVideo = nil
        pdfReader = nil
        imageGallery = nil
        openedAudioFile = nil
        purgeMemoryCaches()
        bannerNotice = nil
        errorMessage = nil
    }

    // MARK: - Parent PIN Manage Mode

    func requestParentUnlock() {
        guard !isParentManageUnlocked else { return }
        guard let requestParentPinAuth else {
            errorMessage = "当前环境无法发起家长 PIN 验证。"
            return
        }
        requestParentPinAuth { [weak self] ok in
            guard let self, ok else { return }
            self.isParentManageUnlocked = true
            self.bannerNotice = "家长管理模式已解锁：可添加、移动或整理学习文件。"
            self.bumpParentAutoLockTimer()
        }
    }

    func lockParentManageMode() {
        parentAutoLockTask?.cancel()
        parentAutoLockTask = nil
        isParentManageUnlocked = false
    }

    func bumpParentAutoLockTimer() {
        guard isParentManageUnlocked else { return }
        parentAutoLockTask?.cancel()
        parentAutoLockTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.parentManageLockSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isParentManageUnlocked = false
        }
    }

    // MARK: - Books & Standard Files Filtering

    static func parseBookSeries(from rawTitle: String) -> (seriesTitle: String, volumeLabel: String, volumeOrder: Int, isVolume: Bool) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let nsTitle = title as NSString
        let fullRange = NSRange(location: 0, length: nsTitle.length)

        if let regex = try? NSRegularExpression(pattern: #"^(.+?)\s*[（(]?\s*第\s*0*([1-9][0-9]*)\s*[册卷]\s*[）)]?$"#),
           let match = regex.firstMatch(in: title, range: fullRange),
           match.numberOfRanges >= 3 {
            let rawBase = nsTitle.substring(with: match.range(at: 1))
            let base = rawBase.replacingOccurrences(of: #"[·•\-—_\s]+$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let num = Int(nsTitle.substring(with: match.range(at: 2))) ?? 999
            return (base.isEmpty ? title : base, "第\(num)册", num, true)
        }

        if let regex = try? NSRegularExpression(pattern: #"^(.+?)\s*[（(]\s*([上中下])册\s*[）)]$"#),
           let match = regex.firstMatch(in: title, range: fullRange),
           match.numberOfRanges >= 3 {
            let base = nsTitle.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let labelChar = nsTitle.substring(with: match.range(at: 2))
            let order = labelChar == "上" ? 1 : (labelChar == "中" ? 2 : 3)
            return (base.isEmpty ? title : base, "\(labelChar)册", order, true)
        }

        return (title, "", 999, false)
    }

    var bookResources: [PlatformLearningResourceItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return resources.filter { item in
            guard item.resourceType == "book" else { return false }
            guard !trimmed.isEmpty else { return true }
            return item.title.lowercased().contains(trimmed)
                || item.author.lowercased().contains(trimmed)
                || item.subject.lowercased().contains(trimmed)
                || item.folder.lowercased().contains(trimmed)
                || item.gradeTerm.lowercased().contains(trimmed)
        }.sorted { lhs, rhs in
            if lhs.isPaperGuided != rhs.isPaperGuided { return lhs.isPaperGuided }
            let cmp = lhs.title.localizedStandardCompare(rhs.title)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    var bookSeriesGroups: [LearningBookSeriesGroup] {
        var seriesBuckets: [String: [LearningBookVolumeEntry]] = [:]
        var seriesTitles: [String: String] = [:]
        var standalones: [LearningBookSeriesGroup] = []

        for item in bookResources {
            let parsed = Self.parseBookSeries(from: item.title)
            if parsed.isVolume {
                let key = "series:\(parsed.seriesTitle)"
                seriesTitles[key] = parsed.seriesTitle
                seriesBuckets[key, default: []].append(
                    LearningBookVolumeEntry(
                        item: item,
                        volumeLabel: parsed.volumeLabel,
                        volumeOrder: parsed.volumeOrder
                    )
                )
            } else {
                standalones.append(
                    LearningBookSeriesGroup(
                        id: "single:\(item.id)",
                        title: item.title,
                        isMultiVolume: false,
                        volumes: [LearningBookVolumeEntry(item: item, volumeLabel: "", volumeOrder: 999)]
                    )
                )
            }
        }

        var result: [LearningBookSeriesGroup] = []
        for (key, entries) in seriesBuckets {
            let sorted = entries.sorted { lhs, rhs in
                if lhs.volumeOrder != rhs.volumeOrder { return lhs.volumeOrder < rhs.volumeOrder }
                return lhs.item.title.localizedStandardCompare(rhs.item.title) == .orderedAscending
            }
            if sorted.count >= 2 {
                result.append(
                    LearningBookSeriesGroup(
                        id: key,
                        title: seriesTitles[key] ?? sorted[0].item.title,
                        isMultiVolume: true,
                        volumes: sorted
                    )
                )
            } else if let only = sorted.first {
                standalones.append(
                    LearningBookSeriesGroup(
                        id: "single:\(only.item.id)",
                        title: only.item.title,
                        isMultiVolume: false,
                        volumes: [only]
                    )
                )
            }
        }

        result.append(contentsOf: standalones)
        return result.sorted { lhs, rhs in
            if lhs.isMultiVolume != rhs.isMultiVolume { return lhs.isMultiVolume }
            let cmp = lhs.title.localizedStandardCompare(rhs.title)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    var activeBookSeries: LearningBookSeriesGroup? {
        guard let selectedBookSeriesId else { return nil }
        return bookSeriesGroups.first { $0.id == selectedBookSeriesId && $0.isMultiVolume }
    }

    var isShowingFilesView: Bool {
        switch sidebarDestination {
        case .allFiles, .fileKind, .uncategorized, .folder:
            return true
        case .today, .books:
            return false
        }
    }

    var activeUploadFolderId: String? {
        if case .folder(let folderId) = sidebarDestination {
            return folderId
        }
        return nil
    }

    var activeUploadFolderName: String {
        if case .folder(let folderId) = sidebarDestination,
           let match = learningFolders.first(where: { $0.id == folderId }) {
            return match.name
        }
        return "未归类"
    }

    var currentDestinationTitle: String {
        switch sidebarDestination {
        case .today: return "今日伴读"
        case .books: return activeBookSeries?.title ?? "精读伴读书"
        case .allFiles: return "全部文件"
        case .uncategorized: return "未归类"
        case .fileKind(let kind):
            switch kind {
            case "pdf": return "PDF 课本"
            case "image": return "图片"
            case "audio": return "音频"
            case "video": return "视频"
            case "media": return "音视频"
            default: return kind
            }
        case .folder(let folderId):
            return learningFolders.first(where: { $0.id == folderId })?.name ?? "文件夹"
        }
    }

    var filteredLearningFiles: [PlatformLearningFile] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return learningFiles.filter { file in
            switch sidebarDestination {
            case .allFiles:
                break
            case .uncategorized:
                if file.folderId != nil { return false }
            case .folder(let fid):
                if file.folderId != fid { return false }
            case .fileKind(let kind):
                if kind == "media" {
                    if !file.isAudio && !file.isVideo { return false }
                } else if file.fileKind != kind {
                    return false
                }
            case .today, .books:
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return file.title.lowercased().contains(trimmed)
                || file.filename.lowercased().contains(trimmed)
                || file.folderName.lowercased().contains(trimmed)
        }
    }

    var todoBadgeCount: Int {
        let pendingScheds = paperToday?.schedules.filter { !$0.isCompleted }.count ?? 0
        let pendingReviews = paperToday?.pendingReviewLogs.count ?? 0
        return pendingScheds + pendingReviews
    }

    private static func resourceTypeRank(_ type: String) -> Int {
        switch type {
        case "book": return 0
        case "media": return 1
        case "pdf": return 2
        case "image_set": return 3
        default: return 9
        }
    }

    var filteredResources: [PlatformLearningResourceItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let matched = resources.filter { item in
            switch sidebarFilter {
            case .all: break
            case .type(let t):
                if item.resourceType != t { return false }
            case .subject(let s):
                if item.subject != s { return false }
            case .folder(let f):
                if item.folder != f { return false }
            }
            guard !trimmed.isEmpty else { return true }
            return item.title.lowercased().contains(trimmed)
                || item.author.lowercased().contains(trimmed)
                || item.subject.lowercased().contains(trimmed)
                || item.folder.lowercased().contains(trimmed)
                || item.gradeTerm.lowercased().contains(trimmed)
        }

        return matched.sorted { lhs, rhs in
            let lr = Self.resourceTypeRank(lhs.resourceType)
            let rr = Self.resourceTypeRank(rhs.resourceType)
            if lr != rr { return lr < rr }
            let folderCmp = lhs.folder.localizedStandardCompare(rhs.folder)
            if folderCmp != .orderedSame { return folderCmp == .orderedAscending }
            let titleCmp = lhs.title.localizedStandardCompare(rhs.title)
            if titleCmp != .orderedSame { return titleCmp == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    func todaySchedule(forBookId bookId: String) -> PlatformPaperScheduleItem? {
        let matches = (paperToday?.schedules ?? []).filter { $0.bookId == bookId }
        return matches.first(where: { !$0.isCompleted }) ?? matches.first
    }

    func pendingReviewLog(forBookId bookId: String) -> PlatformPaperLog? {
        (paperToday?.pendingReviewLogs ?? []).first(where: { $0.bookId == bookId })
    }

    func refreshAll() async {
        isLoadingLibrary = true
        errorMessage = nil
        defer { isLoadingLibrary = false }
        do {
            async let libTask = pairing.fetchLearningResources()
            async let todayTask = pairing.fetchPaperReadingToday()
            async let filesTask = pairing.fetchLearningFiles()
            let (lib, today, filesRes) = try await (libTask, todayTask, filesTask)
            resources = lib.books
            facets = lib.facets
            paperToday = today
            applyLearningFilesResponse(filesRes)
            if !hasAutoSelectedInitialTab && stage == nil && openedResource == nil {
                hasAutoSelectedInitialTab = true
                if todoBadgeCount > 0 {
                    sidebarDestination = .today
                    activeTab = .today
                } else if !learningFiles.isEmpty || bookResources.isEmpty {
                    sidebarDestination = .allFiles
                    activeTab = .library
                } else {
                    sidebarDestination = .books
                    activeTab = .library
                }
            }
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    private func applyLearningFilesResponse(_ res: PlatformLearningFilesResponse) {
        learningFolders = res.folders
        learningFiles = res.files
        totalLearningFiles = res.totalFiles
        uncategorizedFileCount = res.uncategorizedCount
        fileKindCounts = res.kindCounts
        if case .folder(let fid) = sidebarDestination,
           !res.folders.contains(where: { $0.id == fid }) {
            sidebarDestination = .allFiles
        }
    }

    func refreshLearningFilesOnly() async {
        do {
            let res = try await pairing.fetchLearningFiles()
            applyLearningFilesResponse(res)
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    // MARK: - Learning Files Thumbnail & Viewers (Memory + Persistent Disk Cache)

    private static func thumbnailCacheKey(for file: PlatformLearningFile) -> String {
        let safeId = file.id.unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }
        let cleanId = String(String.UnicodeScalarView(safeId).prefix(64))
        return "\(cleanId.isEmpty ? "file" : cleanId)_\(max(0, file.byteSize))"
    }

    private static var thumbnailDiskDirectory: URL {
        XiaoyaAppEnvironment.cachesDirectory.appendingPathComponent("LearningFileThumbs", isDirectory: true)
    }

    private static func thumbnailDiskURL(forKey key: String) -> URL {
        thumbnailDiskDirectory.appendingPathComponent("\(key).jpg")
    }

    private func storeThumbnailInMemory(_ image: NSImage, forKey key: String) {
        thumbnailCache[key] = image
        thumbnailCacheOrder.removeAll(where: { $0 == key })
        thumbnailCacheOrder.append(key)
        while thumbnailCacheOrder.count > Self.maxThumbnailCacheEntries {
            let oldest = thumbnailCacheOrder.removeFirst()
            thumbnailCache.removeValue(forKey: oldest)
        }
    }

    /// Synchronous memory -> disk lookup so cached covers render on the very first frame with zero flash.
    func cachedThumbnailIfAvailable(for file: PlatformLearningFile) -> NSImage? {
        guard file.isImage || file.isPDF else { return nil }
        let key = Self.thumbnailCacheKey(for: file)
        if let mem = thumbnailCache[key] {
            return mem
        }
        let diskURL = Self.thumbnailDiskURL(forKey: key)
        if FileManager.default.fileExists(atPath: diskURL.path),
           let data = try? Data(contentsOf: diskURL),
           let img = NSImage(data: data) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: diskURL.path)
            storeThumbnailInMemory(img, forKey: key)
            return img
        }
        return nil
    }

    func loadThumbnail(for file: PlatformLearningFile) async -> NSImage? {
        guard file.isImage || file.isPDF else { return nil }
        let key = Self.thumbnailCacheKey(for: file)
        if let cached = cachedThumbnailIfAvailable(for: file) {
            return cached
        }
        if let existing = inFlightThumbnails[key] {
            return await existing.value
        }

        let task = Task<NSImage?, Never> { [weak self] in
            guard let self else { return nil }
            let rendered: NSImage?
            if file.isImage {
                if let data = try? await self.pairing.fetchReadingMediaData(file.streamUrl),
                   let raw = NSImage(data: data) {
                    rendered = Self.downsampledThumbnail(from: raw, maxEdge: 560)
                } else {
                    rendered = nil
                }
            } else if file.isPDF, let coverPath = file.coverUrl {
                if let pdfData = try? await self.pairing.fetchReadingMediaData(coverPath),
                   let doc = PDFDocument(data: pdfData),
                   let page = doc.page(at: 0) {
                    rendered = page.thumbnail(of: NSSize(width: 480, height: 660), for: .mediaBox)
                } else {
                    rendered = nil
                }
            } else {
                rendered = nil
            }
            if let rendered {
                self.storeThumbnailInMemory(rendered, forKey: key)
                Self.writeThumbnailToDisk(rendered, key: key)
            }
            self.inFlightThumbnails.removeValue(forKey: key)
            return rendered
        }
        inFlightThumbnails[key] = task
        return await task.value
    }

    private static func writeThumbnailToDisk(_ image: NSImage, key: String) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
            return
        }
        let dir = thumbnailDiskDirectory
        let url = thumbnailDiskURL(forKey: key)
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? jpeg.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600, .modificationDate: Date()], ofItemAtPath: url.path)
            pruneDiskThumbnails(in: dir)
        }
    }

    nonisolated private static func pruneDiskThumbnails(in dir: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        struct Item { let url: URL; let modified: Date; let size: Int64 }
        var entries: [Item] = urls.compactMap { url in
            guard url.pathExtension.lowercased() == "jpg",
                  let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else {
                return nil
            }
            return Item(url: url, modified: vals.contentModificationDate ?? .distantPast, size: Int64(vals.fileSize ?? 0))
        }
        guard entries.count > maxDiskThumbnailFiles || entries.reduce(0, { $0 + $1.size }) > maxDiskThumbnailBytes else {
            return
        }
        entries.sort { $0.modified > $1.modified }
        var total: Int64 = 0
        for (idx, item) in entries.enumerated() {
            if idx < maxDiskThumbnailFiles && total + item.size <= maxDiskThumbnailBytes {
                total += item.size
            } else {
                try? fm.removeItem(at: item.url)
            }
        }
    }

    private func removeCachedThumbnails(forFileId fileId: String) {
        let safePrefix = String(fileId.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-" }.prefix(64)) + "_"
        let matchingKeys = thumbnailCache.keys.filter { $0.hasPrefix(safePrefix) }
        for key in matchingKeys {
            thumbnailCache.removeValue(forKey: key)
            thumbnailCacheOrder.removeAll(where: { $0 == key })
            inFlightThumbnails.removeValue(forKey: key)?.cancel()
        }
        let dir = Self.thumbnailDiskDirectory
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
            for url in items where url.lastPathComponent.hasPrefix(safePrefix) {
                try? fm.removeItem(at: url)
            }
        }
    }

    private static func downsampledThumbnail(from image: NSImage, maxEdge: CGFloat) -> NSImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let longest = max(size.width, size.height)
        guard longest > maxEdge else { return image }
        let scale = maxEdge / longest
        let target = NSSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let out = NSImage(size: target)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .copy, fraction: 1.0)
        out.unlockFocus()
        return out
    }

    func openLearningFile(_ file: PlatformLearningFile) {
        if file.isPDF {
            let pages = max(1, file.pageCount ?? 1)
            let saved = savedPDFPage(bookId: "lf_\(file.id)", revision: String(file.updatedAt), pageCount: pages)
            pdfReader = LearningPDFReaderContext(
                title: file.title,
                mode: .learningFile(file: file, initialPage: max(1, min(pages, saved)))
            )
        } else if file.isImage {
            let images = filteredLearningFiles.filter(\.isImage)
            let list = images.contains(where: { $0.id == file.id }) ? images : [file]
            let idx = list.firstIndex(where: { $0.id == file.id }) ?? 0
            imageGallery = LearningImageGalleryContext(files: list, currentIndex: idx)
        } else if file.isVideo {
            fullscreenVideo = LearningFullscreenVideoContext(
                title: file.title,
                subtitle: file.folderName.isEmpty ? "学习视频" : file.folderName,
                mediaPath: file.streamUrl,
                durationSeconds: 0,
                lessonParts: [],
                targetPartIds: [],
                mediaPlaylist: [],
                activeMediaItemId: nil
            )
            loadAndPlayMedia(path: file.streamUrl)
        } else if file.isAudio {
            openedAudioFile = file
            loadAndPlayMedia(path: file.streamUrl)
        }
    }

    func closeAudioFilePlayer() {
        stopAndReleaseMedia()
        openedAudioFile = nil
    }

    func loadLearningFilePDF(
        file: PlatformLearningFile,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> URL {
        try await pairing.fetchLearningFilePDFCached(file: file, onProgress: onProgress)
    }

    // MARK: - Parent-Unlocked Folder & File Management

    func createLearningFolder(name: String) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMessage = nil
        do {
            let created = try await pairing.createLearningFolder(name: trimmed)
            await refreshLearningFilesOnly()
            sidebarDestination = .folder(created.id)
            bannerNotice = "已新建文件夹「\(created.name)」。"
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func renameLearningFolder(folderId: String, name: String) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMessage = nil
        do {
            let updated = try await pairing.renameLearningFolder(folderId: folderId, name: trimmed)
            await refreshLearningFilesOnly()
            bannerNotice = "已将文件夹重命名为「\(updated.name)」。"
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func deleteLearningFolder(folderId: String) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        errorMessage = nil
        do {
            let res = try await pairing.deleteLearningFolder(folderId: folderId)
            await refreshLearningFilesOnly()
            if res.uncategorizedFiles > 0 {
                bannerNotice = "已删除文件夹，原文件夹内 \(res.uncategorizedFiles) 个文件已移至「未归类」。"
            } else {
                bannerNotice = "已删除文件夹。"
            }
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func renameOrMoveLearningFile(fileId: String, title: String? = nil, folderId: String? = nil, updateFolder: Bool = false) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        errorMessage = nil
        do {
            _ = try await pairing.updateLearningFile(fileId: fileId, title: title, folderId: folderId, updateFolder: updateFolder)
            await refreshLearningFilesOnly()
            bannerNotice = updateFolder && title == nil ? "已移动文件。" : "已更新文件信息。"
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func deleteLearningFile(fileId: String) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        errorMessage = nil
        do {
            _ = try await pairing.deleteLearningFile(fileId: fileId)
            removeCachedThumbnails(forFileId: fileId)
            await refreshLearningFilesOnly()
            bannerNotice = "已删除文件。"
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func uploadLocalFiles(_ urls: [URL], targetFolderId: String? = nil) async {
        guard isParentManageUnlocked else { return }
        bumpParentAutoLockTimer()
        let sorted = urls
            .filter { $0.isFileURL }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !sorted.isEmpty else { return }

        isUploadingFiles = true
        errorMessage = nil
        uploadProgressFraction = 0
        defer {
            isUploadingFiles = false
            uploadProgressText = nil
            uploadProgressFraction = 0
        }

        let resolvedFolder = targetFolderId ?? activeUploadFolderId
        var uploadedCount = 0
        var firstFailure: String?
        var failedCount = 0

        for (index, fileURL) in sorted.enumerated() {
            uploadProgressText = "正在上传（\(index + 1) / \(sorted.count)）：\(fileURL.lastPathComponent)"
            uploadProgressFraction = Double(index) / Double(sorted.count)
            let accessed = fileURL.startAccessingSecurityScopedResource()
            defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
            do {
                _ = try await pairing.uploadLearningFile(fileURL: fileURL, folderId: resolvedFolder)
                uploadedCount += 1
            } catch {
                failedCount += 1
                if firstFailure == nil {
                    firstFailure = "\(fileURL.lastPathComponent)：\(Self.describe(error))"
                }
            }
            uploadProgressFraction = Double(index + 1) / Double(sorted.count)
        }

        await refreshLearningFilesOnly()
        if failedCount > 0 {
            errorMessage = "成功上传 \(uploadedCount) 个，\(failedCount) 个失败（\(firstFailure ?? "请检查文件格式与大小")）。"
        } else if uploadedCount > 0 {
            bannerNotice = "已上传 \(uploadedCount) 个文件到「\(activeUploadFolderName)」。"
        }
    }

    func openResource(id: String) async {
        stopAndReleaseMedia()
        isLoadingDetail = true
        errorMessage = nil
        defer { isLoadingDetail = false }
        do {
            let detail = try await pairing.fetchLearningResourceDetail(bookId: id)
            openedResource = detail
            activeTab = .library
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func closeOpenedResource() {
        stopAndReleaseMedia()
        purgeMemoryCaches()
        openedResource = nil
    }

    func openQuickPaperReading(taskId: String) {
        activeTab = .today
        Task {
            isLoadingLibrary = true
            errorMessage = nil
            defer { isLoadingLibrary = false }
            do {
                let today = try await pairing.fetchPaperReadingToday(taskId: taskId)
                paperToday = today
                if let matched = today.schedules.first(where: { $0.taskId == taskId }) ?? today.schedules.first {
                    await startPaperReading(schedule: matched)
                }
                if resources.isEmpty {
                    let lib = try await pairing.fetchLearningResources()
                    resources = lib.books
                    facets = lib.facets
                }
            } catch {
                errorMessage = Self.describe(error)
            }
        }
    }

    func startPaperReading(schedule: PlatformPaperScheduleItem) async {
        stopAndReleaseMedia()
        errorMessage = nil
        var bookHeader = schedule.book
        var lessonUnit = schedule.lesson
        var activeBookmark = schedule.activeBookmark
        var covered = Set(schedule.coveredPages ?? [])

        if bookHeader == nil {
            if let detail = try? await pairing.fetchLearningResourceDetail(bookId: schedule.bookId) {
                bookHeader = detail.resource
                if lessonUnit == nil, let lid = schedule.lessonItemId {
                    lessonUnit = detail.lessons?.first(where: { $0.id == lid })
                }
                if activeBookmark == nil { activeBookmark = detail.progress?.activeBookmark }
                if covered.isEmpty { covered = Set(detail.progress?.coveredPages ?? []) }
            }
        }

        guard let header = bookHeader else {
            errorMessage = "暂时无法加载书本信息，请刷新后重试。"
            return
        }

        var suggestedPages = Set<Int>()
        if let lesson = lessonUnit {
            let targetIds = Set(schedule.targetPartIds)
            let parts = targetIds.isEmpty ? lesson.parts : lesson.parts.filter { targetIds.contains($0.id) }
            for p in parts where p.type != "intro" && p.pageStart > 0 && p.pageEnd >= p.pageStart {
                for n in p.pageStart...min(p.pageEnd, p.pageStart + 500) { suggestedPages.insert(n) }
            }
        }
        if suggestedPages.isEmpty, let start = header.bodyPageStart {
            suggestedPages.insert(start)
        }

        stage = PaperReadingStageContext(
            book: header,
            lesson: lessonUnit,
            schedule: schedule,
            activeBookmark: activeBookmark,
            coveredPages: covered,
            mode: "guided",
            startedAt: Date(),
            suggestedPages: suggestedPages,
            selectedPages: suggestedPages,
            completeScheduleChecked: !schedule.isCompleted
        )
    }

    func startFreeReading(detail: PlatformLearningResourceDetailResponse, lesson: PlatformResourceUnit? = nil) {
        stopAndReleaseMedia()
        errorMessage = nil
        var suggestedPages = Set<Int>()
        if let lesson {
            for p in lesson.parts where p.type != "intro" && p.pageStart > 0 && p.pageEnd >= p.pageStart {
                for n in p.pageStart...min(p.pageEnd, p.pageStart + 500) { suggestedPages.insert(n) }
            }
        }
        if suggestedPages.isEmpty, let start = detail.resource.bodyPageStart {
            suggestedPages.insert(start)
        }
        stage = PaperReadingStageContext(
            book: detail.resource,
            lesson: lesson,
            schedule: nil,
            activeBookmark: detail.progress?.activeBookmark,
            coveredPages: Set(detail.progress?.coveredPages ?? []),
            mode: "free",
            startedAt: Date(),
            suggestedPages: suggestedPages,
            selectedPages: suggestedPages,
            completeScheduleChecked: false
        )
    }

    func resumePendingReview(log: PlatformPaperLog) async {
        stopAndReleaseMedia()
        errorMessage = nil
        do {
            let detail = try await pairing.fetchLearningResourceDetail(bookId: log.bookId)
            let matchedSchedule = log.scheduleId.flatMap { sid in
                detail.schedules?.first(where: { $0.id == sid })
                    ?? paperToday?.schedules.first(where: { $0.id == sid })
            }
            var ctx = PaperReadingStageContext(
                book: detail.resource,
                lesson: log.lessonItemId.flatMap { lid in detail.lessons?.first(where: { $0.id == lid }) },
                schedule: matchedSchedule,
                activeBookmark: detail.progress?.activeBookmark,
                coveredPages: Set(detail.progress?.coveredPages ?? []),
                mode: log.mode,
                startedAt: Date(),
                suggestedPages: Set(log.pages),
                selectedPages: Set(log.pages),
                completeScheduleChecked: matchedSchedule != nil && !(matchedSchedule?.isCompleted ?? true)
            )
            ctx.activeLog = log
            ctx.phase = .review
            stage = ctx
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func exitStage() {
        stopAndReleaseMedia()
        stage = nil
    }

    func proceedToConfirmPages() {
        stopAndReleaseMedia()
        stage?.phase = .confirmPages
    }

    func backToReadingStage() {
        stage?.phase = .reading
    }

    func confirmActualPagesAndEnterReview() async {
        guard var current = stage else { return }
        let pages = current.sortedSelectedPages
        guard !pages.isEmpty else {
            errorMessage = "请至少勾选 1 个今天实际读完的整页。"
            return
        }

        let trimmedBm = current.bookmarkPageText.trimmingCharacters(in: .whitespacesAndNewlines)
        var bmPage: Int? = nil
        if !trimmedBm.isEmpty {
            guard let parsed = Int(trimmedBm), parsed > 0 else {
                errorMessage = "半页停读书签页码须为正整数。"
                return
            }
            if current.selectedPages.contains(parsed) {
                errorMessage = "第 \(parsed) 页已勾选为整页读完，无需再记为半页书签。"
                return
            }
            bmPage = parsed
        }

        isSubmittingStage = true
        errorMessage = nil
        defer { isSubmittingStage = false }

        let elapsed = max(1, Int(Date().timeIntervalSince(current.startedAt)))
        let req = PlatformPaperLogCreateRequest(
            logId: current.pendingLogId,
            day: Self.todayDayString(),
            bookId: current.book.id,
            lessonItemId: current.lesson?.id,
            scheduleId: current.schedule?.id,
            pages: pages,
            mode: current.mode,
            usedAudio: current.usedAudio,
            usedVideo: current.usedVideo,
            durationSeconds: elapsed,
            bookmarkPage: bmPage,
            bookmarkNote: bmPage == nil ? nil : current.bookmarkNote.trimmingCharacters(in: .whitespacesAndNewlines),
            clearBookmark: false
        )

        do {
            let res = try await pairing.createPaperReadingLog(req)
            current.activeLog = res.log
            current.phase = .review
            current.selectedAnswers = [:]
            current.lastReviewResult = nil
            stage = current
            if let today = try? await pairing.fetchPaperReadingToday() {
                paperToday = today
            }
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func submitCurrentReview() async {
        guard var current = stage, let log = current.activeLog else { return }
        let questions = log.snapshot.questions
        var answers: [PlatformPaperAnswerInput] = []
        for q in questions {
            guard let chosen = current.selectedAnswers[q.id] else {
                errorMessage = "请先完成全部巩固题，再点确认交卷。"
                return
            }
            answers.append(.init(questionId: q.id, selectedIndex: chosen))
        }

        isSubmittingStage = true
        errorMessage = nil
        defer { isSubmittingStage = false }

        let wordsAdded = log.snapshot.words.filter { addedWordTexts.contains($0.text) || $0.inWordBank }.map(\.text)
        let req = PlatformPaperReviewSubmitRequest(
            submitId: current.pendingSubmitId,
            answers: answers,
            addedWords: wordsAdded,
            completeSchedule: current.schedule != nil && current.completeScheduleChecked
        )
        do {
            let res = try await pairing.submitPaperReadingReview(logId: log.id, request: req)
            current.activeLog = res.log
            current.lastReviewResult = res
            stage = current
            await XiaoyaOSKernel.shared.hydrateGrowthFromPlatform()
            if res.homeworkCompleted {
                await homework?.refresh()
            }
            if let today = try? await pairing.fetchPaperReadingToday() {
                paperToday = today
            }
            if openedResource?.resource.id == current.book.id,
               let refreshed = try? await pairing.fetchLearningResourceDetail(bookId: current.book.id) {
                openedResource = refreshed
            }
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func addWordToDictation(_ word: PlatformPaperWord, bookTitle: String, lessonTitle: String) async {
        guard !addedWordTexts.contains(word.text) && !word.inWordBank else { return }
        do {
            _ = try await pairing.addReadingWord(
                PlatformReadingAddWordRequest(
                    text: word.text,
                    pinyin: word.pinyin,
                    meaning: word.meaning,
                    bookTitle: bookTitle,
                    chapterTitle: lessonTitle,
                    day: Self.todayDayString()
                )
            )
            addedWordTexts.insert(word.text)
            bannerNotice = "已将「\(word.text)」加入默写词本"
        } catch {
            errorMessage = Self.describe(error)
        }
    }

    func loadBookPDFFile(
        bookId: String,
        revision: String?,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> URL {
        try await pairing.fetchBookPDFFile(bookId: bookId, revision: revision, onProgress: onProgress)
    }

    func savedPDFDisplaysAsBook(bookId: String) -> Bool {
        let key = "xiaoya.learning.pdf.displaysAsBook.\(bookId)"
        if UserDefaults.standard.object(forKey: key) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: key)
    }

    func savePDFDisplaysAsBook(_ value: Bool, bookId: String) {
        let key = "xiaoya.learning.pdf.displaysAsBook.\(bookId)"
        UserDefaults.standard.set(value, forKey: key)
    }

    func savedPDFPage(bookId: String, revision: String, pageCount: Int) -> Int {
        let key = "xiaoya.learning.pdf.lastPage.\(bookId).\(revision)"
        let stored = UserDefaults.standard.integer(forKey: key)
        guard stored >= 1, stored <= max(1, pageCount) else { return 1 }
        return stored
    }

    func savePDFPage(_ page: Int, bookId: String, revision: String) {
        guard page >= 1 else { return }
        let key = "xiaoya.learning.pdf.lastPage.\(bookId).\(revision)"
        UserDefaults.standard.set(page, forKey: key)
    }

    private func storePDFPageInCache(_ data: Data, forKey key: String) {
        if let existing = pdfPageCache.removeValue(forKey: key) {
            pdfPageCacheBytes = max(0, pdfPageCacheBytes - existing.count)
            pdfPageCacheOrder.removeAll { $0 == key }
        }
        pdfPageCache[key] = data
        pdfPageCacheOrder.append(key)
        pdfPageCacheBytes += data.count
        while pdfPageCacheOrder.count > Self.maxPDFPageCacheEntries || pdfPageCacheBytes > Self.maxPDFPageCacheBytes {
            guard pdfPageCacheOrder.count > 1 else { break }
            let oldest = pdfPageCacheOrder.removeFirst()
            if let removed = pdfPageCache.removeValue(forKey: oldest) {
                pdfPageCacheBytes = max(0, pdfPageCacheBytes - removed.count)
            }
        }
    }

    private static func estimatedImageBytes(_ image: NSImage, rawByteCount: Int) -> Int {
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return max(rawByteCount, rep.pixelsWide * rep.pixelsHigh * 4)
        }
        return max(rawByteCount, Int(image.size.width * image.size.height * 4))
    }

    private func storeImageInCache(_ image: NSImage, estimatedBytes: Int, forKey key: String) {
        let clampedBytes = max(0, estimatedBytes)
        if let existing = imageDataCache.removeValue(forKey: key) {
            imageCacheEstimatedBytes = max(0, imageCacheEstimatedBytes - existing.estimatedBytes)
            imageCacheOrder.removeAll { $0 == key }
        }
        imageDataCache[key] = CachedImageEntry(image: image, estimatedBytes: clampedBytes)
        imageCacheOrder.append(key)
        imageCacheEstimatedBytes += clampedBytes
        while imageCacheOrder.count > Self.maxImageCacheEntries || imageCacheEstimatedBytes > Self.maxImageCacheBytes {
            guard imageCacheOrder.count > 1 else { break }
            let oldest = imageCacheOrder.removeFirst()
            if let removed = imageDataCache.removeValue(forKey: oldest) {
                imageCacheEstimatedBytes = max(0, imageCacheEstimatedBytes - removed.estimatedBytes)
            }
        }
    }

    func loadBookPreviewPDFPage(bookId: String, pdfPage: Int, revision: String?) async throws -> Data {
        let key = "book:\(bookId):\(revision ?? ""):\(pdfPage)"
        if let cached = pdfPageCache[key] { return cached }
        let data = try await pairing.fetchBookPreviewPDFPage(bookId: bookId, pdfPage: pdfPage, revision: revision)
        storePDFPageInCache(data, forKey: key)
        return data
    }

    func loadQuestionPDFPage(logId: String, questionId: String, revision: String, pdfPage: Int) async throws -> Data {
        let key = "log:\(logId):\(questionId):\(revision):\(pdfPage)"
        if let cached = pdfPageCache[key] { return cached }
        let data = try await pairing.fetchPaperLogQuestionPDFPage(
            logId: logId, questionId: questionId, revision: revision, pdfPage: pdfPage
        )
        storePDFPageInCache(data, forKey: key)
        return data
    }

    func loadImage(path: String) async throws -> NSImage {
        if let cached = imageDataCache[path] { return cached.image }
        let data = try await pairing.fetchReadingMediaData(path)
        guard let image = NSImage(data: data) else {
            throw PlatformPairingError.invalidResponse
        }
        storeImageInCache(image, estimatedBytes: Self.estimatedImageBytes(image, rawByteCount: data.count), forKey: path)
        return image
    }

    func loadAndToggleMedia(path: String, isVideo: Bool? = nil) {
        startMediaLoad(path: path, startsPlayback: true) { controller, url in
            controller.mediaPlayer.loadIfNeeded(url: url)
            controller.mediaPlayer.togglePlayPause()
            if let isVideo {
                if isVideo { controller.stage?.usedVideo = true }
                else { controller.stage?.usedAudio = true }
            }
        }
    }

    func loadAndPlayMedia(path: String, isVideo: Bool? = nil) {
        startMediaLoad(path: path, startsPlayback: true) { controller, url in
            controller.mediaPlayer.loadIfNeeded(url: url)
            if !controller.mediaPlayer.isPlaying {
                controller.mediaPlayer.togglePlayPause()
            }
            if let isVideo {
                if isVideo { controller.stage?.usedVideo = true }
                else { controller.stage?.usedAudio = true }
            }
        }
    }

    func seekAndPlayMedia(path: String, to seconds: Double, isVideo: Bool? = nil) {
        startMediaLoad(path: path, startsPlayback: true) { controller, url in
            controller.mediaPlayer.loadIfNeeded(url: url)
            controller.mediaPlayer.seek(to: max(0, seconds))
            if !controller.mediaPlayer.isPlaying {
                controller.mediaPlayer.togglePlayPause()
            }
            if let isVideo {
                if isVideo { controller.stage?.usedVideo = true }
                else { controller.stage?.usedAudio = true }
            }
        }
    }

    func openBookPDFReader(
        bookId: String,
        title: String,
        pdfSummary: PlatformResourcePDFSummary,
        allowFullPreview: Bool,
        initialPage: Int? = nil
    ) {
        let resolvedPage = initialPage ?? savedPDFPage(
            bookId: bookId,
            revision: pdfSummary.revision,
            pageCount: pdfSummary.pageCount
        )
        pdfReader = LearningPDFReaderContext(
            title: title,
            mode: .bookPreview(
                bookId: bookId,
                pdfSummary: pdfSummary,
                allowFullPreview: allowFullPreview,
                initialPage: max(1, min(pdfSummary.pageCount, resolvedPage))
            )
        )
    }

    func openQuestionPDFReader(
        logId: String,
        question: PlatformPaperQuestion,
        pdfRevision: String?
    ) {
        pdfReader = LearningPDFReaderContext(
            title: "原页回看 · 纸书第 \(question.pageStart) 页",
            mode: .questionReference(logId: logId, question: question, pdfRevision: pdfRevision)
        )
    }

    func preloadMedia(path: String) {
        if mediaLoadTask != nil, activeMediaLoadStartsPlayback, activeMediaLoadPath == path {
            return
        }
        startMediaLoad(path: path, startsPlayback: false) { controller, url in
            controller.mediaPlayer.loadIfNeeded(url: url)
        }
    }

    static func todayDayString() -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }

    static func describe(_ error: Error) -> String {
        if let pairErr = error as? PlatformPairingError {
            return pairErr.localizedDescription
        }
        return error.localizedDescription
    }
}
