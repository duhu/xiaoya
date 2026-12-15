import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Clean Neutral Circle Icon Button Style (Apple Books Canvas Controls)

struct BooksCircleIconButtonStyle: ButtonStyle {
    var size: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size)
    }

    private struct BodyView: View {
        @Environment(\.isEnabled) private var isEnabled
        let configuration: Configuration
        let size: CGFloat
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isHovered ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk)
                .frame(width: size, height: size)
                .background(
                    isHovered
                        ? Color(red: 0.905, green: 0.914, blue: 0.908)
                        : Color(red: 0.945, green: 0.951, blue: 0.947),
                    in: Circle()
                )
                .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
                .opacity(isEnabled ? 1.0 : 0.45)
                .animation(XiaoyaMotion.micro, value: configuration.isPressed)
                .animation(XiaoyaMotion.micro, value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Async Thumbnail Card View (Images & PDF Page 1 Cover)

struct LearningFileThumbnailView: View {
    @ObservedObject var controller: LearningResourcesController
    let file: PlatformLearningFile
    let accent: Color

    @State private var image: NSImage?
    @State private var isLoading = false

    var body: some View {
        let displayImage = image ?? controller.cachedThumbnailIfAvailable(for: file)
        return ZStack {
            if let displayImage {
                if file.isPDF {
                    let isLandscape = displayImage.size.width > displayImage.size.height * 1.05
                    if isLandscape {
                        ZStack {
                            XiaoyaPalette.subtleSurface
                            Image(nsImage: displayImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(10)
                        }
                    } else {
                        ZStack(alignment: .leading) {
                            Image(nsImage: displayImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                            // Subtle Apple Books spine sheen along the left edge
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.10),
                                    Color.white.opacity(0.18),
                                    Color.clear,
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 10)
                        }
                    }
                } else {
                    Image(nsImage: displayImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            } else {
                placeholder
            }
        }
        .clipped()
        .task(id: "\(file.id):\(file.byteSize)") {
            guard file.isImage || file.isPDF else { return }
            if let instant = controller.cachedThumbnailIfAvailable(for: file) {
                image = instant
                isLoading = false
                return
            }
            isLoading = true
            let loaded = await controller.loadThumbnail(for: file)
            if !Task.isCancelled {
                image = loaded
                isLoading = false
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            XiaoyaPalette.subtleSurface
            VStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: Self.symbol(for: file.fileKind))
                        .font(.system(size: 28, weight: .regular))
                        .foregroundStyle(file.isPDF || file.isAudio || file.isVideo ? accent.opacity(0.85) : XiaoyaPalette.secondaryInk)
                }
                Text(Self.kindBadgeLabel(for: file))
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
    }

    static func symbol(for kind: String) -> String {
        switch kind {
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "audio": return "waveform"
        case "video": return "play.rectangle"
        default: return "doc"
        }
    }

    static func kindBadgeLabel(for file: PlatformLearningFile) -> String {
        switch file.fileKind {
        case "pdf":
            if let pages = file.pageCount, pages > 0 { return "PDF · \(pages) 页" }
            return "PDF"
        case "image":
            return "图片"
        case "audio":
            return "音频"
        case "video":
            return "视频"
        default:
            return file.fileKind.uppercased()
        }
    }
}

// MARK: - Learning Files Browser (Grid / List + Drag-and-Drop Upload)

struct LearningFilesBrowserView: View {
    @ObservedObject var controller: LearningResourcesController
    let accent: Color
    let onPickFiles: () -> Void
    let onRenameFile: (PlatformLearningFile) -> Void
    let onConfirmDeleteFile: (PlatformLearningFile) -> Void

    @State private var isDropTargeted = false

    private let gridColumns: [GridItem] = [
        GridItem(.adaptive(minimum: 168, maximum: 204), spacing: 26, alignment: .top),
    ]

    var body: some View {
        ZStack {
            contentView
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isDropTargeted && controller.isParentManageUnlocked {
                dropOverlay
                    .transition(.opacity)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard controller.isParentManageUnlocked else { return false }
            handleDroppedProviders(providers)
            return true
        }
    }

    @ViewBuilder
    private var contentView: some View {
        let files = controller.filteredLearningFiles
        if controller.isLoadingLibrary && controller.learningFiles.isEmpty {
            ProgressView("正在读取家庭学习文件…")
                .font(XiaoyaType.system(XiaoyaType.body))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if files.isEmpty {
            emptyState
        } else if controller.viewMode == .grid {
            ScrollView {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 28) {
                    ForEach(files) { file in
                        fileGridCard(file)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(files.enumerated()), id: \.element.id) { idx, file in
                        fileListRow(file)
                        if idx < files.count - 1 {
                            XiaoyaHairlineDivider()
                                .padding(.leading, 56)
                        }
                    }
                }
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            }
        }
    }

    private var emptyState: some View {
        let hasQuery = !controller.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 12) {
            Image(systemName: hasQuery ? "magnifyingglass" : "folder")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
            Text(hasQuery ? "没有找到匹配的学习文件" : "这个文件夹还是空的")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)
            Text(
                hasQuery
                    ? "试试更换搜索关键词，或切换到「全部文件」查看。"
                    : (controller.isParentManageUnlocked
                        ? "点击右上角「添加文件」或把本地 PDF、图片、音视频拖进来上传。"
                        : "可在家庭后台「学习文件」上传，或点左下角「家长管理」解锁后添加。")
            )
            .font(XiaoyaType.system(XiaoyaType.subhead))
            .foregroundStyle(XiaoyaPalette.secondaryInk)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 540)

            if controller.isParentManageUnlocked && !hasQuery {
                Button {
                    onPickFiles()
                } label: {
                    Label("添加本地文件", systemImage: "plus")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .xiaoyaPointerHover()
                .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dropOverlay: some View {
        ZStack {
            accent.opacity(0.08)
            VStack(spacing: 10) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(accent)
                Text("松开即可上传到「\(controller.activeUploadFolderName)」")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("支持 PDF、图片、音频与视频文件")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .padding(28)
            .background(XiaoyaPalette.cardSurface.opacity(0.96), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            )
        }
        .padding(16)
    }

    private func fileGridCard(_ file: PlatformLearningFile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                controller.openLearningFile(file)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    LearningFileThumbnailView(controller: controller, file: file, accent: accent)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(0.725, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.09), lineWidth: 0.8)
                        )
                        .shadow(color: Color.black.opacity(0.13), radius: 10, y: 5)

                    if file.isPDF, let pages = file.pageCount, pages > 0 {
                        Text("\(pages) 页")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8))
                            .padding(8)
                    } else if !file.isImage {
                        Text(Self.shortKindLabel(file.fileKind))
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(XiaoyaPalette.cardSurface.opacity(0.92), in: Capsule())
                            .overlay(Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8))
                            .padding(8)
                    }
                }
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            HStack(alignment: .top, spacing: 6) {
                Button {
                    controller.openLearningFile(file)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(XiaoyaTextSanitizer.clean(file.title))
                            .font(XiaoyaType.system(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Text(Self.fileGridSubtitle(file))
                            .font(XiaoyaType.system(XiaoyaType.floor))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()

                if controller.isParentManageUnlocked {
                    fileManageMenu(file)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contextMenu {
            Button("打开") { controller.openLearningFile(file) }
            if controller.isParentManageUnlocked {
                Divider()
                fileMenuItems(file)
            }
        }
    }

    private func fileListRow(_ file: PlatformLearningFile) -> some View {
        HStack(spacing: 14) {
            Button {
                controller.openLearningFile(file)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: LearningFileThumbnailView.symbol(for: file.fileKind))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 32)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(XiaoyaTextSanitizer.clean(file.title))
                            .font(XiaoyaType.system(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                        Text(Self.fileSubtitle(file))
                            .font(XiaoyaType.system(XiaoyaType.floor))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            .lineLimit(1)
                    }

                    Spacer()

                    Text(Self.shortKindLabel(file.fileKind))
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            if controller.isParentManageUnlocked {
                fileManageMenu(file)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contextMenu {
            Button("打开") { controller.openLearningFile(file) }
            if controller.isParentManageUnlocked {
                Divider()
                fileMenuItems(file)
            }
        }
    }

    private func fileManageMenu(_ file: PlatformLearningFile) -> some View {
        Menu {
            fileMenuItems(file)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .frame(width: 28, height: 28)
                .background(XiaoyaPalette.subtleSurface, in: Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .xiaoyaPointerHover()
    }

    @ViewBuilder
    private func fileMenuItems(_ file: PlatformLearningFile) -> some View {
        Button {
            onRenameFile(file)
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        Menu {
            Button {
                Task { await controller.renameOrMoveLearningFile(fileId: file.id, folderId: nil, updateFolder: true) }
            } label: {
                if file.folderId == nil {
                    Label("未归类", systemImage: "checkmark")
                } else {
                    Text("未归类")
                }
            }
            if !controller.learningFolders.isEmpty {
                Divider()
                ForEach(controller.learningFolders) { folder in
                    Button {
                        Task { await controller.renameOrMoveLearningFile(fileId: file.id, folderId: folder.id, updateFolder: true) }
                    } label: {
                        if file.folderId == folder.id {
                            Label(folder.name, systemImage: "checkmark")
                        } else {
                            Text(folder.name)
                        }
                    }
                }
            }
        } label: {
            Label("移动到文件夹", systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            onConfirmDeleteFile(file)
        } label: {
            Label("删除文件", systemImage: "trash")
        }
    }

    private final class DroppedURLCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []

        func append(_ url: URL) {
            lock.lock()
            urls.append(url)
            lock.unlock()
        }

        func takeAll() -> [URL] {
            lock.lock()
            defer { lock.unlock() }
            return urls
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !valid.isEmpty else { return }
        let group = DispatchGroup()
        let collector = DroppedURLCollector()
        for provider in valid {
            group.enter()
            Self.loadSingleFileURL(provider: provider, collector: collector, group: group)
        }
        group.notify(queue: .main) {
            let urls = collector.takeAll()
            if !urls.isEmpty {
                Task { @MainActor in
                    await controller.uploadLocalFiles(urls)
                }
            }
        }
    }

    nonisolated private static func loadSingleFileURL(
        provider: NSItemProvider,
        collector: DroppedURLCollector,
        group: DispatchGroup
    ) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            defer { group.leave() }
            if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                collector.append(url)
            } else if let url = item as? URL {
                collector.append(url)
            }
        }
    }

    static func shortKindLabel(_ kind: String) -> String {
        switch kind {
        case "pdf": return "PDF"
        case "image": return "图片"
        case "audio": return "音频"
        case "video": return "视频"
        default: return kind
        }
    }

    static func fileGridSubtitle(_ file: PlatformLearningFile) -> String {
        var parts: [String] = [Self.formatBytes(file.byteSize)]
        if !file.folderName.isEmpty {
            parts.append(XiaoyaTextSanitizer.clean(file.folderName))
        }
        return parts.joined(separator: " · ")
    }

    static func fileSubtitle(_ file: PlatformLearningFile) -> String {
        var parts: [String] = [Self.formatBytes(file.byteSize)]
        if file.isPDF, let pages = file.pageCount, pages > 0 {
            parts.insert("\(pages) 页", at: 0)
        }
        if !file.folderName.isEmpty {
            parts.append(XiaoyaTextSanitizer.clean(file.folderName))
        }
        return parts.joined(separator: " · ")
    }

    static func formatBytes(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(max(0, bytes)))
    }
}

// MARK: - Standalone Image Lightbox Viewer

struct LearningFileImageLightbox: View {
    @ObservedObject var controller: LearningResourcesController
    @Binding var gallery: LearningImageGalleryContext
    let accent: Color
    let onClose: () -> Void

    @State private var loadedImage: NSImage?
    @State private var isLoading = false
    @State private var loadError: String?

    private var currentFile: PlatformLearningFile? { gallery.currentFile }

    var body: some View {
        ZStack {
            Color.black.opacity(0.86)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(XiaoyaTextSanitizer.clean(currentFile?.title ?? "图片查看"))
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if gallery.files.count > 1 {
                        Text("\(gallery.currentIndex + 1) / \(gallery.files.count)")
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

                ZStack {
                    if let loadedImage {
                        Image(nsImage: loadedImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(.horizontal, 64)
                            .padding(.bottom, 24)
                    } else if isLoading {
                        ProgressView("正在加载图片…")
                            .tint(.white)
                            .foregroundStyle(.white)
                    } else if let loadError {
                        Text(loadError)
                            .font(XiaoyaType.system(XiaoyaType.body))
                            .foregroundStyle(.white.opacity(0.85))
                    }

                    if gallery.files.count > 1 {
                        HStack {
                            navButton(symbol: "chevron.left", enabled: gallery.currentIndex > 0) {
                                gallery.currentIndex = max(0, gallery.currentIndex - 1)
                            }
                            Spacer()
                            navButton(symbol: "chevron.right", enabled: gallery.currentIndex < gallery.files.count - 1) {
                                gallery.currentIndex = min(gallery.files.count - 1, gallery.currentIndex + 1)
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: currentFile?.id ?? "") {
            guard let file = currentFile else { return }
            isLoading = true
            loadError = nil
            loadedImage = nil
            defer { isLoading = false }
            do {
                loadedImage = try await controller.loadImage(path: file.streamUrl)
            } catch {
                loadError = LearningResourcesController.describe(error)
            }
        }
        .onKeyPress(.leftArrow) {
            guard gallery.currentIndex > 0 else { return .ignored }
            gallery.currentIndex -= 1
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard gallery.currentIndex < gallery.files.count - 1 else { return .ignored }
            gallery.currentIndex += 1
            return .handled
        }
        .onExitCommand { onClose() }
    }

    private func navButton(symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.white.opacity(enabled ? 0.18 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .xiaoyaPointerHover(enabled: enabled)
    }
}

// MARK: - Standalone Audio Player Modal

struct LearningFileAudioPlayerModal: View {
    @ObservedObject var mediaPlayer: ChineseReadingMediaPlayerModel
    let file: PlatformLearningFile
    let accent: Color
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 20) {
                HStack {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 32, height: 32)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(XiaoyaTextSanitizer.clean(file.title))
                                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(1)
                            Text(LearningFilesBrowserView.fileSubtitle(file))
                                .font(XiaoyaType.system(XiaoyaType.floor))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle())
                    .xiaoyaPointerHover()
                }

                if let err = mediaPlayer.errorMessage {
                    Text(XiaoyaTextSanitizer.clean(err))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { mediaPlayer.currentTime },
                            set: { mediaPlayer.seek(to: $0) }
                        ),
                        in: 0...max(1, mediaPlayer.duration)
                    )
                    .tint(accent)

                    HStack {
                        Text(Self.formatClock(mediaPlayer.currentTime))
                        Spacer()
                        Text(Self.formatClock(mediaPlayer.duration))
                    }
                    .font(XiaoyaType.mono(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }

                HStack(spacing: 16) {
                    Button {
                        mediaPlayer.seek(to: max(0, mediaPlayer.currentTime - 15))
                    } label: {
                        Label("后退 15 秒", systemImage: "gobackward.15")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()

                    Button {
                        mediaPlayer.togglePlayPause()
                    } label: {
                        Label(mediaPlayer.isPlaying ? "暂停" : "播放", systemImage: mediaPlayer.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .xiaoyaPointerHover()

                    Button {
                        mediaPlayer.seek(to: min(max(1, mediaPlayer.duration), mediaPlayer.currentTime + 15))
                    } label: {
                        Label("前进 15 秒", systemImage: "goforward.15")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }

                HStack(spacing: 8) {
                    Text("倍速")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    let rates: [Float] = [0.75, 1.0, 1.25, 1.5]
                    ForEach(rates, id: \.self) { rate in
                        let active = abs(mediaPlayer.playbackRate - rate) < 0.05
                        let label = rate == 1.0 ? "1.0×" : String(format: "%g×", rate)
                        Button(label) {
                            mediaPlayer.setRate(rate)
                        }
                        .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, isActive: active, compact: true))
                        .xiaoyaPointerHover()
                    }
                }
            }
            .padding(24)
            .frame(width: 520)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 28, y: 12)
        }
        .onExitCommand { onClose() }
    }

    private static func formatClock(_ sec: Double) -> String {
        guard sec.isFinite, sec >= 0 else { return "00:00" }
        let total = Int(sec.rounded(.down))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Inline Input Sheet (Folder Create/Rename & File Rename)

struct LearningTextPromptSheet: View {
    let title: String
    let subtitle: String
    let placeholder: String
    let confirmLabel: String
    let accent: Color
    @State var text: String
    let onCancel: () -> Void
    let onConfirm: (String) -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }

            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .onSubmit {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { onConfirm(trimmed) }
                    }

                HStack {
                    Spacer()
                    Button("取消", action: onCancel)
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()
                    Button(confirmLabel) {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { onConfirm(trimmed) }
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .xiaoyaPointerHover(enabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 440)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.16), radius: 24, y: 10)
        }
        .onExitCommand { onCancel() }
    }
}
