import SwiftUI
import XiaoyaPlatform

/// 极简键盘录入今日作业弹窗（已移除旧版语音按钮，为下一轮统一语音体系留白；支持连续记多条）。
struct NativeHomeworkComposer: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var homework: NativeHomeworkController

    @State private var title = ""
    @State private var subject = "语文"
    @State private var error: String?
    @State private var saving = false
    @State private var pendingID = UUID().uuidString
    @State private var addedCount = 0
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("记今日作业")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                if addedCount > 0 {
                    Text("已记 \(addedCount) 项")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 0.13, green: 0.65, blue: 0.48))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Color(red: 0.13, green: 0.65, blue: 0.48).opacity(0.12), in: Capsule())
                }
            }

            // 1-tap colored subject pills matching the homework block tower
            VStack(alignment: .leading, spacing: 7) {
                Text("学科")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                    spacing: 6
                ) {
                    ForEach(PlatformHomeworkTask.subjects, id: \.self) { item in
                        let selected = (subject == item)
                        let tint = HomeworkSubjectStyle.color(for: item)
                        Button {
                            subject = item
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(tint)
                                    .frame(width: 6.5, height: 6.5)
                                Text(item)
                                    .font(.system(size: 12, weight: selected ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(selected ? tint : .primary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                selected ? tint.opacity(0.15) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? tint.opacity(0.55) : Color.clear, lineWidth: 1.2)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(saving)
                    }
                }
            }

            // Clean focused task input
            VStack(alignment: .leading, spacing: 6) {
                Text("作业内容")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                TextField("如：口算 20 题、抄写词语两遍…", text: $title)
                    .textFieldStyle(.plain)
                    .focused($isTitleFocused)
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(
                                isTitleFocused ? HomeworkSubjectStyle.color(for: subject).opacity(0.55) : Color.primary.opacity(0.08),
                                lineWidth: 1.2
                            )
                    )
                    .onSubmit { save(keepOpen: false) }
                    .disabled(saving)
            }

            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.updatesFrequently)
            }

            HStack(spacing: 8) {
                Button(addedCount > 0 ? "完成" : "取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(saving)

                Spacer()

                Button("记下并继续") {
                    save(keepOpen: true)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
                .help("保存当前作业并继续录入下一项 (⌘↩)")

                Button("记下来") {
                    save(keepOpen: false)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(22)
        .frame(width: 400)
        .interactiveDismissDisabled(saving)
        .onAppear {
            DispatchQueue.main.async {
                isTitleFocused = true
            }
        }
    }

    private var canSave: Bool {
        let length = title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
        return (1...120).contains(length) && !saving
    }

    private func save(keepOpen: Bool) {
        guard canSave else { return }
        saving = true
        error = nil
        let currentTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentSubject = subject
        let currentID = pendingID
        Task {
            defer { saving = false }
            do {
                try await homework.add(id: currentID, title: currentTitle, subject: currentSubject)
                addedCount += 1
                if keepOpen {
                    title = ""
                    pendingID = UUID().uuidString
                    DispatchQueue.main.async {
                        isTitleFocused = true
                    }
                } else {
                    dismiss()
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
