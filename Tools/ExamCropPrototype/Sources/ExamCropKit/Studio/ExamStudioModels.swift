import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import XiaoyaAI

// MARK: - Studio Navigation & Mode Types

public enum ExamStudioTab: String, CaseIterable, Identifiable, Sendable {
    case workbench = "拍切工作台"
    case bank = "我的题库"

    public var id: String { rawValue }
}

public enum ExamStudioStageMode: Equatable, Sendable {
    case liveCamera
    case phoneCast
    case inspectSheet(UUID)
}

public enum ExamStudioQuestionFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case wrongOnly = "错题"
    case correctOnly = "正确"

    public var id: String { rawValue }
}

public enum ExamStudioSheetStatus: Equatable, Sendable {
    case idle
    case queued
    case cutting
    case grading
    case ready(questionCount: Int, savedToBank: Int)
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .queued, .cutting, .grading: return true
        default: return false
        }
    }

    public var shortLabel: String {
        switch self {
        case .idle: return "待切题"
        case .queued: return "排队中"
        case .cutting: return "切题中…"
        case .grading: return "批改中…"
        case .ready(let qCount, let saved):
            return saved > 0 ? "\(qCount)题 · 已入库" : "\(qCount)题"
        case .failed: return "识别失败"
        }
    }
}

public struct ExamStudioSheet: Identifiable {
    public let id: UUID
    public var title: String
    public var sourceLabel: String
    public let capturedAt: Date
    public var page: ExamCropPage
    public var regions: [ExamRegion]
    public var extractedDoc: ExamExtractedDocument?
    public var status: ExamStudioSheetStatus
    public var bankSheetId: String?
    public var bankQuestionIdBySourceId: [String: String]
    public var gradingQuestionIds: Set<String>

    public init(
        id: UUID = UUID(),
        title: String,
        sourceLabel: String,
        capturedAt: Date = Date(),
        page: ExamCropPage,
        regions: [ExamRegion] = [],
        extractedDoc: ExamExtractedDocument? = nil,
        status: ExamStudioSheetStatus = .queued,
        bankSheetId: String? = nil,
        bankQuestionIdBySourceId: [String: String] = [:],
        gradingQuestionIds: Set<String> = []
    ) {
        self.id = id
        self.title = title
        self.sourceLabel = sourceLabel
        self.capturedAt = capturedAt
        self.page = page
        self.regions = regions
        self.extractedDoc = extractedDoc
        self.status = status
        self.bankSheetId = bankSheetId
        self.bankQuestionIdBySourceId = bankQuestionIdBySourceId
        self.gradingQuestionIds = gradingQuestionIds
    }
}

// MARK: - Bounded-Concurrency Background Recognition Coordinator

/// Pure concurrency scheduler (unit-testable) guaranteeing at most `maxConcurrent` background sheet jobs run simultaneously.
public struct ExamStudioBoundedScheduler: Sendable {
    public let maxConcurrent: Int
    public private(set) var pendingIds: [UUID] = []
    public private(set) var runningIds: Set<UUID> = []

    public init(maxConcurrent: Int = 2) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    public mutating func enqueue(_ id: UUID) {
        guard !runningIds.contains(id), !pendingIds.contains(id) else { return }
        pendingIds.append(id)
    }

    public mutating func dequeueNextRunnable() -> [UUID] {
        var launched: [UUID] = []
        while runningIds.count < maxConcurrent, !pendingIds.isEmpty {
            let next = pendingIds.removeFirst()
            runningIds.insert(next)
            launched.append(next)
        }
        return launched
    }

    public mutating func markFinished(_ id: UUID) {
        runningIds.remove(id)
    }

    public mutating func cancel(_ id: UUID) {
        runningIds.remove(id)
        pendingIds.removeAll { $0 == id }
    }

    public mutating func clear() {
        pendingIds.removeAll()
        runningIds.removeAll()
    }
}

/// Central view-model for `ExamStudioView`, decoupled from the UI so the Left Desk Stage can be reused
/// by both the v1 Exam Cutting/Grading workspace and future AI companion / finger-reading modules.
@MainActor
public final class ExamStudioCoordinator: ObservableObject {
    @Published public var sheets: [ExamStudioSheet] = []
    @Published public var activeSheetId: UUID?
    @Published public var stageMode: ExamStudioStageMode = .liveCamera
    @Published public var selectedQuestionId: String?
    @Published public var editingQuestionId: String?
    @Published public var questionFilter: ExamStudioQuestionFilter = .all
    @Published public var expandedSolutionIds: Set<String> = []

    @Published public var volcConfig: ExamVolcMarkConfig = ExamVolcMarkClient.loadSavedConfig()
    @Published public var preferPlatformManaged: Bool
    @Published public var gradingVisionProfileId: String
    @Published public var gradingOCRProfileId: String
    @Published public var autoProcessOnCapture: Bool
    @Published public var platformModels: [XiaoyaPlatformModelProfile] = []
    @Published public var isLoadingPlatformModels: Bool = false
    @Published public var platformModelsError: String? = nil
    @Published public var bankStats: ExamBankStats = .empty
    @Published public var bankRefreshToken: Int = 0
    @Published public var statusMessage: String = "就绪 · 放入试卷后按空格键拍照"
    /// When `true` (inside「伴读答疑」), imported/cast/captured images are displayed on stage without
    /// firing cloud cut/grade API calls until the user switches to「作业批改」.
    public var deferAutoProcessing: Bool = true

