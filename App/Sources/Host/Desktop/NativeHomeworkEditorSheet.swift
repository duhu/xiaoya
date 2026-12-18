import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

struct NativeHomeworkEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let sample: HomeworkMotionPreviewState.Sample
    let accent: Color
    let onSave: (String, String, Int) async throws -> Void

    @State private var titleText: String
    @State private var selectedSubject: String
    @State private var estimatedMinutes: Int
    @State private var minuteInputText: String
    @State private var saving = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case title
        case minutes
    }

    private let inkColor = Color(red: 0.16, green: 0.14, blue: 0.12)
    private let presetMinutes = [10, 15, 20, 25, 30, 45, 60]

    init(
        sample: HomeworkMotionPreviewState.Sample,
        accent: Color,
        onSave: @escaping (String, String, Int) async throws -> Void
    ) {
        self.sample = sample
        self.accent = accent
        self.onSave = onSave
        let initialMinutes = PlatformHomeworkTask.clampedEstimatedMinutes(sample.estimatedMinutes)
        _titleText = State(initialValue: sample.body)
        _selectedSubject = State(initialValue: sample.subject)
        _estimatedMinutes = State(initialValue: initialMinutes)
        _minuteInputText = State(initialValue: "\(initialMinutes)")
    }

    private var subjectOptions: [String] {
        var list = HomeworkDraftItem.primarySubjects
        if !list.contains(sample.subject), PlatformHomeworkTask.subjects.contains(sample.subject) {
            list.append(sample.subject)
        }
        return list
    }

    private var buttonContrast: XiaoyaAccentContrast {
        XiaoyaAccentContrast(accent)
    }

    private var trimmedTitle: String {
        String(titleText.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(120))
    }

    private var resolvedMinutes: Int? {
        let trimmed = minuteInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else { return nil }
        return value
    }

    private var hasValidMinutes: Bool {
        guard let value = resolvedMinutes else { return false }
        return (5...180).contains(value)
    }

    private var hasChanges: Bool {
        guard let mins = resolvedMinutes else { return false }
        return trimmedTitle != sample.body
            || selectedSubject != sample.subject
            || mins != sample.estimatedMinutes
    }

    private var canSave: Bool {
        !saving && !trimmedTitle.isEmpty && hasValidMinutes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerBar

            subjectSection

            titleSection

            durationSection

            if let errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(errorMessage)
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.80, green: 0.22, blue: 0.18))
                .accessibilityAddTraits(.updatesFrequently)
            }

            footerActions
        }
        .padding(22)
        .frame(width: 480)
        .background(Color(red: 0.99, green: 0.98, blue: 0.96))
        .interactiveDismissDisabled(saving)
        .onAppear {
            focusedField = .title
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.opacity(0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: "pencil")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(buttonContrast.onMaterial)
            }

            Text("修改作业积木")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(inkColor)

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(inkColor.opacity(0.62))
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .disabled(saving)
        }
    }

    // MARK: - Subject

    private var subjectSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("学科")
                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                .foregroundStyle(inkColor.opacity(0.76))

            HStack(spacing: 7) {
                ForEach(subjectOptions, id: \.self) { subj in
                    let selected = selectedSubject == subj
                    let palette = HomeworkSubjectStyle.woodPalette(for: subj)
                    Button {
                        selectedSubject = subj
                        errorMessage = nil
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(palette.accentInk)
                                .frame(width: 7, height: 7)
                            Text(subj)
                                .font(.system(size: 14.5, weight: selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(selected ? palette.accentInk : inkColor.opacity(0.80))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            selected ? palette.topDark.opacity(0.92) : Color.black.opacity(0.045),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                selected ? palette.sideEdge.opacity(0.85) : Color.clear,
                                lineWidth: 1.2
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .disabled(saving)
                }
            }
        }
    }

    // MARK: - Title

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("作业内容")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.76))
                Spacer()
                Text("\(trimmedTitle.count)/120")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(inkColor.opacity(0.56))
            }

            TextField("输入作业内容…", text: $titleText)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .title)
                .font(.system(size: 16.5, weight: .semibold, design: .rounded))
                .foregroundStyle(inkColor)
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            focusedField == .title
                                ? accent.opacity(0.60)
                                : Color.black.opacity(0.13),
                            lineWidth: 1.3
                        )
                )
                .onChange(of: titleText) { _, newValue in
                    let scalars = newValue.unicodeScalars
                    if scalars.count > 120 {
                        titleText = String(scalars.prefix(120))
                    }
                    errorMessage = nil
                }
                .onSubmit {
                    saveChanges()
                }
                .disabled(saving)
        }
    }

    // MARK: - Duration

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("预估时长")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.76))
                Spacer()
                Text("5–180 分钟")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.56))
            }

            HStack(spacing: 6) {
                ForEach(presetMinutes, id: \.self) { mins in
                    let active = estimatedMinutes == mins && resolvedMinutes == mins
                    Button {
                        applyMinutes(mins)
                    } label: {
                        Text("\(mins)分")
                            .font(.system(size: 14, weight: active ? .bold : .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(active ? buttonContrast.onFill : inkColor.opacity(0.82))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                active ? accent : Color.black.opacity(0.055),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .disabled(saving)
                }
            }

            HStack(spacing: 8) {
                Button {
                    applyMinutes(max(5, estimatedMinutes - 5))
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                        Text("5分")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(inkColor.opacity(0.82))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .disabled(saving || estimatedMinutes <= 5)

                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(inkColor.opacity(0.60))
                    TextField("分钟", text: $minuteInputText)
                        .textFieldStyle(.plain)
                        .focused($focusedField, equals: .minutes)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .frame(width: 48)
                        .onChange(of: minuteInputText) { _, newValue in
                            let digitsOnly = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(3))
                            if digitsOnly != newValue {
                                minuteInputText = digitsOnly
                            }
                            if let parsed = Int(digitsOnly), (5...180).contains(parsed) {
                                estimatedMinutes = parsed
                            }
                            errorMessage = nil
                        }
                        .onSubmit {
                            commitMinuteInputClamp()
                        }
                        .disabled(saving)
                    Text("分钟")
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(inkColor.opacity(0.68))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6.5)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            focusedField == .minutes
                                ? accent.opacity(0.60)
                                : Color.black.opacity(0.12),
                            lineWidth: 1.2
                        )
                )

                Button {
                    applyMinutes(min(180, estimatedMinutes + 5))
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                        Text("5分")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(inkColor.opacity(0.82))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.055), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .disabled(saving || estimatedMinutes >= 180)

                Spacer()
            }
        }
    }

    // MARK: - Footer

    private var footerActions: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(inkColor.opacity(0.76))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.black.opacity(0.06), in: Capsule())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.cancelAction)
            .disabled(saving)

            Spacer()

            Button {
                saveChanges()
            } label: {
                HStack(spacing: 6) {
                    if saving {
                        ProgressView()
                            .controlSize(.small)
                            .tint(buttonContrast.onFill)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                    }
                    Text(saving ? "保存中…" : "保存修改")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(buttonContrast.onFill)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(
                    (canSave ? accent : accent.opacity(0.38)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSave)
            .help("保存作业修改 (⌘↩)")
        }
        .padding(.top, 4)
    }

    // MARK: - Actions

    private func applyMinutes(_ minutes: Int) {
        let clamped = PlatformHomeworkTask.clampedEstimatedMinutes(minutes)
        estimatedMinutes = clamped
        minuteInputText = "\(clamped)"
        errorMessage = nil
    }

    private func commitMinuteInputClamp() {
        guard let parsed = resolvedMinutes else {
            minuteInputText = "\(estimatedMinutes)"
            return
        }
        applyMinutes(parsed)
    }

    private func saveChanges() {
        guard !saving else { return }
        let finalTitle = trimmedTitle
        guard !finalTitle.isEmpty else {
            errorMessage = "请填写作业内容。"
            focusedField = .title
            return
        }
        guard let finalMinutes = resolvedMinutes, (5...180).contains(finalMinutes) else {
            errorMessage = "预估时长需为 5 至 180 分钟的整数。"
            focusedField = .minutes
            return
        }
        if !hasChanges {
            dismiss()
            return
        }

        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await onSave(finalTitle, selectedSubject, finalMinutes)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
