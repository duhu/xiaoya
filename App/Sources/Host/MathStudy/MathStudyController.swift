import AppKit
import Combine
import Foundation
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

enum MathStudyScreen: Equatable {
    case today
    case camp
    case paper
    case preview
    case worksheet
    case practice
    case report
    case weakPack
}

@MainActor
final class MathStudyController: ObservableObject, XiaoyaWindowLifecycleDelegate {
    let pairing: PlatformPairingClient
    weak var homework: NativeHomeworkController?

    @Published var screen: MathStudyScreen = .today
    @Published private(set) var scope: PlatformGrowthScope?
    @Published var today: MathStudyTodaySnapshot?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var statusBanner: String?

    // Active screen practice session state
    @Published var activeSession: MathCalcSessionPayload?
    @Published var currentItemIndex: Int = 0
    @Published var elapsedSeconds: Int = 0
    @Published var isSubmitting: Bool = false
    @Published var activeReport: MathSessionSubmitResponse?
    @Published private(set) var lastOriginScreen: MathStudyScreen = .today

    // Phase 2 paper drill state
    @Published var activePaperSession: MathCalcSessionPayload?
    @Published var paperElapsedSeconds: Int = 0
    @Published var isPaperTimerRunning: Bool = false
    @Published var isGradingPaper: Bool = false
    @Published var paperGradeDraft: MathPaperPhotoGradeResponse?

    // Phase 3 mistake battle, weak-point clustering & verified variant state
    @Published var mistakes: [MathNotebookItem] = []
    @Published var isLoadingMistakes: Bool = false
    @Published var isLoadingVariant: Bool = false
    @Published var activeVariant: MathVerifiedVariantResponse?
    @Published var weakPoints: MathWeakPointsResponse?
    @Published var isLoadingWeakPoints: Bool = false
    @Published var isCreatingWeakPack: Bool = false
    @Published var showWeakPointsSheet: Bool = false
    @Published var activeWeakPack: MathWeakPackResponse?
    @Published var activeWeakPackReport: MathWeakPackSubmitResponse?
    @Published var assetImages: [String: NSImage] = [:]
    private var loadingAssetPaths: Set<String> = []

    private var recordedResults: [MathSubmitItemResult] = []
    private var sessionStartedAt: Date?
    private var itemStartedAt: Date?
    private var timerTask: Task<Void, Never>?
    private var paperTimerTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?

    init(pairing: PlatformPairingClient, homework: NativeHomeworkController? = nil) {
        self.pairing = pairing
        self.homework = homework
    }

    var currentItem: MathCalcItemPayload? {
        guard let session = activeSession,
              currentItemIndex >= 0,
              currentItemIndex < session.items.count else {
            return nil
        }
        return session.items[currentItemIndex]
    }

    var isInFocusedPractice: Bool {
        screen == .practice || screen == .report || screen == .weakPack
    }

    var sectionSubtitle: String {
        switch screen {
        case .today:
            return "今日数学"
        case .camp:
            return "过程拆解营"
        case .paper:
            return "纸笔计算单"
        case .preview:
            return "三下预习与知识地图"
        case .worksheet:
            return "错题与全科组卷"
        case .practice:
            return activeSession?.resolvedMode.displayTitle ?? "过程拆解练习"
        case .report:
            return "本轮练习报告"
        case .weakPack:
            if let name = activeWeakPack?.targetName, !name.isEmpty {
                return "薄弱点定制练习 · \(name)"
            }
            return "薄弱点定制练习"
        }
    }

    func setScope(_ newScope: PlatformGrowthScope?) {
        guard scope != newScope else { return }
        scope = newScope
        stopTimer()
        stopPaperTimer()
        loadTask?.cancel()
        activeSession = nil
        activePaperSession = nil
        paperGradeDraft = nil
        mistakes = []
        activeVariant = nil
        weakPoints = nil
        showWeakPointsSheet = false
        activeWeakPack = nil
        activeWeakPackReport = nil
        assetImages = [:]
        loadingAssetPaths = []
        activeReport = nil
        today = nil
        errorMessage = nil
        if screen == .practice || screen == .report || screen == .weakPack {
            screen = .today
        }
        if newScope != nil {
            refreshToday()
        }
    }

