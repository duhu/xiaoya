import SwiftUI
import XiaoyaCore
import XiaoyaUI

/// Lightweight roadmap placeholder window for 「小芽数学」 so the 3-subject Dock (`语 · 数 · 英`)
/// is complete and immediately usable while math modules are built in the next milestone.
@MainActor
struct NativeMathStudyPlaceholderOverlay: View {
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onOpenGradingDesk: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.mathStudy)?.isFullscreen ?? false
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.mathStudy)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 860, defaultHeight: 620, minWidth: 680, minHeight: 480, allowsFullscreen: false)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.mathStudy,
            title: "小芽数学",
            subtitle: "错题 · 计算 · 专题",
            emblemText: "数",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: false,
            isSidebarCollapsed: false,
            usePaperStage: true,
            stagePadding: 28,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.mathStudy],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.mathStudy)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.mathStudy)
            },
            onMinimize: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.minimize(appId: XiaoyaBuiltInAppID.mathStudy)
                }
            },
            onClose: onClose,
            sidebar: { EmptyView() },
            headerLeading: { EmptyView() },
            headerTrailing: { EmptyView() },
            content: {
                VStack(spacing: 22) {
                    Spacer(minLength: 8)

                    VStack(spacing: 12) {
                        XiaoyaDockAppIcon(kind: .subjectMath, size: 52)

                        Text("小芽数学即将上线")
                            .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)

                        Text("作为语、数、英三大学科的独立学习空间，小芽数学正在建设中，接下来将陆续开放：")
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: 0) {
                        roadmapRow(
                            symbol: "bookmark.square",
                            title: "数学错题本与艾宾浩斯重做",
                            detail: "自动承接作业批改台收录的数学错题，按单元分步重练巩固"
                        )
                        XiaoyaHairlineDivider()
                        roadmapRow(
                            symbol: "number.square",
                            title: "每日口算与计算快练",
                            detail: "支持纯键盘顺畅作答，节奏轻快、即时连击反馈"
                        )
                        XiaoyaHairlineDivider()
                        roadmapRow(
                            symbol: "doc.plaintext",
                            title: "单元专题巩固与错题组卷",
                            detail: "按薄弱知识点抽题复盘，一键导出纸质练习卷"
                        )
                    }
                    .frame(maxWidth: 620)
                    .xiaoyaPaperCard(cornerRadius: 18, padding: 20)

                    HStack(spacing: 12) {
                        Button("先逛逛桌面") {
                            onClose()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            onClose()
                            onOpenGradingDesk()
                        } label: {
                            Label("先去作业批改台拍数学题", systemImage: "doc.text.viewfinder")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }

                    Spacer(minLength: 8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
    }

    private func roadmapRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(XiaoyaType.rounded(18, weight: .semibold))
                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                .frame(width: 28, height: 28)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(detail)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }
}
