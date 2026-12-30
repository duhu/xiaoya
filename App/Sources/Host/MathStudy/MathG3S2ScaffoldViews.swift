import SwiftUI
import XiaoyaCore
import XiaoyaUI

// MARK: - G3S2 Unit 2: Additive Quantity Relation (Visual Lego Bar Model)

@MainActor
struct BarModelCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var modelPicked: Bool = false
    @State private var answerInput: String = ""
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var stepErrors: Int = 0
    @FocusState private var isFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.prompt.headline ?? "三下预习 · 乐高线段图建模")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                Text(item.prompt.story ?? item.expression)
                    .font(XiaoyaType.rounded(22, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let bar = item.prompt.bar {
                VStack(spacing: 8) {
                    // Total bar on top
                    Text(bar.totalLabel)
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(bar.totalUnknown ? XiaoyaPalette.statusAmber : XiaoyaPalette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            bar.totalUnknown ? XiaoyaPalette.statusAmber.opacity(0.14) : accent.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(bar.totalUnknown ? XiaoyaPalette.statusAmber : accent, lineWidth: 1.5)
                        )

                    // Two part bars underneath
                    HStack(spacing: 8) {
                        Text(bar.partALabel)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(XiaoyaPalette.strongHairline, lineWidth: 1.2)
                            )

                        Text(bar.partBLabel)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(bar.partBUnknown ? XiaoyaPalette.statusAmber : XiaoyaPalette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                bar.partBUnknown ? XiaoyaPalette.statusAmber.opacity(0.14) : XiaoyaPalette.subtleSurface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(bar.partBUnknown ? XiaoyaPalette.statusAmber : XiaoyaPalette.strongHairline, lineWidth: 1.2)
                            )
                    }
                }
                .padding(16)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("第 1 步：看上面的线段图，选择正确的数量关系")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                HStack(spacing: 12) {
                    ForEach(item.prompt.candidates ?? []) { cand in
                        let locked = modelPicked && cand.isCorrect
                        Button {
                            guard !modelPicked else { return }
                            if cand.isCorrect {
                                modelPicked = true
                                feedbackText = cand.feedback
                                feedbackIsError = false
                                isFocused = true
                            } else {
                                stepErrors += 1
                                feedbackText = cand.feedback
                                feedbackIsError = true
                            }
                        } label: {
                            Text(cand.text)
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(locked ? contrast.onPaper : XiaoyaPalette.ink)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(
                                    locked ? accent.opacity(0.12) : XiaoyaPalette.subtleSurface,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(locked ? accent : XiaoyaPalette.strongHairline, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if modelPicked {
                HStack(spacing: 12) {
                    Text(item.prompt.equationHint ?? "列式：\(item.expression) =")
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    TextField("填得数", text: Binding(
                        get: { answerInput },
                        set: { answerInput = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 112)
                    .padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($isFocused)
                    .onSubmit {
                        if !answerInput.isEmpty {
                            onComplete(answerInput, false, stepErrors, nil)
                        }
                    }

                    Button("提交答案") {
                        onComplete(answerInput, false, stepErrors, nil)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(answerInput.isEmpty)
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let fb = feedbackText {
                g3s2FeedbackPill(text: fb, isError: feedbackIsError)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
    }
}

// MARK: - G3S2 Unit 3/5: Cycle Remainder & Calendar Days

@MainActor
struct CycleCalendarCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var step1Input: String = ""
    @State private var step1Solved: Bool = false
    @State private var finalInput: String = ""
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var stepErrors: Int = 0
    @FocusState private var activeField: Int?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var isCycle: Bool { item.prompt.variant == "cycle" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.prompt.headline ?? "三下预习 · 周期与年月日")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                Text(item.prompt.story ?? item.expression)
                    .font(XiaoyaType.rounded(21, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isCycle {
                cycleContent
            } else {
                calendarContent
            }

            if let fb = feedbackText {
                g3s2FeedbackPill(text: fb, isError: feedbackIsError)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear { activeField = 0 }
    }

    private var cycleContent: some View {
        let tokens = item.prompt.cycleTokens ?? []
        let period = item.prompt.period ?? max(1, tokens.count)
        let targetIdx = item.prompt.targetIndex ?? 10
        let remExpected = item.prompt.remainderExpected ?? "1"

        return VStack(alignment: .leading, spacing: 14) {
            // Visual repeating group chips
            HStack(spacing: 8) {
                Text("每 \(period) 个为一组：")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                ForEach(Array(tokens.enumerated()), id: \.offset) { idx, tok in
                    VStack(spacing: 2) {
                        Text("第 \(idx + 1) 个")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text(tok)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(14)
            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Step 1: Compute remainder
            HStack(spacing: 10) {
                Text("第 1 步 · \(targetIdx) ÷ \(period) = \(item.prompt.quotientExpected ?? "")（组）…… 余数")
                    .font(XiaoyaType.mono(19, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                if step1Solved {
                    Text(remExpected)
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .foregroundStyle(contrast.onPaper)
                } else {
                    TextField("余数", text: Binding(
                        get: { step1Input },
                        set: { step1Input = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(22, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 80)
                    .padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($activeField, equals: 0)
                    .onSubmit { verifyCycleStep1(expected: remExpected) }

                    Button("确定") { verifyCycleStep1(expected: remExpected) }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        .disabled(step1Input.isEmpty)
                }
            }
            .padding(14)
            .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if step1Solved {
                VStack(alignment: .leading, spacing: 10) {
                    Text("第 2 步 · 点击第 \(targetIdx) 个对应的选项（\(item.prompt.remainderTip ?? "")）")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        .foregroundStyle(contrast.onPaper)

                    HStack(spacing: 10) {
                        ForEach(Array(tokens.enumerated()), id: \.offset) { idx, tok in
                            let pos = "\(idx + 1)"
                            Button {
                                onComplete(pos, false, stepErrors, nil)
                            } label: {
                                Text("第 \(idx + 1) 个 · \(tok)")
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent, lineWidth: 1.6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private var calendarContent: some View {
        let monthDaysExpected = item.prompt.monthDaysExpected ?? "30"
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("第 1 步 · 先判断 \(item.prompt.year ?? 2026) 年 \(item.prompt.month ?? 3) 月有几天？")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                if step1Solved {
                    Text("\(monthDaysExpected) 天")
                        .font(XiaoyaType.mono(22, weight: .bold))
                        .foregroundStyle(contrast.onPaper)
                } else {
                    ForEach(["28", "29", "30", "31"], id: \.self) { days in
                        Button("\(days) 天") {
                            if days == monthDaysExpected {
                                step1Solved = true
                                feedbackText = item.prompt.monthTip
                                feedbackIsError = false
                                activeField = 1
                            } else {
                                stepErrors += 1
                                feedbackText = item.prompt.monthTip ?? "再回忆一下大小月和平闰年口诀哦！"
                                feedbackIsError = true
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    }
                }
            }
            .padding(14)
            .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if step1Solved {
                HStack(spacing: 12) {
                    Text("第 2 步 · 跨月推算：\(item.prompt.step2Expr ?? item.expression)")
                        .font(XiaoyaType.mono(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    TextField("几日", text: Binding(
                        get: { finalInput },
                        set: { finalInput = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(24, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 96)
                    .padding(.vertical, 8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($activeField, equals: 1)
                    .onSubmit {
                        if !finalInput.isEmpty { onComplete(finalInput, false, stepErrors, nil) }
                    }

                    Button("提交答案") {
                        onComplete(finalInput, false, stepErrors, nil)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(finalInput.isEmpty)
                }
                .padding(16)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func verifyCycleStep1(expected: String) {
        if MathScaffoldHelpers.answersMatch(step1Input, expected: expected) {
            step1Solved = true
            feedbackText = item.prompt.remainderTip
            feedbackIsError = false
        } else {
            stepErrors += 1
            feedbackText = "再算一遍除法余数：\(item.prompt.targetIndex ?? 0) 除以 \(item.prompt.period ?? 1) 余几？"
            feedbackIsError = true
        }
    }
}

// MARK: - G3S2 Unit 6: Rectangle & Square Perimeter Visual

@MainActor
struct RectSquareCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var activeStep: Int = 0
    @State private var inputs: [Int: String] = [:]
    @State private var solved: Set<Int> = []
    @State private var feedbackText: String?
    @State private var stepErrors: Int = 0
    @FocusState private var focusedStep: Int?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var steps: [MathScaffoldStep] { item.prompt.steps ?? [] }
    private var isSquare: Bool { item.prompt.shape == "square" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.prompt.headline ?? "三下预习 · 长方形和正方形周长")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                Text(item.prompt.story ?? item.expression)
                    .font(XiaoyaType.rounded(21, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            HStack(spacing: 24) {
                // Visual labeled rectangle/square
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(accent, lineWidth: 2.5)
                        )
                        .frame(width: isSquare ? 132 : 196, height: 112)

                    if let peri = item.prompt.perimeter, peri > 0 {
                        Text("周长 \(peri)")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                    }
                }
                .overlay(alignment: .top) {
                    Text(isSquare ? "边长 \(item.prompt.length ?? 0)" : "长 \(item.prompt.length ?? 0)")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .offset(y: -26)
                }
                .overlay(alignment: .trailing) {
                    let wLabel = (item.prompt.width ?? 0) > 0
                        ? (isSquare ? "边长 \(item.prompt.width ?? 0)" : "宽 \(item.prompt.width ?? 0)")
                        : "宽 ?"
                    Text(wLabel)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                        .foregroundStyle((item.prompt.width ?? 0) == 0 ? XiaoyaPalette.statusAmber : XiaoyaPalette.ink)
                        .offset(x: 68)
                }
                .padding(.top, 26)
                .padding(.trailing, 74)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                        let isDone = solved.contains(idx)
                        let isCurrent = idx == activeStep && !isDone
                        let isLast = idx == steps.count - 1
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.label)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                Text(step.expr)
                                    .font(XiaoyaType.mono(19, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                            Spacer()
                            if isDone {
                                Text(step.expected)
                                    .font(XiaoyaType.mono(22, weight: .bold))
                                    .foregroundStyle(contrast.onPaper)
                            } else if isCurrent {
                                TextField("填数", text: Binding(
                                    get: { inputs[idx] ?? "" },
                                    set: { inputs[idx] = MathScaffoldHelpers.sanitizeDigits($0) }
                                ))
                                .textFieldStyle(.plain)
                                .font(XiaoyaType.mono(22, weight: .bold))
                                .multilineTextAlignment(.center)
                                .frame(width: 90)
                                .padding(.vertical, 8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                                .focused($focusedStep, equals: idx)
                                .onSubmit { checkStep(idx: idx, step: step, isLast: isLast) }

                                Button(isLast ? "提交" : "下一步") {
                                    checkStep(idx: idx, step: step, isLast: isLast)
                                }
                                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                .disabled((inputs[idx] ?? "").isEmpty)
                            }
                        }
                        .padding(14)
                        .background(
                            isCurrent ? accent.opacity(0.08) : XiaoyaPalette.subtleSurface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }
                }
                .frame(maxWidth: .infinity)
            }

            if let fb = feedbackText {
                g3s2FeedbackPill(text: fb, isError: true)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear { focusedStep = 0 }
    }

    private func checkStep(idx: Int, step: MathScaffoldStep, isLast: Bool) {
        let typed = inputs[idx] ?? ""
        guard !typed.isEmpty else { return }
        if isLast {
            onComplete(typed, false, stepErrors, nil)
            return
        }
        if MathScaffoldHelpers.answersMatch(typed, expected: step.expected) {
            solved.insert(idx)
            activeStep = idx + 1
            feedbackText = nil
            focusedStep = idx + 1
        } else {
            stepErrors += 1
            feedbackText = step.hint ?? "这一步再仔细核对一遍哦！"
        }
    }
}

// MARK: - G3S2 Unit 7: Visual Fraction Equal-Part Bar

@MainActor
struct FractionVisualCardView: View {
    let item: MathCalcItemPayload
    let accent: Color
    let onComplete: (String, Bool, Int, String?) -> Void

    @State private var numInput: String = ""
    @State private var showHint: Bool = false
    @State private var usedHint: Bool = false
    @FocusState private var isFocused: Bool

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var denom: Int { max(2, item.prompt.denom ?? 8) }
    private var n1: Int { item.prompt.n1 ?? 3 }
    private var n2: Int { item.prompt.n2 ?? 2 }
    private var isSub: Bool { item.prompt.op == "-" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.prompt.headline ?? "三下预习 · 等分色块算分数")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                Text(item.prompt.story ?? item.expression)
                    .font(XiaoyaType.rounded(20, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Equal-part visual chocolate bar
            VStack(alignment: .leading, spacing: 8) {
                Text("把整体平均分成 \(denom) 份（每 1 格就是 1/\(denom)）")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)

                HStack(spacing: 4) {
                    ForEach(0 ..< denom, id: \.self) { idx in
                        let fill = cellFill(index: idx)
                        let label = cellLabel(index: idx)
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(fill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(XiaoyaPalette.strongHairline, lineWidth: 1.2)
                            )
                            .overlay {
                                Text(label)
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                            .frame(height: 56)
                    }
                }
            }
            .padding(16)
            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Fraction input (numerator over fixed denominator)
            HStack(spacing: 16) {
                Text("\(item.expression) =")
                    .font(XiaoyaType.mono(28, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                VStack(spacing: 4) {
                    TextField("分子", text: Binding(
                        get: { numInput },
                        set: { numInput = MathScaffoldHelpers.sanitizeDigits($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(XiaoyaType.mono(26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .frame(width: 78)
                    .padding(.vertical, 6)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent, lineWidth: 1.8))
                    .focused($isFocused)
                    .onSubmit {
                        if !numInput.isEmpty { onComplete(numInput, usedHint, 0, nil) }
                    }

                    Rectangle().fill(XiaoyaPalette.ink).frame(width: 78, height: 2.5)

                    Text("\(denom)")
                        .font(XiaoyaType.mono(26, weight: .bold))
                        .foregroundStyle(contrast.onPaper)
                }

                Button("提交答案") {
                    onComplete(numInput, usedHint, 0, nil)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(numInput.isEmpty)

                if item.prompt.hint != nil {
                    Button {
                        showHint.toggle()
                        usedHint = true
                    } label: {
                        Label("看口诀", systemImage: "lightbulb")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            if showHint, let hint = item.prompt.hint {
                g3s2FeedbackPill(text: hint, isError: false)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
        .onAppear { isFocused = true }
    }

    private func cellFill(index: Int) -> Color {
        if isSub {
            if index < max(0, n1 - n2) { return accent.opacity(0.26) }
            if index < n1 { return XiaoyaPalette.statusCoral.opacity(0.16) }
            return XiaoyaPalette.subtleSurface
        } else {
            if index < n1 { return accent.opacity(0.26) }
            if index < n1 + n2 { return XiaoyaPalette.statusAmber.opacity(0.26) }
            return XiaoyaPalette.subtleSurface
        }
    }

    private func cellLabel(index: Int) -> String {
        if isSub {
            if index < max(0, n1 - n2) { return "剩" }
            if index < n1 { return "减掉" }
            return ""
        } else {
            if index < n1 { return "1" }
            if index < n1 + n2 { return "2" }
            return ""
        }
    }
}

private func g3s2FeedbackPill(text: String, isError: Bool) -> some View {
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
