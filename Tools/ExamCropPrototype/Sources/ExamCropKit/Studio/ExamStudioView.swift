import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// New modular v2 frontend for XiaoyaExamCrop:
/// - Reusable Left Large Desk-Stage (overhead camera / Android & iOS phone scan / original sheet inspector + filmstrip queue)
/// - Focused Right Workspace (v1: Exam Cutting & Grading; extensible for future AI companion / finger-reading modules)
/// - Full-width Question Bank tab + Publication-grade A4 Worksheet Preview
/// - Non-destructive toggle to switch back to the original `ExamCropView` prototype anytime
public struct ExamStudioView: View {
    private let initialFile: URL?
    private let revealExportsInFinder: Bool
    private let onSwitchToLegacyPrototype: (() -> Void)?

    @StateObject private var camera = ExamDeskCameraEngine()
    @StateObject private var castSession = ExamCastSession()
    @StateObject private var coordinator = ExamStudioCoordinator()
    @StateObject private var companion = ExamCompanionController()

    @State private var activeTab: ExamStudioTab = .workbench
    @State private var rightMode: ExamStudioRightMode = .cutAndGrade
    @State private var showConfigPopover = false
    @State private var revealAPIKey = false
    @State private var revealCompanionAPIKey = false
    @State private var showPrintPreview = false
    @State private var isPickingFiles = false
    @State private var keyMonitor: Any?
    @State private var remoteCaptureForceFlag = false
    @State private var remoteCaptureTimeoutTask: Task<Void, Never>?

