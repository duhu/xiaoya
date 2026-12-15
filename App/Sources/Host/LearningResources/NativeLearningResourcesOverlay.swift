import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

struct NativeLearningResourcesOverlay: View {
    @ObservedObject var controller: LearningResourcesController
    let accent: Color
    let onOpenChineseStudy: () -> Void
    let onClose: () -> Void

    @State private var selectedImageIndex: Int = 0
    @State private var selectedMediaItemId: String?

    var body: some View {
        XiaoyaOverlayShell(
            title: "学习资料",
            symbol: "books.vertical",
            accent: accent,
            maxWidth: 1180,
            maxHeight: 820,
            stagePadding: 0,
            closeHelp: "关闭学习资料",
            onClose: {
                controller.cleanupOnClose()
                onClose()
            }
        ) {
            if controller.stage == nil {
                XiaoyaSegmentedControl(
                    items: [
                        XiaoyaSegmentItem(id: LearningResourcesTab.library.rawValue, title: "学习资料库", symbol: "folder"),
                        XiaoyaSegmentItem(
                            id: LearningResourcesTab.today.rawValue,
                            title: "今日伴读",
                            symbol: "book.pages",
                            badgeCount: controller.todoBadgeCount
                        ),
                    ],
                    selectedId: controller.activeTab.rawValue,
                    accent: accent,
                    onSelect: { raw in
                        if let tab = LearningResourcesTab(rawValue: raw) {
                            controller.activeTab = tab
                        }
                    }
                )
            } else {
                Text("纸书伴读舞台")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }
        } trailing: {
            Button {
                Task { await controller.refreshAll() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
            .disabled(controller.isLoadingLibrary)
            .xiaoyaPointerHover(enabled: !controller.isLoadingLibrary)
        } content: {
            VStack(spacing: 0) {
                if let err = controller.errorMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                        Text(XiaoyaTextSanitizer.clean(err))
                            .font(XiaoyaType.system(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        Button("知道了") { controller.errorMessage = nil }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(XiaoyaPalette.statusCoral.opacity(0.08))
                    XiaoyaHairlineDivider()
                } else if let notice = controller.bannerNotice {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(accent)
                        Text(XiaoyaTextSanitizer.clean(notice))
                            .font(XiaoyaType.system(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        Button("关闭") { controller.bannerNotice = nil }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(accent.opacity(0.08))
                    XiaoyaHairlineDivider()
                }

                if controller.stage != nil {
                    NativePaperReadingStageView(controller: controller, accent: accent)
                } else if controller.activeTab == .today {
                    todayPaperReadingView
                } else {
                    finderLibraryWorkspace
                }
            }
            .foregroundStyle(XiaoyaPalette.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(XiaoyaPalette.stagePaper)
        }
        .task {
            if controller.resources.isEmpty && controller.paperToday == nil {
                await controller.refreshAll()
            }
        }
    }

    // MARK: - macOS Finder-Style Workspace

    private var finderLibraryWorkspace: some View {
        HStack(spacing: 0) {
            finderSidebar
                .frame(width: 236)
                .background(XiaoyaPalette.warmPaper)

            XiaoyaHairlineDivider(vertical: true)

            if let detail = controller.openedResource {
                resourceDetailPane(detail)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                finderBrowserPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var finderSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sidebarGroup("快捷智能视图") {
                    sidebarRow(title: "今日待办与补答", symbol: "tray.full", count: controller.todoBadgeCount, active: controller.sidebarFilter == .todo) {
                        controller.closeOpenedResource()
                        controller.sidebarFilter = .todo
                    }
                    sidebarRow(title: "全部资料", symbol: "books.vertical", count: controller.resources.count, active: controller.sidebarFilter == .all) {
                        controller.closeOpenedResource()
                        controller.sidebarFilter = .all
                    }
                }

                sidebarGroup("按资料类型") {
                    let types: [(String, String, String)] = [
                        ("book", "精读伴读书", "book.closed"),
                        ("pdf", "PDF 课本", "doc.richtext"),
                        ("image_set", "图片集", "photo.on.rectangle.angled"),
                        ("media", "独立音视频", "headphones"),
                    ]
                    ForEach(types, id: \.0) { code, label, sym in
                        let cnt = controller.resources.filter { $0.resourceType == code }.count
                        sidebarRow(title: label, symbol: sym, count: cnt, active: controller.sidebarFilter == .type(code)) {
                            controller.closeOpenedResource()
                            controller.sidebarFilter = .type(code)
                        }
                    }
                }

                if !controller.facets.subjects.isEmpty {
                    sidebarGroup("按学科") {
                        ForEach(controller.facets.subjects, id: \.self) { subj in
                            let cnt = controller.resources.filter { $0.subject == subj }.count
                            sidebarRow(title: subj, symbol: "folder", count: cnt, active: controller.sidebarFilter == .subject(subj)) {
                                controller.closeOpenedResource()
                                controller.sidebarFilter = .subject(subj)
                            }
                        }
                    }
                }

                if !controller.facets.folders.isEmpty {
                    sidebarGroup("按文件夹") {
                        ForEach(controller.facets.folders, id: \.self) { folder in
                            let cnt = controller.resources.filter { $0.folder == folder }.count
                            sidebarRow(title: folder, symbol: "folder.badge.gearshape", count: cnt, active: controller.sidebarFilter == .folder(folder)) {
                                controller.closeOpenedResource()
                                controller.sidebarFilter = .folder(folder)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func sidebarGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .padding(.horizontal, 8)
            content()
        }
    }

    private func sidebarRow(title: String, symbol: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(active ? accent : XiaoyaPalette.secondaryInk)
                    .frame(width: 18)
                Text(XiaoyaTextSanitizer.clean(title))
                    .font(XiaoyaType.system(XiaoyaType.subhead, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? XiaoyaPalette.ink : XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(XiaoyaType.mono(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(active ? accent : XiaoyaPalette.tertiaryInk)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(active ? accent.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private var finderBrowserPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(controller.sidebarFilter.breadcrumbTitle)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13.5))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    TextField("搜索书名、学科或文件夹", text: $controller.searchQuery)
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .frame(width: 210)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(XiaoyaPalette.cardSurface, in: Capsule())
                .overlay(Capsule().stroke(XiaoyaPalette.strongHairline, lineWidth: 1))

                HStack(spacing: 2) {
                    viewModeButton(.grid, symbol: "square.grid.2x2")
                    viewModeButton(.list, symbol: "list.bullet")
                }
                .padding(3)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(XiaoyaPalette.cardSurface)

            XiaoyaHairlineDivider()

            if controller.isLoadingLibrary && controller.resources.isEmpty {
                ProgressView("正在加载家庭学习资料库…")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if controller.filteredResources.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 28, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("当前分类下还没有学习资料")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("请家长在家庭后台「学习资源 → 学习资料」导入 v2 资料包或上传 PDF、图片与音视频。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    if controller.viewMode == .grid {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                            ForEach(controller.filteredResources) { item in
                                resourceGridCard(item)
                            }
                        }
                        .padding(20)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(controller.filteredResources) { item in
                                resourceListRow(item)
                            }
                        }
                        .padding(20)
                    }
                }
            }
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
                    if item.isPaperGuided {
                        tagPill("纸书伴读 v2", accent: true)
                    } else if item.isChapterBook {
                        tagPill("章节阅读 v1", accent: false)
                    } else {
                        tagPill(typeDisplayName(item.resourceType), accent: false)
                    }
                    tagPill(item.allowFullPreview ? "可电脑翻阅" : "仅按题回看", accent: false)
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
                    Text("点击查看")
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
                    Label("返回资料库", systemImage: "chevron.left")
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
                if header.readingMode == "paper_guided" {
                    Button {
                        controller.startFreeReading(detail: detail, lesson: detail.lessons?.first)
                    } label: {
                        Label("自由阅读（无排期）", systemImage: "book.pages")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .xiaoyaPointerHover()
                } else if header.resourceType == "book" {
                    Button("前往小芽语文阅读") {
                        controller.cleanupOnClose()
                        onClose()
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

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch header.resourceType {
                    case "pdf":
                        if let pdf = detail.originalPDF {
                            LearningBookPDFPreviewPane(
                                controller: controller,
                                bookId: header.id,
                                title: header.title,
                                pdfSummary: pdf,
                                allowFullPreview: header.allowFullPreview,
                                accent: accent
                            )
                        } else {
                            emptyDetailHint("该 PDF 资料尚未绑定原文件，请家长在家庭后台上传 PDF。")
                        }
                    case "image_set":
                        imageSetViewer(detail)
                    case "media":
                        mediaSetViewer(detail)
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
            VStack(alignment: .leading, spacing: 10) {
                Text("伴读讲次（\(lessons.count) 讲）")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                ForEach(lessons) { lesson in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("第 \(lesson.lessonNo ?? lesson.itemNo) 讲 · \(XiaoyaTextSanitizer.clean(lesson.title))")
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            let partSummary = lesson.parts.map { "\($0.typeDisplayName) \($0.pageRangeText)" }.joined(separator: " / ")
                            if !partSummary.isEmpty {
                                Text(partSummary)
                                    .font(XiaoyaType.system(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                        Spacer()
                        Button("跟讲自由读") {
                            controller.startFreeReading(detail: detail, lesson: lesson)
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                    .padding(14)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                }
            }
        }

        if let pdf = detail.originalPDF {
            LearningBookPDFPreviewPane(
                controller: controller,
                bookId: detail.resource.id,
                title: "原书 PDF 翻阅",
                pdfSummary: pdf,
                allowFullPreview: detail.resource.allowFullPreview,
                accent: accent
            )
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
            emptyDetailHint("该音视频合集还没有添加媒体单元。")
        } else {
            let active = mediaItems.first(where: { $0.id == selectedMediaItemId }) ?? mediaItems[0]
            VStack(alignment: .leading, spacing: 14) {
                if let file = active.file, file.available, let rawURL = file.url {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("正在播放：\(XiaoyaTextSanitizer.clean(active.title))")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        if active.itemKind == "video", let player = controller.mediaPlayer.player {
                            XiaoyaNativeVideoPlayerView(player: player)
                                .frame(height: 300)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        if let mediaErr = controller.mediaPlayer.errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                                Text(XiaoyaTextSanitizer.clean(mediaErr))
                                    .font(XiaoyaType.system(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                            }
                        }
                        HStack(spacing: 10) {
                            Button(controller.mediaPlayer.isPlaying ? "暂停" : "播放") {
                                controller.loadAndToggleMedia(path: rawURL)
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                            .xiaoyaPointerHover()
                            Spacer()
                        }
                    }
                    .padding(16)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                    .onAppear { controller.preloadMedia(path: rawURL) }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("播放列表（\(mediaItems.count) 项）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    ForEach(mediaItems) { item in
                        let isSelected = item.id == active.id
                        Button {
                            selectedMediaItemId = item.id
                            if let raw = item.file?.url {
                                controller.loadAndPlayMedia(path: raw)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.itemKind == "video" ? "play.rectangle" : "waveform")
                                    .foregroundStyle(isSelected ? accent : XiaoyaPalette.secondaryInk)
                                Text(XiaoyaTextSanitizer.clean(item.title))
                                    .font(XiaoyaType.system(XiaoyaType.body, weight: isSelected ? .semibold : .regular))
                                Spacer()
                                Text(item.file?.available == true ? "可播放" : "未绑定")
                                    .font(XiaoyaType.system(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            .padding(12)
                            .background(isSelected ? accent.opacity(0.09) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(isSelected ? accent.opacity(0.35) : XiaoyaPalette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                }
            }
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
                        emptyDetailHint("今天还没有纸书伴读排期，可以切到「学习资料库」自由阅读或翻看课本。")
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
                        Text("待补答巩固回顾（\(pendingLogs.count) 条）")
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        ForEach(pendingLogs) { log in
                            HStack(spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("《\(XiaoyaTextSanitizer.clean(log.bookTitle ?? "纸书伴读"))》· 实读 \(log.pageRangeText)")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    Text("\(log.logDay) · 冻结题库 \(log.totalQuestions) 题（补答不增加阅读次数）")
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
        case "pdf": return "PDF 课本"
        case "image_set": return "图片集"
        case "media": return "独立音视频"
        default: return "精读伴读书"
        }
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
                image = try await controller.loadImage(path: urlPath)
            } catch {
                loadError = LearningResourcesController.describe(error)
            }
        }
    }
}
