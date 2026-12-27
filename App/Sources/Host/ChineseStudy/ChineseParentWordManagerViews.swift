import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Parent Word-Bank Management & Multi-Filter Today Selection Workbench

@MainActor
struct ChineseParentWordManagerView: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Multi-condition filters
    @State private var searchText: String = ""
    @State private var statusFilter: ParentStatusFilter = .allVisible
    @State private var sourceFilter: String = ""
    @State private var gradeFilter: String = ""
    @State private var unitFilter: String = ""
    @State private var lessonFilter: String = ""
    @State private var kindFilter: String = ""
    @State private var scheduleFilter: ParentScheduleFilter = .all
    @State private var sortMode: ParentSortMode = .recommended

    // Selection & modals
    @State private var selectedWordIds: Set<String> = []
    @State private var editingWord: DictationWord? = nil
    @State private var showAddSheet: Bool = false
    @State private var showTodayQueueSheet: Bool = false
    @State private var pendingBatchDeleteIds: [String] = []
    @State private var showDeleteConfirm: Bool = false

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let paperBg = XiaoyaPalette.stagePaper
    private let coralRed = XiaoyaPalette.statusCoral
    private let warmAmber = XiaoyaPalette.statusAmber
    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    enum ParentStatusFilter: String, CaseIterable, Identifiable {
        case allVisible = "全部有效"
        case errors = "全部错词"
        case stubborn = "顽固错词(≥2)"
        case learning = "新学未默"
        case reviewing = "巩固中"
        case mastered = "已掌握"
        case ignored = "已剔除"
        var id: String { rawValue }
    }

    enum ParentScheduleFilter: String, CaseIterable, Identifiable {
        case all = "全部排期"
        case pinnedToday = "今日必默"
        case dueToday = "今日到期"
        case overdue = "已逾期"
        case recentWrong7d = "近7天出错"
        case lookupCandidate = "问生字候选"
        var id: String { rawValue }
    }

    enum ParentSortMode: String, CaseIterable, Identifiable {
        case recommended = "推荐排序"
        case wrongDesc = "错次最多"
        case recentWrong = "最近出错"
        case lessonOrder = "课次顺序"
        case nextReviewAsc = "下次复习日"
        var id: String { rawValue }
    }

    private var allWords: [DictationWord] {
        controller.snapshot.words + (controller.snapshot.exerciseReviews ?? [])
    }

    private var lessonById: [String: DictationLesson] {
        Dictionary(controller.snapshot.lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var availableGrades: [String] {
        Array(Set(allWords.map(\.gradeTerm).filter { !$0.isEmpty })).sorted()
    }

    private var availableUnits: [String] {
        let base = gradeFilter.isEmpty ? allWords : allWords.filter { $0.gradeTerm == gradeFilter }
        return Array(Set(base.map(\.unitTag).filter { !$0.isEmpty })).sorted()
    }

    private var availableLessons: [DictationLesson] {
        controller.snapshot.lessons
            .filter { $0.mode == .wordList }
            .sorted { ($0.lessonNo, $0.scheduledDay, $0.id) < ($1.lessonNo, $1.scheduledDay, $1.id) }
    }

    private var hasActiveFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || statusFilter != .allVisible
            || !sourceFilter.isEmpty
            || !gradeFilter.isEmpty
            || !unitFilter.isEmpty
            || !lessonFilter.isEmpty
            || !kindFilter.isEmpty
            || scheduleFilter != .all
    }

    private var filteredWords: [DictationWord] {
        let today = controller.snapshot.day
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let selectedLessonTexts: Set<String> = {
            guard !lessonFilter.isEmpty, let ls = lessonById[lessonFilter] else { return [] }
            return Set(ls.words.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) })
        }()

        let matched = allWords.filter { w in
            // 1. Status filter
            switch statusFilter {
            case .allVisible:
                if w.status == .ignored { return false }
            case .errors:
                if w.status == .ignored { return false }
                if !(w.wrongCount > 0 || w.sources.contains(.dictationError)) { return false }
            case .stubborn:
                if w.status == .ignored { return false }
                if w.wrongCount < 2 { return false }
            case .learning:
                if w.status != .active || w.srsStage > 0 || w.wrongCount > 0 || w.sources.contains(.dictationError) { return false }
            case .reviewing:
                if w.status != .active || w.srsStage == 0 { return false }
            case .mastered:
                if w.status != .mastered { return false }
            case .ignored:
                if w.status != .ignored { return false }
            }

            // 2. Source filter
            if !sourceFilter.isEmpty {
                guard let src = DictationWordSource(rawValue: sourceFilter), w.sources.contains(src) else { return false }
            }

            // 3. Grade / Unit / Lesson / Kind
            if !gradeFilter.isEmpty {
                if gradeFilter == "__unclassified__" {
                    if !w.gradeTerm.isEmpty { return false }
                } else if w.gradeTerm != gradeFilter {
                    return false
                }
            }
            if !unitFilter.isEmpty && w.unitTag != unitFilter {
                return false
            }
            if !lessonFilter.isEmpty {
                let inLesson = (w.lessonId == lessonFilter) || selectedLessonTexts.contains(w.text)
                if !inLesson { return false }
            }
            if !kindFilter.isEmpty {
                if kindFilter == "__exercise__" {
                    if w.exercise == nil { return false }
                } else if kindFilter == "pinyin_char" || kindFilter == "polyphone" {
                    if w.wordKind != kindFilter { return false }
                } else if w.exercise != nil || w.wordKind != kindFilter {
                    return false
                }
            }

            // 4. Schedule filter
            switch scheduleFilter {
            case .all:
                break
            case .pinnedToday:
                if w.pinnedDay != today { return false }
            case .dueToday:
                guard w.status == .active, !EbbinghausScheduler.isPureHanziLookup(w),
                      !EbbinghausScheduler.isUntouchedBoundLessonWord(w, lessonById: lessonById),
                      let next = w.nextReviewDay, next <= today else { return false }
            case .overdue:
                guard w.status == .active, !EbbinghausScheduler.isPureHanziLookup(w),
                      !EbbinghausScheduler.isUntouchedBoundLessonWord(w, lessonById: lessonById),
                      let next = w.nextReviewDay, next < today else { return false }
            case .recentWrong7d:
                guard let lw = w.lastWrongDay, today.daysSince(lw) <= 7 else { return false }
            case .lookupCandidate:
                if !EbbinghausScheduler.isPureHanziLookup(w) { return false }
            }

            // 5. Keyword search
            if !q.isEmpty {
                let hay = [
                    w.text, w.pinyin, w.contextWord, w.tip,
                    w.gradeTerm, w.unitTag, w.lessonTag, w.confusableGroup,
                    w.lessonId.flatMap { lessonById[$0]?.title } ?? ""
                ].joined(separator: " ").lowercased()
                if !hay.contains(q) { return false }
            }

            return true
        }

        switch sortMode {
        case .recommended:
            return controller.sortedWordBankWords(matched, todayPlannedKeys: controller.todayPlannedWordKeys)
        case .wrongDesc:
            return matched.sorted { lhs, rhs in
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                if lhs.pinnedDay != rhs.pinnedDay { return lhs.pinnedDay == today }
                return lhs.text < rhs.text
            }
        case .recentWrong:
            return matched.sorted { lhs, rhs in
                let l = lhs.lastWrongDay?.rawValue ?? ""
                let r = rhs.lastWrongDay?.rawValue ?? ""
                if l != r { return l > r }
                if lhs.wrongCount != rhs.wrongCount { return lhs.wrongCount > rhs.wrongCount }
                return lhs.text < rhs.text
            }
        case .lessonOrder:
            return matched.sorted { lhs, rhs in
                let ln = lhs.lessonId.flatMap { lessonById[$0]?.lessonNo } ?? 999
                let rn = rhs.lessonId.flatMap { lessonById[$0]?.lessonNo } ?? 999
                if ln != rn { return ln < rn }
                return lhs.text < rhs.text
            }
        case .nextReviewAsc:
            return matched.sorted { lhs, rhs in
                let l = lhs.nextReviewDay?.rawValue ?? "9999-12-31"
                let r = rhs.nextReviewDay?.rawValue ?? "9999-12-31"
                if l != r { return l < r }
                return lhs.text < rhs.text
            }
        }
    }

    private var pinnedTodayCount: Int {
        controller.pinnedWordsForToday.count
    }

    private var activeWorkoutCount: Int {
        controller.activeDictationWorkout.count
    }

    var body: some View {
        let words = filteredWords
        let today = controller.snapshot.day
        let plannedKeys = controller.todayPlannedWordKeys
        let hasSelection = !selectedWordIds.isEmpty

        VStack(alignment: .leading, spacing: 12) {
            // 1. Top Parent Management Header Bar
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("家长词库管理")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("命中 \(words.count) / 共 \(allWords.count) 词")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                Button {
                    showTodayQueueSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(
                            pinnedTodayCount > 0
                                ? "今日默写单 \(activeWorkoutCount) 题（含 \(pinnedTodayCount) 必默）"
                                : "今日默写单 \(activeWorkoutCount) 题"
                        )
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: pinnedTodayCount > 0, compact: true))

                if hasSelection {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("新增词语", systemImage: "plus")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                } else {
                    Button {
                        showAddSheet = true
                    } label: {
                        Label("新增词语", systemImage: "plus")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                }

                Button {
                    selectedWordIds.removeAll()
                    controller.lockParentWordManager()
                } label: {
                    Label("退出家长模式", systemImage: "lock.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            // 2. Multi-Condition Filter Bar (Clean Morning-Paper Surface, Zero Nested Boxes)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(muted)
                        TextField("搜索词语、拼音、课次、助记提示…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(ink)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(muted)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minWidth: 220, maxWidth: 300)
                    .background(paperBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))

                    filterPicker(label: "状态", selection: $statusFilter) {
                        ForEach(ParentStatusFilter.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }

                    filterStringPicker(
                        label: "来源",
                        selection: $sourceFilter,
                        options: [
                            ("", "全部来源"),
                            ("dictation_error", "默写错词"),
                            ("lesson_import", "课表导入"),
                            ("homework_pinyin", "作业/手录"),
                            ("hanzi_lookup", "问生字"),
                            ("reading_book", "伴读生词"),
                        ]
                    )

                    filterPicker(label: "排期", selection: $scheduleFilter) {
                        ForEach(ParentScheduleFilter.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }

                    Spacer(minLength: 4)

                    filterPicker(label: "排序", selection: $sortMode) {
                        ForEach(ParentSortMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                }

                HStack(spacing: 8) {
                    if !availableGrades.isEmpty {
                        filterStringPicker(
                            label: "年级",
                            selection: $gradeFilter,
                            options: [("", "全部年级")]
                                + availableGrades.map { ($0, $0) }
                                + [("__unclassified__", "未分年级")]
                        )
                    }

                    if !availableUnits.isEmpty {
                        filterStringPicker(
                            label: "单元",
                            selection: $unitFilter,
                            options: [("", "全部单元")] + availableUnits.map { ($0, $0) }
                        )
                    }

                    if !availableLessons.isEmpty {
                        filterStringPicker(
                            label: "课次",
                            selection: $lessonFilter,
                            options: [("", "全部课次")]
                                + availableLessons.map { ($0.id, ChineseStudyController.formattedLessonDisplayTitle($0)) }
                        )
                    }

                    filterStringPicker(
                        label: "类型",
                        selection: $kindFilter,
                        options: [
                            ("", "全部类型"),
                            ("vocab", "写字词语"),
                            ("pinyin_char", "识字注音"),
                            ("polyphone", "多音字"),
                            ("idiom", "成语/四字"),
                            ("confusable", "易混词"),
                            ("__exercise__", "全部注音/多音题"),
                        ]
                    )

                    Spacer(minLength: 4)

                    if hasActiveFilters {
                        Button {
                            resetAllFilters()
                        } label: {
                            Label("重置筛选", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))

            // 3. Selection & Quick-Pick to Today Bar
            HStack(spacing: 8) {
                let allFilteredSelected = !words.isEmpty && words.allSatisfy { selectedWordIds.contains($0.id) }
                Button {
                    if allFilteredSelected {
                        for w in words { selectedWordIds.remove(w.id) }
                    } else {
                        for w in words.prefix(200) { selectedWordIds.insert(w.id) }
                    }
                } label: {
                    Label(
                        allFilteredSelected ? "取消全选" : "全选筛选结果 (\(min(words.count, 200)))",
                        systemImage: allFilteredSelected ? "checkmark.square.fill" : "square"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .disabled(words.isEmpty)

                Menu {
                    ForEach([5, 10, 15, 20], id: \.self) { count in
                        Button("随机勾选 \(count) 个词") {
                            randomSelectWords(from: words, count: count)
                        }
                    }
                    Divider()
                    Button("从当前结果随机抽 10 词直接加入今日默写") {
                        let picked = Array(words.shuffled().prefix(10)).map(\.id)
                        guard !picked.isEmpty else { return }
                        Task {
                            _ = await controller.parentBatchActionWords(
                                action: "pin_today",
                                wordIds: picked,
                                successMessage: "已随机抽取 \(picked.count) 个词加入今日默写"
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "dice")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("随机抽词")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(ink)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    .overlay(Capsule().stroke(ink.opacity(0.10), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(words.isEmpty || controller.isMutatingParentWords)
                .xiaoyaPointerHover(enabled: !words.isEmpty)

                if hasSelection {
                    Text("已选 \(selectedWordIds.count) 词")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .monospacedDigit()
                        .padding(.leading, 4)
                }

                Spacer(minLength: 4)

                if hasSelection {
                    let chosenIds = Array(selectedWordIds)

                    // Single Primary CTA when words are selected
                    Button {
                        Task {
                            let ok = await controller.parentBatchActionWords(
                                action: "pin_today",
                                wordIds: chosenIds,
                                successMessage: "已将 \(chosenIds.count) 个词加入今日默写单（必出）"
                            )
                            if ok { selectedWordIds.removeAll() }
                        }
                    } label: {
                        Label("加入今日默写 (+\(chosenIds.count))", systemImage: "pin.fill")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.isMutatingParentWords)

                    Button {
                        Task {
                            let ok = await controller.parentBatchActionWords(
                                action: "unpin_today",
                                wordIds: chosenIds,
                                successMessage: "已将 \(chosenIds.count) 个词移出今日必默"
                            )
                            if ok { selectedWordIds.removeAll() }
                        }
                    } label: {
                        Text("移出今日")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.isMutatingParentWords)

                    Menu {
                        Button("标记为已掌握") {
                            Task {
                                let ok = await controller.parentBatchActionWords(
                                    action: "mark_mastered",
                                    wordIds: chosenIds,
                                    successMessage: "已将 \(chosenIds.count) 个词标为已掌握"
                                )
                                if ok { selectedWordIds.removeAll() }
                            }
                        }
                        Button("重置进度并排入今日重测") {
                            Task {
                                let ok = await controller.parentBatchActionWords(
                                    action: "retest",
                                    wordIds: chosenIds,
                                    successMessage: "已重置 \(chosenIds.count) 个词并加入今日默写"
                                )
                                if ok { selectedWordIds.removeAll() }
                            }
                        }
                        Button("剔除（不再自动复习）") {
                            Task {
                                let ok = await controller.parentBatchActionWords(
                                    action: "mark_ignored",
                                    wordIds: chosenIds,
                                    successMessage: "已剔除 \(chosenIds.count) 个词"
                                )
                                if ok { selectedWordIds.removeAll() }
                            }
                        }
                        Divider()
                        Button("永久删除所选 (\(chosenIds.count) 词)", role: .destructive) {
                            pendingBatchDeleteIds = chosenIds
                            showDeleteConfirm = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("更多操作")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(ink)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(XiaoyaPalette.subtleSurface, in: Capsule())
                        .overlay(Capsule().stroke(ink.opacity(0.10), lineWidth: 1))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(controller.isMutatingParentWords)
                    .xiaoyaPointerHover()

                    Button {
                        selectedWordIds.removeAll()
                    } label: {
                        Text("取消")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            // 4. Word Grid
            if words.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(muted.opacity(0.6))
                    Text("没有符合当前条件的词条")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    if hasActiveFilters {
                        Button {
                            resetAllFilters()
                        } label: {
                            Text("清空筛选条件")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            } else {
                GeometryReader { gridProxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        ChineseEagerCardRows(
                            items: words,
                            minColumnWidth: 196,
                            spacing: 11,
                            width: max(220, gridProxy.size.width - 10)
                        ) { word in
                            parentWordCard(word: word, today: today, plannedKeys: plannedKeys)
                        }
                        .padding(.vertical, 2)
                        .padding(.trailing, 8)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showAddSheet) {
            ChineseParentWordEditorSheet(
                controller: controller,
                existingWord: nil,
                lessons: availableLessons,
                accent: accent,
                onDismiss: { showAddSheet = false }
            )
        }
        .sheet(item: $editingWord) { word in
            ChineseParentWordEditorSheet(
                controller: controller,
                existingWord: word,
                lessons: availableLessons,
                accent: accent,
                onDismiss: { editingWord = nil }
            )
        }
        .sheet(isPresented: $showTodayQueueSheet) {
            ChineseTodayDictationQueueSheet(
                controller: controller,
                accent: accent,
                onStartDictation: {
                    showTodayQueueSheet = false
                    controller.startDictation()
                },
                onPrintWorksheet: {
                    showTodayQueueSheet = false
                    controller.showWorksheetPrintSheet = true
                },
                onDismiss: { showTodayQueueSheet = false }
            )
        }
        .alert("确认永久删除？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) { pendingBatchDeleteIds = [] }
            Button("删除 \(pendingBatchDeleteIds.count) 个词", role: .destructive) {
                let ids = pendingBatchDeleteIds
                pendingBatchDeleteIds = []
                Task {
                    let ok = await controller.parentBatchActionWords(
                        action: "delete",
                        wordIds: ids,
                        successMessage: "已删除 \(ids.count) 个词"
                    )
                    if ok {
                        for id in ids { selectedWordIds.remove(id) }
                    }
                }
            }
        } message: {
            Text("删除后词条及其历史复习进度会从词库永久移除，课表本身不受影响。")
        }
    }

    private func parentWordCard(word: DictationWord, today: StudyDay, plannedKeys: Set<String>) -> some View {
        let isSelected = selectedWordIds.contains(word.id)
        let isPinned = word.pinnedDay == today
        let isExercise = word.exercise != nil
        let title: String = {
            if case .pinyin(let item) = word.exercise { return "注音·\(item.word)" }
            if case .polyphone(let item, _) = word.exercise { return "多音字·\(item.char)" }
            return word.text
        }()
        let pinyin: String = {
            if let ans = word.exercise?.answer { return ans }
            return word.pinyin.isEmpty ? ChineseStudyController.lookupPinyin(for: word.text) : word.pinyin
        }()
        let schedule = controller.reviewScheduleDisplay(for: word, todayPlannedKeys: plannedKeys)
        let scheduleColor: Color = {
            switch schedule.tone {
            case .urgent: return isPinned ? accent : coralRed
            case .soon: return warmAmber
            case .scheduled: return muted
            case .mastered: return accent
            case .muted: return XiaoyaPalette.tertiaryInk
            }
        }()
        let lessonLabel = word.lessonTag.isEmpty
            ? (word.lessonId.flatMap { lessonById[$0].map { ChineseStudyController.formattedLessonDisplayTitle($0) } } ?? "")
            : word.lessonTag
        let metaLine = [word.unitTag, lessonLabel].filter { !$0.isEmpty }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 6) {
            // Top bar: Checkbox + status + pin toggle + edit button
            HStack(spacing: 6) {
                Button {
                    toggleSelection(word.id)
                } label: {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : muted)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()

                if isPinned {
                    Text("今日必默")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(contrast.onPaper)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.12), in: Capsule())
                } else if word.wrongCount > 0 {
                    Text("错 \(word.wrongCount)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(coralRed)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(coralRed.opacity(0.10), in: Capsule())
                } else if word.status == .mastered {
                    Text("已掌握")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                } else if word.status == .ignored {
                    Text("已剔除")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                } else {
                    Text("第\(word.srsStage + 1)轮")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }

                Spacer(minLength: 2)

                Button {
                    Task {
                        let patch = PlatformChineseStudyWordPatchRequest(
                            action: isPinned ? "unpin_today" : "pin_today",
                            day: today.rawValue
                        )
                        _ = await controller.parentUpdateWord(
                            wordId: word.id,
                            patch: patch,
                            successMessage: isPinned
                                ? "已将「\(XiaoyaTextSanitizer.clean(title))」移出今日必默"
                                : "已将「\(XiaoyaTextSanitizer.clean(title))」加入今日必默"
                        )
                    }
                } label: {
                    Image(systemName: isPinned ? "pin.slash.fill" : "pin")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(isPinned ? accent : muted)
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: isPinned ? accent : muted, circular: true))
                .disabled(controller.isMutatingParentWords)
                .help(isPinned ? "移出今日必默" : "加入今日默写（P0 必出）")

                Button {
                    editingWord = word
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(muted)
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: muted, circular: true))
                .help("编辑词语信息")
            }

            // Center word + pinyin
            VStack(alignment: .leading, spacing: 2) {
                if !pinyin.isEmpty {
                    Text(XiaoyaTextSanitizer.clean(pinyin))
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }
                Text(XiaoyaTextSanitizer.clean(title))
                    .font(.custom("STKaiti", size: isExercise ? 20 : 24).weight(.bold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }
            .padding(.vertical, 2)

            if !metaLine.isEmpty {
                Text(XiaoyaTextSanitizer.clean(metaLine))
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 5) {
                Image(systemName: schedule.symbol)
                    .font(.system(size: 13, weight: .semibold))
                Text(schedule.text)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(sourceShortLabel(word))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }
            .foregroundStyle(scheduleColor)
            .help(schedule.detail)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? accent.opacity(0.065) : XiaoyaPalette.cardSurface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isSelected ? accent.opacity(0.55) : (isPinned ? accent.opacity(0.32) : ink.opacity(0.08)),
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            toggleSelection(word.id)
        }
        .xiaoyaPointerHover()
    }

    private func sourceShortLabel(_ word: DictationWord) -> String {
        if word.sources.contains(.dictationError) { return "错词" }
        if word.sources.contains(.homeworkPinyin) { return "手录" }
        if word.sources.contains(.readingBook) { return "伴读" }
        if word.sources.contains(.lessonImport) { return "课内" }
        if word.sources.contains(.hanziLookup) { return "问生字" }
        return "词库"
    }

    private func toggleSelection(_ id: String) {
        if selectedWordIds.contains(id) {
            selectedWordIds.remove(id)
        } else {
            selectedWordIds.insert(id)
        }
    }

    private func randomSelectWords(from pool: [DictationWord], count: Int) {
        let picked = Array(pool.shuffled().prefix(count)).map(\.id)
        selectedWordIds = Set(picked)
        controller.showBanner("已随机勾选 \(picked.count) 个词，点「加入今日默写」即可生效")
    }

    private func resetAllFilters() {
        searchText = ""
        statusFilter = .allVisible
        sourceFilter = ""
        gradeFilter = ""
        unitFilter = ""
        lessonFilter = ""
        kindFilter = ""
        scheduleFilter = .all
        sortMode = .recommended
    }

    private func filterPicker<T: Hashable, Content: View>(
        label: String,
        selection: Binding<T>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(muted)
            Picker(label, selection: selection) {
                content()
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .font(.system(size: 13.5, weight: .medium))
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(paperBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func filterStringPicker(
        label: String,
        selection: Binding<String>,
        options: [(String, String)]
    ) -> some View {
        filterPicker(label: label, selection: selection) {
            ForEach(options, id: \.0) { pair in
                Text(XiaoyaTextSanitizer.clean(pair.1)).tag(pair.0)
            }
        }
    }
}

// MARK: - Add / Edit Word Modal Sheet

@MainActor
struct ChineseParentWordEditorSheet: View {
    @ObservedObject var controller: ChineseStudyController
    let existingWord: DictationWord?
    let lessons: [DictationLesson]
    let accent: Color
    let onDismiss: () -> Void

    @State private var isBatchMode: Bool = false
    @State private var batchRawText: String = ""
    @State private var text: String = ""
    @State private var pinyin: String = ""
    @State private var contextWord: String = ""
    @State private var tip: String = ""
    @State private var gradeTerm: String = "三年级上册"
    @State private var unitTag: String = ""
    @State private var lessonTag: String = ""
    @State private var selectedLessonId: String = ""
    @State private var wordKind: String = "vocab"
    @State private var confusableGroup: String = ""
    @State private var source: DictationWordSource = .dictationError
    @State private var status: DictationWordStatus = .active
    @State private var srsStage: Int = 0
    @State private var nextReviewDayText: String = ""
    @State private var pinToday: Bool = true
    @State private var showDeleteAlert: Bool = false

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk

    private var isEditing: Bool { existingWord != nil }
    private var isExercise: Bool { existingWord?.exercise != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(isEditing ? "编辑词条" : "新增词库词条")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if !isEditing {
                    Picker("录入方式", selection: $isBatchMode) {
                        Text("单条录入").tag(false)
                        Text("批量粘贴").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
            }

            XiaoyaHairlineDivider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    if !isEditing && isBatchMode {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("批量词语（支持换行、逗号、顿号或序号分隔，自动补全拼音）")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(muted)
                            TextEditor(text: $batchRawText)
                                .font(.system(size: 15))
                                .frame(minHeight: 110)
                                .padding(8)
                                .background(XiaoyaPalette.stagePaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ink.opacity(0.10), lineWidth: 1))
                        }
                    } else {
                        HStack(spacing: 12) {
                            editorField("词语", placeholder: "例如：人云亦云", text: $text, disabled: isExercise)
                            editorField("拼音（留空自动补全）", placeholder: "rén yún yì yún", text: $pinyin, disabled: isExercise)
                        }
                        HStack(spacing: 12) {
                            editorField("语境/组词", placeholder: "单字时用于报词组词", text: $contextWord)
                            editorField("易错提示", placeholder: "例如：注意「亦」的笔顺", text: $tip)
                        }
                    }

                    HStack(spacing: 12) {
                        editorField("年级学期", placeholder: "三年级上册", text: $gradeTerm)
                        editorField("单元分类", placeholder: "第一单元", text: $unitTag)
                        editorField("课次名称", placeholder: "例如：花的学校", text: $lessonTag)
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("词条类型")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(muted)
                            Picker("词条类型", selection: $wordKind) {
                                Text("词语").tag("vocab")
                                Text("识字注音").tag("pinyin_char")
                                Text("成语/四字").tag("idiom")
                                Text("多音字").tag("polyphone")
                                Text("易混词").tag("confusable")
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }

                        if !isEditing {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("来源标记")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(muted)
                                Picker("来源标记", selection: $source) {
                                    Text("默写错词").tag(DictationWordSource.dictationError)
                                    Text("作业/手录").tag(DictationWordSource.homeworkPinyin)
                                    Text("课表导入").tag(DictationWordSource.lessonImport)
                                    Text("伴读生词").tag(DictationWordSource.readingBook)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("学习状态")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(muted)
                                Picker("学习状态", selection: $status) {
                                    Text("复习中").tag(DictationWordStatus.active)
                                    Text("已掌握").tag(DictationWordStatus.mastered)
                                    Text("已剔除").tag(DictationWordStatus.ignored)
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                        }

                        if !lessons.isEmpty && !isEditing {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("关联课次（可选）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(muted)
                                Picker("关联课次", selection: $selectedLessonId) {
                                    Text("不绑定课次").tag("")
                                    ForEach(lessons) { ls in
                                        Text(ChineseStudyController.formattedLessonDisplayTitle(ls)).tag(ls.id)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                        }

                        Spacer()
                    }

                    if isEditing {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("艾宾浩斯轮次 (Stage \(srsStage))")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(muted)
                                Stepper("第 \(srsStage + 1) 轮", value: $srsStage, in: 0...6)
                                    .font(.system(size: 14, weight: .medium))
                            }
                            editorField("下次复习日 (YYYY-MM-DD)", placeholder: controller.snapshot.day.rawValue, text: $nextReviewDayText)
                        }
                    }

                    Toggle(isOn: $pinToday) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("加入今日默写列表（P0 必出）")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ink)
                            Text("开启后今天一定会出现在默写清单里，不受每日复习上限截断")
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                        }
                    }
                    .toggleStyle(.switch)
                    .tint(accent)
                    .padding(.top, 4)
                }
                .padding(.vertical, 2)
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 10) {
                if let existing = existingWord {
                    Button(role: .destructive) {
                        showDeleteAlert = true
                    } label: {
                        Label("删除词语", systemImage: "trash")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                    .alert("确认删除「\(XiaoyaTextSanitizer.clean(existing.text))」？", isPresented: $showDeleteAlert) {
                        Button("取消", role: .cancel) {}
                        Button("确认删除", role: .destructive) {
                            Task {
                                let ok = await controller.parentDeleteWord(wordId: existing.id, wordText: existing.text)
                                if ok { onDismiss() }
                            }
                        }
                    }
                }

                Spacer()

                Button("取消") {
                    onDismiss()
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                Button {
                    save()
                } label: {
                    Text(isEditing ? "保存修改" : (pinToday ? "保存并加入今日默写" : "保存到词库"))
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(controller.isMutatingParentWords || !canSave)
            }
        }
        .padding(22)
        .frame(width: 600, height: isEditing ? 490 : 470)
        .background(XiaoyaPalette.cardSurface)
        .onAppear {
            if let w = existingWord {
                text = w.text
                pinyin = w.pinyin
                contextWord = w.contextWord
                tip = w.tip
                gradeTerm = w.gradeTerm
                unitTag = w.unitTag
                lessonTag = w.lessonTag
                wordKind = w.wordKind.isEmpty ? "vocab" : w.wordKind
                confusableGroup = w.confusableGroup
                status = w.status
                srsStage = w.srsStage
                nextReviewDayText = w.nextReviewDay?.rawValue ?? ""
                pinToday = (w.pinnedDay == controller.snapshot.day)
            }
        }
    }

    private var canSave: Bool {
        if !isEditing && isBatchMode {
            return !batchRawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        let today = controller.snapshot.day
        if let existing = existingWord {
            let trimmedNext = nextReviewDayText.trimmingCharacters(in: .whitespacesAndNewlines)
            var patch = PlatformChineseStudyWordPatchRequest(
                text: isExercise ? nil : text.trimmingCharacters(in: .whitespacesAndNewlines),
                pinyin: isExercise ? nil : pinyin.trimmingCharacters(in: .whitespacesAndNewlines),
                contextWord: contextWord.trimmingCharacters(in: .whitespacesAndNewlines),
                tip: tip.trimmingCharacters(in: .whitespacesAndNewlines),
                gradeTerm: gradeTerm.trimmingCharacters(in: .whitespacesAndNewlines),
                unitTag: unitTag.trimmingCharacters(in: .whitespacesAndNewlines),
                lessonTag: lessonTag.trimmingCharacters(in: .whitespacesAndNewlines),
                wordKind: wordKind,
                confusableGroup: confusableGroup.trimmingCharacters(in: .whitespacesAndNewlines),
                status: status.rawValue,
                srsStage: srsStage,
                nextReviewDay: trimmedNext.isEmpty ? nil : trimmedNext,
                pinnedDay: pinToday ? today.rawValue : ""
            )
            if status == .ignored {
                patch.pinnedDay = ""
            }
            Task {
                let ok = await controller.parentUpdateWord(
                    wordId: existing.id,
                    patch: patch,
                    successMessage: "已保存「\(XiaoyaTextSanitizer.clean(text.isEmpty ? existing.text : text))」"
                )
                if ok { onDismiss() }
            }
        } else {
            Task {
                let ok: Bool
                if isBatchMode {
                    ok = await controller.parentAddWords(
                        rawText: batchRawText,
                        source: source,
                        pinToday: pinToday,
                        gradeTerm: gradeTerm,
                        unitTag: unitTag,
                        lessonTag: lessonTag,
                        wordKind: wordKind,
                        lessonId: selectedLessonId.isEmpty ? nil : selectedLessonId
                    )
                } else {
                    let entry = PlatformChineseStudyWordCreateEntry(
                        text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                        pinyin: pinyin.trimmingCharacters(in: .whitespacesAndNewlines),
                        contextWord: contextWord.trimmingCharacters(in: .whitespacesAndNewlines),
                        tip: tip.trimmingCharacters(in: .whitespacesAndNewlines),
                        gradeTerm: gradeTerm.trimmingCharacters(in: .whitespacesAndNewlines),
                        unitTag: unitTag.trimmingCharacters(in: .whitespacesAndNewlines),
                        lessonTag: lessonTag.trimmingCharacters(in: .whitespacesAndNewlines),
                        wordKind: wordKind,
                        confusableGroup: confusableGroup.trimmingCharacters(in: .whitespacesAndNewlines),
                        lessonId: selectedLessonId.isEmpty ? nil : selectedLessonId
                    )
                    ok = await controller.parentAddWords(
                        entries: [entry],
                        source: source,
                        pinToday: pinToday,
                        gradeTerm: gradeTerm,
                        unitTag: unitTag,
                        lessonTag: lessonTag,
                        wordKind: wordKind,
                        lessonId: selectedLessonId.isEmpty ? nil : selectedLessonId
                    )
                }
                if ok { onDismiss() }
            }
        }
    }

    private func editorField(
        _ title: String,
        placeholder: String,
        text: Binding<String>,
        disabled: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(muted)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5, weight: .medium))
                .disabled(disabled)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    disabled ? XiaoyaPalette.subtleSurface : XiaoyaPalette.stagePaper,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(ink.opacity(0.10), lineWidth: 1))
        }
    }
}

// MARK: - Today Dictation Queue Preview & Pinned Control Sheet

@MainActor
struct ChineseTodayDictationQueueSheet: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color
    let onStartDictation: () -> Void
    let onPrintWorksheet: () -> Void
    let onDismiss: () -> Void

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk

    var body: some View {
        let pinned = controller.pinnedWordsForToday
        let workout = controller.activeDictationWorkout
        let lessonLabels = controller.activeLessonPreviewLabels
        let reviewItems = controller.activeDueReviewPreviewItems

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("今日默写单构成预览")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("共 \(workout.count) 题 · 家长指定必默 \(pinned.count) 题 · 课表新词 \(lessonLabels.count) 题 · 到期复习 \(reviewItems.count) 题")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(muted)
                }
                Spacer()
                Button("关闭") { onDismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            if !pinned.isEmpty {
                Toggle(isOn: $controller.onlyPinnedDictationMode) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("仅默「今日必默」词（专项抽测模式）")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ink)
                        Text("开启后只默家长挑出的 \(pinned.count) 个词，不混入今日课表与其他复习词")
                            .font(.system(size: 13))
                            .foregroundStyle(muted)
                    }
                }
                .toggleStyle(.switch)
                .tint(accent)
            }

            XiaoyaHairlineDivider()

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // Section 1: P0 Pinned Words
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("P0 · 家长指定今日必默 (\(pinned.count))", systemImage: "pin.fill")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                            Spacer()
                            if !pinned.isEmpty {
                                Button("清空必默") {
                                    let ids = pinned.map(\.id)
                                    Task {
                                        _ = await controller.parentBatchActionWords(
                                            action: "unpin_today",
                                            wordIds: ids,
                                            successMessage: "已清空今日必默列表"
                                        )
                                    }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .disabled(controller.isMutatingParentWords)
                            }
                        }

                        if pinned.isEmpty {
                            Text("暂未手动挑词。在词库中筛选并勾选词语，点「加入今日默写」即可固定到此处。")
                                .font(.system(size: 13.5))
                                .foregroundStyle(muted)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 165), spacing: 8)], spacing: 8) {
                                ForEach(pinned) { word in
                                    HStack(spacing: 6) {
                                        Text(XiaoyaTextSanitizer.clean(word.text))
                                            .font(.custom("STKaiti", size: 19).weight(.bold))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                        Spacer(minLength: 2)
                                        Button {
                                            Task {
                                                _ = await controller.parentUpdateWord(
                                                    wordId: word.id,
                                                    patch: PlatformChineseStudyWordPatchRequest(action: "unpin_today"),
                                                    successMessage: "已移出「\(XiaoyaTextSanitizer.clean(word.text))」"
                                                )
                                            }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(muted)
                                        }
                                        .buttonStyle(.plain)
                                        .xiaoyaPointerHover()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(XiaoyaPalette.stagePaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent.opacity(0.28), lineWidth: 1))
                                }
                            }
                        }
                    }

                    if !controller.onlyPinnedDictationMode {
                        XiaoyaHairlineDivider()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("P1 / P2 · 自动排入的本课与到期复习 (\(max(0, workout.count - pinned.count)))")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            let autoWords = workout.words.filter { !$0.isPinned }
                            if autoWords.isEmpty && workout.pinyin.isEmpty && workout.polyphones.isEmpty {
                                Text("今天暂无其他自动排入词语")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(muted)
                            } else {
                                Text(autoWords.map { XiaoyaTextSanitizer.clean($0.text) }.joined(separator: "、"))
                                    .font(.system(size: 14))
                                    .foregroundStyle(muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 10) {
                Button {
                    onPrintWorksheet()
                } label: {
                    Label("打印默写纸", systemImage: "printer")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                .disabled(controller.activeDictationItems.isEmpty)

                Spacer()

                Button {
                    onStartDictation()
                } label: {
                    Label("开始默写 (\(workout.count) 题)", systemImage: "play.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(workout.count == 0)
            }
        }
        .padding(22)
        .frame(width: 620, height: 480)
        .background(XiaoyaPalette.cardSurface)
    }
}
