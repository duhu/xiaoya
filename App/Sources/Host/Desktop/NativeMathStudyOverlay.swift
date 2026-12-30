import ExamCropKit
import SwiftUI
import Synchronization
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

@MainActor
struct NativeMathStudyOverlay: View {
    @ObservedObject var controller: MathStudyController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let pairing: PlatformPairingClient
    let scope: PlatformGrowthScope?
    let accent: Color
    var onOpenSocraticTutor: ((ExamCompanionQuestionContext) -> Void)? = nil
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var worksheetSubtab: WorksheetSubtab = .battle

    private enum WorksheetSubtab: String, CaseIterable {
        case battle = "错题消灭战"
        case print = "全科组卷与打印"
    }

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.mathStudy)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.mathStudy)
    }

    private var showSidebar: Bool {
        !controller.isInFocusedPractice
    }

    private var sidebarItems: [XiaoyaWindowSidebarItem] {
        let activeMonsters = controller.today?.summary.activeMonstersCount ?? 0
        let pendingPaper = controller.today?.pendingPaperBatches?.count ?? 0
        let dueMistakes = controller.today?.summary.dueMistakesCount ?? 0
        return [
            XiaoyaWindowSidebarItem(
                id: "today",
                title: "今日数学",
                symbol: "sun.max",
                badgeCount: activeMonsters,
                badgeIsWarning: activeMonsters > 0
            ),
            XiaoyaWindowSidebarItem(
                id: "camp",
                title: "过程拆解营",
                symbol: "puzzlepiece.extension"
            ),
            XiaoyaWindowSidebarItem(
                id: "paper",
                title: "纸笔计算单",
                symbol: "doc.plaintext",
                badgeCount: pendingPaper,
                badgeIsWarning: false,
                badgeIsAccent: pendingPaper > 0
            ),
            XiaoyaWindowSidebarItem(
                id: "preview",
                title: "三下预习与地图",
                symbol: "map"
            ),
            XiaoyaWindowSidebarItem(
                id: "worksheet",
                title: "错题与组卷",
                symbol: "doc.text.magnifyingglass",
                badgeCount: dueMistakes,
                badgeIsWarning: false
            ),
        ]
    }

    private var selectedSidebarId: String {
        switch controller.screen {
        case .today: return "today"
        case .camp: return "camp"
        case .paper: return "paper"
        case .preview: return "preview"
        case .worksheet: return "worksheet"
        case .practice, .report: return "today"
        case .weakPack: return "worksheet"
        }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.mathStudy)?.geometry
            ?? XiaoyaWindowGeometrySpec(
                defaultWidth: 1320,
                defaultHeight: 840,
                minWidth: 920,
                minHeight: 600,
                usesSidebarByDefault: true
            )
        let isWorksheetTab = controller.screen == .worksheet
        let isRawWebWorksheet = isWorksheetTab && worksheetSubtab == .print

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.mathStudy,
            title: "小芽数学",
            subtitle: controller.sectionSubtitle,
            emblemText: "数",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: showSidebar,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: true,
            stagePadding: isRawWebWorksheet ? 0 : 20,
            toastMessage: controller.statusBanner,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.mathStudy],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.mathStudy)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.mathStudy)
            },
            onToggleSidebar: {
                windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.mathStudy)
            },
            onMinimize: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.minimize(appId: XiaoyaBuiltInAppID.mathStudy)
                }
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.mathStudy)
                }
            },
            onClose: {
                controller.cleanupOnClose()
                onClose()
            },
            sidebar: {
                XiaoyaWindowSidebar(
                    items: sidebarItems,
                    selectedId: selectedSidebarId,
                    accent: accent,
                    onSelect: handleSidebarSelect
                ) {
                    VStack(spacing: 8) {
                        XiaoyaHairlineDivider()
                        XiaoyaWindowSidebarFooterAction(
                            title: "8 分钟冲刺",
                            symbol: "timer",
                            accent: accent,
                            helpText: "20 题独立限时冲刺，8 分钟全对自动颁发疾风算隼卡"
                        ) {
                            controller.startSession(mode: .timedSprint, count: 20, scaffoldLevel: 3)
                        }
                    }
                }
            },
            headerLeading: {
                if controller.isInFocusedPractice {
                    Button {
                        controller.exitPractice()
                    } label: {
                        Label("返回小芽数学", systemImage: "chevron.left")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            },
            headerTrailing: {
                if isWorksheetTab {
                    HStack(spacing: 8) {
                        ForEach(WorksheetSubtab.allCases, id: \.self) { sub in
                            Button(sub.rawValue) {
                                worksheetSubtab = sub
                            }
                            .buttonStyle(
                                XiaoyaSecondaryButtonStyle(
                                    accent: accent,
                                    emphasized: worksheetSubtab == sub,
                                    compact: true
                                )
                            )
                        }
                    }
                } else if !controller.isInFocusedPractice {
                    Button {
                        controller.refreshToday()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.isLoading)
                }
            },
            content: {
                ZStack {
                    switch controller.screen {
                    case .today:
                        MathTodayHomeView(controller: controller, accent: accent)
                    case .camp:
                        MathPreviewAndSkillsView(controller: controller, isPreviewFocus: false, accent: accent)
                    case .paper:
                        MathPaperDrillView(controller: controller, accent: accent)
                    case .preview:
                        MathPreviewAndSkillsView(controller: controller, isPreviewFocus: true, accent: accent)
                    case .practice:
                        MathScaffoldStageView(controller: controller, accent: accent)
                    case .report:
                        if let report = controller.activeReport {
                            MathSessionReportView(controller: controller, report: report, accent: accent)
                        } else {
                            MathTodayHomeView(controller: controller, accent: accent)
                        }
                    case .weakPack:
                        if let pack = controller.activeWeakPack {
                            MathWeakPointPackView(
                                controller: controller,
                                pack: pack,
                                accent: accent,
                                onOpenSocraticTutor: onOpenSocraticTutor
                            )
                        } else {
                            MathTodayHomeView(controller: controller, accent: accent)
                        }
                    case .worksheet:
                        if worksheetSubtab == .battle {
                            MathMistakeBattleView(
                                controller: controller,
                                accent: accent,
                                onOpenSocraticTutor: onOpenSocraticTutor
                            )
                        } else {
                            MathWorksheetPrototypeView { [pairing, scope] in
                                guard let scope else {
                                    throw PlatformPairingError.rejected(
                                        code: "DEVICE_AUTH_REQUIRED",
                                        message: "请先在「家长控制中心」登录家庭账号，或打开本机错题文件夹。"
                                    )
                                }
                                return try await Self.loadLibrary(pairing: pairing, scope: scope)
                            }
                            .id(scope)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear {
                    controller.setScope(scope)
                    if controller.today == nil && scope != nil {
                        controller.refreshToday()
                    }
                }
                .onChange(of: scope) { _, newScope in
                    controller.setScope(newScope)
                }
                .sheet(isPresented: $controller.showWeakPointsSheet) {
                    MathWeakPointsPickerSheet(controller: controller, accent: accent)
                }
            }
        )
    }

    private func handleSidebarSelect(_ id: String) {
        switch id {
        case "today":
            controller.screen = .today
        case "camp":
            controller.screen = .camp
        case "paper":
            controller.screen = .paper
        case "preview":
            controller.screen = .preview
        case "worksheet":
            controller.screen = .worksheet
        default:
            break
        }
    }

    // Only known source failures may fall back. Authorization errors and
    // cancellation must invalidate both results, even when the other succeeded.
    private nonisolated static func readSource<Value: Sendable>(
        _ fetch: @Sendable () async throws -> Value
    ) async throws -> Result<Value, PlatformPairingError> {
        do {
            return .success(try await fetch())
        } catch let error as PlatformPairingError {
            guard case let .rejected(code, _) = error,
                  ["MATH_UNAVAILABLE", "MATH_NOT_FOUND", "MATH_READ_FAILED",
                   "MATH_WORKBENCH_TOO_LARGE", "MATH_WORKBENCH_INVALID_PAGE"].contains(code)
            else { throw error }
            return .failure(error)
        }
    }

    private nonisolated static func loadLibrary(
        pairing: PlatformPairingClient, scope: PlatformGrowthScope
    ) async throws -> MathWorksheetSource {
        let denied = Mutex(false)
        @Sendable func checkScope() async throws {
            try Task.checkCancellation()
            guard try await pairing.currentMathWorksheetScope() == scope,
                  !denied.withLock({ $0 }) else { throw CancellationError() }
        }

        try await checkScope()
        async let family = readSource { try await pairing.fetchMathNotebook(scope: scope) }
        async let workbench = readSource { try await pairing.fetchMathWorkbenchPages(scope: scope) }
        let data: Data
        let pages: [Data]
        let notice: String?
        switch try await (family, workbench) {
        case let (.success(notebook), .success(bank)):
            (data, pages, notice) = (notebook, bank, nil)
        case let (.success(notebook), .failure(error)):
            (data, pages, notice) = (notebook, [], "当前仅显示家庭数学错题本。\(error.localizedDescription)")
        case let (.failure(error), .success(bank)):
            (data, pages, notice) = (Data(#"{"mistakes":[]}"#.utf8), bank,
                                     "当前仅显示作业台全科题库。\(error.localizedDescription)")
        case let (.failure(error), .failure):
            throw error
        }
        try await checkScope()

        // Images can be requested long after the catalogue was loaded. The
        // renderer treats ordinary errors as missing figures, so cancel on denial.
        let source = try await MathWorksheetSource.loadLibrary(data: data, workbenchPages: pages, notice: notice) { path in
            try await checkScope()
            do {
                let image = try await pairing.fetchMathAsset(relativePath: path, scope: scope)
                try await checkScope()
                return image
            } catch let PlatformPairingError.rejected(code, _) where code == "DEVICE_AUTH_REQUIRED" || code == "DEVICE_REVOKED" {
                denied.withLock { $0 = true }
                throw CancellationError()
            }
        }
        try await checkScope()
        return source
    }
}
