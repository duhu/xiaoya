import AppKit
import ExamCropKit
import SwiftUI
import XiaoyaAI
import XiaoyaCore

// MARK: - In-Process ExamCrop Host Controller (Lifecycle, Credentials & Zero-Disk Cast Handoff)

@MainActor
final class ExamCropWindowController: ObservableObject, XiaoyaWindowLifecycleDelegate {
    @Published var mode: ExamStudioRightMode = .companionTutor
    @Published var showBankSheet: Bool = false
    @Published var showSettingsSheet: Bool = false

    /// Injects fresh family platform credentials into `XiaoyaAIHelperEnvironment` in memory
    /// (zero disk persistence, zero `setenv` calls, instant refresh on account switch).
    func syncCredentials(
        examExtractCredentials: (url: URL, authorization: String)?,
        aiChatCredentials: XiaoyaAIEndpointConfig?,
        speechCredentials: XiaoyaAISpeechEndpointConfig?
    ) {
        var env: [String: String] = [:]
        if let creds = examExtractCredentials {
            env["XIAOYA_EXAM_EXTRACT_URL"] = creds.url.absoluteString
            env["XIAOYA_EXAM_EXTRACT_AUTH"] = creds.authorization
        }
        if case let .platformManaged(chatURL, auth, modelsURL)? = aiChatCredentials {
            var qbURL: URL?
            if var comps = URLComponents(url: modelsURL ?? chatURL, resolvingAgainstBaseURL: false) {
                comps.path = "/api/v1/device/question-bank"
                comps.query = nil
                comps.fragment = nil
                qbURL = comps.url
            }
            for (k, v) in XiaoyaAIHelperEnvironment.makeEnvironment(
                chatURL: chatURL,
                authorization: auth,
                modelsURL: modelsURL,
                asrURL: speechCredentials?.transcriptionsURL,
                ttsURL: speechCredentials?.ttsURL,
                questionBankBaseURL: qbURL
            ) {
                env[k] = v
            }
        } else if let speech = speechCredentials {
            env[XiaoyaAIHelperEnvironment.asrURLKey] = speech.transcriptionsURL.absoluteString
            env[XiaoyaAIHelperEnvironment.ttsURLKey] = speech.ttsURL.absoluteString
            env[XiaoyaAIHelperEnvironment.chatAuthKey] = speech.authorization
        }
        XiaoyaAIHelperEnvironment.setInProcessEnvironment(env)
    }

    /// Delivers a cast snapshot directly into `ExamExternalFileInbox` in memory (zero temporary PNG disk files).
    @discardableResult
    func enqueueCastImage(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        let stamp = Int(Date().timeIntervalSince1970)
        mode = .cutAndGrade
        ExamExternalFileInbox.shared.enqueueImageData(png, title: "投屏试卷-\(stamp)", sourceLabel: "投屏传入")
        return true
    }

    // MARK: - XiaoyaWindowLifecycleDelegate

    func windowDidBecomeActive(route: String?, restoredFromBackground: Bool) {
        if restoredFromBackground {
            NotificationCenter.default.post(name: .examCropResumeFromBackground, object: nil)
        }
    }

    func windowDidEnterBackground(reason: XiaoyaBackgroundReason) {
        showBankSheet = false
        showSettingsSheet = false
        NotificationCenter.default.post(name: .examCropSuspendHardware, object: nil)
    }

    func windowReleaseResources(_ resources: XiaoyaResourceClaims) {
        if !resources.isEmpty {
            NotificationCenter.default.post(name: .examCropSuspendHardware, object: nil)
        }
    }

    func windowWillTerminate(reason: XiaoyaTerminationReason) {
        showBankSheet = false
        showSettingsSheet = false
        NotificationCenter.default.post(name: .examCropTerminateResources, object: nil)
    }

    func windowHandleEscapeKey() -> Bool {
        if showSettingsSheet {
            showSettingsSheet = false
            return true
        }
        if showBankSheet {
            showBankSheet = false
            return true
        }
        return false
    }
}

