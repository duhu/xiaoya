import ExamCropKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

@MainActor
struct NativeMathStudyOverlay: View {
    @ObservedObject var windowManager: XiaoyaWindowManager
    let pairing: PlatformPairingClient
    let scope: PlatformGrowthScope?
    let accent: Color
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.mathStudy)?.isFullscreen ?? false
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.mathStudy)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1060, defaultHeight: 740, minWidth: 720, minHeight: 520, allowsFullscreen: true)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.mathStudy,
            title: "小芽数学",
            subtitle: "错题组卷与打印",
            emblemText: "数",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: false,
            isSidebarCollapsed: false,
            usePaperStage: true,
            stagePadding: 0,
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
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.mathStudy)
                }
            },
            onClose: onClose,
            sidebar: { EmptyView() },
            headerLeading: { EmptyView() },
            headerTrailing: { EmptyView() },
            content: {
                MathWorksheetPrototypeView { [pairing, scope] in
                    guard let scope else {
                        throw PlatformPairingError.rejected(
                            code: "DEVICE_AUTH_REQUIRED",
                            message: "请先在「家长控制中心」登录家庭账号，或打开本机错题文件夹。"
                        )
                    }
                    let data = try await pairing.fetchMathNotebook(scope: scope)
                    let source = try await MathWorksheetSource.loadLibrary(data: data) { path in
                        try await pairing.fetchMathAsset(relativePath: path, scope: scope)
                    }
                    guard try await pairing.currentMathWorksheetScope() == scope else { throw CancellationError() }
                    return source
                }
                .id(scope)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
    }
}
