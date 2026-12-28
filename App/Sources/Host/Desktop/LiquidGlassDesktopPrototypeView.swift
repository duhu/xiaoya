import AppKit
import Combine
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

struct ActiveWidgetDrag {
    enum Mode {
        case move
        case resize
    }

    let widgetId: String
    let mode: Mode
    let previewCol: Int
    let previewRow: Int
    let previewColSpan: Int
    let previewRowSpan: Int
    let translation: CGSize
    let isValid: Bool
}

@MainActor
struct LiquidGlassDesktopPrototypeView: View {
    @ObservedObject var viewModel: NativeDesktopViewModel
    @ObservedObject var windowManager: XiaoyaWindowManager
    @ObservedObject var webAppBridge: XiaoyaWebAppStageBridge
    @ObservedObject var nativeDock: NativeDockApplications
    @ObservedObject var updateController: LauncherUpdateController
    @ObservedObject var homework: NativeHomeworkController
    @ObservedObject var chineseStudy: ChineseStudyController
    @ObservedObject var englishStudy: EnglishStudyController
    @ObservedObject var learningResources: LearningResourcesController
    @ObservedObject var examCropController: ExamCropWindowController
    let revealExamExportsInFinder: Bool
    let allowsHomeworkMotionPreview: Bool
    let onOpenApp: (String, String?) -> Void
    let onOpenParent: () -> Void
    let onRequestParentPin: (@escaping @MainActor (Bool) -> Void) -> Void
    let onInstallLauncherUpdate: () -> Void
    let onExitLearningMode: () -> Void
    let onOpenExamCrop: () -> Void
    let onSendCastImageToExamCrop: (NSImage) -> Void
    let onNativeDockCommand: (NativeDockCommand) -> Void
    let onSaveLayout: (DesktopLayout, Bool) -> Void
    let onSetEditing: (Bool) -> Void
    let onPickWallpaper: () async -> URL?
    let onToggleTask: (String, Bool) -> Void
    let onSyncEmbeddedWidgets: (Bool, [NativeEmbeddedSlotRequest]) -> Void

    @ObservedObject var osKernel = XiaoyaOSKernel.shared
    @ObservedObject var focusService: FocusSessionService = XiaoyaOSKernel.shared.focus
    @ObservedObject var littleForestStore: GrowthLedgerService = XiaoyaOSKernel.shared.growth
    @ObservedObject var homeworkPraise: HomeworkPraiseService = XiaoyaOSKernel.shared.homeworkPraise
    @ObservedObject var castManager = CastSessionManager.shared
    var dabingPet: DabingCompanionService { osKernel.dabing }

    var isImmersiveFocusVisible: Bool {
        focusService.isDarkStagePresented
            && !windowManager.coordination.hasForegroundPrimaryWindow
    }
    enum ControlCenterPage { case main, wallpaper, addWidget }
    enum TopBarMenuKind: Equatable { case learningTools, growthSpace, controlCenter, addWidget }

    @State var growthDashboardTab: GrowthDashboardTab = .overview
    @State var giftShopTab: GiftShopTab = .wishes
    @State var hanziOpenedInImmersive = false