// MARK: - Unified In-Process Liquid Glass Shell for 「小芽作业台」

@MainActor
struct NativeExamCropOverlay: View {
    @ObservedObject var controller: ExamCropWindowController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let revealExportsInFinder: Bool
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.examCrop)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.examCrop)
    }

    private var sidebarItems: [XiaoyaWindowSidebarItem] {
        [
            XiaoyaWindowSidebarItem(id: "companion", title: "伴读答疑", symbol: "sparkles"),
            XiaoyaWindowSidebarItem(id: "grade", title: "作业批改", symbol: "checkmark.seal"),
            XiaoyaWindowSidebarItem(id: "bank", title: "错题本", symbol: "books.vertical"),
        ]
    }

    private var selectedSidebarId: String {
        if controller.showBankSheet { return "bank" }
        return controller.mode == .companionTutor ? "companion" : "grade"
    }

    private var currentSectionTitle: String {
        controller.mode == .companionTutor ? "伴读答疑" : "作业批改"
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.examCrop)?.geometry
            ?? XiaoyaWindowGeometrySpec(
                defaultWidth: 1360,
                defaultHeight: 840,
                minWidth: 960,
                minHeight: 620,
                allowsResize: true,
                allowsFullscreen: true,
                allowsMinimize: true,
                usesSidebarByDefault: true
            )

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.examCrop,
            title: "小芽作业台",
            subtitle: currentSectionTitle,
            symbol: "sparkles.rectangle.stack",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: isFullscreen,
            hasSidebar: true,
            isSidebarCollapsed: isSidebarCollapsed,
            usePaperStage: false,
            stagePadding: 0,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.examCrop],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.examCrop)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.examCrop)
            },
            onToggleSidebar: {
                windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.examCrop)
            },
            onMinimize: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.minimize(appId: XiaoyaBuiltInAppID.examCrop)
                }
            },
            onToggleFullscreen: {
                withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                    windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.examCrop)
                }
            },
            onClose: onClose,
            sidebar: {
                XiaoyaWindowSidebar(
                    sectionLabel: "作业工作台",
                    items: sidebarItems,
                    selectedId: selectedSidebarId,
                    accent: accent,
                    onSelect: { nextId in
                        switch nextId {
                        case "companion":
                            controller.showBankSheet = false
                            controller.mode = .companionTutor
                        case "grade":
                            controller.showBankSheet = false
                            controller.mode = .cutAndGrade
                        case "bank":
                            controller.showBankSheet = true
                        default:
                            break
                        }
                    },
                    footer: {
                        VStack(spacing: 8) {
                            XiaoyaHairlineDivider()
                            ExamCropSidebarSettingsButton(accent: accent) {
                                controller.showSettingsSheet = true
                            }
                        }
                    }
                )
            },
            headerLeading: {
                if !isSidebarCollapsed {
                    Text(currentSectionTitle)
                        .font(XiaoyaType.rounded(17.5, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .padding(.leading, 4)
                }
            },
            content: {
                ExamStudioView(
                    initialFile: nil,
                    revealExportsInFinder: revealExportsInFinder,
                    embeddedInHostShell: true,
                    hostAccent: accent,
                    hostModeBinding: $controller.mode,
                    hostBankSheetBinding: $controller.showBankSheet,
                    hostSettingsSheetBinding: $controller.showSettingsSheet,
                    onHostClose: onClose
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        )
        .onExitCommand {
            _ = windowManager.handleEscapeKey()
        }
    }
}

private struct ExamCropSidebarSettingsButton: View {
    let accent: Color
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isHovered ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                    .frame(width: 20, alignment: .center)
                Text("服务与模型设置")
                    .font(XiaoyaType.rounded(14, weight: .medium))
                    .foregroundStyle(isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                isHovered ? XiaoyaPalette.ink.opacity(0.05) : Color.clear,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover { isHovered = $0 }
        .help("配置视觉/批改服务与离线模型选项")
    }
}