    func refreshToday() {
        loadTask?.cancel()
        guard scope != nil else {
            errorMessage = "请先在「家长控制中心」登录家庭账号，即可开启小芽数学练习。"
            return
        }
        isLoading = true
        errorMessage = nil
        let targetScope = scope
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let snap = try await pairing.fetchMathStudyToday()
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.today = snap
                self.isLoading = false
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func startSession(
        mode: MathPracticeMode,
        skillId: String? = nil,
        count: Int? = nil,
        scaffoldLevel: Int? = nil,
        monsterId: String? = nil
    ) {
        guard scope != nil else {
            errorMessage = "请先登录家庭账号后再开始练习。"
            return
        }
        if screen != .practice && screen != .report {
            lastOriginScreen = screen
        }
        isLoading = true
        errorMessage = nil
        let req = MathCreateSessionRequest(
            mode: mode,
            skillId: skillId,
            count: count,
            scaffoldLevel: scaffoldLevel,
            monsterId: monsterId
        )
        let targetScope = scope
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await pairing.createMathStudySession(req)
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.activeSession = session
                self.activeReport = nil
                self.currentItemIndex = 0
                self.recordedResults = []
                self.elapsedSeconds = 0
                self.sessionStartedAt = Date()
                self.itemStartedAt = Date()
                self.screen = .practice
                self.isLoading = false
                self.startTimer()
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func recordCurrentItem(
        childAnswer: String,
        usedHint: Bool,
        stepErrorsCount: Int,
        stepErrorCode: String?
    ) {
        guard let session = activeSession, let item = currentItem, !isSubmitting else { return }
        let itemElapsedMs = Int(max(500, (Date().timeIntervalSince(itemStartedAt ?? Date())) * 1000))
        let result = MathSubmitItemResult(
            itemId: item.id,
            childAnswer: childAnswer,
            elapsedMs: itemElapsedMs,
            usedHint: usedHint,
            stepErrorsCount: stepErrorsCount,
            stepErrorCode: stepErrorCode
        )
        recordedResults.append(result)

        if currentItemIndex + 1 < session.items.count {
            currentItemIndex += 1
            itemStartedAt = Date()
        } else {
            submitActiveSession()
        }
    }

    func exitPractice() {
        stopTimer()
        activeSession = nil
        activeReport = nil
        activeWeakPack = nil
        activeWeakPackReport = nil
        recordedResults = []
        currentItemIndex = 0
        screen = (lastOriginScreen == .practice || lastOriginScreen == .report || lastOriginScreen == .weakPack) ? .today : lastOriginScreen
    }

    func retrySameMode() {
        guard let report = activeReport else {
            exitPractice()
            return
        }
        let mode = MathPracticeMode(rawValue: report.mode) ?? .todayWarmup
        if mode == .paperDrill {
            screen = .paper
            activeReport = nil
            return
        }
        let sid = activeSession?.skillId
        let lvl = mode == .timedSprint ? 3 : nil
        startSession(mode: mode, skillId: sid, count: report.totalCount, scaffoldLevel: lvl)
    }

    // MARK: - Phase 2 Paper Drill & Photo Grading Actions

    func createPaperDrill(preset: String, count: Int) {
        guard scope != nil else {
            errorMessage = "请先登录家庭账号后再生成计算单。"
            return
        }
        isLoading = true
        errorMessage = nil
        let targetScope = scope
        let req = MathCreateSessionRequest(mode: .paperDrill, count: count, preset: preset)
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await pairing.createMathStudySession(req)
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.stopPaperTimer()
                self.paperElapsedSeconds = 0
                self.paperGradeDraft = nil
                self.activePaperSession = session
                self.screen = .paper
                self.isLoading = false
                self.refreshToday()
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func openPendingPaperBatch(
        sessionId: String,
        openGradingDirectly: Bool,
        onOpened: (() -> Void)? = nil
    ) {
        guard scope != nil else { return }
        isLoading = true
        errorMessage = nil
        let targetScope = scope
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await pairing.fetchMathStudySession(sessionId: sessionId)
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.stopPaperTimer()
                self.paperElapsedSeconds = 0
                self.paperGradeDraft = nil
                self.activePaperSession = session
                self.screen = .paper
                self.isLoading = false
                if openGradingDirectly {
                    onOpened?()
                }
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    func closeActivePaperSession() {
        stopPaperTimer()
        activePaperSession = nil
        paperGradeDraft = nil
    }

    func togglePaperTimer() {
        if isPaperTimerRunning {
            pausePaperTimer()
        } else {
            isPaperTimerRunning = true
            paperTimerTask?.cancel()
            paperTimerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, self.isPaperTimerRunning else { break }
                    self.paperElapsedSeconds += 1
                }
            }
        }
    }

    func pausePaperTimer() {
        isPaperTimerRunning = false
        paperTimerTask?.cancel()
        paperTimerTask = nil
    }

    private func stopPaperTimer() {
        pausePaperTimer()
    }

    func gradePaperPhotos(sessionId: String, imagesDataURLs: [String]) {
        guard scope != nil, !imagesDataURLs.isEmpty else { return }
        isGradingPaper = true
        errorMessage = nil
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let resp = try await pairing.gradeMathPaperPhotos(sessionId: sessionId, imagesDataURLs: imagesDataURLs)
                guard self.scope == targetScope else { return }
                self.paperGradeDraft = resp
                self.isGradingPaper = false
                self.showToast("已识别 \(resp.items.count) 题，请核对后点确认交卷")
            } catch {
                guard self.scope == targetScope else { return }
                self.isGradingPaper = false
                self.errorMessage = "拍照识别失败：\(error.localizedDescription)（也可直接手动录入答案）"
            }
        }
    }

