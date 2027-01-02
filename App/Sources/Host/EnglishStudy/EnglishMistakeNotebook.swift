import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct EnglishMistakeNotebook: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    private struct Editor: Identifiable {
        let id = UUID()
        let original: EnglishWordItem?
        var wasSelected = false
    }

    @State private var query = ""
    @State private var level = "all"
    @State private var selected: Set<String> = []
    @State private var editor: Editor?
    @State private var removing: EnglishWordItem?
    @State private var busy = false
    private let limit = 40

    var body: some View {
        let all = controller.mistakeWords
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = all.filter { word in
            (level == "all" || (level == "three") == word.isThreeSkills) &&
            (search.isEmpty || word.word.localizedCaseInsensitiveContains(search) || word.zhSummary.contains(search))
        }
        let chosen = all.filter { selected.contains($0.id) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("错题本 · \(all.count) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    Text("收录默写、认读和训练中的错词，也可以手动添加。掌握后自动移出。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button { editor = Editor(original: nil) } label: {
                    Label("添加单词", systemImage: "plus")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
            HStack {
                TextField("搜索英文或中文释义", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("范围", selection: $level) {
                    Text("全部").tag("all")
                    Text("四会").tag("four")
                    Text("三会").tag("three")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 195)
                Text("\(words.count) 词")
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            if !all.isEmpty {
                selectionBar(words, chosen: chosen)
                XiaoyaHairlineDivider()
            }
            if words.isEmpty {
                Text(all.isEmpty ? "暂无待巩固的错词" : "没有符合当前筛选的错词")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(words) { word in
                        row(word)
                        XiaoyaHairlineDivider()
                    }
                }
            }
        }
        .foregroundStyle(XiaoyaPalette.ink)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
        .disabled(busy)
        .onChange(of: all.map(\.id)) { _, ids in selected.formIntersection(ids) }
        .onChange(of: controller.ownerKey) { _, _ in
            selected.removeAll()
            editor = nil
            removing = nil
        }
        .sheet(item: $editor) { target in
            MistakeEditor(controller: controller, original: target.original) { id in
                if let old = target.original, target.wasSelected {
                    selected.remove(old.id)
                    selected.insert(id)
                }
                query = ""
                level = "all"
                editor = nil
            }
        }
        .alert("从错题本移除「\(removing?.word ?? "")」？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { word in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        _ = try await controller.saveMistake(.remove(id: word.id))
                    } catch is CancellationError {
                    } catch {
                        controller.showBanner(error.localizedDescription)
                    }
                }
            }
        } message: { _ in
            Text("保留个人词库和历史成绩。以后再答错时会重新收录。")
        }
    }

    private func selectionBar(_ visible: [EnglishWordItem], chosen: [EnglishWordItem]) -> some View {
        let paper = chosen.filter { !$0.isThreeSkills }
        let remaining = visible.filter { !selected.contains($0.id) }
        let capacity = max(0, limit - selected.count)
        let hidden = chosen.count - (visible.count - remaining.count)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button(remaining.count > capacity ? "选满 \(limit) 词" : "全选当前") {
                    selected.formUnion(remaining.prefix(capacity).map(\.id))
                }
                .disabled(remaining.isEmpty || capacity == 0)
                Button("清空") { selected.removeAll() }.disabled(chosen.isEmpty)
                Text("已选 \(chosen.count)/\(limit)")
                    .monospacedDigit()
                Spacer()
                Menu("开始练习 · \(chosen.count) 词") {
                    ForEach([EnglishTrainingKind.listenToZh, .enToZh, .zhToEn, .listenToEn], id: \.rawValue) { kind in
                        Button(kind.title) { practice(chosen, kind: kind) }
                    }
                }
                .fixedSize()
                .disabled(chosen.isEmpty)
                Button("纸上默写 · \(paper.count) 词") {
                    busy = true
                    Task {
                        defer { busy = false }
                        await controller.startDictation(kind: "dictation_once", wordIds: paper.map(\.id),
                                                         title: "错题本 · 纸上默写", planContext: "manual_drill")
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(paper.isEmpty)
            }
            Text((hidden > 0 ? "含筛选外已选的 \(hidden) 词。 " : "") + "三会词只参加练习，纸上默写仅包含勾选的四会词。")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
    }

    private func practice(_ words: [EnglishWordItem], kind: EnglishTrainingKind) {
        guard !words.isEmpty else { return }
        controller.openTraining(kind, explicitCards: words.map(\.asTrainingCard),
                                title: "错题本 · " + kind.title, planContext: "manual_drill")
    }

    private func row(_ word: EnglishWordItem) -> some View {
        HStack(spacing: 12) {
            Toggle(word.word, isOn: Binding(
                get: { selected.contains(word.id) },
                set: { checked in
                    if checked { selected.insert(word.id) } else { selected.remove(word.id) }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(selected.count >= limit && !selected.contains(word.id))
            Button { controller.speakWord(word.word) } label: {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("朗读 " + word.word)
            VStack(alignment: .leading, spacing: 4) {
                Text(word.word)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                Text(word.zhSummary)
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(word.isThreeSkills ? "三会" : "四会") · 累计错 \(word.wrongCount + (word.recognitionWrongCount ?? 0)) 次")
                let next = word.plannedDay ?? word.nextReviewDay
                Text(next.isEmpty ? "待排期" : "复习日 \(next)")
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .font(XiaoyaType.rounded(XiaoyaType.caption))
            Button("练这个词") { practice([word], kind: .listenToZh) }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            Button {
                editor = Editor(original: word, wasSelected: selected.contains(word.id))
            } label: {
                Image(systemName: "pencil")
            }
            .help("编辑单词和释义").accessibilityLabel("编辑 " + word.word)
            Button { removing = word } label: { Image(systemName: "trash") }
                .help("从错题本移除").accessibilityLabel("移除 " + word.word)
        }
        .padding(.vertical, 12)
    }
}

private struct MistakeEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: EnglishStudyController
    let original: EnglishWordItem?
    let saved: (String) -> Void
    @State private var word: String
    @State private var meaning: String
    @State private var level = "four_skills"
    @State private var saving = false
    @State private var errorMessage: String?

    init(controller: EnglishStudyController, original: EnglishWordItem?, saved: @escaping (String) -> Void) {
        self.controller = controller
        self.original = original
        self.saved = saved
        _word = State(initialValue: original?.word ?? "")
        _meaning = State(initialValue: original?.zhSummary ?? "")
    }

    private var spelling: String { word.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private var summary: String { meaning.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var match: EnglishWordItem? {
        let key = spelling.lowercased()
        return controller.words.first { $0.normalizedWord == key }
    }

    var body: some View {
        let existing = match
        let replacing = original.map { $0.normalizedWord != spelling.lowercased() } ?? false
        VStack(alignment: .leading, spacing: 14) {
            Text(original == nil ? "添加到错题本" : "编辑错词")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
            LabeledContent("英文") {
                TextField("单词或短语", text: $word)
                    .onChange(of: spelling.lowercased()) { _, _ in
                        if let hit = match { meaning = hit.zhSummary }
                    }
            }
            LabeledContent("中文释义") { TextField("填写中文释义", text: $meaning) }
            if original == nil && existing == nil {
                Picker("学习要求", selection: $level) {
                    Text("四会 · 可纸默").tag("four_skills")
                    Text("三会 · 只听读").tag("three_skills")
                }
                .pickerStyle(.segmented)
            } else if let target = existing ?? original {
                Text(target.masteryLevelLabel + (existing?.needsMistakeReview == true ? " · 已在错题本，保留复习进度" : ""))
            }
            VStack(alignment: .leading, spacing: 4) {
                if replacing {
                    Text("保存后将「\(original?.word ?? "")」移出错题本，原词成绩保留。")
                }
                if let existing, existing.zhSummary != summary, !existing.zhSummary.isEmpty {
                    Text("个人词库原释义为「\(existing.zhSummary)」。")
                }
                Text("释义同步到个人词库，教材和旧答卷保持原样。")
                Text("手动添加会安排错词复习，错误次数不增加。")
            }
            .font(XiaoyaType.rounded(XiaoyaType.caption))
            .foregroundStyle(XiaoyaPalette.secondaryInk)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(replacing ? "确认换词" : "保存") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(spelling.isEmpty || summary.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
        .frame(width: 465)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
    }

    private func submit() {
        let change: EnglishMistakeChange
        if let original {
            change = .edit(id: original.id, word: spelling, meaning: summary)
        } else {
            change = .add(word: spelling, meaning: summary, level: level)
        }
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                let id = try await controller.saveMistake(change)
                saved(id)
            } catch is CancellationError {
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
