import SwiftUI

// MARK: - Parent Console: Unified AI Model Management View (Local + External Models)

@MainActor
struct ParentModelManagementView: View {
    @ObservedObject var registry: AIModelRegistryService

    @State private var scopeFilter: String = "all" // "all" | "local" | "external"
    @State private var editingProfile: AIModelProfile? = nil
    @State private var isCreatingNew: Bool = false

    private let groupSurface = Color.white.opacity(0.68)
    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let accentSoft = Color(red: 0.865, green: 0.952, blue: 0.916)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)
    private let border = Color(red: 0.095, green: 0.224, blue: 0.192).opacity(0.09)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Page Header
            HStack(alignment: .center, spacing: 14) {
                Text("模型管理")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ink)

                Spacer()

                // Scope Filter
                HStack(spacing: 3) {
                    scopePill("全部", value: "all")
                    scopePill("本地模型", value: "local")
                    scopePill("外部模型", value: "external")
                }
                .padding(3)
                .background(Color.white.opacity(0.42), in: Capsule())
                .overlay(Capsule().stroke(border))

                Button {
                    isCreatingNew = true
                    editingProfile = AIModelProfile(
                        name: "",
                        deployment: scopeFilter == "external" ? .external : .local,
                        capability: scopeFilter == "external" ? .llm : .speechASR,
                        provider: scopeFilter == "external" ? "OpenAI" : "MLX Server",
                        endpointURL: scopeFilter == "external" ? "https://api.openai.com/v1" : "http://localhost:11435",
                        modelId: ""
                    )
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("添加模型")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(accent, in: Capsule())
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider().opacity(0.45).padding(.horizontal, 26)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    if scopeFilter != "external" {
                        localModelsSection
                    }
                    if scopeFilter != "local" {
                        externalModelsSection
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $editingProfile) { draft in
            ModelProfileEditorSheet(
                initial: draft,
                isNew: isCreatingNew,
                onSave: { saved in
                    registry.upsert(saved)
                    editingProfile = nil
                },
                onCancel: {
                    editingProfile = nil
                }
            )
        }
    }

    // MARK: - Section 1: Local / LAN Models

    private var localModelsSection: some View {
        let items = registry.localModels
        return groupedSection(
            title: "本地 / 局域网模型（\(items.count)）",
            footer: "支持同时配置多个本地/局域网模型（语音识别 ASR、视觉理解 VLM、OCR 识别、本地大模型等）。「问生字」按住说话会自动使用当前设为默认的语音识别模型。"
        ) {
            VStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    Text("暂未配置本地模型，可点击下方模板快速添加。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 18)
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, model in
                        if idx > 0 {
                            Divider().opacity(0.5).padding(.leading, 56)
                        }
                        modelRow(model)
                    }
                }

                Divider().opacity(0.5)

                // Quick-add local model templates
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("快速添加：")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(muted)

                        quickAddChip("语音识别 (Whisper)", symbol: "waveform") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "局域网 MLX Whisper",
                                deployment: .local,
                                capability: .speechASR,
                                provider: "MLX Server",
                                endpointURL: "http://localhost:11435",
                                modelId: "whisper-large-v3-turbo",
                                notes: "局域网语音转文字（/v1/audio/transcriptions）"
                            ))
                        }

                        quickAddChip("视觉理解 (VLM)", symbol: "eye.fill") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "本地视觉模型",
                                deployment: .local,
                                capability: .vision,
                                provider: "Ollama / MLX",
                                endpointURL: "http://localhost:11434/v1",
                                modelId: "qwen2.5-vl:7b",
                                notes: "用于作业拍照批改与看图问答"
                            ))
                        }

                        quickAddChip("文字识别 (OCR)", symbol: "doc.text.viewfinder") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "本地 OCR 识别",
                                deployment: .local,
                                capability: .ocr,
                                provider: "PaddleOCR / MLX",
                                endpointURL: "http://localhost:8088",
                                modelId: "paddleocr-v4",
                                notes: "用于课本与练习册文字提取"
                            ))
                        }

                        quickAddChip("本地大模型 (LLM)", symbol: "bubble.left.and.text.bubble.right.fill") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "本地伴学大模型",
                                deployment: .local,
                                capability: .llm,
                                provider: "Ollama",
                                endpointURL: "http://localhost:11434/v1",
                                modelId: "qwen2.5:14b",
                                notes: "局域网离线对话与答疑"
                            ))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Section 2: External Cloud Models

    private var externalModelsSection: some View {
        let items = registry.externalModels
        return groupedSection(
            title: "外部云端模型（\(items.count)）",
            footer: "外部云端大模型接口暂未接入实际调用，您可先在此统一保存各平台 API Key、接口地址和模型名称，后续能力接入后将直接生效。"
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(red: 0.04, green: 0.48, blue: 0.68))
                    Text("配置预留模式：API Key 仅保存在本机，外部模型接入上线后自动启用。")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(muted)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(red: 0.04, green: 0.48, blue: 0.68).opacity(0.08))

                Divider().opacity(0.5)

                if items.isEmpty {
                    Text("暂未配置外部模型，可点击下方预设或右上角「添加模型」提前录入 API Key。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(muted)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 18)
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, model in
                        if idx > 0 {
                            Divider().opacity(0.5).padding(.leading, 56)
                        }
                        modelRow(model)
                    }
                }

                Divider().opacity(0.5)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("常用云端预设：")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(muted)

                        quickAddChip("Gemini", symbol: "sparkles") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "Google Gemini",
                                deployment: .external,
                                capability: .llm,
                                provider: "Google",
                                endpointURL: "https://generativelanguage.googleapis.com/v1beta",
                                modelId: "gemini-2.5-flash",
                                notes: "多模态推理与学习辅导"
                            ))
                        }

                        quickAddChip("OpenAI", symbol: "globe") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "OpenAI GPT",
                                deployment: .external,
                                capability: .llm,
                                provider: "OpenAI",
                                endpointURL: "https://api.openai.com/v1",
                                modelId: "gpt-4o-mini"
                            ))
                        }

                        quickAddChip("DeepSeek", symbol: "bolt.fill") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "DeepSeek",
                                deployment: .external,
                                capability: .llm,
                                provider: "DeepSeek",
                                endpointURL: "https://api.deepseek.com/v1",
                                modelId: "deepseek-chat"
                            ))
                        }

                        quickAddChip("通义千问", symbol: "cloud.fill") {
                            openNewEditor(AIModelRegistryService.makePreset(
                                name: "通义千问",
                                deployment: .external,
                                capability: .vision,
                                provider: "阿里云 DashScope",
                                endpointURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                                modelId: "qwen-vl-max"
                            ))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    // MARK: - Model Row

    private func modelRow(_ model: AIModelProfile) -> some View {
        let testState = registry.testStates[model.id] ?? .idle
        let sameCapabilityCount = registry.models.filter { $0.capability == model.capability }.count

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(model.isEnabled ? accentSoft : Color.primary.opacity(0.06))
                Image(systemName: model.capability.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(model.isEnabled ? accent : muted)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(model.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(model.isEnabled ? ink : muted)
                        .lineLimit(1)

                    Text(model.capability.shortLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(accentSoft, in: Capsule())

                    if model.isDefaultForCapability {
                        Text("默认")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(accent, in: Capsule())
                    }

                    if model.deployment == .external {
                        Text("待接入")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(red: 0.72, green: 0.42, blue: 0.04))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }

                HStack(spacing: 8) {
                    Text(model.endpointURL.isEmpty ? "未填地址" : model.endpointURL)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                    if !model.modelId.isEmpty {
                        Text("· \(model.modelId)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(muted.opacity(0.85))
                            .lineLimit(1)
                    }
                    if model.deployment == .external {
                        Text("· Key: \(model.maskedAPIKey)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(model.apiKey.isEmpty ? Color.orange : muted)
                            .lineLimit(1)
                    }
                }

                if case let .online(msg) = testState {
                    Text(msg)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(accent)
                } else if case let .failed(msg) = testState {
                    Text(msg)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.85))
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if model.deployment == .local {
                    Button {
                        registry.testConnection(for: model.id)
                    } label: {
                        if testState == .testing {
                            ProgressView().controlSize(.mini).frame(width: 48)
                        } else {
                            Text("测试")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(Color.white.opacity(0.78), in: Capsule())
                                .overlay(Capsule().stroke(border))
                                .foregroundStyle(ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(testState == .testing)
                }

                if !model.isDefaultForCapability && sameCapabilityCount > 1 && model.isEnabled {
                    Button("设为默认") {
                        registry.setDefault(id: model.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 4.5)
                    .background(accent.opacity(0.12), in: Capsule())
                    .foregroundStyle(accent)
                }

                Button {
                    isCreatingNew = false
                    editingProfile = model
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.75), in: Circle())
                        .overlay(Circle().stroke(border))
                }
                .buttonStyle(.plain)
                .help("编辑模型配置")

                Button {
                    registry.delete(id: model.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(Color.red.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("删除模型配置")

                Toggle("", isOn: Binding(
                    get: { model.isEnabled },
                    set: { registry.setEnabled(id: model.id, enabled: $0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Helpers

    private func openNewEditor(_ preset: AIModelProfile) {
        isCreatingNew = true
        editingProfile = preset
    }

    private func scopePill(_ title: String, value: String) -> some View {
        let active = (scopeFilter == value)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                scopeFilter = value
            }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(
                    Capsule()
                        .fill(active ? Color.white.opacity(0.92) : Color.clear)
                        .shadow(color: active ? Color.black.opacity(0.05) : .clear, radius: 4, y: 1)
                )
                .foregroundStyle(active ? accent : muted)
        }
        .buttonStyle(.plain)
    }

    private func quickAddChip(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(accentSoft.opacity(0.8), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func groupedSection<Content: View>(
        title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(groupSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(border, lineWidth: 0.8))

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(muted.opacity(0.85))
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Add / Edit Model Sheet

private struct ModelProfileEditorSheet: View {
    @State var draft: AIModelProfile
    let isNew: Bool
    let onSave: (AIModelProfile) -> Void
    let onCancel: () -> Void

    @State private var revealKey: Bool = false

    private let accent = Color(red: 0.078, green: 0.467, blue: 0.345)
    private let ink = Color(red: 0.095, green: 0.224, blue: 0.192)
    private let muted = Color(red: 0.315, green: 0.435, blue: 0.395)

    init(
        initial: AIModelProfile,
        isNew: Bool,
        onSave: @escaping (AIModelProfile) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _draft = State(initialValue: initial)
        self.isNew = isNew
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private var canSave: Bool {
        !draft.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isNew ? "添加模型配置" : "编辑模型配置")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ink)
                Spacer()
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(muted)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Deployment Picker
            VStack(alignment: .leading, spacing: 5) {
                Text("部署类型")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(muted)
                Picker("", selection: $draft.deployment) {
                    ForEach(AIModelDeploymentKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Capability Picker
            VStack(alignment: .leading, spacing: 5) {
                Text("模型能力类型")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(muted)
                Picker("", selection: $draft.capability) {
                    ForEach(AIModelCapability.allCases) { cap in
                        Text(cap.displayName).tag(cap)
                    }
                }
                .labelsHidden()
            }

            HStack(spacing: 10) {
                labeledField("显示名称", placeholder: "如：局域网 MLX Whisper", text: $draft.name)
                labeledField("提供方 / 引擎", placeholder: draft.deployment == .local ? "MLX / Ollama" : "OpenAI / Gemini", text: $draft.provider)
            }

            labeledField(
                "服务地址 (Endpoint URL)",
                placeholder: draft.deployment == .local ? "http://localhost:11435" : "https://api.openai.com/v1",
                text: $draft.endpointURL,
                monospaced: true
            )

            labeledField(
                "模型标识 (Model ID)",
                placeholder: draft.deployment == .local ? "whisper-large-v3-turbo / qwen2.5-vl:7b" : "gemini-2.5-flash / gpt-4o-mini",
                text: $draft.modelId,
                monospaced: true
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(draft.deployment == .external ? "API Key" : "API Key / 访问令牌（本地模型可选）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(muted)
                    Spacer()
                    Button(revealKey ? "隐藏" : "显示") {
                        revealKey.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                }
                Group {
                    if revealKey {
                        TextField("sk-...", text: $draft.apiKey)
                    } else {
                        SecureField("sk-...", text: $draft.apiKey)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            }

            labeledField("备注（选填）", placeholder: "说明该模型用途，如：用于问生字语音识别", text: $draft.notes)

            HStack(spacing: 16) {
                Toggle("启用该模型", isOn: $draft.isEnabled)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
                Toggle("设为「\(draft.capability.shortLabel)」默认模型", isOn: $draft.isDefaultForCapability)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12, weight: .medium))
            }

            Divider()

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存配置") {
                    onSave(draft)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private func labeledField(
        _ title: String,
        placeholder: String,
        text: Binding<String>,
        monospaced: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(muted)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? .system(size: 12, design: .monospaced) : .system(size: 12.5))
        }
    }
}
