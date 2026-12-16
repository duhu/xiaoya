import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Single-page unified 「全文 / 默写」 workspace for 「诗文背默」.
/// - Full-text mode: browse shelf, listen line-by-line or full poem, preview annotations (textbook vs all), and launch writing in one click.
/// - Immersive writing mode: collapses shelf to prevent spoilers, guides the child at their own Spacebar pace through:
///   (1) Title (pinyin + voice readout, characters hidden) ->
///   (2) Author + Body (hidden with clear line/char count cues) ->
///   (3) Keyword-only clozed annotations (auto voice readout per keyword, Spacebar advances) ->
///   (4) Ready to grade (reuses OS desk photo workbench for strict AI grading, or manual side-by-side self-check).
@MainActor
struct NativeChineseRecitationStageView: View {
    @ObservedObject var controller: ChineseStudyController
    @Binding var categoryFilter: ChineseRecitationCategory?
    let brandGreen: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let paperBg = XiaoyaPalette.stagePaper
    private let warmPaper = XiaoyaPalette.warmPaper
    private let warmAmber = XiaoyaPalette.statusAmber
    private let coralRed = XiaoyaPalette.statusCoral
    private let textbookRed = Color(red: 0.76, green: 0.19, blue: 0.15)

    private var buttonContrast: XiaoyaAccentContrast {
        XiaoyaAccentContrast(brandGreen)
    }

