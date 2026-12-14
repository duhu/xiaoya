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
private final class HomeworkCompletionVoiceBox {
    var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
        task = nil
    }
}

@MainActor
struct LiquidGlassDesktopPrototypeView: View {
    @ObservedObject var viewModel: NativeDesktopViewModel
    @ObservedObject var nativeDock: NativeDockApplications
    @ObservedObject var updateController: LauncherUpdateController
    @ObservedObject var homework: NativeHomeworkController
    @ObservedObject var chineseStudy: ChineseStudyController
    @ObservedObject var learningResources: LearningResourcesController
    @ObservedObject var examCropTool: ExamCropTool
    let allowsHomeworkMotionPreview: Bool
    let onOpenApp: (String, String?) -> Void
    let onOpenParent: () -> Void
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
    @ObservedObject var castManager = CastSessionManager.shared
    var dabingPet: DabingCompanionService { osKernel.dabing }

    var isImmersiveFocusVisible: Bool {
        focusService.isDarkStagePresented
            && !viewModel.isForegroundAppWindowVisible
            && !showCastReceiver
            && !showLittleForest
            && !showFootprints
            && !showChineseStudy
            && !showLearningResources
    }
    enum ControlCenterPage { case main, wallpaper, addWidget }
    enum TopBarMenuKind: Equatable { case learningTools, growthSpace, controlCenter, addWidget }