    func submitPaperAnswers(
        session: MathCalcSessionPayload,
        answersByItemId: [String: String],
        durationSeconds: Int
    ) {
        guard scope != nil, !isSubmitting else { return }
        stopPaperTimer()
        isSubmitting = true
        errorMessage = nil
        let perItemMs = max(2000, (durationSeconds * 1000) / max(1, session.items.count))
        let results = session.items.map { item in
            MathSubmitItemResult(
                itemId: item.id,
                childAnswer: answersByItemId[item.id] ?? "",
                elapsedMs: perItemMs
            )
        }
        let req = MathSubmitSessionRequest(results: results, durationMs: durationSeconds * 1000)
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let report = try await pairing.submitMathStudySession(sessionId: session.sessionId, payload: req)
                guard self.scope == targetScope else { return }
                self.activePaperSession = nil
                self.paperGradeDraft = nil
                self.activeReport = report
                self.today = report.today
                self.isSubmitting = false
                self.lastOriginScreen = .paper
                self.screen = .report
                await self.handlePostSubmitSideEffects(report: report, targetScope: targetScope)
            } catch {
                guard self.scope == targetScope else { return }
                self.isSubmitting = false
                self.errorMessage = "交卷失败：\(error.localizedDescription)"
            }
        }
    }

    func startPaperWrongReview(sourceSessionId: String) {
        guard scope != nil else { return }
        lastOriginScreen = .today
        isLoading = true
        errorMessage = nil
        let targetScope = scope
        let req = MathCreateSessionRequest(mode: .paperReview, sourceSessionId: sourceSessionId)
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let session = try await pairing.createMathStudySession(req)
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.activeSession = session
                self.activeReport = nil
                self.currentItemIndex = 0
                self.recordedResults = []
                self.elapsedSeconds = 0
                self.sessionStartedAt = Date()
                self.itemStartedAt = Date()
                self.screen = .practice
                self.isLoading = false
                self.startTimer()
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                guard !Task.isCancelled, self.scope == targetScope else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    private func handlePostSubmitSideEffects(
        report: MathSessionSubmitResponse,
        targetScope: PlatformGrowthScope?
    ) async {
        if !report.cardsAwarded.isEmpty {
            let names = report.cardsAwarded.map(\.name).joined(separator: "、")
            self.showToast("已记录守护兽卡进度：\(names)")
            if let owner = targetScope,
               let growth = try? await pairing.fetchGrowthSnapshot(scope: owner),
               self.scope == owner {
                XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growth, scope: owner)
            }
        }
        if let completedHW = report.completedHomeworkTitles, !completedHW.isEmpty {
            await homework?.refresh()
        }
    }

    // MARK: - Phase 3 Mistake Battle & Variant Actions

    func refreshMistakes() {
        guard scope != nil else { return }
        isLoadingMistakes = true
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let nb = try await pairing.fetchMathMistakesList()
                guard self.scope == targetScope else { return }
                self.mistakes = nb.mistakes
                self.isLoadingMistakes = false
            } catch {
                guard self.scope == targetScope else { return }
                self.isLoadingMistakes = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func generateVariant(for mistakeId: String) {
        guard scope != nil else { return }
        isLoadingVariant = true
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let variant = try await pairing.generateMathMistakeVariant(mistakeId: mistakeId)
                guard self.scope == targetScope else { return }
                self.activeVariant = variant
                self.isLoadingVariant = false
            } catch {
                guard self.scope == targetScope else { return }
                self.isLoadingVariant = false
                self.errorMessage = "生成变式题失败：\(error.localizedDescription)"
            }
        }
    }

    func reviewMistake(
        _ mistake: MathNotebookItem,
        result: String,
        variantPassed: Bool = false,
        originalSolved: Bool = false,
        pitfallNote: String? = nil
    ) {
        guard scope != nil, !isSubmitting else { return }
        isSubmitting = true
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let nb = try await pairing.submitMathMistakeReview(
                    mistakeId: mistake.id,
                    revision: mistake.revision,
                    result: result,
                    staged: true,
                    variantPassed: variantPassed,
                    originalSolved: originalSolved,
                    pitfallNote: pitfallNote
                )
                guard self.scope == targetScope else { return }
                self.mistakes = nb.mistakes
                self.activeVariant = nil
                self.isSubmitting = false
                self.refreshToday()
                self.refreshWeakPoints()
                if let outcome = nb.reviewOutcome {
                    self.showToast(outcome.stageMessage)
                    if outcome.cardAwarded,
                       let owner = targetScope,
                       let growth = try? await pairing.fetchGrowthSnapshot(scope: owner),
                       self.scope == owner {
                        XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growth, scope: owner)
                    }
                } else if result == "good" {
                    self.showToast("已记录过关进度！订正守护兽卡「焕新火凤」+1 格")
                } else {
                    self.showToast("已记录复习状态，下次自动提醒继续巩固")
                }
            } catch {
                guard self.scope == targetScope else { return }
                self.isSubmitting = false
                self.errorMessage = "保存错题复习失败：\(error.localizedDescription)"
            }
        }
    }

    func refreshWeakPoints() {
        guard scope != nil else { return }
        isLoadingWeakPoints = true
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let resp = try await pairing.fetchMathWeakPoints()
                guard self.scope == targetScope else { return }
                self.weakPoints = resp
                self.isLoadingWeakPoints = false
            } catch {
                guard self.scope == targetScope else { return }
                self.isLoadingWeakPoints = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func openWeakPointsPicker() {
        guard scope != nil else {
            errorMessage = "请先在「家长控制中心」登录家庭账号后再使用薄弱点定制练习。"
            return
        }
        showWeakPointsSheet = true
        refreshWeakPoints()
    }

    func startWeakPointPack(
        dimension: String = "kp",
        targetKey: String,
        delivery: String = "screen",
        count: Int? = nil
    ) {
        guard scope != nil, !isCreatingWeakPack else { return }
        if screen != .practice && screen != .report && screen != .weakPack {
            lastOriginScreen = screen
        }
        isCreatingWeakPack = true
        errorMessage = nil
        let targetScope = scope
        let req = MathCreateWeakPackRequest(
            dimension: dimension,
            targetKey: targetKey,
            delivery: delivery,
            count: count
        )
        Task { [weak self] in
            guard let self else { return }
            do {
                let resp = try await pairing.createMathWeakPointPack(req)
                guard self.scope == targetScope else { return }
                self.isCreatingWeakPack = false
                self.showWeakPointsSheet = false
                if resp.delivery == "paper", let paper = resp.paperSession {
                    self.stopPaperTimer()
                    self.paperElapsedSeconds = 0
                    self.paperGradeDraft = nil
                    self.activePaperSession = paper
                    self.screen = .paper
                    self.refreshToday()
                    self.showToast("已生成「\(resp.targetName)」专属 A4 计算单（\(paper.totalCount) 题）")
                } else {
                    self.activeWeakPack = resp
                    self.activeWeakPackReport = nil
                    self.screen = .weakPack
                }
            } catch {
                guard self.scope == targetScope else { return }
                self.isCreatingWeakPack = false
                self.errorMessage = "生成定制练习失败：\(error.localizedDescription)"
            }
        }
    }

    func openPendingWeakPack(packId: String) {
        guard scope != nil, !isCreatingWeakPack else { return }
        if screen != .practice && screen != .report && screen != .weakPack {
            lastOriginScreen = screen
        }
        isCreatingWeakPack = true
        errorMessage = nil
        let targetScope = scope
        Task { [weak self] in
            guard let self else { return }
            do {
                let pack = try await pairing.fetchMathWeakPointPack(packId: packId)
                guard self.scope == targetScope else { return }
                self.isCreatingWeakPack = false
                self.activeWeakPack = pack
                self.activeWeakPackReport = nil
                self.screen = .weakPack
            } catch {
                guard self.scope == targetScope else { return }
                self.isCreatingWeakPack = false
                self.errorMessage = "打开派发专题失败：\(error.localizedDescription)"
            }
        }
    }

    func submitWeakPointPack(
        packId: String,
        results: [MathWeakPackSubmitItem],
        pitfallNote: String?
    ) {
        guard scope != nil, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        let targetScope = scope
        let req = MathWeakPackSubmitRequest(results: results, pitfallNote: pitfallNote)
        Task { [weak self] in
            guard let self else { return }
            do {
                let resp = try await pairing.submitMathWeakPointPack(packId: packId, payload: req)
                guard self.scope == targetScope else { return }
                self.activeWeakPackReport = resp
                self.weakPoints = resp.weakPoints
                self.today = resp.today
                self.isSubmitting = false
                self.refreshMistakes()
                if !resp.cardsAwarded.isEmpty {
                    let names = resp.cardsAwarded.map(\.name).joined(separator: "、")
                    self.showToast("定制专题过关！守护兽卡进度 +1：\(names)")
                    if let owner = targetScope,
                       let growth = try? await pairing.fetchGrowthSnapshot(scope: owner),
                       self.scope == owner {
                        XiaoyaOSKernel.shared.growth.hydrateFromPlatform(growth, scope: owner)
                    }
                }
                if let completedHW = resp.completedHomeworkTitles, !completedHW.isEmpty {
                    await self.homework?.refresh()
                }
            } catch {
                guard self.scope == targetScope else { return }
                self.isSubmitting = false
                self.errorMessage = "提交定制练习失败：\(error.localizedDescription)"
            }
        }
    }

    func loadAssetImageIfNeeded(_ relativePath: String) {
        guard !relativePath.isEmpty,
              assetImages[relativePath] == nil,
              !loadingAssetPaths.contains(relativePath),
              let targetScope = scope else {
            return
        }
        loadingAssetPaths.insert(relativePath)
        Task { [weak self] in
            guard let self else { return }
            defer { self.loadingAssetPaths.remove(relativePath) }
            do {
                let data = try await pairing.fetchMathAsset(relativePath: relativePath, scope: targetScope)
                guard self.scope == targetScope, let image = NSImage(data: data) else { return }
                self.assetImages[relativePath] = image
            } catch {
                // Keep UI resilient if an older asset is missing
            }
        }
    }

    func showToast(_ message: String) {
        statusBanner = message
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            if self?.statusBanner == message {
                self?.statusBanner = nil
            }
        }
    }

    private func submitActiveSession() {
        guard let session = activeSession else { return }
        stopTimer()
        isSubmitting = true
        let totalDurationMs = Int(max(1000, (Date().timeIntervalSince(sessionStartedAt ?? Date())) * 1000))
        let req = MathSubmitSessionRequest(results: recordedResults, durationMs: totalDurationMs)
        let targetScope = scope

        Task { [weak self] in
            guard let self else { return }
            do {
                let report = try await pairing.submitMathStudySession(sessionId: session.sessionId, payload: req)
                guard self.scope == targetScope else { return }
                self.activeReport = report
                self.today = report.today
                self.isSubmitting = false
                self.screen = .report
                await self.handlePostSubmitSideEffects(report: report, targetScope: targetScope)
            } catch {
                guard self.scope == targetScope else { return }
                self.isSubmitting = false
                self.errorMessage = "提交练习结果失败：\(error.localizedDescription)"
            }
        }
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.screen == .practice else { break }
                if let start = self.sessionStartedAt {
                    self.elapsedSeconds = max(0, Int(Date().timeIntervalSince(start)))
                }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    func cleanupOnClose() {
        stopTimer()
        stopPaperTimer()
        loadTask?.cancel()
    }

    // MARK: - XiaoyaWindowLifecycleDelegate

    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        if today == nil || !restoredFromBackground {
            refreshToday()
        }
    }

    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        if screen != .practice {
            stopTimer()
        }
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        // No camera/audio resources claimed in Phase 1
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        cleanupOnClose()
    }

    func windowHandleEscapeKey() -> Bool {
        if showWeakPointsSheet {
            showWeakPointsSheet = false
            return true
        }
        if screen == .report || screen == .weakPack {
            exitPractice()
            return true
        }
        return false
    }
}
