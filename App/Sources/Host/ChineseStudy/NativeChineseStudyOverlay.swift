import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform

/// Pure-kid floating Liquid Glass native app for 「小芽语文 · 默写与练字」.
/// Designed to match Xiaoya OS flagship visual craft: luminous morning-paper cards over native Liquid Glass,
/// bespoke vector sprout & icon medallions, zero raw system form clutter, and effortless 2-step kid flows.
@MainActor
struct NativeChineseStudyOverlay: View {
    @ObservedObject var controller: ChineseStudyController
    @ObservedObject private var growth = XiaoyaOSKernel.shared.growth
    let accent: Color
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wordBankFilter: WordBankFilter = .all
    @State private var recitationCategoryFilter: ChineseRecitationCategory? = nil
    @State private var openTipDimension: HandwritingDimension? = nil
    @State private var showParentNotePopover: Bool = false

    private enum WordBankFilter: String, CaseIterable {
        case all = "全部"
        case learning = "新学"
        case reviewing = "巩固中"
        case mastered = "已掌握"
        case pests = "错字虫"
    }

    // Harmonized OS Palette (Single-Accent Restrained Morning-Paper Craft)
    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let paperBg = XiaoyaPalette.stagePaper
    private let warmPaper = XiaoyaPalette.warmPaper
    private let warmAmber = XiaoyaPalette.statusAmber
    private let coralRed = XiaoyaPalette.statusCoral
    private var skyBlue: Color { accent }

    private var brandGreen: Color { accent }

    private var topSegmentItems: [XiaoyaSegmentItem] {
        let dueRec = controller.recitationPendingDueCount
        let wordCount = controller.snapshot.words.filter { $0.status != .ignored }.count
        return [
            XiaoyaSegmentItem(id: "home", title: "今日功课", symbol: "sun.max"),
            XiaoyaSegmentItem(
                id: "recitation",
                title: dueRec > 0 ? "诗文背默 (\(dueRec))" : "诗文背默",
                symbol: "text.book.closed"
            ),
            XiaoyaSegmentItem(id: "handwriting", title: "练字打分", symbol: "pencil.and.outline"),
            XiaoyaSegmentItem(
                id: "wordBank",
                title: wordCount > 0 ? "词库 (\(wordCount))" : "词库",
                symbol: "books.vertical"
            ),
        ]
    }

    private var selectedSegmentId: String {
        switch controller.screen {
        case .home: return "home"
        case .recitation: return "recitation"
        case .handwriting: return "handwriting"
        case .wordBank: return "wordBank"
        case .dictation: return "home"
        }
    }

