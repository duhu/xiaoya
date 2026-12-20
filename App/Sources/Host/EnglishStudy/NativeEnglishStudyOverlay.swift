import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct NativeEnglishStudyOverlay: View {
    @ObservedObject var controller: EnglishStudyController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.englishStudy)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.englishStudy)
    }

    private var sectionSubtitle: String {
        switch controller.screen {
        case .today: return "今日默写"
        case .cards: return "全部词库与点读"
        case .dictation: return "纸上防偷看默写"
        case .challenge: return "连击闯关挑战"
        case .questMap: return "单元寻宝三连关"
        case let .training(kind): return "\(kind.group.title) · \(kind.title)"
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.englishStudy)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1320, defaultHeight: 840, minWidth: 920, minHeight: 600, usesSidebarByDefault: true)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.englishStudy,
            title: "小芽英语",
            subtitle: sectionSubtitle,
            emblemText: "英",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: true,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: true,
            stagePadding: 20,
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
                    training: controller.training,
                    accent: accent
                )
            },
            headerLeading: { EmptyView() },
            headerTrailing: {
                Button {
                    Task { await controller.refreshAll() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            },
            content: {
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        switch controller.screen {
                        case .today:
                            todayView
                        case .cards:
                            EnglishWordCardView(controller: controller, accent: accent)
                        case .dictation:
                            EnglishDictationStageView(controller: controller, accent: accent)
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
        )
    }

    private var todayView: some View {
        let c = controller.counts
        let todayPlans = controller.snapshot?.todayPlans ?? []
        let todayReviews = controller.snapshot?.todayReviewPlans ?? []

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日默写")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("已会 \(c.mastered) 词 · 待复习错词 \(c.wrong) 词 · 家长后台安排的默写与复习直接显示在这里")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    Task { await controller.startPrimaryTodayTask() }
                } label: {
                    Label("开始今日默写", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }

            HStack(alignment: .top, spacing: 18) {
                // Left: Real synced tasks from backend (todayPlans + todayReviewPlans)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("今天要默的词")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        Button("去全部词库自选") {
                            controller.screen = .cards
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }

                    if todayPlans.isEmpty && todayReviews.isEmpty {
                        fallbackDueCard
                    } else {
                        VStack(spacing: 12) {
                            ForEach(todayPlans) { plan in
                                dailyPlanCard(plan)
                            }
                            ForEach(todayReviews) { rp in
                                reviewPlanCard(rp)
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
                                Text(result.word.word)
                                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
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
                                    Text("看例句与词卡")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                        }
                    }
                }
                .frame(width: 348, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }
        }
    }

    private var fallbackDueCard: some View {
        let c = controller.counts
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("艾宾浩斯到期默写")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Text("待默 \(c.due) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
            }
            Text("优先抽查写错的词，再推进新词；也可去「全部词库」直接选教材单元开默。")
                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            HStack(spacing: 8) {
                Button("先去词库预习") {
                    controller.screen = .cards
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button("开始纸上默写") {
                    Task { await controller.startDictation(title: "今日待默写") }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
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
}

// MARK: - 3-Group Sidebar (日常学习 + 快速训练 2 项 + 专项训练 7 项)

private struct EnglishStudyGroupedSidebar: View {
    @ObservedObject var controller: EnglishStudyController
    @ObservedObject var training: EnglishTrainingController
    let accent: Color

    private var coreItems: [XiaoyaWindowSidebarItem] {
        [
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.today.sidebarId,
                title: "今日默写",
                symbol: "sun.max",
                badgeCount: controller.todayPendingTaskCount,
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.cards.sidebarId,
                title: "全部词库",
                symbol: "books.vertical",
                badgeCount: max(controller.totalPublicWordCount, controller.counts.total),
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.dictation.sidebarId,
                title: "纸上默写",
                symbol: "pencil.and.outline",
                badgeCount: controller.counts.wrong,
                badgeIsWarning: controller.counts.wrong > 0
            ),
        ]
    }

    var body: some View {
        let selectedId = controller.screen.sidebarId
        XiaoyaWindowSidebarContainer(
            content: {
                VStack(alignment: .leading, spacing: 16) {
                    // Group 1: 日常学习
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

                    // Group 1.5: 趣味挑战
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

                    // Group 2: 快速训练 (2 项)
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("快速训练")
                        ForEach(EnglishTrainingKind.quickKinds) { kind in
                            let done = training.todayCount(for: kind)
                            let item = XiaoyaWindowSidebarItem(
                                id: kind.rawValue,
                                title: kind.title,
                                symbol: kind.symbol,
                                badgeText: done > 0 ? "\(done)" : nil,
                                badgeIsAccent: done >= kind.dailyGoal
                            )
                            XiaoyaWindowSidebarRow(
                                item: item,
                                isSelected: item.id == selectedId,
                                accent: accent
                            ) {
                                selectSidebarItem(item.id)
                            }
                        }
                    }

                    // Group 3: 专项训练 (7 项)
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("专项训练")
                        ForEach(EnglishTrainingKind.specializedKinds) { kind in
                            let done = training.todayCount(for: kind)
                            let reached = done >= kind.dailyGoal
                            let item = XiaoyaWindowSidebarItem(
                                id: kind.rawValue,
                                title: kind.title,
                                symbol: kind.symbol,
                                badgeText: "\(min(done, kind.dailyGoal))/\(kind.dailyGoal)",
                                badgeIsAccent: reached
                            )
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
                VStack(spacing: 8) {
                    XiaoyaHairlineDivider()
                    XiaoyaWindowSidebarFooterStatCard {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                            Text("真人美音 + 键盘快练就绪")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                }
            }
        )
    }

    private func selectSidebarItem(_ nextId: String) {
        controller.training.stopAllActivity()
        controller.stopSpeech()
        guard let next = EnglishStudyScreen(rawValueOrSidebarId: nextId) else { return }
        switch next {
        case .today:
            controller.screen = .today
        case .cards:
            controller.screen = .cards
            if controller.catalogWords.isEmpty {
                Task { await controller.loadCatalogEntries(resetOffset: false) }
            }
        case .dictation:
            controller.screen = .dictation
        case .challenge:
            controller.screen = .challenge
        case .questMap:
            controller.screen = .questMap
        case let .training(kind):
            controller.openTraining(kind)
        }
    }
}

private extension EnglishStudyScreen {
    init?(rawValueOrSidebarId id: String) {
        self.init(sidebarId: id)
    }
}
