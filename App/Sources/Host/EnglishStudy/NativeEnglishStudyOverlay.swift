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

    private var sidebarItems: [XiaoyaWindowSidebarItem] {
        [
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.today.rawValue,
                title: "今日学习",
                symbol: "sun.max",
                badgeCount: controller.counts.due,
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.cards.rawValue,
                title: "背词卡片",
                symbol: "rectangle.on.rectangle",
                badgeCount: controller.counts.total,
                badgeIsWarning: false
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.dictation.rawValue,
                title: "纸上默写",
                symbol: "pencil.and.outline",
                badgeCount: controller.counts.wrong,
                badgeIsWarning: controller.counts.wrong > 0
            ),
            XiaoyaWindowSidebarItem(
                id: EnglishStudyScreen.quickQuiz.rawValue,
                title: "快速复习",
                symbol: "bolt"
            ),
        ]
    }

    private var sectionSubtitle: String {
        switch controller.screen {
        case .today: return "今日学习"
        case .cards: return "音节拼读背词卡"
        case .dictation: return "纸上防偷看默写"
        case .quickQuiz: return "快速复习"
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
                XiaoyaWindowSidebar(
                    items: sidebarItems,
                    selectedId: controller.screen.rawValue,
                    accent: accent,
                    onSelect: { nextId in
                        controller.stopSpeech()
                        if let next = EnglishStudyScreen(rawValue: nextId) {
                            controller.screen = next
                            if next == .quickQuiz && controller.quickQuestions.isEmpty {
                                Task { await controller.startQuickQuiz() }
                            }
                        }
                    }
                ) {
                    VStack(spacing: 8) {
                        XiaoyaHairlineDivider()
                        XiaoyaWindowSidebarFooterStatCard {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                Text("美音 en-US 兜底就绪")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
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
                        case .quickQuiz:
                            EnglishQuickQuizView(controller: controller, accent: accent)
                        }
                    }
                    .frame(maxWidth: 1080, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
            }
        )
    }

    private var todayView: some View {
        let c = controller.counts
        let masteredFraction = c.total > 0 ? Double(c.mastered) / Double(c.total) : 0

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("今日英语学习")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("先看音节与联想配图认读，再拿出纸笔完成防偷看默写")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    Task { await controller.startDictation() }
                } label: {
                    Label("开始今日默写", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }

            HStack(spacing: 14) {
                kpiTile(title: "今日待默写", value: "\(c.due)", unit: "词", dot: accent, hint: "含新词与到期错词")
                kpiTile(title: "错词待巩固", value: "\(c.wrong)", unit: "词", dot: XiaoyaPalette.statusCoral, hint: "艾宾浩斯优先调度")
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle().fill(accent).frame(width: 7, height: 7)
                        Text("已会词汇")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Text("\(c.mastered) / \(c.total)")
                        .font(XiaoyaType.rounded(26, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.ink)
                    XiaoyaProgressTrack(value: masteredFraction, total: 1, accent: accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 16, padding: 16)

                kpiTile(title: "待巩固中", value: "\(c.learning)", unit: "词", dot: XiaoyaPalette.statusAmber, hint: "连对 3 次回到已会")
            }

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("今日学习任务")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("后台配置或修改日期后自动同步到这里")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)

                    VStack(spacing: 0) {
                        taskRow(icon: "pencil.and.outline", title: "按日默写计划", desc: "默认\(controller.settings.defaultPromptMode == "en" ? "念英文" : "念中文") · 纸笔书写防偷看", buttonTitle: "去默写") {
                            Task { await controller.startDictation() }
                        }
                        XiaoyaHairlineDivider()
                        taskRow(icon: "rectangle.on.rectangle", title: "音节拼读背词卡", desc: "音节色块、自然拼读提示与联想配图", buttonTitle: "去认读") {
                            controller.screen = .cards
                        }
                        XiaoyaHairlineDivider()
                        taskRow(icon: "bolt", title: "快速认读预热", desc: "看英选义 / 听音选词（不改写已会状态）", buttonTitle: "去练习") {
                            Task { await controller.startQuickQuiz() }
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("随手查词")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("输入生词查询，查完自动入库并标记「查词」")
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
                                Text(result.isNew && result.saved ? "已入库 · 查词" : "已在词库")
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
                                    Text("打开背词卡")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                        }
                    }
                }
                .frame(width: 360, alignment: .leading)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }
        }
    }

    private func kpiTile(title: String, value: String, unit: String, dot: Color, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(dot).frame(width: 7, height: 7)
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(XiaoyaType.rounded(26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(unit)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
            Text(hint)
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private func taskRow(icon: String, title: String, desc: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .frame(width: 28, height: 28)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(desc)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            Button(buttonTitle, action: action)
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .padding(.vertical, 12)
    }
}