    // Single Source of Truth: ALL desktop windows driven by XiaoyaWindowManager
    var showChineseStudy: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.chineseStudy
    }
    var showMathStudy: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.mathStudy
    }
    var showEnglishStudy: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.englishStudy
    }
    var showLearningResources: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.learningResources
    }
    var showLittleForest: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.littleForest
    }
    var showFootprints: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.footprints
    }
    var showGiftShop: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.giftShop
    }
    var showCastReceiver: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.castReceiver
    }
    var showPraiseArchive: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.praiseArchive
    }
    var showExamCrop: Bool {
        windowManager.coordination.activePrimaryAppId == XiaoyaBuiltInAppID.examCrop
    }
    var isExamCropAlive: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.examCrop) != nil
    }
    var showManagedWebApp: Bool {
        guard let webId = webAppBridge.unifiedAppId else { return false }
        return windowManager.coordination.activePrimaryAppId == webId
    }
    var showHanziHelper: Bool {
        windowManager.coordination.activeUtilityAppId == XiaoyaBuiltInAppID.hanziHelper
    }
    var showEnglishWordHelper: Bool {
        windowManager.coordination.activeUtilityAppId == XiaoyaBuiltInAppID.englishWordHelper
    }
    var isChineseStudyMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.chineseStudy)
    }
    var isMathStudyMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.mathStudy)
    }
    var isEnglishStudyMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.englishStudy)
    }
    var isLearningResourcesMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.learningResources)
    }
    var isCastReceiverMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.castReceiver)
    }
    var isExamCropMinimized: Bool {
        windowManager.coordination.minimizedAppIds.contains(XiaoyaBuiltInAppID.examCrop)
    }
    var hanziHelperBinding: Binding<Bool> {
        Binding(
            get: { windowManager.coordination.activeUtilityAppId == XiaoyaBuiltInAppID.hanziHelper },
            set: { next in
                if next {
                    windowManager.launch(appId: XiaoyaBuiltInAppID.hanziHelper)
                } else {
                    windowManager.close(appId: XiaoyaBuiltInAppID.hanziHelper)
                }
            }
        )
    }
    @State var homeworkMotionPreview = HomeworkMotionPreviewState()
    @State var homeworkPreviewUndoTask: Task<Void, Never>?
    @State private var singleItemPraiseSeed = 0
    @State var showHomeworkComposer = false
    @State var pendingTimerFocusRequest: NativeTimerFocusRequest?
    @State var activeTopMenu: TopBarMenuKind? = nil
    @State var controlCenterPage: ControlCenterPage = .main
    @State var isConfirmingExit = false
    @State var exitConfirmResetTask: Task<Void, Never>?
    @State var hoveredDockAppId: String?
    @State var hoveredDockQuickMenuId: String?
    @State var dockQuickMenuCloseTask: Task<Void, Never>?
    @State var activeDrag: ActiveWidgetDrag?
    @State var gridCols: Int = 64
    @State var gridRows: Int = 40
    @State var stageFrameInRoot: CGRect = .zero
    @State var lastSyncedVisible: Bool?
    @State var lastSyncedSlots: [NativeEmbeddedSlotRequest] = []

    let cellSize = NativeDesktopViewModel.cellSize

    var palette: NativeDesktopWallpaperPalette {
        NativeDesktopWallpaperPalette.resolve(for: viewModel.layout.wallpaper)
    }

    var effectiveAccent: Color {
        if viewModel.themePrefs.accentMode == "custom",
           let custom = Color(xiaoyaHex: viewModel.themePrefs.customAccentHex) {
            return custom
        }
        return palette.accent
    }

    var effectivePrimaryInk: Color {
        switch viewModel.themePrefs.textToneMode {
        case "light": return Color.white.opacity(0.92)
        case "dark": return Color(red: 0.11, green: 0.22, blue: 0.19)
        case "custom": return Color(xiaoyaHex: viewModel.themePrefs.customTextHex) ?? palette.primaryInk
        default: return viewModel.themePrefs.glassTone == "dark" ? Color.white.opacity(0.92) : palette.primaryInk
        }
    }

    var effectiveSecondaryInk: Color {
        effectivePrimaryInk.opacity(0.64)
    }

    var effectiveGlassTint: Color {
        switch viewModel.themePrefs.glassTone {
        case "clear": return Color.white.opacity(0.08)
        case "dark": return Color.black.opacity(0.28)
        default: return Color.white.opacity(0.22)
        }
    }

    var activeCustomWallpaperImage: NSImage? {
        if let path = viewModel.themePrefs.localWallpaperPath,
           let img = viewModel.cachedImage(atPath: path) {
            return img
        }
        return viewModel.customWallpaperImage()
    }

    private var showFallbackRestPromptOverlay: Bool {
        focusService.isRestPromptPresented
            && !viewModel.hasWidget(type: "timer")
            && !isImmersiveFocusVisible
            && !focusService.isRestAlarmActive
    }

    private var canShowHomeworkOnDesktop: Bool {
        !viewModel.isEditing
            && !windowManager.coordination.blocksHomeworkTower
            && homeworkPraise.activeCelebration == nil
            && !isImmersiveFocusVisible
            && !showFallbackRestPromptOverlay
            && !focusService.isRestAlarmActive
    }

    private var isOverlayBlockingCelebration: Bool {
        windowManager.coordination.blocksCelebration
            || isImmersiveFocusVisible
            || focusService.isRestAlarmActive
    }

    var canShowHomeworkMotionPreview: Bool { allowsHomeworkMotionPreview && canShowHomeworkOnDesktop }

    var canUseNativeHomework: Bool {
        homework.isAvailable && canShowHomeworkOnDesktop
            && !viewModel.apps.contains { $0.id == "homework-2" && !$0.isEnabled }
    }

    var canUseNativeChineseStudy: Bool {
        !viewModel.apps.contains { $0.id == "chinese-dictation" && !$0.isEnabled }
    }

    func openChineseStudy() {
        guard canUseNativeChineseStudy else { return }
        closeTopMenus()
        dockQuickMenuCloseTask?.cancel()
        hoveredDockQuickMenuId = nil
        hoveredDockAppId = nil
        withAnimation(.easeOut(duration: 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.chineseStudy)
        }
    }

    func openMathStudy() {
        closeTopMenus()
        dockQuickMenuCloseTask?.cancel()
        hoveredDockQuickMenuId = nil
        hoveredDockAppId = nil
        withAnimation(.easeOut(duration: 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.mathStudy)
        }
    }

    func openEnglishStudy(initialScreen: EnglishStudyScreen? = nil) {
        closeTopMenus()
        dockQuickMenuCloseTask?.cancel()
        hoveredDockQuickMenuId = nil
        hoveredDockAppId = nil
        if let initialScreen, !isEnglishStudyMinimized {
            if case let .training(kind) = initialScreen {
                englishStudy.openTraining(kind)
            } else {
                englishStudy.screen = initialScreen
            }
        }
        withAnimation(.easeOut(duration: 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.englishStudy)
        }
    }

    func openLearningResources(initialTab: LearningResourcesTab = .library) {
        closeTopMenus()
        dockQuickMenuCloseTask?.cancel()
        hoveredDockQuickMenuId = nil
        hoveredDockAppId = nil
        if !isLearningResourcesMinimized {
            learningResources.activeTab = initialTab
        }
        withAnimation(.easeOut(duration: 0.24)) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.learningResources)
        }
    }

    func openCastReceiver() {
        closeTopMenus()
        withAnimation(XiaoyaMotion.panel) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.castReceiver)
        }
    }

    func openFootprints(tab: GrowthDashboardTab? = nil) {
        closeTopMenus()
        if let tab { growthDashboardTab = tab }
        withAnimation(XiaoyaMotion.panel) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.footprints)
        }
    }

    func openGiftShop(tab: GiftShopTab? = nil) {
        closeTopMenus()
        if let tab { giftShopTab = tab }
        withAnimation(XiaoyaMotion.panel) {
            windowManager.launch(appId: XiaoyaBuiltInAppID.giftShop)
        }
    }

    func openLearningResourcesQuickPaperReading(taskId: String) {
        openLearningResources(initialTab: .today)
        learningResources.openQuickPaperReading(taskId: taskId)
    }

    func openChineseStudyQuickDictation() {
        openChineseStudy()
        chineseStudy.openQuickTodayDictation()
    }

    func openChineseStudyQuickReading(taskId: String) {
        openChineseStudy()
        chineseStudy.openQuickTodayReading(taskId: taskId)
    }

    func openChineseStudyQuickWordEntry() {
        openChineseStudy()
        chineseStudy.openQuickWordEntry()
    }

    private var isShowingPreviewHomeworkTower: Bool {
        canShowHomeworkMotionPreview && (!homeworkMotionPreview.samples.isEmpty || homeworkMotionPreview.pendingUndo != nil || !canUseNativeHomework)
    }

    private var hasVisibleHomeworkTower: Bool {
        if isShowingPreviewHomeworkTower {
            return !homeworkMotionPreview.samples.isEmpty || homeworkMotionPreview.pendingUndo != nil
        }
        if canUseNativeHomework {
            return !homework.paperTasks.isEmpty || homework.pendingUndo != nil
        }
        return false
    }

    func openHomeworkComposer() {
        guard canUseNativeHomework else { return }
        closeTopMenus()
        showHomeworkComposer = true
    }

    /// `true` only when the desktop surface behind overlays is completely covered
    /// (immersive focus, forced rest alarm, a fullscreen app window, or a fullscreen media viewer).
    /// Floating (non-fullscreen) app windows leave desktop widgets such as the clock visible,
    /// so desktop timelines must keep ticking while a window is floating.
    private var isDesktopStageOccluded: Bool {
        if isImmersiveFocusVisible || focusService.isRestAlarmActive {
            return true
        }
        if showLearningResources && (learningResources.fullscreenVideo != nil || learningResources.imageGallery != nil) {
            return true
        }
        if let activeId = windowManager.coordination.activePrimaryAppId,
           windowManager.session(for: activeId)?.isFullscreen == true {
            return true
        }
        return false
    }

    private var isDesktopStageActive: Bool {
        !isDesktopStageOccluded
    }

    private var isDarkGlassMode: Bool {
        viewModel.themePrefs.glassTone == "dark"
    }

    var body: some View {
        ZStack {
            VStack(spacing: 12) {
                topMenuBar
                    .padding(.top, 12)
                    .zIndex(30)

                gridStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.leading, 18)
                    .padding(.trailing, hasVisibleHomeworkTower ? 386 : 18)
                    .animation(XiaoyaMotion.panel, value: hasVisibleHomeworkTower)
                    .clipped()

                bottomDock
                    .padding(.bottom, 14)
                    .zIndex(30)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlayPreferenceValue(DockTooltipTargets.self) { targets in
                dockFloatingOverlay(targets: targets)
            }
            .blur(radius: isImmersiveFocusVisible ? 16 : 0)
            .allowsHitTesting(!isImmersiveFocusVisible)
            .animation(.easeInOut(duration: 0.42), value: isImmersiveFocusVisible)
        .animation(.easeInOut(duration: 0.22), value: focusService.isRestPromptPresented)
        .animation(.easeInOut(duration: 0.22), value: focusService.isRestAlarmActive)

            let isAppOverlayOpen = windowManager.coordination.hasAnyForegroundWindow || homeworkPraise.activeCelebration != nil
            NativeDabingPetOverlay(
                controller: dabingPet,
                isEditingDesktop: viewModel.isEditing,
                isHiddenForLittleForest: showLittleForest,
                isSteppedAsideForApp: isAppOverlayOpen || isImmersiveFocusVisible,
                homeworkAvoidanceRightWidth: hasVisibleHomeworkTower ? 380 : 0,
                accent: effectiveAccent,
                primaryInk: effectivePrimaryInk
            )
            .allowsHitTesting(!showLittleForest && !isAppOverlayOpen && !isImmersiveFocusVisible)
            .zIndex(dabingPet.isTransitioningForest ? 68 : 45)

            if isShowingPreviewHomeworkTower {
                NativeHomeworkMotionPreview(
                    samples: homeworkMotionPreview.samples,
                    latestInsertedID: homeworkMotionPreview.latestInsertedID,
                    pendingUndo: homeworkMotionPreview.pendingUndo,
                    accent: effectiveAccent,
                    ink: effectivePrimaryInk,
                    onComplete: { sample in
                        homeworkMotionPreview.complete(sample)
                        schedulePreviewCommit(sample: sample)
                    },
                    onUndo: {
                        homeworkPreviewUndoTask?.cancel()
                        homeworkPraise.cancelPrewarm()
                        homeworkMotionPreview.undoLastComplete()
                    },
                    onStartFocus: { sample in
                        focusService.start(
                            goal: sample.focusGoalTitle,
                            minutes: sample.estimatedMinutes,
                            mode: .countdown
                        )
                    },
                    onAddHomework: {
                        homeworkMotionPreview.addSample()
                    },
                    onEdit: { sample, newTitle, newSubject, newMinutes in
                        homeworkMotionPreview.update(
                            id: sample.id,
                            title: newTitle,
                            subject: newSubject,
                            estimatedMinutes: newMinutes
                        )
                    }
                )
                .zIndex(46)
            } else if canUseNativeHomework {
                NativeHomeworkMotionPreview(
                    samples: homework.paperTasks,
                    latestInsertedID: homework.latestInsertedID,
                    pendingUndo: homework.pendingUndo,
                    accent: effectiveAccent,
                    ink: effectivePrimaryInk,
                    tensionStatus: homework.tensionStatus,
                    rolloverPrompt: homework.activeRolloverPrompt,
                    lastRollover: homework.undoableRollover,
                    isApplyingRollover: homework.isApplyingRollover,
                    onComplete: { task in
                        homework.scheduleComplete(id: task.id) { error in
                            viewModel.showNotice(error, isError: true)
                        }
                    },
                    onUndo: {
                        homework.undoPendingComplete()
                    },
                    onStartFocus: { task in
                        if task.id.hasPrefix("reading-plan-paper-") {
                            openLearningResourcesQuickPaperReading(taskId: task.id)
                        } else if task.isChineseReading {
                            openChineseStudyQuickReading(taskId: task.id)
                        } else if task.isChineseDictation {
                            openChineseStudyQuickDictation()
                        } else if task.isEnglishStudy {
                            openEnglishStudy(initialScreen: .today)
                            Task { await englishStudy.refreshAll() }
                        } else {
                            focusService.start(
                                goal: task.focusGoalTitle,
                                minutes: task.estimatedMinutes,
                                mode: .countdown,
                                homeworkTaskId: task.id
                            )
                        }
                    },
                    onAddHomework: {
                        openHomeworkComposer()
                    },
                    onDefer: { task in
                        homework.deferToTomorrow(id: task.id) { err in
                            viewModel.showNotice(err, isError: true)
                        }
                    },
                    onEdit: { task, newTitle, newSubject, newMinutes in
                        try await homework.update(
                            id: task.id,
                            title: newTitle,
                            subject: newSubject,
                            estimatedMinutes: newMinutes
                        )
                    },
                    onConfirmRollover: {
                        homework.confirmRolloverShift(
                            onCompleted: {
                                Task { await englishStudy.refreshAll() }
                            },
                            onError: { err in
                                viewModel.showNotice(err, isError: true)
                            }
                        )
                    },
                    onDismissRollover: {
                        homework.dismissRolloverPrompt()
                    },
                    onUndoRollover: {
                        homework.undoRolloverShift(
                            onCompleted: {
                                Task { await englishStudy.refreshAll() }
                            },
                            onError: { err in
                                viewModel.showNotice(err, isError: true)
                            }
                        )
                    }
                )
                .zIndex(46)
            }

            if !isImmersiveFocusVisible {
                FocusCompanionPreviewCard(companion: focusService.companion)
                    .padding(.trailing, 20)
                    .padding(.bottom, 84)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .zIndex(55)
            }

            if isImmersiveFocusVisible {
                NativeImmersiveFocusOverlay(
                    focusService: focusService,
                    dabing: dabingPet,
                    dabingVoice: osKernel.dabingVoice,
                    showHanziHelper: hanziHelperBinding,
                    hanzi: osKernel.hanzi
                )
                .transition(.opacity)
                .zIndex(64)
            }

            if let menu = activeTopMenu {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeTopMenus()
                    }
                    .zIndex(58)

                inWindowTopMenuPanel(menu)
                    .transition(
                        .opacity
                            .combined(with: .scale(scale: 0.95, anchor: .topTrailing))
                            .combined(with: .offset(y: -6))
                    )
                    .zIndex(59)
            }

            if showChineseStudy {
                NativeChineseStudyOverlay(
                    controller: chineseStudy,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.chineseStudy)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showMathStudy {
                NativeMathStudyPlaceholderOverlay(
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onOpenGradingDesk: {
                        onOpenExamCrop()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.mathStudy)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showEnglishStudy {
                NativeEnglishStudyOverlay(
                    controller: englishStudy,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.englishStudy)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showLearningResources {
                NativeLearningResourcesOverlay(
                    controller: learningResources,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onOpenChineseStudy: {
                        openChineseStudy()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.learningResources)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if isExamCropAlive {
                NativeExamCropOverlay(
                    controller: examCropController,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    revealExportsInFinder: revealExamExportsInFinder,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.examCrop)
                        }
                    }
                )
                .opacity(showExamCrop ? 1 : 0)
                .scaleEffect(showExamCrop ? 1 : 0.96)
                .allowsHitTesting(showExamCrop)
                .accessibilityHidden(!showExamCrop)
                .animation(.easeInOut(duration: 0.2), value: showExamCrop)
                .zIndex(showExamCrop ? 67 : 1)
            }

            if showManagedWebApp {
                XiaoyaManagedWebAppOverlay(
                    bridge: webAppBridge,
                    windowManager: windowManager,
                    accent: effectiveAccent
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showCastReceiver {
                NativeCastReceiverView(
                    manager: CastSessionManager.shared,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onSendToExamCrop: { image in
                        onSendCastImageToExamCrop(image)
                    },
                    onClose: {
                        withAnimation(XiaoyaMotion.panel) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.castReceiver)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showFootprints {
                NativeFootprintsOverlay(
                    selectedTab: $growthDashboardTab,
                    store: littleForestStore,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onRequestParentPin: onRequestParentPin,
                    onOpenGiftShop: {
                        openGiftShop()
                    },
                    onOpenLittleForest: {
                        openLittleForest()
                    },
                    onOpenChineseStudy: {
                        openChineseStudy()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.footprints)
                        }
                    }
                )
                .onDisappear { growthDashboardTab = .overview }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showGiftShop {
                NativeGiftShopOverlay(
                    selectedTab: $giftShopTab,
                    store: littleForestStore,
                    dabingPet: dabingPet,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onOpenCardAlbum: {
                        openFootprints(tab: .cards)
                    },
                    onOpenLittleForest: {
                        openLittleForest()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.giftShop)
                        }
                    }
                )
                .onDisappear { giftShopTab = .wishes }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showLittleForest {
                NativeLittleForestOverlay(
                    store: littleForestStore,
                    dabingPet: dabingPet,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onOpenGiftShop: {
                        openGiftShop()
                    },
                    onOpenFootprints: {
                        openFootprints()
                    },
                    onOpenChineseStudy: {
                        openChineseStudy()
                    },
                    onClose: {
                        closeLittleForest()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            if showPraiseArchive {
                HomeworkPraiseArchiveOverlay(
                    praiseService: homeworkPraise,
                    dabingVoice: osKernel.dabingVoice,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onOpenFootprints: {
                        openFootprints(tab: .footprints)
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.praiseArchive)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(67)
            }

            // Utility overlay (问生字 ⌘K / 查单词 ⌘D) intentionally sits above ALL primaryStage windows (zIndex 69 > 67)
            if showHanziHelper && !isImmersiveFocusVisible && !hanziOpenedInImmersive {
                NativeHanziOverlay(
                    controller: osKernel.hanzi,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onClose: {
                        hanziOpenedInImmersive = false
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.hanziHelper)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .zIndex(69)
            }

            if showEnglishWordHelper && !isImmersiveFocusVisible {
                NativeEnglishWordHelperOverlay(
                    controller: osKernel.englishWord,
                    windowManager: windowManager,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            windowManager.close(appId: XiaoyaBuiltInAppID.englishWordHelper)
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .zIndex(69)
            }

            if showFallbackRestPromptOverlay {
                NativeFocusRestPromptOverlay(
                    focusService: focusService,
                    homeworkController: homework,
                    dabingVoice: osKernel.dabingVoice,
                    accent: effectiveAccent,
                    onOpenLittleForest: {
                        openLittleForest()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(68.5)
            }

            if focusService.isRestAlarmActive {
                NativeFocusRestAlarmOverlay(
                    focusService: focusService,
                    dabingVoice: osKernel.dabingVoice,
                    accent: effectiveAccent
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(69.5)
            }

            if let giftCelebration = littleForestStore.activeGiftCelebration {
                GiftCelebrationOverlayView(
                    event: giftCelebration,
                    dabing: dabingPet,
                    accent: effectiveAccent,
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.22)) {
                            littleForestStore.activeGiftCelebration = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(71.5)
            }

            if let cardCelebration = littleForestStore.activeCardIssueCelebration {
                CardIssueCelebrationOverlayView(
                    event: cardCelebration,
                    dabing: dabingPet,
                    accent: effectiveAccent,
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.24)) {
                            littleForestStore.activeCardIssueCelebration = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(71.8)
            }

            if let celebration = homeworkPraise.activeCelebration {
                HomeworkCelebrationOverlayView(
                    state: celebration,
                    dabing: dabingPet,
                    dabingVoice: osKernel.dabingVoice,
                    accent: effectiveAccent,
                    onReplayVoice: {
                        homeworkPraise.replayPraiseVoice(celebration.record.praiseText)
                    },
                    onOpenArchive: {
                        homeworkPraise.dismissCelebration(triggerDabingTreat: false)
                        openFootprints(tab: .footprints)
                    },
                    onOpenLittleForest: {
                        homeworkPraise.dismissCelebration(triggerDabingTreat: false)
                        openLittleForest()
                    },
                    onDismiss: {
                        homeworkPraise.dismissCelebration(triggerDabingTreat: true)
                    }
                )
                .transition(.opacity)
                .zIndex(72)
            }

            if let notice = viewModel.statusNotice {
                VStack {
                    Spacer()
                    Text(notice)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(viewModel.isErrorNotice ? .red : effectivePrimaryInk)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .xiaoyaLiquidGlass(in: Capsule())
                        .padding(.bottom, 92)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeInOut(duration: 0.2), value: viewModel.statusNotice)
                .zIndex(70)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            wallpaperLayer
        )
        .animation(.easeInOut(duration: 0.42), value: isImmersiveFocusVisible)
        .animation(.easeInOut(duration: 0.22), value: focusService.isRestPromptPresented)
        .animation(.easeInOut(duration: 0.22), value: focusService.isRestAlarmActive)
        .clipped()
        .coordinateSpace(name: "desktopRoot")
        .environment(\.xiaoyaGlassTint, effectiveGlassTint)
        .environment(\.xiaoyaDesktopStageActive, isDesktopStageActive)
        .environment(\.xiaoyaWidgetPrimaryInk, effectivePrimaryInk)
        .environment(\.xiaoyaWidgetSecondaryInk, effectiveSecondaryInk)
        .environment(\.xiaoyaWidgetIsDarkGlass, isDarkGlassMode)
        .foregroundStyle(effectivePrimaryInk)
        .tint(effectiveAccent)
        .sheet(isPresented: $showHomeworkComposer) {
            NativeHomeworkComposer(homework: homework)
        }
        .onChange(of: homework.scope) { _, _ in showHomeworkComposer = false }
        .onAppear {
            DabingPetEventBus.shared.attach(dabingPet)
            wireHomeworkAndFocusCallbacks()
        }
        .onDisappear {
            homeworkPreviewUndoTask?.cancel()
            homeworkPraise.cancelPrewarm()
        }
        .onChange(of: isOverlayBlockingCelebration) { _, blocking in
            guard !blocking else { return }
            Task {
                await homeworkPraise.flushPendingCelebrationIfNeeded(isOverlayBlockingDesktop: false)
            }
        }
        .onChange(of: viewModel.layout.widgets) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: viewModel.isEditing) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: hasVisibleHomeworkTower) { _, _ in
            syncEmbeddedSlotsIfNeeded(force: true)
        }
        .onChange(of: viewModel.themePrefs.glassTone) { _, _ in
            syncEmbeddedSlotsIfNeeded(force: true)
        }
        .onChange(of: showLittleForest) { wasOpen, isOpen in
            if wasOpen && !isOpen {
                dabingPet.beginExitLittleForest()
            }
        }
        .onChange(of: homeworkPraise.isArchivePresented) { _, presented in
            if presented && !showPraiseArchive {
                closeTopMenus()
                withAnimation(XiaoyaMotion.panel) {
                    windowManager.launch(appId: XiaoyaBuiltInAppID.praiseArchive)
                }
            } else if !presented && showPraiseArchive {
                windowManager.close(appId: XiaoyaBuiltInAppID.praiseArchive)
            }
        }
        .onChange(of: isImmersiveFocusVisible) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: windowManager.coordination.blocksEmbeddedWebWidgets) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: showHanziHelper) { _, isOpen in
            if isOpen {
                if focusService.isImmersiveActive {
                    hanziOpenedInImmersive = true
                }
            } else {
                hanziOpenedInImmersive = false
            }
        }
        .onChange(of: focusService.isImmersiveActive) { wasActive, isActive in
            if !isActive {
                if wasActive && showHanziHelper {
                    windowManager.close(appId: XiaoyaBuiltInAppID.hanziHelper)
                }
                hanziOpenedInImmersive = false
            }
        }
        .onChange(of: focusService.isImmersivePresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            windowManager.handleSystemEvent(.immersiveFocusEntered)
        }
        .onChange(of: focusService.isRestImmersivePresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            windowManager.handleSystemEvent(.immersiveFocusEntered)
        }
        .onChange(of: focusService.isRestAlarmActive) { _, active in
            guard active else { return }
            closeTopMenus()
        }
        .onChange(of: focusService.isStandbyClockPresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            windowManager.handleSystemEvent(.immersiveFocusEntered)
        }
        .onChange(of: windowManager.coordination.hasForegroundPrimaryWindow) { _, visible in
            if visible {
                focusService.minimizeImmersive()
                focusService.minimizeRestImmersive()
                focusService.dismissStandbyClock()
            }
        }
        .onChange(of: castManager.sessionState.isStreaming) { _, streaming in
            windowManager.setStreamingActive(
                appId: XiaoyaBuiltInAppID.castReceiver,
                isStreaming: streaming
            )
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { break }
                checkAutoStandbyClockIfNeeded()
            }
        }
        .onChange(of: stageFrameInRoot) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: viewModel.syncGeneration) { _, _ in
            syncEmbeddedSlotsIfNeeded(force: true)
        }
        .onChange(of: viewModel.overlayCommand) { _, event in
            guard let command = event?.command else { return }
            switch command {
            case .openHanziHelper:
                openHanziHelper()
            case .toggleHanziHelper:
                toggleHanziHelper()
            case .openEnglishWordHelper:
                openEnglishWordHelper()
            case .toggleEnglishWordHelper:
                toggleEnglishWordHelper()
            case .toggleChineseStudy:
                if showChineseStudy {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        windowManager.close(appId: XiaoyaBuiltInAppID.chineseStudy)
                    }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    openChineseStudy()
                }
            case .toggleCastReceiver:
                if showCastReceiver {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        windowManager.close(appId: XiaoyaBuiltInAppID.castReceiver)
                    }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    openCastReceiver()
                }
            case .toggleFootprints:
                if showFootprints {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        windowManager.close(appId: XiaoyaBuiltInAppID.footprints)
                    }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    openFootprints()
                }
            case .toggleLittleForest:
                if showLittleForest {
                    closeLittleForest()
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    openLittleForest()
                }
            case .openLittleForest:
                if !showLittleForest {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    openLittleForest()
                }
            case .closeLittleForest:
                if showLittleForest {
                    closeLittleForest()
                }
            case .dismissAllOverlays:
                focusService.minimizeImmersive()
                focusService.minimizeRestImmersive()
                focusService.dismissRestPrompt()
                focusService.dismissStandbyClock()
                closeTopMenus()
                homeworkPraise.closeArchive()
                homeworkPraise.dismissCelebration(triggerDabingTreat: false)
                withAnimation(.easeInOut(duration: 0.18)) {
                    windowManager.handleSystemEvent(.immersiveFocusEntered)
                }
            }
        }
        .onChange(of: castManager.airPlayState.isStreaming) { _, isStreaming in
            guard isStreaming else { return }
            focusService.minimizeImmersive()
            focusService.dismissStandbyClock()
            if !showCastReceiver {
                openCastReceiver()
            } else if castManager.selectedSource != .airPlay {
                castManager.selectSource(.airPlay)
            }
        }
    }

    @ViewBuilder
    var wallpaperLayer: some View {
        let hasLocal = viewModel.themePrefs.localWallpaperPath != nil
        let blur = hasLocal ? viewModel.themePrefs.localBlurRadius : (viewModel.layout.wallpaperBackdrop?.blurRadius ?? 0)
        let scrim = hasLocal ? viewModel.themePrefs.localScrimOpacity : (viewModel.layout.wallpaperBackdrop?.scrimOpacity ?? 0.16)
        DesktopWallpaperView(
            customImage: activeCustomWallpaperImage,
            paletteId: palette.id,
            paletteColors: palette.colors,
            blurRadius: blur,
            scrimOpacity: scrim,
            isImmersiveBlurred: isImmersiveFocusVisible
        )
        .equatable()
    }

    private func schedulePreviewCommit(sample: HomeworkMotionPreviewState.Sample) {
        homeworkPreviewUndoTask?.cancel()
        let isLastBlock = homeworkMotionPreview.samples.isEmpty
        var prewarmInput: HomeworkPendingAllClearInput?
        if isLastBlock {
            let today = PlatformHomeworkTask.localDay()
            let summaries = homeworkMotionPreview.completedSamples.map {
                HomeworkCompletedTaskSummary(
                    id: $0.id,
                    subject: $0.subject,
                    title: $0.body,
                    estimatedMinutes: $0.estimatedMinutes,
                    actualMinutes: $0.actualMinutes
                )
            }
            let input = HomeworkPendingAllClearInput(
                day: today,
                tasks: summaries,
                allDoneStars: 2,
                earlyStars: 1,
                bonusStars: 3,
                deadlineTime: "21:00",
                isEarlyFinish: true,
                streakDays: max(1, littleForestStore.snapshot.streakDays),
                isPreview: true
            )
            prewarmInput = input
            homeworkPraise.prewarmRainbowPraise(for: input)
        }

        homeworkPreviewUndoTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: NativeHomeworkController.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            homeworkMotionPreview.dismissUndo(id: sample.id)
            if let prewarmInput, homeworkMotionPreview.samples.isEmpty {
                await homeworkPraise.triggerCelebration(
                    for: prewarmInput,
                    isOverlayBlockingDesktop: isOverlayBlockingCelebration
                )
            } else {
                triggerSingleItemCommittedFeedback(
                    subject: sample.subject,
                    title: sample.body,
                    remainingCount: homeworkMotionPreview.samples.count
                )
            }
        }
    }

    private func wireHomeworkAndFocusCallbacks() {
        focusService.onHomeworkFocusCompleted = { [weak homework] taskId, sessionId, minutes in
            guard let homework else { return }
            Task {
                await homework.recordFocusMinutes(taskId: taskId, sessionId: sessionId, minutes: minutes)
            }
        }
        focusService.onMarkHomeworkCompleted = { [weak homework, weak viewModel] hwId in
            homework?.scheduleComplete(id: hwId) { error in
                viewModel?.showNotice(error, isError: true)
            }
        }
        focusService.isHomeworkTaskPending = { [weak homework] hwId in
            homework?.isTaskPending(id: hwId) ?? false
        }
        homework.onStatusNotice = { [weak viewModel] message in
            viewModel?.showNotice(message)
        }
        homework.onLastItemPendingScheduled = { [weak littleForestStore, weak homeworkPraise] completedTasks, summary in
            guard let homeworkPraise else { return }
            let today = PlatformHomeworkTask.localDay()
            let deadline = summary?.deadlineTime ?? "21:00"
            let early = Self.isCurrentTimeBeforeDeadline(deadline)
            let allDoneStars = max(0, summary?.dailyBonusStars ?? 0)
            let earlyStars = early ? max(0, summary?.earlyBonusStars ?? 0) : 0
            let input = HomeworkPendingAllClearInput(
                day: today,
                tasks: completedTasks,
                allDoneStars: allDoneStars,
                earlyStars: earlyStars,
                bonusStars: allDoneStars + earlyStars,
                deadlineTime: deadline,
                isEarlyFinish: early,
                streakDays: littleForestStore?.snapshot.streakDays ?? 0,
                isPreview: false
            )
            homeworkPraise.prewarmRainbowPraise(for: input)
        }
        homework.onPendingCompletionUndone = { [weak homeworkPraise] in
            homeworkPraise?.cancelPrewarm()
        }
        homework.onItemCommitted = { task, remainingCount in
            triggerSingleItemCommittedFeedback(
                subject: task.subject,
                title: task.title,
                remainingCount: remainingCount
            )
        }
        homework.onAllClearedCommitted = { [weak littleForestStore, weak homeworkPraise] completedTasks, bonus, summary in
            guard let homeworkPraise else { return }
            let today = PlatformHomeworkTask.localDay()
            let deadline = bonus?.deadlineTime ?? summary?.deadlineTime ?? "21:00"
            let allDoneStars = bonus?.allDoneStars ?? 0
            let earlyStars = bonus?.earlyStars ?? 0
            let totalStars = bonus?.totalBonusStars ?? (allDoneStars + earlyStars)
            let input = HomeworkPendingAllClearInput(
                day: today,
                tasks: completedTasks,
                allDoneStars: allDoneStars,
                earlyStars: earlyStars,
                bonusStars: totalStars,
                deadlineTime: deadline,
                isEarlyFinish: earlyStars > 0 || Self.isCurrentTimeBeforeDeadline(deadline),
                streakDays: littleForestStore?.snapshot.streakDays ?? 0,
                isPreview: false
            )
            Task { @MainActor in
                await homeworkPraise.triggerCelebration(
                    for: input,
                    isOverlayBlockingDesktop: isOverlayBlockingCelebration
                )
            }
        }
        homework.onExternalAllCleared = { [weak littleForestStore, weak homeworkPraise] completedTasks, summary in
            guard let homeworkPraise else { return }
            let today = PlatformHomeworkTask.localDay()
            let deadline = summary?.deadlineTime ?? "21:00"
            let allDoneStars = (summary?.dailyBonusGranted == true) ? max(0, summary?.dailyBonusStars ?? 0) : 0
            let earlyStars = (summary?.earlyBonusGranted == true) ? max(0, summary?.earlyBonusStars ?? 0) : 0
            let input = HomeworkPendingAllClearInput(
                day: today,
                tasks: completedTasks,
                allDoneStars: allDoneStars,
                earlyStars: earlyStars,
                bonusStars: allDoneStars + earlyStars,
                deadlineTime: deadline,
                isEarlyFinish: earlyStars > 0 || Self.isCurrentTimeBeforeDeadline(deadline),
                streakDays: littleForestStore?.snapshot.streakDays ?? 0,
                isPreview: false
            )
            Task { @MainActor in
                await homeworkPraise.triggerCelebration(
                    for: input,
                    isOverlayBlockingDesktop: isOverlayBlockingCelebration
                )
            }
        }
        homework.onUrgentTensionAlert = { [weak viewModel, weak focusService, weak osKernel] message in
            guard let focusService, let osKernel else { return false }
            let isFocusBusy = focusService.screen == .active || focusService.screen == .review
            let voice = osKernel.dabingVoice
            let isVoiceBusy = voice.state.isBusy
                || voice.isFollowUpListeningOrRecognizing
                || voice.followUpState == .awaitingSpeechEnd
            guard !isFocusBusy, !isVoiceBusy else {
                return false
            }
            viewModel?.showNotice(message)
            voice.speakProactive(
                message,
                emotion: .encourage,
                cacheable: true,
                showBubble: true,
                bubbleDuration: 6.0
            )
            return true
        }
    }

    private func triggerSingleItemCommittedFeedback(subject: String, title: String, remainingCount: Int) {
        singleItemPraiseSeed &+= 1
        let line = HomeworkPraiseCatalog.singleItemShortPraise(
            subject: subject,
            title: title,
            remainingCount: remainingCount,
            variantSeed: singleItemPraiseSeed
        )
        let bubbleLine = remainingCount > 0 ? line : "太棒啦，最后一项也搞定啦！"
        DabingPetEventBus.shared.emit(
            PetCompanionEvent(
                sourceAppId: "native.homework",
                event: .taskCompleted,
                message: bubbleLine,
                rewardXp: 4,
                priority: .normal
            )
        )
        if remainingCount > 0 {
            viewModel.showNotice("完成「\(title)」· 还剩 \(remainingCount) 项解锁今日终极惊喜")
        }
        guard focusService.screen != .active,
              !Self.isDabingVoiceListening(osKernel.dabingVoice) else { return }
        osKernel.dabingVoice.speakProactive(
            bubbleLine,
            emotion: .happy,
            cacheable: false,
            showBubble: false
        )
    }

    private static func isCurrentTimeBeforeDeadline(_ deadlineHHMM: String) -> Bool {
        let parts = deadlineHHMM.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]) else {
            return false
        }
        let cal = Calendar.current
        let now = Date()
        let nowMinutes = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        return nowMinutes <= h * 60 + m
    }

    private static func isDabingVoiceListening(_ voice: DabingVoiceController) -> Bool {
        voice.state == .preparing
            || voice.state == .listening
            || voice.state == .transcribing
            || voice.isFollowUpListeningOrRecognizing
            || voice.followUpState == .awaitingSpeechEnd
    }

    private func checkAutoStandbyClockIfNeeded() {
        guard focusService.standbyAutoEnabled,
              focusService.screen != .active,
              focusService.screen != .resting,
              focusService.screen != .restComplete,
              !focusService.isRestPromptPresented,
              !focusService.isStandbyClockPresented,
              NSApp.isActive,
              !viewModel.isEditing,
              !windowManager.coordination.hasAnyForegroundWindow,
              homeworkPraise.activeCelebration == nil,
              activeTopMenu == nil,
              !castManager.isAnyCastStreaming else {
            return
        }
        let threshold = Double(max(1, focusService.standbyIdleMinutes)) * 60.0
        guard Date().timeIntervalSince(focusService.standbyDismissedAt) >= threshold else {
            return
        }
        // Core Graphics defines kCGAnyInputEventType as all bits set in the event type.
        guard let anyInputEvent = CGEventType(rawValue: UInt32.max) else { return }
        let idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInputEvent)
        if idleSeconds >= threshold {
            focusService.presentStandbyClock()
        }
    }
}

