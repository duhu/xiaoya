import AppKit
import SwiftUI

// MARK: - Daily Local Quick-Tasks Store (Auto-Resets Each Day)

private struct LocalQuickTask: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var title: String
    var subject: String
    var completed: Bool
}

private enum DailyLocalTasksStore {
    private static let dateKey = "xiaoya.nativeTodayTasks.localDate"
    private static let itemsKey = "xiaoya.nativeTodayTasks.localItems"

    static func load() -> [LocalQuickTask] {
        let today = todayKey()
        guard UserDefaults.standard.string(forKey: dateKey) == today,
              let data = UserDefaults.standard.data(forKey: itemsKey),
              let decoded = try? JSONDecoder().decode([LocalQuickTask].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ items: [LocalQuickTask]) {
        UserDefaults.standard.set(todayKey(), forKey: dateKey)
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: itemsKey)
        }
    }

    private static func todayKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

// MARK: - Redesigned Liquid Glass Today Tasks Widget (Filter + Local Quick-Add + Pomodoro Handoff)

struct NativeGlassTodayTasksWidget: View {
    private struct DisplayTask: Identifiable, Equatable {
        let id: String
        let title: String
        let subject: String
        let completed: Bool
        let appId: String?
        let isLocal: Bool
    }

    let tasks: [NativeTaskItem]
    let accent: Color
    private var buttonContrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    let onToggleTask: (String, Bool) -> Void
    let onLocalTaskCompleted: ((String) -> Void)?
    let onAllTasksCompleted: (() -> Void)?
    let onStartFocusForTask: ((String) -> Void)?
    let onOpenApp: (String, String?) -> Void

    @State private var localTasks: [LocalQuickTask] = DailyLocalTasksStore.load()
    @State private var selectedSubject: String = "全部"
    @State private var isAddingLocalTask: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftSubject: String = "自建"
    @State private var hoveredTaskId: String? = nil

    private let quickSubjects = ["自建", "语文", "数学", "英语", "阅读"]

    init(
        tasks: [NativeTaskItem],
        accent: Color,
        onToggleTask: @escaping (String, Bool) -> Void,
        onLocalTaskCompleted: ((String) -> Void)? = nil,
        onAllTasksCompleted: (() -> Void)? = nil,
        onStartFocusForTask: ((String) -> Void)? = nil,
        onOpenApp: @escaping (String, String?) -> Void
    ) {
        self.tasks = tasks
        self.accent = accent
        self.onToggleTask = onToggleTask
        self.onLocalTaskCompleted = onLocalTaskCompleted
        self.onAllTasksCompleted = onAllTasksCompleted
        self.onStartFocusForTask = onStartFocusForTask
        self.onOpenApp = onOpenApp
    }

    private var mergedTasks: [DisplayTask] {
        let remote = tasks.map {
            DisplayTask(id: $0.id, title: $0.title, subject: $0.subject, completed: $0.completed, appId: $0.appId, isLocal: false)
        }
        let local = localTasks.map {
            DisplayTask(id: $0.id, title: $0.title, subject: $0.subject, completed: $0.completed, appId: nil, isLocal: true)
        }
        let all = remote + local
        return all.filter { !$0.completed } + all.filter { $0.completed }
    }

    private var availableSubjects: [String] {
        var seen = Set<String>()
        var list: [String] = []
        for t in mergedTasks {
            if seen.insert(t.subject).inserted {
                list.append(t.subject)
            }
        }
        return list
    }

    private var filteredTasks: [DisplayTask] {
        guard selectedSubject != "全部", availableSubjects.contains(selectedSubject) else {
            return mergedTasks
        }
        return mergedTasks.filter { $0.subject == selectedSubject }
    }

    @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
    @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass

