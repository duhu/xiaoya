import SwiftUI
import XiaoyaCore
import XiaoyaUI

@MainActor
struct MathScaffoldStageView: View {
    @ObservedObject var controller: MathStudyController
    let accent: Color

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        VStack(spacing: 16) {
            if let session = controller.activeSession, let item = controller.currentItem {
                topProgressBar(session: session, item: item)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 16) {
                        Group {
                            switch item.resolvedKind {
                            case .addSubSplit:
                                AddSubSplitCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .mulDivBox:
                                MulDivBoxCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .mul2x2BoxVertical:
                                Mul2x2AreaVerticalCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .mixedUnderline:
                                MixedUnderlineCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .verticalGrid:
                                VerticalGridCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .doctorFix:
                                DoctorFixCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .barModel:
                                BarModelCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .cycleCalendar:
                                CycleCalendarCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .rectSquare:
                                RectSquareCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .fractionVisual:
                                FractionVisualCardView(item: item, accent: accent, onComplete: handleComplete)
                            case .quickCalc:
                                QuickSprintCardView(
                                    item: item,
                                    isTimedSprint: session.resolvedMode == .timedSprint,
                                    accent: accent,
                                    onComplete: handleComplete
                                )
                            }
                        }
                        .id(item.id)
                    }
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                if controller.isSubmitting {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在核对答案并生成错因诊断…")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handleComplete(_ answer: String, _ usedHint: Bool, _ stepErrors: Int, _ stepErrorCode: String?) {
        controller.recordCurrentItem(
            childAnswer: answer,
            usedHint: usedHint,
            stepErrorsCount: stepErrors,
            stepErrorCode: stepErrorCode
        )
    }

    private func topProgressBar(session: MathCalcSessionPayload, item: MathCalcItemPayload) -> some View {
        let idx = controller.currentItemIndex + 1
        let total = max(1, session.totalCount)
        let isSprint = session.resolvedMode == .timedSprint
        let nearLimit = isSprint && controller.elapsedSeconds >= 420

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text("第 \(idx) / \(total) 题")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                Text(item.skillTitle)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.11), in: Capsule())

                Text(scaffoldLabel(item.scaffoldLevel))
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())

                if item.sourceMonsterId != nil {
                    Label("捉拿小怪兽", systemImage: "ant.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "timer")
                        .foregroundStyle(nearLimit ? XiaoyaPalette.statusCoral : contrast.onPaper)
                    Text(MathScaffoldHelpers.formatClock(seconds: controller.elapsedSeconds))
                        .font(XiaoyaType.mono(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(nearLimit ? XiaoyaPalette.statusCoral : XiaoyaPalette.ink)
                    if isSprint {
                        Text("/ 08:00")
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(XiaoyaPalette.subtleSurface, in: Capsule())
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(XiaoyaPalette.subtleSurface)
                    Capsule()
                        .fill(accent)
                        .frame(width: geo.size.width * CGFloat(idx) / CGFloat(total))
                }
            }
            .frame(height: 8)
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 14)
    }

    private func scaffoldLabel(_ level: Int) -> String {
        switch level {
        case 1: return "L1 扶着走"
        case 2: return "L2 半扶走"
        default: return "L3 独立算"
        }
    }
}

// MARK: - 1. Add/Sub Split & Chain Friends