    // Token & estimated cost telemetry (displayed exclusively in the understated bottom status strip)
    @Published public var sessionPromptTokens: Int = 0
    @Published public var sessionCompletionTokens: Int = 0
    @Published public var sessionTotalTokens: Int = 0
    @Published public var sessionEstimatedCostYuan: Double = 0

    public static let preferPlatformKey = "xiaoya.examStudio.grading.preferPlatformManaged.v1"
    public static let gradingVisionProfileKey = "xiaoya.examStudio.grading.visionProfileId.v1"
    public static let gradingOCRProfileKey = "xiaoya.examStudio.grading.ocrProfileId.v1"
    public static let autoProcessKey = "xiaoya.examStudio.grading.autoProcessOnCapture.v1"

    private let bankStore: ExamQuestionBankStore
    private let defaults: UserDefaults
    private var scheduler = ExamStudioBoundedScheduler(maxConcurrent: 2)
    private var runningTasks: [UUID: Task<Void, Never>] = [:]
    private var captureCounter: Int = 0

    public init(bankStore: ExamQuestionBankStore = .shared, defaults: UserDefaults = .standard) {
        self.bankStore = bankStore
        self.defaults = defaults
        self.preferPlatformManaged = defaults.object(forKey: Self.preferPlatformKey) == nil
            ? true
            : defaults.bool(forKey: Self.preferPlatformKey)
        self.gradingVisionProfileId = defaults.string(forKey: Self.gradingVisionProfileKey) ?? ""
        self.gradingOCRProfileId = defaults.string(forKey: Self.gradingOCRProfileKey) ?? ""
        self.autoProcessOnCapture = defaults.object(forKey: Self.autoProcessKey) == nil
            ? true
            : defaults.bool(forKey: Self.autoProcessKey)
    }

    public enum PlatformGradingTarget: Equatable, Sendable {
        case examMark(profileId: String?)
        case vision(profileId: String?)
    }

    nonisolated public static func resolvePlatformGradingTarget(
        selectedProfileId: String,
        profiles: [XiaoyaPlatformModelProfile]
    ) -> PlatformGradingTarget {
        let trimmed = selectedProfileId.trimmingCharacters(in: .whitespacesAndNewlines)
        let enabledMarks = profiles.filter { $0.capability == "examMark" && $0.isEnabled }
        let enabledVisions = profiles.filter { $0.capability == "vision" && $0.isEnabled }
        if !trimmed.isEmpty {
            if enabledMarks.contains(where: { $0.id == trimmed }) {
                return .examMark(profileId: trimmed)
            }
            if enabledVisions.contains(where: { $0.id == trimmed }) {
                return .vision(profileId: trimmed)
            }
        }
        if !enabledMarks.isEmpty {
            return .examMark(profileId: nil)
        }
        return .vision(profileId: nil)
    }

    public var isPlatformAvailable: Bool {
        XiaoyaAIHelperEnvironment.loadPlatformConfig() != nil || ExamVLMExtractor.cutEndpointCredentials() != nil
    }

    public var isPlatformVisionAvailable: Bool {
        XiaoyaAIHelperEnvironment.loadPlatformConfig() != nil
    }

    public var isLegacyVolcCutReady: Bool {
        volcConfig.isCutReady || ExamVolcMarkClient.isCutConfigured
    }

    public var isLegacyVolcMarkReady: Bool {
        volcConfig.isMarkReady || ExamVolcMarkClient.isMarkConfigured
    }

    public var isCutReady: Bool {
        (preferPlatformManaged && isPlatformAvailable) || isLegacyVolcCutReady || isPlatformAvailable
    }

    public var isMarkReady: Bool {
        (preferPlatformManaged && isPlatformVisionAvailable) || isLegacyVolcMarkReady || isPlatformVisionAvailable
    }

    public func saveRoutingConfig() {
        defaults.set(preferPlatformManaged, forKey: Self.preferPlatformKey)
        defaults.set(gradingVisionProfileId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.gradingVisionProfileKey)
        defaults.set(gradingOCRProfileId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.gradingOCRProfileKey)
        defaults.set(autoProcessOnCapture, forKey: Self.autoProcessKey)
    }

    public func refreshPlatformModels() async {
        guard isPlatformVisionAvailable else {
            platformModels = []
            platformModelsError = "尚未连接家庭后台，请先登录小芽家庭账号。"
            return
        }
        isLoadingPlatformModels = true
        platformModelsError = nil
        defer { isLoadingPlatformModels = false }
        do {
            let snapshot = try await XiaoyaPlatformModelRegistryClient.fetchSnapshot()
            platformModels = snapshot.profiles.filter(\.isEnabled)
            platformModelsError = nil
        } catch {
            platformModelsError = error.localizedDescription
        }
    }

    public var activeSheetIndex: Int? {
        guard let activeSheetId else { return sheets.indices.first }
        return sheets.firstIndex(where: { $0.id == activeSheetId })
    }

    public var activeSheet: ExamStudioSheet? {
        guard let idx = activeSheetIndex else { return nil }
        return sheets[idx]
    }

