import PDFKit
import SwiftUI
import XiaoyaPlatform

// MARK: - Shared PDF Single-Page Canvas & Viewer

struct LearningPDFSinglePageView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePage
        view.displaysPageBreaks = false
        view.backgroundColor = NSColor(red: 0.988, green: 0.985, blue: 0.976, alpha: 1.0)
        view.document = PDFDocument(data: data)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        nsView.document = PDFDocument(data: data)
        nsView.autoScales = true
    }
}

struct LearningBookPDFPreviewPane: View {
    @ObservedObject var controller: LearningResourcesController
    let bookId: String
    let title: String
    let pdfSummary: PlatformResourcePDFSummary
    let allowFullPreview: Bool
    let accent: Color

    @State private var currentPage: Int = 1
    @State private var pageData: Data?
    @State private var loadError: String?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                Text(XiaoyaTextSanitizer.clean(title))
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                if allowFullPreview {
                    HStack(spacing: 8) {
                        Button {
                            currentPage = max(1, currentPage - 1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(currentPage <= 1 || isLoading)

                        Text("第 \(currentPage) / \(pdfSummary.pageCount) 页")
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .frame(minWidth: 96)

                        Button {
                            currentPage = min(pdfSummary.pageCount, currentPage + 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(currentPage >= pdfSummary.pageCount || isLoading)
                    }
                }
            }

            if !allowFullPreview {
                VStack(alignment: .leading, spacing: 8) {
                    Label("家长已关闭该资料的电脑整本翻阅", systemImage: "lock.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                    Text("请直接使用纸质书阅读；完成阅读进入回顾时，仍可按题回看原页。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            } else if let loadError {
                VStack(alignment: .leading, spacing: 8) {
                    Label("页面加载失败", systemImage: "exclamationmark.triangle")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    Text(XiaoyaTextSanitizer.clean(loadError))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Button("重试加载") {
                        Task { await loadCurrentPage() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let pageData {
                LearningPDFSinglePageView(data: pageData)
                    .frame(maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            } else {
                ProgressView("正在加载第 \(currentPage) 页…")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .frame(maxWidth: .infinity, minHeight: 360)
            }
        }
        .task(id: "\(bookId)-\(currentPage)-\(allowFullPreview)") {
            guard allowFullPreview else { return }
            await loadCurrentPage()
        }
    }

    private func loadCurrentPage() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            pageData = try await controller.loadBookPreviewPDFPage(
                bookId: bookId, pdfPage: currentPage, revision: pdfSummary.revision
            )
        } catch {
            loadError = LearningResourcesController.describe(error)
        }
    }
}

// MARK: - Paper Reading Two-Step Manual Closure Stage

struct NativePaperReadingStageView: View {
    @ObservedObject var controller: LearningResourcesController
    let accent: Color

    @State private var showPDFDrawer = false
    @State private var showBookmarkEditor = false
    @State private var activePartId: String?
    @State private var referenceQuestion: PlatformPaperQuestion?
    @State private var referencePDFData: Data?
    @State private var referenceError: String?
    @State private var referenceErrorIs409 = false
    @State private var referenceLoading = false

    var body: some View {
        if let ctx = controller.stage {
            VStack(spacing: 0) {
                stageHeader(ctx)
                XiaoyaHairlineDivider()

                switch ctx.phase {
                case .reading:
                    readingPhase(ctx)
                case .confirmPages:
                    confirmPagesPhase(ctx)
                case .review:
                    reviewPhase(ctx)
                }
            }
        }
    }

    private func stageHeader(_ ctx: PaperReadingStageContext) -> some View {
        HStack(spacing: 12) {
            Button {
                if ctx.phase == .confirmPages {
                    controller.backToReadingStage()
                } else {
                    controller.exitStage()
                }
            } label: {
                Label(ctx.phase == .confirmPages ? "返回伴读" : "返回列表", systemImage: "chevron.left")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            .xiaoyaPointerHover()

            VStack(alignment: .leading, spacing: 2) {
                Text("《\(XiaoyaTextSanitizer.clean(ctx.book.title))》" + (ctx.lesson.map { " · 第 \($0.lessonNo ?? $0.itemNo) 讲" } ?? ""))
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(ctx.isFreeReading ? "自由翻读 · 随时记录今天的阅读页数" : "今日伴读 · 读完纸书后勾页做小回顾")
                    .font(XiaoyaType.system(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            Spacer()

            HStack(spacing: 8) {
                stepBadge("1. 读纸书", active: ctx.phase == .reading, done: ctx.phase != .reading)
                stepBadge("2. 勾实读页", active: ctx.phase == .confirmPages, done: ctx.phase == .review)
                stepBadge("3. 巩固回顾", active: ctx.phase == .review, done: ctx.lastReviewResult != nil)
            }

            if ctx.phase == .reading, ctx.book.originalPDF != nil {
                Button {
                    withAnimation(XiaoyaMotion.panel) { showPDFDrawer.toggle() }
                } label: {
                    Label(showPDFDrawer ? "收起原书" : "电脑翻看原书", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
                .xiaoyaPointerHover()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(XiaoyaPalette.cardSurface)
    }

    private func stepBadge(_ title: String, active: Bool, done: Bool) -> some View {
        HStack(spacing: 5) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .bold : .medium))
                .foregroundStyle(active ? accent : XiaoyaPalette.secondaryInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(active ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface, in: Capsule())
    }

    // MARK: Phase 1 — Guided / Paper Reading Stage

    private func readingPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let bm = ctx.activeBookmark {
                        HStack(spacing: 10) {
                            Circle().fill(XiaoyaPalette.statusAmber).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("上次停读：第 \(bm.page) 页" + (bm.note.isEmpty ? "" : " · \(XiaoyaTextSanitizer.clean(bm.note))"))
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("半页停读不计入整页覆盖；今天读完并勾选第 \(bm.page) 页整页后将自动消除。")
                                    .font(XiaoyaType.system(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(XiaoyaPalette.statusAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.statusAmber.opacity(0.28), lineWidth: 1))
                    }

                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            lessonMediaSection(ctx)
                            lessonPartsSection(ctx)
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        if showPDFDrawer, let pdf = ctx.book.originalPDF {
                            LearningBookPDFPreviewPane(
                                controller: controller,
                                bookId: ctx.book.id,
                                title: "电脑翻看原书（建议优先读纸质书）",
                                pdfSummary: pdf,
                                allowFullPreview: ctx.book.allowFullPreview,
                                accent: accent
                            )
                            .frame(width: 420)
                        }
                    }
                }
                .padding(18)
            }

            // Sticky bottom action bar keeping primary CTA above the fold
            XiaoyaHairlineDivider()
            HStack(spacing: 14) {
                Label("边看伴读边读纸书，读完后点右侧「结束阅读」记录页数", systemImage: "book.closed")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
                Button {
                    controller.proceedToConfirmPages()
                } label: {
                    Label("结束阅读", systemImage: "checkmark.circle")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .xiaoyaPointerHover()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(XiaoyaPalette.cardSurface)
        }
    }

    @ViewBuilder
    private func lessonMediaSection(_ ctx: PaperReadingStageContext) -> some View {
        let videoInfo = ctx.lesson?.video
        let audioInfo = ctx.lesson?.audio
        if let media = (videoInfo?.available == true ? videoInfo : (audioInfo?.available == true ? audioInfo : nil)),
           let rawURL = media.url {
            let isVideo = videoInfo?.available == true
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(isVideo ? "伴读视频讲解" : "伴读音频讲解", systemImage: isVideo ? "play.rectangle" : "headphones")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Spacer()
                    if let name = media.filename {
                        Text(XiaoyaTextSanitizer.clean(name))
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }

                if isVideo, let player = controller.mediaPlayer.player {
                    XiaoyaNativeVideoPlayerView(player: player)
                        .frame(height: 280)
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
                    Button {
                        controller.loadAndToggleMedia(path: rawURL, isVideo: isVideo)
                    } label: {
                        Label(controller.mediaPlayer.isPlaying ? "暂停播放" : "播放伴读", systemImage: controller.mediaPlayer.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()

                    Text(formatDuration(controller.mediaPlayer.currentTime) + " / " + formatDuration(controller.mediaPlayer.duration > 0 ? controller.mediaPlayer.duration : Double(ctx.lesson?.durationSeconds ?? 0)))
                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                }
            }
            .padding(16)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            .onAppear {
                controller.preloadMedia(path: rawURL)
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "book.pages")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                Text("当前讲次未绑定伴读音视频，可以直接对照纸质书阅读并点右下角「结束阅读」记录实读页。")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func lessonPartsSection(_ ctx: PaperReadingStageContext) -> some View {
        if let lesson = ctx.lesson, !lesson.parts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("第 \(lesson.lessonNo ?? lesson.itemNo) 讲页段指引（点击可跳转时间点）")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                ForEach(lesson.parts) { part in
                    let isTargeted = ctx.schedule?.targetPartIds.contains(part.id) == true
                    let isSelected = activePartId == part.id
                    Button {
                        activePartId = part.id
                        if part.timeOffsetSeconds > 0 {
                            controller.mediaPlayer.seek(to: Double(part.timeOffsetSeconds))
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Text(part.typeDisplayName)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(isTargeted ? accent : XiaoyaPalette.secondaryInk)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background((isTargeted ? accent : XiaoyaPalette.secondaryInk).opacity(0.11), in: Capsule())

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text("纸书 \(part.pageRangeText)")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                    if part.timeOffsetSeconds > 0 {
                                        Text(formatDuration(Double(part.timeOffsetSeconds)))
                                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .medium))
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    }
                                    if isTargeted {
                                        Text("今日建议")
                                            .font(XiaoyaType.system(XiaoyaType.caption, weight: .semibold))
                                            .foregroundStyle(accent)
                                    }
                                }
                                if !part.hint.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(part.hint))
                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(isSelected ? accent.opacity(0.08) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isSelected ? accent.opacity(0.4) : XiaoyaPalette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
    }

    // MARK: Phase 2 — Step 1 Manual Whole-Page Confirmation & Optional Half-Page Bookmark

    private func confirmPagesPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("今天读完了哪几页？")
                            .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("已经帮你预选了本讲建议页，可以按实际读完的整页自由增减。")
                            .font(XiaoyaType.system(XiaoyaType.body))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    HStack(spacing: 10) {
                        statPill("本次选页", "\(ctx.selectedPages.count) 页")
                        statPill("新读页数", "+\(ctx.newCoverageCount) 页")
                        if ctx.repeatCount > 0 {
                            statPill("重读", "\(ctx.repeatCount) 页")
                        }
                        Spacer()
                        if !ctx.suggestedPages.isEmpty {
                            Button("选本讲建议页") {
                                controller.stage?.selectedPages = ctx.suggestedPages
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .xiaoyaPointerHover()
                        }
                        Button("选全部未读") {
                            let unread = Set(ctx.pageBounds).subtracting(ctx.coveredPages)
                            if !unread.isEmpty {
                                controller.stage?.selectedPages = unread
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                        Button("清空") {
                            controller.stage?.selectedPages = []
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(ctx.selectedPages.isEmpty)
                        .xiaoyaPointerHover(enabled: !ctx.selectedPages.isEmpty)
                    }

                    let columns = Array(repeating: GridItem(.adaptive(minimum: 68, maximum: 84), spacing: 8), count: 1)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(Array(ctx.pageBounds), id: \.self) { page in
                            let selected = ctx.selectedPages.contains(page)
                            let wasCovered = ctx.coveredPages.contains(page)
                            let isBm = ctx.activeBookmark?.page == page
                            Button {
                                var next = ctx.selectedPages
                                if next.contains(page) { next.remove(page) } else { next.insert(page) }
                                controller.stage?.selectedPages = next
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(page)")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    Text(selected ? (wasCovered ? "重读" : "新增") : (isBm ? "书签" : (wasCovered ? "已读" : "未读")))
                                        .font(XiaoyaType.system(XiaoyaType.floor, weight: .medium))
                                }
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .foregroundStyle(selected ? Color.white : XiaoyaPalette.ink)
                                .background(
                                    selected ? accent : (wasCovered ? accent.opacity(0.08) : XiaoyaPalette.cardSurface),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(isBm ? XiaoyaPalette.statusAmber : (selected ? accent : XiaoyaPalette.strongHairline), lineWidth: isBm ? 1.5 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }

                    if let bm = ctx.activeBookmark, ctx.selectedPages.contains(bm.page) {
                        Label("已勾选第 \(bm.page) 页整页，确认后将自动消除「上次停读：第 \(bm.page) 页」书签。", systemImage: "checkmark.circle.fill")
                            .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(accent)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(XiaoyaMotion.panel) {
                                showBookmarkEditor.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                                Text("读到半页停下来了？记个小书签（可选）")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Spacer()
                                Image(systemName: showBookmarkEditor || !ctx.bookmarkPageText.isEmpty ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        if showBookmarkEditor || !ctx.bookmarkPageText.isEmpty {
                            HStack(spacing: 10) {
                                TextField("停读页码，如 15", text: Binding(
                                    get: { controller.stage?.bookmarkPageText ?? "" },
                                    set: { controller.stage?.bookmarkPageText = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(XiaoyaType.system(XiaoyaType.body))
                                .frame(width: 160)

                                TextField("记到哪一段，如 第 2 段", text: Binding(
                                    get: { controller.stage?.bookmarkNote ?? "" },
                                    set: { controller.stage?.bookmarkNote = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(XiaoyaType.system(XiaoyaType.body))
                            }
                        }
                    }
                    .padding(14)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                }
                .padding(20)
            }

            XiaoyaHairlineDivider()
            HStack {
                Text("确认后就记录今天的阅读页数，并出小问题考考你")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
                Button {
                    Task { await controller.confirmActualPagesAndEnterReview() }
                } label: {
                    Label(controller.isSubmittingStage ? "正在生成回顾…" : "确认实读，进入回顾", systemImage: "arrow.right.circle.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(ctx.selectedPages.isEmpty || controller.isSubmittingStage)
                .xiaoyaPointerHover(enabled: !ctx.selectedPages.isEmpty && !controller.isSubmittingStage)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(XiaoyaPalette.cardSurface)
        }
    }

    private func statPill(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(XiaoyaType.system(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Text(value)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    // MARK: Phase 3 — Step 2 Frozen Snapshot Review, PDF 409 Fallback, Manual Submit

    private func reviewPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            if let log = ctx.activeLog {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已保存实读记录：\(log.pageRangeText)" + (log.repeatPageCount > 0 ? "（含重读 \(log.repeatPageCount) 页）" : ""))
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                if !log.snapshot.annotationHint.isEmpty {
                                    Text("旁批提醒：\(XiaoyaTextSanitizer.clean(log.snapshot.annotationHint))")
                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))

                        if let result = ctx.lastReviewResult {
                            rewardSettlementCard(result, isFree: ctx.isFreeReading)
                        }

                        if log.snapshot.questions.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("本次实读范围没有额外巩固题")
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("请确认已读完本次纸书页，再点击右下角「确认完成」。")
                                    .font(XiaoyaType.system(XiaoyaType.body))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                        } else {
                            ForEach(Array(log.snapshot.questions.enumerated()), id: \.element.id) { idx, q in
                                questionCard(index: idx + 1, question: q, log: log, ctx: ctx)
                            }
                        }

                        if let refQ = referenceQuestion {
                            questionPDFReferenceCard(refQ, log: log)
                        }

                        if !log.snapshot.words.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("本段好词积累")
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                ForEach(log.snapshot.words) { word in
                                    let added = word.inWordBank || controller.addedWordTexts.contains(word.text)
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 8) {
                                                Text(XiaoyaTextSanitizer.clean(word.text))
                                                    .font(XiaoyaType.kaiti(XiaoyaType.hanzi, weight: .bold))
                                                    .foregroundStyle(XiaoyaPalette.ink)
                                                if !word.pinyin.isEmpty {
                                                    Text(word.pinyin)
                                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                                }
                                            }
                                            if !word.meaning.isEmpty {
                                                Text(XiaoyaTextSanitizer.clean(word.meaning))
                                                    .font(XiaoyaType.system(XiaoyaType.subhead))
                                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            }
                                        }
                                        Spacer()
                                        Button(added ? "已在默写词本" : "加入默写词本") {
                                            Task {
                                                await controller.addWordToDictation(
                                                    word,
                                                    bookTitle: ctx.book.title,
                                                    lessonTitle: ctx.lesson?.title ?? "纸书伴读"
                                                )
                                            }
                                        }
                                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                        .disabled(added)
                                        .xiaoyaPointerHover(enabled: !added)
                                    }
                                    .padding(14)
                                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                                }
                            }
                        }

                        if ctx.schedule != nil && !log.isReviewed {
                            Toggle(isOn: Binding(
                                get: { controller.stage?.completeScheduleChecked ?? true },
                                set: { controller.stage?.completeScheduleChecked = $0 }
                            )) {
                                Text("今天这讲已经读完，标记今日任务完成（待会儿还要继续读可先取消勾选）")
                                    .font(XiaoyaType.system(XiaoyaType.body, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                            .toggleStyle(.checkbox)
                            .padding(.top, 4)
                        }
                    }
                    .padding(20)
                }

                XiaoyaHairlineDivider()
                HStack(spacing: 12) {
                    if !log.isReviewed {
                        Button("稍后补答") {
                            controller.exitStage()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                    Spacer()
                    if log.isReviewed {
                        Button("完成并返回") {
                            controller.exitStage()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()
                    } else {
                        let ready = log.snapshot.questions.allSatisfy { ctx.selectedAnswers[$0.id] != nil }
                        Button {
                            Task { await controller.submitCurrentReview() }
                        } label: {
                            Label(
                                controller.isSubmittingStage ? "正在提交…" : (log.snapshot.questions.isEmpty ? "确认完成" : "确认交卷并完成"),
                                systemImage: "checkmark.seal.fill"
                            )
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(!ready || controller.isSubmittingStage)
                        .xiaoyaPointerHover(enabled: ready && !controller.isSubmittingStage)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(XiaoyaPalette.cardSurface)
            }
        }
    }

    private func questionCard(index: Int, question: PlatformPaperQuestion, log: PlatformPaperLog, ctx: PaperReadingStageContext) -> some View {
        let answerRec = log.answers.first(where: { $0.questionId == question.id })
        let chosen = answerRec?.selectedIndex ?? ctx.selectedAnswers[question.id]
        let isReviewed = log.isReviewed

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("第 \(index) 题")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                    .foregroundStyle(accent)
                Text(question.pageStart == question.pageEnd ? "纸书第 \(question.pageStart) 页" : "纸书第 \(question.pageStart)–\(question.pageEnd) 页")
                    .font(XiaoyaType.system(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if question.isPrediction {
                    Text("防剧透预测题")
                        .font(XiaoyaType.system(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                }
                Spacer()
                if isReviewed, let pages = question.sourcePages, !pages.isEmpty {
                    Button("回看 PDF 原页") {
                        Task { await loadReferencePDF(question: question, log: log) }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
            }

            Text(XiaoyaTextSanitizer.clean(question.prompt))
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)

            VStack(spacing: 8) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { optIdx, optText in
                    let isSelected = chosen == optIdx
                    let isCorrectOption = isReviewed && question.correctIndex == optIdx
                    let isWrongSelected = isReviewed && isSelected && question.correctIndex != optIdx

                    Button {
                        guard !isReviewed else { return }
                        controller.stage?.selectedAnswers[question.id] = optIdx
                    } label: {
                        HStack(spacing: 10) {
                            Text(String(UnicodeScalar(65 + optIdx)!))
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                .frame(width: 26, height: 26)
                                .foregroundStyle((isSelected || isCorrectOption) ? Color.white : XiaoyaPalette.ink)
                                .background(
                                    isWrongSelected ? XiaoyaPalette.statusCoral : ((isSelected || isCorrectOption) ? accent : XiaoyaPalette.subtleSurface),
                                    in: Circle()
                                )
                            Text(XiaoyaTextSanitizer.clean(optText))
                                .font(XiaoyaType.system(XiaoyaType.body, weight: (isSelected || isCorrectOption) ? .semibold : .regular))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(12)
                        .background(
                            isWrongSelected ? XiaoyaPalette.statusCoral.opacity(0.09)
                                : (isCorrectOption || isSelected ? accent.opacity(0.11) : XiaoyaPalette.cardSurface),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isWrongSelected ? XiaoyaPalette.statusCoral : ((isSelected || isCorrectOption) ? accent : XiaoyaPalette.strongHairline), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isReviewed)
                    .xiaoyaPointerHover(enabled: !isReviewed)
                }
            }

            if isReviewed, let explanation = question.explanation, !explanation.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if let excerpt = question.excerpt, !excerpt.isEmpty {
                        Text("原文位置：\(XiaoyaTextSanitizer.clean(excerpt))")
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Text("解析：\(XiaoyaTextSanitizer.clean(explanation))")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    private func loadReferencePDF(question: PlatformPaperQuestion, log: PlatformPaperLog) async {
        referenceQuestion = question
        referencePDFData = nil
        referenceError = nil
        referenceErrorIs409 = false
        guard let first = question.sourcePages?.first, let rev = log.pdfRevision else {
            referenceErrorIs409 = true
            referenceError = "该历史记录未绑定原书 PDF，请直接对照纸书第 \(question.pageStart) 页查看。"
            return
        }
        referenceLoading = true
        defer { referenceLoading = false }
        do {
            referencePDFData = try await controller.loadQuestionPDFPage(
                logId: log.id, questionId: question.id, revision: rev, pdfPage: first.pdf
            )
        } catch let pairErr as PlatformPairingError {
            if case .rejected(let code, let msg) = pairErr, code == "READING_PDF_REVISION_MISMATCH" {
                referenceErrorIs409 = true
                referenceError = msg
            } else {
                referenceError = pairErr.localizedDescription
            }
        } catch {
            referenceError = error.localizedDescription
        }
    }

    private func questionPDFReferenceCard(_ question: PlatformPaperQuestion, log: PlatformPaperLog) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("原页回看 · 纸书第 \(question.pageStart) 页", systemImage: "doc.text.magnifyingglass")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button("收起") { referenceQuestion = nil }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
            if referenceLoading {
                ProgressView("正在加载原书页面…").font(XiaoyaType.system(XiaoyaType.subhead))
            } else if let err = referenceError {
                VStack(alignment: .leading, spacing: 6) {
                    Label(referenceErrorIs409 ? "PDF 已换版，请对照纸书原页" : "无法打开原页", systemImage: "exclamationmark.triangle.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(referenceErrorIs409 ? XiaoyaPalette.statusAmber : XiaoyaPalette.statusCoral)
                    Text(XiaoyaTextSanitizer.clean(err))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.statusAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else if let data = referencePDFData {
                LearningPDFSinglePageView(data: data)
                    .frame(height: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    private func rewardSettlementCard(_ res: PlatformPaperReviewSubmitResponse, isFree: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("回顾已完成（答对 \(res.log.correctCount) / \(res.log.totalQuestions) 题）")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                if isFree {
                    Text("自由翻读的页数已经记录好啦。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                } else if res.growthReward.energy > 0 {
                    Text("今日伴读奖励已到账：果园 +\(res.growthReward.energy) 能量、+\(res.growthReward.stars) 星星，并已记入书鲸卡（001）！")
                        .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(accent)
                } else if res.growthReward.duplicate {
                    Text("今日任务已完成（今天的阅读奖励已经领过啦）。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                } else {
                    Text("本次阅读回顾已保存，读完其余页数后再标记今日任务完成即可。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.30), lineWidth: 1))
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