    @State var showLittleForest = false
    @State var showFootprints = false
    @State var growthDashboardTab: GrowthDashboardTab = .overview
    @State var showHanziHelper = false
    @State var hanziOpenedInImmersive = false
    @State var showChineseStudy = false
    @State var showLearningResources = false
    @State var showCastReceiver = false
    @State var homeworkMotionPreview = HomeworkMotionPreviewState()
    @State var homeworkPreviewUndoTask: Task<Void, Never>?
    @State private var homeworkCompletionVoiceBox = HomeworkCompletionVoiceBox()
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
        !viewModel.isEditing && !viewModel.isForegroundAppWindowVisible
            && !showHanziHelper && !showChineseStudy && !showLearningResources && !showLittleForest && !showFootprints && !showCastReceiver
            && !isImmersiveFocusVisible
            && !showFallbackRestPromptOverlay
            && !focusService.isRestAlarmActive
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
        if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
        if showFootprints { withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false } }
        if showCastReceiver { withAnimation(.easeInOut(duration: 0.18)) { showCastReceiver = false } }
        if showLearningResources {
            learningResources.cleanupOnClose()
            withAnimation(.easeInOut(duration: 0.18)) { showLearningResources = false }
        }
        if showLittleForest { closeLittleForest() }
        withAnimation(.easeOut(duration: 0.24)) { showChineseStudy = true }
    }

    func openLearningResources(initialTab: LearningResourcesTab = .library) {
        closeTopMenus()
        dockQuickMenuCloseTask?.cancel()
        hoveredDockQuickMenuId = nil
        hoveredDockAppId = nil
        if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
        if showFootprints { withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false } }
        if showCastReceiver { withAnimation(.easeInOut(duration: 0.18)) { showCastReceiver = false } }
        if showChineseStudy { withAnimation(.easeInOut(duration: 0.18)) { showChineseStudy = false } }
        if showLittleForest { closeLittleForest() }
        learningResources.activeTab = initialTab
        withAnimation(.easeOut(duration: 0.24)) { showLearningResources = true }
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

    var body: some View {
        ZStack {
            VStack(spacing: 12) {
                topMenuBar
                    .padding(.top, 12)
                    .zIndex(30)

                gridStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 18)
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

            let isAppOverlayOpen = showHanziHelper || showChineseStudy || showFootprints || showCastReceiver || viewModel.isForegroundAppWindowVisible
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
                        schedulePreviewUndoDismiss(id: sample.id)
                    },
                    onUndo: {
                        homeworkCompletionVoiceBox.cancel()
                        homeworkPreviewUndoTask?.cancel()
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
                    onItemCompletedVoice: { _, isLastBlock in
                        triggerHomeworkCompletionVoice(isLastBlock: isLastBlock)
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
                    onComplete: { task in
                        homework.scheduleComplete(id: task.id) { error in
                            viewModel.showNotice(error, isError: true)
                        }
                    },
                    onUndo: {
                        homeworkCompletionVoiceBox.cancel()
                        homework.undoPendingComplete()
                    },
                    onStartFocus: { task in
                        if task.id.hasPrefix("reading-plan-paper-") {
                            openLearningResourcesQuickPaperReading(taskId: task.id)
                        } else if task.isChineseReading {
                            openChineseStudyQuickReading(taskId: task.id)
                        } else if task.isChineseDictation {
                            openChineseStudyQuickDictation()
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
                    onItemCompletedVoice: { _, isLastBlock in
                        triggerHomeworkCompletionVoice(isLastBlock: isLastBlock)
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
                    showHanziHelper: $showHanziHelper,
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

            if showHanziHelper && !isImmersiveFocusVisible && !hanziOpenedInImmersive && !viewModel.isForegroundAppWindowVisible {
                NativeHanziOverlay(
                    controller: osKernel.hanzi,
                    accent: effectiveAccent,
                    onClose: {
                        hanziOpenedInImmersive = false
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showHanziHelper = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(66)
            }

            if showChineseStudy {
                NativeChineseStudyOverlay(
                    controller: chineseStudy,
                    accent: effectiveAccent,
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showChineseStudy = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(67)
            }

            if showLearningResources {
                NativeLearningResourcesOverlay(
                    controller: learningResources,
                    accent: effectiveAccent,
                    onOpenChineseStudy: {
                        openChineseStudy()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showLearningResources = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(68)
            }

            if showCastReceiver {
                NativeCastReceiverView(
                    manager: CastSessionManager.shared,
                    accent: effectiveAccent,
                    onSendToExamCrop: { image in
                        onSendCastImageToExamCrop(image)
                    },
                    onClose: {
                        withAnimation(XiaoyaMotion.panel) {
                            showCastReceiver = false
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                .zIndex(69)
            }

            if showFootprints {
                NativeFootprintsOverlay(
                    selectedTab: $growthDashboardTab,
                    store: littleForestStore,
                    accent: effectiveAccent,
                    onOpenLittleForest: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showFootprints = false
                        }
                        openLittleForest()
                    },
                    onOpenChineseStudy: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showFootprints = false
                        }
                        openChineseStudy()
                    },
                    onClose: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showFootprints = false
                        }
                    }
                )
                .onDisappear { growthDashboardTab = .overview }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(65)
            }

            if showLittleForest {
                NativeLittleForestOverlay(
                    store: littleForestStore,
                    dabingPet: dabingPet,
                    accent: effectiveAccent,
                    onOpenFootprints: {
                        closeLittleForest()
                        withAnimation(.easeOut(duration: 0.24)) {
                            showFootprints = true
                        }
                    },
                    onOpenChineseStudy: {
                        closeLittleForest()
                        openChineseStudy()
                    },
                    onClose: {
                        closeLittleForest()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(65)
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
        .foregroundStyle(effectivePrimaryInk)
        .tint(effectiveAccent)
        .onChange(of: effectiveAccent.xiaoyaHexString, initial: true) { _, hex in
            examCropTool.bankAccentHex = hex
        }
        .sheet(isPresented: $showHomeworkComposer) {
            NativeHomeworkComposer(homework: homework)
        }
        .onChange(of: homework.scope) { _, _ in showHomeworkComposer = false }
        .onAppear {
            DabingPetEventBus.shared.attach(dabingPet)
            wireHomeworkAndFocusCallbacks()
        }
        .onDisappear {
            homeworkCompletionVoiceBox.cancel()
        }
        .onChange(of: viewModel.layout.widgets) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: viewModel.isEditing) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: showCastReceiver) { _, _ in
            syncEmbeddedSlotsIfNeeded()
        }
        .onChange(of: isImmersiveFocusVisible) { _, _ in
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
                    showHanziHelper = false
                }
                hanziOpenedInImmersive = false
            }
        }
        .onChange(of: focusService.isImmersivePresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            if showLittleForest { closeLittleForest() }
            showHanziHelper = false
            showChineseStudy = false
            showFootprints = false
            showCastReceiver = false
        }
        .onChange(of: focusService.isRestImmersivePresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            if showLittleForest { closeLittleForest() }
            showHanziHelper = false
            showChineseStudy = false
            showFootprints = false
            showCastReceiver = false
        }
        .onChange(of: focusService.isRestAlarmActive) { _, active in
            guard active else { return }
            closeTopMenus()
        }
        .onChange(of: focusService.isStandbyClockPresented) { _, presented in
            guard presented else { return }
            closeTopMenus()
            if showLittleForest { closeLittleForest() }
            showHanziHelper = false
            showChineseStudy = false
            showFootprints = false
            showCastReceiver = false
        }
        .onChange(of: viewModel.isForegroundAppWindowVisible) { _, visible in
            if visible {
                focusService.minimizeImmersive()
                focusService.minimizeRestImmersive()
                focusService.dismissStandbyClock()
            }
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
            case .toggleChineseStudy:
                if showChineseStudy {
                    withAnimation(.easeInOut(duration: 0.2)) { showChineseStudy = false }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    if showLittleForest { closeLittleForest() }
                    showHanziHelper = false
                    showFootprints = false
                    showCastReceiver = false
                    withAnimation(.easeOut(duration: 0.24)) { showChineseStudy = true }
                }
            case .toggleCastReceiver:
                if showCastReceiver {
                    withAnimation(.easeInOut(duration: 0.2)) { showCastReceiver = false }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    if showLittleForest { closeLittleForest() }
                    showHanziHelper = false
                    showChineseStudy = false
                    showFootprints = false
                    withAnimation(.easeOut(duration: 0.24)) { showCastReceiver = true }
                }
            case .toggleFootprints:
                if showFootprints {
                    withAnimation(.easeInOut(duration: 0.2)) { showFootprints = false }
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    if showLittleForest { closeLittleForest() }
                    showHanziHelper = false
                    showChineseStudy = false
                    showCastReceiver = false
                    withAnimation(.easeOut(duration: 0.24)) { showFootprints = true }
                }
            case .toggleLittleForest:
                if showLittleForest {
                    closeLittleForest()
                } else {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    showHanziHelper = false
                    showChineseStudy = false
                    showFootprints = false
                    showCastReceiver = false
                    openLittleForest()
                }
            case .openLittleForest:
                if !showLittleForest {
                    focusService.minimizeImmersive()
                    focusService.minimizeRestImmersive()
                    focusService.dismissStandbyClock()
                    closeTopMenus()
                    showHanziHelper = false
                    showChineseStudy = false
                    showFootprints = false
                    showCastReceiver = false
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
                if showLittleForest { closeLittleForest() }
                withAnimation(.easeInOut(duration: 0.18)) {
                    showHanziHelper = false
                    showChineseStudy = false
                    showFootprints = false
                    showCastReceiver = false
                }
            }
        }
        .onChange(of: castManager.airPlayState.isStreaming) { _, isStreaming in
            guard isStreaming else { return }
            focusService.minimizeImmersive()
            focusService.dismissStandbyClock()
            if !showCastReceiver {
                closeTopMenus()
                if showHanziHelper { withAnimation(.easeInOut(duration: 0.18)) { showHanziHelper = false } }
                if showChineseStudy { withAnimation(.easeInOut(duration: 0.18)) { showChineseStudy = false } }
                if showFootprints { withAnimation(.easeInOut(duration: 0.18)) { showFootprints = false } }
                if showLittleForest { closeLittleForest() }
                withAnimation(XiaoyaMotion.panel) {
                    showCastReceiver = true
                }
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

    private func schedulePreviewUndoDismiss(id: String) {
        homeworkPreviewUndoTask?.cancel()
        homeworkPreviewUndoTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            homeworkMotionPreview.dismissUndo(id: id)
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
        homework.onItemCompletedBonus = { [weak viewModel, weak focusService, weak osKernel, weak voiceBox = homeworkCompletionVoiceBox] bonus in
            voiceBox?.cancel()
            let message: String
            if bonus.earlyStars > 0 && bonus.allDoneStars > 0 {
                message = "太棒啦！今日作业在 \(bonus.deadlineTime) 前全部完成，额外奖励 \(bonus.totalBonusStars) 颗星星！"
            } else {
                message = "太棒啦！今日作业全部完成，额外奖励 \(bonus.totalBonusStars) 颗星星！"
            }
            viewModel?.showNotice(message)
            if let focusService,
               let osKernel,
               focusService.screen != .active,
               !Self.isDabingVoiceListening(osKernel.dabingVoice) {
                osKernel.dabingVoice.speakProactive(
                    message,
                    emotion: .happy,
                    cacheable: false,
                    showBubble: true,
                    bubbleDuration: 6.0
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

    private static func isDabingVoiceListening(_ voice: DabingVoiceController) -> Bool {
        voice.state == .preparing
            || voice.state == .listening
            || voice.state == .transcribing
            || voice.isFollowUpListeningOrRecognizing
            || voice.followUpState == .awaitingSpeechEnd
    }

    private func triggerHomeworkCompletionVoice(isLastBlock: Bool) {
        homeworkCompletionVoiceBox.cancel()
        guard focusService.screen != .active,
              !Self.isDabingVoiceListening(osKernel.dabingVoice) else { return }
        let delayMs = isLastBlock ? 450 : 220
        let speechText = isLastBlock ? "太棒了，今天的作业全部完成啦！" : "恭喜你又完成一项！"
        homeworkCompletionVoiceBox.task = Task { @MainActor [weak focusService, weak osKernel, weak voiceBox = homeworkCompletionVoiceBox] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled,
                  let focusService,
                  let osKernel,
                  focusService.screen != .active,
                  !Self.isDabingVoiceListening(osKernel.dabingVoice) else { return }
            osKernel.dabingVoice.speakProactive(
                speechText,
                emotion: .happy,
                cacheable: true,
                showBubble: false
            )
            voiceBox?.task = nil
        }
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
              !viewModel.isForegroundAppWindowVisible,
              !showCastReceiver,
              !showLittleForest,
              !showFootprints,
              !showHanziHelper,
              !showChineseStudy,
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