    public var pendingOrRunningCount: Int {
        sheets.filter { $0.status.isBusy }.count
    }

    public var totalIncludedQuestionsCount: Int {
        sheets.reduce(0) { acc, s in
            acc + (s.extractedDoc?.questions.filter(\.isIncluded).count ?? 0)
        }
    }

    public var canExportA4: Bool {
        totalIncludedQuestionsCount > 0
    }

    public func refreshBankStats() {
        let store = bankStore
        Task {
            let localQuestions = (try? await store.queryQuestions(filter: ExamBankFilter(includeUnpracticedWorkbook: true))) ?? []
            var remoteQuestions: [ExamBankQuestion] = []
            if let client = ExamPlatformQuestionBankClient.fromEnvironment() {
                remoteQuestions = (try? await client.fetchAllQuestions(includeUnpracticedWorkbook: true)) ?? []
            }
            let stats: ExamBankStats
            if !remoteQuestions.isEmpty {
                let merged = ExamUnifiedQuestionBankMerger.merge(local: localQuestions, remote: remoteQuestions)
                stats = ExamUnifiedQuestionBankMerger.computeStats(for: merged)
            } else if let localStats = try? await store.loadStats() {
                stats = localStats
            } else {
                stats = .empty
            }
            await MainActor.run {
                self.bankStats = stats
            }
        }
    }

    public func saveVolcConfig() {
        ExamVolcMarkClient.saveConfig(volcConfig)
    }

    // MARK: - Enqueue Captured / Imported Sheets

    public func enqueueCapturedSnapshot(_ snapshot: ExamDeskCapturedSnapshot) {
        captureCounter += 1
        let timeStr = Self.shortTimeFormatter.string(from: snapshot.capturedAt)
        let title = "高拍第 \(captureCounter) 页 (\(timeStr))"
        enqueueImageData(
            snapshot.jpegData,
            title: title,
            sourceLabel: "高拍机位",
            keepLiveCameraStage: true
        )
    }

    public func enqueueImageData(
        _ data: Data,
        title: String,
        sourceLabel: String,
        keepLiveCameraStage: Bool
    ) {
        Task {
            do {
                let page = try await Task.detached(priority: .userInitiated) {
                    try ExamCropDetector.loadFast(data: data)
                }.value
                await MainActor.run {
                    self.appendLoadedPage(
                        page,
                        title: title,
                        sourceLabel: sourceLabel,
                        keepLiveCameraStage: keepLiveCameraStage
                    )
                }
            } catch {
                await MainActor.run {
                    self.statusMessage = "载入图片失败：\(error.localizedDescription)"
                }
            }
        }
    }

