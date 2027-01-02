import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform
import XiaoyaUI

struct EnglishWordCardView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    @State private var isShowingAddWordSheet = false
    @State private var addWordOverrideBookCode: String? = nil
    @State private var isShowingWordbookEditor = false
    @State private var editingWordbookTarget: EnglishWordbookSummary? = nil
    @State private var isShowingCategoryManager = false

    private var visibleCatalogWords: [EnglishWordItem] {
        var list = controller.catalogWords
        switch controller.masteryLevelFilter {
        case "four_skills":
            list = list.filter { !$0.isThreeSkills }
        case "three_skills":
            list = list.filter { $0.isThreeSkills }
        default:
            break
        }
        if controller.customOnlyFilter {
            list = list.filter { $0.isCustomAdded == true || $0.sourceType == "custom" }
        }
        return list
    }

    private func orderedSelectedWordIds() -> [String] {
        let visibleOrdered = visibleCatalogWords.map(\.selectionID).filter { controller.selectedWordIdsForFirstLearn.contains($0) }
        let visibleSet = Set(visibleOrdered)
        let extraOrdered = controller.selectedWordIdsForFirstLearn.filter { !visibleSet.contains($0) }.sorted()
        return visibleOrdered + extraOrdered
    }

    var body: some View {
        Group {
            if controller.isShowingFullBookshelf {
                EnglishWordbookFullShelfView(
                    controller: controller,
                    accent: accent,
                    onCloseShelf: { controller.isShowingFullBookshelf = false },
                    onCreateBook: {
                        editingWordbookTarget = nil
                        isShowingWordbookEditor = true
                    },
                    onEditBook: { wb in
                        editingWordbookTarget = wb
                        isShowingWordbookEditor = true
                    },
                    onManageCategories: { isShowingCategoryManager = true },
                    onAddWordsToBook: { wb in
                        controller.selectCatalog("BOOK:\(wb.id)")
                        addWordOverrideBookCode = wb.code
                        controller.isShowingFullBookshelf = false
                        isShowingAddWordSheet = true
                    }
                )
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    EnglishWordbookShelfStrip(
                        controller: controller,
                        accent: accent,
                        onOpenFullShelf: { controller.isShowingFullBookshelf = true },
                        onCreateBook: {
                            editingWordbookTarget = nil
                            isShowingWordbookEditor = true
                        }
                    )
                    activeBookActionBar
                    unitAndSearchBar

                    HStack(alignment: .top, spacing: 18) {
                        wordListColumn
                            .frame(maxWidth: .infinity, alignment: .leading)

                        detailCardColumn
                            .frame(width: 416, alignment: .leading)
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingAddWordSheet, onDismiss: { addWordOverrideBookCode = nil }) {
            EnglishAddWordSheet(
                controller: controller,
                accent: accent,
                initialBookCode: addWordOverrideBookCode ?? controller.activeWordbook?.code ?? (controller.visibleWordbooks.first?.code ?? controller.wordbooks.first?.code ?? ""),
                initialUnitTag: controller.selectedUnitTag
            )
        }
        .sheet(isPresented: $isShowingWordbookEditor) {
            EnglishWordbookEditorSheet(
                controller: controller,
                accent: accent,
                editingBook: editingWordbookTarget,
                onCreatedAndAddWords: { created in
                    addWordOverrideBookCode = created.code
                    controller.isShowingFullBookshelf = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        isShowingAddWordSheet = true
                    }
                }
            )
        }
        .sheet(isPresented: $isShowingCategoryManager) {
            EnglishWordbookCategoryManagerSheet(
                controller: controller,
                accent: accent
            )
        }
        .onAppear {
            if controller.catalogWords.isEmpty && !controller.isLoadingCatalog {
                Task { await controller.loadCatalogEntries(resetOffset: false) }
            }
            if let word = controller.selectedWord {
                controller.loadImageIfNeeded(for: word)
            }
        }
    }

    // MARK: - Active Book Identity & Quick Dictation Actions

    private var activeBookActionBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(currentCatalogHeading)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .lineLimit(1)
                if let wb = controller.activeWordbook {
                    Text(wb.effectiveCategoryName)
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    Button {
                        editingWordbookTarget = wb
                        isShowingWordbookEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .help("编辑当前词书（置顶 / 隐藏 / 分类）")
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if let wb = controller.activeWordbook {
                    Menu {
                        Button("单词自检") { startTrainingFromCatalog(wb: wb, kind: .selfCheck) }
                        Button("单词速听") { startTrainingFromCatalog(wb: wb, kind: .speedListen) }
                        Divider()
                        Button("英文选义") { startTrainingFromCatalog(wb: wb, kind: .enToZh) }
                        Button("中文选词") { startTrainingFromCatalog(wb: wb, kind: .zhToEn) }
                        Button("听音选义") { startTrainingFromCatalog(wb: wb, kind: .listenToZh) }
                        Button("听音选词") { startTrainingFromCatalog(wb: wb, kind: .listenToEn) }
                        Button("单词拼写") { startTrainingFromCatalog(wb: wb, kind: .spellFull) }
                        Button("组合拼写") { startTrainingFromCatalog(wb: wb, kind: .spellChunks) }
                        Divider()
                        Button("连击闯关") { startChallengeFromCatalog(wb: wb) }
                    } label: {
                        Label(controller.selectedUnitTag.isEmpty ? "练本书" : "练本单元", systemImage: "play.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(XiaoyaPalette.cardSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1))
                    .disabled(controller.catalogTotal == 0)
                }

                Button {
                    controller.openPhotoWordExtractWorkbench()
                } label: {
                    Label("拍照识词", systemImage: "camera.viewfinder")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                if controller.selectedCatalogKey == "WRONG" {
                    Button {
                        controller.screen = .mistakes
                    } label: {
                        Label("管理错题本", systemImage: "checklist")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                } else {
                    Button {
                        addWordOverrideBookCode = controller.activeWordbook?.code
                        isShowingAddWordSheet = true
                    } label: {
                        Label("添加词汇", systemImage: "plus")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }

                Button {
                    launchCurrentCatalogDictation(randomLimit: 10)
                } label: {
                    Text("随机抽 10 词默")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .disabled(controller.catalogTotal == 0)

                Button {
                    launchCurrentCatalogDictation(randomLimit: nil)
                } label: {
                    Label(controller.selectedUnitTag.isEmpty ? "默写当前范围" : "默写本单元", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                .disabled(controller.catalogTotal == 0)
            }
        }
    }

    // MARK: - Unit Chips & Search

    private var unitAndSearchBar: some View {
        HStack(spacing: 12) {
            if let wb = controller.activeWordbook, let units = wb.units, !units.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        unitChip(tag: "", label: "全部 (\(wb.wordCount))")
                        ForEach(units) { u in
                            unitChip(tag: u.unitTag, label: "\(u.unitTag) (\(u.count))")
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text(currentCatalogHeading)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
            }

            HStack(spacing: 4) {
                ForEach([("all", "全部"), ("four_skills", "四会"), ("three_skills", "三会")], id: \.0) { code, label in
                    let active = controller.masteryLevelFilter == code
                    Button {
                        controller.masteryLevelFilter = code
                        Task { await controller.loadCatalogEntries(resetOffset: true) }
                    } label: {
                        Text(label)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                            .background(active ? accent.opacity(0.13) : XiaoyaPalette.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(WordbankHoverButtonStyle())
                }

                let customActive = controller.customOnlyFilter
                Button {
                    controller.customOnlyFilter.toggle()
                    Task { await controller.loadCatalogEntries(resetOffset: true) }
                } label: {
                    let countSuffix = controller.catalogCustomCount > 0 ? " (\(controller.catalogCustomCount))" : ""
                    Text("自加\(countSuffix)")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: customActive ? .semibold : .medium))
                        .monospacedDigit()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(customActive ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                        .background(customActive ? accent.opacity(0.15) : XiaoyaPalette.subtleSurface, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(customActive ? accent.opacity(0.45) : .clear, lineWidth: 1)
                        )
                }
                .buttonStyle(WordbankHoverButtonStyle())
                .help("仅筛选手动或拍照自加的词汇")
            }

            HStack(spacing: 6) {
                TextField("搜索英文或中文", text: $controller.wordbankSearch)
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .frame(width: 184)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
                    )
                    .onSubmit {
                        controller.searchWordbank()
                    }
                Button("搜索") {
                    controller.searchWordbank()
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
    }

    private func unitChip(tag: String, label: String) -> some View {
        let active = controller.selectedUnitTag == tag
        return Button {
            controller.selectUnit(tag)
        } label: {
            Text(label)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                .background(active ? accent.opacity(0.13) : XiaoyaPalette.subtleSurface, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(active ? accent.opacity(0.4) : .clear, lineWidth: 1)
                )
        }
        .buttonStyle(WordbankHoverButtonStyle())
    }

    // MARK: - Left Column: Full Word List

    private var wordListColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(currentCatalogHeading)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Text("共 \(controller.catalogTotal) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .monospacedDigit()
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Button {
                    controller.isMultiSelectingWords.toggle()
                    if !controller.isMultiSelectingWords {
                        controller.selectedWordIdsForFirstLearn.removeAll()
                    }
                } label: {
                    Label(
                        controller.isMultiSelectingWords ? "取消多选" : "选词开练",
                        systemImage: controller.isMultiSelectingWords ? "xmark" : "checklist"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: controller.isMultiSelectingWords, compact: true))
                .disabled(visibleCatalogWords.isEmpty)
            }
            .padding(.bottom, 10)

            if controller.isMultiSelectingWords {
                let pickedCount = controller.selectedWordIdsForFirstLearn.count
                HStack(spacing: 8) {
                    Text("已选 \(pickedCount) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    Button("全选本页") {
                        for w in visibleCatalogWords {
                            controller.selectedWordIdsForFirstLearn.insert(w.selectionID)
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    if pickedCount > 0 {
                        Button("清空") {
                            controller.selectedWordIdsForFirstLearn.removeAll()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    Spacer()
                    Button(controller.isStartingFirstLearn ? "生成中…" : "仅默写(\(pickedCount)词)") {
                        let orderedIds = orderedSelectedWordIds()
                        Task {
                            _ = await controller.startFirstLearn(
                                wordIds: orderedIds,
                                title: "\(currentCatalogHeading) 首次默写",
                                mode: "dictation_only"
                            )
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(pickedCount == 0 || controller.isStartingFirstLearn)

                    Button(controller.isStartingFirstLearn ? "生成中…" : "加入今日学习(\(pickedCount)词)") {
                        let orderedIds = orderedSelectedWordIds()
                        Task {
                            _ = await controller.startFirstLearn(
                                wordIds: orderedIds,
                                title: "\(currentCatalogHeading) 首次学习",
                                mode: "full_4step"
                            )
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    .disabled(pickedCount == 0 || controller.isStartingFirstLearn)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text("重新加入的词会从头练习，未勾选的词保留进度。")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }

            XiaoyaHairlineDivider()

            if controller.isLoadingCatalog {
                Text("正在加载词库…")
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
            } else if visibleCatalogWords.isEmpty {
                VStack(spacing: 8) {
                    Text("当前范围暂无单词")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("可以切换上方教材词书、调整四会/三会筛选，或点击「添加词汇」补充生词。")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(visibleCatalogWords) { item in
                        wordListRow(item)
                        XiaoyaHairlineDivider()
                    }
                }
            }

            if controller.catalogTotal > controller.catalogPageSize {
                let pageNum = controller.catalogOffset / controller.catalogPageSize + 1
                let pageTotal = max(1, (controller.catalogTotal + controller.catalogPageSize - 1) / controller.catalogPageSize)
                HStack {
                    Text("第 \(pageNum) / \(pageTotal) 页")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    Button("上一页") {
                        controller.pageCatalog(delta: -1)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.catalogOffset <= 0)

                    Button("下一页") {
                        controller.pageCatalog(delta: 1)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.catalogOffset + controller.catalogPageSize >= controller.catalogTotal)
                }
                .padding(.top, 12)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }

    private func wordListRow(_ item: EnglishWordItem) -> some View {
        let isSelected = item.id == controller.selectedWord?.id
        let dotColor: Color = item.status == "wrong"
            ? XiaoyaPalette.statusCoral
            : item.status == "learning"
                ? XiaoyaPalette.statusAmber
                : item.status == "mastered" ? accent : XiaoyaPalette.tertiaryInk

        return HStack(spacing: 10) {
            if controller.isMultiSelectingWords {
                let checked = controller.selectedWordIdsForFirstLearn.contains(item.selectionID)
                Button {
                    if checked {
                        controller.selectedWordIdsForFirstLearn.remove(item.selectionID)
                    } else {
                        controller.selectedWordIdsForFirstLearn.insert(item.selectionID)
                    }
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(checked ? accent : XiaoyaPalette.tertiaryInk)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }

            Button {
                controller.selectWord(item)
                controller.speakWord(item.word)
            } label: {
                Image(systemName: "speaker.wave.2")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    .frame(width: 32, height: 32)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(WordbankHoverButtonStyle())
            .help("播放美音")

            Button {
                controller.selectWord(item)
                if controller.isMultiSelectingWords {
                    if controller.selectedWordIdsForFirstLearn.contains(item.selectionID) {
                        controller.selectedWordIdsForFirstLearn.remove(item.selectionID)
                    } else {
                        controller.selectedWordIdsForFirstLearn.insert(item.selectionID)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            EnglishWordWithSyllablesView(
                                word: item.word,
                                chunks: item.displayChunks,
                                accent: accent,
                                wordFontSize: XiaoyaType.body,
                                syllableSize: .mini
                            )
                            if !item.phoneticUs.isEmpty {
                                Text(item.phoneticUs)
                                    .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    .lineLimit(1)
                            }
                            if item.isCustomAdded == true {
                                Text("自加")
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(accent.opacity(0.11), in: Capsule())
                            }
                        }
                        Text("\(item.primaryPos)\(item.primaryPos.isEmpty ? "" : " ")\(item.zhSummary)")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(WordbankHoverButtonStyle())

            HStack(spacing: 6) {
                Button {
                    Task { await controller.toggleWordMasteryLevel(item) }
                } label: {
                    Text(item.isThreeSkills ? "三会" : "四会")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(item.isThreeSkills ? XiaoyaPalette.statusAmber : XiaoyaAccentContrast(accent).onPaper)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            (item.isThreeSkills ? XiaoyaPalette.statusAmber : accent).opacity(0.12),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("点击切换四会（听写拼）与三会（听读认）")

                if let sched = controller.resolvedSchedule(for: item) {
                    let todayStr = controller.englishCalendar?.today ?? controller.snapshot?.day ?? ""
                    let md = sched.day == todayStr ? "今天" : String(sched.day.dropFirst(5))
                    let bucketPrefix: String = {
                        switch sched.bucket {
                        case "pinned": return "指定"
                        case "wrong": return "错词"
                        case "new": return "新学"
                        case "review": return "复习"
                        case "missed_slot": return "逾期"
                        default: return ""
                        }
                    }()
                    let isAlert = sched.isOverdue || sched.bucket == "wrong" || sched.bucket == "missed_slot"
                    Text(bucketPrefix.isEmpty ? md : "\(bucketPrefix) \(md)")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isAlert ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            (isAlert ? XiaoyaPalette.statusCoral : XiaoyaPalette.tertiaryInk).opacity(0.10),
                            in: Capsule()
                        )
                        .help(sched.reason.isEmpty ? sched.day : "\(sched.day) · \(sched.reason)")
                }

                HStack(spacing: 5) {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                    let statText: String = {
                        if item.isThreeSkills {
                            let rc = item.recognitionCount ?? 0
                            return rc > 0 ? "\(item.statusLabel) · 认\(rc)" : item.statusLabel
                        }
                        return item.dictationCount > 0 ? "\(item.statusLabel) · 默\(item.dictationCount)" : item.statusLabel
                    }()
                    Text(statText)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 8)
        .background(isSelected ? accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Right Column: Live Word Detail Card

    private var detailCardColumn: some View {
        Group {
            if let word = controller.selectedWord {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        statusChip(word)
                        Button {
                            Task { await controller.toggleWordMasteryLevel(word) }
                        } label: {
                            Text(word.masteryLevelLabel)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(word.isThreeSkills ? XiaoyaPalette.statusAmber : XiaoyaAccentContrast(accent).onPaper)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((word.isThreeSkills ? XiaoyaPalette.statusAmber : accent).opacity(0.11), in: Capsule())
                        }
                        .buttonStyle(WordbankHoverButtonStyle())
                        .help("点击切换四会 / 三会")

                        if !word.tagSummary.isEmpty {
                            Text(word.tagSummary)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer()
                        let pickedCount = controller.selectedWordIdsForFirstLearn.count
                        if controller.isMultiSelectingWords && pickedCount > 0 {
                            Button {
                                let orderedIds = orderedSelectedWordIds()
                                Task {
                                    _ = await controller.startFirstLearn(
                                        wordIds: orderedIds,
                                        title: "\(currentCatalogHeading) 首次学习",
                                        mode: "full_4step"
                                    )
                                }
                            } label: {
                                Label(
                                    controller.isStartingFirstLearn ? "生成中…" : "已选 \(pickedCount) 词加入今日",
                                    systemImage: "calendar.badge.plus"
                                )
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                            .disabled(controller.isStartingFirstLearn)
                        } else {
                            Button {
                                Task { await controller.pinWordToCalendar(word) }
                            } label: {
                                Label("加入今日日历", systemImage: "calendar.badge.plus")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }

                    syllableRow(word)

                    VStack(alignment: .leading, spacing: 4) {
                        if !word.phoneticUs.isEmpty {
                            Text(word.phoneticUs)
                                .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        Text("\(word.primaryPos)\(word.primaryPos.isEmpty ? "" : " ")\(word.zhSummary.isEmpty ? "待补充释义" : word.zhSummary)")
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                    }

                    HStack(spacing: 10) {
                        Button {
                            controller.speakWord(word.word)
                        } label: {
                            Label("美音朗读", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))

                        Button {
                            controller.speakSyllables(for: word)
                        } label: {
                            Label(controller.isSpeaking && controller.activeSyllableIndex != nil ? "慢读中" : "拆分发音", systemImage: "textformat.abc")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: controller.activeSyllableIndex != nil))
                    }

                    XiaoyaHairlineDivider()

                    if !word.phonics.isEmpty || !word.structureHint.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            if !word.phonics.isEmpty {
                                Text("自然拼读")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                ParentFlowLayout(spacing: 8, rowSpacing: 8) {
                                    ForEach(word.phonics, id: \.self) { tip in
                                        phonicsPill(for: tip)
                                    }
                                }
                                let notes = word.phonics.map(\.tip).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                                if !notes.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                                            Text(note)
                                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        }
                                    }
                                }
                            }
                            if !word.structureHint.isEmpty {
                                Text(word.structureHint)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                    }

                    if !word.exampleEn.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("语境例句")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                Spacer()
                                Button {
                                    controller.speakSentence(word.exampleEn)
                                } label: {
                                    Label("朗读例句", systemImage: "speaker.wave.2")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                            Text(word.exampleEn)
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if !word.exampleZh.isEmpty {
                                Text(word.exampleZh)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let nsImage = controller.wordImages[word.imageUrl] {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 150)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !word.mnemonicHint.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("记忆口诀")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            Text(word.mnemonicHint)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                    }

                    if let sched = controller.resolvedSchedule(for: word) {
                        HStack(spacing: 8) {
                            Image(systemName: "calendar")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(sched.isOverdue || sched.bucket == "wrong" ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                            Text("日历排期：\(sched.day)\(sched.reason.isEmpty ? "" : " · \(XiaoyaTextSanitizer.clean(sched.reason))")")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(sched.isOverdue || sched.bucket == "wrong" ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            (sched.isOverdue || sched.bucket == "wrong" ? XiaoyaPalette.statusCoral : accent).opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                    }

                    XiaoyaHairlineDivider()

                    HStack {
                        let footerStats: String = {
                            if word.isThreeSkills {
                                return "听读认 \(word.recognitionCount ?? 0) 次 · 错 \(word.recognitionWrongCount ?? 0) 次"
                            }
                            return "默写 \(word.dictationCount) 次 · 错 \(word.wrongCount) 次 · 连对 \(word.correctStreak) 次"
                        }()
                        Text(footerStats)
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                        HStack(spacing: 6) {
                            Button {
                                controller.stepWord(offset: -1)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .help("上一个")

                            Button {
                                controller.stepWord(offset: 1)
                            } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .help("下一个")
                        }
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "text.book.closed")
                        .font(XiaoyaType.rounded(24, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("在左侧点选任意单词查看发音与例句")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 72)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }
        }
    }

    // MARK: - Helpers

    private var currentCatalogHeading: String {
        if let wb = controller.activeWordbook {
            return controller.selectedUnitTag.isEmpty ? wb.title : "\(wb.title) · \(controller.selectedUnitTag)"
        }
        switch controller.selectedCatalogKey {
        case "WRONG": return "待复习错词"
        case "LOOKUP": return "随手查词本"
        case "CUSTOM": return "自定义导入词"
        default: return "全部词库"
        }
    }

    private func startTrainingFromCatalog(wb: EnglishWordbookSummary, kind: EnglishTrainingKind) {
        controller.training.source = .wordbook(
            bookId: wb.id,
            bookCode: wb.code,
            title: wb.title,
            unitTag: controller.selectedUnitTag
        )
        controller.openTraining(kind)
    }

    private func startChallengeFromCatalog(wb: EnglishWordbookSummary) {
        controller.training.source = .wordbook(
            bookId: wb.id,
            bookCode: wb.code,
            title: wb.title,
            unitTag: controller.selectedUnitTag
        )
        controller.launchChallenge(kind: .listenToZh)
    }

    private func launchCurrentCatalogDictation(randomLimit: Int?) {
        let maxSingleDictation = 40
        let cappedLimit = randomLimit.map { min(maxSingleDictation, max(1, $0)) }
        let titleSuffix = cappedLimit.map { " 随机\($0)词" } ?? ""
        if let wb = controller.activeWordbook {
            let units = controller.selectedUnitTag.isEmpty ? nil : [controller.selectedUnitTag]
            let scope = EnglishPlanScope(
                book: wb.code,
                units: units,
                orderMode: cappedLimit != nil ? "random" : "sequential",
                limit: cappedLimit,
                includeMastered: true
            )
            Task {
                await controller.startDictation(
                    kind: "dictation_once",
                    scope: scope,
                    title: "\(currentCatalogHeading)\(titleSuffix)"
                )
            }
        } else if controller.selectedCatalogKey == "WRONG" {
            let scope = EnglishPlanScope(
                orderMode: cappedLimit != nil ? "random" : "sequential",
                limit: cappedLimit,
                onlyWrong: true,
                includeMastered: false
            )
            Task {
                await controller.startDictation(
                    kind: "dictation_once",
                    scope: scope,
                    title: "错词本默写\(titleSuffix)"
                )
            }
        } else {
            let ids = controller.catalogWords.map(\.id)
            let cap = cappedLimit ?? maxSingleDictation
            let pickedIds = Array((cappedLimit != nil ? ids.shuffled() : ids).prefix(cap))
            let scope = EnglishPlanScope(wordIds: pickedIds, includeMastered: true)
            Task {
                await controller.startDictation(
                    kind: "dictation_once",
                    scope: scope,
                    title: "\(currentCatalogHeading)\(titleSuffix)"
                )
            }
        }
    }

    private func syllableRow(_ word: EnglishWordItem) -> some View {
        EnglishWordWithSyllablesView(
            word: word.word,
            chunks: word.displayChunks,
            accent: accent,
            wordFontSize: 32,
            syllableSize: .regular,
            activeIndex: controller.activeSyllableIndex,
            onTapChunk: { _ in
                controller.speakSyllables(for: word)
            }
        )
    }

    @ViewBuilder
    private func phonicsPill(for tip: EnglishPhonicsTip) -> some View {
        let part = tip.part.trimmingCharacters(in: .whitespaces)
        let ipa = tip.ipa.trimmingCharacters(in: .whitespaces)
        let label = part.isEmpty ? ipa : part
        if let urlPath = tip.playableAudioUrl {
            let isPlaying = controller.activePhonicsURL == urlPath
            let targetIpa = tip.audioIpa?.trimmingCharacters(in: .whitespaces) ?? ipa
            let helpText: String = {
                var pieces: [String] = []
                let trimmedTip = tip.tip.trimmingCharacters(in: .whitespaces)
                if !trimmedTip.isEmpty { pieces.append(trimmedTip) }
                if !targetIpa.isEmpty && targetIpa != ipa {
                    pieces.append("点读核心音素 \(targetIpa)")
                } else if !targetIpa.isEmpty {
                    pieces.append("点击试听标准音 \(targetIpa)")
                } else {
                    pieces.append("点击试听标准音")
                }
                return pieces.joined(separator: " · ")
            }()
            Button {
                controller.playPhonicsTip(tip)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isPlaying ? "speaker.wave.3.fill" : "speaker.wave.2")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isPlaying ? Color.white : accent)
                    Text(label)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(isPlaying ? Color.white : XiaoyaPalette.ink)
                    if !part.isEmpty && !ipa.isEmpty {
                        Text(ipa)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(isPlaying ? Color.white.opacity(0.9) : XiaoyaPalette.tertiaryInk)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isPlaying ? accent : XiaoyaPalette.cardSurface, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(isPlaying ? accent : XiaoyaPalette.hairline, lineWidth: 1)
                )
            }
            .buttonStyle(WordbankHoverButtonStyle())
            .help(helpText)
        } else {
            HStack(spacing: 4) {
                Text(label)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if !part.isEmpty && !ipa.isEmpty {
                    Text(ipa)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(XiaoyaPalette.subtleSurface, in: Capsule())
            .help(tip.tip)
        }
    }

    private func statusChip(_ word: EnglishWordItem) -> some View {
        let color: Color = word.status == "wrong"
            ? XiaoyaPalette.statusCoral
            : word.status == "learning" ? XiaoyaPalette.statusAmber : accent
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(word.statusLabel)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(color.opacity(0.11), in: Capsule())
    }
}

struct WordbankHoverButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .opacity(hovered ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.12), value: hovered)
            .xiaoyaPointerHover { hovered = $0 }
    }
}

// MARK: - Shared Natural Phonics Colored Syllable Blocks

enum EnglishSyllableBlockSize {
    case regular
    case compact
    case mini

    var fontSize: CGFloat {
        switch self {
        case .regular: return 26
        case .compact: return 19
        case .mini: return 14
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .regular: return 12
        case .compact: return 9
        case .mini: return 6
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .regular: return 6
        case .compact: return 4
        case .mini: return 2
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .regular: return 11
        case .compact: return 9
        case .mini: return 6
        }
    }

    var barHeight: CGFloat {
        switch self {
        case .regular: return 3
        case .compact: return 2.5
        case .mini: return 2
        }
    }

    var spacing: CGFloat {
        switch self {
        case .regular: return 6
        case .compact: return 5
        case .mini: return 3
        }
    }
}

struct EnglishWordWithSyllablesView: View {
    let word: String
    let chunks: [String]
    let accent: Color
    var wordFontSize: CGFloat = 24
    var syllableSize: EnglishSyllableBlockSize = .compact
    var alignment: HorizontalAlignment = .leading
    var activeIndex: Int? = nil
    var onTapChunk: ((Int) -> Void)? = nil

    var body: some View {
        VStack(alignment: alignment, spacing: syllableSize == .mini ? 3 : 6) {
            Text(word)
                .font(XiaoyaType.rounded(wordFontSize, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if chunks.count > 1 {
                EnglishPhonicsSyllableBlocksView(
                    chunks: chunks,
                    accent: accent,
                    size: syllableSize,
                    showSeparator: true,
                    activeIndex: activeIndex,
                    onTapChunk: onTapChunk
                )
            }
        }
    }
}

private struct EnglishAddWordSheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let initialBookCode: String
    let initialUnitTag: String

    @Environment(\.dismiss) private var dismiss
    @AppStorage("xiaoya.eng.lastImportTarget") private var lastImportTarget: String = ""
    @State private var targetSelection: String = "" // "__new__", "__personal__", "wb:<id>", "code:<code>"
    @State private var newBookTitle: String = ""
    @State private var unitTag: String = ""
    @State private var masteryLevel: String = "four_skills"
    @State private var addToTodayCalendar: Bool = false
    @State private var rawLines: String = ""
    @State private var isSubmitting = false
    @State private var isExtractingImages = false
    @State private var photoExtractNotice: String? = nil
    @State private var photoExtractIsError: Bool = false
    @State private var inlineCandidates: [EnglishExtractedWordSelection] = []

    private var customWordbooks: [EnglishWordbookSummary] {
        controller.wordbooks.filter { $0.level == "CUSTOM" || $0.isPublic == false }
    }

    private var publicWordbooks: [EnglishWordbookSummary] {
        controller.wordbooks.filter { !($0.level == "CUSTOM" || $0.isPublic == false) }
    }

    private var selectedWordbook: EnglishWordbookSummary? {
        if targetSelection.hasPrefix("wb:") {
            let bid = String(targetSelection.dropFirst(3))
            return controller.wordbooks.first(where: { $0.id == bid })
        }
        if targetSelection.hasPrefix("code:") {
            let code = String(targetSelection.dropFirst(5))
            return controller.wordbooks.first(where: { $0.code == code })
        }
        return nil
    }

    private var availableUnits: [String] {
        selectedWordbook?.units?.map(\.unitTag) ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("添加新词到词库")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("可新建/追加到自定义词本（不覆盖原有教材标签与四会级别）；系统自动补全音标、音节和美音")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("保存到")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Picker("", selection: $targetSelection) {
                        ForEach(customWordbooks) { wb in
                            Text("自定义：\(wb.title)（\(wb.wordCount)词）").tag("wb:\(wb.id)")
                        }
                        Text("+ 新建自定义词本…").tag("__new__")
                        Text("仅个人生词本").tag("__personal__")
                        if !publicWordbooks.isEmpty {
                            Divider()
                            ForEach(publicWordbooks) { wb in
                                Text("\(wb.title) (\(wb.code))").tag("code:\(wb.code)")
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("分组/单元（选填）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    HStack(spacing: 6) {
                        TextField("如 绘本1 / Unit 3", text: $unitTag)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                        if !availableUnits.isEmpty {
                            Menu("选单元") {
                                ForEach(availableUnits, id: \.self) { u in
                                    Button(u) { unitTag = u }
                                }
                            }
                            .menuStyle(.borderlessButton)
                        }
                    }
                }
            }

            if targetSelection == "__new__" {
                VStack(alignment: .leading, spacing: 5) {
                    Text("新自定义词本名称")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如：阅读词汇本 / 牛津树生词", text: $newBookTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                }
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("默认掌握级别")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    HStack(spacing: 6) {
                        ForEach([
                            ("four_skills", "四会（听·说·读·写）"),
                            ("three_skills", "三会（听·说·读认，不默写）"),
                        ], id: \.0) { code, label in
                            let active = masteryLevel == code
                            Button {
                                masteryLevel = code
                            } label: {
                                Text(label)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                    .background(active ? accent.opacity(0.14) : XiaoyaPalette.subtleSurface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Spacer()
                Toggle("同步加入今日日历", isOn: $addToTodayCalendar)
                    .toggleStyle(.checkbox)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("拍照 / 上传图片识词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("拍课本单词表、绘本或选本机照片（最多 4 张），自动识别后勾选录入")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                    Button {
                        dismiss()
                        controller.openPhotoWordExtractWorkbench()
                    } label: {
                        Label("拍照 / 手机扫码", systemImage: "camera.viewfinder")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(isExtractingImages || isSubmitting)

                    Button {
                        pickAndExtractLocalImages()
                    } label: {
                        Label(isExtractingImages ? "识别中…" : "选图片识词", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    .disabled(isExtractingImages || isSubmitting)
                }

                if let notice = photoExtractNotice, !notice.isEmpty {
                    Text(notice)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(photoExtractIsError ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                }

                if !inlineCandidates.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            let selectedCnt = inlineCandidates.filter(\.isSelected).count
                            Text("已识别 \(inlineCandidates.count) 词，已勾选 \(selectedCnt) 词")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                            Spacer()
                            Button("全选") {
                                for idx in inlineCandidates.indices { inlineCandidates[idx].isSelected = true }
                                syncInlineCandidatesToRawLines()
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

                            Button("仅选新词") {
                                for idx in inlineCandidates.indices {
                                    inlineCandidates[idx].isSelected = !inlineCandidates[idx].alreadyInMyWords
                                }
                                syncInlineCandidatesToRawLines()
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

                            Button("清空勾选") {
                                for idx in inlineCandidates.indices { inlineCandidates[idx].isSelected = false }
                                syncInlineCandidatesToRawLines()
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }

                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(spacing: 5) {
                                ForEach(inlineCandidates.indices, id: \.self) { idx in
                                    let item = inlineCandidates[idx]
                                    HStack(spacing: 8) {
                                        Button {
                                            inlineCandidates[idx].isSelected.toggle()
                                            syncInlineCandidatesToRawLines()
                                        } label: {
                                            Image(systemName: item.isSelected ? "checkmark.square.fill" : "square")
                                                .font(XiaoyaType.rounded(15, weight: .semibold))
                                                .foregroundStyle(item.isSelected ? accent : XiaoyaPalette.tertiaryInk)
                                        }
                                        .buttonStyle(.plain)

                                        Text(item.word)
                                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.ink)
                                        if !item.phoneticUs.isEmpty {
                                            Text(item.phoneticUs)
                                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                        }
                                        Text(item.zh.isEmpty ? "（自动补全释义）" : item.zh)
                                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            .lineLimit(1)
                                        Spacer()
                                        if item.alreadyInMyWords {
                                            Text("已在词库")
                                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                        }
                                        Button(item.isThreeSkills ? "三会" : "四会") {
                                            inlineCandidates[idx].masteryLevel = item.isThreeSkills ? "four_skills" : "three_skills"
                                            syncInlineCandidatesToRawLines()
                                        }
                                        .buttonStyle(.plain)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .foregroundStyle(item.isThreeSkills ? Color(red: 0.56, green: 0.36, blue: 0.08) : XiaoyaAccentContrast(accent).onPaper)
                                        .background(item.isThreeSkills ? Color.orange.opacity(0.14) : accent.opacity(0.14), in: Capsule())
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(item.isSelected ? XiaoyaPalette.cardSurface : XiaoyaPalette.subtleSurface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }
                    .padding(10)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                    )
                }
            }
            .padding(12)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("单词清单（每行一词，支持逗号或 Tab 分隔释义与级别）")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                TextEditor(text: $rawLines)
                    .font(XiaoyaType.mono(XiaoyaType.body, weight: .regular))
                    .frame(height: 150)
                    .padding(8)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
                    )
                Text("示例：astronaut, 宇航员, 四会   或   planetarium, 天文馆, 三会")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }

            HStack {
                Spacer()
                Button(isSubmitting ? "正在入库…" : "确认添加") {
                    Task {
                        isSubmitting = true
                        let cleanUnit = unitTag.trimmingCharacters(in: .whitespacesAndNewlines)
                        let ok: Bool
                        if targetSelection == "__new__" {
                            if let wb = await controller.appendToCustomWordbook(
                                existingBookId: nil,
                                newBookTitle: newBookTitle,
                                tagUnit: cleanUnit,
                                lines: rawLines,
                                masteryLevel: masteryLevel,
                                addToTodayCalendar: addToTodayCalendar
                            ) {
                                lastImportTarget = "wb:\(wb.id)"
                                ok = true
                            } else {
                                ok = false
                            }
                        } else if targetSelection.hasPrefix("wb:") {
                            let bid = String(targetSelection.dropFirst(3))
                            if let wb = await controller.appendToCustomWordbook(
                                existingBookId: bid,
                                newBookTitle: nil,
                                tagUnit: cleanUnit,
                                lines: rawLines,
                                masteryLevel: masteryLevel,
                                addToTodayCalendar: addToTodayCalendar
                            ) {
                                lastImportTarget = "wb:\(wb.id)"
                                ok = true
                            } else {
                                ok = false
                            }
                        } else {
                            let bookCode = targetSelection.hasPrefix("code:") ? String(targetSelection.dropFirst(5)) : ""
                            ok = await controller.importCustomWords(
                                tagBook: bookCode,
                                tagUnit: cleanUnit,
                                lines: rawLines,
                                masteryLevel: masteryLevel,
                                addToTodayCalendar: addToTodayCalendar
                            )
                            if ok { lastImportTarget = targetSelection }
                        }
                        isSubmitting = false
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(
                    isSubmitting
                    || rawLines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || (targetSelection == "__new__" && newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                )
            }
        }
        .padding(22)
        .frame(width: 580)
        .background(XiaoyaPalette.stagePaper)
        .onAppear {
            if !initialBookCode.isEmpty,
               let matchedCustom = customWordbooks.first(where: { $0.code.caseInsensitiveCompare(initialBookCode) == .orderedSame }) {
                targetSelection = "wb:\(matchedCustom.id)"
            } else if !lastImportTarget.isEmpty {
                if lastImportTarget.hasPrefix("wb:"),
                   let bid = Optional(String(lastImportTarget.dropFirst(3))),
                   customWordbooks.contains(where: { $0.id == bid }) {
                    targetSelection = lastImportTarget
                } else if lastImportTarget == "__personal__" {
                    targetSelection = lastImportTarget
                }
            }
            if targetSelection.isEmpty {
                if let custom = customWordbooks.first(where: { $0.code == initialBookCode }) ?? customWordbooks.first {
                    targetSelection = "wb:\(custom.id)"
                } else if !initialBookCode.isEmpty {
                    targetSelection = "code:\(initialBookCode)"
                } else {
                    targetSelection = "__new__"
                }
            }
            unitTag = initialUnitTag
        }
    }

    private func syncInlineCandidatesToRawLines() {
        rawLines = inlineCandidates
            .filter(\.isSelected)
            .map(\.formattedImportLine)
            .joined(separator: "\n")
    }

    private func pickAndExtractLocalImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .heic, .image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let urls = Array(panel.urls.prefix(EnglishStudyController.maxDictationPhotoPages))
        guard !urls.isEmpty else { return }

        var encodedPages: [Data] = []
        for url in urls {
            guard let raw = try? Data(contentsOf: url),
                  let jpeg = encodeUploadImageJPEG(raw) else { continue }
            encodedPages.append(jpeg)
        }
        guard !encodedPages.isEmpty else {
            photoExtractIsError = true
            photoExtractNotice = "无法读取所选图片，请换用 JPG/PNG/HEIC 图片重试。"
            return
        }

        isExtractingImages = true
        photoExtractIsError = false
        photoExtractNotice = "正在识别 \(encodedPages.count) 张照片中的英文词汇，请稍候…"
        Task {
            defer { isExtractingImages = false }
            do {
                var items = try await controller.extractWordsFromImages(encodedPages)
                if items.isEmpty {
                    inlineCandidates = []
                    photoExtractIsError = true
                    photoExtractNotice = "未识别到明显的英语单词，请换张更清晰的照片重试。"
                    return
                }
                for idx in items.indices {
                    if items[idx].masteryLevel != "three_skills" {
                        items[idx].masteryLevel = masteryLevel
                    }
                }
                inlineCandidates = items
                syncInlineCandidatesToRawLines()
                photoExtractIsError = false
                photoExtractNotice = "已识别 \(items.count) 个单词，请勾选需要录入的词汇后点击「确认添加」。"
            } catch {
                photoExtractIsError = true
                photoExtractNotice = "拍照识词失败：\(error.localizedDescription)"
            }
        }
    }

    private func encodeUploadImageJPEG(_ rawData: Data) -> Data? {
        guard let cg = ExamDeskCameraAnalysis.decodeUprightCGImage(from: rawData) else { return nil }
        let maxLongEdge: CGFloat = 2048
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let longest = max(w, h)
        let finalImage: CGImage
        if longest > maxLongEdge {
            let scale = maxLongEdge / longest
            let nw = max(1, Int((w * scale).rounded()))
            let nh = max(1, Int((h * scale).rounded()))
            if let ctx = CGContext(
                data: nil, width: nw, height: nh,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: nw, height: nh))
                finalImage = ctx.makeImage() ?? cg
            } else {
                finalImage = cg
            }
        } else {
            finalImage = cg
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, finalImage, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

struct EnglishPhotoWordExtractResultView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let initialBookCode: String
    let initialUnitTag: String

    @AppStorage("xiaoya.eng.lastImportTarget") private var lastImportTarget: String = ""
    @State private var targetSelection: String = ""
    @State private var newBookTitle: String = ""
    @State private var unitTag: String = ""
    @State private var addToTodayCalendar: Bool = false
    @State private var isCommitting: Bool = false

    private var customWordbooks: [EnglishWordbookSummary] {
        controller.wordbooks.filter { $0.level == "CUSTOM" || $0.isPublic == false }
    }

    private var publicWordbooks: [EnglishWordbookSummary] {
        controller.wordbooks.filter { !($0.level == "CUSTOM" || $0.isPublic == false) }
    }

    private var selectedWordbook: EnglishWordbookSummary? {
        if targetSelection.hasPrefix("wb:") {
            let bid = String(targetSelection.dropFirst(3))
            return controller.wordbooks.first(where: { $0.id == bid })
        }
        if targetSelection.hasPrefix("code:") {
            let code = String(targetSelection.dropFirst(5))
            return controller.wordbooks.first(where: { $0.code == code })
        }
        return nil
    }

    private var availableUnits: [String] {
        selectedWordbook?.units?.map(\.unitTag) ?? []
    }

    private var selectedWords: [EnglishExtractedWordSelection] {
        controller.extractedPhotoWords.filter(\.isSelected)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if controller.isExtractingPhotoWords {
                VStack(spacing: 14) {
                    Spacer()
                    ProgressView()
                        .controlSize(.large)
                        .tint(accent)
                    Text("小芽 AI 正在识别照片中的英语单词…")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("识别完成后可勾选单词、调整四会/三会与释义，再一键录入单词本")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = controller.photoExtractError, !err.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(XiaoyaType.rounded(26, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    Text("拍照识词未成功")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(err)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                    Button("重新拍照 / 换图") {
                        controller.resetPhotoWordExtraction()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    Spacer()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if controller.extractedPhotoWords.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "text.magnifyingglass")
                        .font(XiaoyaType.rounded(26, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Text("未识别到明显的英语单词")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("建议拍近一点或用红框圈出单词表区域，再试一次")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Button("重新拍照 / 换图") {
                        controller.resetPhotoWordExtraction()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    Spacer()
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                headerSummaryBar
                candidatesList
                XiaoyaHairlineDivider()
                importTargetFooter
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            resolveInitialTarget()
        }
    }

    private var headerSummaryBar: some View {
        let total = controller.extractedPhotoWords.count
        let newCount = controller.extractedPhotoWords.filter { !$0.alreadyInMyWords }.count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("勾选要录入单词本的词汇")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("共识别 \(total) 词（新词 \(newCount)）· 已选 \(selectedWords.count) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            Button("全选") {
                for idx in controller.extractedPhotoWords.indices {
                    controller.extractedPhotoWords[idx].isSelected = true
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

            Button("仅选新词") {
                for idx in controller.extractedPhotoWords.indices {
                    controller.extractedPhotoWords[idx].isSelected = !controller.extractedPhotoWords[idx].alreadyInMyWords
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

            Button("清空") {
                for idx in controller.extractedPhotoWords.indices {
                    controller.extractedPhotoWords[idx].isSelected = false
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
    }

    private var candidatesList: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 8) {
                ForEach(controller.extractedPhotoWords.indices, id: \.self) { idx in
                    let item = controller.extractedPhotoWords[idx]
                    HStack(spacing: 10) {
                        Button {
                            controller.extractedPhotoWords[idx].isSelected.toggle()
                        } label: {
                            Image(systemName: item.isSelected ? "checkmark.square.fill" : "square")
                                .font(XiaoyaType.rounded(17, weight: .semibold))
                                .foregroundStyle(item.isSelected ? accent : XiaoyaPalette.tertiaryInk)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.word)
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                if !item.phoneticUs.isEmpty {
                                    Text(item.phoneticUs)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                }
                                if item.alreadyInMyWords {
                                    Text("已在词库")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                                } else {
                                    Text("新词")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .foregroundStyle(Color(red: 0.11, green: 0.42, blue: 0.22))
                                        .background(Color.green.opacity(0.13), in: Capsule())
                                }
                            }
                            TextField("中文释义（留空则入库后自动补全）", text: $controller.extractedPhotoWords[idx].zh)
                                .textFieldStyle(.plain)
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }

                        Spacer(minLength: 6)

                        Button(item.isThreeSkills ? "三会" : "四会") {
                            controller.extractedPhotoWords[idx].masteryLevel = item.isThreeSkills ? "four_skills" : "three_skills"
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(item.isThreeSkills ? Color(red: 0.56, green: 0.36, blue: 0.08) : XiaoyaAccentContrast(accent).onPaper)
                        .background(item.isThreeSkills ? Color.orange.opacity(0.14) : accent.opacity(0.14), in: Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        item.isSelected ? XiaoyaPalette.cardSurface : XiaoyaPalette.subtleSurface.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(item.isSelected ? accent.opacity(0.32) : XiaoyaPalette.hairline, lineWidth: 1)
                    )
                }
            }
            .padding(.trailing, 4)
        }
    }

    private var importTargetFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("录入到单词本")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Picker("", selection: $targetSelection) {
                        ForEach(customWordbooks) { wb in
                            Text("自定义：\(wb.title)（\(wb.wordCount)词）").tag("wb:\(wb.id)")
                        }
                        Text("+ 新建自定义词本…").tag("__new__")
                        Text("仅个人生词本").tag("__personal__")
                        if !publicWordbooks.isEmpty {
                            Divider()
                            ForEach(publicWordbooks) { wb in
                                Text("\(wb.title) (\(wb.code))").tag("code:\(wb.code)")
                            }
                        }
                    }
                    .labelsHidden()
                    .frame(width: 230)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("分组/单元（选填）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    HStack(spacing: 6) {
                        TextField("如 绘本1 / Unit 3", text: $unitTag)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                        if !availableUnits.isEmpty {
                            Menu("选单元") {
                                ForEach(availableUnits, id: \.self) { u in
                                    Button(u) { unitTag = u }
                                }
                            }
                            .menuStyle(.borderlessButton)
                        }
                    }
                }
            }

            if targetSelection == "__new__" {
                VStack(alignment: .leading, spacing: 4) {
                    Text("新自定义词本名称")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如：课外阅读词汇本 / 牛津树生词", text: $newBookTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                }
            }

            HStack {
                Toggle("同步加入今日日历", isOn: $addToTodayCalendar)
                    .toggleStyle(.checkbox)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))

                Spacer()

                Button {
                    Task { await commitSelectedWords() }
                } label: {
                    Text(isCommitting ? "正在录入…" : "录入所选 \(selectedWords.count) 词到单词本")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(
                    isCommitting
                    || selectedWords.isEmpty
                    || (targetSelection == "__new__" && newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                )
            }
        }
    }

    private func resolveInitialTarget() {
        if !lastImportTarget.isEmpty {
            if lastImportTarget.hasPrefix("wb:"),
               let bid = Optional(String(lastImportTarget.dropFirst(3))),
               customWordbooks.contains(where: { $0.id == bid }) {
                targetSelection = lastImportTarget
            } else if lastImportTarget == "__personal__" {
                targetSelection = lastImportTarget
            }
        }
        if targetSelection.isEmpty {
            if let custom = customWordbooks.first(where: { $0.code == initialBookCode }) ?? customWordbooks.first {
                targetSelection = "wb:\(custom.id)"
            } else if !initialBookCode.isEmpty {
                targetSelection = "code:\(initialBookCode)"
            } else {
                targetSelection = "__new__"
            }
        }
        if unitTag.isEmpty {
            unitTag = initialUnitTag
        }
    }

    private func commitSelectedWords() async {
        let picked = selectedWords
        guard !picked.isEmpty else { return }
        isCommitting = true
        defer { isCommitting = false }

        let lines = picked.map(\.formattedImportLine).joined(separator: "\n")
        let cleanUnit = unitTag.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok: Bool
        if targetSelection == "__new__" {
            if let wb = await controller.appendToCustomWordbook(
                existingBookId: nil,
                newBookTitle: newBookTitle,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: "four_skills",
                addToTodayCalendar: addToTodayCalendar
            ) {
                lastImportTarget = "wb:\(wb.id)"
                ok = true
            } else {
                ok = false
            }
        } else if targetSelection.hasPrefix("wb:") {
            let bid = String(targetSelection.dropFirst(3))
            if let wb = await controller.appendToCustomWordbook(
                existingBookId: bid,
                newBookTitle: nil,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: "four_skills",
                addToTodayCalendar: addToTodayCalendar
            ) {
                lastImportTarget = "wb:\(wb.id)"
                ok = true
            } else {
                ok = false
            }
        } else {
            let bookCode = targetSelection.hasPrefix("code:") ? String(targetSelection.dropFirst(5)) : ""
            ok = await controller.importCustomWords(
                tagBook: bookCode,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: "four_skills",
                addToTodayCalendar: addToTodayCalendar
            )
            if ok { lastImportTarget = targetSelection }
        }
        if ok {
            controller.dismissPhotoGradingWorkbench()
        }
    }
}

struct EnglishPhonicsSyllableBlocksView: View {
    let chunks: [String]
    let accent: Color
    var size: EnglishSyllableBlockSize = .regular
    var showSeparator: Bool = false
    var activeIndex: Int? = nil
    var onTapChunk: ((Int) -> Void)? = nil

    private static let syllableTones: [(bg: Color, ink: Color, bar: Color)] = [
        (Color(red: 0.92, green: 0.96, blue: 0.94), Color(red: 0.11, green: 0.31, blue: 0.24), Color(red: 0.42, green: 0.70, blue: 0.59)),
        (Color(red: 0.92, green: 0.95, blue: 0.99), Color(red: 0.12, green: 0.28, blue: 0.46), Color(red: 0.42, green: 0.65, blue: 0.87)),
        (Color(red: 1.00, green: 0.96, blue: 0.90), Color(red: 0.49, green: 0.29, blue: 0.07), Color(red: 0.89, green: 0.65, blue: 0.33)),
        (Color(red: 0.95, green: 0.93, blue: 0.98), Color(red: 0.29, green: 0.20, blue: 0.47), Color(red: 0.62, green: 0.51, blue: 0.84)),
    ]

    var body: some View {
        HStack(spacing: size.spacing) {
            ForEach(Array(chunks.enumerated()), id: \.offset) { idx, part in
                let tone = Self.syllableTones[idx % Self.syllableTones.count]
                let isSpeaking = activeIndex == idx
                Text(part)
                    .font(XiaoyaType.rounded(size.fontSize, weight: .bold))
                    .foregroundStyle(tone.ink)
                    .padding(.horizontal, size.horizontalPadding)
                    .padding(.vertical, size.verticalPadding)
                    .background(tone.bg, in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
                    .overlay(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isSpeaking ? accent : tone.bar)
                            .frame(height: size.barHeight)
                            .padding(.horizontal, max(3, size.horizontalPadding * 0.42))
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                            .strokeBorder(isSpeaking ? accent : .clear, lineWidth: 2)
                    )
                    .scaleEffect(isSpeaking ? 1.05 : 1.0)
                    .animation(.easeOut(duration: 0.16), value: isSpeaking)
                    .onTapGesture {
                        onTapChunk?(idx)
                    }
                if showSeparator && idx < chunks.count - 1 {
                    Text("·")
                        .font(XiaoyaType.rounded(max(13, size.fontSize * 0.7), weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
