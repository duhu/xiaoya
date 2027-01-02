import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct NativeEnglishStudyOverlay: View {
    @ObservedObject var controller: EnglishStudyController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onRequestParentPin: (@escaping @MainActor (Bool) -> Void) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var quickDictationLimit: Int = 10
    @State private var showingPaperWords = false

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.englishStudy)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.englishStudy)
    }

    private var isInFocusedSubpage: Bool {
        switch controller.screen {
        case .dictation:
            return controller.dictationPhase != .setup
        case .recognitionCheck:
            return true
        case .training:
            return controller.training.phase == .active
        default:
            return false
        }
    }

    private var focusedSubpageTitle: String {
        if controller.isShowingPhotoWorkbench {
            return controller.photoWorkbenchPurpose == .wordExtraction ? "英语拍照识词" : "英语默写拍照批改"
        }
        switch controller.screen {
        case .dictation:
            switch controller.dictationPhase {
            case .writing: return "纸上默写"
            case .checking: return "核对答案"
            case .completed: return "默写完成"
            case .setup: return "纸上防偷看默写"
            }
        case .recognitionCheck:
            return controller.recognitionTitle
        case let .training(kind):
            return controller.training.customSessionTitle ?? kind.title
        default:
            return sectionSubtitle
        }
    }

    private var sectionSubtitle: String {
        if controller.isShowingPhotoWorkbench {
            return controller.photoWorkbenchPurpose == .wordExtraction ? "拍照识词入库" : "拍照打分工作台"
        }
        switch controller.screen {
        case .today: return "今日默写"
        case .calendar: return "英文默写与三会日历"
        case .cards: return "词库管理"
        case .mistakes: return "错题本"
        case .dictation: return "纸上防偷看默写"
        case .recognitionCheck: return "三会词听读认打卡"
        case .challenge: return "连击闯关挑战"
        case .questMap: return "单元寻宝三连关"
        case let .training(kind): return "\(kind.group.title) · \(kind.title)"
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.englishStudy)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1320, defaultHeight: 840, minWidth: 920, minHeight: 600, usesSidebarByDefault: true)
        let isWorkbench = controller.isShowingPhotoWorkbench
        let showSidebar = !isWorkbench && !isInFocusedSubpage

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.englishStudy,
            title: "小芽英语",
            subtitle: sectionSubtitle,
            emblemText: "英",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: showSidebar,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: !isWorkbench,
            stagePadding: isWorkbench ? 0 : 20,
            toastMessage: controller.statusBanner,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.englishStudy],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.englishStudy)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.englishStudy)
            },
            onToggleSidebar: {
                windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.englishStudy)
            },
            onMinimize: {
                controller.stopSpeech()
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.minimize(appId: XiaoyaBuiltInAppID.englishStudy)
                }
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.englishStudy)
                }
            },
            onClose: {
                controller.cleanupOnClose()
                onClose()
            },
            sidebar: {
                EnglishStudyGroupedSidebar(
                    controller: controller,
                    onRequestParentPin: onRequestParentPin,
                    training: controller.training,
                    accent: accent
                )
            },
            headerLeading: {
                if controller.isShowingPhotoWorkbench {
                    let backText: String = {
                        guard controller.photoWorkbenchPurpose == .wordExtraction else { return "返回核对" }
                        switch controller.photoExtractDestination {
                        case .mistakes: return "返回错题本"
                        case .calendarDay: return "返回默写日历"
                        case .wordbook: return "返回词库"
                        }
                    }()
                    subpageReturnBar(backLabel: backText, title: focusedSubpageTitle) {
                        controller.dismissPhotoGradingWorkbench()
                    }
                } else if isInFocusedSubpage {
                    subpageReturnBar(backLabel: "返回小芽英语", title: focusedSubpageTitle) {
                        controller.stopSpeech()
                        controller.training.stopAllActivity()
                        if controller.screen == .dictation {
                            controller.resetDictation()
                        } else if controller.screen == .recognitionCheck {
                            controller.screen = controller.activeStudyActivity != nil ? .today : .calendar
                        } else if controller.training.isChallengeMode {
                            controller.screen = .challenge
                        } else {
                            controller.screen = .today
                        }
                    }
                }
            },
            headerTrailing: {
                if !controller.isShowingPhotoWorkbench && !isInFocusedSubpage {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                                windowManager.launch(appId: XiaoyaBuiltInAppID.englishWordHelper)
                            }
                        } label: {
                            Label("查单词", systemImage: "text.book.closed")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                        Button {
                            Task { await controller.refreshAll() }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
            },
            content: {
                if controller.isShowingPhotoWorkbench {
                    if controller.photoWorkbenchPurpose == .wordExtraction {
                        ChinesePhotoGradingWorkbenchView(
                            controller: controller.photoWorkbenchController,
                            initialMode: .extractWords,
                            brandGreen: accent,
                            customModeTitle: "英语拍照识词",
                            onExternalCancel: { controller.cancelPhotoAnalysis() },
                            onExternalExtractPhoto: { photo in
                                controller.handleWorkbenchExtractedWordPhoto(photo)
                            },
                            externalRightReportContent: {
                                AnyView(
                                    EnglishPhotoWordExtractResultView(
                                        controller: controller,
                                        accent: accent,
                                        initialBookCode: controller.activeWordbook?.code ?? (controller.wordbooks.first?.code ?? ""),
                                        initialUnitTag: controller.selectedUnitTag
                                    )
                                )
                            },
                            hideDefaultConfirmButton: true,
                            onCloseWindow: {
                                controller.dismissPhotoGradingWorkbench()
                            }
                        )
                        .transition(.opacity)
                    } else {
                        ChinesePhotoGradingWorkbenchView(
                            controller: controller.photoWorkbenchController,
                            initialMode: .gradeDictation,
                            brandGreen: accent,
                            customModeTitle: "英语默写拍照批改",
                            externalPageLimit: EnglishStudyController.maxDictationPhotoPages,
                            initialPageData: controller.dictationPhotoPages,
                            onExternalCancel: { controller.cancelPhotoAnalysis() },
                            onExternalDictationPages: { photos in
                                controller.handleWorkbenchCapturedPages(photos)
                            },
                            onCloseWindow: {
                                controller.dismissPhotoGradingWorkbench()
                            }
                        )
                        .transition(.opacity)
                    }
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            EnglishTrainingSyncStatus(training: controller.training, accent: accent)
                            switch controller.screen {
                            case .today:
                                todayView
                            case .calendar:
                                EnglishDictationCalendarView(controller: controller, accent: accent)
                            case .mistakes:
                                EnglishMistakeNotebook(controller: controller, accent: accent)
                            case .cards:
                                EnglishWordCardView(controller: controller, accent: accent)
                            case .dictation:
                                EnglishDictationStageView(controller: controller, accent: accent)
                            case .recognitionCheck:
                                EnglishRecognitionCheckView(controller: controller, accent: accent)
                            case .challenge:
                                EnglishChallengeHubView(controller: controller, accent: accent)
                            case .questMap:
                                EnglishQuestMapView(controller: controller, accent: accent)
                            case .training:
                                EnglishTrainingStageShell(
                                    study: controller,
                                    training: controller.training,
                                    accent: accent
                                )
                            }
                        }
                        .frame(maxWidth: 1120, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                }
            }
        )
    }

    private func subpageReturnBar(backLabel: String, title: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: action) {
                Label(backLabel, systemImage: "chevron.left")
            }
            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))

            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.72), in: Capsule())
        }
    }

    private var todayView: some View {
        let c = controller.counts
        let activities = controller.todayStudyActivities
        let summary = controller.todayStudySummary
        let nextPending = activities.first(where: { !$0.isCompleted && $0.canLaunch })

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日英语学习")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    let progressDesc: String = {
                        if let summary, summary.totalSteps > 0 {
                            return summary.allCompleted
                                ? "今日 \(summary.totalSteps) 项学习已全部完成，作业塔已同步消块"
                                : "今日进度 \(summary.completedSteps)/\(summary.totalSteps) 项 · 已会 \(c.mastered) 词 · 同步作业塔与艾宾浩斯日历"
                        }
                        return "已会 \(c.mastered) 词 · 待巩固错词 \(c.wrong) 词 · 选词后自动生成四步学习与 30+ 天复习计划"
                    }()
                    Text(progressDesc)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                if let nextPending {
                    Button {
                        Task { await controller.startStudyActivity(nextPending) }
                    } label: {
                        Label("开始：\(nextPending.title)", systemImage: activitySymbol(for: nextPending.mode))
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                } else if !activities.isEmpty {
                    Button {
                        Task { await controller.startPrimaryTodayTask() }
                    } label: {
                        Label("再练一遍", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                } else {
                    Button {
                        controller.isMultiSelectingWords = true
                        controller.screen = .cards
                    } label: {
                        Label("去词库选词开练", systemImage: "checklist")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            }

            HStack(alignment: .top, spacing: 18) {
                // Left: Unified sequential Today Study Checklist (Day-0 4-step + Round-based Ebbinghaus reviews)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        HStack(spacing: 8) {
                            Text("今日学习清单")
                                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if let summary, summary.totalSteps > 0 {
                                Text("\(summary.completedSteps)/\(summary.totalSteps) 项")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(summary.allCompleted ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        (summary.allCompleted ? accent : XiaoyaPalette.subtleSurface).opacity(summary.allCompleted ? 0.14 : 1),
                                        in: Capsule()
                                    )
                            }
                        }
                        Spacer()
                        Button("28 天日历") {
                            controller.screen = .calendar
                            Task { await controller.loadEnglishCalendar() }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        Button("去词库选词") {
                            controller.isMultiSelectingWords = true
                            controller.screen = .cards
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }

                    if let todayActual = controller.snapshot?.calendarToday?.actual, todayActual.sessionCount > 0 {
                        let accStr = todayActual.accuracy.map { String(format: " · 正确率 %.0f%%", $0) } ?? ""
                        let unitStr = (todayActual.unitLabels ?? []).isEmpty ? "" : " · \((todayActual.unitLabels ?? []).joined(separator: "、"))"
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(accent)
                            Text("今日已完成 \(todayActual.sessionCount) 场正式考核（\(todayActual.totalCount) 词 · 对 \(todayActual.correctCount) / 错 \(todayActual.wrongCount)\(accStr)\(unitStr)）")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(2)
                            Spacer()
                            Button("看回顾") {
                                controller.screen = .calendar
                                Task { await controller.loadEnglishCalendar() }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding(10)
                        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }

                    if activities.isEmpty {
                        fallbackDueCard
                    } else {
                        VStack(spacing: 10) {
                            let paired = activities.filter { ["en_to_zh", "zh_to_en", "listen_to_zh", "dictation"].contains($0.stepKey) }
                            if paired.count == 4, let paper = paired.first(where: { $0.isPaperDictation }),
                               paired.allSatisfy({ $0.wordIds == paper.wordIds }) {
                                HStack {
                                    Text("四项共用 \(paper.totalCount) 个四会词")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    Spacer()
                                    Button("查看完整词单") { showingPaperWords = true }
                                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                        .popover(isPresented: $showingPaperWords) {
                                            paperWordProgress(steps: paired, ids: paper.wordIds)
                                        }
                                }
                            }
                            ForEach(Array(activities.enumerated()), id: \.element.id) { idx, activity in
                                studyActivityRow(index: idx + 1, activity: activity, isNext: nextPending?.id == activity.id)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)

                // Right: Quick lookup
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("随手查词")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("输入生词查询，查完自动存入「查词本」")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    HStack(spacing: 8) {
                        TextField("输入英文单词，如 calendar", text: $controller.lookupQuery)
                            .textFieldStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
                            )
                            .onSubmit {
                                Task { await controller.performLookup() }
                            }
                        Button {
                            Task { await controller.performLookup() }
                        } label: {
                            Text(controller.isLookingUp ? "查询中" : "查词")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isLookingUp)
                    }

                    if let result = controller.lookupResult {
                        XiaoyaHairlineDivider()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                EnglishWordWithSyllablesView(
                                    word: result.word.word,
                                    chunks: result.word.displayChunks,
                                    accent: accent,
                                    wordFontSize: XiaoyaType.cardTitle,
                                    syllableSize: .mini,
                                    onTapChunk: { _ in controller.speakWord(result.word.word) }
                                )
                                if !result.word.phoneticUs.isEmpty {
                                    Text(result.word.phoneticUs)
                                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                                Spacer()
                                Text(result.isNew && result.saved ? "已存查词本" : "已在词库")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            }
                            Text("\(result.word.primaryPos) \(result.word.zhSummary)")
                                .font(XiaoyaType.rounded(XiaoyaType.body))
                                .foregroundStyle(XiaoyaPalette.ink)
                            HStack(spacing: 8) {
                                Button {
                                    controller.speakWord(result.word.word)
                                } label: {
                                    Label("美音", systemImage: "speaker.wave.2")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                                Button {
                                    controller.openLookupInCards()
                                } label: {
                                    Text("看词卡")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                                Button {
                                    let preload = result.word.word
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                                        windowManager.launch(appId: XiaoyaBuiltInAppID.englishWordHelper)
                                    }
                                    XiaoyaOSKernel.shared.englishWord.lookupText(preload)
                                } label: {
                                    Text("完整词典")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                        }
                    } else {
                        Button {
                            let typed = controller.lookupQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                                windowManager.launch(appId: XiaoyaBuiltInAppID.englishWordHelper)
                            }
                            if !typed.isEmpty {
                                XiaoyaOSKernel.shared.englishWord.lookupText(typed)
                            }
                        } label: {
                            Label("打开完整词典（中英互查 · 语音）", systemImage: "text.book.closed")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
                .frame(width: 348, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }

            // Full-width Quick Wordbook Dictation Launcher so Today never feels empty
            quickWordbookDictationCard
        }
    }

    private var quickWordbookDictationCard: some View {
        let pool = controller.visibleWordbooks.isEmpty ? controller.wordbooks : controller.visibleWordbooks
        let featuredBooks = Array(pool.prefix(5))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("从词库直接选词开默")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("不用等家长建计划，挑一本教材和单元就能马上开始纸上默写")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                EnglishSourcePickerButton(
                    study: controller,
                    training: controller.training,
                    accent: accent,
                    reloadOnSelect: false
                )
            }

            if !featuredBooks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("常用教材")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        ForEach(featuredBooks) { wb in
                            let isSelected: Bool = {
                                if case let .wordbook(bookId, _, _, _) = controller.training.source {
                                    return bookId == wb.id
                                }
                                return false
                            }()
                            Button {
                                controller.training.source = .wordbook(
                                    bookId: wb.id,
                                    bookCode: wb.code,
                                    title: wb.title,
                                    unitTag: ""
                                )
                            } label: {
                                Text("\(wb.title)（\(wb.wordCount)）")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: isSelected ? .semibold : .medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(isSelected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                    .background(isSelected ? accent.opacity(0.13) : XiaoyaPalette.subtleSurface, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(isSelected ? accent.opacity(0.45) : .clear, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(EnglishTrainingHoverStyle())
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    ForEach([10, 20, 40], id: \.self) { count in
                        let active = quickDictationLimit == count
                        Button {
                            quickDictationLimit = count
                        } label: {
                            Text(count == 40 ? "最多40词" : "\(count)词")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                .background(active ? XiaoyaPalette.cardSurface : .clear, in: Capsule())
                        }
                        .buttonStyle(EnglishTrainingHoverStyle())
                    }
                }
                .padding(3)
                .background(XiaoyaPalette.subtleSurface, in: Capsule())

                HStack(spacing: 3) {
                    ForEach([("zh", "念中文"), ("en", "念英文")], id: \.0) { modeId, title in
                        let active = controller.dictationPromptMode == modeId
                        Button {
                            controller.dictationPromptMode = modeId
                        } label: {
                            Text(title)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                .background(active ? XiaoyaPalette.cardSurface : .clear, in: Capsule())
                        }
                        .buttonStyle(EnglishTrainingHoverStyle())
                    }
                }
                .padding(3)
                .background(XiaoyaPalette.subtleSurface, in: Capsule())

                Spacer()

                Button("去词库逐词浏览") {
                    controller.screen = .cards
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button {
                    launchQuickWordbookDictation()
                } label: {
                    Label("按所选开默", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
    }

    private func launchQuickWordbookDictation() {
        let limit = min(40, max(1, quickDictationLimit))
        switch controller.training.source {
        case let .wordbook(_, bookCode, title, unitTag):
            let scope = EnglishPlanScope(
                book: bookCode,
                units: unitTag.isEmpty ? nil : [unitTag],
                orderMode: "random",
                limit: limit,
                includeMastered: true
            )
            let label = unitTag.isEmpty ? "\(title) 随机\(limit)词" : "\(title) · \(unitTag) 随机\(limit)词"
            Task {
                await controller.startDictation(kind: "dictation_once", scope: scope, title: label)
            }
        case .wrongOnly:
            let scope = EnglishPlanScope(orderMode: "random", limit: limit, onlyWrong: true, includeMastered: false)
            Task {
                await controller.startDictation(kind: "dictation_once", scope: scope, title: "错词本 随机\(limit)词")
            }
        case .lookup:
            let ids = controller.words.filter { $0.sourceType == "lookup" }.map(\.id).shuffled()
            let scope = EnglishPlanScope(wordIds: Array(ids.prefix(limit)), includeMastered: true)
            Task {
                await controller.startDictation(kind: "dictation_once", scope: scope, title: "查词本 随机\(limit)词")
            }
        case .smartDue:
            if let first = controller.wordbooks.first {
                let scope = EnglishPlanScope(book: first.code, orderMode: "random", limit: limit, includeMastered: true)
                Task {
                    await controller.startDictation(kind: "dictation_once", scope: scope, title: "\(first.title) 随机\(limit)词")
                }
            } else {
                Task {
                    await controller.startTodayPaperDictation()
                }
            }
        case let .merged(sources):
            var groups: [EnglishPlanScope] = []
            for sub in sources {
                switch sub {
                case let .wordbook(_, bookCode, _, unitTag):
                    groups.append(EnglishPlanScope(
                        book: bookCode,
                        units: unitTag.isEmpty ? nil : [unitTag],
                        includeMastered: true
                    ))
                case .wrongOnly:
                    groups.append(EnglishPlanScope(onlyWrong: true, includeMastered: false))
                case .lookup:
                    let ids = controller.words.filter { $0.sourceType == "lookup" }.map(\.id)
                    if !ids.isEmpty {
                        groups.append(EnglishPlanScope(wordIds: ids, includeMastered: true))
                    }
                default:
                    break
                }
            }
            let scope = EnglishPlanScope(groups: groups.isEmpty ? nil : groups, orderMode: "random", limit: limit, includeMastered: true)
            let label = "\(controller.training.source.label) 随机\(limit)词"
            Task {
                await controller.startDictation(kind: "dictation_once", scope: scope, title: label)
            }
        }
    }

    private var fallbackDueCard: some View {
        let c = controller.counts
        let calDay = controller.snapshot?.calendarToday
        let todaySlots = (calDay?.slots ?? []).filter { $0.status == "pending" }
        let calCounts = calDay?.counts
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(todaySlots.isEmpty ? "今日日历队列（四会）" : XiaoyaTextSanitizer.clean(todaySlots.map(\.title).joined(separator: "、")))
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .lineLimit(2)
                Spacer()
                Text("待默 \(c.due) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
            }
            if let cc = calCounts, cc.total > 0 {
                let parts: [String] = [
                    cc.pinned > 0 ? "家长指定 \(cc.pinned) 词" : nil,
                    cc.wrong > 0 ? "错词巩固 \(cc.wrong) 词" : nil,
                    cc.newLearn > 0 ? "新学批次 \(cc.newLearn) 词" : nil,
                    cc.review > 0 ? "艾宾浩斯复习 \(cc.review) 词" : nil,
                ].compactMap { $0 }
                Text(parts.isEmpty ? "同步自 28 天英文动态日历。" : "今日构成：\(parts.joined(separator: " · "))")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            } else {
                Text("今日日历已清空；也可前往「28 天日历」制定新学计划，或去「全部词库」自由选词开默。")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            HStack(spacing: 8) {
                Button("先去词库预习") {
                    controller.screen = .cards
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                if !controller.paperActivities.isEmpty {
                    Button("开始纸上默写") {
                        Task { await controller.startTodayPaperDictation() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                } else {
                    Button("去词库选词开默") {
                        controller.screen = .cards
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func dailyPlanCard(_ plan: EnglishDictationPlan) -> some View {
        let done = plan.completedToday ?? false
        let wordCount = plan.matchedCount ?? plan.dailyCount
        let preview = (plan.previewWords ?? []).joined(separator: "、")
        let orderText = plan.scope?.orderMode == "random" ? "随机出词" : "按顺序推进"
        let promptText = plan.promptMode == "en" ? "念英文" : "念中文"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(done ? accent : XiaoyaPalette.statusAmber)
                    .frame(width: 7, height: 7)
                Text("日常默写")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                Text(plan.title)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                let poolNote = (plan.poolCount ?? 0) > wordCount ? "（池\(plan.poolCount ?? 0)词）" : ""
                Text(done ? "今日已完成" : "\(wordCount) 词\(poolNote) · \(promptText)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(done ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
            }

            Text("遗忘曲线错词优先 + \(orderText)\(preview.isEmpty ? "" : " · 含：\(preview)…")")
                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .lineLimit(2)

            HStack(spacing: 8) {
                Button("先看词预习") {
                    let targetBook = plan.scope?.book ?? plan.scope?.groups?.first(where: { !($0.book ?? "").isEmpty })?.book
                    let targetUnit = plan.scope?.units?.first ?? plan.scope?.unitLessons?.first?.unit ?? ""
                    if let book = targetBook, !book.isEmpty {
                        controller.openWordbankForScope(bookCode: book, unitTag: targetUnit)
                    } else {
                        controller.screen = .cards
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button(done ? "再默一轮" : "开始纸上默写") {
                    Task {
                        await controller.startDictation(
                            kind: "dictation_daily",
                            planId: plan.id,
                            title: plan.title,
                            promptModeOverride: plan.promptMode
                        )
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !done, compact: true))
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { XiaoyaHairlineDivider() }
    }

    private func reviewPlanCard(_ rp: EnglishReviewPlan) -> some View {
        let done = rp.status == "completed" || (rp.completedToday ?? false)
        let isQuick = rp.mode == "quick_zh" || rp.mode == "quick_en"
        let modeDesc: String = {
            if rp.mode == "quick_zh" { return "看英选义（三选一）" }
            if rp.mode == "quick_en" { return "听音选词（三选一）" }
            return rp.promptMode == "en" ? "纸上默写 · 念英文" : "纸上默写 · 念中文"
        }()
        let preview = (rp.previewWords ?? []).joined(separator: "、")

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(done ? accent : XiaoyaPalette.statusAmber)
                    .frame(width: 7, height: 7)
                Text("今日指定复习")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                Text(rp.title)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                let rpCount = rp.matchedCount ?? 0
                let rpPoolNote = (rp.poolCount ?? 0) > rpCount ? "（池\(rp.poolCount ?? 0)词）" : ""
                Text(done ? "已完成" : "\(rpCount) 词\(rpPoolNote) · \(modeDesc)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(done ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
            }

            if !preview.isEmpty {
                Text("包含词汇：\(preview)…")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                if let book = rp.scope?.book, !book.isEmpty {
                    Button("看本范围单词") {
                        controller.openWordbankForScope(bookCode: book, unitTag: rp.scope?.units?.first ?? "")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

                Button(done ? "再练一次" : (isQuick ? "开始快速复习" : "开始纸上默写")) {
                    Task {
                        if isQuick {
                            await controller.startQuickQuiz(
                                mode: rp.mode == "quick_en" ? .zhAudioToEn : .enToZh,
                                reviewPlanId: rp.id,
                                title: rp.title
                            )
                        } else {
                            await controller.startDictation(
                                kind: "review_plan",
                                reviewPlanId: rp.id,
                                title: rp.title,
                                promptModeOverride: rp.promptMode
                            )
                        }
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !done, compact: true))
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { XiaoyaHairlineDivider() }
    }

    private func activitySymbol(for mode: String) -> String {
        switch mode {
        case "en_to_zh", "quick_zh": return "text.book.closed"
        case "zh_to_en": return "character.book.closed"
        case "listen_to_zh", "listen_to_en", "quick_en": return "ear.and.waveform"
        case "recognition": return "headphones"
        default: return "pencil.and.outline"
        }
    }

    private func paperWordProgress(steps: [EnglishStudyActivity], ids: [String]) -> some View {
        let words = Dictionary(controller.words.map { ($0.id, $0.word) }, uniquingKeysWith: { first, _ in first })
        let pending = steps.map { Set($0.remainingWordIds) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日纸默词单 · \(ids.count) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                Spacer()
                Button("完成") { showingPaperWords = false }
            }
            HStack {
                Text("单词")
                Spacer()
                ForEach(steps) { step in Text(step.title).frame(width: 68) }
            }
            .foregroundStyle(XiaoyaPalette.secondaryInk)
            XiaoyaHairlineDivider()
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(ids, id: \.self) { id in
                        HStack {
                            Text(words[id] ?? "待刷新")
                            Spacer()
                            ForEach(steps.indices, id: \.self) { index in
                                let done = !pending[index].contains(id)
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(done ? accent : XiaoyaPalette.tertiaryInk)
                                    .frame(width: 68)
                                    .accessibilityLabel(steps[index].title + (done ? "已练" : "待练"))
                            }
                        }
                    }
                }
            }
            .frame(height: CGFloat(min(12, ids.count)) * 30)
        }
        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
        .foregroundStyle(XiaoyaPalette.ink)
        .padding(18)
        .frame(width: 510)
    }

    private func studyActivityRow(index: Int, activity: EnglishStudyActivity, isNext: Bool) -> some View {
        let done = activity.isCompleted
        let displayCount = activity.usesLegacyPlanQueue ? activity.remainingCount : activity.launchWordIds.count
        let countBadgeText = done
            ? "已完成 \(activity.totalCount) 词"
            : (activity.completedCount > 0 ? "共 \(activity.totalCount) 词 · 待练 \(activity.remainingCount)" : "共 \(activity.totalCount) 词")
        let previewBase = activity.previewWords.prefix(8).joined(separator: " · ")
        let preview: String = {
            guard !previewBase.isEmpty else { return "" }
            if !done && activity.remainingCount > activity.previewWords.prefix(8).count {
                return "\(previewBase) 等 \(activity.remainingCount) 词"
            }
            return previewBase
        }()

        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(done ? accent.opacity(0.16) : (isNext ? accent : XiaoyaPalette.subtleSurface))
                    .frame(width: 26, height: 26)
                if done {
                    Image(systemName: "checkmark")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                } else {
                    Text("\(index)")
                        .font(XiaoyaType.mono(XiaoyaType.floor, weight: .bold))
                        .foregroundStyle(isNext ? XiaoyaAccentContrast(accent).onFill : XiaoyaPalette.secondaryInk)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(activity.title)
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(done ? XiaoyaPalette.secondaryInk : XiaoyaPalette.ink)
                    Text(countBadgeText)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(done ? XiaoyaPalette.tertiaryInk : XiaoyaAccentContrast(accent).onPaper)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            (done ? XiaoyaPalette.subtleSurface : accent.opacity(0.12)),
                            in: Capsule()
                        )
                    if activity.mode == "dictation" {
                        Text("仅四会")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    } else if activity.threeSkillsCount > 0 && activity.fourSkillsCount > 0 {
                        Text("四会 \(activity.fourSkillsCount) + 三会 \(activity.threeSkillsCount)")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
                Text(activity.subtitle)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
                if !preview.isEmpty {
                    Text(preview)
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                Task { await controller.startStudyActivity(activity) }
            } label: {
                Text(done ? "再练 \(displayCount) 词" : (activity.completedCount > 0 ? "继续 \(displayCount) 词" : "开始 \(displayCount) 词"))
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: isNext && !done, compact: true))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            done ? XiaoyaPalette.warmPaper.opacity(0.65) : (isNext ? accent.opacity(0.06) : XiaoyaPalette.warmPaper),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isNext && !done ? accent.opacity(0.45) : XiaoyaPalette.hairline, lineWidth: 1)
        )
    }
}

// MARK: - English sidebar

private struct EnglishStudyGroupedSidebar: View {
    @ObservedObject var controller: EnglishStudyController
    let onRequestParentPin: (@escaping @MainActor (Bool) -> Void) -> Void
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    @AppStorage("english.sidebar.quickExpanded.v2") private var quickExpanded = false
    @AppStorage("english.sidebar.specializedExpanded") private var specializedExpanded = false

    @State private var editingShortcuts = false

    private var coreItems: [XiaoyaWindowSidebarItem] {
        [
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.today.sidebarId,
                title: "今日学习",
                symbol: "sun.max",
                badgeCount: controller.todayPendingTaskCount,
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.calendar.sidebarId,
                title: "默写日历",
                symbol: "calendar",
                badgeCount: controller.englishCalendar?.overview.missedSlots.count ?? 0,
                badgeIsWarning: (controller.englishCalendar?.overview.missedSlots.count ?? 0) > 0
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.dictation.sidebarId,
                title: "纸上默写",
                symbol: "pencil.and.outline",
                badgeCount: controller.paperActivities.reduce(0) { $0 + $1.remainingCount },
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.cards.sidebarId, title: "词库管理", symbol: "books.vertical"
            ),
        ]
    }

    var body: some View {
        let shortcuts = controller.sidebarShortcuts
        let showingBook = controller.screen == .cards && !controller.isShowingFullBookshelf
            && shortcuts.contains { $0.id == controller.selectedCatalogKey }
        let selectedId = showingBook ? controller.selectedCatalogKey : controller.screen.sidebarId
        XiaoyaWindowSidebarContainer(
            content: {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("日常学习")
                        ForEach(coreItems) { item in
                            XiaoyaWindowSidebarRow(
                                item: item,
                                isSelected: item.id == selectedId,
                                accent: accent
                            ) {
                                selectSidebarItem(item.id)
                            }
                        }
                    }

                    shortcutSection(shortcuts, selectedId: selectedId)
                    trainingSection(.quick, expanded: $quickExpanded)
                    trainingSection(.specialized, expanded: $specializedExpanded)

                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("趣味挑战")
                        ForEach([
                            XiaoyaWindowSidebarItem(
                                id: EnglishStudyScreen.challenge.sidebarId,
                                title: "连击闯关",
                                symbol: "bolt.fill"
                            ),
                            XiaoyaWindowSidebarItem(
                                id: EnglishStudyScreen.questMap.sidebarId,
                                title: "寻宝三连关",
                                symbol: "map.fill"
                            ),
                        ]) { item in
                            XiaoyaWindowSidebarRow(
                                item: item,
                                isSelected: item.id == selectedId,
                                accent: accent
                            ) {
                                selectSidebarItem(item.id)
                            }
                        }
                    }

                }
            },
            footer: {
                XiaoyaWindowSidebarFooterAction(title: "家长管理", symbol: "lock.shield", accent: accent) {
                    let owner = controller.ownerKey
                    onRequestParentPin { granted in
                        guard granted, owner == controller.ownerKey else { return }
                        controller.stopSpeech()
                        controller.isShowingParentManagement = true
                    }
                }
            }
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await controller.refreshSidebarShortcuts() }
        }
        .sheet(isPresented: $editingShortcuts) {
            EnglishShortcutPicker(controller: controller, accent: accent)
        }
        .sheet(isPresented: $controller.isShowingParentManagement) {
            EnglishParentManagement(controller: controller, accent: accent)
        }
    }

    private func shortcutSection(_ items: [EnglishSidebarShortcut], selectedId: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if items.isEmpty {
                XiaoyaWindowSidebarRow(
                    item: XiaoyaWindowSidebarItem(id: "addShortcut", title: "添加快捷入口", symbol: "plus.circle"),
                    isSelected: false, accent: accent
                ) { editingShortcuts = true }
            } else {
                XiaoyaWindowSidebarSectionHeader("快捷入口") {
                    Button("编辑") { editingShortcuts = true }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        .accessibilityLabel("编辑快捷入口")
                }
                ForEach(items) { shortcut in
                    let mistakes = shortcut == .mistakes
                    XiaoyaWindowSidebarRow(
                        item: XiaoyaWindowSidebarItem(
                            id: shortcut.id, title: shortcut.title, symbol: mistakes ? "book.closed" : "book",
                            badgeCount: mistakes ? controller.mistakeWords.count : 0, badgeIsWarning: mistakes
                        ),
                        isSelected: mistakes ? controller.screen == .mistakes : selectedId == shortcut.id,
                        accent: accent
                    ) { controller.openSidebarShortcut(shortcut) }
                    .help(shortcut.title)
                    .contextMenu {
                        Button("从侧边栏移除") {
                            Task { await controller.saveSidebarShortcuts(adding: [], removing: [shortcut.id]) }
                        }
                        .disabled(controller.isSavingShortcuts)
                    }
                }
            }
        }
    }

    private func trainingSection(_ group: EnglishTrainingGroup, expanded: Binding<Bool>) -> some View {
        let kinds = group == .quick ? EnglishTrainingKind.quickKinds : EnglishTrainingKind.specializedKinds
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                expanded.wrappedValue.toggle()
            } label: {
                XiaoyaWindowSidebarSectionHeader(group.title) {
                    Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .padding(.top, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded.wrappedValue ? "已展开" : "已折叠")
            if expanded.wrappedValue {
                ForEach(kinds) { kind in
                    let done = training.todayCount(for: kind)
                    let badge = group == .quick ? (done > 0 ? "\(done)" : nil) : "\(min(done, kind.dailyGoal))/\(kind.dailyGoal)"
                    XiaoyaWindowSidebarRow(
                        item: XiaoyaWindowSidebarItem(id: kind.rawValue, title: kind.title, symbol: kind.symbol,
                                                    badgeText: badge, badgeIsAccent: done >= kind.dailyGoal),
                        isSelected: controller.screen == .training(kind),
                        accent: accent
                    ) { selectSidebarItem(kind.rawValue) }
                }
            }
        }
    }

    private func selectSidebarItem(_ nextId: String) {
        controller.training.stopAllActivity()
        controller.stopSpeech()
        guard let next = EnglishStudyScreen(rawValueOrSidebarId: nextId) else { return }
        switch next {
        case .today:
            controller.screen = .today
        case .calendar:
            controller.screen = .calendar
            Task { await controller.loadEnglishCalendar(startDay: controller.calendarStartDay) }
        case .mistakes:
            controller.screen = .mistakes
        case .cards:
            controller.screen = .cards
            if controller.sidebarKeys.contains(controller.selectedCatalogKey) {
                controller.isShowingFullBookshelf = true
            } else if controller.catalogWords.isEmpty {
                Task { await controller.loadCatalogEntries(resetOffset: false) }
            }
        case .dictation:
            controller.screen = .dictation
        case .recognitionCheck:
            controller.screen = .recognitionCheck
        case .challenge:
            controller.screen = .challenge
        case .questMap:
            controller.screen = .questMap
        case let .training(kind):
            controller.openTraining(kind)
        }
    }
}

private struct EnglishShortcutPicker: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var initial: [String] = []
    @State private var selected: [String] = []
    @State private var loading = true
    @State private var errorMessage: String?

    private var choices: [EnglishSidebarShortcut] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return EnglishSidebarShortcut.choices(in: controller.wordbooks).filter { item in
            if term.isEmpty || item.title.localizedCaseInsensitiveContains(term) { return true }
            if case let .book(book) = item { return book.code.localizedCaseInsensitiveContains(term) }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("侧边栏快捷入口")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                Button(controller.isSavingShortcuts ? "保存中…" : "完成") {
                    Task { await save() }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                .disabled(loading)
            }
            Text("勾选错题本或常用词书，按勾选顺序显示在左侧。")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            TextField("搜索书名或编号", text: $search)
                .textFieldStyle(.roundedBorder)
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if choices.isEmpty { Text("没有匹配的入口") }
                        ForEach(choices) { item in
                            Toggle(isOn: Binding(
                                get: { selected.contains(item.id) },
                                set: { enabled in
                                    selected.removeAll { $0 == item.id }
                                    if enabled { selected.append(item.id) }
                                }
                            )) {
                                HStack {
                                    Text(item.title).lineLimit(2)
                                    Spacer()
                                    if case let .book(book) = item {
                                        Text("\(book.wordCount) 词")
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            .font(XiaoyaType.rounded(XiaoyaType.floor))
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                            .padding(10)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(XiaoyaPalette.statusCoral)
            }
        }
        .padding(22)
        .frame(width: 460, height: 480)
        .background(XiaoyaPalette.stagePaper)
        .disabled(controller.isSavingShortcuts)
        .interactiveDismissDisabled(controller.isSavingShortcuts)
        .onChange(of: controller.ownerKey) { _, _ in dismiss() }
        .task {
            await controller.refreshSidebarShortcuts()
            guard !Task.isCancelled else { return }
            initial = controller.sidebarShortcuts.map(\.id)
            selected = initial
            loading = false
        }
    }

    private func save() async {
        let add = selected.filter { !initial.contains($0) }
        let remove = initial.filter { !selected.contains($0) }
        if add.isEmpty && remove.isEmpty {
            dismiss()
        } else if await controller.saveSidebarShortcuts(adding: add, removing: remove) {
            dismiss()
        } else {
            errorMessage = controller.statusBanner ?? "保存失败，请重试。"
        }
    }
}

private extension EnglishStudyScreen {
    init?(rawValueOrSidebarId id: String) {
        self.init(sidebarId: id)
    }
}