    var body: some View {
        let all = mergedTasks
        let doneCount = all.filter(\.completed).count
        let totalCount = all.count
        let progress = totalCount == 0 ? 0.0 : Double(doneCount) / Double(totalCount)
        let isAllClear = totalCount > 0 && doneCount == totalCount

        XiaoyaWidgetCardShell(surface: .glass) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .stroke(widgetPrimaryInk.opacity(0.12), lineWidth: 2.8)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(accent, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.25), value: progress)
                        Image(systemName: isAllClear ? "checkmark" : "checklist")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(accent)
                    }
                    .frame(width: 26, height: 26)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("今日学习任务")
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundStyle(widgetPrimaryInk)
                        if totalCount > 0 {
                            Text(isAllClear ? "全部完成啦，真棒！" : "还剩 \(totalCount - doneCount) 项待完成")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(isAllClear ? accent : widgetSecondaryInk)
                        }
                    }

                    Spacer(minLength: 4)

                    Text("\(doneCount)/\(totalCount)")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(isAllClear ? accent : widgetPrimaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background((isAllClear ? accent : widgetPrimaryInk).opacity(0.10), in: Capsule())

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isAddingLocalTask.toggle()
                        }
                    } label: {
                        Image(systemName: isAddingLocalTask ? "xmark" : "plus")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(isAddingLocalTask ? widgetSecondaryInk : (isDarkGlass ? accent : buttonContrast.onMaterial))
                            .frame(width: 28, height: 28)
                            .background((isAddingLocalTask ? widgetPrimaryInk : accent).opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help(isAddingLocalTask ? "收起添加栏" : "快速记一条今日任务")
                }

            if isAddingLocalTask {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        TextField("输入今日小目标，如：口算 20 题…", text: $draftTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .onSubmit { commitLocalTask() }

                        Button("添加") {
                            commitLocalTask()
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(buttonContrast.onFill)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? accent.opacity(0.4) : accent,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack(spacing: 5) {
                        ForEach(quickSubjects, id: \.self) { subj in
                            let active = (draftSubject == subj)
                            let col = subjectColor(subj)
                            Button(subj) {
                                draftSubject = subj
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(active ? col.opacity(0.22) : Color.primary.opacity(0.06), in: Capsule())
                            .foregroundStyle(active ? subjectColor(subj, foreground: true) : .secondary)
                        }
                    }
                }
                .padding(9)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if availableSubjects.count >= 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        filterPill("全部")
                        ForEach(availableSubjects, id: \.self) { subj in
                            filterPill(subj)
                        }
                    }
                }
            }

            if filteredTasks.isEmpty {
                Spacer(minLength: 4)
                VStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 22))
                        .foregroundStyle(accent.opacity(0.85))
                    Text("今日暂无待办学习任务")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            isAddingLocalTask = true
                        }
                    } label: {
                        Label("记一条小目标", systemImage: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(accent.opacity(0.16), in: Capsule())
                            .foregroundStyle(buttonContrast.onMaterial)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        if isAllClear {
                            HStack(spacing: 7) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(accent)
                                Text("今日学习任务全部通关！")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(accent)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        ForEach(filteredTasks) { task in
                            taskRow(task)
                        }
                    }
                }
            }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func filterPill(_ title: String) -> some View {
        let active = (selectedSubject == title)
        let tint = title == "全部" ? accent : subjectColor(title)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedSubject = title
            }
        } label: {
            HStack(spacing: 4) {
                if title != "全部" {
                    Circle().fill(tint).frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(active ? tint.opacity(0.20) : widgetPrimaryInk.opacity(0.06), in: Capsule())
            .foregroundStyle(active ? (isDarkGlass ? tint : subjectColor(title, foreground: true)) : widgetSecondaryInk)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func taskRow(_ task: DisplayTask) -> some View {
        let subjColor = subjectColor(task.subject)
        let isHovered = (hoveredTaskId == task.id)

        return HStack(spacing: 9) {
            Button {
                handleToggle(task)
            } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(task.completed ? accent : subjectColor(task.subject, foreground: true).opacity(0.75))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                    .strikethrough(task.completed)
                    .foregroundStyle(task.completed ? widgetSecondaryInk : widgetPrimaryInk)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(subjColor)
                        .frame(width: 6, height: 6)
                    Text(task.subject)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(widgetSecondaryInk)
                }
            }

            Spacer(minLength: 4)

            if !task.completed {
                if let appId = task.appId {
                    if let onStartFocusForTask {
                        Button {
                            onStartFocusForTask(task.title)
                        } label: {
                            Image(systemName: "timer")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(accent.opacity(0.14), in: Circle())
                                .foregroundStyle(isDarkGlass ? accent : buttonContrast.onMaterial)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                        .help("用桌面番茄钟专注这项任务")
                    }

                    Button {
                        onOpenApp(appId, task.id)
                    } label: {
                        Text("去学习")
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(isDarkGlass ? accent : buttonContrast.onMaterial)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                } else if let onStartFocusForTask {
                    Button {
                        onStartFocusForTask(task.title)
                    } label: {
                        Label("去专注", systemImage: "play.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.16), in: Capsule())
                            .foregroundStyle(isDarkGlass ? accent : buttonContrast.onMaterial)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help("用桌面番茄钟开始这项任务")
                }
            }

            if task.isLocal && isHovered {
                Button {
                    deleteLocalTask(id: task.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(widgetSecondaryInk)
                        .frame(width: 22, height: 22)
                        .background(widgetPrimaryInk.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("删除这条自建任务")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(
            widgetPrimaryInk.opacity(isHovered ? 0.09 : 0.05),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .onHover { inside in
            hoveredTaskId = inside ? task.id : (hoveredTaskId == task.id ? nil : hoveredTaskId)
        }
    }

    private func handleToggle(_ task: DisplayTask) {
        let nextCompleted = !task.completed
        let remainingBefore = mergedTasks.filter { !$0.completed }.count

        if task.isLocal {
            if let idx = localTasks.firstIndex(where: { $0.id == task.id }) {
                localTasks[idx].completed = nextCompleted
                DailyLocalTasksStore.save(localTasks)
            }
            if nextCompleted {
                if remainingBefore == 1 {
                    onAllTasksCompleted?()
                } else {
                    onLocalTaskCompleted?(task.title)
                }
            }
        } else {
            onToggleTask(task.id, nextCompleted)
            if nextCompleted && remainingBefore == 1 {
                onAllTasksCompleted?()
            }
        }
    }

    private func commitLocalTask() {
        let clean = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let newTask = LocalQuickTask(
            id: "local-\(UUID().uuidString.prefix(8).lowercased())",
            title: String(clean.prefix(36)),
            subject: draftSubject,
            completed: false
        )
        localTasks.insert(newTask, at: 0)
        DailyLocalTasksStore.save(localTasks)
        draftTitle = ""
        withAnimation(.snappy(duration: 0.2)) {
            isAddingLocalTask = false
        }
    }

    private func deleteLocalTask(id: String) {
        localTasks.removeAll { $0.id == id }
        DailyLocalTasksStore.save(localTasks)
    }

    private func subjectColor(_ subject: String, foreground: Bool = false) -> Color {
        switch subject {
        case "语文": return Color(red: 0.85, green: 0.36, blue: 0.26)
        case "数学": return Color(red: 0.14, green: 0.48, blue: 0.84)
        case "英语": return Color(red: 0.52, green: 0.34, blue: 0.82)
        case "阅读": return Color(red: 0.10, green: 0.62, blue: 0.45)
        default: return foreground ? buttonContrast.onMaterial : accent
        }
    }
}