    public init(
        initialFile: URL? = nil,
        revealExportsInFinder: Bool = true,
        onSwitchToLegacyPrototype: (() -> Void)? = nil
    ) {
        self.initialFile = initialFile
        self.revealExportsInFinder = revealExportsInFinder
        self.onSwitchToLegacyPrototype = onSwitchToLegacyPrototype
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()

            if activeTab == .workbench {
                HSplitView {
                    ExamStudioStageView(
                        camera: camera,
                        castSession: castSession,
                        coordinator: coordinator,
                        isCompanionMode: rightMode == .companionTutor,
                        companionAnchorRect: companion.activeAnchor?.normalizedRect,
                        onCompanionRegionSelected: { normRect, image, sourceDesc in
                            if companion.lockRegion(normalizedRect: normRect, fullImage: image, sourceDescription: sourceDesc) {
                                coordinator.statusMessage = "已锁定桌面红框区域，可提问小芽或一键复制给外部应用"
                            }
                        },
                        onCompanionAskNow: {
                            companion.sendQuestion(
                                text: "这道题我该怎么下手思考？",
                                stage: .understand,
                                freshImageForCheck: nil,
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
                        },
                        onCompanionCopyAnnotated: {
                            if companion.copyAnchorImageToClipboard() {
                                coordinator.statusMessage = "已复制带红框高清图，可直接 ⌘V 粘贴到豆包等外部应用"
                            }
                        },
                        onCompanionClearSelection: {
                            companion.clearAnchor()
                            coordinator.statusMessage = "已清除红框选区"
                        },
                        onOpenFilePicker: { isPickingFiles = true },
                        onPasteFromClipboard: { pasteFromClipboard() },
                        onTriggerCapture: { force in triggerCameraCapture(force: force) }
                    )
                    .frame(minWidth: 500, idealWidth: 680, maxWidth: .infinity)

                    VStack(spacing: 0) {
                        rightPanelModeBar
                        Divider()
                        if rightMode == .cutAndGrade {
                            ExamStudioInspectorView(
                                coordinator: coordinator,
                                onOpenPrintPreview: { showPrintPreview = true }
                            )
                        } else {
                            ExamCompanionView(
                                companion: companion,
                                isLiveCameraAvailable: camera.isRunning && coordinator.stageMode == .liveCamera,
                                isAPIKeyReady: !companion.config.effectiveAPIKey(fallback: coordinator.volcConfig.apiKey).isEmpty,
                                apiKeyProvider: { coordinator.volcConfig.apiKey },
                                freshFrameProvider: { camera.latestUprightFrameForCompanion() },
                                onOpenConfig: { showConfigPopover = true },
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
                    }
                    .frame(minWidth: 420, idealWidth: 540, maxWidth: .infinity)
                }
            } else {
                ExamQuestionBankView(
                    store: .shared,
                    revealExportsInFinder: revealExportsInFinder,
                    isVolcMarkConfigured: coordinator.isMarkReady,
                    refreshToken: coordinator.bankRefreshToken,
                    onStatsChanged: { stats in
                        coordinator.bankStats = stats
                    },
                    onUsageRecorded: { prompt, completion, total, cost in
                        coordinator.sessionPromptTokens += prompt
                        coordinator.sessionCompletionTokens += completion
                        coordinator.sessionTotalTokens += total
                        coordinator.sessionEstimatedCostYuan += cost
                    }
                )
            }

            Divider()
            bottomStatusStrip
        }
        .frame(minWidth: 1080, minHeight: 700)
        .onAppear {
            coordinator.refreshBankStats()
            castSession.onPhotoCaptured = { data, name in
                coordinator.enqueueImageData(
                    data,
                    title: name.isEmpty ? "手机拍卷" : name,
                    sourceLabel: "手机扫码",
                    keepLiveCameraStage: coordinator.stageMode == .liveCamera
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
            castSession.start()
            camera.startIfAuthorized()
            drainExternalInbox()
            if let initialFile {
                coordinator.enqueueFileURLs([initialFile])
            }
            installKeyboardTriggerMonitor()
        }
        .onDisappear {
            remoteCaptureTimeoutTask?.cancel()
            remoteCaptureTimeoutTask = nil
            removeKeyboardTriggerMonitor()
            camera.stop()
            castSession.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .examCropDidReceiveExternalFiles)) { _ in
            drainExternalInbox()
        }
        .fileImporter(
            isPresented: $isPickingFiles,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, !urls.isEmpty {
                coordinator.enqueueFileURLs(urls)
            }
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
    }

    // MARK: - Right Panel Mode Switcher

    private var rightPanelModeBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $rightMode) {
                ForEach(ExamStudioRightMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)

            Spacer()

            if rightMode == .companionTutor {
                Text("左侧框选题目 · 右侧启发引导")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Top Navigation Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            // Segmented Primary Tabs
            HStack(spacing: 4) {
                topTabButton(.workbench, title: "采集工作台", icon: "camera.viewfinder", badge: coordinator.sheets.count > 0 ? "\(coordinator.sheets.count)" : nil)
                topTabButton(.bank, title: "我的题库", icon: "books.vertical", badge: coordinator.bankStats.totalQuestions > 0 ? "\(coordinator.bankStats.totalQuestions)" : nil)
            }
            .padding(3)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            // Service status pill
            Button {
                showConfigPopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(coordinator.isCutReady ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(coordinator.isMarkReady ? "切题 + 批改就绪" : (coordinator.isCutReady ? "智能切题就绪" : "配置识别服务"))
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    (coordinator.isCutReady ? Color.green.opacity(0.10) : Color.orange.opacity(0.10)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showConfigPopover, arrowEdge: .bottom) {
                serviceConfigPopover
            }

            Spacer()

            if activeTab == .workbench {
                Button("粘贴", systemImage: "doc.on.clipboard") {
                    pasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: .command)
                .controlSize(.small)

                Button("打开照片", systemImage: "folder") {
                    isPickingFiles = true
                }
                .controlSize(.small)

                Button {
                    showPrintPreview = true
                } label: {
                    Label(
                        coordinator.totalIncludedQuestionsCount > 0 ? "排版打印 (\(coordinator.totalIncludedQuestionsCount)题)" : "排版打印",
                        systemImage: "printer"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!coordinator.canExportA4)
            }

            if let onSwitchToLegacyPrototype {
                Menu {
                    Button("切换回旧版原型界面", systemImage: "arrow.uturn.backward") {
                        onSwitchToLegacyPrototype()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("界面选项")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
    }

    private func topTabButton(_ tab: ExamStudioTab, title: String, icon: String, badge: String?) -> some View {
        let selected = (activeTab == tab)
        return Button {
            activeTab = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption)
                Text(title)
                    .font(.caption.weight(selected ? .semibold : .regular))
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? Color(nsColor: .controlBackgroundColor) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .foregroundStyle(selected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Service Configuration Popover

    private var serviceConfigPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("识别与批改服务配置", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                if coordinator.isCutReady {
                    Text(coordinator.isMarkReady ? "切题+批改就绪" : "智能切题就绪")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API Key（必填 · 解锁智能切题）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if revealAPIKey {
                        TextField("粘贴 API Key", text: $coordinator.volcConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                    } else {
                        SecureField("粘贴 API Key", text: $coordinator.volcConfig.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospaced())
                    }
                    Button {
                        revealAPIKey.toggle()
                    } label: {
                        Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Bot ID（选填 · 解锁单题/整页批改）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("例如：7662576113400022566", text: $coordinator.volcConfig.botId)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("伴读问答视觉模型（兼容百炼 / 多模态 API）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.indigo)
                    Spacer()
                    Button("百炼预设") {
                        companion.config.customBaseURL = ExamCompanionConfig.dashScopeBaseURL
                        if companion.config.visionModelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            companion.config.visionModelId = "qwen3-vl-plus"
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("恢复默认") {
                        companion.config.customBaseURL = ""
                        companion.config.customAPIKey = ""
                    }
                    .buttonStyle(.borderless)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Base URL（选填 · 留空使用默认地址）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("例如：https://dashscope.aliyuncs.com/compatible-mode/v1", text: $companion.config.customBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("视觉模型 ID（必填以开启伴读问答）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField("例如：qwen3-vl-plus / qwen3.5-omni-plus / ep-...", text: $companion.config.visionModelId)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospaced())
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("伴读独立 API Key（选填 · 留空复用上方 Key）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        if revealCompanionAPIKey {
                            TextField("粘贴百炼 sk-... 或留空", text: $companion.config.customAPIKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospaced())
                        } else {
                            SecureField("粘贴百炼 sk-... 或留空", text: $companion.config.customAPIKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospaced())
                        }
                        Button {
                            revealCompanionAPIKey.toggle()
                        } label: {
                            Image(systemName: revealCompanionAPIKey ? "eye.slash" : "eye")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("拍摄进图默认动作")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("", selection: $coordinator.volcConfig.defaultMode) {
                    ForEach(ExamVolcDefaultMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!coordinator.isMarkReady)
            }

            Toggle("拍摄或导入后自动后台识别并入库", isOn: $coordinator.volcConfig.enabled)
                .font(.caption)

            if coordinator.isMarkReady {
                Toggle("整页批改开启跨栏续题（双栏试卷开启）", isOn: $coordinator.volcConfig.enableCrossJudge)
                    .font(.caption)
            }

            HStack {
                Spacer()
                Button("保存配置") {
                    coordinator.saveVolcConfig()
                    companion.saveConfig()
                    showConfigPopover = false
                    coordinator.statusMessage = "已保存识别与伴读服务配置"
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 390)
    }

    // MARK: - Bottom Status Strip (Exclusive Place for Token & Cost Telemetry)

    private var bottomStatusStrip: some View {
        HStack(spacing: 12) {
            Text(coordinator.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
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
                .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Actions & Keyboard Trigger Monitor

    private func triggerCameraCapture(force: Bool) {
        if camera.isUsingUSBAndroidDesk {
            guard !camera.isWaitingForRemoteShutter else { return }
            remoteCaptureForceFlag = force
            camera.setWaitingForRemoteShutter(true)
            coordinator.statusMessage = "正在远程触发手机高清对焦拍照…"
            castSession.requestUSBDeskRemoteCapture()

            remoteCaptureTimeoutTask?.cancel()
            remoteCaptureTimeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_800_000_000)
                guard !Task.isCancelled, camera.isWaitingForRemoteShutter else { return }
                // Fallback to latest live HD preview frame if phone browser didn't respond in time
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
            coordinator.enqueueFileURLs(urls)
        }
    }

    private func installKeyboardTriggerMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Never intercept while typing in any TextField / TextEditor or with modifier keys
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty else { return event }
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }
            guard !showConfigPopover && !showPrintPreview && activeTab == .workbench else {
                return event
            }

            // Space (49) or Return (36) or Enter (76) -> trigger desk camera capture in liveCamera mode
            if (event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76),
               coordinator.stageMode == .liveCamera,
               camera.isRunning {
                triggerCameraCapture(force: false)
                return nil
            }

            // Escape (53) -> return to live camera stage from inspected sheet
            if event.keyCode == 53, case .inspectSheet = coordinator.stageMode {
                coordinator.stageMode = .liveCamera
                camera.startIfAuthorized()
                return nil
            }

            return event
        }
    }

    private func removeKeyboardTriggerMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