private struct DesktopWallpaperView: View, Equatable {
    let customImage: NSImage?
    let paletteId: String
    let paletteColors: [Color]
    let blurRadius: Double
    let scrimOpacity: Double
    let isImmersiveBlurred: Bool

    nonisolated static func == (lhs: DesktopWallpaperView, rhs: DesktopWallpaperView) -> Bool {
        lhs.customImage === rhs.customImage
            && lhs.paletteId == rhs.paletteId
            && lhs.blurRadius == rhs.blurRadius
            && lhs.scrimOpacity == rhs.scrimOpacity
            && lhs.isImmersiveBlurred == rhs.isImmersiveBlurred
    }

    var body: some View {
        GeometryReader { proxy in
            if let customImage {
                Image(nsImage: customImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .blur(radius: CGFloat(blurRadius))
                    .overlay(
                        Color.black.opacity(scrimOpacity)
                    )
            } else {
                MeshGradient(
                    width: 3,
                    height: 3,
                    points: [
                        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
                        [0.0, 0.5], [0.52, 0.48], [1.0, 0.5],
                        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
                    ],
                    colors: paletteColors
                )
                .animation(.easeInOut(duration: 0.45), value: paletteId)
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .blur(radius: isImmersiveBlurred ? 16 : 0)
        .animation(.easeInOut(duration: 0.42), value: isImmersiveBlurred)
        .ignoresSafeArea()
    }
}
