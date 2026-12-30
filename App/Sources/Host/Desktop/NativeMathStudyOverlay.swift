import ExamCropKit
import SwiftUI
import Synchronization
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
                    return try await Self.loadLibrary(pairing: pairing, scope: scope)
                }
                .id(scope)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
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
        func checkScope() async throws {
            try Task.checkCancellation()
            guard try await pairing.currentMathWorksheetScope() == scope else { throw CancellationError() }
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
            (data, pages, notice) = (notebook, [], "作业台暂时不可用，当前只展示家庭错题本。\(error.localizedDescription)")
        case let (.failure(error), .success(bank)):
            (data, pages, notice) = (Data(#"{"mistakes":[]}"#.utf8), bank,
                                     "家庭错题本暂时不可用，当前只展示作业台数学错题。\(error.localizedDescription)")
        case let (.failure(error), .failure):
            throw error
        }
        try await checkScope()

        // The renderer tolerates missing diagrams. An authorization denial on
        // an image must still block publication of the entire worksheet.
        let denial = Mutex<PlatformPairingError?>(nil)
        let source = try await MathWorksheetSource.loadLibrary(data: data, workbenchPages: pages, notice: notice) { path in
            if let error = denial.withLock({ $0 }) { throw error }
            do {
                return try await pairing.fetchMathAsset(relativePath: path, scope: scope)
            } catch let error as PlatformPairingError {
                if case let .rejected(code, _) = error, code == "DEVICE_AUTH_REQUIRED" || code == "DEVICE_REVOKED" {
                    denial.withLock { $0 = error }
                }
                throw error
            }
        }
        try await checkScope()
        if let error = denial.withLock({ $0 }) { throw error }
        return source
    }
}
