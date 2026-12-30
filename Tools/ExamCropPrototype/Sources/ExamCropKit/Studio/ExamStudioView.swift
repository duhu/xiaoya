import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaAI

/// Product-grade Xiaoya Workbench (`小芽作业台`):
/// - Single airy 54pt Morning-Paper top bar with ONLY 2 primary modes (`伴读答疑` | `作业批改`)
/// - Reusable Left Immersive Desk Stage (`20pt` rounded forest-charcoal mat + Liquid Glass floating HUD)
/// - Focused Right Warm-Paper Card (Socratic Companion Tutor OR Homework Cutting & Grading)
/// - Question Bank silently auto-synced in background & accessible discreetly from Settings menu
public struct ExamStudioView: View {
    private static let closeChannel = Notification.Name(
        ProcessInfo.processInfo.environment["XIAOYA_EXAM_CLOSE_CHANNEL"] ?? UUID().uuidString
    )
    private let initialFile: URL?
    private let revealExportsInFinder: Bool
    private let embeddedInHostShell: Bool
    private let hostAccent: Color?
    private let hostModeBinding: Binding<ExamStudioRightMode>?
    private let hostBankSheetBinding: Binding<Bool>?
    private let hostSettingsSheetBinding: Binding<Bool>?
    private let onHostClose: (() -> Void)?

    @StateObject private var camera = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()
    @StateObject private var coordinator = ExamStudioCoordinator()
    @StateObject private var companion = ExamCompanionController()
    @StateObject private var stageViewport = ExamStudioStageViewportController()

    @State private var workspaceMode: ExamStudioRightMode = .companionTutor
    @State private var showBankSheet = false
    @State private var bankSession = ExamBankSession()
    @State private var studioSize = CGSize(width: 1360, height: 820)
    @State private var showConfigPopover = false
    @State private var showPrintPreview = false
    @State private var isPickingFiles = false
    @State private var keyMonitor: Any?
    @State private var remoteCaptureForceFlag = false
    @State private var remoteCaptureTimeoutTask: Task<Void, Never>?
    @State private var deferredHardwareStartTask: Task<Void, Never>?

    public init(
        initialFile: URL? = nil,
        revealExportsInFinder: Bool = true,
        embeddedInHostShell: Bool = false,
        hostAccent: Color? = nil,
        hostModeBinding: Binding<ExamStudioRightMode>? = nil,
        hostBankSheetBinding: Binding<Bool>? = nil,
        hostSettingsSheetBinding: Binding<Bool>? = nil,
        onHostClose: (() -> Void)? = nil
    ) {
        self.initialFile = initialFile
        self.revealExportsInFinder = revealExportsInFinder
        self.embeddedInHostShell = embeddedInHostShell
        self.hostAccent = hostAccent
        self.hostModeBinding = hostModeBinding
        self.hostBankSheetBinding = hostBankSheetBinding
        self.hostSettingsSheetBinding = hostSettingsSheetBinding
        self.onHostClose = onHostClose
    }

    private var shouldShowTopBar: Bool {
        if !embeddedInHostShell { return true }
        if workspaceMode == .cutAndGrade { return true }
        return companion.activeAnchor != nil
            || !companion.turns.isEmpty
            || companion.activeQuestionContext != nil
    }

