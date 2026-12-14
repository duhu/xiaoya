import SwiftUI
import PDFKit
import XiaoyaPlatform

struct NativeReadingQuizView: View {
    @ObservedObject var controller: ChineseStudyController
    let day: PlatformReadingTodayResponse
    let accent: Color
    var isFullscreen = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reference: PlatformReadingQuestion?
    private var draft: PlatformReadingQuizDraft { controller.readingQuiz }
    private var submitted: Bool { controller.readingSubmitted }
    private var busy: Bool { controller.isSubmittingReading }
    private let ink = XiaoyaPalette.ink
    private let secondary = XiaoyaPalette.secondaryInk

    private func clean(_ value: String) -> String { XiaoyaTextSanitizer.clean(value) }

    var body: some View {
        XiaoyaOverlayShell(
            title: "《\(clean(day.book?.title ?? "今日阅读"))》", symbol: "book", accent: accent,
            maxWidth: 1040, maxHeight: 820, isFullscreen: isFullscreen, stagePadding: 18,
            closeHelp: submitted ? "返回阅读" : "暂时退出", onClose: controller.pauseReadingQuiz
        ) {
            progress
        } trailing: {
            Button(submitted ? "返回阅读" : "暂时退出", action: controller.pauseReadingQuiz)
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
                .disabled(busy)
                .xiaoyaPointerHover(enabled: !busy)
                .accessibilityIdentifier("pause-quiz")
        } content: {
            GeometryReader { geometry in
                HStack(alignment: .top, spacing: 18) {
                    if let reference, let chapter = day.chapter {
                        let pages = chapter.sourcePages?.filter { $0.questionIndex == reference.index } ?? []
                        ReadingSourcePane(chapter: chapter, pages: pages, accent: accent, load: controller.readingPage)
                            .frame(width: floor(geometry.size.width * 0.42))
                            .id(pages)
                            .transition(.opacity)
                        XiaoyaHairlineDivider(vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if reference != nil {
                            secondaryButton("收起原文", icon: "chevron.left", id: "hide-original") { toggleReference(nil) }
                        }
                        if submitted {
                            review
                        } else if draft.isChecking {
                            checkSheet
                        } else if let question = draft.current {
                            answerSheet(question, spacious: geometry.size.height >= 640 && question.options.count <= 3)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, geometry.size.width >= 850 && reference == nil ? 32 : 2)
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .foregroundStyle(ink)
        }
        .onChange(of: submitted) { _, _ in reference = nil }
        .onChange(of: draft.position) { _, _ in reference = nil }
        .onChange(of: draft.isChecking) { _, _ in reference = nil }
    }

    private var progress: some View {
        VStack(spacing: 6) {
            if submitted {
                Text("答题解析")
            } else if draft.isChecking {
                Text("检查答案")
            } else {
                Text("第 \(draft.position + 1) 题 / 共 \(draft.questions.count) 题")
                HStack(spacing: 4) {
                    ForEach(draft.questions.indices, id: \.self) { index in
                        Capsule().fill(index <= draft.position ? accent : XiaoyaPalette.strongHairline)
                            .frame(width: min(44, 146 / CGFloat(draft.questions.count)), height: 4)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
        .foregroundStyle(ink)
        .fixedSize()
    }

    private func toggleReference(_ question: PlatformReadingQuestion?) {
        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
            reference = reference == question ? nil : question
        }
    }

    private func secondaryButton(
        _ title: String, icon: String, id: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
        }
        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        .disabled(busy)
        .xiaoyaPointerHover(enabled: !busy)
        .accessibilityIdentifier(id)
    }

    private func primaryButton(
        _ title: String, icon: String, id: String, enabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
        }
        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        .disabled(!enabled || busy)
        .xiaoyaPointerHover(enabled: enabled && !busy)
        .accessibilityIdentifier(id)
    }

    private func answerSheet(_ question: PlatformReadingQuestion, spacious: Bool) -> some View {
        let split = reference != nil
        let gap: CGFloat = spacious ? (split ? 24 : 32) : 15
        return VStack(spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: gap) {
                    if reference == nil {
                        Text(clean(day.chapter?.title ?? ""))
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .medium))
                            .foregroundStyle(secondary)
                    }
                    Text(clean(question.prompt))
                        .font(XiaoyaType.rounded(split ? 24 : (spacious ? 31 : 26), weight: .bold))
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: spacious ? 17 : 11) {
                        ForEach(question.options.indices, id: \.self) { index in
                            option(question, index, spacious: spacious)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, spacious ? (split ? 18 : 32) : 6)
                .padding(.horizontal, 3)
            }
            .id(question.index)
            Divider()
            HStack(spacing: 10) {
                if draft.position > 0 && !draft.editingFromCheck {
                    secondaryButton("上一题", icon: "chevron.left", id: "previous-question") {
                        reference = nil
                        controller.readingQuiz.back()
                    }
                }
                if reference == nil {
                    secondaryButton("回看原文", icon: "book", id: "show-original") {
                        toggleReference(question)
                    }
                }
                Spacer(minLength: 2)
                if reference == nil {
                    ViewThatFits {
                        Text("交卷前可以改选")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                            .foregroundStyle(secondary)
                            .fixedSize()
                        EmptyView()
                    }
                }
                let nextTitle = draft.editingFromCheck ? "返回检查" : (draft.goesToCheck ? "检查答案" : "下一题")
                primaryButton(nextTitle,
                              icon: draft.goesToCheck ? "checklist" : "arrow.right",
                              id: "next-question", enabled: draft.canAdvance) {
                    reference = nil
                    controller.readingQuiz.advance()
                }
            }
        }
    }

    private func option(_ q: PlatformReadingQuestion, _ index: Int, spacious: Bool) -> some View {
        let selected = draft.selections[q.index] == index
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Button {
            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                controller.selectReadingAnswer(questionIndex: q.index, optionIndex: index)
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(selected ? accent : secondary)
                if !q.isTrueFalse {
                    Text(letter(index))
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(XiaoyaPalette.subtleSurface, in: Circle())
                }
                Text(clean(q.options[index]))
                    .font(XiaoyaType.rounded(reference == nil ? (spacious ? 23 : 21) : 20, weight: .semibold))
                    .multilineTextAlignment(.leading)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: spacious ? (reference == nil ? 88 : 78) : 62, alignment: .leading)
            .background(selected ? accent.opacity(0.055) : XiaoyaPalette.warmPaper, in: shape)
            .overlay(shape.strokeBorder(selected ? accent : XiaoyaPalette.strongHairline, lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
        .accessibilityValue(selected ? "已选" : "未选")
        .accessibilityIdentifier("reading-option-\(q.index)-\(index)")
    }

    private func letter(_ index: Int) -> String {
        UnicodeScalar(65 + index).map(String.init) ?? "\(index + 1)"
    }

    private func choice(_ question: PlatformReadingQuestion, at index: Int) -> String {
        guard question.options.indices.contains(index) else { return "未选择" }
        let prefix = question.isTrueFalse ? "" : "\(letter(index))   "
        return prefix + clean(question.options[index])
    }

    private var checkSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(draft.questions.count) 道题都选好了")
                        .font(XiaoyaType.rounded(27, weight: .bold))
                    Text("点任意一题可以改选，交卷后再看解析。")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                        .foregroundStyle(secondary)
                    ForEach(Array(draft.questions.enumerated()), id: \.element.index) { offset, q in
                        Divider()
                        Button {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
                                controller.readingQuiz.edit(at: offset)
                            }
                        } label: {
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text("\(offset + 1).  \(clean(q.prompt))")
                                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                    if let selected = draft.selections[q.index] {
                                        Text(choice(q, at: selected))
                                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                                            .padding(.leading, 23)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Label("修改", systemImage: "pencil")
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                                    .foregroundStyle(secondary).fixedSize()
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .xiaoyaPointerHover(enabled: !busy)
                        .accessibilityIdentifier("edit-answer-\(offset)")
                    }
                }
                .padding(.top, 10)
            }
            Divider()
            if controller.readingSubmitFailed {
                Text("暂时没能确认交卷，答案还在。请检查连接后重试。")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
            }
            HStack {
                secondaryButton("返回答题", icon: "chevron.left", id: "return-to-answers") {
                    controller.readingQuiz.back()
                }
                Spacer()
                primaryButton(busy ? "正在交卷…" : (controller.readingSubmitFailed ? "重新交卷" : "交卷"),
                              icon: "paperplane", id: "submit-quiz", enabled: draft.checkedAnswers != nil) {
                    Task { await controller.submitReadingSession(for: day) }
                }
            }
        }
    }

    private var review: some View {
        let saved = controller.lastReadingSubmitResponse?.session
        let correct = saved?.correctCount ?? day.session?.correctCount
        let total = saved?.totalQuestions ?? day.session?.totalQuestions
        return VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let correct, let total {
                        Text("今日阅读已完成 · 答对 \(correct) / \(total) 题")
                            .font(XiaoyaType.rounded(23, weight: .bold))
                    } else {
                        Text("今日阅读已完成").font(XiaoyaType.rounded(23, weight: .bold))
                    }
                    ForEach(Array(draft.questions.enumerated()), id: \.element.index) { offset, q in
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(offset + 1).  \(clean(q.prompt))")
                                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                            if let selected = draft.selections[q.index], selected != q.correctIndex {
                                Text("你的选择   \(choice(q, at: selected))")
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                            }
                            Text("正确答案   \(choice(q, at: q.correctIndex))")
                                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                .foregroundStyle(accent)
                            if !q.explanation.isEmpty {
                                Text(clean(q.explanation))
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                                    .lineSpacing(5)
                            }
                            if !q.excerpt.isEmpty {
                                Text(clean(q.excerpt).replacingOccurrences(
                                    of: #"（PDF 第 [0-9]+ 页）"#, with: "  ", options: .regularExpression))
                                    .font(XiaoyaType.kaiti(19, weight: .regular))
                                    .lineSpacing(5)
                            }
                            secondaryButton(reference == q ? "收起原文" : "回看原文", icon: "book", id: "review-original-\(q.index)") {
                                toggleReference(q)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .id(q.index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
            }
            Divider()
            HStack {
                Spacer()
                primaryButton("完成", icon: "checkmark", id: "close-review", action: controller.pauseReadingQuiz)
            }
        }
    }
}

private struct ReadingSourcePane: View {
    let chapter: PlatformReadingChapter
    let pages: [PlatformReadingSourcePage]
    let accent: Color
    let load: (PlatformReadingSourcePage) async throws -> Data
    @State private var thumbnails: [Int: NSImage] = [:]
    @State private var failed: PlatformReadingSourcePage?
    @State private var retry = 0
    @State private var selected = 0
    @State private var enlarged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if pages.indices.contains(selected) {
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pages.indices, id: \.self) { index in
                                Button("第 \(pages[index].printed) 页") {
                                    withAnimation(XiaoyaMotion.micro) { selected = index }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .overlay(Capsule().strokeBorder(selected == index ? accent : .clear, lineWidth: 1.5))
                                .xiaoyaPointerHover()
                                .accessibilityIdentifier("page-\(pages[index].printed)")
                            }
                        }.padding(2)
                    }
                    Button {
                        withAnimation(XiaoyaMotion.micro) { enlarged.toggle() }
                    } label: {
                        Image(systemName: enlarged ? "minus.magnifyingglass" : "plus.magnifyingglass")
                            .font(.system(size: 16, weight: .medium))
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                    .accessibilityLabel(enlarged ? "显示整页" : "放大原书")
                }
                let item = pages[selected]
                Group {
                    if let image = thumbnails[item.pdf] {
                        GeometryReader { geo in
                            ScrollView([.horizontal, .vertical]) {
                                Image(nsImage: image)
                                    .resizable().scaledToFit()
                                    .frame(width: geo.size.width * (enlarged ? 1.75 : 1))
                                    .accessibilityLabel("原书第 \(item.printed) 页")
                            }
                            .id(item)
                        }
                    } else if failed == item {
                        HStack {
                            Text("原书页暂时打不开")
                                .font(XiaoyaType.rounded(XiaoyaType.body))
                            Button("重试") { failed = nil; retry += 1 }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .xiaoyaPointerHover()
                        }
                        chapterText
                    } else {
                        ProgressView("正在打开第 \(item.printed) 页…")
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .task(id: item) { await display(item) }
                .id(retry)
            } else {
                chapterText
            }
        }
        .padding(.horizontal, 3)
    }

    private func display(_ item: PlatformReadingSourcePage) async {
        guard thumbnails[item.pdf] == nil else { return }
        failed = nil
        do {
            let data = try await load(item)
            try Task.checkCancellation()
            guard let document = PDFDocument(data: data), document.pageCount == 1,
                  let page = document.page(at: 0) else { throw PlatformPairingError.invalidResponse }
            let image = page.thumbnail(of: CGSize(width: 1540, height: 2200), for: .trimBox)
            if thumbnails.count >= 2, let key = thumbnails.keys.first { thumbnails.removeValue(forKey: key) }
            thumbnails[item.pdf] = image
        } catch {
            if !Task.isCancelled { failed = item }
        }
    }

    @ViewBuilder private var chapterText: some View {
        let range = chapter.pageRange.components(separatedBy: "（PDF").first ?? ""
        Text(range.isEmpty ? "本章原文" : "纸书 \(XiaoyaTextSanitizer.clean(range))")
            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
        ScrollView {
            Text(chapter.excerpt.isEmpty ? "翻开今天读的纸书，找找故事里是怎么写的。" : XiaoyaTextSanitizer.clean(chapter.excerpt))
                .font(XiaoyaType.kaiti(XiaoyaType.hanzi))
                .lineSpacing(9)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 3)
    }
}
