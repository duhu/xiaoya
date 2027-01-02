import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore
import XiaoyaDeskCapture
import XiaoyaPlatform
import XiaoyaUI

/// Shared destination context for the unified English word adder across:
/// 1) Wordbook / Vocabulary Library ("添加词汇")
/// 2) Dictation Calendar & Parent Management ("排入词汇")
/// 3) Mistake Notebook ("收录错词")
enum EnglishWordAddDestination: Equatable, Sendable {
    case wordbook(initialBookCode: String = "", initialUnitTag: String = "")
    case calendarDay(String)
    case mistakes
}

private enum EnglishWordAddInputTab: String, CaseIterable, Identifiable {
    case pick
    case type
    case photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pick: return "从词库选词"
        case .type: return "输入 / 批量"
        case .photo: return "拍照 / 选图"
        }
    }

    var symbol: String {
        switch self {
        case .pick: return "magnifyingglass"
        case .type: return "text.badge.plus"
        case .photo: return "camera.viewfinder"
        }
    }
}

struct EnglishWordAddSheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let destination: EnglishWordAddDestination
    var onCompleted: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @AppStorage("xiaoya.eng.lastImportTarget") private var lastImportTarget: String = ""

    // Active input tab
    @State private var activeTab: EnglishWordAddInputTab

    // Wordbook target state (used by .wordbook, and optional for new words in .calendarDay)
    @State private var targetSelection: String = "" // "__new__", "__personal__", "wb:<id>", "code:<code>"
    @State private var newBookTitle: String = ""
    @State private var unitTag: String = ""
    @State private var masteryLevel: String = "four_skills"
    @State private var addToTodayCalendar: Bool = false

    // Tab 1: Pick from library (personal + visible wordbooks)
    @State private var searchText: String = ""
    @State private var searchEntries: [EnglishCalendarWordPage.Entry] = []
    @State private var searchTotal: Int = 0
    @State private var isSearching: Bool = false
    @State private var searchError: String? = nil
    @State private var pageRequest: Int = 0
    @State private var loadedQuery: String? = nil
    @State private var pickedEntries: [EnglishCalendarWordPage.Entry] = []

    // Tab 2: Type / batch paste
    @State private var rawLines: String = ""

    // Tab 3: Local image OCR
    @State private var isExtractingImages: Bool = false
    @State private var photoExtractNotice: String? = nil
    @State private var photoExtractIsError: Bool = false
    @State private var inlineCandidates: [EnglishExtractedWordSelection] = []

    // Submission state
    @State private var isSubmitting: Bool = false
    @State private var submitError: String? = nil

    init(
        controller: EnglishStudyController,
        accent: Color,
        destination: EnglishWordAddDestination,
        onCompleted: (() -> Void)? = nil
    ) {
        self.controller = controller
        self.accent = accent
        self.destination = destination
        self.onCompleted = onCompleted
        switch destination {
        case .wordbook:
            _activeTab = State(initialValue: .type)
        case .calendarDay, .mistakes:
            _activeTab = State(initialValue: .pick)
        }
    }

    // MARK: - Computed Helpers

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

    private var pickedNormalizedSet: Set<String> {
        Set(pickedEntries.map(\.normalizedWord))
    }

    private var existingMistakeSet: Set<String> {
        Set(controller.mistakeWords.map(\.normalizedWord))
    }

    private var parsedTypedLines: [String] {
        rawLines
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var selectedPhotoCandidates: [EnglishExtractedWordSelection] {
        inlineCandidates.filter(\.isSelected)
    }

    private var totalPreparedCount: Int {
        pickedEntries.count + parsedTypedLines.count + selectedPhotoCandidates.count
    }

    private var needsNewBookTitle: Bool {
        switch destination {
        case .wordbook:
            return targetSelection == "__new__" && newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .calendarDay:
            let hasNewWords = !parsedTypedLines.isEmpty || !selectedPhotoCandidates.isEmpty
            return hasNewWords && targetSelection == "__new__" && newBookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .mistakes:
            return false
        }
    }

    private var canSubmit: Bool {
        !isSubmitting && !isExtractingImages && totalPreparedCount > 0 && !needsNewBookTitle
    }

    private var headerTitle: String {
        switch destination {
        case .wordbook:
            return "添加词汇"
        case let .calendarDay(day):
            return "排入词汇到 \(day)"
        case .mistakes:
            return "收录错词"
        }
    }

    private var headerSubtitle: String {
        switch destination {
        case .wordbook:
            return "可从已有词库挑选、批量输入或拍照识词；自动补全音标、音节和美音"
        case .calendarDay:
            return "从词库挑选已有词，或直接输入/拍照录入新词，一步排入当日默写与学习计划"
        case .mistakes:
            return "从词库挑选、批量输入或拍照收录；自动补全音标释义并开启 7 次巩固，不增加错误次数"
        }
    }

    private var submitButtonTitle: String {
        if isSubmitting {
            return "正在处理…"
        }
        let suffix = totalPreparedCount > 0 ? "（\(totalPreparedCount) 词）" : ""
        switch destination {
        case .wordbook:
            if addToTodayCalendar {
                return "添加并排入今日\(suffix)"
            }
            return "确认添加\(suffix)"
        case let .calendarDay(day):
            return "排入 \(day)\(suffix)"
        case .mistakes:
            return "收录到错题本\(suffix)"
        }
    }

    private var quickCreateSearchCandidate: String? {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSearching else { return nil }
        let normalized = trimmed
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
        let hasAsciiLetter = normalized.unicodeScalars.contains {
            ($0.value >= 97 && $0.value <= 122)
        }
        guard hasAsciiLetter else { return nil }
        let exactHit = searchEntries.contains { $0.normalizedWord == normalized }
        return exactHit ? nil : trimmed
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            destinationContextStrip
            inputTabBar

            Group {
                switch activeTab {
                case .pick:
                    pickFromLibraryTab
                case .type:
                    typeAndBatchTab
                case .photo:
                    photoExtractTab
                }
            }
            .frame(minHeight: 280, maxHeight: 330, alignment: .top)

            if let submitError, !submitError.isEmpty {
                Text(submitError)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
            }

            XiaoyaHairlineDivider()
            footerActionBar
        }
        .padding(22)
        .frame(width: 610)
        .background(XiaoyaPalette.stagePaper)
        .disabled(isSubmitting)
        .interactiveDismissDisabled(isSubmitting)
        .onAppear {
            configureInitialTarget()
        }
        .onChange(of: controller.ownerKey) { _, _ in
            dismiss()
        }
    }

    // MARK: - Header & Destination Context

    private var headerBar: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(headerSubtitle)
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            Button("取消") { dismiss() }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var destinationContextStrip: some View {
        switch destination {
        case .wordbook:
            wordbookTargetCard(showTodayCalendarToggle: true, labelPrefix: "保存到")
        case let .calendarDay(day):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Label("目标计划日：\(day)", systemImage: "calendar.badge.plus")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    Spacer()
                    Text("自动同步至作业塔与三轨日历")
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                if activeTab != .pick {
                    wordbookTargetCard(showTodayCalendarToggle: false, labelPrefix: "新词归入")
                }
            }
            .padding(10)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(accent.opacity(0.20), lineWidth: 1)
            )
        case .mistakes:
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                Text("收录后立即安排错词 7 次巩固曲线（掌握后自动移出），不增加历史错误次数。")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(XiaoyaPalette.statusCoral.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(XiaoyaPalette.statusCoral.opacity(0.24), lineWidth: 1)
            )
        }
    }

    private func wordbookTargetCard(showTodayCalendarToggle: Bool, labelPrefix: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(labelPrefix)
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

                VStack(alignment: .leading, spacing: 4) {
                    Text("分组/单元（选填）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    HStack(spacing: 6) {
                        TextField("如 绘本1 / Unit 3", text: $unitTag)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 145)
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

                Spacer(minLength: 4)

                if showTodayCalendarToggle {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("日历联动")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Toggle("加入今日日历", isOn: $addToTodayCalendar)
                            .toggleStyle(.checkbox)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    }
                }
            }

            if targetSelection == "__new__" {
                HStack(spacing: 8) {
                    Text("新词本名称")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如：期中重点词 / 牛津树生词", text: $newBookTitle)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                }
            }
        }
    }

    // MARK: - Unified 3-Tab Switcher

    private var inputTabBar: some View {
        HStack(spacing: 6) {
            ForEach(EnglishWordAddInputTab.allCases) { tab in
                let active = activeTab == tab
                let badgeCount = countBadge(for: tab)
                Button {
                    activeTab = tab
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 13, weight: .semibold))
                        Text(tab.title)
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: active ? .bold : .medium))
                        if badgeCount > 0 {
                            Text("\(badgeCount)")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .foregroundStyle(active ? .white : XiaoyaAccentContrast(accent).onPaper)
                                .background(active ? accent : accent.opacity(0.15), in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                    .background(active ? XiaoyaPalette.cardSurface : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? accent.opacity(0.35) : .clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func countBadge(for tab: EnglishWordAddInputTab) -> Int {
        switch tab {
        case .pick: return pickedEntries.count
        case .type: return parsedTypedLines.count
        case .photo: return selectedPhotoCandidates.count
        }
    }

    // MARK: - Tab 1: Pick From Library

    private var pickFromLibraryTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("搜索英文或中文释义（个人词库 + 可见词书）", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                if !searchText.isEmpty {
                    Button("清空") { searchText = "" }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            if !pickedEntries.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("已从词库勾选 \(pickedEntries.count) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        Spacer()
                        Button("清空勾选") { pickedEntries.removeAll() }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pickedEntries) { item in
                                HStack(spacing: 5) {
                                    Text(item.word)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                    Button {
                                        pickedEntries.removeAll { $0.normalizedWord == item.normalizedWord }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 13))
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(XiaoyaPalette.cardSurface, in: Capsule())
                                .overlay(Capsule().strokeBorder(accent.opacity(0.30), lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let newCandidate = quickCreateSearchCandidate {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("词库里没有「\(newCandidate)」，可直接作为新词录入并自动补全释义")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .lineLimit(1)
                    Spacer()
                    Button("直接录入新词 →") {
                        appendQuickNewWord(newCandidate)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
            }

            HStack {
                Text("词库结果 · \(searchEntries.count) / \(searchTotal) 词（可多选）")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 0) {
                    ForEach(searchEntries) { entry in
                        let isPicked = pickedNormalizedSet.contains(entry.normalizedWord)
                        let alreadyMistake = destination == .mistakes && existingMistakeSet.contains(entry.normalizedWord)
                        Button {
                            togglePicked(entry)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isPicked ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isPicked ? accent : XiaoyaPalette.tertiaryInk)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(entry.word)
                                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.ink)
                                        if alreadyMistake {
                                            Text("已在错题本")
                                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .foregroundStyle(XiaoyaPalette.statusCoral)
                                                .background(XiaoyaPalette.statusCoral.opacity(0.12), in: Capsule())
                                        }
                                    }
                                    Text("\(entry.zhSummary.isEmpty ? "（无释义）" : entry.zhSummary) · \(entry.masteryLevel == "three_skills" ? "三会" : "四会") · \(entry.source)")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                            .background(isPicked ? accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        XiaoyaHairlineDivider()
                    }
                    if isSearching {
                        ProgressView().controlSize(.small).padding()
                    } else if let searchError {
                        VStack(spacing: 6) {
                            Text(searchError)
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.statusCoral)
                            Button("重新查询") { pageRequest += 1 }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding()
                    } else if searchEntries.isEmpty {
                        VStack(spacing: 8) {
                            Text("没有匹配的词，可切换到「输入 / 批量」或「拍照 / 选图」直接录入新词。")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                            Button("切到输入新词") {
                                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    appendQuickNewWord(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
                                } else {
                                    activeTab = .type
                                }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding(.vertical, 24)
                    } else if searchEntries.count < searchTotal {
                        Button("加载更多") { pageRequest += 1 }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(6)
            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
            )
            .task(id: pageRequest) {
                await performLibrarySearch(reset: loadedQuery != searchText || searchEntries.isEmpty)
            }
            .id(searchText)
        }
    }

    // MARK: - Tab 2: Type & Batch Paste

    private var typeAndBatchTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("新词默认级别")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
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
                            .padding(.vertical, 5)
                            .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                            .background(active ? accent.opacity(0.14) : XiaoyaPalette.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("单词清单（每行一词，中文可留空自动补全；也支持逗号或 Tab 分隔释义与级别）")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                TextEditor(text: $rawLines)
                    .font(XiaoyaType.mono(XiaoyaType.body, weight: .regular))
                    .frame(minHeight: 185, maxHeight: 220)
                    .padding(8)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
                    )
                Text("示例：astronaut   或   astronaut, 宇航员   或   planetarium, 天文馆, 三会")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
    }

    // MARK: - Tab 3: Photo & Image OCR

    private var photoExtractTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("拍照 / 上传图片识词")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("拍课本单词表、试卷、绘本或选本机照片（最多 4 张），自动识别后勾选录入")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    dismiss()
                    controller.openPhotoWordExtractWorkbench(destination: resolvedWorkbenchDestination)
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
            .padding(12)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [5, 3]))
            )

            if let notice = photoExtractNotice, !notice.isEmpty {
                Text(notice)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(photoExtractIsError ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
            }

            if !inlineCandidates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text("已识别 \(inlineCandidates.count) 词，已勾选 \(selectedPhotoCandidates.count) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                        Button("全选") {
                            for idx in inlineCandidates.indices { inlineCandidates[idx].isSelected = true }
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

                        Button("仅选新词") {
                            for idx in inlineCandidates.indices {
                                inlineCandidates[idx].isSelected = !inlineCandidates[idx].alreadyInMyWords
                            }
                        }
                        .buttonStyle(.plain)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

                        Button("清空勾选") {
                            for idx in inlineCandidates.indices { inlineCandidates[idx].isSelected = false }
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
                    .frame(maxHeight: 175)
                }
                .padding(10)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                )
            } else if !isExtractingImages {
                VStack(spacing: 6) {
                    Image(systemName: "photo.stack")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    Text("点击上方「选图片识词」直接上传本机照片，或点「拍照 / 手机扫码」用摄像头或手机拍单词表。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Footer

    private var footerActionBar: some View {
        HStack(spacing: 12) {
            if isSubmitting {
                ProgressView().controlSize(.small)
            }
            Text(footerSummaryText)
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .lineLimit(1)
            Spacer()
            Button(submitButtonTitle) {
                Task { await submitAll() }
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .keyboardShortcut(.defaultAction)
            .disabled(!canSubmit)
        }
    }

    private var footerSummaryText: String {
        var parts: [String] = []
        if !pickedEntries.isEmpty { parts.append("词库 \(pickedEntries.count)") }
        if !parsedTypedLines.isEmpty { parts.append("输入 \(parsedTypedLines.count)") }
        if !selectedPhotoCandidates.isEmpty { parts.append("识图 \(selectedPhotoCandidates.count)") }
        if parts.isEmpty {
            return "可跨标签组合勾选，点击右侧按钮一次性提交"
        }
        return "待提交：" + parts.joined(separator: " + ")
    }

    private var resolvedWorkbenchDestination: EnglishWordAddDestination {
        switch destination {
        case .wordbook:
            let code = selectedWordbook?.code ?? ""
            return .wordbook(initialBookCode: code, initialUnitTag: unitTag)
        case let .calendarDay(day):
            return .calendarDay(day)
        case .mistakes:
            return .mistakes
        }
    }

    // MARK: - Actions

    private func configureInitialTarget() {
        switch destination {
        case let .wordbook(initialBookCode, initialUnitTag):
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
        case .calendarDay:
            targetSelection = "__personal__"
        case .mistakes:
            targetSelection = "__personal__"
        }
    }

    private func togglePicked(_ entry: EnglishCalendarWordPage.Entry) {
        if let idx = pickedEntries.firstIndex(where: { $0.normalizedWord == entry.normalizedWord }) {
            pickedEntries.remove(at: idx)
        } else {
            pickedEntries.append(entry)
        }
    }

    private func appendQuickNewWord(_ word: String) {
        let existing = parsedTypedLines
        if !existing.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
            if rawLines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                rawLines = word
            } else {
                rawLines = rawLines.trimmingCharacters(in: .newlines) + "\n" + word
            }
        }
        activeTab = .type
    }

    private func performLibrarySearch(reset: Bool) async {
        if reset {
            searchEntries = []
            searchTotal = 0
        }
        isSearching = true
        searchError = nil
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            if reset && !searchText.isEmpty {
                try await Task.sleep(for: .milliseconds(250))
            }
            let page = try await controller.searchCalendarWords(searchText, offset: searchEntries.count)
            try Task.checkCancellation()
            loadedQuery = searchText
            searchEntries.append(contentsOf: page.entries)
            searchTotal = page.total
        } catch {
            if !Task.isCancelled {
                searchError = error.localizedDescription
            }
        }
    }

    private func formattedImportLine(for entry: EnglishCalendarWordPage.Entry) -> String {
        let levelText = entry.masteryLevel == "three_skills" ? "三会" : "四会"
        let cleanZh = entry.zhSummary
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "，", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanZh.isEmpty {
            return "\(entry.word), , \(levelText)"
        }
        return "\(entry.word), \(cleanZh), \(levelText)"
    }

    private func combinedExtraLines() -> String {
        let lines = parsedTypedLines + selectedPhotoCandidates.map(\.formattedImportLine)
        return lines.joined(separator: "\n")
    }

    private func submitAll() async {
        guard canSubmit else { return }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        let extraLines = combinedExtraLines()
        let cleanUnit = unitTag.trimmingCharacters(in: .whitespacesAndNewlines)

        switch destination {
        case .wordbook:
            let pickedLines = pickedEntries.map { formattedImportLine(for: $0) }
            let allLines = (pickedLines + parsedTypedLines + selectedPhotoCandidates.map(\.formattedImportLine))
                .joined(separator: "\n")
            let addDay = addToTodayCalendar ? (controller.snapshot?.day ?? EnglishStudyController.todayDayKeyString) : nil
            let ok = await submitToWordbookOrPersonal(lines: allLines, cleanUnit: cleanUnit, addToDay: addDay)
            if ok {
                onCompleted?()
                dismiss()
            } else {
                submitError = controller.statusBanner ?? "添加失败，请重试。"
            }

        case let .calendarDay(day):
            var allOk = true
            if !pickedEntries.isEmpty {
                let pinned = await controller.pinCalendarWords(ids: pickedEntries.map(\.id), day: day)
                if !pinned {
                    allOk = false
                    submitError = controller.statusBanner ?? "排入词库已有词失败。"
                }
            }
            if allOk && !extraLines.isEmpty {
                let imported = await submitToWordbookOrPersonal(lines: extraLines, cleanUnit: cleanUnit, addToDay: day)
                if !imported {
                    allOk = false
                    submitError = controller.statusBanner ?? "录入新词并排入日期失败。"
                }
            }
            if allOk {
                onCompleted?()
                dismiss()
            }

        case .mistakes:
            do {
                _ = try await controller.batchAddMistakes(
                    wordIds: pickedEntries.map(\.id),
                    lines: extraLines,
                    masteryLevel: masteryLevel
                )
                onCompleted?()
                dismiss()
            } catch is CancellationError {
                dismiss()
            } catch {
                submitError = error.localizedDescription
            }
        }
    }

    private func submitToWordbookOrPersonal(lines: String, cleanUnit: String, addToDay: String?) async -> Bool {
        if targetSelection == "__new__" {
            if let wb = await controller.appendToCustomWordbook(
                existingBookId: nil,
                newBookTitle: newBookTitle,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: masteryLevel,
                addToDay: addToDay
            ) {
                if case .wordbook = destination { lastImportTarget = "wb:\(wb.id)" }
                return true
            }
            return false
        } else if targetSelection.hasPrefix("wb:") {
            let bid = String(targetSelection.dropFirst(3))
            if let wb = await controller.appendToCustomWordbook(
                existingBookId: bid,
                newBookTitle: nil,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: masteryLevel,
                addToDay: addToDay
            ) {
                if case .wordbook = destination { lastImportTarget = "wb:\(wb.id)" }
                return true
            }
            return false
        } else {
            let bookCode = targetSelection.hasPrefix("code:") ? String(targetSelection.dropFirst(5)) : ""
            let ok = await controller.importCustomWords(
                tagBook: bookCode,
                tagUnit: cleanUnit,
                lines: lines,
                masteryLevel: masteryLevel,
                addToDay: addToDay
            )
            if ok, case .wordbook = destination { lastImportTarget = targetSelection }
            return ok
        }
    }

    // MARK: - Local Image OCR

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
                for idx in items.indices where items[idx].masteryLevel != "three_skills" {
                    items[idx].masteryLevel = masteryLevel
                }
                inlineCandidates = items
                photoExtractIsError = false
                photoExtractNotice = "已识别 \(items.count) 个单词，请勾选需要录入的词汇后点击右下角确认。"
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