    private var shouldHideShelf: Bool {
        controller.recitationMode == .fullWrite && controller.recitationPhase != .done
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if !shouldHideShelf {
                poetryShelfPane
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            if let item = controller.selectedRecitation {
                mainStageCard(for: item)
            } else {
                emptyLibraryCard
            }
        }
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: shouldHideShelf)
    }

    // MARK: - Left Poetry Shelf (Auto-hidden during writing & checking to prevent spoilers)

    private var poetryShelfPane: some View {
        let filteredItems = controller.recitationItems.filter { item in
            guard let cat = categoryFilter else { return true }
            return item.category == cat
        }
        let dueSet = Set(controller.dueRecitationIds)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("必背诗文")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("\(controller.recitationItems.count) 篇")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterChip(title: "全部", isSelected: categoryFilter == nil) {
                        categoryFilter = nil
                    }
                    ForEach(ChineseRecitationCategory.allCases, id: \.self) { cat in
                        filterChip(title: cat.displayName, isSelected: categoryFilter == cat) {
                            categoryFilter = cat
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(muted.opacity(0.45))
                    Text(controller.recitationItems.isEmpty ? "暂无诗文" : "该分类下暂无篇目")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(filteredItems) { item in
                            let isSelected = controller.selectedRecitation?.id == item.id
                            let isDoneToday = controller.completedRecitationTodayIds.contains(item.id)
                            let isDue = dueSet.contains(item.id) && !isDoneToday
                            let isMastered = item.status == "mastered"

                            Button {
                                controller.selectRecitation(id: item.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(alignment: .center, spacing: 6) {
                                        Text(item.title)
                                            .font(.custom("STKaiti", size: 17).weight(.bold))
                                            .foregroundStyle(isSelected ? buttonContrast.onPaper : ink)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if isDoneToday {
                                            compactBadge("今日已练", tint: brandGreen, textColor: buttonContrast.onPaper)
                                        } else if isDue {
                                            compactBadge("今日必背", tint: warmAmber, textColor: warmAmber)
                                        } else if isMastered {
                                            compactBadge("已掌握", tint: brandGreen, textColor: buttonContrast.onPaper)
                                        }
                                    }

                                    HStack(spacing: 6) {
                                        Text(item.category.displayName)
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(muted)
                                        if !item.author.isEmpty {
                                            Text("· \(item.author)")
                                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted.opacity(0.88))
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isSelected ? warmPaper : Color.white.opacity(0.92),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(isSelected ? brandGreen.opacity(0.65) : ink.opacity(0.08), lineWidth: isSelected ? 1.6 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .frame(width: 248)
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Main Morning-Paper Stage

    private func mainStageCard(for item: ChineseRecitationItem) -> some View {
        VStack(spacing: 14) {
            if controller.isImmersiveRecitationWriting {
                immersiveWriteHeader(for: item)
            } else {
                standardStageHeader(for: item)
            }

            Divider().opacity(0.45)

            switch controller.recitationPhase {
            case .study:
                if controller.recitationMode == .listen {
                    fullTextStudyBody(for: item)
                } else {
                    immersiveWriteBody(for: item)
                }
            case .check:
                recitationCheckBody(for: item)
            case .done:
                recitationDoneBody(for: item)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(brandGreen.opacity(0.16), lineWidth: 1.2))
        .shadow(color: ink.opacity(0.06), radius: 14, y: 5)
    }

    private func standardStageHeader(for item: ChineseRecitationItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.custom("STKaiti", size: 24).weight(.bold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    if !item.author.isEmpty {
                        Text(item.author)
                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
                let metaParts = [item.gradeTerm, item.unitTag, item.lessonTag].filter { !$0.isEmpty }
                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: " · "))
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(muted.opacity(0.9))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // Unified 2-segment switcher: 全文 / 默写
            HStack(spacing: 4) {
                ForEach(ChineseRecitationPracticeMode.allCases, id: \.self) { mode in
                    let isSelected = controller.recitationMode == mode
                    Button {
                        controller.setRecitationMode(mode)
                    } label: {
                        Label(mode.title, systemImage: mode.icon)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(isSelected ? buttonContrast.onFill : ink.opacity(0.76))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6.5)
                            .background(isSelected ? brandGreen : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
            .padding(3.5)
            .background(paperBg, in: Capsule())
            .overlay(Capsule().stroke(ink.opacity(0.10), lineWidth: 1))
        }
        .padding(.bottom, 2)
    }

    private func immersiveWriteHeader(for item: ChineseRecitationItem) -> some View {
        let activeAnns = controller.activeRecitationAnnotations(for: item)
        let hasAnns = !activeAnns.isEmpty
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let titleState = stepVisualState(stepIndex: 0)
        let bodyState = stepVisualState(stepIndex: 1)
        let annState = stepVisualState(stepIndex: 2)

        let annBadgeSuffix: String = {
            if case .annotation(let idx) = controller.recitationWriteStep, hasAnns {
                return " \(idx + 1)/\(activeAnns.count)"
            }
            return " (\(activeAnns.count))"
        }()

        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                progressStepPill(number: "1", title: "标题", state: titleState)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(muted.opacity(0.5))
                progressStepPill(number: "2", title: hasAuthor ? "作者与正文" : "正文", state: bodyState)
                if hasAnns {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(muted.opacity(0.5))
                    progressStepPill(number: "3", title: "字词注释\(annBadgeSuffix)", state: annState)
                }
            }

            Spacer(minLength: 8)

            if item.hasTextbookAnnotations && item.annotations.count > item.annotations.filter(\.isTextbook).count {
                annotationScopeSwitcher(for: item, compact: true)
            }
        }
        .padding(.bottom, 2)
    }

    private enum StepVisualState {
        case done, active, upcoming
    }

    private func stepVisualState(stepIndex: Int) -> StepVisualState {
        let currentIdx: Int = {
            switch controller.recitationWriteStep {
            case .title: return 0
            case .authorAndBody: return 1
            case .annotation: return 2
            case .readyToGrade: return 3
            }
        }()
        if stepIndex < currentIdx { return .done }
        if stepIndex == currentIdx { return .active }
        return .upcoming
    }

    private func progressStepPill(number: String, title: String, state: StepVisualState) -> some View {
        HStack(spacing: 6) {
            if state == .done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(buttonContrast.onPaper)
            } else {
                Text(number)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(state == .active ? buttonContrast.onFill : muted)
                    .frame(width: 20, height: 20)
                    .background(
                        state == .active ? brandGreen : ink.opacity(0.08),
                        in: Circle()
                    )
            }
            Text(title)
                .font(.system(size: 15, weight: state == .active ? .heavy : .semibold, design: .rounded))
                .foregroundStyle(state == .active ? ink : (state == .done ? buttonContrast.onPaper : muted))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            state == .active ? brandGreen.opacity(0.12) : (state == .done ? brandGreen.opacity(0.06) : paperBg),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(state == .active ? brandGreen.opacity(0.45) : ink.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - 1. Unified Full-Text Study Body

    private func fullTextStudyBody(for item: ChineseRecitationItem) -> some View {
        let isPoem = item.category == .poem
        let lineFontSize: CGFloat = isPoem ? 27 : 20
        let activeAnns = controller.activeRecitationAnnotations(for: item)
        let activeIndexSet = Set(activeAnns.map(\.originalIndex))

        return VStack(spacing: 12) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Tap-any-line poetic manuscript card
                    VStack(spacing: isPoem ? 12 : 10) {
                        ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                            let isSpeakingLine = controller.speakingRecitationLineIndex == idx
                            Button {
                                controller.speakRecitationLine(index: idx)
                            } label: {
                                HStack(spacing: 10) {
                                    if isPoem { Spacer(minLength: 0) }
                                    Text(line)
                                        .font(.custom("STKaiti", size: lineFontSize).weight(.bold))
                                        .foregroundStyle(isSpeakingLine ? buttonContrast.onPaper : ink)
                                        .multilineTextAlignment(isPoem ? .center : .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Image(systemName: isSpeakingLine ? "speaker.wave.3.fill" : "speaker.wave.2")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(isSpeakingLine ? buttonContrast.onPaper : muted.opacity(0.42))
                                    if isPoem { Spacer(minLength: 0) }
                                }
                                .frame(maxWidth: .infinity, alignment: isPoem ? .center : .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, isPoem ? 8 : 10)
                                .background(
                                    isSpeakingLine ? brandGreen.opacity(0.10) : warmPaper.opacity(0.75),
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(isSpeakingLine ? brandGreen.opacity(0.55) : ink.opacity(0.06), lineWidth: isSpeakingLine ? 1.4 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("点这一句单独听朗读")
                        }
                    }
                    .padding(16)
                    .background(warmPaper.opacity(0.42), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(warmAmber.opacity(0.16), lineWidth: 1))

                    // Warm-Paper Annotations & Plain-Chinese Translation Card
                    if !item.annotations.isEmpty || !item.translation.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Label("字词注释与白话译文", systemImage: "lightbulb.fill")
                                    .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(warmAmber)

                                if item.hasTextbookAnnotations {
                                    Text("红标为课本原注")
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(textbookRed)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(textbookRed.opacity(0.09), in: Capsule())
                                }

                                Spacer(minLength: 8)

                                if item.hasTextbookAnnotations && item.annotations.count > item.annotations.filter(\.isTextbook).count {
                                    annotationScopeSwitcher(for: item, compact: false)
                                }
                            }

                            if !item.annotations.isEmpty {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8)], alignment: .leading, spacing: 8) {
                                    ForEach(Array(item.annotations.enumerated()), id: \.offset) { idx, ann in
                                        let includedInDictation = activeIndexSet.contains(idx)
                                        HStack(alignment: .top, spacing: 6) {
                                            if ann.isTextbook {
                                                Text("课本")
                                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                                    .foregroundStyle(textbookRed)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1.5)
                                                    .background(textbookRed.opacity(0.11), in: Capsule())
                                                    .fixedSize()
                                            }
                                            Text("「\(ann.term)」")
                                                .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                                                .foregroundStyle(ann.isTextbook ? textbookRed : ink)
                                                .fixedSize()
                                            Text(ann.meaning)
                                                .font(.system(size: 15, weight: .medium, design: .rounded))
                                                .foregroundStyle(ann.isTextbook ? ink.opacity(0.9) : muted)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .opacity(includedInDictation ? 1.0 : 0.62)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(
                                                    ann.isTextbook ? textbookRed.opacity(0.32) : warmAmber.opacity(0.18),
                                                    lineWidth: ann.isTextbook ? 1.2 : 1.0
                                                )
                                        )
                                    }
                                }
                            }

                            if !item.translation.isEmpty {
                                Text(item.translation)
                                    .font(.system(size: 15, weight: .medium, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.88))
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(warmAmber.opacity(0.22), lineWidth: 1))
                    }
                }
            }

            // Full-Text Footer: One Primary CTA ("开始默写")
            HStack(spacing: 10) {
                Button {
                    controller.speakRecitationFull()
                } label: {
                    Label(
                        controller.isRecitationSpeaking ? "停止朗读" : "朗读全篇",
                        systemImage: controller.isRecitationSpeaking ? "stop.fill" : "speaker.wave.2"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: controller.isRecitationSpeaking, compact: true))

                Button {
                    Task { await controller.submitRecitationSession() }
                } label: {
                    Label(controller.isSubmittingRecitation ? "记录中…" : "仅听读打卡", systemImage: "checkmark.circle")
                }
                .disabled(controller.isSubmittingRecitation)
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Spacer()

                let annSummary = activeAnns.isEmpty ? "标题 + 正文" : "标题 + 正文 + \(activeAnns.count) 个注释"
                Button {
                    controller.startRecitationWrite()
                } label: {
                    Label("开始默写（\(annSummary)）", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
        }
    }

    private func annotationScopeSwitcher(for item: ChineseRecitationItem, compact: Bool) -> some View {
        let textbookCount = item.annotations.filter(\.isTextbook).count
        let totalCount = item.annotations.count
        return HStack(spacing: 4) {
            ForEach(ChineseRecitationAnnotationScope.allCases, id: \.self) { scope in
                let isSelected = controller.recitationAnnotationScope == scope
                let label = scope == .textbookOnly
                    ? (compact ? "课本原注 \(textbookCount)" : "默写仅课本原注 (\(textbookCount))")
                    : (compact ? "全部注释 \(totalCount)" : "全部注释 (\(totalCount))")
                Button {
                    controller.setRecitationAnnotationScope(scope)
                } label: {
                    Text(label)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(isSelected ? buttonContrast.onPaper : muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(isSelected ? brandGreen.opacity(0.13) : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.9), in: Capsule())
        .overlay(Capsule().stroke(ink.opacity(0.10), lineWidth: 1))
    }

    // MARK: - 2. Immersive Step-by-Step Writing Body (Spacebar Controlled)

    private func immersiveWriteBody(for item: ChineseRecitationItem) -> some View {
        let activeAnns = controller.activeRecitationAnnotations(for: item)

        return VStack(spacing: 14) {
            switch controller.recitationWriteStep {
            case .title:
                writeTitleStage(for: item)
            case .authorAndBody:
                writeAuthorAndBodyStage(for: item)
            case .annotation(let idx):
                writeAnnotationStage(for: item, activeAnnotations: activeAnns, activeIndex: idx)
            case .readyToGrade:
                writeReadyToGradeStage(for: item, activeAnnotations: activeAnns)
            }

            if controller.recitationWriteStep != .readyToGrade {
                immersiveWriteFooter(for: item, activeAnnotations: activeAnns)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func writeTitleStage(for item: ChineseRecitationItem) -> some View {
        let visibleChars = Array(item.dictationTitleBase.filter { !("，。！？；、：“”《》（）()·. ".contains($0)) })
        let charCount = max(1, visibleChars.count)
        let slotSize: CGFloat = charCount > 8 ? 44 : 56
        let pinyin = item.resolvedTitlePinyin

        return VStack(spacing: 18) {
            Spacer(minLength: 6)

            HStack(spacing: 8) {
                Image(systemName: controller.isRecitationPeeking ? "eye.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(controller.isRecitationPeeking ? warmAmber : buttonContrast.onPaper)
                Text(controller.isRecitationPeeking ? "偷看标题 3 秒（自动遮回）" : "请听朗读并看拼音，在纸上写出诗文标题")
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(controller.isRecitationPeeking ? warmAmber : muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background((controller.isRecitationPeeking ? warmAmber : brandGreen).opacity(0.09), in: Capsule())

            VStack(spacing: 20) {
                Text(pinyin.isEmpty ? "请听朗读写出标题" : pinyin)
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .tracking(1.2)

                // Clean character grid slots (no kanji leaked unless peeking)
                HStack(spacing: charCount > 8 ? 7 : 10) {
                    ForEach(0..<min(charCount, 12), id: \.self) { idx in
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white)
                                .frame(width: slotSize, height: slotSize)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(
                                            controller.isRecitationPeeking ? warmAmber.opacity(0.65) : brandGreen.opacity(0.32),
                                            style: StrokeStyle(lineWidth: 1.5, dash: controller.isRecitationPeeking ? [] : [5, 4])
                                        )
                                )
                            if controller.isRecitationPeeking, visibleChars.indices.contains(idx) {
                                Text(String(visibleChars[idx]))
                                    .font(.custom("STKaiti", size: charCount > 8 ? 24 : 30).weight(.bold))
                                    .foregroundStyle(ink)
                            }
                        }
                    }
                }

                Text("共 \(charCount) 个字 · 写完后按「空格」继续默写作者和正文")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted)

                Button {
                    controller.repeatCurrentRecitationPrompt()
                } label: {
                    Label(controller.isRecitationSpeaking ? "正在朗读标题…" : "再听一遍标题（R）", systemImage: controller.isRecitationSpeaking ? "waveform" : "speaker.wave.2.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: controller.isRecitationSpeaking, compact: true))
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 32)
            .frame(maxWidth: 700)
            .background(warmPaper.opacity(0.85), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(brandGreen.opacity(0.20), lineWidth: 1.2))

            Spacer(minLength: 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func writeAuthorAndBodyStage(for item: ChineseRecitationItem) -> some View {
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isPoem = item.category == .poem
        let peekFontSize: CGFloat = isPoem ? 24 : 18

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: controller.isRecitationPeeking ? "eye.fill" : "doc.text.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(controller.isRecitationPeeking ? warmAmber : buttonContrast.onPaper)
                Text(controller.isRecitationPeeking
                     ? "正在偷看作者与正文（3 秒后自动遮回）"
                     : (hasAuthor ? "请在纸上写出朝代、作者和全部 \(item.bodyLines.count) 句正文，写完按「空格」" : "请在纸上写出全部 \(item.bodyLines.count) 句正文，写完按「空格」"))
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(controller.isRecitationPeeking ? warmAmber : muted)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background((controller.isRecitationPeeking ? warmAmber : brandGreen).opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    if hasAuthor {
                        HStack(spacing: 12) {
                            Text("作者")
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(buttonContrast.onPaper)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(brandGreen.opacity(0.11), in: Capsule())

                            if controller.isRecitationPeeking {
                                Text(item.author)
                                    .font(.custom("STKaiti", size: 22).weight(.bold))
                                    .foregroundStyle(ink)
                            } else {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("朝代与作者姓名（已隐藏）· 请写在标题下方")
                                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(muted)
                                    Rectangle()
                                        .fill(ink.opacity(0.15))
                                        .frame(height: 1.2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(warmPaper.opacity(0.9), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(controller.isRecitationPeeking ? warmAmber.opacity(0.45) : brandGreen.opacity(0.22), lineWidth: 1.1)
                        )
                    }

                    ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                        let charCount = line.filter { !("，。！？；、：“”《》（）() ".contains($0)) }.count
                        HStack(spacing: 12) {
                            Text("第 \(idx + 1) 句")
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(muted)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(paperBg, in: Capsule())

                            if controller.isRecitationPeeking {
                                Text(line)
                                    .font(.custom("STKaiti", size: peekFontSize).weight(.bold))
                                    .foregroundStyle(ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("共 \(charCount) 个字 · 正文已隐藏，请在纸上默写")
                                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(muted.opacity(0.9))
                                    Rectangle()
                                        .fill(ink.opacity(0.14))
                                        .frame(height: 1.2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(warmPaper.opacity(0.76), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(controller.isRecitationPeeking ? warmAmber.opacity(0.45) : ink.opacity(0.09), lineWidth: 1)
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func writeAnnotationStage(
        for item: ChineseRecitationItem,
        activeAnnotations: [ChineseRecitationAnnotationEntry],
        activeIndex: Int
    ) -> some View {
        let safeIndex = min(max(0, activeIndex), max(0, activeAnnotations.count - 1))
        let current = activeAnnotations.indices.contains(safeIndex) ? activeAnnotations[safeIndex] : nil

        return VStack(spacing: 14) {
            if let current {
                // Focused current keyword card
                VStack(spacing: 14) {
                    HStack(spacing: 8) {
                        Text("第 \(safeIndex + 1) / \(activeAnnotations.count) 个注释")
                            .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(buttonContrast.onPaper)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4)
                            .background(brandGreen.opacity(0.12), in: Capsule())

                        if current.annotation.isTextbook {
                            Text("课本原注")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(textbookRed)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(textbookRed.opacity(0.10), in: Capsule())
                        }

                        Spacer()

                        Button {
                            controller.repeatCurrentRecitationPrompt()
                        } label: {
                            Label(controller.isRecitationSpeaking ? "播报中…" : "播报关键词（R）", systemImage: controller.isRecitationSpeaking ? "waveform" : "speaker.wave.2.fill")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: controller.isRecitationSpeaking, compact: true))
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("「\(current.annotation.term)」")
                            .font(.custom("STKaiti", size: 32).weight(.bold))
                            .foregroundStyle(ink)
                            .fixedSize()

                        Text("：")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)

                        if controller.isRecitationPeeking {
                            Text(current.annotation.meaning)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(warmAmber)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("请在纸上写出这个词的意思（写完按空格）")
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(muted)
                                Rectangle()
                                    .fill(brandGreen.opacity(0.45))
                                    .frame(height: 2)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                }
                .padding(20)
                .background(warmPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(controller.isRecitationPeeking ? warmAmber.opacity(0.55) : brandGreen.opacity(0.42), lineWidth: 1.6)
                )
            }

            // Full keyword-only clozed grid (terms visible, meanings blanked)
            VStack(alignment: .leading, spacing: 8) {
                Text("本篇待默注释一览（点任意词可重听或跳转）")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                            ForEach(Array(activeAnnotations.enumerated()), id: \.element.id) { idx, entry in
                                let isCurrent = idx == safeIndex
                                let isDone = idx < safeIndex

                                Button {
                                    controller.jumpToRecitationAnnotation(activeIndex: idx)
                                } label: {
                                    HStack(spacing: 10) {
                                        if isDone {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundStyle(buttonContrast.onPaper)
                                        } else {
                                            Text("\(idx + 1)")
                                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                                .foregroundStyle(isCurrent ? buttonContrast.onFill : muted)
                                                .frame(width: 24, height: 24)
                                                .background(isCurrent ? brandGreen : paperBg, in: Circle())
                                        }

                                        Text(entry.annotation.term)
                                            .font(.custom("STKaiti", size: 21).weight(.bold))
                                            .foregroundStyle(ink)
                                            .fixedSize()

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(isDone ? "已写" : "＿＿＿＿＿＿")
                                                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                                .foregroundStyle(isDone ? buttonContrast.onPaper : muted.opacity(0.65))
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 0)

                                        Image(systemName: "speaker.wave.2")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(isCurrent ? buttonContrast.onPaper : muted.opacity(0.45))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        isCurrent ? brandGreen.opacity(0.08) : Color.white,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(
                                                isCurrent ? brandGreen.opacity(0.65) : (isDone ? brandGreen.opacity(0.24) : ink.opacity(0.09)),
                                                lineWidth: isCurrent ? 1.6 : 1
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .id(entry.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: safeIndex) { _, newIdx in
                        if activeAnnotations.indices.contains(newIdx) {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                scrollProxy.scrollTo(activeAnnotations[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    private func writeReadyToGradeStage(
        for item: ChineseRecitationItem,
        activeAnnotations: [ChineseRecitationAnnotationEntry]
    ) -> some View {
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 18) {
            Spacer(minLength: 8)

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(buttonContrast.onPaper)
                .frame(width: 52, height: 52)
                .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text("整篇默写完成，准备对答案！")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            HStack(spacing: 10) {
                compactBadge("标题 1 项", tint: brandGreen, textColor: buttonContrast.onPaper)
                if hasAuthor {
                    compactBadge("作者 1 项", tint: brandGreen, textColor: buttonContrast.onPaper)
                }
                compactBadge("正文 \(item.bodyLines.count) 句", tint: brandGreen, textColor: buttonContrast.onPaper)
                if !activeAnnotations.isEmpty {
                    compactBadge("注释 \(activeAnnotations.count) 词", tint: brandGreen, textColor: buttonContrast.onPaper)
                }
            }

            Text("用书桌摄像头或手机拍照，小芽会严格核对标题、作者、正文和注释的错别字；也可以直接对照原文手动打勾。")
                .font(.system(size: 15.5, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)

            HStack(spacing: 12) {
                Button {
                    controller.retreatRecitationWriteStep()
                } label: {
                    Label("返回上一步", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Button {
                    controller.startRecitationSelfCheck(preserveExistingMarks: false)
                } label: {
                    Label("手动对答案", systemImage: "checklist")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Button {
                    controller.openRecitationPhotoGrading()
                } label: {
                    Label("拍照 AI 批改（空格）", systemImage: "camera.viewfinder")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
            .padding(.top, 4)

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func immersiveWriteFooter(
        for item: ChineseRecitationItem,
        activeAnnotations: [ChineseRecitationAnnotationEntry]
    ) -> some View {
        let nextTitle: String = {
            switch controller.recitationWriteStep {
            case .title:
                let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return hasAuthor ? "写好标题，去写作者和正文（空格）" : "写好标题，去写正文（空格）"
            case .authorAndBody:
                return activeAnnotations.isEmpty ? "写完了，去拍照批改（空格）" : "写好正文，去默写注释（空格）"
            case .annotation(let idx):
                return idx + 1 < activeAnnotations.count ? "写好了，下一个注释（空格）" : "默写完毕，去拍照批改（空格）"
            case .readyToGrade:
                return "拍照 AI 批改（空格）"
            }
        }()

        return HStack(spacing: 10) {
            if controller.recitationWriteStep != .title {
                Button {
                    controller.retreatRecitationWriteStep()
                } label: {
                    Label("上一步", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
            }

            Button {
                controller.repeatCurrentRecitationPrompt()
            } label: {
                Label(controller.isRecitationSpeaking ? "播报中…" : "重听（R）", systemImage: "speaker.wave.2")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, emphasized: controller.isRecitationSpeaking, compact: true))

            Button {
                controller.peekRecitationForThreeSeconds()
            } label: {
                Label(controller.isRecitationPeeking ? "立即遮回" : "偷看 3 秒（V）", systemImage: controller.isRecitationPeeking ? "eye.slash" : "eye")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

            Spacer()

            Button {
                controller.advanceRecitationWriteStep()
            } label: {
                Label(nextTitle, systemImage: "arrow.right.circle.fill")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
        }
    }

    // MARK: - 3. Unified 4-Section Check & AI Review Body

    private func recitationCheckBody(for item: ChineseRecitationItem) -> some View {
        let hasAuthor = !item.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeAnns = controller.activeRecitationAnnotations(for: item)
        let total = controller.totalRecitationCheckItemCount
        let checked = total - controller.unmarkedRecitationItemCount
        let allChecked = controller.allRecitationItemsMarked

        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.aiRecitationGrade != nil ? "核对 AI 批改结果（支持手动微调）" : "对照原诗与标准注释逐项核对")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Text("标题、作者、正文逐句及注释（意思对且无错别字）均需诚实核对")
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                Spacer()

                Button {
                    controller.openRecitationPhotoGrading()
                } label: {
                    Label(controller.aiRecitationGrade == nil ? "拍照 AI 批改" : "重新拍照批改", systemImage: "camera.viewfinder")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                if !allChecked {
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                            controller.markAllUncheckedRecitationCorrect()
                        }
                    } label: {
                        Label("其余全标对", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))
                }

                compactBadge(
                    allChecked ? "已核对 \(total)/\(total)" : "已核对 \(checked)/\(total)",
                    tint: allChecked ? brandGreen : warmAmber,
                    textColor: allChecked ? buttonContrast.onPaper : warmAmber
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(paperBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Section 1: Title & Author
                    checkSectionHeader("标题与作者")
                    VStack(spacing: 8) {
                        checkRowCard(
                            badge: "标题",
                            primaryText: item.title,
                            secondaryText: item.resolvedTitlePinyin,
                            useKaiti: true,
                            mark: controller.recitationTitleMark,
                            aiItem: controller.aiRecitationGradeItem(id: "title"),
                            onSpeak: { controller.speakRecitationPromptText(item.title) },
                            onMark: { controller.setRecitationTitleMark($0) }
                        )
                        if hasAuthor {
                            checkRowCard(
                                badge: "作者",
                                primaryText: item.author,
                                secondaryText: "",
                                useKaiti: true,
                                mark: controller.recitationAuthorMark,
                                aiItem: controller.aiRecitationGradeItem(id: "author"),
                                onSpeak: { controller.speakRecitationPromptText(item.author) },
                                onMark: { controller.setRecitationAuthorMark($0) }
                            )
                        }
                    }

                    // Section 2: Body Lines
                    checkSectionHeader("正文（共 \(item.bodyLines.count) 句）")
                    VStack(spacing: 8) {
                        ForEach(Array(item.bodyLines.enumerated()), id: \.offset) { idx, line in
                            checkRowCard(
                                badge: "第\(idx + 1)句",
                                primaryText: line,
                                secondaryText: "",
                                useKaiti: true,
                                mark: controller.recitationLineMarks[idx],
                                aiItem: controller.aiRecitationGradeItem(id: "line_\(idx)"),
                                onSpeak: { controller.speakRecitationLine(index: idx) },
                                onMark: { controller.setRecitationLineMark(index: idx, isCorrect: $0) }
                            )
                        }
                    }

                    // Section 3: Annotations
                    if !activeAnns.isEmpty {
                        checkSectionHeader("字词注释（共 \(activeAnns.count) 词 · 意思对且无错别字算对）")
                        VStack(spacing: 8) {
                            ForEach(activeAnns) { entry in
                                checkRowCard(
                                    badge: entry.annotation.isTextbook ? "课本" : "注释",
                                    primaryText: "「\(entry.annotation.term)」：\(entry.annotation.meaning)",
                                    secondaryText: "",
                                    useKaiti: false,
                                    mark: controller.recitationAnnotationMarks[entry.originalIndex],
                                    aiItem: controller.aiRecitationGradeItem(id: "ann_\(entry.originalIndex)"),
                                    onSpeak: { controller.speakRecitationPromptText("\(entry.annotation.term)，\(entry.annotation.meaning)") },
                                    onMark: { controller.setRecitationAnnotationMark(originalIndex: entry.originalIndex, isCorrect: $0) }
                                )
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 10) {
                Button {
                    controller.recitationPhase = .study
                } label: {
                    Label("返回默写", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Spacer()

                if !allChecked {
                    Text("还有 \(controller.unmarkedRecitationItemCount) 项待核对")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(warmAmber)
                }

                Button {
                    Task { await controller.submitRecitationSession() }
                } label: {
                    Label(controller.isSubmittingRecitation ? "提交中…" : "交卷领小芽能量", systemImage: "sparkles")
                }
                .disabled(!allChecked || controller.isSubmittingRecitation)
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
        }
    }

    private func checkSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(ink)
            .padding(.top, 2)
    }

    private func checkRowCard(
        badge: String,
        primaryText: String,
        secondaryText: String,
        useKaiti: Bool,
        mark: Bool?,
        aiItem: ChineseRecitationAIGradeItem?,
        onSpeak: @escaping () -> Void,
        onMark: @escaping (Bool) -> Void
    ) -> some View {
        let isRight = mark == true
        let isWrong = mark == false

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Text(badge)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(isWrong ? coralRed : (isRight ? buttonContrast.onPaper : muted))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        (isWrong ? coralRed : (isRight ? brandGreen : ink)).opacity(0.10),
                        in: Capsule()
                    )
                    .fixedSize()

                VStack(alignment: .leading, spacing: 2) {
                    Text(primaryText)
                        .font(useKaiti ? .custom("STKaiti", size: 21).weight(.bold) : .system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !secondaryText.isEmpty {
                        Text(secondaryText)
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onSpeak) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(muted)
                        .frame(width: 28, height: 28)
                        .background(paperBg, in: Circle())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("听读音")

                HStack(spacing: 6) {
                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                            onMark(true)
                        }
                    } label: {
                        Label("对了", systemImage: "checkmark")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(isRight ? buttonContrast.onFill : buttonContrast.onPaper)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(isRight ? brandGreen : brandGreen.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()

                    Button {
                        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion)) {
                            onMark(false)
                        }
                    } label: {
                        Label("错了", systemImage: "xmark")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(isWrong ? .white : coralRed)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(isWrong ? coralRed : coralRed.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            if let aiItem {
                HStack(spacing: 10) {
                    Text("AI 识别手写：\(XiaoyaTextSanitizer.clean(aiItem.recognizedText.isEmpty ? "未写" : aiItem.recognizedText))")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(aiItem.isWrong ? coralRed : muted)
                    if !aiItem.reason.isEmpty {
                        Text("· \(XiaoyaTextSanitizer.clean(aiItem.reason))")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(coralRed.opacity(0.9))
                    }
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            isWrong ? coralRed.opacity(0.05) : (isRight ? brandGreen.opacity(0.05) : Color.white),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(
                    isWrong ? coralRed.opacity(0.58) : (isRight ? brandGreen.opacity(0.52) : ink.opacity(0.10)),
                    lineWidth: (isWrong || isRight) ? 1.5 : 1
                )
        )
    }

    // MARK: - 4. Completion & Mistake Review Body

    private func recitationDoneBody(for item: ChineseRecitationItem) -> some View {
        let summary = controller.lastRecitationSummary
        let total = summary?.totalItems ?? item.bodyLines.count
        let correct = summary?.correctItems ?? total
        let hasMiss = summary?.hasAnyMiss ?? false

        return VStack(spacing: 16) {
            Spacer(minLength: 4)

            Image(systemName: hasMiss ? "leaf.fill" : "rosette")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(hasMiss ? warmAmber : buttonContrast.onPaper)
                .frame(width: 52, height: 52)
                .background((hasMiss ? warmAmber : brandGreen).opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(hasMiss ? "《\(item.title)》默写打卡完成！" : "《\(item.title)》全部过关！")
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            HStack(spacing: 10) {
                compactBadge(
                    "正确 \(correct) / \(total) 项",
                    tint: hasMiss ? warmAmber : brandGreen,
                    textColor: hasMiss ? warmAmber : buttonContrast.onPaper
                )
                if let msg = summary?.rewardMessage, !msg.isEmpty {
                    compactBadge(XiaoyaTextSanitizer.clean(msg), tint: brandGreen, textColor: buttonContrast.onPaper)
                }
            }

            if let summary, summary.hasAnyMiss {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("这些地方明天会安排再复习，趁热再看一眼：")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(coralRed)

                        if summary.missedTitle {
                            Text("· 标题：\(item.title)（\(item.resolvedTitlePinyin)）")
                                .font(.custom("STKaiti", size: 19).weight(.bold))
                                .foregroundStyle(ink)
                        }
                        if summary.missedAuthor && !item.author.isEmpty {
                            Text("· 作者：\(item.author)")
                                .font(.custom("STKaiti", size: 19).weight(.bold))
                                .foregroundStyle(ink)
                        }
                        ForEach(summary.missedIndices, id: \.self) { idx in
                            if item.bodyLines.indices.contains(idx) {
                                Text("· 第 \(idx + 1) 句：\(item.bodyLines[idx])")
                                    .font(.custom("STKaiti", size: 19).weight(.bold))
                                    .foregroundStyle(ink)
                            }
                        }
                        ForEach(summary.missedAnnotationIndices, id: \.self) { idx in
                            if item.annotations.indices.contains(idx) {
                                let ann = item.annotations[idx]
                                Text("· 注释「\(ann.term)」：\(ann.meaning)")
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: 580, alignment: .leading)
                }
                .frame(maxHeight: 210)
                .background(coralRed.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(coralRed.opacity(0.24), lineWidth: 1))
            }

            HStack(spacing: 12) {
                Button {
                    controller.setRecitationMode(.listen)
                } label: {
                    Label("回到全文", systemImage: "book.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Button {
                    controller.startRecitationWrite()
                } label: {
                    Label("再默一遍", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandGreen, compact: true))

                Button {
                    controller.moveToNextDueRecitation()
                } label: {
                    Label("继续练下一篇", systemImage: "arrow.right.circle.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
            .padding(.top, 4)

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Empty State & Helpers

    private var emptyLibraryCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "text.book.closed.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(buttonContrast.onPaper)
                .frame(width: 52, height: 52)
                .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text("诗文库还是空的")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)
            Text("请爸爸妈妈在家庭后台「小芽语文 → 诗文库」中一键导入必背诗文，刷新就能马上听读和默写啦！")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(isSelected ? buttonContrast.onPaper : muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
        }
        .buttonStyle(XiaoyaChipButtonStyle(accent: brandGreen, isSelected: isSelected, shape: Capsule()))
    }

    private func compactBadge(_ text: String, tint: Color, textColor: Color) -> some View {
        Text(text)
            .font(.system(size: 13.5, weight: .bold, design: .rounded))
            .foregroundStyle(textColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(tint.opacity(0.12), in: Capsule())
    }
}