    public var body: some View {
        ZStack {
            XiaoyaStudioPalette.canvasBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if shouldShowTopBar {
                    unifiedTopBar
                }

                // Floating dual-card workbench on warm morning-paper canvas
                GeometryReader { geo in
                    let spacing: CGFloat = 14
                    let padH: CGFloat = 14
                    let padTop: CGFloat = shouldShowTopBar ? (embeddedInHostShell ? 2 : 4) : 12
                    let padBottom: CGFloat = 8
                    let availW = max(320, geo.size.width - padH * 2 - spacing)
                    let leftW = max(300, min(availW * 0.55, availW - 360))
                    let cardH = max(200, geo.size.height - padTop - padBottom)

                    HStack(alignment: .top, spacing: spacing) {
                        ExamStudioStageView(
                            camera: camera,
                            castSession: castSession,
                            coordinator: coordinator,
                            viewport: stageViewport,
                            isCompanionMode: workspaceMode == .companionTutor,
                            companionAnchorRect: companion.activeAnchor?.normalizedRect,
                            onCompanionRegionSelected: { normRect, image, sourceDesc in
                                if companion.lockRegion(normalizedRect: normRect, fullImage: image, sourceDescription: sourceDesc) {
                                    coordinator.statusMessage = "已选中桌面区域，可以直接问小芽或复制红框图"
                                }
                            },
                            onCompanionAskNow: {
                                companion.sendQuestion(
                                    text: "这道题我该怎么下手思考？",
                                    scenario: .questionTutor(stage: .understand, context: companion.activeQuestionContext),
                                    freshImageForCheck: nil,
                                    apiKey: coordinator.volcConfig.apiKey,
                                    onUsage: recordCompanionUsage,
                                    onStatusMessage: { coordinator.statusMessage = $0 }
                                )
                            },
                            onCompanionCopyAnnotated: {
                                if companion.copyAnchorImageToClipboard() {
                                    coordinator.statusMessage = "已复制带红框高清图，可直接 ⌘V 粘贴到其他应用"
                                }
                            },
                            onCompanionClearSelection: {
                                companion.clearAnchor()
                                coordinator.statusMessage = "已清除选区"
                            },
                            onOpenFilePicker: { isPickingFiles = true },
                            onPasteFromClipboard: { pasteFromClipboard() },
                            onTriggerCapture: { force in triggerCameraCapture(force: force) }
                        )
                        .frame(width: leftW, height: cardH)

                        Group {
                            if workspaceMode == .companionTutor {
                                ExamCompanionView(
                                    companion: companion,
                                    isLiveCameraAvailable: camera.isRunning,
                                    isLiveStageActive: camera.isRunning && coordinator.stageMode == .liveCamera,
                                    isAPIKeyReady: companion.isReadyToChat(fallbackAPIKey: coordinator.volcConfig.apiKey),
                                    apiKeyProvider: { coordinator.volcConfig.apiKey },
                                    freshFrameProvider: {
                                        if case .inspectSheet(let sid) = coordinator.stageMode,
                                           let sheet = coordinator.sheets.first(where: { $0.id == sid }) {
                                            return sheet.page.image
                                        }
                                        return camera.latestUprightFrameForCompanion()
                                    },
                                    liveCameraFrameProvider: {
                                        camera.latestUprightFrameForCompanion()
                                    },
                                    onOpenConfig: { showConfigPopover = true },
                                    onUsage: recordCompanionUsage,
                                    onStatusMessage: { coordinator.statusMessage = $0 }
                                )
                                .transition(.opacity)
                            } else {
                                ExamStudioInspectorView(
                                    coordinator: coordinator,
                                    onOpenPrintPreview: { showPrintPreview = true },
                                    onAskCompanionForQuestion: { sheet, question, passage in
                                        startGuidedCompanion(sheet: sheet, question: question, passage: passage)
                                    }
                                )
                                .transition(.opacity)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: cardH)
                        .xiaoyaStudioCard(cornerRadius: 20)
                    }
                    .padding(.horizontal, padH)
                    .padding(.top, padTop)
                    .padding(.bottom, padBottom)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .animation(XiaoyaStudioMotion.panel, value: workspaceMode)
                }
                .clipped()

                understatedFooterStrip
            }
        }
        .frame(minWidth: embeddedInHostShell ? 720 : 1080, minHeight: embeddedInHostShell ? 520 : 700)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { studioSize = $0 }
        .task {
            if coordinator.platformModels.isEmpty && coordinator.isPlatformVisionAvailable {
                await coordinator.refreshPlatformModels()
            }
        }
        .onAppear {
            coordinator.deferAutoProcessing = (workspaceMode == .companionTutor)
            coordinator.refreshBankStats()
            castSession.onPhotoCaptured = { data, name in
                coordinator.enqueueImageData(
                    data,
                    title: name.isEmpty ? "手机拍卷" : name,
                    sourceLabel: "手机扫码",
                    keepLiveCameraStage: workspaceMode == .cutAndGrade && coordinator.stageMode == .liveCamera
                )
            }
            castSession.onUSBDeskLiveFrame = { cgImage, deviceName, resolution in
                let wasUsingUSB = camera.isUsingUSBAndroidDesk
                camera.receiveUSBAndroidLiveFrame(cgImage, deviceName: deviceName, resolution: resolution)
                if !wasUsingUSB && coordinator.stageMode == .phoneCast {
                    coordinator.stageMode = .liveCamera
                }
            }
            castSession.onUSBDeskHighResCaptured = { data, deviceName in
                handleUSBHighResCapture(data: data, deviceName: deviceName)
            }
            castSession.onUSBDeskDisconnected = {
                remoteCaptureTimeoutTask?.cancel()
                remoteCaptureTimeoutTask = nil
                camera.disconnectUSBAndroidDesk()
                coordinator.statusMessage = "Android USB 机位已断开"
            }
            castSession.configureRelay(
                ExamCastRelayConfiguration.fromEnvironment(
                    XiaoyaAIHelperEnvironment.effectiveEnvironment(),
                    title: "小芽作业台"
                )
            )
            if let hostAccent {
                bankSession.accent = hostAccent
            }
            if let boundMode = hostModeBinding?.wrappedValue {
                workspaceMode = boundMode
            }
            if let boundBank = hostBankSheetBinding?.wrappedValue {
                showBankSheet = boundBank
            }
            if let boundSettings = hostSettingsSheetBinding?.wrappedValue {
                showConfigPopover = boundSettings
            }
            drainExternalInbox()
            if let initialFile {
                workspaceMode = .cutAndGrade
                hostModeBinding?.wrappedValue = .cutAndGrade
                coordinator.deferAutoProcessing = false
                coordinator.enqueueFileURLs([initialFile])
            }
            installKeyboardTriggerMonitor()
            scheduleHardwareStartup()
        }
        .onChange(of: hostAccent) { _, nextAccent in
            if let nextAccent {
                bankSession.accent = nextAccent
            }
        }
        .onChange(of: hostModeBinding?.wrappedValue) { _, nextBoundMode in
            if let nextBoundMode, nextBoundMode != workspaceMode {
                workspaceMode = nextBoundMode
            }
        }
        .onChange(of: hostBankSheetBinding?.wrappedValue) { _, nextBoundBank in
            if let nextBoundBank, nextBoundBank != showBankSheet {
                showBankSheet = nextBoundBank
            }
        }
        .onChange(of: showBankSheet) { _, isShown in
            if let binding = hostBankSheetBinding, binding.wrappedValue != isShown {
                binding.wrappedValue = isShown
            }
        }
        .onChange(of: hostSettingsSheetBinding?.wrappedValue) { _, nextBoundSettings in
            if let nextBoundSettings, nextBoundSettings != showConfigPopover {
                showConfigPopover = nextBoundSettings
            }
        }
        .onChange(of: showConfigPopover) { _, isShown in
            if let binding = hostSettingsSheetBinding, binding.wrappedValue != isShown {
                binding.wrappedValue = isShown
            }
        }
        .onChange(of: workspaceMode) { _, nextMode in
            if let binding = hostModeBinding, binding.wrappedValue != nextMode {
                binding.wrappedValue = nextMode
            }
            coordinator.deferAutoProcessing = (nextMode == .companionTutor)
            if nextMode == .cutAndGrade {
                coordinator.processDeferredSheetsIfNeeded()
            }
        }
        .onChange(of: camera.isUsingUSBAndroidDesk) { _, usingUSB in
            if !usingUSB {
                castSession.resetUSBDeskRemoteControls()
            }
        }
        .onDisappear {
            suspendAllHardware()
        }
        .modifier(ExamStudioNotificationBridge(
            embeddedInHostShell: embeddedInHostShell,
            closeChannel: Self.closeChannel,
            onSuspendHardware: suspendAllHardware,
            onResumeFromBackground: resumeHardwareFromBackground,
            onTerminateResources: {
                suspendAllHardware()
                companion.resetSession()
                showBankSheet = false
                showPrintPreview = false
            },
            onLocalPTTDown: handleHardwareVoicePTTDown,
            onLocalPTTUp: handleHardwareVoicePTTUp,
            onLocalPTTCancel: handleHardwareVoicePTTCancel,
            onExternalFiles: drainExternalInbox,
            onRequestClose: requestClose,
            onAccentHexChanged: { hex in
                bankSession.accent = ExamBankAppearance.color(from: hex)
            }
        ))
        .fileImporter(
            isPresented: $isPickingFiles,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                coordinator.enqueueFileURLs(urls)
            }
        }
        .sheet(isPresented: Binding(
            get: { embeddedInHostShell && showConfigPopover },
            set: { if embeddedInHostShell { showConfigPopover = $0 } }
        )) {
            VStack(spacing: 0) {
                serviceConfigPopover
            }
            .background(XiaoyaStudioPalette.canvasBackground)
        }
        .sheet(isPresented: $showPrintPreview) {
            ExamWorksheetPreviewSheet(
                sheets: coordinator.buildExportSheetInputs(),
                defaultTitle: coordinator.activeSheet?.title ?? "错题重做练习卷",
                revealExportsInFinder: revealExportsInFinder,
                onExportComplete: { msg in
                    coordinator.statusMessage = msg
                },
                onDismiss: {
                    showPrintPreview = false
                }
            )
        }
        .sheet(isPresented: $showBankSheet, onDismiss: {
            if bankSession.consumeExitRequest() {
                if embeddedInHostShell {
                    onHostClose?()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }) {
            ExamQuestionBankView(
                store: .shared,
                session: bankSession,
                revealExportsInFinder: revealExportsInFinder,
                isVolcMarkConfigured: coordinator.isMarkReady,
                refreshToken: coordinator.bankRefreshToken,
                onStatsChanged: { coordinator.bankStats = $0 },
                onUsageRecorded: { prompt, completion, total, cost in
                    coordinator.sessionPromptTokens += prompt
                    coordinator.sessionCompletionTokens += completion
                    coordinator.sessionTotalTokens += total
                    coordinator.sessionEstimatedCostYuan += cost
                },
                onSendToTutor: { bankQ, visualImage in
                    showBankSheet = false
                    workspaceMode = .companionTutor
                    let ctx = ExamCompanionQuestionContext(
                        sheetId: UUID(),
                        sheetTitle: bankQ.sheetTitle.isEmpty ? bankQ.subject : bankQ.sheetTitle,
                        questionId: bankQ.id,
                        displayNumber: bankQ.displayHeader,
                        questionKindName: bankQ.effectiveQuestionTypeLabel,
                        stem: bankQ.stem,
                        options: bankQ.options,
                        passageContent: bankQ.passageContent,
                        gradingStatus: bankQ.latestGradingStatus,
                        handwrittenText: nil,
                        teacherSolutionNotes: bankQ.solution,
                        teacherAnswerSummary: bankQ.answerSummary,
                        normalizedBox: nil
                    )
                    companion.bindBankQuestion(
                        context: ctx,
                        visualImage: visualImage,
                        autoStart: true,
                        apiKey: coordinator.volcConfig.apiKey,
                        onUsage: { usage in
                            coordinator.sessionPromptTokens += usage.promptTokens
                            coordinator.sessionCompletionTokens += usage.completionTokens
                            coordinator.sessionTotalTokens += usage.totalTokens
                            coordinator.sessionEstimatedCostYuan += usage.estimatedCostYuan
                        },
                        onStatusMessage: { msg in
                            coordinator.statusMessage = msg
                        }
                    )
                }
            )
            .frame(
                minWidth: 1020, idealWidth: max(1020, min(1540, studioSize.width - 64)),
                minHeight: 680, idealHeight: max(680, min(1020, studioSize.height - 72))
            )
            .presentationSizing(.fitted)
        }
    }

    private func scheduleHardwareStartup() {
        deferredHardwareStartTask?.cancel()
        deferredHardwareStartTask = Task { @MainActor in
            // Let the window appear animation paint smoothly at 120fps before warming up camera & cast services.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            castSession.start()
            if coordinator.stageMode == .liveCamera {
                camera.startIfAuthorized()
            }
        }
    }

    private func suspendAllHardware() {
        deferredHardwareStartTask?.cancel()
        deferredHardwareStartTask = nil
        remoteCaptureTimeoutTask?.cancel()
        remoteCaptureTimeoutTask = nil
        removeKeyboardTriggerMonitor()
        companion.voice.shutdown()
        camera.stop()
        castSession.stop()
    }

    private func resumeHardwareFromBackground() {
        castSession.configureRelay(
            ExamCastRelayConfiguration.fromEnvironment(
                XiaoyaAIHelperEnvironment.effectiveEnvironment(),
                title: "小芽作业台"
            )
        )
        drainExternalInbox()
        installKeyboardTriggerMonitor()
        scheduleHardwareStartup()
    }

    private func requestClose() {
        if showBankSheet {
            bankSession.closeRequest &+= 1
        } else if embeddedInHostShell {
            onHostClose?()
        } else {
            NSApp.terminate(nil)
        }
    }

    // MARK: - Single Unified Xiaoya Top Bar (Zero Stacked Toolbars!)

    private var unifiedTopBar: some View {
        HStack(spacing: 14) {
            if !embeddedInHostShell {
                // Xiaoya botanical brand badge (omitted when hosted inside XiaoyaWindowShell)
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(XiaoyaStudioPalette.forestLight)
                            .frame(width: 32, height: 32)
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(XiaoyaStudioPalette.forestDeep)
                    }
                    Text("小芽作业台")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                }

                // ONLY 2 Primary Task Modes: 「伴读答疑」 | 「作业批改」
                HStack(spacing: 4) {
                    Button {
                        withAnimation(XiaoyaStudioMotion.panel) {
                            workspaceMode = .companionTutor
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .semibold))
                            Text("伴读答疑")
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .buttonStyle(XiaoyaStudioNavPillButtonStyle(isActive: workspaceMode == .companionTutor))

                    Button {
                        withAnimation(XiaoyaStudioMotion.panel) {
                            workspaceMode = .cutAndGrade
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text("作业批改")
                                .font(.system(size: 13, weight: .semibold))
                            if coordinator.sheets.count > 0 {
                                Text("\(coordinator.sheets.count)")
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        workspaceMode == .cutAndGrade ? Color.white.opacity(0.24) : XiaoyaStudioPalette.forestAccent.opacity(0.14),
                                        in: Capsule()
                                    )
                            }
                        }
                    }
                    .buttonStyle(XiaoyaStudioNavPillButtonStyle(isActive: workspaceMode == .cutAndGrade))
                }
                .padding(4)
                .background(XiaoyaStudioPalette.cardSurface, in: Capsule())
                .overlay(Capsule().stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1))
                .shadow(color: .black.opacity(0.03), radius: 5, y: 2)
            }

            Spacer()

            // Minimal context-aware primary actions
            if workspaceMode == .cutAndGrade {
                Button {
                    isPickingFiles = true
                } label: {
                    Label("导入照片", systemImage: "photo.badge.plus")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(XiaoyaStudioChipButtonStyle())

                Button {
                    showPrintPreview = true
                } label: {
                    Label(
                        coordinator.totalIncludedQuestionsCount > 0 ? "排版打印 (\(coordinator.totalIncludedQuestionsCount)题)" : "排版打印",
                        systemImage: "printer.fill"
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(XiaoyaStudioPrimaryButtonStyle(compact: false))
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!coordinator.canExportA4)
            } else {
                if companion.activeAnchor != nil {
                    Button {
                        if companion.copyAnchorImageToClipboard() {
                            coordinator.statusMessage = "已复制带红框高清图，可直接 ⌘V 粘贴"
                        }
                    } label: {
                        Label("复制红框图", systemImage: "doc.on.doc")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(XiaoyaStudioChipButtonStyle())
                }

                if !companion.turns.isEmpty || companion.activeAnchor != nil || companion.activeQuestionContext != nil {
                    Button {
                        companion.resetSession()
                        coordinator.statusMessage = "已开启新对话，可直接自由提问或画框聚焦"
                    } label: {
                        Label("新对话", systemImage: "plus.bubble")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle(compact: false))
                }
            }

            if !embeddedInHostShell {
                // Discreet service settings & secondary tools button (embedded mode moves this to sidebar footer)
                Button {
                    showConfigPopover.toggle()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                            .frame(width: 34, height: 34)
                            .background(XiaoyaStudioPalette.cardSurface, in: Circle())
                            .overlay(Circle().stroke(XiaoyaStudioPalette.sageBorder, lineWidth: 1))
                        Circle()
                            .fill(isActiveModeReady ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.warmAmber)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(XiaoyaStudioPalette.canvasBackground, lineWidth: 1.5))
                            .offset(x: 1, y: -1)
                    }
                }
                .buttonStyle(.plain)
                .xiaoyaStudioPointerHover()
                .help("服务配置与更多选项")
                .popover(isPresented: $showConfigPopover, arrowEdge: .bottom) {
                    serviceConfigPopover
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, embeddedInHostShell ? 6 : 10)
        .padding(.bottom, embeddedInHostShell ? 6 : 10)
    }

    private var isActiveModeReady: Bool {
        if workspaceMode == .companionTutor {
            return companion.isReadyToChat(fallbackAPIKey: coordinator.volcConfig.apiKey)
        }
        return coordinator.isCutReady
    }

    private var unifiedPreferPlatformBinding: Binding<Bool> {
        Binding(
            get: { coordinator.preferPlatformManaged && companion.config.preferPlatformManaged },
            set: { nextValue in
                coordinator.preferPlatformManaged = nextValue
                companion.config.preferPlatformManaged = nextValue
            }
        )
    }

    private var enabledVisionProfiles: [XiaoyaPlatformModelProfile] {
        coordinator.platformModels.filter { $0.capability == "vision" && $0.isEnabled }
    }

    private var enabledExamMarkProfiles: [XiaoyaPlatformModelProfile] {
        coordinator.platformModels.filter { $0.capability == "examMark" && $0.isEnabled }
    }

    private var enabledGradingProfiles: [XiaoyaPlatformModelProfile] {
        enabledExamMarkProfiles + enabledVisionProfiles
    }

    private var enabledOCRProfiles: [XiaoyaPlatformModelProfile] {
        coordinator.platformModels.filter {
            $0.capability == "ocr"
                && $0.isEnabled
                && $0.modelId != "HomeWorkMarkSubmitRequest"
        }
    }

    private var defaultVisionDisplayLabel: String {
        guard let match = enabledVisionProfiles.first(where: \.isDefaultForCapability) ?? enabledVisionProfiles.first else {
            return "后台默认"
        }
        return match.name
    }

    private var defaultGradingDisplayLabel: String {
        if let mark = enabledExamMarkProfiles.first(where: \.isDefaultForCapability) ?? enabledExamMarkProfiles.first {
            return "\(mark.name) · 整页批改"
        }
        if let vision = enabledVisionProfiles.first(where: \.isDefaultForCapability) ?? enabledVisionProfiles.first {
            return vision.name
        }
        return "后台默认"
    }

    private var defaultOCRDisplayLabel: String {
        guard let match = enabledOCRProfiles.first(where: \.isDefaultForCapability) ?? enabledOCRProfiles.first else {
            return "后台默认"
        }
        return match.name
    }

    // MARK: - Clean Key-Free Service Configuration Popover

    private var serviceConfigPopover: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Label("服务与模型设置", systemImage: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)

                Spacer()

                Button {
                    Task { await coordinator.refreshPlatformModels() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                }
                .buttonStyle(.borderless)
                .disabled(coordinator.isLoadingPlatformModels)
                .help("刷新后台模型列表")
                .xiaoyaStudioPointerHover()

                Text(coordinator.isPlatformAvailable ? "已连接家庭后台" : "未连接后台")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(coordinator.isPlatformAvailable ? XiaoyaStudioPalette.forestDeep : XiaoyaStudioPalette.inkSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(
                        (coordinator.isPlatformAvailable ? XiaoyaStudioPalette.forestLight : XiaoyaStudioPalette.cardSoftSurface),
                        in: Capsule()
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("优先使用家庭后台模型配置", isOn: unifiedPreferPlatformBinding)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
                Text("开启后，伴读答疑与作业批改均优先使用家庭后台模型；后台不可用时自动启用本地兜底。")
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("伴读答疑")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)

                HStack {
                    Text("视觉模型")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 96, alignment: .leading)
                    Picker("", selection: $companion.config.platformProfileId) {
                        Text("跟随后台默认（\(defaultVisionDisplayLabel)）").tag("")
                        ForEach(enabledVisionProfiles) { profile in
                            Text(profile.modelId.isEmpty ? profile.name : "\(profile.name)（\(profile.modelId)）")
                                .tag(profile.id)
                        }
                        if !companion.config.platformProfileId.isEmpty,
                           !enabledVisionProfiles.contains(where: { $0.id == companion.config.platformProfileId }) {
                            Text("已停用配置（将自动回退默认）")
                                .tag(companion.config.platformProfileId)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("作业批改")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(XiaoyaStudioPalette.forestDeep)

                HStack {
                    Text("批改模型")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 96, alignment: .leading)
                    Picker("", selection: $coordinator.gradingVisionProfileId) {
                        Text("跟随后台默认（\(defaultGradingDisplayLabel)）").tag("")
                        ForEach(enabledExamMarkProfiles) { profile in
                            Text("\(profile.name) · 专用作业批改")
                                .tag(profile.id)
                        }
                        ForEach(enabledVisionProfiles) { profile in
                            Text(profile.modelId.isEmpty ? "\(profile.name) · 视觉模型" : "\(profile.name)（\(profile.modelId)）")
                                .tag(profile.id)
                        }
                        if !coordinator.gradingVisionProfileId.isEmpty,
                           !enabledGradingProfiles.contains(where: { $0.id == coordinator.gradingVisionProfileId }) {
                            Text("已停用配置（将自动回退默认）")
                                .tag(coordinator.gradingVisionProfileId)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Text("切题 OCR 服务")
                        .font(.system(size: 13))
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .frame(width: 96, alignment: .leading)
                    Picker("", selection: $coordinator.gradingOCRProfileId) {
                        Text("跟随后台默认（\(defaultOCRDisplayLabel)）").tag("")
                        ForEach(enabledOCRProfiles) { profile in
                            Text(profile.modelId.isEmpty ? profile.name : "\(profile.name)（\(profile.modelId)）")
                                .tag(profile.id)
                        }
                        if !coordinator.gradingOCRProfileId.isEmpty,
                           !enabledOCRProfiles.contains(where: { $0.id == coordinator.gradingOCRProfileId }) {
                            Text("已停用配置（将自动回退默认）")
                                .tag(coordinator.gradingOCRProfileId)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Toggle("拍照或导入后自动切题并入库", isOn: $coordinator.autoProcessOnCapture)
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaStudioPalette.inkPrimary)
            }

            if coordinator.isLoadingPlatformModels {
                Text("正在同步后台模型列表…")
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
            } else if let loadError = coordinator.platformModelsError, !loadError.isEmpty {
                Text(loadError)
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("模型增删与 API Key 请在家庭后台「模型管理」维护")
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaStudioPalette.inkSecondary)

                HStack(spacing: 10) {
                    if coordinator.bankStats.totalQuestions > 0 {
                        Button {
                            showConfigPopover = false
                            showBankSheet = true
                        } label: {
                            Label("题库 (\(coordinator.bankStats.totalQuestions))", systemImage: "books.vertical")
                                .font(.system(size: 13))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                        .xiaoyaStudioPointerHover()
                    }

                    Spacer()

                    if embeddedInHostShell {
                        Button("关闭") {
                            showConfigPopover = false
                        }
                        .buttonStyle(XiaoyaStudioChipButtonStyle())
                    }

                    Button("保存设置") {
                        coordinator.saveRoutingConfig()
                        companion.saveConfig()
                        showConfigPopover = false
                        coordinator.statusMessage = "已保存服务与模型设置"
                    }
                    .buttonStyle(XiaoyaStudioPrimaryButtonStyle(compact: true))
                }
            }
        }
        .padding(18)
        .frame(width: 440)
        .task(id: showConfigPopover) {
            if showConfigPopover {
                await coordinator.refreshPlatformModels()
            }
        }
    }

    // MARK: - Understated Morning-Paper Footer Strip (Exclusive Place for Token & Cost Telemetry)

    private var understatedFooterStrip: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(camera.isRunning ? XiaoyaStudioPalette.forestAccent : XiaoyaStudioPalette.inkSecondary.opacity(0.4))
                .frame(width: 6, height: 6)

            Text(coordinator.statusMessage)
                .font(.caption)
                .foregroundStyle(XiaoyaStudioPalette.inkSecondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            if coordinator.sessionTotalTokens > 0 || coordinator.sessionEstimatedCostYuan > 0 {
                HStack(spacing: 8) {
                    if coordinator.sessionTotalTokens > 0 {
                        Text("本次 Token：\(coordinator.sessionTotalTokens)（输入 \(coordinator.sessionPromptTokens) / 输出 \(coordinator.sessionCompletionTokens)）")
                    }
                    if coordinator.sessionEstimatedCostYuan > 0 {
                        Text(String(format: "预估费用 ¥%.3f", coordinator.sessionEstimatedCostYuan))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(XiaoyaStudioPalette.inkSecondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 7)
        .padding(.top, 2)
    }

    // MARK: - Actions & Keyboard Trigger Monitor

    private func recordCompanionUsage(_ usage: ExamCompanionUsage) {
        coordinator.sessionPromptTokens += usage.promptTokens
        coordinator.sessionCompletionTokens += usage.completionTokens
        coordinator.sessionTotalTokens += usage.totalTokens
        coordinator.sessionEstimatedCostYuan += usage.estimatedCostYuan
    }

    private func startGuidedCompanion(
        sheet: ExamStudioSheet,
        question: ExamExtractedQuestion,
        passage: ExamExtractedPassage?
    ) {
        let structured = question.resolvedStructured(passage: passage)
        let displayNum = question.number.isEmpty ? "这道题" : "第 \(question.number) 题"
        let context = ExamCompanionQuestionContext(
            sheetId: sheet.id,
            sheetTitle: sheet.title,
            questionId: question.id,
            displayNumber: displayNum,
            questionKindName: structured.questionKind.displayName,
            stem: question.stem,
            options: question.options,
            passageContent: passage?.content,
            gradingStatus: question.gradingStatus,
            handwrittenText: question.handwrittenText,
            teacherSolutionNotes: question.solution,
            teacherAnswerSummary: question.answerSummary,
            normalizedBox: question.questionBox?.cgRect
        )

        coordinator.selectedQuestionId = question.id
        coordinator.stageMode = .inspectSheet(sheet.id)

        withAnimation(XiaoyaStudioMotion.panel) {
            workspaceMode = .companionTutor
        }

        companion.bindExtractedQuestion(
            context: context,
            sheetImage: sheet.page.image,
            autoStart: true,
            apiKey: coordinator.volcConfig.apiKey,
            onUsage: recordCompanionUsage,
            onStatusMessage: { coordinator.statusMessage = $0 }
        )
    }

    private func triggerCameraCapture(force: Bool) {
        if camera.isUsingUSBAndroidDesk && !camera.isFrozen {
            guard !camera.isWaitingForRemoteShutter else { return }
            remoteCaptureForceFlag = force
            camera.setWaitingForRemoteShutter(true)
            coordinator.statusMessage = "正在远程触发手机高清对焦拍照…"
            castSession.requestUSBDeskRemoteCapture()

            remoteCaptureTimeoutTask?.cancel()
            remoteCaptureTimeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_800_000_000)
                guard !Task.isCancelled, camera.isWaitingForRemoteShutter else { return }
                switch camera.captureLatestUSBPreviewFallback(force: remoteCaptureForceFlag) {
                case .captured(let snapshot):
                    coordinator.enqueueCapturedSnapshot(snapshot)
                case .duplicateWarning(let msg):
                    coordinator.statusMessage = msg
                case .unavailable(let msg):
                    coordinator.statusMessage = msg
                }
            }
            return
        }

        switch camera.captureSnapshot(force: force) {
        case .captured(let snapshot):
            coordinator.enqueueCapturedSnapshot(snapshot)
        case .duplicateWarning(let msg):
            coordinator.statusMessage = msg
        case .unavailable(let msg):
            coordinator.statusMessage = msg
        }
    }

    private func handleUSBHighResCapture(data: Data, deviceName: String) {
        remoteCaptureTimeoutTask?.cancel()
        remoteCaptureTimeoutTask = nil
        let force = remoteCaptureForceFlag
        remoteCaptureForceFlag = false

        switch camera.processUSBAndroidHighResCapture(jpegData: data, deviceName: deviceName, force: force) {
        case .captured(let snapshot):
            coordinator.enqueueCapturedSnapshot(snapshot)
        case .duplicateWarning(let msg):
            coordinator.statusMessage = msg
        case .unavailable(let msg):
            coordinator.statusMessage = msg
        }
    }

    private func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            coordinator.enqueueImageData(png, title: "剪贴板试卷", sourceLabel: "剪贴板", keepLiveCameraStage: false)
        } else {
            coordinator.statusMessage = "剪贴板中没有可用的图片"
        }
    }

    private func drainExternalInbox() {
        let urls = ExamExternalFileInbox.shared.drain()
        if !urls.isEmpty {
            workspaceMode = .cutAndGrade
            hostModeBinding?.wrappedValue = .cutAndGrade
            coordinator.deferAutoProcessing = false
            coordinator.enqueueFileURLs(urls)
        }
        let images = ExamExternalFileInbox.shared.drainImagePayloads()
        if !images.isEmpty {
            workspaceMode = .cutAndGrade
            hostModeBinding?.wrappedValue = .cutAndGrade
            coordinator.deferAutoProcessing = false
            for payload in images {
                coordinator.enqueueImageData(
                    payload.data,
                    title: payload.title,
                    sourceLabel: payload.sourceLabel,
                    keepLiveCameraStage: false
                )
            }
        }
        let tutorQuestions = ExamExternalFileInbox.shared.drainTutorQuestions()
        if let latest = tutorQuestions.last {
            workspaceMode = .companionTutor
            hostModeBinding?.wrappedValue = .companionTutor
            companion.bindExtractedQuestion(
                context: latest,
                sheetImage: nil,
                autoStart: true,
                apiKey: coordinator.volcConfig.apiKey,
                onUsage: recordCompanionUsage,
                onStatusMessage: { coordinator.statusMessage = $0 }
            )
        }
    }

    private func installKeyboardTriggerMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            let keyCode = event.keyCode
            let eventWindowNumber = event.windowNumber
            let consumed: Bool = MainActor.assumeIsolated {
                guard NSApp.isActive,
                      NSApp.modalWindow == nil,
                      let keyWindow = NSApp.keyWindow,
                      !(keyWindow is NSPanel),
                      keyWindow.attachedSheet == nil,
                      eventWindowNumber == 0 || eventWindowNumber == keyWindow.windowNumber else {
                    return false
                }
                if keyWindow.firstResponder is NSTextView {
                    return false
                }
                guard !showConfigPopover && !showPrintPreview && !showBankSheet else {
                    return false
                }

                // Command zoom shortcuts (⌘+ / ⌘= / ⌘- / ⌘0) on Live Camera & Inspected Sheet
                if mods == .command {
                    guard !stageViewport.isEditingROI else { return false }
                    let canZoomStage: Bool = {
                        switch coordinator.stageMode {
                        case .liveCamera: return camera.isRunning && camera.previewImage != nil
                        case .inspectSheet: return true
                        case .phoneCast: return false
                        }
                    }()
                    guard canZoomStage else { return false }
                    if chars == "=" || chars == "+" || keyCode == 69 {
                        stageViewport.zoomIn()
                        return true
                    }
                    if chars == "-" || keyCode == 78 {
                        stageViewport.zoomOut()
                        return true
                    }
                    if chars == "0" || keyCode == 82 {
                        stageViewport.reset()
                        return true
                    }
                    return false
                }

                guard mods.isEmpty else { return false }

                // F (keyCode 3) -> toggle freeze on Live Camera
                if (keyCode == 3 || chars == "f"),
                   !stageViewport.isEditingROI,
                   coordinator.stageMode == .liveCamera,
                   camera.isRunning,
                   camera.previewImage != nil {
                    camera.toggleFreeze()
                    coordinator.statusMessage = camera.isFrozen ? "已定格当前画面，可放心放大或圈题 (F)" : "已恢复实时画面"
                    return true
                }

                // Space (49) or Return (36) or Enter (76) -> trigger capture in Homework Grading live mode
                if (keyCode == 49 || keyCode == 36 || keyCode == 76),
                   !stageViewport.isEditingROI,
                   workspaceMode == .cutAndGrade,
                   coordinator.stageMode == .liveCamera,
                   camera.isRunning {
                    triggerCameraCapture(force: false)
                    return true
                }

                // Escape (53) -> exit ROI editing, cancel active voice recording, reset zoom, return to live camera, or clear companion anchor
                if keyCode == 53 {
                    if stageViewport.isEditingROI {
                        stageViewport.isEditingROI = false
                        return true
                    }
                    if companion.voice.isListening || companion.isHardwarePTTHeld {
                        companion.isHardwarePTTHeld = false
                        companion.voice.cancelListening()
                        coordinator.statusMessage = "已取消语音提问"
                        return true
                    }
                    if stageViewport.isZoomed {
                        stageViewport.reset()
                        return true
                    }
                    if case .inspectSheet = coordinator.stageMode {
                        coordinator.stageMode = .liveCamera
                        camera.startIfAuthorized()
                        return true
                    }
                    if workspaceMode == .companionTutor, companion.activeAnchor != nil {
                        companion.clearAnchor()
                        return true
                    }
                }

                return false
            }
            return consumed ? nil : event
        }
    }

    private func removeKeyboardTriggerMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    // MARK: - OS-Level Hardware Voice PTT (e.g. Logi POP Mouse Top Button)

    private func handleHardwareVoicePTTDown() {
        guard !showConfigPopover, !showPrintPreview, !showBankSheet else { return }
        guard !companion.isStreaming, !companion.voice.isTranscribing, !companion.voice.isListening, !companion.isHardwarePTTHeld else { return }
        if workspaceMode != .companionTutor {
            withAnimation(XiaoyaStudioMotion.panel) {
                workspaceMode = .companionTutor
            }
        }
        let started = companion.voice.startListening { transcript in
            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let stageImg: CGImage?
            if case .inspectSheet(let sid) = coordinator.stageMode,
               let sheet = coordinator.sheets.first(where: { $0.id == sid }) {
                stageImg = sheet.page.image
            } else {
                stageImg = camera.latestUprightFrameForCompanion()
            }
            let isLive = camera.isRunning && coordinator.stageMode == .liveCamera
            companion.sendQuestion(
                text: trimmed,
                scenario: nil,
                freshImageForCheck: nil,
                fallbackStageImage: stageImg,
                isLiveCameraSource: isLive,
                apiKey: coordinator.volcConfig.apiKey,
                onUsage: recordCompanionUsage,
                onStatusMessage: { coordinator.statusMessage = $0 }
            )
        }
        guard started else { return }
        companion.isHardwarePTTHeld = true
        coordinator.statusMessage = "已按住鼠标语音键，请直接说话，松开自动发送…"
    }

    private func handleHardwareVoicePTTUp() {
        guard companion.isHardwarePTTHeld else { return }
        companion.isHardwarePTTHeld = false
        if companion.voice.isListening {
            let committed = companion.voice.stopListeningAndCommit()
            if !committed {
                coordinator.statusMessage = "说话时间太短，请按住鼠标语音键讲话、松开即可发送"
            }
        } else {
            companion.voice.cancelListening()
        }
    }

    private func handleHardwareVoicePTTCancel() {
        guard companion.isHardwarePTTHeld || companion.voice.isListening else { return }
        companion.isHardwarePTTHeld = false
        companion.voice.cancelListening()
        coordinator.statusMessage = "已取消语音提问"
    }
}

private struct ExamStudioNotificationBridge: ViewModifier {
    let embeddedInHostShell: Bool
    let closeChannel: Notification.Name
    let onSuspendHardware: () -> Void
    let onResumeFromBackground: () -> Void
    let onTerminateResources: () -> Void
    let onLocalPTTDown: () -> Void
    let onLocalPTTUp: () -> Void
    let onLocalPTTCancel: () -> Void
    let onExternalFiles: () -> Void
    let onRequestClose: () -> Void
    let onAccentHexChanged: (String) -> Void

    func body(content: Content) -> some View {
        let localBound = content
            .onReceive(NotificationCenter.default.publisher(for: .examCropSuspendHardware)) { _ in
                onSuspendHardware()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropResumeFromBackground)) { _ in
                onResumeFromBackground()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropTerminateResources)) { _ in
                onTerminateResources()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropLocalPTTDown)) { _ in
                onLocalPTTDown()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropLocalPTTUp)) { _ in
                onLocalPTTUp()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropLocalPTTCancel)) { _ in
                onLocalPTTCancel()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropDidReceiveExternalFiles)) { _ in
                onExternalFiles()
            }

        return localBound
            .onReceive(DistributedNotificationCenter.default().publisher(for: closeChannel)) { _ in
                guard !embeddedInHostShell else { return }
                onRequestClose()
            }
            .onReceive(NotificationCenter.default.publisher(for: .examCropOwnerDidExit)) { _ in
                guard !embeddedInHostShell else { return }
                onRequestClose()
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: ExamBankAppearance.accentChanged)) { event in
                guard !embeddedInHostShell else { return }
                if let hex = event.object as? String { onAccentHexChanged(hex) }
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: XiaoyaHardwareVoicePTT.downNotification)) { _ in
                guard !embeddedInHostShell else { return }
                onLocalPTTDown()
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: XiaoyaHardwareVoicePTT.upNotification)) { _ in
                guard !embeddedInHostShell else { return }
                onLocalPTTUp()
            }
            .onReceive(DistributedNotificationCenter.default().publisher(for: XiaoyaHardwareVoicePTT.cancelNotification)) { _ in
                guard !embeddedInHostShell else { return }
                onLocalPTTCancel()
            }
    }
}