@MainActor
private struct AddSubSplitCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var selectedStrategyIndex: Int = 0
    @State private var activeStepIndex: Int = 0
    @State private var stepInputs: [Int: String] = [:]
    @State private var completedSteps: Set<Int> = []
    @State private var selectedFriendIndices: Set<Int> = []
    @State private var friendsMatched: Bool = false
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var showHint: Bool = false
    @State private var usedHint: Bool = false
    @State private var stepErrors: Int = 0
    @State private var stepErrorCode: String?
    @FocusState private var focusedStep: Int?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var isChain: Bool { item.prompt.variant == "chain_friends" }

    private var currentSteps: [MathScaffoldStep] {
        if isChain {
            return item.prompt.steps ?? []
        }
        let strategies = item.prompt.strategies ?? []
        guard !strategies.isEmpty else { return [] }
        let safeIdx = min(selectedStrategyIndex, strategies.count - 1)
        return strategies[safeIdx].steps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.prompt.headline ?? "把算式拆开一步步算")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                Text("\(item.expression) = ?")
                    .font(XiaoyaType.rounded(36, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            if isChain {
                chainFriendsPicker
            } else if let strategies = item.prompt.strategies, strategies.count > 1 {
                HStack(spacing: 10) {
                    Text("选择拆解思路")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    ForEach(Array(strategies.enumerated()), id: \.element.id) { idx, strategy in
                        Button(strategy.title) {
                            selectedStrategyIndex = idx
                            activeStepIndex = 0
                            stepInputs = [:]
                            completedSteps = []
                            feedbackText = nil
                            showHint = false
                            focusedStep = 0
                        }
                        .buttonStyle(
                            XiaoyaSecondaryButtonStyle(
                                accent: accent,
                                emphasized: selectedStrategyIndex == idx,
                                compact: true
                            )
                        )
                    }
                }
            }

            if !isChain || friendsMatched {
                VStack(spacing: 12) {
                    ForEach(Array(currentSteps.enumerated()), id: \.offset) { idx, step in
                        stepRow(index: idx, step: step, isLast: idx == currentSteps.count - 1)
                    }
                }
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: feedbackIsError)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear {
            if !isChain {
                focusedStep = 0
            }
        }
    }

    private var chainFriendsPicker: some View {
        let terms = item.prompt.terms ?? []
        let ops = item.prompt.ops ?? []
        let targetFriends = Set(item.prompt.friendIndices ?? [0, 2])

        return VStack(alignment: .leading, spacing: 12) {
            Text(friendsMatched ? "找到好朋友了！现在按顺序完成下面两步：" : "第一步：点击两个能凑整十或抵消尾数的好朋友")
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                .foregroundStyle(friendsMatched ? contrast.onPaper : XiaoyaPalette.ink)

            HStack(spacing: 10) {
                ForEach(Array(terms.enumerated()), id: \.offset) { idx, term in
                    if idx > 0 && idx - 1 < ops.count {
                        Text(ops[idx - 1])
                            .font(XiaoyaType.rounded(24, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    let isSelected = selectedFriendIndices.contains(idx)
                    Button {
                        guard !friendsMatched else { return }
                        if isSelected {
                            selectedFriendIndices.remove(idx)
                        } else {
                            selectedFriendIndices.insert(idx)
                        }
                        if selectedFriendIndices.count == 2 {
                            if selectedFriendIndices == targetFriends {
                                friendsMatched = true
                                feedbackText = item.prompt.friendHint ?? "好朋友配对成功！"
                                feedbackIsError = false
                                focusedStep = 0
                            } else {
                                stepErrors += 1
                                feedbackText = "再看看个位数字，哪两个合起来刚好凑成整十或尾数相同？"
                                feedbackIsError = true
                                selectedFriendIndices.removeAll()
                            }
                        }
                    } label: {
                        Text(term)
                            .font(XiaoyaType.rounded(24, weight: .bold))
                            .foregroundStyle(isSelected ? contrast.onFill : XiaoyaPalette.ink)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(
                                isSelected ? accent : XiaoyaPalette.subtleSurface,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(isSelected ? accent : XiaoyaPalette.strongHairline, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(index: Int, step: MathScaffoldStep, isLast: Bool) -> some View {
        let isDone = completedSteps.contains(index)
        let isCurrent = index == activeStepIndex && !isDone
        let binding = Binding<String>(
            get: { stepInputs[index] ?? "" },
            set: { stepInputs[index] = MathScaffoldHelpers.sanitizeDigits($0) }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "\(index + 1).circle")
                    .font(XiaoyaType.rounded(18, weight: .semibold))
                    .foregroundStyle(isDone ? contrast.onPaper : (isCurrent ? accent : XiaoyaPalette.tertiaryInk))

                VStack(alignment: .leading, spacing: 3) {
                    Text(step.label)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Text(step.expr)
                        .font(XiaoyaType.mono(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }

                Spacer()

                if isDone {
                    Text(stepInputs[index] ?? step.expected)
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .foregroundStyle(contrast.onPaper)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if isCurrent {
                    HStack(spacing: 8) {
                        TextField("填数", text: binding)
                            .textFieldStyle(.plain)
                            .font(XiaoyaType.mono(22, weight: .bold))
                            .multilineTextAlignment(.center)
                            .frame(width: 96)
                            .padding(.vertical, 8)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(accent, lineWidth: 1.8)
                            )
                            .focused($focusedStep, equals: index)
                            .onSubmit {
                                submitStep(index: index, step: step, isLast: isLast)
                            }

                        Button(isLast ? "提交答案" : "确认这一步") {
                            submitStep(index: index, step: step, isLast: isLast)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        .disabled((stepInputs[index] ?? "").isEmpty)

                        if step.hint != nil {
                            Button {
                                showHint.toggle()
                                usedHint = true
                            } label: {
                                Label("提示", systemImage: "lightbulb")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }
                } else {
                    Text("等待上一步")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }

            if isCurrent && showHint, let hint = step.hint {
                Text("小提示：\(hint)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                    .padding(.leading, 30)
            }
        }
        .padding(14)
        .background(
            isCurrent ? accent.opacity(0.06) : XiaoyaPalette.subtleSurface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private func submitStep(index: Int, step: MathScaffoldStep, isLast: Bool) {
        let typed = stepInputs[index] ?? ""
        guard !typed.isEmpty else { return }

        if isLast {
            onComplete(typed, usedHint, stepErrors, stepErrorCode)
            return
        }

        if MathScaffoldHelpers.answersMatch(typed, expected: step.expected) {
            completedSteps.insert(index)
            activeStepIndex = index + 1
            feedbackText = nil
            showHint = false
            focusedStep = index + 1
        } else {
            stepErrors += 1
            feedbackIsError = true
            feedbackText = step.hint ?? "这一步再仔细算一遍哦，想想个位和十位的变化。"
        }
    }
}

// MARK: - 2. Mul / Div Place-Value Box

@MainActor
private struct MulDivBoxCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var activeChunkIndex: Int = 0
    @State private var chunkInputs: [Int: String] = [:]
    @State private var solvedChunks: Set<Int> = []
    @State private var finalInput: String = ""
    @State private var feedbackText: String?
    @State private var usedHint: Bool = false
    @State private var stepErrors: Int = 0
    @State private var stepErrorCode: String?
    @FocusState private var focusedTarget: Int? // 0..<chunks.count or 999 for final

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var chunks: [MathPlaceChunk] { item.prompt.chunks ?? [] }
    private var allChunksSolved: Bool { solvedChunks.count == chunks.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.prompt.headline ?? "按数位拆盒计算，再把结果合起来")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text("\(item.expression) = ?")
                    .font(XiaoyaType.rounded(36, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            HStack(alignment: .top, spacing: 12) {
                ForEach(Array(chunks.enumerated()), id: \.offset) { idx, chunk in
                    chunkCard(index: idx, chunk: chunk)
                }
            }

            if allChunksSolved {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("最后一步：把各数位的结果合起来")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Text(item.prompt.mergeExpr ?? "合并最终得数")
                            .font(XiaoyaType.mono(22, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                    }

                    Spacer()

                    TextField("最终得数", text: Binding(
                        get: { finalInput },
                        set: { finalInput = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 120)
                    .padding(.vertical, 10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($focusedTarget, equals: 999)
                    .onSubmit {
                        if !finalInput.isEmpty {
                            onComplete(finalInput, usedHint, stepErrors, stepErrorCode)
                        }
                    }

                    Button("提交答案") {
                        onComplete(finalInput, usedHint, stepErrors, stepErrorCode)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(finalInput.isEmpty)
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: true)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear {
            focusedTarget = 0
        }
    }

    private func chunkCard(index: Int, chunk: MathPlaceChunk) -> some View {
        let isDone = solvedChunks.contains(index)
        let isCurrent = index == activeChunkIndex && !isDone
        let binding = Binding<String>(
            get: { chunkInputs[index] ?? "" },
            set: { chunkInputs[index] = MathScaffoldHelpers.sanitizeDigits($0) }
        )

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(chunk.label)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                    .foregroundStyle(chunk.isZeroPlaceholder ? XiaoyaPalette.statusAmber : contrast.onPaper)
                Spacer()
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(contrast.onPaper)
                }
            }

            Text(chunk.expr)
                .font(XiaoyaType.mono(22, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            if chunk.isZeroPlaceholder {
                Text("0 占位框，不可跳过")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
            }

            if isDone {
                Text("= \(chunk.expected)")
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .foregroundStyle(contrast.onPaper)
            } else if isCurrent {
                HStack(spacing: 8) {
                    TextField("填数", text: binding)
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.mono(20, weight: .bold))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.6))
                        .focused($focusedTarget, equals: index)
                        .onSubmit {
                            checkChunk(index: index, chunk: chunk)
                        }

                    Button("好") {
                        checkChunk(index: index, chunk: chunk)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    .disabled((chunkInputs[index] ?? "").isEmpty)
                }
            } else {
                Text("待解锁")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            chunk.isZeroPlaceholder
                ? XiaoyaPalette.statusAmber.opacity(0.08)
                : (isCurrent ? accent.opacity(0.08) : XiaoyaPalette.subtleSurface),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    chunk.isZeroPlaceholder
                        ? XiaoyaPalette.statusAmber.opacity(0.35)
                        : (isCurrent ? accent.opacity(0.45) : XiaoyaPalette.hairline),
                    lineWidth: 1.2
                )
        )
    }

    private func checkChunk(index: Int, chunk: MathPlaceChunk) {
        let typed = chunkInputs[index] ?? ""
        if MathScaffoldHelpers.answersMatch(typed, expected: chunk.expected) {
            solvedChunks.insert(index)
            feedbackText = nil
            if index + 1 < chunks.count {
                activeChunkIndex = index + 1
                focusedTarget = index + 1
            } else {
                focusedTarget = 999
            }
        } else {
            stepErrors += 1
            if chunk.isZeroPlaceholder {
                stepErrorCode = "zero_middle_omitted"
                feedbackText = "这里是 0 占位框，应该填入 0，不能跳过这一位哦！"
            } else {
                feedbackText = "这一块再算一遍：\(chunk.expr)"
            }
        }
    }
}

// MARK: - 3. Grade 3 S2 Preview: 2-Digit * 2-Digit Area Box <-> Vertical Alignment

@MainActor
private struct Mul2x2AreaVerticalCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var partOnesInput: String = ""
    @State private var partOnesSolved: Bool = false
    @State private var partTensInput: String = ""
    @State private var partTensSolved: Bool = false
    @State private var finalInput: String = ""
    @State private var feedbackText: String?
    @State private var stepErrors: Int = 0
    @State private var stepErrorCode: String?
    @FocusState private var activeField: Int? // 0=ones, 1=tens, 2=final

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var a: Int { item.prompt.a ?? 24 }
    private var b: Int { item.prompt.b ?? 13 }
    private var bOnes: Int { item.prompt.bOnes ?? (b % 10) }
    private var bTensVal: Int { item.prompt.bTensVal ?? ((b / 10) * 10) }
    private var onesExpected: String { item.prompt.partOnesExpected ?? "\(a * bOnes)" }
    private var tensExpected: String { item.prompt.partTensExpected ?? "\(a * bTensVal)" }
    private var tensShifted: String { item.prompt.partTensShifted ?? "\(a * (b / 10))" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("三下预习 · 色块拆解盒联动竖式两行部分积")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                Text("\(item.expression) = ?")
                    .font(XiaoyaType.rounded(36, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            HStack(alignment: .top, spacing: 18) {
                // Left: Area / Color Block Split
                VStack(alignment: .leading, spacing: 12) {
                    Text("左 · 把 \(b) 拆成 \(bOnes) 和 \(bTensVal) 分别乘")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    // Amber block: a * bOnes
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("第 1 块 · 乘个位 \(bOnes)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Spacer()
                            if partOnesSolved {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                            }
                        }

                        HStack(spacing: 10) {
                            Text("\(item.prompt.partOnesExpr ?? "\(a) × \(bOnes)") =")
                                .font(XiaoyaType.mono(22, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if partOnesSolved {
                                Text(onesExpected)
                                    .font(XiaoyaType.mono(24, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                            } else {
                                TextField("填积", text: Binding(
                                    get: { partOnesInput },
                                    set: { partOnesInput = MathScaffoldHelpers.sanitizeDigits($0) }
                                ))
                                .textFieldStyle(.plain)
                                .font(XiaoyaType.mono(22, weight: .bold))
                                .multilineTextAlignment(.center)
                                .frame(width: 96)
                                .padding(.vertical, 8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(XiaoyaPalette.statusAmber, lineWidth: 1.8))
                                .focused($activeField, equals: 0)
                                .onSubmit { checkPartOnes() }

                                Button("确定") { checkPartOnes() }
                                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                    .disabled(partOnesInput.isEmpty)
                            }
                        }
                    }
                    .padding(14)
                    .background(XiaoyaPalette.statusAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    // Accent block: a * bTensVal
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("第 2 块 · 乘整十 \(bTensVal)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                .foregroundStyle(contrast.onPaper)
                            Spacer()
                            if partTensSolved {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(contrast.onPaper)
                            }
                        }

                        HStack(spacing: 10) {
                            Text("\(item.prompt.partTensExpr ?? "\(a) × \(bTensVal)") =")
                                .font(XiaoyaType.mono(22, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if partTensSolved {
                                Text(tensExpected)
                                    .font(XiaoyaType.mono(24, weight: .bold))
                                    .foregroundStyle(contrast.onPaper)
                            } else if partOnesSolved {
                                TextField("填积", text: Binding(
                                    get: { partTensInput },
                                    set: { partTensInput = MathScaffoldHelpers.sanitizeDigits($0) }
                                ))
                                .textFieldStyle(.plain)
                                .font(XiaoyaType.mono(22, weight: .bold))
                                .multilineTextAlignment(.center)
                                .frame(width: 96)
                                .padding(.vertical, 8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                                .focused($activeField, equals: 1)
                                .onSubmit { checkPartTens() }

                                Button("确定") { checkPartTens() }
                                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                    .disabled(partTensInput.isEmpty)
                            } else {
                                Text("先完成第 1 块")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                    }
                    .padding(14)
                    .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right: Synchronized Vertical Alignment View
                VStack(alignment: .leading, spacing: 12) {
                    Text("右 · 同步映射到竖式（看清第二行怎么错位）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 14) {
                            Text("千").frame(width: 28)
                            Text("百").frame(width: 28)
                            Text("十").frame(width: 28)
                            Text("个").frame(width: 28)
                        }
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)

                        digitGridRow(op: "", digits: String(a), color: XiaoyaPalette.ink)
                        digitGridRow(op: "×", digits: String(b), color: XiaoyaPalette.ink)

                        Rectangle().fill(XiaoyaPalette.ink.opacity(0.65)).frame(height: 2)

                        digitGridRow(
                            op: "",
                            digits: partOnesSolved ? onesExpected : "??",
                            color: partOnesSolved ? XiaoyaPalette.statusAmber : XiaoyaPalette.tertiaryInk
                        )

                        digitGridRow(
                            op: "+",
                            digits: partTensSolved ? tensShifted : "??",
                            trailingSoftZero: true,
                            color: partTensSolved ? contrast.onPaper : XiaoyaPalette.tertiaryInk
                        )

                        Rectangle().fill(XiaoyaPalette.ink.opacity(0.65)).frame(height: 2)

                        if partTensSolved {
                            HStack(spacing: 10) {
                                Text("合起来 =")
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                TextField("最终得数", text: Binding(
                                    get: { finalInput },
                                    set: { finalInput = MathScaffoldHelpers.sanitizeDigits($0) }
                                ))
                                .textFieldStyle(.plain)
                                .font(XiaoyaType.mono(24, weight: .bold))
                                .multilineTextAlignment(.center)
                                .frame(width: 112)
                                .padding(.vertical, 8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                                .focused($activeField, equals: 2)
                                .onSubmit {
                                    if !finalInput.isEmpty {
                                        onComplete(finalInput, false, stepErrors, stepErrorCode)
                                    }
                                }

                                Button("提交") {
                                    onComplete(finalInput, false, stepErrors, stepErrorCode)
                                }
                                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                .disabled(finalInput.isEmpty)
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if partTensSolved, let tip = item.prompt.alignmentTip {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "lightbulb.fill")
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text(tip)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                        .padding(12)
                        .background(XiaoyaPalette.statusAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: true)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear {
            activeField = 0
        }
    }

    private func digitGridRow(op: String, digits: String, trailingSoftZero: Bool = false, color: Color) -> some View {
        let chars: [String] = Array(digits).map(String.init)
        let totalSlots = 4
        let suffixCount = trailingSoftZero ? 1 : 0
        let padCount = max(0, totalSlots - chars.count - suffixCount)
        return HStack(spacing: 14) {
            Text(op)
                .font(XiaoyaType.mono(20, weight: .bold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .frame(width: 22)
            ForEach(0 ..< padCount, id: \.self) { _ in
                Text(" ").frame(width: 28)
            }
            ForEach(Array(chars.enumerated()), id: \.offset) { _, ch in
                Text(ch)
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 28)
            }
            if trailingSoftZero {
                Text("0")
                    .font(XiaoyaType.mono(22, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .frame(width: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(XiaoyaPalette.strongHairline)
                    )
            }
        }
    }

    private func checkPartOnes() {
        if MathScaffoldHelpers.answersMatch(partOnesInput, expected: onesExpected) {
            partOnesSolved = true
            feedbackText = nil
            activeField = 1
        } else {
            stepErrors += 1
            feedbackText = "再算算第 1 块：\(a) × \(bOnes)，拆成 \((a / 10) * 10) × \(bOnes) 加 \(a % 10) × \(bOnes)。"
        }
    }

    private func checkPartTens() {
        if MathScaffoldHelpers.answersMatch(partTensInput, expected: tensExpected) {
            partTensSolved = true
            feedbackText = nil
            activeField = 2
        } else {
            stepErrors += 1
            if MathScaffoldHelpers.answersMatch(partTensInput, expected: tensShifted) {
                stepErrorCode = "partial_prod_misaligned"
                feedbackText = "差点就对了！你算的是 \(a) × \(b / 10) = \(tensShifted)，乘以整十 \(bTensVal) 末尾要添一个 0 哦！"
            } else {
                feedbackText = "先算 \(a) × \(b / 10) = \(tensShifted)，再在末尾添一个 0 得到整十乘积。"
            }
        }
    }
}

// MARK: - 4. Mixed Ops Underline & Drop-Down

@MainActor
private struct MixedUnderlineCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var phase: Int = 0 // 0=pick first op, 1=calc step1, 2=calc final
    @State private var step1Input: String = ""
    @State private var finalInput: String = ""
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var stepErrors: Int = 0
    @State private var stepErrorCode: String?
    @FocusState private var activeField: Int?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("脱式规范：先划线锁定第一步，未算部分原位落抄")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text(item.expression)
                    .font(XiaoyaType.rounded(36, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            // Phase 0: Click which part goes first
            VStack(alignment: .leading, spacing: 10) {
                Text("第 1 步：点击最先算的部分（给它画上下划线）")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                HStack(spacing: 12) {
                    ForEach(item.prompt.candidates ?? []) { cand in
                        let lockedRight = phase >= 1 && cand.isCorrect
                        Button {
                            guard phase == 0 else { return }
                            if cand.isCorrect {
                                phase = 1
                                feedbackText = cand.feedback
                                feedbackIsError = false
                                activeField = 1
                            } else {
                                stepErrors += 1
                                stepErrorCode = "order_left_to_right"
                                feedbackText = cand.feedback
                                feedbackIsError = true
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Text(cand.text)
                                    .font(XiaoyaType.mono(22, weight: .bold))
                                    .foregroundStyle(lockedRight ? contrast.onPaper : XiaoyaPalette.ink)
                                Rectangle()
                                    .fill(lockedRight ? accent : Color.clear)
                                    .frame(height: 3)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .background(
                                lockedRight ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(lockedRight ? accent : XiaoyaPalette.strongHairline, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Phase 1: Compute step 1
            if phase >= 1 {
                HStack(spacing: 12) {
                    Text("第 2 步 · 先算下划线部分：")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Text("\(item.prompt.step1Expr ?? "") =")
                        .font(XiaoyaType.mono(24, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)

                    if phase >= 2 {
                        Text(item.prompt.step1Expected ?? step1Input)
                            .font(XiaoyaType.mono(24, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                    } else {
                        TextField("填得数", text: Binding(
                            get: { step1Input },
                            set: { step1Input = MathScaffoldHelpers.sanitizeDigits($0) }
                        ))
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .multilineTextAlignment(.center)
                        .frame(width: 96)
                        .padding(.vertical, 8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                        .focused($activeField, equals: 1)
                        .onSubmit { checkStep1() }

                        Button("落抄到下一行") { checkStep1() }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                            .disabled(step1Input.isEmpty)
                    }
                }
                .padding(14)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            // Phase 2: Drop down untouched prefix/suffix verbatim
            if phase >= 2 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("第 3 步 · 未算部分原位落抄，算出最终结果")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(contrast.onPaper)

                    HStack(spacing: 8) {
                        Text("=")
                            .font(XiaoyaType.mono(26, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        if let prefix = item.prompt.rewritePrefix, !prefix.isEmpty {
                            Text(prefix)
                                .font(XiaoyaType.mono(26, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                        }
                        Text(item.prompt.step1Expected ?? step1Input)
                            .font(XiaoyaType.mono(26, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                        if let suffix = item.prompt.rewriteSuffix, !suffix.isEmpty {
                            Text(suffix)
                                .font(XiaoyaType.mono(26, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                        }
                    }

                    HStack(spacing: 10) {
                        Text("=")
                            .font(XiaoyaType.mono(26, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        TextField("最终得数", text: Binding(
                            get: { finalInput },
                            set: { finalInput = MathScaffoldHelpers.sanitizeDigits($0) }
                        ))
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.mono(24, weight: .bold))
                        .multilineTextAlignment(.center)
                        .frame(width: 112)
                        .padding(.vertical, 8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                        .focused($activeField, equals: 2)
                        .onSubmit {
                            if !finalInput.isEmpty {
                                onComplete(finalInput, false, stepErrors, stepErrorCode)
                            }
                        }

                        Button("提交答案") {
                            onComplete(finalInput, false, stepErrors, stepErrorCode)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(finalInput.isEmpty)
                    }
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: feedbackIsError)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
    }

    private func checkStep1() {
        let expected = item.prompt.step1Expected ?? ""
        if MathScaffoldHelpers.answersMatch(step1Input, expected: expected) {
            phase = 2
            feedbackText = "原位落抄完成！注意没算的数字和符号位置绝对不能换反。"
            feedbackIsError = false
            activeField = 2
        } else {
            stepErrors += 1
            feedbackText = "下划线部分 \(item.prompt.step1Expr ?? "") 再核对一下哦！"
            feedbackIsError = true
        }
    }
}

// MARK: - 5. Explicit Carry/Borrow Vertical Grid

@MainActor
private struct VerticalGridCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var markedCarryOrBorrow: Bool = false
    @State private var answerInput: String = ""
    @State private var showStepHints: Bool = false
    @State private var usedHint: Bool = false
    @State private var feedbackText: String?
    @FocusState private var isFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var needsCarry: Bool { item.prompt.requireCarryMark == true }
    private var needsBorrow: Bool { item.prompt.requireBorrowMark == true }
    private var requiresMarkFirst: Bool { (needsCarry || needsBorrow) && item.scaffoldLevel <= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.prompt.headline ?? "竖式标格训练")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text("\(item.expression) = ?")
                    .font(XiaoyaType.rounded(34, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            HStack(alignment: .top, spacing: 24) {
                // Vertical Grid Box
                VStack(alignment: .trailing, spacing: 8) {
                    if needsCarry || needsBorrow {
                        Button {
                            markedCarryOrBorrow = true
                            feedbackText = nil
                            isFocused = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: markedCarryOrBorrow ? "checkmark.circle.fill" : "circle.dashed")
                                Text(
                                    needsCarry
                                        ? (markedCarryOrBorrow ? "已标进位小角标 (+\(item.prompt.carryValue ?? 1))" : "先点这里标上进位角标")
                                        : (markedCarryOrBorrow ? "已点十位退位小红点" : "先点这里给十位点退位红点")
                                )
                            }
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(markedCarryOrBorrow ? contrast.onPaper : XiaoyaPalette.statusCoral)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                (markedCarryOrBorrow ? accent : XiaoyaPalette.statusCoral).opacity(0.12),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    Text("\(item.prompt.top ?? 0)")
                        .font(XiaoyaType.mono(34, weight: .bold))
                        .tracking(8)
                        .foregroundStyle(XiaoyaPalette.ink)

                    HStack(spacing: 10) {
                        Text(item.prompt.op ?? "+")
                            .font(XiaoyaType.mono(28, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Text("\(item.prompt.bottom ?? 0)")
                            .font(XiaoyaType.mono(34, weight: .bold))
                            .tracking(8)
                            .foregroundStyle(XiaoyaPalette.ink)
                    }

                    Rectangle()
                        .fill(XiaoyaPalette.ink.opacity(0.75))
                        .frame(width: 190, height: 2.5)

                    HStack(spacing: 10) {
                        TextField("填得数", text: Binding(
                            get: { answerInput },
                            set: { answerInput = MathScaffoldHelpers.sanitizeDigits($0) }
                        ))
                        .textFieldStyle(.plain)
                        .font(XiaoyaType.mono(30, weight: .bold))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 140)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent, lineWidth: 1.8))
                        .focused($isFocused)
                        .onSubmit { attemptSubmit() }

                        Button("提交") { attemptSubmit() }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                            .disabled(answerInput.isEmpty)
                    }
                    .padding(.top, 6)
                }
                .padding(20)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Step-by-step column checklist
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("逐位计算口诀")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        Button(showStepHints ? "收起提示" : "看拆步提示") {
                            showStepHints.toggle()
                            if showStepHints { usedHint = true }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }

                    if showStepHints, let steps = item.prompt.verticalSteps {
                        ForEach(steps) { step in
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.right.circle")
                                    .foregroundStyle(contrast.onPaper)
                                Text("\(step.label)：\(step.expr)")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                        }
                    } else {
                        Text("从最右边个位算起：满十就在高一位先标进位小角标；不够减就先在十位头顶点小红点。")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: true)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear {
            if !requiresMarkFirst { isFocused = true }
        }
    }

    private func attemptSubmit() {
        guard !answerInput.isEmpty else { return }
        if requiresMarkFirst && !markedCarryOrBorrow {
            feedbackText = needsCarry ? "请先点一下上面的「标上进位角标」，养成好习惯再交卷哦！" : "请先点一下上面的「给十位点退位红点」，再交卷哦！"
            return
        }
        onComplete(answerInput, usedHint, 0, nil)
    }
}

// MARK: - 6. Doctor Fix (算式小医生找茬)

@MainActor
private struct DoctorFixCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var foundBug: Bool = false
    @State private var cureInput: String = ""
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var stepErrors: Int = 0
    @FocusState private var isCureFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "stethoscope")
                    .font(XiaoyaType.rounded(22, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.prompt.headline ?? "算式小医生：点击找出哪一步生病了")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("原题：\(item.expression)")
                        .font(XiaoyaType.mono(26, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
            }

            VStack(spacing: 10) {
                ForEach(item.prompt.doctorSteps ?? []) { step in
                    let isRevealedBug = foundBug && step.isBug
                    Button {
                        guard !foundBug else { return }
                        if step.isBug {
                            foundBug = true
                            feedbackText = item.prompt.bugExplanation ?? "找准病灶了！现在开出处方写出正确得数。"
                            feedbackIsError = false
                            isCureFocused = true
                        } else {
                            stepErrors += 1
                            feedbackText = "这一步其实算得没错，再看看下面那一步有没有漏进位、错位或抢跑？"
                            feedbackIsError = true
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isRevealedBug ? "exclamationmark.triangle.fill" : "doc.text")
                                .foregroundStyle(isRevealedBug ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(step.title)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                    .foregroundStyle(isRevealedBug ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                                Text(step.content)
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Text(isRevealedBug ? "病灶在这里" : (foundBug ? "正常" : "点我诊断"))
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(isRevealedBug ? XiaoyaPalette.statusCoral : contrast.onPaper)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    (isRevealedBug ? XiaoyaPalette.statusCoral : accent).opacity(0.10),
                                    in: Capsule()
                                )
                        }
                        .padding(14)
                        .background(
                            isRevealedBug ? XiaoyaPalette.statusCoral.opacity(0.08) : XiaoyaPalette.subtleSurface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isRevealedBug ? XiaoyaPalette.statusCoral.opacity(0.45) : XiaoyaPalette.hairline, lineWidth: 1.4)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let feedback = feedbackText {
                feedbackPill(text: feedback, isError: feedbackIsError)
            }

            if foundBug {
                HStack(spacing: 12) {
                    Text("开出正确处方：\(item.expression) =")
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    TextField("正确得数", text: Binding(
                        get: { cureInput },
                        set: { cureInput = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 112)
                    .padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($isCureFocused)
                    .onSubmit {
                        if !cureInput.isEmpty {
                            onComplete(cureInput, false, stepErrors, item.prompt.targetErrorCode)
                        }
                    }

                    Button("治好提交") {
                        onComplete(cureInput, false, stepErrors, item.prompt.targetErrorCode)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(cureInput.isEmpty)
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
    }
}

// MARK: - 7. L3 Quick Sprint (Independent Calculation)

@MainActor
private struct QuickSprintCardView: View {
    let item: MathCalcItemPayload
    let isTimedSprint: Bool
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var input: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 24) {
            Text(isTimedSprint ? "8 分钟全对冲刺 · 疾风算隼" : (item.prompt.tip ?? "独立心算或纸上列式后填入得数"))
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            Text("\(item.expression) =")
                .font(XiaoyaType.rounded(46, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
                .padding(.top, 8)

            HStack(spacing: 14) {
                TextField("输入答案后按回车", text: Binding(
                    get: { input },
                    set: { input = MathScaffoldHelpers.sanitizeDigits($0) }
                ))
                .textFieldStyle(.plain)
                .font(XiaoyaType.mono(32, weight: .bold))
                .multilineTextAlignment(.center)
                .frame(width: 220)
                .padding(.vertical, 14)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(accent, lineWidth: 2))
                .focused($isFocused)
                .onSubmit {
                    if !input.isEmpty {
                        onComplete(input, false, 0, nil)
                    }
                }

                Button {
                    onComplete(input, false, 0, nil)
                } label: {
                    Label("下一题", systemImage: "arrow.right")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(input.isEmpty)
            }

            Text("提示：直接用键盘输入数字并按回车键最快；多位数可顺手在草稿纸上标出进位和退位。")
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .xiaoyaPaperCard(cornerRadius: 22, padding: 28)
        .onAppear {
            isFocused = true
        }
    }
}

// MARK: - Shared Feedback Pill

private func feedbackPill(text: String, isError: Bool) -> some View {
    HStack(spacing: 8) {
        Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
            .foregroundStyle(isError ? XiaoyaPalette.statusAmber : Color(red: 0.12, green: 0.56, blue: 0.36))
        Text(text)
            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
            .foregroundStyle(XiaoyaPalette.ink)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
        (isError ? XiaoyaPalette.statusAmber : Color(red: 0.12, green: 0.56, blue: 0.36)).opacity(0.10),
        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
}