    var body: some View {
        XiaoyaOverlayShell(
            title: "小芽语文",
            subtitle: "字词 · 诗文 · 练字",
            emblemText: "芽",
            accent: brandGreen,
            maxWidth: 1040,
            maxHeight: 690,
            usePaperStage: true,
            stagePadding: 20,
            toastMessage: controller.statusBanner,
            closeHelp: "关闭小芽语文",
            onClose: closeOverlay,
            center: {
                topCenterNavigation
            },
            trailing: {
                let g = growth.snapshot
                HStack(spacing: 8) {
                    Label("\(g.fertilizerBalance)", systemImage: "leaf")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .help("成长肥料 \(g.fertilizerBalance) 袋")
                    XiaoyaHairlineDivider(vertical: true)
                        .frame(height: 11)
                    Label("\(g.outfitTickets)", systemImage: "ticket")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .help("大饼装扮礼券 \(g.outfitTickets) 张")
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .xiaoyaFrostedHUD(in: Capsule())
            },
            content: {
                Group {
                    if let word = controller.inspectingStrokeWord {
                        ChineseStudyStrokeOverlay(
                            wordText: word,
                            accent: brandGreen,
                            onSpeak: { text in controller.speakPlainText(text) },
                            onClose: { controller.inspectingStrokeWord = nil }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    } else if controller.showWordEntrySheet {
                        kidWordEntryOverlay
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    } else if controller.showTodayDictationReport {
                        todayDictationReportOverlay
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    } else {
                        switch controller.screen {
                        case .home:
                            homeCanvasView
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        case .dictation:
                            dictationStageView
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        case .recitation:
                            recitationWorkspaceView
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        case .handwriting:
                            handwritingWorkspaceView
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        case .wordBank:
                            wordBankWorkspaceView
                                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        }
                    }
                }
            },
            overlayLayer: {
                if let visual = controller.aiGradingVisual {
                    aiGradingVisualOverlay(visual)
                        .transition(.opacity)
                } else if controller.isRunningAI {
                    aiThinkingOverlay
                        .transition(.opacity)
                } else if let mode = controller.activeCaptureMode {
                    ZStack {
                        Color.black.opacity(0.28)
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        XiaoyaDeskCaptureSheet(
                            title: captureTitle(for: mode),
                            subtitle: captureSubtitle(for: mode),
                            allowROICrop: mode == .extractWords,
                            confirmButtonTitle: mode == .extractWords ? "识别框选词语" : "交给小芽 AI 批改",
                            onCaptured: { photo in
                                controller.handleCapturedPhoto(photo, mode: mode)
                            },
                            onCancel: {
                                controller.activeCaptureMode = nil
                            }
                        )
                    }
                    .transition(.opacity)
                }
            }
        )
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.screen)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.dictationPhase)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.recitationPhase)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.recitationMode)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.handwritingStep)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.showWordEntrySheet)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.showTodayDictationReport)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.inspectingStrokeWord)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: controller.statusBanner)
        .sheet(isPresented: $controller.showWorksheetPrintSheet) {
            ChineseStudyWorksheetPreviewSheet(
                items: controller.todayDictationItems,
                day: controller.snapshot.day,
                fixRuleHint: controller.activeYesterdayFix?.fixChar.tomorrowRule,
                onDismiss: { controller.showWorksheetPrintSheet = false }
            )
        }
        .task {
            await controller.loadAndRefresh()
        }
        .onDisappear {
            controller.cleanupOnClose()
        }
        .onKeyPress(.space) {
            guard controller.screen == .dictation, controller.dictationPhase == .speak else { return .ignored }
            if controller.snapshot.rules.dictationAdvanceMode == .manual {
                controller.moveToNextWord()
            } else {
                controller.togglePlayOrSpeakCurrent()
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "rR")) { _ in
            guard controller.screen == .dictation, controller.dictationPhase == .speak else { return .ignored }
            controller.presentCurrentWorkoutItem(autoAdvanceAfter: false)
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "vV")) { _ in
            guard controller.screen == .dictation, controller.dictationPhase == .speak else { return .ignored }
            controller.peekWordForThreeSeconds()
            return .handled
        }
    }

    private func closeOverlay() {
        controller.cleanupOnClose()
        onClose()
    }

    // MARK: - Unified Top Center Navigation

    @ViewBuilder
    private var topCenterNavigation: some View {
        if let strokeWord = controller.inspectingStrokeWord {
            subpageReturnBar(backLabel: "返回", title: "怎么写「\(strokeWord)」") {
                controller.inspectingStrokeWord = nil
            }
        } else if controller.showWordEntrySheet {
            subpageReturnBar(backLabel: "回到今日功课", title: "添加新词") {
                closeWordEntryModal()
            }
        } else if controller.showTodayDictationReport {
            subpageReturnBar(backLabel: "回到今日功课", title: "今日默写情况") {
                controller.showTodayDictationReport = false
            }
        } else if controller.screen == .dictation {
            subpageReturnBar(
                backLabel: "回到今日功课",
                title: controller.isComebackSession ? "错词翻盘听写" : "今日纸笔听写"
            ) {
                controller.stopDictationPlayback()
                controller.screen = .home
            }
        } else {
            XiaoyaSegmentedControl(
                items: topSegmentItems,
                selectedId: selectedSegmentId,
                accent: brandGreen
            ) { nextId in
                switch nextId {
                case "home":
                    controller.stopDictationPlayback()
                    controller.stopRecitationPlayback()
                    controller.stopVoiceNoteCapture()
                    controller.screen = .home
                case "recitation":
                    controller.openRecitationWorkspace()
                case "handwriting":
                    controller.stopRecitationPlayback()
                    controller.startHandwritingCheck()
                case "wordBank":
                    controller.stopDictationPlayback()
                    controller.stopRecitationPlayback()
                    controller.stopVoiceNoteCapture()
                    controller.screen = .wordBank
                default:
                    break
                }
            }
        }
    }

    private func subpageReturnBar(backLabel: String, title: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: action) {
                Label(backLabel, systemImage: "chevron.left")
            }
            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandGreen, compact: true))

            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.72), in: Capsule())
        }
    }

    // MARK: - Screen 1: Kid-First Morning-Paper Home (Clear 3-Step Checklist, Zero Clutter)

    private var recommendedHomeCardStep: Int {
        if !controller.snapshot.todaySession.submitted { return 1 }
        if !controller.isRecitationHomeDone { return 2 }
        if !controller.snapshot.todayHandwriting.selfSubmitted { return 3 }
        return 0
    }

    private var homeCanvasView: some View {
        let done = controller.completedHomeTasks
        let total = controller.totalHomeTasks
        let allDone = done >= total
        let nextStep = controller.recommendedHomeNextStep

        return VStack(spacing: 16) {
            // 1. Unboxed Editorial Hero Strip (Lets the 3 stationery cards shine without box-stacking)
            HStack(alignment: .center, spacing: 14) {
                ChineseGrowingSproutArt(done: done, total: total, accent: brandGreen)
                    .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Text(
                            allDone
                                ? "今天的 3 项功课已全部完成"
                                : (done == 0 ? "今天做好这 3 件事，小芽就开花" : "已经完成 \(done) / \(total) 件，继续加油")
                        )
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                        .lineLimit(1)

                        if controller.snapshot.todayHandwriting.parentReviewed,
                           !controller.snapshot.todayHandwriting.parentNote.isEmpty {
                            Button {
                                showParentNotePopover.toggle()
                            } label: {
                                Label("爸妈表扬信", systemImage: "envelope.open")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: true, compact: true))
                            .popover(isPresented: $showParentNotePopover) {
                                let pScore = controller.snapshot.todayHandwriting.parentTotal ?? controller.snapshot.todayHandwriting.selfScores.total
                                VStack(alignment: .leading, spacing: 8) {
                                    Label("爸爸妈妈的点评（\(pScore)/25 分）", systemImage: "heart.text.square")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(brandGreen)
                                    Text(controller.snapshot.todayHandwriting.parentNote)
                                        .font(.system(size: 13, weight: .regular))
                                        .foregroundStyle(ink)
                                }
                                .padding(16)
                                .frame(width: 300)
                            }
                        }
                    }

                    // Serene unboxed inline progress breadcrumb
                    HStack(spacing: 10) {
                        homeStepInlineLabel(step: "01", title: "字词听写", done: controller.snapshot.todaySession.submitted, active: recommendedHomeCardStep == 1)
                        Text("·").foregroundStyle(XiaoyaPalette.tertiaryInk)
                        homeStepInlineLabel(step: "02", title: "诗文背默", done: controller.isRecitationHomeDone, active: recommendedHomeCardStep == 2)
                        Text("·").foregroundStyle(XiaoyaPalette.tertiaryInk)
                        homeStepInlineLabel(step: "03", title: "写字自检", done: controller.snapshot.todayHandwriting.selfSubmitted, active: recommendedHomeCardStep == 3)

                        if let activeCamp = growth.snapshot.campaigns.first(where: \.isActive),
                           let quest = activeCamp.quests.first(where: { !$0.claimed }) {
                            Text("·").foregroundStyle(XiaoyaPalette.tertiaryInk)
                            HStack(spacing: 4) {
                                Image(systemName: "gift")
                                    .font(.system(size: 10, weight: .medium))
                                Text("\(quest.currentValue)/\(quest.targetValue)")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                            }
                            .foregroundStyle(muted)
                            .help(Self.cleanDisplayText(quest.title))
                        }
                    }
                }

                Spacer(minLength: 10)

                // Single Unmistakable Primary CTA on Home Screen
                Button {
                    controller.performRecommendedHomeNextStep()
                } label: {
                    Label(nextStep.title, systemImage: nextStep.icon)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)

            XiaoyaHairlineDivider(inset: 4)

            // 2. Three Luminous Stationery Cards (Zero Nested Boxes)
            HStack(alignment: .top, spacing: 14) {
                homeDictationHeroCard
                homeRecitationHeroCard
                homeHandwritingHeroCard
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func homeStepInlineLabel(step: String, title: String, done: Bool, active: Bool) -> some View {
        HStack(spacing: 4.5) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(brandGreen)
            } else {
                Text(step)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(active ? brandGreen : XiaoyaPalette.tertiaryInk)
            }
            Text(title)
                .font(.system(size: 11.5, weight: (done || active) ? .semibold : .regular, design: .rounded))
                .foregroundStyle(done ? brandGreen : (active ? ink : muted))
        }
    }

    private func homeCardStepHeader(
        step: String,
        title: String,
        subtitle: String,
        done: Bool,
        recommended: Bool,
        statusText: String,
        statusTint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(brandGreen)
                } else {
                    Text(step)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(recommended ? brandGreen : XiaoyaPalette.tertiaryInk)
                }

                Text(title)
                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(statusText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(statusTint)
                    .lineLimit(1)
            }

            Text(subtitle)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(muted)
                .lineSpacing(2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var homeDictationHeroCard: some View {
        let items = controller.todayDictationItems
        let dictCount = items.count
        let dictDone = controller.snapshot.todaySession.submitted
        let submittedItems = controller.todaySubmittedDictationItems
        let rightCount = controller.todayDictationCorrectCount
        let wrongCount = controller.todayDictationWrongTexts.count
        let pests = growth.snapshot.activePests
        let isRec = recommendedHomeCardStep == 1

        return VStack(alignment: .leading, spacing: 14) {
            homeCardStepHeader(
                step: "01",
                title: "每日字词听写",
                subtitle: dictDone
                    ? (wrongCount == 0 ? "今天全对过关，随时可以点开看默写单" : "已完成今日听写，错词已标出可一键复测")
                    : (dictCount > 0 ? "拿好铅笔和本子，小芽逐词朗读给你听" : "开口说词语或拍课本，10 秒开始听写"),
                done: dictDone,
                recommended: isRec,
                statusText: dictDone
                    ? (submittedItems.isEmpty ? "已完成" : "对 \(rightCount)/\(submittedItems.count) 词")
                    : (dictCount > 0 ? "待听写 \(dictCount) 词" : "等你加词"),
                statusTint: dictDone ? (wrongCount == 0 ? brandGreen : warmAmber) : (isRec ? brandGreen : muted)
            )

            XiaoyaHairlineDivider()

            // Main Body: Breathing directly on luminous paper (ZERO nested boxes!)
            if dictDone && !submittedItems.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text("\(rightCount)/\(submittedItems.count)")
                                .font(.system(size: 28, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(wrongCount == 0 ? brandGreen : ink)
                            Text(wrongCount == 0 ? "全对满分" : "错 \(wrongCount) 词")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(wrongCount == 0 ? brandGreen : coralRed)
                        }
                        Spacer()
                        Button {
                            controller.showTodayDictationReport = true
                        } label: {
                            HStack(spacing: 3) {
                                Text("详情")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(brandGreen)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }

                    // Clean 2-column notebook word ledger (no mini boxes!)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 9) {
                        ForEach(Array(submittedItems.prefix(6).enumerated()), id: \.offset) { _, entry in
                            let isWrong = entry.kidWrong || entry.parentOverrideWrong
                            HStack(spacing: 6) {
                                Image(systemName: isWrong ? "xmark" : "checkmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(isWrong ? coralRed : brandGreen.opacity(0.85))
                                Text(entry.text)
                                    .font(.custom("STKaiti", size: 16).weight(.bold))
                                    .foregroundStyle(isWrong ? coralRed : ink)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    if submittedItems.count > 6 || dictCount > 0 {
                        VStack(alignment: .leading, spacing: 4) {
                            if submittedItems.count > 6 {
                                Text("共 \(submittedItems.count) 个词，点下方默写单查看全部")
                                    .font(.system(size: 11))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                            if dictCount > 0 {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(brandGreen)
                                        .frame(width: 4.5, height: 4.5)
                                    Text("新加了 \(dictCount) 个词，可随时继续听写")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(muted)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            } else if dictCount > 0 {
                VStack(alignment: .leading, spacing: 11) {
                    if !pests.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "ant")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(coralRed)
                            Text("含 \(pests.count) 个错字虫，已排在最前面")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(coralRed)
                                .lineLimit(1)
                        }
                    }

                    HStack {
                        Text("今日词单预览")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Spacer()
                        let pCount = controller.todayPinyinItems.count
                        let poCount = controller.todayPolyphoneItems.count
                        if pCount > 0 || poCount > 0 {
                            let extraLabel = [
                                pCount > 0 ? "注音\(pCount)字" : nil,
                                poCount > 0 ? "多音字\(poCount)个" : nil
                            ].compactMap { $0 }.joined(separator: "·")
                            Text("含 \(extraLabel) · ")
                                .font(.system(size: 10.5))
                                .foregroundStyle(muted)
                        }
                        Text("共 \(dictCount) 词")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(brandGreen)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 9) {
                        ForEach(items.prefix(6)) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(XiaoyaPalette.hairline)
                                    .frame(width: 4, height: 4)
                                Text(item.pinyin.isEmpty ? "••" : item.pinyin)
                                    .font(.system(size: 12, weight: .regular, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.84))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    if !controller.todayCheckinLessonTitles.isEmpty {
                        Text("另含爸妈报词：\(controller.todayCheckinLessonTitles.joined(separator: "、"))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    ChineseTinyMatPreview(char: "词")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dictDone ? "今日听写已完成" : "今天词单还是空的")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                        Text("点下方「录生词」或「拍课本」即可开始")
                            .font(.system(size: 11.5))
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 8)
            }

            Spacer(minLength: 4)

            // Bottom Action Deck
            if dictDone && !submittedItems.isEmpty {
                HStack(spacing: 8) {
                    if dictCount > 0 {
                        Button {
                            controller.startDictation()
                        } label: {
                            Label("听写新词", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: true, compact: true))

                        Button {
                            controller.showTodayDictationReport = true
                        } label: {
                            Label("默写单", systemImage: "doc.text")
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                    } else {
                        Button {
                            controller.showTodayDictationReport = true
                        } label: {
                            Label("查看默写单", systemImage: "doc.text")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                        Button {
                            openWordEntryModal()
                        } label: {
                            Label("录生词", systemImage: "mic")
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                    }
                }
            } else if dictCount > 0 {
                HStack(spacing: 8) {
                    Button {
                        controller.startDictation()
                    } label: {
                        Label("开始听写", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: isRec, compact: true))

                    Button {
                        openWordEntryModal()
                    } label: {
                        Image(systemName: "mic")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: muted, circular: false))
                    .help("继续语音或拍照录生词")

                    Button {
                        controller.showWorksheetPrintSheet = true
                    } label: {
                        Image(systemName: "printer")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: muted, circular: false))
                    .help("打印 A4 田字格默写纸")
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        openWordEntryModal()
                    } label: {
                        Label("语音录生词", systemImage: "mic")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: isRec, compact: true))

                    Button {
                        controller.activeCaptureMode = .extractWords
                    } label: {
                        Label("拍课本", systemImage: "camera.viewfinder")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(
            cornerRadius: 20,
            padding: 20,
            borderColor: isRec ? brandGreen.opacity(0.32) : nil
        )
    }

    private var homeRecitationHeroCard: some View {
        let items = controller.recitationItems
        let dueSet = Set(controller.dueRecitationIds)
        let pendingDue = controller.recitationPendingDueCount
        let doneToday = controller.isRecitationHomeDone
        let isRec = recommendedHomeCardStep == 2

        let featured: [ChineseRecitationItem] = {
            let dueFirst = items.filter { dueSet.contains($0.id) && !controller.completedRecitationTodayIds.contains($0.id) }
            let doneList = items.filter { controller.completedRecitationTodayIds.contains($0.id) }
            let rest = items.filter { !dueSet.contains($0.id) && !controller.completedRecitationTodayIds.contains($0.id) }
            return Array((dueFirst + doneList + rest).prefix(2))
        }()

        return VStack(alignment: .leading, spacing: 14) {
            homeCardStepHeader(
                step: "02",
                title: "诗文背默",
                subtitle: doneToday
                    ? "今日必背诗文已经打卡完成，可随时温习"
                    : (pendingDue > 0 ? "先听读看译注，再拿纸做挖空或整篇默写" : "古诗、文言文与名言警句，听读默写一站练"),
                done: doneToday,
                recommended: isRec,
                statusText: doneToday
                    ? "今日已背 \(controller.completedRecitationTodayIds.count) 篇"
                    : (pendingDue > 0 ? "必背 \(pendingDue) 篇" : (items.isEmpty ? "待导入" : "共 \(items.count) 篇")),
                statusTint: doneToday ? brandGreen : (pendingDue > 0 ? warmAmber : muted)
            )

            XiaoyaHairlineDivider()

            if featured.isEmpty {
                HStack(alignment: .center, spacing: 12) {
                    ChineseTinyMatPreview(char: "诗")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("诗文库还是空的")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                        Text("请爸爸妈妈在家庭后台「诗文库」一键导入必背篇目")
                            .font(.system(size: 11.5))
                            .foregroundStyle(muted)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(featured.enumerated()), id: \.element.id) { idx, rec in
                        let isDone = controller.completedRecitationTodayIds.contains(rec.id)
                        let isDue = dueSet.contains(rec.id) && !isDone
                        if idx > 0 { XiaoyaHairlineDivider() }
                        Button {
                            controller.openRecitationWorkspace(selectingId: rec.id)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(rec.title)
                                            .font(.custom("STKaiti", size: 17.5).weight(.bold))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                        Text(rec.category.displayName)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    }
                                    if let firstLine = rec.bodyLines.first {
                                        Text(firstLine)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                if isDone {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(brandGreen)
                                } else if isDue {
                                    Text("必背")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(warmAmber)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                            }
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Button {
                    controller.openRecitationWorkspace()
                } label: {
                    Label(doneToday ? "继续温习" : "去听读背默", systemImage: "text.book.closed")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: isRec, compact: true))

                if !featured.isEmpty {
                    Button {
                        controller.openRecitationWorkspace(selectingId: featured.first?.id)
                        controller.setRecitationMode(.clozeWrite)
                    } label: {
                        Label("挖空默", systemImage: "square.and.pencil")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(
            cornerRadius: 20,
            padding: 20,
            borderColor: isRec ? brandGreen.opacity(0.32) : nil
        )
    }

    private var homeHandwritingHeroCard: some View {
        let hw = controller.snapshot.todayHandwriting
        let done = hw.selfSubmitted
        let isRec = recommendedHomeCardStep == 3

        return VStack(alignment: .leading, spacing: 14) {
            homeCardStepHeader(
                step: "03",
                title: "写字小检查",
                subtitle: done
                    ? "已提交给爸爸妈妈，每天把字写端正最棒"
                    : "拍作业本让 AI 帮打分，或对着本子五维自评",
                done: done,
                recommended: isRec,
                statusText: done ? "\(hw.selfScores.total) / 25 分" : "5 分钟自检",
                statusTint: done ? brandGreen : (isRec ? brandGreen : muted)
            )

            XiaoyaHairlineDivider()

            // Optional Yesterday's 1 Fix Char (unboxed hairline row)
            if let fix = controller.activeYesterdayFix {
                HStack(spacing: 10) {
                    Button {
                        controller.inspectingStrokeWord = fix.fixChar.char
                    } label: {
                        TianzigeBadge(char: fix.fixChar.char, size: 36)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help("点一下看动态笔顺")

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("热身练 1 字")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                            Text("写 \(fix.fixChar.practiceCount) 遍")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(fix.practicedToday ? brandGreen : muted)
                        }
                        Text(fix.fixChar.howToFix)
                            .font(.system(size: 11))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    Button {
                        controller.toggleYesterdayFixDone()
                    } label: {
                        Image(systemName: fix.practicedToday ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(fix.practicedToday ? brandGreen : XiaoyaPalette.tertiaryInk)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                .padding(.bottom, 2)

                XiaoyaHairlineDivider()
            }

            // Editorial 5-Dimension Standard Strip (Hairline columns, ZERO nested little boxes!)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(done ? "今日五维得分" : "五维好字标准")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(muted)
                    Spacer()
                    Text("冲刺 \(String(format: "%.1f", controller.snapshot.goal.targetScore)) 分")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(brandGreen)
                }

                HStack(spacing: 0) {
                    let dims = Array(HandwritingDimension.allCases.enumerated())
                    ForEach(dims, id: \.element) { idx, dim in
                        let s = hw.selfScores.score(for: dim)
                        VStack(spacing: 6) {
                            Text(dim.displayName)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                            Text(done ? "\(s)分" : "5分")
                                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(done ? scoreTint(s) : ink)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)

                        if idx < dims.count - 1 {
                            XiaoyaHairlineDivider(vertical: true, inset: 4)
                                .frame(height: 30)
                        }
                    }
                }
            }
            .padding(.top, 2)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Button {
                    controller.activeCaptureMode = .scoreHandwriting
                } label: {
                    Label(done ? "重拍打分" : "拍本打分", systemImage: "camera.viewfinder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: isRec, compact: true))

                Button {
                    controller.startHandwritingCheck()
                } label: {
                    Label(done ? "看评分" : "手动自评", systemImage: "slider.horizontal.3")
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .xiaoyaPaperCard(
            cornerRadius: 20,
            padding: 20,
            borderColor: isRec ? brandGreen.opacity(0.32) : nil
        )
    }

    // MARK: - Today Completed Dictation Report Stage (In-Place Clean View, Zero Nested Popups)

    private var todayDictationReportOverlay: some View {
        let items = controller.todaySubmittedDictationItems
        let rightCount = controller.todayDictationCorrectCount
        let wrongTexts = controller.todayDictationWrongTexts
        let wrongCount = wrongTexts.count
        let wordLookup = Dictionary(controller.snapshot.words.map { ($0.text, $0) }, uniquingKeysWith: { first, _ in first })

        return VStack(spacing: 14) {
            // Header
            HStack(spacing: 12) {
                ChineseIconMedallion(
                    systemName: wrongCount == 0 ? "rosette" : "doc.text.magnifyingglass",
                    colors: wrongCount == 0
                        ? [brandGreen, Color(red: 0.25, green: 0.72, blue: 0.56)]
                        : [warmAmber, coralRed],
                    size: 46
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("今日默写情况")
                            .font(.system(size: 19, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        statusPill(
                            wrongCount == 0 ? "全对 \(rightCount)/\(items.count)" : "对 \(rightCount) · 错 \(wrongCount)",
                            icon: wrongCount == 0 ? "checkmark.seal.fill" : "exclamationmark.circle.fill",
                            tint: wrongCount == 0 ? brandGreen : coralRed
                        )
                    }
                    Text("\(controller.snapshot.day.rawValue) · 点击任意词语可听读音或看动态笔顺")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }

                Spacer()
            }

            Divider().opacity(0.45)

                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 32))
                            .foregroundStyle(muted.opacity(0.4))
                        Text("今天还没有提交过默写记录")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 195), spacing: 11)], spacing: 11) {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, entry in
                                let isWrong = entry.kidWrong || entry.parentOverrideWrong
                                let pool = wordLookup[entry.text]
                                let pinyin = (pool?.pinyin.isEmpty == false)
                                    ? pool!.pinyin
                                    : ChineseStudyController.lookupPinyin(for: entry.text)

                                VStack(spacing: 7) {
                                    HStack {
                                        Label(
                                            isWrong ? "写错了" : "写对了",
                                            systemImage: isWrong ? "xmark.circle.fill" : "checkmark.circle.fill"
                                        )
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(isWrong ? coralRed : brandGreen)

                                        Spacer()

                                        HStack(spacing: 4) {
                                            Button {
                                                controller.speakPlainText(entry.text)
                                            } label: {
                                                Image(systemName: "speaker.wave.2.fill")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(muted)
                                                    .frame(width: 24, height: 24)
                                                    .background(paperBg, in: Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .xiaoyaPointerHover()
                                            .help("听读音")

                                            Button {
                                                controller.inspectingStrokeWord = entry.text
                                            } label: {
                                                Image(systemName: "character.book.closed.fill")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(muted)
                                                    .frame(width: 24, height: 24)
                                                    .background(paperBg, in: Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .xiaoyaPointerHover()
                                            .help("看笔顺动画")
                                        }
                                    }

                                    VStack(spacing: 2) {
                                        if !pinyin.isEmpty {
                                            Text(pinyin)
                                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted)
                                                .lineLimit(1)
                                        }
                                        Text(entry.text)
                                            .font(.custom("STKaiti", size: 28).weight(.bold))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.72)
                                    }
                                    .padding(.vertical, 3)

                                    if let nextDay = entry.nextReviewDay {
                                        Text(isWrong ? "明日 \(nextDay.rawValue) 复测" : "下次复习 \(nextDay.rawValue)")
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                            .foregroundStyle(isWrong ? coralRed.opacity(0.85) : muted.opacity(0.85))
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isWrong ? coralRed.opacity(0.06) : brandGreen.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(isWrong ? coralRed.opacity(0.45) : brandGreen.opacity(0.32), lineWidth: 1.2)
                                )
                            }
                        }
                        .padding(.vertical, 2)
                    }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Footer Actions
            HStack(spacing: 10) {
                if wrongCount > 0 {
                    Button {
                        controller.startRedictationFromTodayReport(wrongOnly: true)
                    } label: {
                        Label("只把错词再默一遍 (\(wrongCount))", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen, compact: true))
                }

                if !items.isEmpty {
                    Button {
                        controller.startRedictationFromTodayReport(wrongOnly: false)
                    } label: {
                        Label("整单再默一遍", systemImage: "play.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: wrongCount == 0, compact: true))
                }

                Button {
                    controller.showTodayDictationReport = false
                    openWordEntryModal()
                } label: {
                    Label("继续录生词", systemImage: "mic")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Spacer()

                Button {
                    controller.showTodayDictationReport = false
                } label: {
                    Text("返回今日功课")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(brandGreen.opacity(0.16), lineWidth: 1.2))
        .shadow(color: ink.opacity(0.06), radius: 14, y: 5)
    }

    // MARK: - Screen 2: Rice-Paper Dictation Studio

    @ViewBuilder
    private var dictationStageView: some View {
        switch controller.dictationPhase {
        case .speak:
            dictationSpeakStage
        case .grade:
            dictationGradeStage
        case .summary:
            dictationSummaryStage
        }
    }

    private var dictationSpeakStage: some View {
        let sections = controller.availableDictationSections
        let isManual = controller.snapshot.rules.dictationAdvanceMode == .manual
        let currentSection = controller.dictationSection

        let (stepIdx, stepTotal, autoSeconds): (Int, Int, Int) = {
            switch currentSection {
            case .words:
                let s = controller.currentDictationItem.map {
                    EbbinghausScheduler.dynamicPauseSeconds(for: $0.text, rules: controller.snapshot.rules)
                } ?? 10
                return (controller.currentIndex, max(1, controller.dictationQueue.count), s)
            case .pinyin:
                return (controller.pinyinIndex, max(1, controller.pinyinQueue.count), 10)
            case .polyphone:
                return (controller.polyphoneIndex, max(1, controller.polyphoneQueue.count), 10)
            }
        }()
        let rawCount: Int = {
            switch currentSection {
            case .words: return controller.dictationQueue.count
            case .pinyin: return controller.pinyinQueue.count
            case .polyphone: return controller.polyphoneQueue.count
            }
        }()
        let progress = Double(min(stepIdx + 1, stepTotal)) / Double(stepTotal)
        let nextButtonTitle: String = {
            if controller.isAtVeryLastWorkoutItem {
                return "去对答案"
            }
            if stepIdx >= max(0, rawCount - 1),
               let pos = sections.firstIndex(of: currentSection),
               pos + 1 < sections.count {
                return "进入\(sections[pos + 1].shortTitle)"
            }
            return "下一个"
        }()

        return VStack(spacing: 0) {
            Spacer(minLength: 6)

            VStack(spacing: 12) {
                // 3-Part Exam Progress Ribbon (shown whenever today includes 注音 / 多音字!)
                if sections.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(Array(sections.enumerated()), id: \.element) { idx, sec in
                            let isActive = sec == currentSection
                            let isPassed = (sections.firstIndex(of: currentSection) ?? 0) > idx
                            let secCount: Int = {
                                switch sec {
                                case .words: return controller.dictationQueue.count
                                case .pinyin: return controller.pinyinQueue.count
                                case .polyphone: return controller.polyphoneQueue.count
                                }
                            }()
                            let secTint: Color = sec == .words ? brandGreen : (sec == .pinyin ? skyBlue : warmAmber)

                            Button {
                                controller.jumpToDictationSection(sec)
                            } label: {
                                HStack(spacing: 5) {
                                    if isPassed {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 11, weight: .bold))
                                    } else {
                                        Text("\(idx + 1)")
                                            .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                            .frame(width: 17, height: 17)
                                            .background(isActive ? Color.white.opacity(0.26) : ink.opacity(0.08), in: Circle())
                                    }
                                    Text("\(sec.shortTitle) (\(secCount))")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(isActive ? .white : (isPassed ? brandGreen : ink.opacity(0.74)))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isActive ? secTint : (isPassed ? brandGreen.opacity(0.10) : Color.white.opacity(0.85)),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().stroke(isActive ? secTint : ink.opacity(0.08), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()

                            if idx < sections.count - 1 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(muted.opacity(0.45))
                            }
                        }
                    }
                }

                // Compact Top Bar aligned to stage card
                HStack(spacing: 12) {
                    Text("\(min(stepIdx + 1, stepTotal)) / \(rawCount)")
                        .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ink)

                    GeometryReader { bar in
                        let barColor: Color = currentSection == .words ? brandGreen : (currentSection == .pinyin ? skyBlue : warmAmber)
                        ZStack(alignment: .leading) {
                            Capsule().fill(ink.opacity(0.08))
                            Capsule()
                                .fill(LinearGradient(colors: [barColor, barColor.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(10, bar.size.width * progress))
                                .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: progress)
                        }
                    }
                    .frame(height: 7)

                    HStack(spacing: 3) {
                        modeChip(title: "手动", selected: isManual) {
                            controller.setAdvanceMode(.manual)
                        }
                        modeChip(title: "自动 \(autoSeconds)s", selected: !isManual) {
                            controller.setAdvanceMode(.auto)
                        }
                    }
                    .padding(3)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().stroke(ink.opacity(0.08), lineWidth: 1))
                }

                // Focused Section Stage Card
                switch currentSection {
                case .words:
                    dictationWordsSpeakCard(isManual: isManual, nextButtonTitle: nextButtonTitle)
                case .pinyin:
                    dictationPinyinSpeakCard(isManual: isManual, nextButtonTitle: nextButtonTitle)
                case .polyphone:
                    dictationPolyphoneSpeakCard(isManual: isManual, nextButtonTitle: nextButtonTitle)
                }

                // Compact Bottom Shortcut & Finish Bar
                HStack {
                    HStack(spacing: 10) {
                        keyCapHint("空格", label: isManual ? "下一个" : "播放/暂停")
                        if currentSection != .pinyin {
                            keyCapHint("R", label: currentSection == .words ? "重读" : "重播句子")
                        }
                        keyCapHint("V", label: "偷看")
                    }
                    Spacer()
                    Button {
                        controller.stopDictationPlayback()
                        controller.dictationPhase = .grade
                    } label: {
                        Label("去对答案", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
            .frame(maxWidth: 600)

            Spacer(minLength: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func dictationWordsSpeakCard(isManual: Bool, nextButtonTitle: String) -> some View {
        let item = controller.currentDictationItem
        let resolvedPinyin: String = {
            guard let item else { return "" }
            return item.pinyin.isEmpty ? ChineseStudyController.lookupPinyin(for: item.text) : item.pinyin
        }()

        return VStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(
                    systemName: controller.isDictationSpeaking
                        ? "speaker.wave.2.fill"
                        : (controller.pauseCountdownSeconds > 0 ? "timer" : "ear.fill")
                )
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(controller.pauseCountdownSeconds > 0 ? warmAmber : brandGreen)
                Text(
                    controller.isDictationSpeaking
                        ? "正在朗读（第 \(max(1, controller.dictationReadPass)) / 2 遍）"
                        : (controller.pauseCountdownSeconds > 0
                            ? "\(controller.pauseCountdownSeconds) 秒后下一个"
                            : (isManual ? "听读音写汉字，写完点下一个" : "点下方开始连播"))
                )
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink.opacity(0.80))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 5)
            .background((controller.isDictationSpeaking ? brandGreen.opacity(0.11) : paperBg), in: Capsule())

            Text(resolvedPinyin)
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(brandGreen)
                .padding(.top, 2)

            Button {
                controller.peekWordForThreeSeconds()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(warmPaper)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(
                                    controller.isWordMasked ? brandGreen.opacity(0.24) : warmAmber.opacity(0.45),
                                    style: StrokeStyle(lineWidth: 1.5, dash: controller.isWordMasked ? [6, 5] : [])
                                )
                        )
                    if controller.isWordMasked {
                        HStack(spacing: 8) {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(brandGreen.opacity(0.68))
                            Text("偷看汉字 3 秒")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                        }
                    } else {
                        Text(item?.text ?? "暂无词条")
                            .font(.custom("STKaiti", size: 54).weight(.bold))
                            .foregroundStyle(ink)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                }
                .frame(width: 280, height: 92)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.isWordMasked)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            workoutTransportBar(
                isManual: isManual,
                centerTitle: isManual ? "重读" : (controller.isAutoPlaying ? "暂停连播" : "开始连播"),
                centerIcon: isManual ? "speaker.wave.2.fill" : (controller.isAutoPlaying ? "pause.fill" : "play.fill"),
                tint: brandGreen,
                showCenterAction: true,
                nextButtonTitle: nextButtonTitle
            )
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1.3))
        .shadow(color: ink.opacity(0.07), radius: 18, y: 6)
    }

    private func dictationPinyinSpeakCard(isManual: Bool, nextButtonTitle: String) -> some View {
        let item = controller.currentPinyinItem

        return VStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: controller.pauseCountdownSeconds > 0 ? "timer" : "character.textbox")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(controller.pauseCountdownSeconds > 0 ? warmAmber : skyBlue)
                Text(
                    controller.pauseCountdownSeconds > 0
                        ? "请给加点字注音 · \(controller.pauseCountdownSeconds) 秒后下一个"
                        : "请在纸上给高亮加点字写出带声调拼音"
                )
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink.opacity(0.82))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 5)
            .background(skyBlue.opacity(0.10), in: Capsule())

            // Hero Textbook Word with Dotted Highlighted Target Char (just like real Grade 3 exam!)
            if let item {
                highlightedTargetWordView(word: item.word, targetChar: item.char, fontSize: 52, highlightColor: coralRed)
                    .padding(.vertical, 4)
            }

            // Tactile Peek Pinyin Box (3s)
            Button {
                controller.peekWordForThreeSeconds()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(warmPaper)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(
                                    controller.isWordMasked ? skyBlue.opacity(0.28) : warmAmber.opacity(0.5),
                                    style: StrokeStyle(lineWidth: 1.5, dash: controller.isWordMasked ? [6, 5] : [])
                                )
                        )
                    if controller.isWordMasked {
                        HStack(spacing: 8) {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(skyBlue.opacity(0.75))
                            Text("偷看拼音 3 秒")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                        }
                    } else {
                        HStack(spacing: 10) {
                            Text(item?.char ?? "")
                                .font(.custom("STKaiti", size: 30).weight(.bold))
                                .foregroundStyle(coralRed)
                            Text(item?.pinyin ?? "")
                                .font(.system(size: 36, weight: .heavy, design: .rounded))
                                .foregroundStyle(skyBlue)
                        }
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                }
                .frame(width: 280, height: 84)
                .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.isWordMasked)
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            workoutTransportBar(
                isManual: isManual,
                centerTitle: controller.isAutoPlaying ? "暂停计时" : "开始 10s 计时",
                centerIcon: controller.isAutoPlaying ? "pause.fill" : "play.fill",
                tint: skyBlue,
                showCenterAction: !isManual,
                nextButtonTitle: nextButtonTitle
            )
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(skyBlue.opacity(0.20), lineWidth: 1.3))
        .shadow(color: ink.opacity(0.07), radius: 18, y: 6)
    }

    private func dictationPolyphoneSpeakCard(isManual: Bool, nextButtonTitle: String) -> some View {
        let item = controller.currentPolyphoneItem
        let isSentenceMode = controller.polyphonePromptStyle == .sentence

        return VStack(spacing: 16) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(
                        systemName: controller.isDictationSpeaking
                            ? "speaker.wave.2.fill"
                            : (controller.pauseCountdownSeconds > 0 ? "timer" : "quote.bubble.fill")
                    )
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(warmAmber)
                    Text(
                        controller.isDictationSpeaking
                            ? "正在朗读语境句…"
                            : (controller.pauseCountdownSeconds > 0
                                ? "\(controller.pauseCountdownSeconds) 秒后下一个"
                                : (isSentenceMode ? "听句子，给加点多音字注音" : "写出全部读音并各组 1~2 词"))
                    )
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ink.opacity(0.82))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(warmAmber.opacity(0.11), in: Capsule())

                Spacer()

                // 1-Tap Switch between 语境句子注音 (default) & 给字写音组词
                HStack(spacing: 3) {
                    modeChip(title: "语境句注音", selected: isSentenceMode) {
                        controller.setPolyphonePromptStyle(.sentence)
                    }
                    modeChip(title: "给字写音组词", selected: !isSentenceMode) {
                        controller.setPolyphonePromptStyle(.charAndWords)
                    }
                }
                .padding(3)
                .background(paperBg, in: Capsule())
            }

            if let item {
                if isSentenceMode {
                    VStack(spacing: 10) {
                        Text(styledPolyphoneSentence(item: item, revealAnswers: !controller.isWordMasked))
                            .font(.custom("STKaiti", size: 26).weight(.bold))
                            .lineSpacing(8)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity)
                            .background(warmPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(warmAmber.opacity(0.28), lineWidth: 1.2))

                        Button {
                            controller.peekWordForThreeSeconds()
                        } label: {
                            Label(controller.isWordMasked ? "偷看答案 3 秒" : "遮回答案", systemImage: controller.isWordMasked ? "eye.fill" : "eye.slash")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(warmAmber)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(warmAmber.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                } else {
                    VStack(spacing: 12) {
                        HStack(spacing: 16) {
                            TianzigeBadge(char: item.char, size: 78)
                            VStack(alignment: .leading, spacing: 5) {
                                Text("多音字「\(item.char)」有 \(item.readings.count) 个读音")
                                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ink)
                                Text("请在纸上写出它的 \(item.readings.count) 个带声调拼音，并每个音组 1~2 个词")
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(warmAmber.opacity(0.24), lineWidth: 1))

                        Button {
                            controller.peekWordForThreeSeconds()
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(paperBg)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(warmAmber.opacity(0.32), style: StrokeStyle(lineWidth: 1.2, dash: controller.isWordMasked ? [5, 4] : []))
                                    )
                                if controller.isWordMasked {
                                    Label("偷看读音与组词 3 秒", systemImage: "eye.fill")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(muted)
                                } else {
                                    HStack(spacing: 14) {
                                        ForEach(item.readings) { rd in
                                            HStack(spacing: 4) {
                                                Text(rd.pinyin)
                                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                                    .foregroundStyle(warmAmber)
                                                Text("（\(rd.words.joined(separator: "、"))）")
                                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ink)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
            }

            workoutTransportBar(
                isManual: isManual,
                centerTitle: isSentenceMode
                    ? (isManual ? "重播句子" : (controller.isAutoPlaying ? "暂停连播" : "开始连播"))
                    : (controller.isAutoPlaying ? "暂停计时" : "开始 10s 计时"),
                centerIcon: isSentenceMode
                    ? (isManual ? "speaker.wave.2.fill" : (controller.isAutoPlaying ? "pause.fill" : "play.fill"))
                    : (controller.isAutoPlaying ? "pause.fill" : "play.fill"),
                tint: warmAmber,
                showCenterAction: isSentenceMode || !isManual,
                nextButtonTitle: nextButtonTitle
            )
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(warmAmber.opacity(0.24), lineWidth: 1.3))
        .shadow(color: ink.opacity(0.07), radius: 18, y: 6)
    }

    private func workoutTransportBar(
        isManual: Bool,
        centerTitle: String,
        centerIcon: String,
        tint: Color,
        showCenterAction: Bool,
        nextButtonTitle: String
    ) -> some View {
        HStack(spacing: 12) {
            Button {
                controller.moveToPreviousWord()
            } label: {
                Image(systemName: "backward.fill")
                    .frame(width: 42, height: 42)
            }
            .buttonStyle(ChineseIconSquareButtonStyle(tint: ink))
            .disabled(controller.isAtVeryFirstWorkoutItem)
            .help("上一题")

            if showCenterAction {
                Button {
                    controller.togglePlayOrSpeakCurrent()
                } label: {
                    Label(centerTitle, systemImage: centerIcon)
                        .frame(minWidth: 140)
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: tint))
            }

            if showCenterAction {
                Button {
                    controller.moveToNextWord()
                } label: {
                    Label(nextButtonTitle, systemImage: "arrow.right")
                        .frame(minWidth: 104)
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: tint))
            } else {
                Button {
                    controller.moveToNextWord()
                } label: {
                    Label(nextButtonTitle, systemImage: "arrow.right")
                        .frame(minWidth: 180)
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: tint))
            }
        }
        .padding(.top, 4)
    }

    private func highlightedTargetWordView(word: String, targetChar: String, fontSize: CGFloat, highlightColor: Color) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(word.enumerated()), id: \.offset) { _, ch in
                let isTarget = String(ch) == targetChar
                VStack(spacing: 3) {
                    Text(String(ch))
                        .font(.custom("STKaiti", size: fontSize).weight(.bold))
                        .foregroundStyle(isTarget ? highlightColor : ink)
                        .padding(.horizontal, isTarget ? 6 : 1)
                        .padding(.vertical, 2)
                        .background(
                            isTarget ? highlightColor.opacity(0.11) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    Circle()
                        .fill(isTarget ? highlightColor : Color.clear)
                        .frame(width: max(5, fontSize * 0.13), height: max(5, fontSize * 0.13))
                }
            }
        }
    }

    private func styledPolyphoneSentence(item: LessonPolyphoneItem, revealAnswers: Bool) -> AttributedString {
        var result = AttributedString()
        var matchIndex = 0
        for ch in item.sentence {
            let s = String(ch)
            if s == item.char {
                var target = AttributedString(s)
                target.foregroundColor = coralRed
                target.underlineStyle = .single
                result.append(target)

                let slotText: String
                if revealAnswers, item.answers.indices.contains(matchIndex) {
                    slotText = "(\(item.answers[matchIndex]))"
                } else {
                    slotText = "(    )"
                }
                var slot = AttributedString(slotText)
                slot.foregroundColor = revealAnswers ? brandGreen : warmAmber
                result.append(slot)
                matchIndex += 1
            } else {
                var normal = AttributedString(s)
                normal.foregroundColor = ink
                result.append(normal)
            }
        }
        return result
    }

    private var dictationGradeStage: some View {
        let aiItemsByText = Dictionary(
            (controller.aiDictationGrade?.items ?? []).map { ($0.text, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let total = controller.totalWorkoutCheckItems
        let graded = controller.gradedWordCount
        let remaining = controller.ungradedWordCount
        let allChecked = controller.allDictationWordsGraded
        let wrongTotal = controller.totalWorkoutWrongCount
        let isMultiSection = controller.availableDictationSections.count > 1

        return VStack(spacing: 14) {
            // Top Action Bar: Photo AI Grade + Live Checked Counter
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isMultiSection ? "对照答案逐项核对（全部三大题）" : "逐词核对答案")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Text(controller.aiDictationGrade?.overallComment ?? "对照默写本逐个点「对了」或「错了」，词语也可拍照让 AI 批改")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }

                Spacer()

                if !allChecked {
                    statusPill(
                        "已核对 \(graded) / \(total)",
                        icon: "checklist",
                        tint: warmAmber
                    )
                } else if wrongTotal == 0 {
                    statusPill(
                        "全对 \(total) / \(total)",
                        icon: "checkmark.seal.fill",
                        tint: brandGreen
                    )
                } else {
                    statusPill(
                        "对 \(total - wrongTotal) · 错 \(wrongTotal)",
                        icon: "exclamationmark.circle.fill",
                        tint: coralRed
                    )
                }

                if !controller.dictationQueue.isEmpty {
                    Button {
                        controller.activeCaptureMode = .gradeDictation
                    } label: {
                        Label("拍默写纸 AI 批改", systemImage: "camera.viewfinder")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: true, compact: true))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))

            // Unified Grouped Per-Item Verification ScrollView (Words + Pinyin + Polyphones)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if !controller.dictationQueue.isEmpty {
                        if isMultiSection {
                            gradeSectionHeader(title: "第一题 · 听写词语", count: controller.dictationQueue.count, tint: brandGreen)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 174, maximum: 210), spacing: 12)], spacing: 12) {
                    ForEach(controller.dictationQueue) { item in
                        let mark = controller.gradeMarks[item.text] // nil = unchecked, true = right, false = wrong
                        let isRight = mark == true
                        let isWrong = mark == false
                        let aiItem = aiItemsByText[item.text]
                        let resolvedPinyin = item.pinyin.isEmpty ? ChineseStudyController.lookupPinyin(for: item.text) : item.pinyin

                        VStack(spacing: 8) {
                            // Top status + stroke book
                            HStack {
                                if isRight {
                                    Label("写对啦", systemImage: "checkmark.circle.fill")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(brandGreen)
                                } else if isWrong {
                                    Label("写错了", systemImage: "xmark.circle.fill")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(coralRed)
                                } else {
                                    Label("待核对", systemImage: "circle.dashed")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(muted.opacity(0.85))
                                }

                                Spacer()

                                Button {
                                    controller.inspectingStrokeWord = item.text
                                } label: {
                                    Image(systemName: "character.book.closed.fill")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(muted)
                                        .frame(width: 24, height: 24)
                                        .background(paperBg, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .help("看笔顺动画")
                            }

                            // Unified Textbook Flashcard Hero: Pinyin directly above prominent KaiTi word
                            VStack(spacing: 3) {
                                if !resolvedPinyin.isEmpty {
                                    Text(resolvedPinyin)
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                        .lineLimit(1)
                                }
                                Text(item.text)
                                    .font(.custom("STKaiti", size: 30).weight(.bold))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                            .padding(.vertical, 2)

                            if let aiItem, !aiItem.reason.isEmpty {
                                Text(aiItem.reason)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isWrong ? coralRed : muted)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                            }

                            // Explicit 1-Tap Check Bar: ✓ 对了 | ✗ 错了
                            HStack(spacing: 7) {
                                Button {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                        controller.setGradeMark(for: item.text, isCorrect: true)
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .heavy))
                                        Text("对了")
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(isRight ? .white : brandGreen)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        isRight ? brandGreen : brandGreen.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()

                                Button {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                        controller.setGradeMark(for: item.text, isCorrect: false)
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10.5, weight: .heavy))
                                        Text("错了")
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(isWrong ? .white : coralRed)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(
                                        isWrong ? coralRed : coralRed.opacity(0.10),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                            .padding(.top, 2)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(
                            isWrong
                                ? coralRed.opacity(0.05)
                                : (isRight ? brandGreen.opacity(0.05) : Color.white),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(
                                    isWrong
                                        ? coralRed.opacity(0.65)
                                        : (isRight ? brandGreen.opacity(0.55) : ink.opacity(0.10)),
                                    lineWidth: (isWrong || isRight) ? 1.8 : 1.1
                                )
                        )
                        .shadow(color: ink.opacity(0.04), radius: 6, y: 2)
                    }
                }
                    }

                    // Part 2: Pinyin Verification Grid (重点字注音)
                    if !controller.pinyinQueue.isEmpty {
                        gradeSectionHeader(title: "第二题 · 重点字注音", count: controller.pinyinQueue.count, tint: skyBlue)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 174, maximum: 210), spacing: 12)], spacing: 12) {
                            ForEach(controller.pinyinQueue) { item in
                                let mark = controller.pinyinGradeMarks[item.id]
                                let isRight = mark == true
                                let isWrong = mark == false

                                VStack(spacing: 8) {
                                    HStack {
                                        Label(
                                            isRight ? "注对啦" : (isWrong ? "注错了" : "待核对"),
                                            systemImage: isRight ? "checkmark.circle.fill" : (isWrong ? "xmark.circle.fill" : "circle.dashed")
                                        )
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(isRight ? brandGreen : (isWrong ? coralRed : muted.opacity(0.85)))
                                        Spacer()
                                        Text(item.pinyin)
                                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                                            .foregroundStyle(skyBlue)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(skyBlue.opacity(0.11), in: Capsule())
                                    }

                                    highlightedTargetWordView(word: item.word, targetChar: item.char, fontSize: 28, highlightColor: coralRed)
                                        .padding(.vertical, 2)

                                    HStack(spacing: 7) {
                                        Button {
                                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                                controller.setPinyinGradeMark(for: item.id, isCorrect: true)
                                            }
                                        } label: {
                                            Label("对了", systemImage: "checkmark")
                                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                                .foregroundStyle(isRight ? .white : brandGreen)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 6)
                                                .background(isRight ? brandGreen : brandGreen.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .xiaoyaPointerHover()

                                        Button {
                                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                                controller.setPinyinGradeMark(for: item.id, isCorrect: false)
                                            }
                                        } label: {
                                            Label("错了", systemImage: "xmark")
                                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                                .foregroundStyle(isWrong ? .white : coralRed)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 6)
                                                .background(isWrong ? coralRed : coralRed.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .xiaoyaPointerHover()
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity)
                                .background(isWrong ? coralRed.opacity(0.05) : (isRight ? brandGreen.opacity(0.05) : Color.white), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(isWrong ? coralRed.opacity(0.65) : (isRight ? brandGreen.opacity(0.55) : ink.opacity(0.10)), lineWidth: (isWrong || isRight) ? 1.8 : 1.1)
                                )
                            }
                        }
                    }

                    // Part 3: Polyphone Verification Cards (多音字实战 — 同时展示语境答案 + 全部读音与组词)
                    if !controller.polyphoneQueue.isEmpty {
                        gradeSectionHeader(title: "第三题 · 多音字实战（语境句 + 全部读音与组词）", count: controller.polyphoneQueue.count, tint: warmAmber)
                        VStack(spacing: 10) {
                            ForEach(controller.polyphoneQueue) { item in
                                let mark = controller.polyphoneGradeMarks[item.char]
                                let isRight = mark == true
                                let isWrong = mark == false

                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 10) {
                                        TianzigeBadge(char: item.char, size: 42)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(styledPolyphoneSentence(item: item, revealAnswers: true))
                                                .font(.custom("STKaiti", size: 19).weight(.bold))
                                                .fixedSize(horizontal: false, vertical: true)
                                            HStack(spacing: 12) {
                                                ForEach(item.readings) { rd in
                                                    HStack(spacing: 3) {
                                                        Text(rd.pinyin)
                                                            .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                                            .foregroundStyle(warmAmber)
                                                        Text(rd.words.joined(separator: "、"))
                                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                                            .foregroundStyle(muted)
                                                    }
                                                }
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        Button {
                                            controller.speakPlainText(item.sentence)
                                        } label: {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .font(.system(size: 11.5, weight: .bold))
                                                .foregroundStyle(muted)
                                                .frame(width: 28, height: 28)
                                                .background(paperBg, in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .xiaoyaPointerHover()
                                        .help("再听一遍句子")

                                        HStack(spacing: 6) {
                                            Button {
                                                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                                    controller.setPolyphoneGradeMark(for: item.char, isCorrect: true)
                                                }
                                            } label: {
                                                Label("对了", systemImage: "checkmark")
                                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isRight ? .white : brandGreen)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 6)
                                                    .background(isRight ? brandGreen : brandGreen.opacity(0.11), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                            .xiaoyaPointerHover()

                                            Button {
                                                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                                    controller.setPolyphoneGradeMark(for: item.char, isCorrect: false)
                                                }
                                            } label: {
                                                Label("错了", systemImage: "xmark")
                                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isWrong ? .white : coralRed)
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 6)
                                                    .background(isWrong ? coralRed : coralRed.opacity(0.11), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                            .xiaoyaPointerHover()
                                        }
                                    }
                                }
                                .padding(14)
                                .background(isWrong ? coralRed.opacity(0.05) : (isRight ? brandGreen.opacity(0.05) : Color.white), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(isWrong ? coralRed.opacity(0.65) : (isRight ? brandGreen.opacity(0.55) : ink.opacity(0.10)), lineWidth: (isWrong || isRight) ? 1.8 : 1.1)
                                )
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            // Clean Footer Submit Bar (Gated until every item across all sections is checked!)
            HStack {
                Button {
                    controller.dictationPhase = .speak
                } label: {
                    Label("返回作答", systemImage: "chevron.left")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))

                Spacer()

                Button {
                    controller.submitDictationGrading()
                } label: {
                    Label(
                        allChecked ? "核对好了，交卷领奖励" : "还有 \(remaining) 项待核对",
                        systemImage: allChecked ? "checkmark.seal.fill" : "checklist"
                    )
                    .frame(minWidth: 216)
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: allChecked ? brandGreen : muted))
                .disabled(!allChecked)
            }
        }
    }

    private func gradeSectionHeader(title: String, count: Int, tint: Color) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(tint)
                .frame(width: 4, height: 15)
            Text(title)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)
            Text("\(count) 题")
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(tint.opacity(0.11), in: Capsule())
            Spacer()
        }
        .padding(.top, 2)
    }

    private var dictationSummaryStage: some View {
        let summary = controller.lastDictationSummary ?? ChineseStudyDictationSummary(totalCount: 0, rightCount: 0, wrongWords: [])
        let perfect = summary.wrongWords.isEmpty && summary.totalCount > 0

        return VStack(spacing: 18) {
            Spacer(minLength: 4)

            ChineseIconMedallion(
                systemName: perfect ? "crown.fill" : "star.fill",
                colors: perfect ? [warmAmber, Color(red: 0.95, green: 0.72, blue: 0.22)] : [brandGreen, Color(red: 0.24, green: 0.76, blue: 0.56)],
                size: 68
            )

            VStack(spacing: 5) {
                Text(perfect ? "满分通关！太厉害啦" : "听写完成啦")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                Text("一共 \(summary.totalCount) 个词，写对 \(summary.rightCount) 个")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)
            }

            if let reward = controller.lastDictationReward {
                growthRewardBanner(reward)
                    .frame(maxWidth: 560)
            }

            if !summary.wrongWords.isEmpty {
                VStack(spacing: 10) {
                    Text("轻点错词看动态笔顺，然后立刻翻盘重默")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                    HStack(spacing: 8) {
                        ForEach(summary.wrongWords.prefix(6), id: \.self) { w in
                            Button {
                                controller.inspectingStrokeWord = w
                            } label: {
                                Label(w, systemImage: "character.book.closed")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                if !summary.wrongWords.isEmpty {
                    Button {
                        controller.startComebackDictation(wrongWords: summary.wrongWords)
                    } label: {
                        Label("重默这 \(summary.wrongWords.count) 个错词翻盘", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))

                    Button {
                        controller.screen = .home
                    } label: {
                        Label("回到今日功课", systemImage: "house")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen))
                } else {
                    Button {
                        controller.screen = .home
                    } label: {
                        Label("回到今日功课", systemImage: "house")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
            }
            .padding(.top, 6)

            Spacer(minLength: 4)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(brandGreen.opacity(0.22), lineWidth: 1.4))
        .shadow(color: ink.opacity(0.07), radius: 18, y: 6)
    }

    // MARK: - Screen 3: 2-Step Effortless Handwriting Self-Check (Zero-Scroll Split View)

    private var handwritingWorkspaceView: some View {
        let draft = controller.snapshot.todayHandwriting
        let total = draft.selfScores.total

        return Group {
            if controller.handwritingStep == 4 {
                handwritingCompletedCard(draft: draft, total: total)
            } else {
                HStack(alignment: .top, spacing: 18) {
                    // Left Sticky Gauge & AI Camera Card
                    VStack(spacing: 16) {
                        // Animated 25-Point Ring Gauge
                        ZStack {
                            Circle()
                                .stroke(ink.opacity(0.08), lineWidth: 12)
                            Circle()
                                .trim(from: 0, to: CGFloat(total) / 25.0)
                                .stroke(
                                    LinearGradient(
                                        colors: [scoreTint(max(1, total / 5)), brandGreen],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    style: StrokeStyle(lineWidth: 12, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .animation(XiaoyaMotion.resolve(XiaoyaMotion.playful, reduceMotion: reduceMotion), value: total)

                            VStack(spacing: 2) {
                                Text("\(total)")
                                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ink)
                                    .contentTransition(.numericText())
                                Text("满分 25 分")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(muted)
                                Text("折合 \(String(format: "%.1f", draft.selfScores.fivePointScale)) 分")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(brandGreen)
                                    .padding(.top, 2)
                            }
                        }
                        .frame(width: 146, height: 146)
                        .padding(.top, 4)

                        // Homework type pills
                        VStack(alignment: .leading, spacing: 7) {
                            Text("今天检查的是")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                            HStack(spacing: 6) {
                                ForEach(HomeworkTypeTag.allCases, id: \.self) { tag in
                                    let selected = draft.homeworkTypes.contains(tag)
                                    Button {
                                        controller.toggleHomeworkType(tag)
                                    } label: {
                                        Text(label(for: tag))
                                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(selected ? brandGreen : ink)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                    }
                                    .buttonStyle(XiaoyaChipButtonStyle(accent: brandGreen, isSelected: selected, shape: Capsule()))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // AI Photo Score Button (secondary emphasized so footer Next Step remains sole Primary CTA)
                        VStack(spacing: 8) {
                            Button {
                                controller.activeCaptureMode = .scoreHandwriting
                            } label: {
                                Label("拍作业本 AI 帮打分", systemImage: "camera.viewfinder")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: true))

                            if let aiTotal = draft.aiTotal {
                                Text("AI 建议 \(aiTotal)/25 分 · \(draft.aiFeedback?.overallComment ?? "已帮你预填好啦")")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(skyBlue)
                                    .lineLimit(3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text("可选：拍完 AI 自动填分并推荐好字与改字")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .multilineTextAlignment(.center)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(20)
                    .frame(width: 274)
                    .frame(maxHeight: .infinity)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1.2))
                    .shadow(color: ink.opacity(0.06), radius: 14, y: 5)

                    // Right 2-Step Fast Flow
                    VStack(spacing: 14) {
                        // Clean 2-Step Bar
                        HStack(spacing: 10) {
                            handwritingStepPill(step: 1, title: "1. 五项打分")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(muted.opacity(0.6))
                            handwritingStepPill(step: 2, title: "2. 夸好字 & 明天改 1 字")
                            Spacer()
                        }

                        if controller.handwritingStep == 1 {
                            handwritingStep1CompactScores(draft: draft)
                        } else {
                            handwritingStep2CombinedChars(draft: draft)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func handwritingStepPill(step: Int, title: String) -> some View {
        let active = (step == 1 && controller.handwritingStep == 1) || (step == 2 && controller.handwritingStep >= 2)
        return Button {
            controller.handwritingStep = step
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(active ? .white : muted)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(active ? brandGreen : Color.white, in: Capsule())
                .overlay(Capsule().stroke(active ? Color.clear : ink.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func handwritingStep1CompactScores(draft: ChineseStudyHandwritingDraftState) -> some View {
        VStack(spacing: 10) {
            ForEach(HandwritingDimension.allCases, id: \.self) { dim in
                let score = draft.selfScores.score(for: dim)
                let aiDimKey = dim == .mainStroke ? "mainStroke" : dim.rawValue
                let aiDimComment = draft.aiFeedback?.dimensionComments[aiDimKey] ?? ""

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(dim.displayName)
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(ink)
                            if let aiScore = draft.aiScores?.score(for: dim) {
                                Text("AI \(aiScore)分")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(skyBlue)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(skyBlue.opacity(0.11), in: Capsule())
                            }
                            Button {
                                openTipDimension = (openTipDimension == dim) ? nil : dim
                            } label: {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(muted.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .popover(isPresented: Binding(
                                get: { openTipDimension == dim },
                                set: { if !$0 { openTipDimension = nil } }
                            )) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("\(dim.displayName) · 得分小标准")
                                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                                        .foregroundStyle(ink)
                                    ForEach(checkLabels(for: dim), id: \.self) { item in
                                        Label(item, systemImage: "checkmark.circle.fill")
                                            .font(.system(size: 12, weight: .medium, design: .rounded))
                                            .foregroundStyle(brandGreen)
                                    }
                                }
                                .padding(14)
                                .frame(width: 240)
                            }
                        }
                        Text(aiDimComment.isEmpty ? kidHint(for: dim) : aiDimComment)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(aiDimComment.isEmpty ? muted : skyBlue)
                            .lineLimit(1)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { val in
                            let active = score == val
                            Button("\(val)") {
                                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                    controller.setSelfScore(val, for: dim)
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(active ? .white : ink.opacity(0.65))
                            .frame(width: 40, height: 38)
                            .background(active ? scoreTint(val) : paperBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(active ? Color.clear : ink.opacity(0.10), lineWidth: 1)
                            )
                            .scaleEffect(active ? 1.05 : 1.0)
                            .xiaoyaPointerHover()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.07), lineWidth: 1))
            }

            Spacer(minLength: 4)

            HStack {
                Spacer()
                Button {
                    controller.handwritingStep = 2
                } label: {
                    Label("下一步：夸好字 & 挑 1 个改字", systemImage: "arrow.right")
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }
        }
    }

    private func handwritingStep2CombinedChars(draft: ChineseStudyHandwritingDraftState) -> some View {
        let praiseTags = ["占格稳", "字距好", "结构正", "主笔舒"]
        let fix = draft.kidFixChar
        let quickPhrases = quickFixPhrases(for: fix.issueDimension)

        return VStack(spacing: 12) {
            // Top Box: Best 2–3 Chars
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("今天写得最好的字", systemImage: "star.fill")
                        .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(brandGreen)
                    Spacer()
                    if draft.bestChars.count < 3 {
                        Button {
                            controller.addBestCharSlotIfAllowed()
                        } label: {
                            Label("再夸 1 个", systemImage: "plus")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(brandGreen)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }

                ForEach(draft.bestChars.indices, id: \.self) { idx in
                    HStack(spacing: 10) {
                        TextField("字", text: Binding(
                            get: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return "" }
                                return controller.snapshot.todayHandwriting.bestChars[idx].char
                            },
                            set: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                controller.snapshot.todayHandwriting.bestChars[idx].char = String($0.prefix(1))
                                controller.persistSnapshot()
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.custom("STKaiti", size: 24).weight(.bold))
                        .multilineTextAlignment(.center)
                        .frame(width: 44, height: 42)
                        .background(warmPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(brandGreen.opacity(0.35), lineWidth: 1.2))

                        HStack(spacing: 5) {
                            ForEach(praiseTags, id: \.self) { tag in
                                let selected = controller.snapshot.todayHandwriting.bestChars.indices.contains(idx)
                                    && controller.snapshot.todayHandwriting.bestChars[idx].tag == tag
                                Button {
                                    guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                    controller.snapshot.todayHandwriting.bestChars[idx].tag = tag
                                    controller.persistSnapshot()
                                } label: {
                                    Text(tag)
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(selected ? brandGreen : ink)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                }
                                .buttonStyle(XiaoyaChipButtonStyle(accent: brandGreen, isSelected: selected, shape: Capsule()))
                            }
                        }

                        Spacer()
                    }
                }
            }
            .padding(16)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ink.opacity(0.07), lineWidth: 1))

            // Bottom Box: Tomorrow's 1 Fix Char (Simplified to 1 unified rule!)
            VStack(alignment: .leading, spacing: 11) {
                Label("明天只改这 1 个字（写 3 遍）", systemImage: "target")
                    .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(warmAmber)

                HStack(spacing: 14) {
                    TextField("字", text: Binding(
                        get: { controller.snapshot.todayHandwriting.kidFixChar.char },
                        set: {
                            controller.snapshot.todayHandwriting.kidFixChar.char = String($0.prefix(1))
                            controller.persistSnapshot()
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.custom("STKaiti", size: 36).weight(.bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 62, height: 62)
                    .background(warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(coralRed.opacity(0.65), lineWidth: 1.8))

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            ForEach([HandwritingDimension.grid, .spacing, .structure, .mainStroke], id: \.self) { dim in
                                let selected = fix.issueDimension == dim
                                Button {
                                    controller.snapshot.todayHandwriting.kidFixChar.issueDimension = dim
                                    controller.persistSnapshot()
                                } label: {
                                    Text(dim.displayName)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(selected ? warmAmber : ink)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                }
                                .buttonStyle(XiaoyaChipButtonStyle(accent: warmAmber, isSelected: selected, shape: Capsule()))
                            }
                        }

                        HStack(spacing: 6) {
                            ForEach(quickPhrases, id: \.self) { phrase in
                                Button {
                                    controller.snapshot.todayHandwriting.kidFixChar.howToFix = phrase
                                    controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = phrase
                                    controller.persistSnapshot()
                                } label: {
                                    Text(phrase)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(fix.tomorrowRule == phrase ? brandGreen : muted)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                }
                                .buttonStyle(XiaoyaChipButtonStyle(accent: brandGreen, isSelected: fix.tomorrowRule == phrase, shape: Capsule()))
                            }
                        }
                    }
                }

                // Single clean rule input + voice button (eliminated duplicate TextField!)
                HStack(spacing: 8) {
                    TextField("明天只改这一条（点上面口诀，或按右侧说一句）", text: Binding(
                        get: {
                            let r = controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule
                            return r.isEmpty ? controller.snapshot.todayHandwriting.kidFixChar.howToFix : r
                        },
                        set: {
                            controller.snapshot.todayHandwriting.kidFixChar.howToFix = $0
                            controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = $0
                            controller.persistSnapshot()
                        }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(paperBg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    let recording = controller.isRecordingVoiceNote && controller.activeVoiceTarget == "fix-how"
                    Button {
                        controller.toggleVoiceNote(targetId: "fix-how") { text in
                            controller.snapshot.todayHandwriting.kidFixChar.howToFix = text
                            controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = text
                            controller.persistSnapshot()
                        }
                    } label: {
                        Label(recording ? "停止" : "说一句", systemImage: recording ? "stop.circle.fill" : "mic.fill")
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: recording ? coralRed : brandGreen))
                }
            }
            .padding(16)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(warmAmber.opacity(0.24), lineWidth: 1.2))

            Spacer(minLength: 2)

            HStack {
                Button {
                    controller.handwritingStep = 1
                } label: {
                    Label("上一步", systemImage: "chevron.left")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))

                Spacer()

                Button {
                    controller.submitHandwritingSelfCheck()
                } label: {
                    Label("交卷发给爸爸妈妈", systemImage: "paperplane.fill")
                        .frame(minWidth: 190)
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }
        }
    }

    private func handwritingCompletedCard(draft: ChineseStudyHandwritingDraftState, total: Int) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 4)
            ChineseIconMedallion(systemName: "checkmark.seal.fill", colors: [brandGreen, Color(red: 0.24, green: 0.76, blue: 0.56)], size: 68)

            VStack(spacing: 4) {
                Text("交卷啦！已发给爸爸妈妈")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                Text("今天自评 \(total) / 25 分（折合 \(String(format: "%.1f", draft.selfScores.fivePointScale)) 分）")
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
            }

            if let reward = controller.lastHandwritingReward {
                growthRewardBanner(reward)
                    .frame(maxWidth: 540)
            }

            if !draft.kidFixChar.char.isEmpty {
                HStack(spacing: 14) {
                    TianzigeBadge(char: draft.kidFixChar.char, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("明天只改这一条")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
                        Text(draft.kidFixChar.tomorrowRule.isEmpty ? draft.kidFixChar.howToFix : draft.kidFixChar.tomorrowRule)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                    }
                }
                .padding(14)
                .background(warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(warmAmber.opacity(0.26), lineWidth: 1.2))
            }

            HStack(spacing: 12) {
                Button {
                    controller.handwritingStep = 1
                } label: {
                    Label("回去微调", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))

                Button {
                    controller.screen = .home
                } label: {
                    Label("回到今日功课", systemImage: "house.fill")
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }
            Spacer(minLength: 4)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(brandGreen.opacity(0.22), lineWidth: 1.4))
        .shadow(color: ink.opacity(0.07), radius: 18, y: 6)
    }

    // MARK: - Screen 3.5: Mandatory Recitation & Poetry Writing Studio (诗文背默)

    private var recitationWorkspaceView: some View {
        let filteredItems = controller.recitationItems.filter { item in
            guard let cat = recitationCategoryFilter else { return true }
            return item.category == cat
        }
        let dueSet = Set(controller.dueRecitationIds)

        return HStack(alignment: .top, spacing: 16) {
            // Left: Slim Poetry Shelf (240pt)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("必背诗文")
                        .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                    Text("\(controller.recitationItems.count) 篇")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(muted)
                }

                // Compact Category Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        recitationFilterChip(title: "全部", isSelected: recitationCategoryFilter == nil) {
                            recitationCategoryFilter = nil
                        }
                        ForEach(ChineseRecitationCategory.allCases, id: \.self) { cat in
                            recitationFilterChip(title: cat.displayName, isSelected: recitationCategoryFilter == cat) {
                                recitationCategoryFilter = cat
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "text.book.closed")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(muted.opacity(0.45))
                        Text(controller.recitationItems.isEmpty ? "暂无诗文" : "该分类下暂无篇目")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(filteredItems) { item in
                                let isSelected = controller.selectedRecitation?.id == item.id
                                let isDoneToday = controller.completedRecitationTodayIds.contains(item.id)
                                let isDue = dueSet.contains(item.id) && !isDoneToday
                                let isMastered = item.status == "mastered"

                                Button {
                                    controller.selectRecitation(id: item.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(alignment: .center, spacing: 6) {
                                            Text(item.title)
                                                .font(.custom("STKaiti", size: 16).weight(.bold))
                                                .foregroundStyle(isSelected ? brandGreen : ink)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            if isDoneToday {
                                                Text("今日已背")
                                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                                    .foregroundStyle(brandGreen)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2.5)
                                                    .background(brandGreen.opacity(0.12), in: Capsule())
                                            } else if isDue {
                                                Text("今日必背")
                                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                                    .foregroundStyle(warmAmber)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2.5)
                                                    .background(warmAmber.opacity(0.13), in: Capsule())
                                            } else if isMastered {
                                                Text("已滚瓜烂熟")
                                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                                    .foregroundStyle(skyBlue)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2.5)
                                                    .background(skyBlue.opacity(0.11), in: Capsule())
                                            }
                                        }

                                        HStack(spacing: 6) {
                                            Text(item.category.displayName)
                                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                                .foregroundStyle(muted)
                                            if !item.author.isEmpty {
                                                Text("· \(item.author)")
                                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                                    .foregroundStyle(muted.opacity(0.85))
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        isSelected ? warmPaper : Color.white.opacity(0.9),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(isSelected ? brandGreen.opacity(0.65) : ink.opacity(0.08), lineWidth: isSelected ? 1.6 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(14)
            .frame(width: 242)
            .frame(maxHeight: .infinity)
            .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))

            // Right: Morning-Paper Recitation & Writing Stage
            if let item = controller.selectedRecitation {
                VStack(spacing: 14) {
                    // Header: Title + Author + 3-Mode Pill Switcher
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(item.title)
                                    .font(.custom("STKaiti", size: 24).weight(.bold))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                if !item.author.isEmpty {
                                    Text(item.author)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(muted)
                                }
                            }
                            let metaParts = [item.gradeTerm, item.unitTag, item.lessonTag].filter { !$0.isEmpty }
                            if !metaParts.isEmpty {
                                Text(metaParts.joined(separator: " · "))
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted.opacity(0.9))
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 4) {
                            ForEach(ChineseRecitationPracticeMode.allCases, id: \.self) { mode in
                                let isSelected = controller.recitationMode == mode
                                Button {
                                    controller.setRecitationMode(mode)
                                } label: {
                                    Label(mode.title, systemImage: mode.icon)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(isSelected ? .white : ink.opacity(0.76))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            isSelected ? brandGreen : Color.clear,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }
                        .padding(3.5)
                        .background(paperBg, in: Capsule())
                        .overlay(Capsule().stroke(ink.opacity(0.10), lineWidth: 1))
                    }
                    .padding(.bottom, 2)

                    Divider().opacity(0.45)

                    // Stage Body by Phase
                    switch controller.recitationPhase {
                    case .study:
                        recitationStudyBody(for: item)
                    case .check:
                        recitationCheckBody(for: item)
                    case .done:
                        recitationDoneBody(for: item)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(brandGreen.opacity(0.16), lineWidth: 1.2))
                .shadow(color: ink.opacity(0.06), radius: 14, y: 5)
            } else {
                // Paired empty state
                VStack(spacing: 14) {
                    ChineseIconMedallion(systemName: "text.book.closed.fill", colors: [brandGreen, skyBlue], size: 64)
                    Text("诗文库还是空的")
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Text("请爸爸妈妈在家庭后台「小芽语文 → 诗文库」中一键导入三上必背诗文（16 篇），刷新就能马上听读和默写啦！")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            }
        }
    }

    private func recitationFilterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(isSelected ? brandGreen : muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: brandGreen, isSelected: isSelected, shape: Capsule()))
    }

    @ViewBuilder
    private func recitationStudyBody(for item: ChineseRecitationItem) -> some View {
        let isPoem = item.category == .poem
        let lineFontSize: CGFloat = isPoem ? 27 : 20

        switch controller.recitationMode {
        case .listen:
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Tap-any-line poetic manuscript card
                    VStack(spacing: isPoem ? 12 : 10) {
                        ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                            let isSpeakingLine = controller.speakingRecitationLineIndex == idx
                            Button {
                                controller.speakRecitationLine(index: idx)
                            } label: {
                                HStack(spacing: 10) {
                                    if isPoem { Spacer(minLength: 0) }
                                    Text(line)
                                        .font(.custom("STKaiti", size: lineFontSize).weight(.bold))
                                        .foregroundStyle(isSpeakingLine ? brandGreen : ink)
                                        .multilineTextAlignment(isPoem ? .center : .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Image(systemName: isSpeakingLine ? "speaker.wave.3.fill" : "speaker.wave.2")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(isSpeakingLine ? brandGreen : muted.opacity(0.42))
                                    if isPoem { Spacer(minLength: 0) }
                                }
                                .frame(maxWidth: .infinity, alignment: isPoem ? .center : .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, isPoem ? 8 : 10)
                                .background(
                                    isSpeakingLine ? brandGreen.opacity(0.10) : warmPaper.opacity(0.75),
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(isSpeakingLine ? brandGreen.opacity(0.55) : ink.opacity(0.06), lineWidth: isSpeakingLine ? 1.4 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("点这一句单独听朗读")
                        }
                    }
                    .padding(16)
                    .background(warmPaper.opacity(0.42), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(warmAmber.opacity(0.16), lineWidth: 1))

                    // Warm-Paper Annotations & Plain-Chinese Translation Card
                    if !item.annotations.isEmpty || !item.translation.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("字词注释与白话译文", systemImage: "lightbulb.fill")
                                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(warmAmber)

                            if !item.annotations.isEmpty {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 8)], alignment: .leading, spacing: 8) {
                                    ForEach(item.annotations) { ann in
                                        HStack(alignment: .top, spacing: 5) {
                                            Text("「\(ann.term)」")
                                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                                .foregroundStyle(ink)
                                            Text(ann.meaning)
                                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(warmAmber.opacity(0.18), lineWidth: 1))
                                    }
                                }
                            }

                            if !item.translation.isEmpty {
                                Text(item.translation)
                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.88))
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(warmAmber.opacity(0.22), lineWidth: 1))
                    }
                }
            }

            // Listen Footer
            HStack(spacing: 10) {
                Button {
                    controller.speakRecitationFull()
                } label: {
                    Label(
                        controller.isRecitationSpeaking ? "停止朗读" : "朗读全篇",
                        systemImage: controller.isRecitationSpeaking ? "stop.fill" : "speaker.wave.2"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: controller.isRecitationSpeaking, compact: true))

                Button {
                    controller.setRecitationMode(.clozeWrite)
                } label: {
                    Label("去挖空默写", systemImage: "square.and.pencil")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Spacer()

                Button {
                    Task { await controller.submitRecitationSession() }
                } label: {
                    Label(controller.isSubmittingRecitation ? "记录中…" : "听读打卡完成", systemImage: "checkmark.circle.fill")
                }
                .disabled(controller.isSubmittingRecitation)
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }

        case .clozeWrite:
            let displayLines = controller.isRecitationPeeking
                ? item.bodyLines
                : (item.clozeLines.isEmpty ? item.bodyLines : item.clozeLines)

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: controller.isRecitationPeeking ? "eye.fill" : "pencil.and.outline")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(controller.isRecitationPeeking ? warmAmber : brandGreen)
                    Text(controller.isRecitationPeeking ? "正在偷看原文（3 秒后自动遮回）" : "请拿好默写纸和铅笔，看着挖空把横线处补全默写出来")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(controller.isRecitationPeeking ? warmAmber : muted)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background((controller.isRecitationPeeking ? warmAmber : brandGreen).opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: isPoem ? 14 : 11) {
                        ForEach(Array(displayLines.enumerated()), id: \.offset) { idx, line in
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(muted)
                                    .frame(width: 24, height: 24)
                                    .background(paperBg, in: Circle())
                                if isPoem { Spacer(minLength: 0) }
                                Text(controller.isRecitationPeeking ? AttributedString(line) : styledClozeLine(line))
                                    .font(.custom("STKaiti", size: lineFontSize).weight(.bold))
                                    .foregroundStyle(ink)
                                    .multilineTextAlignment(isPoem ? .center : .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                if isPoem { Spacer(minLength: 0) }
                            }
                            .frame(maxWidth: .infinity, alignment: isPoem ? .center : .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(warmPaper.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(warmAmber.opacity(0.22), lineWidth: 1))
                        }
                    }
                    .padding(.vertical, 4)
                }

                HStack(spacing: 10) {
                    Button {
                        controller.peekRecitationForThreeSeconds()
                    } label: {
                        Label(controller.isRecitationPeeking ? "遮回挖空" : "偷看原文 3 秒", systemImage: controller.isRecitationPeeking ? "eye.slash" : "eye")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                    Button {
                        controller.speakRecitationFull()
                    } label: {
                        Label(controller.isRecitationSpeaking ? "停止朗读" : "听朗读提示", systemImage: controller.isRecitationSpeaking ? "stop.fill" : "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                    Spacer()

                    Button {
                        controller.startRecitationSelfCheck()
                    } label: {
                        Label("写完啦，去核对原文", systemImage: "checkmark.seal.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
            }

        case .fullWrite:
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: controller.isRecitationPeeking ? "eye.fill" : "doc.text.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(controller.isRecitationPeeking ? warmAmber : skyBlue)
                    Text(controller.isRecitationPeeking ? "正在偷看原文（3 秒后自动遮回）" : "请在默写纸上独立整篇默写《\(item.title)》，一共 \(item.bodyLines.count) 句")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(controller.isRecitationPeeking ? warmAmber : muted)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background((controller.isRecitationPeeking ? warmAmber : skyBlue).opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 11) {
                        ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                            let charCount = line.filter { !("，。！？；、：“”《》（） ".contains($0)) }.count
                            HStack(spacing: 12) {
                                Text("第 \(idx + 1) 句")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(skyBlue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(skyBlue.opacity(0.10), in: Capsule())

                                if controller.isRecitationPeeking {
                                    Text(line)
                                        .font(.custom("STKaiti", size: lineFontSize - 2).weight(.bold))
                                        .foregroundStyle(ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("共 \(charCount) 个字 · 请在纸上写出本句")
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(muted.opacity(0.85))
                                        Rectangle()
                                            .fill(ink.opacity(0.14))
                                            .frame(height: 1.2)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(warmPaper.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(controller.isRecitationPeeking ? warmAmber.opacity(0.45) : ink.opacity(0.09), lineWidth: 1)
                            )
                        }
                    }
                    .padding(.vertical, 4)
                }

                HStack(spacing: 10) {
                    Button {
                        controller.peekRecitationForThreeSeconds()
                    } label: {
                        Label(controller.isRecitationPeeking ? "遮回原文" : "偷看原文 3 秒", systemImage: controller.isRecitationPeeking ? "eye.slash" : "eye")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                    Button {
                        controller.speakRecitationFull()
                    } label: {
                        Label(controller.isRecitationSpeaking ? "停止朗读" : "朗读全篇", systemImage: controller.isRecitationSpeaking ? "stop.fill" : "speaker.wave.2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                    Spacer()

                    Button {
                        controller.startRecitationSelfCheck()
                    } label: {
                        Label("默写完了，去核对原文", systemImage: "checkmark.seal.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                }
            }
        }
    }

    private func recitationCheckBody(for item: ChineseRecitationItem) -> some View {
        let total = item.bodyLines.count
        let checked = total - controller.unmarkedRecitationLineCount
        let allChecked = controller.allRecitationLinesMarked

        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("对照原文逐句核对")
                        .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Text("每一句都要诚实检查错别字、漏字和标点，再点「对了」或「错了」")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                Spacer()
                statusPill(
                    allChecked ? "已全部核对 \(total)/\(total)" : "已核对 \(checked) / \(total) 句",
                    icon: allChecked ? "checkmark.seal.fill" : "checklist",
                    tint: allChecked ? brandGreen : warmAmber
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(paperBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                        let mark = controller.recitationLineMarks[idx]
                        let isRight = mark == true
                        let isWrong = mark == false

                        HStack(alignment: .center, spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                .foregroundStyle(isWrong ? coralRed : (isRight ? brandGreen : muted))
                                .frame(width: 26, height: 26)
                                .background(
                                    (isWrong ? coralRed : (isRight ? brandGreen : ink)).opacity(0.10),
                                    in: Circle()
                                )

                            Text(line)
                                .font(.custom("STKaiti", size: item.category == .poem ? 22 : 18).weight(.bold))
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 8)

                            Button {
                                controller.speakRecitationLine(index: idx)
                            } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(muted)
                                    .frame(width: 28, height: 28)
                                    .background(paperBg, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("听这句读音")

                            HStack(spacing: 6) {
                                Button {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                        controller.setRecitationLineMark(index: idx, isCorrect: true)
                                    }
                                } label: {
                                    Label("对了", systemImage: "checkmark")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(isRight ? .white : brandGreen)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(isRight ? brandGreen : brandGreen.opacity(0.11), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()

                                Button {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                                        controller.setRecitationLineMark(index: idx, isCorrect: false)
                                    }
                                } label: {
                                    Label("错了", systemImage: "xmark")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundStyle(isWrong ? .white : coralRed)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(isWrong ? coralRed : coralRed.opacity(0.11), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(
                            isWrong ? coralRed.opacity(0.05) : (isRight ? brandGreen.opacity(0.05) : Color.white),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(
                                    isWrong ? coralRed.opacity(0.6) : (isRight ? brandGreen.opacity(0.55) : ink.opacity(0.10)),
                                    lineWidth: (isWrong || isRight) ? 1.5 : 1
                                )
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 10) {
                Button {
                    controller.recitationPhase = .study
                } label: {
                    Label("返回重写", systemImage: "chevron.left")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))

                Spacer()

                if !allChecked {
                    Text("还有 \(controller.unmarkedRecitationLineCount) 句待核对")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(warmAmber)
                }

                Button {
                    Task { await controller.submitRecitationSession() }
                } label: {
                    Label(controller.isSubmittingRecitation ? "提交中…" : "交卷领小芽能量", systemImage: "sparkles")
                }
                .disabled(!allChecked || controller.isSubmittingRecitation)
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }
        }
    }

    private func recitationDoneBody(for item: ChineseRecitationItem) -> some View {
        let summary = controller.lastRecitationSummary
        let total = summary?.totalLines ?? item.bodyLines.count
        let correct = summary?.correctLines ?? total
        let missed = summary?.missedIndices ?? []

        return VStack(spacing: 16) {
            Spacer(minLength: 4)
            ChineseIconMedallion(
                systemName: missed.isEmpty ? "rosette" : "leaf.fill",
                colors: missed.isEmpty ? [brandGreen, Color(red: 0.25, green: 0.72, blue: 0.56)] : [warmAmber, brandGreen],
                size: 66
            )

            Text(missed.isEmpty ? "《\(item.title)》全部过关！" : "《\(item.title)》背默打卡完成！")
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            HStack(spacing: 10) {
                statusPill("正确 \(correct) / \(total) 句", icon: "checkmark.seal.fill", tint: missed.isEmpty ? brandGreen : warmAmber)
                if let msg = summary?.rewardMessage, !msg.isEmpty {
                    statusPill(Self.cleanDisplayText(msg), icon: "sparkles", tint: brandGreen)
                }
            }

            if !missed.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("这 \(missed.count) 句明天会安排再复习，趁热再看一眼：")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(coralRed)
                    ForEach(missed, id: \.self) { idx in
                        if item.bodyLines.indices.contains(idx) {
                            Text("· \(item.bodyLines[idx])")
                                .font(.custom("STKaiti", size: 18).weight(.bold))
                                .foregroundStyle(ink)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: 540, alignment: .leading)
                .background(coralRed.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(coralRed.opacity(0.24), lineWidth: 1))
            }

            HStack(spacing: 12) {
                Button {
                    controller.recitationPhase = .study
                } label: {
                    Label("再看一遍原文", systemImage: "book.fill")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))

                Button {
                    controller.moveToNextDueRecitation()
                } label: {
                    Label("继续练下一篇", systemImage: "arrow.right.circle.fill")
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }
            .padding(.top, 4)
            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func styledClozeLine(_ line: String) -> AttributedString {
        let parts = line.components(separatedBy: "____")
        var result = AttributedString()
        for (idx, part) in parts.enumerated() {
            if !part.isEmpty {
                var seg = AttributedString(part)
                seg.foregroundColor = ink
                result.append(seg)
            }
            if idx < parts.count - 1 {
                var blank = AttributedString("  ＿＿＿＿  ")
                blank.foregroundColor = warmAmber
                result.append(blank)
            }
        }
        return result
    }

    // MARK: - Screen 4: Clean Kid Word Bank

    private var wordBankWorkspaceView: some View {
        let visibleWords = controller.snapshot.words.filter { $0.status != .ignored }
        let pestKeys = Set(growth.snapshot.activePests.map(\.refKey))
        let filtered: [DictationWord] = visibleWords.filter { w in
            switch wordBankFilter {
            case .all: return true
            case .learning: return w.status == .active && w.srsStage == 0
            case .reviewing: return w.status == .active && w.srsStage > 0
            case .mastered: return w.status == .mastered
            case .pests: return pestKeys.contains(w.text)
            }
        }

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                // Filter Pills
                HStack(spacing: 6) {
                    ForEach(WordBankFilter.allCases, id: \.self) { f in
                        let count: Int = {
                            switch f {
                            case .all: return visibleWords.count
                            case .learning: return visibleWords.filter { $0.status == .active && $0.srsStage == 0 }.count
                            case .reviewing: return visibleWords.filter { $0.status == .active && $0.srsStage > 0 }.count
                            case .mastered: return visibleWords.filter { $0.status == .mastered }.count
                            case .pests: return visibleWords.filter { pestKeys.contains($0.text) }.count
                            }
                        }()
                        if f != .pests || count > 0 {
                            let chipAccent = f == .pests ? coralRed : brandGreen
                            let isSelected = wordBankFilter == f
                            Button {
                                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                    wordBankFilter = f
                                }
                            } label: {
                                Text("\(f.rawValue) \(count)")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(isSelected ? chipAccent : ink)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(XiaoyaChipButtonStyle(accent: chipAccent, isSelected: isSelected, shape: Capsule()))
                        }
                    }
                }

                Spacer()

                Button {
                    openWordEntryModal()
                } label: {
                    Label("加新词", systemImage: "plus")
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
            }

            if filtered.isEmpty {
                VStack(spacing: 14) {
                    ChineseIconMedallion(systemName: "text.book.closed.fill", colors: [brandGreen, Color(red: 0.24, green: 0.74, blue: 0.56)], size: 60)
                    Text(visibleWords.isEmpty ? "词库还是空的，快加几个今天要默的词吧" : "这个分类下还没有词语哦")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    if visibleWords.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                controller.activeCaptureMode = .extractWords
                            } label: {
                                Label("拍课本识词", systemImage: "camera.viewfinder")
                            }
                            .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))

                            Button {
                                openWordEntryModal()
                            } label: {
                                Label("开口说 / 手动加词", systemImage: "mic.fill")
                            }
                            .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 162, maximum: 196), spacing: 12)], spacing: 12) {
                        ForEach(filtered) { w in
                            let isPest = pestKeys.contains(w.text)
                            let resolvedPinyin = w.pinyin.isEmpty ? ChineseStudyController.lookupPinyin(for: w.text) : w.pinyin
                            VStack(spacing: 6) {
                                HStack(alignment: .center) {
                                    if isPest {
                                        Label("错字虫", systemImage: "ant.fill")
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .foregroundStyle(coralRed)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(coralRed.opacity(0.11), in: Capsule())
                                    } else if w.status == .mastered {
                                        Label("已掌握", systemImage: "star.fill")
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .foregroundStyle(brandGreen)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(brandGreen.opacity(0.11), in: Capsule())
                                    } else {
                                        Text(w.srsStage > 0 ? "巩固中" : "新学")
                                            .font(.system(size: 10, weight: .bold, design: .rounded))
                                            .foregroundStyle(muted)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(paperBg, in: Capsule())
                                    }

                                    Spacer()

                                    Button {
                                        controller.speakPlainText(w.text)
                                    } label: {
                                        Image(systemName: "speaker.wave.2.fill")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(brandGreen)
                                            .frame(width: 26, height: 26)
                                            .background(brandGreen.opacity(0.10), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                    .help("听读音")
                                }

                                VStack(spacing: 3) {
                                    if !resolvedPinyin.isEmpty {
                                        Text(resolvedPinyin)
                                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    Text(w.text)
                                        .font(.custom("STKaiti", size: 28).weight(.bold))
                                        .foregroundStyle(ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 2)
                                .padding(.bottom, 6)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(isPest ? coralRed.opacity(0.05) : Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(isPest ? coralRed.opacity(0.35) : ink.opacity(0.08), lineWidth: 1.2)
                            )
                            .shadow(color: ink.opacity(0.04), radius: 6, y: 2)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                controller.inspectingStrokeWord = w.text
                            }
                            .xiaoyaPointerHover()
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Kid-Friendly Split-Pane Voice-First Word Entry Studio

    private func openWordEntryModal() {
        controller.prepareWordEntryStudio()
    }

    private func closeWordEntryModal() {
        controller.stopVoiceWordLoop(cancelPendingFinal: true)
        controller.showWordEntrySheet = false
    }

    private var kidWordEntryOverlay: some View {
        let readyCount = controller.readyStagedWordCount

        return VStack(spacing: 0) {
            // Main Split-Pane Stage: Compact Left Voice Column | Spacious Right Word Gallery (In-Place, Zero Modal Stacking!)
            HStack(spacing: 0) {
                // LEFT PANE: Slim Voice Command Column
                VStack(spacing: 14) {
                    Spacer(minLength: 10)

                    ChineseVoiceOrbButton(
                        isActive: controller.isVoiceWordLoopActive,
                        isHearingSpeech: controller.isVoiceWordSpeakingNow,
                        audioLevel: controller.voiceAudioLevel,
                        skyBlue: skyBlue,
                        coralRed: coralRed,
                        brandGreen: brandGreen,
                        reduceMotion: reduceMotion
                    ) {
                        controller.toggleVoiceWordLoop()
                    }

                    Text(
                        controller.isVoiceWordLoopActive
                            ? (controller.isVoiceWordSpeakingNow ? "听到了…" : "正在聆听…")
                            : "开口说词"
                    )
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(controller.isVoiceWordLoopActive ? (controller.isVoiceWordSpeakingNow ? brandGreen : coralRed) : ink)
                    .animation(.easeInOut(duration: 0.16), value: controller.isVoiceWordLoopActive)
                    .animation(.easeInOut(duration: 0.16), value: controller.isVoiceWordSpeakingNow)

                    if controller.isVoiceWordLoopActive {
                        Button {
                            controller.stopVoiceWordLoop(cancelPendingFinal: false)
                        } label: {
                            Label("停止", systemImage: "stop.fill")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: coralRed))
                    } else {
                        Button {
                            controller.stopVoiceWordLoop(cancelPendingFinal: true)
                            controller.showWordEntrySheet = false
                            controller.activeCaptureMode = .extractWords
                        } label: {
                            Label("拍课本识词", systemImage: "camera.viewfinder")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                    }

                    Spacer(minLength: 10)

                    // Minimal single-line manual input at bottom
                    HStack(spacing: 6) {
                        TextField("打字加词", text: $controller.manualWordsInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .onSubmit {
                                controller.stageManualWordInput()
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Color.white, in: Capsule())
                            .overlay(Capsule().stroke(ink.opacity(0.11), lineWidth: 1))

                        Button {
                            controller.stageManualWordInput()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(
                                    controller.manualWordsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? muted.opacity(0.35)
                                        : brandGreen,
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(controller.manualWordsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .xiaoyaPointerHover()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
                .frame(width: 238)
                .frame(maxHeight: .infinity)
                .background(paperBg)

                    Divider().opacity(0.45)

                    // RIGHT PANE: Generous 3-Column Word Flashcard Gallery
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text("\(readyCount) 个新词")
                                .font(.system(size: 13.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(readyCount > 0 ? ink : muted)

                            if controller.inFlightVoiceWordCount > 0 {
                                HStack(spacing: 5) {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(skyBlue)
                                    Text("识别中…")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(skyBlue)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(skyBlue.opacity(0.10), in: Capsule())
                                .transition(.opacity.combined(with: .scale(scale: 0.88)))
                            }

                            Spacer()

                            if readyCount > 0 {
                                Button("清空") {
                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                        controller.clearStagedWords()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                                .xiaoyaPointerHover()
                            }
                        }

                        if controller.stagedEntryWords.isEmpty {
                            VStack(spacing: 14) {
                                HStack(spacing: 12) {
                                    ForEach([("hú dié", "蝴蝶"), ("fēi yáng", "飞扬"), ("gū dān", "孤单")], id: \.1) { py, word in
                                        VStack(spacing: 3) {
                                            Text(py)
                                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted.opacity(0.55))
                                            Text(word)
                                                .font(.custom("STKaiti", size: 22).weight(.bold))
                                                .foregroundStyle(muted.opacity(0.55))
                                        }
                                        .frame(width: 96, height: 68)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                                .foregroundStyle(ink.opacity(0.14))
                                        )
                                    }
                                }
                                Text("开口说词，词语会飞到这里")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(muted.opacity(0.85))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(paperBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(ink.opacity(0.06), lineWidth: 1)
                            )
                        } else {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVGrid(
                                        columns: [GridItem(.adaptive(minimum: 162, maximum: 196), spacing: 12)],
                                        spacing: 12
                                    ) {
                                        ForEach(controller.stagedEntryWords) { item in
                                            ChineseStagedWordCardView(
                                                item: item,
                                                isHighlighted: controller.highlightedStagedWordId == item.id,
                                                accent: brandGreen,
                                                skyBlue: skyBlue,
                                                ink: ink,
                                                muted: muted,
                                                paperBg: paperBg,
                                                onSpeak: { text in
                                                    controller.speakPlainText(text)
                                                },
                                                onUpdate: { newText in
                                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                                        controller.updateStagedWord(id: item.id, newText: newText)
                                                    }
                                                },
                                                onDelete: {
                                                    withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                                        controller.removeStagedWord(id: item.id)
                                                    }
                                                }
                                            )
                                            .id(item.id)
                                            .transition(.asymmetric(
                                                insertion: reduceMotion
                                                    ? .opacity
                                                    : .offset(x: -148, y: -8)
                                                        .combined(with: .scale(scale: 0.72, anchor: .leading))
                                                        .combined(with: .opacity),
                                                removal: .scale(scale: 0.82).combined(with: .opacity)
                                            ))
                                        }
                                    }
                                    .padding(14)
                                }
                                .background(paperBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(ink.opacity(0.06), lineWidth: 1)
                                )
                                .onChange(of: controller.stagedEntryWords.count) { _, _ in
                                    if let lastId = controller.stagedEntryWords.last?.id {
                                        withAnimation(.easeOut(duration: 0.24)) {
                                            proxy.scrollTo(lastId, anchor: .bottom)
                                        }
                                    }
                                }
                            }
                            .animation(
                                reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.42, dampingFraction: 0.72),
                                value: controller.stagedEntryWords
                            )
                        }

                        // Right Pane Bottom Action Footer
                        HStack {
                            Spacer()

                            Button {
                                Task { await controller.commitStagedWords() }
                            } label: {
                                Label(
                                    readyCount > 0 ? "加入今日默写（\(readyCount)）" : "加入今日默写",
                                    systemImage: "checkmark"
                                )
                                .padding(.horizontal, 6)
                            }
                            .buttonStyle(ChinesePrimaryPillButtonStyle(tint: brandGreen))
                            .disabled(readyCount == 0 && controller.manualWordsInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(.top, 2)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if let fly = controller.flyingWordEvent, !reduceMotion {
                ChineseFlyingWordFlightView(
                    text: fly.text,
                    accent: brandGreen,
                    skyBlue: skyBlue
                )
                .id(fly.id)
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(brandGreen.opacity(0.16), lineWidth: 1.2))
        .shadow(color: ink.opacity(0.06), radius: 14, y: 5)
    }

    // MARK: - AI Scanning & Live Visual Grading Overlay

    private func aiGradingVisualOverlay(_ state: ChineseAIGradingVisualState) -> some View {
        ZStack {
            Color.black.opacity(0.32)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

            VStack(spacing: 0) {
                // Header
                HStack(spacing: 10) {
                    Image(systemName: state.isScanning ? "viewfinder" : (state.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(state.errorMessage != nil ? Color.orange : brandGreen)
                        .frame(width: 28, height: 28)
                        .background((state.errorMessage != nil ? Color.orange : brandGreen).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(aiVisualTitle(for: state.mode))
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                        Text(state.stageLabel)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }

                    Spacer()

                    if state.mode == .scoreHandwriting && state.anchorCountUsed > 0 {
                        statusPill("已对齐家长 \(state.anchorCountUsed) 条锚点", icon: "slider.horizontal.3", tint: brandGreen)
                    } else if state.isScanning {
                        statusPill("实时分析中", icon: "sparkles", tint: brandGreen)
                    } else if state.isComplete {
                        statusPill("已完成", icon: "checkmark", tint: brandGreen)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.92))

                Divider().opacity(0.5)

                // Dual-column body
                HStack(alignment: .top, spacing: 18) {
                    aiScanningPhotoPane(state)
                        .frame(width: 340)

                    aiVisualDetailsPane(state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.5)

                // Footer CTA bar
                HStack(spacing: 10) {
                    if state.isScanning {
                        ProgressView(value: state.progress, total: 1.0)
                            .tint(brandGreen)
                            .frame(maxWidth: 220)
                        Text("\(Int((state.progress * 100).rounded()))%")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(muted)
                    } else if let err = state.errorMessage {
                        Text(err)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .lineLimit(2)
                    } else if let total = state.aiTotal, state.mode == .scoreHandwriting {
                        Text("AI 建议总分：\(total) / 25 分")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    } else if state.mode == .gradeDictation && state.isComplete {
                        let wrongCount = state.gradedWords.filter(\.isWrong).count
                        let correctCount = max(0, state.gradedWords.count - wrongCount)
                        Text("已核对 \(state.gradedWords.count) 词 · 正确 \(correctCount) · 待订正 \(wrongCount)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    } else if state.mode == .extractWords && state.isComplete {
                        Text("共识取 \(state.extractedCandidates.count) 个词语")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                    }

                    Spacer()

                    if state.isScanning {
                        Button("取消") {
                            controller.cancelActiveAITask()
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                    } else if state.errorMessage != nil {
                        Button("关闭") {
                            controller.cancelActiveAITask()
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))

                        Button(aiFallbackButtonTitle(for: state.mode)) {
                            controller.dismissAIGradingVisualAndContinue()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                    } else {
                        Button("取消") {
                            controller.cancelActiveAITask()
                        }
                        .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))

                        Button(aiConfirmButtonTitle(for: state.mode)) {
                            controller.dismissAIGradingVisualAndContinue()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
                .background(Color.white.opacity(0.92))
            }
            .frame(maxWidth: 920, maxHeight: 590)
            .background(Color(red: 0.985, green: 0.985, blue: 0.975), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.75), lineWidth: 1.2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
            .padding(24)
        }
    }

    private func aiScanningPhotoPane(_ state: ChineseAIGradingVisualState) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.09, green: 0.12, blue: 0.11))

            if let data = state.imageData, let nsImage = NSImage(data: data) {
                GeometryReader { geo in
                    ZStack {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geo.size.width, height: geo.size.height)

                        if state.isScanning && !reduceMotion {
                            TimelineView(.animation) { context in
                                let phase = (context.date.timeIntervalSinceReferenceDate * 0.55).truncatingRemainder(dividingBy: 2.0)
                                let normalizedY = phase <= 1.0 ? phase : (2.0 - phase)
                                let beamY = geo.size.height * normalizedY
                                ZStack {
                                    LinearGradient(
                                        colors: [
                                            brandGreen.opacity(0.0),
                                            brandGreen.opacity(0.28),
                                            brandGreen.opacity(0.85),
                                            brandGreen.opacity(0.18),
                                            brandGreen.opacity(0.0),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    .frame(height: 54)
                                    .position(x: geo.size.width / 2, y: beamY)

                                    Rectangle()
                                        .fill(brandGreen.opacity(0.95))
                                        .frame(width: geo.size.width, height: 2)
                                        .shadow(color: brandGreen.opacity(0.8), radius: 6, y: 0)
                                        .position(x: geo.size.width / 2, y: beamY)
                                }
                            }
                        }

                        // Viewfinder corner accents
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                state.isScanning ? brandGreen.opacity(0.65) : (state.isComplete ? brandGreen.opacity(0.45) : Color.white.opacity(0.2)),
                                style: StrokeStyle(lineWidth: 1.5, dash: state.isScanning ? [8, 6] : [])
                            )
                            .padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.viewfinder")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.55))
                    Text("照片预览")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }

            // Bottom overlay status badge
            VStack {
                Spacer()
                HStack(spacing: 6) {
                    if state.isScanning {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: state.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    Text(state.isScanning ? "扫描识别中…" : (state.errorMessage == nil ? "扫描分析完成" : "未能完成识别"))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.62), in: Capsule())
                .padding(.bottom, 12)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func aiVisualDetailsPane(_ state: ChineseAIGradingVisualState) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 1. Mode-specific live structured results
                switch state.mode {
                case .scoreHandwriting:
                    if let imp = state.firstImpression {
                        aiHandwritingFirstImpressionCard(imp)
                    }
                    aiHandwritingDimensionsCard(state)
                    if !state.bestChars.isEmpty || (state.fixChar?.char.isEmpty == false) {
                        aiHandwritingHighlightsCard(state)
                    }
                case .gradeDictation:
                    aiDictationItemsCard(state)
                case .extractWords:
                    aiExtractedWordsCard(state)
                }

                // 2. Live AI thinking & reasoning box
                aiThinkingStreamCard(state)

                // 3. Expanded parent coaching tip (for handwriting)
                if state.mode == .scoreHandwriting && !state.parentTip.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("给家长的沟通小贴士", systemImage: "person.2.fill")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                        Text(XiaoyaTextSanitizer.clean(state.parentTip))
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                            .lineSpacing(3.5)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(brandGreen.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(brandGreen.opacity(0.22), lineWidth: 1)
                    )
                }

                // 4. Final overall comment (skip duplicate if identical to firstImpression summary)
                if !state.overallComment.isEmpty && state.overallComment != state.firstImpression?.summary {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("老师总评", systemImage: "text.bubble.fill")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                        Text(XiaoyaTextSanitizer.clean(state.overallComment))
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                            .lineSpacing(3)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(ink.opacity(0.09), lineWidth: 1)
                    )
                }
            }
            .padding(.trailing, 4)
        }
    }

    private func aiHandwritingFirstImpressionCard(_ imp: ChineseStudyFirstImpression) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("整体 3 秒第一印象", systemImage: "eye.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(XiaoyaTextSanitizer.clean(imp.tier))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(brandGreen.opacity(0.12), in: Capsule())
                Spacer()
            }
            if !imp.summary.isEmpty {
                Text(XiaoyaTextSanitizer.clean(imp.summary))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.88))
                    .lineSpacing(3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(brandGreen.opacity(0.22), lineWidth: 1)
        )
    }

    private func aiHandwritingDimensionsCard(_ state: ChineseAIGradingVisualState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("五项评分单（满分 25）", systemImage: "checklist")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if let total = state.aiTotal {
                    let fivePt = String(format: "%.1f", Double(total) / 5.0)
                    Text("\(total) / 25（\(fivePt) 分制）")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(brandGreen)
                }
            }

            ForEach(state.dimensions) { dim in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(dim.label)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                            .frame(width: 34, alignment: .leading)

                        HStack(spacing: 3) {
                            ForEach(1...5, id: \.self) { star in
                                Capsule()
                                    .fill(dim.score != nil && star <= (dim.score ?? 0) ? brandGreen : ink.opacity(0.09))
                                    .frame(width: 18, height: 6)
                            }
                        }

                        if let score = dim.score {
                            Text("\(score) / 5")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(score <= 3 ? Color.orange : brandGreen)
                        } else {
                            Text(state.isScanning ? "定位核查中…" : "待评")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                        }
                        Spacer()
                    }
                    if !dim.comment.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(dim.comment))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ink.opacity(0.76))
                            .lineSpacing(2.5)
                            .padding(.leading, 42)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(dim.score != nil ? brandGreen.opacity(0.18) : ink.opacity(0.06), lineWidth: 1)
                )
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func aiHandwritingHighlightsCard(_ state: ChineseAIGradingVisualState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !state.bestChars.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("今日好字榜", systemImage: "star.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(brandGreen)
                    VStack(spacing: 6) {
                        ForEach(Array(state.bestChars.enumerated()), id: \.offset) { _, best in
                            HStack(alignment: .top, spacing: 8) {
                                Text(best.char)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(ink)
                                    .frame(width: 30, height: 30)
                                    .background(brandGreen.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(XiaoyaTextSanitizer.clean(best.tag))
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(brandGreen)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(brandGreen.opacity(0.1), in: Capsule())
                                        if let loc = best.location, !loc.isEmpty {
                                            Text(XiaoyaTextSanitizer.clean(loc))
                                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted)
                                        }
                                    }
                                    Text(XiaoyaTextSanitizer.clean(best.reason))
                                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.82))
                                        .lineSpacing(2)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
            if let fix = state.fixChar, !fix.char.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(fix.char)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(Color.orange)
                            .frame(width: 38, height: 38)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("明日攻克单字")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.orange)
                                if let loc = fix.location, !loc.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(loc))
                                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                }
                                Spacer()
                                Text("练 \(fix.practiceCount) 遍")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(muted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(ink.opacity(0.06), in: Capsule())
                            }
                            if let prob = fix.currentProblem, !prob.isEmpty {
                                Text("现在的问题：\(XiaoyaTextSanitizer.clean(prob))")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineSpacing(2)
                            }
                            Text("改成这样就得分：\(XiaoyaTextSanitizer.clean(fix.howToFix))")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                                .lineSpacing(2.5)
                        }
                    }
                    if !fix.tomorrowRule.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "target")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(brandGreen)
                            Text("明天只改这一条：\(XiaoyaTextSanitizer.clean(fix.tomorrowRule))")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(brandGreen)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(brandGreen.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(10)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.orange.opacity(0.26), lineWidth: 1))
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func aiDictationItemsCard(_ state: ChineseAIGradingVisualState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("逐词核对结果", systemImage: "text.badge.checkmark")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("已检 \(state.gradedWords.count) 词")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(muted)
            }

            if state.gradedWords.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(brandGreen)
                    Text(state.isScanning ? "正在逐词定位并对比标准词表…" : "暂无词条结果")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(state.gradedWords) { item in
                    let isUnmatched = item.errorType == "unmatched"
                    let accent: Color = item.isWrong ? Color.red.opacity(0.85) : (isUnmatched ? Color.orange : brandGreen)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Image(systemName: item.isWrong ? "xmark.circle.fill" : (isUnmatched ? "questionmark.circle.fill" : "checkmark.circle.fill"))
                                .font(.system(size: 13))
                                .foregroundStyle(accent)
                            Text(item.text)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            if item.isWrong && !item.recognizedText.isEmpty {
                                Text("识别为「\(item.recognizedText)」")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.red.opacity(0.8))
                            }
                            Spacer()
                            Text(dictationErrorBadge(item.errorType, isWrong: item.isWrong))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(accent.opacity(0.11), in: Capsule())
                        }
                        if !item.reason.isEmpty {
                            Text(item.reason)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                                .padding(.leading, 21)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent.opacity(item.isWrong || isUnmatched ? 0.25 : 0.14), lineWidth: 1))
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func aiExtractedWordsCard(_ state: ChineseAIGradingVisualState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("已识取生字词语", systemImage: "text.magnifyingglass")
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink)

            if state.extractedCandidates.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(brandGreen)
                    Text(state.isScanning ? "正在从课本画面中提取重点词语…" : "未识别到明显词语")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(state.extractedCandidates, id: \.text) { cand in
                        VStack(spacing: 2) {
                            Text(cand.text)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            if !cand.pinyin.isEmpty {
                                Text(cand.pinyin)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(muted)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(brandGreen.opacity(0.2), lineWidth: 1))
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func aiThinkingStreamCard(_ state: ChineseAIGradingVisualState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(muted)
                Text("AI 观察与思考过程")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                if state.isScanning {
                    Circle()
                        .fill(brandGreen)
                        .frame(width: 6, height: 6)
                }
                Spacer()
            }

            if state.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(state.isScanning ? "正在仔细观察纸面字形、结构比例与笔画细节，稍后展示分析过程…" : "当前视觉模型未返回额外思考摘要，已给出逐项结果。")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineSpacing(3)
            } else {
                Text(state.thinkingText)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.82))
                    .lineSpacing(3.5)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(ink.opacity(0.08), lineWidth: 1)
        )
    }

    private func aiVisualTitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "课本拍照识词"
        case .gradeDictation: return "默写纸 AI 批改"
        case .scoreHandwriting: return "硬笔写字 25 分五维评估"
        }
    }

    private func aiConfirmButtonTitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "确认并加入词库"
        case .gradeDictation: return "去核对批改结果"
        case .scoreHandwriting: return "确认分数去自检"
        }
    }

    private func aiFallbackButtonTitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "手动输入词语"
        case .gradeDictation: return "切换手动批改"
        case .scoreHandwriting: return "切换手动自评"
        }
    }

    private func dictationErrorBadge(_ type: String, isWrong: Bool) -> String {
        switch type {
        case "missing": return "漏写"
        case "wrong_char": return "错别字"
        case "stroke_error": return "笔画误"
        case "homophone": return "同音字"
        case "unmatched": return "待核对"
        default: return isWrong ? "有误" : "正确"
        }
    }

    // MARK: - AI Thinking Overlay (fallback)

    private var aiThinkingOverlay: some View {
        ZStack {
            Color.black.opacity(0.26)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                    .tint(brandGreen)
                Text(controller.aiStatusText.isEmpty ? "小芽正在认真看图…" : controller.aiStatusText)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Button {
                    controller.cancelActiveAITask()
                } label: {
                    Text("取消")
                }
                .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 26)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
        }
    }

    // MARK: - Shared Reusable Micro-Components

    private func statusPill(_ text: String, icon: String, tint: Color) -> some View {
        XiaoyaStatusBadge(text: text, symbol: icon, tint: tint)
    }

    private func modeChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .bold, design: .rounded))
            .foregroundStyle(selected ? .white : muted)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(selected ? brandGreen : Color.clear, in: Capsule())
            .xiaoyaPointerHover()
    }

    private func keyCapHint(_ key: String, label: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(ink)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(ink.opacity(0.14), lineWidth: 1))
            Text(label)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
        }
    }

    private func growthRewardBanner(_ reward: ChineseStudyGrowthRewardReceipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Label(reward.qualified ? "小森林成长入账" : "再冲一把就能拿奖", systemImage: reward.qualified ? "sparkles" : "flame")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(reward.qualified ? brandGreen : warmAmber)
                Spacer()
                if reward.fertilizer > 0 {
                    XiaoyaStatusBadge(text: "肥料 +\(reward.fertilizer)", symbol: "leaf", tint: brandGreen)
                }
                if reward.tickets > 0 {
                    XiaoyaStatusBadge(text: "礼券 +\(reward.tickets)", symbol: "ticket", tint: ink)
                }
                if reward.energy > 0 {
                    XiaoyaStatusBadge(text: "能量 +\(reward.energy)", symbol: "bolt", tint: muted)
                }
            }
            if !reward.message.isEmpty {
                Text(Self.cleanDisplayText(reward.message))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ink)
            }
            if reward.slowedByPests {
                Text("果园还有顽固错字虫，捉走虫子即可恢复全速生长")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(coralRed)
            }
            ForEach(reward.questUpdates, id: \.questId) { qu in
                Label("活动「\(Self.cleanDisplayText(qu.title))」进度 \(qu.currentValue)/\(qu.targetValue)" + (qu.justCompleted ? "（可去小森林领奖）" : ""), systemImage: "gift")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder((reward.qualified ? brandGreen : warmAmber).opacity(0.24), lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private static func cleanDisplayText(_ raw: String) -> String {
        XiaoyaTextSanitizer.clean(raw)
    }

    private func captureTitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "拍一页课本，圈出词语"
        case .gradeDictation: return "拍下默写纸，AI 逐词批改"
        case .scoreHandwriting: return "拍下作业本，AI 帮打 25 分"
        }
    }

    private func captureSubtitle(for mode: ChineseStudyCaptureMode) -> String {
        switch mode {
        case .extractWords: return "拍好后拖框圈出词语表，小芽自动帮你放进词库"
        case .gradeDictation: return "把刚才手写的默写纸平放拍清，小芽逐词核对"
        case .scoreHandwriting: return "照片同步给爸爸妈妈，AI 当场给出五维打分与练字建议"
        }
    }

    private func scoreTint(_ val: Int) -> Color {
        if val <= 2 { return coralRed }
        if val == 3 { return warmAmber }
        return brandGreen
    }

    private func label(for tag: HomeworkTypeTag) -> String {
        switch tag {
        case .copy: return "抄写"
        case .exam: return "卷子"
        case .workbook: return "练习册"
        }
    }

    private func kidHint(for dim: HandwritingDimension) -> String {
        switch dim {
        case .grid: return "上留空、下贴线，不飞出格子"
        case .spacing: return "字和字中间空半个字，不粘一起"
        case .structure: return "左窄右宽、上紧下松，不歪倒"
        case .mainStroke: return "最长的那一横或撇捺写舒展"
        case .neatness: return "没涂改，写错只划一条线"
        }
    }

    private func checkLabels(for dim: HandwritingDimension) -> [String] {
        switch dim {
        case .grid: return ["上面留空", "下面贴线，不出格", "左右不撞线", "字占格 2/3 以上"]
        case .spacing: return ["字与字空半个字", "一排字底部对齐", "没有粘连", "大小一致"]
        case .structure: return ["左窄右宽（左占 1/3）", "上紧下松", "重心压竖中线", "部件不散"]
        case .mainStroke: return ["长横写足", "撇捺舒展", "竖是直的", "钩/斜钩拉出去"]
        case .neatness: return ["没有涂改（错了只划一条线）", "没有涂黑或圈掉", "没有用修正带涂花", "没有擦破重描"]
        }
    }

    private func quickFixPhrases(for dim: HandwritingDimension) -> [String] {
        switch dim {
        case .grid: return ["下面贴底线", "占格 2/3 以上", "上面留一点空"]
        case .spacing: return ["中间空半个字", "底部对齐", "笔画不粘连"]
        case .structure: return ["左窄右宽", "重心压中线", "上紧下松"]
        case .mainStroke, .neatness: return ["长横写舒展", "撇捺写开", "中竖写直"]
        }
    }
}

// MARK: - Bespoke OS-Grade Button Styles & Vector Components

private struct ChinesePrimaryPillButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8.5)
            .background(
                tint.opacity(isHovered && isEnabled ? 0.92 : 1.0),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
            .shadow(color: tint.opacity(isEnabled ? (isHovered ? 0.24 : 0.16) : 0), radius: isHovered ? 8 : 5, y: isHovered ? 3 : 2)
            .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.97 : (isHovered ? 1.015 : 1.0)) : 1.0)
            .opacity(isEnabled ? 1 : 0.42)
            .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
    }
}

private struct ChineseSoftPillButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                isHovered && isEnabled ? tint.opacity(0.08) : XiaoyaPalette.cardSurface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isHovered && isEnabled ? tint.opacity(0.30) : XiaoyaPalette.hairline,
                        lineWidth: 1
                    )
            )
            .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.97 : (isHovered ? 1.015 : 1.0)) : 1.0)
            .opacity(isEnabled ? 1 : 0.44)
            .animation(XiaoyaMotion.resolve(configuration.isPressed ? XiaoyaMotion.press : XiaoyaMotion.micro, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
    }
}

private struct ChineseIconSquareButtonStyle: ButtonStyle {
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isHovered && isEnabled ? XiaoyaPalette.ink : tint.opacity(0.82))
            .background(
                isHovered && isEnabled ? Color.white : XiaoyaPalette.cardSurface,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isHovered && isEnabled ? XiaoyaPalette.strongHairline : XiaoyaPalette.hairline, lineWidth: 1)
            )
            .scaleEffect(!reduceMotion && isEnabled ? (configuration.isPressed ? 0.95 : (isHovered ? 1.03 : 1.0)) : 1.0)
            .opacity(isEnabled ? 1 : 0.40)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: configuration.isPressed)
            .xiaoyaPointerHover(enabled: isEnabled) { isHovered = $0 }
    }
}

private struct ChineseIconMedallion: View {
    let systemName: String
    let colors: [Color]
    let size: CGFloat

    var body: some View {
        let clamped = min(size, 40)
        let tint = colors.first ?? XiaoyaPalette.ink
        ZStack {
            RoundedRectangle(cornerRadius: clamped * 0.28, style: .continuous)
                .fill(tint.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: clamped * 0.28, style: .continuous)
                        .strokeBorder(tint.opacity(0.20), lineWidth: 1)
                )
            Image(systemName: systemName)
                .font(.system(size: clamped * 0.44, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: clamped, height: clamped)
    }
}

/// Bespoke vector sprout-in-a-pot illustration that grows & blooms as daily tasks are completed.
private struct ChineseGrowingSproutArt: View {
    let done: Int
    let total: Int
    let accent: Color

    var body: some View {
        let ratio = CGFloat(min(done, max(1, total))) / CGFloat(max(1, total))
        let bloomed = done >= total && total > 0

        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [(bloomed ? Color(red: 1.0, green: 0.92, blue: 0.72) : accent.opacity(0.16)), accent.opacity(0.04)],
                        center: .center,
                        startRadius: 4,
                        endRadius: 34
                    )
                )
            Canvas { ctx, s in
                let cx = s.width * 0.5
                // Warm terracotta pot
                let pot = Path { p in
                    p.move(to: CGPoint(x: cx - 15, y: s.height * 0.66))
                    p.addLine(to: CGPoint(x: cx + 15, y: s.height * 0.66))
                    p.addLine(to: CGPoint(x: cx + 11, y: s.height * 0.88))
                    p.addLine(to: CGPoint(x: cx - 11, y: s.height * 0.88))
                    p.closeSubpath()
                }
                ctx.fill(pot, with: .color(Color(red: 0.85, green: 0.55, blue: 0.36)))
                let rim = Path(roundedRect: CGRect(x: cx - 17, y: s.height * 0.62, width: 34, height: 6), cornerRadius: 3)
                ctx.fill(rim, with: .color(Color(red: 0.90, green: 0.62, blue: 0.42)))

                // Stem height grows with completion
                let stemTopY = s.height * (0.52 - 0.22 * ratio)
                let stem = Path { p in
                    p.move(to: CGPoint(x: cx, y: s.height * 0.62))
                    p.addQuadCurve(to: CGPoint(x: cx, y: stemTopY), control: CGPoint(x: cx - 2, y: (s.height * 0.62 + stemTopY) * 0.5))
                }
                ctx.stroke(stem, with: .color(Color(red: 0.14, green: 0.56, blue: 0.38)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))

                // Left & right tender leaves
                let leafScale = 0.75 + 0.32 * ratio
                let leftLeaf = Path { p in
                    p.move(to: CGPoint(x: cx, y: stemTopY + 8))
                    p.addQuadCurve(
                        to: CGPoint(x: cx - 16 * leafScale, y: stemTopY - 2 * leafScale),
                        control: CGPoint(x: cx - 12 * leafScale, y: stemTopY + 10)
                    )
                    p.addQuadCurve(
                        to: CGPoint(x: cx, y: stemTopY + 5),
                        control: CGPoint(x: cx - 6 * leafScale, y: stemTopY - 5 * leafScale)
                    )
                }
                ctx.fill(leftLeaf, with: .color(Color(red: 0.22, green: 0.68, blue: 0.46)))

                let rightLeaf = Path { p in
                    p.move(to: CGPoint(x: cx, y: stemTopY + 6))
                    p.addQuadCurve(
                        to: CGPoint(x: cx + 16 * leafScale, y: stemTopY - 4 * leafScale),
                        control: CGPoint(x: cx + 12 * leafScale, y: stemTopY + 8)
                    )
                    p.addQuadCurve(
                        to: CGPoint(x: cx, y: stemTopY + 3),
                        control: CGPoint(x: cx + 6 * leafScale, y: stemTopY - 7 * leafScale)
                    )
                }
                ctx.fill(rightLeaf, with: .color(Color(red: 0.14, green: 0.58, blue: 0.39)))

                // Golden blossom when all tasks complete!
                if bloomed {
                    let flowerCenter = CGPoint(x: cx, y: stemTopY - 5)
                    for i in 0..<5 {
                        let angle = Double(i) * (.pi * 2.0 / 5.0) - .pi / 2.0
                        let px = flowerCenter.x + CGFloat(cos(angle)) * 6.5
                        let py = flowerCenter.y + CGFloat(sin(angle)) * 6.5
                        let petal = Path(ellipseIn: CGRect(x: px - 4.2, y: py - 4.2, width: 8.4, height: 8.4))
                        ctx.fill(petal, with: .color(Color(red: 1.0, green: 0.78, blue: 0.24)))
                    }
                    let core = Path(ellipseIn: CGRect(x: flowerCenter.x - 3.6, y: flowerCenter.y - 3.6, width: 7.2, height: 7.2))
                    ctx.fill(core, with: .color(Color(red: 0.94, green: 0.44, blue: 0.26)))
                }
            }
        }
    }
}

private struct ChineseTinyMatPreview: View {
    let char: String

    var body: some View {
        TianzigeBadge(char: char, size: 38)
    }
}

private struct TianzigeBadge: View {
    let char: String
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                .fill(XiaoyaPalette.cardSurface)
            Canvas { ctx, s in
                let guide = Path { p in
                    p.move(to: CGPoint(x: 3, y: s.height * 0.5))
                    p.addLine(to: CGPoint(x: s.width - 3, y: s.height * 0.5))
                    p.move(to: CGPoint(x: s.width * 0.5, y: 3))
                    p.addLine(to: CGPoint(x: s.width * 0.5, y: s.height - 3))
                }
                ctx.stroke(guide, with: .color(XiaoyaPalette.statusCoral.opacity(0.26)), style: StrokeStyle(lineWidth: 0.9, dash: [2.5, 2.5]))
            }
            Text(char)
                .font(.custom("STKaiti", size: size * 0.58).weight(.bold))
                .foregroundStyle(XiaoyaPalette.ink)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                .strokeBorder(XiaoyaPalette.statusCoral.opacity(0.45), lineWidth: 1.1)
        )
    }
}

/// In-place Stroke-Order Inspector strictly reusing 「问生字 · 学笔顺」's exact 50/50 split layout & `HanziDetailCardView`.
private struct ChineseStudyStrokeOverlay: View {
    let wordText: String
    let accent: Color
    let onSpeak: (String) -> Void
    let onClose: () -> Void

    @State private var selectedCharIdx = 0
    @State private var step = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce = 0
    @State private var jumpStep: Int? = nil

    private let strokeDuration: TimeInterval = 0.74
    private let ink = Color(red: 0.086, green: 0.196, blue: 0.165)
    private let muted = Color(red: 0.365, green: 0.455, blue: 0.420)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    private var chars: [HanziCharData] {
        HanziQueryEngine.lookup(rawQuery: wordText).chars
    }

    private var activeChar: HanziCharData? {
        guard chars.indices.contains(selectedCharIdx) else { return nil }
        return chars[selectedCharIdx]
    }

    private var activeGlyph: HanziRenderedGlyph? {
        activeChar.map(HanziRenderedGlyph.init)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            // Left 50%: Status Pill + Full Responsive Square 米字格 Writing Mat (1:1 parity with NativeHanziOverlay)
            VStack(spacing: 12) {
                let stepTitle: String = {
                    guard let glyph = activeGlyph, !glyph.outlines.isEmpty else {
                        return "「\(wordText)」"
                    }
                    return "「\(glyph.data.char)」   第 \(min(step + 1, glyph.outlines.count)) / \(glyph.outlines.count) 笔"
                }()

                Text(stepTitle)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(greenDeep)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(Color(red: 0.890, green: 0.957, blue: 0.910), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(greenDeep.opacity(0.16), lineWidth: 1))

                GeometryReader { area in
                    let side = min(area.size.width, area.size.height)
                    ZStack {
                        if let glyph = activeGlyph {
                            Button { replay(from: nil) } label: {
                                TimelineView(.animation(paused: strokeStart == nil)) { tick in
                                    HanziWritingMatView(glyph: glyph, step: step, progress: strokeProgress(at: tick.date))
                                }
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("轻点米字格重新播放笔顺")
                        } else {
                            HanziWritingMatView()
                            Text("离线笔顺库中暂未收录「\(wordText)」")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                                .padding(20)
                        }
                    }
                    .frame(width: side, height: side)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right 50%: Character Pills + Shared OS HanziDetailCardView + Crisp Bottom Actions
            VStack(spacing: 12) {
                // Multi-character selector row + Read / Replay quick buttons
                HStack(spacing: 8) {
                    if !chars.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(Array(chars.enumerated()), id: \.offset) { idx, item in
                                    let isSelected = idx == selectedCharIdx
                                    Button {
                                        selectedCharIdx = idx
                                        replay(from: nil)
                                    } label: {
                                        Text(item.pinyin.isEmpty ? item.char : "\(item.char) \(item.pinyin)")
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .foregroundStyle(isSelected ? .white : ink)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 6)
                                            .background(isSelected ? greenDeep : Color.white.opacity(0.85), in: Capsule())
                                            .overlay(Capsule().stroke(isSelected ? greenDeep : ink.opacity(0.10), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                }
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    Button {
                        onSpeak(activeChar?.char ?? wordText)
                    } label: {
                        Label("读一遍", systemImage: "speaker.wave.2.fill")
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: accent))

                    Button {
                        replay(from: nil)
                    } label: {
                        Label("重播", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: ink))
                }
                .frame(height: 42)

                // Exact same shared OS textbook card as 「问生字 · 学笔顺」
                HanziDetailCardView(
                    charData: activeChar,
                    glyph: activeGlyph,
                    step: step,
                    fallbackStatusText: "轻点左侧米字格或右侧任意一步笔顺图，可反复观看写法",
                    isStatusError: false,
                    onSelectStep: { idx in replay(from: idx) },
                    onSpeakWord: { rw in onSpeak(rw) }
                )

                Button(action: onClose) {
                    Label("记住啦，返回继续学习", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ChinesePrimaryPillButtonStyle(tint: accent))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: playbackNonce) {
            await runStrokeAnimation()
        }
    }

    private func replay(from index: Int?) {
        jumpStep = index
        step = index ?? 0
        strokeStart = nil
        playbackNonce &+= 1
    }

    private func strokeProgress(at now: Date) -> CGFloat {
        guard let start = strokeStart else { return 1 }
        let t = min(1, max(0, now.timeIntervalSince(start) / strokeDuration))
        return 0.5 - 0.5 * cos(.pi * t)
    }

    private func runStrokeAnimation() async {
        guard let glyph = activeGlyph, !glyph.outlines.isEmpty else { return }
        let steps = jumpStep.map { [$0] } ?? Array(glyph.outlines.indices)
        do {
            repeat {
                for idx in steps {
                    try Task.checkCancellation()
                    step = idx
                    strokeStart = .now
                    try await Task.sleep(for: .milliseconds(740))
                    strokeStart = nil
                    if jumpStep == nil {
                        try await Task.sleep(for: .milliseconds(220))
                    }
                }
                if jumpStep == nil {
                    try await Task.sleep(for: .milliseconds(700))
                }
            } while jumpStep == nil && !Task.isCancelled
        } catch {
            return
        }
    }
}

// MARK: - Split-Pane Voice Entry Subviews (Live Orb + Inline-Editable Word Card)

private struct ChineseVoiceOrbButton: View {
    let isActive: Bool
    let isHearingSpeech: Bool
    let audioLevel: Double
    let skyBlue: Color
    let coralRed: Color
    let brandGreen: Color
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var coreColors: [Color] {
        if !isActive {
            return [skyBlue, Color(red: 0.30, green: 0.58, blue: 0.94)]
        }
        if isHearingSpeech {
            return [brandGreen, Color(red: 0.16, green: 0.72, blue: 0.52)]
        }
        return [coralRed, Color(red: 0.95, green: 0.45, blue: 0.36)]
    }

    private var ringColor: Color {
        if !isActive { return skyBlue }
        return isHearingSpeech ? brandGreen : coralRed
    }

    var body: some View {
        let clampedLevel = CGFloat(min(1, max(0, audioLevel)))

        Button(action: action) {
            ZStack {
                // Outer acoustic pulse halo
                Circle()
                    .fill(ringColor.opacity(isActive ? 0.11 + clampedLevel * 0.10 : 0.08))
                    .frame(width: 126, height: 126)
                    .scaleEffect(isActive && !reduceMotion ? (1.0 + clampedLevel * 0.20) : (isHovered ? 1.04 : 0.96))

                // Inner acoustic ring
                Circle()
                    .fill(ringColor.opacity(isActive ? 0.19 + clampedLevel * 0.12 : 0.14))
                    .frame(width: 104, height: 104)
                    .scaleEffect(isActive && !reduceMotion ? (1.0 + clampedLevel * 0.13) : 1.0)

                // Tactile gradient microphone orb
                Circle()
                    .fill(
                        LinearGradient(
                            colors: coreColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 84, height: 84)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.42), lineWidth: 1.5)
                    )
                    .shadow(color: ringColor.opacity(0.36), radius: 14, y: 7)

                if isActive && isHearingSpeech {
                    // Live 5-bar voice equalizer inside orb when actively capturing speech
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { idx in
                            let factor: CGFloat = idx == 2 ? 1.0 : (idx == 1 || idx == 3 ? 0.75 : 0.48)
                            let barH = max(9, min(34, 10 + clampedLevel * 28 * factor))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: 4.5, height: barH)
                        }
                    }
                    .animation(.easeOut(duration: 0.09), value: clampedLevel)
                } else {
                    Image(systemName: isActive ? "waveform" : "mic.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 136, height: 136)
            .contentShape(Circle())
            .scaleEffect(isHovered && !reduceMotion ? 1.03 : 1.0)
            .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: clampedLevel)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover { hovering in
            isHovered = hovering
        }
    }
}

private struct ChineseStagedWordCardView: View {
    let item: ChineseStudyStagedWordItem
    let isHighlighted: Bool
    let accent: Color
    let skyBlue: Color
    let ink: Color
    let muted: Color
    let paperBg: Color
    let onSpeak: (String) -> Void
    let onUpdate: (String) -> Void
    let onDelete: () -> Void

    @State private var isEditing = false
    @State private var draftText = ""
    @State private var isHovered = false
    @FocusState private var isTextFieldFocused: Bool

    private var sourceIcon: String {
        switch item.source {
        case .voice: return "mic.fill"
        case .photo: return "camera.fill"
        case .manual: return "keyboard"
        }
    }

    private var sourceTint: Color {
        switch item.source {
        case .voice: return skyBlue
        case .photo: return accent
        case .manual: return muted
        }
    }

    var body: some View {
        if item.isPending {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(skyBlue)
                Text("正在识别刚才的词…")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.82))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .foregroundStyle(skyBlue.opacity(0.45))
            )
        } else {
            let resolvedPinyin = item.pinyin.isEmpty ? ChineseStudyController.lookupPinyin(for: item.text) : item.pinyin
            ZStack(alignment: .topTrailing) {
                // Centered Textbook Flashcard Hero: Pinyin directly above prominent Chinese characters
                if isEditing {
                    HStack(spacing: 6) {
                        TextField("修改词语", text: $draftText)
                            .textFieldStyle(.plain)
                            .font(.custom("STKaiti", size: 22).weight(.bold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(ink)
                            .focused($isTextFieldFocused)
                            .onSubmit {
                                commitEdit()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(paperBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(accent.opacity(0.65), lineWidth: 1.2)
                            )

                        Button {
                            commitEdit()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(accent, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                    .frame(maxWidth: .infinity, minHeight: 68)
                } else {
                    Button {
                        draftText = item.text
                        isEditing = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isTextFieldFocused = true
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(resolvedPinyin.isEmpty ? " " : resolvedPinyin)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)

                            Text(item.text)
                                .font(.custom("STKaiti", size: 27).weight(.bold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.70)
                        }
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .padding(.top, 8)
                        .padding(.bottom, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("点一下改错字")
                }

                // Subtle top-right quick actions (speak + delete)
                if !isEditing {
                    HStack(spacing: 4) {
                        Button {
                            onSpeak(item.text)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isHovered ? accent : muted.opacity(0.65))
                                .frame(width: 22, height: 22)
                                .background(paperBg.opacity(isHovered ? 1.0 : 0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("听读音")
                        .xiaoyaPointerHover()

                        Button {
                            onDelete()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(muted.opacity(isHovered ? 0.95 : 0.55))
                                .frame(width: 22, height: 22)
                                .background(paperBg.opacity(isHovered ? 1.0 : 0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("删除")
                        .xiaoyaPointerHover()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        isEditing || isHighlighted
                            ? accent.opacity(0.85)
                            : (isHovered ? accent.opacity(0.32) : ink.opacity(0.08)),
                        lineWidth: isEditing || isHighlighted ? 1.8 : 1
                    )
            )
            .shadow(color: (isHighlighted ? accent : .black).opacity(isHighlighted ? 0.16 : 0.04), radius: isHighlighted ? 10 : 5, y: 2)
            .scaleEffect(isHighlighted ? 1.02 : 1.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isHighlighted)
            .xiaoyaPointerHover { hovering in
                isHovered = hovering
            }
        }
    }

    private func commitEdit() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        isEditing = false
        isTextFieldFocused = false
        if trimmed != item.text {
            onUpdate(trimmed)
        }
    }
}

/// Animated capsule that visibly launches from the left Voice Orb across the center divider into the right word board.
private struct ChineseFlyingWordFlightView: View {
    let text: String
    let accent: Color
    let skyBlue: Color

    @State private var phase: Int = 0 // 0 = orb launch, 1 = mid-arc crest, 2 = land fade

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .bold))
            Text(text)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(
            LinearGradient(
                colors: [skyBlue, accent],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: Capsule()
        )
        .shadow(color: accent.opacity(0.38), radius: 14, y: 6)
        .scaleEffect(phase == 0 ? 0.56 : (phase == 1 ? 1.08 : 0.86))
        .opacity(phase == 0 ? 0.0 : (phase == 1 ? 0.98 : 0.0))
        .offset(
            x: phase == 0 ? -312 : (phase == 1 ? 12 : 185),
            y: phase == 0 ? 4 : (phase == 1 ? -28 : -4)
        )
        .onAppear {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.74)) {
                phase = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) {
                withAnimation(.easeOut(duration: 0.18)) {
                    phase = 2
                }
            }
        }
    }
}