    public func enqueueFileURLs(_ urls: [URL]) {
        for url in urls {
            Task {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    let page = try await Task.detached(priority: .userInitiated) {
                        try ExamCropDetector.loadFast(url)
                    }.value
                    let title = url.deletingPathExtension().lastPathComponent
                    await MainActor.run {
                        self.appendLoadedPage(
                            page,
                            title: title.isEmpty ? "导入试卷" : title,
                            sourceLabel: "导入照片",
                            keepLiveCameraStage: false
                        )
                    }
                } catch {
                    await MainActor.run {
                        self.statusMessage = "无法打开 \(url.lastPathComponent)：\(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func appendLoadedPage(
        _ page: ExamCropPage,
        title: String,
        sourceLabel: String,
        keepLiveCameraStage: Bool
    ) {
        if deferAutoProcessing {
            let sheet = ExamStudioSheet(
                title: title,
                sourceLabel: sourceLabel,
                page: page,
                status: .idle
            )
            sheets.append(sheet)
            if editingQuestionId == nil {
                activeSheetId = sheet.id
                selectedQuestionId = nil
            }
            if !keepLiveCameraStage {
                stageMode = .inspectSheet(sheet.id)
            }
            statusMessage = "已载入画面：\(title)（伴读模式下不自动切题批改，切到「作业批改」后再开始）"
            return
        }

        let shouldAutoProcess = autoProcessOnCapture && isCutReady
        let sheet = ExamStudioSheet(
            title: title,
            sourceLabel: sourceLabel,
            page: page,
            status: shouldAutoProcess ? .queued : .ready(questionCount: 0, savedToBank: 0)
        )
        sheets.append(sheet)
        // Always focus the latest sheet in the right inspector unless the user is explicitly editing another question
        if editingQuestionId == nil {
            activeSheetId = sheet.id
            selectedQuestionId = nil
        }
        if !keepLiveCameraStage {
            stageMode = .inspectSheet(sheet.id)
        }

        if shouldAutoProcess {
            scheduler.enqueue(sheet.id)
            pumpQueue()
            statusMessage = "已加入队列：\(title)（后台自动切题入库，可继续翻页拍摄）"
        } else {
            // Local offline fast region fallback if no cloud key configured yet
            runOfflineLocalCut(for: sheet.id)
        }
    }

    /// Starts cutting/grading for any sheets that were loaded while in「伴读答疑」mode (`status == .idle`).
    public func processDeferredSheetsIfNeeded() {
        let deferredIds = sheets.filter { $0.status == .idle }.map(\.id)
        guard !deferredIds.isEmpty else { return }

        let shouldAutoProcess = autoProcessOnCapture && isCutReady
        if shouldAutoProcess {
            for id in deferredIds {
                guard let idx = sheets.firstIndex(where: { $0.id == id }) else { continue }
                sheets[idx].status = .queued
                scheduler.enqueue(id)
            }
            pumpQueue()
            statusMessage = "已开始处理 \(deferredIds.count) 页待批改试卷…"
        } else {
            for id in deferredIds {
                runOfflineLocalCut(for: id)
            }
        }
    }

    public func selectSheet(_ id: UUID, inspectOnStage: Bool = true) {
        guard sheets.contains(where: { $0.id == id }) else { return }
        activeSheetId = id
        selectedQuestionId = nil
        editingQuestionId = nil
        if inspectOnStage {
            stageMode = .inspectSheet(id)
        }
    }

    public func removeSheet(_ id: UUID) {
        runningTasks[id]?.cancel()
        runningTasks.removeValue(forKey: id)
        scheduler.cancel(id)
        sheets.removeAll { $0.id == id }
        if activeSheetId == id {
            activeSheetId = sheets.last?.id
        }
        if case .inspectSheet(let inspected) = stageMode, inspected == id {
            stageMode = .liveCamera
        }
        pumpQueue()
    }

    public func clearAllSheets() {
        for task in runningTasks.values { task.cancel() }
        runningTasks.removeAll()
        scheduler.clear()
        sheets.removeAll()
        activeSheetId = nil
        selectedQuestionId = nil
        editingQuestionId = nil
        if case .inspectSheet = stageMode {
            stageMode = .liveCamera
        }
        statusMessage = "已清空本轮队列"
    }

    // MARK: - Bounded-Concurrency Recognition Pipeline

    public func retryRecognition(for sheetId: UUID, fullPageGrade: Bool = false) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        runningTasks[sheetId]?.cancel()
        runningTasks.removeValue(forKey: sheetId)
        scheduler.cancel(sheetId)

        if fullPageGrade && isMarkReady {
            sheets[idx].status = .grading
            launchSheetJob(sheetId: sheetId, mode: .fullMark)
        } else if isCutReady {
            sheets[idx].status = .queued
            scheduler.enqueue(sheetId)
            pumpQueue()
        } else {
            runOfflineLocalCut(for: sheetId)
        }
    }

    private func pumpQueue() {
        let toLaunch = scheduler.dequeueNextRunnable()
        for id in toLaunch {
            let mode: ExamVolcDefaultMode = (volcConfig.defaultMode == .fullMark && isMarkReady) ? .fullMark : .cutFirst
            launchSheetJob(sheetId: id, mode: mode)
        }
    }

    private func launchSheetJob(sheetId: UUID, mode: ExamVolcDefaultMode) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else {
            scheduler.markFinished(sheetId)
            return
        }
        let sourcePage = sheets[idx].page
        let title = sheets[idx].title
        let enableCrossJudge = volcConfig.enableCrossJudge
        let preferPlatform = preferPlatformManaged
        let platformAvailable = isPlatformAvailable
        let platformVisionAvailable = isPlatformVisionAvailable
        let legacyCutReady = isLegacyVolcCutReady
        let legacyMarkReady = isLegacyVolcMarkReady
        let ocrProfileId = gradingOCRProfileId
        let visionProfileId = gradingVisionProfileId
        let cachedPlatformModels = platformModels
        sheets[idx].status = (mode == .fullMark) ? .grading : .cutting

        let task = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.runningTasks.removeValue(forKey: sheetId)
                    self?.scheduler.markFinished(sheetId)
                    self?.pumpQueue()
                }
            }
            do {
                let resPage: ExamCropPage
                let resRegions: [ExamRegion]
                let resDocument: ExamExtractedDocument
                let resCost: Double
                var usedGradedBy = "platform_full_mark"

                func runPlatformFullMark() async throws -> (ExamVolcMarkProgress, [XiaoyaPlatformModelProfile]?, String) {
                    var profiles = cachedPlatformModels
                    var fetchedEnabled: [XiaoyaPlatformModelProfile]?
                    if profiles.isEmpty,
                       let fetched = try? await XiaoyaPlatformModelRegistryClient.fetchSnapshot().profiles,
                       !fetched.isEmpty {
                        profiles = fetched
                        fetchedEnabled = fetched.filter(\.isEnabled)
                    }
                    switch ExamStudioCoordinator.resolvePlatformGradingTarget(
                        selectedProfileId: visionProfileId,
                        profiles: profiles
                    ) {
                    case .examMark(let markProfileId):
                        let progress = try await ExamVolcMarkClient.markExamViaPlatform(
                            from: sourcePage,
                            profileId: markProfileId,
                            enableCrossJudge: enableCrossJudge
                        )
                        return (progress, fetchedEnabled, "platform_volc_mark")
                    case .vision(let vlmProfileId):
                        let progress = try await ExamPlatformGrader.gradeExamPage(
                            from: sourcePage,
                            ocrProfileId: ocrProfileId,
                            visionProfileId: vlmProfileId
                        )
                        return (progress, fetchedEnabled, "platform_full_mark")
                    }
                }

                if mode == .fullMark {
                    if preferPlatform && platformVisionAvailable {
                        do {
                            let (progress, fetchedEnabled, gradedBy) = try await runPlatformFullMark()
                            if let fetchedEnabled {
                                await MainActor.run { [weak self] in
                                    self?.platformModels = fetchedEnabled
                                }
                            }
                            usedGradedBy = gradedBy
                            resPage = progress.page
                            resRegions = progress.regions
                            resDocument = progress.document
                            resCost = progress.document.estimatedCostYuan ?? 0
                        } catch where legacyMarkReady {
                            usedGradedBy = "volc_full_mark"
                            let progress = try await ExamVolcMarkClient.markExam(from: sourcePage, enableCrossJudge: enableCrossJudge)
                            resPage = progress.page
                            resRegions = progress.regions
                            resDocument = progress.document
                            resCost = progress.document.estimatedCostYuan ?? 0
                        }
                    } else if legacyMarkReady {
                        usedGradedBy = "volc_full_mark"
                        let progress = try await ExamVolcMarkClient.markExam(from: sourcePage, enableCrossJudge: enableCrossJudge)
                        resPage = progress.page
                        resRegions = progress.regions
                        resDocument = progress.document
                        resCost = progress.document.estimatedCostYuan ?? 0
                    } else {
                        let (progress, fetchedEnabled, gradedBy) = try await runPlatformFullMark()
                        if let fetchedEnabled {
                            await MainActor.run { [weak self] in
                                self?.platformModels = fetchedEnabled
                            }
                        }
                        usedGradedBy = gradedBy
                        resPage = progress.page
                        resRegions = progress.regions
                        resDocument = progress.document
                        resCost = progress.document.estimatedCostYuan ?? 0
                    }
                } else {
                    if preferPlatform && platformAvailable {
                        do {
                            let cut = try await ExamPlatformGrader.cutExam(
                                from: sourcePage,
                                ocrProfileId: ocrProfileId,
                                visionProfileId: visionProfileId
                            )
                            resPage = cut.page
                            resRegions = cut.regions
                            resDocument = cut.document
                            resCost = cut.estimatedCostYuan
                        } catch where legacyCutReady {
                            let cut = try await ExamVolcMarkClient.cutExam(from: sourcePage)
                            resPage = cut.page
                            resRegions = cut.regions
                            resDocument = cut.document
                            resCost = cut.estimatedCostYuan
                        }
                    } else if legacyCutReady {
                        let cut = try await ExamVolcMarkClient.cutExam(from: sourcePage)
                        resPage = cut.page
                        resRegions = cut.regions
                        resDocument = cut.document
                        resCost = cut.estimatedCostYuan
                    } else {
                        let cut = try await ExamPlatformGrader.cutExam(
                            from: sourcePage,
                            ocrProfileId: ocrProfileId,
                            visionProfileId: visionProfileId
                        )
                        resPage = cut.page
                        resRegions = cut.regions
                        resDocument = cut.document
                        resCost = cut.estimatedCostYuan
                    }
                }
                if Task.isCancelled { return }

                let bankSheetId = await MainActor.run { [weak self] in
                    self?.sheets.first(where: { $0.id == sheetId })?.bankSheetId ?? sheetId.uuidString
                }
                let saveResult = try? await self?.bankStore.saveScannedSheet(
                    sheetId: bankSheetId,
                    title: title,
                    page: resPage,
                    regions: resRegions,
                    document: resDocument
                )
                if Task.isCancelled { return }

                await MainActor.run { [weak self] in
                    guard let self, let i = self.sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                    var hydratedDoc = resDocument
                    let passageMap = Dictionary(hydratedDoc.passages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    for qi in hydratedDoc.questions.indices where hydratedDoc.questions[qi].structured == nil {
                        let p = hydratedDoc.questions[qi].passageId.flatMap { passageMap[$0] }
                        hydratedDoc.questions[qi].structured = hydratedDoc.questions[qi].resolvedStructured(passage: p)
                    }
                    self.sheets[i].page = resPage
                    self.sheets[i].regions = resRegions
                    self.sheets[i].extractedDoc = hydratedDoc
                    if let saveResult {
                        self.sheets[i].bankSheetId = saveResult.sheetId
                        self.sheets[i].bankQuestionIdBySourceId = saveResult.questionIdBySourceId
                        self.bankRefreshToken += 1
                    }
                    let qCount = resDocument.questions.count
                    let saved = saveResult?.savedCount ?? 0
                    self.sheets[i].status = .ready(questionCount: qCount, savedToBank: saved)
                    self.recordUsage(document: resDocument, estimatedCostYuan: resCost)
                    self.refreshBankStats()
                    if let saveResult, saveResult.isReusedSheet {
                        self.statusMessage = "\(title)：识别到 \(qCount) 题（已去重合并至题库）"
                    } else {
                        self.statusMessage = "\(title)：完成识别 \(qCount) 题并自动存入题库"
                    }
                    if mode == .fullMark {
                        let gradedIds = hydratedDoc.questions.compactMap { q -> String? in
                            guard q.gradingStatus == .correct || q.gradingStatus == .wrong else { return nil }
                            return q.id
                        }
                        if !gradedIds.isEmpty {
                            self.syncGradedQuestionsToPlatform(
                                sheetId: self.sheets[i].bankSheetId ?? sheetId.uuidString,
                                title: title,
                                page: resPage,
                                regions: resRegions,
                                document: hydratedDoc,
                                questionIds: Set(gradedIds),
                                gradedBy: usedGradedBy,
                                bankQuestionIdBySourceId: self.sheets[i].bankQuestionIdBySourceId
                            )
                        }
                    }
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self, let i = self.sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                    self.sheets[i].status = .failed(error.localizedDescription)
                    self.statusMessage = "\(title) 识别失败：\(error.localizedDescription)"
                }
            }
        }
        runningTasks[sheetId] = task
    }

    private func runOfflineLocalCut(for sheetId: UUID) {
        guard let idx = sheets.firstIndex(where: { $0.id == sheetId }) else { return }
        let sourcePage = sheets[idx].page
        sheets[idx].status = .cutting
        Task { [weak self] in
            let scanned = await Task.detached(priority: .userInitiated) {
                (try? ExamCropDetector.scan(existing: sourcePage, allowPerspectiveRectification: true)) ?? sourcePage
            }.value
            await MainActor.run { [weak self] in
                guard let self, let i = self.sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                self.sheets[i].page = scanned
                self.sheets[i].regions = scanned.regions
                self.sheets[i].status = .ready(questionCount: scanned.regions.count, savedToBank: 0)
                self.statusMessage = "已完成本地离线切框（\(scanned.regions.count) 题）；配置 API Key 可解锁智能净题与入库"
            }
        }
    }

    // MARK: - Single-Question Grading, Manual Marking & Inline Editing

    public func gradeSingleQuestion(sheetId: UUID, questionId: String) {
        guard isMarkReady else {
            statusMessage = "请先登录小芽家庭账号并在家庭后台「模型管理」启用视觉模型。"
            return
        }
        guard let sIdx = sheets.firstIndex(where: { $0.id == sheetId }),
              let doc = sheets[sIdx].extractedDoc,
              let qIdx = doc.questions.firstIndex(where: { $0.id == questionId }) else { return }
        guard !sheets[sIdx].gradingQuestionIds.contains(questionId) else { return }

        let page = sheets[sIdx].page
        let question = doc.questions[qIdx]
        let matchedRegion: ExamRegion? = {
            if let rIdx = ExamRegionMatcher.matchRegionIndex(for: question, in: sheets[sIdx].regions, allQuestions: doc.questions) {
                return sheets[sIdx].regions[rIdx]
            }
            if let box = question.questionBox {
                return ExamRegion(number: ExamRegionMatcher.leadingQuestionNumber(from: question.number) ?? (qIdx + 1), bounds: box.cgRect)
            }
            return nil
        }()
        guard let targetRegion = matchedRegion else {
            statusMessage = "该题缺少原图坐标区域，无法进行单题批改。"
            return
        }
        let bankQId = sheets[sIdx].bankQuestionIdBySourceId[questionId]

        sheets[sIdx].gradingQuestionIds.insert(questionId)
        statusMessage = "正在批改第 \(question.number.isEmpty ? "\(qIdx + 1)" : question.number) 题…"

        let preferPlatform = preferPlatformManaged
        let platformVisionAvailable = isPlatformVisionAvailable
        let legacyMarkReady = isLegacyVolcMarkReady
        let visionProfileId = gradingVisionProfileId
        let cachedPlatformModels = platformModels
        let printedStem = question.stem

        Task { [weak self] in
            do {
                var usedGradedBy = "single_mark"
                func runPlatformSingleMark() async throws -> (ExamVolcSingleMarkOutput, [XiaoyaPlatformModelProfile]?, String) {
                    var profiles = cachedPlatformModels
                    var fetchedEnabled: [XiaoyaPlatformModelProfile]?
                    if profiles.isEmpty,
                       let fetched = try? await XiaoyaPlatformModelRegistryClient.fetchSnapshot().profiles,
                       !fetched.isEmpty {
                        profiles = fetched
                        fetchedEnabled = fetched.filter(\.isEnabled)
                    }
                    switch ExamStudioCoordinator.resolvePlatformGradingTarget(
                        selectedProfileId: visionProfileId,
                        profiles: profiles
                    ) {
                    case .examMark(let markProfileId):
                        let output = try await ExamVolcMarkClient.markSingleQuestionViaPlatform(
                            region: targetRegion,
                            from: page,
                            profileId: markProfileId
                        )
                        return (output, fetchedEnabled, "platform_volc_mark")
                    case .vision(let vlmProfileId):
                        let output = try await ExamPlatformGrader.gradeSingleQuestion(
                            region: targetRegion,
                            from: page,
                            printedStem: printedStem,
                            visionProfileId: vlmProfileId
                        )
                        return (output, fetchedEnabled, "single_mark")
                    }
                }

                let result: ExamVolcSingleMarkOutput
                if preferPlatform && platformVisionAvailable {
                    do {
                        let (output, fetchedEnabled, gradedBy) = try await runPlatformSingleMark()
                        if let fetchedEnabled {
                            await MainActor.run { [weak self] in
                                self?.platformModels = fetchedEnabled
                            }
                        }
                        usedGradedBy = gradedBy
                        result = output
                    } catch where legacyMarkReady {
                        result = try await ExamVolcMarkClient.markSingleQuestion(
                            region: targetRegion,
                            from: page
                        )
                    }
                } else if legacyMarkReady {
                    result = try await ExamVolcMarkClient.markSingleQuestion(
                        region: targetRegion,
                        from: page
                    )
                } else {
                    let (output, fetchedEnabled, gradedBy) = try await runPlatformSingleMark()
                    if let fetchedEnabled {
                        await MainActor.run { [weak self] in
                            self?.platformModels = fetchedEnabled
                        }
                    }
                    usedGradedBy = gradedBy
                    result = output
                }
                if let bankQId {
                    try? await self?.bankStore.updateQuestionGrading(
                        questionId: bankQId,
                        gradingStatus: result.gradingStatus,
                        answerMarks: result.answerMarks,
                        answerSummary: result.answerSummary,
                        solution: result.solution,
                        gradedBy: usedGradedBy,
                        additionalCostFen: Int((result.estimatedCostYuan * 100).rounded())
                    )
                }
                await MainActor.run { [weak self] in
                    guard let self, let i = self.sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                    self.sheets[i].gradingQuestionIds.remove(questionId)
                    if var curDoc = self.sheets[i].extractedDoc,
                       let qi = curDoc.questions.firstIndex(where: { $0.id == questionId }) {
                        curDoc.questions[qi].gradingStatus = result.gradingStatus
                        curDoc.questions[qi].answerMarks = result.answerMarks
                        if let ans = result.answerSummary, !ans.isEmpty {
                            curDoc.questions[qi].answerSummary = ans
                        }
                        if let sol = result.solution, !sol.isEmpty {
                            curDoc.questions[qi].solution = sol
                        }
                        if let hw = result.handwrittenText, !hw.isEmpty {
                            curDoc.questions[qi].handwrittenText = hw
                        }
                        let p = curDoc.questions[qi].passageId.flatMap { pid in curDoc.passages.first(where: { $0.id == pid }) }
                        curDoc.questions[qi].structured = nil
                        curDoc.questions[qi].structured = curDoc.questions[qi].resolvedStructured(passage: p)
                        self.sheets[i].extractedDoc = curDoc
                        if result.gradingStatus == .correct || result.gradingStatus == .wrong {
                            self.syncGradedQuestionsToPlatform(
                                sheetId: self.sheets[i].bankSheetId ?? sheetId.uuidString,
                                title: self.sheets[i].title,
                                page: self.sheets[i].page,
                                regions: self.sheets[i].regions,
                                document: curDoc,
                                questionIds: [questionId],
                                gradedBy: usedGradedBy,
                                bankQuestionIdBySourceId: self.sheets[i].bankQuestionIdBySourceId
                            )
                        }
                    }
                    self.expandedSolutionIds.insert(questionId)
                    self.sessionPromptTokens += result.promptTokens
                    self.sessionCompletionTokens += result.completionTokens
                    self.sessionTotalTokens += result.totalTokens
                    self.sessionEstimatedCostYuan += result.estimatedCostYuan
                    self.bankRefreshToken += 1
                    self.refreshBankStats()
                    self.statusMessage = "单题批改完成（\(result.gradingStatus.studioDisplayName)）"
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, let i = self.sheets.firstIndex(where: { $0.id == sheetId }) else { return }
                    self.sheets[i].gradingQuestionIds.remove(questionId)
                    self.statusMessage = "单题批改失败：\(error.localizedDescription)"
                }
            }
        }
    }

    public func setManualGrading(sheetId: UUID, questionId: String, status: ExamGradingStatus) {
        guard let sIdx = sheets.firstIndex(where: { $0.id == sheetId }),
              var doc = sheets[sIdx].extractedDoc,
              let qIdx = doc.questions.firstIndex(where: { $0.id == questionId }) else { return }
        doc.questions[qIdx].gradingStatus = status
        sheets[sIdx].extractedDoc = doc

        if let bankQId = sheets[sIdx].bankQuestionIdBySourceId[questionId] {
            let marks = doc.questions[qIdx].answerMarks
            let ans = doc.questions[qIdx].answerSummary
            let sol = doc.questions[qIdx].solution
            Task { [weak self] in
                try? await self?.bankStore.updateQuestionGrading(
                    questionId: bankQId,
                    gradingStatus: status,
                    answerMarks: marks,
                    answerSummary: ans,
                    solution: sol,
                    gradedBy: "manual"
                )
                await MainActor.run {
                    self?.bankRefreshToken += 1
                    self?.refreshBankStats()
                }
            }
        }
        if status == .correct || status == .wrong {
            syncGradedQuestionsToPlatform(
                sheetId: sheets[sIdx].bankSheetId ?? sheetId.uuidString,
                title: sheets[sIdx].title,
                page: sheets[sIdx].page,
                regions: sheets[sIdx].regions,
                document: doc,
                questionIds: [questionId],
                gradedBy: "manual",
                bankQuestionIdBySourceId: sheets[sIdx].bankQuestionIdBySourceId
            )
        }
    }

    private func syncGradedQuestionsToPlatform(
        sheetId: String,
        title: String,
        page: ExamCropPage,
        regions: [ExamRegion],
        document: ExamExtractedDocument,
        questionIds: Set<String>,
        gradedBy: String,
        bankQuestionIdBySourceId: [String: String]
    ) {
        guard let client = ExamPlatformQuestionBankClient.fromEnvironment() else { return }
        let items: [ExamPlatformSyncGradingItem] = document.questions.compactMap { q in
            guard questionIds.contains(q.id),
                  let status = q.gradingStatus,
                  status == .correct || status == .wrong else {
                return nil
            }
            let statusStr = (status == .correct) ? "correct" : "wrong"
            let hash = ExamQuestionFingerprint(stem: q.stem, options: q.options).canonicalHash
            let subj = ExamPlatformQuestionBankClient.inferSubject(
                explicit: document.subjectName,
                stem: q.stem,
                title: title
            )
            var cropB64: String?
            if let rIdx = ExamRegionMatcher.matchRegionIndex(for: q, in: regions, allQuestions: document.questions),
               let cropped = page.crop(regions[rIdx]),
               let jpeg = ExamVLMExtractor.encodeUploadJPEG(from: cropped, maxEdge: 960, quality: 0.72) {
                cropB64 = jpeg.base64EncodedString()
            }
            return ExamPlatformSyncGradingItem(
                questionId: nil,
                localQuestionId: bankQuestionIdBySourceId[q.id] ?? q.id,
                canonicalHash: hash,
                displayNumber: q.number,
                questionType: q.type,
                stem: q.stem,
                options: q.options,
                answerSummary: q.answerSummary,
                solution: q.solution,
                subject: subj,
                gradeStage: document.departmentName ?? "",
                gradingStatus: statusStr,
                handwrittenText: q.handwrittenText,
                mistakeReason: nil,
                gradedBy: gradedBy,
                answerMarks: q.answerMarks,
                sourceCropImageBase64: cropB64
            )
        }
        guard !items.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let examDate = formatter.string(from: Date())
        let sheetSubject = ExamPlatformQuestionBankClient.inferSubject(
            explicit: document.subjectName,
            stem: items.first?.stem ?? "",
            title: title
        )
        let gradeStage = document.departmentName ?? ""

        Task { [weak self] in
            if let resp = try? await client.syncGrading(
                sheetId: sheetId,
                sheetTitle: title,
                examDate: examDate,
                subject: sheetSubject,
                gradeStage: gradeStage,
                items: items
            ), resp.syncedCount > 0 {
                await MainActor.run { [weak self] in
                    self?.bankRefreshToken += 1
                    self?.refreshBankStats()
                }
            }
        }
    }

    public func toggleQuestionIncluded(sheetId: UUID, questionId: String) {
        guard let sIdx = sheets.firstIndex(where: { $0.id == sheetId }),
              var doc = sheets[sIdx].extractedDoc,
              let qIdx = doc.questions.firstIndex(where: { $0.id == questionId }) else { return }
        doc.questions[qIdx].isIncluded.toggle()
        sheets[sIdx].extractedDoc = doc
    }

    public func updateQuestionStem(sheetId: UUID, questionId: String, newStem: String, newOptions: [String]) {
        guard let sIdx = sheets.firstIndex(where: { $0.id == sheetId }),
              var doc = sheets[sIdx].extractedDoc,
              let qIdx = doc.questions.firstIndex(where: { $0.id == questionId }) else { return }
        doc.questions[qIdx].stem = newStem
        doc.questions[qIdx].options = newOptions
        doc.questions[qIdx].structured = nil
        let p = doc.questions[qIdx].passageId.flatMap { pid in doc.passages.first(where: { $0.id == pid }) }
        doc.questions[qIdx].structured = doc.questions[qIdx].resolvedStructured(passage: p)
        sheets[sIdx].extractedDoc = doc

        if let bankQId = sheets[sIdx].bankQuestionIdBySourceId[questionId] {
            let q = doc.questions[qIdx]
            Task { [weak self] in
                try? await self?.bankStore.updateQuestionEdits(
                    questionId: bankQId,
                    displayNumber: q.number,
                    questionType: q.type,
                    stem: newStem,
                    options: newOptions,
                    answerSummary: q.answerSummary,
                    solution: q.solution,
                    mistakeReason: nil,
                    tags: []
                )
                await MainActor.run {
                    self?.bankRefreshToken += 1
                }
            }
        }
    }

    public func buildExportSheetInputs() -> [ExamDocumentExporter.ExportSheetInput] {
        sheets.compactMap { s in
            guard let doc = s.extractedDoc, doc.questions.contains(where: \.isIncluded) else { return nil }
            return ExamDocumentExporter.ExportSheetInput(title: s.title, page: s.page, document: doc)
        }
    }

    private func recordUsage(document: ExamExtractedDocument, estimatedCostYuan: Double) {
        sessionPromptTokens += document.promptTokens ?? 0
        sessionCompletionTokens += document.completionTokens ?? 0
        sessionTotalTokens += document.totalTokens ?? 0
        sessionEstimatedCostYuan += estimatedCostYuan
    }

    private static let shortTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()
}

extension ExamGradingStatus {
    var studioDisplayName: String {
        switch self {
        case .correct: return "正确"
        case .wrong: return "错题"
        case .pending: return "批改中"
        case .unanswered: return "未作答"
        }
    }
}
