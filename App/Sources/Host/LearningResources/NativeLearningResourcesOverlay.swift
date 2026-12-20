import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaPlatform

private enum LearningPromptModal: Identifiable {
    case createFolder
    case renameFolder(PlatformLearningFolder)
    case renameFile(PlatformLearningFile)

    var id: String {
        switch self {
        case .createFolder: return "create-folder"
        case .renameFolder(let f): return "rename-folder-\(f.id)"
        case .renameFile(let f): return "rename-file-\(f.id)"
        }
    }
}

struct NativeLearningResourcesOverlay: View {
    @ObservedObject var controller: LearningResourcesController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onOpenChineseStudy: () -> Void
    let onClose: () -> Void

    @State private var selectedImageIndex: Int = 0
    @State private var selectedMediaItemId: String?
    @State private var activePrompt: LearningPromptModal?
    @State private var pendingDeleteFolder: PlatformLearningFolder?
    @State private var pendingDeleteFile: PlatformLearningFile?

    private var isFullscreen: Bool {
        windowManager.session(for: XiaoyaBuiltInAppID.learningResources)?.isFullscreen ?? false
    }

    private var isSidebarCollapsed: Bool {
        windowManager.isSidebarCollapsed(forAppId: XiaoyaBuiltInAppID.learningResources)
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.learningResources)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1380, defaultHeight: 860, minWidth: 920, minHeight: 600, usesSidebarByDefault: true)
        let showSidebar = (controller.stage == nil)

        ZStack {
            XiaoyaWindowShell(
                appId: XiaoyaBuiltInAppID.learningResources,
                title: "学习资料",
                subtitle: controller.stage != nil ? "纸书伴读" : controller.currentDestinationTitle,
                symbol: "books.vertical",
                accent: accent,
                geometrySpec: geometrySpec,
                isFullscreen: isFullscreen,
                hasSidebar: showSidebar,
                isSidebarCollapsed: isSidebarCollapsed,
                usePaperStage: false,
                stagePadding: 0,
                savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.learningResources],
                onCommitRect: { rect in
                    windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.learningResources)
                },
                onCenterReset: {
                    windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.learningResources)
                },
                onToggleSidebar: {
                    windowManager.toggleSidebar(forAppId: XiaoyaBuiltInAppID.learningResources)
                },
                onMinimize: {
                    withAnimation(XiaoyaMotion.panel) {
                        windowManager.minimize(appId: XiaoyaBuiltInAppID.learningResources)
                    }
                },
                onToggleFullscreen: {
                    withAnimation(XiaoyaMotion.panel) {
                        windowManager.toggleFullscreen(appId: XiaoyaBuiltInAppID.learningResources)
                    }
                },
                onClose: onClose,
                sidebar: {
                    booksSidebar
                },
                headerLeading: {
                    if controller.stage != nil {
                        Text("纸书伴读")
                            .font(XiaoyaType.rounded(17.5, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .padding(.leading, 4)
                    }
                },
                headerTrailing: {
                    if controller.stage == nil && controller.openedResource == nil {
                        Button {
                            Task { await controller.refreshAll() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: XiaoyaPalette.secondaryInk, circular: true))
                        .disabled(controller.isLoadingLibrary)
                        .help("刷新资料库")
                        .xiaoyaPointerHover(enabled: !controller.isLoadingLibrary)
                    }
                },
                content: {
                    Group {
                        if controller.stage != nil {
                            paperStageShell
                        } else if let detail = controller.openedResource {
                            resourceDetailPane(detail)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            booksMainCanvas
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .foregroundStyle(XiaoyaPalette.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0.996, green: 0.996, blue: 0.992))
                },
                overlayLayer: {
                    windowLocalOverlays
                }
            )

            // Full-desktop immersive viewers (video theater, image lightbox, PDF reader)
            // sit outside XiaoyaWindowShell so they cover 100% of the desktop viewport
            // instead of being constrained/clipped to the floating LearningResources frame.
            fullScreenStageOverlays
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let needsInitialLoad = controller.resources.isEmpty
                && controller.learningFiles.isEmpty
                && controller.paperToday == nil
            if needsInitialLoad {
                await controller.refreshAll()
            }
        }
        .onExitCommand {
            handleEscapeKey()
        }
        .alert(
            "删除文件夹",
            isPresented: Binding(
                get: { pendingDeleteFolder != nil },
                set: { if !$0 { pendingDeleteFolder = nil } }
            ),
            presenting: pendingDeleteFolder
        ) { folder in
            Button("取消", role: .cancel) { pendingDeleteFolder = nil }
            Button("删除", role: .destructive) {
                let id = folder.id
                pendingDeleteFolder = nil
                Task { await controller.deleteLearningFolder(folderId: id) }
            }
        } message: { folder in
            if folder.fileCount > 0 {
                Text("确定删除文件夹「\(folder.name)」？其中的 \(folder.fileCount) 个文件不会被删除，会自动移至「未归类」。")
            } else {
                Text("确定删除空文件夹「\(folder.name)」？")
            }
        }
        .alert(
            "删除学习文件",
            isPresented: Binding(
                get: { pendingDeleteFile != nil },
                set: { if !$0 { pendingDeleteFile = nil } }
            ),
            presenting: pendingDeleteFile
        ) { file in
            Button("取消", role: .cancel) { pendingDeleteFile = nil }
            Button("删除", role: .destructive) {
                let id = file.id
                pendingDeleteFile = nil
                Task { await controller.deleteLearningFile(fileId: id) }
            }
        } message: { file in
            Text("确定删除「\(file.title)」？删除后无法恢复。")
        }
    }

    private func handleEscapeKey() {
        if activePrompt != nil {
            activePrompt = nil
        } else {
            _ = windowManager.handleEscapeKey()
        }
    }

    @ViewBuilder
    private var windowLocalOverlays: some View {
        if let audioFile = controller.openedAudioFile {
            LearningFileAudioPlayerModal(
                mediaPlayer: controller.mediaPlayer,
                file: audioFile,
                accent: accent,
                onClose: {
                    withAnimation(XiaoyaMotion.panel) {
                        controller.closeAudioFilePlayer()
                    }
                }
            )
            .transition(.opacity)
            .zIndex(92)
        }

        if let prompt = activePrompt {
            promptModalView(prompt)
                .transition(.opacity)
                .zIndex(98)
        }
    }

    @ViewBuilder
    private var fullScreenStageOverlays: some View {
        if let videoCtx = controller.fullscreenVideo {
            LearningImmersiveVideoOverlay(
                controller: controller,
                mediaPlayer: controller.mediaPlayer,
                context: videoCtx,
                accent: accent,
                onSelectPart: { part in
                    controller.seekAndPlayMedia(
                        path: videoCtx.mediaPath,
                        to: Double(part.timeOffsetSeconds),
                        isVideo: true
                    )
                },
                onSelectPlaylistItem: { item in
                    selectedMediaItemId = item.id
                    if let raw = item.file?.url, item.file?.available == true {
                        controller.loadAndPlayMedia(path: raw, isVideo: item.itemKind == "video")
                        controller.fullscreenVideo = LearningFullscreenVideoContext(
                            title: item.title,
                            subtitle: videoCtx.subtitle,
                            mediaPath: raw,
                            durationSeconds: item.durationSeconds,
                            lessonParts: [],
                            targetPartIds: [],
                            mediaPlaylist: videoCtx.mediaPlaylist,
                            activeMediaItemId: item.id
                        )
                    }
                },
                onClose: {
                    withAnimation(XiaoyaMotion.panel) {
                        controller.fullscreenVideo = nil
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .transition(.opacity)
            .zIndex(90)
        }

        if controller.imageGallery != nil {
            LearningFileImageLightbox(
                controller: controller,
                gallery: Binding(
                    get: { controller.imageGallery ?? LearningImageGalleryContext(files: [], currentIndex: 0) },
                    set: { controller.imageGallery = $0 }
                ),
                accent: accent,
                onClose: {
                    withAnimation(XiaoyaMotion.panel) {
                        controller.imageGallery = nil
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .transition(.opacity)
            .zIndex(93)
        }

        if let pdfCtx = controller.pdfReader {
            LearningFullScreenPDFModal(
                controller: controller,
                context: pdfCtx,
                accent: accent,
                onClose: {
                    withAnimation(XiaoyaMotion.panel) {
                        controller.pdfReader = nil
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .transition(.opacity)
            .zIndex(95)
        }
    }

    // MARK: - Fullscreen Paper Reading Stage Container

    private var paperStageShell: some View {
        VStack(spacing: 0) {
            statusBanners

            NativePaperReadingStageView(
                controller: controller,
                mediaPlayer: controller.mediaPlayer,
                accent: accent
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(XiaoyaPalette.stagePaper)
        }
    }

    @ViewBuilder
    private var statusBanners: some View {
        if let err = controller.errorMessage {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                Text(XiaoyaTextSanitizer.clean(err))
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button("知道了") { controller.errorMessage = nil }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(XiaoyaPalette.statusCoral.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(XiaoyaPalette.statusCoral.opacity(0.22), lineWidth: 0.8)
            )
            .padding(.horizontal, 26)
            .padding(.top, 12)
        } else if let notice = controller.bannerNotice {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(accent)
                Text(XiaoyaTextSanitizer.clean(notice))
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button("关闭") { controller.bannerNotice = nil }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(0.22), lineWidth: 0.8)
            )
            .padding(.horizontal, 26)
            .padding(.top, 12)
        }
    }

    // MARK: - Apple Books Grouped Sidebar

    private var booksSidebar: some View {
        let pdfCount = controller.fileKindCounts["pdf"] ?? 0
        let imageCount = controller.fileKindCounts["image"] ?? 0
        let mediaCount = (controller.fileKindCounts["audio"] ?? 0) + (controller.fileKindCounts["video"] ?? 0)

        return XiaoyaWindowSidebarContainer(
            content: {
                VStack(alignment: .leading, spacing: 18) {
                    // Group 1: 伴读
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("伴读")
                        XiaoyaWindowSidebarRow(
                            item: XiaoyaWindowSidebarItem(
                                id: "today",
                                title: "今日伴读",
                                symbol: "book.pages",
                                badgeCount: controller.todoBadgeCount,
                                badgeIsAccent: controller.todoBadgeCount > 0
                            ),
                            isSelected: controller.openedResource == nil && controller.sidebarDestination == .today,
                            accent: accent
                        ) {
                            controller.closeOpenedResource()
                            controller.sidebarDestination = .today
                            controller.activeTab = .today
                        }
                        XiaoyaWindowSidebarRow(
                            item: XiaoyaWindowSidebarItem(
                                id: "books",
                                title: "精读伴读书",
                                symbol: "book.closed",
                                badgeCount: controller.bookSeriesGroups.count
                            ),
                            isSelected: controller.openedResource != nil || controller.sidebarDestination == .books,
                            accent: accent
                        ) {
                            controller.closeOpenedResource()
                            controller.selectedBookSeriesId = nil
                            controller.sidebarDestination = .books
                            controller.activeTab = .library
                        }
                    }

                    // Group 2: 资料库
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("资料库")
                        XiaoyaWindowSidebarRow(
                            item: XiaoyaWindowSidebarItem(
                                id: "allFiles",
                                title: "全部文件",
                                symbol: "square.grid.2x2",
                                badgeCount: controller.totalLearningFiles
                            ),
                            isSelected: controller.openedResource == nil && controller.sidebarDestination == .allFiles,
                            accent: accent
                        ) {
                            controller.closeOpenedResource()
                            controller.sidebarDestination = .allFiles
                            controller.activeTab = .library
                        }
                        if pdfCount > 0 {
                            XiaoyaWindowSidebarRow(
                                item: XiaoyaWindowSidebarItem(
                                    id: "pdf",
                                    title: "PDF 课本",
                                    symbol: "doc.richtext",
                                    badgeCount: pdfCount
                                ),
                                isSelected: controller.openedResource == nil && controller.sidebarDestination == .fileKind("pdf"),
                                accent: accent
                            ) {
                                controller.closeOpenedResource()
                                controller.sidebarDestination = .fileKind("pdf")
                                controller.activeTab = .library
                            }
                        }
                        if imageCount > 0 {
                            XiaoyaWindowSidebarRow(
                                item: XiaoyaWindowSidebarItem(
                                    id: "image",
                                    title: "图片",
                                    symbol: "photo",
                                    badgeCount: imageCount
                                ),
                                isSelected: controller.openedResource == nil && controller.sidebarDestination == .fileKind("image"),
                                accent: accent
                            ) {
                                controller.closeOpenedResource()
                                controller.sidebarDestination = .fileKind("image")
                                controller.activeTab = .library
                            }
                        }
                        if mediaCount > 0 {
                            XiaoyaWindowSidebarRow(
                                item: XiaoyaWindowSidebarItem(
                                    id: "media",
                                    title: "音视频",
                                    symbol: "play.rectangle",
                                    badgeCount: mediaCount
                                ),
                                isSelected: controller.openedResource == nil && controller.sidebarDestination == .fileKind("media"),
                                accent: accent
                            ) {
                                controller.closeOpenedResource()
                                controller.sidebarDestination = .fileKind("media")
                                controller.activeTab = .library
                            }
                        }
                        if controller.uncategorizedFileCount > 0 || controller.isParentManageUnlocked {
                            XiaoyaWindowSidebarRow(
                                item: XiaoyaWindowSidebarItem(
                                    id: "uncategorized",
                                    title: "未归类",
                                    symbol: "tray",
                                    badgeCount: controller.uncategorizedFileCount
                                ),
                                isSelected: controller.openedResource == nil && controller.sidebarDestination == .uncategorized,
                                accent: accent
                            ) {
                                controller.closeOpenedResource()
                                controller.sidebarDestination = .uncategorized
                                controller.activeTab = .library
                            }
                        }
                    }

                    // Group 3: 文件夹 (flat folders)
                    VStack(alignment: .leading, spacing: 4) {
                        XiaoyaWindowSidebarSectionHeader("文件夹") {
                            if controller.isParentManageUnlocked {
                                Button {
                                    activePrompt = .createFolder
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(accent)
                                        .frame(width: 24, height: 24)
                                        .background(accent.opacity(0.11), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help("新建文件夹")
                                .xiaoyaPointerHover()
                            }
                        }

                        if controller.learningFolders.isEmpty {
                            Text(controller.isParentManageUnlocked ? "点击 + 新建分类文件夹" : "暂无文件夹")
                                .font(XiaoyaType.system(XiaoyaType.floor))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(controller.learningFolders) { folder in
                                folderSidebarRow(folder)
                            }
                        }
                    }
                }
            },
            footer: {
                VStack(spacing: 8) {
                    XiaoyaHairlineDivider()
                    if controller.isParentManageUnlocked {
                        XiaoyaWindowSidebarFooterAction(
                            title: "管理模式 · 点击锁定",
                            symbol: "lock.open",
                            accent: accent,
                            isActive: true,
                            helpText: "点击退出家长管理模式"
                        ) {
                            withAnimation(XiaoyaMotion.panel) {
                                controller.lockParentManageMode()
                            }
                        }
                    } else {
                        XiaoyaWindowSidebarFooterAction(
                            title: "家长管理",
                            symbol: "lock",
                            accent: accent,
                            isActive: false,
                            helpText: "验证家长 PIN 后可添加、移动和整理文件"
                        ) {
                            controller.requestParentUnlock()
                        }
                    }
                }
            }
        )
    }

    private func folderSidebarRow(_ folder: PlatformLearningFolder) -> some View {
        let active = controller.openedResource == nil && controller.sidebarDestination == .folder(folder.id)
        return HStack(spacing: 4) {
            XiaoyaWindowSidebarRow(
                item: XiaoyaWindowSidebarItem(
                    id: "folder-\(folder.id)",
                    title: folder.name,
                    symbol: "folder",
                    badgeCount: folder.fileCount
                ),
                isSelected: active,
                accent: accent
            ) {
                controller.closeOpenedResource()
                controller.sidebarDestination = .folder(folder.id)
                controller.activeTab = .library
            }

            if controller.isParentManageUnlocked {
                Menu {
                    Button {
                        activePrompt = .renameFolder(folder)
                    } label: {
                        Label("重命名文件夹", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive) {
                        pendingDeleteFolder = folder
                    } label: {
                        Label("删除文件夹", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24, height: 24)
                .xiaoyaPointerHover()
            }
        }
        .contextMenu {
            if controller.isParentManageUnlocked {
                Button { activePrompt = .renameFolder(folder) } label: { Label("重命名文件夹", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) { pendingDeleteFolder = folder } label: { Label("删除文件夹", systemImage: "trash") }
            }
        }
    }

    // MARK: - Apple Books Main Canvas (Large Header + Content)

    private var booksMainCanvas: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                if controller.sidebarDestination == .books && controller.activeBookSeries != nil {
                    Button {
                        controller.selectedBookSeriesId = nil
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                            Text("精读伴读书")
                                .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        }
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(accent.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(XiaoyaTextSanitizer.clean(controller.currentDestinationTitle))
                        .font(XiaoyaType.rounded(26, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(canvasSubtitle)
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer()

                if controller.sidebarDestination != .today {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13.5))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        TextField(
                            controller.isShowingFilesView ? "搜索文件名或文件夹" : "搜索伴读书名或作者",
                            text: $controller.searchQuery
                        )
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .frame(width: 196)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(XiaoyaPalette.cardSurface, in: Capsule())
                    .overlay(Capsule().stroke(XiaoyaPalette.strongHairline, lineWidth: 1))
                }

                if controller.isShowingFilesView {
                    HStack(spacing: 2) {
                        viewModeButton(.grid, symbol: "square.grid.2x2")
                        viewModeButton(.list, symbol: "list.bullet")
                    }
                    .padding(3)
                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    if controller.isParentManageUnlocked {
                        Button {
                            presentLocalFilePicker()
                        } label: {
                            Label("添加文件", systemImage: "plus")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isUploadingFiles)
                        .xiaoyaPointerHover(enabled: !controller.isUploadingFiles)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .padding(.bottom, 14)

            if controller.isShowingFilesView && controller.isParentManageUnlocked {
                HStack(spacing: 12) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(accent)
                    Text("管理模式已解锁：可点击「添加文件」或直接将本机文件拖入窗口上传到「\(controller.activeUploadFolderName)」")
                        .font(XiaoyaType.system(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        activePrompt = .createFolder
                    } label: {
                        Label("新建文件夹", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 9)
                .background(accent.opacity(0.06))
                XiaoyaHairlineDivider()
            }

            if controller.isUploadingFiles, let statusText = controller.uploadProgressText {
                VStack(alignment: .leading, spacing: 6) {
                    Text(statusText)
                        .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.ink)
                    XiaoyaProgressTrack(value: controller.uploadProgressFraction, total: 1.0, accent: accent)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 10)
                .background(XiaoyaPalette.cardSurface)
                XiaoyaHairlineDivider()
            } else {
                XiaoyaHairlineDivider()
                    .padding(.horizontal, 26)
            }

            statusBanners

            // Main destination content
            switch controller.sidebarDestination {
            case .today:
                todayPaperReadingView
            case .books:
                booksShelfView
            case .allFiles, .fileKind, .uncategorized, .folder:
                LearningFilesBrowserView(
                    controller: controller,
                    accent: accent,
                    onPickFiles: { presentLocalFilePicker() },
                    onRenameFile: { file in activePrompt = .renameFile(file) },
                    onConfirmDeleteFile: { file in pendingDeleteFile = file }
                )
            }
        }
    }

    private var canvasSubtitle: String {
        switch controller.sidebarDestination {
        case .today:
            let pending = controller.todoBadgeCount
            return pending > 0 ? "今天还有 \(pending) 项伴读任务待完成" : "今天的伴读计划已全部完成"
        case .books:
            if let series = controller.activeBookSeries {
                return "共 \(series.volumes.count) 册 · \(series.totalLessons) 讲 · 点击分册开始伴读"
            }
            let seriesCount = controller.bookSeriesGroups.count
            let volumeCount = controller.bookResources.count
            if seriesCount < volumeCount {
                return "共 \(seriesCount) 套精读伴读书（合计 \(volumeCount) 册）"
            }
            return "共 \(volumeCount) 本精读伴读书"
        case .allFiles, .fileKind, .uncategorized, .folder:
            let files = controller.filteredLearningFiles
            let pdfs = files.filter(\.isPDF).count
            let imgs = files.filter(\.isImage).count
            let media = files.filter { $0.isAudio || $0.isVideo }.count
            var parts = ["共 \(files.count) 个文件"]
            if pdfs > 0 { parts.append("\(pdfs) 个 PDF") }
            if imgs > 0 { parts.append("\(imgs) 张图片") }
            if media > 0 { parts.append("\(media) 个音视频") }
            return parts.joined(separator: " · ")
        }
    }

    private var booksShelfView: some View {
        Group {
            if controller.isLoadingLibrary && controller.resources.isEmpty {
                ProgressView("正在加载精读伴读书…")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if controller.bookResources.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("书架上还没有精读伴读书")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("请家长在家庭后台「学习资源 → 精读伴读书」导入资料包 JSON 或新建伴读书。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let series = controller.activeBookSeries {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                        ForEach(series.volumes) { entry in
                            resourceGridCard(entry.item)
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 20)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                        ForEach(controller.bookSeriesGroups) { group in
                            if group.isMultiVolume {
                                bookSeriesGridCard(group)
                            } else if let first = group.primaryBook {
                                resourceGridCard(first)
                            }
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 20)
                }
            }
        }
    }

    private func presentLocalFilePicker() {
        guard controller.isParentManageUnlocked else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要添加到「\(controller.activeUploadFolderName)」的学习文件"
        panel.prompt = "上传"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [
            .pdf, .png, .jpeg, .webP, .gif,
            .mp3, .mpeg4Audio, .wav, .aiff, .audio,
            .mpeg4Movie, .quickTimeMovie, .movie,
        ]
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            let urls = panel.urls
            Task { await controller.uploadLocalFiles(urls) }
        }
    }

    @ViewBuilder
    private func promptModalView(_ prompt: LearningPromptModal) -> some View {
        switch prompt {
        case .createFolder:
            LearningTextPromptSheet(
                title: "新建文件夹",
                subtitle: "为孩子的学习资料创建一个分类文件夹",
                placeholder: "例如：语文同步、英语听力、数学讲义",
                confirmLabel: "创建",
                accent: accent,
                text: "",
                onCancel: { activePrompt = nil },
                onConfirm: { name in
                    activePrompt = nil
                    Task { await controller.createLearningFolder(name: name) }
                }
            )
        case .renameFolder(let folder):
            LearningTextPromptSheet(
                title: "重命名文件夹",
                subtitle: "原名称：\(folder.name)",
                placeholder: "输入新文件夹名称",
                confirmLabel: "保存",
                accent: accent,
                text: folder.name,
                onCancel: { activePrompt = nil },
                onConfirm: { name in
                    activePrompt = nil
                    Task { await controller.renameLearningFolder(folderId: folder.id, name: name) }
                }
            )
        case .renameFile(let file):
            LearningTextPromptSheet(
                title: "重命名文件",
                subtitle: "原文件名：\(file.filename)",
                placeholder: "输入新的显示名称",
                confirmLabel: "保存",
                accent: accent,
                text: file.title,
                onCancel: { activePrompt = nil },
                onConfirm: { name in
                    activePrompt = nil
                    Task { await controller.renameOrMoveLearningFile(fileId: file.id, title: name) }
                }
            )
        }
    }

    private func viewModeButton(_ mode: LearningBrowserViewMode, symbol: String) -> some View {
        let active = controller.viewMode == mode
        return Button {
            controller.viewMode = mode
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(active ? accent : XiaoyaPalette.secondaryInk)
                .frame(width: 28, height: 26)
                .background(active ? XiaoyaPalette.cardSurface : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func bookSeriesGridCard(_ group: LearningBookSeriesGroup) -> some View {
        let hasToday = group.volumes.contains { entry in
            if let sched = controller.todaySchedule(forBookId: entry.item.id), !sched.isCompleted {
                return true
            }
            return false
        }
        let hasPending = group.volumes.contains { entry in
            controller.pendingReviewLog(forBookId: entry.item.id) != nil
        }
        return Button {
            controller.selectedBookSeriesId = group.id
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 28, height: 28)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(XiaoyaTextSanitizer.clean(group.title))
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                        let sub = [group.author, group.gradeTerm].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !sub.isEmpty {
                            Text(XiaoyaTextSanitizer.clean(sub))
                                .font(XiaoyaType.system(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 6) {
                    tagPill("共 \(group.volumes.count) 册", accent: false)
                    if !group.folder.isEmpty {
                        tagPill(group.folder, accent: false)
                    } else if !group.subject.isEmpty {
                        tagPill(group.subject, accent: false)
                    }
                    if hasToday {
                        tagPill("今日伴读", accent: true)
                    } else if hasPending {
                        tagPill("待补答", accent: true)
                    }
                }

                if let desc = group.primaryBook?.description, !desc.isEmpty {
                    Text(XiaoyaTextSanitizer.clean(desc))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(2)
                }

                XiaoyaHairlineDivider()
                HStack {
                    let metaParts = [
                        "\(group.volumes.count) 册",
                        group.totalLessons > 0 ? "\(group.totalLessons) 讲伴读" : (group.totalChapters > 0 ? "\(group.totalChapters) 章" : nil),
                        group.pdfBoundCount > 0 ? "含原书" : nil,
                    ].compactMap { $0 }.joined(separator: " · ")
                    Text(metaParts)
                        .font(XiaoyaType.system(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    HStack(spacing: 3) {
                        Text("进入分册")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .font(XiaoyaType.system(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(accent)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func resourceGridCard(_ item: PlatformLearningResourceItem) -> some View {
        Button {
            Task { await controller.openResource(id: item.id) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol(for: item.resourceType))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 28, height: 28)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(XiaoyaTextSanitizer.clean(item.title))
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                        let sub = [item.author, item.gradeTerm].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !sub.isEmpty {
                            Text(XiaoyaTextSanitizer.clean(sub))
                                .font(XiaoyaType.system(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 6) {
                    if !item.folder.isEmpty {
                        tagPill(item.folder, accent: false)
                    } else if !item.subject.isEmpty {
                        tagPill(item.subject, accent: false)
                    }
                    if let sched = controller.todaySchedule(forBookId: item.id), !sched.isCompleted {
                        tagPill("今日伴读", accent: true)
                    } else if controller.pendingReviewLog(forBookId: item.id) != nil {
                        tagPill("待补答", accent: true)
                    } else if item.isPaperGuided {
                        tagPill("伴读书", accent: false)
                    } else if item.isChapterBook {
                        tagPill("章节书", accent: false)
                    } else {
                        tagPill(typeDisplayName(item.resourceType), accent: false)
                    }
                }

                if !item.description.isEmpty {
                    Text(XiaoyaTextSanitizer.clean(item.description))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(2)
                }

                XiaoyaHairlineDivider()
                HStack {
                    Text(metaSummaryLeft(item))
                        .font(XiaoyaType.system(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    Text("打开")
                        .font(XiaoyaType.system(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(accent)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func resourceListRow(_ item: PlatformLearningResourceItem) -> some View {
        Button {
            Task { await controller.openResource(id: item.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol(for: item.resourceType))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 26, height: 26)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(XiaoyaTextSanitizer.clean(item.title))
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text([item.subject, item.folder, item.gradeTerm].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(XiaoyaType.system(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Text(metaSummaryLeft(item))
                    .font(XiaoyaType.system(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    // MARK: - 4-Type Resource Detail Viewers

    private func resourceDetailPane(_ detail: PlatformLearningResourceDetailResponse) -> some View {
        let header = detail.resource
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    controller.closeOpenedResource()
                } label: {
                    Label("返回书架", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .xiaoyaPointerHover()

                VStack(alignment: .leading, spacing: 2) {
                    Text(XiaoyaTextSanitizer.clean(header.title))
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text([typeDisplayName(header.resourceType), header.subject, header.folder, header.editionLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(XiaoyaType.system(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                if let pdf = detail.originalPDF, header.resourceType == "book" {
                    Button {
                        controller.openBookPDFReader(
                            bookId: header.id,
                            title: "《\(header.title)》原书 PDF",
                            pdfSummary: pdf,
                            allowFullPreview: header.allowFullPreview
                        )
                    } label: {
                        Label("翻看原书 PDF（\(pdf.pageCount) 页）", systemImage: "doc.richtext")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
                if header.readingMode == "paper_guided" {
                    let todaySched = controller.todaySchedule(forBookId: header.id)
                    let pendingLog = controller.pendingReviewLog(forBookId: header.id)
                    if let pendingLog {
                        Button("继续补答") {
                            Task { await controller.resumePendingReview(log: pendingLog) }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                    if let todaySched, !todaySched.isCompleted {
                        Button("自由翻读") {
                            controller.startFreeReading(detail: detail, lesson: detail.lessons?.first)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()

                        Button {
                            Task { await controller.startPaperReading(schedule: todaySched) }
                        } label: {
                            Label(
                                todaySched.lessonNo.map { "开始今日伴读（第 \($0) 讲）" } ?? "开始今日伴读",
                                systemImage: "book.pages"
                            )
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()
                    } else {
                        Button {
                            controller.startFreeReading(detail: detail, lesson: detail.lessons?.first)
                        } label: {
                            Label("开始阅读", systemImage: "book.pages")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()
                    }
                } else if header.resourceType == "book" {
                    Button("前往小芽语文阅读") {
                        onOpenChineseStudy()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .xiaoyaPointerHover()
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(XiaoyaPalette.cardSurface)

            XiaoyaHairlineDivider()

            statusBanners

            if header.resourceType == "media" {
                mediaSetViewer(detail)
                    .padding(18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if header.resourceType == "pdf" {
                Group {
                    if let pdf = detail.originalPDF {
                        LearningBookPDFPreviewPane(
                            controller: controller,
                            bookId: header.id,
                            title: header.title,
                            pdfSummary: pdf,
                            allowFullPreview: header.allowFullPreview,
                            accent: accent,
                            onOpenFullscreen: { page in
                                controller.openBookPDFReader(
                                    bookId: header.id,
                                    title: header.title,
                                    pdfSummary: pdf,
                                    allowFullPreview: header.allowFullPreview,
                                    initialPage: page
                                )
                            }
                        )
                    } else {
                        emptyDetailHint("该 PDF 资料尚未绑定原文件，请家长在家庭后台上传 PDF。")
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch header.resourceType {
                        case "image_set":
                            imageSetViewer(detail)
                        default:
                            if header.readingMode == "paper_guided" {
                                paperBookDetailBody(detail)
                            } else {
                                chapterBookDetailBody(detail)
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    @ViewBuilder
    private func paperBookDetailBody(_ detail: PlatformLearningResourceDetailResponse) -> some View {
        if let prog = detail.progress {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("全册正文覆盖进度（\(prog.bodyCoveredCount) / \(max(prog.bodyTotalPages, prog.coveredPageCount)) 页）")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Spacer()
                    Text("重读 \(prog.totalRepeatReads) 页次 · 共 \(prog.logCount) 次实读")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                XiaoyaProgressTrack(
                    value: Double(prog.bodyCoveredCount),
                    total: Double(max(1, prog.bodyTotalPages)),
                    accent: accent
                )
                if let bm = prog.activeBookmark {
                    Text("半页停读书签：第 \(bm.page) 页" + (bm.note.isEmpty ? "" : " · \(XiaoyaTextSanitizer.clean(bm.note))"))
                        .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                }
            }
            .padding(16)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }

        if let lessons = detail.lessons, !lessons.isEmpty {
            let todaySched = controller.todaySchedule(forBookId: detail.resource.id)
            VStack(alignment: .leading, spacing: 10) {
                Text("伴读讲次（\(lessons.count) 讲）")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                ForEach(lessons) { lesson in
                    let isTodayLesson = todaySched != nil && !todaySched!.isCompleted && todaySched?.lessonItemId == lesson.id
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("第 \(lesson.lessonNo ?? lesson.itemNo) 讲 · \(XiaoyaTextSanitizer.clean(lesson.title))")
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                if isTodayLesson {
                                    tagPill("今日计划", accent: true)
                                }
                            }
                            let partSummary = lesson.parts.map { "\($0.typeDisplayName) \($0.pageRangeText)" }.joined(separator: " / ")
                            if !partSummary.isEmpty {
                                Text(partSummary)
                                    .font(XiaoyaType.system(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                        Spacer()
                        Button(isTodayLesson ? "开始今日伴读" : "跟这一讲读") {
                            if isTodayLesson, let sched = todaySched {
                                Task { await controller.startPaperReading(schedule: sched) }
                            } else {
                                controller.startFreeReading(detail: detail, lesson: lesson)
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: isTodayLesson, compact: true))
                        .xiaoyaPointerHover()
                    }
                    .padding(14)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isTodayLesson ? accent.opacity(0.35) : XiaoyaPalette.hairline, lineWidth: 1))
                }
            }
        }

        if let pdf = detail.originalPDF {
            HStack(spacing: 12) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("原书 PDF 电子版（共 \(pdf.pageCount) 页）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(detail.resource.allowFullPreview ? "点击右侧按钮可全屏清晰翻阅与缩放" : "当前设为纸书阅读模式，答题回顾时仍可按题回看原页")
                        .font(XiaoyaType.system(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    controller.openBookPDFReader(
                        bookId: detail.resource.id,
                        title: "《\(detail.resource.title)》原书 PDF",
                        pdfSummary: pdf,
                        allowFullPreview: detail.resource.allowFullPreview
                    )
                } label: {
                    Label("全屏翻看原书", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .xiaoyaPointerHover()
            }
            .padding(14)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
    }

    private func chapterBookDetailBody(_ detail: PlatformLearningResourceDetailResponse) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("章节阅读书本（v1 共存模式 · 共 \(detail.chapters?.count ?? 0) 章）")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
            ForEach(detail.chapters ?? []) { ch in
                HStack {
                    Text("第 \(ch.chapterNo) 章 · \(XiaoyaTextSanitizer.clean(ch.title))")
                        .font(XiaoyaType.system(XiaoyaType.body, weight: .medium))
                    Spacer()
                    if !ch.pageRange.isEmpty {
                        Text(ch.pageRange)
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
                .padding(12)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            }
        }
    }

    @ViewBuilder
    private func imageSetViewer(_ detail: PlatformLearningResourceDetailResponse) -> some View {
        let images = detail.items.filter { $0.itemKind == "image" }
        if !detail.resource.allowFullPreview {
            emptyDetailHint("家长已关闭该图片集的电脑直接翻阅。")
        } else if images.isEmpty {
            emptyDetailHint("该图片集还没有上传图片单元。")
        } else {
            let safeIdx = min(max(0, selectedImageIndex), images.count - 1)
            let current = images[safeIdx]
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(safeIdx + 1) / \(images.count) · \(XiaoyaTextSanitizer.clean(current.title))")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    Spacer()
                    Button("上一张") { selectedImageIndex = max(0, safeIdx - 1) }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(safeIdx <= 0)
                    Button("下一张") { selectedImageIndex = min(images.count - 1, safeIdx + 1) }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(safeIdx >= images.count - 1)
                }
                if let urlPath = current.file?.url, current.file?.available == true {
                    LearningAsyncImageCanvas(controller: controller, urlPath: urlPath)
                        .frame(maxWidth: .infinity, minHeight: 380, maxHeight: 460)
                        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                } else {
                    emptyDetailHint("该图片尚未绑定文件，请家长在家庭后台上传。")
                }
            }
        }
    }

    @ViewBuilder
    private func mediaSetViewer(_ detail: PlatformLearningResourceDetailResponse) -> some View {
        let mediaItems = detail.items.filter { $0.itemKind == "audio" || $0.itemKind == "video" }
        if mediaItems.isEmpty {
            emptyDetailHint("该音视频合集还没有添加内容。")
        } else {
            let active = mediaItems.first(where: { $0.id == selectedMediaItemId }) ?? mediaItems[0]
            HStack(alignment: .top, spacing: 16) {
                LearningMediaSetPlayerColumn(
                    controller: controller,
                    mediaPlayer: controller.mediaPlayer,
                    detailTitle: detail.resource.title,
                    active: active,
                    mediaItems: mediaItems,
                    accent: accent
                )

                VStack(alignment: .leading, spacing: 10) {
                    Text("选集列表（共 \(mediaItems.count) 项）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(mediaItems) { item in
                                let isSelected = item.id == active.id
                                let available = item.file?.available == true
                                Button {
                                    selectedMediaItemId = item.id
                                    if let raw = item.file?.url, available {
                                        controller.loadAndPlayMedia(path: raw)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isSelected ? "play.circle.fill" : (item.itemKind == "video" ? "play.rectangle" : "waveform"))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(isSelected ? accent : (available ? XiaoyaPalette.secondaryInk : XiaoyaPalette.tertiaryInk))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(XiaoyaTextSanitizer.clean(item.title))
                                                .font(XiaoyaType.system(XiaoyaType.subhead, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(available ? XiaoyaPalette.ink : XiaoyaPalette.tertiaryInk)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text(available ? (item.durationSeconds > 0 ? formatMediaTime(Double(item.durationSeconds)) : "可播放") : "待家长上传")
                                                .font(XiaoyaType.mono(XiaoyaType.floor))
                                                .foregroundStyle(isSelected ? accent : XiaoyaPalette.secondaryInk)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .background(isSelected ? accent.opacity(0.10) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(isSelected ? accent.opacity(0.4) : XiaoyaPalette.hairline, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .disabled(!available)
                                .xiaoyaPointerHover(enabled: available)
                            }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(14)
                .frame(width: 296)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Today Paper Reading Tab

    private var todayPaperReadingView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let schedules = controller.paperToday?.schedules ?? []
                let pendingLogs = controller.paperToday?.pendingReviewLogs ?? []

                VStack(alignment: .leading, spacing: 10) {
                    Text("今日纸书伴读计划（\(schedules.count) 项）")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    if schedules.isEmpty {
                        emptyDetailHint("今天没有安排伴读任务，可以切到「全部资料」自由看书或看视频课。")
                    } else {
                        let primaryScheduleId = schedules.first(where: { !$0.isCompleted })?.id
                        ForEach(schedules) { sched in
                            let isPrimaryCTA = (sched.id == primaryScheduleId)
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Text("《\(XiaoyaTextSanitizer.clean(sched.bookTitle))》")
                                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                        if let num = sched.lessonNo {
                                            tagPill("第 \(num) 讲 · \(sched.lessonTitle)", accent: false)
                                        }
                                        tagPill(sched.isCompleted ? "已完成" : "待伴读", accent: sched.isCompleted)
                                    }
                                    Text("目标范围：\(sched.targetPageRange.isEmpty ? "按讲次阅读" : sched.targetPageRange) · 预计 \(sched.estimatedMinutes) 分钟")
                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    if let bm = sched.activeBookmark {
                                        Text("上次停读：第 \(bm.page) 页" + (bm.note.isEmpty ? "" : " · \(XiaoyaTextSanitizer.clean(bm.note))"))
                                            .font(XiaoyaType.system(XiaoyaType.caption, weight: .medium))
                                            .foregroundStyle(XiaoyaPalette.statusAmber)
                                    }
                                }
                                Spacer()
                                if isPrimaryCTA {
                                    Button("开始伴读") {
                                        Task { await controller.startPaperReading(schedule: sched) }
                                    }
                                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                                    .xiaoyaPointerHover()
                                } else {
                                    Button(sched.isCompleted ? "再读一次" : "开始伴读") {
                                        Task { await controller.startPaperReading(schedule: sched) }
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                    .xiaoyaPointerHover()
                                }
                            }
                            .padding(16)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isPrimaryCTA ? accent.opacity(0.32) : XiaoyaPalette.hairline, lineWidth: 1)
                            )
                        }
                    }
                }

                if !pendingLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("还没答完的小回顾（\(pendingLogs.count) 条）")
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        ForEach(pendingLogs) { log in
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("《\(XiaoyaTextSanitizer.clean(log.bookTitle ?? "纸书伴读"))》· 已读 \(log.pageRangeText)")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    Text("\(log.logDay) · 还有 \(log.totalQuestions) 道小问题没答完")
                                        .font(XiaoyaType.system(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                                Spacer()
                                Button("继续补答") {
                                    Task { await controller.resumePendingReview(log: log) }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .xiaoyaPointerHover()
                            }
                            .padding(14)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.statusAmber.opacity(0.32), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    // MARK: - Helpers

    private func tagPill(_ text: String, accent isAccent: Bool) -> some View {
        Text(XiaoyaTextSanitizer.clean(text))
            .font(XiaoyaType.system(XiaoyaType.floor, weight: isAccent ? .semibold : .medium))
            .foregroundStyle(isAccent ? accent : XiaoyaPalette.secondaryInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(isAccent ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface, in: Capsule())
    }

    private func emptyDetailHint(_ message: String) -> some View {
        Text(message)
            .font(XiaoyaType.system(XiaoyaType.body))
            .foregroundStyle(XiaoyaPalette.secondaryInk)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    private func symbol(for type: String) -> String {
        switch type {
        case "pdf": return "doc.richtext"
        case "image_set": return "photo.on.rectangle.angled"
        case "media": return "headphones"
        default: return "book.closed"
        }
    }

    private func typeDisplayName(_ type: String) -> String {
        switch type {
        case "pdf": return "课本与讲义"
        case "image_set": return "图片资料"
        case "media": return "视频与音频"
        default: return "精读伴读书"
        }
    }

    private func formatMediaTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func metaSummaryLeft(_ item: PlatformLearningResourceItem) -> String {
        switch item.resourceType {
        case "pdf":
            return item.originalPDF.map { "共 \($0.pageCount) 页 PDF" } ?? "待绑定 PDF"
        case "image_set":
            return "共 \(item.mediaSummary?.imageCount ?? item.itemCount) 张图片"
        case "media":
            return "共 \(item.itemCount) 个音视频"
        default:
            if item.isPaperGuided {
                return "共 \(item.lessonCount) 讲伴读"
            }
            return "共 \(item.chapterCount) 章"
        }
    }
}

private struct LearningMediaSetPlayerColumn: View {
    @ObservedObject var controller: LearningResourcesController
    @ObservedObject var mediaPlayer: ChineseReadingMediaPlayerModel
    let detailTitle: String
    let active: PlatformResourceUnit
    let mediaItems: [PlatformResourceUnit]
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let file = active.file, file.available, let rawURL = file.url {
                if active.itemKind == "video" {
                    ZStack(alignment: .topLeading) {
                        // Strict single-AVPlayerView ownership: unmount inline AVPlayerView while fullscreen theater owns the player.
                        if controller.fullscreenVideo != nil {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.92))
                                .frame(maxWidth: .infinity, minHeight: 380, maxHeight: .infinity)
                                .overlay {
                                    Label("全屏影院播放中", systemImage: "tv")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.75))
                                }
                        } else if let player = mediaPlayer.player {
                            XiaoyaNativeVideoPlayerView(player: player)
                                .frame(maxWidth: .infinity, minHeight: 380, maxHeight: .infinity)
                                .background(Color.black)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.88))
                                .frame(maxWidth: .infinity, minHeight: 380, maxHeight: .infinity)
                                .overlay {
                                    ProgressView("正在准备视频…")
                                        .tint(.white)
                                        .foregroundStyle(.white)
                                }
                        }

                        HStack(spacing: 8) {
                            Text(formatTime(mediaPlayer.currentTime) + " / " + formatTime(mediaPlayer.duration > 0 ? mediaPlayer.duration : Double(active.durationSeconds)))
                                .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.56), in: Capsule())

                            Button {
                                controller.fullscreenVideo = LearningFullscreenVideoContext(
                                    title: active.title,
                                    subtitle: detailTitle,
                                    mediaPath: rawURL,
                                    durationSeconds: active.durationSeconds,
                                    lessonParts: [],
                                    targetPartIds: [],
                                    mediaPlaylist: mediaItems,
                                    activeMediaItemId: active.id
                                )
                            } label: {
                                Label("全屏播放", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.62), in: Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                        .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 12) {
                        Button {
                            controller.loadAndToggleMedia(path: rawURL)
                        } label: {
                            Label(mediaPlayer.isPlaying ? "暂停" : "播放", systemImage: mediaPlayer.isPlaying ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()

                        Text(formatTime(mediaPlayer.currentTime) + " / " + formatTime(mediaPlayer.duration > 0 ? mediaPlayer.duration : Double(active.durationSeconds)))
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                    }
                    .padding(16)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                }

                if let mediaErr = mediaPlayer.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                        Text(XiaoyaTextSanitizer.clean(mediaErr))
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    }
                }

                HStack(spacing: 10) {
                    Text(XiaoyaTextSanitizer.clean(active.title))
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .lineLimit(1)
                    Spacer()
                    if active.itemKind == "video" {
                        Button {
                            controller.loadAndToggleMedia(path: rawURL)
                        } label: {
                            Label(mediaPlayer.isPlaying ? "暂停" : "播放", systemImage: mediaPlayer.isPlaying ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                }
                .onAppear { controller.preloadMedia(path: rawURL) }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(XiaoyaTextSanitizer.clean(active.title))
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    Text("该视频/音频尚未上传，请家长在家庭后台绑定后再播放。")
                        .font(XiaoyaType.system(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct LearningAsyncImageCanvas: View {
    @ObservedObject var controller: LearningResourcesController
    let urlPath: String

    @State private var image: NSImage?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(12)
            } else if let loadError {
                Text(XiaoyaTextSanitizer.clean(loadError))
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .padding(16)
            } else {
                ProgressView("正在加载图片…")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
            }
        }
        .task(id: urlPath) {
            loadError = nil
            do {
                let loaded = try await controller.loadImage(path: urlPath)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                loadError = LearningResourcesController.describe(error)
            }
        }
        .onDisappear {
            image = nil
        }
    }
}
